# Skip-if-unchanged stamps for the Windows installer's optional stages.
# Proves a skipped stage runs again whenever any input changes, after a failure,
# when its stamp is old, damaged or missing, and under -RefreshAll; and that the
# installer never routes its source gate, skills or launcher receipt through it.
$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RepoRoot 'bin\windows-install-stage-cache.ps1')

function Assert-True([bool]$Condition, [string]$Message) { if (-not $Condition) { throw "FAIL: $Message" } }

$temp = Join-Path ([IO.Path]::GetTempPath()) ('ai-devops-stage-cache-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $temp | Out-Null
$oldState = $env:AI_DEVOPS_INSTALL_STAGE_STATE
$env:AI_DEVOPS_INSTALL_STAGE_STATE = Join-Path $temp 'state'
try {
    $input1 = Join-Path $temp 'tool.sh'
    $input2 = Join-Path $temp 'config.json'
    'v1' | Set-Content -LiteralPath $input1
    '{}' | Set-Content -LiteralPath $input2
    $script:runs = 0
    $script:probe = 'task-v1'
    $script:succeed = $true
    function Run-Stage([switch]$Force, [double]$MaxAgeHours = 168, [string]$Text = 'C:\repo') {
        Invoke-AiDevOpsCachedStage -Name 'demo-stage' -Label 'Demo' -Files @($input1, $input2) -Texts @($Text) `
            -TextProbe { $script:probe } -MaxAgeHours $MaxAgeHours -Force:$Force -Action { $script:runs++; $script:succeed } 6>$null
    }

    Write-Host '1 first run executes and stamps'
    Assert-True ((Run-Stage) -eq 'ran') 'first run did not run'
    Assert-True (Test-Path -LiteralPath (Join-Path $env:AI_DEVOPS_INSTALL_STAGE_STATE 'demo-stage.json')) 'no stamp written'

    Write-Host '2 unchanged inputs skip'
    Assert-True ((Run-Stage) -eq 'skipped') 'unchanged stage ran again'
    Assert-True ($script:runs -eq 1) 'action ran while skipped'

    Write-Host '3 a changed input file reruns'
    'v2' | Set-Content -LiteralPath $input1
    Assert-True ((Run-Stage) -eq 'ran') 'changed file did not rerun'
    Assert-True ((Run-Stage) -eq 'skipped') 'stage not current after rerun'

    Write-Host '4 a deleted input file reruns'
    Remove-Item -LiteralPath $input2
    Assert-True ((Run-Stage) -eq 'ran') 'deleted file did not rerun'
    '{}' | Set-Content -LiteralPath $input2
    Assert-True ((Run-Stage) -eq 'ran') 'recreated file did not rerun'

    Write-Host '5 a changed text input or live probe reruns'
    Assert-True ((Run-Stage -Text 'D:\repo') -eq 'ran') 'changed text did not rerun'
    $script:probe = 'task-deleted'
    Assert-True ((Run-Stage -Text 'D:\repo') -eq 'ran') 'changed probe (task removed) did not rerun'

    Write-Host '6 the stamp records the state the run left behind'
    $script:probe = 'task-edited-by-hand'
    Assert-True ((Invoke-AiDevOpsCachedStage -Name 'demo-stage' -Label 'Demo' -Files @($input1, $input2) -Texts @('D:\repo') `
        -TextProbe { $script:probe } -Action { $script:runs++; $script:probe = 'task-registered'; 'v3' | Set-Content -LiteralPath $input1; $true } 6>$null) -eq 'ran') 'rewrite run did not run'
    Assert-True ((Run-Stage -Text 'D:\repo') -eq 'skipped') 'a stage that rewrites its inputs never becomes current'

    Write-Host '7 a failed run clears the stamp and reruns next time'
    'v4' | Set-Content -LiteralPath $input1
    $script:succeed = $false
    Assert-True ((Run-Stage -Text 'D:\repo') -eq 'failed') 'failure not reported'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $env:AI_DEVOPS_INSTALL_STAGE_STATE 'demo-stage.json'))) 'failure kept a stamp'
    $before = $script:runs
    Assert-True ((Run-Stage -Text 'D:\repo') -eq 'failed') 'stage after failure was skipped'
    Assert-True ($script:runs -eq $before + 1) 'stage after failure did not run'
    $script:succeed = $true
    Assert-True ((Run-Stage -Text 'D:\repo') -eq 'ran') 'recovery did not run'

    Write-Host '8 a throwing run clears the stamp'
    'v5' | Set-Content -LiteralPath $input1
    $threw = $false
    try { Invoke-AiDevOpsCachedStage -Name 'demo-stage' -Label 'Demo' -Files @($input1) -Action { throw 'boom' } 6>$null | Out-Null } catch { $threw = $true }
    Assert-True $threw 'action exception was swallowed'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $env:AI_DEVOPS_INSTALL_STAGE_STATE 'demo-stage.json'))) 'exception kept a stamp'

    Write-Host '9 -Force (RefreshAll), an old stamp, and a damaged stamp all rerun'
    Assert-True ((Run-Stage -Text 'D:\repo') -eq 'ran') 'setup run did not run'
    Assert-True ((Run-Stage -Text 'D:\repo' -Force) -eq 'ran') '-Force skipped'
    Assert-True ((Run-Stage -Text 'D:\repo' -MaxAgeHours 0) -eq 'ran') 'expired stamp skipped'
    $stampPath = Join-Path $env:AI_DEVOPS_INSTALL_STAGE_STATE 'demo-stage.json'
    $stamp = Get-Content -Raw -LiteralPath $stampPath | ConvertFrom-Json
    $stamp.utc = [DateTime]::UtcNow.AddDays(-8).ToString('o')
    $stamp | ConvertTo-Json -Compress | Set-Content -LiteralPath $stampPath
    Assert-True ((Run-Stage -Text 'D:\repo') -eq 'ran') 'week-old stamp skipped'
    $stamp = Get-Content -Raw -LiteralPath $stampPath | ConvertFrom-Json
    $stamp.utc = [DateTime]::UtcNow.AddDays(2).ToString('o')
    $stamp | ConvertTo-Json -Compress | Set-Content -LiteralPath $stampPath
    Assert-True ((Run-Stage -Text 'D:\repo') -eq 'ran') 'future-dated stamp skipped'
    'not json' | Set-Content -LiteralPath $stampPath
    Assert-True ((Run-Stage -Text 'D:\repo') -eq 'ran') 'damaged stamp skipped'
    Assert-True ((Run-Stage -Text 'D:\repo') -eq 'skipped') 'repaired stamp not current'

    Write-Host '10 a test-mode install never touches stamps'
    $oldMode = $env:AI_DEVOPS_INSTALL_TEST_MODE
    $env:AI_DEVOPS_INSTALL_STAGE_STATE = $null
    $env:AI_DEVOPS_INSTALL_TEST_MODE = '1'
    try {
        Assert-True ($null -eq (Get-AiDevOpsStageStateRoot)) 'test mode has a stamp folder'
        $before = $script:runs
        Assert-True ((Run-Stage -Text 'D:\repo') -eq 'ran') 'test-mode stage did not run'
        Assert-True ((Run-Stage -Text 'D:\repo') -eq 'ran') 'test-mode stage was skipped'
        Assert-True ($script:runs -eq $before + 2) 'test-mode stage action count wrong'
    } finally {
        $env:AI_DEVOPS_INSTALL_TEST_MODE = $oldMode
        $env:AI_DEVOPS_INSTALL_STAGE_STATE = Join-Path $temp 'state'
    }

    Write-Host '11 unsafe stage names are refused'
    $refused = $false
    try { Get-AiDevOpsStageStampPath '..\evil' | Out-Null } catch { $refused = $true }
    Assert-True $refused 'unsafe stage name accepted'

    Write-Host '12 the installer caches only optional stages'
    $installer = Get-Content -Raw -LiteralPath (Join-Path $RepoRoot 'bin\install-ai-devops-windows.ps1')
    $names = @([regex]::Matches($installer, "Invoke-AiDevOpsCachedStage -Name '([a-z0-9-]+)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object)
    Assert-True (($names -join ',') -ceq 'blocker-watch-task,github-login-check,github-ssh-login-copy,local-watch-task,worktree-reap-task') "unexpected cached stages: $($names -join ',')"
    foreach ($always in @('Assert-ReadyRepository -Path', 'Install-SkillFolder', "install-machine-tools.ps1') -RepoPath")) {
        Assert-True ($installer.Contains($always)) "installer no longer runs $always"
    }
    Assert-True ($installer -match '\[switch\]\$RefreshAll') 'installer lost -RefreshAll'
    Assert-True (([regex]::Matches($installer, '-Force:\$RefreshAll')).Count -eq 5) 'a cached stage ignores -RefreshAll'

    Write-Host '13 daily cleanup follows the default and overridden configuration'
    $oldConfig = $env:AI_WORKTREE_REAP_CONFIG
    try {
        $env:AI_WORKTREE_REAP_CONFIG = $null
        $tool = Join-Path $temp 'bin\ai-reap-shared-db-worktrees'
        $config = Join-Path $temp 'config\worktree-reap.json'
        New-Item -ItemType Directory -Path (Split-Path $config) | Out-Null
        function Run-Reap {
            Invoke-AiDevOpsCachedStage -Name 'worktree-reap-task' -Files @($tool) -Action { $true } 6>$null
        }
        foreach ($file in @($config, $input2)) {
            if ($file -like '*config.json') { $env:AI_WORKTREE_REAP_CONFIG = $input2 }
            '{"daily_at":"03:00"}' | Set-Content -LiteralPath $file
            Assert-True ((Run-Reap) -eq 'ran') 'new schedule ignored'
            Assert-True ((Run-Reap) -eq 'skipped') 'unchanged schedule reran'
            '{"daily_at":"04:00"}' | Set-Content -LiteralPath $file
            Assert-True ((Run-Reap) -eq 'ran') 'changed schedule ignored'
        }
    } finally { $env:AI_WORKTREE_REAP_CONFIG = $oldConfig }

    Write-Host '14 permission changes rerun the SSH copy without changing file contents'
    function Test-SshPermissions {
        function Test-Path($LiteralPath, $PathType, $ErrorAction) {
            if ($LiteralPath -match 'gh-ssh([\\/]|$)') { return $true }
            Microsoft.PowerShell.Management\Test-Path -LiteralPath $LiteralPath
        }
        function Get-Acl($LiteralPath, $ErrorAction) {
            if ($LiteralPath -like '*hosts.yml') { return @{ Sddl = $script:permission } }
            return @{ Sddl = 'private' }
        }
        function Run-Copy {
            Invoke-AiDevOpsCachedStage -Name 'github-ssh-login-copy' -Action { $script:permission = 'private'; $true } 6>$null
        }
        $script:permission = 'private'
        Assert-True ((Run-Copy) -eq 'ran') 'first copy skipped'
        Assert-True ((Run-Copy) -eq 'skipped') 'unchanged permissions reran'
        $script:permission = 'public'
        Assert-True ((Run-Copy) -eq 'ran') 'widened permissions ignored'
        Assert-True ((Run-Copy) -eq 'skipped') 'repaired permissions were not recorded'
    }
    Test-SshPermissions
    Write-Host 'PASS windows install stage cache'
} finally {
    $env:AI_DEVOPS_INSTALL_STAGE_STATE = $oldState
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}
