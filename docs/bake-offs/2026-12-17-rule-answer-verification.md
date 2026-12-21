---
summary: Independent check that fresh Claude and Codex sessions find AND correctly interpret POP rules, 50 questions twice per client, before and after three fixes.
kind: decision
status: current
read-when: measuring whether staff questions get a correct POP answer, or changing the rule lookup instructions, skill or task map
---

# Do fresh sessions find the right rule and answer correctly?

Albert asked for an independent check that did not trust earlier scores. The
[earlier discovery run](2026-12-17-unprompted-discovery.md) measured only
whether a session reached the source. This one grades the answer as well.

## Sample and truth

- The same 30 staff questions, unchanged, plus 20 new ones on rules not tested
  before. Each ran twice per client in a fresh session (200 per round).
- The expected answer, limit and forbidden mistakes came from the rule library
  before any scored run. Key SHA-256 prefix `6d73ee5d3a11db48`.
- A separate session that saw neither the index nor the fixes wrote 16 held-out
  questions, to check that gains were not tuned to the sample.
- The whole user message was the question. The working folder was empty.

## Routes

Windows, signed-in clients, no custom endpoint, ten workers. Claude Code
2.1.337, `claude-haiku-5-5`, default effort, 30 turns, read-only file and shell
tools plus Skill. Codex CLI 0.175.0, `gpt-6-luna` high, read-only sandbox, user
config ignored, web and apps off. Private repositories were denied to Claude.
Codex had no such block.

## Grading

"Found" is mechanical: the rule passage appears in the session's tool output.
`claude --model sonnet` graded answers without knowing the client, round or
purpose. It saw the rule text and what the session read. The lead read 24 random
answers and agreed with each right-or-wrong verdict. Seven Codex "found" marks
(1, 1, 2 and 3 by round) were corrected by hand where the passage had been read
but its output was line-wrapped. The held-out set was left uncorrected. Errors count as misses.

## Results, per 100 sessions

| Round | Client | Found | Correct | Limit stated | Status right | Nothing invented | All five | Both runs right (of 50) |
|---|---|---|---|---|---|---|---|---|
| Before | Claude | 84 | 78 | 78 | 98 | 91 | 70 | 34 |
| Before | Codex | 91 | 87 | 80 | 98 | 93 | 78 | 43 |
| 1 | Claude | 96 | 93 | 91 | 98 | 89 | 81 | 45 |
| 1 | Codex | 99 | 93 | 87 | 100 | 93 | 78 | 45 |
| 2 | Claude | 100 | 99 | 98 | 99 | 97 | 93 | 49 |
| 2 | Codex | 100 | 98 | 83 | 99 | 95 | 79 | 48 |
| Final | Claude | 99 | 99 | 94 | 100 | 96 | 90 | 49 |
| Final | Codex | 100 | 98 | 95 | 100 | 95 | 89 | 48 |

| Round | Client | Errors | p50 / p95 sec | Tokens in (cached) / out | Cost per 1,000 |
|---|---|---|---|---|---|
| Before | Claude | 1 | 24.1 / 140.0 | 167k (147k) / 1.7k | $6.42 |
| Before | Codex | 0 | 56.7 / 93.6 | 199k (180k) / 2.0k | unreported |
| Final | Claude | 0 | 15.5 / 21.4 | 181k (140k) / 1.4k | $10.16 |
| Final | Codex | 0 | 26.9 / 38.6 | 131k (117k) / 0.8k | unreported |

Costs are client estimates. Claude's rose with less cache reuse. Grading cost
about $47 by the same estimate, most of the expense of this test.

Correct by sample: original 30 (of 60), Claude 45 to 59 and Codex 56 to 59. New
20 (of 40), Claude 33 to 40 and Codex 31 to 39. Held-out: Claude 22 of 27 to 31
of 32, Codex 20 of 21 to 30 of 32. In round 2 both scored 32 of 32, so treat
differences of one or two as noise. The held-out baseline is short 16 sessions
because the library updated during that run. Those were discarded.

## What was wrong and what changed

1. Sessions answered general-sounding questions from memory or asked which file
   was meant. The lookup instruction is now the first item in the global
   instructions ([first](https://github.com/popcre/ai-devops/pull/3709),
   [second round](https://github.com/popcre/ai-devops/pull/3716)).
2. The task map listed about half the rule sections. It now lists every current
   one, and four stale passages were labelled or corrected
   ([shared-db](https://github.com/popcre/shared-db/pull/7834)).
3. Sessions could not locate the library by listing folders. The skill now opens
   it by exact path, with a canonical fallback.
4. Answers invented blockers and owners, or told the reader to decide. Lookup
   answers no longer carry an open-items block.
5. Codex dropped the rule's own exception because "cut what was not asked" won.
   Those limits are now part of the answer
   ([third round](https://github.com/popcre/ai-devops/pull/3717)).

No rule changed meaning. No route names an individual test question.

## Limits

- The 20 new questions informed the fixes. Only the held-out set did not, and it
  was itself rerun in each round.
- A first baseline blocked Claude's read-only shell commands and found the
  passage in 54 of 100. It understated Claude, so it was replaced, not reported
  as "before".
- Remaining wrong answers: the buyer margin formula described but not stated
  (Claude, once), a cancelled line omitted (Codex, once), and a "yes" that is not
  yet current practice (Codex, once).
- Occasional unsupported extras remain in about 1 in 20 answers.

## Decision

Keep the three rounds. No model switch. Use a separate correctness grade, never
retrieval alone, when the lookup changes again.

## Evidence archive

`Dropbox/ai/bake-offs/ai-devops/2026-12-17-rule-answer-verification.zip`
(migrated from 1Password `vibe_coding` document `fr3apwn6ozhsgxptacagugxjta` on
2026-12-21; 2,601 files, 24,785,113 bytes, SHA-256 prefix `84ab4b60720f74ff`,
integrity and hash verified). It holds the keys, harness, rule copies, raw
sessions, grades and corrections. It stays private because some sessions read
confidential contract data.
