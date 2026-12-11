# ai-gh-signature-shellrc.ps1 - Windows counterpart of the signature lines in
# bin/setup-secrets.sh (Ubuntu only). Adds a managed block to Git Bash's
# ~/.bashrc that exports $AI_GH_SIGNATURE (docs/standing-rules-details.md,
# "GitHub signature"), built by bin/ai-gh-signature from the INSTALLED
# checkout. Idempotent; replaces an earlier copy of the block.
param(
    [string]$BashRc = (Join-Path $HOME '.bashrc'),
    [string]$RepoPath = (Split-Path -Parent $PSScriptRoot)
)
$ErrorActionPreference = 'Stop'
$begin = '# >>> ai-devops gh-signature (managed by bin/ai-gh-signature-shellrc.ps1) >>>'
$end = '# <<< ai-devops gh-signature <<<'
$sig = (Join-Path $RepoPath 'bin\ai-gh-signature') -replace '\\', '/'
if ($sig.Contains("'")) { throw "Unsupported repository path: $RepoPath" }
$block = @"
$begin
export AI_GH_SIGNATURE="Posted by Claude chat `${CLAUDE_CODE_SESSION_ID:-unknown} on `$(hostname 2>/dev/null || echo unknown)"
if [ -n "`${MIMO_SESSION_ID:-}`${CLAUDE_CODE_SESSION_ID:-}`${CODEX_THREAD_ID:-}`${ZCODE_SESSION_ID:-}" ] && [ -f '$sig' ]; then
  _ai_py="`$(command -v python3 2>/dev/null || command -v python 2>/dev/null || true)"
  [ -n "`$_ai_py" ] && _ai_sig="`$("`$_ai_py" '$sig' 2>/dev/null)" && [ -n "`$_ai_sig" ] && export AI_GH_SIGNATURE="`$_ai_sig"
  unset _ai_py _ai_sig
fi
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
