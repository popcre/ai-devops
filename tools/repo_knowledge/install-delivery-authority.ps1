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
foreach ($path in $folder, $authority, $key) {
  if ((Test-Path -LiteralPath $path) -and
      ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw "$path is a link. Nothing was changed."
  }
}
New-Item -ItemType Directory -Force $folder | Out-Null
# The login's access stays on the folder itself, so other files there are unaffected.
Set-Access $folder '*S-1-5-18:(OI)(CI)F', '*S-1-5-32-544:(OI)(CI)F', "*${principal}:RX"
$fileAccess = '*S-1-5-18:F', '*S-1-5-32-544:F', "*${principal}:R"
if (-not (Test-Path -LiteralPath $key)) {
  $random = New-Object byte[] 48
  [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($random)
  [IO.File]::WriteAllBytes($key, $random)
}
Set-Access $key $fileAccess
if (Test-Path -LiteralPath $authority) { Copy-Item -LiteralPath $authority "$authority.previous" -Force }
[IO.File]::WriteAllBytes($authority, $bytes)
Set-Access $authority $fileAccess
"Installed. Tell Claude on $computer so it can test the check."
