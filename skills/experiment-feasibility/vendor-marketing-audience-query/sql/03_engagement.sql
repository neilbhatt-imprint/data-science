-- =====================================================================================
-- TRAILING 30 / 60 / 90-DAY OPEN AND CLICK RATES, for an audience defined in AUDIENCE_BASE
--
-- Build 01_audience_base.sql first. This script writes AUDIENCE_ENGAGEMENT (one row per
-- product account) and then reports pooled rates per audience cell.
--
-- ============================ METRIC DEFINITIONS, STATED ============================
-- Every vendor defines these differently. These are the house definitions and they are
-- the ones every Braze EDA in this repo uses. Do not silently substitute others.
--
--   message instance = (DISPATCH_ID, USER_ID). Verified unique on a 12.0M-row slice
--                      (11,991,200 rows -> 11,991,199 distinct pairs). SEND_ID is EMPTY;
--                      grouping by it yields one bucket. Always DISPATCH_ID.
--   delivered_Nd     = count of Delivery events in the trailing N days   <- DENOMINATOR
--                      Rates are on messages that LANDED, never on sends.
--   opened_human_Nd  = distinct message instances with a NON-MACHINE open
--   clicked_Nd       = distinct message instances with a click
--
--   open_rate_human  = opened_human / delivered      <- THE open-rate KPI
--   ctr              = clicked      / delivered
--   ctor             = clicked      / opened_human   <- cleanest read on copy/offer
--                      quality, because it conditions on a human having actually looked
--
-- ============================ THREE TRAPS, ALL LOAD-BEARING =========================
-- 1. MACHINE OPENS. 58% of every Open event in this warehouse is a machine open (Apple
--    Mail Privacy Protection and similar prefetchers) firing with no human involved.
--    MACHINE_OPEN is populated ONLY when true, so a null means "not flagged as machine"
--    and the human test is `MACHINE_OPEN is null`. Reporting a raw open rate overstates
--    attention by roughly 2.4x. Report open_rate_human as the KPI; keep open_rate_raw
--    beside it only for continuity with Braze dashboards.
--
-- 2. BOT CLICKS ARE UNFILTERABLE. IS_SUSPECTED_BOT_CLICK / SUSPECTED_BOT_CLICK_REASON
--    are entirely null in EMAIL_EVENT. Automated link scanners therefore cannot be
--    excluded, so every click number here is an UPPER BOUND. Say so on anything that
--    leaves the building.
--
-- 3. SERVICING MAIL SWAMPS MARKETING SIGNAL. TXN_STATEMENT opens at ~38% because people
--    genuinely want to know a statement is ready, and converts almost none of it to
--    clicks. Pooling servicing with marketing makes a brand look engaged while its
--    marketing is ignored, and makes "send more statements" look like a growth strategy.
--    The `marketing_only` CTE below excludes servicing, compliance and test programs.
--    A single portfolio open-rate target is actively misleading -- set targets WITHIN
--    category.
--
-- ============================ WHAT NOT TO DO WITH A PER-ACCOUNT RATE ================
-- A per-account open rate over 30 days is nearly useless as a targeting variable: the
-- modal account receives a handful of emails, so the rate takes values like 0, 0.5, 1
-- and is dominated by denominator noise. One account at 1/2 and another at 40/80 are not
-- comparable.
--   -> For TARGETING an individual, use RECENCY (human_open_recency_days) and COUNTS.
--      That is exactly why engagement_state is defined on recency, not on a rate.
--   -> For DESCRIBING a segment, use the POOLED rate (sum numerators / sum denominators)
--      with a Wilson interval, which is what Output 2 does.
-- Averaging per-account rates is a third thing and is wrong for both purposes: it weights
-- a 1-email account equally with a 100-email account.
-- =====================================================================================

use role SANDBOX_NEIL_BHATT;
use warehouse READER_WH;
use schema SANDBOX_PRD.SANDBOX_NEIL_BHATT;

create or replace transient table audience_engagement as
with params as (
    select current_date()::date as as_of_date
),

-- -------------------------------------------------------------------------------------
-- Program taxonomy, minimal. Full brand+category resolution lives in
-- /Users/neil/work/sql/_brand.sql; only the CATEGORY is needed here because the audience
-- is already brand-scoped, and skipping brand resolution avoids an extra join against
-- the 63.6M-row feeder.
--
-- Snowflake RLIKE / REGEXP_LIKE are implicitly FULL-STRING anchored --
-- 'CBH C8: Statement Here' RLIKE 'STATEMENT' is FALSE. Every substring test therefore
-- uses REGEXP_INSTR(...) > 0, which is unanchored. This one behaviour has silently
-- produced wrong category splits before.
-- -------------------------------------------------------------------------------------
prog as (
    select ID as prog_id, 'canvas' as prog_type, NAME as name,
           row_number() over (partition by ID order by UPDATED_AT desc) as rn
    from CONSUMER_PRD.BRAZE.CANVAS
    where coalesce(_FIVETRAN_DELETED, false) = false
    union all
    select ID, 'campaign', NAME,
           row_number() over (partition by ID order by UPDATED_AT desc)
    from CONSUMER_PRD.BRAZE.CAMPAIGN
    where coalesce(_FIVETRAN_DELETED, false) = false
),
msg_dim as (
    select
        prog_id, prog_type, name,
        case
            when regexp_instr(upper(name), '(^|[^A-Z0-9])(TEST|TESTING|DNU|DUMMY|DEMO)([^A-Z0-9]|$)') > 0
                 or upper(name) like 'COPY OF%' or upper(name) like 'INC-%'
                 or upper(name) like 'INC %'                                   then 'TEST_INTERNAL'
            when regexp_instr(upper(name), '(EMOB|ONBOARD)') > 0                then 'ONBOARDING'
            when regexp_instr(upper(name), 'STATEMENT') > 0                     then 'TXN_STATEMENT'
            when regexp_instr(upper(name), '(AUTOPAY|PAYMENT|PAST DUE|PASTDUE|DELINQ|BILL)') > 0
                                                                                then 'TXN_PAYMENT'
            -- COMPLIANCE absorbs two families that READ as marketing from their names but
            -- are regulatory notices, and which otherwise win "best copy" leaderboards on
            -- high opens with ~0% CTOR:
            --   EOPI = end-of-promotional-interest / statement-terms change notice
            --   CLD  = credit line DECREASE, an adverse-action notice. CLI (increase) is a
            --          genuine growth intervention and stays in CREDIT_LINE.
            when regexp_instr(upper(name), '(PRIVACY|NOTICE|TERMS|LEGAL|SECURITY|REMEDIATION|COMPLIANCE|EOPI)') > 0
                 or regexp_instr(upper(name), '(^|[^A-Z0-9])CLD([^A-Z0-9]|$)') > 0
                 or regexp_instr(upper(name), 'CREDIT LINE DECREASE') > 0       then 'COMPLIANCE'
            when regexp_instr(upper(name), '(PHYSICAL CARD|CARD COMING|CARD SHIPPED|VIRTUAL CARD|PIN)') > 0
                                                                                then 'CARD_SERVICING'
            when regexp_instr(upper(name), '(CONVERSION|CONVERT|ACCEPT OFFER)') > 0
                 or regexp_instr(upper(name), '(^|[^A-Z0-9])AO([^A-Z0-9]|$)') > 0 then 'CONVERSION'
            when regexp_instr(upper(name), '(^|[^A-Z0-9])CLI([^A-Z0-9]|$)') > 0
                 or regexp_instr(upper(name), 'CREDIT LINE') > 0                then 'CREDIT_LINE'
            when regexp_instr(upper(name), '(OFFER|REWARD|2X|3X|LTO|SALE|DISCOUNT|BOGO|PROMO|CASH BACK)') > 0
                                                                                then 'PROMOTIONAL'
            when regexp_instr(upper(name), '(ENGAGEMENT|ENG SERIES|NURTURE|REENGAGE|RE-ENGAGE|VALUEPROP|VALUE PROP)') > 0
                                                                                then 'ENGAGEMENT'
            when regexp_instr(upper(name), '(SURVEY|NPS)') > 0                  then 'SURVEY'
            else                                                                     'OTHER'
        end as msg_category
    from prog where rn = 1
),

-- Marketing-only email events for this audience's consumers.
-- JOIN KEY: EXTERNAL_USER_ID = CONSUMER_UUID. Braze has two external-ID spaces --
-- INBOUND events key on consumer_uuid, OUTBOUND CDI stores key on product_account_uuid.
-- They are disjoint, so the wrong one returns zero rows with no error.
marketing_only as (
    select
        e.EXTERNAL_USER_ID                          as consumer_uuid,
        e.DISPATCH_ID || '|' || e.USER_ID           as msg,
        e.EVENT_TYPE,
        e.MACHINE_OPEN,
        e.TIME,
        datediff('day', e.TIME, p.as_of_date)       as days_ago,
        d.msg_category
    from CONSUMER_PRD.BRAZE.EMAIL_EVENT e
    cross join params p
    join msg_dim d
      on  d.prog_id   = coalesce(e.CANVAS_ID, e.CAMPAIGN_ID)
      and d.prog_type = iff(e.CANVAS_ID is not null, 'canvas', 'campaign')
    where e.EXTERNAL_USER_ID in (select CONSUMER_UUID from audience_base)
      and e.TIME >= dateadd('day', -90, p.as_of_date)
      and e.TIME <  dateadd('day', 1, p.as_of_date)
      -- marketing scope: servicing, compliance and test traffic removed (trap 3 above)
      and d.msg_category not in ('TXN_STATEMENT', 'TXN_PAYMENT', 'COMPLIANCE',
                                 'CARD_SERVICING', 'TEST_INTERNAL')
),

per_consumer as (
    select
        consumer_uuid,
        -- 30-day window
        count_if(EVENT_TYPE = 'users.messages.email.Delivery' and days_ago < 30) as delivered_30d,
        count(distinct iff(EVENT_TYPE = 'users.messages.email.Open'
                           and MACHINE_OPEN is null and days_ago < 30, msg, null)) as opened_human_30d,
        count(distinct iff(EVENT_TYPE = 'users.messages.email.Open'
                           and days_ago < 30, msg, null))                          as opened_any_30d,
        count(distinct iff(EVENT_TYPE = 'users.messages.email.Click'
                           and days_ago < 30, msg, null))                          as clicked_30d,
        -- 60-day window
        count_if(EVENT_TYPE = 'users.messages.email.Delivery' and days_ago < 60) as delivered_60d,
        count(distinct iff(EVENT_TYPE = 'users.messages.email.Open'
                           and MACHINE_OPEN is null and days_ago < 60, msg, null)) as opened_human_60d,
        count(distinct iff(EVENT_TYPE = 'users.messages.email.Open'
                           and days_ago < 60, msg, null))                          as opened_any_60d,
        count(distinct iff(EVENT_TYPE = 'users.messages.email.Click'
                           and days_ago < 60, msg, null))                          as clicked_60d,
        -- 90-day window
        count_if(EVENT_TYPE = 'users.messages.email.Delivery' and days_ago < 90) as delivered_90d,
        count(distinct iff(EVENT_TYPE = 'users.messages.email.Open'
                           and MACHINE_OPEN is null and days_ago < 90, msg, null)) as opened_human_90d,
        count(distinct iff(EVENT_TYPE = 'users.messages.email.Open'
                           and days_ago < 90, msg, null))                          as opened_any_90d,
        count(distinct iff(EVENT_TYPE = 'users.messages.email.Click'
                           and days_ago < 90, msg, null))                          as clicked_90d,
        -- negative outcomes: pressure costs you the address, so carry them with the rates
        count_if(EVENT_TYPE = 'users.messages.email.Unsubscribe' and days_ago < 90) as unsubs_90d,
        count_if(EVENT_TYPE = 'users.messages.email.MarkAsSpam'  and days_ago < 90) as spam_90d,
        -- email pressure: sends per week over the window, for fatigue cuts
        round(count_if(EVENT_TYPE = 'users.messages.email.Delivery' and days_ago < 90)
              / 12.857, 2)                                                          as emails_per_week_90d
    from marketing_only
    group by 1
)

-- Fan the consumer-grain engagement back onto the product-account grain of the audience.
-- This is a DELIBERATE one-to-many: inbound Braze events exist only at consumer grain, so
-- a consumer with two cards has the same engagement attributed to both rows. Account-grain
-- counts therefore DOUBLE-COUNT messages for multi-card holders. 98.3% of consumers hold
-- exactly one brand so the distortion is small, but when reporting message volumes rather
-- than account counts, aggregate at consumer grain instead.
select
    b.PRODUCT_ACCOUNT_UUID,
    b.CONSUMER_UUID,
    b.brand,
    b.engagement_state,
    b.reachability_state,
    b.marketable_email,
    b.risk_suppressed,
    b.tenure_band,
    b.activation_status,
    b.spend_90d,
    b.txns_90d,
    b.human_open_recency_days,
    coalesce(c.delivered_30d, 0)     as delivered_30d,
    coalesce(c.opened_human_30d, 0)  as opened_human_30d,
    coalesce(c.opened_any_30d, 0)    as opened_any_30d,
    coalesce(c.clicked_30d, 0)       as clicked_30d,
    coalesce(c.delivered_60d, 0)     as delivered_60d,
    coalesce(c.opened_human_60d, 0)  as opened_human_60d,
    coalesce(c.opened_any_60d, 0)    as opened_any_60d,
    coalesce(c.clicked_60d, 0)       as clicked_60d,
    coalesce(c.delivered_90d, 0)     as delivered_90d,
    coalesce(c.opened_human_90d, 0)  as opened_human_90d,
    coalesce(c.opened_any_90d, 0)    as opened_any_90d,
    coalesce(c.clicked_90d, 0)       as clicked_90d,
    coalesce(c.unsubs_90d, 0)        as unsubs_90d,
    coalesce(c.spam_90d, 0)          as spam_90d,
    coalesce(c.emails_per_week_90d, 0) as emails_per_week_90d,
    -- per-account booleans. These, not per-account rates, are the usable targeting
    -- signals at individual grain (see the note at the top).
    coalesce(c.delivered_90d, 0) > 0     as mailed_90d,
    coalesce(c.opened_human_90d, 0) > 0  as opened_90d,
    coalesce(c.clicked_90d, 0) > 0       as clicked_ever_90d
from audience_base b
left join per_consumer c on c.consumer_uuid = b.CONSUMER_UUID
;

-- ------------------------------------------------------------- GRAIN GUARD (zero rows)
select PRODUCT_ACCOUNT_UUID, count(*) from audience_engagement group by 1 having count(*) <> 1;

-- =============================== OUTPUT 1: POOLED RATES BY WINDOW ====================
-- The headline table. Pooled = sum(numerators) / sum(denominators), which is the only
-- correct way to aggregate rates. Denominator is accounts-level delivered messages among
-- the MAILABLE population, since a rate over unmailable accounts is meaningless.
with pooled as (
    select '30d' as window, 1 as ord,
           sum(delivered_30d) as delivered, sum(opened_human_30d) as opened_human,
           sum(opened_any_30d) as opened_any, sum(clicked_30d) as clicked
    from audience_engagement where marketable_email
    union all
    select '60d', 2, sum(delivered_60d), sum(opened_human_60d),
           sum(opened_any_60d), sum(clicked_60d)
    from audience_engagement where marketable_email
    union all
    select '90d', 3, sum(delivered_90d), sum(opened_human_90d),
           sum(opened_any_90d), sum(clicked_90d)
    from audience_engagement where marketable_email
)
select
    window,
    delivered,
    opened_human,
    clicked,
    round(100.0 * opened_human / nullif(delivered, 0), 2)    as open_rate_human_pct,
    round(100.0 * opened_any   / nullif(delivered, 0), 2)    as open_rate_raw_pct,
    round(100.0 * clicked      / nullif(delivered, 0), 3)    as ctr_pct,
    round(100.0 * clicked      / nullif(opened_human, 0), 2) as ctor_pct,
    -- machine share: how much of the raw open rate is not a human. Expect ~58% portfolio.
    round(100.0 * (1 - opened_human / nullif(opened_any, 0)), 1) as machine_share_pct
from pooled
order by ord;

-- ====================== OUTPUT 2: POOLED RATES BY CELL, WITH WILSON CIs ==============
-- Wilson score 95% interval, closed form, computed in SQL. Needed because cell sizes vary
-- by orders of magnitude -- identical point estimates carry very different weight, and a
-- small cell's apparent ranking is usually not reliable. Normal-approximation intervals
-- misbehave at rates near 0, which is where CTR lives, so Wilson rather than Wald.
--
-- >>> EDIT the GROUP BY dimension to whatever the conversation is actually about:
--     tenure_band | activation_status | off_merchant_status | brand | spend decile
--
-- *** DO NOT GROUP THIS BY engagement_state OR reachability_state. ***
-- Both are DEFINED from open/click recency, so crossing them against an open rate is
-- circular: LAPSED and NEVER_ENGAGED return 0.00% by construction, not as a finding, and
-- the table looks like a dramatic result while containing no information. Use those two
-- axes for REACH and VALUE questions (Outputs 3 and 4), never for rate questions.
with agg as (
    select
        tenure_band                           as cell,
        count(*)                              as accounts,
        sum(delivered_90d)                    as delivered,
        sum(opened_human_90d)                 as opened_human,
        sum(clicked_90d)                      as clicked
    from audience_engagement
    where marketable_email
    group by 1
),
rates as (
    select cell, accounts, delivered, opened_human, clicked,
           opened_human / nullif(delivered, 0) as p_open,
           clicked      / nullif(delivered, 0) as p_ctr,
           delivered                           as n
    from agg
)
select
    cell,
    accounts,
    delivered,
    round(100.0 * p_open, 2)                                          as open_rate_human_pct,
    round(100.0 * ((p_open + 1.959964*1.959964/(2*n)
           - 1.959964 * sqrt(p_open*(1-p_open)/n + 1.959964*1.959964/(4*n*n)))
          / (1 + 1.959964*1.959964/n)), 2)                            as open_lo_pct,
    round(100.0 * ((p_open + 1.959964*1.959964/(2*n)
           + 1.959964 * sqrt(p_open*(1-p_open)/n + 1.959964*1.959964/(4*n*n)))
          / (1 + 1.959964*1.959964/n)), 2)                            as open_hi_pct,
    round(100.0 * p_ctr, 3)                                           as ctr_pct,
    round(100.0 * ((p_ctr + 1.959964*1.959964/(2*n)
           - 1.959964 * sqrt(p_ctr*(1-p_ctr)/n + 1.959964*1.959964/(4*n*n)))
          / (1 + 1.959964*1.959964/n)), 3)                            as ctr_lo_pct,
    round(100.0 * ((p_ctr + 1.959964*1.959964/(2*n)
           + 1.959964 * sqrt(p_ctr*(1-p_ctr)/n + 1.959964*1.959964/(4*n*n)))
          / (1 + 1.959964*1.959964/n)), 3)                            as ctr_hi_pct,
    round(100.0 * clicked / nullif(opened_human, 0), 2)               as ctor_pct
from rates
where delivered > 0
order by delivered desc;

-- ===================== OUTPUT 3: ACCOUNT-LEVEL REACH, NOT MESSAGE-LEVEL =============
-- The question a marketer actually asks: of the people we can mail, how many did we mail,
-- and how many of those responded at all? These are ACCOUNT percentages, not message
-- percentages, and they are usually far higher than the message rates -- an account with
-- 8 emails has 8 chances to open once. Do not compare these to the Output 1 numbers.
--
-- The response columns here ARE partly circular against engagement_state (see Output 2's
-- warning) -- that is fine and intended for this table, because the column of interest is
-- PCT_MAILED_90D, which is not. Read that column: if the LAPSED cell is being mailed at a
-- similar rate to ACTIVE, the brand is spending its sending reputation on people who
-- demonstrably do not read, and a suppression audience (A12) is the cheapest available win.
select
    engagement_state,
    count(*)                                                            as mailable_accounts,
    count_if(mailed_90d)                                                as mailed_90d,
    round(100.0 * count_if(mailed_90d) / count(*), 1)                   as pct_mailed_90d,
    count_if(opened_90d)                                                as opened_90d,
    round(100.0 * count_if(opened_90d)
          / nullif(count_if(mailed_90d), 0), 1)                         as pct_of_mailed_opened,
    count_if(clicked_ever_90d)                                          as clicked_90d,
    round(100.0 * count_if(clicked_ever_90d)
          / nullif(count_if(mailed_90d), 0), 1)                         as pct_of_mailed_clicked,
    round(avg(emails_per_week_90d), 2)                                  as avg_emails_per_week,
    sum(unsubs_90d)                                                     as unsubs_90d,
    sum(spam_90d)                                                       as spam_90d
from audience_engagement
where marketable_email
group by 1
order by mailable_accounts desc;

-- ============== OUTPUT 4: DOES ENGAGEMENT TRACK VALUE? (the targeting question) ======
-- Cross engagement against CP (the northstar) and spend. The point is to find out whether
-- attention and value coincide for this brand -- if the high-CP cells are LAPSED, the
-- brand has a reach problem rather than an offer problem, and copy testing will not fix
-- it. CP and spend can disagree sharply: a high-spend transactor who never revolves can
-- be CP-negative after rewards and interchange costs, so rank on CP and carry spend
-- alongside rather than the other way round.
select
    b.engagement_state_email,
    count(*)                                              as accounts,
    round(sum(b.cp_6mo) / 1e6, 2)                         as cp_6mo_mm,
    round(100.0 * sum(b.cp_6mo) / sum(sum(b.cp_6mo)) over (), 1) as pct_of_cp,
    round(avg(b.cp_6mo), 2)                               as avg_cp_6mo,
    round(median(b.cp_6mo), 2)                            as med_cp_6mo,
    round(100.0 * count_if(b.cp_positive_6mo) / count(*), 1) as pct_cp_positive,
    round(median(b.spend_90d), 0)                         as med_spend_90d,
    round(sum(b.spend_90d) / 1e6, 2)                      as total_spend_90d_mm,
    round(100.0 * count_if(b.txns_90d > 0) / count(*), 1) as pct_spender_90d
from audience_engagement e
join audience_base b on b.PRODUCT_ACCOUNT_UUID = e.PRODUCT_ACCOUNT_UUID
where e.marketable_email
group by 1
order by cp_6mo_mm desc;

-- ================== OUTPUT 5: APP CHANNEL ENGAGEMENT -- push and in-app =============
-- The app side of the analysis, reported separately because the arithmetic differs.
--
-- >>> PUSH HAS NO DELIVERY EVENT. Only Send, Open, Bounce, Abort exist (portfolio: 10.44M
--     sends, 437,699 opens, 18,535 bounces, 4,350 aborts). So a push open rate is
--     denominated on SENDS and is NOT comparable to an email open rate, which is
--     denominated on deliveries. Never put the two in the same column.
-- >>> PUSH HAS NO CLICK EVENT. Open is the only response signal that exists.
-- >>> Portfolio push open rate is ~4% against a 15-25% financial-services norm. Two
--     structural causes, visible in the data rather than inferred: only 432k users have a
--     push_subscribe attribute set at all (against 1.70M with email_subscribe), and push
--     Open is recorded only when the app processes the tap -- so the ceiling is the app
--     install base, not the copy. Judge push as a REINFORCEMENT channel for onboarding,
--     not a standalone channel.
select
    b.tenure_band,
    count(*)                                                      as accounts,
    count_if(b.marketable_push)                                   as marketable_push,
    sum(b.push_sends_90d)                                         as push_sends_90d,
    sum(b.push_opens_90d)                                         as push_opens_90d,
    -- denominated on SENDS, not deliveries. See the warning above.
    round(100.0 * sum(b.push_opens_90d)
          / nullif(sum(b.push_sends_90d), 0), 2)                  as push_open_rate_pct,
    round(100.0 * count_if(b.push_opens_90d > 0)
          / nullif(count_if(b.push_sends_90d > 0), 0), 1)         as pct_of_pushed_opened,
    -- in-app: impressions are reach; "clicks" include dismiss taps, so they are
    -- interactions, not intent, and must not be read as a CTR
    sum(b.iam_impressions_90d)                                    as iam_impressions_90d,
    sum(b.iam_clicks_90d)                                         as iam_interactions_90d,
    round(100.0 * count_if(b.app_events_30d > 0) / count(*), 1)    as pct_app_active_30d,
    round(sum(b.cp_6mo) / 1e6, 2)                                 as cp_6mo_mm
from audience_base b
where b.marketable_email or b.marketable_push or b.marketable_inapp
group by 1
order by accounts desc;

-- ============ OUTPUT 6: CHANNEL CROSS-ENGAGEMENT -- who is live on which channel =====
-- The routing decision, at engagement level rather than eligibility level. The cell to
-- look for is (email LAPSED/NEVER_ENGAGED) x (app ACTIVE/COOLING): accounts the email
-- programme has written off that the app can still reach. That is the recoverable pool,
-- and it is invisible in any single-channel view.
select
    b.engagement_state_email                                      as email_state,
    b.engagement_state_app                                        as app_state,
    count(*)                                                      as accounts,
    round(100.0 * count(*) / sum(count(*)) over (), 1)            as pct_of_mailable,
    round(sum(b.cp_6mo) / 1e6, 2)                                 as cp_6mo_mm,
    round(100.0 * sum(b.cp_6mo) / sum(sum(b.cp_6mo)) over (), 1)  as pct_of_cp,
    round(median(b.cp_6mo), 2)                                    as med_cp_6mo,
    round(median(b.spend_90d), 0)                                 as med_spend_90d,
    round(100.0 * count_if(b.marketable_push) / count(*), 1)      as pct_push_capable
from audience_base b
where b.marketable_email or b.marketable_push or b.marketable_inapp
group by 1, 2
order by cp_6mo_mm desc;
