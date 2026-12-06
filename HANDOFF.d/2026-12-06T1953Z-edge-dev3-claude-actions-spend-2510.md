---
issue: 2510
status: OPEN
repo: popcre/ai-devops
---

# Lower DesignFlow GitHub Actions spend without weakening release checks

Consolidated 2026-12-06 from 2026-11-13T2126Z-edge-dev3-codex-actions-spend.md plus the plan STATUS table.

## Goal
Cut GitHub spend caused by shared-db copy bursts across six DesignFlow repos (designflow-{backend,frontend,bff,tracking,item-master,data-syncing}) while keeping release readiness, database guards and app-copy currency. Tracker: https://github.com/popcre/ai-devops/issues/2510; plan: https://github.com/popcre/ai-devops/blob/main/plan_designflow-actions-spend.md (read its STATUS table first).

## Done when
Matched before/after comparison (jobs and net paid minutes vs matched activity) is posted on #2510; six apps keep weekly + manual docs upkeep with no mirror-only executions; scheduled-run receipts exist in each app; existing release guards and check contexts are unchanged; the live-proof box on #2510 is ticked.

## Current verified state (GitHub; #2510 OPEN, last activity 2026-11-14 - three weeks idle, not re-verified since)
- Baseline (Nov 11-12): 96 shared-db updates -> 576 mirror-only copies -> 1,884 Actions runs on develop; 3,267 DesignFlow Linux minutes, $19.60 net over two UTC days. Billing was $69.95 by Nov 13 (vs $14.11 by Oct 13).
- Plan STATUS (Nov 14): step 1 measure = done; 2a (stop doc-health on pushes; Monday/on-demand keeper) = on all six sandbox branches, needs promotion to develop by Uma (open PRs frontend #590, BFF #94, tracking #204); 2b scheduled-run proof = open; 3 duplicate notifications = no safe saving found, keep canonical notifier; 4 other paid duplicates = two runner-routing jobs, no change shipped; 5 verify savings = open.
- Not verified: whether the promotions merged, current billing, and whether the observer https://github.com/popcre/shared-db/actions/runs/43637817763 still hits its discovery bound.

## Remaining steps (in order)
1. Re-read #2510 and the plan STATUS; check whether Uma's promotion PRs are merged and which apps run the weekly keeper.
2. Step 2a: prove no doc-health run starts on develop mirror pushes or app-doc PR events after promotion (do not merge Uma's PRs unless authority exists; DesignFlow merges are Uma's).
3. Step 2b: capture the first actual scheduled run in each of six apps (the Actions token cannot create index PRs; the rolling issue reports index faults).
4. Step 5: normalised paid-minute comparison vs matched activity; post on #2510; tick live proof.
Steps 2a and 3 can run independently.

## Traps and learnings
- A shorter paid notification job still starts a paid runner; blanket skipping would hit unrelated checks; path filtering alone cannot authenticate a mirror. Keep canonical notifier, existing check contexts and the GitHub fallback.
- Keep sensitive evidence private. Budget settings are out of scope.

## Replaces
- 2026-11-13T2126Z-edge-dev3-codex-actions-spend.md (CURRENT in substance; plan STATUS of Nov 14 is newer than the handoff)

## Windows notes
None. The only machine link is edge-dev3 acting as a POP Linux runner (see the plan section 2); runner migration to WSL is a separate infrastructure task and affects only the routing/fallback assumptions, not the steps here.

## Next-session prompt
```text
Repo: popcre/ai-devops (C:\repos\ai-devops, fresh worktree). Read this handoff from the repo's HANDOFF.d on GitHub: HANDOFF.d/2026-12-06T1953Z-edge-dev3-claude-actions-spend-2510.md (if not there yet, read HANDOFF.d/2026-11-13T2126Z-edge-dev3-codex-actions-spend.md plus plan_designflow-actions-spend.md STATUS). Issue: https://github.com/popcre/ai-devops/issues/2510. First action: re-read the plan STATUS and #2510, check whether the DesignFlow promotion PRs (frontend #590, BFF #94, tracking #204) merged, then do step 2a proof.
```
