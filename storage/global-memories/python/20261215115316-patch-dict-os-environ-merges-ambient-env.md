---
date: 2026-12-15
keywords: ["python", "unittest", "patch-dict", "os-environ", "test-isolation"]
---

## `patch.dict(os.environ, {...})` merges into the ambient environment

A test that replaces `os.environ` with its own dict by `patch.dict(os.environ, self.environ)` keeps every variable the runner exported: popping `DEV_BOT_HARNESS` (or any var) from `self.environ` before the call leaves the ambient value in place, so a test simulating "unset" asserts on a state it never built — it fails inside the harness/agent session that exports the variable and passes in a bare shell. Pass `clear=True` (`patch.dict(os.environ, self.environ, clear=True)`) when the dict is meant to be the whole environment; verify by running the suite both with the variable set and with `env -u VAR`.
