---
date: 2026-11-18
keywords: ["devbot", "fetch", "refspec", "release-tag"]
aliases: ["origin/main is stale in the devbot install", "update is tag-tracked"]
trigger-on: ["devbot-install-git-state", "git-remote-fetch-refspec"]
---

## The devbot install tracks release tags, and its fetch refspec hides `origin/main`

`~/.local/share/dev-bot` is a **tag-tracked** checkout: its reflog is a chain of `checkout … to 1.13.0 / 1.14.0 / … / 1.17.0`, so `HEAD` sits detached at a release tag. `bin/update.sh` says so itself — _"Updates the dev-bot agent kit to the newest RELEASE TAG"_, _"release-tracked — it no longer pulls the current branch"_ — and does `git checkout --detach "${release}"`. Worse, the checkout's `remote.origin.fetch` is narrowed to a single tag (`+refs/tags/1.0.0:refs/tags/1.0.0`), so a plain `git fetch origin` updates **nothing** and leaves `refs/remotes/origin/main` frozen at whatever it was months ago; compare against a stale ref and you get an inverted answer (it reported "147 commits ahead of main" when the branch was actually 27 behind the real main). `update.sh` is unaffected because it runs `git fetch --tags origin` explicitly. Practical consequences: never trust `origin/main` in that checkout without `git fetch origin 'main:refs/remotes/origin/main'`; being _ahead_ of the newest tag makes the next `devbot update` report "already on the latest version" and no-op, so manually checking out `main` gives you unreleased code that the tag-tracked updater will neither advance nor revert until a new tag is cut; and to verify a merge actually carried content, compare blob hashes (`git rev-parse origin/main:<path>`) rather than SHAs, because a rebase merge rewrites them.
