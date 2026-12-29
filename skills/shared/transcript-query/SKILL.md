---
name: transcript-query
description: Answer questions about past AI sessions from the shared topic-cut transcript store with ai-transcript-query. Use for ordinary historical searches, repeated-prompt questions, "look through transcripts", "what have we learned about X", "how often does Y happen", or any question whose evidence is in Albert's chat transcripts. Also use only when explicitly asked to recover or inspect local Codex transcript files. Never bulk-reads raw transcripts or pastes transcript text into GitHub.
---

# transcript-query

The transcript store is a read-only SQLite copy of every session, cut into
topic-labelled segments, published to Dropbox `ai/transcript-store/`. Plan:
[`plan_transcript-store.md`](../../../docs/archive/plan_transcript-store.md) (#2050).
For transcript skill consolidation, read the [cleanup plan STATUS](../../../plan_skill-dotfiles-cleanup.md).

## Steps

1. **Query the store first** with `ai-transcript-query`:
   - `--topic <slug> --repo <repo> --since YYYY-MM-DD --text "<words>"` prints
     matching segment subjects and capped text (`--limit N`, default 20).
   - `--stats` prints counts by topic and repo, and each machine's last session
     time in New York time, with its state: `CURRENT`, `IDLE` (upload healthy,
     nothing new), `UPLOAD-BROKEN` (report old, missing or with errors),
     `INGEST-LAG` (uploaded files not yet in the store), `ARCHIVE-ONLY` (no live
     uploader) or `UNKNOWN` (writer has not checked recently). Report only
     `UPLOAD-BROKEN`, `INGEST-LAG` and `UNKNOWN` as problems. `--stats` also
     displays any active counts from the daily private skill-bypass check.
2. **Raw transcripts only for drill-down, only through the pointer:**
   `--raw <segment id>` prints the raw file path in your own Dropbox archive
   and the turn range. Run `ai-task-gates start --class private-evidence`
   before opening it, and read only that range.
3. **ScaleDown only for what segments can't answer.** Use ScaleDown (never an
   LLM) on the few raw ranges you need; see `scaledown-compress`.
4. **Write new question labels back** through the inbox:
   `--add-labels <file.jsonl>` validates the file (one JSON object per line with
   exactly `question`, `src`, `prompt_version`, `fields`) and queues it; the
   daily writer applies it once.
5. **Never paste raw transcript or segment text into GitHub** (the repo is
   public). Post counts and conclusions only.

## When it fails

- "store not available locally": Dropbox has not synced `ai/transcript-store`;
  make that folder available offline in Dropbox, then re-run.
- `FALLBACK` in `--stats`: the newest version was still syncing; an older
  verified version answered. Re-run later for current data.

## Explicit local Codex recovery

Ordinary historical searches and repeated-prompt questions use the topic store
above. Search local Codex files only when explicitly asked to recover or inspect
them. Treat every file as private evidence; start the `private-evidence` task
gate before opening content. Start with the requested date or session when
possible, and report paths, counts, or conclusions without quoting transcript
text. Common local sources are `~/.codex/session_index.jsonl`,
`~/.codex/sessions/**/rollout-*.jsonl`, and
`~/.codex/archived_sessions/*.jsonl`; restored copies may be under
`codex_chats/<machine>/.../.codex/`. Limit inspection to the relevant source
and requested date instead of searching every home directory.

When an explicit request includes analysis, parse JSONL structurally and limit
the report to the requested counts or patterns. Filter injected global
instructions, environment context, aborted turns, and large pasted documents
before drawing conclusions. Never print passwords, tokens, private keys,
connection strings, or transcript excerpts. If credential-shaped material is
found, name only the file or path category; recommend local redaction and
1Password storage, and recommend rotation only when the value was published
off this computer. Do not copy local sessions into the frozen Git archive.

For a live local backup, use `claude-transcript-backup`; on hetz use
`transcript-to-dropbox`. For an explicitly requested reconciliation of the
frozen historical Git archive with Dropbox, use `transcript-dropbox-upload`.
That archive route is never the default for a backup request. Before copying
anything into a transcript checkout, run `ai-transcript-destination-check` on
that checkout and stop if it fails. Never add new sessions to the frozen Git
archive or copy transcript files into the public repository.
