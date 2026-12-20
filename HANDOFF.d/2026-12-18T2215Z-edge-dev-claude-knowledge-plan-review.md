---
issue: 3625
status: CLOSED
owner: next #3625 lead session
---

# Repository knowledge plan: capture audit, intake rules and Codex review

Plan: [plan_repository-knowledge.md](../plan_repository-knowledge.md). It controls wherever this file differs.

## 0. BUSINESS DECISIONS ONLY THE OWNER CAN MAKE

- **When should Phase II building start?** On December 18, 2026 Albert said: "don't build anything yet. just integrate the improvements into the plan". No go-ahead has been given since. Do not build until Albert gives it.

## 1. What this application is

[popcre/ai-devops](https://github.com/popcre/ai-devops) holds the shared rules, skills and tools that Claude, Codex and other AI sessions use across POP Creations' repositories. The knowledge system in [tools/repo_knowledge](https://github.com/popcre/ai-devops/tree/main/tools/repo_knowledge) and [bin/ai-kb](https://github.com/popcre/ai-devops/blob/main/bin/ai-kb) helps a session find settled decisions and save new ones. Business rules themselves live in [popcre/shared-db docs/business-rules](https://github.com/popcre/shared-db/tree/main/docs/business-rules).

## 2. What we set out to do this session, and why

Albert asked whether the system can take many more updates, more often, without losing findability, and without Albert ruling on every item. Temporary knowledge needs an expiry, and the model bill must stay small. The session audited real chats, put the results into the plan, then had Codex (`gpt-6.3-astra`, medium) review the revised plan.

## 3. Current state — what is true right now

- **Built and merged:** saved notes survive unrelated commits and task branches ([#3739](https://github.com/popcre/ai-devops/pull/3739)).
- **Recorded:** [retention model test](https://github.com/popcre/ai-devops/blob/main/docs/bake-offs/2026-12-18-knowledge-retention-classifier.md) and [capture audit](https://github.com/popcre/ai-devops/blob/main/docs/bake-offs/2026-12-18-knowledge-capture-audit.md).
- **Planned:** intake rules merged in [#3747](https://github.com/popcre/ai-devops/pull/3747), shared-guide fixes by the review fixer in [#3749](https://github.com/popcre/ai-devops/pull/3749), and Codex's five blocking changes in the pull request carrying this file.
- **Not built:** every Phase II stage (7 to 10), including the small Windows repair in Stage 8.0.
- Phase I live proof still waits on `designflow-item-master#446` (behind `#441`) and `popcrm-web#91`. This session did not recheck them.
- This session made no database structure change and holds no claim.

## 4. Everything we tried that did NOT work

- **Testing retention on invented notes first.** It showed feasibility but not where knowledge is lost. Codex was right to ask for real chats first.
- **The first note repair loosened delivery checks too.** The final version uses a relaxed check for notes and keeps the strict one for delivery.
- **Reading 14% as a baseline.** The labelling model called one-time events lasting, so that figure counts items that should never reach a guide. The plan no longer uses it as a target.
- **Saying compaction was not the main cause.** The figures point both ways. The plan now says unresolved.
- **Gating basic recording on the rest of the audit.** Codex and Claude agreed it would delay useful work without changing the design.

## 5. Root causes and key findings

- **Windows privacy scan rejects everything.** `bash_path` in [boundary.py lines 174 to 189](https://github.com/popcre/ai-devops/blob/main/tools/repo_knowledge/boundary.py#L174-L189) knows the Git folders `mingw32`, `mingw64` and `usr`. On edge-dev, `git` resolves under `ucrt64`, so it raises `Uninspectable` and `scan_payload` returns False even for "hello world". Confirmed from Git Bash and PowerShell. The cause was read from the code and the raised error. The repair has not been tried. The separate command `bin/ai-public-boundary-check --stdin` works.
- Recording metadata has a fixed set of fields and cannot prove a quote is real. The lead must open the original.
- Temporary notes come back only when both the task and the scope are given, so simply opening a task recovers nothing today.
- Final Codex verdict: REVISE, "ready after named changes", 90% confidence. All five blocking changes are applied. It could not reproduce the Windows fault or see private audit data.

## 6. Exact next steps

1. Get Albert's go-ahead to build. Until then do nothing further on Phase II.
2. **Stage 8.0**, independent and small: repair `bash_path` as the plan describes. **Gate:** harmless text passes, unsafe samples still fail, and `test_boundary`, `test_delivery` and `test_review` pass on Windows and Ubuntu.
3. **Stage 7**, then 8a, 8a2, 8b, 8c and 9 as the plan orders them. **Gate:** each stage's own gate in the plan.
4. Finish the remaining capture audit before 8d only.
5. The earlier [scale-up handoff](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-18T1130Z-edge-dev-antigravity-repo-knowledge-scaleup.md) also lists a reviewer-default cleanup. Check whether it is done before starting it.

## 7. Constraints and gotchas in force

- Never commit chat text, contract data, personal data or secrets. Publish counts only. One audited session was personal and was excluded.
- Never change business meaning. Only Albert or a named business authority settles a business rule.
- Do not reopen the locked decisions in plan section 8. Add no merge gates and no waits over 30 minutes.
- Use `bin/ai-gh`, a branch, a pull request and the merge queue. Sign GitHub posts with `$AI_GH_SIGNATURE`. Use a worktree.
- The issue body is capped at 65,536 characters, so its plan copy leaves out Phase I detail.

## 8. Access and environment

- GitHub works as `u2giants` through `bin/ai-gh`. Codex: `AI_CODEX_MODEL=gpt-6.3-astra AI_CODEX_EFFORT=medium ai-codex new NAME --prompt-file FILE`.
- Audit scripts and private data are in the 1Password `vibe_coding` documents named in the two records above.
- Tests: `python -m unittest` on the files in [tools/repo_knowledge/tests](https://github.com/popcre/ai-devops/tree/main/tools/repo_knowledge/tests).

## 9. Open questions and risks

- Unmeasured: whether saved knowledge is used later, how well agents label their own notes, the duplicate rate and promotion effort.
- The December 18 search trial scored exactly its minimum and may have been tuned on its own questions. Stage 9 settles this with unseen ones.
- The 15-point target for reminders is a starting suggestion. Freeze the real target before rollout.
- Four business questions asked earlier remain unanswered: the seven-character item exclusion, where the DDP cancel date lives, the buyer margin formula and tag ranking. They do not block this work.
