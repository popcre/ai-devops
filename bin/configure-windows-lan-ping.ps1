[CmdletBinding()]
param([switch]$TestOnly)

$ErrorActionPreference = 'Stop'
$ruleName = 'AiDevOps-Wired-LAN-IPv4-Echo'
$settings = @{
  Name          = $ruleName
  Direction     = 'Inbound'
  Action        = 'Allow'
  Enabled       = 'True'
  Profile       = 'Any'
  Protocol      = 'ICMPv4'
  IcmpType      = '8'
  InterfaceType = 'Wired'
  LocalAddress  = 'Any'
  RemoteAddress = 'LocalSubnet4'
}

function Test-LanPingRule {
  $rule = Get-NetFirewallRule -PolicyStore ActiveStore -Name $ruleName -ErrorAction SilentlyContinue
  if (-not $rule -or $rule.Enabled -ne 'True' -or $rule.Direction -ne 'Inbound' -or
      $rule.Action -ne 'Allow' -or $rule.Profile -ne 'Any') { return $false }

  $port = $rule | Get-NetFirewallPortFilter
  $address = $rule | Get-NetFirewallAddressFilter
  $interface = $rule | Get-NetFirewallInterfaceTypeFilter
  return ($port.Protocol -eq 'ICMPv4' -and ($port.IcmpType -join ',') -eq '8' -and
    ($address.LocalAddress -join ',') -eq 'Any' -and ($address.RemoteAddress -join ',') -eq 'LocalSubnet4' -and
    ($interface.InterfaceType -join ',') -eq 'Wired')
}

if (Test-LanPingRule) { exit 0 }
if ($TestOnly) { exit 2 }

if (Get-NetFirewallRule -Name $ruleName -ErrorAction SilentlyContinue) {
  Set-NetFirewallRule @settings | Out-Null
} else {
  New-NetFirewallRule @settings -DisplayName 'AI DevOps - Wired LAN IPv4 ping' | Out-Null
}

if (-not (Test-LanPingRule)) { throw 'The wired LAN ping rule is missing from the effective Windows Firewall policy.' }
