#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/etc"
cp "$ROOT/config/models.env.example" "$TMP/etc/models.env"
cp "$ROOT/config/server.env.example" "$TMP/etc/server.env"
sha="$(git -C "$ROOT" rev-parse HEAD)"
schema="$(jq -r '.version' "$ROOT/config/config-schema.json")"
jq -n --arg sha "$sha" --argjson schema "$schema" '{schema:$schema,source_sha:$sha,applied_at:"test"}' > "$TMP/etc/config-state.json"
hash="$(sha256sum "$TMP/etc/models.env" | cut -d' ' -f1)"
{
  printf 'meta\tsource_sha\t%s\t-\n' "$sha"
  printf 'meta\tconfig_schema\t%s\t-\n' "$schema"
  printf 'config\t%s\tmanaged\t%s\n' "$TMP/etc/models.env" "$hash"
} > "$TMP/etc/install-manifest.tsv"

export AI_DEVOPS_LIB_ONLY=1 AI_DEVOPS_ETC="$TMP/etc" AI_DEVOPS_HOME_DEFAULT="$ROOT"
source "$ROOT/bin/ai-devops"
AI_DEVOPS_HOME="$ROOT"; MODELS_ENV="$TMP/etc/models.env"; SERVER_ENV="$TMP/etc/server.env"; FAILED=0
check_install_state >/dev/null
[ "$FAILED" -eq 0 ] || { echo 'FAIL: valid install state failed doctor'; exit 1; }

sed -i 's/^meta\tsource_sha\t.*/meta\tsource_sha\twrong\t-/' "$TMP/etc/install-manifest.tsv"
FAILED=0; check_install_state >/dev/null
[ "$FAILED" -eq 1 ] || { echo 'FAIL: installed source mismatch passed doctor'; exit 1; }

sed -i "s/^meta\tconfig_schema\t.*/meta\tconfig_schema\t$((schema + 1))\t-/" "$TMP/etc/install-manifest.tsv"
sed -i "s/^meta\tsource_sha\t.*/meta\tsource_sha\t$sha\t-/" "$TMP/etc/install-manifest.tsv"
FAILED=0; check_install_state >/dev/null
[ "$FAILED" -eq 1 ] || { echo 'FAIL: install manifest schema mismatch passed doctor'; exit 1; }

rm -f "$TMP/etc/config-state.json"
FAILED=0; check_install_state > "$TMP/missing-state.out"
[ "$FAILED" -eq 1 ] || { echo 'FAIL: missing migration state passed doctor'; exit 1; }
grep -q 'config migration state missing' "$TMP/missing-state.out" || { echo 'FAIL: missing migration state was not reported'; exit 1; }
grep -q 'managed command/skill hashes match manifest' "$TMP/missing-state.out" || { echo 'FAIL: doctor stopped before completing install-state checks'; exit 1; }

grep -q 'check_required npx' "$ROOT/bin/ai-devops" || { echo 'FAIL: npx is not required'; exit 1; }
mkdir -p "$TMP/bin"
for p in glm muse antigravity; do
  if [ "$p" = muse ]; then printf '#!/usr/bin/env bash\nexit 3\n' > "$TMP/bin/ai-$p"
  else printf '#!/usr/bin/env bash\nexit 0\n' > "$TMP/bin/ai-$p"; fi
  chmod +x "$TMP/bin/ai-$p"
done
PATH="$TMP/bin:$PATH"
FAILED=0
check_provider_registry > "$TMP/provider-registry.out"
[ "$FAILED" -eq 0 ] || { echo 'FAIL: an unavailable second opinion failed doctor'; exit 1; }
grep -q 'second opinion glm ready' "$TMP/provider-registry.out" || { echo 'FAIL: ready second opinion not reported'; exit 1; }
grep -q 'second opinion muse not ready' "$TMP/provider-registry.out" || { echo 'FAIL: unavailable second opinion not warned'; exit 1; }
echo 'PASS: doctor proves source/schema/manifest and covers Node, memory, schedule, and the advisory second-opinion tools'

# Managed Codex hook copies: matching, drifted, missing, unregistered and absent.
managed="$TMP/codex"; mkdir -p "$managed"
fail() { echo "FAIL: $1"; exit 1; }
[ -z "$(check_managed_codex_hooks "$managed" "$ROOT")" ] || fail 'a computer without managed hooks was reported'
printf '%s\n' "command = 'bash \"/etc/codex/knowledge-hook\"'" \
  "command = \"& 'C:\\\\ProgramData\\\\OpenAI\\\\Codex\\\\delivery-hook' --delivery-only\"" > "$managed/requirements.toml"
cp "$ROOT/bin/ai-knowledge-hook" "$managed/knowledge-hook"
cp "$ROOT/bin/ai-completion-check-hook" "$managed/delivery-hook"
FAILED=0
out="$(check_managed_codex_hooks "$managed" "$ROOT")"
[ "$(grep -c 'matches the release' <<<"$out")" -eq 2 ] || fail 'matching managed copies were not accepted'
! grep -q WARN <<<"$out" || fail 'matching managed copies raised a warning'
printf '# older\n' >> "$managed/knowledge-hook"; rm "$managed/delivery-hook"
out="$(check_managed_codex_hooks "$managed" "$ROOT")"
grep -q 'WARN.*knowledge-hook differs from the release' <<<"$out" || fail 'a drifted managed copy was not reported'
grep -q 'WARN.*delivery-hook is registered but missing' <<<"$out" || fail 'a missing managed copy was not reported'
[ "$FAILED" -eq 0 ] || fail 'a managed copy warning failed doctor'
cat > "$managed/requirements.toml" <<'EOF'
command = "bash /etc/codex/knowledge-hook --startup"
command = "bash \"C:\\ProgramData\\OpenAI\\Codex\\delivery-hook\" --delivery-only"
EOF
out="$(check_managed_codex_hooks "$managed" "$ROOT")"
grep -q 'WARN.*knowledge-hook differs' <<<"$out" || fail 'unquoted hook with arguments was missed'
grep -q 'WARN.*delivery-hook is registered but missing' <<<"$out" || fail 'escaped quotes hid a missing hook'
printf '[hooks]\n' > "$managed/requirements.toml"
[ -z "$(check_managed_codex_hooks "$managed" "$ROOT")" ] || fail 'an unregistered copy was reported'
