# Installs the prepared Teams delivery grants on one computer.
# Review delivery-authority.json first. Run in PowerShell opened as administrator.
# Written by tools/repo_knowledge/delivery_grants.py. An AI must not run this.
$ErrorActionPreference = 'Stop'
$computer = '@@COMPUTER@@'
$login = '@@LOGIN@@'
$principal = '@@PRINCIPAL@@'
$sha256 = '@@SHA256@@'

$me = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  throw 'Open PowerShell as administrator first. Nothing was changed.'
}
if ($env:COMPUTERNAME -ne $computer) { throw "This file is for $computer. Nothing was changed." }
$account = [Security.Principal.NTAccount]::new($login)
if ($account.Translate([Security.Principal.SecurityIdentifier]).Value -ne $principal) {
  throw "$login is not $principal here. Nothing was changed."
}
$bytes = [IO.File]::ReadAllBytes((Join-Path $PSScriptRoot 'delivery-authority.json'))
$hash = [Security.Cryptography.SHA256]::Create().ComputeHash($bytes)
if (([BitConverter]::ToString($hash) -replace '-', '').ToLower() -ne $sha256) {
  throw 'delivery-authority.json was changed after it was prepared. Nothing was changed.'
}
"Approves fixed-wording messages from $login on $computer to these Teams group chats:"
foreach ($grant in ([Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json).grants) {
  '  {0} (until {1:yyyy-MM-dd})' -f $grant.grant_id, [DateTimeOffset]::FromUnixTimeSeconds($grant.expires_at)
}
if ((Read-Host 'Type YES to install') -cne 'YES') { throw 'Nothing was changed.' }

function Set-Access([string]$path, [string[]]$access) {
  # Administrators own it; nothing is inherited; the login can read, never write.
  & icacls $path /setowner '*S-1-5-32-544' /q | Out-Null
  if ($LASTEXITCODE) { throw "Could not set the owner of $path" }
  & icacls $path /inheritance:r /grant:r $access /q | Out-Null
  if ($LASTEXITCODE) { throw "Could not set access on $path" }
}

$folder = Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'ai-devops'
$authority = Join-Path $folder 'delivery-authority.json'
$key = Join-Path $folder 'delivery-signing.key'
foreach ($path in $folder, $authority, $key, "$authority.previous") {
  if ((Test-Path -LiteralPath $path) -and
      ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw "$path is a link. Nothing was changed."
  }
}
# Existing folders are shared with runner services. Preserve their access.
if (-not (Test-Path -LiteralPath $folder)) {
  New-Item -ItemType Directory $folder | Out-Null
  Set-Access $folder '*S-1-5-18:(OI)(CI)F', '*S-1-5-32-544:(OI)(CI)F', "*${principal}:RX"
}
$fileAccess = '*S-1-5-18:F', '*S-1-5-32-544:F', "*${principal}:R"
function Protect-File([string]$path) {
  if (-not (Test-Path -LiteralPath $path)) {
    [IO.File]::Open($path, [IO.FileMode]::CreateNew).Dispose()
  }
  Set-Access $path $fileAccess
}
$newKey = -not (Test-Path -LiteralPath $key)
Protect-File $key
if ($newKey) {
  $random = New-Object byte[] 48
  [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($random)
  [IO.File]::WriteAllBytes($key, $random)
}
if (Test-Path -LiteralPath $authority) {
  Protect-File "$authority.previous"
  [IO.File]::WriteAllBytes("$authority.previous", [IO.File]::ReadAllBytes($authority))
}
Protect-File $authority
[IO.File]::WriteAllBytes($authority, $bytes)
"Installed. Tell Claude on $computer so it can test the check."
