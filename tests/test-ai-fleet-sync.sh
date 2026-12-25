#!/usr/bin/env bash
# Offline suite for bin/ai-fleet-sync and tools/fleet-sync/*.
# Helpers are tested directly; the Linux host route runs end to end through a
# fake ssh/scp that executes on this machine; the Windows host script runs
# directly with a fake installer when PowerShell 7 and Windows are available.
set -u
PASS=0; FAIL=0
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/lib-test-harness.sh"
root="$here/.."
fleet="$root/bin/ai-fleet-sync"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
expect() { local d="$1"; shift; if "$@"; then ok "$d"; else bad "$d"; fi; }
has() { printf '%s' "$1" | grep -Eq -- "$2"; }

# ---------- helpers ----------
(
  export AI_FLEET_SOURCE_ONLY=1 AI_FLEET_HOSTS_FILE="$root/config/fleet-hosts.tsv"
  . "$fleet"
  r="$(launcher_repo $'# source-sha=abc\nexec "/C/repos/ai-devops/bin/ai-task-gates" "$@"\r')"
  [ "$r" = /C/repos/ai-devops ] || { echo "exec line -> $r"; exit 1; }
  [ "$(launcher_repo 'link /worksp/ai-devops/bin/ai-task-gates')" = /worksp/ai-devops ] || { echo link; exit 1; }
  launcher_repo 'echo nothing' >/dev/null && { echo "garbage accepted"; exit 1; }
  [ "$(win_path /D/repos/ai-devops)" = 'D:\repos\ai-devops' ] || { echo win_path; exit 1; }
  [ "$(win_path /c/x)" = 'C:\x' ] || { echo win_path2; exit 1; }
  [ "$(select_hosts '' | cut -f1 | paste -sd, -)" = edge-dev,edge-dev4,hetz,4837,916,t16 ] || { echo default-hosts; exit 1; }
  [ "$(select_hosts hetz | cut -f3,4)" = $'ai@hetz\t~/.ssh/916-alien' ] || { echo hetz-route; exit 1; }
  ( select_hosts edge-alien ) 2>/dev/null && { echo "edge-alien accepted"; exit 1; }
  ( select_hosts nosuch ) 2>/dev/null && { echo "unknown accepted"; exit 1; }
  printf 'edge-runn-envy\twindows\tenvy\t-\tenvy\n' > "$work/bad.tsv"
  ( AI_FLEET_HOSTS_FILE="$work/bad.tsv"; HOSTS_FILE="$work/bad.tsv"; select_hosts '' ) 2>/dev/null && { echo "networking-only in file accepted"; exit 1; }
  l="$(summary_line h1 $'status=ok\ninstalled=0123456789abcdef\ninstall=ran\ndoctor=ok\nmemsync=ok\ncleanup_removed=2\ncleanup_kept=1')"
  has "$l" '^h1 +OK +01234567 installed; deepseek doctor ok; memory sync ok; removed 2 stale candidate\(s\), kept 1 with local work$' || { echo "summary: $l"; exit 1; }
  l="$(summary_line h2 $'status=ok\ninstalled=0123456789abcdef\ninstall=already-at-target\ndoctor=fail')"
  has "$l" '^h2 +WARN +01234567 already at target; deepseek doctor fail' || { echo "warn: $l"; exit 1; }
  l="$(summary_line h3 'reason=no progress for 10 minutes')"
  has "$l" '^h3 +FAIL .*no progress for 10 minutes$' || { echo "fail: $l"; exit 1; }
  l="$(summary_line h4 $'status=ok\ndoctor=ok\nmemsync=fail')"
  has "$l" '^h4 +WARN ' || exit 1
  # Windows checkout drive comes from the host table (edge-dev4 and 916 install on D:).
  [ "$(select_hosts edge-dev4 | cut -f6)" = D ] || { echo "edge-dev4 drive column"; exit 1; }
  [ "$(select_hosts 916 | cut -f3,5,6)" = $'916\t916-alien,916\tD' ] || { echo "916 row"; exit 1; }
  wps() { case "$1" in Get-Content*) printf '# source-sha=%s\nexec "/%s/repos/ai-devops/bin/ai-task-gates" "$@"\n' "$(printf 'a%.0s' {1..40})" "$LAUNCH_DRIVE";; git*) echo 0123abc;; esac; }
  H_OS=windows H_NAME=x LAUNCH_DRIVE=D H_DRIVE=D; probe_host && [ "$PROBE_REPO" = 'D:\repos\ai-devops' ] || { echo "D drive probe: $PROBE_REPO"; exit 1; }
  H_DRIVE=; LAUNCH_DRIVE=C; probe_host && [ "$PROBE_REPO" = 'C:\repos\ai-devops' ] || { echo "default C probe"; exit 1; }
  LAUNCH_DRIVE=D; probe_host && { echo "launcher off the table's drive accepted"; exit 1; }
  has "$PROBE_WHY" 'installed at D:.*checkout-drive' || { echo "drive mismatch not named: $PROBE_WHY"; exit 1; }
  exit 0
) && ok "helper functions" || bad "helper functions"

out="$("$fleet" --hosts edge-alien 2>&1)"; rc=$?
expect "edge-alien refused with exit 2" [ "$rc" = 2 ]
expect "edge-alien refusal names networking-only" has "$out" 'networking-only'
out="$("$fleet" --timeout 45 2>&1)"; expect "timeout over 30 minutes refused" [ $? = 2 ]
for opt in --target --hosts --keep-days --timeout; do
  timeout 3 "$fleet" "$opt" >/dev/null 2>&1
  expect "missing $opt value refused" [ $? = 2 ]
done

# ---------- fixture: origin, installed checkout, orchestrator clone ----------
up="$work/up.git"; git init -q --bare -b main "$up"
src="$work/src"; git clone -q "$up" "$src" 2>/dev/null
mkdir -p "$src/bin"
cat > "$src/update.sh" <<'EOF'
#!/usr/bin/env bash
# Fake protected updater: fast-forward the named installed checkout to the pin.
while [ $# -gt 0 ]; do case "$1" in --installed-checkout) R="$2"; shift 2;; --expected-head) T="$2"; shift 2;; *) shift;; esac; done
[ -f "$PWD/.fail-update" ] && { echo "STOP: fake refusal"; exit 3; }
git -C "$R" fetch -q origin && git -C "$R" merge -q --ff-only "$T" || exit 1
printf 'meta\tsource_sha\t%s\t-\n' "$T" > "$AI_FLEET_MANIFEST"
EOF
cat > "$src/bin/ai-second-opinion" <<'EOF'
#!/usr/bin/env bash
if [ -n "${STALL_PID:-}" ]; then
  echo $$ > "$STALL_PID"
  exec sleep 15
fi
echo "doctor: OK"
EOF
printf '#!/usr/bin/env bash\necho "sync complete"\n' > "$src/bin/ai-memory-sync"
printf '#!/usr/bin/env bash\nexit 0\n' > "$src/bin/ai-task-gates"
chmod +x "$src/update.sh" "$src"/bin/*
git -C "$src" add -A && git -C "$src" commit -q -m A && git -C "$src" push -q origin main 2>/dev/null
A="$(git -C "$src" rev-parse HEAD)"
echo two > "$src/two"; git -C "$src" add two && git -C "$src" commit -q -m B && git -C "$src" push -q origin main 2>/dev/null
B="$(git -C "$src" rev-parse HEAD)"

repos="$work/repos"; mkdir -p "$repos"
R="$repos/ai-devops"; git clone -q "$up" "$R" 2>/dev/null; git -C "$R" reset -q --hard "$A"
orch="$work/orch"; git clone -q "$up" "$orch" 2>/dev/null

# Stale candidate shapes next to the installed checkout.
mkdir -p "$repos/ai-devops-cand-old"
for kind in detached ignored broken; do
  d="$repos/ai-devops-cand-$kind"
  git clone -q "$up" "$d"
  case "$kind" in
    detached) git -C "$d" checkout -q --detach && git -C "$d" commit -q --allow-empty -m local ;;
    ignored) echo private >> "$d/.git/info/exclude"; touch "$d/private" ;;
    broken) echo broken > "$d/.git/index" ;;
  esac
  touch -d '10 days ago' "$d"
done
git clone -q "$up" "$repos/ai-devops-rev-keep" 2>/dev/null
echo local > "$repos/ai-devops-rev-keep/l"; git -C "$repos/ai-devops-rev-keep" add l; git -C "$repos/ai-devops-rev-keep" commit -q -m local
git clone -q "$up" "$repos/ai-devops-rcand" 2>/dev/null       # clean clone: removable
git -C "$R" worktree add -q --detach "$repos/ai-devops-cand-reg" "$A"
git clone -q "$up" "$repos/ai-devops-rcand-wt" 2>/dev/null    # clean clone with a linked worktree: kept
git -C "$repos/ai-devops-rcand-wt" worktree add -q --detach "$work/linked-wt" 2>/dev/null
mkdir -p "$repos/ai-devops-cand-new" "$repos/other-old"
for d in ai-devops-cand-old ai-devops-rev-keep ai-devops-rcand ai-devops-rcand-wt ai-devops-cand-reg other-old; do
  touch -d '10 days ago' "$repos/$d"
done

home="$work/home"; mkdir -p "$home/.local/bin"
printf '# source-sha=%s\nexec "%s/bin/ai-task-gates" "$@"\n' "$A" "$R" > "$home/.local/bin/ai-task-gates"

# Fake ssh/scp: run the remote command here, with the fake home.
cat > "$work/fake-ssh" <<EOF
#!/usr/bin/env bash
cmd="\${@: -1}"
if [[ -n "\${STALL_PID:-}" && "\$cmd" == *SIZE=* ]]; then
  # Windows spawns slowly: hold the poll until the stalled doctor is running.
  for _ in \$(seq 60); do [ -s "\$STALL_PID" ] && break; sleep 0.5; done
fi
cd "$home" && HOME="$home" exec bash -c "\$cmd"
EOF
cat > "$work/fake-scp" <<EOF
#!/usr/bin/env bash
src="\${@: -2:1}"; dst="\${@: -1}"; dst="\${dst#*:}"
mkdir -p "\$(dirname "$home/\$dst")" && cp "\$src" "$home/\$dst"
EOF
chmod +x "$work/fake-ssh" "$work/fake-scp"
printf 'testlinux\tlinux\tfakehost\t-\tnot-this-machine\n' > "$work/hosts.tsv"

run_fleet() {
  AI_FLEET_SSH="$work/fake-ssh" AI_FLEET_SCP="$work/fake-scp" AI_FLEET_HOSTS_FILE="$work/hosts.tsv" \
  AI_FLEET_REPO="$orch" AI_FLEET_LOCAL_HOSTNAME=elsewhere AI_FLEET_POLL_SECONDS=1 \
  AI_FLEET_LINUX_LAUNCHER=/nonexistent/ai-task-gates AI_FLEET_MANIFEST="$work/manifest" \
  "$fleet" "$@" 2>&1
}

out="$(run_fleet --dry-run)"; rc=$?
expect "dry run exits 0" [ "$rc" = 0 ]
expect "dry run plans install from the launcher's checkout" has "$out" "testlinux +PLAN +${A:0:8} would install; checkout $R "
expect "dry run changes nothing" [ "$(git -C "$R" rev-parse HEAD)" = "$A" ]

out="$(run_fleet --target "$B")"; rc=$?
expect "linux sync exits 0" [ "$rc" = 0 ]
expect "linux sync reports OK at target" has "$out" "testlinux +OK +${B:0:8} installed; deepseek doctor ok; memory sync ok; removed 2 stale candidate\(s\), kept 5 with local work"
for kind in detached ignored broken; do
  expect "$kind clone kept" [ -d "$repos/ai-devops-cand-$kind" ]
done
expect "installed checkout advanced to target" [ "$(git -C "$R" rev-parse HEAD)" = "$B" ]
expect "old plain candidate removed" [ ! -e "$repos/ai-devops-cand-old" ]
expect "old clean clone candidate removed" [ ! -e "$repos/ai-devops-rcand" ]
expect "clone with local commits kept" [ -d "$repos/ai-devops-rev-keep" ]
expect "clean clone with linked worktree kept" [ -d "$repos/ai-devops-rcand-wt/.git" ]
expect "registered worktree kept" [ -d "$repos/ai-devops-cand-reg" ]
expect "recent candidate kept" [ -d "$repos/ai-devops-cand-new" ]
expect "unrelated folder kept" [ -d "$repos/other-old" ]
expect "fresh candidate removed after the run" [ -z "$(ls -d "$repos"/ai-devops-fleet-* 2>/dev/null)" ]
expect "host log written" [ -s "$home/.ai-devops-fleet-sync"/*/"${B:0:8}.log" ]

# Simulate a denied listing even when the test user can read every directory.
mkdir "$work/deny"
cat > "$work/deny/ls" <<'EOF'
#!/usr/bin/env bash
if [[ ${@: -1} == */ai-devops-rcand-wt/.git/worktrees ]]; then
  touch "$HOME/list-denied"
  exit 2
fi
exec /bin/ls "$@"
EOF
chmod +x "$work/deny/ls"
out="$(PATH="$work/deny:$PATH" run_fleet --target "$B")"; rc=$?
expect "rerun exits 0" [ "$rc" = 0 ]
expect "linux listing failed" [ -f "$home/list-denied" ]
expect "linux kept linked history after listing failure" git -C "$work/linked-wt" cat-file -e HEAD
expect "rerun says already at target" has "$out" "testlinux +OK +${B:0:8} already at target"
expect "reruns use separate results" [ "$(find "$home/.ai-devops-fleet-sync" -name '*.result' | wc -l)" -eq 2 ]
mv "$work/manifest" "$work/saved"
out="$(run_fleet --target "$B")"
expect "missing receipt fails" [ $? = 1 ]
mv "$work/saved" "$work/manifest"
out="$(STALL_PID="$work/stalled" AI_FLEET_STALL_MINUTES=0 run_fleet --target "$B")"
expect "stalled run fails" [ $? = 1 ]
expect "stalled process started" [ -s "$work/stalled" ]
if [ -s "$work/stalled" ]; then
  state="$(ps -o stat= -p "$(cat "$work/stalled")" 2>/dev/null)"
  expect "stalled process stopped" has "${state:-gone}" '^(Z|gone)'
fi

echo three > "$src/three"; touch "$src/.fail-update"; git -C "$src" add -f three .fail-update
git -C "$src" commit -q -m C && git -C "$src" push -q origin main 2>/dev/null
C="$(git -C "$src" rev-parse HEAD)"
out="$(run_fleet --target "$C")"; rc=$?
expect "failed update exits 1" [ "$rc" = 1 ]
expect "failed update reported with the refusal" has "$out" "testlinux +FAIL +${B:0:8} .*update.sh exited 3: STOP: fake refusal"
expect "failed update leaves no candidate" [ -z "$(ls -d "$repos"/ai-devops-fleet-* 2>/dev/null)" ]

git -C "$src" checkout -q -b side; echo s > "$src/s"; git -C "$src" add s; git -C "$src" commit -q -m side
git -C "$src" push -q origin side 2>/dev/null; git -C "$orch" fetch -q origin side 2>/dev/null
out="$(run_fleet --target "$(git -C "$src" rev-parse HEAD)")"; rc=$?
expect "unmerged target refused with exit 2" [ "$rc" = 2 ]
expect "unmerged target refusal is explicit" has "$out" 'not merged into origin/main'

# Exercise Windows cleanup under PowerShell on either OS.
if command -v pwsh >/dev/null 2>&1; then
  cat > "$work/deny-list.ps1" <<'EOF'
param($HostScript, $Repo, $Target, $State)
function Get-ChildItem {
    [CmdletBinding()]
    param($LiteralPath, [switch]$Directory, [switch]$Force)
    if ($LiteralPath -like '*rcand-wt*worktrees') {
        New-Item -ItemType File -Path (Join-Path $State 'list-denied') | Out-Null
        Write-Error 'Access denied'
        return
    }
    Microsoft.PowerShell.Management\Get-ChildItem @PSBoundParameters
}
$env:USERPROFILE = $PSScriptRoot
& $HostScript -RepoPath $Repo -Target $Target -StateDir $State
EOF
  mkdir -p "$work/.local/bin"
  printf '# source-sha=%s\n' "$B" > "$work/.local/bin/ai-task-gates"
  pwsh -NoProfile -ExecutionPolicy Bypass -File "$work/deny-list.ps1" "$root/tools/fleet-sync/windows-host.ps1" \
    "$R" "$B" "$work/deny-state" 2>"$work/deny-list.log"
  expect "windows listing failed" [ -f "$work/deny-state/list-denied" ]
  expect "windows kept linked history after listing failure" git -C "$work/linked-wt" cat-file -e HEAD
  expect "windows continued after listing failure" grep -q '^status=ok' "$work/deny-state/${B:0:8}.result"
fi

# ---------- Windows host script (Windows + pwsh only) ----------
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) win=1 ;; *) win=0 ;; esac
if [ "$win" = 1 ] && command -v pwsh >/dev/null 2>&1; then
  wrepos="$work/wrepos"; mkdir -p "$wrepos"
  WR="$wrepos/ai-devops"; git clone -q "$up" "$WR" 2>/dev/null; git -C "$WR" reset -q --hard "$A"
  mkdir -p "$wrepos/ai-devops-cand-stale"; touch -d '10 days ago' "$wrepos/ai-devops-cand-stale"
  git clone -q "$up" "$wrepos/ai-devops-rcand-wt" 2>/dev/null
  git -C "$wrepos/ai-devops-rcand-wt" worktree add -q --detach "$work/wlinked-wt" 2>/dev/null
  touch -d '10 days ago' "$wrepos/ai-devops-rcand-wt"
  wprof="$work/wprofile"; mkdir -p "$wprof/.local/bin"
  printf '# source-sha=%s\nexec "/x/bin/ai-task-gates" "$@"\n' "$A" > "$wprof/.local/bin/ai-task-gates"
  cat > "$work/fake-installer.ps1" <<'EOF'
param([string]$RepoPath, [string]$ExpectedHead)
git -C $RepoPath fetch -q origin
git -C $RepoPath merge -q --ff-only $ExpectedHead
Set-Content -LiteralPath (Join-Path $env:USERPROFILE '.local\bin\ai-task-gates') -Value @("# source-sha=$ExpectedHead", 'exec "/x/bin/ai-task-gates" "$@"')
'installer done'
exit 0
EOF
  state="$work/wstate"
  USERPROFILE="$(cygpath -w "$wprof")" pwsh -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$root/tools/fleet-sync/windows-host.ps1")" \
    -Target "$B" -RepoPath "$(cygpath -w "$WR")" -StateDir "$(cygpath -w "$state")" \
    -InstallerOverride "$(cygpath -w "$work/fake-installer.ps1")" >/dev/null 2>&1
  res="$(tr -d '\r' < "$state/${B:0:8}.result" 2>/dev/null)"
  expect "windows host result ok" has "$res" '^status=ok$'
  expect "windows host installed target" has "$res" "^installed=$B$"
  expect "windows host receipt matches" has "$res" "^receipt=$B$"
  expect "windows host doctor ran" has "$res" '^doctor=ok$'
  expect "windows host removed stale candidate" [ ! -e "$wrepos/ai-devops-cand-stale" ]
  expect "windows host kept clone with linked worktree" [ -d "$wrepos/ai-devops-rcand-wt/.git" ]
  expect "windows host removed its own candidate" [ -z "$(ls -d "$wrepos"/ai-devops-fleet-* 2>/dev/null)" ]
else
  skip "Windows host script needs Windows and pwsh"
fi

# #3546: the elevated (no desktop session) start must run copies from an admin-only folder.
wmi_block="$(sed -n '/No desktop session to run in/,/started=wmi/p' "$root/bin/ai-fleet-sync")"
expect "elevated start uses admin-only folder" has "$wmi_block" "ProgramFiles"

# A laptop on battery left the desktop task Queued until the stall limit (t16, 2026-12-20).
task_block="$(sed -n '/schtasks.exe \/Create/,/schtasks.exe \/Run/p' "$root/bin/ai-fleet-sync")"
expect "desktop task may start on battery" has "$task_block" "AllowStartIfOnBatteries"
expect "desktop task runs at normal priority" has "$task_block" "-Priority 4"
expect "elevated start rewrites the script path" has "$wmi_block" 'cmd = Join-Path ..p'

# ---------- #3548: a symlinked launcher still finds the checkout's fleet config ----------
mkdir -p "$work/linkbin"
if ln -s "$(cd "$root" && pwd)/bin/ai-fleet-sync" "$work/linkbin/ai-fleet-sync" 2>/dev/null && [ -L "$work/linkbin/ai-fleet-sync" ]; then
  out="$(AI_FLEET_SSH=false bash "$work/linkbin/ai-fleet-sync" --hosts nosuch --dry-run 2>&1)"
  if has "$out" 'no hosts in|fleet-hosts.tsv: No such'; then bad "symlinked launcher finds fleet config: $out"; else ok "symlinked launcher finds fleet config"; fi
else
  skip "symlinks unavailable"
fi

echo "test-ai-fleet-sync: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
