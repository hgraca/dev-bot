---
date: 2026-12-09
keywords: ["docker", "worktree", "bind-mount", "macos", "paratest"]
---

## Parallel PHP tools fail on a fresh macOS worktree mount

In a linked git worktree bind-mounted into a container on macOS, `make static` and paratest die with
`Failed to open stream: Resource temporarily unavailable` / `Premature end of PHP process` while reading
`vendor/` (Rector's `preload.php`, php-cs-fixer's parallel workers, PHPStan's phar, phpunit workers). The
failing file and test move between runs; each failing test passes when run alone, and the container has
no cgroup limit (`memLimit=0`, no pids limit) — so it is the host-side mount under concurrent readers, not
the code.

Same tools pass when run single-process:

```bash
vendor/bin/php-cs-fixer fix --sequential ...
vendor/bin/phpstan analyze --debug        # --debug disables parallel workers and the cache
vendor/bin/phparkitect check --config=phparkitect.core.php  # one config at a time
vendor/bin/phpunit                        # instead of paratest
```

Check host swap before blaming the mount: with several dev stacks running, swap exhaustion kills a
memory-heavy test the same way ("Premature end of PHP process", exit 2/255, empty stderr). Stop the
containers the run does not need before concluding anything about parallelism.
