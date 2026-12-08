---
summary: Nightly off-GitHub backup of every u2giants and popcre repository (code, wiki, issues, PRs) to edge-dev4's drive (WSL; edge-dev3 is retired), the Synology NAS and Dropbox, and how to restore.
kind: ops
status: current
read-when: Restoring a repository after a GitHub outage, or checking or changing the GitHub backup
---

# GitHub backup

`bin/ai-github-backup` runs nightly at 02:15 local on edge-dev4 in WSL (systemd user
timer `ai-github-backup.timer`, installed by `install.sh`; other hosts SKIP).
It backs up every repository the `u2giants` login can reach, which includes
the `popcre` organization.

## What is kept, and where

| Copy | Location | Contents |
|---|---|---|
| Local drive | `/mnt/d/github-backup` (edge-dev4 `D:\github-backup`) | git mirrors (+ wikis, open-PR refs), bundles, wiki bundles, Git LFS objects, metadata JSON |
| Synology NAS | `edgesynology1:/volume1/homes/ai/github-backup` | bundles, wiki bundles, Git LFS objects, metadata JSON (sent with tar over ssh; the NAS refuses rsync for this account; files whose ctime is newer than the last good copy are sent, and an unreadable tree fails the copy) |
| Dropbox | `~/Dropbox/backups/github` (edge-dev4: `D:\Dropbox`, selective sync must include `backups`; `--install` links `~/Dropbox` to `/mnt/d/Dropbox`, and a run fails rather than write to a folder without Dropbox's `.dropbox` marker) | bundles, wiki bundles, Git LFS objects, metadata JSON (Dropbox keeps version history) |

Metadata per repository (`meta/<owner>/<repo>/`): issues, issue comments,
pull requests, PR review comments, releases, labels, milestones, repo settings.
Mirrors fetch without pruning, so a branch deleted on GitHub stays in the backup.
A new code or wiki mirror (for example on a rebuilt host) is staged from every
archived bundle (local, Dropbox and NAS together): a ref kept by any copy is
kept, and the newer of two fast-forward copies wins. When two copies hold
diverged histories of one ref (for example a force-pushed PR branch), the other
copy's version is kept as `refs/backup-conflicts/<source>/<ref>`, logged once,
and the run goes on. If an archive cannot be read, that repository fails and
its local bundles are held back from the NAS and Dropbox copies until it
recovers. The mirror is published after reconciliation, and a missing default
Dropbox mount prevents a new mirror from being published. If fetch or bundle
creation fails, both off-site copies keep their last bundle. An unreadable
local bundle moves to `quarantine/` and the other archives are used.
Every forced update (code and wiki,
every night) keeps a ref GitHub rewrote as `refs/backup-conflicts/archive/<ref>`
(a later rewrite of the same ref gets a `.<sha>` suffix; nothing kept is
overwritten). This includes distinct annotated tag objects on the same commit.
An older ref whose name conflicts with a new parent or child ref moves under
`refs/backup-conflicts/ref-names/` or `refs/backup-conflicts/by-object/`.
A new mirror fetches every Git LFS
object and fails the repository each night until that fetch succeeds once.
The NAS unpacks each copy into `.incoming/` and moves files into place only
after the whole transfer arrived, so an interrupted copy keeps the last good
bundle.
Dropbox is never pruned unless a complete run sets `GITHUB_BACKUP_DROPBOX_PRUNE=1`,
and even then not on a host with no `.repo-count` baseline from an earlier run,
nor when fewer repositories are listed than Dropbox archives (add
`GITHUB_BACKUP_ACCEPT_SHRINK=1` to accept that drop).
Metadata files are replaced only after a complete download, so a failed API
call never wipes the last good copy. A repository with no commits gets a
`<repo>.bundle.empty` marker instead of a bundle.
Not covered: Actions logs/artifacts, secrets, project boards, PR review
verdicts (approve / changes requested; review *comments* are kept).

## Failure alerts

A failed nightly run opens (or comments on) the issue "GitHub backup failed on
edge-dev4" in `popcre/ai-devops`, listing only the failed stages and counts
(repository names and raw errors stay in the host journal). The run also fails if the repository list
drops by more than 10% from the last run (lost access or token scope); to
accept a deliberate drop, run once with `GITHUB_BACKUP_ACCEPT_SHRINK=1`.

## Check and restore

- `ai-github-backup --check` - OK if the last full success is under 36 hours old.
  `last-run.json` in the backup root records the last run's result.
- Restore code: `git clone <root>/bundles/<owner>/<repo>.bundle <repo>`, then
  add a new remote and push all branches and tags. For a Git LFS repository,
  copy `<root>/lfs/<owner>/<repo>/objects` into the clone's `.git/lfs/` and
  run `git lfs checkout`.
- Issues and PRs are JSON for reading or re-import; they are not re-created
  automatically.
