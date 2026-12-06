#!/usr/bin/env bash
# Offline tests for bin/ai-agy and bin/ai-install-completion-check-hook --client antigravity.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AI_AGY="$REPO_ROOT/bin/ai-agy"
HOOK_INSTALLER="$REPO_ROOT/bin/ai-install-completion-check-hook"

PASS=0
FAIL=0
TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

ok()   { PASS=$((PASS + 1)); printf 'PASS: %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL: %s\n' "$1" >&2; }

assert_contains() {
  local haystack="$1" needle="$2" label="$3"
  if printf '%s' "$haystack" | grep -Fq -- "$needle"; then
    ok "$label"
  else
    fail "$label (expected '$needle' in '$haystack')"
  fi
}

# 1. Version works even without CLI
out="$(AI_AGY_CLI="$TMP_ROOT/no-such-agy" "$AI_AGY" version 2>&1)"
assert_contains "$out" "ai-agy 1.0.0" "version prints wrapper version"

# 2. Refuses --dangerously-skip-permissions / --yolo / --never-ask (no unbound-var noise)
for flag in --yolo --dangerously-skip-permissions --never-ask; do
  set +e
  out="$(AI_AGY_CLI="$TMP_ROOT/no-such-agy" "$AI_AGY" ask "$flag" "hi" 2>&1)"
  rc=$?
  set -e
  if [ "$rc" -ne 0 ]; then
    assert_contains "$out" "is refused" "ask refuses $flag"
    if printf '%s' "$out" | grep -qi "unbound variable"; then
      fail "ask $flag emitted unbound variable error: $out"
    else
      ok "ask $flag emits no unbound variable error"
    fi
  else
    fail "ask should exit non-zero for $flag"
  fi
done

# 3. Missing CLI and bad --mode fail closed without unbound-variable errors
set +e
out="$(AI_AGY_CLI="$TMP_ROOT/no-such-agy" "$AI_AGY" ask "hello" 2>&1)"
rc=$?
set -e
if [ "$rc" -ne 0 ]; then
  assert_contains "$out" "local_dependency_unavailable" "missing CLI fails closed"
  if printf '%s' "$out" | grep -qi "unbound variable"; then
    fail "missing CLI emitted unbound variable error: $out"
  else
    ok "missing CLI emits no unbound variable error"
  fi
else
  fail "missing CLI should exit non-zero"
fi

set +e
out="$(AI_AGY_CLI="$TMP_ROOT/no-such-agy" "$AI_AGY" ask --mode bogus "hello" 2>&1)"
rc=$?
set -e
if [ "$rc" -ne 0 ] && ! printf '%s' "$out" | grep -qi "unbound variable"; then
  assert_contains "$out" "unknown --mode" "bad --mode fails cleanly without unbound variable error"
else
  fail "bad --mode failed unexpectedly: rc=$rc out=$out"
fi

# 3b. mktemp failure inside cmd_ask triggers EXIT trap cleanly without unbound variable error
FAIL_MKTEMP_BIN="$TMP_ROOT/fail-mktemp-bin"
mkdir -p "$FAIL_MKTEMP_BIN"
printf '#!/usr/bin/env bash\nexit 1\n' > "$FAIL_MKTEMP_BIN/mktemp"
chmod +x "$FAIL_MKTEMP_BIN/mktemp"
STUB_CLI_EARLY="$TMP_ROOT/fake-agy-early"
printf '#!/usr/bin/env bash\necho ok\n' > "$STUB_CLI_EARLY"
chmod +x "$STUB_CLI_EARLY"
set +e
out="$(PATH="$FAIL_MKTEMP_BIN:$PATH" AI_AGY_CLI="$STUB_CLI_EARLY" "$AI_AGY" ask "hello" 2>&1)"
rc=$?
set -e
if [ "$rc" -ne 0 ] && ! printf '%s' "$out" | grep -qi "unbound variable"; then
  ok "mktemp failure does not trigger unbound variable error in EXIT trap"
else
  fail "mktemp failure triggered unbound variable or succeeded: rc=$rc out=$out"
fi

# 4. Stub CLI: default --mode plan, --print, --output-format text
STUB_CLI="$TMP_ROOT/fake-agy"
cat > "$STUB_CLI" <<'EOF'
#!/usr/bin/env bash
printf 'ARGS:%s\n' "$*"
EOF
chmod +x "$STUB_CLI"

out="$(AI_AGY_CLI="$STUB_CLI" "$AI_AGY" ask "hello world")"
assert_contains "$out" "--mode plan" "ask defaults to --mode plan"
assert_contains "$out" "--output-format text" "ask defaults to --output-format text"
assert_contains "$out" "--print hello world" "ask passes --print with prompt last"

# 5. Stub CLI: --json-output wraps plain text into JSON object
out="$(AI_AGY_CLI="$STUB_CLI" "$AI_AGY" ask --json-output "hello json")"
if printf '%s' "$out" | jq -e '.response | contains("--output-format json")' >/dev/null 2>&1; then
  ok "ask --json-output passes --output-format json and returns valid JSON"
else
  fail "ask --json-output did not return expected JSON: $out"
fi

# 6. Empty stdout fails closed (completion honesty)
EMPTY_CLI="$TMP_ROOT/empty-agy"
printf '#!/usr/bin/env bash\nexit 0\n' > "$EMPTY_CLI"
chmod +x "$EMPTY_CLI"
set +e
out="$(AI_AGY_CLI="$EMPTY_CLI" "$AI_AGY" ask "hello" 2>&1)"
rc=$?
set -e
if [ "$rc" -ne 0 ]; then
  assert_contains "$out" "empty answer" "empty stdout fails closed"
else
  fail "empty stdout should fail closed"
fi

# 7. Doctor green with valid fixture home
AGY_HOME="$TMP_ROOT/agy-home"
mkdir -p "$AGY_HOME/skills/demo"
touch "$AGY_HOME/skills/demo/.ai-devops-managed"
printf '# globals\n' > "$AGY_HOME/AGENTS.md"
printf '{"mcpServers":{"1password":{"command":"mcp-launch.cmd","args":["1p"]}}}\n' > "$AGY_HOME/mcp_config.json"

out="$(AI_AGY_HOME="$AGY_HOME" AI_AGY_CLI="$STUB_CLI" "$AI_AGY" doctor 2>&1)"
assert_contains "$out" "all checks green" "doctor passes with valid fixture home"

# 7b. doctor --live invokes cmd_ask and cleans up without unbound-variable errors
out="$(AI_AGY_HOME="$AGY_HOME" AI_AGY_CLI="$STUB_CLI" "$AI_AGY" doctor --live 2>&1)"
assert_contains "$out" "live probe    : ok" "doctor --live passes and cleans up cmd_ask trap cleanly"

# 8. Hook installer --client antigravity installs, verifies Stop schema/timeout, preserves foreign hooks, and passes --check
printf '{"user-hook":{"Stop":[{"type":"command","command":"echo hi"}]}}\n' > "$AGY_HOME/hooks.json"
HOME="$TMP_ROOT/fake-home" "$HOOK_INSTALLER" --client antigravity --antigravity-home "$AGY_HOME" --repo-root "$REPO_ROOT" >/dev/null
if jq -e '
  .["user-hook"] and
  (.["ai-devops-completion-check"] | type == "object") and
  .["ai-devops-completion-check"].enabled == true and
  (.["ai-devops-completion-check"].Stop | type == "array" and length == 1) and
  .["ai-devops-completion-check"].Stop[0].type == "command" and
  (.["ai-devops-completion-check"].Stop[0].command | contains("completion-check-hook")) and
  .["ai-devops-completion-check"].Stop[0].timeout == 10
' "$AGY_HOME/hooks.json" >/dev/null 2>&1; then
  ok "hook installer adds ai-devops-completion-check with verified Antigravity Stop schema and timeout in seconds"
else
  fail "hook installer did not produce expected hooks.json schema"
fi
if [ -f "$AGY_HOME/hooks.json.aidevops.bak" ] && [ -z "$(find "$AGY_HOME" -maxdepth 1 -name 'hooks.json.bak.*' 2>/dev/null)" ]; then
  ok "hook installer creates stable hooks.json.aidevops.bak without timestamped backup pileup"
else
  fail "hook installer did not use stable hooks.json.aidevops.bak backup"
fi
if HOME="$TMP_ROOT/fake-home" "$HOOK_INSTALLER" --check --client antigravity --antigravity-home "$AGY_HOME" --repo-root "$REPO_ROOT" >/dev/null 2>&1; then
  ok "hook installer --check passes after install"
else
  fail "hook installer --check failed after install"
fi

# 9. Hook installer --client antigravity fails closed on jq write error and leaves no temp file or OK output
BAD_HOOK_HOME="$TMP_ROOT/agy-bad-hooks"
mkdir -p "$BAD_HOOK_HOME"
printf '{ not valid json\n' > "$BAD_HOOK_HOME/hooks.json"
set +e
out="$(HOME="$TMP_ROOT/fake-home-bad" "$HOOK_INSTALLER" --client antigravity --antigravity-home "$BAD_HOOK_HOME" --repo-root "$REPO_ROOT" 2>&1)"
rc=$?
set -e
if [ "$rc" -ne 0 ] && grep -Fq '{ not valid json' "$BAD_HOOK_HOME/hooks.json"; then
  ok "hook installer refuses unparseable hooks.json without touching it"
else
  fail "hook installer did not refuse invalid hooks.json: rc=$rc out=$out"
fi

JQ_FAIL_HOME="$TMP_ROOT/agy-jq-fail"
JQ_SHIM_DIR="$TMP_ROOT/jq-fail-bin"
mkdir -p "$JQ_FAIL_HOME" "$JQ_SHIM_DIR"
printf '{"existing":true}\n' > "$JQ_FAIL_HOME/hooks.json"
REAL_JQ="$(command -v jq)"
cat > "$JQ_SHIM_DIR/jq" <<EOF
#!/usr/bin/env bash
for arg in "\$@"; do
  if [ "\$arg" = "--arg" ]; then
    exit 2
  fi
done
exec "$REAL_JQ" "\$@"
EOF
chmod +x "$JQ_SHIM_DIR/jq"
set +e
out="$(PATH="$JQ_SHIM_DIR:$PATH" HOME="$TMP_ROOT/fake-home-jq" "$HOOK_INSTALLER" --client antigravity --antigravity-home "$JQ_FAIL_HOME" --repo-root "$REPO_ROOT" 2>&1)"
rc=$?
set -e
leftover_tmp="$(find "$JQ_FAIL_HOME" -maxdepth 1 -name 'hooks.json.tmp.*' 2>/dev/null)"
if [ "$rc" -ne 0 ] && ! printf '%s' "$out" | grep -q '^OK ' && [ -z "$leftover_tmp" ] && grep -Fq '{"existing":true}' "$JQ_FAIL_HOME/hooks.json"; then
  ok "hook installer fails closed on jq mutation error without leaking temp file or printing OK"
else
  fail "hook installer did not fail closed on jq error: rc=$rc leftover='$leftover_tmp' out='$out'"
fi

# Headless runs must not let agy replace itself mid-run (usage dump, no answer).
UPD_CLI="$TMP_ROOT/fake-agy-update"
printf '#!/usr/bin/env bash\necho "UPD:${AGY_CLI_DISABLE_AUTO_UPDATE:-unset}"\n' > "$UPD_CLI"
chmod +x "$UPD_CLI"
out="$(AI_AGY_CLI="$UPD_CLI" "$AI_AGY" ask "hello" 2>&1 || true)"
if printf '%s' "$out" | grep -q 'UPD:true'; then
  ok "ask disables agy self-update for the headless run"
else
  fail "ask did not disable agy self-update: $out"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
