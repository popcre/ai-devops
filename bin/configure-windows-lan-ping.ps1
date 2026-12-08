[CmdletBinding()]
param([switch]$TestOnly)

$ErrorActionPreference = 'Stop'
function Test-LanPingRule([hashtable]$Settings) {
  $rule = Get-NetFirewallRule -PolicyStore ActiveStore -Name $Settings.Name -ErrorAction SilentlyContinue
  if (-not $rule -or $rule.Enabled -ne 'True' -or $rule.Direction -ne 'Inbound' -or
      $rule.Action -ne 'Allow' -or $rule.Profile -ne 'Any') { return $false }

  $port = $rule | Get-NetFirewallPortFilter
  $address = $rule | Get-NetFirewallAddressFilter
  $interface = $rule | Get-NetFirewallInterfaceTypeFilter
  return ($port.Protocol -eq $Settings.Protocol -and ($port.IcmpType -join ',') -eq $Settings.IcmpType -and
    ($address.LocalAddress -join ',') -eq 'Any' -and ($address.RemoteAddress -join ',') -eq $Settings.RemoteAddress -and
    ($interface.InterfaceType -join ',') -eq 'Wired')
}

function Sync-LanPingRule([int]$Version, [string]$EchoType) {
  $settings = @{
    Name          = "AiDevOps-Wired-LAN-IPv${Version}-Echo"
    Direction     = 'Inbound'
    Action        = 'Allow'
    Enabled       = 'True'
    Profile       = 'Any'
    Protocol      = "ICMPv$Version"
    IcmpType      = $EchoType
    InterfaceType = 'Wired'
    LocalAddress  = 'Any'
    RemoteAddress = "LocalSubnet$Version"
  }

  if (Test-LanPingRule $settings) { return $true }
  if ($TestOnly) { return $false }

  if (Get-NetFirewallRule -Name $settings.Name -ErrorAction SilentlyContinue) {
    Set-NetFirewallRule @settings | Out-Null
  } else {
    New-NetFirewallRule @settings -DisplayName "AI DevOps - Wired LAN IPv$Version ping" | Out-Null
  }

  if (-not (Test-LanPingRule $settings)) {
    throw "The wired LAN IPv$Version ping rule is missing from the effective Windows Firewall policy."
  }
  return $true
}

$ipv4Ready = Sync-LanPingRule -Version 4 -EchoType '8'
$ipv6Ready = Sync-LanPingRule -Version 6 -EchoType '128'
if (-not ($ipv4Ready -and $ipv6Ready)) { exit 2 }
