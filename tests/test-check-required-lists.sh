#!/usr/bin/env bash
# Step 3.5 (plan_ci-process-repair.md, #2367): the required-list compare must
# flag a reversed or extended list and pass the ruling's exact list. Fixtures
# only -- no network, no ruleset writes.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
TOOL="$ROOT/tools/ci/check-required-lists.mjs"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/expected.json" <<'JSON'
{
  "schema_version": 1,
  "repos": {
    "scratch/test": {
      "ruleset_name": "main merge queue",
      "required_contexts": ["verification-closure"]
    }
  }
}
JSON

# A live shape as the single-ruleset GET returns it: the ruling's list.
cat > "$TMP/matching-ruleset.json" <<'JSON'
[{ "id": 1, "name": "main merge queue", "rules": [
  { "type": "merge_queue", "parameters": {} },
  { "type": "required_status_checks", "parameters": { "required_status_checks": [
    { "context": "verification-closure", "integration_id": 15368 }
  ] } }
] }]
JSON

# The 2026-10-30 reversal shape: the required list replaced wholesale.
cat > "$TMP/reversed-ruleset.json" <<'JSON'
[{ "id": 1, "name": "main merge queue", "rules": [
  { "type": "merge_queue", "parameters": {} },
  { "type": "required_status_checks", "parameters": { "required_status_checks": [
    { "context": "someone-added-a-required-review", "integration_id": 15368 }
  ] } }
] }]
JSON

run_compare() {
  local ruleset="$1"
  node --input-type=module - "$TOOL" "$TMP/expected.json" "$ruleset" <<'NODE'
import { pathToFileURL } from 'node:url'
import { readFileSync } from 'node:fs'
const { compareRepo, loadExpected } = await import(pathToFileURL(process.argv[2]).href)
const expected = loadExpected(process.argv[3])
const rulesets = JSON.parse(readFileSync(process.argv[4], 'utf8'))
const report = compareRepo('scratch/test', expected['scratch/test'], rulesets)
console.log(report.differences.join('\n') || 'clean')
process.exitCode = report.differences.length ? 1 : 0
NODE
}

echo "== the ruling's exact list passes"
OUT="$(run_compare "$TMP/matching-ruleset.json")" && [ "$OUT" = "clean" ]

echo "== a reversed list names the missing check"
set +e
OUT="$(run_compare "$TMP/reversed-ruleset.json")"; CODE=$?
set -e
[ "$CODE" -eq 1 ] || { echo "FAIL: expected drift exit 1, got $CODE ($OUT)" >&2; exit 1; }
echo "$OUT" | grep -q "missing required check: verification-closure" || { echo "FAIL: missing check not named: $OUT" >&2; exit 1; }
echo "$OUT" | grep -q "required check beyond the ruling's list: someone-added-a-required-review" || { echo "FAIL: extra check not named: $OUT" >&2; exit 1; }

echo "== a missing ruleset is named, not silent"
set +e
OUT="$(node --input-type=module - "$TOOL" "$TMP/expected.json" <<'NODE'
import { pathToFileURL } from 'node:url'
const { compareRepo, loadExpected } = await import(pathToFileURL(process.argv[2]).href)
const expected = loadExpected(process.argv[3])
const report = compareRepo('scratch/test', expected['scratch/test'], [])
console.log(report.differences.join('\n'))
process.exitCode = report.differences.length ? 1 : 0
NODE
)"; CODE=$?
set -e
[ "$CODE" -eq 1 ] || { echo "FAIL: expected drift exit 1, got $CODE" >&2; exit 1; }
echo "$OUT" | grep -q 'ruleset "main merge queue" not found' || { echo "FAIL: missing ruleset not named: $OUT" >&2; exit 1; }

echo "== compare and restore against a simulated GitHub API"
printf '%s\n' '{"schema_version":1,"repos":{"scratch/test":{"ruleset_name":"main"}}}' > "$TMP/malformed.json"
node --input-type=module - "$TOOL" "$TMP" <<'NODE'
import assert from 'node:assert/strict'
import childProcess from 'node:child_process'
import { syncBuiltinESMExports } from 'node:module'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'

const dir = process.argv[3]
process.env.TMPDIR = process.env.TEMP = process.env.TMP = dir
const [live] = JSON.parse(readFileSync(join(dir, 'matching-ruleset.json'), 'utf8'))
const endpoint = 'repos/scratch/test/rulesets'
const writes = []
let refuseWrite = false
Object.assign(live, { target: 'branch', enforcement: 'active', bypass_actors: [], conditions: { ref_name: {} } })
const writable = structuredClone(live)
delete writable.id
Object.assign(live, { node_id: 'x', created_at: 'x', updated_at: 'x', source: 'x', _links: {}, current_user_can_bypass: 'always' })
childProcess.execFileSync = (command, args, options) => {
  assert.equal(command, 'gh')
  if (args[1] === endpoint) return '[{"id":1}]'
  if (args[1] === endpoint + '/1') return JSON.stringify(live)
  assert.deepEqual(args, ['api', '-X', 'PUT', endpoint + '/1', '--input', '-'])
  if (refuseWrite) throw new Error('HTTP 422')
  writes.push(JSON.parse(options.input))
  return '{}'
}
syncBuiltinESMExports()
const { main } = await import(pathToFileURL(process.argv[2]).href)
const args = ['--expected', join(dir, 'expected.json')]
assert.equal(main(['--expected', join(dir, 'malformed.json')]), 2)
assert.equal(main(args), 0)
const checks = live.rules[1].parameters.required_status_checks
checks.push({ context: 'extra' })
assert.equal(main(args), 1)
assert.equal(writes.length, 0)
assert.equal(main([...args, '--apply']), 1)
assert.equal(writes.length, 1)
checks.pop()
assert.deepEqual(writes[0], writable) // writable fields only (#2428)
checks.push({ context: 'extra' })
refuseWrite = true
assert.equal(main([...args, '--apply']), 2) // a refused write is reported, not thrown
refuseWrite = false
live.rules.pop()
assert.equal(main([...args, '--apply']), 2) // a deleted rule is never called restored (#4066)
assert.equal(writes.length, 1)
NODE

echo "== the workflow reports failures and successes to the owned alarm (#3985)"
WORKFLOW="$ROOT/.github/workflows/required-list-drift.yml"
REPORT="$(sed -n '/^  report:/,$p' "$WORKFLOW")"
for want in 'needs: compare' 'if: always()' 'issues: write' 'RESULT: ${{ needs.compare.result }}' \
  'report-scheduled-failure.sh' '--per-test --no-pr --results "required-list-drift=$RESULT"'; do
  grep -qF -- "$want" <<< "$REPORT" || { echo "FAIL: report job lacks: $want" >&2; exit 1; }
done
[ "$(grep -c 'issues: write' "$WORKFLOW")" -eq 1 ] || { echo "FAIL: issues: write belongs to the report job only" >&2; exit 1; }
grep -qF 'check-required-lists.mjs 2>&1 | tee "$GITHUB_STEP_SUMMARY"' "$WORKFLOW" ||
  { echo "FAIL: a refused read is not named in the run summary" >&2; exit 1; }

echo "== secret protection: on passes; off or hidden is named (#3981)"
secret_compare() {
  node --input-type=module - "$TOOL" "$1" <<'NODE'
import { pathToFileURL } from 'node:url'
const { compareSecretProtection } = await import(pathToFileURL(process.argv[2]).href)
const report = compareSecretProtection('scratch/test', JSON.parse(process.argv[3]))
console.log(report.differences.join('\n') || 'clean')
process.exitCode = report.differences.length ? 1 : 0
NODE
}
expect_secret() { # exit, output, repository body
  local code=0 out
  out="$(secret_compare "$3")" || code=$?
  { [ "$code" -eq "$1" ] && [ "$out" = "$2" ]; } ||
    { echo "FAIL: expected exit $1 '$2', got $code '$out'" >&2; exit 1; }
}
expect_secret 0 clean '{"security_and_analysis":{"secret_scanning":{"status":"enabled"},"secret_scanning_push_protection":{"status":"enabled"}}}'
expect_secret 1 'secret_scanning is disabled' '{"security_and_analysis":{"secret_scanning":{"status":"disabled"},"secret_scanning_push_protection":{"status":"enabled"}}}'
expect_secret 1 'secret_scanning_push_protection is disabled' '{"security_and_analysis":{"secret_scanning":{"status":"enabled"},"secret_scanning_push_protection":{"status":"disabled"}}}'
expect_secret 1 $'secret_scanning is not visible to this login\nsecret_scanning_push_protection is not visible to this login' '{"name":"test"}'

echo "== fork-PR approval and secret protection share the settings reader (#3984)"
node --input-type=module - "$TOOL" <<'NODE'
import assert from 'node:assert/strict'
import childProcess from 'node:child_process'
import { syncBuiltinESMExports } from 'node:module'
import { pathToFileURL } from 'node:url'

const repos = ['popcre/ai-devops', 'popcre/shared-db']
const enabled = { status: 'enabled' }
const weaker = ['first_time_contributors', 'first_time_contributors_new_to_github']
let policy
let requests
childProcess.execFileSync = (command, [verb, endpoint]) => {
  assert.equal(command, 'gh')
  assert.equal(verb, 'api')
  requests.push(endpoint)
  if (repos.some(repo => endpoint === `repos/${repo}`)) {
    return JSON.stringify({ security_and_analysis: { secret_scanning: enabled, secret_scanning_push_protection: enabled } })
  }
  assert.ok(repos.some(repo => endpoint === `repos/${repo}/actions/permissions/fork-pr-contributor-approval`))
  if (policy instanceof Error) throw policy
  return JSON.stringify(policy)
}
syncBuiltinESMExports()
const { compareForkApproval, main } = await import(pathToFileURL(process.argv[2]).href)
const repo = repos[0]
const required = 'all_external_contributors'
assert.deepEqual(compareForkApproval(repo, { approval_policy: required }), {
  repo, approval_policy: required, differences: []
})
for (const actual of [...weaker, 'not visible to this login']) {
  const body = weaker.includes(actual) ? { approval_policy: actual } : {}
  assert.deepEqual(compareForkApproval(repo, body), {
    repo, approval_policy: actual, differences: [`fork_pr_contributor_approval is ${actual}`]
  })
}

const log = console.log
const error = console.error
let lines
console.log = console.error = line => lines.push(line)
function check(body, rc, expected, option = '--secret-protection') {
  policy = body
  lines = []
  requests = []
  assert.equal(main([option]), rc, lines.join('\n'))
  assert.ok(lines.some(line => line.includes(expected)), lines.join('\n'))
  const endpoints = repos.flatMap(repo => [`repos/${repo}`, `repos/${repo}/actions/permissions/fork-pr-contributor-approval`])
  assert.deepEqual(requests, rc === 2 ? endpoints.slice(0, 2) : endpoints)
  assert.ok(lines.includes(`${repo}: secret_scanning enabled`))
  assert.ok(lines.includes(`${repo}: secret_scanning_push_protection enabled`))
}
check({ approval_policy: required }, 0, `fork_pr_contributor_approval ${required}`)
check({ approval_policy: required }, 0, `fork_pr_contributor_approval ${required}`, '--repo-settings')
for (const actual of weaker) check({ approval_policy: actual }, 1, `FORK-APPROVAL-WEAK ${repo}: fork_pr_contributor_approval is ${actual}`)
check({}, 1, `FORK-APPROVAL-WEAK ${repo}: fork_pr_contributor_approval is not visible to this login`)
check(new Error('HTTP 403'), 2, 'REFUSED: repository settings read broke: HTTP 403')
console.log = log
console.error = error
console.log('PASS weaker_fork_policy_fails; hidden and unreadable policies fail closed')
NODE

echo "== the duty-pool tick reports the verdict it got"
WATCH="$ROOT/bin/ai-secret-protection-watch"
printf '#!/usr/bin/env bash\nexit "${CLAIM_RC:-0}"\n' > "$TMP/claim"
printf '#!/usr/bin/env bash\necho x >> "$CHECK_LOG"\nexit "$CHECK_RC"\n' > "$TMP/check"
printf 'printf "%%s\\n" "$*" >> "$REPORT_LOG"\nexit "${REPORT_RC:-0}"\n' > "$TMP/report"
chmod +x "$TMP/claim" "$TMP/check"
export AI_LOCAL_WATCH_BIN="$TMP/claim" AI_SECRET_WATCH_NODE="$TMP/check" AI_SECRET_WATCH_REPORT="$TMP/report"
export CHECK_LOG="$TMP/check.log" REPORT_LOG="$TMP/report.log"
expect_tick() { # claim exit, check exit, report exit, wanted exit, wanted result or none, wanted checks
  local code=0
  : > "$CHECK_LOG"; : > "$REPORT_LOG"
  CLAIM_RC="$1" CHECK_RC="$2" REPORT_RC="$3" bash "$WATCH" tick >/dev/null 2>&1 || code=$?
  [ "$code" -eq "$4" ] || { echo "FAIL: tick exit $code, expected $4" >&2; exit 1; }
  if [ "$5" = none ]; then
    [ ! -s "$REPORT_LOG" ] || { echo "FAIL: tick reported without the claim" >&2; exit 1; }
  else
    grep -qF -- "--per-test --no-pr --results secret-protection-setting=$5" "$REPORT_LOG" ||
      { echo "FAIL: tick reported '$(cat "$REPORT_LOG")', expected $5" >&2; exit 1; }
  fi
  [ "$(wc -l < "$CHECK_LOG")" -eq "$6" ] || { echo "FAIL: expected $6 checks" >&2; exit 1; }
}
expect_tick 0 0 0 0 success 1
expect_tick 0 1 0 1 failure 1
expect_tick 0 2 0 2 failure 3
expect_tick 0 0 1 2 success 1
expect_tick 3 1 0 3 none 0
jq -e '.tools["secret-protection-watch"] | .command == "ai-secret-protection-watch" and .tick_minutes <= 1440' \
  "$ROOT/config/local-watch.json" >/dev/null || { echo "FAIL: the duty pool does not run the watch" >&2; exit 1; }

echo "PASS test-check-required-lists"
