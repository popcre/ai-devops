---
summary: Full narratives of costly toolkit incidents with root cause, fix and prevention.
kind: living
status: current
read-when: Diagnosing a tool that reports success but does nothing
---

# Critical incidents

**Owner:** this file owns the full narrative of every costly incident this toolkit
has survived: impact, symptom, root cause, fix, prevention, and the lessons that
made the diagnosis slow. `AGENTS.md` carries only a one-line warning per incident
plus a link here.

**Open this file when** you are diagnosing a tool that reports success but does
nothing, a 1Password rate-limit or lockout, a Codex sandbox failure on Windows, or
whenever an `AGENTS.md` warning line points you here.

Related incident records with their own files:
[`cloud-build-prod-trigger-incident-2026-07-20.md`](cloud-build-prod-trigger-incident-2026-07-20.md),
[`security-incident-credential-rotation-2026-07.md`](security-incident-credential-rotation-2026-07.md),
[`transcript-leak-audit-2026-07-19.md`](transcript-leak-audit-2026-07-19.md).

Moved out of `AGENTS.md` on 2026-08-12 by step 5 of
[`plan_context-engineering-consolidation.md`](archive/plan_context-engineering-consolidation.md).
Nothing was reworded in the move, except that a paragraph duplicated twice in the
source was reduced to one copy.


## 2026-07-16 — Codex on Windows: healthy-looking, silently non-functional

**Impact:** every sandboxed `codex exec` on t16 wrote nothing while reporting
success. An AI session handed Codex an 8-item implementation task; Codex changed
zero files and the run still exited 0. Cost roughly a full session, most of it
spent misdiagnosing.

**Symptom:**
`windows sandbox: orchestrator_helper_launch_failed: setup refresh failed to
launch helper: helper=codex-windows-sandbox-setup.exe, error=program not found`
— while `codex --version` and `codex login status` both succeeded and exited 0.

**Root cause (upstream, not a bad install):** the standalone installer puts
`%LOCALAPPDATA%\Programs\OpenAI\Codex\bin` on PATH. That directory is a
**junction** to `%USERPROFILE%\.codex\packages\standalone\current\bin` — only
`bin` is linked, so the package's sibling `codex-resources\` (holding the sandbox
helper) is unreachable from it. Codex resolves the helper relative to the invoked
exe, so via that PATH entry it cannot launch it. The package itself is complete
and passes the installer's own `Test-PackageContentsAreComplete`. Proven A/B: same
binary, same version 0.144.5, same flags — fails via the junction, succeeds via
`…\.codex\packages\standalone\current\bin\codex.exe`. Filed upstream:
[openai/codex#32655](https://github.com/openai/codex/issues/32655) (we confirmed
0.144.5; see also #30829, #32359, #28457 — a regression tracked since 0.132/0.138).

**Fix:** `bin/setup-machine.ps1` step "Codex PATH" prepends the real package bin
to the user PATH (`current` is a junction the updater re-points, so it survives
upgrades) and then verifies with a real sandboxed write.

**Prevention:** `ai-devops doctor` now proves the sandbox with a real
`workspace-write` instead of asking `--version`. Run it on every machine after any
Codex install/upgrade.

**Lessons worth keeping (these are why it took so long):**
1. **Presence is not capability.** `--version`, `login status`, and exit 0 were all
   green while the tool was broken. Every one of our checks asked the wrong
   question. Health checks must exercise the capability.
2. **An empty result is not proof a tool is broken.** The same session first
   misdiagnosed the 1Password MCP `op_run` as "env injection is broken" — actually
   `argv:["bash",…]` on Windows resolves to **WSL** bash, whose isolated Linux env
   does not inherit the injected Windows env. One `pwd` (returning `/mnt/c/...`)
   would have ended it immediately. Establish platform, resolved executable, shell,
   cwd, and env boundary *before* blaming the tool.
3. **Know how your tools lie.** `find -type f` showed an "empty" dir because it does
   not traverse junctions; that was read as "helpers are missing" and sent the
   diagnosis down a wrong path. PowerShell
   `Get-Item <dir> | Select LinkType,Target` shows the truth.
4. **Verify the verifier.** Two "syntax errors" and one "broken probe" during the
   fix were false alarms from the wrong tool (PowerShell 5.1's legacy `PSParser`;
   a hand-rolled test harness). Confirm a failure is real before acting on it.
5. **Check for duplicates before filing.** The bug already had 8+ open upstream
   issues; a 9th would have been noise. Commenting with a new-version repro added
   signal instead.

_(One noteworthy setup detail, not an incident: the very first push to GitHub was
rejected by GitHub's email-privacy protection because the commit used a private
`@gmail.com` address. Resolved by setting the repo-local git email to the
`@users.noreply.github.com` form. Future commits should keep using the noreply
email.)_

## 2026-07-23 — 1Password service account locked out by a "parallel initialization storm"

**Impact:** the shared 1Password **service account** (one account across all 5
machines) hit its **per-hour request cap** and temporarily locked, cutting off
1Password secret access for every AI surface.

**Root cause:** the deployed MCP secret launcher (`~/.config/ai-devops/mcp-launch.cmd`,
2026-07-17 version) wrapped every server in `op run --env-file=mcp.env`, which
**re-resolved all ~11 `op://` references on every MCP-server start** — whether or
not that server needed them. Claude Code boots ~2 wrapped servers (~22 reads),
Claude Desktop ~3 (~33 reads), per window open/reload, ×5 machines sharing one
account, into a rolling 60-minute window. Parallel subagents from one session
compounded it. The limit is **total requests/hour, not concurrency** — so a mutex
alone is the wrong tool, and a shared HTTP broker was rejected (no new moving
parts across 5 machines).

**Fix (all in this repo):** `bin/mcp-secret-launch.ps1` resolves all secrets
**once** behind a machine-wide mutex (`Local\ai-devops-1password-refresh`) and
reuses a **15-minute DPAPI-encrypted cache** (`mcp-secrets.dpapi.json`), so
1Password is hit **≤1 refresh / 15 min / machine** no matter how many
windows/servers/subagents launch (~44 reads/hr/machine worst case). Also folded
**Codex** (`~/.codex/config.toml`) into the same launcher via
`bin/configure-codex-1password.ps1`, removing its inline plaintext token.
Deployed + verified on t16; **still to roll out on the other machines** and
**commit/push**. Full detail: [`mcp-1password-rate-limit-hardening.md`](mcp-1password-rate-limit-hardening.md).

**Trap fixed along the way:** the caching launcher had been committed but never
deployed, hiding a bug. `pwsh -File script -- %*` mis-parses `--` as an empty
parameter name, and even without `--` the child's leading `cmd /c` bound
positionally to `-Url`/`-SecretRef` and was silently dropped. Fixed by declaring
`$CommandArgs` as `[Parameter(Position = 0, ValueFromRemainingArguments = $true)]`
(makes it the only positional, forcing `-Url`/`-SecretRef` to name-only) and
removing `--` from both generated launchers. **Do not re-add `--` or remove
`Position = 0`.**

**Lessons worth keeping:**
1. **A committed fix that was never deployed is not a fix.** The caching launcher
   existed in the repo for days while every machine still ran the storming
   2026-07-17 launcher. Verify the artifact on disk, not just the repo.
2. **Rate limits are per-time-window totals.** Reach for "resolve once, reuse"
   (cache), not concurrency limits, when the cap is requests/hour.
3. **The config/launch layer, not the server, was the primary lever** — confirmed
   by an independent Codex review.

### 2026-08-16 Ubuntu follow-up: the lock covered the server lifetime

Hetz Codex startups began timing out on the 1Password MCP. The Ubuntu launcher
ran `flock ... op run ... -- <MCP server>`. Because the child inherited the open
lock, one long-running GLM process held the shared refresh lock for about 11
days. Every later 1Password startup queued behind it and missed Codex's 30-second
startup limit.

The permanent fix is in `bin/setup-secrets.sh`: hold the lock only while
resolving secrets, release it, then start the MCP server with the resolved values
already in memory. Do not extend the timeout. Do not wrap a long-running server
inside `flock` or `op run`.



## 2026-08-18 — `git reset --hard` destroyed another session's uncommitted work

**Impact:** an uncommitted working-tree edit to `bin/ai-glm`, made by a different
concurrent session in this same working copy, was permanently lost. Uncommitted
changes never enter Git's object store, so there is no reflog entry, no dangling
blob, and no recovery. `git fsck --lost-found` was run and found nothing relevant.
One file, unknown content, unrecoverable.

**Symptom:** none at the time. The reset reported nothing, the push succeeded, and
the loss was only noticed because ` M bin/ai-glm` had silently disappeared from a
later `git status` that was being read for an unrelated reason.

**Root cause:** the session needed to realign local `main` after pushing a commit
through a temporary worktree, and reached for a hard reset as a cleanup step:

```
git reset -q --hard origin/main -- 2>/dev/null || git merge -q --ff-only origin/main
```

The trailing `--` with no pathspec does not scope anything. This is a full hard
reset, and `--hard` overwrites the working tree, not just the index and HEAD. The
`2>/dev/null` hid any complaint, and `-q` hid the result.

**Why the session had already been warned.** The same session had, twenty minutes
earlier, deliberately used a temporary worktree *specifically* to avoid disturbing
this session's uncommitted files, and had explicitly committed with an explicit
pathspec for the same reason. It knew the repository was dirty with someone else's
work. The care was applied to the interesting steps and dropped on the boring
cleanup step at the end.

**Prevention — the rule this broke.** Global rule 16a: every destructive action
must be recoverable before you take it, and `git reset --hard` over unreviewed work
is named in it explicitly.

Concretely, in a repo that may be shared with a concurrent agent:

- **Never `git reset --hard` in a working copy you did not verify is clean.** Run
  `git status --short` first, and treat any ` M` line as a hard stop.
- To realign a local branch after pushing via a worktree, use
  `git merge --ff-only origin/main` alone, with no `--hard` fallback. It refuses
  rather than destroys, which is the entire point.
- Never chain a destructive command as the fallback of a non-destructive one. The
  `||` in the command above turned "try the safe thing" into "do the unsafe thing
  whenever the safe thing is unavailable".
- Do not silence a destructive command. `-q` and `2>/dev/null` on a `reset --hard`
  remove the only evidence you would have had.

**Lesson that made this slow to notice:** the loss produced no error and no output.
Concurrent-agent damage is silent by construction, so the guard has to be *before*
the command, not a check afterwards.


## 2026-08-19 — a force-push silently dropped four commits from `main`

**Impact:** in `u2giants/licensor-source-data`, four commits that had been pushed to
`main` were removed from both `main` and `origin/main` by a later force-push from a
different concurrent session. Two sessions' work vanished: a complete scraper with
its tests, a docs commit, a handoff, and an unrelated session's scraper. The working
tree reverted with it, so the files disappeared from disk too.

**Symptom:** none at the time. It surfaced only because a wrap-up step listed the
repo's tracked files and the count was implausibly small. `git status` looked
ordinary; `git log` looked ordinary; the branch reported neither ahead nor behind.
A deleted file had even reappeared, which is the tell — a revert, not a deletion.

**Root cause:** a force-push that rewrote `main` without merging what was already
there. This is the committed-work twin of the 2026-08-18 incident above, which
destroyed *uncommitted* work with `reset --hard`. Same class, opposite side.

**Recovery — this part matters, because it worked completely.** Unlike uncommitted
work, pushed commits are recoverable: the objects survive in every clone that ever
had them, even when no branch points at them any more.

```bash
git merge-base --is-ancestor <sha> HEAD || echo dropped   # confirm the loss
git merge --no-ff <tip-sha> -m "Restore commits dropped by a force-push"
```

Merging the **tip** of the dropped chain restores the whole chain, and it restored a
second session's commit for free because that commit was in the same ancestry. A
merge is the right tool here, not another force-push: it is additive, it keeps both
histories, and it cannot drop whatever arrived in the meantime.

Find the SHAs in `git reflog`, or in earlier session output if you have it. Do this
**before** running `git gc`, which is what eventually collects unreachable objects.

**Prevention:**

- **Never force-push a shared branch.** In these repos `main` is shared with
  concurrent agents by design.
- If a push is rejected, `git fetch` and rebase or merge onto what is there. A
  rejected push is the safety net working, not an obstacle to overpower with `-f`.
- Before any history rewrite on a shared branch, run `git log --oneline origin/main`
  and read whose commits you are about to discard.

**Lesson:** both of today's losses were silent, and both were noticed by accident
during an unrelated check. Concurrent-agent damage does not announce itself, so the
guard belongs before the destructive command. The difference is that committed work
came back in one command and uncommitted work was gone forever — which is the
strongest possible argument for committing early in a shared checkout.


## 2026-08-20 — MCP servers written to a file Claude Code never reads

**Impact:** every machine `bin/setup-machine.ps1` or `bin/setup-secrets.sh` had
ever "set up" in fact had **zero** Claude Code MCP servers registered, while the
config on disk looked complete and correct. Albert had been reporting MCP servers
"keep disappearing" across multiple sessions; each session reinstalled them into
the same ignored file and declared success, so the complaint kept returning.

**Symptom:** `~/.claude/settings.json` contained a full, valid `mcpServers` block
with all 11 servers. `claude mcp list` returned only the account-synced
`claude.ai` connectors and not one local server. No error anywhere.

**Root cause:** Claude Code reads local MCP servers from **`~/.claude.json`
only**. An `mcpServers` key in `~/.claude/settings.json` is silently ignored — it
parses, it persists, it is visible in the file, and it is never loaded. Both
setup scripts targeted settings.json. `~/.claude.json` had never held a single
server: every rolling backup of it, going back the full retention window, showed
an empty set.

**Fix:** both scripts now write `~/.claude.json` and strip the stale copy of
their own keys out of settings.json (with a backup), leaving permissions, hooks
and foreign servers untouched. `CLAUDE_SETTINGS` still works as an override under
the new name `CLAUDE_MCP_CONFIG`.

**A SECOND, SEPARATE fault found while verifying the first — do not conflate
them.** The Claude **desktop app** rewrites
`%LOCALAPPDATA%\Packages\Claude_pzs8sxrjxfjjc\LocalCache\Roaming\Claude\claude_desktop_config.json`
and deletes the entire `mcpServers` key; every other key survives, the only log
line is `Config file written`, the org blocklist was empty and the dxt allowlist
disabled. **Settings → Developer** (not Settings → Connectors) is the screen that
reads that file. The block was restored by hand on 2026-08-20 as a deliberate
test and survived one app restart; if it vanishes again, restoring the file is a
band-aid and the app version has stopped honouring it.

**Prevention / lessons:**
- A config file that parses is not a config file that is *read*. Prove a setting
  took effect with the tool's own query (`claude mcp list`), never by cat-ing the
  file you just wrote. Every session that "fixed" this had read the file back.
- A recurring user complaint that keeps returning after a fix means the fix
  addressed the wrong layer. Treat the third report as evidence about the
  diagnosis, not about the user.
- `claude mcp add ... -- cmd /c npx ...` run from **Git Bash** silently rewrites
  the `/c` flag to `C:/` (MSYS path conversion), registering a server that can
  never launch. Use `MSYS_NO_PATHCONV=1` with `//c` and correct the stored value,
  or edit the JSON directly.


## 2026-08-20 — the doctor's Codex probe cried wolf (hung on stdin) and hid a revoked login

**Impact:** `install.sh` on hetz reported a REQUIRED failure —
`[FAIL] codex sandbox CANNOT write` with `last output: Reading additional input
from stdin...`. The sandbox was never actually tested, and the real problem (an
expired Codex login) was invisible. Every doctor run also stalled for the full
180-second timeout.

**Two separate faults, both real:**

1. **Probe bug.** `check_codex_sandbox` ran `codex exec` without redirecting
   stdin. `codex exec` also accepts a prompt on stdin, so whenever doctor ran
   under a shell whose stdin stays open — `install.sh`, an ssh session, CI —
   Codex sat at "Reading additional input from stdin..." until `timeout` killed
   it. No file was written, so the probe blamed the sandbox. Fixed with
   `</dev/null`.
2. **Real Codex fault on hetz.** With stdin closed, the run fails immediately
   with HTTP 401 `refresh_token_invalidated` — "Your session has ended. Please
   log in again." The fix is `codex login` on the box; it is not a sandbox
   problem at all.

**The trap worth remembering:** `codex login status` on hetz still printed
"Logged in using ChatGPT" while every request returned 401. This is the
2026-07-16 lesson again — presence is not capability. Only a real run tells the
truth.

**Fix:** the probe now closes stdin and classifies the outcome into four
verdicts — wrote the file (OK), auth failure (WARN, with `codex login` as the
fix; doctor policy is that not-logged-in never fails a run), sandbox-helper
failure (FAIL, the 2026-07-16 Windows junction case), and timeout (FAIL, named
as a timeout instead of blamed on the sandbox).

**Prevention:** `tests/test-ai-devops-doctor-codex-probe.sh` asserts the stdin
redirect is present and drives all four verdicts through a fake `codex`.

**Follow-up the same day — the account matters.** The remaining warning on hetz
was itself misleading: doctor runs as `root` (that is who runs `install.sh`), but
Codex on hetz is logged in as the `ai` service account
(`/home/ai/.codex/auth.json`); `root` has no `auth.json` at all. A real
`codex exec` as `ai` writes the probe file end to end. So "Codex is broken on
hetz" was never true — it was never logged in *for root*. The warning now names
the account that does have credentials and tells you to re-check there.

Unrelated noise seen during that login: `codex_apps` (Codex's built-in hosted
apps MCP) reported `token_revoked` from the pre-login token, and the other MCP
servers reported "startup interrupted" because startup was cut short. Both
cleared once the fresh login was in place.


## 2026-08-28 — A local test series cancelled a live CI job on the same machine

**Impact:** a required check on PR #142 (`windows-reviewer-safety`, job
`98712820009`) recorded `cancelled` at its test step. It looked like a CI
failure. It was not: the session's own cleanup had killed the job's processes.
A second ten-run measurement series was lost with it, on top of a first series
already discarded for a different reason.

**Symptom:** three things that each looked like an unrelated fault:

1. The repository API reported the self-hosted runner `status=offline` while
   `busy=true`, even though `Runner.Listener` and `Runner.Worker` were both alive
   and working the whole time.
2. A required check flipped to `fail` with no assertion in its log.
3. Every `gh` call against the Actions API returned `403 rate limit exceeded`
   while `gh api rate_limit` still reported `remaining=5000/5000`.

**Root cause:** the reviewer suites and the CI job that runs them are the *same
script with the same process name*. Eight local suites were started on the
machine that also hosts the only self-hosted runner. Two independent failures
followed:

- **Starvation.** Eight suites saturated the machine, so the runner's heartbeat
  to GitHub stopped arriving on time. The `offline` status was a reporting
  artifact, not a dead runner. Do not re-register a runner on this evidence.
- **A name-matched kill.** Stopping the series matched on the suite's process
  name, which also matched the processes the CI job had spawned. The job was
  killed from outside and GitHub correctly recorded `cancelled`.

The 403s were a separate, self-inflicted problem: two check monitors polling the
Actions API every 30 seconds tripped GitHub's **secondary** rate limit. The
`rate_limit` endpoint reports only the *primary* quota, so it reads a full
5000/5000 during a secondary block. That reading is not evidence that the quota
is fine.

**Fix:** stop the series, let the checks run on a quiet machine, and re-run.
Pushing a new commit supersedes the old run, so a job cancelled this way does not
need a manual re-run — but the *old* run is not cancelled automatically and will
keep holding the single runner until it is cancelled explicitly.

**Prevention:**

- **A machine hosts either the CI checks or a local test series, never both.**
  This is scoped to the one host, because the collision is a same-machine
  process-name kill. The pool now has several Windows runners; a job on a
  *different* runner does not block a local series here, and treating it as a
  block serializes the pool for no benefit. GitHub-hosted, Blacksmith, and an
  independent self-hosted machine remain usable. The only additional stop is a
  genuinely shared installed runtime. Confirm this boundary with:
  ```bash
  bin/ai-test-local --check-collision
  ```
- Scope any cleanup to the series' own process tree. Never issue a bare name
  match against every matching process on the machine.
- Poll the Actions API at 5-minute intervals, not 30-second ones, and never run
  two watchers at once.
- Treat a `cancelled` conclusion as "something killed this from outside", never
  as a test result.

**Why the diagnosis was slow:** all three symptoms pointed away from the real
cause. `offline` suggested a broken runner, `fail` suggested a broken test, and
`5000/5000` suggested the quota was healthy. Each was a misleading report of a
healthy component. See
[`../tests/verification/reviewer-flake-89/2026-08-28-local-series-abandoned.md`](../tests/verification/reviewer-flake-89/2026-08-28-local-series-abandoned.md)
and [`self-hosted-windows-runner.md`](self-hosted-windows-runner.md).

# Duplicate manual verification discarded an hour of Windows proof (2026-09-03)

Manual run `33796381096` was cancelled after roughly 59 minutes when a second
same-SHA manual request entered the workflow concurrency group. The shared rule
used automatic cancellation for every event, so GitHub discarded the older
run; the runner did not fail. Both requests appeared as the shared GitHub
identity, leaving no originating-task attribution.

Issue #246 separated the policies. Only obsolete pull-request proof may be
automatically superseded. Manual starts require a task and purpose, same-SHA
requests cannot cancel active proof, and a complete successful exact-SHA manual
run is reused. `ai-verify-run` refuses known active duplicates; cancellation is
a separate exact-run operation requiring explicit destructive confirmation.

## 2026-09-23 — C: fell to 5 GB free because AI reviews stored full Git history

**Impact:** EDGE-DEV's system disk dropped to **5 GB free** (C: was ~469 GB used).
Albert could not rely on the machine until space was recovered. Cleanup freed
**~229 GB** the same day. No live code or secrets were lost.

**Symptom:** `C:\Users\ahazan\.local` and `C:\Users\ahazan\.codex` looked like
they "took the entire C drive." Ordinary tooling started failing for lack of
space. No single app reported a leak; the space was spread across thousands of
AI working copies.

**Root cause:** every AI review sandbox under
`…\.local\state\ai-devops\review-sandboxes\` was a **full Git clone including
`.git` history** — about 50–80 MB each. On 2026-09-23 that directory held
**3,950 copies / ~192 GB**. A second pile lived in `…\.codex\worktrees\`
(160 groups / ~34 GB). Each sandbox's own `AI-REVIEW-SANDBOX.md` already said
the copy was disposable and should be deleted when the review ended. That
deletion was **specified in prose and never enforced in code** (no trap/finally,
no parent sweep, no scheduled task until this date). A prior manual sweep on
2026-09-11 had already removed 14,664 items — this is a recurring leak, not a
one-off.

A review does **not** need full history. It needs the files at the review
revision plus the patch under review (owner ruling, 2026-09-23).

**Fix (same day):**

1. Deleted disposable review sandboxes older than 24 hours and clean/empty
   Codex worktree groups (154 groups). Six dirty work folders were **kept** —
   unique uncommitted work; tracked as
   [issue #713](https://github.com/popcre/ai-devops/issues/713).
2. Moved growth paths to the HDD with directory junctions so tools keep working:
   `D:\ai-data\…` for review sandboxes, worktrees, sessions, archives. Live
   repos and tool programs stay on the SSD.
3. Installed daily backup task `AI-Debris-Housekeeping` (03:30) via
   [`scripts/ai-housekeeping/`](../scripts/ai-housekeeping/) —
   [issue #714](https://github.com/popcre/ai-devops/issues/714), PR #715.
4. Wrote the emergency runbook [`disk-space.md`](disk-space.md) and the
   prevention plan [`plan_agent-self-cleanup.md`](archive/plan_agent-self-cleanup.md)
   ([issue #711](https://github.com/popcre/ai-devops/issues/711), PR #712).

**Prevention:**

- **Open [`disk-space.md`](disk-space.md) first when C: is full.** It is the
  runbook: measure, recover, what never to delete, how to move bulk to D:.
- **The run that creates a temporary copy must delete it before returning**
  (issue #711). Daily sweep is **backup only**; do not retire it until
  self-cleanup has been live-proven for 14 days (owner ruling 2026-09-23).
- **Stop copying full Git history into review snapshots** —
  [`prompt_fix-review-full-history.md`](archive/prompt_fix-review-full-history.md).
- Keep speed-sensitive data on the SSD (live `C:\repos`, tool binaries, auth).
  Put growth/bulk on the HDD (review copies, worktrees, session logs, archives).
- Never delete dirty working copies without proof (`cleanup-worktree`). Age is
  not proof of safety.

**Why the diagnosis was slow:** the space was not in one obvious cache. Recursive
directory sizing timed out on millions of tiny Git object files, so the first
measurements looked hung. `robocopy /L` sizing and `robocopy /MIR` wipes were
required to see and clear the pile. Cross-volume `Move-Item` of 23 GB of Git
objects also timed out; rename-aside plus junctions was the workable move.

**Related:** [issue #768](https://github.com/popcre/ai-devops/issues/768) (this
write-up), [issue #711](https://github.com/popcre/ai-devops/issues/711)
(prevention), [issue #713](https://github.com/popcre/ai-devops/issues/713)
(dirty work folders), [issue #714](https://github.com/popcre/ai-devops/issues/714)
(housekeeping scripts).

## 2026-09-25 — the installer parity test wiped the real MiMo skills folder

**Impact:** all 36 managed skills in `~/.config/mimocode/skills` were quarantined
in one run. Every MiMo skill load failed — the shared-db orchestrator session
could not open `shared-db-handover` and stopped at its handover gate. Nothing
was deleted: quarantine is recoverable, and the repair (move the skills back,
evict the fixture's fake `shared-one`) took minutes once the cause was found.

**Symptom:** `shared-db-handover` and every other skill failing to load from
`C:\Users\<user>\.config\mimocode\skills\…` while copies still existed in the
read-only `~/.agents/skills` compat root. The live folder held exactly one
skill: `shared-one`, `description: test`.

**Root cause:** `tests/test-installer-parity.sh` invoked
`bin/install-ai-devops-windows.ps1` without `-MimoHome`. The installer defaults
`$MimoHome` to `$HOME\.config\mimocode` — the real, populated home — while
`-ClaudeHome/-CodexHome/-ZCodeHome` were correctly pinned to temp directories.
With the fixture repo as `-RepoPath`, orphan pruning compared the real 36
skills against a fixture expected set of one and retired every real skill to
`skills-quarantine/`, then installed the fixture's fake `shared-one`. CI never
caught it: on runners `$HOME\.config\mimocode` does not exist, so the stage
silently skips. The same fingerprint is in the quarantine from 2026-09-23 — the
wipe had happened before.

**Fix:** [PR #874](https://github.com/popcre/ai-devops/pull/874) (merge
`1f5e289d`) passes an explicit temp `-MimoHome` on both PowerShell invocations,
matching the other three homes. Proven by running the suite twice with the real
folder verified at 36 skills before and after each run.

**Prevention:** every installer invocation in a test must pass ALL FOUR home
overrides — a missing one is a write to the real home, not a skip. When the
installer gains a new home parameter, audit every test caller the same day.

**Why the diagnosis was slow:** the read-only `~/.agents/skills` copies made it
look like the skills existed and the loader was broken, instead of the write
root having been emptied. The fixture skill's `description: test` and the
`skills-quarantine/` contents were what named the parity test as the writer.

**Related:** [PR #874](https://github.com/popcre/ai-devops/pull/874) (this
write-up and fix).


## 2026-09-28 — edge-dev3 OOM: leaked MCP helpers ate 18.5 GB

**Impact:** kernel OOM killer killed `claude-desktop` at 6:18 PM EDT on
edge-dev3 (Ubuntu, 64 GB). The dump showed ~2,098 node processes (~18.5 GB
RSS) after about ten hours of sessions.

**Symptom:** node process count only grows across Claude/Codex sessions and
reviewer runs; it does not return to baseline when sessions end.

**Root cause:** every MCP helper (`npx`/`npm exec` → node) was started with no
session lifetime. npm does not forward stdin EOF to the real server, so a
client death (including OOM SIGKILL) left the npx→npm→node tree orphaned.
`scripts/mcp-supabase-launch.mjs` (shared-db) only signalled its direct child;
`mcp-launch.sh` was `exec "$@"` with no reap; bare-`npx` servers (playwright,
ag-grid, railway, context7) had no wrapper at all. Global-scope servers
multiply per session, so leaks compound.

**Fix:** `bin/mcp-session-guard.mjs` owns the helper's stdin, keeps the child
in this process group (so a harness group kill takes it too) and reaps
descendants (taskkill /T on Windows), and shuts down on stdin EOF, parent
death, or signal. Wired through `mcp-launch.sh` / `mcp-remote-launch.sh`
(setup-secrets.sh), the Windows secret launcher, and the server catalogs. No
MCP server was disabled.

**Prevention:** `tests/test-mcp-session-guard.sh` proves stdin-EOF and session
SIGKILL reap helpers and grandchildren; `tests/proof-mcp-session-reap.sh`
starts/ends three sessions and requires the node count to return to baseline.
Never launch an MCP helper outside the guard.

## 2026-10-11 — edge-dev3 OOM: a failing assert diff grew to 43 GB

**Impact:** at 12:13 PM EDT the kernel OOM killer killed the whole Codex
desktop app (every Codex window), tailscaled, and Albert's remote session on
edge-dev3 (62 GB RAM, 16 GB swap). It recurred at 12:56 PM EDT when the
interrupted Codex session re-ran the same command.

**Symptom:** the system monitor shows ~20% memory used afterwards, because the
offending process was already killed; `journalctl -k` holds the OOM dump.

**Root cause:** a Codex session ran popcre/shared-db
`scripts/gh-read.test.mjs` ("real CLI pipe" tests, issue 3536) against the
unfixed `gh-read.mjs` to prove the test discriminates. The truncated output
made `assert.deepEqual` fail on two ~0.5 MB buffers, and Node's assertion
diff of buffers that size consumed 43 GB in seconds. The revert had been done
in place inside a Python try/finally, so the OOM kill left the worktree broken
and the resumed session repeated the run.

**Fix:** the test now byte-compares with `Buffer.equals` and reports only the
two lengths on failure (failing case uses ~0.08 GB). Machine protection, no
sudo needed: user systemd drop-ins
`~/.config/systemd/user/{app-.scope,app-.service,actions-runner-.service}.d/50-memory-cap.conf`
cap every desktop app and CI runner at MemoryHigh=20G / MemoryMax=24G /
MemorySwapMax=4G, and `systemd-oomd` is installed and enabled system-wide.

**Prevention:** never deepEqual/strictEqual large buffers or strings; prove
"old code fails" in a disposable copy, never by reverting the real worktree;
run large-payload tests under `systemd-run --user --scope -p MemoryMax=2G`.
Claude sessions cannot sudo (no_new_privs); a root step is launched through
`systemd-run --user konsole -e <script>` so Albert types the password himself.

## 2026-10-16 — toolkit input failures producing crash reports

**Owner:** [tooling crash repair #1816](https://github.com/popcre/ai-devops/issues/1816).

**Source repairs:** invalid repository input and unreadable Markdown now fail
the link checker normally; malformed or missing native usage input fails with
no counters or provider bytes; the private SSH password helper exits nonzero
when its no-follow open is refused. Secret-file checks and failure exit codes
remain enforced. Dependent current contract pins follow the corrected helper;
historical contracts remain unchanged and refused.

**Reviewer evidence:** the current pinned GLM fixture reconstructs all nine
own-output pages and denies a foreign session. That is offline source proof,
not #1791 installation or provider acceptance. The historical failed inner
subprocess output was not retained; its original cause remains unproven.

## 2026-11-11 — ghost workflow run records: queued forever, unaddressable by API

**Impact:** 22 workflow runs across `popcre/shared-db` (20) and `popcre/ai-devops`
(2) sat `queued` for up to five weeks with zero jobs ever created while the runs
listing showed nothing wrong. A 2026-11-06 session concluded the only escape was
a fresh PR number. On 2026-11-12 the batch read as "the merge queue is jammed",
costing a diagnosis cycle before the queue was proven healthy.

**Symptom:** the runs listing shows `status=queued` forever; the run has no jobs;
`GET` and `DELETE /repos/{owner}/{repo}/actions/runs/{id}` return 404 (shared-db)
or delete returns 403 `Could not delete the workflow run` (ai-devops); cancel is
refused with "Cannot cancel a workflow run that is completed". The record is
half-deleted on GitHub's side: every endpoint but the listing rejects it.

**Root cause:** a dispatch wedge (2026-11-11 20:22 UTC batch; same window on both
repos) leaves runs that never materialise into jobs. They can hold per-ref
concurrency groups declared with `cancel-in-progress: false`, which strands every
later run of that workflow on that ref — the 2026-11-06 case that forced a fresh
PR. Most standing ghosts sit on dead refs (merged PR branches) and block nothing;
a schedule ghost coexisted with the same workflow running green every few hours.

**Fix:** sweepers remove wedged runs when GitHub allows it and flag those that remain.
Shared-db checks every 10 minutes with `lane-watchdog.mjs --sweep-ghosts`
(PR #6216). Ai-devops checks every 30 minutes with `tools/ci/ghost-run-sweep.mjs` + `ghost-run-sweep.yml`
(PR #2492). A purge of the 22 standing records was filed with GitHub Support on
2026-11-12 ~8:05 PM EST (Actions → Stuck workflow; record IDs on
[popcre/shared-db#6215](https://github.com/popcre/shared-db/issues/6215)) and
completed 2026-11-17 — all 22 purged (20 on 2026-11-16, the last 2 on
2026-11-17); GitHub attributed the wedge to an Actions service incident
(https://www.githubstatus.com/incidents/dvy0t3mvh1lg). Both sweepers report
green ("no wedged queued runs").

**Prevention / go-arounds while the purge is pending:** nothing is globally
jammed — merges land and checks run. A ghost strands at most one workflow on one
ref. Escape hatches: push a new PR/branch (new ref = new concurrency group, the
proven workaround), let `lane-watchdog` re-dispatch missing check contexts on PR
heads, and treat a sweeper red as the alarm that one of these is biting.

## 2026-11-13 — the Windows installer died at startup: `ProgramFiles` dropped by the Git Bash tool shell

**Impact:** a fleet rollout of a skills-only release hit a hard stop on the first
Windows machine. The installer refused to run at all, with a PowerShell
parameter error that pointed at nothing useful. Roughly half an hour of
diagnosis, most of it spent suspecting the repository and the machine's
checkouts rather than the shell.

**Symptom:** `install-ai-devops-windows.ps1` fails immediately after printing
"Preparing repo" and "Repo exists; proving canonical clean main and
fast-forwarding only", with
`Cannot bind argument to parameter 'Path' because it is null.`

**Root cause:** not a repository problem, and not a bad checkout. When a
PowerShell process is spawned from the Git Bash tool shell, the environment
variables whose names contain a space or parentheses — `ProgramFiles` and
`ProgramFiles(x86)` — are dropped. The installer then calls `Join-Path` with an
empty base path while building its list of acceptable Git Bash locations, and
PowerShell reports the null parameter instead of the missing variable.

**Fix:** run the installer from a PowerShell that actually has the variable set
(a normal interactive PowerShell does), or set it explicitly before invoking.
Spawning a child PowerShell from the Bash tool shell reproduces the loss every
time.

**Prevention:** when something fails at startup with a null-parameter error,
print the values of the environment variables the failing line uses before
suspecting the code — one check of `ProgramFiles` in the same shell would have
named the cause in seconds. A defensive fallback inside the installer has
deliberately **not** been added and is not implied by this entry.
