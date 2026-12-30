Set-StrictMode -Version Latest

function Invoke-AiDevOpsIcacls {
  param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$Arguments)
  $ErrorActionPreference = 'Stop'
  if ($env:AI_DEVOPS_TEST_ICACLS_FAIL -eq '1') { throw 'Simulated icacls failure.' }
  & icacls.exe $Path @Arguments | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "icacls failed for $Path with exit code $LASTEXITCODE." }
}

function Get-AiDevOpsPrivatePathAccessRules {
  param([Parameter(Mandatory)][string]$Path)
  # Windows PowerShell can fail to autoload Microsoft.PowerShell.Security.
  # Read the same filesystem access rules directly in both PowerShell editions.
  $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
  $sections = [Security.AccessControl.AccessControlSections]::Access
  $acl = if ($PSVersionTable.PSEdition -eq 'Core') {
    [IO.FileSystemAclExtensions]::GetAccessControl($item, $sections)
  } else {
    $item.GetAccessControl($sections)
  }
  $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])
}

function Assert-AiDevOpsPrivateAcl {
  param([Parameter(Mandatory)][string]$Path)
  $userSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
  $allowed = @($userSid, 'S-1-5-18')
  $seenUser = $false
  foreach ($rule in (Get-AiDevOpsPrivatePathAccessRules -Path $Path)) {
    if ($rule.AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow) { continue }
    $sid = $rule.IdentityReference.Value
    if ($allowed -notcontains $sid) { throw "Private path grants access to unexpected identity $sid." }
    if ($sid -eq $userSid) { $seenUser = $true }
  }
  if (-not $seenUser) { throw 'Private path does not grant the current user access.' }
}

function Protect-AiDevOpsPrivatePath {
  param([Parameter(Mandatory)][string]$Path, [switch]$Directory)
  $identity = [Security.Principal.WindowsIdentity]::GetCurrent().Name
  Invoke-AiDevOpsIcacls -Path $Path -Arguments @('/inheritance:r')
  $grant = if ($Directory) { "$identity`:(OI)(CI)(F)" } else { "$identity`:(F)" }
  $systemGrant = if ($Directory) { 'SYSTEM:(OI)(CI)(F)' } else { 'SYSTEM:(F)' }
  Invoke-AiDevOpsIcacls -Path $Path -Arguments @('/grant:r', $grant, $systemGrant)
  # /grant:r replaces grants for the named identities, but some Windows images
  # retain other explicit grants after inheritance is removed. Remove each such
  # grant by SID; this avoids Set-Acl's unnecessary audit-privilege requirement.
  $userSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
  foreach ($rule in (Get-AiDevOpsPrivatePathAccessRules -Path $Path)) {
    if ($rule.AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow) { continue }
    $sid = $rule.IdentityReference.Value
    if ($sid -notin @($userSid, 'S-1-5-18')) {
      Invoke-AiDevOpsIcacls -Path $Path -Arguments @('/remove:g', "*$sid")
    }
  }
  Assert-AiDevOpsPrivateAcl -Path $Path
}

function Set-AiDevOpsPrivateFileAtomic {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory)][string]$Path,
    [Parameter(Mandatory)][byte[]]$Bytes,
    [switch]$CreateOnly
  )
  $parent = Split-Path -Parent $Path
  New-Item -ItemType Directory -Force -Path $parent | Out-Null
  $staging = Join-Path $parent ('.ai-devops-private-' + [guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $staging | Out-Null
  try {
    Protect-AiDevOpsPrivatePath -Path $staging -Directory
    $candidate = Join-Path $staging 'candidate'
    [IO.File]::WriteAllBytes($candidate, $Bytes)
    Protect-AiDevOpsPrivatePath -Path $candidate
    Assert-AiDevOpsPrivateAcl -Path $candidate

    if ($CreateOnly) {
      # A concurrent first launch may already have published its secret.
      try { [IO.File]::Move($candidate, $Path) }
      catch [IO.IOException] {
        if (-not [IO.File]::Exists($Path)) { throw }
        Protect-AiDevOpsPrivatePath -Path $Path
      }
      Assert-AiDevOpsPrivateAcl -Path $Path
      return
    }

    $backup = $null
    if (Test-Path -LiteralPath $Path) {
      $stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
      $backupCandidate = Join-Path $staging 'backup'
      Copy-Item -LiteralPath $Path -Destination $backupCandidate
      Protect-AiDevOpsPrivatePath -Path $backupCandidate
      $backup = "$Path.aidevops.$stamp.bak"
      [IO.File]::Move($backupCandidate, $backup)
      Assert-AiDevOpsPrivateAcl -Path $backup
    }

    if (Test-Path -LiteralPath $Path) {
      # Windows PowerShell 5 has no overwrite overload of File.Move. Replace
      # preserves destination metadata, so tighten the old file's ACL before
      # publishing the new private bytes. The prior bytes are backed up above.
      Protect-AiDevOpsPrivatePath -Path $Path
      Assert-AiDevOpsPrivateAcl -Path $Path
      # PowerShell 5 binds a null string argument as an empty path. Keep the
      # replacement API's temporary backup inside the protected staging dir;
      # the independently preserved backup above remains the returned copy.
      $replacementBackup = Join-Path $staging 'replaced-original'
      [IO.File]::Replace($candidate, $Path, $replacementBackup)
    } else {
      [IO.File]::Move($candidate, $Path)
    }
    Assert-AiDevOpsPrivateAcl -Path $Path
    return $backup
  } finally {
    if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force }
  }
}
