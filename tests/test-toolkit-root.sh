#!/usr/bin/env bash
# The installed toolkit checkout is looked up (ai-devops root), never guessed.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
mkdir -p "$TMP/bin" "$TMP/live/ai-devops/.git" "$TMP/stray/ai-devops/.git"
printf '#!/usr/bin/env bash\nexec "%s/bin/ai-task-gates" "$@"\r\n' "$TMP/live/ai-devops" > "$TMP/bin/ai-task-gates"
got="$(AI_DEVOPS_LAUNCHER_DIR="$TMP/bin" "$ROOT/bin/ai-devops" root)"
[ "$(cd "$got" && pwd -P)" = "$(cd "$TMP/live/ai-devops" && pwd -P)" ] || fail "root printed $got"
if AI_DEVOPS_LAUNCHER_DIR="$TMP/none" "$ROOT/bin/ai-devops" root >/dev/null 2>&1; then
  fail "a missing launcher must fail, not guess"
fi
out="$(export AI_DEVOPS_LIB_ONLY=1 AI_DEVOPS_LAUNCHER_DIR="$TMP/bin"; . "$ROOT/bin/ai-devops"; report_extra_clones "$TMP/live" "$TMP/stray")"
[ "$(grep -c 'extra toolkit clone' <<<"$out")" = 1 ] && grep -q 'stray/ai-devops' <<<"$out" || fail "stray clone not reported: $out"

# No new fixed toolkit location in code, skills or instructions. Allowed lines
# are first-install defaults (guarded against a second clone), the fleet table's
# documented default, usage comments and repository metadata.
pattern='([CD]:[\\/]+|/[cd]/)repos[\\/]+ai-devops([^-a-z0-9]|$)|\bdrive=[CD]\b|checkout (is )?on [CD]:'
allow='^(bin/bootstrap-windows-dev\.ps1:.*\[string\]\$RepoPath|bin/install-ai-devops-windows\.ps1:.*bootstrap-windows-dev|bin/setup-(machine|opencode-glm)\.ps1:[0-9]+: *#|bin/(setup-runner-host|skinny_setup)\.ps1:.*-File|bin/ai-fleet-sync:.*A-Za-z.*drive=C|config/repository-coverage\.json:)'
printf '%s\n' 'repo=C:\repos\ai-devops' 'cd /d/repos/ai-devops' '[ x ] && drive=D' "916's checkout is on D:" > "$TMP/bad"
[ "$(grep -cEi "$pattern" "$TMP/bad")" = 4 ] || fail "the guess pattern no longer catches known mistakes"
hits="$(git -C "$ROOT" grep -nIiE "$pattern" -- bin config skills templates tools ':!tools/completion-eval' | grep -vE "$allow" || true)"
[ -z "$hits" ] || fail "fixed toolkit location; use 'ai-devops root' instead:"$'\n'"$hits"
echo "test-toolkit-root: PASS"
