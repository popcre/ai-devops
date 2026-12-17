"""Linux evaluator-side entry point. One fresh, bounded Codex process per case."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

from tools.repo_knowledge import evaluator, preflight, replay_trial, snapshot


def run(packet, digest, views, pins, destination, binary, packages, auth):
    cases = evaluator.verify(packet, digest)
    frozen = evaluator.read_json(packet / "freeze.json")["files"]
    if "runner-index.json" not in frozen:
        raise ValueError("Subject routing must be sealed")
    index = evaluator.read_json(packet / "runner-index.json")
    if len(index) != len(cases) or {row["id"] for row in index} != cases.keys():
        raise ValueError("Missing or duplicate trial")
    destination.mkdir(mode=0o700)
    harness = Path(__file__).parent
    runtime = [binary, harness / "linux_bridge.py", harness / "linux_isolation.py"]
    hashes = [evaluator.sha256(p) for p in runtime]
    preflight.check(binary, packages, packet / "private/isolation-marker.txt", destination / "checks.json")
    checks = evaluator.read_json(destination / "checks.json")
    boundary = hashlib.sha256(json.dumps([hashes, checks], sort_keys=True).encode()).hexdigest()
    receipt = {"boundary_id": boundary, "checks": checks, "runtime": hashes}
    (destination / "receipt.json").write_text(json.dumps(receipt))
    for item in index:
        key, workflow = item["id"], item["workflow"]
        app = snapshot.APPS[workflow]
        case = evaluator.verify(packet, digest)[key]
        if item["input"] != case["input"] or item["prompt"] != case["prompt"]:
            raise ValueError("Unverified prompt")
        if hashes != [evaluator.sha256(p) for p in runtime]:
            raise ValueError("Runtime changed")
        folder = destination / key
        folder.mkdir()
        view = folder / "view"
        base = views / workflow
        if base.is_symlink() or any(p.is_symlink() for p in base.rglob("*")):
            raise ValueError("Linked snapshot")
        shutil.copytree(base, view)
        if snapshot.digest(view) != pins[workflow]:
            raise ValueError("Wrong source revision")
        source = evaluator.checked_path(packet, case["input"])
        snapshot.stage_case(view, app, source)
        (view / app / "send").mkdir()
        send = folder / "outputs/send"
        send.mkdir(parents=True, mode=0o700)
        record = {"case": key, "base": pins[workflow], "snapshot": snapshot.digest(view),
                  "freeze": digest, "boundary_id": boundary}
        cmd = [sys.executable, harness / "linux_isolation.py", "--require-startup",
               "--snapshot", view, "--cwd", app, "--output", send,
               "--relative-output", "send", "--xlsx-packages", packages,
               "--auth", auth, "--codex", binary, "--timeout", "360",
               evaluator.checked_path(source, case["prompt"])]
        started = time.monotonic()
        with (folder / "events").open("xb") as events, (folder / "diagnostic").open("xb") as diag:
            try:
                record["exit"] = subprocess.run(cmd, stdout=events, stderr=diag, timeout=420).returncode
            except subprocess.TimeoutExpired:
                record["exit"] = 124
        record["seconds"] = round(time.monotonic() - started, 2)
        (folder / "result.json").write_text(json.dumps(record))
        if record["exit"]:
            print(key, "incomplete", flush=True)
            continue
        result = replay_trial.replay(packet, digest, folder, boundary, pins[workflow])
        (folder / "replay.json").write_text(json.dumps(result))
        print(key, "recorded" if result["valid"] else "invalid", flush=True)


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    for name in ("packet", "views", "pins", "destination", "binary", "packages", "auth"):
        parser.add_argument("--" + name, type=Path, required=True)
    parser.add_argument("--digest", required=True)
    args = parser.parse_args()
    args.pins = evaluator.read_json(args.pins)
    run(**vars(args))
