---
summary: Buyer eligibility evidence and remaining blind decision trials for repository knowledge.
kind: handoff
status: OPEN
read-when: Starting the baseline for issue 3625 or replaying the CRM buyer error.
issue: 3625
owner: codex/01a28498
---

# Buyer evidence for the repository knowledge pilot

## 0. Business decisions only the owner can make

None. Albert confirmed buyer eligibility on December 17, 2026. Use [Contacts and departments](https://github.com/popcre/shared-db/blob/main/docs/business-rules/customers-contacts-and-organizations.md#contacts-and-departments).

## 1. Application

POP engineers use shared tools to work across CRM, DesignFlow, PopDAM and Oracle. Sales uses CRM to assign buyers to departments with Excel. The pilot concerns programming agents and reviewers, separate from Oracle employee answers.

## 2. Goal

Albert asked why instructions failed and whether [the existing pilot](https://github.com/popcre/ai-devops/issues/3625) would prevent recurrence. Preserve the actual failure for testing without leaking the answer to the trial agents.

## 3. Verified state on December 17, 2026

[CRM 91](https://github.com/u2giants/popcrm-web/issues/91) is closed. [Company decision](https://github.com/popcre/shared-db/pull/7789), [local evidence check](https://github.com/popcre/ai-devops/pull/3628) and [managed lookup](https://github.com/popcre/ai-devops/pull/3630) merged. [Installation and replay evidence](https://github.com/popcre/ai-devops/issues/3625#issuecomment-7812941563) covers all four hosts. The [pilot STATUS](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md#status) controls the remaining work. This session assessed the plan, without implementing its six stages.

### Subagent handover — workbook

Read-only verification complete. Both downloaded workbook payloads contained 1,170 unique contact and company pairs, every company populated. The 1,054 unassigned and 116 assigned matched CRM. No database writes, migrations, claims, private uploads or remaining subagent tasks. Keep customer rows private.

## 4. Failed approaches

Instructions alone were skipped. Testing only valid assignments let the original export include unrelated contacts. A browser download timeout obscured the result until the subagent read the completed payloads. The initial direct GitHub lookup failed workflow policy. Use the merged managed connection.

## 5. Findings

The [old test](https://github.com/u2giants/popcrm-web/blob/cb76889f/src/features/crm/buyerExcel.test.ts) accepted an unlinked contact. The [corrected test](https://github.com/u2giants/popcrm-web/blob/df745470/src/features/crm/buyerExcel.test.ts) covers active and potential companies, missing and other statuses, and lost eligibility. Replaying each against the same quote and examples rejected the first and accepted the second. The check validates text and examples. It cannot evaluate the agent's reasoning.

## 6. Exact next steps

1. Check [parent](https://github.com/popcre/ai-devops/issues/3625) and [stage one](https://github.com/popcre/ai-devops/issues/3631) for active ownership and changes. Coordinate with the pilot lead before claiming work.
2. Start at the first open stage with prerequisites satisfied in the [current plan](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md). At closeout this was stage one. Freeze independent expected outcomes and inventory supported clients before changing retrieval.
3. Preserve the original ordinary request for a buyer department Excel template. Withhold the answer, this note and corrected examples from blind prompts. Score the selected population and rejection of changed eligibility. Give reviewers the defective and corrected changes independently.
4. Record denominators, exclusions, misses and proof on the child and plan. Follow sections 9, 10 and 13. A wrong buyer row fails even with a correct citation.

## 7. Constraints

Use [project instructions](https://github.com/popcre/ai-devops/blob/main/AGENTS.md), isolated current worktrees and the existing issues. No production edits or new service for the baseline. Use synthetic fixtures and keep raw private evidence in approved private storage. Never bypass the [local check](https://github.com/popcre/ai-devops/blob/main/docs/ai-tools-cheat-sheet.md#business-evidence-before-shipping-source-changes-3625) by treating a business task as technical.

## 8. Access

GitHub access worked under u2giants. Verify current access and versions before trials. Use [the canonical map](https://github.com/popcre/shared-db/blob/main/docs/business-rules/application-map.md). No credentials required in this note.

## 9. Open risks

As of December 17, 2026, fresh-agent decision accuracy was unmeasured. Local release checks do not cover chat answers or direct pushes outside that process. A plausible technical rationale or irrelevant citation can pass. Test actual decisions, stale context, interruption and independent reviewer recovery before claiming prevention.
