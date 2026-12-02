$ErrorActionPreference = 'Stop'

# Load the setup probe without running machine setup.
$setup = Join-Path (Split-Path -Parent $PSScriptRoot) 'bin/setup-machine.ps1'
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($setup, [ref]$null, [ref]$parseErrors)
if ($parseErrors) { throw "Could not parse Windows setup: ${parseErrors}" }
$probe = $ast.Find({
  param($node)
  $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
    $node.Name -eq 'Test-CodexSandboxWrite'
}, $true)
. ([scriptblock]::Create($probe.Extent.Text))

function Invoke-FakeCodex {
  $script:ProbeRan = $true
  if ($args -contains '--skip-git-repo-check') { throw 'The probe bypassed the Git requirement.' }
  if ($env:GIT_DIR -or $env:GIT_CONFIG_NOSYSTEM -ne '1') { throw 'The probe inherited caller Git state.' }
  $expectedGlobal = Join-Path (Join-Path (Get-Location).Path '.git') 'probe-global-config'
  if ($env:GIT_CONFIG_GLOBAL -ne $expectedGlobal) { throw "The probe leaked caller GIT_CONFIG_GLOBAL: $env:GIT_CONFIG_GLOBAL" }
  & git rev-parse --verify HEAD | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'The probe was missing its committed baseline.' }
  Set-Content -LiteralPath 'probe.txt' -Value 'OK'
}

$saved = @{}
foreach ($name in 'GIT_DIR', 'GIT_CONFIG_GLOBAL', 'GIT_CONFIG_NOSYSTEM') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
$env:GIT_DIR = 'caller-git-dir-for-test'
$env:GIT_CONFIG_GLOBAL = 'caller-global-config-for-test'
$env:GIT_CONFIG_NOSYSTEM = '0'
try {
  if (-not (Test-CodexSandboxWrite Invoke-FakeCodex)) { throw 'Codex write was not detected.' }
  if ($env:GIT_DIR -ne 'caller-git-dir-for-test' -or
      $env:GIT_CONFIG_GLOBAL -ne 'caller-global-config-for-test' -or
      $env:GIT_CONFIG_NOSYSTEM -ne '0') { throw 'The probe changed the caller Git environment.' }

  # A failed baseline commit (second setup step) must also skip Codex.
  $realGit = (Get-Command git -CommandType Application | Select-Object -First 1).Source
  function git { if ($args -contains 'commit') { $global:LASTEXITCODE = 1 } else { & $realGit @args } }
  $script:ProbeRan = $false
  $commitFailure = $null
  try { Test-CodexSandboxWrite Invoke-FakeCodex | Out-Null } catch { $commitFailure = $_.Exception.Message }
  if ($commitFailure -notlike '*scratch Git baseline*Codex was not tested*' -or $script:ProbeRan) {
    throw 'A failed baseline commit must stop before the Codex call.'
  }

  function git { $global:LASTEXITCODE = 1 }
  $script:ProbeRan = $false
  $fixtureFailure = $null
  try {
    Test-CodexSandboxWrite Invoke-FakeCodex | Out-Null
  } catch {
    $fixtureFailure = $_.Exception.Message
  }
  if ($fixtureFailure -notlike '*initialize the scratch Git repository*Codex was not tested*' -or $script:ProbeRan) {
    throw 'Invalid scratch setup must stop before the Codex call and explain what was skipped.'
  }
} finally {
  foreach ($name in $saved.Keys) {
    [Environment]::SetEnvironmentVariable($name, ($saved[$name] ?? [NullString]::Value), 'Process')
  }
}
Write-Host 'PASS: Windows Codex probe uses an isolated committed baseline and skips invalid setup.'
