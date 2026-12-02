# data-science

Data science work for the Imprint data team, including shared Claude Code skills.

## Layout

| Path | What it holds |
|---|---|
| `skills/` | Claude Code skills, one directory per skill. Copy a skill into `~/.claude/skills/` to use it locally. |

## Using a skill

Each skill is a self-contained directory with a `SKILL.md` at its root. To install one:

```bash
cp -R skills/<skill-name> ~/.claude/skills/
```

Restart Claude Code (or start a new session) and the skill becomes available.

## Skills

### `experiment-feasibility`

Drives one marketing experiment through **Phase 0** of the canonical Experiment &
Intervention process: KPI selection from the KPI Library, audience sizing and base rate
from Snowflake, testable variants and MDE, 3-year and 5-year LTV and ROI, ending at the
Go / No-Go gate. Creates a single Linear review ticket for Data Science.

Phase 0 is **read-only against Snowflake** — it requires no `CREATE` privilege and leaves
no standing tables behind.

```bash
cp -R skills/experiment-feasibility ~/.claude/skills/
```

**Prerequisites**

| Requirement | Why |
|---|---|
| Snowflake access — role `GENERAL_READER_ROLE`, warehouse `READER_WH`, key-pair auth via `~/.snowflake/config.toml` | audience sizing, base rates, ROI inputs |
| Connection named `default` (`SNOW_CONNECTION=default`) | the SQL and `scripts/eda_readonly.py` assume it |
| Notion read + write | the Phase 0 doc and the KPI Library |
| Linear read + write | the review ticket and the gate label |
| `data-onboarding-snowflake` skill (`data-onboarding@imprint-skills`, user scope) | house Snowflake conventions this skill deliberately does not restate |

`marketing-audience-query` is **vendored** at `vendor-marketing-audience-query/`, so it
travels with the skill and needs no separate install. Upstream remains the source of truth
for general audience work — reconcile rather than forking further if they diverge.

The Python scripts (`scripts/mde.py`, `scripts/eda_readonly.py`) are standard library only;
there is nothing to `pip install`.

Routing, Linear/Notion IDs and gate mechanics live in
[`references/config.md`](skills/experiment-feasibility/references/config.md) — update that
file rather than the logic in `SKILL.md` if assignment or routing changes.
