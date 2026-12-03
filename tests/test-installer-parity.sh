#!/usr/bin/env bash
#
# Both installers must produce the SAME managed outcome from the same source.
#
# Why this test exists: Windows has two installers (bin/ai-install-skills for
# Git Bash, bin/install-ai-devops-windows.ps1 for native PowerShell), and step 7
# gave both a reconciliation engine. If they drift apart, a machine installed
# with one and refreshed with the other sees phantom local edits and pointless
# backups. The managed marker is the contract, so it is compared byte for byte.
#
# Runs wherever pwsh is installed, Linux CI included, and skips (exit 0) only
# where it is not. Its ZCode part applies on Windows only.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../tools/lib/path-identity.sh
source "$REPO_ROOT/tools/lib/path-identity.sh"

if ! command -v pwsh >/dev/null 2>&1; then
  echo "SKIP: pwsh not installed — nothing to compare against."
  exit 0
fi

on_windows=0
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) on_windows=1 ;; esac

# The production installer is deliberately Windows PowerShell 5.1-safe. Use
# that runtime for the cross-installer direction when Windows provides it, so
# CI cannot pass under pwsh 7 while the documented install command is broken.
PS_CROSS_BIN=pwsh
command -v powershell.exe >/dev/null 2>&1 && PS_CROSS_BIN=powershell.exe

TMP_ROOT="$(mktemp -d)"
start_dir="$(pwd -P)"
real_home="${HOME:-}"
: > "$TMP_ROOT/started"
checked_ps_cache=0

# Check both the physical starting folder and (when distinct) the PowerShell
# fallback cache path under the real HOME so pre-existing files in $HOME/Microsoft
# do not false-positive while any cache written during this run is still caught.
check_no_stray_ps_cache() {
  if [ -e "$start_dir/Microsoft" ] && [ -n "$(find "$start_dir/Microsoft" -newer "$TMP_ROOT/started" -print -quit 2>/dev/null)" ]; then
    echo "FAIL: the test left a Microsoft folder in the folder it was started from ($start_dir/Microsoft)" >&2
    return 1
  fi
  if [ -n "$real_home" ] && ! ai_same_path "$real_home" "$start_dir"; then
    local home_cache="$real_home/Microsoft/Windows/PowerShell/ModuleAnalysisCache"
    if [ -e "$home_cache" ] && [ "$home_cache" -nt "$TMP_ROOT/started" ]; then
      echo "FAIL: the test left a PowerShell module analysis cache under $home_cache" >&2
      return 1
    fi
  fi
  return 0
}

cleanup() {
  local rc=$?
  trap - EXIT
  if [ "$checked_ps_cache" -eq 0 ] && [ -e "$TMP_ROOT/started" ]; then
    check_no_stray_ps_cache || rc=1
  fi
  rm -rf "$TMP_ROOT"
  exit "$rc"
}
trap cleanup EXIT

# The cross-installer runs below start Windows PowerShell 5.1 with a temporary
# USERPROFILE. That edition then cannot find the user's Local Application Data
# folder, so when it saves its module analysis cache the cache lands under the
# folder this test was started from (Microsoft/Windows/PowerShell/
# ModuleAnalysisCache). Naming the cache inside the temporary folder keeps it
# there; an edition that does not read the variable keeps its usual cache
# location.
module_cache_native="$(cygpath -w "$TMP_ROOT/ModuleAnalysisCache" 2>/dev/null || echo "$TMP_ROOT/ModuleAnalysisCache")"
# PSModuleAnalysisCachePath only redirects PowerShell's module analysis cache file; it does not alter installer behavior.
export PSModuleAnalysisCachePath="$module_cache_native"

fail() { echo "FAIL: $*" >&2; exit 1; }

fixture="$TMP_ROOT/repo"
mkdir -p "$fixture/bin" "$fixture/config" "$fixture/templates/system" \
  "$fixture/skills/claude/client-claude" "$fixture/skills/codex/client-codex" \
  "$fixture/skills/shared/shared-one/agents"
cp "$REPO_ROOT/bin/ai-install-skills" "$fixture/bin/ai-install-skills"
mkdir -p "$fixture/tools/lib" && cp "$REPO_ROOT/tools/lib/"{globals-common,path-identity}.sh "$fixture/tools/lib/"
printf '%s\n' '---' 'name: client-claude' 'description: test' '---' > "$fixture/skills/claude/client-claude/SKILL.md"
printf '%s\n' '---' 'name: client-codex' 'description: test' '---' > "$fixture/skills/codex/client-codex/SKILL.md"
printf '%s\n' '---' 'name: shared-one' 'description: test' '---' > "$fixture/skills/shared/shared-one/SKILL.md"
# A nested file proves both engines record sub-paths the same way.
printf '%s\n' 'model: test' > "$fixture/skills/shared/shared-one/agents/openai.yaml"
: > "$fixture/config/retired-skills.txt"
printf '%s\n' '# test Claude global' > "$fixture/templates/system/CLAUDE-global.md"
printf '%s\n' '# test Codex global' > "$fixture/templates/system/AGENTS-global-codex.md"
printf '%s\n' '# test ZCode global' > "$fixture/templates/system/AGENTS-global-zcode.md"
printf '%s\n' '# test MiMo global' > "$fixture/templates/system/AGENTS-global-mimo.md"
git -C "$fixture" init -q -b main
git -C "$fixture" config core.autocrlf false
git -C "$fixture" -c user.name=t -c user.email=t@example.invalid \
  -c commit.gpgsign=false add . >/dev/null
git -C "$fixture" -c user.name=t -c user.email=t@example.invalid \
  -c commit.gpgsign=false commit -qm fixture >/dev/null
remote="$TMP_ROOT/remote.git"
git init -q --bare "$remote"
git -C "$fixture" remote add origin "$remote"
git -C "$fixture" push -q -u origin main
remote_url="$(git -C "$fixture" remote get-url origin)"

echo "1/2 fresh install: Bash and PowerShell agree file for file"
mkdir -p "$TMP_ROOT/bash/codex" "$TMP_ROOT/ps/codex" "$TMP_ROOT/ps/mimo" "$TMP_ROOT/bash/mimo"
mkdir -p "$TMP_ROOT/bash/zcode" "$TMP_ROOT/ps/zcode"
mkdir -p "$TMP_ROOT/profile"
profile_native="$(cygpath -w "$TMP_ROOT/profile" 2>/dev/null || echo "$TMP_ROOT/profile")"
locked_installer="$(cygpath -w "$REPO_ROOT/tests/fixtures/installer-parity-locked.ps1" 2>/dev/null || echo "$REPO_ROOT/tests/fixtures/installer-parity-locked.ps1")"
"$PS_CROSS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$locked_installer" -TestLockContract || fail 'parity lock contract failed'
# The fixture repo holds skills and templates only, not bin/ai-git-identity, so
# the installer's machine-tools gate must be skipped here — exactly as
# tests/test-ai-install-skills.sh does. Without it the installer correctly exits
# 1 with "SYNC INCOMPLETE" and this whole suite dies at its first step.
# installer-parity-locked.ps1 does not accept -AntigravityHome, so the
# PowerShell side isolates $AntigravityHome via USERPROFILE (Windows) / HOME
# (non-Windows) -> $TMP_ROOT/profile/.gemini/config.
ps_home_env=()
if [ "$on_windows" -eq 0 ]; then
  ps_home_env=(HOME="$TMP_ROOT/profile" AI_GH_STATE_DIR="${AI_GH_STATE_DIR:-$real_home/.ai-devops/gh-throttle}")
fi
AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE=1 \
HOME="$TMP_ROOT/profile" USERPROFILE="$profile_native" AI_INSTALL_LOG="$TMP_ROOT/bash-install.tsv" \
CLAUDE_HOME="$TMP_ROOT/bash/claude" CODEX_HOME="$TMP_ROOT/bash/codex" \
ZCODE_HOME="$TMP_ROOT/bash/zcode" MIMO_HOME="$TMP_ROOT/bash/mimo" \
ANTIGRAVITY_HOME="$TMP_ROOT/bash/antigravity" \
  bash "$fixture/bin/ai-install-skills" >"$TMP_ROOT/bash-install.log" 2>&1 || {
    cat "$TMP_ROOT/bash-install.log" >&2
    fail 'Bash fixture install failed'
  }
env ${ps_home_env[@]+"${ps_home_env[@]}"} \
USERPROFILE="$profile_native" \
AI_DEVOPS_INSTALL_TEST_MODE=1 AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE=1 AI_DEVOPS_TEST_EXPECTED_REMOTE="$remote_url" \
"$PS_CROSS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$locked_installer" \
  -Installer "$(cygpath -w "$REPO_ROOT/bin/install-ai-devops-windows.ps1" 2>/dev/null || echo "$REPO_ROOT/bin/install-ai-devops-windows.ps1")" \
  -RepoPath "$(cygpath -w "$fixture" 2>/dev/null || echo "$fixture")" \
  -ClaudeHome "$(cygpath -w "$TMP_ROOT/ps/claude" 2>/dev/null || echo "$TMP_ROOT/ps/claude")" \
  -CodexHome "$(cygpath -w "$TMP_ROOT/ps/codex" 2>/dev/null || echo "$TMP_ROOT/ps/codex")" \
  -ZCodeHome "$(cygpath -w "$TMP_ROOT/ps/zcode" 2>/dev/null || echo "$TMP_ROOT/ps/zcode")" \
  -MimoHome "$(cygpath -w "$TMP_ROOT/ps/mimo" 2>/dev/null || echo "$TMP_ROOT/ps/mimo")" \
  -AgentsSkillsRoot "$(cygpath -w "$TMP_ROOT/agents-skills" 2>/dev/null || echo "$TMP_ROOT/agents-skills")" \
  >"$TMP_ROOT/powershell-install.log" 2>&1 || {
    cat "$TMP_ROOT/powershell-install.log" >&2
    fail 'PowerShell fixture install failed'
  }
# No skill is doubled (the second ZCode skill root does not exist here), so
# the installer must leave ZCode's config alone: not even create it.
grep -Fq 'sees each skill once' "$TMP_ROOT/powershell-install.log" \
  || { cat "$TMP_ROOT/powershell-install.log" >&2; fail 'installer did not report that no ZCode skill is doubled'; }
[[ -e "$TMP_ROOT/ps/zcode/cli/config.json" ]] \
  && fail 'installer wrote a ZCode config although no skill is doubled'

listing() { (cd "$1" && find skills -type f | LC_ALL=C sort); }
for client in claude codex; do
  diff <(listing "$TMP_ROOT/bash/$client") <(listing "$TMP_ROOT/ps/$client") \
    || fail "$client: installers wrote different file sets"
  # The marker is the contract between the two engines: same hashes, same paths.
  diff "$TMP_ROOT/bash/$client/skills/shared-one/.ai-devops-managed" \
       "$TMP_ROOT/ps/$client/skills/shared-one/.ai-devops-managed" \
    || fail "$client: managed markers differ between installers"
done
for client in zcode mimo; do
  diff "$TMP_ROOT/bash/$client/AGENTS.md" "$TMP_ROOT/ps/$client/AGENTS.md" \
    || fail "$client: installers wrote different global instructions"
  cp "$TMP_ROOT/bash/$client/AGENTS.md" "$TMP_ROOT/$client-with-machine.md"
  printf '\n---\n\n## Machine facts\r\nA client-local fact.\r\nLast line without a newline.' \
    >> "$TMP_ROOT/$client-with-machine.md"
  for engine in bash ps; do
    cp "$TMP_ROOT/$client-with-machine.md" "$TMP_ROOT/$engine/$client/AGENTS.md"
  done
done

echo "2/2 cross-installer refresh reports 'up to date', not local edits"
# The real failure this guards: install with one, refresh with the other. If the
# marker formats disagreed at all, the second installer would see local edits,
# back everything up, and rewrite it.
out="$(AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE=1 \
  HOME="$TMP_ROOT/profile" USERPROFILE="$profile_native" AI_INSTALL_LOG="$TMP_ROOT/bash-install.tsv" \
  CLAUDE_HOME="$TMP_ROOT/ps/claude" CODEX_HOME="$TMP_ROOT/ps/codex" \
  ZCODE_HOME="$TMP_ROOT/ps/zcode" MIMO_HOME="$TMP_ROOT/ps/mimo" \
  ANTIGRAVITY_HOME="$TMP_ROOT/ps/antigravity" \
  bash "$fixture/bin/ai-install-skills" 2>&1)"
if grep -Fq 'LOCAL EDITS' <<<"$out"; then printf '%s\n' "$out" >&2; fail "Bash saw PowerShell's install as locally edited"; fi
grep -Fq '= shared-one (shared) up to date' <<<"$out" || fail "Bash did not accept PowerShell's install"
for label in ZCode MiMo; do
  grep -Fq "$label global instructions already up to date (machine section kept)." <<<"$out" \
    || fail "Bash did not recognize the current $label global with machine instructions"
done
[[ -e "$TMP_ROOT/ps/claude/skills-backup" ]] && fail "cross-installer refresh made a backup"

# Force the optional GitHub login probe to be unauthenticated. Windows
# PowerShell 5.1 must treat that ordinary native nonzero exit as information,
# not a terminating NativeCommandError that aborts an otherwise valid install.
gh_config_dir="$TMP_ROOT/empty-gh-config"
mkdir -p "$gh_config_dir"
gh_config_native="$(cygpath -w "$gh_config_dir" 2>/dev/null || echo "$gh_config_dir")"
# A same-named copy of a toolkit skill in ZCode's second skill root makes every
# ZCode subagent refuse the bare name (#2795); the installer must hide it from
# ZCode in ZCode's own config. ZCode runs on Windows only, so that is proved on
# Windows. This refresh is also the one that runs under Windows PowerShell 5.1
# wherever Windows provides it, so it proves that edition too. Elsewhere the
# installer must report the stage as not applicable and write nothing.
mkdir -p "$TMP_ROOT/agents-skills/shared-one"
printf '%s\n' '---' 'name: shared-one' 'description: test' '---' > "$TMP_ROOT/agents-skills/shared-one/SKILL.md"
# Prove the real native-probe helper and the real optional-login decision with
# deterministic native exits. Shared-runner admission can legitimately return
# 75 without attempting authentication; that is deferral, never login success.
cat > "$TMP_ROOT/native-probe-contract.ps1" <<'PS'
param([string]$Installer, [string]$Scratch)
$ErrorActionPreference = 'Stop'
$tokens = $null; $errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($Installer, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw 'installer parse failed' }
$function = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Invoke-NativeProbe' }, $true)
if (-not $function) { throw 'native probe helper absent' }
Invoke-Expression $function.Extent.Text
$decision = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.IfStatementAst] -and $n.Extent.Text.StartsWith('if ($ghProbe.ExitCode -eq 75)') }, $true)
if (-not $decision) { throw 'optional probe decision absent' }
function Write-Note { param([string]$Text) $script:note = $Text }
$native = (Get-Process -Id $PID).Path
foreach ($code in @(1, 75)) {
    $scriptPath = Join-Path $Scratch "probe-$code.ps1"
    [IO.File]::WriteAllText($scriptPath, "[Console]::Error.WriteLine('fixture native failure'); exit $code")
    $ghProbe = Invoke-NativeProbe -Command $native -Arguments @('-NoProfile', '-File', $scriptPath)
    if ($ghProbe.ExitCode -ne $code -or $ghProbe.ExitCode -eq 0) { throw 'native exit was lost' }
    if ($ErrorActionPreference -ne 'Stop') { throw 'native probe changed caller error handling' }
    $script:note = $null
    Invoke-Expression $decision.Extent.Text
    if ($code -eq 75) {
        if ($script:note -ne 'GitHub login check deferred because Git Bash or the shared GitHub gate is unavailable.') { throw '75 was not bounded deferral' }
        if ($script:note -match 'logged in|success') { throw 'deferral became authentication success' }
    } elseif ($script:note -ne 'GitHub CLI is installed but not logged in. Run: gh auth login') {
        throw 'unauthenticated exit was not reported'
    }
}
PS
"$PS_CROSS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$TMP_ROOT/native-probe-contract.ps1" 2>/dev/null || echo "$TMP_ROOT/native-probe-contract.ps1")" \
  -Installer "$(cygpath -w "$REPO_ROOT/bin/install-ai-devops-windows.ps1" 2>/dev/null || echo "$REPO_ROOT/bin/install-ai-devops-windows.ps1")" \
  -Scratch "$(cygpath -w "$TMP_ROOT" 2>/dev/null || echo "$TMP_ROOT")" \
  || fail 'deterministic native optional-probe contract failed'
set +e
out="$(env ${ps_home_env[@]+"${ps_home_env[@]}"} \
  GH_CONFIG_DIR="$gh_config_native" GH_TOKEN= GITHUB_TOKEN= \
  USERPROFILE="$profile_native" \
  AI_DEVOPS_INSTALL_TEST_MODE=1 AI_DEVOPS_SKIP_MACHINE_TOOLS_GATE=1 AI_DEVOPS_TEST_EXPECTED_REMOTE="$remote_url" \
  "$PS_CROSS_BIN" -NoProfile -ExecutionPolicy Bypass -File "$locked_installer" \
  -Installer "$(cygpath -w "$REPO_ROOT/bin/install-ai-devops-windows.ps1" 2>/dev/null || echo "$REPO_ROOT/bin/install-ai-devops-windows.ps1")" \
  -RepoPath "$(cygpath -w "$fixture" 2>/dev/null || echo "$fixture")" \
  -ClaudeHome "$(cygpath -w "$TMP_ROOT/bash/claude" 2>/dev/null || echo "$TMP_ROOT/bash/claude")" \
  -CodexHome "$(cygpath -w "$TMP_ROOT/bash/codex" 2>/dev/null || echo "$TMP_ROOT/bash/codex")" \
  -ZCodeHome "$(cygpath -w "$TMP_ROOT/bash/zcode" 2>/dev/null || echo "$TMP_ROOT/bash/zcode")" \
  -MimoHome "$(cygpath -w "$TMP_ROOT/bash/mimo" 2>/dev/null || echo "$TMP_ROOT/bash/mimo")" \
  -AgentsSkillsRoot "$(cygpath -w "$TMP_ROOT/agents-skills" 2>/dev/null || echo "$TMP_ROOT/agents-skills")" \
  2>&1)"
cross_rc=$?
set -e
if [ "$cross_rc" -ne 0 ]; then printf '%s\n' "$out" >&2; fail "PowerShell cross-installer refresh exited $cross_rc"; fi
if [ "$on_windows" -eq 1 ]; then
  zcode_shadow_config="$(cygpath -w "$TMP_ROOT/bash/zcode/cli/config.json" 2>/dev/null || echo "$TMP_ROOT/bash/zcode/cli/config.json")"
  [[ -f "$zcode_shadow_config" ]] || { printf '%s\n' "$out" >&2; fail 'cross-installer did not write ZCode config for the doubled skill copy'; }
  # Exactly one switch, off, for that copy. Compared by suffix and without
  # case: a hosted runner's temporary folder reaches this test spelled short
  # (RUNNER~1) and the entry names it long (runneradmin).
  jq -e --arg suffix 'agents-skills\shared-one\skill.md' '
    (.skill | type == "object" and length == 1)
    and (.skill | to_entries | all(.value.enable == false))
    and (.skill | keys | all(ascii_downcase | endswith($suffix)))
  ' "$zcode_shadow_config" >/dev/null 2>&1 \
    || { printf '%s\n' "$out" "$zcode_shadow_config:" "$(cat "$zcode_shadow_config")" >&2; fail 'ZCode config lacks the entry that hides the doubled copy of shared-one'; }
else
  [[ -e "$TMP_ROOT/bash/zcode/cli/config.json" ]] && fail 'a non-Windows installer wrote a ZCode config'
  grep -Fq 'Not Windows - ZCode runs on Windows only; nothing to hide.' <<<"$out" \
    || { printf '%s\n' "$out" >&2; fail 'a non-Windows installer did not report the ZCode skill-shadow stage as not applicable'; }
fi
# The installer reports one of a few honest probe outcomes depending on what
# the host actually offers: gh logged out, gh logged in (a self-hosted host can
# still see a login through a keyring or helper the forced env does not cover),
# the probe deferred because Git Bash or the shared GitHub gate is unavailable,
# or gh absent. The guarantee is that the probe's outcome is reported and the
# install is not aborted. Print the output on failure so the next occurrence is
# diagnosable rather than a bare assertion.
if command -v gh >/dev/null 2>&1; then
  grep -Eq 'GitHub CLI is installed (and logged in|but not logged in)|GitHub login check deferred because Git Bash or the shared GitHub gate is unavailable\.' <<<"$out" \
    || { printf '%s\n' "$out" >&2; fail "PowerShell cross-installer did not report unauthenticated, logged-in or bounded-deferred optional GitHub probe"; }
else
  grep -Fq 'GitHub CLI not found' <<<"$out" \
    || { printf '%s\n' "$out" >&2; fail "PowerShell cross-installer did not handle a missing optional GitHub CLI"; }
fi
if grep -Fq 'LOCAL EDITS' <<<"$out"; then printf '%s\n' "$out" >&2; fail "PowerShell saw Bash's install as locally edited"; fi
grep -Fq '= shared-one (shared) up to date' <<<"$out" || fail "PowerShell did not accept Bash's install"
for label in ZCode MiMo; do
  grep -Fq "$label global instructions already up to date (machine section kept)." <<<"$out" \
    || fail "PowerShell did not recognize the current $label global with machine instructions"
done
[[ -e "$TMP_ROOT/bash/claude/skills-backup" ]] && fail "cross-installer refresh made a backup"
for engine in bash ps; do
  for client in zcode mimo; do
    cmp -s "$TMP_ROOT/$client-with-machine.md" "$TMP_ROOT/$engine/$client/AGENTS.md" \
      || fail "$engine refresh changed the $client global with machine instructions"
    [[ ! -e "$TMP_ROOT/$engine/$client/globals-backup" ]] \
      || fail "$engine refresh backed up an up-to-date $client global"
  done
done
[[ "$PS_CROSS_BIN" != powershell.exe ]] || powershell.exe -NoProfile -Command '$PSVersionTable.PSVersion.Major' | tr -d '\r' | grep -qx 5 \
  || fail "cross-installer check did not run under Windows PowerShell 5.1"
# Directly verify on Windows that PowerShell 5.1 honors PSModuleAnalysisCachePath
# when USERPROFILE is redirected, instead of falling back to a relative path under cwd.
if [ "$on_windows" -eq 1 ] && [ "$PS_CROSS_BIN" = powershell.exe ]; then
  ps_cache_resolved="$(
    cd "$TMP_ROOT"
    USERPROFILE="$profile_native" powershell.exe -NoProfile -Command '
      $t = [PSObject].Assembly.GetType("System.Management.Automation.AnalysisCacheData")
      $f = $t.GetField("cacheStoreLocation", [Reflection.BindingFlags]"NonPublic,Static")
      $f.GetValue($null)
    ' | tr -d '\r'
  )" || fail "could not inspect Windows PowerShell 5.1 module analysis cache location"
  ai_same_path "$ps_cache_resolved" "$TMP_ROOT/ModuleAnalysisCache" \
    || fail "Windows PowerShell 5.1 resolved module cache to '$ps_cache_resolved' instead of '$module_cache_native'"
fi
# End-of-run check (the EXIT trap also runs this on early failure paths).
checked_ps_cache=1
check_no_stray_ps_cache || exit 1

echo "PASS: installer parity"
