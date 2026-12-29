---
name: fresh-session
description: Give an opinion, and take no action, on whether work should move to a new AI session. Measures this session and any nested subsessions, says which to keep, replace or close, and whether the handoff covers every remaining phase. Use for "fresh session?", "new context window?", "is context getting full?", "which subsessions are too long?", or handing the next phase to a new agent.
---

# fresh-session

Gives Albert an opinion: stay, or move to a fresh session. When this session
coordinates nested subsessions, the opinion covers each one and the coordinator.

## Opinion only

This skill looks and answers. It changes nothing:

- Do not write or edit any file, handoff, plan, issue or PR; commit, push or merge.
- Do not start, stop, message, archive, detach or rename any session or subagent.
  Asking a child how full it is also counts: it adds a turn. Measure it instead.
- Do not load `wrap-up`, `close-nested`, `nested-checkup` or `handoff-writer`. Name the one to run.

Give the opinion and stop. The advice is carried out only when Albert says so
afterwards, or when another standing instruction already requires it.

## Step 1: measure

Find the family with `mcp__ccd_session_mgmt__list_sessions` `{"linked": true}`
and a `limit` high enough to return them all. It returns the parent, siblings
and grandchildren too. Judge only this session and its descendants: follow
`startedBy` down from this session's own id (`get_session` `"self"`). No
descendants means a single session; use step 2.

Read each session's size from the first source that works:

1. `mcp__ccd_session_mgmt__get_usage` with its `session_id` (`"self"` for this
   one): use `context.tokensUsed`. Plan limits in the same reply are irrelevant.
2. Its local transcript: on the last main-thread assistant message, add
   `input_tokens`, `cache_read_input_tokens` and `cache_creation_input_tokens`.
   Print only the numbers, never transcript text.
3. Otherwise **unknown**. Say so; never guess. Cloud sessions are usually unknown.

In Codex, ZCode, MiMo or a plain CLI, use the client's own session list and
context display. Subagents are not sessions: they end by themselves, so
mention only ones still running, because they tie the coordinator down.

Then judge **condition**. Size only says how closely to look; it is never the
verdict. Look for signs of wear in the recent turns (`list_events` for a child):

- repeating a mistake already corrected, or redoing finished work;
- forgetting or contradicting a decision, instruction or fact from earlier;
- losing track of what is done and what is left;
- an auto-compact that dropped details the remaining work needs.

| Reading | When |
|---|---|
| **Fine** | No signs of wear, however large |
| **Filling** | One minor sign, or close to its auto-compact point with much work left |
| **Worn** | Clear or repeated signs |

At the next natural stopping point past about 250k tokens, check for wear.
Recommend moving when worn, or when the next phase is independent. If unsure,
get an outside check. Size never forces a move. The number is an estimate,
not a measured limit: setup alone can use about 80k. If a child's recent turns
cannot be read, its condition is **unknown**.

A chat can check these facts about itself:

- Its size (`get_usage` with `"self"`).
- Whether its checkout is clean.
- Whether its PR is merged.
- Whether it has no background work.
- Whether it has finished a phase.

Missing evidence means **unknown**. A clean checkout does not prove every
promise was kept.

Then sort each child by the work it has left, from its state, PR and issue, plus
a short `list_events` read if that is unclear:

- **Done**: its work is merged or finished. Size no longer matters.
- **Nearly done**: one small step remains, such as a merge or a check.
- **Work left**: substantial work remains.

## Step 2: judge one session

Favor a fresh session when it is worn, or when a phase just finished and the
next is independent and well specified in a plan. Favor staying when the next
step is small, tightly coupled to what just happened, or relies on live context
not worth writing down.

## Step 3: judge a coordinator and its subsessions

Judge each child on its own. One worn child is never a reason to close the
others.

| Child | Fine or filling | Worn |
|---|---|---|
| **Done** | Close it | Close it |
| **Nearly done** | Keep it | Let it finish, then close it |
| **Work left** | Keep it (filling: no new task after this one) | Replace it: it wraps up, then a fresh subsession continues from its handoff |

An unknown child is kept if it is progressing; flag it as unmeasured.

Then judge the coordinator, counting only children that are not done:

| Coordinator | Children | Opinion |
|---|---|---|
| Fine | All fine | Carry on |
| Fine | Some or all worn | Keep the coordinator. Replace only the worn children with work left, each at its next stopping point |
| Filling | Any | As for fine, but plan to replace the coordinator when the current children finish |
| Worn | None left | Close the done children, then `wrap-up` the coordinator |
| Worn | All or nearly all worn | Replace the whole tree: `close-nested` |
| Worn | The fine ones will finish soon | Start nothing new, let them finish, then `close-nested` |
| Worn | The fine ones have long work left | Replace the coordinator and any worn children; keep the fine ones running (below) |

**Keeping children when the coordinator is replaced.** A child stays linked to
the coordinator that started it, so its finish notices go to the old one, not
the new one. The old coordinator's handoff must therefore list every kept
child's session id, task, branch and PR. The new coordinator messages each one by
id, asks it to report to the new coordinator's id from then on, and still checks
on them itself. `close-nested` is the wrong tool here: it closes every
child. If that overhead outweighs the context the children would lose, say so
and recommend `close-nested` instead.

## Step 4: would the handoff hold up?

Only when recommending a replacement. Read the plan and any existing handoff and
report gaps; do not fix them:

- Does anything this session did or learned change a later phase, through to the
  end of the plan, without being written down?
- Does the plan tell the next agent to re-read all later phases when it finishes
  its own, and report drift?
- For a tree: does every child with work left have its remaining work recorded?

No handoff yet is a normal gap: "a handoff must be written first."

## Output

Plain words, inside Albert's normal reply limits:

1. The opinion in one sentence, with the reason.
2. For a tree: the coordinator's verdict, then children grouped as keep,
   replace, let finish, or close, named by title with the reason for any change. If there are
   many, name only those needing a change and count the rest.
3. Gaps that must be closed before moving, if any.
4. The exact words Albert can reply with to have it done, such as "Replace those two."

Albert is not technical. Call the handoff "a written summary for the next
session", and do not give token counts unless he asks.

## Related

- `wrap-up`: closes one session and writes its handoff.
- `close-nested`: closes a coordinator and every subsession.
- `nested-checkup`: acts on the subsessions (close, answer or replace each)
  while the coordinator keeps working.
- `handoff-writer`: writes or audits the handoff document.
- `close-old-session`: the backward-looking counterpart, for resuming a stale session.
