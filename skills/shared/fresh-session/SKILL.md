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
- Do not load `wrap-up`, `close-nested` or `handoff-writer`. Name the one to run.

Give the opinion and stop. The advice is carried out only when Albert says so
afterwards, or when another standing instruction already requires it.

## Step 1: measure

Find the family with `mcp__ccd_session_mgmt__list_sessions` `{"linked": true}`
and a `limit` high enough to return them all. It returns the parent, siblings
and grandchildren too. Judge only this session and its descendants: follow
`startedBy` down from this session's own id (`get_session` `"self"`). No
descendants means a single session; use step 2.

Read each session's fullness from the first source that works:

1. `mcp__ccd_session_mgmt__get_usage` with its `session_id` (`"self"` for this
   one): use `context.tokensUsed`. Plan limits in the same reply are irrelevant.
2. Its local transcript: on the last main-thread assistant message, add
   `input_tokens`, `cache_read_input_tokens` and `cache_creation_input_tokens`.
   Print only the numbers, never transcript text.
3. Otherwise **unknown**. Say so; never guess. Cloud sessions are usually unknown.

In Codex, ZCode, MiMo or a plain CLI, use the client's own session list and
context display. Subagents are not sessions: they end by themselves, so
mention only ones still running, because they tie the coordinator down.

| Size | Reading |
|---|---|
| Under about 100k tokens | **Fine** |
| About 100k to 150k | **Filling**: finish the current task, start no new one |
| Over about 150k, or about 300 assistant turns | **Full** |

Use tokens, not percent: a large window can be a low percent and still be long.
Repeated mistakes, forgotten decisions or a past auto-compact make it full at
any size.

Then sort each child by the work it has left, from its state, PR and issue, plus
a short `list_events` read if that is unclear:

- **Done**: its work is merged or finished. Size no longer matters.
- **Nearly done**: one small step remains, such as a merge or a check.
- **Work left**: substantial work remains.

## Step 2: judge one session

Favor a fresh session when it is full, or when a phase just finished and the
next is independent and well specified in a plan. Favor staying when the next
step is small, tightly coupled to what just happened, or relies on live context
not worth writing down.

## Step 3: judge a coordinator and its subsessions

Judge each child on its own. One full child is never a reason to close the
others.

| Child | Fine or filling | Full |
|---|---|---|
| **Done** | Close it | Close it |
| **Nearly done** | Keep it | Let it finish, then close it |
| **Work left** | Keep it (filling: no new task after this one) | Replace it: it wraps up, then a fresh subsession continues from its handoff |

An unknown child is kept if it is progressing; flag it as unmeasured.

Then judge the coordinator, counting only children that are not done:

| Coordinator | Children | Opinion |
|---|---|---|
| Fine | All fine | Carry on |
| Fine | Some or all full | Keep the coordinator. Replace only the full children with work left, each at its next stopping point |
| Filling | Any | As for fine, but plan to replace the coordinator when the current children finish |
| Full | None left | Close the done children, then `wrap-up` the coordinator |
| Full | All or nearly all full | Replace the whole tree: `close-nested` |
| Full | The fine ones will finish soon | Start nothing new, let them finish, then `close-nested` |
| Full | The fine ones have long work left | Replace the coordinator and any full children; keep the fine ones running (below) |

**Keeping children when the coordinator is replaced.** A child stays linked to
the coordinator that started it, so its finish notices go to the old one, not
the new one. The old coordinator's handoff must therefore list every kept
child's session id, task, branch and PR, and the new coordinator must check on
and message them by id. `close-nested` is the wrong tool here: it closes every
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
   replace, let finish, or close, named by title with rough size. If there are
   many, name only those needing a change and count the rest.
3. Gaps that must be closed before moving, if any.
4. One short sentence Albert can reply with to have it carried out.

## Related

- `wrap-up`: closes one session and writes its handoff.
- `close-nested`: closes a coordinator and every subsession.
- `handoff-writer`: writes or audits the handoff document.
- `close-old-session`: the backward-looking counterpart, for resuming a stale session.
