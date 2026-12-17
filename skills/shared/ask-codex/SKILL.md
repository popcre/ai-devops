---
name: ask-codex
description: "Codex (GPT-5.x) second opinion, debate, review, or scoped implementation through `ai-codex`; debates by default. Use for \"ask Codex\", \"run this by codex\", \"what does codex think\", \"get a second opinion\", \"see if codex agrees\", \"push back and see if it changes its mind\", \"Codex review\", or a small delegated change. Long autonomous build/run/prove work goes to codex-handoff."
---

# Ask Codex

Codex (the OpenAI Codex CLI, GPT-5.x) gives second opinions, debates, reviews
and small delegated changes. Review is advice only (owner ruling 2026-10-29,
#2104): nothing waits on Codex. Codex is a genuinely independent engine with a
clean context, so it is the best check on Claude's reasoning, but only if the
debate below is run honestly.

`ai-codex` is a thin entry to `bin/ai-second-opinion codex`, the same session,
private-copy and verdict machinery as `ai-glm`, `ai-muse` and
`ai-antigravity`. Every call runs on a private copy of the repository (HEAD
plus uncommitted changes, no git remote).
`new`, `ask` and `review` run Codex's `read-only` sandbox; `implement` runs
`workspace-write` inside the private writable copy. A session keeps its mode:
continue a read-only session with `ask` and an implement session with
`implement`; mixing them is refused. Named sessions continue the same Codex
thread (`codex exec resume`) on the copy made when they started, so start a new
name after the repository changes. Codex is not a CI reviewer.

The copy holds tracked files and untracked files that git does not ignore.
Anything Codex reads may be sent to the model, so keep secrets out of tracked
files as well as out of briefs.

```bash
ai-codex doctor [--live]                         # codex CLI present; --live makes a tiny call (up to 3 tries)
ai-codex ask --prompt-file "$brief" # one-shot read-only question; full brief
ai-codex new <name> --prompt-file "$brief"       # start a named read-only session
ai-codex ask <name> --prompt-file "$next"        # continue that same thread
ai-codex review --repo . --base origin/main --prompt-file "$brief"  # review the diff; exit 4 if no VERDICT line
ai-codex implement <name> --prompt-file "$task"  # edits in a private writable copy; prints the diff
ai-codex diff <name> | git apply                 # take the implementation into your checkout
ai-codex list | show <name> | transcript <name> | abort <name> | delete <name>   # abort exits 1 if a process survives
```

Reasoning effort follows the standing rule: `ai-codex` uses `medium` unless
`AI_CODEX_EFFORT` is set. Read-only reviews and second opinions keep Astra
(`low` or `medium`); `implement` blocks Astra completely and defaults to
`gpt-6.2-sol`. Sol allows only `low` or `medium` (use `low` for mechanical
work). When `AI_CODEX_MODEL` is a Luna or Terra model, `low`, `medium`, `high`,
`xhigh`, and `max` are allowed (`none`, `minimal`, and `ultra` remain refused).
Sign-in is the Codex CLI's own; there is no key to store.

## Debate is the default

Every opinion, review, or second opinion is a **debate**, not a lookup, unless
the request is `implement`, or a factual lookup with nothing to judge (such as
"which file defines X?"). Anything asking whether something is right, safe,
better, or done is a debate. Two models agreeing
because the second anchored on the first is worth nothing; the value is real
independence, then real argument.

1. **Commit to your own position first.** Before Codex sees anything, write
   your claim, reasoning, confidence, and what would change your mind to
   `<scratchpad>/claude-position.md`. With no real position, say so plainly:
   "I have no independent read; Codex's answer stands unopposed."
2. **Send the brief plus your position**, labelled as one input to weigh and
   *not* the expected answer. Tell Codex to reason from the material first
   and say plainly if you are wrong. Put the position in the brief's
   **My position** section. State that this is read-only.
   `ai-codex new <name> --prompt-file "$brief"`
3. **Report two separate things:** what Codex said, faithfully (keep the
   parts that hurt your position), then whether you agree, point by point. If
   it changed your mind, say so and stop.
4. **Rebut only real disagreement**, in the same session so it argues with its
   own reasoning: `ai-codex ask <name> --prompt-file "$rebuttal"`. Name the claim you reject, give the evidence it
   lacked, and ask whether that changes its verdict; tell it not to split the
   difference to be agreeable. Use `templates/delegation/debate-turn.md` for
   the turn. **Cap at two rounds.**
5. **Close with one verdict:** *Agreed* (note when it merely confirmed),
   *Codex conceded*, *Claude conceded* (and what moved you), or *Still split*
   with the crux and what would settle it. Then recommend what to do.

Never read Codex's answer before writing your position, fold because it
sounds confident, soften its disagreement, run a debate with write access, or
report "we agree" when you are still split.

## Brief content — the other model gets nothing but this

Codex starts with **zero knowledge of this session**: no chat history, no
memory, no prior turns, and no files unless you point at them. Anything you
leave out of the brief, it does not know. A thin brief produces a confident
answer to a question you did not ask.

Standard: **a stranger who walked in this morning could make the right call
from the brief alone.** If a fact or an example shaped your own thinking, it
belongs in the brief. Never write "as discussed", "the usual setup", or "you
know the context".

Write every first turn — debate, one-shot question, review, or delegated
change — with the headings in `templates/delegation/second-opinion-brief.md`:

- **Background** — what the work is, why it is happening, what led to this
  question, and every prior decision, owner ruling, constraint, or incident
  that bears on the answer.
- **Evidence** — the source problem's own proof behind your decision, quoted,
  not summarized: exact failing output, error text, log lines, data rows, test
  results, reproduction steps, user reports, and the concrete examples you
  looked at, each with where it came from. If your position rests on it,
  Codex sees it. Include the evidence against your position too.
- **Material** — the plan, design, diff, diagnosis, or config being judged,
  with exact paths, functions, and commits; point at repository paths Codex can read and paste in full anything it cannot read.
- **Question** (or **Task**, with what "done" means and how to test it) — the
  one thing to judge, decide, or build, stated sharply.
- **My position** — debates only (see above); "None" otherwise.
- **Constraints** — scope limits, what must not change, and the compatibility
  or safety rules that govern the answer.
- **Required output** — the verdict or artifact, the evidence to return,
  confidence, and anything unassessable from what was supplied.

The tool refuses a first turn missing any required section or leaving one
empty, before any model is called (exit 2). Fill it; never pad it to pass.
Rebuttals use `templates/delegation/debate-turn.md` instead, with the new
evidence quoted the same way.

Never put a secret, token, connection string, credential, or `.env` value in a
brief. Point at facts, not credentials.

Exit code 3 means Codex was unavailable (not signed in, usage limit, timeout,
or no answer); use another second-opinion tool rather than retrying in a loop.
Implementation commands run from the private copy with sandboxed network access
disabled. Extra writable roots configured in Codex settings can allow writes
outside that copy, including to your checkout. Apply the diff, then run the
tests yourself.
