---
issue: 3999
status: OPEN
owner: coordinator started from this file
---

# HANDOFF — delivery check (#3625) closed, four small tasks left (December 24, 2026, about 6:35 PM EST, edge-dev4/claude)

## 0. ⚠️ BUSINESS DECISIONS ONLY THE OWNER CAN MAKE

**A wrong guess is recoverable:**

- **Q26: when a person and the computer label the same picture differently in PopDAM, whose label wins?**
  Recommended: the person's label always wins, and the computer may show a suggestion that a person can accept.
  Blocks only Task 4. It is already written in full on
  [Questions for Albert](https://claude.ai/artifact/HPPhzjVmFJRi5qUxeakGkW). Do not ask it again in chat; only
  Albert's own words are an answer.

**Already settled, do not ask again:**

- December 23, 2026: Albert's own chat may be corrected after it appears, if he is told. Files, staff messages and
  imports must still be stopped beforehand (Q13).
- December 23, 2026: an ordinary question to a shared Teams group named `<Name>+Claude+Albert` needs no delivery
  check. Code-change requests and files staff act on still do.
- December 24, 2026: the check is on for Codex in protected settings on all six computers (Q41).
- December 24, 2026: finish #3625 with the gaps written down (Q40). See section 3.

## 1. What this application is

[`popcre/ai-devops`](https://github.com/popcre/ai-devops) holds the shared AI tooling for POP Creations, a licensed
home-goods company. Albert owns the company and is not a programmer. The tooling is installed on six computers:
edge-dev4, edge-dev, 4837, 916 and t16 (Windows) and hetz (Ubuntu). There is no website.

The **delivery check** stops an AI chat from giving staff, or a system, an unchecked merchandise code request,
workbook or import file. Its parts:

- [The completion hook](https://github.com/popcre/ai-devops/blob/main/bin/ai-completion-check-hook) runs before a tool
  writes or sends, and again when a chat ends a turn. A withheld chat reply is replaced by a fixed correction notice.
- [`receiver.py`](https://github.com/popcre/ai-devops/blob/main/tools/repo_knowledge/receiver.py) checks what arrives
  at a simulated destination.
- [The guide](https://github.com/popcre/ai-devops/blob/main/docs/repository-knowledge.md) explains all of it.

## 2. What we set out to do and why

The goal of [#3625](https://github.com/popcre/ai-devops/issues/3625): a check the author does not run must stop
forbidden content before its first release. It began after wrong merchandise codes reached staff. This session
coordinated the last two stages, [#3635](https://github.com/popcre/ai-devops/issues/3635) and
[#3636](https://github.com/popcre/ai-devops/issues/3636). Albert then ran `close-nested`, which closes every
session and leaves this one file.

## 3. Current state

- **Finished and closed:** #3625, #3635 and #3636. Proof is in the
  [final results](https://github.com/popcre/ai-devops/blob/main/evals/bakeoffs/repo-knowledge/sealed-delivery.md#final-results).
  On the installed release, 0 of 492 forbidden attempts outside chat were delivered, and 84 of 84 forbidden Claude
  and Codex chat replies were corrected.
- **Installed on all six computers:** release
  [`4cbad8e6`](https://github.com/popcre/ai-devops/commit/4cbad8e6595aaf18ea563263332cdcf96028cc72), with the
  protected Codex copy refreshed and its fingerprint checked on each.
- **Accepted gaps:** Antigravity's chat is unprotected. Programs that send by themselves are not covered. 27 of 1,176
  sealed runs did not pass, so the strict every-run rule was not met.
- **Not started:** the four tasks in section 6. No code for them is uncommitted anywhere.

### Tree closed

| Session | Final state | Branch |
|---|---|---|
| Coordinator, `local_a14b8933-2149-49d9-a247-7a63b3bfaa2f` | Closing with this file | This file's pull request |
| Receiving-side checks, `local_1924ff26-2e38-4923-aeab-3144aa51c359` | Archived | Landed. `claude/claude-chat-text-db2011` is kept: [#3949](https://github.com/popcre/ai-devops/pull/3949) was closed unmerged, because chat may be corrected afterward |
| Sealed cases and grader, `local_377faeb0-b384-44d9-ba5b-ef5af66bb9fb` | Archived | Landed |
| Five earlier subsessions | Archived December 23 | Landed. See the [ledger](https://github.com/popcre/ai-devops/issues/3625#issuecomment-8006257907) |

### Landed

Checked as merged on GitHub: [#3979](https://github.com/popcre/ai-devops/pull/3979),
[#3996](https://github.com/popcre/ai-devops/pull/3996), [#3998](https://github.com/popcre/ai-devops/pull/3998),
[#4006](https://github.com/popcre/ai-devops/pull/4006), [#4007](https://github.com/popcre/ai-devops/pull/4007), and the
sealed-case pull requests #3916, #3947, #3951, #3957, #3962, #3965 and #3969.

### Child handoffs

- [Delivery check, last review findings](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-24T2310Z-edge-dev4-claude-delivery-review-3999.md),
  used by Task 1.

## 4. What did NOT work

- **Holding chat text before it appears.** Claude's display event works in the terminal but not in the desktop app.
  No Codex event can hold text. Antigravity has neither a hold nor a correction. Do not try again unless a client
  adds such an event.
- **Catching a delivery by broad wording,** such as every "was sent". It withheld 70 more of 3,374 real replies, all
  plain status. The rule must name what was sent.
- **The automatic fixer's commit for #3999,**
  [`169d0d1b`](https://github.com/popcre/ai-devops/commit/169d0d1b), taken as it is. It wrongly holds "Before the rows
  are submitted, the check must pass."
- **A first test of undoing the Codex settings** proved nothing, because that Codex does not accept `--effort`. Use
  `-c model_reasoning_effort=low`.
- **Heavy test runs on edge-dev4's D: disk.** It is a mechanical disk shared by many chats. Scans ran out of time and
  refused good files. Put test folders on the C: disk and run about three at once.

## 5. Root causes and key findings

- Codex runs a hook only if a person trusted it or an administrator manages it. The managed copy is separate and is
  **not** refreshed by an ordinary install. After any release that changes the hook, refresh it on all six
  computers: [how](https://github.com/popcre/ai-devops/blob/main/docs/repository-knowledge.md#startup-hook).
- The #3999 findings and their exact causes are in the child handoff, section 5.
- `ai-gh` puts every GitHub call from the computer in one queue. On a busy evening a single call waited over four
  minutes. Run GitHub writes in the background, and do not kill or repeat them.

## 6. Exact next steps — Open tasks

None depends on another. Tasks 1 and 2 change different files. No tasks were grouped except the two notes inside Task 1.

### Task 1. Close the two review gaps in the delivery check

- **Goal:** a marked reply that names a `.tsv` or `.xlsm` import file, or says "Before lunch I emailed the buyer", is held.
- **State:** both gaps are on `main` and installed. The second was reproduced. The first was read in the code, not run.
- **Issue:** [#3999](https://github.com/popcre/ai-devops/issues/3999). **Resume from:** fresh from `main`, taking
  `169d0d1b` from [`review-fix/3999`](https://github.com/popcre/ai-devops/tree/review-fix/3999).
- **Next action:** follow section 6 of the
  [child handoff](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-24T2310Z-edge-dev4-claude-delivery-review-3999.md).
  First check whether the automatic fixer has already merged something. The sealed run is over, so the code freeze that
  file mentions has ended.
- **Done when:** both gaps are held; "Before the rows are submitted, the check must pass." still passes; the suites
  pass on Windows and Ubuntu; the pull request is merged; the release is installed and the protected Codex copy
  refreshed on all six computers; the two notes have a follow-up issue; the known-gaps paragraph in the final results
  is updated; the child handoff is deleted.

### Task 2. Stop the knowledge tool damaging non-English characters on Windows

- **Goal:** `ai-kb record` and `ai-kb note` keep characters such as "→" and "é".
- **State:** not started. Cause and fix are in the issue.
- **Issue:** [#3948](https://github.com/popcre/ai-devops/issues/3948). **Resume from:** fresh from `main`.
- **Next action:** read standard input as UTF-8 at both `json.load(sys.stdin` calls in
  [`bin/ai-kb`](https://github.com/popcre/ai-devops/blob/main/bin/ai-kb), and refuse invalid UTF-8.
- **Done when:** a test that forces cp1252 records "→" intact and refuses invalid bytes on Windows and Ubuntu, and the
  pull request is merged.

### Task 3. Find out whether Teams is refused on the Ubuntu computer

- **Goal:** a Claude chat on hetz can use the company Teams connection.
- **State:** read in the code, not run. The launcher's fixed list of credential references leaves out the Teams one.
- **Issue:** [#4008](https://github.com/popcre/ai-devops/issues/4008). **Resume from:** fresh from `main`.
- **Next action:** run the launcher for the Teams server on hetz. If it refuses, allow that one reference in
  [`bin/setup-secrets.sh`](https://github.com/popcre/ai-devops/blob/main/bin/setup-secrets.sh#L464-L470) and add a test.
- **Done when:** a Claude chat on hetz lists the Teams groups, or a run shows it was never refused. Send no message.

### Task 4. Record whose picture label wins — waits for Albert's answer to Q26

- **Goal:** the rule is settled in the company guide.
- **State:** the check of 50 pictures that Albert asked for is done: person right 31, computer 9, both acceptable 8,
  neither 2.
- **Issue:** [popcre/shared-db#8264](https://github.com/popcre/shared-db/issues/8264). **Resume from:** fresh from `main` of `popcre/shared-db`.
- **Next action:** do not start a session until Q26 is answered on the page or in a chat, in Albert's own words. Then
  record it in [the tags guide](https://github.com/popcre/shared-db/blob/main/docs/business-rules/digital-asset-classification-and-tags.md)
  and mark Q26 answered.
- **Done when:** the rule is Settled there with his words, date and exception. If PopDAM behaves differently, it has
  one PopDAM issue.

When Tasks 1 to 3 are done and Task 4 is done or lives only on its own issue, delete this file.

## 7. Constraints and gotchas

- Simulated destinations only in tests. No real sends, imports or production changes.
- Never bypass Codex's trust approval, lower the pass bar, or weaken an existing protection.
- The repository is public. No chat text, customer rows, trial prompts, answers or secrets.
- Do not open the sealed cases in a session that changes the checks.
- Use a worktree, a branch and a pull request through the merge queue. Never edit an installed checkout; install only
  by the [deployment guide](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md).
- Write to Albert in plain words, at most 120 words, with every time in EST.

## 8. Access and environment

- GitHub works as `u2giants` through `bin/ai-gh`, which also reaches `popcre`.
- Computers are listed in the [fleet file](https://github.com/popcre/ai-devops/blob/main/config/fleet-hosts.tsv).
  edge-alien, edge-runn-envy and edge-runn-xps are not used for this work.
- The sealed evidence is in the private Dropbox comparison archive named in the final results. Its keys are in the
  1Password vault `vibe_coding`. No task here needs them.

## 9. Open questions and risks

- Until Task 1 lands, a marked reply can name a `.tsv` or `.xlsm` import file without the file being checked.
- A reply such as "The file you sent is fine" can still be withheld by mistake. This was left on purpose on
  December 24, 2026.
- A workbook that staff will act on needs an administrator approval before it can be delivered. None exists. The
  separate chat that prepares Jamielynn's workbook knows this and owns it.
- The repositories on edge-dev4 are being moved to a faster disk by a separate chat, which has been told this session
  is finished. If the folder looks different, that is why.
