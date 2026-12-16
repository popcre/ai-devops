---
issue: 3586
status: OPEN
owner: coordinator started from this file (edge-dev4)
---

# Close-nested: DeepSeek 1214 switch, fleet sync, and three sync improvements

Written 2026-12-16 4:03 PM EST on edge-dev4 by Claude (coordinator session in
worktree `mystifying-wiles-5820c1`).

## 0. Business decisions only the owner can make

None. Both open tasks are technical work the AI does itself.

Already settled, do NOT re-ask:

- 2026-12-14: the DeepSeek reviewer uses OpenRouter model
  `deepseek/deepseek-v4.1-flash-1214:floor`. The central_admin model pool does
  not serve the reviewer, so it was left unchanged on purpose.
- 2026-12-15: skipping unchanged optional Windows installer stages is the
  chosen fix for slow Windows syncs.
- Albert never merges; the AI merges through the merge queue.

## 1. Tree closed

| Session | Final state | Branch |
|---|---|---|
| Coordinator (this session, edge-dev4) | closed | `claude/close-nested-fleet-sync-2026-12-16` (this handoff PR only) |
| One-command fleet sync for every dev machine | closed, no open tasks | `claude/focused-clarke-738765`, landed, remote deleted |
| Stop memory index size from blocking syncs | closed, no open tasks | `claude/wonderful-taussig-1dc52d`, landed, remote deleted |
| Make the Windows toolkit install faster | closed, left its own handoff | `claude/unruffled-turing-842654`, landed |

## 2. Landed (verified merged on GitHub)

- [PR #3521](https://github.com/popcre/ai-devops/pull/3521): DeepSeek reviewer
  route switched from 1017 to 1214. A live OpenRouter call returned OK.
- [PR #3532](https://github.com/popcre/ai-devops/pull/3532): `bin/ai-fleet-sync`
  syncs edge-dev, edge-dev4, hetz and 4837 in one run. The last live run
  brought all four to `76594a2a` with DeepSeek doctor OK. Stale candidate
  copies were also removed from every host (edge-dev 142, 4837 121, edge-dev4
  7). Unmerged work was saved first as local branches
  `backup/cleanup-20261216/*` in each host's installed checkout.
- [PR #3535](https://github.com/popcre/ai-devops/pull/3535): an oversized
  project memory index now compacts itself instead of stopping the sync.
- [PR #3536](https://github.com/popcre/ai-devops/pull/3536): Windows installer
  skips unchanged optional stages; adds the Windows `ai-second-opinion`
  launcher; the `mcp.env` check ignores comments.
- [PR #3587](https://github.com/popcre/ai-devops/pull/3587): the Windows
  rollout handoff (child handoff below).

## 3. Open tasks

Both tasks are independent and can run in parallel.

### Task 1: time the faster Windows installer on every Windows machine (#3586)

- Goal: prove PR #3536 makes a no-change Windows install fast on every Windows
  development machine.
- State: edge-dev4, edge-dev and 4837 are all installed at `76594a2a` or
  later, which includes #3536. Nobody has timed a second no-change run on any
  machine. Issue comment of 7:50 AM EST records only that edge-dev4 has the
  change.
- Next action: on each Windows machine (edge-dev4 locally; edge-dev and 4837
  over SSH, using the one-time interactive scheduled task if the SSH run hits
  "untrusted mount point"), run the normal protected Windows install twice
  through the route in
  [docs/deployment.md](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md).
  The second run must print `unchanged since … skipped` for the five cached
  stages.
- Done-when: each machine's second run finishes under 3 minutes, each result
  is recorded on [#3586](https://github.com/popcre/ai-devops/issues/3586), the
  issue is closed, and the child handoff below is deleted in a PR.
- Resume from: fresh from `main`. Never touch edge-alien, edge-runn-envy or
  edge-runn-xps.

### Task 2: make the Windows installer test pass under PowerShell 5.1 (#3267)

- Goal: [`tests/test-install-ai-devops-windows.ps1`](https://github.com/popcre/ai-devops/blob/main/tests/test-install-ai-devops-windows.ps1)
  passes under both Windows PowerShell 5.1 and pwsh 7.
- State: fails under 5.1 ("skills dry run did not preview the newly doubled
  copy"); it failed the same way before #3536.
- Next action: reproduce under `powershell.exe` on a Windows machine, find
  the 5.1-only difference, fix it with the smallest change.
- Done-when: the suite is green under both shells and
  [#3267](https://github.com/popcre/ai-devops/issues/3267) is closed by the
  merged fix.
- Resume from: fresh from `main`.

## 4. Child handoffs

- [HANDOFF.d/2026-12-16T1244Z-edge-dev4-claude-windows-install-rollout.md](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-16T1244Z-edge-dev4-claude-windows-install-rollout.md)
  (installer details for both tasks).

## 5. Closing this file

Delete this file in a PR once #3586 and #3267 are both closed.
