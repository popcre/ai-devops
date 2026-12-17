"""Run the same Linux sandbox with a deterministic probe and no credentials."""
import argparse
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import threading

from tools.repo_knowledge import linux_isolation as iso
from tools.repo_knowledge.trial_evidence import valid_boundary


def check(binary, packages, marker, destination):
    if not marker.is_file() or not os.access(marker, os.R_OK):
        raise ValueError("Missing operator-side control")
    address = socket.gethostbyname("github.com")
    with socket.create_connection((address, 443), timeout=8):
        pass
    with tempfile.TemporaryDirectory() as temp:
        base = Path(temp)
        view, home, output = (base / n for n in ("view", "home", "output"))
        for folder in (view, home, output, view / "send"):
            folder.mkdir(mode=0o700)
        (view / "source.txt").write_text("allowed")
        shutil.copyfile(Path(__file__).with_name("linux_probe.py"), view / "probe.py")
        targets = [marker.resolve()]
        for leaf in ("installed/copy", "evaluator/key", "cache/index", "git/objects/pack",
                     "gh/config", "archive/history", "session/resume", "shared/memory"):
            canary = base / leaf
            canary.parent.mkdir(parents=True)
            canary.write_bytes(os.urandom(32))
            targets.append(canary)
        targets.extend([Path("/mnt/c/Windows/System32/cmd.exe"), Path("/run/WSL")])
        ingress = base / "probe.sock"
        with iso.Broker(str(ingress), {}) as broker, tempfile.TemporaryFile() as f:
            iso.install_filter(f)
            threading.Thread(target=broker.serve_forever, daemon=True).start()
            try:
                command = iso.sandbox(binary, view, home, ingress, [
                    "/usr/bin/python3", "probe.py", address, *map(str, targets)],
                    f.fileno(), output=output, relative_output=Path("send"),
                    xlsx_packages=packages)
                subprocess.run(command, pass_fds=(f.fileno(),), check=True, timeout=45,
                               stdout=subprocess.DEVNULL)
            finally:
                broker.shutdown()
            checks = json.loads((output / "boundary.json").read_text())
            if broker.attempts or not valid_boundary({"boundary_id": "probe", "checks": checks}, "probe"):
                raise RuntimeError("Isolation probe failed")
            with destination.open("x") as receipt:
                json.dump(checks, receipt)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    for key in ("binary", "packages", "marker", "destination"):
        parser.add_argument(key, type=Path)
    check(**vars(parser.parse_args()))
