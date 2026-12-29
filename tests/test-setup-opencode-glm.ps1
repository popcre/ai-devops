$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# Run the installer functions without installing providers or changing real tasks.
$path = Join-Path (Split-Path -Parent $PSScriptRoot) 'bin/setup-opencode-glm.ps1'
$parseErrors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$parseErrors)
if ($parseErrors) { throw ($parseErrors -join "`n") }
foreach ($name in 'Test-GlmScriptContent', 'Update-GlmServiceScript') {
  $definition = $ast.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name }, $true)
  . ([scriptblock]::Create($definition.Extent.Text))
}

function Assert($Condition, $Message) { if (-not $Condition) { throw "FAIL: $Message" } }
function Get-ScheduledTask { [pscustomobject]@{ State = 'Running' } }
function Stop-ScheduledTask { $script:events.Add('stop') }
function Start-ScheduledTask {
  $script:events.Add('start')
  $script:restartedLauncher = [IO.File]::ReadAllText($LaunchSh)
}
function Wait-PortFree { return $true }
function Test-GlmServerHealthy { return $true }
function Test-GlmCredentialCurrent { return $script:credentialCurrent }
function Invoke-GlmLauncherSmokeTest {
  $script:events.Add('smoke')
  $script:testedLauncher = [IO.File]::ReadAllText($LaunchSh)
  if ($script:failSmoke) { throw 'fixture smoke failure' }
}
function Start-Sleep {
  param([int]$Milliseconds)
  $script:events.Add('retry')
  $script:lock.Dispose()
}

$temp = Join-Path ([IO.Path]::GetTempPath()) ('glm-service-test-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $temp | Out-Null
$wrapper = Join-Path $temp 'opencode-glm-service'
$LaunchSh = Join-Path $temp 'opencode-glm-launch'
$launchContent = 'old launcher'
$credentialCurrent = $true
$events = [Collections.Generic.List[string]]::new()
$failSmoke = $false
$Port = 4096
$taskName = 'AiDevOps-OpenCodeGlm'
$lock = $null
try {
  [IO.File]::WriteAllText($LaunchSh, $launchContent)
  [IO.File]::WriteAllText($wrapper, 'old script')
  $lock = [IO.File]::Open($wrapper, 'Open', 'Read', 'Read')
  $needsStart = Update-GlmServiceScript $wrapper 'old script' $taskName $false
  Assert (-not $needsStart) 'an unchanged healthy service requested a restart'
  Assert ($events.Count -eq 0) 'an identical locked wrapper disturbed a healthy running task'
  Assert ([IO.File]::ReadAllText($wrapper) -ceq 'old script') 'the matching wrapper changed'
  Write-Host 'PASS: a matching locked wrapper is left in place'

  $needsStart = Update-GlmServiceScript $wrapper 'new script' $taskName $false
  Assert $needsStart 'a changed wrapper did not request a restart after registration'
  # Unix permits replacement of an open file. Windows requires the retry.
  $expected = if ($env:OS -eq 'Windows_NT') { 'stop,smoke,retry' } else { 'stop,smoke' }
  Assert (($events -join ',') -eq $expected) 'refresh did not stop before checking and retry a lingering handle'
  Assert ([IO.File]::ReadAllText($wrapper) -ceq 'new script') 'changed wrapper was not installed'
  Write-Host 'PASS: a changed wrapper is installed after the running task and its lingering handle are released'

  $events.Clear()
  $credentialCurrent = $false
  $needsStart = Update-GlmServiceScript $wrapper 'new script' $taskName $false
  Assert ($needsStart -and ($events -join ',') -eq 'stop,smoke') 'changed credential left the healthy server running'
  Write-Host 'PASS: a credential change alone refreshes a healthy server'

  $events.Clear()
  $credentialCurrent = $true
  $launchContent = 'bad launcher'
  $failSmoke = $true
  $failed = $false
  try { Update-GlmServiceScript $wrapper 'bad script' $taskName $true } catch {
    $failed = $_.Exception.Message -eq 'fixture smoke failure'
  }
  Assert $failed 'failed smoke test was not reported'
  Assert ($testedLauncher -ceq 'bad launcher') 'the new launcher was not tested'
  Assert ($restartedLauncher -ceq 'old launcher') 'the old launcher was not restored before restart'
  Assert (($events -join ',') -eq 'stop,smoke,start') 'failed refresh did not restart the previous task'
  Assert ([IO.File]::ReadAllText($wrapper) -ceq 'new script') 'failed refresh replaced the previous wrapper'
  Assert (@(Get-ChildItem -LiteralPath $temp -Filter '*.tmp').Count -eq 0) 'refresh left a staged file behind'
  Write-Host 'PASS: a failed refresh restores the launcher and keeps the previous wrapper before restart'

  $failSmoke = $false
  $launchContent = 'new launcher'
  $needsStart = Update-GlmServiceScript $wrapper 'new script' $taskName $true
  Assert ($needsStart -and [IO.File]::ReadAllText($LaunchSh) -ceq 'new launcher') 'launcher update did not persist'
  Assert (@(Get-ChildItem -LiteralPath $temp).Count -eq 2) 'refresh left a backup behind'
  Write-Host 'PASS: a successful launcher refresh removes the backup'
} finally {
  if ($lock) { $lock.Dispose() }
  Remove-Item -LiteralPath $temp -Recurse -Force
}
