---
issue: 2925
status: OPEN
owner: codex/2925-provider-release-handoff
---

## 0. Business decisions

None. Finish the two releases without asking Albert to operate the platforms.

## 1. Applications

[Synology Monitor](https://github.com/u2giants/synology-monitor) is the Coolify-hosted operations monitor. Its issue agent calls OpenRouter. [AI DevOps](https://github.com/popcre/ai-devops) is the installed Ubuntu and Windows toolkit. Its reviewer calls use OpenRouter and send sanitized observations through Monitor.

## 2. Goal

Use the company-wide OpenRouter provider policy for both apps, including provider order and exclusion. Close [Monitor #47](https://github.com/u2giants/synology-monitor/issues/47) and [AI DevOps #2925](https://github.com/popcre/ai-devops/issues/2925) after real requests through both released entry points show the policy and sanitized observations in effect.

## 3. Current state

- [Monitor #48](https://github.com/u2giants/synology-monitor/pull/48) and [AI DevOps #3108](https://github.com/popcre/ai-devops/pull/3108) already hold the commits and were open at last inspection. Use these PRs. Their isolated worktrees had clean trees and synchronized branch tips.
- [Exact-head Monitor rehearsal](https://github.com/u2giants/synology-monitor/issues/47#issuecomment-7392906484) used a real OpenRouter fixture request, exercised the active health and model path and legacy Chat and Responses shapes, and recorded the rejected endpoint. AI DevOps' real isolation fixture and Ubuntu/Windows checks are covered on [#2925](https://github.com/popcre/ai-devops/issues/2925). Production acceptance remains separate.
- [Shared database grants receipt](https://github.com/popcre/shared-db/issues/7464#issuecomment-7392373144) shows both least-privilege roles delivered. The independent [login activation PR #7475](https://github.com/popcre/shared-db/pull/7475) was open and merge-blocked at last confirmed check. The latest direct role-catalog check still found both logins disabled.
- [Coolify staging receipt](https://github.com/u2giants/synology-monitor/issues/47#issuecomment-7392763989) covers four exact production values and their inert preview counterparts. [Replacement-key receipt](https://github.com/u2giants/synology-monitor/issues/47#issuecomment-7393017539) records the release owner's separate successful staging. Monitor's public version was still the prior commit after staging.

## 4. Dead ends

- The prior Monitor credential returned HTTP 401 on OpenRouter key and model metadata. A protected fingerprint matched the old disabled record without disclosing its value. Leave that record disabled. The replacement was already staged by the release owner, so repeating catalog calls or issuing another key adds no value.
- An initial generic Coolify credential returned 403. The approved Root Team configuration and the exact Monitor application route worked with an explicit Monitor preflight user agent. API create may copy an environment entry into preview. The staging proof created inert rows first, verified scope-specific PATCH with sentinels, and patched only the real production rows. Reuse the receipt and avoid re-creating the four keys.
- Manual database role enablement is gated. The separate shared-db owner is handling the protected promotion. Keep existing application starts safe until the roles authenticate normally.

## 5. Important findings

Monitor's trusted server stores two separate least-privilege database identities. Monitor reads routing and reports its own observations. AI DevOps uses its own writer identity indirectly through the authenticated HTTPS reporter and reads the registry under a read-only identity. See [the database grant receipt](https://github.com/popcre/shared-db/issues/7464#issuecomment-7392373144) and both app PRs for the exact contracts.

The old Monitor OpenRouter key had a $15 daily limit. The replacement receipt confirms the original limit and workspace were preserved, preview stayed free of the production key, and the replacement passed the model catalog read.

## 6. Resume in this order

1. Check [shared-db #7475](https://github.com/popcre/shared-db/pull/7475) and its production promotion with the existing owner. From the authorized protected path, prove both new identities support TLS-authenticated operations within their allotted privileges. A merged PR alone does not meet this gate.
2. Coordinate with the named rollout owner in [Monitor #47](https://github.com/u2giants/synology-monitor/issues/47). Deliver [Monitor #48](https://github.com/u2giants/synology-monitor/pull/48) via its [immutable build, pin, and deployment procedure](https://github.com/u2giants/synology-monitor/blob/codex/47-provider-registry/docs/deployment.md). Confirm the public SHA matches the intended merged SHA, then drive one approved, bounded request through the normal Monitor path and verify provider order and exclusion, serving provider, and the corresponding sanitized record. Capture an approved rejected-path observation if required. Keep previous immutable image and configuration rollback references.
3. Deliver [AI DevOps #3108](https://github.com/popcre/ai-devops/pull/3108) via the merge queue and [protected toolkit install](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md). Do not advance the installed checkout with a plain pull. When Monitor's HTTPS reporter is live, drive the normal installed reviewer entry point with its approved scoped input and verify order and exclusion, serving provider, and a corresponding sanitized reporter observation. Keep exact Ubuntu and Windows installation and runtime evidence consistent with the repository's platform rules.
4. Post signed, sanitized acceptance evidence to the two existing issues. Close an issue only after live proof for that application. Preserve a pending live-proof item on the same issue if a platform refuses an operation.

## 7. Constraints

Avoid duplicate PRs, parallel releases, changes to native Monitor model selections, and duplicate fixture inference. Use the authorized task gates, protect secret values, and keep production values out of preview. Coordinate with the current release owner before mutating Monitor.

## 8. Access

Use protected 1Password references from the vibe_coding vault and the exact platform owner routes recorded in the two staging receipts. Keep keys, bearer values, passwords, and connection strings out of commands, logs, and GitHub. The earlier [draft implementation handoff](https://github.com/popcre/ai-devops/blob/codex/2925-provider-registry/HANDOFF.d/2026-12-03T1938Z-edge-dev3-codex-provider-list-adoption.md) holds implementation and test context. Reconcile its blocker descriptions against the receipts above.

## 9. Unresolved risks

The remaining dependency at 4:38 PM EST on December 3, 2026 was protected database role activation. After activation, verify the deployed Monitor revision and the actual policy handling before using it as the toolkit's reporter. Preserve the two open issues until both distinct normal paths have been proven. No separate issue or application PR is needed.
