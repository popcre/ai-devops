#!/usr/bin/env bash
# bin/setup-desktop-apps.sh: Claude Desktop membership, Codex TOML merge, defer while running.
set -u
PY3="$(command -v python3 || command -v python)"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/tests/lib-test-harness.sh"
. "$ROOT/tests/lib-test-timing.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/cfg/state" "$T/Claude" "$T/codex"
export AI_DEVOPS_CONFIG="$T/cfg" CLAUDE_DESKTOP_CONFIG="$T/Claude/claude_desktop_config.json" CODEX_CONFIG="$T/codex/config.toml"
# Model the minimal Linux desktop PATH, but keep the same interpreter and git
# this suite resolved: the Windows lanes run under Git Bash, where /usr/bin
# carries neither python nor git, and the script under test must not see a
# different python than the assertions do.
export PATH="/usr/bin:/bin:$(dirname "$PY3"):$(dirname "$(command -v git)")"

echo '{"preferences":{"keep":true},"mcpServers":{"railway":{"command":"x"},"recall-ai":{"command":"x"},"mine":{"command":"y"}}}' > "$CLAUDE_DESKTOP_CONFIG"
cat > "$CODEX_CONFIG" <<'EOF'
[desktop]
followUpQueueMode = "steer"

[mcp_servers.node_repl]
command = "/usr/lib/chatgpt/node_repl"

[mcp_servers.playwright]
command = "old"

[mcp_servers.playwright.env]
X = "1"

[mcp_servers.playwright.tools.browser_click]
approval_mode = "approve"

[mcp_servers.recall-ai]
command = "old"

[mcp_servers."scaledown-migration-agent"]
command = "old"

[mcp_servers.trigger]
command = "old"
EOF
cat > "$T/cfg/state/mcp-catalog.json" <<'EOF'
{"1password":{"command":"/l/mcp-launch.sh","args":["npx","-y","@u2giants/1password-mcp"]},
 "playwright":{"command":"npx","args":["-y","@playwright/mcp"]},
 "railway":{"command":"npx","args":["-y","mcp-remote","https://mcp.railway.com"]},
 "scaledown-migration-agent":{"command":"retired"},
 "trigger":{"command":"/l/mcp-launch.sh","args":["npx","-y","trigger.dev","mcp"]},
 "codex-cli":{"command":"/usr/bin/codex","args":["mcp-server"],"env":{"MCP_TOOL_TIMEOUT":"1"}}}
EOF

# Match update.sh's flock and directory-lock routes. The detached launch must
# close fd 9 even when the platform uses the directory lock for exclusion.
LOCK="$T/install.lock"
mkdir "$T/fixture-bin"
cat > "$T/fixture-bin/nohup" <<'EOF'
#!/usr/bin/env bash
[[ $# -eq 3 && "$2" == --claude-only && "$3" == --wait-for-desktop-exit ]] || exit 2
if { : >&9; } 2>/dev/null; then
  printf 'installer descriptor inherited\n'
else
  printf 'installer descriptor closed\n'
fi
EOF
chmod +x "$T/fixture-bin/nohup"
(
  exec 9>"$LOCK"
  if command -v flock >/dev/null 2>&1; then
    flock -n 9 || exit 1
  else
    mkdir "$LOCK.d" || exit 1
    trap 'rmdir "$LOCK.d"' EXIT
    if mkdir "$LOCK.d" 2>/dev/null; then exit 1; fi
  fi
  PATH="$T/fixture-bin:$PATH" CLAUDE_DESKTOP_STATE=running "$ROOT/bin/setup-desktop-apps.sh" --claude-only >/dev/null
) || bad "could not launch the desktop waiter under an installer lock"
wait_log="$T/cfg/state/claude-desktop-mcp-sync.log"
poll_until 30 'detached desktop waiter ran' 'test -s "$wait_log"' &&
  grep -qx 'installer descriptor closed' "$wait_log" && ok "desktop waiter closes the installer descriptor" || bad "desktop waiter inherited the installer descriptor or did not launch"
if command -v flock >/dev/null 2>&1; then
  ( exec 8>"$LOCK"; flock -n 8 ) && ok "desktop waiter does not hold the installer lock" || bad "desktop waiter inherited the installer lock (fd 9)"
else
  ( mkdir "$LOCK.d" && rmdir "$LOCK.d" ) && ok "directory installer lock can be reacquired" || bad "directory installer lock was not released"
fi
grep -q '"railway"' "$CLAUDE_DESKTOP_CONFIG" && ok "running Claude Desktop: config untouched" || bad "wrote while Claude Desktop ran"

CLAUDE_DESKTOP_STATE=stopped "$ROOT/bin/setup-desktop-apps.sh" >/dev/null || bad "script failed"
"$PY3" - "$CLAUDE_DESKTOP_CONFIG" <<'PY' && ok "Claude Desktop membership applied, prefs and unmanaged kept" || bad "Claude Desktop config wrong"
import json, sys
c = json.load(open(sys.argv[1]))
assert sorted(c["mcpServers"]) == ["1password", "mine", "playwright"], c["mcpServers"]  # scoped + retired gone
assert c["preferences"] == {"keep": True}
PY
"$PY3" - "$CODEX_CONFIG" <<'PY' && ok "Codex merge: replaced, env dropped, scoped/retired removed, app entries kept" || bad "Codex config wrong"
import tomllib, sys
d = tomllib.load(open(sys.argv[1], "rb"))
m = d["mcp_servers"]
assert d["desktop"]["followUpQueueMode"] == "steer"
assert m["node_repl"]["command"] == "/usr/lib/chatgpt/node_repl"
assert m["playwright"] == {"command": "npx", "args": ["-y", "@playwright/mcp"],
                           "tools": {"browser_click": {"approval_mode": "approve"}}}, m["playwright"]
assert m["codex-cli"]["enabled"] is False and "env" not in m["codex-cli"]
assert set(m) == {"node_repl", "playwright", "1password", "codex-cli"}, set(m)  # scoped + retired gone
PY
before="$(cat "$CODEX_CONFIG")"
"$ROOT/bin/setup-desktop-apps.sh" --codex-only >/dev/null
[ "$before" = "$(cat "$CODEX_CONFIG")" ] && ok "Codex rerun is idempotent" || bad "Codex rerun changed the file"

"$PY3" "$ROOT/bin/mcp_policy.py" policy | "$PY3" -c '
import json, sys
p = json.load(sys.stdin)
assert "recall-ai" in p["retired"] and "recall-ai" not in p["scoped"] + p["desktop"]
assert p["scope"]["oracle"] == ["trigger", "vercel"] and "railway" in p["scope"]["popdam3"]
assert {"ag-grid", "devops-mcp", "synology-monitor"} <= set(p["scoped"])
' && ok "policy parsed from setup-machine.ps1" || bad "policy parse wrong"

clones="$T/clones"; mkdir -p "$clones/theoracle"
git -C "$clones/theoracle" init -q && git -C "$clones/theoracle" remote add origin https://github.com/u2giants/theoracle.git
mv "$clones/theoracle" "$clones/oracle"
# Use native paths for both inputs read by Python. Git Bash does not convert
# paths embedded in JSON, and environment conversion is not always enabled.
clone_roots="$clones"
command -v cygpath >/dev/null 2>&1 && clone_roots="$(cygpath -m "$clones")"
oracle_key="$clone_roots/oracle"
echo '{"mcpServers":{},"projects":{"'"$oracle_key"'":{"mcpServers":{"recall-ai":{"command":"x"},"mine":{"command":"y"}}}}}' > "$T/claude.json"
AI_REPO_CLONE_ROOTS="$clone_roots" "$PY3" "$ROOT/bin/mcp_policy.py" deliver --catalog "$T/cfg/state/mcp-catalog.json" --claude-json "$T/claude.json" >/dev/null
"$PY3" - "$T/claude.json" "$oracle_key" <<'PY' && ok "oracle clone gets trigger; retired pruned; foreign kept" || bad "project delivery wrong"
import json, os, sys, tomllib
# Temp paths on the Windows runners can appear long, short, slashed or
# backslashed depending on who produced them; normalize both sides.
want = os.path.normcase(os.path.normpath(sys.argv[2]))
e = next(v["mcpServers"] for k, v in json.load(open(sys.argv[1]))["projects"].items()
         if os.path.normcase(os.path.normpath(k)) == want)
assert sorted(e) == ["mine", "trigger"], e
t = tomllib.load(open(sys.argv[2] + "/.codex/config.toml", "rb"))
assert list(t["mcp_servers"]) == ["trigger"], t
PY
grep -qx '/.codex/config.toml' "$clones/oracle/.git/info/exclude" && ok "project Codex config is git-excluded" || bad "project Codex config not excluded"

# #2778: a clone is matched by origin identity, not folder name.
mkdir -p "$clones/popdam" && git -C "$clones/popdam" init -q && git -C "$clones/popdam" remote add origin https://github.com/u2giants/popdam3.git
AI_REPO_CLONE_ROOTS="$clone_roots" "$PY3" -c 'import os, sys; sys.path.insert(0, sys.argv[1]); import mcp_policy as m
r = m.clone_roots("popdam3"); assert [os.path.basename(x) for x in r] == ["popdam"], r' "$ROOT/bin" \
  && ok "clone found by origin under a different folder name" || bad "clone not found by origin"

# #2916: nested multi-repo parent (dflow_plm/designflow-frontend) receives all-harness MCP configs
mkdir -p "$clones/dflow_plm/designflow-frontend"
git -C "$clones/dflow_plm/designflow-frontend" init -q
git -C "$clones/dflow_plm/designflow-frontend" remote add origin https://github.com/popcre/designflow-frontend.git
backend="$clones/dflow_plm/designflow-backend"
git init -q "$backend"
git -C "$backend" remote add origin https://github.com/popcre/designflow-backend.git
cat > "$T/cfg/state/mcp-catalog.json" <<'EOF'
{"1password":{"command":"/l/mcp-launch.sh","args":["npx","-y","@u2giants/1password-mcp"]},
 "ag-grid":{"command":"/usr/bin/node","args":["/l/guard.mjs","npx","-y","ag-mcp"]},
 "supabase":{"command":"db"},
 "trigger":{"command":"/l/mcp-launch.sh","args":["npx","-y","trigger.dev","mcp"]}}
EOF
AI_REPO_CLONE_ROOTS="$clone_roots" "$PY3" "$ROOT/bin/mcp_policy.py" deliver --catalog "$T/cfg/state/mcp-catalog.json" --claude-json "$T/claude.json" >/dev/null
"$PY3" - "$clone_roots/dflow_plm" "$clone_roots/dflow_plm/designflow-frontend" <<'PY' && ok "nested dflow_plm parent + child receive Claude, Codex, Antigravity, ZCode, MiMoCode MCPs" || bad "nested multi-harness delivery wrong"
import json, os, sys, tomllib
parent, child = sys.argv[1], sys.argv[2]
assert json.load(open(os.path.join(parent, ".mcp.json")))["mcpServers"]["ag-grid"]["command"] == "/usr/bin/node"
assert not os.path.exists(os.path.join(child, ".mcp.json"))
for d, needs_db in ((parent, True), (child, False)):
    t = tomllib.load(open(os.path.join(d, ".codex", "config.toml"), "rb"))
    assert ("supabase" in t["mcp_servers"]) == needs_db, t
    assert t["mcp_servers"]["ag-grid"]["args"] == ["/l/guard.mjs", "npx", "-y", "ag-mcp"], t
    p = json.load(open(os.path.join(d, ".agents", "plugins", "ai-devops-project-mcp", "plugin.json")))
    m = json.load(open(os.path.join(d, ".agents", "plugins", "ai-devops-project-mcp", "mcp_config.json")))
    assert p["version"] == "1.0.0" and m["mcpServers"]["ag-grid"]["command"] == "/usr/bin/node"
    z = json.load(open(os.path.join(d, ".zcode", "config.json")))
    assert z["mcp"]["servers"]["ag-grid"]["timeoutMs"] == 120000
    mm = json.load(open(os.path.join(d, ".mimocode", "mimocode.json")))
    assert mm["mcp"]["ag-grid"]["type"] == "local" and mm["mcp"]["ag-grid"]["command"] == ["/usr/bin/node", "/l/guard.mjs", "npx", "-y", "ag-mcp"]
PY
# Keep existing access when a tracked project config cannot be managed.
printf '\n[mcp_servers.supabase]\ncommand = "existing"\n' >> "$CODEX_CONFIG"
echo 'hand = 1' > "$backend/.codex/config.toml"
git -C "$backend" add -f .codex/config.toml
AI_REPO_CLONE_ROOTS="$clone_roots" "$ROOT/bin/setup-desktop-apps.sh" --codex-only >/dev/null
grep -qx 'command = "existing"' "$CODEX_CONFIG" && ok "existing global Supabase survives incomplete delivery" || bad "lost Supabase"
printf '[mcp_servers.supabase]\ncommand = "local"\n' >> "$backend/.codex/config.toml"
AI_REPO_CLONE_ROOTS="$clone_roots" "$ROOT/bin/setup-desktop-apps.sh" --codex-only >/dev/null
if grep -q supabase "$CODEX_CONFIG"; then bad "global Supabase left after delivery"; else ok "fully delivered Supabase is scoped"; fi
# #2918: rewriting a parent .mcp.json keeps its other top-level settings
"$PY3" - "$clone_roots/dflow_plm/.mcp.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); d["keepMe"] = {"x": 1}; json.dump(d, open(sys.argv[1], "w"))
PY
AI_REPO_CLONE_ROOTS="$clone_roots" "$PY3" "$ROOT/bin/mcp_policy.py" deliver --catalog "$T/cfg/state/mcp-catalog.json" --claude-json "$T/claude.json" >/dev/null
"$PY3" -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["keepMe"]=={"x":1} and "ag-grid" in d["mcpServers"]' "$clone_roots/dflow_plm/.mcp.json" \
  && ok "parent .mcp.json rewrite keeps other top-level keys" || bad "parent .mcp.json rewrite dropped top-level keys"

rm "$T/cfg/state/mcp-catalog.json"
"$ROOT/bin/setup-desktop-apps.sh" | grep -q "run bin/setup-secrets.sh first" && ok "missing catalog is a no-op" || bad "missing catalog not reported"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
