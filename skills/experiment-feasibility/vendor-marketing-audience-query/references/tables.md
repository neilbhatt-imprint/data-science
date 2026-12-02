# Canonical table catalogue

Use these. Anything not on this list needs a reason.

Every row states the **grain**, because the single most common defect in this work is a
dimension that fans out an account-grain query and silently inflates every count
downstream. Grain claims here were verified against row counts, not assumed.

---

## 0. House Snowflake conventions

**This skill inherits the `data-onboarding` skill** (`imprint-skills` marketplace, team:
data — "Best practices and rules for querying Snowflake data tables"). Load it for any
Snowflake question outside the tables catalogued here. Its rules, applied throughout:

| Rule | Where it shows up here |
|---|---|
| **`READER_WH` for all read queries** | every template opens with `use warehouse READER_WH` |
| **Never `DELETE`/`UPDATE` without a `WHERE`** | templates only `create or replace transient table` in the sandbox; nothing mutates `EDW_PRD` |
| **`LIMIT` while exploring** | the templates' final outputs are aggregates and need none; add `LIMIT` to any ad-hoc probe you write alongside them |
| **Filter test records: `is_test_account = false`** | applied in `universe`, `txn`, and the CP CTE |
| **`MRT_PUBLIC__DIM_APPLICATIONS` ↔ `DIM_PRODUCT_ACCOUNTS` join on `application_uuid`** | used for the FPF lookup |
| **`book_date_est` ≡ `application_approved_at_est`** | tenure is computed off `BOOK_DATE_EST` |

### `MRT_PUBLIC__FCT_TRANSACTIONS` house rules

Per `data-onboarding`, when you read this table directly:

```sql
where is_stmt_pseudo_txn = false                      -- exclude pseudo transactions
  and transaction_type = 'TRANSACTION'                -- gross transactions
  and transaction_status = 'CONFIRMED'
-- and multiply amount by -1
```

**Two transaction tables, and they are not interchangeable.** The templates read
`ANALYTICS__TRANSACTIONS` for brand-scoped spend because it carries
`IS_SETTLED_PURCHASE`, `IS_ON_MERCHANT` and `MERCHANT_COMBNAME` directly, which is the
cleaner predicate set for audience work. `MRT_PUBLIC__FCT_TRANSACTIONS` is the
portfolio-wide table and is the right one for disputes, payments, and anything
cross-brand — and there the pseudo-txn and status filters above are mandatory. The `× -1`
sign convention applies to both.

---

## 1. Spine — the account universe

| Table | Grain | Use for |
|---|---|---|
| `EDW_PRD.MARTS.MRT_PUBLIC__DIM_PRODUCT_ACCOUNTS` | **1 row per `PRODUCT_ACCOUNT_UUID`** (2,278,217 rows / 2,278,217 distinct) | the audience universe, brand, status, book date, wallet/convert flags |
| `EDW_PRD.ANALYTICS.ANALYTICS__PROFILES` | 1 row per `CONSUMER_UUID` | age, state, zip, `IS_OPT_OUT` |
| `EDW_PRD.MARTS.MRT_PUBLIC__DIM_APPLICATIONS` | 1 row per `APPLICATION_UUID` | `FPF_MODEL_SCORE`, application-time attributes |
| `EDW_PRD.MARTS.MRT_PUBLIC__FCT_CREDIT_SNAPSHOTS` | **exactly 1 row per credit line** (1,961,148 / 1,961,148) | current credit-line state, joins 1:1 |

**`PRODUCT_ACCOUNT_UUID` is the grain of all marketing work**, because it is Braze's
`external_id`. A consumer with three cards is three Braze profiles and three rows. Never
collapse to `CONSUMER_UUID` without writing down the collapse rule.

### Brand scoping

- `MERCHANT_SHORTNAME` — the program code: `HEB`, `CM`, `SHEL`, `CBH`, `CB2`, `BB`, `EB`,
  `BOOK`, `FTCH`, `RAK`, `WGR`, `TA`, `HICV`, `HH`, `FANS`, `APHN`, `KROG`.
- `MERCHANT_COMBNAME` — the **brand**, when two programs are commercially one brand.
  `HEBCM` = `HEB` + `CM`. Use COMBNAME for brand-level audiences or you will ship half an
  audience.
- `TA` (Turkish Airlines) is `THY` in the Braze program vocabulary. The crosswalk lives in
  `/Users/neil/work/sql/_brand.sql`.
- `KROG` is an **umbrella over 19 Kroger banners**. Kroger's own marketing is organised by
  banner, so a "Kroger" audience is less useful to them than one naming Fred Meyer, King
  Soopers, Ralphs. Banner lives in `BRAZE__EVENT_STORE.MERCHANT_KEY` and is only
  observable **after booking** — the applicant-side source (the CID `_b:` token) is
  populated on ~0.3% of applications. Harris Teeter runs a **separate fiscal calendar**
  (FY2026 starts 2026-01-28), so any period-over-period cut must exclude it or handle it.

---

## 2. Suppression — who we must not mail

### `EDW_PRD.MARTS.MRT__DAILY_MARKETING_SUPPRESSION_FLAGS` ← **canonical, use this**

Grain: **1 row per `(PRODUCT_ACCOUNT_UUID, AS_OF_DATE)`** — verified 1,858,145 rows =
1,858,145 distinct accounts on today's date. Rebuilt daily. ~25 days of `AS_OF_DATE`
history retained (47.4M total rows), so point-in-time works recently and not historically.

`IS_GLOBALLY_SUPPRESSED` is the verdict. **10.15% of the portfolio** is suppressed today.
The per-reason flags let the funnel attribute each drop:

| Column | Rule |
|---|---|
| `IS_HIGH_FPF_SCORE` | `FPF_MODEL_SCORE > 0.115` |
| `HAS_DELINQUENCY_LAST_6M` | delinquent principal balance in trailing 6m |
| `HAS_PENDING_DISPUTE_LAST_6M` / `HAS_REJECTED_DISPUTE_LAST_6M` | dispute transactions |
| `HAS_BAD_PAYMENT_LAST_6M` | ⚠️ **broken — see below** |
| `HAS_PROACTIVE_ONE_TIME_CLD_LAST_90D` | proactive credit-line decrease |

This mart **replaces** the hand-rolled six-CTE suppression gate that appears in
`sql/wallet_audience_hebcm.sql` and `sql/ta_active_marketable.sql`. Those remain correct
history; do not copy them forward.

> #### ⚠️ Verified defect: `HAS_BAD_PAYMENT_LAST_6M` is a no-op
>
> It fires on **2 accounts out of 1,858,145** portfolio-wide (and only 70 accounts have any
> populated `DISTINCT_BAD_PAYMENT_DATES_LAST_6M` at all). Cause: the rule keys on
> `PRODUCT_ACCOUNT_UUID`, which is populated on only **10.8%** of PAYMENT rows in
> `MRT_PUBLIC__FCT_TRANSACTIONS` (699,944 of 6,493,448 in the trailing 6 months), whereas
> `CREDIT_LINE_UUID` is populated on **100%**.
>
> This is the same bug the legacy `wallet_audience_hebcm.sql` diagnosed and corrected
> locally; the mart inherited the uncorrected version. Re-keyed correctly the rule catches
> **5,496 credit lines**. If repeated rejected payments matter to your audience, add:
>
> ```sql
> bad_payments_6m as (
>     select CREDIT_LINE_UUID
>     from EDW_PRD.MARTS.MRT_PUBLIC__FCT_TRANSACTIONS
>     where IS_PAYMENT = true
>       and TRANSACTION_STATUS = 'REJECTED'
>       and CREATED_AT_EST >= dateadd('month', -6, current_date)
>     group by CREDIT_LINE_UUID
>     having count(*) > 2        -- 5,496 credit lines
> )
> ```
>
> Materiality is small for most audiences, but the rule is **silently not working**, which
> is worse than being absent. Worth filing against the mart owner.

### Partner-specific suppression

`EDW_PRD.EXPORTS.SERVICE_KROG__MARKETING_SUPPRESSION`,
`EDW_PRD.EXPORTS.SERVICE_SHEL__SUPPRESSION`,
`EDW_PRD.EXPORTS.ACXIOM_EMAIL_SUPPRESSION_LIST`, `EDW_PRD.EXPORTS.POSTIE_SUPPRESSION`.
These are **contractual partner suppressions, additive to the global list**. Check whether
the brand you are working has one before sizing anything you intend to ship.

---

## 3. Consent — who we are allowed to mail

### `EDW_PRD.MARTS.MRT_DO_NOT_CONTACT__CHANNEL_COMPILATION`

> **Grain trap.** Unique on **neither** `CONSUMER_UUID` **nor** `CREDIT_LINE_UUID`:
> 138,611 rows across 133,622 consumers and 30,399 credit lines. **You must pre-aggregate
> with `BOOLOR_AGG` before joining**, or you fan out the account grain. This is the single
> most common cause of inflated audience counts in this codebase.

Columns: `EMAIL_GENERAL`, `EMAIL_COLLECTIONS`, `SMS_GENERAL`, `SMS_COLLECTIONS`,
`PHONE_GENERAL`, `PHONE_COLLECTIONS`, `IS_NETTEL_CEASE_AND_DESIST`, plus numeric
per-vendor counters `BRAZE`, `NETTEL`, `TRUE_ACCORD`, `QUANTA`, `TWILIO`, `AGENT`,
`CONVERSION`.

Use the `_GENERAL` columns for marketing. `_COLLECTIONS` governs servicing and a
collections block is **not** a marketing block.

### Channel consent is independent — and `BRAZE` is an email column

**An email opt-out suppresses email only.** It does not suppress push or in-app. Only two
signals cross every channel:

| Signal | Scope | Verified |
|---|---|---|
| `ANALYTICS__PROFILES.IS_OPT_OUT` | global marketing opt-out | 87 accounts on the HEBCM book |
| `IS_NETTEL_CEASE_AND_DESIST` | legal directive, genuinely cross-channel | 1,420 rows, of which **1,332 carry no email block at all** |

> **`BRAZE` is NOT a platform-level block — do not gate push on it.** It is binary (0/1)
> and a **strict subset of `EMAIL_GENERAL`**: of 121,915 rows with `BRAZE > 0`, **zero**
> lack `EMAIL_GENERAL` and **zero** co-occur with an SMS block. It tags the email
> suppression's source/sync path. Treating it as platform-wide makes the email opt-out
> suppress push by the back door.
>
> Measured cost of getting this wrong on HEBCM: it hid **8,249 accounts** that are
> legitimately reachable in-app (5,812 push-capable, 7,123 in-app) and under-reported the
> app-only pool by **3.5x** — 3,347 against the true 11,596.

`is_opt_out` and `dnc_email` are **different things** and both are needed: on HEBCM there
are 87 global opt-outs against 11,158 email-channel blocks, overlapping on only 23.

`ANALYTICS__PROFILES.IS_OPT_OUT` is the account-holder-level marketing opt-out and is
separate from the DNC compilation. Check both.

---

## 4. Engagement — inbound Braze

| Table | Grain | Rows |
|---|---|---|
| `CONSUMER_PRD.BRAZE.EMAIL_EVENT` | one row per event | 179M / 16 GB |
| `CONSUMER_PRD.BRAZE.PUSH_NOTIFICATION_EVENT` | one row per event | |
| `CONSUMER_PRD.BRAZE.SMS_EVENT` | one row per event | pilot scale |
| `CONSUMER_PRD.BRAZE.CANVAS` / `CAMPAIGN` / `CANVAS_TAG` / `CAMPAIGN_TAG` | program dimension | |

**Aggregate in Snowflake. Never pull these to pandas before they are compact.**

See `engagement.md` for metric definitions and the three traps that change every number.

### The two external-ID spaces — do not mix them

| Direction | Table | `external_id` means |
|---|---|---|
| **Inbound** (engagement) | `CONSUMER_PRD.BRAZE.*_EVENT.EXTERNAL_USER_ID` | `consumer_uuid` |
| **Outbound** (CDI) | `EDW_PRD.BRAZE_INTEGRATION.BRAZE__*_STORE.EXTERNAL_ID` | `product_account_uuid` |

Verified: 1,331,655 inbound matches on `consumer_uuid` vs **0** on `product_account_uuid`,
every month 2025-01 → 2026-09. The namespaces are disjoint, so using the wrong one returns
zero rows **with no error**.

### `EDW_PRD.BRAZE_INTEGRATION.BRAZE__EVENT_STORE` is current-state, not an event log

`unique_key = (external_id, event_name)` — it keeps only the latest row per pair. **Never
use it for sequencing, recency, or repeat-event logic.** Assert
`rows == distinct(external_id, event_name)` if you need to convince a reader. Same for
`BRAZE__ATTRIBUTE_STORE` on `(external_id, field_name)`.

---

## 5. Spend and transactions

| Table | Use for |
|---|---|
| `EDW_PRD.ANALYTICS.ANALYTICS__TRANSACTIONS` | brand-scoped spend; has `IS_SETTLED_PURCHASE`, `IS_ON_MERCHANT`, `MERCHANT_COMBNAME` |
| `EDW_PRD.MARTS.MRT_PUBLIC__FCT_TRANSACTIONS` | portfolio-wide transactions, disputes, payments |
| `EDW_PRD.REPORTS.RPT_PUBLIC__FCT_DAILY_ACCOUNT_TRANSACTIONS` | pre-built rolling windows (feeds the feature store) |
| `EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT` | revenue, balance, charge-off |
| `EDW_PRD.REPORTS.RPT_PUBLIC__FCT_LOAN_TAPE` | delinquency by `ACTIVITY_DATE` |

Rules that change the numbers:

1. **Purchases are stored with a NEGATIVE amount.** Spend is `-sum(AMOUNT)`.
2. **`IS_SETTLED_PURCHASE`** is the only correct "did they spend" predicate — it excludes
   auths, payments, interest, fees, rewards, disputes and charge-offs.
3. **`ON_OFF_MERCHANT_INDICATOR` is broken. Use `IS_ON_MERCHANT`.**
4. Always `and not coalesce(IS_TEST_ACCOUNT, false)`.

---

## 6. Mobile / app events

`EDW_PRD.MARTS.MRT_PUBLIC__FCT_MOBILE_EVENTS` — one row per event.

> **Join-key trap.** `PRODUCT_ACCOUNT_UUID` is **NULL on 100%** of rows (all 39,272,547 of
> them for `merchant_card_in_wallet`). Join on **`(CONSUMER_UUID, PRODUCT_UUID)`**, which
> is the natural key of a product account anyway.

**App reachability is a first-class gate for any in-app call-to-action.** On the HEBCM
wallet test it mattered more than demographics: a **3.6x** spread on the 90-day conversion
rate within the under-65 group (1.931% app-active vs 0.540% not) against **2.2x** for age
overall. If the action can only be completed in the app, carry `app_active_12m`.

### State events vs action events are not interchangeable

| Event | Kind | Scale | Use for |
|---|---|---|---|
| `merchant_card_in_wallet` | **state** — re-fires while the card sits in the wallet | 39.8M events / 472,502 consumers | "is the card in a wallet" → defines audiences |
| `add_to_wallet_succeeded` | **action** — fires once on provisioning | 432,258 events / 328,996 consumers | "did they provision in this window" → the outcome / endpoint |
| `add_to_wallet_clicked` | attempt | | funnel |
| `add_to_wallet_failed` | error | | funnel |
| `wallet_not_now_clicked_modal`, `multi_wallet_not_now_clicked_modal` | explicit decline | | funnel |

Using the state event as an outcome, or the action event to define "already has it", both
give wrong answers. "Not provisioned as of an anchor date" requires **neither** to have
fired before it.

---

## 6b. The app marketing channel

| Table | Grain | Rows | Use for |
|---|---|---|---|
| `CONSUMER_PRD.BRAZE.PUSH_NOTIFICATION_EVENT` | one row per event | 10,901,626 | push reach and response |
| `CONSUMER_PRD.BRAZE.IN_APP_MESSAGE_EVENT` | one row per event | 717,980 | in-app message reach |
| `CONSUMER_PRD.BRAZE.UNINSTALL_EVENT` | one row per event | 111,398 | revokes push capability |
| `CONSUMER_PRD.BRAZE.DEVICE` | device dimension | 1,276,854 | **not usable for reachability** |

Join key is `EXTERNAL_USER_ID` = `consumer_uuid`, same as email.

### Push is not email with a different noun

| | Email | Push |
|---|---|---|
| events | Send, **Delivery**, Open, Click, Unsubscribe, MarkAsSpam, Bounce, SoftBounce | Send, Open, Bounce, Abort |
| rate denominator | **Delivery** | **Send** — there is no Delivery event |
| click signal | yes | **none exists** |
| machine-open problem | 58% of opens | none — Open requires the app to process a real tap |
| suppressed by `dnc_email` | yes | **no — channel consent is independent** |

Verified portfolio volumes: Send 10,441,042 · Open 437,699 · Bounce 18,535 · Abort 4,350.

**A push open rate and an email open rate are not comparable.** Never put them in one
column.

### There is no push-subscription table

`CONSUMER_PRD.BRAZE.DEVICE` is a device-model dimension — `id`, `device_model`,
`os_version`, `platform` — with **no user key and no push-enabled flag**. So push
capability has to be inferred from an **observed send**: if Braze delivered a push to this
user in the last 180 days, a valid token existed. That is *evidence*, not a consent
record, and it **under-counts** anyone push-capable who has not been targeted lately.
State that limitation whenever push reach is quoted.

`UNINSTALL_EVENT` revokes capability — but compare it against the last push send rather
than testing for existence, because a reinstall produces a newer send and makes the
uninstall stale.

### In-app message "clicks" are not clicks

Portfolio-wide: **369,599 impressions against 348,330 clicks** — a ~94% rate that is not
credible as engagement. Braze counts any button interaction, **including the dismiss
button**, as a Click. Use IAM **impressions** for reach; treat IAM clicks as interactions,
not intent, and never compute a CTR from them.

### App activity gates in-app, not push

Push reaches a closed app; an in-app message can only be seen by someone who opens the
app. Two different gates, hence `deliverable_push` and `deliverable_inapp_*` as separate
flags rather than one "app reachable". App activity comes from
`MRT_PUBLIC__FCT_MOBILE_EVENTS` (see §6).

---

## 6c. Contribution profit — the northstar metric

`EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT`

Grain **verified unique on `(PRODUCT_ACCOUNT_UUID, ACTIVITY_MONTH)`** — 25,265,039 rows =
25,265,039 distinct pairs, 2,063,526 accounts, 2022-04 → 2026-10. `ACTIVITY_MONTH` is
**TEXT `'YYYY-MM'`**, not a date. Carries the full P&L, not just `CONTRIBUTION_PROFIT`.

> **Trap, and a dangerous one.** The current month is present with a **populated**
> `CONTRIBUTION_PROFIT` while `IS_INCOME_STATEMENT_AVAILABLE = false` on **every row** —
> verified 2026-10: 0 of 2,063,526 available, yet CP sums to **+$1.80M**. The number looks
> completely real, so `max(ACTIVITY_MONTH)` silently mixes an unclosed month into the
> northstar. Always filter `IS_INCOME_STATEMENT_AVAILABLE and IS_INCLUDED_REPORTING` and
> anchor to the last closed month.

Full handling rules — window semantics, negative CP, the tenure bias in `cp_life`, the
gate-order artifact when crossing CP with reachability — are in
[`features.md`](features.md#contribution-profit--the-northstar).

---

## 6d. Offers — campaign eligibility and the usual confound

Flagged by `data-onboarding` as "crucial for marketing campaign performance".

| Table | Grain | Rows |
|---|---|---|
| `EDW_PRD.MARTS.MRT_PUBLIC__DIM_OFFER_CONFIGS` | 1 row per `OFFER_CONFIG_UUID` | offer definitions, goal/threshold amounts, promo term |
| `EDW_PRD.MARTS.MRT_PUBLIC__FCT_OFFERS` | **1 row per `OFFER_UUID`** — 37,556,322 rows across 1,456,530 accounts (~26 per account) | one row per account-offer assignment |

> **Grain trap.** ~26 offers per account, so `FCT_OFFERS` **must** be pre-aggregated before
> joining to an account-grain audience. Joining it raw multiplies your audience by 26.

Start from `DIM_OFFER_CONFIGS` and join to `FCT_OFFERS` on `OFFER_CONFIG_UUID` to see
which account is in which offer. Offer **duration** = `CREATED_AT_EST` from `FCT_OFFERS`
plus the offer length from `DIM_OFFER_CONFIGS` (`FCT_OFFERS` also carries `EXPIRES_AT_EST`
directly).

`OFFER_STATUS`: `EXPIRED` (30.2M) · `REJECTED` (3.08M) · `INACTIVE` (1.89M) ·
`IN_PROGRESS` (1.66M) · **NULL (382,149)** · `COMPLETED` (305,034) · `CRITERIA_MET`
(21,602) · `UNKNOWN` (2,933). **Count statuses explicitly rather than using `NOT IN`** —
the NULL arm would be silently dropped.

`OFFER_TYPE`: `PERCENTS` (32.1M) · `SPEND` (3.80M) · `BOOSTED` (968k) · NULL (453k) ·
`CLO_MATCHED_AUTH_ACTION` · `BALANCE_TRANSFER` · `APPLICATION_APPROVED_ACTION` ·
`REFERRAL` · `STREAK_PERIOD`.

**Offers are the standard confound** in any audience spend or CP comparison: an audience
holding more live offers out-performs one that does not, for reasons unrelated to your
intervention. Carry `offers_live` in anything you intend to attribute.

---

## 7. Feature store — `EDW_FEATURES_PRD`

See `features.md`. Short version: **only `MEMBER` and `TRANSACTIONS` are deployed to PRD**
today. `ACCOUNT` and `CREDIT_PROFILE` exist in the dbt repo but are not in the database.

---

## 8. Known-good reference SQL in this repo

| File | What it is the best example of |
|---|---|
| `/Users/neil/work/sql/shell_audience_shel.sql` | the fullest audience build: risk + consent + Braze engagement + bureau, all as independent flags |
| `/Users/neil/work/sql/wallet_audience_hebcm.sql` | grain/join notes verified against the data; the legacy suppression gate |
| `/Users/neil/work/sql/wallet_baserate_hebcm.sql` | organic base rates for sizing a test; multi-anchor stability check |
| `/Users/neil/work/sql/_brand.sql` | brand + message-category resolution, reusable CTE block |
| `/Users/neil/work/sql/ta_active_marketable.sql` | anti-join construction for a marketable list, and why hand-negating is a trap |
| `/Users/neil/work/braze_v2_retl/` | the rETL architecture, naming standard, QA gates, holdout design |
