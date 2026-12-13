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

  # An empty storage dir: with a scratch engine on offer the pin is skippable,
  # so this test would otherwise be reading the machine's own storage.
  run env FORENSICS_STORAGE_DIR="${BATS_TEST_TMPDIR}/no-engines" \
    bash "${TS_PLUGIN}" doctor --project "${project}"
  [ "$status" -eq 1 ]
  [[ "$output" == *"not supported"* ]]
  [[ "$output" == *'"ok": false'* ]]
  # The collector reads engine.via to tell a fixable scratch engine from a pin.
  [[ "$output" == *'"via": "project"'* ]]
  [[ "$output" == *"plugin.sh provision"* ]]
}

@test "doctor still blesses a supported typescript engine" {
  local project="${BATS_TEST_TMPDIR}/ts5"
  mkdir -p "${project}/node_modules/typescript"
  echo '{"version":"5.9.3"}' >"${project}/node_modules/typescript/package.json"

  run bash "${TS_PLUGIN}" doctor --project "${project}"
  [ "$status" -eq 0 ]
  [[ "$output" == *'"ok": true'* ]]
}

@test "doctor falls back to the scratch engine when the project pins an unsupported one" {
  local project="${BATS_TEST_TMPDIR}/ts7-pinned" storage="${BATS_TEST_TMPDIR}/storage"
  mkdir -p "${project}/node_modules/typescript" "${storage}/ts/node_modules/typescript"
  echo '{"version":"7.0.2"}' >"${project}/node_modules/typescript/package.json"
  echo '{"version":"5.9.3"}' >"${storage}/ts/node_modules/typescript/package.json"

  run env FORENSICS_STORAGE_DIR="${storage}" bash "${TS_PLUGIN}" doctor --project "${project}"
  [ "$status" -eq 0 ]
  [[ "$output" == *'"ok": true'* ]]
  [[ "$output" == *'"via": "scratch"'* ]]
}

@test "doctor prefers the project's own supported engine over the scratch one" {
  local project="${BATS_TEST_TMPDIR}/ts5-pinned" storage="${BATS_TEST_TMPDIR}/storage"
  mkdir -p "${project}/node_modules/typescript" "${storage}/ts/node_modules/typescript"
  echo '{"version":"5.9.3"}' >"${project}/node_modules/typescript/package.json"
  echo '{"version":"5.9.3"}' >"${storage}/ts/node_modules/typescript/package.json"

  run env FORENSICS_STORAGE_DIR="${storage}" bash "${TS_PLUGIN}" doctor --project "${project}"
  [ "$status" -eq 0 ]
  [[ "$output" == *'"via": "project"'* ]]
}

@test "mine reports failure when unit extraction failed for every file" {
  local repo="${BATS_TEST_TMPDIR}/ts-repo"
  mkdir -p "${repo}/src"
  git -C "${repo}" init -q
  git -C "${repo}" config user.email t@example.com
  git -C "${repo}" config user.name t
  echo 'export const a = 1;' >"${repo}/src/a.ts"
  git -C "${repo}" add -A
  GIT_AUTHOR_DATE="2026-06-01T12:00:00+00:00" GIT_COMMITTER_DATE="2026-06-01T12:00:00+00:00" \
    git -C "${repo}" commit -qm "feat: seed"

  run env FORENSICS_STORAGE_DIR="${BATS_TEST_TMPDIR}/no-engines" bash "${TOOL}" mine "${repo}" \
    --since 2026-01-01 --until 2026-12-31 --db "${BATS_TEST_TMPDIR}/a.sqlite" \
    --granularity unit --format json
  [ "$status" -eq 0 ]
  [[ "$output" == *'"ok": false'* ]]
  [[ "$output" == *"unit extraction failed for every file"* ]]
}

@test "mine succeeds when a repo simply has no supported language" {
  local repo="${BATS_TEST_TMPDIR}/docs-repo"
  mkdir -p "${repo}"
  git -C "${repo}" init -q
  git -C "${repo}" config user.email t@example.com
  git -C "${repo}" config user.name t
  echo hi >"${repo}/README.md"
  git -C "${repo}" add -A
  GIT_AUTHOR_DATE="2026-06-01T12:00:00+00:00" GIT_COMMITTER_DATE="2026-06-01T12:00:00+00:00" \
    git -C "${repo}" commit -qm "docs: seed"

  run env FORENSICS_STORAGE_DIR="${BATS_TEST_TMPDIR}/no-engines" bash "${TOOL}" mine "${repo}" \
    --since 2026-01-01 --until 2026-12-31 --db "${BATS_TEST_TMPDIR}/b.sqlite" \
    --granularity unit --format json
  [ "$status" -eq 0 ]
  [[ "$output" == *'"ok": true'* ]]
  [[ "$output" == *"no units extracted"* ]]
}

# run calls cmd_mine in-process, so the ERROR line cmd_mine prints is what run
# surfaces — there is no second channel, and this asserts that one.
@test "run surfaces a mine that extracted no units instead of hiding it" {
  local repo
  repo="${BATS_TEST_TMPDIR}/ts-run-repo"
  mkdir -p "${repo}/src"
  git -C "${repo}" init -q
  git -C "${repo}" config user.email t@example.com
  git -C "${repo}" config user.name t
  echo 'export const a = 1;' >"${repo}/src/a.ts"
  git -C "${repo}" add -A
  GIT_AUTHOR_DATE="2026-06-01T12:00:00+00:00" GIT_COMMITTER_DATE="2026-06-01T12:00:00+00:00" \
    git -C "${repo}" commit -qm "feat: seed"

  run env FORENSICS_STORAGE_DIR="${BATS_TEST_TMPDIR}/no-engines" bash "${TOOL}" run "${repo}" \
    --since 2026-01-01 --until 2026-12-31 --db "${BATS_TEST_TMPDIR}/run.sqlite" \
    --out "${BATS_TEST_TMPDIR}/run.md"
  [ "$status" -eq 0 ]
  [[ "$output" == *"unit extraction failed for every file"* ]]
}
