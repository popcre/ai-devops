#!/usr/bin/env bash
# test-ai-merge-group-evidence.sh — the merge-queue evidence gate is fail-closed.
#
# The failure being guarded: issue #204 took the long Windows jobs off the
# merge queue and left the Windows proof resting on the pull-request run of the
# queued head commit. Nothing checked that the run existed, matched the commit,
# finished, or passed. These cases prove the gate refuses each of those, and
# that it accepts only complete, matching, successful evidence.
#
# Everything runs offline against stub GitHub responses and real Git fixtures.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CMD="$ROOT/bin/ai-merge-group-evidence"
export AI_DEVOPS_TEST_MODE=1
export AI_TASK_GATES_MODE=none
pass=0; fail=0
check() {
  if eval "$2" >/dev/null 2>&1; then printf '  ok   %s\n' "$1"; pass=$(( pass + 1 ))
  else printf '  FAIL %s\n' "$1"; fail=$(( fail + 1 )); fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
windows_fixture=0
case "$(uname -s 2>/dev/null || true)" in
  MINGW*|MSYS*|CYGWIN*)
    windows_fixture=1
    FIXTURE_ACL_ROOT="$(cygpath -w "$TMP")" powershell.exe -NoProfile -NonInteractive \
      -Command '$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value; & icacls.exe "$env:FIXTURE_ACL_ROOT" /inheritance:r /grant:r ("*" + $sid + ":(OI)(CI)(F)") | Out-Null; exit $LASTEXITCODE' || exit 1
    ;;
esac
export AI_GH_STATE_DIR="$TMP/gh-state" AI_GH_MIN_SPACING_SECONDS=0 AI_GH_QUOTA_PROBE_SECONDS=off
mkdir -p "$TMP/bin" "$TMP/repo"
git -C "$TMP/repo" init -q
git -C "$TMP/repo" config user.name Test
git -C "$TMP/repo" config user.email test@example.com
printf 'base\n' > "$TMP/repo/README.md"
git -C "$TMP/repo" add README.md
git -C "$TMP/repo" commit -qm base
BASE_SHA="$(git -C "$TMP/repo" rev-parse HEAD)"
mkdir -p "$TMP/repo/bin"
printf '#!/bin/sh\nexit 0\n' > "$TMP/repo/bin/ai-example"
git -C "$TMP/repo" add bin/ai-example
git -C "$TMP/repo" commit -qm code
GOOD_HEAD="$(git -C "$TMP/repo" rev-parse HEAD)"
mkdir -p "$TMP/repo/docs"
git -C "$TMP/repo" mv bin/ai-example docs/example.md
git -C "$TMP/repo" commit -qm rename-code-to-doc
RENAME_HEAD="$(git -C "$TMP/repo" rev-parse HEAD)"
git -C "$TMP/repo" checkout -qb prose "$BASE_SHA"
mkdir -p "$TMP/repo/docs"
printf 'prose only\n' > "$TMP/repo/docs/queue-note.md"
git -C "$TMP/repo" add docs/queue-note.md
git -C "$TMP/repo" commit -qm prose
PROSE_HEAD="$(git -C "$TMP/repo" rev-parse HEAD)"
git -C "$TMP/repo" checkout -qb mixed "$GOOD_HEAD"
mkdir -p "$TMP/repo/docs"
printf 'mixed docs\n' > "$TMP/repo/docs/mixed.md"
git -C "$TMP/repo" add docs/mixed.md
git -C "$TMP/repo" commit -qm mixed
MIXED_HEAD="$(git -C "$TMP/repo" rev-parse HEAD)"
git -C "$TMP/repo" checkout -qb skill "$BASE_SHA"
mkdir -p "$TMP/repo/skills/example"
printf 'skill instructions\n' > "$TMP/repo/skills/example/SKILL.md"
git -C "$TMP/repo" add skills/example/SKILL.md
git -C "$TMP/repo" commit -qm skill
SKILL_HEAD="$(git -C "$TMP/repo" rev-parse HEAD)"

# The stubs read their answers from files, so each case sets the world it wants
# without a network call. HEAD_SHA empty means "the pull request cannot be read".
write_stubs() {
  cat > "$TMP/bin/gh" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
  "auth token") printf 'fixture-repository-token\n' ;;
  "run list") cat "$STUB_DIR/runs" ;;
  "run view") cat "$STUB_DIR/jobs" ;;
  "api graphql")
    if [[ "$*" == *statusCheckRollup* ]]; then cat "$STUB_DIR/cancel-policy"; exit 0; fi
    state="$STUB_DIR/queue_state"
    if [ -f "$STUB_DIR/queue-read" ] && [ -f "$STUB_DIR/queue-after" ]; then state="$STUB_DIR/queue-after"; fi
    if [ -f "$STUB_DIR/graph-errors" ]; then
      printf '%s\n' '{"data":{"repository":{"pullRequest":{"headRefOid":"deadbeef"}}},"errors":[{"message":"partial"}]}'
    else
      IFS='|' read -r head queue base < "$state"
      jq -nc --arg head "$head" --arg queue "$queue" --arg base "$base" \
        '{data:{repository:{pullRequest:{headRefOid:$head,baseRefOid:$base,mergeQueueEntry:{headCommit:{oid:$queue}}}}}}'
    fi
    : > "$STUB_DIR/queue-read" ;;
  "api --paginate") cat "$STUB_DIR/cancel-jobs" ;;
  api\ *)
    if [[ "$*" == *actions/workflows/* ]]; then cat "$STUB_DIR/cancel-workflow"
    elif [[ "$*" == *--jq* ]]; then jq -r .run_attempt "$STUB_DIR/cancel-run"
    else cat "$STUB_DIR/cancel-run"; fi ;;
  *) exit 1 ;;
esac
STUB
  chmod +x "$TMP/bin/gh"
}
write_stubs
export STUB_DIR="$TMP"
export GITHUB_OUTPUT="$TMP/job-output"
RUN() { (cd "$TMP/repo" && PATH="$TMP/bin:$PATH" bash "$CMD" "$@" 2>&1); }

REF='refs/heads/gh-readonly-queue/main/pr-357-b418c2c25ffe877fd3c3987b0aad68483f382078'
set_world() {
  rm -f "$TMP/queue-read" "$TMP/queue-after" "$TMP/graph-errors"
  printf '%s|%s|%s\n' "$1" "$2" "${5:-$BASE_SHA}" > "$TMP/queue_state"
  printf '%s' "$3" > "$TMP/runs"
  printf '%s' "$4" > "$TMP/jobs"
}

check "the evidence gate exists and is executable" "test -x '$CMD'"
check "it parses as valid bash" "bash -n '$CMD'"

set_world "$GOOD_HEAD" deadbeef "$(printf '9001\tcompleted\tsuccess\n')" "$(printf 'windows-offline\tsuccess\nlinux-offline\tsuccess\n')"

OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
check "matching, complete, successful evidence is accepted" \
  "test '$RC' -eq 0 && printf '%s' \"\$OUT\" | grep -q 'verified by'"
check 'merge proof reads entered the shared gate' '[ -f "$AI_GH_STATE_DIR/last_call_ms" ]'
touch "$TMP/graph-errors"
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops)"; RC=$?
check 'GraphQL partial errors cannot prove queue identity' '[ "$RC" -ne 0 ]'
rm -f "$TMP/graph-errors" "$TMP/queue-read"

# A configuration or usage mistake must never read as evidence, so it exits 2,
# distinct from the exit 1 that means 'the evidence is not good enough'.
OUT="$(RUN --merge-group-sha deadbeef)"; RC=$?
check "a missing merge-group ref is a configuration error, not a pass" "test '$RC' -eq 2"
OUT="$(RUN --ref "$REF")"; RC=$?
check "a missing merge-group commit is a configuration error, not a pass" "test '$RC' -eq 2"
OUT="$(RUN --ref refs/heads/main --merge-group-sha deadbeef)"; RC=$?
check "a ref that is not a merge-queue ref is refused" \
  "test '$RC' -eq 2 && printf '%s' \"\$OUT\" | grep -q 'not a merge-queue ref'"
OUT="$(RUN --ref 'refs/heads/gh-readonly-queue/main/pr-abc-1234' --merge-group-sha deadbeef)"; RC=$?
check "a ref with no readable pull-request number is refused" "test '$RC' -eq 2"

set_world '' deadbeef '' ''
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops)"; RC=$?
check "an unreadable pull-request head is a configuration error, not a pass" "test '$RC' -eq 2"

# This workflow must still be the live queue entry for the named PR.
set_world "$GOOD_HEAD" aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa "$(printf '9001\tcompleted\tsuccess\n')" ''
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops)"; RC=$?
check "evidence from a superseded merge-group workflow is rejected as stale" \
  "test '$RC' -eq 1 && printf '%s' \"\$OUT\" | grep -q 'not workflow commit'"
check "a rebuilt merge group is recorded as superseded" "tail -1 '$GITHUB_OUTPUT' | grep -qx 'state=superseded'"

# After the merge the queue entry is gone: nothing left to read, not a failure (#3985).
set_world "$GOOD_HEAD" '' "$(printf '9001\tcompleted\tsuccess\n')" ''
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --accept-pending)"; RC=$?
check "a queue entry already gone is recorded as missing evidence" \
  "test '$RC' -eq 1 && printf '%s' \"\$OUT\" | grep -q 'no readable live merge-queue entry' && tail -1 '$GITHUB_OUTPUT' | grep -qx 'state=missing'"

set_world "$GOOD_HEAD" deadbeef '' ''
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops)"; RC=$?
check "silence is not evidence: no run at all is rejected" \
  "test '$RC' -eq 1 && printf '%s' \"\$OUT\" | grep -q 'no verify.yml run exists'"
check "no run at all is recorded as missing evidence" "tail -1 '$GITHUB_OUTPUT' | grep -qx 'state=missing'"

set_world "$GOOD_HEAD" deadbeef "$(printf '9001\tin_progress\t\n')" ''
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops)"; RC=$?
check "an unfinished run is not evidence" \
  "test '$RC' -eq 1 && printf '%s' \"\$OUT\" | grep -q 'not evidence'"

# plan_ci-process-repair.md step 1.1: an unfinished pull-request run is "evidence
# pending", not a failure, but only when the caller opts in. Direct callers keep
# the fail-closed exit codes above.
set_world "$GOOD_HEAD" deadbeef "$(printf '9001\tin_progress\t\n')" ''
export GITHUB_STEP_SUMMARY="$TMP/step-summary"; : > "$GITHUB_STEP_SUMMARY"
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --accept-pending)"; RC=$?
check "an unfinished run is evidence pending, not a failure, with --accept-pending" \
  "test '$RC' -eq 0 && printf '%s' \"\$OUT\" | grep -q 'evidence pending'"
check "the pending note reaches the job summary" \
  "grep -q 'evidence pending' '$TMP/step-summary'"
unset GITHUB_STEP_SUMMARY

OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --accept-pending --require windows-offline)"; RC=$?
check "pending required Windows coverage is reported pending, never verified" "test '$RC' -eq 0 && tail -1 '$GITHUB_OUTPUT' | grep -qx 'state=pending' && printf '%s' \"\$OUT\" | grep -q 'still pending: windows-offline'"

set_world "$GOOD_HEAD" deadbeef "$(printf '9001\tin_progress\t\n')" "$(printf 'windows-offline\tfailure\tcompleted\nlinux-offline\tpending\tin_progress\n')"
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --accept-pending --require windows-offline)"; RC=$?
check "failed Windows coverage is rejected while Linux is still running" \
  "test '$RC' -eq 1 && printf '%s' \"\$OUT\" | grep -q 'required job windows-offline concluded failure'"

set_world "$GOOD_HEAD" deadbeef "$(printf '9001\tcompleted\tfailure\n')" ''
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --accept-pending)"; RC=$?
check "a finished run that failed stays red even with --accept-pending" \
  "test '$RC' -eq 1 && printf '%s' \"\$OUT\" | grep -q 'concluded failure'"
check "a run that failed is recorded as failed evidence" "tail -1 '$GITHUB_OUTPUT' | grep -qx 'state=failed'"

set_world "$GOOD_HEAD" deadbeef "$(printf '9001\tin_progress\t\n')" ''
OUT="$(RUN --ref "$REF" --merge-group-sha aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --repo popcre/ai-devops --accept-pending)"; RC=$?
check "a mismatched commit stays red even with --accept-pending" "test '$RC' -ne 0"

set_world "$GOOD_HEAD" deadbeef "$(printf '9002\tin_progress\t\n9001\tcompleted\tsuccess\n')" "$(printf 'windows-offline\tsuccess\n')"
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline --accept-pending)"; RC=$?
check "a completed run on the same head commit is used instead of a pending rerun" \
  "test '$RC' -eq 0 && printf '%s' \"\$OUT\" | grep -q 'verified by'"
check "verified evidence reaches the workflow" "tail -1 '$GITHUB_OUTPUT' | grep -qx 'state=verified'"
OUT="$(GITHUB_ACTIONS=true GITHUB_OUTPUT='' RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline --accept-pending)"; RC=$?
check "missing Actions output fails the evidence job before the workflow fallback" "test '$RC' -eq 2"

set_world "$GOOD_HEAD" deadbeef "$(printf '9001\tcompleted\tfailure\n')" ''
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops)"; RC=$?
check "a failed run is not evidence" "test '$RC' -eq 1"

set_world "$GOOD_HEAD" deadbeef "$(printf '9001\tcompleted\tsuccess\n')" "$(printf 'linux-offline\tsuccess\n')"
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
check "a run that never ran a required job is rejected" \
  "test '$RC' -eq 1 && printf '%s' \"\$OUT\" | grep -q 'never ran the required job'"

set_world "$GOOD_HEAD" deadbeef "$(printf '9001\tcompleted\tsuccess\n')" "$(printf 'windows-offline\tskipped\n')"
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
check "a required job that was skipped is rejected, not read as success" \
  "test '$RC' -eq 1 && printf '%s' \"\$OUT\" | grep -q 'concluded skipped'"

set_world "$GOOD_HEAD" deadbeef "$(printf '9001\tcompleted\tsuccess\n')" ''
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
check "a run reporting no jobs cannot confirm coverage" "test '$RC' -eq 1"

# Two runs on the same commit: the older one failing must not be papered over
# by a newer success, because a failure on that commit is a real signal.
set_world "$GOOD_HEAD" deadbeef "$(printf '9002\tcompleted\tsuccess\n9001\tcompleted\tfailure\n')" ''
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops)"; RC=$?
check "a failed earlier run on the same commit still rejects" "test '$RC' -eq 1"

set_world "$PROSE_HEAD" deadbeef "$(printf '9001\tcompleted\tsuccess\n')" "$(printf 'windows-offline\tskipped\n')"
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
check "real prose-only changes accept intentionally skipped Windows safety" "test '$RC' -eq 0 && printf '%s' \"\$OUT\" | grep -q prose"

for strict_head in "$GOOD_HEAD" "$MIXED_HEAD" "$SKILL_HEAD"; do
  set_world "$strict_head" deadbeef "$(printf '9001\tcompleted\tsuccess\n')" "$(printf 'windows-offline\tskipped\n')"
  OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
  check "code, mixed changes and skill Markdown still require successful safety proof" "test '$RC' -eq 1 && printf '%s' \"\$OUT\" | grep -q 'concluded skipped'"
done
set_world "$RENAME_HEAD" deadbeef "$(printf '9001\tcompleted\tsuccess\n')" "$(printf 'windows-offline\tskipped\n')" "$GOOD_HEAD"
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
check "moving a script into docs cannot hide its deleted code path" "test '$RC' -eq 1 && printf '%s' \"\$OUT\" | grep -q 'concluded skipped'"

set_world "$PROSE_HEAD" deadbeef "$(printf '9001\tcompleted\tsuccess\n')" "$(printf 'linux-offline\tsuccess\n')"
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
check "prose never excuses missing required job evidence" "test '$RC' -eq 1 && printf '%s' \"\$OUT\" | grep -q 'never ran the required job'"
set_world "$PROSE_HEAD" deadbeef "$(printf '9001\tcompleted\tsuccess\n')" "$(printf 'windows-offline\tfailure\n')"
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
check "prose never excuses a failed required job" "test '$RC' -eq 1 && printf '%s' \"\$OUT\" | grep -q 'concluded failure'"
set_world "$PROSE_HEAD" deadbeef "$(printf '9001\tcompleted\tsuccess\n')" "$(printf 'other-required-job\tskipped\n')"
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require other-required-job)"; RC=$?
check "prose allowance applies only to intentionally skipped Windows jobs" "test '$RC' -eq 1"

set_world "$BASE_SHA" deadbeef "$(printf '9001\tcompleted\tsuccess\n')" "$(printf 'windows-offline\tskipped\n')"
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
check "empty changes do not invent prose-only coverage" "test '$RC' -eq 1 && printf '%s' \"\$OUT\" | grep -q 'diff is empty'"
set_world "$PROSE_HEAD" deadbeef "$(printf '9001\tcompleted\tsuccess\n')" "$(printf 'windows-offline\tskipped\n')" aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
check "unavailable exact base refuses the skip allowance" "test '$RC' -eq 1 && printf '%s' \"\$OUT\" | grep -q 'diff is unavailable'"
for changed_state in "$GOOD_HEAD|deadbeef|$BASE_SHA" "$PROSE_HEAD|deadbeef|$GOOD_HEAD" "$PROSE_HEAD|changed-group|$BASE_SHA"; do
  set_world "$PROSE_HEAD" deadbeef "$(printf '9001\tcompleted\tsuccess\n')" "$(printf 'windows-offline\tskipped\n')"
  printf '%s\n' "$changed_state" > "$TMP/queue-after"
  OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
  check "head, base or queue movement invalidates path classification" "test '$RC' -eq 1 && printf '%s' \"\$OUT\" | grep -q 'changed during path classification'"
done

ADV_JOBS="$(printf 'windows-offline\tsuccess\tcompleted\nlinux-offline\tsuccess\tcompleted\nfast-classifier / select\tsuccess\tcompleted\nfast-classifier / validate\tsuccess\tcompleted\nverification-closure\tsuccess\tcompleted\n')"
STALE_WARP_JOBS="$(printf '%s' "$ADV_JOBS" | sed '/verification-closure/a windows-offline-warpbuild-proof (3)\tpending\tqueued')"
set_world "$GOOD_HEAD" deadbeef "$(printf '9001\tqueued\t\n')" "$STALE_WARP_JOBS"
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
check "queued job from the retired WarpBuild lane fails closed" "test '$RC' -eq 1"
GROK_PENDING_JOBS="$(printf '%s' "$ADV_JOBS" | sed '/verification-closure/a windows-reviewer-fallback-grok\tpending\tqueued')"
set_world "$GOOD_HEAD" deadbeef "$(printf '9001\tqueued\t\n')" "$GROK_PENDING_JOBS"
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
check "queued advisory Grok review does not stall complete evidence" "test '$RC' -eq 0 && printf '%s' \"\$OUT\" | grep -q 'advisory'"
GROK_IN_PROGRESS_JOBS="$(printf '%s' "$ADV_JOBS" | sed '/verification-closure/a windows-reviewer-fallback-grok\tpending\tin_progress')"
set_world "$GOOD_HEAD" deadbeef "$(printf '9001\tin_progress\t\n')" "$GROK_IN_PROGRESS_JOBS"
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
check "in-progress advisory Grok review does not stall complete evidence" "test '$RC' -eq 0 && printf '%s' \"\$OUT\" | grep -q 'advisory'"
for mutation in closure-pending closure-missing required-pending required-failed core-missing; do
  jobs="$GROK_PENDING_JOBS"
  case "$mutation" in
    closure-pending) jobs="$(printf '%s' "$jobs" | sed 's/verification-closure\tsuccess\tcompleted/verification-closure\tpending\tqueued/')" ;;
    closure-missing) jobs="$(printf '%s' "$jobs" | sed '/verification-closure/d')" ;;
    required-pending) jobs="$(printf '%s' "$jobs" | sed 's/linux-offline\tsuccess\tcompleted/linux-offline\tpending\tin_progress/')" ;;
    required-failed) jobs="$(printf '%s' "$jobs" | sed 's/windows-offline\tsuccess\tcompleted/windows-offline\tfailure\tcompleted/')" ;;
    core-missing) jobs="$(printf '%s' "$jobs" | sed '/^linux-offline\t/d')" ;;
  esac
  set_world "$GOOD_HEAD" deadbeef "$(printf '9001\tqueued\t\n')" "$jobs"
  OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
  check "advisory allowance remains fail-closed for $mutation" "test '$RC' -eq 1"
done
for mutation in required-pending required-failed; do
  jobs="$GROK_PENDING_JOBS"
  case "$mutation" in
    required-pending) jobs="$(printf '%s' "$jobs" | sed 's/linux-offline\tsuccess\tcompleted/linux-offline\tpending\tin_progress/')" ;;
    required-failed) jobs="$(printf '%s' "$jobs" | sed 's/windows-offline\tsuccess\tcompleted/windows-offline\tfailure\tcompleted/')" ;;
  esac
  set_world "$GOOD_HEAD" deadbeef "$(printf '9001\tqueued\t\n')" "$jobs"
  OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
  check "pending Grok does not weaken required-job rejection for $mutation" "test '$RC' -eq 1"
done

# Real helper/cache/pager against exact same-run GitHub response fixtures.
export AI_PR_WAIT_TEST_CONTEXT_KEY=merge-group-policy-test
export AI_PR_WAIT_SNAPSHOT_DIR="$TMP/pr-cache"
set_cancel_world() {
  local jobs
  jobs="$(printf 'verification-closure\tsuccess\tcompleted\nlinux-offline\tsuccess\tcompleted\nfast-classifier / select\tsuccess\tcompleted\nfast-classifier / validate\tsuccess\tcompleted\nwindows-offline\tsuccess\tcompleted\ndoc-safety\tsuccess\tcompleted\nwindows-reviewer-fallback-grok\tcancelled\tcompleted\n')"
  set_world "$GOOD_HEAD" deadbeef "$(printf '9001\tcompleted\tcancelled\n')" "$jobs"
  jq -nc --arg head "$GOOD_HEAD" '{id:9001,head_sha:$head,head_repository:{full_name:"popcre/ai-devops"},repository:{full_name:"popcre/ai-devops"},event:"pull_request",status:"completed",conclusion:"cancelled",run_attempt:1,workflow_id:90}' > "$TMP/cancel-run"
  jq -nc '{id:90,path:".github/workflows/verify.yml"}' > "$TMP/cancel-workflow"
  printf '%s' "$jobs" | jq -Rsc --arg head "$GOOD_HEAD" 'split("\n")|map(select(length>0)|split("\t"))|to_entries|map({id:(.key+100),name:.value[0],conclusion:.value[1],status:.value[2],run_id:9001,run_attempt:1,head_sha:$head})|[{total_count:length,jobs:.}]' > "$TMP/cancel-jobs"
  jq -nc --arg head "$GOOD_HEAD" '{data:{repository:{pullRequest:{state:"OPEN",isInMergeQueue:true,headRefOid:$head,commits:{nodes:[{commit:{oid:$head,statusCheckRollup:{state:"FAILURE",contexts:{totalCount:1,pageInfo:{hasPreviousPage:false,startCursor:null},nodes:[{name:"windows-reviewer-fallback-grok",conclusion:"CANCELLED",status:"COMPLETED",detailsUrl:"https://github.com/popcre/ai-devops/actions/runs/9001/job/106",isRequired:false}]}}}}]}}}}}' > "$TMP/cancel-policy"
}
set_cancel_world
OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
if [ "$RC" -ne 0 ]; then printf "new cancellation case: %s\n" "$OUT" >&2; fi
check "completed run with genuine required successes and exact same-run nonrequired cancellation passes" "test '$RC' -eq 0 && printf '%s' \"\$OUT\" | grep -q 'non-required cancellations'"
# Simulated Windows shell: a python3 shim must only be probed, never handed
# to singleflight; Python older than 3.10 and a missing cygpath must refuse.
if [ "$windows_fixture" -eq 0 ]; then
  real_python="$(command -v python3)"; win="$TMP/fakewin"; mkdir -p "$win"
  printf '#!/bin/sh\necho MINGW64_NT-10.0\n' > "$win/uname"
  printf '#!/bin/sh\nfor a; do last="$a"; done; printf "%%s\\n" "$last"\n' > "$win/cygpath"
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/shim.log"\nexec "%s" "$@"\n' "$win" "$real_python" > "$win/python3"
  chmod +x "$win/uname" "$win/cygpath" "$win/python3"
  set_cancel_world; : > "$win/shim.log"
  OUT="$(PATH="$win:$PATH" RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
  check "Windows run passes the native interpreter, not the python3 shim" "test '$RC' -eq 0 && test -s '$win/shim.log' && ! grep -qv version_info '$win/shim.log'"
  printf '#!/bin/sh\ncase "$*" in *version_info*) exit 1;; esac\nexec "%s" "$@"\n' "$real_python" > "$win/python3"
  set_cancel_world
  OUT="$(PATH="$win:$PATH" RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
  check "Windows run refuses a Python older than 3.10" "test '$RC' -ne 0"
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$real_python" > "$win/python3"; rm "$win/cygpath"
  set_cancel_world
  OUT="$(PATH="$win:$PATH" RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
  check "Windows run without cygpath says so" "test '$RC' -ne 0 && printf '%s' \"\$OUT\" | grep -q 'cygpath not found'"
fi
for mutation in required unknown duplicate wrong-job wrong-head wrong-run wrong-event wrong-workflow wrong-attempt missing-closure cancelled-safety failed-job incomplete-page group-change; do
  set_cancel_world
  case "$mutation" in
    required) jq '.data.repository.pullRequest.commits.nodes[0].commit.statusCheckRollup.contexts.nodes[0].isRequired=true' "$TMP/cancel-policy" > "$TMP/change"; mv "$TMP/change" "$TMP/cancel-policy" ;;
    unknown) jq 'del(.data.repository.pullRequest.commits.nodes[0].commit.statusCheckRollup.contexts.nodes[0].isRequired)' "$TMP/cancel-policy" > "$TMP/change"; mv "$TMP/change" "$TMP/cancel-policy" ;;
    duplicate) jq '.data.repository.pullRequest.commits.nodes[0].commit.statusCheckRollup.contexts |= (.nodes += [.nodes[0]]|.totalCount=2)' "$TMP/cancel-policy" > "$TMP/change"; mv "$TMP/change" "$TMP/cancel-policy" ;;
    wrong-job) jq '.data.repository.pullRequest.commits.nodes[0].commit.statusCheckRollup.contexts.nodes[0].detailsUrl="https://github.com/popcre/ai-devops/actions/runs/9001/job/999"' "$TMP/cancel-policy" > "$TMP/change"; mv "$TMP/change" "$TMP/cancel-policy" ;;
    wrong-head) jq '.data.repository.pullRequest.commits.nodes[0].commit.oid="wrong"' "$TMP/cancel-policy" > "$TMP/change"; mv "$TMP/change" "$TMP/cancel-policy" ;;
    wrong-run) jq '.id=9002' "$TMP/cancel-run" > "$TMP/change"; mv "$TMP/change" "$TMP/cancel-run" ;;
    wrong-event) jq '.event="workflow_dispatch"' "$TMP/cancel-run" > "$TMP/change"; mv "$TMP/change" "$TMP/cancel-run" ;;
    wrong-workflow) jq '.path=".github/workflows/foreign.yml"' "$TMP/cancel-workflow" > "$TMP/change"; mv "$TMP/change" "$TMP/cancel-workflow" ;;
    wrong-attempt) jq '.[0].jobs[0].run_attempt=2' "$TMP/cancel-jobs" > "$TMP/change"; mv "$TMP/change" "$TMP/cancel-jobs" ;;
    missing-closure) jq '.[0].jobs |= map(select(.name!="verification-closure"))|.[0].total_count=6' "$TMP/cancel-jobs" > "$TMP/change"; mv "$TMP/change" "$TMP/cancel-jobs" ;;
    cancelled-safety) jq '.[0].jobs[4].conclusion="cancelled"' "$TMP/cancel-jobs" > "$TMP/change"; mv "$TMP/change" "$TMP/cancel-jobs" ;;
    failed-job) jq '.[0].jobs[6].conclusion="failure"' "$TMP/cancel-jobs" > "$TMP/change"; mv "$TMP/change" "$TMP/cancel-jobs" ;;
    incomplete-page) jq '.[0].total_count=8' "$TMP/cancel-jobs" > "$TMP/change"; mv "$TMP/change" "$TMP/cancel-jobs" ;;
    group-change) printf '%s|changed|%s\n' "$GOOD_HEAD" "$BASE_SHA" > "$TMP/queue-after" ;;
  esac
  OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
  check "same-run advisory cancellation remains fail-closed for $mutation" "test '$RC' -eq 1"
done

# Exercise the real production context reader; no test context override.
unset AI_PR_WAIT_TEST_CONTEXT_KEY
export AI_PR_WAIT_SNAPSHOT_DIR="$TMP/production-cache"
if [ "$windows_fixture" -eq 1 ]; then
  mkdir -p "$TMP/production-state/identities" || exit 1
else
  mkdir -m 700 -p "$TMP/production-state/identities" || exit 1
fi
export AI_GH_STATE_DIR="$TMP/production-state"
for identity in missing unknown; do
  set_cancel_world
  if [ "$identity" = unknown ]; then
    fixture_hash="$(printf 'fixture-repository-token\n' | sha256sum | cut -d' ' -f1)"
    fixture_key="$(printf '3 github.com %s' "$fixture_hash" | sha256sum | cut -d' ' -f1)"
    printf 'unknown 1\n' > "$AI_GH_STATE_DIR/identities/$fixture_key"
    printf '%064d\n' 0 > "$AI_GH_STATE_DIR/principal-salt"
    if [ "$windows_fixture" -eq 0 ]; then
      chmod 600 "$AI_GH_STATE_DIR/identities/$fixture_key" "$AI_GH_STATE_DIR/principal-salt" || exit 1
    fi
  fi
  # Live-shaped 35 jobs, preserving the six original mandatory successes.
  jq --arg head "$GOOD_HEAD" '.[0].jobs += [range(107;135)|{id:.,name:("section-"+tostring),status:"completed",conclusion:"success",run_id:9001,run_attempt:1,head_sha:$head}]|.[0].total_count=35' "$TMP/cancel-jobs" > "$TMP/change"; mv "$TMP/change" "$TMP/cancel-jobs"
  OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
  check "production $identity identity uses uncached complete policy with 35 genuine-shaped jobs" "test '$RC' -eq 0 && test ! -e '$AI_PR_WAIT_SNAPSHOT_DIR'"
  for mutation in unknown wrong-head; do
    cp "$TMP/cancel-policy" "$TMP/restore-policy"
    if [ "$mutation" = unknown ]; then jq 'del(.data.repository.pullRequest.commits.nodes[0].commit.statusCheckRollup.contexts.nodes[0].isRequired)' "$TMP/cancel-policy" > "$TMP/change"
    else jq '.data.repository.pullRequest.headRefOid="wrong"' "$TMP/cancel-policy" > "$TMP/change"; fi
    mv "$TMP/change" "$TMP/cancel-policy"
    OUT="$(RUN --ref "$REF" --merge-group-sha deadbeef --repo popcre/ai-devops --require windows-offline)"; RC=$?
    check "production $identity identity still refuses $mutation policy" "test '$RC' -eq 1"
    mv "$TMP/restore-policy" "$TMP/cancel-policy"
  done
 done

printf '\n%s passed, %s failed, 0 skipped\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
