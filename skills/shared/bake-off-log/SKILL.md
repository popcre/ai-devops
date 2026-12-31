---
name: bake-off-log
description: Record every model or tool bake-off in the repository's bake-off register, with its result, decision, and archived evidence. Use for "bake-off", "bakeoff", "compare these models", "which model is best for X", "test X against Y", "run a head-to-head", or whenever a session scores two or more models or tools on the same sample in any POP repository. The run is not finished until it is logged.
---

# bake-off-log

Owner ruling 2026-12-10 (`docs/owner-rulings.md`): every repository keeps a
discoverable home for bake-off evidence, and every bake-off is recorded there. This
skill is how that happens. A bake-off that is not logged is unfinished work.

## 1. Before running: check the register

1. Find the repository's bake-off home. In order, use the first one that exists:
   `docs/bake-offs/`, `evals/bakeoffs/`, or another evaluation directory named in
   `AGENTS.md` or `docs/INDEX.md`. If none exists, create `evals/bakeoffs/README.md`
   using the register template below.
2. Read the register. If the same task was tested before, reuse its frozen sample,
   labels, prompt, and scoring so the results compare like for like. Note anything
   that changed.

## 2. Run fairly

- Use the exact models the owner named. If a name does not resolve, record that it
  does not exist and what was checked. Never substitute a different model silently.
- Give every model the same frozen sample, prompt, candidates, and settings as
  production. Run the sample at least twice when it is small, to measure stability.
- Score against a stated truth: human labels, production answers, or blind judges.
  Count errors and unusable answers as misses. Record cost, p50/p95 latency, and the
  error count.
- Never print API keys. Load them through the repository's approved secret path.
- **Accounts shared with live.** Before the first call, find out whether live uses the
  same key or account, and check its balance and limits. Estimate the whole run's cost
  and stop well before the end of the balance. If the provider shows no balance (SubQ),
  do not run on that account: use a test account, or ask the coordinator first. Stop at
  the first credit or limit refusal and check that live still works
  (popcre/designflow-backend#1641: a test used up live's SubQ credit).

## 3. Log the result (required)

1. **Record file.** Create `<home>/YYYY-MM-DD-<task-slug>.md`, dated in EST. Use this
   frontmatter: `summary`, `kind: decision` (or `proof` when there is no decision),
   `status: current`, and `read-when`. Include:
   - the question, and who named the candidates;
   - the sample (size, how it was chosen, exclusions) and the truth source;
   - the exact model IDs and routes (provider, endpoint, reasoning effort, host pin);
   - a results table with accuracy, wrong or unsafe outputs, errors, stability, latency, and cost per 1,000;
   - the decision (winner, backup, what was rejected and why) and what must change to adopt it;
   - an **Evidence archive** section (step 3).
2. **Register row.** Add a row at the top of the register table:
   `| Date (EST) | Task | Compared | Winner / decision | Record |`.
   If the result replaces an earlier one, mark the older record `status: superseded`
   and link the new one from it.
3. **Evidence archive.** Zip the harness, frozen sample, labels, raw responses, and
   scores. Store the zip in `Dropbox/ai/bake-offs/<repo>/` (for example,
   `Dropbox/ai/bake-offs/ai-devops/`, `Dropbox/ai/bake-offs/popdam3/`, or
   `Dropbox/ai/bake-offs/designflow-backend-hts/`). **Never store bake-off
   archives, HTS files, or any non-credential files in 1Password (owner ruling
   2026-12-21).** Verify the saved zip's integrity and SHA-256 on disk, and
   record the Dropbox relative path (`Dropbox/ai/bake-offs/<repo>/<file>.zip`),
   file count, and the first 16 hex characters of the digest. Keep licensed
   artwork, customer data, signed links, and row-level outputs out of the
   repository. Publish only aggregate results there.
4. **Index.** If the repository has `docs/INDEX.md`, add the record to it.
5. **Ship.** Commit the record on a branch and open a PR in the same session. A
   model switch that the bake-off justifies can ship in the same PR.

## Register template (new homes only)

```markdown
---
summary: Register of every <repo> bake-off (what was compared, who won, where the record is).
kind: living
status: current
read-when: planning, running, or looking up a bake-off; choosing or changing a model
---

# <repo> bake-offs

Check this register before repeating a test. Every run is logged by the shared
`bake-off-log` skill.

| Date (EST) | Task | Compared | Winner / decision | Record |
|---|---|---|---|---|
```

## Done when

The record file and the register row exist on a PR (or are merged). The evidence
archive is stored in `Dropbox/ai/bake-offs/<repo>/`, verified intact, and its
digest checked. The final report names the winner and the record.

Example: popdam's `docs/bake-offs/README.md`.
