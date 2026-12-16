# Offline tests for bin/configure-antigravity-mcps.ps1
$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
$Script = Join-Path $RepoRoot "bin\configure-antigravity-mcps.ps1"

$pass = 0
$fail = 0
$tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("test-agy-mcps-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null

function Assert-True([bool]$Cond, [string]$Label) {
  if ($Cond) { $script:pass++; Write-Host "PASS: $Label" }
  else { $script:fail++; Write-Host "FAIL: $Label" -ForegroundColor Red }
}

try {
  $cfgPath = Join-Path $tmpDir "mcp_config.json"

  # 1. Seed initial config with a foreign server
  @{
    mcpServers = @{
      foreign = @{ command = "node"; args = @("foreign.js") }
    }
  } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $cfgPath -Encoding UTF8

  # 2. Add managed 1password + codex-cli (with env) + remote HTTP (url + headers)
  $servers = [ordered]@{
    "1password" = [ordered]@{
      command = "C:\Users\test\.config\ai-devops\mcp-launch.cmd"
      args    = @("1password-mcp.cmd")
    }
    "codex-cli" = [ordered]@{
      command = "node"
      args    = @("guard.mjs", "codex.exe", "mcp-server")
      env     = [ordered]@{ MCP_TOOL_TIMEOUT = "3600000" }
    }
    "teams" = [ordered]@{
      command = "cmd"
      args    = @("/c", "C:\Users\test\.config\ai-devops\mcp-remote-launch.cmd", "https://teams-mcp.designflow.app/mcp", "op://vibe_coding/xjus4hqvbqrrqfrko55r5jjrla/password")
    }
    "remote-demo" = [ordered]@{
      url     = "https://mcp.example.invalid/mcp"
      headers = [ordered]@{ Authorization = "Bearer test" }
    }
  }
  & $Script -Servers $servers -ManagedNames @("1password", "codex-cli", "teams", "remote-demo", "retired") -ConfigPath $cfgPath | Out-Null
  $cfg = Get-Content -LiteralPath $cfgPath -Raw | ConvertFrom-Json
  Assert-True ($null -ne $cfg.mcpServers.foreign) "preserves foreign server"
  Assert-True ($cfg.mcpServers.'1password'.command -eq "C:\Users\test\.config\ai-devops\mcp-launch.cmd") "writes managed 1password command"
  Assert-True ($cfg.mcpServers.'1password'.args[0] -eq "1password-mcp.cmd") "writes managed 1password args"
  Assert-True ($cfg.mcpServers.'codex-cli'.env.MCP_TOOL_TIMEOUT -eq "3600000") "preserves env map on stdio server"
  Assert-True ($cfg.mcpServers.teams.command -eq "cmd" -and $cfg.mcpServers.teams.args[2] -eq "https://teams-mcp.designflow.app/mcp") "writes managed teams remote-launcher entry"
  Assert-True ($cfg.mcpServers.'remote-demo'.url -eq "https://mcp.example.invalid/mcp" -and $cfg.mcpServers.'remote-demo'.headers.Authorization -eq "Bearer test") "writes remote url and headers"

  # 3. Idempotent re-run writes nothing
  $before = (Get-Item -LiteralPath $cfgPath).LastWriteTimeUtc
  Start-Sleep -Milliseconds 50
  & $Script -Servers $servers -ManagedNames @("1password", "codex-cli", "teams", "remote-demo", "retired") -ConfigPath $cfgPath | Out-Null
  $after = (Get-Item -LiteralPath $cfgPath).LastWriteTimeUtc
  Assert-True ($before -eq $after) "idempotent re-run does not rewrite file"

  # 4. Removing a managed server retires it while keeping foreign
  & $Script -Servers ([ordered]@{}) -ManagedNames @("1password", "codex-cli", "teams", "remote-demo") -ConfigPath $cfgPath | Out-Null
  $cfg2 = Get-Content -LiteralPath $cfgPath -Raw | ConvertFrom-Json
  Assert-True ($null -ne $cfg2.mcpServers.foreign) "foreign server survives retirement"
  Assert-True ($null -eq $cfg2.mcpServers.'1password' -and $null -eq $cfg2.mcpServers.'codex-cli' -and $null -eq $cfg2.mcpServers.teams -and $null -eq $cfg2.mcpServers.'remote-demo') "deselected managed servers are removed"

  # 5. Rejects unknown schema keys and non-dictionary env/headers
  $threw = $false
  try {
    & $Script -Servers ([ordered]@{ bad = [ordered]@{ command = "x"; timeoutMs = 1000 } }) -ConfigPath $cfgPath | Out-Null
  } catch {
    $threw = $true
  }
  Assert-True $threw "rejects unknown schema key timeoutMs"

  $threwEnv = $false
  try {
    & $Script -Servers ([ordered]@{ badenv = [ordered]@{ command = "x"; env = "not-a-map" } }) -ConfigPath $cfgPath | Out-Null
  } catch {
    $threwEnv = $true
  }
  Assert-True $threwEnv "rejects non-dictionary env"

  # 6. Verify setup-machine.ps1 parses cleanly and forwards full catalog entries to Antigravity
  $setupPath = Join-Path $RepoRoot "bin\setup-machine.ps1"
  $setupTokens = $null; $setupErrors = $null
  [void][System.Management.Automation.Language.Parser]::ParseFile($setupPath, [ref]$setupTokens, [ref]$setupErrors)
  Assert-True ($setupErrors.Count -eq 0) "setup-machine.ps1 parses cleanly"
  $setupText = Get-Content -LiteralPath $setupPath -Raw
  $agyStageMatch = [regex]::Match($setupText, '(?s)foreach \(\$name in \$AntigravityMcpNames\)(.*?)& \$agyMcpSetup')
  Assert-True ($agyStageMatch.Success -and $agyStageMatch.Groups[1].Value.Contains('$McpServerCatalog[$name].Keys')) "setup-machine.ps1 forwards full catalog entry keys for Antigravity"
  Assert-True ($setupText.Contains('$AntigravityMcpNames = @("1password", "teams")')) "setup-machine.ps1 includes teams in Antigravity global MCP set"

  Write-Host "`nSummary: $pass passed, $fail failed"
  if ($fail -gt 0) { exit 1 }
} finally {
  Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
}
