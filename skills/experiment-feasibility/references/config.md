# Configuration — routing, assignment, and decision encoding

Ops owns this file. Change routing here; do not edit the logic in SKILL.md or [phase-0.md](phase-0.md).

IDs verified against the `imprint` Linear workspace and the `default` Snowflake connection on 2026-10-28. Re-verify with `list_teams` / `list_users` / `list_issue_labels` before trusting a stale ID.

## Scope

**Phase 0 only.** One Linear project, one milestone, one issue. Phases 1–5 are out of scope; when the Phase 0 gate records a decision, report and stop.

## Linear structure

One **project** per experiment, named `[Partner] — [Intervention]`.

**Never create an initiative.** The workspace has a partner-marketing initiative layer with a strict convention — `[KROG] Kroger Marketing | Post Launch - Campaign + Marketing Efforts`, `[HYV] Partner Launch: Marketing`, `[ALBS] Launch - Marketing`, plus phase sub-initiatives like `[KROG] Phase 2 | Winback`. Find the partner's existing marketing initiative with `list_initiatives` and attach the project to it. If none exists, say so and ask the GM to create it rather than guessing the bracket code.

One milestone: `Phase 0 — Feasibility` (`save_milestone`). Create no others — empty milestones make a project look stalled.

## The single issue

| Field | Value |
|---|---|
| Title | `Phase 0 — DS feasibility review` |
| Team | Imprint › Data › Data Science — key `DS`, id `f1f172b3-835e-4e1f-b354-97ffbf6517b2` |
| Assignee | **Neil Bhatt** — id `656ccfa9-cea9-4f00-ad56-6845c253e2b2`, neil.bhatt@imprint.co |
| Milestone | `Phase 0 — Feasibility` |
| Labels | `experiment-process` |

Match on the exact title for idempotency. The go/no-go decision is recorded on **this** issue — there is no separate gate ticket.

Other teams, for when later phases are built: `MAR` Marketing (`80d46c14-29b0-4c11-b760-894917f74446`), `GRO` Growth PMM+LCM (`336a07b1-bd5f-4504-9f18-324922197c67`), `BRA` Braze Ops (`99aea017-d867-4244-9628-7f4f2cb2ccd8`), `DES` Design (`727725d9-8202-40c2-9ce7-fb9b77711401`), `LGL` Legal (`f87c1dcf-607a-4db3-a464-cb93cfe13193`), `FIN` Finance (`1d682d13-4c5b-4a14-b1e0-f2227cedb087`), `RIS` Risk (`909122c7-29ac-4ba5-b8bd-40e37947ac1d`). Product/Eng routes by surface: `ACQ` (`329451af-21df-4cf0-8d67-99e10aeb983e`), `MEX` (`8365d8eb-997e-40cf-b643-369b45b7f092`), `REW` (`e31b11e9-2933-4d88-a410-5cff6c673dfd`).

## Tracking label

`experiment-process` — flat workspace label marking issues this skill owns. Never modify an issue in the project that lacks it. Follows the existing `PRJ: Clawback Unearned Rewards` precedent.

## Notion

| Artifact | ID |
|---|---|
| **Destination database** — every created doc is a row here | `collection://c072c4ad-d25d-4266-8cc7-8405bc2903da` |
| Destination database page / "All ideas" view | `574f8efc-a9eb-4ff3-8b84-70866bc6534b` / `view://d317e8b3-46c4-4a95-821f-a081c9037c78` |
| Phase 0 body template (apply, do not duplicate) | `406f9f8a-63da-8088-bcab-df0b7fa3f3cf` |
| KPI Library data source | `collection://b15444f8-3562-4eeb-98ba-716a144b0ed3` |
| KPI Library — By KPI Category view | `view://406f9f8a-63da-81a6-9edc-000c329c7f3d` |
| KPI Library — By Product Feature view | `view://406f9f8a-63da-8151-bd8a-000ccc7db6fb` |
| Full canonical process (context only) | `3d5f9f8a-63da-8016-be83-df4cb5ac3f22` |

Never create a Phase 0 doc as a loose page. It is always a row in the destination database, so the "All ideas" view stays a complete portfolio.

### Database properties

| Property | Type | Who sets it |
|---|---|---|
| `Name` | title | Skill, at creation: `[Partner] — [Intervention]` |
| `Primary KPI` | text | Skill, from the KPI Library selection — the Primary only, verbatim library title |
| `Go / No-go decision` | select: `Pending` / `Go` / `No-go` | Skill sets `Pending` at creation. **A human sets Go or No-go.** |
| `Doc link` | url | Leave empty. It is for ideas housed elsewhere; here the page body *is* the doc. |
| `Product category` | select:`LTO`, `Payments`,`Member Experience`,`Rewards`,`Marketing`,`Spend Engagement`,`Other` |
**Product category depends on what part of the business it touches, LTO stands for limited time offers. 

## The gate

Everything about recording and reading the Go / No-Go lives here. The rule that the agent never makes the decision is in `SKILL.md`; this section is the mechanics.

### Where a decision is resolved from

The decision now has two possible homes: this database's `Go / No-go decision` property, and the Linear `Gate decision` label. Resolve them with these rules, in order:

1. **If both are set and they disagree — stop.** Report the conflict with both values and both links, advance nothing, and change neither. A contradictory gate is a human problem.
2. **If exactly one is set, it counts.** The GM may reasonably decide in either tool; refusing a decision because it landed in the other one would just strand the experiment.
3. **A `Go` counts only if the DS review issue is closed.** A Go recorded while the review is still open is an out-of-order approval — report it and ask the GM to confirm before drafting anything downstream. A `No-go` is terminal regardless of review state.
4. **Neither set, or `Pending` with no label — pending.** This is the normal state after a first run.

The skill never writes `Go` or `No-go` into either store. It may write `Pending` at creation, and it mirrors a recorded decision into the page-body gate section (see [phase-0.md](phase-0.md)). Mirroring runs **Linear label → Notion property → page body**, never the reverse, so one direction of copy is the only direction.

### Decision encoding

Create a **singleSelect label group** named `Gate decision` with children `go`, `conditional-go`, `no-go`. SingleSelect is what makes this safe — Linear enforces at most one child per issue, so an issue cannot be both `go` and `no-go`. This matches the workspace's existing convention for `Issue type`, `Category`, `Pod/Team`, and `Reporting Bank`.

Create with `create_issue_label` (group first, then children with `parent: "Gate decision"`). Check `list_issue_labels` with `includeGroups: true` first — the group may already exist, and a retired label carries `retiredAt` and cannot be applied.

| Gate outcome | Encoding |
|---|---|
| Go | `Gate decision: go` |
| Conditional Go | `Gate decision: conditional-go`, conditions in the description under `## Conditions` |
| No-Go | `Gate decision: no-go` |
| Still pending | **no `Gate decision` label**, whatever the status says |

A closed issue with no `Gate decision` label is **pending** — someone closed it without recording a decision. Report it as a defect and ask for the label. Never infer which way they meant it.

### Status is not a decision

Statuses are defined **per team** and diverge in a way that silently corrupts gates:

| Team | Blocked-ish status | Linear type |
|---|---|---|
| `DS` | `Blocked` | `started` |
| `MAR`, `GRO` | `Blocked / Needs More Info` | **`canceled`** |

On Marketing teams a blocked ticket carries a **canceled-type** status. Any rule of the form "canceled type means rejected" turns an approver asking a clarifying question into a recorded No-Go. Spellings differ too (`To do` on `DS`, `Todo` on `MAR`/`GRO`).

`DS` statuses: Triage, Backlog, Parking lot, Refining, To do, In Progress, In Review, Blocked, Done, Canceled, Duplicate.

**Never read a gate decision from status, status type, or status name.** Read the label group below and nothing else. Status is advisory context for the report only.

## Skill dependencies

Declare these in `plugin.json` on publish so they install alongside:

| Skill | Source | Scope |
|---|---|---|
| `data-onboarding-snowflake` | `data-onboarding@imprint-skills` | user — installed |
| `marketing-audience-query` | **vendored at `vendor-marketing-audience-query/`** | none — travels with this skill |
| `ab-readout` | `ab-readout@imprint-skills` | not needed until Phase 4 |

`marketing-audience-query` **was** project-scoped, so it did not auto-load when Phase 0 ran from outside that directory. It is now vendored at `vendor-marketing-audience-query/` and travels with this skill, so there is no external path to resolve. Provenance: copied 2026-11-05 from the `.claude/` copy rather than the `.agents/` one, because the two had diverged.

Two other files are vendored for the same reason — the skill referenced them by a path only one machine could read:

| Vendored file | Replaces | Correction applied on the way in |
|---|---|---|
| `scripts/brand_msg_taxonomy.sql` | `~/work/sql/_brand.sql` | Unions Braze v1 and v2; the original read v1 only and left 236 programs unclassified |
| `vendor-marketing-audience-query/` | the project-scoped skill | None — verbatim copy |

Re-sync all three deliberately rather than letting them drift, and carry the Braze corrections in [braze-sources.md](braze-sources.md) upstream when someone owns that.

## Snowflake

- Connection name is **`default`**, not `Imprint`. Set `SNOW_CONNECTION=default` if using `snowflake-safe-query`.
- House query rules come from `data-onboarding-snowflake`: `READER_WH`, `LIMIT` while exploring, `is_test_account = false`, no `DELETE`/`UPDATE` without `WHERE`.
- Partner is **not** `ISSUER_PROGRAM_ID` — that column is empty across all 2.38M rows of `MRT_PUBLIC__DIM_PRODUCT_ACCOUNTS`. Join `MRT_PUBLIC__DIM_PRODUCTS` and use the brand convention from `marketing-audience-query` (`MERCHANT_COMBNAME` vs `MERCHANT_SHORTNAME`; `KROG` spans 19 banners).
- Account-wide discovery (`SHOW ... IN ACCOUNT`) exceeds a 120s timeout. Scope to named databases.
- **Read-only throughout. No `CREATE` privilege is required or requested.** A Phase 0 analysis informs a go/no-go, so it must not leave standing tables behind for an idea that may be killed at the gate.
- `EDW_FEATURES_PRD` `__MONTHLY` sources are dbt **views**; each scan recomputes them at ~2 min irrespective of audience size. Anchor to `last_day(dateadd('month',-1,current_date))`, since the current-month row is partial.
- `scripts/eda_readonly.py` is parked, not deleted. It produces the attribute EDA (coverage, continuous summary, banded distributions, CP deciles, geography) if that is ever wanted again.
- Role `GENERAL_READER_ROLE`, warehouse `READER_WH`, key-pair auth from `~/.snowflake/config.toml`.
- `SNOWFLAKE.ACCOUNT_USAGE` is **not** granted — discover objects with `SHOW ... IN ACCOUNT` or a database's `INFORMATION_SCHEMA`.
- Statsig catalog: `CONSUMER_PRD.STATSIG` · assignment: `CONSUMER_PRD.EXPERIMENT.EXPOSURES` · base rates: `EDW_PRD.MARTS`.
- The Statsig event tables are **not** a base-rate source. See [kpi-selection.md](kpi-selection.md).
