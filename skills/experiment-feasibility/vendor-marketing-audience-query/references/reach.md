# Opt-in, suppression and reachability — the funnel

The six layers, in order. **Each answers a different question and they must not be
merged.** Merging them is what produces an audience size nobody can defend, because when
someone asks "why did we lose 46,000 accounts" there is no answer.

| # | Layer | Question | Source |
|---|---|---|---|
| 1 | **universe** | *can* we mail this account at all? | `MRT_PUBLIC__DIM_PRODUCT_ACCOUNTS` — `STATUS_V2 = 'OPEN'`, booked, non-test |
| 2 | **risk** | *should* we mail it? | `MRT__DAILY_MARKETING_SUPPRESSION_FLAGS.IS_GLOBALLY_SUPPRESSED` |
| 3 | **consent** | are we *allowed* to mail it? | `ANALYTICS__PROFILES.IS_OPT_OUT` + `MRT_DO_NOT_CONTACT__CHANNEL_COMPILATION` |
| 4 | **deliverability** | will the message *arrive*? | **per channel** — see below |
| 5 | **attention** | will anyone *read* it? | **per channel** — see below |
| 6 | **value** | is it *worth* mailing? | **CP (northstar)**, spend, credit line, bureau |

## Layers 4 and 5 are evaluated per channel — run two funnels

Email and app are different channels with different gates, different denominators and
almost disjoint failure modes. `02_funnel.sql` emits a separate waterfall for each and
then crosses them.

| | **EMAIL** | **APP** |
|---|---|---|
| deliverability | valid address, no hard bounce | **push:** live token (observed send in 180d, not invalidated by a later uninstall)<br>**in-app:** opened the app recently |
| attention | HUMAN open or click | push open / app session |
| rate denominator | **Delivery** events | **Send** events — push has *no* Delivery event |
| click signal | yes | **none for push**; in-app "Click" counts dismiss taps |
| suppressed by `dnc_email` | yes | **no — consent is independent per channel** |

**Collapsing them into one "reachable" number hides the single most actionable fact this
analysis produces: which channel can still reach the people who matter.** An account dead
on email and live on push is not unreachable — it is mis-routed.

> ### Channel consent is independent
>
> **An email opt-out suppresses email only. It does not suppress push or in-app.** The two
> are independent permissions, not a hierarchy. Only two signals cross every channel:
> `is_opt_out` (the global marketing opt-out) and `dnc_cease_desist` (a legal directive,
> verified independent of the email channel — 1,332 of its 1,420 rows carry no email
> block at all).
>
> **`dnc_braze` is an EMAIL signal, not a platform one.** `BRAZE` is binary and a strict
> subset of `EMAIL_GENERAL`: of 121,915 rows with `BRAZE > 0`, zero lack `EMAIL_GENERAL`
> and zero co-occur with an SMS block. It tags the email suppression's sync path. Gating
> push on it makes the email opt-out suppress push by the back door.
>
> Measured cost of that mistake on HEBCM: **8,249 accounts** wrongly excluded from app
> campaigns (5,812 push-capable, 7,123 in-app reachable), and the app-only pool
> under-reported **3.5x** — 3,347 against the true 11,596. So an email-opt-out population
> of 11,158 is **74% still reachable in-app**.

---

## Carry gates as flags, never pre-filter

Non-negotiable, and the reason `01_audience_base.sql` is built the way it is. The funnel
report needs the suppressed rows **present** in order to attribute each drop to a reason.
Filter them out at build time and the waterfall is gone and cannot be recovered without a
rebuild.

### The anti-join construction, and why hand-negating is a trap

When you do need a hard exclusion, build it as `(all accounts) MINUS (suppression list)`
rather than by negating the rule chain.

`NOT (x = 'A' AND y = 'B')` evaluates to **NULL** whenever `x` or `y` is NULL, and a NULL
predicate drops the row. So accounts with a NULL status reason **silently vanish from the
marketable list instead of being kept**. An anti-join keeps them. See
`sql/ta_active_marketable.sql`, which documents this against live counts.

---

## Layer 2 — risk

Canonical source and the verified `HAS_BAD_PAYMENT_LAST_6M` defect: see
[`tables.md` §2](tables.md). Portfolio suppression rate is **10.15%**; on HEBCM it is
13.6% of the open book.

**Risk runs before consent on purpose.** We would not mail a delinquent account even if
they consented, so putting consent first attributes drops to the wrong gate.

---

## Layer 3 — consent

```sql
-- platform-wide: the only two signals that cross every channel
consented_platform = not is_opt_out and not dnc_cease_desist

-- per channel, each independent of the others
consented_email    = consented_platform and not dnc_email and not dnc_braze
consented_sms      = consented_platform and not dnc_sms
consented_app      = consented_platform          -- no app-specific opt-out column exists
```

- **cease-and-desist** and the **global marketing opt-out** are absolute — they are not
  channel preferences.
- **`dnc_braze` belongs to EMAIL**, not the platform. See the box above.
- Because there is no app-specific opt-out column, **app consent *is* platform consent** —
  so `consented_any_channel` is identical to `consented_platform` by construction.
- `_COLLECTIONS` columns govern servicing. **A collections block is not a marketing
  block.** Use `EMAIL_GENERAL` / `SMS_GENERAL` for marketing.
- `MRT_DO_NOT_CONTACT__CHANNEL_COMPILATION` **must** be pre-aggregated with `BOOLOR_AGG` —
  it is unique on neither consumer nor credit line. See [`tables.md` §3](tables.md).

On HEBCM, `DNC_EMAIL` (11,158) and `DNC_BRAZE` are near-identical populations — which is
the clue that `BRAZE` is an email-channel tag — while explicit `IS_OPT_OUT` is tiny (87),
overlapping `DNC_EMAIL` on only 23 accounts. Two consequences:

- Do not treat `IS_OPT_OUT` as the opt-out signal on its own — it understates email
  consent loss by two orders of magnitude.
- Do not treat `DNC_EMAIL` as a global opt-out either — 74% of that population is still
  reachable in-app.

---

## Layer 4 — deliverability

Independent of consent, and genuinely separate: a hard bounce is a **permanent address
failure**, so the account is undeliverable whatever the customer consented to.

```sql
deliverable_email = has_email_address and hard_bounces_life = 0
```

HEBCM: 4,920 hard-bounced (2.09%) against just 10 accounts with no email address at all.

---

## Layer 5 — attention

```
engagement_state   ACTIVE | COOLING | LAPSED | NEVER_ENGAGED
                   active <=30d | cooling 31-90d | lapsed 91d+   (threshold per brand)
```

Computed **once per channel**, same thresholds:

- `engagement_state_email` — "engaged" means a **human open or a click**, never a raw
  open. See [`engagement.md`](engagement.md).
- `engagement_state_app` — push opens and app sessions. No machine-open problem (a push
  Open requires the app to process a real tap) but also **no click event**, so Open is all
  there is.
- `engagement_state` unqualified is kept as an alias for the **email** state, because that
  is what it has always meant in this work and repointing it would silently change every
  historical comparison. Prefer the explicit columns in new analysis.

**Attention is deliberately NOT part of eligibility.** It is a *prioritisation* axis. Fold
it into `marketable` and you hide how much of the book you just stopped mailing — on HEBCM
that is the difference between 189,223 mailable and 87,263 mailable-and-engaged, a 54%
reduction that belongs in front of a stakeholder, not buried in a predicate.

---

## `reachability_state` — the axis that matters

```
reachability_state  REACHABLE_MULTI | EMAIL_ONLY | PUSH_CAPABLE | SMS_CONSENTED | UNREACHABLE
```

> **`reachability` is consent ∧ deliverable ∧ human-engagement recency. It is NOT the
> subscription flag. This distinction is the whole point of the axis.**

Someone who has never opted out, whose address works, and who has not looked at an email
in a year is **consented but not reachable**. Mailing them costs sending reputation and
buys nothing. The subscription flag cannot tell you that; this axis can.

**`PUSH_CAPABLE` is the cell that matters most and the easiest to lose.** An account
unreachable on email but holding a live push token *is* reachable — just not by the
channel the team reaches for by default. An implementation that never emits this value
(easy to write by accident when the logic is email-first) reports those accounts as
`UNREACHABLE` and sends them to a sunset audience that should not include them.

### Sentinels, not nulls

For any suppression or reachability attribute shipped to Braze, emit an explicit
`'NONE'` / `'UNKNOWN'` / `'UNREACHABLE'` rather than null. The attribute store has
`where field_value is not null`, so **nulls are dropped, not synced as null** — an
attribute that transitions from a value to null **retains the stale value in Braze
forever**. A stale `reachability` means mailing someone you meant to stop mailing.

### Separate axes that are easy to conflate

`engagement_state` (attention) and `lifecycle_state` (product behaviour) are **different
axes and both exist**. A `HABITUATED` user can be `LAPSED` on email. Engagement is about
*reachability of attention*; lifecycle is about *product behaviour*.

```
lifecycle_state   PRE_ACTIVATION | ACTIVATED_NO_SPEND | FORMING | HABITUATED |
                  DE_HABITUATING | DORMANT_1M | DORMANT_2M | DORMANT_3M |
                  DORMANT_3M_PLUS | CREDIT_CONSTRAINED | AT_RISK_UNCLASSIFIED
activation_status NEVER_ACTIVATED | ACTIVATED_NO_SPEND | ACTIVATED_SPENDING
tenure_band       T_0_30D | T_31_90D | T_91_180D | T_181_365D | T_365D_PLUS
off_merchant_status NO_OFF_MERCHANT | OCCASIONAL | HABITUAL_OFF_MERCHANT
ltv_tier          Q1 | Q2 | Q3 | Q4 | UNSCORED
persuadability_state PERSUADABLE | SURE_THING | LOST_CAUSE | SLEEPING_DOG | UNSCORED
```

`persuadability` bucket boundaries are **policy**. Store the continuous CATE and its
standard error alongside the bucket — the bucket is a convenience, not the truth.

---

## Report four sizes, always

The most common sizing error in this work is quoting one number. An audience has four and
they are four different things:

| Size | Meaning |
|---|---|
| **raw** | descriptive membership — the behavioural definition only |
| **post-risk** | after the credit/fraud gate |
| **mailable_email** | after risk **and** email consent **and** email deliverability |
| **mailable_app** | after risk **and** platform consent **and** push-or-in-app deliverability |

Report the two channel sizes **side by side**, not summed. Several standard audiences —
never-activated, activated-no-spend, forming-no-wallet — have an **in-app call to action**,
so their email size is the wrong number to plan against. `02_funnel.sql` Output 5 also
emits `mailable_both` and `mailable_neither` so the routing is explicit.

Historical Braze delivery and open events are **engagement evidence, not permission to
contact.** Never use "they opened an email once" as an eligibility signal.

---

## Marginal vs attributed — show both

The gates **overlap heavily**; an account can be delinquent *and* opted out *and*
hard-bounced. So there are two honest views:

- **Marginal** (sequential waterfall): "of what survived the previous gate, how many does
  this one remove?" The steps **sum** to the total loss. Show this to a stakeholder,
  because it is the only view that adds up.
- **Attributed** (per-reason incidence over the whole book): reasons overlap so these
  **do not sum**. Use this to decide which gate is worth attacking, because marginal order
  unfairly flatters whichever gate runs last.

Reporting only the marginal view hides the real size of a reason; reporting only the
attributed view invites someone to add the columns up. `02_funnel.sql` emits both.

### Worked example — HEBCM, 2026-10-21

**Email funnel** (CP = trailing 6 closed months, anchored 2026-09):

| Step | Accounts | Removed | % of book | CP | % of CP |
|---|---|---|---|---|---|
| open book | 235,675 | — | 100.0% | $16.45M | 100.0% |
| less risk-suppressed | 203,555 | 32,120 | 86.4% | $11.27M | 68.5% |
| less no email consent | 193,309 | 10,246 | 82.0% | $11.11M | 67.5% |
| less undeliverable | 189,438 | 3,871 | 80.4% | $10.97M | 66.7% |
| **= marketable on email** | **189,438** | | **80.4%** | **$10.97M** | **66.7%** |
| of which engaged ≤90d | 86,851 | 102,587 | 36.9% | $5.33M | 32.4% |
| of which engaged ≤30d | 69,568 | 17,283 | 29.5% | $4.09M | 24.9% |

**App funnel**, same book:

| Step | Accounts | % of book | CP | % of CP |
|---|---|---|---|---|
| less no app activity in 12m | 167,241 | 71.0% | $10.73M | 65.3% |
| **= marketable on push** (live token) | **130,053** | **55.2%** | **$8.61M** | **52.3%** |
| **= marketable in-app** (session ≤90d) | **161,490** | **68.5%** | **$10.51M** | **63.9%** |
| push, of which engaged ≤90d | 115,248 | 48.9% | $8.20M | 49.9% |

Three things to take from this shape:

1. **Attention is the dominant loss on email** — it removes 102,587 accounts against
   46,220 for every eligibility gate combined, better than 2:1. That is why attention is a
   prioritisation axis rather than a gate.
2. **The app reaches more engaged accounts than email does.** 115,248 push-engaged against
   86,851 email-engaged, on the same book. The default channel is not the best channel
   here.
3. **The recoverable pool is `LAPSED` on email × `ACTIVE` on app**: 47,365 accounts, 24.6%
   of the mailable book, **$3.43M of CP (30.9%)**, and the **highest median 90-day spend
   of any cell ($1,048)**, with 73.2% push-capable. The email programme has written these
   people off; the app can still reach them. This cell is invisible in any single-channel
   view, which is the whole argument for running two funnels.

### Two artifacts to not misread

**CP by channel reach is contaminated by gate order.** Every `marketable_*` flag requires
`not risk_suppressed`, so the `neither` cell absorbs the whole risk-suppressed population
— disproportionately delinquent revolvers who generate interest revenue. On HEBCM
`neither` is **74.9% risk-suppressed**, and holding risk constant its CP collapses from
**$5.34M to $0.17M** and its median CP from **+$13.92 to −$5.25**. Always read
`pct_risk_suppressed` beside a CP-by-reachability number, and never quote the raw CP of
`neither` as a recoverable opportunity — we are not allowed to mail most of it.

**Most of the book is CP-negative.** 142,415 mailable accounts (60%) have 6-month CP ≤ 0,
totalling **−$7.79M**; the mean `cp_6mo` is +$70.62 while the **median is negative**. An
audience can be large, engaged, high-spend and value-destroying at once. Report the sign
distribution, not just a mean.

---

## Holdout — exclude before you split, not after

If the audience is going into a measured campaign, it must respect the **global holdout**.

- **One global holdout set**, allocated proportionally inside every
  (brand × `engagement_state`) stratum. Unrepresentativeness comes from *unstratified
  sampling*, not from the holdout being global.
- **Rate: 10%** → portfolio MDE 0.231pp (0.74% relative) on on-merchant spend; 16 of 56
  strata individually powered for 2pp; 88% population coverage. The knee of the
  coverage/cost curve — 20% doubles the cost for 4 more points of coverage.
- **Two floors, doing different jobs — do not conflate them.** 500 is the *assignment*
  floor (below it, allocation balance cannot be verified, so the cell is not a valid
  randomisation unit). 2,100 is the *readout* floor (below it the cell cannot detect 2pp —
  a 500-account holdout detects only 4.10pp — so it is assigned and measured but
  contributes to the **portfolio estimate only**, with no published cell-level number).
  500 makes the randomisation checkable; 2,100 makes the readout honest.
- **Opt-outs are excluded BEFORE the split.** Splitting first and filtering second leaves
  the arms unequal in both size *and* composition.
- Assignment is at **user** grain then fanned out to every product account the user owns —
  a user held out on one card but mailed on another has no valid counterfactual. Analysis
  is at `product_account_uuid` grain with **standard errors clustered on `user_id`**.
- Deterministic: hash + persisted per-stratum threshold. **No `random()`, no
  `current_timestamp()`** in assignment logic. Re-rolling requires changing
  `holdout_salt` — a deliberate, dated, announced act, never mid-quarter.

Spec: `/Users/neil/work/braze_v2_retl/05_global_holdout.md`,
`07_holdout_sizing.md`, `sql/braze_holdout_assignment.sql`.

---

## Shipping to Braze — the four things that silently eat data

Ranked by how often they bite. All four are QA gates in
`/Users/neil/work/braze_v2_retl/04_qa_process.md`.

1. **The allowlist.** `braze__attribute_store.sql` ends with
   `and field_name in ({{ allowed_attributes }})`. An attribute not in that Jinja list is
   computed by the feeder, written nowhere, and **raises no error**. Most common cause of a
   missing attribute.
2. **Change detection.** The incremental branch keeps only rows where
   `existing.field_value is distinct from c.field_value`. So a backfill-shaped change
   (recomputing a field to the same value) produces zero rows and no CDI push — and
   `updated_at` is a **change** timestamp, not a computed one. **Never use `updated_at` as
   an as-of date.**
3. **`where field_value is not null`** drops nulls rather than syncing them. Emit
   sentinels. (See above — this is the stale-suppression failure mode.)
4. **The event-store `merchant_key` join** is an **inner** join via
   `dim_product_accounts → dim_products`. Accounts without a valid product are dropped
   from events entirely.

Also: **full refresh is disabled on purpose** on both stores. A full refresh rewrites every
`updated_at` to now, making CDI re-push the entire profile base — a multi-million-row write
and a real cost and rate-limit event. A genuine rebuild is a coordinated operation with
Marketing Ops, not a `--full-refresh` flag.

**Point-in-time:** Braze's attribute store carries **current state only**. It can answer
"who is dormant today", never "who was dormant on 12 August". Retrospective analysis reads
Snowflake, never Braze.
