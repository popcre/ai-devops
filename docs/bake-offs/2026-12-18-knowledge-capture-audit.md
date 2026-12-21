---
summary: Traces 390 discoveries from 31 real AI sessions to today's documents to show where knowledge is lost.
kind: proof
status: current
read-when: Ordering capture, reminder, expiry or promotion work under issue 3625
---

# Where does knowledge from real sessions go?

Step one of the [capture audit](../../plan_repository-knowledge.md#capture-audit).

## Sample and method

245 substantial sessions ran on edge-dev4 in the 14 days to December 18, 2026
EST. A fixed random seed picked 32, weighted toward compacted ones (19 of 32).
One personal session was excluded. Claude Haiku listed up to 15 discoveries per
part of a session, then a second Haiku session searched current default-branch
Markdown across eleven repositories plus local AI memory. Issue and pull request text
was not searched. Private text stayed local and in the vault.

## Results

| Group | Items | Complete in a guide | Complete anywhere | Partial | Absent |
|---|---:|---:|---:|---:|---:|
| All discoveries | 390 | 14% | 30% | 57% | 13% |
| Owner rulings | 49 | 20% | 35% | 55% | 10% |
| Traps and fixes | 76 | 7% | 16% | 59% | 25% |
| Written to a document in the chat | 59 | 47% | 66% | 29% | 5% |
| Written to an issue or pull request | 93 | 11% | 29% | 57% | 14% |
| Written only to a handoff | 39 | 3% | 23% | 62% | 15% |
| No save seen in the chat | 146 | 8% | 18% | 65% | 16% |
| Unsaved when a later compaction hit | 88 | 5% | 20% | 70% | 9% |
| All others | 302 | 17% | 33% | 53% | 14% |

- 15% were labelled temporary.
- About 12 discoveries per sampled session, with eight sessions at a multiple
  of the 15-item limit. At about 20 such sessions a day on this computer, expect
  some 250 candidates a day before filtering.

## Hand check

- Of 16 random partial matches, about ten only shared the topic. "Partial"
  therefore understates loss.
- Of 25 random absent items, about ten looked worth keeping for future sessions.
  The labeller called too many one-time events lasting.

## What it means

1. Placement is the main gap. Knowledge written to a document during the chat is
   far more often complete today than knowledge left in an issue, handoff or chat.
2. Compaction is not the main cause. Items unsaved when it hit were absent less
   often than the rest, though fewer of them reached a guide in full.
3. Unfiltered capture would flood the library. Filter and merge before adding volume.

Build order for Stage 8: retention and authority rules with direct recording into
the owning guide, then duplicate search and batching, then a reminder at the moment
of a ruling or fix. A pre-compaction save comes last.

## Limits

One computer, one run and one small model for both labels and search. The lead
checked samples alone. Unmeasured: whether saved knowledge was later applied,
the recording agent's own label against this one, duplicate rate and promotion effort.
These stay open in the audit.

Cost was about $16, reported by the client.

## Evidence archive

`Dropbox/ai/bake-offs/ai-devops/2026-12-18-knowledge-capture-audit.zip`
(migrated from 1Password `vibe_coding` document `y5b2ixbn36xrj2fwjqc4hl77bq` on
2026-12-21; 106 files, 580,060 bytes, SHA-256 prefix `c39bbc1933583f59`,
integrity and hash verified).
