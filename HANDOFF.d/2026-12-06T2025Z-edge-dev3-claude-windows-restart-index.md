# edge-dev3 → Windows: session restart index (2026-12-06)

Start with #1 (machine setup). Then start one session per remaining row, each with its Next-session prompt (copied below).

## 1. edge-dev3 rebuilt as Windows (now named edge-dev4): restore Linux build runners in WSL and the machine's scheduled jobs
Repo: popcre/ai-devops — https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-06T2000Z-edge-dev3-claude-windows-rebuild-wsl-runners.md

```
In popcre/ai-devops, read HANDOFF.d/2026-12-06T2000Z-edge-dev3-claude-windows-rebuild-wsl-runners.md on main and execute it on this freshly installed Windows edge-dev4 (the rebuilt edge-dev3): set up WSL2 Ubuntu 24.04 with systemd and Docker, re-register every listed GitHub runner with its labels, prove one job per label, delete the stale offline registrations, then restore and prove the scheduled jobs.
```

## 2. ColdLion vs Google Sheet merch-group reconciliation (#118): waiting on Carlos
Repo: popcre/designflow-data-syncing — https://github.com/popcre/designflow-data-syncing/blob/develop/HANDOFF.d/2026-12-06T1955Z-edge-dev3-claude-carlos-reconcile-118.md

```
Repo: popcre/designflow-data-syncing (fresh worktree under C:\repos). Read HANDOFF.d/2026-12-06T1955Z-edge-dev3-claude-carlos-reconcile-118.md on the GitHub default branch (develop); no chat context is assumed. Issue: https://github.com/popcre/designflow-data-syncing/issues/118. First action: read the latest comments on #118, then ask Albert one plain-English question: did the file "CARLOS - all open questions - 2026-11-26.xlsx" go to Carlos and are his answers back. Do nothing in ColdLion, DesignFlow or the Google Sheet without Albert's approval.
```

## 3. ColdLion receiving feed: waiting on ColdLion, then build
Repo: popcre/designflow-data-syncing — https://github.com/popcre/designflow-data-syncing/blob/develop/HANDOFF.d/2026-12-06T1955Z-edge-dev3-claude-coldlion-receiving-feed.md

```
Repo: popcre/designflow-data-syncing (work in a fresh worktree under C:\repos). Read the handoff HANDOFF.d/2026-12-06T1955Z-edge-dev3-claude-coldlion-receiving-feed.md on the GitHub default branch (develop) before anything else; no chat context is assumed. There is no GitHub issue yet: create one for the ColdLion receiving feed and link it. First action: probe the ColdLion /receiving endpoint read-only (key from 1Password vibe_coding, via op_run) and check Albert's Outlook thread "EhpApi /receiving returns no records" for a ColdLion reply. If ColdLion is still silent, ask Albert in one short plain-English message whether to chase them. Build nothing until ColdLion's changed API exists.
```

## 4. DesignFlow legacy to canonical move (#4248): remaining areas
Repo: popcre/shared-db — https://github.com/popcre/shared-db/blob/main/HANDOFF.d/2026-12-06T1955Z-edge-dev3-claude-dflow-canonical-program.md

```
Repo: popcre/shared-db (fresh worktree under C:\repos). Read HANDOFF.d/2026-12-06T1955Z-edge-dev3-claude-dflow-canonical-program.md on the GitHub default branch (main); no chat context is assumed. Parent issue: https://github.com/popcre/shared-db/issues/4248. First action: read the latest comments on #4248, #4251, #4709, #4710, #4253 and confirm which of them anyone has started; load the shared-db-change skill; then pick the first unstarted area per the handoff and claim it on its issue.
```

## 5. MG06 / Jamielynn sheets (#6208): remaining tail
Repo: popcre/shared-db — https://github.com/popcre/shared-db/blob/main/HANDOFF.d/2026-12-06T1955Z-edge-dev3-claude-mg06-6208-tail.md

```
Repo: popcre/shared-db (fresh worktree under C:\repos). Read HANDOFF.d/2026-12-06T1955Z-edge-dev3-claude-mg06-6208-tail.md on the GitHub default branch (main); no chat context is assumed. Issue: https://github.com/popcre/shared-db/issues/6208 (read its latest comments first). First action: ask Albert one plain-English question: did he send Jamielynn the 41-style Marvel sheet ("For Jamielynn - ColdLion MG06 changes (41 required styles) - 2026-12-04.xlsx") and has she finished. If yes, verify live read-only and post proof; if not, do nothing in ColdLion.
```

## 6. shared-db small tails: promotion live-proof (#6493) and anti-bloat 30-day reading (#5758)
Repo: popcre/shared-db — https://github.com/popcre/shared-db/blob/main/HANDOFF.d/2026-12-06T1955Z-edge-dev3-claude-shared-db-pipeline-tails.md

```
Repo: popcre/shared-db (fresh worktree under C:\repos). Read HANDOFF.d/2026-12-06T1955Z-edge-dev3-claude-shared-db-pipeline-tails.md on the GitHub default branch (main); no chat context is assumed. Issues: https://github.com/popcre/shared-db/issues/6493 and https://github.com/popcre/shared-db/issues/5758. First action: take the 30-day anti-bloat after-measurement read-only (step 1 of the handoff), then check for a live production run that proves PRs 6599 and 6614 (step 2).
```

## 7. Factory Approvals: prove a real form upload on the live site
Repo: popcre/shared-db — https://github.com/popcre/shared-db/blob/main/HANDOFF.d/2026-12-06T1957Z-edge-dev3-claude-factory-approvals-live-upload-proof.md

```
Repo: popcre/shared-db (live proof also touches popcre/designflow-backend and designflow-frontend, read-only). Read the handoff 2026-12-06T1957Z-edge-dev3-claude-factory-approvals-live-upload-proof.md from HANDOFF.d on the repo's default branch on GitHub (if absent, it is in the ai-devops scratch output; ask for it). Issue: https://github.com/popcre/shared-db/issues/7070. First: read the issue's latest comments, then check read-only whether core.factory_approval_form on production has any rows. If none, send Albert one line asking a licensing or production person to upload one real FAMA form on live, and stop. If rows exist, verify the reader filled the fields and the file link serves a PDF, post signed proof on #7070 and close it. Never upload test data to live.
```

## 8. Oracle #768: fix the leftover failed reads, make Oracle cite the process-chart reading, rerun the 24-hour collection check, write the ClickUp proof
Repo: u2giants/theoracle — https://github.com/u2giants/theoracle/blob/main/HANDOFF.d/2026-12-06T1955Z-edge-dev3-claude-768-reading-and-collection.md

```
Repo: u2giants/theoracle (Albert Hazan's Oracle company-brain project). Start in a fresh worktree off main; read AGENTS.md first.
Read this handoff from the repo's HANDOFF.d on GitHub, once merged: the file named *-edge-dev3-claude-768-reading-and-collection.md (ask for the path if not found; the older source handoffs it lists are also in HANDOFF.d).
Issue: https://github.com/u2giants/theoracle/issues/768
First: restate a short job plan, then re-measure the leftover failed/partial email and Teams reads in cmap.source (counts by origin and error cause), and start step 1 (root-cause the failures and fix by PR). Then follow the remaining steps in order. Never ask Albert to approve anything technical; his reply style is 120 words max, plain words, times in EST.
```

## 9. Oracle #768: new idea-to-customer test questions, approver note, and the live proofs that wait on approvals
Repo: u2giants/theoracle — https://github.com/u2giants/theoracle/blob/main/HANDOFF.d/2026-12-06T1955Z-edge-dev3-claude-768-test-questions-and-proofs.md

```
Repo: u2giants/theoracle (Albert Hazan's Oracle company-brain project). Fresh worktree off main; read AGENTS.md first.
Read this handoff from the repo's HANDOFF.d on GitHub: the file named *-edge-dev3-claude-768-test-questions-and-proofs.md (ask for the path if not found). Also read the sibling *-768-reading-and-collection.md; this work starts only after its reading tasks.
Issue: https://github.com/u2giants/theoracle/issues/768 (also #546 for eval recall).
First: put the section 0 owner list to Albert in one message, then re-measure the unread email/Teams backlog (read-only) and report the count on #768. Start the new question set only when the backlog is near zero. Never ask Albert for technical approvals; 120 words max, plain words, times in EST.
```

## 10. Oracle #993 / #992: relations back to OpenAI batch, stop empty "done" jobs, update the hetz ai-devops install
Repo: u2giants/theoracle — https://github.com/u2giants/theoracle/blob/main/HANDOFF.d/2026-12-06T1955Z-edge-dev3-claude-993-relations-routing.md

```
Repo: u2giants/theoracle (Albert Hazan's Oracle company-brain project); Task 3 touches popcre/ai-devops and popcre/shared-db. Fresh worktree off main; read AGENTS.md first.
Read this handoff from the repo's HANDOFF.d on GitHub: the file named *-edge-dev3-claude-993-relations-routing.md (ask for the path if not found).
Issues: https://github.com/u2giants/theoracle/issues/993 and /992, and https://github.com/popcre/shared-db/issues/7499.
First: confirm 0 queued relations jobs and brain health, then do Task 1 (switch relations back to OpenAI batch via the Coolify env and drain procedure). Tasks 2 and 3 follow. Never ask Albert for technical approvals; 120 words max, plain words, times in EST.
```

## 11. Oracle: SubQ bake-off rerun (waiting on SubQ's limits)
Repo: u2giants/theoracle — https://github.com/u2giants/theoracle/blob/main/HANDOFF.d/2026-12-06T1955Z-edge-dev3-claude-subq-bakeoff-rerun.md

```
Repo: u2giants/theoracle. Fresh worktree off main; read AGENTS.md first.
Read this handoff from the repo's HANDOFF.d on GitHub: the file named *-edge-dev3-claude-subq-bakeoff-rerun.md. Also read evals/bakeoffs/subq-2026-12.md.
Issue: https://github.com/u2giants/theoracle/issues/768 (umbrella; no dedicated issue).
First: check the SubQ rate-limits page and ask Albert in one plain sentence whether SubQ replied. If limits did not change, report Blocked and stop. Otherwise follow the steps. 120 words max to Albert, plain words, times in EST.
```

## 12. PopDAM 20 cleanup plans (#1200): remaining live-proof checks
Repo: u2giants/popdam3 — https://github.com/u2giants/popdam3/blob/main/HANDOFF.d/2026-12-06T1959Z-edge-dev3-claude-cleanup-plans-1200.md

```
Repo: u2giants/popdam3 (Windows: C:\repos\popdam3, fresh worktree). Read HANDOFF.d/2026-11-19T1750Z-edge-dev3-codex-cleanup-plans.md from main on GitHub and this consolidated handoff, then issue https://github.com/u2giants/popdam3/issues/1200 newest comments. First action: list which of the 12 open live-proof items remain, then pick the ones runnable from the Windows machine.
```

## 13. Folder shortening (#963): remaining Phase 5.4-5.7 NAS renames
Repo: u2giants/popdam3 — https://github.com/u2giants/popdam3/blob/main/HANDOFF.d/2026-12-06T1959Z-edge-dev3-claude-folder-shortening-963.md

```
Repo: u2giants/popdam3 (on Windows: C:\repos\popdam3, use a fresh worktree). Read HANDOFF.d/2026-12-06T1940Z-edge-dev3-claude-coordinator-folder-shortening-after-dg-pilot.md from the repo's main on GitHub (and the consolidated edge-dev3 folder-shortening handoff if present), then issue https://github.com/u2giants/popdam3/issues/963 and the plan's STATUS table. First action: ask Albert in plain chat text whether to rename the remaining folders (Burlington, then Concept Approved Designs) after the two clean pilots. Do nothing destructive until he says yes. Then follow the remaining steps in order.
```

## 14. OpenRouter host consistency study: finish final report and recommendation
Repo: u2giants/popdam3 — https://github.com/u2giants/popdam3/blob/main/HANDOFF.d/2026-12-06T1959Z-edge-dev3-claude-openrouter-host-study-1493.md

```
Repo: u2giants/popdam3 (Windows: C:\repos\popdam3). Read HANDOFF.d/2026-11-30T0250Z-edge-dev3-claude-openrouter-host-study.md from main on GitHub and this consolidated handoff, then issue https://github.com/u2giants/popdam3/issues/1493 (it is closed but the final report was never posted). First action: reopen/track it, backfill the missed daily snapshots from OpenRouter activity, then run the final probe and write the recommendation. Apply no provider-list change without Albert's OK.
```

## 15. Master Data Size and Depth cutover (#1273): Depth editor, carryover, DesignFlow pickers
Repo: u2giants/popdam3 — https://github.com/u2giants/popdam3/blob/main/HANDOFF.d/2026-12-06T1959Z-edge-dev3-claude-size-depth-1273.md

```
Repo: u2giants/popdam3 (Windows: C:\repos\popdam3, fresh worktree). Read HANDOFF.d/2026-11-23T2020Z-edge-dev3-codex-1273-size-depth.md from main on GitHub plus this consolidated handoff, then issue https://github.com/u2giants/popdam3/issues/1273 newest comments. Note the Generic sheet timeout is already fixed. First action: check #1273 and the plan plan_master_data_designflow_reference_cutover.md STATUS, then start the PopDAM Depth editor/carryover work from remaining step 3.
```

## 16. Lower DesignFlow GitHub Actions spend without weakening release checks
Repo: popcre/ai-devops — https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-actions-spend-2510.md

```text
Repo: popcre/ai-devops (C:\repos\ai-devops, fresh worktree). Read this handoff from the repo's HANDOFF.d on GitHub: HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-actions-spend-2510.md (if not there yet, read HANDOFF.d/2026-11-13T2126Z-edge-dev3-codex-actions-spend.md plus plan_designflow-actions-spend.md STATUS). Issue: https://github.com/popcre/ai-devops/issues/2510. First action: re-read the plan STATUS and #2510, check whether the DesignFlow promotion PRs (frontend #590, BFF #94, tracking #204) merged, then do step 2a proof.
```

## 17. CI process repair (#2367): remaining proofs that only real events can give
Repo: popcre/ai-devops — https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-ci-repair-2367.md

```text
Repo: popcre/ai-devops (clone to C:\repos\ai-devops, work in a fresh worktree). Read this handoff first from the repo's HANDOFF.d on GitHub: HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-ci-repair-2367.md (if that file is not on the default branch yet, read HANDOFF.d/2026-12-03T1825Z-edge-dev3-claude-close-nested-ci-repair.md). Issue: https://github.com/popcre/ai-devops/issues/2367. First action: read #2367's latest comments; if today is on or after 2026-12-10, read the 7-day health report comment and finish step 1; then check for a "ghost-run-sweep" ci-red issue and any pre-write shared-db promotion failure. Do not stage incidents, do not reset LANE_EPOCH, do not reopen phases.
```

## 18. Email Cleanup: live proof of the TypeSafe classifier
Repo: u2giants/emailCleanup — https://github.com/u2giants/emailCleanup/blob/main/HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-emailcleanup-typesafe-proof.md

```text
Repo: u2giants/emailCleanup (C:\repos\emailCleanup). Read this handoff from the repo's HANDOFF.d on GitHub: HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-emailcleanup-typesafe-proof.md (or the original 2026-09-28T1615Z-edge-dev3-claude-typesafe-live-proof.md). No GitHub issue exists; create none unless needed. First action: check https://cleanup.designflow.app/api/auth/status; if authenticated, run one scan and verify typesafe-method rows, then do the 20-email spot check.
```

## 19. GitHub off-site backup: nightly failing, and the host is moving
Repo: popcre/ai-devops — https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-github-backup.md

```text
Repo: popcre/ai-devops (C:\repos\ai-devops, fresh worktree). Read this handoff from the repo's HANDOFF.d on GitHub: HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-github-backup.md (if not on the default branch yet, read HANDOFF.d/2026-11-26T1518Z-edge-dev3-claude-github-backup.md). Issue: https://github.com/popcre/ai-devops/issues/3114 (open nightly-failure alert). First action: check whether the old edge-dev3 backup disk /mnt/secondary-hdd/github-backup, the NAS copy and the Dropbox copy are still intact and current, then move the nightly job to its new home before anything is wiped, then diagnose the "could not save pulls" failure for u2giants/ai-devops-private-config.
```

## 20. Outlook add-in (POP Tools): finish real-email testing
Repo: u2giants/outlook-addin — https://github.com/u2giants/outlook-addin/blob/main/HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-outlook-addin-testing.md

```text
Repo: u2giants/outlook-addin (C:\repos\outlook-addin). Read this handoff from the repo's HANDOFF.d on GitHub: HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-outlook-addin-testing.md (or the original 2026-11-11T1825Z-ubuntu-claude-outlook-addin.md). No GitHub issue exists. First action: on a Windows PC with classic Outlook, test Remove Pictures / Remove Attachments on a copy of an email, then test Copy My View to All Folders.
```

## 21. Stale-database-objects audit (#6198): final reconcile and close-out
Repo: popcre/shared-db — https://github.com/popcre/shared-db/blob/main/HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-stale-audit-closeout-6198.md

```text
Repo: popcre/shared-db (C:\repos\shared-db, fresh worktree; read AGENTS.md first). Read this handoff from the repo's HANDOFF.d on GitHub: HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-stale-audit-closeout-6198.md (it was written from Dropbox-only files, so if it is not on the default branch yet, ask the parent session to commit it). Issue: https://github.com/popcre/shared-db/issues/6198. First action: re-read #6198 and confirm with read-only catalog checks that both retired merchandise-group copy pairs are gone, then tick the two cleanup boxes and post the signed close-out comment. Read-only; no database writes.
```

## 22. Weekly Verify workflow: prove a successful scheduled run, then close #988
Repo: popcre/ai-devops — https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-weekly-verify-988.md

```text
Repo: popcre/ai-devops (C:\repos\ai-devops, fresh worktree). Read this handoff from the repo's HANDOFF.d on GitHub: HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-weekly-verify-988.md (if not there yet, read HANDOFF.d/2026-11-19T1555Z-edge-dev3-codex-weekly-verify-proof.md and treat its state as outdated). Issue: https://github.com/popcre/ai-devops/issues/988. First action: look at the newest scheduled Verify run (Monday 2026-12-07 or later); if it passed all nine sections plus both aggregates, post the signed receipt and close #988; if it failed, fix the exact failures.
```

