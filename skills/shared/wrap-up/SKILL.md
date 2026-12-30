---
name: wrap-up
description: "End-of-session closer for Claude and Codex. Use for ANY \"wrap up\" variant (\"wrap it up\", \"dflow wrap up\", \"close out this session\", \"we're done here\", \"end of session\"), a full end-of-session docs update, \"is the handoff comprehensive enough?\", or \"is everything pushed and committed before we end?\". Routes here, not to a ship-only skill; delegates DesignFlow shipping to `dflow-ship` and runs the `shared-db-handover` gate in shared-db sessions."
---

# wrap-up

For repository knowledge capture, recovery or retrieval work, read the [pilot STATUS](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md) first. Do not re-plan.

Any message containing "wrap up" (including "dflow wrap up", "close out this session", "we're done here", "end of session") belongs here, never to a ship-only skill.

## Scope freeze — no new work after "wrap up"

Once invoked, take on **no new work**. Finish only what is genuinely in flight (written commit, open PR, running test, half-edited file), then stop. Do not start fixes, refactors, or follow-ups noticed during wrap-up (except an unsafe state like an exposed secret, broken main, or half-applied migration). Authorized work from before wrap-up still finishes. Everything deferred goes into the handoff, actionable cold.

## Quick check (run FIRST, read-only)

Answer all six questions from this session's history and **one combined read-only command** (`git status --short`, `git branch --show-current`, `git worktree list`, open PRs on this branch, tidy ledger comment on this session's issue and any `tidy-ledger.md`), plus the app's linked-session list where one exists. **After a compaction, any answer resting only on memory is "unknown". A failed read is "unknown".**

1. **Changes / workspace:** Were files changed or work published, or does this session own a branch, worktree, open PR, handoff file, reservation, or lock? (Scratch files do not count; memory notes belong to Q6.)
2. **Unfinished:** Is anything promised, unfinished, or unproven?
3. **Children / ledger:** Is any child chat or background job still open, or any ledger row unfinished? (Check the tidy ledger and linked-session list; a compacted chat may not remember its children.)
4. **Shared database:** Did this session, or any child it started (even a finished one), change the shared database, work in `popcre/shared-db`, or ever hold a claim there? Check history and issue claims. A child counts as "no" only when its brief or result shows it did no such work; else "unknown". (Read-only looks and ordinary application data need no handover, per `shared-db-handover`.)
5. **Credentials:** Did any password, key, or token appear?
6. **Decisions / facts:** Was any lasting decision or fact learned?

- **All six clearly "no":** reply `"Session closed, nothing open."` in one or two lines and stop. Do not load other skills or run `ai-housekeeping`.
- **Any "yes" or "unknown":** run the **Shared-database gate** FIRST if Q4 is yes or unknown, then run ONLY the matching steps below.

## Conditional steps (run only what matched)

### Shared-database gate (Q4 yes/unknown — FIRST)
Stop and run `shared-db-handover`, and read [`references/shared-db-ownership.md`](references/shared-db-ownership.md). Bare "wrap up" is enough to trigger this gate.
- `shared-db-handover` owns the entire closeout for work it governs. Never merge its unfinished implementation PR. Only its prose-only closeout PR may merge. After the checks below, stop if it covered everything. In mixed sessions, run the remaining steps only for other work.
- Every owned item must be either natively released or actually accepted by a verified successor (for a known successor, that actual session accepts the exact ready receipt). Preserve dirty or remote work through the governed recovery route before release; `--stop-author` is intermediate only — do not end the session with its reservation idle.
- After the last ownership operation, run `ai-shared-db-closeout-check` with this session's UUID and require zero owned open claims and zero owned preview, merge, or production stages before any closing statement.

### Children and background jobs (Q3 yes/unknown)
For open child chats, transfer coordinator closure to `close-nested` with the Quick check answers and gate results. It owns the single coordinator handoff, prompt and report. Stop here after it returns. Otherwise finish or record open background jobs and merge every unresolved tidy-ledger row (`nested-checkup` issue comment or `tidy-ledger.md`) into unfinished work.

### Docs (Q1 or Q6 yes/unknown)
Run `session-docs-update`: record lasting rulings/fixes in their owning guide via `ai-kb record` (never only a handoff/issue/commit), confirm temporary `ai-kb note` entries name `ends_with` and `review_by`, keep `ai-kb resume`, and resume any unfinished delivery check. When nothing changed and no durable fact was learned, report `"docs: n/a"` without running the skill (#498).

### Secrets (Q5 yes/unknown)
Run `secrets-to-1password` for credentials only (`vibe_coding`, owner ruling 2026-12-21). When none appeared, report `"secrets: n/a — none appeared"` without running the skill.

### Handoff, ship, and workspace (Q1, Q2, or Q3 yes/unknown)
Read [`references/workspace-and-paths.md`](references/workspace-and-paths.md) for DesignFlow detection, `HANDOFF.d/` concurrency/retention, ship & verify, workspace close order, `ai-housekeeping`, and GitHub-URL-only path rules.
- **DesignFlow detection (Q1):** check `git remote get-url origin` for `popcre/designflow-{bff,frontend,backend,item-master,tracking,data-syncing}` and use `dflow-ship` (after docs/secrets).
- **Handoff (Q1/Q2/Q3):** if anything is unfinished (including ledger leftovers or scope-freeze deferrals), write ONE new `HANDOFF.d/<UTC>-<machine>-<agent>-<slug>.md` via `handoff-writer` using GitHub URLs only. Never rewrite static `HANDOFF.md` or another session's file; delete yours only after verified completion and successor review.
- **Ship & verify (Q1/Q2):** only for work outside `shared-db-handover`, commit, push, PR/merge/deploy per repo rules and confirm clean tree and live proof.
- **Workspace & housekeeping (Q1–Q6 any yes/unknown):** decide every uncommitted file, delete branch only after `gh pr view` shows `MERGED`, remove worktree via `cleanup-worktree` only when clean and landed/preserved, and run report-only `ai-housekeeping`.

### Next-session prompt (Q1/Q2/Q3 unfinished — REQUIRED)
Whenever anything is unfinished (handoff written, unpushed commits, unmerged PR, open checklist, scope-freeze deferral, blocker, incomplete verification), print a self-contained copy-paste prompt in a fenced block at the very bottom of the chat reply (exempt from the 120-word Response Style cap; keep the summary above it under 120 words), using GitHub URLs only. Only when everything is proven done, write `"No follow-up prompt — this workstream is closed"`.

## Closing report (when any Q1–Q6 was yes/unknown)

Release every claim and lock first (and pass `ai-shared-db-closeout-check` if Q4 matched). Then reply in one message:

```md
## Session closed
- What we accomplished: [1-3 sentences, business language]
- Docs updated: [files, or "docs: n/a"]
- Secrets: [stored / "secrets: n/a — none appeared"]
- Handoff: [new HANDOFF.d/<file> + why, or none; list any SUCCESSOR REVIEW candidates by name and owner]
- Next-session prompt: [PRESENT in fenced block below / "No follow-up prompt — this workstream is closed"]
- Shipped: [commit SHAs, PR URLs, deploy verified yes/no]
- Loose ends / deferred by scope freeze: [items and where recorded, or "none"]
- Workspace & housekeeping: [uncommitted/branch/worktree decisions; `ai-housekeeping` plain-English summary]
```

End with the fenced next-session prompt (or the closed line). If anything is blocked, state what and the next step — never end on "done".
