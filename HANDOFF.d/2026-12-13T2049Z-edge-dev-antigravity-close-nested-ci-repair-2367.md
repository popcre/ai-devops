---
issue: 2367
status: OPEN
owner: antigravity/close-nested-ci-repair-2367
---

# Close-nested handoff — CI process repair (#2367) session tree

Written 2026-12-13 3:49 PM EST (`2026-12-13T2049Z`) on `edge-dev` by the
Antigravity coordinator session (using Antigravity's built-in `self` subagents
with isolated `share` worktrees as the client equivalent of Claude desktop's
nested sessions) that completed the two active follow-up tasks from
[`2026-12-11T2056Z-edge-dev4-claude-close-nested-ci-repair-2367.md`](https://github.com/popcre/ai-devops/commit/e32950116013486b6c7f7fd852e1e9e51e031710)
(retired in this same commit under the successor rule after verifying all of its
commits on `main` and carrying forward its only remaining passive item). The
earlier workstream handoff
[`2026-12-06T1953Z-edge-dev3-claude-ci-repair-2367.md`](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-ci-repair-2367.md)
belongs to another session and remains untouched until
[#2367](https://github.com/popcre/ai-devops/issues/2367) closes.

## 0. BUSINESS DECISIONS ONLY THE OWNER CAN MAKE

None — nothing in this workstream needs the owner.

Already settled (do NOT re-ask):

- 2026-12-11: The Oracle does not need the old `plm."licensingMilestone"` read
  grant; it was revoked on purpose by review fix
  [shared-db#7424](https://github.com/popcre/shared-db/issues/7424) and The
  Oracle reads live milestones from another table.
- 2026-12-10: the order of work agreed with GLM 5.4 (reporter fix, runner
  diagnosis, shared-db #7602, #7604, #7596, #7597) — all finished.
- Standing: never stage a ghost-run incident, never reset `LANE_EPOCH`, never
  reopen [#2367](https://github.com/popcre/ai-devops/issues/2367) phases.

## 1. What this application is

[`popcre/ai-devops`](https://github.com/popcre/ai-devops) is Albert's public
multi-model AI DevOps recovery toolkit (CLI wrappers under
[`bin/`](https://github.com/popcre/ai-devops/tree/main/bin), skills, templates,
docs, and GitHub Actions verification workflows). Issue
[#2367](https://github.com/popcre/ai-devops/issues/2367) tracks repairs to
recurring CI problems found in a transcript review. The ghost-run sweep
([`ghost-run-sweep.yml`](https://github.com/popcre/ai-devops/blob/main/.github/workflows/ghost-run-sweep.yml),
[`ghost-run-sweep.mjs`](https://github.com/popcre/ai-devops/blob/main/tools/ci/ghost-run-sweep.mjs))
detects CI runs stuck in GitHub's half-deleted "ghost run" state and opens
`ci-red` alarm issues via
[`report-scheduled-failure.sh`](https://github.com/popcre/ai-devops/blob/main/tools/ci/report-scheduled-failure.sh).
Verification runs on GitHub-hosted Linux/Windows runners plus self-hosted
Windows and WSL Ubuntu-24.04 Linux runners on `edge-dev4` (`edge-dev3` is
retired).

## 2. What we set out to do this session, and why

Execute the two active follow-up tasks left in the 2026-12-11 coordinator
handoff for [#2367](https://github.com/popcre/ai-devops/issues/2367) as a pure
coordinator (one fresh isolated child session per active task; passive Step 3
needed no session):

1. Step 1 ([#3457](https://github.com/popcre/ai-devops/issues/3457)): decide
   whether [`ghost-run-sweep.mjs`](https://github.com/popcre/ai-devops/blob/main/tools/ci/ghost-run-sweep.mjs)
   should retry an incomplete queued run listing once within 30 seconds while
   staying fail-closed, ship via PR, prove live, and link on `#3457`.
2. Step 2 ([#3461](https://github.com/popcre/ai-devops/issues/3461)): diagnose
   the `windows-offline` failure from
   [run 48848124112](https://github.com/popcre/ai-devops/actions/runs/48848124112),
   verify or fix `main`, prove `windows-offline` green on a PR and on `main`,
   and link the green run on `#3461`,
   [#3438](https://github.com/popcre/ai-devops/issues/3438), and
   [#3424](https://github.com/popcre/ai-devops/issues/3424).

## 3. Current state — what is true right now (verified 2026-12-13 against GitHub)

### Tree closed

Every session in this tree finished and its isolated workspace was cleaned up:

- **Coordinator (Antigravity `edge-dev`, `a95eb463`):** audited GitHub state,
  dispatched and verified both child sessions against GitHub, wrote this
  handoff, and retired the superseded 2026-12-11 coordinator handoff.
- **Step 1 child (`Step 1 Ghost Sweep 3457`, `891602ca`, Antigravity `self`
  subagent with `share` worktree):** landed
  [PR #3502](https://github.com/popcre/ai-devops/pull/3502) (`MERGED`,
  [`8161ca38`](https://github.com/popcre/ai-devops/commit/8161ca38fa3b02eb2b1116b7d1505627bb6d3e01)),
  proved live on `main` in
  [run 49128757590](https://github.com/popcre/ai-devops/actions/runs/49128757590)
  (`success`), posted signed evidence on
  [#3457](https://github.com/popcre/ai-devops/issues/3457#issuecomment-7675166337);
  branch deleted and subagent worktree removed.
- **Step 2 child (`Step 2 Windows Offline 3461`, `33449269`, Antigravity `self`
  subagent with `share` worktree):** confirmed prior review-fixer PRs
  [#3471](https://github.com/popcre/ai-devops/pull/3471) and
  [#3498](https://github.com/popcre/ai-devops/pull/3498), caught two remaining
  real `windows-offline` failures on `main`, landed
  [PR #3504](https://github.com/popcre/ai-devops/pull/3504) (`MERGED`,
  [`e02461cb`](https://github.com/popcre/ai-devops/commit/e02461cbe439ed392535f121db77a81e3c74532d))
  and [PR #3505](https://github.com/popcre/ai-devops/pull/3505) (`MERGED`,
  [`e3295011`](https://github.com/popcre/ai-devops/commit/e32950116013486b6c7f7fd852e1e9e51e031710)),
  proved all 12 PR Windows sections green in
  [run 49152072216](https://github.com/popcre/ai-devops/actions/runs/49152072216)
  and all 5 `windows-offline-complete` shards + `windows-offline` +
  `linux-offline` + `doc-safety` green on `main` (`e3295011`) in
  [run 49154489968](https://github.com/popcre/ai-devops/actions/runs/49154489968)
  (`success`), posted signed evidence on
  [#3461](https://github.com/popcre/ai-devops/issues/3461#issuecomment-7680027067),
  [#3438](https://github.com/popcre/ai-devops/issues/3438#issuecomment-7680032720),
  [#3424](https://github.com/popcre/ai-devops/issues/3424#issuecomment-7680038643),
  and closed [#3506](https://github.com/popcre/ai-devops/issues/3506#issuecomment-7680050357);
  branches deleted and subagent worktree removed.

### Landed

- This session (2026-12-13): `ai-devops`
  [PR #3502](https://github.com/popcre/ai-devops/pull/3502) (`8161ca38`),
  [PR #3504](https://github.com/popcre/ai-devops/pull/3504) (`e02461cb`),
  [PR #3505](https://github.com/popcre/ai-devops/pull/3505) (`e3295011`).
- Automatic review-fixer PRs verified as part of Step 2: `ai-devops`
  [PR #3471](https://github.com/popcre/ai-devops/pull/3471) (`d84bf2a6`),
  [PR #3498](https://github.com/popcre/ai-devops/pull/3498) (`9e598868`).
- Prior coordinator tree (2026-12-11, verified on `main`): `ai-devops`
  [#3414](https://github.com/popcre/ai-devops/pull/3414),
  [#3421](https://github.com/popcre/ai-devops/pull/3421),
  [#3435](https://github.com/popcre/ai-devops/pull/3435); `shared-db`
  [#7620](https://github.com/popcre/shared-db/pull/7620),
  [#7621](https://github.com/popcre/shared-db/pull/7621),
  [#7636](https://github.com/popcre/shared-db/pull/7636).
- Open `ci-red` alarms in `popcre/ai-devops` as of 2026-12-13 3:48 PM EST:
  **zero** (`[]`).

### Open tasks

Only one passive item remains (no active coding session needed):

1. **#2367 live proof — passive (no active session needed).**
   - **Goal:** Obtain natural live proof that `ghost-run-sweep` alarms on a real
     ghost run, then close [#2367](https://github.com/popcre/ai-devops/issues/2367).
   - **Current state:** [#2367](https://github.com/popcre/ai-devops/issues/2367)
     is `OPEN`; all phases and follow-up repairs are merged and proven live, and
     zero `ci-red` issues are open. Only the `- [ ] live proof` checkbox for a
     real natural ghost-run alarm remains unticked.
   - **Exact next action:** Do not stage a ghost run or touch `LANE_EPOCH`. When
     a real `ghost-run-sweep` ghost-run alarm fires naturally in the future,
     verify it is a real ghost run (not a transient listing error), record its
     issue and workflow run link on
     [#2367](https://github.com/popcre/ai-devops/issues/2367), close `#2367`,
     and delete this handoff file plus
     [`2026-12-06T1953Z-edge-dev3-claude-ci-repair-2367.md`](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-ci-repair-2367.md)
     in a clean PR under the successor rule.
   - **Done when:** [#2367](https://github.com/popcre/ai-devops/issues/2367) is
     closed with the natural ghost-run alarm and run link, and both `#2367`
     handoff files are deleted on `origin/main`.
   - **Resume branch:** fresh from `main` (only after a real ghost-run alarm
     fires).
   - **Owner machine:** any.

### Child handoffs

None (both Step 1 and Step 2 completed and verified live on `main`).

## 4. Everything we tried that did NOT work

- **Trusting closed alarm issues without a `main` `verify.yml` run:** `#3461`,
  `#3438`, and `#3424` were all already closed on 2026-12-13 morning (and PR
  #3499 passed `windows-offline`), yet dispatching `verify.yml` directly on
  `main` ([run 49127682928](https://github.com/popcre/ai-devops/actions/runs/49127682928))
  uncovered two real remaining `windows-offline-complete` failures that PR-level
  testing had not caught.
- **Fixing only `python3` lookup for `tests/test-ai-task-gates.sh:848`:**
  [PR #3504](https://github.com/popcre/ai-devops/pull/3504) fixed hardcoded
  `python3` in `install_release_classes()`, but the post-merge `main` run
  ([run 49140585298](https://github.com/popcre/ai-devops/actions/runs/49140585298))
  still failed `windows_source_only_receipt()` on GitHub-hosted `windows-2025`
  because `cygpath -wa` left Windows 8.3 short path components (`RUNNER~1`)
  unexpanded while `pwd -P` expanded them (`runneradmin`).
- **Widening the deadline window alone in `tests/test-ai-gh.sh`:**
  [PR #3504](https://github.com/popcre/ai-devops/pull/3504) widened
  `AI_GH_DEADLINE_SECONDS` to 20s and disabled spacing, but loaded
  `windows-2025` runners still failed on
  [run 49148987204](https://github.com/popcre/ai-devops/actions/runs/49148987204)
  when cold-start identity/context setup consumed the deadline before
  `fake-gh` logged `api rate_limit`. Warming `dl-state` identity/context before
  clearing quota rows and timing the probe fixed it in
  [PR #3505](https://github.com/popcre/ai-devops/pull/3505).
- **GLM 5.4 second opinion timeout during Step 2 escalation:** GLM timed out at
  120s under `two-failed-attempts-diagnosis`; Codex provided the fast read-only
  second opinion instead.
- **Carried forward from 2026-12-11:**
  - Default `gh issue list` caps at 30 and understated the earlier alarm flood
    (121 real); use `--limit 500`.
  - `information_schema.role_table_grants` hides grants not visible to the
    querying role; use `has_table_privilege` / `relacl`.
  - `gh run watch` is blocked by standing rules; check run state with bounded
    `bin/ai-gh-wait` or single reads instead.

## 5. Root causes and key findings

- **#3457 (`ghost-run-sweep` incomplete queued run listing):**
  [`readQueued()`](https://github.com/popcre/ai-devops/blob/main/tools/ci/ghost-run-sweep.mjs)
  threw immediately on a single-pass `total_count` vs `workflow_runs` mismatch
  during transient GitHub run-state transitions
  ([run 48843651625](https://github.com/popcre/ai-devops/actions/runs/48843651625)
  failed in `<1s`). [PR #3502](https://github.com/popcre/ai-devops/pull/3502)
  added one bounded synchronous retry (5s delay, 30s total budget, pure Node
  `Atomics.wait`) while staying fail-closed (exit 2, zero mutations) on
  persistent mismatch, budget overrun, or invalid payloads, with 8 offline unit
  tests in
  [`tests/test-ghost-run-sweep.mjs`](https://github.com/popcre/ai-devops/blob/main/tests/test-ghost-run-sweep.mjs).
- **#3461 / #3438 / #3424 (`windows-offline`):**
  - Run [48848124112](https://github.com/popcre/ai-devops/actions/runs/48848124112)
    failed solely on
    `AdmissionTests.test_expired_ticket_does_not_remove_live_mutex` in
    [`tests/test-ai-gh-admission.py`](https://github.com/popcre/ai-devops/blob/main/tests/test-ai-gh-admission.py),
    fixed by [PR #3471](https://github.com/popcre/ai-devops/pull/3471).
  - [`bin/ai-task-gates`](https://github.com/popcre/ai-devops/blob/main/bin/ai-task-gates)
    needed both Python 3 fallback (`python3` then `python`, verifying Python 3
    runs instead of triggering Windows Store stubs) in
    `install_release_classes()` ([PR #3504](https://github.com/popcre/ai-devops/pull/3504))
    and 8.3 short-path expansion (`cygpath -wal` with `cygpath -wa` fallback) in
    `windows_launcher_route()` and `windows_partial_launcher_route()`
    ([PR #3505](https://github.com/popcre/ai-devops/pull/3505)).
  - [`tests/test-ai-gh.sh`](https://github.com/popcre/ai-devops/blob/main/tests/test-ai-gh.sh)
    needed `dl-state` identity/context warmup before clearing quota rows and
    timing the quota probe ([PR #3504](https://github.com/popcre/ai-devops/pull/3504)
    + [PR #3505](https://github.com/popcre/ai-devops/pull/3505)).
  - Full `windows-offline-complete` (all 5 shards), `windows-offline`,
    `linux-offline`, and `doc-safety` passed on `main` (`e3295011`) in
    [run 49154489968](https://github.com/popcre/ai-devops/actions/runs/49154489968).

## 6. Exact next steps

1. **#2367 live proof — passive (wait for a natural real ghost-run alarm).**
   Do not launch an active session until a real ghost-run alarm fires naturally.
   When one does:
   - Verify the alarm is a real stuck ghost run (not a transient API failure).
   - Post the alarm issue URL and workflow run URL on
     [#2367](https://github.com/popcre/ai-devops/issues/2367) (signed with
     `bin/ai-gh-signature`) and close `#2367`.
   - Open a prose-only PR from a fresh worktree deleting this handoff file and
     [`2026-12-06T1953Z-edge-dev3-claude-ci-repair-2367.md`](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-ci-repair-2367.md),
     run `bin/ai-doc-safety --changed origin/main`, and merge through the merge
     queue.
   - **You'll know it worked when:** `#2367` is `CLOSED` with the natural
     ghost-run proof links and both `#2367` handoff files are absent from
     `origin/main`.

## 7. Constraints and gotchas in force

- Never stage a ghost-run incident, never reset `LANE_EPOCH`, and never reopen
  `#2367` phases.
- Work in an isolated worktree on a branch + PR; never push to `main` and never
  use `--admin` or `--squash` on merge-queue repos (`bin/ai-gh pr merge <pr>
  --auto` after `bin/ai-doc-safety --changed origin/main` for prose PRs).
- Sign all GitHub posts with `bin/ai-gh-signature`; use `bin/ai-pr-wait` /
  `bin/ai-gh-wait` (no sleep loops); quote human-facing times in EST/EDT.
- Keep `HANDOFF.d/` references as GitHub URLs only and delete finished handoffs
  under the successor rule.

## 8. Access and environment

- `gh` is authenticated as `u2giants` via `bin/ai-gh`.
- No secrets are needed for the remaining passive step (if read-only DB access is
  ever needed in another workstream, the credential lives in 1Password vault
  `vibe_coding`, item `ai_readonly_reader`).

## 9. Open questions and risks

- **2026-12-13:** GitHub throttles `ghost-run-sweep.yml`'s `schedule` trigger to
  roughly every ~14h; the next scheduled run after `e3295011` will automatically
  exercise the `#3502` bounded retry on a `schedule` event (post-merge
  `workflow_dispatch` already passed in
  [run 49128757590](https://github.com/popcre/ai-devops/actions/runs/49128757590)).
- **2026-12-13:** Because a real ghost run is a GitHub-side incident that cannot
  be staged, `#2367` will remain open until one happens naturally.
- **2026-12-11 (carried forward):** Older `ci-red` alarms for `fast-classifier`
  and `doc-safety` (#3168–#3211) belonged to other workstreams and were outside
  this tree.
