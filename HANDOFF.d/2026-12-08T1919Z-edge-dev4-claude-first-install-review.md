---
issue: 3303
status: OPEN
owner: claude/edge-dev4 first managed install session (2026-12-08)
---

# HANDOFF — edge-dev4 first managed install: get the Codex first-install review to APPROVE, then bootstrap (2026-12-08T1919Z, edge-dev4/claude)

Written 2026-12-08 7:19 PM EST on edge-dev4 (Windows 11 Pro; WSL Ubuntu-24.04) by Claude Opus 5.5.

## 0. ⚠️ BUSINESS DECISIONS ONLY THE OWNER CAN MAKE

None open. Albert's standing instructions for this workstream, verbatim:
- "fix and rerun. and if the fix works, make sure it's also in the standard ai-devops tooling for all future machines"
- "Have codex call out ALL the problems at once and you fix ALL the problems at once"
- "it can't possible take this long." (at 7:19 PM EST — he is frustrated by the review loop; keep rounds short and batch fixes)
- Five reviewers only (owner ruling 2026-12-08): Codex CLI (subscription); GLM 5.4 via ZCode CLI (subscription); Muse Spark 1.3 Contributor on Muse Code (direct Meta API first, OpenRouter fallback); Antigravity (agy, subscription); DeepSeek V4.1 Flash 1017 via the cheapest OpenRouter provider. Qwen and the direct DeepSeek account are retired.

The only human step left is Albert typing his Windows admin password at the UAC prompt when the bootstrap reruns.

## 1. What this application is

[popcre/ai-devops](https://github.com/popcre/ai-devops) is Albert's AI developer toolkit (skills, reviewer wrappers, installers) installed onto each machine. edge-dev4 is the rebuilt former edge-dev3: Windows host plus WSL Ubuntu-24.04 that runs ~37 self-hosted GitHub runners and the nightly GitHub backup ([bin/ai-github-backup](https://github.com/popcre/ai-devops/blob/main/bin/ai-github-backup)).

## 2. What we set out to do this session, and why

Run [bin/bootstrap-windows-dev.ps1](https://github.com/popcre/ai-devops/blob/main/bin/bootstrap-windows-dev.ps1) on edge-dev4. It stopped with "Reviewed toolkit install authorization is missing" because this is a first install. The route ([docs/deployment.md](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md), first-install authorization section): `bin/ai-review-install --operation first-managed-install` must return APPROVE, then `ai-task-gates authorize-install --first-install`, then rerun the bootstrap elevated.

## 3. Current state — what is true right now

- All five reviewers were live-proven READY on edge-dev4 (Codex, GLM on ZCode, Muse direct + OpenRouter, Antigravity, DeepSeek via OpenRouter).
- Review rounds so far (base always `55132a2bc7ec032dbbdc1d149e47c5a2ff017b89`), every round REVISE, every finding fixed and merged:
  [#3261](https://github.com/popcre/ai-devops/pull/3261), [#3266](https://github.com/popcre/ai-devops/pull/3266), exhaustive audit 1 (16 findings) → [#3269](https://github.com/popcre/ai-devops/pull/3269) + [#3272](https://github.com/popcre/ai-devops/pull/3272), exhaustive audit 2 (14 findings) → [#3287](https://github.com/popcre/ai-devops/pull/3287), review at 56cde55c (4) → [#3297](https://github.com/popcre/ai-devops/pull/3297), review at 525aeb27 (3) → [#3302](https://github.com/popcre/ai-devops/pull/3302) (backup) + [u2giants/ai-devops-transcripts#6](https://github.com/u2giants/ai-devops-transcripts/pull/6) (edge-dev3-route.yml caller, merged).
- **[#3302](https://github.com/popcre/ai-devops/pull/3302) was OPEN in the merge queue at 7:19 PM EST.** A background job in the ended session was going to run the review on its merge commit; that job died with the session — rerun it.
- Findings trend: 3 → 3 → 16 → 5 → 14 → 4 → 3. Remaining findings are concentrated in bin/ai-github-backup history safety.
- Follow-ups filed: [#3262](https://github.com/popcre/ai-devops/issues/3262) (DeepSeek credit-watch/admission/unlimited-key Notes), [#3267](https://github.com/popcre/ai-devops/issues/3267) (test-install-ai-devops-windows.ps1 pre-existing failure), [#3270](https://github.com/popcre/ai-devops/issues/3270) (Linux CI reviewer runner needs ZCode + Muse Code).
- WSL at-boot keepalive scheduled task registered and verified (Ready, S4U, BootTrigger).

## 4. Everything we tried that did NOT work

- `--tests 'bash tests/run-parallel.sh'` (full suite) as the review's test gate: ~1–1.5 h and fails on Windows-environment tests unrelated to install (MAX_PATH in reviewer-maintenance, `op` installed breaks ssh-setup "no op" case, load flakes in pr-wait/task-gates). Use the focused install suite list below instead.
- Fixing only what each formal review reported: each round surfaced a different 3–5 findings. Exhaustive Codex audits (`ai-codex new <name> --prompt-file <brief>` asking for ALL Blocking findings) caught far more per round.
- Running installs/sign-ins from the Claude desktop Bash tool: its `%LOCALAPPDATA%` is redirected; installs land in a private copy. Use a Terminal panel tab.

## 5. Root causes and key findings

- The review covers the whole 55132a2b..main range (~300 files, >2 MB diff; the reviewer only sees the first 300k chars inline plus, since #3287, the full changed-file list). So every round re-reads lots of new code, and fixes themselves add new surface.
- bin/ai-github-backup on a rebuilt host is the riskiest area: fresh local mirror vs older NAS/Dropbox archives. Rule now: never lose an archived ref (conflicts kept under `refs/backup-conflicts/`), never copy a bundle that failed validation/recovery, pruning opt-in only.

## 6. Exact next steps

1. `gh pr view 3302 --json state,mergeCommit` — if not MERGED, `bin/ai-gh pr merge 3302 --auto` then `bin/ai-pr-wait 3302` (background).
2. In a detached worktree at the merge commit `M` (from `D:\repos\ai-devops`: `git fetch origin && git worktree add --detach C:/repos/ai-devops-review-M M`), run in the background:
   `bin/ai-review-install --provider codex --implementer claude --operation first-managed-install --base 55132a2bc7ec032dbbdc1d149e47c5a2ff017b89 --tests "set -e; for s in test-ai-install-manifest.sh test-ai-install-skills.sh test-ai-install-claude-launcher.sh test-ai-install-session-tmp.sh test-install-ai-provider-clis.sh test-install-stage-lock.sh test-installer-parity.sh test-uninstall.sh test-update-windows-route.sh test-windows-scripts.sh test-windows-job-run.sh test-ai-render-globals.sh test-ai-adopt-globals.sh test-ai-deepseek.sh test-setup-openrouter-registry.sh test-reviewer-routes.sh; do bash tests/\$s >/dev/null 2>&1 || { echo FAIL \$s; exit 1; }; echo ok \$s; done"`
   (~10–20 min). The report lands in `.ai/reviews/codex-final-check-first-managed-install-*.md`.
3. If REVISE: first run one exhaustive audit (`bin/ai-codex new <name> --prompt-file <brief>` asking for EVERY Blocking finding in the range, with the round's findings included), fix everything in ONE PR, merge, rerun step 2. If a test fails alone vs under load, rerun it alone before treating it as real.
4. On APPROVE: `ai-task-gates authorize-install --first-install --target-head <M> --installed-checkout C:\repos\ai-devops --installed-launcher <managed ai-task-gates launcher> --review-report <report> --reviewer-approval <report>` (exact usage in docs/deployment.md).
5. Rerun the bootstrap from a Terminal panel tab (not the Bash tool), with `-NoExit` so errors stay visible: `powershell -NoExit -ExecutionPolicy Bypass -File D:\repos\ai-devops\bin\bootstrap-windows-dev.ps1`. Albert types his admin password at UAC. Verify it ends with all rows OK, then close #3303.

## 7. Constraints and gotchas in force

- Albert's rule "fix only Blocking findings with the smallest fix" and "after two rounds without APPROVE, stop and report" — Albert explicitly overrode the two-round stop for this workstream ("fix and rerun"), and asked for all-at-once fixing.
- Never push to main; branch + PR + `bin/ai-gh pr merge <n> --auto` + `bin/ai-pr-wait <n>` in the background. The installed-checkout guard prints "refusing to move refs/heads/main" on pack-refs after commits; harmless.
- Python edits through heredocs in Git Bash turned `\a` into a bell character twice; verify backslash paths in .ps1 edits (`grep -c $'\x07'`).
- Parse-check .ps1 with pwsh using a script file and forward-slash paths.
- WSL-only suites (backup, ubuntu-install-stages, install-user-switch) skip under Git Bash; run them with `wsl.exe -d Ubuntu-24.04 -- bash -c 'cd /mnt/c/... && bash tests/...'`.

## 8. Access and environment

- Machine edge-dev4; working checkout `D:\repos\ai-devops`; installed toolkit target `C:\repos\ai-devops`.
- Codex signed in (subscription); ZCode signed in (`zcode-cli login zai`); agy signed in (Google OAuth); OpenRouter reviewer key and registry CA present under `~/.config/ai-devops/secrets/`.
- Leftover worktrees from this session: `C:/repos/ai-devops-a4-backup` (branch audit4-fix-backup = PR #3302; remove after it merges) and `C:/repos/ai-devops-handoff` (this handoff's branch). `D:/repos/ai-devops-fixmain` and `D:/repos/ai-devops-review-prompt` are NOT from this session; leave them.

## 9. Open questions and risks

- Each review round may still find new issues because the range is huge. If two more all-at-once rounds don't converge, raise with Albert whether to narrow the review base (e.g. to the last approved install commit for another machine) — that is a process choice, not a business one, but it changes what the gate covers.
- #3287 made Linux and Windows installs fail (non-zero) when a required reviewer setup fails, where they used to warn. A machine without 1Password access will now report install incomplete.
