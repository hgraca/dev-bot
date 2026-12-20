---
date: 2026-12-18
keywords: ["shell", "pipefail", "sigpipe", "head"]
aliases: ["grep head pipefail", "head closes pipe 141"]
trigger-on: ["pipefail-producer-head"]
---

## `producer | head -1` under `set -o pipefail` can fail with 141

Any pipeline that ends in `head -1` (or another early-exiting consumer) under `set -euo pipefail` can report SIGPIPE 141 as the pipeline's status once the producer writes past the pipe buffer and keeps writing after `head` exits. It hides in small inputs and appears when a file or list grows. A zero-match `grep` also returns 1 and makes the assignment exit under `set -e` before a following diagnostic can run. Take the first line with `sed -n '1p'` (it reads all input) and guard an allowed empty result with `|| true`, or capture the producer's output into a variable first — never pipe a growing list into `head`.
