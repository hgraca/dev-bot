---
date: 2026-12-02
keywords: ["worktree", "full-audit", "env-symlink", "docker", "launcher"]
aliases: ["cp not writing through dangling symlink", "audit launcher aborts", "container did not signal readiness"]
---

# A fresh worktree must materialise `.env` before the audit fixture runs

## The trap

`src/agentic/git/tools/worktree.sh create` symlinks the new worktree's `.env` to the main checkout's absolute path. `tests/test-project` copies the tree into a container and `test-reinit.sh` runs `cp -a`, which preserves the symlink — inside the container it dangles, and the install aborts with `cp: not writing through dangling symlink '/home/ubuntu/devbot-src/.env'`. Both harness launchers then exit 1 having written no report, and `full-audit.sh` exits `2`: the pair never landed, which reads as "not audited", not "clean".

## The fix, and its limit

`rm -f .env && cp -a <main-checkout>/.env .env` in the worktree, then re-run the audit **once** — the documented launch exception, and it applies to `.kube` and `.certs` identically. A second failure keeps the stop rule. `worktree.sh` still leaves the link in place, so every full-audit round pays this cost until it either materialises the file or the fixture tolerates a missing `.env`.
