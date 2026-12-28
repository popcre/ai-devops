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
function Start-ScheduledTask { $script:events.Add('start') }
function Wait-PortFree { return $true }
function Test-GlmServerHealthy { return $true }
function Invoke-GlmLauncherSmokeTest {
  $script:events.Add('smoke')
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
$events = [Collections.Generic.List[string]]::new()
$failSmoke = $false
$Port = 4096
$taskName = 'AiDevOps-OpenCodeGlm'
$lock = $null
try {
  [IO.File]::WriteAllText($wrapper, 'old script')
  $lock = [IO.File]::Open($wrapper, 'Open', 'Read', 'Read')
  $needsStart = Update-GlmServiceScript $wrapper 'old script' $taskName $false
  Assert (-not $needsStart) 'an unchanged healthy service requested a restart'
  Assert ($events.Count -eq 0) 'an identical locked wrapper disturbed a healthy running task'
  Assert ([IO.File]::ReadAllText($wrapper) -ceq 'old script') 'the matching wrapper changed'
  Write-Host 'PASS: a matching locked wrapper is left in place'

  $needsStart = Update-GlmServiceScript $wrapper 'new script' $taskName $false
  Assert $needsStart 'a changed wrapper did not request a restart after registration'
  Assert (($events -join ',') -eq 'stop,smoke,retry') 'refresh did not stop before checking and retry a lingering handle'
  Assert ([IO.File]::ReadAllText($wrapper) -ceq 'new script') 'changed wrapper was not installed'
  Write-Host 'PASS: a changed wrapper is installed after the running task and its lingering handle are released'

  $events.Clear()
  $failSmoke = $true
  $failed = $false
  try { Update-GlmServiceScript $wrapper 'bad script' $taskName $false } catch {
    $failed = $_.Exception.Message -eq 'fixture smoke failure'
  }
  Assert $failed 'failed smoke test was not reported'
  Assert (($events -join ',') -eq 'stop,smoke,start') 'failed refresh did not restart the previous task'
  Assert ([IO.File]::ReadAllText($wrapper) -ceq 'new script') 'failed refresh replaced the previous wrapper'
  Assert (@(Get-ChildItem -LiteralPath $temp -Filter '*.tmp').Count -eq 0) 'refresh left a staged file behind'
  Write-Host 'PASS: a failed refresh keeps the previous wrapper and restarts its task'
} finally {
  if ($lock) { $lock.Dispose() }
  Remove-Item -LiteralPath $temp -Recurse -Force
}
