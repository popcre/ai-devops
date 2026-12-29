---
summary: How to work on the toolkit itself - prerequisites, testing, CI rules and conventions.
kind: ops
status: current
read-when: Editing or testing toolkit scripts and docs
---

# Development

How to work on the toolkit itself (the Bash scripts and docs). For system design
see [`architecture.md`](architecture.md); for the canonical guide see
[`../AGENTS.md`](../AGENTS.md).

## Prerequisites

- Bash, `git`, `curl`, `jq`, `ripgrep` (`rg`), `gh`.
- `node`/`npm`, `python3`/`pip3` (checked by `install.sh`; optional for most work).
- `claude` and `codex` CLIs for exercising the workflow (optional for editing
  scripts).
- Optional: `shellcheck` for linting (`sudo apt-get install -y shellcheck`).

Governed Linux DeepSeek/OpenCode reviews require Bubblewrap and working
user/PID namespaces. The existing host credit supervisor probes the actual
boundary only after verifying a root-owned native Bubblewrap executable and
root-owned, non-writable resolved ancestors; PATH-shadowed substitutes refuse.
The probe runs before provider dispatch. Engine plugins, language servers and custom
tools remain inside the engine capsule; native Bash commands use separate
host-created sibling capsules, preserving continuation after their own shell
exits. All capsules have private process IDs and no effective capabilities.
Kernel peer credentials, live engine identity and ancestry bind the per-run
socket; commands cannot select executables, environment, mounts or host PIDs.
The client authenticates the host supervisor using TLS 1.3 and the exact
per-run certificate SHA256 pin before sending command bytes. The ephemeral
private key and certificate are generated in host anonymous memory files using
custody-checked system OpenSSL; private descriptors close before engine launch.
The dedicated supervisor and transport client clear only ambient OpenSSL and
key-log overrides before initializing crypto. The captured model/tool environment
retains those values; explicit TLS contexts also disable key logging.
Engine ownership still uses live PIDFD, kernel peer credentials, namespace,
start time and ancestry; client authentication does not depend on PIDFD inode
uniqueness. Unsupported namespace, TLS or trusted-binary capabilities refuse
before provider dispatch, without a plaintext fallback.
Sealed Linux memfd byte snapshots of the native launcher and existing client are mounted read-only in
both engine and sibling capsules, including against writable hardlink aliases.
Only the trusted transport client uses Python isolated startup; normal model
and tool environments retain their existing configuration.
Binary
stdout/stderr and actual tool exit codes stream without response files.
Credit refusal, timeout, cancellation, engine exit and client disconnect close
admission and reap all owned tool groups. Direct Bubblewrap children also die
with the host supervisor. Filesystem, networking, builds and tests preserve the
existing review route. Other providers, Windows and implementation retain their
existing launch and sandbox behavior; no machine policy is changed.
This is process containment, not a general host filesystem sandbox. Unrestricted
same-user host processes remain outside this namespace threat boundary.

## Local setup

```bash
git clone https://github.com/popcre/ai-devops.git /worksp/ai-devops
cd /worksp/ai-devops
./install.sh          # seeds /etc/ai-devops, symlinks bin/*, runs doctor
```

`install.sh` is idempotent and safe to re-run. It never overwrites
`/etc/ai-devops/*.env`.

### OpenRouter reviewers

The DeepSeek Harness and OpenCode routes read the
[company provider policy](https://github.com/popcre/shared-db/blob/main/docs/ai-provider-registry.md)
before sending text requests. Each tool process caches successful reads for
an hour and uses the last good policy on refresh errors. On an initial read
failure, the request stops before OpenRouter. Direct provider routes do not
use this connection.

Machine setup does this automatically with `bin/setup-openrouter-registry.sh`
(both OSes): it installs the client for `python3`, writes the read-only login
from 1Password, and uses the Supabase root CA pinned in
`config/openrouter-registry/`. The DeepSeek reviewer goes through OpenRouter to
the cheapest reliable provider and needs this picker; the direct DeepSeek API
account is retired (owner ruling 2026-12-08). The manual steps below remain for runners.

Provision `tools/openrouter-provider-registry-requirements.txt` in the Python
runtime that launches the tool on Ubuntu, Windows and reviewer runners.
Use a dedicated dependency directory for each runtime account and expose it
through that interpreter's user site. This keeps the OS-managed Python
installation intact. Run the following under the account that runs the tool.
Use `python` in place of `python3` on Windows.

1. Create a fresh, account-owned dependency directory. Run
   `python3 -m pip install --target DIRECTORY -r tools/openrouter-provider-registry-requirements.txt`,
   using its absolute path for `DIRECTORY`.
2. Get the account's user-site directory with `python3 -m site --user-site`.
   Once the install succeeds, place `ai-devops-registry.pth` in that user site
   with the dependency directory's absolute path on one line.
3. Verify `python3 -c "import pg8000, dateutil"` with the interpreter, account
   and PATH that the reviewer workflow uses before changing its toolkit
   revision. The GitHub workflow reads `main` by default, so stage runner
   dependencies and protected settings before merging the integration.

Set `AI_OPENROUTER_REGISTRY_DATABASE_URL` for the shared `ai_readonly_reader`
login and `AI_OPENROUTER_REGISTRY_CA_FILE` for the trusted shared pooler CA.
Supply the dedicated Monitor observation token through
`AI_OPENROUTER_OBSERVATIONS_TOKEN`. Monitor hosts the report-only database
login and records observations sent to its authenticated endpoint. Keep
this token separate from both the read login and the OpenRouter key.
The tool also reads these values from the corresponding lowercase,
hyphenated names in its protected secrets directory, using
`ai-openrouter-registry-ca.crt` for the CA. Database URLs omit query options.
The loopback transport keeps the OpenRouter key and database credentials
out of the model clients. Observation details carry HTTP status only.

### Optional offline repository embeddings

Hybrid repository search can use the pinned `BAAI/bge-small-en-v1.5` ONNX
CPU model (about 50–100 MB) with `numpy`, `onnxruntime` and `tokenizers`
(`tokenizers<1.0` is recommended; `hybrid_index.py` also truncates defensively
on `tokenizers>=1.0`, which removed `Tokenizer.enable_truncation()`). It
does not require the 2 GB PyTorch stack. Provision the runtime explicitly, then
cache `model.onnx` and `tokenizer.json` with
`ai-kb index --repo PATH --download-model` (or `--all --download-model`),
which stores them under
`%LOCALAPPDATA%\pop-repo-knowledge\models\BAAI--bge-small-en-v1.5` on Windows
or `~/.cache/pop-repo-knowledge/models/BAAI--bge-small-en-v1.5` on Linux.
Agent queries never download models or packages. An already provisioned local
`sentence-transformers` model is an optional fallback.

## Edit / check / run loop

Editing a tool in `bin/` takes effect immediately — `/usr/local/bin/ai-*` are
**symlinks** into this checkout, so there is no rebuild step.

Check your changes:

```bash
bash -n bin/<tool>            # syntax check (no execution)
shellcheck bin/<tool>         # lint, if installed (optional)
ai-devops doctor             # full health check
ai-workspace-status          # exercise the git snapshot tool
```

### Declaring the task class

Work in this repository is classified before it starts, so an expensive or
risky action cannot begin by accident:

```bash
ai-task-gates start --class code --reason "fixing the reviewer lock"
```

`ai-task-gates check --before review` (or `pr-wait`, `ship`, `deploy`,
`database`, `infrastructure`, `production`) recomputes the complete change set —
committed, staged, unstaged, untracked, deleted, both sides of a rename, and
submodules — and refuses when the work has outgrown what was declared. The
stronger of declared intent and observed changes supplies the effective class,
and both classes' required proofs are additive;
an empty diff cannot enter deployment, database, infrastructure, or production
without an explicit task declaration. The
reviewer lifecycle, `ai-pr-wait`, and `ai-review` call it themselves before any
lock, state file, or paid call exists, so a refusal costs nothing.

If the work legitimately grew, declare it again with the stronger class. A
protected class cannot be argued past: `--acknowledge` and `--reviewer-approval`
apply only to unprotected classes.

Read-only review of selected code, tests, and contracts in a private repository
does not require a reviewer approval merely because its task class is
`private-evidence`. First write a JSON array of exact repository-relative file
paths to a private temporary file, then use
`ai-review deepseek diff-review --code-only --paths-file <file> --base <ref>`.
The same route accepts `security-review` and `final-check`. It creates a fresh
two-commit synthetic repository containing only those approved paths, checks
the original HEAD and complete source digest before and after the provider,
and seals the approved-path hashes. DeepSeek sees only the synthetic packet:
text attachments plus read-only repository tools (`list_dir`, `read_file`,
`grep`) whose root is the synthetic snapshot, never the private checkout.
CLI reviewers lack a proven
path-constrained read profile for private source, so this route refuses them.
Ordinary and plan reviews of private source are refused before provider launch.
The default private snapshot and packet routes also refuse private source.
On a POSIX host with descriptor-based no-follow reads, this route starts a
prospective original-source lifecycle before dispatch and retains the genuine
final transcript bytes. Its selected-path scope is advisory: it cannot populate
the whole-repository passed-head cache or authorize a live action. Other
platforms retain the sealed selected-code advisory route without original-source
lifecycle authority. No Windows operational acceptance is claimed.

Issue #1531 adds one temporary installed profile, owned jointly with shared-db
#770: `shared-db-770-isolated-timing-rehearsal-v1`. It requires supported Linux
custody and refuses before export or provider dispatch elsewhere. The front door
accepts its paired `--action-profile` and protected `--action-manifest`; native
validation binds the complete installed code closure, truthful task declaration,
all immutable input bytes, and the canonical operational descriptor. Only the
seven explicit review-binding fields and verdict may change during binding.
The reviewed consumer passes the exact dictionary using
`--action-manifest-stdin`, never JSON arguments or environment variables.
Initial-forward admission requires every declared output absent. The explicit
`--action-stage original-restoration` requires the same native initial database
receipt and immutable binding, and permits only the reviewed output leaves.
These records establish eligibility only; production, credentials, application
callbacks, and root action permission remain excluded. Retire the fixed profile
when #770 delivery closes; adding another action requires its own reviewed
configuration change.

All registered reviewers may review an aggregate that has been checked for
private content and written to a public repository worktree. Declare the public
artifact's actual task class there and use the ordinary review route from that
worktree. A discretionary prose review needs `--reviewer-approval` with an
assigned AI reviewer's exact-head APPROVE report (a plan-review suffices). The private checkout's `private-evidence` gate remains in force; it
does not grant reviewers access to raw transcripts or other private records.
`--tests` is unavailable on this route because
arbitrary commands could expose raw evidence. The `private-evidence` class
remains protected: `privacy-classification` and `no-raw-content-read` apply;
licensed records, artwork, raw transcripts, credentials, and other evidence
cannot enter the export. This permission authorizes no writes or publication
of private material. Database, deployment, infrastructure, and production
actions remain forbidden, and a consumer repository can still forbid review.

Changing the policy means changing `config/task-gates.json`, keeping it valid
against `config/task-gates.schema.json`:

```bash
python tools/ci/validate-task-gates.py config/task-gates.json
```

Add a new tool: drop an executable script in `bin/`, then re-run `./install.sh`
(the symlink loop picks up any file in `bin/` automatically). Update `AGENTS.md`
and `README.md` to list it.

Review evidence commands follow the focused-suite convention: when
`bin/ai-review-packet build --tests CMD` records test evidence, CMD is the
focused unit suite for the change — seconds, not minutes. Full suites already
run in PR CI and the merge queue ("never verify the same commit twice"), so a
slow command only taxes every review round and widens the window in which the
target ref can move while the packet is being built. The packet warns on stderr
and seals a ⚠️ note into the manifest when a command runs past
`AI_REVIEW_TEST_WARN_SECONDS` (default 120 s); the warning is advisory and never
fails a build.

For reviewer debate changes, keep the shared field contract in
`templates/delegation/debate-turn.md`. Do not add runtime parsing for semantic
fields: missing evidence is a skill review failure, while the wrapper continues
to enforce terminal completion, fixed permissions, session reuse, cache
reporting, and cost reporting.

Windows GLM service changes need both offline suites and a controlled live crash test.
`tests/test-windows-scripts.sh` proves the generated recovery is bounded and observable;
`tests/test-ai-glm.sh` protects the client. The live gate kills only the OpenCode child,
waits for the same task to restore one loopback listener, then resumes the exact named
session. A `Ready` task is not healthy.

GLM implementation jobs use a v3 record written before clone creation and an atomic
directory lock held until terminal cleanup. Tests must pause the owner at the record,
clone, and server-session boundaries and prove `list`, duplicate rejection, exact abort,
terminal truth, and cleanup from another shell. Never make a test sweep an unrecorded
scratch directory. Dead-owner reconciliation requires a valid record, canonical clone,
dead PID, matching stale lock, and exact server state; ambiguous evidence is a warning,
not permission to delete. A terminal job name is reusable only after explicit
`ai-glm delete <name>`.

OpenCode 1.18.12 TodoWrite is allowed only in its measured permission form:
normalized action `todowrite` with exactly `resources:["*"]` and `save:["*"]`.
That wildcard names the session-internal todo store, not files or general tool access.
Tests must reject every altered shape and every unknown action. An implementation
permission failure must write its safe summary and first-observed time to the v3 record
on the first poll that exposes the request. If Git proves the remote-less clone changed,
finalization exports a binary `.incomplete.patch` and `.incomplete.md` before cleanup
and keeps the command nonzero. No-change failures make no empty patch. Export failure
preserves only the exact validated clone. Tests cover every bounded outcome,
unavailable rather than invented usage, exact ownership, atomic export failure, abort
races, and idempotent finalization.

## Testing

Start manual GitHub verification through `ai-verify-run start`, with the
originating task and purpose. It refuses an active exact-SHA duplicate and never
cancels as a side effect. GitHub serializes same-SHA manual requests without
cancelling the running one; after the lock is acquired, an already-successful
exact-SHA manual run is reused instead of repeating the expensive jobs.
Cancellation is a separate exact-run command with an explicit discard-proof
confirmation.

Run the complete declared offline suite on Windows with one command:

```powershell
pwsh -NoProfile -File tests/test-all.ps1
```

On Ubuntu, run `bash tests/test-all.sh`. The GitHub `verify` workflow runs the
complete deterministic Bash set on Linux. For ordinary pull requests, Windows
runs every PowerShell suite plus the Bash suites classified as Windows-sensitive;
the separate `windows-reviewer-safety` lane owns Codex. A fallback
watchdog reruns those omitted suites if the preferred lane does not report
success. The verify test jobs (Linux and Windows) run on GitHub-hosted
(`ubuntu-24.04`, `windows-2025`; owner
2026-10-02: "use blacksmith to run your tests", superseded 2026-11-03: Blacksmith removed). Exceptions: idle qualified
self-hosted hosts take Windows sections as extra capacity (`runner-router`,
below) and run the preferred reviewer lane; the watchdog/drift workflows run on GitHub-hosted `ubuntu-24.04`. WarpBuild and Blacksmith are retired (owner ruling 2026-11-24; history in [`warpbuild-azure-byoc.md`](warpbuild-azure-byoc.md)). Required check names
are unchanged, so a green GitHub-hosted run is the required `verification-closure`
merge check (Albert, 2026-09-23). One addition: on pull requests the
`runner-router` job gives ordinary Windows sections to idle qualified self-hosted
hosts (EDGE-RUNN-ENVY and any host labelled `ai-devops-windows-qualified`) as
extra capacity, then at most one section from `section_lane_order` to each idle
section-only host (`ai-devops-windows-section`, EDGE-ALIEN, #1312). Any section
it cannot place there stays on GitHub-hosted. It never
routes to GitHub-hosted runners (`config/ci-runner-routing.json`,
`tools/ci/runner-router.cjs`). Scheduled and manual
Windows jobs split the complete Bash set across independent sections; PowerShell runs once in its declared
section. Qualification and local no-argument runs keep the complete Bash plus
PowerShell matrix. The exact assignment and
fallback are fail-closed in `config/ci-suite-manifest.json` and the workflow
policy tests.
New offline tests named `tests/test-*.sh` or `tests/test-*.ps1` are discovered
automatically in sorted order. Paid or live provider qualification must live
under `tests/probes/` and remains an explicit release gate, never CI.

A pull request's `verify` run usually finishes after its change has merged. Leave
it running: the merge queue skips Windows, so that run holds the only Windows
result. Cancelling the rest was measured and not worth building: over 1,000 runs
(December 8 to 26, 2026) it could have saved 199 of 27,855 runner minutes
([#3986](https://github.com/popcre/ai-devops/issues/3986)). To measure again, run
`python3 tools/ci/measure-leftover-runs.py`.

On multi-user runners, the scoped skills install test compares metadata and the resolved path when it cannot read a host file. The merge-queue drift workflow keeps each run's ruleset files in a private temporary directory and removes it on exit.

Evidence: tests/test-scoped-skills-install.py

<!-- kb-decision {"id":"ai-devops.shared-host-test-files-shared-host-test-files","kind":"incident","scope":"shared-host-test-files","authority":"application","date":"2026-12-28","status":"settled","source":"docs/development.md#testing","terms":["ci-test","shared-host tests","temporary files","scoped skills install"],"bindings":[],"includes":["On multi-user runners, the scoped skills install test compares metadata and the resolved path when it cannot read a host file. The merge-queue drift workflow keeps each run's ruleset files in a private temporary directory and removes it on exit."],"excludes":[],"exception_to":[],"supersedes":[]} -->

### Running only the relevant suites

`bash tests/test-all.sh` with no arguments still runs every Bash suite and is
the authoritative local gate. While diagnosing one failed check, narrow the run
instead of paying for the whole set:

```bash
bash tests/test-all.sh --only muse
```

`--only <pattern>` matches the suite file name as a substring and fails with
exit 2 when nothing matches, so a typo never looks like a clean run. Add
`--list` to any invocation to print the selection without executing it.

```bash
bash tests/test-all.sh --changed-since origin/main
```

`--changed-since <ref>` classifies the changed paths with the same
`tools/ci/classify-changes.sh` that routes CI, then maps them onto coarse
categories: a documentation-only range selects no suite and says so; a
`skills/` change selects the skills-facing suites; a `.github/workflows/`
change selects the workflow-policy suites; a PowerShell-only change selects no
Bash suite and points at `tests/test-all.ps1`; anything else selects every
suite. This is deliberately coarse - there is no per-suite dependency graph -
so a narrowed run is a fast first signal, never a substitute for the complete
run before shipping. `tests/lib-selection.sh` holds the logic and
`tests/test-test-selection.sh` proves it in the fast workflow.

The DeepSeek wrapper suite is short since the direct account was retired
(2026-12-08); the OpenRouter path is tested in `tests/test_reviewer_routes.py`.

`MODEL_TESTS_ONLY` runs the credential-boundary, doctor, and model/flag-operand
checks (the natural scope for a comment-only or model-adjacent delta);
`RECOVERY_TESTS_ONLY` runs the retained-turn recovery checks;
`SOURCE_TESTS_ONLY` runs the formal-review source-identity checks. The gates
fire in file order: the recovery gate is evaluated first and exits before the
others, so `RECOVERY_TESTS_ONLY` takes precedence over both; `SOURCE_TESTS_ONLY`
takes precedence over `MODEL_TESTS_ONLY` (the model gate sits inside the
general block it skips).
Every subset still syntax-checks the wrapper. The complete
suite stays the default, stays required once per pull request on the
merge-candidate head, and CI still runs it in full; a subset is a fast first
signal, never a substitute.

When a change's correctness depends on a live provider fact — a pinned model
slug, an endpoint shape, a quota behavior — the FIRST independent review of
that change must embed a fresh probe of that fact in its evidence:
`ai-review ... --tests '<live probe command>'` (for provider wrappers, the
wrapper's own `doctor --live`). A reviewer shown no live proof cannot treat
the fact as evidence and the review comes back unusable; PR #577 burned two
review cycles learning this.

The shared second-opinion `doctor --live` retains sanitized per-attempt outcomes
under the private `.doctor-diagnostics/<provider>/` directory in its state root.
Each probe still uses only the fixed READY prompt in a disposable empty repository;
its repository and sessions are removed. The outcome file records success, failure
or timeout, elapsed time and redacted diagnostic excerpts with private permissions.
Secrets wiring prints the retained file location when the required probe fails;
the READY qualification and three-attempt limit are unchanged.

`tests/test-session-conduct-policy.sh` protects the bounded CI-waiting and
shared-infrastructure growth rules. Update that test with any deliberate change
to those standing rules; do not weaken it simply to shorten guidance.

The cross-repository plan for moving scope classification ahead of reviewer,
CI-wait, shipping, database, deployment, and production entry points is
[`plan_cross_repo_routing_and_gate_enforcement.md`](../plan_cross_repo_routing_and_gate_enforcement.md).
It extends the existing change classifier; do not create per-repository copies.

### Running the suites concurrently on one machine

`tests/test-all.sh` and `tests/test-all.ps1` run one suite at a time. On Windows,
complete-mode `-Shard <i>/<n>` packs every discovered Bash suite by the seconds
in `windows_complete_suite_seconds` (`config/ci-suite-manifest.json`), so each
section fits the 30-minute limit, while retaining PowerShell's single declared
owner; without `-Shard`, the complete entry point is unchanged. For a local pre-check, run
the same suites, unchanged, across worker slots on this machine:

```bash
bin/ai-test-local
```

`--bash`, `--powershell` and `--reviewer` restrict it to one CI job's equivalent;
`-j N` sets the worker count. The Bash and PowerShell runners can also be called
directly as `tests/run-parallel.sh` and `tests/run-parallel.ps1`, and both accept
`--list` to show what would run.

On a machine that also hosts a CI runner, both entry points refuse to collide
with it. `bin/ai-test-local` checks once at start-up whether *this host's* runner
is busy and stops with exit 3 if it is; `--force` overrides and says so.
`tests/run-parallel.sh` additionally watches between suites and stops launching
more if a job arrives mid-series, because a 65-minute run started while idle will
otherwise be handed one. Both are per-host: a job on any other runner in the pool
never blocks you, and nothing here serialises the pool. Use
`bin/ai-test-local --check-collision` for a read-only decision without starting
tests. A busy independent self-hosted runner, GitHub-hosted job, or GitHub-hosted
job remains usable capacity; only the same physical host or shared installed
runtime is inside the stop boundary.
When several machines genuinely share one installed runtime, set
`AI_TEST_SHARED_RUNTIME_LOCK` to the same lock-directory path on every machine.
The launcher then holds that atomic lock for the full local run; the read-only
probe acquires and releases it before reporting clear.

Measured on a 20-core desktop against current `main`: 58 Bash suites in 825
seconds of wall clock against 5560 seconds of suite time, and the 16 PowerShell
suites in 23 seconds instead of 38.

Three properties matter and are deliberate:

- **Nothing about the suites changes.** Same scripts, same assertions, same exit
  codes. Only the scheduling differs, so a local pass means the same thing a
  serial pass means. Assertions are never relaxed to make a parallel run green.
- **Every suite gets its own uniquely named log** under `.test-logs/`. A shared
  log once produced an interleaved file and a believed-but-false failure count;
  a unique log per suite is not optional.
- **Every suite gets its own short-pathed `TMPDIR`**, outside the log tree. This
  one cost an afternoon: temp directories were first placed under `.test-logs/`,
  which inside a worktree is already about 140 characters deep. Windows still
  caps most paths at 260 characters and the suites nest their own `mktemp` trees
  below `TMPDIR`, so writes failed silently and six healthy suites reported
  failures. The symptom looked exactly like load-induced flakiness and was not.
  `tests/test-ai-test-local.sh` now asserts the path budget.

### When a suite looks flaky

A suite that fails in a harness and passes on its own looks like a timing
problem, and that guess has been wrong here more often than right. Work these
checks in order before believing it.

1. **Reproduce with one suite alone.** Run the harness with `-p` narrowed to the
   single suite, nothing else running. If it still fails, it is not load, not
   concurrency and not a wall-clock budget, whatever the failure text implies.
   This one check would have saved an afternoon and a wrongly-filed issue
   (popcre/ai-devops#147, withdrawn).
2. **Compare the environment, not the timing.** Diff what the harness sets
   against a bare run: `TMPDIR`/`TMP`/`TEMP`, the working directory, whether
   stdout is a terminal, and any `AI_TEST_*` variable. Change one at a time.
3. **Check path length on Windows.** Most paths still cap at 260 characters and
   the suites build their own `mktemp` trees below `TMPDIR`. A temp root inside a
   worktree is already ~140 characters deep, which is enough to make writes fail
   silently and produce failure text that reads like anything but a path problem.
4. **Only then consider timing**, and fix the shape of the wait rather than the
   ceiling: derive the budget from a baseline measured on the machine running the
   test and poll for the condition (`tests/lib-test-timing.sh`, added by
   popcre/ai-devops#123 for issue #89).

Raising a timeout until nothing fails, marking a suite allowed-to-fail, or
deleting a check is symptom suppression, not a fix. A harness that invents
failures is worse than no harness, and a harness that hides them is worse again.

Worked example (2026-11-03, popcre/ai-devops#2322): `test_pr_waiter_keeps_ticket_past_old_short_default`
was flaky on Windows CI because its fixture set `AI_DEVOPS_TEST_MODE=0` to get
the production lock default. That also disabled the `AI_TASK_GATES_MODE=none`
shortcut (it is honored only when `AI_DEVOPS_TEST_MODE=1`), so the real
`ai-task-gates check --before pr-wait` — 23.7s on Windows — ran inside an
8-second `wait_for` budget. The fix was environment, not timing: keep test
mode on and set `AI_GH_NO_WAIT_LOCK_SECONDS=300` explicitly.

Failing suites are named at the end with their log path and their first `FAIL`
lines; rerun only those with `bash tests/run-parallel.sh --rerun-failed`. This is
a local pre-check, not a replacement for CI: GitHub remains the authority on
whether a branch is green, and the reviewer suites in particular must be proven
on the Windows runner.

### Alarms and time limits

Quiet must mean healthy (#3985). These rules are enforced, not advice:

- **Scheduled workflows.** Every workflow with `schedule:` passes each result,
  good or bad, to `tools/ci/report-scheduled-failure.sh`. A failure opens one
  issue with the run link and clean runs close it. `merge-queue-drift.yml` and
  `doc-health.yml` keep their own alarm. `tests/test-scheduled-alarms.sh` fails
  when a new scheduled workflow has none.
- **Failing tests.** `verify.yml` opens one `ci-red` issue per failing test and
  platform, such as `ci-red: test-foo.sh (linux)`, from merge-queue, `main` and
  scheduled runs only (#3383). A failure on an open pull request stays there.
  Three passes in a row of that same test close the issue; a run without it
  counts for nothing. The names come from `AI_SUITE_RESULTS_FILE`, which both
  test runners fill as each suite ends. A lane such as `linux-offline` is named
  only when no test was, or when more than ten new tests fail together; that one
  issue lists them. Issue #988 records only whether the weekly run as a whole
  passed.
- **Time limits.** No wait, hold or timeout may pass 30 minutes. The
  `Hold limits` check fails on one. `config/hold-limits-exceptions.json` is only
  for lines that are no limit at all (a lookback, a cache age, a retention
  period); the check refuses an entry for a real limit. Split a job that needs
  longer.
- **Timeouts are not failures.** When a Linux section is cut off,
  `linux-offline` says so and names the last suite started. No test failed.
- **Merge-queue evidence.** A Windows proof still running is `pending` and
  stays quiet. One that is missing or failed opens an issue with the run link.

### Windows CI platform differences

`windows-offline-complete` (the full suite on GitHub-hosted Windows) exposes platform
bugs the PR-section path can miss. Patterns that have already cost a day
(2026-10-02, fixes in #1242):

- **Symlinks.** `ln -s` falls back to a copy on many Windows hosts. Tests that
  assert symlink refusal must skip with a reason when `[ -L ]` is false, the same
  way `test-uninstall.sh` already does — do not fail closed on a missing platform
  feature.
- **File modes.** `chmod 600` maps to `644` under Git Bash. Skip POSIX mode
  assertions on MINGW/MSYS/CYGWIN; keep the security intent elsewhere.
- **`realpath` vs `pwd -P`.** On Windows CI these return different formats
  (`C:/Users/...` vs `/c/Users/...`). A fixture that stores a resolved path must
  use the **same** resolution function as the validator. `tests/lib-reviewer-approval.sh`
  is the reference fix (use `cd` + `pwd -P`).
- **Restricted `PATH`.** `PATH=/usr/bin:/bin` drops jq on Windows (it lives under
  `C:\Program Files\jq\`). Always add `$(dirname "$(command -v jq)")` when a test
  narrows PATH.
- **Which `bash`.** The bare `bash` on PATH may be the WindowsApps WSL stub, and
  `Git\bin\bash.exe` bootstraps `/mingw64/bin:/usr/bin` ahead of the inherited
  PATH — so a test's PATH-first fake (a stub `cygpath`, say) is silently
  shadowed by Git's real tool (popcre/ai-devops#2321). Resolve the raw MSYS
  `Git\usr\bin\bash.exe` instead; `tests/bash_resolution.py` does this and
  honors `AI_TEST_BASH`.
- **Linux-only suites.** Suites whose names or product contract say Linux-only
  (`test-ai-task-gates-linux-install.sh`, `test-linux-install-authorization.sh`)
  must `exit 0` with a skip reason on non-Linux rather than call a
  "Linux-only" route and fail.
- **The Windows installer also runs on Linux CI.** Linux has `pwsh`, and
  `tests/test-installer-parity.sh` runs `bin/install-ai-devops-windows.ps1`
  there. A stage that needs Windows must stand down elsewhere and say so
  (#2805).
- **Two PowerShell editions spell one path two ways.** Windows PowerShell 5.1
  spells short (8.3) folder names out in `[IO.Path]::GetFullPath`; PowerShell 7
  keeps them. Anything written into a file from a path needs one normalization
  for both editions, or machines updated by both rewrite that file on every
  alternation (#2805).
- **`bin/windows-json-file.ps1` needs PowerShell 7.** The Windows installer
  must stay usable by Windows PowerShell 5.1, so its stages cannot use it;
  they write JSON with means that exist in both editions (#2805).
- **Small traps met while testing a PowerShell stage (#2805).** PowerShell
  variable names ignore case, so `$home` cannot be assigned (`$HOME` is
  read-only); `"$Path:"` inside a double-quoted string parses as a drive
  variable (write `${Path}:`); a helper that returns one item yields a bare
  string, not an array (return `,@(...)`); and in `jq`, `a // b` yields `b`
  when `a` is `false` (use `-e '.x == false'`).

Do not paper these over with blanket skips of whole suites. Platform-correct
skips with a named reason are fine; dropping coverage is not.

Installer behavior has lightweight, dependency-free tests:

```bash
python3 tests/test-ai-doc-reachability.py
python3 tests/test-ai-doc-health.py
bash tests/test-ai-install-skills.sh
bash tests/test-ai-memory-sync.sh
bash tests/test-ai-sync-memory-replace.sh
bash tests/test-codex-trigger-eval.sh
bash tests/test-installer-parity.sh
bash tests/test-ai-adopt-globals.sh
```

A long suite can run as parts so each Windows CI section stays under its time
limit: the suite file runs part 1 and `tests/<suite>-partN.sh` runs part N. `AI_TEST_PART=all` runs every part in one process; see
`tests/lib-test-part.sh`.

`tests/test-ai-adopt-globals.sh` covers `bin/ai-adopt-globals`, the wrapper that
replaces a machine's always-loaded globals **without losing its machine
section**. It proves the section is detected, saved and restored
byte-identically, that a machine with no section is handled without one being
invented, that an existing ZCode or MiMo global with a stale body is refreshed
from the template instead of failing the body check (#810), that `--dry-run`
writes nothing, and that a timestamped copy of the original is always
recoverable.

`tests/test-installer-parity.sh` runs BOTH installers against one fixture and
compares the result: same files, byte-identical `.ai-devops-managed` markers, and
no phantom "local edits" when one installer refreshes the other's install. It
runs wherever `pwsh` is installed, Linux CI included, and skips itself where
`pwsh` is not installed. On Windows it drives the PowerShell side with Windows
PowerShell 5.1 wherever that edition exists, because that is the runtime the
documented install command uses. It is slower than the rest because it
hashes every installed file twice.

`tests/test-codex-trigger-eval.sh` is offline and calls no model. It pins the
Codex trigger runner's two hard rules (explicit `low`/`medium` effort, read-only
sandbox) and its trigger detection: an escaped Windows path in the event stream
must count, and the skill path appearing in a command's OUTPUT must not.

```powershell
pwsh -File tests/test-install-ai-devops-windows.ps1
pwsh -File tests/test-configure-claude-desktop-chrome-devtools.ps1
pwsh -File tests/test-configure-codex-chrome-devtools.ps1
pwsh -File tests/test-configure-codex-mcps.ps1
pwsh -File tests/test-mcp-env-launch.ps1
pwsh -File tests/test-memory-sync-scheduled-task.ps1
pwsh -NoProfile -File tests/test-context-audit.ps1
```

`tests/test-context-audit.ps1` also covers the context enforcement checks: each
of the eight locked safety categories failing on its own with a plain-English
reason, cross-client global parity plus its divergence allowlist, duplicated
startup text between a global and a skill description, and the warning budgets
in `tools/context-audit/budgets.json`. **Budgets warn and never fail a run**,
even under `--strict`; ratchet a budget down only after a measured reduction has
landed, and never raise one to silence a warning.

### Adding a `PARITY_RULES` key

What changed:
A new `PARITY_RULES` entry in `tools/context-audit/context-audit.py` also needs
the same phrase in `$parityLines` in `tests/test-context-audit.ps1`.

Why:
The cheap Linux phrase test and `python tools/context-audit/context-audit.py
--root . --strict` can pass against the real globals while the Windows positive
fixture still reports a mismatch. On 2026-09-16, PR #515’s Windows section 3
failed after ~30 minutes of its bash shard; the PowerShell suite then failed in
seconds on `one unproven outcome per session`. That duration looks like a job
timeout (`timeout-minutes: 40`). It was the fixture.

Future sessions should:
When adding a `PARITY_RULES` key, add the same unwrapped phrase to `$parityLines`
in the same change. If Windows section 3 fails near 30 minutes after that kind of
edit, run `pwsh -NoProfile -File tests/test-context-audit.ps1` locally before
treating it as a runner timeout.

The tests use temporary repositories and temporary Claude/Codex homes. They
cover shared-skill installation, counts, dry-run safety, source-name collisions,
automatic quarantine of the retired ShareSync skill, Markdown parsing
boundaries, rename detection, island graphs, and PR-base selection. Also verify manually:

- `bash -n` on every changed script (fast syntax gate).
- `ai-devops doctor` should stay green for required checks (warnings are OK when
  Claude/Codex/gh are not logged in — doctor must not fail on those).
- For git-aware tools (`ai-workspace-status`, `ai-codex-review`, `ai-run-task`),
  run them inside a scratch git repo to confirm behavior on clean, dirty, and
  no-commits states.

## Conventions

- Scripts start with `set -uo pipefail` and a top comment block describing usage.
- Reviews and status tools are **read-only** — never add commit/push/delete to
  them.
- Match the existing style: `info`/`warn` helpers, colorized headings, clear
  usage text on `-h`/`--help`.
- Keep machine-specific values in `/etc/ai-devops/*.env`, never hard-coded.
- **PowerShell-safe command shapes.** Avoid nested quotes across PowerShell and
  Git Bash — Windows PowerShell 5.1 drops embedded double quotes from native
  arguments, so `cut -d" " -f1` becomes `cut -d -f1`. Prefer single quotes,
  separate argument arrays, or a small `.ps1`/`.sh` script under the session
  temp (or `bin/` when reused) over rebuilding a fragile one-liner each turn.
- **One status probe per state change.** Record the answer after a wait or
  merge; do not re-check an unchanged head. Reuse a green result when head and
  digest are unchanged.

## Debugging

- Run a script directly (`bash -x bin/<tool>`) for a trace.
- Confirm config resolution with `ai-devops paths`.
- If a symlink looks stale, re-run `./install.sh`; to remove symlinks use
  `./uninstall.sh` (see [`deployment.md`](deployment.md)).
