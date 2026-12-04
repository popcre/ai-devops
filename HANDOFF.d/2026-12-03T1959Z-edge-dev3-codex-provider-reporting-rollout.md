---
issue: 2925
status: BLOCKED
owner: codex/2925-provider-registry
summary: "Finish the Monitor and ai-devops provider rollout after shared database promotion and authorized runtime provisioning."
kind: handoff
read-when: resuming the linked Monitor or ai-devops OpenRouter rollout
---

# Provider reporting and rollout

## 0. Business decisions

None. Keep the existing provider policy and the two issues' acceptance
criteria. The test fixture has no effect on the shared policy.

## 1. Applications

[Monitor](https://mon.designflow.app) uses OpenRouter for NAS diagnosis
and remediation. [ai-devops](https://github.com/popcre/ai-devops) calls
OpenRouter in its reviewer and second-opinion routes on Ubuntu, Windows,
and reviewer runners. Both use the [company registry contract](https://github.com/popcre/shared-db/blob/main/docs/ai-provider-registry.md).

## 2. Acceptance

Finish [Monitor #47](https://github.com/u2giants/synology-monitor/issues/47)
and [ai-devops #2925](https://github.com/popcre/ai-devops/issues/2925).
Prove a normal released request per app carries the matching blocked
endpoints in `provider.ignore` and preferred endpoints in `provider.order`,
is served by an eligible provider, and records an attributable failure.
Keep both issues open until their live proof checks pass.

## 3. Published state and evidence

- [Monitor draft #48](https://github.com/u2giants/synology-monitor/pull/48)
  includes [the reporting receiver and tests](https://github.com/u2giants/synology-monitor/commit/f74f8073a8bd5fa24e819547d19d4b65e6984ba7).
  TypeScript, three provider tests, and AI cache guards passed. Both
  candidate request formats read scoped fixture policy and produced the
  expected request fields in the local rehearsal. Its test 503 was
  stored as a Monitor observation. [Live version endpoint](https://mon.designflow.app/version.json)
  showed the old build. [Monitor evidence](https://github.com/u2giants/synology-monitor/issues/47#issuecomment-7390525491).
- [ai-devops draft #3108](https://github.com/popcre/ai-devops/pull/3108)
  includes [the reporter and tests](https://github.com/popcre/ai-devops/commit/b33ff9e455cd5e4efda92a782662e1f267b20fd3).
  Four focused provider tests and 90 reviewer-route tests passed on Ubuntu.
  A real OpenRouter stream through the candidate relay and a disposable
  text policy excluded `sail-research/fp4/us` and `sail-research/fp4`,
  preferred `fireworks`, and returned HTTP 200 from Fireworks
  (`gen-1796327754-uUqzje5ZRnMRuGNlrjQy`). A request pinned to a blocked
  endpoint returned HTTP 404. The Monitor candidate rejected an unsigned
  request and stored both authenticated ai-devops observations through the
  role-scoped connection over TLS. [Evidence](https://github.com/popcre/ai-devops/issues/2925#issuecomment-7390531596).
- [Shared-db #7467](https://github.com/popcre/shared-db/pull/7467) serves
  [work issue #7464](https://github.com/popcre/shared-db/issues/7464) and
  [reservation #7466](https://github.com/popcre/shared-db/issues/7466).
  The [migration head](https://github.com/popcre/shared-db/commit/be9b4483d314051216961eb456ccb0bac21841c4)
  passed all three required checks and was queued for merge. It defines
  two dormant, attribution-locked roles. Local PostgreSQL 17 proved the
  five-field read, both writes, privilege isolation, and status filtering.
  Recheck the promotion on #7464. This session made no shared preview or
  production database write.

## 4. Failed approaches and recoveries

- The initial claim for a column-limited effective-view grant was closed
  unused. That view uses invoker permissions and requires observation-table
  rights, so the corrected claim and Monitor call use the base table's
  five routing columns, following Item Master.
- Direct reporting from ai-devops desktops fails the trusted-server
  rule. The final candidate sends an authenticated HTTPS report to
  Monitor. Both new database credentials stay on the Monitor web server.
- A disposable Postgres TLS setup needed its test certificate readable
  by the database process. An invalid token limit reached a provider and
  returned 200. Pinning just a blocked provider with fallback disabled
  returned 404 and gave a reproducible failure receipt.
- The Monitor production check refused absent exact resource-and-action
  authorization. The shared-db gate forbade the direct production action
  under its protected class. Use the governed release and runtime
  provisioning routes recorded below.

## 5. Findings

On December 3 production advertised four preferences and zero blocks
for text. The five blocks were exclusively for GLM image tagging. The
existing `ai_readonly_reader` login cannot execute the generic report
function. The OpenRouter catalog lists multi-segment endpoint names
such as `sail-research/fp4/us`. Both clients preserve them during
family wildcard expansion and accept provider names from routing
metadata when it omits an endpoint slug.

## 6. Exact next steps

1. Recheck the [shared-db PR](https://github.com/popcre/shared-db/pull/7467)
   and follow [the automatic promotion](https://github.com/popcre/shared-db/blob/main/.github/workflows/automatic-production-trigger.yml).
   Verify the exact migration in the production ledger and check the two
   role grants, then record the production receipt on #7464.
2. Obtain the governed runtime provisioning route for the two trusted
   Monitor service identities. Use [Monitor's runtime settings](https://github.com/u2giants/synology-monitor/blob/codex/47-provider-registry/docs/configuration.md),
   private secret storage, and the trusted pooler CA. Confirm the first
   role can read only routing columns and append Monitor observations,
   the second appends only ai-devops observations in core, and the server
   rejects missing or invalid receiver authentication. Use the
   [documented Monitor delivery](https://github.com/u2giants/synology-monitor/blob/main/docs/deployment.md).
3. Provision the existing read-only login, pinned Python dependency, CA,
   and endpoint token through [the toolkit runtime configuration](https://github.com/popcre/ai-devops/blob/codex/2925-provider-registry/docs/development.md)
   on Ubuntu, Windows, and actual reviewer runners. Use the
   [supported install route](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md).
   Ship through the existing application PRs once credentials and runtime
   readiness are verified. Verify the deployed Monitor build and
   installed toolkit revisions.
4. Use a genuine matching production text policy when one exists, or a
   governed isolated test of the released build with a scoped app
   credential. For the isolated pattern use a real OpenRouter model
   with two eligible endpoint families, one text-only synthetic block,
   and one text preference. Record the outgoing fields, generation ID,
   serving endpoint, and sanitized failure as the correct app. Rehearse
   Monitor Chat Completions and Responses and ai-devops streaming and
   continuation through normal entry points. Close the two application
   issues only once their live acceptance conditions are satisfied.

## 7. Constraints

One existing PR per app. Send synthetic text only in provider trials.
Keep the DB policy reader read-only. Apply no direct production SQL and
add no artificial production policy. The two new database identities
belong to the trusted Monitor server. Review the [pg_net restrictions](https://github.com/popcre/shared-db/blob/main/docs/security/pg-net-direct-login-rule.md)
and [recorded trust boundary](https://github.com/popcre/shared-db/issues/7464#issuecomment-7390414167)
before enabling runtime access. Use the original issues for open proof.

## 8. Access

GitHub and the existing shared read-only login were verified from
edge-dev3. The authorized reviewer key lives in the protected toolkit
runtime store. Runtime values belong in 1Password vault `vibe_coding`
and the owning service's protected settings. Neither new production
login nor receiver token was provisioned. Use the
[shared credential runbook](https://github.com/popcre/shared-db/blob/main/docs/agents/runbooks-credentials-cli-and-gotchas.md).

## 9. Open risks and handoff check

An initial registry read failure stops OpenRouter requests. Stage
policy connectivity before either app switches over. An observation
write failure is logged without dropping the model reply. A real
Monitor OpenRouter request, installed reviewer reply and continuation,
Windows and runner validation, and deployed attribution are still open.
The earlier [continuation](https://github.com/popcre/ai-devops/blob/codex/2925-provider-registry/HANDOFF.d/2026-12-03T1938Z-edge-dev3-codex-provider-list-adoption.md)
remains intact. Sections 3–5 identify what was tried and the receipts,
section 6 defines each next gate, and sections 7–9 capture constraints
and the current access gaps.
