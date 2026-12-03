#!/usr/bin/env bash
# src/agentic/datasources/render.sh
# Renders the gateway's runtime artifacts from the `datasources` catalogue in
# .devbot.global.jsonc:
#
#   storage/datasources/tools.yaml          one source + tool + toolset per datasource
#   storage/datasources/docker-compose.yml  the gateway, carrying env var NAMES
#
# Both are written atomically (temp file + mv) so a render failure never leaves
# the running gateway pointed at a half-written configuration.
#
# Invoked by install.sh, update.sh and up-shared.sh. Not auto-discovered: the generic
# module runner only runs install/update/init/uninstall/up/down/pre/reset.
set -euo pipefail

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEV_BOT_ROOT="${DEV_BOT_ROOT:-$(cd "${MODULE_DIR}/../../.." && pwd)}"
export DEV_BOT_ROOT

# The project this render serves, passed by up-shared.sh. Absent at install time
# (nothing is being served yet), when the demand universe falls back to the
# configured project list alone.
PROJECT_DIR=""
if [[ -n "${1:-}" ]]; then
  PROJECT_DIR="$(cd "$1" 2>/dev/null && pwd || printf '%s' "$1")"
fi

# shellcheck source=./functions.sh
source "${MODULE_DIR}/functions.sh"

RUNTIME_DIR="${DEV_BOT_ROOT}/storage/datasources"
# The gateway mounts this directory and reads it with --config-folder. A
# directory (not the file) is what makes a replaced config visible: a
# bind-mounted file keeps pointing at the inode `mv` replaced.
CONF_DIR="${RUNTIME_DIR}/conf"
# The previously-published config, kept OUTSIDE the conf dir on purpose:
# toolbox loads every .yaml/.yml in that dir, and a rollback target must never
# be one of them.
CONF_BACKUP="${RUNTIME_DIR}/tools.yaml.last"
GLOBAL_CONFIG="${DEV_BOT_ROOT}/.devbot.global.jsonc"
# The reader lives beside this module, never under DEV_BOT_ROOT — which is
# overridden to a sandbox root in tests. Same reasoning as
# _devbot_get_disabled_modules.
READER="${MODULE_DIR}/../../_shared/read_jsonc.py"
# The oracle: runs the real toolbox against the candidate and keeps only the
# sources it can actually initialize. Overridable so the unit tests stay
# docker-free (they point this at a stub); production uses the real validator.
VALIDATOR="${DATASOURCES_VALIDATOR:-${MODULE_DIR}/validate_catalogue.py}"

# The gateway's container name, read from the generated compose file so
# compose.tpl.yml stays the single source of truth. Empty when there is no
# compose file yet.
_container_name() {
  local compose="${RUNTIME_DIR}/docker-compose.yml"
  [[ -f "${compose}" ]] || return 0
  grep -m1 '^[[:space:]]*container_name:' "${compose}" | awk '{print $2}'
}

# Confirm the running gateway accepted the reload. toolbox rejects a config it
# cannot initialize and keeps serving the previous one — but it retries the bad
# file on every poll interval, so a rejected publish is undone rather than left
# for the gateway to hammer.
#
# A single rejection is NOT enough to act on. `cp` truncates and rewrites the
# file in place, so toolbox can read a partial document mid-write and report a
# source failure for a config that is actually fine; only a rejection that
# survives one more reload cycle is treated as real.
#
# Skipped when the gateway is not running: install.sh and up-shared.sh render before
# the container exists.
_verify_reload() {
  local container
  container="$(_container_name)"
  [[ -n "${container}" ]] || return 0
  if [[ "$(docker inspect -f '{{.State.Running}}' "${container}" 2>/dev/null)" != "true" ]]; then
    return 0
  fi
  local wait="${DATASOURCES_RELOAD_WAIT:-6}"
  sleep "${wait}"
  if ! _reload_rejected "${container}"; then
    return 0
  fi
  # One rejection may be a partial read of the in-place `cp`. If the file on
  # disk is good, the gateway's next retry succeeds and the rejections stop.
  sleep "${wait}"
  if ! _reload_rejected "${container}"; then
    return 0
  fi

  local rejection
  rejection="$(docker logs --since "$(( wait + 1 ))s" "${container}" 2>&1 |
    grep 'unable to initialize source' | tail -1 || true)"
  if [[ -f "${CONF_BACKUP}" ]]; then
    cp "${CONF_BACKUP}" "${CONF_DIR}/tools.yaml"
    _error "datasources — the gateway rejected the new config; rolled back. ${rejection}"
  else
    _error "datasources — the gateway rejected the new config with no previous one to restore. ${rejection}"
  fi
  return 1
}

# True when the gateway logged a source-initialization failure in the last
# reload cycle.
_reload_rejected() {
  local container="$1"
  docker logs --since "$(( ${DATASOURCES_RELOAD_WAIT:-6} + 1 ))s" "${container}" 2>&1 |
    grep -q 'unable to initialize source'
}

# Point at the recovery path when a declared source was dropped. The manifest
# for a selected source exists whatever this render decided, so the user's next
# step would otherwise be turning it on and watching it fail: only a restart
# re-renders, unless they know about `reload`.
_warn_unusable() {
  # reload.sh reports the same fact precisely (which names, and why) — the hint
  # would be circular advice inside it.
  if [[ "${DATASOURCES_SUPPRESS_RELOAD_HINT:-0}" == "1" ]]; then
    return 0
  fi
  local declared="$1" available="$2" unusable
  unusable=$(( declared - available ))
  [[ ${unusable} -gt 0 ]] || return 0
  _warn "datasources — ${unusable} of ${declared} toolbox source(s) unusable now; run 'devbot datasources reload' once they are reachable or configured"
}

main() {
  mkdir -p "${RUNTIME_DIR}"
  mkdir -p "${CONF_DIR}"

  # One render at a time: `devbot up`, install and update can each render, and
  # they must not interleave publishes or the rollback backup. The lock is held
  # for this shell's lifetime. A cap of 0 means fail fast, not wait.
  # Rendering WRITES the artifacts every lifecycle run starts and probes against,
  # so a render by install/update/direct invocation must not land in the middle
  # of a reload either. Taken BEFORE the render lock, matching reload.sh's order
  # (it holds the lifecycle lock and then renders): the reverse order deadlocks
  # when a standalone render and a reload meet. The caller that already holds it
  # (up-shared.sh, reload.sh) says so, because re-taking it here would deadlock.
  if [[ "${DATASOURCES_LIFECYCLE_HELD:-0}" != "1" ]]; then
    if ! _datasources_lock; then
      _error "datasources — another lifecycle run is in progress; skipping this render"
      return 1
    fi
  fi

  if ! _devbot_lock_wait "${RUNTIME_DIR}/render.lock" "${DATASOURCES_RENDER_LOCK_WAIT:-60}"; then
    _error "datasources — another render is in progress; skipping this one"
    return 1
  fi

  # A stage that aborts under `pipefail` leaves its .tmp behind; never leave a
  # half-written artifact on disk.
  trap 'rm -f "${CONF_DIR}/tools.yaml.tmp" "${RUNTIME_DIR}/docker-compose.yml.tmp"' EXIT

  # The availability filter must see the SAME environment the container gets.
  # Compose takes its values from the environment up-shared.sh builds (which includes
  # the repo .env), so the filter has to read it too — otherwise a datasource
  # whose values live there is judged env-incomplete and never activates. The
  # loader ignores blank placeholders, so a template's `NAME=` cannot blank a
  # credential the operator exported.
  _devbot_load_env
  # Where file-backed engines (sqlite) keep their databases — the compose
  # template mounts this at /data. Created as the host user, which is also the
  # uid/gid the container runs as, so it can write there.
  mkdir -p "${RUNTIME_DIR}/data"
  # The shared sidecar package cache (mount point in render_compose.py).
  # Created here so docker does not create it root-owned; the sidecar writes it
  # as root, which is fine for a disposable cache.
  mkdir -p "${RUNTIME_DIR}/uv-cache"

  # read_jsonc.py prints nothing when the key is absent — a machine with no
  # datasources declared. The renderers treat that as an empty catalogue.
  #
  # A FAILED read is not the same thing. Swallowing it as "{}" is how a
  # transient read error once replaced a good config with an empty one and took
  # every toolset down. Abort instead — nothing is written, so the running
  # gateway keeps serving the last good config.
  local catalogue=""
  if [[ -f "${GLOBAL_CONFIG}" ]]; then
    if ! catalogue="$(python3 "${READER}" "${GLOBAL_CONFIG}" datasources)"; then
      _error "datasources — could not read the catalogue from ${GLOBAL_CONFIG}; keeping the last good config"
      return 1
    fi
  fi
  [[ -z "${catalogue}" || "${catalogue}" == "null" ]] && catalogue="{}"

  # A sidecar is rendered only when a project demands it, so the compose never
  # carries a container nobody uses. The tools.yaml pipeline below keeps the
  # FULL catalogue: toolbox sources have their own availability filter, and
  # sidecars are skipped there anyway.
  local sidecar_catalogue
  if ! sidecar_catalogue="$(printf '%s' "${catalogue}" |
    python3 "${MODULE_DIR}/demand.py" --static-filter "${GLOBAL_CONFIG}" "${PROJECT_DIR}")"; then
    _error "datasources — could not resolve the demanded sidecars; keeping the last good config"
    return 1
  fi

  printf '%s' "${sidecar_catalogue}" |
    python3 "${MODULE_DIR}/render_compose.py" "${MODULE_DIR}/compose.tpl.yml" \
      > "${RUNTIME_DIR}/docker-compose.yml.tmp"

  # tools.yaml carries ONLY the datasources that are usable right now: toolbox
  # treats an env-incomplete or unreachable source as a fatal startup error, so
  # an unusable one in here would take the whole shared gateway down. Exclusion
  # reasons print to stderr (visible on `devbot up`).
  #
  # compose, by contrast, is rendered from the FULL catalogue: every
  # datasource's env vars must already be in the container when it later
  # becomes available, because a changed env list forces a container recreate —
  # which would defeat hot-reload activation.
  # Three stages: available_catalogue.py emits the env-complete subset as JSON;
  # validate_catalogue.py asks the real toolbox which of those it can actually
  # initialize, and emits the survivors; render_tools_yaml.py turns those into
  # the multi-document YAML toolbox reads. `pipefail` (set above) means a
  # failing stage aborts before anything is written, so a bad render can never
  # replace a working config.
  # Install renders without the toolbox oracle: `docker run` would pull the
  # pinned image (a large download) and require a daemon install does not need.
  local -a validator_args=()
  [[ "${DATASOURCES_SKIP_CANARY:-0}" == "1" ]] && validator_args+=("--skip-canary")
  [[ -n "${DATASOURCES_CANARY_TIMEOUT:-}" ]] &&
    validator_args+=("--timeout" "${DATASOURCES_CANARY_TIMEOUT}")
  printf '%s' "${catalogue}" |
    python3 "${MODULE_DIR}/available_catalogue.py" |
    python3 "${VALIDATOR}" ${validator_args[@]+"${validator_args[@]}"} |
    python3 "${MODULE_DIR}/render_tools_yaml.py" > "${CONF_DIR}/tools.yaml.tmp"

  # Publishing empty is the right answer when every declared source was
  # rejected: datasources are evaluated once, at startup, so "not usable now"
  # means "not loaded". Keeping a previous config instead would leave the
  # gateway pointed at sources it cannot initialize — which is fatal to it.
  #
  # An INCONCLUSIVE validation (docker down, or a canary that never became
  # ready) is a different thing and never reaches here: the validator exits
  # non-zero, `pipefail` fails the pipeline, and nothing is published.
  local declared available toolbox_names
  # Count TOOLBOX sources on both sides of the ratio. A sidecar never appears in
  # tools.yaml — it is its own server — so counting the raw catalogue would
  # report every healthy sidecar as a dropped source on every boot.
  # A parse failure here must abort, not default to a datasource count.
  if ! toolbox_names="$(printf '%s' "${catalogue}" |
    python3 "${MODULE_DIR}/render_tools_yaml.py" --toolbox-names 2>/dev/null)"; then
    rm -f "${CONF_DIR}/tools.yaml.tmp" "${RUNTIME_DIR}/docker-compose.yml.tmp"
    _error "datasources — could not count the declared toolbox sources; keeping the last good config"
    return 1
  fi
  declared="$(printf '%s' "${toolbox_names}" | wc -w | tr -d '[:space:]')"
  available="$(grep -c '^kind: source' "${CONF_DIR}/tools.yaml.tmp" || true)"
  _warn_unusable "${declared}" "${available}"

  local rendered="no toolbox sources declared"
  if [[ "${declared}" -gt 0 ]]; then
    rendered="${available}/${declared} toolbox source(s) usable"
  fi

  # Nothing changed: skipping the publish also skips the reload — and the
  # verification wait — it would trigger.
  if [[ -f "${CONF_DIR}/tools.yaml" ]] &&
    cmp -s "${CONF_DIR}/tools.yaml.tmp" "${CONF_DIR}/tools.yaml"; then
    rm -f "${CONF_DIR}/tools.yaml.tmp"
    mv "${RUNTIME_DIR}/docker-compose.yml.tmp" "${RUNTIME_DIR}/docker-compose.yml"
    _skip "datasources — ${rendered}; config unchanged"
    return 0
  fi

  # Keep the previous config so a rejected reload can be undone.
  if [[ -f "${CONF_DIR}/tools.yaml" ]]; then
    cp "${CONF_DIR}/tools.yaml" "${CONF_BACKUP}"
  fi

  # IN PLACE, never `mv`: toolbox tracks the config file by inode, so a
  # replaced file is invisible to its reloader and the change would silently
  # never take effect. `cp` truncates the destination, preserving the inode.
  # A transient partial read is harmless — toolbox rejects a bad reload and
  # keeps serving the previous config, and the poll picks up the final state.
  cp "${CONF_DIR}/tools.yaml.tmp" "${CONF_DIR}/tools.yaml"
  rm -f "${CONF_DIR}/tools.yaml.tmp"
  mv "${RUNTIME_DIR}/docker-compose.yml.tmp" "${RUNTIME_DIR}/docker-compose.yml"

  if ! _verify_reload; then
    return 1
  fi

  _ok "datasources — ${rendered}, rendered into ${RUNTIME_DIR}"
}

main "$@"
