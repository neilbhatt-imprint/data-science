-- =====================================================================================
-- Phase 0 · 0.3 Audience Sizing — read-only funnel template
--
-- Derived from the HEBCM digital-wallet audience query, with three deliberate changes.
-- The original is NOT vendored here on purpose: it is superseded and carries all three
-- of the defects below, so a reader who found it would be tempted to reuse broken SQL.
-- Everything it did correctly is reproduced in this file, with its reasoning in comments.
--
--   1. READ-ONLY. The original opened SANDBOX_NEIL_BHATT and wrote a transient table.
--      Phase 0 informs a go/no-go that may kill the idea, so it leaves nothing behind
--      and needs no CREATE privilege. The base is a CTE, re-scanned per query.
--   2. SUPPRESSION COMES FROM THE MART. The original hand-rolled six risk CTEs plus
--      SANDBOX_PRD.SANDBOX_HTOO.CLD_JUN2026_ALL_RISKY — a one-off June 2026 sandbox
--      table owned by another user. MRT__DAILY_MARKETING_SUPPRESSION_FLAGS is the house
--      standard, rebuilt daily, unique on (PRODUCT_ACCOUNT_UUID, AS_OF_DATE), and it
--      carries each reason as its own flag so the waterfall still attributes every drop.
--      It also fixes the keying bug the original documented: the rejected-payments rule
--      keyed on PRODUCT_ACCOUNT_UUID matched 3 accounts in the entire book, because that
--      column is populated on only 11% of PAYMENT rows.
--   3. EMAIL REACH UNIONS BRAZE v1 AND v2. The original read v1 only. The two feeds are
--      disjoint and both live; v1 alone covers ~42% of November mail. They also key on
--      different entities. See references/braze-sources.md before editing this block.
--
-- Conventions kept from the original because each was verified against the data:
--   * Gates are carried as FLAGS, never pre-filtered, so each drop can be attributed.
--   * MRT_DO_NOT_CONTACT__CHANNEL_COMPILATION is unique on neither consumer_uuid nor
--     credit_line_uuid, so it must be pre-aggregated with BOOLOR_AGG or it fans out the
--     account grain and silently inflates every count downstream.
--   * Mobile events carry CONSUMER_UUID + PRODUCT_UUID but PRODUCT_ACCOUNT_UUID is NULL
--     on 100% of rows, so event joins use (consumer_uuid, product_uuid).
--   * Purchases are stored with a NEGATIVE amount, hence -sum(amount) for spend.
--
-- Fill the three >>> EDIT blocks. Record the result under `Audience build SQL` in
-- Appendix B — Data Lineage.
-- =====================================================================================

with params as (

    select
        -- >>> EDIT 1: brand. MERCHANT_COMBNAME when two shortnames are one brand
        -- (HEBCM = HEB + CM; KROG spans 19 banners and the shortname ships half the
        -- audience). Check references in the vendored audience skill's tables.md.
        'HEBCM'::varchar as brand
        , (select max(AS_OF_DATE)
           from EDW_PRD.MARTS.MRT__DAILY_MARKETING_SUPPRESSION_FLAGS) as as_of_date
        , 90 as reach_window_days

)

-- ========================= 1. ACCOUNT UNIVERSE + BEHAVIOURAL CUT ======================
, accounts as (

    select
        a.PRODUCT_ACCOUNT_UUID
        , a.CONSUMER_UUID
        , a.CREDIT_LINE_UUID
        , a.PRODUCT_UUID
        , a.MERCHANT_SHORTNAME as brand
        , a.BOOK_DATE_EST
        , datediff('month', a.BOOK_DATE_EST, current_date) as account_age_months
        , a.IS_CARD_IN_DIGITAL_WALLET
    from EDW_PRD.MARTS.MRT_PUBLIC__DIM_PRODUCT_ACCOUNTS as a
    cross join params as p
    where a.MERCHANT_COMBNAME = p.brand
        and a.STATUS_V2 = 'OPEN'
        and a.IS_BOOKED = true
        and not coalesce(a.IS_TEST_ACCOUNT, false)
        -- STATUS_V2 = 'OPEN' already excludes these three on most brands; retained
        -- because it is the house suppression standard and the redundancy is free.
        and not (a.STATUS_REASON_V2 = 'FROZEN' and a.STATUS_REASON_CODE_V2 = 'UNDER_INVESTIGATION')
        and not (a.STATUS_REASON_V2 = 'FRAUD' and a.STATUS_REASON_CODE_V2 = 'FIRST_PARTY_FRAUD')
        and not (a.STATUS_REASON_V2 = 'IMPRINT_REVOKED' and a.STATUS_REASON_CODE_V2 = 'TERMS_VIOLATION')

)

, brand_products as (select distinct PRODUCT_UUID from accounts)

-- >>> EDIT 2: the behavioural predicate that defines the audience. Shown here as the
-- wallet example: accounts that have never fired `merchant_card_in_wallet`. Replace the
-- event name, or replace this CTE entirely with the spend/dormancy cut the request names.
, behaviour_event as (

    select
        e.CONSUMER_UUID
        , e.PRODUCT_UUID
        , min(e.EVENT_CREATED_AT) as first_event_at
    from EDW_PRD.MARTS.MRT_PUBLIC__FCT_MOBILE_EVENTS as e
    where e.EVENT_NAME = 'merchant_card_in_wallet'
        and e.CONSUMER_UUID is not null
        and e.PRODUCT_UUID in (select PRODUCT_UUID from brand_products)
    group by 1, 2

)

-- ============================== 2. RISK SUPPRESSION ===================================
-- Canonical. 99.85% of open booked accounts are present; a missing row is treated as
-- not suppressed, and the coverage figure is reported in the funnel so that assumption
-- is visible rather than buried.
, suppression as (

    select
        s.PRODUCT_ACCOUNT_UUID
        , s.IS_GLOBALLY_SUPPRESSED as sup_any
        , s.IS_HIGH_FPF_SCORE as sup_high_fpf
        , s.HAS_DELINQUENCY_LAST_6M as sup_delinquent_6m
        , s.HAS_PENDING_DISPUTE_LAST_6M as sup_pending_dispute_6m
        , s.HAS_REJECTED_DISPUTE_LAST_6M as sup_rejected_dispute_6m
        , s.HAS_BAD_PAYMENT_LAST_6M as sup_bad_payments_6m
        , s.HAS_PROACTIVE_ONE_TIME_CLD_LAST_90D as sup_proactive_cld_90d
    from EDW_PRD.MARTS.MRT__DAILY_MARKETING_SUPPRESSION_FLAGS as s
    cross join params as p
    where s.AS_OF_DATE = p.as_of_date

)

-- ================================= 3. CONSENT =========================================
-- Channel consent is independent: an email opt-out suppresses email only. Only
-- is_opt_out and dnc_cease_desist cross channels. dnc_braze is an email signal, so
-- gating push on it hides app-reachable accounts.
, dnc as (

    select
        CONSUMER_UUID
        , boolor_agg(coalesce(EMAIL_GENERAL, false)) as dnc_email
        , boolor_agg(coalesce(SMS_GENERAL, false)) as dnc_sms
        , boolor_agg(coalesce(IS_NETTEL_CEASE_AND_DESIST, false)) as dnc_cease_desist
        , boolor_agg(coalesce(BRAZE, 0) > 0) as dnc_braze
    from EDW_PRD.MARTS.MRT_DO_NOT_CONTACT__CHANNEL_COMPILATION
    where CONSUMER_UUID is not null
    group by 1

)

-- MRT_PUBLIC__DIM_PROFILES, not ANALYTICS__PROFILES. The original query and the vendored
-- audience skill both read `IS_OPT_OUT` from EDW_PRD.ANALYTICS.ANALYTICS__PROFILES, which
-- has no such column — that table carries AGE_IN_YEARS and address but no opt-out. The
-- column lives portfolio-wide on MRT_PUBLIC__DIM_PROFILES (unique on CONSUMER_UUID,
-- 3,056,634 rows, 1,195 opted out) and otherwise only on per-program profile tables
-- (ANALYTICS_BB__PROFILES, ANALYTICS_BKNG__PROFILES, ANALYTICS_BOOK__ACCOUNTS).
, profiles as (

    select
        CONSUMER_UUID
        , coalesce(IS_OPT_OUT, false) as is_opt_out
    from EDW_PRD.MARTS.MRT_PUBLIC__DIM_PROFILES

)

-- =================== 4. CHANNEL REACH — email and app sized SEPARATELY =================
-- Never report one combined "reachable" number. 0.4 takes the relevant channel's figure,
-- not a sum.
--
-- Email: both Braze feeds, unioned. They share no event IDs and no canvases, so this
-- adds rather than double-counts. v1 keys on CONSUMER_UUID and v2 on
-- PRODUCT_ACCOUNT_UUID, so v2 is translated to consumer grain to match v1. Note the
-- column suffix differs: _EST in v1, _ET in v2.
, email_reach as (

    select distinct consumer_uuid
    from (

        select
            e.EXTERNAL_USER_ID as consumer_uuid
        from EDW_STAGING_PRD.STG_BRAZE.STG_BRAZE__EMAIL_EVENT as e
        cross join params as p
        -- EVENT_TYPE is fully qualified in both feeds: 'users.messages.email.Delivery',
        -- never bare 'Delivery'. A bare comparison silently returns zero rows.
        where e.EVENT_TYPE = 'users.messages.email.Delivery'
            and e.TIME_AT_EST >= dateadd('day', -p.reach_window_days, current_date)

        union all

        select
            a.CONSUMER_UUID
        from EDW_STAGING_PRD.STG_BRAZE_V2.STG_BRAZE_V2__EMAIL_EVENT as e
        inner join EDW_PRD.MARTS.MRT_PUBLIC__DIM_PRODUCT_ACCOUNTS as a
            on a.PRODUCT_ACCOUNT_UUID = e.EXTERNAL_USER_ID
        cross join params as p
        where e.EVENT_TYPE = 'users.messages.email.Delivery'
            and e.TIME_AT_ET >= dateadd('day', -p.reach_window_days, current_date)

    )

)

-- App: push capability is inferred from an observed app event, which under-counts.
-- Say so in the Notes column. Push and IAM events themselves exist in Braze v1 only.
, app_reach as (

    select distinct e.CONSUMER_UUID
    from EDW_PRD.MARTS.MRT_PUBLIC__FCT_MOBILE_EVENTS as e
    cross join params as p
    where e.CONSUMER_UUID is not null
        and e.PRODUCT_UUID in (select PRODUCT_UUID from brand_products)
        and e.EVENT_CREATED_AT >= dateadd('day', -p.reach_window_days, current_date)

)

-- ================================ 5. ASSEMBLE =========================================
, base as (

    select
        a.PRODUCT_ACCOUNT_UUID
        , a.brand
        , a.account_age_months
        -- >>> EDIT 3: the target definition. Here: no wallet event AND the account-level
        -- boolean does not claim otherwise. Requiring the two agree holds out the
        -- ambiguous accounts rather than silently counting them as targets.
        , (be.CONSUMER_UUID is null
            and not coalesce(a.IS_CARD_IN_DIGITAL_WALLET, false)) as is_target
        , (s.PRODUCT_ACCOUNT_UUID is not null) as in_suppression_mart
        , coalesce(s.sup_any, false) as sup_any
        , coalesce(s.sup_high_fpf, false) as sup_high_fpf
        , coalesce(s.sup_delinquent_6m, false) as sup_delinquent_6m
        , coalesce(s.sup_pending_dispute_6m, false) as sup_pending_dispute_6m
        , coalesce(s.sup_rejected_dispute_6m, false) as sup_rejected_dispute_6m
        , coalesce(s.sup_bad_payments_6m, false) as sup_bad_payments_6m
        , coalesce(s.sup_proactive_cld_90d, false) as sup_proactive_cld_90d
        , (coalesce(pr.is_opt_out, false)
            or coalesce(dn.dnc_cease_desist, false)) as do_not_contact_any_channel
        , coalesce(dn.dnc_email, false) or coalesce(dn.dnc_braze, false) as dnc_email_any
        , (er.consumer_uuid is not null) as email_reachable
        , (ar.CONSUMER_UUID is not null) as app_reachable
    from accounts as a
    left join behaviour_event as be
        on be.CONSUMER_UUID = a.CONSUMER_UUID
            and be.PRODUCT_UUID = a.PRODUCT_UUID
    left join suppression as s
        on s.PRODUCT_ACCOUNT_UUID = a.PRODUCT_ACCOUNT_UUID
    left join dnc as dn
        on dn.CONSUMER_UUID = a.CONSUMER_UUID
    left join profiles as pr
        on pr.CONSUMER_UUID = a.CONSUMER_UUID
    left join email_reach as er
        on er.consumer_uuid = a.CONSUMER_UUID
    left join app_reach as ar
        on ar.CONSUMER_UUID = a.CONSUMER_UUID

)

-- ========================= 6. THE 0.3 FUNNEL, CUMULATIVE ==============================
-- Each step carries every gate above it. Email and app are reported as siblings at the
-- same step, never summed.
, funnel as (

    select 1 as step, 'Total eligible universe (brand + open + target behaviour)' as filter_name,
           count_if(is_target) as accounts from base
    union all
    select 2, 'After risk suppression gates',
           count_if(is_target and not sup_any) from base
    union all
    select 3, 'Contactable (not opted out, not cease-and-desist)',
           count_if(is_target and not sup_any and not do_not_contact_any_channel) from base
    union all
    select 4, 'Email-reachable, last 90 days',
           count_if(is_target and not sup_any and not do_not_contact_any_channel
                    and not dnc_email_any and email_reachable) from base
    union all
    select 5, 'App-reachable, last 90 days (push capability inferred — under-counts)',
           count_if(is_target and not sup_any and not do_not_contact_any_channel
                    and app_reachable) from base

)

-- Steps 4 and 5 are SIBLINGS: both are channel cuts of step 3, not of each other. A
-- plain lag() would divide app-reach by email-reach, which is meaningless and reads as a
-- collapse. Each sibling divides by step 3 explicitly.
select
    f.step
    , f.filter_name
    , f.accounts
    , round(100.0 * f.accounts
        / nullif(case when f.step <= 3
                      then lag(f.accounts) over (order by f.step)
                      else max(iff(f.step = 3, f.accounts, null)) over ()
                 end, 0), 1) as pct_of_prior_step
    , round(100.0 * f.accounts
        / nullif(max(iff(f.step = 1, f.accounts, null)) over (), 0), 1) as pct_of_universe
from funnel as f
order by f.step
;

-- =====================================================================================
-- Run this alongside the funnel and report it in Notes. A suppression-mart coverage
-- below ~99% means the `coalesce(sup_any, false)` assumption is doing real work and the
-- post-suppression count is optimistic.
-- =====================================================================================
-- select
--     count(*) as target_accounts
--     , count_if(in_suppression_mart) as in_mart
--     , round(100.0 * count_if(in_suppression_mart) / nullif(count(*), 0), 2) as pct_covered
--     , count_if(sup_high_fpf) as drop_high_fpf
--     , count_if(sup_delinquent_6m) as drop_delinquent_6m
--     , count_if(sup_pending_dispute_6m) as drop_pending_dispute
--     , count_if(sup_rejected_dispute_6m) as drop_rejected_dispute
--     , count_if(sup_bad_payments_6m) as drop_bad_payments
--     , count_if(sup_proactive_cld_90d) as drop_proactive_cld
-- from base where is_target;
