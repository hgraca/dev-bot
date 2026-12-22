#!/usr/bin/env bash
# =============================================================================
# src/_shared/functions.sh
# Shared library: upsert marked sections in gitignore-style files and git hooks.
#
# Available functions:
#
#   _upsert_gitignore_section <file> <start_marker> <end_marker> <lines...>
#     Upsert a marked section in any ignore-style file (.gitignore, etc.).
#
#   _upsert_hook_section <hook_file> <start_marker> <end_marker> <lines...>
#     Upsert a marked section in a git hook file.
#     Creates the file with a #!/usr/bin/env bash shebang if new.
#     Makes the hook file executable.
#
#   _upsert_opencode_plugin <opencode_jsonc_path> <plugin_entry>
#     Adds a string entry to the "plugin" array in an opencode.jsonc file.
#     Idempotent — no-op if the entry already exists.
#     Preserves JSONC formatting and comments.
#
# All functions are silent — they only manipulate the file. Callers should
# add their own info/ok/skip messages around them.
# =============================================================================

# ── Shell floor ────────────────────────────────────────────────────────────────
# One gate for every tool: refuse a shell under 5.2.
# A sourced file runs command by command.
if (( BASH_VERSINFO[0] < 5 || (BASH_VERSINFO[0] == 5 && BASH_VERSINFO[1] < 2) )); then
  printf 'FATAL: %s requires bash >= 5.2 (this is %s).\n' "${0##*/}" "${BASH_VERSION}" >&2
  printf 'Install it with `brew install bash` (macOS) or dev-tools host-requirements.\n' >&2
  exit 1
fi

# ── Project root ───────────────────────────────────────────────────────────────

export DEV_BOT_ROOT="${DEV_BOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"

# ── Common output helpers ──────────────────────────────────────────────────────

TEXT_BOLD='\033[1m'
TEXT_GREEN='\033[0;32m'
TEXT_BLUE='\033[0;34m'
TEXT_YELLOW='\033[38;5;220m'
TEXT_ORANGE='\033[38;5;208m'
TEXT_RED='\033[0;31m'
TEXT_DIM='\033[2m'
TEXT_CLEAR='\033[0m'

# Colour belongs to a terminal only. A piped or captured run (tests, `| cat`,
# log teeing) must be plain text — otherwise escape codes leak into output that
# callers parse (audit-75 NOTE-6: `devbot module list | cat` emitted raw
# `\x1b[1m\x1b[0;34m`). NO_COLOR (any non-empty value) always wins; FORCE_COLOR
# (non-empty, not "0") re-enables colour for a non-TTY stream a human still
# reads in a terminal — e.g. the e2e fixture's `docker logs`, whose stdout is a
# pipe but is rendered by the operator's terminal.
if [[ -n "${NO_COLOR:-}" ]] \
  || { [[ ! -t 1 ]] && [[ -z "${FORCE_COLOR:-}" || "${FORCE_COLOR}" == "0" ]]; }; then
  TEXT_BOLD='' TEXT_GREEN='' TEXT_BLUE='' TEXT_YELLOW=''
  TEXT_ORANGE='' TEXT_RED='' TEXT_DIM='' TEXT_CLEAR=''
fi

_debug() { echo -e "  ${TEXT_BOLD}${TEXT_RED}[DEBUG]  $* ${TEXT_CLEAR}"; }
_info() { echo -e "  ${TEXT_BOLD}${TEXT_BLUE}ℹ  $* ${TEXT_CLEAR}"; }
_ok()   { echo -e "  ${TEXT_BOLD}${TEXT_GREEN}✔  $* ${TEXT_CLEAR}"; }
_skip() { echo -e "  ${TEXT_BOLD}${TEXT_DIM}›  $* ${TEXT_CLEAR}"; }
_notice() { echo -e "  ${TEXT_BOLD}${TEXT_YELLOW}⚠  NOTICE:  $* ${TEXT_CLEAR}"; }
_warn() { echo -e "  ${TEXT_BOLD}${TEXT_ORANGE}⚠⚠  WARN:  $* ${TEXT_CLEAR}"; }
_error() { echo -e "  ${TEXT_BOLD}${TEXT_RED}❌  ERROR:  $* ${TEXT_CLEAR}" >&2; }
_fatal() { echo -e "  ${TEXT_BOLD}${TEXT_RED}🛑  FATAL:  $* ${TEXT_CLEAR}" >&2; }
_log()  { echo -e "  ${TEXT_DIM}-  $* ${TEXT_CLEAR}"; }
_step()   { echo -e "  ${TEXT_BOLD}→  $* ${TEXT_CLEAR}"; }

_header_1() {
    echo
    echo -e "${TEXT_BOLD}${TEXT_GREEN}══════════════════════════════════════════${TEXT_CLEAR}"
    echo -e "${TEXT_BOLD}${TEXT_GREEN}  $*${TEXT_CLEAR}"
    echo -e "${TEXT_BOLD}${TEXT_GREEN}══════════════════════════════════════════${TEXT_CLEAR}"
    echo
}
_header_2() { echo -e "\n${TEXT_BOLD}${TEXT_BLUE}━━━ $1 ━━━${TEXT_CLEAR}"; }
_header_3() { echo -e "\n  ${TEXT_BOLD}── $* ──${TEXT_CLEAR}"; }

# ── File logging ────────────────────────────────────────────────────────────────
#
# _log_file <log_file> <message...>
#   Appends a [YYYY-MM-DD HH:MM:SS]-prefixed line to <log_file>, creating the
#   parent directory if needed. Use for any dev-bot log destined for a file
#   (e.g. .agents/logs/*.log) so every line carries a timestamp. Plain text —
#   no color codes; files are not terminals. Silent on failure (never breaks
#   the caller).
_log_file() {
  local log_file="$1"
  shift
  [[ -n "${log_file}" ]] || return 0
  mkdir -p "$(dirname "${log_file}")" 2>/dev/null || true
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "${log_file}" 2>/dev/null || true
}

# ── Environment files (.env) ───────────────────────────────────────────────────
#
# _devbot_load_env_file <file>
#   Sources <file> into the current shell with `set -a` (the caller's process
#   environment is what compose interpolates and what the python renderers read)
#   WITHOUT letting its blank placeholders erase values that are already set.
#
#   A template ships every optional credential as `NAME=` (empty). Sourcing that
#   verbatim reassigns NAME to "", silently discarding a value the operator
#   exported in their shell or profile — the symptom is a credential that is set
#   everywhere except in the one process that needs it. (Observed: a boot warned
#   that five variables were unset while every one of them was exported in
#   .bashrc, because the untouched .env.dist copy listed them blank.)
#
#   A blank assignment therefore means "not configured here": when the inherited
#   environment already holds a non-empty value, the blank is rewritten to a
#   self-reference (`NAME="${NAME}"`). That keeps the inherited value AND leaves
#   NAME non-empty for the `${NAME}` expansions later in the same file — which a
#   restore AFTER sourcing would miss, because those expand while the file is
#   read (`AWS_PROD_RO_ACCESS_KEY_ID=${AWS_KEY}` would already be empty).
#
#   A name the file assigns non-blank first is left alone in both directions: an
#   explicit value wins over the environment, and a deliberate later blank is the
#   file's business, not a placeholder. A FILLED entry therefore still beats the
#   shell — the precedence every `source` always had, so nothing that worked
#   before changes meaning; only the blank case is new.
#
#   Known limits: line-oriented, so a `NAME=` line INSIDE a multi-line quoted
#   value is rewritten too (no .env is written that way); non-blank CRLF lines
#   keep their `\r`, as they always did.
_devbot_load_env_file() {
  local file="${1:-}" rendered="" rendered_ok=1 allexport=0
  [[ -n "${file}" && -f "${file}" ]] || return 0
  [[ -o allexport ]] && allexport=1

  # A broken or missing awk must degrade to the previous behaviour — a plain
  # source — never to an empty environment: aws-mcp-proxy.sh (spawned by the
  # harness) resolves its credentials through here.
  rendered="$(awk '
    {
      line = $0
      # An assignment line: [export ]NAME=  (the prefix is kept verbatim)
      if (!match(line, /^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=/)) {
        print
        next
      }
      prefix = substr(line, 1, RLENGTH)
      name = prefix
      sub(/=.*/, "", name)
      sub(/^[[:space:]]*(export[[:space:]]+)?/, "", name)

      value = substr(line, RLENGTH + 1)
      sub(/[[:space:]]+#.*$/, "", value)          # trailing comment
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)  # trims CRLF \r too

      blank = (value == "" || value == "\"\"" || value == "\047\047")
      if (!blank) {
        assigned[name] = 1                       # the file speaks for this name
        print
        next
      }
      if (!(name in assigned) && (name in ENVIRON) && ENVIRON[name] != "") {
        print prefix "\"${" name "}\""
        next
      }
      print
    }
  ' "${file}")" || rendered_ok=0

  set -a
  if [[ ${rendered_ok} -eq 1 ]]; then
    # shellcheck disable=SC1090  # generated stream, not a path
    source <(printf '%s\n' "${rendered}")
  else
    # shellcheck disable=SC1090  # path is a runtime value
    source "${file}"
  fi
  [[ ${allexport} -eq 1 ]] || set +a
}

# ── Module pin files (versions.env) ────────────────────────────────────────────
# A module ships its pin as a committed versions.env.dist; the live versions.env
# beside it is machine-local and gitignored, because `devbot update` bumps it in
# place and a tracked copy would leave the release checkout dirty.

# _devbot_versions_env <module_dir> — echo the pin file to read, or nothing.
_devbot_versions_env() {
  local dir="${1:-}"
  [[ -n "${dir}" ]] || return 0
  if [[ -f "${dir}/versions.env" ]]; then
    printf '%s\n' "${dir}/versions.env"
  elif [[ -f "${dir}/versions.env.dist" ]]; then
    printf '%s\n' "${dir}/versions.env.dist"
  fi
}

# _devbot_versions_env_source <module_dir> — source the effective pin.
_devbot_versions_env_source() {
  local file=""
  file="$(_devbot_versions_env "${1:-}")"
  [[ -n "${file}" ]] || return 0
  # shellcheck disable=SC1090  # live or shipped default, resolved at runtime
  source "${file}"
}

# _devbot_versions_env_seed <module_dir> — give a writer a live pin to rewrite.
# Readers never seed: a stale copy would shadow every later release bump.
_devbot_versions_env_seed() {
  local dir="${1:-}" live="${1}/versions.env" dist="${1}/versions.env.dist"
  [[ -n "${dir}" ]] || return 1
  [[ -f "${live}" ]] && return 0
  [[ -f "${dist}" ]] || return 1
  cp "${dist}" "${live}.tmp" && mv "${live}.tmp" "${live}"
}

# ── Shared utilities ──────────────────────────────────────────────────────────────

_fmt_duration() {
  local seconds=$1
  local minutes=$(( seconds / 60 ))
  local secs=$(( seconds % 60 ))
  if [[ ${minutes} -gt 0 ]]; then
    echo "${minutes}m ${secs}s"
  else
    echo "${secs}s"
  fi
}

# ── Project ordering ──────────────────────────────────────────────────────────
# Shallowest first; nested projects follow ancestors.
# Assumes absolute, normalised paths (registration writes them).

# _default_jobs — half of nproc, clamped to 2..16, for a project fan-out.
_default_jobs() {
  local n
  n="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 2)"
  n="${n//[^0-9]/}"
  [[ -n "${n}" ]] || n=2
  n=$((n / 2))
  [[ ${n} -lt 2 ]] && n=2
  [[ ${n} -gt 16 ]] && n=16
  printf '%s' "${n}"
}

# _path_depth <path> — how many directories deep the path sits.
_path_depth() {
  local rest="$1" depth=0
  while [[ "${rest}" == */ ]]; do rest="${rest%/}"; done
  while [[ "${rest}" == */* ]]; do
    rest="${rest#*/}"
    depth=$(( depth + 1 ))
  done
  printf '%s' "${depth}"
}

# _order_paths_by_depth <path>... — the paths shallowest first, keeping the given
# order within one depth level (siblings cannot nest, so they keep their order).
_order_paths_by_depth() {
  local -a paths=("$@") depths=()
  local i d dmax=0
  for i in "${!paths[@]}"; do
    depths[i]="$(_path_depth "${paths[$i]}")"
    if [[ ${depths[$i]} -gt ${dmax} ]]; then dmax=${depths[$i]}; fi
  done
  for ((d = 0; d <= dmax; d++)); do
    for i in "${!paths[@]}"; do
      if [[ "${depths[$i]}" == "${d}" ]]; then printf '%s\n' "${paths[$i]}"; fi
    done
  done
}

# _canonical_project_path <path> — the physical path, so two spellings of one
# directory compare equal. Prints nothing when the path cannot be resolved.
_canonical_project_path() {
  local path="$1" resolved
  resolved="$(cd "${path}" 2>/dev/null && pwd -P)" || return 0
  printf '%s' "${resolved}"
}

# _path_is_nested_under <path> <dir>... — 0 when one dir is a strict ancestor.
# Depth only orders projects; this is the predicate that holds one back.
_path_is_nested_under() {
  local path="${1%/}" dir
  shift
  for dir in "$@"; do
    [[ -n "${dir}" ]] || continue
    case "${path}" in "${dir%/}"/*) return 0 ;; esac
  done
  return 1
}

# ── DevBot config (.devbot.global.jsonc) helpers ────────────────────────────────────────
#
# _devbot_is_true <key>
#   Returns 0 if the key's value is "true" in .devbot.global.jsonc, 1 otherwise.
#   Also returns 1 if .devbot.global.jsonc is missing.
#
# _devbot_get_bool <key>
#   Prints "true" or "false" for the key's value.
#
# _devbot_set_bool <key> <true|false>
#   Sets a boolean value in .devbot.global.jsonc. Key must already exist in the file.
#   Uses sed in-place (BSD and GNU compatible).

_devbot_is_true() {
  local key="$1"
  local config
  config="$(_devbot_global_config)"
  [[ ! -f "${config}" ]] && return 1
  grep -q "\"${key}\"[[:space:]]*:[[:space:]]*true" "${config}" 2>/dev/null && return 0
  return 1
}

_devbot_get_bool() {
  local key="$1"
  if _devbot_is_true "${key}"; then
    echo "true"
  else
    echo "false"
  fi
}

_devbot_set_bool() {
  local key="$1" value="$2"
  local config
  config="$(_devbot_global_config)"

  if [[ ! -f "${config}" ]]; then
    _warn ".devbot.global.jsonc not found at ${config}"
    return 1
  fi

  if ! grep -q "\"${key}\"" "${config}" 2>/dev/null; then
    _warn "Key \"${key}\" not found in .devbot.global.jsonc"
    return 1
  fi

  if [[ "$(uname -s)" == "Darwin" ]]; then
    sed -i '' "s/\"${key}\":[[:space:]]*true/\"${key}\": ${value}/; s/\"${key}\":[[:space:]]*false/\"${key}\": ${value}/" "${config}"
  else
    sed -i "s/\"${key}\":[[:space:]]*true/\"${key}\": ${value}/; s/\"${key}\":[[:space:]]*false/\"${key}\": ${value}/" "${config}"
  fi
}

# ── Project config (.devbot.project.jsonc) helpers ──────────────────────────────────────
#
# _devbot_get_config <key> [project_dir]
#   Canonical config getter. Prints the effective value of a scalar config
#   key with project-first, global-fallback precedence: an explicit value in
#   .devbot.project.jsonc wins (even `false`); otherwise the value from
#   .devbot.global.jsonc; empty when unset in both. project_dir defaults to pwd.
#
# _devbot_get_project_dir [project_dir]
#   Prints the devbot state directory path relative to project root.
#   Defaults to ".agents" if not set in config or config is missing.

_devbot_get_config() {
  local key="${1:?Usage: _devbot_get_config <key> [project_dir]}"
  local project_dir="${2:-$(pwd)}"
  # The reader lives beside this file, not under DEV_BOT_ROOT — the latter is
  # overridden to a bare sandbox root in module tests, which would read nothing.
  local shared_dir
  shared_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

  # One implementation of the precedence (project → global → default) serves
  # the shell and the Python readers alike: resolve_project.py's --setting mode.
  # It prints the value the way read_jsonc.py does, so `false` and `[]` survive
  # the trip and an unset key prints nothing.
  python3 "${shared_dir}/resolve_project.py" --setting "${key}" \
    --project-root "${project_dir}" \
    --config "$(_devbot_global_config)" 2>/dev/null || true
}

# _devbot_governing_project <project_dir>
#   The project whose config governs <project_dir>: a registered child of a
#   polyrepo resolves to the polyrepo, anything else to itself.
_devbot_governing_project() {
  local project_dir="${1:-$(pwd)}"
  local shared_dir governing=""
  shared_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  governing="$(python3 "${shared_dir}/resolve_project.py" --governing "${project_dir}" \
    --config "$(_devbot_global_config)" 2>/dev/null || true)"
  [[ -n "${governing}" ]] || governing="${project_dir}"
  printf '%s' "${governing}"
}

# _devbot_project_config_path <project_dir>
#   The project config that governs <project_dir>: a registered child of a
#   polyrepo reads the polyrepo's config. Prints the path whether or not it
#   exists, so callers keep their own `-f` tests.
_devbot_project_config_path() {
  local project_dir="${1:-$(pwd)}"
  printf '%s/.devbot.project.jsonc' "$(_devbot_governing_project "${project_dir}")"
}

# _devbot_get_workspace_config <key> [project_dir]
#   Effective value of `workspace.<key>`, with the same project-first,
#   global-fallback precedence as _devbot_get_config. The global config carries
#   the documented defaults, so a project states only the keys it overrides.
_devbot_get_workspace_config() {
  local key="${1:?Usage: _devbot_get_workspace_config <key> [project_dir]}"
  local project_dir="${2:-$(pwd)}"
  # Reader beside this file, for the same sandbox reason as _devbot_get_config.
  local shared_dir
  shared_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

  python3 "${shared_dir}/resolve_project.py" --setting "${key}" --section workspace \
    --project-root "${project_dir}" \
    --config "$(_devbot_global_config)" 2>/dev/null || true
}

# _devbot_get_workflow [project_dir]
#   The effective workflow: `workspace.workflow` project-first then global, and
#   `worktrees` when neither states one. The retired `worktrees` key is not
#   read — `devbot init` migrates it into the workspace block.
_devbot_get_workflow() {
  local workflow
  workflow="$(_devbot_get_workspace_config "workflow" "${1:-$(pwd)}")"
  if [[ -z "${workflow}" ]]; then
    printf 'worktrees'
  else
    printf '%s' "${workflow}"
  fi
}

_devbot_get_project_dir() {
  local project_dir="${1:-$(pwd)}"
  local devbot_dir
  devbot_dir="$(_devbot_get_config "devbot_dir" "${project_dir}")"
  echo "${devbot_dir:-.agents}"
}

# ── Config path validation ─────────────────────────────────────────────────────
#
# _devbot_is_plain_relative_path <value>
#   True when <value> is a relative path with no `..` component. Config values
#   are joined onto a project path and some of the results are deleted, so an
#   absolute path or a `..` escape must be rejected rather than resolved.
_devbot_is_plain_relative_path() {
  local value="$1"
  [[ -n "${value}" ]] || return 1
  [[ "${value}" == /* ]] && return 1
  [[ "${value}" == ".." ]] && return 1
  [[ "${value}" == "../"* ]] && return 1
  [[ "${value}" == *"/../"* ]] && return 1
  [[ "${value}" == *"/.." ]] && return 1
  # Path characters only. A glob or shell metacharacter here would be expanded
  # rather than taken literally, and would reach .gitignore as a wildcard rule.
  [[ "${value}" =~ ^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$ ]] || return 1
  return 0
}

# ── Module memory ─────────────────────────────────────────────────────────────
#
# _devbot_module_memory_path <project_dir> [active|modules]
#   Print the module-memory folder of a project, or fail with a warning when it
#   would land outside it. `devbot_dir` is project-controlled and the vault may
#   contain symlinks, so every component is checked before anything is created:
#   `mkdir -p` would otherwise follow a link out of the project.
_devbot_module_memory_path() {
  local project_dir="$1"
  local leaf="${2:-modules}"
  local devbot_dir probe comp
  local -a parts

  devbot_dir="$(_devbot_get_project_dir "${project_dir}")"
  if ! _devbot_is_plain_relative_path "${devbot_dir}"; then
    _warn "module memory — '${devbot_dir}' is not a plain relative path" >&2
    return 1
  fi

  # `read`, not word splitting: no pathname expansion even if the grammar above
  # ever loosens. Quote the here-string so the value is never re-parsed.
  IFS='/' read -ra parts <<< "${devbot_dir}/memory/active"

  probe="${project_dir}"
  for comp in "${parts[@]}"; do
    probe="${probe}/${comp}"
    if [[ -L "${probe}" ]]; then
      _warn "module memory — ${probe} is a symlink" >&2
      return 1
    fi
  done

  if [[ "${leaf}" == "modules" ]]; then
    probe="${probe}/modules"
    if [[ -L "${probe}" ]]; then
      _warn "module memory — ${probe} is a symlink" >&2
      return 1
    fi
  fi

  printf '%s\n' "${probe}"
}

# _devbot_write_module_memory <project_dir> <file-name> <source-file>
#   Copy a module's instructions into its generated memory folder. Fails with a
#   warning when the destination escapes the project or the source is missing;
#   never writes through a symlink placed at the destination file.
_devbot_write_module_memory() {
  local project_dir="$1"
  local name="$2"
  local source="$3"
  local modules_dir dest

  if [[ ! -f "${source}" ]]; then
    _warn "module memory — source ${source} not found; ${name} not written"
    return 1
  fi

  modules_dir="$(_devbot_module_memory_path "${project_dir}" modules)" || return 1
  dest="${modules_dir}/${name}"

  mkdir -p "${modules_dir}"
  # A link is replaced; never written through.
  if [[ -L "${dest}" ]]; then
    rm -f -- "${dest}"
  fi
  # A directory here would make `cp` nest the file instead of writing it, and
  # the promised path would simply not exist — say so rather than stay silent.
  if [[ -d "${dest}" ]]; then
    _warn "module memory — ${dest} is a directory; ${name} not written"
    return 1
  fi
  cp "${source}" "${dest}"
}

# _devbot_remove_legacy_module_memory <project_dir> <file-name>
#   Drop a module's pre-`active/modules/` copy, refusing a vault that is a
#   symlink so the delete cannot reach outside the project.
_devbot_remove_legacy_module_memory() {
  local project_dir="$1"
  local name="$2"
  local active_dir

  active_dir="$(_devbot_module_memory_path "${project_dir}" active)" || return 0

  local legacy="${active_dir}/${name}"
  # A directory is not the stray copy this is here to remove; leave it alone.
  if [[ -d "${legacy}" && ! -L "${legacy}" ]]; then
    return 0
  fi
  rm -f -- "${legacy}"
}

# _devbot_remove_module_memory <project_dir> <file-name>
#   Delete a module's generated memory file. A directory is not ours to remove,
#   and `rm -f` on a symlink removes the link, never its target.
_devbot_remove_module_memory() {
  local project_dir="$1"
  local name="$2"
  local modules_dir dest

  modules_dir="$(_devbot_module_memory_path "${project_dir}" modules)" || return 0

  dest="${modules_dir}/${name}"
  if [[ -d "${dest}" && ! -L "${dest}" ]]; then
    return 0
  fi
  rm -f -- "${dest}"
}

# ── Polyrepo / cross-project resolution ────────────────────────────────────────
#
# _devbot_resolve_project_for_path <path> [default_dir]
#   Prints the registered devbot project (from the global config's `projects`
#   array) that contains <path> — the longest registered path that is a
#   path-component prefix of it. When none contains it, prints <default_dir>
#   (resolved) when given, else nothing. Fails open (prints the default, or
#   nothing) on any error, so callers never break on an unreadable config.
_devbot_resolve_project_for_path() {
  local target="${1:?Usage: _devbot_resolve_project_for_path <path> [default_dir]}"
  local default_dir="${2:-}"
  local helper="${DEV_BOT_ROOT}/src/_shared/resolve_project.py"
  if [[ ! -f "${helper}" ]]; then
    [[ -n "${default_dir}" ]] && (cd "${default_dir}" && pwd -P)
    return 0
  fi
  local args=("${helper}" "${target}" "--config" "$(_devbot_global_config)")
  [[ -n "${default_dir}" ]] && args+=("--default" "${default_dir}")
  python3 "${args[@]}" 2>/dev/null || { [[ -n "${default_dir}" ]] && (cd "${default_dir}" && pwd -P); }
}

# ── Path flag that takes a directory OR a registered project name ──────────────
#
# _devbot_resolve_project_dir <dir|name>
#   Directory path or registered project name → its absolute path.
#   Exit 3 unknown, 4 ambiguous (candidates on stderr).
_devbot_resolve_project_dir() {
  local value="${1:?Usage: _devbot_resolve_project_dir <dir|registered-project-name>}"
  local helper="${DEV_BOT_ROOT}/src/_shared/resolve_project.py"
  if [[ ! -f "${helper}" ]]; then
    helper="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/resolve_project.py"
  fi
  python3 "${helper}" --dir-or-name "${value}" \
    --config "$(_devbot_global_config)"
}

# ── Cross-process bounded lock ─────────────────────────────────────────────────
#
# _devbot_lock_wait <lockfile|dir> [cap_seconds] [warning_message]
#   Acquire an exclusive cross-process flock on <lockfile> (or on a directory
#   when a directory is given — flock works on a dir fd, which lets callers
#   lock a collection without leaving a lock file behind). Waits up to
#   cap_seconds (default 600). The lock is held on fd 200 — the caller keeps it
#   until it runs `exec 200>&-` or the script exits.
#   Serializes steps that hammer a SHARED resource across concurrent processes
#   or containers — e.g. `npm install`/`npm update` against a host-mounted npm
#   cache (two dev-bot e2e containers running install simultaneously hang in
#   npm reify) and qmd llama builds on a shared model cache (same rig, CPU
#   freeze). flock(1) is util-linux; on macOS fall back to python fcntl on the
#   inherited fd (same pattern as the reindex tool).
#   Returns 0 when the lock is held; 1 when it could not be acquired in time
#   (warns with the caller's message) or could not be opened at all (always
#   warns). The caller then proceeds or skips, never blocks.
_devbot_lock_wait() {
  local lockfile="$1"
  local cap="${2:-600}"
  local msg="${3:-}"
  local opened=1
  if [[ -d "${lockfile}" ]]; then
    # Directory target: open read-only (a dir cannot be opened for writing).
    # The redirect is scoped to the group — a bare `exec … 2>/dev/null` would
    # persist and permanently silence the shell's stderr.
    { exec 200<"${lockfile}"; } 2>/dev/null || opened=0
  else
    mkdir -p "$(dirname "${lockfile}")" 2>/dev/null || opened=0
    if [[ ${opened} -eq 1 ]]; then
      { exec 200>"${lockfile}"; } 2>/dev/null || opened=0
    fi
  fi
  # A lock that cannot be opened is NOT a timeout: report it instead of letting
  # the caller believe serialisation held when there was never a lock at all.
  # The caller's message describes a holder, so it is never reused here.
  if [[ ${opened} -eq 0 ]]; then
    _warn "could not open the lock ${lockfile} — continuing without it"
    return 1
  fi
  _devbot_lock_acquire 200 "${cap}" "${msg}"
}

# Wait for an exclusive lock on an ALREADY-OPEN descriptor. Split out so a module
# can hold a second lock on a descriptor of its own — the descriptor is opened by
# the caller with a plain literal redirection, so:
#
# - nothing is `eval`ed: the lock path comes from DEV_BOT_ROOT / runtime dirs,
#   and a checkout whose name carries `$(...)` would execute on the way to
#   locking;
# - no `exec {var}>`: the caller opens the descriptor, so the helper never
#   allocates one;
#
# `flock -n "${fd}"` takes the number as an argument.
_devbot_lock_acquire() {
  local fd="$1"
  local cap="${2:-600}"
  local msg="${3:-}"
  local waited=0 first_wait=1
  while ! { flock -n "${fd}" 2>/dev/null || python3 -c "import fcntl; fcntl.flock(${fd}, fcntl.LOCK_EX|fcntl.LOCK_NB)" 2>/dev/null; }; do
    if (( first_wait )); then
      first_wait=0
      _info "waiting for lock (held by another process)…"
    fi
    waited=$((waited + 2))
    if (( waited >= cap )); then
      [[ -n "${msg}" ]] && _warn "${msg}"
      return 1
    fi
    sleep 2
  done
  return 0
}

# ── Install-level up lock ─────────────────────────────────────────────────────
# bin/up.sh holds it for the whole sequence; bin/down.sh waits on it before
# removing anything, so a `down` cannot tear the stack down under a start.
_devbot_up_lock_path() { printf '%s/run/up.lock' "${DEV_BOT_ROOT}/storage"; }

# ── Shared memory index lock ──────────────────────────────────────────────────
#
# One lock for every engine that writes the shared memory index: the reindex
# tool builds it, and init registers collections and rebuilds it. They write the
# same files (qmd's collection store and index, mdctx's index), so a lock keyed
# per caller or per module root would protect nothing (audit-24: two writers
# crash the qmd index).
#
# The path matches the reindex tool's. The cap is env-overridable so a test can
# prove the guard without holding the lock for ten minutes.
_devbot_memory_index_lock_path() {
  printf '%s/devbot/reindex-memories.lock' "${XDG_CACHE_HOME:-${HOME}/.cache}"
}

# Take it in the current process. Held until the process exits (fd 200), so the
# caller must be a process whose remaining work is the engine write — that is
# how the reindex tool and the memory/qmd init children already use it.
_devbot_lock_memory_index() {
  local cap="${1:-${DEVBOT_INDEX_LOCK_WAIT:-600}}"
  _devbot_lock_wait "$(_devbot_memory_index_lock_path)" "${cap}"
}

# ── Devbot session registry (install-level docker lifecycle) ────────────────────
#
# Tracks running devbot harness sessions so the LAST one to exit tears the
# docker services down. Containers are install-level (one compose project
# `devbot`, shared by every session regardless of project), so the registry is
# install-level too: <devbot-root>/storage/run/sessions/.
#
# Liveness uses flock, not pidfiles: each session holds an EXCLUSIVE flock on
# its own file (session-$$) for its lifetime, and the kernel releases it on
# ANY exit — including SIGKILL, where no trap runs. A file whose flock is
# acquirable is therefore stale and gets pruned. When the exiting session
# finds no live session left, it runs the docker teardown.
#
# The flock fd is deliberately NOT inherited by detached children (prune,
# model pulls): the probe opens each file fresh, and a session unlinks its own
# file on release, so an inherited fd on the old inode cannot keep it "live".
#
# _devbot_session_register [project_dir] — record this session. Call BEFORE
#   up.sh. Publishes the session file while holding the registry lock, so it can
#   never land inside a teardown's probe+removal window: either the teardown sees
#   it and aborts, or the teardown finished and this session's containers start
#   after it. Records the project this session serves (default: the cwd), which
#   the datasources teardown and reload read as the live project set. Holds
#   fd 210 until release (or process exit).
#
# _devbot_session_release — release this session; if it was the last, tear the
#   containers down. The probe AND the teardown both run INSIDE the registry
#   lock — that is what makes "remove iff nothing needs it" atomic rather than a
#   check-then-act. Idempotent (guarded) — safe to call from a trap that may fire
#   alongside an explicit call.
#
# _devbot_session_teardown — docker down for the devbot project (skipped when
#   there is no docker daemon). Delegates to bin/down.sh, telling it the
#   registry lock is already held (_DEVBOT_REGISTRY_LOCK_HELD) so it never
#   re-locks the same directory and deadlocks.

_devbot_sessions_dir() {
  echo "${DEV_BOT_ROOT}/storage/run/sessions"
}

# _devbot_live_session_files [--prune] — print the path of every LIVE session
#   file, one per line. A file whose flock is acquirable has no live holder and
#   is not live; it is removed only with --prune, which only a caller holding the
#   registry lock may pass. A lock-free caller must NOT prune: a registering
#   session creates its file and flocks it in two steps, and a removal in that
#   window unlinks the file the session just opened — losing that session from
#   the registry for good. One readdir pass, shared by the count and the project
#   probes so they cannot disagree about which sessions are live.
_devbot_live_session_files() {
  local prune=0
  [[ "${1:-}" == "--prune" ]] && prune=1

  local dir f
  dir="$(_devbot_sessions_dir)"
  [[ -d "${dir}" ]] || return 0

  for f in "${dir}"/session-*; do
    [[ -e "${f}" ]] || continue
    if flock -n "${f}" -c true 2>/dev/null; then
      [[ ${prune} -eq 1 ]] && rm -f "${f}" 2>/dev/null || true
      continue
    fi
    printf '%s\n' "${f}"
  done
}

# _devbot_live_session_count [--prune] — print the number of live devbot
#   sessions. Install-level (see the registry note above): every harness session
#   on this machine counts, whichever project it serves. Prints 0 when the
#   registry does not exist. --prune forwards to _devbot_live_session_files.
_devbot_live_session_count() {
  local live=0 _
  while IFS= read -r _; do
    live=$((live + 1))
  done < <(_devbot_live_session_files "${1:-}")
  echo "${live}"
}

# _devbot_live_session_projects — print the project dir of every live session,
#   deduplicated. A legacy session file written before project recording is
#   empty and contributes nothing; its session still counts as live.
_devbot_live_session_projects() {
  local f project
  while IFS= read -r f; do
    project="$(cat "${f}" 2>/dev/null || true)"
    [[ -n "${project}" ]] || continue
    printf '%s\n' "${project}"
  done < <(_devbot_live_session_files) | awk '!seen[$0]++'
}

_devbot_session_register() {
  # The project this session serves, recorded for the live project set
  # (_devbot_live_session_projects). Resolved in a subshell so the caller's cwd
  # is untouched; an unreadable path is recorded verbatim, and no argument
  # records the cwd.
  local project_dir
  if [[ -n "${1:-}" ]]; then
    project_dir="$(cd "$1" 2>/dev/null && pwd || printf '%s' "$1")"
  else
    project_dir="$(pwd)"
  fi

  local dir
  dir="$(_devbot_sessions_dir)"
  mkdir -p "${dir}" 2>/dev/null || return 0

  # Publish our session file while holding the registry lock, the same lock a
  # teardown holds across its probe+removal. That serializes the two: either we
  # get the lock first and our file is already visible when the teardown probes
  # (count >= 1 → it aborts), or the teardown finishes first and our containers
  # start after its removal (harmless). Proceeding on lock timeout rather than
  # failing the session — a 30s-held lock means the teardown is wedged, and a
  # session that refuses to start is worse than a narrowed race.
  _devbot_lock_wait "${dir}" 30 \
    "session registry lock held >30s — registering this session without it" || true

  # Hold an exclusive flock on this session's file for the process lifetime.
  # fd 210 is distinct from _devbot_lock_wait's fd 200.
  # Grouped: ungrouped, `exec` with only redirections applies them to THIS
  # shell, so the stderr redirect would outlive it and silence every later
  # error — including the whole of bin/up.sh, which runs after registration.
  { exec 210>"${dir}/session-$$"; } 2>/dev/null || true
  flock -x 210 2>/dev/null || true

  # Written AFTER the lock is held: a probing reader treats this session as live
  # from the lock alone, so it can never read a half-written project. An empty
  # file (a session started by an older revision) is harmless.
  printf '%s\n' "${project_dir}" >&210 2>/dev/null || true

  { exec 200>&-; } 2>/dev/null || true  # release the registry lock
}

_devbot_session_release() {
  # Idempotent — INT/TERM/EXIT traps may all fire, plus an explicit call.
  [[ "${_DEVBOT_SESSION_RELEASED:-0}" == "1" ]] && return 0
  _DEVBOT_SESSION_RELEASED=1

  local dir
  dir="$(_devbot_sessions_dir)"

  # Release our own lock and remove our file so a concurrent probe never sees
  # us as live (an inherited fd on this inode is irrelevant once unlinked).
  flock -u 210 2>/dev/null || true
  { exec 210>&-; } 2>/dev/null || true
  rm -f "${dir}/session-$$" 2>/dev/null || true

  [[ -d "${dir}" ]] || return 0

  # Serialize the probe+teardown against other releases via a lock on the
  # sessions DIRECTORY itself — flock works on a dir fd, so no lock file is
  # left behind (the dir holds only session files). Also remove the legacy
  # .release.lock an older revision created.
  rm -f "${dir}/.release.lock" 2>/dev/null || true
  _devbot_lock_wait "${dir}" 30 \
    "session registry lock held >30s by another process — skipping teardown" || return 0

  # Count (and prune) the remaining sessions, and run the teardown, all INSIDE
  # the registry lock. A session registering concurrently either publishes its
  # file before this probe (we see it and skip) or blocks on the lock until we
  # are done (its containers then start after our removal — harmless). The
  # probe and the removal must not be split across the lock release: that gap
  # is exactly what let a starting session lose its containers.
  local live
  live="$(_devbot_live_session_count --prune)"

  if [[ ${live} -gt 0 ]]; then
    # Sessions remain: run any module's reconcile.sh hook.
    # None ships today.
    # The registry lock is already held (hence _DEVBOT_REGISTRY_LOCK_HELD) — a
    # module that took it again would deadlock. Quiet on purpose: a release must
    # not spray headers over the harness's exit.
    _DEVBOT_REGISTRY_LOCK_HELD=1 _run_service_scripts "reconcile.sh" >/dev/null 2>&1 || true
  else
    # Nothing left that owns the stack: the teardown removes every container,
    # sidecars included.
    _devbot_session_teardown
  fi

  { exec 200>&-; } 2>/dev/null || true  # release the registry lock
  return 0
}

_devbot_session_teardown() {
  if ! docker info >/dev/null 2>&1; then
    return 0
  fi
  local down_script="${DEV_BOT_ROOT}/bin/down.sh"
  [[ -f "${down_script}" ]] || return 0
  # Stay quiet when this teardown follows a FAILED start (cmd_harness sets
  # _DEVBOT_START_FAILED): the start's own error is the story, and "Last
  # devbot session ended" reads as its cause. Containers are still removed.
  if [[ "${_DEVBOT_START_FAILED:-0}" != "1" ]]; then
    _info "Last devbot session ended — removing devbot containers"
  fi
  # Our caller still holds the registry lock (see _devbot_session_release).
  # Tell down.sh so it treats the lock as held rather than opening the same
  # directory and blocking forever on an flock it can never get.
  _DEVBOT_REGISTRY_LOCK_HELD=1 bash "${down_script}" >/dev/null 2>&1 || true
}


# ── Managed shell snippets ─────────────────────────────────────────────────────
#
# A module that once put a shell FUNCTION into the user's interactive shells owns
# a MARKERED BLOCK on the machine long after the release that shipped it, so it
# has to be able to take it back. A foreign definition of the same function —
# written by hand, or appended by an older setup script — is removed too: it
# calls a CLI that has moved on, and a broken wrapper is worse than none.
#
# _devbot_shell_block_remove <rc_file> <marker>
#   Remove devbot's marked block from <rc_file> and nothing else. This is how a
#   module retires a block it used to render: the machine keeps the block long
#   after the release that shipped it, and an unmanaged block is worse than none.
#
# _devbot_shell_function_strip <rc_file> <function_name>
#   Remove any definition of <function_name>: `name() { … }`, `function name { … }`
#   and one-line definitions included.

# _devbot_preserve_eof_newline <candidate> <original>
#   awk terminates every record with a newline, so rewriting a file whose last
#   line had none would add one — a change outside the block, which these edits
#   must never make. Restore the original EOF state; the sentinel stops the shell
#   from eating the newlines the file does have.
_devbot_preserve_eof_newline() {
  local candidate="${1:?candidate required}" original="${2:?original required}" content
  [[ -s "${original}" ]] || return 0
  [[ -n "$(tail -c 1 "${original}" 2>/dev/null)" ]] || return 0

  content="$(cat "${candidate}"; printf x)"
  content="${content%x}"
  content="${content%$'\n'}"
  printf '%s' "${content}" >"${candidate}"
}

_devbot_shell_block_remove() {
  local rc="${1:-}" marker="${2:-}" tmp
  [[ -n "${rc}" && -n "${marker}" ]] || return 1
  [[ -f "${rc}" ]] || return 0

  local start="# >>> devbot:${marker} >>>" end="# <<< devbot:${marker} <<<"
  # Neither marker present: nothing of ours to remove. The rewrite below
  # normalises blank lines, and a file that never carried a block must come back
  # byte-identical — trailing blank lines included.
  grep -qF -e "${start}" -e "${end}" "${rc}" 2>/dev/null || return 0

  # An unpaired marker means a damaged file, and deleting from it to EOF would
  # eat the user's rc.
  if ! awk -v start="${start}" -v end="${end}" '
    $0 == start { if (open) bad = 1; open = 1; next }
    $0 == end { if (!open) bad = 1; open = 0; next }
    END { if (open) bad = 1; exit(bad ? 1 : 0) }
  ' "${rc}"; then
    _warn "${rc} has unpaired '${marker}' block markers — left as it is"
    return 1
  fi

  local parsed_before=0
  _devbot_shell_syntax_ok "${rc}" "${rc}" && parsed_before=1

  tmp="$(mktemp "${rc}.devbot.XXXXXX")" || return 1
  # Every line outside the block is printed as it was, blank lines included: a
  # removal must not reformat the user's rc, and normalising blanks here would
  # rewrite configuration the block never touched.
  awk -v start="${start}" -v end="${end}" '
    $0 == start { skip = 1; next }
    skip == 1 { if ($0 == end) skip = 0; next }
    { print }
  ' "${rc}" >"${tmp}" || { rm -f "${tmp}"; return 1; }

  _devbot_preserve_eof_newline "${tmp}" "${rc}"

  if cmp -s "${tmp}" "${rc}"; then
    rm -f "${tmp}"
    return 0
  fi

  if ! _devbot_shell_syntax_ok "${tmp}" "${rc}"; then
    rm -f "${tmp}"
    if [[ ${parsed_before} -eq 1 ]]; then
      _warn "the rewritten ${rc} would not parse — left as it is"
    else
      _warn "${rc} did not parse before this edit either — left as it is"
    fi
    return 1
  fi

  cat "${tmp}" >"${rc}" && rm -f "${tmp}"
}

_devbot_shell_syntax_ok() {
  local candidate="${1:-}" target="${2:-}" checker=""
  case "$(basename "${target}")" in
    *zsh*|.zprofile) checker="$(command -v zsh 2>/dev/null || true)" ;;
    *) checker="$(command -v bash 2>/dev/null || true)" ;;
  esac
  [[ -n "${checker}" ]] || return 0
  "${checker}" -n "${candidate}" 2>/dev/null
}

_devbot_shell_function_strip() {
  local rc="${1:-}" name="${2:-}" tmp rc_awk=0
  [[ -n "${rc}" && -n "${name}" ]] || return 1
  [[ -f "${rc}" ]] || return 0

  local parsed_before=0
  _devbot_shell_syntax_ok "${rc}" "${rc}" && parsed_before=1

  tmp="$(mktemp "${rc}.devbot.XXXXXX")" || return 1
  # One line is held back so the opening line can consult what precedes it; the
  # same hold is what lets a marker comment be dropped with its function.
  #
  # The definition ends where its braces balance — counted with comments and
  # quoted text stripped — never at the first line that happens to start with a
  # `}`. A `};` tail, a trailing comment, an indented closing brace and a body
  # holding its own block all end in the right place; a definition whose braces
  # never balance is left alone (exit 3) instead of eating the rest of the file.
  awk -v fn="${name}" '
    # The line with comments removed (a `#` after whitespace or a separator).
    function uncommented(line,   out, i, ch, prev, q) {
      out = ""
      q = ""
      for (i = 1; i <= length(line); i++) {
        ch = substr(line, i, 1)
        if (q != "") {
          out = out ch
          if (ch == q) q = ""
          else if (ch == "\\" && q == "\"") i++
          continue
        }
        if (ch == "\"" || ch == "\047") { q = ch; out = out ch; continue }
        if (ch == "#") {
          prev = (i == 1) ? "" : substr(line, i - 1, 1)
          if (prev == "" || prev ~ /[[:space:];]/) break
        }
        out = out ch
      }
      return out
    }
    # Net brace balance of a line, ignoring braces inside quotes.
    function balance(line,   s, n, i, ch, q) {
      s = uncommented(line)
      n = 0; q = ""
      for (i = 1; i <= length(s); i++) {
        ch = substr(s, i, 1)
        if (q == "") {
          if (ch == "\"" || ch == "\047") { q = ch; continue }
          if (ch == "{") n++
          else if (ch == "}") n--
        } else if (ch == q) {
          q = ""
        } else if (ch == "\\" && q == "\"") {
          i++
        }
      }
      return n
    }
    function opens_function(line) {
      if (line ~ ("^[[:space:]]*" fn "[[:space:]]*\\(\\)[[:space:]]*\\{")) return 1
      if (line ~ ("^[[:space:]]*function[[:space:]]+" fn "([[:space:]]|\\(|\\{)")) return 1
      return 0
    }
    # Block markers are never treated as the stale comment.
    function is_marker(line) { return line ~ /^[[:space:]]*# [<>]{3} devbot:/ }
    removing == 1 {
      depth += balance($0)
      if (depth <= 0) removing = 0
      next
    }
    opens_function($0) == 1 {
      if (held != "" && !(held ~ /^[[:space:]]*#/ && !is_marker(held) && held ~ ("devbot|" fn))) print held
      held = ""
      depth = balance($0)
      if (depth > 0) removing = 1
      next
    }
    { if (held != "") print held; held = $0 }
    END {
      if (held != "") print held
      if (removing == 1) exit 3
    }
  ' "${rc}" >"${tmp}"
  rc_awk=$?

  if [[ ${rc_awk} -eq 3 ]]; then
    rm -f "${tmp}"
    _warn "the '${name}' definition in ${rc} has no matching closing brace — left as it is"
    return 1
  fi
  [[ ${rc_awk} -eq 0 ]] || { rm -f "${tmp}"; return 1; }

  # Before the comparison: awk's added newline would otherwise read as a change
  # and rewrite a file the function never appeared in.
  _devbot_preserve_eof_newline "${tmp}" "${rc}"

  if cmp -s "${tmp}" "${rc}"; then
    rm -f "${tmp}"
    return 0
  fi

  if ! _devbot_shell_syntax_ok "${tmp}" "${rc}"; then
    rm -f "${tmp}"
    if [[ ${parsed_before} -eq 1 ]]; then
      _warn "removing the '${name}' definition from ${rc} would not parse — left as it is"
    else
      _warn "${rc} did not parse before this edit either — left as it is"
    fi
    return 1
  fi

  cat "${tmp}" >"${rc}" && rm -f "${tmp}"
}

# ── Harness selection (config-driven) ─────────────────────────────────────────────
#
# _devbot_get_harness [project_dir]
#   Prints the harness name to use: "opencode", "opencode-v2" or "claudecode".
#   Per-project config (.devbot.project.jsonc) takes precedence over global.
#   Defaults to "opencode" if not set or config is missing.

_devbot_get_harness() {
  local project_dir="${1:-$(pwd)}"
  local harness
  harness="$(_devbot_get_config "harness" "${project_dir}")"

  # Validate and default
  case "${harness}" in
    opencode|opencode-v2|claudecode) echo "${harness}" ;;
    *) echo "opencode" ;;
  esac
}

# ── Boot launcher (devbot's no-command entry) ─────────────────────────────────
#
# _devbot_boot_launcher <gui:true|false> <harness-arg-count>
#   Prints "herdr" or "harness" — what a bare `devbot` hands the terminal to
#   once the container stack is up.
#
#   The bypasses and the module gate are `_devbot_herdr_wanted`'s; on top of
#   them herdr takes the terminal only when its binary resolves (HERDR_BIN_PATH,
#   else `herdr` on PATH).

# A herdr pane: herdr is restoring its workspace, so the launcher boot already
# owns the stack and this start owns no boot of it.
_devbot_in_herdr_pane() {
  [[ "${HERDR_ENV:-}" == "1" && -n "${HERDR_PANE_ID:-}" ]]
}

# herdr may take the boot: nothing asked for the harness,
# this is no herdr pane, and the module is enabled.
_devbot_herdr_wanted() {
  local gui="${1:-false}" arg_count="${2:-0}"

  if [[ "${gui}" == "true" || "${arg_count}" -gt 0 ]]; then
    return 1
  fi
  if _devbot_in_herdr_pane; then
    return 1
  fi
  _devbot_module_enabled herdr
}

_devbot_boot_launcher() {
  local gui="${1:-false}" arg_count="${2:-0}"

  if _devbot_herdr_wanted "${gui}" "${arg_count}" \
    && command -v "${HERDR_BIN_PATH:-herdr}" >/dev/null 2>&1; then
    printf 'herdr'
    return 0
  fi
  printf 'harness'
}

# herdr runs only with its binary; without one the
# boot starts the harness — install it here.
_devbot_resolve_herdr() {
  local installed="${1:-}"
  if command -v "${HERDR_BIN_PATH:-herdr}" >/dev/null 2>&1; then
    return 0
  fi
  if [[ -n "${installed}" && -x "${installed}" ]]; then
    export HERDR_BIN_PATH="${installed}"
    return 0
  fi
  return 1
}

_devbot_install_herdr_if_wanted() {
  local gui="${1:-false}" arg_count="${2:-0}"
  local installed="${HERDR_INSTALL_DIR:-${HOME}/.local/bin}/herdr"

  _devbot_herdr_wanted "${gui}" "${arg_count}" || return 0
  _devbot_resolve_herdr "${installed}" && return 0

  # Two starts on one machine must not install at once,
  # and the one that waited re-checks what the winner wrote.
  local lock="${DEV_BOT_ROOT}/storage/run/herdr-install.lock"
  if ! _devbot_lock_wait "${lock}" 90 \
    "waiting for another devbot to install herdr"; then
    _warn "herdr install skipped — could not take its lock"
    return 0
  fi
  if _devbot_resolve_herdr "${installed}"; then
    { exec 200>&-; } 2>/dev/null || true
    return 0
  fi

  bash "${DEV_BOT_ROOT}/src/tools/herdr/install.sh" \
    || _warn "herdr install failed — starting the harness instead"
  { exec 200>&-; } 2>/dev/null || true

  # It lands in ~/.local/bin, often not on PATH.
  # The launch needs the path, not the name.
  _devbot_resolve_herdr "${installed}" || true
  return 0
}

# ── GUI launch (devbot --gui) ─────────────────────────────────────────────────────
#
# `devbot --gui` opens the harness's desktop app on the project instead of
# starting its CLI. Both apps register a URL scheme that opens a folder:
#   claudecode → Claude desktop,   claude://code/new?folder=<dir>
#   opencode   → OpenCode desktop, opencode://open-project?directory=<dir>
# The app is addressed by bundle id (`open -b`), so an unrelated app that merely
# shares the display name is never launched, and "not installed" is the exit
# status of `open` itself rather than a path guess.
#
# _devbot_gui_spec <harness> <project_dir>
#   Sets _DEVBOT_GUI_APP (display name), _DEVBOT_GUI_BUNDLE_ID, _DEVBOT_GUI_URL and
#   _DEVBOT_GUI_NOTE (a known limitation of that app, empty when there is none).
#   Returns 1 for a harness with no desktop app.
#
# _devbot_launch_gui <harness> <project_dir>
#   Opens the app on the project, then holds until INT/TERM. The hold is the
#   point: the CLI harness runs as a child, so the session registry knows when
#   it ends. `open` returns at once, and without the hold the caller would
#   release the session straight away — the last session out removes the
#   docker services, pulling the MCP servers out from under the app that just
#   opened. Returns 1 when `open` is missing or the app is not installed.

_devbot_gui_spec() {
  local harness="$1" project_dir="$2" encoded
  _DEVBOT_GUI_NOTE=""
  encoded="$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "${project_dir}")" || return 1
  case "${harness}" in
    claudecode)
      _DEVBOT_GUI_APP="Claude"
      _DEVBOT_GUI_BUNDLE_ID="com.anthropic.claudefordesktop"
      _DEVBOT_GUI_URL="claude://code/new?folder=${encoded}"
      ;;
    opencode)
      _DEVBOT_GUI_APP="OpenCode"
      _DEVBOT_GUI_BUNDLE_ID="ai.opencode.desktop"
      _DEVBOT_GUI_URL="opencode://open-project?directory=${encoded}"
      # Observed on OpenCode desktop 1.19: it loads plugins under Node, which
      # cannot resolve dev-bot's extensionless TypeScript imports, so
      # on-hooks.ts / mcp-sync.ts (and the opencode-pty plugin) fail to load.
      _DEVBOT_GUI_NOTE="OpenCode desktop loads plugins with Node, which cannot import dev-bot's TypeScript plugins — hooks (guards, formatters) and MCP sync do not run in the app (observed on 1.19). Use the CLI when you need them."
      ;;
    *)
      return 1
      ;;
  esac
}

_devbot_launch_gui() {
  local harness="$1" project_dir="$2"

  if ! command -v open >/dev/null 2>&1; then
    _error "--gui needs the macOS 'open' command — it is not available on this system."
    return 1
  fi
  if ! _devbot_gui_spec "${harness}" "${project_dir}"; then
    _error "--gui: the '${harness}' harness has no desktop app."
    return 1
  fi

  # `open` hands its environment to an app it cold-starts, and from there to
  # every process that app spawns (agent shells, hooks, tests). DEV_BOT_GUI is
  # devbot's own switch for this one launch — if it leaks, any direct start.sh
  # run under the app mistakes itself for a --gui launch and hangs in the hold.
  if ! env -u DEV_BOT_GUI open -b "${_DEVBOT_GUI_BUNDLE_ID}" "${_DEVBOT_GUI_URL}" >/dev/null 2>&1; then
    _error "${_DEVBOT_GUI_APP} desktop app not found (bundle id ${_DEVBOT_GUI_BUNDLE_ID})."
    _error "  Install it, or run 'devbot' without --gui to use the CLI."
    return 1
  fi

  _info "Opened ${_DEVBOT_GUI_APP} on ${project_dir}"
  [[ -n "${_DEVBOT_GUI_NOTE}" ]] && _warn "${_DEVBOT_GUI_NOTE}"
  _info "devbot services stay up while this terminal is open — press Ctrl-C to release them."

  # Hold. Short sleeps rather than one long `wait`: a trapped signal is acted on
  # when the foreground sleep ends (immediately for Ctrl-C, which also reaches
  # the sleep; within 2s for a bare TERM), with no window between "test the
  # flag" and "start waiting" in which a signal could be lost.
  local stop=0
  trap 'stop=1' INT TERM
  while [[ "${stop}" -eq 0 ]]; do
    sleep 2
  done
  trap - INT TERM
  return 0
}

# ── Post-session error log check ───────────────────────────────────────────────

# _devbot_rotate_session_logs <project_dir>
#   Rotates the previous session's .agents/logs/*.log files out of the way:
#   each becomes .agents/logs/rotated/<YYYYMMDD>-<name>-<NNN>.log (date prefix,
#   zero-padded 3-digit sequence to avoid collisions). Old logs are preserved;
#   writers start fresh files, so the post-exit check only sees this session.
#
# COPY-and-truncate, never rename: the MCP servers are children of the
# long-lived `opencode` service and keep appending to the log they opened at
# start-up. A rename moves the inode out from under them, so they keep writing
# into rotated/ and the CURRENT session's log never appears — invisible to
# _devbot_check_session_logs, which never scans rotated/ (audit-01 FAIL-5). With
# O_APPEND writers (bash `>>`) the truncation is safe: their next append lands at
# the start of the now-empty file.
_devbot_rotate_session_logs() {
  local project_dir="${1:-$(pwd)}"
  local logs_dir="${project_dir}/.agents/logs"
  [[ -d "${logs_dir}" ]] || return 0

  local rotated_dir="${logs_dir}/rotated"
  mkdir -p "${rotated_dir}" 2>/dev/null || return 0

  local date_stamp
  date_stamp="$(date +%Y%m%d)"

  local file base nnn target
  for file in "${logs_dir}"/*.log; do
    # Only a regular file: rotating through a symlink would truncate whatever it
    # points at, and the log directory is not ours alone to police.
    [[ -f "${file}" && ! -L "${file}" ]] || continue
    # Nothing was written since the last rotation — leave it, so an idle log
    # does not accumulate one empty copy per session.
    [[ -s "${file}" ]] || continue
    base="$(basename "${file}")"
    nnn=1
    while [[ ${nnn} -le 999 ]]; do
      target="${rotated_dir}/${date_stamp}-${base%.log}-$(printf '%03d' "${nnn}").log"
      [[ ! -e "${target}" ]] && break
      nnn=$((nnn + 1))
    done
    # `cp` then truncate keeps the inode the long-lived writers hold, but the
    # copy can miss a write that lands between its last read and the truncate.
    # So the copy is retried until it has caught up with the live size, and if
    # the writer never pauses the rotation is abandoned (the stale copy is
    # dropped) rather than truncating bytes that were never copied — the next
    # session tries again.
    local attempt copied size again rotated=0
    for attempt in 1 2 3; do
      cp -p "${file}" "${target}" 2>/dev/null || break
      copied="$(wc -c < "${target}" 2>/dev/null | tr -d '[:space:]')"
      size="$(wc -c < "${file}" 2>/dev/null | tr -d '[:space:]')"
      [[ -n "${copied}" && -n "${size}" ]] || break
      if [[ "${size}" -le "${copied}" ]]; then
        # Confirm the writer is idle before truncating: sample the size once
        # more after a short pause. A writer that appends during the copy or the
        # confirmation simply fails the test and retries.
        sleep 0.2 2>/dev/null || sleep 1
        again="$(wc -c < "${file}" 2>/dev/null | tr -d '[:space:]')"
        if [[ "${again}" == "${size}" ]]; then
          : > "${file}" 2>/dev/null || true
          rotated=1
          break
        fi
      fi
    done
    [[ ${rotated} -eq 1 ]] || rm -f "${target}" 2>/dev/null || true
  done

  # tools-grades.csv is the one session artefact outside the *.log glob and it
  # grew unbounded (9k rows, 1.2 MB) — but it is a history, not a stream, so it
  # is capped by size rather than split every session. record-grades rewrites
  # the file whole from the rows it reads, so a moved file costs one row's
  # history, never a parse failure; the .1 generation keeps the previous cap's
  # worth. DEV_BOT_GRADES_MAX_BYTES overrides the 5 MB default.
  _devbot_cap_file "${logs_dir}/tools-grades.csv" \
    "${DEV_BOT_GRADES_MAX_BYTES:-$((5 * 1024 * 1024))}"

  return 0
}

# _devbot_cap_file <path> <max_bytes>
#   Rotates <path> to <path>.1 (replacing any previous generation) when it is
#   larger than <max_bytes>. Bounds a log no other mechanism rotates — the
#   opencode harness log reached 100 MB and never shrank. Silent when the file is
#   missing or within the cap, and never fails the caller.
_devbot_cap_file() {
  local file="$1" max_bytes="$2"
  [[ -f "${file}" && -r "${file}" ]] || return 0

  local size
  size="$(wc -c < "${file}" 2>/dev/null | tr -d '[:space:]')" || return 0
  [[ "${size}" =~ ^[0-9]+$ ]] || return 0
  [[ "${size}" -gt "${max_bytes}" ]] || return 0

  mv -f "${file}" "${file}.1" 2>/dev/null || true
}

# _devbot_check_session_logs <project_dir>
#   Scans the current .agents/logs/*.log files (fresh for this session, thanks
#   to _devbot_rotate_session_logs) for error-level lines and prints an alert:
#   per file, the total match count plus one representative line per distinct
#   error type (lines normalized by stripping leading [token] prefixes and
#   collapsing whitespace) with a per-type count. Silent when nothing matches.
#   Rotated logs under .agents/logs/rotated/ are never scanned.
#   Called by the harness start.sh scripts after the harness exits.
#   Report-style logs are skipped: their normal content legitimately contains
#   error-like words (e.g. lint-k8s.log holds kube-linter's findings summary
#   "Error: found N lint errors" and format-*.log holds prettier's
#   "Error formatting … failed" reports of invalid input — hook REPORTS, not
#   session errors; audit-25 FAIL-1).
_devbot_check_session_logs() {
  local project_dir="${1:-}"
  [[ -n "${project_dir}" && -d "${project_dir}" ]] || return 0

  local logs_dir="${project_dir}/.agents/logs"
  [[ -d "${logs_dir}" ]] || return 0

  # Word-bounded error verbs + bare "constraint" (catches SQLITE_CONSTRAINT /
  # SQLITE_CONSTRAINT_PRIMARYKEY tokens even without the word "failed" — the
  # _\b_ boundaries would miss the compound token). A runtime `WARN:` line
  # (e.g. "index-project skipped … outside the gateway root") must alert too,
  # or a silently-degraded capability stays hidden (audit-80 N12).
  local pattern='(\b(error|fatal|traceback|exception|failed)\b|constraint|\bWARN:)'
  # Known-benign qmd graceful-degradation lines: when the shared GPU lacks VRAM
  # (concurrent e2e containers / host ollama), qmd's query-time reranker and
  # query-expansion skip with an InsufficientMemoryError and the search still
  # works — degraded quality, not a runtime failure (audit-45 §4). These lines
  # must not trip the session-end alert the way a genuine crash would.
  local benign='(Reranker unavailable|Structured query expansion failed|GPU init failed|no GPU acceleration|InsufficientMemoryError|skipping reranking)'
  # Only a line that OPENS with the level tag is a diagnostic: the adapter emits
  # one "[INFO] ... event stream: first session.tool.failed" per process, which
  # names no tool and no failure (audit-03 F3). Anchored, so message text
  # ("... dependency [INFO] failed") and a lowercase "[info]" still alert.
  local diagnostic='^(\[[^]]*\][[:space:]]+)?\[(INFO|DEBUG)\]'
  # Report logs and session transcripts. A transcript repeats everything the
  # agent said and ran, so scanning it counts the audit's own prose as errors
  # (54 hits in one headless run, audit-02 F2).
  local report_logs="lint-k8s.log format-md.log format-json.log format-yml.log devbot-audit-run.log devbot-test-run.log"
  local file count found=0
  while IFS= read -r file; do
    [[ -n "${file}" ]] || continue
    case " ${report_logs} " in
      *" $(basename "${file}") "*) continue ;;
    esac
    count="$(grep -iE "${pattern}" "${file}" 2>/dev/null \
      | grep -viE "${benign}" | grep -vE "${diagnostic}" | grep -c . || true)"
    if [[ "${count}" =~ ^[0-9]+$ ]] && (( count > 0 )); then
      found=$((found + 1))
      if [[ ${found} -eq 1 ]]; then
        _warn "Session finished with error log entries in .agents/logs/:"
      fi

      # Distinct error types: normalized matching lines, most frequent first.
      local types type_count
      types="$(grep -iE "${pattern}" "${file}" 2>/dev/null \
        | grep -viE "${benign}" | grep -vE "${diagnostic}" \
        | sed -E 's/^\[[^]]*\][[:space:]]*//g; s/[[:space:]]+/ /g; s/^[[:space:]]+//; s/[[:space:]]+$//' \
        | sort | uniq -c | sort -rn || true)"
      type_count="$(printf '%s\n' "${types}" | grep -c . 2>/dev/null || true)"
      [[ "${type_count}" =~ ^[0-9]+$ ]] || type_count=0
      echo "  - ${file}: ${count} error line(s), ${type_count} type(s)"
      printf '%s\n' "${types}" | while read -r n text; do
        [[ -n "${n}" ]] || continue
        echo "      ${text}: ${n}x"
      done
    fi
  done < <(find "${logs_dir}" -maxdepth 1 -name "*.log" 2>/dev/null | sort)

  return 0
}

# ── Memory delete→prune self-heal (pre-harness launch) ───────────────────────────

# _devbot_prune_memories_detached <project_dir>
#   Fires the memory delete→prune self-heal (qmd: cleanup && update, no embed;
#   mdctx: incremental build of project + global indexes; md-search: incremental
#   index build of each collection) detached BEFORE the
#   harness starts. The engine is the one selected by memory_search_provider;
#   the reindex tool dispatches internally. Moved out of the session.created
#   hook (memory/hooks.json) into the harness start.sh scripts (audit-36):
#     - it runs per launch, not only on the first session.created of a process
#       (audit-34 NOTE-8), and
#     - the engine gets a head start ahead of the MCP-server fleet boot at
#       session start, whose concurrent-launch contention exceeded the client's
#       30s connect budget for the two heaviest servers (audit-35 FAIL).
#   The prune tool (reindex-memories.mcp.sh prune) backgrounds + disowns the
#   engine itself; this helper additionally detaches the invocation from
#   start.sh and writes a marker line so audits can cross-check the governing
#   project's `<devbot-dir>/logs/memory-index.log` (engine-agnostic name).
#   Fail-open and silent: no engine binary, no memory vault, or a disabled
#   memory module means "no prune needed here" — it never blocks or fails the
#   harness launch.
_devbot_prune_memories_detached() {
  local project_dir="${1:-$(pwd)}"
  # Who fired it: start.sh on a normal launch, or a launcher that boots no
  # start.sh (the audit fixture's headless path). The marker says which, so a
  # log reader is not told the wrong origin.
  local origin="${2:-devbot start.sh}"
  [[ -n "${project_dir}" && -d "${project_dir}" ]] || return 0

  # Disabled memory module → no prune (and no memory-index.log to write).
  if _devbot_get_disabled_modules "${project_dir}" | grep -q '"memory"'; then
    return 0
  fi

  # No memory vault → nothing to prune.
  local devbot_dir vault
  devbot_dir="$(_devbot_get_project_dir "${project_dir}")"
  vault="${project_dir}/${devbot_dir}/memory"
  [[ -d "${vault}" ]] || return 0

  # Fail open when the SELECTED engine's binary is missing.
  local provider
  provider="$(_devbot_get_memory_search_provider "${project_dir}")"
  case "${provider}" in
    md-search) command -v md-search >/dev/null 2>&1 || return 0 ;;
    mdctx) command -v mdctx >/dev/null 2>&1 || return 0 ;;
    *) command -v qmd >/dev/null 2>&1 || return 0 ;;
  esac

  # Resolve the tool next to this file (functions.sh → src/_shared), not via
  # DEV_BOT_ROOT, which may be overridden to a sandbox root in tests.
  local shared_dir tool
  shared_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  tool="${shared_dir}/../agentic/memory/tools/reindex-memories/reindex-memories.mcp.sh"
  [[ -f "${tool}" ]] || return 0

  # Runtime state belongs to the governing project (a polyrepo child logs under
  # the polyrepo), matching the reindex engine's own log destination.
  local governing logs_dir
  governing="$(_devbot_governing_project "${project_dir}")"
  logs_dir="${governing}/$(_devbot_get_project_dir "${governing}")/logs"
  mkdir -p "${logs_dir}" 2>/dev/null || return 0

  # Marker line (synchronous) so a session can prove the prune fired; the
  # engine work itself runs detached inside the tool.
  printf '[reindex-memories-prune-start] %s: detached memory prune (%s) launched before harness\n' "${origin}" "${provider}" \
    >> "${logs_dir}/memory-index.log" 2>/dev/null || true

  ( cd "${project_dir}" && bash "${tool}" prune ) >> "${logs_dir}/memory-index.log" 2>&1 &
  disown 2>/dev/null || true

  return 0
}

# ── Codebase engine provider (config-driven) ───────────────────────────────────
#
# _devbot_get_codebase_provider [project_dir]
#   Prints the active codebase engine module name: "opencodebase-index" or
#   "codebase-memory". Selected by the global-only key "codebase_index_provider"
#   in .devbot.global.jsonc; absent or invalid => "codebase-memory" (the new
#   capability default). project_dir is accepted for signature symmetry but not
#   read in v1 — the provider is deliberately global-only (no per-project
#   override yet).

_devbot_get_codebase_provider() {
  local shared_dir
  shared_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  local reader="${shared_dir}/read_jsonc.py"
  local global_config
  global_config="$(_devbot_global_config)"

  local provider=""
  if [[ -f "${global_config}" ]]; then
    provider=$(python3 "${reader}" "${global_config}" "codebase_index_provider" 2>/dev/null || true)
  fi

  # `codebase-index` is the pre-1.26 spelling of the Ollama engine, accepted
  # until the 1.26.0 config migration has rewritten every installed config.
  case "${provider}" in
    codebase-index) echo "opencodebase-index" ;;
    opencodebase-index | codebase-memory) echo "${provider}" ;;
    *) echo "codebase-memory" ;;
  esac
}

# _devbot_codebase_memory_root
#   Prints the repo root the shared codebase-memory gateway bind-mounts read-only
#   (docker-compose.yml mounts ${CODEBASE_MEMORY_ROOT:-$HOME} at the same path).
#   An explicit CODEBASE_MEMORY_ROOT wins, then a persisted `codebase_memory_root`
#   in .devbot.global.jsonc (written by _devbot_persist_codebase_memory_root so
#   an env-less later invocation keeps the same mount — audit-80 FAIL-3).
#   Otherwise it is the common ancestor of $HOME and every existing registered
#   project, so a gateway that defaults to $HOME widens just enough to cover a
#   project living outside it. It never narrows below $HOME (which would drop
#   caches under it) and never resolves to "/" (which would shadow the
#   container's own filesystem) — in both cases it stays $HOME, and a project in
#   a disjoint tree needs an explicit CODEBASE_MEMORY_ROOT.
_devbot_codebase_memory_root() {
  local shared_dir config
  shared_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  config="$(_devbot_global_config)"

  if [[ -n "${CODEBASE_MEMORY_ROOT:-}" ]]; then
    printf '%s\n' "${CODEBASE_MEMORY_ROOT%/}"
    return 0
  fi

  # Persisted root — keeps the gateway root stable across invocations that do
  # not carry the variable (the harness-launch `devbot`).
  if [[ -f "${config}" ]] && command -v python3 >/dev/null 2>&1; then
    local configured
    configured="$(python3 "${shared_dir}/read_jsonc.py" "${config}" "codebase_memory_root" 2>/dev/null || true)"
    if [[ -n "${configured}" && "${configured}" != "null" ]]; then
      printf '%s\n' "${configured%/}"
      return 0
    fi
  fi

  local root=""
  if [[ -f "${config}" ]] && command -v python3 >/dev/null 2>&1; then
    root="$(python3 - "${config}" "${HOME}" "${shared_dir}/read_jsonc.py" <<'PY' 2>/dev/null || true
import json, os, subprocess, sys

config, home, reader = sys.argv[1], sys.argv[2], sys.argv[3]
try:
    projects = json.loads(subprocess.check_output(["python3", reader, config, "projects"]))
except Exception:
    projects = []
if not isinstance(projects, list):
    projects = []

# $HOME is always a candidate: the default root is $HOME, so the ancestor must
# never be narrower than it.
candidates = [os.path.abspath(home)]
for project in projects:
    if isinstance(project, str) and os.path.isabs(project) and os.path.isdir(project):
        candidates.append(os.path.normpath(project))

try:
    common = os.path.commonpath(candidates)
except ValueError:
    common = ""
if common in ("", "/"):
    common = os.path.abspath(home)
print(os.path.normpath(common))
PY
)"
  fi
  [[ -n "${root}" ]] || root="${HOME}"
  printf '%s\n' "${root%/}"
}

# _devbot_playwright_root
#   Prints the root the shared playwright gateway bind-mounts. An explicit
#   PLAYWRIGHT_ROOT wins, then a persisted `playwright_root`, then the
#   codebase-memory root — a client's declared workspace root must resolve at
#   its real path inside the container, and the registered projects are exactly
#   the set that has to.
#
#   The persisted value is what makes the root MACHINE-wide: the gateway is one
#   shared container, so a per-invocation override in one project would recreate
#   it under every other project's live sessions. `devbot up` persists an
#   explicit value, and every later start (in any project) resolves the same one.
#
#   Every consumer resolves it here — `bin/down.sh` and `bin/up.sh --is-up`
#   interpolate the same compose file as `main()` does, and compose aborts on a
#   missing mandatory variable ("/" is refused too: stripping its trailing slash
#   would leave an empty value that reads as a valid root).
_devbot_playwright_root() {
  local root="" shared_dir config
  if [[ -n "${PLAYWRIGHT_ROOT:-}" ]]; then
    root="${PLAYWRIGHT_ROOT}"
  else
    shared_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    config="$(_devbot_global_config)"
    if [[ -f "${config}" ]] && command -v python3 >/dev/null 2>&1; then
      root="$(python3 "${shared_dir}/read_jsonc.py" "${config}" "playwright_root" 2>/dev/null || true)"
      [[ "${root}" == "null" ]] && root=""
    fi
    [[ -n "${root}" ]] || root="$(_devbot_codebase_memory_root)"
  fi
  # Strip EVERY trailing slash, then refuse the host root: `//` collapses to
  # `/`, which would bind-mount the whole host filesystem over the image.
  while [[ "${root}" == */ ]]; do
    root="${root%/}"
  done
  if [[ -z "${root}" || "${root}" != /* || "${root}" == "/" ]]; then
    _fatal "PLAYWRIGHT_ROOT must be an absolute path other than '/': '${PLAYWRIGHT_ROOT:-}'"
    return 1
  fi
  printf '%s\n' "${root}"
}

# _devbot_persist_playwright_root <root>
#   Record the gateway's mount root in .devbot.global.jsonc, so an explicit
#   override outlives the invocation that set it and every project resolves the
#   same machine-wide value. Fail-open: a missing config or writer is harmless.
_devbot_persist_playwright_root() {
  local root="${1%/}"
  # Only an absolute, non-root path can serve as a bind mount.
  [[ -n "${root}" && "${root}" == /* && "${root}" != "/" ]] || return 0
  local shared_dir writer config value
  shared_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  writer="${shared_dir}/set_jsonc_key.py"
  config="$(_devbot_global_config)"
  [[ -f "${writer}" && -f "${config}" ]] || return 0
  command -v python3 >/dev/null 2>&1 || return 0
  value="$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "${root}" 2>/dev/null || true)"
  [[ -n "${value}" ]] || return 0
  python3 "${writer}" "${config}" "playwright_root" "${value}" >/dev/null 2>&1 || true
}

# _devbot_export_playwright_root
#   Resolve and export PLAYWRIGHT_ROOT for a process that hands a compose file
#   to docker. Fails loudly rather than exporting an unusable root.
_devbot_export_playwright_root() {
  local root
  root="$(_devbot_playwright_root)" || return 1
  export PLAYWRIGHT_ROOT="${root}"
}

# _devbot_persist_codebase_memory_root <root>
#   Write the gateway root to .devbot.global.jsonc (comment-preserving, via
#   set_jsonc_key.py) so a later env-less `devbot up` resolves the same mount
#   instead of reverting to the derived default (audit-80 FAIL-3). Fail-open:
#   a missing config or writer leaves the invocation unchanged.
_devbot_persist_codebase_memory_root() {
  local root="${1%/}"
  # Only an absolute, non-root path can serve as the gateway's repo mount: `/`
  # would shadow the container's own filesystem and a relative path is
  # meaningless there. Skip anything else rather than pin a broken root.
  [[ -n "${root}" && "${root}" == /* && "${root}" != "/" ]] || return 0
  local shared_dir writer config
  shared_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  writer="${shared_dir}/set_jsonc_key.py"
  config="$(_devbot_global_config)"
  [[ -f "${writer}" && -f "${config}" ]] || return 0
  command -v python3 >/dev/null 2>&1 || return 0
  local value
  value="$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "${root}" 2>/dev/null || true)"
  [[ -n "${value}" ]] || return 0
  python3 "${writer}" "${config}" "codebase_memory_root" "${value}" >/dev/null 2>&1 || true
}

# _devbot_warn_codebase_memory_scope <project-dir> <gateway-root>
#   Warn when a project sits outside the codebase-memory gateway's bind root.
#   index-project.sh silently skips such a project, so the index stays empty
#   with no console signal; this makes the no-op visible at `devbot up`. Silent
#   when the project is at or under the root.
_devbot_warn_codebase_memory_scope() {
  local project="${1%/}" root="${2%/}"
  [[ -n "${project}" && -n "${root}" ]] || return 0
  if [[ "${project}" == "${root}" || "${project}" == "${root}/"* ]]; then
    return 0
  fi
  _warn "codebase-memory: project ${project} is outside the gateway repo root ${root}"
  _warn "  the codebase index will stay empty — set CODEBASE_MEMORY_ROOT=${project} and re-run 'devbot up'"
}

# ── Memory-search engine provider (config-driven) ─────────────────────────────
#
# _devbot_get_memory_search_provider [project_dir]
#   Prints the active memory-search engine module name: "qmd", "mdctx" or
#   "md-search". Selected by the global-only key "memory_search_provider" in
#   .devbot.global.jsonc; absent or invalid => "md-search" (the local semantic
#   SQLite-index default). The DEVBOT_MEMORY_SEARCH_PROVIDER env override
#   wins for hermetic tests. project_dir is accepted for signature symmetry
#   but not read in v1 — the provider is deliberately global-only (no
#   per-project override yet).

_devbot_get_memory_search_provider() {
  local shared_dir
  shared_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  local reader="${shared_dir}/read_jsonc.py"
  local global_config
  global_config="$(_devbot_global_config)"

  # DEVBOT_MEMORY_SEARCH_PROVIDER env override wins (hermetic tests — mirrors
  # search-memories.py's SEARCH_MEMORIES_PROVIDER).
  local provider="${DEVBOT_MEMORY_SEARCH_PROVIDER:-}"
  if [[ -z "${provider}" && -f "${global_config}" ]]; then
    provider=$(python3 "${reader}" "${global_config}" "memory_search_provider" 2>/dev/null || true)
  fi

  case "${provider}" in
    qmd | mdctx | md-search) echo "${provider}" ;;
    *) echo "md-search" ;;
  esac
}

# _devbot_mdctx_build <corpus> <index>
#   Build beside the destination, publish by rename, return mdctx's status; a
#   failed or killed build leaves the previous index intact. mdctx truncates
#   its -o file in place, so the live index must never be its target (ARC-1161).
#   Every writer holds the memory index lock, so the sibling may be shared: the
#   next build re-seeds it and a killed one cannot publish underneath.
_devbot_mdctx_build() {
  local corpus="${1:?Usage: _devbot_mdctx_build <corpus> <index>}" index="${2:?}"
  local tmp="${index}.tmp" rc
  mkdir -p "$(dirname "${index}")" 2>/dev/null || true
  rm -f "${tmp}" 2>/dev/null
  [[ -f "${index}" ]] && cp -f "${index}" "${tmp}" 2>/dev/null
  mdctx build "${corpus}" -o "${tmp}"
  rc=$?
  if [[ ${rc} -eq 0 ]]; then
    if ! mv -f "${tmp}" "${index}" 2>/dev/null; then
      rc=1
      rm -f "${tmp}" 2>/dev/null || true
    fi
  else
    rm -f "${tmp}" 2>/dev/null || true
  fi
  return "${rc}"
}

# _devbot_md_search_index_valid <index>
#   True when the SQLite file passes quick_check and carries the md-search schema
#   tables — a truncated or header-only file is not a usable index.
_devbot_md_search_index_valid() {
  local index="${1:?Usage: _devbot_md_search_index_valid <index>}"
  [[ -f "${index}" ]] || return 1
  python3 - "${index}" <<'PY'
import sqlite3
import sys

required = {"metadata", "documents", "chunks"}
try:
    conn = sqlite3.connect(sys.argv[1])
    try:
        check = conn.execute("PRAGMA quick_check").fetchall()
        tables = {
            row[0]
            for row in conn.execute(
                "SELECT name FROM sqlite_master WHERE type = 'table'"
            )
        }
        schema = conn.execute(
            "SELECT value FROM metadata WHERE key = 'schema_version'"
        ).fetchone()
    finally:
        conn.close()
except sqlite3.Error:
    sys.exit(1)
sys.exit(0 if check == [("ok",)] and required <= tables and schema is not None else 1)
PY
}

# _devbot_md_search_build <corpus> <index>
#   Build or refresh the md-search SQLite index for <corpus> at <index>.
#   Runs from the index directory so a stray project .md-search.yaml cannot
#   alter the embedding config; md-search reconciles deleted files itself. A
#   damaged index is removed first — md-search refuses to open a corrupt db.
_devbot_md_search_build() {
  local corpus="${1:?Usage: _devbot_md_search_build <corpus> <index>}" index="${2:?}"
  local dir
  dir="$(dirname "${index}")"
  mkdir -p "${dir}" 2>/dev/null || true
  if [[ -f "${index}" ]] && ! _devbot_md_search_index_valid "${index}"; then
    rm -f "${index}" "${index}-wal" "${index}-shm" 2>/dev/null || true
  fi
  ( cd "${dir}" && md-search index "${corpus}" --db-path "${index}" )
}

# _devbot_find_memory_engine_binary <binary> <dir>...
#   Prepends the first directory holding an executable <binary> to PATH and
#   returns 0; returns 1 when none holds it.
_devbot_find_memory_engine_binary() {
  local binary="${1:?Usage: _devbot_find_memory_engine_binary <binary> <dir>...}"
  shift
  local candidate
  for candidate in "$@"; do
    if [[ -f "${candidate}/${binary}" && -x "${candidate}/${binary}" ]]; then
      PATH="${candidate}:${PATH}"
      export PATH
      return 0
    fi
  done
  return 1
}

# _devbot_md_search_version_ok [binary-path]
#   True when the md-search binary supports --rerank (>= 0.4.0).
_devbot_md_search_version_ok() {
  local binary="${1:-md-search}" raw version major minor rest
  raw="$("${binary}" --version 2>/dev/null | head -1)" || return 1
  version="$(printf '%s' "${raw}" | sed 's/^[^0-9]*//')"
  IFS=. read -r major minor rest <<<"${version}"
  [[ "${major}" =~ ^[0-9]+$ && "${minor}" =~ ^[0-9]+$ ]] || return 1
  (( major > 0 || (major == 0 && minor >= 4) ))
}

# _devbot_engine_binary_ready <provider> <binary>
#   True when the engine binary on PATH is usable (md-search >= 0.4.0).
_devbot_engine_binary_ready() {
  local provider="$1" binary="$2" path
  path="$(command -v "${binary}" 2>/dev/null)" || return 1
  if [[ "${provider}" == "md-search" ]]; then
    _devbot_md_search_version_ok "${path}"
  fi
}

# _devbot_ensure_memory_engine_binary <provider>
#   Make the given memory-search engine CLI available, running that module's
#   install.sh (under a cross-process lock) when the binary is missing or, for
#   md-search, too old for --rerank. Logs progress; returns 1 on failure.
_devbot_ensure_memory_engine_binary() {
  local provider="${1:-}"
  local binary=""
  case "${provider}" in
    md-search) binary="md-search" ;;
    mdctx) binary="mdctx" ;;
    qmd) binary="qmd" ;;
    *) return 1 ;;
  esac
  # Fast path: a usable binary on PATH needs no package-manager probing.
  if _devbot_engine_binary_ready "${provider}" "${binary}"; then
    return 0
  fi

  # A previous install may have linked the binary into a dir init's PATH does
  # not carry (~/.local/bin, Bun's global bin, npm's configured global prefix).
  local candidate npm_prefix="" bun_bin=""
  local -a candidates=(
    "${HOME}/.local/bin"
    "${BUN_INSTALL:-${HOME}/.bun}/bin"
    "${HOME}/.npm-global/bin"
    "/usr/local/bin"
  )
  if command -v bun >/dev/null 2>&1; then
    bun_bin="$(bun pm bin -g 2>/dev/null || true)"
    if [[ -n "${bun_bin}" && "${bun_bin}" != "undefined" ]]; then
      candidates+=("${bun_bin}")
    fi
  fi
  if command -v npm >/dev/null 2>&1; then
    npm_prefix="$(npm config get prefix 2>/dev/null || true)"
    if [[ -n "${npm_prefix}" && "${npm_prefix}" != "undefined" ]]; then
      candidates+=("${npm_prefix}/bin")
    fi
  fi
  if ! _devbot_engine_binary_ready "${provider}" "${binary}"; then
    _devbot_find_memory_engine_binary "${binary}" "${candidates[@]}" || true
  fi
  if _devbot_engine_binary_ready "${provider}" "${binary}"; then
    return 0
  fi

  local shared_dir installer
  shared_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  installer="${shared_dir}/../agentic/${provider}/install.sh"
  if [[ ! -f "${installer}" ]]; then
    _warn "${binary} not installed and installer not found at ${installer}"
    return 1
  fi

  # `devbot init --all` runs one worker per project; concurrent npm reify hangs,
  # so serialise the check-and-install and re-scan once the lock is held.
  local lock_file="${XDG_CACHE_HOME:-${HOME}/.cache}/devbot/memory-engine-install.lock"
  if ! _devbot_lock_wait "${lock_file}" 300 "another dev-bot init is installing ${binary} — skipping install"; then
    if ! _devbot_engine_binary_ready "${provider}" "${binary}"; then
      _devbot_find_memory_engine_binary "${binary}" "${candidates[@]}" || true
    fi
    _devbot_engine_binary_ready "${provider}" "${binary}" && return 0
    _warn "${binary} install skipped — could not take the install lock"
    return 1
  fi
  # Another init may have installed it while we waited for the lock.
  if ! _devbot_engine_binary_ready "${provider}" "${binary}"; then
    _devbot_find_memory_engine_binary "${binary}" "${candidates[@]}" || true
  fi
  if ! _devbot_engine_binary_ready "${provider}" "${binary}"; then
    if [[ "${provider}" == "md-search" ]] && command -v md-search >/dev/null 2>&1; then
      _info "md-search $(md-search --version 2>/dev/null || echo unknown) is older than 0.4.0 — updating it now"
    else
      _info "${binary} not installed — installing it now"
    fi
    if ! bash "${installer}"; then
      { exec 200>&-; } 2>/dev/null || true
      _warn "${binary} installation failed — run devbot install first"
      return 1
    fi
  fi
  { exec 200>&-; } 2>/dev/null || true

  # install.sh runs in a child shell, so its PATH update does not reach us.
  # Prefer a supported binary from the known dirs over an older one on PATH.
  if ! _devbot_engine_binary_ready "${provider}" "${binary}"; then
    local cand_bin
    for candidate in "${candidates[@]}"; do
      cand_bin="${candidate}/${binary}"
      [[ -f "${cand_bin}" && -x "${cand_bin}" ]] || continue
      if [[ "${provider}" == "md-search" ]] && ! _devbot_md_search_version_ok "${cand_bin}"; then
        continue
      fi
      if [[ "${candidate}" != "${HOME}/.local/bin" ]]; then
        mkdir -p "${HOME}/.local/bin" 2>/dev/null || true
        ln -sf "${cand_bin}" "${HOME}/.local/bin/${binary}" 2>/dev/null || true
      fi
      if [[ -f "${HOME}/.local/bin/${binary}" && -x "${HOME}/.local/bin/${binary}" ]]; then
        PATH="${HOME}/.local/bin:${PATH}"
      else
        PATH="${candidate}:${PATH}"
      fi
      export PATH
      break
    done
  fi
  _devbot_engine_binary_ready "${provider}" "${binary}"
}

# _devbot_ensure_md_search_model
#   Ensure md-search's embedding and reranker models are available by indexing
#   and reranking two tiny temporary notes through md-search itself.
_devbot_ensure_md_search_model() {
  command -v md-search >/dev/null 2>&1 || return 1
  local tmp output count
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/devbot-md-search-warmup.XXXXXX")" || return 1
  mkdir -p "${tmp}/corpus"
  printf '# Model warm-up A\n\nThis note verifies and fetches the embedding model.\n' \
    > "${tmp}/corpus/warmup-a.md"
  printf '# Model warm-up B\n\nA second note gives the reranker two passages to rank.\n' \
    > "${tmp}/corpus/warmup-b.md"
  if ! output="$(_devbot_md_search_build "${tmp}/corpus" "${tmp}/warmup.db" 2>&1)"; then
    rm -rf "${tmp}" 2>/dev/null || true
    _warn "md-search embedding model could not be prepared: ${output:-unknown error}"
    return 1
  fi
  if ! output="$(
    cd "${tmp}" &&
      md-search search "model warm-up" --rerank -q -o json \
        --db-path "${tmp}/warmup.db" 2>&1
  )"; then
    rm -rf "${tmp}" 2>/dev/null || true
    _warn "md-search reranker model could not be prepared: ${output:-unknown error}"
    return 1
  fi
  count="$(printf '%s' "${output}" | sed -n 's/.*"count"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' | head -1)"
  count="${count:-0}"
  rm -rf "${tmp}" 2>/dev/null || true
  if [[ "${count}" -lt 2 ]]; then
    _warn "md-search reranker warm-up returned ${count} results (expected at least 2)"
    return 1
  fi
  return 0
}

# _devbot_memory_collection_field <project_dir> <key> <field>
#   Prints one field of a resolved memory collection (empty when the resolver
#   or the key is absent). The shared resolver is the single source of truth
#   for collection paths, physical names and index locations.
_devbot_memory_collection_field() {
  local project_dir="${1:?Usage: _devbot_memory_collection_field <project_dir> <key> <field>}"
  local key="${2:?}" field="${3:?}"
  local resolver="${DEV_BOT_ROOT}/src/_shared/memory_collections.py"
  [[ -f "${resolver}" ]] || return 0
  python3 "${resolver}" --project-root "${project_dir}" | python3 -c '
import json
import sys

key, field = sys.argv[1], sys.argv[2]
for collection in json.load(sys.stdin)["collections"]:
    if collection["key"] == key:
        print(collection[field])
        break
' "${key}" "${field}"
}

# _devbot_custom_collection_name <path>
#   The qmd name a custom collection gets for a resolved root (mirrors
#   memory_collections._physical: dev-bot-custom-<sha256(path)[:12]>).
_devbot_custom_collection_name() {
  python3 - "$1" <<'PY'
import hashlib
import sys

print("dev-bot-custom-" + hashlib.sha256(sys.argv[1].encode()).hexdigest()[:12])
PY
}

# _devbot_release_custom_at_path <path>
#   Remove a custom registration rooted at <path>, echoing its name (empty when
#   none). Used when a built-in collection takes over that root.
_devbot_release_custom_at_path() {
  local path="$1" name current
  command -v qmd >/dev/null 2>&1 || return 0
  name="$(_devbot_custom_collection_name "${path}")"
  qmd collection show "${name}" >/dev/null 2>&1 || return 0
  current="$(qmd collection show "${name}" 2>/dev/null | awk '/^[[:space:]]*Path:/{sub(/^[[:space:]]*Path:[[:space:]]*/, ""); print; exit}')"
  [[ "${current}" == "${path}" ]] || return 0
  qmd collection remove "${name}" >/dev/null 2>&1 || return 0
  printf '%s' "${name}"
}

_devbot_restore_custom_at_path() {
  local name="$1" path="$2"
  [[ -n "${name}" ]] || return 0
  command -v qmd >/dev/null 2>&1 || return 0
  qmd collection add "${path}" --name "${name}" >/dev/null 2>&1 || true
}

# _devbot_ensure_global_default <key> <value>
#   Adds `<key>: "<value>"` (a string) to $(_devbot_global_config)
#   ONLY when the key is absent — an existing value is never overwritten (an
#   install that deliberately chose the new default keeps it). Thin string
#   wrapper over _devbot_ensure_global_value. Used by `devbot update` to pin
#   the legacy engines on existing installs that predate the provider keys.
#   Silent (callers add their own messaging). Returns 0 on success or no-op,
#   1 when the config file is missing.

_devbot_ensure_global_default() {
  local key="${1:?Usage: _devbot_ensure_global_default <key> <value>}"
  local value="${2:?Usage: _devbot_ensure_global_default <key> <value>}"
  _devbot_ensure_global_value "${key}" "\"${value}\""
}

# _devbot_install_version
#   Prints the release tag this install sits exactly on, or nothing when HEAD is
#   not at a tag (a main checkout) — `devbot update` records the version then.
#   Lets a tag install carry a version immediately instead of an empty string.
_devbot_install_version() {
  command -v git >/dev/null 2>&1 || return 0
  [[ -n "${DEV_BOT_ROOT:-}" && -d "${DEV_BOT_ROOT}" ]] || return 0
  git -C "${DEV_BOT_ROOT}" describe --tags --exact-match 2>/dev/null || true
}

# _devbot_set_global_value <key> <raw-json>
#   Sets `<key>` in $(_devbot_global_config) to the raw JSON literal
#   <raw-json> (callers pass JSON — `true`, `"1.4.0"`), replacing an existing
#   value or inserting the key as the first property. Comment-preserving.
#   Returns 0 on success, 1 when the config file is missing.
#
# _devbot_ensure_global_value <key> <raw-json>
#   Adds `<key>: <raw-json>` only when the key is absent (an existing value is
#   never overwritten). Returns 0 on success or no-op, 1 when the config is
#   missing.

_devbot_set_global_value() {
  local key="${1:?Usage: _devbot_set_global_value <key> <raw-json>}"
  local raw="${2:?Usage: _devbot_set_global_value <key> <raw-json>}"
  local config
  config="$(_devbot_global_config)"
  [[ -f "${config}" ]] || return 1

  # read_jsonc lives beside this file — pass its dir so the validator imports
  # the same comment-aware parser the rest of the toolkit uses.
  local reader_dir
  reader_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

  python3 - "${config}" "${key}" "${raw}" "${reader_dir}" <<'PY' 2>/dev/null || return 1
import re
import os
import sys

path, key, raw, reader_dir = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
sys.path.insert(0, reader_dir)
from read_jsonc import load_jsonc

original = open(path).read()
text = original
pattern = re.compile(r'("' + re.escape(key) + r'"\s*:\s*)(?:"[^"]*"|[^,}\s]+)')
if pattern.search(text):
    text = pattern.sub(lambda m: m.group(1) + raw, text, count=1)
else:
    # Insert as the first property. Skip leading comments/whitespace to find
    # the real object brace — a leading `// {` comment must not be mistaken
    # for the object start.
    i = 0
    while True:
        m = re.match(r"\s*", text[i:])
        i += m.end()
        if text.startswith("//", i):
            j = text.find("\n", i)
            if j == -1:
                raise SystemExit(1)
            i = j
        elif text.startswith("/*", i):
            j = text.find("*/", i)
            if j == -1:
                raise SystemExit(1)
            i = j + 2
        else:
            break
    brace = text.index("{", i) + 1
    rest = text[brace:]
    sep = "" if rest.lstrip().startswith("}") else ","
    text = text[:brace] + '\n  "%s": %s%s' % (key, raw, sep) + rest

# Write to a temp and rename: a concurrent reader (the datasources renderer
# reads this file) must never observe a truncated .devbot.global.jsonc — a
# valid prefix missing the key it wants is indistinguishable from "not set".
tmp = "%s.%s.tmp" % (path, os.getpid())
with open(tmp, "w") as handle:
    handle.write(text)
try:
    load_jsonc(tmp)
except Exception:
    os.unlink(tmp)  # never leave the config unparseable
    raise SystemExit(1)
os.replace(tmp, path)
PY
}

_devbot_ensure_global_value() {
  local key="${1:?Usage: _devbot_ensure_global_value <key> <raw-json>}"
  local raw="${2:?Usage: _devbot_ensure_global_value <key> <raw-json>}"
  local config
  config="$(_devbot_global_config)"
  [[ -f "${config}" ]] || return 1
  if grep -q "\"${key}\"[[:space:]]*:" "${config}" 2>/dev/null; then
    return 0
  fi
  _devbot_set_global_value "${key}" "${raw}"
}

# ── List membership without a subprocess ─────────────────────────────────────
#
# _devbot_list_has <needle> <newline-separated list>
#   Exit 0 when <needle> is exactly one of the list's lines. The module loops
#   below test the disabled set once per module; `echo | grep -Fxq` forked a
#   process per iteration and dominated `devbot init`'s runtime.
#   Names are module and file identifiers (`[a-z0-9._-]`), so the pattern
#   expansion in the comparison cannot meet a glob character.
_devbot_list_has() {
  local needle="${1:-}"
  local list="${2:-}"
  [[ -n "${needle}" && -n "${list}" ]] || return 1
  case $'\n'"${list}"$'\n' in
    *$'\n'"${needle}"$'\n'*) return 0 ;;
  esac
  return 1
}

# ── Disabled modules (config-driven) ─────────────────────────────────────────────
#
# _devbot_get_disabled_modules [project_dir]
#   Returns a JSON array of disabled module names for one project. The effective
#   state is computed from the "modules" maps (module -> bool): the per-project
#   value overrides the global value; a module absent from both is enabled.
#   The two codebase engine modules (opencodebase-index / codebase-memory) are
#   mutually exclusive: whichever is NOT selected by codebase_index_provider
#   is appended to the disabled set, so exactly one engine is ever wired.
#   The memory-search engine modules (qmd / mdctx / md-search) are mutually
#   exclusive the same way via memory_search_provider — both pairs are
#   independent and every non-selected memory engine is appended.
#   Harnesses are selected, never module-toggled: the root `harness` key alone
#   decides which one is enabled. Every other harness directory is appended to
#   the disabled set, and a harness name in the modules maps is ignored.
#   With no project_dir the modules maps come from the global config, while the
#   harness still resolves against the current directory (its own default).
#   Handles missing fields gracefully (returns "[]").
#
# _devbot_get_shared_disabled_modules [project_dir]
#   The same answer for the SHARED container stack. Containers are install-level
#   - one compose project serves every harness and every project - so a module
#   stays disabled only when EVERY registered project disables it. Selecting
#   from the invoking project alone left the stack missing a module another
#   project had enabled, which a session in that project then could not reach.

_devbot_get_disabled_modules() {
  _devbot_module_gate "$@"
}

_devbot_get_shared_disabled_modules() {
  _devbot_module_gate --union "$@"
}

# _devbot_module_gate [--union] [project_dir]
#   One interpreter answers the whole question: every input is a key in the two
#   config documents (plus the memory-search override), and resolving them one
#   spawn at a time cost ~0.6s per call - paid by every module init, and more
#   than once by `devbot init`.
_devbot_module_gate() {
  local -a union_arg=()
  if [[ "${1:-}" == "--union" ]]; then
    union_arg=(--union)
    shift
  fi
  local project_dir="${1:-}"
  # The gate always lives beside this file - not under DEV_BOT_ROOT, which
  # may be overridden to a sandbox root in tests.
  local shared_dir
  shared_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  local -a project_arg=()
  [[ -n "${project_dir}" ]] && project_arg=(--project "${project_dir}")

  python3 "${shared_dir}/module_gate.py" \
    --shared "${shared_dir}" \
    --config "$(_devbot_global_config)" \
    --mem-provider "${DEVBOT_MEMORY_SEARCH_PROVIDER:-}" \
    ${union_arg[@]+"${union_arg[@]}"} \
    ${project_arg[@]+"${project_arg[@]}"} 2>/dev/null || echo "[]"
}

# _devbot_disabled_module_names [--shared] [project_dir]
#   The disabled set as one name per line — the form the module loops compare
#   against. Resolving the split here, in the same process, is what keeps a
#   caller from paying a second interpreter launch for the same answer.
#   --shared answers for the SHARED stack: the union over every registered
#   project, the rule the compose selection uses (see
#   _devbot_get_shared_disabled_modules).
_devbot_disabled_module_names() {
  local getter=_devbot_get_disabled_modules
  if [[ "${1:-}" == "--shared" ]]; then
    getter=_devbot_get_shared_disabled_modules
    shift
  fi
  # python3, not jq: jq is not a prerequisite (bin/install.sh checks python3),
  # and a missing parser would answer "nothing disabled" — enabling a module the
  # machine explicitly turned off.
  "${getter}" "${1:-}" \
    | python3 -c 'import json,sys; print("\n".join(json.load(sys.stdin)))' 2>/dev/null || true
}

# _devbot_module_enabled <name> [project_dir]
#   True when the module is enabled: a name neither map disables is enabled, and
#   a name the config does not mention takes the SHIPPED default from the dist —
#   which is what keeps a module a release adds disabled from being provisioned
#   before the reconciler writes that value. A project dir opts into the project
#   map; the tool modules pass none, since install/update provision the machine.
#   Fail-open on an unreadable config, so a module is never silently skipped
#   because its answer could not be computed.
_devbot_module_enabled() {
  local name="${1:?module name required}" project_dir="${2:-}" value=""
  if _devbot_disabled_module_names "${project_dir}" | grep -Fxq "${name}"; then
    return 1
  fi

  # The machine's own config, then the shipped dist: a name the config mentions
  # at all is that machine's choice, and only a name it never mentions takes the
  # release default — which is what keeps a module a release adds disabled from
  # being provisioned before the reconciler writes that value.
  value="$(_devbot_module_flag "${name}" "${project_dir}")"
  if [[ -z "${value}" ]]; then
    value="$(_devbot_module_flag "${name}" "" "${DEV_BOT_ROOT}/.devbot.global.dist.jsonc")"
  fi
  [[ "${value}" != "false" ]]
}

# _devbot_module_flag <name> [project_dir] [config_file]
#   Print `true`/`false` for the module's enablement, or nothing when the config
#   does not name it. Without a config_file the effective pair is read: the
#   project's map when a project dir is given, else the global one.
_devbot_module_flag() {
  local name="${1:?module name required}" project_dir="${2:-}" explicit="${3:-}" value=""
  local shared_dir reader
  # The readers live beside this file, never under DEV_BOT_ROOT — tests and a
  # downgrade's captured tools override that to a sandbox root.
  shared_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  reader="${shared_dir}/read_jsonc.py"

  if [[ -n "${explicit}" ]]; then
    [[ -f "${reader}" ]] || return 0
    value="$(python3 "${reader}" "${explicit}" modules "${name}" 2>/dev/null || true)"
  else
    [[ -f "${shared_dir}/resolve_project.py" ]] || return 0
    value="$(python3 - "${shared_dir}" "${name}" "${project_dir}" \
      "$(_devbot_global_config)" 2>/dev/null <<'PY' || true
import sys

shared, name, project_dir, config_path = sys.argv[1:5]
sys.path.insert(0, shared)
import resolve_project

modules = resolve_project.resolve_setting(config_path, project_dir, "modules", {})
value = modules.get(name) if isinstance(modules, dict) else None
if isinstance(value, bool):
    print("true" if value else "false")
PY
)"
  fi

  case "${value}" in
    true | false) printf '%s' "${value}" ;;
  esac
}

# ── Dynamic MCP manifest ownership ────────────────────────────────────────────
#
# _devbot_manifest_owner_disabled <manifest-basename> <disabled-names>
#
# A module init may emit a runtime MCP manifest its harness applies:
# .opencode/<name>.mcp.json (opencode) or .claude/<name>.mcp.json (claudecode),
# per ADR harness-agnostic-module-init. A module owning several servers prefixes
# them with its name: <name>-<detail>.mcp.json (datasources).
#
# Echo nothing; exit 0 when a module in <disabled-names> (newline-separated)
# owns the manifest, 1 when none does or the basename is not a *.mcp.json
# manifest. Ownership is exact-or-hyphen-prefixed: "<name>.mcp.json" and
# "<name>-<detail>.mcp.json" belong to <name>; a bare prefix without the
# hyphen ("toolsx" vs "tools") is not a match.
_devbot_manifest_owner_disabled() {
  local base="$1"
  local disabled_names="$2"
  local stem="${base%.mcp.json}"
  [[ "${stem}" != "${base}" ]] || return 1

  local name
  while IFS= read -r name; do
    [[ -n "${name}" ]] || continue
    if [[ "${stem}" == "${name}" || "${stem}" == "${name}-"* ]]; then
      return 0
    fi
  done <<< "${disabled_names}"

  return 1
}

# ── External modules (config-driven) ─────────────────────────────────────────────
#
# _devbot_get_external_modules
#   Prints the names of configured external modules (keys of `external_modules`
#   in .devbot.global.jsonc), one per line. The config is the single source of
#   truth for which external modules exist — never the vendor/ or
#   storage/external-agentic-modules/ filesystem directories.

_devbot_get_external_modules() {
  local global_config
  global_config="$(_devbot_global_config)"
  [[ -f "${global_config}" ]] || return 0
  python3 -c "
import json, sys
sys.path.insert(0, '${DEV_BOT_ROOT}/src/_shared')
from read_jsonc import load_jsonc
try:
    data = load_jsonc('${global_config}')
    modules = data.get('external_modules')
    if isinstance(modules, dict):
        for name in modules:
            print(name)
except Exception:
    pass
" 2>/dev/null || true
}

# _devbot_disabled_external_names <project_dir>
#   Prints the config-registered external module names whose every declaring
#   internal module is disabled for <project_dir>. The global config, vendor/
#   clone and storage mirror keep these names regardless of enablement, but
#   per-project wiring (running an external's init.sh, linking its memory) must
#   skip them — enablement is per-project. A name declared by no module (CLI
#   `devbot module add`) is never printed: it has no umbrella to be disabled by.

_devbot_disabled_external_names() {
  local project_dir="${1:-}"
  local disabled_json
  disabled_json="$(_devbot_get_disabled_modules "${project_dir}")"

  DISABLED_JSON="${disabled_json}" DEV_BOT_ROOT="${DEV_BOT_ROOT}" python3 -c '
import glob, json, os
disabled = set(json.loads(os.environ["DISABLED_JSON"]))
root = os.environ["DEV_BOT_ROOT"]
declarers = {}
for f in glob.glob(root + "/src/agentic/*/external-modules.json") + glob.glob(root + "/src/tools/*/external-modules.json"):
    mod = f.rsplit("/", 2)[-2]
    try:
        names = json.load(open(f))
    except Exception:
        continue
    for name in names:
        declarers.setdefault(name, set()).add(mod)
for name in sorted(declarers):
    if declarers[name] <= disabled:
        print(name)
' 2>/dev/null || true
}

# _devbot_rebuild_external_module_config
#   Merges every module's `external-modules.json` declarations into the
#   `external_modules` section of .devbot.global.jsonc, then normalizes the file
#   with prettier. Add-only (merge_modules_jsonc.py skips existing keys), so it
#   is idempotent.
#   Scans src/agentic/* and src/tools/* and deliberately does NOT consult the
#   `modules` enablement map: the config store and the vendor/ clones are global,
#   shared by every registered project, so a module disabled in one project must
#   not deny its external modules to the others.

_devbot_rebuild_external_module_config() {
  local config_file
  config_file="$(_devbot_global_config)"
  local merge_script="${DEV_BOT_ROOT}/src/_shared/merge_modules_jsonc.py"

  local found_count=0
  local added_count=0
  local module_dir
  for module_dir in "${DEV_BOT_ROOT}/src/agentic/"*/ "${DEV_BOT_ROOT}/src/tools/"*/; do
    local ext_file="${module_dir}/external-modules.json"
    [[ -f "${ext_file}" ]] || continue

    local module_name result
    module_name="$(basename "${module_dir}")"
    found_count=$((found_count + 1))

    result=$(python3 "${merge_script}" "${config_file}" "${ext_file}" 2>&1) || true
    if echo "${result}" | grep -q "^INSERTED"; then
      _log "${module_name}: ${result}"
      added_count=$((added_count + 1))
    else
      _skip "${module_name}: ${result}"
    fi
  done

  if [[ ${found_count} -eq 0 ]]; then
    _skip "no external-modules.json declarations found in src/agentic or src/tools"
  else
    _ok "${found_count} module(s) with external module declarations processed (${added_count} with new entries added)"
  fi

  local format_json_tool="${DEV_BOT_ROOT}/src/agentic/format-json/tools/format-json.mcp.sh"
  if [[ -f "${format_json_tool}" ]]; then
    bash "${format_json_tool}" --force "${config_file}" 2>/dev/null || true
  fi
}

# ── opencode.jsonc plugin upsert ─────────────────────────────────────────────────
#
# ── TUI plugin farm ───────────────────────────────────────────────────────────
# A dev-bot TUI plugin is a directory under src/harnesses/opencode/<name>/ that
# opencode loads from the project's tui.json. Both halves have to exist — the
# symlink in .opencode/tui-plugins/ and the entry naming it — and more than one
# script converges them, so where they live is stated here once instead of in
# every caller.
#
# Returns 1 when the source directory is missing: the caller decides whether
# that is fatal (init warns and continues to the next plugin).
#
# Usage: _ensure_tui_plugin <project_dir> <plugin_name>
_ensure_tui_plugin() {
  local project_dir="$1"
  local name="$2"
  local root="${DEV_BOT_ROOT:?DEV_BOT_ROOT must be set}"
  local src="${root}/src/harnesses/opencode/${name}"
  local link="${project_dir}/.opencode/tui-plugins/${name}"
  local config="${project_dir}/.opencode/tui.json"
  local entry="./tui-plugins/${name}/index.ts"
  local reader="${root}/src/_shared/read_jsonc.py"

  if [[ ! -d "${src}" ]]; then
    # Louder than a plain "missing": the dists list these unconditionally, so
    # skipping the link leaves tui.json pointing at a plugin that is not there.
    _warn "tui-plugins/${name}: source missing at ${src} — tui.json will reference a plugin that does not exist"
    return 1
  fi

  if [[ -L "${link}" ]]; then
    if [[ "$(readlink "${link}")" != "${src}" ]]; then
      rm -f "${link}"
      ln -sfn "${src}" "${link}" || return 1
      _ok "tui-plugins/${name} relinked"
    fi
  elif [[ -e "${link}" ]]; then
    # A real directory the user owns. Naming it in tui.json would load whatever
    # it holds in place of this plugin, so the config is left alone too.
    _warn "tui-plugins/${name} exists but is not a symlink — leaving it alone"
    return 0
  else
    mkdir -p "$(dirname "${link}")" || return 1
    ln -sfn "${src}" "${link}" || return 1
  fi

  # No generated config yet: the link stands, but there is no array to name it
  # in. init.sh writes tui.json before linking, so this only covers a caller
  # that converged a link early.
  [[ -f "${config}" ]] || return 0

  if python3 "${reader}" "${config}" plugin 2>/dev/null | grep -qF "\"${entry}\""; then
    return 0
  fi
  _upsert_opencode_plugin "${config}" "${entry}" &&
    _ok "tui.json: added '${entry}' (required by dev-bot)"
}

# Usage:  _upsert_opencode_plugin <opencode_jsonc_path> <plugin_entry>
# Behaviour:
#   - Adds <plugin_entry> (without quotes) to the "plugin" array
#   - If no "plugin" array exists, creates it before the closing "}"
#   - Idempotent: no-op if <plugin_entry> already in the array
#   - Handles empty and non-empty plugin arrays
#   - Preserves JSONC formatting and comments
#   - Silent: only manipulates the file, no output
#   - Returns 0 on success (or no-op), 1 on missing file

_upsert_opencode_plugin() {
  local jsonc_file="$1"
  local plugin_entry="$2"
  local tmp

  [[ -f "$jsonc_file" ]] || return 1

  tmp="$(mktemp "${TMPDIR:-/tmp}/devbot.XXXXXX")" || return 1

  # Single awk pass — three modes, idempotent (no-op when the entry is
  # already inside the "plugin" array):
  #
  # Both matchers tolerate JSON whitespace around the colon ("plugin" : [),
  # because a second plugin key would silently replace the user's array.
  #
  # Mode A (single-line array: "plugin": [...] on one line):
  #   Appends the entry inline, or no-ops if already present. This is the
  #   critical case — the dist ships "plugin": [], and the old two-mode awk
  #   treated every line after the "[" as array body, corrupting the file.
  #
  # Mode B (multi-line array: "plugin": [ ... ] across lines):
  #   Buffers the array body, inserts the entry before the closing bracket.
  #
  # Mode C (no "plugin" key): inserts a new block before the closing brace.
  awk -v entry="$plugin_entry" '
    BEGIN { found = 0; n = 0; buf_len = 0; already = 0 }
    /"plugin"[[:space:]]*:[[:space:]]*\[[^]]*\]/ {
      found = 1
      for (i = 1; i <= n; i++) print lines[i]
      n = 0
      if (index($0, "\"" entry "\"")) { print; next }
      if ($0 ~ /\[[[:space:]]*\]/) sub(/\[[[:space:]]*\]/, "[\"" entry "\"]")
      else sub(/\]/, ", \"" entry "\"]")
      print; next
    }
    /"plugin"[[:space:]]*:[[:space:]]*\[/ {
      found = 1
      for (i = 1; i <= n; i++) print lines[i]
      n = 0
      in_block = 1
      print; next
    }
    in_block && /\]/ {
      if (!already) {
        if (buf_len > 0) {
          gsub(/,[[:space:]]*$/, "", buf[buf_len])
          buf[buf_len] = buf[buf_len] ","
        }
        for (i = 1; i <= buf_len; i++) print buf[i]
        print "    \"" entry "\""
      } else {
        for (i = 1; i <= buf_len; i++) print buf[i]
      }
      in_block = 0; buf_len = 0; print; next
    }
    in_block {
      if (index($0, "\"" entry "\"")) already = 1
      buf[++buf_len] = $0; next
    }
    { lines[++n] = $0 }
    END {
      if (found) {
        for (i = 1; i <= n; i++) print lines[i]
      } else {
        for (i = 1; i < n; i++) {
          if (i == n - 1 && n > 2) gsub(/[[:space:]]*$/, ",", lines[i])
          print lines[i]
        }
        print "  \"plugin\": ["
        print "    \"" entry "\""
        print "  ]"
        print lines[n]
      }
    }
  ' "$jsonc_file" > "$tmp" && mv "$tmp" "$jsonc_file"
}

# ── Module prerequisite reporting ────────────────────────────────────────────────
#
# A module's pre.sh classifies each prerequisite by who can provide it:
#
#   - The module's own install.sh/update.sh provisions it (aws: unzip, uv, the
#     MCP proxy, the aws CLI). Missing before the first install is expected, so
#     it is a NOTICE that install/update will install it — never a failure.
#   - Only the user's machine can provide it (curl/wget, docker, npx, a language
#     runtime). Missing is fatal: the module cannot run and init/update cannot
#     fix it, so _prereq_manual stops the script with an ERROR.
#
# Optional tools (a verification step that degrades) stay _info, not an error.

_prereq_module_installed() {
  local tool="$1" label="$2"
  if command -v "${tool}" &>/dev/null; then
    _ok "${label}"
  else
    _notice "${tool} not found — 'devbot install'/'devbot update' will install it"
  fi
}

_prereq_manual() {
  local tool="$1" label="$2"
  if command -v "${tool}" &>/dev/null; then
    _ok "${label}"
  else
    _error "${tool} is required but not installed — install it manually, then re-run"
    return 1
  fi
}

# ── Module prerequisites ─────────────────────────────────────────────────────────
#
# _run_module_prereqs
#   Loops through every agentic module and runs its pre.sh (if present).
#   Prereq checks are machine-wide, so disabled modules are NOT skipped:
#   install/update provision every module regardless of the `modules` map.
#   Relies on DEV_BOT_ROOT being set (by caller or by default above).
#   Exports MODULE_PREREQ_PASSED, MODULE_PREREQ_FAILED, MODULE_PREREQ_SKIPPED.
#
# Usage:
#   _run_module_prereqs

_run_module_prereqs() {
  _header_2 "Module Prerequisites"

  local passed=0
  local skipped=0
  local failed=0

  local -a base_dirs=("${DEV_BOT_ROOT}/src/agentic")
  [[ -d "${DEV_BOT_ROOT}/storage/external-agentic-modules" ]] && base_dirs+=("${DEV_BOT_ROOT}/storage/external-agentic-modules")

  for base_dir in "${base_dirs[@]}"; do
    for module_dir in "${base_dir}/"*/; do
      local module_name
      module_name="$(basename "${module_dir}")"

      local pre_script="${module_dir}/pre.sh"

      if [[ ! -f "${pre_script}" ]]; then
        skipped=$((skipped + 1))
        continue
      fi

      if bash "${pre_script}"; then
        _ok "${module_name} prerequisites met."
        passed=$((passed + 1))
      else
        _warn "${module_name} prerequisites check failed."
        failed=$((failed + 1))
      fi
    done
  done

  if [[ ${passed} -eq 0 && ${failed} -eq 0 ]]; then
    _ok "No module pre.sh scripts found."
  fi

  export MODULE_PREREQ_PASSED="${passed}" MODULE_PREREQ_FAILED="${failed}" MODULE_PREREQ_SKIPPED="${skipped}"
}

# ── Configuration that outlives its module ─────────────────────────────────────
#
# A disabled module's init never runs, so configuration only that module reads
# fails silently. Warn when such configuration is present and points nowhere.
#
# _warn_disabled_module_config <module_name>
#   Emits a warning for a known module whose global configuration is non-empty
#   while the module is disabled. Silent for every other module and for empty
#   configuration.

_warn_disabled_module_config() {
  local module="$1" config reader value key hint
  case "${module}" in
    aws)
      key="aws_connections"
      hint="enable modules.aws for this project or no aws-* server is wired"
      ;;
    kafka)
      key="kafka_connections"
      hint="enable modules.kafka for this project or no kafka-* server is wired"
      ;;
    *) return 0 ;;
  esac
  config="$(_devbot_global_config)"
  reader="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/read_jsonc.py"
  [[ -f "${config}" ]] || return 0
  value=$(python3 "${reader}" "${config}" "${key}" 2>/dev/null || true)
  case "${value}" in
    "" | "{}" | "None" | "null") return 0 ;;
  esac
  _warn "${module} — module disabled but .devbot.global.jsonc declares ${key}; ${hint}"
}

# ── Generic module script runner ─────────────────────────────────────────────────
#
# _run_module_script [--all] <base_dir> <script_name> <label> <ok_label> [extra_args...]
#   Iterates all module directories under base_dir and runs script_name in each
#   directory that has it. Extra args after ok_label are passed to each script.
#   Disabled modules are skipped unless --all is given; machine-wide runners
#   (install/update/uninstall) pass --all because their assets are machine-wide
#   — same rationale as _run_service_scripts --all for down.sh.
#
#   Exports: MODULE_SCRIPT_COUNT, MODULE_SCRIPT_FAILED, MODULE_SCRIPT_SKIPPED

_run_module_script() {
  local include_disabled=0
  if [[ "${1:-}" == "--all" ]]; then
    include_disabled=1
    shift
  fi

  local base_dir="$1"
  local script_name="$2"
  local label="$3"
  local ok_label="$4"
  shift 4  # remaining args passed to each script

  # ── Resolve disabled modules (global + per-project union) ──
  # "$1" is the first extra arg — the project dir for _init_modules, the only
  # caller that gates per-project.
  local disabled_raw="" disabled_modules=""
  if [[ ${include_disabled} -eq 0 ]]; then
    disabled_raw=$(_devbot_get_disabled_modules "${1:-}")
    disabled_modules=$(echo "${disabled_raw}" | jq -r '.[]' 2>/dev/null || true)
  fi

  local count=0
  local failed=0
  local skipped=0

  for module_dir in "${base_dir}/"*/; do
    local module_name
    module_name="$(basename "${module_dir}")"

    if [[ ${include_disabled} -eq 0 ]] && echo "${disabled_modules}" | grep -Fxq "${module_name}" 2>/dev/null; then
      _skip "${module_name}: disabled per config — skipping"
      _warn_disabled_module_config "${module_name}"
      skipped=$((skipped + 1))
      continue
    fi

    local script="${module_dir}/${script_name}"

    if [[ ! -f "${script}" ]]; then
      skipped=$((skipped + 1))
      continue
    fi

    echo
    _header_3 "${label} ${module_name}..."
    local start=${SECONDS}
    if bash "${script}" "$@"; then
      _ok "${module_name} ${ok_label} ($(_fmt_duration $(( SECONDS - start ))))"
      count=$((count + 1))
    else
      _warn "${module_name} $(printf '%s' "${label}" | tr '[:upper:]' '[:lower:]') failed."
      failed=$((failed + 1))
    fi
    echo
  done

  if [[ ${count} -eq 0 && ${failed} -eq 0 ]]; then
    _ok "No ${script_name} scripts found in ${base_dir}"
  fi

  export MODULE_SCRIPT_COUNT="${count}"
  export MODULE_SCRIPT_FAILED="${failed}"
  export MODULE_SCRIPT_SKIPPED="${skipped}"
}

# ── Per-action wrappers ──────────────────────────────────────────────────────────

# install/update/uninstall are machine-wide: they provision every module's
# assets regardless of per-project enablement, so they pass --all. Only
# _init_modules gates on the merged `modules` map (per-project wiring).
_install_modules()   { _run_module_script --all "$1" "install.sh"  "Installing"   "installed"; }
_update_modules()    { _run_module_script --all "$1" "update.sh"   "Updating"     "updated"; }
_init_modules()      { local d="$1"; shift; _run_module_script "$d" "init.sh" "Initializing" "initialized" "$@"; }
_uninstall_modules() { _run_module_script --all "$1" "uninstall.sh" "Uninstalling" "uninstalled"; }

# Collect scripts matching a name from modules in one or more base directories.
# Outputs one path per line. Useful for discovery before execution.
_collect_module_scripts() {
  local script_name="$1"
  shift  # remaining are base directories
  for base_dir in "$@"; do
    for module_dir in "${base_dir}/"*/; do
      local script="${module_dir}/${script_name}"
      if [[ -f "${script}" && -x "${script}" ]]; then
        echo "${script}"
      fi
    done
  done
}

# ── MCP env-var presence check ──────────────────────────────────────────────────
#
# _devbot_missing_mcp_env_vars <project_dir>
#   Prints one line per {env:VAR} reference found in an enabled module's
#   canonical mcp.json whose variable is unset or empty in the current shell
#   env. Line format: <module>|<server>|<env_key>|<VAR> (pipe-separated).
#   Skips disabled modules and plugin-provided modules (plugin.opencode.json)
#   — the same skip set as init's _register_module_mcp. The extractor is
#   resolved from this file's directory (not DEV_BOT_ROOT, which may be
#   overridden to a sandbox root in tests).
#
# _devbot_present_missing_env_vars <refs> <mode>
#   refs: newline-separated <module>|<server>|<env_key>|<VAR> lines (as
#   produced by _devbot_missing_mcp_env_vars). mode:
#     report — print the notice, no prompt
#     ack    — print the notice, ask the user to press any key, continue
#     gate   — print the notice, ask y/N "launch the harness anyway"; N → 1
#   DEV_BOT_DEFER_ENV_DIALOG=1 (init --all defers the dialog to the end of
#   the run), SKIP_CONFIRM=1 and non-TTY stdin all collapse ack/gate to
#   report — never block a non-interactive run.
#
# _devbot_check_mcp_env_vars <project_dir> <mode>
#   Wrapper: collect the missing refs, then present them in the given mode.

_devbot_missing_mcp_env_vars() {
  local project_dir="${1:-$(pwd)}"
  local shared_dir
  shared_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  local refs_script="${shared_dir}/mcp_env_refs.py"
  [[ -f "${refs_script}" ]] || return 0

  local disabled_raw disabled_modules
  disabled_raw="$(_devbot_get_disabled_modules "${project_dir}")"
  disabled_modules="$(echo "${disabled_raw}" | jq -r '.[]' 2>/dev/null || true)"

  # The selected harness decides which config carries the per-server switch: a
  # project may still hold the config of a harness it switched away from.
  local harness
  harness="$(_devbot_get_harness "${project_dir}" 2>/dev/null || true)"

  local base_dir
  for base_dir in "${DEV_BOT_ROOT}/src/tools" "${DEV_BOT_ROOT}/src/agentic" "${DEV_BOT_ROOT}/src/harnesses"; do
    [[ -d "${base_dir}" ]] || continue
    local mod_dir
    for mod_dir in "${base_dir}/"*/; do
      local mod_name mod_mcp
      mod_name="$(basename "${mod_dir}")"
      mod_mcp="${mod_dir}mcp.json"
      [[ -f "${mod_mcp}" ]] || continue

      if echo "${disabled_modules}" | grep -Fxq "${mod_name}" 2>/dev/null; then
        continue
      fi
      # Plugin-provided servers are NOT MCP-registered (opencode loads them
      # from plugin.opencode.json) — their env refs are not init's business.
      if [[ -f "${mod_dir}plugin.opencode.json" ]]; then
        continue
      fi

      local server env_key var
      while IFS=$'\t' read -r server env_key var; do
        [[ -n "${server}" ]] || continue
        if [[ -z "${!var:-}" ]]; then
          echo "${mod_name}|${server}|${env_key}|${var}"
        fi
      # --project: the project's own harness config owns the per-server switch,
      # so a server the user turned on still requires its token, and one that
      # stays off does not ask for one.
      done < <(python3 "${refs_script}" "${mod_mcp}" --project "${project_dir}" \
        --harness "${harness}" 2>/dev/null)
    done
  done

  # Runtime manifests written by module inits (.opencode/<name>.mcp.json) have
  # no canonical mcp.json to be scanned above — e.g. jetbrains. Their {env:VAR}
  # refs (in headers) must be gated too, labelled by manifest name and honouring
  # the same disabled-module skip.
  local dyn dyn_name
  for dyn in "${project_dir}/.opencode/"*.mcp.json; do
    [[ -f "${dyn}" ]] || continue
    dyn_name="$(basename "${dyn}" .mcp.json)"
    if echo "${disabled_modules}" | grep -Fxq "${dyn_name}" 2>/dev/null; then
      continue
    fi

    local server env_key var
    while IFS=$'\t' read -r server env_key var; do
      [[ -n "${server}" ]] || continue
      if [[ -z "${!var:-}" ]]; then
        echo "${dyn_name}|${server}|${env_key}|${var}"
      fi
    done < <(python3 "${refs_script}" "${dyn}" 2>/dev/null)
  done
}

_devbot_present_missing_env_vars() {
  local refs="$1"
  local mode="${2:-report}"
  [[ -n "${refs}" ]] || return 0

  # init --all defers the dialog to the end of the run: each per-project
  # init emits only a COMPACT notice (the end-of-run dialog dedupes and shows
  # the full detail). SKIP_CONFIRM and a non-TTY stdin mean nobody is there
  # to answer — emit the full notice but never prompt.
  if [[ "${DEV_BOT_DEFER_ENV_DIALOG:-0}" == "1" ]]; then
    local compact_vars=""
    local line
    while IFS= read -r line; do
      [[ -n "${line}" ]] || continue
      local var="${line##*|}"
      if ! echo "${compact_vars}" | grep -Fxq "${var}" 2>/dev/null; then
        compact_vars+="${var} "
      fi
    done <<<"${refs}"
    _warn "MCP configs reference unset env var(s): ${compact_vars}— full notice at end of init"
    return 0
  fi

  local effective_mode="${mode}"
  if [[ "${SKIP_CONFIRM:-0}" == "1" || ! -t 0 ]]; then
    effective_mode="report"
  fi

  _warn "MCP configs reference environment variables that are not set:"
  local line
  while IFS= read -r line; do
    [[ -n "${line}" ]] || continue
    local module="${line%%|*}"
    local rest="${line#*|}"
    local server="${rest%%|*}"
    rest="${rest#*|}"
    local env_key="${rest%%|*}"
    local var="${rest#*|}"
    _log "  ${var} (${module} MCP '${server}', env key '${env_key}')"
  done <<<"${refs}"

  # One export suggestion per unique variable (the refs may repeat a var).
  _warn "Add them to your shell profile (e.g. ~/.bashrc or equivalent):"
  local unique_vars=""
  while IFS= read -r line; do
    [[ -n "${line}" ]] || continue
    local var="${line##*|}"
    if ! echo "${unique_vars}" | grep -Fxq "${var}" 2>/dev/null; then
      unique_vars+="${var}"$'\n'
      _log "  export ${var}=..."
    fi
  done <<<"${refs}"
  _info "Then start devbot from a NEW terminal so it picks up the new variables."

  case "${effective_mode}" in
    ack)
      _info "Press any key to acknowledge and continue..."
      read -r -n 1 -s 2>/dev/null || true
      _ok "Continuing."
      ;;
    gate)
      _warn "Launch the harness anyway? [y/N]"
      local answer
      read -r answer 2>/dev/null || true
      if [[ "${answer}" =~ ^[yY](es)?$ ]]; then
        return 0
      fi
      return 1
      ;;
  esac
  return 0
}

_devbot_check_mcp_env_vars() {
  local project_dir="${1:-$(pwd)}"
  local mode="${2:-report}"
  local refs
  refs="$(_devbot_missing_mcp_env_vars "${project_dir}")"
  _devbot_present_missing_env_vars "${refs}" "${mode}"
}

# ── Refuse a harness config the harness cannot parse ───────────────────────────
#
# On a parse error the harness boots with none of the servers the file declares
# and says nothing in-session, so check before launching.
#
# _devbot_require_valid_jsonc <file>
#   0 — the file parses, or does not exist. 1 — a FATAL line plus the parser's
#   own message.
_devbot_require_valid_jsonc() {
  local file="${1:-}"
  [[ -n "${file}" && -e "${file}" ]] || return 0
  # Fail open without python3: this helper is a gate, not the harness, and the
  # other config readers here degrade the same way rather than refusing to start.
  command -v python3 >/dev/null 2>&1 || return 0

  # Beside this file, not DEV_BOT_ROOT: the parser that ships with the helper is
  # the one that matches it.
  local root err
  root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
  if err="$(python3 "${root}/src/_shared/read_jsonc.py" "${file}" 2>&1 >/dev/null)"; then
    return 0
  fi

  _fatal "$(basename "${file}") is not valid JSONC — the harness would boot without the servers it declares"
  [[ -n "${err}" ]] && printf '  %s\n' "${err}" >&2
  return 1
}

# ── Config-change → auto-reinit (devbot start) ──────────────────────────────────
#
# A project's wiring depends on BOTH the global config
# ($(_devbot_global_config)) and its own project config
# (${project_dir}/.devbot.project.jsonc). The reinit trigger is a single
# per-project content hash over the two files, stored at
# <project>/.devbot.project.sha (the project config path with its .jsonc
# extension REPLACED). A change in either file — including the `version` bump
# `devbot update` writes to the global config — makes the stored hash differ, so
# that project reinits on its next start. Baselines are refreshed by init.sh at
# the end of every init/reinit; a missing .sha (fresh project, or an install
# upgrading from the retired per-file baselines) counts as changed, so one
# reinit establishes it.
#
# _devbot_config_sha_path <project_config>
#   Prints the sibling .sha path (extension replaced) — the per-project wiring
#   baseline.
#
# _devbot_config_sha <file> [<file>...]
#   Prints the sha256 over the given files' contents joined with a NUL byte, so
#   file boundaries can never alias. A missing file contributes an empty
#   segment. Empty when python3 is unavailable.
#
# _devbot_wiring_sha <project_dir>
#   Combined hash of the global config and the project config.
#
# _devbot_config_changed <project_dir>
#   0 when the wiring hash differs from the stored .sha, or when no .sha
#   baseline exists (E1). 1 when neither config exists or the hash matches.
#
# _devbot_write_config_sha <project_dir>
#   Writes the project's wiring hash to <project>/.devbot.project.sha.
#
# _devbot_clear_config_sha <project_dir>
#   Removes the project's wiring baseline. reinit/init clear it BEFORE touching
#   the tree and restore it on completion, so an interrupted run leaves the
#   baseline missing — the documented "changed" state (E1) — and the next start
#   reinits to repair the wiring.
#
# _devbot_auto_reinit_if_config_changed <project_dir>
#   0 and no-op when the project's wiring hash is unchanged. When it changed:
#   runs `bash $DEV_BOT_ROOT/bin/reinit.sh` from the project dir (single-project
#   reinit; the init.sh it ends with refreshes the baseline). On reinit failure:
#   reports the error and returns 1 — the caller aborts the start, so the
#   harness never runs on half-built wiring and the failure cannot loop.

_devbot_config_sha_path() {
  local config="$1"
  echo "${config%.jsonc}.sha"
}

_devbot_config_sha() {
  [[ $# -gt 0 ]] || return 0
  python3 - "$@" <<'PY' 2>/dev/null || true
import hashlib
import sys

h = hashlib.sha256()
for i, path in enumerate(sys.argv[1:]):
    if i:
        h.update(b"\0")
    try:
        with open(path, "rb") as fh:
            h.update(fh.read())
    except OSError:
        pass
print(h.hexdigest())
PY
}

_devbot_wiring_sha() {
  local project_dir="${1:-$(pwd)}"
  _devbot_config_sha \
    "$(_devbot_global_config)" \
    "${project_dir}/.devbot.project.jsonc"
}

_devbot_config_changed() {
  local project_dir="${1:-$(pwd)}"
  local project_config="${project_dir}/.devbot.project.jsonc"
  local global_config
  global_config="$(_devbot_global_config)"
  [[ -f "${project_config}" || -f "${global_config}" ]] || return 1
  local sha_path current stored
  sha_path="$(_devbot_config_sha_path "${project_config}")"
  [[ -f "${sha_path}" ]] || return 0  # no baseline → changed
  current="$(_devbot_wiring_sha "${project_dir}")"
  stored="$(<"${sha_path}")"
  [[ -n "${current}" && "${current}" == "${stored}" ]] && return 1
  return 0
}

_devbot_write_config_sha() {
  local project_dir="${1:-$(pwd)}"
  local project_config="${project_dir}/.devbot.project.jsonc"
  local global_config
  global_config="$(_devbot_global_config)"
  [[ -f "${project_config}" || -f "${global_config}" ]] || return 0
  local sha_path current
  sha_path="$(_devbot_config_sha_path "${project_config}")"
  current="$(_devbot_wiring_sha "${project_dir}")"
  [[ -n "${current}" ]] || return 0
  printf '%s\n' "${current}" > "${sha_path}"
}

_devbot_clear_config_sha() {
  local project_dir="${1:-$(pwd)}"
  local sha_path
  sha_path="$(_devbot_config_sha_path "${project_dir}/.devbot.project.jsonc")"
  rm -f "${sha_path}"
}

# The project config, not the .sha: every run clears the .sha,
# so an interrupted run would read as never initialised.
_devbot_project_initialized() {
  local project_dir="${1:-$(pwd)}"
  [[ -f "${project_dir}/.devbot.project.jsonc" ]]
}

_devbot_auto_reinit_if_config_changed() {
  local project_dir="${1:-$(pwd)}"
  _devbot_config_changed "${project_dir}" || return 0

  _header_3 "Config changed — running devbot reinit before start..."
  local reinit_script="${DEV_BOT_ROOT}/bin/reinit.sh"
  local reinit_exit=0
  if [[ -f "${reinit_script}" ]]; then
    (cd "${project_dir}" && bash "${reinit_script}") || reinit_exit=$?
  else
    reinit_exit=127
  fi
  if [[ ${reinit_exit} -eq 0 ]]; then
    _ok "Reinit complete after config change"
    return 0
  fi

  # Abort the start in every mode: continuing would run the harness on
  # half-built wiring, and — a failed reinit never refreshes the baseline —
  # every later start would re-detect the same change and fail again, a loop.
  _error "Automatic reinit failed (exit ${reinit_exit}) — aborting the start; run 'devbot reinit' manually."
  return 1
}

# ── Auto-update (devbot start) ──────────────────────────────────────────────────
#
# _devbot_auto_update_enabled [config_file]
#   The start-time update switch: the global config's `auto_update` is on
#   unless it is explicitly false (absent => enabled). Shared by the dev-bot
#   self-update and the external-module check so the two cannot drift.
#   Returns 0 when updates are enabled.
_devbot_auto_update_enabled() {
  # The e2e audit launchers export this: an audit must not update the
  # tree it is auditing. Gates both consumers of this predicate.
  [[ "${DEVBOT_SKIP_AUTO_UPDATE:-0}" == "1" ]] && return 1

  local config_file="${1:-$(_devbot_global_config)}"
  local enabled="true"
  if [[ -f "${config_file}" ]]; then
    local shared_dir reader
    shared_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    reader="${shared_dir}/read_jsonc.py"
    enabled="$(python3 "${reader}" "${config_file}" auto_update 2>/dev/null || true)"
  fi
  [[ "${enabled}" != "false" ]]
}

# _devbot_auto_update_if_enabled
#   Runs `bin/update.sh --auto` before the start wiring when the global config's
#   `auto_update` is not explicitly false (absent => enabled). `update.sh --auto`
#   is a clean no-op when already on the newest release; a failure (offline,
#   conflict) is reported and swallowed — a start must never be blocked by it.
#   Returns 0 always.
#
#   NOTE: when update.sh moves the checkout, this process keeps the functions.sh
#   it already sourced while the child scripts on disk (up.sh / reinit.sh /
#   start.sh) are the new version — the upgrade start runs a mix of old and new
#   code. Keep the contract between this file and those children (project dir,
#   argv, config files) stable, or re-exec the new bin/devbot after a move.
_devbot_auto_update_if_enabled() {
  _devbot_auto_update_enabled || return 0

  local update_script="${DEV_BOT_ROOT}/bin/update.sh"
  [[ -f "${update_script}" ]] || return 0

  local rc=0
  bash "${update_script}" --auto || rc=$?
  if [[ ${rc} -ne 0 ]]; then
    _warn "devbot auto-update failed (exit ${rc}) — continuing on the current version."
  fi
  return 0
}

# ── Harness-arg passthrough (devbot -- …) ─────────────────────────────────────
#
# _devbot_passthrough_args [args...]
#   The devbot CLI escape: when a bare `devbot` start carries `--`, everything
#   after the FIRST `--` is forwarded verbatim to the underlying harness and
#   everything before it is devbot's own (consumed, never forwarded). No `--`
#   in the args → all args forward unchanged (the documented "unknown
#   argument starts the harness" behaviour). Only the first `--` splits — a
#   later `--` is a literal part of the harness argv.
#
#   Prints one arg per line (NOT a single line — args keep their boundaries,
#   so quoting survives: `-c "two words"` forwards as two argv elements).
#   Callers assemble an argv array with a while-read loop, exactly as
#   cmd_harness in bin/devbot does. Output is empty when nothing forwards.

_devbot_passthrough_args() {
  # Nothing to forward — no output at all (printf '%s\n' "$@" with zero args
  # would emit one empty line and corrupt the caller's argv).
  if [[ $# -eq 0 ]]; then
    return 0
  fi

  # First pass: does the arg list carry a -- separator at all? No -- → every
  # arg forwards unchanged (documented "unknown argument" harness start).
  local has_sep=false
  local a
  for a in "$@"; do
    if [[ "${a}" == "--" ]]; then
      has_sep=true
      break
    fi
  done
  if [[ "${has_sep}" == "false" ]]; then
    printf '%s\n' "$@"
    return 0
  fi

  # Second pass: emit only the args AFTER the first -- (pre-`--` args are
  # devbot's own and are consumed; a later -- is a literal tail arg).
  local started=false
  for a in "$@"; do
    if [[ "${started}" == "false" && "${a}" == "--" ]]; then
      started=true
      continue
    fi
    if [[ "${started}" == "true" ]]; then
      printf '%s\n' "${a}"
    fi
  done
}

# ── Service lifecycle runner (up.sh / down.sh) ──────────────────────────────────
#
# _run_service_scripts [--all | --shared] <script_name> [args...]
#   Runs <script_name> (e.g. up.sh, down.sh) in every module directory —
#   internal (src/tools, src/agentic, src/harnesses) and external
#   (storage/external-agentic-modules) — skipping disabled modules.
#   Remaining args are passed to each script.
#   --all: run disabled modules' scripts too. Machine-wide teardown needs this
#   — a module disabled in this project may still have left a NON-compose
#   container behind (playwright reaps its own), and the disabled filter would
#   otherwise leave it uncollected.
#   --shared: select with the union over every registered project instead of
#   this one. The machine-level up phase converges the SHARED stack, so a module
#   another project enables must not be filtered out by the invoking one.
#   Module scripts are otherwise selected for the INVOKING project: they write
#   into it. Only the compose selection is shared (see _devbot_get_shared_...).
_run_service_scripts() {
  local selection="project"
  case "${1:-}" in
    --all)
      selection="all"
      shift
      ;;
    --shared)
      selection="shared"
      shift
      ;;
  esac

  local script_name="$1"
  shift

  local -a base_dirs=("${DEV_BOT_ROOT}/src/tools" "${DEV_BOT_ROOT}/src/agentic" "${DEV_BOT_ROOT}/src/harnesses")
  [[ -d "${DEV_BOT_ROOT}/storage/external-agentic-modules" ]] && base_dirs+=("${DEV_BOT_ROOT}/storage/external-agentic-modules")

  local disabled_modules=""
  case "${selection}" in
    all) ;;
    shared) disabled_modules="$(_devbot_disabled_module_names --shared "${1:-}")" ;;
    project) disabled_modules="$(_devbot_disabled_module_names "${1:-}")" ;;
  esac

  local count=0
  local skipped=0
  local failed=0

  for base_dir in "${base_dirs[@]}"; do
    for module_dir in "${base_dir}/"*/; do
      local module_name
      module_name="$(basename "${module_dir}")"

      if [[ "${selection}" != "all" ]] && echo "${disabled_modules}" | grep -Fxq "${module_name}" 2>/dev/null; then
        skipped=$((skipped + 1))
        continue
      fi

      local script="${module_dir}/${script_name}"
      if [[ ! -f "${script}" ]]; then
        skipped=$((skipped + 1))
        continue
      fi

      echo
      _header_3 "Running ${module_name} ${script_name}..."
      local start=${SECONDS} rc=0
      # Detached children must not inherit the
      # caller's locker fds: they could outlive them.
      bash "${script}" "$@" 200>&- 201>&- || rc=$?
      if [[ ${rc} -eq 0 ]]; then
        _ok "${module_name} ${script_name} done ($(_fmt_duration $(( SECONDS - start ))))"
        count=$((count + 1))
      else
        # A warn, not a dim skip: a module script that exits non-zero has
        # FAILED, and "had issues" reads as a tolerated no-op. The run still
        # continues (one broken module must not block the rest), so the exit
        # code and the script's own output above are the only diagnosis.
        _warn "${module_name} ${script_name} FAILED (exit ${rc}) — continuing; see its output above"
        failed=$((failed + 1))
      fi
      echo
    done
  done

  if [[ ${count} -eq 0 && ${failed} -eq 0 ]]; then
    _info "No ${script_name} scripts found"
  else
    echo
    if [[ ${failed} -gt 0 ]]; then
      _warn "${count} ${script_name} script(s) completed, ${failed} FAILED${skipped:+, ${skipped} skipped}"
    else
      _ok "${count} ${script_name} script(s) completed${skipped:+ (${skipped} skipped)}"
    fi
  fi

  # Same contract _run_module_script publishes, so a caller can tell a clean run
  # from a tolerated failure without parsing output.
  export MODULE_SCRIPT_COUNT="${count}"
  export MODULE_SCRIPT_FAILED="${failed}"
  export MODULE_SCRIPT_SKIPPED="${skipped}"
}

# _has_gpu: returns 0 if any usable GPU is available on the host.
#   NVIDIA: nvidia-smi must exist and succeed.
#   AMD:    rocm-smi must exist and succeed, or lspci shows AMD GPU.
#   Intel:  /dev/dri/renderD* exists and a compatible GPU is detected.
#   macOS:  Apple Silicon (arm64) has built-in GPU.
_has_gpu() {
  case "$(uname -s)" in
    Darwin)
      [[ "$(uname -m)" == "arm64" ]]
      return $?
      ;;
    Linux)
      # NVIDIA
      if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi >/dev/null 2>&1; then
        return 0
      fi
      # AMD ROCm
      if command -v rocm-smi >/dev/null 2>&1 && rocm-smi >/dev/null 2>&1; then
        return 0
      fi
      # Intel via /dev/dri (render nodes = GPU available)
      if ls /dev/dri/renderD* >/dev/null 2>&1; then
        return 0
      fi
      return 1
      ;;
    *)
      return 1
      ;;
  esac
}

# _gpu_vendor: prints the GPU vendor name for the primary GPU.
_gpu_vendor() {
  case "$(uname -s)" in
    Darwin)
      echo "apple-silicon"
      return 0
      ;;
    Linux)
      if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi >/dev/null 2>&1; then
        echo "nvidia"
        return 0
      fi
      if command -v rocm-smi >/dev/null 2>&1 && rocm-smi >/dev/null 2>&1; then
        echo "amd"
        return 0
      fi
      if ls /dev/dri/renderD* >/dev/null 2>&1; then
        # Check if it's Intel or AMD integrated via lspci
        if command -v lspci >/dev/null 2>&1; then
          if lspci 2>/dev/null | grep -qi "VGA.*Intel"; then
            echo "intel"
            return 0
          fi
          if lspci 2>/dev/null | grep -qi "VGA.*AMD\|VGA.*Advanced Micro Devices"; then
            echo "amd"  # AMD integrated (not ROCm)
            return 0
          fi
        fi
        echo "intel"  # fallback — most common with /dev/dri/render
        return 0
      fi
      return 1
      ;;
    *)
      return 1
      ;;
  esac
}

# _has_docker_gpu: returns 0 if Docker GPU passthrough is available.
#   Linux (NVIDIA): nvidia-smi + NVIDIA Container Toolkit.
#   Linux (AMD):    rocm-smi + /dev/kfd accessible.
#   Linux (Intel):  /dev/dri/renderD* accessible.
#   macOS:          always 1 — Docker Desktop does not support GPU passthrough.
_has_docker_gpu() {
  [[ "$(uname -s)" != "Linux" ]] && return 1
  _has_gpu || return 1

  local vendor
  vendor="$(_gpu_vendor)"
  case "${vendor}" in
    nvidia)
      docker info 2>/dev/null | grep -qi nvidia \
        || [[ -x "/usr/bin/nvidia-container-toolkit" ]]
      return $?
      ;;
    amd)
      # AMD ROCm requires /dev/kfd for Docker passthrough
      ls /dev/kfd >/dev/null 2>&1
      return $?
      ;;
    intel)
      # Intel GPU in Docker requires /dev/dri and the intel-gpu-plugin
      ls /dev/dri/renderD* >/dev/null 2>&1
      return $?
      ;;
    *)
      return 1
      ;;
  esac
}

# _qmd_gpu_value
#   Prints a QMD_LLAMA_GPU value qmd 2.8.3 actually accepts: metal|cuda|vulkan
#   when the HOST has a usable GPU (audit-25 F5: driven by _has_gpu, not the
#   gpu_enabled config flag — qmd runs as a plain local process, so Docker
#   passthrough availability is irrelevant to it), else "false". qmd REJECTS
#   the plain boolean "true" ("invalid QMD_LLAMA_GPU=\"true\", using auto GPU
#   selection") — this is what the __GPU_ENABLED__ placeholder substitutes.
_qmd_gpu_value() {
  if ! _has_gpu; then
    echo "false"
    return 0
  fi
  case "$(uname -s)" in
    Darwin)
      echo "metal"
      ;;
    Linux)
      if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi >/dev/null 2>&1; then
        echo "cuda"
      elif command -v rocm-smi >/dev/null 2>&1 && rocm-smi >/dev/null 2>&1; then
        echo "vulkan"
      else
        # Docker GPU passthrough (--gpus all / compose gpu reservation) —
        # nvidia-smi is visible inside the container; assume NVIDIA.
        echo "cuda"
      fi
      ;;
    *)
      echo "false"
      ;;
  esac
}

# _devbot_detect_gpu
#   Detects GPU availability and records the result in the global config's
#   `gpu_enabled` key via _devbot_set_bool. Semantics (moved verbatim from
#   src/tools/ollama/install.sh, audit-25 F5):
#     - no docker daemon  → gpu_enabled follows the HOST probe (_has_gpu):
#       passthrough cannot be probed without a daemon, so the host's GPU is
#       recorded as a preseed. The compose overlay additionally requires a
#       live _has_docker_gpu (bin/up.sh), so an over-eager true stays harmless
#       on hosts without passthrough (Docker Desktop).
#     - docker daemon     → gpu_enabled follows _has_docker_gpu (container
#       passthrough): a host GPU without the container toolkit does NOT
#       enable passthrough.
#   Runs from the devbot lifecycle (bin/install.sh, bin/update.sh) — NOT from
#   the ollama module install — so GPU detection survives the ollama module
#   being disabled in the `modules` map (it is disabled by default; consumer
#   compose fragments boot it on demand).
#   Never fails the caller: prints informational messages, returns 0.

_devbot_detect_gpu() {
  # GPU detection legitimately rewrites gpu_enabled from the host, which would
  # mask a reconciler assertion in a test. Opt out explicitly.
  if [[ "${DEVBOT_SKIP_GPU_DETECT:-0}" == "1" ]]; then
    _skip "gpu detection skipped (DEVBOT_SKIP_GPU_DETECT=1)"
    return 0
  fi
  local config
  config="$(_devbot_global_config)"
  if [[ ! -f "${config}" ]]; then
    _skip "gpu detection skipped — no .devbot.global.jsonc yet (run install's config step first)"
    return 0
  fi

  if ! docker info >/dev/null 2>&1; then
    if _has_gpu; then
      _info "GPU detected on this machine — recording gpu_enabled=true as a preseed (no docker daemon to probe passthrough); ollama container skipped"
      _devbot_set_bool "gpu_enabled" "true"
    else
      _info "No GPU detected — recording gpu_enabled=false"
      _devbot_set_bool "gpu_enabled" "false"
    fi
    return 0
  fi

  if _has_docker_gpu; then
    local vendor
    vendor="$(_gpu_vendor)"
    _info "$(printf '%s' "${vendor}" | tr '[:lower:]' '[:upper:]') GPU detected — enabling GPU passthrough for ollama."
    _devbot_set_bool "gpu_enabled" "true"
  else
    if _has_gpu; then
      local vendor
      vendor="$(_gpu_vendor)"
      case "$(uname -s)" in
        Darwin)
          _info "Apple Silicon GPU detected but Docker Desktop does not support GPU passthrough."
          _info "Ollama will run on CPU inside Docker."
          ;;
        Linux)
          case "${vendor}" in
            nvidia)
              _info "NVIDIA GPU detected but NVIDIA Container Toolkit is not installed."
              _info "Install it from: https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/"
              ;;
            amd)
              _info "AMD GPU detected but ROCm kernel driver (/dev/kfd) is not accessible."
              _info "Ensure the amdgpu kernel module is loaded and user has render group access."
              ;;
            intel)
              _info "Intel GPU detected but /dev/dri is not accessible from containers."
              _info "Ensure the user has video/render group membership."
              ;;
          esac
          _info "Ollama will run on CPU."
          ;;
      esac
    else
      _info "No GPU detected — ollama will run on CPU."
    fi
    _devbot_set_bool "gpu_enabled" "false"
  fi
  return 0
}

# ── Ollama model pulling helper ─────────────────────────────────────────────────
#
# Usage:  _pull_ollama_models <model> [model...]
# Pulls the specified Ollama models into the running dev-bot-ollama container.
# If the container is not running, starts it and stops it at the end.

_pull_ollama_models() {
  local models=("$@")
  if [[ ${#models[@]} -eq 0 ]]; then
    return 0
  fi

  # No docker daemon (e.g. inside a container) — the host's ollama serves the
  # API; nothing to pull here. Skip cleanly instead of failing compose.
  if ! docker info >/dev/null 2>&1; then
    _skip "no docker daemon (inside a container?) — ollama model pull skipped; the host serves the ollama API instead"
    return 0
  fi

  local container_was_running=false
  local started_container=false

  if docker ps --format '{{.Names}}' 2>/dev/null | grep -q 'dev-bot-ollama'; then
    container_was_running=true
  else
    _info "Ollama container not running — starting it temporarily to pull models..."
    # Output is deliberately NOT silenced: on a machine that has never pulled
    # the image, this up downloads several GB and the user must see it happen.
    if docker compose -f "${DEV_BOT_ROOT}/src/tools/ollama/docker-compose.yml" up -d ollama; then
      started_container=true
      # Wait for ollama to be ready
      local retries=10
      while ! docker exec dev-bot-ollama ollama list >/dev/null 2>&1; do
        if [[ $retries -le 0 ]]; then
          _warn "Ollama container did not become ready in time — skipping model pull"
          docker compose -f "${DEV_BOT_ROOT}/src/tools/ollama/docker-compose.yml" stop ollama 2>/dev/null
          return 1
        fi
        sleep 2
        (( retries-- ))
      done
    else
      _warn "Failed to start Ollama container — skipping model pull"
      return 1
    fi
  fi

  local existing_models
  existing_models=$(docker exec dev-bot-ollama ollama list 2>/dev/null | awk 'NR>1 {print $1}')

  for model in "${models[@]}"; do
    if echo "${existing_models}" | grep -qx "${model}"; then
      _skip "Model ${model} already present — skipping."
    else
      _info "Pulling ollama model: ${model}..."
      if docker exec dev-bot-ollama ollama pull "${model}"; then
        _ok "Model ${model} pulled."
      else
        _skip "Model ${model} pull failed."
      fi
    fi
  done

  if [[ "$started_container" == true && "$container_was_running" == false ]]; then
    _info "Stopping temporary Ollama container..."
    docker compose -f "${DEV_BOT_ROOT}/src/tools/ollama/docker-compose.yml" stop ollama 2>/dev/null
  fi
}

# _devbot_ollama_exec <args...>
#   Runs `ollama <args...>` inside the dev-bot-ollama container, booting the
#   container first when it is not running and taking it back DOWN afterwards
#   when THIS helper started it. A container that was already running is left
#   running. Backs `devbot models pull/list-local/remove` — those commands
#   must work even though the ollama module is disabled by default (it only
#   runs when an enabled consumer fragment includes it).
#   The temporary boot mirrors bin/up.sh's compose opts: when GPU passthrough is
#   available, ollama's docker-compose.gpu.yml (which lives beside its compose)
#   is appended so a GPU machine does not serve CPU-only after a temporary boot.
#   Returns the ollama command's exit code; fails cleanly (exit 1) when there is
#   no docker daemon.

_devbot_ollama_exec() {
  if ! docker info >/dev/null 2>&1; then
    _skip "no docker daemon (inside a container?) — ollama exec skipped; the host serves the ollama API instead"
    return 1
  fi

  local compose_file="${DEV_BOT_ROOT}/src/tools/ollama/docker-compose.yml"
  local container_was_running=false
  local started_container=false
  local -a compose_opts=("-f" "${compose_file}")
  # Absolute path — this helper runs from the caller's cwd (devbot models),
  # not from DEV_BOT_ROOT, so a relative gpu overlay would not resolve.
  # The overlay needs a live passthrough capability, not just the persisted
  # gpu_enabled flag (mirrors bin/up.sh; see its comment).
  local gpu_overlay="${DEV_BOT_ROOT}/src/tools/ollama/docker-compose.gpu.yml"
  if _devbot_is_true "gpu_enabled" && _has_docker_gpu && [[ -f "${gpu_overlay}" ]]; then
    compose_opts+=("-f" "${gpu_overlay}")
  fi

  if docker ps --format '{{.Names}}' 2>/dev/null | grep -q 'dev-bot-ollama'; then
    container_was_running=true
  else
    _info "Ollama container not running — starting it temporarily..."
    # Not silenced: this is where a missing ollama image (several GB) is pulled.
    if docker compose "${compose_opts[@]}" up -d ollama; then
      started_container=true
      # Wait for ollama to be ready before exec'ing into it.
      local retries=15
      while ! docker exec dev-bot-ollama ollama list >/dev/null 2>&1; do
        if [[ ${retries} -le 0 ]]; then
          _warn "Ollama container did not become ready in time — stopping it"
          docker compose "${compose_opts[@]}" down ollama 2>/dev/null || true
          return 1
        fi
        sleep 1
        (( retries-- ))
      done
    else
      _warn "Failed to start Ollama container"
      return 1
    fi
  fi

  docker exec dev-bot-ollama ollama "$@"
  local exec_rc=$?

  if [[ "${started_container}" == true && "${container_was_running}" == false ]]; then
    _info "Stopping temporary Ollama container..."
    docker compose "${compose_opts[@]}" down ollama 2>/dev/null || true
  fi
  return "${exec_rc}"
}

# _ensure_ollama_models_detached <model...>
#   Ensures the given models exist on the configured ollama API WITHOUT
#   blocking the caller. Skips models already present; launches the missing
#   pulls as independent (detached) processes so install/update never waits on
#   a model download. With a docker daemon it reuses _pull_ollama_models (the
#   dev-bot ollama container); without one (e.g. inside a dev container where
#   the host serves the API) it talks to the plain ollama API directly.
_ensure_ollama_models_detached() {
  # Ollama backs exactly one engine — opencodebase-index's embeddings. When it is not
  # the active codebase provider there is nothing to ensure: do not read
  # ollama_local_api nor probe an endpoint that is expected to be dead on a
  # machine that never selected it (audit-69 NOTE-5).
  if [[ "$(_devbot_get_codebase_provider)" != "opencodebase-index" ]]; then
    return 0
  fi

  local api="${OLLAMA_API_URL:-}"
  if [[ -z "${api}" && -f "$(_devbot_global_config)" ]]; then
    api="$(python3 "${DEV_BOT_ROOT}/src/_shared/read_jsonc.py" "$(_devbot_global_config)" "ollama_local_api" 2>/dev/null || true)"
  fi
  api="${api:-http://localhost:18434}"

  local model missing=0
  for model in "$@"; do
    if curl -fsS --max-time 5 "${api}/api/tags" 2>/dev/null | grep -q "\"name\"[[:space:]]*:[[:space:]]*\"${model}\""; then
      _skip "ollama model ${model} already present"
    else
      _warn "ollama model ${model} missing — will pull in the background"
      missing=1
    fi
  done
  [[ ${missing} -eq 0 ]] && return 0

  _info "Pulling missing ollama models as independent process(es)..."
  # We reached here because /api/tags answered WITHOUT the model(s) — the API
  # is up, so pull through it directly (works for a container or a native
  # ollama; no docker needed). The docker path is only for an unreachable API.
  if curl -fsS --max-time 5 "${api}/api/tags" >/dev/null 2>&1; then
    local m
    for m in "$@"; do
      ( nohup curl -fsS -X POST "${api}/api/pull" -H "Content-Type: application/json" -d "{\"name\": \"${m}\"}" >/dev/null 2>&1 & )
    done
  elif docker info >/dev/null 2>&1; then
    # API down but docker available — start the ollama container and pull there.
    # NOTE: nohup cannot run a shell function, so wrap it in a bash -c.
    ( nohup bash -c 'source "${DEV_BOT_ROOT}/src/_shared/functions.sh"; _pull_ollama_models "$@"' _ "$@" >/dev/null 2>&1 & )
  else
    _warn "ollama API unreachable and no docker daemon — cannot pull models in the background"
    return 1
  fi
  return 0
}

# ── Shared helpers ─────────────────────────────────────────────────────────────

# _devbot_ensure_bun
#   Make bun available to the dev-bot tool servers, installing it when missing.
#   Returns 0 with bun on PATH (linked into ~/.local/bin, which dev-bot adds to
#   the harness PATH), 1 otherwise — the caller reports the module as degraded.
#
#   Two modules ship a bun-hosted MCP server (tools-mcp and k8s), and both used
#   to install it themselves: the second copy would have drifted on the first
#   dependency change. Kept here so there is one installer and one PATH fix.
_devbot_ensure_bun() {
  if command -v bun >/dev/null 2>&1; then
    return 0
  fi

  # An existing Bun install may live outside PATH (~/.bun/bin, ~/.local/bin).
  local candidate
  for candidate in \
    "${BUN_INSTALL:-${HOME}/.bun}/bin" \
    "${HOME}/.local/bin" \
    "${HOME}/.npm-global/bin" \
    "/usr/local/bin"; do
    if [[ -f "${candidate}/bun" && -x "${candidate}/bun" ]]; then
      PATH="${candidate}:${PATH}"
      export PATH
      return 0
    fi
  done

  _info "Installing bun (tool server runtime)..."

  if ! command -v curl >/dev/null 2>&1; then
    _warn "curl is required to install bun — install curl first"
    return 1
  fi

  # The bun installer needs unzip to extract the binary.
  if ! command -v unzip >/dev/null 2>&1; then
    _info "Installing unzip (bun installer dependency)..."
    if command -v apt-get >/dev/null 2>&1; then
      sudo apt-get install -y unzip >/dev/null 2>&1 || { _warn "could not install unzip"; return 1; }
    elif command -v brew >/dev/null 2>&1; then
      brew install unzip >/dev/null 2>&1 || { _warn "could not install unzip"; return 1; }
    fi
  fi

  if ! curl -fsSL https://bun.sh/install | bash >/dev/null 2>&1; then
    _warn "bun install failed — bun-hosted MCP servers are unavailable"
    return 1
  fi

  # The installer drops bun at ~/.bun/bin — link it onto the devbot PATH
  # (~/.local/bin) so the servers and this check can find it.
  if [[ -x "${HOME}/.bun/bin/bun" ]]; then
    mkdir -p "${HOME}/.local/bin"
    ln -sf "${HOME}/.bun/bin/bun" "${HOME}/.local/bin/bun"
    PATH="${HOME}/.local/bin:${PATH}"
    export PATH
  fi

  command -v bun >/dev/null 2>&1
}

_upsert_section_impl() {
  local file="$1"
  local marker_start="$2"
  local marker_end="$3"
  shift 3

  local tmpfile
  tmpfile="$(mktemp "${TMPDIR:-/tmp}/devbot.XXXXXX")"
  local found_section=0
  local in_section=0

  # `|| [[ -n "${line}" ]]` also processes a final line with no trailing newline,
  # which `read` otherwise returns without entering the loop body — and which the
  # rewrite would silently drop.
  while IFS= read -r line || [[ -n "${line}" ]]; do
    if [[ "${line}" == "${marker_start}" ]]; then
      found_section=1
      in_section=1
      echo "${line}" >> "${tmpfile}"
      for content_line in "$@"; do
        echo "${content_line}" >> "${tmpfile}"
      done
    elif [[ "${line}" == "${marker_end}" ]]; then
      in_section=0
      echo "${line}" >> "${tmpfile}"
    elif [[ ${in_section} -eq 1 ]]; then
      :
    else
      echo "${line}" >> "${tmpfile}"
    fi
  done < "${file}"

  if [[ ${found_section} -eq 0 ]]; then
    {
      echo ""
      echo "${marker_start}"
      for line in "$@"; do echo "${line}"; done
      echo "${marker_end}"
    } >> "${tmpfile}"
  fi

  # mktemp creates 0600 and mv keeps it, which would strip a tracked file's
  # group/world read access on every run — preserve the destination's mode.
  if [[ -f "${file}" ]]; then
    local mode
    mode="$(stat -c %a "${file}" 2>/dev/null || stat -f %Lp "${file}" 2>/dev/null || true)"
    [[ -n "${mode}" ]] && chmod "${mode}" "${tmpfile}" 2>/dev/null || true
  fi

  mv "${tmpfile}" "${file}"
}

# ── gitignore/exclude section removal ─────────────────────────────────────────
#
# Usage:  _remove_gitignore_section <file> <start_marker> <end_marker>
# Removes the marked section (markers included) when present; returns 1 when
# the file or the section is absent so the caller need not stitch a condition.

_remove_gitignore_section() {
  local file="$1"
  local marker_start="$2"
  local marker_end="$3"

  [[ -f "${file}" ]] || return 1
  grep -Fxq "${marker_start}" "${file}" || return 1
  # Only the first balanced section is removed: a hand-edited file with a
  # duplicate or orphan marker keeps everything outside that pair.
  local start_line end_line
  start_line="$(grep -nFx "${marker_start}" "${file}" | head -1 | cut -d: -f1)"
  end_line="$(grep -nFx "${marker_end}" "${file}" | awk -F: -v s="${start_line}" '$1 > s { print $1; exit }')"
  [[ -n "${end_line}" ]] || return 1

  local tmpfile line_no=0
  tmpfile="$(mktemp "${TMPDIR:-/tmp}/devbot.XXXXXX")"
  while IFS= read -r line || [[ -n "${line}" ]]; do
    line_no=$((line_no + 1))
    if [[ ${line_no} -ge ${start_line} && ${line_no} -le ${end_line} ]]; then
      continue
    fi
    echo "${line}" >> "${tmpfile}"
  done < "${file}"

  local mode
  mode="$(stat -c %a "${file}" 2>/dev/null || stat -f %Lp "${file}" 2>/dev/null || true)"
  [[ -n "${mode}" ]] && chmod "${mode}" "${tmpfile}" 2>/dev/null || true

  mv "${tmpfile}" "${file}"
}

# Repo-local exclude file; resolved through git so a
# linked worktree writes the shared info/exclude.
# A nested dir resolves to the enclosing repo's exclude — the file git reads —
# rather than fabricating <dir>/.git, which would make git treat it as a repo.
_devbot_git_exclude_path() {
  local project_dir="${1:-.}"
  [[ "${project_dir}" != /* ]] && project_dir="$(pwd)/${project_dir}"
  local physical="" git_path=""
  physical="$(cd "${project_dir}" && pwd -P 2>/dev/null || printf '%s' "${project_dir}")"
  git_path="$(git -C "${physical}" rev-parse --git-path info/exclude 2>/dev/null || true)"
  if [[ -n "${git_path}" ]]; then
    [[ "${git_path}" != /* ]] && git_path="${physical}/${git_path}"
    # git answers relative to its cwd ("nested/../.git/…"): normalise it so the
    # caller gets one canonical path.
    local dir base
    dir="$(dirname "${git_path}")"
    base="$(basename "${git_path}")"
    [[ -d "${dir}" ]] && git_path="$(cd "${dir}" && pwd -P)/${base}"
    printf '%s\n' "${git_path}"
    return 0
  fi
  printf '%s/.git/info/exclude\n' "${project_dir%/}"
}

# ── gitignore/exclude upsert ───────────────────────────────────────────────────
#
# Usage:  _upsert_gitignore_section <file> <start_marker> <end_marker> <lines...>
# Behaviour:
#   - File doesn't exist → create with markers + content
#   - Section exists     → replace content between markers in-place
#   - No section         → append markers + content at end

_upsert_gitignore_section() {
  local file="$1"
  local marker_start="$2"
  local marker_end="$3"
  shift 3

  mkdir -p "$(dirname "$file")"

  if [[ ! -f "${file}" ]]; then
    {
      echo "${marker_start}"
      for line in "$@"; do echo "${line}"; done
      echo "${marker_end}"
    } > "${file}"
    return 0
  fi

  _upsert_section_impl "${file}" "${marker_start}" "${marker_end}" "$@"
}

# ── Git hook upsert ────────────────────────────────────────────────────────────
#
# Usage:  _upsert_hook_section <hook_file> <start_marker> <end_marker> <lines...>
# Behaviour:
#   - File doesn't exist → create with shebang + markers + content
#   - Section exists     → replace content between markers in-place
#   - No section         → append at end
#   - Always ensures the hook file is executable.

_upsert_hook_section() {
  local hook_file="$1"
  local marker_start="$2"
  local marker_end="$3"
  shift 3

  if [[ ! -f "${hook_file}" ]]; then
    {
      printf '#!/usr/bin/env bash\n\n'
      echo "${marker_start}"
      for line in "$@"; do echo "${line}"; done
      echo "${marker_end}"
    } > "${hook_file}"
    chmod +x "${hook_file}"
    return 0
  fi

  _upsert_section_impl "${hook_file}" "${marker_start}" "${marker_end}" "$@"
  chmod +x "${hook_file}"
}

_check_python3() {
  if ! command -v python3 >/dev/null 2>&1; then
    # audit-25: macOS ships no /usr/bin/python3 on fresh installs is rare, but
    # Darwin users routinely have only 3.9.6. Try a Homebrew install before
    # giving up so `devbot install/update` self-heals instead of failing.
    if [[ "$(uname -s)" == "Darwin" ]] && command -v brew >/dev/null 2>&1; then
      _info "python3 not found — installing via Homebrew..."
      brew install python >/dev/null 2>&1 || true
    fi
    if ! command -v python3 >/dev/null 2>&1; then
      _fatal "python3 is required but not installed."
      echo "  Install via your system package manager (apt, dnf, brew)." >&2
      exit 1
    fi
  fi

  # audit-25 F1/F3: PEP 604 union annotations (str | None) require Python >=
  # 3.10 at import time. The tools now carry 'from __future__ import
  # annotations' (3.7+ compatible), but 3.10 remains the supported floor —
  # warn loudly when it is not met so future regressions surface early.
  local ver major minor
  ver="$(python3 --version 2>&1 | sed -n 's/^Python \([0-9]*\.[0-9]*\).*/\1/p')"
  if [[ -z "${ver}" ]]; then
    _warn "Could not determine python3 version (got '$(python3 --version 2>&1)') — assuming >= 3.10."
    _ok "python3 found"
    return 0
  fi
  major="${ver%%.*}"
  minor="${ver##*.}"

  if [[ "${major}" -ge 3 && "${minor}" -ge 10 ]]; then
    _ok "python3 found (${ver})"
    return 0
  fi

  if [[ "$(uname -s)" == "Darwin" ]] && command -v brew >/dev/null 2>&1; then
    _info "python3 ${ver} is older than 3.10 — upgrading via Homebrew..."
    brew upgrade python >/dev/null 2>&1 || brew install python >/dev/null 2>&1 || true
    ver="$(python3 --version 2>&1 | sed -n 's/^Python \([0-9]*\.[0-9]*\).*/\1/p')"
    major="${ver%%.*}"
    minor="${ver##*.}"
    if [[ "${major}" -ge 3 && "${minor}" -ge 10 ]]; then
      _ok "python3 found (${ver})"
      return 0
    fi
  fi

  _warn "python3 is ${ver} (< 3.10) — devbot's Python tools expect Python >= 3.10."
  _warn "Install Python 3.10+ (e.g. 'brew install python' on macOS) for full compatibility."
  _ok "python3 found (${ver})"
}

# _check_flock
#   Ensures flock(1) is available. flock ships with Linux's util-linux and is
#   absent on stock macOS. On Darwin, installs util-linux via Homebrew and
#   adds its keg-only bin dir to PATH (brew does NOT symlink keg-only
#   binaries into /opt/homebrew/bin — the hook scripts that exec flock need
#   the explicit PATH entry). Warns — never fails — on any other platform:
#   the hooks themselves carry a python fcntl fallback (audit-25 F2).
_check_flock() {
  if command -v flock >/dev/null 2>&1; then
    _ok "flock found"
    return 0
  fi

  if [[ "$(uname -s)" == "Darwin" ]] && command -v brew >/dev/null 2>&1; then
    _info "flock not found — installing util-linux via Homebrew..."
    if brew install util-linux >/dev/null 2>&1; then
      # util-linux is keg-only: the binary lands in the versioned opt dir,
      # not on PATH. Prepend it so hook scripts resolve flock. Homebrew
      # exports HOMEBREW_PREFIX (/opt/homebrew on Apple Silicon, /usr/local
      # on Intel) — fall back to probing both when unset.
      local util_bin=""
      local prefix="${HOMEBREW_PREFIX:-}"
      if [[ -n "${prefix}" ]]; then
        [[ -x "${prefix}/opt/util-linux/bin/flock" ]] && util_bin="${prefix}/opt/util-linux/bin"
      else
        for candidate in /opt/homebrew/opt/util-linux/bin /usr/local/opt/util-linux/bin; do
          if [[ -x "${candidate}/flock" ]]; then
            util_bin="${candidate}"
            break
          fi
        done
      fi
      if [[ -n "${util_bin}" ]]; then
        export PATH="${util_bin}:${PATH}"
        _ok "flock found (${util_bin}/flock — keg-only, added to PATH)"
      else
        _warn "util-linux installed but flock not found in expected keg dirs"
      fi
      return 0
    else
      _warn "brew install util-linux failed — hooks will use the python fcntl fallback"
      return 0
    fi
  fi

  _warn "flock not available — hooks will use the python fcntl fallback"
}

# ── Harness delegation to devbot_dir/ ──────────────────────────────────────────
# Migrates existing harness-specific agents/commands/skills/tools content into
# the devbot state dir (from config), then creates a symlink from the harness
# dir to the devbot dir's subdirectories.
#
# Usage: _harness_delegate_to_agents <harness_dir> <project_dir>

_harness_delegate_type() {
  local harness_dir="$1"
  local project_dir="$2"
  local type="$3"
  local migrate_only="${4:-false}"

  local devbot_dir
  devbot_dir="$(_devbot_get_project_dir "${project_dir}")"

  local harness_path="${harness_dir}/${type}"
  local agents_path="${project_dir}/${devbot_dir}/${type}"
  # Already delegated — skip
  if [[ -L "${harness_path}" ]]; then
    local current
    current="$(readlink "${harness_path}")"
    if [[ "${current}" == "../${devbot_dir}/${type}" ]]; then
      _skip "${type}/ already delegated to ${devbot_dir}/"
      return 0
    fi
    # A user-created symlink pointing elsewhere (e.g. .opencode/skills →
    # ~/my-skills): preserve the pointer under devbot_dir instead of
    # destroying it, then remove the harness link so delegation proceeds.
    local target_abs="${current}"
    if [[ "${target_abs}" != /* ]]; then
      target_abs="$(cd "$(dirname "${harness_path}")" 2>/dev/null \
        && cd "${current}" 2>/dev/null && pwd 2>/dev/null || echo "${current}")"
    fi
    local link_name
    link_name="$(basename "${target_abs}")"
    mkdir -p "${agents_path}"
    if [[ ! -e "${agents_path}/${link_name}" ]]; then
      ln -sf "${target_abs}" "${agents_path}/${link_name}"
      _warn "${type}/ is a symlink to '${target_abs}' — preserved as ${devbot_dir}/${type}/${link_name}"
    else
      _warn "${type}/ is a symlink to '${target_abs}' and ${devbot_dir}/${type}/${link_name} exists — leaving the harness symlink in place"
      return 0
    fi
    rm -f "${harness_path}"
  fi

  # Directory exists — migrate content then remove
  local migrated_any=false
  if [[ -d "${harness_path}" ]]; then
    mkdir -p "${agents_path}"
    migrated_any=true

    while IFS= read -r -d '' item; do
      local name
      name="$(basename "${item}")"
      [[ "${name}" == ".gitkeep" ]] && continue

      local dest="${agents_path}/${name}"

      # A link that already points INTO this vault is the harness's own farm
      # entry, put there on a previous run (opencode-v2 links every farm entry
      # back into .opencode/skills). Migrating it would collide with its own
      # source and litter a <name>.bkp duplicate — which the host then registers
      # as a second copy of every skill behind it.
      if [[ -L "${item}" ]]; then
        local item_direct
        item_direct="$(_devbot_link_direct_target "${item}")"
        if [[ -n "${item_direct}" && "${item_direct}" == "${agents_path}/"* ]]; then
          continue
        fi
      fi

      # Collision policy: an existing dest keeps its name (devbot artifact
      # wins); the user's artifact is preserved as <name>.bkp so nothing is
      # clobbered or lost. A symlink pointing at the same target is the same
      # artifact already migrated — skip silently. If the .bkp slot is taken,
      # re-suffix (.bkp.bkp) rather than nesting or overwriting.
      if [[ -L "${item}" && -L "${dest}" ]] \
        && [[ "$(readlink "${dest}")" == "$(readlink "${item}")" ]]; then
        continue
      fi
      if [[ -e "${dest}" || -L "${dest}" ]]; then
        local candidate="${name}"
        while [[ -e "${agents_path}/${candidate}" || -L "${agents_path}/${candidate}" ]]; do
          candidate="${candidate}.bkp"
        done
        _warn "${type}/${name} exists in ${devbot_dir}/ — storing user's as ${candidate}"
        dest="${agents_path}/${candidate}"
      fi

      mkdir -p "$(dirname "${dest}")"
      if [[ -L "${item}" ]]; then
        ln -sf "$(readlink "${item}")" "${dest}"
        _ok "migrated symlink to ${devbot_dir}/${type}/$(basename "${dest}")"
      elif [[ -f "${item}" ]]; then
        cp "${item}" "${dest}"
        _ok "migrated file to ${devbot_dir}/${type}/$(basename "${dest}")"
      elif [[ -d "${item}" ]]; then
        cp -r "${item}" "${dest}"
        _ok "migrated directory to ${devbot_dir}/${type}/$(basename "${dest}")"
      fi
    done < <(find "${harness_path}" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)

    rm -rf "${harness_path}"
  elif [[ -e "${harness_path}" ]]; then
    rm -rf "${harness_path}"
  fi

  # Migrate-only mode: content is moved into devbot_dir but no delegation
  # symlink is created. Used by opencode for skills when the devbot dir is
  # .agents — opencode auto-discovers .agents/skills directly, so a
  # .opencode/skills → .agents/skills symlink would double-register them.
  if [[ "${migrate_only}" == "true" ]]; then
    if [[ "${migrated_any}" == "true" ]]; then
      _ok "${type}/ content migrated to ${devbot_dir}/${type}/ (no delegation symlink)"
    else
      _skip "${type}/ not present — nothing to migrate"
    fi
    return 0
  fi

  # Create delegation symlink
  mkdir -p "$(dirname "${harness_path}")"
  ln -sf "../${devbot_dir}/${type}" "${harness_path}"
  _ok "${type}/ delegated to ${devbot_dir}/${type}/"
}

_harness_delegate_to_agents() {
  local harness_dir="$1"
  local project_dir="$2"
  # Space-separated types to delegate. opencode skips "skills" when the devbot
  # dir is the default .agents (opencode auto-discovers .agents/skills, so a
  # .opencode/skills → .agents/skills symlink causes duplicate-skill warnings).
  local types="${3:-agents commands skills tools}"

  for type in ${types}; do
    _harness_delegate_type "${harness_dir}" "${project_dir}" "${type}"
  done
}

# =============================================================================
# _prune_stale_skill_copies <skills_root>
# Removes tool-placed duplicate skill dirs from a skills directory (T1.1).
#
# External tools can install their own copies of a skill dev-bot already ships
# (graphify install --project drops .claude/skills/graphify etc.). dev-bot's
# module inits strip those copies only while the module is ENABLED; with the
# module disabled — or after copies were migrated into the devbot skills farm
# — the duplicates keep registering and churn .bkp re-suffixes on reinit.
#
# A module declares its prune targets in src/agentic/<module>/skills-prune.lst:
#   <skill-name> <ownership-marker-file>
# A dir named <skill-name> (or <skill-name>.bkp*, the collision re-suffixes) is
# removed only when it carries the marker — the tool's own signature — so user
# content (markerless dirs) is never touched. All declarations are honoured
# regardless of module enablement ('declaration, not execution').
# =============================================================================
_prune_stale_skill_copies() {
  local skills_root="$1"
  [[ -n "${DEV_BOT_ROOT:-}" ]] || return 0

  local lst name marker entry
  shopt -s nullglob
  for lst in "${DEV_BOT_ROOT}"/src/agentic/*/skills-prune.lst; do
    [[ -f "${lst}" ]] || continue
    while read -r name marker _; do
      [[ "${name:-\#}" == \#* ]] && continue   # comments / blank lines
      [[ -n "${marker:-}" ]] || continue
      for entry in "${skills_root}/${name}" "${skills_root}/${name}.bkp"*; do
        [[ -d "${entry}" && -f "${entry}/${marker}" ]] || continue
        rm -rf "${entry}"
        _log "Removed stale ${name} tool skill copy: $(basename "${skills_root}")/$(basename "${entry}")"
      done
    done < "${lst}"
  done
  shopt -u nullglob
}

# =============================================================================
# _devbot_wait_for_mcp_gateway <name> <mcp-url> [tries] [container]
#
# Wait until a shared MCP gateway — a docker compose service fronted by a
# module's up.sh — answers an MCP `initialize` request, so the harness that
# starts right after `devbot up` finds it ready.
#
# Returns 0 when the gateway answered a real handshake, 1 otherwise. A gateway
# with a missing credential still answers `initialize`, so this proves the
# transport is up and says nothing about whether calls will work: a module that
# needs a credential reports that itself (the datasources gateway's own up.sh).
#
# Failure is never fatal: a _skip is printed for a timeout or a missing curl and
# the harness starts with that server unavailable rather than failing the boot.
# Prints nothing on success, so the caller owns the success message.
#
# `container` is optional and is what makes the failure fast: a container that
# has already EXITED will never answer, so retrying the URL for the remaining
# tries only delays the boot by that many seconds. Pass "" for `tries` to use
# the default and still name a container. Only a definite "not running" stops
# the wait — an inspect that fails (docker busy, container already removed)
# keeps retrying, so this can never report a gateway down on a bad reading.
#
# The probe is a real MCP handshake, not a bare TCP/HTTP check. NOTE: a
# successful handshake proves the TRANSPORT, never the server's configuration —
# a bridged server whose environment never reaches it still answers here (see
# the --pass-environment incident). Assert a real tool call in tests.
# =============================================================================
_devbot_wait_for_mcp_gateway() {
  local name="$1"
  local url="$2"
  # $3 / DEV_BOT_MCP_WAIT_TRIES exist so tests can exercise the timeout path
  # without waiting the real 30s.
  local tries="${3:-${DEV_BOT_MCP_WAIT_TRIES:-30}}"
  local container="${4:-}"

  if ! command -v curl >/dev/null 2>&1; then
    _skip "${name}: curl not available — skipping gateway readiness check"
    return 1
  fi

  # docker is not required: a gateway may not be a container at all, and the
  # check simply does not apply when it is absent.
  local probing_container=0
  if [[ -n "${container}" ]] && command -v docker >/dev/null 2>&1; then
    probing_container=1
  fi

  local attempt=0
  while true; do
    if curl -sf -o /dev/null --max-time 2 \
      -X POST "${url}" \
      -H 'Content-Type: application/json' \
      -H 'Accept: application/json, text/event-stream' \
      -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"devbot-up","version":"1"}}}'; then
      return 0
    fi

    if ((probing_container)); then
      local running
      running="$(docker inspect -f '{{.State.Running}}' "${container}" 2>/dev/null || true)"
      if [[ "${running}" == "false" ]]; then
        _skip "${name}: gateway container '${container}' has exited — MCP server will be unavailable"
        return 1
      fi
    fi
    attempt=$((attempt + 1))
    if [[ ${attempt} -ge ${tries} ]]; then
      _skip "${name}: gateway not reachable at ${url} after ${tries}s — MCP server will be unavailable"
      return 1
    fi
    sleep 1
  done

  return 0
}

# =============================================================================
# _gpu_overlay_skip_if <overlay-path>
#
# Print the compose path a GPU overlay declares it stands in for, via a marker
# comment:
#
#   # devbot:gpu-overlay-skip-if-included src/tools/ollama/docker-compose.yml
#
# bin/up.sh and bin/down.sh skip such an overlay when the named compose is
# already in the -f set. A consumer fragment (a module that runs no container of
# its own — opencodebase-index) ships a GPU overlay only to stand in for a provider
# whose MODULE may be disabled; when the provider's compose is already selected
# its own overlay is applied, and applying the consumer's as well merges the
# same device reservation twice.
#
# Prints nothing when the overlay carries no marker (or does not exist).
# =============================================================================
_gpu_overlay_skip_if() {
  local overlay="$1"
  [[ -f "${overlay}" ]] || return 0
  sed -n 's/^#[[:space:]]*devbot:gpu-overlay-skip-if-included[[:space:]]*//p' "${overlay}" | head -1
}

# =============================================================================
# _mcp_declares_hybrid <manifest> [<server-key>]
#
# True (exit 0) when a canonical MCP manifest declares a hybrid server: one
# carrying a docker launch path AND a non-docker fallback its own launcher
# picks at runtime. Such a server must stay REGISTERED even with no docker
# daemon — the harness guard that skips docker-only servers so the client never
# logs connection errors for a server that cannot start must not claim it.
#
# Declared with a `"_hybrid": true` annotation on the server entry. Underscore-
# prefixed keys are ignored by the translator (mcp_translate._substitute drops
# them at every level), so the annotation is guard input and documentation only
# — it never reaches a generated config.
#
# With <server-key>, that server's annotation decides. Without it, any server in
# the manifest declaring one decides — the claudecode guard is per-module.
#
# The guard must NOT be keyed on the fallback command text: e7e7cd40 replaced
# playwright's `npx -y @playwright/mcp` fallback and left the literal-based
# guard misclassifying it as docker-only, which silently dropped the server on
# every host without a docker daemon.
# =============================================================================
_mcp_declares_hybrid() {
  local manifest="$1" key="${2:-}"
  [[ -f "${manifest}" ]] || return 1
  python3 -c "
import json, sys

try:
    with open(sys.argv[1]) as f:
        servers = json.load(f).get('mcp', {})
except Exception:
    sys.exit(1)

key = sys.argv[2]
entries = [servers.get(key, {})] if key else list(servers.values())
sys.exit(0 if any(e.get('_hybrid') is True for e in entries if isinstance(e, dict)) else 1)
" "${manifest}" "${key}" 2>/dev/null
}

# Path to the effective global config. DEV_BOT_GLOBAL_CONFIG overrides the
# default so tests (and callers) can redirect reads/writes at an isolated
# config instead of the developer's real .devbot.global.jsonc.
_devbot_global_config() {
  printf '%s' "${DEV_BOT_GLOBAL_CONFIG:-${DEV_BOT_ROOT}/.devbot.global.jsonc}"
}

# ── Harness assets ───────────────────────────────────────────────────────────
#
# _devbot_link_harness_assets <project_dir> <harness_dir>
#   Links the assets each ENABLED module declares in its harness-assets.json
#   into <project_dir>/<harness_dir> (e.g. .opencode, .claude), then prunes
#   dev-bot-owned links nothing declares any more.
#
#   Modules declare; the harness applies. Before this, each module wrote its own
#   .opencode/ link behind an `index("opencode")` gate, so every module skipped
#   whenever another harness was selected and the MCP servers pointed at scripts
#   that did not exist (exit 127).
#
#   Declaration (src/{tools,agentic,harnesses}/<module>/harness-assets.json):
#     {
#       "mcp":    [ { "name": "x-serve.sh", "path": "tools/start-x.sh" } ],
#       "skills": [ { "name": "x", "path": "{devbot-root}/storage/x/skills" } ]
#     }
#   `path` is relative to the module dir; {devbot-root} and {module} are
#   substituted so a shared wrapper or fetched storage can live outside it.
#
#   `mcp` entries link to <harness-dir>/<name> for any harness. `skills` entries
#   link to <harness-dir>/skills/<name> and are opencode-family only: Claude
#   Code flattens skills through its own delegation, not per-module links.
# The selected harness's own directory. A module that must place a file where
# the client will look asks for this instead of naming a harness: the mapping
# lives here, once, so adding a harness does not touch any module.
_devbot_harness_dir() {
  case "$(_devbot_get_harness "${1:-$(pwd)}")" in
    claudecode) printf '.claude\n' ;;
    *) printf '.opencode\n' ;;
  esac
}

# The name the selected harness's own CLI knows it by (a third-party
# installer's --platform argument), so a module never maps the harness itself.
_devbot_harness_platform() {
  case "$(_devbot_get_harness "${1:-$(pwd)}")" in
    claudecode) printf 'claude\n' ;;
    *) printf 'opencode\n' ;;
  esac
}

# Every harness directory, for cleanup that must not miss a tree a previous
# harness left behind.
_devbot_harness_dirs() {
  printf '.opencode .claude\n'
}

# ── Runtime MCP manifests: modules declare, the selected harness applies ───────
# A module publishes canonical definitions here and never names a harness. The
# harness translates them into its own shape when it applies them, so a new
# harness inherits every module's servers without any module changing.
_devbot_runtime_mcp_dir() {
  local project_dir="${1:-$(pwd)}"
  printf '%s/%s/mcp-runtime' "${project_dir%/}" "$(_devbot_get_project_dir "${project_dir}")"
}

# A file's content fingerprint: cheap, portable (POSIX cksum), and different
# whenever the file changes. "-" when it does not exist.
_devbot_file_fingerprint() {
  [[ -f "$1" ]] || { printf '%s' "-"; return 0; }
  cksum "$1" | awk '{print $1"-"$2}'
}

# The fingerprint recorded for <group>, if any.
_devbot_runtime_group_fingerprint() {
  local owned="$1" group="$2"
  [[ -f "${owned}" ]] || return 1
  awk -v g="${group}" '$1 == g && NF >= 2 { print $2; exit }' "${owned}"
}

# True when <group> is recorded in <owned> as generated by this helper.
_devbot_runtime_group_owned() {
  local owned="$1" group="$2"
  [[ -f "${owned}" ]] || return 1
  awk -v g="${group}" '$1 == g { found = 1 } END { exit !found }' "${owned}"
}

# Publish one server group in canonical form: {"mcp": {"<server>": {...}}}.
# <defs-json> is the inner mcp object; invalid JSON is rejected so a broken
# module fails visibly instead of writing a manifest nothing can parse.
_devbot_publish_runtime_mcp() {
  local project_dir="$1" group="$2" defs="$3" dir tmp shared
  [[ -n "${project_dir}" && -n "${group}" ]] || return 1
  printf '%s' "${defs}" | jq -e 'type == "object"' >/dev/null 2>&1 || return 1
  dir="$(_devbot_runtime_mcp_dir "${project_dir}")"
  mkdir -p "${dir}" || return 1
  tmp="$(mktemp "${dir}/.publish.XXXXXX")" || return 1
  jq -n --argjson mcp "${defs}" '{mcp: $mcp}' > "${tmp}"
  # Validate now, through the translator every harness uses: a malformed entry
  # must fail the module that published it, not resurface at apply time.
  shared="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  # Same resolution context as registration: a manifest that interpolates its
  # own {var:NAME} must validate against the project's override, not the default.
  if ! python3 "${shared}/mcp_translate.py" "${tmp}" opencode \
    --project "${project_dir}" --global-config "$(_devbot_global_config)" \
    >/dev/null 2>"${tmp}.err"; then
    _warn "${group}: invalid canonical manifest — $(tr '\n' ' ' < "${tmp}.err")"
    rm -f "${tmp}" "${tmp}.err"
    return 1
  fi
  rm -f "${tmp}.err"
  mv "${tmp}" "${dir}/${group}.json"
}

# Delete published groups starting with <prefix> that are not in the keep set.
# Called with no keep names, it drops every group under that prefix.
_devbot_prune_runtime_mcp() {
  local project_dir="$1" prefix="$2"; shift 2
  local dir file group keep name
  dir="$(_devbot_runtime_mcp_dir "${project_dir}")"
  [[ -d "${dir}" ]] || return 0
  for file in "${dir}/${prefix}"*.json; do
    [[ -e "${file}" ]] || continue
    group="$(basename "${file}" .json)"
    keep=0
    for name in "$@"; do
      [[ "${group}" == "${name}" ]] && keep=1
    done
    [[ "${keep}" -eq 1 ]] || { rm -f "${file}"; _skip "retired ${group} (no longer selected)"; }
  done
}

# ── The MCP ownership record ──────────────────────────────────────────────────
# Only proof of what dev-bot wrote into the config:
# a name proves nothing — a project may reuse one.
_DEV_BOT_MANAGED_MCPS_FILE=".devbot-managed-mcps"

_devbot_managed_mcps_path() {
  printf '%s/.opencode/%s' "${1%/}" "${_DEV_BOT_MANAGED_MCPS_FILE}"
}

# <project_dir> <kind> <name> — `mcp` and `plugin` are separate namespaces.
_devbot_record_managed_entry() {
  local path entry
  path="$(_devbot_managed_mcps_path "$1")"
  entry="$2:$3"
  if [[ -f "${path}" ]] && grep -qxF "${entry}" "${path}" 2>/dev/null; then
    return 0
  fi
  mkdir -p "${path%/*}"
  printf '%s\n' "${entry}" >>"${path}"
}

_devbot_managed_entry_is_recorded() {
  local path
  path="$(_devbot_managed_mcps_path "$1")"
  [[ -f "${path}" ]] || return 1
  grep -qxF "${2}:${3}" "${path}" 2>/dev/null
}

# The names the record holds for one kind, one per line.
_devbot_managed_entry_names() {
  local path
  path="$(_devbot_managed_mcps_path "$1")"
  [[ -f "${path}" ]] || return 0
  sed -n "s/^${2}://p" "${path}" 2>/dev/null || true
}

_devbot_forget_managed_entry() {
  local path rc=0
  path="$(_devbot_managed_mcps_path "$1")"
  [[ -f "${path}" ]] || return 0
  # temp + rename, so an interrupted write cannot truncate the record.
  grep -vxF "${2}:${3}" "${path}" >"${path}.tmp" 2>/dev/null || rc=$?
  # A redirection that never opened leaves no temp file; a read error exits 2.
  # Neither may be mistaken for "every line matched", which is exit 1.
  if [[ ! -e "${path}.tmp" || "${rc}" -gt 1 ]]; then
    _warn "could not rewrite the MCP ownership record at ${path} — left as it is"
    rm -f "${path}.tmp"
    return 1
  fi
  if [[ -s "${path}.tmp" ]]; then
    mv "${path}.tmp" "${path}"
  else
    rm -f "${path}" "${path}.tmp"
  fi
}

# A declared entry the config no longer holds: drop a record that outlived it,
# so a project entry created later under that name is not claimed by it.
_devbot_forget_stale_managed_entry() {
  _devbot_managed_entry_is_recorded "$1" "$2" "$3" || return 0
  _devbot_forget_managed_entry "$1" "$2" "$3"
}

# Nothing recorded means nothing proved: the entry stays, with a notice.
# Usage: _devbot_prune_managed_entry <project> <kind> <label> <module> <name> <remove-fn> [<done>]
# `<done>` is the caller's success line, for a retirement that is not a disable.
_devbot_prune_managed_entry() {
  local project_dir="$1" kind="$2" label="$3" module="$4" name="$5" remove_fn="$6"
  local done_msg="${7:-}"
  local noun="MCP"
  [[ "${kind}" == "plugin" ]] && noun="plugin"

  if ! _devbot_managed_entry_is_recorded "${project_dir}" "${kind}" "${name}"; then
    _notice "${module}: left ${noun} '${name}' in ${label} in place — dev-bot did not register it"
    return 0
  fi
  if ! "${remove_fn}" "${name}"; then
    _warn "${module}: ${noun} '${name}' still present in ${label} — removal failed"
    return 1
  fi
  # A record left naming an entry that is gone would claim a project entry
  # created later under the same name, so an unrewritten record fails the prune.
  if ! _devbot_forget_managed_entry "${project_dir}" "${kind}" "${name}"; then
    _warn "${module}: removed ${noun} '${name}' but the record still names it — fix the record by hand"
    return 1
  fi
  if [[ -z "${done_msg}" ]]; then
    done_msg="${module}: removed ${noun} '${name}' (module disabled)"
  fi
  _ok "${done_msg}"
}

# Apply every published group for the project's selected harness. Writes the
# harness's own per-server manifest, retires those whose canonical source is
# gone, and (opencode) drops the config key left behind by a retired group —
# the merge step is insert-only, so a deleted manifest alone leaves a live
# server. `.owned.<harness>` records every group ever generated, so only
# dev-bot-owned manifests and keys are ever removed.
_devbot_apply_runtime_mcps() {
  local project_dir="${1:-$(pwd)}"
  local root translate remove_key
  # Beside this file, not DEV_BOT_ROOT: the translator that ships with the
  # helper is the one that matches it, and a wrong root silently no-ops.
  root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
  translate="${root}/src/_shared/mcp_translate.py"
  remove_key="${root}/src/_shared/remove_mcp_key.py"
  local dir harness harness_dir owned group file target translated keep a previous
  dir="$(_devbot_runtime_mcp_dir "${project_dir}")"
  [[ -d "${dir}" ]] || return 0
  [[ -f "${translate}" ]] || return 0

  harness="$(_devbot_get_harness "${project_dir}")"
  harness_dir="$(_devbot_harness_dir "${project_dir}")"
  # Keyed by the directory the manifests live in, not the harness name: v1 and
  # v2 both write .opencode, so a selection change must not orphan the record —
  # every existing manifest would then look like a user file and be skipped.
  owned="${dir}/.owned.${harness_dir#.}"
  local name_owned="${dir}/.owned.${harness}"
  if [[ "${name_owned}" != "${owned}" && -s "${name_owned}" ]]; then
    if [[ -s "${owned}" ]]; then
      # Merge, destination first so its fingerprint wins for a duplicate group:
      # the legacy record can still hold groups only it knows, and dropping
      # those would leave their manifests permanently unretirable.
      { cat "${owned}"; cat "${name_owned}"; } |
        awk -F'\t' '!seen[$1]++' | sort -k1,1 > "${owned}.merge"
      mv "${owned}.merge" "${owned}"
    else
      # temp + rename, like every other record write: rename replaces the
      # destination link itself instead of writing through it.
      cp "${name_owned}" "${owned}.merge"
      mv "${owned}.merge" "${owned}"
    fi
    rm -f "${name_owned}"
  fi

  # A group the disabled set covers is not wired: its module stopped emitting
  # it, and leaving it in `current` would re-create what reset just removed.
  local disabled_names
  disabled_names="$(_devbot_get_disabled_modules "${project_dir}" 2>/dev/null |
    jq -r '.[]' 2>/dev/null || true)"

  local -a current=()
  local recorded_fp
  for file in "${dir}"/*.json; do
    [[ -e "${file}" ]] || continue
    group="$(basename "${file}" .json)"
    if _devbot_manifest_owner_disabled "${group}.mcp.json" "${disabled_names}"; then
      _skip "${group}: owning module disabled — not wiring"
      continue
    fi
    # A group that cannot be translated keeps its previous manifest: retiring
    # it here would delete a working server over a module's schema mistake.
    if ! translated="$(python3 "${translate}" "${file}" "${harness}" \
      --project "${project_dir}" --global-config "$(_devbot_global_config)" 2>&1)"; then
      _warn "${group}: canonical manifest cannot be translated — keeping the previous manifest"
      _warn "  ${translated}"
      current+=("${group}")
      continue
    fi
    if [[ "${harness_dir}" == ".claude" ]]; then
      # .mcp.json has no per-server on/off, so a canonical `enabled: false` is
      # omitted — the same gate _wire_mcp applies to the static manifests.
      if ! translated="$(jq -c --slurpfile canon "${file}" '
        . as $t | reduce ($canon[0].mcp | to_entries[]
          | select(.value.enabled == false)) as $e ($t; del(.[$e.key]))
      ' <<<"${translated}" 2>&1)"; then
        _warn "${group}: cannot read its canonical manifest — keeping the previous manifest"
        current+=("${group}")
        continue
      fi
    fi
    target="${project_dir}/${harness_dir}/${group}.mcp.json"
    mkdir -p "${project_dir}/${harness_dir}"

    # What this pass would write. An empty value means nothing is wired.
    local want=""
    if [[ "$(jq 'length' <<<"${translated}")" -gt 0 ]]; then
      if [[ "${harness_dir}" == ".claude" ]]; then
        want="$(jq -n --argjson m "${translated}" '{mcpServers: $m}')"
      else
        want="$(jq -n --argjson m "${translated}" '$m')"
      fi
    fi

    # A symlink here is not a manifest dev-bot wrote: `>` and the checks below
    # would follow it, and the write could land outside the project.
    if [[ -L "${target}" ]]; then
      _warn "${group}: ${harness_dir}/${group}.mcp.json is a symlink — leaving it alone"
      continue
    fi

    if [[ -e "${target}" ]]; then
      if _devbot_runtime_group_owned "${owned}" "${group}"; then
        # The fingerprint answers "is it still the file we wrote?".
        recorded_fp="$(_devbot_runtime_group_fingerprint "${owned}" "${group}" || true)"
        if [[ -n "${recorded_fp}" && "${recorded_fp}" != "$(_devbot_file_fingerprint "${target}")" ]]; then
          _warn "${group}: ${harness_dir}/${group}.mcp.json changed since dev-bot wrote it — leaving it alone"
          continue
        fi
      elif [[ -z "${want}" || "$(cat "${target}")" != "${want}" ]]; then
        # No record and not what we would write: someone else's file.
        _warn "${group}: ${harness_dir}/${group}.mcp.json is not dev-bot's — leaving it alone"
        continue
      fi
      # Byte-identical to our output: adopt it. This is how a record lost to an
      # older dev-bot (or another harness) is reclaimed without a warning.
    fi

    if [[ -z "${want}" ]]; then
      rm -f "${target}"
      current+=("${group}")
      continue
    fi
    printf '%s\n' "${want}" > "${target}"
    current+=("${group}")
  done

  # Retire what an earlier apply generated and this one did not.
  if [[ -f "${owned}" ]]; then
    local recorded target now manifest_keys retired_keys retired_key
    while IFS=$'\t' read -r previous recorded recorded_keys; do
      [[ -n "${previous}" ]] || continue
      keep=0
      for a in ${current[@]+"${current[@]}"}; do
        [[ "${a}" == "${previous}" ]] && keep=1
      done
      [[ "${keep}" -eq 1 ]] && continue
      target="${project_dir}/${harness_dir}/${previous}.mcp.json"
      if [[ -L "${target}" ]]; then
        _warn "${previous}: ${harness_dir}/${previous}.mcp.json is a symlink — leaving it alone"
        continue
      fi
      if [[ -e "${target}" ]]; then
        # The record names the content dev-bot wrote: anything else is someone
        # else's file now, and this pass drops the claim to it either way.
        now="$(_devbot_file_fingerprint "${target}")"
        if [[ -z "${recorded}" || "${recorded}" != "${now}" ]]; then
          _warn "${previous}: ${harness_dir}/${previous}.mcp.json is no longer dev-bot's — leaving it alone"
          continue
        fi
      fi
      # The registered key(s): recorded at write time, because a group may
      # publish a server under a different key (k8s publishes `kctl-<key>`
      # from `k8s-<cluster>.mcp.json`) and the manifest can already be gone
      # when the group is retired. Older records carry no keys; the manifest,
      # then the group name, stay the fallbacks.
      retired_keys="${previous}"
      if [[ -n "${recorded_keys:-}" ]]; then
        retired_keys="$(printf '%s' "${recorded_keys}" | tr ',' '\n')"
      elif [[ -f "${target}" ]]; then
        manifest_keys="$(jq -r 'keys[]' "${target}" 2>/dev/null || true)"
        [[ -n "${manifest_keys}" ]] && retired_keys="${manifest_keys}"
      fi
      rm -f "${target}"
      # opencode merges manifests into opencode.jsonc insert-only.
      if [[ "${harness_dir}" == ".opencode" && -f "${remove_key}" ]]; then
        while IFS= read -r retired_key; do
          [[ -n "${retired_key}" ]] || continue
          python3 "${remove_key}" "${project_dir}/opencode.jsonc" "${retired_key}" \
            >/dev/null 2>&1 || true
        done <<< "${retired_keys}"
      fi
    done < "${owned}"
  fi

  # Record exactly what this pass generated: its content fingerprint (so a
  # later retirement can tell our file from one written after it) and the
  # server keys inside it (so retiring works even when the manifest is gone).
  {
    local record_keys
    for a in ${current[@]+"${current[@]}"}; do
      record_keys="$(jq -r '
        (if has("mcpServers") then .mcpServers else . end) | keys | join(",")
      ' "${project_dir}/${harness_dir}/${a}.mcp.json" 2>/dev/null || true)"
      printf '%s\t%s\t%s\n' "${a}" \
        "$(_devbot_file_fingerprint "${project_dir}/${harness_dir}/${a}.mcp.json")" \
        "${record_keys}"
    done
  } | sort -k1,1 > "${owned}.tmp"
  mv "${owned}.tmp" "${owned}"
}

_devbot_link_harness_assets() {
  local project_dir="${1:-}"
  local harness_dir="${2:-}"
  [[ -n "${project_dir}" && -n "${harness_dir}" ]] || return 0

  local root="${DEV_BOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
  local reader="${root}/src/_shared/read_jsonc.py"
  local target_dir="${project_dir}/${harness_dir}"
  [[ -f "${reader}" ]] || return 0

  local disabled
  disabled="$(_devbot_get_disabled_modules "${project_dir}" 2>/dev/null | jq -r '.[]' 2>/dev/null || true)"

  local declared_mcp=" " declared_skills=" "
  local base mod_dir mod_name manifest name path dest existing kind
  local manifests=()
  for base in "${root}/src/tools" "${root}/src/agentic" "${root}/src/harnesses"; do
    [[ -d "${base}" ]] || continue
    for mod_dir in "${base}"/*/; do
      mod_dir="${mod_dir%/}"
      mod_name="${mod_dir##*/}"
      if _devbot_list_has "${mod_name}" "${disabled}"; then
        continue
      fi
      manifest="${mod_dir}/harness-assets.json"
      [[ -f "${manifest}" ]] || continue
      manifests+=("${manifest}")
    done
  done

  # One interpreter reads every manifest: a launch per module dominated this
  # step, and the declarations are what an init links on every project.
  local assets=""
  if [[ ${#manifests[@]} -gt 0 ]]; then
    assets="$(python3 - "${reader%/*}" "${manifests[@]}" <<'PY' 2>/dev/null || true
import json, os, sys

reader_dir, paths = sys.argv[1], sys.argv[2:]
sys.path.insert(0, reader_dir)
from read_jsonc import load_jsonc

for path in paths:
    module_dir = os.path.dirname(os.path.abspath(path))
    # One malformed manifest must not take the batch down with it: an empty
    # declaration list makes the caller prune every link it had declared.
    try:
        data = load_jsonc(path)
        if not isinstance(data, dict):
            continue
        entries = [
            (kind, entry)
            for kind in ("mcp", "skills")
            for entry in (data.get(kind) or [])
            if isinstance(entry, dict)
        ]
    except Exception:
        continue
    for kind, entry in entries:
        name, target = entry.get("name"), entry.get("path")
        # Both fields are joined with a tab: accept only strings, so a
        # malformed entry is skipped rather than raising and taking the whole
        # batch (and every later module's declaration) with it.
        if isinstance(name, str) and isinstance(target, str) and name and target:
            print("\t".join((kind, module_dir, name, target)))
PY
)"
  fi

  while IFS=$'\t' read -r kind mod_dir name path; do
    [[ -n "${kind}" && -n "${mod_dir}" && -n "${name}" && -n "${path}" ]] || continue
    mod_name="${mod_dir##*/}"
    path="${path//\{devbot-root\}/${root}}"
    path="${path//\{module\}/${mod_dir}}"
    [[ "${path}" == /* ]] || path="${mod_dir}/${path}"

    if [[ "${kind}" == "skills" ]]; then
      # Only the opencode family scans .opencode/skills.
      [[ "${harness_dir}" == ".opencode" ]] || continue
      if [[ ! -d "${path}" || -z "$(ls -A "${path}" 2>/dev/null)" ]]; then
        _warn "${mod_name}: skills not found at ${path} — skipping"
        continue
      fi
      mkdir -p "${target_dir}/skills"
      dest="${target_dir}/skills/${name}"
      if [[ -L "${dest}" ]]; then
        existing="$(readlink "${dest}" 2>/dev/null || true)"
        case "${existing}" in
          "${root}"/*) ;;
          *)
            _warn "${harness_dir}/skills/${name} is a symlink outside dev-bot — leaving it alone"
            continue
            ;;
        esac
      elif [[ -e "${dest}" ]]; then
        _warn "${harness_dir}/skills/${name} exists and is not a dev-bot link — leaving it alone"
        continue
      fi
      ln -sfn "${path}" "${dest}"
      declared_skills+="${name} "
      _log "Linked ${harness_dir}/skills/${name} (${mod_name})"
      continue
    fi

    mkdir -p "${target_dir}"
    dest="${target_dir}/${name}"
    if [[ -L "${dest}" ]]; then
      existing="$(readlink "${dest}" 2>/dev/null || true)"
      case "${existing}" in
        "${root}"/*) ;;  # dev-bot's own link — safe to repair
        *)
          _warn "${harness_dir}/${name} is a symlink outside dev-bot — leaving it alone"
          continue
          ;;
      esac
    elif [[ -e "${dest}" ]]; then
      _warn "${harness_dir}/${name} exists and is not a dev-bot link — leaving it alone"
      continue
    fi
    ln -sfn "${path}" "${dest}"
    declared_mcp+="${name} "
    _log "Linked ${harness_dir}/${name} (${mod_name})"
  done <<< "${assets}"

  # Prune: a dev-bot-owned link nothing declares is stale (module disabled, or
  # the asset was renamed). A user's own file is never a symlink into dev-bot.
  local farm_dir
  farm_dir="${project_dir}/$(_devbot_get_project_dir "${project_dir}")/skills"
  _prune_declared_links "${target_dir}" "${declared_mcp}" ""
  _prune_declared_links "${target_dir}/skills" "${declared_skills}" "skills/" "${farm_dir}"
}

# _devbot_link_direct_target <link>
#   What a symlink points at, WITHOUT expanding any symlink in the chain.
#   `readlink -f`/plain `realpath` follow the whole chain, so a link into the
#   skill farm resolves on through to the vendored source and stops looking like
#   what it is (`<devbot_dir>/skills/<entry>`). Ownership tests need the direct
#   target: a link the harness created into the farm must not be mistaken for a
#   stale module asset.
_devbot_link_direct_target() {
  local link="$1" target dir
  target="$(readlink "${link}" 2>/dev/null || true)"
  [[ -n "${target}" ]] || return 0
  [[ "${target}" == /* ]] || target="$(dirname "${link}")/${target}"
  # Normalise `..` without GNU `realpath -m -s` (absent on stock macOS): resolve
  # the target's PARENT physically and append the basename, so a relative target
  # still compares equal to the absolute farm prefix. A missing parent yields the
  # unnormalised target, exactly as before.
  if dir="$(cd "$(dirname "${target}")" 2>/dev/null && pwd -P)"; then
    printf '%s/%s\n' "${dir}" "$(basename "${target}")"
  else
    printf '%s' "${target}"
  fi
}

# _prune_declared_links <dir> <space-delimited declared names> [label-prefix] [owned-prefix]
#   <owned-prefix> names a tree this harness owns and links into (the skill farm).
#   A link whose DIRECT target is inside it is never pruned as a stale asset,
#   even when that target resolves on into dev-bot's vendored sources.
_prune_declared_links() {
  local dir="$1" declared="$2" prefix="${3:-}" owned_prefix="${4:-}"
  [[ -d "${dir}" ]] || return 0
  local root="${DEV_BOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
  local link base_name target resolved direct
  while IFS= read -r -d '' link; do
    base_name="$(basename "${link}")"
    case "${declared}" in *" ${base_name} "*) continue ;; esac
    target="$(readlink "${link}" 2>/dev/null || true)"
    [[ -n "${target}" ]] || continue
    if [[ -n "${owned_prefix}" ]]; then
      direct="$(_devbot_link_direct_target "${link}")"
      [[ -n "${direct}" && "${direct}" == "${owned_prefix}"/* ]] && continue
    fi
    resolved="$(realpath -m "${target}" 2>/dev/null || printf '%s' "${target}")"
    [[ "${resolved}" == "${root}"/* ]] || continue
    rm -f "${link}"
    _ok "Removed stale ${prefix}${base_name}"
  done < <(find "${dir}" -maxdepth 1 -type l -print0 2>/dev/null)
}
