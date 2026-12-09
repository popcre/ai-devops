---
issue: 3358
status: OPEN
owner: claude/edge-dev4-wsl-toolkit-night-install
---

# edge-dev4 WSL — ai-devops toolkit first install (scheduled night run)

## 0. ⚠️ BUSINESS DECISIONS ONLY THE OWNER CAN MAKE

None. The coordinator session chose the route (pause runners at night; keep each
hold under 30 minutes).

## 1. What this application is

`popcre/ai-devops` is Albert's AI tooling toolkit. edge-dev4 is a Windows
machine whose WSL2 Ubuntu-24.04 (user `ai`) hosts 37 self-hosted GitHub
runners as systemd user units `actions-runner-*` under `~/actions-runners/`.

## 2. What we set out to do this session, and why

Finish the two follow-ups that the edge-dev4 WSL rebuild posted on
https://github.com/popcre/ai-devops/issues/3203:
1. Runner list: done in https://github.com/popcre/ai-devops/pull/3283 (merged).
   The theoracle docker runner is now recorded as a comment line in
   https://github.com/popcre/ai-devops/blob/main/config/edge-dev3-runners.tsv.
   The popwordpress rename had already landed in #3278.
2. Run the WSL toolkit first install (`install.sh`). This is still pending and
   is tracked on https://github.com/popcre/ai-devops/issues/3358.

## 3. Current state — what is true right now (2026-12-09 3:35 PM EST)

- Codex CLI 0.174 is installed in WSL (global npm) and signed in. This gives
  the first-install review the reviewer it needs (`--provider codex`).
- Script `~/.local/bin/night-install.sh` exists in WSL. Each firing checks once:
  - It exits if any `Runner.Worker` is running.
  - Otherwise it stops all runner units, runs `bin/ai-review-install
    --provider codex --operation first-managed-install --tests
    tests/run-parallel.sh` (capped at 23 minutes) from a detached worktree
    `/worksp/ai-devops-first-install`, then restarts the runners.
  - It then runs `ai-task-gates authorize-install --first-install` and
    `install.sh`.
  - It posts the result on #3203. `~/.cache/night-install.done` is written only
    when the install succeeds.
- Timer `night-install.timer` (a saved unit that stays enabled across restarts)
  fires every 20 minutes from 1:00 to 4:40 AM EST on 2026-12-10.
- Timer `night-install-check.timer` runs at 5:15 AM EST. If the done marker is
  missing, it posts a failure notice and the log tail on #3203.
- Log: `~/.cache/night-install.log` in WSL.
- All 37 runners are online.

## 4. Everything we tried that did NOT work

- Running the review during the day: `tests/run-parallel.sh` aborts at once
  ("a CI job started on this machine") whenever any `Runner.Worker` runs.
- Four daytime drain-then-pause tries (2:14–3:03 PM EST, 2026-12-08). The
  ai-devops runners carry 15–27 minute jobs, so the drain limit always expired
  first. The runners were restarted every time.
- A one-time `systemd-run` transient timer for the night of 2026-12-08. WSL
  restarted on 2026-12-09, which erased it, and it never fired. It was replaced
  by the saved units above.

## 5. Root causes and key findings

- The local test guard checks for any `Runner.Worker` on the host. A busy
  runner host therefore only gets a test window at night or during a pause.
- Transient systemd units do not survive a WSL restart. Use unit files.

## 6. Exact next steps

1. After 5:15 AM EST on 2026-12-10, read #3203 for the night run's comment.
2. On success: confirm in WSL that `command -v ai-task-gates` succeeds and that
   37 `actions-runner-*` units are active. Then close #3358 with that proof and
   delete this file.
3. On failure: read `~/.cache/night-install.log` and `/tmp/air.log` in WSL. Fix
   the cause. The timer window has passed, so set a new `OnCalendar` date in
   `~/.config/systemd/user/night-install.timer`, then run `systemctl --user
   daemon-reload`.
4. Afterwards, disable `night-install.timer` and `night-install-check.timer` and
   remove their unit files.

## 7. Constraints and gotchas in force

- Never kill a running CI job. Keep each runner hold under 30 minutes.
- Use `MSYS_NO_PATHCONV=1` when calling `wsl.exe` from Git Bash with `/mnt/...`
  paths.
- `$AI_GH_SIGNATURE` is empty in Claude Desktop Bash. Build the signature with
  `bin/ai-gh-signature`.

## 8. Access and environment

- Run from edge-dev4: `wsl.exe -d Ubuntu-24.04 -u ai`. sudo works without a
  password; gh is signed in as u2giants. SSH to edge-dev4 was refused on
  2026-12-08.
- WSL starts at boot through the Windows task "WSL keepalive at boot (edge-dev4
  runners)".

## 9. Open questions and risks

- Nightly jobs may keep the host busy all night. The 5:15 AM check would then
  report it, and a pause with a longer drain would be needed.
- If edge-dev4 is powered off overnight, nothing runs. The 5:15 AM check has
  `Persistent=true` and reports at the next boot.
