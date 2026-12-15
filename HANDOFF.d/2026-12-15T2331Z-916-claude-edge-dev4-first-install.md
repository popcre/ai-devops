---
issue: 3358
status: OPEN
owner: claude session 6f5e181b ("Do the edge-dev4 rebuild's two follow-ups"), closed 2026-12-15
supersedes: HANDOFF.d/2026-12-09T2035Z-edge-dev4-claude-wsl-toolkit-night-install.md (same session, removed here)
---

# edge-dev4 WSL — finish the ai-devops toolkit first install (#3358)

## 0. Business decisions only the owner can make

None. Every open item below is technical. Do not ask Albert to approve anything.

## 1. What this is

[`popcre/ai-devops`](https://github.com/popcre/ai-devops) is Albert's AI tooling
toolkit. edge-dev4 is a Windows 11 machine. Its WSL2 distro `Ubuntu-24.04`
(user `ai`) hosts 37 self-hosted GitHub runners as systemd **user** units
named `actions-runner-*`. An idle manager (`edge-wake-control.service`)
deliberately keeps idle runners stopped and wakes them on demand, so "11 of 37
active" is normal. A runner whose log says "Runner listener exit with 0 ... no
retry needed" was stopped by that manager, not broken.

## 2. Goal and why

Complete the first managed install of the toolkit inside edge-dev4 WSL, post
live proof on [#3358](https://github.com/popcre/ai-devops/issues/3358), and
close it. The canonical checkout `/worksp/ai-devops` holds a PARTIAL install at
`e7ec81e`. The `ai-task-gates` launcher is absent, and a main-guard
reference-transaction hook refuses `git pull` there.

## 3. State right now (2026-12-15, 6:31 PM EST)

- #3358 is OPEN. edge-dev4 still holds the partial install and runs CI jobs normally.
- These local blockers were found and fixed (all merged):
  - [#3442](https://github.com/popcre/ai-devops/pull/3442): test temp dirs 0700 under umask 002.
  - [#3446](https://github.com/popcre/ai-devops/pull/3446): Muse Code pin.
  - [#3455](https://github.com/popcre/ai-devops/pull/3455): codex-handoff session names.
  - [#3456](https://github.com/popcre/ai-devops/pull/3456): a test inherited the Codex model.
  - [#3544](https://github.com/popcre/ai-devops/pull/3544): the Windows installer crashed on an empty ApplicationData in installer-parity.
- Latest round: Dec 15, 9:03 AM EST, head `f8b8cd8`.
  - All 177 test suites passed.
  - The Codex review said REVISE with four Blocking findings. All four were in other sessions' recent work, and all four are now fixed and closed:
    - [#3545](https://github.com/popcre/ai-devops/issues/3545) via [#3555](https://github.com/popcre/ai-devops/pull/3555)
    - [#3546](https://github.com/popcre/ai-devops/issues/3546) via [#3556](https://github.com/popcre/ai-devops/pull/3556)
    - [#3547](https://github.com/popcre/ai-devops/issues/3547) via [#3554](https://github.com/popcre/ai-devops/pull/3554)
    - [#3548](https://github.com/popcre/ai-devops/issues/3548) via [#3557](https://github.com/popcre/ai-devops/pull/3557)
- The same review left two non-blocking Notes that were not addressed:
  - [`tools/ci/ghost-run-sweep.mjs#L154`](https://github.com/popcre/ai-devops/blob/main/tools/ci/ghost-run-sweep.mjs#L154) accepts a successful retry after its 30 s deadline.
  - [`config/reviewer-registry.json#L27`](https://github.com/popcre/ai-devops/blob/main/config/reviewer-registry.json#L27) still lists the mothballed Muse in the fallback order.

## 4. The core problem (why rounds keep failing)

[`bin/ai-review-install`](https://github.com/popcre/ai-devops/blob/main/bin/ai-review-install)
runs `--operation first-managed-install` with `--base` set to the installed
checkout's HEAD (`e7ec81e`). Every round therefore reviews EVERYTHING merged
to main since Dec 11, which is mostly other sessions' new work, and keeps
returning fresh REVISE findings. The standing rule "after two rounds without
APPROVE, stop" applies. Do not loop more rounds. Fix the review scope first.

## 5. Tried and failed (do not repeat)

- Launching full-install from a `wsl ... bash -lc` background shell left the process stopped (state T) for 7 hours. Always launch it as `systemd-run --user --unit=<name> bash /home/ai/.local/bin/full-install.sh`.
- Rounds on Dec 11 at 12:05, 12:26 and 12:53 PM EST and on Dec 15 at 9:21 AM EST all returned REVISE, each time for unrelated new code.
- A WSL restart at 6:53 PM EST on Dec 13 killed that day's round.
- Git Bash mangles inline `$vars` in `wsl ... bash -c "..."`, and `/mnt/c` scratch files gave I/O errors. Instead, pipe scripts in with `wsl -d Ubuntu-24.04 -u ai --cd /home/ai -- bash -s < file`.

## 6. How an install round works

The round runs from `~/.local/bin/full-install.sh` on edge-dev4 as user `ai`.

1. Fetch, set head = `origin/main`, and create fresh detached worktrees: R = `/worksp/ai-devops-first-install` and T = `/worksp/ai-devops-install-task`.
2. In R, run `AI_TEST_IGNORE_CI=1 bin/ai-review-install --provider codex --implementer claude --operation first-managed-install --base <installed HEAD> --tests 'tests/run-parallel.sh -j 1' --timeout 1700`.
3. In T, run `bin/ai-task-gates start --class installation`, then `authorize-install --first-install`. Review and install must be separate tasks.
4. Pause the active runners. From T, run `./update.sh --installed-checkout /worksp/ai-devops --expected-head <head>`. Restart the runners, then post proof on #3358.

Logs are in `~/.cache/`: `night-install.log` (summary), `night-air.log` (review), `night-auth.log` and `night-install-sh.log`. The script must keep `umask 022` and `ulimit -n 65536`. The night timers are disabled; keep them off.

## 7. Open items needing attention (in order)

1. **Change the review scope.** This is waiting as a task card in Albert's app: "Scope first-install review to install-relevant changes". Make `first-managed-install` review only what the install depends on, or base it on a commit that already passed review or CI, so other sessions' new work stops blocking it. Add tests, open a PR and merge it.
2. **Then run ONE install round** (section 6) and see it through. Verify:
   - update.sh rc=0
   - `command -v ai-task-gates` resolves
   - `~/.cache/night-install.done` exists
   - runner services are healthy under the idle manager

   Post the proof on #3358 and close it.
3. **[#3561](https://github.com/popcre/ai-devops/issues/3561)**: two fleet-sync Linux checks fail when the suite runs on Windows. This predates today's fixes and was filed for the automatic fixer. Confirm it gets picked up.
4. **The two review Notes** in section 3. File a follow-up issue for each if none exists; add no new machinery.
5. Fleet machines receive the #3545–#3548 fixes at their next sync. Act only if a sync reports trouble.

## 8. How to verify done

#3358 is closed. Its proof comment shows:
- review APPROVE
- update.sh rc=0
- `ai-task-gates` resolving
- healthy runner services

## 9. Pointers

- Issue: https://github.com/popcre/ai-devops/issues/3358
- Runner list: https://github.com/popcre/ai-devops/blob/main/config/edge-dev3-runners.tsv
- Handoff rules: https://github.com/popcre/ai-devops/blob/main/skills/shared/handoff-writer/SKILL.md
