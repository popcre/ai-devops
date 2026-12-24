---
issue: none
status: OPEN
owner: next coordinator session (written by claude/devops-audit-coordinator-handoff)
---

`issue: none` because this file covers twenty plans in two repositories and each plan is its own issue. The file is finished when all twenty are closed with live proof and task 21 is settled.

# Coordinator handoff: carry out the 2026-12-24 DevOps audit fixes

Written 2026-12-24, 3:02 PM EST on edge-dev by Claude. The next session is a coordinator: it starts one nested session per task below and does no task work itself.

## 0. Business decisions only the owner can make

Neither blocks the start.

1. **How much recent work may be lost if the database is destroyed, and how long may the applications be down?** Task 5 first measures what today's backups deliver. Recommendation: ask once, with those numbers, on the Questions for Albert page. Blocks only the recorded recovery targets.
2. **Cost of a temporary database copy for the recovery rehearsal.** Ask only if task 5 step 1 shows the present Supabase plan does not cover it. Recommendation: yes, for the few hours it exists. Blocks task 5 step 3.

Already settled, do not ask again:

- No person approves a technical step; AI review is advice only.
- The shared-db orchestrator is retired. No work is routed through it (Albert, 2026-12-24).
- The pre-merge gate stages in https://github.com/popcre/shared-db/issues/5150 are a separate owner decision. No task here changes them.
- The plans live on the GitHub issues, not in plan files (Albert, 2026-12-24).

## 1. What this is

`popcre/ai-devops` is the public toolkit that installs AI tools, rules and checks on POP Creations' machines and runs shared automation for other POP repositories. `popcre/shared-db` holds the structure of the one Supabase database behind DesignFlow, PopCRM, PopDAM and PopPIM, and promotes changes to preview and then production through GitHub Actions.

## 2. What we set out to do

Albert asked for a full audit of testing, delivery, database promotion and DevOps, with a repair plan on GitHub for every finding. The audit is finished. No repair has been started.

## 3. Current state

- Report, merged and live: https://github.com/popcre/ai-devops/blob/main/docs/devops-audit-2026-12-24.md (section 2 findings, 2.7 unconfirmed observations, 3 order of work).
- Twenty plans are posted: 17 issues and 3 comments on older issues. All were open when last read on 2026-12-24. Each holds the files, steps, tests, rejected approaches and rollback.
- An outside Codex audit led to corrections in 16 issues and the 3 comments. The live text is the plan; ignore earlier versions.
- Database: this session applied nothing to preview and nothing to production, and took no claim.
- Not started: every task in section 6.

## 4. What did not work

- Counting workflow files by text search gave 60 for shared-db; the real count is 34. The report is corrected. Recount before quoting any number.
- `ai-gh` with `AI_GH_DEADLINE_SECONDS` crashes on Windows. That is task 12. Do not set it.
- Many sessions share one GitHub allowance, so `ai-gh` calls wait in line, sometimes for minutes. A slow call is not a failure. Cutting off `ai-shared-db-closeout-check` after 110 seconds gave no result; run it in the background without a limit of your own.
- Several first-draft plans were wrong in ways only a second reader found, for example reverting a pull request before restoring a removed secret. Follow the rollback order as written.

## 5. Key findings

Four causes explain most findings: production access is wider than reviewed code; alarms cannot sound, or sound constantly; tools and versions can move by themselves; finished work is not closed.

Most tasks edit a few shared files, so order matters more than size. Within each group, one task at a time:

- https://github.com/popcre/shared-db/blob/main/.github/workflows/shared-supabase-migrations.yml : tasks 4, 10, 14, 18, 19.
- https://github.com/popcre/shared-db/blob/main/.github/workflows/sync.yml : tasks 6, 17.
- Review-fixer files, https://github.com/popcre/ai-devops/blob/main/.github/workflows/review-fixer.yml , https://github.com/popcre/ai-devops/blob/main/tools/ci/review-fixer.sh and https://github.com/popcre/ai-devops/blob/main/tools/ci/review-fixer-state.py : tasks 2, 13.
- https://github.com/popcre/ai-devops/blob/main/.github/workflows/verify.yml and the failure reporter, https://github.com/popcre/ai-devops/blob/main/tools/ci/report-scheduled-failure.sh : tasks 7, 11, 15.

## 6. Open tasks

Tasks 1 to 6 are the first wave. After that, take the lowest-numbered task whose "Start when" is met. Run at most six children at once, because they share one GitHub allowance and the test machines. Start the next as soon as one is verified. If an open pull request already edits a file a task needs, wait for that merge, not for a clock.

The issue is the full plan. The child reads all of it before editing and updates its STATUS table as it works.

### 1. Turn secret protection back on and repair the scan (ai-devops#3981, High)

- **Plan:** https://github.com/popcre/ai-devops/issues/3981
- **Repository:** `popcre/ai-devops`
- **Goal:** No working password or key can land in a public POP repository unnoticed. Today two layers are believed to exist; one is switched off and the other does not recognise most of the key formats POP actually uses.
- **Next action:** Step 1 — Turn on GitHub's protection. Then: One shared pattern file; Fail when the scan cannot run; Watch the setting daily; Correct the documents.
- **Start when:** Now. Step 4 (daily setting check) waits until task 7 (ai-devops#3985) step 1 is merged; do steps 1-3 and 5 first.
- **Watch for:** Old keys may be listed the moment scanning is on. Judge each live or dead; a value published off this computer is compromised and the AI rotates it. Never print a value.
- **Done when:** Both public repositories show scanning and push protection enabled in a live read; Every format in section 6 is refused by our check; A scan failure fails the check. Also the shared finish conditions below.

### 2. Stop the automatic fixer from editing its own safety checks (ai-devops#3982, High)

- **Plan:** https://github.com/popcre/ai-devops/issues/3982
- **Repository:** `popcre/ai-devops`
- **Goal:** The automatic fixer keeps repairing ordinary findings without help, but it can never weaken the checks that keep it, or any other change, safe. A change to a safety rule is always made by an engineer session.
- **Next action:** Step 1 — Move the list into one file and widen it. Then: Read the list from trusted main; Check renames and deletions; Tell the agent the same list.
- **Start when:** Now.
- **Watch for:** Owns the review-fixer files until merged; task 13 uses the same files.
- **Done when:** Every path in the list is refused in the test; One real finding on a protected file ends as `PROTECTED` and stays open. Also the shared finish conditions below.

### 3. Install only tested toolkit versions, a few machines first (ai-devops#3983, High)

- **Plan:** https://github.com/popcre/ai-devops/issues/3983
- **Repository:** `popcre/ai-devops`
- **Goal:** A broken toolkit change reaches one or two machines, not all of them at once. Today a version whose tests failed, or have not finished, can be installed everywhere in the same minute.
- **Next action:** Step 1 — Find the newest tested version. Then: Refuse an untested explicit target; First machines, then the rest; Stop and repair forward on failure; Update the guide and prove it live.
- **Start when:** Now.
- **Watch for:** Work is in https://github.com/popcre/ai-devops/blob/main/bin/ai-fleet-sync . Report the age of the chosen commit on every install.
- **Done when:** Default install picks a tested commit; A failing first machine stops the rest; One live sync recorded here. Also the shared finish conditions below.

### 4. Tie production database credentials to reviewed code (shared-db#8181, High)

- **Plan:** https://github.com/popcre/shared-db/issues/8181
- **Repository:** `popcre/shared-db`
- **Goal:** A production database credential can be used only by reviewed code that is already on `main`. A pull request, a manual run from another branch, or a job that only reads can never hold more access than it needs. Nothing about this adds a person or a pause to promotion.
- **Next action:** Step 1 — Limit the environments to main. Then: Run the applied-migration check from trusted code; Put every production job behind the environment; Supply only what each job needs; Stop passing secrets and free text through command lines.
- **Start when:** Now, step 1 first.
- **Watch for:** Owns `shared-supabase-migrations.yml` until merged. Keep both copies of each secret until one promotion, one recovery run and one ColdLion run have succeeded. If a secret was already removed, put it back before reverting.
- **Done when:** `production` accepts only `main`, with no reviewers; Every production secret use is inside the environment; No secret in arguments and no input inlined in a script; One full real promotion completed unattended after the change. Also the shared finish conditions below.

### 5. Write and rehearse the database recovery procedure (shared-db#8185, High)

- **Plan:** https://github.com/popcre/shared-db/issues/8185
- **Repository:** `popcre/shared-db`
- **Goal:** If the shared database is lost or badly damaged, an AI session can restore it from a tested, written procedure. POP knows beforehand how much work could be lost and how long the applications would be down.
- **Next action:** Step 1 — Read what backup really exists. Then: Write the runbook; Rehearse once and time it; Record a restore point before each apply; Repeat it on a schedule.
- **Start when:** Now, steps 1 and 2. Step 3 waits until its expected cost is written on the issue and settled (section 0).
- **Watch for:** Any new credential follows task 4. Delete the temporary copy whatever the result.
- **Done when:** Runbook merged and linked from https://github.com/popcre/shared-db/blob/main/AGENTS.md ; One timed drill passed and its copy deleted; Recovery targets recorded; Freshness alarm proved with a forced failure. Also the shared finish conditions below.

### 6. Check preview daily and watch every scheduled job (shared-db#8189, Medium)

- **Plan:** https://github.com/popcre/shared-db/issues/8189
- **Repository:** `popcre/shared-db`
- **Goal:** Preview is a trustworthy rehearsal of production every day, and a scheduled job that stops working is noticed the same day instead of weeks later.
- **Next action:** Step 1 — Check preview daily. Then: Watch every scheduled workflow; Alarm on the first failed production apply; Repair what the alarms reveal.
- **Start when:** Now.
- **Watch for:** Owns `sync.yml` until merged; task 17 uses the same file. Add the DesignFlow checker to the alarm list only after task 8 is verified, otherwise it floods. Expect several issues on day one.
- **Done when:** Seven days of daily results for both targets. This proves the migration records agree; it does not prove the two databases are built identically; Every scheduled workflow watched or exempt with a reason; A forced failure opened one issue and recovery closed it. Also the shared finish conditions below.

### 7. Make every alarm able to sound (ai-devops#3985, Medium)

- **Plan:** https://github.com/popcre/ai-devops/issues/3985
- **Repository:** `popcre/ai-devops`
- **Goal:** When an alarm is quiet, nothing is wrong. When it sounds, it names the real problem. Today one promised alarm never sounds, one check is green whatever it finds, and slow runs are reported as broken tests.
- **Next action:** Step 1 — Give the drift check its alarm. Then: Require an alarm on every schedule; Repair the hold check; Shorten the real holds; Separate timeouts from failures; Report evidence failures and fix comments.
- **Start when:** Now, as soon as a slot is free. Tasks 1, 11 and 15 need it.
- **Watch for:** Shares `verify.yml` and the failure reporter with tasks 11 and 15; those three run one after another.
- **Done when:** A forced drift opened and closed one issue; The hold check can fail, is green on `main`, and no real limit is over 30 minutes; Timeout and failure read differently. Also the shared finish conditions below.

### 8. Calm the DesignFlow release checker (shared-db#8183, High)

- **Plan:** https://github.com/popcre/shared-db/issues/8183
- **Repository:** `popcre/shared-db`
- **Goal:** When DesignFlow cannot release because of the database, the right person sees which app and why within 30 minutes. When everything is normal, the checker is quiet and green. A red run always means the checker itself needs repair.
- **Next action:** Step 1 — Separate blocked from broken. Then: Skip work that is already decided; Unstick the contract sync; Raise one alarm; Clear today's mismatches.
- **Start when:** Now, when a slot is free.
- **Watch for:** The DesignFlow repositories were not audited; confirm there whether this status is required before changing what it reports.
- **Done when:** One full day in which every red run was a real checker fault; Under 20% of runs cancelled; Backend, item-master and tracking ready, or blocked with an owner; Forced-mismatch issue proof recorded. Also the shared finish conditions below.

### 9. Check the applications after every database change (shared-db#8184, High)

- **Plan:** https://github.com/popcre/shared-db/issues/8184
- **Repository:** `popcre/shared-db`
- **Goal:** Within minutes of a production database change, POP knows whether DesignFlow, PopCRM, PopDAM and PopPIM still work, without waiting for a member of staff to report a broken screen.
- **Next action:** Step 1 — Prove the script against the last promotion. Then: Run it after every apply; Add live application checks; Raise and close one issue.
- **Start when:** Step 1 when a slot is free. Steps that need production read access wait for task 4.
- **Watch for:** Which application addresses really read the database is not known; find out first.
- **Done when:** Five consecutive production changes each have an application result; Forced failure proved the issue opens and closes; popcre/shared-db#711 updated with the evidence. Also the shared finish conditions below.

### 10. Stop a database change from freezing staff screens (shared-db#8186, Medium)

- **Plan:** https://github.com/popcre/shared-db/issues/8186
- **Repository:** `popcre/shared-db`
- **Goal:** A production database change never leaves staff staring at frozen screens. A change that must wait for a busy table gives up quickly and tries again, and a change too large for its time limit is repaired before production, not discovered there.
- **Next action:** Step 1 — Measure first. Then: Set a default lock limit in both paths; Use the preflight's answer; Tell authors early; Bring limits inside the 30-minute rule.
- **Start when:** After task 4 is merged: same workflow file.
- **Watch for:** Step 1 only measures and may run earlier. The push-command path stays; removing it is outside the plan.
- **Done when:** Both apply paths have a tested default lock limit; A preflight crash is visible as a failure; One real migration on a flagged table was applied with the new limits. Also the shared finish conditions below.

### 11. Make each failure report name the failing test (ai-devops#3383, Medium)

- **Plan:** https://github.com/popcre/ai-devops/issues/3383#issuecomment-8042335766
- **Repository:** `popcre/ai-devops`
- **Goal:** When a test breaks, one issue names that test, and it closes when that test passes. Today one issue covers a whole group of tests, so unrelated failures share it and it can close while a test is still broken.
- **Next action:** Step 1 — Write every suite's result to a file. Then: Pass names to the reporter; Limit who can open and close; Retire the group issues.
- **Start when:** After task 7 is merged: same reporter files.
- **Watch for:** The plan is a comment on an older issue. That issue keeps its own target (under 10%) and stays open until it is measured.
- **Done when:** One real failing test produced one named issue that closed when it passed; This issue's original target, under 10%, is measured and met; the issue stays open until then. Also the shared finish conditions below.

### 12. Repair the GitHub helper crash when a time limit is set (ai-devops#3988, Medium)

- **Plan:** https://github.com/popcre/ai-devops/issues/3988
- **Repository:** `popcre/ai-devops`
- **Goal:** A GitHub read either returns its answer or clearly fails. Today, with a time limit set on this Windows machine, the helper sometimes crashes and leaves an empty result that can be mistaken for "nothing found".
- **Next action:** Step 1 — Reproduce it. Then: Report a crash honestly; Find the faulty layer; Repair it and run the loop again.
- **Start when:** Now, when a slot is free.
- **Watch for:** Find the cause first; the plan does not claim to know it. Until fixed, no session sets `AI_GH_DEADLINE_SECONDS` on Windows.
- **Done when:** Crash reported plainly; Cause named with evidence; 500 clean timed calls on Windows. Also the shared finish conditions below.

### 13. Start the fixer only when it has work (ai-devops#3384, Medium)

- **Plan:** https://github.com/popcre/ai-devops/issues/3384#issuecomment-8042345605
- **Repository:** `popcre/ai-devops`
- **Goal:** The fixer starts only when there is something for it to do, so its share of runs falls below 15% without fixing fewer findings.
- **Next action:** Step 1 — Count useful runs. Then: Keep only useful events; Ignore outside pull requests; Measure.
- **Start when:** After task 2 is merged: same files.
- **Watch for:** The plan is a comment on an older issue. Count useful runs before removing any trigger.
- **Done when:** Under 15% of runs over a full week; No stale fix merged in that week, and repairs per eligible finding did not fall. Also the shared finish conditions below.

### 14. Freeze the exact tools used beside production credentials (shared-db#8182, High)

- **Plan:** https://github.com/popcre/shared-db/issues/8182
- **Repository:** `popcre/shared-db`
- **Goal:** The programs that touch the production database are exactly the ones we tested. Nobody outside POP can change what runs during a promotion by publishing a new version of a tool.
- **Next action:** Step 1 — Pin every action to a commit. Then: One verified Supabase install; Hash the Python driver and fix the Postgres client version; Keep the pins current.
- **Start when:** After tasks 4 and 10 are merged: same workflow file.
- **Watch for:** Must be finished before task 18.
- **Done when:** No movable reference in any workflow; Supabase tool and Python driver verified by hash; Weekly update pull requests working; One real promotion succeeded with the pinned tools. Also the shared finish conditions below.

### 15. Stop repeating tests after a change has merged (ai-devops#3986, Medium)

- **Plan:** https://github.com/popcre/ai-devops/issues/3986
- **Repository:** `popcre/ai-devops`
- **Goal:** Each change is fully tested once, promptly, and the result is used. Today most pull-request test runs keep going after the change has merged. Some of that is needed, because only the pull-request run tests Windows; the rest repeats what the merge queue already proved.
- **Next action:** Step 1 — Record the starting point. Then: Cancel the leftover run at merge; Make cancelled runs harmless; Remove the settle wait; Measure again.
- **Start when:** After tasks 7 and 11 are merged: same `verify.yml`.
- **Watch for:** Only the pull-request run tests Windows. If step 1 shows few leftover runs without Windows work, skip steps 2 and 3, do step 4, and record that.
- **Done when:** Before and after measurements posted; No queue run, manual run or run with outstanding Windows work was cancelled in the week measured. Also the shared finish conditions below.

### 16. Stop other repositories following an untested version of ours (ai-devops#3984, Medium)

- **Plan:** https://github.com/popcre/ai-devops/issues/3984
- **Repository:** `popcre/ai-devops`
- **Goal:** A bad change in this repository should not instantly break or weaken the automation of other POP repositories, and an outside supplier moving a label should not change what our pipelines run.
- **Next action:** Step 1 — Pin the 14 references. Then: Create and move the tag; Move consumers to the tag; Automate update proposals; Watch the fork setting.
- **Start when:** After task 15 is merged, because it edits many workflow references at once.
- **Watch for:** `popcre/shared-db` does not move to the tag; the plan says why. Search the organization for users of our shared workflows first.
- **Done when:** No unpinned third-party action; Every consumer except `popcre/shared-db` follows the tag; A failed commit was shown not to move it. Also the shared finish conditions below.

### 17. Send applications only the database files they read (shared-db#8190, Medium)

- **Plan:** https://github.com/popcre/shared-db/issues/8190
- **Repository:** `popcre/shared-db`
- **Goal:** Each application repository receives a small, exact copy of the shared database information it needs, only when that information changes, through a login that can do nothing else.
- **Next action:** Step 1 — Find what is really read. Then: Copy only the list; Name the exact source and retry safely; Replace the token.
- **Start when:** After task 6 is merged: same `sync.yml`.
- **Watch for:** Prove a full copy with the new login before revoking the old token. Do not revert the login change afterward.
- **Done when:** Copy reduced to listed files, with size before and after recorded; Nine application builds pass after the change; Every other user of the old token moved and proven, then the token revoked; Number of mirror commits per week recorded before and after. Also the shared finish conditions below.

### 18. Remove retired and repeated automation (shared-db#8191, Medium)

- **Plan:** https://github.com/popcre/shared-db/issues/8191
- **Repository:** `popcre/shared-db`
- **Goal:** Every workflow in the shared database repository does something needed, once. Changes finish sooner, and a new session can understand the pipeline without studying parts that do nothing.
- **Next action:** Step 1 — Record consumers. Then: Remove the retired and unused; Run each suite once; Share the repeated parts; Decide the finished one-time work.
- **Start when:** After task 14 is merged.
- **Watch for:** One pull request per item. Save the label list before removing any label; labels are not in Git.
- **Done when:** Every item in section 5 is removed, combined, or kept with a written reason; Workflow count and median pull-request time recorded before and after; A documents-only change and a migration both merged normally afterward. Also the shared finish conditions below.

### 19. Stop repeating the same database validation (shared-db#6493, Medium)

- **Plan:** https://github.com/popcre/shared-db/issues/6493#issuecomment-8042443327
- **Repository:** `popcre/shared-db`
- **Goal:** A safe database change reaches production in the shortest time that still proves it safe. The same proof is not repeated on the same content without a reason.
- **Next action:** Step 1 — Measure. Then: Reuse an identical result.
- **Start when:** Step 1 (measure) any time. Step 2 only after tasks 4, 10 and 14 are merged, and not beside task 18.
- **Watch for:** The plan is a comment on an older issue. Stop, and record it, if identical repeats cost under five minutes per migration.
- **Done when:** Measurement recorded, with a decision to continue or stop; If continued: merge-to-applied time before and after, against this issue's existing percentile targets. Also the shared finish conditions below.

### 20. Clear the backlog that nobody closes (ai-devops#3987, Medium)

- **Plan:** https://github.com/popcre/ai-devops/issues/3987
- **Repository:** `popcre/ai-devops`
- **Goal:** A person or AI opening this repository sees only work that is really open. Today old items hide the current ones, and every new session spends time deciding which are real.
- **Next action:** Step 1 — Close the digests. Then: Sort the old pull requests; Sort the failed findings; Archive finished plans; Keep it clear.
- **Start when:** Last, so it also sees what the other tasks closed.
- **Watch for:** It mentions https://github.com/popcre/ai-devops/issues/2816, where two live values were waiting for rotation. The coordinator checks that one at the start, not at the end.
- **Done when:** 16 digests closed; Every open pull request and finding is current or owned; Weekly count live. Also the shared finish conditions below.

### 21. Settle three unconfirmed observations (ai-devops and shared-db, no issue yet)

- **Source:** section 2.7 of the report.
- **Next action:** one read-only session checks each and records the answer: (a) whether the weekly document-index pull request can ever receive its required check (https://github.com/popcre/ai-devops/blob/main/.github/workflows/doc-health.yml); (b) whether tests of our own pull requests share runners with jobs that hold AI provider keys; (c) whether anything refreshes the CI database baseline.
- **Start when:** a slot is free after the first wave.
- **Done when:** each is confirmed, with a new issue and plan, or dismissed with evidence in the report by pull request.

### Shared finish conditions for tasks 1 to 20

- The plan's named tests pass locally and in CI, and the pull request is merged. The merged commit is recorded in the issue's STATUS table.
- Guides that describe the old behavior change in the same pull request.
- Live proof is posted on the issue before it closes. You'll know it worked when the issue shows a real run, not a description of one.
- Some plans need a day, a week or several real promotions of evidence. The child does not sit waiting for that. It merges, writes an unticked proof item with the date to check on the same issue, and finishes. The coordinator records the task as "landed, proof due <date>" and starts whatever depends only on the merge. The issue stays open until the proof is posted.

## 7. Constraints and traps

- Database structure changes and curated Master Data loads follow the claim-first route in `popcre/shared-db`; load `shared-db-change` first. Production changes only through the automatic promotion workflow. No manual production command.
- Never push to `main`. Branch, pull request, merge queue; the AI merges its own work. Each child uses its own worktree in the repository it changes.
- Only checks that stop production-data damage or secret leaks may block a merge. A new check from these tasks is advisory unless it is one of those.
- No designed wait, hold or timeout over 30 minutes.
- Both repositories are public: no secret values, raw transcripts or licensed data in any commit, issue or log.
- Fix what a plan names. New findings become issues, not extra scope.

## 8. Access and environment

- GitHub: https://github.com/popcre/ai-devops/blob/main/bin/ai-gh , signed in as `u2giants`. Queue a merge, then wait with `bin/ai-pr-wait <number>` (https://github.com/popcre/ai-devops/blob/main/bin/ai-pr-wait ) in the background.
- Credentials: 1Password vault `vibe_coding`, by item name only; load `secrets-to-1password`.
- Supabase: the management connector and the repository's own workflows. Read-only for production.
- Task 5 may need a new restricted login; it follows the rules set by task 4.

## 9. Open questions and risks

- Backup type, retention and restore time are unknown. This is the largest unknown in the audit.
- The private application repositories were not audited. Tasks 8, 9, 16 and 17 must look there first.
- Line numbers in the plans were read on 2026-12-24 and move daily. Find the named function or job, not the line.
- Decided 2026-12-24: one plan per issue, no tracking issue above them, and no second ticket for a missing live proof.

## Tree closed

This session only; it started no nested sessions. Its helpers have all finished:

### Helper: Audit database promotion workflow code
- **Asked:** read the shared-db promotion workflows and scripts and report defects with evidence.
- **Did and found:** a written report only; what survived checking is in section 2 of the audit report. It covers the area of tasks 4, 5, 6, 9, 10, 14 and 19.
- **Branch, pull request, worktree:** none.
- **Deliberately not done:** no edits, commits or GitHub posts; it was told only to read.

### Helper: Audit shared-db test and automation workflows
- **Asked:** the same for tests, schedules and mirrors in shared-db.
- **Did and found:** a written report only, covering the area of tasks 6, 8, 17 and 18.
- **Branch, pull request, worktree:** none.
- **Deliberately not done:** no edits, commits or GitHub posts. The DesignFlow repositories were not audited.

### Helper: Audit toolkit CI workflows and runners
- **Asked:** the same for ai-devops.
- **Did and found:** a written report only, covering the area of tasks 1, 2, 3, 7, 11, 13, 15, 16 and 20.
- **Branch, pull request, worktree:** none.
- **Deliberately not done:** no edits, commits or GitHub posts. Section 2.7 of the report lists what stayed unconfirmed (task 21).

### Outside reader: Codex
- **Asked:** audit the posted plans for errors.
- **Did and found:** corrections now written into 16 issues and 3 comments. No branch, pull request or worktree. It changed nothing itself.

## Landed

- https://github.com/popcre/ai-devops/pull/3989 (the report)
- https://github.com/popcre/ai-devops/pull/3994 (corrected workflow count)

## Child handoffs

None.
