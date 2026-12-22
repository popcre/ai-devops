---
issue: 3625
status: OPEN
owner: claude/hungry-babbage-ecce0e
---

# Repository knowledge: revised plan ready, remaining work not started

## 0. Business decisions only the owner can make

None. One non-business item needs the owner in person: Codex asks for a one-time approval of the startup hook on each machine, and the AI may not give it. Plan Step 6 covers it.

Already settled, do not ask again: test all twelve repositories with both clients (December 21, 2026).

## 1. Application

AI DevOps is POP Creations' toolkit for engineering assistants on Windows and Ubuntu. Its knowledge feature gives a session pointers to the current rules of the repository it works in, and lets it record new lasting facts. GitHub is the source of truth; there is no hosted service.

## 2. Goal of this session

Albert asked for a plan covering the problems this session found on December 21 plus the parts of the original plan it agreed with, debated with GLM and Codex.

## 3. Current state

- The [plan](https://github.com/popcre/ai-devops/blob/main/plan_knowledge-normal-use.md) is rewritten and is the execution contract. This session changed prose only.
- Another session (Claude chat 6fb9f9c3) had already merged most repairs in [#3856](https://github.com/popcre/ai-devops/pull/3856), [#3858](https://github.com/popcre/ai-devops/pull/3858) and [#3859](https://github.com/popcre/ai-devops/pull/3859). It was still running when this was written.
- Steps 1 to 7 of the plan are open. Nothing in them has been coded.
- Claude passed 10 of 12 trial cells; Codex has run none ([matrix](https://github.com/popcre/ai-devops/blob/main/evals/bakeoffs/repo-knowledge/normal-use.md)).

## 4. What did not work

- Simulating a GitHub outage with a Git `insteadOf` rewrite. It changes the repository's identity, so the hook stays silent for a different reason. Use the proxy method in plan section 3.
- Suspecting that Codex loses instructions because of its size warning. It quoted the last line of both files in two repositories.
- Reproducing the December 21 Codex launch failure. Codex ran normally in read and write mode.
- Messaging the session that owns the code. Its inbox held the message, so coordination goes through the issue.

## 5. Findings

Plan sections 5 and 6 hold them with their measurements. The two that matter most: a failed lookup is worded as "no match" and is never retried, and about half of each lookup is spent reading Shared DB rulings one file at a time.

## 6. Exact next steps

1. Read [#3625](https://github.com/popcre/ai-devops/issues/3625) for a session already holding a step, then claim yours. You'll know it worked when your claim is the latest one there.
2. Run plan Steps 1 to 4 as one pull request. You'll know it worked when each step's own check passes.
3. Run plan Steps 5 to 7. You'll know it worked when all 24 cells and the controls pass.

## 7. Constraints

Never block a prompt, bypass Codex hook trust, serve an unverified source, or change a pass rule after seeing a result. Plan sections 8 and 11 have the rest.

## 8. Access and environment

GitHub as `u2giants` and the existing Claude and Codex sign-ins. No new credential and no production login. Plan section 12.

## 9. Risks

Looking up again on later tasks may add noise; Step 7 has a control for it. The Codex half cannot finish until the hook is approved.
