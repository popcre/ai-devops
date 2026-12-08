#!/usr/bin/env bash
# bin/cmd-compat routes shared `cmd /c ...` MCP launch lines to the Linux launchers (#2324).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
printf '#!/bin/sh\necho "L:$*"\n' > "$TMP/mcp-launch.sh"
printf '#!/bin/sh\necho "R:$*"\n' > "$TMP/mcp-remote-launch.sh"
chmod +x "$TMP"/*.sh
run() { AI_DEVOPS_CONFIG="$TMP" sh "$ROOT/bin/cmd-compat" "$@"; }
[ "$(run /c '${USERPROFILE}\.config\ai-devops\mcp-launch.cmd' node -v)" = 'L:node -v' ] || { echo 'FAIL: stdio launcher'; exit 1; }
[ "$(run /c 'C:\x\mcp-remote-launch.cmd' https://u --t)" = 'R:https://u --t' ] || { echo 'FAIL: remote launcher'; exit 1; }
[ "$(run /c cmd /c echo nested)" = 'nested' ] || { echo 'FAIL: nested cmd /c'; exit 1; }
if run /k echo x 2>/dev/null; then echo 'FAIL: non-/c form accepted'; exit 1; fi
if run /c 'other.cmd' 2>/dev/null; then echo 'FAIL: unknown .cmd accepted'; exit 1; fi
echo 'PASS: cmd-compat routes shared MCP launch lines on Linux'

# The shim is installed only on Linux, where no native cmd exists; Windows
# has cmd and cannot make the dangling symlink this half needs.
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) echo 'SKIP: shim installation is Linux-only'; exit 0 ;; esac

# Exercise the install block without running credential setup.
sed -n '/^  CMD_SHIM=/,/^fi$/{ /^fi$/!p; }' "$ROOT/bin/setup-secrets.sh" > "$TMP/install-shim.sh"
install_shim() (
  export HOME="$TMP/home" PATH="$TMP/home/.local/bin:/usr/bin:/bin"
  REPO_ROOT="$ROOT"
  ok() { echo "OK $1"; }
  warn() { echo "WARN $1"; }
  . "$TMP/install-shim.sh"
)
shim="$TMP/home/.local/bin/cmd"
mkdir -p "$TMP/home/.local/bin"
printf 'mine\n' > "$shim"
[[ "$(install_shim)" == WARN* && "$(cat "$shim")" == mine ]]
rm "$shim"; ln -s "$TMP/missing" "$shim"
[[ "$(install_shim)" == WARN* && -L "$shim" && ! -e "$TMP/missing" ]]
rm "$shim"
if ! PATH=/usr/bin:/bin command -v cmd >/dev/null; then
  [[ "$(install_shim)" == OK* && -x "$shim" ]]
  cmp "$shim" "$ROOT/bin/cmd-compat"
  echo '# older copy' >> "$shim"
  [[ "$(install_shim)" == OK* ]]
  cmp "$shim" "$ROOT/bin/cmd-compat"
  install() { return 1; }
  [[ "$(install_shim)" == WARN* ]]
fi
echo 'PASS: shim installation respects ownership and reports failures'
