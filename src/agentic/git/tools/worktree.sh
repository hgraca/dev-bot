#!/usr/bin/env bash
# ---
# description: Isolate a task's commits in a linked git worktree under <devbot_dir>/worktrees, based on the remote default branch; used by the default `worktrees` workflow, and by `branch-fallback-worktrees` when the main checkout is busy
# ---
# =============================================================================
# src/agentic/git/tools/worktree.sh
# Deterministic half of the worktree-per-task policy. An agent runs every
# subcommand from the main checkout, and every worktree is cut from the
# *remote* default branch, not from whatever the main checkout is on (or, with
# `create --existing`, on a task branch that already exists). Only `start` and
# `resume` switch the main checkout's branch, and only when `checkout-state`
# finds it free under the `branch-fallback-worktrees` workflow.
#
#   checkout-state   — print `free` and exit 0 only when the main checkout holds
#                      no unfinished work; otherwise print `busy`, the branch
#                      and one `reason:` line per finding, and exit 3.
#   resume <branch>  — the same for an existing task branch: print where it is
#                      checked out, else refuse a busy main checkout, else switch
#                      to it and fast-forward it to its upstream.
#   start  <branch>  — under `branch-fallback-worktrees`: refuse a busy main
#                      checkout, else switch it to the default branch, pull it
#                      with --ff-only and create <branch> there.
#
#   create <branch> [--base <ref> | --existing] [--link <dir>]... [--no-link]
#                    — add a worktree under <devbot_dir>/worktrees/<slug>, on a
#                      new untracked branch <branch> based on --base <ref>
#                      (default: origin/<default>), then hard-link the
#                      dependency dirs listed by --link (default: vendor,
#                      node_modules), symlink the runtime state whose writes
#                      are shared (.kube, .certs) and copy the .env and the
#                      gitignored devbot configs each worktree derives, from the
#                      main checkout. Prints the
#                      worktree path (stdout). Refused under the `trunk`
#                      workflow.
#   enabled          — print true/false and exit 0/1 for the resolved workflow
#                      (`fallback`, exit 0, under branch-fallback-worktrees);
#                      exit 2 when the configured workflow is unknown.
#   list             — list the worktrees under <devbot_dir>/worktrees.
#   path   <branch>  — print the absolute path git registered for <branch>, read
#                      from the registration. The one way to ask.
#   push   <branch>  — push <branch> to origin and set its upstream, so it can
#                      be opened as a pull request. Nothing local is merged.
#                      Under branch-fallback-worktrees it also pushes <branch>
#                      from the main checkout when that checkout has it out.
#   remove <branch> [--keep-env]
#                    — remove the worktree for <branch>. The branch ref stays.
#                      The compose environment booted for it (`make up-worktree`)
#                      is torn down first: its containers, then the volumes and
#                      networks they were attached to (anything else wearing the
#                      project label is kept, as is a volume in use or in doubt).
#                      --keep-env leaves it running.
#
# GATE: Linux and macOS. bash >= 5.2, no GNU-only tools. git >= 2.23;
#       resume needs git >= 2.35.
# =============================================================================

set -euo pipefail

# Resolve through symlinks (the tool is exposed via the .agents/ farm).
SCRIPT_SOURCE="${BASH_SOURCE[0]}"
while [[ -L "${SCRIPT_SOURCE}" ]]; do
  _link_dir="$(cd -P "$(dirname "${SCRIPT_SOURCE}")" && pwd)"
  SCRIPT_SOURCE="$(readlink "${SCRIPT_SOURCE}")"
  [[ "${SCRIPT_SOURCE}" != /* ]] && SCRIPT_SOURCE="${_link_dir}/${SCRIPT_SOURCE}"
done
SCRIPT_DIR="$(cd -P "$(dirname "${SCRIPT_SOURCE}")" && pwd)"

# shellcheck source=../functions.sh
source "${SCRIPT_DIR}/../functions.sh"

DEFAULT_REMOTE="origin"
KNOWN_WORKFLOWS="worktrees, branch-fallback-worktrees, trunk"
# Exit 0 only for a verified-free checkout.
BUSY_STATUS=3

# Held by create or start; the EXIT trap frees it.
_LOCK_FILE=""
_LOCK_TOKEN=""

_fatal() { echo "FATAL: $*" >&2; exit 1; }
_warn() { echo "WARN: $*" >&2; }

# ── git plumbing helpers ─────────────────────────────────────────────────────

# The main checkout's root — the first `worktree list` entry of the repository
# containing <dir> (default: the current directory), so the tool behaves the
# same when invoked from inside a linked worktree. Naming the project matters in
# a polyrepo session, where the session root is a container repository and the
# task belongs to a child.
_git_root() {
  local dir="${1:-.}"
  git -C "${dir}" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p' | head -1 || true
}

# `<devbot_dir>` for the given project root (default `.agents`).
_devbot_dir_for() {
  _devbot_get_project_dir "$1"
}

# Name of the remote's default branch, resolved without writing any local ref.
# `ls-remote --symref` asks the remote directly; the local remote-tracking HEAD
# and the conventional names are fallbacks for a remote that exposes neither.
_remote_default() {
  local root="$1" name
  name="$(git -C "${root}" ls-remote --symref "${DEFAULT_REMOTE}" HEAD 2>/dev/null \
    | sed -n 's#^ref: refs/heads/\([^[:space:]]*\)[[:space:]]*HEAD$#\1#p' \
    | head -1 || true)"
  if [[ -z "${name}" ]]; then
    name="$(git -C "${root}" symbolic-ref --short "refs/remotes/${DEFAULT_REMOTE}/HEAD" 2>/dev/null || true)"
    name="${name#${DEFAULT_REMOTE}/}"
  fi
  if [[ -z "${name}" ]]; then
    if git -C "${root}" rev-parse --verify --quiet "refs/remotes/${DEFAULT_REMOTE}/main" >/dev/null; then
      name="main"
    else
      name="master"
    fi
  fi
  printf '%s\n' "${name}"
}

# Branch name → a filesystem-safe slug: every char outside [A-Za-z0-9._-]
# becomes '-', so `feat/add-login` lands in `feat-add-login/`.
_slug() {
  printf '%s' "$1" | sed 's#[^A-Za-z0-9._-]#-#g'
}

# The path git registered for a *linked* worktree of <branch>
# (full ref accepted too), or nothing. Never rebuilt.
_registered_worktree() {
  local root="$1" branch="$2" listing
  branch="${branch#refs/heads/}"
  # Read the whole listing before matching: an early
  # awk exit would SIGPIPE git under pipefail.
  listing="$(git -C "${root}" worktree list --porcelain)" || return 1
  printf '%s\n' "${listing}" \
    | awk -v want="refs/heads/${branch}" -v main="${root}" '
    /^worktree / { path = substr($0, 10); hit = 0; primary = (path == main) }
    /^branch /   { hit = (substr($0, 8) == want) && !primary }
    /^$/         { if (hit && !done) { print path; done = 1 } }
    END          { if (!done && hit) print path }
  '
}

# A path is ours when its Git dir is this repo's
# <git>/worktrees/<slug> with <branch> checked out.
_is_linked_worktree() {
  local root="$1" branch="$2" path="$3" root_git path_git head
  root_git="$(git -C "${root}" rev-parse --absolute-git-dir 2>/dev/null)" || return 1
  path_git="$(git -C "${path}" rev-parse --absolute-git-dir 2>/dev/null)" || return 1
  case "${path_git}" in
    "${root_git}/worktrees/"*) ;;
    *) return 1 ;;
  esac
  head="$(git -C "${path}" symbolic-ref --quiet --short HEAD 2>/dev/null)" || return 1
  [[ "${head}" == "${branch}" ]]
}

# The registered path for <branch>, insisting it still exists and is still
# ours: a stale or replaced directory fails later with a bare message.
_worktree_for() {
  local cmd="$1" root="$2" branch="$3" path qroot
  branch="${branch#refs/heads/}"
  path="$(_registered_worktree "${root}" "${branch}")"
  [[ -n "${path}" ]] || _fatal "${cmd}: no worktree is registered for '${branch}'"
  qroot="$(printf '%q' "${root}")"
  if [[ ! -d "${path}" ]]; then
    _fatal "${cmd}: ${path} is registered but gone — drop it with: git -C ${qroot} worktree prune"
  fi
  # prune ignores a registration whose path exists, so a replaced one
  # needs the path moved out of the way first.
  _is_linked_worktree "${root}" "${branch}" "${path}" \
    || _fatal "${cmd}: ${path} is not a live worktree of ${root} — move it aside, then: git -C ${qroot} worktree prune"
  printf '%s\n' "${path}"
}

# Keep the worktree directory out of `git status` — it lives inside the main
# checkout, so without this every worktree reads as untracked noise.
_ensure_ignored() {
  local root="$1" devbot_dir="$2" gitdir exclude
  gitdir="$(git -C "${root}" rev-parse --absolute-git-dir)"
  exclude="${gitdir}/info/exclude"
  _upsert_gitignore_section "${exclude}" \
    "# >>> DEVBOT - worktrees" \
    "# <<< DEVBOT - worktrees" \
    "${devbot_dir}/worktrees/"
}

# The effective workflow — `worktrees` (the default), `branch-fallback-worktrees`
# or `trunk` — with the retired-key compatibility and project-first precedence:
# see `_devbot_get_workflow` in src/_shared/functions.sh.
_workflow() {
  _devbot_get_workflow "$1"
}

# Hard-link the dependency dirs from the main checkout into the fresh worktree,
# so it can build and test without re-installing them. Best-effort: a missing
# source, an existing destination, or a failed copy only warns — the worktree
# stays usable.
# The dir → manifest map decides whether an install advice is followable. A
# project that declares no package.json has no `npm install` to run, so the
# missing dir is simply not used there.
_link_deps_manifest() {
  case "$1" in
    node_modules) echo package.json ;;
    vendor) echo composer.json ;;
    *) : ;;
  esac
}

_link_deps() {
  local root="$1" wt="$2"
  shift 2
  local dir src dest manifest linked=()
  for dir in "$@"; do
    src="${root}/${dir}"
    dest="${wt}/${dir}"
    if [[ ! -d "${src}" ]]; then
      manifest="$(_link_deps_manifest "${dir}")"
      if [[ -n "${manifest}" && -f "${root}/${manifest}" ]]; then
        _warn "create: no ${dir}/ in the main checkout — install it in this worktree, or there for every later one"
      else
        _warn "create: no ${dir}/ in the main checkout — skipping (--no-link drops it)"
      fi
      continue
    fi
    if [[ -e "${dest}" ]]; then
      _warn "create: ${dir}/ already exists in the worktree — skipping"
      continue
    fi
    mkdir -p "$(dirname "${dest}")" 2>/dev/null || true
    if cp -al "${src}" "${dest}" 2>/dev/null; then
      linked+=("${dir}")
    else
      rm -rf "${dest}" 2>/dev/null || true
      _warn "create: could not hard-link ${dir}/ — install dependencies in the worktree instead"
    fi
  done
  if [[ "${#linked[@]}" -gt 0 ]]; then
    _ignore_in_worktree "${wt}" "${linked[@]}"
  fi
}

# `rev-parse --git-path` answers relative to the repository when the checkout is
# the main one, and absolute from a linked worktree; anchor it so a caller
# running elsewhere cannot resolve it against its own directory.
_exclude_file_for() {
  local root="$1" rel
  rel="$(git -C "${root}" rev-parse --git-path info/exclude)"
  case "${rel}" in
    /*) printf '%s\n' "${rel}" ;;
    *) printf '%s/%s\n' "${root}" "${rel}" ;;
  esac
}

# One writer at a time on the repository's exclude file: every write rewrites
# the whole file and the merge reads it first, so two `create` runs interleaved
# would drop each other's entries. A noclobber file is the portable atomic lock;
# `create` takes it once for its whole write phase and never writes unlocked.
# Waits while the owner is alive (see _create_lock_stale) and gives up after
# two minutes — before anything has been created.
_create_lock_acquire() {
  local file="$1" cmd="${2:-create}" lock="$1.devbot-lock" tries=0 token stale
  while :; do
    token="$$.$(date +%s)"
    # noclobber makes creation and stamping one atomic step, so there is no
    # window in which a lock exists without an owner to judge it by.
    if (set -C && printf '%s\n' "${token}" > "${lock}") 2>/dev/null; then
      printf '%s' "${token}"
      return 0
    fi
    if _create_lock_stale "${lock}" "${tries}"; then
      stale="${lock}.stale.$$.${tries}"
      if mv "${lock}" "${stale}" 2>/dev/null; then
        rm -f "${stale}" 2>/dev/null || true
        continue
      fi
    fi
    tries=$((tries + 1))
    [[ "${tries}" -lt 2400 ]] \
      || _fatal "${cmd}: another run holds ${file}.devbot-lock — retry when it finishes"
    sleep 0.05
  done
}

# Stale: owner dead and stamp over 1 min, or 15 min.
# An unstamped lock waits out the same minute.
_create_lock_stale() {
  local lock="$1" tries="${2:-0}" stamp owner age
  stamp="$(sed -n 's/^[^.]*\.\([0-9][0-9]*\)$/\1/p' "${lock}" 2>/dev/null | head -1)"
  if [[ -z "${stamp}" ]]; then
    [[ "${tries}" -ge 1200 ]]
    return
  fi
  age=$(($(date +%s) - stamp))
  [[ "${age}" -gt 900 ]] && return 0
  [[ "${age}" -gt 60 ]] || return 1
  owner="$(sed -n 's/^\([0-9][0-9]*\)\..*$/\1/p' "${lock}" 2>/dev/null | head -1)"
  [[ -n "${owner}" ]] || return 0
  ! { kill -0 "${owner}" 2>/dev/null || ps -p "${owner}" >/dev/null 2>&1; }
}

# Removes the lock only while this process still owns it.
_create_lock_release() {
  local file="${1:-}" token="${2:-}" owner
  [[ -n "${file}" ]] || return 0
  owner="$(cat "${file}.devbot-lock" 2>/dev/null)" || return 0
  [[ "${owner}" == "${token}" ]] || return 0
  rm -f "${file}.devbot-lock" 2>/dev/null || true
  return 0
}

# The section's current entries, so a rewrite can add to them.
_section_entries() {
  local file="$1" start="$2" end="$3"
  [[ -f "${file}" ]] || return 0
  awk -v s="${start}" -v e="${end}" '
    $0 == s { inside = 1; next }
    $0 == e { inside = 0; next }
    inside && NF { print }
  ' "${file}"
}

# Add to a section instead of replacing it. The exclude file is the
# repository's — shared with the main checkout and every worktree — so a
# shorter list strands a link another worktree still relies on.
_upsert_section_keep() {
  local file="$1" start="$2" end="$3"
  shift 3
  local line merged=()
  while IFS= read -r line; do
    [[ -n "${line}" ]] || continue
    merged+=("${line}")
  done < <(
    { _section_entries "${file}" "${start}" "${end}"; printf '%s\n' "$@"; } \
      | awk 'NF && !seen[$0]++'
  )
  [[ "${#merged[@]}" -gt 0 ]] || return 0
  _upsert_gitignore_section "${file}" "${start}" "${end}" "${merged[@]}"
}

# A linked dir need not be in the project's .gitignore; ignore it in the
# repository's exclude (shared by every worktree) so it never shows as
# untracked in this one or blocks `remove`.
_ignore_in_worktree() {
  local wt="$1"
  shift
  local exclude dir lines=()
  exclude="$(_exclude_file_for "${wt}")"
  for dir in "$@"; do
    lines+=("${dir}/")
  done
  _upsert_section_keep "${exclude}" \
    "# >>> DEVBOT - linked dependencies" \
    "# <<< DEVBOT - linked dependencies" \
    "${lines[@]}"
}

# Runtime state the project reads but git does not carry: the kubeconfig and
# the certificates it trusts. Absent state is silent.
_link_runtime() {
  local root="$1" wt="$2"
  shift 2
  local name src dest linked=()
  for name in "$@"; do
    src="${root}/${name}"
    dest="${wt}/${name}"
    [[ -e "${src}" ]] || continue
    if [[ -e "${dest}" || -L "${dest}" ]]; then
      _warn "create: ${name} already exists in the worktree — skipping"
      continue
    fi
    if ln -s "${src}" "${dest}" 2>/dev/null; then
      linked+=("${name}")
    else
      _warn "create: could not link ${name} — link it by hand: ln -s $(printf '%q' "${src}") $(printf '%q' "${dest}")"
    fi
  done
  # Only a link that exists needs ignoring, and an empty array must not be
  # expanded: under `set -u`, bash before 4.4 makes that an unbound variable.
  [[ "${#linked[@]}" -gt 0 ]] || return 0
  _ignore_runtime_in_worktree "${wt}" "${linked[@]}"
}

# Copy, not link: the project rewrites it in place.
# A link writes through into the main checkout.
_copy_runtime() {
  local root="$1" wt="$2"
  shift 2
  local name src dest copied=()
  for name in "$@"; do
    src="${root}/${name}"
    dest="${wt}/${name}"
    [[ -e "${src}" ]] || continue
    if [[ -e "${dest}" || -L "${dest}" ]]; then
      _warn "create: ${name} already exists in the worktree — skipping"
      continue
    fi
    if cp -p "${src}" "${dest}" 2>/dev/null; then
      copied+=("${name}")
    else
      _warn "create: could not copy ${name} — copy it by hand: cp -p $(printf '%q' "${src}") $(printf '%q' "${dest}")"
    fi
  done
  [[ "${#copied[@]}" -gt 0 ]] || return 0
  _ignore_runtime_in_worktree "${wt}" "${copied[@]}"
}

# Anchored, and additive: the exclude file is the repository's, so a bare
# `.env` would hide `sub/.env` too, and a list of only this run's links would
# drop an earlier worktree's. No trailing slash either: git does not match that
# against a symlink, which would leave the link untracked and block `remove`.
_ignore_runtime_in_worktree() {
  local wt="$1"
  shift
  local exclude name lines=()
  [[ "$#" -gt 0 ]] || return 0
  exclude="$(_exclude_file_for "${wt}")"
  for name in "$@"; do
    lines+=("/${name}")
  done
  _upsert_section_keep "${exclude}" \
    "# >>> DEVBOT - linked runtime state" \
    "# <<< DEVBOT - linked runtime state" \
    "${lines[@]}"
}

# The cache gets its own section so a later link does not
# overwrite it (and vice versa).
_ignore_cache_in_worktree() {
  local wt="$1" rel="storage/cache/static_analysis"
  local exclude
  exclude="$(_exclude_file_for "${wt}")"
  _upsert_gitignore_section "${exclude}" \
    "# >>> DEVBOT - static-analysis cache" \
    "# <<< DEVBOT - static-analysis cache" \
    "${rel}/"
}

# Warm the worktree's static-analysis cache from the main
# checkout; remove copies it back before deleting.
_copy_static_cache() {
  local root="$1" wt="$2" rel="storage/cache/static_analysis"
  local src="${root}/${rel}" dest="${wt}/${rel}"
  [[ -d "${src}" ]] || return 0
  if [[ -e "${dest}" ]]; then
    _warn "create: ${rel}/ already exists — skipping cache copy"
    return 0
  fi
  mkdir -p "$(dirname "${dest}")" 2>/dev/null || true
  cp -a "${src}" "${dest}" 2>/dev/null \
    || _warn "create: could not copy ${rel}/ — static analysis will rebuild it"
}

_stage_static_cache() {
  local wt="$1" staging="$2" rel="storage/cache/static_analysis"
  local src="${wt}/${rel}"
  [[ -d "${src}" ]] || return 0
  cp -a "${src}" "${staging}/" 2>/dev/null && return 0
  return 1
}

_merge_static_cache() {
  local staging="$1" root="$2" rel="storage/cache/static_analysis"
  local src="${staging}/static_analysis" dest="${root}/${rel}"
  [[ -d "${src}" ]] || return 0
  mkdir -p "${dest}" 2>/dev/null || true
  cp -a "${src}/." "${dest}/" 2>/dev/null && return 0
  _warn "remove: could not merge the static cache back"
  return 1
}

# A fresh worktree can be briefly unreadable on some
# filesystems; retry, then fail instead of lying.
_await_usable() {
  local path="$1" branch="$2" attempt=0
  until git -C "${path}" rev-parse --show-toplevel >/dev/null 2>&1; do
    attempt=$((attempt + 1))
    if [[ "${attempt}" -ge 5 ]]; then
      _fatal "create: ${path} is registered but not readable — the branch and worktree exist; resolve it with: worktree.sh path ${branch}"
    fi
    sleep 0.2
  done
}

# ── create ───────────────────────────────────────────────────────────────────

cmd_create() {
  local branch="" no_link=false base="" project="" existing=false
  local links=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --existing)
        existing=true
        shift
        ;;
      --base)
        [[ -n "${2:-}" ]] || _fatal "create: --base requires a <ref>"
        base="$2"
        shift 2
        ;;
      --project)
        [[ -n "${2:-}" ]] || _fatal "create: --project requires a <dir>"
        [[ -d "${2}" ]] || _fatal "create: --project '${2}' is not a directory"
        project="$2"
        shift 2
        ;;
      --link)
        [[ -n "${2:-}" ]] || _fatal "create: --link requires a <dir>"
        case "${2}" in
          /*) _fatal "create: --link <dir> must be a relative path, got '${2}'" ;;
        esac
        case "/${2}/" in
          */../*) _fatal "create: --link <dir> must not contain '..', got '${2}'" ;;
        esac
        links+=("$2")
        shift 2
        ;;
      --no-link)
        no_link=true
        shift
        ;;
      -h | --help)
        _usage
        return 0
        ;;
      -*)
        _fatal "create: unknown option '$1'"
        ;;
      *)
        [[ -z "${branch}" ]] || _fatal "create: unexpected argument '$1'"
        branch="$1"
        shift
        ;;
    esac
  done
  [[ -n "${branch}" ]] || _fatal "create: <branch> is required"

  # Defaults apply only when neither --link nor --no-link was given.
  local link_dirs=()
  if [[ "${no_link}" == "true" ]]; then
    link_dirs=()
  elif [[ "${#links[@]}" -gt 0 ]]; then
    link_dirs=("${links[@]}")
  else
    link_dirs=(vendor node_modules)
  fi

  local root devbot_dir default base_ref slug path base_sha
  root="$(_git_root "${project}")"
  [[ -n "${root}" ]] || _fatal "create: not inside a git repository"
  if [[ "$(_devbot_get_workspace_config "type" "${root}")" == "polyrepo" ]]; then
    _fatal "create: ${root} is a polyrepo project, not a codebase — pass --project <owning-project> to create the worktree there"
  fi
  if ! git -C "${root}" rev-parse --verify --quiet HEAD >/dev/null; then
    _fatal "create: ${root} has no commits — make an initial commit before creating a worktree"
  fi
  local workflow
  workflow="$(_workflow "${root}")"
  case "${workflow}" in
    worktrees | branch-fallback-worktrees) ;;
    trunk) _fatal "create: this project follows the trunk workflow — commit on the default branch instead" ;;
    *) _fatal "create: unknown workflow '${workflow}' — known workflows: ${KNOWN_WORKFLOWS}" ;;
  esac
  devbot_dir="$(_devbot_dir_for "${root}")"
  default="$(_remote_default "${root}")"
  [[ -n "${default}" ]] || _fatal "create: could not resolve the remote default branch"
  base_ref="${base:-${DEFAULT_REMOTE}/${default}}"
  [[ "${base_ref}" != -* ]] || _fatal "create: --base must not start with '-'"

  slug="$(_slug "${branch}")"
  path="${root}/${devbot_dir}/worktrees/${slug}"

  [[ ! -e "${path}" ]] || _fatal "create: worktree path already exists: ${path}"
  if [[ "${existing}" == true ]]; then
    [[ -z "${base}" ]] || _fatal "create: --existing keeps the branch's own history — drop --base"
    [[ "${branch}" != "${default}" ]] || _fatal "create: '${default}' is the default branch, not a task branch"
    git -C "${root}" show-ref --verify --quiet "refs/heads/${branch}" \
      || _fatal "create: --existing needs a local branch '${branch}' — run resume first"
    [[ "$(git -C "${root}" branch --show-current)" != "${branch}" ]] \
      || _fatal "create: ${branch} is already checked out at ${root} — continue there"
  elif git -C "${root}" show-ref --verify --quiet "refs/heads/${branch}"; then
    _fatal "create: branch already exists: ${branch}"
  fi

  if [[ -n "$(git -C "${root}" status --porcelain)" ]]; then
    _warn "create: the main checkout has uncommitted changes — leaving them there"
  fi

  # Held across every write to the repository's exclude file below — the
  # worktrees, dependency, runtime and cache sections — so two runs cannot
  # interleave a read-modify-write over it.
  _LOCK_FILE="$(_exclude_file_for "${root}")"
  _LOCK_TOKEN="$(_create_lock_acquire "${_LOCK_FILE}")"
  trap '_create_lock_release "${_LOCK_FILE}" "${_LOCK_TOKEN}"' EXIT

  _ensure_ignored "${root}" "${devbot_dir}"

  git -C "${root}" fetch --quiet "${DEFAULT_REMOTE}" || _fatal "create: git fetch failed"

  # Resolve --base in the INVOKING checkout: HEAD, @ and @{upstream} are
  # per-worktree, so resolving them with -C <root> from a linked worktree would
  # silently pick the main checkout's commit. With --project the caller names
  # the repository explicitly, so the ref resolves there instead.
  local base_cwd="${project:-.}"
  if [[ "${existing}" == true ]]; then
    git -C "${root}" worktree add --quiet "${path}" "${branch}" \
      || _fatal "create: could not create the worktree for ${branch}"
  else
    base_sha="$(git -C "${base_cwd}" rev-parse --verify --quiet "${base_ref}^{commit}")" \
      || _fatal "create: --base '${base_ref}' does not resolve to a commit"
    git -C "${root}" worktree add --quiet --no-track -b "${branch}" "${path}" \
      "${base_sha}" \
      || _fatal "create: could not create the worktree"
  fi

  _await_usable "${path}" "${branch}"

  if [[ "${#link_dirs[@]}" -gt 0 ]]; then
    _link_deps "${root}" "${path}" "${link_dirs[@]}"
  fi

  # Not governed by --link: that flag names dependency dirs, and narrowing it
  # must not silently drop the state the project needs to run at all.
  if [[ "${no_link}" != "true" ]]; then
    _link_runtime "${root}" "${path}" .kube .certs
    # Gitignored config a worktree's tools need; the .sha baseline is left out
    # so the first `devbot` start reinits and wires this tree.
    _copy_runtime "${root}" "${path}" .env .devbot.global.jsonc .devbot.project.jsonc
  fi

  _copy_static_cache "${root}" "${path}"
  _ignore_cache_in_worktree "${path}"

  # Prime the new checkout's code index in the background. A fresh worktree has
  # no index of its own and a cold build is seconds, not minutes, so a copy-and-
  # repath seed is not worth the machinery: measured 16s for this repo's src.
  _prime_codebase_index "${path}" "${root}"

  printf '%s\n' "${path}"
}

# _prime_codebase_index <worktree> <main-checkout>
# Best-effort, detached, never fatal: the codebase-index facade owns the engine
# choice, so this only calls it when the module is installed. The log belongs to
# the main checkout — writing it into the worktree would leave it dirty, and a
# dirty worktree cannot be removed without --force.
_prime_codebase_index() {
  local worktree="$1" main_checkout="$2" tool log
  tool="${DEV_BOT_ROOT}/src/agentic/codebase-index/tools/codebase-index.py"
  [[ -f "${tool}" ]] || return 0
  command -v python3 >/dev/null 2>&1 || return 0

  log="${main_checkout}/.agents/logs/codebase-index.log"
  mkdir -p "$(dirname "${log}")" 2>/dev/null || log=/dev/null

  ( python3 "${tool}" reindex-codebase --project "${worktree}" >>"${log}" 2>&1 & ) \
    >/dev/null 2>&1 || true
  return 0
}

# ── checkout-state / start ───────────────────────────────────────────────────

# One busy reason per line; none when free.
_busy_reasons() {
  local root="$1" default="$2" branch upstream ahead count stranded status
  if ! status="$(git -C "${root}" status --porcelain --untracked-files=all 2>/dev/null)"; then
    echo "could not read the checkout's status"
  elif [[ -n "${status}" ]]; then
    echo "uncommitted changes"
  fi
  branch="$(git -C "${root}" branch --show-current 2>/dev/null || true)"
  if [[ -z "${branch}" ]]; then
    echo "detached HEAD"
    return 0
  fi
  if [[ "${branch}" != "${default}" ]] \
    && git -C "${root}" rev-parse --verify --quiet "refs/heads/${default}" >/dev/null; then
    stranded="$(git -C "${root}" rev-list --count "${DEFAULT_REMOTE}/${default}..refs/heads/${default}" 2>/dev/null || echo "?")"
    if [[ "${stranded}" == "?" ]]; then
      echo "could not check for unpushed commits on ${default}"
    elif [[ "${stranded}" != "0" ]]; then
      echo "unpushed commits on ${default} (${stranded})"
    fi
  fi
  if [[ "$(git -C "${root}" for-each-ref --format='%(upstream:track)' "refs/heads/${branch}")" == "[gone]" ]]; then
    _merged_at_head "${root}" "${branch}" || case $? in
      2) echo "could not check for a merged pull request on ${branch} (gh failed)" ;;
      *) echo "upstream gone for ${branch} and no merged pull request at its HEAD" ;;
    esac
    return 0
  fi
  if [[ "${branch}" == "${default}" ]]; then
    upstream=""
    git -C "${root}" rev-parse --verify --quiet "refs/remotes/${DEFAULT_REMOTE}/${default}" >/dev/null \
      && upstream="${DEFAULT_REMOTE}/${default}"
  else
    upstream="$(git -C "${root}" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)"
  fi
  if [[ -z "${upstream}" ]]; then
    echo "no upstream for ${branch}"
    return 0
  fi
  ahead="$(git -C "${root}" rev-list --count "${upstream}..HEAD" 2>/dev/null || echo "?")"
  if [[ "${ahead}" == "?" ]]; then
    echo "could not check for unpushed commits on ${branch}"
  elif [[ "${ahead}" != "0" ]]; then
    echo "unpushed commits on ${branch} (${ahead})"
  fi
  [[ "${branch}" != "${default}" ]] || return 0
  count="$(cd "${root}" && gh pr list --head "${branch}" --state all --json number --jq length 2>/dev/null)" || count=""
  if [[ ! "${count}" =~ ^[0-9]+$ ]]; then
    echo "could not check for a pull request on ${branch} (gh failed)"
  elif [[ "${count}" == "0" ]]; then
    echo "no pull request for ${branch}"
  fi
}

# 0: a merged PR's head is HEAD; 1: none; 2: gh failed.
_merged_at_head() {
  local root="$1" branch="$2" head oids
  head="$(git -C "${root}" rev-parse HEAD)"
  oids="$(cd "${root}" && gh pr list --head "${branch}" --state merged --json headRefOid --jq '.[].headRefOid' 2>/dev/null)" \
    || return 2
  grep -qxF "${head}" <<<"${oids}"
}

# Print the state; return 0 only when free.
_checkout_state() {
  local root="$1" default="$2" reasons="" reason branch
  if ! git -C "${root}" fetch --quiet --prune "${DEFAULT_REMOTE}" 2>/dev/null; then
    reasons="could not fetch ${DEFAULT_REMOTE}"$'\n'
  fi
  reasons="${reasons}$(_busy_reasons "${root}" "${default}")"
  if [[ -z "${reasons//[$'\n']/}" ]]; then
    printf 'free\n'
    return 0
  fi
  printf 'busy\n'
  branch="$(git -C "${root}" branch --show-current 2>/dev/null || true)"
  printf 'branch: %s\n' "${branch:-(detached HEAD)}"
  while IFS= read -r reason; do
    [[ -n "${reason}" ]] && printf 'reason: %s\n' "${reason}"
  done <<<"${reasons}"
  return "${BUSY_STATUS}"
}

# Main checkout for --project; refuses a polyrepo.
_checkout_root() {
  local sub="$1" project="$2" root
  root="$(_git_root "${project}")"
  [[ -n "${root}" ]] || _fatal "${sub}: not inside a git repository"
  if [[ "$(_devbot_get_workspace_config "type" "${root}")" == "polyrepo" ]]; then
    _fatal "${sub}: ${root} is a polyrepo project, not a codebase — pass --project <owning-project>"
  fi
  printf '%s\n' "${root}"
}

cmd_checkout_state() {
  local project=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --project)
        [[ -n "${2:-}" && -d "${2}" ]] || _fatal "checkout-state: --project requires a directory"
        project="$2"
        shift 2
        ;;
      -h | --help)
        _usage
        return 0
        ;;
      *) _fatal "checkout-state: unknown argument '$1'" ;;
    esac
  done
  local root
  root="$(_checkout_root checkout-state "${project}")"
  _checkout_state "${root}" "$(_remote_default "${root}")"
}

cmd_start() {
  local branch="" project=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --project)
        [[ -n "${2:-}" && -d "${2}" ]] || _fatal "start: --project requires a directory"
        project="$2"
        shift 2
        ;;
      -h | --help)
        _usage
        return 0
        ;;
      -*) _fatal "start: unknown argument '$1'" ;;
      *)
        [[ -z "${branch}" ]] || _fatal "start: one <branch> only"
        branch="$1"
        shift
        ;;
    esac
  done
  [[ -n "${branch}" ]] || _fatal "start: missing <branch>"

  local root workflow default state from rc=0
  root="$(_checkout_root start "${project}")"
  workflow="$(_workflow "${root}")"
  [[ "${workflow}" == "branch-fallback-worktrees" ]] \
    || _fatal "start: only the branch-fallback-worktrees workflow starts a task in the main checkout — this project follows '${workflow}'"
  git check-ref-format --branch "${branch}" >/dev/null 2>&1 || _fatal "start: '${branch}' is not a valid branch name"
  if git -C "${root}" rev-parse --verify --quiet "refs/heads/${branch}" >/dev/null; then
    _fatal "start: branch '${branch}' already exists — continue it instead of starting it again"
  fi
  default="$(_remote_default "${root}")"

  # Serialise starts: a second one rechecks
  # after the first has cut its branch.
  _LOCK_FILE="$(git -C "${root}" rev-parse --absolute-git-dir)/devbot-start"
  _LOCK_TOKEN="$(_create_lock_acquire "${_LOCK_FILE}" start)"
  trap '_create_lock_release "${_LOCK_FILE}" "${_LOCK_TOKEN}"' EXIT

  state="$(_checkout_state "${root}" "${default}")" || rc=$?
  if [[ "${rc}" -ne 0 ]]; then
    printf '%s\n' "${state}"
    return "${rc}"
  fi
  from="$(git -C "${root}" branch --show-current)"
  git -C "${root}" switch --quiet "${default}" || _fatal "start: could not switch to ${default}"
  if ! git -C "${root}" pull --quiet --ff-only "${DEFAULT_REMOTE}" "${default}"; then
    git -C "${root}" switch --quiet "${from}" 2>/dev/null || true
    _fatal "start: could not fast-forward ${default} to ${DEFAULT_REMOTE}/${default} (diverged, or the pull failed); left the checkout on ${from}; stop and ask the user"
  fi
  git -C "${root}" switch --quiet --no-track -c "${branch}" "${DEFAULT_REMOTE}/${default}" \
    || _fatal "start: could not create ${branch}"
  printf '%s\n' "${root}"
}

cmd_resume() {
  local branch="" project=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --project)
        [[ -n "${2:-}" && -d "${2}" ]] || _fatal "resume: --project requires a directory"
        project="$2"
        shift 2
        ;;
      -h | --help)
        _usage
        return 0
        ;;
      -*) _fatal "resume: unknown argument '$1'" ;;
      *)
        [[ -z "${branch}" ]] || _fatal "resume: one <branch> only"
        branch="${1#refs/heads/}"
        shift
        ;;
    esac
  done
  [[ -n "${branch}" ]] || _fatal "resume: missing <branch>"
  _git_at_least 2 35 || _fatal "resume: needs git >= 2.35 — $(git --version)"

  local root workflow default state path rc=0
  root="$(_checkout_root resume "${project}")"
  workflow="$(_workflow "${root}")"
  [[ "${workflow}" == "branch-fallback-worktrees" ]] \
    || _fatal "resume: only the branch-fallback-worktrees workflow resumes a task in the main checkout — this project follows '${workflow}'"
  default="$(_remote_default "${root}")"
  [[ "${branch}" != "${default}" ]] || _fatal "resume: '${default}' is the default branch, not a task branch"

  if [[ -n "$(_registered_worktree "${root}" "${branch}")" ]]; then
    _worktree_for resume "${root}" "${branch}"
    return 0
  fi
  if [[ "$(git -C "${root}" branch --show-current)" == "${branch}" ]]; then
    printf '%s\n' "${root}"
    return 0
  fi

  _LOCK_FILE="$(git -C "${root}" rev-parse --absolute-git-dir)/devbot-start"
  _LOCK_TOKEN="$(_create_lock_acquire "${_LOCK_FILE}" resume)"
  trap '_create_lock_release "${_LOCK_FILE}" "${_LOCK_TOKEN}"' EXIT

  git -C "${root}" fetch --quiet --prune "${DEFAULT_REMOTE}" || _fatal "resume: could not fetch ${DEFAULT_REMOTE}"
  if ! git -C "${root}" rev-parse --verify --quiet "refs/heads/${branch}" >/dev/null; then
    git -C "${root}" rev-parse --verify --quiet "refs/remotes/${DEFAULT_REMOTE}/${branch}" >/dev/null \
      || _fatal "resume: no branch '${branch}', locally or on ${DEFAULT_REMOTE} — if its pull request was merged there is nothing to resume; otherwise start it"
    git -C "${root}" branch --quiet --track "${branch}" "${DEFAULT_REMOTE}/${branch}" \
      || _fatal "resume: could not create ${branch} from ${DEFAULT_REMOTE}/${branch}"
  fi

  if [[ "$(git -C "${root}" for-each-ref --format='%(upstream:track)' "refs/heads/${branch}")" == "[gone]" ]]; then
    _fatal "resume: ${branch}'s upstream is gone — its pull request was probably merged; stop and ask the user"
  fi
  local upstream ahead behind
  if ! upstream="$(git -C "${root}" rev-parse --verify --quiet --symbolic-full-name "${branch}@{upstream}" 2>/dev/null)"; then
    git -C "${root}" rev-parse --verify --quiet "refs/remotes/${DEFAULT_REMOTE}/${branch}" >/dev/null \
      && _fatal "resume: ${branch} was pushed without an upstream — set it with git branch -u ${DEFAULT_REMOTE}/${branch} ${branch}; stop and ask the user"
    _fatal "resume: ${branch} has no upstream — it was never pushed; stop and ask the user"
  fi
  ahead="$(git -C "${root}" rev-list --count "${upstream}..refs/heads/${branch}")"
  behind="$(git -C "${root}" rev-list --count "refs/heads/${branch}..${upstream}")"
  if [[ "${behind}" != "0" && "${ahead}" != "0" ]]; then
    _fatal "resume: ${branch} has diverged from its upstream (${ahead} ahead, ${behind} behind); stop and ask the user"
  elif [[ "${behind}" != "0" ]]; then
    # fetch from . is ff-only and refuses a branch
    # in use anywhere, a running rebase included.
    git -C "${root}" -c gc.auto=0 fetch --quiet --no-write-fetch-head --no-recurse-submodules \
      . "${upstream}:refs/heads/${branch}" \
      || _fatal "resume: could not fast-forward ${branch} to its upstream (git says why above); stop and ask the user"
  fi

  state="$(_checkout_state "${root}" "${default}")" || rc=$?
  if [[ "${rc}" -ne 0 ]]; then
    printf '%s\n' "${state}"
    return "${rc}"
  fi
  if [[ "$(git -C "${root}" for-each-ref --format='%(upstream:track)' "refs/heads/${branch}")" == "[gone]" ]]; then
    _fatal "resume: ${branch}'s upstream is gone — its pull request was probably merged; stop and ask the user"
  fi
  git -C "${root}" switch --quiet "${branch}" || _fatal "resume: could not switch to ${branch}"
  printf '%s\n' "${root}"
}

# Succeed when git is at least <major>.<minor>.
_git_at_least() {
  local want_major="$1" want_minor="$2" version major minor
  version="$(git --version | sed -n 's/^git version \([0-9][0-9]*\)\.\([0-9][0-9]*\).*/\1 \2/p')"
  read -r major minor <<<"${version}"
  [[ -n "${major}" ]] || return 1
  [[ "${major}" -gt "${want_major}" ]] \
    || { [[ "${major}" -eq "${want_major}" ]] && [[ "${minor}" -ge "${want_minor}" ]]; }
}

# ── enabled ──────────────────────────────────────────────────────────────────

# true/fallback (exit 0), false (1), unknown (2).
# fallback: a worktree only when the checkout is busy.
cmd_enabled() {
  local project=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --project)
        [[ -n "${2:-}" ]] || _fatal "enabled: --project requires a <dir>"
        [[ -d "${2}" ]] || _fatal "enabled: --project '${2}' is not a directory"
        project="$2"
        shift 2
        ;;
      -h | --help)
        _usage
        return 0
        ;;
      *) _fatal "enabled: unknown argument '$1'" ;;
    esac
  done

  local root
  root="$(_git_root "${project}")"
  [[ -n "${root}" ]] || _fatal "enabled: not inside a git repository"
  if [[ "$(_devbot_get_workspace_config "type" "${root}")" == "polyrepo" ]]; then
    _fatal "enabled: ${root} is a polyrepo project, not a codebase — pass --project <owning-project>"
  fi

  local workflow
  workflow="$(_workflow "${root}")"
  case "${workflow}" in
    worktrees)
      printf 'true\n'
      return 0
      ;;
    branch-fallback-worktrees)
      printf 'fallback\n'
      return 0
      ;;
    trunk)
      printf 'false\n'
      return 1
      ;;
    *)
      # A distinct status: callers must stop and ask, not fall back to trunk.
      printf 'ERROR: unknown workflow %s — known workflows: %s\n' "'${workflow}'" "${KNOWN_WORKFLOWS}" >&2
      return 2
      ;;
  esac
}

# ── list ─────────────────────────────────────────────────────────────────────

cmd_list() {
  local project=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --project)
        [[ -n "${2:-}" ]] || _fatal "list: --project requires a <dir>"
        [[ -d "${2}" ]] || _fatal "list: --project '${2}' is not a directory"
        project="$2"
        shift 2
        ;;
      -h | --help)
        _usage
        return 0
        ;;
      -*)
        _fatal "list: unknown option '$1'"
        ;;
      *)
        _fatal "list: unexpected argument '$1'"
        ;;
    esac
  done

  local root devbot_dir prefix
  root="$(_git_root "${project}")"
  [[ -n "${root}" ]] || _fatal "list: not inside a git repository"
  devbot_dir="$(_devbot_dir_for "${root}")"
  prefix="${root}/${devbot_dir}/worktrees/"

  git -C "${root}" worktree list --porcelain | awk -v prefix="${prefix}" '
    /^worktree / { path = substr($0, 10); branch = "" }
    /^branch /   { branch = substr($0, 8); sub("^refs/heads/", "", branch) }
    /^$/         { if (index(path, prefix) == 1) print path, branch; path = ""; branch = "" }
    END          { if (index(path, prefix) == 1) print path, branch }
  '
}

# ── path ─────────────────────────────────────────────────────────────────────

# The directory is the branch's slug, so a path built
# from the branch name points at nothing. Ask here.
cmd_path() {
  local branch="" project=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --project)
        [[ -n "${2:-}" ]] || _fatal "path: --project requires a <dir>"
        [[ -d "${2}" ]] || _fatal "path: --project '${2}' is not a directory"
        project="$2"
        shift 2
        ;;
      -h | --help)
        _usage
        return 0
        ;;
      -*)
        _fatal "path: unknown option '$1'"
        ;;
      *)
        [[ -z "${branch}" ]] || _fatal "path: unexpected argument '$1'"
        branch="$1"
        shift
        ;;
    esac
  done
  [[ -n "${branch}" ]] || _fatal "path: <branch> is required"

  local root path
  root="$(_git_root "${project}")"
  [[ -n "${root}" ]] || _fatal "path: not inside a git repository"

  path="$(_worktree_for path "${root}" "${branch}")"

  printf '%s\n' "${path}"
}

# ── push ─────────────────────────────────────────────────────────────────────

cmd_push() {
  local branch="" project=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --project)
        [[ -n "${2:-}" ]] || _fatal "push: --project requires a <dir>"
        [[ -d "${2}" ]] || _fatal "push: --project '${2}' is not a directory"
        project="$2"
        shift 2
        ;;
      -h | --help)
        _usage
        return 0
        ;;
      -*)
        _fatal "push: unknown option '$1'"
        ;;
      *)
        [[ -z "${branch}" ]] || _fatal "push: unexpected argument '$1'"
        branch="$1"
        shift
        ;;
    esac
  done
  [[ -n "${branch}" ]] || _fatal "push: <branch> is required"

  local root path default
  root="$(_git_root "${project}")"
  [[ -n "${root}" ]] || _fatal "push: not inside a git repository"

  branch="${branch#refs/heads/}"
  default="$(_remote_default "${root}")"
  [[ "${branch}" != "${default}" ]] || _fatal "push: never push the default branch '${default}'"
  if [[ -z "$(_registered_worktree "${root}" "${branch}")" ]] \
    && [[ "$(_workflow "${root}")" == "branch-fallback-worktrees" ]] \
    && [[ "$(git -C "${root}" branch --show-current)" == "${branch}" ]]; then
    path="${root}"
  else
    path="$(_worktree_for push "${root}" "${branch}")"
  fi

  git -C "${path}" push --quiet --set-upstream "${DEFAULT_REMOTE}" "${branch}" \
    || _fatal "push: could not push '${branch}' to ${DEFAULT_REMOTE}"

  printf 'pushed %s to %s/%s\n' "${branch}" "${DEFAULT_REMOTE}" "${branch}"
  printf 'next: open the pull request against %s\n' "${default}"
}

# ── environment ──────────────────────────────────────────────────────────────

# `make up-worktree` boots a compose project scoped to the worktree, from the
# worktree's own .docker. Those containers outlive the directory: they keep
# running against bind mounts that no longer exist, owned by no checkout and no
# session. Compose stamps every container with its project and the directory it
# ran in, and the labels keep the path after the directory is gone.

# Containers compose started from <wt>, as `<id><TAB><project>`. Matched on BOTH
# labels: a project name is derived from the worktree's directory name, so two
# checkouts of the same repository can share one. A failing daemon is reported
# by the caller, never read as "nothing running".
_env_containers() {
  local wt="$1" listing
  listing="$(docker ps -a --format \
    '{{.ID}}\t{{.Label "com.docker.compose.project"}}\t{{.Label "com.docker.compose.project.working_dir"}}')" \
    || return 1
  # One row per project: `<ids, space separated><TAB><project>`. Compose records
  # the directory it ran in, which is the worktree's .docker rather than its
  # root, so anything below the worktree counts.
  printf '%s\n' "${listing}" | awk -F'\t' -v wt="${wt}" '
    NF < 3 || $2 == "" { next }
    $3 == wt || index($3, wt "/") == 1 {
      if (!($2 in ids)) { order[++n] = $2; ids[$2] = $1 }
      else ids[$2] = ids[$2] " " $1
    }
    END { for (i = 1; i <= n; i++) print ids[order[i]] "\t" order[i] }
  '
}

# Whether <name> appears in the space-separated <list> a container reported.
_env_used() {
  case " ${2} " in
    *" ${1} "*) return 0 ;;
  esac
  return 1
}

# Whether a container still mounts <volume> — asked only after the worktree's
# own containers are gone, so a hit is a container this teardown does not own.
# 0 mounted, 1 not mounted, 2 the daemon could not be asked: never delete on 2,
# because a failed query is not proof that the volume is free.
# `ps --format` renders .Mounts as a truncated string rather than the inspect
# array, so the server-side filter is the only reliable way to ask.
_env_volume_state() {
  local out
  out="$(docker ps -aq --filter "volume=$1" 2>/dev/null)" || return 2
  [[ -n "${out}" ]]
}

# Stop what the worktree's boot left running, then remove it. Containers first,
# so the volumes and networks below are judged on what is left attached.
#
# Volumes and networks carry the project label and no directory, so the label
# alone cannot prove ownership — it can be shared with another checkout of the
# same repository. What proves it is use: a volume or network is removed only
# when a container of this worktree is attached to it, read from the containers
# before they go. Anything else wearing the label is kept and reported. A
# volume another container still mounts, or one the daemon cannot be asked
# about, is likewise kept. Anonymous volumes belong to their container and go
# with `rm -v`; a network the next `up` recreates on demand.
_env_teardown() {
  local wt="$1" rows ids project vol vols nets mounts attached state
  local containers=0 volumes=0 networks=0
  command -v docker >/dev/null 2>&1 \
    || { _warn "remove: docker is not installed — any environment for ${wt} is left for the orphan sweep"; return 0; }
  rows="$(_env_containers "${wt}")" \
    || { _warn "remove: docker is not answering — no environment torn down"; return 0; }
  [[ -n "${rows}" ]] || return 0

  while IFS=$'\t' read -r ids project; do
    [[ -n "${ids}" ]] || continue

    # What these containers are attached to, read while they still exist: the
    # only proof that a labelled volume or network is this worktree's.
    mounts="$(docker inspect --format '{{range .Mounts}}{{.Name}} {{end}}' ${ids} 2>/dev/null)" \
      || { mounts=""; _warn "remove: could not read ${project}'s volumes before stopping it — all are kept"; }
    attached="$(docker inspect \
      --format '{{range $n, $_ := .NetworkSettings.Networks}}{{$n}} {{end}}' ${ids} 2>/dev/null)" \
      || { attached=""; _warn "remove: could not read ${project}'s networks before stopping it — all are kept"; }

    # `stop` honours a clean shutdown (values queued, files flushed); compose's
    # own stop_grace_period cannot be honoured without loading the file.
    docker stop -t 10 ${ids} >/dev/null 2>&1 \
      || _warn "remove: could not stop ${project}'s containers cleanly"
    # -v drops the containers' own anonymous volumes; a named one survives and
    # is handled below. Only a successful removal is counted, so the summary
    # never claims more than it did.
    if docker rm -v -f ${ids} >/dev/null 2>&1; then
      containers=$((containers + $(printf '%s\n' "${ids}" | wc -w | tr -d ' ')))
    else
      _warn "remove: could not remove ${project}'s containers"
    fi

    # A failing listing is reported, never read as "nothing to remove".
    vols="$(docker volume ls -q --filter "label=com.docker.compose.project=${project}" 2>/dev/null)" \
      || { vols=""; _warn "remove: could not list ${project}'s volumes"; }
    while IFS= read -r vol; do
      [[ -n "${vol}" ]] || continue
      if ! _env_used "${vol}" "${mounts}"; then
        _warn "remove: kept volume ${vol} — no container of this worktree used it"
        continue
      fi
      state=0
      _env_volume_state "${vol}" || state=$?
      case "${state}" in
        0)
          _warn "remove: kept volume ${vol} — still mounted by a container outside this worktree"
          continue
          ;;
        2)
          _warn "remove: kept volume ${vol} — could not ask the daemon who mounts it"
          continue
          ;;
      esac
      if docker volume rm "${vol}" >/dev/null 2>&1; then
        volumes=$((volumes + 1))
      else
        _warn "remove: could not remove volume ${vol}"
      fi
    done <<< "${vols}"

    # The label filter yields ids; the attachment evidence is keyed by name, so
    # list both and compare names, removing by id.
    nets="$(docker network ls --format '{{.ID}} {{.Name}}' \
      --filter "label=com.docker.compose.project=${project}" 2>/dev/null)" \
      || { nets=""; _warn "remove: could not list ${project}'s networks"; }
    while read -r net_id net_name; do
      [[ -n "${net_id}" ]] || continue
      if ! _env_used "${net_name}" "${attached}"; then
        _warn "remove: kept network ${net_name} — no container of this worktree was attached to it"
        continue
      fi
      # Only a network nothing is attached to can go; a shared one stays.
      if [[ "$(docker network inspect "${net_id}" --format '{{len .Containers}}' 2>/dev/null)" != "0" ]]; then
        _warn "remove: kept network ${net_name} — still attached, or unreadable"
        continue
      fi
      if docker network rm "${net_id}" >/dev/null 2>&1; then
        networks=$((networks + 1))
      else
        _warn "remove: could not remove network ${net_name}"
      fi
    done <<< "${nets}"
  done <<< "${rows}"

  printf 'torn down %d container(s), %d volume(s), %d network(s) for %s\n' \
    "${containers}" "${volumes}" "${networks}" "${wt}"
}

# ── remove ───────────────────────────────────────────────────────────────────

cmd_remove() {
  local branch="" project="" keep_env=false
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --keep-env)
        keep_env=true
        shift
        ;;
      --project)
        [[ -n "${2:-}" ]] || _fatal "remove: --project requires a <dir>"
        [[ -d "${2}" ]] || _fatal "remove: --project '${2}' is not a directory"
        project="$2"
        shift 2
        ;;
      -h | --help)
        _usage
        return 0
        ;;
      -*)
        _fatal "remove: unknown option '$1'"
        ;;
      *)
        [[ -z "${branch}" ]] || _fatal "remove: unexpected argument '$1'"
        branch="$1"
        shift
        ;;
    esac
  done
  [[ -n "${branch}" ]] || _fatal "remove: <branch> is required"

  local root path
  root="$(_git_root "${project}")"
  [[ -n "${root}" ]] || _fatal "remove: not inside a git repository"

  path="$(_worktree_for remove "${root}" "${branch}")"

  if [[ -n "$(git -C "${path}" status --porcelain)" ]]; then
    _fatal "remove: could not remove ${path} — commit or discard its changes first"
  fi

  # Stage the cache outside the worktree; merge it
  # only after a successful removal.
  local staging
  staging="$(mktemp -d)"
  _stage_static_cache "${path}" "${staging}" \
    || _fatal "remove: could not stage the static cache — aborting so it is not lost"

  # After the dirty check and the staging, so an abort destroys neither the
  # worktree nor the environment it is running in. A teardown that fails is
  # reported and the removal proceeds: the orphan sweep in
  # devbot:reconcile-work finds the environment again.
  if [[ "${keep_env}" == "true" ]]; then
    printf 'kept the environment for %s (--keep-env)\n' "${path}"
  else
    _env_teardown "${path}"
  fi

  if git -C "${root}" worktree remove "${path}"; then
    if _merge_static_cache "${staging}" "${root}"; then
      rm -rf "${staging}"
    else
      _warn "remove: worktree removed; cache merge failed, kept at ${staging}"
    fi
  else
    rm -rf "${staging}"
    _fatal "remove: could not remove ${path} — commit or discard its changes first"
  fi

  printf 'removed %s\n' "${path}"
}

# ── dispatch ─────────────────────────────────────────────────────────────────

_usage() {
  cat <<'EOF'
Usage: worktree.sh <subcommand> [options]

Subcommands:
  checkout-state [--project <dir>]
                    print `free` (exit 0) when the main checkout holds no
                    unfinished work, else `busy`, `branch: <name>` and one
                    `reason:` line each (exit 3). Busy means uncommitted or
                    untracked files, unpushed commits (here or on the local
                    default branch), no upstream or a gone one without a merged
                    pull request at HEAD, a feature branch with no pull request,
                    a detached HEAD, or a check that could not run
  resume <branch> [--project <dir>]
                    branch-fallback-worktrees only: print where <branch> is
                    already checked out; else refuse a busy main checkout
                    (exit 3), or switch it to <branch> (created from
                    origin/<branch> when only the remote has it). Either
                    way <branch> is first fast-forwarded to its upstream;
                    a gone, missing or diverged upstream is refused
  start  <branch> [--project <dir>]
                    branch-fallback-worktrees only: refuse a busy main checkout,
                    else switch it to the default branch, pull --ff-only and
                    create <branch>. Prints the main checkout's path
  create <branch> [--base <ref> | --existing] [--project <dir>] [--link <dir>]... [--no-link]
                    create a worktree under <devbot_dir>/worktrees/<slug> on a
                    new branch based on --base <ref> (default origin/<default>),
                    or on the existing local <branch> with --existing;
                    hard-link the --link dirs (repeatable; default vendor,
                    node_modules) from the main checkout. --no-link disables.
                    Runtime state in the main checkout is brought over too:
                    .kube and .certs symlinked; .env and the gitignored .devbot
                    configs copied. --no-link drops it along with the dependency
                    dirs.
                    --project names the owning project (default: cwd) — required
                    in a polyrepo session, whose root has no commits.
                    Prints the path (refused under the trunk workflow)
  enabled [--project <dir>]
                    print true/false and exit 0/1 for the resolved workflow
                    (fallback and exit 0 under branch-fallback-worktrees);
                    exit 2 when the configured workflow is unknown
  list   [--project <dir>]
                    list the worktrees under <devbot_dir>/worktrees
  path   <branch> [--project <dir>]
                    print the absolute path registered for <branch>; the
                    directory is the branch's slug, so never build it by hand
  push   <branch> [--project <dir>]
                    push <branch> to origin and set its upstream
  remove <branch> [--project <dir>] [--keep-env]
                    remove the worktree for <branch> (the branch ref stays). The
                    compose environment booted for it is torn down first — its
                    containers, then the volumes and networks they were attached
                    to (anything else wearing the project label is kept, as is a
                    volume in use or in doubt); --keep-env leaves it running

Every subcommand that needs a repository takes --project <dir>. <branch> is
always the branch name, never the worktree directory name.

Polyrepo sessions:
  A polyrepo session's root is a container for sibling repositories, so the
  tool resolves the wrong repo unless told which one. Pass the child's main
  checkout as --project and run it from anywhere:

    owner="$(devbot tool project-for-path "$file" --json | jq -r .path)"
    worktree.sh create feat/thing --project "$owner"
    worktree.sh push   feat/thing --project "$owner"
    worktree.sh remove feat/thing --project "$owner"

  create and enabled refuse a polyrepo root even when it has commits. Running
  the tool with the child's main checkout as the working directory also works,
  but --project does not depend on where the shell happens to be.

Requires: git >= 2.23; resume requires git >= 2.35.
EOF
}

main() {
  local sub="${1:-}"
  shift || true
  case "${sub}" in
    checkout-state) cmd_checkout_state "$@" ;;
    start) cmd_start "$@" ;;
    resume) cmd_resume "$@" ;;
    create) cmd_create "$@" ;;
    enabled) cmd_enabled "$@" ;;
    list) cmd_list "$@" ;;
    path) cmd_path "$@" ;;
    push) cmd_push "$@" ;;
    remove) cmd_remove "$@" ;;
    "" | -h | --help) _usage ;;
    *) _fatal "unknown subcommand '${sub}'" ;;
  esac
}

main "$@"
