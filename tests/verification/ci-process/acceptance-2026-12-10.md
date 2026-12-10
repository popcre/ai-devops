# CI process repair — 6.1 acceptance measurement (2026-12-10)

Owner issue: [popcre/ai-devops#2367](https://github.com/popcre/ai-devops/issues/2367).
Plan: [`plan_ci-process-repair.md`](../../../plan_ci-process-repair.md), section 13.
Window requested: 2026-12-03 to 2026-12-10. Method: same workflow-run listing as
[the baseline](baseline-2026-11-04.md), read-only, spaced calls.

**Window caveat (first pass).** The API returned its 1,000-run cap for both repositories. For
ai-devops the 1,000 runs cover 2026-12-05 02:11Z to 2026-12-10 11:45Z (about 5.4
days). The shared-db sample's start time was not recorded. Neither listing
establishes seven-day coverage. The completion pass below re-counts every target over the full window with per-workflow date filters.

## Verdict

**3 passes, 7 misses** after the completion pass of 2026-12-10, 2:00 PM EST (below).
Every miss has its own issue. The box in #2367 stays unticked.

| # | Measure | Target | Measured (full window 2026-12-03 05:00Z to 2026-12-10 05:00Z) | Result | Owner |
|---|---|---|---|---|---|
| 1 | ai-devops merge-queue `verify` runs green | ≥90% | 28 of 128 merge_group runs green (21.9%) | FAIL | #3382 |
| 2 | Merged PRs with a failed check | <10%, each owned | 82 of 127 merged PRs had a failed check run on their head (64.6%) | FAIL | #3383 |
| 3 | `review-fixer` share of ai-devops runs | <15% | 260 of 1,167 runs (22.3%) | FAIL | #3384 |
| 4 | Open fixer PRs older than 48h, shared-db | 0 | 1 open "Fix review finding" PR older than 48h | FAIL | popcre/shared-db#7596 |
| 5 | Advisory logs saying REFUSED on merged change | 0 | 3: the advisory Merge Queue Gate printed `::error::REFUSED: merges are paused for a production run` while waiting out a freeze, then passed; #7520, #7501, #7445 merged. Scan of 913 PR/merge-group logs; other REFUSED lines were test output or the required `SQL migration guards` gate | FAIL | popcre/shared-db#7604 |
| 6 | Merged migration not live after 24h, no owner | 0 | Migration Ledger Drift 67 of 68 green; the one red (47162604191) was "ledger could not be verified", not drift. 14 drift alarms opened; 13 closed within 15 hours, #7595 was 3 hours old at window end | PASS | — |
| 7 | Good production apply marked red | 0 | 1: run 47039930890 (PR #7423) applied, then post-apply catalog verification failed on a migration with behavioral assertions only | FAIL | popcre/shared-db#7602 |
| 8 | shared-db workflow count | <35 | 60 workflow files on main | FAIL | popcre/shared-db#7597 |
| 9 | "Blocked" with reason unnamed, ten waits | 0 | 10 of 10 sampled stops named their reason (ai-devops #3103, #3203, #3303; shared-db #7438, #7475, #7496 via #5602, #4710, #7563; waits on ai-devops #3334 and shared-db #7565) | PASS | — |
| 10 | Live version mismatch unnoticed | detected in deploy run | Every deploy run checks the live version and self-tests a stale one: poppim-web 61 of 61, popcrm-web 61 of 61 completed deploys green; popdam3 and synology-monitor latest publish runs carry the same two steps, green | PASS | — |

## Detail

- Counts use per-workflow listings with a date filter, so the 1,000-run cap of the first pass does not apply.
- Target 1: verify merge_group 100 failure, 28 success.
- Target 2: most failures are the `linux-offline` / `windows-offline` shards that went red on nearly every PR after the edge-dev4 move (one ci-red issue per PR).
- Target 7: the other production-lane red, run 47440592976 (PR #7505, 2026-12-04 5:42 PM EST), was refused before any write ("atomic preview apply proof is incomplete"). The automatic trigger re-dispatched it and run 47445813401 applied it at 6:19 PM EST: a real pre-write retry, not parked (Phase 2 proof).
- Target 8: baseline 52, 2026-11-14 56, now 60.

## Follow-ups

One issue per miss, listed in the Owner column. No phase is reopened; each issue carries its own fix.
