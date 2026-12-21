---
summary: First test of low-cost models that sort session notes into lasting, temporary and chat-only knowledge.
kind: proof
status: current
read-when: Building note capture, expiry or automatic filtering under issue 3625
---

# Can a low-cost model decide which notes to keep?

Albert asked whether a decision model could sort knowledge accurately without
his ruling on each piece and without a large model bill. The lead chose the
candidates. This is a feasibility check, not approval to deploy a model.

## Sample

72 made-up one-sentence notes, 24 per label, written and labelled by the lead
before any model ran. 14 also state a business meaning. No company records or
transcripts were sent. Real chat notes are messier, and the author of the
labels also wrote the notes, so expect lower scores on real material.

## Routes

- `jev-1.13.0` at `api.typesafe.ai/v1/systemone`, one Choice and one Noul per note.
- ScaleDown `POST /classify`, `reasoning: false`, the same label wording.
- Claude Haiku (the `haiku` alias) through the Claude command line, all notes
  shuffled in one request with shorter label wording. Not a like-for-like latency or cost test.

Each route ran once, so stability is unmeasured.

## Results

| Route | Correct | Useful notes labelled chat-only | Median time per note | Cost per 1,000 |
|---|---:|---:|---:|---:|
| Jev | 70/72 | 0 | 0.08 s | about $0.02, calculated at the recorded $0.042 per million input tokens |
| ScaleDown | 67/72 | 1 | 0.30 s | not measured |
| Haiku | 71/72 | 1 | batch only | about $2.24, reported session cost scaled |

No request failed. Jev was right on all 61 notes where its confidence was at
least 0.8, leaving 11 below that line. Both of its errors kept a chat-only note.

Spotting business meaning was weaker. At 0.5, Jev caught all 14 and wrongly
flagged 8 others. At 0.7 it caught 12 and wrongly flagged 3. Haiku caught 13
and wrongly flagged 12.

## Decision

Jev is the leading candidate for the retention label, with ScaleDown as backup.
Keep uncertain notes instead of discarding them. Do not let any model mark a
business rule settled. Before adoption, repeat the test at least twice on 200
real notes with independently set labels, including long and mixed notes, and
set the thresholds on separate notes. Current Jev settings allow public
repository material only, so a privacy decision must precede real chat notes.

## Evidence archive

`Dropbox/ai/bake-offs/ai-devops/2026-12-18-knowledge-retention-classifier.zip`
(migrated from 1Password `vibe_coding` document `wsrbjpalhogtayx2ysig2s6y5q` on
2026-12-21; 6 files, 17,634 bytes, SHA-256 prefix `ded4870be97d8581`, integrity
and hash verified).
