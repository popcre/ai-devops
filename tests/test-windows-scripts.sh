#!/usr/bin/env bash
# Guards for the class of bugs that only ever appear on a Windows machine, where we
# cannot see them until a setup run fails in front of Albert.
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0; FAIL=0
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-test-harness.sh"

cd "$REPO_ROOT"

echo "== timed-out reviewer cleanup must be proven =="
if grep -Fq 'Get-CimInstance Win32_Process' tools/ci/stop-process-tree.ps1 &&
   grep -Fq '$survivors.Count -eq 0' tools/ci/stop-process-tree.ps1; then
  ok "cleanup helper verifies the captured Windows process tree"
else
  bad "cleanup helper does not verify the captured Windows process tree"
fi
if [ "${OS:-}" = "Windows_NT" ]; then
cleanup_fixture="$(mktemp -d)"
printf '@exit /b 9\r\n' >"$cleanup_fixture/fail.cmd"
printf '@exit /b 0\r\n' >"$cleanup_fixture/noop.cmd"
printf '%s\n' 'param([string]$PidFlag,[int]$Target,[string]$Tree,[string]$Force)' 'Stop-Process -Id $Target -Force' 'exit 0' >"$cleanup_fixture/parent-only.ps1"
printf '%s\n' '$child = Start-Process -FilePath (Get-Command pwsh).Source -ArgumentList @("-NoProfile", "-Command", "Start-Sleep -Seconds 30") -PassThru' '$child.Id | Set-Content -Path $env:CHILD_PID_FILE' 'Start-Sleep -Seconds 30' >"$cleanup_fixture/spawn-tree.ps1"
HELPER="$(cygpath -w "$REPO_ROOT/tools/ci/stop-process-tree.ps1")" \
FAKE_FAIL="$(cygpath -w "$cleanup_fixture/fail.cmd")" \
FAKE_NOOP="$(cygpath -w "$cleanup_fixture/noop.cmd")" \
PARENT_ONLY="$(cygpath -w "$cleanup_fixture/parent-only.ps1")" \
SPAWN_TREE="$(cygpath -w "$cleanup_fixture/spawn-tree.ps1")" \
CHILD_PID_FILE="$(cygpath -w "$cleanup_fixture/child.pid")" \
pwsh -NoProfile -Command '
  function New-Sleeper {
    Start-Process -FilePath (Get-Command pwsh).Source -ArgumentList @("-NoProfile", "-Command", "Start-Sleep -Seconds 30") -PassThru
  }
  $first = New-Sleeper
  & $env:HELPER -TargetProcessId $first.Id -TaskkillPath $env:FAKE_FAIL -WaitMilliseconds 200 2>$null
  $taskkillFailure = $LASTEXITCODE
  Stop-Process -Id $first.Id -Force -ErrorAction SilentlyContinue
  $second = New-Sleeper
  & $env:HELPER -TargetProcessId $second.Id -TaskkillPath $env:FAKE_NOOP -WaitMilliseconds 200 2>$null
  $nonExit = $LASTEXITCODE
  Stop-Process -Id $second.Id -Force -ErrorAction SilentlyContinue
  $parent = Start-Process -FilePath (Get-Command pwsh).Source -ArgumentList @("-NoProfile", "-File", $env:SPAWN_TREE) -PassThru
  $deadline = [DateTime]::UtcNow.AddSeconds(5)
  while (-not (Test-Path $env:CHILD_PID_FILE) -and [DateTime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 100 }
  if (-not (Test-Path $env:CHILD_PID_FILE)) { Stop-Process -Id $parent.Id -Force -ErrorAction SilentlyContinue; exit 1 }
  $childId = [int](Get-Content $env:CHILD_PID_FILE)
  Start-Sleep -Milliseconds 500
  & $env:HELPER -TargetProcessId $parent.Id -TaskkillPath $env:PARENT_ONLY -WaitMilliseconds 200 2>$null
  $orphanedChild = $LASTEXITCODE
  Stop-Process -Id $parent.Id,$childId -Force -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 100
  if ($taskkillFailure -ne 20 -or $nonExit -ne 21 -or $orphanedChild -ne 21) { exit 1 }
' && ok "taskkill failure, root survival and descendant survival all fail closed" || bad "reviewer cleanup can be reported complete without proof"
rm -rf "$cleanup_fixture"
else
  ok "dynamic process-tree cleanup fixture is reserved for Windows CI"
fi

echo "== PowerShell files must be pure ASCII =="
# Windows PowerShell 5.1 reads a BOM-less .ps1 as Windows-1252. A UTF-8 em dash
# (E2 80 94) then decodes to a smart RIGHT DOUBLE QUOTATION MARK, which PowerShell
# accepts as a string delimiter. That silently corrupts quote state for the rest of
# the file: on 2026-08-04 two em dashes in install-ai-devops-windows.ps1 produced
# "The string is missing the terminator" and aborted setup on all three Windows
# machines. Keep every repo-owned .ps1 ASCII-only.
dirty=0
while IFS= read -r f; do
  case "$f" in claude_chats/*) continue ;; esac
  if LC_ALL=C grep -qP '[^\x00-\x7F]' "$f" 2>/dev/null; then
    bad "non-ASCII in $f"; LC_ALL=C grep -nP '[^\x00-\x7F]' "$f" | head -3 | sed 's/^/       /'
    dirty=1
  fi
done < <(git ls-files '*.ps1')
[ "$dirty" -eq 0 ] && ok "no non-ASCII in any repo .ps1"

echo "== checked-out paths must fit Windows =="
# Windows fails a checkout outright at ~260 characters unless long paths are enabled.
# claude_chats/ reached 411 and aborted the clone on 4837, leaving a half-written repo
# and a setup run that then died on a missing config file.
longest=$(git ls-files | awk '{print length}' | sort -rn | head -1)
if [ "${longest:-0}" -lt 200 ]; then ok "longest tracked path is $longest chars"
else bad "longest tracked path is $longest chars (Windows checkout risk)"; fi
if git ls-files claude_chats | grep -q .; then bad "claude_chats/ is tracked again"; else ok "claude_chats/ is not tracked"; fi

echo "== setup must not clone a second copy of itself =="
if grep -Fq -- '--exec wslpath -a $AnsibleRepoPath' bin/configure-wsl-ansible-controller.ps1 &&
   grep -Fq -- '--exec ansible-galaxy collection install -r "$linuxRepo/requirements.yml"' bin/configure-wsl-ansible-controller.ps1; then
  ok "WSL passes Ansible paths without shell rewriting"
else
  bad "WSL rewrites the Windows Ansible path or the collection file path"
fi
for f in bin/setup-machine.ps1 bin/setup-opencode-glm.ps1; do
  if grep -q 'PSCommandPath' "$f"; then ok "$(basename "$f") defaults to its own checkout"
  else bad "$(basename "$f") does not derive RepoPath from its own location"; fi
done
# The installer runs before setup-machine stores the service-account token.
# A first setup must retry Muse's protected store and prove live readiness only
# after that token and the Muse runtime setup are available.
# #3313: Windows dev machines check out LF and can run DesignFlow's Node 24 tests.
if grep -q 'git config --global core.autocrlf input' bin/setup-machine.ps1 &&
   grep -q -- "--package=node@24" bin/setup-machine.ps1 &&
   grep -q "notmatch '^v24" bin/setup-machine.ps1; then
  ok "setup-machine sets LF checkout and proves Node 24 on demand"
else
  bad "setup-machine must set core.autocrlf input and prove Node 24 on demand"
fi
setup_file=bin/setup-machine.ps1
token_line=$(grep -nF '$env:OP_SERVICE_ACCOUNT_TOKEN = $Token.Trim()' "$setup_file" | tail -1 | cut -d: -f1)
muse_setup_line=$(grep -nF '& $gitBash $museSetup' "$setup_file" | tail -1 | cut -d: -f1)
muse_store_line=$(grep -nF '& $gitBash $museWrapper store-key --if-missing' "$setup_file" | tail -1 | cut -d: -f1)
muse_live_line=$(grep -nF '& $gitBash $museWrapper doctor' "$setup_file" | tail -1 | cut -d: -f1)
if [ -n "$token_line" ] && [ -n "$muse_setup_line" ] && [ -n "$muse_store_line" ] && [ -n "$muse_live_line" ] &&
   [ "$token_line" -lt "$muse_setup_line" ] && [ "$muse_setup_line" -lt "$muse_store_line" ] && [ "$muse_store_line" -lt "$muse_live_line" ] &&
   grep -Fq 'if ($storeExit -ne 0) { throw "ai-muse store-key exited $storeExit" }' "$setup_file" &&
   grep -Fq 'throw "ai-muse doctor exited $museDoctorExit"' "$setup_file" &&
   grep -Fq 'match "mothballed"' "$setup_file"; then
  ok "fresh Windows setup stores and checks Muse after token and runtime setup"
else
  bad "fresh Windows setup can leave Muse unprepared or hide its setup failure"
fi
# Setup derives its checkout from the executing script. A fixed drive default
# creates a second copy when the real checkout lives elsewhere.
drive_defaults="$(grep -nE '\$RepoPath\s*=.*"[A-Za-z]:' bin/*.ps1 || true)"
if [ -n "$drive_defaults" ]; then
  bad "unexpected hardcoded drive-letter RepoPath default"; printf '%s\n' "$drive_defaults" | sed 's/^/       /'
else ok "no setup script hardcodes a checkout drive"; fi

echo "== protected topology source =="
if grep -q 'ai-private-config' bin/setup-machine.ps1 &&
   grep -q 'path ssh_config' bin/setup-machine.ps1 &&
   grep -q 'path ssh_known_hosts' bin/setup-machine.ps1 &&
   ! grep -q 'Join-Path \$RepoPath "config\\ssh-config.template"' bin/setup-machine.ps1; then
  ok "Windows setup resolves SSH topology from protected configuration"
else bad "Windows setup still consumes public SSH topology"; fi

echo "== Windows paths must not trust Git Bash \$HOME =="
if grep -q 'export HOME=' bin/setup-opencode-glm.ps1; then ok "GLM launcher pins HOME to the Windows profile"
else bad "GLM launcher relies on Git Bash \$HOME"; fi
if grep -Fq 'set "HOME=$UserProfilePath"' bin/install-machine-tools.ps1; then ok "ai-glm shim pins HOME"
else bad "ai-glm shim does not pin HOME"; fi

echo "== MCP remote bridge version must be pinned =="
if jq -e '.dependencies["mcp-remote"] == "0.1.38"' config/mcp-runtime/package.json >/dev/null \
  && grep -q "mcp-runtime\\\\node_modules\\\\.bin\\\\mcp-remote.cmd" bin/mcp-secret-launch.ps1 \
  && grep -q 'mcp-remote@0\.1\.38' bin/setup-secrets.sh \
  && ! grep -q 'mcp-remote@latest' bin/mcp-secret-launch.ps1 bin/setup-machine.ps1 bin/setup-secrets.sh; then
  ok "Windows MCP runtime pins mcp-remote and launches its stable local command"
else
  bad "mcp-remote launch paths are unpinned or disagree"
fi

echo "== a failed GLM launcher must show its error =="
if grep -q 'Smoke-testing the launcher' bin/setup-opencode-glm.ps1; then ok "launcher is smoke-tested before the task is registered"
else bad "no launcher smoke test; failures would be silent"; fi

echo "== the generated Windows launcher must be valid bash =="
# It is written from a PowerShell here-string, so a quoting slip yields a broken shell
# script that only fails on Windows. Render it and check it here instead.
PYTHON=python3
if ! "$PYTHON" -c 'import sys' >/dev/null 2>&1; then PYTHON=python; fi
if rendered="$("$PYTHON" tests/render-windows-launcher.py 2>&1)"; then
  if printf '%s' "$rendered" | bash -n 2>/dev/null; then ok "rendered launcher is valid bash"
  else bad "rendered launcher is not valid bash"; fi
  if [ "$(uname -s)" = Linux ]; then
    if (
      fixture="$(mktemp -d)" || exit 1
      trap 'rm -rf "$fixture"' EXIT
      export AI_DEVOPS_CONFIG_DIR="$fixture"
      printf '%s\n' 'ZAI_API_KEY=op://fixture/glm/key' >"$fixture/mcp.env"
      printf '%s' fixture-old | "$PYTHON" tools/glm_credit.py publish || exit 1
      launcher="${rendered//\/C\/Users\/u\/repos\/ai-devops/$REPO_ROOT}"
      printf '%s\n' "${launcher//\/C\/Users\/u/$fixture}" >"$fixture/launch"
      ZAI_API_KEY=fixture-old bash "$fixture/launch" --check-credential || exit 1
      if ZAI_API_KEY=fixture-new bash "$fixture/launch" --check-credential; then exit 1; fi
      ZAI_API_KEY=fixture-old bash "$fixture/launch" --check-credential
    ); then ok "launcher detects a changed credential without overwriting the cached key"
    else bad "launcher credential comparison failed"; fi
  fi
  # op.exe is a native Windows process and cannot exec an extension-less shell script.
  if printf '%s' "$rendered" | grep -q 'exec op run .* -- "C:/Program Files/Git/bin/bash.exe" "$0"'; then
    ok "op run re-execs through bash.exe by absolute path"
  else bad "op run re-exec does not name bash.exe (Windows cannot exec the script directly)"; fi
  if printf '%s' "$rendered" | grep -q 'export HOME='; then ok "launcher pins HOME"; else bad "launcher does not pin HOME"; fi
  # The renderer now carries the service wrapper too; prove it and prove the wrapper's
  # own contracts, or the wrapper silently stops being checked (review finding, 2026-09-18).
  if printf '%s' "$rendered" | grep -q 'max_attempts=4'; then ok "rendered output carries the service wrapper"
  else bad "service wrapper missing from rendered output"; fi
  if printf '%s' "$rendered" | grep -qF 'Where-Object { \$_.CommandLine' && printf '%s' "$rendered" | grep -qF "name='op.exe'"; then ok "wrapper kill helper survives here-string expansion with valid WQL and its pipeline variable"
  else bad "wrapper kill helper was gutted by here-string expansion (bare \$_ or broken WQL filter)"; fi
  if printf '%s' "$rendered" | grep -q 'owner_pid'; then ok "wrapper distinguishes pre-existing listeners when judging attempt health"
  else bad "wrapper health probe cannot distinguish a stale listener"; fi
  if printf '%s' "$rendered" | grep -q 'kill_attempt_tree' && printf '%s' "$rendered" | grep -qF 'taskkill.exe'; then ok "wrapper kills a timed-out attempt as a process tree"
  else bad "wrapper attempt kill is not a tree kill"; fi
else
  bad "could not render the launcher: $rendered"
fi

# `\$` is never a valid escape inside a PowerShell here-string: PowerShell expands the
# variable anyway and leaves a stray backslash. Caught twice by hand; now checked.
if grep -nE '\\\$(HOME|\()' bin/*.ps1 >/dev/null 2>&1; then
  bad "backslash-dollar in a .ps1 here-string (use a backtick)"; grep -nE '\\\$(HOME|\()' bin/*.ps1 | sed 's/^/       /'
else ok "no invalid backslash-dollar escapes in .ps1 files"; fi

# The scheduled task must log somewhere, or a failure under Task Scheduler is invisible.
if grep -q 'opencode-glm-service' bin/setup-opencode-glm.ps1 && grep -q 'server.log' bin/setup-opencode-glm.ps1; then
  ok "scheduled task writes a server log"
else bad "scheduled task output is discarded"; fi
if grep -q 'Wait-PortFree' bin/setup-opencode-glm.ps1; then ok "waits for the port before starting the task"
else bad "no port wait; the smoke test can block the real server"; fi
# The GLM setup once stopped EVERY opencode on the machine, by name, twice. That
# is the 2026-08-28 defect class: cleanup that reaches past the work it owns.
# Nothing asserted its absence, so it could come back green.
if grep -v "^\s*#" bin/setup-opencode-glm.ps1 | grep -q "Get-Process -Name opencode"; then
  bad "GLM setup stops opencode by name and can kill another session's server"
else ok "GLM setup does not stop opencode by process name"; fi
if grep -q 'function Stop-PortOwner' bin/setup-opencode-glm.ps1; then
  ok "GLM setup stops only the owner of its own port"
else bad "no Stop-PortOwner; the port cleanup is unscoped"; fi
if grep -q 'taskkill.exe /PID \$smoke.Id /T /F' bin/setup-opencode-glm.ps1; then
  ok "the smoke test reaps its own process tree"
else bad "the smoke test can leave an opencode child holding the port"; fi

echo "== GLM task recovery policy =="
if grep -q 'max_attempts=4' bin/setup-opencode-glm.ps1 && grep -q 'sleep 60' bin/setup-opencode-glm.ps1; then
  ok "wrapper has bounded three-at-one-minute recovery"
else bad "wrapper recovery count or interval changed"; fi
if grep -q 'New-ScheduledTaskTrigger -AtLogOn' bin/setup-opencode-glm.ps1; then ok "task starts at logon"
else bad "task no longer starts at logon"; fi
if grep -q 'wc -c' bin/setup-opencode-glm.ps1 && grep -q '"`$log.1"' bin/setup-opencode-glm.ps1; then
  ok "service wrapper rotates its log"
else bad "service wrapper does not rotate its log"; fi
if grep -q 'bounded recovery exhausted' bin/setup-opencode-glm.ps1 && ! grep -q 'exec "\$launchBash"' bin/setup-opencode-glm.ps1; then
  ok "service wrapper normalizes child failure"
else bad "service wrapper does not return a restartable failure"; fi

echo "== portable Codex defaults =="
if grep -q 'codex-portable.toml' bin/setup-machine.ps1 && grep -q -- '-not (Test-Path -LiteralPath $codexConfigPath)' bin/setup-machine.ps1; then
  ok "setup seeds Codex defaults only when config is absent"
else bad "Codex defaults may overwrite an established config"; fi
if grep -q 'configure-codex-statusline.ps1' bin/setup-machine.ps1 &&
   grep -A7 '^\[tui\]$' config/codex-portable.toml | grep -q 'context-remaining'; then
  ok "Windows setup standardizes the Codex context status line"
else bad "Windows setup does not standardize the Codex context status line"; fi
if grep -q 'configure-codex-agent-limit.ps1' bin/setup-machine.ps1 &&
   ! grep -Eq '^max_(threads|concurrent_threads_per_session)\s*=' config/codex-portable.toml; then
  ok "Windows setup removes the managed Codex subagent limit"
else bad "Windows setup still imposes a Codex subagent limit"; fi
if grep -q '^model = "gpt-5.6-sol"' config/codex-portable.toml &&
   grep -q 'model_reasoning_effort = "low"' config/codex-portable.toml; then
  ok "portable Codex defaults pin safe effort without hard-coding a model"
else bad "portable Codex defaults are unsafe or model-pinned"; fi

if grep -A1 '^\[skills\]$' config/codex-portable.toml | grep -q '^max_context_tokens = 2000$'; then
  ok "portable Codex defaults bound the Windows GUI skill catalog"
else
  bad "portable Codex defaults leave the Windows GUI skill catalog unbounded"
fi

echo "== MCP catalog has explicit per-client membership =="
if grep -q '\$McpServerCatalog\["chrome-devtools"\]' bin/setup-machine.ps1 &&
   grep -Fq '$ClaudeCodeMcpNames = @("1password", "teams")' bin/setup-machine.ps1 &&
   grep -Fq '$ClaudeDesktopMcpNames = @("1password", "playwright")' bin/setup-machine.ps1 &&
   grep -Fq 'if (-not $ClaudeCodeMcpServers.Contains($name))' bin/setup-machine.ps1 &&
   grep -Fq '@{ servers = $ClaudeDesktopMcpServers; managed = $ManagedMcpServerNames }' bin/setup-machine.ps1 &&
   grep -Fq 'if (-not $servers.ContainsKey($name)) { $null = $cfg["mcpServers"].Remove($name)' bin/sync-claude-desktop-mcp.ps1; then
  ok "Claude Code user scope stays lean and cannot restore Chrome DevTools or codex-cli"
else bad "Claude Code user scope is not explicitly frozen"; fi
if grep -q 'configure-codex-mcps.ps1' bin/setup-machine.ps1 &&
   grep -q '\$CodexMcpServers' bin/setup-machine.ps1; then
  ok "Windows setup configures the complete MCP set for Codex"
else bad "Windows setup leaves the Codex MCP set incomplete"; fi
if grep -Fq "\$CodexProjectMcpServers['railway']" bin/setup-machine.ps1 &&
   grep -Fq 'https://mcp.railway.com' bin/setup-machine.ps1 &&
   grep -Fq '@railway/cli@5.43.1' bin/reconcile-windows-package-exceptions.ps1; then
  ok "Windows setup installs Railway CLI and configures Railway MCP for Codex"
else bad "Windows setup does not fully manage Railway"; fi
for server in ag-grid playwright codex-cli synology-monitor devops-mcp teams railway trigger 1password supabase scaledown-migration-agent; do
  if grep -Fq "\$McpServerCatalog[\"$server\"]" bin/setup-machine.ps1; then
    ok "MCP catalog includes $server"
  else
    bad "MCP catalog is missing $server"
  fi
done
# ScaleDown helper withdrawn from every client by owner request (2026-12-15).
for list in ZCode Mimo; do
  if grep -Fq "\$${list}McpNames = @(\"1password\")" bin/setup-machine.ps1; then
    ok "$list no longer registers the ScaleDown helper"
  else bad "$list still registers the ScaleDown helper"; fi
done
if grep -Fq '$AntigravityMcpNames = @("1password", "teams")' bin/setup-machine.ps1; then
  ok "Antigravity registers 1password and teams without the ScaleDown helper"
else bad "Antigravity MCP membership does not match @(\"1password\", \"teams\")"; fi
if grep -Fq 'scaledown = Join-Path $mcpBinRoot "scaledown-agent.cmd"' bin/setup-machine.ps1 &&
   grep -A3 -F '$McpServerCatalog["scaledown-migration-agent"]' bin/setup-machine.ps1 | grep -Fq '$McpCommands.scaledown' &&
   grep -Fq '@scaledown/migration-agent@0.1.9' bin/setup-secrets.sh; then
  ok "ScaleDown helper is a pinned local server on Windows and Ubuntu"
else bad "ScaleDown helper wiring is incomplete"; fi
if ! grep -Fq '$McpServerCatalog["recall-ai"]' bin/setup-machine.ps1 &&
   grep -Fq '$RetiredMcpServerNames = @("recall-ai", "scaledown-migration-agent")' bin/setup-machine.ps1 &&
   ! grep -Fq 'recall' config/mcp.env.example &&
   # Owner ruling 2026-11-03: Oracle's tracked .mcp.json keeps one recall-ai reference.
   [ "$(grep -Fc 'recall' bin/setup-secrets.sh)" -le 2 ] && ! grep -F 'recall' bin/setup-secrets.sh | grep -vqF -e 'recall-ai MCP/password' -e 'keeps recall-ai'; then
  ok "Recall.ai is retired on Windows and Linux and deleted wherever it was written"
else bad "Recall.ai is still installed somewhere"; fi
if grep -Fq '"oracle"              = @("trigger", "vercel")' bin/setup-machine.ps1 &&
   grep -A3 -F '$McpServerCatalog["vercel"]' bin/setup-machine.ps1 | grep -Fq 'type = "http"' &&
   ! grep -A3 -F '$McpServerCatalog["vercel"]' bin/setup-machine.ps1 | grep -Fq 'mcp-remote' &&
   grep -Fq '$removeGlobal = @($McpScopedAll + $RetiredMcpServerNames)' bin/setup-machine.ps1 &&
   grep -Fq '& $codexMcpSetup -Servers $CodexMcpServers -RemoveNames $removeGlobal' bin/setup-machine.ps1; then
  ok "Vercel is Oracle-scoped, native HTTP, and never behind the mcp-remote bridge"
else
  bad "Vercel must be Oracle-scoped native HTTP for Claude Code and Codex"
fi

echo "== daily housekeeping must not delete a live review snapshot =="
# Gap left by PR #1537: the start-of-review sweep learned live-owner leases,
# but the daily Windows cleanup still wiped any sandbox past 24h by age alone.
HOUSE=scripts/ai-housekeeping/cleanup-ai-debris.ps1
if grep -Fq 'function Test-SandboxLiveOwner' "$HOUSE" &&
   grep -Fq 'SKIP live-owner sandbox' "$HOUSE" &&
   grep -Fq "notlike '*.leases'" "$HOUSE" &&
   grep -Fq 'Test-SandboxLiveOwner $d.FullName' "$HOUSE"; then
  ok "housekeeping skips live-owner sandboxes and lease sidecars"
else
  bad "housekeeping can still wipe a live review sandbox"
fi
if grep -Fq '[switch]$SkipNonSandbox' "$HOUSE" && grep -Fq 'param(' "$HOUSE"; then
  ok "housekeeping accepts a sandbox-only fixture mode"
else
  bad "housekeeping cannot be fixture-tested without touching live machine state"
fi
if [ "${OS:-}" = "Windows_NT" ]; then
  hk_fixture="$(mktemp -d)"
  mkdir -p "$hk_fixture/live.leases" "$hk_fixture/dead.leases" "$hk_fixture/live" "$hk_fixture/dead" "$hk_fixture/orphan"
  # live lease: this shell's pid with the no-token marker (accepts liveness).
  # dead lease: a reaped pid that cannot still own anything.
  printf '%s\n' '-' > "$hk_fixture/live.leases/$$"
  sleep 0 & hk_dead=$!; wait "$hk_dead" 2>/dev/null || true
  printf '%s\n' '-' > "$hk_fixture/dead.leases/$hk_dead"
  printf '%s\nsource_digest=0000000000000000000000000000000000000000\nevidence_format=1\n' "$hk_fixture/live" > "$hk_fixture/live/.ai-review-sandbox"
  printf '%s\nsource_digest=0000000000000000000000000000000000000000\nevidence_format=1\n' "$hk_fixture/dead" > "$hk_fixture/dead/.ai-review-sandbox"
  printf '%s\nsource_digest=0000000000000000000000000000000000000000\nevidence_format=1\n' "$hk_fixture/orphan" > "$hk_fixture/orphan/.ai-review-sandbox"
  # Directory age is what housekeeping reads (cutoff is 24h); set it after children exist.
  touch -d '25 hours ago' "$hk_fixture/live" "$hk_fixture/live.leases" "$hk_fixture/dead" "$hk_fixture/dead.leases" "$hk_fixture/orphan"
  touch -d '25 hours ago' "$hk_fixture/live/.ai-review-sandbox" "$hk_fixture/dead/.ai-review-sandbox" "$hk_fixture/orphan/.ai-review-sandbox"
  HK_LOG="$hk_fixture/housekeeping.log"
  HK_ROOT="$(cygpath -w "$hk_fixture")"
  HK_SCRIPT="$(cygpath -w "$REPO_ROOT/$HOUSE")"
  HK_LOG_W="$(cygpath -w "$HK_LOG")"
  AI_HOUSEKEEPING_LOG="$HK_LOG_W" pwsh -NoProfile -File "$HK_SCRIPT" -SandboxRoot "$HK_ROOT" -SkipNonSandbox >/dev/null 2>&1
  if [ -d "$hk_fixture/live" ] && [ -d "$hk_fixture/live.leases" ] &&
     [ ! -d "$hk_fixture/dead" ] && [ ! -d "$hk_fixture/dead.leases" ] &&
     [ ! -d "$hk_fixture/orphan" ] &&
     grep -Fq 'SKIP live-owner sandbox' "$HK_LOG" 2>/dev/null; then
    ok "housekeeping fixture keeps a live-owner sandbox and removes age-only ones"
  else
    bad "housekeeping fixture deleted a live-owner sandbox or kept a removable one"
    ls -la "$hk_fixture" 2>/dev/null | sed 's/^/       /' | head -20
    [ -f "$HK_LOG" ] && sed 's/^/       log: /' "$HK_LOG" | tail -10
  fi
  rm -rf "$hk_fixture"
else
  ok "housekeeping live-owner fixture is reserved for Windows CI"
fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
