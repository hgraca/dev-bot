#!/usr/bin/env bash
# ---
# description: Summarize the indexed architecture: languages, packages, entry points, hotspots and clusters. Answer an unsupported envelope when the selected engine cannot build one.
# ---
# =============================================================================
# src/agentic/codebase-index/tools/summarize-codebase-architecture.mcp.sh
# `summarize-codebase-architecture` — one verb of the codebase-index facade. The engine behind it
# (codebase-memory or opencodebase-index) is chosen by `codebase_index_provider`; this shim only declares
# the tool and hands the arguments to the dispatcher.
#
# Usage: devbot tool summarize-codebase-architecture [--aspects <a,b>] [--project <dir|name>]
# =============================================================================

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name": "summarize-codebase-architecture", "description": "Summarize the indexed architecture: languages, packages, entry points, hotspots and clusters. Answer an unsupported envelope when the selected engine cannot build one.", "parameters": {"type": "object", "properties": {"args": {"type": "array", "items": {"type": "string"}, "description": "CLI args: [--aspects <a,b>] [--project <dir|name>]"}}, "required": ["args"]}}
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

exec python3 "${SCRIPT_DIR}/codebase-index.py" "summarize-codebase-architecture" "$@"
