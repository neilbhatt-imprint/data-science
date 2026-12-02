#!/usr/bin/env python3
"""Read-only audience EDA for Phase 0 — no Snowflake writes, no materialized base.

Implements marketing-audience-query's sql/04_eda_attributes.sql outputs without
needing audience_base materialized in a sandbox. The base is inlined as a CTE and
re-sent per output; this costs more compute than a transient table but requires no
CREATE privilege, which is the right trade for a Phase 0 go/no-go.

Key structural difference from the original: the audience and the brand book come
from ONE scan, via an `is_audience` flag. The original re-derives the baseline
separately, which lets audience and book figures drift apart. Here they cannot.

Usage:
    eda_readonly.py --brand KROG --predicate "not coalesce(a.IS_CARD_IN_DIGITAL_WALLET,false)"
    eda_readonly.py --brand KROG --predicate "..." --output 0,1,2
    eda_readonly.py --brand HEB --predicate "true" --tenure-months 3

Outputs (matching the source script's numbering):
    0  column coverage          -- run and read FIRST; decides what you may believe
    1  continuous summary       -- mean WITH median, audience beside book
    2  banded distributions     -- index vs book, Unknown band last
    3  CP deciles               -- decile on contribution profit, not spend
    5  geography                -- state, audience % vs book %, index
Output 4 (two-axis cross-tab) is deliberately omitted: the axes are chosen per
experiment, so a generic version would be a guess. Build it by hand.

Conventions enforced here, from the source script's header:
  medians with means · coverage before central tendency · null is a band not a gap
  · zero is not null · a baseline column beside every distribution
"""

import argparse
import json
import subprocess
import sys

CONN = "default"

# Anchors. Feature views carry a partial current-month row from day 1, so anchor to
# the last complete month. CP anchors to the last CLOSED income statement, which is
# NOT max(ACTIVITY_MONTH) -- the current month has populated CP with
# IS_INCOME_STATEMENT_AVAILABLE = false on every row and the number looks real.
FEATURE_ANCHOR = "last_day(dateadd('month', -1, current_date))"
CP_TABLE = "EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT"


def base_cte(brand, predicate, tenure_months, fast=False):
    """One scan, both populations. `is_audience` separates them.

    The two __MONTHLY feature sources are dbt VIEWS, not tables, so each scan
    re-computes the whole view -- measured at ~2 minutes regardless of how small
    the audience is. `fast=True` drops them, which costs the utilization /
    revolver / autopay / DPD / spend columns but returns in seconds.
    """
    tenure = (
        f"and a.BOOK_DATE_EST >= dateadd(month, -{tenure_months}, current_date)"
        if tenure_months
        else ""
    )
    if fast:
        monthly_cols = """
        null::float   as utilization,
        null::boolean as is_revolver,
        null::boolean as has_autopay,
        null::number  as dpd_max_12mo,
        null::float   as spend_90d,
        null::float   as off_merch_spend_90d,
        null::number  as off_merch_txn_90d,
        null::number  as active_days_1mo"""
        monthly_joins = ""
    else:
        monthly_cols = """
        -- current payment behaviour
        pb.CREDIT_LINE__UTILIZATION__RATIO__CURRENT__MONTHLY      as utilization,
        -- these arrive as NUMBER(1,0), not BOOLEAN; coerce or iff() rejects them
        to_boolean(pb.CREDIT_LINE__REVOLVER__FLAG__CURRENT__MONTHLY) as is_revolver,
        to_boolean(pb.CREDIT_LINE__AUTOPAY__FLAG__CURRENT__MONTHLY)  as has_autopay,
        pb.CREDIT_LINE__DAYS_PAST_DUE__MAX__ROLL_12MO__MONTHLY    as dpd_max_12mo,
        -- spend. zero is NOT null: coalesce aggregates on purpose.
        coalesce(tb.CREDIT_LINE__NET_TXN_SPEND__SUM__ROLL_90D__MONTHLY, 0)   as spend_90d,
        coalesce(tb.CREDIT_LINE__OFF_MERCH_SPEND__SUM__ROLL_90D__MONTHLY, 0) as off_merch_spend_90d,
        coalesce(tb.CREDIT_LINE__OFF_MERCH_TXN__COUNT__ROLL_90D__MONTHLY, 0) as off_merch_txn_90d,
        coalesce(tb.CREDIT_LINE__ACTIVE_DAYS__COUNT__ROLL_1MO__MONTHLY, 0)   as active_days_1mo"""
        monthly_joins = f"""
    left join EDW_FEATURES_PRD.TRANSACTIONS.FTR_TRANSACTIONS__PAYMENT_BEHAVIOR__MONTHLY pb
           on a.PRODUCT_ACCOUNT_UUID = pb.PRODUCT_ACCOUNT_UUID
          and pb.FEATURE_TIMESTAMP = {FEATURE_ANCHOR}
    left join EDW_FEATURES_PRD.TRANSACTIONS.FTR_TRANSACTIONS__TXN_BEHAVIOR__MONTHLY tb
           on a.PRODUCT_ACCOUNT_UUID = tb.PRODUCT_ACCOUNT_UUID
          and tb.FEATURE_TIMESTAMP = {FEATURE_ANCHOR}"""
    return f"""
with cp_anchor as (
    select max(ACTIVITY_MONTH) as m
    from {CP_TABLE}
    where IS_INCOME_STATEMENT_AVAILABLE and IS_INCLUDED_REPORTING
),
cp as (
    select p.PRODUCT_ACCOUNT_UUID,
           p.CONTRIBUTION_PROFIT as cp_1mo,
           p.IS_REVOLVER         as cp_is_revolver
    from {CP_TABLE} p
    join cp_anchor on p.ACTIVITY_MONTH = cp_anchor.m
    where p.IS_INCOME_STATEMENT_AVAILABLE and p.IS_INCLUDED_REPORTING
),
scoped as (
    select
        a.PRODUCT_ACCOUNT_UUID,
        -- the audience flag: everything else in this CTE is the brand book
        ({predicate}) {tenure}                                  as is_audience,
        -- northstar
        cp.cp_1mo,
        cp.cp_is_revolver,
        -- origination-time demographics (as-of = booking, NOT current)
        m.CREDIT_LINE__CARD_LIMIT__VALUE__STATIC__STATIC         as credit_limit_orig,
        m.CREDIT_LINE__CARD_APR__VALUE__STATIC__STATIC           as apr_orig,
        -- Vantage 1-299 are sentinels, not scores. Reject them.
        iff(m.CREDIT_LINE__VANTAGE_SCORE__VALUE__STATIC__STATIC between 300 and 850,
            m.CREDIT_LINE__VANTAGE_SCORE__VALUE__STATIC__STATIC, null) as vantage_orig,
        m.CREDIT_LINE__SPEND_PROPENSITY__VALUE__STATIC__STATIC    as spend_propensity,
        m.CREDIT_LINE__ADDRESS_STATE__VALUE__STATIC__STATIC       as address_state,
        m.CREDIT_LINE__CONVERTED_CARDHOLDER__FLAG__STATIC__STATIC as is_converted,{monthly_cols}
    from EDW_PRD.MARTS.MRT_PUBLIC__DIM_PRODUCT_ACCOUNTS a
    left join cp on a.PRODUCT_ACCOUNT_UUID = cp.PRODUCT_ACCOUNT_UUID
    left join EDW_FEATURES_PRD.MEMBER.FTR_MEMBER__APPLICATION_ATTRIBUTES__STATIC m
           on a.PRODUCT_ACCOUNT_UUID = m.PRODUCT_ACCOUNT_UUID{monthly_joins}
    where a.MERCHANT_SHORTNAME = '{brand}'
      and not coalesce(a.IS_TEST_ACCOUNT, false)
      and a.IS_BOOKED and a.STATUS = 'ACTIVE'
)"""


CONTINUOUS = [
    ("cp_1mo (NORTHSTAR)", "cp_1mo"),
    ("credit_limit_orig", "credit_limit_orig"),
    ("apr_orig", "apr_orig"),
    ("vantage_orig", "vantage_orig"),
    ("spend_propensity", "spend_propensity"),
    ("utilization", "utilization"),
    ("spend_90d", "spend_90d"),
    ("off_merch_spend_90d", "off_merch_spend_90d"),
    ("off_merch_txn_90d", "off_merch_txn_90d"),
    ("active_days_1mo", "active_days_1mo"),
    ("dpd_max_12mo", "dpd_max_12mo"),
]

BANDS = {
    "vantage_orig": """case when vantage_orig is null then 'Unknown'
         when vantage_orig < 580 then '1 <580'
         when vantage_orig < 670 then '2 580-669'
         when vantage_orig < 740 then '3 670-739'
         when vantage_orig < 800 then '4 740-799'
         else '5 800+' end""",
    # utilization takes NEGATIVE values (credit balances) and values ABOVE 1.
    # Negatives get their own band rather than being swept into 0%.
    "utilization": """case when utilization is null then 'Unknown'
         when utilization < 0 then '0 negative (credit bal)'
         when utilization = 0 then '1 zero'
         when utilization <= 0.10 then '2 0-10%'
         when utilization <= 0.30 then '3 10-30%'
         when utilization <= 0.60 then '4 30-60%'
         when utilization <= 1.00 then '5 60-100%'
         else '6 >100%' end""",
    "credit_limit_orig": """case when credit_limit_orig is null then 'Unknown'
         when credit_limit_orig < 500 then '1 <500'
         when credit_limit_orig < 1000 then '2 500-999'
         when credit_limit_orig < 2500 then '3 1000-2499'
         when credit_limit_orig < 5000 then '4 2500-4999'
         else '5 5000+' end""",
    "cp_1mo": """case when cp_1mo is null then 'Unknown'
         when cp_1mo < 0 then '1 negative'
         when cp_1mo = 0 then '2 zero'
         when cp_1mo <= 5 then '3 0-5'
         when cp_1mo <= 20 then '4 5-20'
         else '5 20+' end""",
    "spend_90d": """case when spend_90d <= 0 then '1 none'
         when spend_90d < 100 then '2 <100'
         when spend_90d < 500 then '3 100-499'
         when spend_90d < 2000 then '4 500-1999'
         else '5 2000+' end""",
}


class QueryError(Exception):
    """One output failing must not kill the others."""


def run(sql):
    try:
        r = subprocess.run(
            ["snow", "sql", "-c", CONN, "-q", sql, "--format", "json"],
            capture_output=True, text=True, timeout=900,
        )
    except subprocess.TimeoutExpired:
        raise QueryError("timed out after 900s — try --fast, or narrow the predicate")
    if r.returncode != 0:
        detail = (r.stdout or r.stderr or "").strip().replace("\n", " ")[:300]
        raise QueryError(f"exit {r.returncode}: {detail}")
    try:
        return json.loads(r.stdout)
    except json.JSONDecodeError:
        raise QueryError(f"unparseable result: {r.stdout[:300]}")


def attempt(label, fn):
    """Run one output, reporting failure in place rather than aborting the run."""
    try:
        return fn()
    except QueryError as e:
        return (f"_**{label} did not run.** {e}_\n\n_Report this gap in the ticket "
                f"rather than omitting the section silently._\n")


def md(rows, headers):
    if not rows:
        return "_(no rows)_\n"
    out = ["| " + " | ".join(headers) + " |",
           "|" + "|".join(["---"] * len(headers)) + "|"]
    for r in rows:
        out.append("| " + " | ".join(
            "" if r.get(h) is None else str(r.get(h)) for h in headers) + " |")
    return "\n".join(out) + "\n"


def output_0(base):
    cols = [c for _, c in CONTINUOUS] + ["address_state", "is_revolver", "has_autopay"]
    sel = ",\n".join(
        f"       count({c}) as \"{c}\"" for c in cols)
    sql = f"""{base}
select count(*) as "_n",
{sel}
from scoped where is_audience"""
    row = run(sql)[0]
    n = row.pop("_n")
    rows = [{"attribute": k,
             "populated": v,
             "pct_populated": round(100.0 * v / n, 1) if n else None}
            for k, v in row.items()]
    rows.sort(key=lambda r: (r["pct_populated"] or 0))
    note = ("\n**n = {:,}.** Under ~70% populated requires a stated caveat; "
            "under ~30% carries no headline number.\n".format(n))
    return md(rows, ["attribute", "populated", "pct_populated"]) + note


def output_1(base):
    """Single scan. `median(iff(is_audience, col, null))` works because median
    ignores nulls, which gives a filtered percentile without a second pass."""
    sel = []
    for i, (_, col) in enumerate(CONTINUOUS):
        for pop, guard in (("aud", "is_audience"), ("bk", "true")):
            e = f"iff({guard}, {col}, null)"
            sel += [
                f'count({e}) as "c{i}_{pop}"',
                f'round(avg({e}),2) as "m{i}_{pop}"',
                f'round(median({e}),2) as "d{i}_{pop}"',
                f'round(percentile_cont(0.25) within group (order by {e}),2) as "l{i}_{pop}"',
                f'round(percentile_cont(0.75) within group (order by {e}),2) as "u{i}_{pop}"',
            ]
    sql = f"{base}\nselect\n  " + ",\n  ".join(sel) + "\nfrom scoped"
    r = run(sql)[0]
    rows = []
    for i, (label, _) in enumerate(CONTINUOUS):
        for pop, name in (("aud", "audience"), ("bk", "book")):
            rows.append({
                "attribute": label, "pop": name,
                "n": r.get(f"c{i}_{pop}"), "mean": r.get(f"m{i}_{pop}"),
                "median": r.get(f"d{i}_{pop}"), "p25": r.get(f"l{i}_{pop}"),
                "p75": r.get(f"u{i}_{pop}"),
            })
    return md(rows, ["attribute", "pop", "n", "mean", "median", "p25", "p75"]) + (
        "\n**Mean and median are both present deliberately** — these distributions are "
        "right-skewed and a lone mean gets quoted as typical.\n")


def output_2(base, attr):
    band = BANDS[attr]
    sql = f"""{base}
, banded as (select {band} as band, is_audience from scoped)
select band,
       sum(iff(is_audience,1,0)) as aud_n,
       round(100.0*sum(iff(is_audience,1,0))/nullif(sum(sum(iff(is_audience,1,0))) over (),0),2) as aud_pct,
       round(100.0*count(*)/sum(count(*)) over (),2) as book_pct,
       round( (100.0*sum(iff(is_audience,1,0))/nullif(sum(sum(iff(is_audience,1,0))) over (),0))
            / nullif(100.0*count(*)/sum(count(*)) over (),0) * 100, 0) as index_vs_book
from banded group by band
order by iff(band='Unknown',1,0), band"""
    rows = run(sql)
    return md(rows, ["BAND", "AUD_N", "AUD_PCT", "BOOK_PCT", "INDEX_VS_BOOK"])


def output_3(base):
    sql = f"""{base}
, d as (select *, ntile(10) over (order by cp_1mo desc nulls last) as cp_decile
        from scoped where is_audience and cp_1mo is not null)
select cp_decile, count(*) as n,
       round(avg(cp_1mo),2) as mean_cp, round(median(cp_1mo),2) as median_cp,
       round(median(spend_90d),2) as median_spend_90d,
       round(median(utilization),3) as median_util,
       round(100.0*avg(iff(is_revolver,1,0)),1) as pct_revolver
from d group by cp_decile order by cp_decile"""
    rows = run(sql)
    sign = run(f"""{base}
select round(100.0*avg(iff(cp_1mo < 0,1,0)),1) as pct_cp_negative,
       round(100.0*avg(iff(cp_1mo = 0,1,0)),1) as pct_cp_zero,
       round(100.0*avg(iff(cp_1mo > 0,1,0)),1) as pct_cp_positive
from scoped where is_audience and cp_1mo is not null""")[0]
    return md(rows, ["CP_DECILE", "N", "MEAN_CP", "MEDIAN_CP",
                     "MEDIAN_SPEND_90D", "MEDIAN_UTIL", "PCT_REVOLVER"]) + (
        f"\n**CP sign distribution:** {sign['PCT_CP_NEGATIVE']}% negative · "
        f"{sign['PCT_CP_ZERO']}% zero · {sign['PCT_CP_POSITIVE']}% positive. "
        "CP is net and frequently negative — the mean can be positive while the "
        "median is not.\n")


def output_5(base):
    sql = f"""{base}
select coalesce(address_state,'Unknown') as state,
       sum(iff(is_audience,1,0)) as aud_n,
       round(100.0*sum(iff(is_audience,1,0))/nullif(sum(sum(iff(is_audience,1,0))) over (),0),2) as aud_pct,
       round(100.0*count(*)/sum(count(*)) over (),2) as book_pct,
       round( (100.0*sum(iff(is_audience,1,0))/nullif(sum(sum(iff(is_audience,1,0))) over (),0))
            / nullif(100.0*count(*)/sum(count(*)) over (),0) * 100, 0) as index_vs_book
from scoped group by 1
qualify sum(iff(is_audience,1,0)) > 0
order by aud_n desc nulls last limit 15"""
    return md(run(sql), ["STATE", "AUD_N", "AUD_PCT", "BOOK_PCT", "INDEX_VS_BOOK"])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--brand", required=True, help="MERCHANT_SHORTNAME, e.g. KROG")
    ap.add_argument("--predicate", required=True,
                    help="audience predicate over alias `a`, e.g. "
                         "\"not coalesce(a.IS_CARD_IN_DIGITAL_WALLET,false)\"")
    ap.add_argument("--tenure-months", type=int, default=None,
                    help="restrict audience to accounts booked within N months")
    ap.add_argument("--output", default="0,1,2,3,5",
                    help="comma list of outputs to run (default all)")
    ap.add_argument("--bands", default="vantage_orig,utilization,cp_1mo,spend_90d",
                    help="attributes to band in output 2")
    ap.add_argument("--fast", action="store_true",
                    help="skip the two __MONTHLY feature views (~2min each, they are "
                         "dbt views so each scan recomputes them). Loses utilization, "
                         "revolver, autopay, DPD and spend columns.")
    args = ap.parse_args()

    base = base_cte(args.brand, args.predicate, args.tenure_months, args.fast)
    want = {s.strip() for s in args.output.split(",")}

    print(f"# Audience EDA — {args.brand}\n")
    print(f"- **Audience predicate:** `{args.predicate}`"
          + (f" · booked within {args.tenure_months}mo" if args.tenure_months else ""))
    print(f"- **Baseline:** all active booked non-test `{args.brand}` accounts (the book)")
    print(f"- **Feature as-of:** {FEATURE_ANCHOR} · **CP as-of:** last closed income statement")
    print("- **Read-only:** no tables created; base inlined as a CTE, audience and "
          "book from one scan so they cannot drift")
    if args.fast:
        print("- **FAST MODE:** monthly feature views skipped — utilization, revolver, "
              "autopay, DPD and spend are unavailable in this run\n")
    else:
        print("")

    if "0" in want:
        print("## EDA.0 Column coverage\n");  print(attempt("EDA.0", lambda: output_0(base)))
    if "1" in want:
        print("## EDA.1 Continuous attribute summary\n");  print(attempt("EDA.1", lambda: output_1(base)))
    if "2" in want:
        print("## EDA.2 Banded distributions — audience vs book\n")
        for attr in [b.strip() for b in args.bands.split(",")]:
            if attr not in BANDS:
                print(f"_(no band defined for `{attr}`)_\n");  continue
            print(f"### {attr}\n");  print(attempt(f"EDA.2 {attr}", lambda a=attr: output_2(base, a)))
    if "3" in want:
        print("## EDA.3 Value deciles — on contribution profit\n");  print(attempt("EDA.3", lambda: output_3(base)))
    if "5" in want:
        print("## EDA.5 Geography\n");  print(attempt("EDA.5", lambda: output_5(base)))

    print("\n_EDA.4 (two-axis cross-tab) is omitted by design — the axes are chosen "
          "per experiment. Build it by hand._")


if __name__ == "__main__":
    main()
