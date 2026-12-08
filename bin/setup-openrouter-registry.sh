#!/usr/bin/env bash
# Provision the "cheapest reliable provider" picker that the DeepSeek
# OpenRouter reviewer (deepseek-openrouter) needs: its Python client
# (tools/openrouter-provider-registry-requirements.txt, via a private
# dependency directory exposed through the user site) and the shared
# read-only database login from 1Password. The Supabase root CA ships in
# config/openrouter-registry/. Safe to re-run; an existing login is kept.
set -euo pipefail

SELF="${BASH_SOURCE[0]}"
REAL_SELF="$(readlink -f "$SELF" 2>/dev/null || true)"
[ -z "$REAL_SELF" ] || SELF="$REAL_SELF"
ROOT="$(cd "$(dirname "$SELF")/.." && pwd)"

# The reviewer tools run as "#!/usr/bin/env python3"; provision that interpreter.
# Use the first interpreter that actually runs: a Windows Store "python3"
# alias exists on PATH but does not run.
PY=
for c in python3 python; do
  if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import sys' >/dev/null 2>&1; then PY="$c"; break; fi
done
[ -n "$PY" ] || { echo "python is required" >&2; exit 1; }

HOME_DIR="${USERPROFILE:-$HOME}"
case "$HOME_DIR" in [A-Za-z]:*) HOME_DIR="/$(printf '%s' "$HOME_DIR" | sed 's#\\#/#g; s#:#/#')";; esac
REQ="$ROOT/tools/openrouter-provider-registry-requirements.txt"
DEPS="$HOME_DIR/.local/lib/ai-devops/openrouter-registry/$(sha256sum "$REQ" | cut -c1-12)"

if ! "$PY" -c "import pg8000, dateutil" >/dev/null 2>&1; then
  native_deps="$DEPS"
  command -v cygpath >/dev/null 2>&1 && native_deps="$(cygpath -w "$DEPS")"
  if [ ! -d "$DEPS/pg8000" ]; then
    mkdir -p "$DEPS"
    "$PY" -m pip install --quiet --disable-pip-version-check --target "$native_deps" -r "$REQ" </dev/null
  fi
  site="$("$PY" -m site --user-site | tr -d '\r')"
  mkdir -p "$site"
  printf '%s\n' "$native_deps" > "$site/ai-devops-registry.pth"
  "$PY" -c "import pg8000, dateutil" || { echo "registry client still not importable" >&2; exit 1; }
fi
echo "registry client ready"

# One secrets directory: the same default one ai-deepseek-agent reads.
SECRETS="$HOME_DIR/.config/ai-devops/secrets"
# Owner-only access, as the reviewer key store requires. Windows ignores the
# Unix mode bits, so it uses the shared private-file helper (which re-checks).
protect_private() { # path [dir]
  if [ -n "${SYSTEMROOT:-}" ]; then
    local ps
    ps="$(command -v pwsh.exe 2>/dev/null || command -v pwsh 2>/dev/null || command -v powershell.exe 2>/dev/null || true)"
    [ -n "$ps" ] || { echo "PowerShell is required to protect $1" >&2; return 1; }
    AI_DEVOPS_PRIVATE_HELPER="$(cygpath -w "$ROOT/bin/windows-private-file.ps1")" AI_DEVOPS_PRIVATE_TARGET="$(cygpath -w "$1")" \
    AI_DEVOPS_PRIVATE_DIR="${2:-}" "$ps" -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command \
      '. $env:AI_DEVOPS_PRIVATE_HELPER; if ($env:AI_DEVOPS_PRIVATE_DIR) { Protect-AiDevOpsPrivatePath -Path $env:AI_DEVOPS_PRIVATE_TARGET -Directory } else { Protect-AiDevOpsPrivatePath -Path $env:AI_DEVOPS_PRIVATE_TARGET }' >/dev/null \
      || { echo "could not make $1 owner-only" >&2; return 1; }
  else
    chmod "$([ -n "${2:-}" ] && echo 700 || echo 600)" "$1" || { echo "could not make $1 owner-only" >&2; return 1; }
  fi
}
mkdir -p "$SECRETS"
# Before any secret is written, so new files inherit owner-only access.
protect_private "$SECRETS" dir
URL_FILE="$SECRETS/ai-openrouter-registry-database-url"
if [ ! -s "$URL_FILE" ]; then
  token="${OP_SERVICE_ACCOUNT_TOKEN:-}"
  [ -n "$token" ] || token="$(cat "$HOME_DIR/.config/ai-devops/op-service-account" 2>/dev/null || true)"
  [ -n "$token" ] || { echo "no 1Password service-account token; cannot fetch the registry login" >&2; exit 1; }
  command -v op >/dev/null 2>&1 || { echo "1Password CLI not on PATH" >&2; exit 1; }
  # The pooler needs the project-ref suffix on the login name.
  # Item: "Supabase DB login ai_readonly_reader - shared POP database (production, read-only)".
  ref="$("$ROOT/bin/ai-private-config" value supabase_shared_prod_ref | tr -d '\r\n')"
  [ -n "$ref" ] || { echo "shared database project ref unavailable (ai-private-config)" >&2; exit 1; }
  tmp="$URL_FILE.tmp.$$"
  ( umask 077
    OP_SERVICE_ACCOUNT_TOKEN="$token" op item get tfjjww3u5vmaawzl5uf4d7vsfm --vault vibe_coding \
      --fields username,password --reveal </dev/null \
      | "$PY" -c 'import sys, urllib.parse as q; u, p = sys.stdin.read().strip().split(",", 1); p = q.quote(p, safe=""); u = u if "." in u else u + "." + sys.argv[1]; sys.stdout.write(f"postgresql://{u}:{p}@aws-1-us-east-1.pooler.supabase.com:6543/postgres\n")' "$ref" \
      > "$tmp" )
  [ -s "$tmp" ] || { rm -f -- "$tmp"; echo "could not read the registry login from 1Password" >&2; exit 1; }
  mv -f -- "$tmp" "$URL_FILE"
fi
# A rerun also repairs and re-checks an existing login.
protect_private "$URL_FILE"
echo "registry login present"

# Report-only token for provider observations (item "OpenRouter observation
# receiver token - Monitor and ai-devops (production)"). Optional.
OBS_FILE="$SECRETS/ai-openrouter-observations-token"
if [ ! -s "$OBS_FILE" ]; then
  token="${OP_SERVICE_ACCOUNT_TOKEN:-}"
  [ -n "$token" ] || token="$(cat "$HOME_DIR/.config/ai-devops/op-service-account" 2>/dev/null || true)"
  if [ -n "$token" ] && command -v op >/dev/null 2>&1; then
    tmp="$OBS_FILE.tmp.$$"
    ( umask 077
      OP_SERVICE_ACCOUNT_TOKEN="$token" op item get pdf6ffbsougctibduz74ag3qgq --vault vibe_coding \
        --fields observation_token --reveal </dev/null > "$tmp" ) || true
    if [ -s "$tmp" ]; then mv -f -- "$tmp" "$OBS_FILE"; else rm -f -- "$tmp"; echo "observation token unavailable (optional)" >&2; fi
  fi
fi
[ ! -e "$OBS_FILE" ] || protect_private "$OBS_FILE"
