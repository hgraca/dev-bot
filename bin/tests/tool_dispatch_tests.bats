#!/usr/bin/env bats
# =============================================================================
# bin/tests/tool_dispatch_tests.bats
# Tests for `devbot tool` dispatch: only scripts that declare a
# `# description:` line are tools. A sourced library that merely lives in a
# tools/ dir (git.sh, functions.sh) must be rejected as "unknown tool", never
# exec'd — running it just defines functions and exits 0, which looked like a
# tool that silently produced no output.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  PROJECT_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  SANDBOX="$(mktemp -d)"
  mkdir -p "${SANDBOX}/bin" "${SANDBOX}/src/_shared"

  # The real launcher, with its _shared dependencies.
  cp "${PROJECT_ROOT}/src/_shared/functions.sh" "${SANDBOX}/src/_shared/functions.sh"
  cp "${PROJECT_ROOT}/src/_shared/read_jsonc.py" "${SANDBOX}/src/_shared/read_jsonc.py"
  cp "${PROJECT_ROOT}/src/_shared/resolve_project.py" "${SANDBOX}/src/_shared/resolve_project.py"
  cp "${PROJECT_ROOT}/bin/devbot" "${SANDBOX}/bin/devbot"

  mkdir -p "${SANDBOX}/src/agentic/demo/tools" "${SANDBOX}/src/agentic/git/tools"

  # A real tool: declares a description header.
  cat > "${SANDBOX}/src/agentic/demo/tools/real.sh" <<'EOF'
#!/usr/bin/env bash
# description: a real tool
echo "real-ran $*"
EOF
  chmod +x "${SANDBOX}/src/agentic/demo/tools/real.sh"

  # A sourced library: no description header, entrypoint that does nothing.
  cat > "${SANDBOX}/src/agentic/demo/tools/lib.sh" <<'EOF'
#!/usr/bin/env bash
# a sourced library — no description header
_lib() { :; }
main() { _lib; }
main "$@"
EOF
  chmod +x "${SANDBOX}/src/agentic/demo/tools/lib.sh"

  # The real-world shape: git.sh is sourced by tag.mcp.sh/release.mcp.sh, not a tool.
  cat > "${SANDBOX}/src/agentic/git/tools/git.sh" <<'EOF'
#!/usr/bin/env bash
# a sourced library — no description header
git_lib() { :; }
EOF
  chmod +x "${SANDBOX}/src/agentic/git/tools/git.sh"

  export DEV_BOT_ROOT="${SANDBOX}"
}

teardown() {
  rm -rf "${SANDBOX}"
}

@test "a script with a description header dispatches as a tool" {
  run bash "${SANDBOX}/bin/devbot" tool real --flag
  assert_success
  assert_output --partial "real-ran --flag"
}

@test "a library in tools/ without a description is rejected" {
  run bash "${SANDBOX}/bin/devbot" tool lib
  assert_failure
  assert_output --partial "unknown tool 'lib'"
}

@test "the sourced git.sh library is not dispatchable as 'git'" {
  run bash "${SANDBOX}/bin/devbot" tool git
  assert_failure
  assert_output --partial "unknown tool 'git'"
}

@test "the tool listing includes tools and omits libraries" {
  run bash "${SANDBOX}/bin/devbot" tool
  assert_output --partial "  real"
  refute_output --partial "  lib"
  refute_output --partial "  git"
}
