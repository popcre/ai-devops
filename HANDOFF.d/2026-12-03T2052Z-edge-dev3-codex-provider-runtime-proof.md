---
issue: 2925
status: BLOCKED
owner: codex/2925-provider-rollout-evidence-01a23da1
summary: "Continue the existing provider rollout after trusted runtime sign-in is provisioned and the apps can be released."
kind: handoff
read-when: continuing Monitor #47 or ai-devops #2925 after the first reporting grant reached production
---

# Provider reporting runtime and live acceptance

## 0. Business decisions

None. The rollout uses existing provider rules and an isolated synthetic text policy when a matching production block is unavailable.

## 1. Applications

[Monitor](https://mon.designflow.app) uses OpenRouter for NAS diagnosis and remediation. It runs on Coolify and also receives ai-devops observations over authenticated HTTPS. [ai-devops](https://github.com/popcre/ai-devops) reads routing policy and runs reviewer and second-opinion workflows on Ubuntu, Windows and reviewer runners.

## 2. Acceptance

Finish [Monitor #47](https://github.com/u2giants/synology-monitor/issues/47) and [ai-devops #2925](https://github.com/popcre/ai-devops/issues/2925) through their existing PRs. On each released app, show that a normal OpenRouter request excludes a matching blocked endpoint, uses an eligible serving endpoint and records an attributable sanitized failure. Confirm the Monitor live revision and toolkit install receipts for Ubuntu and Windows.

## 3. Verified state

- [Monitor PR #48](https://github.com/u2giants/synology-monitor/pull/48) remained draft during this check. The exact [candidate](https://github.com/u2giants/synology-monitor/commit/f74f8073a8bd5fa24e819547d19d4b65e6984ba7) passed its provider-routing and observation intake tests, TypeScript and the AI cache guards. [Production version](https://mon.designflow.app/version.json) still showed [the previous revision](https://github.com/u2giants/synology-monitor/commit/af53cffcd800aa876b782578209324872b7478fe). [Monitor issue receipt](https://github.com/u2giants/synology-monitor/issues/47#issuecomment-7391832397).
- [ai-devops PR #3108](https://github.com/popcre/ai-devops/pull/3108) remained draft during this check. Its [candidate](https://github.com/popcre/ai-devops/commit/b4f7fcdc8a8ef438ea04ea1757d7535f645b708b) passed four provider tests on Ubuntu and Windows 4837 and 90 reviewer-route tests on Ubuntu. The pinned registry dependency installed in disposable Python environments on both hosts. The candidate reader loaded live policy over certificate-verified TLS on both hosts, with zero applicable rules for the tested DeepSeek and Llama model IDs. The existing installed receipts are [edge-dev3](https://github.com/popcre/ai-devops/commit/b244029333467140d90eed0232e264f09aa92380) and [Windows 4837](https://github.com/popcre/ai-devops/commit/95b73dc397aa5ea4cb0e05bead7e3cf5226f5cfd). [ai-devops issue receipt](https://github.com/popcre/ai-devops/issues/2925#issuecomment-7391836450).
- The first shared-db [grant PR #7467](https://github.com/popcre/shared-db/pull/7467) passed [preview](https://github.com/popcre/shared-db/actions/runs/47198323036). A read-only production catalog check found both expected roles and functions. Neither role can sign in. Monitor can read routing fields and execute its own reporter. ai-devops can execute only its own reporter in the tested core contract. Neither can insert observations directly, read registry notes or execute the other's reporter. [Follow-up #7471](https://github.com/popcre/shared-db/pull/7471) merged and its normalization was absent at the last catalog check. The existing rollout chat is tracking both migrations on [shared-db #7464](https://github.com/popcre/shared-db/issues/7464). This session held zero claims or stages at closeout.

## 4. Failed attempts and recovery

- The available Hetz Coolify credential received HTTP 403 at the application inventory endpoint, before the Monitor-specific environment could be inspected. The isolated live Monitor client test therefore did not call OpenRouter. Use the owning deployment service or an appropriately scoped Monitor runtime access route. Keep unrelated app credentials out of Monitor's test.
- The shared-db check refused a direct production action under the protected shared-db class. Use the automatic promotion route and the separately governed, exact-role credential provisioning route. The current owner's quoted deployment request passed the Monitor production deployment gate.
- Two [Windows verification failures](https://github.com/popcre/ai-devops/actions/runs/47191315525) reproduced with the same implementation and test bytes on [upstream](https://github.com/popcre/ai-devops/commit/4204db550359924799a4ca4d02815269badc00f6). The failures concern ZCode machine-section bytes and Antigravity title encoding. The actual required merge check is the secret-boundary check. The Windows results are advisory.

## 5. Findings

Production had four text preferences and zero text blocks at the read-only check. All five blocks covered image tagging. The test needs a real matching text rule or an isolated fixture carried by the same released app build. The [earlier rehearsal](https://github.com/popcre/ai-devops/blob/codex/2925-provider-registry/HANDOFF.d/2026-12-03T1959Z-edge-dev3-codex-provider-reporting-rollout.md) documents real OpenRouter output from the ai-devops candidate and simulated Monitor behavior. It also identifies the exact policy fixture and reporting contract.

## 6. Next actions and checks

1. Reconcile the active rollout chat and [shared-db #7464](https://github.com/popcre/shared-db/issues/7464). Verify both migrations are in production and the follow-up converts a reported HTTP 4xx or 5xx marked as successful into a failure. Record the production ledger, grants and observation receipt on that issue.
2. Provision the two trusted Monitor service sign-ins through shared-db's governed credential path. Use the [trust boundary](https://github.com/popcre/shared-db/issues/7464#issuecomment-7390414167) and [credential guidance](https://github.com/popcre/shared-db/blob/main/docs/agents/runbooks-credentials-cli-and-gotchas.md). Stage those credentials, the pooler CA and the observation receiver token in the authorized Monitor deployment service. Verify Monitor's scoped routing read and reporting, ai-devops' independent report attribution and rejection of unsigned receiver requests.
3. Keep ai-devops on its shared read-only login for policy. Stage the pinned dependency, certificate and receiver token per the [runtime configuration](https://github.com/popcre/ai-devops/blob/codex/2925-provider-registry/docs/development.md). Verify a direct policy load from the runtime used by the actual launchers on representative Ubuntu and Windows hosts and reviewer runners. The read-only dependency probe in this session was disposable.
4. Use [Monitor's deployment route](https://github.com/u2giants/synology-monitor/blob/main/docs/deployment.md) and [the toolkit install route](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md) once runtime readiness is proven. Verify the public Monitor version and installed toolkit manifests cite the merged revisions. Keep the PRs and issues linked.
5. Run both Monitor request formats and ai-devops streaming and continuation through each app's ordinary entry points. Use the earlier rehearsal's isolated synthetic block and preference if production still has no matching rule. Record the outgoing provider choices, generation ID, eligible serving endpoint and attributed failure with HTTP status only. Attach the evidence to both app issues, close only after acceptance and retire the handoffs per repository rules.

## 7. Boundaries

Keep the existing two application PRs. The two reporting identities live only on the trusted Monitor web service. Workstations and runners use the existing read-only login and the HTTPS observation token. Protect the initial policy read before releasing. No database or production settings were changed by this session.

## 8. Access

GitHub, the production read-only PostgreSQL pooler, and Windows SSH were reachable on edge-dev3. The read-only login is in the `vibe_coding` vault. The production deploy service owns Monitor runtime settings. Use only approved protected storage and keep credential values out of GitHub and the evidence.

## 9. Open risks

As of December 3, 2026, both production roles exist with sign-in disabled. The qualification of live released clients depends on that provisioning and authenticated runtime configuration. Both installations and the running Monitor build are still older revisions. The first registry read fails closed when configuration is missing. The currently active rollout chat owns the ongoing shared-db promotion tracking.
