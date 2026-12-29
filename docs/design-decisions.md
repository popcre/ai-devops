---
summary: Reasoning for each deliberate quirk of the toolkit - looks like, actually, why, do not change.
kind: spec
status: current
read-when: Before changing or removing a behavior that looks like a bug
---

# Design decisions: intentional quirks and non-obvious choices

**Owner:** this file owns the full "looks like / actually / why / do not change"
reasoning for every deliberate oddity in this toolkit. `AGENTS.md` carries only a
one-line warning per item plus a link here.

**Open this file when** you are about to change, "fix", simplify, or remove one of
the behaviors listed in the `AGENTS.md` "Intentional quirks" table, or when a
behavior looks like a bug and you want to know whether it is deliberate.

Moved out of `AGENTS.md` on 2026-08-12 by step 5 of
[`plan_context-engineering-consolidation.md`](archive/plan_context-engineering-consolidation.md).
Nothing was reworded in the move.


## Config lives in /etc, not in the repo

Looks like:
The scripts read `/etc/ai-devops/models.env` and `server.env`, but those files
are nowhere in the repo — only `*.env.example` are here.

Actually:
`install.sh` copies the examples into `/etc/ai-devops/` **only if the real file
does not already exist**, so machine-local edits are never clobbered by a repo
pull or re-install.

Why:
Keeps the repo safe to publish privately with zero secrets, and lets each server
tune model CLI flags without touching git.

Do not change because:
Committing real `.env` files would leak machine-specific config and risk secrets;
having scripts read from the repo would make `update.sh` overwrite local tuning.

edge-dev4 runner status uses the shared Git note refs/runner-status/edge-dev4 instead of per-repo variables.

Evidence: plan_heartbeat-shared-note.md

<!-- kb-decision {"id":"ai-devops.runner-heartbeat-shared-note-shared-runner-heartbeat-note","kind":"incident","scope":"runner-heartbeat-shared-note","authority":"application","date":"2026-12-19","status":"settled","source":"docs/design-decisions.md#config-lives-in-etc-not-in-the-repo","terms":["edge-dev4 heartbeat","refs/runner-status/edge-dev4"],"bindings":["plan_heartbeat-shared-note.md"],"includes":["edge-dev4 runner status uses the shared Git note refs/runner-status/edge-dev4 instead of per-repo variables."],"excludes":["Do not bypass fail-closed checks or compare Windows paths as raw strings."],"exception_to":[],"supersedes":[]} -->

Always compare file-system paths with ai_same_path from tools/lib/path-identity.sh instead of raw string equality on Windows Git Bash.

Evidence: tools/lib/path-identity.sh

<!-- kb-decision {"id":"ai-devops.path-identity-git-bash-git-bash-path-identity-helper","kind":"incident","scope":"path-identity-git-bash","authority":"application","date":"2026-12-19","status":"settled","source":"docs/design-decisions.md#config-lives-in-etc-not-in-the-repo","terms":["ai_same_path","path-identity.sh","Git Bash paths"],"bindings":["tools/lib/path-identity.sh"],"includes":["Always compare file-system paths with ai_same_path from tools/lib/path-identity.sh instead of raw string equality on Windows Git Bash."],"excludes":["Do not bypass fail-closed checks or compare Windows paths as raw strings."],"exception_to":[],"supersedes":[]} -->

tools/repo_knowledge/boundary.py recognizes Git ucrt64 layout while keeping Bash confined inside the Git installation and failing closed for unknown layouts.

Evidence: tools/repo_knowledge/boundary.py

<!-- kb-decision {"id":"ai-devops.boundary-ucrt64-layout-windows-git-ucrt64-boundary-layout","kind":"incident","scope":"boundary-ucrt64-layout","authority":"application","date":"2026-12-19","status":"settled","source":"docs/design-decisions.md#config-lives-in-etc-not-in-the-repo","terms":["ucrt64","boundary.py","Windows Git Bash"],"bindings":["tools/repo_knowledge/boundary.py"],"includes":["tools/repo_knowledge/boundary.py recognizes Git ucrt64 layout while keeping Bash confined inside the Git installation and failing closed for unknown layouts."],"excludes":["Do not bypass fail-closed checks or compare Windows paths as raw strings."],"exception_to":[],"supersedes":[]} -->

ai-kb brief defaults to local hybrid search with --engine direct rollback and keeps --reviewer strictly on direct lookup.

Evidence: tools/repo_knowledge/context.py

<!-- kb-decision {"id":"ai-devops.ai-kb-hybrid-default-rollback-ai-kb-hybrid-default-with-direct-rollback","kind":"incident","scope":"ai-kb-hybrid-default-rollback","authority":"application","date":"2026-12-19","status":"settled","source":"docs/design-decisions.md#config-lives-in-etc-not-in-the-repo","terms":["ai-kb brief","hybrid default","direct rollback"],"bindings":["tools/repo_knowledge/context.py"],"includes":["ai-kb brief defaults to local hybrid search with --engine direct rollback and keeps --reviewer strictly on direct lookup."],"excludes":["Do not bypass fail-closed checks or compare Windows paths as raw strings."],"exception_to":[],"supersedes":[]} -->

A native Windows process that starts Git Bash must double-quote arguments holding brackets, braces, wildcards, tildes or quotes, because Git Bash expands unquoted ones itself and can crash with exit 139. A Git Bash child killed by a signal exits with a multiple of 256, which the calling shell reads as success. The process supervisor handles both.

Evidence: bin/ai-process-supervisor

<!-- kb-decision {"id":"ai-devops.windows-git-bash-arguments-starting-git-bash-from-a-native-windows-process","kind":"incident","scope":"windows-git-bash-arguments","authority":"application","date":"2026-12-24","status":"settled","source":"docs/design-decisions.md#config-lives-in-etc-not-in-the-repo","terms":["ai-gh timed call crash","Segmentation fault","exit 139","AI_GH_DEADLINE_SECONDS"],"bindings":[],"includes":["A native Windows process that starts Git Bash must double-quote arguments holding brackets, braces, wildcards, tildes or quotes, because Git Bash expands unquoted ones itself and can crash with exit 139. A Git Bash child killed by a signal exits with a multiple of 256, which the calling shell reads as success. The process supervisor handles both."],"excludes":[],"exception_to":[],"supersedes":[]} -->

## Model CLI flags are configurable, not hard-coded

Looks like:
The shipped Claude Opus 5 and Codex/GPT-5.6 commands are very specific and may
need adjustment as the installed CLIs evolve.

Actually:
These are versioned safe defaults migrated into `/etc/ai-devops/models.env`.
Machine-specific adjustments remain possible, but the wrappers refuse changes
that remove the required model, tool, sandbox, permission, or reasoning guards.

Why:
The `claude`/`codex` CLIs evolve; hard-coding flags would break on some machines.

Do not change because:
Removing the indirection would force a code edit on every machine whose CLI
flags differ; removing validation would make configuration a safety bypass. See
[`model-setup.md`](model-setup.md).

## Fable is deliberately absent

Looks like:
A planning/final-review model slot with no "Fable" option, even though earlier
drafts of this workflow mentioned it.

Actually:
Fable is intentionally **not used**. Planning uses Codex/GPT-5.6 at medium
reasoning; independent review and final sign-off use Claude Opus 5.

Why:
Fable is being removed from the subscription plan.

Do not change because:
Re-introducing Fable would reference a retired workflow. Preserve the current
Codex planning and Claude Opus 5 approval roles.

## `codex-cli` MCP uses Codex's own `mcp-server`, not a third-party wrapper

Looks like:
A third-party npx package (`@cexll/codex-mcp-server`) would give more tools, so
using Codex's own server is a downgrade.

Actually:
`bin/setup-machine.ps1` (Windows) and `bin/setup-secrets.sh` (Ubuntu) wire
`codex-cli` to the **absolute** codex binary + `mcp-server`. That exposes exactly
two tools — `codex` (prompt, model, sandbox, approval-policy, cwd, config,
base/developer-instructions) and `codex-reply` (thread continuation, which the
wrapper does not appear to offer at all). Verified end-to-end 2026-07-16: a
`tools/call` with `sandbox=workspace-write` really writes files.

Why:
No third-party supply chain and no `npx` download in the hot path; version-locked
to the CLI it ships with; and — decisively — a wrapper *shells out to* `codex`
resolved from PATH, which re-introduces the junction bug below. Pinning the
absolute binary cannot resolve to the wrong codex.

Do not change because:
Swapping back to a wrapper reintroduces both the supply-chain surface and the
PATH-resolution failure. The trade-off was made knowingly: we gave up the
wrapper's `changeMode`/`fetch-chunk`, `batch-codex` and `brainstorm` tools, all of
which are reproducible by prompting the native `codex` tool.

## `ai-devops doctor` runs Codex for real instead of asking `--version`

Looks like:
`doctor` should just check that `codex` exists and answers `--version` — cheap and
fast, like every other liveness check.

Actually:
`check_codex_sandbox()` creates a temp dir, runs a real
`codex exec --sandbox workspace-write`, and asserts the file exists. It costs a
real (small) model call and a few seconds.

Why:
On 2026-07-16 a machine had codex passing `--version`, passing
`codex login status`, and exiting 0 — while **every** sandboxed write silently
failed and `codex exec` changed nothing. A `--version` probe is structurally
incapable of seeing that failure mode. Presence is not capability; only exercising
the capability proves it.

Do not change because:
Reverting to a `--version` check restores a green light over a broken tool, which
is worse than no check at all. If the cost matters, gate it behind a flag — do not
delete it.

## `ai-install-skills` installs but never prunes — orphans live forever

Looks like:
`bin/ai-install-skills` syncs `skills/claude/` to `~/.claude/skills`, so a machine's
skill set should mirror the repo.

Actually:
It only ever `rm -rf`s the specific skill names it is **about to copy**, then copies
them. A skill directory on the machine with **no counterpart in the repo is never
touched**. Verified 2026-07-16 on `hetz`: `/home/ai/.claude/skills` held 21 skills —
the repo's 18 plus 3 orphans (`codex-consult`, `codex-code-review`,
`codex-plan-review`, all dated 2026-07-04) that have **never existed in this repo**.
`codex-consult` is actively broken: it shells out to a `codex-consult` binary that
is not on PATH.

Why:
The one-way repo→machine copy is deliberate (a local edit must never be captured
back). Pruning was simply never implemented — nobody noticed, because an orphan
fails only when a session actually triggers it.

FIXED 2026-08-03 — orphans are now pruned automatically:
Both installers stamp every skill they lay down with a `.ai-devops-managed`
marker file, and on each run move any marked skill the repo no longer ships into
`<client>/skills-quarantine/`. So retiring a skill is just "delete it from
`skills/` and commit" — it leaves every machine on that machine's next sync,
with no per-name special case. Nothing is deleted, and re-running is safe.

The marker is what makes a blind prune safe, and it must stay: skill roots also
hold skills ai-devops does **not** own — Codex ships its own `playwright` skill
with its own LICENSE/NOTICE, and an earlier "prune anything not in the repo"
draft would have quarantined it. Unmarked directories are never touched.
`config/retired-skills.txt` is a one-time migration list for skills installed
before markers existed (only `synology-sharesync-stuck-triage`); nothing new
should ever be added to it. `--keep-orphans` (Bash) opts out. The old
`--migrate-obsolete` / `-MigrateObsolete` flags are accepted as no-ops.

Still true: treat "the skill is installed" as **no evidence** it came from the
repo — a hand-authored local skill has no marker and survives pruning, so when a
machine behaves oddly, still diff `ls ~/.claude/skills` against `ls
skills/claude/`. Repo-owned cross-client skills live under `skills/shared/` and
install into both Claude and Codex.

EXTENDED 2026-08-13 — the update itself no longer destroys local work:
Until this date the copy step was `rm -rf <installed skill>` followed by a fresh
copy, so **any file added inside a managed skill directory was deleted without a
word** on the next sync. Both installers now classify before writing (absent,
identical, update, local-edits, unmanaged), copy only the files that actually
changed, never delete a file the repo does not ship, and copy anything they are
about to overwrite that held hand edits into `<client>/skills-backup/<name>`.
The marker carries a SHA-256 per installed file, which is the only way to tell a
hand edit from an ordinary source update; markers written before this carry no
hashes, so a differing skill under a legacy marker is assumed edited and backed
up rather than silently replaced. Full behavior table: `docs/deployment.md`.

## `codex exec resume` takes different flags from `codex exec`

Looks like:
`resume` is `exec` plus a session id, so the flags carry over.

Actually:
`codex exec resume` **rejects** `-s/--sandbox`, `-C/--cd`, and `--color`
(`error: unexpected argument '-s' found`). Verified against codex-cli 0.144.5 on
2026-07-16. It does accept `-c`, `-m`, `-o`, `--json`, `--last`. To resume
read-only, pass `-c sandbox_mode="read-only"` and `cd` to the repo first.

Why:
Upstream CLI surface; nothing we control.

Future sessions should:
Copy `exec` flags onto `resume` and it fails immediately and loudly — which is the
good case. The dangerous case is the sandbox: a mistyped `-c` key does **not**
error, it silently falls back to the config default. Always confirm the run header
prints `sandbox: read-only`. Prefer the explicit session id (the header of the
first run prints `session id: <uuid>`) over `--last`, which silently picks the
newest session for the cwd and can grab the wrong one.

## Reviews are read-only by design

Looks like:
`ai-codex-review` gathers a full diff and prompt but never applies changes.

Actually:
Review stages (plan/diff/security/visual/final) are strictly read-only — they
save a Markdown report under `.ai/reviews/` and print the path. They never
commit, push, merge, or delete.

Why:
Separation of duties: implementation stages write code; review stages only judge
it. This keeps an independent check in the loop.

Do not change because:
Letting a review stage edit code would collapse the safety gate the workflow
exists to provide.

## The MCP secret launcher caches; it must not re-resolve per launch

Looks like:
`~/.config/ai-devops/mcp-launch.cmd` just runs an MCP server with secrets.

Actually:
It calls `bin/mcp-secret-launch.ps1`, which resolves all `mcp.env` `op://`
references **once** behind a machine-wide mutex and reuses a 15-minute
DPAPI-encrypted cache (`mcp-secrets.dpapi.json`). It does **not** run
`op run --env-file` on every launch. `$CommandArgs` is declared
`[Parameter(Position = 0, ValueFromRemainingArguments = $true)]`, and the
generated `.cmd` files pass `%*` with **no `--` separator**.

Why:
5 machines share one 1Password service account with a per-hour request cap. A
per-launch `op run` resolving ~11 refs × every window/server/subagent overran the
cap and locked the account (see the 2026-07-23 incident). The cache makes it
≤1 refresh / 15 min / machine. `Position = 0` forces `-Url`/`-SecretRef` to bind
by name only so a Stdio child's leading `cmd /c` is not swallowed; `--` is omitted
because `pwsh -File` mis-parses it as an empty parameter name.

Do not change because:
Re-introducing a per-launch `op run`, removing `Position = 0`, or re-adding `--`
each independently reproduces a real outage. Full detail:
[`mcp-1password-rate-limit-hardening.md`](mcp-1password-rate-limit-hardening.md).

## The isolated memory hub must enable Git long paths before checkout

Looks like:
The main `ai-devops` checkout has `core.longpaths=true`, so every Git operation
on Windows should support paths longer than 260 characters.

Actually:
`bin/ai-memory-sync` works in a separate clone at
`~/.cache/ai-devops-memory-private`. The clone targets only the private
`u2giants/ai-devops-memory` repository. Git settings stored in the public checkout do not
apply there. Claude local-agent transcripts can produce paths over 400
characters. New hub clones therefore pass `-c core.longpaths=true` to
`git clone` before checkout, and existing hub clones set the same local config
before fetch/reset.

Why:
On 2026-07-27 the hidden clone failed to create a 409-character transcript path.
The old script did not check the reset result, continued against a partial
checkout, and printed misleading memory-copy messages.

Do not change because:
Setting long-path support after clone is too late for the first checkout.
Every destructive reset in this script must also fail closed; otherwise a
damaged hidden clone can look healthy. Regression coverage:
`tests/test-ai-memory-sync.sh`.

## A memory that one side extended is an update, not a conflict

Looks like:
Two machines that hold different bytes for one memory disagree, so the safe
choice is to preserve both copies under distinct names.

Actually:
`bin/ai-sync-memory` compares non-blank line sets. When one copy contains every
line from the other plus more, the longer copy is the update and replaces the
shorter one. Only a genuine divergence, where each side has lines the other
lacks, creates a machine-labelled fork.

Why:
The former fork-on-any-difference rule turned ordinary cross-machine edits into
new files. Their index lines were repeatedly appended until memory indexes grew
beyond the amount Claude loads, making otherwise-preserved entries invisible.

Do not change because:
Returning to byte-only conflict detection recreates that growth. The index
union must retain only the first occurrence of each entry, batch forgets must
remain transactional, and disposable worktrees, scratchpads, and temporary
folders must stay excluded from the published project set.

## MEMORY.md index entries merge by target file, not by line text

Looks like:
Union every index line whose exact text is new.

Actually:
`bin/ai-sync-memory` keys each index entry by the memory file it points at
(the `](target.md)` link target). One line per file. When the hub already
lists a target, the hub's wording wins and a machine's differently worded
line for the same target is dropped. A line for a target the hub does not
list is a genuinely new memory and is still added. Tombstoned or missing
targets are never re-added. After a sync the two indexes converge.

Why:
Line-text union re-added every stale wording after a hub consolidation.
vps2 re-grew a 4KB popdam index to 11KB on its first sync after
consolidation; al8960ofc and edge-dev pushed 19–25KB ai-devops indexes until
the 12KB health gate blocked sync. `forget --prune-index` only dedupes the
hub copy; the next machine sync put the lines back.

Do not change because:
Matching by line text recreates the re-growth. The hub's wording must stay
authoritative for any target it lists. Health-gate limits (12KB / 200 lines)
and the secret-pattern and privacy checks stay as they are.

An index over those limits is compacted in the hub before the health gate
(filler and cut-off descriptions dropped, `name--host.md` entries folded onto
the `name.md` entry as ` [+host](name--host.md)`), keeping every link target.
The merge counts every target on a hub line as listed, so folded machine copies
are never re-added as their own lines. Only an index still over the limits
after that fails the gate (2026-12-15).

## Routine memory sync runs at most once a day

Looks like:
Every dotfiles sync should perform a full private-memory round trip so every
machine is always current.

Actually:
`bin/ai-memory-sync sync-if-stale` records each successful round trip and exits
without network work when the last success is newer than
`AI_MEMORY_MAX_AGE_HOURS` (24 by default). Plain `sync` remains available when
memory is the purpose of the run or another machine needs a new fact promptly.

Why:
A full round trip performs a fetch, reset, union, privacy checks, health checks,
and a conditional push for data that normally changes only a few times a week.
Repeating it during every routine dotfiles sync adds delay without improving
correctness.

Do not change because:
Removing the age gate restores that avoidable delay; removing the explicit
`sync` escape hatch can strand a new fact for up to a day. The health audit's
trend state must remain available so renewed index growth is visible before the
health limit blocks synchronization.

## Investigation mode is advisory and must not reuse formal review

Looks like:
Giving reviewers shell and internet should just turn the existing review
command into a capable mode, or ship with a CLI upgrade.

Actually:
Parent #253 Option B adds a separate `investigate` command. Formal review stays
structurally read-only. GLM reuses existing implement isolation; Muse needs a new capable agent. Investigation reports must say
`INVESTIGATION — ADVISORY, NOT FORMAL APPROVAL`. CLI upgrades are out of this
plan. Children are independent after Step 0. Muse Spark agreed with this
correction on 2026-09-16 (`VERDICT: AGREE`, no material objections).

Why:
Read-only reviewers cannot run tests, so they guess. Converting the judge into
a capable mode would destroy independent approval. Bundling upgrades with the
new command made every original child too big. Owner 2026-09-03 and 2026-09-16.

Do not change because:
A future session that widens formal review, aliases GLM `implement` (which
forbids the network), or waits for Muse on a GLM OpenCode upgrade would undo the locked split. Plan:
[`plan_reviewer-investigation-mode-option-b.md`](../plan_reviewer-investigation-mode-option-b.md).

## `ai-muse` caller is the actual current client

Looks like:
The ask-muse skill examples only list `AI_MUSE_CALLER=claude` or `codex`, so
another client (ZCode, MiMo, Antigravity) cannot start Muse.

Actually:
`bin/ai-muse` accepts any `name_ok` caller. On 2026-09-16 a non-Claude,
non-Codex session completed Muse Spark session `253-plan-opinion` under its
own caller name. Never impersonate Claude or Codex to satisfy the examples.

Why:
Caller identity keys the session record. Reusing another client's value
collides conversations.

Do not change because:
A session that sets `claude` or `codex` when it is neither can attach to or
collide with that client's Muse sessions.


## Intentional quirks and non-obvious decisions

### Networking-only machine classes

Looks like:
Any hostname can take the full toolkit install.

Actually:
`edge-alien`, `edge-runn-envy`, and `edge-runn-xps` receive networking only
(SSH key, SSH config, hostnames, Tailscale).

Why:
They are not development machines; installing the toolkit on them has caused
repeated real damage.

Do not change because:
A new session that "helpfully" installs there recreates the incident. Check the
hostname first. Full rule: [`docs/deployment.md`](deployment.md) § Machine classes.

### Canonical checkout is landing-only

Looks like:
`C:\repos\ai-devops` or `/worksp/ai-devops` is a normal editable clone.

Actually:
Write-capable work uses a fresh worktree at current upstream. The canonical
checkout is for landing, installation, and recovery only.

Why:
Concurrent AI sessions destroy each other's uncommitted work when they share
one dirty tree (see [`docs/critical-incidents.md`](critical-incidents.md)).

Do not change because:
Shared-editing in the landing checkout is how sessions lose work with no merge
to recover it.

### Installation is the deployment

Looks like:
This repo needs a product deploy pipeline.

Actually:
`install.sh` / `update.sh` / candidate-worktree `update.sh` with reviewer
APPROVE **is** the deployment path. There is no app runtime to roll out.

Why:
The deliverable is a working multi-model toolkit on a machine.

Do not change because:
Inventing a product deployment path would describe a system that does not exist.

### `HANDOFF.md` is a static pointer

Looks like:
One shared handoff document that each session rewrites at closeout.

Actually:
Root `HANDOFF.md` never changes. Each session writes exactly one write-once
file under `HANDOFF.d/` and deletes it when that workstream is proven done.

Why:
Concurrent sessions rewriting one file silently drop work.

Do not change because:
A shared mutable handoff or `merge=union` reintroduces silent corruption. See
[`templates/system/handoff-standard.md`](../templates/system/handoff-standard.md).

### Config lives outside the repo

Looks like:
Runtime settings belong in committed config.

Actually:
`config/*.env.example` is committed; real `models.env` / `server.env` live under
`/etc/ai-devops/` on each machine and are never committed.

Why:
This repo is public; real env files and secrets must stay out of it.

Do not change because:
Committing a real `.env` is a credential leak.

More quirks (read-only reviews, MCP secret launcher caching, install-skills
never pruning, dual Muse engines, and others):
[`docs/design-decisions.md`](design-decisions.md).
