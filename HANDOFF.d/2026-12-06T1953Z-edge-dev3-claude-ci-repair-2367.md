---
issue: 2367
status: OPEN
repo: popcre/ai-devops
---

# CI process repair (#2367): remaining proofs that only real events can give

Consolidated 2026-12-06 from three older handoffs (see "Replaces"). Self-contained; no chat context assumed.

## Goal
Finish the CI process repair tracked on https://github.com/popcre/ai-devops/issues/2367 (plan: https://github.com/popcre/ai-devops/blob/main/plan_ci-process-repair.md). All building is done; what remains is observing three real events and recording proof.

## Done when
All three proofs below are recorded on #2367 and their boxes are ticked, then #2367 can close. No phase is reopened.

## Current verified state (re-checked 2026-12-06 from GitHub; #2367 OPEN, last updated 2026-12-03)
- All six phase boxes on #2367 are ticked with live proof, except "Phase 3 live proof" which stays open for a real ghost-run incident (comment 2026-12-03 03:30 UTC says Phase 3 stays open; 2026-12-03 14:49 UTC lane watchdog green after shared-db#7454; GitHub Support purge ticket filed, cleanup on https://github.com/popcre/shared-db/issues/7438, which is CLOSED).
- Merged: ai-devops #3023 #3061 #3064 #3066 #3067 #3070 #3072 #3093 #3101 #3102; shared-db #7425 #7436 #7454 #7455.
- Ghost-run escape drill (practice) done 2026-12-03: repo variable `LANE_EPOCH` on popcre/ai-devops bumped 0 -> 1 on purpose. DO NOT reset it. Runbook: https://github.com/popcre/ai-devops/blob/main/docs/ghost-run-escape.md
- Earlier ghost runs 43098438008 and 43098438147 awaited GitHub Support purge (ticket 4997919); the epoch plan PR #2573 is complete.
- No claims or locks are held by any prior session.

## Remaining steps (in order; each waits on a real event, never stage one)
1. 7-day health report: cloud task `trig_014z5Et3tthjZJGnxyrohBpn` runs 2026-12-10 10:00 AM EST. After it runs, read its comment on #2367. Done when `acceptance-2026-12-10.md` is merged and the "7-day health report" box is ticked, or one issue is opened per missed target (do not reopen phases).
2. Real ghost-run incident proof: daily cloud task `trig_01G2rzx3o5R72yheRzTtTm1j` (9:00 AM EST) acts when a `ci-red` issue titled "ghost-run-sweep" opens. When that happens, confirm the escape was recorded on #2367 (ghost ID and held group, setting change if any, fresh run ID/event/target/results; follow the runbook; keep group rotation manual; preserve legitimate runs; a zero-job record alone is not proof of blockage). Done when the "live proof - next confirmed ghost-run blockage" box is ticked.
3. Phase 2 real retry proof: when a shared-db promotion fails before any database write, check it retried and was not parked; add a note on #2367. Production stays read-only; never stage a failure.

## Traps and learnings
- GitHub refuses to cancel/delete ghost runs (409/403); escaping to a new lane via `LANE_EPOCH` is what clears them. A manual dispatch cannot prove a PR or queue check recovered; a fresh commit on the same PR can reuse the held group.
- Never count transcript segments by the subject "billing lock" (false label).
- Shared-db reaches production only through its automatic promotion workflow. Only checks that prevent production-data damage or secret leaks may block a merge (owner ruling 2026-10-30). Never paste transcript text into GitHub. Do not poll PRs in loops; use `bin/ai-pr-wait`.
- A routine green check does not close a proof item.

## Replaces (source handoffs)
- 2026-12-03T1825Z-edge-dev3-claude-close-nested-ci-repair.md (CURRENT; basis of this file)
- 2026-11-20T0124Z-edge-dev3-codex-ghost-run-live-proof.md (same proof as step 2)
- 2026-11-16T2041Z-edge-dev3-claude-ghost-run-epoch-plan.md (marked CLOSED; finished)

## Windows notes
No step uses Linux-only paths or tools. The two cloud tasks run in the Claude cloud scheduler, not on the machine. Use `gh` signed in as u2giants. `bin/ai-pr-wait` runs under Git Bash on Windows.

## Next-session prompt
```text
Repo: popcre/ai-devops (clone to C:\repos\ai-devops, work in a fresh worktree). Read this handoff first from the repo's HANDOFF.d on GitHub: HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-ci-repair-2367.md (if that file is not on the default branch yet, read HANDOFF.d/2026-12-03T1825Z-edge-dev3-claude-close-nested-ci-repair.md). Issue: https://github.com/popcre/ai-devops/issues/2367. First action: read #2367's latest comments; if today is on or after 2026-12-10, read the 7-day health report comment and finish step 1; then check for a "ghost-run-sweep" ci-red issue and any pre-write shared-db promotion failure. Do not stage incidents, do not reset LANE_EPOCH, do not reopen phases.
```
