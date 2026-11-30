#!/usr/bin/env bash
# Under sudo, setup-secrets.sh must hand itself to the invoking user (their
# saved service-account token), not prompt for a new one as root.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOL="$ROOT/bin/setup-secrets.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok(){ PASS=$((PASS+1)); printf 'ok %s\n' "$1"; }
bad(){ FAIL=$((FAIL+1)); printf 'not ok %s\n' "$1" >&2; }
STUB="$TMP/stub"; mkdir -p "$STUB"
printf '#!/bin/sh\necho 0\n' > "$STUB/id"
printf '#!/bin/sh\necho "SUDO $*" > "%s/sudo.log"\n' "$TMP" > "$STUB/sudo"
chmod +x "$STUB/id" "$STUB/sudo"
env -u AI_DEVOPS_CONFIG PATH="$STUB:$PATH" SUDO_USER=albert "$TOOL" </dev/null >/dev/null 2>&1
grep -q '^SUDO -u albert -H --preserve-env=OP_SERVICE_ACCOUNT_TOKEN env AI_SETUP_SECRETS_AS_USER_DONE=1 .*setup-secrets.sh$' "$TMP/sudo.log" 2>/dev/null &&
  ok 'sudo run re-executes as the invoking user' || bad 'sudo run re-executes as the invoking user'
rm -f "$TMP/sudo.log"
env PATH="$STUB:$PATH" SUDO_USER=root HOME="$TMP/h" AI_DEVOPS_CONFIG="$TMP/cfg" timeout 5 "$TOOL" </dev/null >/dev/null 2>&1
[ ! -e "$TMP/sudo.log" ] && ok 'root user or explicit config does not re-execute' || bad 'root user or explicit config does not re-execute'
printf '%s\n' "Passed: $PASS" "Failed: $FAIL"
[ "$FAIL" -eq 0 ]
