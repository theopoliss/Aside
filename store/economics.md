# Aside Plus unit economics

**Recommendation for the US launch** — $4.99 per month for 300 minutes of transcription, with five free minutes once per Apple app purchase. Recording, import and playback stay local and unlimited by plan. Make AI optional. Avoid a recurring free grant until conversion and renewal rates are known. Open [the editable calculator](costs.html) locally to change usage, commission, overhead and conversion assumptions.

## Rate card checked December 15, 2026

| Item | USD |
| --- | ---: |
| [GPT-Transcribe](https://developers.openai.com/api/docs/models/gpt-transcribe) | $0.0045 per audio minute |
| [GPT-6 Luna](https://developers.openai.com/api/docs/pricing/) | $0.10 input, $0.50 output per million |
| [GPT-6.2 Sol](https://developers.openai.com/api/docs/pricing/) | $2 input, $10 output per million |
| [text-embedding-3-small](https://developers.openai.com/api/docs/models/text-embedding-3-small) | $0.02 per million input |
| [Apple standard subscription proceeds](https://developer.apple.com/app-store/subscriptions/) | 70% first year, 85% after one year of paid service |
| [Small Business Program](https://developer.apple.com/app-store/small-business-program/) | 85% from day one if enrolled and eligible |

This model uses standard short-context pricing without caching discounts, tools, premium tiers, regional processing premiums or batch discounts. Count [reasoning tokens](https://developers.openai.com/api/docs/guides/reasoning) in output exactly once. Actual proceeds depend on territory, taxes, refunds, agreements and currency. Include the [Developer Program](https://developer.apple.com/programs/whats-included/) fee ($99/year in the US, or $8.25/month if allocated entirely to Aside), hosting, operational overhead, support and acquisition separately.

## Subscriber using every minute

Illustrative workload, not measured production traffic. Each of 60 entries lasts five minutes. Input includes prompts, schema, theme catalog, related summaries, relevant passages and recent exchanges. Ask can send ten excerpts, twelve recent entries and four earlier exchanges, so the actual count can vary considerably. Embeddings assume 350 tokens per audio minute plus 300 per Ask.

| Monthly work | Count | Input per call | Output per call including reasoning | Cost |
| --- | ---: | ---: | ---: | ---: |
| Audio | 300 minutes | — | — | $1.3500 |
| Entry analysis | 60 | 2,500 | 750 | $0.0375 |
| Theme refreshes | 90 | 2,200 | 400 | $0.0378 |
| Ask replies | 50 | 4,000 | 700 | $0.0375 |
| Search embeddings | 120,000 tokens | — | — | $0.0024 |
| **Total** | | **548,000 + 120,000 embeddings** | **116,000** | **$1.4652** |

The previous model mix with Sol for Ask and themes would cost $2.8959 for that workload. At 500 Ask replies it would cost $9.6486. Luna for all text costs $1.8054 at 500 replies, before any caps. Test answer quality with synthetic journals before launch.

| Monthly scenario | AI spend | After 30% Apple fee and AI | After 15% Apple fee and AI |
| --- | ---: | ---: | ---: |
| Sample above | $1.4652 | $2.0278 | $2.7763 |
| 500 Ask replies | $1.8054 | $1.6876 | $2.4361 |
| 300 minutes plus entire text cap | $1.9500 | $1.5430 | $2.2915 |

The server budgets $0.60 for paid text and search combined each period, $0.015 for free text and search once. These limits are independent of audio minutes. At the sample mix of summaries, theme updates, and indexing, the paid budget would cover roughly 690 normal Ask turns. A larger history, longer answers, many short entries or pre-reservations can hit the cap earlier. There is no guaranteed question count. A five-minute free grant costs up to $0.0225 for transcription and $0.015 for text, or **$0.0375 per trial** at modeled rates.

## When the first month loses money

For 1,000 new users, assume everyone consumes the entire free grant, including people who subscribe. Assume every paying customer uses all 300 minutes and the full text cap. Ignore renewals. Illustrative monthly overhead of $25 includes any fixed expenses you allocate here. Replace this with real costs.

| Conversion | Paid users | Estimated first month at 30% fee | At 15% fee |
| --- | ---: | ---: | ---: |
| 1% | 10 | −$47.07 | −$39.59 |
| 3% | 30 | −$16.21 | $6.25 |
| 5% | 50 | $14.65 | $52.08 |
| 10% | 100 | $91.80 | $166.65 |

Break-even paid count is the ceiling of (trial spend + overhead) divided by the paid contribution per customer. At 1,000 users, that is **41 paying customers at 30% or 28 at 15%**. Without overhead the continuous thresholds are 2.43% and 1.64%. A monthly free grant would repeatedly cost money for nonconverting users. An active subscription with healthy unit economics can still be unprofitable overall.

## Guardrails

Metering uses Apple-signed identifiers and transactional reservations, separately for sandbox and production. The default daily AI ceilings across all users are $20 production and $2 sandbox, reset at midnight UTC. These are conservative startup settings. A spike can temporarily pause AI for paying customers. Adjust from measured demand before launch. These ceilings do not limit Firebase billing or costs from traffic outside this service.

Track paid and trial cohorts, provider-billed tokens, audio duration rounding, timeouts, retries, platform costs, and renewal and refund rates. Compare redacted daily totals against provider invoices. A response lost in transit or a partial multi-chunk failure can leave a reservation consumed. Reconcile before broad rollout. Revisit prices and token rates before each release.
