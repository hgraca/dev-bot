---
date: 2026-12-08
keywords: ["DEV_BOT_HARNESS", "harness", "start.sh", "session_lock"]
---

# `DEV_BOT_HARNESS` is exported by `start.sh` alone

## The trap

`src/harnesses/*/start.sh` export `DEV_BOT_HARNESS`, but nothing else does — not the plugin's shell
identity injection, which supplies only `DEV_BOT_SESSION_ID` and `DEV_BOT_AGENT_NAME`. A harness
process launched another way (an `opencode serve` supervised by something else, a debug run) reaches
the agent's shell with `DEV_BOT_ROOT` set and `DEV_BOT_HARNESS` unset. Anything that branches on it
then takes its "unknown" path silently.

This bit the delegation-duration reader: it resolved the harness from that variable, found nothing,
and recorded every agent grade with a blank duration — with no warning, because the code treated an
empty value as "the harness captured nothing" rather than "I cannot tell which harness this is".

## Resolve it from config, as `session_lock.sh` already does

`_harness_name()` in `src/_shared/session_lock.sh` is the pattern: read the project's
`.devbot.project.jsonc` `harness` key, fall back to `$DEV_BOT_ROOT/.devbot.global.jsonc`, and accept
only a known name. Any Python helper that needs the harness should do the same (read JSONC through
`read_jsonc.load_jsonc`, never the `json` module) rather than trust the environment variable.

## Warn on the two failures separately

"Unset and no config answers" and "named but unreadable" (e.g. `opencode` v1, which has no reader) are
different operator problems. Reporting the second as the first sends someone to check a variable that
is already set; report the name as configured and the set of names that would work.
