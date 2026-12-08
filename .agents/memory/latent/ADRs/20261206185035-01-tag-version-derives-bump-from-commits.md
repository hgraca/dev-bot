---
date: 2026-12-06
keywords: ["git", "tag", "release", "version", "conventional-commits"]
aliases: ["bump kind", "semantic release", "version derivation"]
---

## `tag.sh version` derives the bump from the commits since the newest tag

The version resolver no longer bumps mechanically: it classifies `<newest tag on the remote>..HEAD` (merge commits excluded) with Conventional Commits semantics — a type/scope ending in an exclamation mark, or a `BREAKING CHANGE:`/`BREAKING-CHANGE:` footer, is major; `feat` is minor; everything else is patch; the strongest signal in the range wins. On the unstable `0.X.Y.Z` shape the major is the second component, so `_bump_major` moves that component while the leading zero stays. stdout carries the version alone and the range plus the reason go to stderr — `version` is machine-read by `plan`/`tag`/`push`, so the diagnostics must never join it. Two states are FATAL rather than guessed: a newest tag the checkout never fetched (the range cannot be read; `git fetch --tags <remote>` is the remediation) and an empty range (nothing to release, and a bumped tag would duplicate the last one). `--version` stays the explicit override. Known limitation, deliberate: the range is `HEAD`-based, so a release cut from a branch behind the default branch under-counts the commits `merge` would publish (it fast-forwards to `origin/<default>` first); the `--tag-only` flow publishes only the ref it is given, which is why `version` cannot simply classify `origin/<default>` too.
