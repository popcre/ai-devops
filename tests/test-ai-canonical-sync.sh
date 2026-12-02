#!/usr/bin/env bash
# Offline suite for bin/ai-canonical-sync and bin/ai-install-canonical-sync.
set -u
PASS=0; FAIL=0
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/lib-test-harness.sh"
sync="$here/../bin/ai-canonical-sync"; inst="$here/../bin/ai-install-canonical-sync"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
g() { git -C "$@"; }
git init -q -b main "$work/up"; g "$work/up" commit -q --allow-empty -m one
mkdir -p "$work/repos"
for r in clean dirty branch tk; do git clone -q "$work/up" "$work/repos/$r"; done
echo x > "$work/repos/dirty/f"; g "$work/repos/dirty" add f
g "$work/repos/branch" checkout -q -b feature
g "$work/repos/clean" worktree add -q "$work/repos/clean/.wt" -b wt
g "$work/up" commit -q --allow-empty -m two
new="$(g "$work/up" rev-parse HEAD)"
# Same shape as the toolkit but a different repo: must still sync (#2953).
git clone -q "$work/up" "$work/repos/lookalike"; mkdir -p "$work/repos/lookalike/skills/shared"; touch "$work/repos/lookalike/install.sh"
git clone -q "$work/up" "$work/repos/aid"; g "$work/repos/aid" remote set-url --push origin x
git clone -q "$work/up" "$work/repos/badfetch"; g "$work/repos/badfetch" remote set-url origin "$work/missing"
g "$work/repos/badfetch" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
# Git Bash's default `ln -s` silently copies the directory (#2975). Ask for a
# real link: native symlink first, then an NTFS junction (no admin needed).
# Only Windows may fall back or skip; elsewhere a failed link must fail (#2992).
nolink=0
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    MSYS=winsymlinks:nativestrict ln -s "$work/repos/clean" "$work/repos/link" 2>/dev/null
    if [ ! -L "$work/repos/link" ]; then
      rm -rf "$work/repos/link"
      wl="$(cygpath -w "$work/repos/link")"; wc="$(cygpath -w "$work/repos/clean")"
      # Never hand cmd an empty path: it would open an interactive shell.
      if [ -n "$wl" ] && [ -n "$wc" ]; then
        cmd //c mklink //J "$wl" "$wc" </dev/null >/dev/null 2>&1
      fi
    fi
    [ -L "$work/repos/link" ] || { rm -rf "$work/repos/link"; nolink=1; } ;;
  *) ln -s "$work/repos/clean" "$work/repos/link" ;;
esac
printf '%s\n' "$work/repos/tk" > "$work/tkfile"; export AI_CANONICAL_SYNC_TOOLKIT_FILE="$work/tkfile"
out="$(bash "$sync" "$work/repos")"; rc=$?
check "clean default checkout fast-forwarded" '[ "$(g "$work/repos/clean" rev-parse HEAD)" = "$new" ]'
check "dirty checkout left alone" '[ "$(g "$work/repos/dirty" rev-parse HEAD)" != "$new" ] && grep -q "SKIP dirty has local changes" <<<"$out"'
check "feature-branch checkout left alone" 'grep -q "SKIP branch on feature" <<<"$out"'
if [ "$nolink" = 1 ]; then skip "symlinked checkout not visited: this Windows host cannot create a symlink or junction"
else check "symlinked checkout not visited" '[ -L "$work/repos/link" ] && ! grep -q "^OK link" <<<"$out"'; fi
check "toolkit checkout left alone" 'grep -q "SKIP tk is the protected toolkit" <<<"$out" && [ "$(g "$work/repos/tk" rev-parse HEAD)" != "$new" ]'
check "toolkit-shaped unrelated repo still syncs" '[ "$(g "$work/repos/lookalike" rev-parse HEAD)" = "$new" ] && ! grep -q "SKIP lookalike" <<<"$out"'
check "failed fetch is visible with reason and exit 1" 'grep -q "WARN badfetch fetch failed: ." <<<"$out" && [ "$rc" = 1 ]'
check "missing explicit root warns" 'o2="$(bash "$sync" "$work/nope")"; [ $? = 1 ] && grep -q "WARN no repos root" <<<"$o2"'
# With no toolkit record, a popcre/ai-devops origin identifies the toolkit.
rm -f "$work/tkfile"; g "$work/repos/aid" remote set-url origin https://github.com/popcre/ai-devops.git
check "no record: popcre/ai-devops origin skipped" 'grep -q "SKIP aid is the protected toolkit" <<<"$(bash "$sync" "$work/repos")"'
echo "$work/gone" > "$work/tkfile"
check "stale record: popcre/ai-devops origin still skipped" 'grep -q "SKIP aid is the protected toolkit" <<<"$(bash "$sync" "$work/repos")"'
export AI_CANONICAL_SYNC_TOOLKIT_FILE="$work/tkfile"; printf '%s\n' "$work/repos/tk" > "$work/tkfile"
# Windows scheduled task (#2956): launcher must create ~/.cache before redirecting into it.
ps="$here/../bin/setup-machine.ps1"
check "windows launcher creates ~/.cache before the log redirect" 'grep -q "mkdir -p ~/.cache && bash ~/.config/ai-devops/canonical-sync > ~/.cache/ai-canonical-sync.log" "$ps"'
check "windows setup records the toolkit checkout" 'grep -q "canonical-sync.toolkit" "$ps"'
if [ "$(uname -s)" != Linux ]; then printf '\n%s passed, %s failed (installer checks are Linux-only)\n' "$PASS" "$FAIL"; [ "$FAIL" -eq 0 ]; exit; fi
check "worktree left alone" '[ "$(g "$work/repos/clean/.wt" rev-parse HEAD)" != "$new" ]'
export HOME="$work/home" XDG_CONFIG_HOME="$work/home/.config"; mkdir -p "$HOME"
printf '#!/bin/sh\necho "$*" >> "%s/sc.log"\n' "$work" > "$work/sc"; chmod +x "$work/sc"; export AI_CANONICAL_SYNC_SYSTEMCTL="$work/sc"
bash "$inst" >/dev/null
check "installer writes timer and copy" '[ -f "$XDG_CONFIG_HOME/systemd/user/ai-canonical-sync.timer" ] && [ -x "$HOME/.config/ai-devops/canonical-sync" ]'
check "installer records the toolkit path" '[ "$(cat "$HOME/.config/ai-devops/canonical-sync.toolkit")" = "$(cd "$here/.." && pwd -P)" ]'
check "installer enables the timer" 'grep -q "enable --now ai-canonical-sync.timer" "$work/sc.log"'
check "--check passes" 'bash "$inst" --check >/dev/null'
bash "$inst" --remove >/dev/null
check "--remove clears it" '! bash "$inst" --check >/dev/null'
printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"; [ "$FAIL" -eq 0 ]
