#!/usr/bin/env bash
# =============================================================================
# src/agentic/md-search/init.sh
# Set up md-search for a project: build the project's markdown-memory index.
#
# md-search is the semantic memory-search engine (local ONNX MiniLM embeddings
# over a SQLite vector index). This init script:
#   1. Checks the md-search CLI is installed
#   2. Builds an incremental index over <devbot-dir>/memory/latent, written to
#      ${DEV_BOT_ROOT}/storage/.md-search/projects/<project>.db
#   3. Removes a legacy in-checkout <project>/.md-search index and its exclude
#
# The shared global store (DEV_BOT_ROOT/storage/global-memories) is indexed by
# the memory module's init.sh (it owns that store); this script covers only the
# per-project latent corpus. md-search does not follow symlinks, so the
# memory/latent/global symlink is NOT covered here — hence the separate global
# index.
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

_header_3 "md-search init — $(basename "${PROJECT_DIR}")"

if ! _devbot_ensure_memory_engine_binary md-search; then
  _warn "md-search CLI could not be installed — check Bun and network access"
  exit 1
fi

_ok "md-search CLI: $(md-search --version 2>/dev/null || echo 'installed')"

if ! _devbot_ensure_md_search_model; then
  _warn "md-search models could not be prepared — check network access and model configuration"
  exit 1
fi

_ok "md-search models: ready"

# ── Check vault exists ────────────────────────────────────────────────────────

DEVBOT_DIR="$(_devbot_get_project_dir "${PROJECT_DIR}")"
CONVENTIONAL_MEMORY="${PROJECT_DIR}/${DEVBOT_DIR}/memory/latent"
MEMORY_DIR="$(_devbot_memory_collection_field "${PROJECT_DIR}" project path)"
[[ -n "${MEMORY_DIR}" ]] || MEMORY_DIR="${CONVENTIONAL_MEMORY}"
INDEX_FILE="$(_devbot_memory_collection_field "${PROJECT_DIR}" project index)"
[[ -n "${INDEX_FILE}" ]] || INDEX_FILE="${DEV_BOT_ROOT}/storage/.md-search/projects/$(basename "${PROJECT_DIR}").db"

if [[ ! -d "${MEMORY_DIR}" ]]; then
  if [[ "${MEMORY_DIR}" == "${CONVENTIONAL_MEMORY}" ]]; then
    # md-search sorts before the memory module, so on a fresh init the vault
    # does not exist yet — create it so the project index still builds.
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

_header_3 "Building md-search project index"

# Incremental + hash-cached: unchanged files are skipped, so re-runs are cheap.
# Never run `md-search init` here — it writes a project config file into the
# checkout (devbot policy: our manifests/lifecycle own registration).
# The index lock is machine-wide and shared with the reindex engine: taking it
# keeps this build from publishing an older index over a newer one.
if ! _devbot_lock_memory_index; then
  _warn "could not take the memory index lock — skipping the project index build"
else
  if _devbot_md_search_build "${MEMORY_DIR}" "${INDEX_FILE}" 2>&1 | sed 's/^/  /'; then
    _ok "md-search project index written: ${INDEX_FILE}"
  else
    _error "md-search index failed — check md-search is installed (install.sh) and the memory dir is readable."
    exit 1
  fi
fi

# ── Remove a legacy in-checkout index ─────────────────────────────────────────

# The index lives in dev-bot storage now, so an older install's
# <project>/.md-search/index.db is stale. Only the generated files are ours to
# remove — the index and the SQLite sidecars written beside it — and the
# directory goes only when that leaves it empty.
for legacy in index.db index.db-wal index.db-shm; do
  [[ -e "${PROJECT_DIR}/.md-search/${legacy}" ]] || continue
  if rm -f "${PROJECT_DIR}/.md-search/${legacy}" 2>/dev/null; then
    _ok "Removed legacy ${PROJECT_DIR}/.md-search/${legacy}"
  else
    _warn "Could not remove legacy ${PROJECT_DIR}/.md-search/${legacy}"
  fi
done
if [[ -d "${PROJECT_DIR}/.md-search" && -z "$(ls -A "${PROJECT_DIR}/.md-search" 2>/dev/null)" ]]; then
  rmdir "${PROJECT_DIR}/.md-search" 2>/dev/null && _ok "Removed empty ${PROJECT_DIR}/.md-search"
fi

if [[ -e "${PROJECT_DIR}/.git" ]] || git -C "${PROJECT_DIR}" rev-parse --git-dir >/dev/null 2>&1; then
  if _remove_gitignore_section "$(_devbot_git_exclude_path "${PROJECT_DIR}")" \
    "# >>> DEVBOT - md-search" \
    "# <<< DEVBOT - md-search"
  then
    _ok ".git/info/exclude updated (.md-search section removed)"
  else
    _skip ".git/info/exclude has no .md-search section"
  fi
fi

_ok "md-search init complete for $(basename "${PROJECT_DIR}")"
