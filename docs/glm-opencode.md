---
summary: Architecture and operations of ai-glm, persistent GLM sessions on OpenCode with Z.ai.
kind: living
status: current
read-when: Running or fixing ai-glm GLM sessions
---

# GLM on OpenCode — architecture, operations, migration

`ai-glm` gives Claude and Codex **named, persistent GLM sessions**. A session remembers
everything said in it, survives a server restart, and keeps its prefix warm so Z.ai can
serve most of the context from cache.

It replaces `ai-glm-agent`, which ran GLM inside a Claude Code child process with
`--no-session-persistence` — every call was a brand-new conversation.

- Qualified OpenCode version: **1.18.12**, qualified 2026-08-03 on Hetz.
- Qualified provider/model: **`zai-coding-plan` / `glm-5.4`** (Z.ai Coding Plan), effort variant **`high`** (not `max`).
- Last commit containing the old harness: recorded in the migration PR.

---

## 1. Architecture

```
Claude or Codex
  → ask-glm skill
  → ai-glm                        (the only supported interface)
  → 127.0.0.1:4096                (OpenCode server, systemd USER service, HTTP Basic)
  → named OpenCode session        (agent glm-review or glm-implement, model pinned)
  → Z.ai Coding Plan
  → GLM-5.4
```

### Why OpenCode, and why Claude Code was removed

The requirement was a conversation that lives across calls. Claude Code was being used as
a headless host with session persistence explicitly disabled, so it could never satisfy
that. OpenCode has a documented session API (create, prompt, message, fork, diff, revert,
abort, delete), runs headless on loopback, and already tracks a git snapshot per message.

### Trust boundaries

| Boundary | Control |
|---|---|
| Network | Server binds `127.0.0.1` only. `ai-glm doctor` fails if anything else is listening on the port. |
| Local users | HTTP Basic from `~/.config/ai-devops/opencode/server-password` (0600). Unauthenticated requests get 401. |
| GLM → your files (review) | The `glm-review` agent has **no** write, edit, patch, or bash tool. |
| GLM → your files (implement) | A throwaway CLONE with its git remote removed, created and destroyed inside one command. |
| GLM → the network / your remote | Review agent has no bash tool. Implement has one, but its sandbox has no remote to push to. `webfetch: false` on both. |
| Secrets | Key resolved from 1Password at exec time; never in a unit file, argv, log, report, or git. |

### What actually enforces read-only

Measured on 1.18.12, and this is the single most important implementation fact:

- The **session-creation `permission` array does nothing.** A session created with
  `edit`/`write`/`bash` denied still let GLM edit a file.
- The **agent-file `permission:` map for bash does nothing either.** An agent with
  `permission.bash: {"git push*": deny, "curl*": deny, "*": allow}` executed
  `git push origin HEAD` and `curl https://example.com` without a prompt or a refusal.
- The **agent-file `tools:` map is the only thing that works.** Setting
  `bash: false, write: false, edit: false, patch: false` genuinely removes those tools;
  GLM reports it does not have them and refuses.

Consequence, and this is the design's load-bearing decision:

- `glm-review` runs with `bash: false`. It genuinely cannot run anything. If a review
  needs a command run, the calling agent runs it and pastes the output.
- `glm-implement` runs with `bash: true` so GLM can actually build and test its own work.
  That is only safe because its sandbox is a **clone with the remote removed**, not a
  `git worktree`. A worktree shares the parent's `.git`, and therefore its remotes, so
  `git push` from inside one reaches the real GitHub. Measured: an agent denying
  `git push*` and `curl*` ran both without a prompt. **The deny map is not a control.
  The absence of a remote is the control.**

### Prompt caching

Every assistant message carries
`tokens: {input, output, reasoning, cache: {read, write}}`. `cache.read` is recorded in
each report under `.ai/reviews/`. Values in the low thousands are routine on a warm
session, and caching survived a server restart in testing. This is measured, not assumed;
there is deliberately no separate cache-measurement subsystem.

---

## 2. Windows

GLM runs locally on Windows too. There is one implementation, not two: the
security-critical launcher and the `ai-glm` client are the same bash scripts used on
Ubuntu. Only the service manager differs (Scheduled Task instead of systemd), and
`ai-glm doctor` / `ai-glm server` detect the platform and check the right things.

Albert never opens Git Bash. `ai-glm` is on the PATH and the syntax is identical to
Ubuntu.

**Not on t16** (owner ruling 2026-12-24): t16 no longer needs GLM. Its failing GLM
server is left as it is; do not repair, rekey or check it.

`bin/setup-machine.ps1` runs this automatically, so a normal machine setup needs no
extra step. To install or repair GLM on its own:

```powershell
cd C:\repos\ai-devops
git pull
.\bin\setup-opencode-glm.ps1
.\bin\install-machine-tools.ps1
```

`setup-opencode-glm.ps1` installs its own prerequisites via winget (Git for Windows, Node.js LTS, the
1Password CLI, jq) rather than asking anyone to install them by hand. Do **not** run it
elevated; everything lands in the user profile.

It then installs the pinned OpenCode build, copies the canonical config and agents,
generates a loopback-only server password restricted to that user account, writes the
launcher, and registers the
`AiDevOps-OpenCodeGlm` scheduled task that starts the server at logon.

After that the command is the same as on Ubuntu, from a new PowerShell window inside
any repository:

```powershell
ai-glm doctor
ai-glm new my-review --prompt-file brief.md
```

`install-machine-tools.ps1` installs `ai-glm` like every other tool: one launcher for
Git Bash and one `.cmd` that runs the same bash script through Git Bash.
It passes arguments straight through rather than re-parsing them as one string, so
prompts containing spaces or quotes survive. Nobody needs to open Git Bash.

`ai-glm server status|start|stop|restart` is cross-platform. The direct PowerShell
equivalents are:

```powershell
Start-ScheduledTask   -TaskName AiDevOps-OpenCodeGlm
Stop-ScheduledTask    -TaskName AiDevOps-OpenCodeGlm
Get-ScheduledTaskInfo -TaskName AiDevOps-OpenCodeGlm
```

The generated service wrapper owns bounded crash recovery: three retries, one minute
apart, then a loud failure. Each attempt is itself bounded by
`AI_GLM_ATTEMPT_TIMEOUT` (default 1500s — a loaded cold boot's directory refresh
has measured up to 25 minutes, and killing a legitimately booting server is the
failure this wrapper exists to prevent); a timed-out attempt is killed as a full
process tree, including any wedged `op run` secret-resolution child, before the
retry. A healthy OpenCode listener that predates the task lets the task exit 0
without owning it; a foreign holder of the port is a loud fatal. Task Scheduler's
native restart setting was removed after a
controlled 2026-08-09 test showed that Git Bash translated a killed native OpenCode
child to `0x8007007F`/127 and Task Scheduler recorded completion without retrying. The
wrapper now remains the task process and keeps `server.log` below 1 MiB with one prior
copy. An explicit task stop is intentional and is not auto-restarted; use
`ai-glm server stop` to clear a wedged task (state Running, nothing answering) and
`ai-glm server start` to recover it. `start` succeeds only after the loopback
health endpoint answers within the bounded readiness window; scheduling the task
alone is not reported as success.

Windows notes:
- `HOME` must be the local profile. A roaming `Z:` home would send the install to a
  network drive nothing reads back; the installer uses `%USERPROFILE%` for that reason.
- The password file is locked to your user account with an explicit ACL, which is the
  NTFS equivalent of `chmod 600`.
- SSH to the Ubuntu host still works and is unchanged. Use whichever is closer to the
  repository you are actually editing.

Windows GLM setup compares the generated service script with the installed copy. An unchanged wrapper needs no write. If the task is running and a wrapper change is needed, setup stops the task, verifies the launcher, replaces the wrapper and starts the task. A failed refresh retains the previous wrapper and attempts to restart its task.

Evidence: tests/test-setup-opencode-glm.ps1

<!-- kb-decision {"id":"ai-devops.windows-glm-wrapper-refresh-refreshing-the-windows-glm-service-wrapper","kind":"rule","scope":"windows-glm-wrapper-refresh","authority":"application","date":"2026-12-28","status":"settled","source":"docs/glm-opencode.md#2-windows","terms":["Windows GLM","AiDevOps-OpenCodeGlm"],"bindings":["bin/setup-opencode-glm.ps1"],"includes":["Keep an unchanged wrapper and replace a changed wrapper only after stopping a running task."],"excludes":["Do not overwrite a service wrapper that Git Bash still holds open."],"exception_to":[],"supersedes":[]} -->

---

## 3. Operations

Start a debate:
```bash
cd /worksp/shared-db
ai-glm new sample-status-review --prompt-file /tmp/brief.md
```

Continue it (this is the point — do not start a new session per question):
```bash
ai-glm ask sample-status-review --prompt-file /tmp/next.md
```

From Codex, set the caller so the two agents keep separate sessions:
```bash
AI_GLM_CALLER=codex ai-glm new sample-status-review --prompt-file /tmp/brief.md
```

Everything else:
```bash
ai-glm list                     # review sessions and one-shot implementation jobs
ai-glm show <name>              # safe session/job metadata and terminal evidence
ai-glm transcript <name>        # full ordered conversation
ai-glm diff <name>              # OpenCode's own diff for the session
ai-glm abort <name>             # stop the exact active review or implementation turn
ai-glm delete <name>            # clear a review or a terminal implementation record
ai-glm prune                    # delete review sessions idle past retention (default 24h)
ai-glm doctor                   # full PASS/WARN/FAIL check, nonzero on failure
ai-glm server status|start|stop|restart
```

On both Windows and Ubuntu, `server start` and `server restart` return success
only after bounded health proof. The readiness window is `AI_GLM_SERVER_START_TIMEOUT`
— 150s on Windows (a cold boot re-checks every registered review directory and
runs 1–2 minutes), 30s elsewhere. A start issued while the scheduled task is
already mid-boot waits for that boot instead of issuing a no-op `//Run`. A launch
that never becomes ready is nonzero,
prints service/task diagnostics, and names `doctor` plus `server status` as the
next checks.

Named session creation is locked across the full check, server create, and local
metadata write. Two same-name calls cannot create an untracked duplicate. On Windows,
restart waits up to 30 seconds for loopback port 4096 to become free, starts the task
only after proof, and then waits for health instead of relying on a fixed sleep.

Review sessions are retired automatically. Each review owns a private sandbox that
OpenCode registers as a project directory, and OpenCode 1.18 re-checks every
registered directory on the thread that answers HTTP whenever a new review directory
boots. Governed reviews never call `delete`, so by 2026-09-11 edge-dev held ~400 of
them and `/global/health` stopped answering for minutes at a time (median refresh
0.8s under 50 directories, 12s over 300, peaks of 25 minutes under concurrency).
`ai-glm new` now first retires up to `AI_GLM_PRUNE_BATCH` (5, a positive whole
number) review sessions idle longer than `AI_GLM_REVIEW_RETENTION_HOURS` (24), and
`ai-glm prune` retires the whole backlog. `doctor` only reports how many idle reviews
remain: it runs inside the governed-review preflight (60s), which a prune pass overran
(popcre/shared-db PR 3243, 2026-09-18). The same rule covers implementation-job
dead-owner reconciliation: `doctor` only reports how many open implementation job
records may need it, and the reconcile sweep runs in `ai-glm prune` under its own
budget, never inline in the check path (#1183 child 5). Which records are due is decided by one jq
pass over all records, not several spawns per record; anything that pass cannot read
falls back to the per-record check. The batch is small on purpose: OpenCode boots a session's
directory instance to delete it (about a second each), so a large batch would slow the
review that triggered it. A retired review loses its server session, sandbox and record,
exactly like `delete`. Idle means no activity, poll, provider progress or turn start in
the window; a locked session is never touched (prune does not reclaim locks, even a dead
owner's), and retention must exceed the turn timeout. A review sandbox is named by
repository and session name, not caller, so prune leaves it alone while another caller's
same-name session holds its lock (the whole review is kept) or still has a record (only
this caller's session and record go). That final decision is made while holding the
sandbox's own build lock, which every snapshot build needs, so a same-name session
cannot start in between. The lock and checks come before the server session is deleted:
a sandbox being built leaves session and record untouched for a later prune, and once the
session is deleted its record always goes (a sandbox that will not delete stays until an
unbounded `ai-glm prune`), so prune never strands a record without its session. An interrupt is held
until the item in hand is finished under its build lock, then prune stops and releases
the lock, so an interrupt never strands a record or deletes unguarded. The orphan sweep leaves every
sandbox alone while any session record cannot be read, since that record may own one.
A sandbox whose review evidence is not reconciled (for example one made before evidence
ownership was recorded) is never removed: its session, record and sandbox are all kept and
named in the warning, because the record is the metadata that
`ai-reviewer-issue evidence reconcile-sandbox` needs.
Nothing is pruned while the server is down. The first backlog clear on edge-dev removed 401 reviews; `/global/health` kept
answering throughout (median 0.5s, slowest 11.5s over 18 samples).
Do not fix a health stall by raising health timeouts; check `ai-glm list` size first.

Scoped implementation:
```bash
ai-glm implement fix-token-rotation --prompt-file /tmp/task.md
# writes .ai/reviews/glm-fix-token-rotation-<ts>.patch, then:
git apply --check "$patch" && git apply "$patch"
```

Implementation is one-shot, but it is no longer invisible. Before it creates a clone,
`ai-glm` writes a private versioned record with state `starting` and holds the
repository-plus-caller-plus-name lock through terminal cleanup. The record adds only the
exact canonical clone and OpenCode session ID as those resources are created. `list` and
`show` therefore remain truthful while the wrapper runs in another shell.

`abort <name>` first records `abort-requested`, then targets only the recorded OpenCode
session. It never deletes a clone from the control process. The original owner records
the observed result as `completed`, `failed`, or `aborted`, removes its exact remote-less
clone and disposable server session, and retains the terminal record with artifact and
cleanup evidence. Completion wins an abort race if a valid patch already completed.

If strict completion is not proven because of an abort, timeout, usage limit, provider
or service failure, or safely rejected permission, the owner checks the clone before
cleanup. Changed work is exported as a binary `.incomplete.patch` plus adjacent
`.incomplete.md` report and the command remains nonzero. No-change failures create no
empty patch. These artifacts explicitly say INCOMPLETE and are never applied
automatically. Only a durable-export failure preserves the exact validated clone, with
loud recovery instructions. `show` reports a bounded outcome such as
`usage-limit-partial` or `permission-failed-no-changes`; in-progress usage is pending
and failed usage is unavailable, never a misleading zero.

Terminal records require explicit `delete <name>` before that name can be reused. Delete
refuses active jobs and any record whose clone still exists. `ask`, `transcript`, and
server `diff` reject implementation records because their disposable clone and server
session do not form a persistent conversation. A missing patch still does not prove a
job never started; check `ai-glm list` and `ai-glm show <name>`.

### Diagnosing

`ai-glm server start` and `ai-glm server restart` return success only after the
authenticated HTTP health endpoint answers. Both Windows Task Scheduler and
Linux systemd launch are followed by the same bounded readiness check. A launch
that never becomes healthy exits nonzero, prints current service/task evidence,
and names `ai-glm server start` as the retry command.

| Symptom | Cause | Fix |
|---|---|---|
| `server is not answering` | Service down or failed | `ai-glm server start`; `journalctl --user -u opencode-glm -n 50` |
| `failure: local_dependency_unavailable` before a turn | The wrapper's local OpenCode health check failed. No provider request was made, so this must never be recorded as `provider_unavailable`. | Run `ai-glm server start`, then retry. Use `ai-glm doctor` for the full diagnosis. The wrapper does not auto-start a deliberately stopped service. |
| Windows task is `Ready`, no listener | The task is stopped or its four total attempts were exhausted | Run `ai-glm doctor`, fix the named fault, then run `ai-glm server start` |
| `GLM permission failed` | OpenCode exposed a malformed, unknown, unsafe, or unsuccessful permission state. A measured outside-directory read returns action `external_directory`. The one safe non-path wildcard is the exact pinned TodoWrite shape: action `todowrite`, `resources:["*"]`, and `save:["*"]`. | For a review, run `ai-glm abort <name>`. An implementation stays nonzero; changed work is exported only as a clearly incomplete artifact before cleanup. Inspect `ai-glm show <name>`. Never approve everything or copy arbitrary files automatically. |
| `GLM run stopped: local permission endpoint did not answer` (`failure: transport-failed`) | The LOCAL loopback poll of `/api/session/<id>/permission` got no reply at all - connection refused, reset, or the 20-second curl timeout - on all 3 attempts. No permission request was ever seen, so nothing was refused. Retrying the poll costs no provider tokens. | This is a server-health problem, not a permission problem. Run `ai-glm doctor`, then `ai-glm server status`, then `ai-glm show <name>`. Changed work is still exported as an incomplete artifact. Do not widen any allowlist in response to this code. |
| A persistent REVIEW session accepts a prompt and returns no answer at all | Observed 2026-08-12 on session `context-engineering-consolidation-review`: three `ask` turns returned no model response, including one after a service restart, while `ai-glm doctor` passed every check. Never diagnosed. It is NOT the transport bug, which fails loudly with `transport-failed`. | Check `ai-glm show <name>` for a `turn-timeout`, and `ai-glm transcript <name>` for a wedged tool. **Do not report a GLM verdict when this happens** - an empty answer is not agreement. If it recurs, capture the record and transcript before deleting the session, because this is the only recorded instance. |
| `permission approval did not clear` | OpenCode kept returning the same request after two successful approval polls | Run `ai-glm abort <name>` and retain the sanitized error when reporting the server fault. |
| Turn times out, tool still running | No observable permission failure was returned and the strict completion rule was not met | `ai-glm abort <name>`, then retry |
| `session is orphaned` | Local metadata exists, server session does not | `ai-glm delete <name>` then `ai-glm new <name>`. A silent replacement would falsely imply continuity |
| `session is busy` | Another `ai-glm` call holds the lock | Wait, or raise `--lock-timeout` |
| `implementation job ... is already starting/running` | The same repository, caller, and name already has an owner | Inspect `ai-glm show <name>`. Do not retry. Abort it by name if it must stop. |
| `implementation job ... is completed/failed/aborted` | A truthful terminal record is retained for diagnosis and safe name reuse. `outcome` distinguishes completed, partial, no-change, abort, timeout, usage, permission, and artifact-export failure. | Inspect the artifact and cleanup fields, manually review any `.incomplete.patch`, then run `ai-glm delete <name>` when no longer needed. Never treat an incomplete patch as safe or tested. |
| `outcome: artifact-export-failed` | Changed incomplete work could not be made durable in both patch and report files. | The exact validated remote-less clone is preserved and named in stderr. Inspect it in place. Never add a remote or copy it over the real repository. |
| `ambiguous implementation job state was preserved` | `ai-glm prune` could not prove record schema, canonical paths, dead owner, matching lock, and exact server state (doctor only reports the open count; the sweep runs in prune) | Inspect `ai-glm list` and `show`. Do not delete the clone or metadata by hand. |
| `review session CHANGED the working tree` | A review wrote something (should be impossible) | Session is marked failed; inspect `git status` before anything else |
| `ZAI_API_KEY resolved EMPTY` | The `op://` reference points at a blank field | Fix `ZAI_API_KEY` in `config/mcp.env.example` and re-run `setup-secrets.sh` |
| Unit sits in `failed` | `StartLimitBurst` tripped after repeated crashes | Fix the cause, then `ai-glm server start` |

### Upgrading OpenCode

1. Branch. Change `config/opencode/version`.
2. `bin/setup-opencode-glm.sh` (installs to a new versioned prefix).
3. `bash tests/test-ai-glm.sh`, then `AI_GLM_LIVE=1 bash tests/test-ai-glm.sh`.
4. Re-verify the three enforcement facts above; if a future version makes the
   `permission` maps work, bash could be re-enabled for `glm-implement`, but only with a
   test proving a deny is honoured.
5. `ai-glm doctor`. Close or delete active sessions rather than silently resuming them
   under a new version.

### Rollback

```bash
systemctl --user disable --now opencode-glm.service
git revert <migration commits>
bin/ai-install-skills
```
Export anything you need first (`ai-glm transcript`, the files under `.ai/reviews/`).
OpenCode sessions cannot be resumed by the old harness; there is no cross-harness
continuity and pretending otherwise would be a lie. Do not delete `~/.local/state/ai-devops/glm`
during rollback — keep it for diagnosis.

---

## 4. Migration record

**Removed**
- `bin/ai-glm-agent` → replaced by a stub that fails and points at `ai-glm`. Delete the
  stub once every caller and doc is migrated.
- `bin/ai-glm-agent.ps1`, `tests/test-ai-glm-agent.sh`, `tests/test-ai-glm-agent.ps1`.
- `ZAI_ANTHROPIC_BASE_URL` and `ZAI_GLM_MODEL` from `config/mcp.env.example`
  (the model is pinned in the agent files now).
- `~/.config/ai-devops/glm-claude/` — the isolated Claude config the old harness used.

**Added**
- `bin/ai-glm`, `bin/setup-opencode-glm.sh`
- `config/opencode/{version,opencode.json,agent/glm-review.md,agent/glm-implement.md}`
- `config/systemd/opencode-glm.service`
- `tests/test-ai-glm.sh`, this document, rewritten `skills/shared/ask-glm/SKILL.md`

**Kept**: `ZAI_API_KEY` and its 1Password reference, unchanged.

**Also changed**: `.claude/` is now gitignored. It had grown to 1.1 GB of untracked
session transcripts and AI worktrees, and because AI worktrees live inside it, a `glob`
from inside one walked its own parent and hung the session. Ignoring it is what made
`glob`/`grep` usable again.

**Windows**: GLM runs locally through the same `ai-glm` Bash client and OpenCode server
used on Ubuntu. Git Bash hosts the process and Task Scheduler manages the loopback-only
server; users invoke the installed `ai-glm` command from PowerShell or Codex/Claude.

### Known limitations

1. Review sessions have no Bash tool, so the parent must run any diagnostic command a
   review needs and provide its output in the next turn. Implementation sessions have
   Bash only inside their disposable remote-less clone; GLM can run tests there, but the
   parent must still independently verify the resulting patch and tests before applying it.
2. `POST /api/session/<id>/wait` returns `ServiceUnavailableError` in 1.18.12, so
   completion is polled.
3. Permission failures are not one stable API shape in 1.18.12. A `glob`/`grep` wedge
   has returned HTTP 400 `InvalidRequestError`; a measured outside-directory `read`
   returned HTTP 200 with action `external_directory` and an outside `resources[]`
   pattern. `ai-glm` fails that action closed. The endpoint has also transiently returned
   a generic HTTP 500 when no permission existed or while a normal tool was running, so
   a generic 500 is not sufficient evidence. In that fallback state the client may only
   act on the measured running read `state.input.filePath` boundary; it must never infer a
   deadlock from elapsed polls. Diagnostics are redacted and capped at 2 KiB.
   TodoWrite is the only measured permission whose `*` is not a path: live and binary
   inspection on 2026-08-10 proved action `todowrite` with exactly
   `resources:["*"]` and `save:["*"]`. Its pinned tool body only updates the current
   session todo store. Any changed/missing field, any unknown action, and every other
   wildcard still fail closed.
4. The Z.ai key is visible in `/proc/<pid>/environ` to the same user and to root. That is
   inherent to putting it in the process environment and is stated here rather than
   glossed over.
5. `config/opencode/*` is force-copied on every `install.sh` run, deliberately unlike
   `models.env`/`server.env`. The agent files carry the only working read-only
   enforcement, so the repo copy must always win. Machine-local tuning goes in
   `AI_GLM_PORT`, not in an edited `opencode.json`.


---

## 5. Hard-won constraints - do not "fix" these

> Permission hardening implementation record:
> [`../plan_ai-glm-permission-deadlock.md`](archive/plan_ai-glm-permission-deadlock.md).

Every item here was established by something breaking. Each says what to keep and what
happens if you change it. If you are about to simplify one of these, read the reason
first and then re-measure before touching it.

### GLM / OpenCode

1. **Only the agent-file `tools:` map enforces anything.** The session-creation
   `permission` array and the agent-file `permission.bash` map are both no-ops in
   1.18.12 - separately measured, both let GLM edit files and run `git push`. Never
   present either as a safety control.
2. **`glm-implement` gets a clone with `git remote remove origin`, never a worktree.**
   A worktree shares the parent's remotes and would let an enabled bash tool push to the
   real GitHub. If you ever swap this back to `git worktree add`, you must also set
   `bash: false` in the same change.
3. **A turn is complete only when `finish == "stop"` AND the server has been idle for
   two consecutive polls.** "Session id absent from `/session/status`" alone is NOT
   completion: a wedged turn looks identical to a finished one, and treating it as
   success silently reports an empty review as a real one.
4. **`POST /api/session/<id>/wait` does not work in 1.18.12** (`ServiceUnavailableError`).
   Do not "simplify" the poller to use it without checking the pinned version first.
5. **HTTP 400 from `/api/session/<id>/permission` is the stuck-permission sentinel.**
   While a `glob`/`grep` permission is pending the endpoint cannot even list it, so it
   can never be approved. Treat that 400 as a hard error naming the stuck tool; do not
   retry or wait it out.
   **Related 500 behavior:** Every nonempty successful permission response is classified;
   unknown never means empty. The
   2026-08-05 outside-directory reproductions first encountered transient HTTP 500
   `UnknownError`, then captured the definitive HTTP 200 action `external_directory`
   with `resources:["C:/tmp/*"]`. Preserve HTTP status, redact response fields before
   capping diagnostics at 2 KiB, and fail closed on malformed, unknown, external, or
   ineffective requests. Only `read`, `list`, `glob`, and `grep` with every V2 `resources[]` entry
   validated inside the session directory may be approved. The sole non-path exception
   is normalized `todowrite` with exact `resources:["*"]` and `save:["*"]`, measured
   against the pinned binary and live API on 2026-08-10. That action updates only the
   current session's todo list. The wildcard is action-local and must never make `*`
   generally acceptable. Never blanket-approve either
   agent mode and never turn repeated generic 500s into a tool-duration watchdog.
6. **Keep `.claude/` and `claude_chats/` gitignored.** They reached 1.1 GB and 664 MB.
   AI worktrees live inside `.claude/`, so a `glob` from inside one walked its own parent
   and hung the session forever. Ignoring them is what made `glob`/`grep` usable.
7. **The model is pinned in `config/opencode/agent/*.md`.** The provider's own default
   resolves to a provider-controlled default, which is not what we qualified. `ai-glm` also rejects
   a substituted model at runtime; keep both.
8. **`config/opencode/*` is force-copied on every install.** This is a deliberate
   exception to the repo's copy-only-if-absent convention, because the agent files carry
   the only working read-only enforcement. Machine-local tuning belongs in `AI_GLM_PORT`.
9. **No per-call overrides** (`--model`, `--agent`, `--directory`, ...). A stable request
   prefix is what makes provider caching work and a stable agent is what keeps a review
   read-only. Adding one override quietly costs both.
10. **Every review session is given its own fixed private snapshot.** A live checkout
   can move during a long review because of a pull, branch switch, commit, or another
   session. Since issue #53, ordinary clones are copied too, and the snapshot path is
   recorded once when the session is created and reused on every turn. Pre-existing
   sessions keep their recorded directory and warn once instead of breaking continuity.
   OpenCode gives a session exactly ONE directory, and in a linked
   worktree `.git` is a FILE pointing at `<main-repo>/.git/worktrees/<name>` — outside
   that directory. On 2026-08-17 that killed a GLM review on its first git-adjacent read,
   before any code was read: *"GLM's first review attempt stopped before reading code
   because this worktree's Git control files live outside its review boundary."*
   There is no second-directory option to turn on, so `ai-glm` routes the review
   directory through `review_boundary()` → `bin/ai-review-sandbox`, which builds a
   self-contained disposable clone carrying HEAD, uncommitted edits and untracked files.
   Do not hand any
   reviewer a raw worktree path, and do not try to widen a boundary instead.

### Windows - every one of these cost a failed setup run in front of Albert

10. **Repo-owned `.ps1` files must be pure ASCII.** Windows PowerShell 5.1 reads a
    BOM-less `.ps1` as Windows-1252, so a UTF-8 em dash (`E2 80 94`) decodes to
    U+201D RIGHT DOUBLE QUOTATION MARK, which PowerShell accepts as a string delimiter.
    Two em dashes corrupted quote state for a whole file and produced "The string is
    missing the terminator" hundreds of lines later, aborting setup on all three
    machines and silently preventing skills from ever installing.
    `tests/test-windows-scripts.sh` enforces this.
11. **Never hardcode a drive letter or user path.** `C:\repos\ai-devops` defaults made
    setup clone a second copy of the repo, and made the GLM installer refuse to run from
    `D:\repos\ai-devops`. Derive the repo from `$PSCommandPath`.
12. **Use `%USERPROFILE%`, never `$HOME`, and never Git Bash's `$HOME`.** With a roaming
    profile `$HOME` can be a network drive that nothing reads back. The generated
    launcher and the `ai-glm.cmd` shim both pin `HOME` from `%USERPROFILE%` for exactly
    this reason.
13. **`op run -- "$0"` does not work on Windows.** `op.exe` is a native Windows process
    and cannot exec an extension-less shell script. The launcher re-execs as
    `-- "C:/Program Files/Git/bin/bash.exe" "$0"`, naming bash by absolute path because
    Git's `bin` is not reliably on the Windows PATH.
14. **`\$` is not an escape inside a PowerShell here-string.** PowerShell expands the
    variable anyway and leaves a stray backslash. Use a backtick. This shipped twice.
15. **Wait for the port to be free between the smoke test and the scheduled task.**
    Killing bash does not reliably kill the opencode child, and the socket lingers, so
    the real server could not bind. This is what made 916 fail while the other two
    machines won the same race.
16. **The scheduled task must log to a file.** Task Scheduler discards a task's output,
    so without `opencode-glm-service` writing `server.log` a failure there is completely
    invisible.
17. **`stat -c %a` is meaningless on NTFS.** It returns a synthesised mode whatever the
    ACL says, so the 0600 check failed on all three machines while the files were
    correctly locked. Windows permissions are checked with `icacls`.
18. **A check that cannot fail is worse than no check.** `no secret in the systemd unit`
    passed on Windows because it grepped a file that does not exist there. Every check
    must target something that actually exists on the platform it runs on.
19. **`ai-glm doctor` must never abort part-way.** A failing command substitution under
    `set -e` ended the report after three lines on Windows. Doctor must print every check
    and exit non-zero. Tested against a machine with nothing installed.
20. **Every failure message must name the next command.** A bare
    "FAIL health endpoint answers" cost a full round trip. Doctor now distinguishes
    "setup never ran" from "service is down" and prints the service log inline.

21. **The setup script must survive an ordinary, non-elevated window** — that is the
    only way it is supposed to run. Two steps silently required admin and stopped it
    dead on t16 (2026-08-06), so GLM could not be repaired by `sync-dotfiles` at all:
    - `Get-Acl` + `Set-Acl` round-trips the whole security descriptor including the
      audit (SACL) section, which needs `SeSecurityPrivilege`. Use `icacls`, which
      touches only the DACL.
    - `Register-ScheduledTask -Force` cannot overwrite a task registered by an
      elevated session. See the next lesson.
22. **Stamp the scheduled task's own permissions after registering it.** Task Scheduler
    inherits whoever created the task: one elevated run leaves Full Access to
    `Administrators` and the ordinary user read-only, so every later unelevated run can
    start the task but never redefine it — and silently keeps a stale definition. Both
    t16 and 4837 were found in that state. The script now sets
    `D:(A;;FA;;;<userSid>)(A;;0x1f019f;;;BA)(A;;0x1f019f;;;SY)` via
    `Schedule.Service` → `SetSecurityDescriptor($sddl, 0)`. The second argument is a
    **TASK_CREATION flag, not a SECURITY_INFORMATION mask** — passing `4` fails with
    "Value does not fall within the expected range".
23. **An SSH session into a Windows machine runs ELEVATED** (admin users authenticate
    through `administrators_authorized_keys`). So a remote "can a normal user do this?"
    test is worthless — it passes for the wrong reason. This produced a false "4837 is
    fine" before reading the task's actual DACL showed it was not. Check permissions by
    reading them, never by attempting the write.

30. **A dropped local poll is a transport failure, never a permission decision.**
    `permission_http` assigns HTTP status `000` when `curl` itself exits nonzero, which
    means no reply was ever received. Until 2026-08-12 that fell into the generic non-2xx
    branch, so a single stalled loopback GET killed an eight-minute implement job and was
    reported to the user as `permission-invalid-response`. The poll is a LOCAL request
    against our own server and re-sends nothing to Z.ai, so it is retried
    `AI_GLM_PERMISSION_HTTP_ATTEMPTS` times (default 3) before failing with its own
    `transport-failed` code and a message naming `ai-glm doctor`. This is not a licence
    to retry paid provider turns. A real non-2xx status from a server that *did* answer
    still fails closed unchanged.
31. **Every permission rejection records a sanitized `failure_detail`.** The classifier
    has many rejection branches but only a handful of durable codes, so the exact reason
    used to exist solely in the caller's stderr - unreadable for an unattended job. The
    record now carries `failure_detail.reason_id` (a stable branch slug), the reason, the
    offending action, the status, and the sanitized body, and `ai-glm show` prints it.
    Everything written there goes through `sanitize_permission_body`; never persist a raw
    response body.

32. **Implement mode is not asked for write-class permissions at all.** Measured against
    the pinned 1.18.12 binary and the live API on 2026-08-12, through `ai-glm implement`
    only, on a throwaway fixture: `read`, `list`, `glob`, `grep`, `edit` of an existing
    file, `write` of a new file, appending to a file, and one `bash` command all ran with
    **zero** permission requests reaching the wrapper, reproduced twice. An
    outside-directory read produced no ask either, because the agent file's own
    constraints made GLM refuse before it called the tool. So do NOT add `edit`, `write`,
    `patch`, or `bash` to `classify_permissions` on the strength of reading the agent
    file: there is no measured payload to validate against, and adding them would widen
    the gate for a request that has never been observed. The remote-less clone remains
    the real control, per constraints 1 and 2. Full table:
    `../plan_ai-glm-permission-failures.md` finding 6.

### Process lessons

24. **Do not edit a script while a copy of it is running.** Bash re-reads the file as it
    executes; a mid-run edit killed a GLM implement run and left an orphaned sandbox.
25. **The installed command is a symlink into the main checkout, not your worktree.**
    Testing `/usr/local/bin/ai-glm` after editing a worktree copy tests the old code.
26. **Fix a bug class, not one instance.** The hardcoded-path bug was fixed in
    `setup-machine.ps1` and left in `setup-opencode-glm.ps1`, which cost another round
    trip. When you fix something in one script, grep for it in all of them.
27. **Windows crash recovery belongs in the generated service wrapper.** A killed native
    OpenCode child returned through Git Bash as `0x8007007F`/127; Task Scheduler did not
    apply its restart-on-failure policy. Keep the Bash wrapper as the task process,
    retry only three times at one-minute intervals, and rotate `server.log` at 1 MiB
    while retaining one prior log. Do not add an unbounded watchdog or restore the
    ineffective native retry setting without a controlled live test.
28. **Implementation identity must outlive the terminal shell call.** Every one-shot
    implementation writes its record before clone creation and holds the
    repository/caller/name lock until terminal cleanup. `list` and `show` are the source
    of truth while another shell owns the run. Abort targets only the exact recorded
    server session and leaves clone cleanup to that owner. Doctor reconciles a dead owner
    only after validating the v3 record, canonical clone root, dead PID, matching stale
    lock, and exact server response. Old or forged scratch paths are warned about and
    preserved. Removing any one of these checks recreates duplicate paid turns or turns
    recovery into unsafe deletion.
29. **Incomplete implementation work is evidence, never success.** When strict
    completion is not proven, changed work is exported only as a binary
    `.incomplete.patch` plus INCOMPLETE report, the command stays nonzero, and neither
    artifact is auto-applied. No-change failure creates no patch. The exact remote-less
    clone is preserved only when durable artifact export itself fails. One owner
    finalizer and the repository/caller/name lock must validate the record, canonical
    clone, and lock PID before export or deletion. Removing these distinctions either
    loses useful paid work or makes unfinished work look trusted.
    On Windows, clone checkout and exact cleanup must use Git's long-path support.
    OpenCode can leave a tool child alive briefly after exact abort/delete, so cleanup
    waits at most two minutes for the clone handle. It never kills arbitrary descendants
    of the shared server, because they may belong to another concurrent session.
