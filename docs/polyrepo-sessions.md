---
layout: page
title: Polyrepo sessions
description: The owning-project contract for polyrepo sessions.
nav_section: docs
---

# Polyrepo sessions

A project with `workspace.type: "polyrepo"` runs sessions that work **across** the managed
projects registered in the global config's `projects` array. Memory already
scopes itself that way (see [`devbot:memory-management`](/modules/agentic/memory));
this document defines the same contract for every other module.

## The rule

A polyrepo session has no single "current project". Before any project-scoped
action:

1. **Resolve the owning project** from the files the action concerns — never
   from the session's working directory.
2. **Read that project's config** — in this polyrepo session a child is
   governed by the polyrepo's `.devbot.project.jsonc` (`commit_memory`,
   `workflow`, `devbot_dir`, `datasources`, `modules`, …); only `project_name`
   and `workspace.type` stay the child's own. That is the **governing config**;
   the rest resolves global-fallback as usual.
3. **Load that project's memory** before the first read or edit of the project's
   own files — resolution and config reads are exempt — once per project per
   session: `devbot tool project-memory <owner>` (see [Loading a child's active
   memory](#loading-a-childs-active-memory)).
4. **Check the project is current with origin before reading its code** — a
   child's working tree can be far behind `origin` and still look perfectly
   clean, and every conclusion drawn from it inherits the gap. Run
   `git -C <owner> fetch --prune origin`, compare its default branch with
   `origin/<default>`, and fast-forward it with `pull --ff-only` only when that
   branch is checked out, clean and behind — say so in one line. If it is dirty,
   on another branch or has diverged, report the behind-count and ask. A fetch
   that fails — no credentials for that child's remote, no network, a remote
   that does not answer — leaves the behind-count unknown: name the repository
   and the failure, say the read is unverified, and ask before reading on. Never
   force, never stash, never touch another agent's uncommitted work. A read-only
   subagent reports the staleness and leaves the repair to the agent that owns
   the session. Same gate as its memory: before the first read of the project's
   own files.
5. **Run repo-scoped commands in that project** (`git -C <owner>`, `gh --repo`,
   `make` from `<owner>`, containers belong to `<owner>`).
6. **Write into the owner**, not into the polyrepo. A change belongs to the
   polyrepo only when it spans projects or is coordination-level (plans,
   cross-repo decisions, session notes).

In a non-polyrepo project the owner of every path is the project itself, so
these rules are inert and the existing single-project behaviour stands.

## Resolving the owner

```bash
devbot tool project-for-path src/foo.ts          # table
devbot tool project-for-path src/foo.ts --json   # machine-readable
```

It takes a path or a **registered project name** — the last path component of
a `projects` entry, e.g. `devbot tool project-for-path platform`; an unknown
name exits `2`. The tool maps the path to the **longest registered project** that contains it
(path-component boundaries respected), then prints that project's name, path,
whether it is a polyrepo, and the resolved `commit_memory`, `workflow`,
`devbot_dir`, `datasources` and `modules`. It exits `3` when no registered
project contains the path — treat that as "the polyrepo owns it" only if the
path is genuinely workspace-level; otherwise stop and ask.

The same resolution is available in Bash as
`_devbot_resolve_project_for_path <path> [default]` and in Python as
`src/_shared/resolve_project.py`.

## Loading a child's active memory

A polyrepo session auto-loads only its **own** `AGENTS.md` and
`<devbot_dir>/memory/active/**/*.md`. A child's always-on context is not in scope
until it is loaded, and a child is not otherwise reachable except through
`search-memories --focus`, which is search rather than always-on context.

```bash
devbot tool project-memory src/foo.ts     # memory of the project that owns the path
devbot tool project-memory platform       # ...or of a registered project name
```

The tool resolves the owning project (same rule as `project-for-path`), reads its
`devbot_dir`, and prints — labelled by file and in this order — `AGENTS.md` and/or
`CLAUDE.md` when present, then `<devbot_dir>/memory/active/**/*.md` recursively in
sorted order. A symlinked memory file is still read — a project may link shared
module memory in deliberately — and is labelled with its resolved target, so the
scope statement stays accurate. It exits `3` for a path that belongs to no registered project —
there is no child memory to load, so continue with the polyrepo's own — and
prints an explicit "no active memory" notice when the project has none.

Run it **once per project per session**, at the point work first reads or writes
files there — not at session start for every project, and not again for a project
already loaded. The memory it prints is scoped to that project:

- it never sets the rules for a sibling project;
- it never displaces the polyrepo's own active memory for coordination work;
- it is never copied into another project's vault.

Where a child rule conflicts with the polyrepo's, the child's rule wins while
the work is in that child. Subagents sent into a child are told to run the tool
themselves as their first step — a `@scout` report about the child does not stand
in for it.

## Module contracts

### Tier 1 — actions that currently target the wrong repository

| Module                             | Contract                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| ---------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **git**                            | Resolve the owner's `workflow` first (`worktree.sh enabled --project <owner>`). Under `worktrees`, the worktree is created in the **owning project** and commits are made with `git -C <worktree>`; under `branch-fallback-worktrees`, `start --project <owner>` creates the task branch in the owner's main checkout, run `checkout-state` in every repository the task touches first and ask if any is busy; under `trunk`, no worktree or branch is created — commits go on the owner's default branch with `git -C <owner>`. Every worktree subcommand that needs a repository — `checkout-state`, `start`, `resume`, `create`, `enabled`, `list`, `path`, `push`, `remove` — takes `--project <dir>`, and `create`/`enabled`/`checkout-state`/`start`/`resume` refuse a polyrepo root (even with commits); a repository with no commits asks for an initial commit. `git-report` takes `--cwd <dir\|name>` — a registered project name resolves through the global `projects` registry. |
| **github**                         | PRs, reviews, releases and `gh` reads target the **owner's** repository (`gh --repo <owner-slug>`). The polyrepo root has no remote, so `gh` run from it resolves nothing.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| **datasources**                    | The available datasource tools come from the **session project's** selection. A polyrepo that declares `datasources: []` has none — the owner's selection must be resolved explicitly, and a query must still name the datasource it targets.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| **devteam**                        | Every plan task, implementation step and review names its owning project. Commits and PRs are per owner; a single changeset never spans two repositories.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| **dev / makefile, shell-strategy** | `make`, test runners and container commands run from the **owner's** directory and against the **owner's** container. The polyrepo's Makefile, if any, is not the project's.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |

### Tier 2 — tools that take a path nobody passes

| Module                                                          | Contract                                                                                                                                                                                         |
| --------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **codebase-memory / opencodebase-index**                        | Index and query **one project at a time**, using the owner path. An index root that does not cover the owner is a configuration problem to surface, not to work around by indexing the polyrepo. |
| **explore / create-project-report**                             | A project description describes **one project**. In a polyrepo, generate the owner's description on demand; do not write a child's description into the polyrepo's vault.                        |
| **forensics, docs/use-case-map, docs/impact-diagram, refactor** | The repo / project-root argument is the **owner** derived from the files in play. `forensics` takes `<repo\|name>`; the diagram tools and `refactor` take `--project-root`.                      |
| **k8s, tree, search-code**                                      | Path arguments are resolved inside the **owner**; a `--changed`/diff mode runs with `git -C <owner>`.                                                                                            |
| **memory work folders**                                         | A work item that concerns one project lives in that project's `work/` folder; only cross-project coordination work lives in the polyrepo's.                                                      |

### Tier 3 — unaffected

`guards` (global, path-matched), `auto-recover` (session-scoped), `format-*`
(operate on given paths), `agent-communication`, `list-projects` (already lists
the registry), module lifecycle scripts (`init`, `reset`, `up`, `reinit`).

## Worktrees in a polyrepo

The polyrepo root is a container for independent sibling repositories — often with no commits
of its own. `worktree.sh create` refuses a polyrepo root regardless of its history, and refuses
a repository with no commits, instead of failing halfway through. The rule is:

```bash
owner="$(devbot tool project-for-path "$file" --json | jq -r .path)"
bash src/agentic/git/tools/worktree.sh create feat/thing --project "$owner"
```

The same `--project` reaches every other subcommand that needs a repository, so the polyrepo root
can list, locate, push and remove a child's worktrees — `push` and `remove` included. Without it
they resolve the polyrepo's own repository and report `no worktree is registered for '<branch>'`;
that message means "wrong repository", not "no such worktree". `<branch>` is always the branch
name, never the worktree directory slug, and running the tool with the child's main checkout as the
working directory works as well as passing `--project`.

```bash
bash src/agentic/git/tools/worktree.sh push   feat/thing --project "$owner"
bash src/agentic/git/tools/worktree.sh remove feat/thing --project "$owner"
```

## Testing

Each code change that implements a contract above carries a test:

- the resolver: owner selection, longest-prefix, unregistered path, project-first
  config resolution;
- the memory loader: owner selection, the owner's own `devbot_dir`, `AGENTS.md`
  and `CLAUDE.md`, nested `active/` files in sorted order, an empty project and an
  unregistered path;
- the worktree: `--project` targets the given repo, and a repository with no
  commits is refused with a `FATAL:`.

Instruction-only contracts are stated in the module's skill file. The documentation pages of the
modules named in the tables above — git, github, datasources, devteam, dev, codebase-memory,
opencodebase-index, explore, forensics, docs, refactor, k8s, tree and memory — link back to this page.
Modules outside those tables are unaffected and do not carry the contract.

## See also

- [Configuration — `polyrepo`](/configuration#workspace)
- [Memory](/modules/agentic/memory) — the read/write scoping this document extends
- [Git worktrees](/modules/agentic/git) — worktree creation and teardown
