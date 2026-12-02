---
issue: 2771
status: BLOCKED
owner: codex/2771-dflow-sandbox-sync-handoff
---

# DesignFlow sandbox synchronization

## 0. Business decisions only the owner can make

None. The existing request covers synchronizing the six DesignFlow sandboxes. The remaining decision is how the release verifier can prove a mirror refresh under the deployed trigger settings.

## 1. Application and owners

DesignFlow is POP Creations’ product development and sourcing application. Staff use HTS Lookup to classify products and calculate duty. Each of the six DesignFlow repositories has an Albert sandbox branch. The browser sandbox is https://sandbox-albert.designflow.app and its services deploy through Google Cloud Build in project `lithe-breaker-323913`, region `us-east4`. The maintainer of the cross-repository synchronization verifier is the [ai-devops repository](https://github.com/popcre/ai-devops).

## 2. Session objective

Restore automatic Trump 2025 reciprocal-rate lookup from the recorded country of origin and synchronize published `develop` changes into `sandbox-albert` under the DesignFlow session-start workflow. The tariff fix is complete. Synchronization is the sole open continuation.

## 3. Verified state at closeout

- The sandbox issue is closed with live before-and-after proof. The same India inquiry changed from a blank reciprocal field and a country picker to a populated 10% field. The 10% was the configured sandbox value. Both changes reached 100% sandbox traffic and merged to `develop`. The frontend suite passed 3,732 tests and the backend suite passed 4,996 tests. The test inquiry is labelled AI-QA and remains Ready in sandbox history because the application only cancels queued inquiries. No RFQ duty values or tariff settings were saved. [Proof and test record](https://github.com/popcre/designflow-frontend/issues/758) · [Frontend change](https://github.com/popcre/designflow-frontend/pull/759) · [Backend change](https://github.com/popcre/designflow-backend/pull/727)
- The frontend incorporated the then-published `develop` in its successful fix release. Backend, BFF, Item Master, Tracking, and Data Syncing did not receive their separate published refresh. No refused refresh was pushed. The backend tariff-code release succeeded through its normal code release path. No production or database schema changes were made.
- The active tracker already has the five-repository refusal and trigger evidence. Its existing assignee remains in place. The temporary refresh preparations contained only reproducible upstream merges and were removed after the refusal. [Existing tracker and evidence](https://github.com/popcre/ai-devops/issues/2771#issuecomment-7320535953)

## 4. Attempts and dead ends

The first preflight refused the execution environment because it inherited malformed Git configuration injection. A fresh shell with those orphaned variables unset passed preflight. The normal published-refresh route then refused exact upstream proof for all five repositories. A read-only diagnostic of the backend verifier produced “exact enabled Cloud Build target is unavailable.” A separate Cloud Build inventory found the expected sandbox triggers enabled with the expected branch patterns and with the mirror ignore filter present. No infrastructure, gate policy, or trigger configuration was changed during wrap-up. [Receipt](https://github.com/popcre/ai-devops/issues/2771#issuecomment-7320535953)

## 5. Root cause and evidence to recheck

The release verifier compares `ignoredFiles` exactly. Its standard published sandbox-refresh path expects an empty ignore list. Its special Item Master lane explicitly expects the mirror ignore filter. The live sandbox triggers for all five affected repositories reported `shared-db/**` in that list. The mismatch is verified for the backend and explains the five observed trigger configurations. Each repository must still pass its own full source and build proof after any verifier repair. [Exact trigger comparison at the rechecked source](https://github.com/popcre/ai-devops/blob/da1402ea47089b9789a54ab391bc48fb5c5f6219/tools/application_source_release.py#L429-L468)

## 6. Ordered continuation and acceptance

1. Read [issue 2771](https://github.com/popcre/ai-devops/issues/2771) and [its latest relevant evidence](https://github.com/popcre/ai-devops/issues/2771#issuecomment-7320535953). Fetch current ai-devops and all five app repositories. Recheck published refs, trigger ignore filters, and the installed verifier version. Establish which existing findings still apply and which exact verification path is authorized for each repository.
2. Route the verifier repair in ai-devops under its release-tooling policy. Start from current upstream in an isolated worktree. Establish an evidence path for a no-build mirror-only update that confirms the exact published source and the last successful application build for that source. Exercise the observed filter and negative cases: wrong filters, wrong or disabled triggers, changed app files, and missing build evidence. Success is an approved route under the repository’s standing tool rules and passing checks against the actual trigger contract.
3. Retry each blocked app’s standard refresh gate from fresh refs in its own isolated worktree, using the exact intended target branch. If a whole upstream merge includes application changes, follow the appropriate application release route and keep every unrelated sandbox change intact. Push only after the appropriate gate passes. Verify that each remote sandbox has the intended published contents and local authorized checkouts can fast-forward. Where no build is expected, record the source comparison and the last successful build evidence. Keep issue 2771 open until its own broader findings are resolved.
4. Preserve the closed HTS issue. If a refresh changes the source served by Frontend or Backend, recheck the sandbox reopening behavior using an existing known-origin inquiry. The field should match the sandbox’s configured rate and no edit or duty save is needed. Use the [existing application proof](https://github.com/popcre/designflow-frontend/issues/758) for the comparison.

## 7. Constraints

Never bypass a refusal or change a live trigger as a shortcut. Leave `main` and production alone except through the governed release workflow within authorized scope. Do not edit shared-db mirrors or another session’s workspace. Use the required sandbox targets and preserve sandbox-only changes. This handoff covers release verification and branch synchronization, with no shared database claim or schema change.

## 8. Access and environment

The observed failure was on Linux, edge-dev3. GitHub repository access and read-only Cloud Build inventory were available to this session. Recheck access and tooling in the successor. Use the protected sandbox QA sign-in if a browser recheck is needed. Credentials are held in 1Password’s `vibe_coding` vault. [Sandbox QA sign-in](https://github.com/popcre/designflow-frontend/blob/develop/e2e/ai-session/README.md)

## 9. Risks and open facts

On December 1, 2026, the filter mismatch was observed for all five affected sandbox triggers. The successful backend application build shows that the gate refusal was specific to the mirror refresh evidence path. Current published heads and live trigger configuration may have moved. Even with the filter matched, newer app-file differences or stale build evidence can independently prevent a safe refresh. The successor must diagnose each refusal using fresh evidence. Production release of the tariff fix was outside this sandbox session.
