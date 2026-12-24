> Researched on 2026-12-22 by reading each provider's own public pricing and documentation pages on the web (no account, no API call, nothing measured); copied here unchanged below this line for the fact bake-off (D64, proposed), whose price table is `backend/app/facts_model/prices.json`.

> **Added 2026-12-23 (D75).** Two of these models can be asked through the server's own Google Cloud project, with no key. Prices per 1M tokens, input / output, standard tier, global endpoint, read on Google Cloud's [pricing page](https://cloud.google.com/vertex-ai/generative-ai/pricing): Gemini 3.1 Flash-Lite $0.25 / $1.50 and Gemini 3.5 Flash-Lite $0.30 / $2.50, the same as with a key (rows below). A regional endpoint costs 10% more ($0.275 / $1.65 and $0.33 / $2.75) and is not used. Thinking is billed as output. Google says it bills only requests that answer 200. The page was read through a tool that may serve a stored copy (one was from 2026-10-27), so read it again before turning this on. One menu of the size assumed below costs $0.011 on 3.1 and $0.0174 on 3.5, so $7 buys about 630 or 400 menus. Not confirmed: a free allowance (none is assumed), when 3.1 is withdrawn on this route, and the price of Gemma there, so Gemma has no entry and cannot be asked this way.

> **Added 2026-12-23 (D81).** Claude Haiku 5.5 can be asked the same way, also with no key: $0.10 / $0.50 on the global endpoint, the same as with a key, and $0.50 / $2.50 for the whole request from a prompt of 100,000 tokens on ([partner models' pricing page](https://cloud.google.com/model-garden/partner-models/pricing), read through the same kind of tool). A multi-region endpoint costs 10% more and is not used. One menu of the size assumed below costs $0.0038. With the server's real batches, which send the instructions again each time, #871 estimates $0.0115 for a new menu of 60 dishes, so $7 buys about 600. Google's $300 trial credit [does not pay for partner models](https://docs.cloud.google.com/free/docs/free-cloud-features). No model is chosen.

> **Added 2026-12-24 (D94).** Google and Anthropic list the same prices for instructions the provider keeps for Claude Haiku 5.5: $0.125 per 1M tokens to keep them five minutes, $0.01 to read them. It is written and off. By estimate a menu of 60 dishes then costs about 1.1 cents with 10 dishes in a request, against 1.15 to 1.26 today with 25.

# Fact extractor: what the cheapest workable model route costs

Researched 2026-12-22. Every price below was read on the provider's own page unless it is marked third-party or estimate.

Workload assumed (the owner's estimate): one request per menu, 8,000 input tokens and 6,000 output tokens, about 60 dishes, JSON per dish.

Arithmetic used everywhere: `$ per menu = 0.008 x input price + 0.006 x output price` (prices per 1M tokens). `$ per 1,000 menus = 1,000 x that`.

Two warnings about the estimate itself:

- Token counts differ by model. Anthropic says Haiku 5.5's tokenizer counts about 30% more tokens than Haiku 4.5 for the same text. Hebrew makes this worse. The bake-off must record billed tokens per model, not only the price list.
- The cheap models think by default (Haiku 5.5: adaptive thinking, default effort `medium`; GPT-6 Luna: reasoning default `medium`; Gemini bills "response and reasoning" as output). Thinking tokens are billed as output. Set effort to the lowest level that keeps quality, or the 6,000 output tokens will grow.

## Short answers

### 1. "What about Gemma?"

- Current family: Gemma 4 (released 2026-04-02), sizes E2B, E4B, 26B A4B (mixture of experts) and 31B; a 12B was added 2026-06-03 (date from Wikipedia). Licence: Apache 2.0. No Gemma 5 found.
- (a) Hosted by Google: the Gemini API serves `gemma-4-31b-it` and `gemma-4-26b-a4b-it`. It is free only. The pricing page says paid tier "Not available" and free-tier data is used to improve Google's products. Forum users report caps of 30 requests a minute, 16K tokens a minute and 14.4K requests a day since July 2026, and long runs of 500 errors (June to September 2026). Cost: $0 per menu, but unreliable. Vertex AI also serves it (`gemma-4-26b-a4b-it-maas`, experimental, structured output supported); I could not read its price.
- A better hosted Gemma: Cloudflare Workers AI serves Gemma 4 26B A4B at $0.10 / $0.30 per 1M tokens, with 10,000 free "neurons" a day. That is about $0.0026 per menu, and about 42 menus a day free.
- (b) Cloud Run with a GPU: no GPU in me-west1. Nearest are europe-west1 and europe-west4 (NVIDIA L4, 24 GB). It scales to zero, needs at least 4 vCPU and 16 GiB, and costs about $1.05 an hour while up (arithmetic below). Google says the instance starts in about 5 seconds, but the model load is extra and a GPU instance may stay up (billed) for up to 10 minutes after the last request. My estimate: $0.06 to $0.27 per menu. That is 15 to 70 times the API price.
- (c) On our 1 vCPU / 2 GiB instance: not realistic. Google's own table puts the smallest model (E2B, 4-bit) at 2.9 GB. A third-party estimate gives E4B 2 to 5 tokens a second on a whole laptop CPU; on one vCPU a 6,000-token answer would take about an hour. Estimated $0.08 or more per menu, slower and dearer than an API.
- Hebrew and JSON: Google claims "35+ languages out of the box, 140+ pre-trained" and names none; Hebrew is not listed. No Hebrew score for Gemma 4 was found. On the Arena non-English board Gemma 4 26B A4B (1,424) is level with Gemini 3.1 Flash-Lite Preview (1,425) and DeepSeek V4 Flash (1,423). Google's launch post claims "structured JSON output", but the Gemini API's Gemma page does not list it, and Cloudflare's JSON-mode list does not include Gemma 4. Strict JSON from Gemma must be measured, not assumed.

### 2. "Are there free ones?"

- Yes, but none is both dependable and private. For 30 to 1,000 menus a month (1 to 33 a day) several would carry the load on paper.
- Google Gemini API free tier: the pricing page marks Helium, 4 Hydrogen, 3.8 Flash, 3.6 Flash, 3.5 Flash-Lite, 3.1 Flash-Lite and Gemma 4 "Free of charge". Google no longer publishes the limits; they are shown only inside AI Studio. Free-tier prompts ARE used to improve Google's products and human reviewers may read them. Apps offered to users in the EEA, UK or Switzerland must use the paid tier. The terms do not forbid production use.
- Cloudflare Workers AI: 10,000 neurons a day free; about 42 menus a day on Gemma 4 26B A4B. Marked "zero data retention".
- Mistral free ("Experiment") plan: 1 request a second, 500,000 tokens a minute, 1 billion tokens a month. That is far more than needed. But requests "may be used to train Mistral's models", and Mistral says to upgrade for production.
- OpenRouter free models: 50 requests a day; 1,000 a day once $10 of credits has been bought. OpenRouter itself says free models are "usually not suitable for production".
- Groq free plan: 100 requests a day, 8K tokens a minute, 200K tokens a day per model. One menu (14K tokens) does not fit in a minute, so it must be split. About 14 menus a day at most. Groq does not train on inputs.
- Cerebras: no permanent free tier any more ($5 trial credit, 30 days). GitHub Models: retired on 2026-07-30.

### 3. "Maybe DeepSeek?"

- Models: `deepseek-flash` (V4.1 Flash) and `deepseek-v4-pro`. Flash costs $0.30 in / $1.20 out at peak and $0.15 / $0.60 off-peak; cache hit $0.006 peak, $0.003 off-peak. Peak is 01:00 to 04:00 and 06:00 to 10:00 UTC on weekdays.
- Per menu: $0.0096 at peak, $0.0048 off-peak. It is not the cheapest: Claude Haiku 5.5 and GPT-6 Luna cost $0.0038 at any hour.
- JSON output: supported (pricing page). Hebrew: no evidence found beyond the Arena non-English score above, which has no Hebrew row.
- Data: the privacy policy says data is collected, processed and stored in the People's Republic of China, and is used to train models (an opt-out right is listed, no setting is described). The API terms are under Chinese law, "as is", no uptime promise.
- Limits: 2,500 concurrent requests for flash. Under load a request can wait up to 10 minutes before the server closes it.
- The same model is resold by Mistral at $0.30 / $1.20 (listed on Mistral's price page), which is an EU-hosted way to try it.

### 4. Do her Claude and Gemini subscriptions include API use?

- Claude Pro: no. Anthropic's help page says Free, Pro and Enterprise plans are not eligible.
- Claude Max: yes, $100 of API credit a month (Ultra: $200). It works with an API key from a linked Console organisation, so a backend can use it. It does not roll over. $100 is about 26,000 menus on Haiku 5.5. Which plan she has is not known to me.
- Google AI Pro: $10 a month in Google Cloud credits (Ultra: $100), from Google's January 2026 post. Usable for the Gemini API, Vertex AI and Cloud Run. A November 2026 post says the credit is claimed in AI Studio, each month's credit is valid for 12 months, and a $5 prepaid balance is needed to draw it down.
- So a Google AI Pro subscription alone could pay the whole planned $10 cap, and a Claude Max subscription would cover Haiku many times over.
- The subscriptions' own chat quotas cannot be called from a backend.

### 5. First-party prices (per 1M tokens)

| Model | Input | Output | Batch | Cached input | Status of my earlier number |
|---|---|---|---|---|---|
| Gemini Helium | $1.50 | $7.50 | $0.75 / $3.75 | $0.075 | Confirmed |
| Gemini 3.5 Flash-Lite (newest Lite) | $0.30 | $2.50 | $0.15 / $1.25 | $0.03 | New |
| Gemini 3.1 Flash-Lite | $0.25 | $1.50 | $0.125 / $0.75 | $0.025 | Confirmed. Shuts down 2027-05-07 |
| Gemini 2.5 Flash-Lite | $0.10 | $0.40 | $0.05 / $0.20 | $0.01 | Confirmed, and confirmed closed: "limiting access to the 2.5 models to users who have actively used them" |
| Claude Haiku 5.5 | $0.10 | $0.50 | $0.05 / $0.25 | $0.01 read; write $0.125 (5 min), $0.20 (1 h) | Confirmed, for prompts up to 100,000 tokens |
| GPT-6 Luna | $0.10 | $0.50 | $0.05 / $0.25 (batch and flex) | $0.01 | Confirmed. It is OpenAI's cheapest text model |
| Mistral Small 4 | $0.15 | $0.60 | not listed | not listed | New |
| Mistral 5 Nano (preview, 2026-12-17) | $0.105 | $0.30 | not listed | $0.0125 | New |
| DeepSeek flash | $0.30 peak, $0.15 off-peak | $1.20 peak, $0.60 off-peak | none listed | $0.006 peak, $0.003 off-peak | Confirmed |

Cheapest Gemini Lite open to a new account today: 3.1 Flash-Lite. Also note Gemini 3.8 Flash is $0.75 / $3.75 only until 2026-12-31 and doubles on 2027-01-01.

Prompt caching saves almost nothing here: only the fixed instructions and schema repeat, and the cache lives minutes. Batch (half price) is the discount that matters, if facts may arrive later.

## Comparison table

Menus per day free assumes one request per menu.

| Route | $ per 1M in / out | Est. $ per menu | $ per 1,000 menus | Free menus per day | Main caveat | Source |
|---|---|---|---|---|---|---|
| Claude Haiku 5.5 | 0.10 / 0.50 | 0.0038 | 3.80 | 0 (Max plan: $100 credit a month) | Thinking on by default | [pricing](https://platform.claude.com/docs/en/about-claude/pricing) |
| Claude Haiku 5.5, Batch | 0.05 / 0.25 | 0.0019 | 1.90 | 0 | Answer is not immediate | same |
| GPT-6 Luna | 0.10 / 0.50 | 0.0038 | 3.80 | 0 (no free tier) | Reasoning on by default | [pricing](https://developers.openai.com/api/docs/pricing.md) |
| GPT-6 Luna, Batch or Flex | 0.05 / 0.25 | 0.0019 | 1.90 | 0 | Slower | same |
| Gemma 4 26B A4B on Cloudflare Workers AI | 0.10 / 0.30 | 0.0026 | 2.60 | about 42 (10,000 neurons / 236 per menu) | Not on Cloudflare's JSON-mode list; Hebrew unmeasured | [pricing](https://developers.cloudflare.com/workers-ai/platform/pricing/index.md) |
| Mistral 5 Nano (preview) | 0.105 / 0.30 | 0.0026 | 2.64 | free plan, see below | Five days old; Hebrew and JSON unknown | [pricing](https://docs.mistral.ai/inference/pricing.md) |
| Mistral Small 4 | 0.15 / 0.60 | 0.0048 | 4.80 | about 2,300 on the free plan (1B tokens a month / 14K) | Free plan trains on data; "upgrade for production" | same |
| DeepSeek flash, off-peak | 0.15 / 0.60 | 0.0048 | 4.80 | 0 | Data stored in China; trains on data | [pricing](https://api-docs.deepseek.com/quick_start/pricing) |
| DeepSeek flash, peak | 0.30 / 1.20 | 0.0096 | 9.60 | 0 | same | same |
| Gemini 2.5 Flash-Lite | 0.10 / 0.40 | 0.0032 | 3.20 | n/a | Closed to new users | [pricing](https://aistudio.google.com/docs/pricing) |
| Gemini 3.1 Flash-Lite | 0.25 / 1.50 | 0.011 | 11.00 (batch 5.50) | not published (third-party: 20 to 1,500) | Over the $10 cap at 1,000 menus unless batched; retires 2027-05-07 | same |
| Gemini 3.5 Flash-Lite | 0.30 / 2.50 | 0.0174 | 17.40 (batch 8.70) | not published | Output price is high | same |
| Gemini Helium | 1.50 / 7.50 | 0.057 | 57.00 (batch 28.50) | not published | $10 buys only about 175 menus | same |
| Gemma 4 on the Gemini API | free only | 0 | 0 | on paper about 1,400 (16K tokens a minute, forum figure) | 500 errors; data used by Google; no paid tier | [pricing](https://aistudio.google.com/docs/pricing), [forum](https://discuss.ai.google.dev/t/gemma-token-limits-change/174816) |
| Groq free plan (gpt-oss-120b, qwen3.8-27b) | free | 0 | 0 | about 14 (200K tokens a day) | 8K tokens a minute: a menu must be split | [limits](https://console.groq.com/docs/rate-limits) |
| OpenRouter free models | free | 0 | 0 | 50, or 1,000 after a one-time $10 credit purchase | "Usually not suitable for production" | [FAQ](https://openrouter.ai/docs/faq) |
| Gemma 4 self-hosted, Cloud Run + L4 GPU (europe-west1/4) | about $1.05 an hour | 0.06 to 0.27 (estimate) | 60 to 270 (estimate) | 0 | Not in me-west1; speed assumed | [GPU docs](https://docs.cloud.google.com/run/docs/configuring/services/gpu), [pricing](https://cloud.google.com/run/pricing) |
| Gemma 4 E2B/E4B on our CPU instance | about $0.08 to $0.09 an hour | 0.08 or more (estimate) | 80 or more (estimate) | 0 | Does not fit 2 GiB; about an hour per menu | [Gemma sizes](https://ai.google.dev/gemma/docs/core) |

Estimate arithmetic:

- Cloudflare free allowance: 8,000 x 9,091 / 1M = 73 neurons in; 6,000 x 27,273 / 1M = 164 neurons out; 236 per menu; 10,000 / 236 = 42 menus a day.
- Cloud Run GPU per hour: L4 without zonal redundancy $0.0001867 a second, plus 4 vCPU x $0.000018, plus 16 GiB x $0.000002 = $0.0002907 a second = $1.05 an hour.
- Cloud Run GPU per menu: I ASSUMED 30 output tokens a second (not measured anywhere I read). 6,000 / 30 = 200 seconds = $0.06 when menus run back to back. A lone menu adds model load (assumed 1 to 2 minutes) and up to 10 idle minutes: about 900 seconds = $0.27.
- CPU: 1 vCPU x $0.000018 + 4 GiB x $0.000002 = $0.000026 a second. I ASSUMED 2 tokens a second on one vCPU; 6,000 / 2 = 3,000 seconds = $0.08, before reading the 8,000-token prompt.
- What $10 buys: Haiku 5.5 or Luna 2,630 menus (5,260 batched); DeepSeek off-peak 2,080; 3.1 Flash-Lite 909; 3.5 Flash-Lite 574; Helium 175.

## Recommended bake-off candidates

1. **Claude Haiku 5.5.** Lowest paid price, schema-guaranteed JSON, half price in batch, and free if she holds a Max plan.
2. **GPT-6 Luna.** Same price, structured outputs supported. Its predecessor (GPT-5.6 Luna) scored 98% on a 200-message Hebrew extraction test (one blogger, one run).
3. **Gemini 3.1 Flash-Lite, and 3.5 Flash-Lite beside it.** Same Google bill as Cloud Run, free tier for the bake-off itself, and the Google AI Pro credit may pay for it. 3.1 retires in May 2027, so its successor must be measured too.
4. **Gemma 4 26B A4B on Cloudflare Workers AI.** The answer to "what about Gemma": free up to about 42 menus a day, open weights, so it could be self-hosted one day. Its JSON discipline and Hebrew are the open questions.

Optional: Gemini Helium as a quality ceiling only (15 times the cheapest price). DeepSeek flash has no price advantage over Haiku or Luna and stores data in China, so I would leave it out.

**Cheapest single route if quality were equal:** Gemma 4 26B A4B on Cloudflare's free daily allowance. It costs $0 up to about 42 menus a day (about 1,260 a month, the whole planned volume) and $2.60 per 1,000 after. **Cheapest paid route with guaranteed JSON:** Claude Haiku 5.5 or GPT-6 Luna in batch, $1.90 per 1,000 menus (a tie).

## Not verified

- Gemini API free-tier limits per model. Google's rate-limits page gives none and says to look in AI Studio. Third-party blogs say 5 requests a minute for 3.8 Flash, 15 for Flash-Lite, and 20 to 1,500 requests a day. Check the real numbers in her AI Studio account.
- Gemma's Gemini API limits (30 RPM, 16K TPM, 14.4K RPD) and its error rates: forum posts only, last dated September 2026.
- Whether a Google Cloud project with billing switched on keeps any free Gemini quota. The terms say a billed project is a "Paid Service"; I did not read how free quota is treated there.
- Vertex AI price for Gemma 4 MaaS: the page was cut off before the price.
- Whether Cloudflare's free 10,000 neurons simply stop, or bill, when exceeded on a free account. And whether Gemma 4 there obeys a JSON schema.
- Speed of Gemma 4 on an L4 GPU and on one vCPU: assumed, not read. Model load time on Cloud Run GPU: not published.
- Google AI Pro credit amount ($10) is from January 2026; the November 2026 post shows amounts only in an image.
- Which Claude plan and which Google plan the owner actually holds.
- Hebrew quality of every candidate. No first-party Hebrew figure exists for any of them. The Hebrew LLM leaderboard I opened is undated and lists only older models (Gemini 2.5 Flash-Lite 0.82, GPT-5-Mini 0.81, Gemma 3 27B 0.79, DeepSeek R1 0.73, average without translation).
- Mistral's batch discount and whether Mistral's paid tier trains on data: not on the pages I opened.
- OpenAI's "free tokens for data sharing" offer: the help page failed to load.
- The Helium release date (2026-12-18) comes from the project memory, not from a page I opened.
- Which free models OpenRouter lists today, and their output limits.

## Sources (all opened 2026-12-22)

First-party:

- https://aistudio.google.com/docs/pricing (Gemini API pricing; ai.google.dev redirects here)
- https://ai.google.dev/gemini-api/docs/rate-limits
- https://ai.google.dev/gemini-api/docs/deprecations
- https://ai.google.dev/gemini-api/terms (effective 2026-03-23)
- https://ai.google.dev/gemini-api/docs/google-ai-plans
- https://ai.google.dev/gemini-api/docs/structured-output.md.txt
- https://ai.google.dev/gemma/docs/core
- https://ai.google.dev/gemma/docs/core/model_card_4
- https://ai.google.dev/gemma/docs/core/gemma_on_gemini_api
- https://blog.google/innovation-and-ai/technology/developers-tools/gemma-4/ (2026-04-02)
- https://blog.google/innovation-and-ai/technology/developers-tools/gdp-premium-ai-pro-ultra/ (2026-01-27)
- https://blog.google/innovation-and-ai/technology/developers-tools/google-cloud-credits-gdp-ai-studio/ (2026-11-13)
- https://cloud.google.com/run/pricing
- https://docs.cloud.google.com/run/docs/configuring/services/gpu
- https://docs.cloud.google.com/run/docs/about-instance-autoscaling
- https://docs.cloud.google.com/run/docs/run-gemma-on-cloud-run
- https://docs.cloud.google.com/run/docs/tutorials/gpu-gemma-with-ollama
- https://cloud.google.com/vertex-ai/generative-ai/pricing (Gemini rows only; Gemma rows not reached)
- https://docs.cloud.google.com/vertex-ai/generative-ai/docs/maas/google/gemma-4-26b-a4b-it
- https://platform.claude.com/docs/en/about-claude/pricing
- https://platform.claude.com/docs/en/models/haiku-5-5/overview.md
- https://platform.claude.com/docs/en/build-with-claude/structured-outputs.md
- https://support.claude.com/en/articles/17154008-monthly-api-credits-for-max-ultra-and-team-plans
- https://support.claude.com/en/articles/9876003-i-have-a-paid-claude-subscription-pro-max-team-or-enterprise-plans-why-is-claude-api-usage-billed-separately-from-my-paid-claude-plan
- https://developers.openai.com/api/docs/pricing.md
- https://developers.openai.com/api/docs/models/gpt-6-luna.md
- https://openai.com/blog/advancing-the-price-performance-frontier-with-gpt-5-6 (older Luna price only)
- https://openai.com/api/pricing/ (opened; shows no token prices)
- https://api-docs.deepseek.com/quick_start/pricing
- https://api-docs.deepseek.com/quick_start/rate_limit/
- https://cdn.deepseek.com/policies/en-US/deepseek-open-platform-terms-of-service.html (effective 2026-04-29)
- https://cdn.deepseek.com/policies/en-US/deepseek-privacy-policy.html (updated 2026-02-10)
- https://docs.mistral.ai/inference/pricing.md
- https://mistral.ai/news/mistral-5/ (2026-12-17)
- https://help.mistral.ai/en/articles/225174-what-are-the-limits-of-the-free-tier
- https://help.mistral.ai/en/articles/450104-how-can-i-try-the-api-for-free-with-the-experiment-plan
- https://console.groq.com/docs/rate-limits
- https://console.groq.com/docs/legal/services-agreement (modified 2026-06-22)
- https://inference-docs.cerebras.ai/support/rate-limits.md
- https://openrouter.ai/docs/faq
- https://openrouter.ai/pricing
- https://developers.cloudflare.com/workers-ai/platform/pricing/index.md
- https://developers.cloudflare.com/workers-ai/models/gemma-4-26b-a4b-it/
- https://developers.cloudflare.com/workers-ai/features/json-mode/
- https://docs.github.com/en/github-models/use-github-models/prototyping-with-ai-models (says GitHub Models retired 2026-07-30)

Third-party (used only where marked):

- https://discuss.ai.google.dev/t/gemma-token-limits-change/174816 (forum, July 2026)
- https://discuss.ai.google.dev/t/accidental-change-intentional-or-maybe-someone-didnt-think-through-this-change-in-gemmas-configuration/174814?page=2 (forum)
- https://discuss.ai.google.dev/t/constant-500s-on-gemma-4/140940?page=3 (forum)
- https://discuss.ai.google.dev/t/gemini-2-5-flash-lite-unavailable-to-new-users-despite-being-documented-as-the-most-budget-friendly-2-5-model/177640 (forum)
- https://en.wikipedia.org/wiki/Gemma_(language_model)
- https://www.activepieces.com/blog/gemini-api-rate-limits-for-every-tier-in-2026.md (2026-12-11)
- https://neuraplus-ai.github.io/blog/gemini-api-free-tier.html (2026-10-15)
- https://fast.io/resources/gemini-daily-limit.md (2026-10-03)
- https://flaviocopes.com/google-ai-studio-rate-limits.md (2026-12-17)
- https://openrouter.ai/blog/tutorials/free-llm-apis-compared/ (updated 2026-09-24)
- https://dev.to/ai_made_tools/responsejsonschema-the-undocumented-gemma-4-feature-that-changed-everything-2obm (one developer's report)
- https://gemma4all.com/blog/gemma-4-cpu-only (2026-07-14)
- https://www.kunalganglani.com/blog/gemma-4-cpu-inference-benchmark.md (updated 2026-10-06)
- https://arena.ai/leaderboard/chat/text/non-english/models/deepseek-v4-flash-utv1 (data dated 2026-12-21)
- https://hebrew-llm-leaderboard-chat-leaderboard.static.hf.space/table.html (undated)
- https://blogs.timesofisrael.com/can-ai-read-a-hebrew-whatsapp-message/ (2026-10-27)
