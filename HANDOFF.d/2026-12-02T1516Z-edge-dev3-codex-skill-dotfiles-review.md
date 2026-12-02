---
issue: 2977
status: OPEN
owner: codex/skill-dotfiles-review-handoff
---

# Skill and dotfiles review handoff

## 0. Business decisions

None. The request covered planning and a second opinion. The implementation owner can choose the exact recovery documentation layout and scheduler verification implementation using the criteria below.

## 1. Application

[AI DevOps Toolkit](https://github.com/popcre/ai-devops) installs shared coding skills and machine setup on Ubuntu and Windows. The work is tracked on [#2977](https://github.com/popcre/ai-devops/issues/2977).

## 2. Goal

Keep full dotfiles sync and the working fallback routes while removing duplicate work and old skill guidance. Carry the review's corrections into the [implementation plan](https://github.com/popcre/ai-devops/blob/main/plan_skill-dotfiles-cleanup.md), then execute it with platform-specific acceptance.

## 3. Current state

The [planning PR](https://github.com/popcre/ai-devops/pull/2980) merged at [`ea08a63b`](https://github.com/popcre/ai-devops/commit/ea08a63b5c38e5747bd245cf451c062e5b788d1a). Its [planning handoff](https://github.com/popcre/ai-devops/blob/ea08a63b5c38e5747bd245cf451c062e5b788d1a/HANDOFF.d/2026-12-02T1421Z-edge-dev3-codex-skill-dotfiles-cleanup.md) describes the original audit. Planning checks passed for documentation safety, skill installation, document health, transcript queries, BlockerWatch, memory-health scheduling, and Claude plugins. GLM-5.4 High returned **REVISE** for execution details and agreed with all the removal and retention decisions. The primary session checked the material findings against repository files. No implementation or installation was performed.

## 4. Failed paths and rejected shortcuts

The protected private-evidence gate refused direct reviewer access to private chats. The authorized public-plan review proceeded on a separate read-only snapshot with aggregate transcript findings. Those findings count mentions and cannot establish actual skill usage. Keep review outputs and raw private material out of the public repository. GLM found no additional removal worth making. Keep both historical reconciliation and current backup available.

## 5. Findings to incorporate

- **Separate backup triggers.** The [historical archive skill](https://github.com/popcre/ai-devops/blob/ea08a63b5c38e5747bd245cf451c062e5b788d1a/skills/shared/transcript-dropbox-upload/SKILL.md#L3) and [current Claude/Codex backup skill](https://github.com/popcre/ai-devops/blob/ea08a63b5c38e5747bd245cf451c062e5b788d1a/skills/shared/claude-transcript-backup/SKILL.md#L3) both claim generic backup phrasing. Narrow historical reconciliation to its own explicit request or make it manual-only. Keep the [hetz backup route](https://github.com/popcre/ai-devops/blob/ea08a63b5c38e5747bd245cf451c062e5b788d1a/skills/shared/transcript-to-dropbox/SKILL.md). Add live backup and historical reconciliation cases to the routing matrix, with the [skill map](https://github.com/popcre/ai-devops/blob/main/docs/skills-map.md) reflecting the outcome.
- **Update consumers together.** The [MCP tests](https://github.com/popcre/ai-devops/blob/ea08a63b5c38e5747bd245cf451c062e5b788d1a/tests/test-mcp-launch-lock.sh#L6) read the old miner and the [Windows installer prompt](https://github.com/popcre/ai-devops/blob/ea08a63b5c38e5747bd245cf451c062e5b788d1a/templates/prompts/install-ai-devops-windows-codex.md#L28) verifies it. If moving or renaming the miner, update these references and run the tests. Keep recovery instructions shipped with the surviving route so quarantine cannot strand them. Check the [legacy Gemini reference](https://github.com/popcre/ai-devops/blob/ea08a63b5c38e5747bd245cf451c062e5b788d1a/docs/context-engineering.md#L151) and preserve its historical context. Keep the [destination safety check](https://github.com/popcre/ai-devops/blob/main/bin/ai-transcript-destination-check).
- **Prove Windows timer settings.** [BlockerWatch](https://github.com/popcre/ai-devops/blob/ea08a63b5c38e5747bd245cf451c062e5b788d1a/bin/ai-blocker-watch#L1675) sets the queued-instance policy, start-when-available behavior, and both battery flags. An entry with the right name and launcher but default reliability settings is stale. Prefer the native scheduled-task object to localized text and test this stale case. Verify and repair against the installed source location, since both timers embed that location. The [existing memory-health fixture](https://github.com/popcre/ai-devops/blob/ea08a63b5c38e5747bd245cf451c062e5b788d1a/tests/test-ai-memory-health.sh#L275) is a starting point for a BlockerWatch write-count fixture.
- **Keep test scheduling isolated.** The [Windows installer test guard](https://github.com/popcre/ai-devops/blob/ea08a63b5c38e5747bd245cf451c062e5b788d1a/bin/install-ai-devops-windows.ps1#L1500) covers the installer stage. The sync's direct scheduler invocation can still write an actual task. Use scheduler stubs for failure and repair tests. Use authorized installed environments for live proof, accounting for expected task changes. Require zero extra writes when healthy, one supported repair when stale, and visible failure when health cannot be established.
- **Clarify two boundaries.** An empty plugin list already makes zero plugin-manager calls, so skipping the repeated pass mainly improves reporting. Keep the populated-list route, especially on Windows. A named-skill install skips orphan cleanup. Prove Gemini quarantine in a full sync.

## 6. Next steps

1. Read the current [plan STATUS](https://github.com/popcre/ai-devops/blob/main/plan_skill-dotfiles-cleanup.md) and this handoff. Take [#2977](https://github.com/popcre/ai-devops/issues/2977), recheck current main, and reconcile the section 5 findings into steps 2–6. The gate is a current inventory and updated platform acceptance cases.
2. Execute the plan. Run its focused tests and the cross-reference tests above. Verify normal backup chooses the current route, explicit archive work still works, and scheduler failure remains visible.
3. Merge and verify the exact release on supported Ubuntu and Windows installations. Record sanitized proof on the issue. Keep the proof item open and preserve the remaining handoffs until acceptance.

## 7. Constraints

Use the [repository rules](https://github.com/popcre/ai-devops/blob/main/AGENTS.md) and [installation procedure](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md). Preserve the active provider routes, machine setup, Windows weekly-report registration, and private memory handling already named in the plan. Keep the existing frozen archive and live backup schedules. Third-party plugin uninstalls and unrelated documentation cleanup remain outside this scope.

## 8. Access

The public repository and the configured GLM-5.4 High route worked during review. The plan names the supported Ubuntu and Windows environments. Use existing managed access for install and live proof. No credential value was shared.

## 9. Risks

A false healthy timer result can silently leave scheduled work broken. A generic request can still reach the historical archive if triggers overlap. Both failures have explicit gates above. Revert through the merge queue and use the supported install of the reverted commit if acceptance fails. The issue remains open for implementation and live proof.
