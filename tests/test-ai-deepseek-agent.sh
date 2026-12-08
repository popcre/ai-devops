#!/usr/bin/env bash
# Keep test runs out of the live reviewer events ledger (#1435).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-reviewer-events-isolation.sh"
# bin/ai-deepseek-agent after the direct DeepSeek account was retired (owner
# ruling 2026-12-08). The OpenRouter harness path is covered by
# tests/test_reviewer_routes.py (DeepseekAgentHarnessTests); this suite proves
# the direct-account commands are gone, offline and without 1Password.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$ROOT/bin/ai-deepseek-agent"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" USERPROFILE="$T/home" AI_DEVOPS_CONFIG_DIR="$T/home/.config/ai-devops"
mkdir -p "$HOME"; unset DEEPSEEK_API_KEY OP_SERVICE_ACCOUNT_TOKEN
fail=0
check() { if eval "$2"; then echo "PASS: $1"; else echo "FAIL: $1" >&2; fail=1; fi; }

out="$(bash "$BIN" store-key --if-missing 2>&1)"; rc=$?
check "store-key succeeds without storing anything" '[ "$rc" = 0 ] && grep -q retired <<<"$out" && [ ! -e "$AI_DEVOPS_CONFIG_DIR/secrets/deepseek-api-key" ]'
out="$(AI_DEEPSEEK_TEST_DIR="$T" bash "$BIN" balance 2>&1)"; rc=$?
check "balance reads the OpenRouter reviewer key, not the retired account" '[ "$rc" = 1 ] && grep -q "openrouter reviewer key store" <<<"$out" && ! grep -qi "api.deepseek.com" <<<"$out"'
for flag in --review --repo-tools "--system x"; do
  out="$(cd "$T" && bash "$BIN" send $flag "hello" 2>&1)"; rc=$?
  check "send $flag never reaches the direct API" '[ "$rc" != 0 ] && ! grep -qi "api.deepseek.com\|insufficient" <<<"$out"'
done
check "repo-tools helper offline cases (case, trailing dot, streams, large files, budgets)" "python3 '$ROOT/tests/test_deepseek_repo_tools.py' >/dev/null"
exit "$fail"
