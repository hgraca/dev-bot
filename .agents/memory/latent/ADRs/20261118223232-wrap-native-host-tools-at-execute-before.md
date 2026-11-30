---
date: 2026-11-18
keywords: ["opencode", "plugin-api", "native-tool-wrapper", "execute.before", "skill-tool"]
aliases: ["tool.transform ordering", "wrap the built-in skill tool", "skill name to id"]
---

## Wrap a native host tool at execute.before, not in the tool registry

The `opencode-v2` harness needed the built-in `skill` tool to accept a display name (`devbot:x`) as well as the path-derived id it resolves (`x`). Two seams were available: replace the tool's `execute` through `ctx.tool.transform`/`ToolEditor.update(id, …)`, or rewrite the call in an `execute.before` hook. The hook wins, and the same rule applies to any future native-tool adaptation: `transform` runs while plugins load and cannot see a built-in registered after it (a missing entry makes the whole wrapper a silent no-op, and nothing reports the miss), whereas `execute.before` fires per call with the mutable `input` object the tool's own `execute` then receives — the same object the guards module mutates and blocks on, so mutation is load-bearing, not advisory. Replacing a registry entry also drags the host's schema, `codemode` option and output contract into our code, and pins us to whatever the built-in's `Info` looks like this release; the hook touches one field and leaves permission asserts, file reads and metadata inside the host. Keep the resolution rules in a pure module beside the hook so they are testable without a host, and let the hook fail open: a thrown `execute.before` blocks the call, so every failure must leave the request untouched for the native tool to report. See `../../../src/harnesses/opencode-v2/hooks/skill-name-resolver.ts` and its `docs.md` section.
