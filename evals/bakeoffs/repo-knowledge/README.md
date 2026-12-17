---
summary: Public evaluator controls and initial local source inventory for issue 3631.
kind: living
status: current
read-when: Reproducing repository knowledge baseline controls
---

# Stage 1 public controls

From toolkit 920e8b90 with this change and openpyxl 3.1.5, run
`python -m unittest discover -s tools/repo_knowledge/tests` (python3 on Linux).
Seven controls passed on EDGE-DEV4 Windows and Ubuntu WSL. The inputs and
expected results in test_baseline.py are public. Exact synthetic workbook
comparison and controlled messages only. No free-text grading, client
scores, baseline freeze, delivery, import or safeguard replacement.

Local snapshots all had AGENTS.md and docs/INDEX.md. All except DesignFlow
BFF had HANDOFF.d. All except BFF and PopCRM had docs/decisions. Only
PopDAM had a root contracts directory. Presence does not prove authority.

- PopCRM 1a26e5e5, PopDAM 135d3abd5, Oracle engineering 6aff8cdb.
- DesignFlow backend 864d8d14, BFF 2afb925c, frontend cd79757b4,
  Item Master cd0a6181, data syncing 1fc233f6.
- Shared rules 3db94edc, buyer eligibility and division scope.

Windows Codex 0.175.0, Claude 2.1.337 and Antigravity 1.6.0 were identified.
Lifecycle events and actual client isolation remain unverified. Ordinary
WSL could read the plan. An isolated Linux shell hid host mounts and
external interfaces. This does not qualify a client. Keep evaluator files
outside every subject snapshot. No Oracle operations content belongs here.
