#!/usr/bin/env bash
# Step 3.1 (plan_ci-process-repair.md, #2367): the runner-label scan must flag
# a dead label and pass every live one. Fixtures only -- no network.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
TOOL="$ROOT/tools/ci/check-runner-labels.mjs"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/repo/.github/workflows"
DRILL_LABEL=ghost-drill-no-such-runner
cat > "$TMP/config.json" <<'JSON'
{
  "schema_version": 2,
  "hosted_windows": "windows-2025",
  "qualified_label": "ai-devops-windows-qualified",
  "qualified_windows": ["self-hosted", "Windows", "X64", "ai-devops-windows-qualified"],
  "section_label": "ai-devops-windows-section",
  "reserve_qualified_for_reviewer_events": ["workflow_dispatch"],
  "linux_unfit_suites": ["test-ai-lock-doctor.sh"],
  "hosted_linux": "ubuntu-24.04",
  "sign_in_label": "ai-devops-ai",
  "linux_self_hosted": ["self-hosted", "Linux", "X64", "edge-dev3"]
}
JSON

cat > "$TMP/repo/.github/workflows/good.yml" <<'YAML'
name: good
on: [push]
jobs:
  hosted:
    runs-on: ubuntu-24.04
    steps: [{run: echo hi}]
  hosted-array:
    runs-on: [self-hosted, Linux, X64, edge-dev3]
    steps: [{run: echo hi}]
  hosted-slim:
    runs-on: ubuntu-slim
    steps: [{run: echo hi}]
  sign-in:
    runs-on: [self-hosted, AI-DEVOPS-AI]
    steps: [{run: echo hi}]
  qualified:
    runs-on: [self-hosted, wInDoWs, X64, AI-DEVOPS-WINDOWS-QUALIFIED] # case-insensitive
    steps: [{run: echo hi}]
  dynamic:
    runs-on: [self-hosted, ${{ format('{0}-{1}', matrix.os, matrix.job) }}]
    steps: [{run: echo hi}]
YAML

# The Blacksmith class: a provider label that no longer has a runner anywhere.
cat > "$TMP/repo/.github/workflows/dead.yml" <<'YAML'
name: dead
on: [push]
jobs:
  gone:
    runs-on:
      - self-hosted
      - blacksmith-4-core-windows # provider retired
    steps: [{run: echo hi}]
  event-name-is-not-a-label:
    runs-on: workflow_dispatch
    steps: [{run: echo hi}]
  suite-name-is-not-a-label:
    runs-on: test-ai-lock-doctor.sh
    steps: [{run: echo hi}]
  bare-hosted-image:
    runs-on: windows
    steps: [{run: echo hi}]
  other-workflow-using-drill-label:
    runs-on: [self-hosted, ghost-drill-no-such-runner]
    steps: [{run: echo hi}]
YAML

cat > "$TMP/repo/.github/workflows/ghost-drill.yml" <<YAML
on: workflow_dispatch
jobs:
  hold:
    runs-on: [self-hosted, $DRILL_LABEL]
    steps: [{run: echo hi}]
YAML

echo "== clean fixture (no dead.yml)"
cp "$TMP/repo/.github/workflows/dead.yml" "$TMP/dead-kept.yml"
rm "$TMP/repo/.github/workflows/dead.yml"
node "$TOOL" --offline --dir "$TMP/repo" --config "$TMP/config.json" | grep -q "runner label scan clean"

echo "== dead-label fixture flags unknown labels only"
mv "$TMP/dead-kept.yml" "$TMP/repo/.github/workflows/dead.yml"
set +e
OUT="$(node "$TOOL" --offline --dir "$TMP/repo" --config "$TMP/config.json")"
CODE=$?
set -e
[ "$CODE" -eq 1 ] || { echo "FAIL: expected exit 1 for a dead label, got $CODE" >&2; exit 1; }
EXPECTED="$(printf 'DEAD-LABEL dead.yml: %s\n' blacksmith-4-core-windows workflow_dispatch test-ai-lock-doctor.sh windows "$DRILL_LABEL")"
[ "$(grep '^DEAD-LABEL ' <<< "$OUT")" = "$EXPECTED" ] || {
  echo "FAIL: unexpected dead labels: $OUT" >&2; exit 1; }

echo "== repository workflows are clean with the default directory and real config"
node "$TOOL" --offline | grep -q "runner label scan clean"

echo "== runner separation rejects a PR test job using the sign-in label"
mkdir -p "$TMP/separation/.github/workflows"
cat > "$TMP/separation/.github/workflows/pr-tests.yml" <<'YAML'
on: [pull_request]
jobs:
  test:
    runs-on:
      - self-hosted
      - AI-DEVOPS-AI
    steps: [{run: npm test}]
YAML
check_separation_rejection() {
  local expected="$1"
  shift
  local code=0 out
  out="$(node "$TOOL" --separation --dir "$TMP/separation" "$@")" || code=$?
  if [[ "$code" != 1 ]] || ! grep -Fq "$expected" <<< "$out"; then
    printf 'FAIL: expected runner separation rejection (%s); exit %s\n%s\n' "$expected" "$code" "$out" >&2
    return 1
  fi
}
check_separation_rejection 'runs-on names the sign-in label ai-devops-ai'
rm "$TMP/separation/.github/workflows/pr-tests.yml"

echo "== runner separation rejects a sign-in job using a test label in its fallback"
cat > "$TMP/separation/.github/workflows/ai-review.yml" <<'YAML'
on: [pull_request]
jobs:
  review:
    runs-on: >-
      ${{ fromJSON(inputs.runner_labels || '["self-hosted", "ai-devops-linux"]') }}
    steps: [{run: echo review}]
YAML
check_separation_rejection 'runs-on names the test label ai-devops-linux'
cat >> "$TMP/separation/.github/workflows/ai-review.yml" <<'YAML'
  extra-test:
    runs-on: [self-hosted, ai-devops-ai]
    steps: [{run: npm test}]
YAML
check_separation_rejection 'runs-on names the sign-in label ai-devops-ai'
rm "$TMP/separation/.github/workflows/ai-review.yml"

echo "== runner separation follows configured labels"
cat > "$TMP/separation-config.json" <<'JSON'
{
  "sign_in_label": "custom-sign-in",
  "linux_label": "custom-test",
  "linux_self_hosted": ["self-hosted", "custom-test"]
}
JSON
cat > "$TMP/separation/.github/workflows/review-fixer.yml" <<'YAML'
on: [workflow_call]
jobs:
  fix:
    runs-on: [self-hosted, custom-test, shared-db-linux]
    steps: [{run: echo fix}]
YAML
check_separation_rejection 'runs-on names the test label custom-test' --config "$TMP/separation-config.json"
check_separation_rejection 'runs-on names the test label shared-db-linux' --config "$TMP/separation-config.json"
rm "$TMP/separation/.github/workflows/review-fixer.yml"
cat > "$TMP/separation/.github/workflows/reusable-tests.yaml" <<'YAML'
on: [workflow_call]
jobs:
  test:
    strategy:
      matrix:
        runner: [custom-sign-in]
    runs-on: ${{ matrix.runner }}
    steps: [{run: npm test}]
YAML
check_separation_rejection 'strategy names the sign-in label custom-sign-in' --config "$TMP/separation-config.json"

echo "== runner separation passes on the repository workflows"
node "$TOOL" --separation

echo "== drill is manual-only and pins its group and deliberately dead runner"
DRILL="$(tr -d '\r' < "$ROOT/.github/workflows/ghost-drill.yml")"
TRIGGERS="$(awk '
  /^on:[[:space:]]*$/ { in_on = 1; next }
  in_on && /^[^[:space:]#]/ { exit }
  in_on && /^  [^[:space:]#]/ { print }
' <<< "$DRILL")"
[ "$TRIGGERS" = '  workflow_dispatch:' ]
grep -Fxq '  group: ghost-drill-${{ vars.LANE_EPOCH || '\''0'\'' }}' <<< "$DRILL"
grep -Fxq "    runs-on: [self-hosted, $DRILL_LABEL]" <<< "$DRILL"

echo "== malformed config refuses with exit 2"
set +e
CODE=0
node "$TOOL" --offline --dir "$TMP/repo" --config "$TMP/missing.json" >/dev/null 2>&1 || CODE=$?
set -e
[ "$CODE" -eq 2 ] || { echo "FAIL: expected exit 2 for broken config, got $CODE" >&2; exit 1; }

echo "== live path fixture uses its scoped inventory token and all runner pages"
# Native Windows Node resolves gh.exe instead of extensionless PATH shims.
cat > "$TMP/mock-gh.cjs" <<'JS'
const assert = require('node:assert/strict')
const childProcess = require('node:child_process')
const { syncBuiltinESMExports } = require('node:module')

childProcess.execFileSync = (command, args, { env }) => {
  assert.equal(command, 'gh')
  const prefix = 'repos/popcre/ai-devops'
  const empty = 'repos/u2giants/empty-fixture'
  const other = 'repos/u2giants/other-fixture'
  switch (args.at(-1)) {
    case `${empty}/contents/.github/workflows`:
    case `${empty}/contents`:
      assert.equal(env.GH_TOKEN, 'contents-fixture')
      throw Object.assign(new Error('gh failed'), { stderr: 'gh: Not Found (HTTP 404)' })
    case `${empty}/branches?per_page=1`:
      assert.equal(env.GH_TOKEN, 'contents-fixture')
      switch (env.BRANCH_FIXTURE ?? 'empty') {
        case 'empty':
          return '[]'
        case 'has-branch':
          return '[{"name":"main"}]'
        case 'denied':
          throw Object.assign(new Error('gh failed'), { stderr: 'gh: Not Found (HTTP 404)' })
      }
      break
    case `${prefix}/contents/.github/workflows`:
      assert.equal(env.GH_TOKEN, 'contents-fixture')
      return JSON.stringify([{ type: 'file', name: 'live.yml' }, { type: 'file', name: 'ghost-drill.yml' }])
    case `${other}/contents/.github/workflows`:
      return JSON.stringify([{ type: 'file', name: 'ghost-drill.yml' }])
    case `${prefix}/contents/.github/workflows/ghost-drill.yml`:
    case `${other}/contents/.github/workflows/ghost-drill.yml`:
      return JSON.stringify({
        encoding: 'base64',
        content: Buffer.from('    runs-on: [self-hosted, ghost-drill-no-such-runner]\n').toString('base64'),
      })
    case `${prefix}/contents/.github/workflows/live.yml`:
      assert.equal(env.GH_TOKEN, 'contents-fixture')
      return JSON.stringify({
        encoding: 'base64',
        content: Buffer.from('    runs-on: custom-fixture\n').toString('base64'),
      })
    case `${other}/actions/runners?per_page=100`:
      assert.equal(env.GH_TOKEN, 'contents-fixture')
      return JSON.stringify([{ runners: [] }])
    case `${prefix}/actions/runners?per_page=100`:
      assert.equal(env.GH_TOKEN, 'inventory-fixture')
      assert.deepEqual(args.slice(0, -1), ['api', '--paginate', '--slurp'])
      switch (env.INVENTORY_FIXTURE ?? 'live') {
        case 'live':
          return JSON.stringify([{ runners: [] }, { runners: [{ labels: [{ name: 'CUSTOM-fixture' }] }] }])
        case 'empty':
          return JSON.stringify([{ runners: [] }])
        case 'denied':
          throw Object.assign(new Error('gh failed'), { stderr: 'gh: Resource not accessible (HTTP 403)' })
      }
      break
  }
  throw new Error('unexpected gh request')
}
syncBuiltinESMExports()
JS
scan_fixture() {
  GH_TOKEN=contents-fixture RUNNER_POOL_READ_TOKEN=inventory-fixture \
    node --require "$TMP/mock-gh.cjs" "$TOOL" --repos "${1:-popcre/ai-devops}"
}
scan_fixture | grep -q "runner label scan clean"
CODE=0
OUT="$(INVENTORY_FIXTURE=empty scan_fixture)" || CODE=$?
[ "$CODE" -eq 1 ]
grep -qx 'DEAD-LABEL popcre/ai-devops/live.yml: custom-fixture' <<< "$OUT"
CODE=0
OUT="$(scan_fixture u2giants/other-fixture)" || CODE=$?
[ "$CODE" -eq 1 ]
grep -qxF "DEAD-LABEL u2giants/other-fixture/ghost-drill.yml: $DRILL_LABEL" <<< "$OUT"
CODE=0
OUT="$(INVENTORY_FIXTURE=denied scan_fixture)" || CODE=$?
[ "$CODE" -eq 2 ]
grep -qxF 'UNVERIFIED popcre/ai-devops: runner inventory unavailable (GitHub returned HTTP 403)' <<< "$OUT"
if grep -q '^DEAD-LABEL ' <<< "$OUT"; then
  echo "FAIL: unverified label reported dead: $OUT" >&2; exit 1
fi

echo "== only a successful empty branch list proves a repository has no contents"
repos="popcre/ai-devops,u2giants/empty-fixture"
scan_fixture "$repos" | grep -q "runner label scan clean"
CODE=0
OUT="$(BRANCH_FIXTURE=has-branch scan_fixture "$repos")" || CODE=$?
[ "$CODE" -eq 2 ]
grep -q 'UNVERIFIED u2giants/empty-fixture: workflow listing unavailable' <<< "$OUT"
CODE=0
OUT="$(BRANCH_FIXTURE=denied scan_fixture "$repos")" || CODE=$?
[ "$CODE" -eq 2 ]
grep -q 'UNVERIFIED u2giants/empty-fixture: workflow listing unavailable' <<< "$OUT"

echo "PASS test-check-runner-labels"
