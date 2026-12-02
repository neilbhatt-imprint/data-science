-- =====================================================================================
-- GENERAL EDA ON KEY AUDIENCE ATTRIBUTES
-- financial demographics · credit line · spend · bureau · utilisation
--
-- Runs against AUDIENCE_BASE (01) and optionally AUDIENCE_ENGAGEMENT (03).
--
-- The job of this script is to answer "what do these people look like, and is this cut
-- actually different from the book?" -- not to produce a model. So every output follows
-- the same shape: a BASELINE column for the whole brand beside the AUDIENCE column, and
-- a lift or difference. A distribution without its baseline is unreadable: "mean credit
-- limit $2,400" means nothing until you know the book is $1,900.
--
-- ============================ CONVENTIONS THAT CHANGE THE NUMBERS ===================
-- 1. REPORT MEDIANS WITH MEANS, ALWAYS. Spend and balance are heavily right-skewed --
--    on HEBCM the 90-day mean is roughly 2-3x the median. A mean alone will be quoted
--    back to you as typical, and it is not typical of anyone.
-- 2. COVERAGE BEFORE CENTRAL TENDENCY. Every bureau and feature-store column has nulls,
--    and the null population is NOT random (thin-file, converted, recently booked). The
--    pct_populated column is part of the finding, not housekeeping. A clean-looking mean
--    on 40% coverage is a statement about the 40%.
-- 3. NULL IS A BAND, NOT A GAP. Every banding CASE here has an explicit Unknown arm
--    sorted last. Dropping nulls silently rebases every percentage in the table.
-- 4. ZERO IS NOT NULL. spend_90d = 0 means "mailable, measured, did not spend"; null
--    means "not measured". The 01 template coalesces transaction aggregates to 0 on
--    purpose and leaves bureau/feature columns null on purpose. Do not undo either.
-- =====================================================================================

use role SANDBOX_NEIL_BHATT;
use warehouse READER_WH;
use schema SANDBOX_PRD.SANDBOX_NEIL_BHATT;

-- >>> EDIT: the audience under discussion. Default = the mailable book.
--     Replace the predicate with the cut the conversation is about, e.g.
--       marketable_email and activation_status = 'ACTIVATED_NO_SPEND'
--       marketable_email and txns_90d = 0 and txns_life > 0        (dormant 3m+)
--       marketable_email and off_merch_txns_90d = 0 and txns_90d >= 3
create or replace temporary view aud as
select * from audience_base where marketable_email;

-- ===================== OUTPUT 0: COLUMN COVERAGE =====================================
-- Run this FIRST, every time. It tells you which of the outputs below you are allowed to
-- believe. Anything under ~70% populated gets a stated caveat; anything under ~30% should
-- not carry a headline number at all.
select 'cp_6mo (NORTHSTAR)'    as attribute, count(cp_6mo)             as populated,
       round(100.0 * count(cp_6mo) / count(*), 1)                      as pct_populated from aud
union all select 'cp_life',            count(cp_life),
       round(100.0 * count(cp_life) / count(*), 1)                     from aud
union all select 'consumer_age',       count(consumer_age),
       round(100.0 * count(consumer_age) / count(*), 1)                from aud
union all select 'credit_limit_orig',   count(credit_limit_orig),
       round(100.0 * count(credit_limit_orig) / count(*), 1)           from aud
union all select 'apr_orig',            count(apr_orig),
       round(100.0 * count(apr_orig) / count(*), 1)                    from aud
union all select 'vantage_orig',        count(vantage_orig),
       round(100.0 * count(vantage_orig) / count(*), 1)                from aud
union all select 'spend_propensity',    count(spend_propensity),
       round(100.0 * count(spend_propensity) / count(*), 1)            from aud
union all select 'utilization',         count(utilization),
       round(100.0 * count(utilization) / count(*), 1)                 from aud
union all select 'is_revolver',         count(is_revolver),
       round(100.0 * count(is_revolver) / count(*), 1)                 from aud
union all select 'has_autopay',         count(has_autopay),
       round(100.0 * count(has_autopay) / count(*), 1)                 from aud
union all select 'tu_bc34s (raw TU code)', count(tu_bc34s),
       round(100.0 * count(tu_bc34s) / count(*), 1)                    from aud
union all select 'tu_re33s (raw TU code)', count(tu_re33s),
       round(100.0 * count(tu_re33s) / count(*), 1)                    from aud
union all select 'tu_g001s (raw TU code)', count(tu_g001s),
       round(100.0 * count(tu_g001s) / count(*), 1)                    from aud
union all select 'ftr_spend_90d (feature store)', count(ftr_spend_90d),
       round(100.0 * count(ftr_spend_90d) / count(*), 1)               from aud
union all select 'geo_state',           count(geo_state),
       round(100.0 * count(geo_state) / count(*), 1)                   from aud
order by pct_populated desc;

-- ===================== OUTPUT 1: CONTINUOUS ATTRIBUTE SUMMARY ========================
-- Percentiles rather than mean/sd, because none of these are symmetric. p10/p90 is the
-- pair that tells you whether a targeting threshold is even separable.
with s as (
    -- CP first: it is the northstar and the column to lead with
    select 'cp_6mo (NORTHSTAR)' as attribute, 0 as ord, cp_6mo::float as v from aud
    union all select 'cp_3mo',             0.1, cp_3mo::float          from aud
    union all select 'cp_1mo',             0.2, cp_1mo::float          from aud
    union all select 'cp_life',            0.3, cp_life::float         from aud
    union all select 'cp_per_month_6mo',   0.4, cp_per_month_6mo::float from aud
    union all select 'consumer_age', 1, consumer_age::float            from aud
    union all select 'credit_limit_orig',    2, credit_limit_orig::float    from aud
    union all select 'apr_orig',             3, apr_orig::float             from aud
    union all select 'vantage_orig',         4, vantage_orig::float         from aud
    union all select 'spend_propensity',     5, spend_propensity::float     from aud
    union all select 'utilization',          6, utilization::float          from aud
    union all select 'spend_90d',            7, spend_90d::float            from aud
    union all select 'spend_life',           8, spend_life::float           from aud
    union all select 'txns_90d',             9, txns_90d::float             from aud
    union all select 'off_merch_spend_90d', 10, off_merch_spend_90d::float  from aud
    -- raw TU EADS142 codes: units and direction UNCONFIRMED, see 01_audience_base.sql
    union all select 'tu_bc34s',           11, tu_bc34s::float             from aud
    union all select 'tu_re33s',           12, tu_re33s::float             from aud
    union all select 'tu_g001s',           13, tu_g001s::float             from aud
    union all select 'account_age_months',  14, account_age_months::float   from aud
)
select
    attribute,
    count(v)                                            as n,
    round(avg(v), 2)                                    as mean,
    round(median(v), 2)                                 as p50,
    round(percentile_cont(0.10) within group (order by v), 2) as p10,
    round(percentile_cont(0.25) within group (order by v), 2) as p25,
    round(percentile_cont(0.75) within group (order by v), 2) as p75,
    round(percentile_cont(0.90) within group (order by v), 2) as p90,
    round(min(v), 2)                                    as min,
    round(max(v), 2)                                    as max,
    -- skew tell: >2 means the mean is not a usable summary on its own
    round(avg(v) / nullif(median(v), 0), 2)             as mean_over_median
from s
group by attribute, ord
order by ord;

-- ===================== OUTPUT 2: BANDED DISTRIBUTIONS, AUDIENCE vs BOOK =============
-- The core EDA table. INDEX = audience share / book share * 100. Read it as: 100 means
-- this band is represented exactly as in the book; 150 means 1.5x over-represented.
-- The index is what makes a cut defensible -- a band can hold 40% of the audience and
-- still be a non-finding if it holds 40% of the book.
with book as (select * from audience_base),
banded as (
    -- ---- age ----
    select 'age' as dim, case when consumer_age is null then '9 Unknown'
              when consumer_age < 25 then '1 18-24'  when consumer_age < 35 then '2 25-34'
              when consumer_age < 45 then '3 35-44'  when consumer_age < 55 then '4 45-54'
              when consumer_age < 65 then '5 55-64'  when consumer_age < 75 then '6 65-74'
              else '7 75+' end as band,
           PRODUCT_ACCOUNT_UUID, true as in_aud from aud
    union all
    select 'age', case when consumer_age is null then '9 Unknown'
              when consumer_age < 25 then '1 18-24'  when consumer_age < 35 then '2 25-34'
              when consumer_age < 45 then '3 35-44'  when consumer_age < 55 then '4 45-54'
              when consumer_age < 65 then '5 55-64'  when consumer_age < 75 then '6 65-74'
              else '7 75+' end,
           PRODUCT_ACCOUNT_UUID, false from book
    union all
    -- ---- credit line at origination ----
    select 'credit_limit', case when credit_limit_orig is null then '9 Unknown'
              when credit_limit_orig <  500 then '1 <500'
              when credit_limit_orig < 1000 then '2 500-999'
              when credit_limit_orig < 2000 then '3 1k-2k'
              when credit_limit_orig < 3500 then '4 2k-3.5k'
              when credit_limit_orig < 5000 then '5 3.5k-5k'
              else '6 5k+' end,
           PRODUCT_ACCOUNT_UUID, true from aud
    union all
    select 'credit_limit', case when credit_limit_orig is null then '9 Unknown'
              when credit_limit_orig <  500 then '1 <500'
              when credit_limit_orig < 1000 then '2 500-999'
              when credit_limit_orig < 2000 then '3 1k-2k'
              when credit_limit_orig < 3500 then '4 2k-3.5k'
              when credit_limit_orig < 5000 then '5 3.5k-5k'
              else '6 5k+' end,
           PRODUCT_ACCOUNT_UUID, false from book
    union all
    -- ---- Vantage 4 at origination. 1..299 are sentinel/no-score, not real scores ----
    select 'vantage', case when vantage_orig is null or vantage_orig < 300 then '9 No score'
              when vantage_orig < 580 then '1 <580 deep subprime'
              when vantage_orig < 620 then '2 580-619 subprime'
              when vantage_orig < 660 then '3 620-659 near prime'
              when vantage_orig < 720 then '4 660-719 prime'
              when vantage_orig < 780 then '5 720-779 prime plus'
              else '6 780+ super prime' end,
           PRODUCT_ACCOUNT_UUID, true from aud
    union all
    select 'vantage', case when vantage_orig is null or vantage_orig < 300 then '9 No score'
              when vantage_orig < 580 then '1 <580 deep subprime'
              when vantage_orig < 620 then '2 580-619 subprime'
              when vantage_orig < 660 then '3 620-659 near prime'
              when vantage_orig < 720 then '4 660-719 prime'
              when vantage_orig < 780 then '5 720-779 prime plus'
              else '6 780+ super prime' end,
           PRODUCT_ACCOUNT_UUID, false from book
    union all
    -- ---- utilisation ----
    select 'utilization', case when utilization is null then '9 Unknown'
              when utilization <= 0    then '1 0'
              when utilization < 0.10  then '2 1-9%'
              when utilization < 0.30  then '3 10-29%'
              when utilization < 0.60  then '4 30-59%'
              when utilization < 0.90  then '5 60-89%'
              else '6 90%+' end,
           PRODUCT_ACCOUNT_UUID, true from aud
    union all
    select 'utilization', case when utilization is null then '9 Unknown'
              when utilization <= 0    then '1 0'
              when utilization < 0.10  then '2 1-9%'
              when utilization < 0.30  then '3 10-29%'
              when utilization < 0.60  then '4 30-59%'
              when utilization < 0.90  then '5 60-89%'
              else '6 90%+' end,
           PRODUCT_ACCOUNT_UUID, false from book
    union all
    -- ---- 90-day spend ----
    select 'spend_90d', case
              when spend_90d <= 0   then '1 none'
              when spend_90d < 100  then '2 1-99'
              when spend_90d < 250  then '3 100-249'
              when spend_90d < 500  then '4 250-499'
              when spend_90d < 1000 then '5 500-999'
              when spend_90d < 2500 then '6 1k-2.5k'
              else '7 2.5k+' end,
           PRODUCT_ACCOUNT_UUID, true from aud
    union all
    select 'spend_90d', case
              when spend_90d <= 0   then '1 none'
              when spend_90d < 100  then '2 1-99'
              when spend_90d < 250  then '3 100-249'
              when spend_90d < 500  then '4 250-499'
              when spend_90d < 1000 then '5 500-999'
              when spend_90d < 2500 then '6 1k-2.5k'
              else '7 2.5k+' end,
           PRODUCT_ACCOUNT_UUID, false from book
    union all
    -- ---- CP band (northstar). Negative is its own band, not a low bucket. ----
    select 'cp_6mo', case when cp_6mo is null then '9 Unmeasured'
              when cp_6mo <= 0   then '1 negative or zero'
              when cp_6mo <  25  then '2 0-25'
              when cp_6mo < 100  then '3 25-100'
              when cp_6mo < 250  then '4 100-250'
              when cp_6mo < 500  then '5 250-500'
              else '6 500+' end,
           PRODUCT_ACCOUNT_UUID, true from aud
    union all
    select 'cp_6mo', case when cp_6mo is null then '9 Unmeasured'
              when cp_6mo <= 0   then '1 negative or zero'
              when cp_6mo <  25  then '2 0-25'
              when cp_6mo < 100  then '3 25-100'
              when cp_6mo < 250  then '4 100-250'
              when cp_6mo < 500  then '5 250-500'
              else '6 500+' end,
           PRODUCT_ACCOUNT_UUID, false from book
    union all
    -- ---- tenure ----
    select 'tenure', tenure_band, PRODUCT_ACCOUNT_UUID, true  from aud
    union all
    select 'tenure', tenure_band, PRODUCT_ACCOUNT_UUID, false from book
)
select
    dim,
    band,
    count_if(in_aud)                                                        as aud_accounts,
    round(100.0 * count_if(in_aud)
          / sum(count_if(in_aud)) over (partition by dim), 1)               as aud_pct,
    count_if(not in_aud)                                                    as book_accounts,
    round(100.0 * count_if(not in_aud)
          / sum(count_if(not in_aud)) over (partition by dim), 1)           as book_pct,
    round(100.0 * (count_if(in_aud) / sum(count_if(in_aud)) over (partition by dim))
          / nullif(count_if(not in_aud)
                   / sum(count_if(not in_aud)) over (partition by dim), 0), 0) as index_vs_book
from banded
group by dim, band
order by dim, band;

-- ============== OUTPUT 3: VALUE DECILES -- ON CP, THE NORTHSTAR ======================
-- Where the profit actually is. Concentration is the finding: it decides whether an
-- intervention should chase reach or chase depth. The channel columns say whether you can
-- even talk to the deciles that matter.
--
-- DECILED ON CP, NOT SPEND, because the two disagree and CP is the metric we are judged
-- on. A high-spend transactor who never revolves can be CP-NEGATIVE once rewards and
-- interchange costs land, so a spend decile will rank value-destroying accounts top.
-- `spend_90d_mm` is kept beside CP precisely so the disagreement is visible.
--
-- Decile 1 = highest CP. Note CP deciles routinely span positive AND negative: the bottom
-- deciles are not "low value", they are LOSS-MAKING, and the right intervention for them
-- (reduce cost, migrate behaviour, or stop mailing) is not the same as for a low-CP
-- profitable account. `pct_cp_positive` is what distinguishes those two cases.
with d as (
    select
        ntile(10) over (order by cp_6mo desc nulls last) as decile,
        cp_6mo, cp_positive_6mo, cp_per_month_6mo,
        interest_fee_rev_6mo, interchange_6mo, rewards_cost_6mo, net_charge_off_6mo,
        spend_90d, txns_90d, credit_limit_orig, utilization, vantage_orig,
        consumer_age, is_revolver, offers_live,
        engagement_state_email, engagement_state_app,
        app_active_12m, deliverable_push, off_merch_spend_90d
    from aud
    where cp_6mo is not null          -- unmeasured CP is its own population, not decile 10
)
select
    decile,
    count(*)                                                        as accounts,
    round(sum(cp_6mo) / 1e6, 2)                                     as cp_6mo_mm,
    round(100.0 * sum(cp_6mo) / sum(sum(cp_6mo)) over (), 1)        as pct_of_cp,
    round(sum(sum(cp_6mo)) over (order by decile) / 1e6, 2)         as cum_cp_6mo_mm,
    round(median(cp_6mo), 2)                                        as med_cp_6mo,
    round(100.0 * count_if(cp_positive_6mo) / count(*), 1)          as pct_cp_positive,
    -- CP decomposition: WHY is this decile profitable or not
    round(median(interest_fee_rev_6mo), 2)                          as med_interest_fee_rev,
    round(median(interchange_6mo), 2)                               as med_interchange,
    round(median(rewards_cost_6mo), 2)                              as med_rewards_cost,
    round(median(net_charge_off_6mo), 2)                            as med_net_charge_off,
    round(100.0 * count_if(coalesce(is_revolver, false)) / count(*), 1) as pct_revolver,
    -- spend beside CP, so the disagreement between them is visible
    round(sum(spend_90d) / 1e6, 2)                                  as spend_90d_mm,
    round(median(spend_90d), 0)                                     as med_spend_90d,
    round(median(txns_90d), 1)                                      as med_txns_90d,
    round(median(credit_limit_orig), 0)                             as med_credit_limit,
    round(median(utilization), 3)                                   as med_utilization,
    round(median(vantage_orig), 0)                                  as med_vantage,
    round(median(consumer_age), 0)                                  as med_age,
    round(avg(offers_live), 2)                                      as avg_offers_live,
    -- can we reach this decile, and on which channel
    round(100.0 * count_if(engagement_state_email in ('ACTIVE','COOLING')) / count(*), 1)
                                                                    as pct_email_engaged,
    round(100.0 * count_if(engagement_state_app in ('ACTIVE','COOLING')) / count(*), 1)
                                                                    as pct_app_engaged,
    round(100.0 * count_if(deliverable_push) / count(*), 1)         as pct_push_capable,
    round(100.0 * count_if(app_active_12m) / count(*), 1)           as pct_app_active,
    round(100.0 * sum(off_merch_spend_90d)
          / nullif(sum(spend_90d), 0), 1)                           as pct_spend_off_merchant
from d
group by decile
order by decile;

-- Accounts with no closed income statement, reported separately rather than binned into a
-- decile where they would distort it. Expect these to be new accounts.
select count(*)                                as cp_unmeasured_accounts,
       round(avg(account_age_months), 1)        as avg_account_age_months,
       round(median(spend_90d), 0)              as med_spend_90d,
       round(100.0 * count_if(tenure_band in ('T_0_30D','T_31_90D')) / count(*), 1)
                                                as pct_booked_within_90d
from aud where cp_6mo is null;

-- ===================== OUTPUT 4: CROSS-TAB -- TWO AXES AGAINST OUTCOME ==============
-- The shape that produced the load-bearing findings in this work: pick the two axes the
-- conversation is actually about and look at the cells, because interactions are where
-- the targeting decisions live. The HEBCM wallet test turned on exactly this -- app
-- reachability beat age by 3.6x vs 2.2x, which is invisible in either margin alone.
--
-- >>> EDIT the two axes and the outcome.
select
    case when consumer_age is null then '9 Unknown'
         when consumer_age < 35 then '1 under 35'
         when consumer_age < 50 then '2 35-49'
         when consumer_age < 65 then '3 50-64'
         else '4 65+' end                                   as axis_1_age,
    iff(deliverable_push, 'push-capable', 'no push token')   as axis_2_channel,
    count(*)                                                as accounts,
    round(avg(spend_90d), 0)                                as avg_spend_90d,
    round(median(spend_90d), 0)                             as med_spend_90d,
    round(100.0 * count_if(txns_90d > 0) / count(*), 1)      as pct_spender_90d,
    round(100.0 * count_if(engagement_state_email in ('ACTIVE','COOLING')) / count(*), 1)
                                                            as pct_email_engaged,
    round(100.0 * count_if(coalesce(IS_CARD_IN_DIGITAL_WALLET, false)) / count(*), 1)
                                                            as pct_in_wallet,
    round(100.0 * count_if(coalesce(has_autopay, false)) / count(*), 1) as pct_autopay,
    round(avg(utilization), 3)                              as avg_utilization,
    round(sum(cp_6mo) / 1e6, 2)                             as cp_6mo_mm,
    round(median(cp_6mo), 2)                                as med_cp_6mo,
    round(100.0 * count_if(cp_positive_6mo) / count(*), 1)   as pct_cp_positive
from aud
group by 1, 2
order by 1, 2;

-- ===================== OUTPUT 5: GEOGRAPHY ===========================================
-- Only meaningful for brands with regional footprints (HEB is Texas, Shell is national).
-- Reported with the index so a state that is big simply because the brand is big there
-- does not read as a finding.
select
    coalesce(geo_state, 'Unknown')                                  as state,
    count(*)                                                        as accounts,
    round(100.0 * count(*) / sum(count(*)) over (), 1)              as pct_of_audience,
    round(avg(spend_90d), 0)                                        as avg_spend_90d,
    round(sum(cp_6mo) / 1e6, 2)                                     as cp_6mo_mm,
    round(median(cp_6mo), 2)                                        as med_cp_6mo,
    round(100.0 * count_if(engagement_state_email in ('ACTIVE','COOLING')) / count(*), 1)
                                                                    as pct_email_engaged,
    round(100.0 * count_if(engagement_state_app in ('ACTIVE','COOLING')) / count(*), 1)
                                                                    as pct_app_engaged
from aud
group by 1
having count(*) >= 100          -- suppress cells too small to read
order by accounts desc
limit 25;
