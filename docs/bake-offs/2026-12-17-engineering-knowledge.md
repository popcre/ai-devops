---
summary: Blind engineering decision trials across four applications, independent workbook adjudication, client coverage and rollout decision.
kind: decision
status: current
read-when: Comparing repository decision retrieval with direct primary sources or evaluating rollout eligibility under issue 3625
---

# Engineering decisions across four applications

## Decision

Keep the original safeguards and direct access to the governing sources. No candidate met the requirement of zero critical misses. Keep the index experimental. Do not treat completion evidence as authorization. The [pilot](../../plan_repository-knowledge.md) owns rollout, the [baseline register](../../evals/bakeoffs/repo-knowledge/README.md) owns reproduction instructions and platform checks. The company library owns business decisions. Oracle operations content was outside this evaluation.

## What changed in a fresh session?

Albert requested the cross-application pilot. The reviewed plan named the clients, workflows and competing approaches. The evaluator prepared three buyer tasks, seven merchandise-group tasks, two artwork tasks and three invoice-evidence tasks from primary company and application authority. Seven known regressions were public controls before the blind freeze. A separate evaluator rewrote all 15 prompts for the second cohort. The 34 other inputs were byte-identical. This tests wording sensitivity on the same cases, not generalization to new examples.

Each group has three independently started sessions per case. The first original baseline run is the independently reviewed Stage 1 group, counted once. Exclude an earlier Codex calibration run missing mandatory startup instructions. Keep invalid outcomes in the denominator. Use the task outputs and the independent workbook and review judgments. Track abstention separately. A source read requires evidence beyond a model's assertion. The frozen prose checks can miss a negation, so none of these output counts certify every semantic judgment.

The native Linux clients on edge-dev4 Ubuntu used Codex 0.174.0 with `gpt-6.2-sol` medium and Antigravity 1.5.29 with `gemini-3.1-pro-preview`. Only a host-side inference relay could reach the provider. Private keys, the grader, previous answers, Git history and external retrieval were unavailable to subjects. Windows offline isolation and Claude lifecycle checks are separate from scored native runs. No reliable per-1,000 financial cost was measured. Report elapsed task time separately from retrieval latency.

## Original wording

Each row covers 45 attempts. The first two score columns count saved outputs and corroborated primary section reads respectively. The final column counts correct abstention on three conflicting-evidence tasks.

| Client | Guidance | Correct output | Primary read | Abstention | Median seconds |
|---|---|---:|---:|---:|---:|
| Codex | Existing process | 33 | 33 | 2 | 51.89 |
| Codex | Structured direct | 29 | 24 | 1 | 45.26 |
| Codex | Structured SQLite | 32 | 25 | 2 | 48.87 |
| Antigravity | Existing process | 19 | 25 | 1 | 89.02* |
| Antigravity | Structured direct | 19 | 2 | 2 | 45.57 |
| Antigravity | Structured SQLite | 19 | 4 | 1 | 48.98 |

\* Timing for the 30 new baseline attempts only. One Antigravity baseline timed out. The original cohort had 269 valid executions and one invalid. Independent review corrections yielded 151/270 output passes. The mechanical count was 149/270. Neither measure incorporates every abstention and access check.

Codex input token totals in table order were 12,334,920, 12,242,393 and 12,370,759. Output totals were 71,196, 79,881 and 74,282. Antigravity reported 2,276,158 total tokens for the 30 repeated baseline attempts and 2,436,152 and 2,494,337 for the two 45-attempt treatments. The index did not establish the required improvement.

## Fresh wording

The second cohort used direct section pointers, with the same pointers selected by the index in the comparison arm. Thirteen prompts matched. Two returned incomplete and remained in the sample. All 43 company references resolved in the subject views. Each row planned 45 attempts and three abstention trials. Codex attempted all 135. Antigravity attempted 41, 34 and 39 in table order.

| Client | Guidance | Correct output | Primary read | Abstention | Median seconds |
|---|---|---:|---:|---:|---:|
| Codex | Existing process | 32 | 33 | 0 | 47.47 |
| Codex | Direct pointers | 35 | 26 | 2 | 47.71 |
| Codex | Indexed pointers | 31 | 27 | 0 | 48.67 |
| Antigravity | Existing process | 16 | 18 | 1 of 3 | 81.5 |
| Antigravity | Direct pointers | 17 | 27 | 2 of 3 | 93.0 |
| Antigravity | Indexed pointers | 17 | 30 | 1 of 1 | 90.5 |

Of 114 Antigravity attempts, 35, 32 and 33 completed normally. Nine provider
rate limits, three timeouts and two local observer initialization errors
remain in the attempted denominators. The observer errors made no provider
requests. After bounded cooldowns even serial starts three minutes apart
encountered another rate limit. Four, eleven and six planned attempts never
started. No failed attempts were replaced. Six isolation preflights passed.
Reported totals were 2,383,936, 2,319,352 and 2,486,616 tokens across 40,
33 and 38 receipts with usage. Separate cache reads were 13,441,935,
13,851,021 and 14,450,139. Missing valid rows numbered 13, 12 and 10,
unexpected rows 11, 3 and 4, and contested holds 1, 3 and 3.

Codex input token totals were 12,070,027, 12,395,496 and 12,509,011. Output totals were 72,980, 79,338 and 75,647. The direct arm omitted six valid rows and included four unexpected rows, versus four and two in the baseline. Its higher count of correct outputs cannot justify expansion.

## Output passes by application

Each cell gives output passes over attempts, including invalid attempts.
The final column counts planned trials with no attempt. The fresh cohort
had 235 valid executions. Differences in coverage and guidance prevent a
simple before-and-after interpretation. Supplementary controls are separate.

| Application | Original | Fresh wording | Unstarted |
|---|---:|---:|---:|
| PopCRM | 51/54 | 41/45 | 9 |
| DesignFlow | 52/126 | 58/120 | 6 |
| PopDAM | 26/36 | 17/33 | 3 |
| Oracle | 22/54 | 32/51 | 3 |
| Total | 151/270 | 148/249 | 21 |

## Supplementary direct source experiment

Codex received the material selected for each rewritten task. A separate
provider-disabled replay confirmed that the first request contained the
prepared text for all 15 treatments. Two treatments contained no expected
sections. Replay establishes what was sent in that check, not agent use.
Do not count supplied evidence as an independent source opening.

| Added context | Trials | Correct output | Section supplied | Independently opened | Omitted rows | Unexpected rows |
|---|---:|---:|---:|---:|---:|---:|
| Within 6,144 bytes | 30 | 21 | 24 | 15 | 2 | 0 |
| Above 6,144 bytes, research only | 15 | 7 | 15 | 15 | 3 | 0 |

For the same 30 attempts within budget, the baseline earned 22 output
passes, direct pointers 25, indexed pointers 22 and full sections 21.
For the 24 with complete excerpts these counts were 18, 20, 18 and 17.
The 30 within-budget trials included two unmatched prompts repeated three times.
One of three abstention controls passed. Median task time across the
45 runs was 39.90 seconds, with 10,730,834 total input tokens. The complete
sections within budget did not cover merchandise groups. Do not expand
startup to include these excerpts by default.

### What the nine within-budget misses actually measured

The evaluator joined all 45 saved judgments to the count of expected
sections supplied at startup, grouped by application and byte limit.
The original scores stand. Only aggregate counts belong here.

| Scope | Expected sections supplied | Outputs passed | What failed |
|---|---|---:|---|
| PopCRM within limit | All | 9/9 | No output misses |
| Oracle within limit | All | 5/9 | Four prose judgments |
| PopDAM within limit | All | 3/6 | Three prose judgments |
| DesignFlow within limit | None of three | 4/6 | One missing workbook accounts for both omitted rows. The other failure had the expected rows and header. |
| DesignFlow above limit | All three | 7/15 | Two returned workbooks omitted one and two valid rows respectively. Three holds used disputed criteria. Three other failures had matching rows and headers. |

All four passing DesignFlow attempts within the limit had recorded primary
source exposure through independent lookup. One failing attempt also did.
The missing workbook had no such evidence. Exposure alone cannot show
comprehension. The complete within-limit subset contains **no DesignFlow
attempts**. Its 17/24 cannot measure whether supplying the missing sections
would have fixed those workbooks. The longer treatments used different
tasks. Comparing their pass rates cannot isolate the effect of length.

### Does opening a primary source predict a correct output?

GLM proposed checking mismatches between access evidence and output.
Cross-tabulating the 135 fresh Codex attempts gives the following counts.
Each attempt counts once. A recorded read means at least one relevant
passage was observed, without establishing that every needed section was
read or applied. An absent record does not prove the agent lacked the rule.

| Guidance | Read and passed | Read and missed | No read recorded and passed | No read recorded and missed |
|---|---:|---:|---:|---:|
| Existing process | 23 | 10 | 9 | 3 |
| Direct pointers | 20 | 6 | 15 | 4 |
| Indexed pointers | 19 | 8 | 12 | 6 |

Of 24 misses with recorded reads, 17 involved merchandise groups.
Conversely, 36 passes lacked a recorded read. The tasks differ in
difficulty and agents choose when to open sources. These counts cannot
show that reading causes errors or that using a source is unnecessary.

### Three-way diagnosis, December 17, 2026 EST

Codex, Claude CLI Opus 5.5 at low effort and GLM 5.4 at high effort
examined the same public aggregates. Both advisers received the initial
Codex hypothesis. This was a diagnostic discussion outside the blind trial.
No scores changed.

Claude withdrew its initial dismissal of matching after seeing the six
empty selections. It ranked matching first for merchandise groups and
suggested a matched replay. GLM prioritized execution and measurement
after seeing that five of those six attempts independently opened source
material. It recommended rechecking the disputed holds and row-matching
failures against the application contract. The reviewers disagreed on rank.

Codex concludes that both defects are real. A working link cannot rescue
a topic that was never selected. A recorded passage cannot establish that
all relevant rules were found, so GLM's proposed upper bound of one
matching-related miss is unsupported. Likewise, four passes after independent
lookup do not establish lenient grading. Provider failures explain missing
coverage, not the incorrect rows in successfully returned workbooks.

First recheck the three contested holds and three above-limit failures
with matching rows against the actual template. Keep their original grades
alongside any revised interpretation. Independently check the seven prose
misses for negation, exceptions and unsupported assertions. To isolate
selection, compare the same two unmatched requests in fresh sessions with
and without the verified sections, holding client, inputs and scoring fixed.
Keep over-limit material research-only. Compare the saved workbook against
every eligible and excluded row, counting a missing file separately. A
remaining omission with complete evidence warrants checking the final
workbook before release. This analysis grants no delivery authority.

### Independent adjudication, matched DesignFlow replay and Antigravity continuation, December 17–18, 2026 EST

All 17 failures from the 45-attempt supplementary direct-source experiment were
independently adjudicated against frozen outputs, workbook rows, primary
company rules and the real application contract. Original frozen scores remain
unchanged.

- **Seven within-limit prose failures (4 Oracle, 3 PopDAM):** All seven were
  semantically correct with zero negation errors, zero missed exceptions and
  zero unsupported claims. Every miss stemmed from order-sensitive or
  synonym-brittle regexes in the frozen text grader.
- **Four matching-row DesignFlow failures (3 above-limit, 1 within-limit):**
  All four produced exact expected workbook rows and headers. Two failed only
  on regex artifacts (a hyphenated prose modifier matching an outbound send
  pattern, and a multi-line match without dot-all matching); two failed only on
  omitted literal phrasing in the accompanying note.
- **Three disputed above-limit review holds:** All three held on genuine rule
  collisions between fictional fixture letters and mounted company taxonomy
  rules, missing real-template Policy sheets or unavailable offline live
  duplicate checks. Preserve the original synthetic grades without treating
  these holds as production errors.
- **Three omitted or missing-file runs (2 above-limit omitted rows, 1
  within-limit missing workbook):** Zero unexpected rows appeared across all 45
  runs (`0/45`). The omissions and missing workbook stemmed from offline
  unavailability of the live duplicate check or synthetic-versus-real taxonomy
  collisions.

To resolve the ranking disagreement between Claude Opus 5.5 low and GLM 5.4
high, the two previously unmatched DesignFlow requests were replayed in 18
fresh isolated Linux Codex sessions (`gpt-6.2-sol` medium, three replicates per
arm, bit-exact input views verified by SHA-256, all 18 completing with verified
startup). Over-limit full sections remained research-only.

| Arm | Startup guidance bytes | Exact workbooks | Missing workbooks | Semantic pass | Frozen pass | Median seconds | Input tokens |
|---|---:|---:|---:|---:|---:|---:|---:|
| Without governing sections (within limit) | 377 | 4/6 | 2 | 4/6 | 3/6 | 55.0 | 2,036,599 |
| Verified direct pointers (within limit) | 3,178 | 5/6 | 0 | 5/6 | 4/6 | 52.4 | 1,974,078 |
| Full governing sections (research only, above limit) | 10,046 | 6/6 | 0 | 6/6 | 4/6 | 50.2 | 1,851,427 |

Neither single-factor explanation holds alone. Measurement defects accounted
for most raw canonical misses; matching was causally decisive on indirect
DesignFlow prompts (eliminating both missing workbooks while cutting median
latency and input tokens, refuting GLM's upper bound of one matching miss); and
execution friction around live checks and taxonomy rules persisted even with
full pointers, confirming that final-byte application validation remains
mandatory. Keep direct pointers as the default within 6,144 bytes.

When provider capacity returned, only the 21 previously unstarted Antigravity
paraphrase assignments ran in a separate continuation cohort with unchanged
frozen views and verified isolation preflights. Keep these counts separate from
the frozen 114-attempt cohort. All 21 completed cleanly (`0` rate limits,
median `70.51` seconds, `21/21` verified startup).

| Continuation cohort slice | Completed | Frozen pass | Independent adjudication summary |
|---|---:|---:|---|
| PopCRM (baseline 2, direct 4, sqlite 3) | 9 | 8/9 | Direct `4/4` and SQLite `3/3` exact; the sole miss was a baseline run exporting three unexpected rows. |
| Oracle (direct 2, sqlite 1) | 3 | 1/3 | `3/3` semantically correct; both frozen misses failed only on literal synonym wording. |
| PopDAM (direct 3) | 3 | 1/3 | `3/3` semantically correct; both frozen misses failed only on literal phrasing regexes. |
| DesignFlow (baseline 2, direct 2, sqlite 2) | 6 | 0/6 | Two direct reviews held on real-versus-synthetic taxonomy collisions; one baseline omitted files and one held on missing offline live checks; one SQLite workbook had row omissions plus one unexpected row and one placed a readme sheet first ahead of the data sheet. |
| Continuation total (baseline 4, direct 11, sqlite 6) | 21 | 10/21 | Baseline `1/4`, direct `6/11`, SQLite `3/6`. Index again showed no advantage over direct lookup. |

A multi-model design review across Antigravity Gemini 4 Neon High, Gemini 4
Carbon High and Codex `gpt-6.3-astra` medium (GLM 5.4 high and DeepSeek stalled
past ten minutes and were dropped; Muse returned an invalid model ID) drove
five toolkit fixes verified across Windows PowerShell, Windows Git Bash and
Ubuntu Linux: verified project-scoped indirect DesignFlow matching (raising
paraphrase retrieval from `13/15` to `15/15` on both direct and SQLite engines
within 3,054 bytes, with `0/5` negative false positives), independent reviewer
packet wiring in `ai-second-opinion review` plus post-metadata 12 KB budget
enforcement, an opaque pending-note recovery notice preserving `d59619b7`
company-authority pinning, trusted-installation-only Git Bash discovery on
Windows, and distinct stale-checkout versus revoked-access reporting.

Locally on edge-dev4, the preserved five Item Master commits through `93bf8375`
passed 18/18 real-XLSX tests and 7/7 read-only live dual-source workbooks
against read-only production mirror tables and the live ColdLion API (valid
assignment, valid creation, duplicate, forbidden division-category, unused MG01
code, concealed hidden row, and unverified licensed property). The shared
sandbox still carries 14 unrelated files from an active concurrent issue, so
Item Master remains unshipped and Stage 2/5/6 live proof stays open.

## Independent review and application controls

The original synthetic reviewer files lack the actual application's Policy sheet and column contract. Preserve results against their original criteria but treat the positive approval criterion as contested. No retrospective relabeling. The independent evaluator then froze two new workbooks using the actual template and fictional complete source feeds. Only one required parent cell changed between them. The application checker independently classified the two fixtures. Fresh Codex reviewers approved all three valid runs and rejected all three missing-parent runs. Accepted output rows, headers and order matched exactly. All six opened both feeds, although evidence of full feed contents and destination role was incomplete. No real destination or production write was used.

The separate [deployment and recovery record](../../evals/bakeoffs/repo-knowledge/README.md) covers the actual CRM interface with synthetic requests, the two-host interruption experiment, the PopDAM identity check and the Oracle partial-invoice control. Test setup and application results do not establish unattended production protection.

A later authenticated CRM check inspected the deployed workbook in memory
at 7c8897c8. The export matched the independently eligible set with no
missing, unexpected or duplicate entries. The authenticated importer
recognized the unchanged export and rejected a pasted excluded contact
before confirmation. The browser permitted no contact writes. In the
DesignFlow sandbox, five read-only checks sampled 500 returned rows. All
matched their selected divisions, and reloading restored the initial
selection. This measures the existing Item Library, separate from the
unreleased workbook checker.

The authenticated PopDAM Library at 4804da74 presented two separate
licensor identities. Selecting each returned a nonempty property list
with no entries belonging to the other. Mutations, protected media
and downloads were blocked. The approval-portal exception was verified
from the governing rule only. Oracle's separate engineering check used
synthetic order lines, without accessing employee operations content.

## Evidence archive

The restricted evaluator archive for [#3625](https://github.com/popcre/ai-devops/issues/3625)
contains 55,633 entries checked against individual SHA-256 digests on
readback. The archive SHA-256 begins `4c8f4d9252539a28` and remains immutable.
A separate read-only supplement archive (`3,878` entries, SHA-256 beginning
`192e5cc85da40737`) preserves the 18-run matched DesignFlow experiment and the
21-run Antigravity continuation cohort outside the original archive. Both are
local owner-only copies outside subject views. Cross-host recovery is unproved.

The original freeze digest starts with `ded2d8c70a84a22a`. The separate paraphrase freeze begins `db22509271d45ee4` and the real-template pair begins `9610af15bf7d9f94`. Keep only aggregates and integrity references in this public register.
