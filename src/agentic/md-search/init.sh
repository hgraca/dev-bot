#!/usr/bin/env bash
# =============================================================================
# src/agentic/md-search/init.sh
# Set up md-search for a project: build the project's markdown-memory index.
#
# md-search is the semantic memory-search engine (local ONNX MiniLM embeddings
# over a SQLite vector index). This init script:
#   1. Checks the md-search CLI is installed
#   2. Builds an incremental index over <devbot-dir>/memory/latent, written to
#      <project>/.md-search/index.db
#   3. Excludes the project's .md-search/ dir from git (.git/info/exclude) so
#      the generated SQLite index is never committed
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
  _warn "md-search embedding model could not be prepared — check network access and model configuration"
  exit 1
fi

_ok "md-search embedding model: ready"

# ── Check vault exists ────────────────────────────────────────────────────────

DEVBOT_DIR="$(_devbot_get_project_dir "${PROJECT_DIR}")"
CONVENTIONAL_MEMORY="${PROJECT_DIR}/${DEVBOT_DIR}/memory/latent"
MEMORY_DIR="$(_devbot_memory_collection_field "${PROJECT_DIR}" project path)"
[[ -n "${MEMORY_DIR}" ]] || MEMORY_DIR="${CONVENTIONAL_MEMORY}"
INDEX_FILE="$(_devbot_memory_collection_field "${PROJECT_DIR}" project index)"
[[ -n "${INDEX_FILE}" ]] || INDEX_FILE="${PROJECT_DIR}/.md-search/index.db"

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

# ── Exclude .md-search from git ───────────────────────────────────────────────

# The index DB is a generated artifact — exclude it from the repo via the
# local (non-committed) .git/info/exclude, same pattern as the memory module's
# vault exclusion. Only meaningful when the project is a git repo.
if [[ -e "${PROJECT_DIR}/.git" ]] || git -C "${PROJECT_DIR}" rev-parse --git-dir >/dev/null 2>&1; then
  if _upsert_gitignore_section "$(_devbot_git_exclude_path "${PROJECT_DIR}")" \
    "# >>> DEVBOT - md-search" \
    "# <<< DEVBOT - md-search" \
    ".md-search"
  then
    _ok ".git/info/exclude updated (.md-search)"
  else
    _skip ".git/info/exclude upsert failed"
  fi
fi

_ok "md-search init complete for $(basename "${PROJECT_DIR}")"
