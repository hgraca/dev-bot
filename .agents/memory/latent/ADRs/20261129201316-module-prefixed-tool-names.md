---
date: 2026-11-29
keywords: ["tool-naming", "module-prefix", "git-commit", "gh-pr-open"]
aliases: ["tool rename", "prefix a tool with its module"]
---

## A tool's name carries the module that owns it

The git and GitHub tools were named for their verb alone — `commit`, `pr-open`, `pr-watch`, `deploy-wait` — so nothing said which module or provider acted, and `commit` collided with the `/devbot:commit` command and the `git-commits` skill. Each now carries its module's prefix: `git-commit`, and `gh-` for the GitHub set (`gh-pr-open`, `gh-pr-watch`, `gh-deploy-watch`), matching the already-prefixed `gh-configure-repo`. This is a convention, not a one-off: a new tool joins its module's prefix, and a name colliding with a command or a skill is renamed rather than disambiguated in prose. Discovery is unaffected — the farm globs `*.mcp.sh` filenames, and the module `docs.md` front matter is the capability source — but the rename does need `devbot reinit`, because the generated links and MCP manifests keep the old filenames until it runs.
