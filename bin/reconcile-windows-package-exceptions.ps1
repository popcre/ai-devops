<# Reconcile Windows developer CLIs that are not available as WinGet packages. #>
[CmdletBinding()]
param([switch]$TestOnly)

$ErrorActionPreference = 'Stop'
$results = [Collections.Generic.List[object]]::new()
function Result($Name, $Status, $Detail) {
  $results.Add([pscustomobject]@{ Package=$Name; Status=$Status; Detail=$Detail })
}
function Refresh-Path {
  $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' +
    [Environment]::GetEnvironmentVariable('Path','User') + ';' +
    (Join-Path $HOME 'scoop\shims')
}

Refresh-Path
if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
  throw 'npm is unavailable. The WinGet configuration must install Node.js first.'
}

# npm global CLIs live in the npm prefix (normally %APPDATA%\npm). The Node.js
# installer usually adds it to PATH, but not always; add it to the user PATH.
$npmBin = (& npm.cmd prefix --global | Out-String).Trim()
if ($npmBin) {
  $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
  if ($TestOnly) {
    if (-not (($userPath -split ';') -contains $npmBin) -and
        -not (([Environment]::GetEnvironmentVariable('Path','Machine') -split ';') -contains $npmBin)) {
      Result 'npm global bin on PATH' 'MISSING' $npmBin
    }
  } elseif (-not (($userPath -split ';') -contains $npmBin)) {
    [Environment]::SetEnvironmentVariable('Path', ((([string]$userPath).TrimEnd(';'), $npmBin) -join ';').TrimStart(';'), 'User')
    Refresh-Path
  }
}

foreach ($package in @(
  @{ Name='Vercel CLI'; Npm='vercel@54.15.1'; Command='vercel' },
  @{ Name='Trigger.dev CLI'; Npm='trigger.dev@4.4.6'; Command='trigger.dev' },
  @{ Name='Railway CLI'; Npm='@railway/cli@5.43.1'; Command='railway' },
  @{ Name='Codex CLI'; Npm='@openai/codex@latest'; Command='codex' }
)) {
  if ($TestOnly) {
    $present = [bool](Get-Command $package.Command -ErrorAction SilentlyContinue)
    Result $package.Name $(if($present){'OK'}else{'MISSING'}) $package.Command
    continue
  }
  & npm.cmd install --global $package.Npm
  if ($LASTEXITCODE -ne 0) { throw "$($package.Name) npm reconciliation failed." }
  Refresh-Path
  Result $package.Name 'APPLIED' $package.Npm
}

# Codex CLI comes from npm, not WinGet: @latest so every bootstrap run updates
# it. Only after the npm copy is installed, remove a WinGet copy so a failed
# npm install never leaves the PC without Codex.
if (-not $TestOnly -and (Get-Command codex.cmd -ErrorAction SilentlyContinue)) {
  $wingetCodex = @(winget list --id OpenAI.Codex -e --disable-interactivity 2>$null) -match 'OpenAI\.Codex'
  if ($wingetCodex) {
    winget uninstall --id OpenAI.Codex -e --disable-interactivity
    if ($LASTEXITCODE -ne 0) { Write-Warning 'Could not remove the WinGet Codex CLI package (close running codex sessions and rerun).' }
    Refresh-Path
  }
}

if ($TestOnly) {
  $present = [bool](Get-Command supabase -ErrorAction SilentlyContinue)
  Result 'Supabase CLI' $(if($present){'OK'}else{'MISSING'}) 'scoop:supabase'
} else {
  if (-not (Get-Command scoop -ErrorAction SilentlyContinue)) {
    $installer = Join-Path $env:TEMP 'install-scoop-ai-devops.ps1'
    Invoke-WebRequest -UseBasicParsing -Uri 'https://get.scoop.sh' -OutFile $installer
    try { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -RunAsAdmin }
    finally { Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue }
    if ($LASTEXITCODE -ne 0) { throw 'Official Scoop bootstrap failed.' }
    Refresh-Path
  }
  if (-not (Get-Command scoop -ErrorAction SilentlyContinue)) {
    throw 'Scoop was installed but is not visible in this session; open a new terminal and rerun.'
  }
  $buckets = (& scoop bucket list | Out-String)
  if ($buckets -notmatch '(?m)^supabase\s') {
    & scoop bucket add supabase https://github.com/supabase/scoop-bucket.git
    if ($LASTEXITCODE -ne 0) { throw 'Adding the official Supabase Scoop bucket failed.' }
  }
  $installed = (& scoop list supabase 2>$null | Out-String)
  if ($installed -match '(?m)^supabase\s') { & scoop update supabase }
  else { & scoop install supabase }
  if ($LASTEXITCODE -ne 0) { throw 'Supabase CLI reconciliation failed.' }
  Result 'Supabase CLI' 'APPLIED' 'scoop:supabase'
}

$results | Format-Table -AutoSize | Out-Host
if ($results.Status -contains 'MISSING') { exit 2 }
exit 0
