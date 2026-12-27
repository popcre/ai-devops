#!/usr/bin/env bash
# test-measure-leftover-runs.sh — the leftover-run measurement (#3986) counts a
# run with unfinished Windows work as one that must be kept. Offline.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1
PYTHON=''
for candidate in python3 python; do
  "$candidate" -c 'import sys; sys.exit(sys.version_info < (3, 10))' >/dev/null 2>&1 && { PYTHON="$candidate"; break; }
done
[ -n "$PYTHON" ] || { echo 'python 3.10 or newer is required' >&2; exit 1; }
pass=0; fail=0
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Pull requests 1-6 merged at 10:10. Runs: 1 finished before the merge, 2 left
# with Windows running, 3 left with only Linux running, 4 left with unreadable
# jobs, 5 replaced by a newer push, 6 cancelled after merge while Windows ran.
"$PYTHON" - "$TMP/sample.json" <<'EOF'
import json, sys
t = lambda m: f"2026-12-26T10:{m:02d}:00Z"
def job(name, start, end, result="SUCCESS"):
    return {"name": name, "status": "COMPLETED", "conclusion": result, "startedAt": t(start), "completedAt": t(end)}
def run(i, event, branch, sha, start, end, result="success"):
    return {"id": i, "node_id": str(i), "event": event, "head_branch": branch, "head_sha": sha, "status": "completed",
            "conclusion": result, "created_at": t(start), "updated_at": t(end)}
win, lin = "windows-offline-section (1, github-hosted)", "linux-offline-shard (1)"
runs = [run(1, "pull_request", "b1", "s1", 0, 9), run(2, "pull_request", "b2", "s2", 0, 30),
        run(3, "pull_request", "b3", "s3", 0, 20), run(4, "pull_request", "b4", "s4", 0, 20),
        run(5, "pull_request", "b5", "old", 0, 2, "cancelled"), run(6, "pull_request", "b5", "s5", 2, 8),
        run(7, "pull_request", "b6", "s6", 0, 12, "cancelled"),
        run(8, "merge_group", "gh-readonly-queue/main/pr-1-abc", "q1", 8, 20),
        run(9, "merge_group", "gh-readonly-queue/main/pr-2-abc", "q2", 8, 9, "failure"),
        run(10, "workflow_dispatch", "main", "m", 0, 5)]
jobs = {"1": [job(win, 2, 9)], "2": [job(win, 2, 25), job(lin, 2, 30)],
        "3": [job(win, 2, 8), job(lin, 2, 20), job("windows-offline-complete", 20, 20, "SKIPPED")],
        "5": [], "6": [job(win, 4, 8)], "7": [job(win, 2, 12, "CANCELLED")]}
pulls = [{"number": n, "headRefOid": f"s{n}", "createdAt": t(0), "mergedAt": t(10), "updatedAt": t(10)} for n in range(1, 7)]
json.dump({"runs": runs, "jobs": jobs, "pulls": pulls}, open(sys.argv[1], "w"))
EOF
"$PYTHON" tools/ci/measure-leftover-runs.py --load "$TMP/sample.json" | tr -d '\r' >"$TMP/out"

expect() { # expect <label> <exact output line>
  if grep -qxF -- "$2" "$TMP/out"; then printf '  ok   %s\n' "$1"; pass=$((pass + 1))
  else printf '  FAIL %s\n       missing: %s\n' "$1" "$2"; fail=$((fail + 1)); fi
}
expect 'runs still going at merge are leftovers' 'pull-request runs that finished after the merge: 4 of 6 (67%)'
expect 'unfinished Windows work must be kept' '  Windows work outstanding at merge (must be kept): 2 of 4 (50%)'
expect 'only a run with Windows finished could be cancelled' '  no Windows work outstanding at merge (could be cancelled): 1 of 4 (25%)'
expect 'an unreadable job list is never counted as safe' '  jobs unreadable: 1 of 4 (25%)'
expect 'the target share leaves out kept and unreadable runs' 'of runs with no Windows work outstanding, finished after merge: 1 of 3 (33%)'
expect 'a cancelled Windows result is reported' 'runs cancelled with Windows work outstanding at merge: 1'
expect 'a cancellation is not a time limit' 'runs whose Windows work hit its own time limit after merge: 0'
expect 'minutes after merge add up every job' 'runner minutes used after merge: 47'
expect 'saving stops at the last Windows result' '  most that a safe cancel could save: 15'
expect 'queue pass rate' 'queue runs that passed: 1 of 2 (50%)'
expect 'time to first test job' 'median seconds from push to first test job: 120.0 over 5 runs'
expect 'a newer push is an intended cancellation' 'pull-request runs cancelled, superseded by a newer push: 1'
expect 'a cancellation after merge is counted apart' 'pull-request runs cancelled, after merge: 1'

# The same run, its Windows job stopped after 30 minutes instead.
"$PYTHON" - "$TMP/sample.json" <<'EOF'
import json, sys
with open(sys.argv[1]) as sample:
    data = json.load(sample)
data["jobs"]["7"][0]["completedAt"] = data["runs"][6]["updated_at"] = "2026-12-26T10:32:10Z"
with open(sys.argv[1], "w") as sample:
    json.dump(data, sample)
EOF
"$PYTHON" tools/ci/measure-leftover-runs.py --load "$TMP/sample.json" | tr -d '\r' >"$TMP/out"
expect 'a job stopped by its time limit is counted as that' 'runs whose Windows work hit its own time limit after merge: 1'
expect 'and never as cancelled Windows work' 'runs cancelled with Windows work outstanding at merge: 0'
expect 'nor as a cancellation after merge' 'pull-request runs cancelled, after merge: 0'
[ "$fail" -eq 0 ] || cat "$TMP/out"
printf 'measure-leftover-runs: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
