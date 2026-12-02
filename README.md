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
