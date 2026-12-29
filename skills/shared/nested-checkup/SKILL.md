---
name: nested-checkup
description: "Claude, Codex, ZCode and MiMo. While a coordinator keeps working, check every nested subsession it started and act on each: close and archive the finished ones, answer the ones that need something, wrap up the worn-out ones and continue their work in a new subsession, and leave the healthy ones alone. Use for \"nested checkup\", \"check on the subsessions\", \"do any subsessions need anything\", \"replace the worn-out subsessions\", \"tidy nested\", \"close the finished subsessions\", or \"clear the dead side chats\". An opinion without action is `fresh-session`; closing the whole tree, coordinator included, is `close-nested`; closing one session is `wrap-up`."
---

# nested-checkup

Checks each nested subsession, does the one thing it needs, and goes straight
back to coordinating.

The coordinator does not wrap up, takes no scope freeze, and writes no handoff
now. Invoking this skill is Albert's agreement to close finished subsessions
and replace worn-out ones as sorted in step 1, and to no other closures.
A request naming only one action, such as "close the finished subsessions" or
"clear the dead side chats", authorizes only that one: do it, and just report
what the others need.

## Step 1: check and sort them yourself

**Never ask a subsession how it is doing.** Asking interrupts good work, and a
worn-out session judges itself poorly. Look instead.

List this session's own linked subsessions (Claude desktop:
`mcp__ccd_session_mgmt__list_sessions` with `{"linked": true}`). Consider only
ones this session started, directly or through a child; never the session that
started this one, a sibling, or an unrelated chat. Skip pinned sessions and
ones already archived. Read the tidy ledger (step 4) first: a session whose
entry already names a replacement is never replaced again; only retry step 6.

Read each one's state, recent turns, PR and issue. Judge its condition with the
measuring method, wear signs and readings in `fresh-session` step 1. A full
context window alone is never "worn"; repeated mistakes, forgotten decisions or
lost track of the work are. A cloud session never reports back: judge it from
its pushed branch and PR.

Put each in the **first** group that fits:

| Group | When | Do |
|---|---|---|
| **Finished** | Passes every test below | Step 2, then close it |
| **Worn out, work left** | Clear or repeated wear signs, and substantial work remains | Step 2, then replace it |
| **Needs something** | Waiting for an answer, a decision, a shared resource or another task's result; blocked; or no progress for 30 minutes | Step 3 |
| **Working fine** | Everything else, including unknown condition, and worn but one small step from done | Leave it alone: send nothing, rename nothing |

**Finished** only when all of these are true; any doubt means not finished:

- its whole brief is delivered, checked against the real result (merged PR,
  live proof, or the answer it was asked for), not just its own report;
- it is idle: not working, no background work, no open PR of its own;
- it is not waiting for an answer from Albert or anyone else;
- no subsession of its own is unfinished (close finished ones first);
- the coordinator has no follow-up to send it.

## Step 2: wrap up the finished and worn-out ones (in parallel)

Send each one this message (Claude desktop: `SendMessage`, `to` = its
`local_…` id). Never force-stop one that is making progress; it reads the
message at its next stopping point.

```text
Run the wrap-up skill on this session now. Finish only what is in flight and
start nothing new. If work remains, your handoff must let a new session
continue it cold. Leave any subsessions you started running, and list each one
under "own subsessions". Then reply with ONLY this block:

NESTED-CHECKUP REPORT
session: <local_ id + title>
result: <one line>
PRs: <URLs + merged yes/no, or none>
handoff file: <GitHub URL, or none because nothing is unfinished>
leftovers (one per line): <goal | next action | done-when | issue/PR URL |
  branch to resume from, or "fresh from main">, or none
workspace: <branch and worktree landed|preserved|removed; unsaved or
  Git-ignored files worth keeping, or none>
own subsessions: <local_ id, task, branch and PR of each still open, or none>
waiting on anyone: <who and what, or no>
```

Do not poll; do step 3 and carry on coordinating until each report arrives. If
a wrap-up makes no progress for 30 minutes, leave that session open and report
it.

## Step 3: give the others what they need

Send one short message with the answer, never a request for status.

- **A question or decision:** answer it when the answer is on record or within
  existing authority. Only a business-meaning question goes to Albert, by his
  usual question route. Tell the subsession what it can do meanwhile.
- **Another task's result or a shared resource:** send it when ready; otherwise
  name who holds it and see that it is moving.
- **No progress for 30 minutes:** find the cause from its recent turns, PR and
  checks, then send the specific next step.
- **A permission prompt:** never approve it on Albert's behalf. Report it.

## Step 4: keep the tidy ledger current

The coordinator is the **only writer** of the **tidy ledger**. Add a row **when
you start each child** — never wait until tidy time — so every assignment
survives compaction. Update the row whenever a child sends a finished, blocked,
or need-something message, and before starting a replacement, renaming, or
archiving.

Each row records: **session** (title and session link), **owner**, **task**,
**branch**, **PR**, **state** (initially **open**), **next action**, and
**handoff** (URL or `none`), plus any result, leftovers, child's own open
subsessions, and replacement session.

- Keep the ledger as one comment on the coordinator's existing GitHub issue,
  edited in place, so it survives compaction. The ledger comment is public:
  no private details. With no issue, use `tidy-ledger.md` in the coordinator's
  scratch folder and repeat its path in the report.
- Leftovers are the coordinator's open work until a replacement takes them.
- Never edit or copy the subsession's `HANDOFF.d/` file; link to it.
- When the coordinator later runs `wrap-up` or `close-nested`, it merges every
  ledger entry into its own handoff.

## Step 5: start a child or replacement

Start one replacement per worn-out session only after its report arrived, its
handoff URL opens, its work is pushed and it is idle. Two sessions never write
the same files at once.

Start each child or replacement as a nested subsession of this coordinator
(Claude desktop: `mcp__ccd_session__start_session`, initiation `user_asked`,
context `fresh`, its own worktree). If the app refuses the start, propose it as
a card and report that it waits for a click. Add its ledger row (step 4) as
soon as it starts.

**Every child's brief must include these messaging rules:**
- Message the coordinator only when finished, blocked, or needing a decision
  or a shared resource — these messages are required, because an idle
  coordinator is woken by nothing else.
- Put everything in the one finish message: result, pull requests, leftovers
  and what comes next.
- Keep routine progress in your own pull request or issue, never in a message;
  send no acknowledgements, thanks or FYI notes.

For a replacement, the brief also contains:

- the handoff URL, to be read in full first, and the remaining goal, next
  action and done-when;
- the pushed branch to resume from and the open PR to continue, if any. The
  old worktree still holds that branch, so never check it out: start a new
  local branch at `origin/<old branch>` and push with
  `git push origin HEAD:<old branch>`, which updates the same PR;
- any unanswered question the old session was waiting on;
- each of the old session's own subsessions still open: message it by id, have
  it report to the new session from then on, and still check on it directly,
  because its finish notices keep going to the old one.

Record the replacement session in the ledger entry. Close the old one only once
the replacement is running and has read the handoff.

**Replacing a worn coordinator:** do so only when worn, between waves of work.
Keep healthy children running, tell each the successor's address, and close the
old coordinator only after the successor confirms it has accepted them — see
`fresh-session` step 3 ("Keeping children when the coordinator is replaced")
for the exact handoff procedure.

## Step 6: check, rename, archive

For finished and replaced sessions, one at a time. Archiving can remove its
worktree, and files Git ignores go for good, so confirm first:

- **finished:** every PR it named is merged (`bin/ai-gh pr view`);
  **replaced:** every open PR and unmerged branch is pushed and named in the
  replacement's brief;
- any reported handoff URL opens. Accept `none` only when nothing is unfinished;
- its worktree has no uncommitted or unpushed work, and no ignored file the
  report says to keep. Preserve what is needed first;
- it is idle again and waiting on nobody, except for a question the
  replacement now carries;
- its ledger entry is saved.

If any check fails, leave it open under its old name and report why. Otherwise:

1. Rename it to `closed. <its current title>`
   (`mcp__ccd_session_mgmt__set_session_title`). Read the title fresh, and
   never add the prefix twice.
2. Archive it (`mcp__ccd_session_mgmt__archive_session`). Never delete: an
   archived session can be reopened. If the app refuses, keep the new name,
   leave it open, and report the reason; do not work around it.

Update the same ledger entry with the outcome. Mark it **archived** only
after confirmed success. Otherwise keep it **open** and record why, even
if the title now starts with `closed.`.

## Other clients

Use the client's own list, message, start, rename and archive tools. Where one
is missing, do the other steps and say which could not be done; never edit a
client's session files or database to imitate it. With no tool to start a
session, print the replacement's brief for Albert to paste. A subagent whose
result has come back has no chat to close: just record its result in the ledger.

## Report

In Albert's style rules: which were closed, which were replaced and by what,
what was answered, and anything still stuck and why; count the healthy ones.
If the coordinator itself shows wear, say so and suggest `fresh-session`; do
not act on it here. Then continue coordinating.
