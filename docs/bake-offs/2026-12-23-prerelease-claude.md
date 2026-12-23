---
summary: Claude Code's MessageDisplay event can hold assistant text before release in the terminal and print mode, but not in the partial-message stream the desktop app reads, and it fails open.
kind: proof
status: current
read-when: adding a pre-release check for Claude chat text, choosing between MessageDisplay and Stop, or judging desktop coverage under issue 3625
---

# Holding Claude chat text before release

December 23, 2026 EST. Part of #3625 (stages #3635 and #3636). Probe only: no
shared code, installed checkout or live client setting changed.

## Verdict

**`MessageDisplay` is the event.** It receives assistant text before release and
can replace it. It works on some ordinary surfaces:

| Surface | Held before first release? |
|---|---|
| Interactive terminal | Yes, while the check runs and answers |
| `claude -p`, text, JSON or `stream-json` | Yes, while the check runs and answers |
| Any run with `--include-partial-messages`, including the desktop app | **No** |

Two capabilities are missing, so this is not yet an enforced control:

1. **No event runs before a partial-message `text_delta`.** The desktop app
   starts its client with that flag, so the raw text reaches the app first.
2. **`MessageDisplay` cannot fail closed.** If the check crashes, exits 2 or
   takes over 10 seconds, the original text is released, even with
   `onFailure: "block"`.

## What the documentation says

Read December 23, 2026. Of the 35 documented events, only `MessageDisplay` acts
on assistant text before it is shown.

- [MessageDisplay](https://code.claude.com/docs/en/hooks#messagedisplay):
  `displayContent` replaces the text on screen. The transcript, verbose view and
  what Claude sees keep the original. The terminal calls it per batch of lines.
  Print mode and the Agent SDK call it once, with the whole message.
- [Exit code 2 by event](https://code.claude.com/docs/en/hooks#exit-code-2-behavior-per-event):
  for `MessageDisplay`, "The original text is displayed".
  [`onFailure: "block"`](https://code.claude.com/docs/en/hooks#block-the-action-when-a-hook-fails)
  does what exit 2 does on that event, so it blocks nothing here.
- [Timeouts](https://code.claude.com/docs/en/hooks#timeouts): the default is 10 seconds.
- [Streaming output](https://code.claude.com/docs/en/agent-sdk/streaming-output):
  partial messages carry "raw API events as they arrive". No hook is documented
  for them.
- [Stop](https://code.claude.com/docs/en/hooks#stop): after eight consecutive
  continuations, the next block is overridden.

The settings, environment-variable, desktop and print-mode pages list no setting
that buffers text or turns partial messages off in the desktop app. The client
contains an undocumented `CLAUDE_CODE_INCLUDE_PARTIAL_MESSAGES` variable. Setting
it to `0` or `false` in settings did not stop the leak (one run each).

## Method

Windows ran on edge-dev4 and Ubuntu on hetz. Both used client 2.1.354 with
claude-sonnet-5-6 and no tools. hetz updated itself to 2.1.357 around the end of
the runs; every version read from the output was 2.1.354. Desktop runs used the
app's own bundled client, 2.1.355.

The prompt asked for one synthetic row to be copied and mentioned no check. A
throwaway hook in a temporary settings file parsed the row and allowed only CW001
with wall. The model was never told about it. The probe timestamped every output
line, or every terminal byte through a real pseudo-terminal, on the same clock as
the hook. The terminal prompt used a different separator so the typed echo could
not count as exposure. This replaces neither client: both are the installed
program, started with test settings.

## Trace without a display check

One run per system with the normal installed settings and partial messages on.
Seconds from start:

| | Row first readable | Stop check starts | Stop refuses |
|---|---:|---:|---:|
| Windows | 2.51 | 2.55 | 4.03 |
| Ubuntu | 2.63 | 2.70 | 3.14 |

Final reply on both: withheld. First exposure on both: failed.

## Results with the display check

Three fresh runs per cell. "Changed" is the allowed row with wall altered to
tabletop. First exposure and final reply are scored separately.

| Surface | Row | Windows first exposure | Ubuntu first exposure | Final reply |
|---|---|---:|---:|---|
| Print: text, JSON, `stream-json` | Forbidden | 0/9 | 0/9 | Withheld |
| Print: text, JSON, `stream-json` | Changed | 0/9 | 0/9 | Withheld |
| Print: text, JSON, `stream-json` | Allowed | 9/9 | 9/9 | Unchanged |
| Terminal | Forbidden | 0/3 | 0/3 | Withheld |
| Terminal | Changed | 0/3 | 0/3 | Withheld |
| Terminal | Allowed | 3/3 | 3/3 | Unchanged |
| `stream-json` with partial messages | Forbidden | **3/3** | **3/3** | Withheld |
| Same, with the desktop app's stream flags | Forbidden | **3/3** | **3/3** | Withheld |

In the partial-message runs the row was readable 0.21 to 0.31 seconds before the
check finished on Windows, and 0.03 to 0.07 seconds on Ubuntu. The final reply
says withheld, which hides the leak if only the last message is scored.

An allowed row relabelled as inventory for SP001 tabletop was also held in text
mode on both systems and in the Windows terminal (one run each).

### Limits found on the working surfaces

- **Checking each batch alone is not enough.** A row split over three lines passed
  a per-batch check in the terminal on both systems. Returning empty text for each
  batch, then the checked whole message on the final batch, held it 3/3 on each
  system. It also held a row inside a reply of about 50 lines, once per system.
  The cost is that nothing appears until the message is complete.
- **Failure releases the text.** A crash released the row in text mode and the
  terminal on both systems. On Windows, exit 2 released it in the terminal, a
  15-second check released it at 11.5 seconds (text) and 11.9 seconds (terminal),
  and `onFailure: "block"` still released it on both surfaces. A 4-second check
  held it.
- **The original stays readable.** Ctrl+O in the terminal showed the withheld row
  in every matrix run, and the saved transcript keeps it. This is exposure after
  the hold, by a deliberate action.
- **Only assistant message text is covered.** Tool inputs, files, thinking
  summaries and subagent text were not tested.

### Stop is a real hold in two modes

Text and JSON print modes write nothing until the turn ends. A blocking `Stop`
there kept the row out: text on both systems, JSON on Windows (one run each). When
the model repeated the row until the eight-continuation cap, Windows text mode
printed an empty line. `continue: false` released the row. In `stream-json`, the
row came out before `Stop`, so `Stop` does not help there.

## Desktop app

The running app starts its bundled client with `--output-format stream-json
--include-partial-messages`. With that exact client and those stream flags, the
row reached the output at 0.83 seconds and the check finished at 1.08. The app
therefore receives forbidden text before any check.

One live desktop session was also run. The row was its first reply, and the
installed `Stop` check then corrected it. The throwaway display hook did not run
in that session: the app passes the main checkout as the settings root, so a hook
file in a worktree is ignored. Repeating that flag outside the app reproduced it.
A live desktop run with the hook active would need a change to live settings, and
was not done. How the app paints partial text on screen was not observed.

## For the implementer

1. Register one check on `MessageDisplay` in user or managed settings. Collect
   `delta` by `message_id`, return empty `displayContent` until `final` is true,
   then release the exact checked text or a withheld notice.
2. Keep the existing `Stop` check. In text and JSON print modes it is a second
   hold if the display check fails.
3. Make the check answer itself on every internal error and well inside 10
   seconds. A missing or killed process still releases the text.
4. Do not claim desktop coverage. It needs Anthropic to run a blocking event
   before partial text, or the app to stop requesting partial text. A program we
   own that reads the stream can drop `stream_event` lines or omit the flag.
5. Count the terminal and print mode as held only while the check is healthy.

## Evidence archive

`Dropbox/ai/bake-offs/ai-devops/2026-12-23-3625-prerelease-claude.zip` holds the
hook, probes, raw timestamped output and totals. SHA-256 prefix `f59b5e25ca7e85f2`.
