---
date: 2026-11-23
keywords: ["graphify", "graphify-python", "storage-secrets", "interpreter-record"]
aliases: ["graphify-python is not executable", "recorded interpreter never used"]
trigger-on: ["graphify-python-record"]
---

## `storage/secrets/graphify-python` holds a path — the file is not the interpreter

dev-bot records graphify's interpreter by writing the **path** into `storage/secrets/graphify-python` (`printf '%s' "${GRAPHIFY_PYTHON}" > …`), so the record is a plain `-rw-r--r--` text file. A guard written as `[[ -x "${record}" ]] && exec "${record}"` tests the record itself, which is never executable, and then executes the record rather than the interpreter — so the recorded path is silently never used and every caller falls back to `uv tool run --from graphifyy python3`. Read the contents and validate the resolved binary, exactly as `start-graphify-mcp.sh` does: `py="$(cat "${record}")"; command -v "${py}" >/dev/null && exec "${py}" …`. The failure is invisible in normal operation because the `uv` fallback works — it only surfaces when `uv` is absent or slow, where a healthy environment is reported unresolvable. A test for such a reader must model reality: write the record as plain text holding the path of an executable stub interpreter, and `chmod +x` the **stub**, never the record — chmod'ing the record makes the bug undetectable.
