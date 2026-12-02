---
name: marketing-audience-query
description: Use this skill to define, size, filter and profile a marketing audience against the Imprint co-brand portfolio in Snowflake — any request to build an audience, size a campaign, check how many accounts are mailable/reachable/opted-in, compute trailing 30/60/90-day email open or click rates, run a suppression or reach funnel/waterfall, or do EDA on audience attributes (financial demographics, credit line, APR, Vantage score, utilisation, spend, on/off-merchant mix, bureau attributes). Also use it when a conversation describes a target group in words ("dormant HEB cardholders who never added the card to a wallet", "engaged high-spend Shell customers") and needs turning into a defensible, mailable count. Covers the canonical fact and attribute tables, the opt-in/reachability funnel, the house engagement metric definitions, and the feature store.
---

# Marketing audience query

> **Vendored copy.** Taken from `~/work/.claude/skills/marketing-audience-query` on
> 2026-11-05 so `experiment-process-loop` no longer depends on a project-scoped skill that
> only loads under `~/work`. Upstream remains the source of truth for general audience work;
> if the two diverge, reconcile rather than forking further.
>
> **Two corrections apply to this copy and are not yet upstream.** Both concern Braze, and
> both change numbers. See `../references/braze-sources.md`:
> 1. The engagement material here reads **Braze v1 only**. A second, disjoint feed (v2) has
>    carried a growing share of email since 2026-09-22 and now exceeds v1 on most days.
> 2. This copy states the Braze grain is `PRODUCT_ACCOUNT_UUID` (`external_id`). That is
>    true of **v2 only**. In v1, `EXTERNAL_USER_ID` is the `CONSUMER_UUID`.

Turn an audience described in conversation into a **defensible, mailable, profiled
number** — using the canonical tables, with the gates kept separate so every drop can be
attributed.

## The one-paragraph version

Build `AUDIENCE_BASE` at **product-account grain** with every gate carried as a **flag,
never pre-filtered**. Six layers: universe → risk → consent → deliverability → attention →
value, where **deliverability and attention are evaluated separately for email and for
app**. Rank on **contribution profit — the northstar**. Report **four sizes** for any
audience (raw / post-risk / mailable-email / mailable-app), show the funnel **both
marginally and attributed and once per channel**, use **human** opens (58% of opens are
machines), exclude **servicing mail** from marketing rates, and give every attribute
distribution a **baseline column** so the reader can tell a finding from a non-finding.

## Inherits the house Snowflake rules

This skill sits on top of the **`data-onboarding`** skill (`imprint-skills` marketplace,
team: data — "Best practices and rules for querying Snowflake data tables"). Load that for
any Snowflake question outside the tables catalogued here. Its rules are applied
throughout and summarised in [`references/tables.md` §0](references/tables.md): `READER_WH`
for reads · no `DELETE`/`UPDATE` without `WHERE` · `LIMIT` while exploring ·
`is_test_account = false` · on `MRT_PUBLIC__FCT_TRANSACTIONS` exclude `is_stmt_pseudo_txn`
and multiply gross amounts by −1 · offers live in `dim_offer_configs` → `fct_offers`.

---

## Workflow

### 1. Pin down the ask before writing SQL

Get these four things. If the conversation has not supplied one, ask — guessing produces a
number that gets quoted and then retracted.

| | Why it changes the answer |
|---|---|
| **Brand** | `MERCHANT_COMBNAME` vs `MERCHANT_SHORTNAME` — `HEBCM` is HEB + CM, and using the shortname ships half the audience. `KROG` is 19 banners. |
| **Behavioural definition** | the actual predicate: dormancy window, wallet state, spend threshold, activation status |
| **Channel** | email / SMS / push / in-app. Decides which consent and deliverability gates apply, and push has no click event while SMS has neither. **Size email and app separately — never one "reachable" number** |
| **Purpose** | *sizing* a test (needs base rates + holdout), *shipping* a campaign (needs the Braze naming + allowlist path), or *understanding* a population (needs the EDA) |

**Is the call-to-action in the app?** If so the email size is the wrong number to plan
against. Carry `app_active_12m` and `deliverable_push` — on the HEBCM wallet test app
reachability beat demographics (3.6x spread vs 2.2x for age).

### 2. Build the base

`sql/01_audience_base.sql`. Edit the `params` CTE and the brand filter in `universe`;
leave the rest alone.

```bash
cd /Users/neil/work
SNOW_CONNECTION=default snow sql -f .claude/skills/marketing-audience-query/sql/01_audience_base.sql
```

Writes `SANDBOX_PRD.SANDBOX_NEIL_BHATT.AUDIENCE_BASE`, one row per
`PRODUCT_ACCOUNT_UUID`, and ends with two checks that are **not optional**:

- **grain guard** — must return zero rows. Anything else means a dimension fanned out
  (usual culprit: joining the DNC compilation without the `BOOLOR_AGG` pre-aggregate).
- **reconciliation** — `missing_from_suppression_mart` should be ~0. A non-trivial count
  means the suppression mart has not refreshed for today; fall back one day rather than
  treating the gap as "not suppressed".

Read both before using any number. Verified clean on HEBCM at 235,443 accounts.

### 3. Run the funnel — twice, once per channel

`sql/02_funnel.sql` → **email waterfall**, **app waterfall** (push and in-app terminate
separately), attributed incidence tagged by channel, the **channel matrix**
(both / email-only / app-only / neither), the reachability × engagement grid, the
registered `A01`–`A12` audiences sized four ways, and CP concentration by channel reach.

Every cell carries CP, because "how many accounts" is a reach question and "how much CP
sits behind them" is the prioritisation question — and they routinely disagree.

### 4. Add engagement

`sql/03_engagement.sql` → `AUDIENCE_ENGAGEMENT`, with trailing 30/60/90-day pooled
open/click/CTOR rates (Wilson intervals), account-level reach, engagement against **CP**,
a **push/in-app** output, and the **channel cross-engagement** table that exposes the
accounts email has written off which the app can still reach.

### 5. Profile the attributes

`sql/04_eda_attributes.sql` → coverage, continuous summaries, banded distributions
**indexed against the book**, value deciles, a two-axis cross-tab, and geography.

Point the `aud` view at the cut under discussion:

```sql
create or replace temporary view aud as
select * from audience_base
where marketable_email and txns_90d = 0 and txns_life > 0;   -- dormant 3m+
```

### 6. Report honestly

Checklist in "Reporting rules" below.

---

## Non-negotiables

These are the ones that have produced wrong answers before. Each is documented with the
verified evidence in the references.

**Grain**
- `PRODUCT_ACCOUNT_UUID` is the grain, because it is Braze's `external_id`. Three cards =
  three profiles = three rows.
- `MRT_DO_NOT_CONTACT__CHANNEL_COMPILATION` is unique on **neither** consumer **nor**
  credit line. Pre-aggregate with `BOOLOR_AGG` or it fans out your whole audience.
- `MRT_PUBLIC__FCT_MOBILE_EVENTS.PRODUCT_ACCOUNT_UUID` is **NULL on 100%** of rows. Join
  on `(CONSUMER_UUID, PRODUCT_UUID)`.
- Braze has **two external-ID spaces**: inbound events key on `consumer_uuid`, outbound
  CDI stores key on `product_account_uuid`. They are disjoint — the wrong one returns zero
  rows **with no error**.

**Engagement**
- **58% of all opens are machine opens.** `MACHINE_OPEN` is populated only when true, so
  the human test is `MACHINE_OPEN is null`. Raw open rate overstates attention ~2.4x.
- **Bot-click flags are entirely null** → every click number is an **upper bound**. Say so.
- **Exclude servicing mail** (`TXN_STATEMENT` opens at 38% and converts nothing) or you
  make "send more statements" look like growth strategy.
- A message instance is `(DISPATCH_ID, USER_ID)`. **`SEND_ID` is empty.**
- **Never cross-tab a rate against `engagement_state` or `reachability_state`** — both are
  *defined from* open recency, so it is circular and returns 0.00% by construction.
- Per-account rates are noise. **Target on recency; describe segments with pooled rates.**

**Contribution profit (northstar)**
- **Anchor to the last CLOSED income statement, never `max(ACTIVITY_MONTH)`.** The current
  month has a populated `CONTRIBUTION_PROFIT` with
  `IS_INCOME_STATEMENT_AVAILABLE = false` on **every row** — verified 2026-10: 0 of
  2,063,526 available, yet CP sums to +$1.80M. The number looks real.
- **The windows are months, not days.** `cp_1mo` / `cp_3mo` / `cp_6mo` stand in for
  30/90/180d. A true day-window CP does not exist in this source — say so.
- **CP is net and frequently negative.** 60% of the HEBCM mailable book has `cp_6mo` ≤ 0;
  mean is +$70.62 while the median is **negative**. Report the sign distribution.
- **Decile on CP, not spend — they disagree.** The top HEBCM CP decile is **97.9%
  revolvers with a median 90-day spend of $385**, below the book median. Spend-deciling
  ranks a different and partly value-destroying population.
- **Nulls are not zeros**; `cp_life` favours tenure (use `cp_per_month_6mo`); carry the
  decomposition or CP is a verdict with no explanation.
- `FCT_OFFERS` is ~26 rows per account — **pre-aggregate**, and carry `offers_live` as a
  confound in any CP or spend comparison.

**Spend**
- Purchases are stored **negative** → spend is `-sum(AMOUNT)`.
- `IS_SETTLED_PURCHASE` is the only correct "did they spend" predicate.
- **`ON_OFF_MERCHANT_INDICATOR` is broken — use `IS_ON_MERCHANT`.**

**Channels**
- **Push has no `Delivery` event** → push rates denominate on **Send**, so a push open
  rate is **not comparable** to an email open rate. Push has **no click event** at all.
- **In-app "Click" counts dismiss taps** (369,599 impressions vs 348,330 clicks
  portfolio-wide). Use impressions for reach; never compute an IAM CTR.
- **There is no push-subscription table.** `BRAZE.DEVICE` has no user key. Push capability
  is inferred from an observed send, which **under-counts** the untargeted. State it.
- **Channel consent is INDEPENDENT. An email opt-out suppresses email only** — not push,
  not in-app. Only `is_opt_out` (global) and `dnc_cease_desist` (legal) cross channels.
- **`dnc_braze` is an email signal, not a platform one** — `BRAZE` is a strict subset of
  `EMAIL_GENERAL` (121,915 rows, zero without it). Gating push on it lets the email
  opt-out suppress push by the back door: on HEBCM that hid **8,249 app-reachable
  accounts** and under-reported the app-only pool **3.5x**.
- **`reachability_state` must be able to emit `PUSH_CAPABLE`.** Email-first logic silently
  reports those accounts as `UNREACHABLE` and sunsets people it should not.
- **No literal `&` in a `.sql` file** — `snow sql` reads `&NAME` as a variable and fails
  with `SQL template rendering error` before the query reaches Snowflake.

**Suppression**
- Use `MRT__DAILY_MARKETING_SUPPRESSION_FLAGS`; do not hand-roll the six-rule gate.
- ⚠️ Its `HAS_BAD_PAYMENT_LAST_6M` is a **verified no-op** — 2 accounts in 1.86M, because
  it keys on a column populated on 10.8% of payment rows. Correction in
  [`references/tables.md`](references/tables.md).
- Check for **partner-specific** suppression lists (Kroger, Shell, Acxiom, Postie) before
  shipping.

**Feature store**
- The monthly views' **current-month row exists from day 1 and is partial.** Anchor to
  `last_day(dateadd('month', -1, current_date))`.
- Only `MEMBER` and `TRANSACTIONS` are deployed to `EDW_FEATURES_PRD`; `ACCOUNT` and
  `CREDIT_PROFILE` are in the dbt repo but **not the database**. Fallbacks in
  [`references/features.md`](references/features.md).
- Vantage **1–299 are sentinels**, not scores. Reject them.
- **Never invent business names for TU bureau codes** — the repo's own docblocks are
  placeholders. Carry raw codes; get the EADS142 dictionary from Risk first.

---

## Reporting rules

- **Four sizes, always**: raw / post-risk / **mailable-email** / **mailable-app**, side by
  side and never summed. The relevant channel's number is the campaign size.
- **Both funnel views, per channel**: marginal (sums, for stakeholders) and attributed
  (overlaps, for deciding what to fix). One without the other misleads.
- **Lead with CP**, with spend and engagement as explanation — not the reverse.
- **Read `pct_risk_suppressed` beside any CP-by-reachability number.** Every
  `marketable_*` flag requires `not risk_suppressed`, so the "unreachable" cell absorbs
  the delinquent revolvers and can look like the most profitable in the book. On HEBCM,
  holding risk constant collapses that cell's CP from $5.34M to $0.17M.
- **Baseline beside every distribution.** Index vs book = audience share ÷ book share ×
  100. A band holding 40% of the audience is a non-finding if it holds 40% of the book.
- **Medians with means.** Spend and utilisation are heavily right-skewed (HEBCM
  `off_merch_spend_90d` has mean/median = 24). A lone mean gets quoted as typical.
- **Coverage before central tendency.** Null populations are not random — thin-file,
  converted, recently booked. A clean mean on 40% coverage is a statement about the 40%.
- **Wilson intervals** on every rate. Cell sizes span orders of magnitude; small cells'
  rankings are usually not reliable.
- **Engagement is not consent.** "They opened an email once" is never an eligibility
  signal.
- **State the caveats that change the number**: click upper bound, machine-open exclusion,
  survivorship bias in any retrospective cohort (account status is read as of today, not
  as of the anchor), and the as-of date of every attribute.
- **Say what you did not check.** An unverified grain or an unconfirmed bureau definition
  is a caveat, not a silent assumption.

---

## Reference files

| File | Read it for |
|---|---|
| [`references/tables.md`](references/tables.md) | the canonical table catalogue — grain, join keys, verified traps, the suppression-mart defect |
| [`references/reach.md`](references/reach.md) | the six-layer funnel, consent vs reachability, three-sizes rule, holdout design, Braze shipping traps |
| [`references/engagement.md`](references/engagement.md) | metric definitions, the three engagement traps, 30/60/90d windows, channel reality, benchmarks |
| [`references/features.md`](references/features.md) | **the standard feature set**, **contribution profit rules**, feature store deployment status, naming grammar, bureau handling |

## SQL templates

| File | Produces |
|---|---|
| `sql/01_audience_base.sql` | `AUDIENCE_BASE` — the spine, all gates as flags, + grain guard and reconciliation |
| `sql/02_funnel.sql` | **email waterfall · app waterfall** · attributed incidence by channel · **channel matrix** · reachability × engagement grid · `A01`–`A12` sized four ways · CP concentration by channel |
| `sql/03_engagement.sql` | `AUDIENCE_ENGAGEMENT` — 30/60/90d pooled rates with Wilson CIs · account reach · engagement vs **CP** · **push/in-app** · **channel cross-engagement** |
| `sql/04_eda_attributes.sql` | coverage · continuous summaries · banded distributions indexed vs book · **CP deciles with P&L decomposition** · cross-tab · geography |

All four are verified to run end-to-end against `HEBCM` as of 2026-10-21.

## Prior art in `/Users/neil/work`

`sql/shell_audience_shel.sql` (fullest audience build) · `sql/wallet_audience_hebcm.sql`
(verified grain/join notes) · `sql/wallet_baserate_hebcm.sql` (base rates for test sizing)
· `sql/_brand.sql` (brand + message-category resolution) · `sql/ta_active_marketable.sql`
(anti-join construction) · `braze_v2_retl/` (rETL spec, naming standard, QA gates, holdout)
· `braze_engagement_eda.ipynb` and `sections/` (portfolio engagement benchmarks) ·
`shell_audience_eda.ipynb`, `holdout_audience_eda.ipynb`, `krog_emob_deep_dive.ipynb`.

## Connection

Key-pair via `~/.snowflake/config.toml`, no secrets in code.

```bash
SNOW_CONNECTION=default snow sql -f <file>     # role SANDBOX_NEIL_BHATT, warehouse READER_WH
```

In notebooks use the cached `q()` helper (`sections/s01_setup.py`) — it keys a parquet
cache on the SQL hash, so re-running is cheap and editing a query invalidates only that
query. **Push aggregation into Snowflake**; `EMAIL_EVENT` alone is 179M rows / 16 GB.
