# Offline suite for bin/ai-chrome-lockout-guard.ps1 and tools/chrome-seed/pw-chrome-seed.cjs.
# Process scope and a temporary folder only: never touches this computer's settings.
$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Script = Join-Path $RepoRoot 'bin/ai-chrome-lockout-guard.ps1'
$Source = Join-Path $RepoRoot 'tools/chrome-seed/pw-chrome-seed.cjs'
$savedOptions = $env:NODE_OPTIONS
$savedLocal = $env:LOCALAPPDATA
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('ai chrome guard ' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
function Assert([bool]$Ok, [string]$Why) { if (-not $Ok) { throw "FAIL: $Why" } }
function Invoke-Guard([string]$Dir, [hashtable]$Extra = @{}) {
    $script:out = & $Script -InstallDir $Dir -EnvScope Process -ClaudeSettings $claude @Extra
    $script:code = $LASTEXITCODE
}
$claude = Join-Path $tmp 'no-claude/settings.json'
try {
    # Installer: the folder name has spaces, so the path must be quoted.
    $dir = Join-Path $tmp 'install here'
    $file = (Join-Path $dir 'pw-chrome-seed.cjs') -replace '\\', '/'
    $ours = '--require "' + $file + '"'
    Remove-Item Env:NODE_OPTIONS -ErrorAction SilentlyContinue
    Invoke-Guard $dir @{ Check = $true }
    Assert ($code -eq 1) 'check passed before install'
    Invoke-Guard $dir
    Assert ($code -eq 0 -and $env:NODE_OPTIONS -ceq $ours) "fresh install set '$env:NODE_OPTIONS'"
    Invoke-Guard $dir
    Assert ($out -like '*already current*' -and $env:NODE_OPTIONS -ceq $ours) 'second install was not a no-op'
    Invoke-Guard $dir @{ Check = $true }
    Assert ($code -eq 0) 'check failed after install'
    [IO.File]::AppendAllText($file, '// drift')
    Invoke-Guard $dir @{ Check = $true }
    Assert ($code -eq 1) 'check missed a changed file'
    Invoke-Guard $dir
    Assert ([IO.File]::ReadAllText($file) -ceq [IO.File]::ReadAllText($Source)) 'changed file was not repaired'

    # Other people's options survive, and the old hand-installed entry is replaced.
    $env:NODE_OPTIONS = '--max-old-space-size=4096 --require C:\Users\x\.ai-devops\chrome-seed\pw-chrome-seed.cjs --no-deprecation'
    Invoke-Guard $dir
    Assert ($env:NODE_OPTIONS -ceq "--max-old-space-size=4096 --no-deprecation $ours") "merge gave '$env:NODE_OPTIONS'"
    Invoke-Guard $dir @{ Remove = $true }
    Assert ($env:NODE_OPTIONS -ceq '--max-old-space-size=4096 --no-deprecation') 'remove changed other options'
    Assert (Test-Path -LiteralPath $file) 'remove deleted a file running programs still need'

    # Claude Code settings: other values, including non-ASCII ones, survive.
    Assert (-not (Test-Path -LiteralPath (Split-Path -Parent $claude))) 'created a Claude folder on a computer without one'
    $claude = Join-Path $tmp 'settings.json'
    $accent = "caf$([char]0x00e9)"
    [IO.File]::WriteAllText($claude, '{"theme":"dark","list":["one"],"env":{"KEEP":"' + $accent + '","NODE_OPTIONS":"--trace-warnings"}}', (New-Object Text.UTF8Encoding $false))
    Remove-Item Env:NODE_OPTIONS -ErrorAction SilentlyContinue
    Invoke-Guard $dir
    $text = [IO.File]::ReadAllText($claude)
    $json = $text | ConvertFrom-Json
    Assert ($json.env.NODE_OPTIONS -ceq "--trace-warnings $ours" -and $env:NODE_OPTIONS -ceq $ours) "Claude setting is '$($json.env.NODE_OPTIONS)'"
    Assert ($json.theme -eq 'dark' -and $json.env.KEEP -ceq $accent -and $json.list -is [array]) 'other Claude settings changed'
    Invoke-Guard $dir
    Assert ([IO.File]::ReadAllText($claude) -ceq $text) 'second install rewrote the Claude settings'
    Invoke-Guard $dir @{ Remove = $true }
    $json = [IO.File]::ReadAllText($claude) | ConvertFrom-Json
    Assert ($json.env.NODE_OPTIONS -ceq '--trace-warnings' -and -not $env:NODE_OPTIONS) 'remove left a guard entry behind'
    [IO.File]::WriteAllText($claude, '{broken')
    $refused = $false
    try { Invoke-Guard $dir } catch { $refused = $true }
    Assert ($refused -and [IO.File]::ReadAllText($claude) -ceq '{broken' -and -not $env:NODE_OPTIONS) 'a broken Claude settings file was not left alone'
    $claude = Join-Path $tmp 'no-claude/settings.json'

    $node = Get-Command node -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $node) { Write-Output 'PASS installer checks; SKIP preload checks (no Node)'; return }

    $env:NODE_OPTIONS = '--not-a-node-option'
    $refused = $false
    try { Invoke-Guard $dir 2>$null } catch { $refused = $true }
    Assert ($refused -and $env:NODE_OPTIONS -ceq '--not-a-node-option') 'a setting that breaks Node was written'
    Remove-Item Env:NODE_OPTIONS

    # Preload behavior, without starting a browser.
    $env:LOCALAPPDATA = Join-Path $tmp 'local'
    $probe = Join-Path $tmp 'probe.mjs'
    [IO.File]::WriteAllText($probe, @'
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { promisify } from 'node:util';
import cp, { spawn, execFile } from 'node:child_process';
const root = process.argv[2];
const chrome = path.join(root, 'absent', 'chrome.exe');
const state = (d) => path.join(d, 'Local State');
const run = (fn, cmd, dir) => new Promise((r) => fn(cmd, [`--user-data-dir=${dir}`]).on('error', r).on('exit', r));
const fresh = (n) => fs.mkdtempSync(path.join(root, n));

const a = fresh('a');
await run(spawn, chrome, a);
let pm = JSON.parse(fs.readFileSync(state(a), 'utf8')).password_manager;
assert.equal(pm.os_password_blank, false);
const ms = Number(BigInt(pm.os_password_last_changed) / 1000n - 11644473600000n);
assert.ok(Math.abs(Date.now() - ms) < 60000, 'time is in Chrome format');

const b = path.join(root, 'not', 'created', 'yet');
await run(cp.execFile, chrome, b);
assert.ok(fs.existsSync(state(b)), 'missing profile folder is prepared');

const c = fresh('c');
fs.writeFileSync(state(c), 'mine');
await run(spawn, chrome, c);
assert.equal(fs.readFileSync(state(c), 'utf8'), 'mine', 'existing profile is untouched');

const d = fresh('d');
await run(spawn, path.join(root, 'absent', 'notchrome.exe'), d);
assert.ok(!fs.existsSync(state(d)), 'other programs are ignored');

const real = path.join(process.env.LOCALAPPDATA, 'Google', 'Chrome', 'User Data');
fs.mkdirSync(real, { recursive: true });
fs.writeFileSync(state(real), JSON.stringify({ password_manager: { os_password_blank: true } }));
const e = fresh('e');
await promisify(execFile)(chrome, [`--user-data-dir=${e}`]).catch(() => {});
pm = JSON.parse(fs.readFileSync(state(e), 'utf8')).password_manager;
assert.equal(pm.os_password_blank, true, 'real Chrome answer is used');

const r = await promisify(execFile)(process.execPath, ['-p', '1']);
assert.equal(r.stdout.trim(), '1', 'promisified execFile keeps { stdout, stderr }');
'@)
    & $node.Source --require $Source $probe $tmp
    Assert ($LASTEXITCODE -eq 0) 'preload checks failed'
    Write-Output 'PASS test-ai-chrome-lockout-guard'
} finally {
    $env:NODE_OPTIONS = $savedOptions
    $env:LOCALAPPDATA = $savedLocal
    Remove-Item -Recurse -Force -LiteralPath $tmp
}
