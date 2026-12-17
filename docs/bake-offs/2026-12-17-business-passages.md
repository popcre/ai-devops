---
summary: Staff phrase retrieval across 30 POP questions, comparing whole topics, section links and filtered passages.
kind: decision
status: current
read-when: maintaining business-rule navigation or evaluating the retrieval stage of the repository knowledge pilot
---

# Finding a business passage

Albert requested this comparison. For [#3625](https://github.com/popcre/ai-devops/issues/3625)
and its [retrieval stage](https://github.com/popcre/ai-devops/issues/3634),
use the [canonical task map](https://github.com/popcre/shared-db/blob/main/docs/business-rules/application-map.md)
as the business source. Keep dated authority there. Recheck against main before
using a mirror. This exercise does not satisfy the pilot's independent blind evaluation.

## Method

Shared-db bd8777405 includes the contract pointer from #7806. Compare with
[the section map](https://github.com/popcre/shared-db/pull/7809). Thirty
author-written English staff questions cover all live business subjects,
including both ERP parts. Exclude audit history, application-only navigation,
private rows, live values and answer generation. Each has a manually selected
search phrase and a file plus heading checked against the source.
During validation we narrowed lifecycle approval to physical sample approval
and reran every arm with the same corrected set.

Match a literal case-insensitive substring in the task column, return all
matching rows for inspection, expand every link in the first matching row for
repeatable scoring. In actual use check intent and follow relevant links
across rows. The baseline loads the old map and whole linked topics, following
the ERP directory to the relevant part. Credit it even if the expected heading
is merely present. The other arms read topic introductions, parent context
and linked sections through the next peer or ancestor. Require the exact
destination among the links. A missing result counts as a miss. Two baseline
phrases missed on negative quantities and division scope. No fallback search
charged. The expanded full map and filtered map use identical links.

## Results

| Retrieval | Hits | Misses | Execution errors | Repeat agreement | Mean tokens | Local p50 / p95 ms | API cost per 1,000 |
|---|---|---|---|---|---:|---|---|
| Old map and topics | 28/30 | 2 | 0 | 30/30 | 6,229 | 0.14 / 0.29 | $0 |
| Full map and sections | 30/30 | 0 | 0 | 30/30 | 6,567 | 0.25 / 0.51 | $0 |
| Matching rows and sections | 30/30 | 0 | 0 | 30/30 | 692 | 0.22 / 0.45 | $0 |

Two local Python passes on Windows. Times measure in-process retrieval only.
Count returned Markdown with tiktoken 0.14.0 o200k_base, excluding constant
instructions, question, shell startup, follow-up evidence and answers.
No model, provider, reasoning setting or network. The sample guided the map
edits. This measures phrase lookup, not unseen natural-language accuracy or
answer safety. A hit can include more than one relevant passage.
The skill's Bash examples reproduced all 30 results ignoring whitespace.

## Decision

Use matching rows and bounded reads (88.9% fewer tokens). Fall back to the
application row and heading search on ambiguity or a miss. Keep the map as
the phrase index and use normal document indexing for discovery. The
automatic index maintenance script governs database operations. A second
catalog of statuses would risk flattening mixed authority. The measured
result needs no model, embeddings, new installed command, extra contents
lists or subject splits. Exclude audits from routing and respect local
retirement notices. Revisit on misses or recurring oversized sections.

## Evidence archive

Private Dropbox ai/pop-rules-1217-01a2853d.zip contains eight files including
the map builder, baseline and candidate, question/phrase/heading labels,
scorer and three raw result sets with per-question counts and times.
Read back and tested the ZIP. SHA-256 prefix `cd0248ac22f93887`.
Run score1217.py with shared-db at the baseline as working directory and
the extracted files in TEMP. Keep the archive private.
