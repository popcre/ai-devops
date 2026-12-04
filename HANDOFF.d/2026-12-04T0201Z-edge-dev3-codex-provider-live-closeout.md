---
issue: 2925
status: OPEN
owner: codex/2925-provider-rollout-closeout
---

## 0. Business decisions

None. Finish the existing releases and continue using synthetic inputs for the scoped tests.

## 1. Applications

[Monitor](https://mon.designflow.app) operates storage and issue workflows. [AI DevOps](https://github.com/popcre/ai-devops) is the installed Ubuntu and Windows toolkit and reviewer-runner software. The applications use the shared OpenRouter provider rules. Toolkit clients report sanitized outcomes through Monitor.

## 2. Goal

Complete [Monitor #47](https://github.com/u2giants/synology-monitor/issues/47) and [AI DevOps #2925](https://github.com/popcre/ai-devops/issues/2925) after proving both normal routes apply the company provider preferences and exclusions and report the result.

## 3. Verified state

- [Shared-db #7475](https://github.com/popcre/shared-db/pull/7475) merged and its [production apply job](https://github.com/popcre/shared-db/actions/runs/47238569196/job/144725279295) succeeded. A protected read-only TLS connection to the production session pooler authenticated as each exact role, confirmed `rolcanlogin=true`, and used an explicitly read-only transaction.
- [Monitor #48](https://github.com/u2giants/synology-monitor/pull/48) merged at [cb211fae](https://github.com/u2giants/synology-monitor/commit/cb211fae6cebcb7261fb263d2f34a5619458b580). Its [web delivery workflow](https://github.com/u2giants/synology-monitor/actions/runs/47247027174) passed. The release tag exists in GHCR, Coolify reports the exact immutable tag, and [the public version check](https://mon.designflow.app/version.json) returned that merge commit.
- Coolify's sanitized diagnostic for that SHA showed a normal Monitor-model reply served by Cohere, generation `gen-1796349288-bJkYHvfsrbyFJ8cjF3V7`, and the separate intentional HTTP 401. A bounded, read-only query verified two production Monitor/text observations for the exact model `deepseek/deepseek-v4.1-flash-1017`: Cohere/`ok` and unknown/`http_error`/`http=401`.
- The production receiver rejects an unauthenticated malformed request with HTTP 401. With the official reporter token it reaches input validation and rejects the same malformed body with HTTP 400. These checks send no valid observation. A normal toolkit submission and corresponding stored observation remain to be proven.
- [AI DevOps #3108](https://github.com/popcre/ai-devops/pull/3108) is open. Its existing Windows and Ubuntu fixture and tests are recorded on [#2925](https://github.com/popcre/ai-devops/issues/2925). No deployment or issue closure was performed by this wrap-up.

## 4. Failed attempts and recovery

The previous release chat was interrupted after starting the official Monitor release. A cached early version response showed the previous release. The later cache-bypassed read and Coolify exact tag agreed on the new release. Do not rerun the successful build, the database promotion, or the positive and negative Monitor calls to reproduce already saved evidence. The app API did not include the actual post-deployment command under the field checked, so an empty field is not proof of cleanup.

## 5. Important findings

The live diagnostic model had zero matching production wildcard or text provider rules. Its success and failure establish deployment and stored observations. The earlier [scope-matched Monitor fixture](https://github.com/u2giants/synology-monitor/issues/47#issuecomment-7392906484) is the evidence for outbound exclusions and preference. Preserve the production rule list while obtaining any additional acceptance required on #47. The [current coordinator handoff](https://github.com/u2giants/popdam3/blob/main/HANDOFF.d/2026-12-04T0143Z-edge-dev3-codex-provider-coordinator.md) and [earlier app handoff](https://github.com/popcre/ai-devops/blob/codex/2925-provider-release-handoff/HANDOFF.d/2026-12-03T2138Z-edge-dev3-codex-provider-release.md) contain pre-deployment details.

## 6. Exact continuation

1. Confirm custody with the rollout owner before modifying Monitor. Read [the diagnostic staging receipt](https://github.com/u2giants/synology-monitor/issues/47#issuecomment-7396804189). Use the authorized Coolify path to verify that the exact one-time command was cleared, or clear just that temporary command via the protected route without changing the running release. A scoped readback must establish it cannot run on the next deployment.
2. Reconcile the approved combined Monitor fixture and production evidence against #47. Complete any remaining policy or receiver proof through the accepted scoped route. Accept a valid HTTPS assignment only when a corresponding real governed toolkit request and correctly attributed sanitized row are available.
3. Release the existing [toolkit PR #3108](https://github.com/popcre/ai-devops/pull/3108) through the protected queue and [supported install](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md). Confirm the released code on Ubuntu, Windows, and the actual reviewer runner. Use a scoped test through the installed normal reviewer command with an eligible preference and exclusion and verify a correctly attributed sanitized observation through Monitor.
4. Post signed evidence and close each existing issue only when its own acceptance is complete.

## 7. Constraints

The production roles and deployed Monitor are healthy. Avoid new app PRs, duplicate releases, reusable credentials in preview, native model selection changes, and manual database writes. If the normal release or proof route refuses, preserve the exact refusal on the existing issue.

## 8. Access

Use runtime references in the protected vibe_coding vault and the [Monitor scoped settings receipt](https://github.com/u2giants/synology-monitor/issues/47#issuecomment-7392763989). Keep all credential values, request bodies containing private material, and raw logs out of tickets.

## 9. Risks

Monitor's real matched-policy fixture and production diagnostic exercised separate configurations. An ordinary live diagnostic with no matching rule cannot prove the rule contents. No positive receiver receipt, proof of temporary command removal, or released toolkit outcome was verified in this wrap-up. Keep both issues open while those items are reconciled.
