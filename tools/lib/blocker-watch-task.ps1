[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$BashExe,
  [Parameter(Mandatory)][string]$ScriptPath,
  [Parameter(Mandatory)][ValidateRange(1,60)][int]$Every,
  [Parameter(Mandatory)][ValidateRange(0,59)][int]$Offset,
  [switch]$Check
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'scheduled-task.ps1')

$name = 'blocker-watch'
$path = '\ai-devops\'
$arguments = "--headless `"$BashExe`" -lc `"'$ScriptPath' tick >> ~/.ai-devops/blocker-watch/tick.log 2>&1`""
$interval = New-TimeSpan -Minutes $Every
$start = [DateTime]::Today.AddMinutes($Offset)

try {
  if ($Check) {
    $task = Get-ManagedScheduledTask $name $path
    if (-not $task) { Write-Host 'BlockerWatch scheduled task is missing.'; exit 3 }

    $action = $task.Actions | Select-Object -First 1
    $trigger = $task.Triggers | Select-Object -First 1
    $settings = $task.Settings
    $current = $task.TaskName -eq $name -and $task.TaskPath -eq $path -and
      $task.State -in 'Ready', 'Running', 'Queued' -and (Test-InteractiveScheduleOwner $task.Principal) -and
      @($task.Actions).Count -eq 1 -and $action.Execute -eq 'conhost.exe' -and
      $action.Arguments -ceq $arguments -and -not $action.WorkingDirectory -and
      @($task.Triggers).Count -eq 1 -and $trigger.CimClass.CimClassName -eq 'MSFT_TaskTimeTrigger' -and
      $trigger.Enabled -and $trigger.StartBoundary -and -not $trigger.EndBoundary -and
      -not $trigger.RandomDelay -and
      $trigger.Repetition.Interval -and -not $trigger.Repetition.Duration -and
      [System.Xml.XmlConvert]::ToTimeSpan($trigger.Repetition.Interval) -eq $interval -and
      ([DateTimeOffset]::Parse($trigger.StartBoundary)).TimeOfDay -eq $start.TimeOfDay -and
      ([DateTimeOffset]::Parse($trigger.StartBoundary)).Date -le $start.Date -and
      $settings.MultipleInstances -eq 'Queue' -and $settings.StartWhenAvailable -and
      $settings.DisallowStartIfOnBatteries -eq $false -and $settings.StopIfGoingOnBatteries -eq $false
    if (-not $current) { Write-Host 'BlockerWatch scheduled task is stale.'; exit 3 }
    Write-Host 'BlockerWatch scheduled task is current.'
    exit 0
  }

  # The existing schtasks route also creates the task folder when needed.
  $scheduler = New-Object -ComObject 'Schedule.Service'
  $scheduler.Connect()
  try {
    $null = $scheduler.GetFolder($path.TrimEnd('\'))
  } catch {
    $missingFolder = -2147024894, -2147024893
    if ($_.Exception.HResult -notin $missingFolder -and
        $_.Exception.InnerException.HResult -notin $missingFolder) { throw }
    $null = $scheduler.GetFolder('\').CreateFolder('ai-devops')
  }

  $action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument $arguments
  $trigger = New-ScheduledTaskTrigger -Once -At $start -RepetitionInterval $interval
  $settings = New-ScheduledTaskSettingsSet -MultipleInstances Queue -StartWhenAvailable `
    -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
  $principal = New-ScheduledTaskPrincipal `
    -UserId ([System.Security.Principal.WindowsIdentity]::GetCurrent().Name) `
    -LogonType Interactive -RunLevel Limited
  Register-ScheduledTask -TaskName $name -TaskPath $path -Action $action -Trigger $trigger `
    -Settings $settings -Principal $principal -Force | Out-Null
  Write-Host "Scheduled BlockerWatch every $Every minutes."
  exit 0
} catch {
  [Console]::Error.WriteLine("BlockerWatch scheduler: $($_.Exception.Message)")
  exit 2
}
