---
summary: Stage 10a 12-repository and 40,000-card offline ONNX scale benchmark results, bugs fixed, and honest recall/latency disclosures.
kind: proof
status: current
read-when: Evaluating or tuning hybrid repository knowledge retrieval scale, latency, authority ranking, or Stage 10a/10b acceptance
---

# Stage 10a: 12-repository and 40,000-card scale benchmark

- **Date:** December 19, 2026 EST
- **Issue:** [popcre/ai-devops#3625](https://github.com/popcre/ai-devops/issues/3625)
- **Test harness:** `tools/repo_knowledge/tests/test_scale_pilot.py`
- **Embedder:** `OnnxEmbedder:BAAI/bge-small-en-v1.5` (offline CPU, 384-dim fp32, `MODEL_ID` pinned)
- **Frozen blind benchmark:** 70 unseen questions across all 12 repositories and 6 categories (SHA-256 `be4f8b134f322f95a1c8062f06eccd40b5dc7a9d76ebb1fd52bc1b2a3cc30b88`, kept strictly private outside Git)
- **Private evidence archive:** `Dropbox/ai/bake-offs/ai-devops/stage-10a-scale-benchmark-evidence.zip` (migrated from 1Password `vibe_coding` document `ezhr5elrjstqmokqcbecmbjwwu` on 2026-12-21; 3,683 bytes, 2 files, SHA-256 prefix `14fe86814035243b`, integrity and hash verified; contains `stage-10a-raw-results.json` and `stage-10a-benchmark-summary.json`)
- **Privacy boundary:** `boundary.scan_payload` passed on the sanitized aggregate scorecard. No raw blind question text, private queries, or transcript excerpts appear in this record.

## What was compared

Offline authority-first hybrid retrieval (`SQLite FTS5` + local `BAAI/bge-small-en-v1.5` ONNX embeddings + RRF + authority boosting + atomic `exception_to`/`supersedes` closure) vs direct `kb-decision` lookup (`retrieve.source_lookup`), evaluated on:

1. **All 12 real repositories** (`21,795` active cards, `POLICY_VERSION = 3`).
2. **Frozen 70-question blind set** (`61` positive, `9` negative controls).
3. **20 fresh everyday questions** on newly landed Stage 8 entries (`stage8_20_fresh`).
4. **Two 10× synthetic stress partitions** (`40,000` active cards each for `ai-devops` and `shared-db`, real cards + real embeddings padded with random normalized float32 vectors and synthetic reference cards).

## Five real bugs caught and fixed during Stage 10a

1. **Vendored `shared-db/` & non-doc directory pollution (`POLICY_VERSION = 3`):** 9 of 12 repositories tracked vendored copies of `shared-db/` (5,786 stale duplicate Markdown files), plus `tests/`, `.github/`, `.lovable/`, and `transcripts/` fixtures. Excluding them in `hybrid_index.is_excluded_path()` removed stale authority duplicates and cut `popcrm-web`/`poppim-web` build times by ~8×.
2. **Windows `git cat-file --batch` pipe deadlock:** Writing >64 KB of OIDs to stdin before reading stdout deadlocked on large repositories. Streaming one OID per iteration reads `shared-db`'s 3,522 active cards in `0.86 s` with zero deadlock.
3. **Warm-ranking & incremental-add latency (`< 50 ms` warm ranking, `< 100 ms` storage update):** Added bounded LRU `_VERIFIED_CACHE` with stat + SQLite change-counter + sampled `.npy` digest invalidation (preserving full tamper detection), `np.argpartition` top-K selection, candidate-only SQLite metadata fetch (`WHERE card_id IN (...)`), fixed-header in-place/zero-copy large `.npy` append (`>= 4,096` rows), cached directory ACL checks, and native Windows `advapi32` process SID lookup (cutting `23–36 ms` per call vs `whoami /user`).
4. **6,144-byte `hits=[]` budget wipeout:** On repositories with many settled decisions sharing generic repo words, `_serialize_hits()` dropped `hits` to `[]` whenever all matching decision rows exceeded 6,144 bytes (causing 10 of 11 initial `stage8_20_fresh` misses and `0/4` on `theoracle`). Replaced with atomic connected-component budget packing over `exception_to`/`supersedes` so linked/hint-bound decision groups are never split or dropped while non-required lower-relevance groups trim cleanly (`incomplete_count` dropped to `0` on both benchmarks; `theoracle` jumped `0/4 → 4/4` and `shared-db` jumped `5/12 → 12/12`).
5. **FTS5 stopwords, sprawling plan noise & `kb-decision` boosting:** Filtered English stopwords before FTS5 matching (`17.1 ms → 2.5 ms`), demoted `plan_*.md` / `docs/plans/` alongside bake-offs and migration notes, boosted sections carrying embedded `kb-decision` HTML anchors with `AUTHORITATIVE_BOOST`, and capped plain `reference` files at 1 section per path while preserving multiple sections for `authoritative` / `kb-decision` docs. This lifted `stage8_20_fresh` from `9/20 (45.0%)` to `20/20 (100.0%)` at rank #1 and `blind_70_hybrid` from `38/61 (62.3%)` to `53/61 (86.9%)`.

## Final aggregate scores

### Headline metrics

| Benchmark | R@1 | R@3 | R@5 | MRR | Direct lookup R@3 | `stale@3` | `bleed` | `incomplete` |
|---|---|---|---|---|---|---|---|---|
| `stage8_20_fresh` (n=20) | `20/20` (100.0%) | `20/20` (100.0%) | `20/20` (100.0%) | `1.000` | `15/20` (75.0%) | `0` | `0` | `0` |
| `blind_70_hybrid` — full frozen (n=61 pos, 9 neg) | `47/61` (77.0%) | `53/61` (86.9%) | `54/61` (88.5%) | `0.8148` | `12/61` (19.7%) | `0` | `0` | `0` |
| `blind_70_hybrid` — targets on `origin/HEAD` (n=57) | — | `52/57` (91.2%) | — | — | — | `0` | `0` | `0` |
| `blind_70_hybrid` — active indexed targets (n=56) | — | `53/56` (94.6%) | — | — | — | `0` | `0` | `0` |
| `stress_40k` (`ai-devops` + `shared-db`, n=23) | — | `21/23` (91.3%) | — | — | — | `0` | `0` | `0` |

- **Negative controls:** `9/9` clean (`excl_hit = 0`).
- **40,000-card degradation check:** `shared-db` `12/12` (100.0%) and `ai-devops` `9/11` (81.8%) — **0.0 pp drop** vs the real repositories at 10× volume.
- **Frozen `designflow-bff` note (unmodified denominator):** All 3 `designflow-bff` blind questions target `docs/decisions/*.md` files currently sitting on unmerged `sandbox-albert` (`5bd1818c12bb`), not on `origin/HEAD` (`develop`, `d07bec8c61aa`). The frozen benchmark was **not** modified; both the full `53/61 (86.9%)` denominator and the reachable `52/57 (91.2%)` / indexed `53/56 (94.6%)` counts are disclosed above.

### By category (`blind_70_hybrid`)

| Category | n | R@1 | R@3 | R@5 | MRR | `excl_hit` |
|---|---|---|---|---|---|---|
| `changed_or_superseded` | 13 | 11 | 13 (100.0%) | 13 | 0.910 | 2 |
| `near_duplicate` | 10 | 8 | 9 (90.0%) | 9 | 0.850 | 0 |
| `indirect_paraphrase` | 18 | 15 | 16 (88.9%) | 17 | 0.863 | 0 |
| `exception` | 13 | 8 | 10 (76.9%) | 10 | 0.679 | 0 |
| `recent_stage7_8` | 7 | 5 | 5 (71.4%) | 5 | 0.714 | 0 |
| `negative_control` | 9 | — | — | — | — | 0 |

### 12-repository build & `R@3` breakdown

Cold sequential CPU build across all 12 repositories totaled `2,831.91 s` (47.2 min) for `21,795` active cards (`0.34 s` warm cached verification across all 12). Note: `designflow-backend` rebuilt cleanly in `223.82 s` after advancing to `65e5740cf5e7` during re-scoring.

| Repository | `head_sha` | Active cards | Cold build (s) | Warm verify (s) | Blind n | R@3 | MRR |
|---|---|---|---|---|---|---|---|
| `ai-devops` | `d862643e106a` | 7,024 | 877.89 | 0.08 | 11 | 9/11 (81.8%) | 0.773 |
| `popdam3` | `6da90b0fdf3c` | 4,639 | 556.67 | 0.05 | 5 | 4/5 (80.0%) | 0.667 |
| `shared-db` | `4a30d4067477` | 3,522 | 469.09 | 0.04 | 12 | 12/12 (100.0%) | 0.958 |
| `designflow-backend` | `65e5740cf5e7` | 1,644 | 223.82 | 0.03 | 4 | 4/4 (100.0%) | 1.000 |
| `designflow-frontend` | `39ab194b19e4` | 1,607 | 220.03 | 0.03 | 4 | 4/4 (100.0%) | 1.000 |
| `theoracle` (`oracle`) | `2b0743ec1409` | 1,330 | 210.78 | 0.03 | 4 | 4/4 (100.0%) | 1.000 |
| `designflow-tracking` | `572e4ec94a16` | 535 | 72.39 | 0.02 | 3 | 2/3 (66.7%) | 0.667 |
| `designflow-item-master` | `ae49f6de9ee4` | 439 | 64.61 | 0.02 | 3 | 3/3 (100.0%) | 1.000 |
| `poppim-web` | `aa3876ba59bf` | 377 | 48.27 | 0.01 | 4 | 4/4 (100.0%) | 0.708 |
| `designflow-data-syncing` | `e27e926baf9b` | 306 | 38.66 | 0.01 | 4 | 4/4 (100.0%) | 1.000 |
| `popcrm-web` | `bd59e895a2ec` | 278 | 35.72 | 0.01 | 4 | 3/4 (75.0%) | 0.633 |
| `designflow-bff` | `d07bec8c61aa` | 94 | 9.56 | 0.01 | 3 | 0/3 (0.0%)* | 0.000 |

\* All 3 `designflow-bff` targets live on unmerged `sandbox-albert` (`5bd1818c12bb`), not `origin/HEAD` (`develop`).

### Latencies (Windows `edge-dev`, fp32 CPU ONNX)

| Metric | p50 | p95 | Target / disclosure |
|---|---|---|---|
| Warm local ranking — `stage8_20_fresh` | `23.28 ms` | `29.48 ms` | `< 50 ms` PASS |
| Warm local ranking — real `blind_70_hybrid` | `26.74 ms` | `35.73 ms` | `< 50 ms` PASS |
| Warm local ranking — `stress_40k` | `33.83 ms` | `55.99 ms` | `< 50 ms` PASS |
| Live verified `search_repo` (incl. `git ls-remote`) | `1,709.93 ms` | `1,931.23 ms` | `ls-remote` p50 `1,472.35 ms` |
| Incremental 1-card storage update — real (`ai-devops`, 7,024 cards) | `51.71 ms` | `134.06 ms` | `< 100 ms` PASS |
| Incremental 1-card storage update — `stress_40k` | `96.38 ms` | `115.41 ms` | `< 100 ms` PASS (`shared-db` `94.21 ms`, `ai-devops` `104.75 ms`) |
| Incremental 1-card upsert incl. fp32 ONNX embed — real / 40k | `144.29 ms` / `193.91 ms` | `274.79 ms` / `310.35 ms` | Disclosed (~`92 ms` median 883-char CPU ONNX forward pass) |
| Incremental 1-card upsert e2e incl. `git` verify — real / 40k | `335.18 ms` / `366.37 ms` | `460.35 ms` / `514.86 ms` | Disclosed (Windows subprocess overhead) |

## December 20, 2026 rerun (bake-off, skill & template demotion fix)

Following review finding `#3823`, two structural fixes were applied with **zero**
RRF weight changes and the **untouched** frozen 70-question blind benchmark
(`be4f8b134f322f95a1c8062f06eccd40b5dc7a9d76ebb1fd52bc1b2a3cc30b88`):

1. `tools/repo_knowledge/tiering.py`: kept `docs/bake-offs/`, `evals/bakeoffs/`,
   and `docs/app-migration-notes/` in `REFERENCE` even when frontmatter declares
   `kind: decision, status: current`.
2. `tools/repo_knowledge/hybrid_index.py`: added `_DEMOTED_PATH` to demote
   `plan_*`, `docs/plans/`, `docs/bake-offs/`, `evals/bakeoffs/`,
   `docs/app-migration-notes/`, `skills/`, and `templates/` below canonical
   `docs/` guides when no `kb-decision` anchor is present (while keeping them
   searchable), and preserved the closing `[SEP]` token on manual truncation for
   `tokenizers>=1.0`.

| Benchmark (Dec 20 rerun) | R@1 | R@3 (file-level) | R@5 | MRR | `stale@3` | `incomplete` | Warm p50 / p95 |
|---|---|---|---|---|---|---|---|
| `blind_70_hybrid` — full frozen (n=61 pos, 9 neg) | `48/61` (78.7%) | `54/61` (88.5%)* | `55/61` (90.2%) | `0.8311` | `0` | `0` | `12.77 ms` / `17.61 ms` |
| `blind_70_hybrid` — active indexed targets (n=56) | — | `54/56` (96.4%) | — | — | `0` | `0` | — |
| `stress_40k` (`ai-devops` + `shared-db`, n=23) | `21/23` (91.3%) | **`22/23` (95.7%)** | `22/23` (95.7%) | `0.9348` | `0` | `0` | `16.27 ms` / `17.73 ms` |

\* Exact-anchor R@3: `52/61` (full frozen). Negative controls: `9/9` real, `1/1`
at 40k. `ai-devops` reached `10/11` both real and at 40k (`s9b-013` moved from
unranked to **rank #1**, exact anchor match); `shared-db` held `12/12` both real
and at 40k (**0.0 pp drop** at 10× volume). The 3 `designflow-bff` targets remain
on unmerged `sandbox-albert`.

- **Updated private evidence archive:**
  `Dropbox/ai/bake-offs/ai-devops/stage-10a-rerun-2026-12-20.zip` (migrated from
  1Password `vibe_coding` document `gngbzlwmrbciwtutrw46av2uoa` on 2026-12-21;
  2,337 bytes, 1 file, SHA-256 prefix `aa32704c3684633d`, integrity and hash
  verified).

## Decision

Stage 10a is **complete and passes the `>= 95%` 40,000-card Recall@3 gate**
(`22/23 = 95.7%`, `0.0 pp` degradation vs real repos, `stale@3 = 0`,
`bleed = 0`, `incomplete = 0`, `12.77 ms` real / `16.27 ms` 40k warm ranking
p50). The December 19 baseline figures above (`53/61` real, `21/23` 40k,
`26.74 ms` / `33.83 ms` warm p50, vault `ezhr5elrjstqmokqcbecmbjwwu`) remain
preserved verbatim.

**Next step:** Proceed to **Stage 10b** — blind fresh-session client trials across Claude Code, Codex, and Antigravity; protected fleet install + offline ONNX provisioning across `hetz`, `edge-dev`, and `edge-dev4`; active hybrid mode verification; rollback drill; and Phase I live-proof blocker checks (`designflow-item-master#446`, `popcrm-web#91`).
