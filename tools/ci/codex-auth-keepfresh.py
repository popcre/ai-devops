#!/usr/bin/env python3
"""Refresh a runner's shared Codex sign-in under one lock (#3873).

Every job on a runner host reads the same ``$CODEX_HOME/auth.json`` and Codex
refresh tokens are single-use. Codex refreshes only in the last five minutes of
the access token's life and takes no lock between processes, so two jobs could
spend the same token. This runs before Codex in each job: under one file lock,
when less than a day remains, it asks Codex itself to refresh and write the new
sign-in back. No job then reaches Codex's own five-minute window.

Prints times only, never sign-in contents. Exit 0: nothing to do or refreshed.
Exit 1: the sign-in could not be refreshed.
"""
import base64
import json
import os
import shutil
import signal
import subprocess
import sys
import threading
import time
from pathlib import Path

MARGIN_HOURS = 24.0


def hours_left(auth_path):
    """Hours until the ChatGPT access token expires, or None when not applicable."""
    try:
        token = json.loads(auth_path.read_text(encoding="utf-8"))["tokens"]["access_token"]
        part = token.split(".")[1]
        claims = json.loads(base64.urlsafe_b64decode(part + "=" * (-len(part) % 4)))
        return (claims["exp"] - time.time()) / 3600
    except (OSError, ValueError, KeyError, IndexError, TypeError):
        return None


def ask_codex_to_refresh(codex, timeout=60):
    """One forced refresh through `codex app-server`; Codex writes auth.json."""
    messages = [
        {"id": 1, "method": "initialize",
         "params": {"clientInfo": {"name": "ai-devops-ci", "version": "1"}}},
        {"method": "initialized"},
        {"id": 2, "method": "account/read", "params": {"refreshToken": True}},
    ]
    proc = subprocess.Popen([codex, "app-server"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.DEVNULL, text=True, start_new_session=True)

    def stop():
        # `codex` is a launcher with a child that holds the output open: end both,
        # or a stuck refresh would keep the lock and block every later job.
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass

    timer = threading.Timer(timeout, stop)
    timer.start()
    try:
        proc.stdin.write("".join(json.dumps(m) + "\n" for m in messages))
        proc.stdin.flush()
        for line in proc.stdout:  # stdin stays open until the answer arrives
            try:
                if json.loads(line).get("id") == 2:
                    break
            except (ValueError, AttributeError):
                continue
    finally:
        timer.cancel()
        stop()
        proc.wait()


def main():
    try:
        import fcntl
    except ImportError:  # Linux runners only
        return 0
    home = Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex")
    auth = home / "auth.json"
    if hours_left(auth) is None:
        print("codex sign-in: no ChatGPT sign-in to refresh on this runner")
        return 0
    codex = shutil.which("codex")
    if not codex:
        print("codex sign-in: codex not found")
        return 1
    with open(home / "ci-refresh.lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)  # released on close, including on a crash
        left = hours_left(auth)  # read again: another job may have just refreshed
        if left is not None and left > MARGIN_HOURS:
            print(f"codex sign-in: valid for {left:.0f} more hours")
            return 0
        ask_codex_to_refresh(codex)
        left = hours_left(auth)
    if left is not None and left > MARGIN_HOURS:
        print(f"codex sign-in: refreshed, valid for {left:.0f} more hours")
        return 0
    print("codex sign-in: refresh failed. This runner needs its own `codex login`, but never "
          "run it (or `codex logout`) over an auth.json copied from another computer: rename "
          "that file first (docs/deployment.md, Runner sign-ins).")
    return 1


if __name__ == "__main__":
    sys.exit(main())
