#!/usr/bin/env bash
# Offline suite for bin/ai-github-backup. A stub `gh` and a local bare repo
# stand in for GitHub; the NAS and Dropbox are local folders. Never touches
# the network, the real drive, or systemd.
set -u
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) echo "SKIP: GitHub backup runs only on the Ubuntu backup host"; exit 0;; esac
PASS=0; FAIL=0
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/lib-test-harness.sh"
tool="$here/../bin/ai-github-backup"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
export HOME="$work/home"; mkdir -p "$HOME" "$work/stub"
export GIT_CONFIG_GLOBAL="$work/gitconfig"; printf '[user]\n\tname=t\n\temail=t@t\n[credential "https://github.com"]\n\thelper=\n' > "$GIT_CONFIG_GLOBAL"
export GITHUB_BACKUP_ROOT="$work/root" GITHUB_BACKUP_NAS="$work/nas" GITHUB_BACKUP_DROPBOX="$work/dropbox"
export GITHUB_BACKUP_API_RETRY_DELAY=0 ALERT_LOG="$work/alert.log" GITHUB_BACKUP_GIT_BASE="$work/gh" GITHUB_BACKUP_GH="$work/stub/gh"

# Fake GitHub: one repository with two commits and a tag.
mkdir -p "$work/gh/acme" && git init -q --bare "$work/gh/acme/app.git"
git clone -q "$work/gh/acme/app.git" "$work/src" 2>/dev/null
( cd "$work/src" && echo a > f && git add f && git commit -qm one && git tag v1 && echo b >> f && git commit -qam two && git push -q origin HEAD --tags && git push -q origin HEAD:refs/pull/1/head ) 2>/dev/null

cat > "$work/stub/gh" <<'EOF'
#!/usr/bin/env bash
if [ "$1" = issue ]; then
  case "$2" in
    list) printf '%s' "${GH_ISSUES:-[]}" | jq -r "${12}" ;;
    *) echo "issue $2 $3" >> "$ALERT_LOG"; printf '%s
' "$*" >> "$ALERT_LOG.body" ;;
  esac
  exit 0
fi
[ "$1" = api ] || exit 1; shift
[ "$1" = --paginate ] && shift
[ -n "${GITHUB_BACKUP_FAIL_META:-}" ] && case "$1" in repos/*) exit 1 ;; esac
# Transient error: the first pulls call fails once, then GitHub answers.
if [ -n "${FLAKY_PULLS:-}" ] && [ ! -f "$FLAKY_PULLS" ]; then case "$1" in repos/acme/app/pulls\?*) : > "$FLAKY_PULLS"; exit 1 ;; esac; fi
case "$1" in
  user/repos*) printf 'acme/app\t%s\n' "${WIKI:-false}" ;;
  repos/acme/app) echo '{"full_name":"acme/app"}' ;;
  repos/acme/app/issues\?*) echo '[{"number":1,"title":"bug"}]'; echo '[{"number":2,"title":"page2"}]' ;;
  repos/acme/app/*) echo '[]' ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$work/stub/gh"; export PATH="$work/stub:$PATH"

bash "$tool" run >"$work/out1" 2>&1; check "first run exits 0" '[ $? -eq 0 ]'
check "mirror has full history and tags" '[ "$(git -C "$work/root/mirrors/acme/app.git" rev-list --all --count)" = 2 ] && git -C "$work/root/mirrors/acme/app.git" rev-parse -q --verify v1 >/dev/null'
check "issues pages merged into one array" '[ "$(jq length "$work/root/meta/acme/app/issues.json")" = 2 ]'
check "bundle restores the repository" 'git clone -q "$work/root/bundles/acme/app.bundle" "$work/restored" 2>/dev/null && cmp -s "$work/src/f" "$work/restored/f"'
check "NAS copy has bundle and meta" '[ -f "$work/nas/bundles/acme/app.bundle" ] && [ -f "$work/nas/meta/acme/app/issues.json" ]'
check "Dropbox copy has bundle and meta" '[ -f "$work/dropbox/bundles/acme/app.bundle" ] && [ -f "$work/dropbox/meta/acme/app/pulls.json" ]'
check "check reports fresh success" 'bash "$tool" --check | grep -q "^OK"'

check "NAS bundle restores" 'git clone -q "$work/nas/bundles/acme/app.bundle" "$work/r2" 2>/dev/null'

# A branch deleted on GitHub must stay in the backup.
( cd "$work/src" && git push -q origin HEAD:refs/heads/side && git push -q origin --delete side ) 2>/dev/null
git -C "$work/root/mirrors/acme/app.git" update-ref refs/heads/side HEAD
bash "$tool" run >/dev/null 2>&1
check "deleted remote branch kept" 'git -C "$work/root/mirrors/acme/app.git" rev-parse -q --verify refs/heads/side >/dev/null'

# NAS unreachable -> run fails and does not record success.
rm -f "$work/root/last-success"
GITHUB_BACKUP_NAS="/proc/nope/nas" bash "$tool" run >/dev/null 2>&1; check "NAS failure exits nonzero" '[ $? -ne 0 ]'
check "failed run records no success" '[ ! -f "$work/root/last-success" ] && jq -e ".status==\"failed\"" "$work/root/last-run.json" >/dev/null'
check "check fails with no success" '! bash "$tool" --check >/dev/null'

# One transient API error is retried and does not fail the run (#3114).
FLAKY_PULLS="$work/flaky.once" bash "$tool" run >/dev/null 2>&1; check "transient pulls error is retried, run succeeds" '[ $? -eq 0 ] && [ -f "$work/flaky.once" ] && [ -f "$work/root/meta/acme/app/pulls.json" ]'

# A file briefly locked by the Dropbox client fails one rsync; the copy is retried.
mkdir -p "$work/flakyrsync"; real_rsync="$(command -v rsync)"
printf '#!/usr/bin/env bash
if [ ! -f "%s" ]; then : > "%s"; exit 23; fi
exec "%s" "$@"
' "$work/rsync.once" "$work/rsync.once" "$real_rsync" > "$work/flakyrsync/rsync"
chmod +x "$work/flakyrsync/rsync"
PATH="$work/flakyrsync:$PATH" bash "$tool" run >/dev/null 2>&1; check "transient Dropbox copy error is retried, run succeeds" '[ $? -eq 0 ] && [ -f "$work/rsync.once" ] && jq -e ".copies_ok" "$work/root/last-run.json" >/dev/null'

# A failing API call must not wipe the last good metadata.
GITHUB_BACKUP_FAIL_META=1 bash "$tool" run >/dev/null 2>&1
check "failed metadata fetch keeps last good repo.json and issues.json" 'jq -e .full_name "$work/root/meta/acme/app/repo.json" >/dev/null && [ "$(jq length "$work/root/meta/acme/app/issues.json")" = 2 ]'
check "no temp files leak into copied trees" '! find "$work/root/meta" "$work/nas" -name "*.tmp" | grep -q .'

# A sharply shrunk repository list fails the run.
printf 'acme/app\tfalse\n%.0s' 1 2 3 4 5 6 7 8 9 10 > "$work/root/repos.tsv"
echo 10 > "$work/root/.repo-count"
bash "$tool" run >/dev/null 2>&1; check "repository list shrink fails the run" '[ $? -ne 0 ]'
bash "$tool" run >/dev/null 2>&1; check "shrink still fails the next night" '[ $? -ne 0 ]'
GITHUB_BACKUP_ACCEPT_SHRINK=1 bash "$tool" run >/dev/null 2>&1; check "accepted shrink succeeds" '[ $? -eq 0 ]'
check "open-PR refs are mirrored" 'git -C "$work/root/mirrors/acme/app.git" rev-parse -q --verify refs/pull/1/head >/dev/null'

# Alert: opens an issue when none is open, comments when one is.
: > "$work/alert.log"
GH_ISSUES='[]' bash "$tool" --alert >/dev/null 2>&1
check "alert creates an issue when none is open" 'grep -q "^issue create" "$work/alert.log"'
: > "$work/alert.log"
GH_ISSUES='[{"number":7}]' bash "$tool" --alert >/dev/null 2>&1
check "alert comments on the open issue" 'grep -q "^issue comment 7" "$work/alert.log"'

# Git LFS: a stub git-lfs records its arguments and rejects options the real
# one does not accept, so the backup's real invocation is exercised.
cat > "$work/stub/git-lfs" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$LFS_ARGS"
[ "$1" = fetch ] || exit 2
shift; for a in "$@"; do case "$a" in --all) ;; -*) echo "unknown flag: $a" >&2; exit 2 ;; esac; done
[ -n "${LFS_STUB_FAIL:-}" ] && { echo "noise"; echo "lfs: server said no" >&2; exit 2; }
mkdir -p lfs/objects/ab && echo obj > lfs/objects/ab/obj
EOF
chmod +x "$work/stub/git-lfs"; export LFS_ARGS="$work/lfs.args"
( cd "$work/src" && echo '*.bin filter=lfs diff=lfs merge=lfs -text' > .gitattributes && git add .gitattributes && git commit -qm lfs && git push -q origin HEAD ) 2>/dev/null
LFS_STUB_FAIL=1 bash "$tool" run >"$work/lfsfail" 2>&1
check "LFS fetch failure is logged with its last error line" 'grep -q "WARN acme/app: Git LFS fetch failed: lfs: server said no" "$work/lfsfail"'
: > "$LFS_ARGS"; bash "$tool" run >"$work/lfsok" 2>&1; lrc=$?
check "LFS fetch is called with options git-lfs accepts" '[ "$lrc" -eq 0 ] && grep -q "^fetch --all " "$LFS_ARGS" && ! grep -q "WARN" "$work/lfsok"'
check "LFS objects are copied under lfs/" '[ -f "$work/root/lfs/acme/app/objects/ab/obj" ]'

# Files added with an old mtime (as cp -a does for LFS objects) still reach the NAS.
bash "$tool" run >/dev/null 2>&1
check "a NAS stamp exists before the old-mtime check" '[ -f "$work/root/.nas-stamp" ]'
mkdir -p "$work/root/lfs/acme/app"; echo x > "$work/root/lfs/acme/app/obj"; touch -d '2 years ago' "$work/root/lfs/acme/app/obj"
bash "$tool" run >/dev/null 2>&1
check "old-mtime files still reach the NAS" '[ -f "$work/nas/lfs/acme/app/obj" ]'

# A scan that cannot read part of the tree fails the NAS copy and keeps the stamp.
if [ "$(id -u)" != 0 ]; then
  mkdir -p "$work/root/lfs/locked"; chmod 000 "$work/root/lfs/locked"; before=$(stat -c %Y "$work/root/.nas-stamp")
  bash "$tool" run >/dev/null 2>&1; rc=$?; chmod 755 "$work/root/lfs/locked"
  check "unreadable tree fails the run" '[ $rc -ne 0 ]'
  check "unreadable tree keeps the NAS stamp" '[ "$(stat -c %Y "$work/root/.nas-stamp")" = "$before" ]'
fi

# Dropbox is pruned only by a complete run that asks for it.
mkdir -p "$work/dropbox/bundles/old"; : > "$work/dropbox/bundles/old/gone.bundle"
GITHUB_BACKUP_FAIL_META=1 GITHUB_BACKUP_DROPBOX_PRUNE=1 bash "$tool" run >/dev/null 2>&1
check "incomplete run keeps existing Dropbox bundles" '[ -f "$work/dropbox/bundles/old/gone.bundle" ]'
bash "$tool" run >/dev/null 2>&1
check "complete run keeps Dropbox bundles by default" '[ -f "$work/dropbox/bundles/old/gone.bundle" ]'
# Pruning needs a local repository-count baseline (a rebuilt host has none)
# and a list at least as large as the archived set, unless the drop is accepted.
rm -f "$work/root/.repo-count"
GITHUB_BACKUP_DROPBOX_PRUNE=1 GITHUB_BACKUP_ACCEPT_SHRINK=1 bash "$tool" run >"$work/out-nobase" 2>&1
check "no repository-count baseline keeps Dropbox unpruned" '[ -f "$work/dropbox/bundles/old/gone.bundle" ] && grep -q "no repository-count baseline" "$work/out-nobase"'
GITHUB_BACKUP_DROPBOX_PRUNE=1 bash "$tool" run >"$work/out-fewer" 2>&1
check "list smaller than the archived set keeps Dropbox unpruned" '[ -f "$work/dropbox/bundles/old/gone.bundle" ] && grep -q "1 repositories listed but 2 archived" "$work/out-fewer"'
GITHUB_BACKUP_DROPBOX_PRUNE=1 GITHUB_BACKUP_ACCEPT_SHRINK=1 bash "$tool" run >/dev/null 2>&1
check "complete run prunes Dropbox when asked and the drop is accepted" '[ ! -e "$work/dropbox/bundles/old/gone.bundle" ]'

# A rebuilt host (no mirror, no local bundle) starts from the archived bundle,
# so a branch deleted on GitHub before the rebuild is not lost.
m="$work/root/mirrors/acme/app.git"; heads() { (cd "$work" && git bundle list-heads "$1"); }
git -C "$m" update-ref refs/heads/archived "$(git -C "$m" rev-parse HEAD~1)"
bash "$tool" run >/dev/null 2>&1
rm -rf "$m" "$work/root/bundles"
bash "$tool" run >/dev/null 2>&1; rc=$?
check "rebuilt mirror is seeded from the Dropbox bundle" '[ $rc -eq 0 ] && git -C "$m" rev-parse -q --verify refs/heads/archived >/dev/null'
check "archived branch survives in the NAS bundle" 'heads "$work/nas/bundles/acme/app.bundle" | grep -q refs/heads/archived'
rm -rf "$m" "$work/root/bundles" "$work/dropbox/bundles/acme"
bash "$tool" run >/dev/null 2>&1; rc=$?
check "rebuilt mirror is seeded from the NAS bundle" '[ $rc -eq 0 ] && git -C "$m" rev-parse -q --verify refs/heads/archived >/dev/null'
if [ "$(id -u)" != 0 ]; then
  rm -rf "$m" "$work/root/bundles" "$work/dropbox/bundles/acme"; chmod 000 "$work/nas/bundles/acme/app.bundle"
  bash "$tool" run >"$work/out-noseed" 2>&1; rc=$?; chmod 644 "$work/nas/bundles/acme/app.bundle"
  check "unreadable archived bundle fails the repository, not overwrites it" '[ $rc -ne 0 ] && grep -q "could not read its archived bundle" "$work/out-noseed" && [ ! -d "$m" ] && heads "$work/nas/bundles/acme/app.bundle" | grep -q refs/heads/archived'
fi
bash "$tool" run >/dev/null 2>&1

# A failed bundle write is retried the next night even if nothing changed.
( cd "$work/src" && echo c >> f && git commit -qam three && git push -q origin HEAD ) 2>/dev/null
mkdir -p "$work/root/bundles/acme/app.bundle.tmp"
bash "$tool" run >/dev/null 2>&1; rc=$?; rmdir "$work/root/bundles/acme/app.bundle.tmp"
bash "$tool" run >/dev/null 2>&1
check "failed bundle is rebuilt on the next run" '[ $rc -ne 0 ] && heads "$work/root/bundles/acme/app.bundle" | grep -q "^$(git -C "$work/src" rev-parse HEAD) "'

# A metadata file that cannot be replaced fails the run.
if [ "$(id -u)" != 0 ]; then
  chmod 555 "$work/root/meta/acme/app"
  bash "$tool" run >"$work/out-ro" 2>&1; rc=$?; chmod 755 "$work/root/meta/acme/app"
  check "metadata that cannot be replaced fails the run" '[ $rc -ne 0 ] && grep -q "could not save issues" "$work/out-ro"'
fi

# A new mirror fetches Git LFS objects even when no branch tip uses LFS.
( cd "$work/src" && git rm -q .gitattributes && git commit -qm nolfs && git push -q origin HEAD ) 2>/dev/null
rm -rf "$m" "$work/root/lfs"; : > "$LFS_ARGS"
bash "$tool" run >/dev/null 2>&1
check "new mirror runs the all-refs LFS fetch" 'grep -q "^fetch --all " "$LFS_ARGS" && [ -f "$work/root/lfs/acme/app/objects/ab/obj" ]'

# The public alert carries only failed stages and counts.
cat > "$work/stub/journalctl" <<'EOF2'
#!/usr/bin/env bash
printf '%s
' "2026-01-01 02:00:00 WARN acme/app: Git LFS fetch failed: secret-detail" "2026-01-01 02:00:01 FAIL acme/app" "2026-01-01 02:00:02 ERROR NAS copy failed: secret-detail"
EOF2
chmod +x "$work/stub/journalctl"; : > "$ALERT_LOG.body"
GH_ISSUES='[]' bash "$tool" --alert >/dev/null 2>&1
check "alert names the failed stage but no repository or raw output" 'grep -q "ERROR NAS copy failed" "$ALERT_LOG.body" && ! grep -q -e "acme/app" -e "secret-detail" "$ALERT_LOG.body"'

# The default Dropbox folder must be the real, synced one.
mkdir -p "$HOME/Dropbox"
env -u GITHUB_BACKUP_DROPBOX bash "$tool" run >"$work/out-nodbx" 2>&1; rc=$?
check "unsynced default Dropbox folder fails the run" '[ $rc -ne 0 ] && grep -q "not a synced Dropbox folder" "$work/out-nodbx" && [ ! -e "$HOME/Dropbox/backups" ]'
: > "$HOME/Dropbox/.dropbox"
env -u GITHUB_BACKUP_DROPBOX bash "$tool" run >/dev/null 2>&1
check "synced default Dropbox folder receives the copy" '[ $? -eq 0 ] && [ -f "$HOME/Dropbox/backups/github/bundles/acme/app.bundle" ]'

# A rebuilt host reconciles refs across ALL archives, not the first one found.
mkbundle() { # out-bundle ref message
  rm -rf "$work/t"; git clone -q --mirror "$m" "$work/t"
  git -C "$work/t" update-ref "$2" "$(git -C "$work/t" commit-tree -p HEAD -m "$3" 'HEAD^{tree}')"
  mkdir -p "$(dirname "$1")"; git -C "$work/t" bundle create -q "$1" --all 2>/dev/null
}
mkbundle "$work/dropbox/bundles/acme/app.bundle" refs/heads/only-dropbox d1
mkbundle "$work/nas/bundles/acme/app.bundle" refs/heads/only-nas n1
rm -rf "$m" "$work/root/bundles"
bash "$tool" run >/dev/null 2>&1; rc=$?
check "rebuilt mirror keeps unique refs from every archive" '[ $rc -eq 0 ] && git -C "$m" rev-parse -q --verify refs/heads/only-dropbox >/dev/null && git -C "$m" rev-parse -q --verify refs/heads/only-nas >/dev/null && heads "$work/nas/bundles/acme/app.bundle" | grep -q only-dropbox'
mkbundle "$work/dropbox/bundles/acme/app.bundle" refs/heads/clash c1
mkbundle "$work/nas/bundles/acme/app.bundle" refs/heads/clash c2
cp "$work/dropbox/bundles/acme/app.bundle" "$work/dbx.keep"; cp "$work/nas/bundles/acme/app.bundle" "$work/nas.keep"
rm -rf "$m" "$work/root/bundles"
bash "$tool" run >"$work/out-clash" 2>&1; rc=$?
check "diverged archived histories keep both versions and the run succeeds" '[ $rc -eq 0 ] && grep -q "diverged histories of refs/heads/clash" "$work/out-clash" && [ "$(git -C "$m" rev-parse refs/heads/clash)" = "$(heads "$work/dbx.keep" | grep refs/heads/clash | cut -d" " -f1)" ] && [ "$(git -C "$m" rev-parse refs/backup-conflicts/nas/heads/clash)" = "$(heads "$work/nas.keep" | grep refs/heads/clash | cut -d" " -f1)" ] && heads "$work/nas/bundles/acme/app.bundle" | grep -q refs/backup-conflicts/nas/heads/clash'

# A rebuilt host's wiki mirror is seeded from the archived wiki bundles too.
git init -q --bare "$work/gh/acme/app.wiki.git"
git clone -q "$work/gh/acme/app.wiki.git" "$work/wsrc" 2>/dev/null
( cd "$work/wsrc" && echo home > Home.md && git add Home.md && git commit -qm wiki && git push -q origin HEAD ) 2>/dev/null
wm="$work/root/mirrors/acme/app.wiki.git"
WIKI=true bash "$tool" run >/dev/null 2>&1
git -C "$wm" update-ref refs/heads/archived-wiki HEAD
WIKI=true bash "$tool" run >/dev/null 2>&1
rm -rf "$wm" "$work/root/bundles"
WIKI=true bash "$tool" run >/dev/null 2>&1; rc=$?
check "rebuilt wiki mirror keeps an archived wiki branch" '[ $rc -eq 0 ] && git -C "$wm" rev-parse -q --verify refs/heads/archived-wiki >/dev/null && heads "$work/dropbox/bundles/acme/app.wiki.bundle" | grep -q archived-wiki'

# An interrupted NAS transfer never leaves a truncated bundle over the last good one.
( cd "$work/src" && head -c 300000 /dev/urandom > big && git add big && git commit -qm big && git push -q origin HEAD ) 2>/dev/null
cp "$work/nas/bundles/acme/app.bundle" "$work/nas-good.bundle"
mkdir -p "$work/cuttar"; real_tar="$(command -v tar)"
printf '#!/usr/bin/env bash\ncase " $* " in *" -cf "*) "%s" "$@" > "%s"; head -c $(( $(stat -c %%s "%s") / 2 )) "%s"; exit 0 ;; esac\nexec "%s" "$@"\n' \
  "$real_tar" "$work/full.tar" "$work/full.tar" "$work/full.tar" "$real_tar" > "$work/cuttar/tar"
chmod +x "$work/cuttar/tar"
PATH="$work/cuttar:$PATH" bash "$tool" run >/dev/null 2>&1; rc=$?
check "interrupted NAS copy fails and keeps the last good bundle" '[ $rc -ne 0 ] && cmp -s "$work/nas-good.bundle" "$work/nas/bundles/acme/app.bundle"'
bash "$tool" run >/dev/null 2>&1; rc=$?
check "next NAS copy replaces the bundle with the new one" '[ $rc -eq 0 ] && heads "$work/nas/bundles/acme/app.bundle" | grep -q "^$(git -C "$work/src" rev-parse HEAD) " && [ ! -e "$work/nas/.incoming" ]'

# A corrupt local bundle on a rebuilt host is quarantined and never copied
# over the healthy NAS and Dropbox bundles.
rm -rf "$m"; b="$work/root/bundles/acme/app.bundle"
head -c $(( $(stat -c %s "$b") / 2 )) "$b" > "$b.cut"; mv -f "$b.cut" "$b"
bash "$tool" run >"$work/out-corrupt" 2>&1; rc=$?
check "corrupt local bundle is quarantined, never copied, and the archives seed the mirror" '[ $rc -eq 0 ] && grep -q "moved to quarantine" "$work/out-corrupt" && ls "$work/root/quarantine/bundles/acme/" | grep -q "^app.bundle\." && git clone -q "$work/nas/bundles/acme/app.bundle" "$work/r-nas" 2>/dev/null && git clone -q "$work/dropbox/bundles/acme/app.bundle" "$work/r-dbx" 2>/dev/null'

# On a rebuilt host, a branch GitHub force-pushed keeps its archived history.
( cd "$work/src" && git push -q origin HEAD:refs/heads/fp ) 2>/dev/null
bash "$tool" run >/dev/null 2>&1; fp_old="$(git -C "$work/src" rev-parse HEAD)"
( cd "$work/src" && git push -q -f origin "$(git commit-tree -p HEAD~1 -m rewritten 'HEAD^{tree}')":refs/heads/fp ) 2>/dev/null
rm -rf "$m" "$work/root/bundles"
bash "$tool" run >"$work/out-fp" 2>&1; rc=$?
check "rebuild keeps a force-pushed branch's archived history" '[ $rc -eq 0 ] && [ "$(git -C "$m" rev-parse refs/backup-conflicts/archive/heads/fp)" = "$fp_old" ] && [ "$(git -C "$m" rev-parse refs/heads/fp)" != "$fp_old" ] && heads "$work/nas/bundles/acme/app.bundle" | grep -q "^$fp_old refs/backup-conflicts/archive/heads/fp"'

# A failed first all-refs LFS download is retried until it succeeds.
rm -rf "$m"
LFS_STUB_FAIL=1 bash "$tool" run >/dev/null 2>&1; rc1=$?
LFS_STUB_FAIL=1 bash "$tool" run >/dev/null 2>&1; rc2=$?
check "failed first LFS download keeps failing the repository until fetched" '[ $rc1 -ne 0 ] && [ $rc2 -ne 0 ] && [ -e "$m/lfs-pending" ]'
bash "$tool" run >/dev/null 2>&1; rc=$?
check "successful LFS retry clears the marker and the run succeeds" '[ $rc -eq 0 ] && [ ! -e "$m/lfs-pending" ]'

# A repository whose archive recovery failed never sends its (older) local
# bundle over the richer NAS and Dropbox copies.
if [ "$(id -u)" != 0 ]; then
  mkbundle "$work/rich.bundle" refs/heads/only-offsite r1
  cp "$work/rich.bundle" "$work/dropbox/bundles/acme/app.bundle"; cp "$work/rich.bundle" "$work/nas/bundles/acme/app.bundle"
  rm -rf "$m"; touch "$work/root/bundles/acme/app.bundle"; chmod 000 "$work/nas/bundles/acme/app.bundle"
  bash "$tool" run >/dev/null 2>&1; rc=$?; chmod 644 "$work/nas/bundles/acme/app.bundle"
  check "failed recovery copies no bundle to NAS or Dropbox" '[ $rc -ne 0 ] && cmp -s "$work/rich.bundle" "$work/dropbox/bundles/acme/app.bundle" && cmp -s "$work/rich.bundle" "$work/nas/bundles/acme/app.bundle"'
  bash "$tool" run >/dev/null 2>&1; rc=$?
  check "recovered repository then sends a bundle keeping the off-site ref" '[ $rc -eq 0 ] && heads "$work/nas/bundles/acme/app.bundle" | grep -q only-offsite && heads "$work/dropbox/bundles/acme/app.bundle" | grep -q only-offsite'
fi

# Every forced update keeps rewritten history, not only the first rebuild run.
( cd "$work/src" && git push -q origin HEAD:refs/heads/fp2 ) 2>/dev/null
bash "$tool" run >/dev/null 2>&1; fp2_a="$(git -C "$m" rev-parse refs/heads/fp2)"
( cd "$work/src" && git push -q -f origin "$(git commit-tree -p HEAD~1 -m rw1 'HEAD^{tree}')":refs/heads/fp2 ) 2>/dev/null
bash "$tool" run >/dev/null 2>&1; rc=$?; fp2_b="$(git -C "$m" rev-parse refs/heads/fp2)"
( cd "$work/src" && git push -q -f origin "$(git commit-tree -p HEAD~1 -m rw2 'HEAD^{tree}')":refs/heads/fp2 ) 2>/dev/null
bash "$tool" run >/dev/null 2>&1
check "existing mirror keeps each rewritten version, never overwriting a kept one" '[ $rc -eq 0 ] && [ "$(git -C "$m" rev-parse refs/backup-conflicts/archive/heads/fp2)" = "$fp2_a" ] && [ "$(git -C "$m" rev-parse refs/backup-conflicts/archive/heads/fp2.${fp2_b:0:12})" = "$fp2_b" ] && heads "$work/dropbox/bundles/acme/app.bundle" | grep -q "^$fp2_b "'
w_old="$(git -C "$wm" rev-parse refs/heads/master)"
( cd "$work/wsrc" && git commit -q --amend -m rewritten-wiki && git push -q -f origin HEAD ) 2>/dev/null
WIKI=true bash "$tool" run >/dev/null 2>&1; rc=$?
check "wiki force-push keeps the old wiki history" '[ $rc -eq 0 ] && [ "$(git -C "$wm" rev-parse refs/backup-conflicts/archive/heads/master)" = "$w_old" ] && [ "$(git -C "$wm" rev-parse refs/heads/master)" != "$w_old" ] && heads "$work/nas/bundles/acme/app.wiki.bundle" | grep -q "^$w_old refs/backup-conflicts/archive/heads/master"'

git -C "$work/src" tag -am first signed-name
git -C "$work/src" push -q origin refs/tags/signed-name
git -C "$work/src" push -q origin HEAD~1:refs/heads/release
bash "$tool" run >/dev/null 2>&1
original_tag="$(git -C "$m" rev-parse refs/tags/signed-name)"
original_release="$(git -C "$m" rev-parse refs/heads/release)"
git -C "$work/src" tag -afm second signed-name >/dev/null
git -C "$work/src" push -qf origin refs/tags/signed-name
git -C "$work/src" push -q origin :refs/heads/release
git -C "$work/src" push -q origin HEAD:refs/heads/release/v2
bash "$tool" run >/dev/null 2>&1; rc=$?
check "annotated tag rewrites preserve the previous tag object" '[ "$rc" -eq 0 ] && heads "$work/nas/bundles/acme/app.bundle" | grep -q "^$original_tag refs/backup-conflicts/archive/tags/signed-name$"'
check "retained branch names permit a new child ref" '[ "$rc" -eq 0 ] && git -C "$m" show-ref --verify refs/heads/release/v2 >/dev/null && heads "$work/nas/bundles/acme/app.bundle" | grep -q "^$original_release refs/backup-conflicts/ref-names/heads/release$"'
nested_release="$(git -C "$m" rev-parse refs/heads/release/v2)"
git -C "$work/src" push -q origin :refs/heads/release/v2
git -C "$work/src" push -q origin HEAD~1:refs/heads/release
bash "$tool" run >/dev/null 2>&1; rc=$?
check "retained child names permit a returning parent ref" '[ "$rc" -eq 0 ] && git -C "$m" show-ref --verify refs/heads/release >/dev/null && heads "$work/nas/bundles/acme/app.bundle" | grep -q "^$nested_release refs/backup-conflicts/by-object/"'

mkbundle "$work/offline.bundle" refs/heads/only-returning-dropbox returning
mkdir -p "$work/returning/backups/github/bundles/acme"
cp "$work/offline.bundle" "$work/returning/backups/github/bundles/acme/app.bundle"
touch "$work/returning/.dropbox"
rm -rf "$m"
mv "$work/returning" "$work/unmounted"
env -u GITHUB_BACKUP_DROPBOX GITHUB_BACKUP_DROPBOX_ROOT="$work/returning" bash "$tool" run >/dev/null 2>&1; rc=$?
check "missing Dropbox prevents publishing a partially seeded mirror" '[ "$rc" -ne 0 ] && [ ! -e "$m" ]'
mv "$work/unmounted" "$work/returning"
env -u GITHUB_BACKUP_DROPBOX GITHUB_BACKUP_DROPBOX_ROOT="$work/returning" bash "$tool" run >/dev/null 2>&1; rc=$?
check "a returning Dropbox contributes its unique refs on retry" '[ "$rc" -eq 0 ] && git -C "$m" show-ref --verify refs/heads/only-returning-dropbox >/dev/null'

mkbundle "$work/fetch-rich.bundle" refs/heads/only-after-failure richer
cp "$work/fetch-rich.bundle" "$work/dropbox/bundles/acme/app.bundle"
cp "$work/fetch-rich.bundle" "$work/nas/bundles/acme/app.bundle"
rm -rf "$m"; touch "$work/root/bundles/acme/app.bundle"
mv "$work/gh/acme/app.git" "$work/temporarily-unavailable.git"
bash "$tool" run >/dev/null 2>&1; rc=$?
mv "$work/temporarily-unavailable.git" "$work/gh/acme/app.git"
check "failed fetch holds the last local bundle back from both archives" '[ "$rc" -ne 0 ] && cmp -s "$work/fetch-rich.bundle" "$work/dropbox/bundles/acme/app.bundle" && cmp -s "$work/fetch-rich.bundle" "$work/nas/bundles/acme/app.bundle"'
mkdir "$work/root/bundles/acme/app.bundle.tmp"
bash "$tool" run >/dev/null 2>&1; rc=$?
rmdir "$work/root/bundles/acme/app.bundle.tmp"
check "failed bundle write leaves both richer archives intact" '[ "$rc" -ne 0 ] && cmp -s "$work/fetch-rich.bundle" "$work/dropbox/bundles/acme/app.bundle" && cmp -s "$work/fetch-rich.bundle" "$work/nas/bundles/acme/app.bundle"'

check "install skips on another host" 'GITHUB_BACKUP_HOST=not-this-host bash "$tool" --install | grep -q "^SKIP"'

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"; [ "$FAIL" -eq 0 ]
