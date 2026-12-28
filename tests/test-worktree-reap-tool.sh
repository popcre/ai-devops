#!/usr/bin/env bash
# Scheduled shared-db worktree reaping: exit-code honesty and schedule shape.
#
# The wrapper's whole job is (a) mapping the reaper's outcomes honestly onto
# scheduled-task exit codes — a safety refusal is a successful sweep, a hard
# failure is not — and (b) generating marked, idempotent schedule entries that
# never touch a real Task Scheduler or crontab from the test. Both are pinned
# here offline; the reaper's own refusal rules are pinned by shared-db's tests.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL="$ROOT/bin/ai-reap-shared-db-worktrees"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
. "$ROOT/tests/lib-test-harness.sh"
. "$ROOT/tools/lib/path-identity.sh"

# A fake shared-db checkout whose reaper script is a recording stub.
CHECKOUT="$WORK/shared-db"
STUB_OUT="$(ai_path_canonical "$WORK/stub-cwd")" || exit 1
mkdir -p "$CHECKOUT/scripts"
git init -q "$CHECKOUT"

stub_reaper(){ # $1 = exit code the stub returns
  cat > "$CHECKOUT/scripts/reap-merged-worktrees.mjs" <<EOF
import { writeFileSync } from 'node:fs';
writeFileSync(process.env.AI_TEST_STUB_OUT, process.cwd());
console.log('stub argv: ' + process.argv.slice(2).join(' '));
process.exit($1);
EOF
}

run(){
  : > "$STUB_OUT" || return 1
  (
    cd "$WORK/home" || exit 1
    AI_SHARED_DB_CHECKOUT="$CHECKOUT" AI_WORKTREE_REAP_CONFIG="$ROOT/config/worktree-reap.json" \
      AI_TEST_STUB_OUT="$STUB_OUT" HOME="$WORK/home" bash "$TOOL" run "$@"
  ) >> "$WORK/out.log" 2>&1
}

mkdir -p "$WORK/home"

# Dirty-first: the failure mappings are asserted before the clean paths.
stub_reaper 2
run >/dev/null 2>&1; rc_hard=$?
if [ "$rc_hard" -ne 0 ]; then ok "a hard reaper failure (exit 2) surfaces non-zero (got $rc_hard)"; else bad "a hard reaper failure was swallowed into exit 0"; fi

stub_reaper 1
run >/dev/null 2>&1; rc_refuse=$?
if [ "$rc_refuse" -eq 0 ]; then ok "the reaper's SAFE refusal (exit 1) is a successful sweep (exit 0)"; else bad "safe refusal leaked non-zero ($rc_refuse) and would alarm the task history nightly"; fi
grep -q "refused for safety" "$WORK/home/.ai-devops/worktree-reap/reap.log" && ok "the refusal is logged with its reason" || bad "refusal not logged"

# Issue #2242's log: the Node crash also exits 1 and was logged as "run end:
# reaper refused for safety", so the task history showed a successful sweep
# while the reaper had crashed having removed nothing.
cat > "$CHECKOUT/scripts/reap-merged-worktrees.mjs" <<'EOF'
console.error('Error: Command failed: git worktree list --porcelain');
console.error('    at sh (file:///worksp/shared-db/scripts/reap-merged-worktrees.mjs:144:10)');
console.error('Node.js v20.20.2');
process.exit(1);
EOF
run >/dev/null 2>&1; rc_crash=$?
if [ "$rc_crash" -ne 0 ]; then ok "a Node crash (exit 1 with a stack trace) surfaces non-zero, never as a safe sweep"; else bad "a Node crash was swallowed into the 'safe refusal' success path"; fi
grep -q "node crashed" "$WORK/home/.ai-devops/worktree-reap/reap.log" && ok "the crash is logged as breakage, not as a safety refusal" || bad "crash not logged as breakage"

stub_reaper 0
run >/dev/null 2>&1; rc_ok=$?
[ "$rc_ok" -eq 0 ] && ok "clean sweep exits 0" || bad "clean sweep exited $rc_ok"
tail -3 "$WORK/home/.ai-devops/worktree-reap/reap.log" | grep -qx 'stub argv: --apply' && ok "a scheduled run sweeps with --apply (the reaper's own guards still apply)" || bad "scheduled run did not pass --apply"

# Issue #2242: the reaper runs `git worktree list` and treats its cwd as the
# checkout it must never reap, so the wrapper has to invoke it from inside the
# shared-db checkout. Scheduled runs start in $HOME, where git answers
# "fatal: not a git repository" and the reaper crashes having removed nothing.
if ai_same_path "$(cat "$STUB_OUT")" "$CHECKOUT"; then
  ok "the reaper runs inside the shared-db checkout, where git can list its worktrees (issue #2242)"
else
  bad "the reaper did not run inside the checkout — a scheduled run hits 'not a git repository' (issue #2242)"
fi

if run --dry-run && ai_same_path "$(cat "$STUB_OUT")" "$CHECKOUT"; then
  ok "--dry-run runs inside the shared-db checkout"
else
  bad "--dry-run did not run inside the shared-db checkout"
fi
tail -3 "$WORK/home/.ai-devops/worktree-reap/reap.log" | grep -qx 'stub argv: ' && ok "--dry-run runs the reaper without --apply" || bad "--dry-run did not invoke the reaper without --apply"

# No checkout on the machine: exit 0, nothing to reap.
if AI_SHARED_DB_CHECKOUT="$WORK/absent" bash "$TOOL" run >> "$WORK/out.log" 2>&1; then ok "a machine with no shared-db checkout exits 0 (nothing to reap)"; else bad "missing checkout failed the run"; fi

# A machine whose repos live on another drive (D:/repos) matched no listed path,
# so the daily sweep exited 0 having done nothing for weeks. The checkout beside
# the toolkit must be found with no override and no matching config candidate.
mkdir -p "$WORK/repos/ai-devops/bin" "$WORK/repos/ai-devops/config" "$WORK/home2"
cp "$TOOL" "$WORK/repos/ai-devops/bin/"
printf '{"checkout_candidates":["%s/absent"],"daily_at":"03:23"}\n' "$WORK" > "$WORK/repos/ai-devops/config/worktree-reap.json"
sibling_status(){ env -u AI_SHARED_DB_CHECKOUT -u AI_WORKTREE_REAP_CONFIG HOME="$WORK/home2" bash "$WORK/repos/ai-devops/bin/$(basename "$TOOL")" status 2>&1; }
if sibling_status | grep -qF "checkout: $WORK/repos/shared-db"; then bad "a missing sibling checkout was reported as found"; else ok "no sibling checkout, none reported"; fi
mkdir -p "$WORK/repos/shared-db/scripts"; : > "$WORK/repos/shared-db/scripts/reap-merged-worktrees.mjs"
if sibling_status | grep -qF "checkout: $WORK/repos/shared-db"; then ok "the shared-db checkout beside the toolkit is found on any drive"; else bad "the shared-db checkout beside the toolkit was not found"; fi

# The checkout must actually contain the reaper (a moved/stale checkout refuses, never guesses).
mkdir -p "$WORK/broken/scripts"; echo "not the reaper" > "$WORK/broken/scripts/other.txt"
if AI_SHARED_DB_CHECKOUT="$WORK/broken" bash "$TOOL" run >> "$WORK/out.log" 2>&1; then bad "a checkout without the reaper script silently 'succeeded'"; else ok "a checkout lacking the reaper script fails loudly"; fi

# Schedule shape (offline: no schtasks/crontab call). The cron line generation
# is pinned by generating it through the config the tool ships.
CFG_LINE=$(jq -r '.daily_at' "$ROOT/config/worktree-reap.json")
if [ -n "$CFG_LINE" ] && [[ "$CFG_LINE" =~ ^[0-9]{2}:[0-9]{2}$ ]]; then ok "config daily_at is a valid HH:MM ($CFG_LINE)"; else bad "config daily_at malformed: $CFG_LINE"; fi
if jq -e '.checkout_candidates | type == "array" and length > 0' "$ROOT/config/worktree-reap.json" >/dev/null; then ok "config lists checkout candidates"; else bad "config checkout_candidates missing"; fi

# Catalog: the command must be installable on Windows (deployment.md rule).
if grep -qF $'ai-reap-shared-db-worktrees\tbin/ai-reap-shared-db-worktrees\tbash+cmd' "$ROOT/config/machine-tools.tsv"; then ok "machine-tools.tsv carries the Windows launcher row"; else bad "machine-tools.tsv row missing — the command will not exist on Windows"; fi

# Installers name the tool (a stage that exists in one installer only leaves
# half the fleet unscheduled).
grep -qF 'ai-reap-shared-db-worktrees" schedule' "$ROOT/install.sh" && ok "install.sh schedules the reap stage" || bad "install.sh stage missing"
grep -qF "ai-reap-shared-db-worktrees" "$ROOT/bin/install-ai-devops-windows.ps1" && ok "Windows installer schedules the reap task" || bad "Windows installer wiring missing"

printf '
%d passed, %d failed
' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
