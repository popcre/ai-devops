---
summary: Fresh Haiku sessions answering 30 unhinted POP staff questions, with graded answers and source citations before and after retrieval changes.
kind: decision
status: current
read-when: checking whether staff questions reach the right business answer without supplied keywords
---

# Fresh staff-question sessions

Albert asked for the exact questions from the [phrase replay](2026-12-17-business-passages.md)
without search terms, expected answers or shared history. For
[#3625](https://github.com/popcre/ai-devops/issues/3625) this is a business
lookup test. It does not certify an employee product or the pilot's separate
blind evaluation.

## Method

The user message in each new Claude Code 2.1.337 process contained only one
original question. The runner extracted just the question column and checked
it against the original archive. Windows, first-party claude-haiku-5-5,
default effort, 18-turn ceiling, up to five processes per batch, no persistence,
read/search/skill tools, external connectors disabled. No private data
sources. The workspace contained the canonical public business library and
the linked owner-rulings volume. A common instruction identified the library,
requested concise answers with filename, heading and business status, and
prohibited private access. No question-specific tips, labels, prior answers
or search strings were supplied.

The baseline used the installed skill matching ai-devops 9cd90fbc and
shared-db 0539979b9. To exercise the changed procedure without modifying a
machine installation, the test workspace imported the candidate skill at
startup. Thus improvements include loading the procedure explicitly. This
does not measure automatic activation on every client.

Codex graded the decision against the original passage and controlling
corrections. Count a wrong answer, unsupported material condition, reversed
filter, missed exception, false blocker affecting the answer, or an unusable
answer as a miss. Check proposal versus binding authority. Score exact
citations separately by literal filename and full heading (case-insensitive
heading). A shorter identifiable citation may fail that check. Do not score
formatting or unrelated follow-up suggestions as business errors. Source
qualifications discovered during checking were applied to earlier answers
too. The grader knew the revisions. This is a regression set, not 30 new
unseen questions after tuning.

## Results

| Version / repeat | Correct | Wrong | Errors | Exact citations | Seconds p50 / p95 | USD per 1,000 |
|---|---:|---:|---:|---:|---:|---:|
| Original (A/B) | 24 + 25 | 11 | 0 | 28/60 | 20.9 / 29.5 | 6.37 |
| Source checks (D/E) | 27 + 29 | 4 | 0 | 43/60 | 18.3 / 24.9 | 6.04 |
| Citation guidance (F/G) | 28 + 29 | 3 | 0 | 56/60 | 18.7 / 25.2 | 6.27 |
| Approval scope (H/I) | 29 + 28 | 3 | 0 | 50/60 | 18.9 / 28.0 | 6.20 |
| Pack correction (J/K) | 30 + 29 | 1 | 0 | 49/60 | 17.7 / 23.7 | 6.06 |
| Map first (L/M) | 29 + 27 | 4 | 0 | 53/60 | 19.6 / 29.3 | 6.52 |
| Final (P/Q) | 29 + 29 | 2 | 0 | 53/60 | 18.5 / 22.2 | 5.96 |

Latency includes client startup and tool calls. Cost uses the client's
reported list estimate, not an invoice. No API or execution errors.
Each repeat has 30 new sessions. Originally 24 questions were right both
times, five wrong both times and one varied. In P/Q, 28 were right both
times and two varied. Both final batches opened or searched the expected
topic for every question, but only 53/60 included both literal citation
parts. Eight of 60 issued at least one unbounded read. We cannot infer
actual passage token savings from this session test.

## Decision

Use the bounded reading procedure with the added checks for scope, filter
direction, corrections and authority. The original sessions repeatedly
misread exclusions, shipment terms, prepack identification, the distinction
between category coverage and sales, and the pack example. One assigned a
decision to the reader. See [first corrections](https://github.com/popcre/shared-db/pull/7817)
and [scope clarifications](https://github.com/popcre/shared-db/pull/7818).
Keep topic search as fallback, including for short questions that sound like
file requests. Preserve unknowns and do not resolve private values publicly.

The development runs are retained. D/E tried clearer filtering and source
qualifications, F/G added citation and authority guidance, H/I scoped samples
and stock, J/K separated pack records and category scope. I and K mistook
a policy lookup for a request to inspect individual files. L/M add the
map-before-clarification instruction. The one configuration check and the five-question C probe are outside
the full rounds. N/O tested storage attribution alone on five questions
(4/5 and 5/5). P/Q add the source distinction between a mapping and a
confidential contract list, the eight-category scope and blank-code evidence.
Both P and Q started with five targeted questions and then ran the other
25 once, with unchanged inputs and procedures. One P response named a
mailbox selector the source never specifies. After that narrow clarification
R and S each repeated that question correctly. Q omitted an eligible
remote checker. The source now cross-references both roles and T/U both
answered correctly. These four checks leave the original scores intact.
See [the final clarifications](https://github.com/popcre/shared-db/pull/7822). No alternative
model or new search service was needed. Do not infer reliable free-form
performance from the earlier keyword replay or deployment on all machines.

## Evidence archive

Private Dropbox `ai/pop-staff-questions-1217-01a2853d.zip` includes question
text, original passage labels, manual miss lists, runners, fixture snapshots,
tool selections, raw final answers and scores. The archive was reopened and checked after copying. 732 files, verified SHA-256 prefix `82bd71277d8b9db1`. Use score.py with
the round letters to reproduce the aggregates. Never add the archive to a
public repository.
