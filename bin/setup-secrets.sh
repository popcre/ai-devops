#!/usr/bin/env bash
# setup-secrets.sh — wire up automatic, vault-locked secret resolution for
# Claude Code on this Ubuntu machine. Idempotent; safe to re-run.
#
# What it does (nothing here is a secret except the one token you paste once):
#   1. Verifies the `op` (1Password) CLI is installed.
#   2. Stores the vault-locked 1Password SERVICE-ACCOUNT token ONCE, locked
#      down at ~/.config/ai-devops/op-service-account (chmod 600). This token
#      can only ever read the `vibe_coding` vault — nothing else.
#   3. Installs the central reference file  ~/.config/ai-devops/mcp.env  from
#      this repo's config/mcp.env.example (op:// references, never values).
#   4. Installs a managed shell snippet ~/.config/ai-devops/shellrc that:
#        - exports OP_SERVICE_ACCOUNT_TOKEN from the locked-down file, and
#        - resolves all op:// references in one `op run` invocation (never
#          overwriting a value that is already set).
#      and makes ~/.bashrc and ~/.profile source it (one include line). Only
#      interactive shells resolve automatically; noninteractive scripts can
#      explicitly opt in with AI_DEVOPS_RESOLVE_SHELL_SECRETS=1.
#      There is NO `claude` launcher/wrapper: every CLI in the session (claude,
#      supabase, scripts, ...) is authorized by the exported environment, so
#      nothing shadows or re-invokes `claude`. (This header previously described
#      an `op run --env-file ... -- claude` launcher; that was never what the code
#      does, and the stale text caused a real misdiagnosis on 2026-07-16 — the
#      launcher was reasoned about as a rollout risk that does not exist.)
#      Cost to know: one shared refresh runs per interactive shell start, and the
#      resolved secrets live in that shell's environment. Noninteractive Codex
#      launchers must not inherit them into shell snapshots or sandbox argv.
#   5. Installs two MCP launchers (~/.config/ai-devops/mcp-launch.sh and
#      mcp-remote-launch.sh) so each MCP server resolves its own secrets at
#      launch, independent of whether the session sourced .bashrc.
#   6. Writes the user-scope MCP set ($ClaudeCodeMcpNames in
#      bin/setup-machine.ps1, i.e. 1password) into ~/.claude.json, removes
#      every other managed server, and delivers project-scoped servers to their
#      owning repositories. Only our own mcpServers keys are touched; every other
#      key in that file is preserved untouched. It also strips any stale copy
#      of those same keys out of ~/.claude/settings.json (see step 4c).
#   7. Comments out any legacy RAW `export OP_SERVICE_ACCOUNT_TOKEN=ops_...`
#      lines and old per-app op-read blocks left in ~/.bashrc (with a backup),
#      so the only copy of the token on disk is the locked-down file.
#   8. Verifies every reference resolves (prints PASS/FAIL, never a value).
#   9. (step 3b) Restores the 916-alien SSH key and installs the private SSH
#      host aliases via bin/ai-ssh-setup (same as setup-machine.ps1 5b/5c).
#
# Usage:
#   setup-secrets.sh                 # set up / refresh
#   setup-secrets.sh --dry-run       # show what would change, do nothing
#   setup-secrets.sh --no-legacy     # skip the ~/.bashrc legacy cleanup
#   OP_SERVICE_ACCOUNT_TOKEN=ops_... setup-secrets.sh   # non-interactive token
#
# The token can only be scoped to one vault; there is no way for it to read any
# other 1Password vault or login. That is the whole point.

set -uo pipefail

# Resolve symlinks (e.g. /usr/local/bin/setup-secrets.sh) so REPO_ROOT is the
# real checkout. Loop instead of readlink -f for BSD/macOS portability.
_self="${BASH_SOURCE[0]}"
while [ -L "$_self" ]; do
  _dir="$(cd "$(dirname "$_self")" && pwd)"
  _self="$(readlink "$_self")"
  case "$_self" in /*) ;; *) _self="$_dir/$_self" ;; esac
done
REPO_ROOT="$(cd "$(dirname "$_self")/.." && pwd -P)"
# Under `sudo ./update.sh` HOME is /root, which has no saved service-account
# token, so this asked for one again although the invoking user already has it.
# Wire secrets for the invoking user instead (their token, shell and MCP files).
if [ "${AI_SETUP_SECRETS_AS_USER_DONE:-0}" != 1 ] && [ -z "${AI_DEVOPS_CONFIG:-}" ] &&
   [ "$(id -u)" -eq 0 ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
  exec sudo -u "$SUDO_USER" -H --preserve-env=OP_SERVICE_ACCOUNT_TOKEN \
    env AI_SETUP_SECRETS_AS_USER_DONE=1 "$_self" "$@"
fi
unset _self _dir
CFG_DIR="${AI_DEVOPS_CONFIG:-$HOME/.config/ai-devops}"
TOKEN_FILE="$CFG_DIR/op-service-account"
MCP_ENV="$CFG_DIR/mcp.env"
SHELLRC="$CFG_DIR/shellrc"
LAUNCH_SH="$CFG_DIR/mcp-launch.sh"
REMOTE_SH="$CFG_DIR/mcp-remote-launch.sh"
# Session guard: one Node supervisor so every MCP helper dies with its session
# (stdin EOF, parent death, process-group kill). See bin/mcp-session-guard.mjs.
GUARD_SRC="$REPO_ROOT/bin/mcp-session-guard.mjs"
GUARD_JS="$CFG_DIR/mcp-session-guard.mjs"
# Absolute node path so MCP launch does not depend on the client's PATH.
NODE_BIN="$(command -v node || true)"
EXAMPLE="$REPO_ROOT/config/mcp.env.example"
VAULT="vibe_coding"
# Claude Code reads local MCP servers from ~/.claude.json ONLY. An "mcpServers"
# block in ~/.claude/settings.json is silently IGNORED — it parses fine, it shows
# up when you cat the file, and `claude mcp list` never sees a single one of them.
# This script wrote to settings.json until 2026-08-20, which meant every machine
# it "set up" in fact had ZERO MCP servers registered while looking correct on
# disk. Do not point this back at settings.json.
CLAUDE_MCP_CONFIG="${CLAUDE_MCP_CONFIG:-${CLAUDE_SETTINGS:-$HOME/.claude.json}}"
# Stale mcpServers keys from the pre-2026-08-20 layout get removed from here.
CLAUDE_SETTINGS_LEGACY="$HOME/.claude/settings.json"
# The shared project reference is protected topology. An explicit environment
# override remains available for isolated recovery and test environments.
if [ -z "${SUPABASE_PROJECT_REF:-}" ]; then
  "$REPO_ROOT/bin/ai-private-config" sync >/dev/null
  SUPABASE_PROJECT_REF="$("$REPO_ROOT/bin/ai-private-config" value supabase_project_ref)"
fi

DRY_RUN=0
DO_LEGACY=1
for arg in "$@"; do
  case "$arg" in
    --dry-run)   DRY_RUN=1 ;;
    --no-legacy) DO_LEGACY=0 ;;
    -h|--help)   grep '^#' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown flag: $arg" >&2; exit 2 ;;
  esac
done

info() { printf '\033[1m==>\033[0m %s\n' "$1"; }
ok()   { printf '\033[32m  ok\033[0m %s\n' "$1"; }
warn() { printf '\033[33m[WARN]\033[0m %s\n' "$1"; }
run()  { if [ "$DRY_RUN" -eq 1 ]; then echo "[dry-run] $*"; else eval "$*"; fi }

# --------------------------------------------------------------------------
# 1. op CLI present?
# --------------------------------------------------------------------------
info "Checking the 1Password CLI (op)"
if ! command -v op >/dev/null 2>&1; then
  warn "op is not installed."
  if command -v apt-get >/dev/null 2>&1; then
    warn "On managed Ubuntu hosts this is installed by ansible (1password-cli)."
    warn "To install by hand, follow: https://developer.1password.com/docs/cli/get-started/"
  fi
  warn "Install op, then re-run this script."
  exit 1
fi
ok "op $(op --version 2>/dev/null)"

# --------------------------------------------------------------------------
# 2. The one bootstrap secret: the service-account token
# --------------------------------------------------------------------------
info "Service-account token (vault-locked to '$VAULT')"
mkdir -p "$CFG_DIR"; chmod 700 "$CFG_DIR" 2>/dev/null || true

existing_token=""
[ -s "$TOKEN_FILE" ] && existing_token="$(cat "$TOKEN_FILE")"

token="${OP_SERVICE_ACCOUNT_TOKEN:-}"
if [ -n "$existing_token" ] && [ -z "$token" ]; then
  token="$existing_token"
  ok "Reusing token already stored at $TOKEN_FILE"
fi

if [ -z "$token" ]; then
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "[dry-run] would prompt you to paste the service-account token"
  elif [ -t 0 ]; then
    echo "Paste the 1Password service-account token for vault '$VAULT'."
    echo "(It starts with 'ops_'. Input is hidden. You do this once per machine.)"
    printf 'Token: '
    read -rs token; echo
  else
    warn "No token found and not an interactive terminal."
    warn "Re-run interactively, or pass OP_SERVICE_ACCOUNT_TOKEN=ops_... to this script."
    exit 1
  fi
fi

if [ -z "$token" ]; then
  warn "No token provided; aborting."
  exit 1
fi

if [ "$DRY_RUN" -eq 1 ]; then
  echo "[dry-run] would write the token to $TOKEN_FILE (chmod 600)"
else
  umask 077
  printf '%s\n' "$token" > "$TOKEN_FILE"
  chmod 600 "$TOKEN_FILE"
  ok "Token stored at $TOKEN_FILE (chmod 600)"
fi

# Make the token available to op for the verification + resolution below.
export OP_SERVICE_ACCOUNT_TOKEN="$token"

# Sanity: the token must actually be a service account (scoped), not personal.
who="$(op whoami 2>/dev/null | tr -d '\r')"
if printf '%s' "$who" | grep -qi 'SERVICE_ACCOUNT'; then
  ok "Token authenticates as a scoped SERVICE ACCOUNT"
else
  warn "op whoami did not confirm a service account. Check the token."
fi

# --------------------------------------------------------------------------
# 3. Central reference file
# --------------------------------------------------------------------------
info "Central references -> $MCP_ENV"
if [ ! -f "$EXAMPLE" ]; then
  warn "Missing $EXAMPLE; cannot install mcp.env"; exit 1
fi
if [ -f "$MCP_ENV" ] && cmp -s "$EXAMPLE" "$MCP_ENV"; then
  ok "mcp.env already current"
else
  run "cp '$EXAMPLE' '$MCP_ENV'"
  ok "Installed/updated mcp.env from repo (references only, no secrets)"
fi

# --------------------------------------------------------------------------
# 3b. SSH: 916-alien key (-> hetz) and private host aliases (vps, vps2, ...)
# --------------------------------------------------------------------------
# Linux twin of setup-machine.ps1 steps 5b/5c (#978). Not fatal: a machine
# without the private config or 1Password access still gets its secrets wiring.
info "SSH key and host aliases"
if [ "$DRY_RUN" -eq 1 ]; then
  "$REPO_ROOT/bin/ai-ssh-setup" --dry-run || warn "SSH setup incomplete (see above)."
else
  "$REPO_ROOT/bin/ai-ssh-setup" || warn "SSH setup incomplete (see above). Re-run: $REPO_ROOT/bin/ai-ssh-setup"
fi

# --------------------------------------------------------------------------
# 4. Managed shell snippet + include lines
# --------------------------------------------------------------------------
info "Shell snippet -> $SHELLRC"
read -r -d '' SHELLRC_BODY <<EOF
# >>> ai-devops secrets (managed by setup-secrets.sh — do not edit by hand) >>>
# POSIX sh + bash safe. Sourced from ~/.bashrc and ~/.profile.
# Ready-made GitHub post signature (set before the non-interactive return so
# agent shells get it too). Use: \$AI_GH_SIGNATURE
export AI_GH_SIGNATURE="Posted by Claude chat \${CLAUDE_CODE_SESSION_ID:-unknown} on \$(hostname 2>/dev/null || echo unknown)"
# Prefer the resolved form (app display name + short id) when a session id is
# present; see docs/standing-rules-details.md "GitHub signature".
if [ -n "\${MIMO_SESSION_ID:-}\${CLAUDE_CODE_SESSION_ID:-}\${CODEX_THREAD_ID:-}\${ZCODE_SESSION_ID:-}" ] \
   && [ -f "$REPO_ROOT/bin/ai-gh-signature" ]; then
  _ai_py="\$(command -v python3 2>/dev/null || command -v python 2>/dev/null || true)"
  if [ -n "\$_ai_py" ]; then
    _ai_sig="\$( "\$_ai_py" "$REPO_ROOT/bin/ai-gh-signature" 2>/dev/null )" \\
      && [ -n "\$_ai_sig" ] && export AI_GH_SIGNATURE="\$_ai_sig"
  fi
  unset _ai_py _ai_sig
fi
# Login shells used to launch Codex and other unattended tools must not inherit
# every credential. An explicit script may opt in to the old behavior.
case \$- in
  *i*) ;;
  *) [ "\${AI_DEVOPS_RESOLVE_SHELL_SECRETS:-0}" = 1 ] || { return 0 2>/dev/null || exit 0; } ;;
esac
unset AI_DEVOPS_RESOLVE_SHELL_SECRETS
#
# Load the vault-locked 1Password service-account token (vibe_coding vault
# ONLY — it cannot read anything else) and resolve every central reference in
# mcp.env into this shell's environment. This authorizes not just 'claude' but
# every CLI (supabase, scripts, ...) in the session, with no special launcher.
if [ -s "$TOKEN_FILE" ]; then
  export OP_SERVICE_ACCOUNT_TOKEN="\$(cat "$TOKEN_FILE")"
fi

if command -v op >/dev/null 2>&1 && [ -n "\${OP_SERVICE_ACCOUNT_TOKEN:-}" ] && [ -f "$MCP_ENV" ]; then
  _aidev_names="\$(sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)=op:\/\/.*/\1/p' "$MCP_ENV" | tr '\n' ' ')"
  _aidev_exports="\$(op run --no-masking --env-file="$MCP_ENV" -- python3 -c '
import os, shlex, sys
for name in sys.argv[1:]:
    value = os.environ.get(name, "")
    if not value:
        raise SystemExit("empty 1Password value: " + name)
    print("export %s=%s" % (name, shlex.quote(value)))
' \$_aidev_names 2>/dev/null)" && eval "\$_aidev_exports" ||
    echo "ai-devops: one-shot 1Password environment refresh failed" >&2
  unset _aidev_names _aidev_exports
fi
# <<< ai-devops secrets <<<
EOF

if [ "$DRY_RUN" -eq 1 ]; then
  echo "[dry-run] would write managed snippet to $SHELLRC"
else
  printf '%s\n' "$SHELLRC_BODY" > "$SHELLRC"
  ok "Wrote $SHELLRC"
fi

# Ensure ~/.bashrc and ~/.profile source it exactly once.
INCLUDE_LINE="[ -f \"$SHELLRC\" ] && . \"$SHELLRC\"  # ai-devops secrets"
ensure_include() {
  local rc="$1"
  [ -e "$rc" ] || { run "touch '$rc'"; }
  if grep -qF "$SHELLRC" "$rc" 2>/dev/null; then
    ok "$rc already sources the snippet"
  else
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "[dry-run] would append include line to $rc"
    else
      printf '\n%s\n' "$INCLUDE_LINE" >> "$rc"
      ok "Added include line to $rc"
    fi
  fi
}
ensure_include "$HOME/.bashrc"
ensure_include "$HOME/.profile"

# Claude Code shells keep only PATH from the profile, so they never see the
# signature above. Its settings env reaches every new session; BASH_ENV makes
# each noninteractive Claude shell source the snippet (which returns before
# loading any secret unless explicitly opted in).
CLAUDE_SETTINGS="$HOME/.claude/settings.json"
if [ "$DRY_RUN" -eq 1 ]; then
  echo "[dry-run] would register BASH_ENV=$SHELLRC in $CLAUDE_SETTINGS"
elif python3 -c 'import json' >/dev/null 2>&1; then
  CLAUDE_SETTINGS="$CLAUDE_SETTINGS" SHELLRC="$SHELLRC" python3 - <<'PYENV' && ok "Claude Code shells source $SHELLRC" || warn "Could not register BASH_ENV in $CLAUDE_SETTINGS"
import json, os
path, rc = os.environ["CLAUDE_SETTINGS"], os.environ["SHELLRC"]
try:
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
except FileNotFoundError:
    data = {}
env = data.setdefault("env", {})
if env.get("BASH_ENV") not in (None, "", rc):
    raise SystemExit("BASH_ENV already points elsewhere")
if env.get("BASH_ENV") != rc:
    if os.environ.get("BASH_ENV") not in (None, "", rc):
        raise SystemExit("Inherited BASH_ENV already points elsewhere")
    env["BASH_ENV"] = rc
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".ai-devops-tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
    os.replace(tmp, path)
PYENV
fi

# --------------------------------------------------------------------------
# 4b. MCP launchers (mirror of the Windows setup-machine.ps1 launchers)
# --------------------------------------------------------------------------
# The shell snippet above authorizes interactive shells, but Claude Code can be
# started from places that never source .bashrc. These launchers make each MCP
# server resolve its own secrets at launch, so a server never depends on how the
# session happened to start, and no token is written into any config file.
info "MCP launchers -> $LAUNCH_SH, $REMOTE_SH"

if [ "$DRY_RUN" -eq 1 ]; then
  echo "[dry-run] would write $LAUNCH_SH, $REMOTE_SH and copy $GUARD_JS"
else
  [ -f "$GUARD_SRC" ] || { warn "Missing $GUARD_SRC; cannot install the session guard"; exit 1; }
  [ -n "$NODE_BIN" ] || { warn "node is not on PATH; cannot install the session guard"; exit 1; }
  cp "$GUARD_SRC" "$GUARD_JS"
  chmod 755 "$GUARD_JS"
  ok "Installed MCP session guard -> $GUARD_JS"
  cat > "$LAUNCH_SH" <<EOF
#!/usr/bin/env sh
# [ai-devops] managed by setup-secrets.sh — do not edit by hand.
# Resolve secrets while holding the refresh lock, then release it BEFORE the
# long-running MCP server starts. Holding this lock around the server leaves
# every later MCP waiting until Codex times out.
# Do not pass the lock descriptor to op; its children may outlive the read.
if [ -s "$TOKEN_FILE" ]; then
  OP_SERVICE_ACCOUNT_TOKEN="\$(cat "$TOKEN_FILE")"
  export OP_SERVICE_ACCOUNT_TOKEN
fi
if [ -n "\${SUPABASE_ACCESS_TOKEN:-}" ] && [ -n "\${TRIGGER_ACCESS_TOKEN:-}" ]; then
  exec "$NODE_BIN" "$GUARD_JS" "\$@"
fi
# Serialize one op command under the refresh lock. A failure while the lock
# is provably free is op's own error: no sweep, no retry. A failure while
# another process still holds the lock is a stuck holder: ai-lock-doctor
# clears this toolkit's own holders once, then one retry (#1002); a foreign
# holder is never touched and the failure stands.
_aidev_flock() {
  # Windows Git Bash ships no flock: serialize with an atomic mkdir lock
  # instead (same 90 s wait, rc 87 on contention, released after the command).
  if ! command -v flock >/dev/null 2>&1; then
    _aidev_lk="$CFG_DIR/op-refresh.lock.d"; _aidev_i=0
    until mkdir "\$_aidev_lk" 2>/dev/null; do
      _aidev_i=\$((_aidev_i + 1)); [ "\$_aidev_i" -le 90 ] || return 87; sleep 1
    done
    "\$@"; _aidev_rc=\$?; rmdir "\$_aidev_lk" 2>/dev/null; return "\$_aidev_rc"
  fi
  # Exit 87 means the wait timed out on contention; any other failure is the
  # op command's own error: no sweep, no retry. On real contention
  # ai-lock-doctor clears this toolkit's own holders once, then one retry
  # (#1002); a foreign holder is never touched and the failure stands.
  flock --close -E 87 -w 90 "$CFG_DIR/op-refresh.lock" "\$@" && return 0
  _aidev_rc=\$?
  [ "\$_aidev_rc" -eq 87 ] || return "\$_aidev_rc"
  command -v ai-lock-doctor >/dev/null 2>&1 && ai-lock-doctor --recover --older-than 90 "$CFG_DIR/op-refresh.lock"
  flock --close -w 90 "$CFG_DIR/op-refresh.lock" "\$@"
}
_aidev_resolve() {
  _aidev_flock op run --no-masking --env-file="\$1" -- python3 -c '
import os, shlex, sys
for name in sys.argv[1:]:
    value = os.environ.get(name, "")
    if not value:
        raise SystemExit("empty 1Password value: " + name)
    print("export %s=%s" % (name, shlex.quote(value)))
' \$2 2>/dev/null
}
_aidev_names="\$(sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)=op:\/\/.*/\1/p' "$MCP_ENV" | tr '\n' ' ')"
if ! _aidev_exports="\$(_aidev_resolve "$MCP_ENV" "\$_aidev_names")"; then
  # One bad reference (a rotated or renamed item) must not take down every
  # MCP. Drop each reference 1Password cannot resolve, name it on stderr, and
  # start with the rest. Only an all-references failure stops the launch.
  _aidev_tmp="\$(mktemp)" && chmod 600 "\$_aidev_tmp" || exit 1
  _aidev_names=""
  while IFS= read -r _aidev_line || [ -n "\$_aidev_line" ]; do
    case "\$_aidev_line" in
      [A-Za-z_]*=op://*)
        _aidev_name="\${_aidev_line%%=*}"
        if _aidev_flock op read --no-newline "\${_aidev_line#*=}" 2>/dev/null | grep -q .; then
          printf '%s\n' "\$_aidev_line" >> "\$_aidev_tmp"
          _aidev_names="\$_aidev_names \$_aidev_name"
        else
          echo "ai-devops: skipping \$_aidev_name: 1Password cannot resolve its reference" >&2
        fi ;;
      *) printf '%s\n' "\$_aidev_line" >> "\$_aidev_tmp" ;;
    esac
  done < "$MCP_ENV"
  _aidev_rc=1
  [ -n "\$_aidev_names" ] && _aidev_exports="\$(_aidev_resolve "\$_aidev_tmp" "\$_aidev_names")" && _aidev_rc=0
  rm -f "\$_aidev_tmp"
  [ "\$_aidev_rc" -eq 0 ] || {
    echo "ai-devops: serialized MCP secret refresh failed" >&2
    exit 1
  }
fi
eval "\$_aidev_exports"
unset _aidev_names _aidev_exports _aidev_tmp _aidev_line _aidev_name _aidev_rc
# Start the server under the session guard, never bare: npm/npx does not
# forward stdin EOF, so a client death (or OOM kill) left helpers orphaned.
exec "$NODE_BIN" "$GUARD_JS" "\$@"
EOF
  chmod 755 "$LAUNCH_SH"
  ok "Wrote $LAUNCH_SH"

  cat > "$REMOTE_SH" <<EOF
#!/usr/bin/env sh
# [ai-devops] managed by setup-secrets.sh — do not edit by hand.
# \$1 = server URL, \$2 = op:// ref to the bearer token, \$3+ = extra mcp-remote flags.
# Pinned mcp-remote expands header placeholders from its environment. Keep the
# bearer value out of argv while retaining the same authenticated request.
# Keep the refresh lock through op's exit, not through its children.
if [ -s "$TOKEN_FILE" ]; then
  OP_SERVICE_ACCOUNT_TOKEN="\$(cat "$TOKEN_FILE")"
  export OP_SERVICE_ACCOUNT_TOKEN
fi
URL="\$1"; REF="\$2"; shift 2
# Serialize the fallback op read like the MCP launcher: a failure while the
# lock is provably free is op's own error (no sweep, no retry); a still-held
# lock gets one doctor pass and one retry (#1002), never holding the lock
# around mcp-remote.
_aidev_flock() {
  # Windows Git Bash ships no flock: serialize with an atomic mkdir lock
  # instead (same 90 s wait, rc 87 on contention, released after the command).
  if ! command -v flock >/dev/null 2>&1; then
    _aidev_lk="$CFG_DIR/op-refresh.lock.d"; _aidev_i=0
    until mkdir "\$_aidev_lk" 2>/dev/null; do
      _aidev_i=\$((_aidev_i + 1)); [ "\$_aidev_i" -le 90 ] || return 87; sleep 1
    done
    "\$@"; _aidev_rc=\$?; rmdir "\$_aidev_lk" 2>/dev/null; return "\$_aidev_rc"
  fi
  # Exit 87 means the wait timed out on contention; any other failure is the
  # op command's own error: no sweep, no retry. On real contention
  # ai-lock-doctor clears this toolkit's own holders once, then one retry
  # (#1002); a foreign holder is never touched and the failure stands.
  flock --close -E 87 -w 90 "$CFG_DIR/op-refresh.lock" "\$@" && return 0
  _aidev_rc=\$?
  [ "\$_aidev_rc" -eq 87 ] || return "\$_aidev_rc"
  command -v ai-lock-doctor >/dev/null 2>&1 && ai-lock-doctor --recover --older-than 90 "$CFG_DIR/op-refresh.lock"
  flock --close -w 90 "$CFG_DIR/op-refresh.lock" "\$@"
}
case "\$REF" in
  op://vibe_coding/f335s4oy3m6n74jmwj74hunrtu/devops_token|op://vibe_coding/f335s4oy3m6n74jmwj74hunrtu/nas_token|op://vibe_coding/xjus4hqvbqrrqfrko55r5jjrla/password) ;;
  # Oracle's tracked .mcp.json keeps recall-ai (owner ruling 2026-11-03).
  "op://vibe_coding/recall-ai MCP/password") ;;
  *) echo "ai-devops: unmanaged remote MCP reference — not starting \$URL" >&2; exit 1 ;;
esac
# Resolve at launch even if the parent process still carries an older token.
TOK="\$(_aidev_flock op read "\$REF")" || {
  echo "ai-devops: serialized remote token refresh FAILED for \$REF — not starting \$URL" >&2
  exit 1
}
[ -n "\$TOK" ] || {
  echo "ai-devops: \$REF resolved EMPTY — not starting \$URL" >&2
  exit 1
}
MCP_REMOTE_AUTH_HEADER="Bearer \$TOK"
export MCP_REMOTE_AUTH_HEADER
unset TOK DEVOPS_MCP_TOKEN NAS_MCP_TOKEN TEAMS_MCP_TOKEN OP_SERVICE_ACCOUNT_TOKEN
exec "$NODE_BIN" "$GUARD_JS" npx -y mcp-remote@0.1.38 "\$URL" --header 'Authorization:\${MCP_REMOTE_AUTH_HEADER}' "\$@"
EOF
  chmod 755 "$REMOTE_SH"
  ok "Wrote $REMOTE_SH"
  # Shared project .mcp.json files launch through `cmd /c ...mcp-launch.cmd`;
  # Give Linux a bare `cmd` for those launchers (#2324). WSL's cmd.exe
  # alone does not satisfy a lookup for the executable named cmd.
  CMD_SHIM="$HOME/.local/bin/cmd"
  shim_marker='# [ai-devops] Linux stand-in for `cmd`, installed as ~/.local/bin/cmd by'
  if [ -L "$CMD_SHIM" ] || { [ -e "$CMD_SHIM" ] && ! { [ -f "$CMD_SHIM" ] && grep -Fxq "$shim_marker" "$CMD_SHIM"; }; }; then
    warn "Leaving existing $CMD_SHIM untouched"
  elif [ -f "$CMD_SHIM" ] || ! command -v cmd >/dev/null 2>&1; then
    if mkdir -p "$HOME/.local/bin" && install -m 755 "$REPO_ROOT/bin/cmd-compat" "$CMD_SHIM"; then
      ok "Installed cmd compatibility shim -> $CMD_SHIM"
    else
      warn "Could not install cmd compatibility shim -> $CMD_SHIM"
    fi
  fi
fi

# --------------------------------------------------------------------------
# 4c. The MCP server set for Claude Code (same set as Windows)
# --------------------------------------------------------------------------
# Ubuntu previously wired NO servers at all: this script only handled secrets and
# left server definitions to each app's own .mcp.json, so a machine ended up with
# whatever happened to be there (hetz: 'github' for root, 'codex-cli' for ai) and
# nothing else. This installs the same set bin/setup-machine.ps1 installs on
# Windows, so every machine and both surfaces agree.
#
# Only the mcpServers keys we define are touched. Every other key in the file
# and any server we do not define are preserved exactly as found.
info "MCP servers -> $CLAUDE_MCP_CONFIG"
# The canonical server NAMES are defined once, inside the python block below.
# Step 4d needs them to strip the stale copy out of settings.json, so that block
# writes them here rather than the list being retyped (and drifting) in bash.
OWNED_NAMES=""
OWNED_FILE="$(mktemp)"
trap 'rm -f "$OWNED_FILE"' EXIT
CODEX_BIN="$(command -v codex 2>/dev/null || true)"
[ -n "$CODEX_BIN" ] || warn "codex not found on PATH — codex-cli MCP will be skipped."

# Probe that python3 actually RUNS, not merely that something named python3 is on
# PATH: a stub/shim (e.g. Windows' Store alias) satisfies `command -v` and then
# fails on use. Presence != capability.
if ! python3 -c 'import json' >/dev/null 2>&1; then
  warn "python3 present but not usable — cannot safely edit $CLAUDE_MCP_CONFIG; skipped."
  warn "  No MCP servers were wired. Install a working python3 and re-run."
elif [ "$DRY_RUN" -eq 1 ]; then
  echo "[dry-run] would merge the MCP server set into $CLAUDE_MCP_CONFIG"
else
  mkdir -p "$(dirname "$CLAUDE_MCP_CONFIG")"
  [ -f "$CLAUDE_MCP_CONFIG" ] && cp "$CLAUDE_MCP_CONFIG" "$CLAUDE_MCP_CONFIG.aidevops.bak"
  AI_DEVOPS_OWNED_OUT="$OWNED_FILE" AI_DEVOPS_CATALOG_OUT="$CFG_DIR/state/mcp-catalog.json" AI_DEVOPS_BIN="$REPO_ROOT/bin" python3 - "$CLAUDE_MCP_CONFIG" "$LAUNCH_SH" "$REMOTE_SH" "$SUPABASE_PROJECT_REF" "$CODEX_BIN" "$NODE_BIN" <<'PY'
import json, os, sys

path, launch, remote, supa_ref, codex, node_bin = sys.argv[1:7]
# Session guard installed beside the launchers (see the bash section above).
guard_js = os.path.join(os.path.dirname(launch), "mcp-session-guard.mjs")

cfg = {}
if os.path.exists(path):
    try:
        with open(path) as fh:
            cfg = json.load(fh)
    except Exception as exc:
        # Never silently rebuild a config we failed to read — that would delete
        # the user's permissions/hooks. Fail loudly and change nothing.
        sys.stderr.write("ai-devops: %s is not valid JSON (%s).\n" % (path, exc))
        sys.stderr.write("ai-devops: refusing to overwrite it. Fix or move it, then re-run.\n")
        sys.exit(1)

servers = {
    # stdio + secrets: launched under `op run`, which injects the mcp.env refs.
    # --read-only is mandatory: all shared-DB schema work goes through the
    # popcre/shared-db repo (branch + PR), never through this MCP.
    "supabase": {"command": launch, "args": [
        "npx", "-y", "@supabase/mcp-server-supabase@0.11.0",
        "--read-only", "--project-ref", supa_ref]},
    "trigger": {"command": launch, "args": [
        "npx", "-y", "trigger.dev@4.4.6", "mcp"]},
    "1password": {"command": launch, "args": [
        "npx", "-y", "@u2giants/1password-mcp"]},

    # remote/HTTP: the launcher resolves the bearer token from 1Password in
    # memory, so only the URL + op:// reference appear here.
    "devops-mcp": {"command": remote, "args": [
        "https://mcp.designflow.app/mcp",
        "op://vibe_coding/f335s4oy3m6n74jmwj74hunrtu/devops_token"]},
    "synology-monitor": {"command": remote, "args": [
        "https://nas-mcp.designflow.app/mcp",
        "op://vibe_coding/f335s4oy3m6n74jmwj74hunrtu/nas_token"]},
    "teams": {"command": remote, "args": [
        "https://teams-mcp.designflow.app/mcp",
        "op://vibe_coding/xjus4hqvbqrrqfrko55r5jjrla/password"]},

    # no secret at all. railway authenticates via mcp-remote's browser OAuth
    # flow, so it must NOT go through the remote launcher (that would force a
    # header). vercel is NOT global: it is Oracle-only (setup-machine.ps1
    # $McpProjectScope) and native HTTP, never behind mcp-remote; see below.
    # Every server still runs under the session guard so helpers cannot outlive
    # the client (same contract as mcp-launch.sh). Absolute node path — do not
    # depend on the MCP client's PATH.
    "playwright": {"command": node_bin, "args": [guard_js, "npx", "-y", "@playwright/mcp@0.0.79"]},
    "ag-grid":    {"command": node_bin, "args": [guard_js, "npx", "-y", "ag-mcp"]},
    "railway":    {"command": node_bin, "args": [guard_js, "npx", "-y", "mcp-remote@0.1.38",
                                              "https://mcp.railway.com"]},
    # ScaleDown migration helper (#2791): no secret and no network call; it
    # answers the slm-agent-evaluate skill and only writes scaledown-report.md.
    # Pinned to the same version as config/mcp-runtime/package.json (Windows).
    "scaledown-migration-agent": {"command": node_bin, "args": [
        guard_js, "npx", "-y", "@scaledown/migration-agent@0.1.9"]},
}

# Headless machines (hetz): mcp-remote's OAuth callback is http://localhost:<port>,
# which a browser on another computer can never reach, and Railway refuses
# non-https non-localhost redirect URIs. When the Railway CLI is installed AND
# signed in (`railway login --browserless` works headless), use the MCP server
# bundled in the CLI (`railway mcp`, stdio, reuses the CLI login). Otherwise keep
# the hosted OAuth server, which works where a local browser exists.
def _railway_cli_ready():
    import shutil
    exe = shutil.which("railway") or os.path.normpath(os.path.expanduser("~/.npm-global/bin/railway"))
    if not (os.path.isfile(exe) and os.access(exe, os.X_OK)):
        return None
    try:
        with open(os.path.expanduser("~/.railway/config.json")) as fh:
            user = json.load(fh).get("user")
    except Exception:
        return None
    if not isinstance(user, dict):
        return None
    return exe if (user.get("refreshToken") or user.get("token") or user.get("accessToken")) else None

_railway_exe = _railway_cli_ready()
if _railway_exe:
    servers["railway"] = {"command": node_bin, "args": [guard_js, _railway_exe, "mcp"]}

# codex-cli: Codex carries its own `codex login` session, so no launcher and no
# token. Absolute path, not "codex", so it cannot resolve to a different binary.
if codex:
    servers["codex-cli"] = {
        "command": node_bin,
        "args": [guard_js, codex, "mcp-server"],
        "env": {"MCP_TOOL_TIMEOUT": "3600000"},
    }

# bin/setup-desktop-apps.sh reads this catalog, so the desktop apps get the same
# pinned definitions without a second copy of the pins.
catalog = os.environ.get("AI_DEVOPS_CATALOG_OUT")
if catalog:
    os.makedirs(os.path.dirname(catalog), exist_ok=True)
    with open(catalog + ".tmp", "w") as fh:
        json.dump(servers, fh, indent=2)
        fh.write("\n")
    os.replace(catalog + ".tmp", catalog)

# Membership lives in bin/setup-machine.ps1: single-project servers are never
# global (delivered per repository by mcp_policy.py deliver) and retired ones
# are deleted.
sys.path.insert(0, os.environ["AI_DEVOPS_BIN"])
import mcp_policy
pol = mcp_policy.policy()
drop = set(pol["scoped"]) | set(pol["retired"]) | {"vercel"}
# Select the available Claude Code user-scope servers from the shared MCP policy.
glob_servers = {n: servers[n] for n in pol["code"] if n in servers and n not in drop}
cfg.setdefault("mcpServers", {}).update(glob_servers)
for n in (set(servers) | drop) - set(glob_servers):
    cfg["mcpServers"].pop(n, None)
with open(path, "w") as fh:
    json.dump(cfg, fh, indent=2)
    fh.write("\n")
with open(os.environ["AI_DEVOPS_OWNED_OUT"], "w") as fh:
    fh.write(",".join(sorted(set(servers) | drop)))
print("  ok wired: " + ", ".join(glob_servers))
PY
  rc=$?
  if [ "$rc" -eq 0 ]; then
    OWNED_NAMES="$(cat "$OWNED_FILE" 2>/dev/null || true)"
    ok "Merged the MCP server set into $CLAUDE_MCP_CONFIG"
    [ -f "$CLAUDE_MCP_CONFIG.aidevops.bak" ] && ok "Backup: $CLAUDE_MCP_CONFIG.aidevops.bak"
  else
    warn "Did NOT wire MCP servers (see the error above). Nothing was changed."
  fi
  info "Project-scoped MCP servers (owning repositories only)"
  python3 "$REPO_ROOT/bin/mcp_policy.py" deliver --catalog "$CFG_DIR/state/mcp-catalog.json" \
    --claude-json "$CLAUDE_MCP_CONFIG" || warn "Project-scoped MCP delivery failed; see above."
fi

# --------------------------------------------------------------------------
# 4d. Remove the stale mcpServers block from ~/.claude/settings.json
# --------------------------------------------------------------------------
# Before 2026-08-20 this script (and bin/setup-machine.ps1) wrote the server set
# into settings.json, where Claude Code never reads it. Leaving that copy behind
# is worse than useless: it is the exact thing that made "my MCP servers keep
# disappearing" impossible to diagnose — the servers were plainly there in a file
# that was plainly being ignored. Delete ONLY the keys we own; anything else in
# settings.json (permissions, hooks, theme, plugins, foreign servers) is kept.
if [ "$DRY_RUN" -eq 1 ]; then
  echo "[dry-run] would strip stale mcpServers keys from $CLAUDE_SETTINGS_LEGACY"
elif [ "$CLAUDE_MCP_CONFIG" = "$CLAUDE_SETTINGS_LEGACY" ]; then
  :   # explicitly overridden to the legacy path; do not fight the operator
elif [ -z "$OWNED_NAMES" ]; then
  warn "server set was not wired above — skipping the settings.json cleanup"
elif [ ! -f "$CLAUDE_SETTINGS_LEGACY" ]; then
  ok "no settings.json — no stale MCP block to remove"
elif ! python3 -c 'import json' >/dev/null 2>&1; then
  warn "python3 unusable — cannot clean $CLAUDE_SETTINGS_LEGACY"
else
  CLAUDE_SETTINGS_LEGACY="$CLAUDE_SETTINGS_LEGACY" AI_DEVOPS_OWNED="$OWNED_NAMES" python3 - <<'PY2'
import json, os, shutil, sys

path = os.environ["CLAUDE_SETTINGS_LEGACY"]
owned = set(filter(None, os.environ["AI_DEVOPS_OWNED"].split(",")))
try:
    with open(path) as fh:
        cfg = json.load(fh)
except Exception as exc:                      # noqa: BLE001 - report, never clobber
    print(f"  [WARN] could not parse {path} ({exc}); left untouched")
    sys.exit(0)

block = cfg.get("mcpServers")
if not isinstance(block, dict):
    print("  ok no stale mcpServers block in settings.json")
    sys.exit(0)

removed = [n for n in list(block) if n in owned]
if not removed:
    print("  ok settings.json holds no ai-devops MCP servers")
    sys.exit(0)

shutil.copy2(path, path + ".aidevops.mcpclean.bak")
for n in removed:
    del block[n]
if not block:
    cfg.pop("mcpServers", None)               # don't leave an empty block
with open(path, "w") as fh:
    json.dump(cfg, fh, indent=2)
    fh.write("\n")
print("  ok removed from settings.json (ignored there): " + ", ".join(sorted(removed)))
print(f"  ok backup: {path}.aidevops.mcpclean.bak")
PY2
fi

# --------------------------------------------------------------------------
# 5. Legacy cleanup: neutralize raw tokens / old per-app blocks in ~/.bashrc
# --------------------------------------------------------------------------
if [ "$DO_LEGACY" -eq 1 ]; then
  info "Legacy cleanup in ~/.bashrc (raw tokens / old op-read blocks)"
  BRC="$HOME/.bashrc"
  if [ -f "$BRC" ] && grep -qE '^[[:space:]]*export OP_SERVICE_ACCOUNT_TOKEN=ops_|POPDAM MCP token injection' "$BRC"; then
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "[dry-run] would back up ~/.bashrc and comment out legacy raw-token / op-read lines"
    else
      cp "$BRC" "$BRC.aidevops.bak.$(date +%Y%m%d-%H%M%S)"
      # Neutralize old lines by replacing them with `true` (a valid no-op), NOT a
      # bare comment: these lines can live INSIDE `if ... then ... fi` blocks, and
      # a then-block left with only comments is a shell syntax error. `true` keeps
      # every block valid while disabling the old behavior.
      #
      # Raw service-account token exports — removed entirely (never echo the value).
      sed -i -E "s|^([[:space:]]*)export OP_SERVICE_ACCOUNT_TOKEN=ops_.*\$|\1true  # [ai-devops] raw service-account token removed; now in $TOKEN_FILE|" "$BRC"
      # Old per-app op-read exports for the MCP tokens — now resolved via mcp.env.
      sed -i -E 's|^([[:space:]]*)export (SUPABASE_ACCESS_TOKEN\|DEVOPS_MCP_TOKEN\|NAS_MCP_TOKEN)="\$\(op read .*$|\1true  # [ai-devops] \2 now resolved from mcp.env|' "$BRC"
      ok "Backed up ~/.bashrc and neutralized legacy raw-token / op-read lines"
      warn "Old .bashrc kept as $BRC.aidevops.bak.* — delete once you've confirmed things work."
    fi
  else
    ok "No legacy raw tokens / op-read blocks found"
  fi
else
  info "Skipping legacy cleanup (--no-legacy)"
fi

# --------------------------------------------------------------------------
# 6. Verify every reference resolves (PASS/FAIL only, never a value)
# --------------------------------------------------------------------------
info "Token-free check: raw OP token inside ~/.claude/settings.json"
# The stated goal is that the ONLY copy of the service-account token on disk is the
# locked-down file ($TOKEN_FILE, chmod 600). Claude Code's settings.json can also
# carry it under "env", and step 5 above only cleaned ~/.bashrc — so a raw token was
# surviving there unnoticed (found on hetz 2026-07-16).
#
# Why it matters even though settings.json is chmod 600 like the token file: a
# config file is FAR more likely to be dumped, pasted into a chat, copied, or backed
# up than a dotfile named op-service-account. That is not hypothetical — an AI
# session leaked this exact token into its own transcript on 2026-07-16 by printing
# settings.json.
#
# Safe to remove because interactive shells load the service-account token
# from the protected file. Noninteractive callers use the managed MCP launchers
# or explicitly opt in when sourcing shellrc; they never rely on ambient secrets.
CC_SETTINGS_TOKEN="$HOME/.claude/settings.json"
if [ ! -f "$CC_SETTINGS_TOKEN" ]; then
  ok "no settings.json yet — nothing to clean"
elif ! python3 -c 'import json' >/dev/null 2>&1; then
  warn "python3 unusable — cannot check $CC_SETTINGS_TOKEN for a raw token"
else
  CC_SETTINGS_TOKEN="$CC_SETTINGS_TOKEN" python3 - <<'PY'
import json, os, shutil, sys
path = os.environ["CC_SETTINGS_TOKEN"]
try:
    with open(path) as fh:
        cfg = json.load(fh)
except Exception as exc:                      # noqa: BLE001 - report, never clobber
    print(f"  [WARN] could not parse {path} ({exc}); left untouched")
    sys.exit(0)
env = cfg.get("env")
if not isinstance(env, dict) or "OP_SERVICE_ACCOUNT_TOKEN" not in env:
    print("  ok no raw OP_SERVICE_ACCOUNT_TOKEN in settings.json")
    sys.exit(0)
shutil.copy2(path, path + ".aidevops.tokenclean.bak")
del env["OP_SERVICE_ACCOUNT_TOKEN"]
if not env:
    cfg.pop("env", None)                      # don't leave an empty env block
with open(path, "w") as fh:
    json.dump(cfg, fh, indent=2)
    fh.write("\n")
print("  ok removed raw OP_SERVICE_ACCOUNT_TOKEN from settings.json")
print(f"  ok backup: {path}.aidevops.tokenclean.bak  (DELETE IT — it still holds the token)")
PY
fi

# NOTE: codex-cli used to be wired by its own separate step here. It is now part of
# the one server set in step 4c, so this step was removed: two steps writing the
# same key to the same file is exactly the drift this script is fixing. The old one
# also hard-coded ~/.claude/settings.json and so ignored $CLAUDE_MCP_CONFIG.

echo
info "Verifying references resolve from 1Password (no values printed)"
if [ "$DRY_RUN" -eq 1 ]; then
  echo "[dry-run] would verify each op:// reference resolves"
  info "Dry run complete — nothing was changed."
  exit 0
fi
fail=0
while IFS= read -r line; do
  case "$line" in
    ''|\#*) continue ;;
  esac
  ref="${line#*=}"
  case "$ref" in
    op://*) ;;
    *) continue ;;
  esac
  name="${line%%=*}"
  # Reject an EMPTY resolved value, not just a nonzero exit. `op read` of a blank
  # 1Password field returns "" with exit 0 (a silent empty) — that is exactly what
  # sent the GLM launcher into an unbounded re-exec loop. Treat empty as FAIL so
  # a mis-pointed reference is caught here, at setup, not at runtime.
  val="$(op read "$ref" 2>/dev/null)"
  if [ -n "$val" ]; then
    ok "PASS  $name"
  else
    warn "FAIL  $name  ($ref)  — resolved EMPTY or unreadable"
    fail=1
  fi
done < "$MCP_ENV"

echo
if [ "$fail" -eq 0 ]; then
  if [ -x "$REPO_ROOT/bin/ai-glm" ] && "$REPO_ROOT/bin/ai-glm" server status >/dev/null 2>&1; then
    info "Verifying GLM end-to-end through the shared second-opinion path"
    if "$REPO_ROOT/bin/ai-glm" doctor --live >/dev/null; then
      ok "GLM-5.3 verified end-to-end through the pinned OpenCode and Z.ai"
    else
      warn "GLM capability check failed. Run: ai-glm doctor --live"
      exit 1
    fi
  else
    warn "Claude Code is missing; GLM agent cannot be capability-tested yet."
  fi
  info "Secrets wiring complete. Open a new terminal (or: source ~/.bashrc),"
  info "then run 'claude' in any app folder — placeholders fill automatically."
else
  warn "One or more references failed to resolve. Check the item ids in $MCP_ENV."
  exit 1
fi
