#!/usr/bin/env bats
# =============================================================================
# src/agentic/forensics/tests/pr_metrics_tests.bats
# Tests for `forensics prs`: the interval cache (only fetch what is missing) and
# the per-author + total metrics. A fake `gh` on PATH logs its calls, so the
# cache behaviour is asserted without any network.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  TOOL="${MODULE_DIR}/tools/forensics.sh"
}

# A git repo whose origin points at GitHub, so the adapter can resolve the slug.
_init_repo_with_remote() {
  local dir="$1"
  git -C "$dir" init -q
  git -C "$dir" remote add origin "git@github.com:<ORG>/core.git"
}

# An offline `gh` stub: logs every call to $2 and answers `api` with one merged PR.
_write_fake_gh() {
  local bin="$1" log="$2" repository="${3:-}"
  if [ -z "$repository" ]; then
    repository='{"nameWithOwner":"<ORG>/core"}'
  fi
  cat >"${bin}/gh" <<SH
#!/usr/bin/env bash
echo "\$*" >> "${log}"
case "\${1:-}" in
  api)
    cat <<'JSON'
{"data":{"repository":${repository},"search":{"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[{"number":4819,"author":{"login":"hgraca"},"createdAt":"2026-09-25T14:13:33Z","mergedAt":"2026-09-25T14:36:11Z","additions":749,"deletions":179,"changedFiles":32,"url":"https://github.com/<ORG>/core/pull/4819","commits":{"totalCount":7}}]}}}
JSON
    ;;
  *) exit 1 ;;
esac
SH
  chmod +x "${bin}/gh"
}

# Run `prs` for $1 repo with the fake gh first on PATH. Args after repo are passed.
_run_prs() {
  local repo="$1" bin="$2"
  shift 2
  run env PATH="${bin}:${PATH}" bash "${TOOL}" prs "$repo" "$@"
}

@test "prs: fetches on the first run and reports the merged PRs" {
  local repo bin log
  repo="$(mktemp -d)"
  bin="$(mktemp -d)"
  log="${bin}/calls.log"
  _init_repo_with_remote "$repo"
  _write_fake_gh "$bin" "$log"

  _run_prs "$repo" "$bin" --since 2026-09-21 --until 2026-09-25 --format json
  assert_success
  echo "${output}" | python3 -c '
import json, sys
doc = json.load(sys.stdin)
assert doc["ok"] is True, doc
total = doc["total"]
assert total["prs"] == 1, total
assert total["median_commits_per_pr"] == 7, total
assert total["median_changes_per_pr"] == 928, total
assert total["median_time_to_merge_hours"] == 0.38, total
assert total["prs_per_day"] == 0.2, total
assert [a["author"] for a in doc["authors"]] == ["hgraca"], doc["authors"]
'
  rm -rf "$repo" "$bin"
}

@test "prs: a repeat run is served from the cache with no remote call" {
  local repo bin log
  repo="$(mktemp -d)"
  bin="$(mktemp -d)"
  log="${bin}/calls.log"
  _init_repo_with_remote "$repo"
  _write_fake_gh "$bin" "$log"

  _run_prs "$repo" "$bin" --since 2026-09-21 --until 2026-09-25 --format json
  assert_success
  _run_prs "$repo" "$bin" --since 2026-09-21 --until 2026-09-25 --format json
  assert_success

  run grep -c "api" "$log"
  assert_output "1"
  rm -rf "$repo" "$bin"
}

@test "prs: a widened window fetches only the missing span" {
  local repo bin log
  repo="$(mktemp -d)"
  bin="$(mktemp -d)"
  log="${bin}/calls.log"
  _init_repo_with_remote "$repo"
  _write_fake_gh "$bin" "$log"

  _run_prs "$repo" "$bin" --since 2026-09-21 --until 2026-09-25 --format json
  assert_success
  _run_prs "$repo" "$bin" --since 2026-09-21 --until 2026-09-30 --format json
  assert_success

  run grep -c "api" "$log"
  assert_output "2"
  run grep -F "merged:2026-09-25..2026-09-30" "$log"
  assert_success
  rm -rf "$repo" "$bin"
}

@test "prs: --refresh forces a fetch of the whole window" {
  local repo bin log
  repo="$(mktemp -d)"
  bin="$(mktemp -d)"
  log="${bin}/calls.log"
  _init_repo_with_remote "$repo"
  _write_fake_gh "$bin" "$log"

  _run_prs "$repo" "$bin" --since 2026-09-21 --until 2026-09-25 --format json
  assert_success
  _run_prs "$repo" "$bin" --since 2026-09-21 --until 2026-09-25 --refresh --format json
  assert_success

  run grep -c "api" "$log"
  assert_output "2"
  rm -rf "$repo" "$bin"
}

@test "prs: a missing gh fails with an ERROR" {
  local repo bin empty
  repo="$(mktemp -d)"
  bin="$(mktemp -d)"
  empty="$(mktemp -d)"
  _init_repo_with_remote "$repo"
  _write_fake_gh "$bin" "${bin}/calls.log"

  run env FORENSICS_GH="${empty}/gh" PATH="${bin}:${PATH}" bash "${TOOL}" prs "$repo" --since 2026-09-21 --until 2026-09-25
  assert_failure
  assert_output --partial "ERROR"
  rm -rf "$repo" "$bin" "$empty"
}

@test "prs --format json: emits a total row and the per-author breakdown" {
  local repo bin
  repo="$(mktemp -d)"
  bin="$(mktemp -d)"
  _init_repo_with_remote "$repo"
  _write_fake_gh "$bin" "${bin}/calls.log"

  _run_prs "$repo" "$bin" --since 2026-09-21 --until 2026-09-25 --format json
  assert_success
  echo "${output}" | python3 -c '
import json, sys
doc = json.load(sys.stdin)
assert set(("total", "authors", "since", "until", "source")).issubset(doc), doc
assert doc["authors"][0]["prs"] == 1, doc["authors"]
'
  rm -rf "$repo" "$bin"
}

@test "prs: an inaccessible repository fails with an ERROR" {
  local repo bin log
  repo="$(mktemp -d)"
  bin="$(mktemp -d)"
  log="${bin}/calls.log"
  _init_repo_with_remote "$repo"
  _write_fake_gh "$bin" "$log" 'null'

  _run_prs "$repo" "$bin" --since 2026-09-21 --until 2026-09-25
  assert_failure
  assert_output --partial "ERROR"
  rm -rf "$repo" "$bin"
}

@test "prs: a boolean flag before the repo does not swallow it" {
  local repo bin log
  repo="$(mktemp -d)"
  bin="$(mktemp -d)"
  log="${bin}/calls.log"
  _init_repo_with_remote "$repo"
  _write_fake_gh "$bin" "$log"

  run env PATH="${bin}:${PATH}" bash "${TOOL}" prs --refresh "$repo" --since 2026-09-21 --until 2026-09-25 --format json
  assert_success
  run grep -F "repo:<ORG>/core" "$log"
  assert_success
  rm -rf "$repo" "$bin"
}

@test "prs: surfaces the adapter's errors as WARN" {
  local repo
  repo="$(mktemp -d)"
  _init_repo_with_remote "$repo"

  run env FORENSICS_SOURCES_DIR="${TEST_DIR}/fixtures/sources-errors" bash "${TOOL}" prs "$repo" --source errors --since 2026-09-21 --until 2026-09-25
  assert_success
  assert_output --partial "WARN"
  assert_output --partial "partial: some pages failed"
  rm -rf "$repo"
}

@test "prs --format json: an empty window reports null medians, not zero" {
  local repo
  repo="$(mktemp -d)"
  _init_repo_with_remote "$repo"

  run env FORENSICS_SOURCES_DIR="${TEST_DIR}/fixtures/sources-empty" bash "${TOOL}" prs "$repo" --source empty --since 2026-09-21 --until 2026-09-25 --format json
  assert_success
  echo "${output}" | python3 -c '
import json, sys
doc = json.load(sys.stdin)
assert doc["total"]["prs"] == 0, doc["total"]
assert doc["total"]["median_commits_per_pr"] is None, doc["total"]
assert doc["total"]["median_changes_per_pr"] is None, doc["total"]
assert doc["authors"] == [], doc["authors"]
'
  rm -rf "$repo"
}

# An offline `gh` for a repository that has been renamed: the GraphQL lookup
# follows the rename (so `repository()` answers the canonical name) but the
# search index does not, so a query on the superseded name returns no rows.
_write_fake_gh_renamed() {
  local bin="$1" log="$2" canonical="$3"
  cat >"${bin}/gh" <<SH
#!/usr/bin/env bash
echo "\$*" >> "${log}"
case "\${1:-}" in
  api)
    if [[ "\$*" == *"repo:${canonical}"* ]]; then
      cat <<JSON
{"data":{"repository":{"nameWithOwner":"${canonical}"},"search":{"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[{"number":1,"author":{"login":"hgraca"},"createdAt":"2026-09-25T14:13:33Z","mergedAt":"2026-09-25T14:36:11Z","additions":10,"deletions":2,"changedFiles":3,"url":"https://example.invalid/pull/1","commits":{"totalCount":7}}]}}}
JSON
    else
      cat <<JSON
{"data":{"repository":{"nameWithOwner":"${canonical}"},"search":{"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[]}}}
JSON
    fi
    ;;
  *) exit 1 ;;
esac
SH
  chmod +x "${bin}/gh"
}

@test "prs: a remote naming a former repo name searches the canonical name" {
  local repo bin log
  repo="$(mktemp -d)"
  bin="$(mktemp -d)"
  log="${bin}/calls.log"
  git -C "$repo" init -q
  git -C "$repo" remote add origin "git@github.com:<ORG>/exchange-rate.git"
  _write_fake_gh_renamed "$bin" "$log" "<ORG>/exchange-rates"

  _run_prs "$repo" "$bin" --since 2026-09-21 --until 2026-09-25 --format json
  assert_success
  echo "${output}" | python3 -c '
import json, sys
doc = json.load(sys.stdin)
assert doc["ok"] is True, doc
assert doc["total"]["prs"] == 1, doc["total"]   # not zero from the superseded name
'
  run grep -F "repo:<ORG>/exchange-rates" "$log"
  assert_success
  run grep -c "^api" "$log"
  assert_output "2"   # the superseded name once, then the canonical one
  rm -rf "$repo" "$bin"
}

@test "prs: a cache written by an older adapter is rebuilt, not trusted" {
  local repo bin log
  repo="$(mktemp -d)"
  bin="$(mktemp -d)"
  log="${bin}/calls.log"
  _init_repo_with_remote "$repo"
  _write_fake_gh "$bin" "$log"
  mkdir -p "${repo}/.forensics"
  env PYTHONPATH="${MODULE_DIR}/lib" python3 - "$repo" <<'PY'
import sys

import gitmine
import prstore

key = gitmine.toplevel(sys.argv[1])
conn = prstore.connect(sys.argv[1] + "/.forensics/prs.sqlite")
prstore.init(conn)
prstore.record_coverage(conn, "github", key, "2026-09-21T00:00:00+00:00",
                        "2026-09-25T23:59:59+00:00")
conn.execute("UPDATE meta SET value = '1' WHERE key = 'schema_version'")
conn.commit()
conn.close()
PY

  _run_prs "$repo" "$bin" --since 2026-09-21 --until 2026-09-25 --format json
  assert_success
  echo "${output}" | python3 -c '
import json, sys
doc = json.load(sys.stdin)
assert doc["total"]["prs"] == 1, doc["total"]   # the covered-zero cache was dropped
'
  run grep -c "^api" "$log"
  assert_output "1"
  rm -rf "$repo" "$bin"
}

@test "prs: a cache written by a newer adapter is refused, not deleted" {
  local repo bin log
  repo="$(mktemp -d)"
  bin="$(mktemp -d)"
  log="${bin}/calls.log"
  _init_repo_with_remote "$repo"
  _write_fake_gh "$bin" "$log"
  mkdir -p "${repo}/.forensics"
  env PYTHONPATH="${MODULE_DIR}/lib" python3 - "$repo" <<'PY'
import sys

import prstore

conn = prstore.connect(sys.argv[1] + "/.forensics/prs.sqlite")
prstore.init(conn)
conn.execute("UPDATE meta SET value = '99' WHERE key = 'schema_version'")
conn.commit()
conn.close()
PY

  _run_prs "$repo" "$bin" --since 2026-09-21 --until 2026-09-25 --format json
  assert_failure
  [[ "$output" == *"schema_version"* ]]
  [ -f "${repo}/.forensics/prs.sqlite" ]
  [ ! -s "$log" ]   # the provider was never reached
  rm -rf "$repo" "$bin"
}

@test "prs: a stale cache missing its tables is rebuilt, not a traceback" {
  local repo bin log
  repo="$(mktemp -d)"
  bin="$(mktemp -d)"
  log="${bin}/calls.log"
  _init_repo_with_remote "$repo"
  _write_fake_gh "$bin" "$log"
  mkdir -p "${repo}/.forensics"
  env PYTHONPATH="${MODULE_DIR}/lib" python3 - "$repo" <<'PY'
import sqlite3
import sys

conn = sqlite3.connect(sys.argv[1] + "/.forensics/prs.sqlite")
conn.execute("CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT)")
conn.execute("INSERT INTO meta VALUES ('schema_version', '1')")
conn.commit()
conn.close()
PY

  _run_prs "$repo" "$bin" --since 2026-09-21 --until 2026-09-25 --format json
  assert_success
  [[ "$output" != *"Traceback"* ]]
  echo "${output}" | python3 -c '
import json, sys
assert json.load(sys.stdin)["total"]["prs"] == 1
'
  rm -rf "$repo" "$bin"
}

@test "prs: cached coverage under a former remote slug is not trusted" {
  local repo bin log
  repo="$(mktemp -d)"
  bin="$(mktemp -d)"
  log="${bin}/calls.log"
  _init_repo_with_remote "$repo"
  _write_fake_gh "$bin" "$log"
  mkdir -p "${repo}/.forensics"
  env PYTHONPATH="${MODULE_DIR}/lib" python3 - "$repo" <<'PY'
import sys

import gitmine
import prstore

key = gitmine.toplevel(sys.argv[1])
conn = prstore.connect(sys.argv[1] + "/.forensics/prs.sqlite")
prstore.init(conn)
prstore.record_coverage(conn, "github", key, "2026-09-21T00:00:00+00:00",
                        "2026-09-25T23:59:59+00:00", "<ORG>/core-old")
conn.close()
PY

  _run_prs "$repo" "$bin" --since 2026-09-21 --until 2026-09-25 --format json
  assert_success
  echo "${output}" | python3 -c '
import json, sys
assert json.load(sys.stdin)["total"]["prs"] == 1, "coverage from the old slug was trusted"
'
  run grep -c "^api" "$log"
  assert_output "1"
  rm -rf "$repo" "$bin"
}

@test "prs: the remote slug parses scp, https and port-form github origins" {
  local repo
  repo="$(mktemp -d)"
  git -C "$repo" init -q
  run env PYTHONPATH="${MODULE_DIR}/lib" python3 - "$repo" "${MODULE_DIR}/lib" <<'PY'
import importlib.util
import os
import subprocess
import sys

repo, lib = sys.argv[1], sys.argv[2]
spec = importlib.util.spec_from_file_location("forensics_lib", os.path.join(lib, "forensics-lib.py"))
fl = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fl)
cases = {
    "git@github.com:<ORG>/core.git": "<ORG>/core",
    "https://github.com/<ORG>/core.git": "<ORG>/core",
    "https://github.com/<ORG>/core": "<ORG>/core",
    "ssh://git@github.com:22/<ORG>/core.git": "<ORG>/core",
    "https://github.com:443/<ORG>/core": "<ORG>/core",
    "https://gitlab.com/<ORG>/core.git": "",
}
for url, want in cases.items():
    subprocess.run(["git", "-C", repo, "remote", "remove", "origin"], capture_output=True)
    subprocess.run(["git", "-C", repo, "remote", "add", "origin", url], check=True)
    got = fl._remote_slug(repo)
    assert got == want, (url, got, want)
PY
  [ "$status" -eq 0 ]
  rm -rf "$repo"
}
