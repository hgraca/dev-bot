---
date: 2026-11-29
keywords: ["shell", "pipefail", "sigpipe", "pipe-buffer"]
aliases: ["PIPELINE-OK on CI", "grep -q SIGPIPE fixture too small", "flaky SIGPIPE trap test"]
trigger-on: ["shell-pipefail-trap-fixture", "shell-sigpipe-race"]
---

## A fixture that proves the `printf | grep -q` SIGPIPE trap needs a payload past `fs.pipe-max-size`

A test pinning the pipefail trap — `printf … | grep -q` exits on the match, the writer takes SIGPIPE on its next write, `pipefail` reports failure for a name that **is** present — only has teeth while its payload is bigger than everything standing between writer and reader. 8 000 lines (~103 KB) reproduced the trap on a developer machine, comfortably past the 64 KiB default kernel pipe capacity, yet printed `PIPELINE-OK` on a GitHub-hosted runner: the control assertion that exists to catch a vacuous test then failed the suite. One rule defeats both candidate causes — the pipe's capacity and any user-space read buffer a tool such as `grep` may use to swallow the whole input before it scans: size the payload past `fs.pipe-max-size` (1 MiB by default, the ceiling a pipe can be grown to), not merely past the 64 KiB default. 200 000 lines (~2.9 MB, five seconds of a `seq | sed` fixture) reproduces the trap on every runner tried. When the list grows, re-check the fixture's absent-name assertion as well: a name that was absent at 8 000 entries (`sidecar-99999`) exists at 200 000, so the fixture silently flips from "absent" to "found".
