#!/usr/bin/env bash
# ---
# description: Create a work-item root under memory/work/todo/ with its backlog.md, reusing the root already holding the same slug, and print the path
# ---
# =============================================================================
# src/agentic/devbot/tools/work-item-create.mcp.sh
# CLI wrapper for `work_item.py create`.
#
# Usage:
#   work-item-create.mcp.sh --title "Add the thing" [--brief "Why"] [--project <path|name>]
#
# Exit: 0 created or reused, 1 refused, 2 usage.
#
# Dependencies: python3, bash, the devbot-cli project-for-path tool
# =============================================================================

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name":"work-item-create","description":"Create a work-item root under <devbot_dir>/memory/work/todo/ with its backlog.md, using the vault's YYYYMMDD-HHMMSS-NN-<slug> naming; a root already holding the same slug under todo/ or active/ is reused, never duplicated. Prints the path it acted on. --project is required in a polyrepo session only.","parameters":{"type":"object","properties":{"args":{"type":"array","items":{"type":"string"},"description":"CLI arguments: --title <text> [--brief <text>] [--slug <slug>] [--project <path|name>]."}},"required":["args"]}}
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

exec python3 "${SCRIPT_DIR}/work_item.py" create "$@"
