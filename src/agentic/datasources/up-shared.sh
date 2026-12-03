#!/usr/bin/env bash
# src/agentic/datasources/up-shared.sh
# Brings the datasource gateway up: re-renders the artifacts, then starts the
# module-generated compose file.
#
# Machine-level by contract: bin/up.sh runs `up-shared.sh` on every full boot,
# with or without a project, because the gateway is one shared container serving
# every project. A herdr pane's start skips that phase and runs this file's
# --project-only mode through the module's up.sh. The compose file is rendered into storage/datasources/ rather
# than shipped in the module dir because the gateway must receive the env var
# names declared in .devbot.global.jsonc, and those names are dynamic. bin/up.sh
# discovers compose files by scanning src/{tools,agentic,harnesses}, so it does
# not see this one — the module brings its own compose up (and down.sh takes it
# back down).
#
# Non-fatal by design: a gateway that will not start must not fail the boot.
set -euo pipefail

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEV_BOT_ROOT="${DEV_BOT_ROOT:-$(cd "${MODULE_DIR}/../../.." && pwd)}"
export DEV_BOT_ROOT

# Project phase (a herdr pane's start): the machine phase already ran, so this
# run must not render or restart a healthy gateway — only converge what that
# phase cannot have covered since: a gateway that died, and this project's
# sidecars. bin/up.sh invokes it through the module's up.sh.
PROJECT_ONLY=0
if [[ "${1:-}" == "--project-only" ]]; then
  PROJECT_ONLY=1
  shift
fi

# The project this boot serves, passed by bin/up.sh as a hint: a project
# registered after the last render still contributes its sidecar opt-ins, at
# render time (render.sh) and at start time (the demand reconcile below). Empty
# on a boot that serves no project — the registered list is then the universe.
PROJECT_DIR="${1:-}"

# shellcheck source=./functions.sh
source "${MODULE_DIR}/functions.sh"

# Take the gateway down before rendering. render.sh verifies a publish against
# a RUNNING gateway by waiting a reload interval — twice, if the first read
# looks like a rejection — so a container left over from the previous session
# would add that wait to every full boot. Rendering cold also guarantees the
# container comes back up on the config just validated, rather than depending
# on toolbox to hot-reload it.
_stop_gateway() {
  [[ -f "${COMPOSE_FILE}" ]] || return 0
  (
    cd "${RUNTIME_DIR}" &&
      TOOLBOX_IMAGE="${TOOLBOX_IMAGE}" TOOLBOX_VERSION="${TOOLBOX_VERSION}" \
        docker compose -f "${COMPOSE_FILE}" down
  ) >/dev/null 2>&1 || true
}

# Bring up every demanded sidecar that is not already running, and stop the ones
# no live session wants. <apply_new_definition> is 1 on the machine phase (the
# render is fresh, so a changed service must be reconciled) and 0 on the project
# phase (the machine phase did that; a pane only starts what is missing).
#
# Which sidecars the live sessions demand: rendered from the static project set
# but STARTED only for a project someone has open. The project being booted
# counts too, in case it is not yet in the registry.
#
# The snapshot and the STOP run under the registry lock, which a session release
# also holds for its reconcile — so a stop it applies cannot land between this
# snapshot and its apply. A catalogue read that FAILS leaves the running set
# untouched (never "stop everything"), and an unavailable lock only skips the
# stop — starting is the benign direction.
_converge_sidecars() {
  local apply_new_definition="$1" wanted="" registry_dir service
  registry_dir="$(_devbot_sessions_dir)"
  if mkdir -p "${registry_dir}" 2>/dev/null &&
    _devbot_lock_wait "${registry_dir}" 30 \
      "session registry lock held — sidecars left as they are"; then
    # shellcheck disable=SC2046  # project paths are space-free; split on purpose
    if wanted="$(_wanted_sidecars $(_devbot_live_session_projects) "${PROJECT_DIR}")"; then
      _reconcile_sidecars "${wanted}"
    else
      wanted=""
      _warn "datasources — could not read the catalogue; leaving the running sidecars untouched"
    fi
    { exec 200>&-; } 2>/dev/null || true
  else
    _warn "datasources — session registry lock unavailable; not reconciling sidecars"
    # shellcheck disable=SC2046  # project paths are space-free; split on purpose
    wanted="$(_wanted_sidecars $(_devbot_live_session_projects) "${PROJECT_DIR}")" || wanted=""
  fi

  local running=""
  if [[ "${apply_new_definition}" -eq 0 ]]; then
    running="$(_running_sidecars)"
  fi
  # Only a RENDERED service that is also demanded runs: the render gate works
  # from the machine's configured projects (session-independent), this loop from
  # the live sessions — so the compose can list a sidecar no running project
  # wants. Say so instead of leaving the compose and `docker ps` disagreeing with
  # no explanation (audit-03 N6).
  for service in $(_sidecar_services); do
    if ! _list_has_word "${service}" "${wanted}"; then
      _skip "datasources — sidecar '${service}' rendered but no live project demands it; not started"
      continue
    fi
    if [[ "${apply_new_definition}" -eq 0 ]] && _list_has "${service}" "${running}"; then
      continue
    fi
    if _start_sidecar "${service}"; then
      _ok "datasources — sidecar '${service}' started"
    else
      _warn "datasources — sidecar '${service}' failed to start; its manifest will not answer"
    fi
  done
}

# A pane boot skipped the machine phase, so the shared gateway can be down while
# the rest of the stack is up. Start it from the RENDERED compose: the catalogue,
# the credentials and the render stay the machine phase's job, and this must not
# pay a canary run on every pane start.
#
# Waited on in BOTH cases: a container that is merely running can still be
# initialising, and the harness starts right behind this. One curl when it
# already answers, so the healthy path stays cheap.
_ensure_gateway() {
  _catalogue_has_sources || return 0
  if ! _gateway_running; then
    if ! _start_gateway; then
      _warn "datasources — gateway failed to restart; continuing without it"
      return 0
    fi
    _ok "datasources — gateway restarted from the rendered config"
  fi

  local gateway_url
  gateway_url="$(_datasources_gateway_url)"
  if _devbot_wait_for_mcp_gateway datasources "${gateway_url}" "" "$(_gateway_container_name)"; then
    _ok "datasources gateway reachable at ${gateway_url}"
  fi
}

# The project phase: what a herdr pane converges, with the stack already up.
_project_phase() {
  _info "datasources — up (project)"
  _devbot_load_env
  if ! DATASOURCES_LOCK_WAIT="${DATASOURCES_BOOT_LOCK_WAIT:-180}" _datasources_lock; then
    _warn "datasources — another lifecycle run is still in progress; your datasources may not answer until the next start"
    return 0
  fi
  _ensure_gateway
  _converge_sidecars 0
  return 0
}

# The machine phase: render cold, start the gateway, converge the sidecars.
_machine_phase() {
  _info "datasources — up"

  # One lifecycle run at a time: this stops the gateway before rendering, which
  # would otherwise pull the floor out from under a concurrent `datasources
  # reload` verifying what it just rendered.
  #
  # A boot WAITS rather than skipping. It is the authoritative convergence for
  # the shared stack: a session registers before it invokes this script, so once
  # the lock is had the sidecar-demand snapshot below sees it. The cap is
  # generous because a reload is bounded (canary + gateway wait + probes); only
  # a genuinely stuck run hits it, and then the boot says so instead of hiding it.
  if ! DATASOURCES_LOCK_WAIT="${DATASOURCES_BOOT_LOCK_WAIT:-180}" _datasources_lock; then
    _warn "datasources — another lifecycle run is still in progress; your datasources may not answer until the next start"
    return 0
  fi

  # Both must be gone before render.sh runs: the legacy poller would race it,
  # and a running gateway would make it pay the reload-verification wait.
  _stop_legacy_poller
  _stop_gateway

  # Rendering validates the candidate against the real toolbox, which can fail
  # (an unreadable catalogue, docker down, or an inconclusive run). Keep going
  # with the config already on disk: a gateway up on the last good config beats
  # no gateway at all, and the next `devbot up` re-renders.
  if ! DATASOURCES_LIFECYCLE_HELD=1 bash "${MODULE_DIR}/render.sh" "${PROJECT_DIR}"; then
    _warn "datasources — render failed; starting the gateway with the previous config."
  fi

  # ...but there has to be something to serve. An empty catalogue — no
  # datasources declared, or every one rejected — means zero tools: starting the
  # gateway is pure cost, and on macOS/Windows Docker Desktop it is cost with no
  # upside, because host networking is a Linux capability and the container comes
  # up answering nobody.
  #
  # Keyed on the artifacts, never on the render's exit status: the two disagree
  # exactly when it matters. A failed render over a stale EMPTY catalogue would
  # otherwise start the zero-tool gateway this guard exists to prevent.
  #
  # The sidecar convergence runs BEFORE that guard: a leftover sidecar must be
  # stopped even when there is nothing left to serve.
  _devbot_load_env
  _converge_sidecars 1

  local sidecars="" has_sources="false"
  sidecars="$(_sidecar_services)"
  _catalogue_has_sources && has_sources="true"

  if [[ "${has_sources}" != "true" && -z "${sidecars}" ]]; then
    _skip "datasources — no usable datasources; gateway not started"
    return 0
  fi

  if [[ "${has_sources}" != "true" ]]; then
    _skip "datasources — no toolbox sources; gateway not started"
    return 0
  fi

  # Each service is brought up ON ITS OWN. `docker compose up` fails as a unit
  # when any service's image or build context cannot be prepared — which would
  # let a broken sidecar take the gateway down with it, the exact coupling a
  # sidecar is supposed to be isolated from. --no-deps keeps the gateway
  # independent of the sidecars in the same project.
  if ! _start_gateway; then
    _warn "datasources gateway failed to start — continuing without it."
    return 0
  fi

  # An `if`, not `&&`: under `set -e` a short-circuited `&&` would abort the boot.
  # The container name lets the wait stop as soon as the gateway has exited,
  # instead of retrying a URL nothing can answer.
  local gateway_url
  gateway_url="$(_datasources_gateway_url)"
  if _devbot_wait_for_mcp_gateway datasources "${gateway_url}" "" "$(_gateway_container_name)"; then
    _ok "datasources gateway reachable at ${gateway_url}"
  fi

  return 0
}

main() {
  # Docker first: rendering now validates the candidate by running the pinned
  # toolbox, and there is no gateway to converge without a daemon.
  if ! command -v docker >/dev/null 2>&1; then
    _warn "docker not found — datasources gateway not started."
    return 0
  fi

  if [[ "${PROJECT_ONLY}" -eq 1 ]]; then
    _project_phase
  else
    _machine_phase
  fi
  return 0
}

main "$@"
