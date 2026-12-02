# Offline scheduled-task fixtures. Every scheduler command below is a stub.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$blocker = Join-Path $root 'tools/lib/blocker-watch-task.ps1'
$memory = Join-Path $root 'bin/install-memory-health-task.ps1'
$bash = 'C:\Program Files\Git\usr\bin\bash.exe'
$source = 'C:/ai devops/bin/ai-blocker-watch'
$blockerArguments = "--headless `"$bash`" -lc `"'$source' tick >> ~/.ai-devops/blocker-watch/tick.log 2>&1`""
$principal = [pscustomobject]@{
  UserId = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
  LogonType = 'Interactive'
  RunLevel = 'Limited'
}
$fixture = @{ Task = $null; ErrorId = ''; Writes = 0; Job = 'blocker' }

function Get-ScheduledTask {
  [CmdletBinding()]
  param([string]$TaskName, [string]$TaskPath)
  if ($fixture.Job -eq 'blocker') {
    if ($TaskName -ne 'blocker-watch' -or $TaskPath -ne '\ai-devops\') { throw 'Wrong BlockerWatch query' }
  } elseif ($TaskName -ne 'ai-memory-health' -or $TaskPath -ne '\') {
    throw 'Wrong memory-health query'
  }
  if ($fixture.ErrorId) { Write-Error 'Stub scheduler query error' -ErrorId $fixture.ErrorId }
  $fixture.Task
}

function New-Object([string]$ComObject) {
  if ($ComObject -ne 'Schedule.Service') { throw 'Unexpected COM call' }
  $service = [pscustomobject]@{}
  Add-Member -InputObject $service -MemberType ScriptMethod -Name Connect -Value {}
  Add-Member -InputObject $service -MemberType ScriptMethod -Name GetFolder -Value {
    if ($args[0] -ne '\ai-devops') { throw 'Wrong BlockerWatch COM folder' }
    [pscustomobject]@{}
  }
  $service
}

function New-ScheduledTaskAction([string]$Execute, [string]$Argument) {
  [pscustomobject]@{ Execute = $Execute; Arguments = $Argument }
}

function New-ScheduledTaskTrigger {
  param([switch]$Once, [switch]$Weekly, [string]$DaysOfWeek, [DateTime]$At, [TimeSpan]$RepetitionInterval)
  if ($Once) {
    [pscustomobject]@{
      Enabled = $true
      CimClass = @{ CimClassName = 'MSFT_TaskTimeTrigger' }
      StartBoundary = $At.ToString('s')
      Repetition = @{ Interval = [System.Xml.XmlConvert]::ToString($RepetitionInterval) }
    }
  } elseif ($Weekly -and $DaysOfWeek -eq 'Monday') {
    [pscustomobject]@{
      Enabled = $true
      CimClass = @{ CimClassName = 'MSFT_TaskWeeklyTrigger' }
      StartBoundary = $At.ToString('s')
      DaysOfWeek = 2
      WeeksInterval = 1
    }
  } else { throw 'Unexpected trigger' }
}

function New-ScheduledTaskSettingsSet {
  param(
    [string]$MultipleInstances, [switch]$StartWhenAvailable, [switch]$AllowStartIfOnBatteries,
    [switch]$DontStopIfGoingOnBatteries, [TimeSpan]$ExecutionTimeLimit
  )
  [pscustomobject]@{
    MultipleInstances = $MultipleInstances
    StartWhenAvailable = [bool]$StartWhenAvailable
    DisallowStartIfOnBatteries = -not $AllowStartIfOnBatteries
    StopIfGoingOnBatteries = -not $DontStopIfGoingOnBatteries
    ExecutionTimeLimit = [System.Xml.XmlConvert]::ToString($ExecutionTimeLimit)
  }
}

function New-ScheduledTaskPrincipal([string]$UserId, [string]$LogonType, [string]$RunLevel) {
  [pscustomobject]@{ UserId = $UserId; LogonType = $LogonType; RunLevel = $RunLevel }
}

function Register-ScheduledTask {
  [CmdletBinding()]
  param($TaskName, $TaskPath, $Action, $Trigger, $Settings, $Principal, $Description, [switch]$Force)
  $fixture.Writes++
  $fixture.Task = [pscustomobject]@{
    TaskName = $TaskName; TaskPath = $TaskPath; State = 'Ready'
    Actions = @($Action); Triggers = @($Trigger); Settings = $Settings; Principal = $Principal
  }
}

function Assert-Blocker([int]$Code, [int]$Writes, [switch]$Repair) {
  $argsForTask = @{ BashExe = $bash; ScriptPath = $source; Every = 10; Offset = 4; Check = -not $Repair }
  & $blocker @argsForTask
  if ($LASTEXITCODE -ne $Code -or $fixture.Writes -ne $Writes) {
    throw "Expected BlockerWatch exit $Code and $Writes writes, got $LASTEXITCODE and $($fixture.Writes)"
  }
}

$fixture.ErrorId = 'CmdletizationQuery_NotFound'
Assert-Blocker 3 0
$fixture.ErrorId = 'AccessDenied'
Assert-Blocker 2 0
$fixture.ErrorId = ''
Assert-Blocker 0 1 -Repair
Assert-Blocker 0 1
if ($fixture.Task.Actions[0].Arguments -cne $blockerArguments) { throw 'Wrong BlockerWatch launcher' }
$fixture.Task.Principal = $principal
Assert-Blocker 0 1

# Each mismatch on an otherwise-current native object must be stale.
foreach ($change in @(
  @{ Object = $fixture.Task.Settings; Name = 'MultipleInstances'; Value = 'IgnoreNew' },
  @{ Object = $fixture.Task.Settings; Name = 'StartWhenAvailable'; Value = $false },
  @{ Object = $fixture.Task.Settings; Name = 'DisallowStartIfOnBatteries'; Value = $true },
  @{ Object = $fixture.Task.Settings; Name = 'StopIfGoingOnBatteries'; Value = $true },
  @{ Object = $fixture.Task.Triggers[0].Repetition; Name = 'Interval'; Value = 'PT15M' },
  @{ Object = $fixture.Task.Actions[0]; Name = 'Arguments'; Value = ($blockerArguments -creplace 'tick', 'TICK') },
  @{ Object = $fixture.Task.Principal; Name = 'UserId'; Value = 'S-1-5-18' }
)) {
  $object, $property = $change.Object, $change.Name
  $previous = $object.$property
  $object.$property = $change.Value
  Assert-Blocker 3 1
  $object.$property = $previous
}
Assert-Blocker 0 1

# The weekly installer writes its launcher only into a disposable local profile.
$profileBefore = $env:USERPROFILE
$scratchProfile = Join-Path ([System.IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString())
try {
  $env:USERPROFILE = $scratchProfile
  $fixture.Job = 'memory'
  $fixture.Task = $null
  & $memory -Check
  if ($LASTEXITCODE -ne 1 -or $fixture.Writes -ne 1 -or (Test-Path -LiteralPath $scratchProfile)) {
    throw 'Weekly check must report missing without writing a runner or schedule'
  }
  & $memory
  & $memory -Check
  if ($LASTEXITCODE -ne 0 -or $fixture.Writes -ne 2) { throw 'Weekly registration must verify without another write' }
  $runner = Join-Path $scratchProfile '.config/ai-devops/memory-health-run.ps1'
  Add-Content -LiteralPath $runner -Value '# stale launcher contents'
  & $memory -Check
  if ($LASTEXITCODE -ne 1 -or $fixture.Writes -ne 2) { throw 'Wrong weekly runner must be stale without writes' }
} finally {
  $env:USERPROFILE = $profileBefore
  if (Test-Path -LiteralPath $scratchProfile) { Remove-Item -LiteralPath $scratchProfile -Recurse -Force }
}
Write-Host 'PASS: Windows native scheduler fixtures'
