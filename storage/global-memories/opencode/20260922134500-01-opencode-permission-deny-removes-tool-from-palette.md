---
date: 2026-09-22
keywords: ["opencode", "permission", "mcp-tool", "devbot"]
trigger-on: ["opencode-permission-deny", "mcp-tool-palette"]
---

## opencode `permission: "deny"` removes the MCP tool from the palette (not just a runtime gate)

In opencode, listing an MCP tool under `permission` as `"deny"` (e.g. `"signoz_signoz_create_alert": "deny"` in `opencode.jsonc`) makes that tool **absent from the agent's tool palette**, not merely blocked when called — the model never sees it, so a shipped skill that declares the tool as a prerequisite (e.g. `signoz-creating-alerts`, whose Prerequisites say it "calls `signoz_create_alert`") loads fine but can never run, and the failure is silent. Tool names in the `permission` map use opencode's `<server>_<tool>` form, so a SigNoz server tool literally named `signoz_create_alert` is denied as `signoz_signoz_create_alert`. Verify by comparing the server's own `tools/list` (POST `initialize`, then `tools/list`, to its HTTP endpoint) against the palette. When you deny a tool, drop or annotate any skill whose prerequisite it is.
