#!/usr/bin/env bash
# ---
# description: Find code by meaning through the selected code engine — the stable way to locate files, symbols or definitions before editing. Describe the intent in natural language rather than guessing identifiers.
# ---
# =============================================================================
# src/agentic/codebase-index/tools/search-codebase.mcp.sh
# `search-codebase` — one verb of the codebase-index facade. The engine behind it
# (codebase-memory or opencodebase-index) is chosen by `codebase_index_provider`; this shim only declares
# the tool and hands the arguments to the dispatcher.
#
# Usage: devbot tool search-codebase <query> [--limit <n>] [--project <dir|name>]
# =============================================================================

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name": "search-codebase", "description": "Find code by meaning through the selected code engine \u2014 the stable way to locate files, symbols or definitions before editing. Describe the intent in natural language rather than guessing identifiers.", "parameters": {"type": "object", "properties": {"args": {"type": "array", "items": {"type": "string"}, "description": "CLI args: <query> [--limit <n>] [--project <dir|name>]"}}, "required": ["args"]}}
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

exec python3 "${SCRIPT_DIR}/codebase-index.py" "search-codebase" "$@"
