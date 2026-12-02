---
summary: Implementation plan to retire superseded skills and remove repeated work from dotfiles sync while preserving recovery and installation
kind: plan
status: open
read-when: implementing skill retirement, transcript workflow consolidation, or dotfiles sync cleanup
---

# Plan to simplify skills and dotfiles sync

## 1. Goal

Make the skills list easier to use and make “sync my dotfiles” do each setup job once. People must still be able to ask for Gemini reviews, search past chats, recover a local transcript, and get a fully working machine after a full sync. If a step conflicts with this goal, the goal wins — stop and flag it.

## STATUS — read first

Planning date: December 2, 2026. Audit baseline: `63204102`. Planning baseline: [`231c5587`](https://github.com/popcre/ai-devops/commit/231c5587b1bf8981f8ad533c624a9fb9d9dcf610). Work is tracked on [#2977](https://github.com/popcre/ai-devops/issues/2977). Start at step 1. The [planning handoff](HANDOFF.d/2026-12-02T1421Z-edge-dev3-codex-skill-dotfiles-cleanup.md) carries the implementation entry point.

December 2 review: GLM-5.4 High agreed with the removal and retention decisions and recommended revisions to the acceptance criteria. The [review handoff](HANDOFF.d/2026-12-02T1516Z-edge-dev3-codex-skill-dotfiles-review.md) records the findings, incorporated below. The [planning pull request](https://github.com/popcre/ai-devops/pull/2980) passed its repository checks and merged. Implementation began from `7f1d7a6b` on December 2. Continue at the first open row.

### Acceptance checks from the review

- Route ordinary historical searches and repeated-prompt searches to the topic store. Route a normal backup request to the current backup, keeping the hetz-specific workflow. Require an explicit historical archive reconciliation request for the frozen archive. Ship manual local Codex recovery with the surviving transcript route.
- Update active references when retiring a skill. Check the Windows installer prompt, the MCP launch-lock test, skill routing data, and the published guides. Retain historical context and the destination safety check. Prove managed Gemini quarantine in a full install since the named-skill route skips orphan cleanup.
- Verify timers against the installed source. Use native Windows scheduled-task properties to check BlockerWatch ownership, launcher, cadence, Queue policy, StartWhenAvailable, and both battery flags. A correct launcher with default settings is stale. Keep Windows weekly memory-health registration and verify the task it produces.
- Fault and repair tests stub scheduler commands on both platforms. Require zero registration writes when healthy, one supported repair and a recheck when stale or absent, and a visible error when verification or repair fails. Use supported installed environments only for live proof.
- The empty plugin catalog must avoid a separate full-sync pass. Preserve populated-catalog reconciliation where the installer does not already cover it, including Windows. Verify full sync and explicit named-skill refresh independently.

| Step | State on December 2, 2026 | Evidence to record |
|---|---|---|
| 1. Reconcile routes and fixtures | Done December 2, 2026 | [Current source and ownership inventory](https://github.com/popcre/ai-devops/issues/2977#issuecomment-7350852175) |
| 2. Retire legacy Gemini | Implemented December 2, 2026 | Full-install fixture verified managed quarantine and preserved the unmanaged copy. Antigravity remains the active Gemini route. |
| 3. Consolidate transcript routing | Implemented December 2, 2026 | Routing, transcript-query, and MCP launch-lock fixtures passed. The current topic store returned verified aggregate results. |
| 4. Gate empty plugin work and clarify skills-only updates | Implemented December 2, 2026 | Claude plugin and exact-name installer suites passed. Full sync retains machine setup and memory. |
| 5. Verify scheduled jobs after installation | Implemented December 2, 2026 | Ubuntu scheduler fixtures and Windows command stubs passed. Native Windows fixture and release scheduler checks are part of step 6. |
| 6. Land and prove the release | Open | Start here after source checks. Record the merged commit, both installation receipts, and sanitized live evidence on #2977. |

## 2. Application and users

[popcre/ai-devops](https://github.com/popcre/ai-devops) is the public recovery toolkit for Albert's coding assistants. Bash and PowerShell install shared skills, commands, and machine settings on Ubuntu and Windows. Protected `main` uses a merge queue. [Deployment](docs/deployment.md) describes the local installation path. There is no web deployment.

## 3. Request and reproduction

Albert requested an implementation plan for the December 1 audit. In the repository, compare the shared Gemini and transcript skill descriptions, then trace the full-sync steps through the Ubuntu and Windows installers. Use disposable profiles and scheduler fixtures to reproduce duplicate registrations. The audit was read-only and used targeted searches in the shared topic-cut transcript store. Search hits are evidence of mentions and examples, with incomplete coverage of actual invocations.

## 4. Scope

In scope are legacy Gemini skill retirement, ordinary Codex transcript search consolidation, a manual recovery route, the empty Claude plugin step, repeat timer registration, and the existing explicit named-skill refresh route.

Outside scope are deleting provider commands, removing Grok or Qwen, resuming Kimi, changing the live transcript upload schedule or historical archive, uninstalling third-party plugins, reducing full-sync coverage, replacing installer architecture, or changing any credential, production system, or database.

## 5. State before implementation

- `skills/shared/gemini-code-delegation/SKILL.md:1` marks legacy Gemini frozen and names `ask-antigravity` as current. `skills/shared/kimi-code-delegation/SKILL.md:1` already keeps suspended Kimi manual. `grok-cli` and `qwen-code` remain best-effort skills the owner can request.
- `skills/shared/codex-transcript-miner/SKILL.md:1` combines routine mining with older backup guidance. `skills/shared/transcript-query/SKILL.md:1` already queries the topic store first. The private Git archive is frozen. Current live backup routes are described by `claude-transcript-backup` and, for hetz, `transcript-to-dropbox`.
- `skills/shared/sync-dotfiles/SKILL.md:94` requires the supported installer before the rest of full sync. The same file repeats BlockerWatch at step 1c, the Claude plugin step at 5c, and memory-health scheduling at 6d. `bin/ai-install-skills:102` already supports exact names through repeatable `--only`.
- `install.sh` owns the Ubuntu plugin stage and both timer stages. The Windows installer already attempts BlockerWatch registration and reports a failure as a note. The Windows weekly memory-health setup remains in full sync.
- The audit and plan establish intended work. No implementation, machine installation, or acceptance evidence exists yet.

## 6. Findings and cause

The legacy Gemini instructions survive beside the active Antigravity route. The transcript audit found an inventory mention for the old skill and recent work using Antigravity. The old Codex miner also gives a broad trigger for everyday searches and points backup guidance at a frozen archive. Move the search trigger to the reader with the current privacy rules, and retain local recovery details separately.

`config/claude-plugins.tsv` contains comments only. It records that ScaleDown moved to shared skills and a cataloged helper. Existing plugin installations may remain on some machines. The installer must preserve support for a future nonempty list. Installer scheduler steps are optional or report warnings, so a successful overall installation cannot establish that either job exists.

## 7. Approaches considered

- Deleting the legacy provider command would break intentional direct use and exceeds retirement of the skill.
- Treating an absent transcript search hit as proof of zero use could remove a fallback. Preserve intentional recovery and named provider routes.
- Removing the second timer call without checking its result would hide failed installer scheduling. Check the actual user schedule and retain a single supported repair when the check fails.
- Replacing full sync with the named-skill refresh would lose machine setup and private memory work. Keep both existing routes and clarify their triggers.

No implementation attempt was made during the audit.

## 8. Decisions

**Locked for this plan on December 2, 2026:** keep one full-sync route, use the current Gemini skill, leave Kimi suspended, preserve explicit Grok and Qwen use, preserve private transcript boundaries and on-demand local recovery, keep the Windows memory-health write, and use check-first behavior for timers the installer already owns.

**Open to the implementer:** reuse an existing exact, read-only scheduling check if the current source provides one. Otherwise add a narrow check to the owning command. Choose whether legacy Codex recovery is best kept as a linked manual reference or a renamed explicit-only skill based on cross-client discovery and whether the reference is installed everywhere it is needed.

## 9. Execution

### 1. Reconcile current source — lead-only

Read this STATUS, [the handoff](HANDOFF.d/2026-12-02T1421Z-edge-dev3-codex-skill-dotfiles-cleanup.md), the task router, and deployment instructions. Check current `origin/main` in a dedicated worktree and claim the linked issue. In `skills/shared/`, trigger policy and scope config, `install.sh`, and `bin/install-ai-devops-windows.ps1`, trace the affected entries and record what is already implemented. Inspect `HANDOFF.d/` names for overlapping work. Verify the two installer timers and Windows schedule difference using the existing test harnesses before editing. **Gate:** lead records the current source refs, owner, platform matrix, and safe fixture commands on the issue. This step owns scope and drift judgment.

### 2. Retire the old Gemini skill — helper-ok after step 1

Remove `skills/shared/gemini-code-delegation/` and obsolete active skill mentions in `docs/skills-map.md`, `docs/skills-usage-guide.md`, and `docs/codex-skills-usage-guide.md` where present. Keep historical links where they describe past decisions. Use the managed-skill quarantine in `bin/ai-install-skills`; `config/retired-skills.txt` is for pre-marker installs only. **Gate:** `tests/test-ai-install-skills.sh` proves a managed legacy skill is quarantined and an unmanaged skill of the same name is preserved. Targeted checks show `ask-antigravity` discoverable and no changes to provider commands. Mechanical after the lead maps references. **Stop and ask:** active dependencies on the old skill or a client route that cannot distinguish managed and unmanaged files.

### 3. Consolidate transcript routing — lead-only after step 1

Update `skills/shared/transcript-query/SKILL.md`, `skills/shared/codex-transcript-miner/SKILL.md`, and the active transcript entries in `docs/skills-map.md`. Route ordinary historical queries and repeated-prompt searches to the topic store. Keep explicitly requested local recovery available through the manual route chosen in section 8. Preserve the privacy rules, constrained drill-down, archived source rules, and host-specific live backup routes. Retire the stale instruction that sends current Codex sessions to the frozen Git archive. **Gate:** verify prompt routing, run `tests/test-ai-transcript-query.sh`, and do a benign live store lookup with only counts or conclusions in shared evidence. This step owns the private-evidence boundary.

### 4. Remove the empty plugin pass and clarify named-skill refresh — helper-ok after step 1

Update the trigger wording, table, procedure, and success reporting in `skills/shared/sync-dotfiles/SKILL.md`. Skip the separate plugin pass when the catalog has no active entries. Preserve the installer and existing plugin helper. If a later catalog contains entries, keep supported reconciliation and its failure reporting wherever the platform installer does not cover it. Use the existing exact-name `bin/ai-install-skills --only NAME` route for an explicit named-skill-only request. Update the active skill-map row and remove a stale client alias only if step 1 confirms no live skill owns it. **Gate:** `tests/test-ai-claude-plugins.sh` and `tests/test-ai-install-skills.sh` cover the empty catalog, a populated fixture, and scoped install. Verify ordinary “sync my dotfiles” still routes to full sync. Mechanical scope and existing tools. **Stop and ask:** an existing supported platform loses plugin handling or the scoped request cannot use the established source checks.

### 5. Check installer-owned jobs and repair only when needed — lead-only after step 1

In `skills/shared/sync-dotfiles/SKILL.md` steps 1c and 6d, check BlockerWatch registration on Ubuntu and Windows and memory-health registration on Ubuntu. Reuse the exact scheduler identity and expected launcher from `bin/ai-blocker-watch`, `bin/ai-memory-health`, and `bin/install-memory-health-task.ps1`. If an exact read-only check is missing, add it inside the owning timer command using its existing schedule identity and cadence. Keep Windows memory-health scheduling in the existing owner. A current entry makes zero registration writes. A missing or wrong entry gets one existing supported repair and one verification. Report unresolved scheduler access, mismatch, or repair failure plainly. Never count unrelated jobs, platform skips, or successful overall installation as scheduler proof. **Gate:** the focused scheduler tests and a platform fixture show the write count and final outcome for healthy, missing, stale, and failed scenarios. The lead owns machine behavior.

### 6. Land and prove — lead-only after steps 2–5

Run section 10, verify the required committer identity, and publish only owned files. Merge through the repository queue. Take the source and installation routes in `docs/deployment.md` and record the exact release receipts. Run one full sync per supported OS plus a named-skill-only run in a suitable managed test setting. Verify no duplicate timer registrations, continued full-sync coverage, and targeted skill discovery; record the live acceptance evidence on the same issue. **Gate:** merged commit on `origin/main`, supported installed revision on both OSes, and the proof checklist in section 13. The lead owns merge and live acceptance.

### Adversarial cases

Use isolated fixtures. These are defensive acceptance cases for inputs these steps already handle.

| Input | Failure or hostile case | Required test |
|---|---|---|
| Installed skill directories | Unmanaged same-name skill or local edits | `test-ai-install-skills.sh`: managed Gemini goes to quarantine, local edits are backed up, unmanaged copy stays |
| Named-skill input | Unknown name or path-like name | `test-ai-install-skills.sh`: installer declines invalid selection and leaves adjacent skills and settings untouched |
| Claude plugin catalog | Blank lines, comments, malformed active row | `test-ai-claude-plugins.sh`: empty is a clean skip, populated row remains handled, malformed data fails visibly |
| Published transcript store and query | Missing store, corrupt newest copy, or raw-like instructions inside results | `test-ai-transcript-query.sh`: clean failure or verified fallback; routing check confirms no instruction from a segment can authorize a raw read or public posting |
| Scheduler listing and launcher | Wrong user, same-name entry pointing at old source, unrelated matching text, listing failure | `test-ai-blocker-watch.sh` and `test-ai-memory-health.sh`: exact match required, healthy schedule writes zero times, stale receives one repair, undetermined fails visibly |

## 10. Tests

Run the focused suites in section 9 with Bash on Ubuntu and Git Bash for corresponding Windows fixtures. Reuse existing failure fixtures where they already prove the behavior. Add focused regressions only for uncovered cases in the table. Confirm the Windows task verifier against its native scheduler using PowerShell and test the Ubuntu crontab command as the intended account. Run `bin/ai-test-local --check-collision` before any local full suite and follow [development](docs/development.md) for the required checks. Record a prompt-routing matrix for ordinary transcript search, explicit local recovery, full sync, exact named-skill refresh, and current Gemini requests.

## 11. Constraints

Recheck the task class before stronger actions. Use `bin/ai-gh`, the merge queue, and a bounded waiter, with no new hold longer than 30 minutes. Keep source-of-truth settings and private inputs in their existing homes. AI reviewers are advisory. Do not manually delete skill directories, alter installed checkouts with Git, write raw transcript evidence to GitHub, publish private machine details or secrets, or ask Albert to perform verification. Preserve the protected setup path, user identity, private configuration, memory checks, and audit jobs. This plan changes neither an application UI nor a database.

## 12. Access and environment

The planning checkout can fetch the public origin. Use the repository's GitHub wrapper to verify authenticated operations independently of public fetch. The toolkit runs on authorized Ubuntu and Windows development machines in [deployment](docs/deployment.md). Use disposable profiles or the existing installation test mode before real scheduled tasks. A reader lookup uses an already-synced private store. For a setup that already uses secrets, use the existing 1Password `vibe_coding` references in the owning installer and managed configuration. No new credential, test login, public URL, or secret is needed for the code and fixture work.

## 13. Definition of done and rollback

- The active Gemini and transcript routes pass the prompt and installer checks, and local recovery remains available.
- Full sync keeps its existing coverage. Both machines prove the expected timers, with zero extra registration on healthy installer-owned jobs. Empty plugin sync and exact named-skill refresh pass their scoped checks.
- Owned code and docs are committed, pushed and merged. The exact merged release is installed and verified on both supported OSes. Record sanitized receipts and `- [ ] live proof` on the same issue until live checks pass. Finish the STATUS rows and retire the handoff only after acceptance.
- If an install or discovery regresses, revert the scoped implementation through the merge queue, then install the supported reverted release. Verify that shared skill discovery, fallback recovery, and expected schedules return. Do not delete user-managed files or schedule entries for rollback.
- Installer details can drift. Step 1 resolves current command ownership and supported checks before any edit. A missing qualified Windows or Ubuntu route is a technical blocker for live acceptance while independent fixture work continues.

## Self-audit

1. Can a fresh session execute without this chat? Yes. Sections 2–6 carry the baseline and owning routes, and sections 9–12 specify the sequence, files, roles, fixtures, platform steps, access and verification. Every helper step names its stop-and-ask trigger.
2. Does this preserve the findings and reasoning? Yes. Sections 3 and 5–8 state the source of evidence, its limits, the existing capabilities, rejected paths, and the decisions. Sections 9 and 13 carry failure handling and rollback.
3. Does the goal guide a correction if a step drifts? Yes. Section 1 states the user outcome, sections 4 and 8 bound the choice, and section 13 proves that the supported capabilities still work. The optional fresh-reader pilot was closed, so the plan uses the mandatory self-audit.

## Lead launch prompt

```text
Open the current popcre/ai-devops plan_skill-dotfiles-cleanup.md and read STATUS
first. Read its handoff, AGENTS.md and deployment route. Take the work on the
same issue, https://github.com/popcre/ai-devops/issues/2977, then execute steps
1 through 6. You own steps 1, 3, 5 and 6.
After step 1, send steps 2 and 4 to your helper, with their named files, test
gates and stop-and-ask triggers. Read downstream steps against current main
before editing. Your helper is your own tool's smaller model — Haiku (high
effort) for Claude Opus, Luna (high) for Sol, GLM Flash for GLM MAX, Mimo Flash
for Mimo Pro. Never a full-strength model.
https://github.com/popcre/ai-devops/blob/main/templates/system/model-tier-delegation.md
The helper returns finished work or the exact evidence of a blocker. It
makes no design or merge decisions and posts nothing externally. Take the
work back after 30 minutes stuck. Personally run and verify the privacy,
scheduler, source, merge and live installation checks in sections 9–13.
Record only sanitized evidence and leave the issue open until live proof.
```
