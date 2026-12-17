---
name: ask-deepseek
description: "DeepSeek (V4.1 Flash; V4 Pro for hard builds) second opinion, debate, review, or scoped implementation. Opinions run through `ai-deepseek-agent`; code changes run through `ai-second-opinion deepseek implement` in a private copy you apply yourself. Everything goes through OpenRouter; the direct DeepSeek account is retired. Use for \"ask DeepSeek\", \"run this by DeepSeek\", \"what does DeepSeek think\", \"debate DeepSeek\", \"have DeepSeek build/fix X\", or delegating repository work to DeepSeek."
---

# Ask DeepSeek

DeepSeek gives second opinions, debates, and delegated changes. Review is
advice only (owner ruling 2026-10-29, #2104): nothing waits on DeepSeek.

Every DeepSeek call goes through OpenRouter to the cheapest reliable provider
(route `deepseek-openrouter`). The direct DeepSeek API account is retired
(owner ruling 2026-12-08): never top it up, store its key, or call it.

## Opinions and debates: `ai-deepseek-agent`

A thread-preserving wrapper over the read-only DeepSeek Harness. Its repository
tools inspect a disposable, remote-less copy of the repo. The harness process
receives an OpenRouter credential for API calls. Attach anything the repository
tools cannot reach with `--file`.

```bash
ai-deepseek-agent send "<brief>" [--file plan.md]                 # prints SESSION_ID
ai-deepseek-agent reply <session-id> "<rebuttal>"                 # same thread, full memory
ai-deepseek-agent show <session-id> | list
ai-deepseek-agent doctor --live                                  # one real OpenRouter turn
```

The direct-account flags (`--review`, `--governed-verdict`, `--system`,
`--repo-tools`) are retired. Use the review rotation for formal reviews.
A nonzero exit is incomplete evidence, never approval.

## Implementation: `ai-second-opinion deepseek implement`

Use this route only when the user has authorized delegating file edits and the
session's rules permit it. A request for an opinion authorizes only the read-only
route.

The OpenCode implementation profile enables file edits and disables shell and
web-fetch tools. OpenCode receives the OpenRouter credential in its environment
and makes network requests to OpenRouter. The remote-less copy provides a
separate working directory. Follow any filesystem and credential isolation
requirements of the calling environment. `ai-deepseek` now only forwards `doctor`.

```bash
ai-second-opinion deepseek implement <task> --repo <path> --prompt-file <brief>
ai-second-opinion deepseek ask <task> --prompt "..."            # continue, full memory
ai-second-opinion deepseek diff <task> | git apply               # read it; rerun the tests yourself
ai-second-opinion deepseek delete <task>
```

Ship the change from your own worktree under the repository's normal rules.
DeepSeek's report is a claim, not proof.

## Debate is the default

Every opinion, review, or second opinion is a **debate**, not a lookup, unless
the request is `implement`, or a factual lookup with nothing to judge (such as
"which file defines X?"). Anything asking whether something is right, safe,
better, or done is a debate. Two models agreeing
because the second anchored on the first is worth nothing; the value is real
independence, then real argument.

1. **Commit to your own position first.** Before DeepSeek sees anything, write
   your claim, reasoning, confidence, and what would change your mind to
   `<scratchpad>/claude-position.md`. With no real position, say so plainly:
   "I have no independent read; DeepSeek's answer stands unopposed."
2. **Send the brief plus your position**, labelled as one input to weigh and
   *not* the expected answer. Tell DeepSeek to reason from the material first
   and say plainly if you are wrong. `send` takes the brief as its message
   (there is no `--prompt-file`): put the position in that message, and attach
   long material with `--file`. State that this is read-only.
   `ai-deepseek-agent send "<brief>" [--file plan.md]`
3. **Report two separate things:** what DeepSeek said, faithfully (keep the
   parts that hurt your position), then whether you agree, point by point. If
   it changed your mind, say so and stop.
4. **Rebut only real disagreement**, in the same session so it argues with its
   own reasoning: `ai-deepseek-agent reply <session-id> "<rebuttal>"`. Name the claim you reject, give the evidence it
   lacked, and ask whether that changes its verdict; tell it not to split the
   difference to be agreeable. Fill `templates/delegation/debate-turn.md`
   and pass it as the `reply` message (or attach it with `--file`). **Cap at two rounds.**
5. **Close with one verdict:** *Agreed* (note when it merely confirmed),
   *DeepSeek conceded*, *Claude conceded* (and what moved you), or *Still split*
   with the crux and what would settle it. Then recommend what to do.

Never read DeepSeek's answer before writing your position, fold because it
sounds confident, soften its disagreement, run a debate with write access, or
report "we agree" when you are still split.

## Brief content — the other model gets nothing but this

DeepSeek starts with **zero knowledge of this session**: no chat history, no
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
  DeepSeek sees it. Include the evidence against your position too.
- **Material** — the plan, design, diff, diagnosis, or config being judged,
  with exact paths, functions, and commits; attach anything long or unreachable with `--file`.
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

Run every opinion as the debate above; it is the only reporting rule. Never
start a new session for a rebuttal.
