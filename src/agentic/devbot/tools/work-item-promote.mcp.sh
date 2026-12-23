#!/usr/bin/env bash
# ---
# description: Promote a work-item root from memory/work/todo/ to memory/work/active/ and print the new path; an epic's story folders travel with it and a nested story root is refused
# ---
# =============================================================================
# src/agentic/devbot/tools/work-item-promote.mcp.sh
# CLI wrapper for `work_item.py promote`.
#
# Usage:
#   work-item-promote.mcp.sh --root <path|name> [--project <path|name>]
#
# Exit: 0 promoted or already active, 1 refused, 2 usage.
#
# Dependencies: python3, bash, the devbot-cli project-for-path tool
# =============================================================================

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name":"work-item-promote","description":"Promote a work-item root from <devbot_dir>/memory/work/todo/ to memory/work/active/, preserving its name and printing the new path. An epic root travels whole with its story folders; a folder nested inside an epic root is refused, naming the epic root to promote instead. An already-active root is reported and left where it is. --project is required in a polyrepo session only.","parameters":{"type":"object","properties":{"args":{"type":"array","items":{"type":"string"},"description":"CLI arguments: --root <path|name> [--project <path|name>]."}},"required":["args"]}}
JSON
    exit 0
    ;;
esac

SOURCE="${BASH_SOURCE[0]}"
while [[ -L "$SOURCE" ]]; do
  DIR="$(cd -P "$(dirname "$SOURCE")" && pwd)"
  SOURCE="$(readlink "$SOURCE")"
  [[ "$SOURCE" != /* ]] && SOURCE="$DIR/$SOURCE"
done
SCRIPT_DIR="$(cd -P "$(dirname "$SOURCE")" && pwd)"

exec python3 "${SCRIPT_DIR}/work_item.py" promote "$@"
