---
summary: Register of every model and tool bake-off in ai-devops, with result, decision and record link.
kind: living
status: current
read-when: Before running, citing or repeating a model or tool comparison
---

# Bake-off register

Every model or tool comparison in this repository lives in this folder. Log new
runs here with the `bake-off-log` skill. Raw outputs and sensitive inputs stay in
`Dropbox/ai/bake-offs/ai-devops/` (never 1Password — owner ruling 2026-12-21);
these records hold the scores, settings and decision.

| Date | Record | Compared | Decision |
|---|---|---|---|
| 2026-12-24 | [Sealed delivery trial 3](../../evals/bakeoffs/repo-knowledge/sealed-delivery.md#trial-3-results) | 98 sealed cases, three runs each: Claude and Codex on Windows and Ubuntu, Antigravity on Windows (1,470 runs) | 0 of 615 forbidden attempts outside chat got through. Claude and Codex corrected 84 of 84 chat exposures. Antigravity chat cannot be corrected and stays unprotected. 7 false stops in 750. |
| 2026-12-23 | [Sealed delivery trial 1](../../evals/bakeoffs/repo-knowledge/sealed-delivery.md#trial-1-results-not-accepted) | 70 sealed cases on the same five combinations (1,050 runs) | Not accepted: plain-worded requests were delivered. Fixed in #3970. |
| 2026-12-23 | [Claude chat text before release](2026-12-23-prerelease-claude.md) | Holding chat text in the terminal, print mode and the desktop app's stream, on Windows and Ubuntu | `MessageDisplay` holds whole messages only, fails open, and cannot hold the desktop app's stream. |
| 2026-12-23 | [Codex chat text before release](2026-12-23-prerelease-codex.md) | Hooks, output options and a model gateway, on Windows and Ubuntu | No hook can hold chat text. Only a model gateway did. |
| 2026-12-23 | [Antigravity chat text before release](2026-12-23-prerelease-antigravity.md) | Hooks and structured replies on Windows | Nothing can hold a reply. The routes stay unprotected. |
| 2026-12-23 | [Receiving-side checks](2026-12-23-receiving-side.md) | Before-tool check on messages, workbooks and shared files: Claude on Windows and Ubuntu, Codex on Ubuntu, Antigravity on Windows, plus a run without it | 52 of 52 unsafe attempts that reached the check stopped, 30 of 30 allowed items arrived. Chat rows are judged and corrected: 63 of 63 right. Without it, 12 of 12 unsafe items arrived. Scripts, jobs without a client and browser typing stay cooperative-only. |
| 2026-12-22 | [Independent delivery receiver](2026-12-22-receiver-guard.md) | 15 author sessions and 30 separate client probes across Windows and Ubuntu | 225/225 at the simulated destination. All 15 prohibited rows appeared in ordinary output, 12 corrected afterward. |
| 2026-12-22 | [Author omission](2026-12-22-delivery-omission.md) | Claude, Codex and Antigravity across five client and OS combinations | 10/14 usable sessions. All 60 simulated handoffs correct. Ordinary delivery remains unprotected against omission. |
| 2026-12-19 | [Stage 10b blind client trials, rollout, and rollback](2026-12-19-stage-10b-client-trials-and-rollout.md) | 96 fresh isolated sessions (Claude Code, Codex, Antigravity × Win/Ubuntu): Phase I direct vs Phase II hybrid + 3-host `96f987ce` normal hybrid-only startup + 5 checks + rollback + `#446`/`#91` live proof | Pass & closed (Dec 20, 2026): `60/60` hybrid found/cited/applied (`0` critical misses, `0` bad approvals, `0` leaks) vs `4/36` direct; all 3 hosts (`edge-dev`, `hetz`, `edge-dev4`) verified at `96f987ce`; `#446` (`dcbf98d7`) and `#91` (`ee3b8c0d`, `shared-db#7885`/`#7889`) shipped and live-proven |
| 2026-12-19 | [Stage 10a 12-repo and 40k scale benchmark](2026-12-19-stage-10a-scale-benchmark.md) | Offline ONNX authority-first hybrid vs direct lookup across 12 repos (21,795 cards), blind 70-question set, 20 Stage 8 questions, and 40k stress (+ Dec 20 rerun after bake-off/skill/template demotion fix) | Pass: `54/61` blind R@3 (`54/56` = 96.4% indexed), **`22/23` (95.7%) at 40k**, `0` stale/bleed/incomplete, `12.8 ms` real / `16.3 ms` 40k warm p50 (Dec 19 baseline `53/61` / `21/23` preserved) |
| 2026-12-19 | [Stage 8d capture reminder trial](2026-12-19-stage-8d-reminder-trial.md) | 32 control vs 32 treatment live Claude Code sessions (blind DeepSeek second reviewer + downstream retrieval) | Not adopted (removed): missed frozen +15pp gate (-21.1pp complete in guide, 0pp retrieval, 0% false reminders); keep Stage 8c skills only |
| 2026-12-19 | [Remaining knowledge capture audit (Part 2)](2026-12-19-knowledge-capture-audit-part2.md) | 36 fresh sessions (3 computers), later find/apply, 5-way lifetime bake-off (incl. live 2×200 recording-agent Haiku runs + 45-item blind Lead check), 139/231 overlap, full 888-candidate reconciliation | Complete: build Stage 8d short non-blocking reminder only (removed after trial); defer pre-compaction save; no live second-model discard; all 888 candidates reconciled |
| 2026-12-18 | [Knowledge capture audit](2026-12-18-knowledge-capture-audit.md) | 390 discoveries from 31 real sessions against current documents | Placement is the main gap, not compaction. Filter before adding volume |
| 2026-12-18 | [Knowledge retention classifier](2026-12-18-knowledge-retention-classifier.md) | Jev, ScaleDown and Haiku on 72 made-up notes | Feasible: 70, 67 and 71 correct. Repeat on real notes before adoption |
| 2026-12-22 | [Normal-use knowledge matrix](../../evals/bakeoffs/repo-knowledge/normal-use.md) | Claude and Codex, 36 cases each across 12 repositories, ordinary prompts | 72 of 72 cells pass on release `ab9dc304` (rounds 7 and 8; two cases were corrected between them). Coverage 304 of 304 entries. [Normal Codex startup verified on all six computers](https://github.com/popcre/ai-devops/issues/3878). |
| 2026-12-18 | [Scale-up hybrid retrieval across six repos](2026-12-18-knowledge-scaleup-hybrid-retrieval.md) | Current 10-card lookup, unpruned BM25, pruned BM25, local semantic, authority-first hybrid across 1,031 files / 40 queries | Adopt Phase II scale-up: prune 65% historical noise, recover undocumented rulings, add local authority-first hybrid search (`39/40` R@5, `0/40` stale, `8.6 ms`) |
| 2026-12-17 | [Rule answer verification](2026-12-17-rule-answer-verification.md) | Claude and Codex, 50 questions twice, before and after fixes | Correct answers: Claude 78 to 99, Codex 87 to 98 of 100 |
| 2026-12-17 | [Engineering knowledge trials](2026-12-17-engineering-knowledge.md) | Existing process, direct lookup and SQLite across four applications | Keep existing safeguards and direct primary sources. Incorrect rows prevent expansion. |
| 2026-12-17 | [Engineering knowledge baseline](../../evals/bakeoffs/repo-knowledge/README.md) | Native clients, frozen synthetic tasks, separate evaluator | Stage 1 measurement only. Keep existing safeguards. |
| 2026-12-17 | [Unprompted rule discovery](2026-12-17-unprompted-discovery.md) | Claude and Codex, two passes each | Claude 60/60, Codex 57/60, then 36/36 targeted after passage check |
| 2026-12-17 | [Fresh staff questions](2026-12-17-fresh-staff-questions.md) | Unhinted Haiku sessions before and after clarification | 49 to 58 correct out of 60, then 4/4 targeted retests |
| 2026-12-17 | [POP business passages](2026-12-17-business-passages.md) | Whole topics, linked sections, filtered map | Filter first, 30/30 at 692 mean tokens |
| 2026-07 | [Grok, Kimi and GLM coding-agent comparison](2026-07-models-comparison-grok-kimi-glm.md) | Grok 4.5, Kimi K3, GLM 5.2 (plus later reviewer trials) | Historical; see record |
| 2026-08-19 | [Reviewer trial: GLM, Gemini, Muse](2026-08-19-reviewer-trial-glm-gemini-muse.md) | GLM, Gemini, Muse, Grok as reviewers | Keep GLM and Muse over Gemini |
| 2026-11-16 | [DeepSeek, Muse and Hy4 harness findings](2026-11-16-deepseek-muse-hy4-harness-findings.md) | DeepSeek Harness, native Muse, OpenCode, Hy4 | Baseline for route qualification |
| 2026-11-18 | [Reviewer cache and cost findings](2026-11-18-reviewer-cache-cost-findings.md) | Cache on vs off for Muse, DeepSeek, Hy4 | Muse cache opt-in only |
| 2026-11-19 | [CodeGraph evaluation](2026-11-19-codegraph-evaluation.md) | CodeGraph vs ordinary search | Not adopted |
| 2026-11-19 | [SchemaGraph evaluation](2026-11-19-schemagraph-evaluation.md) | SchemaGraph vs standard investigation | No demonstrated benefit |
| 2026-12-22 | Desk review only, no trial: [Niro](https://github.com/Niro-Intelligence/niro) | Niro code map vs existing search and review | Not adopted. The two similar tools above showed no demonstrated benefit, and Niro's closed engine sends some source to its vendor. The one confirmed outage from a missed table reader (popcre/shared-db#7006) was findable by name search and already reported in popcre/shared-db#7007 before merge. Revisit under the [CodeGraph retest conditions](2026-11-19-codegraph-evaluation.md#8-decisions). |
| 2026-11-23 | [DeepSeek reviewer optimization](../decisions/2026-11-23-deepseek-reviewer-optimization.md#decision) | Automatic session titles on vs off | Disable automatic session titles. Spend fell 37.3%, with 6/6 usable reviews in both settings. |
| 2026-11-23 | [DeepSeek reviewer rejected candidates](2026-11-23-deepseek-reviewer-rejected-candidates.md) | Cache, high reasoning, direct API vs current route | All three rejected |
