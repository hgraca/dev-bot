#!/usr/bin/env bash
# ---
# description: Run a read-only graph query (Cypher) against the indexed code graph for multi-hop relationships the other verbs do not cover. Answer an unsupported envelope when the selected engine has no graph.
# ---
# =============================================================================
# src/agentic/codebase-index/tools/query-codebase-graph.mcp.sh
# `query-codebase-graph` — one verb of the codebase-index facade. The engine behind it
# (codebase-memory or opencodebase-index) is chosen by `codebase_index_provider`; this shim only declares
# the tool and hands the arguments to the dispatcher.
#
# Usage: devbot tool query-codebase-graph <cypher> [--max-rows <n>] [--project <dir|name>]
# =============================================================================

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name": "query-codebase-graph", "description": "Run a read-only graph query (Cypher) against the indexed code graph for multi-hop relationships the other verbs do not cover. Answer an unsupported envelope when the selected engine has no graph.", "parameters": {"type": "object", "properties": {"args": {"type": "array", "items": {"type": "string"}, "description": "CLI args: <cypher> [--max-rows <n>] [--project <dir|name>]"}}, "required": ["args"]}}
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

exec python3 "${SCRIPT_DIR}/codebase-index.py" "query-codebase-graph" "$@"
