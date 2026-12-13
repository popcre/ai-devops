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
