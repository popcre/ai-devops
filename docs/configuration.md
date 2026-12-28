---
summary: Reference for machine-local toolkit configuration files such as models.env and server.env.
kind: living
status: current
read-when: Changing machine-local toolkit configuration
---

# Configuration

All machine-local configuration for the toolkit. Canonical guide:
[`../AGENTS.md`](../AGENTS.md). Model-command tuning specifics:
[`model-setup.md`](model-setup.md) (not duplicated here).

## Where config lives

| File | Seeded from | Purpose |
|---|---|---|
| `/etc/ai-devops/models.env` | `config/models.env.example` | Model command strings per stage |
| `/etc/ai-devops/server.env` | `config/server.env.example` | Machine-local paths and settings |

`install.sh` copies each example into `/etc/ai-devops/` **only if the real file
does not already exist**, so your edits survive `update.sh` and re-installs. The
repo only ever contains the `*.env.example` files — never the real ones.

`config/config-schema.json` versions the required secret-free keys. Every
install runs `ai-config-migrate`: it previews or adds only missing safe defaults,
preserves existing values, validates assignment/command syntax, writes a
restricted hash-verified backup before a change, and records the applied schema
and source SHA in `/etc/ai-devops/config-state.json`.

There are **no secrets** in these files. Model access comes from the Claude/Codex
CLI login sessions (`~/.claude`, `~/.codex`), not from variables here.

## Muse second-opinion default

New Muse second opinions without an explicit route default to the direct Meta
connection with OpenRouter failover. To preserve the earlier direct-only
default for a user on a particular installation, place a plain text file
named `muse-second-opinion-default` in that user's `~/.config/ai-devops/`
directory on Ubuntu or Windows. Its only accepted value is `legacy`, with an
optional trailing newline. An invalid or unreadable file fails before calling
Muse. Removing the file restores the standard default for new conversations.
Explicit routes, existing conversations, implementation sessions, and CI
review routing are independent of this setting.

## DeepSeek second-opinion default

New read-only DeepSeek conversations use DeepSeek Harness through OpenRouter
in `ai-second-opinion deepseek` and ordinary `ai-deepseek-agent send` calls.
Existing conversations resume through their stored engine. Formal review,
explicit system prompts and the direct API's `--repo-tools` contract retain
their original behavior in `ai-deepseek-agent`.

For rollback, create `~/.config/ai-devops/deepseek-second-opinion-default`
containing `legacy`. Removing that file restores the OpenRouter default for
new conversations. The same setting is read by both second-opinion entry
points. An unreadable or invalid setting refuses before provider contact.

## `models.env` variables

Command strings the scripts invoke per stage. See [`model-setup.md`](model-setup.md)
for how to adapt the exact flags to your installed CLIs (they may differ).

| Variable | Used by | Default |
|---|---|---|
| `AI_DEVOPS_HOME` | path resolution | `/worksp/ai-devops` |
| `CLAUDE_REVIEW_CMD` | governed plan/diff/security/final review | Claude Opus 5, JSON output, `Read,Grep,Glob` only, plan permission mode, no ambient MCP |
| `CODEX_PLAN_CMD` | `ai-model-call plan` | `gpt-5.6-sol`, read-only sandbox, medium reasoning |
| `CODEX_IMPLEMENT_CMD` | `ai-model-call implement` | `gpt-5.6-sol`, workspace-write sandbox, medium reasoning |
| `CODEX_TEST_CMD` | `ai-model-call test` | `gpt-5.6-sol`, workspace-write sandbox, medium reasoning |
| `CODEX_CMD` | `ai-codex-review` | `gpt-5.6-sol`, read-only sandbox, medium reasoning |

Command values are parsed as argument lists, not evaluated by a shell. Shell
operators and expansions are rejected. Review commands cannot remove their
explicit model, tool, permission, sandbox, or reasoning protections.

## `server.env` variables

| Variable | Used by | Default | Notes |
|---|---|---|---|
| `AI_DEVOPS_HOME` | path resolution | `/worksp/ai-devops` | Never `/opt/ai-devops` |
| `AI_DEVOPS_ETC` | reference | `/etc/ai-devops` | Where these files live |
| `AI_DEVOPS_LOG_DIR` | reference | `/var/log/ai-devops` | Created on install; not yet written to by scripts |
| `WORKSPACE_ROOT` | reference | `/worksp` | Where app repos live (onboarding) |
| `DEFAULT_MAIN_BRANCH` | `ai-workspace-status` | `main` | Branch name used for the "on main" safety warning |
| `OWNER_NAME` | final-review prompt | `Albert` | Name used in plain-English summaries |

## Private portable-memory settings

`bin/ai-memory-sync` has safe built-in defaults and accepts these process-level
overrides for controlled tests or machine migration. They are not secrets.

| Variable | Purpose | Default |
|---|---|---|
| `AI_MEMORY_REMOTE` | Canonical private Git remote | SSH (`git@github.com:u2giants/ai-devops-memory.git`) when an SSH key exists, else HTTPS |
| `AI_MEMORY_HUB` | Isolated private clone | `~/.cache/ai-devops-memory-private` |
| `AI_MEMORY_LOG` | Append-only status log | `~/.cache/ai-memory-sync.log` |
| `AI_MEMORY_STAMP` | Last successful round trip, used by `sync-if-stale` | `~/.cache/ai-memory-sync.last-success` |
| `AI_MEMORY_MAX_AGE_HOURS` | Maximum age before `sync-if-stale` runs a full round trip | `24` |
| `AI_MEMORY_HEALTH_STATE` | Prior health report used to show the next audit trend | `~/.cache/ai-memory-health.trend` |
| `AI_MEMORY_HEALTH_WEEKDAY` | Weekday of the weekly report registered by `ai-memory-health schedule` (Monday..Sunday) | `Monday` |
| `AI_MEMORY_HEALTH_WEEKLY_AT` | Time of that weekly report (HH:MM); the report lands in `~/.config/ai-devops/memory-health-latest.md` | `09:00` |
| `AI_MEMORY_CLAUDE_PROJECTS` | Physical `projects` path (set automatically after resolving a Windows junction) | `$CLAUDE_HOME/projects` via `bin/ai-winpath` |

Production runs reject any remote other than the canonical private repository
and prove it is private before copying machine memory: unauthenticated HTTPS
must not reach the hub, and the configured remote must. That works over SSH,
where Git Credential Manager's wincredman store cannot persist and gh OAuth is
session-isolated. Tests replace the visibility read through `ai-gh`. Test flags
are accepted only by the behavioral fixture and must never appear in machine
configuration.

On Windows, `~/.claude/projects` may be a junction to another volume (disk
housekeeping). Interactive Claude follows it; SSH sessions hit
`ERROR_UNTRUSTED_MOUNT_POINT`. `bin/ai-winpath` resolves the physical target so
sync, health, and Python tools see the same memory without a per-run override.

## Feature flags

None. There are no feature flags in this toolkit.

## Reviewer capacity checks

`config/reviewer-capacity.json` is the secret-free qualification policy for
non-generating capacity checks. The shared defaults are one request, no retry,
and a five-second maximum. Machine overrides may point
`AI_REVIEW_CAPACITY_CONFIG` at an equally strict policy and may lower
`AI_REVIEW_CAPACITY_TIMEOUT`; they may not turn an unqualified endpoint into
capacity truth. Unsupported interfaces return `unknown` without network access.
`AI_REVIEW_CAPACITY_MAX_AGE` defaults to 30 seconds. Optional
`AI_REVIEW_CAPACITY_EXPECTED_PROFILE` and `AI_REVIEW_CAPACITY_EXPECTED_MODEL`
make a supported adapter reject a result scoped to another account or model.

## Carried review questions

`AI_REVIEW_BRIEF_FILE` carries the caller's specific review question, including
the stage request supplied by `ai-model-call`. The approval pool forwards it
through the shared runner's existing prompt-file contract and includes it in
native GLM requests. It supplements the standard review instructions; source
identity, sandbox boundaries, accounting, and verdict checks remain mandatory.

Use a readable regular file containing nonempty UTF-8 text, without NUL bytes,
at most 2 MiB. The pool rejects missing, linked, non-regular, changing, or
invalid inputs before lifecycle/provider startup and captures a private snapshot
so later caller edits cannot change the question. Keep secrets and private or
licensed data out of review questions. A supplied question always requests a
fresh review; a generic passing report is never reused to answer it. Calls
without a question retain normal passing-report reuse.

## GLM coding-agent settings

The cross-platform GLM launcher reads these managed entries from
`~/.config/ai-devops/mcp.env`, seeded from `config/mcp.env.example`:

| Variable | Purpose | Default/source |
|---|---|---|
| `ZAI_API_KEY` | Coding Plan authentication. Exported as `ZHIPU_API_KEY` for OpenCode's built-in `zai-coding-plan` provider | 1Password reference only; never plaintext |
| `AI_GLM_PORT` | Loopback port for the OpenCode GLM server | `4096` |
| `AI_GLM_CALLER` | Which assistant owns the session (`mimo`, `claude`, `codex`, `zcode`, or another path-safe name) | Auto-detected from the running harness; required when detection is ambiguous |
| `AI_GLM_DIAGNOSTIC_HEALTH_TIMEOUT` | One bounded local health observation before a review. It preserves the prior launch tolerance. | `30` seconds |

The GLM model, agent, tools, and permissions are pinned in `config/opencode/`,
not in environment variables. See [glm-opencode.md](glm-opencode.md).

These settings do not alter normal Claude or Codex configuration. Change the
model or endpoint in the repo example and rerun machine setup; never hard-code
the key.

## Secret protection

Two layers keep a password or key out of the public repositories (#3981):

- **GitHub** refuses a push that holds a key it recognises (secret scanning and
  push protection, on for `popcre/ai-devops` and `popcre/shared-db` since
  2026-12-24). Do not trust this sentence; read the live setting:
  `bin/ai-secret-protection-watch`. The watchdog duty pool runs it twice a day
  and opens a `ci-red: secret-protection-setting` issue if any watched setting
  differs or cannot be read. Restore the expected setting or the duty-pool
  login's read access.
- **Our scan** (`bin/ai-public-boundary-check`) blocks the merge. The formats
  live in one file, `config/credential-patterns.tsv`, also read by
  `bin/ai-memory-sync` and `tools/memory/build-private-hub.ps1`. To add a
  format, add its line there, a generated sample in
  `tests/credential-samples.tsv`, and cover it in
  `tools/transcript_store/redact_patterns.tsv`; the suites fail until all three
  agree. A scan that could not run fails the check.

### Fork-PR contributor approval

The same watch checks for `all_external_contributors` on both public
repositories (#3984).

A weaker fork approval setting or an unreadable endpoint fails the twice-daily repository watch.

Evidence: tests/test-check-required-lists.sh

<!-- kb-decision {"id":"ai-devops.fork-approval-fork-approvals","kind":"rule","scope":"fork-approval","authority":"application","date":"2026-12-28","status":"settled","source":"docs/configuration.md#fork-pr-contributor-approval","terms":["fork PR approval","repository settings"],"bindings":["tools/ci/check-required-lists.mjs"],"includes":["A weaker fork approval setting or an unreadable endpoint fails the twice-daily repository watch."],"excludes":[],"exception_to":[],"supersedes":[]} -->

## Workflow toolkit tag

The `ci-stable-tag` workflow owns the annotated `ci-stable` tag (#3984).
It uses the same Linux and Windows proof as fleet sync and records the
previous commit, selected commit, test proof, and workflow run on the tag.
A consumer can resolve the tag with `tools/ci/resolve-toolkit-ref.sh` once
at startup and use that exact commit for every checkout in its run.

To roll back, dispatch `ci-stable-tag` in rollback mode with an earlier
passing commit from `main` and a reason. The annotation records the reason
and the commit rolled back from. Automatic advancement resumes only when a
passing commit newer than that commit is available. An explicit advance
dispatch can select a passing forward commit before then.

The ci-stable tag requires Linux and Windows proof using the fleet sync rule. After rollback, automatic advancement waits for a passing commit newer than the commit rolled back from.

Evidence: tests/test-ci-stable-tag.sh

<!-- kb-decision {"id":"ai-devops.ci-stable-workflow-toolkit-tag-workflow-toolkit-tag","kind":"rule","scope":"ci-stable-workflow-toolkit-tag","authority":"application","date":"2026-12-28","status":"settled","source":"docs/configuration.md#workflow-toolkit-tag","terms":["ci-stable","fleet sync","rollback"],"bindings":["tools/lib/tested-commit.sh","tools/ci/ci-stable-tag.sh"],"includes":["The ci-stable tag requires Linux and Windows proof using the fleet sync rule. After rollback, automatic advancement waits for a passing commit newer than the commit rolled back from."],"excludes":[],"exception_to":[],"supersedes":[]} -->

## Changing configuration

1. Edit the real file directly: `sudoedit /etc/ai-devops/models.env` (or
   `server.env`). Changes take effect on the next script run.
2. If you add a **new** variable, also add it to the matching
   `config/*.env.example` and to this doc, so fresh installs get it.
3. Never edit the `*.env.example` files with real per-machine values, and never
   commit a real `.env`.

Preview and validate a migration without changing the machine:

```bash
ai-config-migrate --dry-run
```
