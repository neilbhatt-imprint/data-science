---
name: experiment-feasibility
description: Draft Phase 0 of the canonical Experiment & Intervention process for a marketing experiment — suggest KPIs from the KPI Library, size the audience and base rate from Snowflake, compute testable variants and MDE, and build a 3-year and 5-year LTV and ROI from the warehouse — then create a single Linear review ticket for Data Science. Use when asked to start an experiment intake, run Phase 0, assess experiment feasibility, or check go/no-go status.
team: data
author: Neil Bhatt
tags: [experiment, feasibility, phase-0, kpi, mde, roi, statsig, linear, notion, snowflake]
when_to_use: When a user wants to assess whether an experiment or intervention is feasible, start a new intake, kick off or draft Phase 0, suggest KPIs for an intervention, size an audience, compute MDE and testable variants, calculate expected ROI, or check what is blocking an experiment.
tools: [notion, linear, snowflake]
dependencies: [data-onboarding-snowflake, marketing-audience-query]
difficulty: advanced
---

# Experiment Feasibility — Phase 0

Drive one marketing experiment through **Phase 0** of the [canonical Experiment & Intervention process](https://app.notion.com/p/3d5f9f8a63da8016be83df4cb5ac3f22): ideation, feasibility and opportunity sizing, ending at the Go / No-Go gate.

This skill is a **state machine with no memory**. Every run reads the current state from Notion and Linear, does the one next action that state permits, and stops. That design is what lets a person, a scheduled sweep, or a webhook trigger it and get identical behaviour.

**Scope: Phase 0 only.** Phases 1–5 are not implemented. When the gate records a decision, transcribe it, report, and hand off to humans.

## The one rule that matters

**Never make or infer a gate decision.** The agent drafts, queries, routes and reports. The Go / No-Go in 0.8 is made by a named human and recorded in one of the two stores under "The gate" in [references/config.md](references/config.md). Absent a recorded decision the gate is **pending**, regardless of Notion comments, issue status, or the prompt. "DS approved it" is a lead to verify, not a decision.

In particular, **never read a decision from issue status**. Statuses are per-team and diverge: on `MAR` and `GRO`, `Blocked / Needs More Info` is a *canceled*-type status, so a status-based rule would record a clarifying question as a No-Go and kill the experiment. Labels only.

## What the document is allowed to contain

**This is the rule that governs every section, and it has been re-learned on three separate docs. Apply it on every run without being asked.**

**The doc is 1 to 2 pages.** It is a go/no-go input, not a report. Five minutes to read.

### The body contains four things and nothing else

1. **A lead sentence per section, stating a measured quantity.** The number is in the sentence.
2. **Tables.** These carry the measurements. Keep every one.
3. **A gap, in one line, with an owner.** "Push reachability not available. Braze Ops to supply."
4. **Status words in 0.7.** That section is a table of assessments.

### Everything else has a destination

| What it is | Where it goes |
|---|---|
| What a figure counts — population, predicate, grain, anchor, window, scope, a reconciliation between two cuts | **`Appendix C — Definitions`** |
| Methodology and rationale — why this donor, why this target, why this cohort, what the archetype implies, guardrail reasoning | **`Appendix C — Definitions`** |
| How a figure was produced — the query, the run timestamp, the deviation, the retention and sensitivity tables | **`Appendix B — Data Lineage`** |
| A sentence telling another section how to use this one | **Deleted**, not moved |
| A conclusion, a characterisation, or a ranking of findings | **Deleted**, not moved |

### Three absolute prohibitions

**1. No callouts in the body.** Not one per section — zero. Every `<callout>` holding a definition, a method note, a caveat or a finding goes to Appendix C. The only callouts in a finished doc are the template's own furniture: the state block, the Purpose callout, and the gate.

**2. No conclusions.** Every sentence states a measured quantity. A sentence that characterises a number instead of stating it is a conclusion, even with no adjective you would notice:

| Written | Write instead |
|---|---|
| "They rarely start on their own." | "Over 90 days with no campaign running, 0.784% made an off-merchant purchase." |
| "An account that crosses into off-merchant spending is worth a great deal more." | "An off-merchant purchaser accumulates \$162.30 over twelve months. One that never purchases accumulates −\$3.83." |
| "They generate almost nothing." | "Each produces \$0.874 of contribution profit per month." |
| "Value is not the problem. Cost is." | "A reactivated account produces \$19.08 over twelve months. 85.0% of reward spend goes to accounts that reactivate without the offer." |
| "A near-null is the precedent, not a win." | "Two experiments on the same feature set were killed: +2.1pp at p=0.10, and flat." |
| "Email is the binding constraint." | "9,390 of 16,730 dormant accounts are email-reachable." |

**The test: strike every clause containing no number, no name, no date and no owner. If the sentence still stands, it was a fact. If it collapses, it was a conclusion.** Arithmetic comparisons — "2.25x", "21x the detectable change" — are measurements and stay. The adjective that tells the reader what the arithmetic means does not.

**3. Do not interpret a table.** Publish the lead sentence and the numbers. A sentence walking the reader through a row they can read is the largest single source of length. If a figure's provenance matters, give the table a **`Basis` column** rather than a sentence.

### Per-section budget

| Section | Budget |
|---|---|
| 0.1 Problem Statement | 3 to 5 sentences, every one a measurement |
| 0.2 Hypothesis + KPI selection | The frame sentence and the KPI table. Guardrail reasoning → Appendix C |
| 0.3 Audience Sizing | The table, plus the gap line. **Omitted for acquisition** — one line saying why |
| 0.4 Base Rate and Funnel | The rate in one sentence, then **one combined funnel**, account grain throughout |
| 0.5 Variants and MDE | Planning table, variant table **with a runtime column**, two-sentence recommendation |
| 0.6 Value of the Target Action / Expected ROI | Lead sentence, archetype line, **only the inputs the archetype's expression consumes**, then the individual and total-volume ROI tables at **3-year and 5-year**. No subsection headings. **Acquisition adds incremental booked accounts at breakeven, 2x and 5x** |
| 0.7 Feasibility | The table only |
| Appendix B — Data Lineage | **Exempt.** Collapsed; every query verbatim |
| Appendix C — Definitions | **Exempt.** Collapsed; what each figure counts and why the method is what it is |

### Run this check before writing each section

- Does every sentence contain a number, a name, a date or an owner?
- Is there a callout? Move it to Appendix C.
- Is there a subsection heading inside 0.6? Remove it.
- Does any sentence say what a figure *is* rather than what it *shows*? Appendix C.
- Does any sentence point at another section or appendix? Delete it.
- Does 0.5's variant table have a runtime column?

The full rule with worked examples is under "What goes in a section, and what goes in Appendix C" in [references/phase-0.md](references/phase-0.md).

Detail a reviewer needs but a GM does not belongs in the ticket.

## Writing style

**Read [references/writing-style.md](references/writing-style.md) before drafting any section.** It is the house standard, taken from what Imprint's CTO has written down and from the patterns his own documents use. The rules below are the short version; that file carries the structure, the argument moves, the voice, and the rule that you own every word a model wrote.

**Write as a staff data scientist.** A measured figure a GM can act on beats a thorough argument they skim.

A GM or partner lead reads this document to make a decision. Write for them.

Four structural rules from the house standard, which outrank anything below if they conflict:

1. **The answer goes at the very top** of every section, and the answer is a number.
2. **SCQA** — Situation, Complication, Question, Answer — is the shape of the document.
3. **Internal consistency.** The doc does not change its mind or waver between sections. This is what the 0.4/0.7 cross-checks exist to enforce.
4. **References over repetition.** A figure appears in one place. The appendices exist so the body does not have to carry derivation.

Two rules carry most of the weight at the sentence level, and both get broken under time pressure:

- **Every number carries its unit, source and date.** "Off-merchant interchange is 2.37% of spend (measured 2026-09)." Not "interchange is roughly 2%."
- **No emotion, no opinion, no conclusions.** State the measurement. The reader draws the conclusion, and the gate records it.

The remaining sentence-level rules — one fact per sentence, no trailing em-dash commentary, no stacked hedges, never reference the draft, plain words over jargon, gaps in one line — are in [writing-style.md](references/writing-style.md) with the reasoning behind each.

**The test is whether a reviewer can check every number and a GM can decide in five minutes.** A sentence that carries no number, name, date or owner is not doing either job. The argument lives in the arrangement of the tables, not in prose connecting them.

## Authorization modes

- **Write mode:** the user asks to start, run, draft or sync an experiment. Authorizes creating the Phase 0 doc as a database row, the Linear project and its single issue, filling sections 0.1–0.7, appending and filling `Appendix B — Data Lineage` and `Appendix C — Definitions`, and updating the state block.
- **Read-only mode:** the request asks only what is blocking, for a status check, a KPI suggestion, a summary or a preview. Naming this skill selects the procedure but does not authorize writes. Do the reads, show what would be created, write nothing.

State the active mode before the first external write. Neither mode authorizes editing Appendix A, editing the template page itself, or writing a future phase's content. Appendices B and C are the skill's to write; Appendix A is not.

## Skills this builds on — load these before querying

This skill does not restate house data conventions.

| Skill | Where | Load it for |
|---|---|---|
| **`data-onboarding-snowflake`** | `data-onboarding@imprint-skills` (user scope) | House Snowflake rules: `READER_WH`, `LIMIT` while exploring, `is_test_account = false`, the canonical `dim_product_accounts` / `fct_transactions` / `dim_offer_configs` / `fct_offers` traps |
| **`marketing-audience-query`** | **`vendor-marketing-audience-query/` in this skill** | All of 0.3 and the engagement half of 0.4 |

**`marketing-audience-query` is vendored into this skill**, at `vendor-marketing-audience-query/` — its `SKILL.md`, `references/` (engagement, features, reach, tables) and `sql/` (audience base, funnel, engagement, EDA). Read it from there. It was copied from `~/work/.claude/skills/marketing-audience-query` on 2026-11-05 because that copy is **project-scoped to `~/work`** and would not load when Phase 0 runs from anywhere else. Upstream stays the source of truth for general audience work; if the two diverge, reconcile rather than forking further.

**Two corrections apply to the vendored copy and are not yet upstream.** Both concern Braze and both change numbers — see [references/braze-sources.md](references/braze-sources.md):

1. Its engagement material reads **Braze v1 only.** A second, disjoint feed carries a growing share of email since 2026-09-22. On HEBCM, v1 alone understates 90-day email reach by 7.1%, and the gap widens as the migration completes.
2. It states the Braze grain is `PRODUCT_ACCOUNT_UUID`. That holds for **v2 only**; v1 keys on `CONSUMER_UUID`.

What this skill owns, and must not re-derive: the Phase 0 document structure, the KPI Library selection, the MDE maths in `scripts/mde.py`, the audience funnel template in `scripts/audience_sizing.sql`, the gate, and the ticket.

**The skill is self-contained — everything it tells you to read ships with it.** Two things previously referenced by an absolute path on one machine are now vendored: the message-category taxonomy at [`scripts/brand_msg_taxonomy.sql`](scripts/brand_msg_taxonomy.sql), and the audience skill at `vendor-marketing-audience-query/`. The taxonomy was corrected on the way in: the original read only the v1 Braze schema, which left **236 programs (9.7%)** unclassified on both brand and category, so all four of its source CTEs now union v1 and v2. Verified 2026-11-06 — 2,431 programs classified across all twelve categories.

## Required capabilities

| Capability | Used for |
|---|---|
| Notion read + write | the Phase 0 doc and the KPI Library |
| Linear read + write (projects, milestones, issues, labels) | the gate and the review ticket |
| Snowflake read | audience sizing, base rates, Statsig catalog — under the two skills above |

If **Notion or Linear** is unavailable, stop before any write — between them they hold the gate. If **Snowflake** is unavailable, follow the degraded path in [references/phase-0.md](references/phase-0.md); do not fill the data tables with estimates.

## Where state lives

- **Notion database row** — the experiment's identity and its `Go / No-go decision` property. One row per experiment; the "All ideas" view is the portfolio.
- **Notion page body** — source of truth for content, ending in the Go / No-Go section.
- **Linear project** — the DS review ticket and the `Gate decision` label. One project, one `Phase 0 — Feasibility` milestone, one issue on team `DS` assigned to Neil Bhatt.
- **State block in the page body** — pointers only: Linear project, current phase, last run.

Treat the state block as a **cache, not truth**. Always reconcile it against the actual gate state resolved from the two stores; if it disagrees, the stores win and the block gets corrected. A missing block is a normal first run.

## Procedure

### 0. Restate the request and get it confirmed

Before any query, restate the ask as a table and have the user confirm or correct it. Arithmetic on a misread mechanic produces numbers that look measured and are wrong.

| Field | What to capture |
|---|---|
| Partner / brand | Program code, and whether the brand spans more than one (`MERCHANT_COMBNAME` vs `MERCHANT_SHORTNAME`) |
| Audience predicate | The literal condition, including any date and what the date means. **For acquisition there is no warehouse predicate** — capture the prospect file or channel plan and its volume instead, and skip 0.3 |
| Stated audience size | The requester's number, to reconcile against yours |
| Offer mechanic | Threshold, reward, **repeat limit**, and cap |
| **Offer archetype** | Spend X Get Y / acquisition / rewards-rate change / activation / dormancy winback / retention / pure messaging. **This selects the ROI method in 0.6** — the input rates are shared across archetypes but the ROI expression, the cost basis and the counterfactual are not. See the archetype table in [references/phase-0.md](references/phase-0.md). |
| Funding | Who pays — captured for routing only. **Not an ROI input:** 0.6 uses one total cost regardless of funder, because an offer is meant to benefit both parties |
| Finance LTV model | **Optional.** 0.6 builds the LTV ladder from the warehouse in SQL. If a model happens to exist, reconcile against it as a cross-check; never wait on it or treat it as a prerequisite |
| Channel | Email / push / in-app / SMS, and where the call to action lives |

For any offer, write the unit economics as a per-tranche line before computing totals. A "$20 per $200 spend, up to 5×" offer is **five $200 tranches**, so reward cost and revenue accrue together — it is not a $100 cost landing upfront. Modelling it as upfront overstates payback.

Stop and ask if the mechanic, the audience predicate, or the channel is ambiguous. Proceed on a stated assumption only for fields that do not change the arithmetic.

### 1. Resolve the experiment

Accept a Notion doc URL or database row, a Linear project URL or name, or an experiment name. If nothing was supplied, infer only from a single unambiguously active experiment in the conversation; otherwise ask.

Then decide whether this is a first run. Search Notion for an existing Phase 0 doc with this experiment's name and Linear for an existing project. **Do this before creating anything** — a rerun must never produce a second doc, channel, project or ticket. If one exists but not the other, that is a half-finished prior run: create only the missing piece, then continue.

### 2. Read current state

Read concurrently where possible:

- The Phase 0 doc in full: the state block, and which sections hold real content versus untouched template placeholders. A section still showing the gray instructional prose, bracketed placeholders, or empty table cells is **unfilled**.
- The Linear project: description, milestone, and every issue, paginating to completion. Capture the review issue's identifier, assignee, status, and any `Gate decision` label.

### 3. Route

Resolve the decision across **both** gate stores first — the Linear `Gate decision` label and the database's `Go / No-go decision` property — using the precedence rules under "The gate" in [references/config.md](references/config.md). "Pending" means no decision in either, whatever the issue status says.

| State | Action |
|---|---|
| No project / no database row | First run — follow [references/phase-0.md](references/phase-0.md) |
| Pending | **Blocked** — report that DS review is outstanding and how long, do not advance |
| **The two stores disagree** | **Stop.** Report both values with both links, change neither |
| `go` recorded, review issue still open | **Stop.** Out-of-order approval — report, ask the GM to confirm |
| `no-go` | Terminal — transcribe into the bottom gate section, report, stop |
| `go` or `conditional-go`, review closed | Transcribe, report the Phase 1 handoff, stop |

A closed issue with no decision in either store is pending **and** a defect — surface it. A `Blocked` status is pending, not rejected.

A **conditional go** carries conditions in the issue's `## Conditions`. Copy them verbatim into the gate section; they are constraints on Phase 1, not optional notes.

### 4. Act

Follow [references/phase-0.md](references/phase-0.md), which assumes steps 1–3 are done. For KPI choice and base-rate sourcing read [references/kpi-selection.md](references/kpi-selection.md) first — it is where the real constraints live. Use `scripts/mde.py` for 0.5 rather than computing normal quantiles by hand. Phase 0 is read-only throughout and needs no Snowflake write access.

**Before writing each section, run the check under "What the document is allowed to contain" above.** It is not optional and it is not a final polish — a section drafted with prose in it and cleaned up afterwards reliably keeps some. Read [references/writing-style.md](references/writing-style.md) and the reference document it names before the first section.

**Fill order is document order.** 0.5 needs the audience from 0.3 and the base rate from 0.4, and the template is numbered in that sequence. Appendix A still cites the base rate as "0.5", which is its pre-renumber location — do not follow it.

**Acquisition and activation campaigns have no audience to size, so 0.3 is omitted and 0.5 inverts.** There is no existing population to enumerate — the units arrive during the campaign. Run `scripts/mde.py` without `--audience` and it solves for the required treatment and holdout group sizes at the 1pp target instead of reporting a detectable effect. Never substitute a volume forecast for `N`: a forecast is a plan, and presenting it as an audience makes an open volume question look settled. See [references/phase-0.md](references/phase-0.md) § 0.3 and § 0.5.

### 5. Report

Report in the invoking session. There is no Slack posting — see [references/config.md](references/config.md). Keep it under 150 words:

- Experiment name, whether this run drafted Phase 0 or found it blocked.
- What was created or filled, with links; and what was deliberately left empty, with why.
- **Lead with the finding that most threatens the experiment** — an elevated funnel failure rate from 0.4, an under-powered design from 0.5, a central projection below MDE, or an unmapped Primary KPI. Do not bury it under completed sections.
- If blocked: who owes the review and for how long.
- The single next action and its owner, plus links to the doc, its database row, and the Linear issue.

Put the same finding in the ticket description — that is what the reviewer reads.

### 6. Update the state block

Set `Current Phase` and `Loop last run` to an exact timestamp with timezone. Do this last, after the section work and the report, so a crash mid-run leaves the block pointing at work still to be redone rather than work falsely marked done.

## Idempotency

Every create is conditional on a prior read proving absence. Before creating the issue, list the project's issues and match on the exact canonical title from [references/config.md](references/config.md) — not fuzzy similarity. Before creating the channel, search for the name. Before filling a section, confirm it still holds placeholder text.

When filling Notion, prefer `notion-update-page` with `command: "update_content"` over `replace_content`. Note that `update_content` fails when `old_str` matches more than once, and the template contains many identical empty table cells — so `old_str` must include enough surrounding unique context (the row label, the preceding heading) to be unique. Do **not** pass `replace_all_matches: true` to work around this; it will overwrite unrelated rows.

If a write's result is ambiguous, re-read before retrying. Never issue a second create on an ambiguous first result. If duplicates appear anyway, report both links; do not delete either without authorization.

## Out of scope

Do not attempt Phases 1–5. When the gate records a decision, report the handoff and stop. Phase 1 is the Strategic Brief, owned by GM + Partner Lead, gated on leadership and finance approval.

Also never: edit the template pages, add rows to the KPI Library, write customer data or account identifiers into Linear, set a `Gate decision` label, or modify the Planning Hub or MCT.

When Phase 4 is eventually built, its decision read should call the existing `ab-readout` skill rather than reimplementing Statsig analysis. (The canonical doc's 4.3 refers to "the ab-test skill" — the actual skill is `ab-readout`.)

## Bundled files

| File | Purpose |
|---|---|
| `references/phase-0.md` | Section-by-section fill guidance, the offer-archetype ROI table, the unit-economics blocks, the Appendix B and C specs |
| `references/config.md` | Verified Notion and Linear IDs, the gate (authority, encoding, status traps), vendoring provenance |
| `references/kpi-selection.md` | KPI Library schema, the Statsig metric-source contract, base-rate sourcing |
| `references/braze-sources.md` | Braze v1/v2 split, brand scoping, message-category benchmarks |
| `references/writing-style.md` | House writing standard |
| `scripts/mde.py` | Power and MDE calculator implementing Appendix A |
| `scripts/audience_sizing.sql` | Read-only audience funnel template |
| `scripts/roi_inputs.sql` | Every measurable ROI input, tiered by whether to trust the warehouse or Finance |
| `scripts/brand_msg_taxonomy.sql` | Canonical 12-category message taxonomy (`msg_dim`), v1 + v2 |
| `scripts/eda_readonly.py` | Read-only attribute EDA (parked) |
| `vendor-marketing-audience-query/` | Vendored copy of `marketing-audience-query` |
