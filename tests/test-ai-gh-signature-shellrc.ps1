$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Script = Join-Path $RepoRoot 'bin\ai-gh-signature-shellrc.ps1'
if ($env:OS -eq 'Windows_NT') {
    $Bash = @(
        $(if ($env:ProgramFiles) { Join-Path $env:ProgramFiles 'Git\bin\bash.exe' }),
        'C:\Program Files\Git\bin\bash.exe'
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
    if (-not $Bash) { Write-Host 'SKIP: Git Bash is unavailable.'; exit 0 }
} else { $Bash = (Get-Command bash).Source }
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('ai-gh-sig-test-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
    $rc = Join-Path $tmp '.bashrc'
    [IO.File]::WriteAllText($rc, "echo keep`n")
    Remove-Item Env:BASH_ENV -ErrorAction SilentlyContinue
    $env:AI_GH_SIG_CODEX_INDEX = Join-Path $tmp 'missing-index.jsonl'
    $env:AI_GH_SIG_ANTIGRAVITY_DIR = Join-Path $tmp 'missing-antigravity'
    foreach ($id in @('CLAUDE_CODE_SESSION_ID', 'MIMO_SESSION_ID', 'ZCODE_SESSION_ID',
                      'CODEX_THREAD_ID', 'CODEX_SESSION_ID', 'ANTIGRAVITY_CONVERSATION_ID', 'AGY_CONVERSATION_ID')) {
        Remove-Item "Env:$id" -ErrorAction SilentlyContinue
    }
    $env:AI_SIG_TEST_PYTHON = & $Bash -c 'for py in python3 python; do if $py --version >/dev/null 2>&1; then command -v $py; break; fi; done'
    if (-not $env:AI_SIG_TEST_PYTHON) { throw 'FAIL: Python is unavailable' }
    [IO.File]::WriteAllText((Join-Path $tmp 'python3'), "#!/bin/bash`nexit 1`n")
    $pythonShim = @'
#!/bin/bash
exec "$AI_SIG_TEST_PYTHON" "$@"
'@ -replace "`r`n", "`n"
    [IO.File]::WriteAllText((Join-Path $tmp 'python'), $pythonShim + "`n")
    $tmpPosix = $tmp -replace '\\', '/'
    & $Bash -c "chmod +x '$tmpPosix/python3' '$tmpPosix/python'"
    if ($LASTEXITCODE -ne 0) { throw 'FAIL: could not prepare Python fixtures' }
    $env:PATH = "$tmp$([IO.Path]::PathSeparator)$env:PATH"
    & $Bash -c 'python3 --version >/dev/null 2>&1'
    if ($LASTEXITCODE -ne 1) { throw 'FAIL: failing python3 fixture was not selected' }
    $claude = Join-Path $tmp 'settings.json'
    [IO.File]::WriteAllText($claude, '{"theme":"dark","env":{"KEEP":"1"}}')
    & $Script -BashRc $rc -BashEnvScope Process -ClaudeSettings $claude | Out-Null
    & $Script -BashRc $rc -BashEnvScope Process -ClaudeSettings $claude | Out-Null
    $cs = Get-Content -Raw -LiteralPath $claude | ConvertFrom-Json
    if ($cs.env.BASH_ENV -ne $env:BASH_ENV -or $cs.env.KEEP -ne '1' -or $cs.theme -ne 'dark') { throw 'FAIL: Claude settings env not registered' }
    $text = [IO.File]::ReadAllText($rc)
    if (([regex]::Matches($text, 'ai-devops gh-signature \(managed')).Count -ne 1) { throw 'FAIL: block not exactly once' }
    if (-not $text.StartsWith("echo keep`n")) { throw 'FAIL: existing content changed' }
    $out = & $Bash -c 'printenv AI_GH_SIGNATURE'
    if ($out -notlike 'Posted by Claude chat unknown on *') { throw "FAIL: fallback signature was '$out'" }
    $env:AI_GH_SIGNATURE = $out
    $env:CODEX_SESSION_ID = '01a011c9-7fb6-7213-a61e-06cee388789d'
    $out = & $Bash -c 'printenv AI_GH_SIGNATURE'
    if ($out -notlike 'Posted by Codex chat (01a011c9) on *') { throw "FAIL: Codex signature was '$out'" }
    Remove-Item Env:CODEX_SESSION_ID
    foreach ($id in @('ANTIGRAVITY_CONVERSATION_ID', 'AGY_CONVERSATION_ID')) {
        Set-Item "Env:$id" '924f9fa3-bca1-45f6-9d16-bca73a6defca'
        $out = & $Bash -c 'printenv AI_GH_SIGNATURE'
        if ($out -notlike 'Posted by Antigravity chat (924f9fa3) on *') { throw "FAIL: $id produced '$out'" }
        Remove-Item "Env:$id"
    }
    Write-Output 'PASS test-ai-gh-signature-shellrc'
} finally { Remove-Item -Recurse -Force -LiteralPath $tmp }
