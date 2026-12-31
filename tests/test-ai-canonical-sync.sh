#!/usr/bin/env bash
# Offline suite for bin/ai-canonical-sync and bin/ai-install-canonical-sync.
set -u
PASS=0; FAIL=0
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/lib-test-harness.sh"
sync="$here/../bin/ai-canonical-sync"; inst="$here/../bin/ai-install-canonical-sync"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export AI_CANONICAL_SYNC_LOCK="$work/lock"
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
# A checkout moved to the fast-drive twin "<root>-fast" keeps syncing through its link.
mkdir -p "$work/repos-fast"; git clone -q "$work/up" "$work/repos-fast/moved"; g "$work/repos-fast/moved" reset -q --hard HEAD~1
if [ "$nolink" = 0 ]; then
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) cmd //c mklink //J "$(cygpath -w "$work/repos/moved")" "$(cygpath -w "$work/repos-fast/moved")" </dev/null >/dev/null 2>&1 ;;
    *) ln -s "$work/repos-fast/moved" "$work/repos/moved" ;;
  esac
fi
printf '%s\n' "$work/repos/tk" > "$work/tkfile"; export AI_CANONICAL_SYNC_TOOLKIT_FILE="$work/tkfile"
out="$(bash "$sync" "$work/repos")"; rc=$?
check "clean default checkout fast-forwarded" '[ "$(g "$work/repos/clean" rev-parse HEAD)" = "$new" ]'
check "dirty checkout left alone" '[ "$(g "$work/repos/dirty" rev-parse HEAD)" != "$new" ] && grep -q "SKIP dirty has local changes" <<<"$out"'
check "feature-branch checkout left alone" 'grep -q "SKIP branch on feature" <<<"$out"'
if [ "$nolink" = 1 ]; then skip "symlinked checkout not visited: this Windows host cannot create a symlink or junction"
else check "symlinked checkout not visited" '[ -L "$work/repos/link" ] && ! grep -q "^OK link" <<<"$out"'; fi
if [ "$nolink" = 1 ]; then skip "fast-drive checkout synced: this Windows host cannot create a symlink or junction"
else check "fast-drive checkout synced through its link" '[ -L "$work/repos/moved" ] && [ "$(g "$work/repos-fast/moved" rev-parse HEAD)" = "$new" ]'; fi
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
# One run at a time (#4055).
ticks() { local s; read -r s < "/proc/$1/stat"; set -- ${s##*) }; echo "${20}"; }
lk="$AI_CANONICAL_SYNC_LOCK"
check "a finished run leaves no lock" '[ -z "$(ls "$lk"* 2>/dev/null)" ]'
sleep 120 & owner=$!
echo "$owner $(ticks "$owner") $(date +%s)" > "$lk"; held="$(cat "$lk")"; echo running > "$work/log"
bash "$sync" --log "$work/log" "$work/repos"; rc=$?
check "second run exits 0, adds one line and keeps the running log" '[ "$rc" = 0 ] && [ "$(wc -l < "$work/log")" -eq 2 ] && grep -q "^running" "$work/log" && grep -q "^BUSY " "$work/log"'
check "second run leaves the owner and its lock alone" '[ "$(cat "$lk")" = "$held" ] && kill -0 "$owner"'
echo "$owner 1 $(date +%s)" > "$lk"
check "reused pid does not hold the lock" 'o="$(bash "$sync" "$work/none")"; grep -q "run that is gone" <<<"$o" && kill -0 "$owner" && [ ! -e "$lk" ]'
echo "$owner $(ticks "$owner") $(( $(date +%s) - 1900 ))" > "$lk"
check "hung owner over 30 minutes is ended and replaced" 'o="$(bash "$sync" "$work/none")"; grep -q "ended a hung run" <<<"$o" && ! kill -0 "$owner" 2>/dev/null && [ ! -e "$lk" ]'
check "dead owner is replaced" 'echo "$owner 5 $(date +%s)" > "$lk"; o="$(bash "$sync" "$work/none")"; grep -q "run that is gone" <<<"$o"'
check "damaged lock is replaced" 'echo junk > "$lk"; o="$(bash "$sync" "$work/none")"; grep -q "run that is gone" <<<"$o"'
# An overdue owner with git still at work is never touched.
printf '#!/usr/bin/env bash\nsleep 60\n' > "$work/git"; chmod +x "$work/git"
bash -c '"$1"; :' _ "$work/git" & owner=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do ps -ef | grep -v grep | grep -q "$work/git" && break; sleep 0.5; done
echo "$owner $(ticks "$owner") $(( $(date +%s) - 1900 ))" > "$lk"
check "overdue owner with git at work is left alone" 'o="$(bash "$sync" "$work/none")"; grep -q "^BUSY " <<<"$o" && kill -0 "$owner"'
for p in $(ps -ef | awk -v r="$owner" '$3==r{print $2}') "$owner"; do kill -KILL "$p" 2>/dev/null; done; rm -f "$lk"
# Two starts at the same moment: a slow fetch keeps the winner busy.
mkdir -p "$work/slow"; git clone -q "$work/up" "$work/slow/r"
printf '#!/bin/sh\nsleep 6\nexec git-upload-pack "$@"\n' > "$work/up.sh"; chmod +x "$work/up.sh"
g "$work/slow/r" config remote.origin.uploadpack "$work/up.sh"
bash "$sync" "$work/slow" > "$work/a" & a=$!; bash "$sync" "$work/slow" > "$work/b" & b=$!
wait "$a"; ra=$?; wait "$b"; rb=$?
check "two starts at once: one works, one is busy, both succeed" '[ "$ra$rb" = 00 ] && [ "$(cat "$work/a" "$work/b" | grep -c "^DONE ")" = 1 ] && [ "$(cat "$work/a" "$work/b" | grep -c "^BUSY ")" = 1 ]'
check "time limit stops before the next checkout and says so" 'o="$(AI_CANONICAL_SYNC_MAX_SECONDS=0 bash "$sync" "$work/repos")"; [ $? = 1 ] && grep -q "^WARN time limit reached" <<<"$o" && ! grep -q "^OK " <<<"$o"'
# A merge past its limit is left to finish, never killed.
g "$work/up" commit -q --allow-empty -m three; three="$(g "$work/up" rev-parse HEAD)"
g "$work/slow/r" config --unset remote.origin.uploadpack
printf '#!/bin/sh\nsleep 7\necho done > "%s/hook"\n' "$work" > "$work/slow/r/.git/hooks/post-merge"; chmod +x "$work/slow/r/.git/hooks/post-merge"
mkdir "$work/later"; git clone -q "$work/up" "$work/later/last"
AI_CANONICAL_SYNC_MAX_SECONDS=3 AI_CANONICAL_SYNC_MERGE_SECONDS=3 bash "$sync" "$work/slow" "$work/later" > "$work/merge" & runner=$!
for _ in {1..75}; do grep -q "merge still running after 3s" "$work/merge" && break; sleep 0.2; done
o="$(bash "$sync" "$work/slow")"
check "another start stays busy after the merge warning" 'grep -q "merge still running after 3s" "$work/merge" && grep -q "^BUSY " <<<"$o" && [ ! -f "$work/hook" ]'
wait "$runner"; rc=$?
check "slow merge finishes before unlock" '[ "$rc" = 1 ] && [ -f "$work/hook" ] && [ ! -e "$lk" ] && [ "$(g "$work/slow/r" rev-parse HEAD)" = "$three" ] && [ ! -e "$work/slow/r/.git/index.lock" ]'
o="$(bash "$sync" "$work/slow" "$work/later")"
check "next run starts at deferred root and wraps around" 'grep -q "time limit reached at last" "$work/merge" && [ "$(grep "^OK " <<<"$o" | cut -d" " -f2 | paste -sd, -)" = last,r ]'
# A stuck merge must not hold the lock past the whole-run limit.
g "$work/up" commit -q --allow-empty -m four; rm -f "$work/hook"
o="$(AI_CANONICAL_SYNC_MERGE_SECONDS=0 AI_CANONICAL_SYNC_END_SECONDS=1 bash "$sync" "$work/slow")"
check "stuck merge is left behind at the whole-run limit, not killed" 'grep -q "^DONE " <<<"$o" && [ ! -f "$work/hook" ] && [ ! -e "$lk" ]; r1=$?; for _ in {1..75}; do [ -f "$work/hook" ] && break; sleep 0.2; done; [ "$r1" = 0 ] && [ -f "$work/hook" ]'
# Windows scheduled task (#2956): launcher must create ~/.cache before redirecting into it.
ps="$here/../bin/setup-machine.ps1"
check "windows launcher creates ~/.cache before the log is written" 'grep -q "mkdir -p ~/.cache && bash ~/.config/ai-devops/canonical-sync --log ~/.cache/ai-canonical-sync.log" "$ps"'
check "windows launcher limit outlasts the sync's own limit" 'grep -A3 "csSettings = New" "$ps" | grep -q "ExecutionTimeLimit (New-TimeSpan -Minutes 29) -Priority 6"'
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
