---
summary: Explains that session transcripts live in the private transcripts repo and Dropbox, how to fetch them, and the rule never to commit them here.
kind: living
status: current
read-when: Locating, backing up or fetching session transcripts
---

# Session transcripts live in a PRIVATE repo

Claude Code / Codex session transcripts are **not** in the current public tree.
They were moved to the private repository on 2026-07-17. Historical public Git
objects still exist pending the coordinated rewrite in
`plan_full-strategy-remediation.md`; do not claim the purge is complete until a
fresh unauthenticated clone proves it.

**`u2giants/ai-devops-transcripts`** — mounted here as the `transcripts/` submodule.

Transcript store question labels are pointers, not proof. Before relying on a label or stored summary that says Albert ruled something, confirm it in Albert's own typed words in the chat: of 24 'decision by Albert' labels checked in December 2026, 6 were wrong or unsupported. Labelling was a one-time run covering sections present on 2026-12-29, so a missing label means unknown, not no.

Evidence: docs/archive/plan_transcript-store.md

<!-- kb-decision {"id":"ai-devops.transcript-store-labels-how-far-to-trust-transcript-store-labels","kind":"incident","scope":"transcript-store-labels","authority":"application","date":"2026-12-30","status":"settled","source":"docs/transcripts.md#session-transcripts-live-in-a-private-repo","terms":["question_labels","transcript store","owner-ruling label"],"bindings":[],"includes":["Transcript store question labels are pointers, not proof. Before relying on a label or stored summary that says Albert ruled something, confirm it in Albert's own typed words in the chat: of 24 'decision by Albert' labels checked in December 2026, 6 were wrong or unsupported. Labelling was a one-time run covering sections present on 2026-12-29, so a missing label means unknown, not no."],"excludes":[],"exception_to":[],"supersedes":[]} -->

## Get the transcripts locally (optional, ~1 GB)
```
git submodule update --init transcripts
```
Skip it and the rest of ai-devops works normally — the submodule is opt-in.

## Backing up new transcripts
Since 2026-09-27 new transcripts go to Albert's private Dropbox folder
`ai\chat_transcripts\<machine>\`, uncompressed (see the
`claude-transcript-backup` and `transcript-to-dropbox` skills; the
latter carries the 2026-10-29 owner ruling for hetz). The private repository
is a frozen historical archive — no new transcripts are added to it. Never
put transcripts into ai-devops.
`.gitignore` blocks `/claude_chats/` and `/codex_chats/` here on purpose.
`ai-transcript-destination-check` guards only the frozen historical Git
archive; active transcript skills target Dropbox `ai\chat_transcripts\<machine>\`
only.

## Why
Every credential that appeared in any transcript while this repo was public
(2026-07-05 → 2026-07-17) must be treated as compromised. See the security
purge commit and the rotation tracking.
