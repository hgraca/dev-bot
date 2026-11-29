#!/usr/bin/env bash
# =============================================================================
# src/harnesses/opencode/init.sh
# Sets up opencode in a project: copies the .opencode/ template directory,
# writes opencode.jsonc from the dist template, creates symlinks for agents,
# commands, skills, tools, and plugins, and removes .gitkeep files.
#
# Usage:
#   init.sh                    # init in current directory
#   init.sh /path/to/project   # init in specified project
# =============================================================================

set -euo pipefail

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./functions.sh
source "${MODULE_DIR}/functions.sh"

# Defaulted BEFORE anything sources _shared through it — a caller that has not
# exported DEV_BOT_ROOT (a clean shell, a test that sources this file) must not
# die on `set -u`.
#
# Located by walking up until src/_shared is found rather than assuming three
# levels: the checkout puts it at src/harnesses/<name>, while a test harness
# plants this script at the root of a fake install. The wrapper above only sets
# DEV_BOT_ROOT as a side effect, which is what made the ordering load-bearing.
if [[ -z "${DEV_BOT_ROOT:-}" ]]; then
  _devbot_root_candidate="${MODULE_DIR}"
  for _devbot_root_hop in 0 1 2 3 4 5; do
    if [[ -f "${_devbot_root_candidate}/src/_shared/functions.sh" ]]; then
      DEV_BOT_ROOT="${_devbot_root_candidate}"
      break
    fi
    _devbot_root_candidate="$(cd "${_devbot_root_candidate}/.." && pwd)"
  done
  unset _devbot_root_candidate _devbot_root_hop
fi
if [[ -z "${DEV_BOT_ROOT:-}" ]]; then
  echo "FATAL: cannot locate the dev-bot root (no src/_shared beside this script); set DEV_BOT_ROOT" >&2
  exit 1
fi
export DEV_BOT_ROOT

PROJECT_DIR="$(cd "${1:-$(pwd)}" && pwd 2>/dev/null || true)"

if [[ -z "${PROJECT_DIR}" || ! -d "${PROJECT_DIR}" ]]; then
  _fatal "directory '${1:-.}' does not exist or cannot be resolved."
  exit 1
fi

# shellcheck source=../_shared/functions.sh
source "${DEV_BOT_ROOT}/src/_shared/functions.sh"

# ── Paths ──────────────────────────────────────────────────────────────────────

OPENCODE_TPL="${MODULE_DIR}/_opencode.tpl"
DIST_CONFIG="${MODULE_DIR}/opencode.dist.jsonc"
DIST_TUI_CONFIG="${MODULE_DIR}/tui.dist.jsonc"
OPENCODE_DIR="${PROJECT_DIR}/.opencode"

# ── Merge .opencode/ template directory ───────────────────────────────────────
_copy_opencode_dir() {
  if [[ ! -d "${OPENCODE_TPL}" ]]; then
    _warn "Template directory not found at ${OPENCODE_TPL}"
    return 1
  fi

  local copied=0
  mkdir -p "${OPENCODE_DIR}"

  while IFS= read -r -d '' src_file; do
    local rel="${src_file#${OPENCODE_TPL}/}"
    local tgt="${OPENCODE_DIR}/${rel}"

    [[ "$(basename "${rel}")" == ".gitkeep" ]] && return

    if [[ -e "${tgt}" ]]; then
      _skip "${rel} already exists"
    else
      mkdir -p "$(dirname "${tgt}")"
      cp -r "${src_file}" "${tgt}"
      _ok "${rel} copied"
      copied=$((copied + 1))
    fi
  done < <(find "${OPENCODE_TPL}" -mindepth 1 -print0 2>/dev/null)

  if [[ ${copied} -eq 0 ]]; then
    _skip "no new files from template"
  fi
}

# ── Remove .gitkeep files ──────────────────────────────────────────────────────
_remove_gitkeep_files() {
  local count=0
  while IFS= read -r -d '' f; do
    rm -f "$f"
    count=$((count + 1))
  done < <(find "${OPENCODE_DIR}" -name '.gitkeep' -type f -print0 2>/dev/null)
  if [[ ${count} -gt 0 ]]; then _ok "Removed ${count} .gitkeep file(s) from .opencode/"; fi
}

# ── Register a plugin spec and record whose it is ─────────────────────────────
# A spec the config already carried is the project's: upserting it is a no-op
# there, and recording it would claim an entry dev-bot never wrote — the same
# mistake the MCP sweep made by trusting a name.
_register_plugin_spec() {
  local config="$1" spec="$2"
  local reader="${DEV_BOT_ROOT}/src/_shared/read_jsonc.py"
  local present=0
  if python3 "${reader}" "${config}" plugin 2>/dev/null | grep -qF "\"${spec}\""; then
    present=1
  fi
  # A write that failed is not a write: the record must never outrun the config.
  _upsert_opencode_plugin "${config}" "${spec}" || return 1
  [[ "${present}" -eq 1 ]] || _devbot_record_managed_entry "${PROJECT_DIR}" plugin "${spec}"
}

# ── Link plugins ───────────────────────────────────────────────────────────────
_link_plugins() {
  local mod_dir="$1"
  local hook_dir="${mod_dir}hooks/opencode"
  [[ ! -d "${hook_dir}" ]] && return
  local mod_name
  mod_name="$(basename "${mod_dir}")"

  while IFS= read -r -d '' plugin_file; do
    local plugin_name
    plugin_name="$(basename "${plugin_file}")"
    local target="${plugin_file}"
    local link="${OPENCODE_DIR}/plugins/${plugin_name}"

    # Test files (bun *.test.ts) are not plugins — symlinking + registering
    # them adds noise and a pointless no-op plugin to the config.
    [[ "${plugin_name}" == *.test.ts ]] && continue

    # Hooks declared with a `plugin` entry in the module's hooks.json manifest
    # are loaded by the on-hooks adapter — symlinking and registering them
    # standalone would double-register them (adapter + direct plugin).
    if [[ -f "${mod_dir}hooks.json" ]] && python3 -c "
import json, os, sys
try:
    manifest = json.load(open(sys.argv[1]))
except Exception:
    sys.exit(1)
name = sys.argv[2]
for h in manifest.get('hooks', []):
    p = h.get('plugin', '')
    if p and os.path.basename(p) == name:
        sys.exit(0)
sys.exit(1)
" "${mod_dir}hooks.json" "${plugin_name}" 2>/dev/null; then
      _skip "plugins/${plugin_name} manifest-driven — skipping standalone registration"
      continue
    fi

    if [[ -L "${link}" ]]; then
      local current
      current="$(readlink "${link}")"
      if [[ "${current}" == "${target}" ]]; then
        _skip "plugins/${plugin_name} already linked"
        _register_plugin_spec "${PROJECT_DIR}/opencode.jsonc" ".opencode/plugins/${plugin_name}"
      else
        rm -f "${link}"
        ln -sf "${target}" "${link}"
        _ok "plugins/${plugin_name} relinked"
        _register_plugin_spec "${PROJECT_DIR}/opencode.jsonc" ".opencode/plugins/${plugin_name}"
      fi
    elif [[ -e "${link}" ]]; then
      _warn "plugins/${plugin_name} exists but is not a symlink"
    else
      mkdir -p "$(dirname "${link}")"
      ln -sf "${target}" "${link}"
      _ok "plugins/${plugin_name} linked"
      _register_plugin_spec "${PROJECT_DIR}/opencode.jsonc" ".opencode/plugins/${plugin_name}"
    fi
  done < <(find "${hook_dir}" -maxdepth 1 -type f -print0 2>/dev/null)
}

# ── Link dev-bot TUI plugins into .opencode/tui-plugins/ ───────────────────────
# Unlike hooks, TUI plugins are NOT auto-discovered: opencode loads them from the
# `plugin` array in tui.json. So this farm plus the entry in tui.dist.jsonc are
# both required. Each entry is a path RELATIVE to .opencode/tui.json, which keeps
# the shipped template portable instead of baking in an install path.
#
# Every name here must also appear in tui.dist.jsonc and required-plugins.jsonc;
# a test asserts the three stay in step.
_TUI_PLUGINS=(pty-monitor tui-defaults provider-ttft herdr-pane-title)

_link_tui_plugins() {
  local name
  for name in "${_TUI_PLUGINS[@]}"; do
    _link_tui_plugin "${name}"
  done
}

_link_tui_plugin() {
  # The symlink and its tui.json entry are one invariant, and up.sh converges
  # the same pair, so both go through the shared helper rather than keeping a
  # second copy of where the link lives. A missing source is reported there and
  # must not abort the remaining plugins.
  _ensure_tui_plugin "${PROJECT_DIR}" "$1" || true
}

# ── Write a runtime JSONC config from a dist template ──────────────────────────
# Usage:  _write_jsonc_from_dist <dist-template> <target-config>
#
# Shared generator for every dist-backed config surface (opencode.jsonc,
# .opencode/tui.json). It is a one-shot seed, never re-applied: an existing
# target is treated as user-owned and left alone.
#
# The template is copied with comments stripped — string-aware, so URLs
# (https://…) survive — and __GPU_ENABLED__ / __DEV_BOT_ROOT__ substituted.
# __GPU_ENABLED__ becomes a qmd-valid value (metal|cuda|vulkan|false); qmd
# 2.8.3 rejects the plain boolean "true". __DEV_BOT_ROOT__ becomes the absolute
# dev-bot install root (e.g. mdctx MCP MDCTX_ROOT/MDCTX_INDEX env). A caller
# that needs those tokens exports them as a VAR=value prefix on the call;
# templates that use none are unaffected.
#
# Only two comments survive this comment strip, so keep template comments to
# full lines.
_write_jsonc_from_dist() {
  local dist="$1"
  local config="$2"
  local name
  name="$(basename "${config}")"

  if [[ -f "${config}" ]]; then
    _skip "${name} already exists"
    return 0
  fi

  if [[ ! -f "${dist}" ]]; then
    _warn "Template not found at ${dist}"
    return 1
  fi

  _info "Writing ${name}..."

  GPU_ENABLED="${GPU_ENABLED:-false}" DEV_BOT_ROOT="${DEV_BOT_ROOT:-}" \
    DIST_CONFIG="${dist}" CONFIG="${config}" python3 - <<'PY'
import os
import tempfile
raw = open(os.environ["DIST_CONFIG"]).read()

out = []
i, n = 0, len(raw)
while i < n:
    if raw[i] == '"':                      # string literal — copy verbatim
        j = i + 1
        while j < n:
            if raw[j] == "\\":
                j += 2
            elif raw[j] == '"':
                j += 1
                break
            else:
                j += 1
        out.append(raw[i:j])
        i = j
        continue
    if raw[i : i + 2] == "//":             # line comment
        j = raw.find("\n", i)
        if j == -1:
            break
        i = j
        continue
    if raw[i : i + 2] == "/*":             # block comment
        j = raw.find("*/", i + 2)
        if j == -1:
            break
        i = j + 2
        continue
    out.append(raw[i])
    i += 1

stripped = "".join(out).replace("__GPU_ENABLED__", os.environ["GPU_ENABLED"]).replace(
    "__DEV_BOT_ROOT__", os.environ.get("DEV_BOT_ROOT", "")
)
# Drop lines left blank by full-line comments; trim trailing whitespace.
lines = [line.rstrip() for line in stripped.splitlines() if line.strip()]
data = "\n".join(lines) + "\n"
# Atomic write (temp + rename) so concurrent reinits can never interleave a
# partially-written config — last writer wins whole-file. The temp prefix is
# derived from the target so the temp file always sits beside it.
fd, tmp = tempfile.mkstemp(
    dir=os.path.dirname(os.environ["CONFIG"]),
    prefix="." + os.path.basename(os.environ["CONFIG"]) + ".",
)
with os.fdopen(fd, "w") as f:
    f.write(data)
# mkstemp creates the temp 0600, and os.replace keeps that mode — so without
# this every generated config (opencode.jsonc, tui.json) lands owner-only while
# the sibling writers ship 0644. Match the umask default so a deliberately
# restrictive environment still gets private files.
umask = os.umask(0)
os.umask(umask)
os.chmod(tmp, 0o644 & ~umask)
os.replace(tmp, os.environ["CONFIG"])
PY
  _ok "${name} written"
}

# ── Write opencode.jsonc from template ─────────────────────────────────────────
# NOTE (audit-54 F3): opencode loads TWO config surfaces — this file
# (opencode.jsonc, dev-bot's managed config: mcp/agent/plugin blocks) and the
# opencode-owned `.opencode/opencode.json` project config it creates/reads on
# first run. Both are loaded and their plugin arrays union.
#
# init never writes the second surface — module plugin registration targets
# opencode.jsonc. reset.sh DOES prune a disabled module's plugin entry from it:
# an entry left there keeps the plugin loaded even after opencode.jsonc is
# pruned, which is exactly the codebase_index_provider flip bug. Otherwise treat
# opencode.jsonc as authoritative for dev-bot wiring.
#
# Its `plugin` array is opencode's SERVER plugin surface; the TUI half is
# generated by _write_tui_config below.
_write_opencode_config() {
  local seeded=0
  [[ -f "${PROJECT_DIR}/opencode.jsonc" ]] || seeded=1
  GPU_ENABLED="$(_qmd_gpu_value)" \
    _write_jsonc_from_dist "${DIST_CONFIG}" "${PROJECT_DIR}/opencode.jsonc"
  [[ "${seeded}" -eq 1 ]] && _record_seeded_declarations "${PROJECT_DIR}/opencode.jsonc" mcp
  return 0
}

# The template is a writer too: a config it seeded is entirely dev-bot's, so an
# entry a module later claims can still be retired when that module is disabled.
# Usage: _record_seeded_declarations <config> <mcp-path...>
_record_seeded_declarations() {
  local reader="${DEV_BOT_ROOT}/src/_shared/read_jsonc.py" config="$1" name
  shift
  [[ -f "${config}" ]] || return 0
  while IFS= read -r name; do
    [[ -n "${name}" ]] || continue
    _devbot_record_managed_entry "${PROJECT_DIR}" plugin "${name}"
  done < <(python3 "${reader}" "${config}" plugin 2>/dev/null | jq -r '.[]?' 2>/dev/null || true)
  while IFS= read -r name; do
    [[ -n "${name}" ]] || continue
    _devbot_record_managed_entry "${PROJECT_DIR}" mcp "${name}"
  done < <(python3 "${reader}" "${config}" "$@" 2>/dev/null | jq -r 'keys[]?' 2>/dev/null || true)
}

# ── Write .opencode/tui.json from template ─────────────────────────────────────
# opencode's TUI plugins load from tui.json, NOT from opencode.jsonc: that
# schema declares no "tui" key and sets additionalProperties:false, so a TUI
# plugin listed there makes opencode refuse to start. The two plugin lists are
# generated from two separate templates and must never be merged into one.
_write_tui_config() {
  _write_jsonc_from_dist "${DIST_TUI_CONFIG}" "${OPENCODE_DIR}/tui.json"
}

# ── Reconcile dev-bot's REQUIRED plugins into an already-seeded config ────────
# _write_*_config are seed-once (skip-if-exists), so a plugin entry ADDED to a
# dist after a project was first seeded never reaches that project. That is not
# theoretical: opencode-pty is required by the PTY monitor TUI plugin, and every
# project seeded before it was added ended up with the TUI half wired and the
# server half missing — the panel shows "server unavailable" and the real cause
# (a command that does not exist) is invisible.
#
# Scope is deliberately narrow: only the plugins dev-bot's OWN features depend on
# (required-plugins.jsonc), never the dist's full plugin array. Convenience
# plugins ship to NEW projects, but an existing project's plugin choices are the
# user's and are left exactly as set.
#
# Usage: _ensure_required_plugins <surface: server|tui> <target-config>
_ensure_required_plugins() {
  local surface="$1"
  local config="$2"
  local manifest="${MODULE_DIR}/required-plugins.jsonc"
  local reader="${DEV_BOT_ROOT}/src/_shared/read_jsonc.py"

  [[ -f "${manifest}" && -f "${config}" && -f "${reader}" ]] || return 0

  local spec
  while IFS= read -r spec; do
    [[ -n "${spec}" ]] || continue
    # Pre-check against the plugin array only (a whole-file grep would match
    # comments or other sections and then report a phantom addition).
    if python3 "${reader}" "${config}" plugin 2>/dev/null | grep -qF "\"${spec}\""; then
      continue
    fi
    # A local ./tui-plugins/<name> entry names a directory in the PROJECT. When
    # that path exists but is not the link dev-bot would create, the user owns
    # it and naming it here would make opencode load their directory as this
    # plugin — the same refusal _ensure_tui_plugin makes.
    if [[ "${spec}" == ./tui-plugins/*/index.ts ]]; then
      local plugin_name="${spec#./tui-plugins/}"
      plugin_name="${plugin_name%/index.ts}"
      local owned="${config%/.opencode/*}/.opencode/tui-plugins/${plugin_name}"
      if [[ -e "${owned}" && ! -L "${owned}" ]]; then
        _warn "$(basename "${config}"): ${plugin_name} is a real directory, not a dev-bot link — not naming it in tui.json"
        continue
      fi
    fi
    if ! _upsert_opencode_plugin "${config}" "${spec}"; then
      _warn "$(basename "${config}"): could not add '${spec}'"
      continue
    fi
    if [[ "${surface}" == "server" ]]; then
      _devbot_record_managed_entry "${PROJECT_DIR}" plugin "${spec}"
    fi
    _ok "$(basename "${config}"): added '${spec}' (required by dev-bot, absent from an existing config)"
  done < <(
    python3 "${reader}" "${manifest}" "${surface}" 2>/dev/null |
      python3 -c 'import json,sys
try: data = json.load(sys.stdin)
except Exception: sys.exit(0)
print("\n".join(item for item in data if isinstance(item, str)))' 2>/dev/null
  )
}

_link_plugins_modules() {
  # Resolve disabled modules
  local disabled_raw
  disabled_raw=$(_devbot_get_disabled_modules "${PROJECT_DIR}")
  local disabled_modules
  disabled_modules=$(echo "${disabled_raw}" | jq -r '.[]' 2>/dev/null || true)

  for mod_dir in "${DEV_BOT_ROOT}/src/agentic/"*/; do
    local mod_name
    mod_name="$(basename "${mod_dir}")"

    # Skip ENTIRE module if disabled — no symlinks created
    if echo "${disabled_modules}" | grep -Fxq "${mod_name}" 2>/dev/null; then
      _skip "${mod_name}: disabled per config — skipping"
      continue
    fi

    _link_plugins "${mod_dir}"
  done
}

# ── Register module-declared plugins (plugin.opencode.json) ─────────────────
# Reads each module's plugin.opencode.json (a JSON array of plugin names) and
# registers them in the opencode.jsonc "plugin" array. Modules declare; the
# harness applies — keeping module init.sh harness-agnostic.
_link_module_plugins() {
  local disabled_raw
  disabled_raw=$(_devbot_get_disabled_modules "${PROJECT_DIR}")
  local disabled_modules
  disabled_modules=$(echo "${disabled_raw}" | jq -r '.[]' 2>/dev/null || true)

  for mod_dir in "${DEV_BOT_ROOT}/src/agentic/"*/; do
    local mod_name
    mod_name="$(basename "${mod_dir}")"

    if echo "${disabled_modules}" | grep -Fxq "${mod_name}" 2>/dev/null; then
      continue
    fi

    local plugin_file="${mod_dir}/plugin.opencode.json"
    [[ -f "${plugin_file}" ]] || continue

    while IFS= read -r plugin; do
      [[ -z "${plugin}" ]] && continue
      _register_plugin_spec "${PROJECT_DIR}/opencode.jsonc" "${plugin}"
    done < <(jq -r '.[]' "${plugin_file}" 2>/dev/null)
  done
}

# ── Register dynamic MCP manifests written by module inits (e.g. jetbrains) ──
# Module inits emit .opencode/<name>.mcp.json (a {key: def} object) instead of
# editing opencode.jsonc directly — this harness step applies them. A def that
# changed since it was registered replaces the stale entry, so a release can
# change what a module emits and existing configs pick it up on reinit.
_register_dynamic_mcps() {
  local merge_script="${DEV_BOT_ROOT}/src/_shared/merge_mcp_jsonc.py"
  local reader="${DEV_BOT_ROOT}/src/_shared/read_jsonc.py"
  local remove_script="${DEV_BOT_ROOT}/src/_shared/remove_mcp_key.py"
  [[ -f "${merge_script}" ]] || return 0

  # A disabled module's init did not run, so any manifest it still owns is
  # stale — registering it would resurrect a server the user turned off. The
  # manifest itself is pruned by reset.sh; this gate also covers init called
  # without a preceding reset.
  local disabled_names
  disabled_names=$(_devbot_get_disabled_modules "${PROJECT_DIR}" 2>/dev/null \
    | jq -r '.[]' 2>/dev/null || true)

  local manifest key def
  for manifest in "${PROJECT_DIR}/.opencode/"*.mcp.json; do
    [[ -f "${manifest}" ]] || continue

    if _devbot_manifest_owner_disabled "$(basename "${manifest}")" "${disabled_names}"; then
      _skip "$(basename "${manifest}"): owning module disabled — not registering"
      continue
    fi

    key=$(jq -r 'keys[0]' "${manifest}" 2>/dev/null || true)
    [[ -z "${key}" || "${key}" == "null" ]] && continue
    def=$(jq -c --arg k "${key}" '.[$k]' "${manifest}" 2>/dev/null || true)
    [[ -z "${def}" || "${def}" == "null" ]] && continue

    # merge_mcp_jsonc.py is insert-only (SKIP_EXISTS), so a module that changes
    # the def it emits — e.g. flipping `enabled` — could never reach an already
    # registered config: the change would be fresh-install-only. A dynamic entry
    # is machine-generated, not user-owned, so replace it when it differs.
    # Compared key-order-insensitively (jq -S): a matching def must not be
    # touched, since a removal re-appends the entry and reorders the mcp map.
    local existing="" def_cmp existing_cmp inserts=1
    if [[ -f "${remove_script}" ]]; then
      existing=$(python3 "${reader}" "${PROJECT_DIR}/opencode.jsonc" mcp 2>/dev/null \
        | jq -Sc --arg k "${key}" '.[$k] // empty' 2>/dev/null || true)
      if [[ -n "${existing}" ]]; then
        # The name is already in the config: only a successful replace below
        # makes the merge insert again.
        inserts=0
        # `enabled` is user-owned where the module has adopted the field: carry
        # the config's value onto the def so an emitted default cannot undo the
        # user's choice, and compare without it. A def that does NOT declare
        # `enabled` is compared whole, so a legacy key on the entry is still
        # treated as stale.
        if [[ "$(jq -r 'has("enabled")' <<<"${existing}" 2>/dev/null)" == "true" ]] \
          && [[ "$(jq -r 'has("enabled")' <<<"${def}" 2>/dev/null)" == "true" ]]; then
          def=$(jq -c --argjson e "$(jq -c .enabled <<<"${existing}")" \
            '. + {enabled: $e}' <<<"${def}" 2>/dev/null || printf '%s' "${def}")
          existing_cmp=$(jq -Sc 'del(.enabled)' <<<"${existing}" 2>/dev/null || true)
          def_cmp=$(jq -Sc 'del(.enabled)' <<<"${def}" 2>/dev/null || true)
        else
          existing_cmp=$(jq -Sc . <<<"${existing}" 2>/dev/null || true)
          def_cmp=$(jq -Sc . <<<"${def}" 2>/dev/null || true)
        fi
        if [[ "${existing_cmp}" != "${def_cmp}" ]]; then
          if python3 "${remove_script}" "${PROJECT_DIR}/opencode.jsonc" "${key}" >/dev/null 2>&1; then
            inserts=1
          fi
        fi
      fi
    fi

    # Record only what this run inserts: merge exits 0 on a name it skipped, and
    # claiming an entry dev-bot did not write is the defect the record prevents.
    if python3 "${merge_script}" "${PROJECT_DIR}/opencode.jsonc" "${key}" "${def}" >/dev/null 2>&1; then
      if [[ "${inserts}" -eq 1 ]]; then
        _devbot_record_managed_entry "${PROJECT_DIR}" mcp "${key}"
      fi
      _ok "Registered dynamic MCP '${key}' from $(basename "${manifest}")"
    fi
  done
}

# ── Retire the opencode-v2 harness's plugin packages ────────────────────
# The v2 adapter links its plugins as directory packages under .opencode/plugins/
# (`<name>/index.ts` shims that re-export dev-bot modules), which this harness
# never registers — it links `.ts` files instead. Leaving them behind would keep
# the v2 PTY extension — the one thing that needs `bun-pty` — installed on a v1
# host, so the incoming harness cleans up: the outgoing one's reset is skipped by
# design (see "Directory ownership" in the v2 docs).
_V2_SHIM_MARKER="// dev-bot: generated opencode-v2 plugin shim (do not edit)"

_sweep_v2_plugin_dirs() {
  local plugins_dir="${OPENCODE_DIR}/plugins"
  [[ -d "${plugins_dir}" ]] || return 0

  local removed=0 dir name
  for dir in "${plugins_dir}"/*/; do
    [[ -d "${dir}" ]] || continue
    # A symlink is a pointer, not a package: removing through it would delete
    # whatever it names.
    [[ -L "${dir%/}" ]] && continue
    [[ -L "${dir}index.ts" ]] && continue
    grep -qF "${_V2_SHIM_MARKER}" "${dir}index.ts" 2>/dev/null || continue
    name="$(basename "${dir}")"
    rm -r -f "${dir}"
    removed=$((removed + 1))
    # Only the PTY extension declared bun-pty, and it is gone now: retire the
    # dependency here, where the evidence is, rather than from a flag that only
    # survives when these two run in the same shell.
    if [[ "${name}" == "pty" ]]; then _retire_v2_pty_dependency; fi
  done

  if [[ ${removed} -gt 0 ]]; then
    _ok "Retired ${removed} opencode-v2 plugin package(s)"
  fi
}

# The v2 PTY extension is what declares `bun-pty` in .opencode/package.json. Once
# its package is gone the dependency is dead weight, and a host that installs the
# config directory's dependencies on start would fetch it again.
#
# Called only from _sweep_v2_plugin_dirs, once the v2 PTY package it describes is
# gone. .opencode/package.json is seeded once and then the project's own, so the
# entry is dropped only when the harness's own ownership record names it — a
# dependency the project declared is never touched.
_retire_v2_pty_dependency() {
  local manifest="${OPENCODE_DIR}/package.json"
  [[ -f "${manifest}" ]] || return 0

  local owned="${OPENCODE_DIR}/.devbot-managed-deps"
  grep -qxF "bun-pty" "${owned}" 2>/dev/null || return 0

  local dropped
  dropped="$(python3 - "${manifest}" <<'PYEOF'
import json, sys
path = sys.argv[1]
try:
    with open(path) as f:
        data = json.load(f)
except Exception:
    sys.exit(0)
deps = data.get("dependencies")
if not isinstance(deps, dict) or "bun-pty" not in deps:
    sys.exit(0)
del deps["bun-pty"]
with open(path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
print("bun-pty")
PYEOF
)"

  if [[ -n "${dropped}" ]]; then
    # The record shrinks with the dependency; an empty file would only invite a
    # later run to re-read it.
    if grep -vxF "bun-pty" "${owned}" > "${owned}.tmp" 2>/dev/null; then :; fi
    if [[ -s "${owned}.tmp" ]]; then mv "${owned}.tmp" "${owned}"; else rm -f "${owned}" "${owned}.tmp"; fi
    _ok "Dropped ${dropped} from .opencode/package.json — only the v2 PTY extension used it"
  fi
}

# ── Link the harness module's own hooks (generic adapter + any hand-written) ──
_link_harness_hooks() {
  local hook_dir="${MODULE_DIR}/hooks"
  [[ -d "${hook_dir}" ]] || return

  while IFS= read -r -d '' hook_file; do
    local hook_name
    hook_name="$(basename "${hook_file}")"
    [[ "${hook_name}" == *.ts ]] || continue

    # Test files (bun *.test.ts) are not plugins — never link or register them.
    [[ "${hook_name}" == *.test.ts ]] && continue

    local link="${OPENCODE_DIR}/plugins/${hook_name}"
    if [[ -L "${link}" ]]; then
      _skip "plugins/${hook_name} already linked"
    elif [[ -e "${link}" ]]; then
      _warn "plugins/${hook_name} exists but is not a symlink"
    else
      mkdir -p "$(dirname "${link}")"
      ln -sf "${hook_file}" "${link}"
      _ok "plugins/${hook_name} linked"
    fi
    _register_plugin_spec "${PROJECT_DIR}/opencode.jsonc" ".opencode/plugins/${hook_name}"
  done < <(find "${hook_dir}" -maxdepth 1 -type f -name '*.ts' -print0 2>/dev/null)
}

# ── Reconcile watcher.ignore with the actual plugin set ──────────────────────
# Removes stale .opencode/plugins/* entries (plugins since consolidated behind
# the on-hooks dispatcher) so the ignore list no longer references missing files.
_reconcile_watcher_ignore() {
  local config="${PROJECT_DIR}/opencode.jsonc"
  [[ -f "${config}" ]] || return 0

  local removed
  removed=$(CONFIG_PATH="${config}" PROJECT_ROOT="${PROJECT_DIR}" python3 - <<'PY' 2>/dev/null
import os, re
config = os.environ["CONFIG_PATH"]
project = os.environ["PROJECT_ROOT"]
with open(config) as f:
    lines = f.readlines()
removed = 0
out = []
for line in lines:
    m = re.match(r'^(\s*)"(\.opencode/plugins/[^"]+)"\s*,?\s*$', line)
    if m and not os.path.exists(os.path.join(project, m.group(2))):
        removed += 1
        continue
    out.append(line)
if removed:
    with open(config, "w") as f:
        f.writelines(out)
print(removed)
PY
  )

  if [[ -n "${removed}" && "${removed}" -gt 0 ]]; then
    _ok "Removed ${removed} stale watcher.ignore plugin entrie(s)"
  fi
}

# ── Reconcile external_directory: enforce deny-first with /tmp/** allowed ────
# The pre-approved scratch dir /tmp/opencode is denied by "*": "deny" unless an
# explicit recursive /tmp/** allow entry exists (a single-level "/tmp/*" glob
# does NOT match nested paths like /tmp/opencode/file.txt). Rule evaluation is
# last-match-wins: a specific allow placed BEFORE the catch-all "*" deny is
# shadowed (audit-22 FAIL — /tmp/** was unreachable despite being allow-listed).
# So the catch-all must come FIRST and every specific allow after it. Older
# configs have the single-level form or the allow-before-deny order — migrate
# both; add fresh if absent.
_reconcile_external_directory() {
  local config="${PROJECT_DIR}/opencode.jsonc"
  [[ -f "${config}" ]] || return 0

  # The rebuild lives in a testable helper: the former inline version emitted
  # the block without a leading/trailing newline, gluing the braces to the
  # first/last entry (audit-65 FAIL-1), which then defeated
  # upsert_opencode_permission.py's close-finder.
  local added rc=0
  added="$(python3 "${DEV_BOT_ROOT}/src/_shared/reconcile_external_directory.py" \
    "${config}" 2>/dev/null)" || rc=$?

  if [[ "${added}" == "1" ]]; then
    _ok "external_directory reconciled: deny-first, /tmp/**, opencode log + config allowed"
  elif (( rc != 0 )); then
    _warn "external_directory reconcile failed (${config}) — the dev-bot install grant may be missing"
  fi
}

# ── Default agent ─────────────────────────────────────────────────────────────
# The agent is no longer forced at launch (start.sh). If the project's
# opencode.jsonc does not have devbot as `default_agent`, ask the user whether
# to set it — never change an existing choice silently. Non-interactive runs
# (SKIP_CONFIRM=1 or no TTY) leave the config untouched.
_ensure_default_agent() {
  local config="${PROJECT_DIR}/opencode.jsonc"
  [[ -f "${config}" ]] || return 0

  # The dist template is seed-once, so an install seeded before the agents were
  # renamed keeps CamelCase keys that no agent answers to.
  local reconciled
  reconciled="$(python3 "${DEV_BOT_ROOT}/src/_shared/reconcile_agent_names.py" \
    "${config}" opencode || true)"
  if [[ -n "${reconciled}" ]]; then
    _ok "reconciled legacy agent names: ${reconciled//$'\n'/, }"
  fi

  local reader="${DEV_BOT_ROOT}/src/_shared/read_jsonc.py"
  local current
  current="$(python3 "${reader}" "${config}" default_agent 2>/dev/null || true)"

  if [[ -n "${current}" && "${current}" == "devbot" ]]; then
    _skip "default agent is devbot"
    return 0
  fi

  if [[ "${SKIP_CONFIRM:-0}" == "1" || ! -t 0 ]]; then
    _skip "default agent is '${current:-unset}' — leaving as-is (non-interactive)"
    return 0
  fi

  echo -n "  Default agent is '${current:-unset}'. Set devbot as the default agent? [y/N] "
  local answer
  read -r answer
  if [[ ! "${answer}" =~ ^[yY](es)?$ ]]; then
    _info "Leaving default agent as '${current:-unset}'."
    return 0
  fi

  CONFIG_PATH="${config}" python3 - <<'PY'
import os, re
config = os.environ["CONFIG_PATH"]
with open(config) as f:
    text = f.read()
if re.search(r'"default_agent"\s*:', text):
    text = re.sub(r'("default_agent"\s*:\s*)"[^"]*"', r'\1"devbot"', text, count=1)
else:
    text = text.replace("{", '{\n    "default_agent": "devbot",', 1)
with open(config, "w") as f:
    f.write(text)
PY
  _ok "default agent set to devbot"
}

# ── Ensure a non-empty AGENTS.md (referenced in dist instructions) ────────────
# The dist's opencode.jsonc template lists "AGENTS.md" in `instructions`, so
# opencode expects the file. A missing or 0-byte AGENTS.md is a stale-looking
# artifact (audit-28 NOTE-2): write a pointer to the always-on memory vault
# when the file is absent or empty. A user-populated AGENTS.md is never
# touched.
_ensure_agents_md() {
  local project_dir="${1:-${PROJECT_DIR:-$(pwd)}}"
  local agents_md="${project_dir}/AGENTS.md"
  local devbot_dir
  devbot_dir="$(_devbot_get_project_dir "${project_dir}")"

  if [[ -f "${agents_md}" && -s "${agents_md}" ]]; then
    _skip "AGENTS.md already populated"
    return 0
  fi

  cat > "${agents_md}" <<EOF
# Agent Instructions

Always-on context lives in the memory vault:
${devbot_dir}/memory/active/**/*.md
EOF
  _ok "Wrote AGENTS.md pointer to ${devbot_dir}/memory/active/"
}

# ── Delegate .opencode/* artifact dirs to devbot_dir/ ─────────────────────────
# opencode auto-discovers skills from .agents/skills directly, so delegating
# .opencode/skills → .agents/skills causes duplicate skill-name warnings. With
# the default .agents devbot dir, migrate user custom skills into
# .agents/skills WITHOUT the delegation symlink (they are still discovered via
# .agents/skills); with a custom devbot_dir, full delegation applies.
_delegate_harness_dirs() {
  local delegate_types="agents commands skills tools"
  if [[ "$(_devbot_get_project_dir "${PROJECT_DIR}")" == ".agents" ]]; then
    delegate_types="agents commands tools"
    _harness_delegate_type "${OPENCODE_DIR}" "${PROJECT_DIR}" "skills" "true"
  fi
  _harness_delegate_to_agents "${OPENCODE_DIR}" "${PROJECT_DIR}" "${delegate_types}"
}

# Stale tool-placed skill copies (graphify-style duplicates a module declares
# via src/agentic/<module>/skills-prune.lst) are pruned from the skills farm in
# _main below via the generic _prune_stale_skill_copies(_shared/functions.sh).

# ── main ───────────────────────────────────────────────────────────────────────
_copy_opencode_dir
_write_opencode_config
_ensure_required_plugins server "${PROJECT_DIR}/opencode.jsonc"
_write_tui_config
_ensure_required_plugins tui "${OPENCODE_DIR}/tui.json"
_ensure_agents_md
_delegate_harness_dirs
# Modules declare their MCP wrapper scripts; the harness links them.
_devbot_link_harness_assets "${PROJECT_DIR}" ".opencode"
_prune_stale_skill_copies "${PROJECT_DIR}/$(_devbot_get_project_dir "${PROJECT_DIR}")/skills"
_sweep_v2_plugin_dirs
_link_plugins_modules
_link_module_plugins
_link_harness_hooks
_link_tui_plugins
_devbot_apply_runtime_mcps "${PROJECT_DIR}"
_register_dynamic_mcps
_reconcile_watcher_ignore
_reconcile_external_directory
_remove_gitkeep_files
_ensure_default_agent
