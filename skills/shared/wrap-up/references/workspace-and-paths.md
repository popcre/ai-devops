# Workspace close, handoff concurrency, and GitHub-URL path rules

Loaded when Quick Check questions 1, 2, or 3 are **yes** or **unknown**.

## DesignFlow detection (run before shipping whenever anything changed)

Resolve the current repository rather than relying on the folder name:

1. Run `git rev-parse --show-toplevel` and `git remote get-url origin`.
2. Treat the session as DesignFlow only when the origin is in the `popcre`
   organization and the repository is one of these six exact names:
   `designflow-bff`, `designflow-frontend`, `designflow-backend`,
   `designflow-item-master`, `designflow-tracking`, or
   `designflow-data-syncing`.
3. If it is DesignFlow, load and run `dflow-ship` for the ship step (never a
   generic GitHub ship flow). Run docs and secrets first so new docs are
   included and secrets cannot be committed accidentally.

A path containing `dflow` is not enough; the verified origin and exact
repository name are the gate.

## Handoff concurrency and retention rules

- Check the coordinator's issue for a tidy ledger (`nested-checkup`) or, with
  no issue, read any `tidy-ledger.md` in its scratch folder. Count unresolved
  leftovers as unfinished work and include each entry's result, status, handoff
  link, and remaining work in any handoff you write.
- Write **ONE NEW file of your own**:
  `HANDOFF.d/<UTC>-<machine>-<agent>-<slug>.md` to the full `handoff-standard.md`
  (all 9 sections) and verify against its checklist using `handoff-writer`.
  Include every item deferred by the scope freeze, actionable cold. Once it
  passes, if asked whether it is comprehensive enough, answer "Yes" with
  evidence.
- **Do NOT rewrite the root `HANDOFF.md`.** It is a static pointer to
  `HANDOFF.d/`. If line 1 lacks `handoff-pointer: v1`, migrate it per
  `handoff-writer`: `git mv` it verbatim into `HANDOFF.d/`, then write the
  pointer.
- **Do NOT open, edit, tidy, or delete another session's `HANDOFF.d/` file.**
- **Retention:** delete YOUR `HANDOFF.d/` file only when the work is proven
  done and the successor rule in `handoff-writer` passes: the issue is closed,
  the landed outcome is verified, and no unfinished work remains. A closed
  issue creates a **SUCCESSOR REVIEW** candidate; closure alone never proves
  completion. Report candidates by name and owner. File count alone is never a
  problem (owner ruling 2026-08-13).

## Ship & verify

Commit and push everything per each repository's own `AGENTS.md` and documented
delivery rules:
- DesignFlow: `dflow-ship` and a PR to `develop`.
- Hetz/Coolify apps: `deploy-and-verify` (Claude) or `codex-github-ship`
  (Codex), including Actions/GHCR/Coolify and live-SHA proof.
- Other repos: installed client ship skill and local branch/PR/merge/deploy
  gates. Never infer a direct push to `main`. Never report "done" on unverified
  evidence.

## Close the workspace (order matters; each gate must pass before the next)

- **Uncommitted files:** decide every modified/untracked path — commit it,
  `.gitignore` it, or move it out of the repo. "I'll leave it" is allowed only
  if you name the file and reason in the closing report. Never `git clean`,
  never `git checkout --` over unreviewed work, and never touch a file you did
  not create this session.
- **Branch:** delete local and remote branches ONLY after proving the work
  landed — `gh pr view <n> --json state,mergedAt` shows `MERGED`. Never compare
  SHAs or use `git branch --merged` (squash merges destroy ancestry). If not
  merged, keep the branch and say so.
- **Worktree:** remove this session's worktree only when its tree is clean AND
  its branch is merged or intentionally preserved. Use `cleanup-worktree`. If
  anything is unmerged or uncertain, LEAVE THE WORKTREE and name it in the
  report.
- **Housekeeping inventory:** run `ai-housekeeping` (`docs/housekeeping.md`)
  and include its plain-English summary in the closing report. It is
  report-only; never act on its findings from inside wrap-up.
- **Never** delete a branch, worktree, or checkout another session is using,
  and never delete unmerged work to make the report look clean.

## Path rule — GitHub URLs only

Every file reference in `HANDOFF.d/` **and** in the next-session prompt must be
a GitHub URL:

`https://github.com/<org>/<repo>/blob/<ref>/<path>` (add `#L<n>` or `#L<n>-<m>`
for lines).

- **Never** write machine-local paths (`C:\...`, `/home/...`, `/Users/...`,
  `/c/...`, `~\...`, `~/...`) or bare relative paths alone.
- For unpushed work, say so and give the intended branch or PR URL once it
  lands; never invent a `main` URL for unpushed work.
