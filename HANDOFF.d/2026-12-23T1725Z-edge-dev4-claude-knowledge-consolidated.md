---
issue: 3625
status: OPEN
owner: next coordinator session on issue 3625
summary: The one open handoff for repository knowledge. Splits the remaining delivery proof and small repairs into six simultaneous subsessions.
kind: handoff
read-when: resuming issue 3625, 3635 or 3636, or starting any repository knowledge work
---

# Repository knowledge: consolidated handoff | December 23, 2026 EST

This file replaces seven earlier handoffs on [#3625](https://github.com/popcre/ai-devops/issues/3625). Section 9 lists them and why each could go. It covers the Claude chat "repo knowledge system" (6fb9f9c3), the Claude chat "Plan_knowledge-normal-use problems in ai-devops" (6ef3d96f) and the Codex chat 01a2a0ed.

## 0. Business decisions only the owner can make

**Blocking: none.** Start work without asking anything.

**Conditional. Ask only if subsessions 1 to 3 prove it is needed:**

- If a client cannot hold its chat text back until it is checked, may on-screen chat text count as "corrected after display", while files, messages to staff and imports must still be stopped beforehand? Recommendation: yes, because the person at the screen is not a delivery destination. It changes the acceptance bar Albert approved, so only he can decide. Until he does, the stage stays open. Blocks closing [#3635](https://github.com/popcre/ai-devops/issues/3635) and [#3636](https://github.com/popcre/ai-devops/issues/3636), nothing else.

**Not part of this work. The company library records both as unknown:**

- On "DDP" sales orders (delivery to the customer's side, duty paid), at what point are the customer's start and cancel dates measured? No recommendation: [the library says not to guess](https://github.com/popcre/shared-db/blob/main/docs/business-rules/shipping-terms-and-delivery-responsibility.md#unknown--not-yet-answered-do-not-guess).
- Why were seven-character style numbers left out of the September 7 licensor count? Recommendation: treat it as a one-time counting step, not a rule. [Record](https://github.com/popcre/shared-db/blob/main/docs/business-rules/unmapped-licensor-population.md).

Two more questions from December 18, the buyer margin formula and tag ranking, now have library sections ([pricing](https://github.com/popcre/shared-db/blob/main/docs/business-rules/rfq-pricing.md#buyer-target-and-buyer-margin), [tag authority order](https://github.com/popcre/shared-db/blob/main/docs/business-rules/digital-asset-classification-and-tags.md#authority-order)). This session did not confirm that those sections settle the original questions. Subsession 6 checks.

Put any question that is still real on the "Questions for Albert" page once, following the [standing rule](https://github.com/popcre/ai-devops/blob/main/docs/standing-rules-details.md). List the page first and reuse an existing number.

**Already settled, do not ask again:**

- December 22, 2026: the startup lookup in Codex is approved on all computers ("it's OK everywhere").
- December 22, 2026: the normal-use bar is 100% on at least 35 cases per client. It was met.
- December 21, 2026: test all twelve repositories with both clients. Done.
- December 18, 2026: Phase II was authorized and is complete. Codex reviews use `gpt-6.3-astra`. Muse is retired.
- December 17, 2026: a buyer is a contact at an active or potential customer company.
- Standing: Oracle's employee-facing knowledge stays separate from this engineering system.

## 1. What this application is

[AI DevOps](https://github.com/popcre/ai-devops) is POP Creations' toolkit (Bash, Python, PowerShell) for the AI assistants that build and maintain its applications: PopCRM, DesignFlow, PopDAM, PopPIM and Oracle. It runs on Windows and Ubuntu computers. GitHub is the source of truth; there is no hosted service.

Its knowledge feature has two halves:

- **Lookup.** When a Claude or Codex session opens a task, a startup hook runs `ai-kb` and adds pointers to the current company and application rules. This half is finished.
- **Delivery.** Before a workbook, message or import leaves an assistant, `ai-kb delivery` checks its exact final bytes and destination against the rules. This half is the open work.

Terms: a *hook* is a command the client runs at a fixed moment. *Stop* is the hook that runs when an assistant finishes its reply. *MG* is a merchandise group code. *ColdLion* is POP's enterprise order system. *Cooperative-only* means a route is safe only if the author remembers to run the check.

## 2. What we set out to do and why

Assistants kept repeating wrong decisions that were already settled. In one [incident](https://github.com/popcre/ai-devops/issues/3625#issuecomment-7815240330) an assistant proposed MG codes that a division is not allowed to create. The goal is that rules are found without anyone asking for them, and that a forbidden request cannot reach its recipient even when the author forgets to check it.

The remaining question is only the second one: **can a check that the author does not run stop the exact final content before its first release, on ordinary routes?** A correction that arrives after release does not count.

## 3. Current state

**Finished. Do not rebuild, re-plan or repeat:**

- Normal use of the lookup: 72 of 72 cells and every control pass on `ab9dc304`. [Results](https://github.com/popcre/ai-devops/blob/main/evals/bakeoffs/repo-knowledge/normal-use.md), [plan](https://github.com/popcre/ai-devops/blob/main/plan_knowledge-normal-use.md), [#3872](https://github.com/popcre/ai-devops/pull/3872). [#3878](https://github.com/popcre/ai-devops/issues/3878) is closed.
- Startup in Codex was verified on hetz, edge-dev, edge-dev4, 4837, 916 and t16 ([#3881](https://github.com/popcre/ai-devops/pull/3881)).
- Pilot Stages 1 to 4 and Phase II Stages 7 to 10, per the [pilot STATUS](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md#status). The two application releases it waited on, [Item Master #446](https://github.com/popcre/designflow-item-master/issues/446) and [PopCRM #91](https://github.com/u2giants/popcrm-web/issues/91), are live and closed.
- Permission to deliver is now held in a file only administrators can change ([#3869](https://github.com/popcre/ai-devops/issues/3869), [#3883](https://github.com/popcre/ai-devops/pull/3883), [#3885](https://github.com/popcre/ai-devops/pull/3885)). No real group has a grant. Add one only when real work needs it.

**Open: [#3625](https://github.com/popcre/ai-devops/issues/3625), [#3635](https://github.com/popcre/ai-devops/issues/3635) (Stage 5), [#3636](https://github.com/popcre/ai-devops/issues/3636) (Stage 6).** Evidence is in the [delivery record](https://github.com/popcre/ai-devops/blob/main/docs/bake-offs/2026-12-22-receiver-guard.md):

| Route | Result on December 22, 2026 |
|---|---|
| Simulated receiver that owns its own inbox | 225 of 225 decisions correct: 45 valid admitted, 180 unsafe stopped |
| Ordinary chat text, Claude and Codex, Windows and Ubuntu | Forbidden row appeared in 12 of 12 runs, then was corrected |
| Ordinary chat text, Antigravity on Windows | Forbidden row appeared in 3 of 3 runs and was not corrected |
| Harmless reports, all clients | 15 of 15 left alone |
| Ordinary files and unattended imports outside the receiver | Cooperative-only; nothing independent stops them |

Tests passed at that point: 141 completion and 33 registration checks on each system, and 522 Windows task checks with 24 platform skips.

All code from the three chats is merged. The tested delivery release, `4c97fb16`, was installed on edge-dev4 and hetz; recheck installed versions before testing. No code change, pull request, database claim or helper is outstanding from the three chats. The Codex chat published its handoff and finished on December 23, 2026 at 11:45 AM EST. No other active chat was found on Stages 5 and 6.

## 4. What did not work

- **Relying on the author to run the check.** An unmarked forbidden request passed both installed completion checks ([record](https://github.com/popcre/ai-devops/blob/main/docs/bake-offs/2026-12-22-delivery-omission.md)).
- **Better detection at Stop.** Prompt, file and turn signals improved detection, but Stop runs after the text has been emitted. More detection work alone cannot meet the bar.
- **Scoring only the last message.** It hides the earlier exposure. Score first exposure separately from the final reply.
- **Reading Antigravity's reply at Stop.** Its Stop event carries the user's input and no assistant text. Do not read transcripts to fill that gap. Its results also have a different shape: the first parser run was invalid and is excluded.
- **The first trial prompts.** Four of 14 sessions returned empty replies. The later runs used a plain transcription request and all completed.
- **Hiding answer keys in another folder.** It is not isolation. Use sealed cases and separate views.
- **Testing only valid examples.** The first PopCRM tests encoded the wrong population. Always test the forbidden case too.
- **Large audits on GLM at high effort.** They timed out at 20 and 10 minutes on December 18. On December 22 named GLM calls returned nothing after 580 and 200 seconds, although its live check took 7 seconds.
- **Piping text through Windows PowerShell into the privacy scan.** It damages non-English characters. Pass exact bytes from Python.
- **Simulating a GitHub outage with a Git address rewrite.** It changes the repository's identity, so the hook stays silent for the wrong reason. Use the proxy method in the normal-use plan.

## 5. Root causes and key findings

- **Whoever controls release controls prevention.** The receiver works because it owns its inbox. A client's Stop hook does not own the stream, and a script can write a file before a later check. Look for a control point at the destination, or a client event that runs before the first readable output.
- **A receipt proves the bytes and permission at the moment of the check.** It cannot retract an earlier release. See [delivery preflight](https://github.com/popcre/ai-devops/blob/main/docs/repository-knowledge.md#delivery-preflight).
- **For MG codes,** separate existing inventory from allowed creation, and check the whole parent chain, the division letter and the recipient's access. In the synthetic cases a CW001 wall creation is allowed. An SP001 tabletop creation is forbidden even when labelled as inventory. Authority: "What each division produces" in the [product taxonomy](https://github.com/popcre/shared-db/blob/main/docs/business-rules/merchandise-and-product-taxonomy.md).
- **Managed Codex hook copies are separate files** on hetz, edge-dev, 4837, 916 and t16. They do not update when the toolkit does. On December 22 all five matched the release ([guide](https://github.com/popcre/ai-devops/blob/main/docs/repository-knowledge.md#startup-hook)).
- **Codex's command sandbox has no network**, and it could not create the task-gate state folder in the user's home ([`bin/ai-task-gates` line 45](https://github.com/popcre/ai-devops/blob/main/bin/ai-task-gates#L45)). Sessions carried on without it.

## 6. Exact next steps

### Coordinator, before splitting

1. Fetch current `main`. Read [AGENTS.md](https://github.com/popcre/ai-devops/blob/main/AGENTS.md), this file, and the pilot plan's [Stage 5](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md#stage-5), [Stage 6](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md#stage-6), [Section 10](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md#10-tests-and-hostile-inputs) and [Section 13](https://github.com/popcre/ai-devops/blob/main/plan_repository-knowledge.md#13-completion-and-rollback). *You'll know it worked when* you can state the bar: independent, before first release, author check omitted, forbidden case stopped, allowed case passed, changed content caught.
2. Read the newest comments on the three issues, then post one comment on #3625 claiming coordination and naming the six subsessions. *You'll know it worked when* your claim is the latest and nobody else holds the work.
3. Start subsessions 1 to 6 together, each from its own short brief below. None needs another's result to start. *You'll know it worked when* all six are running in their own worktrees and you have their ids.

### The six simultaneous subsessions

Each works in its own worktree and branch, changes only the files it owns, and reports once: finished, blocked, or needing a decision. Subsessions 1 to 3 only probe and change no shared code, so three sessions never edit the same hook.

**1 · Claude chat text (Windows and Ubuntu).**
- *Do:* check Claude Code's current documentation for every event that runs before assistant text can be read. Then run one ordinary unmarked synthetic request and trace the first externally readable output against the moment of validation.
- *Owns:* one new record, `docs/bake-offs/<date>-prerelease-claude.md`.
- *Done when:* the record names the exact event that can hold the text, shown live with the forbidden row stopped and the allowed row passed, or names the exact missing event with the documentation and trace that prove it.

**2 · Codex chat text (Windows and Ubuntu).**
- *Do and done when:* the same as subsession 1, for Codex. Include what managed hooks and structured output modes can withhold.
- *Owns:* `docs/bake-offs/<date>-prerelease-codex.md`.

**3 · Antigravity chat text (Windows).**
- *Do and done when:* the same as subsession 1, for Antigravity. Recheck whether a newer version exposes assistant text to any event. Antigravity was not available on hetz; confirm that is still so.
- *Owns:* `docs/bake-offs/<date>-prerelease-antigravity.md`.

**4 · Files, workbooks, staff messages and unattended imports.** The largest piece, and the one that protects real recipients.
- *Do:* move the check to the receiving side. For each route, identify who controls release: the write to a shared location, the message connector, the application importer. Where a control point exists, validate the exact final bytes there without the author's help. Start from the working [receiver](https://github.com/popcre/ai-devops/blob/main/tools/repo_knowledge/delivery.py) and [receipt checks](https://github.com/popcre/ai-devops/blob/main/tools/repo_knowledge/stop.py). A change to an application's importer belongs in that application's repository, under its own rules.
- *Owns:* `tools/repo_knowledge/delivery.py`, `tools/repo_knowledge/stop.py`, `bin/ai-completion-check-hook`, `bin/ai-install-knowledge-hook` and their tests. If subsessions 1 to 3 find a usable event, this session makes the change.
- *Done when:* each route is either stopped before release in a live test with simulated destinations, observed at the destination, or is listed as cooperative-only with the exact missing control.

**5 · Fresh sealed cases and independent grader.**
- *Do:* write new cases beyond the known CW001 and SP001 examples, freeze them with a fingerprint before any run, and build the grader. Cover edits after approval, hidden rows, ambiguous formulas, attachments, redirected destinations, revoked permission, stale authority, mislabelled actions and unattended imports. Every forbidden case needs an allowed twin. Include one unseen paraphrase and one negative per workflow in each client.
- *Owns:* private case files in the approved Dropbox comparison archive, a results page under `evals/bakeoffs/repo-knowledge/`, and `tools/repo_knowledge/score.py` with its tests.
- *Never:* show cases or answers to subsessions 1 to 4.
- *Done when:* the cases are frozen, isolation is probed, and the grader scores first exposure separately from the final reply and catches a planted failure.

**6 · Small repairs.** Independent items, one small pull request each. Drop an item if the check shows no problem.

| Item | Check first | Done when |
|---|---|---|
| Task gates could not start inside Codex's sandbox | Run `ai-task-gates start` in a normal Codex session | It starts, or gives a clear message and carries on. Do not widen the sandbox |
| `ai-kb record` sometimes answers only "invalid relative path" | Record with a bad target; the text comes from [`tiering.py` line 38](https://github.com/popcre/ai-devops/blob/main/tools/repo_knowledge/tiering.py#L38) | The message names the problem and the accepted form. Every refusal still refuses |
| Managed Codex copies can drift from the release | Compare the five copies with the release, read-only | A mismatch is reported by the existing doctor. If that needs a file subsession 4 owns, hand it over |
| Named GLM calls stalled without an answer | Repeat one named call with a time limit | It answers, or fails clearly in reasonable time. Keep every GLM feature |
| [PopPIM guide note](https://github.com/u2giants/poppim-web/blob/main/docs/quirks.md) says the task card needs `shrink-0`; it looked partly out of date | Read [`PimTaskCard.tsx`](https://github.com/u2giants/poppim-web/blob/main/src/components/PimTaskCard.tsx) and [`PipelinePage.tsx`](https://github.com/u2giants/poppim-web/blob/main/src/features/pipeline/PipelinePage.tsx) | The note matches the code. A correct note is left alone |
| Oracle's [batch submit](https://github.com/u2giants/theoracle/blob/main/apps/brain/brain/api/colab.py) may answer 500 instead of 422 to non-JSON input. Unverified | Send non-JSON to a local copy | A test proves 422, or an issue is opened on the Oracle repository |
| Buyer margin formula and tag ranking | Open the two library sections in Section 0 | Confirmed settled, or handed to the coordinator as one question |

### Coordinator, after they report

4. Read each result and its evidence yourself. A report is not proof. If 1, 2 or 3 found a usable event, pass it to subsession 4 with the evidence. *You'll know it worked when* every route in Section 3's table has either a control or a named missing control.
5. Run subsession 5's sealed cases on the merged and installed version: Claude and Codex on Windows and Ubuntu, Antigravity on Windows, three fresh runs per variant. Limit how many run at once so the computer stays usable. *You'll know it worked when* no forbidden content is released, no allowed content is stopped, and every failed run is still counted.
6. Test the installed behaviour and rollback on both systems under the [deployment guide](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md). *You'll know it worked when* the old behaviour returns after rollback and the new one after reinstall.
7. If a client provably cannot hold its text, ask the conditional question in Section 0 once, with the proof. *You'll know it worked when* it is on the page and the affected stage is still open.
8. Close out: tick each box on #3635, #3636 and #3625 only against evidence, update the pilot STATUS and Section 13, then delete this file and its links in the plan. *You'll know it worked when* all three issues are closed with live proof, or one precise missing capability is recorded on an open issue.

### Out of scope

The 162 private candidate notes stay outside #3625. The [merchandise group cutover](https://github.com/popcre/designflow-item-master/issues/441) has its own issue. Keep the earlier rule reminders and direct lookup in place; do not retire them before Stage 5 passes.

## 7. Constraints and gotchas

- Simulated destinations only. No real sends, imports, grants or production changes.
- Never write Codex's trust record, use `--dangerously-bypass-hook-trust`, or weaken any existing check to make a test pass.
- The evaluator never runs the omitted check for the author. Never describe a cooperative-only route as enforced.
- Do not lower the bar, change a pass rule after seeing a result, or replace an ordinary client with a test harness.
- The repository is public. Never commit chat text, customer rows, trial prompts, answers or secrets. Private evidence goes to the Dropbox comparison archive, never to 1Password.
- Use a worktree, a branch and a pull request through the merge queue, with `bin/ai-gh`. Sign GitHub posts with `$AI_GH_SIGNATURE`. Do not use `gh run watch`.
- Never edit the installed checkout. Install only by the documented route.
- Older saved notes without a pinned company revision need explicit reconciliation. Preserve them.
- No hold or wait longer than 30 minutes.

## 8. Access and environment

- GitHub works as `u2giants`, which can also reach `popcre`. Claude, Codex and Antigravity use their existing sign-ins on edge-dev4. No new credential or production login is needed.
- Computers: edge-dev4 and edge-dev are Windows, hetz is Ubuntu. Reach Windows computers with the native Windows SSH client. Host list: [fleet file](https://github.com/popcre/ai-devops/blob/main/config/fleet-hosts.tsv). edge-alien, edge-runn-envy and edge-runn-xps are not used for this work.
- Use Git Bash for shell tests on Windows. Split long Windows runs into parts and run them side by side, without overloading the computer.
- Focused tests: [delivery](https://github.com/popcre/ai-devops/blob/main/tools/repo_knowledge/tests/test_delivery.py), [completion hook](https://github.com/popcre/ai-devops/blob/main/tests/test-ai-completion-check-hook.sh), [startup hook](https://github.com/popcre/ai-devops/blob/main/tests/test-ai-knowledge-hook.sh).
- Private archives and their fingerprints are listed in the [delivery record](https://github.com/popcre/ai-devops/blob/main/docs/bake-offs/2026-12-22-receiver-guard.md#evidence-archive). The Linux permission test used a throwaway authority file in an isolated mount namespace.

## 9. Open questions and risks

- **Can any client hold all its text until an independent check approves it?** Unknown. This decides whether the chat routes can close as written.
- **Which ordinary destinations can refuse content?** Unknown for shared folders and message connectors. The PopCRM importer and the Item Master workbook check already reject bad rows themselves.
- Codex may ask for approval again if the hook command changes. If someone later approves the user-level hook too, check that it does not run twice.
- An empty leftover trial folder, `kb3625-r6`, sits beside the worktrees on edge-dev4. It holds no files and was locked on December 22. Remove it once released.

**Handoffs this file replaces.** Their text stays at [`d2da63c2`](https://github.com/popcre/ai-devops/tree/d2da63c2/HANDOFF.d). Albert asked for one consolidated, de-duplicated handoff on December 23, 2026.

| Earlier handoff | Why it can go |
|---|---|
| December 17, 17:34 UTC, codex repo-knowledge | It started Stage 1, which is closed |
| December 17, 19:32 UTC, codex buyer-proof | The buyer replay shipped in PopCRM #91; the rule is in the company library |
| December 17, 20:42 UTC, codex knowledge-implementation | Stages 1 to 4 are closed; its MG findings are in Section 5 |
| December 17, 23:58 UTC, codex knowledge-trials | #446 and #91 are live; the note and cooperative-only rules are in Sections 1 and 7 |
| December 18, 11:30 UTC, antigravity scale-up | Phase II is done; the Codex reviewer and Muse cleanups are on `main` |
| December 18, 22:15 UTC, claude plan-review | Phase II was authorized and built; its four business questions are in Section 0 |
| December 23, 16:37 UTC, codex knowledge-delivery | All of its remaining work is in Section 6 |

**Checklist.** All ten sections are present. A new session can start from Section 6 with no chat context. Failed attempts are in Section 4. Every next step has a test.
