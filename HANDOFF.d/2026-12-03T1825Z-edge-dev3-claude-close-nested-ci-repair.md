---
issue: 2367
status: OPEN
owner: claude/close-nested-ci-repair
---

# CI process repair (#2367): three proofs that only time can give

## 0. Business decisions only the owner can make

None. Albert approved the repair work on 2026-12-02 ("Yes, start now"). All the building is done. What is left is waiting for real events and checking the results.

## 1. What this application is

[`popcre/ai-devops`](https://github.com/popcre/ai-devops) is Albert's public toolkit for AI coding sessions. This work also covered [`popcre/shared-db`](https://github.com/popcre/shared-db), which holds the shared database structure: its merge queue, its checks, and the automatic promotion of database changes to production.

## 2. What we set out to do, and why

On 2026-12-02 Albert asked whether CI/CD, promotion, the merge queue and the shared-db setup were configured optimally. They were not. The 29-step [repair plan](https://github.com/popcre/ai-devops/blob/main/plan_ci-process-repair.md) from 2026-11-04 had never been started. Two nested sessions then carried it out.

## 3. Current state — what is true right now (verified 2026-12-03 1:20 PM EST)

- All six phase boxes on [#2367](https://github.com/popcre/ai-devops/issues/2367) are ticked, each with live proof in the issue comments.
- Merged in ai-devops: #3023, #3061, #3064, #3066, #3067, #3070, #3072, #3093, #3101, #3102.
- Merged in shared-db: #7425, #7436, #7454, #7455.
- What the merged fixes do:
  - review findings are now fixed forward automatically;
  - a promotion failure that happened before any database write now retries instead of being parked;
  - every red check now opens or updates a `ci-red` issue, so someone owns it;
  - the ColdLion order import works again.
- [shared-db#7438](https://github.com/popcre/shared-db/issues/7438) (the stuck "ghost" run) is closed. The watchdog went green on 2026-12-03 (run 47131008420).
- The repo variable `LANE_EPOCH` on popcre/ai-devops was left at 1 on purpose after the drill. Do not reset it.
- Neither session holds any claims or locks.
- Three proofs are still open (section 6).

## 4. Everything we tried that did NOT work

- Asking GitHub to cancel or delete the ghost run: it refused both (409 and 403). Escaping to a new lane (the `LANE_EPOCH` runbook, [docs/ghost-run-escape.md](https://github.com/popcre/ai-devops/blob/main/docs/ghost-run-escape.md)) is what cleared it.
- Counting transcript segments by the subject "billing lock": that label is false, because the summariser copied it from its own example. Never count by it.

## 5. Root causes and key findings

All of these are in the [plan's](https://github.com/popcre/ai-devops/blob/main/plan_ci-process-repair.md) STATUS and section 6. The main ones:

- Advisory checks went red with no owner.
- Review findings piled up and held promotions.
- Brief download errors parked changes and forced reissues under new migration names.

## 6. Exact next steps (in order)

1. **7-day health report.** Cloud task `trig_014z5Et3tthjZJGnxyrohBpn` runs 2026-12-10 at 10:00 AM EST.
   - Next action: after it runs, read its comment on #2367.
   - Done when: `acceptance-2026-12-10.md` is merged and the "7-day health report" box is ticked, or one issue is opened per missed target.
2. **Real ghost-run incident proof.** Daily cloud task `trig_01G2rzx3o5R72yheRzTtTm1j` (9:00 AM EST) acts when a `ci-red` issue titled "ghost-run-sweep" opens.
   - Next action: when that happens, check that the escape was recorded on #2367.
   - Done when: the "live proof — next confirmed ghost-run blockage" box is ticked.
   - This waits on a real incident. Do not stage one.
3. **Phase 2 real retry proof.** This waits on a real event: a shared-db promotion failure that happens before any database write.
   - Next action: when one happens, check that it retried and was not parked.
   - Done when: a note is added to #2367.
   - Production stays read-only, so never stage one.

## 7. Constraints and gotchas in force

- Shared-db changes go to production only through its automatic promotion workflow.
- Only checks that prevent damage to production data or secret leaks may block a merge (owner ruling 2026-10-30).
- Never paste transcript text into GitHub.
- Do not poll pull requests in loops; use `bin/ai-pr-wait`.

## 8. Access and environment

Work was done on edge-dev3 with `gh` signed in as u2giants. The cloud tasks above run in the Claude cloud scheduler.

## 9. Open questions and risks

If the 7-day report misses a target, the next session opens one issue per miss. It does not reopen the phases.
