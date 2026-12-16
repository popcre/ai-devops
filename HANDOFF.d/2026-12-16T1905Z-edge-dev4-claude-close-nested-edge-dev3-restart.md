---
status: OPEN
owner: claude/close-nested-edge-dev3-restart (edge-dev4)
---

# Close-nested handoff — edge-dev3 restart coordinator tree

Written 2026-12-16 2:05 PM EST (`2026-12-16T1905Z`) on edge-dev4 by the Claude
coordinator that restarted the sessions from
[the edge-dev3 restart index](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-06T2025Z-edge-dev3-claude-windows-restart-index.md)
that had none on edge-dev4. The whole tree is closed; this file carries
forward only what is still open.

## 0. Business decisions only the owner can make

- **Folder shortening (#963):** Albert must say yes before Burlington, then
  Concept Approved Designs, are renamed on the NAS. First asked on 2026-12-08
  at 10:03 PM EST. He parked it on 2026-12-15. Do not rename anything without
  his yes, and do not re-ask more than once per new session.

Already settled (do NOT re-ask): GLM has no batch service for PopDAM (ruling
2026-12-13 10:04 PM EST; #1952 closed). The #1200 Mac items stay snoozed
until Albert has a Mac.

## Tree closed

All sessions are closed with clean or removed worktrees, and none holds a claim:
PopDAM cleanup (#1200), Folder shortening (#963), OpenRouter host study
(#1493), CI repair (#2367), Weekly Verify (#988), paid batch tagging (#1940),
worker tests and alerts (#1955), GLM batch (#1952), MCP connect failure,
Gemini group profile (#1953), auto-tag stuck (#1951), shared-db #7630 and
#7597, Oracle milestone grant (#7602), CI alarm grouping (#3415), edge-dev4
Linux runner fix (#3418), and the #1200 items 04/05 and 07/12 proofs.

## Landed (verified merged on GitHub, 2026-12-16)

- u2giants/popdam3: PRs 1916, 1938, 1941, 1950, 1954, 1957, 1970, 1975,
  1984, 1989, 1990, 1993.
- popcre/ai-devops: PRs 3421, 3462, 3541.
- popcre/shared-db: PRs 7631 (applied to production 2026-12-11 12:13 PM EST)
  and 7636.
- Closed issues: popdam3 #1493, #1940, #1951, #1952, #1953, #1955;
  ai-devops #988, #3522.

## Open tasks

### 1. Email Cleanup: TypeSafe live proof (restart index row 18)

- Repo: u2giants/emailCleanup (local clone `D:\repos\emailCleanup` on
  edge-dev4, already trusted).
- State: never started on edge-dev4. The session start was refused because
  Albert was on Remote Control, and a session in another folder cannot be
  started then.
- Read first: https://github.com/u2giants/emailCleanup/blob/main/HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-emailcleanup-typesafe-proof.md
- Next action: check https://cleanup.designflow.app/api/auth/status. If it
  shows signed in, run one scan, confirm the typesafe-method rows, then do the
  20-email spot check.
- Done when: the scan's typesafe rows are verified live and the spot check is
  recorded in that repo's handoff or a PR. The handoff is deleted in the
  closing PR.
- Resume: fresh from main.

### 2. Outlook add-in (POP Tools): real-email testing (restart index row 20)

- Repo: u2giants/outlook-addin (local clone `D:\repos\outlook-addin`).
- State: never started. It was blocked for the same Remote Control reason as
  task 1.
- Read first: https://github.com/u2giants/outlook-addin/blob/main/HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-outlook-addin-testing.md
- Next action: on a Windows PC with classic Outlook, test Remove Pictures and
  Remove Attachments on a copy of an email, then test Copy My View to All
  Folders.
- Done when: all three actions are proven on real email, and the result is
  recorded and merged.
- Resume: fresh from main.

### 3. Folder shortening #963, Phase 5.4–5.7 (waits on owner)

- Issue: https://github.com/u2giants/popdam3/issues/963. Handoff:
  https://github.com/u2giants/popdam3/blob/main/HANDOFF.d/2026-12-06T1959Z-edge-dev3-claude-folder-shortening-963.md
- Start only after Albert's yes (section 0). Then run each rename batch.
- Done when: each batch's run log is OK, and the next scan shows 0 new and
  0 retired with the customer unchanged. The 5.7 close-out proof is posted on
  #963.

### 4. #1200 Mac items 03, 09, 19, 20 (waits on a Mac)

- Handoff: https://github.com/u2giants/popdam3/blob/main/HANDOFF.d/2026-12-14T0315Z-edge-dev4-claude-1200-mac-live-proof.md
- Start only when a Mac with Finder and Seafile is available.
- Done when: all 20 boxes on #1200 are ticked with signed proof, #1200 is
  closed, and that handoff is deleted in the same PR.

## Not carried here

The CI repair follow-ups (#2367) are owned by
[the Antigravity close-nested handoff](https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-13T2049Z-edge-dev-antigravity-close-nested-ci-repair-2367.md).

## Child handoffs

- https://github.com/u2giants/popdam3/blob/main/HANDOFF.d/2026-12-06T1959Z-edge-dev3-claude-folder-shortening-963.md
- https://github.com/u2giants/popdam3/blob/main/HANDOFF.d/2026-12-14T0315Z-edge-dev4-claude-1200-mac-live-proof.md
