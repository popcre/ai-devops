#!/usr/bin/env bash
# install.sh runs Meta's Muse Code installer script only when it matches
# config/muse-code/linux-installer-sha256; a changed script never executes.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
pass=0 fail=0
check(){ if eval "$2"; then pass=$((pass+1)); printf 'PASS %s\n' "$1"; else fail=$((fail+1)); printf 'FAIL %s\n' "$1"; fi; }

# The function exactly as install.sh defines it.
awk '/^  install_muse_code_linux\(\) \{$/{on=1} on{print} on&&/^  \}$/{exit}' "$ROOT/install.sh" > "$TMP/fn.sh"
check "install.sh still defines install_muse_code_linux" "grep -q 'linux-installer-sha256' '$TMP/fn.sh'"

run_case(){  # $1 case name, $2 installer body; pin = hash of $3 (defaults to $2)
  local dir="$TMP/$1"; mkdir -p "$dir/repo/config/muse-code/linux-$(uname -m)" "$dir/home/.local/bin" "$dir/bin"
  printf '%s' "$2" > "$dir/served.sh"
  printf '%s' "${3:-$2}" > "$dir/pinned.sh"
  sha256sum "$dir/pinned.sh" | cut -d' ' -f1 > "$dir/repo/config/muse-code/linux-installer-sha256"
  printf '9.9.9\n' > "$dir/repo/config/muse-code/linux-$(uname -m)/version"
  printf 'binary' > "$dir/expected-bin"
  sha256sum "$dir/expected-bin" | cut -d' ' -f1 > "$dir/repo/config/muse-code/linux-$(uname -m)/sha256"
  # curl stub: copy the served script to the -o target.
  cat > "$dir/bin/curl" <<EOF
#!/usr/bin/env bash
while [ \$# -gt 0 ]; do [ "\$1" = -o ] && { cp '$dir/served.sh' "\$2"; exit 0; }; shift; done; exit 1
EOF
  chmod +x "$dir/bin/curl"
  ( export PATH="$dir/bin:$PATH" HOME="$dir/home" REPO_ROOT="$dir/repo" MARK="$dir/ran" EXPECTED="$dir/expected-bin"
    # shellcheck disable=SC1091
    . "$TMP/fn.sh"; install_muse_code_linux ) > "$dir/out" 2>&1 && echo 0 > "$dir/rc" || echo $? > "$dir/rc"
}

GOOD='touch "$MARK"; cp "$EXPECTED" "$HOME/.local/bin/muse-bin-9.9.9"'
run_case match "$GOOD"
check "matching installer runs and the pinned binary verifies" "[ -f '$TMP/match/ran' ] && [ \"\$(cat '$TMP/match/rc')\" = 0 ]"

run_case mismatch "$GOOD # tampered" "$GOOD"
check "changed installer never executes" "[ ! -f '$TMP/mismatch/ran' ]"
check "changed installer fails with a re-pin message" "[ \"\$(cat '$TMP/mismatch/rc')\" != 0 ] && grep -q 're-pin config/muse-code/linux-installer-sha256' '$TMP/mismatch/out'"

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
