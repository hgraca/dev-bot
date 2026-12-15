---
date: 2026-12-14
keywords: ["npm", "pnpm", "git-dependency", "cache"]
aliases: ["false green build private git dependency", "pnpm install green but clone failed"]
trigger-on: ["pnpm-git-dependency-auth"]
---

## A green `pnpm install` does not prove a private git dependency authenticated

A `github:org/repo#tag` entry in `package.json` is resolved by pnpm to `git+ssh://git@github.com/org/repo.git` and recorded in the lockfile as `repo: git@github.com:…, type: git`. When the store cache already holds that package, an install that does not force a refetch reports success without ever contacting the host — so a job whose credential cannot read the repository looks green, and the same job fails on any pull request that changes the lockfile and therefore misses the cache. Prove the credential path with an install that always resolves it (`pnpm i --force`), or read the log for the `+ @scope/pkg` line and the clone behind it; a green check alone is not evidence. Rewriting the URL to https with a token (`url."https://x-access-token:<token>@github.com/".insteadOf "git@github.com:"`) removes the ssh key requirement, but the token then needs read on the dependency repository: a packages-scoped token answers `remote: Write access to repository not granted.`
