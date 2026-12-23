#!/usr/bin/env bats
# =============================================================================
# bin/tests/install_bootstrap_tests.bats
# Tests for the root install.sh direct-install bootstrap.
#
# Validates that:
#   - --help and unknown-option handling behave
#   - the clone URL is built from --org/--repo/--host pieces, with
#     DEV_BOT_* env vars overriding literals and flags overriding env
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  PROJECT_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  INSTALL_SH="${PROJECT_ROOT}/install.sh"
}

@test "install.sh --help exits 0 and shows usage" {
  run bash "${INSTALL_SH}" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: install.sh"* ]]
}

@test "install.sh rejects unknown options" {
  run bash "${INSTALL_SH}" --bogus
  [ "$status" -ne 0 ]
  [[ "$output" == *"unknown option"* ]]
}

@test "install.sh --print-url uses canonical defaults" {
  run env -u DEV_BOT_ORG -u DEV_BOT_REPO -u DEV_BOT_HOST bash "${INSTALL_SH}" --print-url
  [ "$status" -eq 0 ]
  [ "$output" == "https://github.com/hgraca/dev-bot.git" ]
}

@test "install.sh --print-url honors --org/--repo/--host" {
  run bash "${INSTALL_SH}" --print-url --org other-org --repo other-repo --host git.example.com
  [ "$status" -eq 0 ]
  [ "$output" == "https://git.example.com/other-org/other-repo.git" ]
}

@test "install.sh --print-url honors DEV_BOT_* env vars" {
  run env DEV_BOT_ORG=env-org DEV_BOT_REPO=env-repo bash "${INSTALL_SH}" --print-url
  [ "$status" -eq 0 ]
  [ "$output" == "https://github.com/env-org/env-repo.git" ]
}

@test "install.sh flags override DEV_BOT_* env vars" {
  run env DEV_BOT_ORG=env-org bash "${INSTALL_SH}" --print-url --org flag-org
  [ "$status" -eq 0 ]
  [ "$output" == "https://github.com/flag-org/dev-bot.git" ]
}

@test "install.sh --print-url --ssh uses SSH protocol with canonical defaults" {
  run env -u DEV_BOT_ORG -u DEV_BOT_REPO -u DEV_BOT_HOST -u DEV_BOT_SSH bash "${INSTALL_SH}" --print-url --ssh
  [ "$status" -eq 0 ]
  [ "$output" == "git@github.com:hgraca/dev-bot.git" ]
}

@test "install.sh --print-url honors DEV_BOT_SSH env var" {
  run env DEV_BOT_SSH=true bash "${INSTALL_SH}" --print-url
  [ "$status" -eq 0 ]
  [ "$output" == "git@github.com:hgraca/dev-bot.git" ]
}

@test "install.sh --print-url --ssh honors --org/--repo/--host" {
  run bash "${INSTALL_SH}" --print-url --ssh --org other-org --repo other-repo --host git.example.com
  [ "$status" -eq 0 ]
  [ "$output" == "git@git.example.com:other-org/other-repo.git" ]
}

# ── Standalone ref-resolution tests ──────────────────────────────────────────
# These exercise the standalone path (clone / pull). install.sh skips it when
# run from inside a clone (PWD/bin/install.sh exists), so we copy install.sh
# into a sandbox, cd there, and mock `curl` (GitHub API) + `git` on PATH.

_setup_standalone_sandbox() {
  SANDBOX_DIR="$(mktemp -d)"
  export HOME="${SANDBOX_DIR}/home"
  mkdir -p "${HOME}"
  cp "${INSTALL_SH}" "${SANDBOX_DIR}/install.sh"

  MOCKBIN="${SANDBOX_DIR}/mockbin"
  mkdir -p "${MOCKBIN}"
  export GIT_ARGS_FILE="${SANDBOX_DIR}/git.args"
  export CURL_ARGS_FILE="${SANDBOX_DIR}/curl.args"
  : > "${GIT_ARGS_FILE}"
  : > "${CURL_ARGS_FILE}"
  export PATH="${MOCKBIN}:${PATH}"
}

_mock_git() {
  cat > "${MOCKBIN}/git" <<'MOCK'
#!/usr/bin/env bash
echo "$@" >> "${GIT_ARGS_FILE}"
if [[ "$1" == "clone" ]]; then
  # git clone ... <url> <dir> — create minimal install tree so the
  # in-repo installer + CLI link steps have something to run.
  dir="${!#}"
  mkdir -p "${dir}/bin"
  printf '#!/usr/bin/env bash\nexit 0\n' > "${dir}/bin/install.sh"
  : > "${dir}/bin/devbot"
fi
MOCK
  chmod +x "${MOCKBIN}/git"
}

# API returns a release tag
_mock_curl_with_tag() {
  cat > "${MOCKBIN}/curl" <<'MOCK'
#!/usr/bin/env bash
echo "$@" >> "${CURL_ARGS_FILE}"
echo '{"tag_name": "v1.2.3"}'
MOCK
  chmod +x "${MOCKBIN}/curl"
}

# API 404s (no releases yet)
_mock_curl_no_releases() {
  cat > "${MOCKBIN}/curl" <<'MOCK'
#!/usr/bin/env bash
echo "$@" >> "${CURL_ARGS_FILE}"
echo '{"message": "Not Found"}' >&2
exit 22
MOCK
  chmod +x "${MOCKBIN}/curl"
}

@test "install.sh standalone clones the latest release tag when no branch given" {
  _setup_standalone_sandbox
  _mock_git
  _mock_curl_with_tag
  cd "${SANDBOX_DIR}"

  run bash "${SANDBOX_DIR}/install.sh" --install-dir "${SANDBOX_DIR}/install"

  assert_success
  run cat "${GIT_ARGS_FILE}"
  assert_output --regexp 'clone --depth 1 --branch v1\.2\.3'
}

@test "install.sh standalone falls back to main when no release tag exists" {
  _setup_standalone_sandbox
  _mock_git
  _mock_curl_no_releases
  cd "${SANDBOX_DIR}"

  run bash "${SANDBOX_DIR}/install.sh" --install-dir "${SANDBOX_DIR}/install"

  assert_success
  INSTALL_OUTPUT="$output"
  run cat "${GIT_ARGS_FILE}"
  assert_output --regexp 'clone --depth 1 --branch main'
  [[ "$INSTALL_OUTPUT" == *"no release tag"* ]]
}

@test "install.sh standalone honors explicit --branch over release tag" {
  _setup_standalone_sandbox
  _mock_git
  _mock_curl_with_tag
  cd "${SANDBOX_DIR}"

  run bash "${SANDBOX_DIR}/install.sh" --install-dir "${SANDBOX_DIR}/install" --branch dev8

  assert_success
  run cat "${GIT_ARGS_FILE}"
  assert_output --regexp 'clone --depth 1 --branch dev8'
  # curl must never be consulted when a branch is explicit
  [ ! -s "${CURL_ARGS_FILE}" ]
}

@test "install.sh standalone updates an existing clone to the latest release tag" {
  _setup_standalone_sandbox
  _mock_git
  _mock_curl_with_tag
  INSTALL_DIR="${SANDBOX_DIR}/install"
  mkdir -p "${INSTALL_DIR}/.git" "${INSTALL_DIR}/bin"
  printf '#!/usr/bin/env bash\nexit 0\n' > "${INSTALL_DIR}/bin/install.sh"
  : > "${INSTALL_DIR}/bin/devbot"
  cd "${SANDBOX_DIR}"

  run bash "${SANDBOX_DIR}/install.sh" --install-dir "${INSTALL_DIR}"

  assert_success
  run cat "${GIT_ARGS_FILE}"
  assert_output --regexp 'fetch origin tag v1\.2\.3'
  assert_output --regexp 'checkout v1\.2\.3'
}

@test "install.sh standalone pulls explicit branch on existing clone" {
  _setup_standalone_sandbox
  _mock_git
  _mock_curl_with_tag
  INSTALL_DIR="${SANDBOX_DIR}/install"
  mkdir -p "${INSTALL_DIR}/.git" "${INSTALL_DIR}/bin"
  printf '#!/usr/bin/env bash\nexit 0\n' > "${INSTALL_DIR}/bin/install.sh"
  : > "${INSTALL_DIR}/bin/devbot"
  cd "${SANDBOX_DIR}"

  run bash "${SANDBOX_DIR}/install.sh" --install-dir "${INSTALL_DIR}" --branch dev8

  assert_success
  run cat "${GIT_ARGS_FILE}"
  assert_output --regexp 'pull --ff-only origin dev8'
}

# ── The shell floor, enforced before the clone ───────────────────────────────
# The root entry point runs under the host's own shell (macOS ships 3.2). It
# must refuse a shell below the floor itself, before fetching anything: the
# in-repo installer's refusal only arrives after a full clone.

_require_docker() {
  command -v docker >/dev/null 2>&1 ||
    skip "docker is required for the old-shell check"
  docker info >/dev/null 2>&1 ||
    skip "no docker daemon for the old-shell check"
}

@test "install.sh refuses an old shell before it clones" {
  _require_docker
  local target="${BATS_TEST_TMPDIR}/install-target"

  # Copied out of the checkout and run from a neutral directory, the like of
  # `curl … | bash`: DEV_BOT_ROOT is empty, so this is the clone path. Without
  # the check the repo would be fetched (here: with no network) and only
  # bin/install.sh would refuse afterwards.
  run docker run --rm --network none --user "$(id -u):$(id -g)" \
    -e HOME=/work/home \
    -v "${PROJECT_ROOT}:/repo:ro,z" \
    -v "${BATS_TEST_TMPDIR}:/work:rw,z" \
    "bash:3.2" bash -c '
      cp /repo/install.sh /work/bootstrap
      cd /work
      bash /work/bootstrap --install-dir /work/install-target \
        --org example --repo missing --host example.invalid
    '

  [ "${status}" -ne 0 ]
  assert_output --partial "requires bash >= 5.2"
  [ ! -e "${target}" ] || {
    echo "the installer created ${target} before refusing the shell"
    return 1
  }
}

@test "install.sh on a supported shell still reaches the clone step" {
  _require_docker

  # The guard is a floor, not a blanket stop: a current shell gets past it and
  # runs the clone. Git is stubbed — the image ships neither git nor curl — so
  # the run is observable, completes, and the assertion is on the clone call.
  mkdir -p "${BATS_TEST_TMPDIR}/bin" "${BATS_TEST_TMPDIR}/home"
  cat > "${BATS_TEST_TMPDIR}/bin/git" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >> /work/git-args
if [ "$1" = "clone" ]; then
  for dir in "$@"; do last="$dir"; done
  mkdir -p "$last/bin"
  printf '#!/bin/sh\nexit 0\n' >"$last/bin/install.sh"
  : >"$last/bin/devbot"
fi
STUB
  chmod +x "${BATS_TEST_TMPDIR}/bin/git"

  run docker run --rm --network none --user "$(id -u):$(id -g)" \
    -e HOME=/work/home \
    -v "${PROJECT_ROOT}:/repo:ro,z" \
    -v "${BATS_TEST_TMPDIR}:/work:rw,z" \
    "bash:5.2" bash -c '
      cp /repo/install.sh /work/bootstrap
      cd /work
      PATH=/work/bin:$PATH bash /work/bootstrap --install-dir /work/install-target \
        --org example --repo missing --host example.invalid
    '

  refute_output --partial "requires bash >= 5.2"
  assert_success
  run cat "${BATS_TEST_TMPDIR}/git-args"
  assert_output --regexp '^clone .*--branch .*example\.invalid/example/missing\.git'
}
