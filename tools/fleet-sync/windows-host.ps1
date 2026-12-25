# One Windows host's half of bin/ai-fleet-sync.
#
# bin/ai-fleet-sync starts this as a one-time interactive scheduled task
# (schtasks /IT /RL LIMITED) in the signed-in user's desktop session, never in
# the SSH session: SSH logons run elevated, and an elevated process cannot
# traverse a user-created junction such as C:\Users\<u>\.codex -> D:\ai-data\codex
# ("The path cannot be traversed because it contains an untrusted mount point",
# edge-dev 2026-12-14).
#
# Writes <StateDir>\<sha8>.log and, last, <StateDir>\<sha8>.result (key=value
# lines; status=ok|fail). The orchestrator waits for the result file.
param(
    [Parameter(Mandatory = $true)][string]$Target,
    [Parameter(Mandatory = $true)][string]$RepoPath,
    [Parameter(Mandatory = $true)][string]$StateDir,
    [int]$KeepDays = 7,
    [int]$TimeoutMinutes = 0,
    # Tests only: run this script instead of the candidate's installer.
    [string]$InstallerOverride = ''
)
$ErrorActionPreference = 'Continue'
if ($Target -notmatch '^[0-9a-f]{40}$') { throw "Target must be a full SHA: $Target" }
$t8 = $Target.Substring(0, 8)
New-Item -ItemType Directory -Force -Path $StateDir | Out-Null
$log = Join-Path $StateDir "$t8.log"
$res = Join-Path $StateDir "$t8.result"
$tmp = "$res.tmp"
if ($TimeoutMinutes -gt 0) {
    # Keep the deadline on the host even if the controller disconnects.
    $worker = Start-Process pwsh -NoNewWindow -PassThru -ErrorAction Stop -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"",
        '-Target', $Target, '-RepoPath', "`"$RepoPath`"", '-StateDir', "`"$StateDir`"", '-KeepDays', $KeepDays
    )
    $timer = [Diagnostics.Stopwatch]::StartNew()
    while (-not $worker.WaitForExit(1000)) {
        if ($timer.Elapsed.TotalMinutes -ge $TimeoutMinutes -or (Test-Path -LiteralPath (Join-Path $StateDir 'cancel'))) {
            $worker.Kill($true)
            $worker.WaitForExit()
            exit 1
        }
    }
    exit $worker.ExitCode
}
Remove-Item -LiteralPath $res -ErrorAction SilentlyContinue
Set-Content -LiteralPath $tmp -Value @() -Encoding utf8

function Write-Log([string]$Message) { Add-Content -LiteralPath $log -Value $Message -Encoding utf8 }
function Add-Note([string]$Key, [string]$Value) { Add-Content -LiteralPath $tmp -Value "$Key=$Value" -Encoding utf8 }
function Complete-Run([string]$Status, [string]$Reason = '') {
    Add-Note 'status' $Status
    if ($Reason) { Add-Note 'reason' ($Reason -replace '[\r\n]+', ' ') }
    Move-Item -Force -LiteralPath $tmp -Destination $res
    exit 0
}
function Invoke-Git {
    $out = & git @args 2>&1 | Out-String
    Write-Log $out.TrimEnd()
    return $LASTEXITCODE
}
function Get-GitText { (& git @args 2>$null | Out-String).Trim() }
function Get-FullPathKey([string]$Path) {
    try { return [IO.Path]::GetFullPath($Path.Replace('/', '\')).TrimEnd('\').ToLowerInvariant() } catch { return '' }
}
function Get-GitBash {
    $git = (Get-Command git.exe -ErrorAction SilentlyContinue).Source
    $candidates = @()
    if ($git) { $candidates += (Join-Path (Split-Path (Split-Path $git -Parent) -Parent) 'bin\bash.exe') }
    $candidates += "$env:ProgramFiles\Git\bin\bash.exe", "$env:LOCALAPPDATA\Programs\Git\bin\bash.exe"
    foreach ($c in $candidates) { if ($c -and (Test-Path -LiteralPath $c -PathType Leaf)) { return $c } }
    return $null
}
function Get-ReceiptSha {
    $launcher = Join-Path $env:USERPROFILE '.local\bin\ai-task-gates'
    $m = Select-String -LiteralPath $launcher -Pattern 'source-sha=([0-9a-f]{40})' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($m) { return $m.Matches[0].Groups[1].Value }
    return ''
}

# Remove stale candidate folders next to the installed checkout: older than
# KeepDays and not a registered worktree. A standalone clone with local-only
# commits or uncommitted files is kept, never deleted.
function Remove-StaleCandidates {
    $parent = Split-Path $RepoPath -Parent
    if ((Invoke-Git -C $RepoPath worktree prune) -ne 0) { return }
    $registered = @{}
    $lines = & git -C $RepoPath worktree list --porcelain 2>$null
    if ($LASTEXITCODE -ne 0) { return }
    foreach ($line in $lines) {
        if ($line -like 'worktree *') { $registered[(Get-FullPathKey $line.Substring(9))] = $true }
    }
    $self = Get-FullPathKey $RepoPath
    $cutoff = (Get-Date).AddDays(-$KeepDays)
    $removed = 0; $kept = 0
    $dirs = Get-ChildItem -LiteralPath $parent -Directory -Force -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -like 'ai-devops-cand*' -or $_.Name -like 'ai-devops-rcand*' -or
        $_.Name -like 'ai-devops-rev-*' -or $_.Name -like 'ai-devops-fleet-*'
    }
    foreach ($d in $dirs) {
        $key = Get-FullPathKey $d.FullName
        if ($key -eq $self -or $registered.ContainsKey($key)) { continue }
        if ($d.LastWriteTime -gt $cutoff) { continue }
        $dotGit = Join-Path $d.FullName '.git'
        if ($d.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        if (Test-Path -LiteralPath $dotGit -PathType Container) {
            $dirty = & git -C $d.FullName --git-dir=.git status --porcelain --ignored --untracked-files=all --ignore-submodules=none
            if ($LASTEXITCODE -ne 0 -or $dirty) { $kept++; continue }
            $commits = & git -C $d.FullName --git-dir=.git rev-list -1 HEAD --all --not --remotes
            if ($LASTEXITCODE -ne 0 -or $commits) { $kept++; continue }
            # Linked worktrees keep their index and refs in this clone's .git.
            $worktrees = Join-Path $dotGit 'worktrees'
            try {
                if ((Test-Path -LiteralPath $worktrees -ErrorAction Stop) -and
                    (Get-ChildItem -LiteralPath $worktrees -Force -ErrorAction Stop)) { $kept++; continue }
            } catch { $kept++; continue }
        } else {
            try { [IO.Directory]::Delete($d.FullName); $removed++ } catch { $kept++ }
            continue
        }
        Remove-Item -LiteralPath $d.FullName -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $d.FullName) { $kept++ } else { $removed++; Write-Log "removed stale candidate $($d.FullName)" }
    }
    Add-Note 'cleanup_removed' $removed
    Add-Note 'cleanup_kept' $kept
}

Write-Log "== $((Get-Date).ToUniversalTime().ToString('o')) fleet sync to $Target in $RepoPath"
if ((Invoke-Git -C $RepoPath fetch -q origin) -ne 0) { Complete-Run 'fail' "git fetch failed in $RepoPath" }
& git -C $RepoPath merge-base --is-ancestor $Target origin/main 2>$null
if ($LASTEXITCODE -ne 0) { Complete-Run 'fail' "target $t8 is not in origin/main" }
Remove-StaleCandidates

$rc = 0
$current = Get-GitText -C $RepoPath rev-parse HEAD
if ($current -eq $Target -and (Get-ReceiptSha) -eq $Target) {
    Add-Note 'install' 'already-at-target'
} else {
    $cand = Join-Path (Split-Path $RepoPath -Parent) "ai-devops-fleet-$t8-$PID"
    if ((Invoke-Git -C $RepoPath worktree add -q --detach $cand $Target) -ne 0) { Complete-Run 'fail' "could not add candidate worktree $cand" }
    $installer = if ($InstallerOverride) { $InstallerOverride } else { Join-Path $cand 'bin\install-ai-devops-windows.ps1' }
    & pwsh -NoProfile -ExecutionPolicy Bypass -File $installer -RepoPath $RepoPath -ExpectedHead $Target *>> $log
    $rc = $LASTEXITCODE
    Add-Note 'install_rc' $rc
    if ((Invoke-Git -C $RepoPath worktree remove --force $cand) -ne 0) {
        Remove-Item -LiteralPath $cand -Recurse -Force -ErrorAction SilentlyContinue
        Invoke-Git -C $RepoPath worktree prune | Out-Null
    }
    Add-Note 'install' 'ran'
}

$installed = Get-GitText -C $RepoPath rev-parse HEAD
$receipt = Get-ReceiptSha
Add-Note 'installed' $installed
Add-Note 'receipt' $receipt

$bash = Get-GitBash
$unhealthy = 'Git Bash not found'
if ($bash) {
    $posix = '/' + $RepoPath.Substring(0, 1).ToLowerInvariant() + ($RepoPath.Substring(2) -replace '\\', '/')
    # Same check as health() in linux-host.sh.
    $health = @'
PATH="$(cygpath -u "$USERPROFILE")/.local/bin:$PATH"
root="$(timeout 60 ai-devops root)" && [ "$root" -ef "$1" ] || { echo "unhealthy=ai-devops root"; exit 1; }
state="$(mktemp -d)" || { echo "unhealthy=temporary folder"; exit 1; }
AI_GH_STATE_DIR="$state" AI_GH_QUOTA_PROBE_SECONDS=off timeout 60 ai-gh --version; rc=$?
rm -rf -- "$state"
[ "$rc" = 0 ] || { echo "unhealthy=ai-gh"; exit 1; }
timeout 60 ai-codex --help || { echo "unhealthy=ai-codex --help"; exit 1; }
echo "unhealthy=none"
'@ -replace "`r", ''
    $healthOut = & $bash -lc $health fleet-sync $posix 2>&1 | Out-String
    Write-Log $healthOut.TrimEnd()
    $unhealthy = if ($healthOut -match '(?m)^unhealthy=(.+?)\r?$') { $Matches[1] } else { 'no answer' }
    & $bash -lc 'cd "$1" && bin/ai-second-opinion deepseek doctor --route deepseek-openrouter --live' fleet-sync $posix *>> $log
    Add-Note 'doctor' $(if ($LASTEXITCODE -eq 0) { 'ok' } else { 'fail' })
    & $bash -lc 'cd "$1" && bin/ai-memory-sync sync-if-stale' fleet-sync $posix *>> $log
    Add-Note 'memsync' $(if ($LASTEXITCODE -eq 0) { 'ok' } else { 'fail' })
} else {
    Add-Note 'doctor' 'fail'
    Add-Note 'memsync' 'fail'
    Write-Log 'Git Bash not found: cannot run the DeepSeek doctor or memory sync.'
}

Add-Note 'health' $(if ($unhealthy -eq 'none') { 'ok' } else { 'fail' })

if ($rc -ne 0) {
    $last = Select-String -LiteralPath $log -Pattern 'STOP|FAIL|Exception|error' | Select-Object -Last 1
    Complete-Run 'fail' ("installer exited $rc" + $(if ($last) { ': ' + $last.Line.Trim().Substring(0, [Math]::Min(200, $last.Line.Trim().Length)) } else { '' }))
}
if ($installed -ne $Target) { Complete-Run 'fail' "installed checkout is at $($installed.Substring(0, [Math]::Min(8, $installed.Length))), not $t8" }
if ($receipt -ne $Target) { Complete-Run 'fail' "launcher receipt names $receipt, not $t8" }
if ($unhealthy -ne 'none') { Complete-Run 'fail' "health check failed: $unhealthy" }
Complete-Run 'ok'
