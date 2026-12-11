$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Script = Join-Path $RepoRoot 'bin\ai-gh-signature-shellrc.ps1'
$GitBash = @(
    $(if ($env:ProgramFiles) { Join-Path $env:ProgramFiles 'Git\bin\bash.exe' }),
    'C:\Program Files\Git\bin\bash.exe'
) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
if (-not $GitBash) { Write-Host 'SKIP: Git Bash is unavailable.'; exit 0 }
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('ai-gh-sig-test-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
    $rc = Join-Path $tmp '.bashrc'
    [IO.File]::WriteAllText($rc, "echo keep`n")
    & $Script -BashRc $rc | Out-Null
    & $Script -BashRc $rc | Out-Null
    $text = [IO.File]::ReadAllText($rc)
    if (([regex]::Matches($text, 'ai-devops gh-signature \(managed')).Count -ne 1) { throw 'FAIL: block not exactly once' }
    if (-not $text.StartsWith("echo keep`n")) { throw 'FAIL: existing content changed' }
    $rcPosix = $rc -replace '\\', '/'
    $out = & $GitBash -c "unset CLAUDE_CODE_SESSION_ID MIMO_SESSION_ID CODEX_THREAD_ID ZCODE_SESSION_ID; . '$rcPosix' >/dev/null; echo `$AI_GH_SIGNATURE | tr ' ' _"
    if ($out -notlike 'Posted_by_Claude_chat_unknown_on_*') { throw "FAIL: fallback signature was '$out'" }
    Write-Output 'PASS test-ai-gh-signature-shellrc'
} finally { Remove-Item -Recurse -Force -LiteralPath $tmp }
