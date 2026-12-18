---
summary: Fresh Claude and Codex sessions finding POP sources from everyday questions without supplied hints or preloaded skills.
kind: decision
status: superseded
read-when: measuring autonomous business rule discovery or comparing it with prompted staff-question tests
---

# Can a new session find the rule on its own?

Superseded by the [answer verification](2026-12-17-rule-answer-verification.md),
which reran these questions and graded correctness.

Albert asked for Claude and Codex on the same frozen 30 questions as the
[staff answer test](2026-12-17-fresh-staff-questions.md). The earlier test
named the library. Here the entire user message was one unchanged question.
No extra prompt, suggested search, expected answer, forced invocation, or
project instruction identified the source. Ordinary global instructions
and installed skill catalogs remained available. The working folder contained
the public business library and linked owner volume from shared-db 3db94edc3.
This tests discovery with local documents available. It does not test finding
a missing checkout, validating a stale mirror, or accessing private data.

## Scoring and runs

A hit means the session retrieved the expected topic's content through a
read or search. Check the tool evidence against the original file and heading
labels. Resolve indirect searches using returned headings and distinctive
details in the answer. A directory listing, generic answer, skill invocation
or map citation alone fails. The skill column counts successful skill access
separately. Each full row uses two independent passes of 30, without retries
inside the score. Both counts distinct questions found twice. Process errors count
as misses. Latencies are process wall seconds including contention. Claude
cost is the client estimate scaled to 1,000 questions, not a bill.

| Setup | Hits per pass | Both | Skill | Misses | Errors | Median / p95 sec | Cost / 1k |
|---|---|---|---|---|---|---|---|
| Claude original | 28 + 28 | 28/30 | 20/60 | 4 | 0 | 20.9 / 41.7 | $5.92 |
| Codex original | 28 + 28 | 27/30 | 46/60 | 4 | 0 | 32.4 / 50.0 | unreported |
| Claude project trial | 30 + 29 | 29/30 | 41/60 | 1 | 0 | 24.7 / 37.1 | $4.56 |
| Codex project trial | 29 + 29 | 28/30 | 54/60 | 2 | 0 | 34.5 / 46.8 | unreported |
| Claude installed | 30 + 30 | 30/30 | 47/60 | 0 | 0 | 30.6 / 45.0 | $6.97 |
| Codex installed | 29 + 28 | 27/30 | 55/60 | 3 | 0 | 36.4 / 51.5 | unreported |

Original Claude misses involved likeness and freight responsibility. Codex
missed customs evidence, licensor identity and freight responsibility.
In the first installed retest Codex stopped at a map for a guarantee and
customer linking, and failed to read a prepack passage. The attempted
prepack read failed inside a completed session, so it counts in misses.
A multi-file search that returned the expected date heading and supporting
content counted even when another part of the command failed.

The original installed procedure was behind main. The project trial exposed
a candidate via project skill discovery, with Claude project/local settings.
It was exploratory and overlapped the installation toward the end. The
matched installed rows used the same neutral folder as the original. Changes
include both catching up the procedure and [recognizing short questions](https://github.com/popcre/ai-devops/pull/3660).
The runs do not isolate the effect of individual words.

Windows. Claude Code 2.1.337, Anthropic claude-haiku-5-5, default effort,
18 turns, file tools and Skill only. The permission list allowed use of the
skill without asking. Codex CLI 0.175, OpenAI gpt-6-luna high, read-only
Windows sandbox, user config ignored, web and apps disabled. Both used
their signed-in clients without a custom endpoint or host pin, fresh
nonpersistent processes, up to eight concurrent workers in the matched
retest. Three initial Codex setup attempts failed before usable sandbox
access. After clearing inherited desktop session settings the full Codex
baseline started from scratch. No scored question was removed.

## Decision

Keep the broader discovery description and
[verify the linked passage](https://github.com/popcre/ai-devops/pull/3663)
before citing it. Keep direct local search as a fallback. No model switch
or change to business authority.

After installing the follow-up on Windows and verifying both managed
copies, we repeated the eight distinct missed questions across all three setups
plus a production approval question where answers had differed. We scored
these repetitions separately. Claude found 9 + 9, used
the skill 16/18 times, took 31.2 / 46.4 seconds and reported $7.26 per
1,000. Codex found 9 + 9, used the skill 14/18 times and took 37.4 / 52.7
seconds with cost unavailable. No process errors. These 36 sessions do
not represent a full 30-question run on the final version. Two exploratory
project spot checks (five per client and six additional Codex sessions)
reached the source in 16/16. They are excluded from the installed results
because the selected skill copy could vary.

### Completing the sample after the passage check

Run the other 21 questions once per client on the same installation
(d1a19d55). Combine with the first nine above, never the better of two.
Claude retrieved 30/30 with 22 skill uses, 27.1 / 46.1 seconds and $6.57
per 1,000. Codex retrieved 29/30 with 28 skill uses, 34.8 / 47.2 seconds
and cost unreported. No process errors. Codex found the correct invoice
heading in the map but its file read failed. Keep this miss in the score.
Require a second, simple read relative to the map when the first fails.
Do not conclude that an accessible rule is absent from one command failure.

This is source discovery on a known sample. It does not establish answer
accuracy or safe decisions. For example, a session could find the right
rule and omit a category or overgeneralize an exception. Retain separate
answer grading and the independent evaluation for
[#3625](https://github.com/popcre/ai-devops/issues/3625).

## Evidence archive

Private Dropbox AI archive `pop-discovery-1217-01a2853d.zip`, 547 files,
SHA-256 prefix `18f329dd77aa2d1f`.
Includes the exact questions, expected sections, procedure variants,
runners, final replies, normalized tool traces, judgments and scores.
The copied archive passed a byte comparison and ZIP integrity check.
The expanded copy `pop-discovery-1217-01a2853d-full.zip` includes the
remaining questions and combined scorer, 592 files, SHA-256 prefix
`cc867479e5e6a1af`, verified the same way.
