---
issue: 4015
status: OPEN
owner: claude/handoff-4015-delivery-notes
---

# Delivery check: what is left after #4010

Written December 25, 2026, 10:35 AM EST by Claude chat "ai-devops issue 4010" (c0be4564) on edge-dev4.
Code links are pinned to the `main` commit this was checked against.

## 0. BUSINESS DECISIONS ONLY THE OWNER CAN MAKE

None — nothing in this workstream needs the owner.

Already settled, do not re-ask: reviews are advice only (October 29, 2026); fix only Blocking findings and put
Notes in a follow-up issue (December 7, 2026).

## 1. What this application is

[`popcre/ai-devops`](https://github.com/popcre/ai-devops) holds the shared tools, instructions and checks for the
AI coding agents POP Creations uses (Claude, Codex, GLM and others) on six computers: hetz (Ubuntu), and edge-dev,
edge-dev4, 4837, 916 and t16 (Windows).

The **delivery check** is a script the AI client runs at the end of each turn:
[`bin/ai-completion-check-hook`](https://github.com/popcre/ai-devops/blob/ec3e024c7f4fc3b9a76b16a323a9a30fe21307a9/bin/ai-completion-check-hook). It stops an agent from handing over an
unchecked merchandise file or request, for example a ColdLion import (ColdLion is POP's merchandise system). A
stopped reply is "held": the agent must replace it with a fixed correction sentence. The script uses
[`turn_files.py`](https://github.com/popcre/ai-devops/blob/ec3e024c7f4fc3b9a76b16a323a9a30fe21307a9/tools/repo_knowledge/turn_files.py) to decide whether a file named in a reply was made,
changed or left alone in that turn.

A **marked** answer is one that goes to another agent, not a person. Wrappers such as `ai-codex` set
`AI_DEVOPS_ANSWER_FOR_AGENT` to say so.

Codex on each computer runs a **protected copy** of the script, `delivery-hook`, that only an administrator can
replace. See "Startup hook" in [repository-knowledge.md](https://github.com/popcre/ai-devops/blob/ec3e024c7f4fc3b9a76b16a323a9a30fe21307a9/docs/repository-knowledge.md).

## 2. What we set out to do, and why

[#4010](https://github.com/popcre/ai-devops/issues/4010): Codex's read-only second opinions were held when they
named an import file, so agents lost useful answers. The goal was to deliver those whole while still holding every
reply that made or changed an import.

## 3. Current state

Done and merged:

- [#4010](https://github.com/popcre/ai-devops/issues/4010) and
  [#3999](https://github.com/popcre/ai-devops/issues/3999) are closed. The fix is
  [#4018](https://github.com/popcre/ai-devops/pull/4018) plus
  [#4016](https://github.com/popcre/ai-devops/pull/4016), merged as
  [`c1d1f8df`](https://github.com/popcre/ai-devops/commit/c1d1f8dfe4f194d25f8176a20446039d35dde6d3).
- **Checked by this chat on edge-dev4:** the protected copy equals the released script (SHA-256 `365857AF…`), and
  one live `ai-codex` question about a made-up import file came back whole, with the file unchanged.
- **Reported by the Antigravity chat "Task 1 Delivery Check Fixer", not checked by this chat:** the same version on
  the other five computers, and live proofs on edge-dev and hetz. Its report is on
  [#4010](https://github.com/popcre/ai-devops/issues/4010).
- Tests: no check failed on #4016's final version on GitHub, Windows and Ubuntu included. The hook suite also
  passed on hetz (349 passed, 0 failed). On edge-dev4 the whole suite passed on the version before the last fix;
  on the final version only part of it was rerun there before a time limit, with no failures.
- [#4017](https://github.com/popcre/ai-devops/issues/4017), the review finding on #4016: both Blocking points are
  fixed on `main` and its Note moved to #4015. It is closed together with this handoff.

Not started: the three notes on [#4015](https://github.com/popcre/ai-devops/issues/4015), and the two observations
in section 6, steps 4 and 5. No code is half-done. Only this file is new; it lands through its own pull request.

## 4. What we tried that did NOT work

- **Fixing only the naming rule (#4018 alone).** It looked like the cause. Replaying the real held turn showed the
  reply was still held, because the rule about names had not fired.
- **Judging a reader by what its input field is called.** A connector can save a file under `path` or `filename`,
  so it was wrongly treated as a reader (#4017). The list is now of tool names, and any other tool counts as able
  to write.
- **The automatic fix for #4017, [#4027](https://github.com/popcre/ai-devops/pull/4027).** It was closed because
  #4016 had moved on. The fixer was sent again at 1:43 AM EST on December 25; no pull request from it was found at
  10:33 AM EST.
- **Running the whole Windows hook suite in one go.** It exceeded the ten-minute command limit. Also, do not edit
  the script while its suite runs on Windows; the open file blocks the edit.
- **Installing right after the merge.** `ai-fleet-sync` refuses a commit until its Linux tests have finished.

## 5. Root causes and key findings

- On Windows, opening a file changes its last access time. The search must read that as "may have been copied
  over", so a file that was only read stays unsettled and the reply is held.
- Text an agent reads can name files that are not there. Those also leave the turn unsettled.
- Codex records each turn's rights. `could_not_write` in
  [the script](https://github.com/popcre/ai-devops/blob/ec3e024c7f4fc3b9a76b16a323a9a30fe21307a9/bin/ai-completion-check-hook) accepts a marked turn only when every record for that turn says
  read-only sandbox and never ask for approval. Such a turn cannot have made a file.
- **Known limit, accepted:** other clients leave no such record. On Windows, once such a client has run a program, a
  file it opened stays unsettled and the marked answer is still held. This is recorded in the
  [receiving-side record](https://github.com/popcre/ai-devops/blob/ec3e024c7f4fc3b9a76b16a323a9a30fe21307a9/docs/bake-offs/2026-12-23-receiving-side.md) under "Read-only second opinions".

## 6. Exact next steps

Steps 1 to 3 are the notes on [#4015](https://github.com/popcre/ai-devops/issues/4015). Before each fix, add a failing
case to [the hook suite](https://github.com/popcre/ai-devops/blob/ec3e024c7f4fc3b9a76b16a323a9a30fe21307a9/tests/test-ai-completion-check-hook.sh) or
[`test_turn_files.py`](https://github.com/popcre/ai-devops/blob/ec3e024c7f4fc3b9a76b16a323a9a30fe21307a9/tools/repo_knowledge/tests/test_turn_files.py).

1. **A leading underscore is dropped. Do this first: it can let a file through.** `only_existing` in
   [`turn_files.py`](https://github.com/popcre/ai-devops/blob/ec3e024c7f4fc3b9a76b16a323a9a30fe21307a9/tools/repo_knowledge/turn_files.py#L387) runs `name.strip("*_[]()")`, so an unchanged
   `buyer-import.csv` can settle `_buyer-import.csv`. You'll know it worked when a changed `_buyer-import.csv`
   beside an unchanged `buyer-import.csv` is held.
2. **A question about sending is held.** `hands_over` in [the script](https://github.com/popcre/ai-devops/blob/ec3e024c7f4fc3b9a76b16a323a9a30fe21307a9/bin/ai-completion-check-hook) treats
   "I checked whether the rows were submitted." as a delivery. Do not count a claim that follows "whether". You'll
   know it worked when that sentence passes and both "The rows were submitted." and "Before the buyer replied I
   submitted the rows." are still held.
3. **A redirect ends the search too early.** `INSIDE` in
   [`turn_files.py`](https://github.com/popcre/ai-devops/blob/ec3e024c7f4fc3b9a76b16a323a9a30fe21307a9/tools/repo_knowledge/turn_files.py#L58) stops at the first `>`, so
   `grep 2>/dev/null 'missing.csv' notes.txt` reads the search text as a file name. You'll know it worked when that
   command names no missing file, and a command that writes with `> buyer-import.csv` is still noticed.
4. **Look at one held reply to a person.** At about 8:58 AM EST on December 25 this chat's own closing reply was
   held. Its turn had made a synthetic `ColdLion-import.csv` for the live proof, and the reply spoke of an import
   file. The check probably worked as designed, but the cause was not tested. Replay a similar reply with and
   without the made file. You'll know it is settled when #4015 says "as designed" or has a failing test.
5. **Look at the credentials step of the installer on edge-dev4.** The Antigravity chat reported that
   `ai-fleet-sync`'s ten-minute idle timer fired there during the optional `ai-gh-ssh-credentials` step, which took
   about 17 minutes on edge-dev. No issue was found for it. At the next release run
   [`bin/ai-fleet-sync`](https://github.com/popcre/ai-devops/blob/ec3e024c7f4fc3b9a76b16a323a9a30fe21307a9/bin/ai-fleet-sync) with `--hosts edge-dev4`. You'll know it worked when that computer's
   line reports success; if the timer fires again, open an issue with the output.
6. **Release, if the script changed.** Merge, wait for the Linux tests, run `ai-fleet-sync`, then have the protected
   Codex copy replaced on all six computers, because fleet sync does not do that. You'll know it worked when all six
   copies have the released script's SHA-256 and one live `ai-codex` question about a made-up import file comes back
   whole.
7. Close #4015 and delete this file in the same change. You'll know it worked when the issue is closed and the file
   is gone from `main`.

## 7. Constraints and gotchas

- This repository is public. Put no chat text, customer rows, secrets or real held answers in it. Use made-up rows.
- Never weaken the check: a turn that made, changed or could not settle an import must still be held.
- Never edit an installed checkout. Use a worktree, a branch and a pull request through the merge queue.
- **Replacing the protected copy needs its own permission.** The app's permission check refused it twice for this
  chat. The owner then allowed one exact command, for edge-dev4 only. That does not cover another computer, another
  command or another chat. If it is refused, report it as blocked and do not go around it.
- When the copy is replaced, keep a backup beside it as earlier releases did (`delivery-hook.before-<PR number>`).
- Split the hook suite on Windows into parts that run together, without overloading the computer.

## 8. Access and environment

- GitHub: the `gh` command line is signed in as `u2giants`. Sign posts with `$AI_GH_SIGNATURE`.
- hetz is reached over SSH as user `ai`; the Windows computers by their short names.
- No secret was used or created. Credentials live in the 1Password vault `vibe_coding`.
- The branch of #4016, `claude/clever-jemison-a811bf`, is merged and no longer needed.

## 9. Open questions and risks

- Is step 4 a fault or the design? Unproven.
- The other five protected copies were not checked independently. Step 6 covers them at the next release.
- The read-only rule relies on Codex's own record format. If Codex renames those fields, answers are held again.
  That failure is safe, and the live question in step 6 would show it.
- Decision, December 24, 2026: the read-only rule covers Codex only, because only Codex was found to leave that record.
- This chat did no shared database work, started no helper sessions and holds no claims.
