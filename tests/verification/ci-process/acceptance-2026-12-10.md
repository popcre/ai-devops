# CI process repair — 6.1 acceptance measurement (2026-12-10)

Owner issue: [popcre/ai-devops#2367](https://github.com/popcre/ai-devops/issues/2367).
Plan: [`plan_ci-process-repair.md`](../../../plan_ci-process-repair.md), section 13.
Window requested: 2026-12-03 to 2026-12-10. Method: same workflow-run listing as
[the baseline](baseline-2026-11-04.md), read-only, spaced calls.

**Window caveat.** The API returned its 1,000-run cap for both repositories. For
ai-devops the 1,000 runs cover 2026-12-05 02:11Z to 2026-12-10 11:45Z (about 5.4
days), not the full seven. Counts below are sample observations for the runs returned, not full-week totals. The shared-db listing also hit the cap and its start time was not recorded.

## Verdict

**1 of 10 targets measured as PASS (sample only), 5 FAIL, 4 NOT MEASURED.** The box in #2367 stays unticked.

| # | Measure | Target | Measured | Result |
|---|---|---|---|---|
| 1 | ai-devops merge-queue `verify` runs green | ≥90% | 8 of 111 completed merge_group runs green (7.2%) | FAIL |
| 2 | Merged PRs with a failed check | <10%, each owned | 6 of 20 most recent merged PRs (30%) had a failed check on their head | FAIL |
| 3 | `review-fixer` share of ai-devops runs | <15% | 221 of 1,000 (22.1%) | FAIL |
| 4 | Open fixer PRs older than 48h, shared-db | 0 | 1 open "Fix review finding" PR, older than 48h | FAIL |
| 5 | Advisory logs saying REFUSED on merged change | 0 | not sampled this run | NOT MEASURED |
| 6 | Merged migration not live after 24h, no owner | 0 | Migration Ledger Drift 14 of 14 green; no drift report | PASS |
| 7 | Good production apply marked red | 0 | 6 Shared Supabase Migrations failures in window; logs not read to classify | NOT MEASURED |
| 8 | shared-db workflow count | <35 | 60 workflow files on main | FAIL |
| 9 | "Blocked" with reason unnamed, ten waits | 0 | not sampled this run | NOT MEASURED |
| 10 | Live version mismatch unnoticed | detected in deploy run | deploy-proof runs live in app repos, not read this run | NOT MEASURED |

## Detail

- Target 1 (ai-devops, `verify`): merge_group 103 failure, 8 success; pull_request 50 success, 73 failure, 12 cancelled.
- Target 2: the 20 most recently merged PRs (merged 2026-12-03 or later, newest first); only failed check runs on each PR head commit counted, not merge-group runs, so this is not directly comparable with 2026-11-14. Failed checks were `verification-report` plus `linux-offline` / `windows-offline` shards, on PRs #3375, #3371, #3366, #3364, #3341, #3348. Whether each has an owned issue was not checked.
- Target 3: ai-devops workflow mix in the capped sample: verify 261, Hold limits (advisory) 245, review-fixer 221, Documentation health 122, ai-review 116.
- Target 4: shared-db open "Fix review finding" PRs: 1 (baseline 19). 22 open `review-finding` issues remain.
- Target 6: shared-db Shared Supabase Migrations 29 success, 6 failure; promotion trigger 35 success, 43 skipped.
- Target 8: baseline 52, 2026-11-14 56, now 60.

## Follow-ups

Issues per missed target: 1 = ai-devops#3382, 2 = ai-devops#3383, 3 = ai-devops#3384, 4 = shared-db#7596, 8 = shared-db#7597. Step 0.1 (target 4) is reopened by #7596. Targets 5, 7, 9, 10 need a sampled read in a session with deploy and log access.
