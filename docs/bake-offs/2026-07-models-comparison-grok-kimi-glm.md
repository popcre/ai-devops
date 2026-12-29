---
summary: July 2026 observed coding-agent comparison of Grok 4.5, Kimi K3 and GLM 5.2 from shared-db work.
kind: archive
status: done
read-when: Only for history of early model comparisons
---

# Grok 4.5, Kimi K3, and GLM 5.2 — observed coding-agent comparison

**Report date:** 2026-07-26  
**Prepared for:** Albert Hazan / POP Creations  
**Evidence base:** supervised work in `u2giants/shared-db`, principally the ColdLion licensor/property correction and cutover Phases 3–6  
**Models compared:** Grok 4.5 through Grok Build, Kimi K3 through Kimi Code, and GLM 5.2 through the isolated Z.ai/Claude Code agent

> **2026-08-17 operational correction:** recent Kimi review failures in delegated
> Windows tasks were execution failures, not model-quality evidence. The restricted
> task could not create Kimi session files under the credential-bearing user data
> directory; relocating only wrapper state did not relocate Kimi state; and a
> foreground wrapper could disappear before saving a later result. When Kimi actually
> ran, its review quality remained strong. Track the permanent fix in
> [`plan_kimi-windows-execution-reliability.md`](../../docs/archive/plan_kimi-windows-execution-reliability.md)
> and [issue #31](https://github.com/u2giants/ai-devops/issues/31). Until that plan is
> complete, treat **Kimi work quality** and **Kimi Windows availability** as separate
> ratings, and run credentialed Kimi calls from the Full Access main task.

> **This file now holds TWO independent field reports on the same three models.**
> They were run on different projects by different supervising sessions, and they
> **do not fully agree** — which is itself the most useful thing in here.
>
> 1. **Report A (below):** ColdLion licensor/property cutover in `u2giants/shared-db`.
>    Concludes Grok is best overall and most autonomous.
> 2. **[Report B](#report-b--designflow-sample-tracking-2026-07-2425):** DesignFlow
>    Sample Tracking adoption across `popcre/designflow-tracking` +
>    `popcre/designflow-frontend`. Concludes **GLM** was best overall and most
>    autonomous, and rates Grok the **weakest implementer** of the three.
>
> Read both before routing a task. Where they disagree, Report B's
> "[Where this disagrees with Report A](#where-this-disagrees-with-report-a)"
> section explains why the task shape — not model quality alone — probably drove
> the difference.

## Executive conclusion

All three models were capable of serious repository work. None was best at everything.

- **Best overall for Albert's vibe-coding workflow: Grok 4.5**, provided another strong model reviews safety-critical work. It showed the best combination of speed, initiative, broad implementation ability, live debugging, and recovery.
- **Best production-code author for dangerous database work: Kimi K3.** Its Phase 4 implementation was the cleanest example of careful, exact, contract-driven execution.
- **Best specialist reviewer: GLM 5.2.** It was the most methodical architecture, SQL, permission, and contract reader, although it sometimes classified operationally important risks as non-blocking.
- **Smartest under ambiguity and changing evidence: Grok 4.5.**
- **Most thorough plan reader before implementation: Kimi K3**, with GLM close behind when acting as reviewer.
- **Most autonomous: Grok 4.5.**
- **Best practical bug finder during a live failure: Grok 4.5.**
- **Best safety checker for an exact data cutover: Kimi K3.**
- **Best architecture and privilege reviewer: GLM 5.2.**

The strongest operating pattern is not to choose one model exclusively. Use the model whose natural strengths fit the work, then have a differently strong model check it:

1. Grok implements broad integrations, automation, and uncertain debugging tasks.
2. Kimi implements high-risk migrations and exact data corrections.
3. GLM reviews architecture, SQL contracts, permissions, monitoring, and evidence design.
4. A second model always checks consequential work before merge or promotion.

## Important limits on this comparison

This is an evidence-based field report, not a controlled benchmark or a claim about permanent model intelligence.

The models did not receive identical tasks:

- GLM implemented Phase 3 and reviewed Phases 5 and 6.
- Kimi reviewed Phase 3 and implemented Phase 4.
- Grok reviewed Phase 4, documented the Phase 5 no-op decision, and implemented Phase 6 plus its live parser correction.

The tasks also differed in difficulty and kind. Phase 4 was a precise, high-risk database linking operation. Phase 6 was a much broader monitoring and workflow integration with live GitHub Actions behavior. Phase 5 deliberately required no programming. Consequently:

- Grok has the largest and richest implementation sample.
- Kimi has the strongest sample for exact database mutation, but fewer observed tasks.
- GLM has the strongest review sample, but less implementation evidence.

Ratings below describe what was observed in this engagement. They should be revisited after several more comparable rotations.

## The work used as evidence

### Phase 3 — GLM implemented; Kimi reviewed

Phase 3 was a reconciliation and decision phase. It had to:

- remain preview-only;
- avoid canonical and source-reference mutations;
- refresh trustworthy DesignFlow evidence;
- create a complete ruling ledger;
- freeze and hash the Phase 4 input;
- preserve the Phase 2B immutability baseline;
- avoid claiming that proposed automatic mappings were human-approved.

The finished work produced a deterministic row-level ruling ledger, correct entity-typed collision handling, frozen inputs, reproducible evidence, and offline tests. A particularly important correction was made to an earlier draft that had treated 542 exact-compatible mappings as already approved. The final Phase 3 state correctly separated:

- 542 proposed mappings;
- two pending NASA mappings;
- the unlinked and canonical-only cases;
- an empty approved input until Albert explicitly approved it.

This phase showed GLM's ability to absorb a large plan and produce structured evidence. Kimi's review role provided the independent safety check before the high-risk linking phase.

### Phase 4 — Kimi implemented; Grok reviewed

Phase 4 was the most exacting data-mutation task in the rotation. It had to link only the approved rows while proving that no canonical records, names, codes, statuses, parents, or UUIDs changed.

The completed implementation:

- consumed exactly 542 approved rows;
- linked 38 licensor rows and 504 property rows;
- attached them to 271 distinct canonical UUIDs;
- preserved all 505 existing DesignFlow source references;
- added 542 ColdLion source references;
- created zero canonical rows;
- left excluded and pending records unlinked;
- rehearsed rollback before committed apply;
- passed repeated idempotency runs;
- locked the approved input by hash, count, distinct count, target environment, and approver;
- rejected malformed JSON shapes and unauthorized browser execution.

The preview apply run was `875109b5-2ac9-41a9-8280-4c4a36f6b639`. Subsequent runs made zero changes and reported all 542 mappings unchanged.

The canonical immutability proof remained stable:

- 26 licensors;
- 256 properties;
- licensor UUID hash `590ea83ea6df1487fcfc1e18b3ef6a0d`;
- property UUID hash `e0e6c36eb02bb2d320c0deaff7aa8f8c`;
- licensor status hash `d9b07759bf80ff227e2fa9bd635d2138`;
- property status hash `f436d4acd79761fedbfc9b5796ac7bce`;
- property-parent hash `7459f6826cc59468779e7ead33ec0edc`.

This was the strongest evidence for Kimi as a careful production-code author. The task rewarded exactness, conservative interpretation, and exhaustive enforcement of a frozen contract. Kimi performed very well on all three.

### Phase 5 — Grok documented the no-op; GLM reviewed

Phase 5 existed only if Albert approved creating new canonical licensors or properties. He approved none. Therefore, the correct implementation was no implementation.

Grok correctly treated “Phase 5 is not needed” as an engineering outcome rather than inventing work. It documented why the create phase was blocked/not needed and preserved the boundary into Phase 6. GLM reviewed that conclusion.

This is a meaningful autonomy signal. Coding agents often feel pressure to produce code even when the plan says the safe answer is no change. Grok did not manufacture schema or data work merely to appear productive.

Because Phase 5 required no programming, it is not evidence of Grok's coding quality. It is evidence of scope discipline and correct no-op reasoning.

### Phase 6 — Grok implemented; GLM reviewed repeatedly

Phase 6 was the broadest task. It added preview-only parallel-run evidence, health monitoring, alerts, GitHub Actions scheduling, forced-failure drills, tests, and documentation. It had to preserve the exact Phase 4 baseline and start a 14-day observation gate without touching production.

Grok's initial implementation was a large vertical slice of roughly 3,180 added lines, including:

- an additive SQL migration;
- live database-computed evidence;
- alerting;
- comparison and health runners;
- preview guards;
- GitHub Actions scheduling;
- forced-failure drills;
- SQL contract tests;
- Node tests;
- verification documentation and a handoff.

GLM's first review was methodical and approved the work with no blockers. It specifically identified:

1. the workflow omitted a static guard test;
2. wall-clock cron-to-job mapping could misroute a delayed schedule;
3. CLI result parsing was best-effort and might fail on real output formatting;
4. several lower-priority maintainability and reporting concerns.

Independent supervision then found two more important design defects that GLM's first review missed:

1. Evidence used a date primary key with an upsert, so a rerun or drill could overwrite a green observation from the same day. That violated the requirement for immutable evidence.
2. The first observation could establish a new baseline from the current database. If drift had already happened, the system could silently accept the drift instead of comparing with the exact Phase 4 baseline.

Grok corrected both promptly:

- observations became append-only UUID-keyed records;
- drills were separated from real observations;
- the exact Phase 4 hashes and counts were pinned on every observation, including the first;
- health checks ignored drills;
- schedule routing used the exact `github.event.schedule` value;
- the missing static workflow test was added.

GLM's second review was stronger and more exact. It approved the corrections, verified the full migration and test suite, and identified one remaining evidence question: the separate licensor and property status hash encodings needed a live preview query because the repository did not contain their original producer query. The live query reproduced the pins exactly.

The initial live GitHub Actions comparison then failed despite the database recording a green observation. The Supabase CLI on Ubuntu rendered JSONB as a Unicode box table containing Go-style `map[...]` output. The runner's fallback parser could not interpret that real format and exited with code 2.

This incident is especially useful for assessing the models:

- GLM had predicted the parser risk, demonstrating good anticipatory review.
- GLM called it non-blocking/low-medium, underestimating its immediate operational impact.
- Grok diagnosed the exact integration failure quickly.
- Grok built a shared strict parser, added exact real-output regression fixtures, supported JSON and the CLI envelope, and retained fail-closed exit behavior.
- GLM reviewed the parser and found a duplicate-key shadowing hardening opportunity.
- Grok immediately added duplicate-key rejection and tests.

After correction:

- normal comparison succeeded with exit 0;
- normal health succeeded with exit 0;
- forced comparison failed explicitly with exit 1;
- forced health failed explicitly with exit 1;
- all four outcomes wrote the expected durable database evidence;
- the schedule was enabled on preview;
- production was never accessed.

This phase gave the clearest view of Grok's breadth, autonomy, and recovery ability, and of GLM's strengths and limitations as a reviewer.

## Comparative scorecard

Scores use a five-point scale and are intentionally approximate.

| Dimension | Grok 4.5 | Kimi K3 | GLM 5.2 | Best observed |
|---|---:|---:|---:|---|
| Reasoning under ambiguity | 5.0 | 4.4 | 4.5 | Grok |
| First-pass code safety | 4.0 | 4.9 | 4.2* | Kimi |
| Broad implementation ability | 5.0 | 4.5 | 4.1 | Grok |
| Database migration exactness | 4.3 | 5.0 | 4.6 | Kimi |
| Plan and handoff adherence | 4.4 | 5.0 | 4.8 | Kimi |
| Architectural review | 4.4 | 4.7 | 5.0 | GLM |
| SQL/grant/contract review | 4.3 | 4.8 | 5.0 | GLM |
| Live integration debugging | 5.0 | 4.3 | 4.2 | Grok |
| Adversarial bug finding | 4.7 | 4.8 | 4.8 | Close; task-dependent |
| Autonomy | 5.0 | 4.4 | 4.1 | Grok |
| Speed | 5.0 | 4.0 | 3.3 | Grok |
| Thoroughness | 4.5 | 4.9 | 4.9 | Kimi/GLM |
| Scope discipline | 4.8 | 4.9 | 4.8 | Close |
| Recovery after feedback | 5.0 | 4.5** | 4.6 | Grok |
| Communication usefulness | 4.6 | 4.5 | 4.7 | GLM |
| Overall fit for Albert | 5.0 | 4.7 | 4.4 | Grok |

\* GLM's first-pass code-safety score has lower confidence because most of its observed work was review rather than implementation.  
\** Kimi had fewer observed correction cycles, so this score is based on less evidence.

## Grok 4.5 analysis

### Strongest qualities

#### 1. Highest autonomy

Grok needed the least step-by-step steering. In Phase 6 it moved from plan interpretation through SQL, runners, workflow automation, tests, documentation, preview application, workflow dispatch, failure diagnosis, parser repair, and final verification.

That makes Grok especially valuable to a non-programmer owner. It is the closest of the three to behaving like an engineering lead who keeps advancing the work instead of returning every decision to Albert.

#### 2. Best at broad, cross-layer implementation

Grok was comfortable crossing:

- PostgreSQL functions and grants;
- Node runners;
- GitHub Actions;
- parsing and process exit semantics;
- alert records and notifications;
- test design;
- preview deployment and live workflow evidence;
- documentation and handoff.

This breadth matters in real software work because many failures happen at boundaries, not inside a single function.

#### 3. Best live debugger and recovery agent

The CLI output failure was not obvious from local tests. Grok found the root cause in the real Ubuntu/Supabase output, created regression fixtures from that exact format, centralized parsing, preserved fail-closed behavior, and reran the real workflows successfully.

Its recovery was fast and technically coherent. It did not patch around the symptom with “assume success” logic.

#### 4. Strong response to review

When flaws were identified, Grok did not argue for the original design. It made the evidence append-only, pinned the historical baseline, fixed schedule mapping, added the missing test, hardened parsing, and then added duplicate-key rejection after GLM's follow-up.

This is a high-value trait for vibe coding: the agent is productive without being brittle about its own first draft.

#### 5. Good no-op judgment

Grok did not invent Phase 5 programming after the owner decided no canonical creates were needed.

### Weaknesses and risks

#### 1. First-pass ambition can outrun exact safety requirements

Grok's first Phase 6 slice was impressive, but it missed two fundamental evidence properties:

- observations had to be immutable;
- the baseline had to come from Phase 4, not from the first Phase 6 observation.

These were not cosmetic issues. Either could weaken the validity of the 14-day proof.

The pattern is that Grok moves fast and constructs the whole system, but its first design can contain a few assumptions that need a skeptical reviewer.

#### 2. Integration robustness was initially under-tested

The parser passed local tests but failed on the real CLI representation. Grok's original fixtures did not capture actual Ubuntu output.

The corrective work was excellent, but the incident reinforces a rule: require one real end-to-end run before trusting Grok's integration layer.

#### 3. Broad changes increase review burden

Grok's vertical slices are large. That is efficient when correct, but it gives reviewers more surface area. For a dangerous database cutover, constrain the contract tightly and insist on staged evidence.

### Best uses for Grok

- ambiguous debugging;
- broad features spanning several layers;
- workflow and automation integration;
- root-cause investigations;
- repository-wide implementation;
- rapid prototypes that must become real production code;
- recovering a failing CI or live integration;
- leading a phase while another model provides safety review.

### Do not use Grok alone for

- destructive or irreversible database changes;
- exact financial, permission, or identity migrations;
- evidence systems where audit semantics are subtle;
- any change where one hidden assumption could corrupt canonical data.

For those tasks, pair Grok with Kimi or GLM.

## Kimi K3 analysis

### Strongest qualities

#### 1. Best exact production-code quality in the observed work

Kimi's Phase 4 implementation was disciplined and narrow. It enforced the frozen approval set at multiple levels and proved:

- exact input count and hash;
- exact target environment;
- exact approver;
- zero canonical creates;
- zero canonical field changes;
- rollback safety;
- idempotency;
- permission boundaries;
- preservation of excluded rows.

This is the code quality Albert needs when the database is shared by many applications.

#### 2. Best plan adherence

Kimi behaved as if the handoff and frozen contract were executable specifications. It did not reinterpret the approved set, link NASA, promote unapproved candidates, create Phase 5 records, or broaden scope.

This was the strongest observed evidence that a model had read the plan before implementing.

#### 3. Conservative interpretation of data work

Kimi's work favored explicit rejection over permissive fallback:

- wrong counts rejected;
- wrong hash rejected;
- malformed shape rejected;
- unauthorized roles rejected;
- wrong target rejected.

That bias is desirable for database mutations and migrations.

#### 4. Strong safety mindset

The rollback rehearsal and repeated idempotency proofs were not just unit tests. They demonstrated transactional and operational safety against preview.

### Weaknesses and uncertainties

#### 1. Smaller evidence sample

Kimi had one major implementation phase and one review phase. It performed extremely well, but there is less evidence about its behavior in broad frontend/backend integrations, live CI failures, or long ambiguous investigations.

#### 2. More deliberate pace

Kimi appeared slower and more cautious than Grok. That is often a benefit in high-risk work, but may be less efficient for exploratory tasks where the system must be understood through repeated experiments.

#### 3. Less evidence of cross-layer recovery

The engagement did not expose Kimi to a failure like the Phase 6 CLI parser incident. Therefore, it would be unfair to rank its live debugging ability as confidently as Grok's.

### Best uses for Kimi

- shared-database migrations;
- canonical-data corrections;
- exact contract implementations;
- security-sensitive input validation;
- rollback and idempotency design;
- reviewing a risky diff for scope creep;
- any task where “change exactly these rows and nothing else” is the core requirement.

### Best pairing

Have Kimi implement dangerous data work, then use Grok to stress-test operational assumptions and GLM to inspect architecture, grants, and contracts.

## GLM 5.2 analysis

### Strongest qualities

#### 1. Best architectural reviewer

GLM read large migrations, workflows, runners, tests, schema definitions, function signatures, grants, and handoffs as a connected system. Its reviews explained why the work was safe, not merely whether tests passed.

It was particularly strong at:

- `security definer` and `search_path` analysis;
- RLS and grant matrices;
- function signature validation;
- schema and enum cross-checking;
- workflow guard analysis;
- verifying that caller-supplied hashes could not forge evidence;
- confirming forced failures could not mutate canonical data.

#### 2. Most methodical written review

GLM produced the most structured review artifacts. It separated:

- verdict;
- strongest evidence;
- blocking findings;
- prioritized improvements;
- model-performance assessment;
- concrete next gates.

This makes GLM's work easy for a supervising agent to audit.

#### 3. Good anticipatory risk detection

GLM predicted the CLI parsing weakness before the first live comparison failed. It also found:

- missing workflow test coverage;
- schedule jitter risk;
- separate status-hash provenance uncertainty;
- duplicate-key shadowing in the corrected parser;
- maintainability risks from duplicated guard logic.

These are meaningful findings.

#### 4. Strong adversarial checking

In the parser review, GLM tested nested maps, arrays, free-form strings, Unicode, nil, booleans, integers, malformed output, ambiguity, truncation, and unrelated text. It then found the duplicate-key case that the initial parser tests omitted.

### Weaknesses and risks

#### 1. Slower

GLM's reviews took materially longer than Grok's implementation/debug cycles. The extra time often bought depth, but it makes GLM less suitable as the sole agent for rapid interactive iteration.

#### 2. Risk prioritization can be too optimistic

The biggest example was the parser. GLM identified it correctly but categorized it as non-blocking/low-medium. The first live comparison then failed for exactly that reason.

Similarly, the first review approved the design while missing:

- overwriteable same-day evidence;
- silent first-observation baseline establishment.

GLM is excellent at reading the implemented structure, but an independent supervisor should still challenge the underlying audit semantics and real-world operational assumptions.

#### 3. Less evidence of implementation autonomy

GLM implemented Phase 3 successfully, but most of the detailed evidence comes from its reviews. It has not yet demonstrated the same broad, live, end-to-end ownership as Grok or the same high-risk mutation implementation as Kimi.

#### 4. Occasional tool-protocol friction

Its saved reviews included apologies for attempting unavailable interaction tools. This did not affect repository correctness, but it is a small autonomy/agent-environment weakness compared with Grok's smoother operational flow.

### Best uses for GLM

- architecture review;
- SQL and database privilege review;
- monitoring and evidence-system review;
- contract and plan consistency checks;
- security review;
- adversarial parser and input testing;
- final review of a broad Grok implementation;
- second opinion when a diff appears safe but has subtle systemic consequences.

### Do not rely on GLM alone for

- determining whether a theoretical integration risk is operationally blocking;
- fast live incident response;
- final approval of audit semantics without an independent challenge;
- tasks where execution speed and continuous environment interaction matter most.

## Direct answers to Albert's questions

### Which is the smartest?

**Grok 4.5 was the smartest under ambiguity in this engagement.**

“Smartest” here means combining incomplete evidence, moving across multiple technical layers, responding to changing facts, diagnosing a live failure, and converging without repeated human steering. Grok showed the strongest version of that.

Kimi may be equally or more intelligent within a tightly specified correctness problem, but the observed sample was narrower. GLM showed deep analytical intelligence, especially in review, but less execution speed and less operational adaptability.

### Which writes the best code?

**Kimi K3 wrote the best safety-critical production code observed.**

Its Phase 4 work was exact, defensive, idempotent, rollback-tested, and tightly aligned with the approved data contract.

**Grok wrote the best broad systems code**, especially after review and live correction. Its final Phase 6 implementation was strong, but the first pass needed meaningful safety corrections.

GLM's implementation-code sample was too small to rank it above either with confidence.

### Which is the most thorough?

There are two answers:

- **Kimi was most thorough as an implementer.**
- **GLM was most thorough as a reviewer.**

Kimi translated a frozen plan into layered enforcement. GLM read and documented the architecture and contracts with the most explicit analytical detail.

### Which reads plans before implementing?

**Kimi K3 showed the strongest plan fidelity.**

It treated the approved mapping, exclusions, environment boundary, field-ownership rules, and phase boundary as hard constraints.

GLM also read plans closely, especially during review. Grok read them well enough to stay in scope, but its fast, expansive style produced two first-pass design assumptions that a slower plan-to-invariant translation might have prevented.

### Which is the most autonomous?

**Grok 4.5, clearly.**

It owned the largest portion of the work from planning through live proof, and it required the least handholding.

### Which finds bugs best?

It depends on the bug:

- **Live integration and root-cause bugs:** Grok.
- **Data-safety, exactness, and scope bugs:** Kimi.
- **Architecture, permissions, contracts, and adversarial edge cases:** GLM.

### Which is best overall?

**Grok 4.5 is best overall for Albert's workflow**, because Albert benefits most from an agent that can autonomously turn a business goal into a working, verified result.

That recommendation always includes a condition: consequential Grok work should be reviewed by Kimi or GLM before merge, database apply, or deployment.

## Recommended model routing for a vibe coder

Albert should not have to decide based on programming terminology. Route by business risk and task shape.

### Ask Grok to lead when

- “Figure out why this is broken.”
- “Build this whole feature.”
- “Connect the database, script, CI, and deployment.”
- “Keep going until the live workflow passes.”
- “Explore the repo and choose the implementation path.”

Reviewer:

- Kimi if data correctness or destructive scope is the main risk.
- GLM if architecture, permissions, or monitoring is the main risk.

### Ask Kimi to lead when

- “Change exactly these database records.”
- “Write this migration without changing anything else.”
- “Make the operation reversible and idempotent.”
- “Enforce this frozen input or approval contract.”
- “Check that a broad implementation cannot corrupt shared data.”

Reviewer:

- Grok for live operational stress testing.
- GLM for schema/grant/contract review.

### Ask GLM to lead when

- “Review this architecture.”
- “Audit these grants, policies, and security-definer functions.”
- “Check whether the evidence actually proves the claim.”
- “Find contract gaps in this migration or workflow.”
- “Adversarially test this parser or validation boundary.”

Reviewer:

- Grok to determine whether theoretical risks reproduce in the real environment.
- Kimi when the review concerns exact data mutation.

## Recommended rotations

### Broad application or automation phase

1. Grok implements.
2. GLM reviews architecture, permissions, contracts, and evidence.
3. Grok fixes findings and runs the real end-to-end proof.
4. Kimi checks any risky database or canonical-data portion.

### Dangerous shared-database cutover

1. Kimi implements the exact migration and rollback.
2. GLM audits SQL, grants, signatures, invariants, and proof design.
3. Grok performs live stress testing and investigates any operational failure.
4. No production promotion until the exact preview evidence passes.

### Bug investigation with uncertain root cause

1. Grok investigates and proposes/fixes.
2. Kimi checks that the fix does not broaden data mutation.
3. GLM checks that the root cause and tests cover the wider architectural pattern.

### Plan or handoff review

1. GLM checks completeness and internal consistency.
2. Kimi checks whether the steps are executable without violating stated constraints.
3. Grok checks whether the plan covers likely live integration failure modes.

## Suggested supervision rules

Regardless of model:

1. Give the agent the exact environment and prohibit production unless explicitly authorized.
2. Require it to read `AGENTS.md`, the current priority, the phase handoff, and the governing plan.
3. Freeze consequential inputs by hash and count.
4. Require rollback or a recoverable path before mutation.
5. Require a real environment test, not only mocks or local fixtures.
6. Make the reviewer read the plan independently instead of only reading the diff.
7. Ask the reviewer to name both blocking findings and risks it considers non-blocking.
8. Have the implementing agent respond to every finding with evidence.
9. Preserve failed runs and corrections in the handoff; they are valuable future context.
10. Never equate an agent's confident verdict with proof.

## Model-specific supervision

### For Grok

- Narrow the invariant contract before it starts.
- Require an explicit list of what must remain unchanged.
- Insist on a real end-to-end run.
- Use a skeptical reviewer for evidence semantics and data safety.
- Let it own diagnosis and correction after failures.

### For Kimi

- Give it the exact frozen inputs and exclusion set.
- Allow extra time for deliberate implementation.
- Use it when false positives are more dangerous than slow progress.
- Add Grok when the task expands into CI, deployment, or live system debugging.

### For GLM

- Use review-only mode by default.
- Ask it to distinguish “theoretically safe” from “proven in the real environment.”
- Challenge every non-blocking operational finding: “What happens on the first real run?”
- Pair its structured review with Grok's live reproduction.

## Final ranking

### Overall usefulness to Albert

1. **Grok 4.5** — best autonomous lead and overall problem solver.
2. **Kimi K3** — best careful coder for high-risk, exact work.
3. **GLM 5.2** — best specialist reviewer, but slower and less proven as a broad implementation lead.

### If only code quality for a dangerous database change matters

1. **Kimi K3**
2. **Grok 4.5 after independent review**
3. **GLM 5.2**, provisional due to limited implementation evidence

### If only review quality matters

1. **GLM 5.2** for architecture, SQL, grants, and contracts
2. **Kimi K3** for exact data safety and scope
3. **Grok 4.5** for operational realism and live stress testing

### If only speed and autonomy matter

1. **Grok 4.5**
2. **Kimi K3**
3. **GLM 5.2**

## Bottom line

Grok is the best lead engineer of the three for a vibe coder, Kimi is the safest precision engineer, and GLM is the strongest formal reviewer.

The winning “team” is:

> **Grok for momentum and live problem solving; Kimi for exactness and data safety; GLM for architecture and adversarial review.**

The Phase 3–6 rotation supports keeping all three. Their weaknesses are complementary:

- Grok's speed benefits from Kimi's conservatism and GLM's formal review.
- Kimi's deliberate precision benefits from Grok's operational stress testing.
- GLM's analytical depth benefits from Grok proving whether a predicted risk actually breaks the live system.

For Albert, the best overall process is therefore not model loyalty. It is deliberate rotation, independent checking, and evidence from the real environment before consequential changes are declared done.

---
---

# Report B — DesignFlow Sample Tracking (2026-07-24/25)

**Report date:** 2026-07-26
**Prepared for:** Albert Hazan / POP Creations
**Supervising session:** Claude Opus (separate session from Report A; formed its conclusions before reading Report A)
**Evidence base:** implementing `fix_sample_tracking.md` Phases 1–6 across `popcre/designflow-tracking` (Node/Express) and `popcre/designflow-frontend` (Angular), against a Sample Tracking schema already live in production
**Models as observed:** `glm-5.2` (via `ai-glm-agent`), Kimi Code CLI `0.27.0`, `grok-4.5-build` (Grok CLI `0.2.111`). Codex `codex-cli 0.144.5` also appears as a reviewer.

## Executive conclusion (this engagement)

- **Best overall: GLM 5.2.** Smartest single judgement call observed, cleanest large implementations, and the only model that completed two big multi-file phases in one autonomous pass.
- **Best production code: Kimi.** The only model whose implementation needed **zero** corrective edits from me.
- **Most thorough / best plan reader: Kimi**, clearly. Matches Report A.
- **Best reviewer of the three: Grok.** Its two read-only reviews were the most useful review artifacts any of the three produced here.
- **Weakest implementer: Grok.** Its one implementation phase shipped two real defects an independent reviewer had to catch.
- **Most autonomous: GLM.** Opposite of Report A — see the disagreement section.

## What each model was actually asked to do

| Phase | Scope | Implementer | Checker | Outcome |
|---|---|---|---|---|
| 1 (§4) | 7 P0 contract fixes vs live CHECK constraints; 14 source files | **GLM** | Grok | 488 tests; 0 blocking defects; 2 minor fixes by me |
| 2 (§5) | Ledger adoption, 8 sub-items; ~15 files | **Kimi** | GLM | 530 tests; **0 defects requiring any fix** |
| 3 (§5.6) | Add-to-box-from-inventory; new endpoint | **Grok** | Codex | **2 real defects**, both fixed by me |
| 6 (§6) | Frontend P0+P1; 22 files, new UI surfaces | **GLM** | Grok | 996 tests + build green; 2 medium fixes by me |

Tasks were not equal. GLM got the two biggest surface-area phases; Kimi got the most conceptually intricate one; Grok got the smallest, most self-contained one — and still produced the most defects. That asymmetry cuts *against* Grok here rather than excusing it.

## The moments that decided the ratings

### GLM's best moment — refusing to write a wrong foreign key (§4.7)

The plan said to stamp a box's `owner_factory_id_fk`. GLM read the code, concluded that `dflow.vendor.vendor_id` is a **different identifier space** from the portal's `Factory.id` (vendor links to Factory via its own `factory_id_fk`), and refused to write the value — leaving `ownership_state` as `unassigned` and documenting the open prerequisite instead.

I later verified this against live production data: `vendor_id` values are 95, 97, 98, 99… while `factory_id_fk` values are 2, 3, 1, 31…. **GLM was exactly right.** It inferred a cross-system data-model mismatch from source code alone and chose to fail safe rather than satisfy the plan. That is the strongest single reasoning act by any model in this engagement.

### Kimi's best moment — flagging its own design decisions for a human

Kimi implemented Phase 2 and then, unprompted, surfaced two decisions it had made that it judged a human should confirm: that an unboxed departure posts no movement (the move lands at arrival), and that whole-batch ship means the four-piece split needs the UI to send partial quantities. It also wrote the best drift documentation of the engagement (`§5.10`), precise enough that later phases could start from it without re-reading its diff.

Neither GLM's review nor my own inspection found anything in Kimi's code that needed changing. It is the only clean sheet here.

### Grok's worst moment — and its best

**Worst:** its Phase 3 endpoint validated an explicit `leg_type` only against the 8-value vocabulary, not against the chosen office or destination. A caller could persist a self-contradictory shipment line (origin `Ningbo_office_inventory`, leg `nyc_to_factory`, destination `customer/88`). Separately, its error mapper treated *any* 409/422 from the movement layer as "insufficient inventory", so an idempotency conflict would be reported to the user as an over-withdrawal. Codex caught both; I fixed both. The second is a band-aid pattern of exactly the kind Albert's standing rules forbid.

**Best:** as a *reviewer*, Grok was excellent — twice. Its Phase 1 review was the best-structured review artifact of the engagement, and its Phase 6 review found two genuine silent-failure paths in GLM's frontend code (a `catch` that turned a failed shipment-line load into an innocuous "no lines yet", and a missing refresh after a successful withdrawal). Both were real; both were worth fixing.

### GLM as reviewer — competent, not decisive

GLM reviewed Kimi's Phase 2 and returned all ten checks PASS with five minor observations. I judged none worth changing. That is *probably* correct (Kimi's code was genuinely clean) rather than a miss — but it means GLM's review produced no actionable value in this rotation, whereas Grok's did twice.

## Comparative scorecard (this engagement only)

Five-point scale, same convention as Report A. Confidence is low on any row backed by a single observation.

| Dimension | GLM 5.2 | Kimi | Grok 4.5 | Best observed |
|---|---:|---:|---:|---|
| Reasoning under ambiguity | **5.0** | 4.3 | 3.8 | GLM |
| First-pass code safety | 4.5 | **4.9** | 3.5 | Kimi |
| Broad implementation ability | **4.8** | 4.5 | 4.0 | GLM |
| Plan fidelity / reads before coding | 4.3 | **5.0** | 4.0 | Kimi |
| Drift and handoff documentation | 4.4 | **5.0** | 4.2 | Kimi |
| Review quality (as checker) | 3.8 | n/a | **4.7** | Grok |
| Headless autonomy (one clean pass) | **5.0** | 3.0 | 4.6 | GLM |
| Scope discipline | 4.7 | **5.0** | 4.3 | Kimi |
| Surfacing decisions to the human | 4.3 | **5.0** | 3.9 | Kimi |
| Speed | 4.4 | 3.6 | **4.8** | Grok |
| Overall fit for this work | **4.8** | 4.6 | 4.0 | GLM |

**Defect ledger (the hardest number here):**

| Model | Implementation phases | Real defects a checker had to catch |
|---|---:|---:|
| Kimi | 1 (largest sub-item count) | **0** |
| GLM | 2 (largest surface area) | 0 blocking; 4 minor (2 per phase) |
| Grok | 1 (smallest scope) | **2 real** |

## Operational notes that matter more than the ratings

- **Kimi stalls in headless mode on a broad prompt.** A single "implement §5" call analysed without editing. Splitting Phase 2 into two bounded, context-resumed calls (`kimi -p … -r <session>`) worked perfectly. This is a harness property, not an intelligence property — but it means *Kimi costs the supervisor more setup*. Budget for decomposition.
- **GLM and Grok both one-shot cleanly** via their launchers. GLM handled 22 files plus a full Angular build in a single call.
- **GLM's launcher enforces no model fallback** (`ai-glm-agent.ps1` rejects a mismatched returned model). Keep that; it is why the "GLM 5.2" claims here are trustworthy.
- **Grok headless permissions are a trap.** `--permission-mode auto` is accepted and silently does nothing; read-only reviews need explicit `--allow Read --allow Grep` plus `--deny Edit --deny Bash`, and implementation needs `--always-approve`. Getting this wrong produces a run that looks like a refusal.

## The finding that outranks the model comparison

**All four models — GLM, Kimi, Grok, and Codex — read the shipping code across six phases and 547 unit tests, and none found the two defects that made the feature physically unusable.** A single live run against the deployed sandbox found both within minutes:

1. Reference lookups used unqualified SQL (`FROM "Factory"`), which is not on the connection's `search_path` → **HTTP 500** when creating a sample with a factory, which blocked the entire opening-movement feature.
2. `shipLine` shipped from a hardcoded `factory` origin instead of the shipment line's own persisted typed origin → **422 "Insufficient sample balance"** on every leg that did not start at a factory, making the core four-piece split impossible.

Both predate the three models' work (`1f4de05` and `a7c8d76`), so **neither is attributable to GLM, Kimi, or Grok** — the failure was that four independent static reviews all missed them. Unit tests could not catch either, because the mocks stub `sequelize.query` wholesale and asserted only a movement's destination, never its origin.

**The lesson: static review by more models has sharply diminishing returns. One real execution against a real environment is worth more than a fourth reviewer.** Report A reached a version of this (its "require one real end-to-end run" rule for Grok). This engagement generalises it: require it for *every* model, and prefer a live run over an extra review pass whenever you can only afford one.

## Where this disagrees with Report A

| Question | Report A | Report B | Most likely explanation |
|---|---|---|---|
| Best overall | Grok | **GLM** | Task shape. Report A's work was live-ops/CI/integration — Grok's strength. Report B's was contract conformance against a fixed live schema — GLM's strength. |
| Most autonomous | Grok | **GLM** | Both one-shot well; GLM simply got the bigger phases here and completed them unaided. Different sample more than true contradiction. |
| Best reviewer | GLM | **Grok** | Genuine disagreement. Here Grok's reviews produced actionable findings twice and GLM's produced none. Small sample both sides — treat as unresolved. |
| Best exact/production coder | Kimi | **Kimi** | **Agreement.** Two independent engagements both rate Kimi's first-pass code safety highest. The most trustworthy conclusion in this file. |
| Best plan reader | Kimi | **Kimi** | **Agreement**, and strongly. |
| Grok's first pass needs a skeptical reviewer | Yes | **Yes, emphatically** | **Agreement.** Report A saw two design defects in Grok's first slice; Report B saw two contract defects. Never merge Grok's implementation unreviewed. |

**Safe to conclude across both reports:**

- Kimi writes the safest first-pass code and reads plans most faithfully. *(2/2 engagements)*
- Grok's implementations require an independent checker before merge. *(2/2)*
- All three are capable of serious repository work, and rotation beats loyalty. *(2/2)*

**Not yet settled:** who is the best reviewer, and who is "best overall" — both flipped between engagements. Treat those as task-dependent rather than fixed, and re-evaluate after more rotations.

## 2026-08-14 review rotation evidence

### shared-db #965 / PR #1006

- Reviewer: Kimi K3 requested through `AI_KIMI_CALLER=codex ai-kimi`; wrapper pin
  proves the requested configuration. Headless returned-model evidence is unavailable.
- Exact final head: `99223f8fd548d6cefa69c696556ed8337b91fea0`.
- Verdict: APPROVE after a current-file re-read.
- Confirmed: #964 behavior remains preserved; `data_type` remains per value; the
  normalized parent is written before the foreign key; NULL-aware disagreement,
  freeze, privilege, loader/database, and no-API-view contracts are present.
- Disproved: no unresolved Critical, High, or Medium defect remained after the
  earlier STATUS-table correction.
- Defects caught: 0. False positives: 0. Two Low documentation observations were
  accurate but non-blocking.
- Policy/tool adherence: read-only wrapper used; no shell, edit, database call,
  secret, or licensed row was exposed.
- Continuity: one named session and two turns. The second turn re-read the exact
  head after an unrelated documentation-only main update and confirmed no
  collision. No rebuttal was required. Initial-turn latency was about 74 seconds.
- Tokens, cache, cost, context size, and returned model: unavailable from Kimi
  headless output and intentionally not estimated.
- Final outcome at recording time: preview rehearsal passed; guarded merge pending.

### shared-db #961 / PR #1019

- Reviewer: Grok 4.6, proven by the `ai-grok-review` wrapper output.
- Verdict: APPROVE with no material findings after a tightly constrained retry.
- Confirmed: repeat safety, exact `dflow`/`plm` parity, all six statuses including
  3D Approved, ordering, access, duplicable behavior, and test adequacy.
- Defects caught: 0. False positives: 0. Policy/tool adherence: read-only wrapper;
  no database write or licensed data exposure reported.
- Continuity and efficiency: the first broad review cancelled at the 20-turn
  bound without a verdict. It used 3,290,986 tokens (236,497 uncached and
  3,033,472 cached) and cost $0.35969144. A fresh, exact-file retry completed in
  2 turns with 156,327 tokens (81,292 uncached and 68,736 cached) and cost
  $0.03990682. Total reported cost: $0.39959826.
- Operational lesson: bounded exact-file briefs materially improve completion;
  broad repository inspection can exhaust Grok's turn limit without a verdict.
- Final outcome at recording time: exact-head checks green; preview/merge pending.

## Routing advice specific to contract/schema work

Report A's routing guidance holds. Add this for work like Report B's — adopting an already-live database contract in application code:

1. **GLM leads.** It is strongest at inferring an implied data model from code, and at refusing to guess when identifiers do not line up.
2. **Kimi takes the phase with the most sub-items and the most downstream dependents**, because its drift documentation is what later phases actually build on.
3. **Grok reviews**, and implements only well-bounded, self-contained additions — with a checker.
4. **Run the real thing before declaring done.** Not a fourth review. An execution.

## 2026-08-16 review rotation evidence

### shared-db #1049 / PR #1059

- Reviewer: Qwen 3.8 Max requested through the manager-assigned `ai-qwen`
  wrapper. The wrapper reported requested and returned model
  `qwen3.8-max-preview`.
- Exact reviewed head: `428a28a7c497e0774bd659cd08d566f25b160ea3`.
- Verdict: APPROVE, with no blocking findings. A same-session follow-up preserved
  APPROVE after a fresh exact-file read.
- Confirmed: all six security-invoker views use normalized Asset relationships;
  preserve source namespaces, source IDs and many-to-many pairs; expose support
  counts, Jaccard ratios, evidence strength and timestamps; keep inferred
  Property-to-Character evidence separate from direct Warner assertions; retain
  the existing authenticated/service-role access pattern; deny anonymous access;
  and expose no raw payload, asset name, path, URL or label fields.
- Findings: five accurate, non-blocking suggestions. In priority order: correlated
  per-pair support subqueries and missing endpoint indexes; undocumented timestamp
  interval semantics; missing caution comments on four of six views; contract tests
  that do not pin every strength branch and timestamp; redundant `DISTINCT` over
  unique Asset endpoint pairs.
- Defects caught: 0. False positives: 0. No Critical, High or Medium objection.
- Policy/tool adherence: the read-only wrapper was used from a standalone review
  clone pinned to the exact head because the linked implementation worktree's
  external `.git` directory correctly failed the wrapper permission gate. No edit,
  database call, secret, licensed row, push, preview or production action occurred.
- Continuity: one named persistent session and one follow-up. The initial review
  used 19 internal turns; the focused follow-up used 3. The follow-up requested the
  five suggestions omitted by the wrapper's extracted verdict and retained the
  same conclusion.
- Reported usage: initial review 1,233,354 input and 24,082 output tokens; follow-up
  1,543,541 input and 27,036 output tokens. Cache and cost were not reported and
  are not estimated.
- Final outcome at recording time: all PR checks green, including the complete
  ephemeral-database contract suite and migration-author lease. The PR is behind
  newly merged `main`; required update, rerun, exact-head review if changed,
  preview and guarded merge remain pending.

### shared-db #1049 / PR #1059, post-main-update review cycle

- First reviewer: Grok 4.6, proven by the `ai-grok-review` wrapper. Exact reviewed
  head: `a26995a69c325daaf12f8b35c50cf7571350ef0a`.
- Grok verdict: REVISE. It found three material defects: independently refreshed
  relationship streams could produce `first_seen_at > last_seen_at`; no test
  asserted the timestamp contract; and each result pair ran correlated endpoint
  scans without matching endpoint indexes.
- Confirmed defects caught: 3. False positives: 0. The implementation changed all
  six views to publish earliest corroboration and latest corroboration, added an
  all-view non-inversion test plus an exact timestamp assertion, and replaced the
  correlated union scans with grouped endpoint counts and the set identity
  `left + right - intersection`.
- Grok suggestions: broader branch/ratio test coverage, comments on all six views,
  explicit least-privilege cleanup, and an authenticated RLS behavior test. The
  migration added all six caution comments; remaining suggestions are non-blocking.
- Grok policy/tool adherence: exact-head standalone clone, read-only wrapper, no
  database, secret, licensed row, edit, push, preview or production access.
- Grok usage: 2,268,325 tokens total, including 176,891 uncached input and
  2,071,552 cached; 17 turns; reported cost $0.2565045; returned model
  `grok-4.6-build`.
- Final reviewer after fixes: Kimi K3 requested through the manager-assigned
  `ai-kimi` wrapper. Exact reviewed head:
  `9e11485db7f0a5863621d61ef3b71688a557c45f`.
- Kimi verdict: APPROVE after a fresh read that was explicitly required to verify
  all three Grok findings were resolved. No unresolved Critical, High or Medium
  objection was reported.
- Kimi policy/tool adherence: one named read-only session in an exact-head
  standalone clone; no database, secret, licensed row, edit, push, preview or
  production access.
- Kimi tokens, cache, cost, context size and returned model are unavailable from
  headless output and intentionally not estimated.
- Final outcome at recording time: current-main update is merged into the branch;
  all required PR checks pass, including the complete ephemeral-database suite and
  migration-author lease. Priority preview #853 remains ahead; #1049 has not
  acquired preview or merge permission.

### shared-db #1042 / PRs #1043, #1061 and #1062

- PR #1043 reviewer: Kimi K3 requested and pinned by the `ai-kimi` wrapper.
  Exact reviewed head `5788d02f3c77d6b3e0621a263efa9aca7e189d68`.
  Verdict: APPROVE. It confirmed the owner decision is authenticated, unedited,
  exact-main, exact-source-PR, exact-risk and exact-allowlist bound; caller prose
  and booleans cannot authorize production. It noted two accurate non-blocking
  hardening opportunities: cleaner malformed-artifact errors and an additional
  artifact workflow-run binding. Both current paths fail closed.
- PR #1061 reviewer: the same persistent Kimi session re-read exact head
  `31a21867ca19dc67ed9e4a557e8c40c9268ac1c7`. Verdict: APPROVE. It confirmed
  historical preview recovery is a no-write ledger proof, refuses any missing
  version, names the exact migration files and stays structurally distinct from a
  normal exactly-once preview apply. No Critical or High finding remained.
- Kimi policy/tool adherence: read-only wrapper only; no edit, shell, database
  access, secret or licensed row. One first transport attempt continued after its
  caller was cut off and produced no durable session or verdict, so it was rejected
  and rerun durably. Tokens, cache, cost and returned model figures are unavailable
  from Kimi headless output and are intentionally not estimated.
- PR #1062 reviewer: Grok 4.6 through `ai-grok-review`, exact head
  `470b9c8e0d1adc25c0455de7001fafce7d7def85`. Verdict: APPROVE. It confirmed the
  absent historical author-lease check is waived only for the exact four-part pin:
  PR 924, head `5135b668d87c1639281c506ae75fde75211b7019`, merge
  `96bf385aa5c0f703ec98f5730249f586964f5142`, and ordered Disney pair
  `20260813210000,20260813220000`. Every other check and later historical
  source/preview proof remains mandatory. Defects caught: 0; false positives: 0.
- Grok continuity and usage: the first broad turn cancelled at the 20-turn bound
  without a verdict and was rejected. It reported 2,119,168 tokens, 1,961,216
  cached, 20 turns and $0.23232336. The required fresh narrow retry completed in
  14 turns with 1,261,130 tokens, 1,155,968 cached and $0.14194184. Total reported
  cost: $0.37426520. No permission was broadened.
- Final outcome: #1043, #1061 and #1062 merged. Governed production run
  `31929434954` applied exactly the Disney pair and catalog verification passed.
  Its final lock-release proof false-failed after the lock ref was already deleted;
  a fresh read and coordination audit proved no production lock remained. An
  independent ledger run read 452 production versions and removed the pair from
  drift; a separate read-only catalog query confirmed all four nullable columns,
  the style-guide foreign key and partial index.

### shared-db #1049 / PR #1059, final current-main review

- Reviewer: Qwen 3.8 Max, selected by manager rotation sequence 32 and proven by
  the persistent `ai-qwen` wrapper. Requested and returned model:
  `qwen3.8-max-preview`.
- Exact reviewed head: `78f6e2a6428106e204b4ed5563d0c5f757a2f6c0`, based on
  `main` commit `dbfa280eb154d1a87166ae14fcdfa3e9ee227c48`.
- Verdict: APPROVE. No material defect or uncertainty was reported after a fresh
  review of all six security-invoker views, identity and many-to-many behavior,
  support ratios, timestamp semantics, direct/inferred separation, grants,
  licensed-field exclusion, query shape and invented-data contracts.
- Confirmed defects caught: 0. False positives: 0. No implementation change was
  requested by this final review.
- Policy/tool adherence: one named read-only session in a standalone exact-head
  clone. The clone remained clean. No database, secret, licensed row, edit, push,
  preview or production access was given to Qwen.
- Reported usage: 1,678,294 input and 32,517 output tokens across 19 internal
  turns. Cache, cost and latency were not reported and are not estimated.
- Final outcome at recording time: every PR check is green, including the full
  ephemeral-database contracts, SQL guards, object collision and author lease.
  The bounded preview rehearsal and guarded merge remain separate governed steps.
## 2026-08-18 Windows Kimi transport correction

Kimi's completed review quality and its Windows execution reliability are separate
measurements. The observed failures were wrapper failures before or around provider
execution: a restricted task could not write the credential-bearing Kimi home, a
foreground caller could disappear before saving a verdict, concurrent checkout edits
triggered a false read-only alarm, and a directory-bound session could be resumed from
the wrong folder and then wait fifteen minutes after an immediate exit.

The corrected wrapper refuses an unsafe execution context before launch, hands the job
back to the Full Access main task, gives durable reviews a hidden worker and atomic job
record, uses one private directory per named review, and treats only Kimi's terminal
`session.resume_hint` as success. Diff reviews and decision reviews now have separate
contracts. Kimi-specific patch evidence is split below its measured read limit. These
changes improve transport truth; they do not change or inflate the model-quality score.
Kimi still exposes no trustworthy returned-model, token, cache, context, or cost data.

## 2026-08-19 reviewer trial: GLM restored, Gemini and Muse measured

Owner instruction: stop Kimi, restore GLM, trial Gemini and Muse and report. Full
write-up in `docs/bake-offs/2026-08-19-reviewer-trial-glm-gemini-muse.md`. Measured during
shared-db orchestrator session `claude-20260819-092000Z` (marker `#1229`). All three
reviewed the SAME pull request (`u2giants/shared-db#1282`) from the SAME
self-contained copy on the SAME brief, independently.

- **kimi-k3 — 11 terminal failures against 5 successes in one session.** Three modes:
  findings discarded above the verdict heading (1); usage-limit exhaustion (1); and
  nine consecutive six-second `exit 127` deaths, all after the usage-limit hit. Its
  five completed reviews were excellent — sequence 212 proved a guard fails CLOSED on
  a missing table by tracing SQLSTATE 42P01 out of the trigger; sequence 210 audited
  all 36 `raise warning` statements in a contract file individually. **The model is
  not the problem; the wrapper is.** Nothing persists a discarded review: `show`,
  `transcript` and the session JSON all hold metadata only. Recorded as reviewer issue
  `20260820T004602Z-edge-dev-kimi-k3-385556`.
- **glm-5.3 — restored; the pause was a false diagnosis.** Three
  `provider_unavailable` failures on 2026-08-18 read as an unreliable provider. The
  actual cause was a stopped local `opencode` server on this machine
  (`ai-glm doctor` -> `FAIL health endpoint answers`). `opencode-glm-launch` fixed it;
  every check then passed and GLM produced a 10 KB review with a coverage statement,
  verdict APPROVE, no findings. Notably declared its own limits unprompted: no shell,
  so it did not re-measure timings, byte-hash the compared bodies, or run the contract
  tests. Reported usage 1,578 input / 2,640 output / 1,564 reasoning / 138,496 cache
  read.
- **muse-spark-1.2-contributor — good reviewer, broken verdict detection.** Produced a
  complete seven-point review with file and line citations, a per-mutation spot-check
  naming the exact catalogue predicate that would fail for each of 13 mutations, and a
  final `VERDICT: APPROVE`. The wrapper failed to detect that verdict and wrote
  *"Muse did not produce the required final verdict. This is not a review result."*
  over correct work. Likely cause: ANSI escape sequences interleaved through the
  captured stream. **It SAVES the output, so the review was fully recoverable** —
  which is the material difference from Kimi, and the reason these two should not be
  treated as the same severity. Recorded as reviewer issue
  `20260820T013646Z-edge-dev-muse-spark-1.2-contributor-394599`.
- **gemini-3.7-flash-high — not usable on this evidence.** Two attempts: first
  returned only `no usable Gemini verdict` (65 bytes); second returned `PASS` with an
  **empty report** (251 bytes). `ai-gemini doctor` passes, so the installation is
  sound. The second attempt is the more concerning: a bare PASS with no coverage
  statement is exactly the shape the 2026-08-19 `AGENTS.md` rule names as a provider
  failure rather than a clean review, and a caller reading only the exit status would
  have recorded an approval. Two attempts is thin evidence; retry after someone
  establishes why the report comes back empty. Do not add to `ACTIVE_REVIEWERS` yet.
- **grok-4.6 over the same session — 19 successes, 1 failure.** The failure was a
  20-turn cancellation on an oversized four-migration promotion brief (2,706,144
  tokens, $0.41); splitting the brief and raising `--max-turns` fixed it, so it is
  arguably caller error. Recurring nuisance: omitted the `## Verdict` section on eight
  separate sequences, discarding findings until asked to re-emit them in one block —
  always recoverable in one extra turn, always complete when recovered.
- **A false `.ai/reviews is not git-ignored` warning is confirmed in FOUR wrappers**
  (`ai-kimi`, `ai-grok-review`, `ai-gemini`, and around `ai-muse`'s save path). Line 36
  of shared-db's `.gitignore` is literally `.ai/reviews/` and the tree is clean after a
  run. The check is wrong, not the repository, and its effect is that a wrapper
  silently skips writing the artifact that makes a lost review recoverable. Should use
  `git check-ignore`.
- **`gh issue view` is blocked inside the `ai-grok-review` sandbox.** On sequence 229
  the reviewer could not read the issue under review, said so plainly, and worked from
  the brief instead. Briefs must carry what the reviewer needs rather than assuming it
  can fetch its own issue.

## 2026-08-24 review sequence 272 — glm-5.3 on `u2giants/shared-db#1406`

| field | evidence |
|---|---|
| issue / PR / head | #1400 / #1406 / `e1bc5792a71c192c8e7e2f89b39ea8fca56758ca` |
| reviewer requested | `glm-5.3` via `ai-glm` (durable rotation, sequence 272; replaces failed sequence 271) |
| reviewer proven | report header `zai-coding-plan/glm-5.3`, opencode `1.18.12` (pinned) |
| session | `shared-db-pr1406-seq272` (`ses_fceca0e5cffeAiX1eY77LMzwyW`), base `dd8cab9`, head `e1bc579`, packet `bc738a93…` |
| verdict | **APPROVE** |
| findings | Critical 0 · High 0 · Medium 0 · Low 3 |
| usage | input 39 · output 1,903 · reasoning 1,637 · cache read 81,408 · cache write 0 |
| artifact | `.ai/reviews/glm-shared-db-pr1406-seq272-20260824T004643Z.md` (written; no false git-ignore warning this run) |
| outcome | no blocking finding; merge gate satisfied on the review axis |

**Coverage statement present and specific**, which is what the 2026-08-19 `AGENTS.md`
rule demands. GLM named the incremental patch (one file, three hunks), then stated
plainly that it had *also* re-audited the complete function definition at head rather
than deferring to the previous round — and it listed the supporting objects it read:
the gate `app.require_licensing_manager_access()`, the helpers `has_role` /
`has_explicit_app_access` / `current_profile_id` / `jwt_role_names`, the `app_role` and
`app_name` enums, the `app.role` / `user_role` / `app_access` unique constraints the
test depends on, the Universe B table shapes, and the sibling contract file. It also
declared its own limit unprompted: **no tests were executed** (review sessions have no
shell), so the verdict is static.

**Confirmed independently by the calling session**, by reading the head commit directly:

- `perform app.require_licensing_manager_access()` is the **first** statement in the
  function body, ahead of page-size parsing, cursor decoding and every table read, so
  an unauthorized caller cannot use the cursor parser as an oracle.
- `security definer set search_path to 'app', 'public'`; every table reference is
  `core.`-qualified and the only non-builtin call is schema-qualified. No hijack surface.
- Grants unchanged from the prior definition: `revoke all … from public`, `grant execute
  … to authenticated`. Not weakened, not broadened.
- Parentage joins solely on `p.licensor_id = l."licenseList_id"` with `p.type =
  'PROPERTY'` — integer relationship only, no code/title inference.
- Keyset cursor pins `collate "C"` on **both** the `ORDER BY` and the cursor comparison,
  with the integer PK as tie-breaker; `limit v_page_size + 1` and a next-cursor emitted
  only when `v_fetched > v_page_size`.
- Character counts come from a server-side `group by property_id` CTE, not browser paging.
- Identity is not spoofed by the definer context: the gate resolves the caller from
  `request.jwt.claims`, which `SECURITY DEFINER` does not alter.

Nothing disproved. No false positive found in the review.

**The three Low findings are all test-strength or pre-existing**, not defects in the
migration: (1) the orphan-completeness assertion uses a single-orphan fixture, so it
proves cursor-independence but not unbounded completeness; (2) the licensing-role allow
path is exercised before fixtures exist, so it proves authorization rather than a
well-formed response on that identity; (3) the denial fixture picks the second active
profile in the live database and would fail loudly — not silently — if that profile
already held a qualifying role. Item 3 predates this commit.

**Policy and tool adherence: clean.** Correct wrapper, no model or reasoning override,
one persistent named session reused across the round, read-only enforced structurally,
verdict emitted in a single block with the coverage statement attached — none of the
recurring `## Verdict`-omission or discarded-findings failure modes appeared.

**Transport note worth keeping.** The round could not start until a local fault was
repaired: `ai-glm doctor` reported `FAIL health endpoint answers`, and
`server.log` named the cause — `could not resolve item UUID for item designflow-mcp`.
The 1Password item had been **retitled** to "DesignFlow MCP bearer tokens - DevOps and
NAS (production)", which silently broke every title-based `op://` reference in
`mcp.env`, and `op run` aborts the whole env file on one bad reference. The live
`mcp.env` had already been repaired to reference the item by its immutable id
(`f335s4oy3m6n74jmwj74hunrtu`); only the restart was outstanding. This is the second
time a stopped/failing local OpenCode server has been mistaken for an unreliable GLM
provider — see the 2026-08-19 entry above. **Check `ai-glm doctor` and the server log
before recording a GLM provider failure.** Title-based `op://` references are the
underlying fragility; id-based references survive a rename.

## 2026-08-24 review rotation evidence

### shared-db #1418 / PR #1421 — review sequence 286

- Reviewer: Grok 4.6, assigned by the durable round-robin and run through the
  manager-assigned `ai-grok-review` wrapper. Requested `grok-4.6`; the wrapper
  reported returned model `grok-4.6-build`. No model or reasoning override.
- Exact reviewed head: `c7fc09131117670d989838836e1e54a329a651ad`.
- Change under review: `plm.load_pmt_capture_chunk` full-body
  `create or replace` in
  `supabase/migrations/20260824135515_pmt_loader_raw_value_json_null_normalization.sql`,
  plus new `supabase/tests/pmt_raw_value_json_null_contracts.sql`. The fix
  normalizes a present-but-JSON-null `raw_value` key to SQL NULL with
  `nullif(r->'raw_value','null'::jsonb)` so `pmt_amv_raw_value_shape_chk` stops
  refusing an absent optional metadata remainder.
- Verdict: **APPROVE**, with a coverage statement, no Critical, High or Medium
  findings, and one Low finding.
- Low finding: `supabase/tests/pmt_raw_value_json_null_contracts.sql` line 28
  still carries the placeholder `LAST RUN: (fill in after the preview rehearsal)`.
  The reviewer also stated plainly that it did not execute the contract suite
  (no database in the review sandbox) and that CI's `supabase/tests/*.sql` glob
  will run it.
- Confirmed by the reviewer, with file and line citations: `nullif` on `jsonb`
  uses JSONB equality, so only the JSON null scalar collapses to SQL NULL while
  objects, strings, numbers, arrays and booleans pass through unchanged and still
  meet the shape check; the absent-key case was already SQL NULL and stays so;
  the only other `raw_value` read in the function targets
  `plm.pmt_relationship_anomaly` through `->>` into a `text not null` column and
  is a different contract; the `coalesce(r->'raw','{}'::jsonb)` entity reads have
  no shape check and are a pre-existing operator quirk on `main`, not this bug.
- Faithful re-derivation: the reviewer identified the live prior body as the
  third rewrite in `20260814223552_pmt_collection_paramount_term_normalization.sql`,
  confirmed no intervening rewrite, and reported the only differences as the one
  expression plus comments, with the `#964`, `#965` and `#970` behaviours intact.
- Independent verification by the orchestrator review runner (not accepted on the
  reviewer's word): a programmatic unified diff of the two extracted function
  bodies returned exactly two hunks — a five-line `#1418` comment block and
  `r->'raw_value'` to `nullif(r->'raw_value','null'::jsonb)`. `grep` across
  `supabase/migrations` confirmed `pmt_amv_raw_value_shape_chk` is defined once
  (`20260811030000`) and never dropped, altered, disabled or marked `not valid`;
  the new migration mentions it only in comments. `security definer`,
  `set search_path = plm, core, public, extensions`, the two `revoke all`
  statements and the single `grant execute ... to service_role` are byte-identical
  to the prior body. Migration version `20260824135515` is unique in the tree.
- Defects caught: 0. False positives: 0. No claim in the review was disproved.
- Policy/tool adherence: read-only `ai-grok-review` only, run from a detached
  review worktree pinned to the exact head, through the wrapper's own private
  snapshot. No edits, no database calls, no preview, no merge, no production
  contact, no secrets and no licensed rows.
- Continuity: one named persistent session
  (`seq286-pr1421-pmt-json-null`), initial review only, no rebuttal turns needed
  because no Critical or High finding was raised. The wrapper extracted a
  `## Verdict` section on the first attempt — no re-emit turn was required, which
  is an improvement over the eight sequences noted on 2026-08-19.
- Latency: roughly 6.5 minutes of wall clock, 13 internal turns.
- Reported usage: 1,045,053 tokens (219,011 uncached input, 805,504 cached),
  cost **$0.16388034**.
- Final outcome at recording time: APPROVE with nothing blocking merge. Preview
  rehearsal, required checks and the guarded merge remain the orchestrator's
  separate steps.

## 2026-08-27 review rotation evidence

### shared-db #1631 / PR #1634 — review sequence 401

- Reviewer: Grok 4.6, assigned by the durable round-robin and run through the
  manager-assigned `ai-grok-review` wrapper. The returned model was
  `grok-4.6-build`; no model or reasoning override was used.
- Exact reviewed head: `0112ef1d8ddf8b51282553181d37dd8e0bcae38e`.
- Change under review: migration `20260827012253` and the DB Data Admin Scraped
  Properties presentation/tests for #1631. The correction normalizes approved
  Disney and Lucasfilm DCP headings, sources Marvel Creative only from ASGARD,
  and exposes sanitized conflict/unresolved reason, evidence, and guidance.
- Verdict: **APPROVE**, with no blocking finding. The reviewer confirmed the
  exact-identity authority rules, no name or landing-table fallback, restricted
  execution grants, append-only decision history, and sanitized public evidence.
- Defects caught by the final review: 0. An earlier Kimi review of predecessor
  head `2dc9...` correctly requested revision for an unguarded rewrite, missing
  derivation metadata, a stale fixture, ambiguous note text, and a React key;
  those findings were fixed before this exact-head review.
- Policy/tool adherence: read-only wrapper, isolated exact-head worktree, no
  database mutation, no preview/production contact, no secrets, and no licensed
  rows in the recorded evidence.
- Reported usage: 1,897,446 total tokens, including 1,444,608 cached tokens;
  19 internal turns; cost **$0.30106524**.
- Final outcome: APPROVE. Required checks, preview, guarded merge, production
  apply, direct catalog verification, deployment, and authenticated live UI
  acceptance subsequently passed; PR #1634 merged as
  `b2fee568dd544944be60e182a679f0b643362f79`.

## 2026-09-02 review rotation evidence

### shared-db #2152 / PR #2155 — review sequence 1054

- Reviewer: Muse Spark 1.2 Contributor, drawn by the durable rotation and run
  through the manager-assigned `ai-muse` wrapper. Model proven in the wrapper's
  own turn footer as `meta-model-api/muse-spark-1.2-contributor`; no model or
  reasoning override was used, and the wrapper's pinned OpenCode/provider/profile
  configuration passed `ai-muse doctor` byte-for-byte beforehand.
- Exact reviewed head: `58723af4fea7e2f7668e719858019e7183fcf741`.
- Change under review: `scripts/manage-migration-author-lanes.mjs` (+ its test
  file) stops walking `git/matching-refs?page=N` — an endpoint that ignores
  `page`, so every request returned page 1 — and reads the namespace in ONE
  `gh api -i` request, with a structural RFC 8288 `Link` parser, an RFC 9110
  repeated-header join, and a `REVIEW_REF_ROW_LIMIT = 1000` refusal replacing the
  old 6-page ceiling. A later commit at this head recorded one new scanned line
  in `docs/verification/throughput-guard-truth-audit-20260828.json` (235, was
  234) with an `excluded` disposition. The bug had frozen reviewer assignment
  repository-wide once `refs/db-review-verdict` passed 100 refs.
- Verdict line, recorded verbatim:
  `VERDICT: APPROVE 58723af4fea7e2f7668e719858019e7183fcf741`
- Findings independently CONFIRMED by the orchestrator (not accepted on the
  reviewer's word):
  - Wire cost is exactly one counted request per listing. Verified in source:
    `runGitHubCommand` calls `consumeReviewWireRequest()` on every `gh`
    invocation, and `ghRefListing` routes through the same `gh()` helper as
    `ghJson`, so `gh api -i` is charged identically. The 23-of-25 slot-2 budget
    derivation therefore still holds.
  - Truth-audit integrity. A programmatic key-by-key comparison of the audit
    JSON across the two commits returned exactly one added `semantic_key`, zero
    removed, and zero existing entries with a changed `disposition`, `reason` or
    `line_sha256`. The new site is line 931, which reads
    `// parameter name. Anything that does not fit the grammar THROWS: a missing`
    — prose about parser behaviour, not a truth claim about a database object.
    The 234 moved line numbers are offset shifts from the ~100-line insertion.
    `node scripts/check-throughput-truth-audit.mjs` reports `call_sites=235`.
  - Test coverage. Every cited test line was read and the suite run: 400 tests,
    0 failures. The named guards are genuinely asserted — one-request 726-row
    read, `rel="next"` refusal, `prev`/`last` allowed, 1000-row ceiling refusal,
    non-array body refusal, repeated-`Link` join, quoted `rel=next` non-match,
    token-list `rel` matching, and unparseable-`Link` throw.
  - Residual non-blocking observations, both true as stated: a silent
    server-side cap between 727 and 999 rows arriving without a `Link` header
    would pass both guards; and rows lacking `object.sha` are filtered out
    silently at the map step rather than refused (pre-existing behaviour carried
    over from the old implementation).
- Findings disproved: none. Every factual claim the reviewer made was checked and
  held.
- Defects caught by this review: 0 blocking. False positives: 0.
- Policy/tool adherence: read-only `ai-muse` wrapper reviewing its own
  self-contained sandbox clone pinned to the exact head; one persistent named
  session (`pr2155-seq1054`); no edits, no database contact, no preview, no
  merge, no secrets, no licensed rows. The recording turn was run through
  `scripts/run-governed-review.mjs`, which posted the complete findings to the
  pull request and created the create-only durable verdict artifact
  `refs/db-review-verdicts/2152-2155-58723af4fea7e2f7668e719858019e7183fcf741`
  while the exact reviewer lease was still held. The earlier direct wrapper call
  was supplementary diligence only and authorized nothing.
- Continuity: initial review plus one same-session recording turn. Zero rebuttal
  turns — no finding required one. The session survived the second turn with its
  context intact and produced a stricter-formatted restatement on request.
- Verdict-format discipline: the brief stated that a decision word anywhere but
  the final line VOIDS the review. The reviewer complied on both turns, writing
  "my conclusion" throughout and emitting a single terminal `VERDICT:` line with
  the head SHA. `run-governed-review.mjs` accepted it without invoking its
  voiding path.
- Latency: roughly 3.8 minutes for the initial review turn (measured from the
  wrapper's own progress ticks), plus the recording turn.
- Reported usage: 110,933 tokens on the initial turn (94,513 cache hits, 0 cache
  misses). The wrapper reported no cost figure for this session.
- Final outcome at recording time: `PR_NUMBER=2155
  REQUESTED_SHA=58723af4fea7e2f7668e719858019e7183fcf741 node
  scripts/check-exact-head-approval.mjs` reports
  "Exact-head approval verified: PR #2155 head 58723af4... (1 approval(s),
  1 pinned assignment(s))" and exits 0. Required checks, preview and the guarded
  merge remain the orchestrator's separate steps.

## 2026-09-03 — codex-gpt-5.6-sol, shared-db PR #2199 (ColdLion `/divisions` landing table)

Two `ai-codex-review diff-review` runs against the same head `63d8441b37bf41fa7dd798ba313a58d666e2ea53`, read-only sandbox, caller `shared-db-orchestrator`.

- Run `20260903T122923-602328-5026`, 157s, verdict REJECT. Raised one High finding: the migration omitted two source fields by extending an owner ruling made for a different feed, where the governing plan requires a per-feed ruling because omissions are permanent. It also refuted the author's reversibility argument on its own terms — the stored row hash records that a record changed, not what the omitted fields contained. The finding was correct and was escalated to the owner, who ruled.
- Run `20260903T124954-688215-10953`, 214s, verdict APPROVE after the owner ruling was supplied in the brief. No defects at any severity. It did not simply accept the ruling: it re-derived why prerequisite guards, migration ordering and the foreign key make the second author decision safe, and cited exact file lines throughout.

Objective notes: cited line numbers were accurate in both runs; the verdict body agreed with the final line in both runs; no decision word leaked outside the final section once the brief matched the wrapper's own two-line `## Verdict` contract. A first attempt failed with "Codex verdict must be the one final two-line section" because the brief imposed a different verdict format than the wrapper enforces — a brief must not override the wrapper's format contract.


## Field observation — shared-db preview recovery, 2026-09-07

Scope: independent exact-head reviews of [shared-db PR #2528](https://github.com/u2giants/shared-db/pull/2528), the bounded preview-ledger recovery for [issue #2506](https://github.com/u2giants/shared-db/issues/2506). This is execution and review evidence, not a new overall model ranking.

GLM returned `zai-coding-plan/glm-5.3` through pinned OpenCode 1.18.12. The named session `popsg-2506-rehearsal-reset-glm` and server session `ses_f832735f6ffeyRkTnwIP7GOCnx` were reused across the initial review and two refreshed-head reviews. All three saved reports returned APPROVE:

- `acd7f70410df278363f34eca13368ca2be675bc7`, requested 17:13:03Z: provider input 3,813; output 1,304; reasoning 1,710; cache read 66,176; cache write 0.
- `76ac27f90840d9647918a1e44f4ad28899e59a4f`, requested 17:47:23Z: input 598; output 1,457; reasoning 1,327; cache read 103,232; cache write 0.
- `5629a0102544d6e62385f7ba6facd292500a90b2`, requested 18:11:39Z: input 910; output 1,349; reasoning 101; cache read 117,824; cache write 0.

These are the provider's separate counters, not inferred totals or savings. Request timestamps are not elapsed durations. Cost and elapsed latency were not available in these reports.

The final review explicitly rechecked the changed base, preview-only refusal, exact run/artifact bindings, exclusive recovery lock, same-version replay safety, and the report-only agent-contract gate. It distinguished static inspection from tests and live GitHub state that it could not verify inside the review sandbox. The refreshed diff was reported byte-identical to the earlier reviewed patch; this observation does not substitute for a current-head verdict. The matching create-only replacement verdict is `refs/db-review-verdict-replacements/2506-2528-5629a0102544d6e62385f7ba6facd292500a90b2-1696`, object `92ae823ecb5e40d4cfeb62dfd2d1e11e1d03742e`. Review approval alone is not preview, merge, or production acceptance.

Grok assignment sequence 1696 failed before a successful session or recordable verdict. The captured refusal says the wrapper exited 1 and its stderr reason was not recognized. Incident `20260907T181116Z-hetz-grok-2854232` preserves the evidence. Installed version 1.0.5 versus qualified 1.0.13 was an observed discrepancy; it is **not a proven cause** of this failure. No model-quality verdict, token count, cost, or latency can be inferred from that attempt. The failure remained a wrapper-availability observation, separate from GLM's successful review.

Evidence retained privately on vps2: the three dated `glm-popsg-2506-rehearsal-reset-glm-20260907T*.md` reports in the recovery worktree's `.ai/reviews/`, final governed log `/tmp/orch-2536-2506-glm-next.log`, and the incident package under `/worksp/ai-devops/.ai/reviewer-issues/20260907T181116Z-hetz-grok-2854232`. Raw reports and incident contents are not copied into this public document.

## Field observation — PopSG statistics review evidence correction, 2026-09-07

Scope: independent review of [shared-db PR #2513](https://github.com/u2giants/shared-db/pull/2513), issue #2509. This records reviewer behavior and evidence handling, not an overall provider ranking.

The first round targeted head `bcc2603977678db73b4ca12d3ed1312a1bff64e2` and intended base `4f093e3d4c97e4272d147d38e7243ec57d3c08f1`. Both review packets actually used `HEAD~1`, so their displayed diff covered the final evidence commit instead of the complete change from main. Both providers also inspected the full migration and tests, but that does not repair the incorrect diff binding. The coordinator discovered the discrepancy before merge, stopped relying on the recorded approvals, and canceled [guarded merge run 34158202931](https://github.com/u2giants/shared-db/actions/runs/34158202931). Its final state was cancelled, PR #2513 remained open, and no production application occurred. The immutable records remain historical evidence; they were not deleted or silently rewritten.

Muse used `meta-model-api/muse-spark-1.2-contributor` in one persistent session across three turns. The first completed wrapper call did not yield a recordable terminal verdict. The second included a standalone decision plus a terminal verdict; the recorder refused it and preserved a non-authorizing comment. The third produced a recordable verdict. The coordinator also required two substantive wording corrections: transaction rollback proves fixture cleanup, not that a function never writes; and orphan-queue/negative-count speculation was not a demonstrated defect because the join excludes orphan rows and the same-snapshot subset argument establishes nonnegative subtraction. Muse's final response separated inspected SQL from coordinator-reported execution evidence. Its original immutable approval object was `724ccc1aba8010a7e57c376acf630d407a250f25`.

Muse's saved reports supplied these separate provider counters (input/output/reasoning/cache-read/cache-write; provider total): turn 1 `3817/1401/8166/52337/0; 65721`; turn 2 `57853/1528/2108/0/0; 61489`; turn 3 `59624/1356/1864/0/0; 62844`. These are reported counters, not inferred savings or measured latency. No price or billed cost was reported.

GLM used `zai-coding-plan/glm-5.3` through pinned OpenCode 1.18.12 and completed one full review turn. It found no proven blocking defect, explicitly distinguished static inspection from unexecuted tests, and retained non-concurrent index-build and live-path acceptance risks. Its approval replacement object was `13f47a81eadd39405faef1b234e29d883daf7cd2`. Reported counters: input 4086, output 3038, reasoning 2186, cache-read 67328, cache-write 0. No cost or elapsed duration was supplied. This approval also remained insufficient once the packet-base defect was discovered.

Gemini did not provide a review: host quarantine prevented provider execution, preserved by incident `20260907T194756Z-hetz-gemini-3133725`. No model-quality, usage, cost, or latency conclusion follows from that availability incident.

The coordinator's follow-up source inspection established a wrapper defect: Muse exposes neither `--base` nor `--assert-head`; its prompt reader accepts `--prompt` and `--prompt-file`. Preparation calls the packet builder without an explicit base, while the isolated clone removes origin and does not retain a main-branch ref, causing the `HEAD~1` fallback. No supported environment override was found. This is a packet-construction defect, not evidence of poor SQL reasoning. Incident `20260907T201917Z-hetz-muse-3246789` remains open; no wrapper/global repair was performed, and no second paid Muse call was made against replacement head `24fd2c607bf8d43674cb396695bc7d739a5aa523`. The incident's command field is a reconstruction from known session/prompt metadata, not a verified verbatim launcher trace.

### Corrected review round

The corrected round reviewed head `5fec1cee6a2828b127f97031432a2b540a9ad4af` against base `b48f526f87369278e0b173ded6a2d97e729818d6`. Both packet manifests were checked for that exact boundary and the full migration/test diff, including four changed files. The earlier wrong-boundary approvals were excluded from the gate.

Kimi ran locally under Full Access through durable job `e694cd34a3ca-codex-shared-db-2509-preview-stats-kimi`. An initial local start refused before provider execution because the existing issue #1403 Kimi session occupied the execution slot. After that session completed, the actual review ran from 20:41:14Z to 20:48:39Z: the job reported 440 seconds in the provider phase and 6 seconds before provider execution. These component timings are reported separately rather than forced to equal rounded wall-clock timestamps. Requested model was `kimi-code/k3`; the returned model identity, tokens, cache counters, and cost were unavailable. Do not infer them from the requested alias. Its complete report returned APPROVE, with only nonblocking write-pause, warm-cache, and pending UI/production acceptance observations. The durable replacement approval object is `eaf66e51942735e58a769756b498fa4f193f892c`, under `refs/db-review-verdict-replacements/2509-2513-5fec1cee6a2828b127f97031432a2b540a9ad4af-1720`.

GLM reused the persistent conversation `ses_f829355e0ffenXQbVFE4LxnzCO` in `shared-db-2509-preview-stats-glm` for the corrected full-boundary turn. Its saved log `/tmp/2509-corrected-glm.log` returned APPROVE with no blocking finding, retaining index-build write-stall, warm-cache, browser, and production residuals. It explicitly treated live execution evidence as worker-reported rather than reviewer-reproduced. The corrected log did not supply usage, cost, or elapsed timing; none is inferred from the first round. The durable approval is `refs/db-review-verdict-replacements/2509-2513-5fec1cee6a2828b127f97031432a2b540a9ad4af-slot2-1730`, object `3694b352010c933d766ba2abfa1f33a4623a991d`.

At this recording boundary, two correctly bound independent approvals existed. That is review completion, not production completion. No deployment result is inferred from these approvals. Local Grok's doctor qualified installed 1.0.13 and local Gemini's doctor qualified 3.8, but these probes do not prove complete exact-base review capability: Gemini's wrapper also lacks the required base option. Neither qualification is represented here as a successful additional provider review or a repaired Muse incident. The separate Muse incident `20260907T201928Z-hetz-muse-3247472` records the same boundary failure from the review agent's direct inspection; both incident packages remain preserved.


## 2026-09-07: subsequent orchestrator review and capacity evidence

This append-only follow-up preserves PR #317 and records the coordinator's subsequent completed observations. Commit and evidence identifiers reported only as prefixes below remain explicitly abbreviated; no full identifier is reconstructed.

For shared-db issue #2356, GLM returned APPROVE on head prefix `e6c5`, with durable approval prefix `0927bb73`. Its newly reported token counts, elapsed time, cache usage, returned model identity, and cost were unavailable. The separate Grok execution was cancelled; it was not a completed review or an approval. Its actual session identifier begins `01a07da8`; the coordinator reported 1,654,300 tokens and $0.23003856 cost for that execution. No token-category breakdown or independent billing reconciliation was supplied. The preserved incident is `20260907T211954Z-edge-dev-grok-764534`.

For shared-db issue #2509, GLM returned APPROVE on the integration head beginning `d412`, with durable approval prefix `8e1650b38`. New usage and cost metrics were unavailable. Kimi's attempted review stopped for provider usage quota after 7 seconds of provider activity and 7 seconds of preparation. It produced no review; tokens, cache counters, returned model identity, and cost were unavailable. This is not a zero-cost measurement. The incident is `20260907T213817Z-edge-dev-kimi-805796`.

Local Grok's doctor requalified installed version 1.0.13, with reinstatement evidence prefix `b242`; there was no paid provider call in that qualification. Muse's known exact-base capability defect remained unresolved, and no paid Muse call was made for this boundary. Neither observation constitutes an additional independent review.

The slot-2 allocator was blocked by its own request-budget accounting, tracked in shared-db #2550: at least 14 preflight requests plus 12 reserved requests exceed the configured ceiling of 25. The exact preflight count was unavailable. This observation does not establish a GitHub account quota shortage and must not be recorded as one.

The #2509 integration used a normal merge to restore the actual original preview commit to the same pull request's history. The coordinator verified 13 green checks at that integration boundary. This preserves original rehearsal ancestry; it does not invent a new rehearsal or turn a historical recovery into a database apply. At the reporting boundary supplied for this entry, #2509 was still not merged and production was unchanged. These are timestamped observations, not a claim about subsequent deployment state.

## 2026-09-08 — GLM exact-head follow-up, shared-db issue #2356 / PR #2523

Scope: governed review sequence 1820 of the final Asset freshness head `b82a211faf8d3907ba2a0422795660c506888e75`. This supersedes the earlier `e6c5` review as approval evidence for the merged head; it does not rewrite that historical observation.

- Requested and recorded model: `zai-coding-plan/glm-5.3` through pinned OpenCode 1.18.12. The public review record identifies the named session `shared-db-2356-1820` and one completed review turn. It returned `VERDICT: APPROVE b82a211faf8d3907ba2a0422795660c506888e75`.
- Durable verdict: `refs/db-review-verdicts/2356-2523-b82a211faf8d3907ba2a0422795660c506888e75` resolves to object `c6fa088219f6c453ffd8636025d567ef7b1927be`. The verdict and PR head match exactly.
- Confirmed findings: the reviewer verified the four-file contract scope, byte-pinned migration and test, additive/no-row-rewrite design, historical-NULL preservation, chronological constraints, trigger/function security posture, and exact-head evidence binding. It found no blocking defect.
- Nonblocking findings: it identified that the database does not enforce `missing_since >= last_seen_at` and permits replacing a recorded non-null freshness timestamp with another non-null value. It classified both Low because they require a buggy caller and were outside the stated additive contract. The later production result neither disproves nor repairs these gaps. Two informational observations covered conservative post-apply target derivation and the review sandbox's inability to rerun tests or live checks.
- Adherence and continuity: the report distinguished direct static inspection from worker-attested tests and pending CI, kept the final decision bound to the exact SHA, and completed without a rebuttal or correction turn.
- Provider-reported usage: input 2,888; output 1,838; reasoning 2,678; cache read 107,840; cache write 0. These are separate counters, not an inferred total or saving. Elapsed latency and cost were not reported.
- Final outcome: all PR checks passed; PR #2523 merged as `fbd49fe829a33a225805334a0cdba662dfd44084`. Preview run 34249227742 and production run 34249862877 succeeded, including the production evidence gate and automatic apply. The closed issue records live production ledger and catalog verification for migration `20260907152838`, its Asset freshness columns and constraints, enabled trigger, and guard function.

## 2026-09-17/18 — five-reviewer plan-audit rotation (Qwen, DeepSeek, Grok 4.6, Muse; Gemini blocked)

Scope: not a diff review. One implementation plan (`popcre/designflow-frontend` root,
`plan_hts-classifier-confidence-cross-first.md` — the HTS classifier fix after the
"MDF lap desk" misclassification incident, correct code 4420.90.80.00 vs the shipped
4421.99.97.80-at-medium) was audited read-only across seven revisions by four completed
reviewers plus one blocked attempt, with every finding folded into the plan between rounds
and every load-bearing claim re-verified by the supervising session (ZCode/GLM 5.3) against
the repository before adoption. Reports preserved under the target repo's `.ai/reviews/`;
the plan itself records all rounds in its "Review round 1–4" sections.

### Qwen 3.8 Max (`ai-qwen`, round 1) — verdict REJECT

- 26 findings (4 blocker / 11 major / 11 minor). 32 turns, 2.29M input / 43k output tokens
  (Model Studio pay-per-token lane); no dollar figure reported by the wrapper.
- Quality: the best breadth-first auditor of the rotation. It verified the plan's ~30
  file:line claims against the tree, confirmed the dead-code claim for `suggestCrossTerms()`
  (zero production callers), and found the unified zero-evidence predicate need, the
  `callAi()` accumulator/turn-index mechanics that defeat naive chain re-entry, and the
  assertion retire-list problem ("keep tests green" while deliberately breaking six pinned
  assertions). One internal inconsistency of its own (8 vs 9 spec files; 8 was correct).
- Ops dominated the round: the vendored standalone runtime had been deleted from the
  machine (shim pointed at a missing nested path), so the wrapper was hash-quarantined.
  Repair: `install-windows-ai-provider-clis.ps1 -SelectedProvider qwen -QwenVersion
  v0.23.0`, then `doctor --live` and `ai-review-preflight qualify qwen`. Recorded as
  reviewer issue `20260918T002253Z-edge-dev-qwen-369968`, resolved with the full
  installation/qualification/live-review evidence chain.

### DeepSeek (`ai-deepseek-agent send --review`, round 2) — verdict REJECT (BLOCKED on sub-questions)

- 20 findings. Text-and-file transport with NO repository access; the wrapper
  auto-attached the working-tree diff alongside the five files in the brief.
- Quality: found what two repo-reading reviewers missed — the interview-guard counter
  semantics (a question inside a chain let a sub-high classification escape the nudge),
  the client-unenforceability of a prompt-only cap rule, the missing override parameter on
  `buildInitialMessages`, and the STOP error-path matrix. The auto-attached diff cut both
  ways: it produced a "what is actually under review" confusion finding (the diff carried
  unrelated concurrent-session work), yet also let it catch scope entanglement no clean
  snapshot could see.
- Two repo-content claims were wrong (it cited a plan sentence and a file count from the
  attached diff of OTHER sessions' work); both were verified wrong and corrected, and both
  of its recommended fixes were still adopted. Lesson: for a no-repo-access reviewer,
  attach exactly the evidence, and expect the auto-attached diff to leak other agents'
  context into its claims.

### Grok 4.6 (`ai-grok-review`, round 3) — verdict REJECT (84% confidence)

- 17 findings (3 blocker / 11 major / 3 minor). 13 turns, 798,750 tokens (647k cached),
  **$0.2548** — real-money reporting; ~11 minutes wall.
- Quality: the best finding-per-finding round of the rotation. Its headline blocker was
  the rotation's single most important catch: the plan's guard fired only on sub-high
  confidence, so the incident's CONFIDENT wrong model would say `high` under the revised
  prompt and ship 4421.99 with zero heading lookups — the incident's complete path,
  survived three earlier audits. It also caught an over-correction (demoting honest `high`
  after three successful lookup rounds = forcing confidence down), the silent
  `catchError(() => of([]))` swallow in `suggestCrossTerms` with the spec line pinning
  that silence, and the optional-`authorityStatus` predicate bug. No claim was disproved
  on verification.

### Muse (muse-spark, OpenCode engine, `ai-muse` persistent session, round 4) — verdict REVISE

- 10 findings (2 blocker / 4 major / 4 minor), 80% confidence. First non-REJECT of the
  rotation.
- Quality: the stale-claim specialist. It re-verified the plan's pinned line references
  and docs claims against the tree (only 2 stale pins found — both in the plan, fixed),
  and its two blockers were **fold-sync errors introduced by the previous round's own
  revision**: E2 Done-gate bullets still demanding the OLD cap semantics after A4 had been
  corrected, and a "count the boolean" instruction left behind after the predicate fix.
  Its majors closed the coverage-not-count gap (one irrelevant lookup must not unlock a
  confident classification — reinstating a deleted tracking set, this time with semantics)
  and success-only counter semantics (all-failed fetch rounds never unlock a card).
- The persistent named session makes a cheap "confirmation turn" possible: `ai-muse ask`
  on the same session re-audits the next revision with its accumulated context intact
  (the repo snapshot refreshes each turn). Doctor all-PASS; cleanest ops of the rotation.

### Gemini 3.8 Flash (`ai-gemini`) — BLOCKED before start

- Quarantined by the hash-bound live-qualification gate; two sanctioned
  `ai-review-preflight qualify gemini` attempts ran the live review to completion but
  failed durable-evidence publication with the identical error ("sandbox evidence source
  differs from invocation" → "could not reserve durable evidence"), from both a dirty and
  a fully clean repo — a structural defect in the qualification evidence path, not an
  environment problem. Allowance was 100% on both buckets and the runtime was present.
  Recorded as open reviewer issue `20260918T005355Z-edge-dev-gemini-549175`; no audit
  performed, no quarantine bypass attempted.

### Cross-cutting observations

- **Trajectory:** REJECT-26 → REJECT-20 → REJECT-17 → REVISE-10, with the finding TYPE
  shifting from design gaps (rounds 1–3) to synchronization errors between plan sections
  (round 4). That shift is the convergence signal: the rotation was stopped when a round
  found nothing structural, only fold debris.
- **Every round found what all previous rounds missed.** The false-high hole — the
  incident's exact failure mode under the new prompt — survived three audits. A
  single-reviewer gate on this plan would have shipped it.
- **Verify-every-claim discipline is not optional:** two of four reviewers made wrong
  repo-content claims (DeepSeek twice; Qwen once, self-inconsistent), and only
  supervisor verification caught them. None of the wrong claims invalidated the
  recommended fixes, but adopting them unverified would have propagated errors into the
  plan.
- **Fold-in is itself error-prone:** the highest-risk moments were not the reviews but
  the revisions between them — round 3's fold left two sections contradicting each other,
  and only round 4's stale-claim specialist caught it. A rotation is not done when a
  review returns findings; it is done when a re-audit of the FOLDED revision returns
  nothing structural (the confirmation turn).
- **Transports differ enough to change findings:** repo-reading snapshots (Qwen, Grok,
  Muse) verify file:line claims; text-and-file (DeepSeek) cannot, but sees the attached
  diff; the persistent session (Muse) uniquely enables cheap same-context re-audits.
  Rotating across transports rotated the failure modes each reviewer could catch.
