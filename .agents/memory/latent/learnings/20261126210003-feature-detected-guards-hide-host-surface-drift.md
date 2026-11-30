---
date: 2026-11-26
keywords: ["harness plugin", "host surface", "silent no-op", "typecheck", "feature detection"]
---

# A feature-detected host guard turns every host API change into a silent no-op

## The trap

`src/harnesses/opencode-v2/hooks/herdr-pane-title/tui.ts` guarded its host context with `if (typeof ctx?.state?.session?.get !== "function" ...) return` wrapped in optional chaining. The guard was meant to tolerate an older host; it made the plugin inert on **every** host, because the 2.x TUI context has `data`/`ui`, never `state`/`route`/`event`. Nothing failed: no error, no log, no plugin load failure — the pane label was simply never set, and the tests passed because their fake ctx encoded the same non-existent shape.

## The rule

A harness plugin that must tolerate several host versions may feature-detect, but the expected surface has to be pinned somewhere a check runs. A runtime guard alone is an unverified assumption: it converts a startup error (visible) into a no-op (invisible). Pin the host package as a devDependency at the version the host ships, add a typecheck-only contract file (`(ctx: HostContext): PluginSlice => ctx`, plus presence and event-field assertions), type the test double against the same slice, and wire `tsc --noEmit` into `make lint`. Mutate the contract once (rename a member, an event, a payload field) and confirm the build fails, so the guard is known to be live rather than assumed.
