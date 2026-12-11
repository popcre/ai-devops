---
summary: Reviewer cache cost comparisons for Muse, DeepSeek and Hy4, November 2026.
kind: proof
status: done
read-when: Checking measured reviewer cache savings before changing cache defaults
---

# Reviewer cache and cost comparison findings (#2619)

Source: moved from [`plan_reviewer-quality-cost.md`](../../plan_reviewer-quality-cost.md) ("6. Key findings") on 2026-12-11.

The [previous cache comparison](../../plan_deepseek-harness-openrouter.md#L78) used six trials per setting. Muse OpenRouter cost $0.028986 → $0.020753 with 6/6 usable in each. Muse direct had incomplete estimates. DeepSeek cost $0.119102 → $0.100936 with 5/6 → 4/6 usable. That difference does not establish causation. Hy4 cost $0.219216 → $0.268168 with 0/6 usable in each at 150 seconds. Its later normal-deadline Windows reviews passed. Named-session savings were measured separately. Never combine them with cache savings.

[OpenRouter's caching guide](https://openrouter.ai/blog/tutorials/prompt-caching-sticky-routing/) describes cache charges, expiry, and session affinity. Cache counters establish reuse. Provider charges, including retries and failures, establish cost. A stable affinity ID can change endpoint selection, so log the actual endpoint and isolate affinity from provider cache controls.

The confirmation used 24 exact-head pairs in six sequences across two runs on edge-dev3. Both settings used Meta on OpenRouter and scoped affinity. The explicit key reduced billed cost per usable review by 40.0%, with a whole-sequence paired 95% interval of 28.3% to 48.0%. All 216 provider requests reconciled. Both settings identified and cited the 12 seeded or late defects. Some secondary observations differed, including a conditional warning without a demonstrated failure in one cached report. Keep caching opt-in.
