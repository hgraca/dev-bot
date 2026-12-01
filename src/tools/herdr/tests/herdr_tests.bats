#!/usr/bin/env bats
# =============================================================================
# src/tools/herdr/tests/herdr_tests.bats
# The herdr module: install the binary, merge its config, retire the shell
# wrapper older releases rendered.
#
# The wrapper used to make herdr the owner of the docker stack. devbot launches
# herdr itself now, so the block is REMOVED rather than re-rendered: a block left
# running would run `up` a second time and claim the stack as a non-session owner
# that no longer exists.
#
# Everything runs against a temporary HOME; no herdr binary, network or apt is
# touched.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  MODULE_ROOT="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"
  PROJECT_ROOT="$(cd "${MODULE_ROOT}/../.." && pwd)"

  export HOME="${BATS_TEST_TMPDIR}/home"
  export XDG_CONFIG_HOME="${HOME}/.config"
  export SANDBOX_BIN="${HOME}/bin"
  mkdir -p "${HOME}" "${SANDBOX_BIN}"

  # A clean cwd: the gate reads the current directory's project config too.
  # The gate reads the shipped dist too (a module the config does not mention
  # takes the dist default), so the sandbox root carries one.
  export DEV_BOT_ROOT="${BATS_TEST_TMPDIR}/root"
  mkdir -p "${DEV_BOT_ROOT}"
  echo '{"modules": {}}' >"${DEV_BOT_ROOT}/.devbot.global.dist.jsonc"

  export DEV_BOT_GLOBAL_CONFIG="${BATS_TEST_TMPDIR}/global.jsonc"
  echo '{"modules": {}}' >"${DEV_BOT_GLOBAL_CONFIG}"
  cd "${BATS_TEST_TMPDIR}" || return 1

  # Stub herdr: records its argv, validates nothing, reports a clean config.
  cat >"${SANDBOX_BIN}/herdr" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"${BATS_TEST_TMPDIR}/herdr.calls"
case "\$1" in
  config) [[ -n "\${HERDR_CONFIG_CHECK_OUTPUT:-}" ]] && printf '%s\n' "\${HERDR_CONFIG_CHECK_OUTPUT}"; exit 0 ;;
  --version) echo "herdr 9.9.9" ;;
esac
exit 0
EOF
  chmod +x "${SANDBOX_BIN}/herdr"
  # A deterministic PATH: the host's own ~/.local/bin/herdr must not be
  # mistaken for this module's install.
  export PATH="${SANDBOX_BIN}:/usr/local/bin:/usr/bin:/bin"
  # Nor may a herdr-provided path count: this suite runs inside a herdr pane,
  # whose environment carries the host binary.
  unset HERDR_BIN_PATH
  : >"${BATS_TEST_TMPDIR}/herdr.calls"

  # A curl stub that "installs" herdr from the official script: what the module
  # pipes into sh only has to drop a binary on PATH.
  cat >"${SANDBOX_BIN}/curl" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"${BATS_TEST_TMPDIR}/curl.calls"
cat <<'INSTALLER'
printf '#!/usr/bin/env bash\nexit 0\n' >"\${HERDR_FAKE_BIN}/herdr"
chmod +x "\${HERDR_FAKE_BIN}/herdr"
INSTALLER
EOF
  chmod +x "${SANDBOX_BIN}/curl"
  export HERDR_FAKE_BIN="${SANDBOX_BIN}"

  source "${MODULE_ROOT}/functions.sh"
}

# The block an older release rendered, seeded the way it reached the machine.
_seed_wrapper() {
  printf '\n# >>> devbot:herdr >>>\nherdr() {\n    devbot up --owner herdr --owner-pid $$\n}\n# <<< devbot:herdr <<<\n' >>"$1"
}

# `command -v herdr` must answer "missing" for the install path.
_without_herdr() {
  mv "${SANDBOX_BIN}/herdr" "${BATS_TEST_TMPDIR}/herdr.bin"
}

_with_herdr_back() {
  [[ -f "${BATS_TEST_TMPDIR}/herdr.bin" ]] && mv "${BATS_TEST_TMPDIR}/herdr.bin" "${SANDBOX_BIN}/herdr"
}

# ── Installing ───────────────────────────────────────────────────────────────

@test "install runs the official installer when herdr is missing" {
  _without_herdr

  run _herdr_install

  assert_success
  run cat "${BATS_TEST_TMPDIR}/curl.calls"
  assert_output --partial "https://herdr.dev/install.sh"
  run test -x "${SANDBOX_BIN}/herdr"
  assert_success
}

@test "an installed binary off PATH still counts as installed" {
  # The installer lands in ~/.local/bin, which is often not on PATH: a boot that
  # (or an update that) only asked `command -v` would download it again.
  _without_herdr
  mkdir -p "${HOME}/.local/bin"
  printf '#!/usr/bin/env bash\nexit 0\n' >"${HOME}/.local/bin/herdr"
  chmod +x "${HOME}/.local/bin/herdr"

  run _herdr_installed
  assert_success

  run _herdr_install
  assert_success
  assert_output --partial "already installed"
  [ ! -s "${BATS_TEST_TMPDIR}/curl.calls" ]
}

@test "install leaves an installed herdr alone" {
  run _herdr_install

  assert_success
  assert_output --partial "herdr already installed"
  [ ! -s "${BATS_TEST_TMPDIR}/curl.calls" ]
}

@test "update runs herdr's own updater when it is installed" {
  run _herdr_update_binary

  assert_success
  run cat "${BATS_TEST_TMPDIR}/herdr.calls"
  assert_output --partial "update"
}

@test "update installs when herdr is missing" {
  _without_herdr

  run _herdr_update_binary

  assert_success
  run cat "${BATS_TEST_TMPDIR}/curl.calls"
  assert_output --partial "https://herdr.dev/install.sh"
}

# ── Retiring the wrapper ─────────────────────────────────────────────────────

@test "unwire removes the block from every shell rc that carries one" {
  printf 'export A=1\n' >"${HOME}/.bashrc"
  printf 'export B=2\n' >"${HOME}/.zshrc"
  _seed_wrapper "${HOME}/.bashrc"
  _seed_wrapper "${HOME}/.zshrc"

  run _herdr_unwire_shell

  assert_success
  run cat "${HOME}/.bashrc"
  refute_output --partial "devbot:herdr"
  assert_output --partial "export A=1"
  run cat "${HOME}/.zshrc"
  refute_output --partial "devbot:herdr"
  assert_output --partial "export B=2"
}

@test "unwire leaves an rc with no block byte-identical" {
  printf 'export A=1\n' >"${HOME}/.bashrc"
  cp "${HOME}/.bashrc" "${BATS_TEST_TMPDIR}/before"

  run _herdr_unwire_shell

  assert_success
  cmp -s "${BATS_TEST_TMPDIR}/before" "${HOME}/.bashrc"
}

@test "unwire creates no rc file when neither exists" {
  run _herdr_unwire_shell

  assert_success
  [ ! -e "${HOME}/.bashrc" ]
  [ ! -e "${HOME}/.zshrc" ]
}

@test "unwire retires the owner-claiming body an older release wrote" {
  printf 'x=1\n' >"${HOME}/.bashrc"
  _seed_wrapper "${HOME}/.bashrc"

  _herdr_unwire_shell

  run cat "${HOME}/.bashrc"
  refute_output --partial "--owner herdr"
  assert_output "x=1"
}

@test "unwire strips a hand-rolled herdr function, markers or not" {
  # It calls `devbot up --owner`, which no longer exists: left in place, every
  # `herdr` launch on the machine would fail with "unknown option".
  cat >"${HOME}/.bashrc" <<'EOF'
export A=1
herdr() {
    echo hand-rolled
}
export B=2
EOF

  run _herdr_unwire_shell

  assert_success
  run cat "${HOME}/.bashrc"
  refute_output --partial "hand-rolled"
  assert_output --partial "export A=1"
  assert_output --partial "export B=2"
}

@test "unwire is byte-identical on a second run" {
  printf 'x=1\n' >"${HOME}/.bashrc"
  _seed_wrapper "${HOME}/.bashrc"
  _herdr_unwire_shell
  cp "${HOME}/.bashrc" "${BATS_TEST_TMPDIR}/first"

  _herdr_unwire_shell

  cmp -s "${BATS_TEST_TMPDIR}/first" "${HOME}/.bashrc"
}

# ── Config merge ─────────────────────────────────────────────────────────────

@test "config merge adds [ui] window_title to a fresh config" {
  run _herdr_merge_config

  assert_success
  run cat "${XDG_CONFIG_HOME}/herdr/config.toml"
  assert_output --partial "[ui]"
  assert_output --partial 'window_title = "{terminal_title}"'
}

@test "config merge leaves an existing window_title alone" {
  mkdir -p "${XDG_CONFIG_HOME}/herdr"
  printf '[ui]\nwindow_title = "{pane}"\n' >"${XDG_CONFIG_HOME}/herdr/config.toml"

  run _herdr_merge_config

  assert_success
  run cat "${XDG_CONFIG_HOME}/herdr/config.toml"
  assert_output --partial 'window_title = "{pane}"'
  refute_output --partial "{terminal_title}"
}

@test "config merge puts the key inside an existing [ui] table" {
  mkdir -p "${XDG_CONFIG_HOME}/herdr"
  printf '[ui]\nfont_size = 12\n\n[keys]\nfoo = bar\n' >"${XDG_CONFIG_HOME}/herdr/config.toml"

  _herdr_merge_config

  run cat "${XDG_CONFIG_HOME}/herdr/config.toml"
  assert_output --partial 'window_title = "{terminal_title}"'
  [ "$(grep -c '^\[ui\]' "${XDG_CONFIG_HOME}/herdr/config.toml")" -eq 1 ]
  run grep -n 'window_title' "${XDG_CONFIG_HOME}/herdr/config.toml"
  assert_output --partial "2:"
}

@test "config merge reverts a config the setting would break" {
  mkdir -p "${XDG_CONFIG_HOME}/herdr"
  printf '[ui]\nfont_size = 12\n' >"${XDG_CONFIG_HOME}/herdr/config.toml"

  export HERDR_CONFIG_CHECK_OUTPUT="parse error at line 3"
  run _herdr_merge_config
  unset HERDR_CONFIG_CHECK_OUTPUT

  assert_success
  run cat "${XDG_CONFIG_HOME}/herdr/config.toml"
  refute_output --partial "window_title"
  [ ! -e "${XDG_CONFIG_HOME}/herdr/config.toml.devbot-bak" ]
}

@test "config merge ignores an unqualified window_title under another table" {
  # `[other] window_title` is a different key: treating it as the UI setting
  # would silently skip the merge the module exists to perform.
  mkdir -p "${XDG_CONFIG_HOME}/herdr"
  printf '[other]\nwindow_title = "x"\n' >"${XDG_CONFIG_HOME}/herdr/config.toml"

  run _herdr_merge_config

  assert_success
  run cat "${XDG_CONFIG_HOME}/herdr/config.toml"
  assert_output --partial "[ui]"
  assert_output --partial 'window_title = "{terminal_title}"'
}

@test "config merge accepts the dotted ui.window_title form" {
  mkdir -p "${XDG_CONFIG_HOME}/herdr"
  printf 'ui.window_title = "{pane}"\n' >"${XDG_CONFIG_HOME}/herdr/config.toml"

  run _herdr_merge_config

  assert_success
  assert_output --partial "already configured"
  run cat "${XDG_CONFIG_HOME}/herdr/config.toml"
  refute_output --partial "{terminal_title}"
}

@test "config merge reloads a running server" {
  _herdr_merge_config

  run cat "${BATS_TEST_TMPDIR}/herdr.calls"
  assert_output --partial "server reload-config"
}

@test "config merge calls the resolved binary, not the bare name" {
  # The installer lands herdr off PATH: a bare `herdr` would silently skip both
  # the validation and the reload.
  _without_herdr
  mkdir -p "${HOME}/.local/bin"
  cat >"${HOME}/.local/bin/herdr" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"${BATS_TEST_TMPDIR}/herdr.calls"
exit 0
EOF
  chmod +x "${HOME}/.local/bin/herdr"

  _herdr_merge_config

  run cat "${BATS_TEST_TMPDIR}/herdr.calls"
  assert_output --partial "config check"
  assert_output --partial "server reload-config"
}

# ── Gate ─────────────────────────────────────────────────────────────────────

@test "a disabled module installs nothing and still retires the wrapper" {
  echo '{"modules": {"herdr": false}}' >"${DEV_BOT_GLOBAL_CONFIG}"
  printf 'x=1\n' >"${HOME}/.bashrc"
  _seed_wrapper "${HOME}/.bashrc"
  _without_herdr

  run _herdr_main install

  assert_success
  assert_output --partial "herdr module disabled"
  [ ! -s "${BATS_TEST_TMPDIR}/curl.calls" ]
  run cat "${HOME}/.bashrc"
  refute_output --partial "devbot:herdr"

  _with_herdr_back
}

@test "an enabled module runs the whole sequence" {
  printf 'x=1\n' >"${HOME}/.bashrc"
  _seed_wrapper "${HOME}/.bashrc"
  _without_herdr

  run _herdr_main install

  assert_success
  assert_output --partial "herdr wrapper retired from ~/.bashrc"
  run cat "${HOME}/.bashrc"
  refute_output --partial "devbot:herdr"
  [ -f "${XDG_CONFIG_HOME}/herdr/config.toml" ]
}

# ── Guards around the user's shell rc ───────────────────────────────────────

@test "a managed block missing its end marker leaves the rc byte-identical" {
  # An unpaired marker is a damaged file: removing from it to EOF would eat the
  # user's rc, so nothing is touched.
  printf 'x=1\n# >>> devbot:herdr >>>\nherdr() { echo old; }\ny=2\n' >"${HOME}/.bashrc"
  cp "${HOME}/.bashrc" "${BATS_TEST_TMPDIR}/first"

  run _herdr_unwire_shell

  assert_success
  assert_output --partial "could not retire"
  cmp -s "${BATS_TEST_TMPDIR}/first" "${HOME}/.bashrc"
}

@test "a config that cannot be written is left at its previous content" {
  mkdir -p "${XDG_CONFIG_HOME}/herdr"
  printf '[ui]\nfont_size = 12\n' >"${XDG_CONFIG_HOME}/herdr/config.toml"
  chmod 444 "${XDG_CONFIG_HOME}/herdr/config.toml"

  run _herdr_merge_config

  assert_success
  assert_output --partial "could not write"
  chmod 644 "${XDG_CONFIG_HOME}/herdr/config.toml"
  run cat "${XDG_CONFIG_HOME}/herdr/config.toml"
  assert_output --partial "font_size = 12"
  refute_output --partial "window_title"
  [ ! -e "${XDG_CONFIG_HOME}/herdr/config.toml.devbot-bak" ]
}

# ── Config merge against a config that is already broken ────────────────────

@test "a config that already fails to parse is left alone and named" {
  mkdir -p "${XDG_CONFIG_HOME}/herdr"
  printf 'font_size = = 12\n' >"${XDG_CONFIG_HOME}/herdr/config.toml"
  cp "${XDG_CONFIG_HOME}/herdr/config.toml" "${BATS_TEST_TMPDIR}/first"
  export HERDR_CONFIG_CHECK_OUTPUT="config parse error: TOML parse error at line 1, column 12"

  run _herdr_merge_config

  assert_success
  assert_output --partial "does not parse already"
  assert_output --partial "TOML parse error at line 1"
  cmp -s "${BATS_TEST_TMPDIR}/first" "${XDG_CONFIG_HOME}/herdr/config.toml"
  unset HERDR_CONFIG_CHECK_OUTPUT
}
