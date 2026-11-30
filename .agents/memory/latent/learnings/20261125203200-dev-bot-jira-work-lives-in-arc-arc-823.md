---
date: 2026-11-25
keywords: ["jira", "devbot", "arc-823", "ticket-placement"]
aliases: ["where devbot tickets go", "AI dev workflow epic"]
---

# dev-bot work is filed in Jira project ARC under epic ARC-823

The Jira site `getinfo.atlassian.net` has ten projects and **none of them is dev-bot**: `APP` (Driver App), `ARC` (Architecture), `CR` (Change Requests), `HT` (Hotel), `INT` (Integrations), `JED`, `POS` (Positioning portal), `TP` (Transfers Platform), `UP` (Unified Portal), `VKG` (Customer Sunclass). Work on the dev-bot toolkit belongs in **`ARC`**, parented to epic **`ARC-823` — "AI dev workflow (dev-bot)"**, which sits in `Epic Backlog`.

## Filing conventions found

- `ARC` is a classic project: `Bug`, `Story`, `Task`, `Epic`, `Initiative`, `Discovery`, `Change request`, plus subtask types. Creating a `Bug` requires only `summary` — `project`, `issuetype` and `reporter` are auto-filled.
- The `Stream` custom property is **epics only**; a story, task or bug takes no Stream value.
- New issues land in **`Backlog`**; an actionable one is moved to **`To Do`** (transition id 151) and to **`In Progress`** (121) before implementation — a fresh Backlog issue is invisible to anyone filtering for actionable work.
- Transitions that matter: `151` To Do, `121` In Progress, `131` Review, `141` QA, `41` Done, `91` Canceled, `51` Blocked.

## Why it matters

Putting dev-bot work in a product project (APP, TP, …) mis-files it into a delivery stream that does not own the toolkit, and an unfiled discovery round costs a session its first ten minutes of guessing. The board's own epic search confirms it: `text ~ "dev-bot" AND issuetype = Epic` returns exactly one result, ARC-823.
