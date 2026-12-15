# Skip-if-unchanged stamps for the optional, slow stages of the Windows
# installer (bin/install-ai-devops-windows.ps1). Dot-source this file.
#
# A stage is skipped only when every input it reads hashes the same as at its
# last SUCCESSFUL run and that run is younger than the stage's maximum age. Any
# changed, added or deleted input file, a different text input (a path, a task
# definition), a failed run, a missing or unreadable stamp, or -RefreshAll runs
# the stage again. The source gate, install authorization, skills and the
# launcher receipt never go through this file: they run on every install.

function Get-AiDevOpsStageStateRoot {
    if ($env:AI_DEVOPS_INSTALL_STAGE_STATE) { return $env:AI_DEVOPS_INSTALL_STAGE_STATE }
    # A test-mode install never reads or writes this computer's stamps: with
    # no state root every stage runs and nothing is recorded.
    if ($env:AI_DEVOPS_INSTALL_TEST_MODE -eq '1') { return $null }
    return (Join-Path $env:USERPROFILE '.local\state\ai-devops\install-stages')
}

function Get-AiDevOpsStageFingerprint {
    param([string[]]$Files = @(), [string[]]$Texts = @(), [string]$Name)

    $lines = New-Object System.Collections.Generic.List[string]
    if ($Name -eq 'worktree-reap-task') {
        # The scheduled tool reads its own checkout's configuration.
        if ($env:AI_WORKTREE_REAP_CONFIG) {
            $Files += $env:AI_WORKTREE_REAP_CONFIG
        } else {
            $root = Split-Path -Parent (Split-Path -Parent $Files[0])
            $Files += Join-Path $root 'config\worktree-reap.json'
        }
    }
    if ($Name -eq 'github-ssh-login-copy') {
        # Permission changes leave the token bytes unchanged. Recheck after repair too.
        $dir = Join-Path $HOME '.ai-devops\gh-ssh'
        foreach ($path in @($dir, (Join-Path $dir 'hosts.yml'), (Join-Path $dir 'config.yml'))) {
            try {
                if (Test-Path -LiteralPath $path -ErrorAction Stop) {
                    $lines.Add("acl`t$path`t$((Get-Acl -LiteralPath $path -ErrorAction Stop).Sddl)")
                }
            } catch {
                $lines.Add('unreadable-acl-' + [guid]::NewGuid().ToString('N'))
            }
        }
    }
    foreach ($file in $Files) {
        if ([string]::IsNullOrEmpty($file)) { continue }
        $hash = 'missing'
        if (Test-Path -LiteralPath $file -PathType Leaf) {
            $hasher = [Security.Cryptography.SHA256]::Create()
            $stream = $null
            try {
                $stream = [IO.File]::Open($file, 'Open', 'Read', 'ReadWrite')
                $hash = ([BitConverter]::ToString($hasher.ComputeHash($stream)) -replace '-', '').ToLowerInvariant()
            } catch {
                # Unreadable now: never equal to a recorded hash, so the stage runs.
                $hash = 'unreadable-' + [guid]::NewGuid().ToString('N')
            } finally {
                if ($null -ne $stream) { $stream.Dispose() }
                $hasher.Dispose()
            }
        }
        $lines.Add("file`t$([IO.Path]::GetFullPath($file).ToLowerInvariant())`t$hash")
    }
    foreach ($text in $Texts) { $lines.Add("text`t$text") }
    $bytes = [Text.Encoding]::UTF8.GetBytes(($lines -join "`n") + "`n")
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($bytes)) -replace '-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Get-AiDevOpsStageStampPath([string]$Name) {
    if ($Name -cnotmatch '^[a-z0-9][a-z0-9-]*$') { throw "Unsafe install stage name: $Name" }
    return (Join-Path (Get-AiDevOpsStageStateRoot) "$Name.json")
}

# Returns the stamp's UTC time when the stage is current, otherwise $null.
function Get-AiDevOpsCurrentStageStamp {
    param([string]$Name, [string]$Fingerprint, [double]$MaxAgeHours)

    $path = Get-AiDevOpsStageStampPath $Name
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
    try { $stamp = Get-Content -Raw -LiteralPath $path | ConvertFrom-Json } catch { return $null }
    if ($stamp.schema_version -ne 1 -or [string]$stamp.fingerprint -cne $Fingerprint) { return $null }
    $when = [DateTime]::MinValue
    if (-not [DateTime]::TryParse([string]$stamp.utc, [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]'AdjustToUniversal,AssumeUniversal', [ref]$when)) { return $null }
    $age = ([DateTime]::UtcNow - $when).TotalHours
    if ($age -lt 0 -or $age -ge $MaxAgeHours) { return $null }
    return $when
}

function Save-AiDevOpsStageStamp {
    param([string]$Name, [string]$Fingerprint)

    $path = Get-AiDevOpsStageStampPath $Name
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path) | Out-Null
    $body = [pscustomobject]@{ schema_version = 1; stage = $Name; fingerprint = $Fingerprint
        utc = [DateTime]::UtcNow.ToString('o', [Globalization.CultureInfo]::InvariantCulture) } |
        ConvertTo-Json -Compress
    $temp = "$path.tmp.$PID"
    [IO.File]::WriteAllText($temp, $body)
    Move-Item -LiteralPath $temp -Destination $path -Force
}

function Clear-AiDevOpsStageStamp([string]$Name) {
    $path = Get-AiDevOpsStageStampPath $Name
    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
}

# Runs $Action unless the stage is current. $Action returns $true on success;
# only a success records a stamp, and a failure clears the old one, so the next
# install runs the stage again. Returns 'skipped', 'ran' or 'failed'.
function Invoke-AiDevOpsCachedStage {
    param(
        [string]$Name,
        [string]$Label,
        [string[]]$Files = @(),
        [string[]]$Texts = @(),
        # Live state read before and after the run (a task definition).
        [scriptblock]$TextProbe = { @() },
        [double]$MaxAgeHours = 168,
        [switch]$Force,
        [scriptblock]$Action
    )

    if (-not (Get-AiDevOpsStageStateRoot)) { return $(if ([bool](& $Action | Select-Object -Last 1)) { 'ran' } else { 'failed' }) }
    $fingerprint = Get-AiDevOpsStageFingerprint -Name $Name -Files $Files -Texts (@($Texts) + @(& $TextProbe))
    if (-not $Force) {
        $when = Get-AiDevOpsCurrentStageStamp -Name $Name -Fingerprint $fingerprint -MaxAgeHours $MaxAgeHours
        if ($null -ne $when) {
            Write-Host "    $Label`: unchanged since $($when.ToString('yyyy-MM-dd HH:mm')) UTC; skipped (-RefreshAll reruns it)."
            return 'skipped'
        }
    }
    $ok = $false
    try {
        $ok = [bool](& $Action | Select-Object -Last 1)
    } finally {
        # Inputs are hashed again after the run: a stage that rewrites one of
        # its own inputs (a profile block, a task) must not miss its own stamp.
        if ($ok) {
            Save-AiDevOpsStageStamp -Name $Name -Fingerprint (Get-AiDevOpsStageFingerprint -Name $Name -Files $Files -Texts (@($Texts) + @(& $TextProbe)))
        } else {
            Clear-AiDevOpsStageStamp $Name
        }
    }
    if ($ok) { return 'ran' } else { return 'failed' }
}
