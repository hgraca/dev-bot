#!/usr/bin/env bats
# Guards for the failures that make a forensics run look successful while
# producing nothing: an engine `doctor` blesses but `units` refuses, a mine
# that extracts no units and still exits 0, and a transient GitHub 5xx that
# costs a whole repo its PR history.

setup() {
  MODULE="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"
  TOOL="${MODULE}/tools/forensics.sh"
  TS_PLUGIN="${MODULE}/langs/ts/plugin.sh"
  GH_PLUGIN="${MODULE}/sources/github/plugin.py"
}

@test "doctor refuses a typescript engine that units would reject" {
  local project="${BATS_TEST_TMPDIR}/ts7"
  mkdir -p "${project}/node_modules/typescript"
  echo '{"version":"7.0.2"}' >"${project}/node_modules/typescript/package.json"

  run bash "${TS_PLUGIN}" doctor --project "${project}"
  [ "$status" -eq 1 ]
  [[ "$output" == *"not supported"* ]]
  [[ "$output" == *'"ok": false'* ]]
  # The collector reads engine.via to tell a fixable scratch engine from a pin.
  [[ "$output" == *'"via": "project"'* ]]
}

@test "doctor still blesses a supported typescript engine" {
  local project="${BATS_TEST_TMPDIR}/ts5"
  mkdir -p "${project}/node_modules/typescript"
  echo '{"version":"5.9.3"}' >"${project}/node_modules/typescript/package.json"

  run bash "${TS_PLUGIN}" doctor --project "${project}"
  [ "$status" -eq 0 ]
  [[ "$output" == *'"ok": true'* ]]
}
