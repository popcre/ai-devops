$ErrorActionPreference = 'Stop'
$Script = Join-Path (Split-Path -Parent $PSScriptRoot) 'bin\ai-retire-launchers.ps1'
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('ai-retire-test-' + [guid]::NewGuid())
$bin = Join-Path $tmp 'bin'; $bak = Join-Path $tmp 'bak'
New-Item -ItemType Directory -Path $bin | Out-Null
try {
    $cat = Join-Path $tmp 'catalog.tsv'
    [IO.File]::WriteAllText($cat, "# header`nkeep-a`tbin/a`tbash+cmd`nkeep-b`tbin/b`tbash+cmd`n")
    $managed = "#!/usr/bin/env bash`n# Managed by ai-devops install-machine-tools.ps1.`n"
    foreach ($n in 'keep-a', 'keep-a.cmd', 'old-tool', 'old-tool.cmd') { [IO.File]::WriteAllText((Join-Path $bin $n), $managed) }
    [IO.File]::WriteAllText((Join-Path $bin 'user-tool'), "#!/bin/sh`necho mine`n")
    # Simulate Windows refusing the second move after the first succeeded.
    $script:moveCount = 0
    function Move-Item($LiteralPath, $Destination) {
        $script:moveCount++
        if ($script:moveCount -eq 2) { throw 'Simulated Windows launcher lock' }
        Microsoft.PowerShell.Management\Move-Item -LiteralPath $LiteralPath -Destination $Destination
    }
    try {
        & $Script -Target $bin -CatalogPath $cat -BackupRoot $bak | Out-Null
        throw 'FAIL: second move did not stop retirement'
    } catch {
        if ($_.Exception.Message -ne 'Simulated Windows launcher lock') { throw }
    } finally {
        Remove-Item Function:\Move-Item
    }
    foreach ($n in 'old-tool', 'old-tool.cmd') {
        if ([IO.File]::ReadAllText((Join-Path $bin $n)) -cne $managed) { throw "FAIL: $n was not restored" }
    }
    if (@(Get-ChildItem $bak -Recurse -File).Count) { throw 'FAIL: rollback left files in backup' }
    & $Script -Target $bin -CatalogPath $cat -BackupRoot $bak | Out-Null
    $left = (Get-ChildItem $bin -File | % Name | sort) -join ','
    if ($left -ne 'keep-a,keep-a.cmd,user-tool') { throw "FAIL: left '$left'" }
    $moved = (Get-ChildItem $bak -Recurse -File | % Name | sort) -join ','
    if ($moved -ne 'old-tool,old-tool.cmd') { throw "FAIL: backup '$moved'" }
    [IO.File]::WriteAllText($cat, "# only header`n")
    $threw = $false; try { & $Script -Target $bin -CatalogPath $cat -BackupRoot $bak | Out-Null } catch { $threw = $true }
    if (-not $threw) { throw 'FAIL: empty catalog did not refuse' }
    Write-Output 'PASS test-ai-retire-launchers'
} finally { Remove-Item -Recurse -Force -LiteralPath $tmp }
