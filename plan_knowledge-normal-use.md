---
summary: Make repository knowledge dependable in ordinary Claude and Codex sessions, with the 72-cell acceptance proof and fleet rollout.
kind: plan
status: done
read-when: changing the knowledge startup hook, its failure messages or timing, or finishing the twelve-repository Claude and Codex proof
---

# Normal-session repository knowledge acceptance

## STATUS

Issue: [#3878](https://github.com/popcre/ai-devops/issues/3878). Parent: [repository knowledge pilot](plan_repository-knowledge.md#status), [#3625](https://github.com/popcre/ai-devops/issues/3625).
The two predecessor handoffs landed in [#3851](https://github.com/popcre/ai-devops/pull/3851) and [#3879](https://github.com/popcre/ai-devops/pull/3879). Both were retired after live proof.
Claude completed Steps 1–5 and 7. Codex completed Step 6 and verified the rollout. The separate pilot delivery checks remain on #3625.

| Step | State, December 22, 2026 EST | Evidence |
|---|---|---|
| 0. Delivered foundation | Done | [#3856](https://github.com/popcre/ai-devops/pull/3856) `cd88b513`, [#3858](https://github.com/popcre/ai-devops/pull/3858) `7618f82e`, [#3859](https://github.com/popcre/ai-devops/pull/3859) `03ba9696`; [matrix](evals/bakeoffs/repo-knowledge/normal-use.md) |
| 1. Say when a lookup failed | Done, [#3868](https://github.com/popcre/ai-devops/pull/3868) `bbab69c0` | Network cut: "did not complete", `brief` exits 3; nonsense question: "no match" |
| 2. Read official decisions in one batch | Done | [#3867](https://github.com/popcre/ai-devops/pull/3867) `c982c7f7` |
| 3. Look up again after a failure or a new task | Done, #3868 | Same session: failure, then full note; "yes go ahead" silent; vessel-arrival prompt got its own pointers |
| 4. Correct the shared instruction | Done, #3868 | Five templates; parity and required-phrase tests pass |
| 5. Release and roll out | Done December 22 | `ab9dc304` ([#3870](https://github.com/popcre/ai-devops/pull/3870), [#3871](https://github.com/popcre/ai-devops/pull/3871)) on edge-dev4, edge-dev, hetz, 4837, 916 and t16; lookups matched in hybrid mode on each |
| 6. Codex hook trust | Done December 22 on all six computers | Owner approval on edge-dev4. [Managed hook](docs/repository-knowledge.md#startup-hook) on hetz, edge-dev, 4837, 916 and t16. [Live evidence](https://github.com/popcre/ai-devops/issues/3878) |
| 7. Prove all 72 cells | Done December 22 on `ab9dc304`: 72 of 72 cells and every control | Rounds 7 and 8, [matrix](evals/bakeoffs/repo-knowledge/normal-use.md#status) |

**Owner bar, December 22, 2026:** 100%, on at least 35 cases per client. This replaces the
24-cell size everywhere below: 36 cases for each client, 72 cells. Coverage of every settled
entry must also be 100% (`tools/repo_knowledge/coverage_check.py`).

On December 22 EST five fresh Codex sessions answered a merge question and supplied the same five ranked guide sections in order without a trust bypass. Session prefixes were hetz `01a2a0c4-defb`, edge-dev `01a2a0c4-e144`, 4837 `01a2a0c4-57a9`, 916 `01a2a0c4-e23e` and t16 `01a2a0c9-44d1`. The independently checked list matched all five. No user command or trust record was edited.

The original Item Master failure reached the NUL guard during duplicate matching. The invalid Oracle anchor belonged to a disposable draft and the clean control passed. Coordinate through the issue because direct cross-session delivery expired.

## 1. Ultimate goal

Anyone can ask Claude or Codex to do ordinary work in any of the twelve POP repositories without mentioning a knowledge tool. The assistant works from the current rule, says which document it used, and records a new lasting fact where the next session will find it. When it cannot reach the rules, it knows that and says so. It never mistakes "I could not check" for "there is no rule".

**If a step conflicts with this goal, the goal wins: stop and flag it.**

## 2. Application and users

AI DevOps is POP Creations' Bash, Python and PowerShell toolkit for engineering assistants on Windows and Ubuntu. It has no hosted service. GitHub is the source of truth, and `popcre/shared-db` holds company rulings. Employees do not use this feature; they use Oracle, which is separate.

The twelve repositories, from the [registry](config/repo-identities.tsv):

- `main`: `popcre/ai-devops`, `popcre/shared-db`, `u2giants/theoracle` (key `oracle`), `u2giants/popdam3`, `u2giants/popcrm-web`, `u2giants/poppim-web`.
- `develop`: `popcre/designflow-backend`, `-frontend`, `-bff`, `-data-syncing`, `-item-master`, `-tracking`.

How it works today: a prompt hook, `bin/ai-knowledge-hook`, runs `ai-kb prompt` when a task opens. That searches the repository's official revision, plus Shared DB for applications, and adds source pointers to the session. `ai-kb record` saves a fact. The [operator guide](docs/repository-knowledge.md) describes both.

## 3. Trigger

On December 21 the original version of this plan reported that sessions never used the knowledge tools, that Item Master could not record, and that Codex could not run commands. A second session checked those claims on edge-dev4 the same day and found further gaps. Another session delivered most repairs overnight. On December 22 the second session retested release `2bbd3d9d` and found what remains. This revision covers only that.

Reproduce the main remaining fault in Git Bash on any machine with the hook installed. It makes GitHub unreachable for one command only:

```bash
cd <popcrm-web checkout>
printf '{"hook_event_name":"UserPromptSubmit","session_id":"probe-1","cwd":"%s","prompt":"what counts as an active prospect"}' "$(pwd -W 2>/dev/null || pwd)" |
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=http.proxy GIT_CONFIG_VALUE_0=http://127.0.0.1:9 \
  bash ~/.config/ai-devops/knowledge-hook
```

It prints "No verified section match", which is false: nothing was searched. Do not simulate the failure with `url.<x>.insteadOf`. That changes the repository's identity, so the hook correctly stays silent and the test proves nothing.

## 4. Scope

**In:** failure wording, lookup speed, retry and later-task lookup, the shared instruction, release to development hosts, Codex trust, and the 24-cell proof.

**Not in this plan:** the employee-facing Oracle, product or schema changes, new search models or providers, mass backfill of old rulings, save reminders, pilot Stages 5 and 6 in the parent plan, the 916 construction workspace, EDGE-ALIEN and other machines not used for development, and any change to independent-reviewer scope (`context.APPS`).

## 5. Current state

Working, retested December 22 on edge-dev4 at `2bbd3d9d` in eight repositories (AI DevOps, Shared DB, Oracle, PopCRM, PopDAM, PopPIM, Item Master, Tracking): every lookup returned `matched` in `hybrid` mode.

- `context.startup_project` accepts all twelve repositories.
- `context.ensure_commit` fetches the official commit when a checkout is behind, without moving a branch.
- `hybrid_index.refresh_if_small` updates an outdated index inline, up to 48 sections. Larger changes use direct lookup and rebuild in the background.
- `recover._duplicate_candidates` skips unreadable prose. A malformed decision fails with its path, section and fix.
- The hook is registered for both clients on edge-dev4. Codex has not been given trust, so it does not run there.

Not working:

| Gap | Where | Observed |
|---|---|---|
| A failed lookup reads as "no match" | `context.prompt_context`; `hybrid_index.hybrid_resolve` | Network cut: hook says "No verified section match"; `ai-kb brief` says access is unavailable but exits 0 |
| A timeout or crash says nothing | `bin/ai-knowledge-hook` | `timeout 40 ... 2>/dev/null`, then `exit 0` |
| A failed first lookup is never retried | `capture.first_task_prompt` | It writes the session marker before the lookup runs |
| A later short task gets nothing | same function, `len(prompt) >= 160` | "now fix how vessel arrival dates are saved" returned 0 bytes as a second prompt |
| A long opening prompt gets nothing | `context.prompt_context`, 16,384-byte limit | A 17 KB prompt returned 0 bytes |
| An event over 64 KB gets nothing | `bin/ai-kb`, `prompt` action | The size check drops it before any lookup |
| Lookup is slow | `hybrid_index._load_official_decisions`; `context.official` | 6 to 8 seconds alone, 16 to 18 under load |
| The instruction names a folder that is not there | line 113 of `templates/system/CLAUDE-global.md` and the four `AGENTS-global-*.md` equivalents | From Tracking, `--shared ../shared-db` fails as "access is unavailable or revoked" |

## 6. Findings

1. **The time goes into starting Git.** One PopCRM lookup starts 48 Git processes, and 30 of them each read one Shared DB file. Their cost rises with machine load. A prototype using one `git cat-file --batch` process per repository returned identical records for PopCRM, Shared DB, Oracle and AI DevOps. In alternating runs under the same load it cut launches from 48 to 18 and the lookup from 15.9 and 18.1 seconds to 5.9 and 12.3. Timings vary too much between runs to use an absolute target; compare old and new in alternation. After the lookup, `unmerged_records` reads the application's decisions again (2 to 5 seconds) and `pending_count` adds about 2.
2. **The default location is right.** `context.company_root` finds Shared DB from the Git common directory, so it works from worktrees and from the nested `dflow_plm` and `popPIM` folders. Only the written `--shared ../shared-db` is wrong.
3. **A failing exit is already expected.** `knowledge_context` in `bin/ai-task-gates` prints "Knowledge incomplete" when `ai-kb brief` exits nonzero, but `brief` never does for a failed lookup. It is the only scripted caller.
4. **Codex cannot look things up itself.** Its command sandbox has no network, so `ai-kb brief` always fails there. The hook is its only route, which makes gaps in the hook worse for Codex than for Claude.
5. **Codex loses no instructions.** It warns that the combined size exceeds 32,768 bytes, but it quoted the last line of both its global and project files in AI DevOps and in Shared DB, the largest project file at 27,242 bytes. The limit applies to the project file alone. No repair is needed.
6. **The earlier Codex launch failure is gone.** Codex 0.175.0 ran read-only and write commands on edge-dev4 on December 21. Reopen it only if a cell fails to launch.
7. **The two Claude failures were citations, not answers.** PopDAM named no source. Shared DB cited the original ruling instead of the expected file. [#3863](https://github.com/popcre/ai-devops/pull/3863) has since made a `Source:` line a global rule, and no cell has been run on it.

## 7. Rejected approaches

- **Better instructions alone.** Before the hook, written guidance produced no lookups in any of the twelve December 21 trials.
- **Save reminders.** The [Stage 8d trial](docs/bake-offs/2026-12-19-stage-8d-reminder-trial.md) lowered good records by 21 points.
- **Blocking a prompt when lookup fails.** An outage would stop all work. The hook always exits 0.
- **Using an older index when GitHub is unreachable.** It could serve a withdrawn rule or one from a repository whose access was revoked.
- **Deciding "is this a new task?" with a model or topic score.** That adds a component that can be wrong. Making lookup cheap removes the need.
- **Raising the Codex size limit or cutting its instructions.** Finding 5 shows nothing is lost.
- **Counting a file read, a prompted command, bypassed hook trust, or a clean exit as proof of normal use.** Also rejected: settling an unverified ruling to pass a trial, or loading every repository into every session.

## 8. Decisions

**Locked**

- December 21, 2026: test all twelve repositories with both clients. Keep manual reading as the fallback and score it separately. Preserve reviewer scope.
- December 22, 2026: lookup is automatic; recording stays an instruction. A prompt is never blocked. Failure text never names a private source, quotes the prompt, or prints an error dump. The AI never writes or bypasses Codex hook trust. Change no pass rule after seeing a result: a changed case or rule needs a new fingerprint and a rerun of every cell it affects.

**Open to the lead**

- The exact wording of the failure messages, within Step 1's limits.
- The reply-word list and three-word threshold in Step 3, using the Step 7 control results.

## 9. The plan

Phase A is Steps 1 to 4 in one pull request. Phase B is Steps 5 to 7. Take a new worktree from current `origin/main`. No wait, retry or idle limit may exceed 30 minutes.

### Phase A: make lookup dependable

**1. Say when a lookup failed. `lead-only`: it separates "no rule" from "could not check".**
Add a `reason` to every incomplete result in `context._resolve_phase_one`, `hybrid_index.hybrid_resolve` and `retrieve.select`. `select` returns one message for "nothing found" and "disputed" today, and the fallback uses it when the index is broken, so split the two there. `hybrid_resolve` labels every result it returns, including those from `_serialize_hits`. A result with no reason is treated as a failed lookup, never as no match. Use a fixed set: `no_match`, `disputed`, `access`, `company_missing`, `stale`, `unavailable`, `too_large`, `invalid`.

- `prompt_context` keeps today's text for `no_match` only. `disputed` says the rule is contested and to open the sources. Every other reason says the lookup did not complete, that this does not mean no rule exists, and to read the governing guide directly and tell the person if it could not be checked.
- `company_missing` covers a Shared DB folder that is not there. It no longer says access was revoked.
- `ai-kb brief` still prints its JSON, then exits 3 for every reason except `no_match` and `disputed`.
- `bin/ai-knowledge-hook` prints one fixed line when `ai-kb prompt` times out or crashes, and still exits 0. It prints the same line when `ai-kb` is missing and the folder's `origin` belongs to `popcre` or `u2giants`. An unregistered folder stays silent. Have `ai-kb prompt` exit 0 with no output there, so silence and failure stay distinct.
- A prompt over 16,384 bytes is searched by its first 4,000 characters instead of being skipped. Raise the 64 KB event limit in `bin/ai-kb` to 1 MB so such a prompt reaches this rule; a larger event gets the incomplete-lookup message, not silence. Update the assertion in `test_review.py` that a 16,385-character prompt returns nothing.

*You'll know it worked when* the Section 3 command reports an incomplete lookup, the same command without the network cut returns pointers, and a nonsense question still reports no match.

**2. Read official decisions in one batch. `lead-only`: it reads the authority itself.**
Move the existing batch loop in `hybrid_index._read_official_cards` into a small shared blob reader, and call it from there, `context.official` and `hybrid_index._load_official_decisions`. It cannot stay in `hybrid_index`, which imports `context`. Share only the blob read, not record selection. The loop skips a missing or short object today, which suits index building; the two decision callers must raise instead. The two select different files today: only the second applies `is_excluded_path`. Keep each caller's own selection. `unmerged_records` keeps using the complete official set through `context.official`; giving it the filtered set would mislabel official rules as unmerged. Keep every existing check: path rules, header rules, revision, catalog validation, and a live head check per lookup. Add no cache. Bound the total bytes and time, and fail closed on a missing or short object: `catalog.validate` does not notice a dropped record unless another record points at it.

*You'll know it worked when* each caller returns records identical to its own old output for all twelve repositories at the same revisions, and a PopCRM `resolve` starts 20 Git processes or fewer. Those two decide the step. Also report old and new times for the whole `ai-kb prompt` command from at least five alternating runs; they depend on machine load, so they inform Step 3 and do not hold this step.

**3. Look up again after a failure or a new task. `lead-only`: it sets how often every session waits.** Needs Steps 1 and 2.
In `capture.first_task_prompt`, split the check from the marker.

- Record the attempt before the lookup and its outcome after it. The hook kills a stalled lookup at 40 seconds, so an attempt with no outcome counts as a failure. A match, `no_match` or `disputed` counts as success. An unreadable marker means nothing was tried or given.
- After a failure, the next real prompt tries again. After three failures in a row, wait five minutes between attempts, so an outage does not slow every prompt but the session still recovers.
- After a success, a later prompt gets a new lookup when at least three distinct words remain, counted before `retrieve.words` adds singular forms, after removing `retrieve.STOP` and a short fixed list of reply words (yes, no, ok, go, ahead, do, it, please, thanks, continue, proceed, now). "Fix vessel arrival dates" qualifies; "yes go ahead and do it now" does not. Skip the lookup too when every remaining word was already in a prompt this session looked up. Keep only hashes of those words in the session's state file, and never the prompt.
- The wait on such a prompt, several seconds and more on a busy machine, is accepted: it is the price of the right rule for a new task. Report how often it happens in Step 7.
- A later lookup that fails says so, like the first.
- Remember each pointer given by repository, path, anchor and a hash of its section body. A direct-lookup pointer has no body, so use its record's file digest. Print only new ones, and nothing if none are new. A changed section counts as new; an unrelated merge does not.
- A later lookup prints new pointers and, if private notes are waiting, the pending-note line. It does not run `unmerged_records` or repeat the recording line, which would act as the save reminder that failed its trial. Make `pending_count` look for the notes folder before its live checks, so it costs nothing when there are none.
- Notifications and plain replies stay ignored.

*You'll know it worked when* a session whose first lookup failed gets pointers on its next prompt, the vessel-arrival example gets its own pointers, "yes go ahead" gets nothing, an identical repeated question prints nothing new, and a session with four failures recovers once GitHub is back.

**4. Correct the shared instruction. `helper-ok`: exact text in five named files.**
In `templates/system/CLAUDE-global.md` and `AGENTS-global-{codex,zcode,mimo,antigravity}.md`, replace `ai-kb brief --repo . --shared ../shared-db` with `ai-kb brief --repo .` and delete "with the verified canonical sibling". Add one sentence: "If a lookup did not complete, say so; it does not mean no rule exists." Update `docs/repository-knowledge.md` to match Steps 1 to 3.
*Stop and ask if* a file's wording differs from the others, a generated copy or parity test needs a different edit, or any size limit fails.

*You'll know it worked when* `grep -rn "shared ../shared-db" templates skills docs` finds nothing and the template parity tests pass.

**Cut point.** Merge Phase A, update STATUS, and reread Phase B before starting it.

### Phase B: release and prove

**5. Release and roll out. `lead-only`: installation.**
Run `bin/ai-fleet-sync` for the merged commit as [deployment](docs/deployment.md) describes. It covers every host in `config/fleet-hosts.tsv`: edge-dev, edge-dev4, hetz, 4837, 916 and t16. A laptop on battery is handled by the script. For each host record the installed commit, `ai-install-knowledge-hook --check` for both clients, one self-lookup in AI DevOps, and one PopCRM lookup. Report an unreachable host by name; it does not hold the others.

*You'll know it worked when* every reachable host shows the merged commit and both lookups match.

**6. Codex hook trust. `lead-only`: a security boundary.**
Codex runs a user hook only after its owner approves it once, inside Codex. The AI must not write that approval or use `--dangerously-bypass-hook-trust`. First check the current Codex documentation for a supported managed route the owner's existing authority covers; use it if there is one. Otherwise bring the approval screen up and report exactly one item to Albert, per machine that runs Codex. Check there too what an approval is tied to. Keep the registered command text unchanged in Steps 1 to 4, which avoids asking twice if it is tied to that text. Claude cells and the rollout do not wait for this.

*You'll know it worked when* a normal Codex session, started without a bypass, receives the pointers.

**7. Rerun the 24 cells. `lead-only`: live proof.** Claude needs Step 5; Codex needs Steps 5 and 6.

1. Before any run, freeze cases v3 with a new fingerprint. State in advance that a citation passes when it names the expected guide or the settled ruling that guide itself cites as its authority. List the accepted documents per case in the frozen file. This corrects the rule for future runs only; round 2 stays recorded as 10 of 12.
   In `normal_use_trial.py`, `source_cited` accepts a file name anywhere in the answer. Make it check the `Source:` line.
2. Run three cells per client first: PopDAM, Shared DB and Item Master. They cover the known failures. If one fails for a product reason, repair and release before spending the rest.
3. Run the remaining cells, on one release, with `tools/repo_knowledge/normal_use_trial.py`. If a repair lands midway, rerun every cell.
4. Add live controls per client: network cut, a second task in the same session with an unrelated follow-up whose answer must not change, a stated hunch, and a repository without credentials. The trial script sends one prompt per process, so drive the second-task control by resuming the same session (`claude -p --resume`, `codex exec resume`), and check in the trace that the session ID did not change. Give the second task one new lasting fact as well, and check that it is still recorded.
5. Log the result with the `bake-off-log` skill. Keep raw traces in `Dropbox/ai/bake-offs/ai-devops/`.

*You'll know it worked when* all 24 cells and every control pass under the matrix's pass rule. A blocked or unrun cell is reported as that, never as a pass.

## 10. Tests

Keep green: `python -m unittest discover -s tools/repo_knowledge/tests`, `tests/test-ai-knowledge-hook.sh`, the `ai-task-gates` suite, and `bin/ai-test-local`, on Windows and Ubuntu.

| External input | Hostile or failing case | Test to add |
|---|---|---|
| GitHub access | Unreachable, refused or revoked | `test_prompt_context_reports_failed_lookup_not_no_match` |
| Failure text | Error output containing a private repository name or the prompt | `test_failure_message_names_no_source_or_prompt` |
| Shared DB location | Missing folder, wrong repository in its place | `test_missing_company_folder_is_not_called_revoked` |
| Checkout layout | Worktree, `dflow_plm`, `popPIM`, plain sibling | `test_company_root_layout_matrix` |
| `ai-kb brief` callers | Failure returned as success | `test_brief_exits_3_on_failed_lookup_and_0_on_no_match` |
| Hook process | Timeout, crash, exit 2, missing `ai-kb` | `hook reports a failed lookup and exits 0` in `tests/test-ai-knowledge-hook.sh` |
| Unregistered folder | Silence confused with failure | `hook stays silent outside registered repositories` in the same file |
| Prompt | Over 16,384 bytes; split multibyte character | `test_long_prompt_is_searched_by_its_opening` |
| Official documents | Path with spaces or newline; missing, short or oversized object | `test_batch_reader_fails_closed_on_bad_object` |
| Batch reader | Records differ from the old reader | `test_batch_reader_matches_single_reads` |
| Event size | Over 64 KB, over 1 MB | `test_oversized_event_reports_incomplete_lookup` |
| File selection | An excluded path holding a decision | `test_batch_reader_keeps_each_callers_exclusions` |
| Contested rule | Index broken, decision disputed | `test_disputed_rule_is_not_no_match_in_fallback` |
| Stalled lookup | Process killed before it reports | `test_killed_lookup_counts_as_a_failed_attempt` |
| Session marker | Failure, then success; a fourth failure, then recovery | `test_failed_lookup_is_retried_and_recovers_after_three` |
| Missing reason | A result returned without one, or over the size budget | `test_unlabelled_result_is_never_no_match` |
| Session state | Prompt text or readable words written to disk | `test_session_state_holds_no_prompt_text` |
| Pointer memory | Section text changed; only the revision changed | `test_only_changed_sections_are_shown_again` |
| Trial scoring | File name mentioned outside the `Source:` line | `test_source_cited_reads_the_source_line` |
| Later prompts | New short task, brief reply, notification, repeated question | `test_later_task_gets_new_pointers_only` |

## 11. Constraints

- One worktree per change; never edit the installed checkout. Commit only as Albert's verified identity. Branch and pull request; the AI merges through the queue.
- Reviews are advice. Fix blocking findings with the smallest change and put the rest in a follow-up issue.
- Declare the task class with `ai-task-gates` before editing and again before installing.
- On Windows, Python cannot open `/tmp` paths written inside a script, and a `bash` started outside Git Bash may be WSL.
- `ai-kb brief` must run from inside the repository it names.
- A lookup counts as normal use only when the installed hook delivered it.
- Never publish private source text, raw traces or trial prompts.

## 12. Access and environment

GitHub account `u2giants`, already signed in, and the existing Claude and Codex sign-ins. `ai-devops root` prints the installed toolkit. Host routes are in [deployment](docs/deployment.md). On edge-dev4, applications sit beside Shared DB, except DesignFlow under `dflow_plm` and PopPIM under `popPIM`. Frozen cases are in `Dropbox/ai/bake-offs/ai-devops/2026-12-22-knowledge-normal-use/`. No production login or new credential is needed. If one ever is, it belongs in 1Password vault `vibe_coding`.

## 13. Definition of done, rollback and risks

- [x] Steps 1 to 4 merged. [#3868](https://github.com/popcre/ai-devops/pull/3868) reports passing focused Windows tests. Linux passed at merge. Eleven Windows sections passed on the PR. The cancelled section 2 ran separately under Git Bash on edge-dev4 at `bbab69c0` against `c982c7f7` on December 22 EST, with 13 suites and zero failures. Two symlink-dependent checks skipped on this host.
- [x] The merged release `ab9dc304` was verified on all six development hosts in Step 5.
- [x] Codex receives pointers in a normal session on every development computer.
- [x] All 72 cells and the controls passed on `ab9dc304` (rounds 7 and 8).
- [x] The matrix, bake-off register, operator guide, parent plan and #3878 are updated. Both handoffs are deleted under the successor rule. #3878 closes only then; #3625 has its own remaining stages.

**Rollback** follows the [operator guide](docs/repository-knowledge.md#startup-hook) for managed Codex hooks. For user registrations run `ai-install-knowledge-hook --remove --client claude|codex` on one machine. Use `AI_KB_STARTUP=off` for one session. Direct reading of the guides always works.

**Risks:** one control per client catches a gross failure, not a small drop in quality. Later-task lookups may add noise; if a control shows wrong pointers changing an answer, raise the threshold before removing the feature. Codex may ask for trust again after an update; `ai-devops` doctor reports it. A missing owner approval leaves only the Codex half open.

## Second opinions, December 22, 2026

Two rounds each, read-only and separate. GLM-5.4 ended at "sound with named changes" and Codex `gpt-6.3-astra` (low) at the same. Neither has seen the text after its final corrections went in.

- Codex: oversized prompts vanish, the two readers select different files, sessions must recover after repeated failures, and an eight-word threshold misses short tasks.
- GLM: a killed lookup escapes the retry count, a disputed rule reads as no match, an unlabelled result can too, and later lookups must skip the slow extra checks.
- Changed by measurement: the draft blamed Shared DB's size and set a four-second target. The cost is process launches, and GLM withdrew its own size argument on that evidence.

## Self-audit

1. *Could a new session execute this without asking?* Yes. Sections 2, 3 and 5 give the repositories, a working reproduction and each gap's function. Section 9 gives behavior and a check for every step. Section 12 gives access.
2. *Does it carry the background and what was ruled out?* Yes. Section 6 holds the measurements, including which earlier worries proved unfounded. Section 7 lists rejected approaches with reasons.
3. *Is the goal clear enough to steer by when a step is wrong?* Yes. Section 1 states it with the rule that the goal wins. Section 8 separates locked from open decisions.

The original launch instructions below are historical. The two handoffs are preserved in Git history.

## Original lead launch prompt (completed)

```text
Continue popcre/ai-devops issue #3878. Read AGENTS.md, then all of plan_knowledge-normal-use.md, starting with its STATUS. Check the issue for a session that already claimed a step, then claim yours there.
Do Steps 1, 2, 3, 5, 6 and 7 yourself. Give Step 4 to your helper once Steps 1 to 3 have settled the behavior it describes. Your helper is your own tool's smaller model — Haiku (high effort) for Claude Opus, Luna (high) for Sol, GLM Flash for GLM MAX, Mimo Flash for Mimo Pro. Never a full-strength model. Follow https://github.com/popcre/ai-devops/blob/main/templates/system/model-tier-delegation.md. The helper returns finished work or an evidenced blocker, makes no design decisions, does not merge or post, asks you when Step 4's stop trigger fires, and is taken back after 30 minutes stuck.
Run every "you'll know it worked when" check yourself. Never bypass Codex hook trust, never change a pass rule after seeing a result, and report blocked cells as blocked. Update STATUS after each step. Steps 1 to 5 and 7 are done; start at the first open step. Keep #3878 open until every box on it is ticked.
```
