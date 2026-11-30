---
date: 2026-11-21
keywords: ["opencode", "opencode-v2", "permissions", "external_directory", "jsonc"]
---

# opencode-v2 permissions are an ordered array, so a v1 map upsert is a silent no-op

`src/_shared/upsert_opencode_permission.py` wrote `"permission": { "external_directory": { "<path>": "allow" } }`.
opencode-v2 replaced that with `"permissions": [ { "action", "resource", "effect" }, … ]` where the
**last matching rule wins**. On a v2 config the v1 path found no block, printed `skip:` and exited 0 —
so the grant silently did nothing and every read outside the project was denied.

Writing the v2 shape needs four things the obvious implementation gets wrong: judge
"already granted" by the last matching `(action, resource)` pair (an allow for `read` is not one, and a
later `*` deny overrides); blank comments before searching for the key so a commented-out example is
not rewritten; parse rule objects with a string/comment-aware brace scan; and never let the inserted
comma land inside a trailing comment (an inline `/* … */` on the last rule will otherwise take the
rule with it).
