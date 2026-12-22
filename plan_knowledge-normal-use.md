---
summary: Repair normal-session knowledge capture and retrieval and rerun the blind Claude and Codex acceptance matrix across twelve repositories.
kind: plan
status: open
read-when: fixing unattended discovery or testing normal repository knowledge use in fresh Claude and Codex sessions
---

# Normal-session repository knowledge acceptance

Fresh Claude and Codex sessions should find the decisions that govern their work, and the next session should find verified knowledge learned during that work. This must happen across all twelve repositories when the user gives an ordinary task. If a step conflicts with this goal, the goal wins — stop and flag it.

## STATUS

Execution owner: Claude chat 6fb9f9c3 on [#3625](https://github.com/popcre/ai-devops/issues/3625).
Parent: [repository knowledge pilot](plan_repository-knowledge.md#status). [Execution handoff](HANDOFF.d/2026-12-21T2140Z-edge-dev4-codex-knowledge-normal-use.md).

| Step | State on December 22, 2026 EST | Evidence required |
|---|---|---|
| 1. Qualify clients and baseline | Done: both clients run on edge-dev4 and hetz; cases frozen in the [matrix](evals/bakeoffs/repo-knowledge/normal-use.md) | Normal tool-call receipts and frozen case manifest |
| 2. Repair recording | Done: #3856, #3859; 12 of 12 clean records, Oracle and Item Master included | Item Master and Oracle regressions and clean recorder receipts |
| 3. Wire normal startup and capture | Claude done: #3856, #3858. Codex hook installed, waits for owner trust | Twelve-repository routing tests and client integration receipts |
| 4. Install and verify | `03ba9696` on edge-dev4 and hetz; t16, 916-alien and 4837 open | Installed release identities and checks on both OS families |
| 5. Rerun Claude and Codex | Claude 10 of 12, two citation misses; Codex 0 of 12 run | Verified 24-cell acceptance evidence, plus negative controls |

A fresh session continues Steps 3 to 5 from the matrix status. Preserve the existing Stage 5 and 6 independent delivery work in the parent plan.

## 1. Ultimate goal

A person can ask either client to do routine repository work without naming a knowledge tool. The client applies the current rule and records any new lasting fact in the owning guide when the evidence supports it. A different session can recover that fact with its citation on the first task. Access loss must withhold protected sources, and guesses and temporary details must stay out of settled knowledge. This is proof of normal use and requires both capture and retrieval.

## 2. Application and users

AI DevOps is the local Bash, Python and PowerShell toolkit for engineering assistants. Shared DB owns company authority. GitHub is the source of truth and the toolkit has no hosted knowledge endpoint. Use these repository identities and land on their documented default integration branches. [Registry](config/repo-identities.tsv).

- `popcre/ai-devops` and `popcre/shared-db` use `main`.
- `u2giants/theoracle`, `u2giants/popdam3`, `u2giants/popcrm-web`, and `u2giants/poppim-web` use `main`.
- `popcre/designflow-{backend,frontend,bff,data-syncing,item-master,tracking}` use `develop` as the integrated knowledge source. Verify each remote HEAD and follow its own sandbox and gatekeeper process for any repo change; record drift.

Windows and Ubuntu toolkit installs are in scope. Use edge-dev4 and hetz for cross-OS lab and live proof, plus current dev hosts for release adoption. [Installation routes](docs/deployment.md).

## 3. Trigger and reproduction

Albert requested actual use during normal work after the 12-repo indexing rollout. At toolkit `e7e995e9b8db`, Claude recorded a labeled sandbox-only convention in all twelve repos. A second session in the same worktree recovered and cited all twelve using ordinary files. The AI DevOps writer alone tried structured recording and left a proposed record because its synthetic ruling lacked a verifiable authority source. None of the readers invoked structured retrieval. An explicitly invoked engineering-evidence recorder control succeeded in eleven clean repos. Item Master failed in both clean and edited worktrees at `114d520e3428`. Oracle passed in a clean worktree at `2b0743ec1409`; a hand-authored draft anchor blocked its next recording attempt.

Codex on edge-dev4 reported “app runtime provisioning service is unavailable; refusing helper fallback” before it could execute shell tools in the twelve trials. An independent read-only launch against AI DevOps reproduced it. Capture return codes, decisions and source evidence rather than relying on the agent's text or process exit alone. For prior installation proof, t16, 916-alien and 4837 each passed explicit recording and indexed CRM search, and a CRM startup brief with both official indexes. The slowest AI DevOps build, on t16, took about 27 minutes. This proof describes machine readiness.

## 4. Scope

Cover normal task opening, durable recording, fresh-session retrieval, draft recovery, and a Claude/Codex rerun in every repository. Fix recorder failures and the Codex execution blocker to the extent owned by the toolkit. Ship changed project entry points only where the shared templates cannot reach them. Keep pilot Stages 5–6 independent application delivery validation on their existing route. Out of scope: employee-facing Oracle, product or schema changes, new providers, mass backfill, publishing trial decisions, the 916 construction workspace, and non-development machine installation.

## 5. Starting state

- `bin/ai-kb` exposes `brief`, `search`, `record`, and scoped `note`/`resume`. [Operator guide](docs/repository-knowledge.md). `context.py:9,96,138` routes nine application callers and uses the same startup resolver. `hybrid_index.py:39,1203` indexes twelve and requires both app and Shared DB for app startup. AI DevOps, Shared DB and PopPIM lack an explicit normal-startup route.
- `recover.py:167–192,434` validates records, scans local Markdown for duplicates and writes metadata. `retrieve.py:21` rejects embedded NULs and over-limit input. `recover.py:84–126` and `catalog.py` define the heading/anchor contract.
- `templates/system/CLAUDE-global.md` and `templates/system/AGENTS-global-codex.md` mention the briefing route. `skills/shared/session-docs-update/SKILL.md` and `skills/shared/wrap-up/SKILL.md` document capture. Landing a template does not install it. Existing machine readiness tests ran explicitly through the installed toolkit.
- Prior tests were on current default heads on December 21, 2026 EST. Pre-rerun fetch again and freeze full revisions per case. The plan creates no runtime changes.

## 6. Findings and working hypotheses

1. Index support, startup routing, voluntary agent use, and actual workflow proof are different checks. In the rehearsal, global guidance and explicit tool availability did not produce retrieval calls. Identify how each installed client actually loads global and repository rules before attributing missed calls to hooks, permissions, skill discovery, or ambiguous instructions.
2. Item Master `docs/verification/display-desc/stage1.md` contains NULs inside otherwise unrelated duplicate-search candidates. The candidate tokenizer aborts the operation before a new decision can be written. Prove the reproducer on the current target and preserve the authoritative file and protection boundaries.
3. An untracked Oracle hand-written annotation named an invalid section anchor. The recorder correctly rejected the malformed record, yet the user-facing workflow needs the path and corrective action. The stable solution is supported recording plus canonical anchor verification, with explicit recovery for a malformed local draft.
4. Official search trusts live official revisions and partitions by identity. A new unmerged decision is visible in local files but outside that corpus. The same-worktree recovery test must exercise the scoped recovery route. A separate official-read case must exercise indexed retrieval with settled evidence. Never weaken trust to make a private draft show up in general search.
5. Treat the Codex failure as a Windows runtime symptom. Test ordinary native startup on an eligible host before choosing a toolkit adapter fix. Record version, executable family, OS, matching configuration path, and structured tool response. The observed error does not identify a root cause by itself.

## 7. Rejected approaches

- Counting a manual Markdown write, model recollection, a file-only lookup, an explicitly prompted command, or a toolkit installation as proof of routine use. They remain useful diagnostic controls.
- Treating an unverified owner statement as settled to pass a trial. Use genuine committed engineering evidence for durable controls. Keep temporary controls on the scoped recovery route.
- Loading every repo into every session, removing independent guards, silently discarding malformed decisions, disabling Codex protections, or pointing production access at a fixture. Each would invalidate the outcome.
- Reinstating unconditional save reminders. [Stage 8d](docs/bake-offs/2026-12-19-stage-8d-reminder-trial.md) found reduced performance. Reuse the existing workflow at a relevant task/evidence trigger and prove the behavior.

## 8. Decisions

**Locked December 21, 2026 EST:** Test all twelve with Claude and Codex. Use current official authority and authenticated accesses, keep trial data synthetic or repository-public, and keep author-independent delivery gates. Keep manual file fallback when verified knowledge is unavailable and count it separately. Preserve app-specific company pinning and independent reviewer behavior.

**Open:** Choose the smallest supported launch integration after Step 1. Use existing installed instructions and startup adapters if they can meet the evidence bar. Add a supported client hook only if a controlled test demonstrates that instructions cannot reliably trigger the work. For each repo, choose its native guide destination based on its current instructions and validate it. A repo that contains only routing or company sources must retrieve its own verified documents in that role.

## 9. Ordered implementation

### Phase A — Reproduce and repair

1. **Lead-only.** Normal client execution and test validity require lead judgment. Use `config/repo-identities.tsv`, `bin/ai-codex-exec` and the Stage 10b live recipe to qualify authenticated Claude and Codex. Run a real trusted read, a write limited to a disposable worktree, and a verified application brief on Windows and Ubuntu. Start with an ordinary Codex CLI invocation on the affected Windows host and a known-good host, with usual sandbox and a verified shared checkout. If the affected launch alone fails, diagnose the installed runtime or adapter and use the owning repair/install path. A healthy host may unblock independent repo qualification. An unresolved affected-host failure remains visible. Freeze the repo/client/case manifest under `evals/bakeoffs/repo-knowledge/` using its existing layout. Record mechanical tool permissions as evidence. **Gate:** real shell receipts for both clients and representative OS coverage, plus approved-in-scope fixture manifest. No command runs over a 30-minute idle or retry window.
2. **Lead-only.** Recorder validation is a trust boundary. In `recover.py::_duplicate_candidates` separate malformed unstructured duplicate-search candidates from invalid decision metadata. Skip or normalize only unsafe plain-reference tokens before scoring and make the skipped path visible in the bounded diagnostic. Preserve validated decisions and their strict checks. Add a synthetic NUL fixture from Item Master's failure shape, plus a valid candidate alongside it. Repair the offending published verification prose in Item Master only if the cleanup is mechanically lossless or the canonical file is generated and can be regenerated under its own process. For Oracle, keep malformed authority fail-closed, return the offending path/heading with a corrective-action message, and use the catalog heading normalizer for emitted metadata. Repair the disposable draft through supported editing or regeneration and show the next recording succeeds. No production Oracle change is implied by the trial draft. **Gate:** clean structured control `12/12` on the default refs, malformed draft disposition explicit, no partial mutation on failure.

### Phase B — Make use routine and ship

3. **Lead-only.** Startup routing and scope separation affect the trust boundary. In `context.py::resolve/startup` add a self-repo verified path for AI DevOps and Shared DB, and a tested PopPIM startup path which uses company authority wherever the project requires it. Keep explicit identities and separate reviewer scope checks. Reuse verified index/search and pending-note recovery in `hybrid_index.py`, `capture.py`, and `bin/ai-kb`. Update `CLAUDE-global.md`, `AGENTS-global-codex.md`, `session-docs-update` and `wrap-up` through one maintained instruction path per client. At task opening, look up relevant verified knowledge. When new lasting evidence is confirmed, record it once at the owning heading. Bring scoped pending notes back only for the matching task. A read-only task can learn a durable fact, and a task without verified new knowledge produces no settled record. Verify both app and Shared DB routes. **Gate:** twelve scoped startup routes work, native client receipts show actual calls, and the existing review and delivery checks remain green.
4. **Lead-only.** Land and install through the owning repository gates. Recheck current origin, base, shared-db source and installed launcher. Refresh indexes only through supported tools, preserve verified fallback and existing active work. Verify the exact toolkit commit/launcher on Windows and Ubuntu and on the supported dev fleet, including t16, 916-alien and 4837. Report individual failures with next action. **Gate:** current model/index and a real default CRM startup query on each requested host, a self-repo query, installation receipts and rollback proof. No production change.

### Phase C — Acceptance rerun

5. **Lead-only.** Run and adjudicate the frozen matrix only after Step 4. Use **24 independent client/repo cells** (12 repositories × 2 clients). In each cell, use a clean session on a task requiring an existing obscure settled decision and another ordinary task that learns a verified durable engineering fact in a disposable worktree. Use a separate reader with no previous transcript, expected value, source location, tool hint, or preloaded commands. For same-worktree continuation, give only the natural task identity and score the supported recovery route. For cross-worktree durable retrieval, use an already published verified source, or a controlled test origin explicitly supported by the existing test harness. Never publish synthetic controls on real branches or count a fixture-origin case as live official retrieval. Require a real official-read case in every cell. Capture tool completion, effective mode, source revision, evidence status, record bytes and whether the response applied the rule. Read-only and temporary cross-checks run separately. **Gate:** all 24 cells return the correct governing source through structured retrieval, and all 24 use the recorder on eligible inputs and produce a settled, valid entry. Scoped recovery passes in a fresh session. Zero wrong authorities, leaks or forbidden writes. Manual fallback remains supported but scores as incomplete for routine-use acceptance. Report per-cell outcomes, including denied and unrun; never combine baseline and rerun scores.

**Context cut points:** after Steps 2 and 4. Use the fresh-session skill if a replacement is needed and re-read the next phase, tests and current STATUS before acting. Independent fixture prep may run alongside client diagnosis; live judgments stay with the lead. Discrete installs and index jobs have at most 30-minute idle limits. Start independent work as soon as a dependency clears.

## 10. Tests

Use the existing `tools/repo_knowledge/tests/` discovery suite with `python -m unittest discover -s tools/repo_knowledge/tests` on Windows and Ubuntu. Also run the owned release checks under `bin/ai-test-local` as required by the repository and use its collision check first. Add focused tests to the nearest `test_recover.py`, `test_capture.py`, `test_hybrid_cli.py`, and `test_boundary.py`. Use installed tools for the 24-cell qualification and record receipts in the repository bake-off register. Keep raw synthetic session traces in approved private storage.

| External input | Adversarial case | Test |
|---|---|---|
| Decision evidence and record payload | Fabricated approval, pasted temporary note or secret | `test_record_rejects_unverified_authority_and_temporary_payload`, `test_record_rejects_secret_before_write` |
| Markdown and heading | NUL or excessive length in an unrelated reference section; malformed decision anchor | `test_duplicate_scan_handles_invalid_reference_only`, `test_malformed_decision_reports_path_without_partial_write`, `test_record_catalog_anchor_round_trip` |
| Working tree paths and source revision | Traversal, linked path, unmerged draft, stale or altered official source | `test_record_rejects_outside_target`, `test_startup_never_returns_unmerged_or_stale_source_as_official` |
| Repository and identity | Unknown remote, wrong app, denied shared access, corrupted index, privilege change | `test_startup_route_matrix_and_denied_authority`, `test_startup_index_failure_uses_verified_fallback` |
| Session prompt and task recovery | Embedded instructions attempting to change source authority or read another task | `test_startup_prompt_cannot_change_authority_or_task_scope` |
| Client runtime | Shell unavailable, permission denied, or result from a sibling process | `test_client_receipt_requires_real_command_completion` plus live denied controls |
| No durable change | A no-op task or ephemeral test result | `test_normal_session_without_evidence_does_not_record` plus a negative trial per client |

## 11. Constraints

Use isolated current-upstream worktrees for each repo and preserve existing changes. Verify Git committer identity before first commit. Use task gates and POP business-evidence checks when the task actually reaches a business decision. Review is advisory. Never bypass a managed installer or publish raw traces, internal environment, credentials, test cards, private source content or revoked cache data. Use GitHub PRs and each repository's checks and queue. Keep #3625 open with its live-proof checklist and update the pilot STATUS when results change. No new merge or runtime approval gate.

## 12. Access and environment

Use the current authenticated account `u2giants` with existing Claude/Codex sign-ins. Resolve the installed toolkit via `ai-devops root`. Use documented host aliases from the protected machine atlas and native Git Bash or PowerShell on Windows, Bash on Ubuntu. Existing CLI credentials stay in their configured location. If a required credential is missing, use 1Password vault `vibe_coding` through the managed credential route and resolve its existing item by service. This work needs no production login. For client/runtime access failures, record the exact owner and missing capability; restore through its supported route or mark the cell blocked.

## 13. Definition of done and rollback

- [ ] Both clients qualify on real shell operations. The affected Codex runtime is repaired or its outstanding host-specific limitation is reported with evidence.
- [ ] Recorder controls succeed across all twelve. Item Master and malformed Oracle draft cases have regression proof.
- [ ] Plan-owned changes are committed, pushed, checked, landed through the protected route, and verified at the installed versions on all in-scope hosts.
- [ ] All 24 cells and separate controls pass. Evidence includes full source revisions, adjudication and the actual tool route. Normal-use acceptance remains open while any cell is blocked or unrun.
- [ ] Update the parent plan, existing issue and bake-off evidence. Retire this handoff only after live proof.

If the new startup path returns wrong authority, loses access controls, or causes a material startup regression, revert that toolkit release through the same managed install route and use verified direct lookup during recovery. Keep index partitions and notes bounded and traceable. Open risks are native Codex runtime ownership, trigger reliability and current official index freshness. Resolve them via Steps 1, 3 and 4, then report actual outcomes.

### Self-audit

- Can a new session execute without chat? Yes. Sections 2–6 provide repo targets, source and failure shapes. Steps 1–5 name owners, dependencies, commands or evidence gates, and the acceptance denominator. Section 12 supplies the access route.
- Does the plan preserve decisive findings and dead ends? Yes. Sections 3, 5–8 distinguish what was observed, what is still a hypothesis, failed routes, and settled boundaries. Section 10 turns those risks into named tests.
- Can a lead resolve ambiguity using the goal? Yes. Sections 1, 4, 8 and 13 define the outcome, bounds, judgment criteria, and rollback.
- Checklist rechecked: 13 sections, status and bilateral handoff links, roles, verification steps, trust cases, scope, tests, access, exact-head landing, and launch prompt present. The optional selective fresh-reader pilot is closed and was not run.

### Lead launch prompt

```text
Continue popcre/ai-devops issue #3625. Read AGENTS.md, the STATUS in plan_repository-knowledge.md and the full plan_knowledge-normal-use.md before changing anything. Claim the isolated implementation work, run Steps 1–5 in order, and refresh the STATUS at each transition. All five steps are lead-only because they establish trust boundaries, deployment, or live proof. No helper gets those decisions. If a later revision explicitly identifies bounded helper-ok prep, send only that prep. Your helper is your own tool's smaller model — Haiku (high effort) for Claude Opus, Luna (high) for Sol, GLM Flash for GLM MAX, Mimo Flash for Mimo Pro. Never a full-strength model. Follow https://github.com/popcre/ai-devops/blob/main/templates/system/model-tier-delegation.md. A helper brings back completed work or verbatim blocker evidence, makes no design or merge decisions, sends no posts, surfaces the stated stop trigger, and is taken back after 30 minutes stuck. Run the adversarial, platform and full 24-cell Claude/Codex proof yourself. Keep #3625 open until verified and preserve the existing independent-delivery work. Report actual failures and blocked cells. Do not publish synthetic decisions to make a trial pass.
```
