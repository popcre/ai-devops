---
issue: 2925
status: BLOCKED
owner: codex/2925-provider-registry
summary: "Resume Monitor and ai-devops provider-policy rollout after scope-matched live evidence and shared reporting access are ready."
kind: handoff
read-when: continuing Monitor issue 47 or ai-devops issue 2925
---

# Monitor and ai-devops provider list rollout

## 0. Business decisions

None requested. Keep existing registry policy. A block needs evidence for a
real provider incompatibility in the relevant model and task scope. The shared
registry contract defines how to find and record that evidence.

## 1. Applications

[Synology Monitor](https://mon.designflow.app) helps POP staff diagnose storage
issues. Its Coolify web app sends text diagnosis and structured remediation
requests through OpenRouter. [ai-devops](https://github.com/popcre/ai-devops)
runs tools and reviewer workflows on Ubuntu, Windows and reviewer runners.

## 2. Goal

Finish [Monitor #47](https://github.com/u2giants/synology-monitor/issues/47) and
[ai-devops #2925](https://github.com/popcre/ai-devops/issues/2925) from the
[PopDAM coordinator handoff](https://github.com/u2giants/popdam3/blob/main/HANDOFF.d/2026-11-30T1535Z-edge-dev3-claude-close-nested-catalog-tagger.md).
Each normal OpenRouter inference path must obey shared blocks, preferences and
request tips. Each app needs live skipped-provider and failure-observation proof.

## 3. Current state and evidence

- [Monitor candidate](https://github.com/u2giants/synology-monitor/tree/codex/47-provider-registry)
  wires its Chat Completions and Responses paths. Type checking, focused policy
  tests and existing AI cache guards passed. Both default model policies loaded
  through the candidate client using the production shared read-only login.
- [ai-devops candidate](https://github.com/popcre/ai-devops/tree/codex/2925-provider-registry)
  wires both CLI engines, second-opinion resume and the review entry point.
  Focused transport and shared reviewer-route tests passed on Ubuntu. The
  candidate database code read production policy for DeepSeek, Muse and Hy4.
  Windows, reviewer runners and production installations still need proof.
- Both sets of text policies were empty. The production Monitor version read
  returned `af53cffcd800aa876b782578209324872b7478fe`. The integrated candidates
  are intended to remain in draft until runtime prerequisites are ready. Both
  issues keep their live-proof checklist open.

## 4. Failed approaches and recovery

System certificate trust did not verify the shared pooler. The
[repository's Supabase root](https://github.com/popcre/shared-db/blob/main/scripts/certs/supabase-root-2021.crt)
verified it successfully. Two existing reviewer tests expected the real API
key in the child environment. Updated them to check the scoped loopback
token and added a transport test that checks the upstream credential and
stream contents. The code-class deployment gate refused deploy. Redeclare
the rollout class when the dependencies are ready and follow its normal gate.

## 5. Findings

Production returned five blocked entries on December 3, 2026 at about
2:32 PM EST, all for `z-ai/glm-5.3-flash` image-tagging scopes. None can
prove a skipped provider on the apps' text paths. The live query also
proved that `ai_readonly_reader` has no execute privilege on
`core.report_ai_provider_observation`. The
[shared contract](https://github.com/popcre/shared-db/blob/main/docs/ai-provider-registry.md)
and [original migration](https://github.com/popcre/shared-db/blob/main/supabase/migrations/20261225152001_ai_provider_registry.sql)
show why. Monitor uses a separate Supabase project and needs a dedicated
shared registry connection. The Oracle's
[scoped migration](https://github.com/popcre/shared-db/blob/main/supabase/migrations/20261225153008_oracle_ai_routing_runtime.sql)
is an existing precedent for granting narrow access.

## 6. Next actions

1. Route the shared reporting permissions through the owning shared-db process.
   Verify Monitor can read the five allowed policy fields and report. Keep
   ai-devops policy reads on its requested read-only login and provision a
   separate reporting identity with only the reporting operation.
2. Stage the [Monitor runtime configuration](https://github.com/u2giants/synology-monitor/blob/codex/47-provider-registry/docs/configuration.md)
   and the [ai-devops reviewer configuration](https://github.com/popcre/ai-devops/blob/codex/2925-provider-registry/docs/development.md).
   Verify the CA, credential scope, Python dependency and current launcher
   on supported Ubuntu and Windows hosts and reviewer runners. Use the
   [supported installation route](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md).
3. Find an evidence-backed text policy or agree on a governed isolated live
   fixture with the shared registry owner. Exercise both Monitor request
   formats and the normal ai-devops tool routes, including streaming and
   conversation continuation. Verify a matching block in the outgoing request,
   actual serving endpoint, and a correctly attributed sanitized failure
   observation. Use synthetic prompts.
4. Merge through each repository's normal PR route when runtime prerequisites
   are staged. Confirm the matching deployed or installed commit and repeat
   the required live proof. Attach receipts to the same issues, close after
   acceptance, retire the handoff, then remove only the verified landed
   session worktrees.

## 7. Constraints

Two application PRs. Shared grants follow the normal shared-db workflow.
Use existing issues. Avoid altering a live provider rule for the sake of
a passing demonstration. Preserve provider fallbacks, the existing reviewer
tool controls and the current Monitor deployment until replacement is ready.
Production observation detail must contain technical metadata only.

## 8. Access and environment

GitHub access verified on edge-dev3. The shared read-only credential is in
1Password vault `vibe_coding`. Use the documented
[shared database credentials runbook](https://github.com/popcre/shared-db/blob/main/docs/agents/runbooks-credentials-cli-and-gotchas.md).
Monitor's approved server variables belong in Coolify. Reviewer credentials
belong in the existing protected runtime store. No credentials were created,
printed or committed and no database or infrastructure writes were performed.

## 9. Open risks

Actual OpenCode and DeepSeek Harness clients still need a live transport
qualification on the deployed toolchains. Candidate routing tests cover
loopback credential separation, request fields, streaming and last-good
policy. Current installed runtime verification remains open. Neither app
should be switched to strict registry enforcement before it can read policy
from its actual runtime.
