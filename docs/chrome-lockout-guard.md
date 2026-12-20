---
summary: Why automated Chrome runs can lock a Windows account, the Node preload that prevents it, how to check or remove it, and when to retire it.
kind: ops
status: current
read-when: A Windows account locks out, event 4625 names chrome.exe, a Node program fails to start because of NODE_OPTIONS, or pw-chrome-seed.cjs turns up
---

# Chrome account-lockout guard

**Owner:** `popcre/ai-devops`
([#3839](https://github.com/popcre/ai-devops/issues/3839)). Files:
`tools/chrome-seed/pw-chrome-seed.cjs` (the guard) and
`bin/ai-chrome-lockout-guard.ps1` (its installer).

## Problem

Chrome started with a fresh profile checks whether the Windows password is blank
by attempting a sign-in with an empty one. Windows records a failed sign-in:
event 4625, logon type 2, process `chrome.exe`, status `0xC000006A`. Playwright
and Puppeteer use a fresh profile for every launch, and ten failures in ten
minutes lock the account. On 2026-12-20 this locked edge-dev4 six times.

## What the guard does

The user's `NODE_OPTIONS` loads the guard into every Node process. When Node
starts `chrome.exe` or `chromium.exe` with a new `--user-data-dir`, the guard
first writes the answer Chrome caches after that check, so Chrome skips it. It
never changes a profile that already has a `Local State` file, and it does not
touch the user's real Chrome.

Not covered: browsers started by something other than Node (for example Python
Playwright), Microsoft Edge, and programs already open when the guard was
installed (restart them).

## Install, check, remove

`bin/install-ai-devops-windows.ps1` installs it on every run, so every Windows
development machine gets it with the normal toolkit update. It writes the entry to
two places and keeps any other `NODE_OPTIONS` entries in both:

- the user's `NODE_OPTIONS` variable, for every other program;
- `env` in `~/.claude/settings.json`, for Claude Code shells. The variable alone is
  not enough: apps pass on the environment they started with, and a variable set
  over SSH never reaches the signed-in desktop. On 2026-12-20 edge-dev4 locked three
  more times after a hand install that set only the variable.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File bin\ai-chrome-lockout-guard.ps1 -Check
powershell -NoProfile -ExecutionPolicy Bypass -File bin\ai-chrome-lockout-guard.ps1 -Remove
```

**Never delete `~\.ai-devops\chrome-seed` by hand while the setting is on:** Node
refuses to start when a file named in `NODE_OPTIONS` is missing. `-Remove`
switches the setting off and leaves the file for programs still running.

## Alternatives tested or rejected

- Chrome policy `MetricsReportingEnabled=0`: the failure still happened.
- Turning off Chrome's password manager by policy: it would remove saved-password
  filling from the user's real Chrome.

## Retirement

Remove the guard when an unguarded Playwright launch of installed Chrome with a
fresh profile no longer logs a chrome.exe event 4625. Check that after a major
Chrome upgrade if this area is being worked on. To retire it, first replace the
installer step with a `-Remove` run and let every Windows machine update once;
then delete the files, the suite and this page.
