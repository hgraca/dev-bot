---
date: 2026-12-03
keywords: ["shell", "makefile", "make", "shell variable", "version check"]
trigger-on: ["makefile-shell-probe", "make-shell-override"]
---

## In make, `$(shell …)` runs under the current `SHELL`, so probe the shell before any include that can set it

`$(shell command -v bash)` is executed by the shell named in `SHELL` at that point in the parse, not by `/bin/sh`. A Makefile that probes the PATH bash after `include Makefile.local.mk` therefore runs the probe under whatever shell that include just pinned: a local `SHELL := /nonexistent/bash` makes the probe fail (make prints `make: /nonexistent/bash: No such file or directory`) and the `$(or …,/bin/bash)` fallback silently selects `/bin/bash`, while on macOS a `SHELL := /bin/bash` makes the probe and the version check that follows both run under 3.2. The shape that holds is probe first, pin and check after: `BASH_ON_PATH := $(shell command -v bash 2>/dev/null)` at the very top, then, after the includes, `SHELL := $(or $(BASH_ON_PATH),/bin/bash)` followed by the floor assertion on that same value with `$(shell $(SHELL) -c '…')` and `$(if $(FLOOR_OK),,$(error …))`. That way the shell that is checked is exactly the shell recipes run, and a local include cannot lower it. Remember `$(shell …)` never fails a build on a bad `SHELL` — it returns empty output — so the failure has to be an explicit `$(error …)`.
