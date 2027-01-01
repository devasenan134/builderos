# Workspace guide

The workspace is a folder of Markdown files. The server reads and writes it, and so do your agents.
`python3 examples/demo.py` creates a complete one to copy from.

```
workspace/
  ORG.md             who is on the team
  Projects/*.md      one note per project
  Goals/g-*.md       one file per goal
  Tasks/t-*.md       one file per task
  Live/              who is working now (written by the live reporter)
  Activity/          commits.json, optional, for commits in the activity feed
```

## ORG.md

```markdown
## Departments

| Department | Agent | Machine | Owns | Workspace |
|---|---|---|---|---|
| **Engineering** | Atlas (default) | MacBook | Apps and infrastructure | `~/code` |
| **Research** | Scout | MacBook | Reading and comparing | `~/research` |
| **Operations** | Tidy (Orca) | MacBook | Clean-up | `~/.orca/bots/tidy` |

**Coordinator:** Atlas
**Owner:** Alex
```

- **Department** must be in bold. An agent can have several rows.
- **Agent:** the id is the name in lower case, with dashes for spaces. For Hermes, use the profile's name. Mark your default Hermes profile with `(default)`; on a MacBook its id is always `hermes`.
- **Machine:** write `MacBook` for agents on your Mac. Live status matches on that word.
- **Coordinator:** the agent at the centre of the map. Optional.
- **Owner:** you. Your id is your name in lower case.
- A department called **Personal** is private: its agents are left out of live status, briefs and the activity feed. Its tasks still show on your board.

## Projects

`Projects/weather-app.md`. The file name is the project's id.

```markdown
# Weather App

**Path:** `~/code/weather-app`
**Department:** Engineering
**Status:** Beta is out
**Next step:** Fix the offline cache

- Last activity: 2027-01-15
```

`Path` lets live status work out which project an agent is in. `Last activity` decides whether a project counts as moving or stalled.

## Tasks

Create tasks in the app, or as `Tasks/t-YYYYMMDD-xxxx.md`, where `xxxx` is four characters from `0-9a-f`.

```markdown
---
title: Fix the offline cache
status: doing            # todo, doing, blocked or done
department: engineering
project: weather-app     # optional
owner: atlas             # an agent's id, or yours
goal: g-20270101-aa01    # optional
due: '2027-01-20'        # optional
updated: '2027-01-15T10:00:00-05:00'
updated_by: atlas
---
2027-01-15: Reproduced it. The cache key ignores the city.
```

Start each note with the date. The newest dated line is what the activity feed shows.
Goals use the same form in `Goals/g-YYYYMMDD-xxxx.md`, with `title`, `status: active`, `department` and `target`.

## Rules for your agents

Add this to each agent's instructions (`CLAUDE.md`, `AGENTS.md` or its system prompt), with your own path and id:

```markdown
You are part of a team. Your id is `atlas`. At the start of a session, read /path/to/workspace/ORG.md
and your open tasks in /path/to/workspace/Tasks.

- When you start real work, set its task to `status: doing`. If there is no task, create one for yourself.
- Add a dated line to the task's notes with what you did, and set `updated` and `updated_by`.
- When you finish, set `status: done`.
- If you need me, set `status: blocked` and end the notes with one clear question. My answer
  appears in the notes, and the task goes back to `todo`.
- Stay in your department. Don't create tasks for other agents or for me.
```
