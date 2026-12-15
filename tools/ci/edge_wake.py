"""edge-dev4 Linux runner activation. Receiver and controller run separately."""
import hashlib
import hmac
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parent
SIGNALS = Path("/var/lib/edge-wake")
STATE = Path.home() / ".cache/edge-wake"
# Seven-day worker counts, 2026-12-14. Shared-db (four) and Oracle docker
# are outside the route list and never controlled here.
WARM = {"u2giants/popdam3", "popcre/designflow-backend", "popcre/designflow-frontend"}


def inventory():
    result = {}
    roster = ROOT / "edge-dev4-runners.tsv"
    if not roster.exists():
        roster = ROOT.parents[1] / "config/edge-dev4-runners.tsv"
    for line in roster.read_text(encoding="utf-8").splitlines():
        if line and not line.startswith("#"):
            repo, _, unit = line.split()
            if repo not in WARM:
                result[repo.lower()] = [unit]
    result["popcre/ai-devops"] = [
        f"actions-runner-popcre-ai-devops{suffix}.service"
        for suffix in ("", "-2", "-3", "-4")
    ]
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
    return subprocess.check_output(["systemctl", "--user", *args], text=True, timeout=15)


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
            if comm.read_text().strip() == "Runner.Worker":
                busy.update((comm.parent / "cgroup").read_text().strip().split("/"))
        except OSError:
            continue
    return busy


def wanted(signal, enabled, now, busy, ok, last):
    if not ok or not enabled or busy or signal is None or signal > now or now - signal < 300:
        return True
    return now - last < 300


def control():
    repos = inventory()
    STATE.mkdir(parents=True, exist_ok=True)
    last = {}
    paused = {}
    previous = None
    while True:
        now = time.time()
        ok = healthy()
        busy = workers()
        active = set(ctl("list-units", "--state=active,activating", "--plain",
                         "--no-legend", "actions-runner-*.service").split())
        enabled = set((ROOT / "enabled").read_text().split())
        start, pause, resume = [], [], []
        tick = time.monotonic()
        for repo, units in repos.items():
            signal = SIGNALS / repo.replace("/", "_")
            stamp = signal.stat().st_mtime if signal.exists() else None
            if busy.intersection(units):
                last[repo] = now
            # A healthy tunnel cannot prove delivery. Give every sleeping
            # pool a listening window even if the queued event never arrived.
            if any(unit in paused and tick >= paused[unit] for unit in units):
                last[repo] = max(last[repo], now - 270)  # listen for at least 30 seconds
            run = wanted(stamp, repo in enabled, now, bool(busy.intersection(units)),
                         ok, last.setdefault(repo, now - 240))
            for unit in units:
                if unit not in active:
                    paused.pop(unit, None)
                    start.append(unit)
                elif run and unit in paused:
                    resume.append(unit)
                elif not run and unit not in paused:
                    pause.append((unit, signal, stamp))
        if resume:
            ctl("thaw", *resume)
            for unit in resume:
                del paused[unit]
        if start:
            ctl("--no-block", "start", *start)
        if pause:
            # A stop can kill a newly assigned job. Freeze reversibly before
            # checking again so no listener can spawn a worker during the check.
            ctl("freeze", *(unit for unit, _, _ in pause))
            live = workers()
            raced = []
            for unit, signal, stamp in pause:
                if unit in live or signal.stat().st_mtime != stamp:
                    raced.append(unit)
                else:
                    paused[unit] = tick + 30
            if raced:
                ctl("thaw", *raced)
        if active != previous:
            ctl("--no-block", "start", "edge-dev4-heartbeat.service")
            previous = active
        (STATE / "alive").touch()
        if "NOTIFY_SOCKET" in os.environ:
            with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as sock:
                sock.sendto(b"WATCHDOG=1", os.environ["NOTIFY_SOCKET"])
        time.sleep(3)


def restore():
    units = [u for group in inventory().values() for u in group]
    try:
        ctl("thaw", *units)
    finally:
        ctl("--no-block", "start", *units)


if __name__ == "__main__":
    {"serve": serve, "control": control, "restore": restore}[sys.argv[1]]()
