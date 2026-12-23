---
name: tidy-nested
description: "Claude, Codex, ZCode and MiMo. While a coordinator keeps working, clear away only the nested subsessions that are completely done: run `wrap-up` in each, keep its handoff for the coordinator's own later one, put \"closed.\" at the front of its name, and archive it. Unfinished subsessions are never touched. Use for \"tidy nested\", \"tidy up the subsessions\", \"close the finished subsessions\", \"archive the subsessions that are done\", or \"clear the dead side chats\". Closing the whole tree, coordinator included, is `close-nested`; closing one session is `wrap-up`."
---

# tidy-nested

Some subsessions are done and only add clutter and use memory; the others are
still working. This clears the done ones and goes straight back to coordinating.

The coordinator does not wrap up, takes no scope freeze, and writes no handoff
now. Invoking this skill is Albert's agreement to rename and archive the
subsessions that pass step 1, and no others.

## Step 1 — sort the subsessions

List this session's own linked subsessions (Claude desktop:
`mcp__ccd_session_mgmt__list_sessions` with `{"linked": true}`). Consider only
ones this session started, directly or through a child; never the session that
started this one, a sibling, or an unrelated chat.

A subsession is **done** only when all of these are true:

- its whole brief is delivered, checked against the real result (merged PR,
  live proof, or the answer it was asked for), not just its own report;
- it is idle: not working, no background work, no open PR of its own;
- it is not waiting for an answer from Albert or anyone else;
- no subsession of its own is unfinished (tidy finished ones first);
- the coordinator has no follow-up to send it.

Anything else, including any doubt, is **not done**: send it nothing, rename
nothing, and name the reason in the report. Skip pinned sessions and ones
already named "closed." and archived.

A cloud session never reports back: judge it from its pushed branch and PR.

## Step 2 — wrap up each done one (in parallel)

Send each one this message (Claude desktop: `SendMessage`, `to` = its
`local_…` id):

```text
Your task is finished. Run the wrap-up skill on this session now and start
nothing new. Then reply with ONLY this block:

TIDY-NESTED REPORT
session: <local_ id + title>
result: <one line>
PRs: <URLs + merged yes/no, or none>
handoff file: <GitHub URL, or none because nothing is unfinished>
leftovers (one per line): <goal | next action | done-when | issue/PR URL, or none>
workspace: <branch and worktree landed|preserved|removed; unsaved or
  Git-ignored files worth keeping, or none>
waiting on anyone: <who and what, or no>
```

Do not poll; carry on coordinating the unfinished subsessions until each
report arrives. If a wrap-up makes no progress for 30 minutes, leave that
session open and report it.

## Step 3 — keep its handoff

Before renaming or archiving, add the report to the coordinator's **tidy
ledger**: one entry per subsession with its title, session link, result,
PRs, handoff URL or none, leftovers and status (initially **open**).

- Keep the ledger as one comment on the coordinator's existing GitHub issue,
  edited in place, so it survives compaction. Public repository: no private
  details. With no issue, use `tidy-ledger.md` in the coordinator's scratch folder and
  repeat its path in the report.
- Leftovers are now the coordinator's open work.
- Never edit or copy the subsession's `HANDOFF.d/` file; link to it.
- When the coordinator later runs `wrap-up` or `close-nested`, it merges every
  ledger entry into its own handoff.

## Step 4 — check, rename, archive

Take one subsession at a time. Archiving can remove its worktree, and files Git
ignores go for good, so confirm first:

- every PR it named is merged (`bin/ai-gh pr view`);
- any reported handoff URL opens. Accept `none` only when nothing is unfinished;
- its worktree has no uncommitted or unpushed work, and no ignored file the
  report says to keep. Preserve what is needed first;
- it is idle again and waiting on nobody;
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

Use the client's own list, message, rename and archive tools. Where one is
missing, do the other steps and say which could not be done; never edit a
client's session files or database to imitate it. A subagent whose result has
come back has no chat to close: just record its result in the ledger.

## Report

In Albert's style rules: which subsessions were closed, which stay open and
why, and any leftovers the coordinator took over. Then continue coordinating.
