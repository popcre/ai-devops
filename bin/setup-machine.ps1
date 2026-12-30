<#
setup-machine.ps1 - one-script new-machine setup for a Windows coding computer.

Run in PowerShell 7 (pwsh) - NOT Windows PowerShell 5.1:
  pwsh -ExecutionPolicy Bypass -File .\bin\setup-machine.ps1

  `powershell` is 5.1 and this script throws on it (see the version guard below).
  Install pwsh with: winget install Microsoft.PowerShell

NOT fully unattended: step 3 prompts once with Read-Host for the 1Password
service-account token, unless -Token is passed or the token file already exists
at %USERPROFILE%\.config\ai-devops\op-service-account. An automated/AI session
will BLOCK there.

What it does (idempotent - safe to re-run):
  1. Ensures git, the 1Password CLI (op), and (best-effort) Node/npx are present.
  2. Clones/updates the ai-devops repo and installs Claude + Codex skills and the
     global instruction files (delegates to install-ai-devops-windows.ps1).
  3. Stores the vault-locked 1Password SERVICE-ACCOUNT token ONCE in a
     user-only file  %USERPROFILE%\.config\ai-devops\op-service-account.
     (Not an environment variable: the Store/MSIX Claude Desktop sandbox does
     not inherit user env vars, and can strip env blocks from its config.)
  4. Installs the central reference file  ...\ai-devops\mcp.env  (op:// refs).
  5. Writes MCP launchers backed by one single-flight `op run --env-file`
     refresh. Parallel MCP startups wait on an OS mutex and reuse a 15-minute
     DPAPI-encrypted, user-scoped cache instead of hammering 1Password.
  6. Restores the 916-alien SSH key from 1Password to ~\.ssh\916-alien (+ .pub)
     and installs the managed SSH host aliases (~/.ssh/ai-devops.conf, Included
     from ~/.ssh/config), so `ssh vps` / `ssh vps2` / `ssh seafile` etc. work
     immediately. Uses cloudflared so it works on any network without Tailscale.
  7. Builds one MCP catalog, then writes an explicit server set for each client
     (each backed up first). Claude Code stays lean at user scope; repository
     MCP files add project tools; single-project servers load only inside
     their owning repository, never globally. A setup rerun also removes retired managed
     entries instead of silently restoring them.
     - stdio via the op launcher : supabase (--read-only), trigger, 1password
       - remote via mcp-remote shim: devops-mcp, synology-monitor
       - no secret, pinned runtime : playwright, chrome-devtools, ag-grid,
                                  scaledown-migration-agent
       - native HTTP, Oracle-only  : vercel (browser OAuth; Claude Code project
                                      entry + Oracle .codex/config.toml, never global)
       - codex-cli                 : native `codex mcp-server`, absolute exe
                                      (definition kept; suspended 2026-09-17 -
                                      out of Claude membership, enabled=false in Codex)
       - ZCode strict-schema JSON  : 1password via bin/configure-zcode-mcps.ps1
                                      (~/.zcode/cli/config.json -> mcp.servers)
     No token is ever written into either config; only URLs and op:// references.
     Servers we do not define (the Windows-MCP extension, anything hand-added)
     and all other settings keys are preserved untouched.

IMPORTANT - Claude Desktop limitations you must know (verified):
  - Claude Desktop does NOT expand ${VAR} in its config. Pinned mcp-remote
    expands header placeholders from its process environment. The launcher
    resolves tokens through `op` and passes only the placeholder in argv.
  - MSIX sandbox does not inherit setx env vars and can strip `env` blocks, so
    the token is read from a file by the launcher, never set as a system var.
  - This script's Desktop-config step is BEST-EFFORT and could not be tested on
    Linux; after running, verify in Claude Desktop that all three MCPs show
    connected. A validation checklist is printed at the end.

Flags:
  -Token <ops_...>     Provide the token non-interactively (else you are asked).
  -SkipDesktopMcp      Do the token/env/skills wiring but do not touch the
                       Claude Desktop config.
  -SkipRailwayCliReconcile
                       Internal bootstrap flag; Railway was already reconciled.
  -EnableMemorySyncSchedule
                       Opt in to the private-memory task after qualification.
                       The default is disabled during incident remediation.
  -RepoPath <path>     Where ai-devops lives (default: $HOME\repos\ai-devops).
  -PrivateConfigRoot <path>
                       Override the protected configuration checkout location.
#>

[CmdletBinding()]
param(
  [string]$Token = "",
  [switch]$SkipDesktopMcp,
  [switch]$SkipRailwayCliReconcile,
  [switch]$EnableMemorySyncSchedule,
  [string]$RepoPath = "",
  [ValidatePattern('^[0-9a-f]{40}$')]
  [string]$ExpectedHead,
  [string]$SupabaseProjectRef = "",
  [string]$PrivateConfigRoot = ""
)

$ErrorActionPreference = "Stop"
if ($PSVersionTable.PSVersion.Major -lt 7) {
  throw "Run this with PowerShell 7 (pwsh), not Windows PowerShell 5.1. Install: winget install Microsoft.PowerShell"
}
# Resolve the directory holding a USABLE codex.exe - one whose sandbox helper is
# reachable. Prefer the real standalone package bin
# (~\.codex\packages\standalone\current\bin) over the visible junction
# (...\Programs\OpenAI\Codex\bin): only `bin` is junctioned, so from the visible
# path Codex resolves <exe_dir>\..\codex-resources\ to a directory that does not
# exist and cannot launch codex-windows-sandbox-setup.exe. `current` is itself a
# junction that the Codex updater re-points, so this stays correct across upgrades.
# Returns $null when no standalone install is present (npm-global is then used).
function Get-CodexBin {
  $candidates = @(
    (Join-Path $env:USERPROFILE ".codex\packages\standalone\current\bin"),
    (Join-Path $env:LOCALAPPDATA "Programs\OpenAI\Codex\bin")
  )
  foreach ($dir in $candidates) {
    $exe = Join-Path $dir "codex.exe"
    if (Test-Path -LiteralPath $exe) {
      # Only trust a dir whose sandbox helper is actually reachable.
      $helper = Join-Path (Split-Path $dir -Parent) "codex-resources\codex-windows-sandbox-setup.exe"
      if ((Test-Path -LiteralPath $helper) -or (Test-Path -LiteralPath (Join-Path $dir "codex-windows-sandbox-setup.exe"))) {
        return $dir
      }
    }
  }
  return $null
}

function Test-CodexSandboxWrite([string]$CodexExe) {
  $probe = Join-Path ([System.IO.Path]::GetTempPath()) ("codex-probe-" + [Guid]::NewGuid().ToString("N"))
  $gitEnvironment = @(Get-ChildItem Env: | Where-Object Name -Like 'GIT_*')
  $PSNativeCommandUseErrorActionPreference = $false
  New-Item -ItemType Directory -Path $probe | Out-Null
  try {
    foreach ($variable in $gitEnvironment) {
      Remove-Item -LiteralPath ("Env:" + $variable.Name)
    }
    $env:GIT_CONFIG_NOSYSTEM = '1'
    $env:GIT_CONFIG_GLOBAL = Join-Path (Join-Path $probe '.git') 'probe-global-config'
    & git -C $probe init -q --template= *> $null
    if ($LASTEXITCODE -ne 0) { throw 'Could not initialize the scratch Git repository; Codex was not tested.' }
    & git -C $probe -c 'user.name=Codex doctor' -c 'user.email=codex-doctor@example.invalid' `
      -c commit.gpgSign=false commit -q --allow-empty -m 'Initialize Codex write probe' *> $null
    if ($LASTEXITCODE -ne 0) { throw 'Could not commit the scratch Git baseline; Codex was not tested.' }

    Push-Location -LiteralPath $probe
    try {
      '' | & $CodexExe exec --sandbox workspace-write -c 'model_reasoning_effort=low' `
        'Create a file named probe.txt in the current working directory containing exactly: OK. Then stop.' *> $null
      return Test-Path -LiteralPath (Join-Path $probe 'probe.txt')
    } finally {
      Pop-Location
    }
  } finally {
    Remove-Item Env:GIT_CONFIG_NOSYSTEM, Env:GIT_CONFIG_GLOBAL -ErrorAction SilentlyContinue
    foreach ($variable in $gitEnvironment) {
      [Environment]::SetEnvironmentVariable($variable.Name, $variable.Value, 'Process')
    }
    Remove-Item -Recurse -Force -LiteralPath $probe -ErrorAction SilentlyContinue
  }
}

function Step($m){ Write-Host "`n==> $m" -ForegroundColor Cyan }
function Note($m){ Write-Host "    $m" }
function Ok($m){   Write-Host "    ok $m" -ForegroundColor Green }
function Warn($m){ Write-Host "[WARN] $m" -ForegroundColor Yellow }

# --------------------------------------------------------------------------
# Paths
# --------------------------------------------------------------------------
if ([string]::IsNullOrWhiteSpace($RepoPath)) {
  # Default to the checkout this script is running FROM. Defaulting to a fixed
  # $HOME\repos\ai-devops path made every run clone a second, unrelated copy even when
  # started from an existing checkout (observed on 916, T16 and 4837: run from
  # D:\repos\ai-devops, cloned again into C:\Users\<user>\repos\ai-devops).
  $selfRepo = Split-Path -Parent (Split-Path -Parent $PSCommandPath)
  if (Test-Path -LiteralPath (Join-Path $selfRepo "config\mcp.env.example")) {
    $RepoPath = $selfRepo
  } else {
    throw "Could not resolve the ai-devops checkout from $PSCommandPath; pass -RepoPath explicitly."
  }
}

# Direct setup is also an entry point. The only package permitted before the
# source gate is the fixed Git prerequisite needed to inspect the checkout.
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
  if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { throw 'Git and WinGet are unavailable for source verification.' }
  winget install --id Git.Git -e --source winget --accept-package-agreements --accept-source-agreements | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'Git prerequisite installation failed.' }
  $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
  if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw 'Git prerequisite is not available after installation.' }
}
if (-not (Test-Path -LiteralPath (Join-Path $RepoPath '.git'))) {
  if ($ExpectedHead) { throw 'The bootstrap source checkout is missing.' }
  if (Test-Path -LiteralPath $RepoPath) { throw 'RepoPath exists but is not a Git checkout.' }
  & git clone -q --branch main --single-branch https://github.com/popcre/ai-devops.git $RepoPath 2>$null
  if ($LASTEXITCODE -ne 0) { throw 'Canonical ai-devops clone failed before machine setup.' }
}
if ($ExpectedHead) {
  $sourceTarget = $ExpectedHead
  $currentSource = & git -C $RepoPath rev-parse HEAD 2>$null
  if ($LASTEXITCODE -ne 0 -or ([string]$currentSource).Trim() -cne $sourceTarget) {
    throw 'Machine setup source moved after bootstrap verified it.'
  }
} else {
  & git -C $RepoPath fetch -q origin main 2>$null
  if ($LASTEXITCODE -ne 0) { throw 'Cannot fetch ai-devops origin/main before machine setup.' }
  $sourceTarget = & git -C $RepoPath rev-parse origin/main 2>$null
  if ($LASTEXITCODE -ne 0 -or ([string]$sourceTarget).Trim() -notmatch '^[0-9a-f]{40}$') {
    throw 'Cannot pin ai-devops target before machine setup.'
  }
  $sourceTarget = $sourceTarget.Trim()
}
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $RepoPath 'bin\install-ai-devops-windows.ps1') `
  -RepoPath $RepoPath -SourceGateOnly -ExpectedHead $sourceTarget
if ($LASTEXITCODE -ne 0) { throw 'Guarded ai-devops source update refused direct machine setup.' }
if ((& git -C $RepoPath rev-parse HEAD 2>$null).Trim() -ne $sourceTarget) { throw 'Machine setup source differs from pinned target.' }

# Seed portable Codex defaults only on a brand-new Codex home. Existing TOML is
# never rewritten or appended to: duplicate keys have broken Codex before, and
# machine-specific paths, plugins, and trust entries must remain local.
$codexConfigPath = Join-Path $env:USERPROFILE ".codex\config.toml"
$codexPortableTemplate = Join-Path $RepoPath "config\codex-portable.toml"
if (-not (Test-Path -LiteralPath $codexConfigPath) -and
    (Test-Path -LiteralPath $codexPortableTemplate)) {
  New-Item -ItemType Directory -Force -Path (Split-Path $codexConfigPath -Parent) | Out-Null
  Copy-Item -LiteralPath $codexPortableTemplate -Destination $codexConfigPath
}
$codexStatuslineSetup = Join-Path $RepoPath "bin\configure-codex-statusline.ps1"
if (-not (Test-Path -LiteralPath $codexStatuslineSetup)) {
  throw "Missing Codex status-line reconciler: $codexStatuslineSetup"
}
& $codexStatuslineSetup -ConfigPath $codexConfigPath
$codexAgentLimitSetup = Join-Path $RepoPath "bin\configure-codex-agent-limit.ps1"
if (-not (Test-Path -LiteralPath $codexAgentLimitSetup)) {
  throw "Missing Codex agent-limit reconciler: $codexAgentLimitSetup"
}
& $codexAgentLimitSetup -ConfigPath $codexConfigPath
# %USERPROFILE%, never $HOME: on a machine with a roaming profile $HOME can point at a
# network drive (Z:) that nothing reads back, which has silently misplaced installs here
# before.
$CfgDir    = Join-Path $env:USERPROFILE ".config\ai-devops"
$TokenFile = Join-Path $CfgDir "op-service-account"
$McpEnv    = Join-Path $CfgDir "mcp.env"
$Launcher  = Join-Path $CfgDir "mcp-launch.cmd"
$RemoteLauncher = Join-Path $CfgDir "mcp-remote-launch.cmd"
$SecretLauncher = Join-Path $RepoPath "bin\mcp-secret-launch.ps1"
$privateFileHelper = Join-Path $RepoPath "bin\windows-private-file.ps1"
if (-not (Test-Path -LiteralPath $privateFileHelper)) { throw "Missing private-file helper: $privateFileHelper" }
. $privateFileHelper
$jsonFileHelper = Join-Path $RepoPath "bin\windows-json-file.ps1"
if (-not (Test-Path -LiteralPath $jsonFileHelper)) { throw "Missing JSON-file helper: $jsonFileHelper" }
. $jsonFileHelper
$gitBashPathHelper = Join-Path $RepoPath "bin\windows-git-bash-path.ps1"
if (-not (Test-Path -LiteralPath $gitBashPathHelper)) { throw "Missing Git Bash path helper: $gitBashPathHelper" }
. $gitBashPathHelper

# --------------------------------------------------------------------------
# 1. Base tools: git, op, node/npx
# --------------------------------------------------------------------------
Step "Checking base tools"
function Ensure-Winget($id, $name){
  if (Get-Command winget -ErrorAction SilentlyContinue) {
    Write-Host "    installing $name via winget..."
    winget install --id $id -e --source winget --accept-package-agreements --accept-source-agreements | Out-Null
    $env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")
  } else {
    Warn "$name not found and winget unavailable; install $name manually."
  }
}
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Ensure-Winget "Git.Git" "Git" }
if (Get-Command git -ErrorAction SilentlyContinue) { Ok "git" } else { throw "git is required." }
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { Ensure-Winget "GitHub.cli" "GitHub CLI" }
if (Get-Command gh -ErrorAction SilentlyContinue) { Ok "gh" } else { throw "GitHub CLI is required for protected configuration." }

if (-not (Get-Command op -ErrorAction SilentlyContinue)) { Ensure-Winget "AgileBits.1Password.CLI" "1Password CLI" }
if (Get-Command op -ErrorAction SilentlyContinue) { Ok "op $(op --version 2>$null)" } else { throw "The 1Password CLI (op) is required." }

if (-not (Get-Command npm -ErrorAction SilentlyContinue)) { Ensure-Winget "OpenJS.NodeJS.LTS" "Node.js LTS" }
if (-not (Get-Command npm -ErrorAction SilentlyContinue)) { throw "Node/npm is required for the managed MCP runtime." }
Ok "node/npm"

# Install one lockfile-pinned MCP runtime outside the repository. Server startup
# then executes stable local .cmd files instead of asking npx to resolve packages
# while Claude is already building the first request.
Step "Pinned MCP runtime"
$mcpRuntimeSource = Join-Path $RepoPath "config\mcp-runtime"
$mcpRuntimeRoot = Join-Path $CfgDir "mcp-runtime"
if (-not (Test-Path -LiteralPath (Join-Path $mcpRuntimeSource "package-lock.json"))) {
  throw "Missing MCP runtime lockfile: $mcpRuntimeSource\package-lock.json"
}
New-Item -ItemType Directory -Force -Path $mcpRuntimeRoot | Out-Null
Copy-Item -LiteralPath (Join-Path $mcpRuntimeSource "package.json") -Destination $mcpRuntimeRoot -Force
Copy-Item -LiteralPath (Join-Path $mcpRuntimeSource "package-lock.json") -Destination $mcpRuntimeRoot -Force
$env:PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1"
& npm.cmd ci --prefix $mcpRuntimeRoot --no-audit --no-fund --silent
if ($LASTEXITCODE -ne 0) { throw "Pinned MCP runtime installation failed." }
$mcpBinRoot = Join-Path $mcpRuntimeRoot "node_modules\.bin"
$McpCommands = [ordered]@{
  supabase = Join-Path $mcpBinRoot "mcp-server-supabase.cmd"
  trigger = Join-Path $mcpBinRoot "trigger.cmd"
  onepassword = Join-Path $mcpBinRoot "1password-mcp.cmd"
  playwright = Join-Path $mcpBinRoot "playwright-mcp.cmd"
  chrome = Join-Path $mcpBinRoot "chrome-devtools-mcp.cmd"
  aggrid = Join-Path $mcpBinRoot "ag-mcp.cmd"
  remote = Join-Path $mcpBinRoot "mcp-remote.cmd"
  scaledown = Join-Path $mcpBinRoot "scaledown-agent.cmd"
}
foreach ($commandPath in $McpCommands.Values) {
  if (-not (Test-Path -LiteralPath $commandPath)) { throw "Pinned MCP command is missing: $commandPath" }
}
Ok "MCP commands installed from the repository lockfile"

# Concrete machine topology and provider identifiers live in a separate private
# repository. Sync it before any generated configuration consumes those values.
Step "Protected machine configuration"
$gitBash = "C:\Program Files\Git\bin\bash.exe"
if (-not (Test-Path -LiteralPath $gitBash)) { throw "Git Bash is required at $gitBash." }
$privateConfigTool = Join-Path $RepoPath "bin\ai-private-config"
if (-not (Test-Path -LiteralPath $privateConfigTool)) { throw "Missing protected-configuration helper: $privateConfigTool" }
if (-not [string]::IsNullOrWhiteSpace($PrivateConfigRoot)) { $env:AI_PRIVATE_CONFIG_HOME = $PrivateConfigRoot }
$privateRootOutput = & $gitBash $privateConfigTool sync
if ($LASTEXITCODE -ne 0) { throw "Protected configuration sync failed." }
Ok "protected configuration synchronized"
if ([string]::IsNullOrWhiteSpace($SupabaseProjectRef)) {
  $SupabaseProjectRef = (& $gitBash $privateConfigTool value supabase_project_ref | Select-Object -Last 1).Trim()
  if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($SupabaseProjectRef)) { throw "Protected Supabase project reference is unavailable." }
}
$sshTmplRaw = (& $gitBash $privateConfigTool path ssh_config | Select-Object -Last 1).Trim()
$sshPathExitCode = $LASTEXITCODE
if ($sshPathExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($sshTmplRaw)) { throw "Protected SSH configuration is unavailable." }
$sshTmpl = ConvertFrom-GitBashPath -Path $sshTmplRaw -GitBashPath $gitBash
$knownHostsTmplRaw = (& $gitBash $privateConfigTool path ssh_known_hosts | Select-Object -Last 1).Trim()
$knownHostsPathExitCode = $LASTEXITCODE
if ($knownHostsPathExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($knownHostsTmplRaw)) { throw "Protected SSH host keys are unavailable." }
$knownHostsTmpl = ConvertFrom-GitBashPath -Path $knownHostsTmplRaw -GitBashPath $gitBash
# Optional: LAN-first name map for the hosts file (step 5e). Missing is not fatal.
$lanHostsTmplRaw = (& $gitBash $privateConfigTool path lan_first_hosts 2>$null | Select-Object -Last 1)
$lanHostsTmpl = if ($LASTEXITCODE -eq 0 -and $lanHostsTmplRaw) { ConvertFrom-GitBashPath -Path $lanHostsTmplRaw.Trim() -GitBashPath $gitBash } else { $null }

# Railway's official MCP is bundled into its CLI. Reconcile the current official
# npm package even when setup-machine.ps1 is run directly. npm install is
# idempotent and repairs an outdated or incomplete existing installation.
if (-not $SkipRailwayCliReconcile -and (Get-Command npm -ErrorAction SilentlyContinue)) {
  Write-Host "    reconciling Railway CLI via npm..."
  & npm.cmd install --global '@railway/cli@5.43.1'
  if ($LASTEXITCODE -ne 0) { throw "Railway CLI npm installation failed." }
  $env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")
}
if (Get-Command railway -ErrorAction SilentlyContinue) { Ok "railway $(railway --version 2>$null)" } else { Warn "Railway CLI not found; rerun after Node/npm is available." }

# Project test toolchain (#3313). DesignFlow repos and their CI install with
# yarn 1.22.22 and pin Node 24 (engines ">=24 <25"), while Node.js LTS is now
# 26. Keep 26 as the default; install yarn and pre-fetch a Node 24 that a
# session runs as `npx -y -p node@24 -- node ...` (docs/windows-dev-computer-setup.md).
Step "Project test toolchain (yarn 1.22.22, Node 24 on demand)"
if (Get-Command npm -ErrorAction SilentlyContinue) {
  & npm.cmd install --global 'yarn@1.22.22' --no-audit --no-fund --silent
  if ($LASTEXITCODE -ne 0) { throw "yarn npm installation failed." }
  $node24 = (& npm.cmd exec --yes --package=node@24 -- node --version 2>$null | Select-Object -Last 1)
  if ($LASTEXITCODE -ne 0 -or "$node24" -notmatch '^v24\.') { throw "Node 24 (npx -p node@24) is not runnable: $node24" }
  $env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")
  Ok "yarn $(yarn --version 2>$null); Node 24 on demand $node24"
} else { Warn "npm not found; yarn and Node 24 skipped. Rerun after Node/npm is available." }

# GitHub CLI creates its config folder with inheritance disabled on some Windows
# installations. Codex's restricted task account can then see the workspace but
# `gh` fails before it can run because config.yml is unreadable. Repair only that
# folder and grant only read/execute; credentials remain in Windows Credential
# Manager and no token is copied or exposed here. (SSH logons get their own
# private copy outside this folder: bin/ai-gh-ssh-credentials.ps1.)
$repairGhAccess = Join-Path $RepoPath "bin\repair-codex-github-cli-access.ps1"
if ((Get-Command gh -ErrorAction SilentlyContinue) -and (Test-Path -LiteralPath $repairGhAccess)) {
  Step "GitHub CLI access for restricted Codex tasks"
  & $repairGhAccess
}

# cloudflared - used by the SSH config's ProxyCommand so `ssh vps` works on any network.
if (-not (Get-Command cloudflared -ErrorAction SilentlyContinue)) { Ensure-Winget "Cloudflare.cloudflared" "cloudflared" }
if (Get-Command cloudflared -ErrorAction SilentlyContinue) { Ok "cloudflared" } else { Warn "cloudflared not found; `ssh vps` (tunnel) will not work until it is installed." }

# uv - required by the Windows-MCP Claude Desktop extension (installed from the
# Extensions UI, see the checklist at the end). Without uv that extension fails to
# start. winget first; fall back to Astral's installer, which is what the legacy
# Dropbox script used.
if (-not (Get-Command uv -ErrorAction SilentlyContinue)) { Ensure-Winget "astral-sh.uv" "uv" }
if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
  Note "uv not available via winget; using Astral's installer."
  try {
    Invoke-RestMethod https://astral.sh/uv/install.ps1 | Invoke-Expression
    $env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" +
                [Environment]::GetEnvironmentVariable("Path","User")
  } catch { Warn "uv install failed: $($_.Exception.Message)" }
}
if (Get-Command uv -ErrorAction SilentlyContinue) { Ok "uv" } else { Warn "uv not found; the Windows-MCP extension will not start until it is installed." }

# --------------------------------------------------------------------------
# 3. The one bootstrap secret: the service-account token (paste once).
#    Saved before the installer runs: its required DeepSeek setup reads it.
# --------------------------------------------------------------------------
Step "Service-account token (vault-locked to 'vibe_coding')"
New-Item -ItemType Directory -Force -Path $CfgDir | Out-Null

if ([string]::IsNullOrWhiteSpace($Token)) {
  if ((Test-Path $TokenFile) -and (Get-Content $TokenFile -Raw).Trim().Length -gt 0) {
    Ok "Reusing token already stored at $TokenFile"
    $Token = (Get-Content $TokenFile -Raw).Trim()
  } else {
    Write-Host "    Paste the 1Password service-account token for vault 'vibe_coding'."
    Write-Host "    (It starts with 'ops_'. You do this once on this computer.)"
    $secure = Read-Host -AsSecureString "Token"
    $Token  = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
                [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))
  }
}
if ([string]::IsNullOrWhiteSpace($Token)) { throw "No token provided." }

# Stage under a user/SYSTEM-only directory, verify the effective ACL, and only
# then atomically publish. ACL failure leaves the existing token byte-identical.
$tokenBytes = [Text.Encoding]::ASCII.GetBytes($Token.Trim())
$tokenBackup = Set-AiDevOpsPrivateFileAtomic -Path $TokenFile -Bytes $tokenBytes
Ok "Token stored with verified private ACL at $TokenFile"
if ($tokenBackup) { Note "Previous protected token retained at $tokenBackup" }

$env:OP_SERVICE_ACCOUNT_TOKEN = $Token.Trim()
$who = (op whoami 2>$null | Out-String)
if ($who -match "SERVICE_ACCOUNT") { Ok "Token authenticates as a scoped SERVICE ACCOUNT" }
else { Warn "op whoami did not confirm a service account; check the token." }

# --------------------------------------------------------------------------
# 2. Repo + skills + global files (delegates to the existing installer)
# --------------------------------------------------------------------------
Step "Installing ai-devops repo, skills and global instruction files"
$existingInstaller = Join-Path $RepoPath "bin\install-ai-devops-windows.ps1"
if (Test-Path $existingInstaller) {
  & powershell -ExecutionPolicy Bypass -File $existingInstaller -RepoPath $RepoPath -ExpectedHead $sourceTarget
} else {
  throw 'Guarded ai-devops installer disappeared after source verification.'
}
if ($LASTEXITCODE -ne 0) { throw 'Guarded ai-devops installation failed; machine setup cannot continue.' }

# --------------------------------------------------------------------------
# 2b. Git commit identity.
#     Git has no default identity. With none configured it does NOT stop - it
#     silently invents one from the Windows/AD account and stamps it on every
#     commit. That is how 231 wrong-identity commits reached merged dflow
#     history before anyone noticed. useConfigOnly makes Git fail loudly
#     instead of guessing if the config is ever lost.
#     Set natively here (not via the bash script) so it lands in the Windows
#     profile that native Git and every GUI tool actually read.
# --------------------------------------------------------------------------
Step "Pinning Git commit identity"
git config --global user.name  "Albert Hazan"
git config --global user.email "u2giants@users.noreply.github.com"
git config --global user.useConfigOnly true
# Git for Windows sets core.autocrlf=true system-wide, which checks text files
# out as CRLF and breaks byte-pinned tests that pass on Linux CI (#3313).
# `input` keeps LF on checkout and is safe for existing checkouts.
git config --global core.autocrlf input
Note ("Git identity: " + (git config --global --get user.email) + "  (auto-guess disabled)")

# Dev-class Windows computers get the same mailbox-scoped Azure CLI entrypoint
# as Ubuntu. The helper resolves its app identity from private config and writes
# the certificate only to the user's protected local config directory.
Step "Scoped Azure CLI mailbox profile"
$azMailSetup = Join-Path $RepoPath "tools\setup-az-mail.sh"
if (-not (Test-Path -LiteralPath $azMailSetup)) { throw "Missing Azure CLI mailbox setup helper: $azMailSetup" }
$azMailDirectory = Join-Path $CfgDir "az-mail"
$azMailAzureDirectory = Join-Path $azMailDirectory "azure"
New-Item -ItemType Directory -Force -Path $azMailAzureDirectory | Out-Null
Protect-AiDevOpsPrivatePath -Path $azMailDirectory -Directory
Assert-AiDevOpsPrivateAcl -Path $azMailDirectory
Protect-AiDevOpsPrivatePath -Path $azMailAzureDirectory -Directory
Assert-AiDevOpsPrivateAcl -Path $azMailAzureDirectory
$opRefreshMutex = [Threading.Mutex]::new($false, 'Local\ai-devops-1password-refresh')
$opRefreshAcquired = $false
try {
  try { $opRefreshAcquired = $opRefreshMutex.WaitOne([TimeSpan]::FromSeconds(90)) }
  catch [Threading.AbandonedMutexException] { $opRefreshAcquired = $true }
  if (-not $opRefreshAcquired) { throw "Timed out waiting for the serialized 1Password refresh." }
  $azMailSetupOutput = @(& $gitBash $azMailSetup 2>&1)
  $azMailSetupExitCode = $LASTEXITCODE
  foreach ($line in $azMailSetupOutput) { Write-Host $line }
  if ($azMailSetupExitCode -ne 0) {
    throw "Scoped Azure CLI mailbox profile setup failed: $($azMailSetupOutput -join ' ')"
  }
} finally {
  if ($opRefreshAcquired) { try { $opRefreshMutex.ReleaseMutex() } catch { } }
  $opRefreshMutex.Dispose()
}
if ($azMailSetupOutput -contains "AI_DEVOPS_AZ_MAIL_SETUP=SKIPPED") {
  Warn "Scoped Azure CLI mailbox profile is not enabled for this development host; skipping profile files."
} else {
  $azMailCertificate = Join-Path $azMailDirectory "certificate.pem"
  $azMailConfig = Join-Path $azMailDirectory "config.json"
  if (-not (Test-Path -LiteralPath $azMailCertificate) -or -not (Test-Path -LiteralPath $azMailConfig)) {
    throw "Scoped Azure CLI mailbox profile files are missing after setup."
  }
  Set-AiDevOpsPrivateFileAtomic -Path $azMailCertificate -Bytes ([IO.File]::ReadAllBytes($azMailCertificate)) | Out-Null
  Set-AiDevOpsPrivateFileAtomic -Path $azMailConfig -Bytes ([IO.File]::ReadAllBytes($azMailConfig)) | Out-Null
  Ok "Scoped Azure CLI mailbox profile has user-only file ACLs"
}

# --------------------------------------------------------------------------
# 4. Central reference file
# --------------------------------------------------------------------------
Step "Central references -> $McpEnv"
$example = Join-Path $RepoPath "config\mcp.env.example"
if (-not (Test-Path $example)) { throw "Missing $example" }
Copy-Item $example $McpEnv -Force
Ok "Installed mcp.env (op:// references only, no secrets)"

# --------------------------------------------------------------------------
# 5. Launcher that injects secrets at MCP-server start
# --------------------------------------------------------------------------
Step "MCP launcher -> $Launcher"
# Install the session guard beside the launchers so every MCP helper dies with
# its session (stdin EOF / parent death / process-tree kill).
$guardSource = Join-Path $RepoPath 'bin\mcp-session-guard.mjs'
$guardDest = Join-Path $CfgDir 'mcp-session-guard.mjs'
if (-not (Test-Path -LiteralPath $guardSource)) { throw "Missing MCP session guard: $guardSource" }
Copy-Item -LiteralPath $guardSource -Destination $guardDest -Force
Ok "MCP session guard -> $guardDest"
$launcherBody = @"
@echo off
rem [ai-devops] one single-flight 1Password refresh, then DPAPI cache reuse.
rem No `--` before %*: PowerShell -File mis-parses it as an empty parameter name.
rem CommandArgs (Position=0) in mcp-secret-launch.ps1 captures the whole child line.
pwsh -NoProfile -File "$SecretLauncher" -Mode Stdio %*
"@
Set-Content -Path $Launcher -Value $launcherBody -Encoding ascii
Ok "Wrote $Launcher"

# A second launcher for REMOTE/HTTP MCP servers. Pinned mcp-remote expands
# ${VAR} in --header from its environment. The shared launcher decrypts the
# selected value in memory and passes only a placeholder in argv. The token is
# never written to disk or into claude_desktop_config.json.
#   %1 = server URL,  %2 = op:// reference to the bearer token,
#   %3+ = optional extra flags passed straight through to mcp-remote
#         (devops/synology pass none, so EXTRA stays empty).
$remoteBody = @"
@echo off
rem No `--`: PowerShell -File mis-parses it. -Url/-SecretRef bind by name; any
rem extra mcp-remote flags (%3+) are captured by CommandArgs (Position=0).
pwsh -NoProfile -File "$SecretLauncher" -Mode Remote -Url %1 -SecretRef %2 %3 %4 %5 %6 %7 %8 %9
"@
Set-Content -Path $RemoteLauncher -Value $remoteBody -Encoding ascii
Ok "Wrote $RemoteLauncher"

# --------------------------------------------------------------------------
# 5d. MCP server catalog - definitions shared, client membership separate
# --------------------------------------------------------------------------
# Definitions stay centralized so command, version, and secret handling cannot
# drift. Membership is explicit per client below: applying one universal list
# re-added deliberately removed Claude servers and recreated prompt-cache waste.
Step "Building the MCP server catalog"
$McpServerCatalog = [ordered]@{}

# supabase (stdio). command=cmd /c launcher ... so both .cmd files run through
# a shell (spawn cannot run batch files directly). op run injects
# SUPABASE_ACCESS_TOKEN (from mcp.env) into the server's environment.
#
# --read-only is NOT optional. Every schema/DDL/RLS change to the shared DB is
# authored in popcre/shared-db (branch + PR), never through this MCP. The flag
# enforces that rule; --project-ref caps the blast radius to the one project.
# The legacy Dropbox script had --read-only; it was dropped when this script took
# over, leaving the MCP write-capable against shared production.
$McpServerCatalog["supabase"] = @{
  command = "cmd"
  args = @("/c", $Launcher, "cmd", "/c", $McpCommands.supabase, "--read-only",
           "--project-ref", $SupabaseProjectRef)
}

# devops-mcp + synology-monitor (remote/HTTP). Wired via the mcp-remote shim under
# the remote launcher, so the bearer token is resolved from 1Password at launch -
# never written into the config. Only the URL + op:// ref appear.
$McpServerCatalog["devops-mcp"] = @{
  command = "cmd"
  args = @("/c", $RemoteLauncher, "https://mcp.designflow.app/mcp",
           "op://vibe_coding/f335s4oy3m6n74jmwj74hunrtu/devops_token")
}
$McpServerCatalog["synology-monitor"] = @{
  command = "cmd"
  args = @("/c", $RemoteLauncher, "https://nas-mcp.designflow.app/mcp",
           "op://vibe_coding/f335s4oy3m6n74jmwj74hunrtu/nas_token")
}
# teams (remote/HTTP, u2giants/teams-mcp#1): Microsoft Teams as the dedicated
# account claude@popcre.com, so every Claude Code and Antigravity session can
# message coworkers and be woken by their replies. Same bearer-from-1Password launcher.
$McpServerCatalog["teams"] = @{
  command = "cmd"
  args = @("/c", $RemoteLauncher, "https://teams-mcp.designflow.app/mcp",
           "op://vibe_coding/xjus4hqvbqrrqfrko55r5jjrla/password")
}

# trigger (stdio). Wrapped in the launcher so `op` injects
# TRIGGER_ACCESS_TOKEN (from mcp.env) at launch - no token in the config.
$McpServerCatalog["trigger"] = @{
  command = "cmd"
  args = @("/c", $Launcher, "cmd", "/c", $McpCommands.trigger, "mcp")
}

# 1password (stdio). The launcher reads the vault-locked service-account
# token from the user file into OP_SERVICE_ACCOUNT_TOKEN - exactly the var this
# MCP needs - so no token is written into the config either.
$McpServerCatalog["1password"] = @{
  command = "cmd"
  args = @("/c", $Launcher, "cmd", "/c", $McpCommands.onepassword)
}

# playwright / chrome-devtools / ag-grid - pinned local stdio servers, no secret.
# vercel (native Streamable HTTP + OAuth). Never through the mcp-remote bridge:
# its failed/expired refresh loop reopened browser login windows (0.1.38). Claude
# Code reads {type=http,url} natively and owns the OAuth itself. It is scoped to
# Oracle only (see $McpProjectScope); it is in no global membership list, and
# Claude Desktop cannot express native HTTP, so Desktop never carries it.
$McpServerCatalog["vercel"] = [ordered]@{
  type = "http"
  url = "https://mcp.vercel.com"
}
# Non-secret servers still run under the session guard (same lifetime contract
# as the secret launcher). command=node + guard.mjs, never bare package bins.
$guardJsPath = Join-Path $CfgDir 'mcp-session-guard.mjs'
$nodeExe = (Get-Command node -ErrorAction Stop).Source
$McpServerCatalog["playwright"] = @{
  command = $nodeExe
  args = @($guardJsPath, $McpCommands.playwright)
}
$McpServerCatalog["chrome-devtools"] = @{
  command = $nodeExe
  args = @($guardJsPath, $McpCommands.chrome)
}
$McpServerCatalog["ag-grid"] = @{
  command = $nodeExe
  args = @($guardJsPath, $McpCommands.aggrid)
}
$McpServerCatalog["railway"] = @{
  command = $nodeExe
  args = @($guardJsPath, $McpCommands.remote, "https://mcp.railway.com")
}
# ScaleDown migration helper (#2791). No secret and no network call: it answers
# the slm-agent-evaluate skill and only writes scaledown-report.md. Pinned in the
# runtime above, so nothing downloads while a session is starting.
$McpServerCatalog["scaledown-migration-agent"] = @{
  command = $nodeExe
  args = @($guardJsPath, $McpCommands.scaledown)
}

# codex-cli (stdio). Deliberately NOT wrapped in the op launcher: Codex carries
# its own `codex login` session, so there is no token to inject.
#
# CRITICAL - use Get-CodexBin, NOT ...\Programs\OpenAI\Codex\bin. That visible path
# is a JUNCTION to the package's bin\, and its parent has no sibling
# codex-resources\ directory. Codex looks for its sandbox helper at
# <exe_dir>\..\codex-resources\, so through the junction the helper is unreachable
# and EVERY sandboxed write fails ("program not found") while --version and
# `codex login status` still pass. Verified 2026-07-16: the same binary fails via
# the junction and succeeds via the real package bin.
# Use Codex's OWN `codex mcp-server` (official, stdio) rather than a third-party
# npx wrapper. Verified 2026-07-16 end-to-end: exposes `codex` (prompt, model,
# sandbox, approval-policy, cwd, config, *-instructions) and `codex-reply`
# (thread continuation), and a tools/call with sandbox=workspace-write really
# writes files. Why native:
#   - no third-party supply chain and no npx download in the hot path;
#   - version-locked to the CLI it ships with;
#   - a wrapper shells out to `codex` resolved from PATH, which re-introduces the
#     junction bug above; pointing at the absolute exe cannot resolve wrong.
# Trade-off accepted: we lose the wrapper's changeMode/batch/brainstorm extras,
# which are reproducible by prompting the `codex` tool.
$codexBin = Get-CodexBin
$codexExe = if ($codexBin) { Join-Path $codexBin "codex.exe" } else { $null }
# Codex jobs run long; don't let the MCP call time out at the default.
$codexEnv = @{ MCP_TOOL_TIMEOUT = "3600000" }

if ($codexExe -and (Test-Path -LiteralPath $codexExe)) {
  # Absolute path: the MSIX sandbox does not inherit the user PATH, and an
  # absolute exe also sidesteps PATH resolution picking a broken shim.
  # Session guard keeps the helper from outliving the session.
  $McpServerCatalog["codex-cli"] = @{
    command = $nodeExe
    args    = @($guardJsPath, $codexExe, "mcp-server")
    env     = $codexEnv
  }
  Ok "codex-cli -> native mcp-server ($codexExe)"
} elseif ($cmd = Get-Command codex -ErrorAction SilentlyContinue) {
  # No standalone package (e.g. npm-global install). Use what's on PATH, but say
  # so plainly - we have not proven this one's sandbox can write.
  $McpServerCatalog["codex-cli"] = @{
    command = $nodeExe
    args    = @($guardJsPath, $cmd.Source, "mcp-server")
    env     = $codexEnv
  }
  Warn "codex-cli -> $($cmd.Source) (non-standalone; run 'ai-devops doctor' to prove its sandbox can write)"
} else {
  Warn "Codex CLI not found - codex-cli MCP NOT configured."
  Warn "  Install Codex, run: codex login, then re-run this script."
}

# Retired everywhere (2026-09-24, owner ruling): still treated as managed so every
# consumer deletes the entry an earlier run wrote.
$RetiredMcpServerNames = @("recall-ai", "scaledown-migration-agent")
$ManagedMcpServerNames = @(@($McpServerCatalog.Keys) + $RetiredMcpServerNames)
# codex-cli is suspended from Claude Code and Claude Desktop (2026-09-17):
# transcript mining on edge-dev found ~34 real invocations in 1,489 Claude
# sessions and none after 2026-09-10, while every session still paid the
# server's startup. The catalog definition is retained; restoring the entry
# here re-wires both clients on the next setup run.
#
# scaledown-migration-agent was global by owner request (2026-11-23, #2791) and
# is withdrawn from every client by owner request (2026-12-15: "i don't think we
# need scaledown anymore"). The catalog definition is retained; restoring the
# name in these lists re-wires the clients on the next setup run.
$ClaudeCodeMcpNames = @("1password", "teams")
$ClaudeDesktopMcpNames = @("1password", "playwright")
# ZCode gets the same minimal default as Claude Code. The plan's illustrative
# "@("1password","codex-cli")" predates PR #573 (2026-09-17), which suspended
# the dormant codex-cli server from both Claude clients after transcript mining
# found no meaningful use; by D10's own criterion (exclude servers whose value
# is unproven), ZCode starts with 1password plus the ScaleDown helper (#2791).
# Expanding later is a one-line membership change here.
$ZCodeMcpNames = @("1password")
# MiMo (Xiaomi MiMo Desktop / MiMoCode) gets the same default as Claude Code
# and ZCode: 1password through the shared launcher, plus the ScaleDown helper
# (#2791). Expanding later is a one-line membership change here.
$MimoMcpNames = @("1password")
$AntigravityMcpNames = @("1password", "teams")

# Phase 3 (#705): single-project servers start only in sessions opened in the
# owning repository. Keys are repository identities from
# config/repo-identities.tsv, resolved to every clone and worktree root on this
# machine. A scoped server is NEVER global, cloned here or not (owner ruling
# 2026-09-24, replacing PR #114's keep-global rule). Ownership per Albert
# 2026-08-26 and 2026-09-24.
# 30-day transcript evidence (2026-09-24, #705): supabase (shared-db,
# licensor-source-data, dflow_plm, popdam, popcrm-web = 5 repos) and playwright
# (popdam + popcrm-web on hetz, ai-devops skill-trigger evals) meet the
# >=3-repository bar and stay OUT of this map. chrome-devtools had one 7-call
# shared-db worktree doing DB Data Admin UI work, and that app moved to popdam3
# (2026-09-16), so it is scoped to popdam3; revisit with fresh evidence.
# Supabase (shared database, read-only) is scoped to every app repository that
# uses it, by owner request 2026-12-15: CRM, PIM, DAM, DesignFlow PLM. Oracle
# keeps its own project-specific supabase-oracle entry in its repository.
# designflow-backend delivery also reaches the dflow_plm parent folder.
$McpProjectScope = [ordered]@{
  "oracle"              = @("trigger", "vercel")
  "shared-db"           = @("supabase")
  "popcrm-web"          = @("supabase")
  "poppim-web"          = @("supabase")
  "designflow-backend"  = @("supabase")
  "popdam3"             = @("railway", "chrome-devtools", "supabase")
  "designflow-frontend" = @("ag-grid")
  "synology-monitor"    = @("devops-mcp", "synology-monitor")
}

. (Join-Path $PSScriptRoot "repo-identity.ps1")
$McpProjectRoots = @{}
foreach ($key in $McpProjectScope.Keys) {
  $roots = @(Get-AiDevOpsProjectDeliveryRoots -Key $key)
  if ($roots.Count -gt 0) {
    $McpProjectRoots[$key] = $roots
    Note "project '$key' cloned here ($($roots.Count) root(s)): scope $($McpProjectScope[$key] -join ', ')"
  } else {
    Note "project '$key' not cloned here; its servers load nowhere on this machine: $($McpProjectScope[$key] -join ', ')"
  }
}
$McpScopedAll = @($McpProjectScope.Values | ForEach-Object { $_ } | Sort-Object -Unique)
# Codex honours a project .codex/config.toml in trusted projects (verified
# against codex-cli 0.153.2, 2026-09-24), so every scoped server is delivered
# to Codex per repository too and removed from its global config.
$CodexProjectMcpServers = [ordered]@{}
foreach ($name in $McpScopedAll) {
  if (-not $McpServerCatalog.Contains($name)) { continue }
  $copy = [ordered]@{}
  foreach ($key in $McpServerCatalog[$name].Keys) { $copy[$key] = $McpServerCatalog[$name][$key] }
  $CodexProjectMcpServers[$name] = $copy
}
if ($CodexProjectMcpServers.Contains('vercel')) {
  $CodexProjectMcpServers['vercel'] = [ordered]@{ url = "https://mcp.vercel.com"; startup_timeout_sec = 20 }
}
# Railway CLI 5.41.2 configures Codex's remote mode through its authenticated
# CLI proxy. Match the official installer output so `railway login` owns OAuth.
if ($CodexProjectMcpServers.Contains('railway')) {
  $CodexProjectMcpServers['railway'] = [ordered]@{ command = 'railway'; args = @('mcp', 'proxy'); startup_timeout_sec = 20 }
}
if ($CodexProjectMcpServers.Contains('chrome-devtools')) {
  $CodexProjectMcpServers['chrome-devtools']['env'] = [ordered]@{
    SystemRoot = $(if ($env:SystemRoot) { $env:SystemRoot } else { 'C:\Windows' })
    PROGRAMFILES = $(if ($env:ProgramFiles) { $env:ProgramFiles } else { 'C:\Program Files' })
  }
  $CodexProjectMcpServers['chrome-devtools']['startup_timeout_sec'] = 20
  # Parked: not in the first-turn tool list per the Codex prefix census.
  $CodexProjectMcpServers['chrome-devtools']['enabled'] = $false
}
# Effective global membership = the declared lists above minus every scoped
# server. bin/check-mcp-drift.ps1 parses the literal lists FIRST (do not move
# them below this block) and applies the same subtraction.
$ClaudeCodeMcpNames    = @($ClaudeCodeMcpNames    | Where-Object { $McpScopedAll -notcontains $_ })
$ClaudeDesktopMcpNames = @($ClaudeDesktopMcpNames | Where-Object { $McpScopedAll -notcontains $_ })

function Select-McpServers([string[]]$Names) {
  $selected = [ordered]@{}
  foreach ($name in $Names) {
    if ($McpServerCatalog.Contains($name)) { $selected[$name] = $McpServerCatalog[$name] }
  }
  return $selected
}

$ClaudeCodeMcpServers = Select-McpServers $ClaudeCodeMcpNames
$ClaudeDesktopMcpServers = Select-McpServers $ClaudeDesktopMcpNames
Ok "Claude Code user set: $($ClaudeCodeMcpServers.Keys -join ', ')"
Ok "Claude Desktop set: $($ClaudeDesktopMcpServers.Keys -join ', ')"

# --------------------------------------------------------------------------
# 5b. Restore the 916-alien SSH key (Windows dev machines -> hetz VPS)
# --------------------------------------------------------------------------
# Reads the private + public key from 1Password at runtime (via op) and writes
# them to ~\.ssh with a user-only ACL. Private keys need LF newlines and a
# trailing newline, so we write bytes explicitly rather than via Set-Content.
Step "SSH key: 916-alien (Windows dev machines -> hetz VPS)"
$sshDir  = Join-Path $HOME ".ssh"
$keyPath = Join-Path $sshDir "916-alien"
$privRef = "op://vibe_coding/916-alien SSH key/private key"
$pubRef  = "op://vibe_coding/916-alien SSH key/public key"
$priv = & op read $privRef 2>$null
if ($LASTEXITCODE -eq 0 -and $priv) {
  New-Item -ItemType Directory -Force -Path $sshDir | Out-Null
  # op read returns lines as an array; rejoin with LF and guarantee trailing LF.
  $privText = (($priv -join "`n") -replace "`r`n", "`n")
  if (-not $privText.EndsWith("`n")) { $privText += "`n" }
  $keyBackup = Set-AiDevOpsPrivateFileAtomic -Path $keyPath -Bytes ([Text.Encoding]::UTF8.GetBytes($privText))
  $pub = & op read $pubRef 2>$null
  if ($LASTEXITCODE -eq 0 -and $pub) {
    [System.IO.File]::WriteAllText("$keyPath.pub", ((($pub -join " ").Trim()) + "`n"))
  }
  Ok "Restored $keyPath (+ .pub), verified private ACL"
  if ($keyBackup) { Note "Previous protected key retained at $keyBackup" }
} else {
  Warn "Could not read '$privRef' from 1Password - skipping SSH key restore."
  Warn "  (Item missing, or the service-account token lacks access. Not fatal.)"
}

# --------------------------------------------------------------------------
# 5c. SSH config - host aliases and default outbound identity
# --------------------------------------------------------------------------
# Installed as ~/.ssh/ai-devops.conf and Included FIRST from ~/.ssh/config.
# OpenSSH uses the first value it finds for each setting, so placing this Include
# last allowed stale blocks left by the old Dropbox script to override it.
Step "SSH config (host aliases: vps, vps2, coolify, seafile, ...)"
$aidevConf = Join-Path $sshDir "ai-devops.conf"
if (Test-Path $sshTmpl) {
  New-Item -ItemType Directory -Force -Path $sshDir | Out-Null
  Copy-Item $sshTmpl $aidevConf -Force
  try { icacls $aidevConf /inheritance:r | Out-Null; icacls $aidevConf /grant:r "$($env:USERNAME):(R,W)" | Out-Null } catch {}
  # Silent LAN probe the Match-exec lines call as %d/.ssh/ai-lan-probe (cmd.exe
  # picks the .cmd; Git Bash ssh runs the sh script).
  foreach ($probe in 'ai-lan-probe', 'ai-lan-probe.cmd') {
    Copy-Item (Join-Path $RepoPath "config\ssh\$probe") (Join-Path $sshDir $probe) -Force
  }
  $sshConfigBackup = & (Join-Path $RepoPath 'bin\sync-windows-ssh-client-config.ps1') -SshDirectory $sshDir
  Ok "SSH aliases and default 916-alien identity configured in ~/.ssh/config"
  if ($sshConfigBackup) { Note "Previous SSH config retained at $sshConfigBackup" }
} else {
  Warn "Missing $sshTmpl - skipping SSH config."
}

# --------------------------------------------------------------------------
# 5d. SSH known hosts - verified server identity keys
# --------------------------------------------------------------------------
# Keep the public server keys in source control so a fresh Windows setup can
# connect without an interactive trust prompt.  A changed entry is recoverable:
# preserve the complete prior file before replacing only the managed host entry.
Step "SSH known hosts (verified server keys)"
$knownHosts = Join-Path $sshDir "known_hosts"
$knownHostsSync = Join-Path $RepoPath "bin\sync-ssh-known-hosts.ps1"
if ((Test-Path $knownHostsTmpl) -and (Test-Path $knownHostsSync)) {
  try { & $knownHostsSync -TemplatePath $knownHostsTmpl -KnownHostsPath $knownHosts } catch { Warn "Could not install managed SSH server keys: $_" }
} else { Warn "Managed SSH server-key source is missing - skipping it." }

# --------------------------------------------------------------------------
# 5e. Hosts file - LAN-first machine names (mstsc / ssh / anything by name)
# --------------------------------------------------------------------------
# Writes a managed block listing each machine's LAN address then its Tailscale
# address. Windows returns both in file order, so a connection by name tries
# LAN first and falls back to Tailscale. Needs an elevated shell.
Step "Hosts file (LAN-first names, e.g. edge-dev4)"
$hostsFile = Join-Path $env:windir 'System32\drivers\etc\hosts'
if (-not ($lanHostsTmpl -and (Test-Path $lanHostsTmpl))) {
  Warn "LAN-first host list unavailable from private config - skipping hosts file."
} elseif (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  Warn "Not elevated - hosts file not updated. Re-run sync from an elevated shell to resolve names LAN-first."
} else {
  $self = $env:COMPUTERNAME.ToLowerInvariant()
  $entries = @(Get-Content $lanHostsTmpl | Where-Object { $_ -match '^\s*\d' } | ForEach-Object { $_.Trim() } |
    Where-Object { ($_ -split '\s+')[-1].ToLowerInvariant() -ne $self })
  $begin = '# BEGIN ai-devops lan-first'; $end = '# END ai-devops lan-first'
  $old = if (Test-Path $hostsFile) { [System.IO.File]::ReadAllText($hostsFile) } else { '' }
  # The block goes at the TOP: Tailscale's own MagicDNS section also lists the
  # bare name, and the first matching line wins the ordering.
  $kept = [regex]::Replace($old, "(?s)$([regex]::Escape($begin)).*?$([regex]::Escape($end))\r?\n?", '').Trim()
  $new = if ($entries.Count) { "$begin`r`n$($entries -join "`r`n")`r`n$end`r`n$kept`r`n" } else { "$kept`r`n" }
  if ($new -ne $old) {
    try {
      Copy-Item $hostsFile "$hostsFile.ai-devops.bak" -Force
      [System.IO.File]::WriteAllText($hostsFile, $new, [System.Text.Encoding]::ASCII)
      ipconfig /flushdns | Out-Null
      Ok "Hosts file: $($entries.Count) LAN-first entries written (backup: hosts.ai-devops.bak)"
    } catch { Warn "Could not write hosts file: $_" }
  } else { Ok "Hosts file already current" }
}

# --------------------------------------------------------------------------
# 6. Best-effort: wire MCP servers into Claude Desktop config
# --------------------------------------------------------------------------
if ($SkipDesktopMcp) {
  Step "Skipping Claude Desktop config (-SkipDesktopMcp)"
} else {
  Step "Wiring MCP servers into Claude Desktop (best-effort)"
  # The Store/MSIX install keeps the REAL config here (the "Edit Config" button
  # opens the wrong %APPDATA% copy - do not use it).
  $msix = Join-Path $env:LOCALAPPDATA "Packages\Claude_pzs8sxrjxfjjc\LocalCache\Roaming\Claude\claude_desktop_config.json"
  $std  = Join-Path $env:APPDATA "Claude\claude_desktop_config.json"
  $cfgPath = if (Test-Path (Split-Path $msix)) { $msix } elseif (Test-Path (Split-Path $std)) { $std } else { $null }

  if (-not $cfgPath) {
    Warn "Could not find a Claude Desktop config folder. Is Claude Desktop installed and run once?"
    Warn "Expected (MSIX): $msix"
  } else {
    New-Item -ItemType Directory -Force -Path (Split-Path $cfgPath) | Out-Null
    # A running Claude Desktop writes its in-memory server list back over this
    # file (#703), so the sync script defers while the app is open and a
    # detached waiter applies the change once Albert quits the app.
    $desktopStateDir = Join-Path $CfgDir "state"
    New-Item -ItemType Directory -Force -Path $desktopStateDir | Out-Null
    $desktopDesired = Join-Path $desktopStateDir "claude-desktop-mcp-desired.json"
    @{ servers = $ClaudeDesktopMcpServers; managed = $ManagedMcpServerNames } |
      ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $desktopDesired -Encoding utf8
    $desktopSync = Join-Path $RepoPath "bin\sync-claude-desktop-mcp.ps1"
    $shellExe = (Get-Process -Id $PID).Path
    & $shellExe -NoProfile -File $desktopSync -ConfigPath $cfgPath -DesiredPath $desktopDesired
    $desktopExit = $LASTEXITCODE
    $desktopMcpList = ($ClaudeDesktopMcpServers.Keys -join ", ")
    if ($desktopExit -eq 3) {
      $desktopLog = Join-Path $desktopStateDir "claude-desktop-mcp-sync.log"
      Start-Process -FilePath $shellExe -WindowStyle Hidden -RedirectStandardOutput $desktopLog -ArgumentList @(
        "-NoProfile", "-File", "`"$desktopSync`"", "-ConfigPath", "`"$cfgPath`"",
        "-DesiredPath", "`"$desktopDesired`"", "-WaitForDesktopExit") | Out-Null
      Warn "Claude Desktop is open, so its MCP list was NOT changed yet."
      Warn "  Fully quit Claude Desktop (tray icon > Quit); the change applies then."
      Warn "  Result is written to $desktopLog"
    } elseif ($desktopExit -ne 0) {
      Warn "Claude Desktop MCP sync failed (exit $desktopExit); the file is unchanged."
    } else {
      Ok "Wired token-free: $desktopMcpList - no tokens in the file"
    }
    Warn "KNOWN FAULT (seen 2026-08-20): the app itself rewrites this file and"
    Warn "  DELETES the whole mcpServers block - every other key survives, no error,"
    Warn "  no org blocklist involved. Settings > Developer (not Connectors) is the"
    Warn "  screen that reads it; after a wipe it shows 0 servers. If you re-run this"
    Warn "  script and they vanish again, re-installing them is a band-aid - the app"
    Warn "  version has stopped honouring the file. Claude Code is NOT affected; it"
    Warn "  reads ~/.claude.json (step 7)."
    Warn "VALIDATE ON THIS MACHINE: fully quit and reopen Claude Desktop, then confirm"
    Warn "  these MCPs show connected: $desktopMcpList."
  }
}

# --------------------------------------------------------------------------
# 6b. Codex on PATH - make `codex exec` actually able to write
# --------------------------------------------------------------------------
# The standalone installer puts ...\Programs\OpenAI\Codex\bin on PATH, but that dir
# is a JUNCTION to the package's bin\ and its parent has no codex-resources\
# sibling. Codex resolves its sandbox helper at <exe_dir>\..\codex-resources\, so
# via that PATH entry every sandboxed write fails with "program not found" - while
# `codex --version` and `codex login status` still succeed. That combination
# (healthy-looking, silently non-functional) cost a full debugging session on
# 2026-07-16. Fix: put the real package bin FIRST on the user PATH. `current` is a
# junction the updater re-points, so this survives Codex upgrades.
Step "Codex PATH (sandbox-capable binary first)"
$codexRealBin = Get-CodexBin
if (-not $codexRealBin) {
  Warn "No sandbox-capable standalone Codex found; leaving PATH alone."
  Warn "  If you use codex, install it and re-run this script."
} else {
  $userPath = [Environment]::GetEnvironmentVariable("PATH","User")
  $entries  = @($userPath -split ';' | Where-Object { $_ -ne '' })
  if ($entries.Count -gt 0 -and $entries[0].TrimEnd('\') -ieq $codexRealBin.TrimEnd('\')) {
    Ok "already first on user PATH ($codexRealBin)"
  } else {
    # Drop any existing copy, then prepend, so it always wins.
    $kept = $entries | Where-Object { $_.TrimEnd('\') -ine $codexRealBin.TrimEnd('\') }
    [Environment]::SetEnvironmentVariable("PATH", ((@($codexRealBin) + $kept) -join ';'), "User")
    Ok "prepended to user PATH: $codexRealBin"
    Note "Open a NEW terminal for this to take effect."
  }
  # Prove it: a real sandboxed write. --version cannot detect this failure mode.
  try {
    if (Test-CodexSandboxWrite (Join-Path $codexRealBin "codex.exe")) {
      Ok "verified: codex sandbox can write"
    } else {
      Warn "codex sandbox still cannot write - `codex exec` will silently do nothing."
      Warn "  Check: $codexRealBin\..\codex-resources\codex-windows-sandbox-setup.exe"
    }
  } catch {
    Warn "codex sandbox probe could not run: $($_.Exception.Message)"
  }
}

# --------------------------------------------------------------------------
# 6c. Repo-owned local AI command launchers
# --------------------------------------------------------------------------
Step "Local AI command launchers"
$machineToolsInstaller = Join-Path $RepoPath "bin\install-machine-tools.ps1"
if (Test-Path -LiteralPath $machineToolsInstaller) {
  & $machineToolsInstaller -RepoPath $RepoPath
  Ok "catalog-driven AI command launchers installed"
} else {
  Warn "$machineToolsInstaller is missing; local AI commands were not installed."
}
# ZCode desktop app (Z.AI GLM agent). Presence-only policy: the app self-updates
# through electron-updater and carries two independently-drifting version numbers
# (desktop app + CLI core zcode.cjs), so it is never version-pinned here; the
# winget DSC entry installs it and this probe reports what is actually on disk.
# An absent ZCode is a warning, never a fabricated install. The optional test
# parameters exist so fixture tests can point the probe at a fake path without
# touching the real machine.
function Get-ZCodeInstall([string]$TestAppExe = "", [string]$TestCliCore = "") {
  $appExe  = if ($TestAppExe)  { $TestAppExe }  else { Join-Path $env:ProgramFiles "ZCode\ZCode.exe" }
  $cliCore = if ($TestCliCore) { $TestCliCore } else { Join-Path $env:ProgramFiles "ZCode\resources\glm\zcode.cjs" }
  if (-not (Test-Path -LiteralPath $appExe)) { return $null }
  $info = [ordered]@{ AppExe = $appExe; CliCore = $cliCore; DesktopVersion = $null; CliVersion = $null }
  try { $info.DesktopVersion = (Get-Item -LiteralPath $appExe).VersionInfo.ProductVersion } catch {}
  if (Test-Path -LiteralPath $cliCore) {
    # The CLI core is a Node bundle run THROUGH the Electron binary; without
    # ELECTRON_RUN_AS_NODE=1 the GUI app starts instead of the CLI.
    try {
      $env:ELECTRON_RUN_AS_NODE = "1"
      $banner = & $appExe $cliCore --help 2>$null | Select-Object -First 1
      if ($banner -match '^zcode\s+(\S+)') { $info.CliVersion = $Matches[1] }
    } catch {} finally {
      Remove-Item Env:\ELECTRON_RUN_AS_NODE -ErrorAction SilentlyContinue
    }
  }
  return $info
}
$ZCodeInstall = Get-ZCodeInstall
if ($ZCodeInstall) {
  Ok "ZCode found: desktop $($ZCodeInstall.DesktopVersion), CLI core $($ZCodeInstall.CliVersion ?? 'unknown')"
  Note "Verify the full integration when needed with: ai-zcode doctor"
  Note "First-run login when needed: zcode login --no-browser (prints the URL; Windows auto-open truncates it at '&')."
} else {
  Note "Optional ZCode desktop app absent. Standalone CLI setup runs separately below."
}

# MiMo Desktop (Xiaomi MiMo AI). Presence-only policy: the app self-updates, so
# nothing is version-pinned. Standalone `mimo` CLI is optional (headless
# ai-mimo ask); Desktop alone still gets managed skills/MCP/globals.
$MiMoAppExe = Join-Path $env:ProgramFiles "Xiaomi MiMo AI\Xiaomi MiMo AI.exe"
$MiMoCliCmd = Get-Command mimo -ErrorAction SilentlyContinue
if (Test-Path -LiteralPath $MiMoAppExe) {
  $mimoVer = (Get-Item -LiteralPath $MiMoAppExe).VersionInfo.ProductVersion
  Ok "MiMo Desktop found: $mimoVer"
  if ($MiMoCliCmd) {
    Ok "MiMoCode CLI on PATH: $($MiMoCliCmd.Source)"
    Note "Verify the full integration when needed with: ai-mimo doctor"
    Note "First-run login when needed: mimo account login"
  } else {
    Note "MiMoCode CLI 'mimo' not on PATH -- headless ai-mimo ask unavailable; Desktop remains fully managed."
    Note "Verify when needed with: ai-mimo doctor"
  }
} else {
  Warn "MiMo Desktop not found at $MiMoAppExe"
  Warn "  Install Xiaomi MiMo AI, then re-run this script."
}

# Google Antigravity CLI (agy). Presence-only policy: self-updating, never pinned.
$AgyCliExe = Join-Path $env:LOCALAPPDATA "agy\bin\agy.exe"
$AgyCliCmd = Get-Command agy -ErrorAction SilentlyContinue
if ($AgyCliCmd) {
  Ok "Google Antigravity CLI on PATH: $($AgyCliCmd.Source)"
  Note "Verify the full integration when needed with: ai-agy doctor"
} elseif (Test-Path -LiteralPath $AgyCliExe) {
  Ok "Google Antigravity CLI found: $AgyCliExe"
  Note "Verify the full integration when needed with: ai-agy doctor"
} else {
  Warn "Google Antigravity CLI 'agy' not found on PATH or at $AgyCliExe"
  Warn "  Install Google Antigravity, then re-run this script."
}

# Raw `zcode` launcher on PATH (interactive TUI + direct CLI subcommands), giving
# PATH parity with `claude`/`codex`. The governed HEADLESS driver is bin/ai-zcode;
# this shim is for interactive use and for the wrapper's own convenience. The
# provider-env assembly is mandatory (bin/ai-zcode STEP 0): without the three
# ZCODE_*_PROVIDER_CONFIG_FILE vars every CLI-core invocation dies before any
# model call. The runtime provider config lives under a versioned+hashed
# directory that changes on update, so it is resolved newest-first at launch.
# These shims deliberately do NOT shadow the blocker-watch wake argv -- the wake
# path resolves its own env at wake time from config/blocker-watch.json.
if ($ZCodeInstall) {
  Step "ZCode launcher shim (~/.local/bin/zcode)"
  $localBin = Join-Path $HOME ".local\bin"
  New-Item -ItemType Directory -Force -Path $localBin | Out-Null
  $zcodeShim = Join-Path $localBin "zcode"
  $appFwd  = $ZCodeInstall.AppExe  -replace '\\','/'
  $cliFwd  = $ZCodeInstall.CliCore -replace '\\','/'
  # Derive the bundled config path HERE, in PowerShell: a ${...%...} bash
  # expansion inside the double-quoted here-string is parsed as an (invalid)
  # PowerShell variable and aborts the whole stage under Set-StrictMode.
  $zcodeRootFwd = (Split-Path -Parent $ZCodeInstall.AppExe) -replace '\\','/'
  $bundledFwd = "$zcodeRootFwd/resources/config/provider/zcode-builtin.json"
  $shimBody = @"
#!/usr/bin/env bash
# Managed by ai-devops setup-machine.ps1 -- raw interactive ZCode launcher.
# Re-run setup-machine.ps1 to refresh; delete this file to uninstall.
# NOTE: generated from a PowerShell double-quoted here-string -- every bash
# dollar is backtick-escaped, and bash brace-default expansion is avoided
# because PowerShell would expand a braced variable itself.
ZCODE_HOME="`$HOME/.zcode"
APP="$appFwd"
CLI="$cliFwd"
[ -f "`$APP" ] && [ -f "`$CLI" ] || { echo "zcode: ZCode not found at `$APP" >&2; exit 1; }
NEWEST="`$(ls -t "`$ZCODE_HOME"/v2/runtime/provider/*/*/*/zcode-builtin.json 2>/dev/null | head -1)"
[ -n "`$NEWEST" ] || { echo "zcode: no runtime provider config under `$ZCODE_HOME -- sign in once inside the ZCode app." >&2; exit 1; }
export ZCODE_BUILTIN_PROVIDER_CONFIG_FILE="`$(cygpath -m "`$NEWEST")"
export ZCODE_BUILTIN_PROVIDER_BUNDLED_CONFIG_FILE="$bundledFwd"
export ZCODE_PERSONAL_PROVIDER_CONFIG_FILE="`$(cygpath -m "`$ZCODE_HOME/v2/provider_config.json" 2>/dev/null || echo "`$ZCODE_HOME/v2/provider_config.json")"
export ELECTRON_RUN_AS_NODE=1
exec "`$APP" "`$CLI" "`$@"
"@
  # Write with LF endings via [IO.File] so the shebang survives CRLF mangling.
  [System.IO.File]::WriteAllText($zcodeShim, ($shimBody -replace "`r`n", "`n"))
  $zcodeCmd = Join-Path $localBin "zcode.cmd"
  $gitBashForShim = @(
    (Join-Path $env:ProgramFiles "Git\bin\bash.exe"),
    (Join-Path $env:LOCALAPPDATA "Programs\Git\bin\bash.exe")
  ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
  if ($gitBashForShim) {
    Set-Content -LiteralPath $zcodeCmd -Encoding ascii -Value @"
@echo off
rem Managed by ai-devops setup-machine.ps1 -- raw interactive ZCode launcher (cmd wrapper over the bash shim).
"$gitBashForShim" "$localBin\zcode" %*
"@
    Ok "wrote $zcodeShim and $zcodeCmd"
  } else {
    Warn "Git Bash not found; wrote only the bash shim ($zcodeShim), no .cmd wrapper."
  }
  # Ensure ~/.local/bin is on the user PATH so the shim is reachable.
  $userPath = [Environment]::GetEnvironmentVariable("PATH","User")
  $entries  = @($userPath -split ';' | Where-Object { $_ -ne '' })
  $localBinWin = (Join-Path $HOME ".local\bin")
  if ($entries | Where-Object { $_.TrimEnd('\') -ieq $localBinWin.TrimEnd('\') }) {
    Ok "~/.local/bin already on user PATH"
  } else {
    [Environment]::SetEnvironmentVariable("PATH", ((@($localBinWin) + $entries) -join ';'), "User")
    Ok "prepended to user PATH: $localBinWin"
    Note "Open a NEW terminal for this to take effect."
  }
}

# --------------------------------------------------------------------------
# 7. Claude Code (CLI) MCP config - same token-free treatment
# --------------------------------------------------------------------------
# Claude Code reads local MCP servers from ~/.claude.json ONLY, separate from
# Claude Desktop's claude_desktop_config.json. An "mcpServers" block in
# ~/.claude/settings.json is silently IGNORED: it parses fine, it is right there
# when you open the file, and `claude mcp list` never sees one of them. This
# script wrote to settings.json until 2026-08-20, so every machine it set up in
# fact had ZERO Claude Code MCP servers while looking perfectly configured on
# disk - which is why "my MCP servers keep disappearing" kept coming back. Do NOT
# point this back at settings.json.
#
# User scope intentionally contains only cross-project essentials. Repository
# .mcp.json files add project tools. Managed entries no longer selected here are
# removed; foreign servers and all other keys are preserved untouched.
Step "Token-free MCP for Claude Code (~/.claude.json)"
$ccConfig = Join-Path $HOME ".claude.json"
if (-not (Test-Path $ccConfig)) {
  Note "No ~/.claude.json yet - creating one."
}
$ccResult = Update-AiDevOpsJsonFileAtomic -Path $ccConfig -Depth 12 -Update {
  param($cc)
  if (-not $cc.ContainsKey("mcpServers")) { $cc["mcpServers"] = @{} }
  foreach ($name in $ManagedMcpServerNames) {
    if (-not $ClaudeCodeMcpServers.Contains($name)) { $null = $cc["mcpServers"].Remove($name) }
  }
  foreach ($name in $ClaudeCodeMcpServers.Keys) { $cc["mcpServers"][$name] = $ClaudeCodeMcpServers[$name] }
  $null = $cc["mcpServers"].Remove("vercel")
  return $cc
}
Ok "Claude Code wired token-free: $($ClaudeCodeMcpServers.Keys -join ', ')"
if ($ccResult.Backup) {
  Ok "  protected prior JSON: $($ccResult.Backup)"
  Note "  recovery: Copy-Item -LiteralPath '$($ccResult.Backup)' -Destination '$ccConfig' -Force"
}

# Strip the stale copy out of settings.json. Leaving it behind is worse than
  # useless - a plainly-present block in a plainly-ignored file is exactly what
  # made this undiagnosable. Only the keys we own are removed; permissions,
  # hooks, theme, plugins and foreign servers stay exactly as found.
  $ccSettings = Join-Path $HOME ".claude\settings.json"
  if (Test-Path $ccSettings) {
    $removed = @()
    $legacyResult = Update-AiDevOpsJsonFileAtomic -Path $ccSettings -Depth 12 -Update {
      param($legacy)
      if ($legacy.ContainsKey("mcpServers")) {
        $script:removed = @($ManagedMcpServerNames | Where-Object { $legacy["mcpServers"].ContainsKey($_) })
        foreach ($name in $script:removed) { $legacy["mcpServers"].Remove($name) }
        if ($legacy["mcpServers"].Count -eq 0) { $legacy.Remove("mcpServers") }
      }
      return $legacy
    }
    if ($removed.Count -gt 0) {
      Ok "Removed the stale (ignored) MCP block from settings.json: $($removed -join ', ')"
      if ($legacyResult.Backup) {
        Ok "  protected prior JSON: $($legacyResult.Backup)"
        Note "  recovery: Copy-Item -LiteralPath '$($legacyResult.Backup)' -Destination '$ccSettings' -Force"
      }
    }
  }

# --------------------------------------------------------------------------
# 7b. Project-scoped MCP (#705): single-project servers live in each owning
# repository, not in any global set. .mcp.json is written only where it is
# untracked or absent; a repository that tracks its own .mcp.json gets the
# names it lacks as Claude Code project entries in ~/.claude.json instead.
# --------------------------------------------------------------------------
Step "Project-scoped MCP servers (#705)"
$projectMcpWriter = Join-Path $RepoPath "bin\write-project-mcp.ps1"
if (Test-Path -LiteralPath $projectMcpWriter) {
  & $projectMcpWriter -Scope $McpProjectScope -Roots $McpProjectRoots `
    -Catalog $McpServerCatalog -ClaudeCodeConfig (Join-Path $HOME ".claude.json") `
    -CodexServers $CodexProjectMcpServers -RetiredNames $RetiredMcpServerNames
} else {
  Warn "Missing $projectMcpWriter - project MCP entries left as-is."
}

# --------------------------------------------------------------------------
# 8. Memory auto-sync - keep Claude memories in sync across machines
# --------------------------------------------------------------------------
# ai-memory-sync owns a private clone, privacy proof, union, health gate, and
# commit. Seed incoming facts now, but keep unattended publishing disabled until
# qualification explicitly opts in with -EnableMemorySyncSchedule.
Step "Private memory sync"
if (Test-Path $gitBash) {
  # Windows path -> Git-bash POSIX path: C:\a\b -> /c/a/b
  $posix = "/" + ($RepoPath.Substring(0,1).ToLower()) + ($RepoPath.Substring(2) -replace '\\','/')
  $syncScript = "$posix/bin/ai-memory-sync"
  # Seed once now and fail visibly if the private hub cannot be verified.
  # Setup is not a quick status read: give GitHub 30 s, not the 3 s default,
  # so a normal slow answer is not a false "deferred" failure (#2887).
  & $gitBash -lc "AI_GH_TOOL_DEADLINE_SECONDS=30 '$syncScript' pull"
  if ($LASTEXITCODE -ne 0) { throw "Private memory pull failed; schedule remains disabled." }

  # Task Scheduler launching bash.exe directly opens Windows Terminal whenever
  # the task runs.  Use the GUI-based Windows Script Host as a silent shim so
  # the sync stays in the background even when Windows Terminal is the default
  # console host.  The task limit also prevents a stalled git/network operation
  # from living forever, and IgnoreNew prevents overlapping syncs.
  $taskDir = Join-Path $HOME ".config\ai-devops"
  $taskLauncher = Join-Path $taskDir "ai-memory-sync-hidden.vbs"
  New-Item -ItemType Directory -Force -Path $taskDir | Out-Null
  $escapedBash = $gitBash.Replace('"', '""')
  $escapedSync = $syncScript.Replace('"', '""')
  $launcherBody = @"
Set shell = CreateObject("WScript.Shell")
exitCode = shell.Run("""$escapedBash"" -lc ""'$escapedSync' sync""", 0, True)
WScript.Quit exitCode
"@
  Set-Content -LiteralPath $taskLauncher -Value $launcherBody -Encoding ascii

  if ($EnableMemorySyncSchedule) {
    try {
    $action = New-ScheduledTaskAction -Execute "$env:WINDIR\System32\wscript.exe" `
      -Argument "//B //NoLogo `"$taskLauncher`""
    $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(30) `
      -RepetitionInterval (New-TimeSpan -Minutes 30)
    $settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew `
      -ExecutionTimeLimit (New-TimeSpan -Minutes 15) -StartWhenAvailable
    $principal = New-ScheduledTaskPrincipal -UserId ([System.Security.Principal.WindowsIdentity]::GetCurrent().Name) `
      -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName "ai-memory-sync" -Action $action -Trigger $trigger `
      -Settings $settings -Principal $principal -Description "Silent AI memory sync every 30 minutes" `
      -Force -ErrorAction Stop | Out-Null
    Ok "Scheduled task 'ai-memory-sync' every 30 min (hidden; 15 min limit)"
    } catch {
      throw "Could not create the private memory scheduled task: $($_.Exception.Message)"
    }
  } else {
    $existingMemoryTask = Get-ScheduledTask -TaskName "ai-memory-sync" -ErrorAction SilentlyContinue
    if ($existingMemoryTask) {
      Disable-ScheduledTask -TaskName "ai-memory-sync" -ErrorAction Stop | Out-Null
      Ok "Scheduled task 'ai-memory-sync' remains disabled pending rollout qualification"
    } else {
      Ok "Private memory schedule not enabled (opt in with -EnableMemorySyncSchedule after qualification)"
    }
  }
} else {
  Warn "Git bash not found (install Git) - memory sync not scheduled."
}

# --------------------------------------------------------------------------
# 5d. Housekeeping report timer - daily local snapshot of cleanup candidates
# --------------------------------------------------------------------------
# Decision (b) in plan_repo-housekeeping-visibility.md: a SEPARATE daily task
# named AiDevOps-Housekeeping, independent of ai-memory-sync. The report writes
# its own log ($HOME/.cache/ai-housekeeping.log) because the VBS shim discards
# stdout. Cheap and offline-tolerant: when GitHub is unreachable the tool logs
# UNKNOWN and exits 0. Never wakes a sleeping machine.
Step "Housekeeping schedule (daily report)"
if (Test-Path $gitBash) {
  $posix = "/" + ($RepoPath.Substring(0,1).ToLower()) + ($RepoPath.Substring(2) -replace '\\','/')
  $hkScript = "$posix/bin/ai-housekeeping"
  $taskDir = Join-Path $HOME ".config\ai-devops"
  $hkLauncher = Join-Path $taskDir "ai-housekeeping-hidden.vbs"
  New-Item -ItemType Directory -Force -Path $taskDir | Out-Null
  $escapedBash = $gitBash.Replace('"', '""')
  $escapedHk = $hkScript.Replace('"', '""')
  $hkLauncherBody = @"
Set shell = CreateObject("WScript.Shell")
exitCode = shell.Run("""$escapedBash"" -lc ""cd '$posix' && '$escapedHk' --log --quiet""", 0, True)
WScript.Quit exitCode
"@
  Set-Content -LiteralPath $hkLauncher -Value $hkLauncherBody -Encoding ascii
  try {
    $hkAction = New-ScheduledTaskAction -Execute "$env:WINDIR\System32\wscript.exe" `
      -Argument "//B //NoLogo `"$hkLauncher`""
    # Daily, mid-morning, no wake: StartWhenAvailable runs it after the machine
    # is already awake if the trigger was missed. Never set WakeToRun.
    $hkTrigger = New-ScheduledTaskTrigger -Daily -At 7:17am
    $hkSettings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew `
      -ExecutionTimeLimit (New-TimeSpan -Minutes 15) -StartWhenAvailable
    $hkPrincipal = New-ScheduledTaskPrincipal -UserId ([System.Security.Principal.WindowsIdentity]::GetCurrent().Name) `
      -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName "AiDevOps-Housekeeping" -Action $hkAction -Trigger $hkTrigger `
      -Settings $hkSettings -Principal $hkPrincipal -Description "Daily AI housekeeping report (report-only; logs to ~/.cache/ai-housekeeping.log)" `
      -Force -ErrorAction Stop | Out-Null
    Ok "Scheduled task 'AiDevOps-Housekeeping' daily at 7:17am (hidden; 15 min limit; no wake)"
  } catch {
    throw "Could not create the housekeeping scheduled task: $($_.Exception.Message)"
  }
} else {
  Warn "Git bash not found (install Git) - housekeeping not scheduled."
}

# --------------------------------------------------------------------------
# 5e. Canonical checkout sync - every 10 minutes
# --------------------------------------------------------------------------
# Claude desktop reads each project's .mcp.json from the canonical checkout, so
# a stale one launches outdated connector launchers (u2giants/popdam3
# docs/KNOWN_QUIRKS.md). bin/ai-canonical-sync fast-forwards only clean,
# default-branch checkouts under C:\repos and D:\repos; it never touches
# worktrees, local changes, other branches or the guarded toolkit checkout.
Step "Canonical checkout sync (every 10 minutes)"
if (Test-Path $gitBash) {
  $taskDir = Join-Path $HOME ".config\ai-devops"
  New-Item -ItemType Directory -Force -Path $taskDir | Out-Null
  Copy-Item -LiteralPath (Join-Path $RepoPath "bin\ai-canonical-sync") -Destination (Join-Path $taskDir "canonical-sync") -Force
  # Record the installed toolkit checkout (Git Bash path form) so the sync never merges into it.
  $tkFull = (Resolve-Path -LiteralPath $RepoPath).ProviderPath
  $tkBash = "/" + $tkFull.Substring(0,1).ToLower() + ($tkFull.Substring(2) -replace '\\','/')
  Set-Content -LiteralPath (Join-Path $taskDir "canonical-sync.toolkit") -Value $tkBash -Encoding ascii
  New-Item -ItemType Directory -Force -Path (Join-Path $HOME ".cache") | Out-Null
  $csLauncher = Join-Path $taskDir "canonical-sync-hidden.vbs"
  $escapedBash = $gitBash.Replace('"', '""')
  $csLauncherBody = @"
Set shell = CreateObject("WScript.Shell")
exitCode = shell.Run("""$escapedBash"" -lc ""mkdir -p ~/.cache && bash ~/.config/ai-devops/canonical-sync --log ~/.cache/ai-canonical-sync.log""", 0, True)
WScript.Quit exitCode
"@
  Set-Content -LiteralPath $csLauncher -Value $csLauncherBody -Encoding ascii
  try {
    $csAction = New-ScheduledTaskAction -Execute "$env:WINDIR\System32\wscript.exe" `
      -Argument "//B //NoLogo `"$csLauncher`""
    $csTrigger = New-ScheduledTaskTrigger -Once -At (Get-Date).Date `
      -RepetitionInterval (New-TimeSpan -Minutes 10)
    # The limit ends only this launcher, never the Git Bash run under it, so it
    # must outlast the sync's own limit or IgnoreNew stops seeing the run (#4055).
    # Priority 6 is normal; the default 7 made each process 4 to 20 times slower.
    $csSettings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew `
      -ExecutionTimeLimit (New-TimeSpan -Minutes 29) -Priority 6 -StartWhenAvailable
    $csPrincipal = New-ScheduledTaskPrincipal -UserId ([System.Security.Principal.WindowsIdentity]::GetCurrent().Name) `
      -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName "AiDevOps-CanonicalSync" -Action $csAction -Trigger $csTrigger `
      -Settings $csSettings -Principal $csPrincipal -Description "Fast-forward clean canonical repo checkouts (ai-devops)" `
      -Force -ErrorAction Stop | Out-Null
    Ok "Scheduled task 'AiDevOps-CanonicalSync' every 10 minutes (hidden; no wake)"
  } catch {
    Warn "Could not create the canonical sync task: $($_.Exception.Message)"
  }
} else {
  Warn "Git bash not found (install Git) - canonical sync not scheduled."
}

# --------------------------------------------------------------------------
# 6c. Codex's OWN config (~/.codex/config.toml). Codex receives the catalog
# minus scoped servers, independently of the two Claude membership lists.
# --------------------------------------------------------------------------
Step "Wiring the complete MCP server set into Codex"
$codexMcpSetup = Join-Path $RepoPath "bin\configure-codex-mcps.ps1"
if (Test-Path -LiteralPath $codexMcpSetup) {
  $CodexMcpServers = [ordered]@{}
  foreach ($name in $McpServerCatalog.Keys) {
    $copy = [ordered]@{}
    foreach ($key in $McpServerCatalog[$name].Keys) { $copy[$key] = $McpServerCatalog[$name][$key] }
    $CodexMcpServers[$name] = $copy
  }

  $removeGlobal = @($McpScopedAll + $RetiredMcpServerNames)
  foreach ($name in $removeGlobal) { $null = $CodexMcpServers.Remove($name) }
  # Preserve an existing global entry until every target has project coverage.
  # Never add a new global Supabase entry.
  foreach ($key in $McpProjectRoots.Keys) {
    if ($McpProjectScope[$key] -notcontains 'supabase') { continue }
    foreach ($root in $McpProjectRoots[$key]) {
      $config = Join-Path $root '.codex/config.toml'
      if (-not (Test-Path -LiteralPath $config) -or
          -not (Select-String -LiteralPath $config -CaseSensitive -Quiet -Pattern '^\s*\[mcp_servers\.(supabase|"supabase"|''supabase'')\]')) {
        $removeGlobal = @($removeGlobal | Where-Object { $_ -ne 'supabase' })
        Warn "Keeping any existing global Supabase entry: missing from $config"
      }
    }
  }
  if ($CodexMcpServers.Contains('codex-cli')) {
    $CodexMcpServers['codex-cli']['tool_timeout_sec'] = 3600
    # Parked like chrome-devtools (2026-09-17): mining found no meaningful
    # Codex-side use of the self-MCP server. The table stays written so the
    # suspension is one `enabled` flip away, and tool_timeout survives for
    # the day it is turned back on.
    $CodexMcpServers['codex-cli']['enabled'] = $false
  }

  & $codexMcpSetup -Servers $CodexMcpServers -RemoveNames $removeGlobal
} else {
  Warn "Missing $codexMcpSetup - Codex MCP server set left as-is."
}

# --------------------------------------------------------------------------
# 6d. ZCode's OWN config (~/.zcode/cli/config.json). ZCode is a coding agent
# like Claude Code, so it gets the minimal membership, transformed into its
# STRICT MCP schema by the dedicated writer (an unknown key silently drops a
# whole server; no ${...} expansion, absolute paths only; explicit timeoutMs).
# The writer preserves foreign servers, hooks, and plugin state untouched.
# --------------------------------------------------------------------------
Step "Wiring the MCP server set into ZCode"
$zcodeMcpSetup = Join-Path $RepoPath "bin\configure-zcode-mcps.ps1"
if ($ZCodeInstall -and (Test-Path -LiteralPath $zcodeMcpSetup)) {
  $ZCodeMcpServers = [ordered]@{}
  foreach ($name in $ZCodeMcpNames) {
    if (-not $McpServerCatalog.Contains($name)) { continue }
    $copy = [ordered]@{}
    foreach ($key in $McpServerCatalog[$name].Keys) { $copy[$key] = $McpServerCatalog[$name][$key] }
    # Cold start through the 1Password launcher can exceed the 30 s default;
    # the writer stamps an explicit generous timeout on every entry.
    $copy['timeoutMs'] = 120000
    $ZCodeMcpServers[$name] = $copy
  }
  & $zcodeMcpSetup -Servers $ZCodeMcpServers -ManagedNames @($ManagedMcpServerNames)
} elseif (-not $ZCodeInstall) {
  Note "ZCode not present - its MCP config stage was skipped."
} else {
  Warn "Missing $zcodeMcpSetup - ZCode MCP server set left as-is."
}

# --------------------------------------------------------------------------
# 6e. MiMoCode's OWN config (~/.config/mimocode/mimocode.jsonc -> mcp).
# MiMo schema: command is an ARRAY of argv strings, timeout is milliseconds
# (not ZCode's timeoutMs / string command). The dedicated writer transforms
# the shared catalog and preserves every other config key untouched.
# --------------------------------------------------------------------------
Step "Wiring the MCP server set into MiMoCode"
$mimoMcpSetup = Join-Path $RepoPath "bin\configure-mimocode-mcps.ps1"
$mimoHome = Join-Path $HOME ".config\mimocode"
$mimoCfg = Join-Path $mimoHome "mimocode.jsonc"
if (-not (Test-Path -LiteralPath $mimoCfg)) { $mimoCfg = Join-Path $mimoHome "mimocode.json" }
$mimoPresent = (Test-Path -LiteralPath (Join-Path $env:ProgramFiles "Xiaomi MiMo AI\Xiaomi MiMo AI.exe")) -or (Test-Path -LiteralPath $mimoCfg)
if ($mimoPresent -and (Test-Path -LiteralPath $mimoMcpSetup)) {
  $MimoMcpServers = [ordered]@{}
  foreach ($name in $MimoMcpNames) {
    if (-not $McpServerCatalog.Contains($name)) { continue }
    $src = $McpServerCatalog[$name]
    # Flatten command+args into MiMo's single argv array.
    $argv = [System.Collections.Generic.List[string]]::new()
    $argv.Add([string]$src['command'])
    foreach ($a in @($src['args'])) { $argv.Add([string]$a) }
    $MimoMcpServers[$name] = [ordered]@{
      type = 'local'
      command = $argv.ToArray()
      enabled = $true
      timeout = 120000
    }
  }
  $instructions = Join-Path $mimoHome "AGENTS.md"
  & $mimoMcpSetup -Servers $MimoMcpServers -ManagedNames @($ManagedMcpServerNames) -ConfigPath $mimoCfg -InstructionsPath $instructions
} elseif (-not $mimoPresent) {
  Note "MiMo Desktop not present - its MCP config stage was skipped."
} else {
  Warn "Missing $mimoMcpSetup - MiMoCode MCP server set left as-is."
}

# --------------------------------------------------------------------------
# 6f. Google Antigravity's OWN config (~/.gemini/config/mcp_config.json -> mcpServers).
# Antigravity schema: stdio uses command (string) + args (array) + env (map);
# remote Streamable HTTP uses url (string) + optional headers (map).
# --------------------------------------------------------------------------
Step "Wiring the MCP server set into Google Antigravity"
$agyMcpSetup = Join-Path $RepoPath "bin\configure-antigravity-mcps.ps1"
$agyHome = Join-Path $HOME ".gemini\config"
$agyCfg = Join-Path $agyHome "mcp_config.json"
$agyPresent = (Test-Path -LiteralPath $agyHome) -or (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA "agy\bin\agy.exe")) -or ($null -ne (Get-Command agy -ErrorAction SilentlyContinue))
if ($agyPresent -and (Test-Path -LiteralPath $agyMcpSetup)) {
  $AgyMcpServers = [ordered]@{}
  foreach ($name in $AntigravityMcpNames) {
    if (-not $McpServerCatalog.Contains($name)) { continue }
    $copy = [ordered]@{}
    foreach ($key in $McpServerCatalog[$name].Keys) { $copy[$key] = $McpServerCatalog[$name][$key] }
    # Remote Streamable HTTP entries in the shared catalog carry Claude's type='http';
    # Antigravity's schema uses url (+ optional headers) only.
    if ($copy.Contains('url')) { $null = $copy.Remove('type') }
    $AgyMcpServers[$name] = $copy
  }
  & $agyMcpSetup -Servers $AgyMcpServers -ManagedNames @($ManagedMcpServerNames) -ConfigPath $agyCfg
} elseif (-not $agyPresent) {
  Note "Google Antigravity not present - its MCP config stage was skipped."
} else {
  Warn "Missing $agyMcpSetup - Antigravity MCP server set left as-is."
}

# --------------------------------------------------------------------------
# Done + validation checklist
# --------------------------------------------------------------------------
Step "GLM server (local OpenCode, loopback only)"
# Installs the pinned OpenCode build, the canonical agents, the scheduled task, and
# the `ai-glm` command for PowerShell. It installs its own prerequisites (Git, Node,
# op, jq) via winget, so nothing here has to be done by hand. See docs/glm-opencode.md.
$glmSetup = Join-Path $RepoPath "bin\setup-opencode-glm.ps1"
if (Test-Path -LiteralPath $glmSetup) {
  try {
    & $glmSetup -RepoPath $RepoPath
    if ($LASTEXITCODE -ne 0) { throw "setup-opencode-glm.ps1 exited $LASTEXITCODE" }
    Ok "GLM runs locally: ai-glm is on PATH and the OpenCode server is healthy"
    # On a fresh machine the earlier ZCode install ran before GLM stored its key.
    if ($env:COMPUTERNAME -ne 't16') {
      & $gitBash (Join-Path $RepoPath 'bin\zcode-cli') key-login
      if ($LASTEXITCODE -ne 0) { Warn "ZCode CLI could not sign in with the stored GLM key." }
    }
  } catch {
    # Loud, not silent: say what broke and what still works.
    Warn "Local GLM setup did not complete: $($_.Exception.Message)"
    Warn "Re-run by hand:  & '$glmSetup'"
    Warn "Until then, GLM is only reachable by running ai-glm on the Ubuntu host over SSH."
  }
} else {
  Warn "Missing $glmSetup - pull the latest ai-devops and re-run."
}

# The Windows installer runs before the one-time service-account token exists.
# Complete Muse's credential setup here, after the token and runtime are ready.
# Keep Muse independent of GLM so a GLM setup failure cannot skip this stage.
Step "Muse protected reviewer"
$museSetup = Join-Path $RepoPath "bin\setup-opencode-muse.sh"
$museWrapper = Join-Path $RepoPath "bin\ai-muse"
foreach ($required in @($museSetup, $museWrapper)) {
  if (-not (Test-Path -LiteralPath $required)) { throw "Missing Muse setup component: $required" }
}
& $gitBash $museSetup
if ($LASTEXITCODE -ne 0) { throw "setup-opencode-muse.sh exited $LASTEXITCODE" }
$oldMuseCaller = $env:AI_MUSE_CALLER
try {
  $env:AI_MUSE_CALLER = 'installer'
  & $gitBash $museWrapper store-key --if-missing
  $storeExit = $LASTEXITCODE
} finally {
  $env:AI_MUSE_CALLER = $oldMuseCaller
}
if ($storeExit -ne 0) { throw "ai-muse store-key exited $storeExit" }
$museDoctor = & $gitBash $museWrapper doctor 2>&1
$museDoctorExit = $LASTEXITCODE
if ($museDoctorExit -eq 3 -and (($museDoctor -join "`n") -match "mothballed")) {
  Ok "Muse reviewer is mothballed; shared OpenRouter key store remains provisioned"
} elseif ($museDoctorExit -ne 0) {
  throw "ai-muse doctor exited $museDoctorExit"
} else {
  Ok "Muse protected reviewer is ready"
}

Step "DeepSeek reviewer (OpenRouter)"
# DeepSeek runs only through OpenRouter's cheapest reliable provider (route
# deepseek-openrouter); the direct DeepSeek API account is retired (2026-12-08).
# A provider or credit failure is a warning: the review chain falls back.
$deepseekReady = $true
foreach ($script in @("setup-deepseek-harness.sh", "setup-openrouter-registry.sh")) {
  & $gitBash (Join-Path $RepoPath "bin\$script")
  if ($LASTEXITCODE -ne 0) { $deepseekReady = $false; Warn "$script exited $LASTEXITCODE" }
}
if ($deepseekReady) {
  # The OpenRouter reviewer key (shared with Muse's OpenRouter route) comes from 1Password.
  $py = Get-Command python, python3 -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($py) { & $py.Source (Join-Path $RepoPath "bin\ai-second-opinion") muse store-key --route muse-openrouter --if-missing }
  if (-not $py -or $LASTEXITCODE -ne 0) { $deepseekReady = $false; Warn "OpenRouter reviewer key could not be stored" }
}
if ($deepseekReady) {
  # ai-deepseek-agent is a bash script (ai-second-opinion is Python, so Git Bash
  # cannot run it directly); its doctor defaults to deepseek-openrouter.
  & $gitBash (Join-Path $RepoPath "bin\ai-deepseek-agent") doctor --live --route deepseek-openrouter
  if ($LASTEXITCODE -ne 0) { $deepseekReady = $false; Warn "DeepSeek via OpenRouter live check exited $LASTEXITCODE" }
}
if ($deepseekReady) { Ok "DeepSeek reviewer (OpenRouter, cheapest reliable provider) is ready" }
else { Warn "DeepSeek reviewer is not ready; reviews fall back to other reviewers" }

# Retired: bin\ai-glm-agent.ps1 (GLM inside a Claude Code child process). Remove any
# leftover PATH shim so a stale command cannot linger.
foreach ($stale in @((Join-Path $env:USERPROFILE ".local\bin\ai-glm-agent.cmd"),
                     (Join-Path $RepoPath "bin\ai-glm-agent.ps1"))) {
  if (Test-Path -LiteralPath $stale) { Remove-Item -Force -LiteralPath $stale; Note "removed retired $stale" }
}

Step "Done"
Write-Host "Setup summary:"
Write-Host "  token file : $TokenFile   (user-only)"
Write-Host "  references : $McpEnv"
Write-Host "  launcher   : $Launcher"
Write-Host "  remote launcher: $RemoteLauncher"
Write-Host "  ssh key    : $keyPath (+ .pub)"
Write-Host "  ssh config : $aidevConf (Included from ~/.ssh/config)"
Write-Host ""
Write-Host "Validate on this machine:" -ForegroundColor Cyan
Write-Host "  1. Run:  op run --env-file `"$McpEnv`" -- cmd /c echo ok"
Write-Host "     (should print 'ok' with no auth error)"
Write-Host "  2. Run:  cmd /c `"$RemoteLauncher`" https://mcp.designflow.app/mcp op://vibe_coding/f335s4oy3m6n74jmwj74hunrtu/devops_token"
Write-Host "     (mcp-remote should start and authenticate; Ctrl+C to stop)"
Write-Host "  3. Run:  ssh vps whoami   (should print 'root'; first cloudflared use may open a browser to sign in)"
Write-Host "  4. Fully quit and reopen Claude Desktop (MCP servers only re-read config on a full restart)."
Write-Host "  5. Confirm these MCPs show connected: $($ClaudeDesktopMcpServers.Keys -join ', ')"
Write-Host "  6. Ask Claude or Codex: 'Ask GLM for a read-only second opinion.'"
Write-Host ""
Write-Host "One manual step this script cannot do for you:" -ForegroundColor Yellow
Write-Host "  Windows-MCP is a Claude Desktop EXTENSION, not a config entry, so it must be"
Write-Host "  installed from the UI: Settings -> Extensions -> 'Windows MCP' -> Install,"
Write-Host "  then fully quit and reopen Claude Desktop. (Its dependency, uv, is already"
Write-Host "  installed by this script.)"
