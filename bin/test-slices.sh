#!/usr/bin/env bash
# =============================================================================
# bin/test-slices.sh
# Print the BATS files that belong to one slice of the CI test split.
#
# The `test-slice` job in .github/workflows/ci.yml runs the BATS suite as a
# build matrix, each job taking one slice via `make test-bats-slice SLICE=n`.
# The partition is computed here, never listed, so a new test file is picked up
# without registering it anywhere.
#
# Each file is weighted by its measured wall-clock duration from
# bin/test-slice-weights.tsv (refresh with bin/measure-slice-weights.sh). A file
# the table does not know — a test file added since the last measurement — falls
# back to a formula, scaled by the measured average so it slots into the load.
#
# Usage: bin/test-slices.sh <slice> [slices]
#   slice   1-based slice number to print
#   slices  number of slices to split into (default 11)
#
# Paths are printed one per line, spaces and all, so a filename containing a
# newline is not supported — as with the rest of the line-oriented tooling here.
#
# bin/tests/ci_slices_tests.bats guards the result: every BATS file in exactly
# one slice, and no slice much slower than the others.
# =============================================================================

set -euo pipefail

readonly SLICES_DEFAULT=11

# Fallback weight for a file the duration table does not list: cases plus one
# per 4 KB of test code, scaled to milliseconds by the measured average cost of
# one such unit (measured 2026-12-17, 308 files: 722 ms).
readonly BYTES_PER_WEIGHT_UNIT=4096
readonly FALLBACK_MS_PER_WEIGHT_UNIT=722

# The CI runner executes each slice with two BATS workers (`bats --jobs` reads
# the runner's two CPUs), so a slice finishes when its files finish on two
# workers — the makespan of its assignment, never the sum of its durations.
readonly WORKERS_PER_SLICE=2

usage_error() {
  echo "ERROR: $*" >&2
  exit 2
}

slice="${1:-}"
slices="${2:-${SLICES_DEFAULT}}"

case "${slices}" in
  '' | *[!0-9]*)
    usage_error "slices must be a positive number (got '${slices}')"
    ;;
esac
case "${slice}" in
  '' | *[!0-9]*)
    usage_error "slice must be a number from 1 to ${slices} (got '${slice}')"
    ;;
esac
if [ "${slices}" -lt 1 ] || [ "${slice}" -lt 1 ] || [ "${slice}" -gt "${slices}" ]; then
  usage_error "slice must be a number from 1 to ${slices} (got '${slice}')"
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${root}"

# The same roots `make test` runs, resolved through git so an untracked scratch
# file is never handed to bats. Every path starts with bin/ or src/, so none can
# be mistaken for a bats option.
mapfile -t files < <(git -c core.quotePath=false ls-files 'bin/*.bats' 'src/*.bats')
if [ "${#files[@]}" -eq 0 ]; then
  usage_error "git ls-files found no .bats files — not a repo checkout?"
fi

# Measured durations in milliseconds, keyed by path. A header line or malformed
# row is ignored, so the comment header never becomes a weight.
declare -A measured=()
weights_file="${root}/bin/test-slice-weights.tsv"
if [ -r "${weights_file}" ]; then
  while IFS=$'\t' read -r duration path; do
    case "${duration}" in '' | *[!0-9]*) continue ;; esac
    [[ -n "${path:-}" ]] || continue
    measured["${path}"]="${duration}"
  done < "${weights_file}"
fi

# Weight and path, tab-separated. LC_ALL=C pins the tie-break so every slice is
# computed identically whatever the runner's locale.
weighted=()
for file in "${files[@]}"; do
  if [ -n "${measured[${file}]:-}" ]; then
    weight="${measured[${file}]}"
  else
    cases="$(grep -c -e '^[[:blank:]]*@test' -- "${file}" || true)"
    weight=$(((cases + $(wc -c < "${file}") / BYTES_PER_WEIGHT_UNIT) * FALLBACK_MS_PER_WEIGHT_UNIT))
  fi
  weighted+=("${weight}"$'\t'"${file}")
done
mapfile -t ranked < <(printf '%s\n' "${weighted[@]}" | LC_ALL=C sort -t $'\t' -k1,1nr -k2,2)

# Heaviest first into the least-loaded worker bin — the longest-processing-time
# heuristic, which is why the jobs finish within seconds of each other. The
# suite is packed onto slices * WORKERS_PER_SLICE bins, then the bins are paired
# into slices (least-loaded pairs first): the slice carrying the heaviest file
# ends last, and every other slice takes about the same wall clock.
bins=$((slices * WORKERS_PER_SLICE))
load=()
bin_of=()
for ((i = 0; i < bins; i++)); do load[i]=0; done
idx=0
for record in "${ranked[@]}"; do
  weight="${record%%$'\t'*}"
  target=0
  for ((i = 1; i < bins; i++)); do
    if ((load[i] < load[target])); then target=$i; fi
  done
  load[target]=$((load[target] + weight))
  bin_of[idx]="${target}"
  idx=$((idx + 1))
done

# Pair the bins into slices, least-loaded bin first; each pair is one slice.
bin_order=()
mapfile -t bin_order < <(
  for ((i = 0; i < bins; i++)); do printf '%s\t%s\n' "${load[i]}" "${i}"; done |
    LC_ALL=C sort -t $'\t' -k1,1n -k2,2n | cut -f2
)
slice_of_bin=()
for ((i = 0; i < bins; i++)); do
  slice_of_bin[bin_order[i]]=$((i / WORKERS_PER_SLICE + 1))
done

# Print this slice's files in ranked order — heaviest first — so bats starts the
# longest ones on its workers straight away.
idx=0
for record in "${ranked[@]}"; do
  path="${record#*$'\t'}"
  if [ "${slice_of_bin[bin_of[idx]]}" -eq "${slice}" ]; then printf '%s\n' "${path}"; fi
  idx=$((idx + 1))
done
