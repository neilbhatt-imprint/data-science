# Feature store — `EDW_FEATURES_PRD`

The source of financial-demographic, credit-line, spend and bureau attributes for audience
EDA. All models materialise as **views** over `EDW_PRD` marts — no data is copied, so a
column added upstream needs no backfill.

---

## What is actually deployed (verified 2026-10-18)

`show databases like 'EDW_FEATURES%'` → `_DEV`, `_STG`, `_PREPRD`, `_PRD`.

In **`EDW_FEATURES_PRD`**:

| Schema | View | Status |
|---|---|---|
| `MEMBER` | `FTR_MEMBER__APPLICATION_ATTRIBUTES__STATIC` | ✅ deployed |
| `TRANSACTIONS` | `FTR_TRANSACTIONS__TXN_BEHAVIOR__MONTHLY` | ✅ deployed |
| `TRANSACTIONS` | `FTR_TRANSACTIONS__PAYMENT_BEHAVIOR__MONTHLY` | ✅ deployed |
| `ACCOUNT` | `FTR_ACCOUNT__DPD__MONTHLY` | ❌ in dbt repo, **not in PRD** |
| `ACCOUNT` | `FTR_ACCOUNT__CREDIT_LIMIT_HISTORY__MONTHLY` | ❌ in dbt repo, **not in PRD** |
| `ACCOUNT` | `FTR_ACCOUNT__RECENT_PL__MONTHLY` | ❌ in dbt repo, **not in PRD** |
| `CREDIT_PROFILE` | `FTR_CREDIT_PROFILE__TU_REFRESH__MONTHLY` | ❌ in dbt repo, **not in PRD** |

The dbt models were merged (`c8258be7 Add DS feature store dbt models (#1542)`) but only
`MEMBER` and `TRANSACTIONS` have landed in the PRD database. **For current credit limit,
current DPD, CLI/CLD history, monthly P&L, or refreshed bureau scores you must read the
underlying mart directly** — `01_audience_base.sql` does this where needed. Re-check
before assuming a view is missing; this is the kind of thing that changes.

Falling back means reading the source the view would have read:

| Wanted | Fall back to |
|---|---|
| current credit limit, CLI/CLD events | `MRT_PUBLIC__DIM_CREDIT_PROFILE_CARD_LIMIT_HISTORY` |
| current / max DPD | `MRT_PUBLIC__FCT_CREDIT_SNAPSHOTS_HISTORY` |
| monthly revenue, balance, charge-off | `RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT` |
| refreshed bureau scores | `STG_TU__ACCEPTS`, `MRT_PUBLIC__DIM_APPLICATION_TRANSUNION_ATTRIBUTES` |

---

## Grain and the partial-month trap

Entity key is `credit_line_uuid`, with `product_account_uuid` carried alongside.
`feature_timestamp` is **`last_day(month)`**.

> **The current month's row exists from day 1 and is PARTIAL.** On 2026-10-18 the monthly
> views already carry `feature_timestamp = 2026-10-31`. Anchoring to `max(feature_timestamp)`
> silently gives you a part-month number and makes every month-over-month comparison wrong.
>
> Anchor to the last **complete** month:
> ```sql
> ftr_month as (select last_day(dateadd('month', -1, current_date)) as feature_ts)
> ```

Verified volumes (trailing 2 months): `FTR_TRANSACTIONS__TXN_BEHAVIOR__MONTHLY` 5,527,676
rows / 1,909,117 credit lines; `FTR_TRANSACTIONS__PAYMENT_BEHAVIOR__MONTHLY` 6,093,848 /
2,091,197; `FTR_MEMBER__APPLICATION_ATTRIBUTES__STATIC` 753,811 rows = 753,811 credit lines
(1 row each, safe to join 1:1).

Note the member view covers **753,811 of ~2.28M accounts**. It is built from
`analytics__application_outcomes`, so converted and some legacy accounts are absent.
Check coverage (Output 0 of `04_eda_attributes.sql`) before quoting a mean from it.

---

## The standard feature set — use these unless you have a reason not to

The attributes that recur across the growth-engine, HEB wallet, EMOB, Krogger, habituation
and holdout analyses. Using the same set makes results comparable between studies; every
one of them is on `AUDIENCE_BASE` already under the name in the first column.

**Lead with CP.** It is the northstar, so it is the ranking column; spend and engagement
are explanatory.

### Northstar — contribution profit

| Column | Window | Source |
|---|---|---|
| `cp_1mo` | last 1 closed month | `RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT.CONTRIBUTION_PROFIT` |
| `cp_3mo` | trailing 3 closed months | ″ |
| `cp_6mo` | trailing 6 closed months | ″ |
| `cp_life` | every month since book | ″ |
| `cp_per_month_6mo`, `cp_per_month_life` | tenure-normalised | derived |
| `cp_positive_6mo` | sign flag | derived |
| `cp_months_observed`, `missing_cp` | coverage | derived |
| `net_revenue_6mo`, `interest_fee_rev_6mo`, `interchange_6mo`, `rewards_cost_6mo`, `net_charge_off_6mo`, `servicing_cost_6mo`, `gross_profit_6mo` | CP decomposition | ″ |

See **Contribution profit** below for the three rules that make these numbers defensible.

### Spend and transaction behaviour

| Column | Notes |
|---|---|
| `spend_30d` / `spend_60d` / `spend_90d` / `spend_life` | true day-windows, from `ANALYTICS__TRANSACTIONS`; purchases are negative so spend is `-sum(AMOUNT)` |
| `txns_30d` / `txns_60d` / `txns_90d` / `txns_life` | settled purchases only (`IS_SETTLED_PURCHASE`) |
| `on_merch_spend_90d` / `off_merch_spend_90d` | use `IS_ON_MERCHANT`; `ON_OFF_MERCHANT_INDICATOR` is broken |
| `on_merch_txns_90d` / `off_merch_txns_90d` | the off-merchant split is the commercially load-bearing one |
| `off_merchant_status` | `NO_OFF_MERCHANT` / `OCCASIONAL` / `HABITUAL_OFF_MERCHANT` |
| `last_purchase_at` | dormancy anchor |

### Credit line and payment behaviour

| Column | Notes |
|---|---|
| `credit_limit_orig` | **origination-time**, not current |
| `apr_orig` | ″ |
| `utilization` | heavily skewed; can be negative and can exceed 1. Band it |
| `is_revolver`, `is_partial_payer`, `has_autopay` | current-month flags |
| `days_past_due`, `max_dpd_12mo` | |
| `revolver_rate_3mo` | |
| `principal_balance_latest` | from the CP table, latest closed month |

### Financial demographics

| Column | Notes |
|---|---|
| `consumer_age` | clipped to 18–99 |
| `geo_state`, `geo_zip3` | |
| `vantage_orig` | Vantage 4 at origination; **1–299 are sentinels, reject them** |
| `spend_propensity` | model score |
| `fpf_orig`, `aegis_pd_orig` | fraud / PD model scores |
| `tenure_band`, `account_age_months` | |
| `is_converted_cardholder` | de-novo vs conversion — a confound in almost every comparison |

### Reach and engagement — email

`consented_email` · `deliverable_email` · `marketable_email` · `engagement_state_email` ·
`human_open_recency_days` · `click_recency_days` · `email_delivered_life` ·
`hard_bounces_life` · `last_unsub_at`

### Reach and engagement — app

`marketable_push` · `marketable_inapp` · `deliverable_push` · `deliverable_inapp_30d/90d/12m` ·
`engagement_state_app` · `app_active_12m` · `app_events_30d/90d` ·
`push_sends_30d/90d/180d` · `push_opens_30d/90d` · `push_open_recency_days` ·
`last_uninstall_at` · `iam_impressions_90d` · `iam_clicks_90d`

### Product state and offers

`IS_CARD_IN_DIGITAL_WALLET` · `activation_status` · `offers_live` · `offers_assigned_90d` ·
`offers_accepted_90d` · `offers_completed_life` · `offers_rejected_life`

Offers are the usual **confound** when comparing spend or CP across audiences: an audience
holding more live offers will out-perform one that does not, for reasons unrelated to your
intervention. Carry `offers_live` in any comparison you intend to attribute.

### Risk

`risk_suppressed` · `sup_high_fpf` · `sup_delinquent_6m` · `sup_pending_dispute_6m` ·
`sup_rejected_dispute_6m` · `sup_bad_payments_6m` (⚠️ no-op, see `tables.md`) ·
`sup_proactive_cld_90d`

---

## Contribution profit — the northstar

Source: `EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT`.
Grain **verified unique on `(PRODUCT_ACCOUNT_UUID, ACTIVITY_MONTH)`** — 25,265,039 rows =
25,265,039 distinct pairs, 2,063,526 accounts, 2022-04 → 2026-10. `ACTIVITY_MONTH` is
**TEXT `'YYYY-MM'`**, not a date.

Carries the whole P&L, not just the bottom line: `GROSS_REVENUE`, `NET_REVENUE`,
`NET_INTEREST_AND_FEE_REVENUE_ON_LOANS`, `NET_INTERCHANGE_FEE`,
`MERCHANT_DISCOUNT_REVENUE`, `REWARDS_ROYALTY_COST`, `NET_CHARGE_OFF`, `SERVICING_COST`,
`COLLECTION_COST`, `TRANSACTION_COST`, `COST_OF_SALES`, `CONTRIBUTION_PROFIT`,
`GROSS_PROFIT` — plus balances and `IS_REVOLVER`.

### Three rules

**1. Anchor to the last CLOSED income statement, never `max(ACTIVITY_MONTH)`.**

> The current month is present with a **populated `CONTRIBUTION_PROFIT`** but
> `IS_INCOME_STATEMENT_AVAILABLE = false` on **every row**. Verified for 2026-10: **0 of
> 2,063,526 rows available, yet CP sums to +$1.80M.** The number looks entirely real.
>
> ```sql
> where IS_INCOME_STATEMENT_AVAILABLE and IS_INCLUDED_REPORTING
> ```
>
> On 2026-10-21 the correct anchor is **2026-09**. `01_audience_base.sql` resolves and
> prints it; check the printed value against the month you think you are reporting.

**2. The windows are months, not days.** CP is monthly, so true trailing 30/90/180-**day**
CP does not exist in this source. `cp_1mo` / `cp_3mo` / `cp_6mo` are the month-grain
realisations and are named in months so nobody quotes them as day-windows. If a true
30-day CP is required, say it is unavailable rather than approximating silently.

**3. CP is net and can be negative — and usually is, for a lot of the book.** On the HEBCM
mailable book, **142,415 accounts (60%) have 6-month CP ≤ 0, totalling −$7.79M**. An
audience can be large, engaged, high-spend *and* value-destroying. Consequences:

- Always report the **sign distribution** (`pct_cp_positive`), not just a mean.
- **Report the median with the mean.** On HEBCM, `cp_6mo` mean is +$70.62 while the median
  is **negative** — the mean is carried by a thin profitable tail.
- Carry the **decomposition**. CP alone is a verdict with no explanation; `rewards_cost`
  vs `interest_fee_rev` vs `net_charge_off` is what tells you whether an audience is
  unprofitable because it is subsidised, inactive, or defaulting — and those need
  different interventions.
- **`cp_life` favours tenure.** A 3-month-old account cannot have 12 months of CP, so
  ranking on `cp_life` ranks old accounts top for no good reason. Use `cp_per_month_6mo`
  when audiences differ in tenure.
- **Nulls are not zeros.** `missing_cp` means no closed income statement for that account
  (too new, or out of reporting scope). `01_audience_base.sql` deliberately does **not**
  coalesce CP to 0 — doing so parks every unmeasured account at zero and flatters any
  audience skewed toward new accounts. HEBCM: 2,801 of 235,675 (1.2%).

**4. Watch the gate-order artifact when crossing CP with reachability.** Every
`marketable_*` flag requires `not risk_suppressed`, and risk-suppressed accounts are
disproportionately delinquent revolvers who generate interest revenue. So the
"unreachable" cell can look like the most profitable in the book. On HEBCM the `neither`
channel cell is **74.9% risk-suppressed**, and holding risk constant its CP collapses from
**$5.34M to $0.17M** and its median CP from **+$13.92 to −$5.25**. Always read
`pct_risk_suppressed` beside any CP-by-reachability number.

### Do not use `ftr_account__recent_pl__monthly` as a shortcut

Besides not being deployed to PRD, it filters
`not is_converted_cardholder and is_public_program and channel <> 'conversion'` and applies
a **2-month lag** to every column. On a conversion-heavy brand (SHEL, HEBCM) that drops
most of the book. Read the report table directly.

---

## Column naming — five segments, no exceptions

```
{entity}__{metric}__{stat}__{window}__{cadence}
```

| Segment | Values |
|---|---|
| entity | `credit_line`, `consumer` |
| metric | `principal_balance`, `vantage_score`, `off_merch_spend`, `tu_bc34s`, … |
| stat | `value`, `avg`, `sum`, `max`, `count`, `flag`, `ratio`, `delta` |
| window | `lag_1mo`, `lag_2mo`, `roll_3mo`, `roll_12mo`, `roll_30d`, `roll_90d`, `roll_180d`, `lifetime`, `static`, `latest`, `current` |
| cadence | `monthly`, `static` |

`latest` means "most recent event, which may be months ago" — not "current". `static`
means "at origination / booking time". Those three are easy to conflate and the difference
decides whether a number is a state or a history.

---

## The attributes worth putting in an audience EDA

### Spend and velocity — `FTR_TRANSACTIONS__TXN_BEHAVIOR__MONTHLY`

On/off-merchant × {1mo, 30d, 90d, 180d, lifetime} × {amount, count}, plus
`credit_line__active_days__count__roll_1mo__monthly`.

```
credit_line__net_txn_spend__sum__roll_30d__monthly
credit_line__net_txn_spend__sum__roll_90d__monthly
credit_line__off_merch_spend__sum__roll_90d__monthly
credit_line__off_merch_txn__count__roll_90d__monthly
credit_line__net_txn_spend__sum__lifetime__monthly
```

**Why off-merchant spend is the commercially load-bearing split for a co-brand card:**
wallet provisioning raises the share making ≥3 settled purchases per month by **+10.3pp
off-merchant against +5.5pp on-merchant** (difference-in-differences, adders vs non-adders).
An independent cross-lagged estimate agrees: `wallet → off-merchant spend` (+7.99pp)
**replicates in 10/10 brands**, while `wallet → on-merchant spend` **fails replication**
(4/10 brands, brand median +0.00pp). For a co-brand card, the action pays off mostly
*away* from the partner's own stores — which is usually not what the partner expects to
hear, so bring the replication counts.

### Payment behaviour and utilisation — `FTR_TRANSACTIONS__PAYMENT_BEHAVIOR__MONTHLY`

```
credit_line__utilization__ratio__current__monthly
credit_line__revolver__flag__current__monthly
credit_line__partial_payer__flag__current__monthly
credit_line__autopay__flag__current__monthly
credit_line__days_past_due__value__current__monthly
credit_line__days_past_due__max__roll_12mo__monthly
credit_line__revolver_rate__avg__roll_3mo__monthly
credit_line__statement_payments__count__roll_3mo__monthly
```

Utilisation is the most skewed attribute in the set — on HEBCM mean 0.27 against median
0.08 (**mean/median 3.4**) and it takes **negative** values (credit balances, observed
min −0.95) and values **above 1** (observed max 2.74). Band it; never report its mean
alone, and decide deliberately whether negatives belong in your "0%" band.

### Financial demographics at origination — `FTR_MEMBER__APPLICATION_ATTRIBUTES__STATIC`

```
credit_line__card_limit__value__static__static        -- credit line at origination
credit_line__card_apr__value__static__static
credit_line__vantage_score__value__static__static     -- Vantage 4
credit_line__spend_propensity__value__static__static  -- model score
credit_line__fpf__value__static__static               -- first-party fraud
credit_line__tpf__value__static__static               -- third-party fraud
credit_line__aegis_pd__value__static__static          -- probability of default
credit_line__rt__value__static__static
credit_line__address_state__value__static__static
credit_line__converted_cardholder__flag__static__static
```

**Vantage 4: values 1–299 are sentinel / no-score, not real scores.** Reject them
(`iff(score between 300 and 850, score, null)`) or they drag every mean down. The HEBCM
book shows an observed min of 4.

These are **origination-time** values. An account booked 42 months ago has a 42-month-old
credit limit and score here. For *current* values use the mart fallbacks above. Mixing the
two in one table without labelling the as-of is a common and hard-to-spot error.

### Bureau attributes — handle with care

~50 TransUnion **EADS142** credit characteristics (`tu_bc34s`, `tu_re33s`, `tu_agg901`,
`tu_g001s`, `tu_in01s`, `tu_paymnt01`, …) in both the static and refresh models.

> **Do not invent business names for these.** The dbt docblocks are placeholders
> ("Credit characteristic value from the TransUnion EADS142 attribute set (characteristic
> `BC34S`)") — nobody in this repo has mapped the codes to meaning, units, or direction.
>
> Observed ranges on the HEBCM book warn you off guessing: `BC34S` maxes at **140** (so it
> is a rate or an index, not dollars), `RE33S` runs to **2,495,973** (dollars), and `G001S`
> is **0 for almost everyone** (mean 0.13, p50 0, max 23). An alias like
> `tu_revolving_balance` would be a guess presented as a fact.
>
> Carry them under their raw codes. **Before any of them goes in a deck, get the EADS142
> data dictionary from Risk and confirm definition, units and direction.** Several are
> also adverse-action-relevant, which is a compliance question, not just an analytical one.

---

## Two-repo split

- **`lighthouse`** owns SQL logic, dbt lineage/tests/CI, feature descriptions
  (`models/features/`, `models/docs/features.md`).
- **`data_science_snowflake`** owns ML metadata (dtype, `adverse_action`, `pii`) and
  FeatureView registration (`feature_store/definitions/*.yml`,
  `scripts/deploy_feature_views.py`).

Adding a feature means a column in an existing grouped model, not a new model — grouping
rule is **same entity + same grain + same source tables → one view**.

## Why Braze still reads a feeder, not these views

Relevant if you are shipping an audience rather than analysing one:

- Braze CDI keys on `updated_at` for incremental pulls. These are plain views over marts
  with **no materialised change timestamp**, so every pull would be a full scan.
- The attribute store's change detection is what keeps Braze write volume sane.

**Feature views are the *source*; the feeder is the *adapter*; the attribute store is the
*interface*.** See `/Users/neil/work/braze_v2_retl/01_architecture_and_retl_spec.md`.
