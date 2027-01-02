# IMPLEMENTATION PLAN standard — how EVERY session must write a plan

For the selective fresh-reader pilot, read
[`plan_selective-fresh-reader.md`](../../plan_selective-fresh-reader.md) STATUS
first. It is opt-in and does not replace the self-audit below.

Hard standard, not a suggestion. Applies to Claude AND Codex, every time.
Companion to `handoff-standard.md`: the handoff records what happened, the plan
directs what happens next. Skill: `implementation-plan-writer`.

## The mindset (read this first)

The plan will be executed by a **brand-new AI session with a clean context
window**. It has NO knowledge of the app, the goal, this session's debugging,
the approaches already rejected, or why a step is worded the way it is — and no
access to the planning chat.

If the implementer would have to ask the planner a single question, that
question's answer belongs in the plan. Default to TOO MUCH: a long plan costs
minutes of reading; a thin plan costs a whole session and a wrong build.
The bar exists so ANY session — including a lower-tier implementer chosen
later — can execute the plan: plans never name their implementer, and routing
lives in [`model-tier-delegation.md`](model-tier-delegation.md).

Above all: **state the ultimate goal first, in plain business English.** When a
step turns out to be wrong — and on real work some step always is — the goal is
the only thing that lets the implementer choose correctly instead of building
the letter of a broken instruction.

## Required structure

```md
# IMPLEMENTATION PLAN — <topic> (<date>)

## 1. The ultimate goal — what we are trying to achieve
Plain business English. What is true when this is done that isn't true today?
End with: "If any step below conflicts with this goal, the goal wins — stop and flag it."

## 2. What this application is
What it does, who uses it, why. Repos, branch, stack, where it runs (URLs, hosts).

## 3. What triggered this work
Bug report / feature request / incident, the environment it was seen on, repro steps.

## 4. Scope — in and out
Explicit "NOT in this plan" list.

## 5. Current state of the code
Exists and works / half-done (file:line) / untouched. Committed? Pushed? Deployed? Branch?

## 6. Key findings and root cause
With file:line evidence and every non-obvious discovery that cost real time.

## 7. Approaches considered and REJECTED, and why
Including what was already tried and how it failed. Most-skipped section.

## 8. Design decisions already made (dated)
Mark each LOCKED (do not relitigate) or OPEN (implementer's judgment).

## 9. The plan — numbered, ordered steps
Per step: target files (file:line/function), intended behavior when done,
dependencies, and a verification gate — "you'll know it worked when ___."
Verify changes immediately with automated tests, sandbox proof,
and a direct or manual live check.
Nothing may be future-dated unless it genuinely must wait for a future date:
if a check, job, or verification can be safely run manually now in order to
complete a task, run it now and close the issue the same day; never specify
multi-day soak windows, multi-night rehearsals, or future-dated scheduled
follow-up checks when a direct or manual run completes and proves the work
(only exception: 1–2 working days max of live-traffic watching when a new
restriction or access-refusal list could lock live users out on unmapped
paths, unless Albert explicitly asks for longer; owner rulings 2026-12-28,
2026-12-30).
Group into phases for large work; mark the context cut points.
Mark every step `lead-only` or `helper-ok` with a one-line reason, by risk and
never by model name (criteria and pairs: `model-tier-delegation.md`). Each
`helper-ok` step states its stop-and-ask trigger. Close the plan with a lead
launch prompt that names roles, never models, and links the sheet by full
GitHub URL.
For trust-boundary work (parsers, pricing/money, files or data coming from
outside the repo) the plan MUST contain an adversarial-cases table — every
external input × its hostile case × the test that proves it — and is not
complete until every row names a test.

## 10. Tests required
Specific unit tests to add; the existing suite/command that must stay green.

## 11. Constraints, standing rules, and gotchas in force
Branch policy, shared-db for ALL schema changes, no band-aids, no silent
failures, nothing hard-coded, visual verification for UI — plus traps specific
to this work.

## 12. Access and environment
Authenticated CLIs/MCPs, target branch/env/URL, test logins by 1Password
vault + item title (NEVER values; 1Password is for credentials only — private
non-credential files go in `Dropbox/ai/`), how to run it locally.

## 13. Definition of done + risks and open questions
Code, tests, commit, push, CI green, deployed SHA verified, docs updated.
What could break, the rollback, what's still uncertain and how to decide it.
```

## Comprehensiveness checklist (every item must be YES)

- [ ] All 13 sections present (or "N/A" + reason).
- [ ] Ultimate goal stated in plain business English, up top, with the
      "goal wins over a wrong step" instruction.
- [ ] A fresh session could execute it without asking a single question.
- [ ] Rejected approaches and failed attempts included, with why.
- [ ] Every step names concrete files and has a verification gate.
- [ ] Every step is marked `lead-only` or `helper-ok` with a reason; no step
      names a model; every `helper-ok` step has a stop-and-ask trigger.
- [ ] The plan ends with a lead launch prompt.
- [ ] Trust-boundary work carries an adversarial-cases table — every external
      input × its hostile case × the test that proves it, every row naming a test.
- [ ] Locked vs. open decisions labeled.
- [ ] Explicit out-of-scope list.
- [ ] Tests specified by name/behavior, not "add tests."
- [ ] Every term, path, URL, identifier, SHA a newcomer wouldn't know is defined.
- [ ] Secrets by location only, never by value.
- [ ] Definition of done includes commit/push/CI/deploy verification.
- [ ] The plan and this session's new `HANDOFF.d/` file link directly to each
      other; root `HANDOFF.md` remains the static pointer.

## Mandatory self-audit gate (BEFORE showing the plan)

For an eligible complex plan, the optional [fresh-reader procedure](../../docs/fresh-reader-check.md)
may follow this self-audit. Record skip, unsupported or incomplete honestly;
none makes the mandatory self-audit fail or introduces approval.

Grade the draft against the checklist; loop until every item passes. Then answer,
citing sections:

1. Could a brand-new AI session with no project knowledge and no context from
   this conversation execute this plan to perfection, without asking anything?
2. Does the plan carry every piece of background, nuance and reasoning I hold —
   including what we ruled out and why?
3. Is the ultimate goal clear enough that the implementer could make a correct
   judgment call if a step turns out to be wrong?

Fix every gap found, re-run the whole audit, and preserve the final answers at the
end of the plan file. State in the closing message that the self-audit passed.

## Answering "is the plan detailed enough?" (do NOT reflex-answer "No")

Re-read the file, grade it once against the checklist, and if every item passes
answer **"Yes"** with the evidence, then stop. Answer "No" only when you can name
a specific missing checklist item — fix exactly that, re-grade, answer "Yes."
"More detail is always possible" is not a deficiency.

## Anti-patterns

- Steps with no goal above them, so a wrong step gets built anyway.
- "Refactor the service layer" — no files, no verification gate.
- Omitting the dead ends, so the implementer walks into them.
- Unlabeled decisions, silently redesigned by the implementer.
- No out-of-scope list.
- First draft of trust-boundary work sent to review without the adversarial-cases table.
- Future-dating tasks, checks, or jobs, or specifying multi-day soak windows, multi-night rehearsals, or scheduled follow-up checks when something can be safely run manually now to complete and prove the task (owner rulings 2026-12-28, 2026-12-30).
- A plan that only lives in chat.

## Mechanics

- Write it to a repo file (`IMPLEMENTATION-PLAN.md`, or `plan_<topic>.md`),
  commit and push. Hand the implementing session the file path, not a summary.
- For multi-phase work, instruct the implementer to re-read downstream phases
  before starting each one (drift check); pair with the `fresh-session` skill.
- **Every new plan must be registered in the handoff system.** Create your own
  new `HANDOFF.d/<UTC>-<machine>-<agent>-<slug>.md` file even when implementation
  has not started. Link that file directly to the plan, and link the plan back
  to that handoff file. The open plan is unfinished work and must not float
  outside the session-start route.
- Never rewrite root `HANDOFF.md`; it is the static pointer to `HANDOFF.d/`.
  Migrate a legacy full-document handoff per `handoff-standard.md` first.
- **STATUS table at the top from day one:** one row per step (done / partial / open,
  dated) plus a line naming where a fresh session starts. On a new plan every row is
  `open`; it exists so the first thing a reader sees is what is still true.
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
- **Executing part of a plan makes the rest of it lie.** Whoever does the work updates
  the plan in the same session — the `session-docs-update` skill
  carry a mandatory plan-file gate: de-stale the "current state of the code" section,
  keep the reasoning as history (a session that loses the *why* undoes the fix), mark
  verification that already passed, and record what is open and blocked on whom.
- **Discoverability beats memory.** Nobody recalls `plan_<topic>.md` months later.
  The `HANDOFF.d/` backlink is mandatory. Also link it from `AGENTS.md`, the
  topic doc, and any skill whose trigger
  leads there, and add a memory entry pointing at its STATUS table.
