#!/usr/bin/env bats
# =============================================================================
# src/agentic/github/tests/gh-configure-repo_tests.bats
# Tests for tools/gh-configure-repo.mcp.sh — the repository reset tool.
# `gh` is stubbed and stateful: once a ruleset write succeeds, the effective
# rules endpoint reports the new rules, so the apply ordering is observable.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  TOOL="${TEST_DIR}/../tools/gh-configure-repo.mcp.sh"

  BIN="$(mktemp -d)"
  GH_STATE="$(mktemp -d)"
  export GH_STATE
  export GH_LOG="$(mktemp)"
  export GH_SETTINGS="$(mktemp)"
  export GH_RULESET_BODY="$(mktemp)"
  export GH_CHECKS_BODY="$(mktemp)"
  export GH_REPO="GET-E/small-repo"
  export GH_BRANCH="main"
  export GH_ADMIN="true"
  export GH_CLASSIC="false"
  export GH_CLASSIC_JSON='{"enforce_admins":{"enabled":false}}'
  export GH_RULESETS_JSON='[]'
  export GH_RULESET_JSON=''
  export GH_PRE_RULES_JSON='[]'
  export GH_FAIL_WRITE="false"
  export GH_BYPASS_ROLE_ID="4"
  export GH_BYPASS_ROLE_NAME="write"

  _write_fake_gh
}

teardown() {
  rm -rf "$BIN" "$GH_STATE" "$GH_LOG" "$GH_SETTINGS" "$GH_RULESET_BODY" "$GH_CHECKS_BODY"
}

_write_fake_gh() {
  cat >"${BIN}/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$GH_LOG"

[[ "${1:-}" != "api" ]] && { echo "fake gh: only 'api' is supported" >&2; exit 1; }
shift

# A status the API may answer with, in the shape gh reports it: the error body
# on stdout, the code on stderr, a non-zero exit.
_http_fail() {
  local code="$1" msg
  case "$code" in
    403) msg="Upgrade to GitHub Pro or make this repository public to enable this feature." ;;
    404) msg="Not Found" ;;
    *) msg="unexpected status $code" ;;
  esac
  printf '{"message":"%s","documentation_url":"https://docs.github.com/rest","status":"%s"}\n' "$msg" "$code"
  printf 'gh: %s (HTTP %s)\n' "$msg" "$code" >&2
  exit 1
}

method="GET"
if [[ "${1:-}" == "--method" ]]; then method="$2"; shift 2; fi

endpoint=""
want_input=false
jq_filter=""
slurp=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --input) want_input=true; shift 2 ;;
    --jq) jq_filter="$2"; shift 2 ;;
    --slurp) slurp=true; shift ;;
    -F|-f|--field|--raw-field) shift 2 ;;
    -*) shift ;;
    *)
      [[ -z "$endpoint" ]] && endpoint="$1"
      shift
      ;;
  esac
done

stdin_body=""
[[ "$want_input" == true ]] && stdin_body="$(cat)"
body_name=""
if [[ -n "$stdin_body" ]]; then
  if [[ "$method" == "PATCH" ]]; then
    printf '%s' "$stdin_body" >"$GH_SETTINGS"
  else
    # The split writes two rulesets; route each body by its name. "-checks" is
    # the required-checks ruleset, everything else is the PR ruleset.
    body_name="$(printf '%s' "$stdin_body" | jq -r '.name // ""' 2>/dev/null || true)"
    if [[ "$body_name" == *-checks ]]; then
      printf '%s' "$stdin_body" >"$GH_CHECKS_BODY"
    else
      printf '%s' "$stdin_body" >"$GH_RULESET_BODY"
    fi
  fi
fi

admin="true"
[[ "${GH_ADMIN}" == "false" ]] && admin="false"

# A successful ruleset write records the id under the right name, and makes the
# effective-rules endpoint report the new state.
ruleset_id=""
if [[ "$method" == "POST" && "$endpoint" == *"/rulesets" ]]; then
  [[ "$GH_FAIL_WRITE" == "true" ]] && { echo '{"message":"Validation Failed","status":"422"}'; exit 1; }
  if [[ "$body_name" == *-checks ]]; then ruleset_id=78; printf '%s' "$ruleset_id" >"$GH_STATE/id_checks"
  else ruleset_id=77; printf '%s' "$ruleset_id" >"$GH_STATE/id_pr"; fi
elif [[ "$method" == "PUT" && "$endpoint" == *"/rulesets/"* ]]; then
  [[ "$GH_FAIL_WRITE" == "true" ]] && { echo '{"message":"Validation Failed","status":"422"}'; exit 1; }
  ruleset_id="${endpoint##*/}"
  if [[ "$body_name" == *-checks ]]; then printf '%s' "$ruleset_id" >"$GH_STATE/id_checks"
  else printf '%s' "$ruleset_id" >"$GH_STATE/id_pr"; fi
fi

response=""
case "$method $endpoint" in
  "GET repos/${GH_REPO}")
    response="$(printf '{"default_branch":"%s","permissions":{"admin":%s}}' "$GH_BRANCH" "$admin")"
    ;;
  "GET repos/${GH_REPO}/branches/"*/protection)
    [[ -n "${GH_FAIL_PROTECTION:-}" ]] && _http_fail "$GH_FAIL_PROTECTION"
    if [[ "$GH_CLASSIC" == "true" ]]; then
      response="$GH_CLASSIC_JSON"
    else
      # Real `gh api` prints the 404 error body to stdout as well as stderr.
      echo '{"message":"Branch not found","status":"404"}'
      echo "gh: Branch not found (HTTP 404)" >&2
      exit 1
    fi
    ;;
  "GET repos/${GH_REPO}/branches/"*)
    [[ -n "${GH_FAIL_BRANCH:-}" ]] && _http_fail "$GH_FAIL_BRANCH"
    response="$(printf '{"name":"%s"}' "${endpoint##*/}")"
    ;;
  "GET repos/${GH_REPO}/rulesets?per_page=100&includes_parents=false")
    [[ -n "${GH_FAIL_RULESETS:-}" ]] && _http_fail "$GH_FAIL_RULESETS"
    response="$GH_RULESETS_JSON"
    ;;
  "GET repos/${GH_REPO}/rulesets/"*)
    gid="${endpoint##*/}"
    idpr="$(cat "$GH_STATE/id_pr" 2>/dev/null || echo '')"
    idck="$(cat "$GH_STATE/id_checks" 2>/dev/null || echo '')"
    if [[ -n "$idck" && "$gid" == "$idck" && -s "$GH_CHECKS_BODY" ]]; then
      response="$(cat "$GH_CHECKS_BODY")"
    elif [[ -n "$idpr" && "$gid" == "$idpr" && -s "$GH_RULESET_BODY" ]]; then
      response="$(cat "$GH_RULESET_BODY")"
    else
      response="$GH_RULESET_JSON"
    fi
    ;;
  "GET repos/${GH_REPO}/rules/branches/"*)
    [[ -n "${GH_FAIL_PRE_RULES:-}" ]] && _http_fail "$GH_FAIL_PRE_RULES"
    if [[ -f "$GH_STATE/id_pr" || -f "$GH_STATE/id_checks" ]]; then
      idpr="$(cat "$GH_STATE/id_pr" 2>/dev/null || echo 0)"
      idck="$(cat "$GH_STATE/id_checks" 2>/dev/null || echo 0)"
      prjson='{"rules":[]}'; [[ -s "$GH_RULESET_BODY" ]] && prjson="$(cat "$GH_RULESET_BODY")"
      ckjson='{"rules":[]}'; [[ -s "$GH_CHECKS_BODY" ]] && ckjson="$(cat "$GH_CHECKS_BODY")"
      # Echo both ruleset bodies the tool just wrote, each tagged with its own
      # ruleset id — the most faithful stand-in for what the API would return.
      response="$(jq -c -n --argjson pr "$prjson" --argjson ck "$ckjson" \
        --argjson idpr "$idpr" --argjson idck "$idck" --arg repo "$GH_REPO" --argjson bad "${GH_BAD_PARAMS:-false}" '
        [ ($pr.rules[]?
            | (if $bad and .type == "pull_request"
               then .parameters.required_approving_review_count = 0 else . end)
            | . + {ruleset_id: $idpr, ruleset_source_type: "Repository", ruleset_source: $repo}),
          ($ck.rules[]?
            | . + {ruleset_id: $idck, ruleset_source_type: "Repository", ruleset_source: $repo}) ]')"
    else
      response="$GH_PRE_RULES_JSON"
    fi
    ;;
  "PATCH repos/${GH_REPO}")
    response='{}'
    ;;
  "DELETE repos/${GH_REPO}/branches/${GH_BRANCH}/protection")
    response='{}'
    ;;
  "DELETE repos/${GH_REPO}/rulesets/"*)
    if [[ "${GH_FAIL_ROLLBACK:-false}" == "true" ]]; then
      echo '{"message":"Server Error","status":"500"}'
      exit 1
    fi
    response='{}'
    ;;
  "POST repos/${GH_REPO}/rulesets")
    response="$(printf '{"id":%s}' "${ruleset_id:-77}")"
    ;;
  "PUT repos/${GH_REPO}/rulesets/"*)
    response='{"id":42}'
    ;;
  "GET graphql")
    if [[ "${GH_GRAPHQL_EMPTY:-false}" == "true" ]]; then
      response='{}'
    else
      response="$(printf '{"data":{"repository":{"ruleset":{"bypassActors":{"nodes":[{"repositoryRoleDatabaseId":%s,"repositoryRoleName":"%s"}]}}}}}' "$GH_BYPASS_ROLE_ID" "$GH_BYPASS_ROLE_NAME")"
    fi
    ;;
  *)
    echo "fake gh: unhandled call: $method $endpoint" >&2
    exit 1
    ;;
esac

[[ "$slurp" == true ]] && response="[$response]"

if [[ -n "$jq_filter" ]]; then
  printf '%s' "$response" | jq -r "$jq_filter"
else
  printf '%s\n' "$response"
fi
STUB
  chmod +x "${BIN}/gh"
}

_run() {
  run env PATH="${BIN}:${PATH}" bash "$TOOL" "GET-E/small-repo" "$@"
}

# ── Safety ───────────────────────────────────────────────────────────────────

@test "dry run is the default and writes nothing" {
  _run

  assert_success
  assert_output --partial "DRY RUN"
  # Positive control: the log is being read, and it holds GETs.
  grep -q "^api repos/${GH_REPO}" "$GH_LOG"
  ! grep -qE -- "--method (PATCH|POST|PUT|DELETE)" "$GH_LOG"
}

@test "dry run --json emits a parseable plan" {
  _run --json

  assert_success
  echo "$output" | jq -e '.mode == "dry-run" and .ruleset.name == "default-branch"' >/dev/null
  ! grep -qE -- "--method (PATCH|POST|PUT|DELETE)" "$GH_LOG"
}

@test "apply --json emits a machine-readable result" {
  _run --apply --json

  assert_success
  echo "$output" | jq -e '(.mode == "applied") and (.effective_rules | test("pull_request"))' >/dev/null
  echo "$output" | jq -e '.override.check == "confirmed role write (id 4)"' >/dev/null
}

# ── Repository settings ──────────────────────────────────────────────────────

@test "apply writes exactly the standard pull-request and merge settings" {
  _run --apply

  assert_success
  run jq -r 'keys | sort | join(",")' "$GH_SETTINGS"
  assert_output "allow_auto_merge,allow_merge_commit,allow_rebase_merge,allow_squash_merge,allow_update_branch,delete_branch_on_merge,has_pull_requests,merge_commit_message,merge_commit_title,pull_request_creation_policy,squash_merge_commit_message,squash_merge_commit_title"

  run jq -r '[.has_pull_requests, .pull_request_creation_policy, .merge_commit_title,
              .merge_commit_message, .squash_merge_commit_title, .squash_merge_commit_message,
              .allow_update_branch, .allow_auto_merge, .delete_branch_on_merge] | @tsv' "$GH_SETTINGS"
  assert_output "$(printf 'true\tall\tPR_TITLE\tPR_BODY\tPR_TITLE\tPR_BODY\ttrue\ttrue\ttrue')"
}

@test "feature toggles are never sent" {
  _run --apply

  assert_success
  run jq -r '[has("has_issues"), has("has_wiki"), has("has_projects"), has("has_discussions")] | any' "$GH_SETTINGS"
  assert_output "false"
}

# ── Ruleset ──────────────────────────────────────────────────────────────────

@test "apply creates the ruleset with the standard rules" {
  _run --apply

  assert_success
  run jq -r '[.rules[].type] | sort | join(",")' "$GH_RULESET_BODY"
  assert_output "deletion,non_fast_forward,pull_request"

  run jq -r '.rules[] | select(.type=="pull_request") | [.parameters.required_approving_review_count, .parameters.required_review_thread_resolution, .parameters.dismiss_stale_reviews_on_push, .parameters.require_last_push_approval] | @tsv' "$GH_RULESET_BODY"
  assert_output "$(printf '1\ttrue\tfalse\tfalse')"

  run jq -r '.conditions.ref_name.include[0]' "$GH_RULESET_BODY"
  assert_output "~DEFAULT_BRANCH"
}

@test "apply writes two rulesets: PR rules and a separate checks ruleset" {
  export GH_CLASSIC="true"
  export GH_CLASSIC_JSON='{"enforce_admins":{"enabled":false},"required_status_checks":{"strict":false,"contexts":["phpstan"]}}'

  _run --apply

  assert_success
  # The PR ruleset carries only the review/force-push rules.
  run jq -r '[.rules[].type] | sort | join(",")' "$GH_RULESET_BODY"
  assert_output "deletion,non_fast_forward,pull_request"
  # The checks ruleset carries only the required checks, under <name>-checks.
  run jq -r '[.rules[].type] | sort | join(",")' "$GH_CHECKS_BODY"
  assert_output "required_status_checks"
  run jq -r '.name' "$GH_CHECKS_BODY"
  assert_output "default-branch-checks"
}

@test "the checks ruleset never carries a bypass actor, even with --bypass always" {
  export GH_CLASSIC="true"
  export GH_CLASSIC_JSON='{"enforce_admins":{"enabled":false},"required_status_checks":{"strict":false,"contexts":["phpstan"]}}'

  _run --apply --bypass always

  assert_success
  run jq -r '.bypass_actors | length' "$GH_RULESET_BODY"
  assert_output "1"
  run jq -r '.bypass_actors | length' "$GH_CHECKS_BODY"
  assert_output "0"
}

@test "a single-ruleset install is migrated: checks leave the PR ruleset for <name>-checks" {
  export GH_RULESETS_JSON='[{"id":42,"name":"default-branch","source_type":"Repository","target":"branch"}]'
  export GH_RULESET_JSON='{"name":"default-branch","target":"branch","enforcement":"active","conditions":{"ref_name":{"include":["~DEFAULT_BRANCH"],"exclude":[]}},"rules":[{"type":"deletion"},{"type":"non_fast_forward"},{"type":"pull_request","parameters":{"required_approving_review_count":1,"required_review_thread_resolution":true,"dismiss_stale_reviews_on_push":false,"require_last_push_approval":false}},{"type":"required_status_checks","parameters":{"strict_required_status_checks_policy":false,"required_status_checks":[{"context":"phpstan"}]}}],"bypass_actors":[{"actor_type":"RepositoryRole","actor_id":4,"bypass_mode":"pull_request"}]}'

  _run --apply

  assert_success
  # The old single ruleset no longer carries the checks...
  run jq -r '[.rules[].type] | index("required_status_checks") // "absent"' "$GH_RULESET_BODY"
  assert_output "absent"
  # ...they moved to the checks ruleset, and it has no override.
  run jq -r '.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks | map(.context) | join(",")' "$GH_CHECKS_BODY"
  assert_output "phpstan"
  run jq -r '.bypass_actors | length' "$GH_CHECKS_BODY"
  assert_output "0"
}

@test "the default override is the write role in pull-request mode" {
  _run --apply

  assert_success
  assert_output --partial "override: confirmed role write (id 4)"
  run jq -c '.bypass_actors' "$GH_RULESET_BODY"
  assert_output '[{"actor_type":"RepositoryRole","actor_id":4,"bypass_mode":"pull_request"}]'
}

@test "--bypass-role admin maps to role id 5" {
  export GH_BYPASS_ROLE_ID="5" GH_BYPASS_ROLE_NAME="admin"

  _run --apply --bypass-role admin

  assert_success
  run jq -r '.bypass_actors[0].actor_id' "$GH_RULESET_BODY"
  assert_output "5"
}

@test "--bypass none writes no bypass actors" {
  _run --apply --bypass none

  assert_success
  run jq -r '.bypass_actors | length' "$GH_RULESET_BODY"
  assert_output "0"
}

@test "read and triage cannot be bypass actors" {
  _run --apply --bypass-role read

  assert_failure 2
  assert_output --partial "write permission"
}

@test "an unknown option is a usage error" {
  _run --nope

  assert_failure 2
  assert_output --partial "unknown option"
}

@test "a non-admin repository is refused" {
  export GH_ADMIN="false"

  _run --apply

  assert_failure
  assert_output --partial "admin permission"
}

# ── Status checks ────────────────────────────────────────────────────────────

@test "status checks are carried from classic contexts and app-pinned checks" {
  export GH_CLASSIC="true"
  export GH_EXPECT_CHECKS="true"
  export GH_CLASSIC_JSON='{"enforce_admins":{"enabled":false},"required_status_checks":{"strict":false,"contexts":["phpstan"],"checks":[{"context":"php (8.4)","app_id":15368}]}}'

  _run --apply

  assert_success
  run jq -r '.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks | map(.context) | sort | join(",")' "$GH_CHECKS_BODY"
  assert_output "php (8.4),phpstan"

  # The app-pinned check keeps its integration; the unpinned one carries none.
  run jq -r '.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks
              | map(select(.context=="php (8.4)") | .integration_id) | @tsv' "$GH_CHECKS_BODY"
  assert_output "15368"

  run jq -r '.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks
              | map(select(.context=="phpstan") | has("integration_id")) | @tsv' "$GH_CHECKS_BODY"
  assert_output "false"
}

@test "strict is carried from classic protection instead of forced on" {
  export GH_CLASSIC="true"
  export GH_EXPECT_CHECKS="true"
  export GH_CLASSIC_JSON='{"enforce_admins":{"enabled":false},"required_status_checks":{"strict":false,"contexts":["phpstan"]}}'

  _run --apply

  assert_success
  run jq -r '.rules[] | select(.type=="required_status_checks") | .parameters.strict_required_status_checks_policy' "$GH_CHECKS_BODY"
  assert_output "false"
}

@test "status checks are carried from an existing ruleset" {
  export GH_RULESETS_JSON='[{"id":42,"name":"default-branch","source_type":"Repository","target":"branch"}]'
  export GH_RULESET_JSON='{"name":"default-branch","target":"branch","conditions":{"ref_name":{"include":["~DEFAULT_BRANCH"],"exclude":[]}},"rules":[{"type":"deletion"},{"type":"required_status_checks","parameters":{"required_status_checks":[{"context":"phpstan","integration_id":15368}]}}]}'
  export GH_EXPECT_CHECKS="true"

  _run --apply

  assert_success
  run jq -r '.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks | map(.context) | join(",")' "$GH_CHECKS_BODY"
  assert_output "phpstan"

  run jq -r '.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks[0].integration_id' "$GH_CHECKS_BODY"
  assert_output "15368"
}

@test "--required-check adds a check and merges with the carried ones" {
  export GH_CLASSIC="true"
  export GH_EXPECT_CHECKS="true"
  export GH_CLASSIC_JSON='{"enforce_admins":{"enabled":false},"required_status_checks":{"strict":true,"contexts":["phpstan"]}}'

  _run --apply --required-check "integration"

  assert_success
  run jq -r '.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks | map(.context) | sort | join(",")' "$GH_CHECKS_BODY"
  assert_output "integration,phpstan"
}

@test "no status-check rule is added when none already exist" {
  _run --apply

  assert_success
  run jq -r '[.rules[].type] | index("required_status_checks") // "absent"' "$GH_RULESET_BODY"
  assert_output "absent"
}

@test "an unverifiable override rolls a newly created ruleset back" {
  export GH_CLASSIC="true"
  export GH_GRAPHQL_EMPTY="true"

  _run --apply --remove-classic-protection

  assert_failure
  assert_output --partial "removed the newly created ruleset"
  grep -q "DELETE repos/${GH_REPO}/rulesets/77" "$GH_LOG"
  ! grep -q "DELETE repos/${GH_REPO}/branches/${GH_BRANCH}/protection" "$GH_LOG"
}

@test "a failed rollback is reported instead of claiming restoration" {
  export GH_GRAPHQL_EMPTY="true"
  export GH_FAIL_ROLLBACK="true"

  _run --apply

  assert_failure
  assert_output --partial "ROLLBACK FAILED"
  assert_output --partial "delete it manually"
}

@test "an unverifiable override restores an updated ruleset" {
  export GH_RULESETS_JSON='[{"id":42,"name":"default-branch","source_type":"Repository","target":"branch"}]'
  export GH_RULESET_JSON='{"name":"default-branch","target":"branch","enforcement":"active","conditions":{"ref_name":{"include":["~DEFAULT_BRANCH"],"exclude":[]}},"rules":[{"type":"deletion"}],"bypass_actors":[]}'
  export GH_GRAPHQL_EMPTY="true"

  _run --apply

  assert_failure
  assert_output --partial "restored the previous ruleset definition"
  [ "$(grep -c "PUT repos/${GH_REPO}/rulesets/42" "$GH_LOG")" -ge 2 ]
}

@test "a same-name tag ruleset is refused instead of retargeted" {
  export GH_RULESETS_JSON='[{"id":55,"name":"default-branch","source_type":"Repository","target":"tag"}]'

  _run --apply

  assert_failure
  assert_output --partial "names a non-branch ruleset"
  ! grep -q "PUT repos/${GH_REPO}/rulesets" "$GH_LOG"
}

@test "an existing ruleset strict status-check policy is preserved" {
  export GH_RULESETS_JSON='[{"id":42,"name":"default-branch","source_type":"Repository","target":"branch"}]'
  export GH_RULESET_JSON='{"name":"default-branch","target":"branch","enforcement":"active","conditions":{"ref_name":{"include":["~DEFAULT_BRANCH"],"exclude":[]}},"rules":[{"type":"deletion"},{"type":"required_status_checks","parameters":{"strict_required_status_checks_policy":false,"required_status_checks":[{"context":"phpstan"}]}}]}'

  _run --apply

  assert_success
  run jq -r '.rules[] | select(.type=="required_status_checks") | .parameters.strict_required_status_checks_policy' "$GH_CHECKS_BODY"
  assert_output "false"
}

@test "an enterprise ruleset is never deleted" {
  export GH_PRE_RULES_JSON='[{"type":"non_fast_forward","ruleset_id":88,"ruleset_source_type":"Enterprise","ruleset_source":"acme"}]'

  _run --apply --reset-other-rulesets

  assert_success
  assert_output --partial "enterprise ruleset"
  ! grep -q "DELETE repos/${GH_REPO}/rulesets/88" "$GH_LOG"
}

@test "stored rule parameters are validated before cleanup" {
  export GH_CLASSIC="true"
  export GH_BAD_PARAMS="true"

  _run --apply --remove-classic-protection

  assert_failure
  assert_output --partial "pull_request parameters differ"
  ! grep -q "DELETE repos/${GH_REPO}/branches/${GH_BRANCH}/protection" "$GH_LOG"
}

@test "--default-branch protects the branch the caller named" {
  _run --apply --default-branch release

  assert_success
  run jq -r '.conditions.ref_name.include[0]' "$GH_RULESET_BODY"
  assert_output "refs/heads/release"
}

@test "checks from a ruleset being reset are carried before it is deleted" {
  export GH_PRE_RULES_JSON='[{"type":"required_status_checks","ruleset_id":99,"ruleset_source_type":"Repository","ruleset_source":"GET-E/small-repo","parameters":{"required_status_checks":[{"context":"legacy-ci","integration_id":15368}]}}]'
  export GH_EXPECT_CHECKS="true"

  _run --apply --reset-other-rulesets

  assert_success
  grep -q "DELETE repos/${GH_REPO}/rulesets/99" "$GH_LOG"
  run jq -r '.rules[] | select(.type=="required_status_checks") | .parameters.required_status_checks
              | map(select(.context=="legacy-ci") | .integration_id) | @tsv' "$GH_CHECKS_BODY"
  assert_output "15368"
}

# ── Classic protection: kept by default, removed on request ─────────────────
#
# Every setting classic protection can hold that the ruleset does not model,
# and which therefore dies with the classic rule. One list, asserted against
# both the dry-run plan and the skill: a second copy in either place is how the
# two drifted before review caught it.

_classic_losses() {
  printf '%s\n' \
    "the approval count is reset to 1" \
    "code-owner reviews" \
    "stale-review dismissal" \
    "last-push approval" \
    "dismissal and bypass allowances" \
    "signed commits" \
    "linear history" \
    "admin enforcement" \
    "push restrictions" \
    "merge queue" \
    "required deployments" \
    "lock branch" \
    "fork syncing" \
    "force-push and deletion allowances"
}

# Phrase matching is line-break independent: both the plan output and the skill
# wrap their prose, and a wrap is not a claim that the phrase is missing.
_flatten() {
  printf '%s' "$1" | tr '\n' ' ' | tr -s ' '
}

@test "classic protection is kept by default" {
  export GH_CLASSIC="true"

  _run --apply

  assert_success
  ! grep -q "DELETE repos/${GH_REPO}/branches/${GH_BRANCH}/protection" "$GH_LOG"
  assert_output --partial "legacy classic branch protection remains"
}

@test "--remove-classic-protection deletes it" {
  export GH_CLASSIC="true"

  _run --apply --remove-classic-protection

  assert_success
  grep -q "DELETE repos/${GH_REPO}/branches/${GH_BRANCH}/protection" "$GH_LOG"
  assert_output --partial "removed legacy classic protection"
}

@test "the dry-run plan says what removing classic protection drops" {
  export GH_CLASSIC="true"

  _run --remove-classic-protection

  assert_success
  # The ruleset carries the checks only, and hardcodes one approval: the plan
  # must name every loss before --apply is passed, not after.
  local flat phrase
  flat="$(_flatten "$output")"
  while IFS= read -r phrase; do
    [[ "$flat" == *"$phrase"* ]] || {
      echo "the plan does not name: $phrase"
      return 1
    }
  done < <(_classic_losses)
}

@test "the plan stays quiet about classic removal when classic protection is kept" {
  export GH_CLASSIC="true"

  _run

  assert_success
  refute_output --partial "the approval count is reset to 1"
}

@test "a 404 on the protection endpoint is not mistaken for classic protection" {
  _run --apply --remove-classic-protection

  assert_success
  assert_output --partial "legacy classic protection: none"
  ! grep -q "DELETE repos/${GH_REPO}/branches/${GH_BRANCH}/protection" "$GH_LOG"
}

# ── An unreadable read is not an empty one ──────────────────────────────────
# A read that fails must report the API's answer. Reading it as "nothing there"
# would write a ruleset built on a guess, and reading it as a list it is not
# would fail in jq, far from the cause.

@test "a 403 listing rulesets is reported instead of dying in jq" {
  export GH_FAIL_RULESETS=403

  _run

  assert_failure
  assert_output --partial "cannot list rulesets for ${GH_REPO}"
  assert_output --partial "Upgrade to GitHub Pro"
  refute_output --partial "jq: error"
}

@test "a 403 reading the rules in force is reported, not read as no rules" {
  export GH_FAIL_PRE_RULES=403

  _run

  assert_failure
  assert_output --partial "cannot read the rules in force on ${GH_REPO}/${GH_BRANCH}"
  assert_output --partial "Upgrade to GitHub Pro"
}

@test "a 403 reading classic protection is reported, not read as absent" {
  export GH_FAIL_PROTECTION=403

  _run

  assert_failure
  assert_output --partial "cannot read classic protection on ${GH_REPO}/${GH_BRANCH}"
  assert_output --partial "Upgrade to GitHub Pro"
}

@test "a ruleset body that is not a page list is refused before it is shaped" {
  # --slurp wraps whatever came back, so an error object arrives as a one-item
  # array: the guard has to look at the pages, not at the outer type.
  export GH_RULESETS_JSON='{"message":"Not Found","status":"404"}'

  _run

  assert_failure
  assert_output --partial "did not come back as a list of pages"
  refute_output --partial "Cannot index string"
}

@test "a 200 whose rules-in-force body is not a list is refused" {
  export GH_PRE_RULES_JSON='{"message":"Not Found","status":"200"}'

  _run

  assert_failure
  assert_output --partial "the rules in force on ${GH_REPO}/${GH_BRANCH} did not come back as a list"
  refute_output --partial "jq: error"
}

@test "a failed branch read is reported, not phrased as a missing branch" {
  export GH_FAIL_BRANCH=403

  _run

  assert_failure
  assert_output --partial "cannot read ${GH_REPO}/${GH_BRANCH}"
  assert_output --partial "Upgrade to GitHub Pro"
  refute_output --partial "has no branch"
}

@test "a successful protection response that is not one is refused" {
  # Reading a 200 this tool cannot interpret as "absent" is how the checks it
  # enforces get silently dropped.
  export GH_CLASSIC="true"
  export GH_CLASSIC_JSON='{"message":"Not Found","status":"200"}'

  _run

  assert_failure
  assert_output --partial "came back in an unexpected shape"
}

@test "a 404 on the branch read still means the branch is missing" {
  export GH_FAIL_BRANCH=404

  _run

  assert_failure
  assert_output --partial "has no branch '${GH_BRANCH}' to protect"
}

# ── Ordering: protection first, deletions after ─────────────────────────────

@test "the ruleset is written before classic protection is deleted" {
  export GH_CLASSIC="true"

  _run --apply --remove-classic-protection

  assert_success
  local post put del
  post=$(grep -n -- "method POST repos/${GH_REPO}/rulesets\|method PUT repos/${GH_REPO}/rulesets" "$GH_LOG" | head -1 | cut -d: -f1)
  del=$(grep -n -- "DELETE repos/${GH_REPO}/branches/${GH_BRANCH}/protection" "$GH_LOG" | head -1 | cut -d: -f1)
  [ -n "$post" ] && [ -n "$del" ] && [ "$post" -lt "$del" ]
}

@test "a failed ruleset write leaves classic protection in place" {
  export GH_CLASSIC="true"
  export GH_FAIL_WRITE="true"

  _run --apply --remove-classic-protection

  assert_failure
  assert_output --partial "failed to create ruleset"
  ! grep -q "DELETE repos/${GH_REPO}/branches/${GH_BRANCH}/protection" "$GH_LOG"
}

# ── Other rulesets ──────────────────────────────────────────────────────────

@test "another repository ruleset on the branch is kept by default" {
  export GH_PRE_RULES_JSON='[{"type":"non_fast_forward","ruleset_id":99,"ruleset_source_type":"Repository","ruleset_source":"GET-E/small-repo"}]'

  _run --apply

  assert_success
  assert_output --partial "left alone"
  ! grep -q "DELETE repos/${GH_REPO}/rulesets/99" "$GH_LOG"
}

@test "--reset-other-rulesets deletes another repository ruleset" {
  export GH_PRE_RULES_JSON='[{"type":"non_fast_forward","ruleset_id":99,"ruleset_source_type":"Repository","ruleset_source":"GET-E/small-repo"}]'

  _run --apply --reset-other-rulesets

  assert_success
  grep -q "DELETE repos/${GH_REPO}/rulesets/99" "$GH_LOG"
}

@test "an organization ruleset is reported and never deleted" {
  export GH_PRE_RULES_JSON='[{"type":"non_fast_forward","ruleset_id":55,"ruleset_source_type":"Organization","ruleset_source":"GET-E"}]'

  _run --apply --reset-other-rulesets

  assert_success
  assert_output --partial "organization ruleset"
  assert_output --partial "cannot be changed from this repository"
  ! grep -q "DELETE repos/${GH_REPO}/rulesets/55" "$GH_LOG"
}

@test "a tag ruleset is not treated as a branch ruleset" {
  # A tag ruleset never appears in the branch's effective rules.
  export GH_PRE_RULES_JSON='[]'

  _run --apply --reset-other-rulesets

  assert_success
  ! grep -q "DELETE repos/${GH_REPO}/rulesets/" "$GH_LOG"
}

# ── Idempotency ─────────────────────────────────────────────────────────────

@test "a second run updates in place with an identical body" {
  _run --apply
  assert_success
  cp "$GH_SETTINGS" "${BIN}/settings.first"
  cp "$GH_RULESET_BODY" "${BIN}/ruleset.first"
  ! grep -q "PUT repos/${GH_REPO}/rulesets" "$GH_LOG"

  export GH_RULESETS_JSON='[{"id":42,"name":"default-branch","source_type":"Repository","target":"branch"}]'
  export GH_RULESET_JSON='{"name":"default-branch","target":"branch","conditions":{"ref_name":{"include":["~DEFAULT_BRANCH"],"exclude":[]}},"rules":[{"type":"deletion"},{"type":"copilot_code_review"}]}'

  _run --apply
  assert_success
  grep -q "PUT repos/${GH_REPO}/rulesets/42" "$GH_LOG"
  diff "${BIN}/settings.first" "$GH_SETTINGS"
  diff "${BIN}/ruleset.first" "$GH_RULESET_BODY"
}

@test "reset drops rules the tool does not manage" {
  export GH_RULESETS_JSON='[{"id":42,"name":"default-branch","source_type":"Repository","target":"branch"}]'
  export GH_RULESET_JSON='{"name":"default-branch","target":"branch","conditions":{"ref_name":{"include":["~DEFAULT_BRANCH"],"exclude":[]}},"rules":[{"type":"deletion"},{"type":"copilot_code_review"}]}'

  _run --apply

  assert_success
  run jq -r '[.rules[].type] | sort | join(",")' "$GH_RULESET_BODY"
  assert_output "deletion,non_fast_forward,pull_request"
}

@test "an existing ruleset targeting another ref is retargeted at the default branch" {
  export GH_RULESETS_JSON='[{"id":42,"name":"default-branch","source_type":"Repository","target":"branch"}]'
  export GH_RULESET_JSON='{"name":"default-branch","target":"branch","conditions":{"ref_name":{"include":["refs/heads/other"],"exclude":[]}},"rules":[{"type":"deletion"}]}'

  _run --apply

  assert_success
  run jq -r '.conditions.ref_name.include[0]' "$GH_RULESET_BODY"
  assert_output "~DEFAULT_BRANCH"
}

@test "the commit-comments setting is reported as manual" {
  _run --apply

  assert_success
  assert_output --partial "Allow comments on individual commits"
}

# ── Skill ────────────────────────────────────────────────────────────────────
# The tool is useless if nothing reaches for it: before this skill existed the
# only route to it was grepping tools/. These pin the discovery triggers and
# the gotchas the 2026-11-29 session paid for, so neither can quietly go.
#
# Discovery reads the description and nothing else, so every trigger assertion
# is made against that line. All of the phrases recur in the body, where
# deleting one from the description would leave a file-wide grep green.

_skill() { printf '%s' "${TEST_DIR}/../skills/gh-configure-repo/SKILL.md"; }

_skill_description() {
  sed -n 's/^description: "\(.*\)"$/\1/p' "$(_skill)"
}

@test "ships a gh-configure-repo skill whose description triggers on branch protection" {
  local skill
  skill="$(_skill)"
  [ -f "$skill" ]
  run grep -q '^name: devbot:gh-configure-repo$' "$skill"
  assert_success

  local desc
  desc="$(_skill_description)"
  [ -n "$desc" ] || {
    echo "no single-line quoted description in $skill"
    return 1
  }
  local phrase
  for phrase in "protect the default branch" "branch protection" \
    "require a PR on main" "require a status check" "ruleset"; do
    [[ "$desc" == *"$phrase"* ]] || {
      echo "description does not trigger on: $phrase"
      return 1
    }
  done
}

@test "the skill names gh-configure-repo as the action and both run modes" {
  local skill
  skill="$(_skill)"

  run grep -qF 'devbot tool gh-configure-repo' "$skill"
  assert_success
  run grep -qF -- '--apply' "$skill"
  assert_success
  # Dry run is the default, so the skill states it rather than implying it.
  run grep -qi 'dry run' "$skill"
  assert_success
}

@test "the skill carries the plan trap, the check context, and the never-run gate" {
  local skill
  skill="$(_skill)"

  run grep -qi 'free plan' "$skill"
  assert_success
  run grep -qF '403' "$skill"
  assert_success
  # The required check is the check run's context — the job's name:, not the workflow's.
  run grep -qF "job's \`name:\`" "$skill"
  assert_success
  run grep -qi 'never run' "$skill"
  assert_success
  run grep -qi 'reopen' "$skill"
  assert_success
  # close/reopen only fires a pull_request workflow; the push remedy is the rest.
  run grep -qF 'git commit --allow-empty' "$skill"
  assert_success
}

@test "the skill says what removing classic protection drops" {
  local skill flat phrase
  skill="$(_skill)"

  # The same list the plan output is held to: the ruleset carries the checks
  # only, and hardcodes one approval.
  flat="$(_flatten "$(cat "$skill")")"
  while IFS= read -r phrase; do
    [[ "$flat" == *"$phrase"* ]] || {
      echo "the skill does not document the loss of: $phrase"
      return 1
    }
  done < <(_classic_losses)

  # The bypassing note is the other half: admins are not restricted by a
  # classic rule unless it says so.
  run grep -qF 'Do not allow bypassing' "$skill"
  assert_success
}

@test "the skill carries the strict policy, the admin stop, and the solo-maintainer override" {
  local skill
  skill="$(_skill)"

  run grep -qF 'strict_required_status_checks_policy' "$skill"
  assert_success
  # The tool's first hard stop.
  run grep -qF 'Admin permission on the repository' "$skill"
  assert_success
  # A positive, copy-pasteable recommendation — an inverted "do not pass …"
  # cannot satisfy it.
  run grep -qF \
    'devbot tool gh-configure-repo <owner>/<name> --apply --bypass-role write --bypass pull-request' \
    "$skill"
  assert_success
  # The role set is closed by name; a numeric id is not validated.
  run grep -qF 'passed to the API unvalidated' "$skill"
  assert_success
}

@test "the skill documents the two-ruleset split and that checks are never bypassable" {
  local skill
  skill="$(_skill)"

  # The checks ruleset, by name.
  run grep -qF 'default-branch-checks' "$skill"
  assert_success
  # The central claim: an override cannot merge a red check.
  run grep -qi 'never merge a red check' "$skill"
  assert_success
  # And that the checks ruleset carries no bypass actor.
  run grep -qi 'checks ruleset never carries' "$skill"
  assert_success
}
