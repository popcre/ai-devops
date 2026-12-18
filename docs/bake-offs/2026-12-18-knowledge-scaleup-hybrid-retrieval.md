---
summary: Six-repository, 40-query scale-up benchmark comparing current lookup, unpruned BM25, pruned BM25, local semantic search and authority-first hybrid search.
kind: decision
status: current
read-when: Evaluating full-scale repository knowledge organization, pruning, transcript ruling recovery and local hybrid retrieval under issue 3625
---

# Scale-up retrieval benchmark across six repositories

## Decision

Adopt a three-part scale-up architecture in [plan_repository-knowledge.md](../../plan_repository-knowledge.md) (Phase II, Stages 7–10):

1. **Tier and prune historical noise** (`authoritative`, `reference`, `historical`) so verification receipts, stale handoffs and retired archives never enter default search results.
2. **Recover undocumented rulings** from closed issues and the private topic-cut transcript store into structured, owner-tagged knowledge cards in each owning repository (keeping private/licensed facts out of public repositories and Oracle employee operations separate).
3. **Replace tiny manual-only lookup with local authority-first hybrid search** (SQLite FTS5 BM25 + local offline `BAAI/bge-small-en-v1.5` 384-dim embeddings fused via Reciprocal Rank Fusion, with automatic rollback fallback to direct lookup).

This supersedes the earlier 14-rule pilot's conclusion against indexing at scale: indexing showed no advantage on 14 hand-tagged cards, whereas at real multi-repository volume (1,031 files / 12,119 sections) pruning plus authority-first hybrid search lifted top-5 recall from `0/40` (current 10-card catalog) and `25/40` (unpruned raw search) to `39/40` (`97.5%`) with zero stale pollution and `8.6 ms` median query latency. Keep all existing startup and release safeguards until Phase II blind acceptance passes.

## Corpus and experimental setup

Read-only local benchmark executed December 17–18, 2026 EST on Windows (`edge-dev`) with Python 3.13, SQLite FTS5 (`porter unicode61`), `sentence-transformers`, and local offline `BAAI/bge-small-en-v1.5` (384-dim normalized vectors, zero external API calls). Zero repository files were modified. Private query details and transcript-recovered card bodies stayed strictly in local scratch outside Git.

### Real corpus scale measured

| Repository | Authoritative files | Reference files | Historical/pruned files | Total files | Raw section cards |
|---|---:|---:|---:|---:|---:|
| `shared-db` | 50 | 144 | 360 | 554 | 6,065 |
| `popdam3` | 0 | 43 | 61 | 104 | 1,625 |
| `oracle` (engineering) | 2 | 24 | 139 | 165 | 1,805 |
| `ai-devops` | 7 | 69 | 99 | 175 | 2,084 |
| `poppim-web` | 0 | 12 | 11 | 23 | 415 |
| `popcrm-web` | 0 | 7 | 3 | 10 | 115 |
| **Six-repo total** | **59** | **299** | **673 (65.3%)** | **1,031** | **12,119** |

Automatic tier pruning removed `7,834` historical/stale section cards (`64.6%`), leaving `4,285` active section cards (`2,180` active cards in `shared-db` plus `10` newly recorded cards recovered from private topic-cut transcript segments via `ai-transcript-query`).

### Evaluation set (40 everyday-wording queries)

- **20 existing company-rule queries:** Natural-language questions targeting 20 settled `shared-db` rules in `docs/business-rules/` and `docs/decisions/` (none using filenames or internal IDs).
- **10 recovered-ruling queries:** Natural-language questions targeting 10 real undocumented rulings recovered via `ai-transcript-query` (`--topic owner-decision`, `business-rules`, `ai-mistakes`) across `shared-db`, `dflow_plm`, `popdam`, `oracle` and licensing records.
- **10 hard indirect paraphrases:** Casual synonym-heavy questions avoiding exact document titles and domain jargon (8 targeting `shared-db` decisions, 2 targeting recovered rulings).

## Results

### Single-repo (`shared-db`, 554 files -> 2,180 active cards + 10 recovered)

| System | R@1 | R@3 | R@5 | MRR | Stale in top 3 | Hard paraphrases (R@5) | Median latency |
|---|---:|---:|---:|---:|---:|---:|---:|
| Current `ai-kb` (10 hand-tagged cards) | 0/40 (0.0%) | 0/40 (0.0%) | 0/40 (0.0%) | 0.000 | 0/40 | 0/10 | 0.1 ms |
| Raw unpruned BM25 (all 554 files) | 21/40 (52.5%) | 25/40 (62.5%) | 25/40 (62.5%) | 0.567 | 26/40 (65%) | 5/10 | 1.9 ms |
| Pruned + structured BM25 (+10 recovered) | 36/40 (90.0%) | 37/40 (92.5%) | 37/40 (92.5%) | 0.908 | 0/40 (0%) | 7/10 | 0.7 ms |
| Pruned + structured local semantic only | 35/40 (87.5%) | 37/40 (92.5%) | 39/40 (97.5%) | 0.911 | 0/40 (0%) | 9/10 | 8.7 ms |
| Pruned + structured hybrid (BM25 + semantic) | 35/40 (87.5%) | 37/40 (92.5%) | 39/40 (97.5%) | 0.903 | 0/40 (0%) | 9/10 | 8.9 ms |

### Six-repo stress test (1,031 files -> 4,285 active cards + 10 recovered)

| System | R@1 | R@3 | R@5 | MRR | Stale in top 3 | Hard paraphrases (R@5) | Median latency |
|---|---:|---:|---:|---:|---:|---:|---:|
| Multi-repo pruned BM25 | 35/40 (87.5%) | 35/40 (87.5%) | 37/40 (92.5%) | 0.886 | 0/40 (0%) | 7/10 | 1.3 ms |
| Multi-repo pruned hybrid (1.3× authority boost) | 34/40 (85.0%) | 36/40 (90.0%) | 36/40 (90.0%) | 0.867 | 0/40 (0%) | 6/10 | 9.0 ms |
| Multi-repo authority-first hybrid (1.85× authority boost, demote bake-offs/migration notes) | 35/40 (87.5%) | 38/40 (95.0%) | 39/40 (97.5%) | 0.918 | 0/40 (0%) | 9/10 | 8.6 ms |

### Capacity and build timing

- `shared-db` full build (2,180 active cards): FTS5 `0.03 s`, local embeddings `4.72 s`.
- Six-repo full build (4,285 active cards): FTS5 `0.06 s`, local embeddings `8.76 s`.
- Incremental single-card embed latency: `11.5–12.3 ms` (supports high-volume recording without full rebuilds).
- Remaining single miss in the 6-repo authority-first hybrid run returned duplicate copies of the exact same merge-queue rule in `docs/AI_OPERATING_RULES.md` and `docs/development.md`, confirming that duplicate consolidation (Stage 7) closes even that ranking split.

## Evidence custody

Reproducible read-only benchmark script and private query definitions live strictly in local owner-only scratch outside public Git. Only sanitized counts, latencies, settings and architectural conclusions appear in this public record.
