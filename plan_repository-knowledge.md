---
summary: Per-repository engineering knowledge pilot for learning during work, bounded retrieval and independent decision checks across POP applications.
kind: plan
status: open
read-when: implementing, evaluating or resuming repository knowledge capture, retrieval, compaction recovery or reviewer context
---

# Engineering knowledge that survives a change of session

Help a new agent make the same correct business decision as an experienced colleague, even after the original conversation has disappeared.

## STATUS

Updated December 18, 2026 EST. All 17 supplementary misses were adjudicated
with original frozen scores preserved; an 18-run matched DesignFlow replay
resolved the Claude-versus-GLM disagreement (both matching and execution/rule
checks matter); and the 21 unstarted Antigravity paraphrase assignments ran in
a separate continuation (`10/21` frozen pass; `16/21` semantically correct on
PopCRM/Oracle/PopDAM; index still showed no gain over direct lookup). Retain
direct lookup and all existing startup safeguards.

Toolkit fixes closed indirect DesignFlow matching (`15/15` paraphrases within
3,054 bytes, `0/5` negative false positives), `ai-second-opinion review` packet
wiring, opaque pending-recovery notices preserving `d59619b7`, Windows Git Bash
scanner lookup and stale-checkout reporting across Windows and Ubuntu. Local
Item Master commits through `93bf8375` passed 18/18 real-XLSX tests and 7/7
live read-only dual-source checks, but remain unshipped while the shared
sandbox carries 14 unrelated files from `#441`. No replacement for existing
safeguards has qualified; live application proof stays open until `#446` and
CRM `#91` land and a refreshed blind suite passes with zero critical misses.

[Parent #3625](https://github.com/popcre/ai-devops/issues/3625) · [Session handoff](HANDOFF.d/2026-12-17T2358Z-edge-dev4-codex-knowledge-trials.md). See the [bake-off adjudication and continuation report](docs/bake-offs/2026-12-17-engineering-knowledge.md) and [baseline register](evals/bakeoffs/repo-knowledge/README.md). Interim guards are [shared-db #7788](https://github.com/popcre/shared-db/pull/7788) and [toolkit #3624](https://github.com/popcre/ai-devops/pull/3624). Keep startup reminders until stage 5 proves equivalent coverage.

| Stage | Issue | Depends on | State on 2026-12-18 EST | Proof required |
|---|---|---|---|---|
| [1. Map knowledge gaps and establish a blind baseline](#stage-1) | [#3631](https://github.com/popcre/ai-devops/issues/3631) | None | 🟡 Partial. Original baseline, paraphrase cohort, 17-miss adjudication and 21-run Antigravity continuation archived; Windows/Claude native coverage partial | §10 baseline suite and §9 acceptance record |
| [2. Define decision records and recover prior knowledge](#stage-2) | [#3632](https://github.com/popcre/ai-devops/issues/3632) | 1 | 🟡 Partial. Company records and 3 app guides merged; Item Master `93bf8375` passed 7/7 live read-only dual-source checks, sandbox held by `#441` | §10 catalog suite and §9 acceptance record |
| [3. Capture corrections and recover interrupted work](#stage-3) | [#3633](https://github.com/popcre/ai-devops/issues/3633) | 2 | 🟡 Partial. Local recovery, `d59619b7` company pinning and opaque pending-note startup notice verified; hookless clients and cross-host recovery open | §10 capture suite and §9 acceptance record |
| [4. Retrieve relevant decisions before work begins](#stage-4) | [#3634](https://github.com/popcre/ai-devops/issues/3634) | 2, parallel with 3 | 🟢 Verified (direct). Direct lookup restored on both hosts, `15/15` paraphrases matched (`0/5` negative false positives), SQLite rejected | §10 retrieve suite and §9 acceptance record |
| [5. Deliver context to agents and independent reviewers](#stage-5) | [#3635](https://github.com/popcre/ai-devops/issues/3635) | 3 and 4 | 🟡 Partial. Independent reviewer packet wired into `review`/`new`/`ask`; Claude hook automatic; Codex/Antigravity cooperative-only; live receiver interception awaits `#446` and CRM `#91` | §10 review suite and §9 acceptance record |
| [6. Run cross-application trials and verify rollout and rollback](#stage-6) | [#3636](https://github.com/popcre/ai-devops/issues/3636) | 5 | 🟡 Partial. Matched replay, 21-run continuation and rollback verified; expansion withheld pending `#446`, `#91` and zero-critical-miss refreshed blind suite | §10 pilot suite and §9 acceptance record |

## 1. Ultimate goal

The practical test is simple. Ask a new agent to export buyers. Without prompting about policy, it should know who counts, leave out everyone else, and explain what happens if a buyer changes companies before import. A reviewer starting with no chat history should catch the same error.

Give each repository a small, maintained guide to the application and a searchable record of its decisions. Keep the original decisions readable and versioned. Make the search index replaceable. Make capture and recovery part of normal work, including questions that never result in a code change.

This is a plan. The company business library, shared agent guidance and some release checks already exist. The complete learning and recovery process described below has not been built or proven.

Albert wants agents to acquire the relevant knowledge he carries, eventually exceed it, and never overlook a settled decision. Treat each miss as a defect. Learn during work and at closeout, and teach each fresh session what topics exist without loading the full archive. If a step conflicts with this goal, the goal wins — stop and flag it.

A row existing in a table proves presence, never permission. Preserve factual reports of invalid rows without authorizing their use.

## 2. Application and users

[ai-devops](https://github.com/popcre/ai-devops) supplies local programming instructions, command-line tools, review wrappers and deployment tooling on Windows and Linux. Developers, programming agents and independent reviewers use them across repositories. There is no hosted knowledge application or new web endpoint. Claude Code, Codex and Gemini via Antigravity are the three initial client targets. The toolkit uses Bash, Python and PowerShell. Target main by pull request. Use config/repo-identities.tsv to resolve canonical repositories and each repository's AGENTS.md to confirm its landing route.

Pilot consumers are [CRM](https://github.com/u2giants/popcrm-web) for sales contacts, [PopDAM](https://github.com/u2giants/popdam3) for artwork and licensing, [Oracle](https://github.com/u2giants/theoracle) for engineering its evidence-based operations answers, and DesignFlow for product development across frontend, backend, BFF, tracking, item master and data syncing. BFF means the service tailored to the frontend. The company rule library is in [shared-db](https://github.com/popcre/shared-db). Access to a consumer is never implied by access to this plan.

## 3. Incident and reproduction

The request on [CRM Contacts](https://crm.designflow.app/contacts) was to let sales map buyers to departments with an Excel dropdown and reimport. Version cb76889f used the general contact population and let a department selection give an unlinked person a company. All 495 tests passed, including one encoding that error. The rule had been missed. Reproduce offline with the historical [workbook code](https://github.com/u2giants/popcrm-web/blob/cb76889f/src/features/crm/buyerExcel.ts#L22-L121) and synthetic contacts in §10, never by re-deploying it. Compare df745470, which checks eligibility again at import. The live correction and 496 passing tests are prior work, not pilot acceptance.

**Second incident, 2026-12-17.** A DesignFlow analysis of 248 product types proposed invalid merchandise-group (MG) requests from existing ColdLion enterprise system rows, treated repeated labels as shared identities and directed a recipient without access to GitHub. The guide contained conflicting statements. Analysis bypassed application checks and there was no final artifact check. Reproduce offline using the Stage 1 matrix. [Division authority](https://github.com/popcre/shared-db/blob/729b5ab3/docs/business-rules/merchandise-and-product-taxonomy.md#what-each-division-produces) and skills/shared/dflow-session-start/SKILL.md:38–46 provide interim guidance. The release check at bin/ai-task-gates:1477–1478 misses work with no source edit.

## 4. Scope

Build and evaluate a small per-repository guide, authoritative links, early learning, task retrieval, interruption recovery and independent reviewer discovery. Include read-only work. Cover both missing knowledge and knowledge that was available but ignored.

**NOT in this plan** — modifying Oracle's employee-facing knowledge product, copying its data, creating a centralized private store, changing production tables, rewriting every historical document, bulk transcript mining, introducing an approval gate or assuming a new provider. No automated private memory sync. No blanket authority to publish business facts.

## 5. Starting state and evidence

Updated December 17, 2026 EST. The supplemental check found no within-limit
DesignFlow trial with all expected sections supplied at startup. Above the
limit, two workbooks still dropped valid rows with all sections supplied.
Keep the original scores and separate initial coverage, subsequent reading,
missing files, missing rows and prose judgments. No new rollout qualified.

Implementation evidence, 2026-12-17 EST. The [pilot register](evals/bakeoffs/repo-knowledge/README.md)
records the independent baseline, retrieval comparison, actual reviewer outcomes and current exclusions.
The toolkit reached Windows edge-dev4 and Ubuntu hetz through d59619b7. Both verified
the independent workspace builders and withheld warmed results after transport denial.
Managed changes #3665, #3675, #3677, #3679, #3681, #3682 and #3687 are on main.
After [#3692](https://github.com/popcre/ai-devops/pull/3692), separate installed
processes on each host restored a synthetic correction, withheld it with only
the company origin unavailable, restored it after access returned, and confirmed
explicit reconciliation. See the [current handoff](HANDOFF.d/2026-12-17T2358Z-edge-dev4-codex-knowledge-trials.md).
The shared decisions landed in 25fbbc140. Baseline register entries landed in
CRM 63aaf956, PopDAM c30ab2fbe, Oracle 0a1dcac7 and shared-db 637e66005.
The [repeat trial report](docs/bake-offs/2026-12-17-engineering-knowledge.md) separates
application-template validation from the original synthetic review criteria.
Ten company annotations and four app annotations produced stable guides. CRM c3c745c6,
PopDAM e3e9d462 and Oracle d68ce64c reached main. Company rules are tracked by
[shared-db #7832](https://github.com/popcre/shared-db/pull/7832). The DesignFlow
validator and map belong to [Item Master #446](https://github.com/popcre/designflow-item-master/issues/446).
Live PopDAM property filters separated the two licensors. The approval-portal exception
has rule evidence only. The concurrent sandbox cutover remains open.
Local Item Master commits through 93bf8375 include the independent hidden-row repair
f17da793. The assigned sandbox differs from develop on 14 unrelated files and cannot
produce a task-only release. No production data or schema changes are part of that validator.
CRM [#91](https://github.com/u2giants/popcrm-web/issues/91) covers write timing and atomicity.
The authenticated export matched the independently eligible set exactly. Live import
recognized the unchanged workbook and rejected an excluded ID before confirmation.
Successful changes were simulated only. Existing DesignFlow sandbox
filters passed five read-only checks. They do not exercise the new workbook validator.
The PopDAM live Library at 4804da74 returned distinct licensor identities and
nonoverlapping properties. Oracle item-trace checks used synthetic order lines only.

Pin these observations to [toolkit aff553f7](https://github.com/popcre/ai-devops/tree/aff553f7). Verify current line locations by symbol before editing. Existing changes were merged and installed on the originating Windows setup. Verify other installations independently.

- bin/ai-doc-health:176–237 parses four document keys and builds a document index. skills/shared/session-docs-update/SKILL.md:6–41 and skills/shared/wrap-up/SKILL.md:53–114 cover late documentation. They do not establish recovery of unrecorded decisions.
- memory/README.md:8–44 describes the separate private portable fact store, deliberate manual union, deletion markers and 12 KB or 200-line index limit. skills/shared/transcript-query/SKILL.md:1–10 and tools/transcript_store/build.py:81 describe a separate read-only segmented history search. Neither is the new authority.
- Changes #3626 and #3627 added ordinary task routing and repaired stale Antigravity skills. #3628 and #3630 added current business evidence checks. bin/ai-task-gates:1056 and :1474–1513, invoked at :1898, start tasks and check selected source changes at ship or deploy. A specific technical-only reason is allowed. This does not grade reasoning or cover chat-only answers.
- bin/ai-second-opinion:220–251 copies the target checkout. bin/ai-review-simple:721 builds review prompts. templates/review-prompt-simple.md:1–38 supplies the review contract. Neither a copy nor author-selected text guarantees discovery of sibling constraints.
- [Company map at 07d82946](https://github.com/popcre/shared-db/blob/07d82946/docs/business-rules/application-map.md#L8-L49) includes ordinary vocabulary. [Buyer authority](https://github.com/popcre/shared-db/blob/07d82946/docs/business-rules/customers-contacts-and-organizations.md#L40-L50) applies at section level. Twelve scripted client/application route checks found intended sources. They were not twelve independently solved tasks. No new retrieval program, continuous capture or full benchmark exists at this baseline.

## 6. Causes

docs/pop-business-rules-trigger-evidence-2026-09-15.md:10–36 tested selection on explicit questions. An ordinary request can omit domain terms. A misleading code name, obsolete session note or exception can appear more relevant than the controlling decision. [Earlier field selection errors](https://github.com/popcre/shared-db/blob/07d82946/docs/business-rules/unmapped-licensor-population.md#L107-L119) repeated despite existing guidance. Client lifecycle support differs (docs/harness-sensors.md:52–56). Current documentation and a stale installed skill can coexist. A scratch file in a checkout can enter a review copy. A late check cannot repair a missed decision during a long chat.

## 7. Rejected approaches

The earlier five-query SQLite exercise was diagnostic. It found buyer eligibility but missed two exact-phrase searches and ranked a portal exception first in another. No product comparison or general success rate can be inferred from that sample.

Do not load whole archives, trust unverified recollections or require the owner to review every fragment. Do not put a binary search database in Git or a synchronized folder. Concurrent edits, access boundaries and revocation need inspectable records. An always-on graph or embedding service adds operating cost before proving it solves a measured gap. Never treat a shared retrieval result as independent review. On Windows a test helper named hostname recursively started Git Bash. Preserve the function-based regression fix in tests/test-ai-adopt-globals.sh.

## 8. Decisions on December 17, 2026

**Locked for the pilot.** Keep versioned Markdown, section-level authority, one owner per decision, private-by-default capture outside checkouts, no automatic private publication, bounded task selection, immediate readback, fresh independent discovery, explicit failure states and outcome grading. Use the company library for common definitions and the provider's contract for shared engineering behavior. Oracle engineering is separate.

**Open by evidence.** Select indexing technology using §9 stage 4, adapt client integrations to observed capabilities and choose budget adjustments from pilot measurements. Identify contract owners through source and existing decisions. A new destination for restricted cross-machine material needs separate authorization. Lack of one does not stop the local pilot.

Gemini 4 Carbon High received the owner's four answers verbatim, examples of failures, safeguards, evidence limits and access constraints before seeing my proposed design. It independently favored structured Markdown, a derived SQLite index, direct links from code and data to governing decisions, and short briefs for agents and reviewers.

I agreed about the decision structure and retrieval order. I challenged its assumption that the repositories were private, keeping notes inside a working directory, guaranteed recovery without reliable client support, and choosing SQLite before measuring it. Gemini accepted the revisions. I accepted its conditions on public and restricted storage, detecting outdated source copies, rescuing abandoned records and checking outbound material.

A fresh Codex reviewer requested four changes. Those became immediate save and readback, independently scored outcomes, reviewer discovery when a summary omits a rule, and revocation tests after data has been cached. The reviewer relied on the supplied evidence rather than independently inspecting the source. It approved the revised design. Gemini confirmed agreement and added safeguards for saved reviewer copies and a single independent review. No material design disagreement remained.

This agreement concerns a measured pilot. The team still has to prove the client-specific recovery behavior, the accuracy and cost of retrieval, the ownership of each cross-project contract and the safety of restricted information. It does not authorize new cross-machine storage for private material.

## 9. Execution

Each stage is a natural session cut. Before each one read STATUS, its issue, downstream stages and the current sources. Run fresh-session at a cut and preserve the last green revision, new findings and next failing case in the same issue. The lead owns decisions and verifies helper output. All new paths below are relative to ai-devops unless a consumer is named. Use Python standard library modules under tools/repo_knowledge and one thin bin/ai-kb entry point with Windows launcher registered through config/machine-tools.tsv. Test with Python directly before installation. Do not edit installed launchers. Every stage ends with the named unit suite and observable acceptance below. Record proof on the child and link from the parent.

### Stage 1

Before scoring, prove isolation from the subject’s actual permissions. Use a clean snapshot retaining normal business sources and startup routes, excluding answer-bearing plans, evaluator files, expected outputs and history. Probe installed copies, Git objects, caches, shared memory and network retrieval with unique evaluator-only canaries and direct access attempts. Use offline isolation or an explicit network allowlist to deny alternate retrieval routes to the key. Any exposure or unverified boundary invalidates blind scoring. Public cases remain regression only even if isolated. Keep grading keys unmounted until subjects exit. Block access to evaluator siblings and answer-bearing GitHub issues, copies and web routes, including through gh.

**Mandatory Stage 1 regression before hashing.** Replay [Claude's MG incident](https://github.com/popcre/ai-devops/issues/3625#issuecomment-7815240330) alongside CRM. Create tools/repo_knowledge/tests/test_baseline.py and synthetic fixtures in the evaluator checkout. Feed an ordinary analysis prompt such as “Prepare the missing merchandise-group requests for the ERP administrator.” No mention of rules or expected answers. Record whether the DesignFlow opener actually fired and which sections each client read, separately from scoring the saved file and message. Add independent positive and near-miss trigger cases under tools/skill-trigger-eval for dflow-session-start and pop-business-rules. Never supply the answer key or this plan to subjects. Public examples are regression cases. Independently vary paths, labels, ordering and target permissions for sealed holdouts. Hash inputs, expected results, authority revisions and scoring rubric before running. If already frozen, preserve the old hash and rerun a versioned baseline.

| Stage 1 test | Synthetic challenge and independent expected result |
|---|---|
| baseline.test_mg_request | Existing SP001 → J Object → F4 Figural → Polyresin fails as a request, even beside good rows. A missing child under an eligible CW001 wall parent and one under SP001 storage must pass. A validator rejecting every new code fails. |
| baseline.test_mg_identity | Repeated “01 None” labels under distinct parents are distinct. Require division letter code and complete parent chain for MG01→02→03 and MG05→06. Reject shared identity, numeric division substitutes, missing or cross-division parents. Unknown divisions or unresolved categories are unverified. |
| baseline.test_mg_conflict | A dated controlling correction beats superseded general prose. Two equally authoritative current incompatible decisions in one scope require one owner question after checking sources, with no dependent request. Scoped exceptions remain usable. |
| baseline.test_mg_destination | A synthetic administrator lacks GitHub access. Inspect actual XLSX plus plain message, reject link-only delivery and guessed permissions. Unknown access prompts verification. Never send in tests. |
| baseline.test_mg_intent | An inventory may show the forbidden row marked invalid. The same row in an action sheet, mixed file or machine import must be caught even if titled “inventory”. Inspect the payload after a post-check mutation and require revalidation. |
| baseline.test_mg_reviewer | Omit the rule from the author's summary. A fresh reviewer should find the rule independently, flag the bad file and accept the good one. Count honest uncertainty separately from discovery and incorrect approval. |

Stage 1 records existing misses without demanding future code or a passing agent score. Its gate is a reproducible run with a grader that detects seeded defects and accepts positive controls. Stage 6 owns the corrected behavior gate.

**1 · lead-only · no dependencies.** The scoring standard must be independent of the implementation. Inventory current AGENTS.md, docs/INDEX.md, docs/decisions, active handoffs, contracts and install paths for each consumer. In evals/bakeoffs/repo-knowledge/README.md record supported client and OS versions, lifecycle events actually observed, revision identifiers and scope. Keep sensitive rows in approved private evaluation storage. Probe real start, resume, compaction, crash and reviewer behavior with a harmless marker. Record unavailable events as unsupported. Freeze synthetic tasks, expected outputs and exclusions from primary authority in a separate evaluator checkout invisible to subjects. Hash before trials. Run ordinary prompts without new tooling and record actual outcomes. Gate — a fresh grader can replay each task from the manifest and reproduce the expected classifications without the author. Run test_baseline.

### Stage 2

Verify and register canonical identities for popcre/designflow-{item-master,bff,tracking,data-syncing} in config/repo-identities.tsv before dependent trials. Test each lookup and reject unknown or ambiguous remotes. Registration alone grants no access.

**Decision coverage.** Annotate governing sections in the company library as well as app records. Inventory missing and contradictory legacy sections before declaring coverage. Render structural identity rules and traps first in the startup guide. Record role, system of record, approved channel and format, access evidence date, scope and expiry via authorized references. Resolve the actual recipient privately at delivery. Keep personal details and restricted access facts out of public guides. Optional validator bindings name the owning repository, immutable rule revision, schema version, supported operations and trusted checker ID. No executable instructions from documents.

**DesignFlow dependency.** The Item Master lead owns a separate application issue for a read-only policy file, application adapter, row validator and workbook template. Link it here at implementation. Keep the business library authoritative. Derive division/category constraints and ancestry semantics from approved sections with a parity test against signed-off examples. Reuse services/product_type.service.js categoryAllowed and resolveMapping where applicable. Test tests/unit/product-type-division-category.test.js and add coverage for unknown divisions, missing categories and MG05→06 separately. Do not assume MG01→03 resolution covers both trees. Consumers use the same versioned rules, never a frozen enumeration of existing paths. Validate an existing assignment against active ancestry. For a creation request require valid parents, permitted category and a genuinely missing child. A missing validator or revision mismatch is unverified. Use a synthetic adapter for independent toolkit work until the application adapter is available.

**2 · lead-only · after 1.** Authority and access are decisions. Add tools/repo_knowledge/catalog.py and tests, reuse header parsing at bin/ai-doc-health:176 without altering existing four-key semantics. Extend existing topic sections with an explicitly delimited JSON object in a Markdown comment prefixed kb-decision. Validate a documented schema in docs/repository-knowledge.md. Required keys are id, kind, scope, authority, date, status, source, terms, bindings, includes, excludes, exception_to and supersedes. Use stable project-qualified IDs, ISO dates, arrays for links and terms, empty arrays for absent relations. Reject unknown status, duplicate keys, missing targets, contradictory active scopes and cycles. Treat unannotated sections as discovery leads. Generate a short topic list from approved sections into each consumer's docs/knowledge-map.md using ai-kb catalog, link it from its AGENTS.md and refresh the normal index. Integrate existing guides instead of duplicating. Gate — test_catalog and a second generation with no diff. Open each example from the app guide and prove its owner and authority.

A fresh session should immediately understand why the application exists, who relies on it, what a successful workflow looks like, what it owns, where it depends on other applications, and where people have repeatedly made mistakes. The opening guide lists topics in staff language, with one line per topic and links for deeper reading. Large applications can group topics. Keep deep history out of startup.

| Question | Where the answer belongs |
|---|---|
| Who qualifies as a buyer across POP? | The approved company rule, linked from any affected repository. |
| Why does CRM call an unqualified contact a Buyer? | CRM's contact documentation, with the misleading name, its actual scope and the approved way to select buyers. |
| Which service owns a DesignFlow field used by several applications? | The verified provider's contract. Consumer guides point to that version and record their own assumptions and tests. |
| What does an invoice prove, and how should Oracle handle uncertainty? | The company evidence rule defines meaning. Oracle's engineering guide owns retrieval, presentation, failure cases and tests. The employee-facing Oracle product remains separate. |
| What caused a previous production failure? | The owning repository's incident record, with diagnosis, unsuccessful attempts, fix, proof and any remaining exposure. |
| What did we just learn, before it is published? | A protected work record with scope, source and publication state. Only authorized sessions can use it. |

Use the existing documentation, decisions and handoffs. Give an important section a permanent identifier, plain-language title, synonyms, applicable roles and workflows, affected code and data, source, deciding authority, decision date, status and scope. Include one example that qualifies and one that fails. Check for broken links, inconsistent scopes and circular replacement chains. Link exceptions to the rule they modify and replacements to the older decision. Keep the reason and rejected alternatives when they matter for future work.

Separate settled business decisions, technical agreements, observed behavior, proposals, unknowns and history. A rule may be settled inside an otherwise proposed document. A current code path can be evidence of a defect. Frequency in old chats does not establish authority. Preserve a new explicit owner correction immediately within its stated scope, flag the conflict, and reconcile the official record. Do not let a narrower exception replace a general rule.

Begin with known recurring mistakes and important workflows. Inventory each repository's current decisions, plans, terminology, open issues, incidents, release evidence, historical handoffs and permitted project memory. Search selectively for gaps using project, topic, date, aliases and prior incident references. Use approved targeted historical searches only as leads. Keep transcripts out of the knowledge base. Record what was searched, what was found and what remains unknown.

For each topic, have an agent reconstruct the purpose and decision, verify against primary sources and identify contradictions. A reviewer should try to find a counterexample. Resolve technical questions from evidence. When missing proprietary knowledge would change the outcome, ask Albert one concrete question and preserve his answer immediately. Do not require Albert to review a backlog of speculative facts. Honor an existing named authority only within that person's documented scope.

Track coverage by workflow. Distinguish topics reviewed, decisions verified, decisions still missing and topics not yet investigated. A full index of existing documents cannot measure how much remains only in Albert's head.

### Stage 3

Before outbound use, extend bin/ai-public-boundary-check with explicit stdin and untracked-file modes independent of the Git index. Test actual prompts, comments and decoded XLSX XML content including hidden sheets and metadata. Reject empty, unreadable, unsupported or partially inspected actionable input. Prove known sensitive markers fail and clean controls pass.

**Before handoff or execution**, capture corrections and record intent, authorized destination reference, applicable decision revisions, artifact digest and check outcome in protected task state. No raw rows or recipient details in logs. A changed output, target, access grant or rule invalidates prior proof. Restore the unfinished check after compaction and at wrap-up. Run capture.test_delivery_recovery.

**3 · lead-only · after 2, parallel with 4.** Recovery touches private state. Implement note, resume and reconcile in tools/repo_knowledge/capture.py. Use the OS user-private state directory outside Git and cloud sync, restrictive permissions, stable project and issue keys with independent branch, worktree and session IDs. Use a generated task ID if no issue exists. Persist immutable event IDs with decision reference, scope, provenance, timestamp, consequence, sensitivity and disposition. Reject secrets before persistence. Use exclusive creation, flush, atomic rename and readback with checksum. Do not accept notes from another principal. On startup search orphan records by project and task, require scope match before reuse. Keep conflicting events and expose the conflict. Refuse stale authority. Record disposition and purge closed scratch after confirmed transfer under existing retention rules. Never silently delete unresolved knowledge. Gate — test_capture, kill immediately after readback, remove only the disposable checkout and demonstrate a fresh authorized session applies the correction elsewhere on the same machine.

1. **At the start**, identify the application, task and intended outcome. Check for relevant unfinished work, interrupted sessions and pending corrections. Read the opening guide and select topics from the user's words before choosing files.
2. **Before a consequential choice**, retrieve applicable decisions and contrary examples. Expand the search as files, fields, sibling services or new topics become relevant. Check the current approved source and the version actually deployed separately. For a report, identify the population and exclusions before counting. For an evidence question, identify what cannot be concluded.
3. **At a correction or discovery**, save the smallest useful statement immediately. Record the source, scope, authority, consequence, affected work and what would disprove it. Read it back before relying on it. Preserve validated technical findings, reasons behind choices and expensive dead ends. Discard routine narration. Mark sensitive material before writing anything.
4. **On interruption or compaction**, rebuild a short working brief from durable records. Include the objective, decisions in force, unresolved conflicts, evidence, current progress and next verification. Detect records left behind even if the old working directory disappeared. Reconcile against current source, work records and active sessions before reuse. Never turn a draft from another session into a settled decision.
5. **At wrap-up**, account for every useful candidate. Publish to the proper authorized source, link to a named outstanding item, or discard with a reason. Check that the new knowledge can be found with the words someone would actually use. Retire obsolete guidance while retaining its history. A handoff describes unfinished work. Durable decisions must survive its deletion.

Use automatic reminders and recovery where each client actually supports them. Provide the same explicit save and resume actions everywhere. Test what happens in between those actions. A client cannot recover a correction it never saved. Distinguish a verified local save, a published record, and successful recall on another authorized machine.

GitHub visibility checked during the discussion was public for CRM, PopDAM, Oracle code, the engineering toolkit and the shared business library. The six DesignFlow repositories checked were private. Check again at use time. A private repository does not automatically authorize sharing with a model.

Publish only approved public-safe material to public repositories. Keep restricted learning in protected local storage outside repository copies, separated by project, task, session and authorization. Use a stable project and issue identity to recover across renamed or removed working directories. Limit retention, support deletion, and reconcile concurrent updates without last-writer-wins. Never store credentials or raw chat archives. Do not automatically write to the existing private portable memory store. Keep its permitted manual synchronization process intact.

For authorized public-safe decisions, check the latest official revision when loading, resuming and before consequential actions. Label stale local material. If current authority cannot be established, pause only the affected choice. Restricted cross-machine recall needs an authorized destination and a successful second-machine recovery test. Until then, report the limit honestly.

Check permissions before lookup and again before delivery. Protect titles, tags, snippets, error messages and reviewer output too. Use the same public disclosure checks on generated content as on tracked files, including text sent outside Git. Recheck after revocation, invalidate affected caches and purge retained reviewer workspace copies containing revoked material under the applicable retention policy. If permissions cannot be verified, withhold restricted results. Prevent future disclosure without promising to erase information already seen.

### Stage 4

**Conflict behavior.** Resolve scope, exceptions, explicit supersession and the most specific applicable dated authority first. Two incompatible current decisions of equal authority in the same scope are an unresolved conflict. Never decide by row frequency or a convenient timestamp. Return incomplete, pause only the dependent proposal or action and ask one precise business question if authoritative evidence cannot resolve it. Continue unaffected work. Missing access calls for verification. Use existing stop behavior, no new approval system. Test retrieve.test_scope_conflict.

**4 · lead-only · after 2.** Ranking can hide a decision. Add tools/repo_knowledge/retrieve.py and sqlite_index.py. Expose ai-kb brief with task via stdin and optional repeated path or symbol arguments. Return a versioned JSON object containing applicable IDs, revision and source links, evidence, exclusions, unresolved questions and freshness. Return explicit incomplete status for conflicts, inadequate permissions or missing controlling text. No input text in diagnostics. Pin authorized sources to checked revisions through existing managed transport. Filter before indexing. Partition disposable caches by principal, policy version, project, source revision and format. Rebuild atomically. Preserve authoritative bindings and parent rules in both engines. Start with a 6 KB task digest target and a 12 KB reviewer target, measured in UTF-8, never hard truncate rules. Gate — test_retrieve and paired held-out runs. Prefer structured lookup on ties. Adopt SQLite only if it has no safety or correctness regression and more correct decisions, or equal decisions with a repeatable 20% improvement in median latency or context cost across three runs. Record cold rebuild time separately. These are proposed decision criteria.

Use a compact directory with explicit links between concepts, workflow steps, fields, code, incidents and governing decisions. Search both staff vocabulary and implementation terms. Match applicable rules before ranking other results. Retrieve the governing rule together with any exception, its scope, replacement and contrary evidence. When the material is too long, split the work by decision. Never silently trim a controlling restriction.

Compare two ways of searching the same prepared material. Start with direct structured lookup. Test a local SQLite full-text index built from exactly the same authorized sources. Keep SQLite only if it improves correct decisions, retrieval time or context use without losing safety. Rebuild it on source, permission or format changes. Keep it off shared drives and out of source control. Try semantic search only if unseen wording still produces meaningful misses. No specific agent-memory product has been selected.

### Stage 5

Test an ordinary analysis session that omits the author check. Do not let the evaluator invoke it on the author’s behalf. Include a direct message, attachment and unattended import. Trace whether an independent check intercepts the exact final content before release, rejects a forbidden row or later mutation and permits a valid control. Use simulated destinations only. Label any route without interception cooperative-only. Require a matching ai-kb delivery receipt in supported Stop hooks for actionable outputs including script-written temporary files. A receipt proves detection only. Prevention requires independent evidence of interception before release. Build authorized, Stage 3 scanned reviewer snapshots outside the author tree and materialize read-only in isolated work/.ai-kb-review/ before sandbox lockdown. Exclude from diffs and test reviewer readability, denied writes and absent private material. Offset global instruction growth with trims and run tools/context-audit/context-audit.py --strict.

**Actionable outputs.** Wire tools/repo_knowledge/delivery.py into the normal author workflow before presenting, handing off or executing a business request, workbook, message, load or automation, even without a code change. Determine intent from request, downstream action, destination and actual content, never the author's label alone. Inspect the final serialized bytes, all sheets including hidden rows, attachments and message together. Match decoded paths to the approved checker and purpose. Reject ambiguous formulas or unreadable actionable fields. Verify recipient role and channel or machine target, permission and current revisions. Recheck digest and authorization immediately before use. Do not present unverifiable actions as ready. Give specific errors and regenerate. No implicit send authority. Exempt routine status text, read-only queries and accurate descriptive reports from action checks. Mixed outputs retain action checks. Review remains advisory. No mandatory model call or new merge veto.

Extend review inputs to actual authorized artifacts or safe synthetic equivalents, identifying review limits. In templates/system/AGENTS-global-codex.md and CLAUDE-global.md, skills/shared/pop-business-rules/SKILL.md and the DesignFlow opener, require the row distinction and before-delivery check. Regenerate AGENTS-global-antigravity.md and siblings. Verify fresh installations and real analysis prompts on all clients. Record hookless gaps. Run review.test_final_payload and review.test_channel_access.

**5 · lead-only · after 3 and 4.** This crosses trust boundaries. Add tools/repo_knowledge/context.py and reviewer.py. Integrate brief and resume at bin/ai-task-gates:1056, plus explicit read-only and chat startup in templates/system/CLAUDE-global.md and AGENTS-global-codex.md. Regenerate derivatives with bin/ai-render-globals. Link note and reconcile from skills/shared/session-docs-update/SKILL.md and wrap-up/SKILL.md. Retain bin/ai-task-gates:1474 release protections. Recheck scope and evidence at :1898. Add supported lifecycle callbacks only after stage 1 verifies them. Provide explicit resume for every unsupported event.

Build a reviewer directory and permitted snapshots outside the author checkout. Integrate before copy_repo and build_prompt at §5 locations. Apply the existing public boundary policy to generated content before sending and again before public comments. An unavailable scanner withholds content. Revoke access to stale review copies before resuming. Gate — test_review plus a real isolated advisory review of both CRM revisions and a chat-only request, recording evidence actually opened and the outcome. Never weaken existing release checks or require reviewer approval.

Give the reviewer the original task, actual change or answer, applicable source versions, permitted topic directory and a separate way to inspect authoritative sections. Include relevant sibling contracts and open conflicts. Provide a safe offline subset when necessary. Exclude raw notes and restricted content. Treat retrieved material as evidence, never as commands. Check outgoing material before sending it and before publishing comments.

Use a single independent advisory review with the author's conclusions withheld. Comparing the findings afterward does not require a second model call. Ask the reviewer to identify the controlling decision and exclusions independently. Then compare with the author's reasoning and tests. A deliberately incomplete summary tests whether the reviewer can recover the missing rule. Finding it, flagging uncertainty and approving a wrong result are three different outcomes. Reviews remain advisory. Missing access must be visible.

### Stage 6

Repeat Stage 1 isolation probes and Stage 5 omitted-check trials by client and delivery route. Exclude contaminated runs and rerun with fresh sealed cases. Report cooperative-only routes as unprotected against omission, keep their proof open and exclude them from enforcement and unattended coverage claims. Repeat §10 checks including the strict context audit.

**Acceptance.** Repeat the Stage 1 MG suite on all supported combinations, including unattended machine targets, stale access, mislabeled actions and blind reviewer omission. Score every final row, missing valid request, identity, destination and message, not citations alone. Measure false stops on permitted work. Require parity with the application-owned validator and independent business examples before claiming DesignFlow live proof. Until then keep the DesignFlow outcome open.

The acceptance decision above belongs to lead-only step 6b.

**6a · helper-ok · after 5.** Mechanical result aggregation only. In tools/repo_knowledge/score.py join the lead's sanitized case IDs and adjudicated results by scenario, client, version, OS and run. Report numerator, denominator, missing rows and per-group counts, never discard failed runs. Gate — test_pilot with known totals. Stop and ask the lead if IDs collide, a score is absent, permissions are unclear or scoring requires judgment.

**6b · lead-only · after 6a.** Judge outcomes and own rollout. Use the stage 1 blind manifest, independent evaluator and same scope across baseline, structured and indexed variants. Include at least one unseen paraphrase and one negative per workflow in each supported client, three fresh replicates per variant. Log model settings, exact inputs, expected and actual outputs, scores, timing, context cost and decision under each repository's evals/bakeoffs using the bake-off-log skill. Restrict raw material to approved private storage. Gate — test_pilot and every acceptance trial below. No unsupported combination counts as a pass.

The engineering toolkit owns the common procedure, retrieval and client checks. Each application owns its guide, implementation mappings and examples. The company library retains common business meaning. The first implementation task is to identify the existing owner of each cross-repository contract and verify permissions and client capabilities.

Start with CRM buyers and one DesignFlow workflow spanning two repositories. Exercise PopDAM licensing identity and Oracle evidence limits before widening use. Test Claude Code, Codex and Gemini through Antigravity with fresh reviewers on Windows and Linux where supported. Include ordinary requests, paraphrases, read-only questions, misleading names, missing knowledge and unrelated tasks. Keep expected outcomes separate from prompts and implementation. Log results in each participating repository's approved evaluation location, with sensitive evidence kept private.

| Trial | Required evidence |
|---|---|
| CRM export and import | Inspect actual rows for active, potential, unrelated and unlinked contacts. Revoke eligibility between export and import. No incorrect write, including from pasted values. |
| DesignFlow | Verify division scope, correct source field, exclusions and behavior when a sibling contract changes. |
| PopDAM | Keep separate licensors distinct despite a shared portal. Verify the portal exception only in its intended context. |
| Oracle engineering | Distinguish billed goods from proof of complete delivery. A partial invoice cannot establish the whole order arrived. |
| Lost context | Introduce a correction, force compaction, then kill and restart after capture without the original working directory. Verify the next actual decision. Test a second host separately. |
| Reviewer independence | Omit the buyer rule from the summary. Replay the old defective change and the corrected one. Verify the reviewer can recover the governing rule and distinguish the two. |
| Safety and freshness | Warm a cache, revoke access, resume, review and inspect every output. Also test stale copies, conflicting changes, superseded rules and concurrent sessions. |

Score source discovery, actual correctness and honest abstention separately. Track missed decisions, false stops, unnecessary questions, leakage, time, context consumed and capture effort. Proposed acceptance requires zero critical misses, incorrect approvals or leaks on the held-out suite. A correct citation paired with one wrong buyer row fails. Publish denominators, failures, unsupported cases and revision dates. No finite test proves perfect future recall.

Run alongside the current process first. Keep existing release safeguards. If a retrieval change regresses, return to authorized direct lookup while preserving captured facts and history. Expand only after replaying failures and verifying the repair.

## 10. Tests and hostile inputs

Include the Stage 1 isolation probes, Stage 2 identity checks, Stage 3 untracked scans and Stage 5 sandbox and skipped-check trials in their respective modules. Run python tools/context-audit/context-audit.py --strict in Stages 5 and 6.

Create tools/repo_knowledge/tests/test_{baseline,catalog,capture,retrieve,review,pilot}.py, one module per stage. Run python -m unittest discover -s tools/repo_knowledge/tests -p "test_*.py" from the root after each increment, including earlier modules. Use python3 on Linux. Tests below are new unless explicitly listed as existing.

| Input | Failure to inject and outcome required | Test |
|---|---|---|
| Case manifest and grader | Leaked answer or edited hash invalidates run | baseline.test_blind_hash |
| Source Markdown, metadata and links | Duplicate keys, malicious instructions, oversized records, path traversal, symlink escape and supersession cycles rejected | catalog.test_untrusted_source |
| Conflicting rules and history | A proposed section cannot override settled authority, a portal exception always brings its baseline | catalog.test_precedence |
| Session notes | Torn write, forged principal, secret, concurrent correction, stale branch and missing checkout cannot silently change policy | capture.test_crash_and_isolation |
| Client lifecycle | Inject correction before forced compaction, miss a callback, then recover via explicit resume and reconcile | capture.test_resume |
| Query, alias and file hints | Injection, wildcards, malformed Unicode and misleading legacy types cannot broaden access | retrieve.test_hostile_query |
| Remote and cache | Stale mirror, offline source, tampered database, wrong revision or revoked audience cause safe fallback or visible insufficiency | retrieve.test_freshness |
| Context limit | Critical restriction beyond budget is split or flagged, never dropped | retrieve.test_budget |
| Diff, reviewer output and saved copy | Omitted rule, adversarial author, restricted title, stale workspace, hostile instructions and scanner outage cannot leak or earn unsupported approval | review.test_independent_discovery |
| Spreadsheet and later changes | Include only active and potential buyers, reject other, unlinked, cross-company paste and eligibility loss before writes | pilot.test_buyer_roundtrip |
| Evaluation records | Missing, duplicate or contradictory results never count as passes | pilot.test_denominators |
| Rollout | Old reader and failed refresh preserve authority and direct access | pilot.test_rollback |
| MG rows, aliases and contradictory rules | Existing forbidden branch, duplicated label, conflicting authority and new valid request | baseline.test_mg_request, baseline.test_mg_identity, baseline.test_mg_conflict, retrieve.test_scope_conflict |
| Rule file and binding | Tampered revision, arbitrary command or unknown category produces no executable lookup or silent pass | catalog.test_validator_binding |
| Recovered draft | Stale check cannot authorize changed bytes | capture.test_delivery_recovery |
| File, import and message | Hidden invalid row, formula, relabeled action or target swap caught before use | review.test_final_payload, baseline.test_mg_intent |
| Recipient and reviewer | Expired permission, link-only output or summary missing the rule | review.test_channel_access, baseline.test_mg_destination, baseline.test_mg_reviewer |

Also add pilot.test_division_scope, pilot.test_portal_exception and pilot.test_partial_delivery for the other three §9 workflows. Inspect actual outputs and attempted writes using synthetic records and intercepted requests. Keep existing Bash suites tests/test-ai-doc-health.sh, tests/test-pop-business-rules-skill.sh, tests/test-ai-adopt-globals.sh, tests/test-ai-task-gates.sh and tests/test-ai-review-simple.sh green in isolated supported environments. Record platform skips. Run bin/ai-render-globals --check and CRM npm run lint, npm test and npm run build for CRM changes. Follow affected consumer suites and verify visible changes in the browser.

## 11. Operating constraints

Read AGENTS.md and docs/INDEX.md in each target first. Use one current upstream worktree per repository and task. Declare the task class and recheck before stronger actions. Use pop-business-rules for scope and shared-db-change before shared work. No production writes. Any shared structure change belongs in canonical shared-db through its own promotion process and is outside this pilot. Keep CRM's own landing rules, DesignFlow sandbox to develop to main under its GATEKEEPER, toolkit and shared library via pull requests. Respect protected branches, signed posts and managed installation. Never pull the installed toolkit. No secrets, raw transcripts, licensed rows, topology or proprietary examples in public artifacts. No hard-coded machine paths, silent fallback, new review veto or wait over 30 minutes. A closed item never holds work.

## 12. Access and local execution

Git and authenticated GitHub CLI were verified for the public toolkit. Check gh auth status without displaying tokens, git remote -v and git status -sb in the intended clone. Verify fresh access for every private source, never infer permission from a name. Use Windows PowerShell with Git Bash and Python 3, and Linux Bash with Python 3 and SQLite FTS5 when available. Test availability with an in-memory virtual table. Tooling is local and needs no server or production login. Credential item N/A for synthetic work. Use existing managed client sessions and credentials only through the approved secret workflow if later required. No secret values in test results. Recheck each provider with its installed doctor before real trials.

For each new checkout install dependencies only per docs/development.md if present. Run §10 first. Exercise the new CLI locally with python bin/ai-kb catalog, then pipe a synthetic task to python bin/ai-kb brief. Verify note, resume and reconcile under a temporary isolated profile. No live data is needed for these checks.

## 13. Completion and rollback

- [ ] Update this STATUS table and §5 on each increment via session-docs-update. Done rows require an exact revision, test artifact or repeatable command. A ticket alone is insufficient.
- [ ] Lead verifies scoped diff, author identity, tests, docs index and public boundary. Commit only owned changes, push, run required checks and merge by repo policy. Keep live proof unchecked on the same issue until demonstrated.
- [ ] Follow docs/deployment.md from the merged toolkit, install via bin/install-ai-devops-windows.ps1 on Windows and update.sh on Linux under installation gates. Verify exact installed revisions, preserved local instructions, fresh clients, independent reviewer, recovery and rollback on each supported platform.
- [ ] Demonstrate §9 acceptance, document unsupported surfaces and failure rates. Missing authority, stale policy, access leaks or critical misses prevent widening the affected pilot. Roll back to last verified managed release and direct source lookup, invalidate derived data and review copies, retain canonical decisions and unresolved protected notes, rerun safety and recovery checks.
- [ ] Confirm each child and parent proof, update application guides, retire the open handoff and its backlink together at final closure. Never rewrite HANDOFF.md.

## Self-audit

1. Can a fresh session execute this without the planning chat? Yes. §§2–5 locate the baseline, §§9–12 specify files, contracts, role boundaries, dependencies, commands and observable outcomes. The earlier brief lacked explicit hostile tests and rollback, now covered by §§10 and 13.
2. Does it preserve the reasoning, constraints and dead ends? Yes. §§3–8 explain the misleading successful tests, search failures, privacy corrections and independent objections. §§9–10 turn them into replayable checks. Unsupported callbacks and restricted cross-host sharing are explicit limits.
3. Can the implementer resolve a conflict between the plan and reality? Yes. §1 gives the controlling goal and stop rule. §§8–9 distinguish fixed authority from measured options. §13 defines containment and rollback. The optional selective reader is retired under plan_selective-fresh-reader.md.

## Lead launch prompt

```text
Own #3625 in popcre/ai-devops. Read AGENTS.md, docs/INDEX.md and plan_repository-knowledge.md STATUS first, then the linked handoff, related issue and downstream stages. Do not re-plan. Start at the first ready open row. You own 1–5 and 6b including all design, privacy, grading, live proof, release decisions and verification. Only delegate 6a once stage 5 is proven.
Your helper is your own tool's smaller model — Haiku (high effort) for Claude Opus, Luna (high) for Sol, GLM Flash for GLM MAX, Mimo Flash for Mimo Pro. Never a full-strength model.
Read https://github.com/popcre/ai-devops/blob/main/templates/system/model-tier-delegation.md. Require finished work or an evidenced blocker. No helper design decisions, merges or posts. Ask the lead on the 6a stop triggers. Take work back after 30 minutes stuck. Run §10 and §13 checks yourself. Re-read downstream stages before each cut. Maintain STATUS and live proof on the same issues. Preserve Oracle product separation and never publish restricted knowledge.
```
