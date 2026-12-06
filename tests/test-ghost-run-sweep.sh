#!/usr/bin/env bash
# Ghost-run sweeper unit tests (popcre/ai-devops#2367; ported from
# popcre/shared-db#6215/#6216). Offline only — no network.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
node --test "$ROOT/tests/test-ghost-run-sweep.mjs"

check_invalid_age() {
  local output status=0
  output=$(node "$ROOT/tools/ci/ghost-run-sweep.mjs" --repo acme/widgets --min-age-minutes "$@" 2>&1) || status=$?
  [[ $status == 2 && $output == *"invalid --min-age-minutes"* ]]
}
check_invalid_age
for age in bad Infinity -1 ''; do
  check_invalid_age "$age"
done
