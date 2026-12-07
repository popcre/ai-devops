$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { Write-Host 'SKIP: requires Windows file ACLs'; exit 0 }

$sync = Join-Path (Split-Path -Parent $PSScriptRoot) 'bin\sync-windows-ssh-client-config.ps1'
$fixture = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) "ssh-client-test-$([guid]::NewGuid())")
$sshDir = Join-Path $fixture.FullName '.ssh'
$config = Join-Path $sshDir 'config'
$aliases = Join-Path $sshDir 'ai-devops.conf'
$key = Join-Path $sshDir '916-alien'

function Assert($Condition, [string]$Message) {
  if (-not $Condition) { throw $Message }
}

try {
  Assert (-not (& $sync -SshDirectory $sshDir -Check)) 'A fresh profile must need setup.'
  Assert (-not (Test-Path -LiteralPath $sshDir)) 'Checking must not create the SSH directory.'
  & $sync -SshDirectory $sshDir
  Assert (-not (& $sync -SshDirectory $sshDir -Check)) 'The config alone must not pass without aliases or the key.'
  [IO.File]::WriteAllText($aliases, '# fixture only')
  Assert (-not (& $sync -SshDirectory $sshDir -Check)) 'Missing key must be detected even if aliases are current.'
  [IO.File]::WriteAllText($key, 'fixture only')
  Assert (& $sync -SshDirectory $sshDir -Check) 'A fresh config with aliases and the key must pass.'

  $custom = "# Caf$([char]0xE9)`nHost work`n  IdentityFile ~/.ssh/work-key`n`nMatch host other`n  User operator"
  $begin = '# BEGIN AI-DEVOPS RUNNER DEFAULT KEY'
  $end = '# END AI-DEVOPS RUNNER DEFAULT KEY'
  $old = "$custom`n`nInclude ai-devops.conf`n`n$begin`nHost *`n  IdentityFile ~/.ssh/old-key`n$end`n"
  [IO.File]::WriteAllText($config, $old)
  Assert (-not (& $sync -SshDirectory $sshDir -Check)) 'A stale default must be detected even when the key and aliases exist.'
  Assert ([IO.File]::ReadAllText($config) -ceq $old) 'Checking must leave a stale config untouched.'
  $backup = & $sync -SshDirectory $sshDir
  Assert ([IO.File]::ReadAllText($backup) -ceq $old) 'Repair must retain the previous config.'
  $expected = "Include ai-devops.conf`n`n$custom`n`n$begin`nHost *`n  IdentityFile ~/.ssh/916-alien`n$end`n"
  Assert ([IO.File]::ReadAllText($config) -ceq $expected) 'Repair must keep user settings and put one managed default last.'
  Assert (& $sync -SshDirectory $sshDir -Check) 'The repaired config must pass.'
  Assert ($null -eq (& $sync -SshDirectory $sshDir)) 'Rerunning must leave current configuration alone.'
  Write-Host 'PASS: Windows SSH client config fresh install, drift detection, backup, and idempotency'
} finally {
  Remove-Item -LiteralPath $fixture.FullName -Recurse -Force
}
