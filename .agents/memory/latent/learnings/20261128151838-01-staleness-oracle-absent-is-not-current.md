---
date: 2026-11-28
keywords: ["mcp_key_is_current", "mcp.servers", "staleness", "fail-safe"]
aliases: ["absent reads as current", "stale entry survives reinit"]
---

# A staleness oracle that answers "current" for an absent key goes silent on a nested shape

## The trap

`src/_shared/mcp_key_is_current.py` exits 0 when the key is not found in the
config — "absent is trivially current, nothing to churn". On the opencode-v2
harness the servers live one level deeper (`mcp.servers.<key>`), and the helper
only read the flat `mcp.<key>` path, so every v2 entry read as **absent**:
reported current, never refreshed. No error, no log line — the only symptom was
a config entry that kept launching a script dev-bot no longer ships, so every
session logged `MCP server process exited with code 1`.

## Why it hid

The fail-safe is right for "this module does not declare the key" and wrong for
"I cannot see this file's shape". Both answer exit 0, so the oracle cannot tell
them apart, and both callers (`bin/init.sh::_register_module_mcp`, the v2
`_register_module_mcps`) read exit 0 as "skip".

## The rule

When a helper's absent case means "nothing to do", teach it every shape its
callers write **before** it ships on a new harness, and assert the negative case:
a stale entry in the new shape must exit 1. A repair path whose stale detection
is silently off looks exactly like a healthy one — the suite passes, the reinit is
byte-identical, and the broken entry survives forever. Spread the negative across
a table of shapes when writing the test, or the next shape repeats it.
