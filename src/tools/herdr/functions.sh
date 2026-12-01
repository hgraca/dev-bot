#!/usr/bin/env bash
# herdr module helpers — install the binary and merge its config.
#
# devbot launches herdr itself (`_devbot_boot_launcher`), so this module no
# longer renders a shell wrapper. Older releases did: an rc function ran
# `devbot up --owner herdr` around the TUI and released the claim on exit. That
# claim is gone with the wrapper, and every machine still carrying the block has
# it removed here — the boot belongs to devbot, not to the shell.

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../_shared/functions.sh
source "${MODULE_DIR}/../../_shared/functions.sh"

# Interactive shells only: a bash user reads .bashrc, a zsh user .zshrc, and a
# machine with both gets the wrapper in each. A missing file is never created —
# writing a shell config the machine does not use would be a side effect nobody
# asked for.
HERDR_SHELL_RCS=(".bashrc" ".zshrc")

_herdr_installed() {
  _herdr_binary >/dev/null
}

# The installer lands the binary in ~/.local/bin, which is often not on PATH —
# a host where herdr runs fine and `command -v herdr` still fails.
_herdr_binary() {
  if command -v "${HERDR_BIN_PATH:-herdr}" >/dev/null 2>&1; then
    command -v "${HERDR_BIN_PATH:-herdr}"
    return 0
  fi
  local installed="${HERDR_INSTALL_DIR:-${HOME}/.local/bin}/herdr"
  [[ -x "${installed}" ]] && printf '%s\n' "${installed}"
}

# Official installer: fetches the release manifest, verifies the SHA-256 and
# drops the binary in ~/.local/bin (or HERDR_INSTALL_DIR). Linux and macOS.
_herdr_install() {
  if _herdr_installed; then
    _skip "herdr already installed: $(_herdr_binary)"
    return 0
  fi

  _info "installing herdr…"
  # Bounded: a boot may call this with the user waiting for a terminal.
  if ! curl -fsSL --connect-timeout 10 --max-time 60 https://herdr.dev/install.sh | sh; then
    _error "herdr install failed — see https://herdr.dev"
    return 1
  fi
  if ! command -v herdr >/dev/null 2>&1; then
    _warn "herdr is installed but not on PATH — add ~/.local/bin to it"
    return 0
  fi
  _ok "herdr installed: $(command -v herdr)"
}

_herdr_update_binary() {
  local binary
  if ! binary="$(_herdr_binary)"; then
    _herdr_install
    return $?
  fi

  _info "updating herdr…"
  if "${binary}" update; then
    _ok "herdr updated: $("${binary}" --version 2>/dev/null | head -1)"
  else
    _warn "herdr update failed — keeping the installed version"
  fi
}

# _herdr_config_has_window_title <config> — the setting is present and scoped
# where herdr reads it: inside the [ui] table, or as the dotted `ui.window_title`.
# An unqualified `window_title` under any OTHER table is a different key, and
# treating it as ours would skip the merge the user asked for.
_herdr_config_has_window_title() {
  awk '
    /^[[:space:]]*\[[[:space:]]*ui[[:space:]]*\][[:space:]]*(#.*)?$/ { in_ui = 1; next }
    /^[[:space:]]*\[/ { in_ui = 0 }
    /^[[:space:]]*"?ui"?[[:space:]]*\.[[:space:]]*"?window_title"?[[:space:]]*=/ { found = 1 }
    in_ui == 1 && /^[[:space:]]*"?window_title"?[[:space:]]*=/ { found = 1 }
    END { exit(found ? 0 : 1) }
  ' "${1}"
}

# herdr has no config set: merge, never clobber. Ported from the setup script
# that grew it — the same setting, the same revert on a config that would break.
_herdr_merge_config() {
  local cfg="${XDG_CONFIG_HOME:-${HOME}/.config}/herdr/config.toml"
  local setting='window_title = "{terminal_title}"'
  local header='^[[:space:]]*\[[[:space:]]*ui[[:space:]]*\][[:space:]]*(#.*)?$'
  # Every herdr call below goes through the resolved path: the installer lands
  # it off PATH, where a bare `herdr` does not run at all.
  local binary
  binary="$(_herdr_binary)" || true

  # A config that already fails to parse would make every post-merge check fail
  # and turn the revert into an accusation of this key: establish the baseline
  # first, and say what is actually wrong instead of touching the file.
  if [[ -n "${binary}" ]]; then
    local baseline
    baseline="$("${binary}" config check 2>&1 || true)"
    if [[ "${baseline}" == *"parse error"* ]]; then
      _warn "herdr: ${cfg} does not parse already — window_title not merged:"
      printf '%s\n' "${baseline}" | sed -e 's/^/      /' | head -3 >&2
      return 0
    fi
  fi

  mkdir -p "$(dirname "${cfg}")" 2>/dev/null \
    || { _warn "herdr: cannot create $(dirname "${cfg}") — config not merged"; return 0; }
  touch "${cfg}" 2>/dev/null \
    || { _warn "herdr: cannot write ${cfg} — config not merged"; return 0; }

  if _herdr_config_has_window_title "${cfg}"; then
    _skip "herdr: window_title already configured — leaving it alone"
    return 0
  fi

  # The backup is the restore point for every write below: without it, nothing
  # is attempted rather than risking a truncated config.
  if ! cp "${cfg}" "${cfg}.devbot-bak" 2>/dev/null; then
    _warn "herdr: could not back up ${cfg} — window_title not merged"
    return 0
  fi

  # Inside an existing [ui] table the key belongs to that table; with no table
  # it gets one, and never a second copy of the key. Either way the write is
  # checked: a failed write restores the backup instead of leaving half a file.
  local wrote=0
  if grep -qE "${header}" "${cfg}"; then
    if awk -v s="${setting}" -v h="${header}" \
      '{ print } !done && $0 ~ h { print s; done = 1 }' "${cfg}" >"${cfg}.new"; then
      cat "${cfg}.new" >"${cfg}" && wrote=1
    fi
    rm -f "${cfg}.new"
  else
    printf '\n[ui]\n%s\n' "${setting}" >>"${cfg}" && wrote=1
  fi

  if [[ ${wrote} -eq 0 ]]; then
    _warn "herdr: could not write ${cfg} — restoring the previous config"
    cat "${cfg}.devbot-bak" >"${cfg}" 2>/dev/null || true
    rm -f "${cfg}.devbot-bak"
    return 0
  fi

  if [[ -n "${binary}" ]]; then
    local diagnostics
    diagnostics="$("${binary}" config check 2>&1 || true)"
    if [[ "${diagnostics}" == *"parse error"* ]]; then
      _warn "herdr: window_title would break ${cfg} — reverting"
      cat "${cfg}.devbot-bak" >"${cfg}"
      rm -f "${cfg}.devbot-bak"
      return 0
    fi
    "${binary}" server reload-config >/dev/null 2>&1 \
      && _info "herdr: config reloaded into the running server"
  fi

  rm -f "${cfg}.devbot-bak"
  _ok "herdr: terminal title follows the focused pane title"
}

# Retire the wrapper older releases rendered. devbot launches herdr itself now,
# so nothing re-renders it — but a machine that ran an older release still
# carries the block, and a block left running would run `up` a second time and
# claim the stack as a non-session owner that no longer exists.
_herdr_unwire_shell() {
  local rc block="# >>> devbot:herdr >>>"
  for rc in "${HERDR_SHELL_RCS[@]}"; do
    [[ -f "${HOME}/${rc}" ]] || continue

    if grep -qF "${block}" "${HOME}/${rc}" 2>/dev/null; then
      # The block first: the function it wraps is inside it, and stripping the
      # body first would leave the markers unpaired.
      if ! _devbot_shell_block_remove "${HOME}/${rc}" herdr; then
        _warn "could not retire the herdr block in ~/${rc} — file left as it is"
        continue
      fi
      _ok "herdr wrapper retired from ~/${rc}"
    fi

    # A hand-rolled definition, or one an older setup script appended, is not
    # ours to keep either: it calls `devbot up --owner`, a flag that no longer
    # exists, so leaving it would break every `herdr` launch on the machine.
    _devbot_shell_function_strip "${HOME}/${rc}" herdr 2>/dev/null \
      || _warn "could not retire a hand-rolled herdr function in ~/${rc}"
  done
  return 0
}

# _herdr_main install|update
_herdr_main() {
  local mode="${1:-install}"
  _info "herdr"

  # Before the enabled gate: a machine that has since disabled the module still
  # carries the block an older release wrote, and it must stop running `up`.
  _herdr_unwire_shell

  # bin/install.sh and bin/update.sh run every module's script, disabled ones
  # included: a disabled module must not install a binary.
  if ! _devbot_module_enabled herdr; then
    _skip "herdr module disabled — nothing installed"
    return 0
  fi

  if [[ "${mode}" == "update" ]]; then
    _herdr_update_binary || return 1
  else
    _herdr_install || return 1
  fi

  _herdr_merge_config
  _ok "herdr ready"
}
