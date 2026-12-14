#!/usr/bin/env bash
# ---
# description: Rebuild or refresh the code index for this checkout, using whichever code engine is selected. Incremental where the engine supports it; run it at session start or after large edits.
# ---
# =============================================================================
# src/agentic/codebase-index/tools/reindex-codebase.mcp.sh
# `reindex-codebase` — one verb of the codebase-index facade. The engine behind it
# (codebase-memory or opencodebase-index) is chosen by `codebase_index_provider`; this shim only declares
# the tool and hands the arguments to the dispatcher.
#
# Usage: devbot tool reindex-codebase [--project <dir|name>]
# =============================================================================

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name": "reindex-codebase", "timeoutMs": 1800000, "description": "Rebuild or refresh the code index for this checkout, using whichever code engine is selected. Incremental where the engine supports it; run it at session start or after large edits.", "parameters": {"type": "object", "properties": {"args": {"type": "array", "items": {"type": "string"}, "description": "CLI args: [--project <dir|name>]"}}, "required": ["args"]}}
JSON
    exit 0
    ;;
esac

SOURCE="${BASH_SOURCE[0]}"
while [[ -L "${SOURCE}" ]]; do
  DIR="$(cd -P "$(dirname "${SOURCE}")" && pwd)"
  SOURCE="$(readlink "${SOURCE}")"
  [[ "${SOURCE}" != /* ]] && SOURCE="${DIR}/${SOURCE}"
done
SCRIPT_DIR="$(cd -P "$(dirname "${SOURCE}")" && pwd)"

exec python3 "${SCRIPT_DIR}/codebase-index.py" "reindex-codebase" "$@"
