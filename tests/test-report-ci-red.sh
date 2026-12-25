#!/usr/bin/env bash
# test-report-ci-red.sh — per-test reporter mode (step 1.4).
# One ci-red issue per failing test, capacity excluded, auto-close after 3 greens.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CMD="$ROOT/tools/ci/report-scheduled-failure.sh"
MOCK="$ROOT/tests/fixtures/mock-gh-ci-red.sh"
pass=0; fail=0
check() {
  if eval "$2" >/dev/null 2>&1; then printf '  ok   %s\n' "$1"; pass=$(( pass + 1 ))
  else printf '  FAIL %s\n' "$1"; fail=$(( fail + 1 )); fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
LOG="$TMP/gh.log"
cp "$MOCK" "$TMP/gh"
chmod +x "$TMP/gh"
export PATH="$TMP:$PATH" GH_LOG="$LOG"
HEAD_SHA='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'

check "reporter exists and is executable" "test -x '$CMD'"
check "reporter parses as valid bash" "bash -n '$CMD'"

# A fixed weekly tracker survives closure without creating a duplicate.
: > "$LOG"
GH_FIXTURE_TRACKER_STATE=CLOSED bash "$CMD" --run-url 'https://example/run/988' --repo o/r \
  --tracker 988 --results 'linux-offline=failure' >"$TMP/scheduled" 2>&1
check "scheduled recurrence reopens and updates the same tracker" \
  "grep -q 'issue reopen 988' '$LOG' && grep -q 'issue comment 988' '$LOG' &&
   ! grep -q 'issue create' '$LOG' && grep -q 'updated issue #988' '$TMP/scheduled'"

# One issue per failing result test.
: > "$LOG"
GH_FIXTURE_ISSUE='' bash "$CMD" --run-url 'https://example/run/1' --repo o/r \
  --per-test --results 'linux-offline=failure windows-offline=failure doc-safety=failure' \
  --pr-number 7 --head-sha "$HEAD_SHA" --event pull_request >"$TMP/out1" 2>&1
check "three result failures open three issues" \
  "test \"\$(grep -c 'opened' '$TMP/out1')\" = 3"
check "issue title is ci-red: <job>" \
  "grep 'issue create' '$LOG' | grep -q 'ci-red: linux-offline' &&
   grep 'issue create' '$LOG' | grep -q 'ci-red: windows-offline' &&
   grep 'issue create' '$LOG' | grep -q 'ci-red: doc-safety'"
check "issue body includes PR and Head SHA" \
  "grep -q 'Head SHA: .*$HEAD_SHA' '$LOG' && grep -q 'pull/7' '$LOG'"

# Capacity failures produce none.
: > "$LOG"
GH_FIXTURE_ISSUE='' bash "$CMD" --run-url 'https://example/run/2' --repo o/r \
  --per-test --results 'windows-offline=cancelled' \
  --pr-number 7 --head-sha "$HEAD_SHA" --event pull_request >"$TMP/out2" 2>&1
check "capacity failure opens no ci-red issue" \
  "! grep -q 'opened' '$TMP/out2' && ! grep -q 'issue create' '$LOG'"
check "capacity failure is reported as skipped" \
  "grep -q 'no ci-red issue' '$TMP/out2'"

# Result + capacity mix: result gets an issue, capacity does not.
: > "$LOG"
GH_FIXTURE_ISSUE='' bash "$CMD" --run-url 'https://example/run/3' --repo o/r \
  --per-test --results 'linux-offline=failure windows-offline=timed_out' \
  --pr-number 7 --head-sha "$HEAD_SHA" --event pull_request >"$TMP/out3" 2>&1
check "mixed run: result gets one issue, capacity none" \
  "test \"\$(grep -c 'opened' '$TMP/out3')\" = 1"

# Existing issue is updated, not duplicated.
: > "$LOG"
GH_FIXTURE_ISSUE='42' bash "$CMD" --run-url 'https://example/run/4' --repo o/r \
  --per-test --results 'linux-offline=failure' \
  --pr-number 7 --head-sha "$HEAD_SHA" --event pull_request >"$TMP/out4" 2>&1
check "existing ci-red issue is updated" \
  "grep -q 'updated issue #42' '$TMP/out4'"
check "update does not create a second issue" \
  "! grep -q 'opened' '$TMP/out4'"

# Green tracking: one green run adds a marker comment.
: > "$LOG"
GH_FIXTURE_ISSUE='42' GH_FIXTURE_GREEN_COUNT='1' \
  bash "$CMD" --run-url 'https://example/run/5' --repo o/r \
  --per-test --results 'linux-offline=success' --pr-number 7 --head-sha "$HEAD_SHA" --event pull_request >"$TMP/out5" 2>&1
check "green run comments on the open issue" \
  "grep -q 'issue comment 42' '$LOG' && grep -q 'ci-red-green' '$LOG'"

# Three green runs close the issue.
: > "$LOG"
GH_FIXTURE_ISSUE='42' GH_FIXTURE_GREEN_COUNT='3' \
  bash "$CMD" --run-url 'https://example/run/6' --repo o/r \
  --per-test --results 'linux-offline=success' --pr-number 7 --head-sha "$HEAD_SHA" --event pull_request >"$TMP/out6" 2>&1
check "three green runs close the issue" \
  "grep -q 'issue close 42' '$LOG' && grep -q 'closed #42' '$TMP/out6'"

# Two green runs do NOT close.
: > "$LOG"
GH_FIXTURE_ISSUE='42' GH_FIXTURE_GREEN_COUNT='2' \
  bash "$CMD" --run-url 'https://example/run/7' --repo o/r \
  --per-test --results 'linux-offline=success' --pr-number 7 --head-sha "$HEAD_SHA" --event pull_request >"$TMP/out7" 2>&1
check "two green runs do not close" \
  "! grep -q 'issue close' '$LOG'"

# Cap per run: override cap to 5; 8 result failures cap at 5.
: > "$LOG"
many=""
for i in $(seq 1 8); do many="$many job$i=failure"; done
GH_FIXTURE_ISSUE='' CI_RED_CAP=5 bash "$CMD" --run-url 'https://example/run/8' --repo o/r \
  --per-test --results "$many" --pr-number 7 --head-sha "$HEAD_SHA" --event pull_request \
  >"$TMP/out8" 2>&1
check "cap limits issues per run to 5" \
  "test \"\$(grep -c 'opened' '$TMP/out8')\" = 5"
check "cap message appears for overflow" \
  "grep -q 'cap 5 reached' '$TMP/out8'"

# ci-red label is created before attach.
: > "$LOG"
GH_FIXTURE_ISSUE='' bash "$CMD" --run-url 'https://example/run/9' --repo o/r \
  --per-test --results 'linux-offline=failure' \
  --pr-number 7 --head-sha "$HEAD_SHA" --event pull_request >"$TMP/out9" 2>&1
check "ci-red label is created before attach" \
  "grep -q 'label create ci-red' '$LOG'"

# A failed lookup cannot be treated as an empty tracker or hide later results.
: > "$LOG"
lookup_rc=0
GH_LOOKUP_FAIL_ONCE="$TMP/failed" bash "$CMD" --run-url 'https://example/run/10' --repo o/r \
  --per-test --results 'windows-offline=failure doc-safety=failure' \
  --pr-number 7 --head-sha "$HEAD_SHA" --event pull_request >"$TMP/out10" 2>&1 || lookup_rc=$?
check "a failed lookup stays visible while a later lane reports" \
  "test '$lookup_rc' = 1 && grep -q 'windows-offline: could not look up' '$TMP/out10' &&
   grep 'issue create' '$LOG' | grep -q 'ci-red: doc-safety'"
check "a failed lookup cannot create a duplicate" \
  "! grep 'issue create' '$LOG' | grep -q 'ci-red: windows-offline'"
check "dedupe uses the issue API without search indexing" \
  "grep -q 'api --paginate repos/o/r/issues?state=open&labels=ci-red' '$LOG' &&
   ! grep -q -- '--search' '$LOG'"

job='Windows "unit" \ shard=1'
: > "$LOG"
GH_FIXTURE_JOB="$job" GH_FIXTURE_ISSUE=42 GH_FIXTURE_JOBS="$job=failure" \
  bash "$CMD" --run-url example/11 --repo o/r --per-test --pr-number 7 --head-sha "$HEAD_SHA" >"$TMP/api"
check "API job names survive spaces, quotes, backslashes and equals signs" "grep -q 'updated issue #42' '$TMP/api'"

: > "$LOG"
GH_FIXTURE_ISSUE=42 bash "$CMD" --run-url example/12 --repo o/r --per-test \
  --results 'linux-offline=failure' --pr-number 8 --head-sha "$HEAD_SHA" >"$TMP/other"
check "a new fixer source supersedes the old issue without changing its receipt" \
  "grep -q 'issue create.*--label ci-red' <(tr '\n' ' ' < '$LOG') &&
   grep -q 'issue close 42.*continues at #99' '$LOG' && ! grep -q 'issue edit 42' '$LOG'"

# Shared issue keeps the fixer contract: one PR line (the latest failing PR),
# one full Head SHA, and every PR that hit the failure listed (#2400, #3415).
SHA_B='bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'
: > "$LOG"
GH_FIXTURE_ISSUE=42 GH_BODY_FILE="$TMP/edited" \
  GH_FIXTURE_BODY=$'PR: https://github.com/o/r/pull/8\r\nHead SHA: `'"$HEAD_SHA"$'`\r\nSeen on: https://github.com/o/r/pull/7\r\nSeen on: https://github.com/o/r/pull/8' \
  bash "$CMD" --run-url example/12b --repo o/r --per-test \
  --results 'linux-offline=failure' --pr-number 9 --head-sha "$SHA_B" >"$TMP/third"
check "shared issue body points the fixer at the latest failing PR" \
  "python3 - '$TMP/edited' <<'PY'
import re, sys
body = open(sys.argv[1]).read()
prs = re.findall(r'^PR:\\s*https://github\\.com/o/r/pull/(\\d+)\\s*$', body, re.M)
heads = re.findall(r'^Head SHA:\\s*\\x60?([0-9a-f]{40})\\x60?\\s*$', body, re.M)
assert prs == ['9'] and heads == ['$SHA_B'], (prs, heads)
PY"
check "shared issue body lists every PR that hit the failure" \
  "test \"\$(grep -c '^Seen on: https://github.com/o/r/pull/[789]\$' '$TMP/edited')\" = 3"

# PR 7 and PR 8 already had separate trackers. An exact source match wins
# even when GitHub lists PR 8's issue first, and greens reach all matches.
legacy_issues="$(jq -n --arg sha "$HEAD_SHA" '[
  {number: 43, title: "ci-red: linux-offline",
   body: ("PR: https://github.com/o/r/pull/8\nHead SHA: `" + $sha + "`")},
  {number: 42, title: "ci-red: linux-offline",
   body: ("PR: https://github.com/o/r/pull/7\nHead SHA: `" + $sha + "`")}
]')"
: > "$LOG"
GH_FIXTURE_ISSUES="$legacy_issues" bash "$CMD" --run-url example/legacy-red --repo o/r --per-test \
  --results 'linux-offline=failure' --pr-number 7 --head-sha "$HEAD_SHA" >"$TMP/legacy-red"
check "a recurrence updates its legacy source issue without touching the other" \
  "grep -q 'issue edit 42' '$LOG' && ! grep -Eq 'issue (edit|comment) 43|issue create' '$LOG'"

: > "$LOG"
GH_FIXTURE_ISSUES="$(jq '.[0].body += "\nSeen on: https://github.com/o/r/pull/7"' <<< "$legacy_issues")" \
  GH_FIXTURE_GREEN_COUNT=3 bash "$CMD" --run-url example/legacy-green --repo o/r --per-test \
  --results 'linux-offline=success' --pr-number 7 --head-sha "$HEAD_SHA" >"$TMP/legacy-green"
check "a green drains both legacy issues when both already list its PR" \
  "grep -q 'issue close 42' '$LOG' && grep -q 'issue close 43' '$LOG'"

: > "$LOG"
rc=0
GH_FIXTURE_ISSUES="$(jq '.[1:] | .[0].labels = [{name: "ci-red"}, {name: "fixer-done"}]' <<< "$legacy_issues")" \
  GH_FAIL_CLOSE=42 GH_BODY_FILE="$TMP/successor" \
  bash "$CMD" --run-url example/supersede --repo o/r --per-test \
  --results 'linux-offline=failure' --pr-number 8 --head-sha "$SHA_B" >"$TMP/supersede" 2>&1 || rc=$?
check "a failure on B creates a clean successor for A's handled issue" \
  "test '$rc' = 1 && grep -q '^PR: .*pull/8$' '$TMP/successor' &&
   grep -q '^Head SHA: .*$SHA_B' '$TMP/successor' &&
   grep -q '^Seen on: .*pull/7$' '$TMP/successor' &&
   grep -q 'issue create.*--label ci-red' <(tr '\n' ' ' < '$LOG') &&
   ! grep -Eq 'issue edit 42|--label fixer-done' '$LOG'"

: > "$LOG"
GH_FIXTURE_ISSUES="$(jq --rawfile body "$TMP/successor" '.[1:] +
  [{number: 99, title: "ci-red: linux-offline", body: $body}]' <<< "$legacy_issues")" \
  bash "$CMD" --run-url example/supersede-retry --repo o/r --per-test \
  --results 'linux-offline=failure' --pr-number 8 --head-sha "$SHA_B" >"$TMP/supersede-retry"
check "a recurrence retries closing the predecessor without creating another successor" \
  "grep -q 'issue edit 99' '$LOG' && grep -q 'issue close 42' '$LOG' && ! grep -q 'issue create' '$LOG'"

: > "$LOG"
GH_FIXTURE_ISSUE=42 GH_FIXTURE_GREEN_COUNT=3 \
  GH_FIXTURE_BODY=$'PR: https://github.com/o/r/pull/7\nSeen on: https://github.com/o/r/pull/8' \
  bash "$CMD" --run-url example/12c --repo o/r --per-test \
  --results 'linux-offline=success' --pr-number 10 --head-sha "$HEAD_SHA" >"$TMP/unrelated"
check "a green on an unrelated PR neither counts nor closes" \
  "! grep -q 'issue comment 42' '$LOG' && ! grep -q 'issue close' '$LOG'"

: > "$LOG"
GH_FIXTURE_ISSUE=42 \
  GH_FIXTURE_BODY=$'PR: https://github.com/o/r/pull/7\nSeen on: https://github.com/o/r/pull/8' \
  bash "$CMD" --run-url example/12d --repo o/r --per-test \
  --results 'linux-offline=success' --pr-number 8 --head-sha "$HEAD_SHA" >"$TMP/listed"
check "a green on any listed PR counts" "grep -q 'issue comment 42' '$LOG'"

: > "$LOG"
GH_FIXTURE_ISSUE=42 GH_FIXTURE_BODY='Source: scheduled run (no pull request)' \
  bash "$CMD" --run-url example/12e --repo o/r --per-test \
  --results 'linux-offline=failure' --pr-number 8 --head-sha "$HEAD_SHA" >"$TMP/sched"
check "a PR failure never joins a scheduled-source issue" \
  "grep -q 'issue create' '$LOG' && ! grep -q 'issue edit 42' '$LOG'"

: > "$LOG"
GH_FIXTURE_ISSUE=42 CI_RED_CAP=1 bash "$CMD" --run-url example/13 --repo o/r --per-test \
  --results 'new=failure linux-offline=failure' --pr-number 7 --head-sha "$HEAD_SHA" >"$TMP/cap"
check "existing failures update after the creation cap" "grep -q 'issue comment 42' '$LOG'"

: > "$LOG"
green='<!-- ci-red-green --> Green run: '
GH_FIXTURE_ISSUE=42 GH_FIXTURE_COMMENTS="$(jq -n --arg g "$green"   '[($g+"1"), ($g+"2"), "CI red: failed again", ($g+"4")] | map({body:.})')" \
  bash "$CMD" --run-url example/14 --repo o/r --per-test --results 'linux-offline=success' \
  --pr-number 7 --head-sha "$HEAD_SHA" >"$TMP/streak"
check "a later failure resets the green streak" "grep -q 'issue comment 42' '$LOG' && ! grep -q 'issue close' '$LOG'"

for source in "unknown $HEAD_SHA" "7 unknown"; do
  read -r pr sha <<< "$source"
  : > "$LOG"
  rc=0
  bash "$CMD" --run-url example/15 --repo o/r --per-test --results 'linux-offline=failure' \
    --pr-number "$pr" --head-sha "$sha" 2>"$TMP/source" || rc=$?
  check "invalid source $pr $sha cannot open an orphan" "test '$rc' = 1 && ! grep -q 'issue create' '$LOG'"
done

# Scheduled sweeps (ghost-run-sweep, runner-label-scan) have no PR: --no-pr keys on title plus scheduled-source line.
: > "$LOG"
rc=0
GH_FIXTURE_ISSUE='' bash "$CMD" --run-url example/16 --repo o/r --per-test --no-pr \
  --results 'ghost-run-sweep=failure' >"$TMP/nopr" 2>&1 || rc=$?
check "--no-pr opens a ci-red issue for a scheduled sweep" \
  "test '$rc' = 0 && grep -q 'issue create' '$LOG' && grep -q 'ci-red: ghost-run-sweep' '$LOG'"

: > "$LOG"
rc=0
GH_FIXTURE_JOB='ghost-run-sweep' GH_FIXTURE_ISSUE=42 \
  GH_FIXTURE_BODY='Source: scheduled run (no pull request)' \
  bash "$CMD" --run-url example/17 --repo o/r \
  --per-test --no-pr --results 'ghost-run-sweep=success' >"$TMP/nopr-green" 2>&1 || rc=$?
check "--no-pr clean sweep records a green run on the existing scheduled issue" \
  "test '$rc' = 0 && grep -q 'issue comment 42' '$LOG'"

: > "$LOG"
rc=0
GH_FIXTURE_JOB='ghost-run-sweep' GH_FIXTURE_ISSUE=42 GH_FIXTURE_GREEN_COUNT=3 \
  bash "$CMD" --run-url example/17b --repo o/r \
  --per-test --no-pr --results 'ghost-run-sweep=success' >"$TMP/nopr-pr-safe" 2>&1 || rc=$?
check "--no-pr green run ignores a same-title PR-sourced issue" \
  "test '$rc' = 0 && ! grep -q 'issue comment 42' '$LOG' && ! grep -q 'issue close 42' '$LOG'"

: > "$LOG"
rc=0
GH_FIXTURE_JOB='ghost-run-sweep' GH_FIXTURE_ISSUE=42 \
  bash "$CMD" --run-url example/17c --repo o/r \
  --per-test --no-pr --results 'ghost-run-sweep=failure' >"$TMP/nopr-pr-new" 2>&1 || rc=$?
check "--no-pr failure opens a new issue instead of updating a same-title PR issue" \
  "test '$rc' = 0 && grep -q 'issue create' '$LOG' && ! grep -q 'issue comment 42' '$LOG'"

: > "$LOG"
rc=0
mixed_issues="$(jq -n '[
  {number: 42, title: "ci-red: ghost-run-sweep", body: "PR: https://github.com/o/r/pull/7"},
  {number: 43, title: "ci-red: ghost-run-sweep", body: "Source: scheduled run (no pull request)"}
]')"
GH_FIXTURE_ISSUES="$mixed_issues" GH_FIXTURE_GREEN_COUNT=3 \
  bash "$CMD" --run-url example/17d --repo o/r \
  --per-test --no-pr --results 'ghost-run-sweep=success' >"$TMP/nopr-mixed-issues" 2>&1 || rc=$?
check "--no-pr closes only the scheduled issue when a same-title PR issue exists" \
  "test '$rc' = 0 && grep -q 'issue comment 43' '$LOG' && grep -q 'issue close 43' '$LOG' && ! grep -q 'issue comment 42' '$LOG' && ! grep -q 'issue close 42' '$LOG'"

: > "$LOG"
rc=0
GH_FIXTURE_JOB='ghost-run-sweep' GH_FIXTURE_ISSUE=43 \
  GH_FIXTURE_BODY=$'Source: scheduled run (no pull request)\r\nDetails' \
  bash "$CMD" --run-url example/17e --repo o/r \
  --per-test --no-pr --results 'ghost-run-sweep=success' >"$TMP/nopr-crlf" 2>&1 || rc=$?
check "--no-pr matches scheduled-source line with CRLF line endings" \
  "test '$rc' = 0 && grep -q 'issue comment 43' '$LOG'"

: > "$LOG"
rc=0
GH_FIXTURE_ISSUE=42 \
  GH_FIXTURE_BODY=$'PR: https://github.com/o/r/pull/7\r\nDetails' \
  bash "$CMD" --run-url example/17f --repo o/r \
  --per-test --results 'linux-offline=success' --pr-number 7 --head-sha "$HEAD_SHA" >"$TMP/pr-crlf" 2>&1 || rc=$?
check "PR mode matches PR line with CRLF line endings" \
  "test '$rc' = 0 && grep -q 'issue comment 42' '$LOG'"

: > "$LOG"
rc=0
bash "$CMD" --run-url example/18 --repo o/r --per-test --no-pr --pr-number 7 --head-sha "$HEAD_SHA" \
  --results 'ghost-run-sweep=failure' >"$TMP/nopr-mixed" 2>&1 || rc=$?
check "--no-pr refuses a PR source" "test '$rc' = 1 && ! grep -q 'issue create' '$LOG'"

# Merge evidence (#3985): pending opens nothing; missing and failed each open
# their own issue; a verified group is a green run for both.
evidence() { # evidence <job result> <state> : reports it as verify.yml does
  : > "$LOG"
  results="$(bash "$ROOT/tools/ci/merge-evidence-results.sh" "$1" "$2")"
  [ -z "$results" ] || GH_FIXTURE_ISSUE='' bash "$CMD" --run-url example/19 --repo o/r \
    --per-test --no-pr --results "$results" >/dev/null 2>&1
}
evidence success pending
check "pending merge evidence opens no issue" "! grep -q 'issue create' '$LOG'"
evidence failure superseded
check "a rebuilt merge group opens no issue" "! grep -q 'issue create' '$LOG'"
evidence failure missing
check "missing merge evidence opens its own issue with the run link" \
  "grep -q 'issue create.*ci-red: merge-evidence-missing' '$LOG' && grep -q 'example/19' '$LOG' && ! grep -q 'merge-evidence-failed' '$LOG'"
evidence failure failed
check "failed merge evidence opens its own issue" \
  "grep -q 'issue create.*ci-red: merge-evidence-failed' '$LOG' && ! grep -q 'merge-evidence-missing' '$LOG'"
evidence failure ''
check "an evidence job that stopped without a state is missing evidence" "grep -q 'ci-red: merge-evidence-missing' '$LOG'"
check "verified merge evidence is a green run for both" \
  "test \"\$(bash '$ROOT/tools/ci/merge-evidence-results.sh' success verified)\" = 'merge-evidence-missing=success merge-evidence-failed=success'"

# The weekly incident closes itself after a complete clean run, and only then.
: > "$LOG"
GH_FIXTURE_TRACKER_STATE=OPEN bash "$CMD" --run-url example/20 --repo o/r --tracker 988 \
  --results 'linux-offline=success windows-offline-complete=success' >"$TMP/clean" 2>&1
check "a complete clean scheduled run closes the open incident" "grep -q 'issue close 988' '$LOG' && ! grep -q 'issue comment' '$LOG'"
: > "$LOG"
GH_FIXTURE_TRACKER_STATE=CLOSED bash "$CMD" --run-url example/21 --repo o/r --tracker 988 \
  --results 'linux-offline=success windows-offline-complete=success' >"$TMP/clean" 2>&1
check "a clean run leaves a closed incident alone" "! grep -Eq 'issue (close|reopen|comment|create)' '$LOG'"
: > "$LOG"
GH_FIXTURE_TRACKER_STATE=OPEN bash "$CMD" --run-url example/22 --repo o/r --tracker 988 \
  --results 'linux-offline=success windows-offline-complete=skipped' >"$TMP/partial" 2>&1
check "an incomplete run neither closes nor reopens the incident" "! grep -Eq 'issue (close|reopen|comment|create)' '$LOG'"
: > "$LOG"
bash "$CMD" --run-url example/23 --repo o/r --tracker 988 --results 'linux-offline=timed_out' >"$TMP/slow" 2>&1
check "a timed-out scheduled run is reported as capacity, not a broken test" \
  "grep -q 'timeout-capacity' '$LOG' && ! grep -q 'Action label: .result' '$LOG'"

for wf in "$ROOT/.github/workflows/ghost-run-sweep.yml" "$ROOT/.github/workflows/runner-label-scan.yml"; do
  check "scheduled workflow $(basename "$wf") passes --per-test --no-pr" \
    "grep -Fq 'report-scheduled-failure.sh' '$wf' && grep -Fq -- '--per-test' '$wf' && grep -Fq -- '--no-pr' '$wf'"
done

printf 'report-ci-red: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
