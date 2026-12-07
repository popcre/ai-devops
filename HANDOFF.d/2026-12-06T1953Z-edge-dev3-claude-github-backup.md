---
issue: 3114
status: OPEN
repo: popcre/ai-devops
---

# GitHub off-site backup: nightly failing, and the host is moving

Consolidated 2026-12-06 from 2026-11-26T1518Z-edge-dev3-claude-github-backup.md (no tracking issue existed; open failure alert https://github.com/popcre/ai-devops/issues/3114 is used as the issue).

> **Update 2026-12-07:** edge-dev3 was rebuilt as Windows and renamed `edge-dev4` (name stays). Its old disk is gone unless its contents were copied off first; check the NAS and Dropbox copies. `bin/ai-github-backup` now defaults to host `edge-dev4`; running the job in WSL on edge-dev4 requires the WSL hostname to be `edge-dev4` too.

## Goal
Albert asked (2026-11-25) that every GitHub repo (u2giants + popcre, now 50) is backed up somewhere separate so a GitHub catastrophe loses nothing (code, issues, PRs). Keep that running nightly and provable on all three copies, including after edge-dev3 is replaced by Windows 11.

## Done when
Backup runs nightly from its new host, `ai-github-backup --check` prints OK, last-run.json shows all repos ok / 0 failed with LFS files present in all three copies, #3114 is closed, and the installed toolkit includes PR #2912.

## Current verified state
- Tool: bin/ai-github-backup (docs/github-backup.md, tests/test-ai-github-backup.sh) merged via PRs #2865, #2904 (LFS fix), #2912 (NAS skipped old-mtime LFS files). Three copies: edge-dev3 /mnt/secondary-hdd/github-backup, NAS edgesynology1:/volume1/homes/ai/github-backup (tar over ssh; NAS refuses rsync for user 'ai'), Dropbox ~/Dropbox/backups/github.
- 2026-11-26 proof run 49/49 ok on all three copies; #2903 closed.
- NEW since the old handoff: #3114 "GitHub backup failed on edge-dev3" is OPEN. Nightly run finished 2026-12-04 4:42 AM EST with status failed, 50 repos, 1 failed (log line: "WARN u2giants/ai-devops-private-config: could not save pulls"), copies_ok true. Cause not diagnosed. Older failure issues #2868/#2791 are unrelated review-finding issues.
- Not verified: whether nightly runs of 2026-12-05 and 2026-12-06 succeeded; whether the installed checkout on edge-dev3 ever got #2912 (it was at cb0015bd; update.sh needed Albert's sudo in a shared terminal). The earlier blocked "Private memory seed" stage ("private hub health rejected the outgoing union", log ~/ai-update-2026-11-26.log) was never diagnosed.
- Known gaps by design: no Actions logs, secrets, project boards, PR review verdicts; issues/PRs are JSON, not auto-reimportable.

## Remaining steps (in order)
1. Before the wipe: confirm the three copies are current (read last-run.json / last-success in each root) and copy or re-point them. The 2.5 GB large-file set lives on /mnt/secondary-hdd, NAS and Dropbox; do not lose the only complete copy when the disk is reinstalled.
2. Decide the new host for the nightly job (a Linux host such as WSL on the Windows machine, or hetz) and reinstall the timer there; reproduce the OnFailure alert that opens/comments the "GitHub backup failed" issue.
3. Diagnose #3114: "could not save pulls" for u2giants/ai-devops-private-config (private repo, check token scope/rate limit and tool handling of that repo's PR listing). Fix via a PR with a test; re-run; confirm failed_repos 0.
4. Run a full proof run on the new host: 50/50 ok on all three copies; `ai-github-backup --check` OK; close #3114.
5. Update the toolkit on the new host so #2912 is included (the old blocked updater stage will not exist on a fresh install; if a private-memory stage still fails, diagnose via the ai-memory-sync / sync-dotfiles skill).

## Traps and learnings
- rsync to the NAS is denied for 'ai'; use tar over ssh. `git lfs fetch --quiet` does not exist (fixed in #2904). Session-backgrounded runs are killed on session restarts: use systemd-run units / a scheduled service, not a background job of the chat.
- The NAS step once skipped old-mtime LFS files (fixed #2912): verify large files on the NAS, not just repo counts.
- Muse reviewed twice (REVISE); round-2 fixes were not re-reviewed (advisory only).

## Replaces
- 2026-11-26T1518Z-edge-dev3-claude-github-backup.md

## Windows notes
This job is Linux-only today: systemd user timer `ai-github-backup.timer`, `journalctl --user -u ai-github-backup.service`, /mnt/secondary-hdd, ssh/tar to the NAS, ~/Dropbox/backups/github. On Windows 11 it must run inside WSL (systemd enabled in WSL) or on hetz; paths become /mnt/c/... or the Windows Dropbox folder mounted into WSL. WSL stops when idle unless kept alive, so a nightly timer needs a Windows scheduled task that starts it, or use hetz. This host change is a decision for the next session to take (technical, not Albert's).

## Next-session prompt
```text
Repo: popcre/ai-devops (C:\repos\ai-devops, fresh worktree). Read this handoff from the repo's HANDOFF.d on GitHub: HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-github-backup.md (if not on the default branch yet, read HANDOFF.d/2026-11-26T1518Z-edge-dev3-claude-github-backup.md). Issue: https://github.com/popcre/ai-devops/issues/3114 (open nightly-failure alert). First action: check whether the old edge-dev3 backup disk /mnt/secondary-hdd/github-backup, the NAS copy and the Dropbox copy are still intact and current, then move the nightly job to its new home before anything is wiped, then diagnose the "could not save pulls" failure for u2giants/ai-devops-private-config.
```
