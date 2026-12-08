---
summary: Archived reviewer rotation rules superseded by the advisory review model of 2026-10-29.
kind: archive
status: done
read-when: Only for history of old reviewer rotation rules
---

# Reviewer rotation rules

> **Retired reviewers (owner ruling 2026-12-08):** only Codex, GLM, Muse,
> Antigravity and DeepSeek review now. Qwen, Grok, StepFun, Kimi, Hy4 and the
> `ai-gemini` wrapper are retired; text about them below is history.

> **ARCHIVED 2026-10-29** (popcre/ai-devops#2072): superseded by the advisory
> review model in [`plan_skinny-review.md`](../plan_skinny-review.md) (owner ruling
> 2026-10-29: review is advice only). Kept as history; do not follow.

**Scope (owner ruling 2026-10-15):** review is required only in
`popcre/shared-db`. These rules govern that rotation and any review requested
by name elsewhere; nothing outside shared-db waits for a review.

Owner rules, 2026-09-22. They exist because GLM was retired in the shared-db
allocator but stayed registered here, and a session spent an hour trying it.

1. **One source of truth for membership.** The shared-db allocator
   (`popcre/shared-db` `scripts/lib/lanes/reviewer-roster.mjs`, re-exported by
   `scripts/manage-migration-author-lanes.mjs`:
   `REVIEWERS` minus `RETIRED_REVIEWERS` and `QUARANTINED_REVIEWERS`) decides
   who is in rotation. `config/reviewer-registry.json` only mirrors it.
   `bin/ai-reviewer-membership-drift` compares the two and fails on any
   difference; the `Reviewer membership drift` workflow runs it every six hours
   and on registry changes. Providers that review outside the allocator
   (the Codex approval gate) are listed in
   `config/reviewer-membership-scope.json`.
2. **Unreachable reviewer: check membership, then move on.** Run
   `bin/ai-reviewer-membership-drift` or read the registry first. If the
   reviewer is out of rotation, never retry it. If it is in rotation but
   unreachable, move to the next registered reviewer within minutes.
   For a quick per-machine view, `ai-review doctor` prints the registered
   rotation rows with live usable state (via `ai-review-preflight status`),
   with approval-gate helpers listed separately and never as rotation.
3. **Owner policy lands everywhere at once.** A reviewer policy change
   (membership, concurrency, version, restrictions) updates code, config and
   docs in the same change. A rule only in docs is not applied. Example: "no
   limit on concurrent reviews per reviewer" was documented while the allocator
   still made sessions wait.
4. **No per-reviewer concurrency limit.** Never wait for a reviewer because it
   is busy with another review.
5. **CLI versions: a floor, not a pin.** Wrappers enforce a minimum version and
   accept newer ones. A new CLI version is proven by one live, well-formed
   review. It needs no full qualification suite and no Windows run.
6. **No 1Password during a review.** A reviewer wrapper never calls `op`
   while running a review. The installer stores each reviewer secret once in
   a per-user protected store (Windows Credential Manager, or an owner-only
   file); the wrapper reads only that store. `op` is used solely to refresh
   the store at install time or through an explicit maintenance command after
   a stored key is rejected. A review with a missing or rejected key stops.
7. **Reviewer state stays on its home drive.** `~/.local/state/ai-devops` and
   everything under it must never be moved, junctioned, symlinked, or
   redirected to another drive, and disk cleanup must skip it. A junction to
   `D:` broke Grok's credential hard link on 2026-09-23.
8. **Paths must not grow with names.** Reviewer state, temp, and session paths
   use fixed-length identifiers (hashes or short IDs), never the repository,
   worktree, branch, or session name, so a long name cannot push a path past
   Windows limits.
9. **A Muse Contributor 404 is capacity, not a missing model.** Meta reports
   the shared team's Contributor capacity limit as `model_not_found` (HTTP
   404). `ai-muse` relaunches only an answer-free rejection of that kind: at
   most `AI_MUSE_CAPACITY_RETRIES` extra launches (default 6, so 7 attempts
   in all), waiting a jittered, growing delay based on
   `AI_MUSE_CAPACITY_BACKOFF` (default 20 seconds) before each, and it logs a
   `capacity` line on stderr for each relaunch. The code is `bin/ai-muse` and
   its checks are in `tests/test-ai-muse.sh`. Every other failure still stops the
   review; never switch Muse's model or disable it to get past a 404.
10. **Out of credit is told to Albert in the same session.** Owner rule,
    2026-09-24: "the session that hit that error should A) know that that's
    why it failed, and B) tell me in that same session." When a provider
    refuses a run for depleted paid funds or subscription allowance, the GLM,
    Grok, Muse, Qwen, Gemini, DeepSeek and StepFun wrappers distinguish the
    refusal with exit **92**, printing the matching machine and human lines on stderr:

    ```
    AI_REVIEWER_OUT_OF_CREDIT provider=<provider> code=insufficient_quota
    OUT OF CREDIT: <which account, where to add credits>; automatic return requires verified paid balance.
    ```

    Subscription allowance exhaustion has a separate report:

    ```
    AI_REVIEWER_ALLOWANCE_EXHAUSTED provider=<provider> code=quota_exhausted
    ALLOWANCE EXHAUSTED: <provider>; automatic return at provider reset; reset <date and EST/EDT, or unavailable>.
    ```

    Failure detection must inspect provider error channels while the child is
    running; classification after the child exits alone does not prove an
    immediate stop. Keep the original process supervision and uncertain-work
    fences when stopping a refused run. The wrappers record a persistent capacity
    hold, so `ai-review-preflight usable <provider>` refuses the provider.
    A qualified subscription reset may lift only its matching allowance hold;
    depleted paid funds require verified balance recovery or explicit verified
    clearing. Neither a guessed cooldown nor a subscription reset clears a
    separate paid-funds hold. The session that sees exit 92 or either line must, in its very
    next reply to Albert, report the provider and whether subscription quota or
    prepaid funds are exhausted, then rotate to the next reviewer. Never retry the same
    provider, never report it as a generic failure, and never leave the news
    for another session. The shared-db governed-review runner reports the line
    verbatim in its `REFUSED` result with replacement code
    `insufficient_quota`. The classifier is `tools/reviewer_admission.py credit`;
    its fixtures are `tests/fixtures/reviewer-credit/` and its checks are in
    `tests/test-reviewer-credit.sh`. Rate limits and a bare
    `RESOURCE_EXHAUSTED` are not credit failures.

    This prompt stopping guarantee covers qualified credit and allowance
    refusals, not every ordinary reviewer failure. GLM already stops on a fresh
    assistant message with `finish="error"` and preserves its terminal error.
    Other ordinary failures still depend on the provider process exiting or its
    existing timeout; a silent or unqualified failure signal can therefore wait
    beyond 15 minutes. Do not claim all failures are detected immediately or
    stop a legitimate retry, compaction, tool error or quoted assistant content
    merely because it contains an error. Broader terminal-failure coverage
    requires separately qualified provider framing while preserving these
    capabilities.

11. **Credit pause is a one-command switch, not a roster edit.** Owner rule,
    2026-09-30: subscription credit pauses must be as easy as on/off. Use
    `ai-review-preflight quarantine <provider> out-of-credit` to turn a
    provider off and `ai-review-preflight clear <provider>` for an explicit
    verified refill. Automatic subscription restoration requires qualified
    provider-owned reset metadata whose due time has passed, or a fresh
    qualified available observation bound to the same credential profile and
    model as the capacity hold. Either may clear only that matching capacity hold,
    never an authentication, safety, maintenance or membership restriction.
    Passing a reset date restores candidacy, not proof of current capacity or
    permission to skip ordinary readiness and security checks. Opaque account
    identity is required for early positive-observation relief. A qualified exact
    provider reset can lift its own recorded capacity hold without account
    identity; ambiguous reset metadata cannot. Pay-as-you-go
    depletion never clears because a guessed hourly cooldown passed.
    The allocator already skips quarantined providers.
    Never edit `RETIRED_REVIEWERS` or `config/reviewer-registry.json` for a
    credit pause — that path needs two repos, tests, and a review. Reserve
    roster edits for permanent retirement or a real membership change.

### Billing and reset evidence

Albert's October 7, 2026 instruction identifies GLM, Qwen, Gemini and Kimi as
subscriptions, and Muse, Grok, StepFun and DeepSeek as pay-as-you-go. These are
the configured account types, not a claim that every provider product has that
billing model. Subscriptions can have multiple independent quota windows;
pay-as-you-go accounts can also have rate limits or spending caps. A rate limit,
concurrency refusal, authentication error or generic HTTP 402/403/429 must not
be relabelled as depleted funds without specific provider evidence.

GLM reset metadata exists: the [official pinned ZCode quota mapper](https://github.com/zai-org/ZCode/blob/29628c9acdb81b703bbd4080c207a0e7ce5e276e/packages/services/src/usage-stats/providers/bigmodelUsageQuotaMapper.ts)
preserves `nextResetTime` for each quota limit. The [official display consumer](https://github.com/zai-org/ZCode/blob/29628c9acdb81b703bbd4080c207a0e7ce5e276e/packages/ui/src/lib/codingPlanQuotaPresentation.ts)
passes that value directly to JavaScript `new Date`, establishing epoch
milliseconds; its category mapping confirms five-hour and weekly model buckets.
The previous toolkit reader
discarded that field; an earlier report that GLM has no reset metadata was too
broad. `tools/glm_credit.py` preserves plausible epoch-millisecond timestamps
for its already-qualified five-hour and weekly model buckets. Missing,
malformed, stale or implausibly distant timestamps remain unknown without
discarding a valid capacity observation. If multiple model buckets are
exhausted, the reported restoration time is their latest reset only when each
exhausted bucket has a valid reset. The earliest exhausted-bucket reset can
schedule a recheck; it cannot clear the hold while a later independent exhausted
bucket remains. Passing the qualified latest reset lifts only the matching
subscription capacity hold; ordinary checks still decide whether a review runs.
Tool-only limits and subscription `nextRenewTime` do not prove model recovery.
The [official usage rules](https://docs.z.ai/devpack/overview) describe five-hour
and weekly credit windows; [reset cards](https://docs.z.ai/devpack/faq) can restart
those cycles. Exact bucket shape must remain qualified against the official
reader and sanitized installed observations; timestamps
alone are not live proof of refill.

Gemini's authenticated `agy /usage` reader already preserves per-bucket
`reset_time` values, but its qualified response does not establish opaque
account identity. The latest valid reset among all exhausted qualified five-hour
and weekly buckets becomes the allowance hold's `reset_at`; a missing or invalid
exhausted-bucket reset leaves that return time unknown.
Qwen's [official Token Plan FAQ](https://docs.modelstudio.console.alibabacloud.com/en/model-studio/token-plan-personal-faq)
describes a monthly subscription quota reset anchored to the subscription,
not the first day of the calendar month. The exact provider refusal can report
that account's next reset; it is not a qualified non-generating available
observation. Product editions and older quota rules differ, so do not derive an
account's reset from a generic plan duration or a rate-limit retry delay. Do not
infer an account from a home-directory hash or re-enable either subscription
solely because an unqualified date or local cooldown passed. A qualified exact
provider reset may restore matching capacity candidacy without another provider
query; a fresh same-account available observation may restore it sooner.

For the qualified International monthly Token Plan, a fresh typed provider
quota-exhaustion error may state `The quota will reset at MM-DD HH:mm:ss UTC.`
The [official Alibaba Codex guidance](https://www.alibabacloud.com/help/tc/model-studio/codex)
distinguishes token-plan exhaustion from request throttling and identifies the
reported reset time as UTC. Runtime-bound sanitized qualification diagnostics
preserve this actual date grammar. Resolve the omitted year only when exactly
one valid candidate in the observation's UTC year or following year is in the
future and no more than 32 days after that fresh observation. This also handles
December-to-January rollover without assuming the current year. Invalid dates,
including invalid leap days, out-of-window dates, ambiguous candidates, other
plan editions, missing UTC, and time-only messages leave the reset unknown.
The provider supplies the month, day and time; the monthly window only bounds
the unique year resolution and never invents a reset schedule. Only a typed
terminal provider error qualifies; quoted assistant text does not.

When a known subscription reset becomes due, an installation whose existing
qualification was deferred solely by capacity may automatically retry the
existing qualification once for that reset. The recorded wrapper and runtime
subject must still match exactly. A successful qualification returns the
reviewer to the pool through the ordinary readiness checks; authentication,
membership, security and other stronger holds remain binding. An already
qualified reviewer gets no extra live call. The existing hourly watcher and
ordinary readiness checks perform this recovery without a new timer, including
Qwen and Gemini resets recorded from provider errors without a predictive
quota reader. Missing or unqualified reset metadata does not trigger the retry.

Kimi subscriptions reset, but Kimi remains suspended in the current reviewer
registry. Its [official error reference](https://www.kimi.com/code/docs/en/kimi-code/error-reference.html)
distinguishes five-hour, legacy weekly and monthly quota exhaustion from
concurrent-request and membership-verification failures. The current
[official managed usage API](https://github.com/MoonshotAI/kimi-code/blob/main/docs/en/reference/server-api.md)
documents `limit5h`, `limit7d`, `monthTotal` and `monthCode` windows with optional
RFC3339 `resetAt` fields. That newer interface has not qualified the installed
wrapper/account path; no account-specific Kimi reset date or automatic reviewer
activation follows from the documentation. A restored subscription balance
does not remove the separate suspended-membership restriction.

12. **StepFun is in the allocator rotation; Linux is bubblewrap-isolated, Windows
    is folder + test shell (weaker).** Owner instruction 2026-09-25: StepFun
    on Ubuntu only with bubblewrap. Owner instruction 2026-09-30 (MiMo chat,
    *folder + test shell*): Windows may run `review`/`ask` via the pinned
    OpenCode engine inside a disposable remote-less folder with a gated test
    command path (`bin/ai-stepfun-windows-shell`). **Windows is not
    rule-12 equivalent and is not mount-isolated.** On Windows, OpenCode file
    tools are removed (`tools:` map — the only enforcement on pin 1.18.12);
    `implement` is refused; exploration/tests run through the gate
    (`ls`/`cat`, `head -n` for 1–200 lines, and hash-pinned `grep -n -F`
    capped at 200 literal matches, all in-folder, plus allowlisted test
    runners). Residual
    (owner-accepted 2026-09-30): in-folder scripts and runner abuse are
    arbitrary user-level code; network is shared. Linux turns still run under
    bubblewrap with an empty home, /tmp and /run and a cleared environment,
    so the model never sees SSH keys or the agent socket, git or gh
    credentials, the 1Password token, or the Docker socket. The
    commit/remote refusal is an extra end-state check. Accepted exposure on
    Linux: shared network (StepFun API). Owner instruction 2026-09-25 ("put
    stepfun into the reviewer rotation"): the shared-db allocator row
    `stepfun-step-5-preview` (popcre/shared-db PR #3657, 2026-10-02) puts it in
    the rotation. The allocator has no platform field; a machine whose
    `ai-review-preflight usable` reports stepfun unusable skips it.


13. **The maintained rotation pool is Muse, DeepSeek, GLM, and StepFun.**
    Owner instruction 2026-10-13 (popcre/ai-devops#1714, evidence
    `docs/review-waste-recommendation-2026-10-13.md`): "only review shared-db
    work; rotation pool = Muse, DeepSeek, GLM, StepFun (\"Grok got expensive.
    use Stepfun as the 4th.\"); stop maintaining other reviewers' tooling in
    ai-devops but leave installed so they can be called by name."
    shared-db `QUARANTINED_REVIEWERS` therefore carries `grok-4.6`,
    `qwen-3.8-max`, and `gemini-3.8-flash-high`; `config/reviewer-registry.json`
    marks those three absent. Their wrappers stay installed and callable by
    name. To reverse one, remove it from `QUARANTINED_REVIEWERS` and set the
    registry entry back to `registered` in the same change, under a later owner
    instruction.

14. **Discretionary AI review is shared-db-only.** Owner instruction
    2026-10-13 (#1714). Outside `popcre/shared-db`, a review is required only
    when the task class's gate already demands one (installation,
    reviewer-safety, deployment, infrastructure, production, shared-db
    promotion). Ordinary docs, tooling, and non-shared-db code land with no
    review; a review stays available on request by name. Safety gates are never
    skipped. A `small-owner-entry` is a review-*skipping* database override and
    is not a review-requiring gate.

15. **Observation week: fail fast, skip per session, never wait.** Owner
    request 2026-10-21 (#1948, [plan](../plan_reviewer-observation-week.md)).
    The shared review core stops a reviewer that prints nothing for five
    minutes or shows a fatal error, and a reviewer that fails is skipped for
    the rest of that calling session (`ai-review` exits 77; 75 when all four
    are skipped). While the window file is live, reviews go out with
    `--detach`, a sent-but-undecided code head merges as `unreviewed-week`,
    reviewer code and installs are frozen, and `ai-review-posthoc` drains the
    queue afterwards. Shared-db and production gates are unchanged.

---

## Reviewer lookup table (wrapper → pin → reroute)

On Windows host 4837, `AGY_CLI_DISABLE_AUTO_UPDATE=1` still launched the
agy updater. With `true`, agy logged “Auto-update disabled via environment
variable” (commit `3d882148`, #3161). The earlier incident produced usage
text instead of an answer after agy.exe replaced itself (#3160). Those
records omit the exact command and CLI version. The offline tests check
which value reaches agy.

The `ai-gemini` wrapper that still passed `1` was retired by owner ruling
2026-12-08; Gemini reviews run only through `ai-antigravity`.

One unowned reference for "this reviewer is down — which wrapper do I fix,
what pin applies, where do I go next." Membership truth stays with the
shared-db allocator and `config/reviewer-registry.json` (rule 1). This table
does not replace `ai-review-preflight usable <provider>`, which reports the
resolved `wrapper_command` and live `usable` state for the machine you are on.

**Reroute-on-empty policy (after #1183 child 1).** An empty reviewer verdict
(no well-formed VERDICT line, or an empty report) is a **result** failure of
the **review step** — never a PR test-verdict red, and never a PASS. It
reroutes to the next registered rotation reviewer within minutes (rule 2).
Timeout, kill, and rate-limit are **capacity**, not result: they do not
invalidate an existing exact-head approval and do not start a new review
cycle. Out-of-credit (exit 92) quarantines the provider for one hour,
tells Albert in the same session, and rotates (rules 10–11). Muse capacity
404 is capacity: relaunch with backoff (rule 9), not a reroute.

| Reviewer / Provider | Wrapper command | Pin source & match mode | Primary use | Reroute-on-empty / fallback | Notes |
|---|---|---|---|---|---|
| **Claude** | `ai-claude-review` (legacy name; registry refuses) | n/a — absent from pool | Orchestrator/writer only. Never a formal or assigned review. | n/a — never drawn | Removed 2026-09-30 (owner: "take claude out of the reviewer pool"). `ai-review claude` exits 2 via the registry gate. |
| **Codex** | `ai-codex-review` (also `ai-review codex <mode>`) | `CODEX_CMD` in `/etc/ai-devops/models.env` (default `codex exec -m gpt-5.6-sol --sandbox read-only -c model_reasoning_effort=medium`). No entry in `config/provider-cli-versions.json`. | Approval-gate wrapper only (one-shot modes). Not a rotation or overflow reviewer. | Not drawn by the allocator. Gate failures fail closed. | Outside allocator (`config/reviewer-membership-scope.json`). shared-db `RETIRED_REVIEWERS` carries `codex-gpt-5.6-sol` since 2026-09-06. |
| **Grok** (frozen 2026-10-13; not drawn) | `ai-grok-review` (formal); `ai-grok-implement` (isolated edits / investigate) | `config/provider-cli-versions.json`: `supported_version` 1.0.13, `version_match: minimum` (floor, same major). Model pin `grok-4.6` + `dismiss_campaigns`. | Installed, callable by name. Not a maintained rotation reviewer (owner 2026-10-13 #1714; also out of credit 2026-10-13). | n/a — not drawn. | Never call `grok` directly. xAI launch campaigns replace the default model and beat `config.toml`; the installers pin `models.default` and dismiss campaigns. |
| **Muse** | `ai-muse` | Muse Code `1.4.11-R6667.1` (`config/muse-code/version`, Windows; Linux x86_64 stays `1.4.9-R6297.1` in `config/muse-code/linux-x86_64/version`). OpenCode fallback `1.18.12` (`config/opencode/version`). Model pin `muse-spark-1.3-contributor`. Not in `provider-cli-versions.json`. | Rotation reviewer. Default pipeline review provider. | Next registered rotation reviewer. Capacity 404 (HTTP 404 `model_not_found`) = capacity: relaunch ≤ `AI_MUSE_CAPACITY_RETRIES` (default 6) with jittered backoff. | Never switch Muse's model or disable it to get past a 404 (rule 9). |
| **Qwen** (frozen 2026-10-13; not drawn) | `ai-qwen` | `config/provider-cli-versions.json`: `supported_version` null (not pinned; presence sufficient). Model pin `qwen3.8-max`. | Installed, callable by name. Not a maintained rotation reviewer (owner 2026-10-13 #1714). | n/a — not drawn. | Frozen tooling: best-effort, not maintained. Reviews run in a disposable remote-less copy. |
| **Gemini** (frozen 2026-10-13; not drawn) | `ai-gemini` | `config/provider-cli-versions.json`: not pinned there; `ai-review-preflight` binds live qualification to the exact `agy` version **and hash** (hash-pin). Model pin `gemini-3.8-flash-high`. | Installed, callable by name. Not a maintained rotation reviewer (owner 2026-10-13 #1714). | n/a — not drawn. | Frozen tooling: best-effort, not maintained. Headroom: `ai-gemini-usage`. |
| **DeepSeek** | `ai-deepseek-agent` (via `ai-review deepseek <mode> --code-only`) | OpenCode `1.18.12` (`config/opencode/version`). Model pin `deepseek-flash` (DeepSeek V4.1 Flash). Not in `provider-cli-versions.json`. | Rotation reviewer. Also freeform multi-turn debate. | Next registered rotation reviewer. | Formal rotation reviews on the read-only `ai-deepseek-agent`. Any other model id is refused before credential use. |
| **Kimi** | `ai-kimi` | `config/provider-cli-versions.json`: `supported_version` null (not pinned; presence sufficient). Model pin `kimi-code/k3`. | **Absent from rotation** (account out of credit since 2026-09-10). Structurally read-only reviews when active. | n/a — not in rotation. Never retry. | Re-entry requires a reviewed registry change backed by a live well-formed verdict. Historical evidence retained. |
| **GLM** | `ai-glm` | OpenCode `1.18.12` (`config/opencode/version`). Model pin `glm-5.3`. Agent pins in `config/opencode/agent/*.md`. Not in `provider-cli-versions.json`. | Rotation reviewer (restored 2026-09-30). Also explicitly requested second opinion. | Next registered rotation reviewer. GLM never reviews GLM-orchestrated (ZCode) work. | Windows runs `ai-glm` on the Ubuntu host over SSH. |
| **StepFun** | `ai-stepfun` | `bin/ai-stepfun` enforces its own floor 0.1.1 (StepCode). Not in `provider-cli-versions.json`. OpenCode `1.18.12` for the Windows path. Model pin `step-5-preview`. | Rotation reviewer (shared-db row `stepfun-step-5-preview`, since 2026-10-02). Linux: bubblewrap. Windows: folder + test shell via OpenCode (not rule-12 equivalent). | Next registered rotation reviewer. A machine whose preflight reports stepfun unusable skips it. | Windows `implement` is refused. |
| **ZCode** | `ai-zcode` (headless driver only) | n/a | Interactive client (GLM-5.3 desktop agent). **Not a reviewer.** | n/a | No ZCode reviewer, ever (owner ruling 2026-09-17). |
| **MiMo** | `ai-mimo` (headless driver only) | n/a | Interactive client. **Not a reviewer.** | n/a | No MiMo reviewer. |
