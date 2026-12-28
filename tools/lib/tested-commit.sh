#!/usr/bin/env bash
# Shared Linux and Windows test proof for fleet installs and ci-stable.
TESTED_COMMIT_REPO_OWNER="${TESTED_COMMIT_REPO_OWNER:-popcre}"
TESTED_COMMIT_REPO_NAME="${TESTED_COMMIT_REPO_NAME:-ai-devops}"
GH_BIN="${GH_BIN:-gh}"
REPO="${REPO:-.}"
PAGE="${PAGE:-12}"
PAGES="${PAGES:-4}"
TESTED_COMMIT_STARTED="$SECONDS"

# jq: one "oid<TAB>pass|skip<TAB>reason" line per commit in a tested_query answer.
# Fails on any missing or partial answer, so an unreadable result never passes.
VERDICT_JQ='
def runs($events): [.checkSuites.nodes[] | select(.workflowRun.workflow.name == "verify" and (.workflowRun.event | IN($events[])))];
# One lane of one run: its aggregate job plus the jobs that did the work.
def lane($aggregate; $work):
  . as $run | [.checkRuns.nodes[] | {name, c: (.conclusion // "RUNNING")}] as $jobs
  | [$jobs[] | select(.name == $aggregate) | .c] as $a
  | [$jobs[] | select(.name | startswith($work)) | .c] as $w
  | if any(($a + $w)[]; IN("SUCCESS", "SKIPPED", "NEUTRAL", "RUNNING") | not) then "failed"
    elif $run.status != "COMPLETED" or any(($a + $w)[]; . == "RUNNING") then "still running"
    elif ($a | length) > 0 and ($w | length) > 0 and all(($a + $w)[]; . == "SUCCESS") then "passed"
    else "skipped" end;
def linux: lane("linux-offline"; "linux-offline-shard");
def best: if length == 0 then "not found" elif any(.[]; . == "passed") then "passed"
  elif any(.[]; . == "failed") then "failed" elif any(.[]; . == "still running") then "still running" else "skipped" end;
if ((.errors // []) | length) > 0 or (.data.repository | type) != "object" then error("unreadable") else . end
| .data.repository | to_entries[] | .value
| if . == null or .oid == null or .checkSuites == null or .associatedPullRequests == null then error("incomplete") else . end
| . as $c
| [runs(["schedule", "workflow_dispatch"])[] | [linux, lane("windows-offline"; "windows-offline-complete")]] as $full
| ([runs(["merge_group"])[] | linux] | best) as $queue
| ([.associatedPullRequests.nodes[].commits.nodes[].commit | select(.tree.oid == $c.tree.oid)
    | runs(["pull_request"])[] | lane("windows-offline"; "windows-offline-section")] | best) as $win
| if any($full[]; . == ["passed", "passed"]) then ["pass", "full Linux and Windows run passed"]
  elif any($full[]; any(.[]; . == "failed")) then ["skip", "full test run failed"]
  elif $queue == "passed" and $win == "passed" then ["pass", "Linux passed in the merge queue, Windows passed on the same content in its pull request"]
  elif $queue != "passed" then ["skip", "Linux tests " + $queue]
  else ["skip", "Linux passed; Windows tests on this content " + $win] end
| [$c.oid] + . | @tsv'

# GraphQL for the test results of the commits on stdin: one request, because
# every GitHub call on this machine waits in one shared line.
tested_query() {
  local n=0 oid
  printf 'query{repository(owner:"%s",name:"%s"){' "$TESTED_COMMIT_REPO_OWNER" "$TESTED_COMMIT_REPO_NAME"
  while IFS= read -r oid; do [ -n "$oid" ] || continue; printf 'c%d:object(oid:"%s"){...C} ' "$n" "$oid"; n=$((n + 1)); done
  printf '%s' '}} fragment S on CheckSuiteConnection{nodes{status workflowRun{event workflow{name}} checkRuns(first:60,filterBy:{checkType:LATEST}){nodes{name conclusion}}}}'
  printf '%s' ' fragment C on Commit{oid tree{oid} checkSuites(first:40){...S} associatedPullRequests(first:2){nodes{commits(last:1){nodes{commit{tree{oid} checkSuites(first:40){...S}}}}}}}'
}

# Verdict lines for the commits on stdin, same order; nonzero when unreadable.
test_verdicts() {
  local oids answer out remaining
  oids="$(cat)"
  # A busy machine's shared GitHub line has taken 10 minutes (2026-12-24), so
  # all reads of one sync share 25 minutes.
  remaining=$((1500 - (SECONDS - TESTED_COMMIT_STARTED)))
  [ "$remaining" -gt 0 ] || return 1
  answer="$(timeout "$remaining" "$GH_BIN" api graphql -f query="$(tested_query <<< "$oids")")" || return 1
  out="$(jq -r "$VERDICT_JQ" <<< "$answer" 2>/dev/null | tr -d '\r')" || return 1
  [ "$(cut -f1 <<< "$out")" = "$oids" ] || return 1   # exactly the commits asked about
  printf '%s\n' "$out"
}

# Set TARGET to the newest tested origin/main commit and TARGET_WHY to its proof.
# GitHub refuses the query for 30 commits ("Resource limits exceeded"), hence pages.
# Reports failure to tested_commit_fail if the caller defines it.
# Returns 1 for no passing commit and 2 for an unreadable history or result.
pick_tested() {
  local page oids verdicts oid verdict why failure=1
  for ((page = 0; page < PAGES; page++)); do
    oids="$(git -C "$REPO" rev-list --first-parent --skip=$((page * PAGE)) -n "$PAGE" "${1:-origin/main}")" ||
      { failure=2; break; }
    [ -n "$oids" ] || break
    verdicts="$(test_verdicts <<< "$oids")" || { failure=2; break; }
    while IFS=$'\t' read -r oid verdict why; do
      if [ "$verdict" = pass ]; then TARGET="$oid"; TARGET_WHY="$why"; return 0; fi
      echo "  skipped newer ${oid:0:8}: $why"
    done <<< "$verdicts"
  done
  if declare -F tested_commit_fail >/dev/null; then tested_commit_fail "$failure"; fi
  return "$failure"
}
