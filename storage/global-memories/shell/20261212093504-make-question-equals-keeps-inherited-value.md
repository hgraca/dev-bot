---
date: 2026-12-12
keywords: ["shell", "makefile", "make", "variables", "export"]
aliases: ["?= inherited environment", "nested make exported variable"]
trigger-on: ["makefile-default-variable-inherited", "nested-make-env"]
---

## `?=` keeps an inherited value, and a bare `export` hands it to nested make

A makefile that declares `VAR ?= $(shell …)` and also carries a bare `export`
directive (which exports every variable) leaks its computed value into every
recipe. A test that re-invokes `make` to inspect the default then sees the
inherited value, not the default — so a case meant to exercise the fallback
silently exercises the override instead, and passes for the wrong reason.

Run the nested make from a clean environment (`env -u VAR -u HELPER make -C …`)
and pass an explicit override as a make argument (`make … VAR=/value`) rather
than as a process-environment prefix, which the same `env -u` would strip.

Both anchors are needed: `?=` alone is fine until a parent make exports the
value.
