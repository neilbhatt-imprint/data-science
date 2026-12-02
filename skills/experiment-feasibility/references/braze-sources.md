# Braze marketing data — two sources, and why both are required

Historic open rates and all Braze marketing data live in **two parallel feeds**. Both are live. Neither is complete on its own.

| | v1 | v2 |
|---|---|---|
| Staging schema | `EDW_STAGING_PRD.STG_BRAZE` | `EDW_STAGING_PRD.STG_BRAZE_V2` |
| Raw source | `CONSUMER_PRD.BRAZE` | `CONSUMER_PRD.BRAZE_V2` |
| Email events | `STG_BRAZE__EMAIL_EVENT` | `STG_BRAZE_V2__EMAIL_EVENT` |
| Coverage | 2023-10-26 → current | **2026-09-22** → current |
| Rows | 203,462,794 | 6,349,578 |
| ET column suffix | **`_EST`** (`TIME_AT_EST`) | **`_ET`** (`TIME_AT_ET`) |
| `EXTERNAL_USER_ID` is | **`CONSUMER_UUID`** | **`PRODUCT_ACCOUNT_UUID`** |

All figures measured 2026-11-05.

## The three traps

**1. They are disjoint, so the union is required — it does not double-count.** Over 2026-11-01 onward: 861,202 v1 events, 1,184,076 v2 events, **0 shared `EMAIL_EVENT_ID`, 0 shared `CANVAS_ID`** across 223 v1 canvases and 104 v2 canvases. The migration moves whole canvases, not individual events. So for any window after 2026-09-22:

- v1 alone misses the 104 migrated canvases.
- v2 alone misses the 223 not-yet-migrated ones.
- **Union both.** A November open rate from v1 alone is computed on 42% of the mail.

v2's share of daily volume ran 1.8% on 2026-09-22, ~30% by end of September, ~50-75% through October, and **over 100% of v1 on most days since 2026-10-29**. The ramp is ongoing, so re-measure the split rather than reusing these percentages.

Before 2026-09-22, v1 is the only source and the union is a no-op.

**2. The two feeds key on different entities.** `EXTERNAL_USER_ID` in v1 is the consumer (`CSMR-v1-…`, matching 99,989 / 100,000 against `CONSUMER_UUID`, and **0** against `PRODUCT_ACCOUNT_UUID`). In v2 it is the product account (199,953 / 200,000). So:

- A v1 open rate is a **consumer**-level rate; a v2 open rate is an **account**-level rate.
- Unioning on `EXTERNAL_USER_ID` without translating mixes two grains and is silently wrong.
- Bringing v1 to account grain means joining `CONSUMER_UUID → PRODUCT_ACCOUNT_UUID`, which **fans out** for a consumer holding more than one account: one consumer-level open is attributed to every account they hold. Report that as a known bias for multi-brand consumers rather than ignoring it.

Note this contradicts the rule "grain is `PRODUCT_ACCOUNT_UUID`, Braze's `external_id`" in the vendored audience skill and in 0.3. That rule holds for v2 only.

**3. v2 carries email only.** Eleven v1 tables have no v2 counterpart:

`campaign_conversion_behavior` · `campaign_conversion_event` · `campaign_enrollment_event` · `campaign_tag` · `device` · `fivetran_audit` · **`in_app_message_event`** · **`push_notification_event`** · `segment_tag` · **`sms_event`** · `uninstall_event`

**Push, in-app message and SMS exist in v1 only.** Any push or IAM figure — including the push reachability row in 0.3 — comes from v1 regardless of date, and carries whatever share of traffic has already migrated to a v2 workspace as an unmeasured gap. Say so rather than presenting a push number as complete.

Campaign-level conversion is also v1-only; v2 has canvas-level conversion but no campaign equivalent.

## Open rates are comparable across the feeds. Click rates are not.

Measured over 2026-10-25 onward, on near-identical delivery volume:

| | v1 | v2 |
|---|---|---|
| Delivered | 832,736 | 839,186 |
| Human-opened messages | 275,485 (**33.1%**) | 273,942 (**32.6%**) |
| Clicked messages | 7,622 (**0.92%**) | 69,529 (**8.29%**) |

**Human open rate is stable across the cutover — click rate jumps about 9x.** A trailing click-rate or CTOR series spanning 2026-09-22 will show a large improvement that is an instrumentation artifact, not behaviour. v2 records link-level detail v1 does not (`LINK_ID`, `LINK_ALIAS`, and bot-click flags in the raw feed), which is the likely cause.

Consequences for 0.4 and any benchmark in 0.6:

- **Open rate:** safe to compute across the union, and safe to compare to history.
- **Click rate and CTOR:** compute per feed and report which feed. Never compare a post-cutover click rate to a pre-cutover one, and never blend them into one trailing series.
- A click-rate benchmark taken from v1 history understates what v2 will report by roughly an order of magnitude. If a 0.6 scenario rests on a click rate, say which feed it came from.

## Querying them

Normalise the column names in each leg, then union. The suffix difference is the thing that breaks a copy-pasted query.

```sql
-- Human open rate across both feeds, at consumer grain (v1's native grain).
with v1 as (

    select
        EXTERNAL_USER_ID as consumer_uuid
        , EMAIL_EVENT_ID
        , CANVAS_ID
        , EVENT_TYPE
        , MACHINE_OPEN
        , TIME_AT_EST as time_at_et          -- v1 suffix is _EST
    from EDW_STAGING_PRD.STG_BRAZE.STG_BRAZE__EMAIL_EVENT
    where TIME_AT_EST >= '<window_start>'

)

, v2 as (

    select
        a.CONSUMER_UUID                      -- v2 keys on the account; translate to consumer
        , e.EMAIL_EVENT_ID
        , e.CANVAS_ID
        , e.EVENT_TYPE
        , e.MACHINE_OPEN
        , e.TIME_AT_ET as time_at_et
    from EDW_STAGING_PRD.STG_BRAZE_V2.STG_BRAZE_V2__EMAIL_EVENT as e
    inner join EDW_PRD.MARTS.MRT_PUBLIC__DIM_PRODUCT_ACCOUNTS as a
        on a.PRODUCT_ACCOUNT_UUID = e.EXTERNAL_USER_ID
    where e.TIME_AT_ET >= '<window_start>'

)

, both as (select * from v1 union all select * from v2)

-- Unique MESSAGE instances, not events. EMAIL_EVENT_ID is unique per EVENT, so keying
-- on it counts one message opened five times as five opens and the open rate exceeds
-- 100%. Measured on CBH: EMAIL_EVENT_ID gives a v1 "open rate" of 104.3% of delivered;
-- the message key gives 67.8%. The message key is DISPATCH_ID plus the recipient.
, final as (

    select
        count(distinct iff(EVENT_TYPE = 'users.messages.email.Delivery', msg, null)) as delivered
        , count(distinct iff(EVENT_TYPE = 'users.messages.email.Open', msg, null)) as opened_any
        , count(distinct iff(EVENT_TYPE = 'users.messages.email.Open' and MACHINE_OPEN is null,
                             msg, null)) as opened_human
    from both

)

select * from final
```

Each leg must select `DISPATCH_ID || '|' || EXTERNAL_USER_ID as msg` for that to work. A null `DISPATCH_ID` collapses rows together, so check its population before trusting the count.

### Scoping mail to a brand — join through the account, never the canvas name

**0.4's marketing funnel needs brand-scoped mail, and the only reliable path is the account join.** Each feed joins on its own key:

| Feed | Join |
|---|---|
| v1 | `EXTERNAL_USER_ID` → `CONSUMER_UUID` on `MRT_PUBLIC__DIM_PRODUCT_ACCOUNTS` |
| v2 | `EXTERNAL_USER_ID` → `PRODUCT_ACCOUNT_UUID` on the same table |

**Canvas-name matching misses most of the mail.** On CBH, the account join finds **271 canvases in v1**; matching `CANVAS_NAME` on `%CBH%`, `%CRATE%` or `%CB2%` finds **12**. Names are also unreliable as brand tags — `BOOK_CBH_CB2_CLI_CCM-2046` carries three program codes. Use names to label a canvas, never to scope a population.

**State the v1 fanout.** Because v1 keys on the consumer, a consumer holding accounts at more than one brand has all their mail attributed to each. On CBH that is **11,032 of 467,394 consumers, 2.36%** — small enough to proceed, large enough to state. v2 has no such issue; it keys on the account.

Measured CBH, 90 days to 2026-11-06, message-instance keyed:

| | Delivered | Human open | Click | Unsubscribe |
|---|---|---|---|---|
| v1 | 2,764,135 | 16.8% | 0.35% | 0.447% |
| v2 | 359,783 | 7.6% | 0.80% | 0.287% |
| **Union** | **3,123,918** | **15.7%** | 0.40% | 0.429% |

Machine opens are **75.6%** of all opens on this program, well above the 58% portfolio figure — so the per-program share has to be measured, not assumed. The v1/v2 human-open gap here (16.8% against 7.6%) is wider than the portfolio's and is unexplained; report per feed as well as unioned, and do not blend the click rates.

**A brand that sends mail will always have a rate.** "No open or click rates exist" is a conclusion to reach only after running this join against both feeds. Before this recipe existed, the CBH doc carried that line while the program was in fact sending 3.1M messages a quarter.

Two house rules from the vendored skill still apply and are unchanged by the v1/v2 split:

- **`MACHINE_OPEN` is populated only when true**, so the human-open test is `MACHINE_OPEN is null`. 58% of all opens are machine opens; a raw open rate overstates attention by ~2.4x.
- **Count distinct message instances, not events**, or the open rate exceeds 100%.

One v2-only caveat: the raw `CONSUMER_PRD.BRAZE_V2.EMAIL_EVENT` carries `IS_SUSPECTED_BOT_CLICK` and `SUSPECTED_BOT_CLICK_REASON`, but `STG_BRAZE_V2__EMAIL_EVENT` **selects them and then drops them** — neither reaches the staging model's output. v1 has no such column at all. So every click figure remains an upper bound, as the vendored engagement reference says; the flag is unavailable from staging in both, though for different reasons. Reading it requires the raw v2 table.

## Always split the funnel by message category — a blended rate is not a benchmark

**Use the canonical taxonomy. Do not reimplement it.** It ships with this skill as [`scripts/brand_msg_taxonomy.sql`](../scripts/brand_msg_taxonomy.sql) — a reusable CTE block exposing `msg_dim(prog_type, prog_id, name, brand_code, msg_category, …)`. Twelve categories evaluated in priority order: `TEST_INTERNAL` · `ONBOARDING` · `TXN_STATEMENT` · `TXN_PAYMENT` · `COMPLIANCE` · `CARD_SERVICING` · `CONVERSION` · `CREDIT_LINE` · `PROMOTIONAL` · `ENGAGEMENT` · `SURVEY` · `OTHER`.

Vendored from `~/work/sql/_brand.sql` on 2026-11-06 with **one correction applied here and not yet upstream: the original reads only the v1 Braze schema.** All four of its source CTEs now union v1 and v2, which adds **236 programs (9.7%)** — 234 canvases and 2 campaigns that a v1-only read leaves `UNMAPPED` on both brand and category. Verified end to end on 2026-11-06: 2,431 programs classified across all twelve categories, 325 (13.4%) unmapped on brand.

Reimplementing the regex set drops its carve-outs and corrupts the result. Two the taxonomy handles deliberately: **`CLD`** (credit-line *decrease*, an adverse-action notice) routes to `COMPLIANCE` while `CLI` (increase) stays in `CREDIT_LINE`; and **`EOPI`** routes to `COMPLIANCE` despite reading as promotional. An inline version of this query that omitted the `CLD` carve-out returned a 44.9% unsubscribe rate on `CREDIT_LINE` — the signature of adverse-action mail misfiled as a growth intervention.

**Name is the right signal for category and the wrong one for brand.** Those are different questions. `_brand.sql` validates name-before-tag for brand at 63.5% against 36.5%, but brand still resolves far better through the account join (271 CBH canvases against 12 by name). Category has no account-side equivalent, so the name is what you have.

Measured on CBH, 90 days to 2026-11-06, message-instance keyed, both feeds unioned:

| Category | Delivered | Human open | Click | **CTOR** | Unsubscribe |
|---|---|---|---|---|---|
| `PROMOTIONAL` | 1,549,855 | **8.0%** | 0.30% | **3.8%** | 0.332% |
| `TXN_STATEMENT` | 391,836 | **33.3%** | 0.22% | 0.7% | 0.000% |
| `ENGAGEMENT` | 378,288 | 9.8% | 0.28% | 2.9% | 0.834% |
| `TXN_PAYMENT` | 342,497 | 24.8% | 0.54% | 2.2% | 0.089% |
| `COMPLIANCE` | 310,785 | 23.7% | 0.56% | 2.4% | 1.025% |
| `ONBOARDING` | 131,152 | 27.4% | **1.59%** | **5.8%** | 0.445% |
| `CONVERSION` | 13,142 | 18.0% | 0.80% | 4.4% | 3.135% |

**Offers are opened least, not most.** Promotional mail opens at 8.0% while statement mail opens at 33.3% — a four-fold gap in the opposite direction to intuition. **Opens track obligation; clicks track intent.** A statement open is someone checking a bill, and it converts nothing: CTOR 0.7% against promotional's 3.8% and onboarding's 5.8%.

Four rules follow:

1. **Benchmark against the comparable category, never the blend.** A spend offer's expected open rate is `PROMOTIONAL` at 8.0%, not the 15.7% program blend — the blend is inflated by servicing mail the campaign has nothing in common with. Using it overstates reach by roughly 2x.
2. **Exclude `TEST_INTERNAL` and the servicing families from any benchmark**: `TXN_STATEMENT`, `TXN_PAYMENT`, `COMPLIANCE`, `CARD_SERVICING`. On CBH, `TEST_INTERNAL` alone is 118,995 delivered — 3.8% of volume reaching real accounts, and large enough to move a blended figure.
3. **Report CTOR beside open rate.** Open rate ranks obligation; CTOR ranks intent. A category can win on opens and convert nothing, which is how "send more statements" comes to look like strategy.
4. **Unsubscribe rate is per-category too, and that is where the risk sits.** `CONVERSION` unsubscribes at 3.135% against `TXN_STATEMENT`'s 0.000%. A guardrail threshold set on the program blend (0.429%) would miss a campaign running seven times that.
