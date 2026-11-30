---
date: 2026-11-18
keywords: ["figma", "module-extraction", "design-qa", "opt-in"]
aliases: ["figma module", "design qa module", "frontend split"]
see: ["ADRs/20261012143000-frontend-module-atomic-design-extraction.md"]
---

## The Figma capability is its own opt-in `figma` module

The figma MCP server, the `design-qa` and `design-qa-all` skills and their two commands moved out of `src/agentic/frontend/` into a new `src/agentic/figma/` module, because `frontend` carried the capability without running any figma code and a project wanting design QA had to enable every frontend convention. The new module ships `"figma": false` in `.devbot.global.dist.jsonc` alongside `frontend`, so the split changes no project's defaults: a module absent from the `modules` map is enabled, so omitting the entry would have wired the figma server and its skills into every project. The consequence is deliberate — a project that had `frontend` enabled must now enable `figma` too — and the server keeps `enabled: false` in its manifest, so even an enabled module registers it wired but not started. `docs/mcp-config.md` lists figma among the opt-in modules.
