#!/usr/bin/env bash
# Offline check for bin/setup-openrouter-registry.sh: a rerun with existing
# registry secrets repairs them to owner-only access (Windows ACLs through the
# shared private-file helper, Unix modes elsewhere) without fetching anything.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
check() { if eval "$2"; then echo "PASS: $1"; else echo "FAIL: $1" >&2; fail=1; fi; }

# The registry client counts as installed; no pip, no 1Password.
mkdir -p "$T/fakebin" "$T/home/.config/ai-devops/secrets"
printf '#!/usr/bin/env bash\nexit 0\n' > "$T/fakebin/python3"; chmod +x "$T/fakebin/python3"
S="$T/home/.config/ai-devops/secrets"
printf 'postgresql://fixture\n' > "$S/ai-openrouter-registry-database-url"
printf 'obs-fixture\n' > "$S/ai-openrouter-observations-token"

owner_only() { # path [dir]
  if [ -n "${SYSTEMROOT:-}" ]; then
    local ps; ps="$(command -v pwsh.exe 2>/dev/null || command -v powershell.exe)"
    "$ps" -NoProfile -ExecutionPolicy Bypass -Command ". '$(cygpath -w "$ROOT/bin/windows-private-file.ps1")'; Assert-AiDevOpsPrivateAcl -Path '$(cygpath -w "$1")'" >/dev/null 2>&1
  else
    [ "$(stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1")" = "$([ -n "${2:-}" ] && echo 700 || echo 600)" ]
  fi
}
if [ -n "${SYSTEMROOT:-}" ]; then
  MSYS2_ARG_CONV_EXCL="*" icacls "$(cygpath -w "$S")" /grant '*S-1-5-32-545:(OI)(CI)(RX)' >/dev/null
  MSYS2_ARG_CONV_EXCL="*" icacls "$(cygpath -w "$S/ai-openrouter-registry-database-url")" /grant '*S-1-5-32-545:(RX)' >/dev/null
  home="$(cygpath -w "$T/home")"
else
  chmod 755 "$S"; chmod 644 "$S"/*
  home="$T/home"
fi
check "fixture starts readable by others" '! owner_only "$S/ai-openrouter-registry-database-url"'

out="$(env -u OP_SERVICE_ACCOUNT_TOKEN PATH="$T/fakebin:$PATH" USERPROFILE="$home" HOME="$T/home" bash "$ROOT/bin/setup-openrouter-registry.sh" 2>&1)"; rc=$?
check "rerun succeeds with existing secrets" '[ "$rc" = 0 ] && grep -q "registry login present" <<<"$out"'
check "secrets directory is owner-only" 'owner_only "$S" dir'
check "existing registry login is owner-only" 'owner_only "$S/ai-openrouter-registry-database-url"'
check "existing observation token is owner-only" 'owner_only "$S/ai-openrouter-observations-token"'
check "existing values are kept" '[ "$(cat "$S/ai-openrouter-registry-database-url")" = postgresql://fixture ]'

# A Store-style "python3" alias that does not run falls back to a working "python".
mkdir -p "$T/aliasbin"
printf '#!/usr/bin/env bash
exit 9009
' > "$T/aliasbin/python3"
printf '#!/usr/bin/env bash
exit 0
' > "$T/aliasbin/python"; chmod +x "$T/aliasbin/"*
out="$(env -u OP_SERVICE_ACCOUNT_TOKEN PATH="$T/aliasbin:$PATH" USERPROFILE="$home" HOME="$T/home" bash "$ROOT/bin/setup-openrouter-registry.sh" 2>&1)"; rc=$?
check "a non-running python3 alias falls back to python" '[ "$rc" = 0 ] && grep -q "registry login present" <<<"$out"'
exit "$fail"
