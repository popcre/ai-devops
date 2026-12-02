#!/usr/bin/env bash
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
POLICY="$ROOT/bin/ai-repo-policy"; STATUS="$ROOT/bin/ai-workspace-status"
PASS=0; FAIL=0; ok(){ printf '  ok   %s\n' "$1"; PASS=$((PASS+1)); }; bad(){ printf '  FAIL %s\n' "$1"; FAIL=$((FAIL+1)); }
check(){ if eval "$2" >/dev/null 2>&1; then ok "$1"; else bad "$1"; fi; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/fake-gh" <<'GH'
#!/usr/bin/env bash
[ "$*" = 'pr view --json url --jq .url' ] || exit 2
[ -z "${FAKE_GH_SLEEP:-}" ] || sleep "$FAKE_GH_SLEEP"
printf '%s\n' 'https://example.invalid/pr/1'
GH
chmod +x "$TMP/fake-gh"
export AI_GH_REAL_GH="$TMP/fake-gh" AI_GH_STATE_DIR="$TMP/gh-state"
export AI_GH_MIN_SPACING_SECONDS=0 AI_GH_QUOTA_PROBE_SECONDS=off

git init -q --bare --initial-branch=main "$TMP/repo.git"
git clone -q "$TMP/repo.git" "$TMP/work"
git -C "$TMP/work" config user.name T; git -C "$TMP/work" config user.email t@e
echo base > "$TMP/work/a"; git -C "$TMP/work" add a; git -C "$TMP/work" commit -qm init; git -C "$TMP/work" push -q -u origin main
cat > "$TMP/policy.json" <<'EOF'
{"schema_version":1,"default":{"workflow":"feature-branch-pr","main_branch":"main"},"rules":[{"match":"local/repo","workflow":"main-only","main_branch":"main"}]}
EOF
export AI_REPO_POLICY_FILE="$TMP/policy.json"
result="$(cd "$TMP/work" && "$POLICY")"
check 'local upstream resolves to stable repository identity' "jq -e '.repository==\"local/repo\"' <<<\"\$result\""
check 'main-only rule is selected from contract' "jq -e '.workflow==\"main-only\" and .main_branch==\"main\"' <<<\"\$result\""

git clone -q "$TMP/repo.git" "$TMP/other"; git -C "$TMP/other" config user.name T; git -C "$TMP/other" config user.email t@e
echo remote >> "$TMP/other/a"; git -C "$TMP/other" commit -qam remote; git -C "$TMP/other" push -q
output="$(cd "$TMP/work" && AI_REPO_POLICY_BIN="$POLICY" "$STATUS" 2>&1)"
check 'workspace status fetches before remote counts' "grep -Fq 'Behind    : 1 commit(s)' <<<\"\$output\""
check 'workspace PR status entered the shared admission path' \
  '[ -f "$AI_GH_STATE_DIR/last_call_ms" ] && grep -Fq "https://example.invalid/pr/1" <<<"$output"'
check 'main-only status gives correct direct-main advice' "grep -Fq \"works directly on 'main'\" <<<\"\$output\""
check 'main-only status never recommends a feature branch' "! grep -Fqi 'create a feature branch' <<<\"\$output\""

# A slow GitHub gives a quick, plain "deferred" answer, never a long wait (#2887).
check 'workspace status refuses a bad deadline' \
  "cd '$TMP/work' && AI_GH_TOOL_DEADLINE_SECONDS=0 AI_REPO_POLICY_BIN='$POLICY' '$STATUS' >/dev/null 2>&1; [ \$? -eq 2 ]"
cp "$TMP/work/.git/config" "$TMP/config.saved"
git -C "$TMP/work" remote set-url origin ssh://slow.invalid/repo.git
s=$SECONDS
slow="$(cd "$TMP/work" && GIT_SSH_COMMAND='sleep 30 #' FAKE_GH_SLEEP=30 AI_GH_STATE_DIR="$TMP/slow-gh-state" AI_GH_TOOL_DEADLINE_SECONDS=2 \
  AI_REPO_POLICY_BIN="$POLICY" "$STATUS" 2>&1)"; took=$(( SECONDS - s ))
cp "$TMP/config.saved" "$TMP/work/.git/config"
check 'slow GitHub: workspace status answers quickly' "[ $took -lt 15 ]"
check 'slow GitHub: fetch is reported deferred' "grep -Fq 'fetch deferred' <<<\"\$slow\""
check 'slow GitHub: open PR status is reported deferred' "grep -Fq 'open PR status deferred' <<<\"\$slow\""

git -C "$TMP/work" switch -qc wrong
check 'main-only status warns on the wrong branch' "cd '$TMP/work' && AI_REPO_POLICY_BIN='$POLICY' '$STATUS' 2>&1 | grep -Fq \"return to 'main'\""

export AI_REPO_POLICY_FILE="$ROOT/config/repository-policy.json"
git -C "$TMP/work" remote set-url origin https://github.com/popcre/shared-db.git
canonical="$(cd "$TMP/work" && "$POLICY")"
git -C "$TMP/work" remote set-url origin https://github.com/u2giants/shared-db.git
redirected="$(cd "$TMP/work" && "$POLICY")"
check 'canonical shared-db identity keeps the branch-and-PR policy' \
  "jq -e '.workflow==\"feature-branch-pr\" and .main_branch==\"main\"' <<<\"\$canonical\""
check 'redirected pre-transfer shared-db identity keeps the same policy' \
  "jq -e '.workflow==\"feature-branch-pr\" and .main_branch==\"main\"' <<<\"\$redirected\""

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"; [ "$FAIL" -eq 0 ]
