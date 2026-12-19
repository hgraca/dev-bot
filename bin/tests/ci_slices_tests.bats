#!/usr/bin/env bats
# =============================================================================
# bin/tests/ci_slices_tests.bats
# Tree-wide conventions for the CI test job's BATS slices.
#
# The `test-slice` job in .github/workflows/ci.yml runs the BATS suite as eleven
# parallel jobs (a build matrix), each taking `make test-bats-slice SLICE=n`.
# The partition is computed by bin/test-slices.sh, never listed, so a new test
# file cannot be forgotten — but a broken partition would still pass CI while
# silently not running someone's tests, and a broken handoff to bats would pass
# while running everything eleven times. These are repo-level guards, not
# behavioural tests: they fail the moment either stops holding.
# =============================================================================

PROJECT_ROOT="$(cd "$(dirname "${BATS_TEST_FILENAME}")/../.." && pwd)"
# Must match the `slice:` matrix in .github/workflows/ci.yml.
SLICES=11

setup_file() {
  local slice
  for slice in $(seq 1 "${SLICES}"); do
    "${PROJECT_ROOT}/bin/test-slices.sh" "${slice}" "${SLICES}" >"${BATS_FILE_TMPDIR}/slice-${slice}"
  done
}

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert
}

# The files assigned to slice $1, one per line, as paths relative to the repo root.
_slice_files() {
  cat "${BATS_FILE_TMPDIR}/slice-$1"
}

# All BATS files the suite runs, one per line, as bin/test-slices.sh reports them.
_all_files() {
  (cd "${PROJECT_ROOT}" && git -c core.quotePath=false ls-files 'bin/*.bats' 'src/*.bats' | LC_ALL=C sort)
}

# Run a command with make's own plumbing stripped from the environment. This
# guard test runs inside a slice, i.e. under `make test-bats-slice`, which
# exports SLICE, BATS_FILES_FILE and MAKEFLAGS (including that SLICE) into every
# recipe — inherited, they would make the invocation under test exercise the
# outer slice instead of the one the test constructs.
_make_clean() {
  env -u SLICE -u BATS_FILES_FILE -u MAKEFLAGS -u MFLAGS -u MAKELEVEL "$@"
}

@test "the slices cover every BATS file exactly once" {
  local covered expected
  covered="$(for slice in $(seq 1 "${SLICES}"); do _slice_files "${slice}"; done | LC_ALL=C sort)"
  expected="$(_all_files)"

  [ -n "${expected}" ] || {
    echo "git ls-files found no .bats files — not a repo checkout?"
    return 1
  }
  if [ "${covered}" != "${expected}" ]; then
    echo "the slices do not partition the BATS suite; missing from every slice:"
    comm -13 <(echo "${covered}") <(echo "${expected}")
    echo "assigned more than once:"
    echo "${covered}" | uniq -d
    return 1
  fi
}

# Weight a file lists in bin/test-slice-weights.tsv, or the script's fallback
# formula when the table does not list it.
_weight_of() {
  local file="$1" w
  w="$(awk -F'\t' -v f="${file}" '$1 ~ /^[0-9]+$/ && $2 == f { print $1; exit }' \
    "${PROJECT_ROOT}/bin/test-slice-weights.tsv")"
  if [ -n "${w}" ]; then printf '%s' "${w}"; else _fallback_weight "${file}"; fi
}

_fallback_weight() {
  local file="$1"
  echo $((( $(grep -c -e '^[[:blank:]]*@test' -- "${PROJECT_ROOT}/${file}" || true) +
    $(wc -c <"${PROJECT_ROOT}/${file}") / 4096 ) * 722))
}

@test "the slices finish about together under a two-worker runner" {
  # A slice's wall clock is the makespan of its files on two BATS workers (the
  # CI runner's CPU count), not the sum of its durations: the files arrive
  # heaviest first, so walking them into the lighter worker is the schedule the
  # runner runs. Bound it by the larger of the heaviest file (which no schedule
  # can split) and an even share of the suite over all workers; a slice outside
  # means the partition stopped partitioning and the job's wall clock regressed.
  local slice file weight total files_total largest ceiling floor
  local workers=2 bins
  local -A weights=()
  while IFS=$'\t' read -r weight file; do
    case "${weight}" in '#'*) continue ;; esac
    [ -n "${file:-}" ] || continue
    weights["${file}"]="${weight}"
  done <"${PROJECT_ROOT}/bin/test-slice-weights.tsv"
  files_total=0
  largest=0
  while IFS= read -r file; do
    weight="${weights[${file}]:-}"
    if [ -z "${weight}" ]; then weight="$(_fallback_weight "${file}")"; fi
    weights["${file}"]="${weight}"
    files_total=$((files_total + weight))
    [ "${weight}" -gt "${largest}" ] && largest="${weight}"
  done < <(_all_files)
  bins=$((SLICES * workers))
  ceiling=$((files_total / bins + 1))
  [ "${largest}" -gt "${ceiling}" ] && ceiling="${largest}"
  ceiling=$((ceiling * 6 / 5))
  floor=$((files_total * 3 / (5 * bins)))
  for slice in $(seq 1 "${SLICES}"); do
    local first=0 second=0
    while IFS= read -r file; do
      [ -n "${file}" ] || continue
      weight="${weights[${file}]}"
      if [ "${first}" -le "${second}" ]; then first=$((first + weight)); else second=$((second + weight)); fi
    done < <(_slice_files "${slice}")
    total=$((first > second ? first : second))
    if [ "${total}" -gt "${ceiling}" ] || [ "${total}" -lt "${floor}" ]; then
      echo "slice ${slice} makespan ${total} ms of ${files_total}, outside ${floor}..${ceiling}"
      return 1
    fi
  done
}

@test "the duration table lists only numeric rows for tracked BATS files" {
  local rows=0 line=0 weight file
  while IFS=$'\t' read -r weight file || [ -n "${weight}" ]; do
    line=$((line + 1))
    case "${weight}" in '#'*) continue ;; esac
    [ -n "${weight:-}" ] || {
      echo "line ${line}: empty row"
      return 1
    }
    case "${weight}" in *[!0-9]*)
      echo "line ${line}: non-numeric duration ${weight}"
      return 1
      ;;
    esac
    [ -n "${file:-}" ] || {
      echo "line ${line}: no path"
      return 1
    }
    git -C "${PROJECT_ROOT}" ls-files --error-unmatch -- "${file}" >/dev/null 2>&1 || {
      echo "line ${line}: ${file} is not a tracked file"
      return 1
    }
    rows=$((rows + 1))
  done <"${PROJECT_ROOT}/bin/test-slice-weights.tsv"
  [ "${rows}" -gt 0 ] || {
    echo "the duration table is empty"
    return 1
  }
}

@test "an out-of-range or missing SLICE fails instead of running nothing" {
  local slice
  for slice in "" 0 12 all; do
    run _make_clean sh -c "cd '${PROJECT_ROOT}' && make -s test-bats-slice ${slice:+SLICE=${slice}} FILES_ONLY=1"
    [ "${status}" -ne 0 ] || {
      echo "SLICE='${slice}' exited 0 — a workflow typo would run an empty slice"
      return 1
    }
  done
}

# The eleven slices only buy speed if `test-bats` runs the list it is handed. If
# it falls back to the whole tree, every job runs the full suite, stays green,
# and the split silently does nothing — so record what bats is actually given.
@test "test-bats runs the listed files, not the whole tree" {
  local shim="${BATS_TEST_TMPDIR}/shim" argv="${BATS_TEST_TMPDIR}/argv"
  _bats_shim "${shim}"
  printf '%s\n' "bin/tests/a_tests.bats" "src/b_tests.bats" >"${BATS_TEST_TMPDIR}/files"

  _make_clean env BATS_ARGV_FILE="${argv}" PATH="${shim}:${PATH}" \
    make -s -C "${PROJECT_ROOT}" test-bats BATS_FILES_FILE="${BATS_TEST_TMPDIR}/files"

  run cat "${argv}"
  assert_success
  assert_line "bin/tests/a_tests.bats"
  assert_line "src/b_tests.bats"
  refute_line "-r"
}

@test "test-bats falls back to the whole tree when given no list" {
  local shim="${BATS_TEST_TMPDIR}/shim" argv="${BATS_TEST_TMPDIR}/argv"
  _bats_shim "${shim}"

  _make_clean env BATS_ARGV_FILE="${argv}" PATH="${shim}:${PATH}" \
    make -s -C "${PROJECT_ROOT}" test-bats

  run cat "${argv}"
  assert_success
  # The fallback is the full file list, ranked heaviest-first — not a `-r`
  # recursion, which would hand bats discovery order and cost ~50% more wall
  # clock. Every test file must still be in it.
  refute_line "-r"
  local expected
  expected="$(cd "${PROJECT_ROOT}" && git ls-files 'bin/*.bats' 'src/*.bats' | wc -l)"
  assert_equal "$(grep -c '\.bats$' <<<"${output}")" "${expected}"
  assert_line "bin/tests/ci_slices_tests.bats"
}

# A fake `bats` that records its arguments to $BATS_ARGV_FILE and succeeds, so a
# test can assert what test-bats invoked without running the suite.
_bats_shim() {
  mkdir -p "$1"
  cat >"$1/bats" <<'SHIM'
#!/bin/sh
printf '%s\n' "$@" > "${BATS_ARGV_FILE}"
SHIM
  chmod +x "$1/bats"
}

@test "the one-slice list is ranked, not alphabetical" {
  # `make test` hands bats this list; the ranking is what keeps the slow files
  # off the end of the run. Pin it: same set as git knows, in weight order.
  run bash "${PROJECT_ROOT}/bin/test-slices.sh" 1 1
  assert_success

  local listed ranked
  listed="$(sort <<<"${output}")"
  ranked="$(sort <<<"$(cd "${PROJECT_ROOT}" && git ls-files 'bin/*.bats' 'src/*.bats')")"
  assert_equal "${listed}" "${ranked}"

  # Heaviest first: the weight is the measured duration (or the fallback
  # formula), so the head of the list cannot weigh less than the tail.
  local first last first_weight last_weight
  first="$(head -1 <<<"${output}")"
  last="$(tail -1 <<<"${output}")"
  first_weight="$(_weight_of "${first}")"
  last_weight="$(_weight_of "${last}")"
  [ "${first_weight}" -ge "${last_weight}" ]
}
