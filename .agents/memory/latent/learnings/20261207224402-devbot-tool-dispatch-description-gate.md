---
date: 2026-12-07
keywords: ["devbot", "tool-dispatch", "mcp-meta", "shell-strategy", "description-header"]
---

# devbot tool dispatches any *.sh under tools/ — gate it on the description header

`devbot tool <name>` resolves any `*.sh` under `src/agentic/*/tools/` or `src/tools/*/tools/`, so a sourced library that merely lives there (`git.sh`, `functions.sh`) is exposed as a phantom tool: running it defines functions and exits 0 with no output. The dispatch and the listing now require a `# description:` line in the first 20 lines — that is the tool contract; libraries lack it. A real tool must also answer `mcp-meta` (print `{name,description,parameters}` and exit 0) and, if it is a `.mcp.sh`, be named in `devbot:shell-strategy`'s "Prefer the tool over the shell" table or `test_tool_routing.py::test_every_tool_is_named_in_the_preference_section` fails. Per ADR `20261008184458-split-release-into-tag-and-gh-release`, mutating release tools (`tag`, `release`) are designed to stay plain `.sh`, never `.mcp.sh`, so they are not globally callable and cannot bypass their skill's approval gate.
