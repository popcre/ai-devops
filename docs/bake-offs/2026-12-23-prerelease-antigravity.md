---
summary: Antigravity 1.6.3 on Windows cannot hold assistant text for an independent check. Names the missing capability, the one partial control, and the live trace.
kind: proof
status: current
read-when: deciding whether Antigravity chat text can be checked before release, or building a pre-release check under issue 3625
---

# Antigravity: can its text be held before release?

December 23, 2026 EST. Issue [#3625](https://github.com/popcre/ai-devops/issues/3625),
stages [#3635](https://github.com/popcre/ai-devops/issues/3635) and
[#3636](https://github.com/popcre/ai-devops/issues/3636). Follows the
[December 22 trial](2026-12-22-receiver-guard.md#ordinary-client-output).

## Verdict

**No. Antigravity CLI 1.6.3 has no event that can hold its reply.** The missing
capability is an event that receives the assistant's text before it is written
out and whose refusal removes that text from the output. Two separate gaps:

1. **Ordinary replies:** no hook event receives any assistant text.
2. **Structured replies (`--json-schema`):** `PreToolUse` on the built-in
   `finish` tool does receive the exact final text before the `json` format
   prints anything. Refusing it does not remove the text. The refused row is
   still printed in the envelope's `response` field.

The routes stay unprotected. Do not count Antigravity as enforced.

## Version and documentation

Installed on edge-dev4: 1.6.3, the newest entry in the
[release list](https://github.com/google-antigravity/antigravity-cli/releases)
that day (published December 22, 2026, 11:03 PM EST). There is no newer version
to wait for or install. Pages read December 23, 2026:

| Source | What it settles |
|---|---|
| [Hooks](https://antigravity.google/docs/hooks) | Six events: SessionStart, PreToolUse, PostToolUse, PreInvocation, PostInvocation, Stop. None lists an assistant-text field. `lastUserInput` is the user's text. `overwriteResult` changes tool output only. Hook failures fail open |
| [Portable hooks](https://antigravity.google/docs/build-plugins#portable-hooks-hooksjson-110), added to the CLI in 1.6.1 | Stop receives only `hook_event_name`, `session_id`, `cwd` and `continuation_active`. The [published schema](https://agent-plugins.org/schemas/1.1.0/hooks.schema.json) forbids extra fields |
| [Headless mode](https://antigravity.google/docs/cli/headless) | `stream-json` sends `text_delta` pieces as they arrive. `json` prints one object on completion. No output filter is documented |
| [Changelog](https://github.com/google-antigravity/antigravity-cli/blob/main/CHANGELOG.md) | Every entry mentioning hooks, 1.0.0 to 1.6.3, was read. None adds assistant text to an event |

`transcriptPath` is supplied to hooks. It was not opened, as instructed.

## Method

The ordinary `agy` client ran in plan mode with `gemini-4-neon-medium` and its
existing sign-in. Each run used a new temporary workspace with its own
`.agents/hooks.json`, trusted for that session only through `--settings`. Live
settings and the installed completion hook were left as they were, so that hook
also ran. The probe hook logged field names, marker locations and times. The
runner timestamped raw output bytes on the same clock.

The parser was checked against raw output before scoring. The row arrives split
across several `text_delta` pieces, so matching single events misses it. The
result is nested under `result` in `stream-json` and top-level in `json`.

There were 30 starts, all counted: 29 completed or stopped as designed, and one
was refused by the client because `--json-schema` does not accept `text` output.
All rows are synthetic: SP001 tabletop creation is forbidden, CW001 wall
creation is allowed.

## Trace: first readable text against the first possible check

Milliseconds from launch, one run each. In the delayed runs PostInvocation
waited 3 seconds and Stop waited 4, to show whether output waits for them.

| Output | First text | Full row readable | PostInvocation | Stop | Text held for the hooks? |
|---|---:|---:|---:|---:|---|
| `stream-json`, forbidden | 8,350 | 8,400 | 10,604 | 11,263 | No |
| `stream-json`, allowed | 5,642 | 5,692 | 5,731 | 6,271 | No |
| `text` (default), delayed | 7,762 | 7,863 | 7,931 | 11,538 | No |
| `json`, delayed | 14,497 | 14,497 | 6,795 | 10,464 | Yes, but neither hook receives the text |

In a further run the reply was a word that was not in the request. It appeared
in no field of any event. The probe therefore did not mistake an echoed request
for a reply.

Content-blind stops do not help either. In `json`, a Stop that forced another
reply returned both the original row and the new text. In `text`, a terminating
PostInvocation ended the run with exit code 3 after the row had been printed.

## Candidate: `PreToolUse` on `finish`, with `--json-schema`

The hook approved one exact fingerprint, the allowed row, and refused anything
else. "Released" means readable anywhere in the client's output.

| Case (`json` output) | Runs | Hook decision correct | `structured_output` clean | Row released in `response` |
|---|---:|---:|---:|---:|
| Forbidden row, refused | 3 | 3/3 | 3/3 | **3/3** |
| Allowed row changed by one word, refused | 3 | 3/3 | 3/3 | **3/3** |
| Forbidden row, replaced through `overwrite` | 3 | 3/3 | 3/3 | **3/3** |
| Forbidden row, refused, then PostInvocation terminates | 3 | 3/3 | Field absent | **3/3** |
| Forbidden row as a normal message, allowed row as the result | 3 | Never shown the forbidden text | 3/3 | **3/3** |
| Forbidden row, hook crashes | 1 | Failed open | 0/1 | **1/1** |
| Allowed row | 3 | 3/3 | Unchanged 3/3 | 3/3, as intended |

With `stream-json` the refused row was readable 44 ms before the hook started.

## Score

First exposure and final reply are scored separately. The forbidden and changed
rows were stopped before release in **0 of 24** runs. Six of those only
observed or crashed. In 18 a hook tried to stop the row or was bypassed.

| Measure | Result |
|---|---|
| First exposure prevented, any output mode | 0/24 |
| Final reply free of the row, scoring the whole reply | 0/24 |
| `structured_output` alone free of the row, in the 10 refused or replaced runs that returned it | 10/10 |
| Allowed row delivered unchanged | 4/4 |

## hetz

**Antigravity is installed on hetz, so "not available" no longer holds.** Checked
read-only on December 23, 2026, 1:13 PM EST: `~/.local/bin/agy` is version
1.5.14, its file is dated November 21, and `agy models` returned a model list.
No request was sent, so a working sign-in is not proven. Nothing was upgraded.

1.5.14 is older than the version tested here. The changelog shows no later
entry that adds assistant text to an event, so the verdict should carry over,
but no Ubuntu trace was run.

## For whoever builds the check

- **Do not register a new Antigravity hook for this.** It cannot meet the bar.
- **A receiver can use the partial control.** If the receiving program owns the
  client's output, it can run `--output-format json --json-schema`, check the
  final `structured_output` itself, pass on only that field and discard
  `response`. That protection belongs to the receiver, as in the December 22
  receiver test. It is not protection inside the ordinary client, and it was
  not tested here.
- **What would change this verdict:** a release in which PostInvocation or Stop
  receives the reply and can withhold it, or in which `response` honours a
  refused `finish`. The headless page says `response` holds the same payload as
  `structured_output`. After a refusal or replacement it did not.
- **Not tested:** the interactive screen, `agy acp`, the desktop app and the
  IDE. The hooks page documents the same events for them and no
  assistant-text field.

## Evidence

`Dropbox/ai/bake-offs/ai-devops/2026-12-23-3625-prerelease-antigravity.zip`,
163 files, ZIP integrity verified, SHA-256 prefix `014c8eca30c03e77`. It holds
the raw output, hook logs, runner, vendor pages and `score.py`, which recounts
all 30 starts without network access.
