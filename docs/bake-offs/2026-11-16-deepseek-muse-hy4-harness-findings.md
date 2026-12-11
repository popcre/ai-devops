---
summary: DeepSeek Harness, Muse and Hy4 route comparison findings, 2026.
kind: proof
status: done
read-when: Comparing DeepSeek Harness, Muse and Hy4 review routes
---

# DeepSeek, Muse and Hy4 harness comparison findings

Source: moved from [`plan_deepseek-harness-openrouter.md`](../../plan_deepseek-harness-openrouter.md) ("6. Findings") on 2026-12-11.

- [Ubuntu and edge-dev results](https://github.com/popcre/ai-devops/issues/2531#issuecomment-6927912521) prove read-only native launches, two fresh-process resumes, and speed and quality comparisons. DeepSeek Harness was faster with a common upstream, with extra false findings. Hy4 caught all 27 seeded defect instances across five runs with zero false findings. Its median on the eight-defect patch was 88.9 seconds, and it has yet to be scored on real TypeScript PRs.
- [Regular-workflow test](https://github.com/popcre/ai-devops/actions/runs/43948851731) ran native DeepSeek and native Muse live against a disposable TypeScript PR and [published both verdicts](https://github.com/popcre/ai-devops/pull/2538#issuecomment-6928212224). The tested Muse runtime there was Muse Code, so that run does not qualify either selected OpenCode Muse route.
- [OpenCode connection smoke test](https://github.com/popcre/ai-devops/issues/2531#issuecomment-6927103076) passed for a custom OpenAI-compatible OpenRouter connection across all three tested models. The built-in OpenRouter connection failed for Muse and DeepSeek at the tested OpenCode version.
- [Muse cache benchmark](https://github.com/popcre/ai-devops/issues/2531#issuecomment-6928592964) measured roughly 9% model-request cost reduction and no overall speedup with a stable prefix and cache key across changing TypeScript PRs. Use these results as Phase C baseline. Keep caching outside initial route activation so cache behavior cannot confound delivery proof.
- The same benchmark scales to roughly $0.06 saved per 1,000 sampled reviews, not a forecast of whole-workflow spend. Output length varied and some verdicts were invalid; measure cost per usable completed review, including retries, before claiming business savings. A high cache-hit percentage is not a total-cost saving percentage.
- The [harness comparison](https://github.com/popcre/ai-devops/issues/2531#issuecomment-6927912521) observed roughly 24,000 first-request input tokens for native Muse versus 9,000 in OpenCode. Effort and harness overhead were not controlled, so this is a reason to investigate lean inputs, not evidence of a 62.5% saving for the selected implementation. The [later re-check](https://github.com/popcre/ai-devops/issues/2551#issuecomment-6955989936) proves continuity after restart/idle and cache reads across heads; it does not supply paired growing-thread billing or long-retention acceptance.
- [DeepSeek Harness headless execution and resume](https://github.com/deepseek-ai/deepseek-harness/blob/master/docs/cli-help.md) and [custom provider setup](https://github.com/deepseek-ai/deepseek-harness/blob/master/docs/user/guide/providers.md) cover the native candidate. The reviewer credential's tests observed OpenRouter routing guardrails. Preserve them.
