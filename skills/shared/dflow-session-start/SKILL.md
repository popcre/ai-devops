---
name: dflow-session-start
description: Shared Claude and Codex DesignFlow PLM session opener. Use at the start of any dflow session, or when the user says "pull develop into sandbox-albert" or any branch-sync variant. Syncs all six designflow repos and loads the standing dflow rules Albert used to paste manually every session.
---

# dflow-session-start

Branch-sync ritual plus standing rules for DesignFlow PLM work. Albert pasted
this preamble at the start of nearly every dflow session on three machines.

## Trigger phrases

- "pull the latest changes from develop on github.com into sandbox-albert…"
- "pull develop branch on github.com into sandbox-albert on github.com"
- "update the local repos to the latest from github.com"
- Any session opening in a dflow working copy

## Repos and branches

Six sibling repos (GitHub org `popcre`): designflow-frontend, designflow-backend,
designflow-bff, designflow-item-master, designflow-tracking, designflow-data-syncing.

| Working copy | User branch | Live URL |
|---|---|---|
| `…\dflow` / `dflow plm` | `sandbox-albert` | https://alsand.designflow.app |
| `…\dflow-alsand2` / `dflow alsand2` | `albert-2sandbox` | https://alsand2.designflow.app |

## Sync procedure (per repo, all six)

1. Check `git status` first — another AI session may have uncommitted work.
   Never discard or clobber it silently; report and reconcile.
2. On GitHub: merge `origin/develop` → the user branch (`gh` CLI is authenticated).
3. Locally: pull the updated remote user branch into the local user branch.
4. Report conflicts in plain English and resolve them; never leave a repo mid-merge.

## Standing rules (in force for the whole session)

- **MG codes: strict tree, division-first (owner rulings 2026-08-19, 2026-12-17).**
  MG01 > MG02 > MG03 and MG05 > MG06 form a strict parent > child tree per
  division; no code is ever shared, so always name a code by division + full
  parent path. A division uses only its own categories: CW001 = wall,
  tabletop, clock; SP001 = storage, workspace, floor, garden, stationery;
  EH001 = all. ColdLion rows outside these (e.g. Object under SP001) exist but
  are invalid: never propose, request, map or code them. Check every MG
  proposal against both rules before showing it to anyone. Rule source:
  `popcre/shared-db` `docs/business-rules/merchandise-and-product-taxonomy.md`.
- Distinguish an existing assignment from a request to create or change
  one. Verify the actual rows, division, active ancestry and permitted
  category against current authority. Require a genuinely missing child
  for creation. Before presenting, handing off or executing a business
  request, run the `pop-business-rules` delivery check on the final message
  and attachment bytes and the authorized recipient or unattended target.
  Recheck before use. The check grants no send authority.
- Work ONLY on the user branch. Pull from `develop`. Never commit directly to
  `main` or `develop`.
- **Merging (owner ruling 2026-11-22):** AI may merge its own PRs into
  `develop` and `main` without waiting for Uma — only after every rule in the
  repo's `GATEKEEPER.md` is met and evidenced on the PR. Read it before any
  merge or PROD data change. Changes to the `designflow` database still need
  Uma's (`devopswithkube`) prior approval; PROD data changes are rehearsed on
  DEV and agreed with a second AI reviewer first.
- All AG-Grid coding per `search_docs` in the AG-Grid MCP server (Angular 35.1.0
  is the latest version it exposes; the app runs AG-Grid Enterprise v35/v36).
  Theming API only (`themeQuartz.withParams`) — no legacy `--ag-*` CSS variables,
  no `sizeColumnsToFit()` on grids with flex columns. Saved Views silently
  override colDefs — use `applyColumnState` on `firstDataRendered`.
- Add unit tests for every function/feature you create.
- Commit author: `Albert Hazan <u2giants@users.noreply.github.com>` (other
  emails fail GitHub's email-privacy check).
- Read `AGENTS.md` (router), then search or read `docs/INDEX.md` (generated from
  document headers; open a document only when its summary matches the task),
  then only the `HANDOFF.d/` files from the last 30 days plus any the index or
  your issue points you to (each file = one open workstream). `HANDOFF.md`
  itself is just a pointer in migrated repos, but read it as a full handoff if
  it is still the legacy form (line 1 lacks `handoff-pointer: v1`). Do not
  bulk-load Markdown files. Read the canonical company library for business
  rules and use the repository's `shared-db/` mirror only for database tasks.
- dflow runs on Supabase (production `dflow_prod` since 17 Oct 2026; the
  sandbox DB is Supabase too, pooler port 6543). It is NOT on GCP Cloud SQL —
  don't assume. Architecture stays Angular→BFF→Express→Sequelize.
- Pushing the user branch auto-deploys via Google Cloud Build (GCP project
  `lithe-breaker-323913`, region `us-east4`).
