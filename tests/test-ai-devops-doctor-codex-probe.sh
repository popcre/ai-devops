#!/usr/bin/env bash
# Proves the doctor's codex sandbox probe: closes stdin, and tells apart
# "not logged in", "sandbox broken", "hung", and "worked".
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
cd "$tmp"

# 1. The real probe must close stdin, or it hangs waiting for a prompt.
grep -q '</dev/null 2>&1)' "$repo/bin/ai-devops"

AI_DEVOPS_LIB_ONLY=1 . "$repo/bin/ai-devops"

check() { [ "$(codex_probe_verdict "$1" "$2" "$3")" = "$4" ] || { echo "FAIL: expected $4 for [$2]"; exit 1; }; }

check 0 'anything at all' 1 ok
check 1 'ERROR: Your access token could not be refreshed because your refresh token was revoked.' 0 auth
check 1 'failed to connect to websocket: HTTP error: 401 Unauthorized' 0 auth
check 1 'orchestrator_helper_launch_failed: helper=codex-windows-sandbox-setup.exe, error=program not found' 0 sandbox
check 124 'Reading additional input from stdin...' 0 timeout
check 1 'some unexpected explosion' 0 unknown

# 2. A revoked login must be a WARNING, not a REQUIRED failure: doctor's own
#    policy is that "not logged in" never fails the run.
fake="$tmp/bin"; mkdir -p "$fake"
cat >"$fake/codex" <<'FAKE'
#!/usr/bin/env bash
cat >/dev/null   # if stdin were open this would block forever
echo 'ERROR: Your access token could not be refreshed because your refresh token was revoked.' >&2
exit 1
FAKE
chmod +x "$fake/codex"
PATH="$fake:$PATH"; FAILED=0
set +e; check_codex_sandbox >"$tmp/out" 2>&1; set -e
grep -q 'NOT authenticated' "$tmp/out"
grep -q 'codex login' "$tmp/out"
[ "$FAILED" = "0" ]

# 2b. The warning must name the account that IS logged in, when one exists.
#     (hetz 2026-08-20: doctor ran as root; Codex was logged in as 'ai'.)
grep -q 'codex_auth_other_user' "$repo/bin/ai-devops"
grep -qF '/home/*/.codex/auth.json' "$repo/bin/ai-devops"
codex_auth_other_user() { echo ai; }
set +e; check_codex_sandbox >"$tmp/out2" 2>&1; set -e
grep -q 'codex IS logged in as: ai' "$tmp/out2"
grep -q "su - ai -c 'ai-devops doctor'" "$tmp/out2"
[ "$FAILED" = "0" ]

# 3. A genuinely broken sandbox must still FAIL.
cat >"$fake/codex" <<'FAKE'
#!/usr/bin/env bash
echo 'orchestrator_helper_launch_failed: helper=codex-windows-sandbox-setup.exe, error=program not found' >&2
exit 1
FAKE
chmod +x "$fake/codex"
FAILED=0
set +e; check_codex_sandbox >"$tmp/out" 2>&1; set -e
grep -q 'CANNOT write' "$tmp/out"
[ "$FAILED" = "1" ]

# 4. A working codex passes.
cat >"$fake/codex" <<'FAKE'
#!/usr/bin/env bash
test -z "${GIT_DIR+x}" || exit 1
test -z "${GIT_PROBE_LEAK+x}" || exit 1
test "$GIT_CONFIG_NOSYSTEM" = 1 || exit 1
test "$GIT_CONFIG_GLOBAL" = "$PWD/.git/probe-global-config" || exit 1
git rev-parse --verify HEAD >/dev/null || exit 1
test -d .git || exit 1
printf 'OK' > probe.txt
FAKE
chmod +x "$fake/codex"
FAILED=0
set +e; GIT_DIR="$tmp/caller-git-dir" GIT_PROBE_LEAK=1 GIT_CONFIG_GLOBAL="$tmp/caller-global" GIT_CONFIG_NOSYSTEM=0 check_codex_sandbox >"$tmp/out" 2>&1; set -e
grep -q 'can write' "$tmp/out"
[ "$FAILED" = "0" ]
# The 180 s timeout wrapper itself must run inside the isolated environment.
grep -q 'codex_scratch_command timeout 180 codex exec' "$repo/bin/ai-devops"

# A fixture failure leaves Codex untested, without clearing another failure.
REAL_PROBE_GIT="$(command -v git)"
export REAL_PROBE_GIT
cat >"$fake/git" <<'FAKE'
#!/usr/bin/env bash
if [ "$1" = init ]; then exit 1; fi
exec "$REAL_PROBE_GIT" "$@"
FAKE
chmod +x "$fake/git"
for prior_failure in 0 1; do
  FAILED="$prior_failure"
  check_codex_sandbox >"$tmp/out" 2>&1
  grep -q 'sandbox not tested: could not initialize the scratch Git repository' "$tmp/out"
  [ "$FAILED" = "$prior_failure" ]
done
rm "$fake/git"

cat > "$fake/gh" <<'FAKE'
#!/usr/bin/env bash
printf '%s|%s\n' "${AI_GH_CALLER:-unset}" "$*" >> "$FAKE_GH_LOG"
[ "$*" = 'auth status' ]
FAKE
chmod +x "$fake/gh"
FAKE_GH_LOG="$tmp/gh-calls" AI_GH_REAL_GH="$fake/gh" \
  AI_GH_STATE_DIR="$tmp/gh-state" AI_GH_QUOTA_PROBE_SECONDS=off \
  AI_GH_MIN_SPACING_SECONDS=0 PATH="$fake:$PATH" \
  timeout 30 "$repo/bin/ai-devops" doctor > "$tmp/doctor-out" 2>&1 || true
grep -qx 'ai-devops-doctor|auth status' "$tmp/gh-calls"
grep -q 'gh authenticated' "$tmp/doctor-out"

echo 'PASS: codex sandbox probe closes stdin and classifies auth/sandbox/timeout/ok'
