---
issue: 3878
status: OPEN
owner: next session on issue 3878
---

# Repository knowledge: only Codex approval and closeout remain

## 0. Business decisions only the owner can make

None. One non-business item may need the owner in person: Codex asks for a one-time approval of the startup hook on each computer, and the AI may not give it. Section 6 step 2 says what to try first.

Already settled, do not ask again: test all twelve repositories with both clients (December 21, 2026); the bar is 100% on at least 35 cases per client (December 22, 2026).

## 1. Application

AI DevOps is POP Creations' Bash, Python and PowerShell toolkit for engineering assistants on Windows and Ubuntu. Its knowledge feature adds pointers to the current rules when a Claude or Codex session opens a task, and lets the session record new lasting facts. There is no hosted service; GitHub is the source of truth.

## 2. Goal of this session

Albert asked for a plan covering the lookup problems found on December 21, 2026, debated with GLM and Codex, then for an issue to track it. Both exist: the [plan](https://github.com/popcre/ai-devops/blob/main/plan_knowledge-normal-use.md) and [#3878](https://github.com/popcre/ai-devops/issues/3878). This session wrote prose only.

## 3. Current state

- Plan Steps 1 to 5 and 7 are done and merged by Claude chat 6fb9f9c3 ("repo knowledge system"): [#3867](https://github.com/popcre/ai-devops/pull/3867), [#3868](https://github.com/popcre/ai-devops/pull/3868), [#3870](https://github.com/popcre/ai-devops/pull/3870), [#3871](https://github.com/popcre/ai-devops/pull/3871), [#3872](https://github.com/popcre/ai-devops/pull/3872). That is its report; this session did not rerun the trials.
- It reports 72 of 72 cells and every control passing on `ab9dc304`, installed on edge-dev4, edge-dev, hetz, 4837, 916 and t16. Evidence: [matrix](https://github.com/popcre/ai-devops/blob/main/evals/bakeoffs/repo-knowledge/normal-use.md).
- Step 6 is done on edge-dev4 only. On hetz, edge-dev, 4837, 916 and t16, Codex sessions get no startup pointers. Claude sessions there are unaffected.
- That chat was still running at 9:08 PM EST on December 22, 2026, and may be working on this.

## 4. What did not work

- Simulating a GitHub outage with a Git `insteadOf` rewrite. It changes the repository's identity, so the hook stays silent for another reason. Use the proxy method in plan section 3.
- Suspecting that Codex loses instructions because of its size warning. It quoted the last line of both files in two repositories.
- Reproducing the December 21 Codex launch failure. Codex ran normally in read and write mode.
- Messaging the other chat directly. The message expired undelivered, so coordinate on the issue.

## 5. Findings

- Codex's own command sandbox has no network, so on a computer without approval it has no other route to an official lookup ([#3625 comment](https://github.com/popcre/ai-devops/issues/3625#issuecomment-7952425416)).
- [`ai-install-knowledge-hook`](https://github.com/popcre/ai-devops/blob/main/bin/ai-install-knowledge-hook) registers the hook and never writes the approval. What the approval is tied to is unverified, so keep the registered command text unchanged.

## 6. Exact next steps

1. Read the latest comments on [#3878](https://github.com/popcre/ai-devops/issues/3878) and [#3625](https://github.com/popcre/ai-devops/issues/3625), then claim the remaining work on #3878. You'll know it worked when your claim is the latest and no other session holds it.
2. Check current Codex documentation for a supported managed setting that allows this hook. Use it if existing authority covers it. Otherwise bring up the approval screen on each computer for Albert. You'll know it worked when Codex lists the hook as approved there and no trust record was written by the AI.
3. On each of the five computers, start a normal Codex session without a bypass in a POP repository and ask an ordinary question. You'll know it worked when the startup pointers appear in that session. Tick that computer on #3878.
4. Close out: make plan STATUS and Section 13 match reality, then retire this file and the [original execution handoff](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-21T2140Z-edge-dev4-codex-knowledge-normal-use.md) under the successor rule. You'll know it worked when every box on #3878 is ticked and it is closed. Leave #3625 open; it has its own remaining stages.

## 7. Constraints

Never write Codex's trust record, use `--dangerously-bypass-hook-trust`, block a prompt, serve an unverified source, or change a pass rule after seeing a result. Never publish private source text, raw traces or trial prompts. Use a separate worktree, a branch and a pull request. Plan sections 8 and 11 have the rest.

## 8. Access and environment

GitHub as `u2giants` and the existing Claude and Codex sign-ins. Host routes are in the [deployment guide](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md) and the [fleet list](https://github.com/popcre/ai-devops/blob/main/config/fleet-hosts.tsv). No new credential or production login is needed.

## 9. Risks

Codex may ask again after an update or a change to the hook. `ai-devops` doctor reports it. Rollback is in plan section 13.
