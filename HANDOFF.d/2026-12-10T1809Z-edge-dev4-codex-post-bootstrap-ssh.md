---
issue: 3303
status: BLOCKED
owner: codex/edge-dev4-ssh-recovery-3303
---

# Restore edge-dev4 administrative SSH after verified bootstrap

## 0. Owner decisions

None. Restoring the existing key-only administration path requires technical access.

## 1. Toolkit and host

[AI DevOps](https://github.com/popcre/ai-devops) manages developer tooling on edge-dev4, a Windows host with Ubuntu 24.04 in WSL. Its Windows administrative path is key-only OpenSSH over Tailscale.

## 2. Objective

Restore real administrative SSH and remove the completed bootstrap task. [Issue #3303](https://github.com/popcre/ai-devops/issues/3303) tracks both. The requested bootstrap row capture is complete.

## 3. Verified state

- [PR #3393](https://github.com/popcre/ai-devops/pull/3393) repaired the guarded recovery check for an interrupted source-only Windows update.
- [Live evidence](https://github.com/popcre/ai-devops/issues/3303#issuecomment-7595547490) contains all 14 printed rows and exit zero on [the installed release](https://github.com/popcre/ai-devops/commit/f9f62e924f2efc26bfbcf9ba62fff55c0a6d957f). Both launcher receipts matched the release and installed source hash.
- [PR #3396](https://github.com/popcre/ai-devops/pull/3396) retired the original row-capture handoff. The [subsequent issue update](https://github.com/popcre/ai-devops/issues/3303#issuecomment-7595701241) records the separate failed sign-in.
- Task AI-DevOps-3303-Bootstrap-01a260ea is Ready, has no trigger, and recorded exit zero. Removing it requires an elevated administrative session.

## 4. Failed routes

The signed-in filtered process received Access Denied removing the task. Localhost and the host's Tailscale address disconnected. A trusted tailnet peer reached the target, completed the SSH transport handshake, and disconnected on the first user authentication request. The machine-qualified local username did not resolve the failure. The same local account had successfully authenticated before bootstrap restarted the service.

## 5. Findings

[The access stage](https://github.com/popcre/ai-devops/blob/f9f62e924f2efc26bfbcf9ba62fff55c0a6d957f/bin/configure-windows-bootstrap-access.ps1#L109-L117) checks the running service, key file, and firewall rule. It does not attempt an SSH login. The OpenSSH Admin events report failure to generate a Windows user token and failure to resolve the enabled local account. The underlying Windows cause remains unverified.

## 6. Next steps

1. Locate an existing authorized administrative session and diagnose the Windows account-token failure. Preserve the service configuration and security policy before repair.
2. Restore key-only SSH. Prove it from the approved tailnet route with the existing key and a harmless administrative read.
3. Match the temporary task's name, no-trigger state, and exit receipt. Remove that exact completed task and verify its absence.
4. Post the end-to-end proof on #3303, close it, and retire this handoff.

## 7. Constraints

The bootstrap table is complete. Avoid another full bootstrap for the SSH failure. Preserve key-only authentication and the Tailscale-only firewall scope. The existing runner-maintenance elevation route authorizes its own fixed operation only.

## 8. Access

GitHub works from the signed-in Windows desktop. That desktop has a filtered Windows token. The elevated bootstrap used the same user's desktop session and successfully read the protected configuration. See the [Windows access procedure](https://github.com/popcre/ai-devops/blob/main/docs/windows-openssh-tailscale.md).

## 9. Remaining uncertainty

The cause of the account-token failure and a supported elevated recovery channel remain open. The post-bootstrap diagnosis did not change SSH configuration, accounts, firewall settings, or services.
