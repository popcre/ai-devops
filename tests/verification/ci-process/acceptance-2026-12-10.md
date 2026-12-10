# CI process repair — 6.1 acceptance measurement (2026-12-10)

Owner issue: [popcre/ai-devops#2367](https://github.com/popcre/ai-devops/issues/2367).
Plan: [`plan_ci-process-repair.md`](../../../plan_ci-process-repair.md), section 13.
Window requested: 2026-12-03 to 2026-12-10. Method: same workflow-run listing as
[the baseline](baseline-2026-11-04.md), read-only, spaced calls.

**Window caveat.** The API returned its 1,000-run cap for both repositories. For
ai-devops the 1,000 runs cover 2026-12-05 02:11Z to 2026-12-10 11:45Z (about 5.4
days). The shared-db sample's start time was not recorded. Neither listing
establishes seven-day coverage.

## Verdict

**0 confirmed passes, 2 confirmed misses, 4 sample observations, 4 not measured.**
The box in #2367 stays unticked.

| # | Measure | Target | Measured | Result |
|---|---|---|---|---|
| 1 | ai-devops merge-queue `verify` runs green | ≥90% | 8 of 111 completed merge_group runs green (7.2%) | SAMPLE ONLY |
| 2 | Merged PRs with a failed check | <10%, each owned | 6 of 20 most recent merged PRs (30%) had a failed check on their head | SAMPLE ONLY |
| 3 | `review-fixer` share of ai-devops runs | <15% | 221 of 1,000 (22.1%) | SAMPLE ONLY |
| 4 | Open fixer PRs older than 48h, shared-db | 0 | 1 open "Fix review finding" PR, older than 48h | FAIL |
| 5 | Advisory logs saying REFUSED on merged change | 0 | not sampled this run | NOT MEASURED |
| 6 | Merged migration not live after 24h, no owner | 0 | Migration Ledger Drift 14 of 14 green in the capped sample; no drift report in that sample | SAMPLE ONLY |
| 7 | Good production apply marked red | 0 | 6 Shared Supabase Migrations failures in the capped sample; logs not read to classify | NOT MEASURED |
| 8 | shared-db workflow count | <35 | 60 workflow files on main | FAIL |
| 9 | "Blocked" with reason unnamed, ten waits | 0 | not sampled this run | NOT MEASURED |
| 10 | Live version mismatch unnoticed | detected in deploy run | deploy-proof runs live in app repos, not read this run | NOT MEASURED |

## Detail

- Target 1 (ai-devops, `verify`): merge_group 103 failure, 8 success; pull_request 50 success, 73 failure, 12 cancelled.
- Target 2: failed checks were `verification-report` plus `linux-offline` / `windows-offline` shards, on PRs #3375, #3371, #3366, #3364, #3341, #3348. Whether each has an owned issue was not checked.
- Target 3: ai-devops workflow mix in the capped sample: verify 261, Hold limits (advisory) 245, review-fixer 221, Documentation health 122, ai-review 116.
- Target 4: shared-db open "Fix review finding" PRs: 1 (baseline 19). 22 open `review-finding` issues remain.
- Target 6: shared-db Shared Supabase Migrations 29 success, 6 failure; promotion trigger 35 success, 43 skipped.
- Target 8: baseline 52, 2026-11-14 56, now 60.

## Follow-ups

- Target 4 reopens step 0.1. The confirmed stale shared-db fixer PR is recorded under the [CI process tracker #2367](https://github.com/popcre/ai-devops/issues/2367) in the plan. A dedicated shared-db follow-up issue still needs to be recorded.
- Target 8 reopens step 2.9. The confirmed workflow-count miss is recorded under the [CI process tracker #2367](https://github.com/popcre/ai-devops/issues/2367) in the plan. A dedicated shared-db follow-up issue still needs to be recorded.
- Remeasure targets 1, 2, 3, and 6 for the full window. Targets 5, 7, 9, and 10 need evidence from a session with deploy and log access.
