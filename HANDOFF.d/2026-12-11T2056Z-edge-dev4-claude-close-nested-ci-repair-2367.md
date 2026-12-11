---
issue: 2367
status: OPEN
owner: claude/close-nested-ci-repair-2367
---

# Close-nested handoff — CI process repair (#2367) session tree

Written 2026-12-11 3:56 PM EST on edge-dev4 by the Claude coordinator session
that worked [#2367](https://github.com/popcre/ai-devops/issues/2367) (row 17 of
the edge-dev3 → edge-dev4 restart index). The earlier handoff for this
workstream,
[`2026-12-06T1953Z-edge-dev3-claude-ci-repair-2367.md`](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-ci-repair-2367.md),
belongs to another session and was left untouched; this file supersedes it for
current state.

## 0. Business decisions only the owner can make

None. Nothing in this workstream needs Albert. Already settled (do NOT re-ask):

- 2026-12-11: The Oracle does not need the old `plm."licensingMilestone"` read
  grant; it was revoked on purpose by review fix
  [shared-db#7424](https://github.com/popcre/shared-db/issues/7424) and The
  Oracle reads live milestones from another table.
- 2026-12-10: the order of work agreed with GLM 5.4 (reporter fix, runner
  diagnosis, #7602, #7604, #7596, #7597) — all finished.
- Standing: never stage a ghost-run incident, never reset `LANE_EPOCH`, never
  reopen #2367 phases (coordinator brief).

## 1. What this is

`popcre/ai-devops` is Albert's AI tooling repository (skills, reviewer
wrappers, CI for them). #2367 repairs recurring CI problems found in a
transcript review. The ghost-run sweep
([workflow](https://github.com/popcre/ai-devops/blob/main/.github/workflows/ghost-run-sweep.yml),
[script](https://github.com/popcre/ai-devops/blob/main/tools/ci/ghost-run-sweep.mjs))
finds CI runs stuck forever ("ghost runs") and raises an alarm. CI alarms are
GitHub issues labelled `ci-red`, opened by
[`report-scheduled-failure.sh`](https://github.com/popcre/ai-devops/blob/main/tools/ci/report-scheduled-failure.sh).
CI runs on GitHub-hosted runners plus self-hosted ones on edge-dev4 (Windows,
with WSL Ubuntu-24.04 Linux runners). edge-dev3 is retired.

## 2. What this session set out to do

Finish #2367 without staging incidents. Then, at Albert's request, a debate with
GLM 5.4 chose follow-up work: stop the alarm flood, fix edge-dev4 Linux runner
failures, and clear three shared-db items.

## 3. Current state (verified 2026-12-11 against GitHub)

Tree closed (every session finished, PRs merged):

- This coordinator — merged [#3414](https://github.com/popcre/ai-devops/pull/3414) (render drift).
- [Fix edge-dev4 Linux runner test failures (#3418)](claude://claude.ai/epitaxy/local_698e94cb-538f-47a5-ba55-4f18de949762) — [#3421](https://github.com/popcre/ai-devops/pull/3421) merged.
- [Group CI alarms per failing test (#3415)](claude://claude.ai/epitaxy/local_c72b48b9-837f-480f-9378-e4eac41e8948) — [#3435](https://github.com/popcre/ai-devops/pull/3435) merged; its child [Shared-db #7597](claude://claude.ai/epitaxy/local_7b893458-e405-4ab5-ad80-6cc214510847) — [shared-db#7636](https://github.com/popcre/shared-db/pull/7636) merged, #7597 closed 12:38 PM EST.
- [shared-db: Oracle milestone access / grant check (#7602)](claude://claude.ai/epitaxy/local_915fa21d-98bf-41b7-a9bb-7b4a92ecf61d) — [shared-db#7621](https://github.com/popcre/shared-db/pull/7621) merged, #7602 closed.

Landed: ai-devops #3414, #3421, #3435; shared-db #7620 (#7604 closed), #7621,
#7636; shared-db #7596 and PR #7140 closed (PR edited an already-applied
migration). Child handoffs: none (each child reported none needed).

Open:

- #2367 has one item left: the **live** ghost-run proof — evidence that the
  sweep alarms on a real ghost run. It must happen naturally.
- Grouping (#3435) is confirmed working live: alarm
  [#3461](https://github.com/popcre/ai-devops/issues/3461) collects five PRs
  under one issue.

## 4. What did NOT work

- Counting alarms with default `gh issue list` (caps at 30) understated the
  flood (real 121). Use `--limit 500`.
- `information_schema.role_table_grants` hides grants not visible to the
  querying role; it made #7602 look like missing grants. Use
  `has_table_privilege` / `relacl`.
- `bin/ai-gh pr merge --auto` did not enqueue in shared-db; `gh pr merge --auto
  --squash` plus `bin/ai-pr-wait --allow-unqueued` worked.
- `gh run watch` in the background is blocked by permissions; read run state
  once instead.

## 5. Key findings

- Ghost sweep failures 2026-12-05..08 (9 runs) predate the #3334 fix; it then
  passed every run until one failure at 2026-12-11 1:06 PM EST
  ([run 48843651625](https://github.com/popcre/ai-devops/actions/runs/48843651625)):
  `ghost sweep: could not read the state: incomplete queued run listing`, exit 2.
  That is the sweep failing closed on a partial GitHub listing, **not** a ghost
  run, so it is not the #2367 live proof. Alarm
  [#3457](https://github.com/popcre/ai-devops/issues/3457).
- `windows-offline` tests fail on many recent PRs (#3432, #3437, #3439, #3446,
  #3460 — alarm [#3461](https://github.com/popcre/ai-devops/issues/3461); older
  copies [#3438](https://github.com/popcre/ai-devops/issues/3438),
  [#3424](https://github.com/popcre/ai-devops/issues/3424) were opened before/
  around the grouping fix). Not diagnosed.

## 6. Exact next steps

1. **#3457 — ghost sweep "incomplete queued run listing".** Read
   [`ghost-run-sweep.mjs`](https://github.com/popcre/ai-devops/blob/main/tools/ci/ghost-run-sweep.mjs)
   where it raises that message; decide whether one bounded retry of the
   listing (≤ 30 s total) belongs there. Keep fail-closed if it still fails.
   Done when: a PR merges, the next scheduled sweeps pass, and #3457 is closed
   with the run links.
2. **#3461 — `windows-offline` failures.** Read the failing step of
   [run 48848124112](https://github.com/popcre/ai-devops/actions/runs/48848124112),
   find the failing test, check whether it also fails on main, fix the cause.
   Done when: `windows-offline` passes on main and on a new PR, and #3461,
   #3438, #3424 are closed with that run link.
3. **#2367 live proof — passive.** When a real ghost-run alarm fires, record
   its issue and run link on #2367 and close #2367; then delete this file and
   the 2026-12-06 one (successor rule). Done when: #2367 is closed.

Steps 1 and 2 are independent (different files).

## 7. Constraints

No staged incidents, no `LANE_EPOCH` reset, no reopened phases. Branch + PR,
never push to main; the AI merges. Sign GitHub posts with
`bin/ai-gh-signature`. Waits use `bin/ai-pr-wait <pr>` in the background, no
sleep loops. Times in EST.

## 8. Access

`gh` is authenticated as `u2giants`. The production read-only database user
is in 1Password `vibe_coding` (item `ai_readonly_reader`); not needed for the
open steps.

## 9. Open questions and risks

- 2026-12-11: if #3457 recurs often, the sweep may miss a real ghost run during
  those failures; the retry in step 1 addresses that.
- The older `ci-red` alarms for `fast-classifier` and `doc-safety` (#3168–#3211)
  belong to other workstreams and were not reviewed here.
