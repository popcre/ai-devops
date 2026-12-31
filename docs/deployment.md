---
summary: Procedure for installing the toolkit onto a host, including live-review statuses and installer behavior.
kind: ops
status: current
read-when: Installing or updating the toolkit on a machine
---

# Deployment

For this repo, "deployment" means **installing the toolkit onto a host** — there
is no cloud release or container. `bin/ai-fleet-sync` installs only a merged
commit whose CI tests passed, one machine per platform first
(see "Update every development host" below). Canonical guide:
[`../AGENTS.md`](../AGENTS.md). First-time / disaster restore:
[`restore-from-zero.md`](restore-from-zero.md).

## Host history

- **edge-dev3 → edge-dev4 (2026-12-06).** The edge-dev3 desktop (Ubuntu) was
  wiped and reinstalled as Windows 11 under the name `edge-dev4`. It is now a
  Windows dev host (install with `bin/install-ai-devops-windows.ps1`). Its
  Linux-only duties (the self-hosted Linux CI runners `edge-dev4-linux*`, the
  transcript-store writer, the GitHub off-site backup, the runner heartbeat)
  run inside WSL2 Ubuntu on the same box, whose hostname is also `edge-dev4`.
  The router is `edge-dev4-route.yml` with the repository variable
  `EDGE_DEV4_RUNNER_HEARTBEAT`. The edge-dev3 names were retired in
  popcre/ai-devops#3203.
  `chat_transcripts/edge-dev3/` in Dropbox is history and is never rewritten.
  Dated notes below that name edge-dev3 describe the old Ubuntu install.
  **edge-dev3 no longer exists.** Its leftover Tailscale entry was removed on
  2026-12-24 (owner instruction). It is not a computer to reach, check or update.
- **t16 (owner ruling 2026-12-24): no GLM, almost no development work.** Do not
  repair, rekey or check GLM on t16. Its GLM server has failed to start since at
  least 2026-12-19 because its settings name a 1Password item that no longer
  exists; leave it. `bin/setup-machine.ps1` still tries the GLM step on every
  Windows machine, so a GLM warning from t16 is expected and needs no action.
  See [`owner-rulings.md`](owner-rulings.md) (2026-12-24).

### Why edge-dev4 keeps eight Linux runners ready

On December 14, 2026, all 37 listeners together used 4.55 GiB while
idle, counting shared memory proportionally. Seven days of local worker
records showed 6,308 jobs with an estimated peak of 15 concurrent jobs.
Keeping eight ready reduces idle memory use without limiting capacity to
eight jobs. The host operator owns this policy under [#3523](https://github.com/popcre/ai-devops/issues/3523).

The eight busiest registrations were the four shared database runners,
Oracle Docker, PopDAM and the DesignFlow backend and frontend. The selection
is fixed. Recheck a representative week of job counts before changing it.
The other 28 active registrations wake by repository across 25 projects.
One request can wake several listeners. The remaining registration belongs
to an archived project. Leave its archive protection in place.

The 29 managed listeners accounted for 3,351 MiB before shutdown. With
24 asleep, the other five used 652 MiB. These are listener measurements.
Windows can reclaim memory from Ubuntu on a different schedule.

### Install and recover the on-demand runners

  Install the merged tools/ci/edge_wake.py and config/edge-dev4-runners.tsv
  together under /opt/edge-wake. Keep the existing runners enabled. Install
  edge-wake.service (system user edge-wake) and edge-wake-tunnel.service
  as system units and edge-wake-control.service in both the ai and ci-test
  user managers. Each controller only manages its own installed units. Keep
  edge-dev4-heartbeat.service and its GitHub sign-in in ai's user manager.
  Put tools/ci/90-edge-wake.conf in each managed user unit's .service.d
  directory and reload the user manager before starting the controller.
  Without the override the old listener can leave a stale GitHub session.
  The dedicated tunnel forwards only /wake to localhost port 19837.
  Provision /etc/edge-wake/{key,tunnel} root-only from the runner wake
  signing key in 1Password and the dedicated Cloudflare tunnel respectively.
  Subscribe each managed repository to signed workflow_run and workflow_job
  events. Add lowercase repository names to /opt/edge-wake/enabled only
  after signed ping delivery. A missing signal keeps the pool online.
  Install edge-wake-archive.service and its timer under ai. Create
  /var/lib/edge-wake-recovery owned by ai with mode 0755 so both controllers
  can read missed-event timestamps and only ai can publish them. Keep
  /var/lib/edge-wake owned by the webhook receiver and readable by both accounts.
  The archived HiClaw project cannot receive hooks. GitHub accepted a
  test-runner registration while it was archived
  ([#4070](https://github.com/popcre/ai-devops/issues/4070)). Check its archive
  flag once per rotation and restore service if reopened or proof expires.
  Every 45 seconds the timer checks one project, recovering missed events
  for sleeping groups using the last 100 runs. A rotation takes about 20 minutes.
  The controller starts each repository's group on demand and waits five
  idle minutes after activity. After 7-10 continuous days asleep a group
  reconnects briefly to avoid GitHub removing registrations at 14 days.
  Update routed entries to use an absolute /home/ci-test/ runner folder when
  moving a group. The heartbeat uses process ownership and that folder to
  report ci-test state without opening its home. Shared DB's two direct test
  runners stay online and use the separate Shared DB heartbeat.
  Install the housekeeping timer in each user manager. Run the script with
  --user-only under ci-test and keep ai's system-service scan. After draining
  and deregistering an old runner, archive its folder and disabled unit outside
  the active inventory for rollback. To roll back wake management, disable
  and stop both controllers first (restores their managed services), verify
  listeners, then retire the archive timer, hooks and transport.

Separate user controllers manage only installed runner units assigned to their account. Routed ci-test status is read from its runner processes. Only ai publishes the shared heartbeat and missed-event timestamps.

Evidence: tests/test_edge_wake.py

<!-- kb-decision {"id":"ai-devops.edge-dev4-account-runner-wake-edge-dev4-per-account-runner-wake","kind":"rule","scope":"edge-dev4-account-runner-wake","authority":"application","date":"2026-12-28","status":"settled","source":"docs/deployment.md#install-and-recover-the-on-demand-runners","terms":["ci-test","edge-dev4 wake controller","runner heartbeat"],"bindings":[],"includes":["Separate user controllers manage only installed runner units assigned to their account. Routed ci-test status is read from its runner processes. Only ai publishes the shared heartbeat and missed-event timestamps."],"excludes":[],"exception_to":[],"supersedes":[]} -->

Set the edge-dev4 heartbeat unit's `ExecStart` to
`/worksp/ai-devops/tools/ci/edge-dev4-heartbeat.sh` and `EDGE_DEV4_RUNNERS` to
`/opt/edge-wake/edge-dev4-runners.tsv` so the heartbeat reads the live roster
used by the wake controller. Reload ai's user manager and start the heartbeat
service after changing its configuration.

Evidence: tools/ci/edge-dev4-heartbeat.sh

<!-- kb-decision {"id":"ai-devops.edge-dev4-heartbeat-roster-edge-dev4-heartbeat-roster","kind":"rule","scope":"edge-dev4-heartbeat-roster","authority":"application","date":"2026-12-28","status":"settled","source":"docs/deployment.md#install-and-recover-the-on-demand-runners","terms":["edge-dev4 heartbeat","EDGE_DEV4_RUNNERS","wake roster"],"bindings":[],"includes":["Run the Edge-dev4 heartbeat from the installed toolkit and point EDGE_DEV4_RUNNERS at the deployed roster shared with the wake controller. Reload the ai user manager and start the heartbeat service after changing its configuration."],"excludes":[],"exception_to":[],"supersedes":[]} -->

All routed test runner groups on edge-dev4 use ci-test. The archived HiClaw registration stays in that inventory so the test account owns the runner if the repository reopens.

Evidence: config/edge-dev4-runners.tsv

<!-- kb-decision {"id":"ai-devops.edge-dev4-routed-test-runner-roster-edge-dev4-routed-test-runner-roster","kind":"incident","scope":"edge-dev4-routed-test-runner-roster","authority":"application","date":"2026-12-28","status":"settled","source":"docs/deployment.md#install-and-recover-the-on-demand-runners","terms":["edge-dev4","ci-test","HiClaw","wake roster"],"bindings":[],"includes":["All routed test runner groups on edge-dev4 use ci-test. The archived HiClaw registration stays in that inventory so the test account owns the runner if the repository reopens."],"excludes":[],"exception_to":[],"supersedes":[]} -->

### Runner sign-ins

On edge-dev4, register AI review and fixer runners under user `ai` with
`ai-devops-ai`. Use `ai-devops-linux` for toolkit Linux test sections and
`shared-db-linux` for Shared DB's Linux tests. Before changing a workflow,
confirm that GitHub lists an online runner for its new label and that the
existing workflows still have matching runners. Update callers that pass
explicit labels. Keep matching test capacity available during the transition
until the `ci-test` runners are ready. The operating-system account enforces
isolation once the test runners move.

The sign-in runners share the `ai` user's home and its `~/.codex/auth.json`.
That sign-in must be the runners' own: run `codex login` in WSL as `ai`.
The same applies to the Antigravity (`agy`) sign-in. GLM uses the stored
coding-plan key instead (`zcode-cli key-login`), which needs no browser.

- **Never copy `auth.json` from another computer or from the Windows desktop.**
  Codex refresh tokens are single-use. A copy works until the original
  refreshes, then fails with "refresh token was already used"
  ([#3873](https://github.com/popcre/ai-devops/issues/3873): copied 2026-12-08
  and again 12-17; each copy died when the desktop refreshed it).
- **On a copied file, do not run `codex logout` or `codex login`.** Both revoke
  the stored token first, which can sign out the computer it was copied from.
  Rename the copy away, then sign in.
- Codex takes no lock between processes when it refreshes. `ai-review` and
  `review-fixer` therefore run `tools/ci/codex-auth-keepfresh.py` first: under
  one file lock it refreshes when less than a day remains.

- **DeepSeek needs two protected files** in `~/.config/ai-devops/secrets` (mode
  0600): `openrouter-reviewer-key` and `ai-openrouter-registry-database-url`.
  With only the key, `ai-deepseek-agent doctor --live` fails with "provider rules
  temporarily unavailable". The runners have no 1Password access, so pipe both in
  from the Windows side of edge-dev4 without line endings; never put a value in a
  command. Then run `bin/setup-openrouter-registry.sh` as `ai` for the client.
- **GLM needs `zai-coding-plan-key.json`** in the same folder. Pipe it in the same
  way from the Windows copy (`~/.config/ai-devops/secrets`), then run
  `zcode-cli key-login` as `ai`. Repeat both when the GLM key is replaced: this
  runner is the one computer that cannot fetch the new key itself (#4286).

Linux runner Codex sign-ins must be their own codex login, never a copied auth.json: refresh tokens are single-use, so a copy fails once the original refreshes.

Evidence: tools/ci/codex-auth-keepfresh.py

<!-- kb-decision {"id":"ai-devops.runner-codex-signin-runner-codex-sign-in","kind":"incident","scope":"runner-codex-signin","authority":"application","date":"2026-12-22","status":"settled","source":"docs/deployment.md#runner-sign-ins","terms":["codex sign-in","refresh token was already used","auth.json","runner"],"bindings":[],"includes":["Linux runner Codex sign-ins must be their own codex login, never a copied auth.json: refresh tokens are single-use, so a copy fails once the original refreshes."],"excludes":[],"exception_to":[],"supersedes":[]} -->

The edge-dev4 installer uses the invoking account by default. Choose the
non-root account with `--user` or `EDGE_DEV4_RUNNER_USER`.
New `ci-test` registrations use a clean, unpacked runner bundle set through
`EDGE_DEV4_RUNNER_TEMPLATE` and accept a short-lived registration token on
standard input. Use `--rootless-docker` for a runner that needs the account's
Docker user service. Keep the `ci-test` runner inactive until both Linux
permissions and isolation from Windows drives and process launch are verified.

Evidence: tools/ci/install-edge-dev4-runner.sh

<!-- kb-decision {"id":"ai-devops.edge-dev4-test-runner-account-edge-dev4-test-runner-account","kind":"rule","scope":"edge-dev4-test-runner-account","authority":"application","date":"2026-12-28","status":"settled","source":"docs/deployment.md#runner-sign-ins","terms":["edge-dev4","ci-test","rootless Docker","runner account","WSL isolation"],"bindings":[],"includes":["The edge-dev4 installer runs as the selected non-root account. New ci-test registrations use a clean runner bundle and accept a short-lived registration token on standard input. The explicit rootless Docker option connects the user service to its own Docker socket. Keep the ci-test runner inactive until both Linux permissions and isolation from Windows drives and process launch are verified."],"excludes":[],"exception_to":[],"supersedes":[]} -->

The ai-review and review-fixer workflows default to ai-devops-ai for sign-in jobs. The toolkit Linux test router continues to use ai-devops-linux.

Evidence: .github/workflows/ai-review.yml

<!-- kb-decision {"id":"ai-devops.edge-dev4-sign-in-runner-label-runner-sign-in-label","kind":"incident","scope":"edge-dev4-sign-in-runner-label","authority":"application","date":"2026-12-28","status":"settled","source":"docs/deployment.md#runner-sign-ins","terms":["ai-devops-ai","ai-devops-linux","review-fixer","runner sign-ins"],"bindings":[],"includes":["The ai-review and review-fixer workflows default to ai-devops-ai for sign-in jobs. The toolkit Linux test router continues to use ai-devops-linux."],"excludes":[],"exception_to":[],"supersedes":[]} -->

Use --instance with a positive number when registering multiple ci-test runners for one repository. Each instance has a distinct GitHub runner name, directory and systemd user service. Omitting --instance keeps the existing registration identity.

Evidence: tests/test-ci-edge-dev4-host.sh

<!-- kb-decision {"id":"ai-devops.edge-dev4-test-runner-instances-edge-dev4-test-runner-instances","kind":"rule","scope":"edge-dev4-test-runner-instances","authority":"application","date":"2026-12-28","status":"settled","source":"docs/deployment.md#runner-sign-ins","terms":["edge-dev4","ci-test","runner instance"],"bindings":[],"includes":["Use --instance with a positive number when registering multiple ci-test runners for one repository. Each instance has a distinct GitHub runner name, directory and systemd user service. Omitting --instance keeps the existing registration identity."],"excludes":[],"exception_to":[],"supersedes":[]} -->

Reserve the sign-in label for `ai-review` and `review-fixer`. The workflow
policy check rejects literal sign-in labels in other workflows and Linux
test routing, and rejects test labels in `ai-review` and `review-fixer`.
It checks the configured labels alongside `ai-devops-ai`, `ai-devops-linux`
and `shared-db-linux`.

Evidence: tests/test-check-runner-labels.sh

<!-- kb-decision {"id":"ai-devops.workflow-runner-label-separation-workflow-runner-label-separation","kind":"incident","scope":"workflow-runner-label-separation","authority":"application","date":"2026-12-28","status":"settled","source":"docs/deployment.md#runner-sign-ins","terms":["runner separation","sign-in label","test label","workflow policy"],"bindings":[],"includes":["Reserve the sign-in label for ai-review and review-fixer. The workflow policy check rejects literal sign-in labels in other workflows and Linux test routing, and rejects test labels in ai-review and review-fixer. It checks the configured labels alongside ai-devops-ai, ai-devops-linux and shared-db-linux."],"excludes":[],"exception_to":[],"supersedes":[]} -->

### Isolate the test runner from Windows on edge-dev4

On Ubuntu-24.04 WSL2, keep `/home/ai` at mode `0700`. Preserve the existing
systemd, default-user and network settings in `/etc/wsl.conf` and set these
Windows drive and process options:

```ini
[automount]
enabled=true
options="metadata,uid=1000,gid=1000,umask=077"
[interop]
enabled=false
appendWindowsPath=false
```

On edge-dev4 the mounted `/mnt/c` and `/mnt/d` are mode `0700`, owned
by `ai:ai`. This preserves access to the Windows backup and Dropbox paths
for `ai`. The guard does not change permissions on `/mnt` or WSLg.

WSL 3.0.5 still exposed an enabled `WSLInterop` handler after both a
distribution restart and a WSL shutdown. On this host, which has only one
registered distribution, install the following root-owned unit at
`/etc/systemd/system/edge-dev4-ci-disable-wsl-interop.service`. Enable it as
root with `systemctl enable --now edge-dev4-ci-disable-wsl-interop.service`.
It disables the Windows executable handlers before the `ci-test` user
manager (UID 1001) starts. Binfmt registrations can be shared across WSL
distributions. Check the host's distribution inventory before reusing this
unit elsewhere.

```ini
[Unit]
Description=Disable Windows executable handlers for the edge-dev4 test runner
After=systemd-binfmt.service
RequiresMountsFor=/proc/sys/fs/binfmt_misc
Before=user@1001.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh -ec 'for entry in /proc/sys/fs/binfmt_misc/WSLInterop*; do if test -e "$$entry"; then echo 0 > "$$entry"; fi; done'

[Install]
RequiredBy=user@1001.service
```

Before restarting, check for active `Runner.Worker` jobs, and check that none of
these is running: `build.py`, `ai-transcript-store`, `ai-transcript-upload`,
`edge-dev4-transcript-dropbox`, `ai-github-backup`. A restart stops them partway
(#4252). After the restart, confirm that both "WSL keepalive" scheduled tasks in
Windows are running, then
check the guard, runner services, heartbeat timers and backup paths. Verify
as `ci-test` that neither Windows drive can be traversed, all `WSLInterop*`
handlers are disabled or absent, and rootless Docker can run Alpine. A
read-only container bind mount of either protected root must deny traversal.
The [live results for #4070](https://github.com/popcre/ai-devops/issues/4070)
include the installer guard check. For rollback, keep test runners inactive,
remove the guard from the test account's user manager with
`systemctl disable --now edge-dev4-ci-disable-wsl-interop.service`, restore
`/etc/wsl.conf.bak-4070` and restart Ubuntu after its active jobs finish.

On edge-dev4 Ubuntu-24.04, private DrvFs mount permissions and a boot service required by the ci-test user manager block Windows drive access and disable WSLInterop handlers before test runners start. The sign-in account keeps access to the Windows backup paths, and ci-test keeps rootless Docker.

Evidence: tools/ci/install-edge-dev4-runner.sh

<!-- kb-decision {"id":"ai-devops.edge-dev4-wsl-windows-isolation-edge-dev4-wsl-windows-isolation","kind":"rule","scope":"edge-dev4-wsl-windows-isolation","authority":"application","date":"2026-12-28","status":"settled","source":"docs/deployment.md#isolate-the-test-runner-from-windows-on-edge-dev4","terms":["edge-dev4","WSLInterop","ci-test","DrvFs","rootless Docker"],"bindings":[],"includes":["On edge-dev4 Ubuntu-24.04, private DrvFs mount permissions and a boot service required by the ci-test user manager block Windows drive access and disable WSLInterop handlers before test runners start. The sign-in account keeps access to the Windows backup paths, and ci-test keeps rootless Docker."],"excludes":[],"exception_to":[],"supersedes":[]} -->

### Verify a runner wake-up

1. Confirm the receiver, tunnel, user controller and recovery timer are
   active. The controller restores listeners if transport health fails.
   Stopping the controller also starts the managed services.
2. Choose an idle test repository and confirm its listener stopped. Trigger
   a trusted job through the normal router. Check the assigned host in the
   job results. A hosted fallback can pass without exercising this computer.
3. Confirm the listener connects without a session conflict, finishes the
   job and stops after five idle minutes. Verify the daily inventory reports
   no unhealthy units and the availability report reflects the change.

The first trial left a stale GitHub connection. The group interrupt lets
the listener sign out cleanly. The controller briefly freezes the group
and checks again for a worker or a new request before stopping it. A second
trial read an old offline report. The router now refreshes that answer once
after 12 seconds and retains the hosted fallback. If reports stay stale,
check the heartbeat journal. During rollout, empty Git objects stopped
publication. Preserving the damaged local cache and letting the publisher
rebuild it restored updates.

The [cold-start test](https://github.com/popcre/demo-repository/actions/runs/49455069741)
ran on edge-dev4 and returned to sleep. The rollout check recorded 26
successful completions across 11 listeners. It did not exercise every
repository. Changes landed in [#3524](https://github.com/popcre/ai-devops/pull/3524),
[#3528](https://github.com/popcre/ai-devops/pull/3528) and
[#3529](https://github.com/popcre/ai-devops/pull/3529).

For the dated edge-dev3 HTS continuation, see the
[visible maintenance-route feasibility record](verification/hts-maintenance-route-feasibility-20261011.md).
It distinguishes the supported visible installer from this session's unavailable
native desktop access; it grants no privilege or installation authority.

The one application-source exception is the centrally sealed DesignFlow
backend sandbox target. Its approved source push uses the repository's existing
Cloud Build route and requires the committed target manifest, local review-gate
declaration, and independent exact-head approval described in
[`context-spec.md`](context-spec.md). It grants no manual Cloud Run or other
cloud mutation.

## Machine classes (binding)

Two classes of host exist. Mixing them up has already caused repeated
wrong installs.

| Class | Hosts | What they get | What they must never get |
|---|---|---|---|
| **Dev** | Windows/Ubuntu development computers (Claude Desktop, Codex, editors) | Full toolkit: bootstrap/install, skills, MCP, reviewers, wrappers, secrets wiring | — |
| **Networking only** | **`edge-alien`, `edge-runn-envy`, `edge-runn-xps`** | SSH key, SSH config, hostnames, Tailscale | The ai-devops toolkit in any form (`bootstrap-windows-dev.ps1`, `install.sh`, `setup-machine.ps1`, skills, MCP, reviewers, agents, model config) |

**Rule:** if the hostname is one of the networking-only hosts, stop. Do not
clone-and-install, do not "reconcile", do not run a setup script to "clean up"
an MCP entry. Networking-only means networking only. CI runners and alien
gateway boxes are not development machines.

When a new non-dev host is added, it joins this table in the same change that
introduces it. Concrete addresses and keys stay in the private machine atlas
(`ai-private-config path machine_atlas`).

## What "deploy" means here

- GitHub Actions runs offline Linux and Windows verification only. It never
  installs onto or mutates a production machine.
- **No** container image, registry, or tag pattern — nothing is built or
  published.
- **No** hosting platform, Coolify/Supabase app, or project ID.
- The toolkit is git-cloned to `/worksp/ai-devops` and installed locally with
`install.sh`. Access to the host is via ordinary SSH; there is no deploy
  automation over SSH.

Dotfiles sync uses commands-only repair tools for the repo-owned reviewer
launchers (Codex, GLM, Muse, Antigravity, DeepSeek). The shared list is `config/machine-tools.tsv`.
Use `bin/ai-machine-tools-doctor` to check it, then the matching narrow installer
in `bin/`. These tools do not change secrets, MCP, SSH, packages, or services.
The generic executable loop in `install.sh` remains the Ubuntu fresh-install
owner and is intentionally unchanged.

A new script in `bin/` is therefore NOT a usable command on Windows until it
also has a row in `config/machine-tools.tsv`. Ubuntu picks it up from the
`install.sh` glob, which hides the gap; the Windows launchers come only from
the catalog. Add the row in the same change that adds the script, or sessions
will be told to run a command that does not exist on the machine.

The scoped `az-mail` command is provisioned during the Ubuntu secrets stage and
Windows machine setup. Its private host allowlist comes from the protected
machine config; unsupported hosts receive no mailbox certificate.

The Windows runner maintenance boundary is the one narrow exception to the
global command catalog. Its explicit `.ps1` entrypoints are installed only by
an elevated administrator following
[`independent-windows-runner-setup.md`](independent-windows-runner-setup.md).
They create one fixed S4U scheduled task and a hash-verified protected payload;
they are deliberately not added to `config/machine-tools.tsv`. Installation,
update and removal are protected deployment actions and require the repository
task gate plus exact-host approval. Offline tests must mock Task Scheduler and
ACL behavior and may not register a real task.

## Install

```bash
cd /worksp/ai-devops
./install.sh
```

`install.sh`:
1. Verifies/installs base dependencies (`git`, `curl`, `jq`, `ripgrep`,
   `unzip`, `python3`, `pip3`, and `gh`). It detects, installs, and verifies
   `node`, `npm`, and `npx` independently.
2. Creates `/etc/ai-devops/` and `/var/log/ai-devops/`.
3. Seeds `/etc/ai-devops/models.env` and `server.env` from the examples **only if
   absent**, then runs the versioned merge-based config migrator (never
   overwrites user values).
4. Authenticates and fast-forwards the private protected-configuration checkout,
   then resolves SSH topology and provider identifiers through
   `ai-private-config`.
5. Symlinks executable Unix entrypoints in `bin/` into `/usr/local/bin/`.
   Windows-only `.ps1`/`.bat` files are not chmodded or linked, so an update
   leaves the Git checkout clean. The next stage installs the managed
   `hooks/post-merge` reviewer auto-requalification hook (#804) through
   `bin/ai-install-post-merge-hook`: after a pull merges new reviewer wrapper
   code, any reviewer whose live qualification no longer matches its
   installed wrapper, runtime, or preloader bytes is re-qualified
   automatically (`ai-review-preflight requalify`); a failed requalification
   is recorded with `ai-reviewer-issue record` and printed. A hook without
   the managed marker is foreign and left untouched.

   **Installed checkout main guard (#1836).** The same step installs the
   managed `hooks/reference-transaction` hook. In the `prepared` state it
   refuses any update of `refs/heads/main`, and a commit move of `HEAD` in
   the primary worktree while it is detached or on `main`, so a plain
   `git pull`, `merge`, `reset`, or detached `checkout` there fails with
   guidance naming `update.sh` / `bin/install-ai-devops-windows.ps1`.
   The one allowance is value-preserving: `git pack-refs` (also reached
   through `gc`/`maintenance` after a fetch) rewrites each loose ref
   through a create-then-delete pair that never changes what `main`
   points at, and those two transaction shapes pass (#2535); every move
   to a different value, and any delete whose value is not already
   preserved in `packed-refs` under the loose ref, is still refused.
   Git rewrites the index and files before the ref, so when the refused
   target is existing history (already contained by a ref or FETCH_HEAD,
   or older than HEAD: fast-forward pull or merge, reset, checkout), the same git process's `aborted` call
   puts them back (`git read-tree -m -u <refused> HEAD`, keeping untracked
   files). A refused new commit (local commit, amend, cherry-pick, any merge
   commit) is never restored, because its staged files may be the user's own
   work; the message says to undo a refused merge with `git merge --abort`.
   Git resolves hooks through the common dir, so it also runs in linked
   worktrees; remote-tracking refs (`git fetch`), tags, other branches, and
   linked worktrees' own `HEAD` are always allowed, including a new
   linked worktree's first `HEAD` (git 2.53 writes it from the primary;
   the hook tells it apart by which `HEAD.lock` git holds). The protected installers
   are unaffected because they run every ref-moving git command with
   `core.hooksPath` pointed at an empty temporary directory (update.sh's
   candidate/advance/rollback commands; the Windows installer's
   fast-forward), so no hook runs for them. This is an accident guardrail,
   not enforcement: anyone can bypass it the same way (for example
   `git -c core.hooksPath=<empty> pull`) or by removing the hook. The
   `hooks/post-merge` unprotected-advance recorder and the `ai-task-gates`
   warning stay in place as the second layer. Rollback is a merged revert
   installed as a newer commit ([Rollback](#rollback)); `uninstall.sh` removes the owned hook. The Windows installer
   runs the same script (and its own end-of-run requalify) on its real
   (non-dry-run) path.
6. Runs the canonical `ai-install-skills` installer so client-specific and shared
   skills use the same collision-safe behavior on Ubuntu and Windows. The shared
   global refresh also covers existing ZCode and MiMo homes without creating
   absent client homes. It refreshes recognized older template bodies, preserves
   machine sections byte-for-byte (including Windows CRLF), and leaves unknown
   local edits untouched unless explicit adoption was requested. The shared
   `ask-glm` skill reaches both Claude and Codex. Secret setup injects
   the Z.ai Coding Plan key from 1Password, proves a real GLM-5.3 OpenCode
   agent call, and installs the protected Muse review profile into its isolated
   configuration root; non-interactive updates reuse the existing protected
   bootstrap file automatically and never change normal Claude/Codex
   authentication. The user install also prepares DeepSeek's
   protected per-user key store. Its reviews read that store without
   calling 1Password; `ai-deepseek-agent store-key` explicitly refreshes it
   after key rotation.
7. Clones, validates, and manually seeds the private portable-memory hub. On a
   new Claude home with no project memory yet, this truthfully reports a
   fresh-machine seed and uploads nothing; matching project memory is applied
   by a later explicitly initiated sync after Claude creates the project.
8. Schedules **BlockerWatch** — the `ai-blocker-watch` system (optional stage):
   a marked, idempotent user crontab entry running `ai-blocker-watch tick`, so
   legacy wait records on this machine are re-surfaced (registration is OUT;
   #1183 child 3). Windows
   machines get the same outcome from `bin/install-ai-devops-windows.ps1`, which
   registers the Task Scheduler job via the same `schedule` command. Only the
   machine named by `propagate_on_host` in `config/blocker-watch.json` posts
   blocker comments; every other machine just wakes its own sessions.
   The Windows installer also schedules `ai-reviewer-start-watch tick` every
   `schedule_every_minutes`, but only on the one machine named by
   `run_on_host` in `config/reviewer-start-watch.json`: it reroutes shared-db
   reviewers that were drawn but never started, and drawing the replacement
   needs this machine's `ai-review-preflight` and reviewer wrappers. Its state
   and `tick.log` live in `~/.ai-devops/reviewer-start-watch`.
9. Schedules the shared-db worktree reap (optional stage): one marked,
   idempotent `ai-reap-shared-db-worktrees schedule` registration per platform
   (Task Scheduler on Windows, user crontab elsewhere), so merged shared-db
   worktrees retire themselves daily on every agent machine. Machines without a
   shared-db checkout schedule the sweep anyway; the run exits 0 with nothing
   to reap until one appears. All safety refusals live in shared-db's reaper.
   CI **watchdog** timers (queue-slow, runner-pool, drift) belong to the
   **watchdog duty pool** — see [`watchdog-duty-pool.md`](watchdog-duty-pool.md)
   for claim/lease rotation and how to add a machine; never paid GitHub-hosted.
   The installer schedules `ai-local-watch tick-all` (Task Scheduler / user
   crontab) only on hosts listed in `config/local-watch.json` `watch_hosts`
   (edge-dev, edge-dev4, hetz). That single entry claims the duty lease and
   runs the four watchdog ticks. GitHub Actions stay as a free weekly backup.
   The installer (and `bin/install-ai-devops-windows.ps1`) also schedules
   `ai-reviewer-logs-sync` hourly on every machine: it uploads that machine's
   complete reviewer logs (incident packages, scoreboard, invocation events,
   lifecycle runs, `.ai/reviews` reports) as encrypted bundles to the private
   repository `u2giants/ai-devops-reviewer-logs`. Read the whole fleet with
   `ai-reviewer-logs-sync view` (key in 1Password; see its `--help`).
   `uninstall.sh` and a failed install's rollback remove the timer.
10. Records exact source, config, owned symlinks, config files, managed
    skill markers, and hashes in `/etc/ai-devops/install-manifest.tsv`.
11. Runs `ai-devops doctor`. Its **Install lag** section reports how far the
    installed tools sit behind `origin/main` (from the manifest on Ubuntu and
    the `source-sha` receipts in the Windows `.cmd` shims). It reports only —
    installing stays a deliberate act; a closeout reads this before calling a
    toolkit change live (#2367 step 5.2).

The Windows bootstrap selects WinGet packages by source and package ID.
`Python.Python.3.13` selects the Python 3.13 release line and permits patch
updates. Recovery-critical npm/MCP and model versions are governed by
`config/tool-versions.json`. `tests/test-tool-version-pins.sh` checks the pinned
consumers and guards against mutable npm `latest` specifiers.

Every operation is an explicit required, optional, or skipped stage. The final
summary names every result, and any required failure makes the installer
nonzero after preserving the successful earlier stages. Secrets are required
when an interactive/token-backed install selects them; `--require-secrets`
forces that mode and `--skip-secrets` records an intentional skip.

Idempotent — safe to re-run.

Reviewer-safety paths are listed in `config/task-gates.json`. They include the
reviewer wrappers and the reviewer-binary version pins (`config/muse-code/**`,
`config/opencode/version`, `config/provider-cli-versions.json`), because those
pins choose which reviewer program runs. A release that only re-pins a reviewer
binary therefore uses this same reviewed install route (#1650).

**Release live review check (#1783).** When the release range changes shared
review code (the paths in `review_shared_code_paths_regex`,
`tools/lib/review-capabilities.sh`), `authorize-install` also requires commit
statuses `ai-devops/live-review/linux` and `ai-devops/live-review/windows` =
`success`, created by `u2giants`, on the exact target. From an Ubuntu review
host signed in to `gh` as `u2giants`, run
`ai-release-live-check fleet --target-head <full SHA>`: it runs one real
DeepSeek review of a tiny fixture from the candidate's own code on this host
and on Windows host 4837 (over `ssh 4837`), then posts both statuses. A status is `success` only when that review
returns APPROVE on the benign fixture; REVISE, REJECT, contradictory `## Verdict` blocks, or no verdict posts
`failure`. Use
`--provider muse` during a DeepSeek outage. Never run it on EDGE-ALIEN or Envy.
`ai-release-live-check verify --target-head <SHA>` shows the recorded result.
Plan: [plan_release-live-review-check.md](../plan_release-live-review-check.md).

For an update containing reviewer-safety paths, leave the installed checkout
unchanged while preparing two linked worktrees: a disposable installation
candidate at its current HEAD and a separate reviewer candidate at the exact
merged target. From the installation candidate, run the target worktree's
reviewed gate with `start --class installation`, then advance only that
candidate to the target commit. Declare the separate reviewer candidate as
`reviewer-safety` and obtain its read-only exact-head independent `APPROVE` review.
Run `ai-task-gates authorize-install --target-head <full SHA>
--installed-checkout <canonical checkout> --installed-launcher <managed
ai-task-gates launcher> --review-report <exact-head APPROVE report>
--reviewer-approval <exact-head APPROVE report>`. On Windows, pass
the managed extensionless launcher; on Ubuntu, pass its symlink. This separate
installation task leaves `check --before deploy` forbidden for a reviewer-safety
change. The authorization binds the candidate, review, installed checkout,
launcher, and the installed checkout's actual HEAD in the same Git repository, and is consumed
once by the Windows installer. Fetch `origin/main` immediately before issuing
authorization; the target must be a merged release (in fetched `origin/main`
history). Linux `update.sh` and the Windows installer both accept it even
after later merges and install exactly that SHA, never the newer tip. If
another session fast-forwards the installed checkout during the review, the
authorization accepts a move that stays inside the declared start..target
range and binds the checkout's actual HEAD; a move backward, sideways, or past
the target still stops. On Linux the installed manifest must still attest
that HEAD, so a bare pull without a reinstall still stops there. The
installed checkout must be the durable primary checkout and the launcher must
have its supported canonical path. Only after it passes may the
canonical checkout fast-forward and the supported installer run. Verify the
installed command hashes and routing afterward. On Windows, pass
`-RepoPath <canonical checkout> -ExpectedHead <full target SHA>` to the
reviewed target worktree's `bin/install-ai-devops-windows.ps1`; running that
worktree's `update.sh` on Windows routes to exactly this command (#2709). The old
installed bootstrap and installer do not have this gate and cannot perform the
first protected migration. The full target installer refreshes the managed
command launchers and source receipts before consuming authorization.
The Windows installer compares the managed launcher receipt with the fetched
release, so it also detects a checkout that was advanced before the installer
started. It refuses a reviewer-safety change without both `-ExpectedHead` and
the matching one-use authorization, including when invoked through bootstrap
or setup. Windows bootstrap may provision the fixed `Git.Git` prerequisite
when Git is absent. It verifies the checkout before installing jq or Python,
then authorizes the selected source before runner setup, WinGet configuration,
provider installs, remote access, or machine setup. `-ExpectedHead` pins a
merged source through delegated setup even if `main` advances. The full Windows
installer prepares the standalone ZCode CLI before refreshing the launcher
receipt, including when invoked through the normal update route.
Direct `setup-machine.ps1` and the legacy developer-computer launcher use
the same pinned source gate before their package and configuration work.
After a launcher write is interrupted, the normal installer first restores
the exact recorded prior launcher and PATH state under its installation lock,
then checks the pending one-use authority. A changed launcher or PATH stops
the retry for manual repair.
The source-only gate retains a pending authorization until the full
installer finishes and refreshes the managed command launchers; a failed full
installation can retry against the same pinned target. Legacy launchers
without a receipt need the same one-time path. If both managed gate launchers
are absent, use `authorize-install --first-install` with a separate exact-head
review whose approved report contains the exact line `Approved first-managed-install.`. This applies even
to a newly cloned checkout: a clone reflog does not establish installation
history.
If another managed launcher remains, or just one gate launcher remains,
use `authorize-install
--recover-launchers` with a review naming
`Approved partial-managed-launcher-recovery.`. The authority records hashes for every
present managed launcher, exact absence of the missing gate launcher files,
and the installed gate source hash. The installer checks them again before
writing either file.
The full installer refreshes launchers after ordinary updates as well, so the
next release starts from the current installed-source receipt. A source-only
update must be followed by a full install before beginning another release.
If the Windows source-only step already reached the pinned target, declare a
fresh installation task at that target in the installed checkout. The deploy
precheck verifies both launcher routes and the older committed receipt over
the full release range. Reviewer-safety and protected changes still require
their applicable installation route.
For Windows four-line launchers, use the explicit
`authorize-install --legacy-migration` route, including a reviewed cross-commit
update. Linux legacy migration remains an unchanged-checkout operation. The
independent exact-head review must examine the change since the installed
commit (untouched code blocks only if it makes the installation unsafe) and the
`legacy-managed-launcher-refresh` operation; its approved report must contain the exact line `Approved legacy-managed-launcher-refresh.` for that
operation. The one-use authority records hashes of both launcher files and
the original installed gate source, which the installer checks again before
refreshing the launcher receipt. It retains the original checkout baseline
through source-only advancement and launcher stamping; the original source
hash is verified against that exact commit, not the newer working tree.
This route refuses launchers that already have a receipt. Receipted Windows
updates bind the actual old checkout and the original receipt SHA separately,
so a clean checkout that is ahead of its receipt is never substituted for the
receipt's release range. An altered receipt or original-source binding refuses.
Produce an operation's review with `bin/ai-review-install` (the retired
`ai-review <provider> final-check --operation` was deleted in #2131). Run it
from the clean exact-target review worktree that shares the installed
checkout's Git ownership:

```bash
bin/ai-review-install --provider glm --implementer claude   --operation first-managed-install --base <installed commit> --tests 'tests/run-parallel.sh'
```

**New machine (no reviewer installed yet).** The managed reviewers (GLM, Muse,
DeepSeek) arrive with the install this review authorizes, so a first install
cannot use them. Use `--provider codex`: it needs only the Codex CLI on `PATH`
and signed in (`codex login status`), and it runs from the review worktree's
own `bin/` with no managed launcher, key file, or prior install (on Windows it
also uses the built-in Windows PowerShell, or PowerShell 7 when present).
Install the CLI with `npm install -g @openai/codex` if it is absent.

It accepts only `legacy-managed-launcher-refresh`, `first-managed-install`,
`partial-managed-launcher-recovery`, and `stale-linux-manifest-recovery`. It
runs `--tests` first (a failure starts no reviewer), opens a `final-check`
review-lifecycle run whose provider differs from `--implementer`, records the
passing test-output digest, and asks one reviewer through
`bin/ai-review-simple --prompt-appendix` with the operation request from
`tools/lib/review-operation.sh`. Only the reviewer's own text may contain
`Approved <name>.`. The wrapper writes the report under `.ai/reviews/` with
its own header (`reviewed commit`, `source digest`, `operation`) above
`## Result` and a terminal `## Verdict`, then finishes the lifecycle run with
that report. It prints the report path; pass it as both `--review-report` and
`--reviewer-approval`. It exits non-zero unless the verdict is `APPROVE` and the
approval line is present. It needs Git Bash on Windows, `jq`, a working
Python 3.8+ (the Microsoft Store `python3` alias is refused; install with
`winget install -e --id Python.Python.3.12`), and the reviewer's runtime and
key. For `stale-linux-manifest-recovery`, run it on the affected Linux host:
the wrapper itself reads `/usr/local/bin/ai-task-gates` and
`/etc/ai-devops/install-manifest.tsv` (no caller input) and writes the stale
manifest SHA and hash plus the live installed SHA and gate hash into both the
reviewer request and the wrapper-written report header. If that host evidence
cannot be read, no reviewer starts.

The route accepts only the supported `popcre/ai-devops` and redirected
`u2giants/ai-devops` GitHub origins. It compares the full release range,
including deleted paths, and refuses a divergent or dirty candidate. The
first rollout uses the reviewed gate from the target worktree, so an older
installed gate does not need to understand these new options.

For a first Ubuntu installation at an unchanged commit, start a separate clean
installation task and obtain an assigned AI reviewer's read-only `APPROVE` for the exact
target source and `first-managed-install` operation. From that task's exact
target worktree, issue `authorize-install --first-install` with the target SHA,
canonical checkout, `/usr/local/bin/ai-task-gates` launcher, approved report,
and the same report as `--reviewer-approval`; then invoke the target `install.sh`. The canonical launcher
and manifest must be absent before authorization. Both Ubuntu and Windows
first installation require the reviewed one-use authority. For a
same-source maintenance reinstall, omit `--first-install`: the check requires
the installed source receipt to match the current commit and gate bytes. The
Ubuntu `/etc/ai-devops/install-manifest.tsv` supplies that receipt; the Windows managed Bash and
`.cmd` launchers carry matching source commit and SHA-256 markers and must
match the installed command and user profile routes. The Windows
machine-tools installer writes those markers when it installs launchers.

The installer does not enable recurring memory synchronization. Automatic
memory writers remain disabled; a manual private-hub union is the qualified
production policy.

Skill-only maintenance supports preview and a recoverable legacy migration:

```bash
ai-install-skills --dry-run
ai-install-skills --keep-orphans
ai-install-skills --adopt-globals
```

For a narrow refresh, preview with `ai-install-skills --dry-run --only
shared-db-change --only shared-db-handover`. A real narrow install requires
an explicit `installation` task in the clean merged candidate worktree and
`--reviewer-approval REPORT`: the candidate's `scoped-skills-install` action
validates its own committed gate, installer and helper, exact-source independent
lifecycle APPROVE, and passing bound tests. It accepts global skills only,
canonical client homes, exact names, and no audit destination override. The
current scoped lane is qualified on Linux and requires `flock`; other platforms
retain the existing full installation route, and unsupported scoped runs fail
closed.
The installer retains the prepared plan digest in a non-exported shell variable;
it refuses changed plan metadata before copying and before issuing a receipt.
The lane adds no admission bypass; existing lifecycle-store configuration remains
part of the same-user trust boundary.

It copies verified committed files from a private snapshot under the same
writer lock used by full installs of this installer version; local changes get a unique recoverable
backup. A verified scoped receipt under
`~/.local/state/ai-devops/scoped-skills/` records the full candidate SHA, critical
source hashes, exact names, absolute destinations, installed file hashes,
approval identity and report hash, and backup hashes checked against pre-install
content. Receipt publication re-runs the same exact-source approval gate and
captures its validated result directly. Audit, lock, trim-stage, receipt and
selected destination paths reject unsafe symlinks, hardlinks and wrong file
kinds before scoped writes. Source skills carrying installer-owned managed
markers are refused before copying. This receipt does not
advance or attest the full toolkit installation: the primary checkout,
launchers and full installation manifest stay unchanged. The full route retains
existing cache symlink support with a diagnostic. Nested first-sync adoption
reuses an inherited descriptor only after canonical lock-inode validation, and
every invocation still flocks it; inherited values never waive approval.
Legacy installer versions do not acquire this lock, so a scoped host operation
must be serialized against any active legacy installer. Repeat `--only` for each exact
skill name; unknown names and selected shared/client collisions fail before any
writes. `--dry-run` previews the same selection. Scoped refresh retains normal
local-edit backups and the install audit log, but does not touch unrelated
skills, retired skills, globals, Git identity, or command launchers. Codex is
still skipped when its home directory is absent. `--adopt-globals` and `--log`
cannot be combined with `--only`. Omitting `--only` retains full installation.

On Windows, `bin/install-ai-devops-windows.ps1 -SkillsDryRun` previews skill and
global operations and skips repository, tool, and login work. Both installers
retire skills automatically: any skill they previously installed (marked with a
`.ai-devops-managed` file) that the repo no longer ships is moved into
`<client>/skills-quarantine/`. Skills ai-devops did not install — vendor skills
shipped with the client, or hand-authored local ones — carry no marker and are
never touched. Pass `--keep-orphans` (Bash) to opt out.

### Preview-first reconciliation

Every install classifies each skill before touching it and prints one line per
skill. The same lines appear in a dry run and in a real run, so the preview is
the plan:

| Line | State | What happens |
|---|---|---|
| `+ name` | absent | installed |
| `= name` | identical | nothing is written |
| `~ name` | update | only the changed files are copied |
| `! name … LOCAL EDITS` | an installed file was edited by hand | copied to `<client>/skills-backup/<name>`, then updated |
| `! name … never installed it` | a directory we do not own is in the way | copied to `<client>/skills-backup/<name>`, then adopted |
| `- name retired` | the repo no longer ships it | moved to `<client>/skills-quarantine/<name>` |

Two rules make this safe. **Files inside a managed skill that the repo does not
ship are never deleted**, so a local extension survives every update; only files
the installer itself wrote and the repo has since dropped are removed. And
**anything replaced that held local edits is copied somewhere recoverable
first** — nothing is ever deleted outright.

The `.ai-devops-managed` marker records a SHA-256 for every file the installer
wrote. That record is what tells a hand edit apart from an ordinary source
update. Markers written before this existed carry no hashes; a skill under one
that differs is treated as locally edited, so the first run after upgrading may
report edits that are really just old installs. That is deliberate — it backs
the copy up rather than assuming.

**Globals are never replaced without being asked.** `~/.claude/CLAUDE.md` and
`~/.codex/AGENTS.md` carry per-machine sections, so a differing global is
reported and left alone. `--adopt-globals` (Bash) or `-AdoptGlobals`
(PowerShell) is the explicit managed boundary: it copies the installed file to
`<client>/globals-backup/` and prints the one-line restore command before
replacing it.

**Windows reruns skip optional stages whose inputs did not change.** The
GitHub login check (re-checked daily), the SSH copy of the GitHub login and the
blocker-watch, worktree-reap and local-watch scheduled tasks (re-checked weekly)
each record what they read at their last successful run in
`~\.local\state\ai-devops\install-stages\`. A changed script, config, login
file, profile, task definition or repository path, a failed run, or
`-RefreshAll` runs the stage again (`bin/windows-install-stage-cache.ps1`,
`tests/test-windows-install-stage-cache.ps1`). The source gate, install
authorization, skills, globals and the launcher receipt run on every install.
A no-change rerun on edge-dev4 took 54-88 s before this and 18 s after.

Both installers implement the same engine, and `tests/test-installer-parity.sh`
proves it: same file set, byte-identical markers, and a refresh with one after
an install by the other reports "up to date" rather than inventing local edits.

## Reviewer approval (no human approvals)

Owner ruling 2026-09-28 (#996): no human approves anything. Every gate that
once took an owner request now takes `--reviewer-approval <report>`: the report
of an AI reviewer run through `ai-review`. The gate accepts it only when the
reviewer lifecycle recorded that exact report (path and SHA-256) as a completed,
non-stale `APPROVE` for this repository, the exact head, and the exact source
digest, by a provider different from the implementing engine that
`ai-review` recorded (`--implementer ENGINE`, else `AI_IMPLEMENTER_ENGINE`,
else detected for Claude Code and Codex; a row without one cannot lift a gate). An
install, deploy, or other live action needs a `final-check` or
`security-review` report; `review`, `pr-wait`, and `code-only-review` also
accept an ungated `plan-review`. A protected class's forbidden actions still
have no approval path.

## Update

```bash
cd /worksp/ai-devops
./update.sh
```

`update.sh` never overwrites `/etc/ai-devops/*.env`. It returns nonzero if the
installer has any required failure and reports the exact source SHA attempted.

On Linux, `update.sh --installed-checkout PATH --expected-head <full-merged-SHA>`
pins a protected update before the installed checkout moves. The **first**
protected rollout must invoke the merged target script from a clean, exact-SHA worktree sharing the installed checkout's Git
common directory:

```bash
cd /worksp/ai-devops-candidate
./update.sh --installed-checkout /worksp/ai-devops --expected-head <full-merged-SHA>
```

The updater verifies the candidate and installed checkout relationship, fetches
`origin/main`, requires the pinned SHA to be in its history, records an installation task in the exact target
candidate, runs its gate, then advances only the named
installed checkout. Later updates can run from the installed checkout itself.
`install.sh` checks the same pending authorization before its first machine
change, including when called directly. Same-source maintenance uses
`./install.sh --reviewer-approval <exact-head APPROVE report>`; a protected source
change cannot use that route. One checkout lock covers the update and install.
The installer saves protected config, the manifest, managed launcher targets,
the user crontab, and the protected configuration checkout's commit before it
starts. On a required-stage failure it restores those items where their exact
prior state can be proved; the updater returns to the prior clean checkout only
after that restoration is confirmed. A foreign concurrent change stops
automatic rollback and leaves the authorization pending for repair. Per-user
provider and skill changes are not an atomic transaction, so a failed update
still needs explicit capability verification before being called rolled back.
Reviewer requalification is a required installer stage before authorization
is finalized, including on a direct retry. The installer records each stage's
result in a protected local report; the gate checks and binds that report
before the one-use authorization can be consumed.

**Retry a half-done install (verified 2026-11-01 on hetz, #2274).** When an
install fails after the checkout advanced, the authorization stays pending and
the ordinary transaction file is kept for reuse. Retry through `install.sh`
directly — its resume phase matches that pending transaction. Never re-run
`update.sh` first: its preflight always refuses with
`ai-task-gates: STOP. Ordinary install transaction path already exists.` Run
the retry as the target owner (not root) with `XDG_RUNTIME_DIR=/run/user/<uid>`
and `DBUS_SESSION_BUS_ADDRESS` exported. Systemd user-unit stages need the user
bus; `sudo -u user -H` alone drops those variables, and root can never reach
another user's bus or the user-scoped private-memory hub. Gate state is
`$HOME`-scoped — one user per install; a root run forks a parallel transaction
universe and rewrites `/etc/ai-devops/install-manifest.tsv` owned by root.

If the private memory seed refuses an oversized navigation index, the current
toolkit's `ai-memory-sync compact-index <project>` compacts the published
index: it normalizes link separators, drops filler descriptions, trims
cut-off descriptions, and folds machine-copy entries onto their plain entry. If the
index is still too big, it cuts link labels that only repeat their file name (#4082).
Every link target and fact file is kept, and the same secret and index health
checks run. A normal sync does this automatically for any hub index over the
cap before the health gate. Retry the pinned install after the private transaction succeeds.

If the installed Linux manifest names an older source SHA than the live clean
checkout, the independent exact-head report must explicitly name
`Approved stale-linux-manifest-recovery.` and bind the stale manifest SHA and file hash
plus the live installed SHA and gate hash. The gate trusts the operation and
evidence rows only in the wrapper-written header before `## Result`; rows in
reviewer text never count. The separate installation task then
uses `authorize-install --stale-manifest-recovery` for one pinned target update.

The bounded private #770 review sends a native-generated, allowlisted evidence
projection alongside the public enforcement implementation. It contains scope
flags, opaque commitments, selected code hashes and verified installed source
identity, never private manifest values, credentials or row data. It is not a
verdict or live rehearsal proof. Conditional reviewer approval remains bound to
the unchanged private descriptor, genuine provider completion, and fresh native
checks at finish, initial-forward and original-restoration. Public enforcement
and the installation receipt are bound too: source movement requires a fresh
review. Hold the installer's existing checkout lock throughout any authorized
rehearsal and mandatory restoration; installation must remain serialized with
those actions.
The effective class remains `private-evidence`. Its sole database admission
requires DesignFlow's existing `synthetic-fixtures-only` declaration, the exact
closed #770 profile, a genuine independent selected-code APPROVE, and the private
manifest over stdin. Both native action stages validate and bind the descriptor.
Ordinary review reports, acknowledgement, small owner entries, other repositories,
production and credential issuance remain sealed.
The genuine response must contain one unindented `Action scope:` line naming
the exact profile and full descriptor hash. Its final sentence period is
optional; missing, changed, duplicated or decorated scope still refuses.
Provider response bytes are preserved, and failed earlier invocations are never
backfilled after this parser repair: obtain a fresh prospective approval.

Field notes from the 2026-10-06 edge-dev3 recovery (verified, not theory):

- Run `update.sh` from the candidate worktree, never from the installed
  checkout; otherwise it stops with `candidate and installed checkout must differ`.
- Run `authorize-install` with the **candidate's** `bin/ai-task-gates`. The
  installed launcher points into the installed checkout, so while that checkout
  predates a gate fix it still runs the old gate (it refused a valid report with
  `Review does not name exact target` until the candidate's copy was used).
- The review, authorization and `update.sh` must all name the same exact SHA.
  Since 2026-10-07 that SHA only has to be merged (in fetched `origin/main`
  history), not the tip: later merges no longer force a redo. `update.sh`
  advances the installed checkout to exactly the pinned SHA, never the newer
  tip, and refuses a pinned SHA that is not merged (`explicitly approved commit
  is not in fetched origin/main history`) or a candidate at any other SHA
  (`candidate checkout is not the exact approved target`). The protection the
  old tip check gave (install only published, merged code) is unchanged.
- Pass the review report at the path the review wrote it; a copy elsewhere is
  not accepted.
- `another installation is active for this checkout` can also be an `op
  daemon` that an earlier install's `op` call started: it inherited the lock
  fd and outlived the install (hetz, 2026-10-20). Since #1783 `install.sh` runs every
  stage with fd 9 closed, so nothing a stage leaves running keeps the lock; for
  a daemon started before that, stopping it is safe.
- `another installation is active for this checkout` can be a leftover
  `setup-desktop-apps.sh --claude-only --wait-for-desktop-exit` started by an
  earlier install that inherited the checkout lock and waits until the Claude
  desktop app exits. Fixed in
  [#1385](https://github.com/popcre/ai-devops/pull/1385): the waiter no longer
  inherits the lock fd. For a waiter started before that fix, find the holder
  with `fuser -v ~/.local/state/ai-devops/task-gates/install-*.lock`; stopping
  it is safe because the next install starts it again.
Without that exact reviewed evidence, the updater stops before changing the
installed checkout.

**Update every development host.** `bin/ai-fleet-sync` (from any Windows dev
machine, in Git Bash) runs the routes below on every machine in
`config/fleet-hosts.tsv` for one tested, merged SHA and prints one line per host.

- **Only a tested commit is installed (#3983).** Without `--target` it takes the
  newest `main` commit whose tests passed, and prints its age, its proof and each
  newer commit it skipped with the reason. Proof is either one scheduled or
  manual full `verify` run that passed Linux and Windows, or a merge-queue run
  that passed Linux plus a pull-request run of the identical file tree that
  passed Windows. Job results decide, not a run's colour: a documentation-only
  change skips the Windows tests, so it is not a target. A pull request runs only
  the Windows suites its change can break; the weekly full run and the first
  machine cover the rest. Unreadable results install nothing. Reading them can
  take minutes, because GitHub calls on one machine share a line.
- **An untested `--target` is refused.** In an emergency add
  `--allow-untested "<reason>"`; the time, commit, machines and reason are
  recorded in `~/.ai-devops-fleet-sync/untested-installs.log` on the machine that
  ran the command.
- **One machine per platform goes first:** the first reachable one in
  `config/fleet-hosts.tsv` order. The others start only after it has the target
  installed, `ai-devops root` names its checkout, `ai-gh` starts and `ai-codex`
  prints help. If not, the others are reported `STOP` and left unchanged. Repair
  forward as in [Rollback](#rollback).
- A machine already newer than the target is reported `BLOCK` and left alone.
- **The Linux copy inside edge-dev4 is a machine of its own (#4048):** the
  `edge-dev4-wsl` line. It is reached through the Windows computer, takes the
  Linux route and goes before hetz. On that machine the sync also refreshes the
  transcript-store writer with `bin/ai-install-transcript-store` and requires its
  `--check` to pass; a failure is reported `FAIL`.

On Windows it starts the installer as a one-time interactive scheduled
task (`schtasks /IT /RL LIMITED`) in the signed-in desktop session, because an
SSH logon runs elevated and cannot traverse a user-created junction such as
`.codex -> D:\ai-data\codex` ("untrusted mount point", edge-dev 2026-12-14). It
reads each installed checkout from the host's managed `ai-task-gates`
launcher, uses a fresh per-SHA candidate it removes afterwards, removes stale
candidate folders older than seven days that are not registered worktrees,
reaches hetz as `ai@hetz` with the 916-alien key, and finishes each host with a
live DeepSeek doctor. A release that needs the reviewed authorization route
still stops at the installer's gate and is reported on that host's line.

**The fleet sync does not change connectors.** It installs the toolkit only.
After a change to the MCP lists in `setup-machine.ps1`, also run
`setup-machine.ps1 -RepoPath <checkout> -ExpectedHead <SHA>` on each Windows
host (`setup-secrets.sh` on hetz), from a one-time `schtasks /IT /RL LIMITED`
task when working over SSH. If it stops with "Could not create the housekeeping
scheduled task: Access is denied", an elevated install created
`AiDevOps-Housekeeping`; from the elevated SSH session give the user full
access to that task and `AiDevOps-CanonicalSync`, then rerun. The stop comes
before the Codex connector step, so Claude looks updated while Codex is not
(4837 and 916, 2026-12-19). Use a new log file name for a rerun: a leftover
child process can hold the old log open, and the rerun then exits at once.

**Update a Windows machine from another computer (verified 2026-11-24 on two
machines, #2830).** Reach it over its SSH alias. On that machine, in Git Bash:
fetch `origin main` in the installed checkout, add a candidate worktree at the
installed commit, record the installation task from the candidate, move only
the candidate to the merged target, and run the same gate check with that
machine's checkout and launcher paths. A process started from the SSH session
dies with it, so start the installer through WMI (`Invoke-CimMethod
Win32_Process -MethodName Create`): that process outlives the session and
receives the user's own environment. Read its log later, then compare the
installed commit, the launcher stamp and `ai-review-preflight status` with a
snapshot taken before, and remove the candidate and the task.

Reviewer hosts do not need `update.sh` for requalification: the managed
`post-merge` hook runs `ai-review-preflight requalify` on every pull whose
result is on `origin/main` (development-branch merges are skipped). The two
documented update paths — `update.sh` and rerunning the Windows installer —
each fast-forward with hooks disabled and run one explicit
`ai-review-preflight requalify` during installation, so a failed canary can
never masquerade as a pull or install failure mid-update. A failed automatic
requalification is recorded with `ai-reviewer-issue record`; it fails
`update.sh` (except a `provider-outage/capacity` event such as an exhausted
quota, which is recorded and leaves the reviewer quarantined but does not fail
the install) and is printed (without aborting later skill stages) by the
Windows installer, and the reviewer stays quarantined
(`live-qualification-required`) until it is fixed. A live canary can take up
to its qualification timeout (default 30 minutes per reviewer), so a pull
shortly after a merged wrapper change may pause while requalification runs.

Field notes from the 2026-10-13 Jev-fix rollout (604982bd → 2ccb7208 across
edge-dev, edge-dev3, and hetz; verified, not theory):

- `authorize-install`'s `start_head` is refreshed by every
  `ai-task-gates start --class installation` run in that worktree to the
  worktree's current HEAD (the printed `base` stays sticky at the first-ever
  base). Declare the installation task while the installation candidate is
  checked out at the INSTALLED checkout's HEAD, then advance the candidate to
  the target. Advancing first yields either
  `Empty release needs an installed receipt or explicit reviewed legacy migration.`
  (start equals target) or
  `Installed checkout moved since task declaration outside the reviewed release range.`
- Other sessions fast-forward the installed checkout while a rollout is in
  flight (all three hosts moved mid-session on 2026-10-13). Re-read each host's
  installed HEAD immediately before declaring the task, and pin the target at or
  ahead of every host; a checkout moved past the pinned target stops
  authorization by design — re-pin and re-review rather than rewinding the
  checkout.
- Reviewer final-checks can REJECT a merged target for defects in content
  another stream already merged (on 2026-10-13 both GLM and DeepSeek rejected
  `c4df0467` solely for a missing `HANDOFF.d` contract block and an unreachable
  plan-index link). Fix the named defects through the normal docs-only PR
  route, pin the new merged SHA, and re-review; do not shop for a reviewer
  that ignores the finding.
- edge-dev3 specifics (machine since erased): the codex symlink lives in `~/.local/bin`
  (`codex -> /usr/lib/chatgpt/resources/codex`), which non-interactive ssh does
  not put on PATH; without it the required `ai-devops doctor` stage FAILs with
  `review provider codex status invalid` and the install stops. Export
  `PATH="$HOME/.local/bin:$PATH"` for the update run. Sudo needs a PTY:
  `sudo -S -v` over a plain pipe caches per-ppid and the installer's `$SUDO`
  calls still stop with `A terminal is required to authenticate`; run the whole
  update under `script -qec '<run>' /dev/null` with the password line fed to
  the PTY so one tty ticket covers every later `$SUDO`.

The fleet sync does not refresh the Windows canonical sync: its installed copy, launcher and scheduled task change only when setup-machine.ps1 runs on that host. Task Scheduler starts a task at below-normal priority unless -Priority is set, which made each small process 4 to 20 times slower on edge-dev, so the sync task sets -Priority 6; a one-time schtasks setup run is slowed the same way.

Evidence: bin/setup-machine.ps1

<!-- kb-decision {"id":"ai-devops.canonical-sync-install-canonical-sync-install-and-speed","kind":"rule","scope":"canonical-sync-install","authority":"application","date":"2026-12-25","status":"settled","source":"docs/deployment.md#update","terms":["canonical sync","setup-machine","scheduled task priority"],"bindings":[],"includes":["The fleet sync does not refresh the Windows canonical sync: its installed copy, launcher and scheduled task change only when setup-machine.ps1 runs on that host. Task Scheduler starts a task at below-normal priority unless -Priority is set, which made each small process 4 to 20 times slower on edge-dev, so the sync task sets -Priority 6; a one-time schtasks setup run is slowed the same way."],"excludes":[],"exception_to":[],"supersedes":[]} -->

Fleet sync accepts spaces around host names in a comma-separated --hosts list. It rejects unknown names and uses the order in config/fleet-hosts.tsv.

Evidence: tests/test-ai-fleet-sync.sh

<!-- kb-decision {"id":"ai-devops.fleet-sync-host-selection-fleet-sync-host-selection","kind":"rule","scope":"fleet-sync-host-selection","authority":"application","date":"2026-12-28","status":"settled","source":"docs/deployment.md#update","terms":["fleet sync","host list","--hosts"],"bindings":["bin/ai-fleet-sync","tests/test-ai-fleet-sync.sh"],"includes":["Whitespace around entries is accepted."],"excludes":["Whitespace inside a host name and unknown names are rejected."],"exception_to":[],"supersedes":[]} -->

## Rollback

- **Whole release:** revert the bad change in a pull request, merge it, and run
  `bin/ai-fleet-sync` once that commit's tests pass. If it cannot wait, run
  `bin/ai-fleet-sync --target <sha> --allow-untested "<reason>"`. The installers only move forward, and the
  installed-checkout guard refuses `git checkout <previous-sha>` (seen December 23, 2026).
- **Delivery checks only, at once:** clone the repository to a temporary folder, check out the
  previous release there, and run its `bin/ai-install-completion-check-hook --client claude`,
  `bin/ai-install-knowledge-hook --client claude` and `bin/ai-install-knowledge-hook --client codex`.
  Tested on Windows and Ubuntu: the older behaviour returned, and the next install brought the
  newer one back. An administrator-managed Codex copy must be replaced separately.
- **Symlinks only:** `./uninstall.sh` removes the `/usr/local/bin/ai-*` symlinks.
- Config in `/etc/ai-devops/` is preserved by both paths.

## Uninstall

```bash
./uninstall.sh --dry-run      # exact read-only ownership/removal preview
./uninstall.sh                # minimal: owned symlinks and the managed hook
./uninstall.sh --purge        # minimal + archive/remove config
./uninstall.sh --full         # archive/remove config and clean checkout
```

`uninstall.sh` removes only manifest-owned symlinks whose target and hash still
match, plus the managed post-merge hook while its bytes still match the
shipped `hooks/post-merge`. Destructive modes first create and verify a protected config archive and
Git bundle, refuse broad paths or a dirty checkout, and never touch
Claude/Codex/gh login state.

## Runtime environment variables

Live in `/etc/ai-devops/models.env` and `server.env` on each host — not in the
repo, not in any CI system. See [`configuration.md`](configuration.md).

## Restore on a fresh server

The full disaster-recovery procedure (create server → install git → clone → run
`install.sh` → log in to gh/claude/codex → `ai-devops doctor`) is in
[`restore-from-zero.md`](restore-from-zero.md).
