---
name: claude-transcript-backup
description: Find local Claude Code and Codex session transcripts on this machine and back them up to Albert's private Dropbox folder `Dropbox\ai\chat_transcripts\<machine>`. Use for a normal backup request such as "back up transcripts to Dropbox", an explicitly requested live local backup such as "back up my Claude transcripts" or "upload my local Codex sessions to Dropbox", or when checking the current live backup. Do not use for reconciliation of the frozen historical Git archive.
---

# claude-transcript-backup

> **Owner rule (Albert, 2026-09-27): "use Dropbox going forward. put everything
> in the \ai\chat_transcripts folder right now and make that a rule going
> forward."**
>
> The destination is `<Dropbox root>\ai\chat_transcripts\<machine>\`, stored
> **uncompressed**. The private Git repository `u2giants/ai-devops-transcripts`
> is a frozen historical archive (last upload 2026-09-27); never add new
> transcripts to it, and never to the PUBLIC `ai-devops` repository.

## Now automatic; this skill is the manual fallback

Since popcre/ai-devops#2059 every active host copies its transcripts daily
with `bin/ai-transcript-upload` (Linux systemd user timer
`ai-transcript-upload.timer`) or `bin/ai-transcript-upload.ps1` (Windows
scheduled task `AiDevOps-TranscriptUpload`), into
`chat_transcripts/<live hostname>/`. hetz has no Dropbox, so edge-dev3's timer
pulls it over SSH into `chat_transcripts/hetz/root/` and
`chat_transcripts/hetz/ai/`. Each run writes one line to
`chat_transcripts/<host>/.upload-last.txt`; check that file first. Run this
skill by hand only when that line is stale or shows errors, or for a source
the uploader does not cover. To run the uploader now: `ai-transcript-upload`
(Windows: `ai-transcript-upload.ps1`); `--check` / `-Check` verifies the
schedule.

## Where transcripts live

- **Linux:** `~/.claude/projects/` (check BOTH `/root` and `/home/ai`),
  `~/.codex/sessions/`, `~/.codex/archived_sessions/`.
- **Windows:** `C:\Users\<user>\.claude\projects\`, `.codex\sessions\`,
  `.codex\archived_sessions\`, `.codex\session_index.jsonl` (these may be
  symlinks — follow them), plus `%APPDATA%\Claude\local-agent-mode-sessions\`
  when it holds transcripts.
- Scan the system drive only — never network/SMB drives.

## Procedure

1. Find the Dropbox root: `%LOCALAPPDATA%\Dropbox\info.json` (`personal.path`)
   on Windows, `~/.dropbox/info.json` on Linux. No Dropbox client on the
   machine → stop and tell Albert; do not substitute another destination.
2. Report the source transcript count and total size.
3. Mirror each source into `chat_transcripts/<machine>/` (machine = short
   hostname, e.g. `edge-dev`, `916`), with this layout:
   `claude/projects/`, `codex/sessions/`, `codex/archived_sessions/`,
   `codex/session_index.jsonl`. Copy additively (Windows: `robocopy /E`;
   Linux: `rsync -a`) — never mirror-delete, so sessions pruned locally stay
   in Dropbox.
4. Verify the `.jsonl` count in Dropbox is at least the source count.
5. Never share the `chat_transcripts` folder or create a Dropbox link to it —
   transcripts may contain live secrets.
