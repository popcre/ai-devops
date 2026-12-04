---
summary: System design of the AI DevOps toolkit - reviewer concurrency safety, packet and verdict contracts, and component layout.
kind: living
status: current
read-when: Understanding how the toolkit components fit together
---

# Architecture

## Grok review concurrency safety

Grok reviews are not globally or repository-wide serialized. The wrapper uses
normalized upstream identity only as one input to two narrower controls:

- an exact-session ownership lock serializes mutation, continuation,
  cancellation, and finalization for one caller and named conversation;
- a digest-keyed exact-work record deduplicates one immutable provider call
  across equivalent clones and worktrees.

Stopped or cancellation-uncertain calls retain only their exact-work protection.
The metadata stores prompt and evidence digests, never raw prompt text, tokens,
credentials, environment values, or process command lines. Independent reviews
may run concurrently in the same logical repository.

System design of the AI DevOps toolkit. For the canonical operating guide and
documentation router, see [`../AGENTS.md`](../AGENTS.md).

## What this is

A set of Bash CLI tools that orchestrate a **staged, multi-model coding
workflow**. There is no server, database, or long-running process — every tool is
a script you run from the shell (installed as symlinks in `/usr/local/bin`).

## Components

GitHub request coordination and source-reduction work is tracked in the
[GitHub request reduction plan](../plan_github-request-reduction.md). Read its
STATUS first: current pacing does not establish complete quota coverage or
account-wide request savings. Preserve the existing workflow while proving both.

| Component | File(s) | Responsibility |
|---|---|---|
| Control command | `bin/ai-devops` | `doctor` (health checks), `version`, `paths` |
| Shared-db closeout | `bin/ai-shared-db-closeout-check` | Read-only, fail-closed final ownership check; open relinquished claims still fail until released or actually transferred |
| Workspace safety | `bin/ai-workspace-status` | Read-only git/branch/PR/dirty snapshot + warnings |
| Manual verification | `bin/ai-verify-run` | Provenance-bearing dispatch, duplicate refusal, status, and separately confirmed cancellation |
| Approval review | `bin/ai-review`, `bin/ai-review-pool`, `bin/ai-codex-review` | Exact-source, lifecycle-accounted approval from a registered pool reviewer (default Muse) or the Codex gate |
| Model invocation | `bin/ai-model-call` | Runs one stage with validated arguments and atomic output; never shell-evaluates config |
| Task orchestrator | `bin/ai-run-task` | Immutable seven-stage manifest, artifact chain, fail-closed resume and retry |
| Documentation reachability | `bin/ai-doc-reachability`, `.doc-reachability.json`, reusable workflow | Blocks PR-added, copied, or moved Markdown that no configured root can reach; legacy orphans are not gated |
| Lifecycle | `install.sh`, `update.sh`, `uninstall.sh` | Install/update/remove the toolkit on a host |
| Prompts | `templates/prompts/01..07` | One Markdown prompt per workflow stage |
| Config seed | `config/*.env.example` | Seeds `/etc/ai-devops/*.env` on install |

The public privacy boundary owns a narrow dependency-version parser in
`tools/public-boundary-version-spans.py`. It excludes only proven version
spans in pinned requirements or parsed PyPI package metadata in `uv.lock`;
same-line addresses, comments, URL authorities, credentials and project
identifiers retain their existing checks. Unknown formats and parser failures
retain the original strict scan. Lock metadata recognition uses standard-library
TOML on Python 3.11 or newer; older Python retains the strict lock scan without
an additional dependency. The parser is a helper of the existing boundary tool,
not a separate policy or ignore list. Its adversarial suite runs through the
existing public-boundary test entrypoint.
The same helper recognizes only literal complete RFC1918 standard networks in
direct, unshadowed `ipaddress.ip_network` calls in valid Python. It does not
follow variables or generators, allow bare CIDR text, or exempt comments,
adjacent addresses or nonstandard network masks. Actual host addresses remain
protected. Unknown or shadowed Python contexts retain the strict scan.

The shared-db closeout checker captures `ai-gh` output as bytes and strictly decodes stdout and stderr as UTF-8 on the main thread. Invalid UTF-8 becomes a structured fail-closed result; keep this explicit byte-to-text boundary so subprocess reader threads cannot turn decode errors into missing output.
The checker retries a malformed open-issue listing once and validates the new listing in full. Persistent malformed evidence fails closed. The latch, retry, and every GitHub call share a 15-minute default deadline, configurable up to 30 minutes. The GitHub wrapper receives its own time budget, and file-backed capture lets the checker return even if a descendant retains its output handles.

For lease-free C2 claims, closeout reads every posting signature outside fenced
examples. It requires at least one signature and accepts repeats only when all
signatures are readable and their extracted owner identities match exactly.
A full UUID and its eight-character prefix count as different, as do IDs that
differ in case. Repeated signatures preserve ownership of the claim.
Existing author leases remain authoritative. Missing or
ambiguous attribution fails closed; an eight-hex signature conservatively
blocks any full session UUID sharing that prefix. This read-only compatibility
path runs on Ubuntu and Windows Git Bash/Python 3 and never modifies claims.
Each GitHub request allows up to ten minutes for shared queue admission and
execution; timeout still returns a structured failure and never a pass.

Superseded 2026-11-02 (PR #2309): "missing or ambiguous attribution fails
closed" now applies only to a session whose identity the claim text carries —
that session still fails, named in the structured error. A claim implicating no
session identity no longer fails unrelated sessions' closeout. Lease-owner
authority and eight-hex prefix blocking are unchanged.

## The staged workflow

Seven stages, mapped to models via `/etc/ai-devops/models.env`:

1. **Plan** — GPT-5.6 / Codex, read-only, medium reasoning — `01-opus48-plan.md`
2. **Plan review** — registered pool reviewer — `02-opus-plan-review.md`
3. **Implement** — GPT-5.6 / Codex, workspace-write, medium — `03-gpt55-implement.md`
4. **Diff review** — registered pool reviewer — `04-opus-diff-review.md`
5. **Test** — GPT-5.6 / Codex, workspace-write, medium — `05-gpt55-test.md`
6. **Security review** — registered pool reviewer — `06-opus-security-review.md`
7. **Final review** — registered pool reviewer — `07-opus48-final-review.md`

Review stages receive only read/search tools in a complete disposable snapshot.
Implementation/test stages make the smallest safe change and add tests.

## Data flow of a task run

```
ai-run-task start "task"
  └─ creates .ai/runs/<ts>-<slug>/
       ├─ 00-user-request.md
       ├─ manifest.json             (source + artifact hashes, model roles, status)
       ├─ prompts/                  (exact per-stage prompt artifacts)
       └─ 01..07 outputs            (each consumes the prior named output)

ai-run-task run <run-directory>
  └─ stops on failure, source drift, changed artifacts, or non-APPROVE review
```

Run/review artifacts (`.ai/runs/`, `.ai/reviews/`) are created **inside the
target application repo**, not in this toolkit repo, and are git-ignored.

## Planned reviewer-assisted problem solving

Issue #198 will add a provider-neutral route for a Claude or Codex session that
has exhausted multiple evidence-based diagnostic attempts. The implementation
contract, safety boundaries, tests, and live-installation gates are in the
[`reviewer-assisted problem-solving plan`](../plan_reviewer-assisted-problem-solving.md).
Until its STATUS table proves completion, existing provider skills remain the
only implemented route; do not infer proactive selection from this pointer.

## Reviewer investigation mode (advisory)

Parent issue #253 adds a named look-into-this mode with shell and public
internet in a disposable copy. Formal review stays read-only and never counts
investigation output as a pass. The contract, child issues, and STATUS live in
[`plan_reviewer-investigation-mode-option-b.md`](../plan_reviewer-investigation-mode-option-b.md).
Do not bundle CLI upgrades. Do not implement Grok issue #249 (brokered
integration-review) inside #253; Grok's Option B child is #513.

## Delegate debate continuity

Grok, GLM, and Kimi debates use the provider-neutral
`templates/delegation/debate-turn.md` contract. The parent agent reuses one
named provider session, points it to current files, relays the other model's
actual reasoning, and keeps a consensus ledger. The wrapper keeps provider
identity, permissions, and cache-relevant settings stable; ordinary turn text
carries only changed evidence and objections. A debate stops on verified
consensus, its turn bound, or its cost bound, with unresolved objections stated
plainly.

Kimi resumes an explicit named session but reports no context, cache, token, cost,
or returned-model data in headless mode. Its parent therefore treats session reuse
as transport continuity only. Every material turn re-reads current artifacts, and
the plan's consensus ledger is the durable source after automatic context compaction.
Kimi implementation runs use a wrapper-owned disposable worktree with an owner record,
export the final tree against the original base even if Kimi commits, and clean up from
one lifecycle trap. The implementation profile removes named web and subagent tools,
but its Bash tool can reach the network. That is a documented accepted limit, not a
network sandbox.

Windows review submission has a second, durable lifecycle. `start` preflights the
current process's access to the credential-bearing `KIMI_CODE_HOME`, writes an
allowlisted job record, and launches a hidden worker. `wait` is only an observer:
losing it does not cancel the worker. `status`, `logs`, `result`, `cancel`, and
`recover` operate on the same job record. Only a terminal `session.resume_hint`
allows `completed`; every other unproven worker exit is a failed or recovery-needed
state.

Every named read-only Kimi review uses one private self-contained snapshot, even when
the source is an ordinary clone. The same directory is refreshed and reused for later
turns because Kimi binds sessions to their creation directory. Source-checkout edits
during a review mark its evidence stale without being misreported as Kimi writes.
Callers select `diff`, `plan`, `architecture`, or `analysis`: only `diff` receives the
patch-verdict contract. Large Kimi patches are exposed as ordered 40 KB parts while the
complete sealed patch remains available.

All three delegate wrappers identify repositories from the normalized root path plus
the origin URL and keep caller names separate. Metadata files are atomic and private on
Unix. Legacy path-only Grok and Kimi records migrate when first opened.

## Configuration boundary

Scripts read machine-local config from `/etc/ai-devops/{models.env,server.env}`.
The repo only ships `*.env.example`. `install.sh` seeds the real files once and
never overwrites them. See [`configuration.md`](configuration.md).

## Constraints

## Shared reviewer evidence contract

Every known reviewer name—Grok, Kimi, GLM, Muse, Gemini, Qwen, Codex,
DeepSeek, and StepFun—is known to preflight and the scoreboard so historical evidence stays
readable; only providers `registered` in `config/reviewer-registry.json` (today
Muse, DeepSeek, GLM, and StepFun, plus the Codex approval-gate wrapper; drawn only where preflight reports it usable) receive reviews. Qwen, Gemini, and Grok are quarantined out of the maintained rotation pool (owner instruction 2026-10-13, popcre/ai-devops#1714) but stay installed and callable by name. Claude is absent from the pool (owner instruction 2026-09-30) and never receives a formal or assigned review. Unsupported metadata
is represented as missing, never invented. Scoreboard evidence is
`current`, `stale`, or `unknown`; only a current verdict is usable. Packets seal
each relative file name, byte length, and digest. `ai-review-sandbox` publishes
only after the committed tree, tracked binary diff, and NUL-safe untracked-file
inventory produce the same whole-source digest before and after the copy.
Since issue #711 the snapshot is bounded: a measured-depth shallow fetch
carries the change under review, the base-ref candidates the packet resolver
reads, and the connecting ancestry — never full repository history — and
wrappers forward an explicit `--base` into the build via
`AI_REVIEW_SANDBOX_BASE` so an explicitly requested comparison is never narrowed.
`ai-review-lifecycle` owns normalized upstream identity, one assignment lock,
preflight, running/terminal state, stale-source rejection, report hashing, and
scoreboard append. Provider adapters own only their provider call and response
parsing. Incident reports consume that lifecycle state so copied evidence joins
the exact provider, repository, commit, source digest, run/session, and caller.

- Pure Bash + coreutils + `git`, `jq`, `rg`, `gh`, and the `claude`/`codex` CLIs.
- No network services, no database, no containers.
- Reviews must never mutate the repo.
- Host paths are fixed: `/worksp/ai-devops`, `/etc/ai-devops`,
  `/var/log/ai-devops`, `/usr/local/bin`. Never `/opt/ai-devops`.

## Exact public CBP mapping archive classification (#2395)

The raw transcript archive guard remains mandatory. One existing generated public
CBP current-code mapping in `popcre/designflow-backend`, at exactly
`data/hts-current-codes.jsonl.gz`, is classified as public reference data only
when `tools/public_cbp_mapping.py` proves the canonical origin, committed blob,
unchanged reviewed generator blobs and exact working compressed SHA256 before
bounded decompression. Working generator bytes are bounded to one MiB and hashed
directly with the Git blob header in Python, normalizing only CRLF to LF; Git
clean filters are never invoked. The helper and its tests are explicit reviewer
CI dependencies. The strict nine-field mapping schema allows only the
paired historical `reason`/`confidence` extension. No other repository, path,
archive, new fingerprint, malformed row or additional field is admitted.

Owner: the existing #2395 application-admission repair. Necessity: preserve both
public reference-data delivery and rejection of raw chat archives. Provenance:
public CBP ruling numbers/tariffs/dates/text and public schedule/concordance,
through the pinned existing generator; no customer filings or chat input.
Fingerprint refresh requires a new explicit source/schema review and tests;
there is no automatic refresh or wildcard registry. Consolidation: this helper
is the single narrow classifier used by the existing shared archive predicate,
not a second admission route. Ubuntu and Windows installed proof are separate
from offline source tests.
