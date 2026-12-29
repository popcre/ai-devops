---
summary: Plan and STATUS for the repository throughput restructure (#159) covering delivery rows, ruleset cutover and evidence
kind: plan
status: done
read-when: "tracing how repo delivery speed work (#159, #337, #398) was structured"
---

# Implementation plan — repository throughput restructure

**Repository:** `popcre/ai-devops`

**Parent issue:** [#159](https://github.com/popcre/ai-devops/issues/159)

2026-09-15: the programme is complete. #271, #398, and #337 closed with reduced
reviewer acceptance; #166's exact-head repair and queue canary merged as
`d49100a26ff622c9015b73fca67d881c9fe1b92c`. [Final ruleset, timing, queue,
recovery, and origin/main evidence](../../tests/verification/repo-throughput/issue-166-final-cutover.md)
all passed without a ruleset mutation or new injected failure.

**Replacement authored:** 2026-08-28 by Codex on `edge-dev`

**Source baseline:** `9a77ce67e492316f457b78fb3e9b8ce7d332995b` on `main`

**Active handoff:** none. The final #159 continuation handoff is retired in the
completion commit; older handoffs remain historical records in Git history.

This replaces the earlier plan and consolidates every still-relevant obligation from that plan, `HANDOFF.d/2026-08-27T1630Z-edge-dev-claude-repo-throughput-restructure.md`, and superseded issues #89, #98, and #112. Git history preserves the sources. #159 now has three clear workstreams: completed CI/queue throughput children, reviewer reliability programme #337, and final cutover #166.

## STATUS — read this first

> **Superseded 2026-09-29 by [`plan_shared-db-coordination-deletion.md`](../../plan_shared-db-coordination-deletion.md):** parent/child issue trees are deleted as process. Track remaining work as a checklist on the existing issue (#159); do not open child issues. Mentions of parent/child trees in this file are historical.

**2026-09-15 completion:** every registered delivery row is complete. #398
accounted its frozen 198 entries plus bounded successor intervals; #337 closed
after every nested child; #166 verified the effective ruleset read-only and PR
#475 passed the required aggregate and merge queue. Landing commit `d49100a2`
is on `origin/main`; this final documentation commit reconciles the plans,
evidence, issues, and handoff before #159 closes.

A fresh session selects the remaining registered child that owns its code boundary. Reviewer work runs through #337 and its children. Final cutover #166 always runs last. Update this table in the same commit as completed work; cite a commit, CI run, or `tests/verification/` artifact, never an issue number alone.

2026-09-11 installed component evidence: #396's authentication-link and scoped
admission repairs are complete through PRs #408 and #416. The final installed
proof covered replay, profile/model isolation, eight concurrent observations,
and guarded expiry without a provider request. Three frozen candidates were
classified; the round remains active with all 198 candidates, 36 incident and
162 unclassified. #337 and #159 remain open; #398 runs last within #337, then
#166 runs last overall. The database boundary did not move.

| Order | Issue | Deliverable | State | Evidence |
|---|---:|---|---|---|
| 1 | [#165](https://github.com/popcre/ai-devops/issues/165) | Session waiting and repository growth rules | done | Merge `15991e63e53dbded3d52c218ff7f62430ef05bca`; [`tests/verification/repo-throughput/issue-165-session-conduct.md`](../../tests/verification/repo-throughput/issue-165-session-conduct.md) |
| 2 | [#337](https://github.com/popcre/ai-devops/issues/337) | Reviewer correctness, reliability, evidence, and measured efficiency programme; includes completed #160 | done | #271 reduced live acceptance; #398 completed rounds `0c62f3d`, `49d3ae7`, and `a19ce41`; all nested issues closed 2026-09-15 |
| 3 | [#209](https://github.com/popcre/ai-devops/issues/209) | Independent Windows runner pool | done | Closeout merge `baa3ac1`; engineering and live failover evidence remain in [`docs/independent-windows-runner-setup.md`](../independent-windows-runner-setup.md) |
| 4 | [#161](https://github.com/popcre/ai-devops/issues/161) | Fast change-aware CI | done | Merge `9d3dd8af9b9cacbc56cd06b75fcf584e1e64ec50`; [`tests/verification/repo-throughput/issue-161-focused.md`](../../tests/verification/repo-throughput/issue-161-focused.md) |
| 5 | [#162](https://github.com/popcre/ai-devops/issues/162) | Remove duplicate Windows and post-merge verification | done | [`tests/verification/repo-throughput/issue-162-duplicate-windows.md`](../../tests/verification/repo-throughput/issue-162-duplicate-windows.md) |
| 6 | [#163](https://github.com/popcre/ai-devops/issues/163) | Targeted local test selection | done | Merge `9682ec00062619261a545c25188da50195b1a807`; [`tests/verification/repo-throughput/issue-163-local-selection.md`](../../tests/verification/repo-throughput/issue-163-local-selection.md) |
| 7 | [#260](https://github.com/popcre/ai-devops/issues/260) | Remove duplicate hosted Codex/Grok runs with fail-closed fallback | done | [`tests/verification/repo-throughput/issue-260-reviewer-overlap.md`](../../tests/verification/repo-throughput/issue-260-reviewer-overlap.md) |
| 8 | [#210](https://github.com/popcre/ai-devops/issues/210) | Bounded parallel Windows verification | done | [`tests/verification/repo-throughput/issue-210-windows-sections.md`](../../tests/verification/repo-throughput/issue-210-windows-sections.md) |
| 9 | [#164](https://github.com/popcre/ai-devops/issues/164) | Merge-queue convergence | done | [`tests/verification/repo-throughput/issue-164-merge-queue-convergence.md`](../../tests/verification/repo-throughput/issue-164-merge-queue-convergence.md) |
| 10 | [#167](https://github.com/popcre/ai-devops/issues/167) | Shared offline test harness | done | [`tests/verification/repo-throughput/issue-167-shared-harness.md`](../../tests/verification/repo-throughput/issue-167-shared-harness.md) |
| 11 | [#169](https://github.com/popcre/ai-devops/issues/169) | Shared provider-wrapper infrastructure, now a #337 child | installed acceptance complete | Merge `26e893db03754b6668238c266142f8e61abb01bc`; [installed hash, fixture adapter and both migrated providers verified](../../tests/verification/reviewer-reliability/issue-169-installed-primitives.md). Allocation/disposition remains #396; recovery remains #397. |
| 12 | [#168](https://github.com/popcre/ai-devops/issues/168) | Root plan backlog consolidation | done | [`tests/verification/repo-throughput/issue-168-plan-backlog.md`](../../tests/verification/repo-throughput/issue-168-plan-backlog.md) |
| 13 | [#212](https://github.com/popcre/ai-devops/issues/212) | Truthful reviewer incident evidence, now historical groundwork under #395 | done | Repair `113839d39f0179b66bda86f79ef5761ee8eb70ca` is on `origin/main`; focused recorder regression passed 2026-09-10; affected private incident has an append-only resolution. |
| 14 | [#166](https://github.com/popcre/ai-devops/issues/166) | Required-check cutover and final throughput proof | done | [Final ruleset, timing, waiter, PR-head, queue, and landing evidence](../../tests/verification/repo-throughput/issue-166-final-cutover.md); merge `d49100a2` |

**#333 implementation evidence, 2026-09-11:** the existing wrappers now have a
tested accounting implementation with pinned OpenCode semantics and private
synthetic same-session continuity measurements. [Evidence and remaining gates](../../tests/verification/reviewer-reliability/issue-333-truthful-usage.md)
distinguish adapter estimates from billed cost and unknown counters from zero.
No context or compaction optimization was applied. Exact review, CI, installation
and live accounting verification remain open; this does not complete #337/#159.

Reviewer programme update (2026-09-11): the bounded DeepSeek Unicode/terminal
repair #405 landed as `068c6cb9f07c0792f5e579fd004df25f012820a1`, passed
85/0/0 focused tests, exact-head independent GLM review, PR CI `34563556041`
and queue `34567376452`, and was installed with a successful paid synthetic
Unicode review and stored replay. The reviewer plan records the exact hashes.
Its affected incident is partially resolved because the separate large-input
symptom still awaits #393 live proof. This does not close #394, #337 or #159;
the original maintenance round is preserved and final #398/#166 remain last.

The bounded #161/#164 evidence repair [PR #411](https://github.com/popcre/ai-devops/pull/411)
is in production at `be5f1e2c25e12abc4b0c57cf1f1f11ffc83811b1`.
All 42 focused checks passed; exact-head independent GLM approved
`d8f8c0a1d338c507ce884888471b3de17eb37ea7`, and queue run `34574548945`
succeeded. The serialized installed helper hashes to
`7e37e1bc87c3ac1a7858fbe2dd0bdf2afdf002a6799fad8efb6e31b747341d042`;
its qualified-fallback matcher passed against captured run `34567280854`.
Every code safety gate remains required. Final #166 still owns bounded-wait
deadline/cancellation presentation and the whole-programme cutover proof.

### Unplanned work that landed inside this plan — #204 (2026-09-02)

`verify.yml` keyed its concurrency group on the head SHA, so superseded runs were never cancelled and the two-runner edge-dev pool filled with builds nobody was waiting for. Fixed outside the phase order because it was blocking every phase. Merges `ee2b5a82`, `aa2f1337`. Issue #204 closed with evidence.

Four consequences bind later phases. Do not re-derive them.

- **A required context was removed from the live ruleset.** Ruleset 21564317 now requires **`linux-offline` only**; `windows-offline` was removed because a required check that never reports on a merge group hangs every queue entry for the full 120-minute `check_response_timeout_minutes`. **#166 (E1) must restore it** once the Windows jobs report on the queue again, and its "no stale context" gate must account for this deliberate removal rather than treating it as drift.
- **The merge_group concurrency key is `github.ref`, deliberately not `merge_group.base_ref`.** `base_ref` is always `refs/heads/main`, so keying on it makes concurrent queue entries cancel one another and deadlocks the queue at `max_entries_to_build: 5`. **#164 (C1) must not change this** when it touches concurrency policy.
- **Both Windows jobs are already skipped on `merge_group`** (`if: github.event_name != 'merge_group'`); `linux-offline` is the queue gate and the Windows proof comes from the pull_request run on the exact head commit. **#162 and #210 must treat this part of their scope as done** and scope themselves to what remains.
- **GitHub-hosted `windows-2025` is a dead end for `windows-reviewer-safety` only - NOT for `windows-offline`.** The reviewer suites stalled there on 2026-09-02: the held Grok stub never observed the test's release file, both background turns ran to their 480s ceiling, and the job died at its 30-minute limit with nothing to read. Two of three hosted runs behaved that way. That evidence covers the reviewer suites alone, was never isolated from runner contention (an identical stall occurred on the self-hosted `edge-dev` host in run 33601322987), and says nothing about the long offline matrix. **An earlier revision of this line told #209 and #210 not to propose hosted images as the load-spreading lever. That instruction was wrong and is withdrawn.** `windows-offline` ran on `windows-2025` from 2026-04 until 7adaefd8 (2026-08-29) without a runner-caused failure; self-hosted capacity was added for flake *reproducibility* and as *extra* capacity, never as a replacement for GitHub's runners. Routing both Windows jobs to the single-host qualified pool on 2026-09-02 serialised the whole repository and left fourteen `verify` runs queued at once. The hosted lane for `windows-offline` is being restored in #229. Its duration on hosted hardware after the 2026-08 reviewer expansions has now been measured: run 33658549626 completed `windows-offline` on `windows-2025` in 73m23s on 2026-09-02, against 58m40s to 62m18s for the same job on the self-hosted host the same day. The 62-minute number in `verify.yml` predates the expansions and is stale; #229 replaces it with a 100-minute bound sized from those two measurements. #166 must still set the required-check ceiling from a completed hosted run rather than from either the stale figure or that bound.

`tests/test-workflow-policy.sh` enforces all of the above; a later phase that regresses one of them fails its own gate rather than reaching CI.

Also open and now likely superseded: PR #115 (`ci: stop superseded merge-group runs from starving the live candidate`, last touched 2026-08-26) attacks the same starvation from the merge-queue side. Reconcile or close it before #164.

Natural context cuts are after #160, after #163, and before #166. Use `fresh-session` and reread the next phase at each cut.

## 1. Ultimate goal

Albert runs many AI sessions against this repository at once. Today a session can spend hours rerunning or waiting for verification and still ship nothing. When complete, a normal scoped change can be checked and shipped in one sitting, failures are trustworthy, and concurrent changes converge through GitHub instead of repeatedly starting over.

The outcomes are: useful feedback in minutes; only relevant work on each change with a scheduled complete safety net; red means a real defect; merge-queue work converges; and all safety coverage protecting paid reviewer calls and local machines remains intact.

**If a step conflicts with this goal, the goal wins — stop and flag it.** Never improve a timing number by removing an assertion, hiding a failure, weakening a required check, or skipping a platform without an evidence-backed safety net.

### Success measures

- Fast workflow p50 and p90 under 3 minutes; documentation-only required CI under 5 minutes.
- Ten consecutive serial Grok and Kimi passes under realistic Windows contention, plus deliberate guarded-defect failures.
- Grok at least 191 checks and Kimi at least 203 unless a reviewed mapping preserves every assertion.
- Queue p95 open-to-merged at most 60 minutes under representative concurrency, with no indefinite overtaking.
- No undocumented third full test of an exact tree after pull-request and merge-group proof.
- Improved landed-commit versus unfinished-handoff ratio from the recorded baseline.

## 2. What this repository is

`popcre/ai-devops` is POP Creations' public backup-and-restore toolkit for a multi-model AI coding workflow. It contains Bash and PowerShell commands, reviewer safety wrappers, prompt and skill packages, machine setup, documentation, and offline verification. It is not a web application or deployed service.

- Default branch: `main`; work lands through a branch, pull request, and merge
  queue under the live repository policy.
- GitHub identity: `u2giants`; never use the DesignFlow `popcre` identity.
- Runtime: Windows developer machines and Linux, plus GitHub runners.
- GitHub is source of truth. Installation is deployment; there is no application deployment.
- Reviewer wrappers spend real money. Locks, terminal checks, bounded turns, and remote-uncertain states are capabilities, not incidental complexity.

## 3. What triggered this work

On 2026-08-27 Albert found two sessions running for roughly a day without finishing. One repeatedly ran long tests; another polled CI in ten-minute commands. The request was to repair the repository operating model, not one flaky check.

Earlier records each held part of the same failure:

- **#89:** Grok and Kimi tests flipped on the same commit because compressed wall-clock budgets, fixed sleeps, and silent polls confused machine load with wrapper defects.
- **#98:** measured run `32967607403` had `windows-offline` at 64 minutes, Linux at 9, and Windows reviewer safety at 14. Pull-request, merge-group, and `push: main` could repeat work; concurrency keys left superseded work running.
- **#112:** PR #102 rebuilt three times as changes landed ahead and took 3h02m. Faster tests shrink the window but do not remove queue invalidation.

The prior plan/handoff connected these but left partial overlap and ownerless work. #159 is now the outcome contract; completed throughput units retain their evidence, while #337 owns the nested reviewer-reliability units.

### Reproduction and measurement

- Run Grok and Kimi serially on a loaded Windows machine at an exact commit; idle is not representative.
- Measure Actions by change type and event (`pull_request`, `merge_group`, `push`).
- Record queue entry, rebuild count, completion, and intervening merges.
- Time full local verification versus selected relevant suites.

## 4. Scope

### In scope

- Reviewer synchronization/timing reliability across Grok, Kimi, and a sweep of other reviewer suites.
- `verify.yml`, a separate fast workflow, event/path filters, concurrency, and scheduled safety coverage.
- `test-all.sh`, `test-all.ps1`, selection and workflow-policy tests, and evidence artifacts.
- Required-check contexts and merge-queue settings on `main`.
- Session CI-waiting conduct, repository growth rules, and before/after measurements.

### Explicitly out of scope

- Rewriting provider behavior or changing paid-work semantics.
- Deleting, quarantining, or weakening assertions.
- General cleanup of all plans/Markdown; shared database, DesignFlow, production infrastructure, or other repositories.
- Adding an AI provider.

## 5. Current state

All #159 children start open. Earlier #89 code changed, but the holistic acceptance contract is unproven.

- `tests/test-all.sh` serially runs Bash suites.
- `tests/test-all.ps1` invokes Bash and then PowerShell, repeating Linux work on Windows.
- #89 recorded 191 Grok and 203 Kimi checks.
- Earlier Grok repairs added measured baselines and louder polling, but a six-run series still had one failure. One idle 191/0 run is not proof.
- The old handoff later named PR #142 for progress-sensitive waits but said the ten-run proof was incomplete. Re-derive current code before editing and coordinate with live work.
- Original CI measurements were 9m Linux, 14m focused Windows reviewer safety, and 64m Windows full offline.
- `main` uses GitHub rulesets, not classic protection. Ruleset `21564317` originally required `linux-offline` and `windows-offline`, used `ALLGREEN`, grouped up to five entries, and had `OrganizationAdmin` bypass. Re-read live state immediately before writes.
- This file is the only live plan for #159. The active handoff is linked above. #89/#98/#112 and the old handoff are historical, not parallel owners.

## 6. Findings and root causes

### Reviewer tests

Compressed timeouts, fixed sleeps, or deadlines derived from an early baseline let a loaded fixture miss readiness and blame the wrapper. Failures must distinguish fixture-not-ready from violated behavior.

The historical Grok poll locations were lines 148, 202, 213, 219, 295, 642, and 649; re-derive current lines. Single events can be state/event driven. Counts need bounded progress-sensitive polls with loud ceilings. Kimi remains mandatory: #89 required both suites under load, defect reintroduction, count protection, and green CI.

### Duplicate work

Linux ran Bash in roughly 9 minutes; Windows ran Bash plus PowerShell in roughly 64. Per-suite Windows timing was never recorded, so process-spawn overhead remains a lead, not proof. A safe split retains suites involving Git Bash paths, CRLF, `cygpath`, `AppData`, Windows process trees, or PowerShell. When uncertain, retain them; scheduled complete Windows Bash is the safety net.

Fast feedback belongs in its own workflow because logs can be held behind slow sibling jobs. Exact trees may also receive pull-request, merge-group, and post-merge matrices. Remove a post-merge run only after exact-tree equivalence proof. Concurrency must cancel obsolete ordinary runs without cancelling unrelated required merge-group evidence.

### Queue and session behavior

Queue rebuilds survive faster tests: another merge changes the base. Batch/group settings and merge cadence are structural levers. Reassess after runtime work and choose the least risky evidence-backed lever.

Even perfect CI does not prevent repeated local full-suite runs or blind polling. Targeted selection and an event-aware waiting rule directly address the two triggering behaviors.

## 7. Rejected approaches

These are locked unless new evidence invalidates their reason.

1. Quarantine/allowed-to-fail lists: divergent output formats could hide real regressions.
2. Delete assertions or merely inflate timeouts: symptom suppression that can allow early-return/double-billing defects.
3. Six-plus-six-plus-three sharding: multiplies runners before removing duplication or measuring bottlenecks.
4. Fast lane beside long jobs: useful logs can remain hostage to the slow run.
5. Universal harness before change-aware CI: selection does not depend on normalized output; migration adds many long runs.
6. Adopt Grok locks across providers: policies/signatures differ; GLM waits while Grok can refuse.
7. Treat faster tests as queue proof: it does not remove base invalidation.
8. Remove all `push: main` verification by assumption: exact-tree and safety-net proof are required.
9. Infer no protection from classic API 404: this repository uses rulesets.
10. Use stalled PR count alone: direct-to-main work makes it gameable.
11. Parallelize ten reliability runs on one machine: copies alter the concurrency being tested.

## 8. Design decisions

### Locked, 2026-08-28

- One outcome parent (#159), one nested reviewer programme (#337), independently verifiable coding children, and final cutover #166; #89/#98/#112 are historical sources.
- Preserve assertions/capabilities; fix reliability before required-check renaming.
- Separate fast workflow; coarse categories now; keep `skills/` verified.
- Scheduled complete matrix retains every Windows Bash suite; current complete
  mode partitions that full inventory over five independent hosts.
- Ruleset cutover runs last and preserves `OrganizationAdmin` recovery.

### Bounded implementer judgment

- Windows-sensitive suites meet the criteria in §6; when uncertain, keep them.
- Remove/narrow post-merge work only for an exact duplicate tree.
- Choose the smallest queue lever reaching p95 without reduced coverage.
- Repair similar reviewer races within #160 when bounded; otherwise create a named sub-issue before closing it.

The user authorized this holistic plan and issue reorganization. The current
#394 release decision is recorded in section0 of the linked continuation
handoff: preserve legacy answers while withholding approval authority when
original error evidence is missing. Safety reduction or production
infrastructure changes require new authority.

## 9. Execution plan

At the end of every phase, re-read every downstream phase through final #166
and #159 closure, together with the reviewer programme plan. Record any changed
assumption, interface, identifier, authority or evidence before proceeding.
September 14 continuation: the reviewer-sequence handoff records #397 first.
PR459 resolved the separate merge-policy blocker; PR460's complete-mode
partition and PR461's launcher repair have landed. The first partitioned run
completed all75 Bash and18 PowerShell suites within existing bounds, exposing
two failures repaired in merged PR462 at e2985684. Repaired complete run34905839047
passed on the identical Git tree:75 Linux suites, all75 Windows Bash and18
PowerShell suites, and the completed hosted reviewer fallback. Serialized
installation, exact source hashes and ordinary installed preflight passed.
#397's recovery slice is accepted; the parent programme remains open.
The #396 consumer preparation exactly matches merged shared-db PR2750 and must
not be reimplemented. GLM5.3's #394 legacy-Qwen recommendation still needs the
documented owner decision; #271/#398 and final #166/#159 gates remain distinct.
Historical references
below to an unsplit complete matrix describe the baseline, not a prohibition on
the reviewed complete-mode partition: preserve all coverage and require actual
full hosted completion before accepting that repair. #166 consumes completed
measurements, not the proposed partition or its local fixtures.

### Phase A — behavior and reliability

#### A1. #165 — waiting and growth rules

**Targets:** `AGENTS.md`, affected `templates/system/` and shared guidance, policy tests.

**Change:** require bounded event-aware CI waits, useful independent work during long checks, actionable failures, and justification/reuse before new top-level plans, workflows, or copied infrastructure.

**Gate:** a fresh session can tell how to wait and where new infrastructure belongs; focused policy evidence and origin/main commit are recorded.

#### A2. #160 — deterministic reviewer safety

**Targets:** current Grok/Kimi suites, shared timing helpers, other reviewer suites found by sweep.

**Change:** separate readiness from behavior; use event/state waits for single events and bounded progress-sensitive polls for counts; do not merely raise multipliers. Coordinate with live reviewer work.

**Gates:** ten serial loaded Windows passes for each suite; injected early-return/cancellation/locking defects fail; counts at least 191/203; exact-commit CI green; evidence under `tests/verification/reviewer-reliability/`.

Use `fresh-session` after #160. At #160 closeout, reread every downstream
phase through #166, report any plan drift, and update the remaining phase specs
before handing off.

### Phase B — fast and non-duplicative verification

#### B1. Baseline once

Create `tests/verification/repo-throughput/baseline.md` plus machine-readable data where practical. Record job/suite timings by event/change type, SHAs, runner, queue rebuilds, and landed-versus-handoff outcomes. Include run `32967607403`, PR #102, and fresh samples. Gate: every §1 metric has a current reproducible baseline or an explicit API limitation.

#### B2. #161 — fast workflow and coarse filtering

**Targets:** new workflow, `verify.yml`, `test-workflow-policy.sh`, fixtures.

**Change:** separate an always-required hosted-Ubuntu syntax/policy classifier
that always reports in under three minutes; use its output to skip long jobs for
the narrow prose-only allowlist rather than top-level `paths-ignore`; never
ignore `skills/`. Keep scheduled and manual matrices complete. For merge-group
events, run the short compatibility gate that #162 and #164 must prove instead
of automatically repeating the full pull-request matrix. Until #209 qualifies
independent hosts, serialize every EDGE-DEV Windows job through one shared
job-level concurrency group with cancellation disabled; after #209, route work
only across qualified independent physical hosts. Add a manifest proving all 61
Bash and 17 PowerShell suites are assigned exactly once before #162 or #163
narrows platform or local selection.

**Gates:** the classifier is the stable required context and always reports;
fast p50/p90 under 3m; docs-only under 5m without a stuck required context;
skills/code still verify; scheduled/manual matrices remain complete; the
merge-group compatibility gate is proven by #162/#164; shared EDGE-DEV
serialization prevents overlap before #209 and qualified hosts provide physical
isolation afterward; the suite manifest has no omissions or duplicates.

#### B2a. #209 — independent Windows runner pool

**Targets:** three supported Windows hosts, canonical bootstrap/verification,
runner labels/groups, security and capacity evidence.

**Change:** qualify one runner per independent physical host, keep ordinary CI
off any machine that is not a qualified pool member - which EDGE-DEV is being
onboarded to become, not retired from - prove restart/update/cleanup/dependency
parity, and retain fork-approval safety. Do not commit private machine inventory.

**Gates:** three hosts pass qualification; taking one offline leaves visible
working capacity; jobs distribute across physical hosts; setup is recoverable
and idempotent. Required-check changes remain #166-last.

**SUPERSEDED 2026-09-03 by a two-host pool - read this before the block below.** `edge-dev-win` was qualified and admitted alongside `EDGE-RUNN-ENVY`, and the reboot/failover proof passed on both hosts: each recovers unattended after a reboot, rejoins the pool with nobody signed in, and has independently carried a complete `windows-reviewer-safety` job while the other was out of the pool. The three consequences recorded on 2026-09-02 resolve as follows.

- **B2a's own gate is met in substance, not in the original number.** "Taking one offline leaves visible working capacity" is now proven in both directions. The literal "three hosts pass qualification" is NOT met and should be read as the two-host result plus a deliberately parked third: `EDGE-ALIEN` sits on `ai-devops-windows-paused` and was placed **on ice by the owner on 2026-09-03**. Do not treat the missing third host as an open engineering task; it is an owner-held decision.
- **#210 is unblocked.** It was sequenced behind "a real second host", which now exists. Its scope reduction from drift item 3 still applies.
- **#166 is no longer blocked by pool depth,** but the dead-pool detection gap it depends on is only just addressed: the [#222](https://github.com/popcre/ai-devops/issues/222) watchdog is implemented in [#245](https://github.com/popcre/ai-devops/pull/245) and needs its `RUNNER_POOL_READ_TOKEN` secret configured before it actually reports. #166 must not promote a self-hosted-only job to a required check until that watchdog is live and green.

The 2026-09-02 block is preserved below for its reasoning; where the two disagree, this note wins.

**Single-host consequence, recorded 2026-09-02.** The qualified pool currently
holds exactly one host. Three downstream phases assume more than one and must not
be started on the assumption that a second is arriving on an engineering
timetable:

- **B2a's own gate** ("three hosts pass qualification", "taking one offline leaves
  visible working capacity") cannot be met today. `EDGE-ALIEN` is blocked on an
  external IT decision about SentinelOne exclusions, not on work in this repo.
- **#210 bounded parallel Windows verification** has nothing to parallelise across
  until a second host qualifies. Sequence it behind a real second host, not behind
  #209 merely being open.
- **#166 required-check cutover** must not promote a Windows job to a required
  check while the pool is one host deep. A dead single host leaves those jobs
  *queued*, never failed, so merges would block silently with no red signal. The
  detection gap is [#222](https://github.com/popcre/ai-devops/issues/222); the cure
  is a second qualified host.

**End-of-phase drift check:** before handing off or closing #209, reread every
downstream phase from B3 through the final #166 cutover. Report and update any
assumption, interface, identifier or sequencing rule that #209 changed or
invalidated; do not leave that discovery only in chat.

**Drift check performed 2026-09-02, B3 through E1.** Five downstream assumptions
changed. Each is corrected in place below and in the STATUS row for #209; a
later session must not re-derive them.

1. **EDGE-DEV is not being retired, and this phase's own change statement is
   wrong.** B2a says "move ordinary CI off the daily-use EDGE-DEV machine". The
   owner has directed the opposite: `edge-dev` is to be onboarded into the
   qualified pool, because the pool needs more than one host. Read that clause
   as "move ordinary CI off a machine that is not a qualified pool member", not
   as retirement. Every reference to EDGE-DEV retirement in this plan and in the
   #209 STATUS row is withdrawn.

2. **The self-hosted pool is additive, not a replacement, and the Windows work
   is now two lanes.** `windows-offline` runs on GitHub-hosted `windows-2025`
   where concurrency is unmetered on a public repository; `windows-reviewer-safety`
   runs on `ai-devops-windows-qualified` so a timing flake can be reproduced on a
   known physical machine. B2a's gate "jobs distribute across physical hosts"
   therefore applies to the self-hosted lane and to overflow, not to all Windows
   work. Routing both lanes to the pool serialised the repository and is not to
   be repeated.

3. **#210 (B5) loses most of its target set.** "Divide every Windows-required
   suite into explicit balanced sections only on independent hosts" was scoped
   when both Windows jobs sat on the pool. With `windows-offline` hosted and
   unmetered, sectioning it buys wall-clock, not capacity, and it needs no
   independent hosts at all. Scope #210 to the self-hosted reviewer lane plus any
   measured wall-clock case on hosted, and keep its existing sequencing behind a
   real second qualified host rather than behind #209 being open.

4. **#166 (E1) inherits one measurement and one relaxed risk.** It must set the
   restored `windows-offline` required-check ceiling from a completed hosted run,
   never from the stale 62-minute figure. Against that, the single-host
   queue-forever risk recorded above no longer applies to `windows-offline`:
   hosted capacity means a dead pool cannot leave it silently queued. That risk
   still applies in full to any self-hosted-only job promoted to required, which
   remains gated on a second qualified host and on [#222](https://github.com/popcre/ai-devops/issues/222).

5. **#162 (B3) should expect its line-ending gate to disagree with the working
   tree.** The index is LF throughout, so `git ls-files --eol` passes, but a
   Windows checkout materialises many files as CRLF and `tests/test-line-endings.sh`
   fails locally on that drift. B3 must treat the index as the contract and state
   which of the two it is asserting, or it will chase a defect that does not exist
   in the repository.

**Drift check performed 2026-09-03, B3 through E1, at #209 closeout.** Reread every downstream phase against the two-host result. Nothing in B3, B4, B5 or E1 is invalidated by it beyond what is already recorded above; the five corrections from 2026-09-02 all still stand. Two sequencing rules change, and one new dependency appears:

6. **The "behind a real second qualified host" gate is now satisfied,** so #210 may be scheduled on its merits. Its target set stays reduced per item 3 - the self-hosted reviewer lane plus any measured wall-clock case on hosted.

7. **E1 (#166) gains a dependency on the #222 watchdog being live,** not merely open. Pool depth is no longer the constraint; silent-queue detection is. The watchdog exists in [#245](https://github.com/popcre/ai-devops/pull/245) but is inert until its `RUNNER_POOL_READ_TOKEN` secret is set, and an inert watchdog is exactly the invisible failure #166 must not build on.

8. **Reboot recovery is a two-part property, and CI health does not prove it.** The first `EDGE-RUNN-ENVY` reboot returned the runner to `online` in about two minutes while leaving the host administratively unreachable - Tailscale was not in unattended mode, so nothing could SSH or RDP in until someone signed in at the keyboard. The runner reaches GitHub over the ordinary internet, so a green pool says nothing about whether the machine can still be administered. Both current hosts are now fixed and reverified by a second reboot. **Any future host must prove unattended *administrative* recovery, not just unattended CI recovery, before admission.**

#### B3. #162 — duplicate platform/event work

**Targets:** `test-all.ps1`, Bash classification, workflow event/concurrency expressions, EOL policy, evidence.

**Change:** time suites, run only Windows-sensitive Bash ordinarily, keep complete scheduled set, inject a Windows defect, prove exact-tree equivalence before narrowing post-merge runs, and correct concurrency identity.

**Gates:** before/after timings; injected defect caught; no undocumented exact-tree third matrix; obsolete ordinary runs cancel without destroying merge-group evidence; `git ls-files --eol` proves line endings.

**Completion note (2026-09-08):** Pull requests now run the measured 23-suite
Windows-sensitive Bash set plus all 18 PowerShell suites on the hosted lane;
scheduled, manual, qualification, and no-argument runs remain complete. The
Codex/Grok early-signal repeat remains explicitly owned by #260. The evidence
artifact above records timings, injected defects, event/concurrency behavior,
line-ending proof, and complete-suite results. The downstream B4 through E1
specifications remain valid: #210 consumes this mapping and timing baseline,
#164 keeps the existing merge-group compatibility gate, #167 is now unblocked,
and #166 remains last.

#### B3a. #260 — fail-closed reviewer-lane deduplication

**Completion note (2026-09-09):** Ordinary pull requests run Codex and Grok on
the qualified reviewer lane only. The hosted matrix begins its remaining work
in parallel, while a hosted watchdog releases a `windows-2025` fallback if the
self-hosted job is skipped, fails, misses a 10-minute start deadline, or misses
its 42-minute completion deadline. Scheduled, manual, qualification, and direct
no-argument runs remain complete. Timing and injected-failure evidence is in
[`tests/verification/repo-throughput/issue-260-reviewer-overlap.md`](../../tests/verification/repo-throughput/issue-260-reviewer-overlap.md).

#### B4. #163 — local selection

**Targets:** `test-all.sh`, new `test-selection.sh`, developer guidance.

**Change:** `--only <pattern>` and coarse `--changed-since <ref>`; no args remains complete; invalid/unexpected empty selections fail loudly.

**Gates:** no args all; `--only grok-review` one; docs-only no long suite with clear message; representative bin/skills/workflow/PowerShell/test changes select documented categories.

Use `fresh-session` after #163.

#### B5. #210 — bounded parallel Windows verification

**Targets:** #161 suite manifest, #162 timings/classification, #209 qualified
hosts, stable aggregate reporting.

**Change:** divide every Windows-required suite into explicit balanced sections
only on independent hosts, preserve every assertion, and publish one stable
aggregate result. Scheduled full coverage remains the backstop.

**Gates:** every suite appears exactly once; injected defects fail the aggregate;
no ordinary section has p90 above 20 minutes without a named bounded exception;
runner-minutes, wall time, queue waste and failure-detection time improve.

**Completion note (2026-09-09):** An ordinary pull request now runs the
Windows-sensitive lane as four declared, balanced sections on four independent
GitHub-hosted machines, and one aggregate job keeps the stable name
`windows-offline`. The reviewer lane is deliberately left as #260 built it: the
qualified pool resolves to one host, so sectioning it would be apparent
parallelism on a single machine, and it already finishes in about nine minutes.
Measured worst section is 18.3 minutes against the 20-minute bound, down from a
60-63 minute job; `test-ai-kimi.sh` at 1,098 seconds is the named bounded
exception that sets the floor and is the reason three sections were rejected.
Hosted runner-minutes rise about 0.6 minutes for three extra checkouts, which
are unmetered on a public repository. Coverage is enforced at run time, not only
in a policy test: a section runs only if the declared sections reconstitute the
lane exactly, and a bad mapping exits 2. Scheduled, manual, qualification and
no-argument runs pass no section and remain the complete backstop, and #260's
fail-closed reviewer coverage is untouched. Timings, the section mapping and
injected-failure evidence are in [`tests/verification/repo-throughput/issue-210-windows-sections.md`](../../tests/verification/repo-throughput/issue-210-windows-sections.md).
#166 remains last and can require `windows-offline` without knowing how many
sections exist.

### Phase C — convergence and cutover

#### C1. #164 — merge-queue convergence

**Targets:** live ruleset/queue settings, measurements, coordination guidance only if cadence is the least-risk lever.

**Change:** remeasure after Phase B; if p95 exceeds 60m, change the smallest supported lever among batch/grouping, concurrency policy, or merge cadence.

**Gates:** representative queue/rebuild/intervening-merge data; p95 at most 60m; no indefinite overtaking; prior values recorded for rollback.

### Phase D — consolidation that must follow the throughput foundation

These were named follow-ons in the old plan. They remain inside parent #159 so they cannot become ownerless, but their dependencies prevent them from delaying the first usable throughput improvements.

#### D1. #167 — shared offline test harness

**Targets:** duplicated Bash test helpers, suite reporting, and per-suite mapping only where coarse selection evidence justifies it.

**Change:** normalize test infrastructure in bounded batches without changing assertions. Do not begin before #161–#163.

**Gates:** before/after assertion maps, injected failures, complete scheduled matrices after every batch, and measured value before adding per-suite mapping.

#### D2. #169 — shared provider-wrapper infrastructure

**Targets:** duplicated helpers across Grok, GLM, Kimi, and Qwen plus provider-specific safety tests.

**Change:** first resolve whether GLM, Kimi, or Qwen can double-bill without Grok's `remote-uncertain` protection. Then extract only byte-equivalent or behavior-proven infrastructure; preserve distinct lock wait/refusal policies.

**Dependencies:** #160 and #163. **Gates:** explicit paid-work uncertainty/terminal tests, unchanged provider policies, and exact-head independent review for each safety batch.

#### D3. #168 — root plan backlog consolidation

**Targets:** root `plan_*.md`, their issues, router entries, and matching handoffs.

**Change:** inventory by live issue/completion/successor; preserve unique decisions; retire only proven complete or fully superseded plans. Count reduction is not the goal.

**Dependencies:** #165. **Gates:** every remaining plan has live ownership/current STATUS/discoverability; every retirement has evidence and preserved decisions; no issue points only to a deleted plan.

### Phase E — final cutover

#### E1. #166 — cutover and final proof

**Targets:** live ruleset or successor, final job names, throwaway PR, plan/handoff, final evidence.

**Change:** repoint required contexts only after names stabilize; preserve history protection/admin bypass; remove stale contexts; record final comparison.

**Gates:** throwaway PR reports every required context and enters/merges through queue; no stale context; recovery proven by recording pre-cutover ruleset values (contexts, OrganizationAdmin bypass actor, and batch settings), verifying the bypass actor live on the effective ruleset, and citing #164's already-evidenced injected-failure and recovery cycle—#166 injects no new deliberate ruleset break; §1 measures recorded from existing run data and queue timeline events with no dedicated sampling campaign; all children and #159 close; active handoff retires in completion commit.

## 10. Tests required

| Test/artifact | Required behavior |
|---|---|
| Grok/Kimi reviewer suites | Loaded serial stability and injected-defect failure; counts protected |
| Other reviewer suites | No equivalent fixed-sleep/silent-ceiling left undocumented |
| `tests/test-workflow-policy.sh` | Separate fast workflow, path policy, schedule, event/concurrency shape |
| `tests/test-selection.sh` | No-arg, `--only`, `--changed-since`, invalid, expected-empty cases |
| PowerShell suite | Windows selection plus complete scheduled fallback |
| EOL checks | Executable in actual shell; `git ls-files --eol` |
| Reviewer reliability artifacts | Exact SHA, machine/load, ten serial runs, counts, injection |
| Throughput artifacts | Baseline/final timing, events, rebuilds, p95, outcomes |
| Throwaway PR | Required contexts, queue admission, recovery path |

Run full offline verification before each code child lands. #165 includes an
executable policy test and therefore uses the normal code-change checks, not the
documentation exception.

## 11. Constraints and gotchas

- Read current `AGENTS.md` and routed docs at each child start.
- Work on a task branch and merge through a pull request; stage only owned
  files; verify Git identity; never force-push.
- Inspect concurrent changes before pull/merge/commit/cleanup.
- Use Git Bash for Bash checks on Windows; PowerShell `bash` may invoke WSL.
- Re-read exact live rules, bypass actors, contexts, and target before every ruleset write.
- A required context naming a deleted job blocks every merge; cutover last.
- Verify remote PR state if `gh pr merge` reports only local worktree cleanup failure.
- Keep fast workflow separate; do not use job-level `continue-on-error` for safety.
- Run reliability repetitions serially per machine.
- One green run, a PR description, or a bare count is not evidence.
- Exact-head independent review is required for reviewer safety path changes.

## 12. Access and environment

- Repository `https://github.com/popcre/ai-devops`, branch `main`.
- Verify GitHub CLI identity before writes.
- Local Windows evidence records hostname, SHA, and concurrent load.
- Offline tests need no secrets. Paid probes use 1Password vault `vibe_coding` by item title only.
- No application URL or production database. Machine config under `/etc/ai-devops/` is not source.

## 13. Definition of done, risks, and open questions

### Definition of done

- [ ] Every registered #159 child is closed with acceptance evidence; #337 additionally requires every nested child and #398's maintenance proof.
- [ ] Focused plus full offline tests pass; exact Git identity checked.
- [ ] Task-owned commits are on `origin/main`; live workflow/ruleset changes are proven.
- [ ] Baseline/final evidence is under `tests/verification/repo-throughput/`.
- [ ] No assertion, platform capability, recovery bypass, or paid-work safety is lost.
- [ ] #159 closes only after all children/final measures; active handoff retires in completion commit.

### Risks and rollback

| Risk | Prevention | Rollback |
|---|---|---|
| Stale context blocks merges | Cutover last; throwaway PR | Restore recorded context list via admin bypass |
| Platform split hides defect | Conservative list; injection; schedule | Restore complete ordinary Windows Bash |
| Event filter skips distinct tree | Exact-tree proof | Restore prior trigger |
| Concurrency cancels queue evidence | Event/PR identity; observe queue | Restore prior expression |
| Reliability fix weakens tests | Counts, injection, review | Revert focused commit; reopen #160 |
| Queue tuning reduces safety | Never drop required coverage | Restore recorded ruleset values |
| Session collision | Read claims/handoffs/PRs | Stop and coordinate; never overwrite |

### Open questions

No owner decision blocks work. Evidence-bounded questions are the exact Windows suite list, whether post-merge proves a distinct tree, the least-risk queue lever, and whether other reviewer suites share #89's pattern.

### Mandatory self-audit

1. **Could a new session execute without chat? Yes.** §§2–6 establish repository, incidents, source obligations, state, and causes; §9 gives targets, dependencies, and gates.
2. **Is all material background/rejected reasoning preserved? Yes.** §§3, 6, and 7 carry #89's Grok/Kimi contract, #98 timing/event/cancellation, #112 queue criteria, session failures, and dead ends.
3. **Can the goal guide a wrong step? Yes.** §1 makes trustworthy safety coverage the controlling rule.

All 13 sections are present. Locked/bounded decisions, scope, tests, environment, risks, landing proof, issue ownership, STATUS evidence, and handoff links are explicit.
