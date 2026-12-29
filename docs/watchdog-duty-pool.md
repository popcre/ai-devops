---
summary: Runbook for the watchdog duty pool, the machines that take turns running CI alarm timers with claim and lease failover.
kind: ops
status: current
read-when: Operating or debugging the CI watchdog timers and duty pool
---

# Watchdog duty pool — runbook (how alarms stay alive)

**Name:** watchdog duty pool (config key: `watch_hosts`).  
**What it is:** the set of Albert’s machines that take turns running the small
CI *watchdog* timers (queue-slow, runner-pool, membership drift, merge-queue
drift). One machine is on duty at a time (claim/lease). If that machine is
offline, another pool member takes over. GitHub’s **free** runners are backup
only.

**Read first if you are an AI agent:** implementation plan
[`plan_watchdog-local-timed-tasks.md`](../plan_watchdog-local-timed-tasks.md)
(STATUS table), then this runbook, then the owner handoff
Session handoff `2026-10-01T2205Z-edge-dev-mimo-watchdog-local-timed-tasks.md` (retired 2026-10-13).
Do not invent another name (not “runner pool”, not “failover cluster”).

## 1. Why this exists

- Paid runners (GitHub-hosted) were too expensive for alarm scripts ($1000 / 2
  weeks class spend, 2026-10-01). Alarm work is now local timers only.
- A single pinned host (`run_on_host` / `propagate_on_host`) goes silent when
  that PC sleeps or dies. Albert’s machines do not have perfect uptime.
- GitHub `schedule:` on this repo is unreliable (see
  `stuck-work-watchdog.yml` header). Local timers are primary.

## 2. Pool members (edit in `config/local-watch.json`)

| Nickname | OS | Timer | Notes |
|---|---|---|---|
| `edge-dev` | Windows | Task Scheduler `\ai-devops\…` | This desktop; installer `install.ps1` |
| `edge-dev4` | Windows (Linux duties in WSL) | systemd user timer in WSL | Former edge-dev3 hardware, reinstalled 2026-12-06. Its duties run the WSL checkout, updated as `edge-dev4-wsl` by `bin/ai-fleet-sync` |
| `hetz` | Ubuntu VPS | user crontab | `ssh vps2-direct`, user `ai`, checkout `/worksp/ai-devops` |

Add or remove machines **only** by changing `watch_hosts` in that config (a
normal branch + PR). Nicknames must match what BlockerWatch already uses
(`config/blocker-watch.json` `propagate_on_host` / `fixer_on_host`).

## 3. How duty works (claim / lease)

1. Each pool member runs the same timed ticks (see intervals in the plan).
2. Before **posting** a public alarm, the tick must hold the **claim**:
   a marker on one standing GitHub issue (number in `config/local-watch.json`
   `claim_issue`), body like `leader=edge-dev4` + UTC timestamp.
3. Lease TTL is in config (`lease_ttl_minutes`, default `max(15, 3× tick)`).
   The leader **renews** on a successful duty tick.
4. If the lease is stale or missing, any pool member may **claim** (prefer
   `watch_hosts` order). The loser logs `skip: leader=…` and does not post.
5. If **no** local claim is fresh, the free GitHub Action backup may run.
6. Never recommend paid GitHub-hosted from these tools.
7. One account per host runs duty. The leader is a hostname, so when root and
   another account both schedule `tick-all` on one host (hetz installs as
   both), root logs `root defers` and exits 0; the other account does the
   work (#2685).

Exit codes agents must understand:

| Code | Meaning | Agent action |
|---|---|---|
| 0 | Duty tick OK (leader or local-only check) | Nothing |
| 3 | Not leader this tick | Nothing; do not “fix” |
| 1 / other | Alarm or tool failure | Read `tick.log`; open/refresh the standing alarm issue |

## 4. Add a new computer to the duty pool

Do these as **one** scoped session (branch + PR + live proof). Never ask Albert
to click through them.

1. **Prereqs on the new host:** Git, Git Bash or bash, Node + jq as required by
   the tools, `bin/ai-gh` auth (`u2giants` / documented identity), repo
   checkout (worktree or clone), no secret in the repo.
2. **Host-local secrets env:** write `~/.config/ai-devops/secrets/watchdog.env`
   (chmod 600) on the host so scheduled `ai-runner-pool-watch` can see
   `RUNNER_POOL_READ_TOKEN` (mechanism in §7). Never put the value in the
   public repo or crontab line.
3. **Name:** add the host’s short nickname to `watch_hosts` in
   `config/local-watch.json` (ordered preference). Record any alias in the
   `_comment` (same style as `blocker-watch.json`).
4. **Install timers:** run the repo installer (`install.ps1` on Windows,
   `install.sh` on Linux) **or** the marked crontab block documented in the
   plan’s D2 if the host is production-constrained (hetz). Test mode
   (`AI_DEVOPS_INSTALL_TEST_MODE=1`) must not touch tasks — use it first.
5. **Verify claim path:** `bin/ai-local-watch status` (or the plan’s named
   helper) prints leader + lease age; `claim` when stale is allowed; `skip`
   when another host is fresh.
6. **One live tick** per watchdog tool on the new host; log line in
   `~/.ai-devops/<tool>/tick.log`.
7. **Failover drill** (required once per new host): freeze the current leader’s
   renewal (stop its timers or wait past TTL), confirm **this** host claims and
   posts **once**; restore the old leader and confirm it does not double-post.
8. **Proof:** attach log excerpts (claim/renew/skip + one alarm) to the owner
   issue checklist `- [ ] live proof`. Update the pool table in this file if
   the host is permanent.

## 5. Remove a machine

1. Shorten `watch_hosts` in `config/local-watch.json` (PR).
2. Disable/remove its timers (`schtasks /Change /TN \ai-devops\… /DISABLE` or
   delete the crontab block).
3. If it was leader, let the lease expire (or `release`) so the next host
   claims. Confirm no gap longer than one TTL in `tick.log` on the successor.

## 6. What an agent must never do

- Put this duty on paid GitHub-hosted or invent a second pool name/config.
- Post alarms without a fresh claim (double comments / fight Club).
- Store tokens in the public repo, argv, or logs (1Password vault
  `vibe_coding` only).
- Mutate hetz packages outside Ansible / approved install; a crontab line is
  enough for duty.
- Declare the move “done” without a two-host failover drill and live proof.

## 7. Current state (2026-10-05)

| Piece | State |
|---|---|
| Plan + this runbook | Landed in `popcre/ai-devops` |
| Shared harness | `tools/lib/local-watch.sh` (schedule / lock / log) |
| Claim/lease + tick-all | `bin/ai-local-watch` + `config/local-watch.json` (`watch_hosts`, claim issue) |
| Duty tools | `ai-windows-queue-watch`, `ai-runner-pool-watch`, `ai-reviewer-membership-drift tick`, `ai-merge-queue-drift tick`, `ai-designflow-spend-watch tick` (DesignFlow stuck checks get a hosted fallback after 30 min; paid minutes over $1/day alarm; popcre/designflow-backend#590), `ai-secret-protection-watch tick` (checks GitHub secret scanning, push protection and fork-PR contributor approval twice a day; #3981, #3984) |
| Installers | `install-ai-devops-windows.ps1` and `install.sh` schedule `ai-local-watch` on pool members |
| Free Actions backup | Watchdog/drift workflows are `ubuntu-24.04` weekly smoke + dispatch; no paid runners |
| Live failover drill | **Proven on edge-dev ↔ edge-dev3** (2026-10-05): expired lease → edge-dev3 claim → edge-dev `skip: leader=edge-dev3` → release → edge-dev reclaim. Claim issue #1288. |
| Live proof (D4) | **Proven 2026-10-05:** one tick per duty tool; runner-pool `pool: online=1 label=ai-devops-windows-qualified` (exit 0, WARN one host) on edge-dev and on duty host edge-dev3. Claim issue #1288, owner issue #1287. |
| Timer install | edge-dev Task Scheduler `\ai-devops\ai-local-watch`; edge-dev4 (WSL) and hetz crontab `*/2` `bin/ai-local-watch tick-all`. |
| Runner-pool token | **Provisioned** on every duty host via a user-only env file (below). Owner issue #1287. |

The runner-pool watchdog reuses completed verify job signals by repository, run ID and attempt within its scan window. A cold scan reads all jobs, and later scans fetch unfinished and newly listed attempts. Failed or incomplete job responses are retried.

Evidence: tests/test-ai-runner-pool-watch.sh

<!-- kb-decision {"id":"ai-devops.runner-pool-completed-cache-completed-verify-job-cache","kind":"rule","scope":"runner-pool-completed-cache","authority":"application","date":"2026-12-28","status":"settled","source":"docs/watchdog-duty-pool.md#7-current-state-2026-10-05","terms":["runner-pool watchdog","completed verify run"],"bindings":["bin/ai-runner-pool-watch"],"includes":["Reuse completed attempts, including empty results, during subsequent scans."],"excludes":["Do not cache unfinished or failed responses, or reuse an earlier attempt for a rerun."],"exception_to":[],"supersedes":[]} -->

The runner-pool watchdog strips trailing carriage returns from jq output before Bash reads it. Native Windows jq emits CRLF, so a completed run now reaches the same attempt cache as with LF output.

Evidence: tests/test-ai-runner-pool-watch.sh

<!-- kb-decision {"id":"ai-devops.runner-pool-jq-line-endings-runner-pool-jq-line-endings","kind":"incident","scope":"runner-pool-jq-line-endings","authority":"application","date":"2026-12-28","status":"settled","source":"docs/watchdog-duty-pool.md#7-current-state-2026-10-05","terms":["runner-pool watchdog","Windows jq CRLF"],"bindings":["bin/ai-runner-pool-watch"],"includes":["The runner-pool watchdog strips trailing carriage returns from jq output before Bash reads it. Native Windows jq emits CRLF, so a completed run now reaches the same attempt cache as with LF output."],"excludes":["A failed jq response is still a failure."],"exception_to":[],"supersedes":[]} -->

### Runner-pool token (`RUNNER_POOL_READ_TOKEN`)

Scheduled `ai-runner-pool-watch` needs a GitHub Administration: Read-only token
to list the runner roster. The value lives only in 1Password vault `vibe_coding`
(item `GitHub PAT ai-devops RUNNER pool read token`); installers do not copy it
into the repo or crontab.

Mechanism (no secret values in this file):

1. On each duty host, write a **user-only** env file
   `~/.config/ai-devops/secrets/watchdog.env` (chmod 600) whose contents set
   `export RUNNER_POOL_READ_TOKEN=…` (value from the vault item above).
2. `bin/ai-runner-pool-watch` sources that file when `RUNNER_POOL_READ_TOKEN`
   is not already set (override the path with `AI_DEVOPS_SECRETS_ENV`).
3. Provision the file only through a protected pipe, never argv, chat, logs,
   or a commit — e.g. `op read "op://…/RUNNER_POOL_READ_TOKEN" | ssh <host>
   'umask 077; …'`.
4. Never store the value in the public repo, the crontab line, or any log.
   Rotate by rewriting the env file on every duty host from the vault.

Keep this runbook as the **contract** the tools and docs must match. When a row
of the plan’s STATUS turns done, update §7 here in the same PR.

## edge-dev4 (WSL) runner housekeeping

edge-dev3 is retired; its Linux runners now run in WSL on edge-dev4.

Keep new runner installations under `~/actions-runners/` using
`tools/ci/install-edge-dev4-runner.sh`. Update the per-repository heartbeat
roster when relocating a service. For a move, wait for the runner's current
job to finish, preserve its registration and service settings, and verify
that it reconnects and accepts work under the new path.

In edge-dev4's WSL, install `tools/ci/edge-dev4-runner-housekeeping.py` in
`~/.local/libexec/` and its matching service and timer in
`~/.config/systemd/user/`. Reload the user systemd manager and enable the
timer. Its daily check reports old paths, unowned folders, missing or unhealthy
services, and duplicate registrations in the service journal. Findings leave
the check in a failed state for inspection. The check makes no changes to
services, folders, or GitHub registrations.
