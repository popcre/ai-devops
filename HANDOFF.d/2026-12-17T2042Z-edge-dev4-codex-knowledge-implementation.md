---
issue: 3625
status: OPEN
owner: Codex implementation lead for #3625
---

# Repository knowledge implementation after the MG review

## 0. Business decisions only the owner can make

None outstanding. Consult Albert only if a material proprietary rule remains unresolved after checking authoritative sources and independent review.

## 1. Application

The shared engineering toolkit supports agents working on POP CRM, DesignFlow, PopDAM and Oracle. Each application needs its own engineering memory. Oracle's business operations product remains separate.

## 2. Purpose

Preserve settled decisions during long sessions and at close. Teach new sessions the application and topic map first, then retrieve only relevant evidence. Reviewers need sufficient independent context to catch incorrect assumptions.

## 3. Verified state

Use the [current plan and STATUS](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md) and [parent with all six children](https://github.com/popcre/ai-devops/issues/3625). The [original pilot](https://github.com/popcre/ai-devops/pull/3637) and [revised specification](https://github.com/popcre/ai-devops/pull/3650) merged. GLM amendments were incorporated. Carbon High, DeepSeek and Codex agreed after challenge. All six issue specifications were checked against the revised plan. No pilot stage was implemented or deployed here.

The [shared map](https://github.com/popcre/shared-db/pull/7790), [routing](https://github.com/popcre/ai-devops/pull/3626) and [refresh](https://github.com/popcre/ai-devops/pull/3627) are interim work. Keep reminders through Stage 5 parity. No database changes or reservations to resume.

## 4. Failed approaches

[Buyer incident](https://github.com/u2giants/popcrm-web/issues/91) tests encoded the wrong population. Phrase matching missed everyday requests and ranking elevated an exception above policy. [Claude's MG incident](https://github.com/popcre/ai-devops/issues/3625#issuecomment-7815240330) mistook an existing row for permission, collapsed matching labels across parents and supplied a reference the recipient could not use. A Git-only check can skip temporary outputs. A separate folder alone cannot hide answer keys.

## 5. Findings

A contact must belong to an active or potential customer company to qualify as a buyer. Verify both inclusion and exclusion against current policy. For merchandise groups (MG), separate existing inventory from allowed creation. Check full ancestry, division letter, both trees and destination access. Follow the [evaluation decision](https://github.com/popcre/ai-devops/blob/main/docs/decisions/2026-12-17-repository-knowledge-evidence.md).

## 6. Execution order and gates

1. Refresh main in a new isolated worktree. Check [Stage 1](https://github.com/popcre/ai-devops/issues/3631) for concurrent ownership. Read plan §§9–10 and downstream criteria. Inventory application authorities, clients, startup paths and existing safeguards. Verify all required combinations are recorded.
2. Before freezing the baseline, implement the buyer replay and six public MG cases covering request validity, identity, conflict, destination, intent and reviewer omission. Verify positive controls and near misses, including genuinely valid new children. Record which sources were read and separately grade the final workbook and message.
3. Prepare independent hidden variants. Isolate subjects from answers, history, caches, evaluator and public routes. Probe isolation before scoring. Freeze inputs, expectations, authority revisions and rubric. Preserve any earlier baseline. Capture actual misses without changing expected results. Stage 1 passes only with its suite and acceptance evidence.
4. Follow the plan through decision recovery, capture and retrieval, reviewer delivery and cross-client trials. Update STATUS and the existing child at each verified gate. Compare direct lookup with a derived index using matched trials. Require independent final-output checks, live proof and rollback evidence per Stage 6 before claiming success.

## 7. Constraints

Use versioned Markdown as authority. Keep raw captures and keys private. Never feed this handoff or the grading plan to subjects. Simulate deliveries and imports. Keep app validation in its owning repository. No new model veto or automatic promotion of chat into policy.

## 8. Access

GitHub access verified for the toolkit and four DesignFlow identities. Recheck individual client access before trials. Use Python and Bash per plan. No production credentials needed for baseline fixtures.

## 9. Risks and audit

Real client isolation, compaction recovery, application parity and pre-release interception remain unproven. Invalidate contaminated trials. Report detection-only routes separately. Preserve gaps on the owning child.

Closeout audit — Can a new lead start unaided? Yes, §§3 and 6 identify the starting issue and checks. Can they recover prior decisions and failed attempts? Yes, §§4–5 and 7 link evidence and constraints. Can they distinguish publication from verified performance? Yes, §§3, 6 and 9 identify the unrun trials and proof standard.
