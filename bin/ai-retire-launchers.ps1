# ai-retire-launchers.ps1 - move managed command launchers whose command is no
# longer in config/machine-tools.tsv out of the launcher directory, so every
# Windows machine carries exactly the current catalog. Files are moved (not
# deleted) to a dated folder under ~/.local/state/ai-devops/retired-launchers.
param(
    [Parameter(Mandatory)][string]$Target,
    [Parameter(Mandatory)][string]$CatalogPath,
    [string]$BackupRoot = (Join-Path $env:USERPROFILE '.local\state\ai-devops\retired-launchers')
)
$ErrorActionPreference = 'Stop'
$current = @{}
foreach ($line in Get-Content -LiteralPath $CatalogPath) {
    if ([string]::IsNullOrWhiteSpace($line) -or $line.StartsWith('#')) { continue }
    $current[($line -split "`t")[0]] = $true
}
if ($current.Count -lt 2) { throw 'Machine-tools catalog looks empty; refusing to retire launchers.' }
if (-not (Test-Path -LiteralPath $Target -PathType Container)) { return }
$backup = $null
# Retirement runs after launcher installation commits, so undo its own moves
# if a later launcher cannot be moved.
$moved = [Collections.Generic.List[string]]::new()
try {
    foreach ($file in @(Get-ChildItem -LiteralPath $Target -File)) {
        $header = @(Get-Content -LiteralPath $file.FullName -TotalCount 2 -ErrorAction SilentlyContinue)
        if (-not ($header | Where-Object { $_ -clike '*Managed by ai-devops install-machine-tools.ps1.*' })) { continue }
        $command = if ($file.Name.EndsWith('.cmd')) { $file.Name.Substring(0, $file.Name.Length - 4) } else { $file.Name }
        if ($current.ContainsKey($command)) { continue }
        if (-not $backup) {
            $backup = Join-Path $BackupRoot ('{0}-{1}' -f (Get-Date -Format 'yyyyMMddTHHmmss'), [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $backup | Out-Null
        }
        Move-Item -LiteralPath $file.FullName -Destination (Join-Path $backup $file.Name)
        $moved.Add($file.Name)
    }
} catch {
    $failure = $_
    for ($index = $moved.Count - 1; $index -ge 0; $index--) {
        $name = $moved[$index]
        [IO.File]::Move((Join-Path $backup $name), (Join-Path $Target $name))
    }
    throw $failure
}
foreach ($name in $moved) { Write-Host "OK retired $name" }
if ($backup) { Write-Host "Retired launchers kept in $backup" }
