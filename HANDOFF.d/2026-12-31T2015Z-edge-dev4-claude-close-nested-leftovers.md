---
issue: 4304
status: OPEN
owner: next coordinator session (written on claude/close-nested-leftovers)
---

`issue: 4304` because it is the only task left that a new session can start now. Tasks 2 and 3 below wait for outside events and are tracked on their own issues.

# Coordinator handoff: what is left of the ScaleDown leftovers (December 31, 2026)

Written December 31, 2026, about 3:15 PM EST on edge-dev4 by Claude. It replaces [the coordinator handoff of December 30](https://github.com/popcre/ai-devops/blob/5ec8c23f/HANDOFF.d/2026-12-31T0325Z-edge-dev4-claude-close-nested-scaledown-bulk.md), whose five tasks were started, checked and closed or carried over here.

**This repository is public.** Task 2 is private: read its details only in its two private issues, and never describe it in a public issue, pull request, commit or handoff.

## 0. Business decisions only the owner can make

None. One hand step waits for Albert: private issue 24 (task 2) names two folders on edge-dev4 that only a person may delete, because the Claude app refuses it. He already said yes and was told in chat on December 31.

Already settled, do not ask again:

- December 29 and 30: storage goes on D: on every computer that has one. About 916: "D: always stays plugged in."
- December 31: question 234 is answered. The answer is in private issue 24.
- Question 211 is answered in the private issues.

## 1. What this is

POP Creations designs licensed home goods and runs its own software. This repository, popcre/ai-devops, holds the tools and rules for the AI sessions that do the work. 916, edge-dev and edge-dev4 are Albert's Windows computers.

## 2. What we set out to do

Finish the five tasks left by the ScaleDown bulk work, with one nested session for each.

## 3. Current state

### Tree closed

All sessions ran on edge-dev4. When checked at about 3:15 PM EST, every commit was on GitHub and every folder was clean.

| Session | Final state |
|---|---|
| Task 1: two GitHub support tickets | Its part is done; waiting, see task 2 below |
| Task 2: PDF answer loader | Finished, live in production |
| Task 3: 1Password scripts | Live in production; one box waits, see task 3 below |
| Task 4: storage on 916 and edge-dev | edge-dev finished; 916 is task 1 below |
| Task 5: 16 rulings into the guides | Finished |
| Repair failing back-merge in designflow-tracking | Finished |

### Landed (checked on GitHub)

- PDF loader: [shared-db 8796](https://github.com/popcre/shared-db/pull/8796) and [8807](https://github.com/popcre/shared-db/pull/8807). Issue [8684](https://github.com/popcre/shared-db/issues/8684) is closed. A later load needs a new run name.
- 1Password scripts: [designflow-tracking 552](https://github.com/popcre/designflow-tracking/pull/552) and [553](https://github.com/popcre/designflow-tracking/pull/553).
- Rulings: [ai-devops 4311](https://github.com/popcre/ai-devops/pull/4311) and [shared-db 8800](https://github.com/popcre/shared-db/pull/8800). Issues [4305](https://github.com/popcre/ai-devops/issues/4305) and [4252](https://github.com/popcre/ai-devops/issues/4252) are closed.
- Storage review: [ai-devops 4312](https://github.com/popcre/ai-devops/pull/4312).
- Back-merge: [designflow-tracking 302](https://github.com/popcre/designflow-tracking/pull/302). `develop` is no longer behind `main`.

### Owned by someone else: do not start

**Customs names**, under [issue 194](https://github.com/popcre/designflow-item-master/issues/194), [issue 564](https://github.com/popcre/designflow-item-master/issues/564) and [the rework plan](https://github.com/popcre/designflow-item-master/blob/sandbox-albert/plan_core-product-type-embellishment-rework.md). The Antigravity chat "Core Product Type Redesign Strategy" on edge-dev took it on December 28. Whether that chat is still active was not checked. The Core Product Type spreadsheet is stopped and must never be sent.

## 4. What did not work

- **Starting a session on 916 from edge-dev4.** The app offers no such place, and the storage settings exist only on 916's screen.
- **Deleting the two folders of private issue 24 from a session.** The app's safety check refuses it even with the owner's yes. Do not work around it.
- **Treating a waiting shared-db change as stuck.** Changes go to production one at a time, older ones first, so a merged change can wait more than an hour.

## 5. Findings

- On 916, one GoodSync job is far out of sync, and the old Google Drive folder may be the only copy. Details are in the 916 handoff under task 1.
- To undo the PDF load of December 30, see [docs/SCHEMA.md](https://github.com/u2giants/popdam3/blob/main/docs/SCHEMA.md) of popdam3.

## 6. Open tasks

### Task 1. Move three storage folders to D: on 916

- **Goal:** Dropbox, GoodSync and the old Google Drive folder on 916 are on D:.
- **State:** nothing was moved. D: has room for all three.
- **Next action:** in a Claude chat on 916 itself, carry out section 6 of [the 916 handoff](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-31T1740Z-edge-dev4-claude-916-storage-to-d.md). Albert was given a prompt for this chat on December 31, so first check issue 4304 for signs that it has started.
- **Done when:** all three programs report up to date with their folders on D:, and [issue 4304](https://github.com/popcre/ai-devops/issues/4304) is closed with the proof.
- **Start from:** no code change is expected. **Computer:** 916 only.

### Task 2. Two GitHub support tickets (private)

- **State:** GitHub had not answered at 12:22 PM EST on December 31.
- **Next action:** when GitHub answers, follow the two private issues, [licensor-source-data 250](https://github.com/u2giants/licensor-source-data/issues/250) and [ai-devops-private-config 24](https://github.com/u2giants/ai-devops-private-config/issues/24). Do not keep a session open only to wait.
- **Done when:** every checkbox in both is proved and both are closed.

### Task 3. First real sandbox-login rotation

- **State:** the new scripts are live, but their password-changing half has never run.
- **Next action:** none until a rotation is really needed. Never rotate only to test. Then follow the last comment on [issue 4254](https://github.com/popcre/ai-devops/issues/4254).
- **Done when:** that rotation succeeds, the sandbox login works and the issue is closed.

## 7. Constraints

- Read [AGENTS.md](https://github.com/popcre/ai-devops/blob/main/AGENTS.md) first. Work in your own worktree and ship by pull request.
- Before pushing from an old working folder of any POP project, read private issue licensor-source-data 250. Never switch off a push guard.
- Property names stay out of public projects (shared-db ruling 6.51).
- Never move a synced folder by hand; use the program's own setting.

## 8. Access

GitHub works as `u2giants`. The 1Password vault `vibe_coding` holds credentials only. GitHub's support page needs a sign-in as `u2giants` in Chrome.

## 9. Risks

- No date is known for GitHub's answers.
- The customs work may have stalled if its Antigravity chat is closed. If issue 194 shows no activity in the first week of January, say so on that issue and tell the chat that coordinates Carlos's and Marcel's work.

## Child handoffs

- [916 storage](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-31T1740Z-edge-dev4-claude-916-storage-to-d.md)
- [1Password scripts for DesignFlow](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-30T1635Z-edge-dev4-claude-op-one-vault-designflow.md)
- [GitHub ticket follow-up](https://github.com/u2giants/licensor-source-data/blob/main/HANDOFF.d/2026-12-31T0310Z-edge-dev4-claude-github-ticket-followup.md) (private)
