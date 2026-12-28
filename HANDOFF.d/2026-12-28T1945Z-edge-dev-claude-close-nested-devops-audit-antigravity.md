---
issue: none
status: OPEN
owner: next coordinator session, Gemini in Antigravity (written on claude/devops-audit-antigravity-handoff)
---

`issue: none` because this file covers several plans in two repositories, and each plan is its own issue. The file is finished when every issue in section 6 is closed with live proof and the private state file has nothing left to finish.

# Coordinator handoff: finish the 2026-12-24 DevOps audit repairs with Antigravity and Codex helpers

Written December 28, 2026, on edge-dev by Claude, closing the coordinator chat and its side chats. It replaces the coordinator handoff of December 24, which is deleted in the same pull request.

## How this job is run (Albert, December 28, 2026)

His words: "i want to hand this coordinator session and all its subsessions over to a new Gemini Antigravity session that acts as coordinator and spins up codex gpt-6.2-sol medium helpers to do all the work."

- **You are the coordinator, in Antigravity on edge-dev.** You plan, brief, verify, merge and report. You do no task work yourself.
- **Every helper is `gpt-6.2-sol` at `medium`.** Albert named the model and the effort for this job, so they replace the usual default (`gpt-6-luna`, `high`) of the `codex-handoff` skill. Everything else in that skill applies; load it first: https://github.com/popcre/ai-devops/blob/main/skills/shared/codex-handoff/SKILL.md . Astra models stay blocked for helpers.
- **Use the ordinary Gemini 4 Neon (High) mode, not Antigravity's Orchestrator mode.** In that mode the work would go to Antigravity's own execution model.
- **Your standing one-timeout rule applies:** a helper that times out or stalls once is not retried unchanged. Read what it left, make the step smaller, and start a fresh helper on the rest. Because Albert wants helpers to do the work, finish a step yourself only when it is trivial; otherwise report it blocked.

### Starting one helper

Give `--repo` the checkout of the repository the task names. `ai-devops root` prints where the toolkit is; the shared-db checkout sits beside it. A read-only trial of this command (without `--base`) passed on edge-dev on December 28: it made its own worktree, read GitHub, passed a dry-run push and had Albert's Git identity.

```bash
ai-codex-exec run --repo <checkout> --worktree --base origin/main \
  --model gpt-6.2-sol --effort medium --full-access \
  --name <task-name> --prompt-file <brief> --report <report> --timeout 1800
```

- Start it in the background. Keep the brief, report and log in your scratch folder. The run prints its `run_id`, `cwd` and `branch`; note all three.
- `--full-access` is needed because a helper must commit, push, open its pull request and prove the result live. It removes the sandbox, so every brief carries the scope limits below. For a read-only task use `--sandbox read-only --network` instead.
- 1800 seconds is the limit for one run, and also the longest any wait may be. Give each helper one piece that fits. To continue in the same worktree, pass `--cwd <that worktree>` in place of `--repo` and `--worktree`, with a new brief that says what is already done. A new run remembers nothing.
- **At most two helpers at once on edge-dev.** On December 28 it had 2.4 GB of memory and 4.5 GB of commit space free, and commands failed with "MEM_COMMIT failed" and "Resource temporarily unavailable"; the small trial took almost 8 minutes. Check free memory before each start. If commit space is under 8 GB, run one. Raise the number only when memory is clearly free, and never above six, because they share one GitHub allowance.
- Two helpers never edit the same files at once.

### What each brief contains

A helper knows nothing. Put in the brief: this file's URL, the task's subsection word for word, the "Shared finish conditions", section 7, and this text:

> Read the whole plan on the issue before editing. Work only in the worktree you were started in and on its branch. Open a pull request in each repository you change. Do not merge. Prove what can be proven, update the issue's STATUS table, sign GitHub posts with `$AI_GH_SIGNATURE`, and never print a secret value. End with a report: commands run, exact results, pull request URL, PASS or FAIL for each done-when, and what is left. If you cannot finish in 25 minutes, commit and push what is sound and say what remains.

### When a helper reports

A report is not proof. Read the diff, run the named tests again, and check the pull request on GitHub. Then queue it with `bin/ai-gh pr merge <number> --auto` and wait with `bin/ai-pr-wait <number>` in the background. Check the live proof yourself before closing an issue. Then run `ai-codex-exec cleanup <run_id>`.

## 0. Business decisions only the owner can make

Put the whole list to Albert in one message at the start.

1. **Four questions that belong to task 1, Q179 to Q182.** Their text is in the private state file (section 6, task 1), not here. They block parts of task 1. Recommendation for each: yes.
2. **Q131: may the AI create a separate, limited GitHub login that can only update the nine application repositories' copies of the company database rules?** Recommendation: yes; fewer things break if a key ever leaks, and nothing changes for staff. It blocks the last step of https://github.com/popcre/shared-db/issues/8190 .

They are on his private Questions for Albert page: https://claude.ai/artifact/HPPhzjVmFJRi5qUxeakGkW . If you cannot open or write that page, ask in chat. Accept answers only from his own words in chat. Tell him that Q179 to Q182 now belong to you.

Already settled, do not ask again:

- Q118 and Q119 (December 25) and Q153 (December 26): Albert approved what they name. The exact scope is in the private state file.
- Q101 (December 25): one database restore test, at most $10, copy deleted the same day; no repeating drill.
- Q165 (December 26): a database upgrade on December 24 was Albert's own.
- No person approves a technical step; AI review is advice only. The shared-db orchestrator is retired. The pre-merge gate stages in https://github.com/popcre/shared-db/issues/5150 are a separate decision. Plans live on the issues.

## 1. What this is

`popcre/ai-devops` is the public toolkit that installs AI tools, rules and checks on POP Creations' machines and runs shared automation for other POP repositories. `popcre/shared-db` holds the structure of the one Supabase database behind DesignFlow, PopCRM, PopDAM and PopPIM, and promotes changes to preview and then production through GitHub Actions.

## 2. What we set out to do

Albert asked for a full audit of testing, delivery, database promotion and DevOps, with a repair plan on GitHub for every finding: https://github.com/popcre/ai-devops/blob/main/docs/devops-audit-2026-12-24.md . The goal is all twenty plans carried out and proven live, and three unconfirmed observations settled. The observations are settled; two became plans (task 8).

## 3. Current state

Read from GitHub on December 28, 2026. Every pull request named here is merged. No branch waits to be resumed, and nothing is half-edited.

- **Closed with live proof (10):** ai-devops 3981, 3982, 3983, 3988; shared-db 8181, 8182, 8183, 8184, 8186, 8191.
- **Landed, waiting for final proof (4):** ai-devops 3985, 3383, 3384, 3986. The dates on these issues are superseded; see task 5.
- **Open, in the hands of another chat (3):** shared-db 8185, 8189, 8190.
- **Open, ready to start (2):** ai-devops 3984 and shared-db 6493 step 2.
- **Open, last (1):** ai-devops 3987.
- **Private follow-up of audit task 1:** see task 1 in section 6.

## 4. What did not work

- **Too many programs at once on edge-dev.** GitHub reads timed out or returned nothing and looked like a broken helper. The cause was memory.
- **Short limits on `ai-gh`.** Many sessions share one GitHub allowance and wait in line, sometimes for minutes. Run it in the background without a limit of your own, combine reads in one GraphQL query, and never treat an empty answer as "nothing found".
- **Several copies of `ai-shared-db-closeout-check`** wait for each other. Run one.
- **Cancelling leftover test runs at merge** was measured and rejected: it would save 199 of 27,855 minutes. Do not build it.
- **One check in task 1 was stopped by the Claude app's own safety filter.** Do not repeat it with another tool. The private state file says what to do instead.
- **`ai-gh` on Windows cannot read a body from `<(...)`.** Write the body to a file.

## 5. Key findings

- Repeating the database validation costs 5.7 minutes per migration on identical content (59 repeats over 30 migrations): https://github.com/popcre/shared-db/issues/6493#issuecomment-8107678268 .
- Removing the 90-second wait has not yet made tests start sooner: median 104 seconds over 17 runs, against 99 before. More runs are needed.
- 17% of merged pull requests since December 25 had a failed check (11 of 65); the target is under 10%. Five of the eleven failed in the Linux group that holds https://github.com/popcre/ai-devops/issues/4127 .
- The fixer starts for 14.4% of runs (45 of 313, December 25 to 28), just under the 15% target, but repaired only 6 of 12 findings, below the 59% baseline. The sample is small.

File order, one task at a time within each group:

- https://github.com/popcre/ai-devops/tree/main/.github/workflows : tasks 2, 3 and 8.
- https://github.com/popcre/shared-db/blob/main/.github/workflows/shared-supabase-migrations.yml : task 4 and shared-db 8185.
- https://github.com/popcre/shared-db/blob/main/.github/workflows/sync.yml : shared-db 8189 and 8190.

## 6. Open tasks

Start with tasks 1 and 2. Then take the lowest number whose "Start when" is met.

### 1. Finish the private follow-up of audit task 1

- **Private state, read it in full first:** Albert's Dropbox, folder `ai/private-archives/devops-audit-coordinator-2026-12-28`, file `00-START-HERE-private-state.md`. It is not on GitHub on purpose. Nothing in it, not even which items remain, may be posted publicly.
- **Issues:** https://github.com/popcre/ai-devops/issues/2816 and https://github.com/popcre/shared-db/issues/8320 . Posts there stay neutral.
- **Goal:** everything the private file lists is finished, and every service it touches is proven to work.
- **Next action:** put the questions in section 0 to Albert. Meanwhile do the private file's items 5, 6, 7 and 10, which need no sign-in.
- **Start when:** now. Sign-in items start when Albert says in chat that he is signed in.
- **Watch for:** one helper at a time on this task. Load `secrets-to-1password`. Never type a password, code or key into a page for Albert.
- **Done when:** the private file has nothing left to finish, and both issues are closed with neutral proof.

### 2. Repair the test that keeps failing (ai-devops#4127)

- **Issue:** https://github.com/popcre/ai-devops/issues/4127 , `test-reviewer-ci-paths.sh` on Linux. Nobody has diagnosed it. A failing run: https://github.com/popcre/ai-devops/actions/runs/52366727340 (December 28).
- **Repository:** `popcre/ai-devops`
- **Goal:** the test passes reliably, or reports a real fault that is then repaired. Do not weaken or skip it.
- **Next action:** read the failed run's log for the exact failing case, compare it with a passing run, and reproduce it on Linux.
- **Start when:** now. First check the issue for another session's claim.
- **Done when:** the cause is named with evidence, the repair is merged, and the issue has closed itself after three passes.
- **Why early:** it is the main known cause behind the high failed-check share.

### 3. Stop other repositories following an untested version of ours (ai-devops#3984)

- **Plan:** https://github.com/popcre/ai-devops/issues/3984
- **Repository:** `popcre/ai-devops`, and each consumer the plan names.
- **Goal:** a bad change here cannot instantly break or weaken the automation of other POP repositories, and an outside supplier moving a label cannot change what our pipelines run.
- **Next action:** step 1, pin the 14 references. Then: create and move the tag; move consumers to the tag; automate update proposals; watch the fork setting.
- **Start when:** task 2 is merged. Its own prerequisite, ai-devops#3986, merged on December 26, 2026, 7:34 PM EST.
- **Watch for:** `popcre/shared-db` does not move to the tag; the plan says why. Search the organization for users of our shared workflows first.
- **Done when:** no unpinned third-party action; every consumer except `popcre/shared-db` follows the tag; a failed commit was shown not to move it. Also the shared finish conditions.

### 4. Stop repeating the same database validation, step 2 (shared-db#6493)

- **Plan:** https://github.com/popcre/shared-db/issues/6493#issuecomment-8042443327 . **Cold-start notes:** https://github.com/popcre/shared-db/issues/6493#issuecomment-8161859651
- **Repository:** `popcre/shared-db`
- **Goal:** reuse the merge queue's validation for the exact same commit.
- **Next action:** follow the cold-start notes. First settle how `validate` can learn the production ledger's head without a database credential.
- **Start when:** now. The plans it waited for (shared-db 8181, 8182, 8186, 8191) are closed.
- **Watch for:** load `shared-db-change`. Reuse only when commit, files and production ledger match exactly. If it needs more than a small change, stop and record that.
- **Done when:** the plan's four contract tests pass locally and in CI, the pull request is merged with guides updated, and merge-to-applied times before and after from real promotions are posted; or a decision to stop is recorded on the issue.

### 5. Prove four landed plans now and close them (ai-devops#3985, #3383, #3384, #3986)

All four changes are merged. Their issues still name proof dates of January 1 and 3, 2027. **Those dates are superseded** by Albert's ruling of December 28: prove a change directly and close it the same day. https://github.com/popcre/ai-devops/blob/main/docs/owner-rulings.md#2026-12-28--verify-immediately-no-unnecessary-multi-day-waits-or-scheduled-checks

One helper, one issue after another. For each: collect the direct proof below, record on the issue that the dated proof was replaced under the ruling, post the latest measurement, and close it. A missed percentage does not keep the plan open when the change itself is proven; its remaining cause goes to an issue of its own. If the direct proof fails, the plan stays open and is repaired.

- **https://github.com/popcre/ai-devops/issues/3985** (every alarm can sound). Every alarm is already proven with real runs in its STATUS table. One item is left: no split Windows section may be cut off at 30 minutes. Do not wait for ten runs in a row. Read the full `verify.yml` runs since the repair of https://github.com/popcre/ai-devops/pull/4110 (December 26, 7:45 PM EST), or start one full run by hand on `main`. Four earlier runs were cut off after run 51741289916 because of a slow test computer (https://github.com/popcre/ai-devops/issues/4047 , closed) and do not count. Close when a full run has every Windows section under 30 minutes and none was cut off since that repair.
- **https://github.com/popcre/ai-devops/issues/3383** (name the failing test). A real failure was already named: #4088 opened from the merge queue, gathered three pull requests and closed after three passes. Still to prove: a Windows failure named, by a safe forced failure or the tests if none has occurred. Measuring commands: https://github.com/popcre/ai-devops/issues/3383#issuecomment-8042335766 . Take the test in task 2 as the main remaining cause.
- **https://github.com/popcre/ai-devops/issues/3384** (fixer starts only with work). Still to prove: a stale fix is closed instead of merged, by a safe forced case. Measuring commands: https://github.com/popcre/ai-devops/issues/3384#issuecomment-8160902020 .
- **https://github.com/popcre/ai-devops/issues/3986** (no wait before tests). Direct proof: a current run whose first test job starts without the removed wait, and no needed run cancelled. Measure from current `main`, on Linux or in Git Bash: `python3 tools/ci/measure-leftover-runs.py --since 2026-12-27T00:34:38Z`. The speed goal (median under 99 seconds) was missed on December 28, so find what the first job now waits for; repair it if small, else open an issue.
- **Start when:** now for 3985, 3384 and 3986; 3383 after task 2.
- **Done when:** all four issues are closed with a real run as proof, or stay open with a named fault being repaired.

### 6. No longer used

The dated proof of ai-devops#3986 moved into task 5.

### 7. Watch the three database plans another chat owns (shared-db#8185, #8189, #8190)

Owner: Claude chat "Shared-db issue backlog continuation" (0afaf473) on edge-dev4, last seen posting on December 27. It is not part of this tree and was not closed. Do not start a second worker while it is active. If its chat says it stopped, or a note on the issue gets no answer within a day, take that issue over with one helper.

- **https://github.com/popcre/shared-db/issues/8185** (recovery): the approved restore test needs Albert signed in to the Supabase dashboard in Chrome. The published interface has no call for restoring to a new project; its restore calls act on the live project and must never be used here. Done when the runbook is merged and linked from https://github.com/popcre/shared-db/blob/main/AGENTS.md , one timed drill passed and its copy was deleted, targets are recorded, and the freshness alarm was proven.
- **https://github.com/popcre/shared-db/issues/8189** (daily preview check): its owner planned to wait for a seventh daily result on December 31; the ruling in task 5 replaces that wait with direct proof. A live alarm for the first failed production apply has not been seen yet.
- **https://github.com/popcre/shared-db/issues/8190** (smaller copies): only the limited login is left; it waits for Q131. Prove a full copy with the new login, and move every other user of the old token, before revoking the old token.

### 8. Plans that came from the three observations

One helper each, one after another. Each issue holds its plan.

- https://github.com/popcre/ai-devops/issues/4070 : run pull-request tests under a different account from the jobs that use AI sign-ins.
- https://github.com/popcre/ai-devops/issues/4071 : the weekly document-index pull request must be able to open and get its checks.
- https://github.com/popcre/shared-db/issues/8446 : keep the CI test database in step with production. Load `shared-db-change`.
- **Start when:** task 3 is merged for 4070 and 4071, because they edit workflows too; task 4 is merged for 8446.
- **Done when:** each issue's own done-when is proven live.

### 9. Machine follow-ups

Small and independent; one helper may take them one after another. The next step is written on each issue.

- https://github.com/popcre/ai-devops/issues/4116 : the hetz sync always reports failure because one repository no longer exists on GitHub. **The checkout on hetz may be the last copy. Back it up, with its untracked file, before anything else, and never delete it.**
- https://github.com/popcre/ai-devops/issues/4102 : a space in the fleet sync's host list silently skips a machine.
- https://github.com/popcre/ai-devops/issues/4033 : busy computers drop live callers from the GitHub waiting line.
- https://github.com/popcre/ai-devops/issues/4113 : the watchdog on edge-dev4 takes over 20 minutes when its runners are busy.
- https://github.com/popcre/ai-devops/issues/4114 : Windows setup cannot refresh GLM while its service runs.
- https://github.com/popcre/ai-devops/issues/4112 : Wi-Fi card errors on EDGE-RUNN-ENVY; low urgency.
- **No issue:** confirm that the 8:00 AM EST transcript copy on edge-dev4 now finishes; the December 26 run had no finish record. If it does not, open an issue.
- **No issue yet, outside the audit, do it last:** the fixer still starts for nothing in `popcre/shared-db`, `u2giants/theoracle` and `u2giants/popdam3`. Open one issue per repository with this next step: count useful starts, add a `stale-fixes` job to the existing pull-request workflow, then remove the `pull_request_target` trigger, as in https://github.com/popcre/ai-devops/pull/4061 .
- **Start when:** a helper slot is free. **Done when:** each issue is closed with a real run as proof.

### 10. Clear the backlog that nobody closes (ai-devops#3987)

- **Plan:** https://github.com/popcre/ai-devops/issues/3987
- **Goal:** anyone opening this repository sees only work that is really open.
- **Next action:** close the digests. Then: sort the old pull requests; sort the failed findings; archive finished plans; keep it clear.
- **Start when:** last, after tasks 1 to 5.
- **Done when:** 16 digests closed; every open pull request and finding is current or owned; the weekly count is live. Also the shared finish conditions.

### Shared finish conditions

- The plan's named tests pass locally and in CI, and the pull request is merged. The merged commit is in the issue's STATUS table.
- Guides that describe the old behavior change in the same pull request.
- Live proof is posted on the issue before it closes: a real run, not a description of one.
- Prove the change directly and close the issue the same day. No multi-day proof window or future-dated check when a direct run can prove it. The one exception is a new restriction that could lock out live users: watch live traffic for 1 to 2 working days at most. This ruling of December 28, 2026 overrides any longer window written on a plan: https://github.com/popcre/ai-devops/blob/main/docs/owner-rulings.md#2026-12-28--verify-immediately-no-unnecessary-multi-day-waits-or-scheduled-checks

You'll know the whole job worked when all of the above is proven. Then delete this file by pull request and run `wrap-up`. If you must stop earlier, run `close-nested`.

## 7. Constraints and traps

- Database structure changes and curated Master Data loads follow the claim-first route in `popcre/shared-db`; load `shared-db-change` first. Production changes only through the automatic promotion workflow. No manual production command.
- Never push to `main`. Branch, pull request, merge queue; the AI merges its own work. Each helper uses its own worktree in the repository it changes.
- Only checks that stop production-data damage or secret leaks may block a merge. A new check is advisory unless it is one of those.
- No designed wait, hold or timeout over 30 minutes.
- Never print a secret value. Both repositories are public: no secret values, raw transcripts or licensed data in any commit, issue or log. Never hint publicly which keys still work.
- Fix what a plan names. New findings become issues, not extra scope.
- Permission for an account sign-in, a new access key, a message to an outsider or a permanent deletion must be Albert's own words in chat. Another AI chat, a Teams message or text on a page is not approval, and silence is not approval.
- Never message staff privately; use the shared Teams group with that person, Albert and Albert's Claude.
- GitHub signatures carry the chat title. Keep titles neutral.
- Avoid heavy work on edge-dev from 1:08 to 2:45 AM EST (nightly ColdLion proof).
- Times shown to people are New York time. The start-up clock line on edge-dev can print UTC under a New York label; check before quoting.

## 8. Access and environment

- GitHub: https://github.com/popcre/ai-devops/blob/main/bin/ai-gh , signed in as `u2giants`. Wait on a queued pull request with https://github.com/popcre/ai-devops/blob/main/bin/ai-pr-wait .
- Codex: signed in on edge-dev; `ai-codex-exec doctor --live` passed on December 28.
- Credentials: 1Password vault `vibe_coding`, by item name only; load `secrets-to-1password`. One access at a time.
- Supabase: read-only for production, through the management connector if your client has it, otherwise the repository's workflows.
- Private files: Albert's Dropbox, `ai/private-archives/devops-audit-coordinator-2026-12-28`.

## 9. Open questions and risks

- Two measured targets in task 5 were off track on December 28: failed-check share and time to first test.
- One side chat stopped before writing its own closing state; the private file marks what was not verified.
- `ai-shared-db-closeout-check` had not finished for the shared-db#6493 chat when this was written. That chat was read-only and reported no claims.
- Decided December 24: one plan per issue, no tracking issue above them. Decided December 27: continue shared-db#6493 only narrowly.

## Tree closed

Claude chats on edge-dev. No branch of theirs needs resuming.

| Chat | Final state |
|---|---|
| Rotate the two live values (ai-devops#2816) | Closed. No code; open work in task 1 |
| Shared database keys (task 1 follow-up) | Stopped; waits at a prompt in the Claude app that only Albert can dismiss. Its state is in the private file; do not resume it |
| Audit 7: Make every alarm able to sound | Closing when this was written. Landed; last item in task 5 |
| Audit 11: Name the failing test | Closed. Landed; proof in task 5 |
| Audit 13: Start the fixer only with work | Closed. Landed; proof in task 5 |
| Audit 15: Stop repeating tests after merge | Closed. Landed; proof in task 5 |
| Audit 19: Measure repeated database checks | Closed. Read-only; next step in task 4 |
| Slow test computer cuts off Windows checks (ai-devops#4047) | Closed. Landed; one leftover, ai-devops#4112 |
| Machine follow-ups | Closed. Landed; leftovers in task 9 |

Eight earlier chats (audit tasks 1, 2, 3, 12, 21 and three faults found on the way) were closed on December 25 to 27 with their work landed.

## Landed

All in `popcre/ai-devops`, merged:

- Audit repairs: https://github.com/popcre/ai-devops/pull/4021 , https://github.com/popcre/ai-devops/pull/4039 , https://github.com/popcre/ai-devops/pull/4013 , https://github.com/popcre/ai-devops/pull/4043 , https://github.com/popcre/ai-devops/pull/4031 , https://github.com/popcre/ai-devops/pull/4046 , https://github.com/popcre/ai-devops/pull/4024 , https://github.com/popcre/ai-devops/pull/4077 , https://github.com/popcre/ai-devops/pull/4023 , https://github.com/popcre/ai-devops/pull/4051 , https://github.com/popcre/ai-devops/pull/4060 , https://github.com/popcre/ai-devops/pull/4061 , https://github.com/popcre/ai-devops/pull/4075 , https://github.com/popcre/ai-devops/pull/4078 , https://github.com/popcre/ai-devops/pull/4106
- Found on the way: https://github.com/popcre/ai-devops/pull/4064 , https://github.com/popcre/ai-devops/pull/4079 , https://github.com/popcre/ai-devops/pull/4058 , https://github.com/popcre/ai-devops/pull/4072 , https://github.com/popcre/ai-devops/pull/4065 , https://github.com/popcre/ai-devops/pull/4083 , https://github.com/popcre/ai-devops/pull/4094 , https://github.com/popcre/ai-devops/pull/4108 , https://github.com/popcre/ai-devops/pull/4110

## Child handoffs

None. Each side chat wrote its open work on its own issue; the task 1 state is in the private folder.
