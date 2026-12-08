---
date: 2026-11-23
keywords: ["mcp", "python-sdk", "__version__", "importlib.metadata", "version-probe"]
aliases: ["module mcp has no attribute __version__", "how to detect mcp version"]
trigger-on: ["mcp-version-probe"]
---

## `mcp.__version__` does not exist, so version probes must read dist metadata

The Python MCP SDK exposes no `mcp.__version__` in 1.x — `python -c 'import mcp; mcp.__version__'` raises `AttributeError: module 'mcp' has no attribute '__version__'` (verified on mcp 1.30.0; 2.x does define it). A probe written as `raise SystemExit(0 if mcp.__version__.startswith("1.") else 1)` therefore exits non-zero for **every** environment, so a guard built on it reports a correct 1.x install as broken and takes the repair branch forever. Detect the installed version through the metadata instead, which both majors support: `from importlib.metadata import version; version("mcp")`. When the probe must inspect a specific environment (a `uv tool` env, not the caller's interpreter), resolve that interpreter's path first and run the probe with it — and prefer `tail -n1` on any `uv` invocation whose stdout feeds a path, because uv may emit resolution chatter before the value. The same trap hides in version guards generally: an `AttributeError` inside a probe is indistinguishable from the negative answer, so a guard that "always repairs" is the signature of probing a name that does not exist.
