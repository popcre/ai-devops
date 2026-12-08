---
issue: TBD
status: OPEN
repo: popcre/ai-devops
---

# edge-dev3 rebuilt as Windows: restore Linux build runners in WSL and the machine's scheduled jobs

Written 2026-12-06 3:00 PM EST on edge-dev3 (Ubuntu, last day before wipe) by Claude.

> **Update 2026-12-07: the rebuilt machine is named `edge-dev4`, and the name stays.** edge-dev3 no longer exists. Set the WSL Ubuntu hostname to `edge-dev4` too (`[network] hostname = edge-dev4` in `/etc/wsl.conf`), because the transcript-store writer, GitHub backup default host and watchdog pool now key on `edge-dev4`. Register the replacement runners as `edge-dev4-linux` (`-2`..`-4` where listed); `tools/ci/install-edge-dev3-runner.sh` already uses that name. Labels stay as listed. The theoracle docker runner: name it `edge-dev4` and give it labels `edge-dev4,edge-dev3,docker` until theoracle's workflows stop asking for `edge-dev3`. The `edge-dev3-route.yml` workflow and `EDGE_DEV3_*` repository variables keep their names because other repos call them. The inventory below is the pre-wipe record.

## Goal
edge-dev3 is reinstalled as Windows 11. Everything Linux-only it did must work again from WSL2 (Ubuntu 24.04) on the same box. Owner decision (Albert, 2026-12-06): "ok to run them in WSL".

## Done when
- Every runner in the inventory below shows `online` on GitHub with the same labels, running inside WSL as a service that survives a Windows reboot (WSL started at logon/boot via Task Scheduler, systemd enabled in /etc/wsl.conf).
- One real queued job proven per label (`ai-devops-linux`, `shared-db-linux`, `popdam3-linux`, `edge-dev3`+`docker`) — live proof, not just "online".
- Old offline registrations named edge-dev3-linux* from before the wipe are removed from each repo (`gh api -X DELETE repos/<r>/actions/runners/<id>`) once replacements are proven.
- Scheduled jobs listed below re-created (WSL cron/systemd timers or Windows Task Scheduler) and each proven by one run.

## Why it matters
These are the ONLY self-hosted Linux runners for shared-db (label shared-db-linux) and popdam3 (popdam3-linux); jobs targeting them queue forever until restored. Do not put them on hetz: it runs production apps and has ~11 GB free RAM (checked 2026-12-06).

## Runner inventory (repo, runner name, labels) at wipe time
```
popcre/ai-devops	edge-dev3-linux	self-hosted,X64,Linux,ai-devops-linux
popcre/ai-devops	edge-dev3-linux-2	self-hosted,X64,Linux,ai-devops-linux
popcre/ai-devops	edge-dev3-linux-3	self-hosted,X64,Linux,ai-devops-linux
popcre/ai-devops	edge-dev3-linux-4	self-hosted,X64,Linux,ai-devops-linux
popcre/demo-repository	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
popcre/designflow-backend	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
popcre/designflow-bff	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
popcre/designflow-data-syncing	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
popcre/designflow-frontend	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
popcre/designflow-item-master	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
popcre/designflow-tracking	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
popcre/infrastructure	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
popcre/shared-db	edge-dev3-linux	self-hosted,Linux,X64,shared-db-linux
popcre/shared-db	edge-dev3-linux-2	self-hosted,Linux,X64,shared-db-linux
popcre/shared-db	edge-dev3-linux-3	self-hosted,Linux,X64,shared-db-linux
popcre/shared-db	edge-dev3-linux-4	self-hosted,Linux,X64,shared-db-linux
u2giants/theoracle	edge-dev3	self-hosted,Linux,X64,edge-dev3,docker
u2giants/ai-devops-transcripts	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/ansible	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/authentik	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/backrest-wiz	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/clickup-analytics	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/compshop	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/devops-mcp	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/emailCleanup	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/hiclaw	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/licensor-source-data	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/novnc-desktop	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/popcrm-web	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/popdam3	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux,popdam3-linux
u2giants/pop-mock	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/poppim-web	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/popwordpress	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/seafile	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/synology-monitor	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/theoracle	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
u2giants/vibeflow	edge-dev3-linux	self-hosted,Linux,X64,ai-devops-linux
```
Install: in WSL, for each line download the current actions/runner Linux x64 tarball into ~/actions-runners/<dir>, `config.sh --unattended --url https://github.com/<repo> --token <reg token from gh api -X POST repos/<repo>/actions/runners/registration-token> --name <name> --labels <labels minus the default self-hosted,Linux,X64> --replace`, then install as a systemd service (`svc.sh install`) or user unit. Old Linux user units were named actions-runner-<repo>.service using run.sh; the theoracle `edge-dev3` runner used runsvc.sh. Docker Engine must be installed inside WSL (the theoracle runner carries the `docker` label). Check `bin/setup-runner-host.ps1` and `docs/self-hosted-windows-runner.md` before inventing a new helper.

## Scheduled jobs that ran on this machine (re-create)
- cron: ai-blocker-watch tick (every 10 min), ai-local-watch tick-all (every 2 min), ai-reap-shared-db-worktrees (03:23 daily), ai-housekeeping (07:17 daily), ai-memory-health (Mon 09:00).
- user timers: ai-github-backup (daily; writes the 22 GB GitHub backup on the secondary disk), ai-transcript-upload (daily, incl. --pull hetz), ai-transcript-store (daily 08:00), shared-db-runner-heartbeat (every minute), edge-dev3-runner-housekeeping (daily), ai-session-tmp-sweep (hourly), ai-headroom-autowrap (5 min), archive-installers-to-hdd.
Decide per job: Windows Task Scheduler if the toolkit has a Windows path for it, else WSL. Prove each with one run.

## Traps
- The secondary disk (3.6 TB, /mnt/secondary-hdd) is ext4: Windows cannot read it natively. Use `wsl --mount \\.\PHYSICALDRIVEn --partition 1` from an elevated shell, or copy its contents off before converting. It holds github-backup, Dropbox mirror, preserved-work (144 GB).
- Docker test containers on the old box (oracle falkordb/pgvector sandboxes) are lost with the SSD unless their volumes were exported; they were test sandboxes.
- WSL shuts down idle distros; set `vmIdleTimeout`/keep a service running, else runners go offline.

## Next-session prompt
```
In popcre/ai-devops, read HANDOFF.d/2026-12-06T2000Z-edge-dev3-claude-windows-rebuild-wsl-runners.md on main and execute it on this freshly installed Windows edge-dev4 (the rebuilt edge-dev3): set up WSL2 Ubuntu 24.04 with systemd and Docker, re-register every listed GitHub runner with its labels, prove one job per label, delete the stale offline registrations, then restore and prove the scheduled jobs.
```
