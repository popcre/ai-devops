---
summary: Albert's dated standing rulings quoted verbatim, with the rule each one changed.
kind: spec
status: current
read-when: Checking or adding an owner ruling
---

# Owner rulings (verbatim)

Albert Hazan's dated standing rulings, quoted exactly. The global rule files
keep only the current rule in one line plus a pointer here; the procedures
that apply each ruling live in `docs/standing-rules-details.md`. Add a new
ruling here with its date, exact words, and what it changed.

## 2026-09-28 — no human approval

Verbatim: "never ask a human to approve. as i have said at least 1000 times, i
am a solo vibe coder with no technical knowledge. ai has to do everything for
me without asking me to do manual things. institute that."

Current rule: no human approval is ever requested; assigned AI reviewers gate
technical actions through an explicit exact-input APPROVE; AI performs every
manual step itself; only business-meaning questions go to Albert.

Never ask a human to approve technical steps; AI performs manual steps and asks Albert only business-meaning questions.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.no-human-approval-2026-09-28-no-human-approval","kind":"rule","scope":"no-human-approval","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-09-28--no-human-approval","terms":["human approval","no manual steps"],"bindings":["docs/owner-rulings.md"],"includes":["Never ask a human to approve technical steps; AI performs manual steps and asks Albert only business-meaning questions."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-09-28 — no separate production reviewer identity (popcre/shared-db#3656)

Verbatim: "i don't need an independent production reviewer. remove that
requirement"

Current rule: shared-db manual production recovery needs no separately
registered reviewer identity; the allocator-assigned exact-head APPROVE and
every other evidence gate still apply.

Shared-db production recovery requires no separately registered reviewer identity.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.no-separate-prod-reviewer-2026-09-28-no-separate-production-reviewer-identity-popcre-shared-db","kind":"rule","scope":"no-separate-prod-reviewer","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-09-28--no-separate-production-reviewer-identity-popcreshared-db3656","terms":["production reviewer identity"],"bindings":["docs/owner-rulings.md"],"includes":["Shared-db production recovery requires no separately registered reviewer identity."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-10-02 — AI may launch the shared-db promotion workflow

Verbatim: "let AI launch it and remove that rule permanently."

Current rule: an AI session may launch the merged-preview run of the activated
automatic migration promotion workflow for an approved, merged change after
`ai-task-gates check --before shared-db-promotion` passes. It authorizes no
manual production command, other repository, or bypass of the workflow's
checks.

AI sessions may launch the merged-preview run of the shared-db automatic migration promotion workflow after gate checks.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.ai-launch-shared-db-promotion-2026-10-02-ai-may-launch-the-shared-db-promotion-workflow","kind":"rule","scope":"ai-launch-shared-db-promotion","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-10-02--ai-may-launch-the-shared-db-promotion-workflow","terms":["shared-db promotion","automatic migration"],"bindings":["docs/owner-rulings.md"],"includes":["AI sessions may launch the merged-preview run of the shared-db automatic migration promotion workflow after gate checks."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-10-13 — discretionary review is shared-db-only (popcre/ai-devops#1714)

Current rule (recorded in `docs/standing-rules-details.md`): outside
`popcre/shared-db`, dispatch a review only when the task class's gate demands
one.

## 2026-10-14 — database writes skip the second AI

Verbatim: "Our own safety rules require a second AI to approve database writes.
Remove that rule."

Current rule: no assigned AI reviewer APPROVE is required for a database
write. Every other gate stays: task declaration, class escalation,
protected-class seals, target identity proof, claim rules, and live proof.
`ai-task-gates check --before database` opens without `--reviewer-approval`.

Database writes require no second AI APPROVE verdict; identity, target, claim and live-proof gates still apply.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.db-writes-skip-second-ai-2026-10-14-database-writes-skip-the-second-ai","kind":"rule","scope":"db-writes-skip-second-ai","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-10-14--database-writes-skip-the-second-ai","terms":["database write approval","second AI"],"bindings":["docs/owner-rulings.md"],"includes":["Database writes require no second AI APPROVE verdict; identity, target, claim and live-proof gates still apply."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-10-15 — review is required only in popcre/shared-db

Verbatim, from Albert's chat: "we turned off reviewing in all repos aside from
shared-db. why is this waiting for a review?"

Current rule: only `popcre/shared-db` requires an AI review. No other
repository's PR, merge, or task waits for one; a task-class gate that still
names a review outside shared-db is stale and does not apply.
Scope (clarified 2026-10-22, #1962): this ruling covers PR and code-review
gates only; it does not repeal the standing safety rule that the assigned AI
reviewer's explicit APPROVE gates every technical production action, so
`ai-task-gates check --before production` stays enforced in every repository.

## 2026-10-21 — ai-pr-wait defaults to 60 minutes; no new wait tooling

Verbatim, from Albert's chat: "add NO new tooling"; the waiter default was
raised to 60 minutes on purpose and runs in the background.

Current rule: `bin/ai-pr-wait` keeps its 60-minute default deadline and is run
in the background; the explicit `--timeout-minutes` flag is optional. This
supersedes the #1183 child 3 requirement that every `ai-pr-wait` call name an
explicit deadline. A lone `sleep` is legitimate; sleep-in-a-loop shapes are
refused by the pr-poll-guard hook, not by a blanket permission deny (#1962).

bin/ai-pr-wait defaults to a 60-minute deadline in the background; add no new wait tooling.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.ai-pr-wait-60m-default-2026-10-21-ai-pr-wait-defaults-to-60-minutes-no-new-wait-tooling","kind":"rule","scope":"ai-pr-wait-60m-default","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-10-21--ai-pr-wait-defaults-to-60-minutes-no-new-wait-tooling","terms":["ai-pr-wait","wait tooling","60 minutes"],"bindings":["docs/owner-rulings.md"],"includes":["bin/ai-pr-wait defaults to a 60-minute deadline in the background; add no new wait tooling."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-10-21 — reviewed install authorized for the edge-dev repair release

Verbatim, from Albert's chat: "yes" (after: "The reviewer says we can finish
with one extra safety blessing. That is only for putting the software on this
machine. It does not break your earlier rule about reviews for our fixes.").

Current rule: the one-time reviewed install of the merged edge-dev repair
release (plan `plan_edge-dev-reviewer-repair-no-review.md` step 7) is
authorized. That reviewed install is an install-time safety authorization,
not a merge gate on the repair PRs. The earlier "only shared-db requires an
AI review" rule still governs PR merges everywhere else.

## 2026-10-23 — no PR reviews by Albert; AI merges; DesignFlow merges on sandbox-albert

Verbatim, from Albert's chat: "i don't review pull requests, you must merge
everything", then refined the same day: "merge to sandbox-albert, not develop.
open a PR to develop".

Current rule: Albert never reviews or merges pull requests; the AI does every
merge. For the DesignFlow repos the AI's merge target is the user sandbox
branch (`sandbox-albert` / `albert-2sandbox`) — pushing it auto-deploys the
sandbox (alsand) — and the AI opens the PR from that branch to `develop`
without merging it. This supersedes the earlier "DesignFlow goes from Albert's
sandbox branch to develop, never self-merged" insofar as it waited on Albert:
nothing waits on him; the develop PR simply stays open.

## 2026-10-27 — on-machine secret exposure: redact, do not rotate

Verbatim, from Albert's chat: "if the keys were not published outside of
this computer then no need to rotate, just redact them from where they
appeared."

Current rule: when a secret's only exposure is the local AI session
transcript on this machine (no GitHub, logs, or third-party systems received
the value), the remedy is in-place redaction of every occurrence on this
machine, not credential rotation. Applied 2026-10-27 to the PopDAM session
transcript on hetz (one Supabase sb_secret value; 7 occurrences redacted,
zero remaining); rotation plan `plan_credential_rotation_20261027.md` in
u2giants/popdam3 was cancelled by this ruling (issue #551).

## 2026-11-02 — on-machine exposure is never a rotation

Verbatim, from Albert's chat: "if a credentials was exposed only on this
computer, redact it from wherever it appeared and leave it."

Current rule: restates and hardens the 2026-10-27 ruling, which the global
rules and `secrets-to-1password` never carried, so a session rotated the shared
production database password on 2026-11-01 after printing a fragment of it only
in its local session. Test first: did the value reach anywhere off this
computer, such as GitHub, CI logs, or an outside service? If not, redact and
leave it. The AI provider processing the session and the private backups of its
transcript do not count as publication; redact the backups too. Published
values still rotate.

Credentials exposed only on this computer are redacted in place and never rotated; published credentials rotate.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.local-credential-redact-only-2026-11-02-on-machine-exposure-is-never-a-rotation","kind":"rule","scope":"local-credential-redact-only","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-11-02--on-machine-exposure-is-never-a-rotation","terms":["credential exposure","redact not rotate"],"bindings":["docs/owner-rulings.md"],"includes":["Credentials exposed only on this computer are redacted in place and never rotated; published credentials rotate."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-10-29 — reviewer system rebuilt simply, four reviewers

Verbatim, from Albert's chat: "rebuild it simply, but with 4 reviewers, not
2."

Current rule: the reviewer system is rebuilt per
`plan_simple-reviewer-rebuild.md` (issue #2041). The reviewers are Muse, GLM,
DeepSeek and StepFun. Reviews run in CI on the PR head, not from chat
sessions, and carry no lease, budget, allowlist or provenance layer. Patching
the old path (#1993, #2000) is dropped. The observation-week freeze lifts at
the plan's step 4.

## 2026-10-29 (afternoon) — review is advisory, never a gate

Verbatim, from Albert's chat: "this past week where i didn't have to deal
with reviewer errors was the first time in 10 months where things actually
got done ... you need to find a way to cut more reviewer 'fat'."

Current rule: review is advisory and never blocks a merge. One reviewer per
PR rotates through Muse, GLM, DeepSeek and StepFun. It runs once per PR in CI
and skips docs-only PRs. Every other reviewer gate, hook, instruction and job
is removed per the REVISION section of `plan_simple-reviewer-rebuild.md`.
Production keeps owner authorization only. This supersedes earlier rulings
that require an exact-head APPROVE.

AI review is advisory only and never blocks a merge; findings become review-finding issues.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.review-advisory-never-gate-2026-10-29-afternoon-review-is-advisory-never-a-gate","kind":"rule","scope":"review-advisory-never-gate","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-10-29-afternoon--review-is-advisory-never-a-gate","terms":["advisory review","never blocks merge"],"bindings":["docs/owner-rulings.md"],"includes":["AI review is advisory only and never blocks a merge; findings become review-finding issues."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-10-29 (evening) — production promotion is automatic, never the owner's

Verbatim, from Albert's chat: "the owner (me) is non-technical and not
qualified to authorize promotion to production. That has to be done
automatically by the ai agent."

Current rule:
- No step anywhere may wait for Albert to authorize production.
- An AI agent promotes merged shared-db changes to production automatically once the preview rehearsal and tests pass and the advisory review has no open real findings (any `review-finding` issue on that change is resolved).
- This is the only point where a review result is checked. Merging still never waits.

AI automatically promotes merged shared-db changes to production once preview rehearsal, tests and review-finding checks pass.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.auto-prod-promotion-2026-10-29-evening-production-promotion-is-automatic-never-the-owne","kind":"rule","scope":"auto-prod-promotion","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-10-29-evening--production-promotion-is-automatic-never-the-owners","terms":["automatic promotion","production promotion"],"bindings":["docs/owner-rulings.md"],"includes":["AI automatically promotes merged shared-db changes to production once preview rehearsal, tests and review-finding checks pass."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-11-20 — a closed review finding never holds production

Verbatim, from Albert's chat: "nothing should be allowed to hold other work
back for 20 hours."

Current rule:
- Only an open `review-finding` issue holds a change out of production. Closing it, for any reason, releases promotion at once.
- The former 24-hour hold after a "not planned" close is removed (popcre/shared-db#6909). It had stopped every later migration behind one closed finding.

Only an open review-finding issue holds promotion; closing it releases promotion immediately with no 24-hour wait.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.closed-finding-no-hold-2026-11-20-a-closed-review-finding-never-holds-production","kind":"rule","scope":"closed-finding-no-hold","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-11-20--a-closed-review-finding-never-holds-production","terms":["closed review finding","24 hour hold"],"bindings":["docs/owner-rulings.md"],"includes":["Only an open review-finding issue holds promotion; closing it releases promotion immediately with no 24-hour wait."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-10-29 (night) — freeze off; reviewers preferred, never required

Verbatim, Albert's chat: "take off the freeze and make reviewers preferred but
not required. now that's unblocked".

Current rule (issue #2041):
- The observation-week freeze ends now. The window file is removed on every
  host; nothing is frozen and no merge is labelled `unreviewed-week`.
- AI reviews keep running as advice and are preferred, but no ruleset, branch
  protection, gate or instruction may require an AI-review check or an
  APPROVE verdict to merge, deploy, install, or touch shared-db, production or
  infrastructure. Test checks and non-review production safety gates stay.
- This supersedes every earlier ruling that required an exact-head APPROVE.

Reviewers are preferred but never required to merge, deploy, install or touch infrastructure.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.freeze-off-reviewers-preferred-2026-10-29-night-freeze-off-reviewers-preferred-never-required","kind":"rule","scope":"freeze-off-reviewers-preferred","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-10-29-night--freeze-off-reviewers-preferred-never-required","terms":["reviewers preferred","not required"],"bindings":["docs/owner-rulings.md"],"includes":["Reviewers are preferred but never required to merge, deploy, install or touch infrastructure."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-10-30 — lean required checks (issue #2172)

Verbatim, Albert's chat: "can we bypass/eliminate some or all of the automatic
checks?" then "yes. and do it in a permanent way in the ai-devops repo so that
it hits all apps/harnesses on all machines". Also ordered killed permanently:
the shared-db rule "one licensor per change" for curated Master Data loads.

Current rule:
- A merge-blocking check must directly prevent production-data damage or a
  secret leak. Process, ownership, claim, lease, evidence-pair, handoff,
  hygiene and broad test-suite checks are advisory or removed.
- A required check that hangs or flakes is dropped from the required set at
  once, then repaired.
- Curated Master Data loads may cover any number of licensors in one change.

Only checks preventing production-data damage or credential leaks may block a merge; multi-licensor Master Data loads are allowed.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.lean-required-checks-2026-10-30-lean-required-checks-issue-2172","kind":"rule","scope":"lean-required-checks","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-10-30--lean-required-checks-issue-2172","terms":["lean required checks","merge blocking checks","one licensor"],"bindings":["docs/owner-rulings.md"],"includes":["Only checks preventing production-data damage or credential leaks may block a merge; multi-licensor Master Data loads are allowed."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-10-31 — Entire Gates stays connected, advisory only

Albert's words: "keep the Entire Gates service connected, we're still in the
process of testing & implementing. nothing should rely on it or be blocked by
it"

- The Entire Gates check is never a required check, merge gate, or input to
  any wait, merge, or promotion decision.

## 2026-11-03 — DesignFlow sandbox releases are not confined to one computer

Verbatim, from Albert's chat: "get rid of that rule" — said after the rule was
explained to him as: sending sandbox updates out "may only go out from one
designated work computer — so the test site can never be changed from just any
machine. This computer is not on that list; the Linux one is."

Current rule: the DesignFlow source-release confinement is removed for
designflow-tracking, designflow-frontend and designflow-item-master. Their
sandboxes deploy like designflow-backend: an ordinary `sandbox-albert` branch
push after `ai-task-gates check --before deploy` opens on the machine doing the
work (the owner-authorization route, carrying Albert's quoted authorization,
applies as for backend). The closed qualified-Linux source-release lane is no
longer required for these three repositories.

DesignFlow sandbox releases may deploy from any authorized working machine via sandbox-albert.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.dflow-sandbox-any-host-2026-11-03-designflow-sandbox-releases-are-not-confined-to-one-compute","kind":"rule","scope":"dflow-sandbox-any-host","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-11-03--designflow-sandbox-releases-are-not-confined-to-one-computer","terms":["designflow sandbox","release confinement"],"bindings":["docs/owner-rulings.md"],"includes":["DesignFlow sandbox releases may deploy from any authorized working machine via sandbox-albert."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-11-03 — Oracle keeps the recall-ai meeting recorder

Verbatim, from Albert's chat: "Oracle still needs the meeting recorder" — said
after being told recall-ai had been retired on 2026-09-24 and was blocked on
Linux.

Current rule: recall-ai stays retired from the machine-wide catalog, but the
Oracle project's own tracked `.mcp.json` entry is authorized on every machine.
The Linux remote launcher allows its `op://` reference (#2324).

recall-ai stays retired globally but remains authorized inside Oracle project configuration.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.oracle-keeps-recall-ai-2026-11-03-oracle-keeps-the-recall-ai-meeting-recorder","kind":"rule","scope":"oracle-keeps-recall-ai","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-11-03--oracle-keeps-the-recall-ai-meeting-recorder","terms":["recall-ai","meeting recorder","oracle"],"bindings":["docs/owner-rulings.md"],"includes":["recall-ai stays retired globally but remains authorized inside Oracle project configuration."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-11-17 — Sol reasoning default; lead-and-helper plans

Verbatim, from Albert's chat: "wherever there's a standing rule naming
GPT-5.6, take it out and replace it with 'latest sol model'. don't block
anyone from using medium, just have it default to low."

Current rule: the latest Sol model defaults to `low` reasoning; `medium` is
allowed. `high` and `none` stay excluded — that part of the 2026-07-16 rule
was not withdrawn (session's reading; change it if Albert says otherwise).

Same day, on implementation plans, Albert chose the lead-and-helper pairs:
"opus low+haiku high / glm max + GLM flash / Mimo Pro + Mimo Flash /
gpt-6.1 low + Luna high". Plans mark steps `lead-only` or `helper-ok` and
never name a model; the pairs live in
`templates/system/model-tier-delegation.md`.

Latest Sol defaults to low reasoning (medium allowed); plans mark steps lead-only or helper-ok.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.sol-default-low-lead-helper-2026-11-17-sol-reasoning-default-lead-and-helper-plans","kind":"rule","scope":"sol-default-low-lead-helper","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-11-17--sol-reasoning-default-lead-and-helper-plans","terms":["sol reasoning default","lead-only","helper-ok"],"bindings":["docs/owner-rulings.md"],"includes":["Latest Sol defaults to low reasoning (medium allowed); plans mark steps lead-only or helper-ok."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-11-22 — DesignFlow: AI merges once GATEKEEPER.md rules are met

Albert, in chat: "we're no longer waiting for uma to merge. as long as you
follow these rules ai can merge on its own." The rules are Uma's release
checklist, kept verbatim-in-substance in `GATEKEEPER.md` at the root of each of
the six `popcre/designflow-*` repos. The AI may merge `sandbox-albert` →
`develop` and `develop` → `main` (PROD) only when every rule there is met and
evidenced on the PR. Still binding: Uma's prior approval for any change in the
`designflow` database area; PROD data changes rehearsed on DEV and agreed with
a second AI reviewer. Supersedes the 2026-10-26 "develop PR simply stays open".

AI merges DesignFlow PRs to develop and main once GATEKEEPER.md rules are satisfied and evidenced on the PR.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.dflow-gatekeeper-ai-merge-2026-11-22-designflow-ai-merges-once-gatekeeper-md-rules-are-met","kind":"rule","scope":"dflow-gatekeeper-ai-merge","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-11-22--designflow-ai-merges-once-gatekeepermd-rules-are-met","terms":["designflow merge","GATEKEEPER.md","Uma"],"bindings":["docs/owner-rulings.md"],"includes":["AI merges DesignFlow PRs to develop and main once GATEKEEPER.md rules are satisfied and evidenced on the PR."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-11-23 — Muse caching on by default

Verbatim, from Albert's chat: "turn ask-muse caching on by default and fix its
turn-one automatic routing gap."

Current rule: Muse routes (`muse-meta`, `muse-openrouter`, and `ask-muse`
default `auto` routing from turn one) enable explicit caching by default unless
`AI_REVIEW_CACHE=0` is set. DeepSeek and Hy4 remain opt-in (`AI_REVIEW_CACHE=1`).
Supersedes the 2026-11-18 opt-in-only default for Muse.

## 2026-11-24 — No Blacksmith or WarpBuild

Verbatim, from Albert's chat: "we are using neither Blacksmith nor WarpBuild.
we are using our runners (edge-runn-envy, edge-runn-xps, edge-dev3) and github
runners"

Current rule: CI runs only on the self-hosted runners edge-runn-envy,
edge-runn-xps and edge-dev4 (which replaced edge-dev3, erased 2026-12-06),
plus GitHub-hosted runners. The open
Blacksmith-versus-WarpBuild cost choice is settled: neither is used.

CI runs only on POP self-hosted runners and GitHub-hosted runners; neither Blacksmith nor WarpBuild is used.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.no-blacksmith-or-warpbuild-2026-11-24-no-blacksmith-or-warpbuild","kind":"rule","scope":"no-blacksmith-or-warpbuild","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-11-24--no-blacksmith-or-warpbuild","terms":["Blacksmith","WarpBuild","CI runners"],"bindings":["docs/owner-rulings.md"],"includes":["CI runs only on POP self-hosted runners and GitHub-hosted runners; neither Blacksmith nor WarpBuild is used."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-12-07 — Codex gpt-6.2-astra (light) for all reviews

Verbatim, from Albert's chat: "codex cli is installed on this machine. use
gpt-6.2-astra light for all reviews"

Current rule: every AI review (`bin/ai-review-simple` rotation, CI
`ai-review`, and installation reviews through `bin/ai-review-install`) uses
the Codex CLI with model `gpt-6.2-astra` at `model_reasoning_effort=medium`
(raised from `low` later on 2026-12-07: at low effort Codex stopped after the
first finding, so one change took many review rounds; see "Review rounds"
below),
read-only, signed in with the host's own Codex login. `AI_CODEX_MODEL` and
`AI_CODEX_EFFORT` override per call. `hy4-openrouter` stays only as the
automatic fallback when Codex is unavailable. The implementer must still
differ from the reviewer, so a Codex-implemented change cannot be
Codex-reviewed.

## 2026-12-07 — Review fallback order after Codex

Verbatim, from Albert's chat (answering whether these are automatic fallbacks
after Codex: GLM 5.4 high via the z.ai subscription, Muse Spark 1.3
contributor via the Muse direct API, Muse Spark 1.3 contributor via
OpenRouter, DeepSeek 4.1 Flash 1017 via the cheapest provider on OpenRouter):
"yes, set that up on this computer, but also in the ai-devops toolkit so that
every computer gets that" and "the cheapest model on openrouter changes
day-to-day. don't pin it to Sail, have it choose live"

Current rule: every review tries, in this fixed order, Codex
(`gpt-6.2-astra`, medium effort), then `glm` (GLM 5.4 high), then `muse-meta`,
then `muse-openrouter`, then `deepseek-openrouter`. The DeepSeek route uses
the model slug `deepseek/deepseek-v4.1-flash-1017:floor`, so OpenRouter
picks the lowest-priced provider live on every request; no provider is
pinned. Hy4 is no longer an automatic fallback (still callable by name).

## Review rounds: one complete pass, smallest fix (2026-12-07)

Albert asked why reviews went many rounds, one finding at a time. Causes:
low reasoning effort, no instruction to report everything at once, no
severity bar, and each round starting fresh; the implementer also answered
each finding with new code, which gave the next round new code to pick at.

Current rule:

- Every reviewer (`ai-review-simple` and its rotation, `ai-second-opinion`,
  `ai-gemini`, `ai-qwen`, `ai-kimi`, `ai-deepseek-agent`, and the reviewer
  global) gets the [shared reviewer rules](../templates/review-rules.md): report every finding in one
  pass, mark each Blocking or Note, use REVISE/REJECT only for Blocking
  findings, and on a re-review check the earlier findings first
  (`--prior-findings`, `AI_REVIEW_PRIOR_FINDINGS`, `ai-review-install
  --prior-report`).
- Default Codex reasoning effort is `medium` for reviews and second opinions.
- Implementers fix only Blocking findings, with the least new code, file Notes
  as follow-up issues, pass the prior report on re-review, and stop and report
  after two rounds without APPROVE (global instructions).

Report all findings in one pass, fix only Blocking findings with minimal code, and stop after two rounds without APPROVE.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.review-rounds-smallest-fix-review-rounds-one-complete-pass-smallest-fix-2026-12-07","kind":"rule","scope":"review-rounds-smallest-fix","authority":"application","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#review-rounds-one-complete-pass-smallest-fix-2026-12-07","terms":["review rounds","Blocking findings","smallest fix"],"bindings":["docs/owner-rulings.md"],"includes":["Report all findings in one pass, fix only Blocking findings with minimal code, and stop after two rounds without APPROVE."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-12-08 — Direct DeepSeek account retired

Verbatim, from Albert's chat (relayed by the coordinating session): "deprecate
deepseek's account"

Current rule: every DeepSeek use (reviews, second opinions, implementation
runs) goes through OpenRouter to the cheapest reliable provider (route
`deepseek-openrouter`, model `deepseek/deepseek-v4.1-flash-1017:floor`,
provider policy from the shared-db registry). The direct DeepSeek API account
is deprecated: no tool calls it, setup no longer stores or checks its key, and
an out-of-credit direct balance is irrelevant. The 1Password item stays as is,
unused. `ai-deepseek-agent` modes that needed the direct account (`--review`,
`--governed-verdict`, `--system`, `--repo-tools`, `balance`) are retired;
implementation runs use `ai-second-opinion deepseek implement`. Setup checks the
OpenRouter route and treats a failure as a warning.

All DeepSeek calls route through OpenRouter using the live cheapest provider (:floor); the direct account is retired.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.direct-deepseek-retired-2026-12-08-direct-deepseek-account-retired","kind":"rule","scope":"direct-deepseek-retired","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-12-08--direct-deepseek-account-retired","terms":["DeepSeek retired","OpenRouter floor"],"bindings":["docs/owner-rulings.md"],"includes":["All DeepSeek calls route through OpenRouter using the live cheapest provider (:floor); the direct account is retired."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-12-08 — Five reviewers only; Qwen dropped

Verbatim, from Albert's chat: "drop qwen. we only have 5 reviewers now: codex
CLI via my subscription; glm 5.4 (z-code cli harness) via my subscription;
Muse Spark 1.3 contributor (on the muse code harness) first via direct api and
if not then via openrouter; ask-antigravity via my subscription; deepseek v4.1
flash 1017 via the cheapest provider on openrouter. this is the 10th time i am
saying this. find EVERYWHERE that talks about reviewers and update it to this."

Current rule: exactly five reviewers exist, tried in this fixed order for
every review (CI `ai-review`, `bin/ai-review-simple`, installation reviews and
second opinions):

1. Codex CLI (`ai-codex`), on Albert's subscription.
2. GLM 5.4 (`ai-glm`), on Albert's z.ai coding-plan subscription.
3. Muse Spark 1.3 Contributor (`ai-muse`): the direct Meta API first
   (`muse-meta`), then OpenRouter (`muse-openrouter`).
4. Antigravity + Gemini (`ai-antigravity`, the `ask-antigravity` skill), on
   Albert's subscription.
5. DeepSeek V4.1 Flash 1017 (`ai-deepseek-agent`) on OpenRouter, slug
   `deepseek/deepseek-v4.1-flash-1017:floor` so the cheapest provider is
   chosen live per request.

This supersedes every earlier reviewer roster, rotation and fallback ruling
above. Qwen, Grok, StepFun, Kimi and Hy4 are retired as reviewers and their
review wrappers, skills, routes and installers are removed; the separate
Gemini CLI review wrapper (`ai-gemini`) is retired too (Gemini reviews run
only through Antigravity). No other provider (MiMo included) is a reviewer.
Older entries above stay as history.

Harness gap (open): Albert named the ZCode CLI harness for GLM and the Muse
Code harness for Muse. No tested headless review path exists on either yet
(`bin/ai-zcode` carries no reviewer mode), so both reviews still run on the
pinned OpenCode engine with the same models and subscriptions until that
path is built and proven.

## 2026-12-30 — GLM signs in with the key, inside ZCode

Verbatim, to the question whether the key or the browser sign-in should be the
main route: "Go ahead. Prove the key on this computer first, then switch the
server".

Current rule: GLM still runs in the ZCode CLI on Albert's subscription (2026-12-08
ruling), signed in with the Z.ai coding-plan key (`zcode-cli key-login`) instead
of the browser sign-in, which expired after about 22 days and could not renew
itself (popcre/ai-devops#4286).

Extended the same day, verbatim: "make this how it works in the ai-devops toolkit
for all future computers and all other current computers right now". All seven
toolkit copies were switched and answered live that day. Setup signs a new
computer in once the key is stored there; the edge-dev4 review runner is handed
the key by hand (`docs/deployment.md`, Runner sign-ins).

## 2026-12-10 — bake-off evidence in every repository

Verbatim: "this repo (and every repo) should have a place where we store bake-off test data. this should all be recorded."

Current rule: give comparisons a discoverable home in the repository's existing
evaluation directory or `evals/bakeoffs/`. Record inputs, expected answers,
settings, results, and decisions. Put sensitive source material and raw outputs
in approved private storage and record only safe evidence in the repository.

Every repository records model and tool comparisons in its evaluation directory or evals/bakeoffs/.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.bakeoff-evidence-every-repo-2026-12-10-bake-off-evidence-in-every-repository","kind":"rule","scope":"bakeoff-evidence-every-repo","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-12-10--bake-off-evidence-in-every-repository","terms":["bake-off evidence","evals/bakeoffs"],"bindings":["docs/owner-rulings.md"],"includes":["Every repository records model and tool comparisons in its evaluation directory or evals/bakeoffs/."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-12-11 — Luna/Terra high–max reasoning; Neon High Codex handoff & non-blocking third opinion

Verbatim, from Albert's chat: "unblock high and extra-high/max reasoning for Luna and Terra. update the Codex handoff skill to make sure Neon High gives it clear, concrete steps and verifies the result. If the executor instead needs to handle looser coding work on its own, let it use GPT-6.2-Sol at low reasoning. make sure this is all in the Skill. If Neon wants/needs a third opinion, it can ask-glm 5.4 high. but if GLM gets stuck or very slow, drop it or replace it with Muse Spark 1.3 contributor, DON'T let a reviewer bgog down or stop work."

Current rule:
- Luna and Terra Codex models (`gpt-6-luna`, `gpt-6.1-terra`, etc.) allow
  `low`, `medium`, `high`, `xhigh`, and `max` reasoning effort in
  `ai-codex-exec` and `ai-second-opinion`; Sol and Astra models stay restricted
  to `low` and `medium` (`none`/`minimal`/`ultra` refused everywhere).
- In `codex-handoff`, when Neon High (Antigravity) orchestrates Codex, Neon
  High gives clear, concrete steps and verifies every result itself, dispatching
  concrete helper steps to `gpt-6-luna` at `high` (or `gpt-6.2-sol` at `low`
  when the executor handles looser coding work on its own).
- Optional third opinions from Neon High go to GLM 5.4 high (`ask-glm`), but a
  reviewer must never bog down or stop work: if GLM stalls or is very slow,
  drop it or replace it with Muse Spark 1.3 Contributor (`ask-muse`).

## 2026-12-11 (follow-up) — Block Astra for helper/execution; make Neon High default in Antigravity

Verbatim, from Albert's chat: "astra should be blocked ompletely. now make this the default in antigravity for all future sessions" and (clarifying scope) "blocked only for helper and execution work while keeping Astra for reviews".

Current rule:
- Astra models (`gpt-6.2-astra`, `gpt-6-astra`, etc.) are blocked completely for
  helper and execution work (`ai-codex-exec` and `ai-codex implement`) while
  remaining allowed for read-only reviews and second opinions (preserving the
  2026-12-07 review ruling).
- The Neon High + Codex helper / non-blocking GLM→Muse workflow and Astra
  execution block are the default for all future Antigravity sessions via
  `templates/system/global-overrides/antigravity.append` and
  `templates/system/AGENTS-global-antigravity.md`.

Astra models are blocked for helper and execution work and reserved strictly for read-only reviews and second opinions.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.luna-terra-high-astra-blocked-2026-12-11-follow-up-block-astra-for-helper-execution-make-neon-hig","kind":"rule","scope":"luna-terra-high-astra-blocked","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-12-11-follow-up--block-astra-for-helperexecution-make-neon-high-default-in-antigravity","terms":["Astra blocked","helper execution","Luna high"],"bindings":["docs/owner-rulings.md"],"includes":["Astra models are blocked for helper and execution work and reserved strictly for read-only reviews and second opinions."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-12-12 — Muse reviewer mothballed

Verbatim, from Albert's chat: "Meta deprecated Muse Spark 1.3 contributor and the
non-contributor version is too expensive. so for now we're going to mothball the
Muse reviewer. don't delete it, just don't update it for now and remove ask-muse
from the Skills that automatically load on every session."

Current rule: the `ask-muse` skill is retained and no longer installed
(installers quarantine existing copies, recoverably). See the
[Muse mothballing and revival instructions](../mothballed/README.md). Muse Code
is neither installed nor updated; existing binaries, wrappers and key stores stay.

## 2026-12-12 — Never bypass Codex in Antigravity Orchestrator mode

Verbatim, from Albert's chat: "Update the Antigravity global orchestration rule in popcre/ai-devops so Antigravity never bypasses Codex for multi-step coding, ops, or release work when Antigravity's built-in plan-and-execute (Orchestrator) mode is active."

Current rule:
- Even when Antigravity's built-in plan-and-execute (Orchestrator) mode is
  active, Neon High must not hand multi-step coding, ops, or release work to
  Antigravity's built-in execution model to run directly; the handoff plan must
  direct execution to dispatch through `codex-handoff` (`ai-codex-exec` with
  `gpt-6-luna` at `high`, or `gpt-6.2-sol` at `low` for looser autonomous
  coding) and hand back for Neon High to verify the report, diff, gates, and
  live state.
- Before exiting plan mode, Neon High must run a mandatory pre-handoff check
  verifying Codex delegation is in the plan (or explicitly stating why the task
  is a trivial one-step change).
- Standard **Gemini 4 Neon (High)** mode (not **Orchestrator** mode) is the
  recommended Antigravity session mode. In Antigravity App this is a UI-only
  model-selector choice (`Gemini 4 Neon` → `High` under the prompt box, and
  optionally setting both Planner and Executor to `Gemini 4 Neon (High)` under
  **Settings > Models > Orchestrator Settings**); machine sync does not mutate
  Antigravity's undocumented internal `MODEL_PLACEHOLDER_Mxxx` config fields.
- Recorded in `templates/system/global-overrides/antigravity.append` and
  rendered into `templates/system/AGENTS-global-antigravity.md`; easily
  undoable by reverting the single PR commit and running `bin/ai-adopt-globals`.

## 2026-12-11 — AI calls: direct credit first, then Straitly

Verbatim (2026-12-13): "calls go through openai direct and anthropic direct
until those accounts run out of credit for the billing period, then switch to
straitly until the direct credits reset."

Verbatim (2026-12-11): "Haiku Batch never goes to straitly, it stays on
anthropic-direct API"

Current rule: every app that calls OpenAI or Anthropic tries the direct API
first. Only a credit, quota, or billing-limit error (for example OpenAI
`billing_hard_limit_reached`, `insufficient_quota`, Anthropic "credit balance
is too low") moves the call to Straitly (api.straitly.ai, OpenAI-compatible).
Other errors do not. The primary and fallback endpoints are set once in Central
Admin (`core.ai_model_endpoint_route.fallback_endpoint` in the shared
database), never per app. Anthropic batch calls, OpenAI batch calls, and
embeddings never use Straitly, because Straitly has no batch or embeddings
service. Live in Oracle, DesignFlow, PopDAM and POP CRM
(u2giants/theoracle#1368, popcre/shared-db#7649).

Verbatim (2026-12-15): "We've established the process 100 times now, why are
you still asking me to top up direct OpenAI credit? When OpenAI direct api
credit runs out it automatically falls back to straitly.ai until the billing
period resets. Document this EVERYWHERE because i keep getting asked this over
and over again."

So: running on Straitly after direct credit is exhausted is the expected
operating state. Never suggest, ask or offer to top up, add credit, or pay for
direct API access, and never report exhausted direct credit as a problem.
When a step is slow or times out on Straitly, fix the step (its time limit,
its route handling) to work on Straitly.

OpenAI and Anthropic calls go direct until period credit runs out, then fall back to Straitly; exhausted direct credit is normal.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.ai-credit-straitly-fallback-2026-12-11-ai-calls-direct-credit-first-then-straitly","kind":"rule","scope":"ai-credit-straitly-fallback","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-12-11--ai-calls-direct-credit-first-then-straitly","terms":["Straitly fallback","direct credit exhausted","Haiku Batch"],"bindings":["docs/owner-rulings.md"],"includes":["OpenAI and Anthropic calls go direct until period credit runs out, then fall back to Straitly; exhausted direct credit is normal."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-12-18 — Default Codex reviewer updated to gpt-6.3-astra; Muse fail-closed

The default Codex reviewer and second-opinion model is `gpt-6.3-astra` at
medium reasoning effort, replacing `gpt-6.2-astra` (2026-12-07). This applies
to `bin/ai-review-simple`, `bin/ai-codex-review`, `config/reviewer-registry.json`
and `AGENTS.md`. Astra remains blocked for helper and execution work, including
`ai-codex-exec` and `ai-codex implement`.

Muse Spark 1.3 Contributor fallback references are removed from Antigravity
globals, `AGENTS.md` and active skills. `config/reviewer-routes.json` marks Muse
mothballed; `ai-muse`, `ai-muse doctor`, and the matching second-opinion routes
fail closed with exit 3. `store-key` and local session inspection and cleanup
remain available for installer compatibility. Revival removes the mothball
entry after restoring the Muse capability.

Default Codex reviewer model is gpt-6.3-astra at medium effort; four active reviewers are Codex, GLM, Antigravity and DeepSeek.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.codex-reviewer-63-astra-2026-12-18-default-codex-reviewer-updated-to-gpt-6-3-astra-muse-fail","kind":"rule","scope":"codex-reviewer-63-astra","authority":"application","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-12-18--default-codex-reviewer-updated-to-gpt-63-astra-muse-fail-closed","terms":["gpt-6.3-astra","default Codex reviewer","four active reviewers"],"bindings":["docs/owner-rulings.md"],"includes":["Default Codex reviewer model is gpt-6.3-astra at medium effort; four active reviewers are Codex, GLM, Antigravity and DeepSeek."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-12-18 — Antigravity Codex helper safeguards (skip quick setup, one-timeout fallback)

Verbatim, from Albert's chat: "1) update the standing Antigravity rules with those two safeguards" (approving: quick setup tasks run directly instead of calling Codex, and any helper that times out once immediately falls back to direct execution).

Current rule:
- Short, bounded single-host setup and admin tasks (creating accounts, storing credentials, setting folder permissions, quick config/verification under ~5 minutes) run directly instead of dispatching to a background Codex helper (`codex-handoff` / `ai-codex-exec`).
- If a Codex helper times out or fails to make progress once on a step, immediately stop retrying the helper and fall back to direct execution; never chain repeated helper timeouts on the same step.
- Recorded in `templates/system/global-overrides/antigravity.append` and rendered into `templates/system/AGENTS-global-antigravity.md`.

Short single-host setup tasks run directly and any Codex helper that times out once falls back immediately to direct execution.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.antigravity-codex-safeguards-2026-12-18-antigravity-codex-helper-safeguards-skip-quick-setup-one","kind":"rule","scope":"antigravity-codex-safeguards","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-12-18--antigravity-codex-helper-safeguards-skip-quick-setup-one-timeout-fallback","terms":["quick setup skip Codex","one-timeout fallback"],"bindings":["docs/owner-rulings.md"],"includes":["Short single-host setup tasks run directly and any Codex helper that times out once falls back immediately to direct execution."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-12-18 — Remove Dec 12/13 Orchestrator Codex rule; Orchestrator uses Antigravity settings

Verbatim, from Albert's chat: "remove that December 13 rule so Orchestrator mode uses the Antigravity settings"

Current rule (supersedes the 2026-12-12 / PR #3494 Orchestrator Codex guardrail):
- When Antigravity's built-in plan-and-execute (Orchestrator) mode is active, let the execution model configured in Antigravity's Orchestrator settings (for example, Hydrogen or whatever Antigravity is set to) execute the plan directly rather than forcing work through Codex.
- Codex helpers (`codex-handoff` / `ai-codex-exec`) apply only outside Orchestrator mode (standard single-model sessions) or when explicitly requested, subject to the 2026-12-18 quick-setup and one-timeout fallback safeguards.
- Recorded in `templates/system/global-overrides/antigravity.append` and rendered into `templates/system/AGENTS-global-antigravity.md`.

When Antigravity Orchestrator mode is active, use the configured Antigravity execution model instead of forcing Codex.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.orchestrator-uses-agy-settings-2026-12-18-remove-dec-12-13-orchestrator-codex-rule-orchestrator-uses","kind":"rule","scope":"orchestrator-uses-agy-settings","authority":"owner","date":"2026-12-19","status":"settled","source":"docs/owner-rulings.md#2026-12-18--remove-dec-1213-orchestrator-codex-rule-orchestrator-uses-antigravity-settings","terms":["Orchestrator mode","Antigravity settings"],"bindings":["docs/owner-rulings.md"],"includes":["When Antigravity Orchestrator mode is active, use the configured Antigravity execution model instead of forcing Codex."],"excludes":["Superseded older owner rulings remain only as history."],"exception_to":[],"supersedes":[]} -->

## 2026-12-20 — Never ask a human for what AI can do

Verbatim, from Albert's chat: "Never give them work that ai can do." and "Never ask a human for something you can get on your own." Then: "make sure you document my rule to never ask a human for what ai can do."

Current rule:
- Before asking anyone (Albert, staff or an outside party), check the company's records, licensor scrapes, past files and live systems, and do the work.
- If the only thing missing is a sign-in, ask Albert to log in, then get it yourself. He offers this at any time for licensor portals.
- Staff are asked only for what needs their own judgment or decision, such as confirming a result they are responsible for.
- What changed: the 2026-09-28 ruling covered approvals and manual steps. This one covers information and work, and protects all staff, not only Albert.

Cause: an AI session asked two licensing staff for lists that were already in our own scrapes and past forms.

Never ask any human, staff included, for what AI can do or find itself; ask people only for their own judgment or decision.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.never-ask-human-what-ai-can-do-2026-12-20","kind":"rule","scope":"never-ask-human-what-ai-can-do","authority":"owner","date":"2026-12-20","status":"settled","source":"docs/owner-rulings.md#2026-12-20--never-ask-a-human-for-what-ai-can-do","terms":["never ask a human","work AI can do","asking staff"],"bindings":["docs/owner-rulings.md"],"includes":["Never ask any human, staff included, for what AI can do or find itself; ask people only for their own judgment or decision."],"excludes":["Staff judgment or decisions, and a sign-in only Albert can complete, may still be asked for."],"exception_to":[],"supersedes":[]} -->

## 2026-12-21 — 1Password is for credentials only (never file storage or messaging)

Verbatim, from Albert's chat: "1password is an app for passwords. it's crazy
that i have to even say that. take all the HTS files or non-credential
information out of 1password immediately, make a place for it in dropbox and add
EVERYWHERE that 1password is not a file storage service or messaging platform.
it is for credentials"

Current rule:
- **Allowed in 1Password (`vibe_coding`):** credentials only — passwords,
  logins, API keys, tokens, SSH/signing/encryption keys, TLS certs and private
  keys, and service accounts — plus operational warnings or guardrails attached
  directly in a credential's own Notes field, and rare credential-locator
  pointer entries that prevent duplicate keys or point a credential lookup to a
  machine-local auth file.
- **Forbidden in 1Password:** never use 1Password as file storage, a document
  archive, a backup store, a general reference wiki, or a session-to-session
  messaging or handoff platform. Do not upload `Document` files, HTS files,
  bake-off evidence zips, database backups, base64-chunked archives, audit
  records, session handoffs, historical logs, or standalone non-credential notes.
- **Where non-credential content belongs instead:**
  - Durable public rules and decisions: `popcre/ai-devops` (or the relevant app repo).
  - Durable private host/network topology: `u2giants/ai-devops-private-config`.
  - Private app-specific operational lessons: that application's private repo.
  - Private binary/zip archives, bake-off raw outputs (`Dropbox/ai/bake-offs/<repo>/`),
    database backups (`Dropbox/ai/backups/<repo>/`), blind auditor records and
    recovery zips (`Dropbox/ai/oracle-private/`), and closed historical logs
    (`Dropbox/ai/private-archives/`).

1Password is strictly for credentials (never file storage, document archives, backups, or session-to-session messaging); private non-credential files go in Dropbox/ai/ and durable docs go in their repository.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.1password-credentials-only-2026-12-21","kind":"rule","scope":"1password-credentials-only","authority":"owner","date":"2026-12-21","status":"settled","source":"docs/owner-rulings.md#2026-12-21--1password-is-for-credentials-only-never-file-storage-or-messaging","terms":["1Password credentials only","never file storage","never messaging","Dropbox/ai/bake-offs"],"bindings":["docs/owner-rulings.md","templates/system/AGENTS-global-codex.md","templates/system/CLAUDE-global.md","skills/shared/secrets-to-1password/SKILL.md","skills/shared/bake-off-log/SKILL.md"],"includes":["1Password is strictly for credentials (never file storage, document archives, backups, or session-to-session messaging); private non-credential files go in Dropbox/ai/ and durable docs go in their repository."],"excludes":["Operational warnings folded into a credential's own Notes field, rare credential-locator pointer entries preventing duplicates or pointing to a local CLI login, and entries the owner explicitly keeps for personal reference."],"exception_to":[],"supersedes":[]} -->

## 2026-12-22 — Answers name their source document

Verbatim: "yes, name the source document in answers"

Current rule: an answer that rests on a repository guide or decision ends with
one line naming each document used, by file name and section. The rule against
file paths in replies does not remove that line.

An answer that rests on a repository guide or decision ends with one line naming each document used, by file name and section; the no-file-paths reply rule does not remove that line.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.answers-name-source-document-answers-name-their-source-document","kind":"rule","scope":"answers-name-source-document","authority":"owner","date":"2026-12-22","status":"settled","source":"docs/owner-rulings.md#2026-12-22--answers-name-their-source-document","terms":["name the source document","Source line","cite source"],"bindings":[],"includes":["An answer that rests on a repository guide or decision ends with one line naming each document used, by file name and section; the no-file-paths reply rule does not remove that line."],"excludes":[],"exception_to":[],"supersedes":[]} -->

## 2026-12-22 — Staff are asked only in a shared group chat

Verbatim (Albert Hazan, 2026-12-22, about 10:19 AM EST): "save this as a rule everywhere we have rules, every repo, on every machine: going forward, don't ask anything to carlos directly. only ask in the shared chat that we have together the 3 of us: "Carlos+Claude+Albert". I want to do this with everyone"

Current rule: an AI never sends a staff member a private Teams message. It asks
only in a group chat that includes that person, Albert Hazan and Albert's
Claude. Existing groups: "Carlos+Claude+Albert" and "Licensing+Claude+Albert"
(Ilona and Laura in Licensing). For anyone else, use or create a group named
`<Name>+Claude+Albert`. Name chats by title in public repositories, never by
chat id. This replaces any text telling an AI to message staff one to one. It
decides where a message goes. Whether a question needs Albert's OK is settled
in "Asking employees questions needs no permission" (2026-12-24): it does not.

Exception for Oracle only, verbatim (Albert Hazan, 2026-12-24, about 5:07 PM
EST): "ORacle (not the other repos) may ask people questions directly in a
one-on-one chat." He was answering whether Oracle's interview bot may ask staff
one to one. Every other repository and AI chat still uses the shared group.

An AI messages a staff member only in a shared Teams group chat that includes that person, Albert Hazan and Albert's Claude, never privately.

Evidence: docs/owner-rulings.md#2026-12-22 — Staff are asked only in a shared group chat

<!-- kb-decision {"id":"ai-devops.staff-messages-shared-group-chat-staff-are-asked-only-in-a-shared-group-chat","kind":"rule","scope":"staff-messages-shared-group-chat","authority":"owner","date":"2026-12-22","status":"settled","source":"docs/owner-rulings.md#2026-12-22--staff-are-asked-only-in-a-shared-group-chat","terms":["ask staff","shared group chat","private Teams message","Carlos+Claude+Albert"],"bindings":[],"includes":["Ask in the group named for that person plus Claude and Albert, creating it when none exists."],"excludes":["Private one-to-one Teams messages from an AI to a staff member."],"exception_to":[],"supersedes":[]} -->

## 2026-12-23 — Ask Albert once, on the questions page

Verbatim (Albert Hazan, 2026-12-23): "if i come back 2 hours later the question
has been ask 60 times: the first time with context and 59 times just a repeat of
the question. so i have to spend 10 minutes digging through the transcript where
the background of the question was." Then: "set up the questions page and change
my reply and helper rules to match".

Current rule: each question for Albert is written once, in full, on the private
Questions for Albert page. Chat carries only its number, short title and link.
Replies to automatic messages are one line. Helpers report only when finished,
blocked, or needing a decision or a shared resource. This changes the 2026-08
Still open rule only in how a `You —` item is worded and when the block appears.

Each question for Albert is written once in full on the Questions for Albert page; chat shows only its number, short title and link.

Evidence: docs/owner-rulings.md

## 2026-12-24 — The questions page is pruned; lasting answers go to the guides

Verbatim (Albert Hazan, 2026-12-24): "do they get taken out at any point? if
this just grows without pruning in 2 weeks a session will have to read through 1
million tokens before asking me a question. not smart. my answers that would be
useful to future sessions or are relevant longer than a day or 2 should probably
be in the repo knowledge base, no?"

Current rule: before asking, a session checks the guides and reads only the open
questions. An answer that matters for more than two days is recorded in the
guide that owns the subject. Answered questions leave the page two days after
the answer, once the record is merged or the answer is marked one-time.

Lasting answers from the Questions for Albert page are recorded in the owning guide, and answered questions are removed after two days.

Evidence: docs/owner-rulings.md

## 2026-12-24 — Allowed AI models and backups are set in Central Admin

Verbatim (Albert Hazan, 2026-12-24, Q57): "anything to do with allowed ai models
or which models to use, or which are backups is all done through central_admin.
so choice A is approved, but it has to be done in the right place."

Current rule: which AI models an application may use, which one it uses and which
is the backup are set in Central Admin, never in the application's own list.

Allowed AI models, the model in use and its backups are set only in Central Admin.

Evidence: docs/owner-rulings.md

## 2026-12-23 — A wrong merchandise code in chat is corrected, with a notice

Verbatim (Albert Hazan, 2026-12-23, Q13): "yes correct it, and let me know there
was a correction."

Current rule: a wrong merchandise code may appear in Albert's own chat window for
a moment, but it is then corrected and Albert is told. This covers chat only. A
file, staff message or import must still be stopped before anyone gets it.

A wrong merchandise code shown in chat is corrected and Albert is told there was a correction.

Evidence: docs/owner-rulings.md

## 2026-12-23 — Say who acts, never "another session"

Verbatim (Albert Hazan, 2026-12-23): "those same rules something say "another
session..." without saying if it wants me to start that other session or if it
started it and is waiting. that needs to be way more explicit."

Current rule: a Still open line about other work says either
`You, start a new chat —`, with the prompt to paste, or
`Already running, nothing for you to do —`, with the linked chat, who started it,
its job and what happens when it finishes. `Another session —` is retired.

A Still open line about another chat says whether Albert must start it or it is already running; "Another session" is never used.

Evidence: docs/owner-rulings.md

## 2026-12-23 — New topic: suggest a nested session, then wait

Verbatim (Albert Hazan, 2026-12-23): "i think it's better if the agent notices
that it's a different topic and suggests a nested session (to keep it connected
to the original that needs it's answer/result) rather than a separate/detached
session." Asked whether the AI should start it itself or ask first: "suggests it
and wait for my OK".

Current rule: the agent notices a different job, suggests a nested session once,
and starts it only after Albert agrees. The result returns to the original chat.
Applies to every coding tool; a tool with no child session prints the prompt.

An agent that notices a different job suggests a nested session and waits for Albert's OK before starting it.

Evidence: docs/owner-rulings.md

## 2026-12-23 — Ordinary staff messages in shared group chats need no delivery check

Albert first said (2026-12-23): "approve only all my shared "+Claude+Albert"
group chats, on all computers". Asked whether Claude may "send ordinary
questions and updates in your shared +Claude+Albert group chats without the
message check", with requests to create, change or switch codes and files staff
will act on still needing it, he answered: "yes".

Current rule: an ordinary question or update sent to a Teams group chat titled
`<Name>+Claude+Albert` that includes Albert Hazan needs no `ai-kb delivery`
check. A merchandise-group or ColdLion code request, or a file staff will act
on, still needs it. Private staff messages stay banned. Since 2026-12-24 a
question to an employee also needs no OK from Albert.

An ordinary question or update in a shared +Claude+Albert group chat needs no delivery check; code-change requests and files staff will act on still do.

Evidence: docs/owner-rulings.md

## 2026-12-24 — edge-dev3 is gone; t16 needs no GLM

Verbatim, from Albert's chat: "edge-dev3 has been erased and replaced by
edge-dev4. that was supposed to have been documented everywhere. T16 no longer
needs GLM. it will be doing almost no dev work. document this"

Current rule: never list edge-dev3 as a computer to reach, check or update; its
replacement is edge-dev4. Do not repair, rekey or check GLM on t16, and do not
give t16 development work by default.

edge-dev3 no longer exists and edge-dev4 replaced it; t16 needs no GLM and does almost no development work.

Evidence: docs/owner-rulings.md

## 2026-12-24 — Microsoft 365 is the company single sign-on; Authentik is mothballed

Verbatim (Albert Hazan, 2026-12-24, about 4:51 PM EST): "authentik has been
mothballed until further notice. right now everything uses M365 SSO and we're
going to keep it that way for the foreseeable future. make sure this is
reflected in the code and repo documentation"

Current rule: company single sign-on is Microsoft 365. Do not build on, turn on
or recommend Authentik for any company system without a new ruling from Albert.
Mothballed means kept but off: existing Authentik code is not deleted. Other
kinds of sign-in, such as Google or email and password, are not affected.
PopDAM's details are in `u2giants/popdam3` `docs/AUTHENTICATION.md`.

Microsoft 365 is the company single sign-on; Authentik is mothballed until Albert rules otherwise.

Evidence: docs/owner-rulings.md

## 2026-12-24 — Asking employees questions needs no permission

Verbatim (Albert Hazan, 2026-12-24, about 4:46 PM EST, in the Claude chat "dflow
clear github issues", answering whether AI may ask Licensing a question): "Yes,
and you no longer have to ask me permission to ask questions of employees. just
ask"

Current rule: an AI asks an employee a question without first asking Albert, and
does not put "may I ask X?" on his questions page. Everything else stays: only
in a shared `<Name>+Claude+Albert` group chat (Oracle may also ask one to one),
only for that person's own
judgment or decision, after checking records and live systems first. A
merchandise-group or ColdLion code request, or a file staff will act on, still
needs the `ai-kb delivery` check. This covers questions to POP employees; it
does not cover messages to anyone outside POP.

An AI may ask a POP employee a question in a shared +Claude+Albert group chat without asking Albert for permission first.

Evidence: docs/owner-rulings.md

## 2026-12-25 — DeepSeek on review runners

Albert Hazan, 2026-12-25: "Q137: B". Choice B on his questions page was: "Use
the existing login that can read nearly all company data. Quickest." He chose it
over a new login limited to the provider list, after being told that review
runners run code from proposed changes.

Setup: `docs/deployment.md` "Runner sign-ins".

The edge-dev4 Linux review runners may hold the existing read-only company database login (ai_readonly_reader), so DeepSeek can look up its cheapest provider there. Albert chose this over a new login limited to the provider list. It adds no write access and covers no other login.

Evidence: docs/owner-rulings.md#2026-12-25--deepseek-on-review-runners

<!-- kb-decision {"id":"ai-devops.deepseek-review-runners-deepseek-on-review-runners","kind":"rule","scope":"deepseek-review-runners","authority":"owner","date":"2026-12-25","status":"settled","source":"docs/owner-rulings.md#2026-12-25--deepseek-on-review-runners","terms":["DeepSeek runner","ai_readonly_reader","review runner database login"],"bindings":[],"includes":["The edge-dev4 Linux review runners may hold the existing read-only company database login (ai_readonly_reader), so DeepSeek can look up its cheapest provider there. Albert chose this over a new login limited to the provider list. It adds no write access and covers no other login."],"excludes":[],"exception_to":[],"supersedes":[]} -->

## 2026-12-25 — Questions for Albert: everything needed to decide, nothing else

Verbatim (Albert Hazan, 2026-12-25): "the questions in the Questions for Albert panel are not written well. they sometimes have information in them that i don't need to make my decicions (the date, time, and timezone for when the ai agent read a document?). And it doesn't make very explicit what exactly the question is. I have ADHD: give me EVERYTHING i need and NOTHING i don't."

Current rule: every entry on Questions for Albert opens with an explicit
plain-English question ending in `?` that states the exact decision (who acts,
what changes, where). Background uses short, scannable bullets with everything
Albert needs to decide and nothing else — no dates, times, or timezones of when
an AI checked a document or database, no log IDs, no total database counts, no
AI reviewer notes, no internal workflow names, no unrelated holds/issues, and
no repetition across fields.

Every Questions for Albert entry opens with an explicit question ending in '?' naming the exact decision, followed by short scannable bullets with everything needed to decide and nothing else — never AI check dates, times, or timezones, log IDs, total database counts, AI reviewer notes, internal workflow names, unrelated issues, or repeated fields.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.questions-for-albert-writing-rules-questions-for-albert-everything-needed-to-decide-nothing-else","kind":"rule","scope":"questions-for-albert-writing-rules","authority":"owner","date":"2026-12-25","status":"settled","source":"docs/owner-rulings.md#2026-12-25--questions-for-albert-everything-needed-to-decide-nothing-else","terms":["Questions for Albert","ADHD","explicit question","AI check timestamps"],"bindings":[],"includes":["Every Questions for Albert entry opens with an explicit question ending in '?' naming the exact decision, followed by short scannable bullets with everything needed to decide and nothing else — never AI check dates, times, or timezones, log IDs, total database counts, AI reviewer notes, internal workflow names, unrelated issues, or repeated fields."],"excludes":[],"exception_to":[],"supersedes":[]} -->

## 2026-12-25 — Questions for Albert: self-contained for a cold reader

Verbatim (Albert Hazan, 2026-12-25): "this is still not good. i got: \"Will you approve Request 1 (with an S1-taken note) and reject Request 3 on DesignFlow?\" Huh? what does this mean? what is it referring to? \"Your earlier approval of duplicate Request 2\" - what's that? This is all too vague to be useful to me"

Current rule: every entry on Questions for Albert must pass the Cold Reader
Test — write as if Albert opens it tomorrow with zero memory of the chat,
spreadsheet, or earlier request. Ask one concrete decision per question.
Spell out who asked, what product, item, or system it is about, where it
lives, and what happened before in plain English on first mention. Never use
bare request numbers, row ranges, code shorthand, or mystery back-references
without explaining plainly what they refer to and why they matter.

Every Questions for Albert entry must pass the Cold Reader Test (zero assumed chat memory) with one concrete decision per question: spell out who asked, what product/item/system it is about, where it lives, and what happened before in plain English on first mention — never bare request numbers, row ranges, code shorthand, or mystery back-references.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.questions-for-albert-cold-reader-questions-for-albert-self-contained-for-a-cold-reader","kind":"rule","scope":"questions-for-albert-cold-reader","authority":"owner","date":"2026-12-25","status":"settled","source":"docs/owner-rulings.md#2026-12-25--questions-for-albert-self-contained-for-a-cold-reader","terms":["Questions for Albert","Cold Reader Test","one decision per question","self-contained"],"bindings":[],"includes":["Every Questions for Albert entry must pass the Cold Reader Test (zero assumed chat memory) with one concrete decision per question: spell out who asked, what product/item/system it is about, where it lives, and what happened before in plain English on first mention — never bare request numbers, row ranges, code shorthand, or mystery back-references."],"excludes":[],"exception_to":[],"supersedes":[]} -->

## 2026-12-28 — Verify immediately; no unnecessary multi-day waits or scheduled checks

Verbatim (Albert Hazan, 2026-12-27): "all of a sudden we have tons of multi-day checks and future-dated scheduled tasks whereas we always had very few. this slows things down and forces more chats and issues to stay open longer and gives me a lot of open issues to follow which lets things slip through the cracks. are all these scheduled tasks really necessary and can't be tested or verified with a manual run or something?"

Verbatim (Albert Hazan, 2026-12-28): "yes and yes" (approving adding the standing rule to shared AI instructions and syncing across all harnesses and computers).

Current rule: verify changes immediately using automated tests, sandbox proof, and a direct or manual live run/check, then close the issue the same day. Do not invent multi-day soak windows, multi-night rehearsals, or future-dated scheduled follow-up checks when a direct check can prove the fix. The only exception is when enforcing a new restriction or access-refusal list could lock live users out on unmapped paths: watch live traffic for 1–2 working days max unless Albert explicitly asks for longer.

Default to verifying changes immediately with automated tests, sandbox proof, and a direct or manual live run/check, then close the issue the same day. Do not invent multi-day soak windows, multi-night rehearsals, or future-dated scheduled follow-up checks when a direct check proves the fix. Only exception: when enforcing a new restriction or access-refusal list could lock live users out on unmapped paths, watch live traffic for 1-2 working days max unless Albert explicitly asks for longer.

Evidence: docs/owner-rulings.md

<!-- kb-decision {"id":"ai-devops.verify-immediately-verify-immediately-no-unnecessary-multi-day-waits-or-scheduled-checks","kind":"rule","scope":"verify-immediately","authority":"owner","date":"2026-12-28","status":"settled","source":"docs/owner-rulings.md#2026-12-28--verify-immediately-no-unnecessary-multi-day-waits-or-scheduled-checks","terms":["verify immediately","multi-day soak","scheduled checks","manual run"],"bindings":["templates/system/CLAUDE-global.md","templates/system/AGENTS-global-codex.md","templates/system/implementation-plan-standard.md","skills/shared/implementation-plan-writer/SKILL.md"],"includes":["Verify changes immediately with automated tests, sandbox proof, and a direct or manual live run/check, then close the issue the same day. Only exception: watch live traffic for 1-2 working days max when enforcing a new restriction or access-refusal list could lock live users out on unmapped paths, unless Albert explicitly asks for longer."],"excludes":["Multi-day soak windows, multi-night rehearsals, and future-dated scheduled follow-up checks when a direct check can prove the fix."],"exception_to":[],"supersedes":[]} -->

## 2026-12-29 — 1Password: AI access is the vibe_coding vault only

Verbatim (Albert Hazan, 2026-12-07): "i want everything using 1password MCP, not 1password CLI. so that i can scope your access to just 1 vault"

Verbatim (Albert Hazan, 2026-12-29, answering Q189): "A. are you able to restrict access to my personal login? if no, spin up a nested opus 5.6 low subsession to walk me though fixing the 1password app setting that also allows my personal sign-in. are you sure this will not stop anything from working? if what you're proposing scopes everything's access to just vibe-coding vault, then ok to proceed."

Current rule: AI sessions and helper programs open 1Password only with the service-account key, which reaches only `vibe_coding`. Prefer the 1Password MCP. The 1Password app setting "Integrate with 1Password CLI" stays off on every computer; never ask for it to be turned on, and never use the personal sign-in. A helper that calls `op` loads the key itself and stops with a clear message when it is missing. An item needed from another vault is a question for Albert, never a copy. The 1Password SSH agent, browser extension and Git signing are separate settings and stay as they are.

Correction, 2026-12-30: Q189 told Albert that the command-line tool could use his personal sign-in on four computers. That was a counting error. Verbatim (Albert Hazan, 2026-12-30): "Integrate with 1Password CLI was not ticked in the first place." Checked the same day without the key on edge-dev4, edge-dev, 916, 4837 and t16: no account is available on any of them. No setting was changed.

How to load the key: `skills/shared/secrets-to-1password/SKILL.md`.

## 2026-12-29 — D: drive is for storage, never for speed

Verbatim (Albert Hazan, 2026-12-29): "i think we should use the D drive only on computers with a space-constrained C:\ drive for things that will affect us the least with regards to drive speed."

Verbatim (Albert Hazan, 2026-12-29, question 190): "so only edge-dev needs to use the D drive. if there's stuff that won't really affect performance (like the dropbox drive or Old AI chats, backups, logs, archives and downloaded installers or other storage) then put it on the D drive on all computers that have one (t16 does not)."

Current rule: on every computer with a D: drive, put storage that does not
affect speed there: Dropbox, old AI chats, backups, logs, archives, downloaded
installers. Programs, code being worked on, and files the AI tools read all day
stay on C:. This replaces the 2026-11-17 instruction, given on 916, to install
every download on D:; what is already installed there stays.

Limits that still apply: `~/.local/state/ai-devops` stays physically on the home
drive (`docs/reviewer-rotation-rules.md` rule 7, popcre/ai-devops#919). A folder
that a sync program watches (Dropbox, GoodSync, Google Drive, OneDrive) is moved
only through that program's own setting, never by replacing it with a link,
because the program can read the change as a deletion.

## 2026-07-26 — Directus, Twenty and Plane are retired

Verbatim (Albert Hazan, 2026-07-26, 3:42 PM EDT): "all legacy deprecated apps that should not be anywhere on the server or in our code"

Current rule: Directus, Twenty and Plane are retired. Do not deploy, repair,
extend or add code for them. Recorded here on 2026-12-29; whether anything of
them is still on the server was not checked then.

## 2026-12-30 — POP CRM release lane for reviewer-safety deploys (Q35)

Verbatim (Albert Hazan, 2026-12-30, 4:47 PM EST, answering Q35): "Q35: Option A — Yes, start a nested session to add POP CRM's release lane in the company AI rules, then release the retired-key cleanup"

Current rule: `u2giants/popcrm-web` merges to `main` to deploy automatically
through Coolify/GHCR and has a supported release lane in `bin/ai-task-gates`
for `check --before deploy` when a change touches its `reviewer-safety` paths
(`workers/**`, `src/lib/supabase.ts`, `src/auth/**`, `AGENTS.md`, etc.) alone
or combined with `deployment` paths (`.env.example`, `.github/workflows/**`,
`Dockerfile`). Every declared required gate (`local-tests`,
`direct-main-reconciliation`, `repository-rulebook-full-treatment`,
`production-release-review`, `owner-authorization`), business-scope preflight,
and all stronger-class or non-deploy prohibitions stay enforced, and all other
repositories (including `popcre/ai-devops`) remain sealed against generic
`deploy` on `reviewer-safety`.

## 2026-12-30 — Nothing future-dated unless it must; run manually now to finish

Verbatim (Albert Hazan, 2026-12-30, 9:19 PM EST): "Yes. And make a rule in all repos, in all harnesses, on all computers that nothing should be future-dated unless it must. If something can me manually run now in order to complete a task, it should."

Current rule: applies in every repository, every AI harness, and every computer, extending the 2026-12-28 verify-immediately ruling. Nothing may be future-dated — no future-dated tasks, checks, jobs, verification windows, or follow-ups — unless it genuinely must wait for a future date. If a check, job, migration, or verification can be safely run manually now in order to complete a task, run it now and finish the task the same day rather than waiting for a scheduled run, multi-day soak window, or multi-night rehearsal. The only exception remains watching live traffic for 1–2 working days max when enforcing a new restriction or access-refusal list could lock live users out on unmapped paths, unless Albert explicitly asks for longer.

## 2026-08-19 — Label every new GitHub issue

Verbatim (Albert Hazan, 2026-08-19, about shared-db issues that had no labels):
"whatever directs the ai sessions to make these Issues needs to know to always
add labels structured tags and machine-readable classifications"

Current rule: put at least one of the repository's own labels on every issue
when you create it (`gh label list` shows them), and fill in any
machine-readable block that repository asks for, such as shared-db's
`db-work-scope`. He said it about shared-db; it is applied in every POP
repository. Recorded here on 2026-12-31.

## 2026-12-01 — GLM only busy: wait; use OpenRouter when GLM fails or has no credit

Verbatim (Albert Hazan, 2026-12-01, 2:46 PM EST): "turn off the openrouter
fallback when the glm subscription is fine, just a little busy. if there's a
problem with GLM or our subscription is out of credit then it's ok to move to
openrouter."

Current rule: an application that uses the GLM subscription waits and tries
again while GLM is only busy. It moves to OpenRouter when GLM returns an error
or the subscription is out of credit. This replaced his 2026-11-30 answer to
switch while busy. PopDAM treats more than 10 minutes of waiting as a problem
with GLM; that number is PopDAM's setting, not Albert's words. Which model is
the backup is set in Central Admin (ruling of 2026-12-24 above). The order of
AI reviewers in CI is a separate ruling (2026-12-07). Recorded here on
2026-12-31.

## 2026-12-08 — Never pick something only because it is cheaper

Verbatim (Albert Hazan, 2026-12-08, 10:21 AM EST): "Don't use anything just
because it's cheaper, if it's not of at least the same or higher quality
output. not now, and not after Sunday."

Current rule: a cheaper model, tool or service is chosen only when its output
is at least as good as what it replaces, shown on our own work. He said it
about a document-reading model in Oracle; it applies to every such choice.
Picking the cheapest provider of the same model, as the DeepSeek ruling of
2026-12-08 does, does not conflict with this. Recorded here on 2026-12-31.

## 2026-12-21 — Test only with real product descriptions

Verbatim (Albert Hazan, 2026-12-21, 3:54 PM EST): "before doing tests with an
item, make sure it's a real description. don't send 'pending' through the
system to test. that's just silly."

Current rule: before testing with an item, read its description and use the item
only when it describes a real product. Never test with "PENDING", other
placeholder text or an empty description. The exception is a test of how the
system handles placeholder text itself. Recorded here on 2026-12-31.

## 2026-12-31 — An automatic checker releases merchandise-code requests to staff (Q244)

Verbatim (Albert Hazan, 2026-12-31, 12:07 PM EST): "build the automatic checker. what's a 'coldlion key'? we don't have one and i don't think they offer one."

He chose A: "Yes, build the automatic checker, with that access. No work for
you." The access shown to him was a ColdLion key on the server that sends our
Teams messages, and a DesignFlow login that can only read the merchandise code
list. The key is the existing one that DesignFlow's nightly copy uses; no new
one is requested from ColdLion.

Current rule: a message that asks staff to request a new MG02 or MG03 value is
released by the checker on the Teams server, not by Albert and not by the AI
that wrote it. The checker reads live ColdLion and DesignFlow itself, then sends
exactly that text or refuses it. Carlos still judges whether a product needs the
value. Every other merchandise-code change stays withheld as before.
How to use it: [Delivery preflight](repository-knowledge.md#delivery-preflight).

## 2027-01-01 — Sharing general company information with employees needs no permission (Q258)

Verbatim (Albert Hazan, 2027-01-01, about 8:23 AM EST, answering whether the AI
may give Ilona in Licensing a list of our licensed product codes): "our product
code list is not some secret. you don't need to ask if you can share general
company information with employees"

Current rule: an AI gives a POP employee general company information, such as
product codes, SKU lists and item descriptions, without asking Albert and
without putting "may I share X?" on his questions page. A file that only holds
such information, or that the employee fills in with their own answers, needs no
approved-file entry and no `ai-kb delivery` check. This replaces "files staff
will act on" in the 2026-12-23 and 2026-12-24 rulings. Unchanged: a
merchandise-group or ColdLion code request, or a file that orders a change to
data, still needs the check; staff are written to only in a shared
`<Name>+Claude+Albert` group chat; factory prices, contract numbers, credentials
and personal or pay information keep their own limits; nothing here covers
anyone outside POP or a public repository.

An AI may share general company information, such as product code lists, with POP employees without asking Albert.

Evidence: docs/owner-rulings.md
