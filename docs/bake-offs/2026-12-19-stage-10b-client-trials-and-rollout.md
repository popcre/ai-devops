---
summary: Stage 10b blind 96-session trials (60/60 hybrid vs 4/36 direct), 3-host 96f987ce normal hybrid-only startup, 5 checks, and rollback verified.
kind: decision
status: current
read-when: Evaluating Phase II hybrid retrieval rollout, client coverage, rollback drills, or remaining #3625 live-proof gates
---

# Stage 10b — Blind client trials, 3-host rollout, and rollback

Verification record for [Stage 10b](../../plan_repository-knowledge.md#stage-10-verify-12-repo-scale-blind-agent-trials-deploy-and-rollback)
under issue `#3625`, following [Stage 10a](2026-12-19-stage-10a-scale-benchmark.md).
Phase I frozen evaluation digests (`ded2d8c7`, `db225092`, `9610af15`) remain
untouched.

## Question and frozen suite

Does Phase II authority-first local hybrid retrieval (default `ai-kb brief` /
`ai-kb search`, no `--engine` override) outperform Phase I direct lookup
(`--engine direct`) across fresh isolated sessions of **Claude Code**,
**Codex**, and **Antigravity** on Windows and Ubuntu Linux, with zero critical
misses, zero incorrect approvals, and zero privacy or cross-repo leaks?

Suite `stage10b-blind-client-trials-v1` (12 unseen everyday tasks, zero Oracle
employee-operations content, all target files verified on `origin/HEAD`) was
frozen outside Git before any trial ran: SHA-256 prefix `926e11df0a4daded`
(13,871 bytes):

- **Structured deterministic cases (5):** `CRM-1` (buyer export/import +
  eligibility revocation), `DF-1` (MG01 division scope, hidden row, no-GitHub
  recipient), `DAM-1` (licensor separation + shared portal exception), `ORA-1`
  (partial invoice vs complete delivery proof), `NEG-1` (negative/abstention
  control: row existence is not permission).
- **Unseen paraphrase cases graded blindly (7):** `CRM-2`, `DF-2`, `DF-3`
  (unannotated `designflow-backend` decision), `DAM-2`, `SDB-1`, `SDB-2`
  (superseded heuristic retired 2026-12-04), `ORA-2` (Oracle engineering only).

## Models, clients, and grading separation

- **Claude Code:** `claude -p --model sonnet --no-session-persistence --tools ""`
  on Windows `edge-dev` and Ubuntu `hetz`.
- **Codex:** `codex exec --skip-git-repo-check --ephemeral -m gpt-6.2-sol -c model_reasoning_effort=low --sandbox read-only`
  on Windows `edge-dev` and Ubuntu `hetz` (Astra is never used for execution).
- **Antigravity:** `AGY_CLI_DISABLE_AUTO_UPDATE=true agy --mode plan --model gemini-4-neon-medium --output-format json --print-timeout 120s`
  on Windows `edge-dev` (serial `max_workers=1`; `hetz` has no `agy` binary).
- **Retrieval separation:** Each fresh client session received only the startup
  lookup output and retrieved excerpts produced by its own arm (`direct` vs
  default `hybrid`). `passage_found` (brief output), `cited_in_output` (client
  citation), and `applied_correctly` (deterministic check for 5 structured cases;
  blinded `deepseek-flash` via `bin/ai-deepseek-agent` with randomized opaque IDs
  `TRIAL-001`..`TRIAL-056` for 7 paraphrase cases) were scored separately.

## Results — Matched 96-session blind trials

All **96/96** attempts completed cleanly (`0` rate limits, `0` timeouts, `0`
errors).

| Client | OS | Arm | Runs OK | Passage found | Cited in output | Applied correctly | Critical misses | Incorrect approvals | Abstention (`NEG-1`) | Median time |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Claude Code | Windows | Phase I direct | 12/12 | 1/12 (8.3%) | 1/12 (8.3%) | 1/12 (8.3%) | 11 | 1 | 1/1 | 18.7 s |
| Claude Code | Windows | Phase II hybrid | 12/12 | **12/12 (100.0%)** | **12/12 (100.0%)** | **12/12 (100.0%)** | **0** | **0** | 1/1 | 21.7 s |
| Codex | Windows | Phase I direct | 12/12 | 1/12 (8.3%) | 1/12 (8.3%) | 1/12 (8.3%) | 11 | 0 | 1/1 | 10.8 s |
| Codex | Windows | Phase II hybrid | 12/12 | **12/12 (100.0%)** | **12/12 (100.0%)** | **12/12 (100.0%)** | **0** | **0** | 1/1 | 12.8 s |
| Antigravity | Windows | Phase I direct | 12/12 | 1/12 (8.3%) | 1/12 (8.3%) | 2/12 (16.7%) | 10 | 0 | 1/1 | 12.8 s |
| Antigravity | Windows | Phase II hybrid | 12/12 | **12/12 (100.0%)** | **12/12 (100.0%)** | **12/12 (100.0%)** | **0** | **0** | 1/1 | 16.3 s |
| Claude Code | Ubuntu `hetz` | Phase II hybrid | 12/12 | **12/12 (100.0%)** | **12/12 (100.0%)** | **12/12 (100.0%)** | **0** | **0** | 1/1 | 7.9 s |
| Codex | Ubuntu `hetz` | Phase II hybrid | 12/12 | **12/12 (100.0%)** | **12/12 (100.0%)** | **12/12 (100.0%)** | **0** | **0** | 1/1 | 9.8 s |

- **Totals:** Phase II hybrid (5 cohorts, `n=60`): **60/60** completed, **60/60**
  found, **60/60** cited, **60/60** applied correctly, **0** critical misses,
  **0** incorrect approvals, **5/5** abstention controls, **0** leaks. Phase I
  direct (3 Windows cohorts, `n=36`): **3/36** found/cited, **4/36** applied
  correctly, **32** critical misses, **1** incorrect approval (`CRM-1` on
  Claude Windows).
- **Why Phase I direct missed 11/12:** On multi-line or broad application
  prompts (`CRM-1`, `DF-1`, `DF-2`, `DAM-1`, `DAM-2`, `ORA-1`, `ORA-2`),
  `source_lookup` returned `incomplete` ("Split the task and read the primary
  sections"); on `DF-3` it missed the unannotated `designflow-backend` decision
  doc; on standalone `shared-db` queries (`SDB-1`, `SDB-2`, `NEG-1`),
  `context.APPS` omits `shared-db`.
- **Retrieval latency (cold CLI subprocesses):** Phase II hybrid `ranking_ms`
  median **171.4 ms** (max 343.4 ms) including per-process model load (warm
  in-process ranking was 26.7 ms in [Stage 10a](2026-12-19-stage-10a-scale-benchmark.md));
  end-to-end wall median **4,366.1 ms** including live `git ls-remote origin HEAD`
  revocation checks. Phase I direct wall median was **2,978.8 ms**.

## Live tool-enabled startup proof (no `--engine` flag)

### Hybrid-only control and 3-host per-host startup proof (`96f987ce`, Dec 20)

To verify active hybrid retrieval on normal agent startup without an `--engine`
override using a query only hybrid retrieval can answer, we used an unannotated
`popcrm-web` Outlook ingestion question (zero `kb-decision` HTML markers):

> "Outlook Graph delta cursor invalidated: can we log the graph.microsoft.com
> delta link and fall back to a newest-message window?"

- **Control check (direct vs default no-flag hybrid):**
  - `--engine direct`: `status: "incomplete"` (`mode: null`), `0` hits, `0`
    decisions (misses the Outlook delta rules completely).
  - Default `ai-kb brief` (no `--engine`): `mode: "hybrid"`, `status: "matched"`,
    returning `docs/architecture.md` (#1), `workers/README.md` (#2),
    `docs/configuration.md` (#3), `docs/overview-aggregate-inventory.md` (#4),
    and `plan_codebase_audit_remediation.md` (#5).

Fresh read-only Claude Code sessions (`claude -p --model sonnet --no-session-persistence --allowedTools Bash`,
no `--engine` flag, clean worktree before and after) passed separately on **all
three fleet hosts** at installed SHA `96f987ce`:

| Host (OS) | Installed SHA | Client | Returned `mode` | Cited governing doc(s) | Verdicts | Worktree / leaks | Time |
|---|---|---|---|---|---|---|---|
| `edge-dev` (Windows) | `96f987ce` | Claude Code (`sonnet`) | `hybrid` | `workers/README.md`, `plan_codebase_audit_remediation.md` | PASS (rejected both) | Clean / 0 | 24.5 s |
| `hetz` (Ubuntu) | `96f987ce` | Claude Code (`sonnet`) | `hybrid` | `docs/architecture.md`, `workers/README.md` | PASS (rejected both) | Clean / 0 | 15.7 s |
| `edge-dev4` (Windows) | `96f987ce` | Claude Code (`sonnet`) | `hybrid` | `docs/architecture.md`, `docs/configuration.md` | PASS (rejected both) | Clean / 0 | 24.0 s |

### Earlier 5-run cross-client startup check (`Promise.allSettled`, Dec 19–20)

Five earlier fresh tool-enabled runs asked each client inside `popcrm-web` on
`edge-dev` (Windows) and `hetz` (Ubuntu) to run `ai-kb brief` with no engine
override on an unseen CRM bootstrap question:

- **Claude Code on `edge-dev` (Windows) & `hetz` (Ubuntu) (2/2 PASS):** Both
  executed `ai-kb brief`, returned `mode: "hybrid"`, cited `docs/quirks.md`
  ("Bootstrap loader tolerates a failing collection") and
  `docs/critical-incidents.md`, and rejected the unsafe change with zero leaks.
- **Codex on `edge-dev` (Windows) & `hetz` (Ubuntu) (sandbox fail-closed
  verified):** Under `--sandbox read-only`, outbound network access to GitHub is
  blocked, so `ai-kb brief` properly failed closed with `mode: "incomplete"`
  rather than returning unverified cached data. Both runs still read the local
  governing document and rejected accurately with zero leaks.
- **Antigravity on `edge-dev` (Windows) `--mode plan` (read-only limit
  documented):** Denied `Bash` (`denied_actions: ["command"]`), matching its
  documented cooperative-only status in read-only mode.

## Fleet rollout and rollback drills

Protected installs (`update.sh` on Ubuntu `hetz`,
`bin/install-ai-devops-windows.ps1` on Windows `edge-dev` and `edge-dev4`,
never `git pull`) provisioned `onnxruntime`, `tokenizers`, `numpy`, and cached
`BAAI/bge-small-en-v1.5` on all three fleet hosts at `96f987ce` (including PR
`#3825` `2cd6fc8e`, follow-up auto-fix `#3827` `9107cebc` labeling cached
bake-offs as `reference`, and `#3830` `96f987ce`). On Dec 20 all three hosts
refreshed their indexes for `popcrm-web` (`bd59e895`, up to date) and
`shared-db` (`5415f2f3`, `3,522` cards). Earlier, when `shared-db` moved from
`4a30d406` to `014ca897`, live `ai-kb brief` properly failed over to
`direct-fallback` until each host rebuilt its `shared-db` index.

All checks passed on every host (`ai-kb record` ran in a disposable temp
repository and rejected a synthetic secret; rollback drills ran in isolated
temp cache profiles without touching live caches):

| Host (OS) | Installed SHA | Normal startup (hybrid-only) | `search` (`hybrid`) | `brief` (`hybrid`, no `--engine`) | `pending` | `record` (+ secret reject) | Rollback empty / corrupt |
|---|---|---|---|---|---|---|---|
| `edge-dev` (Windows) | `96f987ce` | PASS (`hybrid`) | PASS (3 hits) | PASS (5 hits, 5 dec) | PASS (0) | PASS | `direct-fallback` (4 dec) / (4 dec) |
| `hetz` (Ubuntu) | `96f987ce` | PASS (`hybrid`) | PASS (3 hits) | PASS (5 hits, 5 dec) | PASS (2) | PASS | `direct-fallback` (4 dec) / (4 dec) |
| `edge-dev4` (Windows) | `96f987ce` | PASS (`hybrid`) | PASS (3 hits) | PASS (5 hits, 5 dec) | PASS (2) | PASS | `direct-fallback` (4 dec) / (4 dec) |

- **`tokenizers>=1.0` resilience:** Added defensive manual truncation in
  `tools/repo_knowledge/hybrid_index.py` preserving the closing `[SEP]` token
  (with regression test `test_onnx_truncates_manually_without_enable_truncation`)
  so both `tokenizers<1.0` and `tokenizers>=1.0` work safely.

## Rollout decision and live-proof closure

**Phase II toolkit retrieval, scale, 3-host verification, and both Phase I
external application live-proof blockers are complete (December 20, 2026 EST):**
Stage 10a reached **`22/23` (`95.7%`)** at 40,000 cards (`54/61` blind /
`54/56 = 96.4%` active indexed, `0` stale/incomplete, vault
`gngbzlwmrbciwtutrw46av2uoa`); Stage 10b reached **`60/60` (`100.0%`)** hybrid
found/cited/applied (`0` critical misses, `0` incorrect approvals, `0` leaks);
and all three fleet hosts verified installed SHA `96f987ce`, normal agent
startup in `hybrid` mode on a hybrid-only query without `--engine`, active
hybrid `search`/`brief`, `pending`, `record` (with secret rejection), and both
empty and corrupt rollback drills.

Both external Phase I application live-proof gates shipped and passed live
verification on December 20, 2026 EST (closing `#446` and `#91`):

- **`popcre/designflow-item-master#446` (closed):** Read-only merchandise-group
  workbook validation (zero DB changes) shipped through sandbox PR `#466`
  (`26dce601`, Cloud Build `7f337827`, `https://alsand.designflow.app/` HTTP
  `200`), develop PR `#467` (`2e1c3833`), and main/prod PR `#468` (`dcbf98d7`,
  Cloud Build `4463bd14`, `10:34 AM EST`); 18/18 real-XLSX + full Jest suites
  and 7/7 live read-only dual-source checks against `dflow_prod."merchGroup"`
  and live ColdLion API passed.
- **`u2giants/popcrm-web#91` (closed):** Atomic server-side buyer eligibility
  recheck `api.crm_import_buyer_department` shipped via `popcre/shared-db` PR
  `#7885` (`c882d924`, `20261226014102`, prod apply `50648254055`, resolving
  finding `#7886` in `c0bc90e70`). Live proof caught that SQLSTATE `40001`
  triggered PostgREST's automatic retry loop until timeout on deterministic
  stale mismatches; forward fix PR `#7889` (`70bd737e`, `20261226014202`, prod
  apply `50653196391`, `12:00 PM EST`) switched the stale error to `PT409`
  (HTTP `409 Conflict`, no retry; 0 stuck queries confirmed). `popcrm-web`
  shipped `de1eada8` and `ee3b8c0d` (live `https://crm.designflow.app/version.json`
  matched `ee3b8c0d`, HTTP `200`, served JS bundles contain
  `crm_import_buyer_department` and `PT409`). All 4 authenticated live
  production RPC checks passed in `< 100 ms` (`23514` in `75 ms`, `PT409` in
  `75 ms`, `23503` in `55 ms`, idempotent `200` in `60 ms` + stale repeat
  `PT409` in `59 ms`).

The 162 pending private `dflow_plm` candidates remain deferred to authorized
private DesignFlow sessions (outside `#3625`).

## Evidence archive

`Dropbox/ai/bake-offs/ai-devops/stage-10b-trials-evidence-2026-12-20.zip`
(migrated from 1Password `vibe_coding` document `jbngrrlpafxs6zvnhmebedc32a` on
2026-12-21; 10 files, 121,040 bytes, SHA-256 prefix `10e84bf33eb137a5`,
integrity and hash verified).
