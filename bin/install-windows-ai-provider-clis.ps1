<#
.SYNOPSIS
Installs the official Windows Google Antigravity CLI (agy), used by
bin/ai-antigravity for Antigravity + Gemini reviews and second opinions.

Authentication deliberately remains interactive. The installer only puts the
program on this computer; it opens its own login on first use.

Qwen, Grok, Kimi and StepFun were retired as reviewers by owner ruling
2026-12-08 and are no longer installed here. A provider that
config/provider-cli-versions.json pins must report a satisfying version, or
the run reports STALE (test mode) or fails (install mode); nothing is
silently accepted (issue #251).
#>
[CmdletBinding()]
param(
  [switch]$TestOnly,
  [ValidateSet('antigravity')]
  [Alias('Provider')]
  [string[]]$SelectedProvider = @('antigravity')
)

$ErrorActionPreference = 'Stop'
$results = [Collections.Generic.List[object]]::new()

function Result([string]$Name, [string]$Status, [string]$Detail) {
  $results.Add([pscustomobject]@{ Provider=$Name; Status=$Status; Detail=$Detail })
}

function Get-RequiredProviderVersion {
  param([Parameter(Mandatory)][string]$Provider)
  $policyPath = if ($env:AI_PROVIDER_VERSIONS_FILE) { $env:AI_PROVIDER_VERSIONS_FILE }
                else { Join-Path $PSScriptRoot '..\config\provider-cli-versions.json' }
  if (-not (Test-Path -LiteralPath $policyPath -PathType Leaf)) {
    throw "Provider version policy not found: $policyPath"
  }
  $policy = Get-Content -Raw -LiteralPath $policyPath | ConvertFrom-Json
  if ($policy.schema_version -ne 1 -or -not $policy.providers) {
    throw "Malformed provider version policy: $policyPath"
  }
  $entry = $policy.providers.$Provider
  if ($null -eq $entry) { throw "Unknown provider '$Provider' in $policyPath" }
  return $entry.supported_version
}

function Test-ProviderVersionSatisfied {
  # Mirrors bin/ai-provider-version satisfies: "exact" (default) needs the same
  # version; "minimum" accepts that version or newer within the same major, compared numerically per
  # part (issue #686).
  param([Parameter(Mandatory)][string]$Provider, [AllowNull()][AllowEmptyString()][string]$Version)
  $required = Get-RequiredProviderVersion -Provider $Provider
  if (-not $required) { return $true }
  if ([string]::IsNullOrEmpty($Version) -or $Version -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$') { return $false }
  $policyPath = if ($env:AI_PROVIDER_VERSIONS_FILE) { $env:AI_PROVIDER_VERSIONS_FILE }
                else { Join-Path $PSScriptRoot '..\config\provider-cli-versions.json' }
  $mode = (Get-Content -Raw -LiteralPath $policyPath | ConvertFrom-Json).providers.$Provider.version_match
  if (-not $mode) { $mode = 'exact' }
  if ($mode -eq 'exact') { return $Version -eq $required }
  if ($mode -ne 'minimum') { throw "Unknown version_match '$mode' for $Provider" }
  # Same major version only: a new major release needs its own qualification.
  return (([version]$Version).Major -eq ([version]$required).Major) -and (([version]$Version) -ge ([version]$required))
}

function Get-ReportedProviderVersion {
  param([Parameter(Mandatory)][string]$Path)
  try { $raw = & $Path --version 2>&1 | Select-Object -First 1 } catch { return $null }
  if (-not $raw) { return $null }
  # [0-9], not \d: .NET's \d also matches non-ASCII digits, while the Unix
  # reader (bin/ai-provider-version) is ASCII-only. Both must accept and reject
  # exactly the same banner -- tests/fixtures/version-banners.tsv proves it.
  $m = [regex]::Match([string]$raw, '([0-9]+\.[0-9]+\.[0-9]+)')
  if ($m.Success) { return $m.Groups[1].Value }
  return $null
}

function Invoke-PinnedProviderInstaller {
  param([Parameter(Mandatory)]$Provider)
  $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd([IO.Path]::DirectorySeparatorChar)
  $tempDir = Join-Path $tempRoot ("ai-devops-provider-{0}" -f [Guid]::NewGuid().ToString('N'))
  $installerFile = Join-Path $tempDir 'install.ps1'
  try {
    [void](New-Item -ItemType Directory -Path $tempDir)
    $currentSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    & icacls.exe $tempDir '/inheritance:r' "/grant:r" "*${currentSid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not protect temporary installer directory: $tempDir" }
    Invoke-WebRequest -UseBasicParsing -Uri $Provider.InstallUri -OutFile $installerFile
    $actualHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $installerFile).Hash.ToLowerInvariant()
    if ($actualHash -ne $Provider.InstallerSha256) {
      throw "$($Provider.Name) installer integrity changed. Expected $($Provider.InstallerSha256), received $actualHash. Review and update the repository-owned pin before installing."
    }
    $engine = (Get-Process -Id $PID).Path
    & $engine -NoProfile -ExecutionPolicy Bypass -File $installerFile
    if ($LASTEXITCODE -ne 0) { throw "$($Provider.Name) installer exited with status $LASTEXITCODE." }
  } finally {
    $resolvedTemp = [IO.Path]::GetFullPath($tempDir)
    if ($resolvedTemp.StartsWith("$tempRoot$([IO.Path]::DirectorySeparatorChar)", [StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $resolvedTemp)) {
      Remove-Item -LiteralPath $resolvedTemp -Recurse -Force
    }
  }
}

$providerCatalog = @(
  [pscustomobject]@{
    Name = 'Google Antigravity CLI'
    Id = 'antigravity'
    Command = 'agy'
    InstallUri = 'https://antigravity.google/cli/install.ps1'
    InstallerSha256 = '51c2cb4fada22ce0228da71b9506370383d6544bfebcec85fe7616a52b805344'
    ExpectedPath = (Join-Path $env:LOCALAPPDATA 'agy\bin\agy.exe')
  }
)

foreach ($providerDefinition in $providerCatalog) {
  if ($providerDefinition.Id -notin $SelectedProvider) { continue }
  $provider = $providerDefinition
  $required = Get-RequiredProviderVersion -Provider $provider.Id
  $command = Get-Command $provider.Command -ErrorAction SilentlyContinue
  $present = [bool]$command -or (Test-Path -LiteralPath $provider.ExpectedPath)
  if ($TestOnly) {
    $probe = if ($command) { $command.Source } else { $provider.ExpectedPath }
    $status = if (-not $present) { 'MISSING' } else { 'OK' }
    $detail = $probe
    if ($present -and $required) {
      $have = Get-ReportedProviderVersion -Path $probe
      if (-not (Test-ProviderVersionSatisfied -Provider $provider.Id -Version $have)) { $status = 'STALE'; $detail = "$probe reports '$have', policy requires $required" }
      else { $detail = "$probe ($have; policy $required)" }
    }
    Result $provider.Name $status $detail
    continue
  }

  if (-not $present) {
    Write-Host "Installing $($provider.Name) from its official installer..."
    Invoke-PinnedProviderInstaller -Provider $provider
  }
  $command = Get-Command $provider.Command -ErrorAction SilentlyContinue
  if (-not $command -and -not (Test-Path -LiteralPath $provider.ExpectedPath)) {
    throw "$($provider.Name) installation finished but neither '$($provider.Command)' nor '$($provider.ExpectedPath)' is available. Open a new PowerShell window and rerun the bootstrap."
  }
  $resolved = if ($command) { $command.Source } else { $provider.ExpectedPath }
  if ($required) {
    $have = Get-ReportedProviderVersion -Path $resolved
    if (-not (Test-ProviderVersionSatisfied -Provider $provider.Id -Version $have)) {
      throw "$($provider.Name) reports '$have'; this repository's policy requires $required."
    }
  }
  Result $provider.Name 'APPLIED' $resolved
}

$results | Format-Table -AutoSize | Out-Host
if ($results.Status -contains 'MISSING' -or $results.Status -contains 'STALE') { exit 2 }
exit 0
