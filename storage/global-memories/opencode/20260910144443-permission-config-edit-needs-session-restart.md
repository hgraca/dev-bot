---
date: 2026-09-10
keywords: ["opencode", "permission", "external_directory", "opencode.jsonc", "session-restart"]
trigger-on: ["opencode-permission-config-edit"]
---

## Editing `permission.external_directory` in opencode.jsonc requires a session restart to take effect for write-type tool calls

Adding a new `allow` entry to `permission.external_directory` in the project's `opencode.jsonc` (or global config) does not take effect for write-capable tool calls (`write`, and `bash` commands that write via redirection like `cat > file`) within the currently running session, even though the file on disk is updated correctly and read-only operations (`bash` with `find`/`grep`/`cat` without redirection) against the newly-allowed path start working immediately. The running session appears to load/cache the permission rule set at startup for write-classified actions specifically. Symptom: after editing the config and confirming the change is saved, `write` and write-redirecting `bash` calls still fail with the exact same (stale) rule list in the error payload — repeating the edit or retrying does not help. Fix: the user must restart the opencode session (new conversation/process) after editing `permission.external_directory`; only then do write-type tool calls honor the updated allow-list. Don't loop retrying write calls after a permission-config edit — verify with a read-only probe first (e.g. `find`), and if that already works but writes still fail, tell the user a session restart is needed rather than guessing further.
