---
issue: 4254
status: OPEN
owner: the session that lands the DesignFlow release (written on claude/op-one-vault-handoff)
---

# HANDOFF: take the two one-vault DesignFlow scripts to production

Written December 30, 2026 (EST), on edge-dev4 by Claude, chat 43069b87. One small job is left: https://github.com/popcre/ai-devops/issues/4254

## 0. Business decisions only the owner can make

None. Nothing in this workstream needs the owner.

Already settled, do not re-ask:

- December 29, 2026: AI sessions and helpers open only the `vibe_coding` vault in 1Password. Ruling: https://github.com/popcre/ai-devops/blob/main/docs/owner-rulings.md (search "vibe_coding vault only").
- December 30, 2026 (question Q189): the 1Password app's command-line setting is off on every computer. The ruling carries a dated correction with Albert's words.

## 1. What this application is

DesignFlow is POP Creations' product-development application. Staff use it to follow items, samples and production dates. Its tracking service is https://github.com/popcre/designflow-tracking (the API behind sample and production tracking). It runs on Google Cloud. Work moves `sandbox-albert` to `develop` to `main` by pull request.

1Password holds POP's credentials. The computers that run AI tools have a service-account key (a machine sign-in) that reaches the `vibe_coding` vault only.

## 2. What we set out to do, and why

An AI session could have reached Albert's personal 1Password through the app on the computer. The goal was that AI tools use only the one-vault key, that a missing key stops with a clear message instead of falling back to a personal sign-in, and that nothing stops working.

## 3. Current state

Done and merged:

- Toolkit helpers, ruling and skill: https://github.com/popcre/ai-devops/pull/4209 and the correction https://github.com/popcre/ai-devops/pull/4249. The helper fix is installed on 916, 4837, edge-dev4 (and its Linux side), edge-dev, t16 and hetz. The corrected skill text in the second one arrives with the next normal toolkit update.
- Shared database repository scripts (code only, no database change): https://github.com/popcre/shared-db/pull/8653 and https://github.com/popcre/shared-db/pull/8659
- The two DesignFlow scripts, on `sandbox-albert` only: https://github.com/popcre/designflow-tracking/pull/530, commit https://github.com/popcre/designflow-tracking/commit/87a17a4a3c5dd75b573134560b4fa8b61c7cc5fc

Not done: on December 30, 2026 neither `develop` nor `main` had the change in either script:

- https://github.com/popcre/designflow-tracking/blob/sandbox-albert/scripts/rotate_sandbox_login.sh
- https://github.com/popcre/designflow-tracking/blob/sandbox-albert/scripts/ops/overdue-scan-scheduler.sh

Checked December 30, 2026, 10:02 PM EST: the old release https://github.com/popcre/designflow-tracking/pull/484 (all of `sandbox-albert` to `develop`) contains them but is open and in conflict with `develop`. It was not opened by this session. DesignFlow changes now reach production through one small pair of release pull requests per change instead, for example https://github.com/popcre/designflow-tracking/pull/550 (develop) and https://github.com/popcre/designflow-tracking/pull/551 (main). No session has accepted this job.

What was proved: the rotation self-test passed; each script read its 1Password item with the key; without the key each stops with "missing 1Password service-account key"; the sandbox build succeeded.

What was not run: the rotation script's steps that write a new password to 1Password and change the login. They would change a live test login, so the script was stopped on purpose at its identity guard. The scheduler script was run with a stand-in for the Google Cloud command, so it changed nothing there.

## 4. What did not work

- Merging the release from this session was not attempted: it carries other sessions' work, including Express 5 and enforcement changes, which this session did not test.
- `op item` commands without a vault name fail under a service-account key. That is why the rotation script now names the vault on every call.
- A check that counted 1Password accounts in PowerShell reported one account when there were none (a counting mistake in the check). It produced the wrong claim that the app setting was on; the records are corrected.

## 5. Root causes and key findings

- `op read op://...` works with the key alone. `op item get`, `edit` and `create` also need `--vault vibe_coding`.
- `OP_BIOMETRIC_UNLOCK_ENABLED=false` switches off the 1Password app link for one process, so a missing key cannot fall back to a personal sign-in.
- The key file is not stored in any repository. The scripts load it themselves.

## 6. Exact next steps

1. Read the DesignFlow rules in https://github.com/popcre/designflow-tracking/blob/develop/GATEKEEPER.md. Then check whether both scripts already reached `develop` or `main`. You will know it worked when you can say which branches still lack the text "missing 1Password service-account key".
2. Do not wait for release 484. Make a release branch from `develop` holding only the files changed by https://github.com/popcre/designflow-tracking/pull/530, open and merge it to `develop` under GATEKEEPER.md, then do the same from `main`. You will know it worked when both pull requests show MERGED.
3. Check both scripts on `develop` and `main` for the text "missing 1Password service-account key". You will know it worked when each file on each branch contains it.
4. At the next real sandbox-login rotation, run the new rotation script and watch it finish. Do not rotate only to test. You will know it worked when the script reports success and the sandbox login works.
5. Tick issue 4254, close it, and delete this file. You will know it worked when the issue shows CLOSED and this file is gone from `main`.

## 7. Constraints and gotchas

- Never print a secret value, pass one as an argument, or commit one.
- A missing key must stop with a clear message. Never add a fallback to a personal sign-in.
- Leave the 1Password SSH agent, browser extension and Git signing as they are.
- Never push directly to `develop` or `main`.
- Outside this work: the older PopDAM script https://github.com/u2giants/popdam3/blob/main/deploy/synology/rotate-popdam-caller.sh names 1Password items for edgesynology2 that no longer exist. It was already so and was not changed.

## 8. Access and environment

GitHub login `u2giants`. 1Password: the service-account key already on each computer; vault `vibe_coding`. Google Cloud access is needed only to check the DesignFlow builds.

## 9. Open questions and risks

- The untested part is the password-changing half of the rotation script. The previous version is in Git history if it fails.
- Step 4 can wait for the next real rotation; steps 1 to 3 need not.
