#!/usr/bin/env bats
# =============================================================================
# bin/tests/init_registration_tests.bats
#
# `devbot init` appends the project to the install's global config so later
# runs can find it. A linked worktree is not a project of its own — the main
# checkout it belongs to is — and registering one pollutes the registry with a
# path that disappears the day the task is done, which a later `install`/`init
# --all` then tries to wire.
#
# Production init.sh with `main "$@"` stripped, so sourcing it only defines
# functions; it resolves DEV_BOT_ROOT from its own path, so the sandbox is the
# install.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  PROJECT_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  SANDBOX="$(mktemp -d)"
  SANDBOX="$(cd "${SANDBOX}" && pwd -P)"
  mkdir -p "${SANDBOX}/bin" "${SANDBOX}/src/_shared"

  sed '/^main "\$@"/d' "${PROJECT_ROOT}/bin/init.sh" > "${SANDBOX}/bin/init-flow.sh"
  cp "${PROJECT_ROOT}/src/_shared/add_project.py" "${SANDBOX}/src/_shared/add_project.py"
  cp "${PROJECT_ROOT}/src/_shared/read_jsonc.py" "${SANDBOX}/src/_shared/read_jsonc.py"

  cat > "${SANDBOX}/src/_shared/functions.sh" <<'STUB'
#!/usr/bin/env bash
_skip() { echo "SKIP: $*"; }
_info() { echo "INFO: $*"; }
_ok() { echo "OK: $*"; }
_warn() { echo "WARN: $*"; }
STUB

  export DEV_BOT_GLOBAL_CONFIG="${SANDBOX}/.devbot.global.jsonc"
  printf '{ "projects": [] }\n' > "${DEV_BOT_GLOBAL_CONFIG}"

  # shellcheck source=/dev/null
  source "${SANDBOX}/bin/init-flow.sh"

  REPO="${SANDBOX}/repo"
  git init -q --initial-branch=main "${REPO}"
  git -C "${REPO}" -c user.email=t@t -c user.name=T commit -q --allow-empty -m base
}

teardown() {
  rm -rf "${SANDBOX:-}" 2>/dev/null || true
}

# The registered paths, one per line.
_projects() {
  python3 -c 'import json,sys; [print(p) for p in json.load(open(sys.argv[1]))["projects"]]' \
    "${DEV_BOT_GLOBAL_CONFIG}"
}

@test "a linked worktree is not registered in the global config" {
  git -C "${REPO}" worktree add -q "${SANDBOX}/repo-wt" -b task

  run _register_in_global_config "${SANDBOX}/repo-wt"

  assert_success
  [[ "$output" == *"linked worktree is not a project"* ]] || fail "expected the skip (got: $output)"
  run _projects
  assert_output ""
}

@test "the main checkout is still registered" {
  run _register_in_global_config "${REPO}"

  assert_success
  run _projects
  assert_output "${REPO}"
}

@test "a subdirectory of a checkout is still registered" {
  # A nested project is supported (`init --all`, the resolver, force-push), and
  # git reports its common dir as "../.git" from below the toplevel.
  mkdir -p "${REPO}/apps/api"

  run _register_in_global_config "${REPO}/apps/api"

  assert_success
  [[ "$output" != *"linked worktree"* ]] || fail "a subdirectory was mistaken for a worktree"
  run _projects
  assert_output "${REPO}/apps/api"
}

@test "a directory outside git is still registered" {
  mkdir -p "${SANDBOX}/plain"

  run _register_in_global_config "${SANDBOX}/plain"

  assert_success
  run _projects
  assert_output "${SANDBOX}/plain"
}
