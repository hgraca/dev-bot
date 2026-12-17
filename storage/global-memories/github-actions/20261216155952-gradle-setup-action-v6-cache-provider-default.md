---
date: 2026-12-16
keywords: ["github-actions", "setup-gradle", "gradle", "cache-provider"]
aliases: ["gradle/actions/setup-gradle v6 enhanced caching", "gradle-actions-caching"]
---

## gradle/actions/setup-gradle v6 defaults to a closed-source cache provider

Starting with `gradle/actions/setup-gradle` v6, the default `cache-provider` is `enhanced`, backed by the closed-source `gradle-actions-caching` component under Gradle's Terms of Use; on private repositories it is a free preview whose terms are provisional. Basic caching is the MIT-licensed implementation over `actions/cache` and is free for all repositories. A workflow bumping to v6 should set `with: cache-provider: basic` unless those terms are deliberately accepted. Meanwhile v3 (2024) still declares `runs.using: node20`, which GitHub Actions runners no longer provide natively; v6 uses `node24`. When pinning an action to a release commit, resolve `repos/<owner>/<repo>/commits/<tag>` (or the tag object's `object.sha`) — the ref endpoint for an annotated tag returns the tag object's SHA, not the commit SHA the action must be pinned to.
