---
summary: Index of active plan pointers and issue implementation plans, moved out of AGENTS.md.
kind: living
status: current
read-when: Finding which plan covers an open issue
---

# Pending work

Index of active plan pointers, moved from [`AGENTS.md`](../AGENTS.md) (#1881 phase 4). Read the linked plan STATUS first.

## Retired reviewer plans (owner ruling 2026-12-08)

Only five reviewers exist: Codex, GLM, Muse, Antigravity and DeepSeek
([ruling](owner-rulings.md)). Every plan for a retired reviewer is closed and
must not be resumed; the files stay as history:
`plan_ai-gemini-wrapper.md`, `plan_gemini_reviewer_safety_repair.md`,
`plan_reintegrate-gemini-flash-3-8-qwen-3-8-max.md`,
`plan_qwen_reviewer_evidence_repair.md`, `plan_ai-grok-review.md`,
`plan_grok-build-1.0.13-wrapper-integration.md`, `plan_grok-debate-continuity.md`,
`plan_grok-review-concurrency-cancellation-observability.md`,
`plan_grok_integration-review-access.md`, `plan_grok_reviewer_runtime_repair.md`,
`plan_kimi-debate-context-continuity.md`,
`plan_kimi-incomplete-implementation-recovery.md`,
`plan_kimi-persistent-implementation-sessions.md`,
`plan_kimi-review-failure-recovery.md`,
`plan_kimi-windows-execution-reliability.md`,
`plan_kimi_reviewer_completion_repair.md`, `plan_mimo-reviewer-wrappers.md`,
`plan_stepfun-harness-efficiency.md`, `plan_stepfun-windows-folder-shell.md`.

## Issue implementation plans

For PostgreSQL impact analysis, read [the SchemaGraph trial STATUS](bake-offs/2026-11-19-schemagraph-evaluation.md) first.

For CodeGraph fit and comparative evidence, read [the trial STATUS](bake-offs/2026-11-19-codegraph-evaluation.md) first.

These plans record issue-specific assessments; read each verdict or STATUS before
acting. Some call only for live proof or closure, rather than implementation.

### Installation and local tooling

- [#1836: installed-checkout protection and remaining live proof](../plan_issue-1836.md)
- [#1860: ZCode headless failures after auto-update](../plan_issue-1860.md)
- [#1941: slow Windows GitHub authentication checks](../plan_issue-1941.md)
- [#1962: closeout of Claude sleep-permission failures](../plan_issue-1962.md)
- [#2235: installer globals and isolated regression coverage](../plan_issue-2235.md)
- [#2255: same-inode owner-repair regression coverage](../plan_issue-2255.md)
- [#2280: updater dirty-checkout guards](../plan_issue-2280.md)
- [#2284: closeout of the obsolete Windows event finding](../plan_issue-2284.md)
- [#2326: safe command-shim installation](../plan_issue-2326.md)

### Reviews, verification, and documentation

- [#988: scheduled full-verification failures](../plan_issue-988.md)
- [#2095: advisory-failure follow-ups in PR waiting](../plan_issue-2095.md)
- [#2236: stale reviewer freeze and approval wording](../plan_issue-2236.md)
- [#2307: closeout-checker architecture documentation](../plan_issue-2307.md)
- [#2332: reviewer maintenance test and deletion coverage](../plan_issue-2332.md)
- [#2336: changed-file documentation safety checks](../plan_issue-2336.md)
- [#2340: runner guidance and manual Windows verification timeout](../plan_issue-2340.md)
- [#2346: heartbeat GitHub call throttling](../plan_issue-2346.md)

### Shared database, transcripts, and trial closeout

- [#4335: Raven-1 trajectory audit remediation (transcript uploads, chained push guard, GraphQL poll guard, Windows state dir, bake-off record)](../plan_raven-audit-remediation.md)
- [#1779: idle shared-db reservations and remaining fleet proof](../plan_issue-1779.md)
- [#1998: live transcript re-audit](../plan_issue-1998.md)
- [#2017: retire the verified DesignFlow HTS handoff](../plan_issue-2017.md)
- [#2101–#2103: transcript-store review repairs](../plan_issue-2101-2102-2103.md)
- [#2248: closeout of the Entire Gates finding](../plan_issue-2248.md)
- [#2261: shared-db worktree reaper working directory](../plan_issue-2261.md)
- [#2314: vendored Supabase skills and shared-db rules](../plan_issue-2314.md)

### Programmes, watchers, and this plan set

- [#1288: standing watchdog claim issue, never close](../plan_issue-1288.md)
- [#1881: ruleset trim closeout, hook gap and re-audit](../plan_issue-1881.md)
- [#2172: lean required checks, finish shared-db stage C](../plan_issue-2172.md)
- [#2338: blocker-watch digest, own the blockers and auto-close old digests](../plan_issue-2338.md)
- [#2350: reachability of these plans, land PR #2349](../plan_issue-2350.md)
- [#2354: finish retiring the Entire trial from routing docs](../plan_issue-2354.md)

Registration handoff retired after [#2350](https://github.com/popcre/ai-devops/issues/2350) closed with [PR #2349](https://github.com/popcre/ai-devops/pull/2349).

## Programme pointers

CI process repair (every recurring CI problem from the transcript review): read the [CI repair plan](../plan_ci-process-repair.md) STATUS first ([#2367](https://github.com/popcre/ai-devops/issues/2367)).

Ruleset trim and enforcement: read the [ruleset plan](../plan_ruleset-trim-and-enforce.md) STATUS first ([#1881](https://github.com/popcre/ai-devops/issues/1881)); evidence is private and stays out of Git.

The [reviewer observation week](../plan_reviewer-observation-week.md) is historical. The [advisory reviewer closeout](../plan_skinny-review.md#status-read-first-do-not-re-derive) records the freeze removal on all five hosts.

Reviewer recurrence acceptance (#1783): start at [step 8 in the repair plan](../plan_reviewer-recurrence-repair.md#status--read-first-do-not-re-derive-completed-programmes) and reconcile its evidence with the current reviewer roster.

Class-level reviewer stability (≥24h green): read the [reviewer stability plan](../plan_reviewer-stability-24h.md) STATUS first ([#1822](https://github.com/popcre/ai-devops/issues/1822)); do not re-derive the sibling host programmes; no bulk raw-transcript third-party extract without a token budget.

Review output contract rebuild (one validator, format repair turn, roster cut): read the [review output contract plan](../plan_review-output-contract.md) STATUS first ([#1783](https://github.com/popcre/ai-devops/issues/1783)).
Release live review check (real review on Ubuntu + Windows 4837 before a shared-review-code release installs): read the [release live check plan](../plan_release-live-review-check.md) STATUS first ([#1783](https://github.com/popcre/ai-devops/issues/1783)).

Edge-dev reviewer repair without AI-reviewer gates: read the [edge-dev no-review plan](../plan_edge-dev-reviewer-repair-no-review.md) STATUS first (owner bootstrap: implementation must not need reviewers).

For GLM access to its own truncated output, read
[`plan_glm_own_output_recovery.md`](../plan_glm_own_output_recovery.md) STATUS first
([#1791](https://github.com/popcre/ai-devops/issues/1791)); preserve the shared
service and repository instructions while qualifying the isolated formal profile.

Live sources (always prefer these over this table when they disagree):

| Status | Item | Owner / next action |
|---|---|---|
| live | Active plans and STATUS | Root `plan_*.md` — read STATUS first |
| live | Open session workstreams | `HANDOFF.d/` OPEN files, newest first |
| live | Known defects | [`bugs.md`](../bugs.md) |
| live | Specialized task queue | [`docs/task-router.md`](task-router.md) matching rows |

Do not treat completed `plan_*.md` files as a backlog; they remain decision
records. When adding rows here, mark them `done` or remove them as soon as they
stale.

Active scoped release repair: [exact sandbox source-release plan](../plan_exact-designflow-sandbox-source-releases.md) — owner codex/exact-sandbox-release; retire pointer at issue1796 closure; read STATUS first; design approval precedes implementation.
