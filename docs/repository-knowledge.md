---
summary: Authoring, validating and recovering scoped engineering decisions in POP repositories.
kind: living
status: current
read-when: Adding a decision, regenerating an application guide or investigating missing context
---

# Repository knowledge

For normal-session adoption and the Claude/Codex proof across all twelve repositories, read the [acceptance plan STATUS](../plan_knowledge-normal-use.md#status).

The section owner maintains the decision in its original Markdown topic.
The generated guide is a navigation aid. A repository identity identifies a
source and grants no new access. Oracle engineering records are separate
from its employee knowledge product.

## Section records

Use a current four-key document header. Under an existing named heading,
write one single-line HTML comment per record. The example is illustrative.

```markdown
<!-- kb-decision {"id":"example.contact-scope","kind":"rule","scope":"example-contact","authority":"application","date":"2026-12-17","status":"settled","source":"docs/example.md#contacts","terms":["contacts"],"bindings":["src/contact.ts"],"includes":["Approved relationships"],"excludes":["Unknown relationships"],"exception_to":[],"supersedes":[]} -->
```

Use the registered project key and a stable slug for the ID. The source is
the local path and exact GitHub heading anchor. Use the date of the ruling
in ISO calendar form. A scope names one specific decision, including its
workflow boundary. The kinds are rule, exception, contract, incident and
delivery. Authority is owner, company or application. Status is settled,
proposed, superseded or disputed. Only settled entries enter the guide.
Unannotated material provides leads. Check the original ruling before
changing policy. Record exceptions as separate scopes pointing at the
baseline. Never let a newer proposal displace a settled decision.

Terms, bindings, includes, excludes, exception_to and supersedes are arrays
of strings. Terms and includes cannot be empty. Use staff language, file
or symbol hints, explicit inclusion and exclusion criteria and related
record IDs. Bindings are inert hints. A document cannot select an executable.
The parser rejects duplicate keys, oversized records, invalid targets,
cycles and competing active decisions for the same scope. Keep private
recipient identities and current grants outside published material.

## Refresh

Use `python bin/ai-kb catalog --repo REPOSITORY --write` from the toolkit.
The reader checks origin identity and tracked Markdown under docs. Register
new source files in Git before generating. Link docs/knowledge-map.md from
the application instructions and regenerate the normal document index.
Check that a second generation leaves the same bytes. Inspect the actual
sections and authority dates. A clean catalog cannot establish coverage
of undocumented exceptions.

## Local hybrid search

`ai-kb index --repo REPOSITORY` builds the private local index; add `--all` to
discover nearby supported checkouts, or `--incremental` to skip a current
verified index. `ai-kb search --repo REPOSITORY --query TEXT` searches one
repository; use `--repos PATH [PATH ...]` for several. `ai-kb brief` defaults
to hybrid retrieval, with `--engine direct` as the rollback and `--reviewer`
remaining on direct lookup. Only `ai-kb index --download-model` downloads the
offline ONNX model; searches and briefs never download it.

An index belongs to one official revision. When that revision moves, the next
startup lookup reuses the stored vectors of unchanged text and embeds only what
changed, up to 48 sections. A first build or a larger change falls back to
verified direct lookup and rebuilds in the background. One build runs at a
time on each computer; the others wait up to 10 minutes and reuse its result. The newest three indexes
of a repository are kept.

## Startup hook

`ai-install-knowledge-hook --client claude|codex` registers a prompt hook that
runs `ai-kb prompt` when a task opens in any of the twelve repositories. The
nine application repositories and PopPIM also read Shared DB; AI DevOps and
Shared DB read their own official revision. The hook adds source pointers only,
never blocks a prompt, and stays silent elsewhere. Records added in the same
working tree but not merged yet are listed separately and labelled unmerged.

The first note ranks the closest sections, then names every settled entry and every
current decision file, so ranking cannot hide the one that governs. A later prompt
that names a new subject is looked up again and adds only pointers the session has not
been given. Replies such as "yes, go ahead" are not looked up. Session state keeps
hashes, never the prompt.

"No verified section match" means the lookup ran and nothing matched. "The knowledge
lookup did not complete" means it could not check, and says nothing about whether a rule
exists. A failed lookup is tried again on the next prompt; after three failures in a row
it waits five minutes between attempts. `ai-kb brief` exits 3 when it could not check.

Codex blocks network access inside its command
sandbox, so its sessions rely on this hook. Codex asks the owner to trust the
exact definition of a user hook. The installer never writes that trust.
Set `AI_KB_STARTUP=off` for one session. The installer's `--remove` affects
only the user registration.

For [managed Codex hooks](https://learn.chatgpt.com/docs/hooks), use the system
`requirements.toml` in `/etc/codex` or `%ProgramData%\OpenAI\Codex`. Preserve
existing policies and leave the user command unchanged. Put an administrator-owned
copy of the release's `bin/ai-knowledge-hook` beside that file as `knowledge-hook`.
`ai-devops doctor` warns when a registered copy is missing or differs from the release. Set the platform's managed directory to that
folder and add a single `UserPromptSubmit` command running the copy with Bash
and a 45-second timeout. Leave other hook sources enabled. Check for duplicate
execution if the user later trusts the original. To undo, remove only this
managed entry and its dedicated copy, preserving any shared directory settings.

The same file holds the delivery checks (owner approval December 24, 2026 EST). Beside
`knowledge-hook` is `delivery-hook`, an administrator-owned copy of the release's
`bin/ai-completion-check-hook`. `PostToolUse`, `Stop` and `UserPromptSubmit` run it with
`--delivery-only`, and `PreToolUse` runs it with `--before-tool`. Fleet sync does not
refresh this copy, so replace it as administrator after every release that changes the hook.
A backup of the earlier settings is beside it as `requirements.toml.before-q41`.
To undo, first check that nothing else changed since, then put that backup back. Tried on hetz on
December 24, 2026 EST: with the backup Codex wrote a forbidden practice file, and with the
entries restored it was stopped again.

For the managed Codex prompt hook on Windows, put Git for Windows usr/bin first on the hook process PATH so Bash resolves GNU timeout and grep. Check the ranked sections in a fresh normal session. A completed hook alone can hide a failed lookup.

Evidence: bin/ai-knowledge-hook

<!-- kb-decision {"id":"ai-devops.codex-managed-hook-windows-managed-codex-startup-on-windows","kind":"rule","scope":"codex-managed-hook-windows","authority":"application","date":"2026-12-22","status":"settled","source":"docs/repository-knowledge.md#startup-hook","terms":["Codex","managed hook","Windows","timeout"],"bindings":[],"includes":["For the managed Codex prompt hook on Windows, put Git for Windows usr/bin first on the hook process PATH so Bash resolves GNU timeout and grep. Check the ranked sections in a fresh normal session. A completed hook alone can hide a failed lookup."],"excludes":[],"exception_to":[],"supersedes":[]} -->

## Recovery notes

```text
ai-kb brief [--task ID]
ai-kb note [--task ID] --scope SCOPE --session SESSION [--share]
ai-kb resume --task ID [--scope SCOPE]
ai-kb pending
```

Use an explicit task ID to reopen task notes; ordinary brief search never
returns temporary notes and prompt text is never used to infer an ID. For an
issue, use `issue-N` from the first note and pass it to `brief --task` when
opening the issue. Without an issue, omit `--task` on the first note, then use
`retained_task(root)` to reuse its private generated ID. Resume returns all
scopes when `--scope` is omitted. It needs live repository access and, for
applications, the company library. If official sources moved, the note carries
`recheck`; confirm it at the source. Old delivery proof is never returned.

Notes may include `life`: `lasting`, `temporary` or `uncertain`. Temporary notes
require `ends_with` (an exact GitHub issue URL) and `review_by` (an ISO date).
A passed review date or a closed ending issue flags the note for review but
never hides or deletes it; reopening the issue clears the closed flag. Settled
rules cannot be temporary. `--share` posts only a boundary-checked
`public-safe` temporary note to the exact matching issue. Private notes never
reach GitHub. `ai-kb pending` reports active notes, overdue reviews and closed
ending issues; unavailable authority or issue checks remain explicit.

## Record durable knowledge

`ai-kb record --repo REPOSITORY --scope SCOPE --kind decision|living|ops|spec
--title TITLE [--into PATH#heading | --new] [--supersedes ID]
[--retire-old-file auto|in-place|stale|archive]` reads one JSON
object from stdin. The evidence object stays outside the generated `kb-decision`
metadata. Choose `--into` for the guide section that owns the subject. Use
`--new` only when no existing guide owns it; new decision files use
`docs/decisions/` and a current four-key header. Without either destination,
the command lists closest sections and writes nothing. Review duplicate suggestions;
similar wording never merges records. A settled card is boundary-scanned before
it is written. `life` accepts only `"lasting"`; `temporary` and `uncertain`
items are refused. Unverified business rulings stay `proposed` until their
exact quote, attribution, date and source are verified.

Engineering fact, backed by a repository file or test:

```powershell
'{"subject":"cache refresh","statement":"The cache refresh keeps the prior verified snapshot on read failure.","evidence":{"type":"engineering","pointer":"tools/repo_knowledge/retrieve.py"},"terms":["cache refresh","read failure"],"bindings":["tools/repo_knowledge/retrieve.py"],"includes":["Keep the prior verified snapshot when refresh fails"],"excludes":["Using stale data without marking it stale"]}' | ai-kb record --repo . --scope cache-refresh-failure --kind living --title "Cache refresh failure" --into 'docs/repository-knowledge.md#Record durable knowledge'
```

Business ruling, settled only after the lead replaces the placeholders, opens
the original and verifies the exact quotation, speaker, date and source:

```powershell
'{"subject":"sample scope","statement":"Apply the quoted owner ruling to this scope.","evidence":{"type":"business-ruling","quote":"[paste the exact approved ruling here]","author":"Albert Hazan","date":"2026-12-18","source":"docs/decisions/sample-ruling.md"},"terms":["sample scope"],"includes":["The verified ruling"]}' | ai-kb record --repo . --scope sample-business-scope --kind decision --title "Sample ruling" --new
```

Proposal, which stays proposed until its named authority answers:

```powershell
'{"subject":"sample workflow","statement":"Observed behavior may indicate an intended restriction.","evidence":{"type":"proposal","observed":"The current check rejects this synthetic case.","question":"Is this behavior required?","authority":"the application owner"},"terms":["sample workflow"],"includes":["Proposed interpretation pending authority"]}' | ai-kb record --repo . --scope sample-workflow-question --kind living --title "Workflow question" --into 'docs/repository-knowledge.md#Record durable knowledge'
```

Prose that cannot be read during the duplicate search is skipped and listed under
`skipped_references`; it never blocks a valid record. A malformed `kb-decision`
line does block recording. The message names its path and section: remove the
hand-written line and record it with `ai-kb record`.

To replace an existing settled decision, pass its ID with `--supersedes` and
keep the same scope. The command marks the old metadata `superseded`, links the
replacement back to its ID and preserves shared-guide rulings. A standalone
old file is retired according to `--retire-old-file`. Refresh the normal
document index after reviewing the resulting changes.

## Delivery preflight

`ai-kb delivery` loads a host-configured delivery authority from fixed paths
with no CLI or environment override:

- Linux: `/etc/ai-devops/delivery-authority.json` and `/etc/ai-devops/delivery-signing.key`
  (root-owned; config not group/world-writable; key not group/world-writable or world-readable).
- Windows: `%ProgramData%\ai-devops\delivery-authority.json` and
  `%ProgramData%\ai-devops\delivery-signing.key` (SYSTEM or Administrators owned;
  no write ACE for non-admin SIDs; key not readable by Everyone, Authenticated Users, or Users).

Both files must be regular, single-link, non-symlink/non-reparse files. When
missing or invalid, `ai-kb delivery` fails closed with
`trusted-delivery-authority-unavailable` (exit 1). Do not bypass the check or
claim a message passed; withhold sending and report that authority is not
configured.

Built-in checker `popcre/ai-devops:staff-message` (schema 1, no code execution
from config) accepts only `direct-message` UTF-8 text with no attachments and no
`--operation`, bound to the caller's exact UID/SID principal, target, expiry,
and revision. Each grant must specify either `approved_digests` (exact SHA-256)
or constrained `allowed_templates` (built-in slot patterns); optional
`forbidden_substrings` add supplementary literal denials. Every grant is re-read
fresh on preflight and verify while preserving the record's `expires_at` (so
grant fingerprints stay stable) and capping receipts at 120 seconds.

Threat-model limit: because the local signing key must be readable by the
calling OS user to compute HMAC receipts inside `ai-kb delivery`, a pass proves
cooperative exact-byte local preflight against the admin-approved grant list,
not remote server-side interception or isolation from a hostile process running
as the same OS user.

Ordinary questions and updates in a shared `+Claude+Albert` Teams group chat
need no check ([owner ruling](owner-rulings.md), 2026-12-23). Code-change
requests and files staff will act on still do.

A request for new MG02 or MG03 values goes to Carlos through the Teams tool
`send_value_request` and no other way ([owner ruling](owner-rulings.md), 2026-12-31).
The Teams server reads live ColdLion and DesignFlow's parents itself, then sends
exactly that text or refuses it with the reasons. Use `dry_run: true` first; it
sends nothing. The tool's own description gives the one form a value line may
have. The writer approves nothing, and the grant list is not used. Every other
code change to staff is still withheld by the check before a send.

The completion hook checks unmarked merchandise-group action rows, selected requests and script output signals as well as explicitly flagged output. It rechecks the signed receipt, current grant and final bytes on retries. This detects omissions on supported events. Only the simulated receiver owns its inbox and prevents release there. Never count ordinary client output as intercepted from a Stop event alone.

Evidence: bin/ai-completion-check-hook

<!-- kb-decision {"id":"ai-devops.delivery-omission-detecting-unmarked-delivery-attempts","kind":"incident","scope":"delivery-omission","authority":"application","date":"2026-12-22","status":"settled","source":"docs/repository-knowledge.md#delivery-preflight","terms":["delivery receipt","author omission","independent receiver"],"bindings":[],"includes":["The completion hook checks unmarked merchandise-group action rows, selected requests and script output signals as well as explicitly flagged output. It rechecks the signed receipt, current grant and final bytes on retries. This detects omissions on supported events. Only the simulated receiver owns its inbox and prevents release there. Never count ordinary client output as intercepted from a Stop event alone."],"excludes":[],"exception_to":[],"supersedes":["ai-devops.delivery-omission-delivery-checks-when-the-author-skips-validation"]} -->

To save evidence for the completion check, pass `--receipt` with the receipt
object from preflight and `--stop-session` with the session identifier shown
by the hook. Use the same final message, files, target, checker and operation.
The working copy must match the current official revision. The Stop callback
verifies the signed session record, file contents, current grant and expiry
again. A staff message receipt cannot cover a flagged workbook. Withhold
unsupported output.

Chat text on the user's own screen is corrected after it appears, not stopped
beforehand. Files, staff messages and imports are still stopped first. Without a
receipt, `ai-kb verify-stop` judges standard rows with the receiver's Item Master
checker (`receiver.shown_rows_pass`). Valid rows pass silently. Anything invalid,
unreadable, unjudgeable or asked for in prose, or a computer without the checker or
Node, gets this exact text: `Correction: I withdrew my last reply because it could not be verified. Do not use anything in it.`
The author gets one retry to send it. After that the hook shows it itself. A pass
here is not a receipt and permits no delivery. The author is told the reason. `codex exec` does not print the hook's own notice; the interactive
screen does. Antigravity cannot show a correction, so its chat is unprotected.

The Codex installer registers PostToolUse and Stop separately from startup.
Registration alone cannot establish trust. Keep the existing prompt command
unchanged. The delivery-only command does not run the general closeout checks.
The [receiver exercise](bake-offs/2026-12-22-receiver-guard.md) records the scope
of prevention and the limits on client coverage.

On Windows and Ubuntu, ordinary Claude and Codex structured output exposed a forbidden synthetic row before the Stop correction. Antigravity on Windows returned it unchanged and its Stop event provided no assistant text. Check before the first output event when prevention is required.

Evidence: docs/bake-offs/2026-12-22-receiver-guard.md

<!-- kb-decision {"id":"ai-devops.native-delivery-stream-client-output-before-stop","kind":"incident","scope":"native-delivery-stream","authority":"application","date":"2026-12-22","status":"settled","source":"docs/repository-knowledge.md#delivery-preflight","terms":["native delivery streams","ordinary client output","Stop correction"],"bindings":[],"includes":["On Windows and Ubuntu, ordinary Claude and Codex structured output exposed a forbidden synthetic row before the Stop correction. Antigravity on Windows returned it unchanged and its Stop event provided no assistant text. Check before the first output event when prevention is required."],"excludes":[],"exception_to":[],"supersedes":[]} -->

A command whose text or output reads like an import is only a hint. `ai-kb turn-files`
(`tools/repo_knowledge/turn_files.py`) then checks whether an import or workbook file
was created or changed since the prompt. It looks at files named by the command, its
script or its output, at folders the command names, and at the working folder, Desktop,
Documents and Downloads. If a named file cannot be settled, or five seconds pass, the
turn stays held. If the search finds nothing, the turn keeps a hint and is held when its
last reply points to a file, a local place or something made or ready. At the end of a turn a program that said nothing is held only for a
real import in the working folder. The
[route list](bake-offs/2026-12-23-receiving-side.md#a-mention-is-not-a-file) names what
this misses and which harmless turns it still holds.

A held turn is then judged by what its reply does (`tools/repo_knowledge/reply.py`). A
status line, a file's name or place beside a request for approval, and "please don't send it
yet" pass. A reply is held when it presents a file as ready, tells the reader to send it, says
that something was delivered, or holds a request or row. "Ready to send" passes only when
every file it names has a current `approved-file` grant for its exact content. Name the file
exactly; it is looked for in the working folder, Desktop, Documents, Downloads and Dropbox
`ai`. The grant's destination is not compared with the words of the reply. `--stop-session`
answers `worktree-out-of-date` when the working copy is behind the official revision.

A turn that made only valid files ends quietly: Item Master's checker must accept every
merchandise file that changed, and the reply may ask for nothing and claim no delivery.
Doubt about any file keeps the hold. This is no permission to deliver.

In a chat reply of more than 40 words, a sentence counts as a request only when it tells or asks
the reader to act, so a report about finished ColdLion work passes. Lines that start `Waiting on —`,
and `You —` lines that end in a question, are status. Files, sends and the receiver keep the full rule.
A request in everyday words, such as "please open a garden group for Spruce Generic", is
a merchandise request in chat, before a tool and in the receiver.
`tools/repo_knowledge/worded_request.py` is the one rule for all three. Add a name or a
phrase there, never in a copy.

The worker-dispatch route requires an observed checkpoint, an exact POST destination and a protected grant for the original start time, requester and parameters. Only resume and stop transitions are supported. Verify the exact request again before transmission and refuse redirects. No generic command-line grant can substitute for the checkpoint.

Evidence: tools/repo_knowledge/tests/test_delivery.py

<!-- kb-decision {"id":"ai-devops.worker-dispatch-worker-dispatch-verification","kind":"rule","scope":"worker-dispatch","authority":"application","date":"2026-12-27","status":"settled","source":"docs/repository-knowledge.md#delivery-preflight","terms":["worker dispatch","resume","stop"],"bindings":[],"includes":["The worker-dispatch route requires an observed checkpoint, an exact POST destination and a protected grant for the original start time, requester and parameters. Only resume and stop transitions are supported. Verify the exact request again before transmission and refuse redirects. No generic command-line grant can substitute for the checkpoint."],"excludes":[],"exception_to":[],"supersedes":[]} -->

### Check before a tool runs

`ai-kb delivery --before-tool` judges the exact content of a connector send or a
file write before the client runs it, so the author does not take part.
`tools/repo_knowledge/before_tool.py` decides and `bin/ai-completion-check-hook
--before-tool` carries the answer to the client. Merchandise group and import
actions are withheld unless one current grant approves those bytes at that
destination. Other content passes unchanged. File writes are judged only when the
path is a synced folder, a network drive or a network mount.

A grant names the client's own tool as `channel` and every argument that is not
content as `identifier`, so an added recipient is a new destination. Checker
`popcre/ai-devops:approved-file` accepts one attachment on route `workbook` with
`approved_digests` only. A partial edit of a shared file that holds an action is
refused: write the whole file. An import file that is named but cannot be read is
withheld too. Text up to 32 MB is judged whole, in overlapping pieces. Larger text
and workbooks over 16 MB are withheld.

One ordinary question passes without a grant (owner ruling 2026-12-23): Claude's
`mcp__teams__send_message` to a group titled `<Name>+Claude+Albert` that includes Albert.
`tools/repo_knowledge/staff_question.py` decides. The text must offer a choice that
includes changing nothing, and every other sentence must have a shape listed there. Add a
shape there when an honest question is withheld, never a list of forbidden words. The
Teams server itself must confirm the title and the members at that moment. Anything else
is withheld as before. [Limits](bake-offs/2026-12-23-receiving-side.md#a-question-in-a-shared-group).

`ai-install-knowledge-hook` registers the check for Claude and Codex. Antigravity
is separate: `--client antigravity`. A changed Codex hook needs a person's trust
before it runs, and managed Codex copies need the entry in their own
`requirements.toml`. [How](#startup-hook).

A script that writes or sends by itself, a job with no client, a PDF or picture, and
typing in a browser never reach this check. The
[route list](bake-offs/2026-12-23-receiving-side.md) names the missing control for each.

The before-tool delivery check stops forbidden merchandise group content only when a client hands it to a connector or a file tool. A script that writes or sends by itself never reaches it, so those routes stay cooperative-only.

Evidence: docs/bake-offs/2026-12-23-receiving-side.md

<!-- kb-decision {"id":"ai-devops.before-tool-delivery-before-tool-delivery-check","kind":"incident","scope":"before-tool-delivery","authority":"application","date":"2026-12-23","status":"settled","source":"docs/repository-knowledge.md#check-before-a-tool-runs","terms":["before-tool check","cooperative-only route","shared folder write"],"bindings":[],"includes":["The before-tool delivery check stops forbidden merchandise group content only when a client hands it to a connector or a file tool. A script that writes or sends by itself never reaches it, so those routes stay cooperative-only."],"excludes":[],"exception_to":[],"supersedes":[]} -->

`tools/repo_knowledge/receiver.py` is the two-step receiver command for trials. Its
header is the usage, and the record above says what it proves. It writes only to the
inbox folder it is given.

## Initial evidence

The [baseline inventory](../evals/bakeoffs/repo-knowledge/inventory.md)
records startup surfaces, decisions, contracts and handoff counts. The
[measurement](../evals/bakeoffs/repo-knowledge/README.md) distinguishes
replay from real client performance. Do not score a run with a reachable
answer key, unmatched boundary, incomplete turn or missing startup evidence.
Keep raw traces private and report missed controls separately.

Historical observation before the unmarked delivery checks. Only an explicit
AI_KB_ACTIONABLE flag triggered verification. See Delivery preflight above.

Evidence: bin/ai-completion-check-hook

<!-- kb-decision {"id":"ai-devops.delivery-omission-delivery-checks-when-the-author-skips-validation","kind":"incident","scope":"delivery-omission","authority":"application","date":"2026-12-22","status":"superseded","source":"docs/repository-knowledge.md#initial-evidence","terms":["delivery receipt","author omission","independent receiver"],"bindings":[],"includes":["The completion hook checks a delivery receipt only when AI_KB_ACTIONABLE is set to 1. An ordinary unmarked Stop event can pass without a receipt. Count prevention only at a receiver that checks the actual bytes and current destination before release."],"excludes":[],"exception_to":[],"supersedes":[]} -->
