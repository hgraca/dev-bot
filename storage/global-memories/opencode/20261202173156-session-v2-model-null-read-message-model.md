---
date: 2026-12-02
keywords: ["opencode", "session-v2", "session-usage", "context-window", "null-model"]
aliases: ["session-usage says unknown", "percent null", "context limit unknown"]
---

## opencode 2.3.x leaves `session_v2.model` NULL, so read the model from the assistant message

`session_v2.model` is NULL for some opencode 2.3.2 sessions even though every assistant row in `session_message` records `{"id": …, "providerID": …, "variant": …}` in its `data.model`. A context-occupancy reader that trusts the session row alone therefore answers `model: "unknown"` with a null limit and no percentage — silently disabling any gate that measures a session's remaining context. Fall back to the message model, but pair it with the row that supplied the usage: a newer in-flight (zero-token) row can record a different model, and borrowing its limit applies the wrong window to the token count. Sum tokens from the newest assistant row with a non-zero total and take that same row's model.
