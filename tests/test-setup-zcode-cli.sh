#!/usr/bin/env bash
set -euo pipefail

if [[ "$OSTYPE" == linux* && "$EUID" -eq 0 ]]; then
  echo "skip: ZCode CLI setup requires a non-root user on Linux"
  exit 0
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
read -r revision cli_version _ < <(sed -n '2{ s/\r$//; p; }' "$ROOT/config/zcode-cli.tsv")

fail() { echo "FAIL: $*" >&2; exit 1; }

# The first Windows install runs before the key exists. Provision it before login.
awk '
  /& \$glmSetup -RepoPath/ { provisioned = 1 }
  /& \$gitBash .*zcode-cli.* key-login/ && provisioned { signed_in = 1 }
  END { exit !signed_in }
' "$ROOT/bin/setup-machine.ps1" || fail 'Windows setup must sign in after GLM provisioning'

suffix=""
case "${OSTYPE:-}" in
  msys*|cygwin*) suffix=".exe" ;;
esac

T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
unset ZCODE_CREDENTIAL_SECRET ZCODE_CREDENTIAL_SECRET_FILE ZCODE_DATA_BASE_DIR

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

grep -Fq 'No stored GLM key yet' <<<"$out" || fail "setup did not report the missing GLM key: $out"

# #4286: setup signs in with the stored key. The stub bundle stands in for
# ZCode's own key setup, so this proves the helper reaches it with the key and
# never prints the key.
command -v node >/dev/null 2>&1 || fail 'node is required for the key sign-in cases'
real_node="$(command -v node)"
secrets="$T/secrets"
printf 'ZAI_API_KEY=op://vibe_coding/test/key\n' > "$T/mcp.env"
publish_key() {
  printf '%s' 'fake-key-0123456789abcdef' | AI_DEVOPS_CONFIG_DIR="$T" \
    "$(command -v python3 || command -v python)" "$ROOT/tools/glm_credit.py" publish
}
publish_key
cat > "$target/dist/zcode.cjs" <<'EOF'
#!/usr/bin/env node
var provider_runtime_env_exports = { prepareCliProviderRuntimeEnv: async () => ({ STUB_PREPARED: "1" }) };
function init_provider_runtime_env() {}
function applyCliRuntimeEnvSanitization() {}
function init_bootstrap_loader() {}
async function loadBootstrapModule() {
  return { configureCodingPlanApiKey: async ({ apiKey, env, providerId }) => {
    if (env.EXPECT_DIRECT_SECRET && (env.ZCODE_CREDENTIAL_SECRET !== "fixture-direct-secret" || env.ZCODE_CREDENTIAL_SECRET_FILE))
      throw new Error("direct secret did not reach ZCode unchanged");
    require("node:fs").writeFileSync(env.ZCODE_DATA_BASE_DIR + "/saved", [providerId, apiKey, env.STUB_PREPARED].join(" "));
    return { model: "stub/GLM-5.4" };
  } };
}
void main();
async function main() { throw new Error("the CLI itself must not start"); }
EOF
sed -i "s#^exit 1\$#exec \"$real_node\" \"\$@\"#" "$target/node$suffix"
state="$home_unix/.local/share/ai-devops/zcode-cli/state"
mkdir -p "$state"; : > "$state/credential-secret"
run_setup() {
  HOME="$home_unix" USERPROFILE="$home_win" PATH="$T/stub-bin:$PATH" AI_REVIEW_SIMPLE_SECRETS_DIR="$secrets" \
    bash "$ROOT/bin/setup-zcode-cli.sh" 2>&1
}
out="$(run_setup)" || fail "setup with a stored key failed: $out"
grep -Fq 'ZCode key sign-in saved: stub/GLM-5.4' <<<"$out" || fail "setup did not sign in with the key: $out"
[[ "$(cat "$state/saved")" == 'zai fake-key-0123456789abcdef 1' ]] || fail 'the stored key did not reach ZCode'
grep -Fq 'fake-key' <<<"$out" && fail 'setup printed the key'
if [[ -n "$suffix" ]]; then
  icacls "$(cygpath -w "$state/credential-secret")" | grep -Fq '(I)' &&
    fail 'the ZCode credential secret still inherits other accounts'
fi
rm "$state/saved"
# Exercise the Windows launcher even on Linux. Direct sign-in needs no file
# or PowerShell, and must still pass the stored key through to ZCode.
if [[ -z "$suffix" ]]; then
  cp "$target/node" "$target/node.exe"
  printf '%s\n' '#!/usr/bin/env bash' 'echo "$2"' > "$T/stub-bin/cygpath"
  chmod +x "$T/stub-bin/cygpath"
fi
out="$(HOME="$home_unix" USERPROFILE="$home_win" PATH="$T/stub-bin:$PATH" \
  AI_REVIEW_SIMPLE_SECRETS_DIR="$secrets" EXPECT_DIRECT_SECRET=1 ZCODE_CREDENTIAL_SECRET=fixture-direct-secret \
  bash -c 'OSTYPE=msys; source "$1" key-login' bash "$ROOT/bin/zcode-cli" 2>&1)" ||
  fail "direct Windows secret sign-in failed: $out"
[[ "$(cat "$state/saved")" == 'zai fake-key-0123456789abcdef 1' ]] || fail 'direct secret sign-in did not save the key'
rm "$state/saved"
if [[ -n "$suffix" ]]; then
  rm "$state/credential-secret"
  launch_version() {
    HOME="$home_unix" USERPROFILE="$home_win" bash "$ROOT/bin/zcode-cli" --version
  }
  if AI_DEVOPS_TEST_ICACLS_FAIL=1 launch_version >/dev/null 2>&1; then
    fail 'Windows launch continued without private staging'
  fi
  [[ ! -e "$state/credential-secret" ]] || fail 'secret published before protection succeeded'
  launch_version >/dev/null
  original="$(<"$state/credential-secret")"
  [[ "$original" =~ ^[0-9a-f]{64}$ ]] || fail 'ordinary launch did not create a secret'
  launch_version >/dev/null
  [[ "$original" == "$(<"$state/credential-secret")" ]] || fail 'launch replaced the secret'
fi
printf 'ZAI_API_KEY=op://vibe_coding/replaced/key\n' > "$T/mcp.env"
out="$(run_setup)" || fail "a stale key must only warn: $out"
grep -Fq '[WARN] ZCode CLI could not sign in' <<<"$out" || fail 'stale key gave no warning'
[[ ! -e "$state/saved" ]] || fail 'ZCode saved a stale key'
publish_key
cache="$secrets/zai-coding-plan-key.json"
payload="$(<"$cache")"
printf '%s' "${payload/fake-key/substituted-key}" > "$cache"
out="$(run_setup)" || fail "a substituted key must only warn: $out"
[[ ! -e "$state/saved" ]] || fail 'ZCode saved a substituted key'
printf 'fake-key-broken-json\n' > "$secrets/zai-coding-plan-key.json"
out="$(run_setup)" || fail "an unusable key must only warn: $out"
grep -Fq '[WARN] ZCode CLI could not sign in' <<<"$out" || fail "an unusable key gave no warning: $out"
grep -Fq 'fake-key' <<<"$out" && fail 'setup printed the unusable key file'
publish_key
sed -i 's/^void main();$/main();/' "$target/dist/zcode.cjs"
out="$(run_setup)" || fail "a changed ZCode build must only warn: $out"
grep -Fq 'different entry point' <<<"$out" || fail "a changed ZCode build was not detected: $out"
echo "ok: setup signs ZCode in with the stored GLM key"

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

# #4286: a new Windows computer installs ZCode before its key is stored, so the
# GLM key setup signs ZCode in too, and must not fail where ZCode comes later.
none="$T/no-zcode"; mkdir -p "$none"
none_win="$(cygpath -w "$none" 2>/dev/null || printf '%s' "$none")"
out="$(HOME="$none" USERPROFILE="$none_win" bash "$ROOT/bin/zcode-cli" key-login 2>&1)" ||
  fail "key-login without ZCode installed must not fail the GLM key setup: $out"
grep -Fq 'not installed yet' <<<"$out" || fail "key-login did not say ZCode is missing: $out"
for setup in setup-opencode-glm.sh setup-opencode-glm.ps1; do
  healthy="$(grep -n 'OpenCode GLM server is up' "$ROOT/bin/$setup" | cut -d: -f1)"
  login="$(grep -nE "zcode-cli['\"].* key-login" "$ROOT/bin/$setup" | head -1 | cut -d: -f1)"
  [[ -n "$login" && "$login" -gt "$healthy" ]] || fail "$setup does not sign ZCode in after storing the key"
done
echo "ok: storing the GLM key also signs ZCode in"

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
  printf '%s\n' '#!/usr/bin/env bash' 'test -f "$AI_DEVOPS_PRIVATE_TARGET"' > "$pty_dir/bin/powershell.exe"
  chmod +x "$pty_dir/bin/powershell.exe"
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
