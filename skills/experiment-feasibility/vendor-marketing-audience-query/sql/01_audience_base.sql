-- =====================================================================================
-- CANONICAL MARKETING AUDIENCE BASE
-- Template. Edit the `params` CTE and the brand filter in `universe`, nothing else.
--
-- Grain: ONE ROW PER PRODUCT_ACCOUNT_UUID. This is Braze's `external_id` grain, so an
--        audience built here can be shipped as-is. A consumer with three cards is three
--        rows. Never collapse to consumer_uuid without a documented rule.
--
-- Design rule, non-negotiable: every gate is carried as a FLAG, never pre-filtered. The
-- funnel report (02_funnel.sql) needs the suppressed rows present in order to attribute
-- the drop to a reason. Filtering here destroys the waterfall and you cannot get it back.
--
-- Layer order (each answers a different question -- do not merge them):
--   1. universe        can we mail this account at all (open, booked, real)
--   2. risk            should we mail it (credit/fraud suppression)   <- house standard
--   3. consent         are we allowed to mail it (opt-out, DNC)
--   4. deliverable     will the message arrive (address present / push token / app open)
--   5. attention       will anyone read it (human open/click/push-open recency)
--   6. value           is it worth mailing (spend, credit line, bureau, offers)
--
-- Layers 4 and 5 are evaluated SEPARATELY FOR EMAIL AND FOR APP. They are different
-- channels with different gates, different denominators and almost no overlap in failure
-- mode -- an account can be perfectly deliverable on email and completely unreachable
-- in-app, and the two populations have to be sized independently. See 02_funnel.sql.
--
-- House Snowflake conventions (per the `data-onboarding` skill, team: data):
--   * READER_WH for all read queries
--   * filter test records: `is_test_account = false`
--   * LIMIT while exploring; the final aggregates below are already compact
--   * MRT_PUBLIC__FCT_TRANSACTIONS: exclude `is_stmt_pseudo_txn`, and gross transaction
--     amounts are multiplied by -1
-- =====================================================================================

use role SANDBOX_NEIL_BHATT;
use warehouse READER_WH;
create schema if not exists SANDBOX_PRD.SANDBOX_NEIL_BHATT;
use schema SANDBOX_PRD.SANDBOX_NEIL_BHATT;

-- Transient, not temporary: `snow sql` opens a new session per invocation, so a temp
-- table would not survive between this build and the reporting queries.
create or replace transient table audience_base as
with params as (
    select
        current_date()::date as as_of_date,
        -- Engagement-window boundaries. 30/60/90 are the house windows; they match the
        -- engagement_state thresholds (active <=30d | cooling 31-90d | lapsed 91d+).
        30 as w1_days,
        60 as w2_days,
        90 as w3_days
),

-- ============================= 1. UNIVERSE ===========================================
-- STATUS_V2 = 'OPEN' is doing most of the work: FROZEN / FIRST_PARTY_FRAUD /
-- IMPRINT_REVOKED accounts are already not OPEN, so the explicit NOT-clauses that appear
-- in the legacy suppression SQL are redundant here and are left to layer 2.
-- MRT_PUBLIC__DIM_PRODUCT_ACCOUNTS is unique on PRODUCT_ACCOUNT_UUID, so no DISTINCT and
-- no fan-out risk.
universe as (
    select
        a.PRODUCT_ACCOUNT_UUID,
        a.CONSUMER_UUID,
        a.CREDIT_LINE_UUID,
        a.APPLICATION_UUID,
        a.PRODUCT_UUID,
        a.MERCHANT_SHORTNAME                                as brand,
        a.MERCHANT_COMBNAME                                 as brand_comb,
        a.BOOK_DATE_EST,
        a.EMAIL,
        a.IS_CARD_IN_DIGITAL_WALLET,
        a.IS_CONVERTED_CARDHOLDER,
        a.PAYMENT_PLAN_STATUS,
        a.PHYSICAL_CARD_STATUS,
        p.as_of_date,
        p.w1_days, p.w2_days, p.w3_days,
        datediff('day',  a.BOOK_DATE_EST, p.as_of_date)     as account_age_days,
        datediff('month', a.BOOK_DATE_EST, p.as_of_date)    as account_age_months,
        case
            when datediff('day', a.BOOK_DATE_EST, p.as_of_date) <= 30  then 'T_0_30D'
            when datediff('day', a.BOOK_DATE_EST, p.as_of_date) <= 90  then 'T_31_90D'
            when datediff('day', a.BOOK_DATE_EST, p.as_of_date) <= 180 then 'T_91_180D'
            when datediff('day', a.BOOK_DATE_EST, p.as_of_date) <= 365 then 'T_181_365D'
            else 'T_365D_PLUS'
        end                                                 as tenure_band
    from EDW_PRD.MARTS.MRT_PUBLIC__DIM_PRODUCT_ACCOUNTS a
    cross join params p
    -- >>> EDIT: brand scope. Use MERCHANT_COMBNAME when two shortnames are one brand
    -- (HEBCM = HEB + CM; see references/tables.md for the full brand vocabulary).
    where a.MERCHANT_COMBNAME = 'HEBCM'
      and a.STATUS_V2 = 'OPEN'
      and a.IS_TEST_ACCOUNT = false
      and a.IS_BOOKED = true
      and a.BOOK_DATE_EST <= p.as_of_date
),

-- ============================= 2. RISK SUPPRESSION ===================================
-- CANONICAL SOURCE. Do not hand-roll the six-rule gate any more --
-- MRT__DAILY_MARKETING_SUPPRESSION_FLAGS is the house standard, rebuilt daily, unique on
-- (PRODUCT_ACCOUNT_UUID, AS_OF_DATE), and it carries the per-reason flags so the funnel
-- can attribute each drop. It also fixes the PRODUCT_ACCOUNT_UUID-vs-CREDIT_LINE_UUID
-- keying bug that made the rejected-payments rule a near no-op in the legacy SQL.
-- Retention is ~25 days of as_of_date history, so point-in-time only works recently.
suppression as (
    select
        s.PRODUCT_ACCOUNT_UUID,
        s.IS_GLOBALLY_SUPPRESSED                            as sup_any,
        s.IS_HIGH_FPF_SCORE                                 as sup_high_fpf,
        s.HAS_DELINQUENCY_LAST_6M                           as sup_delinquent_6m,
        s.HAS_PENDING_DISPUTE_LAST_6M                       as sup_pending_dispute_6m,
        s.HAS_REJECTED_DISPUTE_LAST_6M                      as sup_rejected_dispute_6m,
        s.HAS_BAD_PAYMENT_LAST_6M                           as sup_bad_payments_6m,
        s.HAS_PROACTIVE_ONE_TIME_CLD_LAST_90D               as sup_proactive_cld_90d,
        s.FPF_MODEL_SCORE
    from EDW_PRD.MARTS.MRT__DAILY_MARKETING_SUPPRESSION_FLAGS s
    cross join params p
    where s.AS_OF_DATE = p.as_of_date
),

-- ============================= 3. CONSENT ============================================
-- MRT_DO_NOT_CONTACT__CHANNEL_COMPILATION is unique on NEITHER consumer_uuid nor
-- credit_line_uuid, so it MUST be pre-aggregated. Joining it raw fans out the account
-- grain and silently inflates every count downstream.
dnc as (
    select
        CONSUMER_UUID,
        boolor_agg(coalesce(EMAIL_GENERAL, false))              as dnc_email,
        boolor_agg(coalesce(SMS_GENERAL, false))                as dnc_sms,
        boolor_agg(coalesce(PHONE_GENERAL, false))              as dnc_phone,
        boolor_agg(coalesce(IS_NETTEL_CEASE_AND_DESIST, false)) as dnc_cease_desist,
        boolor_agg(coalesce(BRAZE, 0) > 0)                      as dnc_braze
    from EDW_PRD.MARTS.MRT_DO_NOT_CONTACT__CHANNEL_COMPILATION
    where CONSUMER_UUID is not null
    group by 1
),
profiles as (
    select
        CONSUMER_UUID,
        iff(AGE_IN_YEARS between 18 and 99, AGE_IN_YEARS, null) as consumer_age,
        upper(ADDRESS_STATE)                                    as geo_state,
        left(ADDRESS_ZIPCODE, 3)                                as geo_zip3,
        coalesce(IS_OPT_OUT, false)                             as is_opt_out,
        OPT_OUT_AT_ET
    from EDW_PRD.ANALYTICS.ANALYTICS__PROFILES
),

-- ============================= 4/5. EMAIL DELIVERABILITY + ATTENTION =================
-- Join key is EXTERNAL_USER_ID = CONSUMER_UUID. Braze has TWO external-ID spaces and
-- they are not interchangeable: INBOUND engagement events key on consumer_uuid, OUTBOUND
-- CDI (BRAZE__*_STORE.EXTERNAL_ID) keys on product_account_uuid. Using the wrong one
-- yields zero matches and no error.
--
-- A "message" is (DISPATCH_ID, USER_ID) -- verified unique. SEND_ID is empty; use
-- DISPATCH_ID.
--
-- MACHINE_OPEN is populated only when TRUE (58% of all opens are machine opens, Apple
-- MPP et al). A null therefore means "not flagged as machine", so the human-open test is
-- `MACHINE_OPEN is null`. Never report a raw open rate as the KPI.
--
-- Bot-click flags (IS_SUSPECTED_BOT_CLICK) are entirely null today, so click counts are
-- an UPPER BOUND -- automated link scanners cannot be excluded. State this on any click
-- number that leaves the building.
--
-- NOTE on scope: this CTE counts ALL email including servicing. Servicing mail opens at
-- ~38% and swamps marketing signal. For marketing-only rates use 03_engagement.sql,
-- which joins the program dimension to exclude TXN_* / COMPLIANCE / CARD_SERVICING.
email as (
    select
        e.EXTERNAL_USER_ID                                      as consumer_uuid,
        count_if(e.EVENT_TYPE = 'users.messages.email.Delivery') as email_delivered_life,
        max(iff(e.EVENT_TYPE = 'users.messages.email.Open'
                and e.MACHINE_OPEN is null, e.TIME, null))       as last_human_open_at,
        max(iff(e.EVENT_TYPE = 'users.messages.email.Click',
                e.TIME, null))                                   as last_click_at,
        -- a hard bounce is a permanent address failure: the account is undeliverable
        -- regardless of consent, which is why deliverability is its own layer
        count_if(e.EVENT_TYPE = 'users.messages.email.Bounce')   as hard_bounces_life,
        max(iff(e.EVENT_TYPE = 'users.messages.email.Unsubscribe',
                e.TIME, null))                                   as last_unsub_at
    from CONSUMER_PRD.BRAZE.EMAIL_EVENT e
    where e.EXTERNAL_USER_ID in (select CONSUMER_UUID from universe)
    group by 1
),

-- ============================= 6. SPEND / BEHAVIOUR ==================================
-- Purchases are stored with a NEGATIVE amount, hence -sum(amount) for spend.
-- IS_SETTLED_PURCHASE excludes auths, payments, interest, fees, rewards, disputes and
-- chargeoffs -- it is the only correct "did they spend" predicate.
-- ON_OFF_MERCHANT_INDICATOR is BROKEN. Use IS_ON_MERCHANT.
txn as (
    select
        t.PRODUCT_ACCOUNT_UUID,
        max(t.CREATED_AT_ET)                                            as last_purchase_at,
        count(*)                                                        as txns_life,
        -sum(t.AMOUNT)                                                  as spend_life,
        count_if(t.CREATED_AT_ET >= dateadd('day', -p.w1_days, p.as_of_date)) as txns_30d,
        count_if(t.CREATED_AT_ET >= dateadd('day', -p.w2_days, p.as_of_date)) as txns_60d,
        count_if(t.CREATED_AT_ET >= dateadd('day', -p.w3_days, p.as_of_date)) as txns_90d,
        -sum(iff(t.CREATED_AT_ET >= dateadd('day', -p.w1_days, p.as_of_date), t.AMOUNT, 0)) as spend_30d,
        -sum(iff(t.CREATED_AT_ET >= dateadd('day', -p.w2_days, p.as_of_date), t.AMOUNT, 0)) as spend_60d,
        -sum(iff(t.CREATED_AT_ET >= dateadd('day', -p.w3_days, p.as_of_date), t.AMOUNT, 0)) as spend_90d,
        count_if(t.CREATED_AT_ET >= dateadd('day', -p.w3_days, p.as_of_date)
                 and t.IS_ON_MERCHANT)                                  as on_merch_txns_90d,
        count_if(t.CREATED_AT_ET >= dateadd('day', -p.w3_days, p.as_of_date)
                 and not t.IS_ON_MERCHANT)                              as off_merch_txns_90d,
        -sum(iff(t.CREATED_AT_ET >= dateadd('day', -p.w3_days, p.as_of_date)
                 and t.IS_ON_MERCHANT, t.AMOUNT, 0))                    as on_merch_spend_90d,
        -sum(iff(t.CREATED_AT_ET >= dateadd('day', -p.w3_days, p.as_of_date)
                 and not t.IS_ON_MERCHANT, t.AMOUNT, 0))                as off_merch_spend_90d
    from EDW_PRD.ANALYTICS.ANALYTICS__TRANSACTIONS t
    cross join params p
    where t.PRODUCT_ACCOUNT_UUID in (select PRODUCT_ACCOUNT_UUID from universe)
      and t.IS_SETTLED_PURCHASE
      and not coalesce(t.IS_TEST_ACCOUNT, false)
    group by 1
),

-- ============================= 4b/5b. APP CHANNEL =====================================
-- THE APP IS A SEPARATE MARKETING CHANNEL with its own deliverability and attention
-- gates, and it must be sized separately from email rather than folded in.
--
-- Any in-app action (wallet provisioning, autopay enrolment, card activation) is gated on
-- the customer opening the app. For those goals app reachability binds HARDER than
-- demographics: on the HEBCM wallet test it was a 3.6x spread on the 90-day conversion
-- rate against 2.2x for age. Always carry it when the call-to-action lives in-app.
--
-- App *activity* is the gate for in-app messages (an IAM can only be seen by someone who
-- opens the app). Push is different -- it reaches a closed app, so its gate is a valid
-- push token, not app activity. Hence two separate flags, not one "app reachable".
app as (
    select
        e.CONSUMER_UUID,
        max(e.EVENT_CREATED_AT)                                                as last_app_event_at,
        count_if(e.EVENT_CREATED_AT >= dateadd('day', -30, current_date))      as app_events_30d,
        count_if(e.EVENT_CREATED_AT >= dateadd('day', -90, current_date))      as app_events_90d
    from EDW_PRD.MARTS.MRT_PUBLIC__FCT_MOBILE_EVENTS e
    where e.CONSUMER_UUID in (select CONSUMER_UUID from universe)
      and e.PRODUCT_UUID in (select distinct PRODUCT_UUID from universe)
      and e.EVENT_CREATED_AT >= dateadd('month', -12, current_date)
    group by 1
),

-- PUSH. Note the channel asymmetry that changes the arithmetic:
--   email has Send AND Delivery -> rates are denominated on DELIVERY
--   push has Send, Open, Bounce, Abort but NO DELIVERY EVENT -> rates are denominated on
--     SEND, so a push "open rate" is not comparable to an email open rate
--   push has NO CLICK EVENT at all; Open is the only response signal
--
-- There is no usable push-subscription table: CONSUMER_PRD.BRAZE.DEVICE is a device-model
-- dimension (id, model, os_version, platform) with no user key and no push-enabled flag.
-- So push capability is inferred from an OBSERVED SEND -- if Braze delivered a push to
-- this user recently, a valid token existed. That is evidence, not a consent record, and
-- it under-counts anyone who is push-capable but has not been targeted lately. State that
-- limitation whenever push reach is quoted.
push as (
    select
        e.EXTERNAL_USER_ID                                                     as consumer_uuid,
        count_if(e.EVENT_TYPE = 'users.messages.pushnotification.Send'
                 and e.TIME >= dateadd('day', -180, current_date))             as push_sends_180d,
        count_if(e.EVENT_TYPE = 'users.messages.pushnotification.Send'
                 and e.TIME >= dateadd('day', -90, current_date))              as push_sends_90d,
        count_if(e.EVENT_TYPE = 'users.messages.pushnotification.Send'
                 and e.TIME >= dateadd('day', -30, current_date))              as push_sends_30d,
        count(distinct iff(e.EVENT_TYPE = 'users.messages.pushnotification.Open'
                 and e.TIME >= dateadd('day', -90, current_date),
                 e.DISPATCH_ID || '|' || e.USER_ID, null))                     as push_opens_90d,
        count(distinct iff(e.EVENT_TYPE = 'users.messages.pushnotification.Open'
                 and e.TIME >= dateadd('day', -30, current_date),
                 e.DISPATCH_ID || '|' || e.USER_ID, null))                     as push_opens_30d,
        max(iff(e.EVENT_TYPE = 'users.messages.pushnotification.Send',
                e.TIME, null))                                                 as last_push_send_at,
        max(iff(e.EVENT_TYPE = 'users.messages.pushnotification.Open',
                e.TIME, null))                                                 as last_push_open_at,
        count_if(e.EVENT_TYPE = 'users.messages.pushnotification.Bounce'
                 and e.TIME >= dateadd('day', -180, current_date))             as push_bounces_180d
    from CONSUMER_PRD.BRAZE.PUSH_NOTIFICATION_EVENT e
    where e.EXTERNAL_USER_ID in (select CONSUMER_UUID from universe)
    group by 1
),

-- App uninstall revokes push capability. Compared against the last push send below,
-- because a reinstall produces a later send and the uninstall becomes stale.
uninstall as (
    select EXTERNAL_USER_ID as consumer_uuid, max(TIME) as last_uninstall_at
    from CONSUMER_PRD.BRAZE.UNINSTALL_EVENT
    where EXTERNAL_USER_ID in (select CONSUMER_UUID from universe)
    group by 1
),

-- IN-APP MESSAGES. Only two real event types exist: Impression and Click.
-- CAUTION: portfolio-wide this is 369,599 impressions against 348,330 clicks -- a ~94%
-- click-through that is not credible as engagement. Braze counts any button interaction
-- (including the dismiss button) as a Click, so IAM "clicks" are NOT comparable to email
-- clicks. Use IAM impressions for reach and treat IAM clicks as interactions, not intent.
inapp as (
    select
        e.EXTERNAL_USER_ID                                                     as consumer_uuid,
        count_if(e.EVENT_TYPE = 'users.messages.inappmessage.Impression'
                 and e.TIME >= dateadd('day', -90, current_date))              as iam_impressions_90d,
        count_if(e.EVENT_TYPE = 'users.messages.inappmessage.Click'
                 and e.TIME >= dateadd('day', -90, current_date))              as iam_clicks_90d,
        max(e.TIME)                                                            as last_iam_at
    from CONSUMER_PRD.BRAZE.IN_APP_MESSAGE_EVENT e
    where e.EXTERNAL_USER_ID in (select CONSUMER_UUID from universe)
    group by 1
),

-- ====================== 6c-bis. CONTRIBUTION PROFIT -- THE NORTHSTAR =================
-- CP is the northstar metric, so it is carried on the audience base rather than computed
-- ad hoc, and it is the column to lead with when ranking or defending an audience.
--
-- Source: EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT
-- Grain: verified unique on (PRODUCT_ACCOUNT_UUID, ACTIVITY_MONTH) -- 25,265,039 rows =
--        25,265,039 distinct pairs, across 2,063,526 accounts, 2022-04 to 2026-10.
--        ACTIVITY_MONTH is TEXT 'YYYY-MM', not a date.
--
-- >>> TRAP, AND IT IS A DANGEROUS ONE. The current month is present with a POPULATED
--     CONTRIBUTION_PROFIT but IS_INCOME_STATEMENT_AVAILABLE = false on EVERY row
--     (verified 2026-10: 0 of 2,063,526 available, yet CP sums to +$1.80M). The number
--     looks completely real. Anchoring to max(ACTIVITY_MONTH) therefore silently mixes an
--     unclosed month into your northstar.
--     ALWAYS anchor to the last month whose income statement has CLOSED.
--
-- >>> WINDOW HONESTY. CP is monthly, so true trailing 30/90/180-DAY windows do not exist
--     in this source. These columns are the month-grain realisations of those windows:
--         cp_1mo  = last 1 closed month      (stands in for 30d)
--         cp_3mo  = trailing 3 closed months (stands in for 90d)
--         cp_6mo  = trailing 6 closed months (stands in for 180d)
--         cp_life = every month since book
--     They are named in months precisely so nobody quotes them as day-windows. If you need
--     a true 30-day CP you cannot get it here -- say so rather than approximating silently.
--
-- >>> DO NOT use EDW_FEATURES ftr_account__recent_pl__monthly as a shortcut. Besides not
--     being deployed to PRD, it filters `not is_converted_cardholder and channel <>
--     'conversion'` and lags 2 months -- on a conversion-heavy brand (SHEL, HEBCM) that
--     drops most of the book. Read the report table directly, as here.
cp_anchor as (
    select max(ACTIVITY_MONTH) as cp_month
    from EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT
    where IS_INCOME_STATEMENT_AVAILABLE
),
cp_raw as (
    select
        c.PRODUCT_ACCOUNT_UUID,
        datediff('month', to_date(c.ACTIVITY_MONTH || '-01', 'YYYY-MM-DD'),
                          to_date(a.cp_month || '-01', 'YYYY-MM-DD'))  as months_back,
        c.CONTRIBUTION_PROFIT,
        c.GROSS_PROFIT,
        c.NET_REVENUE,
        c.NET_INTEREST_AND_FEE_REVENUE_ON_LOANS,
        c.NET_INTERCHANGE_FEE,
        c.REWARDS_ROYALTY_COST,
        c.NET_CHARGE_OFF,
        c.SERVICING_COST,
        c.PRINCIPAL_BALANCE,
        c.IS_REVOLVER
    from EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT c
    cross join cp_anchor a
    where c.PRODUCT_ACCOUNT_UUID in (select PRODUCT_ACCOUNT_UUID from universe)
      and c.IS_INCOME_STATEMENT_AVAILABLE          -- excludes the unclosed current month
      and c.IS_INCLUDED_REPORTING                  -- house reporting scope
      and not coalesce(c.IS_TEST_ACCOUNT, false)
      and c.ACTIVITY_MONTH <= a.cp_month
),
cp as (
    select
        PRODUCT_ACCOUNT_UUID,
        -- the northstar, four windows
        sum(iff(months_back = 0,  CONTRIBUTION_PROFIT, 0))            as cp_1mo,
        sum(iff(months_back < 3,  CONTRIBUTION_PROFIT, 0))            as cp_3mo,
        sum(iff(months_back < 6,  CONTRIBUTION_PROFIT, 0))            as cp_6mo,
        sum(CONTRIBUTION_PROFIT)                                      as cp_life,
        -- per-month average over the observed window, which is the comparable unit when
        -- audiences differ in tenure. A 3-month-old account cannot have 12 months of CP,
        -- so cp_life favours tenure and will rank old accounts top for no good reason.
        count(*)                                                      as cp_months_observed,
        div0(sum(CONTRIBUTION_PROFIT), count(*))                      as cp_per_month_life,
        div0(sum(iff(months_back < 6, CONTRIBUTION_PROFIT, 0)),
             nullif(count_if(months_back < 6), 0))                    as cp_per_month_6mo,
        -- CP is a NET number and can be negative. Carry the sign explicitly: an audience
        -- can be large, engaged, high-spend AND value-destroying.
        (sum(iff(months_back < 6, CONTRIBUTION_PROFIT, 0)) > 0)       as cp_positive_6mo,
        -- decomposition: WHY is this audience CP-positive or negative? Without these the
        -- CP number is a verdict with no explanation, and the intervention is unguided.
        sum(iff(months_back < 6, NET_REVENUE, 0))                     as net_revenue_6mo,
        sum(iff(months_back < 6, NET_INTEREST_AND_FEE_REVENUE_ON_LOANS, 0))
                                                                      as interest_fee_rev_6mo,
        sum(iff(months_back < 6, NET_INTERCHANGE_FEE, 0))             as interchange_6mo,
        sum(iff(months_back < 6, REWARDS_ROYALTY_COST, 0))            as rewards_cost_6mo,
        sum(iff(months_back < 6, NET_CHARGE_OFF, 0))                  as net_charge_off_6mo,
        sum(iff(months_back < 6, SERVICING_COST, 0))                  as servicing_cost_6mo,
        sum(iff(months_back < 6, GROSS_PROFIT, 0))                    as gross_profit_6mo,
        max_by(PRINCIPAL_BALANCE, -months_back)                       as principal_balance_latest,
        max_by(IS_REVOLVER, -months_back)                             as is_revolver_cp_latest
    from cp_raw
    group by 1
),

-- ============================= 6d. OFFERS ============================================
-- Offer state is a first-class marketing attribute: it drives campaign eligibility and
-- is the usual confound when comparing spend across audiences -- an audience that happens
-- to hold more live offers will out-spend one that does not, for reasons that have nothing
-- to do with your intervention.
--
-- GRAIN: MRT_PUBLIC__FCT_OFFERS is unique on OFFER_UUID -- 37,556,322 rows across
-- 1,456,530 accounts, i.e. ~26 offers per account. MUST be pre-aggregated or it obliterates
-- the account grain.
-- OFFER_STATUS has a NULL arm (382,149 rows), so count explicitly rather than relying on
-- a NOT IN list, which a NULL would silently drop.
offers as (
    select
        o.PRODUCT_ACCOUNT_UUID,
        count(*)                                                        as offers_life,
        count_if(o.OFFER_STATUS in ('IN_PROGRESS', 'CRITERIA_MET'))     as offers_live,
        count_if(o.OFFER_STATUS = 'COMPLETED')                          as offers_completed_life,
        count_if(o.OFFER_STATUS = 'REJECTED')                           as offers_rejected_life,
        count_if(o.CREATED_AT_EST >= dateadd('day', -90, current_date))  as offers_assigned_90d,
        count_if(o.ACCEPTED_AT_EST >= dateadd('day', -90, current_date)) as offers_accepted_90d,
        max(o.CREATED_AT_EST)                                           as last_offer_assigned_at,
        max(o.ACCEPTED_AT_EST)                                          as last_offer_accepted_at
    from EDW_PRD.MARTS.MRT_PUBLIC__FCT_OFFERS o
    where o.PRODUCT_ACCOUNT_UUID in (select PRODUCT_ACCOUNT_UUID from universe)
    group by 1
),

-- ============================= 6c. FEATURE STORE =====================================
-- EDW_FEATURES_PRD. Views, monthly grain, feature_timestamp = last_day(month).
-- TRAP: the current month's row exists from day 1 and is PARTIAL. Anchor to the last
-- COMPLETE month unless you want a part-month number.
-- Only MEMBER and TRANSACTIONS are deployed to PRD today; ACCOUNT and CREDIT_PROFILE
-- exist in the dbt repo but are not in EDW_FEATURES_PRD -- see references/features.md.
ftr_month as (
    select last_day(dateadd('month', -1, as_of_date)) as feature_ts from params
),
ftr_txn as (
    select
        f.PRODUCT_ACCOUNT_UUID,
        f.credit_line__net_txn_spend__sum__roll_30d__monthly      as ftr_spend_30d,
        f.credit_line__net_txn_spend__sum__roll_90d__monthly      as ftr_spend_90d,
        f.credit_line__net_txn_spend__sum__roll_180d__monthly     as ftr_spend_180d,
        f.credit_line__net_txn_spend__sum__lifetime__monthly      as ftr_spend_life,
        f.credit_line__off_merch_spend__sum__roll_90d__monthly    as ftr_off_merch_spend_90d,
        f.credit_line__off_merch_txn__count__roll_90d__monthly    as ftr_off_merch_txns_90d,
        f.credit_line__net_txn__count__roll_90d__monthly          as ftr_txns_90d,
        f.credit_line__active_days__count__roll_1mo__monthly      as ftr_active_days_1mo
    from EDW_FEATURES_PRD.TRANSACTIONS.FTR_TRANSACTIONS__TXN_BEHAVIOR__MONTHLY f
    cross join ftr_month m
    where f.feature_timestamp = m.feature_ts
      and f.PRODUCT_ACCOUNT_UUID in (select PRODUCT_ACCOUNT_UUID from universe)
),
ftr_pay as (
    select
        f.PRODUCT_ACCOUNT_UUID,
        f.credit_line__utilization__ratio__current__monthly       as utilization,
        f.credit_line__revolver__flag__current__monthly           as is_revolver,
        f.credit_line__partial_payer__flag__current__monthly      as is_partial_payer,
        f.credit_line__autopay__flag__current__monthly            as has_autopay,
        f.credit_line__days_past_due__value__current__monthly     as days_past_due,
        f.credit_line__days_past_due__max__roll_12mo__monthly     as max_dpd_12mo,
        f.credit_line__revolver_rate__avg__roll_3mo__monthly      as revolver_rate_3mo
    from EDW_FEATURES_PRD.TRANSACTIONS.FTR_TRANSACTIONS__PAYMENT_BEHAVIOR__MONTHLY f
    cross join ftr_month m
    where f.feature_timestamp = m.feature_ts
      and f.PRODUCT_ACCOUNT_UUID in (select PRODUCT_ACCOUNT_UUID from universe)
),
-- Origination-time financial demographics. Static, one row per credit line, so safe to
-- join 1:1. This is the credit-line / bureau / propensity block most EDA asks for.
ftr_member as (
    select
        f.CREDIT_LINE_UUID,
        f.credit_line__card_limit__value__static__static          as credit_limit_orig,
        f.credit_line__card_apr__value__static__static            as apr_orig,
        f.credit_line__vantage_score__value__static__static       as vantage_orig,
        f.credit_line__spend_propensity__value__static__static    as spend_propensity,
        f.credit_line__fpf__value__static__static                 as fpf_orig,
        f.credit_line__aegis_pd__value__static__static            as aegis_pd_orig,
        f.credit_line__address_state__value__static__static       as state_orig,
        -- BUREAU ATTRIBUTES ARE CARRIED UNDER THEIR RAW TU CODES ON PURPOSE.
        -- These are TransUnion EADS142 credit characteristics. The dbt docblocks for them
        -- are placeholders ("Credit characteristic value from the TransUnion EADS142
        -- attribute set") -- nobody has mapped the codes to business meaning in this repo,
        -- so an alias like `tu_revolving_balance` would be a guess presented as a fact.
        -- Observed ranges warn you off guessing: BC34S maxes at 140 (so it is a rate or an
        -- index, not dollars) while RE33S runs to 2.5M (dollars). G001S is near-always 0.
        -- >>> Before putting any of these in a deck, get the EADS142 data dictionary from
        --     Risk and confirm the definition, direction and units. See references/features.md.
        f.credit_line__tu_bc34s__value__static__static            as tu_bc34s,
        f.credit_line__tu_re33s__value__static__static            as tu_re33s,
        f.credit_line__tu_g001s__value__static__static            as tu_g001s,
        f.credit_line__converted_cardholder__flag__static__static as is_converted_ftr
    from EDW_FEATURES_PRD.MEMBER.FTR_MEMBER__APPLICATION_ATTRIBUTES__STATIC f
    where f.CREDIT_LINE_UUID in (select CREDIT_LINE_UUID from universe)
),

-- ============================= ASSEMBLE ==============================================
assembled as (
    select
        u.*,

        -- ---- layer 2: risk ----
        coalesce(s.sup_any, false)                  as risk_suppressed,
        coalesce(s.sup_high_fpf, false)             as sup_high_fpf,
        coalesce(s.sup_delinquent_6m, false)        as sup_delinquent_6m,
        coalesce(s.sup_pending_dispute_6m, false)   as sup_pending_dispute_6m,
        coalesce(s.sup_rejected_dispute_6m, false)  as sup_rejected_dispute_6m,
        coalesce(s.sup_bad_payments_6m, false)      as sup_bad_payments_6m,
        coalesce(s.sup_proactive_cld_90d, false)    as sup_proactive_cld_90d,
        -- an account absent from the suppression mart is a reconciliation failure, not a
        -- pass. Surface it rather than defaulting it to "not suppressed" silently.
        (s.PRODUCT_ACCOUNT_UUID is null)            as missing_from_suppression_mart,

        -- ---- layer 3: consent ----
        coalesce(pr.is_opt_out, false)              as is_opt_out,
        coalesce(d.dnc_email, false)                as dnc_email,
        coalesce(d.dnc_sms, false)                  as dnc_sms,
        coalesce(d.dnc_cease_desist, false)         as dnc_cease_desist,
        coalesce(d.dnc_braze, false)                as dnc_braze,

        -- ---- layer 4: deliverability (EMAIL) ----
        (u.EMAIL is not null)                       as has_email_address,
        coalesce(e.hard_bounces_life, 0)            as hard_bounces_life,
        coalesce(e.email_delivered_life, 0)         as email_delivered_life,
        e.last_unsub_at,

        -- ---- layer 5: attention (EMAIL) ----
        e.last_human_open_at,
        e.last_click_at,
        datediff('day', e.last_human_open_at, u.as_of_date) as human_open_recency_days,
        datediff('day', e.last_click_at,      u.as_of_date) as click_recency_days,

        -- ---- layer 4/5: APP CHANNEL ----
        coalesce(ap.app_events_30d, 0)              as app_events_30d,
        coalesce(ap.app_events_90d, 0)              as app_events_90d,
        coalesce(pu.push_sends_180d, 0)             as push_sends_180d,
        coalesce(pu.push_sends_90d, 0)              as push_sends_90d,
        coalesce(pu.push_sends_30d, 0)              as push_sends_30d,
        coalesce(pu.push_opens_90d, 0)              as push_opens_90d,
        coalesce(pu.push_opens_30d, 0)              as push_opens_30d,
        coalesce(pu.push_bounces_180d, 0)           as push_bounces_180d,
        pu.last_push_send_at,
        pu.last_push_open_at,
        datediff('day', pu.last_push_open_at, u.as_of_date) as push_open_recency_days,
        un.last_uninstall_at,
        coalesce(ia.iam_impressions_90d, 0)         as iam_impressions_90d,
        coalesce(ia.iam_clicks_90d, 0)              as iam_clicks_90d,
        ia.last_iam_at,

        -- ---- CONTRIBUTION PROFIT (northstar) ----
        -- NOT coalesced to 0. A null means "no closed income statement for this account"
        -- (too new, or out of reporting scope) and that is different from "earned zero".
        -- Coalescing would park every unmeasured account at the median and flatter any
        -- audience skewed towards new accounts.
        cp.cp_1mo, cp.cp_3mo, cp.cp_6mo, cp.cp_life,
        cp.cp_months_observed, cp.cp_per_month_life, cp.cp_per_month_6mo,
        cp.cp_positive_6mo,
        cp.net_revenue_6mo, cp.interest_fee_rev_6mo, cp.interchange_6mo,
        cp.rewards_cost_6mo, cp.net_charge_off_6mo, cp.servicing_cost_6mo,
        cp.gross_profit_6mo,
        cp.principal_balance_latest, cp.is_revolver_cp_latest,
        (cp.PRODUCT_ACCOUNT_UUID is null)            as missing_cp,

        -- ---- offers ----
        coalesce(ofr.offers_life, 0)                 as offers_life,
        coalesce(ofr.offers_live, 0)                 as offers_live,
        coalesce(ofr.offers_completed_life, 0)       as offers_completed_life,
        coalesce(ofr.offers_rejected_life, 0)        as offers_rejected_life,
        coalesce(ofr.offers_assigned_90d, 0)         as offers_assigned_90d,
        coalesce(ofr.offers_accepted_90d, 0)         as offers_accepted_90d,
        ofr.last_offer_assigned_at,
        ofr.last_offer_accepted_at,

        -- ---- layer 6: value ----
        pr.consumer_age, pr.geo_state, pr.geo_zip3,
        t.last_purchase_at,
        coalesce(t.txns_life, 0)        as txns_life,
        coalesce(t.spend_life, 0)       as spend_life,
        coalesce(t.txns_30d, 0)         as txns_30d,
        coalesce(t.txns_60d, 0)         as txns_60d,
        coalesce(t.txns_90d, 0)         as txns_90d,
        coalesce(t.spend_30d, 0)        as spend_30d,
        coalesce(t.spend_60d, 0)        as spend_60d,
        coalesce(t.spend_90d, 0)        as spend_90d,
        coalesce(t.on_merch_txns_90d, 0)    as on_merch_txns_90d,
        coalesce(t.off_merch_txns_90d, 0)   as off_merch_txns_90d,
        coalesce(t.on_merch_spend_90d, 0)   as on_merch_spend_90d,
        coalesce(t.off_merch_spend_90d, 0)  as off_merch_spend_90d,
        ap.last_app_event_at,
        (ap.CONSUMER_UUID is not null)      as app_active_12m,

        -- feature store
        fx.ftr_spend_30d, fx.ftr_spend_90d, fx.ftr_spend_180d, fx.ftr_spend_life,
        fx.ftr_off_merch_spend_90d, fx.ftr_off_merch_txns_90d, fx.ftr_txns_90d,
        fx.ftr_active_days_1mo,
        fp.utilization, fp.is_revolver, fp.is_partial_payer, fp.has_autopay,
        fp.days_past_due, fp.max_dpd_12mo, fp.revolver_rate_3mo,
        fm.credit_limit_orig, fm.apr_orig, fm.vantage_orig, fm.spend_propensity,
        fm.fpf_orig, fm.aegis_pd_orig,
        fm.tu_bc34s, fm.tu_re33s, fm.tu_g001s

    from universe u
    left join suppression s  on s.PRODUCT_ACCOUNT_UUID = u.PRODUCT_ACCOUNT_UUID
    left join profiles   pr  on pr.CONSUMER_UUID       = u.CONSUMER_UUID
    left join dnc        d   on d.CONSUMER_UUID        = u.CONSUMER_UUID
    left join email      e   on e.consumer_uuid        = u.CONSUMER_UUID
    left join txn        t   on t.PRODUCT_ACCOUNT_UUID = u.PRODUCT_ACCOUNT_UUID
    left join app        ap  on ap.CONSUMER_UUID       = u.CONSUMER_UUID
    left join push       pu  on pu.consumer_uuid        = u.CONSUMER_UUID
    left join uninstall  un  on un.consumer_uuid        = u.CONSUMER_UUID
    left join inapp      ia  on ia.consumer_uuid        = u.CONSUMER_UUID
    left join cp             on cp.PRODUCT_ACCOUNT_UUID = u.PRODUCT_ACCOUNT_UUID
    left join offers     ofr on ofr.PRODUCT_ACCOUNT_UUID = u.PRODUCT_ACCOUNT_UUID
    left join ftr_txn    fx  on fx.PRODUCT_ACCOUNT_UUID = u.PRODUCT_ACCOUNT_UUID
    left join ftr_pay    fp  on fp.PRODUCT_ACCOUNT_UUID = u.PRODUCT_ACCOUNT_UUID
    left join ftr_member fm  on fm.CREDIT_LINE_UUID     = u.CREDIT_LINE_UUID
)

select
    a.*,

    -- ============================ DERIVED GATES ======================================
    -- Each is a single named verdict so downstream audience predicates stay readable and
    -- every report uses the same definition.

    -- CONSENT. **CHANNEL CONSENT IS INDEPENDENT PER CHANNEL.** An email opt-out
    -- suppresses EMAIL ONLY. It does not suppress push or in-app.
    --
    -- Only two signals are genuinely platform-wide:
    --   is_opt_out        -- the global marketing opt-out on ANALYTICS__PROFILES
    --   dnc_cease_desist  -- a legal directive; verified independent of the email channel
    --                        (1,420 rows, of which 1,332 carry NO email block at all)
    --
    -- >>> dnc_braze IS AN EMAIL SIGNAL, NOT A PLATFORM SIGNAL. This is easy to get wrong
    --     and costs real reach. `MRT_DO_NOT_CONTACT__CHANNEL_COMPILATION.BRAZE` is binary
    --     and is a STRICT SUBSET of EMAIL_GENERAL -- verified 121,915 rows with BRAZE > 0,
    --     of which ZERO lack EMAIL_GENERAL, and ZERO co-occur with an SMS block. It tags
    --     the email suppression's source/sync path; it is not a platform-level block.
    --     Gating push on it makes the email opt-out suppress push by the back door, which
    --     is precisely the error to avoid. It belongs in the EMAIL predicates only.
    (not is_opt_out and not dnc_cease_desist)               as consented_platform,
    (not is_opt_out and not dnc_cease_desist
     and not dnc_email and not dnc_braze)                   as consented_email,
    (not is_opt_out and not dnc_cease_desist
     and not dnc_sms)                                       as consented_sms,
    -- No app-specific opt-out column exists anywhere in the DNC compilation, so app
    -- consent IS platform consent.
    (not is_opt_out and not dnc_cease_desist)               as consented_app,
    -- ...which means any account with platform consent is consented on at least one
    -- channel. consented_any_channel is therefore identical to consented_platform by
    -- construction, and is kept as a named alias rather than a different rule.
    (not is_opt_out and not dnc_cease_desist)               as consented_any_channel,

    -- DELIVERABLE -- one per channel. Independent of consent, and genuinely different
    -- failure modes: email fails on a dead address, push fails on a revoked token, in-app
    -- fails because the person never opens the app.
    (has_email_address and hard_bounces_life = 0)           as deliverable_email,
    -- push token evidence: a send in the last 180d, not invalidated by a later uninstall.
    -- A reinstall produces a newer send, which is why this compares timestamps rather
    -- than just testing for the existence of an uninstall.
    (push_sends_180d > 0
     and (last_uninstall_at is null
          or last_uninstall_at < last_push_send_at))         as deliverable_push,
    -- in-app messages can only be seen by someone who opens the app
    (app_events_30d > 0)                                    as deliverable_inapp_30d,
    (app_events_90d > 0)                                    as deliverable_inapp_90d,
    (app_active_12m)                                        as deliverable_inapp_12m,

    -- ATTENTION -- one per channel, same 30/60/90 thresholds.
    -- EMAIL: "engaged" means a HUMAN open or a click, never a raw open.
    case
        when human_open_recency_days is null
         and click_recency_days is null                      then 'NEVER_ENGAGED'
        when least(coalesce(human_open_recency_days, 9999),
                   coalesce(click_recency_days, 9999)) <= 30 then 'ACTIVE'
        when least(coalesce(human_open_recency_days, 9999),
                   coalesce(click_recency_days, 9999)) <= 90 then 'COOLING'
        else                                                      'LAPSED'
    end                                                     as engagement_state_email,
    -- APP: push opens and app sessions. No machine-open problem here (push Open requires
    -- the app to process a real tap) but also NO click event, so Open is all there is.
    case
        when push_open_recency_days is null
         and app_events_90d = 0                              then 'NEVER_ENGAGED'
        when least(coalesce(push_open_recency_days, 9999),
                   iff(app_events_30d > 0, 0, 9999)) <= 30   then 'ACTIVE'
        when least(coalesce(push_open_recency_days, 9999),
                   iff(app_events_90d > 0, 90, 9999)) <= 90  then 'COOLING'
        else                                                      'LAPSED'
    end                                                     as engagement_state_app,

    -- Back-compat alias. `engagement_state` unqualified has always meant EMAIL in this
    -- work; keeping the name pointed at email avoids silently changing every historical
    -- comparison, while the two explicit columns above make the channel unambiguous.
    case
        when human_open_recency_days is null
         and click_recency_days is null                      then 'NEVER_ENGAGED'
        when least(coalesce(human_open_recency_days, 9999),
                   coalesce(click_recency_days, 9999)) <= 30 then 'ACTIVE'
        when least(coalesce(human_open_recency_days, 9999),
                   coalesce(click_recency_days, 9999)) <= 90 then 'COOLING'
        else                                                      'LAPSED'
    end                                                     as engagement_state,

    -- REACHABILITY: consent AND deliverable AND attention. This is the axis, and it is
    -- NOT the subscription flag -- that distinction is the whole point. Someone who has
    -- never opted out, whose address works, and who has not looked at an email in a year
    -- is consented but not reachable. Mailing them costs deliverability reputation and
    -- buys nothing.
    --
    -- Emits the full registered vocabulary. PUSH_CAPABLE is the cell that matters most
    -- here and is easy to lose: an account unreachable on email -- including an account
    -- that OPTED OUT OF EMAIL -- but holding a live push token is reachable, just not by
    -- the channel the team reaches for by default. Only the two platform-wide signals
    -- short-circuit to UNREACHABLE.
    case
        when is_opt_out or dnc_cease_desist                     then 'UNREACHABLE'
        when (has_email_address and hard_bounces_life = 0
              and not dnc_email and not dnc_braze)
         and (  (push_sends_180d > 0
                 and (last_uninstall_at is null
                      or last_uninstall_at < last_push_send_at))
             or not dnc_sms)                                    then 'REACHABLE_MULTI'
        when (has_email_address and hard_bounces_life = 0
              and not dnc_email and not dnc_braze)               then 'EMAIL_ONLY'
        when push_sends_180d > 0
         and (last_uninstall_at is null
              or last_uninstall_at < last_push_send_at)          then 'PUSH_CAPABLE'
        when not dnc_sms                                        then 'SMS_CONSENTED'
        else                                                         'UNREACHABLE'
    end                                                     as reachability_state,

    -- MARKETABLE -- the verdict a campaign filters on, ONE PER CHANNEL. Risk AND consent
    -- AND deliverability. Attention is deliberately NOT in here -- it is a prioritisation
    -- axis, not an eligibility gate, and folding it in hides how much of the book you
    -- just stopped mailing.
    --
    -- Consent is per channel. The app predicates deliberately do NOT reference dnc_email
    -- or dnc_braze: an email opt-out is an email opt-out and nothing more. Only
    -- is_opt_out and dnc_cease_desist cross channels.
    (not risk_suppressed
     and not is_opt_out and not dnc_cease_desist
     and not dnc_email and not dnc_braze
     and has_email_address and hard_bounces_life = 0)       as marketable_email,
    (not risk_suppressed
     and not is_opt_out and not dnc_cease_desist
     and push_sends_180d > 0
     and (last_uninstall_at is null
          or last_uninstall_at < last_push_send_at))         as marketable_push,
    (not risk_suppressed
     and not is_opt_out and not dnc_cease_desist
     and app_events_90d > 0)                                as marketable_inapp,

    -- ACTIVATION / LIFECYCLE, coarse. Full lifecycle_state lives in the audience spine.
    case
        when txns_life = 0 and not app_active_12m           then 'NEVER_ACTIVATED'
        when txns_life = 0                                  then 'ACTIVATED_NO_SPEND'
        else                                                     'ACTIVATED_SPENDING'
    end                                                     as activation_status,
    case
        when off_merch_txns_90d = 0                         then 'NO_OFF_MERCHANT'
        when off_merch_txns_90d <= 2                        then 'OCCASIONAL'
        else                                                     'HABITUAL_OFF_MERCHANT'
    end                                                     as off_merchant_status

from assembled a
;

-- ============================= GRAIN GUARD ===========================================
-- MUST return zero rows. If it does not, a dimension fanned out -- the usual culprit is
-- joining MRT_DO_NOT_CONTACT__CHANNEL_COMPILATION without the BOOLOR_AGG pre-aggregate.
select PRODUCT_ACCOUNT_UUID, count(*) as rows_per_account
from audience_base
group by 1
having count(*) <> 1;

-- ============================= RECONCILIATION ========================================
-- Accounts missing from the suppression mart should be ~0. A non-trivial count means the
-- mart has not refreshed for today's as_of_date -- fall back one day rather than treating
-- the gap as "not suppressed".
select count(*)                                as accounts,
       count_if(missing_from_suppression_mart) as missing_from_suppression_mart,
       count_if(risk_suppressed)               as risk_suppressed,
       count_if(marketable_email)              as marketable_email,
       count_if(marketable_push)               as marketable_push,
       count_if(marketable_inapp)              as marketable_inapp,
       count_if(marketable_email or marketable_push or marketable_inapp)
                                               as marketable_any_channel,
       -- CP coverage. `missing_cp` is expected to be small but non-zero (accounts booked
       -- since the last closed income statement). If it is large, the CP anchor month is
       -- wrong or the brand is out of reporting scope -- do not report CP until it is
       -- explained, because a null-heavy CP mean is a statement about the populated rows.
       count_if(missing_cp)                    as missing_cp,
       round(sum(cp_6mo), 0)                   as cp_6mo_total,
       round(avg(cp_6mo), 2)                   as cp_6mo_avg
from audience_base;

-- The CP anchor actually used, printed so it appears in the run log. Anything other than
-- the last fully closed month means the income statement moved mid-analysis.
select max(ACTIVITY_MONTH) as cp_anchor_month_used
from EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT
where IS_INCOME_STATEMENT_AVAILABLE;
