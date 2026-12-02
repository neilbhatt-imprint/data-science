# Phase 0 — Ideation, Feasibility & Opportunity Sizing

**Template:** [Phase 0 — Ideation, Feasibility & Opportunity Sizing](https://app.notion.com/p/406f9f8a63da8088bcabdf0b7fa3f3cf) (page `406f9f8a-63da-8088-bcab-df0b7fa3f3cf`)
**Owner:** GM + DS · **Gate:** Go / No-Go before committing resources to a full Strategic Brief
**RACI:** DS is Responsible, GM is Accountable.

Phase 0 answers three questions before anyone invests in a brief: is the audience large enough, is the effect plausibly detectable, is the expected payoff worth the cost.

**Section numbering follows the template as of 2026-11-05:** 0.1 Problem Statement · 0.2 Hypothesis + KPI selection · 0.3 Audience Sizing · 0.4 Organic Base Rate & In-Product Funnel · 0.5 Testable Variants and MDE · 0.6 Value of the Target Action / Expected ROI · 0.7 Feasibility Assessment · 0.8 Go / No-Go · Appendix A · Appendix B · Appendix C. Read the live template before filling; if a heading disagrees with this file, the template wins and this file is the bug. **Appendices B and C are not in the template** — the skill appends both (see "Assemble the document tail").

## The constraint that shapes this phase

The template is explicit and repeated:

> 0.3 — "Size the eligible population using actual data, not estimates."
> 0.4 — "Use historical cohorts, not assumptions."
> 0.6 — "Compute expected ROI given above noted base rates" — the measured base rates from 0.4, not assumed ones.

So **0.3, 0.4 and 0.6 are query work, not drafting work.** Filling them from priors produces exactly the output the template bans, and corrupts the gate: the DS reviewer stops reviewing and starts rewriting, which is slower than if the agent had written nothing.

Query the warehouse or leave the table empty. There is no acceptable third option. See [kpi-selection.md](kpi-selection.md) for which source answers what — in particular, base rates do **not** come from the Statsig event tables.

### Degraded path

If Snowflake is unavailable, or a Primary KPI has no confirmed mart mapping, fill 0.1, 0.2 including the KPI selection, and the non-data rows of 0.7. In each unfillable section leave the table empty and insert one line directly above it:

> *Requires DS query — not filled by this run. [Warehouse access unavailable | No mart mapping for this KPI] as of [timestamp].*

Then create the ticket as normal and say plainly, in the ticket description and the session report, that Phase 0 is scaffolded but unsized — so the DS review is a fill-in rather than a review.

## Fill order

The template's numbering now matches the dependency chain, so fill order is document order:

1. 0.1 Problem Statement, 0.2 Hypothesis — including **KPI selection**, which feeds 0.4's funnel definitions and 0.5's first planning row
2. 0.3 Audience Sizing → gives `N`. **Omitted entirely for acquisition and activation campaigns**, which have no existing population to size — see 0.3 below
3. 0.4 Organic Base Rate → gives `p`
4. 0.5 Testable Variants and MDE → needs `p`, and `N` where one exists. **With no `N`, 0.5 inverts: it solves for the required treatment and holdout sizes instead of a detectable effect.** `p` alone is enough for that
5. 0.6 Value of the Target Action / Expected ROI
6. 0.7 Feasibility Assessment → follows from the above
7. 0.8 Go / No-Go → **leave untouched**

Appendix A still cross-references the base rate as "0.5" in the live template, which is the pre-renumber location. `p` comes from **0.4**. Do not propagate the stale reference into a doc.

## Order of operations

Create the durable artifacts before the long query work, so a crash leaves a findable half-built experiment rather than an orphaned draft.

### 1. Create the doc as a database row

Every Phase 0 doc is a **row in the destination database** (`collection://c072c4ad-d25d-4266-8cc7-8405bc2903da`), never a loose page. Three steps:

1. **Create the row** with `notion-create-pages`, `parent.data_source_id: "collection://c072c4ad-d25d-4266-8cc7-8405bc2903da"`. Set `Name` to `[Partner] — [Intervention]` and `Go / No-go decision` to `Pending`. Leave `Primary KPI` for now — it is filled once the KPI is chosen. Leave `Doc link` and `Product category` empty; see [config.md](config.md) for why `Product category` cannot be set.
2. **Apply the body template** with `notion-update-page`, `command: "apply_template"`, `template_id: "406f9f8a-63da-8088-bcab-df0b7fa3f3cf"`. Do not pass `content` as well.
3. **Poll until ready.** Template application is asynchronous, and a `succeeded` async status does *not* mean the content has landed. Fetch the page and retry until the `Appendix A — MDE & Variant Sizing` heading is present. Write nothing before that — editing a half-populated page is how sections get duplicated.

Then reposition the gate section (next step). Do not use `notion-duplicate-page`; it produces a loose page outside the database.

### 2. Assemble the document tail

The template places `0.8 Go / No-Go Decision` above Appendix A, so the applied body ends on a DS reference toggle rather than on the gate. The gate belongs last, and the appendices sit above it. The intended tail order is:

```
0.7 Feasibility Assessment
Appendix A — MDE & Variant Sizing   (toggle, as applied)
Appendix B — Data Lineage           (toggle, appended — not in the template)
Appendix C — Definitions            (toggle, appended — not in the template)
Go / No-Go Decision                 (moved here, unfilled)
```

Four operations, in this order:

1. `update_content` replacing the `## 0.8 Go / No-Go Decision` heading and its 🚦 callout with an empty string, removing it from mid-document.
2. `insert_content` with `position: {"type": "end"}`, appending the `Appendix B — Data Lineage` scaffold (see below).
3. `insert_content` with `position: {"type": "end"}`, appending the `Appendix C — Definitions` scaffold (see below).
4. `insert_content` with `position: {"type": "end"}`, re-appending the gate section below Appendix C — exactly as the template defines it, placeholders intact: a `## Go / No-Go Decision` heading preceded by `---`, then a `gray_bg` callout with the 🚦 icon holding the three placeholder lines for **Decision**, **Approved by**, and **Conditions (if any)**.

Order matters: appending the gate before the appendices leaves the gate mid-document again, which is the thing step 1 exists to fix.

Check before acting: if the gate heading is already absent mid-document and present at the end, a prior run did this — skip the steps already done. Never run a gate insert without the removal, or the doc ends up with two gate sections and a reader cannot tell which is real. Both appendices are appended empty at this stage: B fills as each query runs, C fills as each section is written.

### 3. Create the Linear project and the single ticket

One project, one milestone, one issue — the spec is under "The ticket" at the end of this file.

### 4. Write the state block

The standalone Phase 0 template has no pointer callout of its own. Insert one at the top of the duplicated page, above `0.1`:

```
**Linear Project:** <url>
**Current Phase:** 0
**Loop last run:** <ISO 8601 timestamp + timezone>
```

Do this before the query work so the artifacts are discoverable if querying fails.

## What goes in a section, and what goes in Appendix C

**A section is a claim and its tables. Nothing else.** This is the rule most often broken, and it is broken by writing well — the prose that explains how a number was built reads as rigour, so it survives editing. It still has to go, because a GM reading for a go/no-go decision does not need it and cannot skip it.

Every section is:

1. **One lead sentence carrying the answer**, with the number in it.
2. **The table or tables.**
3. **A gap, in one line, with an owner.** Nothing else — in particular, **no callouts.**

Everything else moves. There are two destinations and they are not interchangeable:

| Kind of statement | Goes to |
|---|---|
| How a figure was produced — the query, the method, the deviation, the donor choice, the run timestamp | **Appendix B — Data Lineage** |
| What a figure *is* — the population, the predicate, the grain, the anchor, the window, the scope, a reconciliation between two cuts of the same thing | **Appendix C — Definitions** |

**The test for Appendix C: does the sentence tell the reader what was counted rather than what was found?** If so it is a definition, however interesting it is.

Four worked examples, all of them prose that was published in the body and had to be moved:

- *"One cohort, one window, one anchor, account grain throughout: converted CBH accounts, suppression-passed and email-reachable, with no settled purchase as of the 2026-07-01 anchor (n = 206,910), measured over the following 90 days with no campaign running."* — this is the definition of `p`. Appendix C.
- *"The stated predicate resolves to never-transacted, and this is now confirmed rather than assumed. Every one of the 388,523 converted CBH accounts converted on exactly 2025-10-10."* — this is what the audience predicate means. Appendix C.
- *"The filters cost 0.047pp, which is the price of keeping `N` and `p` on one definition."* — this reconciles two cuts of one measurement. Appendix C.
- *"Marketing figures are at account grain, not message grain, and are measured across both Braze feeds because CBH is partly migrated. Shown on the unfiltered anchored cohort so the marketing and product stages share a denominator."* — this is the grain and denominator of the table. Appendix C.

In each case the body keeps the number and the table, and loses the explanation.

**Do not leave a pointer.** No "see Appendix C for the cohort definition" — the appendix is a reference a reviewer opens when they want it, not a destination the body sends them to. A sentence whose only job is to route the reader is still a sentence against the budget.

**A third class is deleted rather than moved: the sentence that tells another section how to use this one.** *"That tranche figure, not the \$100 cap, is what sets expected reward cost in 0.6"* explains the document to itself. 0.6 already names its own inputs and their source, so the sentence is duplication wearing the clothes of a hand-off. Measure the figure, publish it, and let the section that consumes it say where it came from. The same applies backwards — 0.6 does not need to re-derive why 0.4's number is the right one.

**Provenance goes in a table column, never a body callout.** "This figure is borrowed", "months 12–60 are donor shape", "the cohort is self-selected so it is an upper bound" — these are all statements about what a number is, so they are Appendix C entries. But a reader of the body still must not mistake a projection for a measurement, and the way to carry that without prose is a **`Basis` column** on the table itself:

| Horizon | LTV per activated account | Basis |
|---|---|---|
| 1-year | +\$63.89 | **Measured.** FTCH cohort, n=3,200, to M12 |
| 3-year | ~\$183 | Donor slope extrapolated beyond any observed cohort |

The column does the work a callout was doing, at a fraction of the length, and it sits beside the number instead of above the table. **If a figure's provenance matters, give the table a `Basis` column rather than a sentence.**

**Only three things stay in the body as prose.**

1. **A gap, in one line, with an owner.** "Push reachability not available. Braze Ops to supply."
2. **A measured finding that bounds the decision**, stated as the measurement and nothing more. "40.8% of activators never open an email" is a fact that limits what the experiment can achieve; "and that is the ceiling on what messaging can do" is the conclusion drawn from it and does not belong in the body. If the bound matters to the gate, put the figure in the 0.7 row it affects.
3. **A status word in 0.7.** That section is assessments, not prose.

The distinction between 2 and an Appendix C entry is whether the sentence reports a *measurement* or describes a *figure's construction*. "The stages do not nest" describes construction. "Half of activators are unreachable by the mechanism we are testing" is a finding.

**Draw no conclusions. Every sentence in the body states a measured quantity.** A sentence that characterises a number rather than stating it is a conclusion, even when it carries no word you would flag as opinion. The tone rule, the worked before/after table, and the strike test are in [writing-style.md](writing-style.md) under "Tone — state measurements, draw no conclusions". **[CBH — Off-Merchant Spend Bonus](https://app.notion.com/p/407f9f8a63da815a8287c5cc4adb807c) is the reference document for tone and quality** — read it before drafting.

**The gate is where conclusions go, and a human writes it.** A Phase 0 doc that concludes has pre-empted the decision it exists to inform.

## Filling the sections

### 0.1 Problem Statement & Motivation

The problem and the partner or strategic context that makes it timely. If the user gave no "why now", add a empty block for additional context to be added by GM/DS.

### 0.2 Hypothesis

Fill the template's frame exactly, keeping its structure:

> If `intervention / product change`, then we expect to see `target behaviour`, as measured by a `decrease / increase` in `primary metric`. With supporting evidence measured by a `decrease / increase` in `secondary metrics`.

One primary metric, not a list. It must be the Primary KPI selected from the library.

**KPI selection is the table in this section**, not a later one: Primary, two Secondary, two Guardrail, each with a definition and an `In Statsig?` answer. See [kpi-selection.md](kpi-selection.md). The Primary chosen here is also the value written to the database row's `Primary KPI` property, verbatim.

### 0.3 Audience Sizing

#### Acquisition campaigns have no audience to size — do not fill this section

**If the archetype is acquisition, 0.3 does not apply. Say so in one line and move on.** The funnel below sizes an existing, already-booked population out of the warehouse. An acquisition campaign targets people who are not cardholders yet, so there is no warehouse row to count, no suppression flag to read, and no Braze reachability to measure. Running the funnel anyway produces a number about the wrong population — current cardholders — and anchors `N` in 0.5 to a figure the test will never touch.

Write this instead, and nothing more:

> *Not applicable. This is an acquisition campaign, so the audience is a prospect file rather than a warehouse population. Planned volume and the conversion chain are in 0.4.*

**What constrains an acquisition test lives in 0.4, not here.** The chain is prospect volume → application → approval → acceptance → booked, and only the first number comes from outside the warehouse:

| Step | Source |
|---|---|
| Prospect / mail volume | The channel plan or the prospect file. **Not measurable in the warehouse** — ask for it and name the owner |
| Applications submitted | `MRT_PUBLIC__DIM_APPLICATIONS`, scoped to the program |
| Credit decision | `DV_IS_CREDIT_APPROVED`. This is the credit-only gate **before** KYC and IDV, so it is not the approval rate — on BOOK it reads 25.1% of submitted against a net 14.45% booked |
| Offer extended | `APPLICATION_PREAPPROVED_AT_EST is not null`. The gap between this and the credit decision is the KYC / IDV gate — 30,217 applications on BOOK |
| **Acceptance rate** | **Measurable.** `APPLICATION_STATUS = 'APPROVED'` over ever-preapproved, with `EXPIRED` as the non-acceptors. `roi_inputs.sql` Block F.2 gives it quarterly |
| Booked accounts | `MRT_PUBLIC__DIM_PRODUCT_ACCOUNTS`, `BOOK_DATE_EST` in the window. **Equal to accepted** — verified 75,292 of 75,292 on BOOK |

#### The acceptance rate is measurable, and the column naming hides it

**`APPLICATION_STATUS = 'APPROVED'` is the post-acceptance state, not the credit decision.** An applicant reaches it only after accepting the offer, which is why `EXT_OFFER_ACCEPTED_AT_EST` and `APPLICATION_SSA_DISCLOSURE_ACCEPTED_AT_ET` are both ~100% of approved and why approved and booked match one-for-one. Dividing either by approved returns 100% and measures nothing. A doc that reports "acceptance is unmeasurable, take Finance's figure" has hit this trap.

**The acceptance step is `PREAPPROVED → APPROVED`.** The offer is extended at preapproval. Acceptors move to `APPROVED`; non-acceptors move to `EXPIRED` and keep their `APPLICATION_PREAPPROVED_AT_EST`. So:

> acceptance = `APPROVED` ÷ (`APPROVED` + `EXPIRED`), among applications that were ever preapproved

**Measure the partner — it is not a portfolio constant.** L4Q to 2026-09: BB 94.6%, KROG 92.1%, CBH 89.8%, EB 88.9%, HEBCM 86.9%, SHEL 85.8%, BOOK 83.6%, HICV 83.0%, RAK 82.2%, WGR 79.5%, TA 77.3%, FTCH 75.9%.

Three rules:

1. **Report all four steps, not one blended rate.** A single "approval rate" built on `APPLICATION_APPROVED_AT_EST` is the product of credit decision × offer × acceptance. On BOOK that product is 14.45%, which looks like one measurement and is three.
2. **Date the acceptance cohort on preapproval**, not on submission or approval — it is the only anchor that puts numerator and denominator in the same quarter.
3. **Drop the current quarter.** An offer needs time to lapse, so the newest cohort reads high. On BOOK, 2026-Q4 showed 91.50% with 1,062 offers still open against a stable 83–84% before it. A non-zero `still_open` count means the quarter is incomplete.

A lapsed offer is not a permanently lost customer: 6.9% of BOOK's lapsed-offer consumers booked later on a different application. Do not read acceptance as a retention figure.

**`N` for 0.5 is the randomization unit's volume, which for acquisition is prospects, not accounts.** An acquisition test randomizes who receives which creative, so the sample is the mail file. If the primary KPI sits downstream of approval, the effective sample shrinks by the approval and acceptance rates before the outcome is observable — size on the downstream count, not the mail count, or the design is overstated by roughly 2x.

Everything below this point applies to interventions on an existing booked population.

**Delegate this section to the vendored `marketing-audience-query`.** Do not hand-roll it. That skill already owns the six-layer funnel (universe → risk → consent → deliverability → attention → value) for this exact portfolio, and its non-negotiables exist because each one has produced a wrong answer before. It lives at `vendor-marketing-audience-query/` in this skill; `sql/01_audience_base.sql` and `sql/02_funnel.sql` are the starting point.

**`scripts/audience_sizing.sql` is the ready-to-run version for Phase 0.** It produces the five template rows as a cumulative funnel with share-of-prior-step, and differs from the vendored SQL in three ways that matter here: it is a read-only CTE chain rather than a sandbox table, it takes risk suppression from `MRT__DAILY_MARKETING_SUPPRESSION_FLAGS`, and its email-reach leg unions **both** Braze feeds. Three `>>> EDIT` blocks: brand, behavioural predicate, target definition. Tested end to end 2026-11-05.

**Email reach needs both Braze feeds.** The two are disjoint and both live. See [braze-sources.md](braze-sources.md) — on HEBCM, v1 alone reports 202,604 reachable against 218,015 for the union. Three traps live there: the `_EST` / `_ET` suffix difference, v1 keying on `CONSUMER_UUID` while v2 keys on `PRODUCT_ACCOUNT_UUID`, and `EVENT_TYPE` being fully qualified (`users.messages.email.Delivery`) so a bare `'Delivery'` comparison returns zero rows without erroring.

**Push and in-app reach come from Braze v1 only** — v2 has no `push_notification_event`, `in_app_message_event` or `sms_event` table. Any push figure is therefore incomplete by whatever share has already migrated. State that in `Notes` rather than presenting it as a full count.

Before writing any SQL, pin down its four inputs: **brand**, **behavioural definition**, **channel**, and **purpose**. Purpose here is always *sizing a test*, which it notes needs base rates and holdout design.

Carry these of its rules into the template's five rows:

| Row | Rule inherited from `marketing-audience-query` |
|---|---|
| Total eligible universe | Grain is `PRODUCT_ACCOUNT_UUID` — which is Braze's `external_id` **in v2 only**; v1's is `CONSUMER_UUID`. Get the brand right — `MERCHANT_COMBNAME` vs `MERCHANT_SHORTNAME`; `KROG` spans 19 banners and the shortname ships half the audience |
| Risk suppression gates | Use `MRT__DAILY_MARKETING_SUPPRESSION_FLAGS` for risk suppression; never hand-roll the six-rule gate. |
|Partner suppresion gates | Check **partner-specific** suppression lists (Kroger, Shell, Acxiom, Postie) |
| Contactable (not opted out, not on DNC) | **Channel consent is independent.** An email opt-out suppresses email only. Only `is_opt_out` and `dnc_cease_desist` cross channels, and `dnc_braze` is an email signal — gating push on it hides app-reachable accounts |
| Channel-reachable last 90 days | **Size email and app separately — never one "reachable" number.** Push capability is inferred from an observed send, which under-counts; state that |
| **Recommended target** | This is `N` for 0.5 — and it is the *relevant channel's* number, not a sum |

Two reporting rules that change what goes in the doc:

- **Report five sizes, never summed:** raw / post-risk / post-partner / mailable-email / mailable-app. If the intervention is multi-channel, 0.5 gets one `N` per channel arm, not a combined figure.
- **Gates are flags, never pre-filters.** Build the base with every gate carried as a boolean so each drop can be attributed. Pre-filtering makes the funnel unauditable and is the most common way this section goes wrong.

Show the funnel **both marginally and attributed, once per channel**. `Share of Prior Step` is relative to the row above; put the actual predicate in `Notes`.

Cross-check against `CONSUMER_PRD.EXPERIMENT.EXPOSURES`: if comparable prior experiments on this surface reached arm sizes far below your recommended target, the sizing is optimistic. Say so in `Notes`.

Record every query under `Audience build SQL` in Appendix B — Data Lineage.

### 0.4 Organic Base Rate & In-Product Funnel

Measure the organic rate of the target action with **no campaign running**, from historical cohorts. This gives `p` for 0.5.

#### Publish one combined funnel — marketing brings the audience in, product is what they do next

**The template's two tables are one story and must be built as one.** Marketing reach is how the audience arrives; the product steps are the downstream actions and offer completion. Published separately they read as two unrelated measurements and no one can see where the population is actually lost.

**Four construction rules. The first two are where this goes wrong.**

1. **Account grain throughout, never message grain.** A marketing open rate is per *message delivered*; a product rate is per *account*. They cannot share a column. Convert the marketing stage to accounts: how many accounts received at least one message, opened at least one, clicked at least one. The two differ enormously because an account receives many messages over a window — on CBH, `PROMOTIONAL` opens at **8.0% of messages** but **12.4% of accounts** that were sent one.
2. **One cohort, one window, one anchor.** Define the cohort as of an anchor date, then measure both stages forward over the same window. Mixing a current audience with a historical base rate puts two populations in one table.
3. **Show share of eligible *and* share of prior step.** Share of prior exposes the step that loses the population; share of eligible keeps every row on the same denominator so the reader can add them up.
4. **Do not draw it as a single cascade unless it nests. Test whether it does.** Compute how many accounts taking the target action also opened and clicked. If most converters never engaged, the stages join at the audience rather than in sequence, and an arrow from click to purchase is a false claim.

On CBH the test changes the drawing: of **2,080** off-merchant purchasers, **1,020 opened (49.0%)** and **112 clicked (5.4%)** — so **51.0% never opened an email**. Email is not the mechanism for about half of organic activation. Publish the overlap row; a nested cascade would have implied purchase descends from click.

**These four rules constrain how the table is built. They do not go in the body.** Grain, feeds, denominator and nesting are what the figures count, so they are an Appendix C entry — see `The combined funnel`. The body gets the rate and the table.

The shape to publish:

| Stage | Step | Accounts | % of eligible | % of prior |
|---|---|---|---|---|
| — | Eligible at anchor | n | 100% | — |
| Marketing | Sent ≥1 message, comparable category | | | |
| Marketing | Opened ≥1, human | | | |
| Marketing | Clicked ≥1 | | | |
| Product | Took the target action | | | — not nested |
| Product | Reached the offer threshold | | | % of actors |
| Product | Reached the cap | | | % of actors |
| Overlap | Of those who acted, share that opened / clicked | | | |

**`p` for 0.5 is the target-action row as a share of eligible.** Read it off this table so the funnel and the MDE cannot drift apart.

**Verify the base rate against a second cut before trusting it.** A rate that looks implausibly small usually is. On CBH the published base rate was 0.0764% and the measured rate is **0.784%** — ten times higher — because the original query dated transactions on `UPDATED_AT_ET`. The skill warns about that column precisely because it understates spend by roughly an order of magnitude, and the resulting MDE was sized against a rate that did not exist. Sanity-check: an any-purchase rate of 8.06% alongside an off-merchant rate of 0.0764% implies off-merchant is 1% of purchase activity, which no co-brand program shows.

The template flags why the product steps matter: "Product bugs or UX friction discovered here are often the cheapest wins and should be flagged as pre-launch dependencies." If failed/errored is materially elevated, call it out in 0.7 under "Product / tech dependencies resolved?" and lead with it in the ticket. A broken funnel can make the whole experiment pointless, and that is a Phase 0 finding, not a Phase 3 surprise.

**Marketing-funnel metrics use `marketing-audience-query`'s definitions**, not a fresh derivation. See `vendor-marketing-audience-query/references/engagement.md` — and read [braze-sources.md](braze-sources.md) alongside it, because that file is written against Braze v1 only and every rate in it needs the second feed unioned in. The rules that change the numbers most:

- **Human opens only.** Do not use machine opens. 
- **Bot-click flags are entirely null** — every click figure is an **upper bound**. Say so in `Notes`.
- **Split the funnel by `msg_category` and benchmark against the comparable one, never the program blend.** Offers are opened *least* of any real category — 8.0% on CBH `PROMOTIONAL` against 33.3% for `TXN_STATEMENT` — because opens track obligation while clicks track intent. Using the blend overstates a spend offer's expected reach by roughly 2x. Exclude `TEST_INTERNAL` and the servicing families, report CTOR beside open rate, and take the unsubscribe guardrail from the matching category rather than the blend. The taxonomy is canonical and must not be reimplemented — see [braze-sources.md](braze-sources.md).
- **Push and email rates are not comparable.** Push has no `Delivery` event so it denominates on Send, and no click event at all. In-app "Click" counts dismiss taps — use impressions for reach, never an IAM CTR.
- **Never cross-tab a rate against `engagement_state` or `reachability_state`** — both are defined from open recency, so it is circular and returns 0.00% by construction.
- **Wilson intervals on every rate**; medians alongside means, since these distributions are heavily right-skewed.

Two caveats apply to **any** retrospective base-rate cohort and must be stated rather than assumed away: **survivorship bias** (account status is read as of today, not as of the anchor) and the **as-of date** of every attribute. Both are properties of the cohort, so they go in Appendix C under `Retrospective cohort caveats`.

**One exception stays in the body.** If the cohort window predates the partner's launch, `p` is borrowed from other partners — that is an assumption rather than a measurement, 0.5 inherits it, and it limits what the design can claim. A borrowed base rate is a caveat on the number, not a definition of it. Otherwise base rates are partner- and activation-type-specific.

**Build the base-rate query in Statsig metric-source shape** — unit/day grain, one column per metric, named exactly as the Statsig metric. [kpi-selection.md](kpi-selection.md) carries the contract and a template. Phase 0's `p` and the readout's metric source have to measure the same quantity, or the MDE in 0.5 was sized against something the experiment will never report.

Record SQL under `Base rate — <KPI name>` in Appendix B — Data Lineage.

### 0.5 Testable Variants and MDE

The planning target is **1 percentage point absolute** — a conversion rate moving 5% → 6%. It is *not* a 1% relative increase. The template calls this out explicitly because confusing the two changes the required sample by roughly twentyfold at a 5% base rate.

Run the calculator rather than doing normal quantiles by hand:

```bash
python3 scripts/mde.py --audience <N from 0.3> --base-rate <p from 0.4> \
    --outcome-window <days> [--monthly-flow <units/month>]
```

It implements Appendix A exactly: 80% power, two-sided 5% family-wise alpha, Bonferroni across K treatment-versus-control comparisons, equal allocation over K+1 arms. Fill the eight planning rows from its output.

#### The variant table carries a runtime column

**The variant table has five columns: variants, per arm, detectable change, meets target, and runtime.** A design that detects the right effect in eighteen months is not the same proposal as one that does it in five, and without the column the GM approves an arm count without seeing what it costs in calendar time.

**Runtime is enrollment plus the outcome window, and enrollment depends on whether the audience is a stock or a flow.** Pass `--outcome-window` always; pass `--monthly-flow` only when the population accrues. Getting this wrong is the trap:

| Audience | Enrollment | What the column shows |
|---|---|---|
| **Stock** — an existing population sitting in a file. Converted never-transacted, dormant, a rewards-rate change | One randomization event, so zero | The outcome window. **Identical for every arm count** — fill it on every row anyway, and add one line saying why it does not vary |
| **Flow** — units arrive during the campaign. Activation triggered at a tenure day, acquisition | Until enough have accrued | Months of enrollment at the stated rate, plus the window. **Rises with K**, which is the real cost of another arm |

**A stock audience cannot buy arms with time.** It does not grow, so an arm count that misses the target misses it permanently — the column reads `not reachable`, which is a different finding from a long runtime and must not be rendered as one. A flow audience can: a row reading `no` with a 7.4-month runtime means the target is reachable by enrolling longer, and that trade-off is the output of 0.5 for that class of campaign.

**Quote the runtime for the recommended arm count in the recommendation sentence, not for every row.** "Earliest readout is about month 5" is the form. The per-row runtimes stay in the table.

Runtime excludes settlement lag and the readout itself. **If contribution profit is a guardrail, say in one line that it reads later**, because of the vesting lag — a CP guardrail cannot clear on the primary KPI's schedule.

#### When 0.3 was omitted, invert the question — size the groups, do not invent an `N`

**Acquisition and activation campaigns reach 0.5 with no `N`, because 0.3 correctly declined to produce one.** The MDE formula cannot run without a sample size, and the wrong move is to substitute a forecast of arrivals and present the result as an achievable MDE. A forecast is not an enrolled population: it has no suppression funnel behind it, it is a plan rather than a measurement, and treating it as `N` makes an unresolved volume question look settled.

**So invert the calculation. Instead of "what can this audience detect?", answer "what must each group hold to detect 1pp?".** Omit `--audience` and the script solves for the requirement:

```bash
python3 scripts/mde.py --base-rate <p from 0.4>
python3 scripts/mde.py --base-rate <p from 0.4> --holdout 0.5,0.3,0.2,0.1
```

It returns total N, per-treatment size and holdout size for each K and each control share. Fill the planning rows with the **requirement**, and reword the two rows that presume a fixed audience:

| Planning row | What to write when there is no audience |
|---|---|
| How many accounts can participate? | The required total, not a forecast. "69,765 units at K=1, equal allocation" |
| How many accounts will be in each group? | Treatment and holdout sizes at the recommended allocation |
| What is the smallest change the design can detect? | 1pp **by construction** — the design is sized to the target rather than measured against it |
| Does the design meet the 1pp target? | `Yes, if the required volume is enrolled.` The conditional is the finding |

**Then state the volume gap as its own line, with an owner.** Compare the requirement against whatever arrival forecast exists and say plainly how far short it falls — "the window is forecast to produce ~5,500 booked accounts against 69,765 required, a 12.7x shortfall. Channel plan owner to confirm forecast volume." That sentence is the output of 0.5 for this class of campaign, and it belongs in 0.7 under "Audience size sufficient for detection?" as `No`.

**Report the holdout trade-off, because it is the one lever the GM controls.** Equal allocation always minimises total sample; a small holdout is expensive. At a 33% base rate and a 1pp target with K=1: 50/50 needs 69,416 total, a 30% holdout 82,638, a 20% holdout 108,462, and a 10% holdout 192,821 — **2.8x the 50/50 requirement**. Partners who ask for "just a small holdout" are usually unaware they are tripling the volume the test needs. Give them the table.

**Choose the randomization unit before sizing, and size on the unit the KPI is measured on.** For acquisition the unit is usually the prospect or the application, while the KPI often sits downstream of approval — so the observable sample is the arrival count times the approval rate, not the arrival count. Sizing on the upstream count overstates the design by roughly the inverse of that rate. State which unit you sized on.

**The justification for the registered target is an Appendix C entry, not a paragraph in 0.5.** Why the 1pp default was or was not binding, what the relative lift works out to, how many arms are feasible and why fewer are recommended — all of it defines the target rather than reporting a result. See `The registered MDE target`. The body states the target, the detectable change, and the recommendation.

Two judgment rules:

- **Recommend the smallest K that covers the distinct hypotheses worth testing, not `K_max`.** The template says the recommended number "may be lower than the maximum if fewer distinct hypotheses merit testing," and every extra arm raises the detectable change. Recommending `K_max` because it is feasible is the wrong instinct.
- **If no K meets the target, record `No` and stop escalating it yourself.** The template's options are: increase the audience, accept a larger detectable change, or reconsider the test. All three are DS and GM calls. Write the finding, carry it into 0.7 "Central projection clears MDE?" as `No`, and raise it first in the ticket.

If the Primary KPI is continuous (spend, counts) rather than a rate, the binary formula does not apply — note that and hand 0.5 to DS. See [kpi-selection.md](kpi-selection.md).

### 0.6 Value of the Target Action — Expected ROI

**0.6 is the section that grows back.** It has the most computation behind it, so each run finds another block worth explaining and the section doubles. The body contains six things and no others:

1. **The lead sentence** — what the intervention pays, what it buys, and over what horizon. A GM should read only this and know the shape of the deal.
2. **The archetype line** — which archetype, the cost basis, the counterfactual.
3. **Nothing else.** What is borrowed rather than measured is an Appendix C entry, and the tables carry a `Basis` column so the body still shows it.
4. **The inputs table** — only the inputs this archetype's expression consumes.
5. **The individual ROI table** — per activated account, at 3-year and 5-year.
6. **The total-volume ROI table** — the recommended design, incremental of the counterfactual.

Everything else that 0.6 computes goes to Appendix B: the per-tranche economics, the sensitivity table, the retention and persistence curves, the spend bands, the Finance reconciliation. They are all real analysis and none of them is a sentence a GM needs. **Do not add a subsection heading inside 0.6.** A new heading is the symptom that something is being explained rather than reported.

##### Lead with the campaign-level incremental ratio. Never the per-account gross one.

**0.6 produces several true ratios and they differ by more than 2x. The lead sentence must carry the one that answers "should we run this".** That is the campaign-level ratio, incremental of the counterfactual on both sides. Leading with the per-account figure is the most common way this section overstates, and it does not read as an error because every number in it is correct.

On CBH the three are:

| Ratio | 3-year | What it answers |
|---|---|---|
| Per activated account, reward only | **4.50** | What an activation is worth. The right way to price one account |
| Per activated account, measured campaign cost | 1.87 | The same, costed on what the window actually spent |
| **Campaign, incremental of the counterfactual** | **2.25** | **Whether to run it.** Lead with this |

**The gap is deadweight, and naming it is the point.** Reward is paid to everyone who completes, including those who would have completed anyway. On CBH that is \$23,602 of \$74,490 — **31.7% of reward spend buys nothing** — which is why the campaign returns 2.25x while an activation is worth 4.50x. A lead sentence quoting 4.50x has silently assumed the organic completion rate is zero.

**Do not claim the case rests on the counterfactual being worth nothing.** That conflates two counterfactuals which behave differently, and it is wrong on the cost side:

- **Value counterfactual:** what a non-activating account is worth. On CBH −\$3.83, so nearly all of an activated account's value is created rather than captured. Approximately zero, as claimed.
- **Cost counterfactual:** what share of reward spend would have been earned anyway. On CBH 31.7%. Nowhere near zero.

State both. "Value is almost entirely incremental; cost is not" is the accurate form, and the organic completion rate is the input the return is most sensitive to.

**Payback belongs in the lead only if it is computed on the incremental position.** A payback read off a self-selected cohort curve is the payback of an account that chose to activate, not of the campaign — so it does not belong beside a campaign-level ratio. Omit it rather than qualify it.

**State the proxy in Appendix C, and carry it in the table.** Phase 0 runs before the campaign, so the value of the target action is always borrowed from accounts that took it unprompted. Which population, which window, what it spent, and the fact that self-selection makes it an upper bound — all of it is the `The value of the target action` entry. What the body shows is a `Basis` cell reading "self-selected cohort, so an upper bound".

#### Pick the ROI method from the offer archetype — before computing anything

**The input rates are shared across offer types. The ROI expression is not.** Finance's workbook is organised this way too: one tab set per campaign type (Acquisition, Spend X Get Y, Rewards). The LTV/CAC assembly in `roi_inputs.sql` Block G is the **Spend X Get Y** shape. Applying it to a different archetype produces a number that looks modelled and answers the wrong question.

Classify the archetype in step 0, from the request, and state it at the top of 0.6. Three things change with it: **what the cost is, what the counterfactual is, and what the ratio's denominator is.**

| Archetype | Cost basis | Counterfactual | ROI expression | The input that decides it |
|---|---|---|---|---|
| **Spend X Get Y** — threshold bonus, often repeatable | Reward per completed tranche, capped | Organic completion rate | Incremental contribution profit vs reward cost; reward as % of qualifying spend against the earn rate | Deadweight — organic completers get paid anyway |
| **Acquisition** — new accounts | CAC per booked account | No account exists | LTV / CAC over Finance's horizon | Approval × acceptance, which gates cost per booked account |
| **Rewards / earn-rate change** — ongoing rate applied to all spend | The rate increase on **baseline** spend, not just incremental | Nearly all spend would have happened anyway | Incremental margin on incremental spend **minus** the rate increase on the whole base | Baseline spend. The cost lands on it, so the incremental bar is far higher than a threshold offer's |
| **Activation / first purchase** — move an account off zero | Channel and creative, plus any incentive | Organic activation rate | Activated accounts × CP per active × persistence, vs campaign cost | The retention curve. A one-month activation that does not persist is worth close to nothing |
| **Dormancy winback** | Channel, plus any incentive | **Organic reactivation**, which is not zero | Incremental reactivations × CP × persistence, vs cost | Organic reactivation rate. Omitting it books the entire lift as incremental |
| **Retention / churn prevention** | Channel, plus any retention incentive | Baseline churn | Avoided churn × remaining LTV, vs cost | Baseline churn and the remaining-value estimate |
| **Pure messaging** — no incentive | Channel only, near-zero marginal | Organic rate of the target action | Incremental actions × CP per action, vs channel cost | Detectability, not economics. With cost near zero almost any real lift pays, so 0.5's MDE is the binding constraint |

Two rules that hold across all of them:

1. **LTV/CAC is the wrong frame for an intervention to existing cardholders.** There is no acquisition cost — the account is already booked. The 0.6 table's 3-year and 5-year LTV/CAC rows then mean **LTV against cost of intervention**. Say which denominator you used; a ratio of 1.5 means nothing until the reader knows what is underneath it.
2. **Name the counterfactual before the cost.** Every archetype above differs mainly in what would have happened anyway. The organic rate from 0.4 is what makes the ROI incremental rather than gross, and it is the most common omission.

#### Run `scripts/roi_inputs.sql` first, and respect the three tiers

**`scripts/roi_inputs.sql` derives every measurable input.** Seven blocks, each labelled with its Appendix B entry, validated against Finance's Program Inputs (Crate & Barrel, as of Mar-26) on 2026-11-05. Run it before writing anything in 0.6.

It classifies all ~30 of Finance's inputs into three tiers, and respecting the tiers is the point:

| Tier | Meaning | Inputs |
|---|---|---|
| **1 — derive and trust** | Reconciles with Finance within tenths of a point | interchange on/off/blended, rewards cost, transaction cost, gross principal charge-off, spend per active, spend mix, balance-weighted revolve rate, approval rate |
| **2 — cross-check only, use Finance's** | Derivable but not reproducible, because Finance's "per active" denominator is its own | APR, net fees per active, monthly fee per active, servicing and collections cost per active, interest waivers and write-offs, fraud loss rate, acceptance rate, monthly churn |
| **3 — not in the warehouse** | Contract, vendor and treasury figures | KYC/UW per application, card origination, new-account bounty, activation incentive, interest spread, advance rate, days |

Publishing a derived number for a Tier 2 or 3 input is how a Phase 0 doc comes to disagree with Finance for reasons nobody can reconstruct. On CBH, servicing cost per active measures 0.26, 1.53 or 3.39 depending on the denominator, and Finance's 1.62 matches none of them.

Four rules the validation produced, each of which has already caused a wrong number:

1. **Validate at Finance's as-of month, not the latest closed one.** Off-merchant mix measured 19.8% for 2026-09 against Finance's 28.8% — apparently a 31% error. At Finance's Mar-26 as-of it measures 29.6%, within 0.8pp. The method was right and the month was wrong.
2. **Use a trailing 12-month average for spend mix, never a single month.** On CBH it swings 16.3% to 34.9%, SD 5.8pp, L12M 24.3%. One month can be 50% off.
3. **Match Finance's brand scope.** Its column is one brand; `MERCHANT_COMBNAME` may span two. `CBH` covers shortnames `CBH` and `CB2`, and CB2 carries 0% rewards cost and a different charge-off rate. Reconcile on `MERCHANT_SHORTNAME`.
4. **Never use the blended interchange rate for an off-merchant offer.** Finance's own tab shows Crate & Barrel at 0.0% on-merchant, 2.5% off-merchant, 0.7% blended. Costing an off-merchant offer at the blended rate is wrong by ~5x. Measured off-merchant L12M is 2.427%.

Block G gives Finance's LTV and CAC formulas term by term, so the reconciliation can name the cell that matters rather than arguing about the ratio. Phase 0 does not build a parallel multi-year projection: it substitutes the Tier 1 measured values, reports how the ratio moves, and names the assumption carrying most of modelled revenue.

#### Publish only the inputs the ROI expression consumes — then compute the ROI

**The template's nine-row table is a prompt, not a form to fill.** Its rows were written for a Spend X Get Y offer. Reproducing all nine for every archetype fills seven cells with "not applicable" and still leaves the reader without an ROI number. **Replace it with the inputs your archetype's expression actually consumes, one row each, and then do the arithmetic.**

The test: **every row you publish must appear in the ROI calculation below it.** If a row is not an argument to the expression, delete the row. If the expression needs a term that is not in the template's nine, add it.

| Archetype | Inputs the expression consumes |
|---|---|
| **Spend X Get Y** | Qualifying spend per tranche · reward per tranche · repeat cap · interchange at the relevant channel rate · existing rewards cost · transaction cost · organic completion rate (deadweight) · CP per month on the months the offer buys · persistence |
| **Acquisition** | Campaign spend that does not scale with volume (media, creative, list) · KYC/UW per application · approval rate · acceptance rate · origination · bounty · activation incentive · CP per month · monthly churn · horizon. **Also required: incremental booked accounts at breakeven, 2x and 5x** |
| **Rewards-rate change** | **Baseline** spend (the rate lands on all of it) · the rate delta · incremental spend assumed · margin on incremental spend |
| **Activation / first purchase** | Channel and creative cost · any incentive · organic activation rate · CP per month once active · persistence |
| **Dormancy winback** | Channel cost · any incentive · **organic reactivation rate** · CP per month once reactivated · persistence |
| **Retention** | Channel cost · any retention incentive · baseline churn · remaining value per retained account |
| **Pure messaging** | Channel cost only · organic rate of the target action · CP per action. Cost is near zero, so report it and say the decision rests on 0.5 |

**Then compute the ROI at the 3-year and 5-year horizons, and publish it twice — once per account and once as campaign volume.** A doc that lists inputs and stops has not answered the question in the section title. Two panels, same model, divided differently:

**Individual level** — per completing account (or per account taking the target action, for archetypes without a completion step). Rows: LTV at each horizon · cost per account as the model builds it · cost per account at the actual mechanic · the ratio on each.

**Total volume** — the campaign. Rows: LTV total · cost total on each basis · the ratio · and LTV and cost per *targeted* account, which is the number that tells a GM what the send is worth per name.

Both panels are required. The per-account view is what makes the economics legible; the total is what the budget request is actually for. A ratio alone hides which one it belongs to — and the two denominators are not interchangeable, because LTV is usually computed across every impacted account while cost falls only on completers.

**Both cash-funding bases, always.** Cash funding is the balance-sheet capital needed to carry the incremental receivable, so it is a real cost and the two bases routinely fall on opposite sides of 1.0. On CBH the 3-year ratio is **2.00 excluding** and **0.55 including** it, with payback at **6 months** against **60**. Reporting one without the other is the easiest way to mislead a gate.

**Do not split cost by who funds the offer.** Imprint-funded, partner-funded and shared all use one total cost. An offer is meant to benefit both parties, so the split is a commercial arrangement rather than an input to whether the intervention earns its keep. Capture the funder in step 0 for routing and say nothing further about it in 0.6.

**Carry the measured campaign-window cost into the individual panel as a third cost basis.** Block 2's per-tranche subtotal is a measured figure and usually differs from the model's reward-only cost. On CBH it is −\$102.13 against the model's \$20, giving a 3-year ratio of 0.39 rather than 2.00. Where the two disagree, say which the verdict in 0.7 rests on.

#### Build the LTV ladder from the warehouse — no workbook required

**Compute it in SQL from `MONTH_ON_BOOK` on the contribution-profit table.** That column lets you follow one booking cohort month by month, so the LTV curve is measured rather than borrowed. Do not ask for a Finance workbook as an input: the entire monthly P&L is already in the warehouse — interest, interchange, fees, rewards, transaction cost, charge-offs, servicing, collections and interest expense are all columns on `RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT`.

```sql
-- Cohort LTV curve. Fix ONE booking month and follow it; do not average across
-- MOB, which mixes vintages and flattens the curve.
with c as (
    select PRODUCT_ACCOUNT_UUID, MONTH_ON_BOOK as mob, CONTRIBUTION_PROFIT as cp
    from EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT
    where MERCHANT_COMBNAME = '<brand>'
      and BOOK_MONTH = '<YYYY-MM>'
      and IS_INCOME_STATEMENT_AVAILABLE and IS_INCLUDED_REPORTING
      and not coalesce(IS_TEST_ACCOUNT, false)
      and MONTH_ON_BOOK between 0 and 60
)
select mob, count(distinct PRODUCT_ACCOUNT_UUID) as accts, round(sum(cp), 2) as total_cp
from c group by mob order by mob;
```

Divide each month's `total_cp` by the cohort's month-0 account count, then run a cumulative sum. That is the LTV per originally-booked account at each tenure.

**The curve is J-shaped and strongly back-loaded. This governs everything else in this subsection.** Measured on three brands with 36+ months of history:

| Cumulative LTV per account | M11 | M18 | M24 | M36 |
|---|---|---|---|---|
| HEBCM (2023-04 cohort, n=16,108) | **−\$8.04** | −\$0.55 | +\$2.92 | **+\$25.39** |
| WGR (n=1,934) | — | +\$9.58 | +\$8.63 | **+\$100.18** |
| HH (n=119) | — | +\$20.60 | +\$84.16 | **+\$292.49** |

Cumulative LTV is **negative for roughly the first 18 months** — early months carry origination cost before any balance has matured — and most of the value arrives after month 24.

**Never scale a short window linearly. It gets the sign wrong, not just the magnitude.** HEBCM at month 11 reads −\$8.04. Scaled linearly to 36 months that projects about −\$26; the measured 36-month value is **+\$25.39**.

**Where the term is short, scale by borrowing the shape from a mature brand.** Only four brands reach 36 months on book — HEBCM, WGR, HH and HICV — and **none reaches 60**, so every 5-year figure is partly projected for every brand today.

1. Measure the subject brand's own curve as far as it goes.
2. Pick a **donor brand** with full tenure whose product and audience most resemble the subject.
3. Anchor the donor's shape on the overlapping months — scale the donor curve by the ratio of subject to donor cumulative LTV at the subject's last measured month — and read 36 and 60 off the scaled curve.
4. State the measured share: *"3-year LTV \$X. Months 0–11 measured, 12–36 scaled from the HEBCM shape."*

**The donor choice can swing the answer tenfold, so it is a stated assumption rather than a detail.** At month 36 the three mature brands sit at \$25, \$100 and \$292 per account. Pick the donor on product and audience similarity, and if two plausible donors disagree materially, give both and let the gate see the range.

**The body names the donor and nothing more. Why that donor was picked is an Appendix C entry** — see `The LTV ladder`. The reader of a gate document needs to know the horizon figures are borrowed and from where; the cohort sizes, the vertical similarity and the rejected candidates are what a reviewer opens the appendix for.

**For a brand with under about 18 months of history, say plainly that the horizon figures are shape-borrowed rather than measured.** The subject's own months contain none of the eventual value — they are the negative part of the J — so the 3- and 5-year numbers rest almost entirely on the donor. That is usable for a go/no-go, and it is not a measurement.

**Establish the basis before quoting any ratio. The tab's figures are campaign totals, not per-account.** Divide both sides by the completer count and publish the per-account column beside the total, or a reader will take a program-level number for a unit economic. On CBH: `Accounts targeted` 198,000 · `Offers completed` 990 · `Total CAC (excl. cash funding)` \$19,800, which is **990 × \$20** — and the \$29,607 one-year LTV is the `Cumulative CP` row at month 12, so **\$29.91 per completer against \$20 of reward**.

Three traps in that one row, all of which have to be stated:

1. **The numerator and denominator cover different populations.** LTV is contribution profit across every impacted account; cost is the reward paid only to completers. On CBH that is 198,000 against 990, and 83% of the numerator is the assumed halo on accounts that never complete. The ratio is total program contribution profit over total offer spend — not a per-account return.
2. **"CAC" on the tab is not an acquisition cost** for an existing-cardholder intervention. The accounts are already booked. Read the row as campaign cost and say so, or the doc implies an acquisition that is not happening.
3. **Check the modelled reward against the mechanic.** Finance may model one tranche where the campaign allows several. On CBH the tab costs \$20 per completer while the offer pays up to \$100 and 56% of starters reach the cap — which moves the 3-year ratio from 2.00 to 0.40 on its own, before any other correction.

**Then substitute the Tier 1 measured inputs and report how the ratio moves.** That is Phase 0's contribution: Finance's structure, corrected where the warehouse disagrees. State the substitution as approximate unless Finance re-runs the model — scaling a model's output is not the same as re-running it, because interest compounds on balance and the relationship is not linear.

Show the arithmetic inline so a reviewer can re-run it.

**3-year and 5-year are the horizons for every archetype, without exception.** Those are the two the business decides on, so a doc that reports only a campaign-window figure has not answered the question. Every tab set in Finance's workbook carries the identical `1-Year LTV` through `5-Year LTV` ladder plus `Total CAC (excl. cash funding)`, `Total CAC (incl. cash funding)` and both payback rows — Acquisition, Spend X Get Y and Rewards are structurally the same, so the 3- and 5-year rows are always there to read.

Source the ladder in this order and name which one you used:

1. **The tab set matching the archetype.** Read the ladder off it. This is the default and it needs no derivation.
2. **Another tab set for the same program, if the archetype has no tab of its own.** Activation, winback, retention and pure messaging generally do not. The Acquisition tab's ladder is the per-account value anchor for that program — borrow it, and say that is what you did.
3. **Construct it only if no tab is populated.** Monthly contribution profit × survival, decayed at the measured monthly churn, summed over 36 and 60 months. Anchor survival on the measured retention curve rather than a flat assumption, and label the result **constructed, not modelled**.

**A constructed ladder carries one caveat, stated once:** Phase 0 observes at most about a year of retention, so months 13 to 60 are an extrapolation of the measured plateau. Give the plateau figure that drives it, so a reader can see how much of the 5-year number is observed and how much is assumed. Do not present a constructed ladder as if Finance produced it.

#### Acquisition: also publish the incremental booked accounts needed at breakeven, 2x and 5x

**An acquisition campaign gets one extra required output, because the ratio alone does not tell a GM what to aim at.** Invert it: how many incremental booked accounts must the campaign produce to clear each return multiple? That converts a budget into a volume target someone can hold.

Let `M` = campaign spend that does not scale with volume (media, creative, list), `C` = CAC per booked account from the chain in 0.3, and `L` = LTV per booked account at the horizon. Then at return multiple `R`:

```
R = nL / (M + nC)        →        n = R·M / (L − R·C)
```

So breakeven is `M / (L − C)`, 2x is `2M / (L − 2C)`, and 5x is `5M / (L − 5C)`.

Publish it as one table. Rows are the return multiple; columns cross the two horizons with the two funding bases, because `C` changes between them:

| Incremental booked accounts needed | 3-year, excl. cash funding | 3-year, incl. cash funding | 5-year, excl. cash funding | 5-year, incl. cash funding |
|---|---|---|---|---|
| Breakeven (1x) | | | | |
| 2x | | | | |
| 5x | | | | |

**Three rules on reading it, and each has to appear in the doc.**

1. **The denominator goes negative when `R·C ≥ L`, and then the multiple is unreachable at any volume.** Write *"unreachable — CAC exceeds one-fifth of 5-year LTV"* rather than a large number or a blank. This is the most decision-relevant cell in the table: it says no amount of volume fixes the unit economics, and the campaign needs a cheaper CAC or a better product, not a bigger list.
2. **Express each figure as a share of the planned bookings from 0.3's chain.** "Breakeven needs 4,100 accounts, 38% of the 10,800 the plan expects" is actionable; a bare count is not. A multiple needing more than 100% of planned volume is not reachable within this campaign, and should be said that way.
3. **Check breakeven against the MDE from 0.5.** If the incremental accounts needed at breakeven correspond to a lift below the detectable change, the test cannot confirm breakeven even if it happens. Carry that into 0.7 as `Marginal` or `No` on "Central projection clears MDE?" — the same cross-check the other archetypes get.

**If `M` is zero the table degenerates, and that is a finding rather than a gap.** With no fixed cost, `n` solves to zero at every multiple where `L > R·C`: the return is a property of the unit economics and does not depend on volume at all. Say so in one line and publish the per-account margin instead, because then the question is whether to run the campaign at all rather than how large to make it.

**Every assumed input has to be comparable to the MDE from 0.5.** If the lift the ROI case needs sits below the MDE, the experiment cannot confirm that case. State it here and carry it into 0.7 as `Marginal` or `No`.

#### The contribution-profit basis decides the answer, so state which one you used

**At the same lifetime spend band, accounts that purchase in a month have *lower* contribution profit that month than accounts that do not.** Measured on CBH, 2026-09:

| Lifetime off-merchant spend | CP/month, inactive that month | CP/month, purchased that month |
|---|---|---|
| None | $1.42 | **−$27.28** |
| Under $500 | $1.86 | **−$6.74** |
| $500–1,499 | $14.51 | **$2.09** |
| $1,500–2,999 | $13.83 | **$8.03** |
| $3,000+ | −$3.19 | **$9.42** |

Purchasing generates rewards cost and transaction cost in that month. A dormant revolver earns interest with neither. So the monthly-CP ordering runs opposite to the intuition that spend is what makes an account valuable, in four of five bands.

Three consequences, and all three have to be handled explicitly:

1. **A band CP figure is blended across active and inactive months.** Quoting it as "what an activated account generates per month" overstates the months the campaign actually buys. Split on the monthly activity flag and say which basis the ROI used.
2. **The campaign buys the less profitable months.** An offer that moves accounts from dormant to active lowers CP in the months it works. That is not a reason to reject it — the spend builds the balance that earns interest later — but a single-month comparison cannot see the later part.
3. **Therefore a cross-sectional monthly CP cannot price an archetype that shifts accounts between activity states.** Compute the campaign-window figure, state it as a window figure, and defer the multi-year number to Finance's model. Do not multiply a single month's CP by twelve and call it a year.

State the basis in one line beside the ROI: "CP measured on purchase-active months at the targeted spend level" or "blended across active and inactive months." A reader cannot check the arithmetic without it.

#### Sensitivity to the proxy — run it, publish it in Appendix B

**Run the sensitivity. Do not put it in the body.** 0.6's body is the lead sentence, the archetype line, the inputs table and the two ROI tables — nothing else. The sensitivity table is a check on whether the ROI survives a weaker proxy, which is a reviewer's question rather than a GM's, so it goes in Appendix B under `Contribution profit by spend band`.

**What the body takes from it is at most one clause in the lead sentence**, and only if the answer changes: that the case does not depend on the proxy holding. On CBH that clause is "the case does not rest on the reward being cheap; at the \$100 cap the ratio is still 1.96."

**Show the value at 20%, 40%, 60%, 80% and 100% of the proxy.** A single point estimate invites the reader to treat a borrowed benchmark as a projection.

**Vary only what the mechanic determines.** Every column must be computable from the spend level and the offer terms: qualifying spend, tranches earned, reward paid, reward as a percentage of spend, and the revenue and cost lines at their stated rates. **Do not re-estimate account value per row** — payback and contribution profit are one figure for the campaign, stated once below. A sensitivity table that varies both the cost and the value of an account is varying two unknowns at once and the rows stop being comparable.

Two things the table reliably exposes:

- **Where a capped reward flattens the result.** Once an account clears the cap, extra spend changes the net only by the per-dollar margin, so the economics stop responding to spend and are set by the cap.
- **The sign of the per-dollar margin.** Compute interchange minus existing rewards cost minus transaction cost before anything else. If it is negative, more qualifying spend makes the transaction economics slightly worse and the return comes from interest and tenure instead. **A negative margin changes which ROI the doc should publish, so state it as one measured sentence in 0.6** — "the per-dollar margin on qualifying spend is −0.478%" — and put the reasoning in Appendix C.

Map the persistence bands onto the same scale where possible, so the reader can see which fractions real accounts reach.

#### Retention and persistence — run it, publish it in Appendix B

**The template has no retention or persistence section, so neither belongs in the doc body.** Run both as analysis and record them in Appendix B under `Retention curve` and `Persistence bands`. What they produce is one finding: whether the measured activity shape matches the one the LTV ladder assumes. On CBH that finding is "`Purchase active %` is held flat for 60 months; measured activity plateaus at 37–42% from month 3."

**That finding reaches the body only if it changes the ladder**, and then only as a `Basis` cell on the LTV table. If measured persistence contradicts the assumed shape by enough to move the 3-year figure, the horizon's basis says so. If it agrees, it is a check that passed and stays in the appendix. Do not give it a heading or a callout either way.

Two full tables of monthly decay cost half a page and move no decision once the LTV ladder comes from Finance. Keep the queries in Appendix B so the reconciliation line is checkable.

Publish the tables only when **no Finance model exists for the archetype** — activation, winback, retention and pure messaging generally have none. There the retention curve *is* the projection, and it has to be visible.

Anchor the cohort on **the behaviour the intervention requires**, not on activity generally. The two give different answers: for an off-merchant spend offer, anchoring on any first purchase showed 3% of accounts active across all 11 months, while anchoring on first off-merchant purchase showed 11.3% and reversed the conclusion.

**Retention curve** — one row per month since the first occurrence: share still active, mean value per account including inactive ones (that is what a projection needs), and median value among active accounts (shows whether survivors hold steady). State where the curve plateaus.

**Persistence bands** — accounts grouped by months active out of the window, with accounts, share, median value and **share of total value**. The last column is the point: if one band carries most of the value, the projection rests on that band rather than the average.

Also report attainment of any offer threshold inside the campaign window, since that sets the reward cost per account. Report the observable window and do not extrapolate past it.

Compare the measured curve against the shape any model assumes. A model that holds activity flat must be reconciled against the plateau, beside the payback figure.

```sql
-- cohort anchored on first occurrence of the target behaviour
with t as (
  select PRODUCT_ACCOUNT_UUID, date_trunc('month', TRANSACTION_CONFIRMED_AT_ET) as mth,
         sum(-AMOUNT) as value
  from EDW_PRD.ANALYTICS.ANALYTICS__TRANSACTIONS
  where IS_SETTLED_PURCHASE and not coalesce(IS_STMT_PSEUDO_TXN, false)
    and MERCHANT_COMBNAME = '<brand>'
    and not IS_ON_MERCHANT            -- the behaviour the offer requires
    and TRANSACTION_CONFIRMED_AT_ET is not null
  group by 1, 2
),
first_m as (select PRODUCT_ACCOUNT_UUID, min(mth) as f from t group by 1),
cohort as (select * from first_m where f in ('<month1>', '<month2>')),
spine as (
  select c.PRODUCT_ACCOUNT_UUID, c.f, s.i as months_after
  from cohort c,
       (select row_number() over (order by seq4()) - 1 as i
        from table(generator(rowcount => <window>))) s
)
select sp.months_after, count(*) as cohort_n,
       round(100.0 * count_if(t.PRODUCT_ACCOUNT_UUID is not null) / count(*), 1) as pct_active,
       round(avg(coalesce(t.value, 0)), 2) as mean_value_per_acct,
       round(median(iff(t.PRODUCT_ACCOUNT_UUID is not null, t.value, null)), 2) as median_when_active
from spine sp
left join t on t.PRODUCT_ACCOUNT_UUID = sp.PRODUCT_ACCOUNT_UUID
           and t.mth = dateadd(month, sp.months_after, sp.f)
group by 1 order by 1;
```


Keep the section readable end to end. Do not publish an input-by-input comparison against another model as the body of 0.6; put the reconciliation at the end and limit it to the inputs that change the answer.

What a converted account is worth, from measured data — difference-in-differences, a causal estimate, or observational with stated caveats.

**State explicitly whether the number is a causal effect or an upper bound.** That one word drives the downstream ROI framework and rollout decision. If observational, say "upper bound" and name the confound.

**Decompose contribution profit; never report the bottom line alone.** `features.md` is explicit: carry the decomposition or CP is a verdict with no explanation. Report `NET_INTEREST_REVENUE_ON_LOANS`, `NET_INTERCHANGE_FEE`, `NET_FEE_REVENUE_ON_LOANS`, `BALANCE_TRANSFER_FEE_REVENUE`, `TOTAL_BALANCE` and the share carrying a balance, from `EDW_PRD.REPORTS.RPT_PUBLIC__FCT_MONTHLY_ACCOUNT_CONTRIBUTION_PROFIT`.

Two checks this catches:

- **A never-purchased cohort with positive CP is normal, not a bug.** Converted cardholders migrate with existing balances that accrue interest without any purchase. Verified on CBH 2026-09: never-purchased mean CP $1.73, net interest $2.055, **net interchange exactly $0.000**, balance transfer fee revenue $0.000, 4.2% carrying a balance. Interchange at zero is the check that the cohort definition is sound.
- **Zero interchange with non-zero CP means the revenue is interest or fees.** Say which.

#### Unit economics — the five blocks 0.6 must output

0.6 publishes the full derivation, not a conclusion. A reader must be able to reproduce every figure from the rate table and the mechanic. Output these five blocks in order.

##### Block 1 — Rate table with sources

One row per rate, with where it came from.

**Measure the Tier 1 rates from the warehouse and use those. Finance's Program Inputs tab is the cross-check, not the source.** Run `scripts/roi_inputs.sql` Blocks A and B against the current closed month and publish the measured figure as the operative one, with Finance's beside it and both as-of dates named.

The reason is staleness, not accuracy. A Program Inputs tab carries a fixed as-of date and does not refresh — the CBH workbook is as of Mar-26, so a doc written in Nov-26 that takes its rates from the tab is pricing a campaign on eight-month-old inputs. The warehouse is current. Where the two agree within a few tenths of a point, say so and move on; where they differ by more than that, resolve it before using either, because a multiple-sized gap is a query error rather than a finding.

**Two things must still come from the model, because Phase 0 cannot measure them:**

- **The LTV ladder** (1- through 5-year). Multi-year projection is not a Phase 0 output.
- **Tier 2 and Tier 3 inputs** — the per-active dollar figures and the contract, vendor and treasury rates.

**Do not assume a workbook exists or look for a specific filename.** Ask in step 0 which model covers this campaign and which tab set matches the archetype. Many archetypes have none, and the doc should say so rather than borrowing another campaign type's rates.

| Rate | Source | Typical column |
|---|---|---|
| Interchange — on-merchant | Program Inputs, L3M | `NET_INTERCHANGE_FEE` |
| Interchange — off-merchant | Program Inputs, L3M | `NET_INTERCHANGE_FEE` |
| Merchant discount revenue | Program Inputs | `MERCHANT_DISCOUNT_REVENUE` |
| Existing rewards cost, by spend mix | Program Inputs, L3M | `REWARDS_ROYALTY_COST` |
| Transaction cost | Program Inputs | `TRANSACTION_COST` |
| APR | Program Inputs, L3M | derived from interest revenue over revolving balance |
| Revolve rate | Campaign Form | `TOTAL_BALANCE` vs revolving balance |
| Principal charge-off rate | Program Inputs | `PRINCIPAL_CHARGED_OFF_EXCLUDE_FRAUD` |
| Monthly churn | Program Inputs, L3M | account status history |
| Spend per active, on/off mix | Program Inputs, L3M | `ANALYTICS__TRANSACTIONS` |

The first seven rows are also what the 0.6 table's `Estimated Value` column wants for Revolve Rate, Average APR, Average Monthly Spend and Off merchant spend mix. Derive once; do not let the two tables disagree.

**Private-label programs can earn zero on-merchant interchange.** Verify rather than assuming a blended rate applies; on CBH, on-merchant interchange is 0% and revenue arrives through merchant discount. Using a blended rate on an off-merchant offer then misstates the revenue side.

**Use a real transaction date.** `UPDATED_AT_ET` on `ANALYTICS__TRANSACTIONS` is a record-update timestamp. Filtering a month by it understates spend by roughly an order of magnitude and inflates any rate computed over it. Use `TRANSACTION_CONFIRMED_AT_ET`.

**Sanity-check every derived rate against the Program Inputs equivalent before publishing it.** A rate that differs from Finance by a multiple is an error in the query, not a finding.

##### Block 2 — Per-tranche economics

Write the offer out at its unit, from the mechanic captured in step 0, then at the cap. A repeatable bonus accrues with the spend that earns it and is not an upfront cost. Show every line:

```
Qualifying spend                     $X
(+) Interchange at <rate>
(+) Merchant discount, if on-merchant
(−) Existing rewards cost at <rate>
(−) Transaction cost at <rate>
(−) New offer reward
= Net before interest revenue
```

State the reward as a percentage of qualifying spend beside the interchange rate. "Pays 10% of spend, earns 2.48%" is more useful to a stakeholder than a payback period.

##### Block 3 — Interest and credit lines

Interest on revolving balances is usually the largest offsetting term and is absent from a single-window view. State it explicitly rather than omitting it:

- Revolve rate and APR, and the resulting interest on the carried portion.
- Principal charge-off at the program rate, applied to incremental balance.
- Interest expense (funding cost) on the incremental balance.

If the horizon needed to compute these exceeds the campaign window, say so and defer to the Finance model rather than building a parallel multi-year projection.

##### Block 4 — Payback

**Never divide a scaling cost by a fixed average.** A numerator that scales with spend over a denominator that does not will show payback *lengthening* as spend rises, which is backwards and visibly wrong to any reader. Measure contribution profit among accounts at the spend levels the offer targets, not across the whole book.

**State payback once, for the campaign. Never per row of a sensitivity table.** Spend bands are cross-sectional: they compare different populations, not the same account spending more. A per-row payback silently reads them as a spend effect. Test this before publishing by computing the implied slope between adjacent bands — the change in contribution profit divided by the change in spend. On CBH it ranged from +$20.70 to −$0.22 per $1,000 of monthly spend, a 25-fold range with a sign flip, which is selection rather than a response to spend. Bands establish a **range** that activated accounts are worth. They cannot support a figure that varies by spend level.

What the sensitivity table should carry instead is the cost side, which the mechanic does determine: **reward as a percentage of qualifying spend.** Under a capped offer this falls monotonically as spend rises — on CBH from 7.98% at 20% of the proxy to 2.66% at 100% — and compares directly against the interchange rate. It makes the same point the payback column was reaching for, from measured terms rather than an estimated denominator.

Band the population by the behaviour the offer drives and report contribution profit per band:

```sql
select <spend_band>, count(*) as accts,
       round(avg(p.CONTRIBUTION_PROFIT),2)              as cp_per_month,
       round(avg(p.NET_INTEREST_REVENUE_ON_LOANS),2)    as net_interest,
       round(avg(p.NET_INTERCHANGE_FEE),2)              as interchange,
       round(100.0*avg(iff(p.CONTRIBUTION_PROFIT<0,1,0)),1) as pct_cp_negative
from <cp table> p join <spend> t using (PRODUCT_ACCOUNT_UUID)
group by 1 order by 1;
```

Read the bands as a range, and divide the campaign-window cost by the part of that range the offer targets. On CBH this moved payback from 27 months to about 5 to 6: the flat $3.77 average was taken across all purchasers, most of whom have little off-merchant spend, while accounts at the targeted levels returned $17 to $22 a month. Give the figure as a range and name the cross-sectional caveat in the same breath.

**Interest usually dominates, so never conclude from an interchange-only margin.** On CBH, net interest ran roughly 12 times interchange at the targeted spend levels. An interchange-minus-rewards margin can read negative while the business is clearly positive. Compute the per-dollar margin as a diagnostic, but do not state a verdict from it until interest is in.

Report the top spend band's risk profile. CBH's heaviest spenders showed contribution profit dipping and the loss-making share rising from 32–35% to 46.4%. State it as a risk the test should watch, not as evidence that spend above some level is unprofitable — the same cross-sectional limit applies.

Add deadweight: accounts that would clear the threshold without the offer are paid regardless. Size it from the measured organic completion rate in 0.4.

##### Block 5 — Cross-check against a Finance model, if one exists

**Optional, and never a blocker.** 0.6 builds its own ladder from the warehouse, so this block is a reconciliation rather than a source. Skip it and say so when no model covers the campaign type.


Ask in step 0 whether a Finance LTV model exists for the campaign. If one does, reconcile against it rather than publishing a competing number. Finance and Phase 0 routinely disagree because they measure different things, and an unreconciled disagreement stalls the gate.

Finance's workbook has one tab set per campaign type (Acquisition, Spend X Get Y, Rewards), each with a Campaign Form, Program Inputs, an LTV Model and Program Curves. **Read the tab set matching the archetype**, not whichever one is first — the Program Inputs rates are largely common, but the LTV Model differs by campaign type and the wrong tab reconciles against the wrong arithmetic. If the archetype has no matching tab (activation, winback, retention and pure messaging generally do not), there is no Finance model to reconcile against: say so, and size the intervention from the archetype's own ROI expression instead of borrowing the Spend X Get Y one.

Read the Campaign Form for the assumptions and the LTV Model for the output. Both are xlsx; parse with `zipfile` and `xml.etree` if `openpyxl` is absent.

Check each input below, but **publish only the ones that change the answer**. A full input-by-input table buries the finding.

| Input | What to check |
|---|---|
| Accounts targeted | Finance often uses the requester's figure, which may be program-level rather than brand-level |
| Reward per completing account | Whether Finance modelled one tranche or the full repeat cap |
| Ongoing spend uplift / halo | Usually the largest revenue term. Re-express it in measured units before judging it |
| Activity shape over time | Whether the model decays activity or holds it flat. Compare against the retention curve |
| Interchange rate | Finance's Program Inputs figure against the measured rate |
| Horizon | Finance runs 1 to 5 years; Phase 0 measures the campaign window |
| Payback | Report both the excluding- and including-funding figures. They can differ by years |

Then do three things:

1. **Name the single assumption that decides the outcome.** Compute each term's share of modelled revenue. If one term carries most of it, that is the finding.
2. **Compare that assumption to the measured rate** from 0.4, and state what the model returns if the measured value is substituted.
3. **Register it as a secondary KPI in 2B** so the readout settles the disagreement with data.

**If a model exists, read its ladder and CAC rows and compare them to yours.** On the Spend X Get Y tab these sit near the bottom: `1-Year LTV` through `5-Year LTV`, then `Total CAC (excl. cash funding)`, `Cash funding`, and `Total CAC (incl. cash funding)`. The tab also carries `Payback period (excl. cash funding)` and `Payback period (incl. cash funding)` as separate rows — report both; on CBH they read 6 and 60 months.

Compute the 3-year and 5-year ratios on both bases and publish all four. They can fall on opposite sides of 1.0.

Four model assumptions are worth checking by name, because each is a flat input the warehouse can contradict:

| Row on the tab | What to check |
|---|---|
| `Purchase active %` | Whether it is held flat across every month. On CBH it is 5% for all 60 months, against a measured activation of 0.076% and a retention curve that plateaus at 37–42% |
| `(+) Net purchase volume - halo effect` | The per-account monthly uplift. On CBH, \$50/month on 5% of accounts produces 83% of modelled purchase volume |
| `Offers completed` | The assumed completion rate against the measured organic rate |
| `(-) Churn` | The monthly churn the ladder decays on |

Do not declare Finance wrong. State the inputs, the measured values, and which number the experiment would resolve.

### 0.7 Feasibility Assessment

Use the template's own vocabulary and nothing stronger:

| Dimension | Allowed values |
|---|---|
| Audience size sufficient for detection? | Yes / Marginal / No |
| Central projection clears MDE? | Yes / Marginal / No |
| Product / tech dependencies resolved? | Yes / In Progress / Blocked |
| Channel infrastructure ready? | Yes / Needs Work |
| Partner alignment secured? | Yes / Pending |
| Compliance / legal concerns? | None / Flagged |

The first two follow arithmetically from 0.3, 0.5 and 0.6 — compute them, do not judge them. **Use `Marginal` whenever the central projection sits near the MDE**, and put the numbers in `Details`. Rounding up is what lets an undetectable experiment through the gate.

The last four are status facts, not assessments. If you cannot verify one, write `Pending` or `In Progress` and say what verification is needed — never `Yes` by default.

### Go / No-Go Decision — transcription only

Leave the 🚦 callout with its placeholders intact on the drafting run. Whether a decision exists, and which store wins, is resolved under "The gate" in [config.md](config.md).

**This section owns one thing: what to write once a decision is recorded.**

| Recorded | Write into the callout |
|---|---|
| `go` / `Go` | `**Decision:** Go` |
| `conditional-go` | `**Decision:** Conditional Go`, conditions copied verbatim from the issue's `## Conditions` |
| `no-go` / `No-go` | `**Decision:** No-Go` |

Set `Approved by` to whoever recorded it, plus the decision timestamp. Then stop.

### Appendix A — leave as-is

Appendix A is a DS reference toggle holding the formulas `scripts/mde.py` implements. Do not edit it, and do not restate its contents in 0.5. If the script's output ever disagrees with Appendix A, Appendix A wins and the script is the bug — report it.

Its cross-references to "0.5" for the organic base rate predate the renumber; the base rate is 0.4. Leave the appendix text alone and use the correct section number everywhere else.

### Appendix B — Data Lineage

**Every number in the document traces to an entry here.** This is the appendix the skill owns and writes; Appendix A is read-only. It is also what makes the doc reviewable: a DS reviewer cannot validate a funnel or a base rate from the figure alone.

**It is collapsed.** The outer block is a toggle, and each query is a nested toggle inside it, so the default view is a list of query names. A reader opens only the one they are checking. Appendix B does **not** count against the 1–2 page budget — it is reference material behind a collapsed block, so completeness beats brevity here. This is the one place in the doc where a long verbatim artifact is correct.

Structure, using Notion-flavored Markdown (the title is body text after the opening tag, never an attribute):

````
## Appendix B — Data Lineage

<toggle>
Every query behind a number in this document — DS reference

<toggle>
0.3 · Audience build SQL · `READER_WH` · run 2026-11-05 14:02 ET

Populates the five funnel rows in 0.3. Returned 221,907 accounts after risk suppression.

```sql
select ...
```
</toggle>

<toggle>
0.4 · Base rate — off-merchant activation · `READER_WH` · run 2026-11-05 14:11 ET

...
</toggle>
</toggle>
````

Note the fencing rule: a code block nested inside content that is itself fenced needs a longer outer fence. Inside the toggle tags, a normal triple-backtick `sql` block is correct — the toggle is an XML tag, not a fence.

One nested toggle per entry, each carrying:

| Field | Content |
|---|---|
| Section | Which section the output populates, so the reader goes from figure to query |
| Label | From the canonical list below |
| Warehouse and role | `READER_WH` / `GENERAL_READER_ROLE` |
| Run timestamp | When it was executed, with timezone. A base rate is only true as of its run |
| One line of result | The headline figure it produced, so query and table can be matched without re-running |
| The query | Verbatim |

The canonical entries, in document order. Omit the ones an experiment does not need; never renumber or rename them.

| Label | Populates |
|---|---|
| `Audience build SQL` | 0.3, all five rows |
| `Base rate — <KPI name>` | 0.4, and `p` for 0.5 |
| `Funnel — marketing` | 0.4 marketing funnel |
| `Funnel — product` | 0.4 product funnel |
| `MDE calculation` | 0.5 — the `scripts/mde.py` invocation, not SQL |
| `Rate table` | 0.6 Block 1 — `scripts/roi_inputs.sql` Blocks A, B, C |
| `CAC inputs` | 0.6 — `roi_inputs.sql` Block F |
| `LTV/CAC assembly` | 0.6 — `roi_inputs.sql` Block G |
| `Value of the target action` | 0.6, the cohort comparison |
| `Retention curve` | 0.6 |
| `Persistence bands` | 0.6 |
| `Contribution profit by spend band` | 0.6 Block 4 |
| `LTV ladder` | 0.6 — the cohort curve by `MONTH_ON_BOOK`, and the donor brand if the shape was borrowed |
| `Finance model parse` | 0.6 Block 5 — only if a model was cross-checked |
| `Prior experiment check` | The `EXPOSURES` overlap and precedent check |

Five rules:

1. **Verbatim as run, not tidied.** A cleaned-up query is a different query, and the reviewer is checking the one that produced the number. Keep the `LIMIT`, the commented-out line, the awkward CTE.
2. **Lineage is how the number was produced, not SQL only.** A `mde.py` command line, an xlsx parse, a Statsig console lookup each get an entry. A section whose figure came from a non-SQL step is the one most likely to be wrong and least likely to be checked.
3. **A query that failed or was never run gets an entry saying so.** That is what makes the degraded path auditable rather than invisible — an absent entry reads as an absent query, not as a blocked one.
4. **No account identifiers, customer data or PII.** Same rule as the ticket. Aggregates and predicates only; a `where product_account_uuid in (...)` list does not go in a shared doc.
5. **Write each entry as its query runs, not in a pass at the end.** A run that dies partway should leave the lineage for the work it finished.

If a number in the doc has no entry, either query it or remove the number. An unsourced figure in a gate document is worse than a gap, because a gap is visible.

### Appendix C — Definitions

**This is where the body's exposition goes.** It exists because the alternative is worse: a cohort definition that has nowhere to live gets written into 0.4, where it crowds out the finding. Appendix C gives that material a home so the body can lose it without losing it.

**It answers "what was counted", where Appendix B answers "how".** The two are complementary and a reviewer uses them together — C to agree the population is the right one, B to check the SQL built it. Keep them separate. A definition with a query pasted under it belongs in B; a query entry that explains the audience predicate belongs in C.

**It is collapsed, and like Appendix B it does not count against the 1–2 page budget.** Outer toggle, one nested toggle per definition, titled by the term being defined. The default view is a list of terms.

````
## Appendix C — Definitions

<toggle>
What each figure in this document counts — DS reference

<toggle>
The audience predicate

*(one or two sentences, and the measurement that confirms it)*
</toggle>

<toggle>
`p` — the organic base rate cohort

*(cohort, anchor, window, grain, filters, n)*
</toggle>
</toggle>
````

The canonical entries. Omit what an experiment does not need; do not invent new ones to hold prose that should simply be cut.

| Entry | Holds |
|---|---|
| `The audience predicate` | What the stated condition resolves to, and the measurement that confirms it. The CBH single-conversion-date finding is this entry |
| `Brand scope` | `MERCHANT_COMBNAME` vs `MERCHANT_SHORTNAME`, which banners are in, and the reconciliation to the requester's stated size |
| `N — the recommended target` | Which channel it is, which gates were applied, and why it is not a sum |
| `p — the organic base rate cohort` | Cohort, anchor, window, grain, filters, n. Plus the reconciliation to the unfiltered cut |
| `The combined funnel` | Account grain not message grain, both Braze feeds, which denominator, and whether the stages nest |
| `The registered MDE target` | Which target was registered and why the 1pp default was not the binding constraint. At a 0.7366% base rate a 1pp absolute change is a 136% relative lift, so the default is met at every arm count and says nothing — the registered doubling is the operative figure. Also the maximum arm count, and why fewer are recommended |
| `Offer archetype and cost basis` | Which archetype, what the cost basis is, and what the counterfactual is |
| `The LTV ladder` | What each horizon is measured on, which months are donor shape, and the donor brand |
| `Retrospective cohort caveats` | Survivorship bias and the as-of date of every attribute, which apply to any historical cohort |

Three rules:

1. **A definition is two or three sentences.** If it needs more, the thing being defined is too complicated to be a Phase 0 input and that is itself the finding.
2. **Every number in a definition is also in Appendix B.** The definition says the cohort is n = 206,910; the lineage entry shows the query that returned it. They must agree.
3. **Do not move a finding here to shorten the body.** Appendix C is for what was counted. A result, a limitation on a result, or a gap stays in the body however long the section runs. Burying a limitation in a collapsed appendix is how a gate document misleads.

## The ticket

**One Linear issue. Not two.** The go/no-go decision is recorded on this same issue rather than a separate gate ticket.

`Phase 0 — DS feasibility review` · team `DS` (Imprint › Data › Data Science) · assignee **Neil Bhatt** · labels `experiment-process`.

The description should link the Phase 0 doc and its database row, state what was filled and what was left empty, and ask for five things specifically:

1. Validate the audience funnel logic in 0.3 against the suppression gates and eligibility criteria actually in force.
2. Confirm the KPI selection in 0.2 — Primary, Secondary and Guardrail — and whether the Primary is correctly instrumented in Statsig.
3. Check the base rate and both funnels in 0.4, and confirm whether the failure rate is elevated.
4. Verify the variant count and MDE in 0.5, including whether the recommended K is right rather than merely feasible.
5. Challenge the assumption chain and the causal status of 0.6, including which `Expected Lift` cells the design can actually confirm.

Lead with whichever finding most threatens the experiment, rather than listing the items in order. This is a review **and revise** ticket: DS is Responsible for Phase 0.

Close the description with the decision instruction: record the outcome by setting the `Gate decision` label to `go`, `conditional-go`, or `no-go`. Closing the issue without that label reads as pending. The skill never sets that label itself.
