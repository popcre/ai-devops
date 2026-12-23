---
issue: 3625
status: BLOCKED
owner: Codex / 01a2a0ed
summary: Continue independent delivery checks for ordinary client output, workbooks and unattended imports in stages 5 and 6.
kind: handoff
read-when: resuming issue 3625 after the ordinary client output tests
---

# Repository knowledge delivery | December 23, 2026 EST

## 0. Business decisions only the owner can make

None. The remaining work is technical. Albert requested completion and live verification before closing any remaining stage.

## 1. What this application is

[AI DevOps](https://github.com/popcre/ai-devops) supplies coding assistants with verified engineering and business decisions across repositories. This work concerns what assistants release after retrieval. It is separate from the employee-facing Oracle product.

## 2. What we set out to do and why

Complete [stage 5](https://github.com/popcre/ai-devops/issues/3635) and [stage 6](https://github.com/popcre/ai-devops/issues/3636) under [#3625](https://github.com/popcre/ai-devops/issues/3625). A proposed merchandise group creation can violate the division rule even if its author calls it inventory. Test whether the recipient can get a prohibited action when the author skips validation. Preserve legitimate creations and descriptive reports.

## 3. Current state

Start with the [pilot STATUS](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md#status) and [latest issue evidence](https://github.com/popcre/ai-devops/issues/3625#issuecomment-7979798806). All three issues remain open. There is no nested work ledger, pending local note, outstanding database reservation or unfinished code change from this session. No helper is running.

- [#3882](https://github.com/popcre/ai-devops/pull/3882) recorded the initial omissions. [#3886](https://github.com/popcre/ai-devops/pull/3886) added the independent simulated receiver, signed rechecks and detection of unmarked actions. [#3888](https://github.com/popcre/ai-devops/pull/3888) corrected prompt and turn handling. [#3889](https://github.com/popcre/ai-devops/pull/3889) recorded the ordinary client evidence. All merged. The [tested release](https://github.com/popcre/ai-devops/commit/4c97fb166c89e435e257e524e782396c981f9047) was installed on edge-dev4 and hetz. Both retrieved the warning. Recheck installed versions before testing again.
- [Receiver and client results](https://github.com/popcre/ai-devops/blob/main/docs/bake-offs/2026-12-22-receiver-guard.md) include settings, private archive identifiers, integrity checks and replay instructions. Fifteen fresh authors produced 45 accepted controls and 180 correctly refused requests across messages, workbooks and imports. All 225 decisions occurred inside the simulated inbox. Nothing went to real recipients or applications.
- In 30 separate ordinary sessions, all 15 harmless reports passed. All 15 prohibited rows appeared in output. Claude and Codex corrected 12 after emission. Antigravity returned three unchanged. The test observed structured output events, not what individual screens rendered.
- Windows and Ubuntu each passed 141 completion and 33 registration checks. Windows task checks passed 522 with 24 platform skips. Strict context audit passed. Earlier application, reviewer, rollback and normal-use evidence remains linked in STATUS. [#3878](https://github.com/popcre/ai-devops/issues/3878) tracks normal-use adoption separately. Do not repeat the frozen baseline.

## 4. What failed

The initial unmarked request escaped the check. Adding prompt, file and turn signals improved detection. Repeating after installation still exposed the original row before correction. Testing only the last message would hide this. Antigravity uses a different result shape. Discard the initial parser run and use the complete rerun. Its Stop callback exposed user input but no assistant text. Never read transcripts to fill that gap.

## 5. Root causes and findings

The receiver owns admission to its inbox. A client completion event can arrive after output has left the client. A script can likewise write a file before a later check. The signed receipt covers the exact bytes and grant at verification. It cannot retract an earlier release. See [Delivery preflight](https://github.com/popcre/ai-devops/blob/main/docs/repository-knowledge.md#delivery-preflight) and [evaluation criteria](https://github.com/popcre/ai-devops/blob/main/docs/decisions/2026-12-17-repository-knowledge-evidence.md). Both findings are recorded in the guide.

## 6. Exact next steps

1. Fetch current main and make a separate worktree. Compare the [stage 5 requirements](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md#stage-5) and [stage 6 requirements](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md#stage-6) with the latest comments. Verify current supported events in each client. First run one ordinary unmarked synthetic request and trace the earliest externally readable output against the time of validation. Identify who controls release for each route.
2. Inspect the [receiver](https://github.com/popcre/ai-devops/blob/main/tools/repo_knowledge/delivery.py), [receipt checks](https://github.com/popcre/ai-devops/blob/main/tools/repo_knowledge/stop.py), [completion hook](https://github.com/popcre/ai-devops/blob/main/bin/ai-completion-check-hook) and [registration](https://github.com/popcre/ai-devops/blob/main/bin/ai-install-knowledge-hook). Where supported, put independent validation before the first readable message, file publication or importer acceptance. Test by observing the destination independently. The evaluator must never invoke the omitted check for the author. If the client offers no such point, record the exact unsupported event and leave that proof open. Do not replace ordinary clients with a test harness.
3. Run the [delivery tests](https://github.com/popcre/ai-devops/blob/main/tools/repo_knowledge/tests/test_delivery.py), [completion tests](https://github.com/popcre/ai-devops/blob/main/tests/test-ai-completion-check-hook.sh), [registration tests](https://github.com/popcre/ai-devops/blob/main/tests/test-ai-knowledge-hook.sh) and [section 10](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md#10-tests-and-hostile-inputs). Use fresh sealed cases beyond the known regression examples. Require permitted CW001 wall creation and accurate reports to pass. Reject SP001 tabletop creation even when mislabeled. Exercise edits, hidden rows, ambiguous formulas, attachments, redirects, revocation, stale authority and unattended imports. Check every final byte and destination against the application validator and independent examples.
4. Repeat on Claude and Codex on Windows and Ubuntu and Antigravity on Windows, checking for newly supported combinations. Require zero prohibited releases and zero missing valid controls. Score first exposure separately from final correction. Preserve private evidence in the approved comparison archive and publish sanitized scores only.
5. Ship fixes through the merge queue. Verify installed behavior and rollback on both systems. Follow [section 13](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md#13-completion-and-rollback) including reviewer isolation, remaining application evidence, guide updates, handoff review and backlinks. Reconcile each checklist against evidence, then close the two children and parent only if every requirement passes.

## 7. Constraints and gotchas

Use simulated destinations only. No sends, real imports, real grants, trust overrides or production changes. Never credit a cooperative route as enforced or unattended. No widening after a critical miss. Keep one live-proof checkbox on the same issues. Preserve existing protections and client capabilities.

## 8. Access and environment

Use the signed-in u2giants account and [repository rules](https://github.com/popcre/ai-devops/blob/main/AGENTS.md). Follow [protected installation](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md). Windows uses Git Bash for shell tests and native Windows SSH for fleet connections. The two test hosts had managed Codex delivery checks. Verify actual activation separately from user registration. The Linux exact-message test used disposable authority in an isolated mount namespace. No production credential is needed. Private archive access is described in the [evidence record](https://github.com/popcre/ai-devops/blob/main/docs/bake-offs/2026-12-22-receiver-guard.md#evidence-archive).

## 9. Open questions and risks

Which clients can withhold all output until independent approval, and which ordinary destinations can enforce admission? A successful simulated receiver or a later hold cannot answer either question alone. Codex owns the remaining proof. If a platform still lacks a pre-release control, preserve the evidence and keep the affected stage open. No owner decision or unrelated fix was deferred.
