#!/usr/bin/env bash
# src/agentic/autobot/tools/autobot/autobot.sh
# Thin CLI wrapper — delegates to autobot.ts via bun.
# description: Run one AutoBot tick, comment on a ticket, or message the user over Slack.

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name":"autobot","description":"Run one AutoBot tick, comment on a ticket, or message the user over Slack","parameters":{"type":"object","properties":{"args":{"type":"array","items":{"type":"string"},"description":"CLI args: tick | cleanup | comment [--no-mention] [--ticket KEY] <text> | say [--ask --phase <phase>] [--ticket KEY] <message>"}},"required":["args"]}}
JSON
    exit 0
    ;;
esac

# Resolve symlinks where `readlink -f` exists; macOS/BSD has none.
_src="${BASH_SOURCE[0]}"
if command -v readlink >/dev/null 2>&1 && readlink -f "$_src" >/dev/null 2>&1; then
  _src="$(readlink -f "$_src")"
fi
SCRIPT_DIR="$(cd "$(dirname "$_src")" && pwd)"

exec bun run "${SCRIPT_DIR}/jirabot.ts" "$@"
