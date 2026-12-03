#!/usr/bin/env bash
# Offline tests for bin/ai-devops check_antigravity MCP config count/parse warnings.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
ok()   { PASS=$((PASS + 1)); printf 'PASS: %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL: %s\n' "$1" >&2; }
strip_ansi() { sed $'s/\033\\[[0-9;]*m//g'; }

export AI_DEVOPS_LIB_ONLY=1
# shellcheck source=../bin/ai-devops
source "$ROOT/bin/ai-devops"

AGY_HOME="$TMP/agy-home"
mkdir -p "$AGY_HOME/skills/demo"
touch "$AGY_HOME/skills/demo/.ai-devops-managed"
printf '# globals\n' > "$AGY_HOME/AGENTS.md"
printf '{}\n' > "$AGY_HOME/hooks.json"

# 1. Non-zero server count reports OK
printf '{"mcpServers":{"1password":{"command":"cmd"}}}\n' > "$AGY_HOME/mcp_config.json"
out="$(check_antigravity "$AGY_HOME" | strip_ansi)"
if printf '%s' "$out" | grep -q '\[ OK \] Antigravity MCP servers configured: 1'; then
  ok "non-zero MCP server count reports OK"
else
  fail "expected OK for count 1, got: $out"
fi

# 2. Zero servers (empty mcpServers) warns instead of OK
printf '{"mcpServers":{}}\n' > "$AGY_HOME/mcp_config.json"
out="$(check_antigravity "$AGY_HOME" | strip_ansi)"
if printf '%s' "$out" | grep -q '\[WARN\] Antigravity MCP servers configured: 0' && ! printf '%s' "$out" | grep -q '\[ OK \] Antigravity MCP servers configured'; then
  ok "zero MCP servers warns instead of OK"
else
  fail "expected WARN for 0 servers, got: $out"
fi

# 3. Missing mcpServers key warns instead of OK
printf '{}\n' > "$AGY_HOME/mcp_config.json"
out="$(check_antigravity "$AGY_HOME" | strip_ansi)"
if printf '%s' "$out" | grep -q '\[WARN\] Antigravity MCP servers configured: 0'; then
  ok "missing mcpServers key warns instead of OK"
else
  fail "expected WARN for missing mcpServers, got: $out"
fi

# 4. Non-object mcpServers warns instead of OK
printf '{"mcpServers":123}\n' > "$AGY_HOME/mcp_config.json"
out="$(check_antigravity "$AGY_HOME" | strip_ansi)"
if printf '%s' "$out" | grep -q '\[WARN\] Antigravity MCP servers could not be counted'; then
  ok "non-object mcpServers warns instead of OK"
else
  fail "expected WARN for non-object mcpServers, got: $out"
fi

# 5. Missing jq warns instead of OK
NOJQ="$TMP/nojq"
mkdir -p "$NOJQ"
fixture_bash="$(type -P bash)"
for t in find wc tr dirname readlink sed; do
  tp="$(type -P "$t")"
  printf '#!%s\nexec %q "$@"\n' "$fixture_bash" "$tp" > "$NOJQ/$t"
  chmod +x "$NOJQ/$t"
done
printf '{"mcpServers":{"1password":{"command":"cmd"}}}\n' > "$AGY_HOME/mcp_config.json"
out="$(PATH="$NOJQ" AI_DEVOPS_LIB_ONLY=1 "$fixture_bash" -c 'source "$1"; check_antigravity "$2"' _ "$ROOT/bin/ai-devops" "$AGY_HOME" | strip_ansi)"
if printf '%s' "$out" | grep -q '\[WARN\] Antigravity MCP config not inspected (jq unavailable)' && ! printf '%s' "$out" | grep -q '\[ OK \] Antigravity MCP servers configured'; then
  ok "missing jq warns instead of OK"
else
  fail "expected WARN when jq unavailable, got: $out"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
