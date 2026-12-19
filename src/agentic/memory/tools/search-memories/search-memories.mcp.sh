#!/usr/bin/env bash
# ---
# description: Search the memory vault and return bounded snippets (path, title, score and the relevant excerpt); pass --full for complete bodies. Searches memories indexed by the configured engine (md-search semantic local embeddings, or mdctx/qmd keyword BM25) — no GPU or LLM server required. Branch-aware: refreshes the index first when it was built for a different git branch or checkout.
# ---
# =============================================================================
# src/agentic/memory/tools/search-memories/search-memories.mcp.sh
# CLI wrapper for the search-memories tool — searches the memory vault and
# returns bounded snippets to stdout (--full returns complete bodies).
#
# Usage:
#   devbot tool search-memories billing erp
#   devbot tool search-memories "planning workflow"
#   devbot tool search-memories billing erp --json
#   devbot tool search-memories billing --collection myproject --max-results 10
#   devbot tool search-memories billing --project kosmos
#
# Positional arguments are treated as search queries (one per word/phrase).
# Defaults:
#   --format: markdown (shell default; JS tool defaults to json)
#
# Parameters:
# - query (string, required): search query or JSON array string e.g. '["planning","workflow"]' or 'billing'
# - collection (string, optional): QMD collection name (default: auto-detected from devbot.jsonc)
# - max-results (number, optional): max files to return (default: 5)
# - focus (string, optional, repeatable): path the session is touching; in a
#   polyrepo project it selects the project(s) whose vault is searched too
# - project (string, optional): directory or registered project name whose vault
#   to search (default: the current directory's project)
# - format (string, optional): 'json' (default) or 'markdown'
# =============================================================================

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name":"search-memories","description":"Search the memory vault and return bounded snippets — path, title, score and the most relevant excerpt — so a long note cannot flood the response; pass --full for complete bodies. Searches the project vault, the shared global store, and every collection configured under memory_collections, using the configured engine (md-search semantic local embeddings, or mdctx/qmd keyword BM25) — no GPU or LLM server required. Branch-aware: refreshes the index first when it was built for a different git branch or checkout. In a polyrepo project, --focus scopes the project vaults to the touched project(s) plus the polyrepo; global and custom collections are always searched.","parameters":{"type":"object","properties":{"args":{"type":"array","items":{"type":"string"},"description":"argv array for the search-memories CLI, e.g. [\"billing\", \"--max-results\", \"5\"]; positional words are the query; flags: --collection <name>, --max-results <n>, --focus <path>, --project <dir|name>, --full, --json"}},"required":["args"]}}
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

TOOL_SCRIPT="${SCRIPT_DIR}/search-memories.py"

if [[ ! -f "${TOOL_SCRIPT}" ]]; then
  echo "FATAL: search-memories.py not found at ${TOOL_SCRIPT}" >&2
  exit 1
fi

# Parse args: positional args become --query values; flags pass through.
FORMAT="markdown"
QUERIES=()
EXTRA_ARGS=()
SKIP_NEXT=false

for i in "$@"; do
  # When previous arg was a two-token flag (--collection, --max-results, --format),
  # this value token belongs to that flag, not to QUERIES.
  if $SKIP_NEXT; then
    SKIP_NEXT=false
    EXTRA_ARGS+=("${i}")
    continue
  fi
  case "${i}" in
    --markdown)
      FORMAT="markdown" ;;
    --json)
      FORMAT="json" ;;
    --format|--collection|--max-results|--query|--focus|--project)
      EXTRA_ARGS+=("${i}")
      SKIP_NEXT=true ;;
    --format=*)
      FORMAT="${i#--format=}" ;;
    --collection=*|--max-results=*|--query=*|--focus=*|--project=*)
      EXTRA_ARGS+=("${i}") ;;
    --*)
      EXTRA_ARGS+=("${i}") ;;
    *)
      QUERIES+=("${i}") ;;
  esac
done

CMD=("python3" "${TOOL_SCRIPT}" "--format" "${FORMAT}")

for q in "${QUERIES[@]}"; do
  CMD+=("--query" "${q}")
done

CMD+=("${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}")

exec "${CMD[@]}"
