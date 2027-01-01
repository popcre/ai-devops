---
summary: Documentation for the advisory ai-doc-health tool that measures router size, headers, index and stale docs.
kind: ops
status: current
read-when: Running or configuring documentation health checks
---

# Documentation health (`ai-doc-health`)

`bin/ai-doc-health` measures the documentation rules that used to live only in
prose: router size, document size, document headers, a generated index, stray
root files, old handoffs and duplicates. It is **advisory** — it never blocks a
merge (owner ruling 2026-10-30). Its teeth are a pull-request comment, a weekly
run that keeps one rolling `Documentation health` issue per repository, and the
session-end skills, which run it and fix what the session caused.

Origin and reasoning: popcre/designflow-backend issue 391 and that repo's
`plan_docs-lookup-cleanup-and-upkeep.md`. Reachability itself stays with
[`ai-doc-reachability`](doc-reachability.md); this tool calls it.

## Use

```bash
python3 bin/ai-doc-health --repo <path>              # list faults; exit 0 clean, 1 faults, 2 config error
python3 bin/ai-doc-health --repo <path> --fix-index  # rewrite the index from document headers
python3 bin/ai-doc-health --repo <path> --json
python3 bin/ai-doc-health --repo <path> --siblings ../other-repo ...   # cross-repo duplicates
```

Only files listed by `git ls-files` are judged. Each fault is one line:
`<check-id> <path> <plain reason>`.

## Config: `.doc-health.json` at the repository root

```json
{
  "exclude": ["shared-db/**", "node_modules/**", ".claude/**", "docs/archive/**"],
  "router": "AGENTS.md",
  "router_max_bytes": 30000,
  "living_max_bytes": 60000,
  "handoff_dir": "HANDOFF.d",
  "handoff_max_age_days": 30,
  "index": "docs/INDEX.md",
  "header_exempt": ["AGENTS.md", "CLAUDE.md", "README.md", "HANDOFF.md", "HANDOFF.d/**"],
  "root_markdown_allow": ["AGENTS.md", "CLAUDE.md", "README.md", "HANDOFF.md", "plan_*.md"],
  "status_stale_days": 120,
  "property_names": false,
  "property_names_skip": []
}
```

Every key is optional and defaults to the value shown, except `exclude`, which
defaults to empty. A missing file or a wrong type is exit 2.

## Property names in public repositories

Property names stay out of public repositories (popcre/shared-db owner ruling
6.51). A public repository sets `"property_names": true`; every `property-name`
fault then gives a file and a line number and never repeats the name. Write the
codes (`XX/YY`) or `property <core.property id>` there instead. Private
repositories leave it off.

- It reads tracked `.md`, `.csv` and `.txt` files, including excluded ones, but
  not the `shared-db/` copy. It does not read program code or tests.
- Keep both the name list and its searchable hashes private. Rebuild
  `~/.local/state/ai-devops/property-name-hashes.txt` on each trusted machine
  from the private list described in
  `u2giants/licensor-source-data`, `public-repo-originals/README.md`, with
  `ai-doc-health --write-name-hashes <file>`. Rebuild from the original names
  to preserve punctuation inside names. Missing hashes produce an advisory
  warning while the other documentation checks still run.
- `property_names_skip` lists data files a program still reads with real names,
  so each one is not repeated on every pull request.
- A one-word name counts only when capitalized. A few very common words and
  names that are also licensor names are left out, so a clean result is not proof.

## Document header

Every Markdown file that is not exempt opens with this front matter, closed
within the first 2 KB. Other keys may sit beside these four.

```yaml
---
summary: One sentence, at most 160 characters, saying what is in here.
kind: decision | living | ops | plan | spec | proof | archive
status: current | open | done | stale
read-when: Short phrase naming the task that needs this file.
---
```

The index file is built from these headers: one section per kind, one row per
document, with decisions first. Never edit the index by hand; edit the header and run `--fix-index`.

## Decisions catalog

A design decision or owner ruling that later sessions must not contradict gets
its own small file, `docs/decisions/<YYYY-MM-DD>-<slug>.md`, with `kind: decision`
and `status: current`. Its body says what was decided, by whom and when (quote an
owner ruling verbatim), why, and what was rejected. The generated index lists
every decision first, one line each, so the catalog is the `## decision` section of
`docs/INDEX.md`; the router carries one standing line telling sessions to search
that section for their topic before changing anything. When a decision is
replaced, write the new one and move the old file to `docs/archive/decisions/`
with `kind: archive`; the archive is excluded, so the catalog never grows with
history. Never put a decision only in a handoff: handoffs are deleted.

## Checks

| id | Fault |
|---|---|
| `router-size` | router file larger than `router_max_bytes` |
| `living-size` | a document over `living_max_bytes` whose kind is not plan, proof or archive |
| `header-missing` | a non-exempt document without a valid header |
| `index-stale` | the committed index differs from what the headers produce |
| `unreachable` | no chain of links from a root reaches the file; runs only when `.doc-reachability.json` exists |
| `root-stray` | a root Markdown file that `root_markdown_allow` does not name |
| `handoff-old` | a handoff whose file-name date (`YYYY-MM-DD` or `YYYYMMDD`) is older than `handoff_max_age_days`, or has no date |
| `dup-in-repo` | two tracked documents with identical bytes |
| `dup-across` | with `--siblings`, a document identical to one in a sibling repository; files under 600 bytes are pointers and are skipped, as are header-exempt files |
| `status-stale` | status is open or current but no commit touched the file in `status_stale_days`; skipped in a shallow clone |

## This repository's settings

`.doc-health.json` here differs from the defaults for these reasons:

- **Excluded, not headed:** `skills/**` and `templates/**` are installed onto
  machines and carry their own front matter; `config/**` holds agent profiles
  that the provider tools parse; `tests/**` holds fixtures and dated evidence
  that suites read byte-for-byte; `.github/**`, `.claude/**`, `transcripts/**`
  and `node_modules/**` are not documentation.
- **Root allow list:** `bugs.md` is the active bug list this router and several
  documents name; `IMPLEMENTATION-PLAN.md` is the file name the plan standard,
  two skills, `bin/ai-review-simple` and a test expect at the root; `fix_*.md`
  are older plans that tests and `config/repo-identities.tsv` reference by
  root path. Moving any of them needs a code change first.
- **Archive:** finished plans and superseded root prompts and analyses live in
  [`docs/archive/`](archive/). Preserve their four-key headers and update links
  when moving a plan. The generated index includes these documents at their
  archive paths.
- The advisory workflow is `.github/workflows/doc-health.yml`; it is never a
  required check.

## Weekly index repair

The keeper regenerates a stale index even when other faults are present. It
uses a one-hour GitHub App token scoped to this repository with Contents and
Pull requests write permissions for the push and pull request creation. The
workflow token looks up pull requests and maintains the rolling issue. The
`pop-ai-watchers` installation must grant both write permissions for the repair
to open a pull request and start its normal checks.

An open repair pull request up to one day old clears only the `index-stale`
entry from the rolling issue. The keeper leaves open repair branches alone.
If the keeper cannot confirm or open a pull request, the fault stays visible.
Other faults continue to be reported.

The weekly keeper retains index-stale when its pull request is more than one day old, and names that pull request in the rolling issue.

Evidence: tests/test-doc-health-keeper.sh

<!-- kb-decision {"id":"ai-devops.doc-health-keeper-weekly-index-repair","kind":"rule","scope":"doc-health-keeper","authority":"application","date":"2026-12-28","status":"settled","source":"docs/doc-health.md#weekly-index-repair","terms":["weekly documentation keeper","index-stale"],"bindings":["tools/ci/doc-health-keeper.sh"],"includes":["Keep reporting a stale index when the repair pull request is more than one day old."],"excludes":["Clearing unrelated documentation faults when the keeper opens a pull request."],"exception_to":[],"supersedes":[]} -->

The weekly documentation keeper reports a scan that exits 1 without faults as a scan error and keeps the rolling Documentation health issue open. The keeper's pinned checker must retain decision documents when regenerating the index.

Evidence: tests/test-doc-health-keeper.sh

<!-- kb-decision {"id":"ai-devops.doc-health-keeper-scan-errors-weekly-documentation-keeper-scan-errors","kind":"rule","scope":"doc-health-keeper-scan-errors","authority":"application","date":"2026-12-28","status":"settled","source":"docs/doc-health.md#weekly-index-repair","terms":["weekly documentation keeper","scan-error","decision documents"],"bindings":["tools/ci/doc-health-keeper.sh",".github/workflows/doc-health.yml"],"includes":["Report exit 1 with empty fault output as a scan error.","Keep decision entries in a repaired index."],"excludes":["Treating a failed scan with no output as clean."],"exception_to":[],"supersedes":[]} -->

## Weekly backlog counts

The keeper prints four backlog counts on scheduled and manual runs. Each count
that exceeds its limit adds an advisory `backlog-limit <group> <count>/<limit>`
line to the rolling `Documentation health` issue.

| Group | What counts | Repository variable | Default limit |
| --- | --- | --- | --- |
| `digests` | Open issues with titles starting with `ai-blocker-watch digest` | `BACKLOG_LIMIT_DIGESTS` | 1 |
| `old-prs` | Open pull requests created more than 14 days ago | `BACKLOG_LIMIT_OLD_PRS` | 15 |
| `review-findings` | Open issues labelled `review-finding` or titled starting with `Review finding:`, each counted once | `BACKLOG_LIMIT_REVIEW_FINDINGS` | 50 |
| `root-plans` | Tracked `plan_*.md` files at the repository root | `BACKLOG_LIMIT_ROOT_PLANS` | 100 |

Repository variables accept nonnegative integers. An empty variable uses its
default. The workflow opts in with `BACKLOG_CHECK_ENABLED=true` and uses the
workflow token for paginated reads. If a count fails, the log marks that group
unavailable and the rolling issue records an advisory. Available counts still
run and the keeper continues.

The weekly keeper prints the digest, old pull request, review finding and root plan counts. A count above its configured limit goes to the rolling Documentation health issue as an advisory.

Evidence: tests/test-doc-health-keeper.sh

<!-- kb-decision {"id":"ai-devops.doc-health-backlog-weekly-backlog-counts","kind":"rule","scope":"doc-health-backlog","authority":"application","date":"2026-12-28","status":"settled","source":"docs/doc-health.md#weekly-backlog-counts","terms":["weekly documentation keeper","backlog counts","backlog-limit"],"bindings":["tools/ci/doc-health-keeper.sh",".github/workflows/doc-health.yml"],"includes":["An enabled keeper reports all four groups on scheduled and manual runs.","A count above its limit appears in the rolling documentation issue."],"excludes":["A count equal to the limit is within the limit.","A failed count is unavailable and does not become zero or fail the keeper."],"exception_to":[],"supersedes":[]} -->

## Tests

```bash
python3 tests/test-ai-doc-health.py
bash tests/test-doc-health-keeper.sh
```

Retirement path: if `ai-doc-safety` absorbs these checks, this command becomes
a thin alias and is then removed.
