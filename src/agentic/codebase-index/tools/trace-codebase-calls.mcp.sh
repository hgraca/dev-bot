#!/usr/bin/env bash
# ---
# description: Trace the call graph around a symbol: who calls it (callers) and what it calls (callees), to whatever depth the engine supports.
# ---
# =============================================================================
# src/agentic/codebase-index/tools/trace-codebase-calls.mcp.sh
# `trace-codebase-calls` — one verb of the codebase-index facade. The engine behind it
# (codebase-memory or opencodebase-index) is chosen by `codebase_index_provider`; this shim only declares
# the tool and hands the arguments to the dispatcher.
#
# Usage: devbot tool trace-codebase-calls <symbol> [--direction callers|callees|both] [--depth <n>] [--project <dir|name>]
# =============================================================================

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name": "trace-codebase-calls", "description": "Trace the call graph around a symbol: who calls it (callers) and what it calls (callees), to whatever depth the engine supports.", "parameters": {"type": "object", "properties": {"args": {"type": "array", "items": {"type": "string"}, "description": "CLI args: <symbol> [--direction callers|callees|both] [--depth <n>] [--project <dir|name>]"}}, "required": ["args"]}}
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

exec python3 "${SCRIPT_DIR}/codebase-index.py" "trace-codebase-calls" "$@"
