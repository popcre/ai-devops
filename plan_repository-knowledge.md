---
summary: Per-repository engineering knowledge pilot for learning during work, bounded retrieval and independent decision checks across POP applications.
kind: plan
status: open
read-when: implementing, evaluating or resuming repository knowledge capture, retrieval, compaction recovery or reviewer context
---

# Engineering knowledge that survives a change of session

Help a new agent make the same correct business decision as an experienced colleague, even after the original conversation has disappeared.

## STATUS

Updated December 18, 2026 EST (head `a3d41b64`, PRs #3718/#3720/#3721/#3722).
**Where a fresh session starts:** Begin **Phase II at Stage 7**
([Corpus organization, stale-doc pruning and duplicate consolidation](#stage-7-corpus-organization-stale-doc-pruning-and-duplicate-consolidation))
while preserving Phase I live-proof blockers (`designflow-item-master#446` held
behind `#441` and `popcrm-web#91`). Do not re-plan or repeat the frozen Phase I
baseline.

**Phase I summary:** All 17 canonical supplementary misses were adjudicated with
original frozen scores preserved; an 18-run matched DesignFlow replay resolved
Claude vs GLM; the 21 unstarted Antigravity paraphrase assignments completed
separately (`10/21` frozen pass, `0` rate limits); and toolkit PR #3718
(`8e641deb`) deployed and verified live on Ubuntu `hetz`, Windows `edge-dev`
and Windows `edge-dev4`, closing Stage 4 (`#3634`, `15/15` paraphrases matched
via direct lookup).

**Phase II trigger and proof (December 18, 2026 EST):** Owner noted Phase I
only covered two narrow incidents and 14 hand-tagged cards, while growing
repositories already hold 1,031+ docs / 12,119 sections and 42,944 topic-cut
transcript segments (`17,594` owner-decision, `6,744` ai-mistakes, `5,110`
business-rules). A read-only [six-repository 40-query scale-up benchmark](docs/bake-offs/2026-12-18-knowledge-scaleup-hybrid-retrieval.md)
proved that automatic historical pruning (removing 65% stale noise), recovering
undocumented rulings via `ai-transcript-query`, and local zero-cost
authority-first hybrid search (`SQLite FTS5` + local `BAAI/bge-small-en-v1.5`)
lifted top-5 recall from `0/40` (current 10-card catalog) and `25/40`
(unpruned raw search, `26/40` stale in top 3) to `39/40` (`97.5%`, `0/40` stale
in top 3, `9/10` hard indirect paraphrases, `8.6 ms` query, `12 ms` incremental
card add). Owner authorized modifying this plan and `#3625` to build Phase II.

[Parent #3625](https://github.com/popcre/ai-devops/issues/3625) · [Scale-up handoff](HANDOFF.d/2026-12-18T1130Z-edge-dev-antigravity-repo-knowledge-scaleup.md) · [Phase I trial handoff](HANDOFF.d/2026-12-17T2358Z-edge-dev4-codex-knowledge-trials.md) · [Scale-up bake-off](docs/bake-offs/2026-12-18-knowledge-scaleup-hybrid-retrieval.md) · [Phase I bake-off](docs/bake-offs/2026-12-17-engineering-knowledge.md) · [Baseline register](evals/bakeoffs/repo-knowledge/README.md). Interim guards ([shared-db #7788](https://github.com/popcre/shared-db/pull/7788), [toolkit #3624](https://github.com/popcre/ai-devops/pull/3624)) stay active until Phase II blind acceptance passes.

| Stage | Issue | Depends on | State on 2026-12-18 EST | Proof / artifact |
|---|---|---|---|---|
| [1. Map knowledge gaps and establish a blind baseline](#stage-1) | [#3631](https://github.com/popcre/ai-devops/issues/3631) | None | 🟡 Partial. Original baseline, paraphrase cohort, 17-miss adjudication and 21-run Antigravity continuation archived (`4c8f4d92`, `192e5cc8`); Windows/Claude native coverage partial | `docs/bake-offs/2026-12-17-engineering-knowledge.md`, `evals/bakeoffs/repo-knowledge/inventory.md` |
| [2. Define decision records and recover prior knowledge](#stage-2) | [#3632](https://github.com/popcre/ai-devops/issues/3632) | 1 | 🟡 Partial. Company records and 3 app guides merged; Item Master `93bf8375` passed 18/18 XLSX tests + 7/7 live read-only dual-source checks, sandbox held by `#441` | `designflow-item-master#446` (`93bf8375`), `shared-db#7832` |
| [3. Capture corrections and recover interrupted work](#stage-3) | [#3633](https://github.com/popcre/ai-devops/issues/3633) | 2 | 🟡 Partial. Local recovery, `d59619b7` company pinning and opaque pending-note startup notice verified live on Ubuntu `hetz` and Windows `edge-dev`; hookless/cross-host recovery open | `8e641deb`, `tools/repo_knowledge/tests/test_capture.py` |
| [4. Retrieve relevant decisions before work begins](#stage-4) | [#3634](https://github.com/popcre/ai-devops/issues/3634) | 2, parallel with 3 | ✅ Done (closed). Direct lookup verified live on Ubuntu/Windows (`8e641deb`), `15/15` paraphrases matched (`0/5` negatives); 14-card SQLite rejected | `8e641deb`, `tools/repo_knowledge/tests/test_retrieve.py`, closed `#3634` |
| [5. Deliver context to agents and independent reviewers](#stage-5) | [#3635](https://github.com/popcre/ai-devops/issues/3635) | 3 and 4 | 🟡 Partial. Independent reviewer packet wired into `review`/`new`/`ask` (`8e641deb`, `d5aa5791`); live receiver interception awaits `#446` and CRM `#91`; Codex/Antigravity cooperative-only | `8e641deb`, `d5aa5791`, `tools/repo_knowledge/tests/test_review.py` |
| [6. Run cross-application trials and verify rollout and rollback](#stage-6) | [#3636](https://github.com/popcre/ai-devops/issues/3636) | 5 | 🟡 Partial. Matched replay, 21-run continuation and rollback verified; expansion withheld pending `#446`, `#91` and Phase II scale-up | `docs/bake-offs/2026-12-17-engineering-knowledge.md`, `8e641deb` |
| [7. Organize corpus, prune stale docs and consolidate duplicates](#stage-7-corpus-organization-stale-doc-pruning-and-duplicate-consolidation) | [#3625](https://github.com/popcre/ai-devops/issues/3625) | 4 | ⬜ Open (Phase II start). Three-tier classification (`authoritative`/`reference`/`historical`), retire verified complete handoffs, deduplicate rules across 12 repos | `tools/repo_knowledge/tiering.py`, `test_tiering.py` |
| [8. Recover undocumented rulings and enable high-capacity recording](#stage-8-recover-undocumented-rulings-and-enable-high-capacity-recording) | [#3625](https://github.com/popcre/ai-devops/issues/3625) | 7 | ⬜ Open. Mine closed issues and `ai-transcript-query` into owner-tagged cards per owning repo + fast `ai-kb record` incremental capture | `tools/repo_knowledge/recover.py`, `test_recover.py` |
| [9. Build authority-first local hybrid search engine](#stage-9-build-authority-first-local-hybrid-search-engine) | [#3625](https://github.com/popcre/ai-devops/issues/3625) | 7, parallel with 8 | ⬜ Open. Permission-partitioned SQLite FTS5 + local offline `BAAI/bge-small-en-v1.5` RRF hybrid search, 0% stale pollution, rollback to direct lookup | `tools/repo_knowledge/hybrid_index.py`, `test_hybrid_index.py` |
| [10. Verify 12-repo scale, blind agent trials, deploy and rollback](#stage-10-verify-12-repo-scale-blind-agent-trials-deploy-and-rollback) | [#3625](https://github.com/popcre/ai-devops/issues/3625) | 8 and 9 | ⬜ Open. 12-repo + 10× stress check (`R@3 >= 95%`, `stale@3 = 0%`, `< 50 ms`), blind unseen-paraphrase trials across Claude/Codex/Antigravity, Windows+Ubuntu install & rollback | `test_scale_pilot.py`, deployed SHA + live drill |

## 1. Ultimate goal

The practical test is simple. Ask a new agent to export buyers, classify an item, modify a migration, or answer an operational engineering question across any of our ten growing repositories. Without prompting about policy—and even after our repositories grow to hundreds or thousands of documented decisions—it must immediately find the governing rule, ignore obsolete handoffs and historical receipts, apply exceptions accurately, and record newly made decisions in seconds so future sessions never repeat the same mistake. A reviewer starting with no chat history must catch the same error independently.

Give each repository a clean three-tier knowledge organization (`authoritative` settled rules and decisions, `reference` active guides, and pruned `historical` receipts/retired handoffs), a high-capacity way to document far more decisions without bloating startup prompts, and a local, zero-cost, permission-safe hybrid retrieval engine (keyword plus meaning-based search) that scales effortlessly to thousands of records with instant fallback to direct lookup. Keep original decisions readable and versioned in Markdown. Make capture and recovery part of normal work, including questions that never produce a code change.

Albert wants agents to acquire the relevant knowledge he carries, eventually exceed it, and never overlook a settled decision as repositories grow. Treat each miss as a defect. Learn during work and at closeout, and teach each fresh session what topics exist without loading the full archive. **If a step conflicts with this goal, the goal wins — stop and flag it.**

A row existing in a table proves presence, never permission. Preserve factual reports of invalid rows without authorizing their use.

## 2. Application and users

[ai-devops](https://github.com/popcre/ai-devops) supplies local programming instructions, command-line tools, review wrappers and deployment tooling on Windows and Linux. Developers, programming agents and independent reviewers use them across repositories. There is no hosted knowledge application or new web endpoint. Claude Code, Codex and Gemini via Antigravity are the three initial client targets. The toolkit uses Bash, Python and PowerShell. Target main by pull request. Use config/repo-identities.tsv to resolve canonical repositories and each repository's AGENTS.md to confirm its landing route.

Pilot consumers are [CRM](https://github.com/u2giants/popcrm-web) for sales contacts, [PopDAM](https://github.com/u2giants/popdam3) for artwork and licensing, [Oracle](https://github.com/u2giants/theoracle) for engineering its evidence-based operations answers, and DesignFlow for product development across frontend, backend, BFF, tracking, item master and data syncing. BFF means the service tailored to the frontend. The company rule library is in [shared-db](https://github.com/popcre/shared-db). Access to a consumer is never implied by access to this plan.

## 3. Incident and reproduction

The request on [CRM Contacts](https://crm.designflow.app/contacts) was to let sales map buyers to departments with an Excel dropdown and reimport. Version cb76889f used the general contact population and let a department selection give an unlinked person a company. All 495 tests passed, including one encoding that error. The rule had been missed. Reproduce offline with the historical [workbook code](https://github.com/u2giants/popcrm-web/blob/cb76889f/src/features/crm/buyerExcel.ts#L22-L121) and synthetic contacts in §10, never by re-deploying it. Compare df745470, which checks eligibility again at import. The live correction and 496 passing tests are prior work, not pilot acceptance.

**Second incident, 2026-12-17.** A DesignFlow analysis of 248 product types proposed invalid merchandise-group (MG) requests from existing ColdLion enterprise system rows, treated repeated labels as shared identities and directed a recipient without access to GitHub. The guide contained conflicting statements. Analysis bypassed application checks and there was no final artifact check. Reproduce offline using the Stage 1 matrix. [Division authority](https://github.com/popcre/shared-db/blob/729b5ab3/docs/business-rules/merchandise-and-product-taxonomy.md#what-each-division-produces) and skills/shared/dflow-session-start/SKILL.md:38–46 provide interim guidance. The release check at bin/ai-task-gates:1477–1478 misses work with no source edit.

**Scale-up trigger, 2026-12-18 EST.** Albert pointed out that documenting only two small incidents missed the broader systemic failure across our growing repositories: across ten repos, 187 active decision docs and 179 open handoffs sit in scattered prose (six measured local repos already hold 1,031 docs / 12,119 sections, 65% of which are historical verification receipts and stale handoffs), while the private topic-cut transcript store holds 42,944 segments (`17,594` owner-decision, `6,744` ai-mistakes, `5,110` business-rules) containing numerous settled owner rulings never promoted into repo docs. Phase I's 14-card catalog scored `0/40` on 40 real everyday queries outside those 14 cards, whereas a read-only [six-repo scale-up test](docs/bake-offs/2026-12-18-knowledge-scaleup-hybrid-retrieval.md) proved pruning + ruling recovery + local authority-first hybrid search reached `39/40` (`97.5%`) in `8.6 ms` with `12 ms` incremental recording. Albert directed updating `#3625` and this plan to build full-scale organization, recovery, indexing and high-capacity recording.

## 4. Scope

Build and evaluate:
- **Phase I (Stages 1–6):** Per-repository guide, authoritative links, early learning, bounded direct retrieval, interruption recovery (`d59619b7` company-authority pinning), independent reviewer discovery and application-boundary delivery validation.
- **Phase II (Stages 7–10):** Three-tier corpus organization and stale-doc/handoff pruning across all twelve repositories; duplicate rule consolidation; systematic recovery of undocumented owner rulings from closed issues and `ai-transcript-query` into structured cards; fast single-command high-capacity recording (`ai-kb record`); local zero-cost permission-partitioned hybrid retrieval (`SQLite FTS5` + local offline `BAAI/bge-small-en-v1.5` semantic embeddings fused via RRF with authority-first boosting and automatic direct-lookup rollback); synchronized updates to the four shared documentation skills (`repo-docs-overhaul`, `handoff-writer`, `session-docs-update`, `wrap-up`) timed as each Stage 7–9 capability lands; and 12-repo blind scale verification.

Include read-only work. Cover both missing knowledge and knowledge that was available but ignored or drowned out by stale files.

**NOT in this plan** — modifying Oracle's employee-facing knowledge product, copying its data, creating a centralized cloud or SaaS vector database, calling paid/external embedding APIs, committing raw transcript text or licensed/personal data to public repositories, changing production tables, introducing a merge approval veto, or auto-publishing private memory. Keep the existing manual private memory union process intact. No blanket authority to publish business facts.

## 5. Starting state and evidence

Updated December 18, 2026 EST (toolkit `origin/main` `a3d41b64`, installed at
`8e641deb` on Ubuntu `hetz`, Windows `edge-dev`, and Windows `edge-dev4`).
- **Phase I installed & verified (`8e641deb` / `d5aa5791`):** Project-scoped indirect DesignFlow matching (`15/15` paraphrases within 3,054 bytes, `0/5` negative false positives), independent `.ai-kb-review` packet wiring across `bin/ai-second-opinion` (`review`/`new`/`ask`) with 12,288-byte post-metadata cap, opaque `ai-kb pending` / startup pending-note notices preserving `d59619b7` company-authority pinning, trusted-installation-only Windows Git Bash discovery (`tools/repo_knowledge/boundary.py`), and `StaleLocalRevisionError` diagnostics. Stage 4 (`#3634`) is closed verified.
- **Phase II scale-up proof (`docs/bake-offs/2026-12-18-knowledge-scaleup-hybrid-retrieval.md`):** Across 6 local repositories (`1,031` files / `12,119` raw section cards) plus 10 rulings recovered via `ai-transcript-query`, automatic historical pruning removed `673` files / `7,834` sections (`65%` noise) leaving `4,285` active cards. On 40 real everyday queries, current 10-card `ai-kb` scored `0/40`, raw unpruned BM25 scored `25/40` (`62.5%`) with `26/40` stale docs in top 3, pruned BM25 scored `37/40` (`92.5%`), and local authority-first hybrid search (`SQLite FTS5` + offline `BAAI/bge-small-en-v1.5`) reached `38/40` (`95.0%`) R@3 and `39/40` (`97.5%`) R@5 (`9/10` hard indirect paraphrases, `0/40` stale noise, `8.6 ms` query, `12 ms` incremental 1-card embed, `$0` API cost).
- **Remaining Phase I blockers:** Local `designflow-item-master#446` commits (`1f76698a..93bf8375`) passed `18/18` real-XLSX unit tests and `7/7` read-only live dual-source checks (`dflow_prod."merchGroup"` + live ColdLion API) but remain unshipped behind 14 unrelated `#441` files on `sandbox-albert`; `popcrm-web#91` atomic import remains open.

Prior 2026-12-17 EST Phase I baseline evidence (preserved): The supplemental check found no within-limit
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

**Scale-up root causes verified on 2026-12-18 EST ([scale-up bake-off](docs/bake-offs/2026-12-18-knowledge-scaleup-hybrid-retrieval.md)):**
1. **Historical noise drowns active rules:** Across 6 local repos (`1,031` files / `12,119` sections), `673` files (`65.3%`) and `7,834` sections (`64.6%`) are point-in-time verification receipts, retired archives, or open/stale handoffs. In `shared-db` alone, `360` of `554` files (`262` in `docs/verification/` + `30` handoffs + investigations/archives) bury `50` authoritative rule/decision files, polluting `26/40` (`65%`) of unpruned top-3 search results.
2. **Manual 14-card annotation does not scale:** `shared-db` holds 50+ settled rule/decision files, yet manual `kb-decision` tags covered only 10 (`0/40` recall on the other 40 real queries).
3. **Undocumented rulings stay trapped in chats and issues:** Thousands of owner decisions and past AI-mistake resolutions live only in closed issues and the private transcript store (`42,944` segments), invisible to any repo-only search until extracted into structured cards.
4. **Duplicate rule copies split search ranking:** Repeating the same rule across multiple repos (`docs/AI_OPERATING_RULES.md`, `docs/development.md`, `docs/decisions/...`, `docs/owner-rulings-part-*.md`) dilutes ranking when authority tiering is weak.

## 7. Rejected approaches

The earlier five-query SQLite exercise was diagnostic. It found buyer eligibility but missed two exact-phrase searches and ranked a portal exception first in another. No product comparison or general success rate can be inferred from that sample. Likewise, Phase I's 14-card SQLite comparison showed no gain over direct lookup on 14 cards (Stage 4 closed with direct lookup for small hand-tagged catalogs), but **direct lookup over 14 hand-tagged cards is rejected as the scale-up architecture** because it scored `0/40` across broader repo rules and cannot absorb 10× more documentation.

**Additional approaches rejected by 2026-12-18 EST scale-up evidence:**
- **Unpruned full-text search over raw repo trees:** Scored only `25/40` (`62.5%`) R@5 with `26/40` (`65%`) top-3 results polluted by stale verification receipts and handoffs.
- **Keyword-only search (BM25 alone) at scale:** Even after pruning, BM25 dropped to `7/10` on indirect synonym paraphrases where staff wording avoids exact document titles (`9/10` with local hybrid search).
- **Cloud/paid embedding APIs or hosted vector SaaS:** Rejected for privacy boundaries (private DesignFlow/PopDAM/transcript material must never leave local machines for indexing) and recurring spend, because local offline `BAAI/bge-small-en-v1.5` runs in `8.6 ms` per query at `$0` API cost.
- **Bulk raw transcript ingestion into public repositories:** Rejected; raw `.jsonl` transcripts are private evidence (`transcript-query` skill). Only human/lead-verified, sanitized rulings enter public repos; proprietary or licensed rulings stay in authorized private repos.

Do not load whole archives, trust unverified recollections or require the owner to review every fragment. Do not put a binary search database or vector cache in Git or a synchronized folder. Concurrent edits, access boundaries and revocation need inspectable records. Never treat a shared retrieval result as independent review. On Windows a test helper named hostname recursively started Git Bash. Preserve the function-based regression fix in tests/test-ai-adopt-globals.sh.

## 8. Decisions on December 17–18, 2026

**Locked for Phase I & Phase II (do not relitigate):**
- Keep versioned Markdown as the single human-readable source of truth, section-level authority, one canonical owner per decision, private-by-default capture outside checkouts, no automatic private publication, bounded task selection, immediate readback, fresh independent discovery, explicit fail-closed states, and outcome grading. Oracle employee operations remain strictly separate.
- **Locked 2026-12-18 EST (Phase II three-tier corpus taxonomy):** Every repo document maps deterministically to `authoritative` (`docs/business-rules/`, `docs/decisions/`, or explicit `kind: decision|policy|rule` with active status), `reference` (active guides/specs), or `historical` (`HANDOFF.d/`, `docs/verification/`, `docs/archive/`, `docs/investigations/`, `docs/_drafts/`, or `status: done|stale|archived|retired|superseded|closed`). Default agent retrieval strictly excludes `historical` (`stale@3 = 0%`).
- **Locked 2026-12-18 EST (Phase II local authority-first hybrid retrieval):** Use disposable local-only indexes (never committed to Git or Dropbox/Seafile) combining SQLite FTS5 BM25 + local offline `BAAI/bge-small-en-v1.5` embeddings fused via Reciprocal Rank Fusion with authority-first weighting (`authoritative > reference`, demoting bake-offs and migration notes), partitioned strictly by principal, repository authorization, and source revision. If embeddings or SQLite are unavailable or corrupt, fail back transparently to verified direct lookup (`retrieve.py`) and surface a clear warning—never crash or broaden access.
- **Locked 2026-12-18 EST (Phase II high-capacity recording & recovery):** Support single-command structured card recording (`ai-kb record`) with incremental single-card embedding updates (`< 100 ms`) so documenting 10× more rulings stays fast and bounded. Recover prior undocumented rulings from closed issues and `ai-transcript-query` strictly through lead-verified, public-boundary-checked cards routed to their owning public or private repository.

**Open by evidence (implementer judgment within criteria):**
- Exact RRF fusion weights and authority-tier multipliers (starting point from 2026-12-18 bake-off: `1.0` BM25 + `1.35` semantic, `1.85×` authoritative boost, `0.65×` bake-off/migration-note demotion; tune only on held-out queries without regressing `R@3 >= 95%` or `stale@3 = 0%`).
- Whether to upgrade from `BAAI/bge-small-en-v1.5` to a newer pinned local model if a later bake-off proves >= 5% Recall@1 gain on unseen paraphrases with `< 30 ms` query latency on both Windows and Ubuntu CPU.
- Client-specific automatic startup hooks for hookless clients (Codex/Antigravity) and authorized cross-machine private-note transport.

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

---

### Phase II — Full-Scale Organization, Recovery and Hybrid Retrieval (Stages 7–10)

Added December 18, 2026 EST after the [six-repository scale-up benchmark](docs/bake-offs/2026-12-18-knowledge-scaleup-hybrid-retrieval.md). Each stage below is a context cut point: run `fresh-session` at each cut and re-read downstream stages before starting. No step may wait longer than 30 minutes; a closed item never holds work.

#### Stage 7: Corpus organization, stale-doc pruning and duplicate consolidation

**Goal:** Eliminate the 65% historical noise drowning active rules across all twelve repositories and ensure every active rule has one canonical authoritative home.

- **7a · `lead-only` · depends on Stage 4 (`#3634`).** *Reason: Defines trust-boundary tier rules that decide which files govern agent decisions.* Implement `tools/repo_knowledge/tiering.py` with `classify_document(rel_path, frontmatter) -> Tier` (`authoritative` | `reference` | `historical`), `split_section_cards(repo_name, path, rel_path) -> list[Card]`, and `audit_repository(root) -> AuditReport`. Reuse four-key header parsing from `bin/ai-doc-health`. Reject symlinks, path traversal, oversized cards (`> 1,600` chars per chunk), and prompt-injection directives inside card metadata. Expose `ai-kb audit --repo PATH` in `bin/ai-kb`.
  - **Verification gate:** `python -m unittest tools/repo_knowledge/tests/test_tiering.py` passes on Windows (PowerShell + Git Bash) and Ubuntu Linux; `ai-kb audit --repo ../shared-db` classifies `docs/verification/**` and `HANDOFF.d/**` as `historical` (`0` authoritative false positives) and `docs/business-rules/**` + active `docs/decisions/**` as `authoritative`.
- **7b · `helper-ok` · depends on 7a.** *Reason: Mechanical inventory across known repositories using 7a's deterministic auditor.* Run `ai-kb audit` across all twelve canonical repositories (`shared-db`, `poppim-web`, `popcrm-web`, `popdam3`, `theoracle` engineering, `ai-devops`, and the six DesignFlow repos) and produce a per-repo cleanup manifest listing: (1) open handoffs whose linked GitHub issue is already closed (candidates for verification only), (2) missing/invalid four-key frontmatter, and (3) duplicate rule prose repeated across sibling docs.
  - **Stop-and-ask trigger:** Stop and report to the lead if any repository is inaccessible, if a handoff has no `issue:` contract block (cannot prove finished), or if two active docs contradict each other on business meaning.
  - **Verification gate:** Save the inventory to local scratch. Before retirement, confirm issue closure on GitHub and verify each deliverable against its acceptance evidence. Keep the handoff open if any proof is missing.
- **7c · `lead-only` · depends on 7b.** *Reason: Retiring handoffs, consolidating duplicate rule copies, and updating shared documentation skills change repository authority and standing workflow instructions.* Open scoped PRs per owning repository (starting with `shared-db`, `popdam3`, `theoracle` engineering, and `ai-devops`) to retire only handoffs verified complete in 7b, mark superseded docs `status: stale` (preserving history), replace duplicate copies with links to the single canonical decision doc, and regenerate `docs/INDEX.md` with `ai-doc-health --fix-index`. In `popcre/ai-devops` (only after 7a lands on `main`), update two shared skills:
  - `skills/shared/repo-docs-overhaul/SKILL.md`: add the three-tier layout (`authoritative` / `reference` / `historical`), duplicate-rule consolidation, and `ai-kb audit` verification step.
  - `skills/shared/handoff-writer/SKILL.md`: require the three-line finish-condition contract block (`issue:`, `status:`, `owner:`) across all twelve repositories and explicitly prohibit leaving permanent business or design rulings buried only inside temporary handoffs.
  - **Verification gate:** Each repository PR passes `ai-doc-safety --changed origin/main`, `ai-public-boundary-check`, and `ai-doc-health`; the skill PR passes `tools/context-audit/context-audit.py --strict` and `tests/test-ai-install-skills.sh`; post-cleanup `ai-kb audit` shows `0` unretired handoffs verified complete in 7b and `0` conflicting duplicate authoritative cards in touched repos.

#### Stage 8: Recover undocumented rulings and enable high-capacity recording

**Goal:** Rescue settled owner rulings and recurring mistake lessons trapped in past chats and closed issues, and give every agent a fast, low-friction way to record new decisions so documentation volume can safely grow 10×.

- **8a · `lead-only` · depends on Stage 7.** *Reason: Crosses private-transcript and public-repository privacy boundaries and verifies business authority.* Implement `tools/repo_knowledge/recover.py` and `bin/ai-kb` subcommand `ai-kb record --repo PATH --scope SCOPE --kind decision|rule|incident --title TITLE` (stdin body) which validates four-key frontmatter, attaches optional `kb-decision` metadata, checks `boundary.scan_payload` before writing to any public repo, prevents duplicate scope collisions, refreshes `docs/INDEX.md`, and triggers an incremental hybrid-index update when Stage 9 is installed.
  - **Verification gate:** `python -m unittest tools/repo_knowledge/tests/test_recover.py` passes on Windows and Ubuntu; recording a synthetic card in a temporary public repo rejects secrets/personal identifiers/raw transcript markers and accepts clean public-safe cards in `< 100 ms`.
- **8b · `helper-ok` · depends on 8a.** *Reason: Mechanical candidate extraction from read-only closed issues and topic-cut transcript store using fixed query filters.* Using `ai-transcript-query` (`--topic owner-decision`, `--topic business-rules`, `--topic ai-mistakes`) and closed PR/issue summaries in each pilot repo, build a **local private candidate queue** (outside Git!) of recurring undocumented rulings grouped by target repository and topic, with source segment IDs and dates. Never copy raw transcript text into any repository.
  - **Stop-and-ask trigger:** Stop and report to the lead if `ai-transcript-query --stats` reports `UPLOAD-BROKEN` or `INGEST-LAG`, if any candidate contains licensed/customer/employee identifiers, or if two segments show conflicting owner rulings.
  - **Verification gate:** Candidate queue lists >= 25 verified undocumented rulings spanning `shared-db`, `dflow_plm`, `popdam3`, `popcrm-web`, and `oracle` engineering, each mapped to an owning repo and public/private classification.
- **8c · `lead-only` · depends on 8b.** *Reason: Decides public-vs-private routing and owner-authority verification for every published rule and updates shared closeout skills.* Review every candidate from 8b against current primary sources, drop obsolete/superseded items, escalate any unresolved proprietary contradiction to Albert, and commit sanitized public-safe rulings to their owning public repos (and restricted/licensed rulings strictly to authorized private repos) via `ai-kb record` and normal PRs. After 8a lands on `main`, update two shared skills in `popcre/ai-devops`:
  - `skills/shared/session-docs-update/SKILL.md`: require recording durable session rulings via `ai-kb record` into the `authoritative` tier (not scattered prose or bloated `AGENTS.md`) and marking replaced docs `status: stale`.
  - `skills/shared/wrap-up/SKILL.md`: add a closeout check confirming every new ruling discovered in the session was promoted into a proper decision/rule card (never left only in a handoff). When an issue closes, review its handoff under Stage 7b. Keep it open until acceptance evidence confirms every deliverable landed.
  - **Verification gate:** Every merged ruling PR passes `ai-doc-safety`, `ai-public-boundary-check`, and `tools/context-audit/context-audit.py --strict`. Run `tests/test-ai-install-skills.sh` on the shared-skill PR in `popcre/ai-devops`. Oracle employee operations knowledge remains untouched.

#### Stage 9: Build authority-first local hybrid search engine

**Goal:** Deliver fast (`< 50 ms`), zero-cost, 100% local offline hybrid retrieval (`SQLite FTS5` + local `BAAI/bge-small-en-v1.5` dense embeddings) that scales to 10,000+ cards across all twelve repositories with `0%` stale pollution and automatic rollback to direct lookup.

- **9a · `lead-only` · depends on 7a (parallel with Stage 8).** *Reason: Governs permission partitioning, revocation fail-closed behavior, offline model pinning, and ranking policy.* Implement `tools/repo_knowledge/hybrid_index.py`:
  - **Storage location:** OS user-private cache directory outside Git and cloud sync (`~/.cache/pop-repo-knowledge/hybrid/` on Linux, `%LOCALAPPDATA%\pop-repo-knowledge\hybrid\` on Windows), mode `0700`, partitioned by `(principal, policy_version, repo_id, verified_head_sha, model_id)`.
  - **Schema & build:** SQLite FTS5 table (`porter unicode61`, column weights `title=3.0, section=2.0, body=1.0`) + float32 normalized embedding matrix (`numpy` `.npy` + manifest JSON with SHA-256 checksums) built strictly from `tier != "historical"` cards produced by `tiering.py` at verified official revisions.
  - **Ranking:** Reciprocal Rank Fusion (`1.0 / (40 + bm25_rank) + 1.35 / (40 + sem_rank)`), multiplied by `1.85` for `authoritative` cards and `0.65` for bake-off/migration-note reference cards, deduplicated by canonical source, returning bounded section pointers (`<= 6,144` bytes UTF-8) with revision links and `tier`/`status` tags—never raw text dumps that blow context budgets.
  - **Incremental updates & model handling:** Single-card upsert (`upsert_card`) updates FTS5 + appends/replaces 1 vector in `< 100 ms`. Pin local `BAAI/bge-small-en-v1.5` (no silent network downloads during agent query; pre-cached during install or explicit `ai-kb index --download-model`).
  - **Fail-closed & rollback:** Any revoked/unverified repo access excludes that repo's partition immediately (never returns cached hits from an unauthorized repo). If embeddings (including `sentence-transformers` or the local model) or SQLite are unavailable or corrupt, use verified direct lookup via `retrieve.py` with an explicit `"mode": "direct-fallback"` warning.
  - **Verification gate:** `python -m unittest tools/repo_knowledge/tests/test_hybrid_index.py` passes all unit and adversarial tests on Windows (PowerShell + Git Bash) and Ubuntu Linux.
- **9b · `helper-ok` · depends on 9a.** *Reason: Thin CLI subcommand plumbing, Windows launcher verification, and mechanical skill-line wiring after 9a lands.* Wire `ai-kb index --repo PATH [--all] [--incremental]` and `ai-kb search --repo PATH [--repos ...] [--top K]` into `bin/ai-kb`, update `context.resolve()` to use `hybrid_index` when available (falling back cleanly to `retrieve.source_lookup`), confirm `config/machine-tools.tsv` keeps `ai-kb` registered on Windows, and add the incremental index refresh step (`ai-kb index --repo . --incremental`) to `skills/shared/session-docs-update/SKILL.md`, `skills/shared/wrap-up/SKILL.md`, and `skills/shared/repo-docs-overhaul/SKILL.md` (spruce-up and full setup). Never add these instructions before 9a is merged.
  - **Stop-and-ask trigger:** Stop and report to the lead if `context.resolve()` changes any existing Phase I `test_retrieve.py` or `test_review.py` contract, exceeds the 6,144-byte task / 12,288-byte reviewer budget, or introduces a `context-audit --strict` overlap/drift failure in the updated skills.
  - **Verification gate:** Existing 64+ tests in `tools/repo_knowledge/tests/` stay 100% green on Windows PowerShell, Windows Git Bash, and Ubuntu Linux; `tools/context-audit/context-audit.py --strict` and `tests/test-ai-install-skills.sh` pass; and `ai-kb search` returns verified pointers in `< 50 ms` warm.

#### Stage 10: Verify 12-repo scale, blind agent trials, deploy and rollback

**Goal:** Prove that the full Phase II architecture holds up at 10× volume and improves real end-to-end agent decisions across all supported clients before deploying fleet-wide or retiring interim guards.

- **10a · `helper-ok` · depends on Stages 8 and 9.** *Reason: Mechanical stress benchmark and metric aggregation using fixed scripts and sanitized scorecards.* Create `tools/repo_knowledge/tests/test_scale_pilot.py` and run a reproducible scale benchmark across all twelve repositories plus a 10× synthetic card expansion (`~40,000` active cards): measure full build time, incremental 1-card add time, p50/p95 query latency, Recall@1/3/5, MRR, and `stale@3`. Aggregate results cleanly without modifying any repository.
  - **Stop-and-ask trigger:** Stop and report to the lead if Recall@3 drops below `95%`, if any `historical` card appears in top 3 (`stale@3 > 0`), if p50 query latency exceeds `50 ms`, if 1-card incremental add exceeds `100 ms`, or if any cross-repo unauthorized card appears.
  - **Verification gate:** `test_scale_pilot.py` passes on Windows and Ubuntu; sanitized benchmark metrics logged under `docs/bake-offs/` via `bake-off-log`.
- **10b · `lead-only` · depends on 10a.** *Reason: Owns blind grading, rollout decision, protected cross-OS deployment, and rollback rehearsal.*
  1. Freeze a versioned blind evaluation refresh (preserving Phase I digests `ded2d8c7`, `db225092`, `9610af15` untouched) spanning real-template DesignFlow inputs, fixed prose checks, and unseen everyday paraphrases of newly recovered rulings across PopCRM, DesignFlow, PopDAM, `shared-db`, and Oracle engineering.
  2. Run isolated fresh-session trials on Claude Code, Codex, and Antigravity (Windows and Linux where supported) comparing Phase I direct lookup vs Phase II authority-first hybrid retrieval; verify zero critical misses, zero incorrect approvals, and zero privacy/cross-repo leaks.
  3. Install the merged toolkit via protected installers (`update.sh` on Ubuntu `hetz`, `bin/install-ai-devops-windows.ps1` on Windows `edge-dev` and `edge-dev4` with exact merged SHA), pre-cache the pinned local embedding model, verify live `ai-kb search`/`record`/`brief`/`pending`, and rehearse rollback (disabling embeddings and SQLite -> clean fallback to direct lookup with zero lost notes).
  4. Verify Phase I live-proof blockers (`designflow-item-master#446` after `#441` clears sandbox; `popcrm-web#91` atomic import) and synchronize `#3625`, `#3631–#3636`, `plan_repository-knowledge.md` STATUS, and open handoffs.
  - **Verification gate:** All acceptance metrics met, deployed SHA verified on Windows and Ubuntu, rollback drill passed, and `- [ ] live proof` checked off on `#3625` only after live application proof succeeds.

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
| Repo Markdown tiering & frontmatter (Stage 7) | Spoofed `kind: decision` inside `HANDOFF.d/` or `docs/verification/`, symlink escape, path traversal, oversized section (`>1600` chars), or prompt-injection frontmatter never enters `authoritative` tier | tiering.test_stale_and_hostile_frontmatter |
| Transcript & issue recovery (Stage 8) | Raw `.jsonl` excerpt, secret token, personal identifier, or conflicting duplicate scope rejected before write to any public repository | recover.test_privacy_and_transcript_boundary |
| Multi-repo hybrid cache & revocation (Stage 9) | Revoking access to one private repo immediately excludes its cards from hybrid results; tampered `.npy`/SQLite checksum or wrong principal cache is rejected and rebuilt safely | hybrid_index.test_permission_partition_and_revocation |
| Offline model & index failure (Stage 9) | Missing/corrupt local embedding model or unreadable SQLite FTS5 degrades cleanly to verified direct lookup with explicit fallback status and zero crash | hybrid_index.test_corruption_and_offline_fallback |
| 10× volume & cross-repo isolation (Stage 10) | 40,000-card stress index keeps `R@3 >= 95%`, `stale@3 = 0%`, p50 `< 50 ms`, incremental add `< 100 ms`, and zero unauthorized cross-repo card bleed | scale_pilot.test_ten_x_scale_and_no_bleed |

Also add pilot.test_division_scope, pilot.test_portal_exception and pilot.test_partial_delivery for the other three §9 workflows, plus `tools/repo_knowledge/tests/test_{tiering,recover,hybrid_index,scale_pilot}.py` for Phase II Stages 7–10. Inspect actual outputs and attempted writes using synthetic records and intercepted requests. Keep existing Bash suites tests/test-ai-doc-health.sh, tests/test-pop-business-rules-skill.sh, tests/test-ai-adopt-globals.sh, tests/test-ai-task-gates.sh and tests/test-ai-review-simple.sh green in isolated supported environments. Record platform skips. Run bin/ai-render-globals --check and CRM npm run lint, npm test and npm run build for CRM changes. Follow affected consumer suites and verify visible changes in the browser.

## 11. Operating constraints

Read AGENTS.md and docs/INDEX.md in each target first. Use one current upstream worktree per repository and task. Declare the task class and recheck before stronger actions. Use pop-business-rules for scope and shared-db-change before shared work. No production writes. Any shared structure change belongs in canonical shared-db through its own promotion process and is outside this pilot. Keep CRM's own landing rules, DesignFlow sandbox to develop to main under its GATEKEEPER, toolkit and shared library via pull requests. Respect protected branches, signed posts and managed installation. Never pull the installed toolkit. No secrets, raw transcripts, licensed rows, topology or proprietary examples in public artifacts. No hard-coded machine paths, silent fallback, new review veto or wait over 30 minutes. A closed item never holds work.

## 12. Access and local execution

Git and authenticated GitHub CLI were verified for the public toolkit. Check gh auth status without displaying tokens, git remote -v and git status -sb in the intended clone. Verify fresh access for every private source, never infer permission from a name. Use Windows PowerShell with Git Bash and Python 3, and Linux Bash with Python 3 and SQLite FTS5 when available. Test availability with an in-memory virtual table. For Phase II Stage 9 local semantic embeddings, verify `sentence-transformers` and locally cached `BAAI/bge-small-en-v1.5` (384-dim CPU model, ~130 MB disk, `$0` API cost); if absent on a machine, `hybrid_index` degrades cleanly to verified direct lookup until `ai-kb index --download-model` caches the model locally. For Stage 8 ruling recovery, read the local topic-cut transcript store only through `ai-transcript-query` (`skills/shared/transcript-query/SKILL.md`); never bulk-read raw `.jsonl` files or paste transcript text into public repositories. Tooling is local and needs no server or production login. Credential item N/A for synthetic work. Use existing managed client sessions and credentials only through the approved secret workflow if later required. No secret values in test results. Recheck each provider with its installed doctor before real trials.

For each new checkout install dependencies only per docs/development.md if present. Run §10 first. Exercise the CLI locally with `python bin/ai-kb catalog`, `python bin/ai-kb audit --repo .`, `python bin/ai-kb search --repo .`, and piping a synthetic task to `python bin/ai-kb brief`. Verify `note`, `pending`, `resume`, `record` and `reconcile` under a temporary isolated profile. No live data is needed for these checks.

## 13. Completion and rollback

- [ ] Update this STATUS table and §5 on each increment via session-docs-update. Done rows require an exact revision, test artifact or repeatable command. A ticket alone is insufficient.
- [ ] Complete Phase II Stages 7–10 (tiering/pruning across 12 repos, ruling recovery + `ai-kb record`, local authority-first hybrid index with permission partitioning, synchronized updates to `repo-docs-overhaul`, `handoff-writer`, `session-docs-update`, and `wrap-up` timed with Stages 7–9, and 12-repo + 10× scale verification).
- [ ] Complete remaining Phase I live-proof gates (`designflow-item-master#446` sandbox cutover after `#441`, `popcrm-web#91` atomic import, and refreshed blind suite with zero critical misses).
- [ ] Lead verifies scoped diff, author identity, tests, docs index and public boundary. Commit only owned changes, push, run required checks and merge by repo policy. Keep `- [ ] live proof` unchecked on the same issue until demonstrated.
- [ ] Follow docs/deployment.md from the merged toolkit, install via bin/install-ai-devops-windows.ps1 on Windows and update.sh on Linux under installation gates. Verify exact installed revisions, preserved local instructions, fresh clients, independent reviewer, recovery, local hybrid search, and rollback on each supported platform.
- [ ] Demonstrate §9 acceptance, document unsupported surfaces and failure rates. Missing authority, stale policy, access leaks or critical misses prevent widening the affected pilot. **Rollback:** disable hybrid/embedding index (returns automatically to verified `retrieve.py` direct lookup), remove disposable local index cache, roll back to last verified managed release, invalidate review copies, retain canonical Markdown decisions and unresolved protected notes, and rerun safety and recovery checks.
- [ ] Confirm each child and parent proof, update application guides, retire open handoffs (`2026-12-17T2358Z-edge-dev4-codex-knowledge-trials.md` and `2026-12-18T1130Z-edge-dev-antigravity-repo-knowledge-scaleup.md`) and their backlinks together at final closure. Never rewrite HANDOFF.md.

## Self-audit

1. **Could a brand-new AI session with no project knowledge and no context from this conversation execute this plan to perfection, without asking me anything?** Yes. §§1–5 explain both the original Phase I incidents and the December 18 scale-up audit/benchmark (`docs/bake-offs/2026-12-18-knowledge-scaleup-hybrid-retrieval.md`) with exact commit SHAs (`8e641deb`, `a3d41b64`, `93bf8375`); §9 Stages 7–10 name exact target files (`tiering.py`, `recover.py`, `hybrid_index.py`, `bin/ai-kb`), function contracts, dependencies, verification gates, `lead-only` / `helper-ok` splits, and explicit stop-and-ask triggers; §10 names every unit and adversarial test; §§11–13 define constraints, offline model/transcript access, and rollback.
2. **Does the plan carry every piece of background, nuance, and reasoning I currently hold — including what we ruled out and why?** Yes. §6 documents the four scale-up root causes (65% historical noise across 1,031 files / 12,119 sections, 14-card manual tagging ceiling, undocumented rulings in 42,944 transcript segments, duplicate copies splitting rank); §7 explicitly records why unpruned BM25, BM25-only on indirect paraphrases, tiny manual-only lookup, cloud embedding APIs, and raw transcript ingestion were rejected; §8 separates locked decisions (three-tier taxonomy, local offline hybrid search, incremental capture, direct-lookup fallback) from open tuning criteria.
3. **Is the ultimate goal stated clearly enough that the implementer could make a correct judgment call if a step turns out to be wrong?** Yes. §1 states the plain-English business goal for growing multi-repository scale (immediate discovery of settled rules, zero obsolete noise, fast high-capacity recording, independent reviewer verification, and Oracle operations separation) and explicitly mandates: *"If a step conflicts with this goal, the goal wins — stop and flag it."*

## Lead launch prompt

```text
Own #3625 in popcre/ai-devops. Read AGENTS.md, docs/INDEX.md, plan_repository-knowledge.md STATUS, docs/bake-offs/2026-12-18-knowledge-scaleup-hybrid-retrieval.md, and HANDOFF.d/2026-12-18T1130Z-edge-dev-antigravity-repo-knowledge-scaleup.md first. Do not re-plan or repeat the frozen Phase I baseline. Start Phase II at Stage 7 (corpus tiering, stale-handoff pruning, and duplicate consolidation), then execute Stages 8, 9, and 10 in order while tracking remaining Phase I live-proof gates (designflow-item-master#446 after #441 clears sandbox, and popcrm-web#91).

You own all lead-only steps (7a, 7c, 8a, 8c, 9a, 10b), including trust boundaries, privacy checks, public-vs-private routing, authority verification, blind grading, merges, protected cross-OS installs, and live proof. Delegate only the marked helper-ok steps (7b, 8b, 9b, 10a) with exact file/gate scopes.

Your helper is your own tool's smaller model — Haiku (high effort) for Claude Opus, Luna (high) for Sol, GLM Flash for GLM MAX, Mimo Flash for Mimo Pro. Never a full-strength model.
Read https://github.com/popcre/ai-devops/blob/main/templates/system/model-tier-delegation.md. Require finished work or an evidenced blocker; no helper design decisions, merges, or GitHub posts; enforce every stop-and-ask trigger; take work back after 30 minutes stuck.

Run all §10 unit, adversarial, and Bash test suites plus context-audit --strict and tests/test-ai-install-skills.sh yourself. Update the four shared documentation skills (`repo-docs-overhaul`, `handoff-writer`, `session-docs-update`, `wrap-up`) only as their backing Stage 7–9 commands land on main—never ahead of implementation. Never commit raw transcripts, secrets, or proprietary/licensed content to public repositories, never use cloud embedding APIs, preserve direct-lookup rollback and Oracle product separation, and keep #3625, #3631-#3636, STATUS, and handoffs synchronized.
```
