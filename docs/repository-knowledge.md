---
summary: Authoring, validating and recovering scoped engineering decisions in POP repositories.
kind: living
status: current
read-when: Adding a decision, regenerating an application guide or investigating missing context
---

# Repository knowledge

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

## Recovery notes

`ai-kb resume` needs live access to the repository and, for applications, the
company library. It works from a task branch or an older checkout. If official
sources moved after a note was saved, the note carries a `recheck` field. Confirm
it at the source before use. Its old delivery proof is never returned. Without
verified access only the note ID is shown. A resolved note stays resolved.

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

To replace an existing settled decision, pass its ID with `--supersedes` and
keep the same scope. The command marks the old metadata `superseded`, links the
replacement back to its ID and preserves shared-guide rulings. A standalone
old file is retired according to `--retire-old-file`. Refresh the normal
document index after reviewing the resulting changes.

## Initial evidence

The [baseline inventory](../evals/bakeoffs/repo-knowledge/inventory.md)
records startup surfaces, decisions, contracts and handoff counts. The
[measurement](../evals/bakeoffs/repo-knowledge/README.md) distinguishes
replay from real client performance. Do not score a run with a reachable
answer key, unmatched boundary, incomplete turn or missing startup evidence.
Keep raw traces private and report missed controls separately.
