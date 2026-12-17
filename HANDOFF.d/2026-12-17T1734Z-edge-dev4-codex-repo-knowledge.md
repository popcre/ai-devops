---
issue: 3625
status: OPEN
owner: Codex lead for repository knowledge
---

# Engineering knowledge pilot

## 0. Business decisions only the owner can make

None for this pilot. New private cross-machine storage is excluded. Escalate only a consequential unresolved proprietary decision after evidence and independent review.

## 1. Application

[Engineering toolkit](https://github.com/popcre/ai-devops) for programming agents across four applications on Windows and Linux. Oracle employee operations remain separate.

## 2. Goal

Prevent repeated wrong decisions, especially after compaction or a change of reviewer. Read the [implementation plan](../plan_repository-knowledge.md) STATUS first. Do not re-plan.

## 3. Current state

[Parent #3625](https://github.com/popcre/ai-devops/issues/3625) links six stages. [Existing release](https://github.com/popcre/ai-devops/tree/aff553f7) covers routing and selected release checks. Plan and handoff travel together in a documentation change. No pilot implementation or deployment yet.

## 4. Failed approaches

[CRM #91](https://github.com/u2giants/popcrm-web/issues/91) passed tests using a wrong population. Exact-phrase searches missed cases. An exception ranked ahead of policy. See plan §§3–7.

## 5. Root causes

[Late checks](https://github.com/popcre/ai-devops/blob/aff553f7/bin/ai-task-gates#L1474-L1513) and [isolated review copies](https://github.com/popcre/ai-devops/blob/aff553f7/bin/ai-second-opinion#L220-L251) cannot establish correct discovery. Test actual decisions.

## 6. Next steps

1. Start [stage 1](https://github.com/popcre/ai-devops/issues/3631). Inventory capabilities, freeze unseen cases and verify independent replay.
2. Execute plan §9 in dependency order. Run §10 and update STATUS at every cut.
3. Verify installed behavior and rollback per §13 before closing the children and parent.

## 7. Constraints

No private facts in public records, no automatic portable memory writes, no new merge veto. Follow [deployment rules](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md).

## 8. Access

GitHub CLI authenticated for the toolkit. Use synthetic trials with Python and Bash, no production login. Recheck client and repository permissions per §12.

## 9. Open risks

Hook availability, stale knowledge, shared retrieval blind spots and restricted access. Follow the fail-safe cases in §§9–10. No claim of universal recall.
