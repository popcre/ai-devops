#!/usr/bin/env bash
# test-ai-pr-wait.sh — bin/ai-pr-wait exists, refuses bad input, and is the only
# way this repository waits on a pull request.
#
# The failure being guarded: a session that hand-rolls `gh pr view <n> --json
# state` in a loop cannot see a merge-queue ejection, because an ejected pull
# request stays OPEN. On 2026-08-28 that wasted about five hours on PR #142.
# These checks run offline; nothing here contacts GitHub.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CMD="$ROOT/bin/ai-pr-wait"
PYTHON_RUNNER=''
for candidate in python3 python; do
  if command -v "$candidate" >/dev/null 2>&1 && "$candidate" -c 'import sys; sys.exit(sys.version_info < (3, 10))' >/dev/null 2>&1; then PYTHON_RUNNER="$(command -v "$candidate")"; break; fi
done
[ -n "$PYTHON_RUNNER" ] || { printf 'Python 3.10 or newer is required\n' >&2; exit 2; }
# The wait behaviour below is what these cases are about, so the task gate is
# switched off for them and exercised on its own at the end of this file.
export AI_DEVOPS_TEST_MODE=1
export AI_TASK_GATES_MODE=none
pass=0; fail=0
check() {
  if eval "$2" >/dev/null 2>&1; then printf '  ok   %s\n' "$1"; pass=$(( pass + 1 ))
  else printf '  FAIL %s\n' "$1"; fail=$(( fail + 1 )); fi
}

check "the pull-request waiter exists and is executable" "test -x '$CMD'"
check "it parses as valid bash" "bash -n '$CMD'"

OUT="$(bash "$CMD" 2>&1)"; RC=$?
check "a missing pull request number is refused, not waited on" \
  "test '$RC' -eq 3 && printf '%s' \"$OUT\" | grep -q 'pull request number'"

OUT="$(bash "$CMD" not-a-number 2>&1)"; RC=$?
check "a non-numeric pull request number is refused" "test '$RC' -eq 3"

# --timeout-minutes defaults to 60 so a background wait needs no flag.
check "--timeout-minutes defaults to 60" "grep -q '^TIMEOUT_MINUTES=60$' '$CMD'"
OUT="$(bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 2>&1)"; RC=$?
check "--timeout-minutes without a value is refused immediately" \
  "test '$RC' -eq 3 && printf '%s' \"$OUT\" | grep -q 'requires a value'"

OUT="$(bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 0 2>&1)"; RC=$?
check "a zero deadline is refused" "test '$RC' -eq 3 && printf '%s' \"$OUT\" | grep -q 'positive whole number'"
OUT="$(bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 00 2>&1)"; RC=$?
check "a zero-prefixed zero deadline is refused" "test '$RC' -eq 3"
OUT="$(bash "$CMD" 1 --repo popcre/ai-devops --interval 00 2>&1)"; RC=$?
check "a zero-prefixed zero interval is refused" "test '$RC' -eq 3"
OUT="$(bash "$CMD" 1 --repo popcre/ai-devops --api-timeout-seconds 00 2>&1)"; RC=$?
check "a zero-prefixed API timeout is refused" "test '$RC' -eq 3"
for OPTION in --repo --timeout-minutes --interval --api-timeout-seconds; do
  OUT="$(bash "$CMD" 1 "$OPTION" 2>&1)"; RC=$?
  check "$OPTION without a value is refused immediately" \
    "test '$RC' -eq 3 && printf '%s' \"$OUT\" | grep -q 'requires a value'"
done

case "$(uname -s 2>/dev/null || true)" in
  MINGW*|MSYS*|CYGWIN*) export TMPDIR="$HOME" ;;
esac
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT
case "$(uname -s 2>/dev/null || true)" in
  MINGW*|MSYS*|CYGWIN*)
    # The cache helper rejects an ancestor with inherited write access for
    # other users. Prepare the disposable root before opening any fixture cache.
    FIXTURE_ACL_ROOT="$(cygpath -w "$TMP")" powershell.exe -NoProfile -NonInteractive \
      -Command '$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value; & icacls.exe "$env:FIXTURE_ACL_ROOT" /inheritance:r /grant:r ("*" + $sid + ":(OI)(CI)(F)") | Out-Null; exit $LASTEXITCODE' \
      || { echo "setup: could not make $TMP private (needs cygpath, powershell.exe and icacls.exe)" >&2; exit 1; }
    AI_TEST_BASH="$(cygpath -w "$BASH")"
    export AI_TEST_BASH
    ;;
esac
mkdir -p "$TMP/bin"
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
[ -z "${AI_PR_WAIT_TEST_MARKER:-}" ] || : > "$AI_PR_WAIT_TEST_MARKER"
exit 1
EOF
cat > "$TMP/bin/date" <<'EOF'
#!/usr/bin/env bash
state="${AI_PR_WAIT_TEST_CLOCK:?}"
count="$(cat "$state" 2>/dev/null || printf 0)"
count=$(( count + 1 )); printf '%s\n' "$count" > "$state"
if [ "$count" -le 3 ]; then printf '1000\n'; else printf '1060\n'; fi
EOF
chmod +x "$TMP/bin/gh" "$TMP/bin/date"
check "fixture resolves its exact gh stub" \
  "test \"$(PATH="$TMP/bin:$PATH" command -v gh)\" = '$TMP/bin/gh'"
mkdir -p "$TMP/no-throttle"
cp "$CMD" "$TMP/no-throttle/ai-pr-wait"
OUT="$(AI_PR_WAIT_TEST_MARKER="$TMP/no-throttle-called" PATH="$TMP/bin:$PATH" bash "$TMP/no-throttle/ai-pr-wait" 1 --repo popcre/ai-devops --timeout-minutes 1 2>&1)"; RC=$?
check "a missing throttle refuses the wait before any direct gh call" \
  "test '$RC' -eq 3 && printf '%s' \"$OUT\" | grep -q 'ai-gh throttle is missing; no GitHub call was made' && test ! -e '$TMP/no-throttle-called'"
sed -n '/^capture_local_end(){/,/^}/p' "$CMD" > "$TMP/local-end-helper.sh"
check "missing telemetry helper skips the local end read without changing status" \
  "GH_COST_READY=0 PR_WAIT_RECEIPT_ID='' PR_WAIT_LOCAL_OUTPUT_FAILED=0 bash -c 'source \"$TMP/local-end-helper.sh\"; capture_local_end'"
OUT="$(AI_GH_STATE_DIR="$TMP/transient-duration-state" AI_PR_WAIT_TEST_CLOCK="$TMP/clock" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 60 2>&1)"; RC=$?
check "repeated API failure still exits at the deadline" \
  "test '$RC' -eq 2 && printf '%s' \"$OUT\" | grep -q 'could not be read before the 1m deadline'"
if [ -r /proc/uptime ]; then
  check 'transient-read deadline records the successful terminal boundary' \
    "jq -se '[.[]|select(.schema==5)] | length == 1 and .[0].unknown_reason == \"source_unknown\" and .[0].acceptance == \"qualified\" and .[0].end_monotonic_ms != null' '$TMP/transient-duration-state/measurements/'*.jsonl"
fi

# A recorded machine-wide back-off: the throttle exits 75 without calling GitHub,
# and ai-pr-wait treats it as temporary and gives up only at its deadline.
mkdir -p "$TMP/bo-state"; echo $(( $(date +%s) + 3600 )) > "$TMP/bo-state/backoff_until"
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
: > "${AI_PR_WAIT_TEST_MARKER:?}"
echo '{}'
EOF
chmod +x "$TMP/bin/gh"; rm -f "$TMP/clock" "$TMP/bo-called"
OUT="$(AI_DEVOPS_TEST_MODE=1 AI_GH_STATE_DIR="$TMP/bo-state" AI_PR_WAIT_TEST_MARKER="$TMP/bo-called" AI_PR_WAIT_TEST_CLOCK="$TMP/clock" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 60 2>&1)"; RC=$?
check "a throttle back-off (exit 75) is temporary: GitHub is not called and the wait ends at its deadline" \
  "test ! -e '$TMP/bo-called' && test '$RC' -eq 2 && printf '%s' \"$OUT\" | grep -q 'transient'"

cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
count="$(cat "${AI_PR_WAIT_TEST_MARKER:?}" 2>/dev/null || printf 0)"
count=$(( count + 1 )); printf '%s\n' "$count" > "$AI_PR_WAIT_TEST_MARKER"
if [ "$count" -eq 1 ]; then
  printf '%s\n' 'temporary upstream reset' >&2
  exit 1
fi
printf '%s\n' '{"data":{"repository":{"pullRequest":{"state":"MERGED","isInMergeQueue":false,"mergeCommit":{"oid":"retry123"},"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"SUCCESS","contexts":{"nodes":[]}}}}]}}}}}'
EOF
cat > "$TMP/bin/date" <<'EOF'
#!/usr/bin/env bash
printf '1000\n'
EOF
cat > "$TMP/bin/sleep" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$TMP/bin/gh" "$TMP/bin/date" "$TMP/bin/sleep"
rm -f "$TMP/transient-called"
OUT="$(AI_DEVOPS_TEST_MODE=1 AI_PR_WAIT_TEST_TRACE="$TMP/transient-trace" AI_PR_WAIT_TEST_MARKER="$TMP/transient-called" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 1 2>&1)"; RC=$?
check "a transient read reports its cause and elapsed time, then recovers" \
  "test '$RC' -eq 0 && test \"$(cat "$TMP/transient-called")\" -eq 2 && printf '%s' \"$OUT\" | grep -q 'after [0-9][0-9]*s (transient: temporary upstream reset); retrying' && printf '%s' \"$OUT\" | grep -q 'MERGED  merge commit retry123' && ! printf '%s' \"$OUT\" | grep -q 'deadline - giving up'"

cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
: > "${AI_PR_WAIT_TEST_MARKER:?}"
sleep 300
EOF
cat > "$TMP/bin/date" <<'EOF'
#!/usr/bin/env bash
state="${AI_PR_WAIT_TEST_CLOCK:?}"
count="$(cat "$state" 2>/dev/null || printf 0)"
count=$(( count + 1 )); printf '%s\n' "$count" > "$state"
if [ "$count" -le 3 ]; then printf '1000\n'; else printf '1060\n'; fi
EOF
rm -f "$TMP/bin/sleep"
rm -f "$TMP/clock"
SECONDS=0
OUT="$(AI_DEVOPS_TEST_MODE=1 AI_PR_WAIT_TEST_TRACE="$TMP/hung-trace" AI_PR_WAIT_TEST_MARKER="$TMP/hung-called" AI_PR_WAIT_TEST_CLOCK="$TMP/clock" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 60 --api-timeout-seconds 1 2>&1)"; RC=$?
ELAPSED=$SECONDS
check "a hung GitHub request is killed inside the overall deadline" \
  "test -f '$TMP/hung-called' && test '$RC' -eq 2 && test '$ELAPSED' -lt 20 && printf '%s' \"$OUT\" | grep -q 'could not be read before the 1m deadline'"

cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
: > "${AI_PR_WAIT_TEST_MARKER:?}"
printf '%s\n' "${AI_GH_CALLER:-unset}" > "$AI_PR_WAIT_TEST_TRACE.caller"
printf '%s\n' '{"data":{"repository":{"pullRequest":{"state":"MERGED","isInMergeQueue":false,"mergeCommit":{"oid":"abc123"},"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"SUCCESS","contexts":{"nodes":[]}}}}]}}}}}'
EOF
rm -f "$TMP/clock"
SECONDS=0
OUT="$(AI_DEVOPS_TEST_MODE=1 AI_PR_WAIT_TEST_TRACE="$TMP/fast-trace" AI_PR_WAIT_TEST_MARKER="$TMP/fast-called" AI_PR_WAIT_TEST_CLOCK="$TMP/clock" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --api-timeout-seconds 5 2>&1)"; RC=$?
ELAPSED=$SECONDS
[ "$RC" -eq 0 ] || printf '  diagnostic: fast request rc=%s elapsed=%ss resolved=%s child=%s stderr=%s output=%s\n' "$RC" "$ELAPSED" "$(cat "$TMP/fast-trace.resolved" 2>/dev/null || printf missing)" "$(cat "$TMP/fast-trace.child" 2>/dev/null || printf missing)" "$(cat "$TMP/fast-trace.stderr" 2>/dev/null || printf missing)" "$OUT" >&2
check "a fast successful request returns without an orphan timer" \
  "test -f '$TMP/fast-called' && test '$RC' -eq 0 && test '$ELAPSED' -lt 15 && printf '%s' \"$OUT\" | grep -q 'MERGED  merge commit abc123' && ! grep -q '( sleep \"\$limit\"' '$CMD'"
check "PR waiter labels only its GitHub transport invocation" \
  "grep -qx ai-pr-wait '$TMP/fast-trace.caller' && ! grep -Eq '^ *export .*AI_GH_CALLER=' '$CMD'"

cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
count="$(cat "${AI_PR_WAIT_TEST_MARKER:?}" 2>/dev/null || printf 0)"
printf '%s\n' "$(( count + 1 ))" > "$AI_PR_WAIT_TEST_MARKER"
printf '%s\n' '{"data":{"repository":{"pullRequest":{"state":"OPEN","headRefOid":"abc123","isInMergeQueue":false,"mergeCommit":null,"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"PENDING","contexts":{"totalCount":0,"pageInfo":{"hasPreviousPage":false,"startCursor":null},"nodes":[]}}}}]}}}}}'
EOF
cat > "$TMP/bin/date" <<'EOF'
#!/usr/bin/env bash
state="${AI_PR_WAIT_TEST_CLOCK:?}"
count="$(cat "$state" 2>/dev/null || printf 0)"
count=$(( count + 1 )); printf '%s\n' "$count" > "$state"
if [ "$count" -le 4 ]; then printf '1000\n'; else printf '1060\n'; fi
EOF
cat > "$TMP/bin/sleep" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$TMP/bin/gh" "$TMP/bin/date" "$TMP/bin/sleep"
rm -f "$TMP/clock" "$TMP/deadline-called"
OUT="$(AI_PR_WAIT_TEST_MARKER="$TMP/deadline-called" AI_PR_WAIT_TEST_CLOCK="$TMP/clock" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 60 2>&1)"; RC=$?
check "deadline after a proven pending read is not mislabeled as an API failure" \
  "test '$RC' -eq 2 && test \"$(cat "$TMP/deadline-called")\" -eq 1 && printf '%s' \"$OUT\" | grep -q 'still in progress after 1m' && ! printf '%s' \"$OUT\" | grep -q 'could not read PR'"

# Plan #1881 step 2.2: --fit-tool-call caps a long deadline at 9 minutes so one
# run fits a 10-minute tool call, and its timeout names the exact rerun. The
# clock jumps 9m30s: past a 9-minute cap, well short of the 30 minutes asked.
mkdir -p "$TMP/fitbin"
sed 's/1060/1570/' "$TMP/bin/date" > "$TMP/fitbin/date"; chmod +x "$TMP/fitbin/date"
rm -f "$TMP/clock" "$TMP/fit-called"
OUT="$(AI_PR_WAIT_TEST_MARKER="$TMP/fit-called" AI_PR_WAIT_TEST_CLOCK="$TMP/clock" PATH="$TMP/fitbin:$TMP/bin:$PATH" timeout 120 bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 30 --fit-tool-call --interval 60 2>&1)"; RC=$?
check "--fit-tool-call caps a 30-minute deadline at 9 minutes" \
  "test '$RC' -eq 2 && printf '%s' \"$OUT\" | grep -q 'still in progress after 9m'"
check "--fit-tool-call timeout prints one STILL-WAITING line with the same command" \
  "test \"\$(printf '%s\n' \"$OUT\" | grep -c '^STILL-WAITING ')\" -eq 1 && printf '%s' \"$OUT\" | grep -qx 'STILL-WAITING pr=1 state=OPEN rerun: ai-pr-wait 1 --repo popcre/ai-devops --timeout-minutes 30 --fit-tool-call --interval 60'"
rm -f "$TMP/clock" "$TMP/fit-called"
OUT="$(AI_PR_WAIT_TEST_MARKER="$TMP/fit-called" AI_PR_WAIT_TEST_CLOCK="$TMP/clock" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 60 2>&1)"; RC=$?
check "without --fit-tool-call there is no STILL-WAITING line" \
  "test '$RC' -eq 2 && ! printf '%s' \"$OUT\" | grep -q STILL-WAITING"

check "it exits on an ejection instead of waiting" \
  "grep -q 'EJECTED from the merge queue' '$CMD'"
check "it exits on a failing check instead of waiting" \
  "grep -q 'failing checks and will not merge' '$CMD'"
check "it has its own deadline so it can never wait forever" \
  "grep -q 'giving up rather than waiting silently' '$CMD'"
# Execute the taxonomy the waiter uses — a grep cannot prove the carve-out.
TAX="$ROOT/tools/ci/action-taxonomy.sh"
tax() { bash "$TAX" "$@"; }
check "the waiter's action taxonomy classifies timeout as capacity/infra" \
  "test \"$(tax check TIMED_OUT windows-offline)\" = 'capacity/infra'"
check "the waiter's action taxonomy classifies CANCELLED as capacity/infra" \
  "test \"$(tax check CANCELLED windows-offline)\" = 'capacity/infra'"
check "the waiter's action taxonomy never labels empty verdict as result" \
  "test \"$(tax check FAILURE empty-report 'empty report')\" = 'review-step' && test \"$(tax review empty-report)\" = 'review-step'"
check "the waiter reports action labels and the empty-verdict carve-out" \
  "grep -q 'action=\$action' '$CMD' && grep -q 'never reddens the PR test verdict' '$CMD' && grep -q 'action-taxonomy' '$CMD'"

# The guard that actually prevents a repeat: no other file may hand-roll the
# blind wait loop. Matches a `gh pr view ... state` inside a shell loop.
STRAYS="$(cd "$ROOT" && git grep -l -E "gh pr view[^\\n]*--json[^\\n]*state" -- \
  ':!tests/test-ai-pr-wait.sh' ':!bin/ai-pr-wait' ':!*.md' 2>/dev/null | \
  while read -r f; do grep -qE '^\s*(while|until)\b' "$f" && printf '%s ' "$f"; done)"
check "nothing else in the repository hand-rolls a pull-request wait loop" \
  "test -z '$STRAYS'"

# --------------------------------------------------------------------------
# Task gate. A documentation-only pull request waits like any other: the merge
# queue lands it when green. Plain `gh pr merge` enqueues it (never `--admin`
# or `--squash`; the queue refuses them). Review is advice, never required (#2041).
# --------------------------------------------------------------------------
GR="$TMP/gated"; mkdir -p "$GR"; git -C "$GR" init -q --initial-branch=main
git -C "$GR" config user.name Test; git -C "$GR" config user.email t@example.com
git -C "$GR" remote add origin 'https://github.com/popcre/ai-devops.git'
printf 'base\n' > "$GR/README.md"; git -C "$GR" add -A; git -C "$GR" commit -qm init
printf 'a note\n' > "$GR/docs.md"
export AI_TASK_GATES_DIR="$TMP/gates"
( cd "$GR" && "$ROOT/bin/ai-task-gates" start --class prose --reason 'documentation only' ) >/dev/null 2>&1

# The gate allows pr-wait for prose: the wait starts normally (reaches the
# API stub and times out, not a gate refusal). The stale squash-admin
# instruction must never appear.
GATE_OUT="$TMP/gate-prose.txt"
( cd "$GR" && AI_TASK_GATES_MODE=standard AI_PR_WAIT_TEST_MARKER="$TMP/gate-prose-called" AI_PR_WAIT_TEST_CLOCK="$TMP/gate-prose-clock" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 60 ) >"$GATE_OUT" 2>&1; RC=$?
check "a documentation-only pull request starts a normal wait (gate allows pr-wait)" \
  "test '$RC' -eq 2 && test -e '$TMP/gate-prose-called' && ! grep -qF 'no wait was started' '$GATE_OUT'"
check "the waiter never prints the stale squash-admin instruction" \
  "! grep -qF -- 'gh pr merge --squash --admin' '$GATE_OUT'"
check "the waiter does not refuse prose with a doc-safety shortcut" \
  "! grep -qF 'doc-safety passed on this tree' '$GATE_OUT'"

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-reviewer-approval.sh"
export AI_REVIEW_LIFECYCLE_DIR="$TMP/review-lifecycle"
LIB_REVIEWER_APPROVAL_BIN="$ROOT/bin"
appr_file(){ mint_reviewer_approval "$TMP" "$1" plan-review; }
WAIT_APPROVAL="$(appr_file "$GR" pr-wait "$ROOT/bin/ai-task-gates")"
OUT="$( cd "$GR" && AI_TASK_GATES_MODE=standard AI_PR_WAIT_TEST_MARKER="$TMP/approval-called" AI_PR_WAIT_TEST_CLOCK="$TMP/approval-clock" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 60 --reviewer-approval "$WAIT_APPROVAL" 2>&1 )"; RC=$?
check "a wait with a reviewer approval reaches the normal checks (gate allows pr-wait)" \
  "test '$RC' -eq 2 && test -e '$TMP/approval-called'"

printf 'select 1;\n' > "$GR/migration.sql"
OUT="$( cd "$GR" && AI_TASK_GATES_MODE=standard bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 2>&1 )"; RC=$?
check "work that outgrew its declared class still refuses the wait" \
  "test '$RC' -eq 3 && printf '%s' \"$OUT\" | grep -q migration.sql"
rm -f "$GR/migration.sql"

# A branch rebuilt from newer main must be judged against its real base - the
# merge base with origin/main - never the worktree's original commit recorded
# at task start. Otherwise the wait is refused over a file main changed and
# this pull request never touched (#6319:
# supabase/tests/mg_category_taxonomy_contracts.sql).
RB="$TMP/rebuilt"; mkdir -p "$RB"; git -C "$RB" init -q --initial-branch=main
git -C "$RB" config user.name Test; git -C "$RB" config user.email t@example.com
git -C "$RB" remote add origin 'https://github.com/popcre/ai-devops.git'
printf 'base\n' > "$RB/README.md"; git -C "$RB" add -A; git -C "$RB" commit -qm init
git -C "$RB" update-ref refs/remotes/origin/main "$(git -C "$RB" rev-parse main)"
( cd "$RB" && "$ROOT/bin/ai-task-gates" start --class prose --reason 'documentation only' ) >/dev/null 2>&1
git -C "$RB" checkout -qb pr-branch
printf 'a note\n' > "$RB/docs.md"; git -C "$RB" add docs.md; git -C "$RB" commit -qm 'prose change'
git -C "$RB" checkout -q main
mkdir -p "$RB/supabase/tests"; printf 'select 1;\n' > "$RB/supabase/tests/mg_category_taxonomy_contracts.sql"
git -C "$RB" add supabase; git -C "$RB" commit -qm 'main moves on'
git -C "$RB" update-ref refs/remotes/origin/main "$(git -C "$RB" rev-parse main)"
git -C "$RB" checkout -q pr-branch
git -C "$RB" merge -q --no-edit main
GATE_OUT="$TMP/gate-rebuilt.txt"
( cd "$RB" && AI_TASK_GATES_MODE=standard AI_PR_WAIT_TEST_MARKER="$TMP/gate-rebuilt-called" AI_PR_WAIT_TEST_CLOCK="$TMP/gate-rebuilt-clock" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 60 ) >"$GATE_OUT" 2>&1; RC=$?
check "a branch rebuilt from newer main starts a normal wait on its real base" \
  "test '$RC' -eq 2 && test -e '$TMP/gate-rebuilt-called' && ! grep -q mg_category_taxonomy_contracts.sql '$GATE_OUT' && ! grep -qF 'no wait was started' '$GATE_OUT'"

# Two independent waiters start together on one PR. The shared first status
# response is OPEN, and each retains its own deadline result.
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf 'x\n' >> "${AI_PR_WAIT_TEST_MARKER:?}"
/bin/sleep 0.3
printf '%s\n' '{"data":{"repository":{"pullRequest":{"state":"OPEN","headRefOid":"shared-head","isInMergeQueue":false,"mergeCommit":null,"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"PENDING","contexts":{"totalCount":0,"pageInfo":{"hasPreviousPage":false,"startCursor":null},"nodes":[]}}}}]}}}}}'
EOF
cat > "$TMP/bin/date" <<'EOF'
#!/usr/bin/env bash
state="${AI_PR_WAIT_TEST_CLOCK:?}"
count="$(cat "$state" 2>/dev/null || printf 0)"
count=$(( count + 1 )); printf '%s\n' "$count" > "$state"
if [ "$count" -le 3 ]; then printf '1000\n'; else printf '1060\n'; fi
EOF
chmod +x "$TMP/bin/gh" "$TMP/bin/date"
rm -f "$TMP/shared-calls" "$TMP/shared-clock-a" "$TMP/shared-clock-b"
AI_TASK_GATES_MODE=none AI_PR_WAIT_TEST_CONTEXT_KEY='host credential principal scopes-a' \
  AI_PR_WAIT_SNAPSHOT_DIR="$TMP/pr-status" AI_GH_STATE_DIR="$TMP/shared-throttle" \
  AI_PR_WAIT_TEST_MARKER="$TMP/shared-calls" AI_PR_WAIT_TEST_CLOCK="$TMP/shared-clock-a" \
  PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 1 >"$TMP/shared-a.out" 2>&1 & shared_a=$!
AI_TASK_GATES_MODE=none AI_PR_WAIT_TEST_CONTEXT_KEY='host credential principal scopes-a' \
  AI_PR_WAIT_SNAPSHOT_DIR="$TMP/pr-status" AI_GH_STATE_DIR="$TMP/shared-throttle" \
  AI_PR_WAIT_TEST_MARKER="$TMP/shared-calls" AI_PR_WAIT_TEST_CLOCK="$TMP/shared-clock-b" \
  PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 1 >"$TMP/shared-b.out" 2>&1 & shared_b=$!
wait "$shared_a"; shared_a_rc=$?
wait "$shared_b"; shared_b_rc=$?
check "two simultaneous first waiters share one complete upstream read and keep independent deadlines" \
  "test '$shared_a_rc' -eq 2 && test '$shared_b_rc' -eq 2 && test \"\$(wc -l < '$TMP/shared-calls')\" -eq 1 && grep -q 'still in progress' '$TMP/shared-a.out' && grep -q 'still in progress' '$TMP/shared-b.out'"

# After both waiters have seen queue membership, their next concurrent demand
# must use one fresh complete response. Each still decides its own terminal
# result; a queued snapshot from the previous poll cannot prove ejection.
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf 'x\n' >> "${AI_PR_WAIT_TEST_MARKER:?}"
count="$(wc -l < "$AI_PR_WAIT_TEST_MARKER")"
/bin/sleep 0.3
if [ "$count" -eq 1 ]; then
  state=OPEN; queued=true; merge=null
else
  state="${AI_PR_WAIT_TEST_TERMINAL:?}"; queued=false; merge=null
  [ "$state" != MERGED ] || merge='{"oid":"done"}'
  [ "$state" != EJECTED ] || state=OPEN
fi
printf '{"data":{"repository":{"pullRequest":{"state":"%s","headRefOid":"h1","isInMergeQueue":%s,"mergeCommit":%s,"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"PENDING","contexts":{"totalCount":0,"pageInfo":{"hasPreviousPage":false,"startCursor":null},"nodes":[]}}}}]}}}}}\n' "$state" "$queued" "$merge"
EOF
cat > "$TMP/bin/date" <<'EOF'
#!/usr/bin/env bash
state="${AI_PR_WAIT_TEST_CLOCK:?}"
count="$(cat "$state" 2>/dev/null || printf 0)"
count=$(( count + 1 )); printf '%s\n' "$count" > "$state"
if [ "$count" -lt 40 ]; then printf '1000\n'; else printf '1060\n'; fi
EOF
cat > "$TMP/bin/sleep" <<'EOF'
#!/usr/bin/env bash
/bin/sleep 0.1
EOF
chmod +x "$TMP/bin/gh" "$TMP/bin/date" "$TMP/bin/sleep"
for terminal in MERGED CLOSED EJECTED; do
  rm -f "$TMP/queued-$terminal-calls" "$TMP/queued-$terminal-a.clock" "$TMP/queued-$terminal-b.clock"
  AI_PR_WAIT_TEST_CONTEXT_KEY='host credential principal scopes-a' \
    AI_PR_WAIT_SNAPSHOT_DIR="$TMP/queued-$terminal-snapshots" AI_GH_STATE_DIR="$TMP/queued-$terminal-throttle" \
    AI_PR_WAIT_TEST_TERMINAL="$terminal" AI_PR_WAIT_TEST_MARKER="$TMP/queued-$terminal-calls" \
    AI_PR_WAIT_TEST_CLOCK="$TMP/queued-$terminal-a.clock" PATH="$TMP/bin:$PATH" \
    bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 1 >"$TMP/queued-$terminal-a.out" 2>&1 & queued_a=$!
  AI_PR_WAIT_TEST_CONTEXT_KEY='host credential principal scopes-a' \
    AI_PR_WAIT_SNAPSHOT_DIR="$TMP/queued-$terminal-snapshots" AI_GH_STATE_DIR="$TMP/queued-$terminal-throttle" \
    AI_PR_WAIT_TEST_TERMINAL="$terminal" AI_PR_WAIT_TEST_MARKER="$TMP/queued-$terminal-calls" \
    AI_PR_WAIT_TEST_CLOCK="$TMP/queued-$terminal-b.clock" PATH="$TMP/bin:$PATH" \
    bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 1 >"$TMP/queued-$terminal-b.out" 2>&1 & queued_b=$!
  wait "$queued_a"; queued_a_rc=$?
  wait "$queued_b"; queued_b_rc=$?
  expected_rc=1; [ "$terminal" != MERGED ] || expected_rc=0
  check "two queued waiters share one fresh $terminal read and retain terminal outcomes" \
    "test '$queued_a_rc' -eq '$expected_rc' && test '$queued_b_rc' -eq '$expected_rc' && test \"\$(wc -l < '$TMP/queued-$terminal-calls')\" -eq 2 && grep -q '$terminal' '$TMP/queued-$terminal-a.out' && grep -q '$terminal' '$TMP/queued-$terminal-b.out'"
done
rm -f "$TMP/bin/sleep"

cat > "$TMP/bin/date" <<'EOF'
#!/usr/bin/env bash
state="${AI_PR_WAIT_TEST_CLOCK:?}"
count="$(cat "$state" 2>/dev/null || printf 0)"
count=$(( count + 1 )); printf '%s\n' "$count" > "$state"
if [ "$count" -lt 20 ]; then printf '1000\n'; else printf '1060\n'; fi
EOF
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf 'x\n' >> "${AI_PR_WAIT_TEST_MARKER:?}"
[ -z "${AI_PR_WAIT_TEST_PAGED_DELAY:-}" ] || /bin/sleep "$AI_PR_WAIT_TEST_PAGED_DELAY"
[[ "$*" == *'rateLimit{cost remaining resetAt}'* ]] || { printf 'missing same-response quota fields\n' >&2; exit 9; }
if [[ "$*" == *'before:"older"'* ]]; then
  head=h1; [ "${AI_PR_WAIT_TEST_BAD_PAGE:-0}" != 1 ] || head=h2
  printf '{"data":{"repository":{"pullRequest":{"headRefOid":"%s","commits":{"nodes":[{"commit":{"statusCheckRollup":{"contexts":{"totalCount":1,"pageInfo":{"hasPreviousPage":false,"startCursor":null},"nodes":[{"name":"older failure","conclusion":"FAILURE"}]}}}}]}}}}}\n' "$head" |
    jq -c '.data.repository.pullRequest.commits.nodes[0].commit.oid=.data.repository.pullRequest.headRefOid | .data.rateLimit={cost:5,remaining:4992,resetAt:"2026-09-28T05:00:00Z"}'
elif [[ "$*" == *before:* ]]; then
  printf '%s\n' 'unexpected GraphQL cursor encoding' >&2
  exit 9
else
  printf '%s\n' '{"data":{"repository":{"pullRequest":{"state":"OPEN","headRefOid":"h1","isInMergeQueue":false,"mergeCommit":null,"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"PENDING","contexts":{"totalCount":1,"pageInfo":{"hasPreviousPage":true,"startCursor":"older"},"nodes":[]}}}}]}}}}}' |
    jq -c '.data.rateLimit={cost:3,remaining:4997,resetAt:"2026-09-28T05:00:00Z"}'
fi
EOF
chmod +x "$TMP/bin/gh" "$TMP/bin/date"
rm -f "$TMP/paged-calls" "$TMP/paged-clock"
OUT="$(AI_PR_WAIT_TEST_MARKER="$TMP/paged-calls" AI_PR_WAIT_TEST_CLOCK="$TMP/paged-clock" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 1 2>&1)"; RC=$?
check "a failure on a previous check page remains terminal after complete pagination" \
  "test '$RC' -eq 1 && test \"\$(wc -l < '$TMP/paged-calls')\" -eq 2 && printf '%s' \"$OUT\" | grep -q 'older failure' && ! printf '%s' \"$OUT\" | grep -q 'unexpected GraphQL cursor encoding'"

rm -f "$TMP/paged-shared-calls" "$TMP/paged-shared-a.clock" "$TMP/paged-shared-b.clock"
paged_context="v1:$(printf '%064d' 0)"
AI_PR_WAIT_TEST_CONTEXT_KEY="$paged_context" \
  AI_PR_WAIT_SNAPSHOT_DIR="$TMP/paged-shared-snapshots" AI_GH_STATE_DIR="$TMP/paged-shared-throttle" \
  AI_PR_WAIT_TEST_PAGED_DELAY=0.3 AI_PR_WAIT_TEST_MARKER="$TMP/paged-shared-calls" \
  AI_PR_WAIT_TEST_CLOCK="$TMP/paged-shared-a.clock" PATH="$TMP/bin:$PATH" \
  bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 1 >"$TMP/paged-shared-a.out" 2>&1 & paged_a=$!
AI_PR_WAIT_TEST_CONTEXT_KEY="$paged_context" \
  AI_PR_WAIT_SNAPSHOT_DIR="$TMP/paged-shared-snapshots" AI_GH_STATE_DIR="$TMP/paged-shared-throttle" \
  AI_PR_WAIT_TEST_PAGED_DELAY=0.3 AI_PR_WAIT_TEST_MARKER="$TMP/paged-shared-calls" \
  AI_PR_WAIT_TEST_CLOCK="$TMP/paged-shared-b.clock" PATH="$TMP/bin:$PATH" \
  bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 1 >"$TMP/paged-shared-b.out" 2>&1 & paged_b=$!
wait "$paged_a"; paged_a_rc=$?
wait "$paged_b"; paged_b_rc=$?
check "two waiters share one complete multi-page failure read" \
  "test '$paged_a_rc' -eq 1 && test '$paged_b_rc' -eq 1 && test \"\$(wc -l < '$TMP/paged-shared-calls')\" -eq 2 && grep -q 'older failure' '$TMP/paged-shared-a.out' && grep -q 'older failure' '$TMP/paged-shared-b.out'"
check "two-page upstream refresh records each page cost once and no follower cost" \
  "'$PYTHON_RUNNER' '$ROOT/tools/github-requests/report.py' '$TMP/paged-shared-throttle/measurements' | jq -e '.observed_graphql_cost_records == 2 and .observed_graphql_points == 8 and .linked_graphql_points == 8 and .completed_workflow_receipts == 2 and .observed_graphql_windows_local_only[0].min_remaining == 4992' && ! grep -q '$paged_context' <('$PYTHON_RUNNER' '$ROOT/tools/github-requests/report.py' '$TMP/paged-shared-throttle/measurements')"

cat > "$TMP/bin/date" <<'EOF'
#!/usr/bin/env bash
state="${AI_PR_WAIT_TEST_CLOCK:?}"
count="$(cat "$state" 2>/dev/null || printf 0)"
count=$(( count + 1 )); printf '%s\n' "$count" > "$state"
if [ "$count" -lt 30 ]; then printf '1000\n'; else printf '1060\n'; fi
EOF
cat > "$TMP/bin/sleep" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$TMP/bin/date" "$TMP/bin/sleep"
rm -f "$TMP/paged-bad-clock" "$TMP/paged-bad-calls"
OUT="$(AI_PR_WAIT_TEST_CONTEXT_KEY='host credential principal scopes-a' \
  AI_PR_WAIT_SNAPSHOT_DIR="$TMP/paged-bad-snapshots" AI_GH_STATE_DIR="$TMP/paged-bad-throttle" \
  AI_PR_WAIT_TEST_BAD_PAGE=1 AI_PR_WAIT_TEST_MARKER="$TMP/paged-bad-calls" \
  AI_PR_WAIT_TEST_CLOCK="$TMP/paged-bad-clock" PATH="$TMP/bin:$PATH" \
  bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 1 2>&1)"; RC=$?
check "a mismatched earlier page never publishes a complete snapshot" \
  "test '$RC' -eq 2 && test \"\$(wc -l < '$TMP/paged-bad-calls')\" -ge 2 && test -z \"\$(find '$TMP/paged-bad-snapshots' -name '*.json' -print 2>/dev/null)\" && printf '%s' \"$OUT\" | grep -q 'could not read PR'"
rm -f "$TMP/bin/sleep"

cat > "$TMP/bin/date" <<'EOF'
#!/usr/bin/env bash
printf '1000\n'
EOF

cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
count="$(cat "${AI_PR_WAIT_TEST_MARKER:?}" 2>/dev/null || printf 0)"
count=$(( count + 1 )); printf '%s\n' "$count" > "$AI_PR_WAIT_TEST_MARKER"
if [ "$count" -eq 3 ]; then state=MERGED; queue=false; head=h2
elif [ "$count" -eq 2 ]; then state=OPEN; queue=false; head=h2
else state=OPEN; queue=true; head=h1; fi
printf '{"data":{"repository":{"pullRequest":{"state":"%s","headRefOid":"%s","isInMergeQueue":%s,"mergeCommit":{"oid":"done"},"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"PENDING","contexts":{"totalCount":0,"pageInfo":{"hasPreviousPage":false},"nodes":[]}}}}]}}}}}\n' "$state" "$head" "$queue"
EOF
chmod +x "$TMP/bin/gh"
rm -f "$TMP/head-move-count"
OUT="$(AI_PR_WAIT_TEST_MARKER="$TMP/head-move-count" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 1 2>&1)"; RC=$?
check "a changed head after queue membership is not falsely called an ejection" \
  "test '$RC' -eq 0 && test \"\$(cat '$TMP/head-move-count')\" -eq 3 && ! printf '%s' \"$OUT\" | grep -q EJECTED"

cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
count="$(cat "${AI_PR_WAIT_TEST_MARKER:?}" 2>/dev/null || printf 0)"
count=$(( count + 1 )); printf '%s\n' "$count" > "$AI_PR_WAIT_TEST_MARKER"
if [ "$count" -eq 1 ]; then queue=true; else queue=false; fi
printf '{"data":{"repository":{"pullRequest":{"state":"OPEN","headRefOid":"h1","isInMergeQueue":%s,"mergeCommit":null,"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"PENDING","contexts":{"totalCount":0,"pageInfo":{"hasPreviousPage":false},"nodes":[]}}}}]}}}}}\n' "$queue"
EOF
chmod +x "$TMP/bin/gh"
rm -f "$TMP/ejected-count"
OUT="$(AI_PR_WAIT_TEST_MARKER="$TMP/ejected-count" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 1 2>&1)"; RC=$?
check "a genuine same-head merge-queue ejection is terminal" \
  "test '$RC' -eq 1 && test \"\$(cat '$TMP/ejected-count')\" -eq 2 && printf '%s' \"$OUT\" | grep -q EJECTED"

# Not queued (#2869): an open, ready pull request with no queue entry and no
# auto-merge never merges. Confirmed once, 60 seconds later, then exit 4.
# The fake clock moves only when the waiter sleeps.
cat > "$TMP/bin/gh" <<'EOF2'
#!/usr/bin/env bash
count="$(cat "${AI_PR_WAIT_TEST_MARKER:?}" 2>/dev/null || printf 0)"
count=$(( count + 1 )); printf '%s\n' "$count" > "$AI_PR_WAIT_TEST_MARKER"
read -r -a script <<< "${NQ_SCRIPT:?}"
step="${script[$(( count - 1 ))]:-${script[${#script[@]}-1]}}"
state=OPEN draft=false queued=false auto=null head=h1
case "$step" in
  merged) state=MERGED ;;
  queued) queued=true ;;
  draft) draft=true ;;
  auto) auto='{"enabledAt":"2026-01-01T00:00:00Z"}' ;;
  newhead) head=h2 ;;
esac
printf '{"data":{"repository":{"pullRequest":{"state":"%s","headRefOid":"%s","isDraft":%s,"isInMergeQueue":%s,"autoMergeRequest":%s,"mergeCommit":{"oid":"done"},"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"PENDING","contexts":{"totalCount":0,"pageInfo":{"hasPreviousPage":false},"nodes":[]}}}}]}}}}}\n' "$state" "$head" "$draft" "$queued" "$auto"
EOF2
cat > "$TMP/bin/date" <<'EOF2'
#!/usr/bin/env bash
cat "${NQ_CLOCK:?}"
EOF2
cat > "$TMP/bin/sleep" <<'EOF2'
#!/usr/bin/env bash
case "$1" in *[!0-9]*) exit 0 ;; esac
printf '%s\n' "$1" >> "${NQ_SLEEPS:?}"
printf '%s\n' "$(( $(cat "${NQ_CLOCK:?}") + $1 ))" > "$NQ_CLOCK"
EOF2
chmod +x "$TMP/bin/gh" "$TMP/bin/date" "$TMP/bin/sleep"
nq_run() {
  local name="$1" script="$2"; shift 2
  printf '1000\n' > "$TMP/nq-$name.clock"; : > "$TMP/nq-$name.sleeps"
  OUT="$(NQ_SCRIPT="$script" NQ_CLOCK="$TMP/nq-$name.clock" NQ_SLEEPS="$TMP/nq-$name.sleeps" \
    AI_GH_STATE_DIR="$TMP/nq-$name-state" AI_PR_WAIT_TEST_MARKER="$TMP/nq-$name.calls" PATH="$TMP/bin:$PATH" \
    bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 30 --interval 300 "$@" 2>&1)"; RC=$?
  CALLS="$(cat "$TMP/nq-$name.calls" 2>/dev/null || printf 0)"
}
nq_run stays 'open open'
check "a pull request nobody queued stops with exit 4 after exactly two reads" \
  "test '$RC' -eq 4 && test '$CALLS' -eq 2 && test \"\$(printf '%s\n' \"$OUT\" | grep -c 'NOT QUEUED')\" -eq 1"
check "the not-queued confirmation waits 60 seconds, not the poll interval" \
  "test \"\$(head -n1 '$TMP/nq-stays.sleeps')\" -eq 60"
check "the not-queued report names both ways out" \
  "printf '%s' \"$OUT\" | grep -q 'ai-gh pr merge 1 --repo popcre/ai-devops --auto' && printf '%s' \"$OUT\" | grep -q -- '--allow-unqueued'"
nq_run late 'open queued merged'
check "queueing inside the grace period keeps the wait going to the merge" \
  "test '$RC' -eq 0 && test '$CALLS' -eq 3 && ! printf '%s' \"$OUT\" | grep -q 'NOT QUEUED'"
nq_run merged 'open merged'
check "a merge inside the grace period is reported as merged" "test '$RC' -eq 0 && test '$CALLS' -eq 2"
nq_run push 'open newhead newhead'
check "a new head restarts the not-queued confirmation" "test '$RC' -eq 4 && test '$CALLS' -eq 3"
for kind in draft auto; do
  nq_run "$kind" "$kind $kind merged"
  check "a $kind pull request is waited on, not stopped" "test '$RC' -eq 0 && test '$CALLS' -eq 3"
done
nq_run allowed 'open open merged' --allow-unqueued
check "--allow-unqueued waits on purpose" \
  "test '$RC' -eq 0 && test '$CALLS' -eq 3 && test \"\$(head -n1 '$TMP/nq-allowed.sleeps')\" -gt 60"
nq_run eject 'queued open open'
check "an ejection after queue membership stays exit 1" \
  "test '$RC' -eq 1 && printf '%s' \"$OUT\" | grep -q EJECTED && ! printf '%s' \"$OUT\" | grep -q 'NOT QUEUED'"
check "the one status query asks for draft and auto-merge state" \
  "grep -q 'isDraft isInMergeQueue autoMergeRequest{enabledAt}' '$ROOT/tools/github-requests/pr-status-complete.sh'"
rm -f "$TMP/bin/sleep"
cat > "$TMP/bin/date" <<'EOF2'
#!/usr/bin/env bash
printf '1000\n'
EOF2

# An explicit --repo skips the preliminary repo lookup. A cold ai-gh state
# therefore has no principal when the waiter starts; a successful first call
# can warm it, and later waiters must use that verified local identity.
case "$(uname -s 2>/dev/null || true)" in
  MINGW*|MSYS*|CYGWIN*)
    acl_helper="$(cygpath -w "$ROOT/tools/github-requests/secure-windows-path.ps1")"
    powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$acl_helper" \
      -Mode EnsureCache -Path "$(cygpath -w "$TMP/cold-throttle")" >/dev/null || exit 1
    powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$acl_helper" \
      -Mode EnsureCache -Path "$(cygpath -w "$TMP/cold-throttle/identities")" >/dev/null || exit 1
    ;;
  *)
    mkdir -m 700 -p "$TMP/cold-throttle/identities"
    chmod 700 "$TMP/cold-throttle" "$TMP/cold-throttle/identities"
    ;;
esac
printf '%064d\n' 0 > "$TMP/cold-throttle/principal-salt"
chmod 600 "$TMP/cold-throttle/principal-salt"
cold_credential_hash="$(printf 'ghp_cold_fixture\n' | sha256sum | cut -d' ' -f1)"
cold_identity_key="$(printf '3 github.com %s' "$cold_credential_hash" | sha256sum | cut -d' ' -f1)"
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-} ${2:-}" = 'auth token' ]; then
  printf 'x\n' >> "${AI_PR_WAIT_TEST_AUTH_LOG:?}"
  printf 'ghp_cold_fixture\n'
  exit 0
fi
if [ "${1:-} ${2:-}" = 'api graphql' ]; then
  printf 'x\n' >> "${AI_PR_WAIT_TEST_MARKER:?}"
  if [ "${AI_PR_WAIT_TEST_COLD_MODE:-}" = warm ]; then
    printf '123 %s\n' "$(/bin/date +%s)" > "$AI_GH_STATE_DIR/identities/${AI_PR_WAIT_TEST_IDENTITY_KEY:?}"
    chmod 600 "$AI_GH_STATE_DIR/identities/$AI_PR_WAIT_TEST_IDENTITY_KEY"
    printf '%s\n' '{"data":{"repository":{"pullRequest":{"state":"MERGED","headRefOid":"shared-head","isInMergeQueue":false,"mergeCommit":{"oid":"warm"},"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"SUCCESS","contexts":{"totalCount":0,"pageInfo":{"hasPreviousPage":false},"nodes":[]}}}}]}}}}}'
  else
    /bin/sleep 0.3
    printf '%s\n' '{"data":{"repository":{"pullRequest":{"state":"OPEN","headRefOid":"shared-head","isInMergeQueue":false,"mergeCommit":null,"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"PENDING","contexts":{"totalCount":0,"pageInfo":{"hasPreviousPage":false},"nodes":[]}}}}]}}}}}'
  fi
  exit 0
fi
exit 8
EOF
chmod +x "$TMP/bin/gh"
rm -f "$TMP/cold-auth" "$TMP/cold-calls"
OUT="$(AI_GH_STATE_DIR="$TMP/cold-throttle" AI_PR_WAIT_TEST_AUTH_LOG="$TMP/cold-auth" \
  AI_PR_WAIT_TEST_MARKER="$TMP/cold-calls" AI_PR_WAIT_TEST_IDENTITY_KEY="$cold_identity_key" \
  AI_PR_WAIT_TEST_COLD_MODE=warm PATH="$TMP/bin:$PATH" \
  bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 1 2>&1)"; RC=$?
check 'cold explicit-repo waiter rechecks verified identity after its first successful read' \
  "test '$RC' -eq 0 && test \"\$(wc -l < '$TMP/cold-auth')\" -eq 2 && test \"\$(wc -l < '$TMP/cold-calls')\" -eq 1 && printf '%s' \"$OUT\" | grep -q MERGED"

cat > "$TMP/bin/date" <<'EOF'
#!/usr/bin/env bash
state="${AI_PR_WAIT_TEST_CLOCK:?}"
count="$(cat "$state" 2>/dev/null || printf 0)"
count=$(( count + 1 )); printf '%s\n' "$count" > "$state"
if [ "$count" -le 3 ]; then printf '1000\n'; else printf '1060\n'; fi
EOF
chmod +x "$TMP/bin/date"
rm -f "$TMP/cold-shared-calls" "$TMP/cold-clock-a" "$TMP/cold-clock-b"
AI_GH_STATE_DIR="$TMP/cold-throttle" AI_PR_WAIT_SNAPSHOT_DIR="$TMP/cold-snapshots" \
  AI_PR_WAIT_TEST_AUTH_LOG="$TMP/cold-auth" AI_PR_WAIT_TEST_MARKER="$TMP/cold-shared-calls" \
  AI_PR_WAIT_TEST_IDENTITY_KEY="$cold_identity_key" AI_PR_WAIT_TEST_COLD_MODE=share \
  AI_PR_WAIT_TEST_CLOCK="$TMP/cold-clock-a" PATH="$TMP/bin:$PATH" \
  bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 1 > "$TMP/cold-shared-a.out" 2>&1 & cold_a=$!
AI_GH_STATE_DIR="$TMP/cold-throttle" AI_PR_WAIT_SNAPSHOT_DIR="$TMP/cold-snapshots" \
  AI_PR_WAIT_TEST_AUTH_LOG="$TMP/cold-auth" AI_PR_WAIT_TEST_MARKER="$TMP/cold-shared-calls" \
  AI_PR_WAIT_TEST_IDENTITY_KEY="$cold_identity_key" AI_PR_WAIT_TEST_COLD_MODE=share \
  AI_PR_WAIT_TEST_CLOCK="$TMP/cold-clock-b" PATH="$TMP/bin:$PATH" \
  bash "$CMD" 1 --repo popcre/ai-devops --timeout-minutes 1 --interval 1 > "$TMP/cold-shared-b.out" 2>&1 & cold_b=$!
wait "$cold_a"; cold_a_rc=$?
wait "$cold_b"; cold_b_rc=$?
check 'two explicit-repo waiters share one refresh after the cold identity is verified' \
  "test '$cold_a_rc' -eq 2 && test '$cold_b_rc' -eq 2 && test \"\$(wc -l < '$TMP/cold-shared-calls')\" -eq 1 && grep -q 'still in progress' '$TMP/cold-shared-a.out' && grep -q 'still in progress' '$TMP/cold-shared-b.out'"

cat > "$TMP/error-page-gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' '{"data":{"rateLimit":{"cost":6,"remaining":4994,"resetAt":"2026-09-28T05:00:00Z"}},"errors":[{"message":"fixture error"}]}'
exit 7
EOF
chmod +x "$TMP/error-page-gh"
error_deadline=$(( $(/usr/bin/date +%s) + 30 ))
AI_GH_STATE_DIR="$TMP/error-page-state" PR_WAIT_RECEIPT_ID="$(printf '%032d' 0)" \
  AI_GH_COST_CONTEXT="v1:$(printf '%064d' 0)" PATH="/mingw64/bin:$(dirname "$(command -v jq)"):/usr/bin:/bin" \
  bash "$ROOT/tools/github-requests/pr-status-complete.sh" "$TMP/error-page-gh" "$PYTHON_RUNNER" \
  "$ROOT/bin/ai-process-supervisor" "$(command -v bash)" o r 1 "$error_deadline" 10 0 "$TMP/error-page-source" \
  > "$TMP/error-page-out" 2> "$TMP/error-page-err"; error_page_rc=$?
check 'a nonzero upstream page with usable rateLimit still records its cost' \
  "test '$error_page_rc' -eq 7 && test \"\$(cat '$TMP/error-page-source')\" = upstream && '$PYTHON_RUNNER' '$ROOT/tools/github-requests/report.py' '$TMP/error-page-state/measurements' | jq -e '.observed_graphql_cost_records == 1 and .observed_graphql_points == 6'"

# Execute the actual event extractor against authoritative and hostile dates.
# Sourcing only this pure helper avoids launching a waiter or contacting GitHub.
sed -n '/^set_event_evidence(){/,/^}/p' "$CMD" > "$TMP/event-helper.sh"
event_extract(){
  Q="$1" PR_WAIT_OBSERVED_UTC_MS=1893456000000 bash -c \
    'source "$1"; set_event_evidence "$2"; printf "%s:%s" "$PR_WAIT_EVENT_KIND" "${PR_WAIT_ELIGIBLE_UTC_MS:-null}"' \
    bash "$TMP/event-helper.sh" "$2"
}
for terminal in MERGED CLOSED; do
  field=mergedAt; kind=pr_merged; [ "$terminal" = MERGED ] || { field=closedAt; kind=pr_closed; }
  event="$(event_extract "{\"data\":{\"repository\":{\"pullRequest\":{\"$field\":\"2026-01-01T00:00:00Z\"}}}}" "$terminal")"
  check "authoritative $terminal event is retained without qualified latency" "[ '$event' = '$kind:1767225600000' ]"
  for stamp in null '"tomorrow"' '"2026-02-30T00:00:00Z"' '"2099-01-01T00:00:00Z"'; do
    event="$(event_extract "{\"data\":{\"repository\":{\"pullRequest\":{\"$field\":$stamp}}}}" "$terminal")"
    check "invalid or future $terminal timestamp remains unknown" "[ '$event' = unknown:null ]"
  done
done
checks_extract(){ event_extract "{\"data\":{\"repository\":{\"pullRequest\":{\"commits\":{\"nodes\":[{\"commit\":{\"statusCheckRollup\":{\"contexts\":{\"nodes\":$1}}}}]}}}}}" CHECKS; }
event="$(checks_extract '[{"conclusion":"FAILURE","completedAt":"2026-01-02T00:00:00Z"},{"conclusion":"TIMED_OUT","completedAt":"2026-01-01T00:00:00Z"}]')"
check 'all current failing checks yield the earliest authoritative completion' "[ '$event' = check_completed:1767225600000 ]"
for nodes in '[{"state":"FAILURE","updatedAt":"2026-01-01T00:00:00Z"}]' \
  '[{"conclusion":"FAILURE","completedAt":null}]' \
  '[{"conclusion":"FAILURE","completedAt":"2026-01-01T00:00:00Z"},{"conclusion":"FAILURE","completedAt":"2026-02-30T00:00:00Z"}]' \
  '[{"conclusion":"FAILURE","completedAt":"2026-01-01T00:00:00Z"},{"conclusion":"FAILURE","completedAt":"2099-01-01T00:00:00Z"}]' \
  '[{"conclusion":"FAILURE","completedAt":"2026-01-01T00:00:00Z"},{"state":"ERROR"}]'; do
  event="$(checks_extract "$nodes")"
  check 'status-only null invalid mixed or future failures have no eligible event' "[ '$event' = unknown:null ]"
done

# Full native commands: one existing upstream query, both terminal statuses,
# and observer destination failure retain the same useful output and exit.
mkdir -p "$TMP/evidence-bin"
cat > "$TMP/evidence-bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$EVIDENCE_CALLS"
printf '{"data":{"repository":{"pullRequest":{"state":"%s","mergedAt":"2026-01-01T00:00:00Z","closedAt":"2026-01-01T00:00:00Z","headRefOid":"abc","isInMergeQueue":false,"mergeCommit":{"oid":"abc"}}}}}\n' "$EVIDENCE_TERMINAL"
EOF
chmod +x "$TMP/evidence-bin/gh"
if [ -r /proc/uptime ]; then
  expected_local_reason=source_unknown
  expected_qualified_count=1
else
  expected_local_reason=clock_unknown
  expected_qualified_count=0
fi
for terminal in MERGED CLOSED; do
  for broken in 0 1; do
    state="$TMP/native-evidence-$terminal-$broken"; mkdir -p "$state/measurements"; chmod 700 "$state/measurements"
    [ "$broken" = 0 ] || mkdir "$state/measurements/$(/usr/bin/date -u +%F).jsonl"
    calls="$TMP/native-evidence-$terminal-$broken.calls"
    EVIDENCE_TERMINAL="$terminal" EVIDENCE_CALLS="$calls" AI_GH_STATE_DIR="$state" \
      AI_PR_WAIT_SNAPSHOT_DIR="$TMP/native-snapshot-$terminal-$broken" AI_PR_WAIT_TEST_CONTEXT_KEY='' \
      AI_GH_REAL_GH="$TMP/evidence-bin/gh" PATH="$TMP/evidence-bin:/mingw64/bin:/usr/bin:/bin:$PATH" \
      bash "$CMD" 1 --repo o/r --timeout-minutes 1 > "$state/output" 2>&1; rc=$?
    expected=0; [ "$terminal" = MERGED ] || expected=1
    check 'optional evidence preserves terminal output exit and one upstream call' \
      "[ '$rc' -eq '$expected' ] && grep -q '$terminal' '$state/output' && [ \"\$(wc -l < '$calls')\" -eq 1 ] && grep -q 'mergedAt closedAt' '$calls'"
    if [ "$broken" = 0 ]; then
      check 'native terminal companion is consistent and never claims source or clock proof' \
        "'$PYTHON_RUNNER' '$ROOT/tools/github-requests/report.py' '$state/measurements' | jq --arg expected '$expected_local_reason' --argjson qualified '$expected_qualified_count' -e '.workflow_evidence_records == 1 and .local_workflow_observations.count == 1 and .local_workflow_observations.reason_counts[0].unknown_reason == \$expected and .qualified_latency_ms.count == \$qualified'"
    else
      check 'observer write failure remains a visible measurement gap' "grep -q 'workflow evidence not saved' '$state/output'"
    fi
  done
done

if [ -e /dev/full ] && [ "$(uname -s)" = Linux ]; then
  for terminal in MERGED CLOSED; do
    state="$TMP/full-evidence-$terminal"; mkdir -p "$state/measurements"; chmod 700 "$state/measurements"
    EVIDENCE_TERMINAL="$terminal" EVIDENCE_CALLS="$state/calls" AI_GH_STATE_DIR="$state" \
      AI_PR_WAIT_SNAPSHOT_DIR="$state/snapshot" AI_PR_WAIT_TEST_CONTEXT_KEY='' \
      AI_GH_REAL_GH="$TMP/evidence-bin/gh" PATH="$TMP/evidence-bin:/usr/bin:/bin:$PATH" \
      bash "$CMD" 1 --repo o/r --timeout-minutes 1 > /dev/full 2> "$state/errors"; rc=$?
    expected=0; [ "$terminal" = MERGED ] || expected=1
    check 'failed terminal output preserves native result without claiming delivery' \
      "[ '$rc' -eq '$expected' ] && jq -se '[.[]|select(.schema==4)][0] | .delivery_boundary == \"unknown\" and .delivered_utc_ms == null' '$state/measurements/'*.jsonl && jq -se '[.[]|select(.schema==5)][0] | .unknown_reason == \"delivery_unknown\" and .duration_lower_ms == null' '$state/measurements/'*.jsonl && grep -q 'write error' '$state/errors'"
  done
fi

check "the cross-process cache preserves privacy, completeness, cancellation and recovery" \
  "python3 '$ROOT/tests/test-ai-pr-status-singleflight.py' -q"
check "GitHub request counters stay complete and private" \
  "python3 '$ROOT/tests/test-github-request-counters.py' -q"

# Exercise the real waiter and complete reader: advisory cancellation must not
# end a queued PR, while required or unproved cancellations remain terminal.
cat > "$TMP/bin/date" <<'EOF'
#!/usr/bin/env bash
printf '1000\n'
EOF
cat > "$TMP/bin/sleep" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == *'isRequired(pullRequestNumber:1)'* && "$*" == *'commit{oid '* ]] || exit 9
count="$(cat "${AI_PR_WAIT_TEST_MARKER:?}" 2>/dev/null || printf 0)"
count=$((count + 1)); printf '%s\n' "$count" > "$AI_PR_WAIT_TEST_MARKER"
if [ "$count" -gt 1 ]; then
  printf '%s\n' '{"data":{"repository":{"pullRequest":{"state":"MERGED","headRefOid":"h1","isInMergeQueue":false,"mergeCommit":{"oid":"landed"}}}}}'
  exit 0
fi
jq -nc --argjson required "${CANCEL_REQUIRED:-null}" --arg conclusion "${CANCEL_CONCLUSION:-CANCELLED}" --arg oid "${CANCEL_OID:-h1}" \
  '{data:{repository:{pullRequest:{state:"OPEN",headRefOid:"h1",isInMergeQueue:true,mergeCommit:null,commits:{nodes:[{commit:{oid:$oid,statusCheckRollup:{state:"FAILURE",contexts:{totalCount:1,pageInfo:{hasPreviousPage:false},nodes:[{name:"preferred reviewer",conclusion:$conclusion,isRequired:$required}]}}}}]}}}}}' |
  jq -c 'if env.CANCEL_ABSENT == "1" then del(.data.repository.pullRequest.commits.nodes[0].commit.statusCheckRollup.contexts.nodes[0].isRequired) else . end'
EOF
chmod +x "$TMP/bin/gh" "$TMP/bin/date" "$TMP/bin/sleep"
for required in false true null absent; do
  rm -f "$TMP/cancel-$required-called"
  absent=0; value="$required"; [ "$required" != absent ] || { absent=1; value=null; }
  OUT="$(CANCEL_REQUIRED="$value" CANCEL_ABSENT="$absent" AI_PR_WAIT_TEST_CONTEXT_KEY='' AI_GH_STATE_DIR="$TMP/cancel-$required-throttle" AI_PR_WAIT_TEST_MARKER="$TMP/cancel-$required-called" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo o/r --timeout-minutes 1 --interval 1 2>&1)"; RC=$?
  if [ "$required" = false ]; then
    check "server-proven advisory cancellation preserves a queued PR until merged" \
      "test '$RC' -eq 0 && test \"$(cat "$TMP/cancel-$required-called")\" -eq 2 && printf '%s' \"$OUT\" | grep -q MERGED"
  else
    check "required or unknown cancellation ($required) stays terminal" \
      "test '$RC' -eq 1 && test \"$(cat "$TMP/cancel-$required-called")\" -eq 1 && printf '%s' \"$OUT\" | grep -q 'preferred reviewer'"
  fi
done
for outcome in FAILURE TIMED_OUT; do
  rm -f "$TMP/cancel-$outcome-called"
  OUT="$(CANCEL_REQUIRED=false CANCEL_CONCLUSION="$outcome" AI_PR_WAIT_TEST_CONTEXT_KEY='' AI_GH_STATE_DIR="$TMP/cancel-$outcome-throttle" AI_PR_WAIT_TEST_MARKER="$TMP/cancel-$outcome-called" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo o/r --timeout-minutes 1 --interval 1 2>&1)"; RC=$?
  check "non-required $outcome is reported but the queued PR waits until merged" \
    "test '$RC' -eq 0 && test \"$(cat "$TMP/cancel-$outcome-called")\" -eq 2 && printf '%s' \"$OUT\" | grep -q 'advisory; still waiting' && printf '%s' \"$OUT\" | grep -q MERGED"
  rm -f "$TMP/req-$outcome-called"
  OUT="$(CANCEL_REQUIRED=true CANCEL_CONCLUSION="$outcome" AI_PR_WAIT_TEST_CONTEXT_KEY='' AI_GH_STATE_DIR="$TMP/req-$outcome-throttle" AI_PR_WAIT_TEST_MARKER="$TMP/req-$outcome-called" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo o/r --timeout-minutes 1 --interval 1 2>&1)"; RC=$?
  check "required $outcome stays terminal" "test '$RC' -eq 1 && printf '%s' \"$OUT\" | grep -q 'will not merge'"
done
rm -f "$TMP/cancel-unbound-called"
OUT="$(CANCEL_REQUIRED=false CANCEL_OID=h2 AI_PR_WAIT_TEST_CONTEXT_KEY='' AI_GH_STATE_DIR="$TMP/cancel-unbound-throttle" AI_PR_WAIT_TEST_MARKER="$TMP/cancel-unbound-called" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo o/r --timeout-minutes 1 --interval 1 2>&1)"; RC=$?
check "a requirement result from a different commit cannot excuse cancellation" "test '$RC' -eq 1"

# #2095: a mixed poll (advisory + required failures on the same head) must quit
# through the terminal block without first claiming it is still waiting.
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == *'isRequired(pullRequestNumber:1)'* && "$*" == *'commit{oid '* ]] || exit 9
jq -nc '{data:{repository:{pullRequest:{state:"OPEN",headRefOid:"h1",isInMergeQueue:false,mergeCommit:null,commits:{nodes:[{commit:{oid:"h1",statusCheckRollup:{state:"FAILURE",contexts:{totalCount:2,pageInfo:{hasPreviousPage:false},nodes:[{name:"advisory lint",conclusion:"FAILURE",isRequired:false},{name:"required build",conclusion:"FAILURE",isRequired:true}]}}}}]}}}}}'
EOF
chmod +x "$TMP/bin/gh"
rm -f "$TMP/mixed-called"
OUT="$(AI_PR_WAIT_TEST_CONTEXT_KEY='' AI_GH_STATE_DIR="$TMP/mixed-throttle" AI_PR_WAIT_TEST_MARKER="$TMP/mixed-called" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo o/r --timeout-minutes 1 --interval 1 2>&1)"; RC=$?
check "a mixed poll quits on the required failure without printing 'still waiting'" \
  "test '$RC' -eq 1 && printf '%s' \"$OUT\" | grep -q 'will not merge' && ! printf '%s' \"$OUT\" | grep -q 'advisory; still waiting' && printf '%s' \"$OUT\" | grep -q 'required build'"

# #2095: a legacy context with only state (no conclusion, no isRequired) is
# unproved and stays terminal.
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == *'isRequired(pullRequestNumber:1)'* && "$*" == *'commit{oid '* ]] || exit 9
jq -nc '{data:{repository:{pullRequest:{state:"OPEN",headRefOid:"h1",isInMergeQueue:false,mergeCommit:null,commits:{nodes:[{commit:{oid:"h1",statusCheckRollup:{state:"FAILURE",contexts:{totalCount:1,pageInfo:{hasPreviousPage:false},nodes:[{name:"legacy check",state:"FAILURE"}]}}}}]}}}}}'
EOF
chmod +x "$TMP/bin/gh"
rm -f "$TMP/legacy-called"
OUT="$(AI_PR_WAIT_TEST_CONTEXT_KEY='' AI_GH_STATE_DIR="$TMP/legacy-throttle" AI_PR_WAIT_TEST_MARKER="$TMP/legacy-called" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo o/r --timeout-minutes 1 --interval 1 2>&1)"; RC=$?
check "a legacy state-only failure stays terminal" \
  "test '$RC' -eq 1 && printf '%s' \"$OUT\" | grep -q 'legacy check' && printf '%s' \"$OUT\" | grep -q 'will not merge'"

# #2095: a new head's advisory failure is reported again after the previous
# head's advisory was already deduped. The two heads carry distinct advisory
# names so the assertion is about WHICH reports appeared, never about how
# polling happened to interleave.
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
# Answer the wrapper's health probes so a quota-unknown back-off never
# consumes one of the sequence's payloads.
case "$*" in
  'auth token '*) printf 'test-token\n'; exit 0 ;;
  'api rate_limit '*) printf 'core\t4999\t5000\t1730000000\ngraphql\t4999\t5000\t1730000000\n'; exit 0 ;;
  'api --include rate_limit '*) printf 'core\t4999\t5000\t1730000000\ngraphql\t4999\t5000\t1730000000\n'; exit 0 ;;
esac
[[ "$*" == *'isRequired(pullRequestNumber:1)'* && "$*" == *'commit{oid '* ]] || exit 9
count="$(cat "${AI_PR_WAIT_TEST_MARKER:?}" 2>/dev/null || printf 0)"
count=$((count + 1)); printf '%s\n' "$count" > "$AI_PR_WAIT_TEST_MARKER"
if [ "$count" -gt 2 ]; then
  printf '%s\n' '{"data":{"repository":{"pullRequest":{"state":"MERGED","headRefOid":"h2","isInMergeQueue":false,"mergeCommit":{"oid":"landed"}}}}}'
  exit 0
fi
oid="h$((count))"
jq -nc --arg oid "$oid" --arg name "advisory lint $oid" '{data:{repository:{pullRequest:{state:"OPEN",headRefOid:$oid,isInMergeQueue:false,mergeCommit:null,commits:{nodes:[{commit:{oid:$oid,statusCheckRollup:{state:"FAILURE",contexts:{totalCount:1,pageInfo:{hasPreviousPage:false},nodes:[{name:$name,conclusion:"FAILURE",isRequired:false,title:"Lint found style violations"}]}}}}]}}}}}'
EOF
chmod +x "$TMP/bin/gh"
rm -f "$TMP/rehead-called"
OUT="$(AI_PR_WAIT_TEST_CONTEXT_KEY='' AI_GH_STATE_DIR="$TMP/rehead-throttle" AI_PR_WAIT_TEST_MARKER="$TMP/rehead-called" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo o/r --timeout-minutes 1 --interval 1 2>&1)"; RC=$?
printf 'rehead fixture diagnostics: rc=%s h1-reported=%s h2-reported=%s\n' "$RC" \
  "$(printf '%s' "$OUT" | grep -c 'advisory lint h1')" \
  "$(printf '%s' "$OUT" | grep -c 'advisory lint h2')" >&2
check "a new head re-reports its advisory failure after dedupe" \
  "test '$RC' -eq 0 && printf '%s' \"$OUT\" | grep -Fq 'advisory lint h1 (FAILURE)  required=false' && printf '%s' \"$OUT\" | grep -Fq 'advisory lint h2 (FAILURE)  required=false' && printf '%s' \"$OUT\" | grep -q MERGED"

# Step 5.1 fixtures: one per named reason the waiter itself reports.

# billing lock: a required check whose failure text is the account spending
# limit names the outside stop and says only the owner can fix payment.
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  'auth token '*) printf 'test-token\n'; exit 0 ;;
  'api rate_limit '*) printf 'core\t4999\t5000\t1730000000\ngraphql\t4999\t5000\t1730000000\n'; exit 0 ;;
  'api --include rate_limit '*) printf 'core\t4999\t5000\t1730000000\ngraphql\t4999\t5000\t1730000000\n'; exit 0 ;;
esac
[[ "$*" == *'isRequired(pullRequestNumber:1)'* && "$*" == *'commit{oid '* ]] || exit 9
jq -nc --arg title "${AI_PR_WAIT_TEST_BILLING_TITLE:-The spending limit for this account was exceeded}" '{data:{repository:{pullRequest:{state:"OPEN",headRefOid:"h1",isInMergeQueue:false,mergeCommit:null,commits:{nodes:[{commit:{oid:"h1",statusCheckRollup:{state:"FAILURE",contexts:{totalCount:1,pageInfo:{hasPreviousPage:false},nodes:[{name:"deploy",conclusion:"FAILURE",isRequired:true,title:$title}]}}}}]}}}}}'
EOF
chmod +x "$TMP/bin/gh"
rm -f "$TMP/billing-called"
OUT="$(AI_PR_WAIT_TEST_CONTEXT_KEY='' AI_GH_STATE_DIR="$TMP/billing-throttle" AI_PR_WAIT_TEST_MARKER="$TMP/billing-called" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo o/r --timeout-minutes 1 --interval 1 2>&1)"; RC=$?
check "a billing-lock failure names the outside stop and the owner-only fix" \
  "test '$RC' -eq 1 && printf '%s' \"$OUT\" | grep -q 'billing lock:' && printf '%s' \"$OUT\" | grep -q 'spending limit' && printf '%s' \"$OUT\" | grep -q 'only the account owner can fix'"
OUT="$(AI_PR_WAIT_TEST_CONTEXT_KEY='' AI_GH_STATE_DIR="$TMP/payment-test-throttle" AI_PR_WAIT_TEST_BILLING_TITLE='Assertion failed: payment failed for order 37' PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo o/r --timeout-minutes 1 --interval 1 2>&1)"; RC=$?
check "an application payment failure remains a real test outcome" \
  "test '$RC' -eq 1 && printf '%s' \"$OUT\" | grep -q 'action=result  detail=test-failure' && ! printf '%s' \"$OUT\" | grep -q 'billing lock:'"

# queued too long: a clock that advances three seconds per call and a tiny warn
# window surface the named queue-stall reason while the wait continues.
cat > "$TMP/bin/date" <<'EOF'
#!/usr/bin/env bash
# Deterministic: time advances 100s per STATUS call, whatever the call rate.
count="$(cat "${AI_PR_WAIT_TEST_MARKER:?}" 2>/dev/null || printf 0)"
printf '%s\n' "$((1000 + count * 100))"
EOF
chmod +x "$TMP/bin/date"
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  'auth token '*) printf 'test-token\n'; exit 0 ;;
  'api rate_limit '*) printf 'core\t4999\t5000\t1730000000\ngraphql\t4999\t5000\t1730000000\n'; exit 0 ;;
  'api --include rate_limit '*) printf 'core\t4999\t5000\t1730000000\ngraphql\t4999\t5000\t1730000000\n'; exit 0 ;;
esac
[[ "$*" == *'isRequired(pullRequestNumber:1)'* && "$*" == *'commit{oid '* ]] || exit 9
count="$(cat "${AI_PR_WAIT_TEST_MARKER:?}" 2>/dev/null || printf 0)"
count=$((count + 1)); printf '%s\n' "$count" > "$AI_PR_WAIT_TEST_MARKER"
if [ "$count" -gt 3 ]; then
  printf '%s\n' '{"data":{"repository":{"pullRequest":{"state":"MERGED","headRefOid":"h1","isInMergeQueue":false,"mergeCommit":{"oid":"landed"}}}}}'
  exit 0
fi
jq -nc '{data:{repository:{pullRequest:{state:"OPEN",headRefOid:"h1",isInMergeQueue:true,mergeCommit:null,commits:{nodes:[{commit:{oid:"h1",statusCheckRollup:{state:"SUCCESS",contexts:{totalCount:0,pageInfo:{hasPreviousPage:false},nodes:[]}}}}]}}}}}'
EOF
chmod +x "$TMP/bin/gh"
rm -f "$TMP/qstall-called" "$TMP/qstall-clock"
OUT="$(AI_PR_WAIT_QUEUE_WARN_SECONDS=2 AI_PR_WAIT_TEST_CONTEXT_KEY='' AI_GH_STATE_DIR="$TMP/qstall-throttle" AI_PR_WAIT_TEST_MARKER="$TMP/qstall-called" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo o/r --timeout-minutes 10 --interval 1 2>&1)"; RC=$?
printf 'qstall fixture diagnostics: rc=%s warn=%s norunner=%s merged=%s\n' "$RC" \
  "$(printf '%s' "$OUT" | grep -c 'queued too long')" \
  "$(printf '%s' "$OUT" | grep -c 'no runner')" \
  "$(printf '%s' "$OUT" | grep -c MERGED)" >&2
check "a queue entry past the warn window names the stall and the runner causes" \
  "test '$RC' -eq 0 && printf '%s' \"$OUT\" | grep -q 'queued too long:' && printf '%s' \"$OUT\" | grep -q 'no runner' && printf '%s' \"$OUT\" | grep -q 'never started it' && printf '%s' \"$OUT\" | grep -q MERGED"

# still queued at the deadline: the two runner-stall reasons are named on the
# exit-2 report instead of a bare "still in progress".
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  'auth token '*) printf 'test-token\n'; exit 0 ;;
  'api rate_limit '*) printf 'core\t4999\t5000\t1730000000\ngraphql\t4999\t5000\t1730000000\n'; exit 0 ;;
  'api --include rate_limit '*) printf 'core\t4999\t5000\t1730000000\ngraphql\t4999\t5000\t1730000000\n'; exit 0 ;;
esac
[[ "$*" == *'isRequired(pullRequestNumber:1)'* && "$*" == *'commit{oid '* ]] || exit 9
# Each STATUS call advances the fake clock by 100s (see the fake date below).
count="$(cat "${AI_PR_WAIT_TEST_MARKER:?}" 2>/dev/null || printf 0)"
count=$((count + 1)); printf '%s\n' "$count" > "$AI_PR_WAIT_TEST_MARKER"
jq -nc '{data:{repository:{pullRequest:{state:"OPEN",headRefOid:"h1",isInMergeQueue:true,mergeCommit:null,commits:{nodes:[{commit:{oid:"h1",statusCheckRollup:{state:"SUCCESS",contexts:{totalCount:0,pageInfo:{hasPreviousPage:false},nodes:[]}}}}]}}}}}'
EOF
chmod +x "$TMP/bin/gh"
cat > "$TMP/bin/date" <<'EOF'
#!/usr/bin/env bash
# Deterministic: 100s per STATUS call; the first poll already passes the
# 1-minute deadline, so the in-loop deadline report names the queue stall.
count="$(cat "${AI_PR_WAIT_TEST_MARKER:?}" 2>/dev/null || printf 0)"
printf '%s\n' "$((1000 + count * 100))"
EOF
chmod +x "$TMP/bin/date"
rm -f "$TMP/qdead-called" "$TMP/qdead-clock"
OUT="$(AI_PR_WAIT_TEST_CONTEXT_KEY='' AI_GH_STATE_DIR="$TMP/qdead-throttle" AI_PR_WAIT_TEST_MARKER="$TMP/qdead-called" PATH="$TMP/bin:$PATH" bash "$CMD" 1 --repo o/r --timeout-minutes 1 --interval 1 2>&1)"; RC=$?
printf 'qdead fixture diagnostics: rc=%s stillqueued=%s norunner=%s\n' "$RC" \
  "$(printf '%s' "$OUT" | grep -c 'still queued at the deadline')" \
  "$(printf '%s' "$OUT" | grep -c 'no runner for a required label')" >&2
check "the deadline report names the queue-stall runner reasons" \
  "test '$RC' -eq 2 && printf '%s' \"$OUT\" | grep -q 'still queued at the deadline' && printf '%s' \"$OUT\" | grep -q 'no runner for a required label'"
cat > "$TMP/bin/date" <<'EOF'
#!/usr/bin/env bash
printf '1000\n'
EOF
chmod +x "$TMP/bin/date"
check "requirement policy is queried on both complete-status pages and cache v1 is retired" \
  "test \"$(grep -c 'isRequired(pullRequestNumber:\$PR)' "$ROOT/tools/github-requests/pr-status-complete.sh")\" -eq 2 && grep -q -- '--key \"v3 ' '$CMD' && ! grep -q -- '--key \"v1 ' '$CMD'"

check "millisecond clocks never use date's broken three-digit fraction" \
  "! grep -n '%3N' '$CMD' '$ROOT/tools/github-requests/telemetry.sh'"
UTC_MS="$(bash -c "$(sed -n '/^utc_ms(){/,/^}/p' "$CMD"); utc_ms")"; REF_MS="$(python3 -c 'import time; print(int(time.time()*1000))')"
check "utc_ms matches the real clock to the millisecond scale" "test \$(( REF_MS - UTC_MS )) -ge 0 && test \$(( REF_MS - UTC_MS )) -lt 200"
UTC_MS="$(env -u EPOCHREALTIME bash -c "unset EPOCHREALTIME; date(){ echo 1700000012045000000; }; $(sed -n '/^utc_ms(){/,/^}/p' "$CMD"); utc_ms")"
check "utc_ms fallback keeps the fraction's leading zeros" "test '$UTC_MS' = 1700000012045"
UTC_MS="$(env -u EPOCHREALTIME bash -c "unset EPOCHREALTIME; date(){ case \"\$*\" in *%N*) echo 17000000;; *) echo 1700000012;; esac; }; $(sed -n '/^utc_ms(){/,/^}/p' "$CMD"); utc_ms")"
check "utc_ms falls back to whole seconds instead of printing nothing" "test '$UTC_MS' = 1700000012000"
TEL_MS="$(bash -c "unset EPOCHREALTIME; date(){ [ \"\$1\" = +%s%N ] && echo 1700000012045000000 || echo 1700000012; }; source '$ROOT/tools/github-requests/telemetry.sh'; gh_measure_clock; echo \$GH_MEASURE_CLOCK")"
check "telemetry clock fallback keeps the fraction's leading zeros" "test '$TEL_MS' = 1700000012045"

printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
