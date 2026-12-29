"""edge-dev4 Linux runner activation. Receiver and controller run separately."""
import hashlib
import hmac
import getpass
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parent
SIGNALS = Path("/var/lib/edge-wake")
RECOVERY = Path("/var/lib/edge-wake-recovery")
STATE = Path.home() / ".cache/edge-wake"
ARCHIVED = "u2giants/hiclaw"
# Seven-day worker counts, 2026-12-14. Shared DB and Oracle Docker stay warm
# and are outside the route list.
WARM = {"u2giants/popdam3", "popcre/designflow-backend", "popcre/designflow-frontend"}
TEST_USER = "ci-test"
SIGN_IN_USER = "ai"
TEST_HOME = Path("/home/ci-test")
TOOLKIT = "popcre/ai-devops"


def routed_runners():
    roster = ROOT / "edge-dev4-runners.tsv"
    if not roster.exists():
        roster = ROOT.parents[1] / "config/edge-dev4-runners.tsv"
    for line in roster.read_text(encoding="utf-8").splitlines():
        if line and not line.startswith("#"):
            repo, folder, unit = line.split()
            yield repo.lower(), Path(folder), unit


def inventory(account=None):
    result = {}
    for repo, folder, unit in routed_runners():
        owner = TEST_USER if TEST_HOME in folder.parents else SIGN_IN_USER
        if repo not in WARM and account in (None, owner):
            result.setdefault(repo, []).append(unit)
    for owner, suffixes in ((SIGN_IN_USER, ("", "-2")), (TEST_USER, ("-1", "-2"))):
        if account in (None, owner):
            result.setdefault(TOOLKIT, []).extend(
                f"actions-runner-popcre-ai-devops{suffix}.service" for suffix in suffixes
            )
    return result


def local_inventory(account, unit_dir):
    result = {}
    for repo, units in inventory(account).items():
        installed = [unit for unit in units if (unit_dir / unit).is_file()]
        if installed:
            result[repo] = installed
    return result


def target(body, signature, key, repos):
    expected = "sha256=" + hmac.new(key, body, hashlib.sha256).hexdigest()
    if not hmac.compare_digest(expected.encode(), signature.encode()):
        return None
    event = json.loads(body)
    repo = event["repository"]["full_name"].lower()
    if repo not in repos:
        return None
    if "hook" in event or event.get("action") in ("requested", "queued", "in_progress"):
        return repo.replace("/", "_")
    return ""


class Handler(BaseHTTPRequestHandler):
    timeout = 5

    def log_message(self, *args):
        pass

    def do_POST(self):
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if self.path != "/wake" or not 0 < size <= 4_194_304:
                return self.send_error(400)
            name = target(self.rfile.read(size), self.headers.get("X-Hub-Signature-256", ""),
                          self.server.key, self.server.repos)
        except (ValueError, TypeError, KeyError, AttributeError):
            return self.send_error(400)
        if name is None:
            return self.send_error(403)
        if name:
            (SIGNALS / name).touch()
        self.send_response(204)
        self.end_headers()


def serve():
    key = (Path(os.environ["CREDENTIALS_DIRECTORY"]) / "key").read_bytes()
    if len(key) < 32:
        raise ValueError("Missing signing key")
    with HTTPServer(("127.0.0.1", 19837), Handler) as server:
        server.key, server.repos = key, inventory()
        server.timeout = 1
        while True:
            (SIGNALS / "alive").touch()
            server.handle_request()


def ctl(*args):
    env = os.environ.copy()
    env.pop("NOTIFY_SOCKET", None)
    return subprocess.check_output(["systemctl", "--user", *args], text=True, timeout=15, env=env)


def healthy():
    try:
        with urlopen("http://127.0.0.1:19838/ready", timeout=2) as response:
            return response.status == 200 and time.time() - (SIGNALS / "alive").stat().st_mtime < 12
    except OSError:
        return False


def workers():
    busy = set()
    for comm in Path("/proc").glob("[0-9]*/comm"):
        try:
            if comm.stat().st_uid == os.getuid() and comm.read_text().strip() == "Runner.Worker":
                busy.update((comm.parent / "cgroup").read_text().strip().split("/"))
        except OSError:
            continue
    return busy


def wanted(signal, enabled, now, busy, ok, last):
    if not ok or not enabled or busy or signal is None or signal > now or now - signal < 300:
        return True
    return now - last < 300


def registration_due(marker, now):
    # GitHub removes persistent runners after 14 days offline. Spread brief
    # reconnects over days 7-10, only for continuously sleeping registrations.
    offset = int.from_bytes(hashlib.sha256(marker.name.encode()).digest()[:4], "big")
    return marker.exists() and now - marker.stat().st_mtime >= 7 * 86400 + offset % (3 * 86400)


def test_pool_offline(repo):
    folders = [folder for name, folder, _ in routed_runners()
               if name == repo and TEST_HOME in folder.parents]
    if repo == TOOLKIT:
        folders.extend(TEST_HOME / "actions-runners" / unit.removesuffix(".service")
                       for unit in inventory(TEST_USER)[repo])
    for folder in folders:
        listener = re.escape(str(folder / "bin/Runner.Listener"))
        result = subprocess.run(["pgrep", "-u", TEST_USER, "-f", f"^{listener} run( |$)"],
                                stdout=subprocess.DEVNULL, timeout=5)
        if result.returncode == 0:
            return False
    return bool(folders)


def archive():
    STATE.mkdir(parents=True, exist_ok=True)
    # Check one repository per tick for work whose webhook never arrived.
    # Advance even on a failed API call so a single outage cannot starve peers.
    repos = inventory()
    roster = [ARCHIVED] + sorted(set(repos) - {ARCHIVED})
    cursor = STATE / "cursor"
    index = int(cursor.read_text() or "0") if cursor.exists() else 0
    repo = roster[index % len(roster)]
    cursor.write_text(str((index + 1) % len(roster)))
    if repo != ARCHIVED:
        if not any((STATE / unit).exists() for unit in repos[repo]) and not test_pool_offline(repo):
            return
        data = subprocess.check_output(
            ["/worksp/ai-devops/bin/ai-gh", "api", f"repos/{repo}/actions/runs?per_page=100",
             "--jq", ".workflow_runs[].status"], text=True, timeout=100)
        if {"queued", "in_progress", "requested"} & set(data.split()):
            (STATE / repo.replace("/", "_")).touch()
            if RECOVERY.is_dir():
                (RECOVERY / repo.replace("/", "_")).touch(mode=0o644)
        return
    flag = STATE / "archived"
    result = subprocess.check_output(
        ["/worksp/ai-devops/bin/ai-gh", "api", "repos/" + ARCHIVED, "--jq", ".archived"],
        text=True, timeout=100)
    if result.strip() == "true":
        flag.touch()
        if RECOVERY.is_dir():
            (RECOVERY / "archived").touch(mode=0o644)
    else:
        flag.unlink(missing_ok=True)
        (RECOVERY / "archived").unlink(missing_ok=True)


def stamp(path):
    try:
        return path.stat().st_mtime
    except FileNotFoundError:
        return None


def control():
    account = getpass.getuser()
    unit_dir = Path.home() / ".config/systemd/user"
    repos = local_inventory(account, unit_dir)
    recovery = RECOVERY if account == TEST_USER else STATE
    safe = {unit for units in repos.values() for unit in units
            if (unit_dir / (unit + ".d") / "90-edge-wake.conf").is_file()}
    STATE.mkdir(parents=True, exist_ok=True)
    last = {}
    previous = None
    while True:
        now = time.time()
        ok = healthy() and recovery.is_dir()
        busy = workers()
        active = set(ctl("list-units", "--state=active,activating", "--plain",
                         "--no-legend", "actions-runner-*.service").split())
        enabled = set((ROOT / "enabled").read_text().split())
        start, pause = [], []
        for repo, units in repos.items():
            signal = SIGNALS / repo.replace("/", "_")
            if repo == ARCHIVED:
                signal = recovery / "archived"
            signal_time = stamp(signal)
            if busy.intersection(units) or any(registration_due(STATE / u, now) for u in units):
                last[repo] = now
            rescue = recovery / repo.replace("/", "_")
            rescue_time = stamp(rescue)
            if rescue_time is not None and now - rescue_time < 60:
                last[repo] = now
            run = wanted(signal_time, repo in enabled, now, bool(busy.intersection(units)),
                         ok, last.setdefault(repo, now - 240))
            if repo == ARCHIVED and signal_time is not None and 0 <= now - signal_time < 1800:
                run = bool(busy.intersection(units)) or now - last[repo] < 300 or not ok
            for unit in units:
                marker = STATE / unit
                if run or unit not in safe:
                    marker.unlink(missing_ok=True)
                    if unit not in active:
                        start.append(unit)
                elif unit in active:
                    pause.append((unit, signal, signal_time, rescue, rescue_time))
        if start:
            ctl("--no-block", "start", *start)
        if pause:
            # A stop can kill a newly assigned job. Freeze reversibly before
            # checking again so no listener can spawn a worker during the check.
            ctl("freeze", *(entry[0] for entry in pause))
            live = workers()
            raced, idle = [], []
            for unit, signal, signal_time, rescue, rescue_time in pause:
                if unit in live or stamp(signal) != signal_time or stamp(rescue) != rescue_time:
                    raced.append(unit)
                else:
                    (STATE / unit).touch()
                    idle.append(unit)
            if raced:
                ctl("thaw", *raced)
            if idle:
                # systemd thaws the cgroup as part of the graceful stop.
                ctl("--no-block", "stop", *idle)
        if account == SIGN_IN_USER and active != previous:
            ctl("--no-block", "start", "edge-dev4-heartbeat.service")
            previous = active
        (STATE / "alive").touch()
        if "NOTIFY_SOCKET" in os.environ:
            with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as sock:
                sock.sendto(b"WATCHDOG=1", os.environ["NOTIFY_SOCKET"])
        time.sleep(3)


def restore():
    repos = local_inventory(getpass.getuser(), Path.home() / ".config/systemd/user")
    units = [unit for group in repos.values() for unit in group]
    if not units:
        return
    try:
        active = set(ctl("list-units", "--state=active", "--plain",
                         "--no-legend", "actions-runner-*.service").split())
        thaw = [unit for unit in units if unit in active]
        if thaw:
            ctl("thaw", *thaw)
    finally:
        ctl("--no-block", "start", *units)


if __name__ == "__main__":
    {"serve": serve, "control": control, "restore": restore, "archive": archive}[sys.argv[1]]()
