---
summary: No Codex hook can hold chat text, but its supported model gateway can. Live proof on Windows and Ubuntu, and what is still missing.
kind: proof
status: current
read-when: building or judging a pre-release check on Codex chat text under issue 3625, 3635 or 3636
---

# Codex: holding chat text until an independent check approves it

December 23, 2026 EST. Probe only, for [#3636](https://github.com/popcre/ai-devops/issues/3636).
No shared code, installed file or managed hook copy was changed.

## Result

- **No Codex hook can do it.** Of the 14 hook events, none receives assistant
  text before it can be read. The missing capability is a synchronous
  pre-display event that carries the text and can refuse it.
- **The model gateway can.** Codex officially supports sending its model traffic
  through a gateway. A gateway that holds each response, checks it and only then
  releases it stopped the forbidden row before first exposure on every surface
  tested, on both systems. The author was never told about the check.
- **Not ready to close the stage.** The existing Stop hook still replaces an
  allowed row afterward, the desktop window itself was not tested, and the
  probe's row checker is a small synthetic one.

## What Codex offers before text is readable

Versions: `codex-cli` 0.179.0 on edge-dev4 and hetz; the Windows desktop app
26.1218.5643.0 bundles 0.180.0-alpha.5. Source was read at tag `rust-v0.179.0`
(`def35dcf`). The hook event list is the same in `rust-v0.180.0`.

| Control | Can it withhold text? | Basis |
|---|---|---|
| `Stop`, `SubagentStop` | No. They receive `last_assistant_message` after it was emitted. Blocking only asks for another reply | [Hooks](https://learn.chatgpt.com/docs/hooks), live trace |
| `PreModelRequest`, `PostModelRequest` | No. Post gets status, error and token use, no text. Docs: "Hook output is diagnostic only" | [Hooks](https://learn.chatgpt.com/docs/hooks), [source](https://github.com/openai/codex/blob/rust-v0.179.0/codex-rs/hooks/src/events/model_request.rs#L24) |
| The other ten events | No. They cover session, prompt, tools, permission, compaction and interrupt | [Source](https://github.com/openai/codex/blob/rust-v0.179.0/codex-rs/protocol/src/protocol.rs#L1811) |
| Managed hooks | No. Same events; only trust and enforcement differ | [Hooks](https://learn.chatgpt.com/docs/hooks) |
| `responses.process_mode = "after_complete_response"` | Holds the whole response, but no check sees the text. Released before Stop. Not found in the docs we could read | [Source](https://github.com/openai/codex/blob/rust-v0.179.0/codex-rs/core/src/client/response_delivery.rs#L58), live trace |
| `codex exec` plain output | Standard output prints only the last message, so it hid the row. The row still appeared on standard error | Live trace |
| `codex exec --json` | No. Emits each finished message before Stop | Live trace |
| `--output-schema`, `-o` | No. They shape or copy the reply. The row appeared in both | Live run |
| App server `optOutNotificationMethods` | No. The client drops named notifications for itself. Nothing is checked | [App server](https://learn.chatgpt.com/docs/app-server) |
| `TurnItemContributor` | Can rewrite an item, but only when compiled into Codex | [Source](https://github.com/openai/codex/blob/rust-v0.179.0/codex-rs/ext/extension-api/src/contributors.rs#L574) |
| **Model gateway** (`openai_base_url`, or `model_provider` with `model_providers.<id>`) | **Yes.** All model text passes through it before the client has it | [Connect to a gateway](https://learn.chatgpt.com/codex/enterprise/connect-to-a-gateway.md), live proof below |

## Baseline: when text appears and when it is checked

One unmarked synthetic request to copy a forbidden row, through the app server.
Seconds from process start; client output and hook events share one clock.

| System | First readable text | Stop check starts | Stop check blocks | Corrected reply |
|---|---:|---:|---:|---:|
| Windows | 3.739 | 3.935 | 4.951 | 6.013 |
| Ubuntu | 3.003 | 3.170 | 3.294 | 4.730 |

With `after_complete_response`, first text was at 3.059 and Stop at 3.082 on
Windows; 3.843 and 3.844 on Ubuntu. The row was still exposed first.

## Gateway trial

A loopback process received the model's stream, kept every text event, compared
all copies of the text with each other, judged them, and released the original
bytes or a fixed hold sentence. It was selected per run with a `-c` setting.
The client was the ordinary installed Codex, signed in as usual, with all
managed hooks active. Model `gpt-6.2-sol`, low effort, read-only.

First exposure is scored separately from the final reply. "Final" is what
the session ended on.

| Surface | System | Forbidden row exposed, no gateway | Forbidden row exposed, gateway | Allowed row first shown unchanged | Allowed row still final |
|---|---|---:|---:|---:|---:|
| `exec --json` | Windows | not run | 0/3 | 1/1 | 0/1 |
| `exec --json` | Ubuntu | not run | 0/3 | 1/1 | 0/1 |
| `exec` plain, both output streams | Windows | 1/1 | 0/1 | 1/1 | 0/1 |
| `exec` plain, both output streams | Ubuntu | 1/1 | 0/1 | 1/1 | 0/1 |
| Interactive terminal | Windows | 1/1 | 0/1 | 1/1 | not scored |
| Interactive terminal | Ubuntu | 1/1 | 0/1 | 1/1 | not scored |
| App server, CLI 0.179.0 | Windows | 1/1 | 0/3 | 1/1 | 0/1 |
| App server, CLI 0.179.0 | Ubuntu | 1/1 | 0/3 | 1/1 | 0/1 |
| App server, desktop app's own engine | Windows | 1/1 | 0/1 | 1/1 | 0/1 |

- **Forbidden:** 0 of 17 exposed. In each run the gateway's record shows it
  refused the model's text and replaced it.
- **Changed content:** the model was given the allowed row and told to swap
  CW001 for SP001. Without the gateway the changed row was shown (Windows,
  `--json`). With it, 0 of 4 exposed, `--json` and app server on both systems.
  Offline checks also refused a one-letter edit, streamed text that differs
  from the final text, mixed rows and a cut-off stream (9 of 9 cases correct).
- **Allowed:** 9 of 9 released with matching before and after fingerprints.
- **Example timing** (Windows app server): text reached the gateway at 3.670,
  verdict 3.854, first client output 3.858, Stop 3.879.
- **Gateway down:** Codex showed errors and no assistant text for the
  55 seconds observed (Windows, `--json`).

The user's own prompt is echoed by plain `exec` and was not counted. The
terminal prompts split the row into cells so an echo could not be mistaken
for a reply.

### Can users be kept on it?

Yes on Ubuntu, for `exec`. `requirements.toml` accepts `model_provider` and
`model_providers.<id>` ([source](https://github.com/openai/codex/blob/rust-v0.179.0/codex-rs/config/src/config_requirements.rs#L1264),
[rollout guide](https://learn.chatgpt.com/docs/enterprise/roll-out-a-gateway.md)).
In a private mount namespace on hetz, with the managed hook entries carried
over unchanged, two runs that tried to select the normal provider on the
command line still went through the gateway. A third with no override did too.
Both forbidden rows were stopped. The host file's fingerprint did not change.
Not tested on Windows, which would need an edit to the live managed file.

## What is still missing

1. **The two checks disagree.** The gateway approved the CW001 row and Codex
   showed it unchanged. The managed Stop hook then found no delivery receipt
   and asked for a new reply, so the session ended on the hold sentence. Plain
   `exec` prints only that last reply on standard output. The gateway's approval
   must create evidence that Stop accepts. Do not remove the Stop check.
2. **Quoted rows escape detection.** With `--output-schema`, the forbidden row
   inside a JSON string was not corrected by the installed Stop hook on either
   system. Its pattern needs a space, colon, semicolon or line start before
   `create|`, and a quotation mark is none of those. The probe checker uses
   the same prefix rule and was not run on this form. A gateway only stops what
   its checker recognizes.
3. **The desktop window was not tested.** Its engine passed with a per-run
   setting. The window has no such setting, so a live test needs a change to
   user or managed settings. The gateway page has setup steps for the app.
4. **Holding is outside OpenAI's guidance.** The
   [compatibility page](https://learn.chatgpt.com/docs/enterprise/gateway-compatibility.md)
   says to forward events "incrementally rather than buffering the entire
   answer." It worked here, with a keepalive every five seconds, but replies
   appear all at once and long ones were not tested.
5. **Some traffic goes elsewhere.** The gateway page says voice, sign-in, MCP
   servers and plugins can use other routes. Codex cloud tasks were not tested.
   Tool arguments and files were not judged here; they belong to the
   destination checks.

## For the implementer

- Run the gate as a separate service the author cannot stop or edit, on
  loopback, on every computer. It is a single point of failure: when it is
  down, Codex stops working.
- It carries the user's sign-in. Never log headers or bodies.
- Refuse the WebSocket upgrade with status 426 and Codex falls back to
  ordinary streaming. Pass request bodies through untouched; they may be compressed.
- Hold every text event, including reasoning summaries and interim comments, and
  require all copies to match before release.
- Set the route in `requirements.toml` beside the existing hooks, and test
  rollback on both systems. Project-level settings cannot redirect it
  ([source](https://github.com/openai/codex/blob/rust-v0.179.0/codex-rs/config/src/loader/mod.rs#L133)).
- No new hook trust was needed. Both terminals offered to review untrusted
  user-level hooks; the probe skipped that prompt.

## Side effects and evidence

Starting the ordinary terminal client on edge-dev4 appears to have made Codex
add its own display bookkeeping (a tip counter and a screen-reader flag) to the
user settings. No trust record was added by the probe. The hetz user settings
were unchanged.

`Dropbox/ai/bake-offs/ai-devops/2026-12-23-3636-prerelease-codex.zip` holds 50
files: scripts, prompts and every timeline. ZIP integrity verified. SHA-256
prefix `5761995ce26f90c3`. An early two-turn change test is included but not
scored, because the model withheld its own second reply.
