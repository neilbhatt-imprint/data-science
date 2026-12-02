# Writing style — house standard

Imprint's CTO, Will Larson, has written the standard down. Follow it. This file records what he wrote, the patterns his own documents actually use, and how both map onto a Phase 0 doc.

**Sources, read 2026-11-05:** the 38 documents he owns in the [Tech Org Decision Log](https://app.notion.com/p/200f9f8a63da80398b4ee40216dee5df), five of them in full — [We optimize documents for human readers](https://app.notion.com/p/3d8f9f8a63da80a29751cc93d7586659), [Tech Roadmap: 2027](https://app.notion.com/p/3bbf9f8a63da80bc9ebddaeb176b9aa2), [How we review PRs](https://app.notion.com/p/3f8f9f8a63da80f7b06bf04e06296252), [Imprint Reliability (2026Q1)](https://app.notion.com/p/2fcf9f8a63da801094eecacea8cc18b8), [Imprint's Technical Product Pillars](https://app.notion.com/p/340f9f8a63da80d2a01befbe4fbfae94) — plus his public writing at [lethain.com](https://lethain.com).

## The five signals, in his words

From *We optimize documents for human readers*, these are the stated marks of good writing, and "absence of these signals is often a signal of bad writing":

1. **SCQA** — Situation, Complication, Question, Answer. See [Presenting to executives](https://lethain.com/present-to-executives/).
2. **Brief** — "effectively nothing we write should be >3 pages long."
3. **Clarity** — "it's clear what the proposal is, and that proposal is at the very top."
4. **Internal consistency** — "does not change its mind or waver."
5. **References over repetition** — "highly referenced to other materials, rather than repeating."

Phase 0's 1–2 page budget is tighter than his 3-page ceiling. Keep the tighter one.

## Structure

**The answer goes first.** *How we review PRs* opens with `## Decision` before any evidence — it was still a placeholder when drafted, and it was still the first heading. Phase 0 inverts this only for the gate, which the agent never fills; everything else leads with its conclusion.

**Section headers are the reader's question, not a topic label.** Observed: "Where we are today?", "How do we measure success?", "What is this?", and mid-document, "So… what are our options?" Compare a non-Will doc in the same workspace that prefixes every section with "Purpose:" — that is the pattern to avoid.

**Titles are a claim or a question, never a subject.** His decision docs are named as the decision stated flatly — "We make and debate decisions in public channels", "The implementing team mostly owns projects end-to-end", "Github repositories are owned by teams and automatically merge dependabot changes" — or as the question the reader arrived with: "What technology decisions can I make without approval?", "When do you need design signoff to ship?"

**The recurring skeleton** across his docs: situation with numbers → the complication → the question stated explicitly → approach as dated, owned actions → how we measure success.

**Every action carries a date and an owner.** *Imprint Reliability* brackets each one — `[Feb 9th]`, `[Feb 16th]`, `[Q1/Q2]`, or ✅ when already done. *How we review PRs* tags each by actor: `[Human]`, `[Automated]`, `[Agent]`. An approach item with neither a date nor an owner is not an approach.

## Evidence

**Numbers come with a before, an after, and the multiple.** "From about 2.5 PRs/week per engineer to 9.3 PRs/week per engineer. That is a ~4x improvement." "From 35 minutes up to 77 minutes." "Incidents are down 42%, and critical incidents are down 75% half-over-half."

**Link the source of every metric.** His metrics carry Datadog and incident.io links inline. In Phase 0 the equivalent is Appendix B: every number traces to the query that produced it.

**Name the specific thing.** Not "a partner" but Crate & Barrel. Not "some teams" but Lending Platform and Payments. Not "an incident" but the incident channel, linked. Not "a few engineers" but "5 engineers who are averaging over 20 PRs/week over the last 12 weeks (so not e.g. a short-term spike)."

**Give the mechanism, not the label.** "In-Store Applications V2 merged 2 distinct problems (transient magic links for auth; in-store associate referral tracking) that solved neither because it only retained referral data for 10 minutes." The parenthetical and the "because" clause are doing the work.

## How he argues

These five moves recur, and all five belong in a Phase 0 doc.

**Refuse a false tradeoff outright.** "Quality and velocity rise in tandem, not in opposition. The idea that there is a tradeoff between quality is a false tradeoff." Then the proof: "Imprint very literally has gained both in tandem over the course of 2026."

**Refuse a bad comparison rather than answering it.** From *Tech Roadmap 2027*: "Is support Authorized Users more valuable than launching Choice Hotels? Framing conversations that way will unintentionally entirely defund our focus on members and existing partners, so we don't do it."

**Pre-empt the misreading in the same breath.** "This resource allocation does not apply uniformly across all teams… That is expected, appropriate, and not a bug in allocation." And: "Changing how we review does **not** mean we do less teaching and learning, it just shifts the altitude."

**Say what the document is not doing.** "We're not trying to assign particular months onto any given task."

**Name the signal that would mean this is going wrong.** "The signal for concern is that any given team is persistently 'captured' by any given sort of investment over prolonged period of time."

**Record having been wrong, by name.** "I've previously viewed this as extraneous, but #inc-3897 … has highlighted that these are *real*, meaningful errors to solve." This is how a correction reads: the new evidence, the changed conclusion, no apology and no narration.

## Voice

| Use | For |
|---|---|
| **"I think"** | A judgment call. "The top of the line is, I think, pretty high." |
| **"We will"** | A commitment with a date. "We will operate against these measures, reviewing them weekly." |
| **Flat declarative** | A measured fact. No hedge ever attaches to a number. |

**Hedge the opinion, never the data.** His blog hedges freely on views — "a lightly controversial view", and he closes by saying he is not trying to convince anyone. His decision docs do not hedge on the decision or the measurement. A Phase 0 doc is the second kind.

**Be blunt about your own side's failures, without blame.** "Our Crate & Barrel release was marred by numerous conceptual and implementation errors." Then the specifics. No one is named as at fault; the errors are categorised instead.

**Credit people for ideas.** "As X and Y both mentioned in early discussions iterations of this RFC…"

**Catch your own jargon.** "…rewrite the key (I want to say 'load bearing', but I won't) sections." If a term is doing less work than it sounds like, drop it.

## You own every word, including the ones a model wrote

This is the part of the standard that applies most directly to this skill, and it is not optional.

> "You are wholly responsible for the quality of every word in documents you share, even if an AI participates in its creation. If 'the AI' makes an error in the proposal, then you have made that error, that error reflects directly on your thinking, and that error is actively confusing your colleagues."

He calls the failure mode the **[agentic passive voice](https://lethain.com/agentic-passive-voice/)** — "where we say the AI did something, but actually, it's something that we did, not the AI."

Two consequences for a Phase 0 draft:

- **The doc must not read as model-written.** His bar: of a document he suspected was partly AI-drafted, "I *think* this was partially written by AI, but I'm not actually sure: that's the mark of a good AI written document."
- **The draft is a draft.** His own workflow is to "draft the document in separate private draft, identify pieces to pull over, pull together into the desired flow of the document, and rewrite the key sections to make them fit together cleanly." A Phase 0 run produces the raw material; the DS reviewer named on the ticket is accountable for every number in it. Say that plainly in the ticket rather than implying the doc is finished.

Never write that the skill, the agent, or the model produced a figure. State the figure and its source.

## Reconciling one rule

SKILL.md bans "trailing em-dash commentary." That ban is about the author's aside — "Payback is 15 months — not the 27 months a gross cost implies." It is **not** a ban on the em-dash itself, which is his standard device for attaching a mechanism to a bold label:

> **[Automated] CI/CD mechanism that labels PRs as `small-change`** — this will be a combination of several factors, but generally a pull request with no migrations, passing verification mechanisms, <1,000 non-scaffolding LoC…

Bold claim, em-dash, how it works. Keep that. Cut the em-dash that adds a feeling.

## The reference document

**[CBH — Off-Merchant Spend Bonus (Converted, Never Transacted)](https://app.notion.com/p/407f9f8a63da815a8287c5cc4adb807c) is the tone and quality standard.** Read it before drafting. Where this file and that document disagree, the document wins and this file is the bug.

What to copy from it:

- **Every body sentence is a measurement.** "222,884 converted CBH accounts have never made a purchase." "Each produces \$0.874 of contribution profit per month." No sentence characterises a number that a number could state.
- **The lead sentence of each section is the answer, as a figure.** 0.6 opens "The campaign returns 2.25x over three years and 2.43x over five: \$167,732 of incremental contribution profit against \$74,490 of reward cost." A GM reads that line and knows the shape of the deal.
- **Tables carry the argument.** The body is leads and tables. The reasoning lives in which tables sit next to each other, not in prose joining them.
- **Provenance rides in a `Basis` column**, not in a sentence above the table.
- **No callouts.** The only ones in the finished doc are template furniture: the state block, Purpose, and the gate.
- **Three appendices, all collapsed.** A: MDE formulas, untouched. B: every query verbatim. C: what each figure counts and why the method is what it is.

## Tone — state measurements, draw no conclusions

**A Phase 0 doc reports. The gate concludes, and a human writes the gate.** A doc that concludes has pre-empted the decision it exists to inform. This is the rule most often broken, because breaking it reads as insight.

**The failure is a sentence that characterises a number rather than stating it.** It is hard to spot because it carries no obvious opinion word:

| Characterisation | Measurement |
|---|---|
| "They rarely start on their own." | "Over 90 days with no campaign running, 0.784% made an off-merchant purchase." |
| "An account that crosses into off-merchant spending is worth a great deal more." | "An off-merchant purchaser accumulates \$162.30 over twelve months. One that never purchases accumulates −\$3.83." |
| "They generate almost nothing." | "Each produces \$0.874 of contribution profit per month." |
| "Value is not the problem. Cost is." | "A reactivated account produces \$19.08 over twelve months. 85.0% of reward spend goes to accounts that reactivate without the offer." |
| "A near-null is the precedent, not a win." | "Two experiments on the same feature set were killed: +2.1pp at p=0.10, and flat." |
| "Email is the binding constraint." | "9,390 of 16,730 dormant accounts are email-reachable." |
| "The shape of the book is what makes this urgent." | Delete. The closure counts that follow already say it. |
| "That is the single most important fact in this section." | Delete. |

**The test: strike every clause with no number, no name, no date and no owner in it. What survives was a fact.**

Arithmetic comparisons are measurements and stay — "2.25x", "21x the detectable change", "a four-fold gap". What goes is the adjective telling the reader what the arithmetic means.

**One consequence for Larson's five argument moves.** Refusing a false tradeoff, pre-empting a misreading, naming the signal that means this is going wrong — all five are *his* moves in *his* decision documents, where he is the decision-maker. In a Phase 0 doc he is not; the GM is. So those moves belong in the Linear ticket and in conversation, not in the body of a gate input. The doc's job is to make the decision easy to reach, not to reach it.

## Where exposition goes

"References over repetition" has a specific mechanism here, and it is the second-most-broken rule. **A section is a lead measurement and its tables.**

| What it is | Where it goes |
|---|---|
| What a figure counts — cohort, anchor, window, grain, predicate, scope, a reconciliation between two cuts | `Appendix C — Definitions` |
| Why the method is what it is — this donor, this target, this basis, this guardrail | `Appendix C — Definitions` |
| How a figure was produced — the query, the timestamp, the sensitivity and retention tables | `Appendix B — Data Lineage` |
| A sentence telling another section how to use this one | Deleted |
| A conclusion or a ranking of findings | Deleted |

This is not a brevity trick. Larson's bar is that a reader knows what to decide in under five minutes without asking where a number came from — so the derivation must exist somewhere they can open. The failure mode is leaving it inline, where it reads as rigour and costs the reader the decision.

**Provenance is not exempt.** "Months 12–36 are donor shape" and "HEBCM is the donor because it is the closest vertical" both describe how a figure was built, so both go to Appendix C. What stops a reader mistaking a projection for a measurement is a `Basis` column.

## Sentence-level rules

1. **One fact per sentence.** Short and declarative.
2. **Never reference the draft, the process, or a prior version.** No "this run", "as drafted", "my earlier figure". State what is true now.
3. **No stacked hedges.** One caveat, stated once, in its own sentence.
4. **Say what is missing in one line**, with who supplies it. "Push reachability not available. Braze Ops to supply."
5. **No trailing em-dash commentary.** Bold claim, em-dash, mechanism is the house pattern. Bold claim, em-dash, feeling is not.

## Mapping onto Phase 0

| Section | What the standard asks for |
|---|---|
| 0.1 Problem Statement | The Situation and Complication of SCQA, with the numbers that make it real. Name the partner, the audience, the date. |
| 0.2 Hypothesis | The Question, stated once. The template's frame already enforces this. |
| 0.3 / 0.4 | Situation evidence. Every figure linked to its Appendix B query, email and app sized separately, gaps named with an owner. **The cohort definition, the grain and the predicate go to Appendix C** — the body gets the rate and the table. |
| 0.5 Variants and MDE | The detectable change, the runtime, and the recommendation. If no K meets the target, the table says `No` and 0.7 carries it — do not soften it, and do not argue it. |
| 0.6 Expected ROI | The campaign-level incremental ratio as the lead figure, then the inputs table and the two ROI tables. Never the per-account gross ratio as the headline. Method and archetype reasoning → Appendix C. |
| 0.7 Feasibility | Status facts in the template's own vocabulary. `Marginal` when it is marginal. |
| The ticket | The reader's question answered first, then the three findings, each with a date and an owner. |

## The test

Would Will read this document and know what to decide, in under five minutes, without asking where a number came from?

Two checks, run against every section:

1. **Strike every clause with no number, no name, no date and no owner.** What survives was a fact. What collapses was a conclusion, a characterisation, or a definition — and each of those has a destination.
2. **Is the remaining text a lead measurement and tables?** If there is a callout, a subsection heading inside 0.6, or a sentence interpreting a row, it is not finished.

The goal is a document a GM can decide from and a reviewer can check. The argument is in the arrangement of the measurements, not in prose connecting them.
