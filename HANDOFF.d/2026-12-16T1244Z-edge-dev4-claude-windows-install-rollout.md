---
issue: 3586
status: OPEN
owner: claude/windows-install-skip-unchanged (edge-dev4 side session of the fleet-sync coordinator)
---

# Faster Windows installer: rollout and the one leftover test failure

Written 2026-12-16 7:44 AM EST on edge-dev4 by Claude.

## 0. ⚠️ Business decisions only the owner can make

None — nothing in this workstream needs Albert. Rollout and the test repair are
technical work the AI does itself.

Already settled — do NOT re-ask:

- 2026-12-15: skipping unchanged optional installer stages is the chosen fix for
  slow Windows syncs (the task came from Albert's question about a 43-minute
  update). The source gate, install authorization and launcher receipt stay
  unconditional.
- Albert never merges; the AI merges through the merge queue.

## 1. What this application is

`popcre/ai-devops` is Albert's shared AI toolkit: skills, global instructions,
launchers and helper scripts installed onto every machine his AI tools run on
(Windows: edge-dev4, 916, 4837, others; Linux: hetz). The Windows installer is
[`bin/install-ai-devops-windows.ps1`](https://github.com/popcre/ai-devops/blob/main/bin/install-ai-devops-windows.ps1).
It installs skills for each AI client, globals, scheduled tasks, optional
GitHub-login checks, then refreshes machine launchers through
[`bin/install-machine-tools.ps1`](https://github.com/popcre/ai-devops/blob/main/bin/install-machine-tools.ps1),
which stamps the install receipt. It holds a machine-wide lock
(`Global\AiDevOpsToolkitInstall`), so two installs never overlap.

## 2. What this session set out to do, and why

Albert asked why a toolkit update on edge-dev4 on 2026-12-14 took 43 minutes;
about 20 was blamed on the Windows installer. Goals: profile it, skip stages
whose inputs did not change, give `ai-second-opinion` a Windows launcher
(sync-dotfiles step 1a calls it), and make sync-dotfiles step 2 compare only
`mcp.env` variable lines. Done-when: a no-change rerun under 3 minutes on
Windows, with tests proving skipped stages rerun when inputs change.

## 3. Current state — what is true right now

Done and merged: [PR #3536](https://github.com/popcre/ai-devops/pull/3536),
merge commit
[d0835603](https://github.com/popcre/ai-devops/commit/d0835603fc2c5071e6cc8abd430841ee89548b74)
(2026-12-14 10:58 PM EST). Contents:

- New stage cache [`bin/windows-install-stage-cache.ps1`](https://github.com/popcre/ai-devops/blob/main/bin/windows-install-stage-cache.ps1):
  SHA-256 fingerprint of each stage's input files/texts plus a live probe;
  skips while the fingerprint matches the last successful run and the stamp is
  younger than its age limit (168 h; GitHub login check 24 h). Failure or
  exception clears the stamp. Test mode (`AI_DEVOPS_INSTALL_TEST_MODE=1`)
  never reads or writes stamps. Stamps live in the user's
  `.local\state\ai-devops\install-stages\` folder. `-RefreshAll` forces every
  stage.
- Five cached stages in the installer: `blocker-watch-task`,
  `worktree-reap-task`, `local-watch-task`, `github-login-check`,
  `github-ssh-login-copy`.
- `ai-second-opinion` row added to
  [`config/machine-tools.tsv`](https://github.com/popcre/ai-devops/blob/main/config/machine-tools.tsv);
  `install-machine-tools.ps1` now makes a Python tool's `.cmd` run its sibling
  Bash launcher (`%~dp0<name>`), because `bash.exe <file>` ignores `#!`.
- [`skills/shared/sync-dotfiles/SKILL.md`](https://github.com/popcre/ai-devops/blob/main/skills/shared/sync-dotfiles/SKILL.md)
  step 2 compares only `NAME=value` lines.
- Tests: [`tests/test-windows-install-stage-cache.ps1`](https://github.com/popcre/ai-devops/blob/main/tests/test-windows-install-stage-cache.ps1)
  (12 cases) and an extended
  [`tests/test-windows-source-gate.ps1`](https://github.com/popcre/ai-devops/blob/main/tests/test-windows-source-gate.ps1).
- Docs: [`docs/deployment.md`](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md).

Verified on edge-dev4 with the branch installer against the real installed
checkout: run 1 88 s (stamps written), run 2 18.2 s (all five skipped), run 3
with one changed input re-ran only that stage, 18.3 s.

**NOT done (still open):**

1. **Rollout — issue [#3586](https://github.com/popcre/ai-devops/issues/3586).**
   Checked 2026-12-16 7:50 AM EST: edge-dev4's installed checkout already
   contains d0835603 and `ai-second-opinion.cmd` exists in its launcher folder
   (installed by the fleet-sync coordinator session, not by this one). Not yet
   checked there: a second no-change install finishing under 3 minutes with
   the five "skipped" lines. Every other Windows machine: not checked.
   Owned by the fleet-sync coordinator session on edge-dev4 that started this
   one; if that session is gone, the next session does it.
2. **Windows PowerShell 5.1 test failure — issue
   [#3267](https://github.com/popcre/ai-devops/issues/3267)** (open, no
   comments, no assignee).
   [`tests/test-install-ai-devops-windows.ps1`](https://github.com/popcre/ai-devops/blob/main/tests/test-install-ai-devops-windows.ps1)
   fails under `powershell.exe` 5.1 with "skills dry run did not preview the
   newly doubled copy". Proven pre-existing: it fails identically on unchanged
   `main` (checked in a temporary main worktree on 2026-12-14). Passes under
   pwsh 7. Not caused by #3536; deferred by the wrap-up scope freeze.

## 4. What did NOT work (dead ends)

- Assuming the installer caused the 20 minutes. Timestamps show the 12-14
  install ran ~1.5 min (fast-forward 9:11:07 PM EST, done ~9:12:30 PM EST).
  The rest was outside the installer's stages (session prep / waiting). Do not
  hunt for more installer time there.
- Splatting an array into the timing wrapper bound arguments by position; use a
  hashtable with named parameters.
- First cut let test-mode runs write a stamp into the real user state folder
  (a `github-login-check` stamp appeared at 03:37 UTC). Fixed: test mode uses no
  state root. If you see a stale stamp, delete that folder's file; it only
  forces a rerun.
- Running `test-windows-source-gate.ps1` while another install held the
  machine lock fails with "Another toolkit installation holds the machine-wide
  install lock". Wait for the other install, then rerun.
- One 5.1 run hit a transient "paging file too small" error; rerun.

## 5. Root causes and key findings

- Real cost on a no-change rerun was the optional GitHub steps: `gh auth status`
  ~12 s and copying the GitHub login for SSH sessions 35–83 s (the `ai-gh`
  gate paces GitHub calls). Everything else totals ~15 s.
- `bash.exe <file>` ignores a `#!` line, so a `.cmd` that runs a Python tool's
  source directly through Bash breaks; run the generated Bash launcher instead.
- Profiling notes are also summarized here; no other copy is needed.

## 6. Exact next steps

1. Rollout (#3586), edge-dev4 first. Check whether the fleet-sync session
   already did it: on the machine, `git -C <installed checkout> log -1` must be
   at or past d0835603. If not, run the normal protected Windows install
   (`bin/install-ai-devops-windows.ps1` from the installed checkout with its
   usual authorization; never `git pull` there). You'll know it worked when the
   install receipt names a SHA at or past d0835603 and `ai-second-opinion.cmd`
   exists in the user's `.local\bin` and `ai-second-opinion --help` exits 0.
2. Run the same install a second time on that machine. You'll know it worked
   when it prints "unchanged since … skipped" for the five stages and finishes
   in under 3 minutes.
3. Repeat 1–2 on every other Windows machine; record each result on #3586 and
   close it when all pass (signed with `$AI_GH_SIGNATURE`). Then delete this
   file in a PR.
4. #3267 (separate): reproduce with
   `powershell.exe -File tests/test-install-ai-devops-windows.ps1` on a Windows
   machine, find why the skills dry run omits the "doubled copy" preview under
   5.1 only, fix in a branch + PR. You'll know it worked when the suite passes
   under both 5.1 and pwsh 7.

## 7. Constraints and gotchas

- Never push to `main`; branch, PR, `bin/ai-gh pr merge <n> --auto`, then
  `bin/ai-pr-wait <n>` in the background. Never `--admin`/`--squash`.
- Never `git pull` in an installed checkout; it advances only through the
  protected install.
- Do not weaken the source gate, install authorization or launcher receipt.
- Commit only as Albert's verified identity (`git var GIT_COMMITTER_IDENT`).
- Repository is public: no transcripts, secrets or private artifacts.
- Git Bash ignores `TZ`; compute EST as UTC−5.

## 8. Access and environment

- GitHub via `bin/ai-gh` as `u2giants`. Secrets in 1Password `vibe_coding`;
  none were needed or seen here.
- Installs on remote Windows machines go over Tailscale SSH (see memory/docs
  for each machine); SSH sessions there are elevated.

## 9. Open questions and risks

- Risk: a stage whose real-world dependency changes outside the listed inputs
  stays skipped up to its age limit (7 days; 1 day for the login check).
  Mitigation: `-RefreshAll`. Decided 2026-12-14.
- Risk: #3267 hides other 5.1-only installer regressions while it stays red.
