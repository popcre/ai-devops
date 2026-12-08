#!/usr/bin/env bash
# install.sh under sudo must run per-user stages as SUDO_USER, refuse a failed
# home lookup, keep caller config overrides, and report a failed switch (#2937).
# Uses stubs only: never runs real sudo.
set -euo pipefail
[ "$(uname -s)" = Linux ] || { echo "install-user-switch: skipped (Linux installer)"; exit 0; }
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/install-user-switch.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
check() { if eval "$2"; then pass=$((pass+1)); printf '  ok   %s\n' "$1"; else fail=$((fail+1)); printf '  FAIL %s\n' "$1"; fi; }

eval "$(sed -n '/^run_stage() {/,/^}/p' "$ROOT/install.sh")"
eval "$(sed -n '/^init_user_switch() {/,/^}/p' "$ROOT/install.sh")"
eval "$(sed -n '/^run_user_stage() {/,/^}/p' "$ROOT/install.sh")"
info() { :; }; ok() { :; }; warn() { :; }

mkdir -p "$TMP/home/alice"
FAKE_UID=0; GETENT_HOME="$TMP/home/alice"; SUDO_RC=0
id() { if [ "$1" = -u ] && [ $# -eq 1 ]; then echo "$FAKE_UID"; elif [ "$1" = -u ]; then echo 1234; fi; }
getent() { [ -n "$GETENT_HOME" ] || return 2; echo "alice:x:1234:1234::$GETENT_HOME:/bin/bash"; }
sudo() { printf '%s\n' "$@" > "$TMP/sudo-args"; return "$SUDO_RC"; }
reset() { required_failures=(); optional_failures=(); stage_results=(); rm -f "$TMP/sudo-args"; }

# Not root: no switch, commands run directly.
reset; FAKE_UID=1000; SUDO_USER=alice; HOME=/home/self
init_user_switch
check 'non-root leaves AS_USER empty' '[ "${#AS_USER[@]}" = 0 ] && [ "$INVOKING_HOME" = /home/self ]'
run_user_stage required "direct" true
check 'non-root stage runs without sudo' '[ ! -e "$TMP/sudo-args" ] && [ "${stage_results[0]}" = "PASS\trequired\tdirect" ]'

# Root via sudo by alice: switch with the exact boundary arguments.
reset; FAKE_UID=0; SUDO_USER=alice; HOME=/root; unset AI_DEVOPS_CONFIG AI_PRIVATE_CONFIG_HOME
init_user_switch
check 'sudo run uses the invoking home' '[ "$INVOKING_HOME" = "$TMP/home/alice" ]'
run_user_stage required "as user" mytool --flag
args="$(tr '\n' ' ' < "$TMP/sudo-args")"
check 'switch passes -u user, -H, token and -- terminator' '[[ "$args" == "-u alice -H --preserve-env=OP_SERVICE_ACCOUNT_TOKEN -- env "* ]]'
check 'switch passes the user session bus' '[[ "$args" == *"XDG_RUNTIME_DIR=/run/user/1234 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1234/bus mytool --flag "* ]]'

# A failed switch is a failed stage, recorded per classification.
reset; SUDO_RC=1
run_user_stage required "req" mytool
run_user_stage optional "opt" mytool
check 'failed switch fails a required stage' '[ "${required_failures[0]}" = req ]'
check 'failed switch fails an optional stage' '[ "${optional_failures[0]}" = opt ]'
SUDO_RC=0

# SUDO_USER=root: no switch.
reset; SUDO_USER=root; HOME=/root
init_user_switch
check 'SUDO_USER=root does not switch' '[ "${#AS_USER[@]}" = 0 ] && [ "$INVOKING_HOME" = /root ]'

# Failed home lookup refuses instead of using an empty home.
reset; SUDO_USER=alice; GETENT_HOME=""
check 'failed home lookup is refused' '! init_user_switch 2>/dev/null'
GETENT_HOME="$TMP/home/missing"
check 'missing home folder is refused' '! init_user_switch 2>/dev/null'
GETENT_HOME="$TMP/home/alice"

# Caller config overrides keep the installer in the caller context.
reset; HOME=/root; AI_DEVOPS_CONFIG="$TMP/cfg"
init_user_switch
check 'AI_DEVOPS_CONFIG override keeps root context' '[ "${#AS_USER[@]}" = 0 ] && [ "$INVOKING_HOME" = /root ]'
unset AI_DEVOPS_CONFIG; AI_PRIVATE_CONFIG_HOME="$TMP/pc"
init_user_switch
check 'AI_PRIVATE_CONFIG_HOME override keeps root context' '[ "${#AS_USER[@]}" = 0 ]'
unset AI_PRIVATE_CONFIG_HOME

# Audit #9: per-user reviewer stages run as SUDO_USER instead of skipping.
eval "$(sed -n '/^dev_user_known() {/p' "$ROOT/install.sh")"
eval "$(sed -n '/^as_dev_user() {/,/^}/p' "$ROOT/install.sh")"
REPO_ROOT=/repo
reviewer_fn() { echo "ran $1" > "$TMP/fn-out"; }
reset; FAKE_UID=1000; SUDO_USER=alice; HOME=/home/self
init_user_switch
check 'non-root has a development user' 'dev_user_known'
run_stage required "fn direct" as_dev_user reviewer_fn x
check 'non-root reviewer function runs directly' '[ ! -e "$TMP/sudo-args" ] && [ "$(cat "$TMP/fn-out")" = "ran x" ]'
reset; FAKE_UID=0; SUDO_USER=alice; HOME=/root
init_user_switch
check 'sudo with a known user has a development user' 'dev_user_known'
run_stage required "fn as user" as_dev_user reviewer_fn x
args="$(tr '\n' ' ' < "$TMP/sudo-args")"
check 'reviewer function runs through the user switch' '[[ "$args" == "-u alice -H "*" REPO_ROOT=/repo bash -c "*"reviewer_fn"*" as_dev_user reviewer_fn x " ]]'
reset; SUDO_USER=""
init_user_switch
check 'bare root has no development user' '! dev_user_known'
for gate in 'if ! dev_user_known; then' 'if [ "$(uname -s)" = Linux ] && dev_user_known; then'; do
  check "reviewer section gated on the development user: $gate" 'grep -Fxq "$gate" "$ROOT/install.sh"'
done
check 'no reviewer stage skips merely because the installer is root' '! grep -Fq "if [ \"\$(id -u)\" -eq 0 ]; then" "$ROOT/install.sh"'
# The function body really reaches the switched shell and runs there.
export TMP; sudo() { while [ "$1" != -- ]; do shift; done; shift; "$@"; }
reset; FAKE_UID=0; SUDO_USER=alice
init_user_switch
run_stage required "real bash" as_dev_user reviewer_fn y
check 'switched shell runs the exported function' '[ "$(cat "$TMP/fn-out")" = "ran y" ] && [ "${stage_results[0]}" = "PASS\trequired\treal bash" ]'

check 'manifest records the invoking home' 'grep -Fq -- "--home \"\$INVOKING_HOME\" --source-sha" "$ROOT/install.sh"'
check 'installer stops when the switch cannot be set up' 'grep -Fxq "init_user_switch || exit 1" "$ROOT/install.sh"'
printf 'install-user-switch: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
