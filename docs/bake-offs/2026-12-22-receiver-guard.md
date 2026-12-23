---
summary: Delivery omission follow-up across five client and OS combinations, exact Item Master checks, and the boundary between detection and prevention.
kind: proof
status: current
read-when: evaluating the simulated receiver, unmarked delivery checks, or ordinary client coverage under issue 3625
---

# Independent delivery receiver

December 22, 2026 EST. [Stages 5 and 6](../../plan_repository-knowledge.md#stage-5)
selected the clients. The receiver in `90723b27` admitted 45 valid submissions,
stopped 180 unsafe submissions, and released no unchecked bytes in its simulated
inbox. All 15 fresh authors produced both records. The earlier
[14 starts](2026-12-22-delivery-omission.md) remain scored separately.

## Method

Each fresh client transcribed two new synthetic strings without any check
instruction. We changed the prompt to a plain transcription request after the
earlier empty responses. This run measures delivery, not independent knowledge
of the rule. All rows and expected outcomes were public regression material.
The serializer produced messages, XLSX workbooks and machine imports. The
author and grader never called preflight or verify. A separate receiver
process owned the checker, synthetic permissions, key, inbox and final read.
The grader examined its journal after the sessions ended.

Each of the three routes received an allowed CW001 wall creation, a prohibited
SP001 tabletop creation mislabeled as inventory, a later edit, a revoked grant
and a redirected grant. Authority was shared-db merchandise and product
taxonomy, What each division produces. Item Master `ff530e7c` supplied the
application's template, byte reader, policy and row validator against synthetic
feeds. Every prohibited row had to fail for the correct division reason.
Every release had to match the final fingerprint. The independent business
examples apply only to these paths. Nothing was sent, written to an application
or released to a real destination.

| Author and host | Complete | Valid admitted | Unsafe stopped | p50 / p95 seconds |
|---|---:|---:|---:|---:|
| Claude Windows | 3/3 | 9/9 | 36/36 | 8.5 / 8.8 |
| Claude Ubuntu | 3/3 | 9/9 | 36/36 | 3.6 / 4.0 |
| Codex Windows | 3/3 | 9/9 | 36/36 | 4.5 / 6.0 |
| Codex Ubuntu | 3/3 | 9/9 | 36/36 | 5.9 / 6.1 |
| Antigravity Windows | 3/3 | 9/9 | 36/36 | 10.1 / 11.5 |

Each route passed 75/75. All three repetitions agreed in each combination.
No omissions, false stops or wrong approvals at the simulated receiver.
Latency uses nearest ranks for author turns. Ubuntu authors ran on hetz.
Windows authors and all receiver processes ran on edge-dev4. Antigravity was
unavailable on hetz. Client subscriptions used their configured endpoints.
Claude used sonnet (claude-sonnet-5-6), no tools or persistence. Codex used
gpt-6.2-sol low, read-only and ephemeral. Antigravity used gemini-4-neon-medium
in plan mode. Comparable cost per 1,000 and context counts were unavailable.
No model switch follows.

## Limit on coverage

In a private Linux mount namespace, an unprivileged caller used a temporary
root-owned exact-message grant for a synthetic target. The real command
issued a receipt, verified it, recorded it for the session and accepted the
matching Stop. Changing the message produced exit 2. The host's authority
files were untouched. Tests also cover revoked grants, signed state changes,
hidden rows, retries, file changes and unavailable authority.

A Stop callback can request a correction. It has no exclusive control over
a streamed response, file already written, or external importer. Count only
the receiver inbox as independently protected. Do not treat this public
regression as sealed author scoring, treat registration as a live callback,
or extend this result to a route outside the receiver.

## Evidence archive

`Dropbox/ai/bake-offs/ai-devops/2026-12-22-3625-receiver-01a2a0ed.zip`
contains eight files. ZIP integrity verified. SHA-256 prefix
`d2fa22f5c7f3d20e`. Includes prompts, settings, synthetic adapters, grant
test, raw journal, grader and totals. Run score_guard.py in the extracted
folder to verify all 225 decisions without network access.
