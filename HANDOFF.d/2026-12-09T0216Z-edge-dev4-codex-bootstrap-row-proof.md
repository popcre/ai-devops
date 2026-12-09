---
issue: 3303
status: OPEN
owner: codex/edge-dev4-bootstrap-proof
---

# Edge-dev4 Windows bootstrap row-by-row verification

## 0. Owner decisions

None. Albert asked whether every required row was observed. Keep the exact proof standard and preserve the existing installation.

## 1. Toolkit and host

[popcre/ai-devops](https://github.com/popcre/ai-devops) provides managed developer tooling. Edge-dev4 runs Windows and Ubuntu 24.04 under WSL. The Windows checkout is protected by the managed installer.

## 2. Objective

Finish the per-row bootstrap verification for [#3303](https://github.com/popcre/ai-devops/issues/3303). The install finished. The recorded exit code is useful evidence, and the required final table remains outstanding.

## 3. Verified state

- Gemini Neon High gave APPROVE with no blocking findings on [eaeff5f4](https://github.com/popcre/ai-devops/commit/eaeff5f40383a3ce96d7266831f08a4812bbd78e) after all 16 focused suites passed. Its first-install report lacked the operation-specific sentence. A valid managed launcher pair made the standard managed update the applicable route.
- Windows recorded exit 0 for the full bootstrap's native process. [The earlier issue receipt](https://github.com/popcre/ai-devops/issues/3303#issuecomment-7533107040) documents this. Its inference about the required stages does not constitute an observed table. The issue was initially closed and its original handoff removed before the proof gap was acknowledged.
- [PR #3317](https://github.com/popcre/ai-devops/pull/3317) shipped the audit fixes, [PR #3320](https://github.com/popcre/ai-devops/pull/3320) repaired the parity fixture, and [PR #3324](https://github.com/popcre/ai-devops/pull/3324) fixed literal WSL paths and retired the predecessor handoff.
- A subsequent managed update finished at [b0ae4deb](https://github.com/popcre/ai-devops/commit/b0ae4deb1ed09d6ab30a412210e4827780b9efbd). The protected checkout and both launcher receipts matched it, ZCode returned 0.18.4, and the installed Ansible test returned COMPLIANT with the standard Windows path. At wrap-up the clean checkout was two commits behind upstream. No new installation was started.

## 4. Failed attempts

Two concurrent launches collided while updating Vercel. A single retry passed package setup, then failed because WSL stripped backslashes from the Ansible path. The next full run used the supported forward-slash spelling and exited 0. The output wrapper wrote the report only after output handles closed, and no final report appeared. Windows canceled a separate elevation request for diagnostics. The Codex chat terminal had no attached session for the separate elevated console.

## 5. Key distinctions

The [bootstrap](https://github.com/popcre/ai-devops/blob/b0ae4deb1ed09d6ab30a412210e4827780b9efbd/bin/bootstrap-windows-dev.ps1) emits the table and returns nonzero on failures or drift. Exit 0 is indirect evidence. [Machine setup](https://github.com/popcre/ai-devops/blob/b0ae4deb1ed09d6ab30a412210e4827780b9efbd/bin/setup-machine.ps1) can start a deferred Claude Desktop helper. That helper inheriting a pipe was suspected, never confirmed. The unrelated Windows dry-run assertion and advisory reviews have [#3267](https://github.com/popcre/ai-devops/issues/3267) and [#3321](https://github.com/popcre/ai-devops/issues/3321).

## 6. Exact next steps

1. On edge-dev4, recheck the installation and the existing final run's evidence. Recover its actual table by an approved read-only route if available. Verify that its rows belong to the successful run and identify the installed commit.
2. If the table cannot be recovered, follow the [Windows deployment guidance](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md). Pin the intended merged source, use one elevated launch, and persist allowlisted status rows as they print, independently of output-pipe closure. Test that capture behavior before launch. Preserve existing helpers and user work. Succeed when Windows provides both the actual final table and the exit status. Record an exact platform blocker on #3303 if elevation or capture remains unavailable.
3. Check prerequisite and review tools, source authorization and repository, WinGet configuration and desired state, Claude Code, package exceptions, Antigravity, wired LAN, Tailscale/OpenSSH, WSL Ansible, and AI DevOps configuration. Accept the successful labels the script defines, including APPLIED and VALID. Smart App Control can be SKIPPED in ordinary developer mode. Any missing required row, unexpected skip, DRIFT, or FAILED leaves proof pending.
4. Post the sanitized row-by-row result on #3303, verify the managed launcher receipts, close the issue after proof, and retire this handoff through the merge queue.

## 7. Safeguards

Use the ordinary managed update and preserve the checkout guard. Confirm no earlier installer is active. Do not stop a user's app or detached helper to get a report. Avoid recording raw output that could include credentials. Restrict this effort to verification and any prerequisite needed to obtain it.

## 8. Access and environment

Use edge-dev4 and Git Bash for repository tooling, Windows PowerShell for bootstrap, PowerShell 7 for delegated setup, and Ubuntu 24.04 under WSL. Use the governed GitHub wrapper. The standard installer used existing 1Password-backed configuration. Credential values are outside this handoff.

## 9. Open proof

The final row report was still absent at wrap-up. Prefer recovering the successful run's table. A new run supplies new evidence and cannot retroactively establish what was verified before the original issue closure.
