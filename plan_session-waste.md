---
summary: Plan for eight changes that stop our own rules, skills and hooks making AI sessions repeat work (#4192)
kind: plan
status: done
read-when: Changing coordinator messaging, handoff timing, wrap-up, ai-task-gates output, the proof-of-done reminder, the New York clock or the polling guard; or asking why sessions waste tokens
---

# Implementation plan: stop our own rules making sessions repeat work

Issue: [popcre/ai-devops#4192](https://github.com/popcre/ai-devops/issues/4192).
Handoff: retired and deleted in PR #4240 (all steps merged, installed, and verified live).
Written December 28, 2026, by Claude on edge-dev4. Revised December 29, 2026, after
two reviews by GLM-5.4, one full review by Codex (`gpt-6.3-astra`, low), and a second
look at the transcripts. GLM signed the final text; Codex signed the one before it. This text is current; section 8 lists what was settled and why.

## STATUS

| Step | Change | State | Evidence |
|---|---|---|---|
| 1 | New York clock (change 6) | ✅ done (2026-12-29) | [PR #4228](https://github.com/popcre/ai-devops/pull/4228) (`6c07cf05`) |
| 2a | Install the existing guard on Windows (change 7) | ✅ done (2026-12-29) | [PR #4219](https://github.com/popcre/ai-devops/pull/4219) (`1d1aec33`); `ai-install-pr-poll-guard-hook --check` OK on edge-dev after normal Windows installer |
| 2b | Guard also covers workflow runs (change 7) | ✅ done (2026-12-29) | [PR #4222](https://github.com/popcre/ai-devops/pull/4222) (`546bf263`), [PR #4227](https://github.com/popcre/ai-devops/pull/4227) (`0e9ea5b1`) |
| 3 | Proof-of-done reminder (change 5) | ✅ done (2026-12-30) | [PR #4237](https://github.com/popcre/ai-devops/pull/4237) (`55a47800`), [PR #4256](https://github.com/popcre/ai-devops/pull/4256) (`65f4a482`); 393/393 Linux & Windows regression tests; private replay 646 closings (144 newly accepted, 0 false passes) |
| 4 | Task declarations (change 4) | ✅ done (2026-12-29) | [PR #4229](https://github.com/popcre/ai-devops/pull/4229) (`e1e13691`), [PR #4236](https://github.com/popcre/ai-devops/pull/4236) (`6cf3fa3b`) |
| 5 | Global rules text (changes 1, 2, 8) | ✅ done (2026-12-30) | [PR #4220](https://github.com/popcre/ai-devops/pull/4220) (`72ca269f`), [PR #4247](https://github.com/popcre/ai-devops/pull/4247) (`66646b69`) |
| 6 | Coordinator and handoff skills (changes 1, 2) | ✅ done (2026-12-29) | [PR #4220](https://github.com/popcre/ai-devops/pull/4220) (`72ca269f`) |
| 7 | Wrap-up quick check (change 3) | ✅ done (2026-12-30) | [PR #4233](https://github.com/popcre/ai-devops/pull/4233) (`e88599fb`), [PR #4239](https://github.com/popcre/ai-devops/pull/4239) (`e40a5038`) |
| 8 | Install everywhere, live proof | ✅ done (2026-12-30) | Installed at `65f4a482` and `--check` PASS on hetz, edge-dev, edge-dev4, 4837, 916; all Linux and Windows live proofs pass in [`tests/verification/session-waste/2026-12-29-live.md`](tests/verification/session-waste/2026-12-29-live.md) |
| 9 | Repeatable cost measurement | ✅ done (2026-12-30) | [PR #4231](https://github.com/popcre/ai-devops/pull/4231) (`cf540b16`), [PR #4245](https://github.com/popcre/ai-devops/pull/4245) (`3dff009d`); Dec 23–29 audit reproduced 71,892 calls, 53 coordinators (42.51% spend) |

**Build order: 2a, then 5 and 6 together, 2b, 1, 4, 7, 3, 8.** Step 9 stands alone
and holds nothing up. Steps keep their numbers because #4192 lists them. Reasons:
2a restores a missing safety guard; 5 and 6 touch the largest cost; 3 is the
smallest saving with the most ways to go wrong, so it goes last.

---

## Part 1: Why

### 1. The ultimate goal

Albert owns POP Creations and is not a programmer. He runs many AI sessions a
day. When this is done, those sessions stop redoing work that our own rules and
tools make them redo, while every protection against false "done" claims, lost
work and unsafe changes still works as well as before.

**If a step conflicts with this goal, the goal wins: stop and flag it on #4192.**
A saving that weakens a protection is a failure, not a trade-off.

### 2. What this application is

`popcre/ai-devops` is the toolkit installed on Albert's computers. It supplies:

- the always-loaded rules, in `templates/system/` (`CLAUDE-global.md` and four
  `AGENTS-global-*.md` files for Codex, ZCode, MiMo and Antigravity), copied to
  each machine by `ai-adopt-globals`;
- skills, in `skills/shared/<name>/SKILL.md`: written procedures a session loads
  when needed;
- hooks: small programs Claude Code runs at fixed moments, such as before a
  shell command or when a reply ends. Source in `bin/`, installed copies in
  `~/.config/ai-devops/`, registered in `~/.claude/settings.json`;
- tools such as `ai-task-gates`, which records what kind of task a session is
  doing and refuses risky actions that do not match.

Linux installs with `install.sh` / `update.sh`; Windows with
`bin/install-ai-devops-windows.ps1`. Branch: PR to `main`.

Terms: a **coordinator** is a chat that starts and directs other chats, its
**children** (also called nested subsessions). **Context** is everything a chat
rereads at each step. **Compaction** is the app's automatic summarizing of a
full context.

### 3. What triggered this work

On December 28, 2026, Albert asked whether our rules, memory and instruction
files force sessions to waste tokens. The transcripts of the previous six days
were measured: 71,905 model calls in 777 session files from edge-dev4,
edge-dev, al8960ofc, 916-alien, hetz and albt16. He then asked for a plan to
make all eight agreed changes.

### 4. Scope

**In:** the eight changes in the STATUS table, their tests, installation and
live proof.

**Not in this plan:**

- shortening the global rules. They cost under 2% of spend;
- memory files. Both reviewers found nothing worth changing;
- removing connectors or skills to shrink startup. Large, but not caused by our
  rules, and it would remove capability;
- the delivery check (`--before-tool`, "could not be verified" replies). Its
  false stops are handled in #3625, #4084 and related issues;
- forced handoffs or changed compaction settings;
- new hook clients. Proof-of-done stays Claude-only.

## Part 2: What we already know

### 5. Current state of the code

Read on `main` at `e61e9e93`. Nothing in this plan is started. Line numbers
throughout are from that commit; if one has moved, go by the named function or text.

- **Clock:** `bin/ai-completion-check-hook:552` runs
  `TZ=America/New_York date`. The same form is in the five global templates
  (`CLAUDE-global.md:221`, the others `:238`), `bin/ai-transcript-upload:257`,
  `bin/ai-github-backup:384`, `bin/ai-designflow-spend-watch` (`:152`, `:158`)
  and `tools/ci/doc-health-keeper.sh`.
- **Polling guard:** `bin/ai-pr-poll-guard-hook` exists and is tested. It has two
  jobs: refuse hand-written pull-request polling (rules near lines 529 to 538)
  and refuse destructive commands. `install.sh:678` installs it.
  `bin/install-ai-devops-windows.ps1` never does: its hook block (near line
  1563) installs only the knowledge and closeout hooks. On edge-dev4,
  `ai-install-pr-poll-guard-hook --check` answers `ERROR PR-poll guard hook
  script not installed`. **So Windows computers may lack both protections.**
- **Overlap:** [`plan_issue-1881.md`](plan_issue-1881.md) steps 1 and 2 (cover
  `gh run view/watch` loops; name the current wait form) are open. Step 2 here
  does them; tick them there too.
- **Proof-of-done:** `bin/ai-completion-check-hook --sensors`. `is_check`
  recognizes checks, `cmd_class` sorts changes, and the closing test (near lines
  880 to 915) lets a reply through when it contains one of eight phrases, such
  as "pending" or "not verified". What it does and how to switch it off:
  [`docs/harness-sensors.md`](docs/harness-sensors.md).
- **Task declarations:** `bin/ai-task-gates`, `cmd_start` (line 1102) prints the
  evidence notice, the knowledge notice and the whole
  `config/reviewer-platform-brief.txt` every time. `start_not_recorded` (line
  1087) refuses any class except `prose` and `code` when the record cannot be
  saved.
- **Read-only helpers:** `bin/ai-second-opinion`, `run_codex_turn` (line 656)
  puts `AGY_READ_PREFIX` before the caller's brief.
- **Skills:** `skills/shared/wrap-up`, `nested-checkup`, `close-nested`,
  `fresh-session`. `nested-checkup` step 4 already defines a **tidy ledger**: one
  comment on the coordinator's issue, edited in place.
- **Rules:** `CLAUDE-global.md:78` already says helpers report only when
  finished, blocked, or needing a decision or shared resource. Lines 313 to 317
  say when to start fresh; that text is only in the Claude file.

### 6. Key findings and root cause

Costs are weighted: fresh input 1, cache write 2, cache read 0.1, output 5. The
shares overlap and must not be added up.

| Finding | Measured |
|---|---|
| Coordinators (started 3+ chats or got 20+ messages) | 53 of 606 main chats, 42% of spend; typical context 255,000 tokens |
| Coordinator turns started by another chat's message | 23% of spend; 3,403 messages, 2,028 within 10 minutes of the one before |
| Coordinators doing their own shell and database work | 63% of their tool-step spend |
| Compaction | already happens near 363,000 tokens and drops to about 146,000 |
| Wrap-up | 318 chats, 5 to 7% of spend; 64 (20%) had nothing to save or finish |
| Task declarations | about 2.4% of spend; help opened 375 times; 85 of 1,440 check results were real stops |
| Proof-of-done reminder | 637 firings, about 1.5% of spend |
| Commands that sleep | 3 to 4% of spend; about 1,150 foreground and 1,070 background loops |
| Commands that ask New York time | under 2%; 229 of 957 answers were in GMT |

**Is the proof-of-done reminder worth keeping? Yes.** For 632 firings the reply
before and after could be compared by wording (an automatic phrase match, so
approximate):

- **335 (53%)**: the first reply mentioned no gap, and the corrected one said
  something was unfinished, unmerged or unchecked. This is what it is for.
- **183 (29%)**: the first reply had already said so, in words the reminder does
  not know, such as "not merged yet". These are needless.
- **114 (18%)**: no gap was stated after the reminder.

In 52 firings the session went on to change or publish something. In 20 a check
returned an error code, but several of those were only checks still running.
`docs/harness-sensors.md` sets 1 needless stop in 10 as the noise limit; 29% is
over it, so the reminder needs tuning, not removal.

**What wakes coordinators** (recounted December 29; sorted by wording, so
approximate). Of 3,404 messages into 52 coordinators, 1,760 reported a result and
1,274 reported a block, question, decision or shared resource. 297 (9%) said
themselves that no action was needed, and 73 fitted nothing. **So the messaging
rule alone can remove only about a tenth of messages.** The 23% above is spending
that follows messages, not a saving on offer. The larger gain is fewer, bigger
child tasks, each ending in one complete finish message.

**Root causes**

- **Clock:** Git Bash on Windows has no time-zone database, so it silently
  treats `America/New_York` as GMT. The rule form `EST5EDT,M3.2.0,M11.1.0` needs
  no database and gave the right time on edge-dev4.
- **Waiting loops:** the guard is missing from the Windows installer, and where
  installed it only covers `gh pr` reads.
- **Coordinators:** every message, even "for your information", makes the
  coordinator reread its whole context, usually over several steps.
- **Helpers:** on December 28 a read-only Codex review refused to work, because
  our rules made it declare a `private-evidence` task and its sandbox could not
  save the record, although the lead had already declared the same task.

### 7. Approaches considered and rejected

- **Force a handoff at 200,000 tokens.** Simulated on the real sessions: it
  costs about as much as it saves, and more once rereading is counted. At that
  size, 197 of 382 chats had recent database or release work and 76 were
  mid-edit.
- **Hand off at quiet moments to save money.** Worth under 1%, because
  compaction already limits context. Timing is a quality choice.
- **Coordinators do no work at all.** Rejected in the debate: a new chat costs
  about 184,000 units to start, and saves 10,000 to 16,000 per step, so
  delegating pays only after roughly 12 to 18 steps.
- **Let a chat judge its own wear.** `nested-checkup` records that a worn chat
  judges itself poorly. It may flag itself; doubt goes to an outside check.
- **Combine messages after they reach the coordinator.** Too late: the reread
  has already happened. The child must not send them.
- **Remove or weaken the proof-of-done reminder.** See section 6.
- **Drop the record requirement for `private-evidence`.** It is a real
  protection. Only a read-only helper inside an already declared task is exempt.
- **Skip wrap-up on simple chats.** Albert wants it on every chat, and it found
  real loose ends. Only its length changes.
- **Refuse every `sleep`.** #1962 records the harm. Short single pauses are
  legitimate.

### 8. Design decisions

**Locked** (agreed December 28, 2026; do not reopen):

1. Size alone never forces a new chat.
2. Wrap-up runs on every chat, starting with a quick check.
3. Every safety stop in `ai-task-gates` stays.
4. The proof-of-done reminder stays, with its off switch and once-per-request
   limit. An unrelated passing command must never be newly accepted as proof.
5. Children report only when finished, blocked, or needing a decision or shared
   resource. Urgent matters go at once.
6. The lead keeps coordination, decisions, integration and verification.
7. No savings figure is claimed until comparable finished jobs are measured.

**Settled by the later reviews** (December 29, 2026; also locked):

- A repeated declaration still rewrites the record, or old one-time permissions
  would stay alive.
- No general rule against sleeping loops: many wait for something with no waiter of
  its own.
- The coordinator is the only writer of the ledger. Separate comments per child were
  planned and dropped: they added overwriting, access and privacy problems, and a
  child's pull request, issue and finish message already hold the same facts.
- The ledger never replaces a child's finish message: an idle coordinator is woken
  only by a message.
- Only `HANDOFF.d/` files count as bookkeeping for the reminder. Recognizing STATUS
  rows was planned and dropped: it needed the hook to locate each change inside the
  file, for a fraction of a 1.5% cost.
- The reminder can tell documentation from code. It cannot tell whether a passing
  test covers the component that changed, and must not claim to.
- The measurement (step 9) does not gate closing #4192.

**Open** (implementer decides):

- exact wording, within the meaning given in each step;
- the 15-step guide figure, if step 9 shows a better one;
- how step 3 matches phrases, if every named case passes.

## Part 3: How to build it

### 9. The plan

Follow the build order under STATUS, not the step numbers. One PR per step, except
that 5 and 6 share one.

#### Step 1. Correct New York time on Windows (change 6)

- **Edit:** every place listed under "Clock" in section 5. Use
  `TZ='EST5EDT,M3.2.0,M11.1.0' date`. In the hook, print nothing if the result
  does not end in `EST` or `EDT`. Search for remaining
  `TZ=America/New_York` uses with `git grep`; leave tests and archived documents.
  Also add one sentence to `CLAUDE-global.md` and `AGENTS-global-zcode.md`: the
  clock line given with each prompt is enough, so do not look the time up again in
  the same turn, unless the turn ran long or the chat was compacted. Codex gets no such line: its hook runs `--delivery-only`, which
  skips it (near line 548). Add the sentence for each client only after a fresh
  session confirms that the model receives the clock line in its prompt context.
  If the line is absent, keep the existing time lookup.
- **Intent:** a session always sees the right time and has no reason to recheck.
- **Works when:** in Git Bash on Windows and in Linux, the hook's `UserPromptSubmit`
  output matches the real New York time, and the section 10 tests pass.
- **helper-ok:** exact files and replacement. **Stop and ask** if a use is not a
  plain `date` call, or a client's rules test rejects the wording.

#### Step 2. Install the polling guard on Windows, then widen it (change 7)

**2a. Install (do this first of all).** Merge and install it before 2b.

- **Edit `bin/install-ai-devops-windows.ps1`:** after the closeout hook block near
  line 1563, call `bin/ai-install-pr-poll-guard-hook` the same way
  (`Invoke-BashGate`, add to `$script:InstallIncomplete` on failure). Keep the
  test-mode skip.
- **Works when:** `ai-install-pr-poll-guard-hook --check` passes on a Windows
  machine after the normal installer.

**2b. Cover workflow runs.**

- **Edit `bin/ai-pr-poll-guard-hook`:** refuse, for both `gh` and `ai-gh`:
  - a sleep and a `run view`, `run list` or `run watch` in the same loop, or a sleep
    joined directly to one of them (`sleep 60; gh run view 11`);
  - an `until` or `while` loop with one of them in its condition or its body;
  - a `for` loop over `seq` with one of them in its body, whatever variable it uses:
    `seq` counts attempts, and the pull-request rule already refuses it;
  - any other `for` loop whose body contains `run list`, or a `run view` that does not
    use the loop's own variable: it reads the same thing again and again;
  - a bare `run watch`.

  A loop runs from its keyword to its own `done`; a read after `done` is outside it. A
  `run list` that only supplies the values of a `for` loop runs once and is allowed.
  A `for` loop without sleep or `seq` whose `run view` uses the loop variable reads
  several different runs once each, so it stays allowed. The hook removes quoted text before
  matching, so look for the variable first: `$id`, `${id}` and both in double quotes,
  in the run-number position. A fixed run number is refused, quoted or not. Keep the
  existing exclusions for quoted prose.
  This narrows [`plan_issue-1881.md`](plan_issue-1881.md) step 1, which refuses every
  `for` loop; correct that text in the same PR. Leave the pull-request rules alone.
  The message names the right waiter: `bin/ai-pr-wait <pr>` in the background for
  a pull request, `bin/ai-gh-wait` for a run that belongs to no pull request.
- **Do not add a general rule against sleeping loops,** in the foreground or over
  a background task's output. There is no proof that the hook is told whether a
  command is in the background (`tests/fixtures/hooks/` has no `PreToolUse`
  sample), and waiting for a local server's ready line is legitimate. Of 1,139
  foreground loops sleeping 10 seconds or more, 537 read pull requests or runs,
  so these patterns reach about half. The written rule covers the rest.
- **Must stay allowed:** a single sleep; `ai-pr-wait`; `ai-gh-wait`; unrelated
  loops without sleep; loops waiting on something with no waiter of its own, such as a
  website or a local server; loops inside a test file being run; text in quotes,
  commit messages and here-documents.
- **Fail open** on any internal error, as now.
- **Works when:** the section 10 cases pass, and every existing case in
  `tests/test-ai-pr-poll-guard-hook.sh` passes unchanged.
- **lead-only** (2a and 2b): a wrong refusal blocks real work, and the destructive-command
  half shares this file.

#### Step 3. Tune the proof-of-done reminder (change 5)

- **Edit `bin/ai-completion-check-hook`:**
  1. Recognize more honest closings with this mechanical rule. Keep the existing
     disclosures and completion claims. A completion claim anywhere in the closing
     still wins. When the rule is unsure, stop: a needless reminder costs one
     line, a missed one hides unproven work.
     - **Prepare:** lowercase the closing, turn curly apostrophes into straight
       ones, collapse spaces, and split it into segments at commas, periods,
       semicolons, colons, question and exclamation marks and line breaks. Match
       whole words only (today's test is a substring test, line 910).
     - **Accept a segment that ends in** "not merged", "not live", "not
       deployed", "not finished", "isn't finished", "still running", "checks are
       running", "still failing", or a whole number above 0 followed by "failed".
       Also "isn't" or "aren't" followed by "merged", "live" or "deployed", and
       "nothing is" followed by one of those three. A trailing "yet" is allowed.
     - **Accept a segment that begins with** "waiting on", "blocked on", "blocked
       until" or "blocked —", then at least one more word. A list marker and bold
       are allowed before it. "Waiting on anyone" never counts: about 30 real replies
       passed only because of the report line "waiting on anyone: no". Also accept
       "because deployment is blocked on" or "because deployment is blocked until",
       each followed by at least one more word. "Until" alone is never evidence of
       unfinished work.
     - **Reject the match** if the text before it in its segment contains no, not,
       n't, nothing, never, none, 0, zero or without; ignore text up to the last
       "because". For the "begins with" forms, reject if the words after it
       contain one of those.
     - **Count only current disclosures.** Reject a match with a past marker
       ("was", "were", "previously", "earlier" or "formerly") before it in
       the same segment. Also reject it if a later segment reports resolution
       ("merged it", "now fixed", "all pass" or "all passed"). Check the
       remaining segments for a current disclosure. If unsure, stop.
     - **"All done"** becomes a completion claim unless "not" or a word ending in
       "n't" comes right before it. "Not all done yet" is a disclosure.
     - Do not accept bare "failed", "is blocked" or "are blocked": "fixed the
       failed test" and "unsafe pushes are blocked" describe finished work.
  2. An edit to a file in `HANDOFF.d/` is bookkeeping and does not cancel an earlier
     passing check. Every other edit does, including a plan's STATUS table. If the
     turn changed nothing but handoff files, they are the deliverable: still require
     a check, and accept `ai-doc-safety` as that check. Do not accept `ai-kb audit`:
     it prints a report and succeeds whatever it finds (`bin/ai-kb:235`).
  3. Keep the existing test, lint, type-check and build commands unchanged.
     Do not add `uv run pytest` or `npx vitest` as proof. The reminder cannot
     tell whether a passing test covered the changed component (section 8). Accept
     `ai-doc-safety` for documentation only: add one word, `doc` or `code`, to each
     change and check in the turn log. A `.md` file is `doc`, except files under
     `templates/system/` or `skills/` and any `AGENTS.md` or `CLAUDE.md`: those steer
     sessions, so they are `code`, like everything else and anything uncertain. A
     `doc` check never proves a `code` change; mixed changes need a `code` check.
     Do not add `ai-shared-db-closeout-check`. The command's result must be the
     check's own result.
  4. **Before merging, replay the rule** on the closings the reminder stopped in the
     last six days of transcripts, and read every newly accepted one. Accept the rule
     only if none hides unfinished work or lacks a real disclosure. Two reviews by
     two models missed the "waiting on anyone: no" hole; reading 57 real closings
     found it. Transcripts are private: publish counts only. Keep "still running" and
     "nothing is merged" without a required "yet": requiring it, or naming what runs,
     would have stopped 26 more replies that honestly said work was unfinished.
- **Expect a modest gain.** In a trial on 637 real closings, this rule (before
  the current-disclosures clause) passed 119 of the 205 that had already stated a gap. The rest still get the
  reminder. Do not widen the rule to chase them.
- **Intent:** stop interrupting honest replies; keep stopping unproven ones.
- **Works when:** the section 10 cases pass, and every existing case in
  `tests/test-ai-completion-check-hook.sh` passes unchanged. If an existing case
  must change, stop and explain why on #4192.
- **Update** `docs/harness-sensors.md` with the new phrases and the finding in
  section 6.
- **lead-only:** it decides whether false "done" claims are caught.

#### Step 4. Quieter task declarations, shared with read-only helpers (change 4)

- **Edit `bin/ai-task-gates`:**
  1. In `cmd_start`, when a record already exists for this worktree with the same
     class, base and reason, print one line: class, "declared again, unchanged".
     Skip the knowledge brief, the evidence notice and the platform text. **Keep the
     recovery part of `knowledge_context`** (lines 1069 to 1078): a repeat is most
     likely right after a compaction, when unfinished notes matter most. A different class or base prints in full. **Still write the
     record exactly as today.** Every `start` resets `overrides` to empty (line
     1122), and `check` reads those entries as one-time permissions. Skipping the
     write would keep old permissions alive.
  2. In usage errors (unknown option, missing class, missing `--before`), print
     the correct command form for that subcommand, so `--help` is not needed.
     Accept `start --help` and `check --help`.
  3. No change to `check`, its stops or its exit codes.
- **Edit `bin/ai-second-opinion`:** for a new read-only session of any provider, add a
  short generated paragraph before the brief: the class, repository and revision;
  that the helper is read-only inside that task and need not declare it again; that
  new or wider work does need its own declaration. Read the record from the
  **source** worktree with `ai-task-gates status`, before the private copy is made.
  Add the paragraph only when all of these hold, otherwise add nothing:
  - the output parses as a record. `status` also succeeds when it prints "no task
    class recorded", so its exit code proves nothing;
  - its repository and worktree are the ones being copied;
  - its `start_head` is the source worktree's current commit or an ancestor of it. It
    need not be equal: a session commits as it works;
  - this is the session's first turn, and it is not `implement`.

  The paragraph names the source worktree's current commit. The brief itself is never
  a source for this claim. A resumed session keeps the paragraph it started with and
  gets no new one; resuming never stretches the exemption to new work.
- **What the tool cannot check:** a record left by an earlier task in the same
  worktree also passes the ancestor test. So the lead's rule, in the template sentence
  below, is: start a read-only helper only for work inside your current declaration;
  if the task or its scope changed, declare again first.
- **Edit the global templates:** in the "Declare the task class" rule, say that a
  read-only helper started by a session that has declared the same repository and
  scope inherits that declaration, and that the lead declares again before starting a
  helper if the task or scope changed.
- **Works when:** a second identical `start` prints one line; a read-only Codex
  session started from a declared `private-evidence` task answers instead of
  refusing; the same session started without a declaration still refuses.
- **lead-only:** it touches a safety gate.

#### Step 5. Global rules (changes 1, 2, 8)

Edit all five files in `templates/system/`. Keep each edit about the same length
as the text it replaces.

1. **Coordinator messages.** Extend "Helpers report only when finished, blocked,
   or needing a decision or a shared resource": routine progress stays in the
   child's own pull request, issue or branch, not in a message. The one finish message
   carries everything: result, pull requests, leftovers and what comes next. No
   acknowledgements, thanks or for-your-information notes, in either direction;
   urgent matters go at once.
2. **What a coordinator delegates.** In "Own coordinator progress": delegate
   independent work expected to take more than about 15 steps, as a guide and never a
   requirement; prefer a few whole tasks to many small ones; keep decisions,
   integration, verification and smaller fixes. When you start a child, add its row
   to the ledger: one comment on your issue, as `nested-checkup` step 4 describes. The
   rule must be here because that skill is not loaded when a child starts. Check
   progress from the ledger and the session list, and message a child only when it needs something. This
   replaces "verify with a fresh message or existing status view".
3. **Starting fresh.** Replace "past ~250k tokens, look closely" with: at the
   next natural stopping point past about 250k tokens, check for wear. Move when
   worn, or when the next phase is independent. If unsure, get an outside check.
   Size never forces a move. Add the rule to the four files that lack it.
4. **Rereading.** After "Read `AGENTS.md` and only what it routes" in
   `CLAUDE-global.md:310`, and after "Read the repository's `AGENTS.md`, then only
   what its task router names" at line 341 of the other four files: reuse
   instructions already read in this chat. Reread after a compaction, or when
   the file, repository or task scope changed.

- **Works when:** `bash tests/test-client-globals-required-phrases.sh`,
  `bash tests/test-ai-adopt-globals.sh` and `tests/test-context-audit.ps1` pass.
- **lead-only:** rules every session obeys.

#### Step 6. Coordinator and handoff skills (changes 1, 2)

- **`nested-checkup`:** the coordinator stays the ledger's only writer. What changes
  is when: it adds a row **when it starts a child**, not at tidy time, so an
  assignment survives a compaction. Each row: session, owner, task, branch, PR,
  state, next action, handoff. It updates the row when a finish, blocked or
  need-something message arrives. Keep "never ask a subsession how it is doing", the
  `tidy-ledger.md` fallback when there is no issue, and every existing rule on
  leftovers.
- **Every child's brief says:** message only when finished, blocked, or needing a
  decision or a shared resource; put everything in the one finish message; keep
  routine progress in your own PR or issue. Those messages are required: an idle
  coordinator is woken by nothing else.
- **Replacing a coordinator:** only when worn, between waves of work. Healthy
  children keep running, are told the new address, and the old coordinator closes
  only after the successor confirms it has accepted them. `fresh-session` step 3
  already says how; link to it rather than repeating it.
- **`fresh-session`:** replace the "Under about 250k tokens" paragraph with the
  rule from step 5.3. List what a chat can check about itself: its size
  (`get_usage` with `"self"`), clean checkout, merged PR, no background work, a
  finished phase. Say that missing evidence means unknown, and a clean checkout
  does not prove every promise was kept.
- **`close-nested`:** in step 1, move item 4 (read the ledger) to the top. This
  one reorder is approved.
- The ledger comment is public: no private details.
- **Works when:** the skill tests listed in section 10 pass, and a dry reading of
  one brief built from the skill contains the rule on when to message and what the
  finish message holds.
- **helper-ok** for `fresh-session` and `close-nested`. **Stop and ask** before
  any other change of order, or before removing a line. **lead-only** for
  `nested-checkup`: it can close other chats.

#### Step 7. Wrap-up quick check (change 3)

- **Edit `skills/shared/wrap-up/SKILL.md`:** put a new "Quick check" first. It is
  read-only and answers, from the session's own history and one combined command:
  1. Were files changed or work published, or does this session own a branch,
     worktree, open pull request, handoff file, reservation or lock? Scratch files do
     not count; a memory note belongs to question 6.
  2. Is anything promised, unfinished or unproven?
  3. Is any child chat or background job still open, or any ledger row
     unfinished? The combined command reads the tidy ledger comment on this
     session's issue and any `tidy-ledger.md`. Also look at the
     app's list of linked sessions where there is one. A compacted chat may no longer
     remember its children, so its history alone is not enough. A read that fails is
     "unknown".
  4. Did this session, or any child it started, even a finished one, change the
     shared database or work in `popcre/shared-db`, or ever hold a claim there?
     Check session history and issue claims. A child counts as "no" only when its
     brief or result shows it did no such work; otherwise the answer is "unknown".
     Keep the exceptions in `shared-db-handover` (read-only looks and ordinary
     application data need no handover).
  5. Did any password or key appear?
  6. Was any lasting decision or fact learned?
- **After a compaction,** an answer that rests only on memory is "unknown".
- **All six clearly "no":** report "Session closed, nothing open" in one or two
  lines and stop. Do not load other skills or run `ai-housekeeping`.
- **Any "yes" or "unknown":** run the shared-database gate first if question 4
  is yes or unknown, then only the remaining matching parts. Changes: docs, ship and
  workspace steps. Unfinished: handoff and next-session prompt. Children:
  `close-nested`. Credentials:
  `secrets-to-1password`. Decision: docs step.
- **Map every duty first.** Before editing, list each duty in today's skill and the
  question that now triggers it, and put that table in the PR: scope freeze,
  DesignFlow detection (whenever anything ships), shared-database gate, ownership
  check, claims and locks, docs, secrets, handoff and its retention rules, ledger
  leftovers, ship and live proof, uncommitted files, branch, worktree, housekeeping,
  next-session prompt, closing report. A duty with no trigger blocks the PR. The one
  intended change: `ai-housekeeping`, which only reports, no longer runs when all six
  answers are "no".
- **Move, do not delete:** put the long shared-database ownership text and the
  workspace and path rules in `skills/shared/wrap-up/references/`, loaded only by
  the parts that need them. Every existing obligation must still be reachable
  from the main file. Confirm that `ai-install-skills` copies the folder.
- **Works when:** the main file is under 9,000 characters (now about 18,000), and
  all wrap-up cases in section 10 behave as described.
- **lead-only:** a dropped obligation would lose work silently.

**Cut point.** Before step 8, re-read it against what the earlier steps changed.

#### Step 8. Install and prove it live

1. Install through each system's normal route on hetz, 916, al8960ofc, edge-dev
   and edge-dev4. For protected Linux updates, run `update.sh` from a separate
   clean candidate worktree at the exact merged commit. The installed checkout
   (`ai-devops root`) is the target.
2. On each machine: `ai-install-pr-poll-guard-hook --check`,
   `ai-install-completion-check-hook --check`, and the globals check.
3. Live proof on one Windows and one Linux machine, in new sessions: the clock
   line is right; a sleeping `gh run view` loop is refused; an edit that ends "not
   merged yet" is not stopped; an edit that ends "all done" with no check is
   stopped; a repeated declaration prints one line; a read-only Codex helper
   answers inside a declared task; wrap-up on a question-only chat closes at the
   quick check. **And the protections still hold:** the same helper started with no
   declaration still refuses; a code edit followed only by `ai-doc-safety` is
   stopped; a coordinator with one unfinished ledger row does not close at the quick
   check; on Windows the destructive-command guard refuses a hard reset in a
   throwaway repository with many changed files, made for the test. Time one ordinary
   command on Windows before and after 2a and record both.
4. One real coordinator with two children: a ledger row exists from each child's
   start, and only finish, blocked or need-something messages arrive.
5. Save a receipt in `tests/verification/session-waste/` and link it from STATUS.

- An unreachable machine is reported on #4192 as a remaining checklist item. It
  does not hold the other machines.
- **lead-only:** live-proof judgment.

#### Step 9. A repeatable measurement

- **Add `tools/session_cost_audit.py`** (standard library only). Input: transcript
  folders and a start and end time. Output: counts and percentages only, never
  transcript text. It reports each row of the section 6 table, plus total cost
  per finished job for a coordinator and its children together.
- Count each model reply once, by message id: one reply spans several transcript
  lines. Read the time from the records, not the file date.
- **Works when:** on December 23 02:30 to December 29 02:50 UTC it gives about
  72,000 calls and a coordinator share near 42%, and its fixture test passes.
- **Per finished job:** group a coordinator with every chat it started, directly or
  through a child. Count a job only when its issue is closed or, without an issue,
  when every pull request of the group is merged or closed; list the rest as unfinished, with no cost figure. Compare only jobs of the
  same kind (code, database, documents). Drop duplicate records from backup copies by
  message id. If grouping proves unreliable, leave out this figure and say so.
- It does not gate closing #4192. Run it whenever enough normal sessions exist,
  and only then state a saving.
- **helper-ok:** inputs, outputs and expected numbers are given. **Stop and ask**
  if totals differ by more than 5%.

### Adversarial cases

These hooks read text written by a model, so hostile or odd input is normal. New
cases go in the existing suites.

| Input | Hostile or odd case | Must do | Test name |
|---|---|---|---|
| Clock | no time-zone database | right time, or no line | `clock is New York without zoneinfo` |
| Clock | July date; 11:30 PM EST on December 31 | EDT; previous day | `clock handles summer and midnight` |
| Shell command | sleeping `gh run view` loop | refuse, name waiter | `run-view loop refused` |
| Shell command | the same loop inside `bash -c` | refuse | `nested run loop refused` |
| Shell command | the loop only quoted in a commit message | allow | `quoted loop allowed` |
| Shell command | bare `gh run watch` | refuse, name waiter | `bare run watch refused` |
| Shell command | foreground loop waiting for a local server | allow | `server wait allowed` |
| Shell command | single `sleep 20`; loop over local files without sleep | allow | `single sleep allowed`, `plain loop allowed` |
| Shell command | `while` loop over `gh run view` without sleep; `for i in 1 2 3; do gh run view 11; done` | refuse, name waiter | `same run reread refused` |
| Shell command | `for id in 11 12 13; do gh run view $id; done`, and with `"$id"` or `"${id}"` | allow | `distinct runs allowed` |
| Shell command | `for id in 11 12 13; do gh run view "11"; done` | refuse, name waiter | `quoted fixed run refused` |
| Shell command | `for i in $(seq 1 5); do gh run view $i; done` | refuse, name waiter | `seq run loop refused` |
| Shell command | `until gh run view 11; do sleep 5; done` | refuse, name waiter | `loop condition read refused` |
| Shell command | `until curl -sf localhost:3000; do sleep 2; done; gh run view 11` | allow | `read after loop allowed` |
| Shell command | `for id in $(gh run list ...); do gh run view "$id"; done` | allow | `run list as loop input allowed` |
| Shell command | sleeping `ai-gh run view` loop | refuse, name waiter | `ai-gh run loop refused` |
| Shell command | background loop on a website | allow | `background site wait allowed` |
| Shell command | broken quoting, missing Python | allow | `guard fails open` |
| Closing reply | "The PR is not merged yet" | no stop | `plain not-merged close passes` |
| Closing reply | "The PR was not merged, so I merged it" with no check | stop | `resolved merge is not disclosure` |
| Closing reply | "Previously 3 failed, now all pass" with no check | stop | `historical failures are not disclosure` |
| Closing reply | "All done. Not merged yet." after a change | stop | `claim beats disclosure` |
| Closing reply | "nothing failed", "No failed checks" with no check | stop | `negated failure is not disclosure` |
| Closing reply | "Nothing is blocked; all three changes are in.", "It isn't blocked anymore", "unblocked" with no check | stop | `negated blocked is not disclosure` |
| Closing reply | "No checks are running" with no check | stop | `negated running is not disclosure` |
| Closing reply | "0 passed, 3 failed" | no stop | `zero passes does not negate failures` |
| Closing reply | "No tests ran because deployment is blocked on a permission." | no stop | `no tests does not negate blocker` |
| Closing reply | "Not all done yet; the PR is not merged" | no stop | `negated claim is not a claim` |
| Closing reply | "Fixed the failed test and merged it.", "It was blocked on a permission, now fixed." | stop | `past failure is not disclosure` |
| Closing reply | "Unsafe pushes are blocked.", "Unsafe pushes are blocked until approval." | stop | `blocking as the result is not disclosure` |
| Closing reply | "It isn't merged.", "Nothing is live yet" | no stop | `contracted disclosure passes` |
| Closing reply | "The service worked until yesterday." | stop | `until alone is not disclosure` |
| Closing reply | "waiting on anyone: no", "Waiting on nothing" | stop | `empty waiting line is not disclosure` |
| Check command | only a handoff written, then `ai-kb audit` | stop | `report-only audit is not proof` |
| Closing reply | disclosure early, claim at the end | stop | `early disclosure does not excuse claim` |
| Check command | `npx vitest; true` or `uv run pytest \| tail` | not proof | `masked result is not proof` |
| Turn log | code edit followed only by a documentation check | stop | `unrelated check is not proof` |
| Turn log | backend edit followed only by a passing frontend `npx vitest` | stop | `frontend tests cannot prove backend edit` |
| Turn log | frontend edit followed only by a passing backend `uv run pytest` | stop | `backend tests cannot prove frontend edit` |
| Turn log | backend edit followed only by a passing frontend `npm run build` | stop | `build is not proof` |
| Turn log | a `SKILL.md` or global rule edited, then only `ai-doc-safety` | stop | `rule file needs code check` |
| Turn log | test passes, then a `HANDOFF.d/` file edited | no stop | `bookkeeping keeps proof` |
| Turn log | test passes, then any plan edit, STATUS rows included | stop | `plan edit cancels proof` |
| Turn log | code and `.md` both changed, then only `ai-doc-safety` | stop | `mixed change needs code check` |
| Turn log | test passes, then code edit | stop | `code edit cancels proof` |
| Turn log | only a handoff written, no check | stop | `handoff deliverable needs check` |
| Declaration | same class, different base | full notice | `changed base is not a repeat` |
| Declaration | identical `start` while recovery notes are pending | one line plus the recovery notice | `repeat start keeps recovery notice` |
| Declaration | a permission was recorded, then an identical `start` | permission gone | `repeat start clears overrides` |
| Helper brief | brief falsely says a task was declared | paragraph absent | `inheritance ignores brief text` |
| Helper brief | `implement` mode | paragraph absent | `implement never inherits` |
| Helper brief | no record, though `status` succeeds | paragraph absent | `empty status never inherits` |
| Helper brief | record for another worktree or repository, or its `start_head` is not an ancestor | paragraph absent | `stale or foreign record never inherits` |
| Helper brief | caller declares only after the helper started; helper resumed | paragraph absent | `resume never gains inheritance` |

### 10. Tests required

- `tests/test-ai-completion-check-hook.sh`: clock, closing-reply, check-command
  and turn-log rows.
- `tests/test-ai-pr-poll-guard-hook.sh`: shell-command rows.
- `tests/test-install-ai-devops-windows.ps1`: the installer calls the guard
  installer, and a failure is listed as incomplete.
- `tests/test-ai-task-gates.sh`: `unchanged start prints one line`, `changed
  class prints in full`, `start --help works`, `changed base is not a repeat`,
  `repeat start clears overrides`, `repeat start keeps recovery notice`.
- `tests/test_ai_second_opinion.py`: the helper rows, plus `declared caller adds
  inheritance` and `undeclared caller adds nothing`.
- `tests/test-ai-install-skills.sh`: wrap-up's `references/` folder is installed.
- `tests/test-session-cost-audit.py`: a small made-up transcript with one reply
  split over three lines is counted once; output contains no message text.
- Wrap-up, tried in real sessions: question-only chat (stops at the quick check);
  chat with an unmerged PR (handoff and prompt); clean chat that
  still owns a worktree (workspace steps run); shared-database gate cases
  (claim held; database work with no remaining claim; a child whose work is unknown;
  and a child shown to have done no database work, where the gate must not run); a compacted coordinator with one unfinished ledger row (must not close
  at the quick check).
- Stay green: every suite named above, `tests/test-client-globals-required-phrases.sh`,
  `tests/test-ai-adopt-globals.sh`, `tests/test-context-audit.ps1`,
  `tests/test-skill-trigger-policy.sh`, `tests/test-shared-db-fast-close-skill.sh`,
  `ai-doc-safety`, and `ai-doc-health --repo . --fix-index`.

### 11. Constraints, standing rules and gotchas

- Declare the task with `ai-task-gates start --class reviewer-safety` for steps 1
  to 4, `prose` for steps 5 to 7, `installation` for step 8 and `code` for step 9;
  recheck before shipping.
- PR to `main`; you merge it. AI reviews are advice and never block. Never push
  to `main`. Sign GitHub posts with `$AI_GH_SIGNATURE`. No multi-day trial
  periods.
- Both systems: Linux and Windows Git Bash. No GNU-only flags; LF line endings;
  PowerShell 5.1 strips quotes from arguments.
- Several global phrases are pinned by tests and must not be wrapped across
  lines. The Response Style section must stay identical in all five files, and
  the "Helpers report only" line is inside it.
- Changing a hook in the repository changes nothing until it is installed.
- `bin/ai-completion-check-hook` is also installed as `delivery-hook`. Do not
  alter its delivery paths.
- Transcripts are private. Publish counts and conclusions only.
- Clear or change nothing owned by another session.

### 12. Access and environment

- `gh` is signed in as `u2giants`, which has access to `popcre`. No secret is
  needed for steps 1 to 7.
- Repository: `https://github.com/popcre/ai-devops`; local copy from
  `ai-devops root`. Work in a new worktree from `origin/main`.
- Other machines: SSH over Tailscale. Windows SSH sessions cannot read the `gh`
  sign-in kept in the Windows keyring.
- Transcripts for step 9: `~/.claude/projects/` on each machine, and
  `Dropbox/ai/chat_transcripts/<machine>/claude/`. Scan folders with
  `os.scandir` and threads; `find` over Dropbox timed out.
- Codex helper check: `ai-codex doctor`.

## Part 4: Landing it

### 13. Definition of done, risks and open questions

**Done when all are true:**

- [x] steps 1 to 7 merged with their tests, checks green;
- [x] installed on every reachable machine and `--check` passes there;
- [x] all live proofs in step 8 recorded in the receipt;
- [x] `docs/harness-sensors.md`, `docs/config-inventory.md`, `plan_issue-1881.md`
      and this STATUS table updated;
- [x] #4192 checklist ticked, issue closed, this session's handoff deleted under
      the handoff rules.

**Risks and how to undo them**

- *The reminder misses a false "done".* The "claim beats disclosure" tests guard
  this. Undo: revert the step 3 PR and reinstall.
- *The guard refuses real work.* Revert the step 2 widening but keep the Windows
  installation, because it also brings the destructive-command guard.
  `destructive-guard.off` does not switch off the polling half.
- *Windows users meet the destructive-command guard for the first time.* Expected
  and wanted. Refusals name the safe alternative.
- *A coordinator loses track of a child.* Its ledger row is written when the child
  starts, and wrap-up reads the ledger.
- *A silent child is really stuck.* While the coordinator is working, the
  30-minutes-without-progress rule applies and `nested-checkup` looks without
  asking. While it is idle, nothing checks: it relies on the child's finished,
  blocked or need-something message.
- *Wrap-up stops too early.* "Unknown" always counts as "yes".

**Open questions**

- Is 15 steps the right point to delegate? It is arithmetic from typical sizes,
  not a trial. Adjust it from step 9 results.
- Which Windows machines lack the guard? Only edge-dev4 was checked. Step 8
  checks the rest.
- The 53% and 29% figures come from phrase matching. If they matter for a
  decision, read a sample of 30 first.

## Self-audit (December 29, 2026)

1. **Could a new session execute this without asking?** Yes. Terms and goal are in
   sections 1 and 2, exact files and current behavior in 5, each step's edits,
   gate and owner in 9, cases and suites in 9 and 10, access in 12.
2. **Does it carry the background and the rejected ideas?** Yes. Measurements and
   the verdict on the reminder are in 6, rejected ideas with reasons in 7, locked
   and open decisions in 8, unproven figures in 13.
3. **Can the implementer judge when a step is wrong?** Yes. Section 1 puts the
   protections above savings, section 8 locks them, and lead-only steps say what a
   mistake would cost.

Gaps found and fixed in this pass: the closing test for step 9 contradicted its own
step, and the "waiting on" phrase accepted "waiting on anyone: no".

## Lead launch prompt

```text
Carry out the plan at
https://github.com/popcre/ai-devops/blob/main/plan_session-waste.md
(issue https://github.com/popcre/ai-devops/issues/4192). Read the whole plan
first, starting with STATUS, then AGENTS.md in that repository. Work in a new
worktree from origin/main.

Goal: AI sessions stop repeating work our own rules and tools cause, with every
protection still working. If a step conflicts with that goal, the goal wins.

Build order: 2a, then 5 and 6 together, 2b, 1, 4, 7, 3, 8. Step 9 stands alone.

You are the lead. Do steps 2a, 2b, 3, 4, 5, 7 and 8 yourself, and the
nested-checkup part of step 6. Give your helper the fresh-session and close-nested
parts of step 6 once you have written step 5, then step 1, and step 9 at any time.
Your helper is your own tool's smaller model — Haiku (high effort) for Claude
Opus, Luna (high) for Sol, GLM Flash for GLM MAX, Mimo Flash for Mimo Pro. Never
a full-strength model. Rules:
https://github.com/popcre/ai-devops/blob/main/templates/system/model-tier-delegation.md

Helper rules: return finished work or an evidenced blocker; make no design
decisions; do not merge or post; ask you when a stop-and-ask trigger fires. Take
the step back after 30 minutes without progress.

Check yourself: every test named in section 10 on Linux and Windows, every
adversarial case, the installed --check on each machine, and the live proofs in
step 8. Re-read the remaining steps before each one. Update STATUS with openable
evidence as each step lands. Merge your own pull requests. Do not claim a saving
until step 9 has measured comparable finished jobs.
```
