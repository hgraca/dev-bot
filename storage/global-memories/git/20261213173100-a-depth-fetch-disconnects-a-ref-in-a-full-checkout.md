---
date: 2026-12-13
keywords: ["git", "shallow", "fetch", "depth", "pull"]
aliases: ["unrelated histories", "ahead behind nonsense", "is-shallow-repository", "unshallow"]
trigger-on: ["git-shallow-checkout", "git-fetch-depth"]
---

## A `--depth` fetch into a complete checkout disconnects that ref, and `pull --ff-only` then reads as diverged

A `git fetch --depth N <remote> <ref>` run inside a **full** clone does not merely fetch less: it writes `.git/shallow` with that ref's tip as a boundary, so the ref's commits lose their parents locally and the ref becomes grafted onto no ancestry. The symptom is a divergence that cannot be true — `git status` reporting e.g. `ahead 2009, behind 2` on a branch that is really an ancestor — `git merge-base HEAD origin/main` printing nothing, and `git pull --ff-only` refusing with unrelated histories, while `git log origin/main` happily shows the fetched commits. Diagnose it with `git rev-parse --is-shallow-repository`, and revert it non-destructively with `git fetch --unshallow <remote>`: no branch is touched, the full ancestry arrives from the (complete) remote, and `merge-base --is-ancestor` then confirms the fast-forward before `git pull --ff-only` succeeds. The trap is worth knowing because it is self-perpetuating: tooling that says "if the repo is shallow, fetch with `--depth 1` so it stays small" re-applies the boundary on every run, so once a checkout has been shallow-fetched by anything, the guard keeps it broken. Shallowness is a property of the **local** repository, never of the remote — a remote is just a repo, and if `--unshallow` can deliver the whole graph, the remote was never the problem.
