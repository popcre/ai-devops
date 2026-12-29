---
issue: 4192
status: OPEN
owner: next session that starts plan_session-waste.md (written on claude/session-waste-plan)
---

# Handoff: eight changes that stop our rules making sessions repeat work

The full brief is the plan: [`plan_session-waste.md`](../plan_session-waste.md)
(https://github.com/popcre/ai-devops/blob/main/plan_session-waste.md). Read its
STATUS table first. Do not measure or debate again.

## 0. Business decisions only the owner can make

None is open. Albert asked for a plan covering all eight changes on December 28, 2026.

## 1. What this application is

The toolkit of rules, skills, hooks and tools installed on Albert's computers.
See plan section 2.

## 2. What we set out to do, and why

Albert asked whether our rules waste tokens, had Claude and Codex debate each
finding until they agreed, and asked for this plan. See plan sections 1 and 3.

## 3. Current state

Planning is finished. No tool, rule or skill has been changed. All nine steps are open.

Codex signed the plan after a full review, and GLM signed it after a later full review
([#4214](https://github.com/popcre/ai-devops/pull/4214)). An automatic fixer then made
step 3 item 3 stricter ([#4217](https://github.com/popcre/ai-devops/pull/4217)): `uv run
pytest` and `npx vitest` are not added as proof. Neither model has seen that edit; it only
narrows what the reminder accepts, so follow it.

## 4. Everything we tried that did not work

- Simulated forced handoffs at 200,000 tokens: about break-even or worse.
- An early claim that long chats waste up to 12% ignored handoff costs and was withdrawn.
- The first Codex debate turn refused to start because a read-only helper could
  not save a task declaration. That became part of step 4.
- Requiring "yet" after "still running" in the reminder: it would have stopped 26 honest
  replies out of 637 replayed.
- Matching each check to the changed files: too much machinery for that step.
- Other rejected ideas: plan section 7.

## 5. Root causes and key findings

Plan section 6. The most useful one: the guard against waiting loops and
destructive commands was never added to the Windows installer.

## 6. Exact next steps

Start at plan step 2a (build order is under STATUS in the plan). The prompt to paste is at the end of the plan.

Small points from the last automatic review, to settle while building:

- Step 3: section 10 still has a masked `npx vitest` case. It stays correct, because
  neither command counts as proof. The text "existing lint, type-check and build commands"
  is loose: `is_check` accepts none today, and none is to be added.
- Step 9: a group whose pull requests were all closed without merging is abandoned, not
  finished, and a group with neither an issue nor a pull request has no finish evidence.
  List both as unfinished.

## 7. Constraints and gotchas

Plan section 11. An automatic fixer may edit the plan after each merge, so fetch `main`
and read the plan again before every step.

## 8. Access and environment

Plan section 12. The measurement scripts were temporary and are not kept; step 9
replaces them and gives the numbers to reproduce.

## 9. Open questions and risks

Plan section 13.
