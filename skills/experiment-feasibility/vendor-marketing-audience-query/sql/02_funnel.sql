-- =====================================================================================
-- THE REACH FUNNEL -- how a brand's open book contracts to a mailable audience
-- Run SEPARATELY AND IN PARALLEL FOR EMAIL AND FOR APP, then crossed.
--
-- Runs against SANDBOX_PRD.SANDBOX_NEIL_BHATT.AUDIENCE_BASE (build it with
-- 01_audience_base.sql first).
--
-- ============================ WHY TWO FUNNELS, NOT ONE ==============================
-- Email and app are different channels with different gates, different denominators and
-- almost disjoint failure modes:
--
--                      EMAIL                          APP
--   deliverable        valid address, no hard bounce   push: live token (observed send,
--                                                        not invalidated by uninstall)
--                                                      in-app: opened the app recently
--   attention          HUMAN open or click             push open / app session
--   denominator        DELIVERY events                 SEND events -- push has NO
--                                                        Delivery event at all
--   click signal       yes                             NONE for push; in-app "Click"
--                                                        counts dismiss taps too
--   consent            dnc_email + dnc_braze           NEITHER applies. Channel consent
--                        suppress                          is INDEPENDENT -- an email
--                                                          opt-out suppresses email only.
--                                                          Only is_opt_out and
--                                                          cease-desist cross channels.
--
-- Collapsing them into one "reachable" number hides the single most actionable fact this
-- analysis produces: WHICH channel can still reach the people who matter. An account
-- that is dead on email and live on push is not unreachable -- it is mis-routed.
--
-- ============================ MARGINAL vs ATTRIBUTED ================================
-- The gates OVERLAP heavily. An account can be delinquent AND opted out AND hard-bounced.
-- So there are two honest ways to report, answering different questions:
--
--   MARGINAL (outputs 1a/1b) -- the sequential waterfall. "Of what survived the previous
--     gate, how many does this gate remove?" The steps SUM to the total loss. This is the
--     number to show a stakeholder, because it is the only one that adds up.
--
--   ATTRIBUTED (output 2) -- per-reason incidence over the whole book. Reasons overlap,
--     so these do NOT sum. This is the number to use when deciding which gate is worth
--     attacking, because marginal order unfairly flatters whichever gate runs last.
--
-- Reporting only the marginal view hides the real size of a reason; reporting only the
-- attributed view invites someone to add the columns up. Show both.
--
-- CP (contribution profit) is carried through every cell because it is the northstar --
-- "how many accounts" is a reach question, "how much CP sits behind them" is the
-- prioritisation question, and they routinely disagree.
-- =====================================================================================

use role SANDBOX_NEIL_BHATT;
use warehouse READER_WH;
use schema SANDBOX_PRD.SANDBOX_NEIL_BHATT;

-- ------------------------------------------- OUTPUT 1a: EMAIL MARGINAL WATERFALL -----
-- Gate order is deliberate and encodes policy, not convenience:
--   risk before consent  -- we would not mail a delinquent account even if they consented
--   consent before deliverability -- permission is a legal gate, bounces are technical
--   attention last -- it is prioritisation, not eligibility
with w as (
    select
        count(*)                                                    as s0,
        count_if(not risk_suppressed)                               as s1,
        count_if(not risk_suppressed and consented_email)           as s2,
        count_if(not risk_suppressed and consented_email
                 and deliverable_email)                             as s3,
        count_if(not risk_suppressed and consented_email and deliverable_email
                 and engagement_state_email in ('ACTIVE','COOLING'))as s4,
        count_if(not risk_suppressed and consented_email and deliverable_email
                 and engagement_state_email = 'ACTIVE')             as s5,
        -- CP behind each stage. Note this is CP of the accounts surviving the gate, so it
        -- answers "how much profit can this channel still speak to".
        sum(cp_6mo)                                                 as cp0,
        sum(iff(not risk_suppressed, cp_6mo, 0))                    as cp1,
        sum(iff(not risk_suppressed and consented_email, cp_6mo, 0))as cp2,
        sum(iff(not risk_suppressed and consented_email
                and deliverable_email, cp_6mo, 0))                  as cp3,
        sum(iff(not risk_suppressed and consented_email and deliverable_email
                and engagement_state_email in ('ACTIVE','COOLING'), cp_6mo, 0)) as cp4,
        sum(iff(not risk_suppressed and consented_email and deliverable_email
                and engagement_state_email = 'ACTIVE', cp_6mo, 0))  as cp5
    from audience_base
)
select 'EMAIL' as channel, 'open book (OPEN, booked, non-test)' as step, s0 as accounts,
       0 as removed_here, 100.0 as pct_of_book,
       round(cp0/1e6, 2) as cp_6mo_mm, 100.0 as pct_of_cp, 1 as ord from w
union all select 'EMAIL', '  less risk-suppressed', s1, s0-s1, round(100.0*s1/s0,1),
       round(cp1/1e6,2), round(100.0*cp1/nullif(cp0,0),1), 2 from w
union all select 'EMAIL', '  less no email consent', s2, s1-s2, round(100.0*s2/s0,1),
       round(cp2/1e6,2), round(100.0*cp2/nullif(cp0,0),1), 3 from w
union all select 'EMAIL', '  less undeliverable (no addr / hard bounce)', s3, s2-s3,
       round(100.0*s3/s0,1), round(cp3/1e6,2), round(100.0*cp3/nullif(cp0,0),1), 4 from w
union all select 'EMAIL', '= MARKETABLE ON EMAIL', s3, 0, round(100.0*s3/s0,1),
       round(cp3/1e6,2), round(100.0*cp3/nullif(cp0,0),1), 5 from w
union all select 'EMAIL', '  of which engaged <=90d', s4, s3-s4, round(100.0*s4/s0,1),
       round(cp4/1e6,2), round(100.0*cp4/nullif(cp0,0),1), 6 from w
union all select 'EMAIL', '  of which engaged <=30d', s5, s4-s5, round(100.0*s5/s0,1),
       round(cp5/1e6,2), round(100.0*cp5/nullif(cp0,0),1), 7 from w
order by ord;

-- --------------------------------------------- OUTPUT 1b: APP MARGINAL WATERFALL -----
-- Same shape, different gates. Two terminal rows because the app is really TWO vehicles
-- with different reach, and which one you have decides what the campaign can do:
--   PUSH    -- reaches a closed app. Needs a live token. Can prompt someone who has not
--              opened the app in months, which is exactly the re-activation use case.
--   IN-APP  -- reaches an open app. Needs a recent session. Higher intent, far less reach.
-- Note `dnc_email` is deliberately NOT a gate here (see 01_audience_base.sql).
with wa as (
    select
        count(*)                                                      as s0,
        count_if(not risk_suppressed)                                 as s1,
        count_if(not risk_suppressed and consented_any_channel)       as s2,
        count_if(not risk_suppressed and consented_any_channel
                 and app_active_12m)                                  as s3,
        count_if(not risk_suppressed and consented_any_channel
                 and deliverable_push)                                as s4p,
        count_if(not risk_suppressed and consented_any_channel
                 and deliverable_inapp_90d)                           as s4i,
        count_if(not risk_suppressed and consented_any_channel
                 and deliverable_push
                 and engagement_state_app in ('ACTIVE','COOLING'))    as s5p,
        sum(cp_6mo)                                                   as cp0,
        sum(iff(not risk_suppressed, cp_6mo, 0))                      as cp1,
        sum(iff(not risk_suppressed and consented_any_channel, cp_6mo, 0)) as cp2,
        sum(iff(not risk_suppressed and consented_any_channel
                and app_active_12m, cp_6mo, 0))                       as cp3,
        sum(iff(not risk_suppressed and consented_any_channel
                and deliverable_push, cp_6mo, 0))                     as cp4p,
        sum(iff(not risk_suppressed and consented_any_channel
                and deliverable_inapp_90d, cp_6mo, 0))                as cp4i,
        sum(iff(not risk_suppressed and consented_any_channel and deliverable_push
                and engagement_state_app in ('ACTIVE','COOLING'), cp_6mo, 0)) as cp5p
    from audience_base
)
select 'APP' as channel, 'open book (OPEN, booked, non-test)' as step, s0 as accounts,
       0 as removed_here, 100.0 as pct_of_book,
       round(cp0/1e6,2) as cp_6mo_mm, 100.0 as pct_of_cp, 1 as ord from wa
union all select 'APP', '  less risk-suppressed', s1, s0-s1, round(100.0*s1/s0,1),
       round(cp1/1e6,2), round(100.0*cp1/nullif(cp0,0),1), 2 from wa
-- NOTE: no literal '&' anywhere in this file. `snow sql` does client-side variable
-- substitution on `&NAME`, so a string containing "C&D" fails with
-- "SQL template rendering error: 'D' is undefined" before the query ever reaches Snowflake.
union all select 'APP', '  less no platform consent (global opt-out / cease-desist only)', s2,
       s1-s2, round(100.0*s2/s0,1), round(cp2/1e6,2), round(100.0*cp2/nullif(cp0,0),1), 3 from wa
union all select 'APP', '  less no app activity in 12m', s3, s2-s3, round(100.0*s3/s0,1),
       round(cp3/1e6,2), round(100.0*cp3/nullif(cp0,0),1), 4 from wa
union all select 'APP', '= MARKETABLE ON PUSH (live token)', s4p, 0, round(100.0*s4p/s0,1),
       round(cp4p/1e6,2), round(100.0*cp4p/nullif(cp0,0),1), 5 from wa
union all select 'APP', '= MARKETABLE IN-APP (session <=90d)', s4i, 0, round(100.0*s4i/s0,1),
       round(cp4i/1e6,2), round(100.0*cp4i/nullif(cp0,0),1), 6 from wa
union all select 'APP', '  push, of which engaged <=90d', s5p, s4p-s5p, round(100.0*s5p/s0,1),
       round(cp5p/1e6,2), round(100.0*cp5p/nullif(cp0,0),1), 7 from wa
order by ord;

-- ------------------------------------- OUTPUT 2: ATTRIBUTED INCIDENCE (OVERLAPPING) --
-- Rates are over the WHOLE open book, so they do not sum. Read them as "how big is this
-- problem", not "how much did this gate cost". Channel column says which funnel the
-- reason belongs to, so an app problem is not mistaken for an email problem.
select 'risk'  as channel, 'delinquent 6m' as reason, count_if(sup_delinquent_6m) as accounts,
       round(100.0*count_if(sup_delinquent_6m)/count(*),2) as pct_of_book,
       round(sum(iff(sup_delinquent_6m, cp_6mo, 0))/1e6, 2) as cp_6mo_mm from audience_base
union all select 'risk','high FPF score', count_if(sup_high_fpf),
       round(100.0*count_if(sup_high_fpf)/count(*),2),
       round(sum(iff(sup_high_fpf, cp_6mo, 0))/1e6,2) from audience_base
union all select 'risk','bad payments 6m (NOTE: mart rule is a no-op)', count_if(sup_bad_payments_6m),
       round(100.0*count_if(sup_bad_payments_6m)/count(*),2),
       round(sum(iff(sup_bad_payments_6m, cp_6mo, 0))/1e6,2) from audience_base
union all select 'risk','pending dispute 6m', count_if(sup_pending_dispute_6m),
       round(100.0*count_if(sup_pending_dispute_6m)/count(*),2),
       round(sum(iff(sup_pending_dispute_6m, cp_6mo, 0))/1e6,2) from audience_base
union all select 'risk','rejected dispute 6m', count_if(sup_rejected_dispute_6m),
       round(100.0*count_if(sup_rejected_dispute_6m)/count(*),2),
       round(sum(iff(sup_rejected_dispute_6m, cp_6mo, 0))/1e6,2) from audience_base
union all select 'risk','proactive CLD 90d', count_if(sup_proactive_cld_90d),
       round(100.0*count_if(sup_proactive_cld_90d)/count(*),2),
       round(sum(iff(sup_proactive_cld_90d, cp_6mo, 0))/1e6,2) from audience_base
union all select 'both','marketing opt-out', count_if(is_opt_out),
       round(100.0*count_if(is_opt_out)/count(*),2),
       round(sum(iff(is_opt_out, cp_6mo, 0))/1e6,2) from audience_base
union all select 'both','cease and desist', count_if(dnc_cease_desist),
       round(100.0*count_if(dnc_cease_desist)/count(*),2),
       round(sum(iff(dnc_cease_desist, cp_6mo, 0))/1e6,2) from audience_base
union all select 'both','Braze-level block', count_if(dnc_braze),
       round(100.0*count_if(dnc_braze)/count(*),2),
       round(sum(iff(dnc_braze, cp_6mo, 0))/1e6,2) from audience_base
union all select 'email','DNC email', count_if(dnc_email),
       round(100.0*count_if(dnc_email)/count(*),2),
       round(sum(iff(dnc_email, cp_6mo, 0))/1e6,2) from audience_base
union all select 'email','no email address', count_if(not has_email_address),
       round(100.0*count_if(not has_email_address)/count(*),2),
       round(sum(iff(not has_email_address, cp_6mo, 0))/1e6,2) from audience_base
union all select 'email','hard bounced', count_if(hard_bounces_life > 0),
       round(100.0*count_if(hard_bounces_life > 0)/count(*),2),
       round(sum(iff(hard_bounces_life > 0, cp_6mo, 0))/1e6,2) from audience_base
union all select 'email','never engaged on email', count_if(engagement_state_email = 'NEVER_ENGAGED'),
       round(100.0*count_if(engagement_state_email = 'NEVER_ENGAGED')/count(*),2),
       round(sum(iff(engagement_state_email = 'NEVER_ENGAGED', cp_6mo, 0))/1e6,2) from audience_base
union all select 'email','lapsed on email 91d+', count_if(engagement_state_email = 'LAPSED'),
       round(100.0*count_if(engagement_state_email = 'LAPSED')/count(*),2),
       round(sum(iff(engagement_state_email = 'LAPSED', cp_6mo, 0))/1e6,2) from audience_base
union all select 'app','no push token (no send in 180d)', count_if(not deliverable_push),
       round(100.0*count_if(not deliverable_push)/count(*),2),
       round(sum(iff(not deliverable_push, cp_6mo, 0))/1e6,2) from audience_base
union all select 'app','app uninstalled (after last push)', count_if(last_uninstall_at is not null
           and (last_push_send_at is null or last_uninstall_at >= last_push_send_at)),
       round(100.0*count_if(last_uninstall_at is not null
           and (last_push_send_at is null or last_uninstall_at >= last_push_send_at))/count(*),2),
       round(sum(iff(last_uninstall_at is not null
           and (last_push_send_at is null or last_uninstall_at >= last_push_send_at), cp_6mo, 0))/1e6,2)
       from audience_base
union all select 'app','no app session in 90d', count_if(not deliverable_inapp_90d),
       round(100.0*count_if(not deliverable_inapp_90d)/count(*),2),
       round(sum(iff(not deliverable_inapp_90d, cp_6mo, 0))/1e6,2) from audience_base
union all select 'app','no app activity in 12m', count_if(not app_active_12m),
       round(100.0*count_if(not app_active_12m)/count(*),2),
       round(sum(iff(not app_active_12m, cp_6mo, 0))/1e6,2) from audience_base
union all select 'sms','DNC sms', count_if(dnc_sms),
       round(100.0*count_if(dnc_sms)/count(*),2),
       round(sum(iff(dnc_sms, cp_6mo, 0))/1e6,2) from audience_base
order by accounts desc;

-- ================= OUTPUT 3: THE CHANNEL MATRIX -- email x app, mutually exclusive ====
-- The routing table, and the most actionable output in this file. Cells are mutually
-- exclusive and sum to the book.
--   "email only"      -> the default channel works; nothing to change
--   "app only"        -> THESE ARE NOT UNREACHABLE. They are reachable on a channel the
--                        team does not reach for by default, and this cell INCLUDES
--                        accounts that opted out of email -- correctly, because email
--                        consent and app consent are independent.
--   "both"            -> sequence the channels rather than duplicating the message
--   "neither"         -> no channel at all; candidates for the A12 sunset audience
--
-- >>> READ THE pct_risk_suppressed COLUMN BEFORE INTERPRETING CP HERE. Every
--     `marketable_*` flag requires `not risk_suppressed`, so the "neither" cell ABSORBS
--     the entire risk-suppressed population by construction. Those accounts are
--     disproportionately delinquent revolvers, who generate interest and fee revenue and
--     therefore high CP. On HEBCM that makes "neither" look like the most profitable cell
--     in the book (highest median CP) when it is mostly an artifact of the gate order.
--     The marketing-relevant comparison is the post_risk_* columns, which hold risk
--     constant. Quoting the raw CP of "neither" as a recoverable opportunity is wrong --
--     we are not allowed to mail most of it.
select
    case when marketable_email and (marketable_push or marketable_inapp) then '1 both'
         when marketable_email                                           then '2 email only'
         when marketable_push or marketable_inapp                        then '3 app only'
         else                                                                 '4 neither'
    end                                                     as channel_reach,
    count(*)                                                as accounts,
    round(100.0*count(*)/sum(count(*)) over (), 1)          as pct_of_book,
    round(100.0*count_if(risk_suppressed)/count(*), 1)      as pct_risk_suppressed,
    round(sum(cp_6mo)/1e6, 2)                               as cp_6mo_mm,
    round(100.0*sum(cp_6mo)/sum(sum(cp_6mo)) over (), 1)    as pct_of_cp,
    round(median(cp_6mo), 2)                                as med_cp_6mo,
    -- held constant on risk: this is the comparison that means something
    count_if(not risk_suppressed)                           as post_risk_accounts,
    round(sum(iff(not risk_suppressed, cp_6mo, 0))/1e6, 2)  as post_risk_cp_mm,
    round(median(iff(not risk_suppressed, cp_6mo, null)), 2) as post_risk_med_cp,
    round(sum(spend_90d)/1e6, 2)                            as spend_90d_mm,
    round(100.0*count_if(txns_90d > 0)/count(*), 1)         as pct_spender_90d,
    round(100.0*count_if(cp_positive_6mo)/count(*), 1)      as pct_cp_positive
from audience_base
group by 1
order by 1;

-- ---------------------------- OUTPUT 4: REACHABILITY x EMAIL ENGAGEMENT --------------
-- The targeting grid. Cells are mutually exclusive and sum to the book, so this is the
-- one table to put in a deck. CP columns decide which cells are worth the postage.
select
    reachability_state,
    engagement_state_email,
    count(*)                                                as accounts,
    round(100.0*count(*)/sum(count(*)) over (), 1)          as pct_of_book,
    count_if(not risk_suppressed)                           as post_risk,
    round(sum(cp_6mo)/1e6, 2)                               as cp_6mo_mm,
    round(median(cp_6mo), 2)                                as med_cp_6mo,
    round(median(spend_90d), 0)                             as med_spend_90d,
    round(100.0*count_if(txns_90d > 0)/count(*), 1)         as pct_spender_90d,
    round(100.0*count_if(app_active_12m)/count(*), 1)       as pct_app_active_12m,
    round(100.0*count_if(deliverable_push)/count(*), 1)     as pct_push_capable
from audience_base
group by 1, 2
order by accounts desc;

-- ---------------------------- OUTPUT 5: SEGMENT-READY AUDIENCES ----------------------
-- The registered audience codes, sized against this brand's book. Each is reported at
-- four sizes because they are four different numbers and conflating them is the most
-- common sizing error in this work:
--   raw             -- descriptive membership, the behavioural definition only
--   post_risk       -- after the credit/fraud gate
--   mailable_email  -- after risk AND email consent AND email deliverability
--   mailable_app    -- after risk AND platform consent AND push-or-in-app deliverability
-- The two channel columns are reported side by side on purpose: several of these
-- audiences (never-activated, no-wallet) have an IN-APP call to action, so their email
-- size is the wrong number to plan against.
with aud as (
    select 'A01 aud_act_never_activated' as audience,
           activation_status = 'NEVER_ACTIVATED' as member,
           risk_suppressed, marketable_email, marketable_push, marketable_inapp,
           cp_6mo, spend_90d
    from audience_base
    union all select 'A02 aud_act_activated_zero_spend',
           activation_status = 'ACTIVATED_NO_SPEND',
           risk_suppressed, marketable_email, marketable_push, marketable_inapp,
           cp_6mo, spend_90d from audience_base
    union all select 'A04 aud_hab_forming_no_wallet',
           tenure_band in ('T_31_90D','T_91_180D')
               and not coalesce(IS_CARD_IN_DIGITAL_WALLET, false),
           risk_suppressed, marketable_email, marketable_push, marketable_inapp,
           cp_6mo, spend_90d from audience_base
    union all select 'A05 aud_hab_habituated_on_merchant_only',
           txns_90d >= 3 and off_merch_txns_90d = 0,
           risk_suppressed, marketable_email, marketable_push, marketable_inapp,
           cp_6mo, spend_90d from audience_base
    union all select 'A08 aud_ret_dormant_1m',
           txns_30d = 0 and txns_90d > 0,
           risk_suppressed, marketable_email, marketable_push, marketable_inapp,
           cp_6mo, spend_90d from audience_base
    union all select 'A09 aud_ret_dormant_3m_plus',
           txns_90d = 0 and txns_life > 0,
           risk_suppressed, marketable_email, marketable_push, marketable_inapp,
           cp_6mo, spend_90d from audience_base
    union all select 'A12 aud_supp_unreachable_sunset',
           engagement_state_email in ('LAPSED','NEVER_ENGAGED')
               and email_delivered_life >= 10 and not deliverable_push,
           risk_suppressed, marketable_email, marketable_push, marketable_inapp,
           cp_6mo, spend_90d from audience_base
)
select
    audience,
    count_if(member)                                                    as raw,
    count_if(member and not risk_suppressed)                            as post_risk,
    count_if(member and marketable_email)                               as mailable_email,
    count_if(member and (marketable_push or marketable_inapp))          as mailable_app,
    count_if(member and marketable_email
             and (marketable_push or marketable_inapp))                 as mailable_both,
    count_if(member and not marketable_email
             and not marketable_push and not marketable_inapp)          as mailable_neither,
    round(sum(iff(member, cp_6mo, 0))/1e6, 2)                           as cp_6mo_mm,
    round(avg(iff(member, cp_6mo, null)), 2)                            as avg_cp_6mo
from aud
group by 1
order by cp_6mo_mm desc;

-- ---------------------- OUTPUT 6: CP CONCENTRATION BY CHANNEL REACH -----------------
-- The question this whole file exists to answer: is our northstar concentrated in
-- accounts we can still talk to, and on which channel?
-- A12 sunset candidates are deliberately excluded from "recoverable" -- an account with
-- no channel is not a targeting opportunity, it is a write-off.
select
    case when cp_6mo is null                   then '9 CP unmeasured'
         when cp_6mo <= 0                       then '1 CP negative or zero'
         when cp_6mo < 25                       then '2 CP 0-25'
         when cp_6mo < 100                      then '3 CP 25-100'
         when cp_6mo < 250                      then '4 CP 100-250'
         when cp_6mo < 500                      then '5 CP 250-500'
         else                                        '6 CP 500+'
    end                                                     as cp_band,
    count(*)                                                as accounts,
    round(sum(cp_6mo)/1e6, 2)                               as cp_6mo_mm,
    round(100.0*sum(cp_6mo)/sum(sum(cp_6mo)) over (), 1)    as pct_of_cp,
    round(100.0*count_if(marketable_email)/count(*), 1)     as pct_mailable_email,
    round(100.0*count_if(marketable_push)/count(*), 1)      as pct_mailable_push,
    round(100.0*count_if(marketable_inapp)/count(*), 1)     as pct_mailable_inapp,
    round(100.0*count_if(marketable_email or marketable_push
                         or marketable_inapp)/count(*), 1)  as pct_mailable_any,
    round(100.0*count_if(engagement_state_email in ('ACTIVE','COOLING'))/count(*), 1)
                                                            as pct_email_engaged,
    round(100.0*count_if(engagement_state_app in ('ACTIVE','COOLING'))/count(*), 1)
                                                            as pct_app_engaged
from audience_base
group by 1
order by cp_band;
