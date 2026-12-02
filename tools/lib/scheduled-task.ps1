# Return an absent task only for a native not-found status. Access and
# connectivity failures must propagate to the caller before any repair.
function Get-ManagedScheduledTask([string]$Name, [string]$Path) {
  try {
    Get-ScheduledTask -TaskName $Name -TaskPath $Path -ErrorAction Stop
  } catch {
    if ($_.FullyQualifiedErrorId -ne 'CmdletizationQuery_NotFound,Get-ScheduledTask' -and
        $_.FullyQualifiedErrorId -notmatch '^HRESULT 0x(80041002|80070002)(,|$)') { throw }
  }
}

function Test-InteractiveScheduleOwner($Principal) {
  if ($Principal.LogonType -ne 'Interactive' -or $Principal.RunLevel -ne 'Limited' -or
      [string]::IsNullOrWhiteSpace($Principal.UserId)) {
    return $false
  }
  $current = [System.Security.Principal.WindowsIdentity]::GetCurrent()
  if ($Principal.UserId -eq $current.Name -or $Principal.UserId -eq $current.User.Value) {
    return $true
  }
  try {
    $account = [System.Security.Principal.NTAccount]::new($Principal.UserId)
    $account.Translate([System.Security.Principal.SecurityIdentifier]).Value -eq $current.User.Value
  } catch [System.Security.Principal.IdentityNotMappedException] {
    $false
  }
}
