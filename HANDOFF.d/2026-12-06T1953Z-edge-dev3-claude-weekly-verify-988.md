---
issue: 988
status: OPEN
repo: popcre/ai-devops
---

# Weekly Verify workflow: prove a successful scheduled run, then close #988

Consolidated 2026-12-06 from 2026-11-19T1555Z-edge-dev3-codex-weekly-verify-proof.md (updated with events since).

## Goal
Make the weekly full Linux + Windows verification (https://github.com/popcre/ai-devops/blob/main/.github/workflows/verify.yml, plan https://github.com/popcre/ai-devops/blob/main/plan_issue-988.md) trustworthy. Keep the Monday schedule, full coverage (4 Linux + 5 Windows sections plus both aggregates), and fail-closed checks.

## Done when
A real GitHub `schedule` event on the default branch passes all four Linux sections, all five Windows sections and both aggregates, on source containing the fixes; a signed receipt linking that run is posted on #988; #988 is closed. A manual dispatch is readiness evidence only.

## Current verified state (GitHub, 2026-12-06)
- #988 is OPEN (labels bug, capacity/infra, result), reopened 2026-11-30.
- Scheduled runs: 2026-11-09 cancelled, 11-16 cancelled, 11-23 success (older handoff predates this), 2026-11-30 FAILED (run https://github.com/popcre/ai-devops/actions/runs/46491752796 at 95623b13: Linux sections 2-4 and aggregate failed; Windows sections 1, 5 and aggregate failed; causes: missing launcher coverage for Linux canonical-sync, a plugin path misidentified as a repository, Windows hook fixture portability, others).
- Repair: PR #2960 merged to main at f61b8972; failure reporter now targets #988. Pinned installer was run on 4837 (al8960ofc), 916 and edge-dev, each resolving to f61b8972; Windows native hook checks passed (115, 146, 38 checks). Local full task-gates suite showed the same 537 passes with three known failures (see the issue comment 2026-11-30 23:08 UTC).
- Next scheduled run: Monday 2026-12-07. Not yet observed. The "Weekly verification maintenance #988" standalone Codex task referred to in the old handoff ran on the edge-dev3 Codex host; verify it still exists, it will not survive the wipe automatically.
- Earlier manual full-matrix pass: https://github.com/popcre/ai-devops/actions/runs/44409696550 (source 124fca85) with signed proof https://github.com/popcre/ai-devops/issues/988#issuecomment-6995374136.

## Remaining steps
1. After the 2026-12-07 scheduled run, read it (event must be `schedule`, default branch, source containing f61b8972). Use the bounded waiter (`bin/ai-pr-wait` for PRs; for runs, a bounded check, never a sleep loop).
2. If it fails, inspect the exact failed jobs, check existing ownership, make a minimal fix (tests + protected merge queue), install on affected hosts via https://github.com/popcre/ai-devops/blob/main/docs/deployment.md, and wait for the next schedule. Keep #988 open while proof is pending.
3. If it passes with all nine sections and both aggregates: post a signed receipt with the run link, verify live proof on #988, close it.
4. Recreate the weekly maintenance owner (a scheduled agent task or cloud task) on the new machine/cloud if more Monday checks are needed.

## Traps and learnings
- Temporary dated triggers (PR #2656) and weekday fallback (#2681) produced no scheduled runs; GitHub can delay scheduled events. Do not rely on temporary triggers.
- GitHub-hosted Windows differs from developer hosts: native shell lookup, module loading, inherited test-directory permissions (fixes in #2671, #2676, #2678; Linux timestamp fix #2680). Windows matrix can run near its job deadline.
- Closure proof is the scheduled event only.

## Replaces
- 2026-11-19T1555Z-edge-dev3-codex-weekly-verify-proof.md

## Windows notes
Windows hosts 4837/916/edge-dev already run the installed toolkit. If the new edge-dev3 Windows 11 install should be a verified host, install the toolkit via the protected installer (bin\install-ai-devops-windows.ps1) at the current main SHA and run the native hook suites; the reviewer/test steps use Git Bash.

## Next-session prompt
```text
Repo: popcre/ai-devops (C:\repos\ai-devops, fresh worktree). Read this handoff from the repo's HANDOFF.d on GitHub: HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-weekly-verify-988.md (if not there yet, read HANDOFF.d/2026-11-19T1555Z-edge-dev3-codex-weekly-verify-proof.md and treat its state as outdated). Issue: https://github.com/popcre/ai-devops/issues/988. First action: look at the newest scheduled Verify run (Monday 2026-12-07 or later); if it passed all nine sections plus both aggregates, post the signed receipt and close #988; if it failed, fix the exact failures.
```
