#!/usr/bin/env python3
"""Measure verify.yml work that is still running after its change merged (#3986).

Read-only. Run it from Linux or Git Bash; about 40 GitHub calls for 1,000 runs:

  python3 tools/ci/measure-leftover-runs.py --save sample.json
  python3 tools/ci/measure-leftover-runs.py --load sample.json   # no GitHub calls

Windows work means the windows-offline-section jobs. They run only for the pull
request, never in the merge queue, so a run with one unfinished must be kept.
"""
import argparse
import json
import re
import statistics
import subprocess
import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WINDOWS = "windows-offline-section"
TEST_JOBS = (WINDOWS, "linux-offline-shard")
# GitHub also reports a job stopped by its own time limit as cancelled. The test
# jobs' limit is 30 minutes; nothing else here runs that long.
LIMIT_SECONDS = 29.5 * 60
JOBS_QUERY = """query($ids:[ID!]!){nodes(ids:$ids){... on WorkflowRun{databaseId
 checkSuite{checkRuns(first:100){pageInfo{hasNextPage}
 nodes{name status conclusion startedAt completedAt}}}}}}"""
PULLS_QUERY = """query($owner:String!,$name:String!,$after:String){repository(owner:$owner,name:$name){
 pullRequests(first:100,after:$after,orderBy:{field:UPDATED_AT,direction:DESC}){
 pageInfo{hasNextPage endCursor} nodes{number headRefOid createdAt mergedAt updatedAt}}}}"""


def when(text):
    return datetime.fromisoformat(text.replace("Z", "+00:00")).timestamp() if text else None


def gh(*args, body=None):
    command = ["bash", (ROOT / "bin/ai-gh").as_posix(), "api", *args]
    result = subprocess.run(command, input=body, capture_output=True, text=True,
                            encoding="utf-8", timeout=600)
    if result.returncode:
        sys.exit(f"measure-leftover-runs: GitHub read failed: {result.stderr.strip()[-400:]}")
    return json.loads(result.stdout)


def graphql(query, **variables):
    answer = gh("graphql", "--input", "-", body=json.dumps({"query": query, "variables": variables}))
    if answer.get("errors"):
        sys.exit(f"measure-leftover-runs: GitHub read failed: {answer['errors']}")
    return answer["data"]


def collect(repo, count, since):
    runs = []
    for page in range(1, (count + 99) // 100 + 1):
        found = gh(f"repos/{repo}/actions/workflows/verify.yml/runs?per_page=100&page={page}"
                   + (f"&created=>={since}" if since else ""))["workflow_runs"]
        runs += [{key: run[key] for key in ("id", "node_id", "event", "head_branch", "head_sha",
                  "status", "conclusion", "created_at", "updated_at")} for run in found]
        if len(found) < 100:
            break
    oldest = min((run["created_at"] for run in runs), default="")
    owner, name = repo.split("/")
    pulls, cursor = [], None
    while True:
        page = graphql(PULLS_QUERY, owner=owner, name=name, after=cursor)["repository"]["pullRequests"]
        pulls += page["nodes"]
        cursor = page["pageInfo"]["endCursor"]
        if not page["pageInfo"]["hasNextPage"] or page["nodes"][-1]["updatedAt"] < oldest:
            break
    jobs = {}
    wanted = [run["node_id"] for run in runs if run["event"] == "pull_request"]
    for start in range(0, len(wanted), 20):
        for node in graphql(JOBS_QUERY, ids=wanted[start:start + 20])["nodes"]:
            suite = (node or {}).get("checkSuite")
            if suite and not suite["checkRuns"]["pageInfo"]["hasNextPage"]:
                jobs[str(node["databaseId"])] = suite["checkRuns"]["nodes"]
    return {"runs": runs, "pulls": pulls, "jobs": jobs}


def share(part, whole):
    return f"{part} of {whole}" + (f" ({100 * part / whole:.0f}%)" if whole else "")


def median(values, digits=1):
    return round(statistics.median(values), digits) if values else None


def analyse(data):
    merged = {pull["headRefOid"]: pull for pull in data["pulls"] if pull["mergedAt"]}
    by_number = {pull["number"]: pull for pull in merged.values()}
    pr_runs = [run for run in data["runs"] if run["event"] == "pull_request"]
    matched = leftover = pending_windows = clear = unknown = pending_cut = limit_cut = 0
    minutes = saveable = 0.0
    waits = []
    cancelled = {"superseded by a newer push": 0, "stopped by a job time limit": 0,
                 "after merge": 0, "other": 0}
    for run in pr_runs:
        if run["status"] != "completed":
            continue
        created, finished = when(run["created_at"]), when(run["updated_at"])
        jobs = data["jobs"].get(str(run["id"]))
        ran = [(job["name"], when(job["startedAt"]), when(job["completedAt"]), job["conclusion"])
               for job in jobs or [] if job["startedAt"] and job["completedAt"]
               and job["conclusion"] != "SKIPPED"]
        timed_out = any(result == "CANCELLED" and end - start >= LIMIT_SECONDS for _, start, end, result in ran)
        first = [start for name, start, _, _ in ran if name.startswith(TEST_JOBS)]
        if first:
            waits.append(min(first) - created)
        pull = merged.get(run["head_sha"])
        merge = when(pull["mergedAt"]) if pull else None
        if run["conclusion"] == "cancelled":
            newer = any(other["head_branch"] == run["head_branch"] and other["id"] != run["id"]
                        and created < when(other["created_at"]) <= finished + 60 for other in pr_runs)
            cancelled["superseded by a newer push" if newer else
                      "stopped by a job time limit" if timed_out else
                      "after merge" if merge and finished >= merge else "other"] += 1
        # A run started after the merge (a manual re-run) is not a leftover.
        if not merge or created >= merge:
            continue
        matched += 1
        if finished <= merge:
            continue
        leftover += 1
        if not jobs:
            unknown += 1
            continue
        late = [(start, end) for _, start, end, _ in ran if end > merge]
        minutes += sum(end - max(start, merge) for start, end in late) / 60
        windows = [(end, result) for name, _, end, result in ran if name.startswith(WINDOWS)]
        # The earliest moment a cancellation could have lost no Windows result.
        safe = max([merge] + [end for end, _ in windows])
        saveable += sum(end - max(start, safe) for start, end in late if end > safe) / 60
        if safe > merge:
            pending_windows += 1
            cut = any(end > merge and result == "CANCELLED" for end, result in windows)
            limit_cut += cut and timed_out
            pending_cut += cut and not timed_out
        else:
            clear += 1
    queue = [run for run in data["runs"] if run["event"] == "merge_group" and run["status"] == "completed"]
    queue_seen = queue_late = 0
    for run in queue:
        number = re.search(r"/pr-(\d+)-", run["head_branch"] or "")
        pull = by_number.get(int(number[1])) if number else None
        if pull:
            queue_seen += 1
            queue_late += when(run["updated_at"]) > when(pull["mergedAt"])
    open_minutes = [(when(pull["mergedAt"]) - when(pull["createdAt"])) / 60 for pull in by_number.values()]
    created = sorted(run["created_at"] for run in data["runs"])
    return [
        ("sample", f"{len(created)} runs, {created[0]} to {created[-1]}" if created else "no runs"),
        ("pull-request runs that finished after the merge", share(leftover, matched)),
        ("  Windows work outstanding at merge (must be kept)", share(pending_windows, leftover)),
        ("  no Windows work outstanding at merge (could be cancelled)", share(clear, leftover)),
        ("  jobs unreadable", share(unknown, leftover)),
        ("of runs with no Windows work outstanding, finished after merge",
         share(clear, matched - pending_windows - unknown)),
        ("runs cancelled with Windows work outstanding at merge", pending_cut),
        ("runs whose Windows work hit its own time limit after merge", limit_cut),
        ("runner minutes used after merge", round(minutes)),
        ("  most that a safe cancel could save", round(saveable)),
        ("queue runs that passed", share(sum(run["conclusion"] == "success" for run in queue), len(queue))),
        ("queue runs that finished after the merge", share(queue_late, queue_seen)),
        ("queue runs cancelled", sum(run["conclusion"] == "cancelled" for run in queue)),
        ("manual runs cancelled", sum(run["event"] == "workflow_dispatch" and run["conclusion"] == "cancelled"
                                      for run in data["runs"])),
        ("median minutes from opening to merge", median(open_minutes)),
        ("median seconds from push to first test job", f"{median(waits, 0)} over {len(waits)} runs"),
        *((f"pull-request runs cancelled, {name}", number) for name, number in cancelled.items()),
    ]


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--repo", default="popcre/ai-devops")
    parser.add_argument("--runs", type=int, default=1000, help="newest runs to read (GitHub returns at most 1000)")
    parser.add_argument("--since", help="only runs created at or after this UTC date or time")
    parser.add_argument("--save", help="keep the raw sample in this file")
    parser.add_argument("--load", help="use a saved sample; makes no GitHub calls")
    args = parser.parse_args()
    if args.load:
        data = json.loads(Path(args.load).read_text(encoding="utf-8"))
    else:
        data = collect(args.repo, args.runs, args.since)
        if args.save:
            Path(args.save).write_text(json.dumps(data), encoding="utf-8")
    for name, value in analyse(data):
        print(f"{name}: {value}")


if __name__ == "__main__":
    main()
