#!/usr/bin/env bash
# Shared helpers — delegates to src/_shared/functions.sh for boilerplate.

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../_shared/functions.sh
source "${MODULE_DIR}/../../_shared/functions.sh"

# Print the binary this harness launches, if any.
#
# Canonical first: a 2.x on PATH must not shadow 1.x
# OPENCODE_BIN overrides both. Always absolute.
_devbot_opencode_bin() {
  local candidate

  if [[ -n "${OPENCODE_BIN:-}" ]]; then
    if [[ -f "${OPENCODE_BIN}" && -x "${OPENCODE_BIN}" ]]; then
      _devbot_opencode_abs "${OPENCODE_BIN}"
      return 0
    fi
    # stderr: this function's stdout IS its return value.
    _warn "OPENCODE_BIN is not executable (${OPENCODE_BIN}) — resolving another binary" >&2
  fi

  # -x is true for a directory; require a file too.
  candidate="${HOME}/.opencode/bin/opencode"
  if [[ -f "${candidate}" && -x "${candidate}" ]]; then
    printf '%s\n' "${candidate}"
    return 0
  fi

  candidate="$(command -v opencode 2>/dev/null || true)"
  if [[ -n "${candidate}" && -f "${candidate}" && -x "${candidate}" ]]; then
    _devbot_opencode_abs "${candidate}"
  fi
  return 0
}

# Print a path in absolute form, resolved from here.
_devbot_opencode_abs() {
  local path="$1" dir
  if [[ "${path}" == /* ]]; then
    printf '%s\n' "${path}"
    return 0
  fi
  dir="$(cd "$(dirname "${path}")" 2>/dev/null && pwd)" || { printf '%s\n' "${path}"; return 0; }
  printf '%s/%s\n' "${dir}" "$(basename "${path}")"
}

# Refuse an opencode 2.x host.
#
# dev-bot's whole plugin surface — the server hooks in hooks/on-hooks.ts and the
# TUI plugins under tui-plugins/ — is the opencode V1 plugin API, which
# v2 replaced. On a v2 host none of it loads while the seeded config still
# applies: a silent half-working install. Refuse it loudly instead.
#
# Two call sites: up.sh surfaces it on `devbot` / `make up`, and start.sh gates
# the launch. start.sh is the one that actually refuses — _run_service_scripts
# swallows a module up.sh's non-zero exit (it warns with the exit code and
# returns 0), so up.sh alone cannot stop the start sequence.
#
# Fail-open on everything but a confidently-detected 2.x: a missing binary is
# start.sh's own error to report, and a version this cannot parse (no leading
# digit) is warned about, never fatal. A source build reporting 0.0.0--<ts>
# parses to a major of 0 and is allowed silently.
_devbot_require_opencode_1x() {
  # Callers may pass an already-resolved binary.
  # Skips a second resolution and a duplicate warning.
  local bin="${1:-$(_devbot_opencode_bin)}"
  [[ -n "${bin}" ]] || return 0

  local version major
  version="$("${bin}" --version 2>/dev/null | head -n1)" || true
  # Strip an optional leading `v` first: opencode's tags and changelog use the
  # v-prefixed form (v2.0.30), and a version that fails to match falls through
  # to the fail-open warn branch — silently allowing the host this exists to
  # refuse.
  major="$(printf '%s' "${version}" | sed -n 's/^v//; s/^\([0-9][0-9]*\).*/\1/p')"

  if [[ -z "${major}" ]]; then
    _warn "opencode version '${version}' not recognised — cannot verify the 1.x plugin API; proceeding"
    return 0
  fi

  if [[ "${major}" -ge 2 ]]; then
    _fatal "opencode ${version} is not supported — dev-bot targets the opencode 1.x line."
    _fatal "  A v2 host uses a new plugin API, so dev-bot's hooks and TUI plugins do not load,"
    _fatal "  the server API contracts changed, and tui.json moved to a global cli.json."
    _fatal "  Install opencode 1.x (the default installer still ships 1.x) and relaunch."
    return 1
  fi

  return 0
}
