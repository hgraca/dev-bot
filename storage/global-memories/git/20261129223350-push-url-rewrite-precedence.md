---
date: 2026-11-29
keywords: ["git", "pushInsteadOf", "insteadOf", "push url", "ls-remote"]
aliases: ["url rewrite", "push destination", "remote url rewriting", "get-url"]
trigger-on: ["git-push-url-validation", "force-push-gate"]
---

## Resolving which repository a push really reaches

Git rewrites a URL argument before pushing, and the four rules are not symmetric: `url.<base>.pushInsteadOf` is matched against the URL **as given** and wins over `url.<base>.insteadOf` when both match; the rewrites do **not** chain (an `insteadOf` result is never re-matched against `pushInsteadOf`, and vice versa); and `git ls-remote --get-url <url>` resolves only `insteadOf`, so it silently reports the pre-`pushInsteadOf` URL. Verified on git 2.56.1 by pushing to a spelled-out URL with each configuration and reading which bare repository received the ref. A gate that validates a push destination must therefore check `pushInsteadOf` prefixes against the original argument first (`git config --get-regexp '^url\..*\.pushinsteadof$'`, longest prefix wins) and refuse when one matches, because the destination cannot be read back from git; only then does `ls-remote --get-url` give the final `insteadOf` answer. Named remotes are different and safe: `git remote get-url --push --all <remote>` already resolves `pushurl` and `pushInsteadOf`, and git does not apply `pushInsteadOf` to a `pushurl` value.
