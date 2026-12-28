#!/usr/bin/env node
// Step 3.5 (plan_ci-process-repair.md, #2367): compare each repo's live
// required-check list with the one list the 2026-10-30 ruling allows, on a
// schedule, so a silent reversal is detected within a day and reported
// through the ci-red route (findings fail this advisory job; the
// scheduled-failure reporter opens the owned issue).
//
// The 2026-10-30 incident: a session reverted shared-db's required list and
// it had to be reapplied by hand, silently. This check makes the reversal a
// named alarm instead.
//
// RESTORE: `--apply` writes the expected contexts back into the named
// ruleset, and ONLY the expected contexts. It is for a local session or the
// watchdog duty pool holding an administration token; the workflow itself
// runs compare-only (its token cannot write rulesets).
//
// REPOSITORY SETTINGS: `--secret-protection` (or `--repo-settings`) compares
// secret scanning, push protection and fork-PR approvals (#3981, #3984).
// Only an administrator's login can read them, so bin/ai-secret-protection-watch
// runs this from the watchdog duty pool, not the workflow.
//
// Exit codes: 0 clean; 1 differences named; 2 the check broke.
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { join, dirname } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..', '..')
const EXPECTED_PATH = join(ROOT, 'config', 'required-checks-expected.json')

function gh(args, input) {
  return execFileSync('gh', args, { encoding: 'utf8', input, stdio: [input === undefined ? 'ignore' : 'pipe', 'pipe', 'pipe'] })
}

export function loadExpected(path = EXPECTED_PATH) {
  const config = JSON.parse(readFileSync(path, 'utf8'))
  if (config.schema_version !== 1 || !config.repos) throw new Error('expected-lists config is malformed')
  for (const [repo, row] of Object.entries(config.repos)) {
    if (!row.ruleset_name || !Array.isArray(row.required_contexts)) {
      throw new Error(`expected-lists entry for ${repo} is malformed`)
    }
  }
  return config.repos
}

export function compareRepo(repo, expected, rulesets) {
  const ruleset = (rulesets ?? []).find((row) => row.name === expected.ruleset_name)
  if (!ruleset) return { repo, missing_ruleset: true, differences: [`ruleset "${expected.ruleset_name}" not found`] }
  const contexts = []
  for (const rule of ruleset.rules ?? []) {
    if (rule.type !== 'required_status_checks') continue
    for (const entry of rule.parameters?.required_status_checks ?? []) contexts.push(entry.context)
  }
  const live = [...new Set(contexts)].sort()
  const wanted = [...new Set(expected.required_contexts)].sort()
  const differences = []
  for (const context of wanted) if (!live.includes(context)) differences.push(`missing required check: ${context}`)
  for (const context of live) if (!wanted.includes(context)) differences.push(`required check beyond the ruling's list: ${context}`)
  return { repo, ruleset_id: ruleset.id, live, differences }
}

function liveRulesets(repo) {
  // The list endpoint omits rule bodies; resolve each named ruleset in full.
  const listed = JSON.parse(gh(['api', `repos/${repo}/rulesets`]))
  return listed.map((row) => JSON.parse(gh(['api', `repos/${repo}/rulesets/${row.id}`])))
}

// `repository` is the body of GET /repos/{repo}. GitHub leaves
// security_and_analysis out when the login may not see it, so a missing field
// is a finding, never a pass.
export function compareSecretProtection(repo, repository) {
  const settings = {}
  const differences = []
  for (const name of ['secret_scanning', 'secret_scanning_push_protection']) {
    settings[name] = repository?.security_and_analysis?.[name]?.status ?? 'not visible to this login'
    if (settings[name] !== 'enabled') differences.push(`${name} is ${settings[name]}`)
  }
  return { repo, settings, differences }
}

export function compareForkApproval(repo, policy) {
  const actual = policy?.approval_policy || 'not visible to this login'
  const differences = actual === 'all_external_contributors' ? [] : [`fork_pr_contributor_approval is ${actual}`]
  return { repo, approval_policy: actual, differences }
}

function checkRepoSettings(repos) {
  let drift = false
  for (const repo of repos) {
    const report = compareSecretProtection(repo, JSON.parse(gh(['api', `repos/${repo}`])))
    for (const [name, status] of Object.entries(report.settings)) console.log(`${repo}: ${name} ${status}`)
    for (const difference of report.differences) console.log(`SECRET-PROTECTION-OFF ${repo}: ${difference}`)
    const fork = compareForkApproval(repo, JSON.parse(gh(['api', `repos/${repo}/actions/permissions/fork-pr-contributor-approval`])))
    console.log(`${repo}: fork_pr_contributor_approval ${fork.approval_policy}`)
    for (const difference of fork.differences) console.log(`FORK-APPROVAL-WEAK ${repo}: ${difference}`)
    if (report.differences.length || fork.differences.length) drift = true
  }
  if (drift) return 1
  console.log('secret protection is on and fork-PR approval covers all external contributors')
  return 0
}

export function main(argv) {
  let expected
  try {
    expected = loadExpected(argv.includes('--expected') ? argv[argv.indexOf('--expected') + 1] : EXPECTED_PATH)
  } catch (error) {
    console.error(`REFUSED: ${error.message}`)
    return 2
  }
  if (argv.includes('--secret-protection') || argv.includes('--repo-settings')) {
    try {
      return checkRepoSettings(Object.keys(expected))
    } catch (error) {
      console.error(`REFUSED: repository settings read broke: ${String(error.message).slice(0, 200)}`)
      return 2
    }
  }
  const apply = argv.includes('--apply')
  const reports = []
  try {
    for (const [repo, row] of Object.entries(expected)) {
      reports.push(compareRepo(repo, row, liveRulesets(repo)))
    }
  } catch (error) {
    console.error(`REFUSED: live ruleset read broke: ${String(error.message).slice(0, 200)}`)
    return 2
  }
  let bad = 0
  for (const report of reports) {
    if (report.differences.length === 0) {
      console.log(`${report.repo}: required list matches the 2026-10-30 ruling (${report.live.length} check${report.live.length === 1 ? '' : 's'})`)
      continue
    }
    bad += 1
    for (const difference of report.differences) console.log(`REQUIRED-LIST-DRIFT ${report.repo}: ${difference}`)
    if (apply && !report.missing_ruleset) {
      try {
        // Write back exactly the expected contexts. The integration_id on each
        // existing entry is preserved where the context matches; new entries go
        // in without one (GitHub accepts a bare context).
        const ruleset = JSON.parse(gh(['api', `repos/${report.repo}/rulesets/${report.ruleset_id}`]))
        const kept = new Map()
        for (const rule of ruleset.rules ?? []) {
          if (rule.type !== 'required_status_checks') continue
          for (const entry of rule.parameters?.required_status_checks ?? []) kept.set(entry.context, entry.integration_id)
        }
        const wanted = expected[report.repo].required_contexts
        // Only the fields the update API accepts, never the whole GET response.
        const { name, target, enforcement, bypass_actors, conditions, rules } = ruleset
        const updated = JSON.parse(JSON.stringify({ name, target, enforcement, bypass_actors, conditions, rules }))
        if (!updated.rules?.some((rule) => rule.type === 'required_status_checks')) {
          throw new Error('the ruleset has no required-checks rule to restore; add it back by hand')
        }
        for (const rule of updated.rules) {
          if (rule.type !== 'required_status_checks') continue
          rule.parameters.required_status_checks = wanted.map((context) => (
            kept.has(context) ? { context, integration_id: kept.get(context) } : { context }
          ))
        }
        gh(['api', '-X', 'PUT', `repos/${report.repo}/rulesets/${report.ruleset_id}`, '--input', '-'], JSON.stringify(updated))
        console.log(`RESTORED ${report.repo} to exactly the ruling's list (${wanted.length} checks)`)
      } catch (error) {
        console.error(`REFUSED: restore of ${report.repo} broke: ${String(error.message).slice(0, 200)}`)
        return 2
      }
    }
  }
  if (bad > 0) return 1
  console.log('required-list compare clean')
  return 0
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  process.exit(main(process.argv.slice(2)))
}
