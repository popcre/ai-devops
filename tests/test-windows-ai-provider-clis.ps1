$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$installer = Join-Path $root 'bin\install-windows-ai-provider-clis.ps1'
$bootstrap = Join-Path $root 'bin\bootstrap-windows-dev.ps1'

function Assert([bool]$Condition, [string]$Message) {
  if (-not $Condition) { throw "TEST FAILED: $Message" }
}

Assert (Test-Path -LiteralPath $installer) 'Windows provider CLI installer is missing'
foreach ($script in @($installer, $bootstrap)) {
  $tokens = $null; $errors = $null
  [void][Management.Automation.Language.Parser]::ParseFile($script, [ref]$tokens, [ref]$errors)
  Assert ($errors.Count -eq 0) "$script has PowerShell parse errors: $($errors.Message -join '; ')"
}

$installerText = Get-Content -Raw $installer
Assert ($installerText -match 'https://antigravity\.google/cli/install\.ps1') 'must use the official Antigravity installer'
Assert ($installerText -match 'TestOnly') 'must support a non-installing verification path'
Assert ($installerText -match "ValidateSet\('antigravity'\)") 'must support a provider-scoped installation'
Assert ($installerText -match 'InstallerSha256') 'provider installers must carry repository-owned SHA-256 pins'
Assert ($installerText -match 'Get-FileHash -Algorithm SHA256') 'downloaded provider installers must be hash-verified before execution'
Assert ($installerText -match '\*\$\{currentSid\}:\(OI\)\(CI\)F') 'temporary installer ACL must pass the current account as a literal SID'
Assert ($installerText -notmatch 'Invoke-Expression') 'downloaded provider installers must never execute directly from text'
Assert ($installerText -notmatch 'auth\.json') 'the installer must never touch provider credentials'
# Owner ruling 2026-12-08: Qwen, Grok, Kimi and StepFun are retired reviewers.
Assert ($installerText -notmatch '(?i)x\.ai/cli|kimi\.com|qwen-code-assets|stepcode') 'retired provider CLIs must not be installed'

# --- version policy (issue #251 / #686) ------------------------------------
$policyPath = Join-Path $root 'config\provider-cli-versions.json'
Assert (Test-Path -LiteralPath $policyPath) 'provider version policy is missing'
$policy = Get-Content -Raw -LiteralPath $policyPath | ConvertFrom-Json
Assert ($policy.schema_version -eq 1) 'provider version policy has an unexpected schema_version'
Assert ($policy.providers.antigravity.command -eq 'agy') 'the policy must name the Antigravity command'
foreach ($retired in @('grok', 'kimi', 'qwen', 'stepfun', 'gemini')) {
  Assert ($null -eq $policy.providers.$retired) "retired provider $retired must not stay in the policy"
}
$policyText = Get-Content -Raw -LiteralPath $policyPath
Assert ($policyText -notmatch '(?i)"(token|api[_-]?key|password|secret)"') 'the version policy must stay secret-free'
Assert ($installerText -match 'STALE') 'installer must report a wrong-version provider as stale, not as installed'
Assert ($installerText -match "contains 'MISSING' -or .*contains 'STALE'") 'a stale provider must fail the verification exit code, like a missing one'

$ast = [Management.Automation.Language.Parser]::ParseFile($installer, [ref]$null, [ref]$null)
foreach ($fn in @('Get-RequiredProviderVersion', 'Test-ProviderVersionSatisfied', 'Get-ReportedProviderVersion')) {
  $fnAst = $ast.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $fn }, $true)
  Assert ($null -ne $fnAst) "could not load $fn"
  Invoke-Expression ($fnAst.Extent.Text.Replace('$PSScriptRoot', "'$($root.Replace("'", "''"))\bin'"))
}

$versionFixture = Join-Path ([IO.Path]::GetTempPath()) ("ai-devops-version-{0}" -f [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $versionFixture)
$savedPolicyEnv = $env:AI_PROVIDER_VERSIONS_FILE
try {
  $env:AI_PROVIDER_VERSIONS_FILE = $policyPath
  Assert ($null -eq (Get-RequiredProviderVersion -Provider 'antigravity')) 'Antigravity is unpinned'
  Assert (Test-ProviderVersionSatisfied -Provider antigravity -Version '') 'an unpinned provider is always satisfied'
  $threw = $false
  try { Get-RequiredProviderVersion -Provider 'not-a-provider' } catch { $threw = $true }
  Assert $threw 'an unknown provider must fail closed'

  # A pinned fixture policy exercises the floor and exact modes.
  $fixturePolicy = Join-Path $versionFixture 'policy.json'
  Set-Content -LiteralPath $fixturePolicy -Value '{"schema_version":1,"providers":{"floor":{"command":"x","supported_version":"1.0.13","version_match":"minimum"},"exact":{"command":"y","supported_version":"2.1.0"}}}'
  $env:AI_PROVIDER_VERSIONS_FILE = $fixturePolicy
  foreach ($v in @('1.0.13', '1.0.100', '1.99.0')) { Assert (Test-ProviderVersionSatisfied -Provider floor -Version $v) "$v must satisfy the floor" }
  foreach ($v in @('1.0.9', '2.0.0', '0.9.99', '', 'garbage')) { Assert (-not (Test-ProviderVersionSatisfied -Provider floor -Version $v)) "'$v' must not satisfy the floor" }
  Assert (Test-ProviderVersionSatisfied -Provider exact -Version '2.1.0') 'the exact version must satisfy an exact pin'
  Assert (-not (Test-ProviderVersionSatisfied -Provider exact -Version '2.1.1')) 'another version must not satisfy an exact pin'

  $bad = Join-Path $versionFixture 'malformed.json'
  Set-Content -LiteralPath $bad -Value '{"schema_version":99}'
  $env:AI_PROVIDER_VERSIONS_FILE = $bad
  $threw = $false
  try { Get-RequiredProviderVersion -Provider 'antigravity' } catch { $threw = $true }
  Assert $threw 'a malformed policy must fail closed, never default to "any version"'
  $env:AI_PROVIDER_VERSIONS_FILE = Join-Path $versionFixture 'absent.json'
  $threw = $false
  try { Get-RequiredProviderVersion -Provider 'antigravity' } catch { $threw = $true }
  Assert $threw 'a missing policy must fail closed'

  $fake = Join-Path $versionFixture 'tool.cmd'
  Set-Content -LiteralPath $fake -Value '@echo tool 1.0.5 (fake) [stable]'
  Assert ((Get-ReportedProviderVersion -Path $fake) -eq '1.0.5') 'could not read a version out of the provider banner'
  $mute = Join-Path $versionFixture 'mute.cmd'
  Set-Content -LiteralPath $mute -Value '@exit /b 0'
  Assert ($null -eq (Get-ReportedProviderVersion -Path $mute)) 'a provider that reports no version must not pass as qualified'
} finally {
  $env:AI_PROVIDER_VERSIONS_FILE = $savedPolicyEnv
  if (Test-Path -LiteralPath $versionFixture) { Remove-Item -LiteralPath $versionFixture -Recurse -Force }
}

# --- the Windows reader agrees with the Unix one, banner for banner --------
$bannerFixture = Join-Path $root 'tests/fixtures/version-banners.tsv'
Assert (Test-Path -LiteralPath $bannerFixture) 'the shared version-banner fixture must exist'
foreach ($line in Get-Content -LiteralPath $bannerFixture) {
  if (-not $line -or $line.StartsWith('#')) { continue }
  $parts = $line -split "`t", 2
  $banner = $parts[0]
  $expected = if ($parts.Count -gt 1) { $parts[1] } else { '' }
  $m = [regex]::Match($banner, '([0-9]+\.[0-9]+\.[0-9]+)')
  $got = if ($m.Success) { $m.Groups[1].Value } else { '' }
  Assert ($got -eq $expected) ("the Windows version reader parsed '$banner' as '$got', expected '$expected'")
}

$bootstrapText = Get-Content -Raw $bootstrap
Assert ($bootstrapText -match 'install-windows-ai-provider-clis\.ps1') 'bootstrap must run the provider installer'
Write-Host 'PASS: Windows provider CLI (Antigravity) setup wiring is valid.'
