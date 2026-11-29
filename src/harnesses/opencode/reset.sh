#!/usr/bin/env bash
# =============================================================================
# src/harnesses/opencode/reset.sh
# Removes dev-bot-managed symlinks from .opencode/ and cleans up MCP entries
# from opencode.jsonc. Leaves user-created files and non-devbot symlinks intact.
#
# Usage:
#   reset.sh /path/to/project
# =============================================================================

set -euo pipefail

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./functions.sh
source "${MODULE_DIR}/functions.sh"

PROJECT_DIR="${1:-}"
if [[ -z "${PROJECT_DIR}" || ! -d "${PROJECT_DIR}" ]]; then
  echo "Usage: reset.sh <project_dir>" >&2
  exit 1
fi

# ── Paths ──────────────────────────────────────────────────────────────────────
# Force-calculate DEV_BOT_ROOT from module location — _shared/functions.sh may
# have exported an incorrect value when the script runs standalone (without a
# parent process pre-setting DEV_BOT_ROOT).
DEV_BOT_ROOT="$(cd "${MODULE_DIR}/../../.." && pwd)"
OPENCODE_DIR="${PROJECT_DIR}/.opencode"
# The opencode-owned second config surface. opencode loads it ALONGSIDE the root
# opencode.jsonc and UNIONS their plugin arrays, so a disabled module's plugin
# entry left here stays loaded even after the root config is pruned (see the
# disabled-module prune below).
OPENCODE_PROJECT_CONFIG="${OPENCODE_DIR}/opencode.json"

_header_3 "Opencode Reset"

# ── If opencode is not the selected harness, leave it alone ──────────────────
# The user may use opencode independently of dev-bot: .opencode/ and
# opencode.jsonc may be entirely theirs. dev-bot never removes artifacts of a
# harness it is not managing — reinit must not destroy a user's setup.
# NOTE: dev-bot symlinks left while this harness was selected are kept — there
# is no cleanup path while it is unselected. Select it and reinit to clean them.
_disabled_raw="$(_devbot_get_disabled_modules "${PROJECT_DIR}" 2>/dev/null || echo '[]')"
if echo "${_disabled_raw}" | jq -e 'index("opencode") != null' >/dev/null 2>&1; then
  _skip "opencode is not the selected harness — leaving .opencode/ and opencode.jsonc untouched"
  exit 0
fi

# ── Prune RETIRED MCP keys ───────────────────────────────────────────────────
# Deliberately before the .opencode/ guard below: a project can carry a
# dev-bot-managed opencode.jsonc without the symlink farm, and a retired key
# must be shed there too. Independent of the symlink cleanup.
OPENCODE_CONFIG="${PROJECT_DIR}/opencode.jsonc"
REMOVE_MCP_PY="${DEV_BOT_ROOT}/src/_shared/remove_mcp_key.py"
if [[ -f "${OPENCODE_CONFIG}" && -f "${REMOVE_MCP_PY}" ]]; then
  # The remover _devbot_prune_managed_entry calls, once the record agrees.
  _remove_owned_mcp_key() {
    python3 "${REMOVE_MCP_PY}" "${OPENCODE_CONFIG}" "$1" 2>/dev/null
  }

  # A declared name is not an entry the config holds.
  _mcp_key_present() {
    python3 "${DEV_BOT_ROOT}/src/_shared/read_jsonc.py" "${OPENCODE_CONFIG}" "mcp" 2>/dev/null \
      | grep -q "\"$1\""
  }

  # A server key dev-bot renamed or dropped leaves an orphan no other sweep can
  # find: the module's canonical mcp.json no longer declares it, so neither the
  # disabled-module prune below nor init's stale-entry replacement (both keyed
  # on a module's declarations) can locate it.
  #   qmd           — `qmd mcp` removed (qmd is BM25-only, not agent-exposed)
  #   next-devtools — renamed to `react-nextjs-devtools` so the key names the
  #                   framework, matching every other module's server key
  #
  # A retired name is still only a name: a project may run its own server called
  # `qmd`, and an install predating the record carries none. So the record
  # decides, exactly as it does for every other key, and an unrecorded one is
  # reported as residue for the user to remove.
  # A record that cannot be rewritten is a failed reset, not a footnote: the
  # claim it leaves behind is what would delete a project's own entry next time.
  _RECORD_SETTLE_FAILED=0

  # Settle one retired name, whichever state it is in: remove it when the record
  # says dev-bot wrote it and it is still there, drop the record when the entry
  # is gone (a stale claim would delete a project entry later), and report an
  # unrecorded one as residue.
  _settle_retired_key() {
    local key="$1"
    if ! _devbot_managed_entry_is_recorded "${PROJECT_DIR}" mcp "${key}"; then
      _mcp_key_present "${key}" || return 0
      _notice "${key}: left a retired key in place — no record of dev-bot writing it; remove it by hand if it is stale"
      return 0
    fi
    if ! _mcp_key_present "${key}"; then
      _devbot_forget_stale_managed_entry "${PROJECT_DIR}" mcp "${key}" || _RECORD_SETTLE_FAILED=1
      return 0
    fi
    _devbot_prune_managed_entry "${PROJECT_DIR}" mcp "opencode.jsonc" legacy "${key}" \
      _remove_owned_mcp_key "${key}: removed retired MCP key" || _RECORD_SETTLE_FAILED=1
  }

  RETIRED_MCP_KEYS=(qmd next-devtools)
  for retired_key in "${RETIRED_MCP_KEYS[@]}"; do
    _settle_retired_key "${retired_key}"
  done

  # Some retired keys are a FAMILY, not a name: datasources published one server
  # per configured source (`datasources-<source>`) before shortening it to
  # `ds-<source>`, so no fixed list can enumerate what a project holds. The
  # disabled-module prune only sweeps these while datasources is DISABLED —
  # enabled is the common case, and it leaks there forever.
  RETIRED_MCP_KEY_PREFIXES=(datasources-)
  for retired_prefix in "${RETIRED_MCP_KEY_PREFIXES[@]}"; do
    # The record comes first: a key it names but the config no longer holds is
    # invisible to a config-driven sweep, and would stay claimed forever.
    while IFS= read -r retired_key; do
      [[ -n "${retired_key}" ]] || continue
      _settle_retired_key "${retired_key}"
    done < <(
      {
        _devbot_managed_entry_names "${PROJECT_DIR}" mcp
        python3 "${DEV_BOT_ROOT}/src/_shared/read_jsonc.py" "${OPENCODE_CONFIG}" "mcp" 2>/dev/null \
          | jq -r 'keys[]' 2>/dev/null || true
      } | awk -v p="${retired_prefix}" 'index($0, p) == 1' | sort -u
    )
  done

fi

# Both exits report an unsettled record: the claim it leaves would delete a
# project entry on a later reinit.
_fail_on_unsettled_record() {
  [[ "${_RECORD_SETTLE_FAILED:-0}" -eq 1 ]] || return 0
  _warn "the MCP ownership record could not be settled — fix ${PROJECT_DIR}/.opencode/.devbot-managed-mcps before the next reinit"
  exit 1
}

_fail_on_unsettled_record

if [[ ! -d "${OPENCODE_DIR}" ]]; then
  _skip "No .opencode/ directory — nothing to reset"
  exit 0
fi

# ── Remove dev-bot symlinks from .opencode/ subdirs ──────────────────────────
_reset_symlinks_in_dir() {
  local dir="$1"
  [[ -d "${dir}" ]] || return 0

  local removed=0
  while IFS= read -r -d '' link; do
    local target
    target="$(readlink "${link}" 2>/dev/null || true)"
    if [[ -z "${target}" ]]; then
      continue
    fi

    # Resolve relative symlink targets to absolute for comparison
    local link_dir
    link_dir="$(dirname "${link}")"
    local abs_target
    abs_target="$(cd "${link_dir}" 2>/dev/null && cd "${target}" 2>/dev/null && pwd 2>/dev/null || true)"
    if [[ -z "${abs_target}" ]]; then
      local rel_target="${target}"
      [[ "${rel_target}" != /* ]] && rel_target="${link_dir}/${rel_target}"
      abs_target="$(cd -P "$(dirname "${rel_target}")" 2>/dev/null && printf '%s/%s' "$(pwd -P)" "$(basename "${rel_target}")" || true)"
    fi

    # Remove if target is under DEV_BOT_ROOT (dev-bot-managed)
    if [[ "${abs_target}" == "${DEV_BOT_ROOT}"/* ]]; then
      rm -f "${link}"
      removed=$((removed + 1))
    fi
  done < <(find "${dir}" -type l -print0 2>/dev/null)

  if [[ ${removed} -gt 0 ]]; then
    _ok "Removed ${removed} dev-bot symlink(s) from ${dir#"${PROJECT_DIR}/"}"
  fi

  # Also prune broken symlinks (targets that no longer exist)
  local broken=0
  while IFS= read -r -d '' link; do
    if [[ ! -e "${link}" ]]; then
      rm -f "${link}"
      broken=$((broken + 1))
    fi
  done < <(find "${dir}" -type l -print0 2>/dev/null)

  if [[ ${broken} -gt 0 ]]; then
    _ok "Removed ${broken} broken symlink(s) from ${dir#"${PROJECT_DIR}/"}"
  fi

  # Clean up empty directories
  find "${dir}" -type d -empty -delete 2>/dev/null || true
}

# tui-plugins is dev-bot's own TUI plugin farm (init.sh's _link_tui_plugins):
# opencode loads TUI plugins from tui.json's plugin array rather than by
# auto-discovery, so these are symlinks like any other and must be cleaned here.
for subdir in agents commands skills plugins tui-plugins tools; do
  _reset_symlinks_in_dir "${OPENCODE_DIR}/${subdir}"
done

# ── Also clean root-level symlinks in .opencode/ ─────────────────────────────
# Some modules (tools-mcp, graphify) create MCP wrapper symlinks at the root
_reset_symlinks_in_dir "${OPENCODE_DIR}"

# ── Prune MCP entries of DISABLED modules (retired keys are swept above) ────
# A stale entry of an ENABLED module is replaced by init, never dropped here:
# bin/init.sh::_register_module_mcp holds the translated definition and carries
# the entry's `enabled` across the replacement, and a removal would hand the key
# back to the module default and silently switch a working server off.
# What remains this script's job is removal dev-bot owns outright — below.
if [[ -f "${OPENCODE_CONFIG}" ]]; then
  # ── Prune plugin/MCP entries declared by now-DISABLED modules ─────────────
  # Registration into opencode.jsonc is append-only (_upsert_opencode_plugin,
  # merge_mcp_jsonc.py SKIP_EXISTS), so a module that became disabled — e.g.
  # opencodebase-index after a codebase_index_provider flip to codebase-memory —
  # keeps its plugin/MCP entries unless reset drops them. init never re-adds
  # disabled modules, and the ownership record says which entries are dev-bot's
  # to drop: the run is byte-idempotent, a second reset finding the entry gone.
  #
  # A project's own entry under a module's name is left in place with a notice —
  # an entry no record names could be the project's, and deleting it while
  # printing a success line is how one was lost. An install that predates the
  # record carries none, so its entries stay until a reinit records them.
  REMOVE_PLUGIN_PY="${DEV_BOT_ROOT}/src/_shared/remove_plugin_entry.py"

  # Dev-bot writes opencode.jsonc only; `.opencode/opencode.json` is opencode's
  # own project config, so an entry there is never dev-bot's to delete.
  # Usage: _prune_plugin_entry <plugin-name> <module-name>
  _prune_plugin_entry() {
    local plugin_name="$1" module_name="$2"
    if ! _config_has_plugin "${OPENCODE_CONFIG}" "${plugin_name}"; then
      _devbot_forget_stale_managed_entry "${PROJECT_DIR}" plugin "${plugin_name}"
      if _config_has_plugin "${OPENCODE_PROJECT_CONFIG}" "${plugin_name}"; then
        _notice "${module_name}: left plugin '${plugin_name}' in .opencode/opencode.json in place — dev-bot did not register it"
      fi
      return 0
    fi
    if ! _devbot_managed_entry_is_recorded "${PROJECT_DIR}" plugin "${plugin_name}"; then
      _notice "${module_name}: left plugin '${plugin_name}' in opencode.jsonc in place — dev-bot did not register it"
      return 0
    fi
    _devbot_prune_managed_entry "${PROJECT_DIR}" plugin "opencode.jsonc" "${module_name}" \
      "${plugin_name}" _remove_plugin_entry || _RECORD_SETTLE_FAILED=1
  }

  _remove_plugin_entry() {
    python3 "${REMOVE_PLUGIN_PY}" "${OPENCODE_CONFIG}" "$1" 2>/dev/null
  }

  _config_has_plugin() {
    [[ -f "$1" ]] || return 1
    python3 "${DEV_BOT_ROOT}/src/_shared/read_jsonc.py" "$1" "plugin" 2>/dev/null \
      | grep -q "\"$2\""
  }

  # Only modules that WRITE <name>.mcp.json under .opencode/ own these keys.
  # A harness that merely CONSUMES .mcp.json (claudecode rewrites the aggregate
  # one) must not be listed: disabling it would delete a user's same-named entry.
  # A module that ships mcp.dynamic.json is a producer too, whatever its name:
  # its servers' keys need not be named after it (k8s writes kctl-<key>).
  _is_dynamic_manifest_producer() {
    case "$1" in
      aws|datasources|jetbrains|netsuite) return 0 ;;
    esac
    [[ -f "$2/mcp.dynamic.json" ]]
  }

  # Parse the disabled set once (module names the registration loops skip).
  disabled_name=""
  while IFS= read -r disabled_name; do
    [[ -n "${disabled_name}" ]] || continue

    # Locate the module dir in the bases that register into opencode.jsonc
    # (tools/agentic declare the canonical mcp.json + plugin.opencode.json;
    # harnesses only plugin.opencode.json — external modules never register
    # here).
    mod_dir=""
    base_dir=""
    for base_dir in "${DEV_BOT_ROOT}/src/agentic" "${DEV_BOT_ROOT}/src/tools" "${DEV_BOT_ROOT}/src/harnesses"; do
      if [[ -d "${base_dir}/${disabled_name}" ]]; then
        mod_dir="${base_dir}/${disabled_name}"
        break
      fi
    done
    [[ -n "${mod_dir}" ]] || continue

    # Plugin array entries (plugin.opencode.json = ["name", ...]).
    # opencode loads TWO config surfaces and UNIONS their plugin arrays: the root
    # opencode.jsonc dev-bot manages, and the opencode-owned
    # .opencode/opencode.json. A disabled module's entry left on the second
    # surface keeps its plugin loaded even after the root config is pruned — the
    # exact shape of a codebase_index_provider flip — so BOTH are pruned.
    #
    # TUI plugins are separate: no module declares one today, so
    # .opencode/tui.json has nothing to prune; the day one does it needs a
    # plugin.tui.json manifest and a matching prune here (see init.sh's
    # _write_tui_config for why the two plugin surfaces must stay in separate
    # files).
    if [[ -f "${mod_dir}/plugin.opencode.json" && -f "${REMOVE_PLUGIN_PY}" ]]; then
      while IFS= read -r plugin_name; do
        [[ -n "${plugin_name}" ]] || continue
        _prune_plugin_entry "${plugin_name}" "${disabled_name}"
      done < <(jq -r '.[]' "${mod_dir}/plugin.opencode.json" 2>/dev/null)
    fi

    # MCP keys (canonical mcp.json = { "mcp": { "key": {...} } }). Only a key
    # the ownership record names is removed; anything else is the project's own
    # and stays, with a notice.
    if [[ -f "${mod_dir}/mcp.json" && -f "${REMOVE_MCP_PY}" ]]; then
      mcp_key_name=""
      while IFS= read -r mcp_key_name; do
        [[ -n "${mcp_key_name}" ]] || continue
        if ! _mcp_key_present "${mcp_key_name}"; then
          _devbot_forget_stale_managed_entry "${PROJECT_DIR}" mcp "${mcp_key_name}"
          continue
        fi
        _devbot_prune_managed_entry "${PROJECT_DIR}" mcp "opencode.jsonc" "${disabled_name}" \
          "${mcp_key_name}" _remove_owned_mcp_key || _RECORD_SETTLE_FAILED=1
      done < <(python3 -c "
import json
with open('${mod_dir}/mcp.json') as f:
    data = json.load(f)
for k in data.get('mcp', {}):
    if not k.startswith('_'):
        print(k)
" 2>/dev/null)
    fi

    # Dynamic runtime manifests (<name>.mcp.json / <name>-*.mcp.json) written
    # by the module's own init and merged append-only by init.sh's
    # _register_dynamic_mcps. They are regular files (not symlinks) and no
    # canonical mcp.json exists to key the prune above on (jetbrains declares
    # none) — so without this a disabled module's server stays registered.
    for dyn_manifest in "${OPENCODE_DIR}/${disabled_name}.mcp.json" "${OPENCODE_DIR}/${disabled_name}-"*.mcp.json; do
      [[ -f "${dyn_manifest}" ]] || continue

      if [[ -f "${REMOVE_MCP_PY}" ]]; then
        while IFS= read -r dyn_key; do
          [[ -n "${dyn_key}" ]] || continue
          if ! _mcp_key_present "${dyn_key}"; then
            _devbot_forget_stale_managed_entry "${PROJECT_DIR}" mcp "${dyn_key}"
            continue
          fi
          _devbot_prune_managed_entry "${PROJECT_DIR}" mcp "opencode.jsonc" "${disabled_name}" \
            "${dyn_key}" _remove_owned_mcp_key || _RECORD_SETTLE_FAILED=1
        done < <(jq -r 'keys[]' "${dyn_manifest}" 2>/dev/null)
      fi

      rm -f "${dyn_manifest}"
      _ok "${disabled_name}: removed $(basename "${dyn_manifest}") (module disabled)"
    done

    # The manifest is a regular file, so it can be gone before this reset runs
    # (a user cleared .opencode/, or the project was re-seeded) while the merged
    # key stays in opencode.jsonc — leaving nothing for the loop above to key
    # on, and a disabled module's server live across every later reinit. A
    # dynamic module declares no canonical mcp.json, and its servers are named
    # after it (<name>, <name>-<detail>) — the same exact-or-hyphen ownership
    # rule _devbot_manifest_owner_disabled applies to the manifest filename — so
    # prune those keys by name.
    # Not every module without a canonical manifest is a dynamic producer:
    # skill-only modules (react, svelte, frontend) and manifest consumers
    # (claudecode) also lack one. Only a known producer owns keys named after it.
    if [[ ! -f "${mod_dir}/mcp.json" && -f "${REMOVE_MCP_PY}" ]] \
      && _is_dynamic_manifest_producer "${disabled_name}" "${mod_dir}"; then
      while IFS= read -r orphan_key; do
        [[ -n "${orphan_key}" ]] || continue
        _devbot_prune_managed_entry "${PROJECT_DIR}" mcp "opencode.jsonc" "${disabled_name}" \
          "${orphan_key}" _remove_owned_mcp_key || _RECORD_SETTLE_FAILED=1
      done < <(
        # The keys this module owns: its own name (a manifest key left by an
        # older naming scheme must still be pruned) plus every server-key prefix
        # it declares in mcp.dynamic.json — datasources wires its sources under
        # `ds-<source>`, not under the module name.
        owned_names="${disabled_name}"
        if [[ -f "${mod_dir}/mcp.dynamic.json" ]]; then
          while IFS= read -r declared_prefix; do
            [[ -n "${declared_prefix}" ]] && owned_names+=$'\n'"${declared_prefix}"
          done < <(jq -r '.prefixes[]?' "${mod_dir}/mcp.dynamic.json" 2>/dev/null || true)
        fi
        # The record joins the config here: a key it claims but the config no
        # longer holds is invisible to a config-only sweep and would keep its
        # claim, which is what would delete a project entry later.
        {
          _devbot_managed_entry_names "${PROJECT_DIR}" mcp
          python3 "${DEV_BOT_ROOT}/src/_shared/read_jsonc.py" "${OPENCODE_CONFIG}" "mcp" 2>/dev/null \
            | jq -r 'keys[]' 2>/dev/null || true
        } | sort -u \
          | jq -Rr --arg names "${owned_names}" '
              ($names | split("\n") | map(select(. != ""))) as $ns
              | . as $k
              | select(any($ns[]; . as $p | $k == $p or ($k | startswith($p + "-"))))
              | $k
            ' 2>/dev/null || true
      )
    fi
  done < <(echo "${_disabled_raw}" | jq -r '.[]' 2>/dev/null || true)
  unset REMOVE_PLUGIN_PY
fi

# ── Reconcile the shipped lsp override into an existing opencode.jsonc ────────
# The dist's lsp block is seed-once (init skips an existing opencode.jsonc), so
# an install seeded before it existed keeps `"lsp": true`. Seed the override only
# when lsp is absent or still the plain `true`; a user's own lsp object is left
# untouched.
if [[ -f "${OPENCODE_CONFIG}" ]]; then
  _lsp_now="$(python3 "${DEV_BOT_ROOT}/src/_shared/read_jsonc.py" "${OPENCODE_CONFIG}" lsp 2>/dev/null || true)"
  if [[ -z "${_lsp_now}" || "${_lsp_now}" == "true" ]]; then
    _lsp_dist="$(python3 "${DEV_BOT_ROOT}/src/_shared/read_jsonc.py" "${MODULE_DIR}/opencode.dist.jsonc" lsp 2>/dev/null || true)"
    if [[ -n "${_lsp_dist}" ]]; then
      _lsp_dist="${_lsp_dist//__DEV_BOT_ROOT__/${DEV_BOT_ROOT}}"
      if python3 "${DEV_BOT_ROOT}/src/_shared/set_jsonc_key.py" "${OPENCODE_CONFIG}" lsp "${_lsp_dist}" >/dev/null 2>&1; then
        _log "Reconciled the php intelephense lsp override into opencode.jsonc"
      fi
    fi
  fi
fi

# Ensure the worktree exclusion is present in an existing lsp override: the dist
# block is seed-once, so an install seeded before it existed keeps the old list.
# Insert only the array item, preserving the rest of the JSONC verbatim.
if [[ -f "${OPENCODE_CONFIG}" ]]; then
  _lsp_result="$(python3 - "${OPENCODE_CONFIG}" "${DEV_BOT_ROOT}/src/_shared" <<'PY'
import os
import re
import sys

path, shared_dir = sys.argv[1], sys.argv[2]
sys.path.insert(0, shared_dir)
from read_jsonc import load_jsonc

ITEM = "**/.agents/worktrees/**"

try:
    cfg = load_jsonc(path)
except Exception:
    sys.exit(0)

lsp = cfg.get("lsp")
if not isinstance(lsp, dict):
    sys.exit(0)
entry = lsp.get("php intelephense")
if not isinstance(entry, dict):
    sys.exit(0)
exclude = entry.get("initialization", {}).get("intelephense", {}).get("files", {}).get("exclude", [])
if not isinstance(exclude, list) or ITEM in exclude:
    sys.exit(0)

raw = open(path).read()


def skip_literal(text, i):
    if text[i] == '"':
        i += 1
        while i < len(text):
            if text[i] == '\\':
                i += 2
                continue
            if text[i] == '"':
                return i + 1
            i += 1
        return i
    if text[i:i + 2] == '//':
        j = text.find('\n', i)
        return len(text) if j == -1 else j
    if text[i:i + 2] == '/*':
        j = text.find('*/', i + 2)
        return len(text) if j == -1 else j + 2
    return i


def value_span(text, start, end, key, opener):
    key_at = text.find(f'"{key}"', start, end)
    if key_at == -1:
        return None
    i = text.find(opener, key_at, end)
    if i == -1:
        return None
    closer = '}' if opener == '{' else ']'
    depth = 0
    j = i
    while j < end:
        ch = text[j]
        if ch == '"' or text[j:j + 2] in ('//', '/*'):
            j = skip_literal(text, j)
            continue
        if ch == opener:
            depth += 1
        elif ch == closer:
            depth -= 1
            if depth == 0:
                return i, j
        j += 1
    return None


span = value_span(raw, 0, len(raw), "lsp", "{")
for key, opener in (
    ("php intelephense", "{"),
    ("initialization", "{"),
    ("intelephense", "{"),
    ("files", "{"),
    ("exclude", "["),
):
    if span is None:
        break
    span = value_span(raw, span[0], span[1], key, opener)
if span is None:
    sys.exit(0)

open_bracket = span[0]
tail = raw[open_bracket + 1:]
lead = re.match(r'\s*', tail).group(0)
first = tail[len(lead):len(lead) + 1]
insert = f'"{ITEM}"' if first == ']' else f'{lead}"{ITEM}",'
raw = raw[: open_bracket + 1] + insert + raw[open_bracket + 1:]

tmp = path + '.devbot-tmp'
with open(tmp, 'w') as handle:
    handle.write(raw)
try:
    load_jsonc(tmp)
except Exception:
    os.remove(tmp)
    sys.exit(1)
os.chmod(tmp, os.stat(path).st_mode)
os.replace(tmp, path)
print('updated')
PY
)"
  if [[ "${_lsp_result}" == "updated" ]]; then
    _log "Added the worktree exclusion to the php intelephense lsp override"
  fi
fi

_fail_on_unsettled_record

_ok "Opencode reset complete"
