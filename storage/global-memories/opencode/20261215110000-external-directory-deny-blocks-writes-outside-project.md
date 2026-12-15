---
date: 2026-12-15
keywords: ["opencode", "external_directory", "permission"]
aliases: ["permission.rejected external_directory", "external directory allow rule"]
---

## external_directory deny blocks writes outside the project directory

When `opencode.jsonc` carries `{ "action": "external_directory", "resource": "*", "effect": "deny" }` (with only explicit allows such as `/tmp/**`), `write`/`edit` calls on any path outside the session's project directory fail with `permission.rejected: external_directory`. Fix: add `{ "action": "external_directory", "resource": "<absolute-path>/**", "effect": "allow" }` to the permissions array, then reload the session — the config is read at startup. Surface the block to the user and let them decide; do not route around it through a shell command, since the deny is a deliberate path restriction.
