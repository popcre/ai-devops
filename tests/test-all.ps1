param(
  [switch]$WindowsPullRequest,
  [switch]$ExcludeReviewerSafety,
  # Ordinary pull-request Windows verification is divided into declared,
  # balanced sections that run on independent hosted machines (issue #210).
  # Without WindowsPullRequest, sections partition the complete Bash inventory
  # by measured Windows seconds, so each fits the 30-minute limit.
  # No-argument runs remain the complete serial backstop.
  [string]$Shard = '',
  # Issue #805: narrow this run to suites the change can break. Empty keeps
  # the complete inventory. A justified empty selection is a pass, not a gap.
  [string]$ChangedSince = ''
)

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$bash = if ($IsWindows) { 'C:\Program Files\Git\bin\bash.exe' } else { (Get-Command bash).Source }
$pwsh = (Get-Command pwsh).Source
$failures = 0
$timings = [System.Collections.Generic.List[object]]::new()
$sharedRuntimeLock = $env:AI_TEST_SHARED_RUNTIME_LOCK
$sharedRuntimeLockHeld = $false
if ($sharedRuntimeLock) {
  try {
    New-Item -ItemType Directory -Path $sharedRuntimeLock -ErrorAction Stop | Out-Null
    $sharedRuntimeLockHeld = $true
  } catch {
    if (Test-Path -LiteralPath $sharedRuntimeLock -PathType Container) {
      Write-Error "test-all.ps1: shared installed runtime is already in use: $sharedRuntimeLock"
      exit 3
    }
    Write-Error "test-all.ps1: shared-runtime lock cannot be created safely: $sharedRuntimeLock"
    exit 4
  }
  Remove-Item Env:AI_TEST_SHARED_RUNTIME_LOCK -ErrorAction SilentlyContinue
}

try {

if ($ExcludeReviewerSafety -and -not $WindowsPullRequest) {
  throw '-ExcludeReviewerSafety requires -WindowsPullRequest.'
}
if ($Shard -and $WindowsPullRequest -and -not $ExcludeReviewerSafety) {
  throw 'Windows -Shard requires -ExcludeReviewerSafety.'
}
$shardIndex = 0
$shardTotal = 0
if ($PSBoundParameters.ContainsKey('Shard')) {
  if ($Shard -notmatch '^([0-9]{1,9})/([0-9]{1,9})$') { throw "-Shard must be <i>/<n>, got $Shard." }
  $shardIndex = [int]$Matches[1]
  $shardTotal = [int]$Matches[2]
  if ($shardTotal -lt 1) { throw "-Shard count must be at least 1, got $shardTotal." }
  if ($shardIndex -lt 1 -or $shardIndex -gt $shardTotal) {
    throw "-Shard index $shardIndex is outside 1..$shardTotal."
  }
}

# Validate PowerShell ownership before starting any Bash or PowerShell suite.
$runPowerShell = $true
if ($Shard) {
  $manifestPath = if ($env:AI_CI_SUITE_MANIFEST) { $env:AI_CI_SUITE_MANIFEST }
                  else { Join-Path $root 'config/ci-suite-manifest.json' }
  if (-not (Test-Path -LiteralPath $manifestPath)) {
    throw "Windows suite manifest is missing: $manifestPath"
  }
  $owner = (Get-Content -Raw -LiteralPath $manifestPath -ErrorAction Stop |
    ConvertFrom-Json -ErrorAction Stop).windows_offline_powershell_shard
  if ($null -eq $owner -or [string]$owner -notmatch '^[0-9]{1,9}$') {
    throw 'Windows suite manifest does not declare a valid windows_offline_powershell_shard.'
  }
  $owner = [int]$owner
  if ($owner -lt 1 -or $owner -gt $shardTotal) {
    throw "windows_offline_powershell_shard $owner is outside 1..$shardTotal."
  }
  $runPowerShell = ($owner -eq $shardIndex)
}

$bashScope = if ($WindowsPullRequest) { 'WINDOWS-SENSITIVE' } else { 'COMPLETE' }
if ($Shard) { $bashScope = "$bashScope SECTION $shardIndex/$shardTotal" }
Write-Host "===== $bashScope OFFLINE BASH SUITE ====="
$started = Get-Date
$bashArgs = @((Join-Path $PSScriptRoot 'test-all.sh'))
if ($WindowsPullRequest) { $bashArgs += '--windows-offline' }
if ($ExcludeReviewerSafety) {
  if (-not $WindowsPullRequest) { throw '-ExcludeReviewerSafety requires -WindowsPullRequest.' }
  $bashArgs += '--exclude-reviewer-safety'
}
if ($ChangedSince) { $bashArgs += @('--changed-since', $ChangedSince) }
if ($Shard) { $bashArgs += @('--shard', $Shard) }
if ($Shard -and -not $WindowsPullRequest) { $bashArgs += '--windows-balanced' }
if ($Shard) {
  # Validate the complete selection before either language executes a suite.
  # The existing selector owns both dynamic inventory and declared PR coverage.
  $selectionProof = & $bash @bashArgs --list 2>&1
  if ($LASTEXITCODE -ne 0) {
    throw "Bash section selection is invalid: $($selectionProof -join [Environment]::NewLine)"
  }
}
& $bash @bashArgs
if ($LASTEXITCODE -ne 0) { $failures++ }
$elapsed = [int]((Get-Date) - $started).TotalSeconds
$timings.Add([pscustomobject]@{ Seconds = $elapsed; Suite = "test-all.sh ($($bashScope.ToLowerInvariant()) Bash suite)" })
Write-Host "----- BASH SUITE took ${elapsed}s -----"

if ($Shard -and -not $runPowerShell) {
    Write-Host "`nPOWERSHELL SUITES run in section $owner of $shardTotal; section $shardIndex skips them by declaration."
}

$tests = @()
if ($runPowerShell) {
  $tests = @(Get-ChildItem -LiteralPath $PSScriptRoot -File -Filter 'test-*.ps1' |
    Where-Object Name -ne 'test-all.ps1' | Sort-Object Name)
  # Suspended suites drop out before running (first used 2026-09-17).
  # Declared in the manifest next to the Bash suspension list; the file stays
  # for direct runs and returns when its entry is removed.
  $manifestPath = if ($env:AI_CI_SUITE_MANIFEST) { $env:AI_CI_SUITE_MANIFEST }
                  else { Join-Path $root 'config/ci-suite-manifest.json' }
  if (Test-Path -LiteralPath $manifestPath) {
    $manifest = Get-Content -Raw -LiteralPath $manifestPath -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if ($null -ne $manifest.suspended_powershell) {
      $suspended = @($manifest.suspended_powershell | ForEach-Object { [string]$_ })
      foreach ($name in $suspended) {
        if ($tests.Name -contains $name) {
          $tests = @($tests | Where-Object Name -ne $name)
          Write-Host "test-all.ps1: suspended suite skipped: $name"
        } else {
          Write-Warning "test-all.ps1: suspended_powershell names a suite not on disk: $name"
        }
      }
    }
  }

  # Issue #805: skip PowerShell when the change cannot touch it. Unknown or
  # shared surfaces keep the complete PowerShell inventory (fail-closed).
  if ($ChangedSince) {
    $changedPaths = @(& git -C $root diff --no-renames --name-only "$ChangedSince...HEAD" 2>$null)
    if ($LASTEXITCODE -ne 0) {
      throw "test-all.ps1: could not list changes since $ChangedSince"
    }
    $needsPowerShell = $false
    foreach ($path in $changedPaths) {
      if (-not $path) { continue }
      if ($path -match '(^|/)(README\.md|AGENTS\.md|bugs\.md|plan_.*\.md)$' -or
          $path -match '^HANDOFF\.d/' -or $path -match '^docs/' -or $path -match '^tests/verification/') {
        continue
      }
      # A Bash suite's own per-suite manifest file (#1001) can only affect the
      # Bash lane; a PowerShell suite's file and the shared global manifest
      # still force the full PowerShell run.
      if ($path -match '^config/ci-suites/[^/]+\.sh\.json$') { continue }
      if ($path -match '\.(ps1|psm1|psd1)$' -or
          $path -match '^bin/.*\.ps1$' -or
          $path -match '^tests/.*\.ps1$' -or
          $path -match '^tools/.*\.ps1$' -or
          $path -match '^config/' -or
          $path -match '^tools/lib/' -or
          $path -match '^tools/ci/' -or
          $path -match '^\.github/workflows/' -or
          $path -match '^tests/fixtures/' -or
          $path -eq 'tests/test-all.ps1' -or
          $path -eq 'tests/test-all.sh' -or
          $path -eq 'config/ci-suite-manifest.json') {
        $needsPowerShell = $true
        break
      }
      if ($path -notmatch '^(bin/[^/]+(\.cmd)?|tests/test-[^/]+\.sh|skills/|\.github/workflows/)') {
        $needsPowerShell = $true
        break
      }
    }
    if (-not $needsPowerShell) {
      Write-Host "test-all.ps1: no PowerShell-capable path changed since $ChangedSince; skipping PowerShell suites."
      $tests = @()
    }
  }
}
# Per-suite results (#3383), same file and format as tests/test-all.sh. Hidden
# from the suites so a nested runner cannot add its fixtures.
$resultsFile = $env:AI_SUITE_RESULTS_FILE
Remove-Item Env:AI_SUITE_RESULTS_FILE -ErrorAction SilentlyContinue
$platform = if ($IsWindows) { 'windows' } else { 'linux' }
foreach ($test in $tests) {
  Write-Host "`n===== POWERSHELL $($test.Name) ====="
  $started = Get-Date
  $result = 'success'
  try { & $pwsh -NoProfile -File $test.FullName; if ($LASTEXITCODE -ne 0) { $result = 'failure' } }
  catch { Write-Error $_; $result = 'failure' }
  if ($result -ne 'success') { $failures++ }
  if ($resultsFile) { Add-Content -LiteralPath $resultsFile -Value "$($test.Name)`t$platform`t$result" }
  $elapsed = [int]((Get-Date) - $started).TotalSeconds
  $timings.Add([pscustomobject]@{ Seconds = $elapsed; Suite = $test.Name })
  Write-Host "----- POWERSHELL $($test.Name) took ${elapsed}s -----"
}

Write-Host "`nWINDOWS SUITE TIMINGS slowest-first"
$timings | Sort-Object Seconds -Descending |
  ForEach-Object { Write-Host ("{0,6} {1}" -f $_.Seconds, $_.Suite) }

$bashSummaryScope = $bashScope.ToLowerInvariant()
if ($Shard) {
  Write-Host "`nOFFLINE WINDOWS SECTION SUMMARY section=$shardIndex of $shardTotal bash=1 powershell=$($tests.Count) failures=$failures"
}
Write-Host "`nOFFLINE COMPLETE SUMMARY bash=1 bash_scope=$bashSummaryScope powershell=$($tests.Count) failures=$failures"
if ($failures -ne 0) { exit 1 }
exit 0
} finally {
  if ($sharedRuntimeLockHeld) {
    Remove-Item -LiteralPath $sharedRuntimeLock -Force -ErrorAction SilentlyContinue
  }
}
