$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$config = Join-Path $root '.config\configuration.winget'
$bootstrap = Join-Path $root 'bin\bootstrap-windows-dev.ps1'
$verify = Join-Path $root 'bin\verify-windows-dev.ps1'
$exceptions = Join-Path $root 'bin\reconcile-windows-package-exceptions.ps1'
$providerClis = Join-Path $root 'bin\install-windows-ai-provider-clis.ps1'
$smartAppControl = Join-Path $root 'bin\reconcile-smart-app-control.ps1'
$lanPing = Join-Path $root 'bin\configure-windows-lan-ping.ps1'
$remoteAccess = Join-Path $root 'bin\configure-windows-bootstrap-access.ps1'
$ansibleController = Join-Path $root 'bin\configure-wsl-ansible-controller.ps1'
$machineSetup = Join-Path $root 'bin\setup-machine.ps1'
$knownHostsTemplate = Join-Path $root 'config\ssh-known-hosts.template'
$knownHostsSync = Join-Path $root 'bin\sync-ssh-known-hosts.ps1'

function Assert([bool]$Condition, [string]$Message) {
  if (-not $Condition) { throw "TEST FAILED: $Message" }
}

Assert (Test-Path $config) 'configuration.winget is missing'
Assert (Test-Path $knownHostsTemplate) 'managed SSH known-hosts template is missing'
Assert (Test-Path $knownHostsSync) 'managed SSH known-hosts sync script is missing'
$knownHostsText = Get-Content -Raw $knownHostsTemplate
Assert ($knownHostsText -match 'ai-private-config path ssh_known_hosts') 'public known-hosts file must point to protected configuration'
Assert ($knownHostsText -notmatch 'ssh-(ed25519|rsa)') 'public known-hosts file must not contain host keys'
$sshConfigTemplate = Get-Content -Raw (Join-Path $root 'config\ssh-config.template')
Assert ($sshConfigTemplate -match 'ai-private-config path ssh_config') 'public SSH config must point to protected configuration'
$yaml = Get-Content -Raw $config
Assert ($yaml -match 'configurationVersion:\s+0\.2\.0') 'configuration must declare the supported WinGet DSC schema version'
Assert ($yaml -match 'Microsoft\.WinGet\.DSC/WinGetPackage') 'configuration must use WinGet DSC package resources'
Assert ($yaml -match 'Microsoft\.Windows\.Developer/EnableLongPathSupport') 'configuration must include a DSC Windows setting'
Assert ($yaml -notmatch '(?m)(?:^\s+|,\s*)version\s*:') 'WinGet configuration must use the package sources without exact version constraints'
Assert ($yaml -match 'id:\s+Python\.Python\.3\.13,\s+source:\s+winget') 'configuration must select the Python 3.13 package family'
Assert ($yaml -notmatch 'Anthropic\.ClaudeCode') 'Claude Code must use the self-updating native installer, not WinGet'
Assert ($yaml -match 'id:\s+Anthropic\.Claude,\s+source:\s+winget') 'configuration must include Claude Desktop'
Assert ($yaml -notmatch 'OpenAI\.Codex') 'Codex CLI must come from npm, not WinGet'
$exceptionsSource = Get-Content -Raw (Join-Path $root 'bin\reconcile-windows-package-exceptions.ps1')
Assert ($exceptionsSource -match '@openai/codex@latest') 'package exceptions must install the Codex CLI from npm'
Assert ($exceptionsSource -match 'winget uninstall --id OpenAI\.Codex') 'package exceptions must replace a WinGet Codex CLI copy'
Assert ($exceptionsSource -match "npm\.cmd prefix --global") 'package exceptions must put the npm global bin folder on the user PATH'
Assert ($yaml -match '9PLM9XGG6VKS') 'configuration must include the Codex desktop Store app'
Assert ($yaml -notmatch 'ZhipuAI\.ZCode') 'fresh setup must install the standalone ZCode CLI without ZCode Desktop'
Assert ($yaml -notmatch '(?i)(ops_[A-Za-z0-9]|password\s*:|token\s*:)') 'configuration appears to contain a secret'

foreach ($script in @($bootstrap,$verify,$exceptions,$providerClis,$smartAppControl,$lanPing,$remoteAccess,$ansibleController)) {
  Assert (Test-Path $script) "$script is missing"
  $tokens=$null; $errors=$null
  [void][Management.Automation.Language.Parser]::ParseFile($script,[ref]$tokens,[ref]$errors)
  Assert ($errors.Count -eq 0) "$script has PowerShell parse errors: $($errors.Message -join '; ')"
}

$bootstrapText = Get-Content -Raw $bootstrap
$machineSetupText = Get-Content -Raw $machineSetup
$exceptionsText = Get-Content -Raw $exceptions
Assert ($bootstrapText -match 'https://claude\.ai/install\.ps1') 'bootstrap must install Claude Code with the native installer'
Assert ($bootstrapText -match "SetEnvironmentVariable\('Path'.*'User'\)") 'bootstrap must put the native Claude Code bin folder on the user PATH'
Assert ($bootstrapText -match 'winget uninstall --id Anthropic\.ClaudeCode') 'bootstrap must replace a WinGet Claude Code copy'
Assert ($bootstrapText -match 'setup-machine\.ps1') 'bootstrap must delegate repo-specific configuration'
Assert ($machineSetupText -match 'bin\\setup-zcode-cli\.sh') 'machine setup must call the shared standalone ZCode CLI installer'
Assert ((Get-Content -Raw $verify) -match 'command:zcode-cli') 'machine verification must check the standalone ZCode CLI'
Assert ($bootstrapText -match 'TestOnly') 'bootstrap must expose a non-installing test path'
Assert ($bootstrapText -match '-SourceGateOnly -ExpectedHead \$sourceSha') 'bootstrap must pass the selected revision to the installer source gate'
Assert ($bootstrapText -notmatch "Invoke-GitCommand @\([^\r\n]*'(pull|merge|reset)'") 'bootstrap must leave checkout changes to the protected installer'
Assert ($bootstrapText.Contains("'fetch', 'origin', 'main'")) 'bootstrap must fetch the canonical branch before machine changes'
Assert ($bootstrapText -match 'reconcile-windows-package-exceptions\.ps1') 'bootstrap must own non-WinGet package exceptions'
Assert ($bootstrapText -match 'reconcile-smart-app-control\.ps1') 'bootstrap must reconcile Smart App Control for runner compatibility'
Assert ($bootstrapText -match 'GitHubRunnerHost') 'irreversible Smart App Control change must require explicit runner-host designation'
Assert ($bootstrapText -match "Smart App Control' 'SKIPPED'") 'ordinary Windows setup must preserve Smart App Control'
$smartAppText = Get-Content -Raw $smartAppControl
Assert ($smartAppText -match 'VerifiedAndReputablePolicyState') 'Smart App Control reconciliation must use the canonical policy state'
Assert ($smartAppText -match 'reg\.exe export') 'Smart App Control reconciliation must back up registry state before mutation'
Assert ($smartAppText -match 'CiToolPath.*-r') 'Smart App Control reconciliation must reload the active Code Integrity policy'
Assert ($smartAppText -match 'TestOnly') 'Smart App Control reconciliation must expose a non-mutating verification path'
Assert ($bootstrapText -match 'setup.*-SkipRailwayCliReconcile') 'bootstrap must not install Railway twice'
Assert ($exceptionsText -match '@railway/cli@5\.43\.1') 'package exceptions must install the pinned official Railway CLI'
Assert ($exceptionsText -match '& scoop install supabase') 'package exceptions must install Supabase CLI through Scoop'
Assert ($machineSetupText -match "https://mcp\.railway\.com") 'machine setup must configure Railway hosted MCP for Codex'
Assert ($machineSetupText -match "args = @\('mcp', 'proxy'\)") 'Codex must use Railway CLI authenticated proxy'
Assert ($machineSetupText -match '(?s)reconciling Railway CLI via npm.*npm\.cmd install --global ''@railway/cli@5\.43\.1''') 'direct machine setup must reconcile the pinned Railway CLI on every run'
Assert ($machineSetupText -match '\$McpServerCatalog\["railway"\]') 'Railway MCP must be present in the shared server catalog'
Assert ($bootstrapText -match 'install-windows-ai-provider-clis\.ps1') 'bootstrap must install the Antigravity CLI'
Assert ($bootstrapText -match '(?s)configure-windows-lan-ping\.ps1.*?\$lanPingArgs \+= ''-TestOnly''.*?& powershell\.exe @lanPingArgs.*?if \(-not \$SkipRemoteAccess\)') 'bootstrap must reconcile wired ping independently of Tailscale, with a read-only test path'
$lanPingText = Get-Content -Raw $lanPing
Assert ($lanPingText -match 'Protocol\s*= "ICMPv\$Version"' -and $lanPingText -match 'RemoteAddress\s*= "LocalSubnet\$Version"' -and
  $lanPingText -match "InterfaceType\s*= 'Wired'" -and $lanPingText -match "-Version 4 -EchoType '8'" -and
  $lanPingText -match "-Version 6 -EchoType '128'") 'the ping rules must allow only IPv4 and IPv6 echo requests from the local wired subnet'
Assert ($bootstrapText -match 'configure-windows-bootstrap-access\.ps1') 'bootstrap must own first-connection Tailscale/OpenSSH setup'
Assert ($bootstrapText -match 'configure-wsl-ansible-controller\.ps1') 'bootstrap must own WSL Ansible controller setup'
Assert ($machineSetupText -match 'ai-private-config') 'machine setup must synchronize protected configuration'
Assert ($machineSetupText -match 'path ssh_known_hosts') 'machine setup must resolve protected SSH server keys'
$knownHostsSyncText = Get-Content -Raw $knownHostsSync
Assert ($knownHostsSyncText -match 'ssh-keygen -R') 'SSH known-hosts sync must safely replace a changed managed SSH key'
$syncTestRoot = Join-Path ([IO.Path]::GetTempPath()) ("ai-devops-known-hosts-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $syncTestRoot | Out-Null
try {
  $syncTemplate = Join-Path $syncTestRoot 'template'
  $syncKnownHosts = Join-Path $syncTestRoot 'known_hosts'
  $originalKnownHosts = 'unmanaged.example ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOldKeyForRecoveryTest'
  Set-Content -LiteralPath $syncKnownHosts -Value $originalKnownHosts -Encoding ascii
  Set-Content -LiteralPath $syncTemplate -Value @(
    'managed-one.example ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINewKeyForManagedOne',
    'managed-two.example ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINewKeyForManagedTwo'
  ) -Encoding ascii
  & $knownHostsSync -TemplatePath $syncTemplate -KnownHostsPath $syncKnownHosts | Out-Null
  $syncBackups = @(Get-ChildItem -LiteralPath $syncTestRoot -Filter 'known_hosts.ai-devops-before-managed-update-*')
  Assert ($syncBackups.Count -eq 1) 'SSH known-hosts sync must create exactly one pre-update backup per run'
  Assert ((Get-Content -Raw $syncBackups[0].FullName).Trim() -eq $originalKnownHosts) 'SSH known-hosts backup must preserve the original file before every managed update'
  Assert ((Get-Content $syncKnownHosts | Measure-Object).Count -eq 3) 'SSH known-hosts sync must preserve unmanaged keys and add both managed keys'
  & $knownHostsSync -TemplatePath $syncTemplate -KnownHostsPath $syncKnownHosts | Out-Null
  Assert (@(Get-ChildItem -LiteralPath $syncTestRoot -Filter 'known_hosts.ai-devops-before-managed-update-*').Count -eq 1) 'An unchanged second sync must not create another backup'
  Assert ((Get-Content $syncKnownHosts | Measure-Object).Count -eq 3) 'An unchanged second sync must not add duplicate keys'
} finally {
  Remove-Item -LiteralPath $syncTestRoot -Recurse -Force
}
$remoteText = Get-Content -Raw $remoteAccess
Assert ($remoteText -match '\$PublicKeyPath = ConvertFrom-GitBashPath -Path \$resolvedKeyPath\.Trim\(\)') 'bootstrap must translate the protected SSH key path before testing it on Windows'
Assert ($remoteText -match 'OpenSSH\.Server~~~~0\.0\.1\.0') 'remote bootstrap must install Windows OpenSSH Server'
Assert ($remoteText -match '100\.64\.0\.0/10') 'remote bootstrap must restrict SSH sources to Tailscale IPv4'
Assert ($remoteText -match 'PasswordAuthentication no') 'remote bootstrap must enforce key-only SSH'
Assert ($remoteText -match 'Set-Service WinRM -StartupType Disabled') 'remote bootstrap must disable WinRM'
$controllerText = Get-Content -Raw $ansibleController
Assert ($controllerText -match 'apt-get install -y ansible ansible-lint') 'WSL controller setup must install Ansible and its linter'
Assert ($controllerText -match 'ansible-galaxy collection install') 'WSL controller setup must install required collections'
$providerText = Get-Content -Raw $providerClis
Assert ($providerText -match 'https://antigravity\.google/cli/install\.ps1') 'provider setup must use the official Antigravity installer'
Assert ($providerText -match 'TestOnly') 'provider setup must support a non-installing verification path'
Write-Host 'PASS: WinGet/DSC configuration and scripts passed non-installing structural tests.'
