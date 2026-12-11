---
summary: DeepSeek reviewer and second-opinion optimization decisions from 42 live matched-pair trials (PR #2780).
kind: decision
status: current
read-when: Changing DeepSeek reviewer routes, caching, reasoning effort, context limits, or ask-deepseek defaults
---

# DeepSeek Reviewer & Second-Opinion Optimization (2026-11-23)

## Decision

Keep the current DeepSeek OpenRouter route (`deepseek-openrouter`), default reasoning effort, and opt-in-only cache flag (`AI_REVIEW_CACHE` off by default), while shipping the four safe fixes landed in [PR #2780](https://github.com/popcre/ai-devops/pull/2780) ([commit `5817f83d`](https://github.com/popcre/ai-devops/commit/5817f83d97f79a153bffd1d3bb4ba2daf9cfd77e)):

1. **Disable `session-title-llm` in DeepSeek Harness (`dsh`) headless config.**
   In [tools/reviewer_routes.py](https://github.com/popcre/ai-devops/blob/5817f83d97f79a153bffd1d3bb4ba2daf9cfd77e/tools/reviewer_routes.py), `harness_patch_yaml` now adds `session-title-llm` with `disabled: true`.
   In live matched-pair testing (Wave 1, 6 pairs), `dsh@0.2.2-rc.1` under `--profile headless` otherwise fired an extra non-DeepSeek LLM call per review. Disabling it cut OpenRouter requests from 52 to 34 (matching the exact 34 `dsh` steps) and lowered total spend from `$0.027607` to `$0.017313` (37.3% cost reduction), with `6/6` usable reviews in both arms and 100% seeded defect recall (`defect-early`, `defect-security`, `defect-late`, `real-711d33da`).

2. **Record `deepseek-harness` usage and cache-read receipts.**
   Added `status` `step_start`/`step_end` parsing for `engine == 'deepseek-harness'` in [tools/reviewer_usage.py](https://github.com/popcre/ai-devops/blob/5817f83d97f79a153bffd1d3bb4ba2daf9cfd77e/tools/reviewer_usage.py) and `harness_cache_receipts` wiring in [bin/ai-review-simple](https://github.com/popcre/ai-devops/blob/5817f83d97f79a153bffd1d3bb4ba2daf9cfd77e/bin/ai-review-simple), keeping missing counters distinct from zero.

3. **Align DeepSeek model context and output limits with live model capacity.**
   Live `https://api.deepseek.com/models` reports `context_window: 1048576` and `max_output_tokens: 393216` for both `deepseek-flash` and `deepseek-v4-pro`. Updated [bin/ai-review-simple](https://github.com/popcre/ai-devops/blob/5817f83d97f79a153bffd1d3bb4ba2daf9cfd77e/bin/ai-review-simple) (`PROVIDERS["deepseek"]`) and [config/opencode-deepseek/opencode.json](https://github.com/popcre/ai-devops/blob/5817f83d97f79a153bffd1d3bb4ba2daf9cfd77e/config/opencode-deepseek/opencode.json) to `1048576` context / `65536` output.

4. **Make default `ask-deepseek` invocation use DeepSeek Harness cleanly.**
   Updated [skills/shared/ask-deepseek/SKILL.md](https://github.com/popcre/ai-devops/blob/5817f83d97f79a153bffd1d3bb4ba2daf9cfd77e/skills/shared/ask-deepseek/SKILL.md) to omit `--repo-tools` from the default `ai-deepseek-agent send` example and document default Harness behavior. Note: `bin/ai-deepseek` (OpenCode implementer) already gets ~99% DeepSeek automatic prefix cache hits across steps and across fresh-process `ask` turns without changes.

## Rejected Candidates (Do Not Redo Without New Evidence)

Moved to [the bake-off record](../bake-offs/2026-11-23-deepseek-reviewer-rejected-candidates.md): the three rejected DeepSeek candidates (default cache, high reasoning, direct API) and their matched-pair numbers.

## Rollout

The decision is live on every host that runs the reviewer. `edge-dev` (Windows)
was installed at `5817f83d` and checked on 2026-11-23 by the session that wrote
the pull request. `hetz` and `edge-dev3` (Ubuntu) were advanced by the protected
updater to `21369419`, which contains it. On 2026-11-23 each installed host
passed the same live checks on a seeded SQL injection: `ai-review-simple --route
deepseek-openrouter` returned REJECT, OpenRouter's analytics showed one request
per finished step and only `deepseek/deepseek-v4.1-flash-*`, `ai-deepseek-agent
send` then `reply` recalled its token and the bug, and `ai-deepseek doctor --live`
printed `PASS live turn`. The measurements are in
[#2783](https://github.com/popcre/ai-devops/pull/2783), which retired the
rollout handoff.
