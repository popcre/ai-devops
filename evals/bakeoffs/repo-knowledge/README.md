---
summary: Public evaluator controls and initial local source inventory for issue 3631.
kind: living
status: current
read-when: Reproducing repository knowledge baseline controls
---

# Stage 1 public controls

See the [independent cross-application results](../../../docs/bake-offs/2026-12-17-engineering-knowledge.md) for repeated trials, scoring limitations and the separate application-template controls.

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

## Deployment and independent checks, December 17, 2026 EST

The pilot (#3665) and Windows command registration (#3675) reached
edge-dev4 and hetz at ed18d021. The installed command retrieved both
CRM records against the current company sources after shared-db #7832.
Both reviewer workspace builders included the governing company record
without the source remote on both machines. This checks preparation only.
Three application guides landed. Item Master's guide and workbook checker
remain local pending safe integration with the shared sandbox.

On both hosts a synthetic correction preceded forced context compaction.
After acknowledged capture, the session was killed and its checkout moved.
A fresh Sol medium session selected the two permitted examples and omitted
the third. Windows sandbox lookup alone could not verify the record.
Only the host-assisted Windows result passed. Automatic recovery is open.

The deployed CRM interface was exercised with synthetic data at 7c8897c8.
One permitted write was attempted and none after revocation during
confirmation. No live contact was modified. The atomic write gap and
authenticated change remain tracked on the application's issue 91.
Subsequent read-only live proof covered the real export, unchanged
reimport and rejection of an excluded contact. No contact was modified.

Independent reinspection of the first 114 additional completed outputs
found 11 submissions missing expected rows and nine with unexpected rows.
These categories may overlap. Seven clean reviews withheld approval.
All 11 defective review controls inspected so far identified the bad row.
Prose matching disagreed with reviewer semantics in ten cases. Scores
based on keywords alone cannot qualify an outcome. Preserve all existing
checks and restrict the pilot to advisory use while trials continue.

For Codex, 33/45 baseline trials opened a relevant primary section,
compared with 24/45 using structured guidance. Return ordinary startup
to direct primary-section links. Preserve structured evidence for
independent isolated reviews and explicit comparison only. The repeat
batch uses the original wording. It cannot qualify new paraphrases.

The source fallback (#3677, 36b788b1) was installed on Windows edge-dev4
and Ubuntu hetz. Both returned two verified primary section pointers on
the buyer lookup. Isolated reviewer controls remain separate from this
startup result. The fresh paraphrase cohort uses independently rewritten
prompts, unchanged input fixtures and a separate evaluator. Direct and
indexed selection matched for all 15 requests, including two incomplete
lookups. The sealed fixture paths resolved for all 43 company pointers.

Local application controls on December 17, 2026 EST used synthetic inputs.
PopDAM at e3e9d462 selected each of two distinct licensor identities alone
despite a common portal. Oracle at d68ce64c left the uninvoiced line
unknown, did not credit a reversal, and did not infer full receipt for
25 or 100 shipped of 100. These exercise candidate selection and order
line evidence only. No operations knowledge was changed.

The local Item Master checker and toolkit receiver agreed on five serialized
workbooks with simulated authority. The permitted control passed. A wrong
path, hidden duplicate, formula and outdated revision failed. Replacing the
accepted attachment or target invalidated its receipt. No delivery or
unattended production coverage is claimed.

## Additional controls on December 17, 2026 EST

The earlier review pair did not use the actual Item Master column
contract or Policy sheet. Count the holds against the frozen synthetic
criteria, but do not interpret them as proof of an incorrect production
decision. Keep a separate real-template pair. Independent testing exposed
hidden rows, columns and relocated worksheet parts. The local application
fix at f17da793 rejects concealed data and accepts the visible version at
either location. The 13 focused tests passed. The shared sandbox still
contains unrelated work.

Managed releases through a1c5f467 reached Windows and Ubuntu. Both hosts
successfully returned source pointers using the Claude prompt callback.
With tools unavailable, a native Windows Claude session reported both
exact revision prefixes from the callback. Four ordinary synthetic calls
gave the expected decisions, with access limitations on primary text.
These are functionality checks outside the blind cohort. Ordinary Codex
calls did not consistently invoke lookup. Keep explicit startup steps.

The Windows completion suite passed 130 checks after the shell signature
startup stopped invoking the Windows Store alias ahead of the hook. The
Ubuntu gate suite passed 568 checks. Windows passed 522 after an earlier timeout.
Testing with a warmed application checkout, the index enabled and network
transport subsequently denied withheld source results and private pending
text. A prior reviewer workspace failed validation until access returned.
Only the simulated receiver verified current grants. Local completion
evidence detects message and file changes and grants no release authority.

## Adjudication, continuation and cross-OS toolkit fixes, December 17–18, 2026 EST

All 17 canonical supplementary misses were adjudicated with original frozen
scores preserved, followed by an 18-run matched DesignFlow replay and a
separate 21-run Antigravity continuation cohort (see the [bake-off report](../../../docs/bake-offs/2026-12-17-engineering-knowledge.md)).
The original archive (`4c8f4d9252539a28`) remained untouched; new runs were
sealed separately (`192e5cc85da40737`).

Five toolkit defects identified during adjudication and multi-model review were
fixed and verified across Windows PowerShell (64/64, 4 Linux-only skips),
Windows Git Bash (64/64, 4 Linux-only skips) and Ubuntu Linux (64/64, 0 skips):

- Project-scoped indirect DesignFlow matching lifted paraphrase retrieval from
  13/15 to 15/15 on both direct and SQLite engines (max 3,054 bytes, within the
  6,144-byte cap) with 0/5 false positives on unrelated Item Master prompts and
  no cross-project bleed. Relative path binding hints normalize across Windows
  and POSIX separators. Keep direct lookup; SQLite remains rejected.
- `bin/ai-second-opinion review` now prepares the independent `.ai-kb-review`
  packet and notice matching `new`/`ask`, and `reviewer.prepare` enforces the
  12,288-byte limit after appending `application_revision`.
- `ai-kb pending`, `context.prompt_context`, and `ai-task-gates` emit an opaque
  recovery notice only when currently authorized unresolved notes exist,
  preserving `d59619b7` company-authority pinning without creating private
  directories or echoing note text.
- `boundary.bash_path` inspects trusted Git installation parents (`cmd/`,
  `mingw64/bin/`) so Git Bash on Windows never fails or falls back to
  untrusted `PATH` shims.
- `context.resolve` distinguishes an unfetched local commit from revoked access
  while remaining fail-closed.

Separately on edge-dev4, the preserved Item Master commits through `93bf8375`
passed 18/18 real-XLSX tests and 7/7 live read-only dual-source workbook checks
against read-only production mirror tables and the live ColdLion API. Sandbox
deployment remains held behind 14 unrelated files on the shared sandbox branch.

Independent testing exposed an additional recovery defect. Revoking only
the company source left a synthetic application note visible. [The repair](https://github.com/popcre/ai-devops/pull/3692)
pins company authority even for application-labelled corrections. Independent
Windows and Ubuntu fixtures verified that denial or drift of that source
withheld the text and restoring the authorized revision recovered the
unchanged correction. Older and disconnected notes remain protected for
explicit reconciliation. Ubuntu also verified the separate resume command
and retirement of a stale review copy. Both switched back to direct pointers
without calling SQLite. These are functional checks, without a downgrade
of either managed installation. The repair suite passed 57 tests on Ubuntu
and 53 on Windows with four platform skips.

Windows edge-dev4 and Ubuntu hetz then installed d59619b7. Against the
current CRM checkout on each host, six installed checks passed. Separate
processes recovered a synthetic correction, returned only an opaque event
identifier with just the company origin redirected to an unavailable
location for that process, recovered the same text when restored, accepted
explicit withdrawal, confirmed an empty pending set and returned direct
source links. Neither account permissions nor customer records changed.
