# ai-gh-signature-shellrc.ps1 - Windows counterpart of the signature lines in
# bin/setup-secrets.sh (Ubuntu only). Adds a managed block to Git Bash's
# ~/.bashrc and registers the same signature setup for noninteractive Bash.
# The signature is built by bin/ai-gh-signature from the installed checkout.
param(
    [string]$BashRc = (Join-Path $HOME '.bashrc'),
    [string]$RepoPath = (Split-Path -Parent $PSScriptRoot),
    [ValidateSet('User', 'Process')][string]$BashEnvScope = 'User',
    # Claude Code shells keep only PATH from the profile and inherit the app's
    # launch environment, so a new user BASH_ENV misses them until the app
    # restarts. Its settings env reaches every new session.
    [string]$ClaudeSettings = (Join-Path $HOME '.claude\settings.json')
)
$ErrorActionPreference = 'Stop'
$begin = '# >>> ai-devops gh-signature (managed by bin/ai-gh-signature-shellrc.ps1) >>>'
$end = '# <<< ai-devops gh-signature <<<'
$sig = (Join-Path $RepoPath 'bin\ai-gh-signature') -replace '\\', '/'
$startupFile = [IO.Path]::GetFullPath("$BashRc.ai-devops-sig")
$startupPath = $startupFile -replace '\\', '/'
if ($sig.Contains("'") -or $startupPath.Contains("'")) { throw 'Unsupported signature setup path containing an apostrophe.' }
$bashEnv = [Environment]::GetEnvironmentVariable('BASH_ENV', $BashEnvScope)
$inheritedBashEnv = $env:BASH_ENV

$startup = @"
export AI_GH_SIGNATURE="Posted by Claude chat `${CLAUDE_CODE_SESSION_ID:-unknown} on `$(hostname 2>/dev/null || echo unknown)"
if [ -n "`${MIMO_SESSION_ID:-}`${CLAUDE_CODE_SESSION_ID:-}`${CODEX_THREAD_ID:-}`${CODEX_SESSION_ID:-}`${ZCODE_SESSION_ID:-}`${ANTIGRAVITY_CONVERSATION_ID:-}`${AGY_CONVERSATION_ID:-}" ] && [ -f '$sig' ]; then
  for _ai_name in python3 python; do
    _ai_python="`$(type -P "`$_ai_name" 2>/dev/null)" || continue
    case "`${_ai_python,,}" in */windowsapps/*) continue ;; esac
    if _ai_sig="`$(BASH_ENV= "`$_ai_python" '$sig' 2>/dev/null)" && [ -n "`$_ai_sig" ]; then
      export AI_GH_SIGNATURE="`$_ai_sig"
      break
    fi
  done
  unset _ai_sig _ai_name _ai_python
fi
"@ -replace "`r`n", "`n"
if (!(Test-Path -LiteralPath $startupFile) -or [IO.File]::ReadAllText($startupFile) -cne ($startup + "`n")) {
    [IO.File]::WriteAllText($startupFile, $startup + "`n", (New-Object Text.UTF8Encoding $false))
}
$block = @"
$begin
. '$startupPath'
$end
"@ -replace "`r`n", "`n"
$current = if (Test-Path -LiteralPath $BashRc) { [IO.File]::ReadAllText($BashRc) } else { '' }
$pattern = '(?s)' + [regex]::Escape($begin) + '.*?' + [regex]::Escape($end) + '\r?\n?'
$rest = [regex]::Replace($current, $pattern, '')
$updated = $(if ($rest -and -not $rest.EndsWith("`n")) { $rest + "`n" } else { $rest }) + $block + "`n"
if ($updated -ne $current) {
    if ($current) { Copy-Item -LiteralPath $BashRc -Destination "$BashRc.ai-devops-sig.bak" -Force }
    [IO.File]::WriteAllText($BashRc, $updated, (New-Object Text.UTF8Encoding $false))
    Write-Output "Installed the GitHub signature block in $BashRc"
} else { Write-Output "GitHub signature block already current in $BashRc" }
if (!$bashEnv) {
    [Environment]::SetEnvironmentVariable('BASH_ENV', $startupPath, $BashEnvScope)
} elseif ($bashEnv -cne $startupPath) {
    Write-Warning 'BASH_ENV already points to another startup file. The signature block was installed for interactive Bash only.'
}
if ($ClaudeSettings) {
    $settings = if (Test-Path -LiteralPath $ClaudeSettings) {
        [IO.File]::ReadAllText($ClaudeSettings, [Text.Encoding]::UTF8) | ConvertFrom-Json
    } else { [pscustomobject]@{} }
    $claudeBashEnv = $settings.env.BASH_ENV
    if (!$claudeBashEnv -and (
        ($inheritedBashEnv -and $inheritedBashEnv -cne $startupPath) -or
        ($bashEnv -and $bashEnv -cne $startupPath)
    )) {
        Write-Warning 'Claude Code may inherit a custom BASH_ENV. Its settings were left unchanged.'
        return
    }
    if (!$claudeBashEnv -or $claudeBashEnv -like '*/.ai-gh-signature-env.sh') {
        if (-not $settings.env) { $settings | Add-Member -NotePropertyName env -NotePropertyValue ([pscustomobject]@{}) -Force }
        $settings.env | Add-Member -NotePropertyName BASH_ENV -NotePropertyValue $startupPath -Force
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($ClaudeSettings))) | Out-Null
        [IO.File]::WriteAllText($ClaudeSettings, ($settings | ConvertTo-Json -Depth 100) + "`n", (New-Object Text.UTF8Encoding $false))
        Write-Output "Registered the signature startup file for Claude Code shells in $ClaudeSettings"
    } elseif ($claudeBashEnv -cne $startupPath) {
        Write-Warning 'Claude Code settings already set BASH_ENV to another file; Claude shells may lack the signature.'
    }
}
