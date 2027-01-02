---
name: implementation-plan-writer
description: Write or audit an implementation plan that a brand-new AI session can execute without chat context. Use for "write an implementation plan", "plan this feature/fix", PLAN.md, giving another session a build plan, or checking whether a plan is detailed enough.
---

# implementation-plan-writer

For the selective fresh-reader pilot, read
[`plan_selective-fresh-reader.md`](../../../plan_selective-fresh-reader.md) STATUS
first. It is opt-in and does not replace the self-audit below.

## The failure this skill exists to kill

Plans get written by the session that did the thinking — and that session
silently assumes the implementing session shares its context. It doesn't. A new
session opens the plan with **zero** knowledge of the app, the goal, the earlier
debugging, the rejected approaches, or why step 3 is worded that way. The result
is an implementer that builds the letter of the plan and misses the point, or
stops to ask questions that the planning session already knew the answer to.

**Rule: the implementation plan must stand completely on its own.** If the
implementer would have to ask the planner one question — or read the planning
chat, or guess at intent — that answer belongs in the plan.

An implementation plan is a **handoff + a build spec**. Everything the
`handoff-writer` standard demands about background and dead ends applies here,
plus the forward-looking build detail below.

## Two modes

- **Mode A — WRITE:** produce or update an implementation plan. Follow the
  structure, then the self-audit gate.
- **Mode B — JUDGE:** the user asks whether an existing plan is
  detailed/comprehensive enough for a fresh implementing session. Re-read the
  actual file, grade it against the checklist, and answer per
  **§ Answering the verification question**. Do NOT reflex-answer "No."

## Required structure (13 sections — never drop one silently; write "N/A" + why)

Write for an implementer who **walked in off the street this morning** and has
only this document. Default to TOO MUCH: a long plan costs minutes of reading, a
thin plan costs a whole session of rediscovery and a wrong build.

### Part 1 — Why (the part sessions always omit)

1. **The ultimate goal — what we are actually trying to achieve.**
   Plain business English, first, before any technical wording. What will be
   true for the user/business when this is done that isn't true today? This is
   the section the implementer re-reads when the plan and reality disagree —
   when a step turns out to be wrong, the goal is what they steer by. State
   explicitly: *"If a step conflicts with this goal, the goal wins — stop and
   flag it."*
2. **What this application is** — what it does, who uses it, why it exists.
   Repos, branch, stack, where it runs (URLs, hosts, environments).
3. **What triggered this work** — the bug report, feature request, incident, or
   business need, including the environment/URL it was observed on and how to
   reproduce it if it's a bug.
4. **Scope — in and out.** An explicit "NOT in this plan" list. Unbounded scope
   is how a two-file change becomes a refactor.

### Part 2 — What we already know (so it isn't rediscovered)

5. **Current state of the code** — what already exists and works, what is
   half-done and its EXACT state with `file:line` refs, what is untouched.
   Committed? Pushed? Deployed? On which branch/environment?
6. **Key findings and root cause** — what investigation established, with
   `file:line` evidence. Every non-obvious discovery that cost real time.
7. **Approaches considered and REJECTED, and why** — the most-skipped section.
   Includes anything already tried that failed and how it failed. Without this
   the implementer "improves" the plan by walking straight into a dead end.
8. **Design decisions already made, and their reasoning** — with dates. State
   which decisions are **locked** (do not relitigate) and which are **open** for
   the implementer's judgment. Ambiguity here is how implementers quietly
   redesign the feature.

### Part 3 — How to build it

9. **The plan — numbered, ordered, executable steps.** For EACH step:
   - What to change, in `file:line` / function / component terms — the target
     files named, not "the relevant service".
   - How it should behave when done (the intent, not just the edit), so a step
     that's slightly wrong can still be implemented correctly.
   - Dependencies: what must be done first; what can run in parallel.
   - **No long holds:** no step may make work wait more than 30 minutes
     (hold windows, cool-downs, retry delays, idle limits). A closed or
     resolved item never holds anything (owner rule 2026-11-20).
   - **Nothing future-dated unless it must; run manually now to finish (owner
     rulings 2026-12-28, 2026-12-30):** verify changes immediately with
     automated tests, sandbox proof, and a direct or manual live check.
     Never future-date a task, check, job, or follow-up unless it genuinely
     must wait for a future date. If a check,
     job, or verification can be safely run manually now in order to complete
     a task, run it now and close the issue the same day. Do not specify
     multi-day soak windows, multi-night rehearsals, or future-dated scheduled
     follow-up checks when a direct or manual run completes and proves the
     work. Only exception: when enforcing a new restriction or access-refusal
     list could lock live users out on unmapped paths, watch live traffic for
     1–2 working days max unless Albert explicitly asks for longer.
   - **Verification gate: "you'll know it worked when ___"** — a command,
     an HTTP check, a test name, or a screenshot of a specific screen.
   - For trust-boundary work (parsers, pricing/money, files or data coming
     from outside the repo): the plan MUST contain an **adversarial-cases
     table** — every external input × its hostile case × the test that proves
     it — and is not complete until every row names a test.
   - Where a step is genuinely a judgment call, say so and give the criteria.
   - **Who does it: `lead-only` or `helper-ok`, with a one-line reason.** The
     plan is written to be run by a lead session that dispatches the
     mechanical steps to its harness's lower-tier helper and verifies them
     (pairs and rules: `templates/system/model-tier-delegation.md`). Mark by
     risk, never by model name. A step is `lead-only` when it is on that
     sheet's do-NOT-handoff list, when it reshapes logic that decides a
     production outcome, when a mistake would not be caught by the step's own
     gate, or when it is a live-proof judgment. Everything else is
     `helper-ok` only if its files, edits and gate are named so exactly that
     the helper needs no decision. For each `helper-ok` step state its
     **stop-and-ask trigger**: what the helper must bring back to the lead
     instead of deciding.
   Group steps into **phases** when the work is large enough that a session
   would run out of context; mark the natural cut points (see `fresh-session`).
10. **Tests required** — the specific unit tests to add for the new code, and
    the existing suite/command that must stay green. Never "add tests."
11. **Constraints, standing rules, and gotchas in force** — branch policy, DB
    changes go through `shared-db` (never app-repo migrations), no band-aids, no
    silent failures, nothing hard-coded, visual verification for UI work, plus
    every trap specific to THIS work. Name them; do not assume the implementer
    has read the global rules.
12. **Access and environment** — which CLIs/MCPs are authenticated, the target
    branch/env/URL, test logins by 1Password location (vault + item title,
    **never values**; 1Password is for credentials only — private non-credential
    files go in `Dropbox/ai/`), and how to run/serve the thing locally.

### Part 4 — Landing it

13. **Definition of done + risks and open questions** — the checklist that makes
    this complete (code, tests, commit, push, CI green, deployed SHA verified,
    docs/handoff updated), what could break and the rollback, and what remains
    genuinely uncertain with the criteria for deciding it.

## Comprehensiveness checklist (objective — every item must be YES)

This is what "comprehensive" means here. It is a fixed bar, not a feeling. "It
could always be more detailed" is NOT an item on this list.

- [ ] All 13 sections present (or "N/A" + reason).
- [ ] **The ultimate goal is stated in plain business English, up top**, with the
      "if a step conflicts with the goal, the goal wins" instruction.
- [ ] A fresh session could implement it **without asking a single question** and
      without reading the planning chat.
- [ ] Rejected approaches and failed attempts are written down, with why.
- [ ] Every step names concrete files/functions and has a verification gate.
- [ ] Every step is marked `lead-only` or `helper-ok` with a reason, no step
      names a model, and every `helper-ok` step has a stop-and-ask trigger.
- [ ] Trust-boundary work carries an **adversarial-cases table** — every
      external input × its hostile case × the test that proves it, every row
      naming a test.
- [ ] Locked vs. open decisions are labeled.
- [ ] Explicit out-of-scope list.
- [ ] Tests are specified by name/behavior, not "add tests."
- [ ] Every term, path, URL, identifier, and SHA a newcomer wouldn't know is
      defined or referenced.
- [ ] Secrets referenced by location only, never by value.
- [ ] Definition of done includes commit/push/CI/deploy verification.
- [ ] The plan links to this session's new `HANDOFF.d/` file, and that handoff
      links back to the plan. The root `HANDOFF.md` remains the static pointer.

## Mandatory self-audit gate (Mode A — BEFORE showing the plan)

For an eligible complex plan, the optional [fresh-reader procedure](../../../docs/fresh-reader-check.md)
may follow this self-audit. Record skip, unsupported or incomplete honestly;
none makes the mandatory self-audit fail or introduces approval.

After drafting, grade the plan against the checklist. If ANY item is "no,"
expand and re-grade — loop until all pass. The FIRST version presented MUST
already pass; never show a draft you know is thin intending to fix it after
pushback. Write and answer these three questions, citing the plan sections that
support each answer:

1. Could a brand-new AI session with no project knowledge and no context from
   this conversation execute this plan to perfection, without asking me anything?
2. Does the plan carry every piece of background, nuance, and reasoning I
   currently hold — including what we ruled out and why?
3. Is the ultimate goal stated clearly enough that the implementer could make a
   correct judgment call if a step turns out to be wrong?

Do not accept a bare "yes" — name the supporting sections and any gap found, fix
the gap, then re-run the whole audit. Preserve the final answers at the end of
the plan file. In your closing message, state that the self-audit passed and what
makes the plan comprehensive.

## Answering the verification question (Mode B)

When asked whether the plan is comprehensive/detailed enough:

1. **Re-read the actual plan file first** — never answer from memory.
2. Grade it once against the checklist above.
3. **If every item passes → answer "Yes,"** plainly, with the evidence (map each
   audit dimension to the section that satisfies it). Then stop. Do not invent
   work or append "but I could add more."
4. **Answer "No" only if you can name a SPECIFIC missing checklist item** — a
   real gap the implementer would trip on. Name it, fix exactly that, re-grade,
   answer "Yes."
5. Never answer "No, I'll improve it" as a reflex or a hedge.

## Anti-patterns (the ways plans fail the next session)

- Assuming the implementer knows what "the RFQ issue" or "the new flow" means.
- Leading with the steps and never stating the goal — so the implementer can't
  tell right from wrong when the plan is imperfect.
- "Refactor the service layer" / "wire it up" / "finish the migration" — steps
  with no files and no verification gate.
- Silently omitting the approaches already tried and rejected.
- Leaving locked decisions unlabeled, so the implementer redesigns them.
- No out-of-scope list, so scope grows silently.
- Sending the first draft of trust-boundary work to review without the
  adversarial-cases table.
- Future-dating tasks, checks, or jobs, or specifying multi-day soak windows,
  multi-night rehearsals, or scheduled follow-up checks when something can be
  safely run manually now to complete and prove the task (owner rulings
  2026-12-28, 2026-12-30).
- A plan that only lives in chat. It must be a file (see Mechanics).
- Naming a model as a step's implementer, or leaving a step without a
  `lead-only` / `helper-ok` mark.
- Three bullet points called a plan. Under a screen of text for non-trivial work
  is almost certainly too thin — re-audit.

## Mechanics

- **End the plan with a lead launch prompt.** A fenced, self-contained prompt
  for the lead session: what to read first, which steps it does itself, which
  it hands to its helper and in what order, the helper's rules (finished work
  or an evidenced blocker; no design decisions; no merges or posts; ask the
  lead when a stop-and-ask trigger fires; taken back after 30 minutes
  stuck), and the checks the lead runs itself. The steps and the prompt name
  roles, never models: do not list which model is the helper. Point to the
  delegation sheet by its full address, `https://github.com/popcre/ai-devops/blob/main/templates/system/model-tier-delegation.md`,
  because the lead may be working in another repository.

- Write to a repo file — `IMPLEMENTATION-PLAN.md`, or `plan_<topic>.md` for a
  scoped piece of work — then commit and push. A plan that lives only in chat is
  lost when the session ends.
- If the implementing session will be a different tool (Codex, another Claude
  session), the plan file IS the brief — hand over its path, not a summary.
- In a concurrently-edited checkout, stage only your own hunks.
- For multi-phase work, mark the context cut points and instruct the implementer
  to **re-read the downstream phases before starting each one** (drift check);
  pair with the `fresh-session` skill at each cut.
- **Every newly created plan must be registered in the handoff system.** Create
  your own new `HANDOFF.d/<UTC>-<machine>-<agent>-<slug>.md` file and put a
  direct relative Markdown link to the plan in it. Put a direct relative link
  back to that handoff file in the plan. This applies even when no implementation
  work has started: the open plan is itself unfinished work that a future session
  must be able to discover.
- Never rewrite the shared root `HANDOFF.md`; it is the static pointer to
  `HANDOFF.d/`. In a legacy repo where `HANDOFF.md` is still the full handoff,
  follow the `handoff-writer` migration rule first, then add your own file.
- Delete/complete the plan file only when the work it describes is truly done.
- **Put a STATUS table at the top from day one** — one row per step (done / partial /
  open, dated) plus a line naming where a fresh session starts. On a brand-new plan
  every row is `⬜ open`; that is fine. It exists so the first thing any reader sees
  is what is still true.
- **A row marked done cites an artifact, never a bare number.** The evidence cell must
  name something a reader can open and re-derive the claim from: a file path under the
  repo's verification/tests tree, a commit SHA, a CI run id, or the exact command to
  re-run. A count, percentage, or row total with no artifact behind it is not evidence,
  and neither is an issue or PR number on its own — those say where a discussion
  happened, not what was proven. Real failure it prevents: in `popcre/shared-db` a
  cell claiming "86 object / 38 behavior assertions" was restated as fact in a plan, an
  approval note, and a handoff before anyone checked. The source said 86 object and
  **33** behaviour tests, and it was a pull-request description rather than a run. The
  figure was wrong, relabelled in transit, and unsourced at every hop. No CI check can
  catch that class; only citing the artifact can.
- **A STATUS row that is "code landed, not accepted" leaves a checklist item on
  the same GitHub issue when that code landed.** Live proof is required before
  an outcome is closed. If live proof is not yet done, leave a checklist item on
  the **same** issue (e.g. `- [ ] live proof`) and name it in the session's
  closing note. Do **not** open a leftover-proof issue, an "unproven step"
  issue, or a second ticket for that gap.
- **A plan goes stale the moment someone executes part of it.** Whoever does the work
  owns updating it — the `session-docs-update` skill carries a
  **mandatory plan-file gate** for exactly this (de-stale the "current state" section,
  keep the reasoning as history, mark passed verification, record what is blocked and
  on whom). Real failure it prevents: on 2026-07-26 four steps of
  `plan_phase3-config-consolidation.md` were executed while its current-state section
  still described the pre-fix world, which would have made the next session redo
  finished work.
- **Make it discoverable, not memorable.** Nobody will remember `plan_<topic>.md`
  three months on. The `HANDOFF.d/` backlink is mandatory. Also link the plan
  from `AGENTS.md` (the router), the topic doc,
  and any skill whose trigger leads there; add a memory entry saying "read its STATUS
  table first — do not re-derive or re-plan".

---

_Canonical cross-tool standard: `templates/system/implementation-plan-standard.md`
in the `ai-devops` repo. Companion standard for past-facing work:
`templates/system/handoff-standard.md` (skill: `handoff-writer`). This SKILL.md is
self-contained; keep it in sync when either standard changes._
