---
date: 2026-11-29
keywords: ["devbot", "project-for-path", "resolve_project", "show-toplevel"]
aliases: ["wrong project config", "monorepo registered project", "owning project"]
---

## Resolve a tool's owning project from the path acted on, never from `git rev-parse --show-toplevel`

One checkout can hold several registered projects: a monorepo with `.devbot.project.jsonc` files in
subdirectories is a normal layout, and the registry in `.devbot.global.jsonc` names each one.
`git rev-parse --show-toplevel` returns the repository root, which `resolve_project()` maps to the
*outer* project — so a tool that reads its config from the toplevel silently obeys the wrong
`workspace` block (a `false` switch read as the outer project's `true`, or the reverse).

`resolve_project.resolve_project(<the path being acted on>, load_projects(<global config>))` is the
single correct lookup: it picks the longest registered prefix containing that path, exactly as
`project-for-path` does. Fall back to the git root only when no project is registered for the path —
which is the case for an unregistered checkout, not for a monorepo. In a linked worktree the acted-on
path is inside the project's checkout, so the same lookup finds the owner and no `--git-common-dir`
special case is needed first.
