# KPI selection and base rates

Four sources, four different jobs. Keep them straight.

| Source | Answers |
|---|---|
| KPI Library (Notion) | *Which* KPI to use, its tier, its definition, and what it was used on before |
| Statsig catalog (Snowflake) | Whether that KPI is actually instrumented, and under what canonical metric name |
| **`marketing-audience-query`** skill | The audience, reach and engagement numbers — and the house metric definitions any rate must follow |
| **`data-onboarding-snowflake`** skill | The house rules every Snowflake query here obeys |

**Load both skills before querying.** `data-onboarding-snowflake` is installed at user scope. `marketing-audience-query` is vendored into this skill at `vendor-marketing-audience-query/`. Neither is optional: this file tells you *which* metric to measure, those tell you *how* to measure it correctly.

## 1. KPI Library (Notion)

Data source: `collection://b15444f8-3562-4eeb-98ba-716a144b0ed3` — curated KPIs, compiled from the Data Insights Library, Experiment Tracker, Experiment Playbook, Experiment Metrics Catalog, and the canonical process doc.

Properties:

| Property | Type | Use |
|---|---|---|
| `KPI` | title | Name; often embeds the Statsig metric name in parentheses |
| `Definition` | text | How it is calculated, verbatim from the source spec |
| `KPI Category` | multi-select | `Primary` / `Secondary` / `Guardrail` — multiple means it has served different tiers |
| `Journey Stage` | select | Marketing Outreach, Landing Page, Application Flow, Onboarding & Activation, Spend & Engagement, Retention & Reactivation, Payments, Economics, Risk, Support, Operational |
| `Product Feature(s)` | multi-select | 18 surfaces, e.g. Digital Wallet Provisioning, Autopay, Dormancy Reactivation Series |
| `Experiments / Analyses Used In` | text | Prior experiments, with results where read out |

Pre-built views: `view://406f9f8a-63da-81a6-9edc-000c329c7f3d` (By KPI Category), `view://406f9f8a-63da-8151-bd8a-000ccc7db6fb` (By Product Feature).

### How to select

1. Infer the intervention's **Product Feature** and **Journey Stage** from the 0.1 problem statement. Query the library filtered on those two.
2. Propose **one Primary**, **two Secondary**, and **two Guardrail** KPIs from the returned set that most effectively relate to the prompt.
3. Quote each one's `Definition` verbatim into the doc. Do not paraphrase a definition — the wording is what makes two experiments comparable.
4. For each, name the prior experiments from `Experiments / Analyses Used In`. If a prior experiment on the same feature showed no effect, or was canceled before launch, say so in 0.1 and lead with it in the ticket. A prior null result changes which scenario in 0.6 is the expected one.

Rules that matter:

- **Never invent a KPI.** If nothing in the library fits, say so, propose the closest two, and route the gap to DS. A new KPI is a library change, which is a human decision.
- **The Primary KPI must be the one the 0.2 hypothesis is about.** If the hypothesis names a behaviour with no matching Primary-tier KPI, the hypothesis is the thing to fix or DS needs to add a new KPI. 
- **Guardrails must be able to move against you.** Prefer the library's Risk, Support and Economics entries — spam complaint rate, CS contact rate, DQ30, contribution profit, card cancellation. A guardrail that cannot degrade is not a guardrail.
- **Rate KPIs only for 0.5.** The MDE maths in Appendix A assumes a binary conversion rate. A spend or count KPI (`gross_total_spend`, `gross_off_merch_txn_count`) needs the continuous-outcome variant noted in Appendix A, using historical variance instead of `p(1-p)`. If the Primary is continuous, say so and hand 0.5 to DS rather than running the binary formula on it.
-**Calculate the base rates** The organic base rate calculations need to be brand specific and queried via snowflake, and validated for accuracy. 

## 2. Statsig catalog (Snowflake)

Database `CONSUMER_PRD`, schema `STATSIG`. Fivetran-synced, so always filter `COALESCE(_FIVETRAN_DELETED, FALSE) = FALSE`.

| Table | Rows | Use |
|---|---|---|
| `METRIC` | 100 (84 active, non-hidden) | Canonical metric name, description, owner, team |
| `METRIC_TAG` | 80 | Metric tagging |
| `EXPERIMENT` | 59 | Past and current Statsig experiments |
| `EXPERIMENT_PRIMARY_METRIC` | 99 | Which metrics prior experiments designated Primary |
| `EXPERIMENT_SECONDARY_METRIC` | 166 | Same for Secondary |

Use it for two checks:

1. **Is the KPI instrumented?** Match the parenthesised metric name in the library's `KPI` title against `METRIC.NAME`. Many library entries carry it directly — `Activation rate (activation_rate)`, `Gross off-merchant spend (gross_off_merch_spend)`, `Off-merchant activation rate (off_merch_activation_rate)`, `Wallet provisioning rate (add_to_wallet_succeeded, 90d)`. That parenthesis is the join key. A KPI with no match is not yet a Statsig metric; note it as an instrumentation dependency in 0.7 under "Product / tech dependencies resolved?".
2. **What did comparable experiments use?** Join `EXPERIMENT` to `EXPERIMENT_PRIMARY_METRIC` / `EXPERIMENT_SECONDARY_METRIC` to see the tiering precedent for this surface. This corroborates the library rather than replacing it.

```sql
SELECT NAME, TYPE, TEAM, OWNER_NAME, DESCRIPTION
FROM CONSUMER_PRD.STATSIG.METRIC
WHERE COALESCE(_FIVETRAN_DELETED, FALSE) = FALSE
  AND COALESCE(IS_HIDDEN, FALSE) = FALSE
ORDER BY NAME;
```

### What the catalog cannot do

Every active metric is `TYPE = 'user_warehouse'` with an empty `LINEAGE_EVENTS` array. These are warehouse-native metrics: the SQL that defines each one lives in Statsig's own configuration, not in Snowflake. So `METRIC` is a **name-and-description registry, not a computable definition**. You cannot derive a base rate from it.

## 3. Where base rates come from

**Not from the Statsig event tables.** Compute the 0.4 base rate from the `EDW_PRD.*` analytics marts, aggregated at `product_account_uuid` grain, in the metric-source shape above.

`CONSUMER_PRD.EXPERIMENT.EXPOSURES` **is** live and current. Use it for assignment reality, not outcomes — and as a way to validate historic experiment lift for 0.6:

- Prior and in-flight experiment membership, for the program-holdout overlap check.
- Realistic arm sizes that comparable experiments actually achieved, as a sanity check on 0.3.

Base rates come from `EDW_PRD.MARTS` and `CONSUMER_PRD.*`. Starting points confirmed present:

| Mart | Serves |
|---|---|
| `MRT_PUBLIC__DIM_PRODUCT_ACCOUNTS` | 0.3 total eligible universe |
| `MRT__DAILY_MARKETING_SUPPRESSION_FLAGS` | 0.3 suppression gates, contactability, DNC |
| `MRT__FCT_ACQUISITION_FUNNEL` | 0.4 funnel steps for acquisition-stage KPIs |
| `MRT__DAILY_FCT_TRANSACTION_EVENTS_HISTORY` | 0.4 activation and spend KPIs |
| `HEVO_PRD.MYSQL_SNAPSHOT.REWARDS_REWARDS_OFFER` | for rewards and LTO funnel and KPIs
|`EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT`| use for contribution profit estimates for organic base rates
|`EDW_PRD.MARTS.MRT_PUBLIC__FCT_TRANSACTIONS`| for all transactions data
|`EDW_PRD.MARTS.MRT_PUBLIC__DIM_APPLICATIONS`| for all application data
|`CONSUMER_PRD.PUBLIC.MOBILE_EVENTS`| for all telemetry events

### The metric source contract — build the base rate in this shape

**No dbt project sends KPIs to Statsig.** Verified 2026-11-05 against `lighthouse` and the warehouse. Statsig is warehouse-native: it runs console-configured SQL against Snowflake on each scan, and writes its scan artifacts back into `CONSUMER_PRD.EXPERIMENT` (`metric_source_ripeness_*`, `windowed_metrics_*`, `results_*`, `regression_adjustments_*` — 1,595 objects, all Statsig-written, none dbt-managed). `STATSIG_ROLE` holds `ALL PRIVILEGES` on future tables in that schema, which is why they appear there.

The one dbt model that feeds Statsig is `lighthouse` `models/exports/statsig/exports_statsig__lcm_holdout_assignments.sql` — a **view** supplying *assignments*, not KPIs. Do not look for a KPI equivalent; there isn't one, and a metric source needs no dbt model or materialized view.

A **metric source** is SQL at **unit/day grain** emitting:

| Column | Contract |
|---|---|
| unit ID | The randomization unit, mapped to a Statsig Unit ID. `product_account_uuid` → `userID`, matching the assignment export's `unit_id` / `unit_type` |
| timestamp | One row per unit per day. Name it what you like; it is mapped in the console |
| one column per metric | **A metric Statsig cannot see as a column does not exist.** JSON is invisible to it — parse inline, expose each value as its own count, amount or flag |

`{statsig_start_date}` / `{statsig_end_date}` go in the `WHERE` clause **left literal**; Statsig substitutes the scan window.

**Construct the 0.4 base-rate query at that grain and with that metric definition, then collapse it to a rate.** If Phase 0 measures the KPI one way and the readout's metric source measures it another, the MDE in 0.5 was sized against a different quantity than the experiment will report, and the two will disagree for reasons nobody can reconstruct later. Building it in metric-source shape also means the query is reusable as the metric source itself.

```sql
-- Base rate for 0.4, in the shape the readout's metric source will use.
with audience as (

    select pa.product_account_uuid
    from EDW_PRD.MARTS.MRT_PUBLIC__DIM_PRODUCT_ACCOUNTS as pa
    where pa.merchant_combname = '<brand>'
        and not coalesce(pa.is_test_account, false)
        and pa.is_booked

)

-- unit/day grain, one column per metric, named exactly as the Statsig metric
, unit_day as (

    select
        t.product_account_uuid as unit_id
        , to_date(t.transaction_confirmed_at_et) as event_date
        , count_if(not t.is_on_merchant) as off_merch_txn_count
        , sum(iff(not t.is_on_merchant, -t.amount, 0)) as off_merch_spend
    from EDW_PRD.MARTS.MRT_PUBLIC__FCT_TRANSACTIONS as t
    inner join audience as a
        on t.product_account_uuid = a.product_account_uuid
    where t.is_settled_purchase
        and not coalesce(t.is_stmt_pseudo_txn, false)
        -- at readout these bounds become {statsig_start_date} / {statsig_end_date}, left literal
        and t.transaction_confirmed_at_et >= '<cohort_start>'
        and t.transaction_confirmed_at_et < '<cohort_end>'
    group by 1, 2

)

-- Phase 0 collapses unit/day to a single rate. The readout does not.
, final as (

    select
        count(distinct a.product_account_uuid) as units
        , count(distinct ud.unit_id) as units_converting
        , round(100.0 * count(distinct ud.unit_id)
            / nullif(count(distinct a.product_account_uuid), 0), 4) as base_rate_pct
    from audience as a
    left join unit_day as ud
        on a.product_account_uuid = ud.unit_id

)

select * from final
```

Two conventions inherited from the assignment export, because both have cost an analysis before:

- **Statsig matches on exact strings.** Experiment and group names are compared byte for byte; a case or spacing difference drops the unit from the analysis **silently rather than erroring**. Name a metric column to match `METRIC.NAME` exactly.
- **Emit only units whose membership is real.** The export filters to `is_enforced` because emitting ineligible units dilutes the measured effect toward zero with no indication it happened. The same applies to a base-rate cohort.

**Check for an existing metric source before defining a new one.** Spend, transaction counts and activation may already be modelled at the right grain; reuse beats rebuilding, and a second definition of the same KPI is how two readouts come to disagree. The console is the only place that list is visible, so this is a question for DS in the ticket, not something the warehouse can answer.

## 4. Snowflake access

Connection, role, warehouse, auth and the `ACCOUNT_USAGE` limitation are in [config.md](config.md) under "Snowflake". Two rules specific to KPI work:

- **Verify column names before any `SELECT`**, per `data-onboarding-snowflake`. Do not guess.
- **Record every query in the doc's `Appendix B — Data Lineage` as it runs**, not in a pass at the end. See [phase-0.md](phase-0.md).
