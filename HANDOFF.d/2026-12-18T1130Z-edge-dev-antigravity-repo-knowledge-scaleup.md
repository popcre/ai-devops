---
issue: 3625
status: OPEN
owner: Antigravity lead for #3625 scale-up
---

# Repository knowledge Phase II scale-up plan and verified baseline

## 0. Business decisions only the owner can make

None currently blocking Stage 7 start. Owner directed on December 18, 2026 EST to expand [#3625](https://github.com/popcre/ai-devops/issues/3625) after reviewing the six-repository scale-up test (`39/40` R@5, `0/40` stale noise). Escalate to Albert only when a recovered transcript ruling has a genuine unresolved business contradiction or asks to publish proprietary terms into a public repository.

## 1. Application

The engineering knowledge toolkit in [popcre/ai-devops](https://github.com/popcre/ai-devops) serves coding agents and independent reviewers across PopCRM, DesignFlow (6 repos), PopDAM, PopPIM, `shared-db`, and Oracle engineering. Oracle's employee-facing operations knowledge remains completely separate.

## 2. Purpose

Scale repository knowledge from the 14-card Phase I pilot to full multi-repository volume (1,000+ documents, 4,000+ active section cards, and high-capacity recording of new rulings) by pruning historical noise, consolidating duplicates, recovering undocumented owner rulings via `ai-transcript-query` and closed issues, and deploying local zero-cost authority-first hybrid search (SQLite FTS5 BM25 + local semantic embeddings) with strict access partitioning and rollback to direct lookup.

## 3. Verified state

- **Plan:** [plan_repository-knowledge.md](../plan_repository-knowledge.md) (Phase I Stages 1–6 preserved; Phase II Stages 7–10 added and self-audited).
- **Scale-up bake-off:** [docs/bake-offs/2026-12-18-knowledge-scaleup-hybrid-retrieval.md](../docs/bake-offs/2026-12-18-knowledge-scaleup-hybrid-retrieval.md) (6 repos, 1,031 files, 12,119 raw sections -> 4,285 active cards after 65% historical pruning, 40 everyday queries: current `ai-kb` `0/40`, raw BM25 `25/40` with `26/40` stale pollution, pruned BM25 `37/40`, authority-first hybrid `39/40` (`97.5%`) / `9/10` hard indirect paraphrases / `0/40` stale / `8.6 ms` query / `12 ms` incremental card embed).
- **Phase I installed baseline:** Toolkit `8e641deb` (PR #3718) installed and live-verified on Ubuntu `hetz`, Windows `edge-dev`, and Windows `edge-dev4`; follow-up commits through `a3d41b64` (#3720, #3721, #3722) are on `origin/main` (install `a3d41b64`+ alongside next toolkit release). Stage 4 (`#3634`) is closed verified.
- **Prior handoff (still relevant for Phase I live-proof items):** [2026-12-17T2358Z-edge-dev4-codex-knowledge-trials.md](2026-12-17T2358Z-edge-dev4-codex-knowledge-trials.md). Preserve Item Master `#446` commits through `93bf8375` locally on `edge-dev4` until `#441` clears `sandbox-albert`; PopCRM `#91` atomic import remains open.

## 4. Execution order

1. Start at **Stage 7** in [plan_repository-knowledge.md](../plan_repository-knowledge.md#stage-7-corpus-organization-stale-doc-pruning-and-duplicate-consolidation): build deterministic authority tiering (`tools/repo_knowledge/tiering.py`), audit/prune stale handoffs across the 12 canonical repositories, consolidate duplicate rule copies, and then update `repo-docs-overhaul` and `handoff-writer` skills.
2. Execute **Stage 8** (`tools/repo_knowledge/recover.py` + `ai-kb record`): recover undocumented rulings from closed issues and `ai-transcript-query` into structured cards in each owning repo (valid `ai-doc-health` kinds, mandatory `kb-decision` tags on authoritative cards so direct-lookup rollback preserves them, supersession archiving, clear `ai-kb note` vs `ai-kb record` promotion boundary, and public/private separation), and update `session-docs-update` and `wrap-up` skills.
3. Execute **Stage 9** (`tools/repo_knowledge/hybrid_index.py` + `ai-kb search` / `ai-kb brief`): implement per-principal/per-repo permission-partitioned SQLite FTS5 + lightweight offline ONNX `BAAI/bge-small-en-v1.5` hybrid search (provisioned across Windows and Ubuntu without PyTorch), preserving live `official_head()` revocation, `exception_to`/`disputed` safety, public-only `reviewer.py` isolation, separate `INDEXABLE_REPOS` vs `APPS`, zero historical-tier bleed, incremental updates, direct-lookup rollback, and single-owner incremental refresh wiring in `session-docs-update` and `repo-docs-overhaul` (not duplicated in `wrap-up`).
4. Execute **Stage 10**: verify 12-repo scale and 10× synthetic stress test (measuring warm local ranking `< 50 ms` separately from end-to-end verified `ai-kb brief` latency), run blind unseen-paraphrase agent trials across Claude, Codex, and Antigravity, deploy via protected installers, prove active hybrid mode (not fallback) on all three fleet hosts (`hetz`, `edge-dev`, `edge-dev4`) plus rollback drills, and keep Phase I live-proof gates (`#446`, `#91`) synchronized on `#3625`.

## 5. Constraints and risks

- `popcre/ai-devops` and `popcre/shared-db` are **public**; never commit raw transcript text, customer/licensor/employee names, proprietary contract terms, internal IPs, or secrets.
- Local embeddings MUST stay 100% offline/local (no external embedding API calls); if the local model or SQLite FTS5 is absent/corrupt, fail back cleanly to verified direct lookup while warning visibly.
- Never pull `/worksp/ai-devops` directly; install only via `update.sh` (Ubuntu) and `bin/install-ai-devops-windows.ps1` (Windows) with exact merged commit SHA.
- Keep Oracle employee-facing operations knowledge completely separate.
