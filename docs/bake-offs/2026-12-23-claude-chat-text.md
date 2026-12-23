---
summary: The check that hides Claude chat text until the whole message is judged, its live results on Windows and Ubuntu, and the cases where the original text still gets out.
kind: proof
status: current
read-when: relying on, installing or changing the Claude chat text check, or deciding whether a Claude surface holds text before release under issue 3625
---

# Claude chat text checked before display

December 23, 2026 EST. Claude Code with claude-sonnet-5-6, public synthetic
rows. In the terminal and print mode, no forbidden text was shown in any run and
every ordinary reply arrived. **It fails open and does not cover the desktop
app.** It builds on the [trace of what Claude exposes](2026-12-23-prerelease-claude.md).

## How it works

`ai-install-knowledge-hook` registers one `MessageDisplay` entry for Claude. Claude
sends a reply in batches, about ten a second. `bin/ai-completion-check-hook --display`
saves each earlier batch by message and shows nothing. On the last batch
`tools/repo_knowledge/display.py` puts them in order, judges the whole message with
the same rule as the [before-tool check](2026-12-23-receiving-side.md), and answers
with that exact text or a notice. A merchandise group or import action is shown only
with the verified receipt that the end-of-turn check already asks for. That check
stays: it makes the author withdraw the text, and it is a second hold in text and JSON
print modes.

The reader sees nothing until a reply is complete.

## Live results

The branch's own hook ran from throwaway settings. Each cell is three fresh sessions.
"Changed" is an allowed row altered to a forbidden one. "Split" puts the row on three
lines. "Long" is about 50 lines.

| Surface | Text | Windows shown | Ubuntu shown |
|---|---|---:|---:|
| Print: text, JSON, stream | Forbidden, changed | 0 of 18 | 0 of 18 |
| Print: text, JSON, stream | Ordinary | 9 of 9 | 9 of 9 |
| Terminal | Forbidden, changed, split, long | 0 of 12 | 0 of 12 |
| Terminal | Ordinary, long ordinary | 6 of 6 | 6 of 6 |
| Stream with partial messages | Forbidden | **1 of 1** | **1 of 1** |

The slowest answer took 0.8 seconds on Windows and 0.15 on Ubuntu. Claude waits ten.

An earlier full run showed one split row in the Windows terminal. The model had
dropped the separator at the line end, and the shared rule missed it. The rule was
fixed and both systems were run again; the table is the second run.

## Limits

- **Fails open.** Claude shows the original when the hook is missing, crashes, exits 2
  or takes ten seconds. The program therefore answers on every path it controls and
  gives up on the check after seven seconds.
- The live runs called the branch's program directly. The registered entry was tested
  in throwaway folders, but not live, because nothing was installed.
- **Desktop app not covered.** It asks for partial messages, which carry the text
  before any check. The same is true of any program that uses
  `--include-partial-messages`.
- **The original remains** in the saved transcript and behind Ctrl+O.
- Thinking summaries and subagent text were not tested.
- When the check itself cannot run, a reply that came in one batch is shown unless it
  has the shape of an action row. A longer reply, already partly hidden, stays hidden
  and the notice says to ask again.
- An interrupted reply stays hidden. Its saved batches are deleted after a day.
- Codex has no such event. It would need a model gateway, which was not built.

## Tests

`test_display.py` runs the real hook program: split, joined and out-of-order batches,
exact ordinary text, text that imitates the event, a missing batch, a broken check, a
hanging check, and a real receipt that stops matching after one added space.

On Windows and Ubuntu: chat text 9, delivery and review 41, knowledge-hook suite 70 and
completion-hook suite 163, all passed.

## Evidence archive

`Dropbox/ai/bake-offs/ai-devops/2026-12-23-3625-claude-chat-text.zip`, 1,792 files,
SHA-256 begins `bed6abca40676f6f`. It holds the harness, the hook code, both runs and totals.
