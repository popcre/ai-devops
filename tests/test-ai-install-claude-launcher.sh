#!/usr/bin/env bash
# Offline suite for bin/ai-install-claude-launcher (#2796): install, run, self-heal
# after an app update, idempotence, --check, and leaving foreign files alone.
set -u
[ "$(uname -s)" = Linux ] || { echo "SKIP: claude launcher installer is Linux-only"; exit 0; }
PASS=0; FAIL=0
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/lib-test-harness.sh"
inst="$here/../bin/ai-install-claude-launcher"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
export HOME="$work/home"
cc="$HOME/.config/Claude/claude-code"; t="$HOME/.local/bin/claude"
fake() { mkdir -p "$cc/$1/$2"; printf '#!/bin/sh\necho "v%s $*"\n' "$1" > "$cc/$1/$2/claude"; chmod +x "$cc/$1/$2/claude"; }

out="$(bash "$inst")"; check "no app folder is SKIP" '[[ "$out" == SKIP* ]] && [ ! -e "$t" ]'

fake 2.1.9 aaa; fake 2.1.10 bbb
mkdir -p "$HOME/.local/bin"; ln -s "$cc/2.1.1/gone/claude" "$t"
bash "$inst" >/dev/null; check "dangling app link replaced" '[ -f "$t" ] && [ ! -L "$t" ] && [ -x "$t" ]'
check "runs newest version (version sort)" '[ "$("$t" --version)" = "v2.1.10 --version" ]'
fake 2.1.11 ccc; rm -rf "$cc/2.1.10"
check "self-heals after app update" '[ "$("$t" x)" = "v2.1.11 x" ]'
out="$(bash "$inst")"; check "second run is idempotent" '[[ "$out" == OK* ]]'
check "--check passes" 'bash "$inst" --check >/dev/null'
echo '# ai-devops-claude-launcher old' > "$t"
check "--check fails on stale launcher" '! bash "$inst" --check >/dev/null'
bash "$inst" >/dev/null; check "stale launcher rewritten" 'bash "$inst" --check >/dev/null'
rm -rf "$cc"/*; mkdir -p "$cc"
rc=0; "$t" >/dev/null 2>&1 || rc=$?; check "no bundled program exits 127" '[ "$rc" -eq 127 ]'

rm -f "$t"; printf '#!/bin/sh\necho native\n' > "$t"; chmod +x "$t"
out="$(bash "$inst")"; check "foreign claude left alone" '[[ "$out" == SKIP* ]] && [ "$("$t")" = native ]'
rm -f "$t"; ln -s /usr/bin/true "$t"
bash "$inst" >/dev/null; check "foreign link left alone" '[ "$(readlink "$t")" = /usr/bin/true ]'

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"; [ "$FAIL" -eq 0 ]
