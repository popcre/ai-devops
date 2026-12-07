---
summary: How to adapt model commands and roles to a machine and how scripts use them.
kind: ops
status: current
read-when: Adapting model commands for a new machine
---

# Model Setup

How to adapt the model **commands** to your machine. For the full list of
`models.env` variables and where config lives, see
[`configuration.md`](configuration.md) — that is the canonical config reference
and is not duplicated here. This doc focuses on the model-specific concerns:
roles, adapting CLI flags, and how the scripts use the commands.

## The model workflow (roles)

- **GPT-5.6-Sol / Codex (medium reasoning)** — planning, implementation, testing,
  and fixing. Only implementation and testing receive workspace write access.
- **Pipeline review stages** — a registered pool reviewer (default Muse; override
  with `AI_PIPELINE_REVIEW_PROVIDER`). Claude left the reviewer pool on
  2026-09-30 and is no longer an approval reviewer. Discretionary pipeline review
  runs only for `popcre/shared-db` work and for task classes whose gate already
  demands a review (owner 2026-10-13, popcre/ai-devops#1714).
- **GLM-5.3** — rotation reviewer (restored 2026-09-30). Never reviews
  GLM-orchestrated (ZCode) work. Also usable as an explicitly requested second
  opinion through `ai-glm`. The rotation pool is Muse, DeepSeek, GLM, and StepFun
  (owner 2026-10-13, popcre/ai-devops#1714).
- **Grok Build 4.6** — frozen 2026-10-13: installed and callable by name through
  `ai-grok-review` (read-only) and `ai-grok-implement`, but not maintained as a
  rotation reviewer. Advisory look-into-this work uses `ai-grok-implement
  investigate`; that is not a formal pass.

## GLM configuration

GLM is deliberately separate from the staged `models.env` commands. The model
and agent behaviour are pinned in `config/opencode/agent/*.md`; the only GLM
entry in the managed `~/.config/ai-devops/mcp.env` (copied from
`config/mcp.env.example`) is the key reference:

- `ZAI_API_KEY=op://vibe_coding/GLM z.ai API/api key`

That is a 1Password reference, not a key. Do not put the resolved value in this
repo or in Claude/Codex settings. `bin/setup-opencode-glm.sh` installs a
launcher that resolves it at exec time and exports it as `ZHIPU_API_KEY`, which
is what OpenCode's built-in `zai-coding-plan` provider reads. `ai-glm` refuses a
silently substituted model.

There is no local GLM server on Windows. Windows Claude and Codex sessions run
`ai-glm` on the Ubuntu host over the normal SSH workflow.

## Kimi Code on Windows

`ai-kimi` uses `KIMI_CODE_HOME` for Kimi's own data. That directory holds both
OAuth sign-in material and Kimi sessions, so it is credential-bearing. Keep its
normal user-only permissions. Do not point it into a repository, worktree, or
shared writable folder.

Before any Kimi review, the wrapper tests its own state folder, the effective
Kimi home, the read-only review profile, and provider availability. A restricted
task that cannot pass receives `execution-context-denied` and must send the same
request to the Full Access main task. It must not retry, change permissions, or
copy credentials.

## Grok Build

Grok has a minimum CLI version in `config/provider-cli-versions.json`
(currently 1.0.13, `version_match: minimum`). Both wrappers accept that build or
a newer build of the same major version (issue #686) and refuse anything else.

The model is locked to Grok 4.6 (owner ruling 2026-09-25; `model_pin` and
`dismiss_campaigns` in the same policy file). xAI's remote "launch campaigns"
replace the default model and beat `config.toml`, so both provider installers
mark those campaigns dismissed in `~/.grok/campaigns_state.json` and set
`models.default` and `allowed_models = ["grok-4.6*"]` in `~/.grok/config.toml`.
`~/.grok/requirements.toml` cannot hold the pin: Grok's deployment sync deletes
it. If xAI launches a new campaign, Grok refuses to start (never runs another
model) until the provider installer is rerun.

- Formal review: `ai-grok-review`. Bash and web search stay denied. Investigation
  is not added to this command.
- Isolated edits: `ai-grok-implement run`. Bash stays denied unless you pass
  `--allow-shell`.
- Look-into-this: `ai-grok-implement investigate <name> --repo <path> --prompt-file <f>`.
  This reuses the isolated copy with the shell allowed. The report is labeled
  `INVESTIGATION — ADVISORY, NOT FORMAL APPROVAL`. It is not issue #249.
  On pin 1.0.13, live Windows headless Bash currently returns cancelled for
  both this command and `run --allow-shell`. Offline tests prove the flags.

Never call `grok` directly for these jobs.

## Standalone ZCode CLI (Windows and Ubuntu)

Full dotfiles sync installs `zcode-cli` from pinned Z.ai source. Fresh Windows
setup calls the same installer. Use `zcode-cli --version` to check installation.
The standalone CLI uses its own per-user credential storage. On first use on
each machine, run `zcode-cli login zai --no-browser`, complete browser
authorization, then open `zcode-cli` and select a model.

For a manual read-only second opinion, use `zcode-cli --mode plan
--disallowed-tools "Bash Edit Write ApplyPatch" --prompt "<review request>"`.
The registered GLM reviewer continues to use OpenCode.

## ZCode desktop integration (Windows)

ZCode is the third INTERACTIVE client (a Z.AI GLM-5.3 desktop agent, winget
`ZhipuAI.ZCode`), not a reviewer and not a pipeline stage. It receives the
Claude/Codex per-client treatment on Windows only: managed skills
(`~/.zcode/skills` from `skills/zcode` + `skills/shared`), a seeded
`~/.zcode/AGENTS.md` (`ai-adopt-globals` replaces it with machine-section
preservation), MCP servers in `~/.zcode/cli/config.json` via
`bin/configure-zcode-mcps.ps1`, and the completion-check hook via
`bin/ai-install-completion-check-hook --client zcode`.

- **Doubled skills:** ZCode scans `~/.agents/skills` as well as
  `~/.zcode/skills`, and a skill found in both is listed twice; every ZCode
  subagent then refuses its bare name ("ambiguous for subagent"). Where that
  first folder holds a same-named copy of a toolkit skill, the installer hides
  the copy from ZCode with ZCode's own per-skill switch in
  `~/.zcode/cli/config.json` (`bin/configure-zcode-skill-shadows.ps1`,
  [#2795](https://github.com/popcre/ai-devops/issues/2795)). Only the copy
  under `~/.agents/skills` is switched off, and only for ZCode. No setting
  removes a skill root and no qualified name exists for a skill that is not a
  plugin skill, so hiding the second copy is the only lever. The installer
  never writes into `~/.agents/skills`: for it that root is a read-only
  compatibility scan, and where the folder exists the toolkit did not make it
  (on edge-dev it is a hand-made link to `~/.codex/skills`). Two accepted
  limits, 2026-11-24: the switch is a vendor feature read from ZCode's own
  code, not a published promise, so a future ZCode may ignore it (subagents
  would then refuse bare names again; the install stage is a warning and the
  install completes); and a retired toolkit skill that someone keeps under the
  same name in `~/.agents/skills` stays switched off for ZCode after the
  toolkit retires it, which was judged rare enough to leave as it is.
- **Reading ZCode's own code:** its program file (`resources/glm/zcode.cjs`)
  is about 16 MB with one line of about 2 MB. `grep -o -E ".{2600}<text>"`
  over it ran past two minutes on 2026-11-24; a short Node script that reads
  the file and prints a window around each match answered at once.

- **Headless driving:** `ai-zcode ask "<prompt>"` — the governed wrapper
  (`bin/ai-zcode`). Never call the zcode.cjs bundle directly: without the
  provider-env assembly every headless run dies before the model call, and
  `--prompt` defaults to yolo mode. Health: `ai-zcode doctor [--live]`.
- **No ZCode reviewer, ever** (owner ruling 2026-09-17: GLM never reviews
  GLM-orchestrated work; ZCode's engine is GLM-5.3). GLM review capacity for
  Claude/Codex-orchestrated work stays with the `glm` OpenCode wrapper.
- **Traps:** the MCP schema is strict (one unknown key silently drops a
  server; `command` is a string, absolute paths only, no `${...}` expansion);
  config-file hooks never run unless `hooks.enabled: true`; the CLI's
  `--help` advertises flags its own parser rejects (`--max-turns`,
  `--settings`, `--allowed-tools` on 0.16.5) — the wrapper pins what is
  proven; two version numbers exist (desktop app + CLI core) and it
  self-updates, so nothing is pinned. Qualification facts:
  `tests/verification/zcode-windows-2026-09-17/README.md`.
- **Login can go invalid while the credentials file still exists,** failing
  every unattended run with `project_token_login_failed`. Only
  `ai-zcode doctor --live` proves login; the repair is `zcode login zai
  --no-browser` plus browser authorization
  ([diagnosis and repair proof](../tests/verification/zcode-windows-2026-11-04/README.md)).
- **Transcripts:** ZCode keeps sessions in SQLite (`~/.zcode/cli/db/`) +
  rollout JSONL; mine a local copy by SQL with the
  `zcode-transcript-backup` skill (routine session exports go to Dropbox via
  `ai-transcript-upload`, and on `hetz` the owner ruled 2026-10-29 that all
  transcripts go to Dropbox instead — see
  [skills/shared/transcript-to-dropbox](../skills/shared/transcript-to-dropbox/SKILL.md)).

## MiMo (Windows)

MiMo is the fourth INTERACTIVE client (Xiaomi MiMo Desktop / MiMoCode),
not a reviewer and not a pipeline stage. It receives the Claude/Codex
per-client treatment on Windows only: managed skills
(`~/.config/mimocode/skills/` from `skills/mimo` + `skills/shared`), a seeded
`~/.config/mimocode/AGENTS.md` (`ai-adopt-globals` replaces it with machine-section
preservation), MCP servers in `~/.config/mimocode/mimocode.jsonc` via
`bin/configure-mimocode-mcps.ps1`, and no completion-check hook (MiMoCode has
no config-file hook surface).

- **Headless driving:** `ai-mimo ask "<prompt>"` — the governed wrapper
  (`bin/ai-mimo`). Never launch `Xiaomi MiMo AI.exe` (the Desktop GUI) as a
  headless fallback. Never pass `--yolo` / `--dangerously-skip-permissions`
  from caller input. Health: `ai-mimo doctor [--live]`.
- **No MiMo reviewer.** Interactive client only (ZCode pattern).
- **A doubled skill does not affect MiMo.** MiMo reads `~/.agents/skills` as
  well as its own skills folder, but it keeps one entry per skill name and its
  skill tool looks a skill up by that name, so a second copy changes nothing.
  Read from its own runtime on 2026-11-24, so the question stays closed:
  [#2827](https://github.com/popcre/ai-devops/issues/2827).
- **Reading MiMo's own code:** its runtime ships as a `seed-runtime*.zip` in
  its install folder (under `resources/runtime-res/seed`). Copy the archive
  into an empty scratch folder, unpack and search it there, and run nothing
  from it; the skill code sits in its `main/node-*.mjs` bundle
  (`src/skill/index.ts`).
- **Traps:** MCP `command` is an **array** of argv strings and the timeout key
  is `timeout` (ms), not ZCode's string command / `timeoutMs`; the atomic JSON
  writer does not preserve `//` comments in `mimocode.jsonc`; skills write root
  is `~/.config/mimocode/skills/` only (never `~/.agents/skills`). Qualification
  facts: `tests/verification/mimo-windows-2026-09-23/README.md`.
- **Transcripts:** MiMoCode keeps sessions in SQLite
  (`~/.local/share/mimocode/mimocode.db`); mine a local copy by SQL with the
  `mimo-transcript-backup` skill (the private Git transcript repo is frozen;
  daily MiMo uploads stopped 2026-11-24).

## Google Antigravity (Windows)

Google Antigravity (`agy`) is an interactive client on Windows receiving full
managed parity: managed skills (`~/.gemini/config/skills/` from `skills/shared`
plus optional `skills/antigravity`), a seeded `~/.gemini/config/AGENTS.md`
(`ai-adopt-globals` replaces it with machine-section preservation), MCP servers
in `~/.gemini/config/mcp_config.json` via `bin/configure-antigravity-mcps.ps1`,
and a Stop completion-check hook in `~/.gemini/config/hooks.json` via
`ai-install-completion-check-hook --client antigravity`.

- **Headless driving:** `ai-agy ask "<prompt>"` — the governed wrapper
  (`bin/ai-agy`). Defaults to `--mode plan` (read-only) with a wall-clock
  ceiling (`AI_AGY_ASK_TIMEOUT`, default 900s). Refuses `--yolo`,
  `--dangerously-skip-permissions`, and `--never-ask`. Health:
  `ai-agy doctor [--live]`.
- **Second opinions and GitHub reviews:** `ai-antigravity` (thin entry to
  `bin/ai-second-opinion antigravity`, skill `ask-antigravity`) and the
  `antigravity` slot in `bin/ai-review-simple` (`ROTATION`) drive `agy` with
  Gemini (`gemini-4-neon-medium` by default; override `AI_ANTIGRAVITY_MODEL`)
  in a read-only private repository copy. On hosts where `agy` is absent or not
  signed in, calls exit 3 (unavailable) and CI review falls through cleanly.

## Important: the exact flags may differ on your machine

The Claude/Codex CLIs evolve. The installed configuration is validated against
the safety contract before use; do not remove an explicit sandbox, allowed
reasoning level, Claude model pin, or Claude tool restriction.

To find the right flags:

```bash
claude --help
codex --help
```

Then update the `*_CMD` variables to whatever actually works, e.g. swapping the
model id or the reasoning flag. The scripts always read the real file at
`/etc/ai-devops/models.env`, so your edits take effect immediately.

## How the scripts use these

- `ai-run-task start "task"` creates an immutable run; `ai-run-task run <dir>`
  executes all seven stages and `resume` verifies every prior artifact first.
- `ai-model-call <stage> <prompt> <out>` runs one atomic stage without shell
  evaluation.
- `ai-review <registered-provider> <mode>` is the supported approval front door.
  The registry decides the pool. Claude is `absent` and is refused.
- `ai-codex-review <mode>` uses `CODEX_CMD` for read-only reviews and refuses
  configuration that does not explicitly retain `--sandbox read-only` plus
  `model_reasoning_effort=low` or `medium`.

Live capability probes on 2026-08-21 proved `claude-opus-5` and
`gpt-5.6-sol`. The rejected generic `gpt-5.6` identifier is not used.
