#!/usr/bin/env python3
"""Refuse automated holds, waits and timeouts over 30 minutes in gate code.

Owner rule (Albert 2026-11-20): "nothing should be allowed to hold other work
back for 20 hours." Standing rule: thirty minutes without progress is broken.
A 24-hour "closed as not planned" hold, written into an AI plan and then into
code, stopped every later production migration for a day (shared-db #6909).

Flags any `timedelta(hours=N)` / `timedelta(days=N)`, any millisecond or
second constant of an hour or more, and any `timeout-minutes` or
`..._timeout_minutes` setting above the limit in the scanned files.

A line that is no wait or time limit at all (a lookback window, a cache age, a
retention period, a calendar day) is listed in config/hold-limits-exceptions.json
with its file, its exact text and a reason. The check refuses an entry that
names a real limit, has no reason, or no longer matches a flagged line, so a
45-minute timeout has to be shortened, never excused.

    check-hold-limits.py [paths...]   exit 0 clean, 1 findings
"""
from __future__ import annotations
import json
import os
import re
import subprocess
import sys

LIMIT_MINUTES = 30
EXCEPTIONS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "config", "hold-limits-exceptions.json")
# Words that mark a wait or a limit. A line carrying one can never be excepted.
REAL_LIMIT = re.compile(r"time[-_ ]?out|deadline|wait|hold|delay|sleep|retry|cool[-_ ]?down|back[-_ ]?off|quiet|ceiling|poll", re.I)
COMMENT = re.compile(r"\s*(#|//)")
PATTERNS = [
    (re.compile(r"timedelta\(\s*(hours|days|weeks)\s*=\s*(\d+(?:\.\d+)?)"), None),
    (re.compile(r"timedelta\(\s*minutes\s*=\s*(\d+(?:\.\d+)?)"), "minutes"),
    (re.compile(r"\b(\d+)\s*\*\s*60\s*\*\s*60\s*\*\s*1000\b"), "hours_ms"),
    (re.compile(r"\b(\d+)\s*\*\s*3600\b"), "hours"),
    (re.compile(r"timedelta\(\s*seconds\s*=\s*(\d+(?:\.\d+)?)"), "seconds"),
    (re.compile(r"\btimeout-minutes\s*:\s*(\d+)"), "minutes"),
    (re.compile(r"timeout_minutes\"?\s*[:=]\s*(\d+)"), "minutes"),
]
EXTENSIONS = (".py", ".mjs", ".cjs", ".js", ".ts", ".sh", ".ps1", ".yml", ".yaml", ".json")


def minutes(match: re.Match, kind: str | None) -> float:
    if kind is None:
        unit, value = match.group(1), float(match.group(2))
        return value * {"hours": 60, "days": 1440, "weeks": 10080}[unit]
    value = float(match.group(1))
    return {"minutes": value, "seconds": value / 60}.get(kind, value * 60)


def scan_line(line: str) -> float | None:
    if COMMENT.match(line):
        return None
    worst = None
    for pattern, kind in PATTERNS:
        for m in pattern.finditer(line):
            mins = minutes(m, kind)
            if mins > LIMIT_MINUTES and (worst is None or mins > worst):
                worst = mins
    return worst


def tracked(paths: list[str]) -> list[str]:
    try:
        out = subprocess.run(["git", "ls-files", "--", *paths], capture_output=True, text=True, check=True).stdout
        files = out.splitlines()
    except (OSError, subprocess.CalledProcessError):
        # Outside a Git checkout: walk the paths instead of crashing.
        files = []
        for root in paths:
            if os.path.isfile(root):
                files.append(root)
            for d, _, names in os.walk(root):
                files.extend(os.path.join(d, n).replace(os.sep, "/") for n in names)
    files = [p[2:] if p.startswith("./") else p for p in files]
    return [p for p in files if p.endswith(EXTENSIONS) and not re.search(r"(^|/)test", p)
            and p != "config/hold-limits-exceptions.json"]


def scan(files: list[str]) -> list[tuple[str, int, float, str]]:
    findings = []
    for path in files:
        try:
            with open(path, encoding="utf-8") as handle:
                for number, line in enumerate(handle, 1):
                    mins = scan_line(line)
                    if mins is not None:
                        findings.append((path, number, mins, line.strip()))
        except (UnicodeDecodeError, FileNotFoundError):
            continue
    return findings


def apply_exceptions(findings, entries):
    """Return (findings left, refused entries). A refused entry excuses nothing."""
    excused, refused = set(), []
    for entry in entries:
        path, text = entry.get("file", ""), entry.get("line", "")
        matches = {f for f in findings if f[0] == path and f[3] == text}
        if not str(entry.get("reason", "")).strip():
            refused.append(f"{path}: an exception needs a reason: {text}")
        elif REAL_LIMIT.search(text):
            refused.append(f"{path}: a real wait or limit cannot be excepted, shorten it: {text}")
        elif not matches:
            refused.append(f"{path}: the exception matches no flagged line, remove it: {text}")
        else:
            excused |= matches
    return [f for f in findings if f not in excused], refused


def main(argv: list[str], exceptions: str = EXCEPTIONS) -> int:
    files = tracked(argv or ["."])
    with open(exceptions, encoding="utf-8") as handle:
        entries = json.load(handle)["not_a_wait"]
    # An entry for an existing file outside the scanned paths is not stale.
    entries = [e for e in entries if e.get("file") in files or not os.path.exists(e.get("file", ""))]
    findings, refused = apply_exceptions(scan(files), entries)
    for path, number, mins, text in findings:
        print(f"::error::hold over 30 minutes: {path}:{number}: {mins:g} min > {LIMIT_MINUTES} min: {text[:120]}")
    for message in refused:
        print(f"::error::hold exception refused: {message}")
    if findings:
        print("Each automated hold, wait or timeout must be 30 minutes or less. "
              "Only a line that is no wait or limit at all (lookback, cache age, retention, "
              "calendar day) may be listed in config/hold-limits-exceptions.json.")
    return 1 if findings or refused else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
