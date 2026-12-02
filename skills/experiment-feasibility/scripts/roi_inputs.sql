-- =====================================================================================
-- Phase 0 · 0.6 Expected ROI — every input in Finance's LTV/CAC model
--
-- This script derives every ROI input the warehouse can answer, which is nearly all of
-- them. No Finance workbook is required: the full monthly P&L is on the contribution-
-- profit table, and the 3- and 5-year LTV ladder is built from MONTH_ON_BOOK cohorts
-- (see phase-0.md 0.6). Where a model happens to exist, these figures cross-check it.
-- Validated against a Program Inputs tab on 2026-11-05 as a sanity check, not a source.
--
-- SCOPE. Blocks A-F are ARCHETYPE-NEUTRAL — the input rates are shared by every offer
-- type. Block G is the SPEND X GET Y ROI assembly and does not transfer. Classify the
-- archetype in step 0 and take the ROI expression from the archetype table in
-- references/phase-0.md § 0.6 before computing a ratio.
--
-- ============================ THE THREE TIERS ========================================
-- Classifying every input this way is the point of the script. Publishing a derived
-- figure for a Tier 3 input is how a Phase 0 doc ends up disagreeing with Finance for
-- reasons nobody can reconstruct.
--
-- TIER 1 — DERIVE AND TRUST. Reconciles against Finance within a few tenths.
--   Interchange on-merchant / off-merchant / blended   Block B
--   Rewards cost                                       Block A
--   Transaction cost                                   Block A
--   Principal charge-off rate (gross)                  Block A
--   Spend per active                                   Block A
--   On / off-merchant spend mix                        Block B
--   Revolve rate (balance-weighted)                    Block A
--   Approval rate                                      Block F
--   Acceptance rate                                    Block F
--
-- TIER 2 — CROSS-CHECK ONLY, TAKE FINANCE'S NUMBER. Derivable but not reproducible,
-- because Finance's "per active" denominator is its own definition and the measured
-- value swings several-fold with the denominator you pick. Report the measured value
-- beside Finance's and move on. Worked comparison: phase-0.md Block 1.
--   APR                                                Block A  (see the APR note)
--   Net fees per active                                Block A
--   Monthly fee per active                             Block A
--   Servicing cost per active                          Block A
--   Collections cost per active                        Block A
--   Interest waivers and write-offs                    Block A
--   Fraud loss rate                                    Block A
--   Monthly churn                                      Block F
--
-- TIER 3 — NOT IN THE WAREHOUSE. Contract, vendor and treasury figures. There is no
-- query for these; take them from Program Inputs and cite the tab.
--   New account bounty per new acct · Activation incentive per new acct
--   KYC / UW per application · Card origination per new acct
--   Interest spread · Advance rate · Days (360)
--
-- ============================ ANCHORING RULES ========================================
--   * ACTIVITY_MONTH is a VARCHAR 'YYYY-MM', not a date. Comparing it to a date errors.
--   * Anchor to the last CLOSED income statement. The current month carries populated
--     contribution profit with IS_INCOME_STATEMENT_AVAILABLE = false and it looks real.
--   * Spend dates use TRANSACTION_CONFIRMED_AT_ET. UPDATED_AT_ET is a record-update
--     timestamp; filtering a month by it understates spend ~9x.
--   * MATCH FINANCE'S SCOPE. Its column is one brand; MERCHANT_COMBNAME may span two,
--     and the second brand can carry different rewards and charge-off rates. Reconcile
--     on MERCHANT_SHORTNAME.
--   * VALIDATE AT FINANCE'S AS-OF MONTH, not the latest closed one. A method that looks
--     wrong by tens of percent is usually right at the wrong month.
--   * USE A TRAILING 12-MONTH AVERAGE FOR SPEND MIX, never a single month — it swings
--     roughly two-fold across the year. Report the average and the range.
--   * Measured deltas behind all three: phase-0.md Block 1.
-- =====================================================================================


-- =====================================================================================
-- BLOCK A — Revolve, APR, spend per active, cost rates, per-account P&L
-- Label in Appendix B: `Rate table`
--
-- THE REVOLVE RATE TRAP. Use the BALANCE-weighted figure, which is what Finance's
-- Campaign Form uses. Account-weighted runs several-fold lower, and substituting it
-- into an interest calculation understates interest by the same factor.
--
-- THE APR NOTE. Finance's APR is the contractual rate, not a derived one. Derived
-- values bracket it depending on the denominator. Use Finance's; report
-- net-interest-over-revolving-principal as the cross-check, since it is the closest.
-- Measured brackets: phase-0.md Block 1.
-- =====================================================================================
with anchor as (

    select max(ACTIVITY_MONTH) as activity_month
    from EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT
    where IS_INCOME_STATEMENT_AVAILABLE
        and IS_INCLUDED_REPORTING

)

, cp as (

    select c.*
    from EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT as c
    inner join anchor as a
        on c.ACTIVITY_MONTH = a.activity_month
    -- >>> EDIT: brand. SHORTNAME to reconcile against a Finance column; COMBNAME when
    -- the experiment's audience spans both. Say which you used.
    where c.MERCHANT_SHORTNAME = 'CBH'
        and c.IS_INCOME_STATEMENT_AVAILABLE
        and c.IS_INCLUDED_REPORTING
        and not coalesce(c.IS_TEST_ACCOUNT, false)

)

select
    (select activity_month from anchor) as activity_month
    , count(*) as accounts
    , count_if(IS_ACTIVE_PURCHASE_MONTHLY) as purchase_active
    , count_if(IS_ACTIVE_BALANCE_MONTHLY) as balance_active

    -- TIER 1 ----------------------------------------------------------------------
    , round(100.0 * sum(iff(IS_REVOLVER, PRINCIPAL_BALANCE, 0))
        / nullif(sum(PRINCIPAL_BALANCE), 0), 2) as revolve_rate_balance_weighted
    , round(100.0 * avg(iff(IS_REVOLVER, 1, 0)), 2) as revolve_rate_account_weighted_do_not_use
    , round(sum(NET_TRANSACTION_AMOUNT)
        / nullif(count_if(IS_ACTIVE_PURCHASE_MONTHLY), 0), 0) as spend_per_active
    , round(100.0 * sum(REWARDS_ROYALTY_COST)
        / nullif(sum(NET_TRANSACTION_AMOUNT), 0), 2) as rewards_cost_pct_blended
    , round(100.0 * sum(TRANSACTION_COST)
        / nullif(sum(NET_TRANSACTION_AMOUNT), 0), 2) as transaction_cost_pct
    , round(100.0 * 12 * (sum(PRINCIPAL_CHARGED_OFF_EXCLUDE_FRAUD)
        + sum(PRINCIPAL_CHARGED_OFF_FRAUD))
        / nullif(sum(PRINCIPAL_BALANCE), 0), 1) as chargeoff_rate_gross_annualised

    -- TIER 2 — cross-check columns. Take Finance's figure for the model. -----------
    , round(100.0 * 12 * sum(NET_INTEREST_REVENUE_ON_LOANS)
        / nullif(sum(iff(IS_REVOLVER, PRINCIPAL_BALANCE, 0)), 0), 1) as apr_xcheck_net_over_revolving
    , round(sum(NET_FEE_REVENUE_ON_LOANS)
        / nullif(count_if(IS_ACTIVE_PURCHASE_MONTHLY), 0), 2) as net_fees_per_purchase_active
    , round(sum(ANNUAL_FEE_REVENUE)
        / nullif(count_if(IS_ACTIVE_PURCHASE_MONTHLY), 0), 2) as monthly_fee_per_purchase_active
    , round(sum(SERVICING_COST)
        / nullif(count_if(IS_ACTIVE_PURCHASE_MONTHLY), 0), 2) as servicing_per_purchase_active
    , round(sum(SERVICING_COST)
        / nullif(count_if(IS_ACTIVE_BALANCE_MONTHLY), 0), 2) as servicing_per_balance_active
    , round(sum(COLLECTION_COST)
        / nullif(count_if(IS_ACTIVE_PURCHASE_MONTHLY), 0), 2) as collections_per_purchase_active
    , round(100.0 * (sum(WAIVED_INTEREST) + sum(INTEREST_CHARGED_OFF))
        / nullif(sum(GROSS_INTEREST_REVENUE_ON_LOANS), 0), 1) as interest_waivers_writeoffs_pct
    , round(100.0 * 12 * sum(FRAUD_LOSSES_3RD_PARTY)
        / nullif(sum(PRINCIPAL_BALANCE), 0), 2) as fraud_loss_rate_pct

    -- Per-account economics. CP is net and frequently negative; carry the decomposition
    -- or it is a verdict with no explanation.
    , round(sum(CONTRIBUTION_PROFIT) / nullif(count(*), 0), 2) as cp_per_account
    , round(sum(NET_INTEREST_REVENUE_ON_LOANS) / nullif(count(*), 0), 2) as net_interest_per_account
    , round(sum(NET_INTERCHANGE_FEE) / nullif(count(*), 0), 2) as interchange_per_account
    , round(100.0 * avg(iff(CONTRIBUTION_PROFIT < 0, 1, 0)), 1) as pct_cp_negative
from cp
;


-- =====================================================================================
-- BLOCK B — Spend mix and the ON/OFF interchange split, on a trailing window
-- Label in Appendix B: `Rate table`
--
-- WHY THIS BLOCK EXISTS. The contribution-profit table has no on/off-merchant split, so
-- its interchange rate is blended. On a private-label program that earns zero
-- on-merchant interchange, the blended rate is a small fraction of the off-merchant
-- rate, and an off-merchant offer costed at the blended rate is wrong by that multiple.
-- Verify the on-merchant rate on Finance's Program Inputs before using this.
--
-- The derivation attributes ALL interchange to off-merchant spend, which is correct only
-- where on-merchant interchange is zero. Finance's Program Inputs states that rate per
-- partner — check it before using this. Where on-merchant earns interchange, take both
-- rates from Finance instead.
-- =====================================================================================
with monthly as (

    select
        date_trunc('month', TRANSACTION_CONFIRMED_AT_ET)::date as mth
        , sum(-AMOUNT) as total_spend
        , sum(iff(IS_ON_MERCHANT, -AMOUNT, 0)) as on_merchant_spend
        , sum(iff(not IS_ON_MERCHANT, -AMOUNT, 0)) as off_merchant_spend
    from EDW_PRD.ANALYTICS.ANALYTICS__TRANSACTIONS
    where MERCHANT_COMBNAME = 'CBH'              -- >>> EDIT: brand
        and IS_SETTLED_PURCHASE                  -- excludes auths, payments, interest,
        and not coalesce(IS_STMT_PSEUDO_TXN, false)   -- fees, rewards, disputes, chargeoffs
        and not coalesce(IS_TEST_ACCOUNT, false)
        -- >>> EDIT: 12 months ending at Finance's as-of month, or at the CP anchor.
        and TRANSACTION_CONFIRMED_AT_ET >= '2025-10-01'
        and TRANSACTION_CONFIRMED_AT_ET < '2026-10-01'
    group by 1

)

, interchange as (

    select sum(NET_INTERCHANGE_FEE) as interchange_12m
    from EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT
    where MERCHANT_COMBNAME = 'CBH'              -- >>> EDIT: brand, same scope as above
        and ACTIVITY_MONTH >= '2025-10'          -- 'YYYY-MM' string comparison
        and ACTIVITY_MONTH < '2026-10'
        and IS_INCOME_STATEMENT_AVAILABLE
        and IS_INCLUDED_REPORTING
        and not coalesce(IS_TEST_ACCOUNT, false)

)

select
    -- 0.6 row: Off merchant spend mix. Use the L12M figure; quote the range beside it.
    round(100.0 * sum(m.off_merchant_spend) / nullif(sum(m.total_spend), 0), 1) as off_mix_pct_l12m
    , round(100.0 * sum(iff(m.mth >= dateadd('month', -3, (select max(mth) from monthly)),
        m.off_merchant_spend, 0))
        / nullif(sum(iff(m.mth >= dateadd('month', -3, (select max(mth) from monthly)),
        m.total_spend, 0)), 0), 1) as off_mix_pct_l3m
    , round(min(100.0 * m.off_merchant_spend / nullif(m.total_spend, 0)), 1) as off_mix_min_month
    , round(max(100.0 * m.off_merchant_spend / nullif(m.total_spend, 0)), 1) as off_mix_max_month
    , round(stddev(100.0 * m.off_merchant_spend / nullif(m.total_spend, 0)), 1) as off_mix_sd

    -- The rate to use for an off-merchant offer.
    , round(100.0 * (select interchange_12m from interchange)
        / nullif(sum(m.off_merchant_spend), 0), 3) as interchange_pct_of_off_spend
    , round(100.0 * (select interchange_12m from interchange)
        / nullif(sum(m.total_spend), 0), 3) as interchange_pct_blended_do_not_use
    , round(sum(m.total_spend), 0) as total_spend_12m
    , round(sum(m.off_merchant_spend), 0) as off_merchant_spend_12m
from monthly as m
;


-- =====================================================================================
-- BLOCK C — Publish this reconciliation, not a derived-only table
-- Label in Appendix B: `Rate table`
--
-- Not a query. Put Block A, B and F output beside Finance's Program Inputs and publish
-- both columns for the inputs that decide the answer. A rate differing from Finance by a
-- MULTIPLE is a query error, not a finding — resolve it before using either.
--
-- Known-good reconciliation, Crate & Barrel, Finance as of Mar-26, measured at 2026-03:
--
--   Input                          Finance   measured   tier   verdict
--   interchange on-merchant          0.0%      0.0%      1     matches by construction
--   interchange off-merchant         2.5%      2.368%    1     within 0.13pp
--   interchange blended              0.7%      0.469%    1     use off-merchant, not this
--   rewards cost blended             2.1%      2.29%     1     within 0.2pp
--   transaction cost                 0.6%      0.72%     1     within 0.12pp
--   principal charge-off (gross)     6.2%      5.9%      1     within 0.3pp
--   spend per active                  932       910      1     within 2.4%
--   off-merchant spend mix          28.8%     29.6%      1     within 0.8pp
--   APR                             31.0%     33.3%      2     contractual; xcheck only
--   net fees per active              4.29      3.12      2     denominator differs
--   monthly fee per active           8.77      0.00      2     not in ANNUAL_FEE_REVENUE
--   servicing cost per active        1.62      2.48      2     denominator differs
--   collections cost per active      0.24      0.46      2     denominator differs
--   interest waivers / write-offs    5.0%     15.1%      2     different base
--   fraud loss rate                  0.3%      0.51%     2     different base
--   approval rate                   61.8%     57.8%      1     Q1-26 window
--   acceptance rate                 90.3%     89.8%      1     matches within 0.5pp
-- =====================================================================================


-- =====================================================================================
-- BLOCK D — Organic offer completion rate
-- Label in Appendix B: `Base rate — offer completion`
--
-- 0.6 row: Average Offer completion rate. This is the ORGANIC rate with no campaign
-- running, which is what the Estimated Value column wants; Expected Lift holds the
-- campaign's expected completion. It also sizes deadweight — accounts that would
-- complete without the offer get paid anyway.
--
-- COMPLETED_AT is the reliable signal. Status vocabularies have changed across offer
-- generations, so check OFFER_STATUS values for the specific config before filtering on
-- them. Without an OFFER_CONFIG_UUID filter this spans every program and means nothing.
-- =====================================================================================
select
    o.OFFER_CONFIG_UUID
    , o.COMPLETION_RULE_NAME
    , o.FUNDING
    , min(o.CREATED_AT)::date as first_issued
    , max(o.CREATED_AT)::date as last_issued
    , count(*) as offers_issued
    , count(distinct o.PRODUCT_ACCOUNT_UUID) as accounts_issued
    , count_if(o.ACCEPTED_AT is not null) as accepted
    , count_if(o.COMPLETED_AT is not null) as completed
    , round(100.0 * count_if(o.COMPLETED_AT is not null)
        / nullif(count(*), 0), 3) as completion_rate_pct
    , round(100.0 * count_if(o.COMPLETED_AT is not null)
        / nullif(count_if(o.ACCEPTED_AT is not null), 0), 3) as completion_rate_of_accepted_pct
    , round(avg(datediff('day', o.CREATED_AT, o.COMPLETED_AT)), 1) as avg_days_to_complete
from HEVO_PRD.MYSQL_SNAPSHOT.REWARDS_REWARDS_OFFER as o
where not coalesce(o.__HEVO__MARKED_DELETED, false)
    and o.OFFER_CONFIG_UUID in ('<config_uuid>')   -- >>> EDIT: comparable prior offers
group by 1, 2, 3
order by offers_issued desc
;


-- =====================================================================================
-- BLOCK E — Contribution profit by spend band, for the single payback figure
-- Label in Appendix B: `Contribution profit by spend band`
--
-- Read these as a RANGE that activated accounts are worth. They are cross-sectional —
-- different populations, not the same account spending more — so they support ONE
-- campaign payback figure, never a payback column that varies by spend level. Before
-- publishing, compute the implied slope between adjacent bands: a sign flip across a
-- wide range means selection, not a spend effect. Measured example: phase-0.md Block 4.
--
-- SPLIT ON MONTHLY ACTIVITY. The band average is blended across months when the account
-- purchased and months when it did not, and the two run in OPPOSITE directions: at the
-- same lifetime spend band, accounts that purchased that month earn LESS than accounts
-- that did not. Purchasing generates rewards and transaction cost in that month; a
-- dormant revolver earns interest with neither. Measured split: phase-0.md 0.6.
--
-- So an offer that moves accounts from dormant to active LOWERS monthly CP in the months
-- it works. Quoting the blended band figure as "what an activated account generates"
-- overstates the months the campaign actually buys. Report both columns and state which
-- basis the ROI used.
-- =====================================================================================
with anchor as (

    select max(ACTIVITY_MONTH) as activity_month
    from EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT
    where IS_INCOME_STATEMENT_AVAILABLE
        and IS_INCLUDED_REPORTING

)

, lifetime_off_merchant as (

    select
        PRODUCT_ACCOUNT_UUID
        , sum(iff(not IS_ON_MERCHANT, -AMOUNT, 0)) as off_merchant_spend_life
    from EDW_PRD.ANALYTICS.ANALYTICS__TRANSACTIONS
    where MERCHANT_COMBNAME = 'CBH'              -- >>> EDIT: brand
        and IS_SETTLED_PURCHASE
        and not coalesce(IS_STMT_PSEUDO_TXN, false)
        and not coalesce(IS_TEST_ACCOUNT, false)
    group by 1

)

, banded as (

    select
        case
            when coalesce(l.off_merchant_spend_life, 0) <= 0 then '1 none'
            when l.off_merchant_spend_life < 500 then '2 under 500'
            when l.off_merchant_spend_life < 1500 then '3 500-1499'
            when l.off_merchant_spend_life < 3000 then '4 1500-2999'
            when l.off_merchant_spend_life < 6000 then '5 3000-5999'
            else '6 6000+'
        end as spend_band
        , c.CONTRIBUTION_PROFIT
        , c.NET_INTEREST_REVENUE_ON_LOANS
        , c.NET_INTERCHANGE_FEE
        , c.IS_REVOLVER
    from EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT as c
    inner join anchor as a
        on c.ACTIVITY_MONTH = a.activity_month
    left join lifetime_off_merchant as l
        on l.PRODUCT_ACCOUNT_UUID = c.PRODUCT_ACCOUNT_UUID
    where c.MERCHANT_COMBNAME = 'CBH'            -- >>> EDIT: brand
        and c.IS_INCOME_STATEMENT_AVAILABLE
        and c.IS_INCLUDED_REPORTING
        and not coalesce(c.IS_TEST_ACCOUNT, false)

)

select
    spend_band
    , count(*) as accounts
    , round(avg(CONTRIBUTION_PROFIT), 2) as cp_per_month
    , round(avg(NET_INTEREST_REVENUE_ON_LOANS), 2) as net_interest
    , round(avg(NET_INTERCHANGE_FEE), 2) as interchange
    -- Interest runs ~12x interchange at these spend levels on CBH, which is why an
    -- interchange-only margin reads negative while the business is positive.
    , round(avg(NET_INTEREST_REVENUE_ON_LOANS)
        / nullif(avg(NET_INTERCHANGE_FEE), 0), 1) as interest_to_interchange_ratio
    , round(100.0 * avg(iff(CONTRIBUTION_PROFIT < 0, 1, 0)), 1) as pct_cp_negative
    , round(100.0 * avg(iff(IS_REVOLVER, 1, 0)), 1) as pct_revolver
from banded
group by 1
order by 1
;


-- =====================================================================================
-- BLOCK F — CAC inputs: approval rate, acceptance rate, monthly churn
-- Label in Appendix B: `CAC inputs`
--
-- Approval rate is Tier 1. Use the APPLICATION_APPROVED_AT_EST timestamp, not
-- DV_IS_CREDIT_APPROVED — the latter is the credit-only gate before KYC and reads ~14pp
-- higher (72.1% against 57.8% on CBH Q1-26, versus Finance's 61.8%).
--
-- ACCEPTANCE RATE IS TIER 1 AND MEASURABLE. The two queries below supersede the old
-- "take Finance's figure" instruction, which rested on a misreading of the table.
--
-- Why it looked unmeasurable. APPLICATION_STATUS = 'APPROVED' is only reached AFTER the
-- applicant accepts, so EXT_OFFER_ACCEPTED_AT_EST and
-- APPLICATION_SSA_DISCLOSURE_ACCEPTED_AT_ET are both ~100% of approved by construction.
-- Dividing either by approved returns 100% and tells you nothing.
--
-- Where the step actually lives: PREAPPROVED -> APPROVED. The offer is presented at
-- preapproval. Applicants who accept move to APPROVED; those who do not move to EXPIRED
-- while retaining APPLICATION_PREAPPROVED_AT_EST. So the denominator is applications that
-- were ever preapproved, and the non-acceptors are the EXPIRED subset of them.
--
--   acceptance = APPROVED / (APPROVED + EXPIRED), among ever-preapproved
--
-- VERIFIED, because the column naming invites the opposite reading. On BOOK:
--   - APPLICATION_PREAPPROVED_AT_EST precedes APPLICATION_APPROVED_AT_EST on 96,743 of
--     96,743 accepted applications. Median gap 0 hours, so acceptance is in-session.
--   - APPLICATION_STATUS = 'APPROVED' maps to a booked account 100% of the time
--     (75,292 of 75,292). APPROVED and booked are ONE event, not two.
--   - EXPIRED-with-preapproval maps to a booked account 6.9% of the time, and those are
--     consumers who re-applied later on a different application. A lapsed offer is not a
--     permanently lost customer, so do not read acceptance as a retention figure.
--
-- THE CHAIN HAS FOUR STEPS AND THE HEADLINE RATE COMPRESSES THREE. On BOOK over
-- 2025-08 to 2026-07:
--
--   submitted                                    521,141
--   -> credit decision (DV_IS_CREDIT_APPROVED)   131,031    25.14% of submitted
--   -> preapproved / offer extended               90,814    69.31% of credit-approved
--   -> APPROVED = offer accepted = booked         75,292    82.91% of preapproved
--
-- 17.43% x 82.91% = 14.45%, which is what a single-step "approval rate" built on
-- APPLICATION_APPROVED_AT_EST reports. It is a product, not a rate. The 30,217
-- credit-approved applications that never reach preapproval are the KYC / IDV gate.
--
-- Report all four steps. Collapsing them is what made acceptance look like 100%.
--
-- Measured L4Q to 2026-09, acceptance by partner: BB 94.6%, KROG 92.1%, CBH 89.8%,
-- EB 88.9%, HEBCM 86.9%, SHEL 85.8%, BOOK 83.6%, HICV 83.0%, RAK 82.2%, WGR 79.5%,
-- TA 77.3%, FTCH 75.9%. It is not a portfolio constant — measure the partner.
--
-- The per-unit acquisition costs are Tier 3 and have no query: KYC / UW per application,
-- card origination per new acct, new account bounty, activation incentive.
-- =====================================================================================

-- F.1 — The four-step chain, decomposed. Each rate is conditional on the step above it,
-- so the columns multiply out to the net rate rather than restating it.
select
    count(*) as submitted
    , count_if(DV_IS_CREDIT_APPROVED) as credit_approved
    , count_if(APPLICATION_PREAPPROVED_AT_EST is not null) as offer_extended
    , count_if(APPLICATION_STATUS = 'APPROVED') as accepted_and_booked
    , round(100.0 * count_if(DV_IS_CREDIT_APPROVED)
        / nullif(count(*), 0), 2) as credit_decision_pct
    , round(100.0 * count_if(APPLICATION_PREAPPROVED_AT_EST is not null)
        / nullif(count_if(DV_IS_CREDIT_APPROVED), 0), 2) as offer_rate_of_credit_appr_pct
    , round(100.0 * count_if(APPLICATION_STATUS = 'APPROVED')
        / nullif(count_if(APPLICATION_PREAPPROVED_AT_EST is not null), 0), 2) as acceptance_rate_pct
    , round(100.0 * count_if(APPLICATION_STATUS = 'APPROVED')
        / nullif(count(*), 0), 2) as net_submitted_to_booked_pct
from EDW_PRD.MARTS.MRT_PUBLIC__DIM_APPLICATIONS
where MERCHANT_COMBNAME = 'BOOK'                 -- >>> EDIT: brand
    and not coalesce(IS_TEST_ACCOUNT, false)
    and APPLICATION_SUBMITTED_AT_EST >= '2025-08-01'   -- >>> EDIT: window
    and APPLICATION_SUBMITTED_AT_EST <  '2026-08-01'
;

-- F.2 — Quarterly acceptance rate for the partner. Date the cohort on PREAPPROVAL, not
-- on submission or approval: the offer is presented at preapproval, so that is the only
-- anchor that puts the numerator and denominator in the same quarter.
--
-- ALWAYS DROP THE CURRENT QUARTER. An offer needs time to lapse, so recent cohorts have
-- not finished resolving and read high. On BOOK, 2026-Q4 showed 91.50% with 1,062 offers
-- still open against a stable 83-84% in the four quarters before it. The still_open
-- column is the check: if it is non-zero the quarter is incomplete.
with offered as (

    select
        APPLICATION_STATUS
        , APPLICATION_PREAPPROVED_AT_EST as offered_at
    from EDW_PRD.MARTS.MRT_PUBLIC__DIM_APPLICATIONS
    where MERCHANT_COMBNAME = 'BOOK'             -- >>> EDIT: brand
        and not coalesce(IS_TEST_ACCOUNT, false)
        and APPLICATION_PREAPPROVED_AT_EST is not null

)

select
    year(offered_at) || '-Q' || quarter(offered_at) as qtr
    , count(*) as offered
    , count_if(APPLICATION_STATUS = 'APPROVED') as accepted
    , count_if(APPLICATION_STATUS = 'EXPIRED') as lapsed
    , count_if(APPLICATION_STATUS = 'PREAPPROVED') as still_open   -- non-zero = incomplete
    , round(100.0 * count_if(APPLICATION_STATUS = 'APPROVED')
        / nullif(count_if(APPLICATION_STATUS in ('APPROVED', 'EXPIRED')), 0), 2) as acceptance_pct
from offered
group by 1
order by 1
;

-- Monthly churn — Tier 2. Share of accounts present in one closed month and absent the
-- next. Finance reports 0.4% for Crate & Barrel. This measures attrition out of the
-- reporting population, which also moves on reporting-inclusion changes, so treat a
-- large gap against Finance as a definition difference rather than a finding.
with m as (

    select distinct ACTIVITY_MONTH, PRODUCT_ACCOUNT_UUID
    from EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT
    where MERCHANT_SHORTNAME = 'CBH'             -- >>> EDIT: brand
        and ACTIVITY_MONTH in ('2026-02', '2026-03')   -- >>> EDIT: consecutive closed months
        and IS_INCOME_STATEMENT_AVAILABLE
        and IS_INCLUDED_REPORTING
        and not coalesce(IS_TEST_ACCOUNT, false)

)

select
    count_if(ACTIVITY_MONTH = '2026-02') as accounts_month_1
    , count_if(ACTIVITY_MONTH = '2026-03') as accounts_month_2
    , round(100.0 * (count_if(ACTIVITY_MONTH = '2026-02')
        - count(distinct iff(ACTIVITY_MONTH = '2026-03', PRODUCT_ACCOUNT_UUID, null)))
        / nullif(count_if(ACTIVITY_MONTH = '2026-02'), 0), 2) as implied_monthly_churn_pct
from m
;


-- =====================================================================================
-- BLOCK G — Assembling LTV/CAC  ** SPEND X GET Y ONLY **
-- Label in Appendix B: `LTV/CAC assembly`
--
-- SCOPE WARNING. The assembly below is the SPEND X GET Y shape, and Finance's workbook
-- is organised the same way — one tab set per campaign type (Acquisition, Spend X Get Y,
-- Rewards). Blocks A-F above are archetype-neutral: the input RATES are shared. The ROI
-- EXPRESSION is not. Applying this assembly to another archetype produces a number that
-- looks modelled and answers the wrong question.
--
-- Classify the archetype first and read the matching row of the archetype table in
-- references/phase-0.md § 0.6. What changes is the cost basis, the counterfactual, and
-- the ratio's denominator:
--
--   Spend X Get Y      reward per completed tranche   vs organic completion (deadweight)
--   Acquisition        CAC per booked account         vs no account existing
--   Rewards rate       rate increase on BASELINE spend, not just incremental
--   Activation         channel + incentive            vs organic activation x persistence
--   Dormancy winback   channel + incentive            vs ORGANIC reactivation, not zero
--   Retention          channel + incentive            vs baseline churn x remaining LTV
--   Pure messaging     channel only, near-zero        detectability is the binding limit
--
-- AND NOTE: for an intervention to accounts that are already booked there is NO
-- acquisition cost, so LTV/CAC is the wrong frame entirely. The CAC leg below applies to
-- acquisition campaigns only. For an existing-cardholder intervention the 0.6 table's
-- 3- and 5-year rows mean LTV against COST OF INTERVENTION — state which denominator
-- you used.
--
-- Phase 0 measures the campaign window; the multi-year ratios come from Finance's LTV
-- Model tab. Do not build a parallel multi-year projection. What Phase 0 owes is (a) the
-- Tier 1 inputs above, measured, and (b) a statement of which assumption decides it.
--
-- Finance's structure, so the reconciliation can name the right cell:
--
--   MONTHLY CONTRIBUTION PER ACTIVE
--     + spend per active x interchange rate (on/off weighted by spend mix)
--     + spend per active x merchant discount, where on-merchant earns it
--     + revolving balance x APR / 12 x (1 - interest waivers and write-offs)
--     + net fees per active + monthly fee per active
--     - spend per active x rewards cost
--     - spend per active x transaction cost
--     - revolving balance x principal charge-off rate / 12
--     - revolving balance x fraud loss rate / 12
--     - revolving balance x interest spread / 12 x advance rate   <- funding cost
--     - servicing cost per active - collections cost per active
--
--   LTV = sum over the horizon of monthly contribution x survival, where survival
--         decays at (1 - monthly churn). Finance runs 360-day years.
--
--   CAC = KYC / UW per application / (approval rate x acceptance rate)
--         + card origination per new acct
--         + new account bounty per new acct
--         + activation incentive per new acct
--         ^ ACQUISITION CAMPAIGNS ONLY. Zero for an existing-cardholder intervention;
--           the denominator there is the cost of the intervention itself (reward +
--           channel + creative), not a cost of acquiring the account.
--
-- Three things to do with it, and only these three:
--   1. Substitute the Tier 1 measured values and report how the ratio moves. That is the
--      Phase 0 contribution — Finance's own inputs, corrected where the warehouse
--      disagrees.
--   2. Name the single assumption carrying most of modelled revenue. Compute each term's
--      share. On the CBH campaign model, an assumed ongoing spend uplift among
--      non-completing accounts carried 83% of projected volume against a measured
--      activation rate of 0.076% — that was the finding, not the ratio.
--   3. Check both ratios with and without cash funding. They can fall on opposite sides
--      of 1.0, and Finance's headline usually excludes it.
--
-- Do not declare Finance wrong. State the inputs, the measured values, and which number
-- the experiment would resolve.
-- =====================================================================================
