---
name: ask-glm
description: "GLM-5.4 second opinion; never reviews GLM-orchestrated (ZCode) work. Analysis, review, debate, second opinion, or scoped implementation through `ai-glm`. Use for \"ask GLM\", \"run this by GLM\", \"get GLM's opinion\", GLM-5.4, or delegating repository work to GLM."
---

# Ask GLM

GLM-5.4 gives second opinions, debates and small delegated changes. Review is
advice only (owner ruling 2026-10-29, #2104): nothing waits on GLM. The
2026-09-17 independence ruling still binds: GLM never reviews GLM-orchestrated
(ZCode) work.

`ai-glm` is a thin entry to `bin/ai-second-opinion glm`, the same path and
provider definition the advisory CI reviewer uses: the ZCode CLI on Albert's
subscription, signed in with the coding-plan key (`zcode-cli key-login`), GLM-5.4 as its default model. Every call runs on a
private copy of the repository (HEAD plus uncommitted changes, no git remote);
your checkout is never touched.

```bash
ai-glm doctor [--live]                         # ZCode CLI and GLM-5.4 selected; --live makes one tiny call
ai-glm ask --prompt-file "$brief" # one-shot read-only question; full brief
ai-glm new <name> --prompt-file "$brief"       # start a named read-only session
ai-glm ask <name> --prompt-file "$next"        # continue that same session
ai-glm review --repo . --base origin/main --prompt-file "$brief"  # review the diff; ends with a VERDICT line
ai-glm implement <name> --prompt-file "$task"  # edits in a private writable copy; prints the diff
ai-glm diff <name> | git apply                 # take the implementation into your checkout
ai-glm list | show <name> | transcript <name> | abort <name> | delete <name>
```

## Debate is the default

Every opinion, review, or second opinion is a **debate**, not a lookup, unless
the request is `implement`, or a factual lookup with nothing to judge (such as
"which file defines X?"). Anything asking whether something is right, safe,
better, or done is a debate. Two models agreeing
because the second anchored on the first is worth nothing; the value is real
independence, then real argument.

1. **Commit to your own position first.** Before GLM sees anything, write
   your claim, reasoning, confidence, and what would change your mind to
   `<scratchpad>/claude-position.md`. With no real position, say so plainly:
   "I have no independent read; GLM's answer stands unopposed."
2. **Send the brief plus your position**, labelled as one input to weigh and
   *not* the expected answer. Tell GLM to reason from the material first
   and say plainly if you are wrong. Put the position in the brief's
   **My position** section. State that this is read-only.
   `ai-glm new <name> --prompt-file "$brief"`
3. **Report two separate things:** what GLM said, faithfully (keep the
   parts that hurt your position), then whether you agree, point by point. If
   it changed your mind, say so and stop.
4. **Rebut only real disagreement**, in the same session so it argues with its
   own reasoning: `ai-glm ask <name> --prompt-file "$rebuttal"`. Name the claim you reject, give the evidence it
   lacked, and ask whether that changes its verdict; tell it not to split the
   difference to be agreeable. Use `templates/delegation/debate-turn.md` for
   the turn. **Cap at two rounds.**
5. **Close with one verdict:** *Agreed* (note when it merely confirmed),
   *GLM conceded*, *Claude conceded* (and what moved you), or *Still split*
   with the crux and what would settle it. Then recommend what to do.

Never read GLM's answer before writing your position, fold because it
sounds confident, soften its disagreement, run a debate with write access, or
report "we agree" when you are still split.

## Brief content — the other model gets nothing but this

GLM starts with **zero knowledge of this session**: no chat history, no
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
  GLM sees it. Include the evidence against your position too.
- **Material** — the plan, design, diff, diagnosis, or config being judged,
  with exact paths, functions, and commits; point at repository paths GLM can read and paste in full anything it cannot read.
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

Run every opinion as the debate above; it is the only reporting rule.

Exit code 3 means GLM was unavailable (no key, out of credit, timeout or an
empty answer); try another second-opinion tool rather than retrying in a loop.
GLM can run read-only commands (`git log`, `git show`, `grep`, `gh issue view
--repo`). ZCode refuses the rest, including tests, `ai-devops` and `ai-kb`: paste
that output into the brief, and run the tests yourself after applying its diff.
