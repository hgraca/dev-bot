#!/usr/bin/env bash
# ---
# description: Report the memory notes a checkout holds unpublished, pending or landed — classify every dirty vault path against HEAD, the default branch and the open memories pull requests
# ---
# =============================================================================
# src/agentic/memory/tools/memory-residue/memory-residue.mcp.sh
# CLI wrapper for memory-residue — what a wrap-up needs to drain its vault.
#
#   ## Memory residue
#   **orphan** — unpublished, hand to `devbot:commit-memories`:
#   - `.agents/memory/latent/ADRs/x.md` (modified)
#   **pending** — an open memories pull request holds them:
#   - `.agents/memory/latent/learnings/y.md` (PR #289)
#   **landed** — on the default branch, pull to clear:
#   - `.agents/memory/latent/learnings/z.md` (modified)
#
# Usage:
#   memory-residue.mcp.sh                        # markdown, this checkout
#   memory-residue.mcp.sh --json                 # the shape commit-memories reads
#   memory-residue.mcp.sh --cwd ../other         # classify another checkout
#   memory-residue.mcp.sh --pr 289=chore/...     # name a pull request without gh
#
# Exit: 0 always — a sweeping tool never fails a finish flow. 2 on a bad argument.
# Dependencies: python3, git; gh for pull-request discovery (optional)
# =============================================================================

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name":"memory-residue","description":"Report the memory notes a checkout holds unpublished, pending or landed: classifies every dirty path under the project vault and the global memory store against HEAD, the default branch and the pull requests the memory publisher titles as its own. `orphan` means every ref was read and none holds the content, so a wrap-up must publish it; `pending` means an open memories pull request already carries it; `landed` means the default branch has it and a pull clears the checkout; `unknown` means a ref could not be read, so nothing is proven and nothing may be published. Pass --json for the machine-readable shape `devbot:commit-memories` reads, --cwd to classify another checkout, or --pr N=BRANCH to name a pull request without gh.","parameters":{"type":"object","properties":{"args":{"type":"array","items":{"type":"string"},"description":"CLI args: [--cwd DIR|NAME] [--vault REL] [--store REL] [--pr N=BRANCH]... [--json]"}},"required":["args"]}}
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

if [[ ! -f "${SCRIPT_DIR}/memory-residue.py" ]]; then
  echo "ERROR: memory-residue.py not found beside ${BASH_SOURCE[0]}" >&2
  exit 1
fi

exec python3 "${SCRIPT_DIR}/memory-residue.py" "$@"
