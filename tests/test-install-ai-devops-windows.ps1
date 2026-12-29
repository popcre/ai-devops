$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
$Installer = Join-Path $RepoRoot "bin\install-ai-devops-windows.ps1"
$TempRoot = Join-Path ([IO.Path]::GetTempPath()) ("ai-devops-skills-test-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $TempRoot | Out-Null
# Fixture commits stand in for upstream changes; the installed main guard
# (#1836) correctly refuses commits on main once the installer placed it.
$NoHooks = Join-Path $TempRoot "no-hooks"
New-Item -ItemType Directory -Path $NoHooks | Out-Null

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw "FAIL: $Message" }
}

function New-TestSkill {
    param([string]$Root, [string]$Tree, [string]$Name)
    $dir = Join-Path $Root "skills\$Tree\$Name"
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    @("---", "name: $Name", "description: test", "---") | Set-Content -LiteralPath (Join-Path $dir "SKILL.md")
}

function New-Fixture {
    param([string]$Name, [switch]$NoShared)

    $root = Join-Path $TempRoot "$Name\repo"
    New-Item -ItemType Directory -Force -Path $root | Out-Null
    New-TestSkill $root "claude" "client-claude"
    New-TestSkill $root "codex" "client-codex"
    New-TestSkill $root "zcode" "client-zcode"
    New-TestSkill $root "mimo" "client-mimo"
    if (-not $NoShared) {
        New-TestSkill $root "shared" "shared-one"
        New-TestSkill $root "shared" "synology-sharesync-triage"
    }
    $templates = Join-Path $root "templates\system"
    New-Item -ItemType Directory -Force -Path $templates | Out-Null
    "# test Claude global" | Set-Content -LiteralPath (Join-Path $templates "CLAUDE-global.md")
    "# test Codex global" | Set-Content -LiteralPath (Join-Path $templates "AGENTS-global-codex.md")
    "# test ZCode global" | Set-Content -LiteralPath (Join-Path $templates "AGENTS-global-zcode.md")
    "# test MiMo global" | Set-Content -LiteralPath (Join-Path $templates "AGENTS-global-mimo.md")
    # The managed post-merge reviewer hook scenario (#804) needs the real
    # installer pieces inside the fixture so Install-PostMergeHook exercises
    # the actual shared script.
    $hooksDir = Join-Path $root "hooks"
    New-Item -ItemType Directory -Force -Path $hooksDir | Out-Null
    Copy-Item -LiteralPath (Join-Path $RepoRoot "hooks\post-merge") -Destination (Join-Path $hooksDir "post-merge")
    Copy-Item -LiteralPath (Join-Path $RepoRoot "hooks\reference-transaction") -Destination (Join-Path $hooksDir "reference-transaction")
    $fixtureBin = Join-Path $root "bin"
    New-Item -ItemType Directory -Force -Path $fixtureBin | Out-Null
    Copy-Item -LiteralPath (Join-Path $RepoRoot "bin\ai-install-post-merge-hook") -Destination (Join-Path $fixtureBin "ai-install-post-merge-hook")
    [IO.File]::WriteAllText((Join-Path $fixtureBin 'setup-zcode-cli.sh'), @'
#!/usr/bin/env bash
marker_dir="$(dirname "$0")/../.."
[ ! -f "$marker_dir/fail-zcode-setup" ] || exit 7
touch "$marker_dir/ran-zcode-setup"
'@ + "`n")

    git -C $root init -b main | Out-Null
    git -C $root config user.name "AI DevOps Test"
    git -C $root config user.email "test@example.invalid"
    git -C $root add .
    git -C $root commit -m "test fixture" | Out-Null
    $remote = Join-Path $TempRoot "$Name\remote.git"
    git init --bare $remote | Out-Null
    git -C $root remote add origin $remote
    git -C $root push -u origin main | Out-Null
    return $root
}

function Invoke-Installer {
    param(
        [string]$Fixture,
        [string]$ClaudeHome,
        [string]$CodexHome,
        [string]$ZCodeHome = "",
        [string]$MimoHome = "",
        [string]$AgentsSkillsRoot = "",
        [switch]$SkillsDryRun,
        [switch]$MigrateObsolete,
        [switch]$AdoptGlobals
    )

    $parameters = @{
        RepoPath = $Fixture
        ClaudeHome = $ClaudeHome
        CodexHome = $CodexHome
        SkipGitInstall = $true
        ZCodeHome = $(if ($ZCodeHome) { $ZCodeHome } else { Join-Path $TempRoot "no-zcode-home" })
        MimoHome = $(if ($MimoHome) { $MimoHome } else { Join-Path $TempRoot "no-mimo-home" })
        # Never the real ~/.agents/skills: a result must not depend on it.
        AgentsSkillsRoot = $(if ($AgentsSkillsRoot) { $AgentsSkillsRoot } else { Join-Path $TempRoot "no-agents-skills" })
        SkillsDryRun = [bool]$SkillsDryRun
        MigrateObsolete = [bool]$MigrateObsolete
        AdoptGlobals = [bool]$AdoptGlobals
    }
    $oldMode = $env:AI_DEVOPS_INSTALL_TEST_MODE
    $oldRemote = $env:AI_DEVOPS_TEST_EXPECTED_REMOTE
    $oldSkipMachineTools = $env:AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE
    try {
        $env:AI_DEVOPS_INSTALL_TEST_MODE = '1'
        $env:AI_DEVOPS_TEST_EXPECTED_REMOTE = (git -C $Fixture remote get-url origin)
        if ($LASTEXITCODE -ne 0) { throw 'Could not read fixture remote.' }
        # This disposable skills fixture has no managed launcher catalog.
        # The installer accepts this exception only for a local test origin.
        $env:AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE = '1'
        # Windows PowerShell 5.1 wraps captured Write-Host lines at the console
        # width, which splits long paths; a wide buffer keeps each line whole (#3267).
        return (& $Installer @parameters *>&1 | Out-String -Width 4096)
    } finally {
        $env:AI_DEVOPS_INSTALL_TEST_MODE = $oldMode
        $env:AI_DEVOPS_TEST_EXPECTED_REMOTE = $oldRemote
        $env:AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE = $oldSkipMachineTools
    }
}

try {
    Write-Host "1/8 shared directory absent"
    $fixture = New-Fixture "absent" -NoShared
    $claude = Join-Path $TempRoot "absent\claude"
    $codex = Join-Path $TempRoot "absent\codex"
    $output = Invoke-Installer $fixture $claude $codex
    Assert-True (Test-Path (Join-Path $claude "skills\client-claude\SKILL.md")) "Claude client skill missing"
    Assert-True (Test-Path (Join-Path $codex "skills\client-codex\SKILL.md")) "Codex client skill missing"
    Assert-True ($output -match "0 shared skills installed for Claude") "absent-shared count missing"

    Write-Host "2/8 dual-client install and counts"
    $fixture = New-Fixture "dual"
    $claude = Join-Path $TempRoot "dual\claude"
    $codex = Join-Path $TempRoot "dual\codex"
    $output = Invoke-Installer $fixture $claude $codex
    Assert-True (Test-Path (Join-Path $claude "skills\shared-one\SKILL.md")) "shared Claude skill missing"
    Assert-True (Test-Path (Join-Path $codex "skills\shared-one\SKILL.md")) "shared Codex skill missing"
    Assert-True ($output -match "2 shared skills installed for Claude") "Claude shared count missing"
    Assert-True ($output -match "2 shared skills installed for Codex") "Codex shared count missing"

    Write-Host "3/8 skills dry-run makes no changes"
    $fixture = New-Fixture "dry"
    $claude = Join-Path $TempRoot "dry\claude"
    $codex = Join-Path $TempRoot "dry\codex"
    $output = Invoke-Installer $fixture $claude $codex -SkillsDryRun
    Assert-True (-not (Test-Path $claude)) "dry-run created Claude home"
    Assert-True (-not (Test-Path $codex)) "dry-run created Codex home"
    Assert-True ($output -match "No files were changed") "dry-run completion missing"

    Write-Host "4/8 collision fails before mutation"
    $fixture = New-Fixture "collision"
    New-TestSkill $fixture "shared" "client-claude"
    git -C $fixture add .
    git -C $fixture -c "core.hooksPath=$NoHooks" commit -m "add collision" | Out-Null
    git -C $fixture push | Out-Null
    $claude = Join-Path $TempRoot "collision\claude"
    $codex = Join-Path $TempRoot "collision\codex"
    $failed = $false
    try { Invoke-Installer $fixture $claude $codex | Out-Null } catch { $failed = $_.Exception.Message -match "refusing to overwrite" }
    Assert-True $failed "collision did not fail loudly"
    Assert-True (-not (Test-Path (Join-Path $claude "skills"))) "collision partially changed Claude home"
    Assert-True (-not (Test-Path (Join-Path $codex "skills"))) "collision partially changed Codex home"
    $fixture = New-Fixture "collision-codex"
    New-TestSkill $fixture "shared" "client-codex"
    git -C $fixture add .
    git -C $fixture -c "core.hooksPath=$NoHooks" commit -m "add Codex collision" | Out-Null
    git -C $fixture push | Out-Null
    $claude = Join-Path $TempRoot "collision-codex\claude"
    $codex = Join-Path $TempRoot "collision-codex\codex"
    $failed = $false
    try { Invoke-Installer $fixture $claude $codex | Out-Null } catch { $failed = $_.Exception.Message -match "skills/codex" }
    Assert-True $failed "Codex collision did not fail loudly"
    Assert-True (-not (Test-Path (Join-Path $claude "skills"))) "Codex collision partially changed Claude home"
    Assert-True (-not (Test-Path (Join-Path $codex "skills"))) "Codex collision partially changed Codex home"

    Write-Host "5/8 obsolete managed skill quarantines automatically"
    $fixture = New-Fixture "migrate"
    New-Item -ItemType Directory -Path (Join-Path $fixture "config") -Force | Out-Null
    "synology-sharesync-stuck-triage" | Set-Content -LiteralPath (Join-Path $fixture "config\retired-skills.txt")
    git -C $fixture add config/retired-skills.txt
    git -C $fixture -c "core.hooksPath=$NoHooks" commit -m "add retired skill fixture" | Out-Null
    git -C $fixture push | Out-Null
    $claude = Join-Path $TempRoot "migrate\claude"
    $codex = Join-Path $TempRoot "migrate\codex"
    New-TestSkill $claude "" "synology-sharesync-stuck-triage"
    New-TestSkill $codex "" "synology-sharesync-stuck-triage"
    $preview = Invoke-Installer $fixture $claude $codex -SkillsDryRun
    Assert-True (Test-Path (Join-Path $claude "skills\synology-sharesync-stuck-triage")) "preview moved Claude obsolete skill"
    Assert-True (Test-Path (Join-Path $codex "skills\synology-sharesync-stuck-triage")) "preview moved Codex obsolete skill"
    Assert-True ($preview -match "\[skills-dry-run\] retire") "automatic quarantine preview missing"
    Invoke-Installer $fixture $claude $codex | Out-Null
    Assert-True (-not (Test-Path (Join-Path $claude "skills\synology-sharesync-stuck-triage"))) "Claude obsolete skill remains active"
    Assert-True (-not (Test-Path (Join-Path $codex "skills\synology-sharesync-stuck-triage"))) "Codex obsolete skill remains active"
    Assert-True (Test-Path (Join-Path $claude "skills-quarantine\synology-sharesync-stuck-triage\SKILL.md")) "Claude quarantine missing"
    Assert-True (Test-Path (Join-Path $codex "skills-quarantine\synology-sharesync-stuck-triage\SKILL.md")) "Codex quarantine missing"

    # The old switch remains accepted as a no-op for older scripts.
    Invoke-Installer $fixture $claude $codex -MigrateObsolete | Out-Null

    Write-Host "6/8 reconciliation matrix: identical, extended, conflicting"
    $fixture = New-Fixture "matrix"
    $claude = Join-Path $TempRoot "matrix\claude"
    $codex = Join-Path $TempRoot "matrix\codex"
    $skill = Join-Path $fixture "skills\claude\client-claude\SKILL.md"
    $installed = Join-Path $claude "skills\client-claude"
    Invoke-Installer $fixture $claude $codex | Out-Null
    $marker = Join-Path $installed ".ai-devops-managed"
    $markerHashLines = @(Get-Content -LiteralPath $marker | Where-Object { $_ -match '^[0-9a-f]{64}  SKILL\.md$' })
    Assert-True ($markerHashLines.Count -eq 1) "marker does not record the installed file hash"

    # identical: a second apply changes nothing at all.
    $before = Get-ChildItem -LiteralPath (Join-Path $claude "skills") -Recurse -File -Force |
        ForEach-Object { "$($_.FullName) $((Get-FileHash -LiteralPath $_.FullName).Hash)" } | Sort-Object
    $output = Invoke-Installer $fixture $claude $codex
    Assert-True ($output -match "= client-claude \(Claude\) up to date") "identical not classified"
    $after = Get-ChildItem -LiteralPath (Join-Path $claude "skills") -Recurse -File -Force |
        ForEach-Object { "$($_.FullName) $((Get-FileHash -LiteralPath $_.FullName).Hash)" } | Sort-Object
    Assert-True (($before -join "|") -eq ($after -join "|")) "second apply changed files (not idempotent)"

    # Current content with a stale nonempty marker refreshes only metadata.
    $contentHash = (Get-FileHash -LiteralPath (Join-Path $installed 'SKILL.md')).Hash
    (('0' * 64) + '  SKILL.md') | Set-Content -LiteralPath $marker
    $output = Invoke-Installer $fixture $claude $codex
    Assert-True ($output -match '= client-claude \(Claude\) up to date') 'current content not classified identical'
    $expectedMarker = $contentHash.ToLowerInvariant() + '  SKILL.md'
    Assert-True ((Get-Content -LiteralPath $marker) -contains $expectedMarker) 'stale nonempty marker not reconciled'
    Assert-True ((Get-FileHash -LiteralPath (Join-Path $installed 'SKILL.md')).Hash -eq $contentHash) 'metadata reconciliation changed content'
    Assert-True (-not (Test-Path (Join-Path $claude 'skills-backup\client-claude'))) 'unchanged content unnecessarily backed up'

    # locally extended: a file the repo does not ship survives an update.
    "local note" | Set-Content -LiteralPath (Join-Path $installed "LOCAL-NOTES.md")
    @("---", "name: client-claude", "description: test v2", "---") | Set-Content -LiteralPath $skill
    git -C $fixture add skills/claude/client-claude/SKILL.md
    git -C $fixture -c "core.hooksPath=$NoHooks" commit -m "update fixture to v2" | Out-Null
    git -C $fixture push | Out-Null
    $output = Invoke-Installer $fixture $claude $codex
    Assert-True ($output -match "~ client-claude \(Claude\) update") "source change not classified as update"
    Assert-True (Test-Path -LiteralPath (Join-Path $installed "LOCAL-NOTES.md")) "local extension deleted by update"
    Assert-True ((((Get-Content -LiteralPath (Join-Path $installed "SKILL.md")) -join "`n") -match "test v2")) "update did not land"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $claude "skills-backup"))) "clean update made a backup"

    # locally conflicting: an edited installed file is backed up first.
    Add-Content -LiteralPath (Join-Path $installed "SKILL.md") -Value "hand edited"
    @("---", "name: client-claude", "description: test v3", "---") | Set-Content -LiteralPath $skill
    git -C $fixture add skills/claude/client-claude/SKILL.md
    git -C $fixture -c "core.hooksPath=$NoHooks" commit -m "update fixture to v3" | Out-Null
    git -C $fixture push | Out-Null
    $output = Invoke-Installer $fixture $claude $codex
    Assert-True ($output -match "LOCAL EDITS") "local edit not detected"
    Assert-True ((((Get-Content -LiteralPath (Join-Path $claude "skills-backup\client-claude\SKILL.md")) -join "`n") -match "hand edited")) `
        "local edit not backed up"
    Assert-True ((((Get-Content -LiteralPath (Join-Path $installed "SKILL.md")) -join "`n") -match "test v3")) "conflicting update did not land"

    Write-Host "7/8 unmanaged directory is backed up before adoption"
    $fixture = New-Fixture "unmanaged"
    $claude = Join-Path $TempRoot "unmanaged\claude"
    $codex = Join-Path $TempRoot "unmanaged\codex"
    New-Item -ItemType Directory -Force -Path (Join-Path $claude "skills\client-claude") | Out-Null
    "someone elses copy" | Set-Content -LiteralPath (Join-Path $claude "skills\client-claude\SKILL.md")
    $output = Invoke-Installer $fixture $claude $codex
    Assert-True ($output -match "never installed it") "unmanaged directory not reported"
    Assert-True ((((Get-Content -LiteralPath (Join-Path $claude "skills-backup\client-claude\SKILL.md")) -join "`n") -match "someone elses copy")) `
        "unmanaged copy not backed up"
    Assert-True ((((Get-Content -LiteralPath (Join-Path $claude "skills\client-claude\SKILL.md")) -join "`n") -match "description: test")) `
        "unmanaged directory not adopted"

    Write-Host "8/8 globals: never clobbered without -AdoptGlobals, backed up with it"
    $fixture = New-Fixture "globals"
    $claude = Join-Path $TempRoot "globals\claude"
    $codex = Join-Path $TempRoot "globals\codex"
    Invoke-Installer $fixture $claude $codex | Out-Null
    $global = Join-Path $claude "CLAUDE.md"
    Assert-True ((((Get-Content -LiteralPath $global) -join "`n") -match "test Claude global")) "global not seeded when absent"
    @("# test Claude global", "## machine-specific section") | Set-Content -LiteralPath $global
    $output = Invoke-Installer $fixture $claude $codex
    Assert-True ($output -match "not overwriting local edits") "differing global was not protected"
    Assert-True (((Get-Content -LiteralPath $global) -join "`n") -match "machine-specific") "global was clobbered by default"
    Invoke-Installer $fixture $claude $codex -AdoptGlobals -SkillsDryRun | Out-Null
    Assert-True (((Get-Content -LiteralPath $global) -join "`n") -match "machine-specific") "dry-run adopted the global"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $claude "globals-backup"))) "dry-run wrote a backup"
    $output = Invoke-Installer $fixture $claude $codex -AdoptGlobals
    Assert-True (((Get-Content -LiteralPath (Join-Path $claude "globals-backup\CLAUDE.md")) -join "`n") -match "machine-specific") `
        "old global not backed up"
    Assert-True (-not (((Get-Content -LiteralPath $global) -join "`n") -match "machine-specific")) `
        "-AdoptGlobals did not replace the global"
    Assert-True ($output -match "restore with") "restore hint missing"

    Write-Host "9/9 ZCode: junction migration, install, and global seeding"
    $fixture = New-Fixture "zcode"
    $claude = Join-Path $TempRoot "zcode\claude"
    $codex = Join-Path $TempRoot "zcode\codex"
    $zcode = Join-Path $TempRoot "zcode\zcode-home"
    # Pre-seed the Claude home with skills and create the hand-made junction
    # ~/.zcode/skills -> ~/.claude/skills (the exact unmanaged baseline).
    Invoke-Installer $fixture $claude $codex | Out-Null
    $claudeSkillCount = @(Get-ChildItem -LiteralPath (Join-Path $claude "skills") -Directory).Count
    New-Item -ItemType Directory -Force -Path $zcode | Out-Null
    $junctionTarget = Join-Path $claude "skills"
    & cmd.exe /c mklink /J ("`"$zcode\skills`"") ("`"$junctionTarget`"") | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "test junction could not be created"

    $output = Invoke-Installer $fixture $claude $codex -ZCodeHome $zcode
    Assert-True ($output -match "Migrated ~/.zcode/skills") "junction migration not reported"
    $skillsItem = Get-Item -LiteralPath (Join-Path $zcode "skills") -Force
    Assert-True ($skillsItem.LinkType -ne 'Junction') "junction still present after install"
    Assert-True ($skillsItem.PSIsContainer) "managed skills dir is not a real directory"
    Assert-True (Test-Path (Join-Path $zcode "skills\client-zcode\SKILL.md")) "ZCode client skill missing"
    Assert-True (Test-Path (Join-Path $zcode "skills\shared-one\SKILL.md")) "shared skill missing for ZCode"
    Assert-True (Test-Path (Join-Path $zcode "skills\client-zcode\.ai-devops-managed")) "ZCode skill lacks managed marker"
    # THE critical safety property: the migration must not delete the Claude
    # skills the junction pointed at.
    Assert-True (@(Get-ChildItem -LiteralPath $junctionTarget -Directory).Count -eq $claudeSkillCount) `
        "junction target (Claude skills) was modified by the migration"
    Assert-True ($output -match "ZCode-specific skills installed") "ZCode install count missing"
    # Nothing is doubled here (the second ZCode skill root is absent), so the
    # installer must not create or touch ZCode's config.
    Assert-True ($output -match "sees each skill once") "installer did not report that no ZCode skill is doubled"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $zcode "cli\config.json"))) "installer created a ZCode config although no skill is doubled"

    # ZCode global: seeded when absent, protected when locally edited.
    $zcodeGlobal = Join-Path $zcode "AGENTS.md"
    Assert-True ((((Get-Content -LiteralPath $zcodeGlobal) -join "`n") -match "test ZCode global")) "ZCode global not seeded when absent"
    @("# test ZCode global", "## zcode machine section") | Set-Content -LiteralPath $zcodeGlobal
    $output = Invoke-Installer $fixture $claude $codex -ZCodeHome $zcode
    Assert-True ($output -match "not overwriting local edits") "differing ZCode global was not protected"
    Assert-True (((Get-Content -LiteralPath $zcodeGlobal) -join "`n") -match "zcode machine section") "ZCode global was clobbered"
    $output = Invoke-Installer $fixture $claude $codex -ZCodeHome $zcode -AdoptGlobals
    Assert-True (-not (((Get-Content -LiteralPath $zcodeGlobal) -join "`n") -match "zcode machine section")) `
        "-AdoptGlobals did not replace the ZCode global"
    Assert-True (((Get-Content -LiteralPath (Join-Path $zcode "globals-backup\AGENTS.md")) -join "`n") -match "zcode machine section") `
        "old ZCode global not backed up"

    # Shared/ZCode tree collision must fail like the other clients.
    $fixture = New-Fixture "collision-zcode"
    New-TestSkill $fixture "shared" "client-zcode"
    git -C $fixture add .
    git -C $fixture -c "core.hooksPath=$NoHooks" commit -m "add zcode collision" | Out-Null
    git -C $fixture push | Out-Null
    $claude = Join-Path $TempRoot "collision-zcode\claude"
    $codex = Join-Path $TempRoot "collision-zcode\codex"
    $zcode = Join-Path $TempRoot "collision-zcode\zcode-home"
    $failed = $false
    try { Invoke-Installer $fixture $claude $codex -ZCodeHome $zcode | Out-Null } catch { $failed = $_.Exception.Message -match "skills/zcode" }
    Assert-True $failed "ZCode collision did not fail loudly"
    Assert-True (-not (Test-Path (Join-Path $zcode "skills"))) "ZCode collision partially changed the ZCode home"

    # Xiaomi MiMo: seeded only where its config folder exists.
    $fixture = New-Fixture "mimo"
    $claude = Join-Path $TempRoot "mimo\claude"
    $codex = Join-Path $TempRoot "mimo\codex"
    $mimo = Join-Path $TempRoot "mimo\mimo-home"
    Invoke-Installer $fixture $claude $codex | Out-Null
    Assert-True (-not (Test-Path (Join-Path $TempRoot "no-mimo-home"))) "MiMo home created where MiMo is not installed"
    New-Item -ItemType Directory -Force -Path $mimo | Out-Null
    Invoke-Installer $fixture $claude $codex -MimoHome $mimo | Out-Null
    Assert-True (((Get-Content -LiteralPath (Join-Path $mimo "AGENTS.md")) -join "`n") -match "test MiMo global") "MiMo global not installed"

    # Every machine must schedule the blocker watch, or its waiting sessions are
    # never woken. The test must not touch the real scheduler.
    $installerText = (Get-Content -LiteralPath $Installer) -join "`n"
    Assert-True ($installerText -match [regex]::Escape("bin\ai-blocker-watch") -and $installerText -match "'\`$bwTool' schedule") "installer no longer schedules the blocker watch"
    # A bare `bash` can be WSL bash, which cannot run the Windows checkout path
    # (seen on 916-alien): the schedule step must prefer Git's bundled bash.
    Assert-True ($installerText.Contains("'bin\bash.exe'")) "schedule step no longer prefers Git for Windows bash"
    Assert-True ($output -match "not touching this computer's scheduled tasks") "schedule step did not honour test mode"

    # ZCode scans ~/.agents/skills as well as ~/.zcode/skills. A same-named copy
    # there of a managed ZCode skill made every ZCode subagent refuse the bare
    # name (#2795), so the installer hides that copy from ZCode in ZCode's own
    # config. Somebody else's doubled skill, and every other key, stay as they are.
    $fixture = New-Fixture "zcode-shadows"
    $claude = Join-Path $TempRoot "zcode-shadows\claude"
    $codex = Join-Path $TempRoot "zcode-shadows\codex"
    $zcode = Join-Path $TempRoot "zcode-shadows\zcode-home"
    $agents = Join-Path $TempRoot "zcode-shadows\agents"
    $config = Join-Path $zcode "cli\config.json"
    New-TestSkill $agents "" "shared-one"
    New-TestSkill $agents "" "not-a-toolkit-skill"
    New-Item -ItemType Directory -Force -Path (Join-Path $zcode "cli") | Out-Null
    '{"mcp": {"servers": {"mine": {"command": "my-exe"}}}, "skill": {"C:\\elsewhere\\SKILL.md": {"enable": false}}}' |
        Set-Content -LiteralPath $config
    $output = Invoke-Installer $fixture $claude $codex -ZCodeHome $zcode -AgentsSkillsRoot (Join-Path $agents "skills")
    Assert-True ($output -match 'skill shadows configured: \+1; 1 hidden') "installer did not report the hidden ZCode copy"
    $parsed = Get-Content -Raw -LiteralPath $config | ConvertFrom-Json
    $names = @($parsed.skill.PSObject.Properties | ForEach-Object { $_.Name })
    Assert-True ($names -contains (Join-Path $agents "skills\shared-one\SKILL.md")) "doubled ZCode skill not hidden by its SKILL.md path"
    Assert-True ($names -notcontains (Join-Path $agents "skills\not-a-toolkit-skill\SKILL.md")) "a doubled skill the toolkit did not install was hidden"
    Assert-True ($names -contains "C:\elsewhere\SKILL.md") "an existing skill switch was not preserved"
    Assert-True ($parsed.mcp.servers.mine.command -eq "my-exe") "ZCode MCP servers not preserved"
    $written = Get-Content -Raw -LiteralPath $config
    $output = Invoke-Installer $fixture $claude $codex -ZCodeHome $zcode -AgentsSkillsRoot (Join-Path $agents "skills")
    Assert-True ($output -match 'skill shadows already current: 1 hidden') "second install did not find the hidden copy current"
    Assert-True ((Get-Content -Raw -LiteralPath $config) -ceq $written) "second install rewrote the ZCode config"
    # A newly doubled copy is previewed, never written, by a skills dry run.
    New-TestSkill $agents "" "synology-sharesync-triage"
    $output = Invoke-Installer $fixture $claude $codex -ZCodeHome $zcode -AgentsSkillsRoot (Join-Path $agents "skills") -SkillsDryRun
    Assert-True ($output -match '\[skills-dry-run\] \+ hide .*synology-sharesync-triage') "skills dry run did not preview the newly doubled copy"
    Assert-True ((Get-Content -Raw -LiteralPath $config) -ceq $written) "skills dry run changed the ZCode config"

    # The managed post-merge reviewer hook (#804): a skills dry run must not
    # install it, a real run must, and test mode must never run a live
    # reviewer canary.
    $fixture = New-Fixture "hook"
    $claude = Join-Path $TempRoot "hook\claude"
    $codex = Join-Path $TempRoot "hook\codex"
    Invoke-Installer $fixture $claude $codex -SkillsDryRun | Out-Null
    Assert-True (-not (Test-Path (Join-Path $fixture ".git\hooks\post-merge"))) "skills dry run installed the managed hook"
    # Retired by #2073: a real run removes an owned copy instead of installing it.
    New-Item -ItemType Directory -Force -Path (Join-Path $fixture ".git\hooks") | Out-Null
    Copy-Item -LiteralPath (Join-Path $fixture "hooks\post-merge") -Destination (Join-Path $fixture ".git\hooks\post-merge")
    $output = Invoke-Installer $fixture $claude $codex
    Assert-True (-not (Test-Path (Join-Path $fixture ".git\hooks\post-merge"))) "retired post-merge hook was not removed from the fixture"
    Assert-True (-not ($output -match "Re-qualifying reviewers")) "retired reviewer requalification still runs (#2074)"

    # Exercise the DeepSeek (OpenRouter) install stage with fixtures: the
    # harness and registry setup scripts, a store-key that must see the one
    # default secrets directory (no override), and DeepSeek's own doctor as
    # the readiness check.
    $fixture = New-Fixture "deepseek-key-store"
    $fixtureBin = Join-Path $fixture "bin"
    # Markers live beside the fixture checkout, never inside it (the install
    # refuses a dirty checkout).
    $markers = Split-Path -Parent $fixture
    $deepseekFixtureScript = @'
import os, sys
if sys.argv[1:] != ["muse", "store-key", "--route", "muse-openrouter", "--if-missing"]:
    sys.exit(18)
if os.environ.get("AI_REVIEW_SIMPLE_SECRETS_DIR"):
    sys.exit(19)
open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "key-stored"), "w").write("ok\n")
'@
    [IO.File]::WriteAllText((Join-Path $fixtureBin "ai-second-opinion"), $deepseekFixtureScript + "`n")
    foreach ($setup in @("setup-deepseek-harness.sh", "setup-openrouter-registry.sh")) {
        [IO.File]::WriteAllText((Join-Path $fixtureBin $setup), "#!/usr/bin/env bash`n[ -f `"`$(dirname `"`$0`")/../../fail-$setup`" ] && exit 7`ntouch `"`$(dirname `"`$0`")/../../ran-$setup`"`n")
    }
    [IO.File]::WriteAllText((Join-Path $fixtureBin "ai-deepseek-agent"), "#!/usr/bin/env bash`n[ `"`$*`" = 'doctor --route deepseek-openrouter' ] && [ -f `"`$(dirname `"`$0`")/../../key-stored`" ]`n")
    git -C $fixture add bin
    git -C $fixture -c "core.hooksPath=$NoHooks" commit -m "add DeepSeek install fixtures" | Out-Null
    git -C $fixture push | Out-Null
    $oldSecrets = $env:AI_REVIEW_SIMPLE_SECRETS_DIR
    $env:AI_REVIEW_SIMPLE_SECRETS_DIR = Join-Path $TempRoot "deepseek-key-store\elsewhere"
    try {
        $output = Invoke-Installer $fixture (Join-Path $TempRoot "deepseek-key-store\claude") (Join-Path $TempRoot "deepseek-key-store\codex")
        $deepseekExit = $LASTEXITCODE
    } finally {
        $env:AI_REVIEW_SIMPLE_SECRETS_DIR = $oldSecrets
    }
    Assert-True ((Test-Path (Join-Path $markers "ran-setup-deepseek-harness.sh")) -and (Test-Path (Join-Path $markers "ran-setup-openrouter-registry.sh"))) "DeepSeek install stage did not run the harness and registry setup"
    Assert-True (Test-Path (Join-Path $markers "key-stored")) "DeepSeek install stage did not store the OpenRouter reviewer key in the default secrets directory"
    Assert-True ($output -match "DeepSeek \(OpenRouter\) harness, registry and protected key store are ready") "DeepSeek install stage did not report readiness"
    # The installer runs in-process, so $LASTEXITCODE is only its last native
    # command's code on success; judge by its own completion output instead.
    Assert-True (($output -match "AI DevOps repo:") -and -not ($output -match "Install incomplete")) "a complete DeepSeek install was reported incomplete (exit $deepseekExit): $(($output -split "`n" | Select-String 'incomplete|  - |Exception|error' | Select-Object -First 8) -join ' | ')"
    Assert-True (Test-Path -LiteralPath (Join-Path $markers 'ran-zcode-setup')) 'the full Windows installer skipped standalone ZCode'
    Set-Content -LiteralPath (Join-Path $markers 'fail-zcode-setup') -Value x
    $output = Invoke-Installer $fixture (Join-Path $TempRoot "deepseek-key-store\claude") (Join-Path $TempRoot "deepseek-key-store\codex")
    Assert-True ($LASTEXITCODE -ne 0 -and $output -match 'Standalone ZCode CLI setup failed') 'a failed ZCode setup was reported complete'
    Remove-Item -LiteralPath (Join-Path $markers 'fail-zcode-setup')
    # A failed required local step is reported, and the install exits nonzero.
    Remove-Item -LiteralPath (Join-Path $markers "ran-setup-openrouter-registry.sh")
    Set-Content -LiteralPath (Join-Path $markers "fail-setup-deepseek-harness.sh") -Value x
    $output = Invoke-Installer $fixture (Join-Path $TempRoot "deepseek-key-store\claude") (Join-Path $TempRoot "deepseek-key-store\codex")
    $deepseekExit = $LASTEXITCODE
    Assert-True ($deepseekExit -ne 0 -and $output -match "Install incomplete" -and $output -match "setup-deepseek-harness.sh exited 7") "a failed DeepSeek harness install was not reported as incomplete"
    Assert-True (-not ($output -match "harness, registry and protected key store are ready")) "a failed DeepSeek harness install was reported ready"
    # Owner ruling 2026-12-08: Qwen is a retired reviewer; the installer never prepares its store.
    Assert-True (-not ($output -match "Qwen")) "the Windows installer still runs a retired Qwen stage"

    # Muse reviews cannot fetch from 1Password. The Windows install must
    # populate the protected store explicitly, even before Muse Code exists.
    $fixture = New-Fixture "muse-key-store"
    $fixtureMuse = Join-Path $fixture "bin\ai-muse"
    $museFixtureScript = @'
#!/usr/bin/env bash
[ "$1" = store-key ] && [ "$2" = --if-missing ] && [ "$AI_MUSE_CALLER" = installer ] || exit 17
printf ready > "$(dirname "$0")/muse-store-called"
'@
    [IO.File]::WriteAllText($fixtureMuse, $museFixtureScript + "`n")
    git -C $fixture add bin/ai-muse
    git -C $fixture -c "core.hooksPath=$NoHooks" commit -m "add Muse key-store fixture" | Out-Null
    git -C $fixture push | Out-Null
    Invoke-Installer $fixture (Join-Path $TempRoot "muse-key-store\dry-claude") (Join-Path $TempRoot "muse-key-store\dry-codex") -SkillsDryRun | Out-Null
    Assert-True (-not (Test-Path (Join-Path $fixture "bin\muse-store-called"))) "skills dry-run prepared the Muse key store"
    $oldMuseCaller = $env:AI_MUSE_CALLER
    try {
        $env:AI_MUSE_CALLER = 'prior-caller'
        $output = Invoke-Installer $fixture (Join-Path $TempRoot "muse-key-store\claude") (Join-Path $TempRoot "muse-key-store\codex")
        Assert-True ($env:AI_MUSE_CALLER -eq 'prior-caller') "Muse install stage did not restore the caller identity"
    } finally {
        $env:AI_MUSE_CALLER = $oldMuseCaller
    }
    Assert-True (Test-Path (Join-Path $fixture "bin\muse-store-called")) "Muse install stage did not invoke store-key --if-missing"
    Assert-True ($output -match "Muse protected per-user key store is ready") "Muse install stage did not report protected key-store readiness"

    # Repository-scoped skills (config/skill-scope.json): skip globals,
    # quarantine any existing global copy, reject protected skills, deliver to
    # nested clone + non-git multi-repo parent, and leave git-tracked copies alone.
    $fixture = New-Fixture "scoped-skills"
    New-TestSkill $fixture "shared" "repo-only-skill"
    New-TestSkill $fixture "shared" "protected-skill"
    New-Item -ItemType Directory -Force -Path (Join-Path $fixture "config") | Out-Null
    '{"schema_version":1,"skills":{"repo-only-skill":["demo-app"]}}' | Set-Content -LiteralPath (Join-Path $fixture "config\skill-scope.json")
    '{"schema_version":1,"repeated_run_minimum":3,"platforms":["windows","linux"],"protected_skills":["protected-skill"]}' | Set-Content -LiteralPath (Join-Path $fixture "config\skill-trigger-policy.json")
    $idFile = Join-Path $TempRoot "scoped-skills\identities.tsv"
    "demo-app`tgithub.com/example/demo-app" | Set-Content -LiteralPath $idFile
    $scanRoot = Join-Path $TempRoot "scoped-skills\clones"
    $parentDir = Join-Path $scanRoot "dflow_plm"
    $childRepo = Join-Path $parentDir "demo-app"
    New-Item -ItemType Directory -Force -Path (Join-Path $childRepo ".agents\skills\repo-only-skill") | Out-Null
    git -C $childRepo init -q
    git -C $childRepo remote add origin https://github.com/example/demo-app.git
    @("---", "name: repo-only-skill", "description: tracked-upstream", "---") | Set-Content -LiteralPath (Join-Path $childRepo ".agents\skills\repo-only-skill\SKILL.md")
    git -C $childRepo -c user.name=Fixture -c user.email=fixture@example.invalid -c commit.gpgSign=false add .agents/skills/repo-only-skill/SKILL.md
    git -C $childRepo -c user.name=Fixture -c user.email=fixture@example.invalid -c commit.gpgSign=false commit -qm "track" | Out-Null
    git -C $fixture add config/skill-scope.json config/skill-trigger-policy.json skills/shared/repo-only-skill skills/shared/protected-skill
    git -C $fixture -c "core.hooksPath=$NoHooks" commit -m "add scoped skill fixture" | Out-Null
    git -C $fixture push | Out-Null

    $scopedClaude = Join-Path $TempRoot "scoped-skills\claude"
    $scopedCodex = Join-Path $TempRoot "scoped-skills\codex"
    # Seed old global copy to prove quarantine runs for scoped skills.
    New-Item -ItemType Directory -Force -Path (Join-Path $scopedClaude "skills\repo-only-skill") | Out-Null
    "old global" | Set-Content -LiteralPath (Join-Path $scopedClaude "skills\repo-only-skill\SKILL.md")
    "" | Set-Content -LiteralPath (Join-Path $scopedClaude "skills\repo-only-skill\.ai-devops-managed")

    $oldIdEnv = $env:AI_REPO_IDENTITY_FILE
    $oldRootsEnv = $env:AI_REPO_CLONE_ROOTS
    try {
        $env:AI_REPO_IDENTITY_FILE = $idFile
        $env:AI_REPO_CLONE_ROOTS = $scanRoot
        $childExclude = Join-Path $childRepo ".git\info\exclude"
        $excludeBefore = if (Test-Path -LiteralPath $childExclude) { Get-Content -Raw -LiteralPath $childExclude } else { "" }
        $dryOutput = Invoke-Installer $fixture $scopedClaude $scopedCodex -SkillsDryRun
        $excludeAfter = if (Test-Path -LiteralPath $childExclude) { Get-Content -Raw -LiteralPath $childExclude } else { "" }
        Assert-True ($excludeBefore -eq $excludeAfter) "skills dry-run wrote the clone git exclude"
        Assert-True ($dryOutput -match "\[skills-dry-run\] exclude \.claude/skills/") "skills dry-run did not report the planned git exclude"
        Assert-True (-not (Test-Path (Join-Path $parentDir ".claude"))) "skills dry-run wrote the parent folder"
        $output = Invoke-Installer $fixture $scopedClaude $scopedCodex
    } finally {
        if ($null -ne $oldIdEnv) { $env:AI_REPO_IDENTITY_FILE = $oldIdEnv } else { Remove-Item Env:\AI_REPO_IDENTITY_FILE -ErrorAction SilentlyContinue }
        if ($null -ne $oldRootsEnv) { $env:AI_REPO_CLONE_ROOTS = $oldRootsEnv } else { Remove-Item Env:\AI_REPO_CLONE_ROOTS -ErrorAction SilentlyContinue }
    }
    Assert-True (-not (Test-Path (Join-Path $scopedClaude "skills\repo-only-skill"))) "scoped skill installed globally in Claude"
    Assert-True (-not (Test-Path (Join-Path $scopedCodex "skills\repo-only-skill"))) "scoped skill installed globally in Codex"
    Assert-True (Test-Path (Join-Path $scopedClaude "skills-quarantine\repo-only-skill\SKILL.md")) "old global scoped skill was not quarantined"
    Assert-True (Test-Path (Join-Path $parentDir ".claude\skills\repo-only-skill\SKILL.md")) "parent folder missing .claude skill"
    Assert-True (Test-Path (Join-Path $parentDir ".agents\skills\repo-only-skill\SKILL.md")) "parent folder missing .agents skill"
    Assert-True (Test-Path (Join-Path $childRepo ".claude\skills\repo-only-skill\SKILL.md")) "child repo missing .claude skill"
    Assert-True ((Get-Content -Raw -LiteralPath (Join-Path $childRepo ".agents\skills\repo-only-skill\SKILL.md")) -match "tracked-upstream") "git-tracked skill was overwritten"
    Assert-True (-not (git -C $childRepo status --porcelain)) "child repo working tree dirty after scoped skill install"
    Assert-True (-not (Test-Path (Join-Path $scanRoot ".claude\skills\repo-only-skill"))) "scan root received scoped skill"
    Assert-True ((Get-Content -LiteralPath (Join-Path $childRepo ".git\info\exclude")) -contains ".claude/skills/") "clone git exclude missing .claude/skills/"

    '{"schema_version":1,"skills":{"protected-skill":["demo-app"]}}' | Set-Content -LiteralPath (Join-Path $fixture "config\skill-scope.json")
    git -C $fixture add config/skill-scope.json
    git -C $fixture -c "core.hooksPath=$NoHooks" commit -m "invalid protected scope" | Out-Null
    git -C $fixture push | Out-Null
    $rejected = $false
    try {
        $null = Invoke-Installer $fixture $scopedClaude $scopedCodex
    } catch {
        if ($_.Exception.Message -match "protected") { $rejected = $true }
    }
    Assert-True $rejected "protected skill in skill-scope.json was not rejected"

    # Claude hook registration (#4192 step 2a): test-mode skips hooks by default;
    # when exercised against fixture stubs, the installer calls the PR-poll guard
    # installer and reports a failure as incomplete.
    $fixture = New-Fixture "pr-poll-guard-hook"
    $fixtureBin = Join-Path $fixture "bin"
    $markers = Split-Path -Parent $fixture
    foreach ($hookTool in @("ai-install-knowledge-hook", "ai-install-completion-check-hook", "ai-install-pr-poll-guard-hook")) {
        [IO.File]::WriteAllText((Join-Path $fixtureBin $hookTool), "#!/usr/bin/env bash`n[ -f `"`$(dirname `"`$0`")/../../fail-$hookTool`" ] && exit 7`ntouch `"`$(dirname `"`$0`")/../../ran-$hookTool`"`n")
    }
    git -C $fixture add bin
    git -C $fixture -c "core.hooksPath=$NoHooks" commit -m "add hook installer stubs" | Out-Null
    git -C $fixture push | Out-Null

    $output = Invoke-Installer $fixture (Join-Path $TempRoot "pr-poll-guard-hook\claude") (Join-Path $TempRoot "pr-poll-guard-hook\codex")
    Assert-True (-not (Test-Path (Join-Path $markers "ran-ai-install-pr-poll-guard-hook"))) "default test mode did not skip PR-poll guard hook installer"

    $oldRunHooks = $env:AI_DEVOPS_TEST_RUN_HOOKS
    try {
        $env:AI_DEVOPS_TEST_RUN_HOOKS = '1'
        $output = Invoke-Installer $fixture (Join-Path $TempRoot "pr-poll-guard-hook\claude") (Join-Path $TempRoot "pr-poll-guard-hook\codex")
        Assert-True (Test-Path (Join-Path $markers "ran-ai-install-pr-poll-guard-hook")) "Windows installer did not call ai-install-pr-poll-guard-hook"
        Assert-True (($output -match "AI DevOps repo:") -and -not ($output -match "Install incomplete")) "complete PR-poll guard hook install was reported incomplete"

        Set-Content -LiteralPath (Join-Path $markers "fail-ai-install-pr-poll-guard-hook") -Value x
        $output = Invoke-Installer $fixture (Join-Path $TempRoot "pr-poll-guard-hook\claude") (Join-Path $TempRoot "pr-poll-guard-hook\codex")
        Assert-True ($LASTEXITCODE -ne 0 -and $output -match "Install incomplete" -and $output -match "Claude PR-poll guard hook: exit 7") "failed PR-poll guard hook install was not reported incomplete"
    } finally {
        if ($null -ne $oldRunHooks) { $env:AI_DEVOPS_TEST_RUN_HOOKS = $oldRunHooks } else { Remove-Item Env:\AI_DEVOPS_TEST_RUN_HOOKS -ErrorAction SilentlyContinue }
    }

    Write-Host "PASS: install-ai-devops-windows"
} finally {
    Remove-Item -LiteralPath $TempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
