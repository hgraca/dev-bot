#!/usr/bin/env bash
# =============================================================================
# src/agentic/memory/init.sh
# Initialises the memory system for a project:
#   Scaffolds the <devbot-dir>/memory/ vault directory hierarchy
#
# Memory capture is triggered by the primary agent's finish flow (see the
# `agent-communication` skill), not by a git-commit hook.
#
# Idempotent — safe to re-run at any time.
#
# GATE: Must work on Ubuntu, Fedora, and macOS.
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The shipped global-memories knowledge base lives at the repo root under
# storage/ (tracked via a .gitignore exception despite storage/*).
DEV_BOT_ROOT="${DEV_BOT_ROOT:-$(cd "${SCRIPT_DIR}/../../.." && pwd)}"
GLOBAL_MEMORIES_DIR="${DEV_BOT_ROOT}/storage/global-memories"

# shellcheck source=./functions.sh
source "${SCRIPT_DIR}/functions.sh"

# ── Resolve project root ──────────────────────────────────────────────────────
_resolve_root() {
  local dir="$SCRIPT_DIR"
  while [[ "$dir" != "/" ]]; do
    if [[ -f "$dir/.git" || -f "$dir/opencode.jsonc" || -d "$dir/.claude" ]]; then
      echo "$dir"
      return 0
    fi
    dir="$(dirname "$dir")"
  done

  pwd
}

# ── Shared global store registration ─────────────────────────────────────────
# Neither engine follows symlinks, so the latent/global symlink is never
# indexed — each engine must register the REAL global-memories path:
#   - qmd:       a "dev-bot-global" collection pointing at the real path (fixed
#                shared name — all projects share the same global knowledge base)
#   - mdctx:     a flat keyword index at ${DEV_BOT_ROOT}/storage/.mdctx
#   - md-search: a SQLite vector index at ${DEV_BOT_ROOT}/storage/.md-search
#                (both gitignored: .gitignore has storage/* except global-memories/)
# audit-25 F6: registration failure must surface loudly — a silently
# swallowed '&& _ok' left the global store unreachable on a fresh install
# with no visible error (only the absence of the collection/index).
#
# Writes machine-wide state. `devbot init --all -j N` defers it per worker
# (DEV_BOT_DEFER_GLOBAL_MEMORY=1) and runs it once in the parent, so parallel
# workers never race on the same collection or index. The gate lives at the
# _scaffold_vault call site, not here: `--global-only` and the parent always
# need the registration to run.
_register_global_memories() {
  local target_path="${1:-.}"
  [[ "${target_path}" != /* ]] && target_path="$(pwd)/${target_path}"

  local global_memories_dir global_index provider
  global_memories_dir="$(_devbot_memory_collection_field "${target_path}" global path)"
  [[ -n "${global_memories_dir}" ]] || global_memories_dir="${GLOBAL_MEMORIES_DIR}"
  global_index="$(_devbot_memory_collection_field "${target_path}" global index)"
  if [[ -z "${global_index}" ]]; then
    if [[ "$(_devbot_get_memory_search_provider "${target_path}")" == "md-search" ]]; then
      global_index="${DEV_BOT_ROOT}/storage/.md-search/index.db"
    else
      global_index="${DEV_BOT_ROOT}/storage/.mdctx/context-index.json"
    fi
  fi

  provider="$(_devbot_get_memory_search_provider "${target_path}")"

  if ! _devbot_ensure_memory_engine_binary "${provider}"; then
    _warn "${provider} not installed — skipping global index build (run 'devbot install' first)"
    return 0
  fi
  if [[ "${provider}" == "md-search" ]]; then
    if ! _devbot_ensure_md_search_model; then
      _warn "md-search embedding model unavailable — skipping global index build"
      return 0
    fi
  fi

  # The index and the collection store are machine-wide: a reindex, a bare
  # `devbot` start and an `init --all` worker can all write them at once. The
  # lock is held until this process exits, which is what every caller relies on.
  if ! _devbot_lock_memory_index; then
    _warn "could not take the memory index lock — skipping global store registration"
    return 0
  fi

  if [[ "${provider}" == "mdctx" ]]; then
    mkdir -p "$(dirname "${global_index}")"
    if _devbot_mdctx_build "${global_memories_dir}" "${global_index}" >/dev/null 2>&1; then
      _ok "mdctx global index written (${global_index})"
    else
      _warn "Could not build mdctx global index for ${global_memories_dir}"
      _warn "The global memory store will be unreachable via search-memories — check that mdctx is installed."
    fi
    return 0
  fi

  if [[ "${provider}" == "md-search" ]]; then
    mkdir -p "$(dirname "${global_index}")"
    if _devbot_md_search_build "${global_memories_dir}" "${global_index}" >/dev/null 2>&1; then
      _ok "md-search global index written (${global_index})"
    else
      _warn "Could not build md-search global index for ${global_memories_dir}"
      _warn "The global memory store will be unreachable via search-memories — check that md-search is installed."
      _warn "If the embedding model changed, rebuild with: md-search index ${global_memories_dir} --force --db-path ${global_index}"
    fi
    return 0
  fi

  local global_collection="dev-bot-global"
  local released=""

  if qmd collection show "${global_collection}" >/dev/null 2>&1; then
    local current_global
    current_global="$(qmd collection show "${global_collection}" 2>/dev/null | awk '/^[[:space:]]*Path:/{sub(/^[[:space:]]*Path:[[:space:]]*/, ""); print; exit}')"
    if [[ -z "${current_global}" ]]; then
      _warn "Could not read the root of QMD collection '${global_collection}'"
    elif [[ "${current_global}" == "${global_memories_dir}" ]]; then
      _skip "QMD collection '${global_collection}' already exists"
    else
      released="$(_devbot_release_custom_at_path "${global_memories_dir}")"
      if ! qmd collection remove "${global_collection}" >/dev/null 2>&1; then
        _devbot_restore_custom_at_path "${released}" "${global_memories_dir}"
        _warn "Could not repoint QMD collection '${global_collection}' to ${global_memories_dir}"
        _warn "The global memory store will be unreachable via search-memories — check that qmd is installed."
      elif qmd collection add "${global_memories_dir}" --name "${global_collection}" >/dev/null 2>&1; then
        _ok "QMD collection '${global_collection}' repointed to ${global_memories_dir}"
      else
        qmd collection add "${current_global}" --name "${global_collection}" >/dev/null 2>&1 || true
        _devbot_restore_custom_at_path "${released}" "${global_memories_dir}"
        _warn "Could not repoint QMD collection '${global_collection}'; restored ${current_global}"
      fi
    fi
  else
    released="$(_devbot_release_custom_at_path "${global_memories_dir}")"
    if qmd collection add "${global_memories_dir}" --name "${global_collection}" >/dev/null 2>&1; then
      _ok "QMD collection '${global_collection}' created"
    else
      _devbot_restore_custom_at_path "${released}" "${global_memories_dir}"
      _warn "Could not register QMD collection '${global_collection}' for ${global_memories_dir}"
      _warn "The global memory store will be unreachable via search-memories — check that qmd is installed."
    fi
  fi
}

# ── Step 1: Scaffold vault from template ────────────────────────────────────
_scaffold_vault() {
  local target_path="${1:-.}"
  local tmpl_src="${SCRIPT_DIR}/skills/memory-management/_tmpl"

  # Resolve to absolute path
  [[ "${target_path}" != /* ]] && target_path="$(pwd)/${target_path}"

  local devbot_dir
  devbot_dir="$(_devbot_get_project_dir "${target_path}")"
  local vault="${target_path}/${devbot_dir}/memory"
  local global_memories_dir
  global_memories_dir="$(_devbot_memory_collection_field "${target_path}" global path)"
  [[ -n "${global_memories_dir}" ]] || global_memories_dir="${GLOBAL_MEMORIES_DIR}"

  echo
  _info "memory — vault scaffolding at ${target_path}"

  if [[ ! -d "$tmpl_src" ]]; then
    echo "  ${TEXT_BOLD}${TEXT_YELLOW}⚠${TEXT_CLEAR}  Template not found at ${tmpl_src}" >&2
    return 1
  fi

  mkdir -p "$vault"

  # Preemptive skill loading manifests are retired; remove leftovers from
  # earlier installs, including the legacy misnamed variant (audit-21).
  local retired
  for retired in \
    "${vault}/active/preemptive-skill-loading-list.md" \
    "${vault}/active/preemptive-skill-loading.md"; do
    if [[ -f "${retired}" || -L "${retired}" ]]; then
      rm -f "${retired}"
      _ok "Removed retired $(basename "${retired}")"
    fi
  done

  # Seed the template without clobbering, so per-project content survives a
  # reinit — e.g. a curated active/memory.md — that would otherwise be
  # overwritten by the template default on every `devbot reinit`
  # (audit-22). A recursive copy that only creates missing entries: `cp -n` is
  # non-portable across coreutils/BSD (audit-80 N6) and `--update=none` needs
  # coreutils >= 9.3.
  _seed_noclobber() {
    local src="$1" dest="$2" item base
    mkdir -p "${dest}"
    while IFS= read -r -d '' item; do
      base="$(basename "${item}")"
      if [[ -d "${item}" && ! -L "${item}" ]]; then
        _seed_noclobber "${item}" "${dest}/${base}"
      elif [[ ! -e "${dest}/${base}" && ! -L "${dest}/${base}" ]]; then
        cp -R "${item}" "${dest}/${base}"
      fi
    done < <(find "${src}" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
  }
  _seed_noclobber "${tmpl_src}" "$vault"

  # Symlink global-memories to the dev-bot central store
  # Remove first if it exists as a real dir (from template copy or prior run)
  [[ -e "${vault}/latent/global" && ! -L "${vault}/latent/global" ]] && rm -rf "${vault}/latent/global"
  if ln -sfn "${global_memories_dir}" "${vault}/latent/global"; then
    _ok "Global memories linked (${vault}/latent/global → ${global_memories_dir})"
  else
    _warn "Could not create global memories symlink at ${vault}/latent/global"
  fi

  # The shared store is registered after the vault exists, but it is
  # machine-wide state: `init --all -j N` defers it here and the parent runs it
  # once, so parallel workers never race on the same collection or index.
  if [[ "${DEV_BOT_DEFER_GLOBAL_MEMORY:-0}" == "1" ]]; then
    _skip "memory — global store registration deferred to the parent (init --all)"
  else
    _register_global_memories "${target_path}"
  fi

  _ok "Vault scaffolded at ${target_path}"
}

# Source shared gitignore library
_upsert_section() {
  # shellcheck source=../../_shared/functions.sh
  source "${SCRIPT_DIR}/../../_shared/functions.sh" && \
  _upsert_gitignore_section "$@"
}

_ensure_gitignore() {
  local project_dir="${1:-.}"
  [[ "${project_dir}" != /* ]] && project_dir="$(pwd)/${project_dir}"
  local exclude
  exclude="$(_devbot_git_exclude_path "${project_dir}")"
  mkdir -p "$(dirname "$exclude")"

  echo
  _info "memory — .git/info/exclude"

  local devbot_dir
  devbot_dir="$(_devbot_get_project_dir "${project_dir}")"

  # Read commit_memory with project-first, global-fallback precedence
  # (defaults to false when unset in both configs)
  local commit_memory
  commit_memory="$(_devbot_get_workspace_config "commit_memory" "${project_dir}")"

  local -a gitignore_paths=("!${devbot_dir}")

  # Only blanket-ignore memory if commit_memory is false
  if [[ "${commit_memory}" != "true" ]]; then
    gitignore_paths+=("${devbot_dir}/memory")
  fi

  gitignore_paths+=(
    "${devbot_dir}/memory/latent/global"
    "${devbot_dir}/memory/thinking"
    "${devbot_dir}/memory/work"
  )

  if _upsert_section "${exclude}" \
    "# >>> DEVBOT - memory" \
    "# <<< DEVBOT - memory" \
    "${gitignore_paths[@]}"
  then
    if [[ -f "${exclude}" ]]; then
      _ok ".git/info/exclude updated"
    else
      _ok ".git/info/exclude created"
    fi
  else
    _skip ".git/info/exclude upsert failed"
  fi
}

# ── main ──────────────────────────────────────────────────────────────────────
main() {
  local target="${1:-.}"

  # `--global-only` is the parent's entry point for `init --all -j N`: register
  # the shared store once, without touching any project's vault.
  if [[ "${target}" == "--global-only" ]]; then
    shift
    _register_global_memories "${1:-.}"
    return 0
  fi

  [[ "${target}" != /* ]] && target="$(pwd)/${target}"

  _ok "Target project: ${target}"

  _scaffold_vault "$target"
  _ensure_gitignore "$target"
}

main "$@"
