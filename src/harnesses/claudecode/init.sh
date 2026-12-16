#!/usr/bin/env bash
# =============================================================================
# src/harnesses/claudecode/init.sh
# Sets up Claude Code in a project: copies the .claude/ template directory,
# writes .claude/settings.local.json from the dist template, creates symlinks
# for agents, commands, skills, tools, and plugins, and removes .gitkeep files.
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

CLAUDE_TPL="${MODULE_DIR}/_claudecode.tpl"
DIST_CONFIG="${MODULE_DIR}/claudecode.dist.json"
CLAUDE_DIR="${PROJECT_DIR}/.claude"

# ── Merge .claude/ template directory ───────────────────────────────────────
_copy_claude_dir() {
  if [[ ! -d "${CLAUDE_TPL}" ]]; then
    _warn "Template directory not found at ${CLAUDE_TPL}"
    return 1
  fi

  local copied=0
  mkdir -p "${CLAUDE_DIR}"

  while IFS= read -r -d '' src_file; do
    local rel="${src_file#${CLAUDE_TPL}/}"
    local tgt="${CLAUDE_DIR}/${rel}"

    [[ "$(basename "${rel}")" == ".gitkeep" ]] && return

    if [[ -e "${tgt}" ]]; then
      _skip "${rel} already exists"
    else
      mkdir -p "$(dirname "${tgt}")"
      cp -r "${src_file}" "${tgt}"
      _ok "${rel} copied"
      copied=$((copied + 1))
    fi
  done < <(find "${CLAUDE_TPL}" -mindepth 1 -print0 2>/dev/null)

  if [[ ${copied} -eq 0 ]]; then
    _skip "no new files from template"
  fi
}

# ── Remove .gitkeep files ────────────────────────────────────────────────────
_remove_gitkeep_files() {
  local count=0
  while IFS= read -r -d '' f; do
    rm -f "$f"
    count=$((count + 1))
  done < <(find "${CLAUDE_DIR}" -name '.gitkeep' -type f -print0 2>/dev/null)
  if [[ ${count} -gt 0 ]]; then _ok "Removed ${count} .gitkeep file(s) from .claude/"; fi
}

# ── Link plugins (shell scripts only) ──────────────────────────────────────
_link_plugins() {
  local mod_dir="$1"
  local hook_dir="${mod_dir}/hooks/claudecode"
  [[ ! -d "${hook_dir}" ]] && return
  local mod_name
  mod_name="$(basename "${mod_dir}")"

  while IFS= read -r -d '' plugin_file; do
    local plugin_name
    plugin_name="$(basename "${plugin_file}")"

    # Only link .sh files (hook .json configs are merged into settings.local.json)
    [[ "${plugin_name}" == *.sh ]] || continue

    local target="${plugin_file}"
    local link="${CLAUDE_DIR}/plugins/${plugin_name}"

    if [[ -L "${link}" ]]; then
      local current
      current="$(readlink "${link}")"
      if [[ "${current}" == "${target}" ]]; then
        _skip "plugins/${plugin_name} already linked"
      else
        rm -f "${link}"
        ln -sf "${target}" "${link}"
        _ok "plugins/${plugin_name} relinked"
      fi
    elif [[ -e "${link}" ]]; then
      _warn "plugins/${plugin_name} exists but is not a symlink"
    else
      mkdir -p "$(dirname "${link}")"
      ln -sf "${target}" "${link}"
      _ok "plugins/${plugin_name} linked"
    fi
  done < <(find "${hook_dir}" -maxdepth 1 -type f -name '*.sh' -print0 2>/dev/null)
}

# ── Wire plugin hooks into settings.local.json ──────────────────────────────
# Reads hooks/claudecode/*.json from each module, merges into settings hooks.
_wire_plugin_hooks() {
  local config="${CLAUDE_DIR}/settings.local.json"
  [[ -f "${config}" ]] || return 0

  local merged=0

  for mod_dir in "${DEV_BOT_ROOT}/src/agentic/"*/; do
    local hook_dir="${mod_dir}/hooks/claudecode"
    [[ -d "${hook_dir}" ]] || continue

    while IFS= read -r -d '' json_file; do
      python3 -c "
import json

with open('${config}') as f:
    settings = json.load(f)
with open('${json_file}') as f:
    new_hooks = json.load(f)

hooks = settings.setdefault('hooks', {})
added = 0

for event, entries in new_hooks.items():
    existing = hooks.setdefault(event, [])
    for entry in entries:
        if entry not in existing:
            existing.append(entry)
            added += 1

if added > 0:
    with open('${config}', 'w') as f:
        json.dump(settings, f, indent=2)
        f.write('\n')
" 2>/dev/null

      local mod_name hook_name
      mod_name="$(basename "$(dirname "$(dirname "${hook_dir}")")")"
      hook_name="$(basename "${json_file}")"
      _ok "plugin hook: ${mod_name}/${hook_name} merged"
      merged=$((merged + 1))
    done < <(find "${hook_dir}" -maxdepth 1 -type f -name '*.json' -print0 2>/dev/null)
  done

  if [[ ${merged} -gt 0 ]]; then
    _ok "${merged} plugin hook(s) merged into .claude/settings.local.json"
  fi
}

# ── Write .claude/settings.local.json from template ──────────────────────────
_write_claude_config() {
  local config="${CLAUDE_DIR}/settings.local.json"

  if [[ -f "${config}" ]]; then
    _skip ".claude/settings.local.json already exists"
    return 0
  fi

  if [[ ! -f "${DIST_CONFIG}" ]]; then
    _warn "Template not found at ${DIST_CONFIG}"
    return 1
  fi

  _info "Writing .claude/settings.local.json..."
  cp "${DIST_CONFIG}" "${config}"
  _ok ".claude/settings.local.json written"
}

# ── Link the harness's own hook scripts into .claude/plugins/ ───────────────
# The generic dispatcher + auto-recover scripts live under the dev-bot repo,
# but Claude Code runs hook commands from the project cwd. Symlinking them into
# .claude/plugins/ (like the opencode harness does for its .ts hooks) makes the
# relative paths in hooks.json resolvable from any project.
_link_harness_hooks() {
  local hook_dir="${MODULE_DIR}/hooks"
  [[ -d "${hook_dir}" ]] || return

  while IFS= read -r -d '' hook_file; do
    local hook_name
    hook_name="$(basename "${hook_file}")"

    local link="${CLAUDE_DIR}/plugins/${hook_name}"
    if [[ -L "${link}" ]]; then
      _skip "plugins/${hook_name} already linked"
    elif [[ -e "${link}" ]]; then
      _warn "plugins/${hook_name} exists but is not a symlink"
    else
      mkdir -p "$(dirname "${link}")"
      ln -sf "${hook_file}" "${link}"
      _ok "plugins/${hook_name} linked"
    fi
  done < <(find "${hook_dir}" -maxdepth 1 -type f \( -name '*.py' -o -name '*.sh' \) -print0 2>/dev/null)
}

# ── Wire the generic harness hooks (hooks.json) into settings.local.json ────
_wire_harness_hooks() {
  local config="${CLAUDE_DIR}/settings.local.json"
  [[ -f "${config}" ]] || return 0

  local harness_hooks="${MODULE_DIR}/hooks.json"
  [[ -f "${harness_hooks}" ]] || return 0

  python3 -c "
import json
with open('${config}') as f:
    settings = json.load(f)
with open('${harness_hooks}') as f:
    new_hooks = json.load(f)
hooks = settings.setdefault('hooks', {})
added = 0
for event, entries in new_hooks.items():
    existing = hooks.setdefault(event, [])
    for entry in entries:
        if entry not in existing:
            existing.append(entry)
            added += 1
if added > 0:
    with open('${config}', 'w') as f:
        json.dump(settings, f, indent=2)
        f.write('\n')
" 2>/dev/null
  _ok "harness generic hooks merged into .claude/settings.local.json"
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
      continue
    fi

    _link_plugins "${mod_dir}"
  done
}

# ── Wire MCP servers from agentic modules ───────────────────────────────────
# Translates each module's canonical mcp.json to the claudecode shape
# (mcp_translate.py) and regenerates .mcp.json from scratch. Skips disabled
# modules (same pattern as _link_modules) and any server a manifest marks
# `enabled: false`: .mcp.json has no per-server on/off, so the server is
# omitted, matching opencode's registered-but-not-started end state.
_wire_mcp() {
  local config="${PROJECT_DIR}/.mcp.json"
  local tmp_servers="/tmp/devbot-claudecode-mcp-$$.json"
  local shared_dir="${DEV_BOT_ROOT}/src/_shared"
  echo '{}' > "${tmp_servers}"

  # Resolve disabled modules
  local disabled_raw
  disabled_raw=$(_devbot_get_disabled_modules "${PROJECT_DIR}")
  local disabled_modules
  disabled_modules=$(echo "${disabled_raw}" | jq -r '.[]' 2>/dev/null || true)

  for mod_dir in "${DEV_BOT_ROOT}/src/agentic/"*/; do
    local mod_name
    mod_name="$(basename "${mod_dir}")"

    # Skip disabled modules
    if echo "${disabled_modules}" | grep -Fxq "${mod_name}" 2>/dev/null; then
      continue
    fi

    local mcp_file="${mod_dir}/mcp.json"
    [[ -f "${mcp_file}" ]] || continue

    # Docker-only MCPs can't run without a docker daemon (e.g. inside a
    # container) — skip the module's MCPs so the client never starts them. A
    # hybrid def (docker with a non-docker fallback its own launcher picks at
    # runtime) is kept; its canonical manifest declares that with
    # `"_hybrid": true`, read by _mcp_declares_hybrid (per-module form — this
    # guard is per-module, unlike opencode's per-server one). No module ships
    # one today; playwright, the last, is now an http gateway. Never key this on
    # the fallback's command text: an earlier grep for one such literal left a
    # hybrid server misclassified as docker-only.
    if grep -q 'docker run' "${mcp_file}" \
      && ! _mcp_declares_hybrid "${mcp_file}" \
      && ! docker info >/dev/null 2>&1; then
      _skip "${mod_name}: MCP needs a docker daemon — skipping registration"
      continue
    fi

    # A canonical manifest marks a server `enabled: false` to ship it wired but
    # not started. `.mcp.json` has no per-server on/off, so a disabled server is
    # omitted entirely — the same end state opencode reaches by not starting it
    # (audit-76: signoz stayed wired enabled here and failed to connect) —
    # unless it lists `claudecode` in `enabled_when_untoggled`, which requests
    # the always-on wiring this client has no switch for.
    local total enabled_count disabled_names
    read -r total enabled_count disabled_names < <(python3 -c '
import sys
sys.path.insert(0, sys.argv[2])
from mcp_translate import enabled_for, load_canonical, server_map
entries = server_map(load_canonical(sys.argv[1]))
enabled = [n for n, e in entries.items() if enabled_for(e, "claudecode")]
disabled = [n for n, e in entries.items() if not enabled_for(e, "claudecode")]
print(len(entries), len(enabled), ",".join(disabled))
' "${mcp_file}" "${shared_dir}" 2>/dev/null || echo "1 1") || true
    total="${total:-1}"; enabled_count="${enabled_count:-1}"
    if [[ "${total}" -eq 0 ]]; then
      _skip "${mod_name}: no MCP servers declared"
      continue
    fi
    if [[ "${enabled_count}" -eq 0 ]]; then
      _skip "${mod_name}: all MCP servers disabled (${disabled_names}) — not wired"
      continue
    fi
    if [[ -n "${disabled_names:-}" ]]; then
      _notice "${mod_name}: disabled server(s) not wired: ${disabled_names}"
    fi

    # Translate the canonical manifest and merge its servers into tmp_servers.
    # __GPU_ENABLED__ / __DEV_BOT_ROOT__ resolve here (the claudecode side now
    # carries the same env as opencode). {env:VAR} values stay unresolved — the
    # translator maps them to Claude Code's native ${VAR} expansion, which the
    # .mcp.json client resolves at launch, so secrets never land in the file.
    local translate_failed=0
    python3 - "${mcp_file}" "${tmp_servers}" "$(_qmd_gpu_value)" "${DEV_BOT_ROOT}" \
      "${shared_dir}" "${PROJECT_DIR}" "$(_devbot_global_config)" <<'PY_EOF' || translate_failed=1
import json
import sys

sys.path.insert(0, sys.argv[5])
from mcp_translate import enabled_for, load_canonical, resolve_vars, server_map, translate

mcp_file, tmp_servers = sys.argv[1], sys.argv[2]
gpu, root = sys.argv[3], sys.argv[4]
project_dir, global_config = sys.argv[6], sys.argv[7]

with open(tmp_servers) as f:
    current = json.load(f)

manifest = load_canonical(mcp_file)
variables = resolve_vars(manifest, project_dir, global_config)
for name, entry in server_map(manifest).items():
    if not enabled_for(entry, "claudecode"):
        continue
    current[name] = translate(
        entry, "claudecode", gpu=gpu, root=root, variables=variables
    )

with open(tmp_servers, "w") as f:
    json.dump(current, f)
PY_EOF
    if [[ ${translate_failed} -eq 1 ]]; then
      _warn "${mod_name}: could not translate ${mcp_file} — skipping registration"
      continue
    fi

    _ok "${mod_name}: MCP registered"
  done

  # Dynamic manifests written by module inits (e.g. jetbrains detects the
  # runtime port). Same mcpServers shape as the claudecode runtime config.
  # A disabled module's init did not run, so a leftover manifest is stale and
  # must not be wired (reset.sh also prunes it).
  for dyn_file in "${PROJECT_DIR}/.claude/"*.mcp.json; do
    [[ -f "${dyn_file}" ]] || continue

    if _devbot_manifest_owner_disabled "$(basename "${dyn_file}")" "${disabled_modules}"; then
      _skip "$(basename "${dyn_file}"): owning module disabled — not wiring"
      continue
    fi

    python3 -c "
import json
with open('${tmp_servers}') as f:
    current = json.load(f)
with open('${dyn_file}') as f:
    new_mcp = json.load(f)
for name, entry in new_mcp.get('mcpServers', {}).items():
    if not entry.get('enabled', True):
        continue
    # `enabled` is dev-bot's wire/don't-wire gate, not a Claude Code field:
    # .mcp.json has no per-server on/off, so carrying the key would only claim a
    # state the client ignores — and an unrecognized key risks the whole file,
    # which Claude Code validates strictly.
    current[name] = {k: v for k, v in entry.items() if k != 'enabled'}
with open('${tmp_servers}', 'w') as f:
    json.dump(current, f)
" 2>/dev/null
  done

  # Validate transport types — Claude Code validates .mcp.json against a strict
  # schema: a single entry with an unrecognized `type` (e.g. "url" or "remote")
  # makes it reject the ENTIRE file, silently dropping every server. Drop invalid
  # entries here and fail loudly so one bad manifest can't silence the rest.
  local invalid_servers
  invalid_servers=$(python3 -c "
import json
with open('${tmp_servers}') as f:
    servers = json.load(f)
valid = {'stdio', 'sse', 'http', 'ws', 'streamable-http'}
dropped = []
for name, entry in list(servers.items()):
    t = entry.get('type')
    if t is not None and t not in valid:
        dropped.append(name + '\t' + str(t))
        del servers[name]
with open('${tmp_servers}', 'w') as f:
    json.dump(servers, f)
for line in dropped:
    print(line)
" 2>/dev/null)

  if [[ -n "${invalid_servers}" ]]; then
    while IFS=$'\t' read -r bad_name bad_type; do
      [[ -n "${bad_name}" ]] || continue
      _error "MCP server '${bad_name}' has unsupported transport type '${bad_type}'; dropped from .mcp.json. Valid types: stdio, sse, http, ws, streamable-http."
    done <<< "${invalid_servers}"
  fi

  # Write .mcp.json (always — regenerated from scratch, so a config whose
  # servers all disappeared is cleared rather than left stale).
  local server_count
  server_count=$(python3 -c "
import json
with open('${tmp_servers}') as f:
    servers = json.load(f)
with open('${config}', 'w') as f:
    json.dump({'mcpServers': servers}, f, indent=2)
    f.write('\n')
print(len(servers))
" 2>/dev/null)
  _ok ".mcp.json written with ${server_count} MCP server(s)"

  _grant_mcp_tools "${config}"

  rm -f "${tmp_servers}"
}

# ── Allow the registered servers' tools in settings.local.json ──────────────
# An unattended session cannot answer Claude Code's per-MCP-tool approval
# prompt, so a server dev-bot registered would simply be unusable headlessly
# (the audit's websearch probe was refused for exactly that). One rule per
# server this run registered — `mcp__<server>__*`, the documented allow form —
# so the grant tracks what dev-bot wired and nothing else: enabling a module
# adds its server's rule, disabling it retires it, and a rule the project wrote
# itself is never touched.
#
# Opt out with `"claude_mcp_allow": false` in .devbot.project.jsonc; a project
# that opts out also has the rules dev-bot previously wrote retired.
#
# Recorded in .claude/.devbot-managed-permissions — the record is what makes
# "ours to remove" decidable without guessing from the rule's shape.
_grant_mcp_tools() {
  local mcp_config="$1"
  local settings="${CLAUDE_DIR}/settings.local.json"
  local record="${CLAUDE_DIR}/.devbot-managed-permissions"
  [[ -f "${mcp_config}" && -f "${settings}" ]] || return 0

  local allow_flag
  allow_flag="$(python3 "${DEV_BOT_ROOT}/src/_shared/read_jsonc.py" \
    "${PROJECT_DIR}/.devbot.project.jsonc" claude_mcp_allow 2>/dev/null || true)"
  [[ "${allow_flag}" == "false" ]] && _skip "claude_mcp_allow=false — dev-bot MCP rules not granted"

  local report
  report="$(python3 - "${mcp_config}" "${settings}" "${record}" "${allow_flag}" <<'GRANT_MCP'
import json
import re
import sys

mcp_path, settings_path, record_path, optout = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
try:
    servers = json.load(open(mcp_path)).get("mcpServers") or {}
    settings = json.load(open(settings_path))
except (OSError, ValueError):
    sys.exit(0)  # never fail init on a settings file dev-bot did not write

# A rule the host accepts names the server, then a wildcard tool segment:
# `mcp__puppeteer__*`. A `.` or space in a server name becomes `_`.
# Opting out does not skip the reconciliation: the desired set is empty, so the
# rules dev-bot wrote before are retired.
if optout == "false":
    desired = set()
else:
    desired = {"mcp__%s__*" % re.sub(r"[^A-Za-z0-9_-]", "_", name) for name in servers}
try:
    with open(record_path) as handle:
        recorded = {line.strip() for line in handle if line.strip()}
except OSError:
    recorded = set()

permissions = settings.get("permissions")
if not isinstance(permissions, dict):
    permissions = {}
    settings["permissions"] = permissions
allow = permissions.get("allow")
if not isinstance(allow, list):
    allow = []
    permissions["allow"] = allow

removed = sorted(recorded - desired)
if removed:
    allow[:] = [rule for rule in allow if rule not in removed]
added = sorted(rule for rule in desired if rule not in allow)
allow.extend(added)

if added or removed:
    with open(settings_path, "w") as handle:
        json.dump(settings, handle, indent=2)
        handle.write("\n")
with open(record_path, "w") as handle:
    for rule in sorted(desired):
        handle.write(rule + "\n")

print(json.dumps({"added": added, "removed": removed}))
GRANT_MCP
)"

  [[ -n "${report}" ]] || return 0
  local added removed
  added="$(printf '%s' "${report}" | python3 -c 'import json,sys; print(", ".join(json.load(sys.stdin)["added"]))' 2>/dev/null || true)"
  removed="$(printf '%s' "${report}" | python3 -c 'import json,sys; print(", ".join(json.load(sys.stdin)["removed"]))' 2>/dev/null || true)"
  [[ -n "${added}" ]] && _ok "settings.local.json: allowed ${added}"
  [[ -n "${removed}" ]] && _ok "settings.local.json: retired ${removed} (server no longer registered)"
  return 0
}

# ── Default agent ─────────────────────────────────────────────────────────────
# Claude Code's "agent" key starts every session as the named agent. The agent
# is no longer forced at launch (start.sh). If .claude/settings.json does not
# exist yet, create it with devbot as the default agent — a missing file is no
# choice, so we never ask for it. Only when the file already exists and chose a
# different agent do we ask — never change an existing choice silently.
# Non-interactive runs (SKIP_CONFIRM=1 or no TTY) leave an existing choice
# untouched. Merge — never clobber — so settings written by other tools (e.g.
# graphify hooks) survive.
_write_default_agent() {
  local config="$1"
  local agent="$2"

  python3 - "${config}" "${agent}" <<'PY'
import json, os, sys
config, agent = sys.argv[1], sys.argv[2]
settings = {}
if os.path.exists(config):
    with open(config) as f:
        settings = json.load(f)
settings["agent"] = agent
with open(config, "w") as f:
    json.dump(settings, f, indent=2)
    f.write("\n")
PY
}

_ensure_default_agent() {
  local config="${CLAUDE_DIR}/settings.json"
  local agent="devbot"

  # The default is written once and the file is user-owned, so a settings.json
  # seeded before the rename keeps an agent name no agent answers to.
  local reconciled
  reconciled="$(python3 "${DEV_BOT_ROOT}/src/_shared/reconcile_agent_names.py" \
    "${config}" claudecode || true)"
  if [[ -n "${reconciled}" ]]; then
    _ok ".claude/settings.json: reconciled legacy agent name (${reconciled//$'\n'/, })"
  fi

  local current=""
  if [[ -f "${config}" ]]; then
    current="$(python3 -c "
import json
try:
    with open('${config}') as f:
        settings = json.load(f)
    print(settings.get('agent', ''))
except Exception:
    print('')
" 2>/dev/null || true)"
  fi

  if [[ -n "${current}" && "${current}" == "${agent}" ]]; then
    _skip ".claude/settings.json: default agent already ${agent}"
    return 0
  fi

  # No agent key set (config missing OR exists WITHOUT an "agent" key — e.g. a
  # project's own settings.json wiring unrelated hooks) — there is no existing
  # choice to protect: write devbot unconditionally, also in non-interactive
  # runs. _write_default_agent merges, so any existing settings (hooks, etc.)
  # are preserved. An absent key is NOT a protected prior choice.
  if [[ -z "${current}" ]]; then
    _write_default_agent "${config}" "${agent}"
    _ok ".claude/settings.json: default agent set to ${agent}"
    return 0
  fi

  # Existing config with a DIFFERENT agent — ask before changing it.
  if [[ "${SKIP_CONFIRM:-0}" == "1" || ! -t 0 ]]; then
    _skip "default agent is '${current}' — leaving as-is (non-interactive)"
    return 0
  fi

  echo -n "  Default agent is '${current:-unset}'. Set devbot as the default agent? [y/N] "
  local answer
  read -r answer
  if [[ ! "${answer}" =~ ^[yY](es)?$ ]]; then
    _info "Leaving default agent as '${current:-unset}'."
    return 0
  fi

  _write_default_agent "${config}" "${agent}"
  _ok ".claude/settings.json: default agent set to ${agent}"
}

# ── Link skills FLAT into .claude/skills/ (claudecode-specific) ──────────────
# Claude Code's skill discovery expects a FLAT `.claude/skills/<name>/SKILL.md`
# (one level deep), unlike opencode which reads the nested `.agents/skills`
# tree directly. The generic delegation's `.claude/skills -> .agents/skills`
# nested symlink (devbot/<module>/[<category>/]SKILL.md) makes every dev-bot
# skill UNREACHABLE via the Skill tool — only the 10 that double as slash
# commands resolve. Flatten per-skill here, naming each dir after the skill's
# frontmatter name (devbot:git-conventional-commits etc.), so the Skill tool
# can invoke them.
_link_claude_skills_flat() {
  local project_dir="$1"
  local claude_skills="${project_dir}/.claude/skills"
  # Names this run actually (re)linked — used to reconcile stale entries at
  # the end instead of dropping the whole dir (audit-45 §3).
  local _FLAT_DESIRED=""
  _flat_mark() { _FLAT_DESIRED+="${1}"$'\n'; }

  # ── Preserve user custom skills before the rebuild ────────────────────────
  # Any REAL skill dir the user created in .claude/skills (SKILL.md is a real
  # file, not a symlink) is migrated into devbot_dir/skills first so it is
  # never destroyed. dev-bot's own flat links (symlinked SKILL.md) and
  # already-migrated skills are skipped.
  local devbot_dir agents_skills
  devbot_dir="$(_devbot_get_project_dir "${project_dir}")"
  agents_skills="${project_dir}/${devbot_dir}/skills"

  if [[ -d "${claude_skills}" && ! -L "${claude_skills}" ]]; then
    mkdir -p "${agents_skills}"
    local item
    while IFS= read -r -d '' item; do
      local name
      name="$(basename "${item}")"
      [[ "${name}" == ".gitkeep" ]] && continue
      [[ -e "${item}" ]] || continue

      # dev-bot flat link or already-migrated skill (SKILL.md is a symlink
      # into DEV_BOT_ROOT or devbot_dir/skills) — not user content;
      # re-flattened below, so skip. A symlink pointing anywhere else is a
      # user artifact: warn and migrate it (review F3b).
      if [[ -d "${item}" && -L "${item}/SKILL.md" ]]; then
        local md_target md_abs
        md_target="$(readlink "${item}/SKILL.md")"
        md_abs="${md_target}"
        if [[ "${md_abs}" != /* ]]; then
          md_abs="$(cd "$(dirname "${item}")" 2>/dev/null \
            && cd "$(dirname "${md_target}")" 2>/dev/null \
            && pwd 2>/dev/null || true)/$(basename "${md_target}")"
        fi
        if [[ "${md_abs}" == "${DEV_BOT_ROOT}/"* || "${md_abs}" == "${agents_skills}/"* ]]; then
          continue
        fi
        _warn "skills/${name}/SKILL.md is a symlink pointing outside dev-bot — migrating content"
      fi

      # Collision policy (shared with the delegation migrator): an existing
      # dest keeps its name (devbot wins); the user's artifact is preserved as
      # <name>.bkp. If the .bkp slot is taken, re-suffix (.bkp.bkp) rather
      # than nesting or overwriting (review F4).
      local dest="${agents_skills}/${name}"
      if [[ -e "${dest}" || -L "${dest}" ]]; then
        local candidate="${name}"
        while [[ -e "${agents_skills}/${candidate}" || -L "${agents_skills}/${candidate}" ]]; do
          candidate="${candidate}.bkp"
        done
        _warn "skills/${name} exists in ${devbot_dir}/ — storing user's as ${candidate} (same skill name may register twice)"
        dest="${agents_skills}/${candidate}"
      fi

      mkdir -p "$(dirname "${dest}")"
      # Dereference symlinked skill dirs so the copy is a real dir that the
      # step-4 find can descend into (review F3a).
      if [[ -L "${item}" && -d "${item}" ]]; then
        cp -rL "${item}" "${dest}"
      else
        cp -r "${item}" "${dest}"
      fi
      # Marker: this dir was migrated by dev-bot. Step 4 flattens ONLY marked
      # dirs, so tool-placed real dirs in devbot_dir/skills (graphify-style)
      # are never misclassified as user content (review F1).
      touch "${dest}/.devbot-migrated"
      _ok "migrated custom skill ${name} to ${devbot_dir}/skills/"
      # The content now lives in devbot_dir/skills (marked). Drop the original
      # so the user-flatten below links at the plain name (no spurious .bkp
      # from the copy still sitting here) and the stale-reconcile pass does
      # not have to guess at it.
      rm -rf "${item}" 2>/dev/null || true
    done < <(find "${claude_skills}" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
  fi

  # Ensure the flat dir exists as a REAL dir (a reset leaves it absent; a
  # pre-flatten delegation symlink is dropped once). Do NOT drop an existing
  # real dir: flattening now reconciles in place so unchanged skill dirs keep
  # their inodes/mtimes — a mid-session `devbot reinit` must not invalidate
  # the harness's skill registry (audit-45 §3 FAIL: any reinit killed the
  # Skill tool for the rest of the session).
  if [[ -L "${claude_skills}" ]]; then
    rm -f "${claude_skills}"
  fi
  mkdir -p "${claude_skills}"

  # Link one SKILL.md flat as .claude/skills/<frontmatter-name>/SKILL.md.
  _link_skill_file() {
    local f="$1" name link
    name="$(sed -n 's/^name:[[:space:]]*//p' "${f}" | head -1 | tr -d '"')"
    [[ -n "${name}" ]] || return 0
    mkdir -p "${claude_skills}/${name}"
    link="${claude_skills}/${name}/SKILL.md"
    if [[ -L "${link}" ]]; then
      if [[ "$(readlink "${link}")" != "${f}" ]]; then
        rm -f "${link}"
        ln -s "${f}" "${link}"
      fi
    else
      ln -s "${f}" "${link}"
    fi
    _flat_mark "${name}"
  }

  # Link a user skill (from devbot_dir/skills) flat, preferring its frontmatter
  # name and falling back to the dir name. On collision with an existing flat
  # skill (a dev-bot one), the user's is stored as <name>.bkp; if that slot is
  # taken too, re-suffix (.bkp.bkp) rather than aborting (review F2). A symlink
  # already pointing at this same source is our OWN previous flatten (the dir
  # survived a reinit unchanged) — leave it untouched so the inode/mtime is
  # preserved (audit-45 §3), not treated as a collision.
  _link_user_skill_file() {
    local f="$1" name link
    name="$(sed -n 's/^name:[[:space:]]*//p' "${f}" | head -1 | tr -d '"')"
    [[ -n "${name}" ]] || name="$(basename "$(dirname "${f}")")"
    link="${claude_skills}/${name}/SKILL.md"
    if [[ -L "${link}" && "$(readlink "${link}")" == "${f}" ]]; then
      _flat_mark "${name}"
      return 0
    fi
    if [[ -e "${link}" || -L "${link}" ]]; then
      local candidate="${name}"
      while [[ -e "${claude_skills}/${candidate}/SKILL.md" || -L "${claude_skills}/${candidate}/SKILL.md" ]]; do
        candidate="${candidate}.bkp"
      done
      _warn "skills/${name} already flattened — storing user's as ${candidate} (same skill name may register twice)"
      link="${claude_skills}/${candidate}/SKILL.md"
    fi
    mkdir -p "$(dirname "${link}")"
    ln -s "${f}" "${link}"
    _flat_mark "$(basename "$(dirname "${link}")")"
  }

  local f
  # Skills of a DISABLED module must not be flattened: the opencode farm
  # already omits them, and flattening here offered e.g. devbot:aws in the
  # Skill palette while its module was off (audit-80 FAIL-2). Same disabled
  # set the plugin/MCP wiring consults.
  local disabled_modules
  disabled_modules="$(_devbot_get_disabled_modules "${project_dir}" 2>/dev/null \
    | jq -r '.[]' 2>/dev/null || true)"

  # The module owning a dev-bot SKILL.md: the first path component under
  # src/agentic or src/tools.
  _skill_module() {
    local rel="${1#"${DEV_BOT_ROOT}/src/agentic/"}"
    [[ "${rel}" == "$1" ]] && rel="${1#"${DEV_BOT_ROOT}/src/tools/"}"
    printf '%s' "${rel%%/*}"
  }
  _skill_module_disabled() {
    local mod
    mod="$(_skill_module "$1")"
    [[ -n "${mod}" ]] || return 1
    printf '%s\n' "${disabled_modules}" | grep -Fxq "${mod}"
  }

  # dev-bot module skills (agentic + tools). A module that produces a
  # sentinel-marked generated skill dir (storage/<module>/skills — see
  # _link_skills) is flattened from there instead of its committed tree copy, so
  # claudecode serves the same version-matched skill opencode does.
  _has_generated_skill_override() {
    local d mod
    d="$(dirname "$1")"                   # …/<module>/skills
    mod="$(basename "$(dirname "${d}")")" # <module>
    [[ -f "${DEV_BOT_ROOT}/storage/${mod}/skills/.devbot-generated" ]]
  }

  while IFS= read -r -d '' f; do
    _has_generated_skill_override "${f}" && continue
    _skill_module_disabled "${f}" && continue
    _link_skill_file "${f}"
  done < <(find "${DEV_BOT_ROOT}/src/agentic" "${DEV_BOT_ROOT}/src/tools" -name SKILL.md -print0 2>/dev/null)

  while IFS= read -r -d '' mdir; do
    local mname gen
    mname="$(basename "${mdir}")"
    if printf '%s\n' "${disabled_modules}" | grep -Fxq "${mname}"; then
      continue
    fi
    gen="${DEV_BOT_ROOT}/storage/${mname}/skills"
    [[ -f "${gen}/.devbot-generated" ]] || continue
    while IFS= read -r -d '' f; do
      _link_skill_file "${f}"
    done < <(find "${gen}" -iname SKILL.md -print0 2>/dev/null)
  done < <(find "${DEV_BOT_ROOT}/src/agentic" "${DEV_BOT_ROOT}/src/tools" -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null)

  # External-module skills (addyosmani, mattpocock-grilling, ...): flatten only
  # the WIRED external modules. `.agents/skills` holds exactly one entry per
  # wired external module — a symlink into the vendored skills tree, with the
  # declared-module gate already applied — so walking it yields the gated set.
  # Walking the unconditional storage/external-agentic-modules mirror here would
  # bypass the gate and leak disabled modules' skills (react/svelte families)
  # under claudecode (audit-52 §9 FAIL). Non-symlink entries (the devbot/
  # wrapper real dir, graphify-style tool dirs) are skipped — their skills are
  # already flattened by the dev-bot module walk above.
  # Case-insensitive: upstream repos ship SKILL.MD too — builder-skills does,
  # and a case-sensitive walk drops those skills silently.
  if [[ -d "${agents_skills}" ]]; then
    local ext_link
    while IFS= read -r -d '' ext_link; do
      [[ -L "${ext_link}" ]] || continue
      while IFS= read -r -d '' f; do
        _link_skill_file "${f}"
      done < <(find -L "${ext_link}" -iname SKILL.md -print0 2>/dev/null)
    done < <(find "${agents_skills}" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
  fi

  # ── Flatten user custom skills (migrated above) back into .claude/skills ──
  # Only dirs carrying the .devbot-migrated marker (i.e. actually migrated by
  # dev-bot) are flattened. Real dirs placed by tools (graphify-style) or the
  # dev-bot/external namespaced dirs carry no marker and are skipped, so no
  # spurious .bkp duplicates of dev-bot's own skills are created (review F1).
  if [[ -d "${agents_skills}" ]]; then
    local marker
    while IFS= read -r -d '' marker; do
      local skill_dir
      skill_dir="$(dirname "${marker}")"
      _link_user_skill_file "${skill_dir}/SKILL.md"
    done < <(find "${agents_skills}" -mindepth 2 -maxdepth 2 -name .devbot-migrated -print0 2>/dev/null)
  fi

  # ── Reconcile stale entries ────────────────────────────────────────────────
  # Remove any .claude/skills/<name> this run did not (re)produce — skills
  # removed from a module, or leftover .bkp from old migration bugs. Entries
  # that were unchanged were left untouched above (same dir inode/mtime),
  # which is what keeps the harness skill registry valid across reinits.
  local existing existing_name
  while IFS= read -r -d '' existing; do
    existing_name="$(basename "${existing}")"
    [[ "${existing_name}" == ".gitkeep" ]] && continue
    if ! grep -Fqx -- "${existing_name}" <<< "${_FLAT_DESIRED}"; then
      rm -rf "${existing}" 2>/dev/null || true
      _log "removed stale .claude/skills/${existing_name}"
    fi
  done < <(find "${claude_skills}" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)

  _ok "claudecode skills flattened into .claude/skills/ (incl. external modules)"
}

# ── Prune wrapper symlinks for MCP servers that are not wired ─────────────────
# A module's init runs BEFORE the harness inits (bin/init.sh: tools -> agentic ->
# harnesses) and links its wrapper unconditionally, so a default-disabled server
# (playwright, chrome-devtools) left an orphan wrapper in .claude/ even though
# .mcp.json omitted it (audit-80 N11). Called after _wire_mcp, which is the
# authority on what is actually wired.
_prune_orphan_mcp_wrappers() {
  local mcp_config="${PROJECT_DIR}/.mcp.json"
  [[ -f "${mcp_config}" ]] || return 0
  # Never delete on a read failure: without python3 .mcp.json cannot be
  # consulted, so leave the wrappers rather than remove every one.
  command -v python3 >/dev/null 2>&1 || return 0
  local link base server
  for link in "${CLAUDE_DIR}"/*-mcp-wrapper.js "${CLAUDE_DIR}"/*-serve.mcp.sh; do
    [[ -L "${link}" ]] || continue
    # The server name is the filename's prefix — the convention every module's
    # init follows ({server}-mcp-wrapper.js / {server}-serve.mcp.sh). Keep it in
    # sync with the module's canonical mcp.json server key.
    base="$(basename "${link}")"
    server="${base%-mcp-wrapper.js}"
    [[ "${server}" == "${base}" ]] && server="${base%-serve.mcp.sh}"
    [[ -n "${server}" && "${server}" != "${base}" ]] || continue
    if ! python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
sys.exit(0 if sys.argv[2] in d.get("mcpServers", {}) else 1)
' "${mcp_config}" "${server}" 2>/dev/null; then
      rm -f "${link}"
      _log "removed orphan MCP wrapper ${base} (server '${server}' not wired)"
    fi
  done
}

# ── main ─────────────────────────────────────────────────────────────────────
_copy_claude_dir
_write_claude_config
_harness_delegate_to_agents "${CLAUDE_DIR}" "${PROJECT_DIR}" "agents commands tools"
# Prune stale tool-placed skill copies BEFORE the flatten (T1.1). The flatten
# migrates REAL .claude/skills dirs into <devbot_dir>/skills and flattens them
# back every reinit — a CLI-installed duplicate (e.g. graphify) would re-
# register and churn .bkp suffixes forever. Modules declare their duplicates
# + ownership markers in skills-prune.lst; pruning works even when disabled.
_prune_stale_skill_copies "${PROJECT_DIR}/.claude/skills"
_prune_stale_skill_copies "${PROJECT_DIR}/$(_devbot_get_project_dir "${PROJECT_DIR}")/skills"
_link_claude_skills_flat "${PROJECT_DIR}"
_link_plugins_modules
_wire_plugin_hooks
_link_harness_hooks
_wire_harness_hooks
# Modules declare their MCP wrapper scripts; the harness links them.
_devbot_link_harness_assets "${PROJECT_DIR}" ".claude"
_devbot_apply_runtime_mcps "${PROJECT_DIR}"
_wire_mcp
_prune_orphan_mcp_wrappers
_remove_gitkeep_files
_ensure_default_agent
