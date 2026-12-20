---
issue: 3625
status: CLOSED
owner: Antigravity lead for #3625 scale-up
---

# Repository knowledge Phase II scale-up plan, audit fixes, and wrap-up handoff

## 0. BUSINESS DECISIONS ONLY THE OWNER CAN MAKE

None currently blocking Stage 7 start or the deferred reviewer-default cleanup below.

**Already settled — do NOT re-ask:**
- **2026-12-18 EST:** Owner authorized expanding [#3625](https://github.com/popcre/ai-devops/issues/3625) to Phase II (three-tier organization, ruling recovery via `ai-transcript-query`, local zero-cost authority-first hybrid retrieval, and timed updates to the four shared documentation skills).
- **2026-12-18 EST:** Owner confirmed Muse Spark 1.3 Contributor is deprecated/mothballed (`ask-muse` must not be used) and wants `gpt-6.3-astra` as the default Codex reviewer/second-opinion model instead of `gpt-6.2-astra`.
- **2026-12-12 EST:** Owner mothballed Muse (`ask-muse` / `muse-spark-1.3-contributor`; see [`config/reviewer-registry.json`](https://github.com/popcre/ai-devops/blob/main/config/reviewer-registry.json#L11)).
- **Standing:** Oracle employee-facing operations knowledge stays completely separate from engineering repository knowledge.

Escalate to Albert ONLY if Stage 8 ruling recovery surfaces an unresolved business contradiction or asks to publish proprietary terms into a public repository.

## 1. What this application is

The engineering knowledge toolkit in [popcre/ai-devops](https://github.com/popcre/ai-devops) serves AI coding agents (Claude Code, Codex, Antigravity, GLM/ZCode, MiMo) and independent PR reviewers across POP Creations' twelve canonical repositories (`shared-db`, `poppim-web`, `popcrm-web`, `popdam3`, `theoracle` engineering, `ai-devops`, and the six `designflow-*` repositories). It runs locally on Windows development machines (`edge-dev`, `edge-dev4`, `916`, `4837`) and Ubuntu (`hetz`) with zero cloud embedding SaaS.

## 2. What we set out to do this session, and why

1. **Finish Phase I continuation of [#3625](https://github.com/popcre/ai-devops/issues/3625):** Independently adjudicate the 17 supplementary misses, run matched DesignFlow replays resolving Claude vs GLM, complete the 21 unstarted Antigravity paraphrase assignments, ship and verify toolkit fixes on Windows and Ubuntu, and close Stage 4 ([#3634](https://github.com/popcre/ai-devops/issues/3634)).
2. **Design and prove Phase II full-scale organization, recovery, and hybrid retrieval:** Owner noted Phase I only covered two narrow incidents and 14 hand-tagged cards while POP's 12 repositories hold 1,000+ Markdown files / 12,000+ sections and 42,944 topic-cut transcript segments. We tested pruning + ruling recovery + local offline hybrid search, wrote the Phase II plan (Stages 7–10) with timed updates to four shared documentation skills, audited the plan independently, merged the audit fixes, and synchronized [#3625](https://github.com/popcre/ai-devops/issues/3625).

## 3. Current state — what is true right now

- **Phase I foundation landed & verified:**
  - Toolkit fixes merged in [PR #3718](https://github.com/popcre/ai-devops/pull/3718) ([`8e641deb`](https://github.com/popcre/ai-devops/commit/8e641deb)), installed and live-verified (including rollback drill) on Ubuntu (`hetz`) and Windows (`edge-dev`, `edge-dev4`). Stage 4 ([#3634](https://github.com/popcre/ai-devops/issues/3634)) is **CLOSED**.
  - Item Master [#446](https://github.com/popcre/designflow-item-master/issues/446) commits through `93bf8375` passed 18/18 real-XLSX tests + 7/7 live read-only dual-source checks; kept preserved locally on `edge-dev4` behind 14 unrelated `#441` sandbox files. PopCRM `#91` atomic import remains open for live proof.
  - Prior Phase I trial handoff remains open for those Phase I live-proof gates: [`HANDOFF.d/2026-12-17T2358Z-edge-dev4-codex-knowledge-trials.md`](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-17T2358Z-edge-dev4-codex-knowledge-trials.md).
- **Phase II scale-up benchmark & plan landed & audited on `main`:**
  - Read-only 6-repo 40-query scale-up bake-off logged in [`docs/bake-offs/2026-12-18-knowledge-scaleup-hybrid-retrieval.md`](https://github.com/popcre/ai-devops/blob/main/docs/bake-offs/2026-12-18-knowledge-scaleup-hybrid-retrieval.md): current `ai-kb` `0/40`, raw unpruned BM25 `25/40` (`26/40` stale in top 3), pruned BM25 `37/40`, authority-first hybrid `39/40` (`97.5%`, `9/10` hard indirect paraphrases, `0/40` stale, `8.6 ms` local query, `12 ms` incremental 1-card embed, `$0` API cost).
  - Canonical plan [`plan_repository-knowledge.md`](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md) updated with Phase II Stages 7–10, timed skill updates (`repo-docs-overhaul`, `handoff-writer`, `session-docs-update`, `wrap-up`), and all three Blocking fixes from the independent Codex (`gpt-6.2-astra`) audit in [PR #3723](https://github.com/popcre/ai-devops/pull/3723), [PR #3725](https://github.com/popcre/ai-devops/pull/3725), [PR #3727](https://github.com/popcre/ai-devops/pull/3727), [PR #3729](https://github.com/popcre/ai-devops/pull/3729), and [PR #3730](https://github.com/popcre/ai-devops/pull/3730) ([`84f55663`](https://github.com/popcre/ai-devops/commit/84f55663)).
  - GitHub issue [#3625](https://github.com/popcre/ai-devops/issues/3625) is synchronized with [`84f55663`](https://github.com/popcre/ai-devops/commit/84f55663) (`60,237` chars, `- [ ] live proof` preserved).
- **Not started yet:** Phase II implementation (**Stage 7** onward) and the two deferred reviewer-config bugs discovered during wrap-up (Section 5 & 6 below).

## 4. Everything we tried that did NOT work

1. **GLM 5.4 high plan audit (two attempts, 30 minutes total):** On Ubuntu `hetz`, GLM 5.4 high burned ~30,000 reasoning tokens / ~8 minutes per model turn; the first run (tool-reading 15 files) timed out at 1200s on iteration 5, and a second inline-context run timed out at 600s after 8 minutes on turn 0 + a tool call. Do not feed huge multi-file audits to `ai-glm` at `high` effort without tighter prompts or fallback.
2. **Muse Spark 1.3 Contributor fallback:** Both Meta direct API (`model muse-spark-1.3-contributor does not exist or you lack access`) and OpenRouter (`meta/muse-spark-1.3-contributor is not a valid model ID`) rejected the call because Muse Spark 1.3 was deprecated and `ask-muse` was mothballed on 2026-12-12, yet stale instructions still directed Antigravity to fall back to it (see Section 5).
3. **Full `<details>` snapshot on GitHub issue #3625:** Replacing Phase II in `#3625` without trimming duplicated Phase I sections exceeded GitHub's 65,536-character body limit (`68,072` -> `66,379` chars). Trimming Phase I §§3–5 and Stages 1–6 inside `<details>` to canonical links brought `#3625` cleanly to `60,237` chars.
4. **PowerShell UTF-8 pipe into `boundary.py --stdin`:** Windows PowerShell cp1252 pipe mangled UTF-8 characters. Always scan exact UTF-8 bytes directly in Python (`boundary.scan_payload(path.read_bytes())`).

## 5. Root causes and key findings

### A. Phase II audit findings (all fixed in [`plan_repository-knowledge.md`](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md) at [`84f55663`](https://github.com/popcre/ai-devops/commit/84f55663))
1. **Cross-OS runtime gap:** `hetz` Ubuntu has only `numpy`, `edge-dev4` Windows has `numpy` + `onnxruntime`, and only `edge-dev` had PyTorch/`sentence-transformers`. Plan now standardizes on lightweight ONNX CPU inference (`onnxruntime` + `tokenizers`/`fastembed`), explicit installer provisioning, and proving active hybrid mode on all three fleet hosts.
2. **Live revocation vs latency:** Caching `verified_head_sha` with a TTL would weaken fail-closed revocation in [`tools/repo_knowledge/context.py#L34-L43`](https://github.com/popcre/ai-devops/blob/main/tools/repo_knowledge/context.py#L34-L43). Plan now preserves live `official_head()` checks and measures `< 50 ms` warm local ranking separately from end-to-end verified `ai-kb brief`.
3. **Rollback retention & `doc-health` schema:** [`tools/repo_knowledge/context.py#L53`](https://github.com/popcre/ai-devops/blob/main/tools/repo_knowledge/context.py#L53) greps `<!-- kb-decision ` on direct fallback, and [`docs/doc-health.md#L61-L81`](https://github.com/popcre/ai-devops/blob/main/docs/doc-health.md#L61-L81) allows only `decision|living|ops|spec|plan|proof|archive`. Plan now requires valid `kind` values and mandatory `kb-decision` metadata on `authoritative` cards written by `ai-kb record`.
4. **Repo scope & reviewer isolation:** [`tools/repo_knowledge/context.py#L9-L11`](https://github.com/popcre/ai-devops/blob/main/tools/repo_knowledge/context.py#L9-L11) (`APPS`) omits `poppim-web`, `ai-devops`, and `shared-db`; [`tools/repo_knowledge/reviewer.py#L16-L29`](https://github.com/popcre/ai-devops/blob/main/tools/repo_knowledge/reviewer.py#L16-L29) bypasses `context.resolve()` for public-only packets. Plan now separates `INDEXABLE_REPOS` from `APPS` and tests `exception_to` pairing, `disputed` refusal, Oracle exclusion, and public-only reviewer isolation.

### B. Deferred by wrap-up scope freeze (NOT fixed in this session — fix in a clean PR!)
1. **Stale Muse Spark 1.3 Contributor fallback references (mothballed 2026-12-12, still active in globals/docs/doctor):**
   - [`templates/system/global-overrides/antigravity.append#L43`](https://github.com/popcre/ai-devops/blob/main/templates/system/global-overrides/antigravity.append#L43) and rendered [`templates/system/AGENTS-global-antigravity.md#L326`](https://github.com/popcre/ai-devops/blob/main/templates/system/AGENTS-global-antigravity.md#L326) still instruct Antigravity to replace slow/stuck GLM with *"Muse Spark 1.3 Contributor (`ask-muse` / `ai-muse`)"*.
   - [`AGENTS.md#L144-L149`](https://github.com/popcre/ai-devops/blob/main/AGENTS.md#L144-L149) still lists Muse in the 5-reviewer fallback order even though [`config/reviewer-registry.json#L11`](https://github.com/popcre/ai-devops/blob/main/config/reviewer-registry.json#L11) already removed it (`codex, glm, antigravity, deepseek`).
   - [`bin/ai-second-opinion`](https://github.com/popcre/ai-devops/blob/main/bin/ai-second-opinion) + [`config/reviewer-routes.json#L18-L27`](https://github.com/popcre/ai-devops/blob/main/config/reviewer-routes.json#L18-L27) + [`config/tool-versions.json#L22`](https://github.com/popcre/ai-devops/blob/main/config/tool-versions.json#L22) still allow `ai-muse doctor` to return `OK` without reporting Muse as mothballed/retired.
2. **Hardcoded `gpt-6.2-astra` default instead of `gpt-6.3-astra`:**
   - Zero occurrences of `gpt-6.3-astra` exist anywhere in `origin/main`.
   - [`bin/ai-review-simple#L96-L102`](https://github.com/popcre/ai-devops/blob/main/bin/ai-review-simple#L96-L102) (imported by [`bin/ai-second-opinion`](https://github.com/popcre/ai-devops/blob/main/bin/ai-second-opinion)) and [`bin/ai-codex-review#L33`](https://github.com/popcre/ai-devops/blob/main/bin/ai-codex-review#L33) hardcode `AI_CODEX_MODEL:-gpt-6.2-astra`.
   - [`AGENTS.md#L144`](https://github.com/popcre/ai-devops/blob/main/AGENTS.md#L144), [`config/reviewer-registry.json#L11`](https://github.com/popcre/ai-devops/blob/main/config/reviewer-registry.json#L11), [`docs/owner-rulings.md#L293-L321`](https://github.com/popcre/ai-devops/blob/main/docs/owner-rulings.md#L293-L321), [`skills/shared/codex-handoff/SKILL.md#L29`](https://github.com/popcre/ai-devops/blob/main/skills/shared/codex-handoff/SKILL.md#L29), and [`templates/system/global-overrides/antigravity.append#L38`](https://github.com/popcre/ai-devops/blob/main/templates/system/global-overrides/antigravity.append#L38) all reference `gpt-6.2-astra` (Astra execution-block regex `ASTRA_MODEL_RE` already blocks `gpt-6.3-astra` for execution automatically, but prose lists should stay current too).

## 6. Exact next steps

1. **Quick reviewer-default & Muse-retirement cleanup PR (independent of Stage 7 — do first or in parallel):**
   - Probe live `codex exec -m gpt-6.3-astra` (read-only) to confirm the exact slug accepted on Albert's Codex subscription.
   - Update [`bin/ai-review-simple#L96-L102`](https://github.com/popcre/ai-devops/blob/main/bin/ai-review-simple#L96-L102), [`bin/ai-codex-review#L33`](https://github.com/popcre/ai-devops/blob/main/bin/ai-codex-review#L33), [`config/reviewer-registry.json#L11`](https://github.com/popcre/ai-devops/blob/main/config/reviewer-registry.json#L11), [`AGENTS.md#L144-L149`](https://github.com/popcre/ai-devops/blob/main/AGENTS.md#L144-L149), and [`docs/owner-rulings.md`](https://github.com/popcre/ai-devops/blob/main/docs/owner-rulings.md) from `gpt-6.2-astra` to `gpt-6.3-astra`.
   - Remove the stale Muse Spark 1.3 fallback line in [`templates/system/global-overrides/antigravity.append#L43`](https://github.com/popcre/ai-devops/blob/main/templates/system/global-overrides/antigravity.append#L43), re-render globals (`bin/ai-render-globals`), remove Muse from [`AGENTS.md#L144-L149`](https://github.com/popcre/ai-devops/blob/main/AGENTS.md#L144-L149), and make `ai-muse` / `ai-muse doctor` fail closed as mothballed (or remove `ai-muse` from active installers per 2026-12-12 ruling).
   - **Verification gate:** `tests/test-ai-review-simple.sh`, `tests/test-ai-adopt-globals.sh`, `bin/ai-render-globals --check`, `ai-codex doctor` shows `model: gpt-6.3-astra`, `ai-muse doctor` reports retired/mothballed, PR merged to `main`, and installed on Windows (`edge-dev`, `edge-dev4`) and Ubuntu (`hetz`) via protected installers + `bin/ai-adopt-globals`.
2. **Start [#3625](https://github.com/popcre/ai-devops/issues/3625) Phase II Stage 7a (`lead-only`):**
   - Follow [`plan_repository-knowledge.md#stage-7-corpus-organization-stale-doc-pruning-and-duplicate-consolidation`](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md#stage-7-corpus-organization-stale-doc-pruning-and-duplicate-consolidation): implement `tools/repo_knowledge/tiering.py` + `ai-kb audit --repo PATH` + `tools/repo_knowledge/tests/test_tiering.py`.
   - **Verification gate:** `test_tiering.py` passes on Windows (PowerShell + Git Bash) and Ubuntu; `ai-kb audit` on `shared-db` classifies `docs/verification/**` and `HANDOFF.d/**` as `historical` (`0` authoritative false positives).
3. **Continue Phase II Stages 7b → 7c → 8 (parallel with 9 after 7a) → 10:**
   - Follow [`plan_repository-knowledge.md`](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md) strictly, updating the four shared skills only as their backing Stage 7–9 commands land on `main`, and preserving Phase I live-proof blockers (`designflow-item-master#446` behind `#441`, `popcrm-web#91`).
   - **Verification gate:** Every stage gate in [`plan_repository-knowledge.md#9-execution`](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md#9-execution) and [`plan_repository-knowledge.md#10-tests-and-hostile-inputs`](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md#10-tests-and-hostile-inputs) passes, active hybrid search is verified on all three hosts, rollback drill passes, and `- [ ] live proof` on `#3625` is checked only after live proof passes.

## 7. Constraints and gotchas in force

- `popcre/ai-devops` and `popcre/shared-db` are **public**; never commit raw transcript text, customer/licensor/employee names, proprietary contract terms, internal IPs, or secrets.
- Always use `bin/ai-gh` (never raw `gh`), merge through the queue (`bin/ai-gh pr merge <pr> --auto`, never `--admin` or `--squash`), sign every GitHub post, and verify `git var GIT_COMMITTER_IDENT` shows `Albert Hazan <u2giants@users.noreply.github.com>`.
- Never `git pull` installed checkouts; install only via protected `update.sh` (Ubuntu) and `bin/install-ai-devops-windows.ps1` (Windows) at exact merged SHAs.
- Oracle employee-facing operations knowledge stays completely separate. No cloud embedding APIs, no new merge vetoes, no waits > 30 minutes.
- Never rewrite root [`HANDOFF.md`](https://github.com/popcre/ai-devops/blob/main/HANDOFF.md) or edit another session's `HANDOFF.d/` file.

## 8. Access and environment

- GitHub CLI (`bin/ai-gh`) authenticated as `u2giants` with access to `popcre/*`.
- Local `ai-codex` and `ai-glm` installed on Windows (`edge-dev`, `edge-dev4`) and Ubuntu (`hetz`); installed `ai-devops` checkout on `edge-dev` is at `77218f53` (needs protected install after the next toolkit/global update lands on `main`).
- Fleet Python runtimes verified 2026-12-18: `edge-dev` has `numpy`/`torch`/`sentence_transformers`; `edge-dev4` has `numpy`/`onnxruntime`; `hetz` Ubuntu has `numpy` only (Stage 9 standardizes on lightweight ONNX CPU inference provisioned by installers).
- Secrets live in 1Password vault `vibe_coding` (no secrets were touched or exposed in this session).

## 9. Open questions and risks

- **Codex `gpt-6.3-astra` slug verification:** Before switching defaults in code, verify with one live read-only `codex exec -m gpt-6.3-astra` probe that the ChatGPT subscription accepts `gpt-6.3-astra` at `medium` effort.
- **GLM 5.4 high latency risk:** z.ai `GLM-5.4` at `high` effort took ~8 minutes/turn on 2026-12-18; keep reviewer fallback healthy (`codex -> glm -> antigravity -> deepseek`) and never let a slow reviewer block work.
- **Stage 10 fleet parity risk:** Ensure the lightweight ONNX runtime installs cleanly without compiler/wheel issues on Python 3.12 (Ubuntu `hetz`, Windows `edge-dev4`) and Python 3.13 (Windows `edge-dev`).
- **Phase I live-proof dependencies:** `designflow-item-master#446` remains gated on `#441` clearing `sandbox-albert`; `popcrm-web#91` atomic import remains open.
