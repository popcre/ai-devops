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
PY=python3
command -v "$PY" >/dev/null 2>&1 || { echo "python is required" >&2; exit 1; }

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

SECRETS="$HOME_DIR/.config/ai-devops/secrets"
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
  mkdir -p "$SECRETS"; chmod 700 "$SECRETS" 2>/dev/null || true
  tmp="$URL_FILE.tmp.$$"
  ( umask 077
    OP_SERVICE_ACCOUNT_TOKEN="$token" op item get tfjjww3u5vmaawzl5uf4d7vsfm --vault vibe_coding \
      --fields username,password --reveal </dev/null \
      | "$PY" -c 'import sys, urllib.parse as q; u, p = sys.stdin.read().strip().split(",", 1); p = q.quote(p, safe=""); u = u if "." in u else u + "." + sys.argv[1]; sys.stdout.write(f"postgresql://{u}:{p}@aws-1-us-east-1.pooler.supabase.com:6543/postgres\n")' "$ref" \
      > "$tmp" )
  [ -s "$tmp" ] || { rm -f -- "$tmp"; echo "could not read the registry login from 1Password" >&2; exit 1; }
  mv -f -- "$tmp" "$URL_FILE"
fi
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
