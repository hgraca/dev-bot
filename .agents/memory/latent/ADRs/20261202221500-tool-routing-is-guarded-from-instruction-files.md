---
date: 2026-12-02
keywords: ["tool-routing", "mcp", "instruction", "guard"]
aliases: ["tool discoverability", "palette routing"]
---

## Every devbot-tools MCP tool is routed from an instruction file, and a test guards it

A tool in the palette is discoverable, but nothing makes an agent choose it over a hand-rolled alternative — that choice lives in an instruction file naming the tool for a situation (`devbot:shell-strategy` sends a plain-duration wait to `devbot tool wait`). Routing is therefore three layers: the palette's name and description for existence, an instruction bullet for choice, and a module skill or `--help` for detail. `src/agentic/tools-mcp/tests/test_tool_routing.py` enforces the middle layer: every `*.mcp.sh` whose `mcp-meta` the server would register must be named in an agent-read instruction file in one of the palette forms, with YAML frontmatter stripped so a skill's own `name:` cannot satisfy it. The guard is a smoke detector, not a proof — several tool names are ordinary words — and its job is to fail a tool named nowhere, which is how `wait` shipped green, tested and unreferenced.
