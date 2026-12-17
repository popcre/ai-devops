---
summary: Stage 1 inventory of source authority, engineering handoffs and installed client startup paths.
kind: living
status: current
read-when: Auditing the repository knowledge pilot's frozen inputs and client coverage
---

# Stage 1 authority and startup inventory

Checked December 17, 2026 for [Stage 1](https://github.com/popcre/ai-devops/issues/3631). Read each owning `AGENTS.md` and verified its `docs/INDEX.md` before counting tracked records. All ten repositories have both files. Oracle coverage is limited to its engineering repository. The inventory contains only presence and counts for private DesignFlow sources.

| Repository | Decisions marked active / total | Open handoffs / total | Pilot-topic candidates among open handoffs | Dedicated contract files | Contract routing in `AGENTS.md` |
|---|---:|---:|---:|---:|---|
| PopCRM | 0 / 0 | 3 / 5 | 0 | 0 | Present |
| PopDAM | 28 / 28 | 41 / 66 | 0 | 2 | No match |
| Oracle engineering | 2 / 3 | 55 / 79 | 1 | 0 | Present |
| Shared DB | 28 / 28 | 24 / 30 | 0 | 0 | Present |
| DesignFlow Backend | 25 / 26 | 25 / 41 | 0 | 0 | Present |
| DesignFlow Frontend | 25 / 25 | 8 / 9 | 0 | 0 | Present |
| DesignFlow Item Master | 28 / 28 | 9 / 22 | 1 | 0 | Present |
| DesignFlow BFF | 0 / 0 | 0 / 0 | 0 | 0 | No match |
| DesignFlow Tracking | 30 / 30 | 4 / 11 | 0 | 0 | Present |
| DesignFlow Data Syncing | 21 / 21 | 10 / 18 | 0 | 0 | Present |

Decision counts cover Markdown in `docs/decisions/`, excluding directory indexes. Active counts use declared current, active, accepted, open, approved or implemented status. Open handoff counts use `status: OPEN` in `HANDOFF.d/`. Candidate counts use the first 18 lines of open handoffs and terms for buyer eligibility and transfer, merchandise groups, artwork decisions, evidence refactoring and the knowledge pilot. A zero is a search result. Dedicated contract counts cover `contracts/` and `docs/contracts/`. Inline, differently located and externally owned contracts are represented only by the router check. The shared business-rule library contains its application map and the relevant CRM and merchandise taxonomy sources. Presence alone establishes neither precedence nor delivery to a client.

## Frozen references

The recorded PopCRM (`1a26e5e5`), PopDAM (`6081fa6f`), Oracle engineering (`6aff8cdb`), Shared DB (`12c9335a`) and toolkit (`d7c39517`) pins matched GitHub's `main` heads at inspection. Both frozen DesignFlow pins, Backend and Item Master, matched their `develop` heads. Frontend, BFF, Tracking and Data Syncing also matched their remote `develop` heads and were inventory-only, outside the frozen snapshot. The [public-controls capture](README.md) records earlier revisions for several repositories. Preserve its revision labels when reproducing those controls.

## Installed client startup paths

| Client | Windows | Ubuntu WSL | Account instructions and skills |
|---|---|---|---|
| Codex | 0.175.0, npm launcher | 0.174.0, system launcher | `~/.codex/AGENTS.md` and `~/.codex/skills/` present on both |
| Claude Code | 2.1.337, native user executable | No launcher resolved on the inspected shell's `PATH` | `~/.claude/CLAUDE.md` and `~/.claude/skills/` present on both |
| Antigravity | 1.6.0, native user executable | 1.5.29, user executable | `~/.gemini/config/AGENTS.md` present on both. `~/.gemini/config/skills/` present on Windows only |

PopCRM, PopDAM and the DesignFlow parent workspace have local `.agents/skills/` and `.claude/skills/` directories. Oracle engineering and Shared DB have the account-level skill directories available. The DesignFlow checkouts have six local Claude skill directories and one local Codex skill directory in addition to the parent workspace. Project-local paths are working-copy observations and can include installer-managed files outside Git.

Launcher and path checks establish installed availability only. Isolated trial receipts establish what each client actually read. A synthetic root `GEMINI.md` alone cannot exercise the observed Antigravity account instruction path.
