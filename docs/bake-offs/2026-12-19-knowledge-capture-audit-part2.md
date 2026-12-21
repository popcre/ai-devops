---
summary: Remaining capture audit across 36 fresh sessions and 3 computers: later find/apply, 4-way lifetime bake-off, duplicates, and Stage 8c effort.
kind: decision
status: current
read-when: Planning or reviewing Stage 8d capture reminders, pre-compaction hooks, or lifetime classifiers under issue 3625
---

# Remaining knowledge capture audit (Part 2)

Reports partial results for the [capture audit](../../plan_repository-knowledge.md#capture-audit)
required before Stage 8d (issue `#3625`), following
[Part 1](2026-12-18-knowledge-capture-audit.md) (390 discoveries from 31
edge-dev4 sessions).

## Question and context

Before adding reminders, pre-compaction saves, or a second-model lifetime
classifier, Stage 8d needed measurements on fresh sessions across multiple
computers for:

1. whether saved knowledge is later found and applied;
2. how the recording agent's own lifetime label compares against simple
   deterministic rules, an independent LLM (`deepseek-flash`), and TypeSafe Jev
   (`jev-1.13.0`, public-only policy) on real notes run twice;
3. duplicate rate, false retention, candidates per day, and real review and
   promotion minutes per merged item.

Candidates were named by `plan_repository-knowledge.md` (lines 339–343).

## Sample and truth source

- **Fresh sessions:** 36 non-overlapping substantial sessions
  (`>= 3` segments, `2026-12-01` to `2026-12-18` EST, fixed seed `20261219`,
  27 Part-1 overlaps excluded) across 3 computers (`edge-dev`: 8,
  `edge-dev4`: 26, `916-alien`: 2) and 6 repositories (`oracle`: 13,
  `dflow_plm`: 12, `ai-devops`: 5, `popdam`: 3, `shared-db`: 2, `popcrm`: 1).
- **Notes extracted:** 316 real topic-cut notes from the published transcript
  store (`prompt_version=v5`). 226 were `public_permitted`; 90 were withheld
  (private repositories, 5 secret/PII-flagged, 0 Oracle employee-ops).
- **Boundary-verified pool:** 200 of 200 sampled `public_permitted` notes
  passed `tools/repo_knowledge/boundary.py` (`scan_payload`) before any
  external model call.
- **Truth source:** Lead's blinded 45-item random hand-check
  (seed `20261219`, all model and agent labels withheld before grading):
  6 `lasting` (13.3%), 17 `temporary` (37.8%), 22 `chat_only` (48.9%).

## Models and routes

| Labeler | Exact ID / route | Runs |
|---|---|---|
| `placement_proxy` | Placement inferred from session note destination (`guide_or_decision` -> `lasting`, `handoff`/`issue_or_pr` -> `temporary`, else `chat_only`) | 2 deterministic |
| `recording_agent` (live) | Fresh isolated Claude Code (`claude -p --model haiku --no-session-persistence --tools ""`) applying exact intake rules, 10 batches of 20 items per run with distinct permutations | 2 independent |
| `simple_rules` | Local Python intake-rule lexical/topic heuristic (`audit_part2_core.py`) | 2 deterministic |
| `deepseek-flash` | DeepSeek V4.1 Flash via `bin/ai-deepseek-agent` (OpenRouter `:floor`), 10 fresh 20-item batches per run | 2 independent |
| `jev-1.13.0` | TypeSafe System One (`https://api.typesafe.ai/v1/systemone`) via `tools/lib/jev-client.sh`, `public_repository_only: true`, `max_calls_per_run: 200`, `rate_interval_seconds: 0.2` | 2 separate invocations |

## Results — Lifetime classification

Scored on the same 200 boundary-verified notes (`× 2` runs = 2,000 labels) for
stability and against the 45-item blind Lead check for accuracy and false
retention (`FP / predicted_lasting`).

| Labeler | Accuracy (`n=45`) | κ vs Lead | Run 1 vs 2 (`n=200`) | Lasting P / R | False retention | Errors / abstains | Latency (p50 / total) | Cost / 1,000 notes |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| `placement_proxy` | 21/45 (46.7%) | -0.003 | 100.0% (κ=1.000) | 0.0% / 0.0% | 100.0% (2/2) | 0 / 0 | <0.1 ms / 0.03 s | $0 (local) |
| `recording_agent` R1 (live) | 36/45 (80.0%) | 0.666 | 82.5% (κ=0.725) | 100.0% / 100.0% | 0.0% (0/6) | 0 / 0 (2 retries) | ~30 s batch / 115.2 s wall | $0.78 / 200 ($3.90 / 1,000) |
| `recording_agent` R2 (live) | 34/45 (75.6%) | 0.595 | 82.5% (κ=0.725) | 100.0% / 100.0% | 0.0% (0/6) | 0 / 0 (0 retries) | ~31 s batch / 88.7 s wall | $0.35 / 200 ($1.73 / 1,000) |
| `simple_rules` | 29/45 (64.4%) | 0.477 | 100.0% (κ=1.000) | 37.5% / 100.0% | 62.5% (10/16) | 0 / 0 | <0.2 ms / 0.03 s | $0 (local) |
| `jev-1.13.0` (R1 / R2) | 32/45 (71.1%) | 0.545 | 97.5% (κ=0.958) | 71.4% / 83.3% | 28.6% (2/7) | 0 / 0 | 732 ms / 148–158 s API (362–395 s wall) | Managed key (~704 in + 42 out tok/note) |
| `deepseek-flash` R1 | 36/45 (80.0%) | 0.687 | 88.0% (κ=0.818) | 60.0% / 100.0% | 40.0% (4/10) | 0 / 0 | ~77 s batch / 767 s | OpenRouter `:floor` (pennies/1,000) |
| `deepseek-flash` R2 | 38/45 (84.4%) | 0.750 | 88.0% (κ=0.818) | 75.0% / 100.0% | 25.0% (2/8) | 1 batch timeout retried once (20/20) | ~96 s batch / 1,115 s incl. retry | OpenRouter `:floor` (pennies/1,000) |

Pairwise Run-1 agreement (`n=200`):

- `deepseek-flash` vs `jev-1.13.0`: **75.5%** (`κ=0.619`)
- `recording_agent` (live) vs `deepseek-flash`: **67.5%** (`κ=0.511`)
- `recording_agent` (live) vs `jev-1.13.0`: **63.0%** (`κ=0.438`)
- `simple_rules` vs `deepseek-flash`: 56.0% (`κ=0.337`)
- `simple_rules` vs `jev-1.13.0`: 49.5% (`κ=0.233`)
- `recording_agent` (live) vs `simple_rules`: 48.5% (`κ=0.256`)
- `recording_agent` (live) vs `placement_proxy`: 42.0% (`κ=0.018`)
- `placement_proxy` vs `deepseek-flash` / `simple_rules` / `jev-1.13.0`:
  34.5% (`κ=0.038`) / 31.5% (`κ=0.082`) / 29.5% (`κ=0.004`)

On the full 200-note pool, live `recording_agent` labeled **39** `lasting` / **75** `temporary` / **86** `chat_only` in Run 1 and **38** / **77** / **85** in Run 2.

## Results — Later find and apply (316 notes)

Checked whether anchors from each note appeared in later same-repo sessions
(`last_ts > session.last_ts`), and whether nearby context showed active use.

| Save destination | Total | With later sessions | Later found | Later applied |
|---|---:|---:|---:|---:|
| `guide_or_decision` | 7 | 4 | 2 (50.0%) | 2 (50.0%) |
| `issue_or_pr` | 71 | 63 | 36 (57.1%) | 34 (54.0%) |
| `handoff` | 2 | 2 | 1 (50.0%) | 1 (50.0%) |
| `chat_only` (unsaved) | 236 | 216 | 23 (10.6%) | 20 (9.3%) |

Saved notes were found and applied roughly **5×** more often than unsaved
chat notes.

## Results — Compaction, duplicates, volume, and Stage 8c effort

- **Compaction split:** `transcript_store` slices sessions by size rather than
  only client compaction, so 33/36 sessions were multi-chunk, while only **1/36**
  sessions (7 notes; 5/7 unsaved) carried an explicit compaction/summary text
  marker. Across the **35 sessions without compaction markers** (309 notes),
  **74.8%** (231/309) stayed unsaved (`chat_only`). Of those 231 unsaved
  non-compacted notes, **139** appeared in the 200-note evaluated pool (plus 5
  compacted unsaved notes = 144 unsaved total in the pool). Lasting counts on
  those 139 notes: `placement_proxy` 0 (0.0%), `recording_agent` (live)
  22/21 (15.8%/15.1%, R1/R2), `jev-1.13.0` 29/28 (20.9%/20.1%, R1/R2),
  `deepseek-flash` 34/27 (24.5%/19.4%, R1/R2), and `simple_rules` 55 (39.6%).
- **Duplicate rates:**
  - Cross-session exact anchor (316 notes): **6.3%** (20/316).
  - Cross-session subject + top-tokens Jaccard `>= 0.35`: **5.5%** (11/200;
    0.0% on raw 316-note full-text Jaccard `>= 0.55`).
  - Stage 8b public candidate queue (652 kept): **8.4%** intra-repo near-dup
    at Jaccard `>= 0.45` (55/652, 144 pairs across 46 distinct topic/kind
    buckets and 638 distinct source IDs).
  - Already-documented canonical path overlap: **0.9%** (2/229).
- **Daily volume (18-day window, 261 substantial sessions, 8.78 notes/session):**
  **127.3 raw notes/day** (`~17.0` genuinely lasting/day at the Lead's 13.3%
  rate; only `2.8`/day visibly placed in guides today).
- **Review and promotion effort (measured live in Stage 8c):** across 5 public
  repositories and **102 merged settled rulings** (`popcre/ai-devops#3810`,
  `popcre/shared-db#7852`, `u2giants/popdam3#2008`, `u2giants/popcrm-web#93`,
  `u2giants/theoracle#1913`), total elapsed time was **47.42 wall min**
  (**0.465 min/merged item**) and **10.16 script min** (**0.100 min/merged item**).

## Stage 8b–8c candidate reconciliation (888 items)

Stage 8b searched **1,246** source records across 6 repositories and dropped
**358** during extraction (duplicates, already documented, temporary, and
one-time events), leaving **888** private candidates in the Stage 8b queue.
Every candidate is accounted for below (sum = `888`):

| Repository | Stage 8b raw | PII / sensitive withheld | Duplicates collapsed (8c) | Promoted & merged (PR) | Withdrawn after review | Pending (private only) |
|---|---:|---:|---:|---:|---:|---:|
| `ai-devops` | 153 | 10 | 3 | 30 ([`#3810`](https://github.com/popcre/ai-devops/pull/3810), `25a71b6a`) | 110 | 0 |
| `shared-db` | 107 | 22 | 2 | 25 ([`#7852`](https://github.com/popcre/shared-db/pull/7852), `c365deb3`) | 58 | 0 |
| `popdam3` | 129 | 4 | 1 | 24 ([`#2008`](https://github.com/u2giants/popdam3/pull/2008), `a611de64`) | 100 | 0 |
| `popcrm-web` | 109 | 5 | 0 | 12 ([`#93`](https://github.com/u2giants/popcrm-web/pull/93), `e4af1209`) | 92 | 0 |
| `theoracle` (eng. only) | 205 | 10 | 0 | 11 ([`#1913`](https://github.com/u2giants/theoracle/pull/1913), `2b0743ec`) | 184 | 0 |
| `dflow_plm` (private) | 185 | 17 | 6 | 0 | 0 | 162 |
| **Total** | **888** | **68** | **12** | **102** | **544** | **162** |

- **Review and promotion effort:** **47.42 wall min** (**0.465 min/merged item**)
  and **10.16 script min** (**0.100 min/merged item**). Zero Oracle
  employee-operations rulings were promoted.
- **Flagged conflict pair disposition (1 pair, `oracle`):** Automated polarity
  scanning flagged two December 17–18, 2026 `owner-decision` entries referencing
  `theoracle` PRs `#1834`, `#1835`, and `#1841` (all `MERGED`). Lead inspection
  against `origin/main` confirmed **no business contradiction**: both entries
  restate the same settled ruling on starting production before licensor
  approval already recorded in `#1835`; the polarity flag came from unrelated
  negation wording in the earlier summary. No private transcript excerpts were
  published.
- **Pending private candidates:** All **162** deduplicated `dflow_plm`
  candidates (plus the **68** PII/sensitive withheld items) stay strictly
  outside public repositories and await authorized private DesignFlow sessions.

## Decisions

1. **Stage 8d reminder — proposed pending the audit and 8c.** Build one short, non-blocking
   moment-of-discovery reminder pointing to `ai-kb record` or `ai-kb note`
   using lightweight offline deterministic rules (`$0`, covers both public and
   private repos, 100% lasting recall on the 45-item sample, tuned to limit
   false reminders in Stage 8d's controlled trial).
2. **Pre-compaction save hook — NO-GO (deferred).** Ordinary turn placement,
   not compaction, drives knowledge loss. Defer any pre-compaction save hook
   unless Stage 8d shows residual compaction loss.
3. **Live second-model lifetime classifier — NO-GO.** Keep the recording agent
   responsible for intake-rule lifetime labels, with no silent second-model
   discard. DeepSeek (`deepseek-flash`: 80–84% accuracy, 100% lasting recall)
   is the preferred offline audit labeler when privacy permits. TypeSafe Jev
   (`jev-1.13.0`: 97.5% run-to-run stability, 0 abstains) remains optional for
   offline public-only audits only; it cannot cover private DesignFlow repos
   under `public_repository_only: true` and missed 1 of 6 lasting rulings.

## Limits

- The original Part 2 archive recorded a `placement_proxy` inferred from
  topic-cut summaries (`prompt_version=v5`). Live two-run `recording_agent`
  lifetime labeling (`claude -p --model haiku`, 200 boundary-verified notes × 2)
  has now been added above. Because it ran retrospectively on note snippets in
  batches of 20 rather than inside the original live turn, it approximates
  in-session recording-agent behavior.
- DeepSeek Run 2 batch 6 hit one transient timeout (`rc=-1`) and was retried
  once cleanly (`20/20`, `rc=0`); both are recorded in the archived run log.
- `transcript_store` chunks sessions by size, not solely on client compaction;
  only text markers identified true compaction events.
- Jev ran strictly on boundary-verified `public_permitted` notes per policy.
- Exact per-1,000-note dollar billing for OpenRouter/TypeSafe was not pulled
  from provider invoices during this run; token counts are archived.

## Evidence archive

- Original Part 2 archive:
  `Dropbox/ai/bake-offs/ai-devops/capture-audit-part2-evidence-2026-12-19.zip`
  (migrated from 1Password `vibe_coding` document `cx5qedp7kn7jdanlulry57tbie`
  on 2026-12-21; 26 files, 376,705 bytes, SHA-256 prefix `534b59d0ab070ef9`,
  integrity and hash verified).
- Updated Part 2 archive (adds live 2×200 `recording_agent` runs and summary):
  `Dropbox/ai/bake-offs/ai-devops/capture-audit-part2-evidence-2026-12-20.zip`
  (migrated from 1Password `vibe_coding` document `4nf34tjvb6jlea236n3bonyjby`
  on 2026-12-21; 21 files, 365,967 bytes, SHA-256 prefix `77f915ae3d06bb32`,
  integrity and hash verified).
