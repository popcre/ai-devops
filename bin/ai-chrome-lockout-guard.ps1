# ai-chrome-lockout-guard.ps1 - install, check or remove the Chrome account-lockout
# guard (tools/chrome-seed/pw-chrome-seed.cjs) for the current Windows user.
# Run by bin/install-ai-devops-windows.ps1 on every install; idempotent.
# Owner, limits and retirement: docs/chrome-lockout-guard.md (popcre/ai-devops#3839).
param(
    [switch]$Check,
    [switch]$Remove,
    [string]$InstallDir = (Join-Path $HOME '.ai-devops\chrome-seed'),
    [ValidateSet('User', 'Process')][string]$EnvScope = 'User',
    # Programs inherit the environment of the app that started them, and a change
    # made over SSH never reaches the signed-in desktop. Claude Code applies its
    # settings env to every shell it starts, so the entry goes there as well.
    [string]$ClaudeSettings = (Join-Path $HOME '.claude\settings.json')
)
$ErrorActionPreference = 'Stop'
$source = Join-Path (Split-Path -Parent $PSScriptRoot) 'tools/chrome-seed/pw-chrome-seed.cjs'
$target = [IO.Path]::GetFullPath((Join-Path $InstallDir 'pw-chrome-seed.cjs'))

# Forward slashes: inside quotes Node reads a backslash as an escape.
$nodePath = $target -replace '\\', '/'
if ($nodePath -match '\s') { $nodePath = '"' + $nodePath + '"' }
$ours = "--require $nodePath"

# Everything except our own entry, in either slash style, is someone else's: keep it.
function Get-OtherOptions([string]$Value) {
    $entry = '(?:^|\s+)(?:--require|-r)(?:\s+|=)(?:"[^"]*pw-chrome-seed\.cjs"|[^\s"]*pw-chrome-seed\.cjs)(?=\s|$)'
    return ([regex]::Replace($Value, $entry, '')).Trim()
}
function Set-UserOptions([string]$Value) {
    [Environment]::SetEnvironmentVariable('NODE_OPTIONS', $(if ($Value) { $Value } else { $null }), $EnvScope)
}
function Set-ClaudeOptions([string]$Value) {
    if ($Value) {
        if (-not $settings.env) { $settings | Add-Member -NotePropertyName env -NotePropertyValue ([pscustomobject]@{}) -Force }
        $settings.env | Add-Member -NotePropertyName NODE_OPTIONS -NotePropertyValue $Value -Force
    } else { $settings.env.PSObject.Properties.Remove('NODE_OPTIONS') }
    if ((Test-Path -LiteralPath $ClaudeSettings) -and -not (Test-Path -LiteralPath "$ClaudeSettings.aidevops.bak")) {
        Copy-Item -LiteralPath $ClaudeSettings -Destination "$ClaudeSettings.aidevops.bak"
    }
    $temp = "$ClaudeSettings.$PID.tmp"
    [IO.File]::WriteAllText($temp, ($settings | ConvertTo-Json -Depth 100) + "`n", (New-Object Text.UTF8Encoding $false))
    Move-Item -LiteralPath $temp -Destination $ClaudeSettings -Force
}

$current = [string][Environment]::GetEnvironmentVariable('NODE_OPTIONS', $EnvScope)
$others = Get-OtherOptions $current
# No Claude folder means Claude Code is not used here. A settings file that does
# not parse stops the script before anything is changed.
$settings = $null
$claudeCurrent = ''
if (Test-Path -LiteralPath (Split-Path -Parent $ClaudeSettings) -PathType Container) {
    $settings = if (Test-Path -LiteralPath $ClaudeSettings) {
        [IO.File]::ReadAllText($ClaudeSettings, [Text.Encoding]::UTF8) | ConvertFrom-Json
    } else { [pscustomobject]@{} }
    if ($settings -isnot [pscustomobject]) { throw "$ClaudeSettings is not a JSON object; nothing was changed." }
    $claudeCurrent = [string]$settings.env.NODE_OPTIONS
}

if ($Remove) {
    if ($others -cne $current) { Set-UserOptions $others }
    $claudeOthers = Get-OtherOptions $claudeCurrent
    if ($claudeOthers -cne $claudeCurrent) { Set-ClaudeOptions $claudeOthers }
    # A program still running with the old value fails to start Node if the file is gone.
    Write-Output "Chrome lockout guard switched off. Delete $InstallDir only after the next restart."
    exit 0
}

if (-not $others -and $EnvScope -eq 'User') {
    # A user value hides the computer-wide one, so carry that along.
    $others = ([string][Environment]::GetEnvironmentVariable('NODE_OPTIONS', 'Machine')).Trim()
}
$wanted = "$others $ours".Trim()
# Claude's value replaces the inherited one: keep its own options, else use the user's.
$claudeOthers = Get-OtherOptions $claudeCurrent
$claudeWanted = if ($claudeOthers) { "$claudeOthers $ours" } else { $wanted }

$fileOk = (Test-Path -LiteralPath $target -PathType Leaf) -and
    ([IO.File]::ReadAllText($target) -ceq [IO.File]::ReadAllText($source))
$userOk = $current -ceq $wanted
$claudeOk = ($null -eq $settings) -or ($claudeCurrent -ceq $claudeWanted)

if ($Check) {
    if ($fileOk -and $userOk -and $claudeOk) { Write-Output 'OK Chrome lockout guard installed'; exit 0 }
    Write-Output "DRIFT Chrome lockout guard (file current: $fileOk, user setting: $userOk, Claude setting: $claudeOk)"
    exit 1
}
if ($fileOk -and $userOk -and $claudeOk) { Write-Output 'Chrome lockout guard already current'; exit 0 }

# The file goes first and is swapped in whole: a NODE_OPTIONS entry that names a
# missing or half-written file stops every Node program on the computer.
if (-not $fileOk) {
    [IO.Directory]::CreateDirectory($InstallDir) | Out-Null
    $temp = "$target.$PID.tmp"
    Copy-Item -LiteralPath $source -Destination $temp -Force
    Move-Item -LiteralPath $temp -Destination $target -Force
}
$node = Get-Command node -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($node) {
    $saved = $env:NODE_OPTIONS
    try {
        foreach ($value in @($wanted, $claudeWanted) | Select-Object -Unique) {
            $env:NODE_OPTIONS = $value
            & $node.Source -e 'process.exit(0)'
            if ($LASTEXITCODE -ne 0) { throw "Node does not start with NODE_OPTIONS=$value; the settings were left unchanged." }
        }
    } finally { $env:NODE_OPTIONS = $saved }
}
if (-not $userOk) { Set-UserOptions $wanted }
if (-not $claudeOk) { Set-ClaudeOptions $claudeWanted }
Write-Output 'Chrome lockout guard installed. Apps already open, other than Claude Code, need a restart to use it.'
exit 0
