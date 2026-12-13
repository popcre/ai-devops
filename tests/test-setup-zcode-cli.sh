#!/usr/bin/env bash
set -euo pipefail

if [[ "$OSTYPE" == linux* && "$EUID" -eq 0 ]]; then
  echo "skip: ZCode CLI setup requires a non-root user on Linux"
  exit 0
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
read -r revision cli_version _ < <(sed -n '2{ s/\r$//; p; }' "$ROOT/config/zcode-cli.tsv")

fail() { echo "FAIL: $*" >&2; exit 1; }

suffix=""
case "${OSTYPE:-}" in
  msys*|cygwin*) suffix=".exe" ;;
esac

T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT

home_unix="$T/home"
home_win="$(cygpath -w "$home_unix" 2>/dev/null || printf '%s' "$home_unix")"
target="$home_unix/.local/share/ai-devops/zcode-cli/$revision"

mkdir -p "$target/dist" "$target/node_modules/@zcode/tui/dist" "$T/stub-bin"
: > "$target/dist/zcode.cjs"

cat > "$target/node$suffix" <<EOF
#!/usr/bin/env bash
set -euo pipefail
if [[ "\${1:-}" == */dist/zcode.cjs && "\${2:-}" == "--version" ]]; then
  printf '%s\n' "$cli_version"
  exit 0
fi
if [[ "\${1:-}" == "-e" ]]; then
  tui_entry="\$(cd .. && pwd)/node_modules/@zcode/tui/dist/index.js"
  [[ -f "\$tui_entry" ]] && grep -q 'runTui' "\$tui_entry"
  exit \$?
fi
exit 1
EOF
chmod +x "$target/node$suffix"

cat > "$target/node_modules/@zcode/tui/package.json" <<'EOF'
{"name":"@zcode/tui","type":"module","exports":{".":"./dist/index.js"}}
EOF
cat > "$target/node_modules/@zcode/tui/dist/index.js" <<'EOF'
export function runTui() {}
EOF

for tool in git npm; do
  cat > "$T/stub-bin/$tool" <<'EOF'
#!/usr/bin/env bash
printf 'stub-%s-invoked\n' "$(basename "$0")" >&2
exit 99
EOF
  chmod +x "$T/stub-bin/$tool"
done

out="$(HOME="$home_unix" USERPROFILE="$home_win" PATH="$T/stub-bin:$PATH" bash "$ROOT/bin/setup-zcode-cli.sh" 2>&1)" ||
  fail "complete zcode-cli install failed: $out"
grep -Fq "ZCode CLI $cli_version already current." <<<"$out" ||
  fail "complete zcode-cli install did not report already current: $out"

rm -rf -- "$target/node_modules"
if out="$(HOME="$home_unix" USERPROFILE="$home_win" PATH="$T/stub-bin:$PATH" bash "$ROOT/bin/setup-zcode-cli.sh" 2>&1)"; then
  fail "incomplete zcode-cli install (missing @zcode/tui) unexpectedly succeeded: $out"
fi
if grep -Fq "already current" <<<"$out"; then
  fail "incomplete zcode-cli install falsely reported already current: $out"
fi
grep -Fq "Building ZCode CLI $cli_version" <<<"$out" ||
  fail "incomplete zcode-cli install did not enter rebuild path: $out"

echo "ok: setup-zcode-cli checks @zcode/tui runtime readiness"

# Git Bash uppercases Windows env vars (SystemRoot -> SYSTEMROOT), so zcode-cli
# must check SYSTEMROOT before skipping the Windows UTF-8 code-page switch.
grep -Fq 'SYSTEMROOT' "$ROOT/bin/zcode-cli" ||
  fail "bin/zcode-cli does not check uppercase SYSTEMROOT for Windows chcp.com"

if command -v python3 >/dev/null 2>&1 && python3 -c 'import pty, termios' >/dev/null 2>&1; then
  pty_dir="$T/pty-zcode-cli"
  pty_runtime="$pty_dir/home/.local/share/ai-devops/zcode-cli/$revision"
  mkdir -p "$pty_runtime/dist" "$pty_dir/home/.local/share/ai-devops/zcode-cli/state" "$pty_dir/win/System32" "$pty_dir/bin"
  : > "$pty_runtime/dist/zcode.cjs"
  : > "$pty_dir/home/.local/share/ai-devops/zcode-cli/state/credential-secret"
  printf '437\n' > "$pty_dir/cp_state"

  cat > "$pty_dir/bin/cygpath" <<'EOF'
#!/usr/bin/env bash
shift
printf '%s\n' "${1:-}"
EOF
  cat > "$pty_dir/win/System32/chcp.com" <<EOF
#!/usr/bin/env bash
set -euo pipefail
if [[ \$# -eq 0 ]]; then
  printf 'Active code page: %s\n' "\$(cat "$pty_dir/cp_state")"
else
  printf '%s\n' "\$1" > "$pty_dir/cp_state"
  printf 'Active code page: %s\n' "\$1"
fi
EOF
  cat > "$pty_runtime/node.exe" <<EOF
#!/usr/bin/env bash
cat "$pty_dir/cp_state" > "$pty_dir/node_saw_cp"
EOF
  chmod +x "$pty_dir/bin/cygpath" "$pty_dir/win/System32/chcp.com" "$pty_runtime/node.exe"

  python3 - "$ROOT/bin/zcode-cli" "$pty_dir" <<'PY'
import os, pty, sys

zcode_cli, pty_dir = sys.argv[1], sys.argv[2]
env = os.environ.copy()
env.pop("SystemRoot", None)
env.pop("windir", None)
env.pop("WINDIR", None)
env["SYSTEMROOT"] = os.path.join(pty_dir, "win")
env["HOME"] = os.path.join(pty_dir, "home")
env["USERPROFILE"] = os.path.join(pty_dir, "home")
env["PATH"] = os.path.join(pty_dir, "bin") + os.pathsep + env.get("PATH", "")

pid, fd = pty.fork()
if pid == 0:
    os.execvpe(
        "bash",
        ["bash", "-c", 'OSTYPE=msys; source "$1" --version', "bash", zcode_cli],
        env,
    )
while True:
    try:
        if not os.read(fd, 4096):
            break
    except OSError:
        break
os.close(fd)
_, status = os.waitpid(pid, 0)
if os.waitstatus_to_exitcode(status) != 0:
    sys.exit(1)
PY

  [[ "$(cat "$pty_dir/node_saw_cp" 2>/dev/null || true)" == "65001" ]] ||
    fail "bin/zcode-cli did not switch console to 65001 when only SYSTEMROOT was set"
  [[ "$(cat "$pty_dir/cp_state" 2>/dev/null || true)" == "437" ]] ||
    fail "bin/zcode-cli did not restore original code page 437 on exit"
  echo "ok: zcode-cli switches CP437 -> 65001 and restores on exit using SYSTEMROOT"
fi

if [[ "$suffix" == ".exe" ]]; then
  win_chcp="$(env -u SystemRoot bash -c 'win_root="${SYSTEMROOT:-${SystemRoot:-}}"; cygpath -u "$win_root/System32/chcp.com"')"
  [[ -x "$win_chcp" ]] || fail "SYSTEMROOT chcp.com lookup failed on Windows: $win_chcp"
  echo "ok: SYSTEMROOT resolves executable chcp.com on Windows"
fi
