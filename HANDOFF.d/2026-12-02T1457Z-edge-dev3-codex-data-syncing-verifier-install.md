---
issue: 2771
status: BLOCKED
owner: codex/2771-install-handoff
---

# Install the Data Syncing verifier on edge-dev3

## 0. Business decisions
None. The outstanding task is a local toolkit update.

## 1. Application and owner
DesignFlow is POP Creations' product development application. The AI DevOps toolkit verifies the source and build evidence for sandbox refreshes. The remaining installation is on Albert's Linux workstation, edge-dev3.

## 2. Objective
Activate the merged Data Syncing verifier for future refreshes through the supported Linux updater.

## 3. Verified starting point
[Issue #2771](https://github.com/popcre/ai-devops/issues/2771) is closed. [Live proof](https://github.com/popcre/ai-devops/issues/2771#issuecomment-7348895737) covers BFF, Item Master, Tracking, and Data Syncing. All four local sandbox copies matched GitHub. The Data Syncing release used the merged gate for [PR #2978](https://github.com/popcre/ai-devops/pull/2978). The installed source receipt still recorded 63204102a1c661b6f657dd7aa991281437eae00a, which contains #2965 and predates #2978. PR #2981 was closed after app documentation alignment made its alternative unnecessary.

## 4. Attempts and dead ends
The agent shell has NoNewPrivs enabled, so sudo cannot elevate there. For the earlier #2965 update, Albert authenticated in a native Konsole window and the updater completed. A standalone installation preflight had created a pending transaction before the first launch and prevented a retry. That exact unused record was backed up and moved under the installer lock before the successful retry. Let the updater own preflight this time.

## 5. Root cause
Data Syncing now explicitly installs npm 11.19.1 before running the version check and tests. [The merged verifier](https://github.com/popcre/ai-devops/blob/5183e83f/tools/application_source_release.py) accepts this exact command. The older installed copy rejects it.

## 6. Exact continuation
1. On edge-dev3 compare the installed source receipt and canonical checkout with the merged #2978 commit 5183e83f. If both already identify a completed release containing the fix, skip installation.
2. Follow the [pinned Linux update procedure](https://github.com/popcre/ai-devops/blob/main/docs/deployment.md#update) using a clean linked candidate of the installed toolkit checkout. Select a merged commit containing #2978 and verify its ancestry. Check for competing installations.
3. Run the supported updater in a native terminal that supports elevation, using the same user-authenticated terminal procedure as before if required. Verify exit zero, the updater's finalized receipt, and that installed HEAD and the manifest name the same qualifying commit.
4. Confirm the installed verifier accepts the published Data Syncing deploy test command. Use a read-only proof against fresh refs and current successful build records where a candidate exists. If already synchronized, verify the installed proof against the published application files and matching build without manufacturing a refresh.

## 7. Constraints
Do not bypass a refusal, change triggers, manually edit the installed checkout, reopen #2771, or push any app ref for this installation. Keep the temporary worktree isolated and follow the supported updater's rollback instructions.

## 8. Access
Use a normal edge-dev3 desktop terminal with administrator authentication. GitHub and read-only Cloud Build access worked on edge-dev3. Enter any administrator credential only in the native prompt. No credential values were recorded.

## 9. Remaining risk
Checked December 2, 2026. Source and build records may advance. Recheck published evidence and verify the machine's actual installed receipt before claiming success.
