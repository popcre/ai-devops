#!/usr/bin/env bash
# Offline suite for bin/ai-canonical-sync and bin/ai-install-canonical-sync.
set -u
[ "$(uname -s)" = Linux ] || { echo "SKIP: canonical sync is Linux-only"; exit 0; }
PASS=0; FAIL=0
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/lib-test-harness.sh"
sync="$here/../bin/ai-canonical-sync"; inst="$here/../bin/ai-install-canonical-sync"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
g() { git -C "$@"; }
git init -q -b main "$work/up"; g "$work/up" commit -q --allow-empty -m one
mkdir -p "$work/repos"
for r in clean dirty branch; do git clone -q "$work/up" "$work/repos/$r"; done
echo x > "$work/repos/dirty/f"; g "$work/repos/dirty" add f
g "$work/repos/branch" checkout -q -b feature
g "$work/repos/clean" worktree add -q "$work/repos/clean/.wt" -b wt
g "$work/up" commit -q --allow-empty -m two
new="$(g "$work/up" rev-parse HEAD)"
git clone -q "$work/up" "$work/repos/tk"; mkdir -p "$work/repos/tk/skills/shared"; touch "$work/repos/tk/install.sh"
ln -s "$work/repos/clean" "$work/repos/link"
out="$(bash "$sync" "$work/repos")"
check "clean default checkout fast-forwarded" '[ "$(g "$work/repos/clean" rev-parse HEAD)" = "$new" ]'
check "dirty checkout left alone" '[ "$(g "$work/repos/dirty" rev-parse HEAD)" != "$new" ] && grep -q "SKIP dirty has local changes" <<<"$out"'
check "feature-branch checkout left alone" 'grep -q "SKIP branch on feature" <<<"$out"'
check "symlinked checkout not visited" '! grep -q "^OK link" <<<"$out"'
check "toolkit checkout left alone" 'grep -q "SKIP tk is the protected toolkit" <<<"$out"'
check "worktree left alone" '[ "$(g "$work/repos/clean/.wt" rev-parse HEAD)" != "$new" ]'
export HOME="$work/home" XDG_CONFIG_HOME="$work/home/.config"; mkdir -p "$HOME"
printf '#!/bin/sh\necho "$*" >> "%s/sc.log"\n' "$work" > "$work/sc"; chmod +x "$work/sc"; export AI_CANONICAL_SYNC_SYSTEMCTL="$work/sc"
bash "$inst" >/dev/null
check "installer writes timer and copy" '[ -f "$XDG_CONFIG_HOME/systemd/user/ai-canonical-sync.timer" ] && [ -x "$HOME/.config/ai-devops/canonical-sync" ]'
check "installer enables the timer" 'grep -q "enable --now ai-canonical-sync.timer" "$work/sc.log"'
check "--check passes" 'bash "$inst" --check >/dev/null'
bash "$inst" --remove >/dev/null
check "--remove clears it" '! bash "$inst" --check >/dev/null'
printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"; [ "$FAIL" -eq 0 ]
