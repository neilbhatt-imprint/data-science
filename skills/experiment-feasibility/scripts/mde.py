#!/usr/bin/env python3
"""Variant-count and MDE planning calculator for Phase 0 section 0.5.

Implements the formulas in Appendix A of the Phase 0 template exactly:
80% power, two-sided 5% family-wise alpha, Bonferroni-adjusted across K
treatment-versus-control comparisons.

TWO MODES. Which one applies is set by whether an audience exists.

1. SIZED mode -- an existing population can be enumerated in advance, so
   N is known and the question is "what can we detect?".

    mde.py --audience 120000 --base-rate 0.047
    mde.py --audience 120000 --base-rate 0.047 --delta 0.01
    mde.py --audience 120000 --base-rate 0.047 --relative

2. UNSIZED mode -- there is no existing audience to size, because the
   population arrives during the campaign rather than sitting in a file.
   Acquisition and activation campaigns on partner-owned surfaces are the
   usual case: the units are prospects, so no suppression/consent/reach
   funnel applies and there is no N to put in. Omit --audience and the
   question inverts to "how big must each group be?".

    mde.py --base-rate 0.3333
    mde.py --base-rate 0.3333 --holdout 0.1,0.2,0.3,0.5

   Output is the required treatment and holdout group sizes at the target,
   not an achievable MDE. Report those as a requirement the campaign must
   meet, and compare them against forecast arrival volume separately.

    --delta     absolute MDE target in proportion units (default 0.01 = 1pp)
    --relative  interpret the target as 1% relative lift (delta = 0.01 * p)
    --max-k     highest variant count to evaluate (default 10)
    --holdout   comma-separated control-group shares to size (unsized mode;
                default 0.5,0.3,0.2,0.1). 0.5 is equal allocation and is
                always the cheapest; a smaller holdout costs total sample.

These are normal-approximation planning numbers, not an exact power
calculation -- validate the chosen design with a two-proportion power
calculation or simulation before approval.
"""

import argparse
import math
from statistics import NormalDist

POWER = 0.80
ALPHA = 0.05

_nd = NormalDist()


def z(q):
    return _nd.inv_cdf(q)


def z_alpha(k):
    """Two-sided, Bonferroni-adjusted critical value for k comparisons."""
    return z(1 - ALPHA / (2 * k))


def mde(n_per_arm, p, k):
    """Absolute MDE for k treatments with n_per_arm accounts in each arm."""
    if n_per_arm <= 0:
        return float("inf")
    return (z_alpha(k) + z(POWER)) * math.sqrt(2 * p * (1 - p) / n_per_arm)


def n_required(p, delta, k):
    """Minimum accounts per arm to detect delta with k comparisons."""
    return math.ceil(2 * p * (1 - p) * (z_alpha(k) + z(POWER)) ** 2 / delta**2)


def n_total_allocated(p, delta, k, holdout):
    """Total N across control + k treatments when control holds `holdout` share.

    Each treatment gets (1 - holdout) / k of the total. Derived from the
    variance of a two-proportion difference,

        (z_alpha + z_beta)^2 * p(1-p) * (1/n_t + 1/n_c) = delta^2

    with n_t = N(1-holdout)/k and n_c = N*holdout. At holdout = 1/(k+1) this
    reduces to equal allocation and agrees with (k+1) * n_required().
    """
    if not 0 < holdout < 1:
        raise ValueError("holdout must be strictly between 0 and 1")
    factor = k / (1 - holdout) + 1 / holdout
    return math.ceil((z_alpha(k) + z(POWER)) ** 2 * p * (1 - p) * factor / delta**2)


DAYS_PER_MONTH = 30.44


def fmt_runtime(months):
    """Render a runtime for the 0.5 table. None means unreachable, not long."""
    if months is None:
        return "not reachable"
    return f"{months:.1f} mo"


def runtime_months(k, p, delta, n_total, window_days, monthly_flow, meets):
    """Calendar months from first randomization to the primary-KPI readout.

    Runtime is enrollment time plus the outcome window. Which term dominates
    depends on whether the audience is a stock or a flow, and the two cases
    give genuinely different answers -- so the caller must say which.

    STOCK (monthly_flow is None): the population sits in a file and is
    randomized in one event, so enrollment is zero and runtime is just the
    outcome window -- the same for every K. Note that this is the runtime of
    the design as sized, not the runtime to reach the target: a design that
    misses the target still reads out on schedule, it just detects less. A
    stock audience does not grow, so missing the target is permanent, and
    that belongs in the "meets target" column rather than this one.

    FLOW (monthly_flow set): units arrive during the campaign, so enrollment
    runs until enough have accrued to meet the target at this K. More arms
    then cost calendar time rather than detectable effect, which is the
    trade-off 0.5 exists to show.

    Excludes data-settlement lag and the readout itself. A contribution-profit
    guardrail reads later still, because of the vesting lag.
    """
    window_months = window_days / DAYS_PER_MONTH

    if monthly_flow is None:
        return window_months

    required_total = (k + 1) * n_required(p, delta, k)
    return required_total / monthly_flow + window_months


def report_unsized(p, delta, kind, max_k, holdouts):
    """No existing audience: solve for the group sizes the target demands."""
    print(f"p = {p:.4%}   target = {kind} (delta = {delta:.5f})")
    print(f"Power {POWER:.0%}, two-sided {ALPHA:.0%} family-wise, "
          f"Bonferroni across K comparisons")
    print("\nNo audience supplied -- sizing the groups the target requires.")
    print("There is no detectable-effect answer without an N; the answer is a "
          "requirement.\n")

    print(f"{'K':>3}  {'holdout':>8}  {'total N':>10}  {'per treatment':>14}  "
          f"{'holdout N':>10}")
    print("-" * 54)
    for k in range(1, max_k + 1):
        for h in holdouts:
            total = n_total_allocated(p, delta, k, h)
            per_t = math.ceil(total * (1 - h) / k)
            n_c = math.ceil(total * h)
            print(f"{k:>3}  {h:>7.0%}  {total:>10,}  {per_t:>14,}  {n_c:>10,}")
        print()

    equal = n_total_allocated(p, delta, 1, 0.5)
    print(f"RESULT: at K=1 and equal allocation the design needs "
          f"{equal:,} units in total,")
    print(f"  {math.ceil(equal / 2):,} in treatment and "
          f"{math.ceil(equal / 2):,} in holdout.")
    print("  Equal allocation is always the cheapest in total sample. A "
          "smaller holdout")
    print("  raises total N sharply -- a 10% holdout costs roughly 2.8x the "
          "50/50 total.")
    print("\n  Report these as a requirement in 0.5, and compare them against "
          "forecast")
    print("  arrival volume for the window. If the forecast falls short, that "
          "is the")
    print("  finding: record 'No' on audience sufficiency and say what volume "
          "would")
    print("  be needed. Do not invent an audience number to fill the row.")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--audience", type=int, default=None,
                    help="N: recommended audience. Omit when no existing "
                         "audience can be sized (acquisition / activation), "
                         "to solve for required group sizes instead")
    ap.add_argument("--base-rate", type=float, required=True,
                    help="p: organic base rate from 0.4, as a decimal")
    ap.add_argument("--delta", type=float, default=0.01,
                    help="target absolute MDE (default 0.01 = 1pp)")
    ap.add_argument("--relative", action="store_true",
                    help="treat --delta as a relative lift instead")
    ap.add_argument("--max-k", type=int, default=10)
    ap.add_argument("--outcome-window", type=int, default=None,
                    help="primary-KPI measurement window in days, per unit "
                         "(e.g. 90). Adds the runtime column to the 0.5 table")
    ap.add_argument("--monthly-flow", type=int, default=None,
                    help="units arriving per month, if the audience accrues "
                         "rather than sitting in a file. Omit for a stock "
                         "audience, where runtime is the outcome window")
    ap.add_argument("--holdout", type=str, default="0.5,0.3,0.2,0.1",
                    help="comma-separated control shares to size, unsized "
                         "mode only (default 0.5,0.3,0.2,0.1)")
    args = ap.parse_args()

    n_total, p = args.audience, args.base_rate
    if not 0 < p < 1:
        ap.error("--base-rate must be strictly between 0 and 1")
    if n_total is not None and n_total <= 0:
        ap.error("--audience must be positive")
    if args.outcome_window is not None and args.outcome_window <= 0:
        ap.error("--outcome-window must be positive")
    if args.monthly_flow is not None and args.monthly_flow <= 0:
        ap.error("--monthly-flow must be positive")
    if args.monthly_flow is not None and args.outcome_window is None:
        ap.error("--monthly-flow needs --outcome-window to give a runtime")

    delta = args.delta * p if args.relative else args.delta
    kind = f"{args.delta:.1%} relative" if args.relative else f"{delta * 100:.2f}pp absolute"

    if n_total is None:
        try:
            holdouts = [float(h) for h in args.holdout.split(",") if h.strip()]
        except ValueError:
            ap.error("--holdout must be comma-separated decimals, e.g. 0.5,0.2")
        if not holdouts or any(not 0 < h < 1 for h in holdouts):
            ap.error("--holdout shares must be strictly between 0 and 1")
        report_unsized(p, delta, kind, args.max_k, holdouts)
        return

    print(f"N = {n_total:,}   p = {p:.4%}   target = {kind} "
          f"(delta = {delta:.5f})")
    print(f"Power {POWER:.0%}, two-sided {ALPHA:.0%} family-wise, "
          f"Bonferroni across K comparisons\n")

    show_runtime = args.outcome_window is not None
    header = (f"{'K':>3}  {'arms':>5}  {'n/arm':>10}  {'MDE (pp)':>9}  "
              f"{'n req/arm':>10}  {'meets target':>12}")
    if show_runtime:
        header += f"  {'runtime':>12}"
    print(header)
    print("-" * (74 if show_runtime else 60))

    k_max = None
    rows = []
    for k in range(1, args.max_k + 1):
        n_arm = n_total // (k + 1)
        m = mde(n_arm, p, k)
        req = n_required(p, delta, k)
        ok = m <= delta
        if ok:
            k_max = k
        rt = (runtime_months(k, p, delta, n_total, args.outcome_window,
                             args.monthly_flow, ok) if show_runtime else None)
        rows.append((k, n_arm, m, req, ok, rt))
        line = (f"{k:>3}  {k + 1:>5}  {n_arm:>10,}  {m * 100:>9.3f}  "
                f"{req:>10,}  {'yes' if ok else 'no':>12}")
        if show_runtime:
            line += f"  {fmt_runtime(rt):>12}"
        print(line)

    if show_runtime:
        if args.monthly_flow is None:
            print("\n  Runtime is the outcome window: the audience is a stock, "
                  "randomized in one")
            print("  event, so every arm count reads out on the same date. "
                  "This is the runtime of")
            print("  the design as sized -- a design that misses the target "
                  "still reads out on")
            print("  schedule, it just detects less. A fixed audience does not "
                  "grow, so missing the")
            print("  target is permanent; that is what 'meets target' says. "
                  "Pass --monthly-flow if")
            print("  the population accrues instead.")
        else:
            print(f"\n  Runtime is enrollment at {args.monthly_flow:,}/month "
                  f"until the target is reachable,")
            print(f"  plus the {args.outcome_window}-day outcome window. "
                  "Excludes settlement lag and")
            print("  the readout itself; a contribution-profit guardrail reads "
                  "later again.")
            print("\n  The two right-hand columns answer different questions. "
                  "'meets target' is")
            print("  judged against the N supplied; 'runtime' is how long the "
                  "flow takes to get")
            print("  there. A row reading 'no' at 7.4 months means the target "
                  "is reachable by")
            print("  enrolling longer, not that the design fails -- which is "
                  "the trade-off to put")
            print("  in 0.5. Quote the runtime for the recommended K, not for "
                  "every row.")

    print()
    if k_max is None:
        k1_n = n_total // 2
        print("RESULT: no variant count meets the target.")
        print(f"  Even 1 treatment vs control is underpowered: "
              f"MDE = {mde(k1_n, p, 1) * 100:.3f}pp at "
              f"{k1_n:,} per arm, target {delta * 100:.2f}pp.")
        print(f"  Audience needed for K=1: "
              f"{2 * n_required(p, delta, 1):,} "
              f"(have {n_total:,}).")
        print("  Options: increase the audience, accept a larger detectable "
              "change, or reconsider the test.")
        print("  Record this in 0.4 as 'No' and flag it in 0.8 "
              "'Central projection clears MDE?' as No.")
    else:
        k, n_arm, m, _, _, rt = rows[k_max - 1]
        print(f"RESULT: maximum testable variants K_max = {k_max} "
              f"(plus 1 control).")
        print(f"  {k_max + 1} arms, {n_arm:,} accounts per arm.")
        print(f"  Detectable change at K={k_max}: {m * 100:.3f}pp "
              f"(target {delta * 100:.2f}pp).")
        print(f"  Headroom: {(delta - m) * 100:.3f}pp.")
        print()
        print("  Recommend the SMALLEST K that covers the distinct "
              "hypotheses worth testing, not K_max --")
        print("  fewer arms means a smaller detectable change. "
              "MDE at each feasible K is in the table above.")


if __name__ == "__main__":
    main()
