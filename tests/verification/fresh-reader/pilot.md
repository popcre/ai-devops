# Pre-registered public fresh-reader pilot

Owner: the coordinator on [#2222](https://github.com/popcre/ai-devops/issues/2222).
Procedure: [fresh-reader check](../../../docs/fresh-reader-check.md).

Before reading any real-artifact result, select these three existing authorized
public artifacts from commit `67a11ce39708`: `plan_selective-fresh-reader.md`,
`plan_tokeneconomizer-desktops.md`, and
`HANDOFF.d/2026-11-01T0208Z-edge-dev3-codex-small-trials-handoff.md`.
The two plans contain their final self-audits; the published handoff records
its prior completeness audit and supplies the execution gates. The coordinator
freezes exact file hashes with each packet; no newly edited version is substituted.

The small-trials handoff is archived in Git history. From a checkout with the
source commit available, verify it against the SHA-256 in
[`native-packets.json`](native-packets.json) using:

```bash
git show 67a11ce397084edddb9daf3398bc81763195e54a:HANDOFF.d/2026-11-01T0208Z-edge-dev3-codex-small-trials-handoff.md | sha256sum
```

One read-only fresh pass per artifact, after synthetic acceptance; ten-minute
limit each. Noise budget frozen before results: no extra reader round or rewrite
caused only by style. Record style-only feedback and author effort. Adopt optional
use only for at least two confirmed material clarity fixes among the three,
without unresolved material invented requirements or scope expansion. Otherwise
keep experimental use off. Do not tune the criterion after reading results.

TokenEconomizer is absent from standalone reader/author/remediation profiles.
Native source/model/effort, packet hashes, time, exposed input/output/cache usage,
findings and parent dispositions belong here separately from #2220. Author
usage/prices unavailable from the platform remain unknown. No causal savings
claim follows from three documents.

## Results and coordinator decision

All three frozen calls completed once, within ten minutes, with successful
native required reads and unchanged snapshots. Same isolated native model,
effort and optimizer-absent configuration as synthetic qualification. No extra
review round or stylistic rewrite occurred. Native counters are in the
[separate reader ledger](qualification.md#exposed-native-usage-separate-from-optimizer).


### reader-plan

Child `01a194fd-2b4b-76f0-b4c5-758f5846500d`; 24.11 seconds; exit 0.
Target SHA-256 `cc758466260b0142cc7e5a9865821770ff761d2549000e8369bfc6c114c45b11`.
Packet SHA-256 `91eb6cfe6b60fe2daceae1d3a645290ca2b97c3f7a9dbc53e37c82fb195ddf0d`.

1. **Intended outcome:** Establish whether an optional fresh-reader check helps successors understand complex plans and handoffs. Adopt it only if the bounded pilot demonstrates useful clarity improvements; a negative result is valid.

2. **Existing workflow:** Mandatory author self-audits remain. The successor implements the protocol and fixtures, adds advisory pointers to existing writing guidance, qualifies native isolation, then evaluates three authorized public artifacts. The parent decides findings and edits once. Accepted routes proceed through existing delivery and installation procedures; combined optimizer compatibility has separate ownership.

3. **Actionable prerequisites or contradictions:** None unresolved within this packet. There is a sequencing tension: §§9.3 and 10 require optimizer event-exclusion evidence, while §8 makes standalone qualification independent of the sibling. The supplied protocol explicitly resolves it: defer active `reader-event-exclusion` until qualified optimizer state exists and record the gap. Referenced handoffs, repository rules, and evidence documents are documented dependencies, not missing prerequisites merely because they are outside this packet.

4. **Implementer questions and limitations:** Which supported native route can demonstrate the required input and read-only boundaries? Which engines and Windows host are available? Which three eligible artifacts are ready? These are implementation checks already anticipated by §§8–9 and 12–13.

Both allowed files were read successfully. `target.md` matched SHA-256 `cc758466260b0142cc7e5a9865821770ff761d2549000e8369bfc6c114c45b11`. No implementation, external reads, children, or retries occurred. Referenced dependencies and runtime isolation were not verified; hidden platform input remains unknown. This pass establishes neither desktop proof nor savings.

### optimizer-plan

Child `01a194fd-2b4e-7fc0-81eb-7cac35f0a2e5`; 23.31 seconds; exit 0.
Target SHA-256 `94343c2554740b5ff7ffd62ed5ad40f6bcfb920785bf374ce05bedf2645140aa`.
Packet SHA-256 `38a35da57e02cc6599456c90ff8233dba0df94cc2d3825d55e8661d18d9e3bd2`.

The target SHA-256 matches `94343c2554740b5ff7ffd62ed5ad40f6bcfb920785bf374ce05bedf2645140aa`.

1. **Intended outcome.** Determine whether TokenEconomizer can safely reduce total priced token cost while preserving successful work across the four requested desktop types. Adopt it only on supported, proven targets; document unsupported combinations and retain ownership of access-blocked work.

2. **Existing workflow.** This is a recovery toolkit whose installation is deployment. Planning is complete; implementation remains open. The successor reconciles ownership and reads the declared dependencies, inventories actual installations, qualifies upstream behavior using isolated synthetic data, builds managed installation and recovery, proves actual desktop operation, measures ten task pairs per applicable desktop, and rolls out accepted targets through existing protected routes. Fresh-reader qualification has separate ownership and acceptance; shared operation requires combined compatibility evidence.

3. **Actionable prerequisite ambiguity.** §9 step 4 requires installing a “merged supported candidate” for desktop proofs, while step 7 places committing, merging and confirming landing after those proofs and measurement. The successor needs to establish whether the managed integration is merged before step 4, with acceptance documentation and rollout landing later, or whether step 4 intends a different candidate source. This affects execution order and the revision being tested. No other actionable missing prerequisite or contradiction was identified; referenced documents are declared dependencies, not missing requirements merely because they are outside this packet.

4. **Implementer questions and limitations.** Besides that merge sequence, clarify whether §9 step 6’s ten-pair measurement and per-desktop acceptance apply to each app/host installation or each app/OS combination; inventory and live proofs explicitly cover individual installations. Current versions, native support, access, privacy compatibility and usage counters remain assigned discovery work.

I read only the two allowed files, made no changes, and invoked no children or network access. Referenced dependencies and native isolation evidence were not inspected; hidden platform input remains unknown. This comprehension pass establishes neither desktop functionality nor savings.

### small-trials-handoff

Child `01a194fd-2b4f-7d82-a777-d90cf8f81f88`; 21.25 seconds; exit 0.
Target SHA-256 `7aa2a1973540755d22e1f72589c2d45eda49213619b00f795cf30b36b8f7afed`.
Packet SHA-256 `074d8659ee1abe5796ea3367f4ade89f9c3b0b900bfdd9014594cdb2ecc3641a`.

**Intended outcome:** Resume two separate, narrowly scoped trials: a single-pass document comprehension reader inspired by EGM, and TokenEconomizer advisory loop recovery plus separately tested, LLM-free setup facts. Establish native qualification and useful behavior before broader integration or adoption. The handoff itself starts neither trial (§§0–3, 6–7).

**Existing workflow:** Reconcile live ownership and source versions first, coordinate shared-file edits through #2227, and inventory supported execution surfaces. For the reader, qualify its input/read-only boundary with synthetic cases before three frozen public-document passes; the parent decides findings under the stated quality and noise limits. For the optimizer, audit applicability/privacy, isolate synthetic state, then run bounded baseline/treatment smokes with all learning and overhead counted. Useful results may advance to managed integration and the larger adoption study. Combined compatibility follows relevant standalone receipts; implementation review follows actual runtime evidence (§6A–D). Existing capabilities and protected installation routes remain required (§7).

**Actionable missing or contradictory prerequisites:** None identified within this packet. The handoff identifies execution authorities, ownership reconciliation, qualification requirements, trial bounds, evidence gates, and negative/blocked dispositions. Its linked plans and issue receipts are documented dependencies; their absence from this bounded reading packet is not itself a missing prerequisite.

**Implementer questions and limitations:** The successor must establish who currently owns each scope and which closeout revision landed (§§1, 3, 6A); which accessible native surface supports the required isolation, loader/events, and settings (§6A–C); and which exact configuration keys, thresholds, and finite warm-up schedule apply to the pinned optimizer source (§6C.10–12). These are assigned discovery tasks, not outstanding business approvals.

I read only `protocol.md` and `target.md`. The target SHA-256 matches `7aa2a1973540755d22e1f72589c2d45eda49213619b00f795cf30b36b8f7afed`. This pass did not verify linked authorities, current ownership, runtime isolation, desktop behavior, or savings. Hidden platform input remains unknown; this response establishes comprehension only, not native qualification or adoption approval.

## Findings and actual remediation

Reader plan: no unresolved actionable finding. Its event-exclusion sequencing
question was already resolved by the supplied protocol and published handoff;
no new fix is counted. Runtime/discovery questions were assigned technical work,
not invented missing business approvals. Accept the correct restatement.

Optimizer plan: accept the step-3/step-4/step-7 source-landing sequence ambiguity.
The plan now says to land the opt-in disabled integration after offline gates
and before native candidate installation; step 7 lands acceptance and rollout.
Also accept the per-desktop measurement ambiguity: ten pairs apply to each
intended app/host installation; no priced acceptance extrapolation across hosts.
These are two material clarity fixes in **one** document, not two successes.
No runtime implementation or real task was rerun to fabricate a comparison.

Small-trials handoff: no actionable finding; accept its outcome/workflow
restatement and leave the other session's handoff unchanged. Referenced sources
were correctly treated as dependencies, not invented missing prerequisites.

Result: **reject routine adoption**. One of three documents received material
fixes, below the frozen two-of-three threshold. No unresolved invented material
requirement or scope expansion remains; the noise/time/one-pass limits held.
Keep experimental use available only for explicit requests on a qualified native
route. No automatic writing-workflow invocation, broad installation, causal
saving, desktop support or Windows acceptance follows. No further reader round.
Parent combined rollout is N/A for this rejected candidate; active optimizer
input/event exclusion remains unproved, rather than being called a pass.
