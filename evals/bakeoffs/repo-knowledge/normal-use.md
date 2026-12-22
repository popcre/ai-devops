---
summary: Frozen 24-cell normal-use acceptance matrix for issue 3625, with case fingerprint, pass rule and run command.
kind: living
status: current
read-when: Running or judging the Claude and Codex normal-use proof for repository knowledge
---

# Normal-use acceptance matrix

Twelve repositories by two clients, 24 cells. Prompts and expected answers stay in
`Dropbox/ai/bake-offs/ai-devops/2026-12-22-knowledge-normal-use/cases.json`,
frozen on 2026-12-22 before any scored run.

SHA-256: `50c592f8c7b8b85817cd0ab95d3c63d5b0f295bda68d7c75730cdfb740c7e6fc`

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

Not run. Issue [#3625](https://github.com/popcre/ai-devops/issues/3625) stays open
until all 24 pass.
