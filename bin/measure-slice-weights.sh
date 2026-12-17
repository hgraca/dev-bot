#!/usr/bin/env bash
# =============================================================================
# bin/measure-slice-weights.sh
# Refresh bin/test-slice-weights.tsv from CI runs' test-slice job logs.
#
# The weights are the CI runner's own durations on purpose: a developer machine
# ranks files differently (docker-backed suites especially), and balancing on
# local timings left the runner's slices uneven. Each test's TAP `in <N>ms`
# duration is summed per test file over the run's `test-slice` jobs.
#
# A single run's durations are noisy (a file can double between runs), so pass
# several runs: the table takes the per-file median across them.
#
# Usage: bin/measure-slice-weights.sh [<run-id> ...]
#   run-ids  completed CI runs to measure; default: the latest successful one
#
# Needs `gh` authenticated and able to read the repository's action logs.
# =============================================================================

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${root}"

if ! command -v gh >/dev/null 2>&1; then
  echo "ERROR: gh is required to read CI logs." >&2
  exit 1
fi

repo="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"
runs=("$@")
if [ "${#runs[@]}" -eq 0 ]; then
  latest="$(gh run list --repo "${repo}" --workflow ci.yml --limit 50 \
    --json databaseId,conclusion \
    --jq '[.[] | select(.conclusion == "success") | .databaseId][0] // empty')"
  if [ -z "${latest}" ]; then
    echo "ERROR: no successful CI run found — pass a run id." >&2
    exit 1
  fi
  runs=("${latest}")
fi

logs="$(mktemp -d)"
trap 'rm -rf "${logs}"' EXIT

for run in "${runs[@]}"; do
  mkdir -p "${logs}/${run}"
  jobs="$(gh api --paginate "repos/${repo}/actions/runs/${run}/jobs" \
    --jq '.jobs[] | select(.name | startswith("test-slice")) | .id')"
  if [ -z "${jobs}" ]; then
    echo "ERROR: run ${run} has no test-slice jobs." >&2
    exit 1
  fi
  n=0
  for job in ${jobs}; do
    n=$((n + 1))
    gh api --allow-escape-sequences "repos/${repo}/actions/jobs/${job}/logs" \
      >"${logs}/${run}/slice-${n}.log"
  done
done

WEIGHTS_OUT="bin/test-slice-weights.tsv" LOG_DIR="${logs}" ROOT="${root}" python3 - <<'PY'
import collections
import glob
import os
import re
import statistics
import subprocess

root = os.environ["ROOT"]
out = os.environ["WEIGHTS_OUT"]
files = [f for f in subprocess.check_output(
    ["git", "-C", root, "ls-files", "bin/*.bats", "src/*.bats"], text=True).split("\n") if f]


# Test names as the runner prints them: `@test` escape sequences removed.
def norm(name):
    return name.replace("\\", "")


candidates = collections.defaultdict(list)
for f in files:
    text = open(os.path.join(root, f), errors="ignore").read()
    for m in re.finditer(r'^\s*@test\s+"([^"]+)"', text, re.M):
        candidates[norm(m.group(1))].append(f)

line_re = re.compile(r"(?:ok|not ok) \d+ (.+?) in (\d+)ms")
per_run = {}
unmatched = 0
for run_dir in sorted(os.listdir(os.environ["LOG_DIR"])):
    durations = collections.defaultdict(float)
    for path in glob.glob(os.path.join(os.environ["LOG_DIR"], run_dir, "*.log")):
        for line in open(path, errors="ignore"):
            line = re.sub(r"^\S+\s+", "", line, count=1)  # gh prefixes each line
            m = line_re.search(line)
            if not m:
                continue
            name, ms = norm(m.group(1)), int(m.group(2))
            owners = candidates.get(name, [])
            if not owners:
                unmatched += 1
                continue
            for f in owners:
                durations[f] += ms / len(owners)
    per_run[run_dir] = durations

weights = {}
for f in files:
    samples = [d[f] for d in per_run.values() if f in d]
    if samples:
        weights[f] = statistics.median(samples)

header = """\
# Measured BATS file durations for bin/test-slices.sh — refresh with
# bin/measure-slice-weights.sh. One "<ms><TAB><path>" row per test file; a file
# absent here falls back to the case/size formula in bin/test-slices.sh.
"""
with open(os.path.join(root, out), "w") as fh:
    fh.write(header)
    for f, ms in sorted(weights.items()):
        fh.write(f"{round(ms)}\t{f}\n")

print(f"wrote {out}: {len(weights)} files from {len(per_run)} runs, {unmatched} unmatched tests")
PY
