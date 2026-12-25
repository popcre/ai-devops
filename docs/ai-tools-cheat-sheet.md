---
summary: Cheat sheet of in-house ai-* commands such as ai-second-opinion with their usage lines.
kind: living
status: current
read-when: Looking up which ai-* command to run and its flags
---

# In-house tool cheat sheet

## ai-kb

Use the [engineering knowledge guide](repository-knowledge.md) for scope and recovery.

```text
ai-kb catalog --repo REPOSITORY [--write]
ai-kb audit [--repo REPOSITORY] [--summary]
ai-kb index --repo PATH [--all] [--incremental] [--download-model]
ai-kb search [--repo PATH | --repos PATH [PATH ...]] [--top K] [--budget N] [--query TEXT]
ai-kb record --repo REPOSITORY --scope SCOPE --kind decision|living|ops|spec --title TITLE [--into PATH#heading | --new] [--supersedes ID] [--retire-old-file auto|in-place|stale|archive]
ai-kb brief [--repo REPOSITORY] [--shared SHARED] [--path PATH] [--symbol SYMBOL] [--engine hybrid|direct|sqlite] [--reviewer] [--task ID]
ai-kb note [--task ID] --scope SCOPE --session SESSION [--share]
ai-kb resume --task ID [--scope SCOPE]
ai-kb pending
ai-kb reconcile --task ID --scope SCOPE --session SESSION
ai-kb delivery
```

Brief reads a UTF-8 task from stdin. `--task` explicitly opens that task's notes;
without it, the brief contains no temporary notes. Note and reconcile read a JSON event.
Omitting `--task` on note creates and retains a private worktree task ID.
`--share` posts only public-safe temporary notes for the matching issue.
Resume reads all scopes when `--scope` is omitted. Pending prints pending, review-date
and ending-issue counts; dates and closed issues flag notes but never hide them.
Delivery requires a trusted authority and current grant (loaded from the fixed
host path `/etc/ai-devops/` on Linux or `%ProgramData%\ai-devops\` on Windows,
with no CLI or environment override). Built-in checker
`popcre/ai-devops:staff-message` (schema 1) allows only `direct-message` text
with no attachments and no operations, matching either an approved SHA-256
digest or an approved template. When no authority is configured, it fails
closed with `trusted-delivery-authority-unavailable` and the action must be
withheld. A local authority pass is cooperative exact-byte preflight only, not
remote server-side interception.
To record a successful recheck for Stop, supply the same delivery arguments,
`--receipt PATH` containing the receipt object and `--stop-session SESSION`.
Use the session identifier from the completion hook. The recheck can never
turn an unverified receipt into permission to send.
Brief defaults to hybrid retrieval; use `--engine direct` to roll back to direct lookup. `--reviewer` always uses direct lookup. Only `ai-kb index --download-model` downloads the offline model.
For `ai-kb record`, `life` accepts only `"lasting"` and refuses `temporary` or
`uncertain` items. Unverified business rulings remain `proposed`.

Exact usage lines, copied from each tool's own usage text on 2026-10-21. Read
this instead of running `--help`. If a line here fails, the tool changed: rerun
its help and update this page in the same pull request.

## Second opinions (`bin/ai-second-opinion`)

`bin/ai-review` was deleted in #2131. A reviewer is now asked by name:

```text
ai-second-opinion PROVIDER review [--repo DIR] [--base REF] (--prompt-file F | TEXT...)
ai-second-opinion PROVIDER ask [NAME] [--repo DIR] (--prompt-file F | TEXT...)
ai-second-opinion PROVIDER doctor [--live]
```

PROVIDER is codex, glm, muse, antigravity or deepseek — the only five
reviewers, in their fixed fallback order (owner ruling 2026-12-08); `ai-glm`
and `ai-muse` are shortcuts. Review is advice only; CI's reviewer is
`bin/ai-review-simple`. The review that authorizes an
installation operation is `ai-review-install` below.

Every first turn (and `ai-deepseek-agent send`) is refused with exit 2 unless
its brief fills every section of the
[second-opinion brief template](../templates/delegation/second-opinion-brief.md),
including the source problem's quoted evidence behind your decision.

## Autonomous Codex execution (`bin/ai-codex-exec`)

```text
ai-codex-exec doctor [--live] [--model MODEL] [--effort low|medium|high|xhigh|max]
ai-codex-exec run [--repo DIR] [--worktree] [--base REF] [--pg] [--pg-db NAMES] [--pg-extensions LIST] [--model MODEL] [--effort low|medium|high|xhigh|max] [--full-access] [--no-link-packages] [--network] [--keep-extra-ca-certs] (--prompt-file FILE | --prompt TEXT)
ai-codex-exec list | status RUN_ID | cleanup (RUN_ID | --all-clean) [--force]
```
(`high`, `xhigh`, and `max` are allowed for Luna/Terra models; Sol allows `low` or `medium`; Astra is blocked for helper/execution work.)

## ai-review-install (`bin/ai-review-install`)

```text
ai-review-install --provider P --implementer ENGINE --operation NAME --base REF --tests CMD [--repo DIR] [--timeout S]
```

The exact-head review for one `authorize-install` operation
(`first-managed-install`, `legacy-managed-launcher-refresh`,
`partial-managed-launcher-recovery`, `stale-linux-manifest-recovery`). Prints
the report path for `--review-report` and `--reviewer-approval`. Procedure:
`docs/deployment.md`.

## ai-task-gates (`bin/ai-task-gates`)

```text
ai-task-gates start --class CLASS [--reason TEXT] [--base REF]
ai-task-gates check --before ACTION [--acknowledge TEXT] [--reviewer-approval REPORT] [--target-head SHA]
ai-task-gates explain [--json] [--base REF]
ai-task-gates status | end
```

ACTION: `review code-only-review pr-wait ship deploy database database-read infrastructure
production shared-db-promotion application-workflow`. Classes are listed in the
global rules.

### Business evidence before shipping source changes (#3625)

For POP repositories, local `ship` and `deploy` checks on application source
require `--business-evidence FILE`. Start with the business-rules application
map and check the relevant section's authority and the app process. Use
a temporary JSON file outside the repository. Example for CRM #91:

```json
{
  "topic": "customers-contacts-and-organizations.md",
  "quote": "A contact qualifies only through a relationship with a company currently labeled Active Customer or Potential Customer.",
  "test": "src/features/crm/buyerExcel.test.ts",
  "include": "ACTIVE_CUSTOMER",
  "exclude": "OTHER"
}
```

Use a verbatim passage of at least 30 characters from the current canonical
topic. The check reads that topic from popcre/shared-db main and looks for
two distinct literal examples in a staged or committed test. Use synthetic
examples only. The local task record stores the evidence. Run the tests and
record the result and any other relevant rules in the work record. This
check verifies references. It cannot judge the meaning of an assertion,
decide whether a passage applies, or prove that tests passed.

For purely technical changes with no business decision, supply
`--technical-only "specific reason why business behavior is unchanged"`.
The reason is recorded and must be at least 20 characters. Do not use this
for a missing rule, failed lookup, or undocumented assumption. Documentation
alone requires neither option. This is a local agent check, independent of
merge policy. Direct pushes and read-only answers do not invoke it automatically.

Use `database-read` for bounded read-only verification, with fresh target identity
proof and a server-enforced READ ONLY transaction that is rolled back. It admits
no SQL writes, schema changes, refreshes, locks, promotion or application writes.
The gate records admission; it does not execute SQL or enforce the connection.
Keep credentials and private rows out of public output. Use `database` for mutations;
all existing mutation prohibitions remain in force. Never reclassify a write as a read.

In `u2giants/theoracle`, use `oracle-answer-model-read` to verify the configured
production answer model. Albert granted standing authorization for this read
only. Use authenticated `GET /models` on Oracle Brain and report only the
effective answer model. Changes to model settings use the normal production gate.

For the exact Item Master #691 sandbox release, use the committed application
release target with `--item-master-hts-sandbox`. The source and live column
checks are described in [the sandbox release rules](context-spec.md).

## ai-muse (`bin/ai-muse`; needs `AI_MUSE_CALLER=claude` or `codex`)

```text
ai-muse new <name> [--base REF] [--assert-head SHA] --prompt TEXT|--prompt-file FILE|stdin
ai-muse ask <name> [--base REF] [--assert-head SHA] --prompt TEXT|--prompt-file FILE|stdin
ai-muse implement <name> [--base REF] --prompt TEXT|--prompt-file FILE|stdin
ai-muse list | show <name> | transcript <name> | reconcile <name> | delete <name> | doctor
```

## ai-fleet-sync (`bin/ai-fleet-sync`)

```text
ai-fleet-sync [--target SHA] [--allow-untested REASON] [--hosts a,b,...] [--dry-run] [--keep-days N] [--timeout MINUTES]
```

Updates every development host in `config/fleet-hosts.tsv` to one merged SHA
whose tests passed (default: the newest one on `main`; an untested `--target` is
refused without `--allow-untested`). One machine per platform goes first and the
rest follow only if it passes. Prints one line per host: `OK`, `WARN`
(installed, DeepSeek doctor or memory sync failed), `FAIL`, `STOP` (unchanged,
the first machine failed), `BLOCK` (unreachable or already newer) or `PLAN`
(dry run). Exit 0 only when every host is `OK`. Host log:
`~/.ai-devops-fleet-sync/<sha8>.log` on each host.

## ai-pr-wait (`bin/ai-pr-wait`)

```text
ai-pr-wait <pr-number> --timeout-minutes N [--fit-tool-call] [--allow-unqueued] [--repo OWNER/NAME] [--reviewer-approval REPORT]
```

`--timeout-minutes` defaults to 60 (owner ruling 2026-10-21, #1962); run the wait
in the background rather than a `sleep` loop.
Queue the pull request first: `bin/ai-gh pr merge <pr> --auto` (merge-queue
repositories only; prose runs `bin/ai-doc-safety` first). Exit 4 (`NOT QUEUED`)
means it is open, ready, unqueued and has no auto-merge, confirmed 60 seconds
apart: queue it and wait again, or pass `--allow-unqueued` to wait on purpose
(Albert reviews it first, check results only, or no merge queue).
On `STILL-WAITING` rerun the printed command.

The waiter names the reason it stopped, each with one what-to-do line:
`billing lock` (account spending limit — only the owner can fix the payment
side), `capacity/infra` (timeout/kill/rate-limit — park and retry, not broken
code), `review-step` (empty reviewer verdict — never reddens the PR verdict),
`queued too long` and `still queued at the deadline` (usually no runner for a
required label, or a runner that accepted the job but never started it — look
at the merge_group run's jobs), and per-check `detail=` lines naming the real
failing test. Advisory-only failures never end the wait (#2094).

## ai-doc-safety (`bin/ai-doc-safety`)

```text
ai-doc-safety [--changed BASE] [tree] [-- path...]
```

Exit 0 = both doc invariants hold; required before a prose-only merge.
The prose lane runs `ai-doc-safety --changed origin/main` on a clean worktree.
It checks changed files with the usual fixture exclusions. Deleting or renaming a
file also checks links in unchanged Markdown. CI's doc-safety job scans the full tree.
Each check prints progress and stops at `AI_DOC_SAFETY_TIMEOUT` seconds
(default 300), exiting 1 instead of hanging.

## ai-blocker-watch (`bin/ai-blocker-watch`)

```text
ai-blocker-watch find <words...> [--all]
ai-blocker-watch link <blocked owner/repo#M> <blocker owner/repo#N>
ai-blocker-watch list | cancel <wait-id> | reap [--dry-run] | alarm [--dry-run]
```

`wait` and `has-wait` are inert: use `ai-pr-wait` or leave the issue as the card.

## GitHub measurement qualification (#660 under #658)

These are explicit, bounded observation/analysis tools, not normal routing.
Owner: the #658 coordinator; consolidate interfaces into the existing reporter
after qualification rather than creating a second telemetry service. Keep raw
artifacts in protected local state; publish only scrubbed aggregates.

```text
python3 tools/github-requests/report.py MEASUREMENTS_DIRECTORY
python3 tools/github-requests/report.py --qualify-wait --source-root INSTALLED_CHECKOUT --manifest /etc/ai-devops/install-manifest.tsv --receipt PRIVATE_NEW_RECEIPT -- PR --repo popcre/ai-devops --timeout-minutes N
python3 tools/github-requests/replay.py --repository CHECKOUT --measurements PRIVATE_FROZEN_INPUT --output PRIVATE_NEW_DIRECTORY
python3 tools/github-requests/compare.py PRIVATE_BASELINE_JSON PRIVATE_CANDIDATE_JSON
```

The ordinary reporter is offline. `--qualify-wait` explicitly launches one live
waiter, preserving its output and exit status. On Linux its live parent retains
the clean installed Git generation, sealed loaded bytes and bounded kernel
clock. An unavailable source boundary preserves the original waiter with an
unknown receipt; it never upgrades ordinary/historical events. Remote timestamp
qualification explicitly assumes GitHub's published UTC reference and includes
timestamp resolution. Bootstrap and total observation time remain in receipts.
Cancellation reaps only the owned child group. Use this for necessary real PR
work; never manufacture activity to reach sample thresholds.

For an installed-owner Linux observation whose canonical manifest is readable
only by the installer, `--manifest-fd READ_ONLY_FD` accepts an inherited,
read-only descriptor to that same canonical manifest. It does not accept a
copied manifest or grant source authority to arbitrary descriptors. A bounded
parent descriptor-limit lease restores the child's original limit before
execution; neither checkout permissions nor the owner's credentials change.

Replay is Linux-only offline analysis of the frozen historical helper pair,
using a local upstream stub and virtual clock. It does not make HTTP requests
or recreate missing historical arrivals, heads or live detection times. The
comparison validates paired operation/outcome cases, minimum twenty outcomes
per operation and conservative latency bounds. It cannot authenticate edited
JSON or grant programme acceptance; unknown costs stay null.

The finite version-matched counter build and live managed-read API are documented
in [the existing counter guide](../tools/github-requests/instrumented-gh/README.md).
The full observer route failed local timing overhead and must remain explicit
qualification machinery; passing direct counter timing is a separate result.

For a native Windows waiter observed by a Linux parent with existing verified
SSH access:

```text
python3 -I tools/github-requests/remote_wait.py --host WINDOWS_HOST --source-root WINDOWS_INSTALLED_CHECKOUT --receipt PRIVATE_NEW_RECEIPT --read-only-no-stdin --timeout-seconds 3600 -- PR --repo popcre/ai-devops --timeout-minutes 55
```

Create the receipt's owned mode-700 parent first. `--read-only-no-stdin`
explicitly reserves input for controller acknowledgments; it is not a general
interactive-command wrapper. Binary output and original exit status are
preserved. Windows snapshots use only verified existing standard temporary or
Program Files parents, pinned before fresh private creation, without changing
existing permissions. Source scope is raw Git `bin/tools/config`; Linux EOL
attribute materialization is a distinct scope. Dangerous privileges present in
the original context leave immutability unknown. The explicit finite read
profile removes privileges only from its owned child, preserving the parent.
The Linux parent's bounded clock brackets `process_resumed` through event
arrival; startup and SSH delay are included. GitHub UTC and one-second timestamp
resolution are explicit assumptions; this grants no Windows clock bound.
Connection loss, timeout and cancellation stop only owned work and clean up its
snapshot. Internal Windows controller handles are not operator-supplied source
or clock authority.

An explicitly counted native Windows read adds
`--counter-manifest WINDOWS_BUILD_JSON --expected-counter-manifest-sha256 SHA256`
to that controller and replaces the trailing waiter arguments with the supported
finite `issue view` or `pr view` read. The counter build must match the actual
vendor version and its complete source binding. Installed-source custody and
counter-build custody are separate checks. This mode preserves the original
shared admission, authentication, output and exit status; it does not replace
the vendor executable or enable global routing. Configuration metadata must
prove the original credential namespace is private to trusted principals.
An unsupported namespace refuses qualification without reading credentials or
changing permissions; the ordinary installed route remains available. Numeric
receipts distinguish primary writes, external writes and invocations; absent
whole-program HTTP or GraphQL costs remain unknown.

## shared-db scripts (in a `popcre/shared-db` checkout, run with `node`)

These have no `--help`; an unknown flag prints the supported list. The lane
lines are the most-used ones in shared-db's own docs; recovery flags are in
that repository's runbooks.

```text
node scripts/run-governed-review.mjs --issue N --pr N --head-sha SHA --reviewer NAME [--wrapper W] [--worktree PATH] [--review-slot S] [--tests CMD] [--skip-doctor]
node scripts/manage-migration-author-lanes.mjs --queue-audit
node scripts/manage-migration-author-lanes.mjs --audit | --abandonment-audit | --reviewer-capacity
node scripts/manage-migration-author-lanes.mjs --prepare-preview-dispatch <issue> [--admit-issue <issue> --pr <pr>]
node scripts/manage-migration-author-lanes.mjs --return-issue <n>
node scripts/manage-migration-author-lanes.mjs --release-duplicate-claim <claim> --owner <exact-owner> --confirm-finished
```
