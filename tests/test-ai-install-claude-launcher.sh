#!/usr/bin/env bash
# Offline suite for bin/ai-install-claude-launcher (#2796): install, run, self-heal
# after an app update, idempotence, --check, and leaving foreign files alone.
set -u
[ "$(uname -s)" = Linux ] || { echo "SKIP: claude launcher installer is Linux-only"; exit 0; }
PASS=0; FAIL=0
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/lib-test-harness.sh"
inst="$here/../bin/ai-install-claude-launcher"
check "installer script is executable" '[ -x "$inst" ]'
run_inst() {
  if [ -x "$inst" ]; then
    "$inst" "$@"
  else
    bash "$inst" "$@"
  fi
}
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
export HOME="$work/home"
cc="$HOME/.config/Claude/claude-code"; t="$HOME/.local/bin/claude"
fake() { mkdir -p "$cc/$1/$2"; printf '#!/bin/sh\necho "v%s $*"\n' "$1" > "$cc/$1/$2/claude"; chmod +x "$cc/$1/$2/claude"; }

out="$(run_inst)"; check "no app folder is SKIP" '[[ "$out" == SKIP* ]] && [ ! -e "$t" ]'

fake 2.1.9 aaa; fake 2.1.10 bbb
mkdir -p "$HOME/.local/bin"; ln -s "$cc/2.1.1/gone/claude" "$t"
run_inst >/dev/null; check "dangling app link replaced" '[ -f "$t" ] && [ ! -L "$t" ] && [ -x "$t" ]'
check "runs newest version (version sort)" '[ "$("$t" --version)" = "v2.1.10 --version" ]'
fake 2.1.11 ccc; rm -rf "$cc/2.1.10"
check "self-heals after app update" '[ "$("$t" x)" = "v2.1.11 x" ]'
out="$(run_inst)"; check "second run is idempotent" '[[ "$out" == OK* ]]'
check "--check passes" 'run_inst --check >/dev/null'
echo '# ai-devops-claude-launcher old' > "$t"
check "--check fails on stale launcher" '! run_inst --check >/dev/null'
run_inst >/dev/null; check "stale launcher rewritten" 'run_inst --check >/dev/null'
rm -rf "$cc"/*; mkdir -p "$cc"
rc=0; "$t" >/dev/null 2>&1 || rc=$?; check "no bundled program exits 127" '[ "$rc" -eq 127 ]'

rm -f "$t"; printf '#!/bin/sh\necho native\n' > "$t"; chmod +x "$t"
out="$(run_inst)"; check "foreign claude left alone" '[[ "$out" == SKIP* ]] && [ "$("$t")" = native ]'
rm -f "$t"; ln -s /usr/bin/true "$t"
run_inst >/dev/null; check "foreign link left alone" '[ "$(readlink "$t")" = /usr/bin/true ]'

pwned="$work/pwned"
special_cc="$work"'/cc dir "dq" '\''sq'\'' $HOME `uname` \bs $(touch "'"$pwned"'")'
special_t="$work/special-bin/claude"
mkdir -p "$special_cc/2.2.0/ddd"
printf '#!/bin/sh\necho "v2.2.0 $*"\n' > "$special_cc/2.2.0/ddd/claude"
chmod +x "$special_cc/2.2.0/ddd/claude"
AI_CLAUDE_DESKTOP_CC_DIR="$special_cc" AI_CLAUDE_LAUNCHER_PATH="$special_t" run_inst >/dev/null
check "special-char cc_dir --check passes" 'AI_CLAUDE_DESKTOP_CC_DIR="$special_cc" AI_CLAUDE_LAUNCHER_PATH="$special_t" run_inst --check >/dev/null'
check "special-char cc_dir runs without injection" '[ "$("$special_t" arg1)" = "v2.2.0 arg1" ] && [ ! -e "$pwned" ]'
rm -rf "$special_cc"/*
rc=0; err_out="$("$special_t" 2>&1)" || rc=$?
check "special-char cc_dir missing binary exits 127 safely" '[ "$rc" -eq 127 ] && [ ! -e "$pwned" ] && [[ "$err_out" == *"$special_cc"* ]]'

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"; [ "$FAIL" -eq 0 ]
