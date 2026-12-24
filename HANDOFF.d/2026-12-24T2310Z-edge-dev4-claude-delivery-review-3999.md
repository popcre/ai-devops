---
issue: 3999
status: OPEN
owner: claude/handoff-3999-db2011
---

# HANDOFF — delivery check, last review findings (2026-12-24T23:10Z, edge-dev4/claude)

## 0. ⚠️ BUSINESS DECISIONS ONLY THE OWNER CAN MAKE

None.

Already settled, do not ask again: ordinary questions to a shared group named `<Name>+Claude+Albert`
need no delivery check; code-change requests and files staff act on still do (owner ruling 2026-12-23).

## 1. What this application is

`popcre/ai-devops` holds the shared AI tooling for POP Creations. Its delivery check stops an AI chat
from giving staff an unchecked merchandise request or import file. Two parts matter here:

- The [completion hook](https://github.com/popcre/ai-devops/blob/main/bin/ai-completion-check-hook)
  runs when a chat ends a turn. It is Bash and `jq`, and can withhold the last reply.
- [`turn_files.py`](https://github.com/popcre/ai-devops/blob/main/tools/repo_knowledge/turn_files.py)
  works out which files the turn made.

It runs on Windows and Ubuntu work computers. There is no website.

## 2. What we set out to do this session, and why

Under [#3625](https://github.com/popcre/ai-devops/issues/3625): stop unchecked requests and files,
without withholding plain status replies. The last pull request,
[#3998](https://github.com/popcre/ai-devops/pull/3998), closed the findings in
[#3980](https://github.com/popcre/ai-devops/issues/3980). Its own review then opened
[#3999](https://github.com/popcre/ai-devops/issues/3999), which is what remains.

## 3. Current state — what is true right now

- Done: [#3996](https://github.com/popcre/ai-devops/pull/3996) and #3998 are merged. The coordinator
  reports #3998 merged as `4c3fb4a7` and installed; this session did not check the installation.
- Suites for #3998, no failures: 269 repository knowledge tests on both systems (2 skipped on Ubuntu),
  322 completion hook checks on Windows and 321 on Ubuntu, 68 knowledge hook checks on both.
- Not done: #3999. Nothing has been changed for it here.
- The automatic fixer pushed
  [`169d0d1b`](https://github.com/popcre/ai-devops/commit/169d0d1b) to
  [`review-fix/3999`](https://github.com/popcre/ai-devops/tree/review-fix/3999) but could not open a
  pull request. The commit applies to `main` without a conflict. Its suites have not been run here.

The four findings, checked on December 24, 2026 against `main` and that commit:

| Finding | On `main` | With `169d0d1b` |
|---|---|---|
| Blocking: a marked answer naming `buyer-import.tsv` or `ColdLion-import.xlsm` passes | Not run; the pattern lists only xlsx, csv and json | Pattern widened, tests added |
| Blocking: "Before lunch I emailed the buyer." passes | Reproduced | Held |
| Note: "I checked whether the rows were submitted." is held | Reproduced | Still held |
| Note: after `grep 2>/dev/null`, the search words are read as file names | Reproduced | Unchanged |

## 4. Everything we tried that did NOT work

- Holding every "was posted" or "is sent" (the first wording, from
  [#3990](https://github.com/popcre/ai-devops/pull/3990)) stopped 70 more of 3,374 real replies, all
  plain status. So the rule names what was sent: a buyer, rows, codes, a list.
- `169d0d1b` fixes the "Before lunch" gap by dropping `before` from the words that cancel a claim. That
  adds a false stop: "Before the rows are submitted, the check must pass." and "I'll show you the list
  before the rows are submitted." pass on `main` and are held with the commit. Do not take it as it is.

## 5. Root causes and key findings

- `hands_over` in the hook removes everything from a cancelling word to the next comma or full stop.
  With no comma after "Before lunch", the real claim is removed too.
- `file_required` in the hook has its own short list of file types, narrower than the import types the
  rest of the check knows.
- `INSIDE` in `turn_files.py` stops at the first `>`, so an early `2>/dev/null` ends the match.
- Results and method: [record](https://github.com/popcre/ai-devops/blob/main/docs/bake-offs/2026-12-23-receiving-side.md).

## 6. Exact next steps

1. Branch from `main` and cherry-pick `169d0d1b`. You'll know it worked when `git status` is clean and
   the diff touches only the hook and its test file.
2. Put `before` back as a cancelling word, but only when it is followed by the thing sent, as in "before
   the rows are submitted". Add both sentences from section 4 to the passing list in the
   [test file](https://github.com/popcre/ai-devops/blob/main/tests/test-ai-completion-check-hook.sh).
   You'll know it worked when both pass and "Before lunch I emailed the buyer." is held.
3. Leave the two Notes unless a sealed case fails on them: the coordinator froze this code for the final
   sealed run and wants later Notes only recorded. You'll know it worked when a follow-up issue lists them.
4. Run the completion hook, knowledge hook and `tools/repo_knowledge/tests` suites on Windows and Ubuntu,
   then open one pull request that fixes #3999. You'll know it worked when all pass on both.
5. When that lands, delete the `review-fix/3999` branch and this file. You'll know it worked when #3999 is
   closed and neither exists.

## 7. Constraints and gotchas in force

- The repository is public: no chat text, customer rows, trial prompts or answers.
- Never weaken a protection. A valid file or plain status reply must still pass.
- Do not open the sealed trial cases or their session. Scans of local chats must skip ai-devops folders.
- On Windows the completion hook suite can take 20 minutes or much longer on a busy disk. Run it in the
  background, and do not switch branches in that checkout while it runs.
- On Ubuntu set `ITEM_MASTER_ROOT` to a `designflow-item-master` checkout, or 15 hook checks are skipped.
- Replaying an old turn needs later file changes ignored. Dropbox moves change times, which adds false holds.

## 8. Access and environment

- GitHub through `bin/ai-gh` as `u2giants`. No other credential is needed for this work.
- The live Teams group lookup uses the credential the installer already stores on Windows. Nothing here
  needs it.

## 9. Open questions and risks

- Known limit, left on purpose: a reply such as "The file you sent is fine" is still held when the turn
  read workbooks and made an import-shaped file. It cannot be told from handing over a corrected file.
  "I submitted it" passes, because it does not say what was sent.
- Known limit: the shared Teams group lookup works only in Claude on Windows. Elsewhere such a question is
  still withheld. A look at the Linux launcher written by
  [`setup-secrets.sh`](https://github.com/popcre/ai-devops/blob/main/bin/setup-secrets.sh) suggested it
  also refuses the Teams credential reference. That was not confirmed and has no issue.
- Risk: until #3999 is fixed, a marked answer to another AI agent can name a `.tsv` or `.xlsm` import
  file without the file being checked.
