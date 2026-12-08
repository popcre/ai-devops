#!/usr/bin/env bash
# Keep test runs out of the live reviewer events ledger (#1435).
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-reviewer-events-isolation.sh"
# bin/ai-deepseek after the direct DeepSeek account was retired (owner ruling
# 2026-12-08): implementation runs go through `ai-second-opinion deepseek
# implement` (OpenRouter); this tool refuses every direct command offline.
set -uo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$REPO_ROOT/bin/ai-deepseek"
fail=0
check() { if eval "$2"; then echo "PASS: $1"; else echo "FAIL: $1" >&2; fail=1; fi; }

for cmd in implement ask diff land show list cleanup; do
  out="$(bash "$BIN" "$cmd" x 2>&1)"; rc=$?
  check "$cmd is refused as retired" '[ "$rc" = 2 ] && grep -q "retired" <<<"$out" && grep -q "ai-second-opinion deepseek implement" <<<"$out"'
done
check "help still exits 0" 'bash "$BIN" --help >/dev/null 2>&1'
exit "$fail"
