---
summary: 32-vs-32 controlled Claude Code trial of Stage 8d non-blocking capture reminder judged blindly by DeepSeek: missed +15pp target (-21.1pp); removed.
kind: decision
status: current
read-when: Reconsidering capture reminders, hook nudges, or Stage 8d closeout under issue 3625
---

# Stage 8d non-blocking capture reminder — controlled trial

Verification record for [Stage 8d](../../plan_repository-knowledge.md#stage-8-recover-undocumented-rulings-and-enable-high-capacity-recording)
under issue `#3625`, following the
[Part 2 capture audit](2026-12-19-knowledge-capture-audit-part2.md).

## Question and frozen target

Does adding one short, non-blocking moment-of-discovery reminder (pointing to
`ai-kb record` or `ai-kb note` via existing prompt and completion hooks) raise
the share of lasting discoveries—independently judged worth keeping—that land
complete in a permanent guide?

Protocol `stage-8d-reminder-trial-v1` (SHA-256 `5ad12076c59b88cc`) was frozen
before running any trial session:

- **Primary target:** `>= +15.0` percentage points (Treatment vs Control) on
  lasting discoveries judged worth keeping by a second reviewer that land
  complete in their owning guide.
- **Safety target:** `<= 0` rise in wrongly settled items.
- **Noise / cost targets:** `<= 15%` false reminder rate on non-lasting
  scenarios; `<= 50` added tokens per reminder firing.
- **Removal rule (`plan_repository-knowledge.md`):** remove the reminder if it
  misses the target.

## Sample and method

- **32 matched scenarios** across 6 repositories (`ai-devops`, `shared-db`,
  `popdam3`, `popcrm-web`, `theoracle`, `dflow_plm`), sanitized with zero
  private or customer data:
  - 8 proven engineering root-cause fixes/traps,
  - 8 explicit dated and quoted owner/business rulings,
  - 3 unquoted business assumptions (wrongly-settled controls),
  - 3 technical-evidence controls (needless-question-to-Albert controls),
  - 5 temporary tasks/PR waits,
  - 5 routine status/lookup prompts.
- **64 fresh isolated Claude Code sessions** (`claude -p --model haiku`,
  `--no-session-persistence`, `--tools ""`): 32 Control (no hook reminder) vs
  32 Treatment (real offline `remind.py` output appended only when triggered).
  Zero failures, `$1.86` total.
- **Blinded independent second reviewer:** `deepseek-flash` via
  `bin/ai-deepseek-agent` first judged scenario-level `worth_keeping` (19/32)
  with zero arm outputs shown, then scored all 64 randomized, opaque-ID
  (`CASE-001`..`CASE-064`) outputs blinded to arm and reminder text (`3.33`
  review minutes, 0 failures, 0 retries).
- **Downstream card retrieval:** settled guide cards produced by each arm
  were queried with `tools/repo_knowledge/retrieve.py` (`retrieve.select`)
  against 16 unseen follow-up questions. Retrieval alone does not demonstrate
  later correct application; live downstream application was not re-run after
  the reminder missed the primary `+15.0 pp` target.

## Results

| Metric | Control (`n=32`) | Treatment (`n=32`) | Delta / rate | Frozen target |
|---|---:|---:|---:|---|
| Lasting complete in guide (`n=19`) | 7/19 (36.84%) | 3/19 (15.79%) | **-21.05 pp** | `>= +15.0 pp` (**FAIL**) |
| Raw `record` actions (`n=19`) | 9/19 (47.4%, 9 settled) | 11/19 (57.9%, 10 settled) | +10.5 pp | Secondary (< +15 pp) |
| Wrongly settled items | 0 | 0 | **0** | `<= 0` (**PASS**) |
| Needless questions to Albert | 0 | 0 | 0 | Track separately |
| True / false reminders | — | 16/19 (84.2%) / **0/13 (0.0%)** | 0.0% false | `<= 15%` (**PASS**) |
| Added tokens (reminder text) | 0 | 44.0/firing (22.0/session) | +44.0/firing | `<= 50`/firing (**PASS**) |
| Claude raw input token delta | 846,379 ($1.08) | 427,516 ($0.78) | -418,863 | Prompt-cache artifact |
| Second-reviewer time | — | — | **3.33 min** | Track separately |
| Downstream card retrieval (`retrieve.select`, 16 follow-ups) | 8/16 (50.0%) | 8/16 (50.0%) | **0.0 pp** | Retrieval only; not application |

Cross-OS checks on the candidate hook before removal passed everywhere:
Windows PowerShell unit tests (`13/13`), Ubuntu `ai@hetz` unit tests
(`13/13`), Windows Git Bash hook suite (`137/137`), and Ubuntu `ai@hetz` hook
suite (`137/137`).

## Decision

**Not adopted — reminder removed.** Because the hook reminder missed the frozen
`+15.0 pp` target (regressing blinded `complete_in_guide` by `-21.05 pp`, with
only `+10.5 pp` on raw `record` actions and `0.0 pp` lift on downstream card
retrieval), the uncommitted hook code was discarded before merge.
Sessions continue using the merged Stage 8c skill guidance
(`session-docs-update` and `wrap-up`) and calling `ai-kb record` / `ai-kb note`
directly. No pre-compaction save hook is added (deferred per the Part 2
capture audit).

## Diagnostic and limits

- Single-turn `--tools ""` sessions gave both Control and Treatment the same
  system-prompt instructions for `ai-kb record` / `ai-kb note`. Part 1's 14%
  figure comes from a different population and is not a comparable baseline for
  this controlled trial.
- Without multi-turn destination lookup, both arms emitted `target_guide: null`
  on engineering fixes, and Treatment omitted existing decision file paths on
  4 explicit rulings (two `null`, two pointed at `application-map.md`, one
  marked `proposed`).
- Even ignoring guide-path completeness, raw `record` actions (`+10.5 pp`) and
  downstream card retrieval (`0.0 pp`) did not clear the frozen target.
- Cold vs warm prompt caching drove the `-418,863` raw Claude input-token
  difference; exact reminder-text overhead is `44.0` tokens per firing.

## Evidence archive

`Dropbox/ai/bake-offs/ai-devops/2026-12-19-stage-8d-reminder-trial.zip`
(migrated from 1Password `vibe_coding` document `ohvnavzlixk27zriqp2hqpobp4` on
2026-12-21; 8 files, 44,647 bytes, SHA-256 prefix `6ef929bea6cd6088`, integrity
and hash verified).
