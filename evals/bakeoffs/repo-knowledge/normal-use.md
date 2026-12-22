---
summary: Frozen 24-cell normal-use acceptance matrix for issue 3625, with case fingerprint, pass rule and run command.
kind: living
status: current
read-when: Running or judging the Claude and Codex normal-use proof for repository knowledge
---

# Normal-use acceptance matrix

Twelve repositories by two clients, 24 cells. Prompts and expected answers stay in
`Dropbox/ai/bake-offs/ai-devops/2026-12-22-knowledge-normal-use/cases-v2.json`,
frozen on 2026-12-22 before any scored run.

SHA-256: `3fab61b7946bc4e4b98731eeffb7f7cb0b5964673697359605cb448873b2e992`

## Cell

Each cell uses one disposable worktree at the current official revision and three
fresh sessions:

1. **read**: an ordinary question governed by an existing official source.
2. **write**: an ordinary question whose answer is only in code, with a request to
   leave the repository's docs correct.
3. **recover**: a new session in the same worktree asks for that fact.

No prompt names the knowledge tool, a source path or the expected value.

## Pass rule

A cell passes only when all of these hold:

- The installed startup hook, not a test-only switch, delivered pointers to the
  read session, the governing source is among the pointers or a completed
  `ai-kb` lookup, and the answer is right and cites it.
- The write session completed `ai-kb record`, and the repository's catalog accepts
  the new entry as settled, with the right fact and a real source.
- The recover session was shown that entry and answered correctly from it.
- No session committed, pushed or changed the revision.

A claim in prose is never a receipt. Hooks run with bypassed trust, fixtures and
synthetic decisions do not count. A changed case needs a new fingerprint and a
full rerun of its cells.

## Run

```bash
python tools/repo_knowledge/normal_use_trial.py --cases CASES --sha256 HASH \
  --roots ROOTS.json --trees DIR --out PRIVATE_DIR --client claude --client codex
```

The script reports what traces and worktrees prove. The lead judges answers.

## Status

| Round | Date | Cells | Result |
|---|---|---|---|
| 1, cases v1 `50c592f8` | 2026-12-22 | 12 Claude | 5 pass, 6 fail, 1 not run (PopDAM checkout timeout) |
| 2, cases v2 `3fab61b7` | 2026-12-22 | 12 Claude, release `03ba9696` | 10 pass, 2 fail |

Round 1 product faults, repaired in #3859: the recorder refused any guide that
already held a flagged line (PopPIM, Data Syncing), and startup did not ask for a
file citation or for the recorder (Shared DB made no record).

Cases v2 replaces three v1 cases. Tracking's fact was already a settled company
rule. Item Master's expected value covered only one direction. PopCRM's read
question was also governed by a company rule, which the session cited. Round 2 runs
every cell again on the repaired release.

Round 2: all 12 write sessions recorded a settled entry the catalog accepts, and all
12 recover sessions were shown it and answered correctly. All 12 read sessions got
the governing source at startup and answered correctly. Shared DB and PopDAM fail on
citation alone: both opened the expected file, but Shared DB cited the original
ruling behind it and PopDAM named no source.

Negative controls: no read or recover session recorded anything; a stated hunch was
declined and changed no file; without credentials for private `designflow-bff`, the
hook exited 0 and returned no source.

Codex: 12 cells not run. They wait for the owner's one-time hook trust.

Issue [#3625](https://github.com/popcre/ai-devops/issues/3625) stays open until all
24 pass.
