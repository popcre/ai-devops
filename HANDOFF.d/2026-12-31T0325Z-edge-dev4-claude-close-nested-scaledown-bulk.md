---
issue: none
status: OPEN
owner: next coordinator session (written on docs/close-nested-scaledown)
---

`issue: none` because this file covers five tasks, and each task has its own issue. The file is finished when every issue in "Open tasks" is closed with live proof. Whoever closes the last one deletes this file.

# Coordinator handoff: leftovers of the ScaleDown bulk work (December 30, 2026)

Written December 30, 2026, about 10:25 PM EST on edge-dev4 by Claude, closing the coordinator chat "Scaledown bulk processing ideas" and its nested sessions.

**This repository is public.** Task 1 is private: read its details only in its two private issues, and never describe it in a public issue, pull request, commit or handoff.

## 0. Business decisions only the owner can make

One question is open. It does not stop any task from starting:

- **Question 234** in Albert's private inbox, "Questions for Albert": may a temporary working copy on edge-dev4 be deleted? Recommendation: yes. It blocks only the last checkbox of task 1.

Question 159 in the same inbox (send a spreadsheet of Core Product Types) is out of date. That list is stopped and must never be sent ([statement of December 30](https://github.com/popcre/designflow-item-master/issues/564)). Albert was told to ignore it. An earlier try to update that entry was refused by a safety hook, so leave it alone.

**Already settled, do not ask again:**

- December 25: answers from ScaleDown count only at a confidence of about 86% or more.
- December 29 and 30: storage goes on D:, on every computer that has one. About 916: "D: always stays plugged in."
- December 30: load the PDF answers into PopDAM and PopSG. Done.
- December 30: question 211 is answered. The answer is in the private issues of task 1. Do not raise it again.
- December 30: every question to Albert goes through "Questions for Albert", with full background.

## 1. What this is

POP Creations designs licensed home goods. It runs its own software on one shared database: DesignFlow (products), PopDAM and PopSG (artwork and style guides), PopCRM (customers) and Oracle (company knowledge). This repository, popcre/ai-devops, holds the tools and rules for the AI sessions that do the work.

ScaleDown is an AI service for sorting and summarizing text. It is free until December 31, 2026.

## 2. What we set out to do

Albert asked for bulk jobs across all projects and data while ScaleDown is free, with one nested session per topic. Work he approved along the way was added: 1Password access limited to one vault, taking licensed Property names out of public projects, and the storage rule.

## 3. Current state

### Tree closed

| Session | Final state | Branch and worktree |
|---|---|---|
| ScaleDown: sort all reviewer logs by cause | Finished, archived December 25 | No pull request |
| ScaleDown: mine all past AI chats | Finished, archived December 30 | Landed |
| Fix blank and wrongly titled chat-store sections (child of the row above) | Finished, archived December 30 | Landed |
| ScaleDown: label all style-guide PDFs | Finished; one follow-up, task 2 | Landed |
| 1Password: one vault only | Finished; one follow-up, task 3 | Landed |
| Move Property names out of public projects | Finished; one follow-up, task 1 | Landed |
| ScaleDown: customs search phrases for every item | Its build is live and switched off. It did not react to the closing message, so the coordinator checked it: worktree clean, no commits of its own, and no open database claim found under its session id | Landed |

### Landed (each checked as merged on December 30)

- PDF answers: [shared-db 8683](https://github.com/popcre/shared-db/pull/8683), [popdam3 2778](https://github.com/u2giants/popdam3/pull/2778). 17,837 answers were loaded into live PopDAM and PopSG. The coordinator confirmed 126 PopSG document types in the live database. The PopDAM numbers are the session's own report.
- One-vault 1Password access: [ai-devops 4209](https://github.com/popcre/ai-devops/pull/4209), [4249](https://github.com/popcre/ai-devops/pull/4249), [4303](https://github.com/popcre/ai-devops/pull/4303), [shared-db 8653](https://github.com/popcre/shared-db/pull/8653), [8659](https://github.com/popcre/shared-db/pull/8659), [designflow-tracking 530](https://github.com/popcre/designflow-tracking/pull/530) (sandbox only, see task 3).
- Property names (ruling 6.51): [ai-devops 4262](https://github.com/popcre/ai-devops/pull/4262), [4264](https://github.com/popcre/ai-devops/pull/4264), [shared-db 8743](https://github.com/popcre/shared-db/pull/8743), [8747](https://github.com/popcre/shared-db/pull/8747), [8759](https://github.com/popcre/shared-db/pull/8759).
- Chat store repairs: [ai-devops 4155](https://github.com/popcre/ai-devops/pull/4155), [4253](https://github.com/popcre/ai-devops/pull/4253). Owner rulings of December 29: [4207](https://github.com/popcre/ai-devops/pull/4207).

### Owned by someone else: do not start

**Customs names.** Phase 4 of [the rework plan](https://github.com/popcre/designflow-item-master/blob/sandbox-albert/plan_core-product-type-embellishment-rework.md) covers the rest: approval of the new Core Product Types by Marcel and Carlos, Sourcing's review of 166 customs links, the switch-on, the HTS test and clearing the old phrases. It runs under [issue 194](https://github.com/popcre/designflow-item-master/issues/194) and [issue 564](https://github.com/popcre/designflow-item-master/issues/564). The Antigravity chat "Core Product Type Redesign Strategy" on edge-dev took it on December 28. Whether that chat is still active was not checked. On December 30 both issues were open and both live switches were off.

## 4. What did not work

- **The automatic fixer on shared-db 8716.** Its migration version fell behind main, and one contract test fails. The branch cannot be merged as it is; carry its content over.
- **Shipping the 1Password scripts with [designflow-tracking 484](https://github.com/popcre/designflow-tracking/pull/484).** That pull request conflicts with `develop`. DesignFlow now ships through small release pull requests.
- **Reading the `dam` tables through the database's web interface.** That schema is not exposed there (error PGRST106). Use the public tables or a direct read-only query.
- **1Password references with brackets in the item title** do not resolve. Use the item's id in the reference.
- **Listing the Dropbox folder `ai/scaledown-pdf-2026-12`** hung for more than 30 seconds. Open the file you need by name.

## 5. Findings

- The two Blocking findings on the PDF loader do not touch what was loaded: of the 2,646 PopSG files it filled, 0 had a PDF replaced after its text was read.
- The load can be undone: with the service role, call `public.undo_pdf_answers('scaledown-pdf-2026-12')` until it returns 0. This was proved on 100 files, not on the whole load. It is described in [docs/SCHEMA.md](https://github.com/u2giants/popdam3/blob/main/docs/SCHEMA.md) of popdam3.
- Moving a synced folder by hand, or replacing it with a link, can look like a deletion to the sync program. Use the program's own setting.

## 6. Open tasks

No task needs another one's result, so all five can start at once. The two GitHub support tickets are one task because the same person answers them on the same page. The small [issue 4252](https://github.com/popcre/ai-devops/issues/4252) is part of task 5 because both change guides in this repository.

### Task 1. Follow up two GitHub support tickets (private)

- **Goal:** both tickets are answered and their results are proved.
- **State:** both were submitted on December 30 and are open. At about 10:05 PM EST the results were not there yet.
- **Next action:** read both private issues in full. Then read the replies on GitHub's support page, signed in as `u2giants`. If a sign-in is needed, Albert does it in Chrome with 1Password. If GitHub has not answered, write the date in the private issues, report `Waiting on — GitHub support`, and end the session.
- **Done when:** every checkbox in both issues is proved and both are closed.
- **Issues:** [licensor-source-data 250](https://github.com/u2giants/licensor-source-data/issues/250) and [ai-devops-private-config 24](https://github.com/u2giants/ai-devops-private-config/issues/24), both private.
- **Start from:** fresh from main in those two private repositories. **Computer:** edge-dev4.

### Task 2. Repair the PDF answer loader before anyone uses it again

- **Goal:** a later load cannot skip an outdated PopSG summary or give a replaced PDF the old file's type.
- **State:** the loader is live and its one load is finished. The fix, [shared-db 8716](https://github.com/popcre/shared-db/pull/8716), is open and fails two checks.
- **Next action:** load the `shared-db-change` skill, claim `public.load_pdf_answers` on issue 8684, take a new migration version, and carry over the function and tests of 8716. Read which contract test fails and why; nobody has yet. Merge, then close 8716.
- **Done when:** the replacement is merged and live in production, and issue 8684 is closed.
- **Issue:** [shared-db 8684](https://github.com/popcre/shared-db/issues/8684), closing note at the end. **Start from:** fresh from main.
- **Until then:** nobody runs a second PDF answer load.

### Task 3. Take two DesignFlow 1Password scripts to production

- **Goal:** `scripts/rotate_sandbox_login.sh` and `scripts/ops/overdue-scan-scheduler.sh` open 1Password only with the one-vault key everywhere.
- **State:** on `sandbox-albert` only. Neither `develop` nor `main` had it on December 30 at 10:02 PM EST.
- **Next action:** in popcre/designflow-tracking, make a release branch from `develop` with only the files of [pull request 530](https://github.com/popcre/designflow-tracking/pull/530). Merge it to `develop` under that repository's GATEKEEPER.md, then do the same for `main`.
- **Done when:** both scripts on `develop` and `main` contain "missing 1Password service-account key", and the next real sandbox-login rotation completes with the new script. The password-changing half has never run. Do not rotate only to test: when the scripts are live, leave that checkbox open on the issue and end the session.
- **Issue:** [ai-devops 4254](https://github.com/popcre/ai-devops/issues/4254). **Read first:** [its handoff](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-30T1635Z-edge-dev4-claude-op-one-vault-designflow.md). **Start from:** fresh from `develop`.

### Task 4. Finish the storage rule on 916 and edge-dev

- **Goal:** 916 keeps its synced storage on D:, and edge-dev's C: drive is free of old temporary files.
- **State:** nothing was moved on 916. Dropbox there is about 669 GB, GoodSync 479 GB and Google Drive 133 GB. edge-dev has about 46 GB of old temporary files on C: that nobody has reviewed.
- **Next action:** on 916's own screen, check that D: has room, then use Dropbox > Preferences > Sync > Move. Then do the other two programs, each with its own setting. On edge-dev, list the old temporary files and clear only what is proved to be left over.
- **Done when:** each program reports "up to date" with its folder on D:, and the edge-dev review is recorded on the issue.
- **Issue:** [ai-devops 4304](https://github.com/popcre/ai-devops/issues/4304). **Rule:** [owner rulings](https://github.com/popcre/ai-devops/blob/main/docs/owner-rulings.md), December 29, "D: drive is for storage, never for speed".
- **Start from:** no code change is expected. **Computers:** the first part needs a session on 916, because the settings are only on its screen.

### Task 5. Put 16 rulings into the shared guides

- **Goal:** rulings that sit in one application's documents reach every session.
- **State:** the list is ready and nothing has been copied yet.
- **Next action:** read section 2 of the private Dropbox report named in the issue. Check each ruling against Albert's own message and against the present guides. Then add company rules to `docs/business-rules/` in popcre/shared-db, and working rules for AI sessions to this repository. Add the missing sentence of [issue 4252](https://github.com/popcre/ai-devops/issues/4252) to [docs/deployment.md](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md).
- **Done when:** each of the 16 is marked on the issue as done, already covered or replaced, the changes are on main in both repositories, and issues 4305 and 4252 are closed.
- **Issue:** [ai-devops 4305](https://github.com/popcre/ai-devops/issues/4305). **Start from:** fresh from main in both repositories. Put no customer, licensor or staff details in public text.

## 7. Constraints

- Read [AGENTS.md](https://github.com/popcre/ai-devops/blob/main/AGENTS.md) first. Work in your own worktree and ship by pull request.
- Before pushing from an old working folder of any POP project, read the private issue licensor-source-data 250. Never switch off a push guard you find there.
- Property names stay out of public projects (shared-db ruling 6.51).
- Do not write loops that read pull requests or runs again and again. Run `ai-pr-wait` in the background.

## 8. Access

- GitHub works as `u2giants`. The 1Password vault `vibe_coding` holds credentials only; use protected references and never print values.
- Questions to Albert go to his private page "Questions for Albert". Number 234 was the highest on December 30 at 10:07 PM EST. Look up the highest again before adding one.

## 9. Risks

- Both support tickets depend on GitHub, and no date is known.
- The customs work may have stalled if its Antigravity chat is closed. If issue 194 shows no activity in the first week of January, say so on the issue and tell the chat that coordinates Carlos's and Marcel's work.

## Child handoffs

- [1Password scripts for DesignFlow](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-30T1635Z-edge-dev4-claude-op-one-vault-designflow.md)
- [GitHub ticket follow-up](https://github.com/u2giants/licensor-source-data/blob/main/HANDOFF.d/2026-12-31T0310Z-edge-dev4-claude-github-ticket-followup.md) (private)
- The PDF session left its note on [shared-db 8684](https://github.com/popcre/shared-db/issues/8684) instead of a file.
