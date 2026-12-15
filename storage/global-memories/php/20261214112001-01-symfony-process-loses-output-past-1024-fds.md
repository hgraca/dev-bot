---
date: 2026-12-14
keywords: ["php", "symfony-process", "stream_select", "fd_setsize", "subprocess"]
aliases: ["Process returns empty output", "proc_open pipe limit", "select fd limit"]
trigger-on: ["symfony-process-subprocess", "phpunit-process-test"]
---

## Symfony Process silently returns empty output once the parent holds 1024 descriptors

`Symfony\Component\Process` reads a child's pipes through `stream_select()` (`vendor/symfony/process/Pipes/UnixPipes.php`), and `UnixPipes::readAndWrite()` returns `[]` the moment that select fails. Linux `select()` cannot handle descriptors ≥ `FD_SETSIZE` (1024), so in a process that already holds more than ~1020 fds the child's pipes still deliver their bytes, but the parent never reads them: `getOutput()` and `getErrorOutput()` are empty while `getExitCode()` is a perfectly normal 0, because the exit status comes from `proc_get_status`, not from the pipes.

The trap is that it looks like the child did nothing. In fact any test that spawns `php artisan …` through `Process` starts failing intermittently once the worker is fat enough (the suite leaks a socket per test, or an extension holds connections), and the failing test moves between sibling tests run to run because it depends on how many fds exist when it happens to run. `Process` options do not help: `blocking_pipes` only changes the select timeout, it still calls select.

Diagnose without guessing: run the same command through `exec()` (a `popen` pipe, no select) and through a raw `proc_open` with blocking `stream_get_contents`. If both return the output and `Process` returns nothing, count the fds (`count(scandir('/proc/self/fd'))`) and read `/proc/self/fd/*` targets — the count naming the leak's owner is the actual fix; everything else is a workaround.
