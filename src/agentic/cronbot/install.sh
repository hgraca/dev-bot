#!/usr/bin/env bash
# =============================================================================
# src/agentic/cronbot/install.sh
# Registers the once-a-minute cron entry that drives `cronbot tick`.
#
# The user's own crontab, never root's: the tick needs that user's opencode
# store, gh credentials and checkouts. Cron runs with a bare PATH and no shell
# profile, so the line carries both.
#
# Idempotent: the block between the markers is replaced, never duplicated.
#
# GATE: This module must work on Ubuntu, Fedora, and macOS.
# =============================================================================

set -euo pipefail

# shellcheck source=./functions.sh
source "$(dirname "${BASH_SOURCE[0]}")/functions.sh"

MARKER_BEGIN="# >>> devbot:cronbot >>>"
MARKER_END="# <<< devbot:cronbot <<<"

# True when every devbot marker block is matched.
_cron_markers_balanced() {
  awk '
    /^# (>>>|<<<) devbot:[a-z0-9_-]+ (>>>|<<<)$/ {
      if ($2 != $4) { bad = 1; next }
      if ($2 == ">>>") { if (open) bad = 1; open = $3; next }
      if (!open || open != $3) bad = 1
      open = ""; next
    }
    END { if (open) bad = 1; exit(bad ? 1 : 0) }
  '
}

# Print the crontab: a missing one is empty; other read errors fail.
_crontab_read() {
  local crontab="$1" out
  if out="$("${crontab}" -l 2>&1)"; then
    printf '%s' "${out}"
    return 0
  fi
  case "${out}" in
    *"no crontab"* | "") return 0 ;;
  esac
  printf '%s' "${out}" >&2
  return 1
}

# Write a listing back into the crontab.
_restore_crontab() {
  local crontab="$1" listing="$2" tmp
  [[ -n "${listing}" ]] || return 0
  tmp="$(mktemp "${TMPDIR:-/tmp}/devbot-cronbot.XXXXXX")" || return 1
  printf '%s\n' "${listing}" >"${tmp}"
  "${crontab}" "${tmp}" || {
    rm -f "${tmp}"
    return 1
  }
  rm -f "${tmp}"
  return 0
}

# Stdin minus marked blocks of the given families.
_cron_drop_blocks() {
  local families="$1"
  awk -v families="${families}" '
    $0 ~ "^# >>> devbot:(" families ") >>>$" { skip = 1; next }
    $0 ~ "^# <<< devbot:(" families ") <<<$" { skip = 0; next }
    !skip { print }
  '
}

# True when the mutex directory's recorded owner PID is still running.
_lock_owner_alive() {
  local owner="${1}/owner" pid
  [[ -f "${owner}" ]] || return 1
  pid="$(python3 -c 'import json, sys
try:
    print(json.load(open(sys.argv[1]))["pid"])
except Exception:
    pass' "${owner}" 2>/dev/null || true)"
  [[ "${pid}" =~ ^[0-9]+$ ]] || return 1
  kill -0 "${pid}" 2>/dev/null
}

# Take a tick mutex (atomic mkdir), reclaiming it from a dead owner.
_take_lock() {
  local lock="$1"
  if ! mkdir "${lock}" 2>/dev/null; then
    _lock_owner_alive "${lock}" && return 1
    rm -f "${lock}/owner" 2>/dev/null || true
    rmdir "${lock}" 2>/dev/null || true
    mkdir "${lock}" 2>/dev/null || return 1
  fi
  printf '{"pid":%d,"at":%d}\n' "$$" "$(date +%s)" >"${lock}/owner"
  return 0
}

_release_lock() {
  rm -f "${1}/owner" 2>/dev/null || true
  rmdir "${1}" 2>/dev/null || true
}

STATE_MOVED_DIR=0
STATE_MOVED_SRC=()
STATE_MOVED_DEST=()

# Undo what _legacy_state_move did; returns 1 if it could not.
_legacy_state_rollback() {
  local log_dir="$1" legacy="${1}/slackbot" target="${1}/cronbot"
  local i failed=0
  if (( STATE_MOVED_DIR )); then
    if [[ -d "${target}" && ! -e "${legacy}" ]]; then
      mv "${target}" "${legacy}" 2>/dev/null || failed=1
    fi
    STATE_MOVED_DIR=0
    return "${failed}"
  fi
  for (( i = ${#STATE_MOVED_DEST[@]} - 1; i >= 0; i-- )); do
    mkdir -p "$(dirname "${STATE_MOVED_SRC[i]}")" 2>/dev/null || true
    if [[ -e "${STATE_MOVED_DEST[i]}" ]]; then
      mv "${STATE_MOVED_DEST[i]}" "${STATE_MOVED_SRC[i]}" 2>/dev/null || failed=1
    fi
  done
  STATE_MOVED_SRC=()
  STATE_MOVED_DEST=()
  return "${failed}"
}

# Carry the old state dir over, merging park files.
_legacy_state_move() {
  local log_dir="$1" legacy="${1}/slackbot" target="${1}/cronbot"
  local conn file name dest moved=0 failed=0 target_taken=0
  local -a collisions=()
  STATE_MOVED_DIR=0
  STATE_MOVED_SRC=()
  STATE_MOVED_DEST=()
  [[ -d "${legacy}" ]] || return 0
  if ! _take_lock "${legacy}/tick.lock"; then
    _error "a slackbot tick is running — re-run install once it ends"
    return 1
  fi
  if [[ -e "${target}" ]]; then
    if ! _take_lock "${target}/tick.lock"; then
      _release_lock "${legacy}/tick.lock"
      _error "a cronbot tick is running — re-run install once it ends"
      return 1
    fi
    target_taken=1
  fi
  if [[ ! -e "${target}" ]]; then
    if mv "${legacy}" "${target}" 2>/dev/null; then
      _release_lock "${target}/tick.lock"
      STATE_MOVED_DIR=1
      _ok "moved the slackbot state directory to cronbot"
      return 0
    fi
    _release_lock "${legacy}/tick.lock"
    _error "could not move ${legacy} to ${target} — move it by hand"
    return 1
  fi
  if [[ -d "${legacy}/parks" ]]; then
    for conn in "${legacy}/parks"/*/; do
      [[ -d "${conn}" ]] || continue
      name="$(basename "${conn}")"
      mkdir -p "${target}/parks/${name}"
      for file in "${conn}"*.json; do
        [[ -f "${file}" ]] || continue
        dest="${target}/parks/${name}/$(basename "${file}")"
        if [[ -e "${dest}" ]]; then
          collisions+=("${name}/$(basename "${file}")")
          continue
        fi
        if mv "${file}" "${dest}"; then
          STATE_MOVED_SRC+=("${file}")
          STATE_MOVED_DEST+=("${dest}")
          moved=$((moved + 1))
        else
          _error "could not move ${file} to ${dest}"
          failed=1
        fi
      done
      rmdir "${conn}" 2>/dev/null || true
    done
    rmdir "${legacy}/parks" 2>/dev/null || true
  fi
  for file in "${legacy}"/*.json; do
    [[ -f "${file}" ]] || continue
    dest="${target}/$(basename "${file}")"
    if [[ -e "${dest}" ]]; then
      collisions+=("$(basename "${file}")")
      continue
    fi
    if mv "${file}" "${dest}"; then
      STATE_MOVED_SRC+=("${file}")
      STATE_MOVED_DEST+=("${dest}")
      moved=$((moved + 1))
    else
      _error "could not move ${file} to ${dest}"
      failed=1
    fi
  done
  _release_lock "${legacy}/tick.lock"
  rmdir "${legacy}" 2>/dev/null || true
  if (( target_taken )); then _release_lock "${target}/tick.lock"; fi
  if (( moved > 0 )); then
    _ok "merged ${moved} park file(s) from ${legacy} into ${target}"
  fi
  for name in ${collisions[@]+"${collisions[@]}"}; do
    _warn "state file ${name} exists in ${target} — left in ${legacy}"
  done
  if [[ -d "${legacy}" ]]; then
    _warn "${legacy} still present — check it by hand"
  fi
  return "${failed}"
}

# Drop the named devbot cron blocks from a crontab, nothing else.
_legacy_cron_strip() {
  local crontab="$1" families="$2" current filtered tmp
  command -v "${crontab}" >/dev/null 2>&1 || return 0
  if ! current="$(_crontab_read "${crontab}")"; then
    _error "could not read the crontab — leaving it as it is"
    return 1
  fi
  if ! printf '%s\n' "${current}" | grep -Eq "^# (>>>|<<<) devbot:(${families}) (>>>|<<<)$"; then
    return 0
  fi
  if ! printf '%s\n' "${current}" | _cron_markers_balanced; then
    _error "the crontab has unpaired devbot markers — leaving it as it is"
    return 1
  fi
  filtered="$(printf '%s\n' "${current}" | _cron_drop_blocks "${families}")"
  [[ "${filtered}" != "${current}" ]] || return 0
  tmp="$(mktemp "${TMPDIR:-/tmp}/devbot-cronbot.XXXXXX")"
  if [[ -n "${filtered}" ]]; then printf '%s\n' "${filtered}" >"${tmp}"; fi
  if ! "${crontab}" "${tmp}"; then
    rm -f "${tmp}"
    _error "could not drop the stale cron block"
    return 1
  fi
  rm -f "${tmp}"
  _ok "dropped the stale devbot cron block(s): ${families}"
  return 0
}

main() {
  _info "cronbot — cron registration"

  local crontab="${DEV_BOT_CRONTAB:-crontab}"
  local log_dir="${XDG_STATE_HOME:-${HOME}/.local/state}/devbot"

  # Legacy cleanup runs when switched off too:
  # a stale block would keep firing a dead command.
  if [[ "${DEV_BOT_AUTOBOT:-on}" == "off" ]]; then
    _legacy_cron_strip "${crontab}" 'autobot|slackbot|cronbot' || return 1
    _legacy_state_move "${log_dir}" || return 1
    _skip "DEV_BOT_AUTOBOT=off — not registering the cron entry"
    return 0
  fi

  if (( EUID == 0 )) && [[ "${DEV_BOT_AUTOBOT_ALLOW_ROOT:-0}" != "1" ]]; then
    _error "refusing to register the cron entry as root"
    _info "run 'devbot install' as the user who runs devbot — root's crontab has no ~/.local/share/opencode, no gh login and no checkouts"
    return 1
  fi

  if ! command -v "${crontab}" >/dev/null 2>&1; then
    _error "crontab not found — install a cron daemon, then re-run"
    return 1
  fi

  local devbot="${DEV_BOT_ROOT}/bin/devbot"
  if [[ ! -x "${devbot}" ]]; then
    _error "devbot entrypoint not found at ${devbot}"
    return 1
  fi

  if ! mkdir -p "${log_dir}" 2>/dev/null; then
    _error "cannot create the log directory ${log_dir}"
    return 1
  fi
  local log="${log_dir}/cronbot.log"

  # Cron has a bare PATH, so take the real locations — opencode and gh are routinely outside
  # /usr/bin (Homebrew, ~/.opencode/bin, linuxbrew).
  local -a bin_dirs=("${HOME}/.local/bin" "${HOME}/.bun/bin" "${HOME}/.opencode/bin" "/usr/local/bin" "/usr/bin" "/bin")
  local tool resolved
  for tool in bun opencode gh; do
    resolved="$(command -v "${tool}" 2>/dev/null || true)"
    if [[ -n "${resolved}" ]]; then bin_dirs+=("$(dirname "${resolved}")"); fi
  done
  local path="" dir
  for dir in "${bin_dirs[@]}"; do
    case ":${path}:" in *":${dir}:"*) continue ;; esac
    path="${path:+${path}:}${dir}"
  done
  local env_file="${XDG_CONFIG_HOME:-${HOME}/.config}/devbot/autobot.env"

  # The entry sources this file as shell code and it holds the Jira token.
  if [[ ! -f "${env_file}" ]]; then
    _warn "no credentials file at ${env_file} — the cron entries will exit until it exists"
  else
    local mode
    mode="$(python3 -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "${env_file}" 2>/dev/null || true)"
    if [[ -z "${mode}" ]]; then
      _error "cannot read the mode of ${env_file} — refusing to schedule a file it cannot verify"
      return 1
    fi
    if [[ "${mode}" != "0o600" ]]; then
      _error "${env_file} is ${mode} — it holds a token and is sourced as code"
      _info "fix it first: chmod 600 ${env_file}"
      return 1
    fi
  fi
  local schedule="* * * * *"

  # Cron has no environment of its own: the credentials file is sourced by the entry itself, and
  # the XDG roots the installer resolved are carried across — a non-default state root would
  # otherwise split locks, parks and the session index between cron and the local commands.
  local state_home="${XDG_STATE_HOME:-${HOME}/.local/state}"
  local config_home="${XDG_CONFIG_HOME:-${HOME}/.config}"
  local xdg="XDG_STATE_HOME='${state_home}' XDG_CONFIG_HOME='${config_home}'"
  local tick_cmd
  # Housekeeping is JiraBot's: it is the pass that can prove a session unreferenced.
  tick_cmd="${xdg} [ -f \"${env_file}\" ] && . \"${env_file}\"; cd \"${DEV_BOT_ROOT}\" && exec \"${devbot}\" tool cronbot tick >> \"${log}\" 2>&1"

  # The values are interpolated into a single-quoted sh -c string, so a quote, space or shell
  # metacharacter in any of them would rewrite the command cron runs.
  local unsafe=""
  local value
  # Split PATH on `:` only: an unquoted word split would break a directory with a space before the
  # check ever saw it, and the whole PATH is interpolated into the command cron runs.
  local -a path_entries=()
  IFS=':' read -r -a path_entries <<<"${path}"
  for value in "${DEV_BOT_ROOT}" "${devbot}" "${log}" "${env_file}" "${state_home}" "${config_home}" "${path_entries[@]}"; do
    if [[ "${value}" =~ [^A-Za-z0-9_./:@+-] ]]; then
      unsafe="${value}"
      break
    fi
  done
  if [[ -n "${unsafe}" ]]; then
    _error "refusing to write a crontab with an unsafe path: ${unsafe}"
    _info "move them to a path without spaces, quotes, % or other shell metacharacters"
    return 1
  fi

  local entry="${schedule} PATH=${path} /bin/sh -c '${tick_cmd}'"

  local current filtered tmp
  if ! current="$(_crontab_read "${crontab}")"; then
    _error "could not read the crontab — refusing to rewrite it"
    return 1
  fi
  # Unpaired markers would eat the rest of the file.
  if ! printf '%s\n' "${current}" | _cron_markers_balanced; then
    _error "the crontab has unpaired devbot markers — refusing to rewrite it"
    _info "repair the devbot blocks in 'crontab -e' by hand, then re-run"
    return 1
  fi

  # Everything is validated; only now touch the old schedule and state.
  _legacy_cron_strip "${crontab}" 'autobot|slackbot|cronbot' || return 1
  if ! _legacy_state_move "${log_dir}"; then
    _legacy_state_rollback "${log_dir}" || _error "could not roll the state move back"
    _restore_crontab "${crontab}" "${current}" || _error "could not restore the crontab"
    return 1
  fi

  filtered="$(printf '%s\n' "${current}" | _cron_drop_blocks 'autobot|slackbot|cronbot')"

  tmp="$(mktemp "${TMPDIR:-/tmp}/devbot-cronbot.XXXXXX")"
  {
    if [[ -n "${filtered}" ]]; then
      printf '%s\n' "${filtered}"
    fi
    printf '%s\n%s\n%s\n' "${MARKER_BEGIN}" "${entry}" "${MARKER_END}"
  } >"${tmp}"

  if ! "${crontab}" "${tmp}"; then
    rm -f "${tmp}"
    _restore_crontab "${crontab}" "${current}" || _error "could not restore the crontab"
    _legacy_state_rollback "${log_dir}" || _error "could not roll the state move back"
    _error "could not install the crontab"
    return 1
  fi
  rm -f "${tmp}"

  if "${crontab}" -l 2>/dev/null | grep -Fq "${entry}"; then
    _ok "cronbot tick scheduled every minute (log: ${log})"
    return 0
  fi

  _error "the cron entry was written but is not visible in the crontab"
  return 1
}

main "$@"
