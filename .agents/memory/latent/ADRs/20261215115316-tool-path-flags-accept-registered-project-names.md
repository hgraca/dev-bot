---
date: 2026-12-15
keywords: ["project-resolution", "resolve_project", "tool-flags", "projects-registry"]
---

## Tool path flags accept a registered project name

Every project-scoped dev-bot tool had a directory flag (`--cwd`, `--project`, `--project-root`, `--path`, a positional repo) and read its project from cwd when the flag was absent, so targeting a sibling checkout meant prefixing the command with `cd` — and the MCP server fixes its cwd at start, so an argument was the only channel that could reach another project at all. `src/_shared/resolve_project.py` now carries `resolve_dir_or_name` (`--dir-or-name`): an existing directory is returned as its absolute path (never realpath — a symlinked caller path keeps its spelling), a bare word is matched against the last path component of each registered project in `.devbot.global.jsonc` `projects`, a trailing separator is ignored so `name/` resolves like `name`, and a value with an internal path separator is never name-matched. Exit 3 unknown, exit 4 ambiguous with the candidate paths listed — ambiguity refuses rather than guessing, and a registered project whose directory was removed resolves to the missing path so the caller's own directory check fails loudly. `resolve_flag` exits 2 for CLI tools and `resolve_name_if_needed` leaves paths untouched so a mistyped path keeps the tool's own not-a-directory message; `_devbot_resolve_project_dir` serves the shell tools. `codebase-index` must propagate the resolved path back into `opts["project"]` because both dispatch paths read it.
