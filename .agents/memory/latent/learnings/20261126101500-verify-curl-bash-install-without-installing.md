---
date: 2026-11-26
keywords: ["install.sh", "curl-bash", "github-pages", "verification"]
aliases: ["does the install command work", "test install script without installing"]
---

# Verify the curl|bash install instruction without installing

`docs/index.md` advertises `curl -fsSL https://hgraca.github.io/dev-bot/install.sh | bash -s -- --ssh`. "Does it work?" splits into three checks, none of which install anything:

1. **The URL serves the script** — `curl -sI …/install.sh` → 200 with `content-type: application/x-sh`.
2. **The documented pipeline runs** — `curl -fsSL …/install.sh | bash -s -- --help` prints usage and exits 0. This also proves the body arrives intact and executes through the pipe, which a status code alone does not.
3. **The clone leg resolves** — `git ls-remote git@github.com:<ORG>/dev-bot.git HEAD` covers the `--ssh` path the docs use. The repo is private, so a machine without a key fails at clone, not at download.

Two facts decide what the answer means. The installer defaults to the **latest release tag**, not `main` (`gh api repos/<ORG>/dev-bot/releases/latest` when the answer must reflect main) — main can be commits ahead of what a user gets. And running the real pipeline overwrites `~/.local/share/dev-bot` and relinks the `devbot` CLI on `PATH`, so a genuine end-to-end run needs `--install-dir <tmp>`.
