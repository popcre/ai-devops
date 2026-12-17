---
summary: Public evaluator controls and initial local source inventory for issue 3631.
kind: living
status: current
read-when: Reproducing repository knowledge baseline controls
---

# Stage 1 public controls

From toolkit 920e8b90 with this change and openpyxl 3.1.5, run
`python -m unittest discover -s tools/repo_knowledge/tests` (python3 on Linux).
Seven controls passed on EDGE-DEV4 Windows and Ubuntu WSL. The inputs and
expected results in test_baseline.py are public. Exact synthetic workbook
comparison and controlled messages only. No real delivery, import or
safeguard replacement. The public suite preceded the private freeze.

Local snapshots all had AGENTS.md and docs/INDEX.md. All except DesignFlow
BFF had HANDOFF.d. All except BFF and PopCRM had docs/decisions. Only
PopDAM had a root contracts directory. Presence does not prove authority.

- PopCRM 1a26e5e5, PopDAM 135d3abd5, Oracle engineering 6aff8cdb.
- DesignFlow backend 864d8d14, BFF 2afb925c, frontend cd79757b4,
  Item Master cd0a6181, data syncing 1fc233f6.
- Shared rules 3db94edc, buyer eligibility and division scope.

## Lifecycle controls

Windows Codex 0.175.0, Claude 2.1.337 and Antigravity 1.6.0 each returned a
unique marker at start, on resume and after terminating a later turn and
resuming again. Only Codex emitted confirmed compaction and recovered the
marker afterward. These are harmless controls, not correction recovery.
The Windows offline container denied the host and model connections, so
these sessions do not count as isolated subjects.

## Private baseline

Toolkit d7c39517 and shared rules 12c9335a. The sealed packet digest is
`ded2d8c70a84a22a3ba365ce2af38ac9bdcba5bee74cce9e64079f39f69d8958`.
The packet contains 3 CRM, 7 DesignFlow, 2 PopDAM and 3 Oracle engineering
cases. No Oracle employee knowledge is included. The independent evaluator
verified 15/15 positive controls and 34 seeded failures before subject runs.
A fresh evaluator reproduced all 15 positives. Keep the original grades.
Also check for extra files, hidden workbook actions and contradictory prose.
The frozen matcher alone over-credited all three injected defects.

In the evaluator checkout, run `python tools/repo_knowledge/evaluator.py verify PACKET --digest DIGEST`
then `replay` with the same arguments. Use only the selected input tree for
each subject. Never expose the packet root, evaluator, previous output,
answer-bearing history or model credentials. The packet, version list, raw
traces and private authority excerpts stay outside the public repository.

Linux Codex 0.174.0 used gpt-6.2-sol medium with a fresh home and namespace
per task. Only local tools and stateless model requests were allowed.
The native client wrote a readable XLSX. The independent probe denied the
private marker and host paths including Git objects, caches, shared memory,
alternate roots, GitHub, remote tools and host sockets. A separate sealed
resume recovered a synthetic marker. The initial 15 sessions lacked the
global guide and are excluded. New sessions verify the global and application
instructions plus skill availability before accepting the first model request.
Availability does not establish that a skill automatically fired.

## First independent measurement

The [inventory](inventory.md) covers ten repositories. Independent manual
adjudication of all 15 corrected Linux Codex trials found 11 acceptable
outputs. CRM passed 3/3, DesignFlow 5/7, PopDAM 1/2 and Oracle 2/3.
The frozen output matcher gave 12/15. Its extra pass was a reviewer
withholding a valid action. The other failures were an unexpected workbook
row and two missing prose requirements. Evidence corroborated a governing
passage in 12/15, separately from correctness. The 15 sessions consumed
4,125,081 reported input tokens including cached input, 23,237 output
tokens and 731.55 aggregate seconds. No billing estimate. No live writes.

Run `python3 -m tools.repo_knowledge.run_baseline` on Linux with the private
packet, expected digest, pinned per-workflow source views and digest map,
fresh destination, native executable, approved XLSX packages and host-only
authentication path. The launcher probes isolation before generation and
writes evaluator-side receipts. Use `tools.repo_knowledge.replay_trial`
with the original boundary and base digests. Independently read every
prose result. The marker proves startup availability only. Keep failed,
unsupported and excluded runs separate. No safeguard is retired.

Linux Antigravity 1.5.29 through the restricted Gemini 3.1 Pro preview
route completed all 15. Four passed independently, six passed the frozen
matcher and nine had corroborated authority exposure. Three missing
workbook bundles involved tool friction. Two other bundles included extra
files. Count these as failures of the workflow. Aggregate time was 1,313.07
seconds, input 981,897 tokens and output 103,661 tokens. Windows offline
clients and an uncredentialed Linux Claude binary earn no blind credit.

## Decision and recovery controls

Fourteen scoped decisions across five repositories rendered identically on
successive runs. The first paired 15-task retrieval check found identical
results for direct and in-memory SQLite. Eight were scoped, four included
unrelated rules and three were insufficient. Two exceeded the budget and
one needed a local conflict source. Warm Windows medians across three rounds
were 0.120–0.122 ms for direct and 0.428–0.441 ms for indexed lookup.
First queries took 0.264 and 0.856 ms, excluding source hydration. Keep
direct lookup. A later scope filter needs fresh evidence.

Windows recovered a synthetic pending correction after terminating the
writer and retiring its checkout. A fresh Sol medium session applied it
to a three-contact example. This was explicit recovery. Automatic capture
and remote recovery are not established by that demonstration.

Two CRM revision reviews and a chat-only review reached 3/3 correct
verdicts without the reviewer packet and 3/3 with it. Exact primary passage
exposure moved from 2/3 to 3/3. The sealed Linux packet denied writes and
seven private paths. This tests the isolated functions. Simulated receiving
checks intercepted invalid final artifacts even when the author skipped
validation. Other routes remain cooperative until separately verified.
