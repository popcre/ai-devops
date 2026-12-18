<#
.SYNOPSIS
Bootstraps or updates ai-devops, applies its WinGet/DSC configuration, then
delegates secret-backed machine configuration to setup-machine.ps1.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
  [string]$RepoPath = 'C:\repos\ai-devops',
  [string]$RepoUrl = 'https://github.com/popcre/ai-devops.git',
  [ValidatePattern('^[0-9a-f]{40}$')]
  [string]$ExpectedHead,
  [string]$AnsibleRepoPath = 'C:\repos\ansible',
  [string]$AnsibleRepoUrl = 'https://github.com/u2giants/ansible.git',
  [switch]$SkipMachineSetup,
  [switch]$SkipRemoteAccess,
  [switch]$SkipAnsibleController,
  [switch]$GitHubRunnerHost,
  [switch]$TestOnly
)

$ErrorActionPreference = 'Stop'
$results = [Collections.Generic.List[object]]::new()
function Add-Result([string]$Stage, [string]$Status, [string]$Detail) {
  $results.Add([pscustomobject]@{ Stage=$Stage; Status=$Status; Detail=$Detail })
}
function Refresh-Path {
  $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' +
    [Environment]::GetEnvironmentVariable('Path','User')
}
. (Join-Path $PSScriptRoot 'repo-identity.ps1')
function Get-CanonicalRemote([string]$Url) { return (Get-AiDevOpsCanonicalRemote -Url $Url) }
function Invoke-GitCommand {
  param([string[]]$Arguments)

  # Windows PowerShell 5.1 can promote successful Git progress from native
  # stderr to NativeCommandError while ErrorActionPreference is Stop. Preserve
  # the diagnostics, but make Git's real exit code the failure authority.
  $priorPreference = $ErrorActionPreference
  try {
    $ErrorActionPreference = 'Continue'
    $output = @(& git @Arguments)
    $script:LastGitExitCode = $LASTEXITCODE
    return $output
  } finally {
    $ErrorActionPreference = $priorPreference
  }
}
function Assert-ReadyRepository([string]$Path) {
  $dirty = Invoke-GitCommand @('-C', $Path, 'status', '--porcelain')
  if ($script:LastGitExitCode -ne 0) { throw 'Could not inspect the existing ai-devops checkout.' }
  if ($dirty) { throw 'The ai-devops checkout has local changes. Preserve or commit them before bootstrap.' }

  $origin = Invoke-GitCommand @('-C', $Path, 'remote', 'get-url', 'origin')
  if ($script:LastGitExitCode -ne 0) { throw 'Could not read the ai-devops origin remote.' }
  Assert-AiDevOpsRepoIdentity -Key 'ai-devops' -Identity (Get-CanonicalRemote $origin) `
    -Message "The ai-devops origin is not canonical: $origin"

  $branch = Invoke-GitCommand @('-C', $Path, 'branch', '--show-current')
  if ($script:LastGitExitCode -ne 0) { throw 'Could not read the ai-devops branch.' }
  if ($branch.Trim() -ne 'main') { throw "The ai-devops checkout must already be on main; found '$branch'." }

  Invoke-GitCommand @('-C', $Path, 'fetch', 'origin', 'main') | Out-Host
  if ($script:LastGitExitCode -ne 0) { throw 'The ai-devops fetch of origin/main failed.' }
  $head = Invoke-GitCommand @('-C', $Path, 'rev-parse', 'HEAD')
  if ($script:LastGitExitCode -ne 0) { throw 'Could not resolve the ai-devops HEAD.' }
  $remoteHead = Invoke-GitCommand @('-C', $Path, 'rev-parse', 'origin/main')
  if ($script:LastGitExitCode -ne 0) { throw 'Could not resolve ai-devops origin/main.' }
  $targetHead = $remoteHead.Trim()
  if ($ExpectedHead) {
    Invoke-GitCommand @('-C', $Path, 'merge-base', '--is-ancestor', $ExpectedHead, $targetHead) | Out-Null
    if ($script:LastGitExitCode -ne 0) { throw 'The expected bootstrap source is not merged into origin/main.' }
    $targetHead = $ExpectedHead
  }
  if ($head.Trim() -ne $targetHead) {
    if ($TestOnly) { throw 'The ai-devops checkout is not exactly equal to the selected target; TestOnly will not update it.' }
    $counts = Invoke-GitCommand @('-C', $Path, 'rev-list', '--left-right', '--count', "HEAD...$targetHead")
    if ($script:LastGitExitCode -ne 0) { throw 'Could not compare ai-devops with origin/main.' }
    $parts = @($counts -split '\s+') | Where-Object { $_ }
    if ($parts.Count -ne 2 -or [int]$parts[0] -ne 0) {
      throw 'The ai-devops checkout is ahead of or diverged from origin/main; refusing machine changes.'
    }
  }
  return $targetHead
}

if (-not $PSBoundParameters.ContainsKey('RepoPath') -and (Get-Command git -ErrorAction SilentlyContinue)) {
  Assert-AiDevOpsNoOtherClone -RepoPath $RepoPath
}

$principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  $elevatedArgs = @(
    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"",
    '-RepoPath', "`"$RepoPath`"", '-RepoUrl', "`"$RepoUrl`"",
    '-AnsibleRepoPath', "`"$AnsibleRepoPath`"", '-AnsibleRepoUrl', "`"$AnsibleRepoUrl`""
  )
  if ($ExpectedHead) { $elevatedArgs += @('-ExpectedHead', $ExpectedHead) }
  foreach ($switchName in @('SkipMachineSetup','SkipRemoteAccess','SkipAnsibleController','GitHubRunnerHost','TestOnly')) {
    if ((Get-Variable $switchName -ValueOnly)) { $elevatedArgs += "-$switchName" }
  }
  Write-Host 'Requesting Administrator permission for Windows provisioning...' -ForegroundColor Yellow
  $process = Start-Process powershell.exe -Verb RunAs -Wait -PassThru -ArgumentList $elevatedArgs
  exit $process.ExitCode
}

try {
  if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    throw "WinGet is missing. Install or update 'App Installer' from Microsoft Store, then rerun."
  }
  Add-Result 'Prerequisite' 'OK' (winget --version)

  if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    # Git is the sole bootstrap prerequisite that cannot be source-verified
    # before it exists. Provision this fixed official package, then run the
    # guarded toolkit source check before every other machine mutation.
    if ($TestOnly) { throw 'Git is missing; TestOnly never installs software.' }
    winget install --id Git.Git -e --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity
    if ($LASTEXITCODE -ne 0) { throw "Git installation failed with exit code $LASTEXITCODE." }
    Refresh-Path
  }

  if (Test-Path (Join-Path $RepoPath '.git')) {
    $sourceSha = Assert-ReadyRepository $RepoPath
  } elseif ($TestOnly) {
    throw "Repository is absent at $RepoPath; TestOnly never clones."
  } else {
    Assert-AiDevOpsRepoIdentity -Key 'ai-devops' -Identity (Get-CanonicalRemote $RepoUrl) `
      -Message "RepoUrl is not the canonical ai-devops repository: $RepoUrl"
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $RepoPath) | Out-Null
    Invoke-GitCommand @('clone', '--branch', 'main', '--single-branch', $RepoUrl, $RepoPath) | Out-Host
    if ($script:LastGitExitCode -ne 0) { throw 'Clone failed. Verify network access to the public ai-devops repository.' }
    $sourceSha = Assert-ReadyRepository $RepoPath
  }

  if (-not $TestOnly) {
    # The source gate below needs a reviewed authorization on a fresh machine,
    # and bin/ai-review-install requires jq and a working python3. Provision
    # the same fixed official packages and python3 fix-up as the legacy setup.
    # Any py launcher is not enough: the next step needs Python 3.13 itself.
    # cmd.exe keeps py's stderr away from PowerShell 5.1's NativeCommandError.
    $hasPython313 = { if (-not (Get-Command py -ErrorAction SilentlyContinue)) { return $false }; & cmd.exe /d /c 'py -3.13 --version >nul 2>&1'; $LASTEXITCODE -eq 0 }
    foreach ($package in @(@{ Id='jqlang.jq'; Ready={ Get-Command jq -ErrorAction SilentlyContinue } }, @{ Id='Python.Python.3.13'; Ready=$hasPython313 })) {
      if (-not (& $package.Ready)) {
        winget install --id $package.Id -e --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity
        if ($LASTEXITCODE -ne 0) { throw "$($package.Id) installation failed with exit code $LASTEXITCODE." }
      }
    }
    Refresh-Path
    # Microsoft Store alias stubs shadow the real Python, and python.org never
    # ships python3.exe, which the review tooling calls.
    foreach ($stub in 'python.exe', 'python3.exe') {
      $stubPath = Join-Path $env:LOCALAPPDATA "Microsoft\WindowsApps\$stub"
      if (Test-Path -LiteralPath $stubPath) { Remove-Item -LiteralPath $stubPath -Force -ErrorAction SilentlyContinue }
    }
    $realPython = & py -3.13 -c 'import sys; print(sys.executable)' 2>$null | Select-Object -First 1
    if (-not $realPython -or -not (Test-Path -LiteralPath $realPython)) { throw 'Python 3.13 is not reachable through the py launcher.' }
    $python3 = Join-Path (Split-Path -Parent $realPython) 'python3.exe'
    if (-not (Test-Path -LiteralPath $python3)) { Copy-Item -LiteralPath $realPython -Destination $python3 }
    Refresh-Path
    $jqVersion = & jq --version
    if ($LASTEXITCODE -ne 0) { throw 'jq is installed but does not run.' }
    $python3Version = & python3 --version
    if ($LASTEXITCODE -ne 0) { throw 'python3 is installed but does not run.' }
    Add-Result 'Review prerequisites' 'OK' "$jqVersion; $python3Version"
  }

  if (-not $TestOnly) {
    # Always check the installed receipt and full protected release range,
    # including an already advanced checkout and a newly cloned checkout.
    # SkipMachineSetup must not skip this authorization boundary.
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $RepoPath 'bin\install-ai-devops-windows.ps1') `
      -RepoPath $RepoPath -SourceGateOnly -ExpectedHead $sourceSha
    if ($LASTEXITCODE -ne 0) { throw 'The ai-devops guarded source update failed.' }
    $actualHead = Invoke-GitCommand @('-C', $RepoPath, 'rev-parse', 'HEAD')
    if ($script:LastGitExitCode -ne 0 -or $actualHead.Trim() -ne $sourceSha) {
      throw 'The guarded source update did not leave the checkout at the exact approved target.'
    }
    Add-Result 'Source authorization' 'OK' "Pinned installed source at $sourceSha."
  }
  Add-Result 'Repository' 'OK' "Canonical clean main at merged source $sourceSha."

  if ($GitHubRunnerHost) {
    $smartAppControl = Join-Path $RepoPath 'bin\reconcile-smart-app-control.ps1'
    $smartAppArgs = @('-NoProfile','-ExecutionPolicy','Bypass','-File',$smartAppControl)
    if ($TestOnly) { $smartAppArgs += '-TestOnly' }
    & powershell.exe @smartAppArgs
    if ($LASTEXITCODE -eq 0) {
      Add-Result 'Smart App Control' $(if ($TestOnly) { 'COMPLIANT' } else { 'APPLIED' }) 'Off; official unsigned GitHub runner assemblies may load.'
    } elseif ($LASTEXITCODE -eq 2 -and $TestOnly) {
      Add-Result 'Smart App Control' 'DRIFT' 'Must be Off for official GitHub runner compatibility.'
    } else { throw "Smart App Control reconciliation failed with exit code $LASTEXITCODE." }
  } else {
    Add-Result 'Smart App Control' 'SKIPPED' 'Not designated as a GitHub runner host; irreversible security state was not changed.'
  }

  $configuration = Join-Path $RepoPath '.config\configuration.winget'
  if (-not (Test-Path $configuration)) { throw "Missing WinGet configuration: $configuration" }
  winget configure validate -f $configuration
  if ($LASTEXITCODE -ne 0) { throw 'WinGet Configuration validation failed.' }
  Add-Result 'WinGet configuration' 'VALID' $configuration

  if ($TestOnly) {
    winget configure test -f $configuration --accept-configuration-agreements --disable-interactivity
    $state = if ($LASTEXITCODE -eq 0) { 'COMPLIANT' } else { 'DRIFT' }
    Add-Result 'Desired state' $state "winget configure test exit code $LASTEXITCODE"
  } else {
    winget configure -f $configuration --accept-configuration-agreements --disable-interactivity
    if ($LASTEXITCODE -ne 0) { throw "WinGet Configuration failed with exit code $LASTEXITCODE." }
    Add-Result 'Desired state' 'APPLIED' 'Packages updated and Windows settings reconciled.'
    Refresh-Path
  }

  # Claude Code uses Anthropic's native installer, which self-updates. The
  # WinGet package lags each release and never auto-updates, so a WinGet copy
  # is replaced: native first, then the WinGet package is removed.
  $nativeClaude = Join-Path $HOME '.local\bin\claude.exe'
  $wingetClaude = @(winget list --id Anthropic.ClaudeCode -e --disable-interactivity 2>$null) -match 'Anthropic\.ClaudeCode'
  if ($TestOnly) {
    $claudeOk = (Test-Path -LiteralPath $nativeClaude) -and -not $wingetClaude
    Add-Result 'Claude Code' $(if ($claudeOk) { 'COMPLIANT' } else { 'DRIFT' }) $(if ($claudeOk) { $nativeClaude } else { 'Native install missing or WinGet copy present.' })
  } else {
    if (-not (Test-Path -LiteralPath $nativeClaude)) {
      Invoke-RestMethod https://claude.ai/install.ps1 | Invoke-Expression
      if (-not (Test-Path -LiteralPath $nativeClaude)) { throw "Claude Code native installer finished but $nativeClaude is missing." }
    }
    # The installer only warns when its bin folder is off PATH; add it.
    $claudeBin = Split-Path -Parent $nativeClaude
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (-not (($userPath -split ';') -contains $claudeBin)) {
      [Environment]::SetEnvironmentVariable('Path', ((([string]$userPath).TrimEnd(';'), $claudeBin) -join ';').TrimStart(';'), 'User')
    }
    if ($wingetClaude) {
      winget uninstall --id Anthropic.ClaudeCode -e --disable-interactivity
      if ($LASTEXITCODE -ne 0) { Write-Warning 'Could not remove the WinGet Claude Code package (close running claude sessions and rerun).' }
    }
    Refresh-Path
    Add-Result 'Claude Code' 'APPLIED' "Native self-updating install at $nativeClaude"
  }

  $exceptions = Join-Path $RepoPath 'bin\reconcile-windows-package-exceptions.ps1'
  if ($TestOnly) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $exceptions -TestOnly
    $status = if ($LASTEXITCODE -eq 0) { 'COMPLIANT' } else { 'DRIFT' }
    Add-Result 'Package-manager exceptions' $status 'Vercel, Trigger.dev, Railway, Codex, and Supabase CLI'
  } else {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $exceptions
    if ($LASTEXITCODE -ne 0) { throw "Package exception reconciliation failed with exit code $LASTEXITCODE." }
    Add-Result 'Package-manager exceptions' 'APPLIED' 'Vercel, Trigger.dev, Railway, Codex, and Supabase CLI'
  }

  $providerClis = Join-Path $RepoPath 'bin\install-windows-ai-provider-clis.ps1'
  if (-not (Test-Path -LiteralPath $providerClis)) { throw "Missing AI provider installer: $providerClis" }
  $providerArgs = @('-NoProfile','-ExecutionPolicy','Bypass','-File',$providerClis)
  if ($TestOnly) { $providerArgs += '-TestOnly' }
  & powershell.exe @providerArgs
  if ($LASTEXITCODE -eq 0) {
    Add-Result 'Antigravity CLI' $(if ($TestOnly) { 'COMPLIANT' } else { 'APPLIED' }) 'Official Google Antigravity (agy) installer'
  } elseif ($LASTEXITCODE -eq 2 -and $TestOnly) {
    Add-Result 'Antigravity CLI' 'DRIFT' 'The Antigravity CLI is missing or off-policy.'
  } else { throw "Antigravity CLI setup failed with exit code $LASTEXITCODE." }

  $lanPing = Join-Path $RepoPath 'bin\configure-windows-lan-ping.ps1'
  $lanPingArgs = @('-NoProfile','-ExecutionPolicy','Bypass','-File',$lanPing)
  if ($TestOnly) { $lanPingArgs += '-TestOnly' }
  & powershell.exe @lanPingArgs
  if ($LASTEXITCODE -eq 0) {
    Add-Result 'Wired LAN ping' $(if ($TestOnly) { 'COMPLIANT' } else { 'OK' }) 'IPv4 and IPv6 echo requests from the local wired subnet.'
  } elseif ($LASTEXITCODE -eq 2 -and $TestOnly) {
    Add-Result 'Wired LAN ping' 'DRIFT' 'One or more local wired subnet firewall rules are missing or off-policy.'
  } else { throw "Wired LAN ping setup failed with exit code $LASTEXITCODE." }

  if (-not $SkipRemoteAccess) {
    if (-not $TestOnly) {
      $gitBash = 'C:\Program Files\Git\bin\bash.exe'
      $privateConfig = Join-Path $RepoPath 'bin\ai-private-config'
      & $gitBash $privateConfig sync | Out-Null
      if ($LASTEXITCODE -ne 0) { throw 'Protected configuration sync failed. Authenticate GitHub CLI for the private restore inputs.' }
    }
    $remoteAccess = Join-Path $RepoPath 'bin\configure-windows-bootstrap-access.ps1'
    $remoteArgs = @('-NoProfile','-ExecutionPolicy','Bypass','-File',$remoteAccess,'-RepoPath',$RepoPath)
    if ($TestOnly) { $remoteArgs += '-TestOnly' }
    & powershell.exe @remoteArgs
    if ($LASTEXITCODE -eq 0) { Add-Result 'Tailscale/OpenSSH bootstrap' 'OK' 'Key-only SSH on the Tailscale address; WinRM disabled.' }
    elseif ($LASTEXITCODE -eq 2) { Add-Result 'Tailscale/OpenSSH bootstrap' 'DRIFT' 'Authentication or OpenSSH setup still needs completion; rerun the same bootstrap.' }
    else { throw "Tailscale/OpenSSH bootstrap failed with exit code $LASTEXITCODE." }
  } else { Add-Result 'Tailscale/OpenSSH bootstrap' 'SKIPPED' 'SkipRemoteAccess' }

  if (-not $SkipAnsibleController) {
    $ansibleController = Join-Path $RepoPath 'bin\configure-wsl-ansible-controller.ps1'
    $ansibleArgs = @('-NoProfile','-ExecutionPolicy','Bypass','-File',$ansibleController,
      '-AnsibleRepoPath',$AnsibleRepoPath,'-AnsibleRepoUrl',$AnsibleRepoUrl)
    if ($TestOnly) { $ansibleArgs += '-TestOnly' }
    & powershell.exe @ansibleArgs
    if ($LASTEXITCODE -eq 0) { Add-Result 'WSL Ansible controller' 'OK' 'Ubuntu, Ansible, ansible-lint, collections, and repo are ready.' }
    elseif ($LASTEXITCODE -eq 2) { Add-Result 'WSL Ansible controller' 'DRIFT' 'A reboot/Ubuntu initialization or rerun is required.' }
    else { throw "WSL Ansible controller setup failed with exit code $LASTEXITCODE." }
  } else { Add-Result 'WSL Ansible controller' 'SKIPPED' 'SkipAnsibleController' }

  if (-not $SkipMachineSetup -and -not $TestOnly) {
    $setup = Join-Path $RepoPath 'bin\setup-machine.ps1'
    $pwsh = Get-Command pwsh -ErrorAction SilentlyContinue
    if (-not $pwsh) { throw 'PowerShell 7 was installed but is not visible yet. Open a new terminal and rerun.' }
    & $pwsh.Source -NoProfile -ExecutionPolicy Bypass -File $setup -RepoPath $RepoPath -ExpectedHead $sourceSha -SkipRailwayCliReconcile
    if ($LASTEXITCODE -ne 0) { throw "AI DevOps machine setup failed with exit code $LASTEXITCODE." }
    Add-Result 'AI DevOps configuration' 'OK' 'Skills, managed dotfiles, SSH, MCPs, and runtime 1Password references reconciled.'
  } else {
    Add-Result 'AI DevOps configuration' 'SKIPPED' $(if ($TestOnly) { 'TestOnly' } else { 'SkipMachineSetup' })
  }
} catch {
  Add-Result 'Setup' 'FAILED' $_.Exception.Message
  $results | Format-Table -AutoSize | Out-Host
  exit 1
}

$results | Format-Table -AutoSize | Out-Host
if ($results.Status -contains 'DRIFT') { exit 2 }
exit 0
