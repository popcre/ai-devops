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

## Brief content

DeepSeek starts with **zero knowledge of this session**. Standard: **a
stranger who walked in this morning could make the right call from the brief
alone.** Never write "as discussed" or "the usual setup". Every brief carries:

- **Background** — what the work is, why, and every prior decision, owner
  ruling, constraint, or incident that bears on it.
- **The material** — exact paths, functions, SHAs, error text; `--file` for
  anything long or unreachable.
- **The question** (or the task and what "done" means, with how to test).
- **Constraints** — scope limits and what must not change.
- **Required output** — verdict or artifact, evidence, confidence, and what is
  unassessable.

Never put a secret, token, connection string, or `.env` value in a brief.

Run every opinion as the debate above; it is the only reporting rule. Never
start a new session for a rebuttal.
