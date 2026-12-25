$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$root = Split-Path -Parent $PSScriptRoot
$script = Join-Path $root 'tools/memory/build-private-hub.ps1'
$temp = Join-Path ([System.IO.Path]::GetTempPath()) ("ai-memory-union-" + [guid]::NewGuid())
try {
    $public = Join-Path $temp 'public'
    $machineA = Join-Path $temp 'machine-a'
    $machineB = Join-Path $temp 'machine-b'
    $hub = Join-Path $temp 'hub'
    New-Item -ItemType Directory -Path (Join-Path $public 'sample'),
        (Join-Path $machineA 'C--repos-sample'),
        (Join-Path $machineB '-worksp-sample/memory'), $hub -Force | Out-Null
    '# old index' | Set-Content (Join-Path $public 'sample/MEMORY.md')
    'public' | Set-Content (Join-Path $public 'sample/public.md')
    'machine a' | Set-Content (Join-Path $machineA 'C--repos-sample/a.md')
    'machine b' | Set-Content (Join-Path $machineB '-worksp-sample/memory/b.md')
    "public.md`t2026-08-21`twritten tombstone" |
        Set-Content (Join-Path $machineA 'C--repos-sample/.forgotten')

    & $script -HubPath $hub -PublicMemoryPath $public -MachineSource @(
        "a|FlatSlugs|$machineA",
        "b|ProjectSlugs|$machineB"
    ) | Out-Null

    $project = Join-Path $hub 'memory/sample'
    if (Test-Path (Join-Path $project 'public.md')) { throw 'tombstoned fact survived' }
    if (-not (Test-Path (Join-Path $project 'a.md'))) { throw 'machine A fact missing' }
    if (-not (Test-Path (Join-Path $project 'b.md'))) { throw 'machine B fact missing' }
    $index = Get-Content (Join-Path $project 'MEMORY.md') -Raw
    if ($index -notmatch '\(a\.md\)' -or $index -notmatch '\(b\.md\)') { throw 'index did not cover union' }
    if ($index -match '\(public\.md\)') { throw 'index retained tombstoned fact' }

    $bash = 'C:\Program Files\Git\bin\bash.exe'
    if (Test-Path -LiteralPath $bash) {
        $hubUnix = (& 'C:\Program Files\Git\usr\bin\cygpath.exe' -u $hub).Trim()
        & $bash (Join-Path $root 'bin/ai-memory-health') --repo-root $hubUnix --hub-only --index-only | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'ai-memory-health rejected the rebuilt hub indexes' }
    }

    # Every shape is assembled here so this public file holds none (#3981).
    # The "was-" group was refused before the shared file existed and must stay
    # refused; the rest comes from the shared samples.
    $shapes = [ordered]@{
        'was-onepassword' = 'ops' + '_' + 'Ab1' * 7
        'was-github' = 'gh' + 'p_' + 'abcdefghijklmnopqrstuvwxyz123456'
        'was-github-pat' = 'github' + '_pat_' + 'Ab1' * 7
        'was-aws' = 'AK' + 'IA' + 'Q7' * 8
        'was-private-key' = '-----BEGIN' + ' RSA PRIVATE KEY'
        'was-slack' = 'xo' + 'xb-' + 'Ab1-' * 3
        'was-ai-key' = 's' + 'k-' + 'Ab1' * 7
        'was-any-case' = 'S' + 'K-' + 'AB1' * 7
        'was-jwt' = 'ey' + 'J' + 'Ab1' * 7 + '.' + 'Ab1' * 7 + '.x'
    }
    $number = 0
    foreach ($line in Get-Content -LiteralPath (Join-Path $PSScriptRoot 'credential-samples.tsv')) {
        if ($line -match '^\s*(#|$)') { continue }
        $kind, $recipe = $line.Split("`t", 2)
        # One near miss is a public JWT, which this stricter scan always refused.
        if ($kind -eq 'near') { continue }
        $number++
        $shapes["$kind-$number"] = -join ($recipe.Split('+') | ForEach-Object {
            if ($_ -match '^(.*)\*(\d+)$') { $Matches[1] * [int]$Matches[2] } else { $_ }
        })
    }
    if ($number -lt 20) { throw "only $number shared samples were read" }
    $leak = Join-Path $machineA 'C--repos-sample/leak.md'
    foreach ($kind in $shapes.Keys) {
        "value: $($shapes[$kind])" | Set-Content $leak
        $blocked = $false
        try {
            & $script -HubPath (Join-Path $temp "hub-$kind") -PublicMemoryPath $public -MachineSource "a|FlatSlugs|$machineA" 2>$null | Out-Null
        } catch { $blocked = $_.Exception.Message -match 'Secret-pattern scan blocked' }
        if (-not $blocked) { throw "secret-pattern fixture did not block publication: $kind" }
    }
    Write-Output 'PASS: private memory union preserves facts, honors tombstones, indexes all facts, and blocks secret patterns'
} finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
