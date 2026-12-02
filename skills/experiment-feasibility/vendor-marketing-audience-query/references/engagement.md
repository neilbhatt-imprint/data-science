# Engagement metrics — definitions and traps

Source: `CONSUMER_PRD.BRAZE.EMAIL_EVENT` (179M rows / 16 GB). Aggregate in Snowflake.

---

## Metric definitions

Every vendor defines these differently. These are the house definitions, used by every
Braze EDA in this repo. State them whenever you report a number.

| Metric | Definition | Denominator |
|---|---|---|
| `delivery_rate` | delivery events ÷ send events | sends |
| `open_rate_raw` | distinct messages with **any** open ÷ delivered | delivered |
| **`open_rate_human`** | distinct messages with a **non-machine** open ÷ delivered | delivered |
| `ctr` | distinct messages clicked ÷ delivered | delivered |
| **`ctor`** | distinct messages clicked ÷ distinct messages humanly opened | human opens |
| `unsub_rate` | unsubscribe events ÷ delivered | delivered |
| `spam_rate` | mark-as-spam events ÷ delivered | delivered |

Four conventions that materially change every number:

1. **Unique-message rates, not event rates.** Braze emits one row per event, so one
   recipient opening five times produces five `Open` rows. Count distinct message
   instances or your open rate exceeds 100%.
2. **A message instance is `(DISPATCH_ID, USER_ID)`** — verified unique on a 12.0M-row
   slice (11,991,200 rows → 11,991,199 distinct pairs). **`SEND_ID` is empty**; grouping by
   it yields one bucket. `CANVAS_STEP_MESSAGE_VARIATION_ID` is 100% empty too.
3. **Denominator is `Delivery`, not `Send`.** Rates are on messages that landed.
4. **`open_rate_human` is the KPI.** Report `open_rate_raw` beside it only for continuity
   with Braze dashboards.

Event-type constants:

```
users.messages.email.Send         users.messages.email.Unsubscribe
users.messages.email.Delivery     users.messages.email.MarkAsSpam
users.messages.email.Open         users.messages.email.Bounce
users.messages.email.Click        users.messages.email.SoftBounce
```

---

## The three traps

### 1. Machine opens — 58% of all opens

**58% of every `Open` event in this warehouse is a machine open** (33.8M of 58.4M): Apple
Mail Privacy Protection and similar prefetchers firing with no human involved.

`MACHINE_OPEN` has only two values, `true` and `null`. It is **populated only when true**,
so a null means "not flagged as machine" and the human-open test is:

```sql
and e.MACHINE_OPEN is null
```

Reporting a raw open rate overstates attention by roughly 2.4x. On HEBCM marketing-only
mail the trailing-30-day split is **32.3% human against 62.2% raw — 48% machine share**.

### 2. Bot clicks cannot be excluded — clicks are an upper bound

`IS_SUSPECTED_BOT_CLICK` and `SUSPECTED_BOT_CLICK_REASON` are **entirely null** in
`EMAIL_EVENT`. Automated link scanners therefore cannot be filtered out, so **every click
number is an upper bound**. Say so on anything that leaves the building. Fixing this is
tracked as Priority 1a with Data Engineering; until it ships, `human_recency_days` and
anything derived from clicks rests on a heuristic, not a flag.

### 3. Servicing mail swamps marketing signal

`TXN_STATEMENT` opens at **37.96%** — people genuinely want to know a statement is ready —
and converts almost none of that attention into clicks. Promotional mail is opened far
less often but clicks much harder once opened.

Pooling the two makes a brand look engaged while its marketing is ignored, and makes
"send more statement notifications" look like a growth strategy. **Exclude servicing from
any marketing engagement number:**

```sql
and d.msg_category not in ('TXN_STATEMENT', 'TXN_PAYMENT', 'COMPLIANCE',
                           'CARD_SERVICING', 'TEST_INTERNAL')
```

**A single portfolio open-rate target is actively misleading.** Set targets *within*
category. Servicing mail is exempt from engagement definitions by tag (`disc:n`).

The category taxonomy lives in `/Users/neil/work/sql/_brand.sql`; `03_engagement.sql`
inlines a minimal copy. Two categories are deliberately counter-intuitive and are classed
`COMPLIANCE` because they read as marketing from their names but are regulatory notices,
and otherwise win "best marketing copy" leaderboards on high opens with ~0% CTOR:

- **EOPI** — end-of-promotional-interest / statement-terms change notice.
- **CLD** — credit line *decrease*, an adverse-action notice. **CLI** (increase) is a
  genuine growth intervention and stays in `CREDIT_LINE`.

> **Snowflake gotcha, silent and expensive:** `RLIKE` / `REGEXP_LIKE` are implicitly
> **anchored to the whole string**. `'CBH C8: Statement Here' RLIKE 'STATEMENT'` is
> `FALSE`. Every substring test must use `REGEXP_INSTR(...) > 0`, which is unanchored.

---

## Trailing 30/60/90-day windows

The house windows, aligned to the `engagement_state` thresholds:

```
engagement_state   ACTIVE | COOLING | LAPSED | NEVER_ENGAGED
                   active <=30d | cooling 31-90d | lapsed 91d+   (threshold per brand)
```

"Engaged" means a **human open or a click** — never a raw open.

### Per-account rates are nearly useless; use recency instead

A 30-day open rate for one account takes values like 0, 0.5, 1 — the modal account
receives a handful of emails, so the statistic is dominated by denominator noise. One
account at 1/2 and another at 40/80 are not comparable.

- **To target an individual:** use **recency** (`human_open_recency_days`) and **counts**.
  This is exactly why `engagement_state` is defined on recency, not on a rate.
- **To describe a segment:** use the **pooled** rate — `sum(numerators) / sum(denominators)`
  — with a Wilson interval.
- **Averaging per-account rates is wrong for both**: it weights a 1-email account equally
  with a 100-email account.

### Wilson intervals, not Wald

Cell sizes span orders of magnitude (19.5M delivered for H-E-B down to 52k for Horizon
Hobby), so identical point estimates carry very different weight, and a small cell's
apparent ranking is usually not reliable. Normal-approximation intervals misbehave at
rates near zero, which is where CTR lives. `03_engagement.sql` computes Wilson in closed
form in SQL; the Python version is in `sections/s05_benchmarks.py`.

### Do not cross-tab rates against `engagement_state` or `reachability_state`

Both axes are **defined from** open/click recency, so grouping an open rate by them is
circular — `LAPSED` and `NEVER_ENGAGED` return 0.00% by construction, not as a finding.
The table looks like a dramatic result and contains no information.

Use those axes for **reach** and **value** questions instead ("what share of each state do
we actually mail", "how much spend sits in each state"). For rate questions, group by
`tenure_band`, `activation_status`, `off_merchant_status`, spend decile, or brand.

---

## Channel reality

| Channel | Response signals available |
|---|---|
| Email | send, delivery, open, click, unsub, spam, bounce, soft bounce |
| Push | send, open, bounce — **no click event exists** |
| SMS | send, delivery — **neither click nor open exists**; CTR is unobservable |

**Push is the weakest and most uneven channel**: portfolio open rate ~4% against a 15–25%
industry norm for financial services. Two structural causes are visible in the data rather
than inferred — only 432k users have a `push_subscribe` attribute set at all (against
1.70M with `email_subscribe`), and push `Open` is recorded only when the app processes the
tap, so the ceiling is the app install base, not the copy. **Judge push as a reinforcement
channel for onboarding, not a standalone channel.**

---

## Benchmarks for sanity-checking

Portfolio-level, from `braze_engagement_eda.ipynb`:

- Human open rate is **tightly clustered, roughly 17–34%** across brands.
- CTR varies by **an order of magnitude** at comparable open rates. Because `ctor`
  conditions on a human having opened, that spread is a **content and offer** problem, not
  a deliverability or subject-line problem.
- Lifetime machine share ≈ **58%**.

HEBCM, marketing-only, measured 2026-10-18 against `AUDIENCE_BASE`:

| Window | Delivered | Human open | Raw open | CTR | CTOR | Machine share |
|---|---|---|---|---|---|---|
| 30d | 92,894 | 32.31% | 62.21% | 0.604% | 1.87% | 48.1% |
| 60d | 172,703 | 31.55% | 59.66% | 0.631% | 2.00% | 47.1% |
| 90d | 250,880 | 29.89% | 58.18% | 0.584% | 1.96% | 48.6% |

If a brand's numbers land far outside these, suspect the servicing filter or the
machine-open filter before believing the result.
