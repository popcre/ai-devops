---
summary: DeepSeek reviewer rejected candidates: cache, high reasoning and direct API, 2026-11-23.
kind: proof
status: done
read-when: Checking why DeepSeek caching, high reasoning or the direct API were rejected
---

# DeepSeek reviewer optimization: rejected candidates (2026-11-23)

Source: moved from [`docs/decisions/2026-11-23-deepseek-reviewer-optimization.md`](../decisions/2026-11-23-deepseek-reviewer-optimization.md) ("Rejected Candidates (Do Not Redo Without New Evidence)") on 2026-12-11.

Evaluated across 42 matched live reviews plus multi-turn recall checks on 2026-11-23:

- **Enabling `AI_REVIEW_CACHE=1` by default for DeepSeek (rejected):**
  Wave 2 (6 pairs, `title_off`): `dsh`/`pi-ai` already sends a fresh per-session `x-session-id`, achieving 91% within-review cache hits (`1,510,272 / 1,659,676` tokens) and costing `$0.031948` total vs `$0.052028` for shared-affinity `x-session-id` (both `6/6` usable). Shared affinity can also perturb endpoint selection and hurt usable rate in multi-host trials. Keep `AI_REVIEW_CACHE` opt-in.

- **Raising DeepSeek reasoning effort to `high` by default (rejected):**
  Wave 3 (6 pairs, `title_off`): `reasoning: high` took `400.4s` vs `102.9s` baseline (3.9x slower), cost `$0.122640` vs `$0.049372` (2.5x costlier), caught zero additional defects, and still false-flagged `REVISE` on `clean-retry`.

- **Switching default review/second-opinion route from OpenRouter to Direct DeepSeek API (`api.deepseek.com/anthropic`) (rejected):**
  Wave 3 (6 pairs, `title_off`): Direct API achieved `5/6` usable (timed out at `413.4s` on `real-711d33da`) vs `6/6` on `deepseek-openrouter` (`30/30` usable across Waves 1–3), ran 5.7x slower (`582.3s` vs `102.9s`), and cost `$0.021649` off-peak / `$0.043298` peak vs `$0.009883` on OpenRouter across the 5 completed small cases (plus `$0.001052` off-peak / `$0.002104` peak vs `$0.000521` on the 3-turn recall test).
