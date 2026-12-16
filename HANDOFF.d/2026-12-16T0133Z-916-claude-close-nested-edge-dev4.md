# Close-nested handoff — edge-dev4 add / edge-dev3 retirement tree

Written 2026-12-16 01:33 UTC (8:33 PM EST Dec 15) on 916 by Claude (coordinator session).

## Goal of the closed tree
Add edge-dev4 to the fleet, retire edge-dev3 everywhere, rebuild edge-dev4's WSL runners, and fix the rebuild's follow-ups.

## Tree closed
- Coordinator (this session) — closed; no worktree of its own beyond this handoff branch.
- retire-edge-dev3 (`local_b8e044e8…`) — done; #3203 and its 29 children closed; worktree clean.
- rebuild-followups (`local_ee38ccdc…`) — done; wrap-up ran; its work worktrees removed.
- fix-3545 / fix-3546 / fix-3547 / fix-3548 — done; PRs merged, issues closed; no unique work.

## Landed (verified merged on GitHub)
#3201, #3234, #3256, #3258, #3283, #3284, #3295, #3305, #3311, #3355, #3359, #3442, #3446, #3455, #3456, #3544, #3554, #3555, #3556, #3557, #3575.

## Open tasks

### 1. Finish the edge-dev4 first toolkit install
- Issue: https://github.com/popcre/ai-devops/issues/3358 (open).
- State: edge-dev4 (WSL Ubuntu-24.04, user `ai`) is partly installed; all 37 `edge-dev4-linux` runners online. Install stopped after three review rounds failed on unrelated recent merges (the review covers everything since the installed version). Night timers are off.
- Full detail: https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-15T2331Z-916-claude-edge-dev4-first-install.md
- Next action: limit the first-managed-install review in `bin/ai-review-install` to install-relevant changes (tests, PR, merge), then run ONE round: `systemd-run --user bash /home/ai/.local/bin/full-install.sh` on edge-dev4. Pause runners only for the install step (under 30 minutes). Safety check needs `-j 4`.
- Done when: review APPROVE, update.sh rc=0, ai-task-gates resolves on edge-dev4, all 37 runners back online; proof posted on #3358 and it is closed. Stop after two rounds without APPROVE and report.
- Resume: fresh from main.

### 2. Two fleet-sync Linux tests fail on Windows
- Issue: https://github.com/popcre/ai-devops/issues/3561 (open, for the automatic fixer).
- Next action: confirm the automatic fixer picked it up; if no progress, fix the tests directly.
- Done when: issue closed by a merged fix and the Windows suite passes.
- Resume: fresh from main.

### 3. Review finding #3296
- Issue: https://github.com/popcre/ai-devops/issues/3296 (open, automatic fixer).
- Done when: closed by a merged fix. Resume: fresh from main.

### 4. File the two review Notes as follow-up issues
- Listed in the child handoff above. Done when both issues exist. Resume: fresh from main.

## Child handoffs
- https://github.com/popcre/ai-devops/blob/main/HANDOFF.d/2026-12-15T2331Z-916-claude-edge-dev4-first-install.md

## Claims/locks
None.
