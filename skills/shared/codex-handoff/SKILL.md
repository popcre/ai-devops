---
name: codex-handoff
description: "Hand a substantial implementation, ops, or verification task to Codex (Luna, Terra, or Sol), drive it to completion, and verify. Use when Neon High (Antigravity) or Claude orchestrates Codex as helper/executor, for \"use codex\", \"have codex do X\", \"hand this off to codex\", \"use the codex-cli MCP\", \"delegate this to gpt-5\", or long autonomous second-engine work. Opinions, reviews and small changes go to ask-codex."
---

# codex-handoff

Codex (OpenAI's coding CLI: Luna, Terra, and Sol) is a strong second engine on
Albert's machines. **Neon High (Antigravity)** or **Claude** plans, specs, and
verifies; Codex executes implementation and multi-step ops. The high-value
pattern is a **handoff loop**: the orchestrator (Neon High or Claude) writes a
tight, concrete brief → Codex executes autonomously → the orchestrator verifies
every result itself. This skill captures how to run that loop so the handoff is
self-contained and the result is never trusted blind.

## Model and reasoning selection (Neon High orchestrator)

- **Default for concrete helper steps (`gpt-6-luna` at `high` reasoning):**
  Neon High gives Codex **clear, concrete, step-by-step instructions** (exact
  files, exact edits, and exact verification gates) and dispatches to
  `gpt-6-luna` with `--effort high`. For harder bounded Luna or visual/computer-use
  `gpt-6.1-terra` steps, `xhigh` and `max` are also unblocked. Neon High **must
  verify the result itself** (read the report and diff, re-run the gates, and
  independently confirm outcomes).
- **Looser / more autonomous coding (`gpt-6.2-sol` at `low` reasoning):**
  If the executor instead needs to handle looser coding work on its own with
  less step-by-step specification, use `gpt-6.2-sol` at `--effort low` (step
  up to `medium` only when judgment is genuinely required). Sol remains
  restricted to `low` and `medium`; **Astra (`gpt-6.2-astra`, `gpt-6-astra`)
  is blocked completely for helper and execution work** (reserved for reviews
  only).

## Trigger phrases

- "use codex to…", "have codex do…", "hand this off to codex", "let codex build it"
- "use the codex-cli MCP to…" (see the transport note — the MCP is native now)
- "delegate this to gpt-5 / the other model"
- any long implementation or prod-ops task the user wants run in the background

## Transport: `ai-codex-exec` (default for autonomous handoffs), or native MCP

**Use `ai-codex-exec` for autonomous implementation, ops, and test handoffs.** It
wraps `codex exec` so every run automatically:

1. Creates an isolated linked Git worktree when `--worktree` is passed (keeping canonical checkouts landing-only). It links to private copies of portable `node_modules` directories. Install dependencies in the worktree when they use external links or require a Python virtual environment. Pass `--no-link-packages` to skip reuse. Cleanup verifies ownership before removing package links.
2. Spins up a clean disposable local PostgreSQL cluster when `--pg` is passed (exporting `DATABASE_URL`, `BRAIN_TEST_DATABASE_URL`, `TEST_DATABASE_URL`, and `PG*`, and destroying it on exit).
3. Enforces model-aware reasoning effort and blocks Astra for execution: `low` / `medium` for Sol (default `gpt-6.2-sol` at `medium`, or pass `--model gpt-6-luna` / `gpt-6.1-terra` where `low`, `medium`, `high`, `xhigh`, and `max` are allowed; Astra models and `none`/`minimal`/`ultra` efforts are refused).
4. Resolves the real non-junction `codex.exe` on Windows and checks for `401 token_expired` warnings.
5. Streams concise live progress lines to stderr and saves the full event log + `-o` report under `~/.local/state/ai-devops/codex-exec/<run-id>/`.

Preflight check: `ai-codex-exec doctor --live`. For short interactive debates, continue using `ai-codex` (`ask-codex`) or the native `codex-cli` MCP where available. Note on Windows: never point directly at `…\AppData\Local\Programs\OpenAI\Codex\bin` (a junction where sandbox writes silently fail); `ai-codex-exec` refuses that path automatically.

## Write a self-contained brief (this is the whole game)

Codex starts with a **clean context window** — it knows nothing about this chat.
The brief IS the handoff, so hold it to the `handoff-writer` standard: a stranger
who walked in this morning must be able to execute it with zero questions. Write
the brief to a file in the scratchpad (never inline a giant prompt on the command
line). Include, in this order:

- **The goal** — what to build/run/prove, stated as an outcome, not a vibe.
- **Exact anchors** — file paths, function names, commit SHAs, table/column names,
  Trigger task names, setting keys. Never "the relevant file"; name it.
- **Safety rules** — the load-bearing constraints. For this repo family that
  usually means: prod DB access ONLY via the 1Password session pooler (never the
  repo's local `.env.local`, which points at an OLD project); settings are
  single-encoded jsonb; **restore any prod state you mutate** and re-verify the
  restore; don't commit/push unless the user asked; **never paste secret values**
  into files or the report — tell Codex to fetch them from 1Password (`op`,
  vault `vibe_coding`) itself.
- **The plan** — the steps, in order, with the exact verification query/command at
  each gate and the expected result. Give Codex room to adapt, but pin the
  contract and the safety rails.
- **The required report** — tell Codex its final message must be a structured
  report: commands run, observed results/evidence, any diff, a clear PASS/FAIL
  verdict, and anything it could NOT complete and why.

## Run it (background for anything non-trivial)

Long tasks (prod runs, multi-file builds, test loops) should run in the
background so partial work survives and the chat stays light — this mirrors
Albert's standing "long operations as background tasks" rule. Use
`ai-codex-exec` so worktree isolation, optional disposable PostgreSQL, model and
effort pinning, live progress streaming, and `-o` report capture are all
handled consistently:

```bash
SP="<scratchpad-dir>"
# Concrete, step-by-step helper task from Neon High (default helper route):
ai-codex-exec run \
  --repo /path/to/repo \
  --worktree \
  --model gpt-6-luna \
  --effort high \
  --name my-task \
  --prompt-file "$SP/codex-brief.md" \
  --report "$SP/codex-report.md" \
  > "$SP/codex-summary.txt" 2> "$SP/codex-progress.log"

# Looser / more autonomous coding task handled on its own:
ai-codex-exec run \
  --repo /path/to/repo \
  --worktree \
  --model gpt-6.2-sol \
  --effort low \
  --name my-loose-task \
  --prompt-file "$SP/codex-brief.md" \
  --report "$SP/codex-report.md" \
  > "$SP/codex-summary.txt" 2> "$SP/codex-progress.log"
```

Notes on the flags:
- `--effort` is **enforced per model**:
  - **Luna & Terra** (`gpt-6-luna`, `gpt-6.1-terra`, etc.): `low`, `medium`,
    `high`, `xhigh`, and `max` are allowed (`none`, `minimal`, `ultra` refused).
    Use `gpt-6-luna` at `high` as the default helper for concrete, clear steps.
  - **Sol** (`gpt-6.2-sol`): only `low` and `medium` are allowed (`high`, `xhigh`,
    `max`, `none`, `minimal` refused). Use `gpt-6.2-sol` at `low` when the
    executor must handle looser coding work on its own (`medium` only if
    judgment is required).
  - **Astra** (`gpt-6.2-astra`, `gpt-6-astra`): **blocked completely** for
    helper and execution work (reserved for read-only reviews only).
  - `ai-codex-exec` prints the selected model and effort in its startup banner.
- By default `ai-codex-exec run` uses `-s workspace-write -c approval_policy="never"`.
  Pass `--network` to enable `sandbox_workspace_write.network_access=true` and install packages inside that sandbox; it unsets `NODE_EXTRA_CA_CERTS` and provisions disposable writable package caches under `$TMPDIR`. `--keep-extra-ca-certs` preserves `NODE_EXTRA_CA_CERTS` when needed. Pass `--full-access` (which passes `--dangerously-bypass-approvals-and-sandbox`) only when full host access is needed; pair it with strict scope limits and a **restore checklist** in the brief.
- Pass `--pg` (plus optional `--pg-db test_db --pg-extensions vector`) when the
  task needs a clean, isolated local PostgreSQL instance; `ai-codex-exec` starts
  and tears down the temporary cluster automatically on exit.
- Pass `--cleanup-if-clean` for read-only/probe runs, or run
  `ai-codex-exec cleanup <run-id>` after inspecting and landing edits from a
  worktree run.

## Verify Codex's work — non-negotiable

Albert's standing rule: **verify a sub-agent's / Codex's work.** Whether the
orchestrator is **Neon High** or **Claude**, every session that verifies catches
real bugs in otherwise-good Codex output by reading the diff and running the
gates. When Codex reports done:

1. **Read the report** (`codex-report.md`) and the diff (`git diff`) yourself —
   don't take the verdict at face value.
2. **Re-run the gates** the task should satisfy: typecheck / the repo's `verify:*`
   scripts / `git diff --check`.
3. **Independently confirm outcomes** with your own tools where you can — e.g.
   read prod state via the Trigger/Supabase MCPs rather than trusting Codex's
   quoted query output; **and confirm any mutated prod setting was actually
   restored.**
4. Only then report to Albert with evidence (SHAs, run ids, query results), and
   flag anything Codex skipped or couldn't finish.

## Optional third opinion (never let a reviewer stall work)

- If Neon High wants or needs a third opinion on a plan, diff, or tricky
  question, prepare the read-only brief using `ask-glm` and start a uniquely named
  **GLM 5.4 high** session in the background. Set `brief` to the brief's path
  and `SP` to the scratchpad directory.

  ```bash
  glm_name="codex-handoff-glm-$(date +%s)-$$"
  AI_SECOND_OPINION_TIMEOUT=60 ai-glm new "$glm_name" --prompt-file "$brief" \
    > "$SP/glm-opinion.log" 2>&1 &
  ```

  Continue verification immediately.

- **Hard rule: never let a reviewer bog down or stop work.** Third opinions are
  advisory only. If GLM gets stuck, fails, or is very slow, immediately drop it
  (run `ai-glm abort "$glm_name"` if the session is hanging) or use the
  same brief for **Muse Spark 1.3 Contributor** with the same timeout.

  ```bash
  AI_SECOND_OPINION_TIMEOUT=60 ai-muse new "codex-handoff-muse-$(date +%s)-$$" --prompt-file "$brief" \
    > "$SP/muse-opinion.log" 2>&1 &
  ```

  Continue verification immediately. If Muse is slow or unavailable, drop the
  third opinion. Never wait in a retry loop or block delivery on a reviewer.

## Anti-patterns

- Inlining a huge prompt on the command line instead of a brief file.
- Retrying the `codex-cli` MCP after "Codex CLI Not Found" — fall back to the CLI.
- Letting Codex commit/push, or run prod mutations, without a restore checklist.
- Reporting Codex's PASS to Albert without independently re-verifying it.
- Pasting a connection string, token, or key into the brief — point Codex at
  1Password instead.
