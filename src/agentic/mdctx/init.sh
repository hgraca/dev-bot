#!/usr/bin/env bash
# =============================================================================
# src/agentic/mdctx/init.sh
# Set up mdctx for a project: build the project's markdown-memory index.
#
# mdctx is a zero-ML-dependency keyword index (RAKE + BM25) over a directory of
# markdown files. This init script:
#   1. Checks the mdctx CLI is installed
#   2. Builds an incremental index over <devbot-dir>/memory/latent, written to
#      ${DEV_BOT_ROOT}/storage/.mdctx/projects/<project>.json (explicit -o — the
#      index must never pollute the latent corpus it indexes)
#   3. Removes a legacy in-checkout <project>/.mdctx index and its exclude
#
# The shared global store (DEV_BOT_ROOT/storage/global-memories) is indexed by
# the memory module's init.sh (it owns that store); this script covers only the
# per-project latent corpus. mdctx does not follow symlinks, so the
# memory/latent/global symlink is NOT covered here — hence the separate global index.
#
# Usage:
#   init.sh                         # init in current directory
#   init.sh /path/to/project        # init in specified project
#
# GATE: Must work on Ubuntu, Fedora, and macOS.
# =============================================================================

set -euo pipefail

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=./functions.sh
source "${MODULE_DIR}/functions.sh"

# ── Resolve paths ─────────────────────────────────────────────────────────────

PROJECT_DIR="$(cd "${1:-$(pwd)}" && pwd)"

_header_3 "mdctx init — $(basename "${PROJECT_DIR}")"

if ! _devbot_ensure_memory_engine_binary mdctx; then
  _warn "mdctx CLI could not be installed — check npm and network access"
  exit 1
fi

_ok "mdctx CLI: $(mdctx --version 2>/dev/null || echo 'installed')"

# ── Check vault exists ────────────────────────────────────────────────────────

DEVBOT_DIR="$(_devbot_get_project_dir "${PROJECT_DIR}")"
CONVENTIONAL_MEMORY="${PROJECT_DIR}/${DEVBOT_DIR}/memory/latent"
MEMORY_DIR="$(_devbot_memory_collection_field "${PROJECT_DIR}" project path)"
[[ -n "${MEMORY_DIR}" ]] || MEMORY_DIR="${CONVENTIONAL_MEMORY}"
INDEX_FILE="$(_devbot_memory_collection_field "${PROJECT_DIR}" project index)"
[[ -n "${INDEX_FILE}" ]] || INDEX_FILE="${DEV_BOT_ROOT}/storage/.mdctx/projects/$(basename "${PROJECT_DIR}").json"

if [[ ! -d "${MEMORY_DIR}" ]]; then
  if [[ "${MEMORY_DIR}" == "${CONVENTIONAL_MEMORY}" ]]; then
    # mdctx sorts before the memory module, so on a fresh init the vault does
    # not exist yet — create it so the project index still builds.
    mkdir -p "${MEMORY_DIR}"
    _ok "Created memory directory: ${MEMORY_DIR}"
  else
    _warn "Configured project collection path is missing: ${MEMORY_DIR}"
    exit 0
  fi
else
  _ok "Memory directory: ${MEMORY_DIR}"
fi

# ── Build project index ───────────────────────────────────────────────────────

mkdir -p "$(dirname "${INDEX_FILE}")"

_header_3 "Building mdctx project index"

# Incremental + hash-cached: unchanged files are skipped, so re-runs are cheap
# and byte-stable (no spurious diffs). Never run `mdctx init` here — it
# installs git hooks + a CI workflow into the project (devbot policy: our
# manifests/lifecycle own registration, not the engine's auto-config).
# The index lock is machine-wide and shared with the reindex engine: taking it
# keeps this build from publishing an older index over a newer one (and lets
# the engine use one reusable sibling path).
if ! _devbot_lock_memory_index; then
  _warn "could not take the memory index lock — skipping the project index build"
else
  if _devbot_mdctx_build "${MEMORY_DIR}" "${INDEX_FILE}" 2>&1 | sed 's/^/  /'; then
    _ok "mdctx project index written: ${INDEX_FILE}"
  else
    _error "mdctx build failed — check mdctx is installed (install.sh) and the memory dir is readable."
    exit 1
  fi
fi

# ── Remove a legacy in-checkout index ─────────────────────────────────────────

# The index lives in dev-bot storage now, so an older install's
# <project>/.mdctx/context-index.json is stale. Only the generated file is ours
# to remove; the directory goes only when that leaves it empty.
if [[ -f "${PROJECT_DIR}/.mdctx/context-index.json" ]]; then
  if rm -f "${PROJECT_DIR}/.mdctx/context-index.json" 2>/dev/null; then
    _ok "Removed legacy ${PROJECT_DIR}/.mdctx/context-index.json"
  else
    _warn "Could not remove legacy ${PROJECT_DIR}/.mdctx/context-index.json"
  fi
fi
if [[ -d "${PROJECT_DIR}/.mdctx" && -z "$(ls -A "${PROJECT_DIR}/.mdctx" 2>/dev/null)" ]]; then
  rmdir "${PROJECT_DIR}/.mdctx" 2>/dev/null && _ok "Removed empty ${PROJECT_DIR}/.mdctx"
fi

if [[ -e "${PROJECT_DIR}/.git" ]] || git -C "${PROJECT_DIR}" rev-parse --git-dir >/dev/null 2>&1; then
  if _remove_gitignore_section "$(_devbot_git_exclude_path "${PROJECT_DIR}")" \
    "# >>> DEVBOT - mdctx" \
    "# <<< DEVBOT - mdctx"
  then
    _ok ".git/info/exclude updated (.mdctx section removed)"
  else
    _skip ".git/info/exclude has no .mdctx section"
  fi
fi

_ok "mdctx init complete for $(basename "${PROJECT_DIR}")"
