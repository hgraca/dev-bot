#!/usr/bin/env bats
# =============================================================================
# src/_shared/tests/bash-floor_tests.bats
# The shell floor is one number: bash 5.2. This file holds the invariant that
# used to be a false "3.2-safe" claim in the GATE headers.
#
#   - every tracked bash script parses under the floor, so a new script cannot
#     quietly raise it (the runner's bash is newer and would not notice);
#   - every shell below it is refused by the shared library, and the floor
#     itself still loads;
#   - an older shell is refused by a real entry point with a message naming
#     the version, never a syntax error from inside functions.sh;
#   - no tracked policy surface claims the retired floor again.
#
# General bash facts (macOS ships 3.2) are not policy claims; this file guards
# the files that state what dev-bot supports.
#
# The checks need a container for each exact bash version.
# =============================================================================

setup_file() {
  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../.." && pwd)"

  # Every tracked bash script: .sh and .bash, plus tracked files whose first
  # line is a bash shebang (bin/devbot, the opencodebase-index stubs). Scanned
  # once per file: in setup() it ran before every test and dominated the run.
  # The shebang probe reads the first line with the builtin, no fork per file.
  (
    cd "${PROJECT_ROOT}" || exit 1
    git ls-files '*.sh' '*.bash'
    git ls-files -z | while IFS= read -r -d '' f; do
      case "${f}" in *.sh | *.bash) continue ;; esac
      # read returns 1 at EOF without a trailing newline even though it filled
      # `first`, so only an empty first line (an empty file) has no shebang.
      first=""
      IFS= read -r first <"${f}" || true
      [[ -n "${first}" && "${first}" =~ ^#!\ *([^\ ]*/)?(env\ +)?bash ]] &&
        printf '%s\n' "${f}"
    done
  ) | sort -u >"${BATS_FILE_TMPDIR}/scripts"
}

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../.." && pwd)"
  FLOOR="5.2"
  FLOOR_IMAGE="bash:5.2"
  BELOW_FLOOR_IMAGES="3.2 5.0 5.1"
}

_require_docker() {
  command -v docker >/dev/null 2>&1 ||
    skip "docker is required for the bash ${1} container check"
  docker info >/dev/null 2>&1 ||
    skip "no docker daemon for the bash ${1} container check"
}

@test "every tracked bash script parses under the floor (bash 5.2)" {
  _require_docker "${FLOOR}"

  # Anchors: the scan must reach a .sh, a .bash, the extensionless entry point
  # and the fixture tree. A broken sweep would otherwise shrink silently.
  local anchor
  for anchor in bin/devbot install.sh src/_shared/functions.sh \
    src/_shared/tests/lib/scenario.bash tests/test-project/test-lib.sh; do
    grep -qxF "${anchor}" "${BATS_FILE_TMPDIR}/scripts" || {
      echo "the script scan missed ${anchor}"
      return 1
    }
  done

  run docker run --rm --network none \
    -v "${PROJECT_ROOT}:/repo:ro,z" \
    -v "${BATS_FILE_TMPDIR}:/list:ro,z" \
    "${FLOOR_IMAGE}" bash -c '
      fail=0
      while IFS= read -r f; do
        bash -n "/repo/${f}" 2>/dev/null || { printf "does not parse: %s\n" "${f}"; fail=1; }
      done < /list/scripts
      exit "${fail}"
    '

  assert_success
}

@test "the shared library refuses every shell under the floor" {
  _require_docker "${FLOOR}"

  local version
  for version in ${BELOW_FLOOR_IMAGES}; do
    run docker run --rm --network none -v "${PROJECT_ROOT}:/repo:ro,z" \
      "bash:${version}" bash -c '
        out="$(source /repo/src/_shared/functions.sh 2>&1)" && exit 0
        printf "%s\n" "${out}"
        case "${out}" in
          *"5.2"*) exit 1 ;;
          *) exit 2 ;;
        esac
      '

    # 1 = refused and named the floor, 2 = wrong message, 0 = it loaded.
    [ "${status}" -eq 1 ] || {
      echo "bash:${version} was not refused with the floor (status ${status})"
      echo "${output}"
      return 1
    }
  done
}

@test "the floor itself still loads (bash 5.2)" {
  _require_docker "${FLOOR}"

  run docker run --rm --network none -v "${PROJECT_ROOT}:/repo:ro,z" \
    "${FLOOR_IMAGE}" bash -c '
      source /repo/src/_shared/functions.sh && printf "loaded\n"
    '

  assert_success
  assert_output --partial "loaded"
}

@test "the entry points inherit the refusal" {
  _require_docker "${FLOOR}"

  # release.mcp.sh sources the library for the gate alone; a tool that forgets the
  # source would run here instead of refusing.
  run docker run --rm --network none -v "${PROJECT_ROOT}:/repo:ro,z" \
    "bash:3.2" bash -c '
      fail=0
      for s in bin/devbot src/agentic/git/tools/release.mcp.sh; do
        out="$(bash "/repo/${s}" help 2>&1)" && {
          printf "%s ran below the floor\n" "${s}"
          fail=1
          continue
        }
        case "${out}" in
          *"5.2"*) ;;
          *)
            printf "%s refused without naming the floor: %s\n" "${s}" "${out}"
            fail=1
            ;;
        esac
      done
      exit "${fail}"
    '

  assert_success
}

@test "make asserts the floor and ignores a local include's shell" {
  local work="${BATS_TEST_TMPDIR}/make"
  mkdir -p "${work}/bin"
  cp "${PROJECT_ROOT}/Makefile" "${work}/"
  printf '#!/bin/sh\nexit 1\n' > "${work}/bin/bash"
  chmod +x "${work}/bin/bash"

  # An old bash first on PATH is refused at parse time, not when a recipe fails.
  run env PATH="${work}/bin:${PATH}" make -s -C "${work}" help
  assert_failure
  assert_output --partial "requires bash >= 5.2"

  # A local include is the documented override hook; it cannot pick the shell
  # after the probe, so the floor still holds.
  printf 'SHELL := /nonexistent/bash\n' > "${work}/Makefile.local.mk"
  run env PATH="${PATH}" make -s -C "${work}" help
  assert_success
}

@test "no tracked policy surface claims a shell below the floor" {
  cd "${PROJECT_ROOT}" || return 1

  # git grep exits 1 when nothing matches — that is the passing case. This file
  # names the retired claim, so it is excluded from its own search.
  run git grep -inE '3\.2-safe|3\.2 compatible|bash[ -]3\.2|bash 4\+' -- \
    src bin install.sh README.md Makefile .agents/memory/active \
    ':!src/_shared/tests/bash-floor_tests.bats'

  assert_failure
  refute_output
}

@test "every surface that states the floor names 5.2" {
  cd "${PROJECT_ROOT}" || return 1

  # grep -L prints the files WITHOUT a match and exits 0 when any is missing,
  # so an empty output means every surface carries the floor.
  run grep -L '5\.2' \
    src/_shared/functions.sh Makefile README.md install.sh \
    src/agentic/git/tools/worktree.sh src/agentic/git/tools/release.mcp.sh \
    src/agentic/git/tools/git.sh src/agentic/git/tools/tag.mcp.sh

  # grep -L exits 0 even when it lists a file, so the EMPTY output is the
  # assertion: a listed name is a surface that lost the floor.
  [ -z "${output}" ] || {
    echo "these files do not name the ${FLOOR} floor:"
    echo "${output}"
    return 1
  }
}
