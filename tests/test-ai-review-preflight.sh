#!/usr/bin/env bash
# Offline tests for bin/ai-review-preflight.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/bin/ai-review-preflight"
PASS=0; FAIL=0
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-test-harness.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export AI_REVIEW_TEST_ISOLATION=1
export AI_REVIEWER_STATE_BASE="$TMP/reviewer-state"
export AI_REVIEW_EVENT_DIR="$TMP/reviewer-events"
export AI_REVIEW_LIFECYCLE_DIR="$TMP/lifecycle"
export AI_REVIEW_SCOREBOARD_DIR="$TMP/scoreboard"
export AI_REVIEW_SCOREBOARD_FILE="$TMP/scoreboard/reviews.jsonl"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-review-public-fixture.sh"
ai_test_public_sources "$TMP"
export AI_REVIEW_QUARANTINE_DIR="$TMP/state"
# Wrapper mechanics are tested against a registry that carries every provider,
# so these checks measure install health only. Registry membership itself is
# tested separately below against the repository's real registry.
export AI_REVIEW_REGISTRY_FILE="$TMP/registry.json"
cat > "$AI_REVIEW_REGISTRY_FILE" <<'REGEOF'
{"version":1,"providers":{
 "antigravity":{"registry_state":"registered","reason":"test"},
 "claude":{"registry_state":"registered","reason":"test"},
 "codex":{"registry_state":"registered","reason":"test"},
 "deepseek":{"registry_state":"registered","reason":"test"},
 "glm":{"registry_state":"registered","reason":"test"},
 "muse":{"registry_state":"registered","reason":"test"}}}
REGEOF
export AI_REVIEW_SANDBOX_DIR="$TMP/sandboxes"
export AI_REVIEW_PREFLIGHT_TIMEOUT=3
export AI_REVIEW_CAPACITY_CONFIG="$ROOT/config/reviewer-capacity.json"

REPO="$TMP/repo"; mkdir -p "$REPO"; git -C "$REPO" init -q; git -C "$REPO" config user.name Test; git -C "$REPO" config user.email t@example.com
echo x > "$REPO/a"; git -C "$REPO" add a; git -C "$REPO" commit -qm init
mkdir -p "$TMP/bin"
cat > "$TMP/bin/good" <<'EOF'
#!/usr/bin/env bash
echo health ok
EOF
cat > "$TMP/bin/noauth" <<'EOF'
#!/usr/bin/env bash
echo 'NOT AUTHENTICATED: login required' >&2
exit 1
EOF
cat > "$TMP/bin/allowance" <<'EOF'
#!/usr/bin/env bash
echo 'HTTP 403: usage limit / allowance exhausted' >&2
exit 1
EOF
cat > "$TMP/bin/requires-muse-caller" <<'EOF'
#!/usr/bin/env bash
[ "${AI_MUSE_CALLER:-}" = preflight ] || { echo missing-caller >&2; exit 1; }
echo health ok
EOF
cat > "$TMP/bin/slow-muse-live" <<'EOF'
#!/usr/bin/env bash
[ "${AI_MUSE_CALLER:-}" = preflight ] || { echo missing-caller >&2; exit 1; }
[ "${2:-}" = --live ] && sleep 2
echo health ok
EOF
cat > "$TMP/bin/slow-muse-doctor" <<'EOF'
#!/usr/bin/env bash
[ "${AI_MUSE_CALLER:-}" = preflight ] || { echo missing-caller >&2; exit 1; }
sleep 2
echo health ok
EOF
chmod +x "$TMP/bin/"*
export AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/good"
export AI_REVIEW_CODEX_WRAPPER="$TMP/bin/good"
export AI_REVIEW_DEEPSEEK_WRAPPER="$TMP/bin/good"
export AI_DEEPSEEK_OPENCODE="$TMP/bin/good"
export MOCK_ADMISSION_PYTHON="$(command -v python3 || command -v python)" MOCK_ADMISSION_TOOL="$ROOT/tools/reviewer_admission.py"

echo '== ai-review-preflight'
check "missing executable wrapper is never usable" "AI_REVIEW_DEEPSEEK_WRAPPER='$TMP/bin/absent' $SCRIPT status deepseek | jq -e '.usable==false and .failure_class==\"wrapper-missing\"'"
printf '#!/usr/bin/env bash\necho missing-codex >&2\nexit 1\n' > "$TMP/bin/local-failed"
printf '#!/usr/bin/env bash\nexit 0\n' > "$TMP/bin/local-empty"
printf '#!/usr/bin/env bash\nsleep 4\necho healthy\n' > "$TMP/bin/local-slow"
chmod +x "$TMP/bin/local-failed" "$TMP/bin/local-empty"
chmod +x "$TMP/bin/local-slow"
check "registered Codex with failed local doctor is never usable" "AI_REVIEW_CODEX_WRAPPER='$TMP/bin/local-failed' $SCRIPT status codex | jq -e '.usable==false and .failure_class==\"local-doctor-failed\"'"
check "registered Claude with failed local doctor is never usable" "AI_REVIEW_CLAUDE_WRAPPER='$TMP/bin/local-failed' $SCRIPT usable claude | jq -e '.usable==false and .failure_class==\"local-doctor-failed\"'"
check "registered DeepSeek with failed local installation is never usable" "AI_REVIEW_DEEPSEEK_WRAPPER='$TMP/bin/local-failed' $SCRIPT status deepseek | jq -e '.usable==false and .failure_class==\"local-doctor-failed\"'"
check "empty successful local doctor cannot prove readiness" "AI_REVIEW_CODEX_WRAPPER='$TMP/bin/local-empty' $SCRIPT status codex | jq -e '.usable==false and .failure_class==\"local-doctor-failed\"'"
check "local doctor timeout cannot prove readiness" "AI_REVIEW_DOCTOR_PROBE_TIMEOUT=1 AI_REVIEW_CODEX_WRAPPER='$TMP/bin/local-slow' $SCRIPT status codex | jq -e '.usable==false and .failure_class==\"local-doctor-failed\"'"
check "restored local executable recovers without a stale quarantine" "$SCRIPT status codex | jq -e '.usable==true' && test ! -f '$AI_REVIEW_QUARANTINE_DIR/codex.json'"
for local_provider in muse; do
  wrapper_var=AI_REVIEW_MUSE_WRAPPER
  check "$local_provider nonzero local doctor refuses allocation" "env $wrapper_var='$TMP/bin/local-failed' $SCRIPT status $local_provider | jq -e '.usable==false and .failure_class==\"local-doctor-failed\"'"
  check "$local_provider empty local doctor refuses allocation" "env $wrapper_var='$TMP/bin/local-empty' $SCRIPT status $local_provider | jq -e '.usable==false and .failure_class==\"local-doctor-failed\"'"
  check "$local_provider bounded local doctor refuses timeout" "env AI_REVIEW_DOCTOR_PROBE_TIMEOUT=1 AI_REVIEW_MUSE_DOCTOR_TIMEOUT=1 $wrapper_var='$TMP/bin/local-slow' $SCRIPT status $local_provider | jq -e '.usable==false and .failure_class==\"local-doctor-failed\"'"
  check "$local_provider healthy local doctor restores readiness without inventing capacity" "env $wrapper_var='$TMP/bin/good' $SCRIPT status $local_provider | jq -e '.usable==true and .admission.state==\"unknown\"' && test ! -f '$AI_REVIEW_QUARANTINE_DIR/$local_provider.json'"
done
check "Muse readiness preserves preflight caller" "AI_REVIEW_MUSE_WRAPPER='$TMP/bin/requires-muse-caller' $SCRIPT status muse | jq -e '.usable==true'"
check "Muse readiness uses its independent offline doctor budget" "AI_REVIEW_DOCTOR_PROBE_TIMEOUT=1 AI_REVIEW_MUSE_DOCTOR_TIMEOUT=4 AI_REVIEW_MUSE_WRAPPER='$TMP/bin/slow-muse-doctor' $SCRIPT status muse | jq -e '.usable==true'"
check "actual Muse offline wrapper refuses an empty installation" "HOME='$TMP/actual-muse-home' USERPROFILE='' AI_MUSE_ENGINE=opencode AI_REVIEW_MUSE_WRAPPER='$ROOT/bin/ai-muse' $SCRIPT status muse | jq -e '.usable==false and .failure_class==\"local-doctor-failed\"'"
# The pinned DeepSeek Harness (tools/reviewer_routes.py resolver) is the
# DeepSeek review runtime. Stand in for an installed one by default.
export AI_REVIEW_SIMPLE_DSH="$TMP/bin/good"
deepseek_missing_runtime_status() {
  (
    unset AI_REVIEW_SIMPLE_DSH AI_DEEPSEEK_ENGINE
    [ -z "${1:-}" ] || export AI_DEEPSEEK_ENGINE="$1"
    export HOME="$TMP/no-harness-home"
    export USERPROFILE="$HOME"
    mkdir -p "$HOME"
    # Hide only the provider runtime. The actual wrapper's doctor reads the
    # operating-system profile's protected key store, which clean CI runners
    # lack, so a passing offline doctor stands in for it here; the runtime
    # gate under test lives in preflight, not in the wrapper.
    AI_REVIEW_DEEPSEEK_WRAPPER="$TMP/bin/good" "$SCRIPT" status deepseek
  )
}
check "an installed OpenCode cannot stand in for the missing DeepSeek Harness" "( export AI_DEEPSEEK_OPENCODE='$TMP/bin/good'; deepseek_missing_runtime_status ) | jq -e '.usable==false and .failure_class==\"local-dependency-unavailable\"'"
check "API doctor cannot make missing ordinary DeepSeek runtime usable" "deepseek_missing_runtime_status | jq -e '.usable==false and .status==\"installation-unavailable\" and .failure_class==\"local-dependency-unavailable\" and .admission.state==\"unknown\"'"
check "ambient first-install engine cannot bypass ordinary DeepSeek readiness" "deepseek_missing_runtime_status attachment-api | jq -e '.usable==false and .failure_class==\"local-dependency-unavailable\"'"
check "restored ordinary DeepSeek runtime preserves unknown capacity and becomes usable" "$SCRIPT status deepseek | jq -e '.usable==true and .admission.state==\"unknown\" and .admission.quota_state==\"unknown\"' && test ! -f '$AI_REVIEW_QUARANTINE_DIR/deepseek.json'"
mkdir -p "$REPO/.ai-review"
printf '%s\n' "$REPO" > "$REPO/.ai-review/.ai-review-packet"
printf 'live-review-evidence\n' > "$REPO/.ai-review/sentinel"
check "valid provider passes offline checks" "$SCRIPT check antigravity '$REPO' | grep -q 'packet=verified'"
check "unsupported GLM capacity is explicit unknown" "$SCRIPT capacity glm --json | jq -e '.state==\"unknown\" and .reason==\"unsupported-interface\" and .reset_at==null'"
check "unsupported capacity separates qualified policy from observed version" "$SCRIPT capacity glm --json | jq -e '.provider_version==\"unverified\" and .qualified_version==\"opencode-1.18.12\"'"
check "capacity requires its JSON contract flag" "! $SCRIPT capacity glm"
check "capacity timeout comes from the strict policy" "AI_REVIEW_CAPACITY_TIMEOUT= $SCRIPT capacity glm --json | jq -e '.state==\"unknown\"'"
check "unsupported capacity performs no network request" "AI_DEVOPS_TEST_MODE=1 AI_REVIEW_CAPACITY_TEST_COUNT_FILE='$TMP/no-contact' $SCRIPT capacity glm --json | jq -e '.state==\"unknown\"' && test ! -e '$TMP/no-contact'"
NOW_ISO="$(date -u +%FT%TZ)"
CAP_COUNT="$TMP/capacity-count"; : > "$CAP_COUNT"
AVAILABLE="$(jq -nc --arg now "$NOW_ISO" '{schema_version:1,provider:"glm",state:"available",checked_at:$now,provider_version:"0.36.1",credential_profile_scope:"local-profile",model_scope:"zai-coding-plan/glm-5.4",source_kind:"synthetic-fixture",reason:"reported-capacity",reset_at:null}')"
check "qualified available capacity validates" "AI_DEVOPS_TEST_MODE=1 AI_REVIEW_CAPACITY_TEST_COUNT_FILE='$CAP_COUNT' AI_REVIEW_CAPACITY_TEST_RESPONSE='$AVAILABLE' $SCRIPT capacity glm --json | jq -e '.state==\"available\" and .credential_profile_scope==\"local-profile\"'"
check "capacity probe is attempted exactly once" "test \"\$(wc -l < '$CAP_COUNT')\" -eq 1"
EXHAUSTED="$(jq -nc --arg now "$NOW_ISO" '{schema_version:1,provider:"glm",state:"exhausted",checked_at:$now,provider_version:"1.0.13",credential_profile_scope:"local-profile",model_scope:null,source_kind:"synthetic-fixture",reason:"reported-exhaustion",reset_at:null}')"
check "qualified exhaustion validates without invented reset" "AI_DEVOPS_TEST_MODE=1 AI_REVIEW_CAPACITY_TEST_RESPONSE='$EXHAUSTED' $SCRIPT capacity glm --json | jq -e '.state==\"exhausted\" and .reset_at==null'"
check "wrong credential scope becomes unknown" "AI_DEVOPS_TEST_MODE=1 AI_REVIEW_CAPACITY_EXPECTED_PROFILE=other-profile AI_REVIEW_CAPACITY_TEST_RESPONSE='$EXHAUSTED' $SCRIPT capacity glm --json | jq -e '.state==\"unknown\" and .reason==\"wrong-scope\"'"
MALFORMED='{"schema_version":1,"provider":"glm","state":"exhausted","checked_at":"bad","provider_version":"1","credential_profile_scope":null,"model_scope":null,"source_kind":"http-429","reason":"reported-exhaustion","reset_at":null}'
check "429 and unscoped exhaustion cannot become quota truth" "AI_DEVOPS_TEST_MODE=1 AI_REVIEW_CAPACITY_TEST_RESPONSE='$MALFORMED' $SCRIPT capacity glm --json | jq -e '.state==\"unknown\" and .reason==\"malformed-response\"'"
STALE="$(jq -nc '{schema_version:1,provider:"glm",state:"available",checked_at:"2020-01-01T00:00:00Z",provider_version:"0.36.1",credential_profile_scope:"local-profile",model_scope:null,source_kind:"synthetic-fixture",reason:"reported-capacity",reset_at:null}')"
check "stale capacity becomes explicit unknown" "AI_DEVOPS_TEST_MODE=1 AI_REVIEW_CAPACITY_TEST_RESPONSE='$STALE' $SCRIPT capacity glm --json | jq -e '.state==\"unknown\" and .reason==\"stale-response\"'"
check "live review packet is never touched" "grep -qx 'live-review-evidence' '$REPO/.ai-review/sentinel'"
check "disposable preflight snapshot is cleaned" "test -z \"\$(find '$TMP/sandboxes' -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)\""
check "bad base is refused before provider" "! $SCRIPT check antigravity '$REPO' --base deadbeef"
check "unknown provider is refused" "! $SCRIPT check nope '$REPO'"
check "status names the exact resolved wrapper command per provider" "env -u AI_REVIEW_ANTIGRAVITY_WRAPPER $SCRIPT status antigravity | jq -e '.wrapper_command==\"ai-antigravity\" and (.wrapper_path|endswith(\"/ai-antigravity\"))' && env -u AI_REVIEW_DEEPSEEK_WRAPPER $SCRIPT status deepseek | jq -e '.wrapper_command==\"ai-deepseek-agent\"' && env -u AI_REVIEW_CODEX_WRAPPER $SCRIPT status codex | jq -e '.wrapper_command==\"ai-codex-review\"'"
check "check prints the exact resolved wrapper command" "$SCRIPT check antigravity '$REPO' 2>&1 | grep -qF 'antigravity wrapper command: good ($TMP/bin/good)'"
check "a crashing provider check still emits an unusable row and later providers still report" "mkdir -p '$TMP/crashq'; printf 'not json' > '$TMP/crashq/glm.json'; out=\$(AI_REVIEW_QUARANTINE_DIR='$TMP/crashq' $SCRIPT usable 2>/dev/null); printf '%s\n' \"\$out\" | jq -se 'map(select(.provider==\"glm\"))[0].usable==false and (map(.provider)|index(\"deepseek\"))!=null'"
check "all active providers are registered" "for p in codex glm muse antigravity deepseek; do $SCRIPT status \"\$p\" | grep -q \"\\\"provider\\\":\\\"\$p\\\"\" || exit 1; done"
check "A non-installed preflight copy never records a shared provider quarantine" "env -u AI_REVIEW_QUARANTINE_DIR PATH=/usr/bin:/bin HOME='$TMP/nonint-home' $SCRIPT quarantine antigravity provider-unhealthy --seconds 5 >/dev/null 2>&1; ! test -e '$TMP/nonint-home/.local/state/ai-devops/review-quarantine/antigravity.json'"
mkdir -p "$TMP/wrapper-bin" "$TMP/wrapper-home"
# CRLF, exactly as install-machine-tools.ps1 writes it.
printf '#!/usr/bin/env bash\r\n# Managed by ai-devops install-machine-tools.ps1.\r\n# source-sha=0\r\nexport HOME="%s"\r\nexec "%s" "$@"' "$TMP/wrapper-home" "$SCRIPT" > "$TMP/wrapper-bin/ai-review-preflight"
chmod +x "$TMP/wrapper-bin/ai-review-preflight"
check "A Windows-style managed launcher counts as the installed toolkit and records the shared quarantine (#1698)" "env -u AI_REVIEW_QUARANTINE_DIR PATH='$TMP/wrapper-bin':\"\$PATH\" HOME='$TMP/wrapper-home' $SCRIPT quarantine antigravity provider-unhealthy --seconds 5 >/dev/null 2>&1; test -e '$TMP/wrapper-home/.local/state/ai-devops/review-quarantine/antigravity.json'"
printf '#!/usr/bin/env bash\r\n# Managed by ai-devops install-machine-tools.ps1.\r\nexec "/nonexistent/ai-review-preflight" "$@"' > "$TMP/wrapper-bin/ai-review-preflight"
check "A managed launcher pointing at another copy does not record the shared quarantine" "env -u AI_REVIEW_QUARANTINE_DIR PATH='$TMP/wrapper-bin':\"\$PATH\" HOME='$TMP/wrapper-home2' $SCRIPT quarantine antigravity provider-unhealthy --seconds 5 >/dev/null 2>&1; ! test -e '$TMP/wrapper-home2/.local/state/ai-devops/review-quarantine/antigravity.json'"
echo '== known-broken providers are un-drawable even when live-qualified (#1035)'
# Regression for the shared-db allocator drawing a reviewer that was
# known-broken on edge-dev (until ai-devops#1035). Health must not make a
# known-broken provider drawable: preflight reports it un-drawable with
# failure_class provider_unavailable BEFORE any replacement sequence is spent,
# so the allocator's allocatableReviewers() skips it. Clearing the marker restores
# the already-qualified provider without re-qualifying.
check "Antigravity is drawable while healthy (baseline)" "$SCRIPT usable antigravity | jq -e '.status==\"installed-healthy\" and .usable==true'"
check "known-broken Antigravity is un-drawable with provider_unavailable despite being healthy" "$SCRIPT known-broken antigravity 'Antigravity is broken on edge-dev until ai-devops#1035' --issue 1035 && $SCRIPT usable antigravity | jq -e '.status==\"known-broken\" and .failure_class==\"provider_unavailable\" and .usable==false'"
check "known-broken Antigravity is skipped before a sequence is consumed (usable false)" "$SCRIPT usable antigravity | jq -e '.usable==false'"
check "clearing known-broken restores Antigravity to drawable" "$SCRIPT clear antigravity && $SCRIPT usable antigravity | jq -e '.status==\"installed-healthy\" and .usable==true'"
echo '== automatic requalification (#804)'
check "explain covers live-qualification-required" "$SCRIPT explain live-qualification-required | grep -q requalify"
check "requalify refuses a provider without a live-qualification contract" "! $SCRIPT requalify antigravity"
check "requalify on a host with no records is a no-op that still passes" "AI_REVIEW_QUARANTINE_DIR='$TMP/no-records-state' $SCRIPT requalify && test -z \"\$(find '$TMP/no-records-state' -name '*-live-qualified.json' 2>/dev/null)\""
# #1431 C5: a known exhausted allowance skips the reviewer until its reset.
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "%s/c5-provider-calls"\nexec "%s/bin/good" "$@"\n' "$TMP" "$TMP" > "$TMP/bin/c5-counting"
chmod +x "$TMP/bin/c5-counting"
c5_hold(){ jq --arg at "$1" --argjson now "$(date +%s)" '.capacity_hold={provider:"antigravity",failure_class:"allowance-exhausted",credential_profile_scope:null,model_scope:null,observed_epoch:($now-60),reset_at:$at,next_check_epoch:$now,record_id:"c5-fixture"}' "$AI_REVIEW_QUARANTINE_DIR/antigravity.json" > "$TMP/c5.json" && mv "$TMP/c5.json" "$AI_REVIEW_QUARANTINE_DIR/antigravity.json"; }
c5_hold "$(date -u -d '@'"$(( $(date +%s) + 86400 ))" +%FT%TZ)"
rm -f "$TMP/c5-provider-calls"
check "skip_until_quota_reset: future reset refuses with the EST line and makes zero provider calls" "out=\$(AI_REVIEW_ANTIGRAVITY_WRAPPER='$TMP/bin/c5-counting' $SCRIPT check antigravity '$REPO' 2>&1); rc=\$?; [ \$rc -eq 3 ] && printf '%s' \"\$out\" | grep -Eq 'antigravity quota exhausted until .* E[SD]T; skipped with no provider call' && test ! -e '$TMP/c5-provider-calls'"
c5_hold "$(date -u -d '@'"$(( $(date +%s) - 5 ))" +%FT%TZ)"
check "dispatch_after_reset: a passed reset lifts the hold and the provider is contacted again" "AI_REVIEW_ANTIGRAVITY_WRAPPER='$TMP/bin/c5-counting' $SCRIPT check antigravity '$REPO' > '$TMP/c5-after.log' 2>&1; ! grep -q 'quota exhausted' '$TMP/c5-after.log' && test -s '$TMP/c5-provider-calls' && jq -e '.capacity_hold==null' '$AI_REVIEW_QUARANTINE_DIR/antigravity.json'"

echo '== post-merge reviewer hook (#804)'
HOOKTEST="$TMP/hooktest"; HOOK_ORIGIN="$HOOKTEST/origin.git"; HOOK_CLONE="$HOOKTEST/clone"
# The real hook records plain pulls in the task-gates state log; keep that
# record inside this fixture so live ai-task-gates never warns about it (#1783).
LIVE_ADV_LOG="${AI_TASK_GATES_DIR:-$HOME/.local/state/ai-devops/task-gates}/unprotected-advances.log"
LIVE_ADV_BEFORE="$(cat "$LIVE_ADV_LOG" 2>/dev/null | sha256sum)"
export AI_TASK_GATES_DIR="$HOOKTEST/task-gates"
git init -q --bare -b main "$HOOK_ORIGIN"
git clone -q "$HOOK_ORIGIN" "$HOOK_CLONE" 2>/dev/null
git -C "$HOOK_CLONE" config user.name Test; git -C "$HOOK_CLONE" config user.email t@example.com
mkdir -p "$HOOK_CLONE/bin"
printf '#!/usr/bin/env bash\nprintf "gitdir=[%%s]\\n" "${GIT_DIR:-}" >> "%s/hook-called"\nexit 0\n' "$TMP" > "$HOOK_CLONE/bin/ai-review-preflight"
chmod +x "$HOOK_CLONE/bin/ai-review-preflight"
cp "$ROOT/hooks/post-merge" "$HOOK_CLONE/.git/hooks/post-merge"
chmod +x "$HOOK_CLONE/.git/hooks/post-merge"
echo a > "$HOOK_CLONE/a"; git -C "$HOOK_CLONE" add a; git -C "$HOOK_CLONE" commit -qm one; git -C "$HOOK_CLONE" push -q origin main
echo b > "$HOOK_CLONE/b"; git -C "$HOOK_CLONE" add b; git -C "$HOOK_CLONE" commit -qm two; git -C "$HOOK_CLONE" push -q origin main
git -C "$HOOK_CLONE" reset -q --hard HEAD~1
git -C "$HOOK_CLONE" pull -q --ff-only
check "the managed hook fires after a main pull" "test -f '$TMP/hook-called'"
check "the hook strips git hook environment before requalify" "grep -q 'gitdir=\[\]' '$TMP/hook-called'"
rm -f "$TMP/hook-called"
git -C "$HOOK_CLONE" reset -q --hard HEAD~1
"$HOOK_CLONE/.git/hooks/post-merge"
check "the hook skips an older mainline commit" "test ! -e '$TMP/hook-called'"
git -C "$HOOK_CLONE" pull -q --ff-only
rm -f "$TMP/hook-called"
git -C "$HOOK_CLONE" checkout -qb feature HEAD~1
echo c > "$HOOK_CLONE/c"; git -C "$HOOK_CLONE" add c; git -C "$HOOK_CLONE" commit -qm three
git -C "$HOOK_CLONE" fetch -q origin
git -C "$HOOK_CLONE" merge -q origin/main -m "merge main into feature" >/dev/null 2>&1
check "the hook skips a development branch merge" "test ! -e '$TMP/hook-called'"
rm -rf "$HOOK_CLONE/bin"
git -C "$HOOK_CLONE" checkout -q main
git -C "$HOOK_CLONE" reset -q --hard HEAD~1
HOOK_SILENT="$(git -C "$HOOK_CLONE" pull -q --ff-only 2>&1)"; HOOK_RC=$?
[ "$HOOK_RC" -eq 0 ] && [ -z "$HOOK_SILENT" ] && ok "the hook stays silent when the toolkit command is absent" || bad "the hook stays silent when the toolkit command is absent"
check "the shipped hook carries the managed marker" "grep -q '^# ai-devops-managed: reviewer auto-requalification' '$ROOT/hooks/post-merge'"
check "the shipped hook fails hard when its exec target is missing" "grep -q '^set -euo pipefail' '$ROOT/hooks/post-merge'"

check "synthetic hook pulls record only in the fixture state log" "grep -qF 'hooktest/clone' '$HOOKTEST/task-gates/unprotected-advances.log' && [ \"\$(cat '$LIVE_ADV_LOG' 2>/dev/null | sha256sum)\" = '$LIVE_ADV_BEFORE' ]"
unset AI_TASK_GATES_DIR

echo '== managed hook installer (#804)'
HOOK_INSTALL="$ROOT/bin/ai-install-post-merge-hook"
# #1836: the installed main guard refuses a plain pull (and a detached move)
# in the primary checkout and restores its files (never a refused commit's own
# work), allows fetch and other-branch work in a linked
# worktree, and lets the installers' empty core.hooksPath advance main.
GUARD="$TMP/guard"; git init -q --bare -b main "$GUARD/origin.git"
git clone -q "$GUARD/origin.git" "$GUARD/c" 2>/dev/null
git -C "$GUARD/c" config user.name Test; git -C "$GUARD/c" config user.email t@example.com
git -C "$GUARD/c" config core.hooksPath "$GUARD/c/.git/hooks"
for n in 1 2; do echo "$n" > "$GUARD/c/f"; git -C "$GUARD/c" add f; git -C "$GUARD/c" commit -qm "c$n"; git -C "$GUARD/c" push -q origin main; done
git -C "$GUARD/c" reset -q --hard HEAD~1; GUARD_OLD="$(git -C "$GUARD/c" rev-parse HEAD)"
git -C "$GUARD/c" worktree add -q -b dev "$GUARD/wt" 2>/dev/null
mkdir -p "$GUARD/empty"
if "$HOOK_INSTALL" --repo "$GUARD/c" >/dev/null && test -x "$GUARD/c/.git/hooks/reference-transaction" &&
   GUARD_ERR="$(git -C "$GUARD/c" pull -q --ff-only 2>&1)"; [ $? -ne 0 ] &&
   printf '%s' "$GUARD_ERR" | grep -q 'protected installer' &&
   [ "$(git -C "$GUARD/c" rev-parse HEAD)" = "$GUARD_OLD" ] &&
   [ -z "$(git -C "$GUARD/c" status --porcelain --untracked-files=no)" ] && [ "$(cat "$GUARD/c/f")" = 1 ] &&
   ! git -C "$GUARD/c" checkout -q --detach origin/main 2>/dev/null &&
   [ -z "$(git -C "$GUARD/c" status --porcelain --untracked-files=no)" ] &&
   echo own > "$GUARD/c/own" && git -C "$GUARD/c" add own && ! git -C "$GUARD/c" commit -qm own 2>/dev/null &&
   [ "$(cat "$GUARD/c/own")" = own ] && ! git -C "$GUARD/c" diff --cached --quiet HEAD -- own &&
   git -C "$GUARD/c" rm -q --cached own && rm -f "$GUARD/c/own" &&
   echo mine > "$GUARD/c/f" && git -C "$GUARD/c" -c core.hooksPath="$GUARD/empty" commit -qam mine &&
   ! git -C "$GUARD/c" pull -q --no-rebase --no-edit -X ours 2>/dev/null &&
   test -f "$GUARD/c/.git/MERGE_HEAD" && git -C "$GUARD/c" merge --abort &&
   ! test -f "$GUARD/c/.git/MERGE_HEAD" && [ "$(cat "$GUARD/c/f")" = mine ] &&
   git -C "$GUARD/c" -c core.hooksPath="$GUARD/empty" reset -q --hard "$GUARD_OLD" &&
   git -C "$GUARD/c" fetch -q origin &&
   echo w > "$GUARD/wt/w" && git -C "$GUARD/wt" add w && git -C "$GUARD/wt" commit -qm wt &&
   git -C "$GUARD/c" -c core.hooksPath="$GUARD/empty" merge -q --ff-only origin/main &&
   [ "$(git -C "$GUARD/c" rev-parse HEAD)" = "$(git -C "$GUARD/c" rev-parse origin/main)" ]; then
  ok "the installed main guard refuses a plain pull but not fetch, other branches, or the installer route"
else
  bad "the installed main guard refuses a plain pull but not fetch, other branches, or the installer route"
fi
# #2535: pack-refs (and gc/maintenance behind a fetch) folds each loose ref
# through a value-preserving create/delete pair; those pass, and a real move
# of main afterwards still refuses.
GUARD_VAL="$(git -C "$GUARD/c" rev-parse refs/heads/main)"
echo p > "$GUARD/c/p"; git -C "$GUARD/c" add p
git -C "$GUARD/c" -c core.hooksPath="$GUARD/empty" commit -qm p
git -C "$GUARD/c" -c core.hooksPath="$GUARD/empty" push -q origin main
git -C "$GUARD/c" -c core.hooksPath="$GUARD/empty" reset -q --hard "$GUARD_VAL"
if git -C "$GUARD/c" pack-refs --all 2>/dev/null &&
   [ "$(git -C "$GUARD/c" rev-parse refs/heads/main)" = "$GUARD_VAL" ] &&
   ! git -C "$GUARD/c" pull -q --ff-only 2>/dev/null; then
  ok "pack-refs passes the main guard; a later plain pull still refuses"
else
  bad "pack-refs passes the main guard; a later plain pull still refuses"
fi
# Synthetic transaction shapes drive the hook directly so the allowance holds
# whatever shape a git version gives manual deletes (#2535). Same-value
# update-ref is a no-op that writes nothing, so build the pack-refs mid-state
# (loose ref and packed-refs both at the same value) through the installer
# route first.
GUARD_VAL2="$(git -C "$GUARD/c" rev-parse refs/heads/main)"
GUARD_OTHER="$(git -C "$GUARD/c" rev-parse origin/main)"
guard_txn() { # $1=old $2=new $3=ref
  printf '%s %s %s\n' "$1" "$2" "$3" | ( cd "$GUARD/c" && bash "$ROOT/hooks/reference-transaction" prepared ) >/dev/null 2>&1
}
if [ "$GUARD_OLD" != "$GUARD_VAL2" ] && guard_txn "$GUARD_OLD" "$GUARD_VAL2" refs/heads/main; then
  ok "a stale packed commit is harmless when main already resolves to the new commit"
else
  bad "a stale packed commit is harmless when main already resolves to the new commit"
fi
if git -C "$GUARD/c" -c core.hooksPath="$GUARD/empty" update-ref refs/heads/main "$GUARD_OTHER" &&
   git -C "$GUARD/c" -c core.hooksPath="$GUARD/empty" update-ref refs/heads/main "$GUARD_VAL2" &&
   guard_txn 0000000000000000000000000000000000000000 "$GUARD_VAL2" refs/heads/main &&
   guard_txn "$GUARD_VAL2" 0000000000000000000000000000000000000000 refs/heads/main &&
   ! guard_txn 0000000000000000000000000000000000000000 "$GUARD_OTHER" refs/heads/main; then
  ok "the guard allows only value-preserving pack transactions on main"
else
  bad "the guard allows only value-preserving pack transactions on main"
fi
# git 2.53 sets up a new linked worktree's HEAD without its GIT_DIR, so the
# hook sees it as the primary; adding a worktree must still work while the
# primary stays guarded (#1783, edge-dev3).
GUARD_HEAD="$(git -C "$GUARD/c" rev-parse HEAD)"
if git -C "$GUARD/c" worktree add -q --detach "$GUARD/wt2" "$GUARD_OLD" 2>/dev/null &&
   [ "$(git -C "$GUARD/wt2" rev-parse HEAD)" = "$GUARD_OLD" ] &&
   ! git -C "$GUARD/c" checkout -q --detach "$GUARD_OLD" 2>/dev/null &&
   [ "$(git -C "$GUARD/c" rev-parse HEAD)" = "$GUARD_HEAD" ]; then
  ok "the installed main guard allows a new linked worktree from the primary"
else
  bad "the installed main guard allows a new linked worktree from the primary"
fi
# A stale worktree HEAD.lock left by an interrupted `git worktree add` must not
# reopen primary HEAD moves; only a lock written in the last minute counts.
# Drive the hook directly with no primary HEAD.lock, varying only the age (#1901).
mkdir -p "$GUARD/c/.git/worktrees/stale"
: > "$GUARD/c/.git/worktrees/stale/HEAD.lock"
guard_hook_head_move() {
  printf '%s %s HEAD\n' "$GUARD_HEAD" "$GUARD_OLD" | ( cd "$GUARD/c" && bash "$ROOT/hooks/reference-transaction" prepared ) >/dev/null 2>&1
}
if guard_hook_head_move; then
  ok "a fresh worktree lock still marks a new linked worktree"
else
  bad "a fresh worktree lock still marks a new linked worktree"
fi
touch -d '10 minutes ago' "$GUARD/c/.git/worktrees/stale/HEAD.lock"
if ! guard_hook_head_move; then
  ok "a stale worktree lock does not reopen primary HEAD moves"
else
  bad "a stale worktree lock does not reopen primary HEAD moves"
fi
rm -f "$GUARD/c/.git/ai-devops-main-guard-refused"
rm -rf "$GUARD/c/.git/worktrees/stale"
check "the hook installer is committed executable" "test \"\$(git -C '$ROOT' ls-files -s -- bin/ai-install-post-merge-hook | awk '{print \$1}')\" = 100755"
check "the shipped hook is committed executable" "test \"\$(git -C '$ROOT' ls-files -s -- hooks/post-merge | awk '{print \$1}')\" = 100755"
FIXTURE="$TMP/hook-fixture"
git init -q -b main "$FIXTURE"
git -C "$FIXTURE" config user.name Test; git -C "$FIXTURE" config user.email t@example.com
printf 'x\n' > "$FIXTURE/x"; git -C "$FIXTURE" add x; git -C "$FIXTURE" commit -qm one
check "dry-run install writes nothing" "'$HOOK_INSTALL' --repo '$FIXTURE' --dry-run && test ! -e '$FIXTURE/.git/hooks/post-merge'"
mkdir -p "$FIXTURE/.git/hooks"; cp "$ROOT/hooks/post-merge" "$FIXTURE/.git/hooks/post-merge"; chmod +x "$FIXTURE/.git/hooks/post-merge"
check "install retires an owned managed hook (#2073)" "'$HOOK_INSTALL' --repo '$FIXTURE' && test ! -e '$FIXTURE/.git/hooks/post-merge'"
check "reinstall with no hook stays a no-op" "'$HOOK_INSTALL' --repo '$FIXTURE' && test ! -e '$FIXTURE/.git/hooks/post-merge'"
printf '#!/bin/sh\n# local customization\ntrue\n' > "$FIXTURE/.git/hooks/post-merge"
check "a foreign hook is never touched" "'$HOOK_INSTALL' --repo '$FIXTURE' && grep -q 'local customization' '$FIXTURE/.git/hooks/post-merge'"
cp "$ROOT/hooks/post-merge" "$FIXTURE/.git/hooks/post-merge"
check "dry-run remove writes nothing" "'$HOOK_INSTALL' --remove --repo '$FIXTURE' --dry-run && test -e '$FIXTURE/.git/hooks/post-merge'"
printf '\n# drifted\n' >> "$FIXTURE/.git/hooks/post-merge"
check "a drifted managed hook is preserved on remove" "'$HOOK_INSTALL' --remove --repo '$FIXTURE' && test -e '$FIXTURE/.git/hooks/post-merge'"
cp "$ROOT/hooks/post-merge" "$FIXTURE/.git/hooks/post-merge"
chmod +x "$FIXTURE/.git/hooks/post-merge"
check "an owned matching hook is removed" "'$HOOK_INSTALL' --remove --repo '$FIXTURE' && test ! -e '$FIXTURE/.git/hooks/post-merge'"
check "remove without an owned hook is a no-op" "'$HOOK_INSTALL' --remove --repo '$FIXTURE'"
check "a non-repository target is refused for install" "! '$HOOK_INSTALL' --repo '$TMP/not-a-repo'"
check "a non-repository target has nothing to remove" "'$HOOK_INSTALL' --remove --repo '$TMP/not-a-repo'"
ln -s "$HOOK_INSTALL" "$TMP/bin/hook-tool-link" 2>/dev/null || true
if [ -L "$TMP/bin/hook-tool-link" ]; then
  cp "$ROOT/hooks/post-merge" "$FIXTURE/.git/hooks/post-merge"; chmod +x "$FIXTURE/.git/hooks/post-merge"
  check "the installer resolves a PATH symlink to its shipped hook" "'$TMP/bin/hook-tool-link' --repo '$FIXTURE' && test ! -e '$FIXTURE/.git/hooks/post-merge'"
else
  echo "SKIP: the installer resolves a PATH symlink to its shipped hook (ln -s cannot create symlinks here; readlink contract unexercised)"
fi
check "install.sh runs the shared hook installer" "grep -q 'ai-install-post-merge-hook' '$ROOT/install.sh'"
check "the Windows installer runs the shared hook installer" "grep -q 'ai-install-post-merge-hook' '$ROOT/bin/install-ai-devops-windows.ps1'"
check "the Windows installer disables hooks on its own fast-forward" "grep -q 'core.hooksPath' '$ROOT/bin/install-ai-devops-windows.ps1'"
check "update.sh disables hooks on its own pull" "grep -q 'core.hooksPath' '$ROOT/update.sh'"
check "uninstall removes the hook through the shared script" "grep -q 'bin/ai-install-post-merge-hook' '$ROOT/uninstall.sh' && grep -q -- '--remove.*--repo' '$ROOT/uninstall.sh'"
check "the hook tree is pinned to LF" "grep -q '^hooks/.*text eol=lf' '$ROOT/.gitattributes'"
check "line-ending checks scan the hook tree" "grep -q \"'hooks/\*'\" '$ROOT/tests/test-line-endings.sh'"
check "Codex status is available with its doctor contract" "$SCRIPT status codex | jq -e '.status==\"installed-healthy\"'"
check "Codex preflight uses its doctor contract" "$SCRIPT check codex '$REPO' | grep -q 'health=ok'"
check "DeepSeek status is available with its doctor contract" "$SCRIPT status deepseek | jq -e '.status==\"installed-healthy\"'"
check "DeepSeek preflight uses its doctor contract" "$SCRIPT check deepseek '$REPO' | grep -q 'health=ok'"
mkdir -p "$TMP/noauth-home" "$TMP/noauth-config"
# AI_DEEPSEEK_TEST_DIR makes the wrapper honor this isolated HOME; production
# mode intentionally anchors the key store to the OS user profile instead.
NOAUTH_OUT="$(env -u DEEPSEEK_API_KEY HOME="$TMP/noauth-home" AI_DEEPSEEK_TEST_DIR="$TMP/noauth-home" AI_DEVOPS_CONFIG_DIR="$TMP/noauth-config" AI_REVIEW_DEEPSEEK_WRAPPER="$ROOT/bin/ai-deepseek-agent" "$SCRIPT" check deepseek "$REPO" 2>&1)"; NOAUTH_RC=$?
[ "$NOAUTH_RC" -ne 0 ] && ! printf '%s' "$NOAUTH_OUT" | grep -q 'health=ok' && ok "DeepSeek without key or governed reference cannot pass offline preflight" || bad "DeepSeek without key or governed reference cannot pass offline preflight"
"$SCRIPT" clear deepseek >/dev/null 2>&1 || true
export AI_REVIEW_MUSE_WRAPPER="$TMP/bin/requires-muse-caller"
check "Muse preflight supplies its mandatory caller identity" "$SCRIPT check muse '$REPO' | grep -q 'health=ok'"
check "Muse live preflight outlasts the short check budget" "AI_REVIEW_PREFLIGHT_TIMEOUT=1 AI_REVIEW_MUSE_WRAPPER='$TMP/bin/slow-muse-live' $SCRIPT check muse '$REPO' --live | grep -q 'health=ok'"
check "Muse live preflight still times out past its own budget" "AI_REVIEW_MUSE_QUALIFY_TIMEOUT=1 AI_REVIEW_MUSE_WRAPPER='$TMP/bin/slow-muse-live' $SCRIPT check muse '$REPO' --live 2>&1 | grep -q 'provider-timeout'"
"$SCRIPT" clear muse >/dev/null 2>&1 || true
check "Muse offline doctor outlasts the short check budget" "AI_REVIEW_PREFLIGHT_TIMEOUT=1 AI_REVIEW_MUSE_WRAPPER='$TMP/bin/slow-muse-doctor' $SCRIPT check muse '$REPO' | grep -q 'health=ok'"
"$SCRIPT" clear muse >/dev/null 2>&1 || true
check "Muse offline doctor still times out past its own budget" "AI_REVIEW_MUSE_DOCTOR_TIMEOUT=1 AI_REVIEW_MUSE_WRAPPER='$TMP/bin/slow-muse-doctor' $SCRIPT check muse '$REPO' 2>&1 | grep -q 'muse probe timed out'"
"$SCRIPT" clear muse >/dev/null 2>&1 || true

export AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/noauth"
export MOCK_PREFLIGHT_EVIDENCE_LOG="$TMP/evidence-operations"
export MOCK_PREFLIGHT_PACKET="$ROOT/bin/ai-review-packet"
export MOCK_PREFLIGHT_SANDBOX="$ROOT/bin/ai-review-sandbox"
cat > "$TMP/bin/packet-observer" <<'EOF'
#!/usr/bin/env bash
printf 'packet %s\n' "$1" >> "$MOCK_PREFLIGHT_EVIDENCE_LOG"
if [ "$1" = verify ]; then printf 'receipt=%s\n' "${AI_REVIEW_SOURCE_RECEIPT_FILE:-}" >> "$MOCK_PREFLIGHT_EVIDENCE_LOG"; fi
if [ "${MOCK_PREFLIGHT_VERIFY_FAIL:-0}" = 1 ] && [ "$1" = verify ]; then exit 79; fi
exec "$MOCK_PREFLIGHT_PACKET" "$@"
EOF
cat > "$TMP/bin/sandbox-observer" <<'EOF'
#!/usr/bin/env bash
printf 'sandbox %s\n' "$1" >> "$MOCK_PREFLIGHT_EVIDENCE_LOG"
exec "$MOCK_PREFLIGHT_SANDBOX" "$@"
EOF
chmod +x "$TMP/bin/packet-observer" "$TMP/bin/sandbox-observer"
START=$(date +%s); OUT="$(AI_REVIEW_PACKET_BIN="$TMP/bin/packet-observer" AI_REVIEW_SANDBOX_BIN="$TMP/bin/sandbox-observer" $SCRIPT check antigravity "$REPO" 2>&1)"; RC=$?; ELAPSED=$(( $(date +%s) - START ))
[ "$RC" -ne 0 ] && ok "invalid Antigravity credential fails" || bad "invalid Antigravity credential fails"
[ "$ELAPSED" -lt 10 ] && ok "invalid Antigravity credential fails under ten seconds" || bad "invalid Antigravity credential fails under ten seconds"
[ ! -e "$MOCK_PREFLIGHT_EVIDENCE_LOG" ] && ok "unhealthy provider is rejected before preparing review evidence" || bad "unhealthy provider is rejected before preparing review evidence"
printf '%s' "$OUT" | grep -q authentication-failed && ok "authentication failure is classified" || bad "authentication failure is classified"
check "failed provider is quarantined with the shared status contract" "$SCRIPT status antigravity | jq -e '.status==\"quarantined\" and .failure_class==\"authentication-failed\"'"

check "quarantine skips provider without contact" "echo old > '$TMP/contact'; AI_REVIEW_ANTIGRAVITY_WRAPPER='$TMP/contact' $SCRIPT check antigravity '$REPO' 2>&1 | grep -q quarantined"
check "clear removes quarantine" "$SCRIPT clear antigravity && $SCRIPT status antigravity | grep -q installed-healthy"

# #1544 item B: one successful live check clears a credit/allowance hold.
cat > "$TMP/bin/credit-down" <<'EOF2'
#!/usr/bin/env bash
printf 'probe\n' >> "$MOCK_CREDIT_PROBES"
echo 'insufficient balance' >&2; exit 1
EOF2
cat > "$TMP/bin/credit-hang" <<'EOF2'
#!/usr/bin/env bash
printf 'probe\n' >> "$MOCK_CREDIT_PROBES"
exit 124
EOF2
chmod +x "$TMP/bin/credit-down" "$TMP/bin/credit-hang"
export MOCK_CREDIT_PROBES="$TMP/credit-probes"
$SCRIPT quarantine antigravity out-of-credit --seconds 7200 >/dev/null 2>&1
check "plain check still refuses an out-of-credit quarantine without contact" "rm -f '$MOCK_CREDIT_PROBES'; ! AI_REVIEW_ANTIGRAVITY_WRAPPER='$TMP/bin/credit-down' $SCRIPT check antigravity '$REPO' >/dev/null 2>&1 && test ! -e '$MOCK_CREDIT_PROBES' && $SCRIPT status antigravity | jq -e '.failure_class==\"out-of-credit\"'"
check "failed live probe calls once and keeps the same credit hold" "before=\$(python3 '$ROOT/tools/reviewer_admission.py' global antigravity --directory '$TMP/state'); rm -f '$MOCK_CREDIT_PROBES'; ! AI_REVIEW_ANTIGRAVITY_WRAPPER='$TMP/bin/credit-down' $SCRIPT check antigravity '$REPO' --live >/dev/null 2>&1 && [ \$(wc -l < '$MOCK_CREDIT_PROBES') -eq 1 ] && [ \"\$(python3 '$ROOT/tools/reviewer_admission.py' global antigravity --directory '$TMP/state')\" = \"\$before\" ]"
check "timed-out live probe never downgrades the credit hold" "rm -f '$MOCK_CREDIT_PROBES'; ! AI_REVIEW_ANTIGRAVITY_WRAPPER='$TMP/bin/credit-hang' $SCRIPT check antigravity '$REPO' --live >/dev/null 2>&1 && [ \$(wc -l < '$MOCK_CREDIT_PROBES') -eq 1 ] && $SCRIPT status antigravity | jq -e '.failure_class==\"out-of-credit\"'"
printf 'synthetic terminal refusal\n' > "$TMP/credit-refusal.json"
$SCRIPT observe-refusal antigravity --profile profile-b --model model-b --run-id run-b --observed "$(date +%s)" --seconds 600 --reason usage-limit --evidence "$TMP/credit-refusal.json" >/dev/null
check "successful live probe clears out-of-credit but keeps scoped backoffs" "AI_REVIEW_ANTIGRAVITY_WRAPPER='$TMP/bin/good' $SCRIPT check antigravity '$REPO' --live 2>&1 | grep -q 'health=ok' && $SCRIPT status antigravity | grep -q installed-healthy && $SCRIPT admission antigravity --profile profile-b --model model-b --json | jq -e '.state==\"backoff\"'"
$SCRIPT clear antigravity >/dev/null
$SCRIPT quarantine antigravity allowance-exhausted --seconds 7200 >/dev/null 2>&1
check "successful live probe clears an allowance-exhausted quarantine" "AI_REVIEW_ANTIGRAVITY_WRAPPER='$TMP/bin/good' $SCRIPT check antigravity '$REPO' --live >/dev/null 2>&1 && $SCRIPT status antigravity | grep -q installed-healthy"
$SCRIPT quarantine antigravity authentication-failed --seconds 7200 >/dev/null 2>&1
check "live check never clears a non-credit quarantine" "! AI_REVIEW_ANTIGRAVITY_WRAPPER='$TMP/bin/good' $SCRIPT check antigravity '$REPO' --live >/dev/null 2>&1 && $SCRIPT status antigravity | jq -e '.failure_class==\"authentication-failed\"'"
$SCRIPT clear antigravity >/dev/null
jq -nc --argjson now "$(date +%s)" '{version:2,provider:"antigravity",global:null,backoffs:{},capacity_hold:{provider:"antigravity",failure_class:"out-of-credit",credential_profile_scope:null,model_scope:null,observed_epoch:($now-7200),reset_at:null,next_check_epoch:($now+3600),record_id:"held-1"}}' > "$TMP/state/antigravity.json"
check "plain check still refuses a persistent capacity hold" "! AI_REVIEW_ANTIGRAVITY_WRAPPER='$TMP/bin/good' $SCRIPT check antigravity '$REPO' >/dev/null 2>&1 && $SCRIPT status antigravity | jq -e '.status==\"capacity-held\"'"
check "successful live probe clears a persistent capacity hold" "AI_REVIEW_ANTIGRAVITY_WRAPPER='$TMP/bin/good' $SCRIPT check antigravity '$REPO' --live >/dev/null 2>&1 && $SCRIPT status antigravity | grep -q installed-healthy"
$SCRIPT clear antigravity >/dev/null
# GLM runs on ZCode and has a live doctor: --live calls it, and an old credit
# hold gets exactly that one live probe instead of blocking the retry.
cat > "$TMP/bin/glm-live" <<'EOF2'
#!/usr/bin/env bash
printf '%s
' "$*" >> "$MOCK_CREDIT_PROBES"
echo health ok
EOF2
chmod +x "$TMP/bin/glm-live"
check "GLM declares a live doctor" "! jq -e '.capabilities.glm.no_live_doctor' '$ROOT/config/review-runner-doors.json' >/dev/null"
$SCRIPT quarantine glm out-of-credit --seconds 7200 >/dev/null 2>&1
check "GLM live check probes its live doctor once and clears an old credit hold" "rm -f '$MOCK_CREDIT_PROBES'; AI_REVIEW_GLM_WRAPPER='$TMP/bin/glm-live' $SCRIPT check glm '$REPO' --live >/dev/null 2>&1 && [ \"\$(cat '$MOCK_CREDIT_PROBES')\" = 'doctor --live' ] && $SCRIPT status glm | grep -q installed-healthy"
$SCRIPT clear glm >/dev/null

mkdir -p "$REPO/.ai/reviews"
MOCK_RECEIPT="$REPO/.ai/reviews/final-review.json"
OUT="$(AI_REVIEW_SOURCE_RECEIPT_FILE="$MOCK_RECEIPT" AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/good" AI_REVIEW_PACKET_BIN="$TMP/bin/packet-observer" AI_REVIEW_SANDBOX_BIN="$TMP/bin/sandbox-observer" $SCRIPT check antigravity "$REPO" 2>&1)"; RC=$?
[ "$RC" -eq 0 ] && printf '%s' "$OUT" | grep -q 'packet=verified health=ok' && grep -qx 'sandbox ensure-copy' "$MOCK_PREFLIGHT_EVIDENCE_LOG" && grep -qx 'packet build' "$MOCK_PREFLIGHT_EVIDENCE_LOG" && grep -qx 'packet verify' "$MOCK_PREFLIGHT_EVIDENCE_LOG" && grep -qx 'receipt=' "$MOCK_PREFLIGHT_EVIDENCE_LOG" && grep -qx 'packet remove' "$MOCK_PREFLIGHT_EVIDENCE_LOG" && grep -qx 'sandbox remove-copy' "$MOCK_PREFLIGHT_EVIDENCE_LOG" && [ ! -e "$MOCK_RECEIPT" ] && ok "healthy preflight verifies isolated evidence without publishing the final review receipt" || bad "healthy preflight verifies isolated evidence without publishing the final review receipt"
OUT="$(MOCK_PREFLIGHT_VERIFY_FAIL=1 AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/good" AI_REVIEW_PACKET_BIN="$TMP/bin/packet-observer" $SCRIPT check antigravity "$REPO" 2>&1)"; RC=$?
[ "$RC" -ne 0 ] && ! printf '%s' "$OUT" | grep -q 'health=ok' && ok "healthy doctor cannot bypass failed packet verification" || bad "healthy doctor cannot bypass failed packet verification"

export AI_REVIEW_ANTIGRAVITY_WRAPPER="$TMP/bin/allowance"
OUT="$($SCRIPT check antigravity "$REPO" 2>&1)"; RC=$?
[ "$RC" -ne 0 ] && printf '%s' "$OUT" | grep -q allowance-exhausted && ok "allowance failure is classified" || bad "allowance failure is classified"

for class in allowance-exhausted broken-snapshot empty-assistant-turns turn-exhaustion service-unavailable substantive-finding; do
  check "guidance exists for $class" "$SCRIPT explain '$class' | grep -q ."
done
check "turn exhaustion never recommends more turns" "! $SCRIPT explain turn-exhaustion | grep -Eqi 'higher ceiling|double the turns|--max-turns [0-9]'"
check "substantive finding stops shopping" "$SCRIPT explain substantive-finding | grep -qi 'Never rotate'"

echo '== registry membership is a separate gate from install health'
REAL_REGISTRY="$ROOT/config/reviewer-registry.json"
check "shipped reviewer registry is valid JSON" "jq -e '.version==1 and (.providers|type==\"object\")' '$REAL_REGISTRY'"
check "the shipped registry is exactly the five reviewers (owner ruling 2026-12-08)" "jq -e '[.providers|to_entries[]|select(.value.registry_state==\"registered\")|.key]|sort==[\"antigravity\",\"codex\",\"deepseek\",\"glm\",\"muse\"]' '$REAL_REGISTRY'"
check "no retired reviewer remains in the shipped registry" "jq -e '.providers|keys|map(select(IN(\"qwen\",\"grok\",\"kimi\",\"stepfun\",\"gemini\",\"hy4\")))|length==0' '$REAL_REGISTRY'"
check "every shipped reviewer reason names the 2026-12-08 ruling" "jq -e '[.providers|to_entries[]|select(.value.registry_state==\"registered\")|.value.reason|test(\"2026-12-08\")]|all' '$REAL_REGISTRY'"
check "Claude is out of the shipped reviewer pool (owner instruction 2026-09-30)" "jq -e '.providers.claude.registry_state==\"absent\" and (.providers.claude.reason|test(\"2026-09-30\"))' '$REAL_REGISTRY'"
# Health alone must still never mean allocatable. Proved against a fixture that
# omits a provider, so the guard survives any future registry membership change.
printf '{"version":1,"providers":{"codex":{"registry_state":"absent","reason":"omitted for this fixture"}}}
' > "$TMP/omitted.json"
check "healthy install alone never reports usable when the registry omits the provider"   "AI_REVIEW_REGISTRY_FILE='$TMP/omitted.json' $SCRIPT status codex | jq -e '.usable==false and .registry_state==\"absent\"'"
check "status no longer calls a merely healthy install available"   "! $SCRIPT status codex | grep -q '\"status\":\"available\"'"
check "status reports one reconciled answer per provider"   "$SCRIPT status codex | jq -e '.status==\"installed-healthy\" and .usable==true and .registry_state==\"registered\" and (.registry_reason|length>0)'"
check "usable exits non-zero for a provider the registry omits"   "! AI_REVIEW_REGISTRY_FILE='$TMP/omitted.json' $SCRIPT usable codex"
check "usable exits zero for a registered healthy provider" "$SCRIPT usable codex"
check "usable names why an omitted provider cannot be used"   "AI_REVIEW_REGISTRY_FILE='$TMP/omitted.json' $SCRIPT usable codex | jq -e '.registry_reason|test(\"omitted for this fixture\")'"
check "an unregistered provider cannot be preflighted for a review"   "! AI_REVIEW_REGISTRY_FILE='$TMP/omitted.json' $SCRIPT check codex '$REPO' 2>&1 | grep -q 'health=ok'"
check "a missing registry never reports a provider as usable"   "AI_REVIEW_REGISTRY_FILE='$TMP/no-such-registry.json' $SCRIPT status codex | jq -e '.usable==false and .registry_state==\"unknown\"'"
check "guidance exists for empty-report" "$SCRIPT explain empty-report | grep -qi 'not as an approval'"
check "guidance exists for not-registered" "$SCRIPT explain not-registered | grep -qi 'registry'"


echo '== scoped refusal admission'
PYTHON="$(command -v python3 || command -v python)"
check "scoped store expiry, migration, concurrency and killed-owner behavior" "'$PYTHON' '$ROOT/tests/test_reviewer_admission.py'"
printf 'synthetic terminal refusal\n' > "$TMP/refusal.json"
OBSERVED="$(date +%s)"
$SCRIPT clear antigravity >/dev/null
check "terminal refusal creates policy backoff without quota claim" "$SCRIPT observe-refusal antigravity --profile profile-a --model model-a --run-id run-a --observed '$OBSERVED' --seconds 120 --reason usage-limit --evidence '$TMP/refusal.json' | jq -e '.state==\"backoff\" and .quota_state==\"unknown\" and .reset_at==null'"
check "matching scope is not allocatable despite healthy install" "AI_REVIEW_ADMISSION_PROFILE=profile-a AI_REVIEW_ADMISSION_MODEL=model-a $SCRIPT status antigravity | jq -e '.usable==false and .status==\"installed-healthy\" and .admission.state==\"backoff\"'"
$SCRIPT clear antigravity >/dev/null
$SCRIPT observe-refusal antigravity --profile profile-a --model model-a --run-id run-a --observed "$OBSERVED" --seconds 120 --reason usage-limit --evidence "$TMP/refusal.json" >/dev/null
check "different profile remains allocatable" "AI_REVIEW_ADMISSION_PROFILE=profile-b AI_REVIEW_ADMISSION_MODEL=model-a $SCRIPT usable antigravity | jq -e '.usable==true'"
check "different model remains allocatable" "AI_REVIEW_ADMISSION_PROFILE=profile-a AI_REVIEW_ADMISSION_MODEL=model-b $SCRIPT usable antigravity | jq -e '.usable==true'"
check "capacity remains unknown during policy backoff" "$SCRIPT capacity glm --json | jq -e '.state==\"unknown\" and .reset_at==null'"
check "global quarantine update preserves scoped refusal" "$SCRIPT quarantine antigravity authentication-failed --seconds 30 && $SCRIPT admission antigravity --profile profile-a --model model-a --json | jq -e '.state==\"backoff\"'"

# A doctor cut off by the check budget is a timeout, even when its partial
# output mentions a credential (#720).
printf '#!/usr/bin/env bash\necho "credential    : managed 1Password reference"\nsleep 5\n' > "$TMP/bin/slow-cred"; chmod +x "$TMP/bin/slow-cred"
SLOW_OUT="$(AI_REVIEW_PREFLIGHT_TIMEOUT=1 AI_REVIEW_DOCTOR_PROBE_TIMEOUT=1 AI_REVIEW_LIVE_PROBE_TIMEOUT=1 AI_REVIEW_DEEPSEEK_WRAPPER="$TMP/bin/slow-cred" $SCRIPT check deepseek "$REPO" 2>&1)"
printf '%s' "$SLOW_OUT" | grep -q 'deepseek failed: provider-timeout' && ok "timed-out doctor is classified as a timeout, not an auth failure" || bad "timed-out doctor is classified as a timeout, not an auth failure"

echo '== P7 timeout diagnosis: bounded probe, timeout-is-not-identity, timeout-never-approves'

# probe_first_call_bounded: a hanging first probe terminates and leaves no child.
printf '#!/usr/bin/env bash\nsleep 30\n' > "$TMP/bin/hang-first"; chmod +x "$TMP/bin/hang-first"
HANG_START=$(date +%s)
HANG_OUT="$(AI_REVIEW_PREFLIGHT_TIMEOUT=1 AI_REVIEW_DOCTOR_PROBE_TIMEOUT=1 AI_REVIEW_LIVE_PROBE_TIMEOUT=1 AI_REVIEW_TIMEOUT_RETRY_DELAY=0 AI_REVIEW_DEEPSEEK_WRAPPER="$TMP/bin/hang-first" $SCRIPT check deepseek "$REPO" 2>&1)"; HANG_RC=$?
HANG_ELAPSED=$(( $(date +%s) - HANG_START ))
check "probe_first_call_bounded" "[ '$HANG_RC' -ne 0 ] && [ '$HANG_ELAPSED' -lt 15 ] && printf '%s' '$HANG_OUT' | grep -q 'provider-timeout'"
"$SCRIPT" clear deepseek >/dev/null 2>&1 || true

# probe_timeout_not_identity_failure: timeout exit status is classified as
# provider-timeout, not authentication-failed or provider-unhealthy.
printf '#!/usr/bin/env bash\nsleep 5\n' > "$TMP/bin/hang-clean"; chmod +x "$TMP/bin/hang-clean"
TOUT="$(AI_REVIEW_PREFLIGHT_TIMEOUT=1 AI_REVIEW_DOCTOR_PROBE_TIMEOUT=1 AI_REVIEW_LIVE_PROBE_TIMEOUT=1 AI_REVIEW_TIMEOUT_RETRY_DELAY=0 AI_REVIEW_DEEPSEEK_WRAPPER="$TMP/bin/hang-clean" $SCRIPT check deepseek "$REPO" 2>&1)"
printf '%s' "$TOUT" | grep -q 'deepseek failed: provider-timeout' && ! printf '%s' "$TOUT" | grep -qE 'authentication-failed|provider-unhealthy|identity' && ok "probe_timeout_not_identity_failure" || bad "probe_timeout_not_identity_failure"
"$SCRIPT" clear deepseek >/dev/null 2>&1 || true

# probe_timeout_never_approves: a transient timeout never yields health=ok.
printf '#!/usr/bin/env bash\nsleep 5\n' > "$TMP/bin/hang-approve"; chmod +x "$TMP/bin/hang-approve"
AOUT="$(AI_REVIEW_PREFLIGHT_TIMEOUT=1 AI_REVIEW_DOCTOR_PROBE_TIMEOUT=1 AI_REVIEW_LIVE_PROBE_TIMEOUT=1 AI_REVIEW_TIMEOUT_RETRY_DELAY=0 AI_REVIEW_DEEPSEEK_WRAPPER="$TMP/bin/hang-approve" $SCRIPT check deepseek "$REPO" 2>&1)"; ARC=$?
[ "$ARC" -ne 0 ] && ! printf '%s' "$AOUT" | grep -q 'health=ok' && ok "probe_timeout_never_approves" || bad "probe_timeout_never_approves"
"$SCRIPT" clear deepseek >/dev/null 2>&1 || true

# Empty probe output is probe-no-output, not provider-unhealthy.
printf '#!/usr/bin/env bash\nexit 1\n' > "$TMP/bin/empty-out"; chmod +x "$TMP/bin/empty-out"
EOUT="$(AI_REVIEW_DEEPSEEK_WRAPPER="$TMP/bin/empty-out" $SCRIPT check deepseek "$REPO" 2>&1)"
printf '%s' "$EOUT" | grep -q 'probe-no-output' && ! printf '%s' "$EOUT" | grep -q 'provider-unhealthy' && ok "empty probe output is probe-no-output" || bad "empty probe output is probe-no-output"
"$SCRIPT" clear deepseek >/dev/null 2>&1 || true

# Transient timeout uses a short cooldown; auth failure uses the full cooldown.
printf '#!/usr/bin/env bash\nsleep 5\n' > "$TMP/bin/hang-cool"; chmod +x "$TMP/bin/hang-cool"
AI_REVIEW_PREFLIGHT_TIMEOUT=1 AI_REVIEW_DOCTOR_PROBE_TIMEOUT=1 AI_REVIEW_LIVE_PROBE_TIMEOUT=1 AI_REVIEW_TIMEOUT_RETRY_DELAY=0 AI_REVIEW_TIMEOUT_COOLDOWN_SECONDS=7 AI_REVIEW_DEEPSEEK_WRAPPER="$TMP/bin/hang-cool" $SCRIPT check deepseek "$REPO" >/dev/null 2>&1 || true
COOL_STATUS="$($SCRIPT status deepseek)"
printf '%s' "$COOL_STATUS" | jq -e '.failure_class=="provider-timeout"' >/dev/null && ok "timeout quarantine records provider-timeout" || bad "timeout quarantine records provider-timeout"
"$SCRIPT" clear deepseek >/dev/null 2>&1 || true

# Drift is reported as drift, not as a timeout.
check "drift is reported as drift" "$SCRIPT explain provider-timeout | grep -q 'transient liveness' && $SCRIPT explain authentication-failed | grep -q 'Quarantine'"

# #1346: the public pause interface preserves a stronger credit hold atomically.
"$SCRIPT" quarantine antigravity out-of-credit --seconds 7200 >/dev/null 2>&1
PAUSE_JSON="$($SCRIPT pause antigravity wrapper-crash --seconds 3600)"
printf '%s' "$PAUSE_JSON" | jq -e --argjson minimum "$(( $(date +%s) + 7000 ))" '.failure_class=="out-of-credit" and .expires_epoch >= $minimum' >/dev/null && ok "failure pause preserves stronger credit hold" || bad "failure pause preserves stronger credit hold"
"$SCRIPT" pause antigravity wrapper-crash --seconds 30 >/dev/null 2>&1 && bad "failure pause refuses wrong duration" || ok "failure pause refuses wrong duration"
"$SCRIPT" pause antigravity '' --seconds 3600 >/dev/null 2>&1 && bad "failure pause refuses unnamed cause" || ok "failure pause refuses unnamed cause"
"$SCRIPT" clear antigravity >/dev/null 2>&1
OBSERVED_PAUSE="$(( $(date +%s) - 120 ))"
PAUSE_INITIAL="$($SCRIPT pause antigravity provider-timeout --observed "$OBSERVED_PAUSE" --seconds 3600)"
PAUSE_READBACK="$($SCRIPT pause-status antigravity)"
[ "$PAUSE_INITIAL" = "$PAUSE_READBACK" ] && ok "pause-status reads exact persisted hold" || bad "pause-status reads exact persisted hold"
PAUSE_RETRY="$($SCRIPT pause antigravity provider-timeout --seconds 3600 --observed "$OBSERVED_PAUSE")"
[ "$PAUSE_INITIAL" = "$PAUSE_RETRY" ] && ok "observed failure retry never extends original hour" || bad "observed failure retry never extends original hour"
PAUSE_EXPIRED="$($SCRIPT pause antigravity provider-timeout --observed 0 --seconds 3600)"
printf '%s' "$PAUSE_EXPIRED" | jq -e '.status=="expired"' >/dev/null && [ "$PAUSE_READBACK" = "$($SCRIPT pause-status antigravity)" ] && ok "expired historical pause leaves current hold untouched" || bad "expired historical pause leaves current hold untouched"
"$SCRIPT" pause antigravity provider-timeout --observed "$(( $(date +%s) + 3600 ))" >/dev/null 2>&1 && bad "pause refuses future observation" || ok "pause refuses future observation"
"$SCRIPT" pause antigravity provider-timeout --observed malformed >/dev/null 2>&1 && bad "pause refuses malformed observation" || ok "pause refuses malformed observation"
"$SCRIPT" clear antigravity >/dev/null 2>&1

# --- passed-head (#1429): no extra reviewer on a head that already passed ---
PH_HEAD="$(git -C "$REPO" rev-parse HEAD)"
PH_KEY="$(printf 'phkey' | sha256sum | cut -d' ' -f1)"; PH_DIGEST="$(printf 'phdigest' | sha256sum | cut -d' ' -f1)"
PH_STORE="$TMP/ph-lifecycle"; mkdir -p "$REPO/.ai/reviews" "$PH_STORE/runs/$PH_KEY/antigravity/zcode"
cat > "$TMP/ph-lifecycle-bin" <<EOF
#!/usr/bin/env bash
[ "\$1" = identity ] && jq -nc --arg h "$PH_HEAD" --arg d "$PH_DIGEST" --arg k "$PH_KEY" '{head:\$h,source_digest:\$d,repository_key:\$k}'
EOF
chmod +x "$TMP/ph-lifecycle-bin"
PH_REPORT="$REPO/.ai/reviews/antigravity-final-check-ph1.md"
printf '# antigravity final-check\n\n| reviewed commit | `%s` |\n| source digest | `%s` |\n\n## Verdict\nAPPROVE\n' "$PH_HEAD" "$PH_DIGEST" > "$PH_REPORT"
jq -n --arg h "$PH_HEAD" --arg d "$PH_DIGEST" --arg k "$PH_KEY" --arg r "$PH_REPORT" --arg s "$(sha256sum "$PH_REPORT" | cut -d' ' -f1)" \
  '{schema_version:1,status:"completed",provider:"antigravity",run_id:"ph1",review_mode:"final-check",base:null,repository_key:$k,head:$h,source_digest:$d,verdict:"APPROVE",failure_class:null,report_path:$r,report_sha256:$s,stale:false,finished_at:"2026-10-07T00:00:00Z"}' \
  > "$PH_STORE/runs/$PH_KEY/antigravity/zcode/ph1.json"
# Native Windows jq/Python may record and print C:/ paths (CRLF-terminated) for
# a Git Bash /tmp path; the shared helper compares them as one place (#1835).
source "$ROOT/tools/lib/path-identity.sh"
same_path(){ ai_same_path "$@"; }
ph(){ AI_POOL_TEST_HOOKS=1 AI_REVIEW_LIFECYCLE_BIN="$TMP/ph-lifecycle-bin" AI_REVIEW_LIFECYCLE_DIR="$PH_STORE" "$SCRIPT" passed-head "$REPO" "$@"; }
PH_OUT="$(ph final-check 2>/dev/null)"; PH_RC=$?
[ "$PH_RC" -eq 0 ] && same_path "$(jq -r .report <<<"$PH_OUT")" "$PH_REPORT" && [ "$(jq -r .provider <<<"$PH_OUT")" = antigravity ] \
  && ok "no_extra_reviewer_on_passed_head" || bad "no_extra_reviewer_on_passed_head"
cp "$PH_STORE/runs/$PH_KEY/antigravity/zcode/ph1.json" "$TMP/ph-unscoped.json"
jq '.evidence_scope="selected-code"|.code_only={paths:["README.md"]}' "$TMP/ph-unscoped.json" > "$PH_STORE/runs/$PH_KEY/antigravity/zcode/ph1.json"
PH_OUT="$(ph final-check 2>/dev/null)"; PH_RC=$?
[ "$PH_RC" -eq 1 ] && [ "$PH_OUT" = null ] && ok "selected_code_pass_never_reuses_as_whole_repository_approval" || bad "selected_code_pass_never_reuses_as_whole_repository_approval"
cp "$TMP/ph-unscoped.json" "$PH_STORE/runs/$PH_KEY/antigravity/zcode/ph1.json"
PH_OUT="$(ph diff-review 2>/dev/null)"; PH_RC=$?
[ "$PH_RC" -eq 1 ] && [ "$PH_OUT" = null ] && ok "passed_head_other_mode_has_no_pass" || bad "passed_head_other_mode_has_no_pass"
ph final-check --base HEAD >/dev/null 2>&1; PH_RC=$?
[ "$PH_RC" -eq 1 ] && ok "passed_head_other_base_has_no_pass" || bad "passed_head_other_base_has_no_pass"
PH_OUT="$(AI_REVIEW_LIFECYCLE_BIN="$TMP/ph-lifecycle-bin" AI_REVIEW_LIFECYCLE_DIR="$PH_STORE" "$SCRIPT" passed-head "$REPO" final-check 2>/dev/null)"; PH_RC=$?
[ "$PH_RC" -ne 0 ] && ok "passed_head_lifecycle_substitution_needs_test_hooks" || bad "passed_head_lifecycle_substitution_needs_test_hooks"
printf '{bad' > "$PH_STORE/runs/$PH_KEY/antigravity/zcode/broken.json"
ph final-check >/dev/null 2>&1; PH_RC=$?
[ "$PH_RC" -eq 3 ] && ok "passed_head_lookup_error_is_not_a_pass" || bad "passed_head_lookup_error_is_not_a_pass"
rm -f "$PH_STORE/runs/$PH_KEY/antigravity/zcode/broken.json"
# Windows (Git Bash) and every platform: a due paid-balance re-check must go
# through bin/ai-review-credit-watch, the only entrypoint that hands the credit
# reader a qualified Git Bash. A direct tools/reviewer_credit_watch.py refresh
# leaves tool_command without AI_REVIEW_CREDIT_WATCH_BASH and the hold never lifts.
WIN_STATE="$TMP/win-state"; mkdir -p "$WIN_STATE"
jq -nc --argjson now "$(date +%s)" '{version:2,provider:"deepseek",global:null,backoffs:{},capacity_hold:{provider:"deepseek",failure_class:"out-of-credit",credential_profile_scope:null,model_scope:null,observed_epoch:($now-7200),reset_at:null,next_check_epoch:($now-60),record_id:"legacy"}}' > "$WIN_STATE/deepseek.json"
CREDIT_STUB="$TMP/win-credit-watch"
cat > "$CREDIT_STUB" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" > "$TMP/win-credit-args"
exit 0
EOF
chmod +x "$CREDIT_STUB"
rm -f "$TMP/win-credit-args"
AI_REVIEW_CREDIT_WATCH_BIN="$CREDIT_STUB" AI_REVIEW_QUARANTINE_DIR="$WIN_STATE" "$SCRIPT" check deepseek "$REPO" >/dev/null 2>&1
[ "$(cat "$TMP/win-credit-args" 2>/dev/null)" = "refresh deepseek" ] \
  && ok "windows_due_credit_recheck_routes_through_credit_watch" || bad "windows_due_credit_recheck_routes_through_credit_watch"

# The credit-watch entrypoint must export the qualified Git Bash so tool_command
# can run provider wrappers on Windows-shaped hosts.
WINSTUB="$TMP/winstub"; mkdir -p "$WINSTUB"
cat > "$WINSTUB/cygpath" <<'EOF'
#!/usr/bin/env bash
printf 'C:\\Program Files\\Git\\usr\\bin\\bash.exe\n'
EOF
cat > "$WINSTUB/python3" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\${AI_REVIEW_CREDIT_WATCH_BASH:-missing}" > "$TMP/win-credit-bash"
exit 0
EOF
chmod +x "$WINSTUB/cygpath" "$WINSTUB/python3"
rm -f "$TMP/win-credit-bash"
OSTYPE=msys PATH="$WINSTUB:$PATH" "$ROOT/bin/ai-review-credit-watch" refresh deepseek >/dev/null 2>&1
[ "$(cat "$TMP/win-credit-bash" 2>/dev/null)" = 'C:\Program Files\Git\usr\bin\bash.exe' ] \
  && ok "windows_credit_watch_exports_qualified_bash" || bad "windows_credit_watch_exports_qualified_bash"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
