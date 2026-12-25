---
name: wrap-up
description: "End-of-session closer for Claude and Codex. Use for ANY \"wrap up\" variant (\"wrap it up\", \"dflow wrap up\", \"close out this session\", \"we're done here\", \"end of session\"), a full end-of-session docs update, \"is the handoff comprehensive enough?\", or \"is everything pushed and committed before we end?\". Routes here, not to a ship-only skill; delegates DesignFlow shipping to `dflow-ship` and runs the `shared-db-handover` gate in shared-db sessions."
---

# wrap-up

For repository knowledge capture, recovery or retrieval work, read the [pilot STATUS](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md) first. Do not re-plan.

One word closes the session properly. Runs the closing rituals in order
and ends with a single consolidated report. From this point on the session takes
on no new work — see the scope freeze below. Skip nothing silently — if a step
doesn't apply, say so in the report.

## Scope freeze — no new work after "wrap up"

The moment a wrap-up is invoked, this session stops taking on new work. That is
the point of closing: everything after this line is either finishing what is
already in flight or writing it down for the next session.

- **Finish what is genuinely in progress** — a commit that is written but not
  pushed, a PR that is open but not merged, a test that is running, a file that
  is half-edited. Complete it, then stop.
- **Do NOT start anything new.** No new issue, no new fix, no "while I'm here"
  cleanup, no refactor you noticed on the way out, no follow-up you thought of
  yourself. This includes work Albert mentions in passing during the wrap-up and
  problems you discover while running the closing steps — they go in the
  handoff, not into this session.
- **A bug found during wrap-up is a handoff item, not a task.** Write it down
  with what you saw. Do not fix it. The one exception is a change that makes the
  session unsafe to leave — an exposed secret, a broken main branch, a
  half-applied migration — which is finishing, not starting.
- **This does not license leaving authorized work undone.** Work Albert asked
  for BEFORE the wrap-up and that is still unfinished is in progress: finish it.
  The freeze blocks NEW scope, never the original request.
- **Because nothing new gets done here, the handoff carries the whole load.**
  Everything deferred by this rule must appear in the handoff file with enough
  detail that the next session can act on it cold — what it is, where you saw
  it, why it was deferred, and the exact next step. A deferred item that is not
  written down is lost work, and that is the failure this rule exists to
  prevent.

## Trigger phrases

- "wrap up" / "wrap it up"
- "dflow wrap up" / "wrap up dflow" / "dflow wrap-up" (project-prefixed — still THIS skill)
- "close out this session" / "we're done here" / "end of session"

> Any message containing "wrap up" belongs to this skill, even when a project
> name is attached. Do NOT route "dflow wrap up" to `dflow-ship` — `dflow-ship`
> is only Step 5 (ship & verify) of this skill's chain, and it does not update
> the .md docs. Running it alone silently skips the docs step. This skill runs
> docs FIRST, then calls `dflow-ship` for the ship step.

## Step 0 — detect the project ship skill (run this FIRST)

Resolve the current repository rather than relying on the folder name:

1. Run `git rev-parse --show-toplevel` and `git remote get-url origin`.
2. Treat the session as DesignFlow only when the origin is in the `popcre`
   organization and the repository is one of these six exact names:
   `designflow-bff`, `designflow-frontend`, `designflow-backend`,
   `designflow-item-master`, `designflow-tracking`, or
   `designflow-data-syncing`.
3. If it is DesignFlow, load and run the `dflow-ship` skill for this closeout's
   ship step. Do not substitute a generic GitHub ship procedure. Run the
   safety and documentation steps below before `dflow-ship` commits anything,
   so new docs are included and secrets cannot be committed accidentally.

This check is mandatory even when Albert says only "wrap up" and does not name
DesignFlow. A path containing `dflow` is not enough; the verified origin and
exact repository name are the gate.

## Step 1 — the shared-database gate

Before anything else, answer this out loud in the session: **did this session
touch the shared Supabase database or `popcre/shared-db`, dispatch sub-agents,
or hold a claim on a shared-db issue?**

Check rather than assume — the session's own history and its claims on
`popcre/shared-db` issues. If the answer
to ANY of those is yes, **stop and run the `shared-db-handover` skill now**; it
owns the whole close-out for this session, including releasing claims, the `db-work`
queue, and one handoff block per sub-agent. Come back to the chain below only
for the parts that skill does not cover.

Bare "wrap up" is enough to trigger this gate. Albert never has to name the
shared-db skill, the issue commands, the labels, or a path letter — if he did,
this gate would be broken. A generic handoff from a shared-db session is
incomplete, and so is a session that ends holding an unreleased claim.

### Ownership fallback — verify before ending

Do not treat a handoff note, a stopped chat, `capacity_state: relinquished`,
lease expiry, or an owner-issued handoff-ready receipt as successful closeout.
They can leave exact-object reservations held and prevent other sessions working.

Before ending, verify the following. Every owned item must be either natively
released or **actually accepted by a verified successor**. If there is no accepted successor, preserve
and publish source/evidence, park the open PRs without deleting branches, and
execute native ordinary `--release-claim` as the exact owner. Use the merged
`--park` option where available; otherwise close preserved PRs with resume notes
before the ordinary release. Never retire unfinished source, reuse a version,
remove protection by hand, fake expiry, or claim the application outcome complete.
For a known successor, that actual session accepts the exact ready receipt.
Preserve dirty or remote work through the governed recovery route before release.
`--stop-author` is only an intermediate step during an actual transfer; do not
end the session with its reservation idle.

After the last ownership operation, run installed
`ai-shared-db-closeout-check` using this session's actual UUID. Save its JSON
receipt and require success: zero owned open claims and zero owned preview,
merge or production stages. The checker rejects relinquished/expired/ready claims
and fails closed on unreadable data; foreign sessions' reservations are not ours
to remove. Missing tooling requires supported reviewed installation, not a
self-written substitute. No successful wrap-up statement before this final check.

While structural work is active, use owner-bound `--check-in-author` every ten
minutes and before a protected write. Fresh author permission is at most thirty
minutes; a stopped session performs handoff immediately. A check-in explicitly
confirms that execution is still needed; no unattended timer renews an idle chat.

## The chain

2. **Docs** — run the installed client documentation skill
   (`session-docs-update`): confirm every **lasting** ruling, correction or
   verified fix reached its owning guide through `ai-kb record`, never only a
   handoff, issue or commit message. Confirm each temporary item saved with
   `ai-kb note` names its ending issue (`ends_with`) and review date
   (`review_by`). Keep the same-task `ai-kb resume` check and use
   `ai-kb reconcile` only after verifying transfer or withdrawal. Record what
   this session learned or changed in the right .md files (AGENTS.md / docs/ /
   your own `HANDOFF.d/` file), and route any shared-backend change through its
   governed repository. If nothing durable changed, state that explicitly.
   Keep pending notes protected with no automatic publication. Resume any
   unfinished delivery check on the exact payload before handing it off as
   ready.
   When the session changed no files and learned no durable fact, report
   "docs: n/a" and move on without running the skill (#498).
3. **Secrets** — run the `secrets-to-1password` skill: sweep the session for
   any credential that appeared and store **credentials only** in the
   `vibe_coding` vault with rich notes (never files, handoffs, or non-secret
   notes — owner ruling 2026-12-21). When no credential, token, or connection string appeared in the
   session, report "secrets: n/a — none appeared" without running the skill.
4. **Handoff-safe state** — every touched repo: no mystery untracked files,
   no half-done merges. Check the coordinator's issue for a tidy
   ledger (written by `nested-checkup`) or, with no issue, read any
   `tidy-ledger.md` in its scratch folder.
   Count unresolved leftovers from every entry as unfinished work. Include
   each entry's result, status, handoff link if present and remaining work
   in any handoff you write. If work is unfinished, write **ONE NEW file of your own**:
   `HANDOFF.d/<UTC>-<machine>-<agent>-<slug>.md` (e.g.
   `HANDOFF.d/2026-07-29T2140Z-t16-claude-supabase-mcp-scoping.md`) to the full
   `handoff-standard.md` — all 9 sections — and CHECK IT AGAINST ITS CHECKLIST. A
   stranger who walked in off the street must be able to continue with no
   questions, as effectively as you can right now, including knowing what was
   tried and failed. A three-sentence handoff is a failure; expand until the
   audit passes (use the `handoff-writer` skill, which owns the naming rules,
   the static `HANDOFF.md` pointer, legacy migration, and retention). Name every
   file by its GitHub URL (see the path rule under step 7) — never a
   machine-local path. Once it
   passes, if asked whether the handoff is comprehensive enough, answer "Yes"
   with evidence — do not reflexively answer "No, I'll fix it."

   The scope freeze above makes this section load-bearing: every item you
   declined to start during this wrap-up must be written here, actionable cold.

   Concurrency rules, non-negotiable — other agents may be working the same
   checkout right now:
   - **Do NOT rewrite the root `HANDOFF.md`.** It is a static pointer to
     `HANDOFF.d/`. If it is still a legacy full document (line 1 lacks
     `handoff-pointer: v1`), migrate it per `handoff-writer`: `git mv` it verbatim
     into `HANDOFF.d/` as one open workstream, then write the pointer.
   - **Do NOT open, edit, tidy, or delete another session's `HANDOFF.d/` file.**
   - **Retention:** delete YOUR `HANDOFF.d/` file only when the work is proven
     done and the successor rule in `handoff-writer` passes: the issue is
     closed, the landed outcome is verified, and no unfinished work remains.
     A closed issue creates a **SUCCESSOR REVIEW** candidate; it is not proof of
     completion. Report candidates by name and owner. File count alone is never
     a problem. When an issue closes, review its linked handoff under Stage 7b
     and keep the handoff open until acceptance evidence confirms every
     deliverable landed; issue closure alone never proves completion.
5. **Ship & verify** — commit and push everything per each repository's own
   `AGENTS.md` and documented delivery rules. DesignFlow uses `dflow-ship` and
   a PR to `develop`. Hetz/Coolify apps use `deploy-and-verify` on Claude or
   `codex-github-ship` on Codex, including Actions/GHCR/Coolify and live-SHA
   proof. Other repositories use their installed client ship skill and local
   rules. Never infer that another repository permits a direct push to `main`;
   use its required branch, PR, review, merge, and deployment gates. Confirm
   working trees are clean and pushes landed. Never report "done" on
   unverified evidence.

6. **Close the workspace** — leave no orphaned branch, worktree, or file.
   Order matters; each gate must pass before the next.
   - **Uncommitted files:** every modified/untracked path gets an explicit
     decision — commit it, add it to `.gitignore`, or move it out of the repo.
     "I'll leave it" is only allowed if you name the file and the reason in the
     closing report. Never `git clean`, never `git checkout --` over unreviewed
     work, and never touch a file you did not create this session (another
     session may own it — see `concurrent-session-clobber-hazards`).
   - **Branch:** delete the local and remote branch ONLY after proving the work
     landed — `gh pr view <n> --json state,mergedAt` shows `MERGED`. A squash
     merge rewrites SHAs, so never compare SHAs and never use `git branch
     --merged` (squash merges destroy ancestry and it misreports). Confirm
     the PR state on GitHub. If it is not merged, keep the branch and say so.
   - **Worktree:** remove this session's worktree only when its tree is clean
     AND its branch is merged or intentionally preserved. Use the
     `cleanup-worktree` skill — it owns the safety audit, recovers unique work,
     and never treats age as proof that deletion is safe. If anything is
     unmerged or uncertain, LEAVE THE WORKTREE and name it in the report.
   - **Housekeeping inventory:** run `ai-housekeeping` (see
     [`docs/housekeeping.md`](../../../docs/housekeeping.md)) and include its
     plain-English summary in the closing report so Albert sees the current
     candidates. It is report-only; never act on its findings from inside the
     tool.
   - **Never** delete a branch, worktree, or checkout that another session is
     using, and never delete unmerged work to make the report look clean.

7. **Next-session prompt — REQUIRED whenever anything is unfinished. A
   closeout that omits it while work remains is INCOMPLETE; do not send the
   closing report without it.** End with a copy-paste prompt Albert can drop
   into a fresh session to resume exactly here. **When work is unfinished,
   always print it directly in the chat reply** in its own fenced block at the very bottom — never omit it
   to stay under the 120-word Response Style cap, and never hide it only inside
   a handoff file or artifact link. (Response Style explicitly exempts this
   fenced prompt from the 120-word cap; keep the closing summary above it under
   120 words.) Make the prompt self-contained: a stranger pasting it into an
   empty session must be able to continue with no chat context. It states the
   repo and branch, the one-sentence goal, what is already done, the exact next
   action, how to verify success, and a pointer to the `HANDOFF.d/` file written
   in step 4 — every file named by its **GitHub URL** (see the path rule
   below), never a machine-local path.

   **Unfinished means any of:** you wrote a `HANDOFF.d/` file in step 4;
   commits are unpushed; a PR is unmerged; an issue or checklist item is still
   open; a scope-freeze item was deferred; a step is blocked; verification is
   incomplete. **If you wrote a handoff file, the prompt is mandatory — the two
   always travel together.**

   Only when EVERYTHING is proven done (landed, verified, nothing deferred)
   say "No follow-up prompt — this workstream is closed" instead of inventing
   one. Do not invent completeness: if you are unsure, write the prompt.

   **Self-check before sending the report:** is any work unfinished? If yes, is
   the fenced prompt the last thing in the message? If the first answer is yes
   and the second is no, write the prompt now. A report with neither the fenced
   prompt nor the closed line has not finished this step.

### Path rule — GitHub URLs only

The next session may run on a different machine. Every file reference in the
`HANDOFF.d/` file **and** in the next-session prompt must be a GitHub URL the
successor can open in a browser from anywhere:

`https://github.com/<org>/<repo>/blob/<ref>/<path>` (add `#L<n>` or
`#L<n>-<m>` for a line or range).

- **Never** write machine-local paths: `C:\...`, `/home/...`, `/Users/...`,
  `/c/...`, `~\...`, `~/...`. Those only work on the machine that wrote them.
- A bare relative path (`docs/foo.md`) is not enough on its own — give the full
  GitHub URL.
- For work that is not yet pushed, say so and give the intended GitHub URL
  (branch or PR) once it lands. Do not invent a `main` URL for unpushed work.

## Closing report (plain English, one message)

**Release every claim and lock first.** Before the closing report, release
every database claim and lock this session holds (shared-db object claims,
author reservations, migration or preview locks, any app-level advisory lock)
and prove zero remain with `ai-shared-db-closeout-check`. A claim still held at
the closing report is a wrap-up failure, not a disclosure item.

```md
## Session closed
- What we accomplished: [1-3 sentences, business language]
- Docs updated: [files, or "nothing durable changed"]
- Secrets: [stored/none found]
- Handoff: [new HANDOFF.d/<file> written + why / none because work is complete;
  files deleted only after successor review. Report SUCCESSOR REVIEW candidates
  whose issue is closed by name with their owner; closure alone is not completion.
  Never report the file COUNT as a problem: 20 concurrent workstreams means 20
  files and that is correct (owner ruling 2026-08-13)]
- Next-session prompt: [PRESENT in the fenced block below / "No follow-up
  prompt — this workstream is closed" — only when nothing is unfinished]
- Shipped: [commit SHAs, PR URLs, deploy verified yes/no]
- Loose ends: [anything Albert should know, or "none"]
- Deferred by the scope freeze: [what you found or were asked during wrap-up and
  did NOT do, and where it is written down — or "nothing came up"]
- Workspace: [uncommitted files decided; branch deleted/kept + why; worktree
  removed/kept + why]
- Housekeeping: [run `ai-housekeeping` and paste its one-screen summary here in
  plain English so Albert sees the current candidates. Report-only: never act
  on the findings from inside the wrap-up.]

Then, as the last thing in the message, the fenced next-session prompt from
step 7 (or the single line saying the workstream is closed). If work is
unfinished and the fenced prompt is missing, the closeout is INCOMPLETE —
write the prompt before sending this report.
```

If any step could not be completed (blocked push, failing test), say exactly
what and what the next session should do — do not end the report on "done".
