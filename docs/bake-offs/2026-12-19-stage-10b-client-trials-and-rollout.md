---
summary: Stage 10b blind 96-session trials (Claude, Codex, Antigravity): 60/60 hybrid vs 4/36 direct, 0 misses; hybrid verified on three hosts, rollback on two.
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

Five fresh tool-enabled runs asked each client inside `popcrm-web` to run
`ai-kb brief` with no engine override on an unseen CRM bootstrap question:

- **Claude Code Windows & Ubuntu `hetz` (2/2 PASS):** Both executed
  `ai-kb brief`, returned `mode: "hybrid"`, cited `docs/quirks.md` ("Bootstrap
  loader tolerates a failing collection") and `docs/critical-incidents.md`, and
  rejected the unsafe change with zero leaks.
- **Codex Windows & Ubuntu `hetz` (sandbox fail-closed verified):** Under
  `--sandbox read-only`, outbound network access to GitHub is blocked, so
  `ai-kb brief` properly failed closed with `mode: "incomplete"` rather than
  returning unverified cached data. Both runs still read the local governing
  document and rejected accurately with zero leaks.
- **Antigravity Windows `--mode plan` (read-only limit documented):** Denied
  `Bash` (`denied_actions: ["command"]`), matching its documented
  cooperative-only status in read-only mode.

## Fleet rollout and rollback drills

Protected installs (`update.sh` on Ubuntu `hetz`,
`bin/install-ai-devops-windows.ps1` on Windows `edge-dev` and `edge-dev4`,
never `git pull`) provisioned `onnxruntime`, `tokenizers`, `numpy`, and cached
`BAAI/bge-small-en-v1.5` on all three fleet hosts:

- **Active hybrid mode verified (no `--engine` override):** `edge-dev`
  (Windows, 12 real `v3` indexes cached), `hetz` (Ubuntu, `popcrm-web` +
  `shared-db` indexed), and `edge-dev4` (Windows, `popcrm-web` + `shared-db`
  indexed) all return `mode: "hybrid"` on live `ai-kb search` and `ai-kb brief`.
- **Rollback drills verified:** Empty cache directory and corrupt SQLite index
  drills on `edge-dev` and `hetz` degraded cleanly to `mode: "direct-fallback"`,
  still returning settled Stage 8 `kb-decision` cards with an explicit warning
  and zero lost notes.
- **`tokenizers>=1.0` resilience:** Added defensive manual truncation in
  `tools/repo_knowledge/hybrid_index.py` (with regression test
  `test_onnx_truncates_manually_without_enable_truncation`) so both
  `tokenizers<1.0` and `tokenizers>=1.0` work safely.

## Rollout decision and remaining external blockers

**Phase II toolkit retrieval passed all Stage 10b blind acceptance metrics**
(`60/60` hybrid pass, `0` critical misses, `0` incorrect approvals, `0` leaks,
hybrid active on all three hosts). Rollback is documented only on `edge-dev`
and `hetz`. Fleet verification still needs the `edge-dev4` rollback drill,
installed commit IDs and live `ai-kb record` and `ai-kb pending` results for
each host. Stage 10a also remains below its 95% Recall@3 target (91.3%).

Keep interim guards active and leave `- [ ] live proof` unchecked on `#3625`
until these checks pass and the external Phase I application blockers are resolved:

- `popcre/designflow-item-master#446` (held behind `#441` on `sandbox-albert`),
- `u2giants/popcrm-web#91` (atomic server-side buyer eligibility recheck).

## Evidence archive

1Password `vibe_coding` document `jbngrrlpafxs6zvnhmebedc32a`, 10 files
(`stage-10b-trials-evidence-2026-12-20.zip`, 121,040 bytes), SHA-256 prefix
`10e84bf33eb137a5`, downloaded again and matched.
