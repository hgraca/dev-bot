#!/usr/bin/env bats
# Contract for the team (portfolio) report: the command's front matter, the
# docs.md manifest, and the folding rules that decide every number the report
# prints. Nothing here touches GitHub — the collector's pure functions are what
# a wrong report would come from.

setup() {
  MODULE="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"
  COMMAND="${MODULE}/commands/forensics-team-report.md"
  LIB="${MODULE}/lib/team_report.py"
  export PYTHONPATH="${MODULE}/lib"
}

@test "command frontmatter names devbot:forensics-team-report" {
  grep -q '^name: devbot:forensics-team-report$' "$COMMAND"
}

@test "command declares a description" {
  grep -q '^description: .\+' "$COMMAND"
}

@test "docs.md commands manifest equals the files on disk" {
  local expected actual
  expected="$(cd "$MODULE/commands" && ls *.md | sed 's/\.md$//' | sort | tr '\n' ' ')"
  actual="$(sed -n 's/^commands:[[:space:]]*\[\(.*\)\][[:space:]]*$/\1/p' "$MODULE/docs.md" |
    tr -d '"' | tr ',' '\n' | sed '/^$/d' | tr -d ' ' | tr '\n' ' ')"
  [ "$expected" = "$actual" ]
}

@test "empty argument asks for the repo owner instead of guessing it" {
  run bash -c "tr '\n' ' ' < '$COMMAND'"
  [[ "$output" == *"take the owner from the current project"* ]]
}

@test "the command asks which repos to include and never assumes them" {
  grep -q 'ask which to include' "$COMMAND"
}

@test "the command points at the forensics skill instead of restating the views" {
  grep -qF 'devbot:forensics' "$COMMAND"
  ! grep -qF 'Tornhill' "$COMMAND"
}

@test "test paths are excluded but names containing Test are production code" {
  run python3 -c '
import team_report as t
cases = {
  "tests/Integration/RideControllerTest.php": True,
  "src/pages/x/App.spec.tsx": True,
  "cypress/integration/sign-in.cy.ts": True,
  "app/Models/Booking.php": False,
  "app/Presentation/Cli/Billing/OnDemand/SeedBillingTestDataCliCommand.php": False,
}
wrong = [p for p, want in cases.items() if bool(t.TEST_RE.search(p)) != want]
raise SystemExit(1 if wrong else 0)'
  [ "$status" -eq 0 ]
}

@test "automation identities are separated from people" {
  run python3 -c '
import team_report as t
assert t.is_automation("Dependabot")
assert t.is_automation("dependabot (bot)")
assert t.is_automation("Pipeline Bot", {"Pipeline Bot"})
assert not t.is_automation("Ada Lovelace")
assert not t.is_automation("octocat")'
  [ "$status" -eq 0 ]
}

@test "a canonical name from the identity file wins over the git author name" {
  run python3 -c '
import team_report as t
folded = {"Ada Lovelace": {"display": "ada", "canonical": True}}
raw = {"display": "ada"}
assert t.label(folded, "Ada Lovelace") == "Ada Lovelace"
assert t.label(raw, "ada@example.com") == "ada"'
  [ "$status" -eq 0 ]
}

@test "the draft fold joins only a noreply address to its own login" {
  run env PYTHONPATH="${MODULE}/lib" python3 -c '
import team_report as t
people = {
  "163877942+octocat@users.noreply.github.com": {},
  "octocat": {},
  "dev.lastname@example.com": {},
  "devlogin": {},
}
groups = t.suggest(people)
assert groups["octocat"]["logins"] == ["octocat"], groups
assert "163877942+octocat@users.noreply.github.com" in groups["octocat"]["emails"]
assert groups["devlogin"]["emails"] == []              # not guessed: no shared token
assert groups["dev.lastname@example.com"]["logins"] == []  # left for the user to name'
  [ "$status" -eq 0 ]
}

@test "the draft fold keeps two people sharing a local part apart" {
  run env PYTHONPATH="${MODULE}/lib" python3 -c '
import team_report as t
groups = t.suggest({"alice@example.com": {}, "alice@other.example": {}})
assert len(groups) == 2, groups                      # merging would combine two people
assert groups["alice@example.com"]["emails"] == ["alice@example.com"]
assert groups["alice@other.example"]["emails"] == ["alice@other.example"]'
  [ "$status" -eq 0 ]
}

@test "the collector refuses a path that is not a git checkout, without a traceback" {
  run python3 "$LIB" --repos nope --root "$BATS_TEST_TMPDIR" \
    --since 2026-01-01 --until 2026-02-01 --out "$BATS_TEST_TMPDIR/r.md" --no-mine
  [ "$status" -eq 1 ]
  [[ "$output" == *"not a git checkout"* ]]
  [[ "$output" != *"Traceback"* ]]
}

@test "render: commits but no merged PRs does not divide by zero" {
  run env PYTHONPATH="${MODULE}/lib" python3 -c '
import types, team_report as t
args = types.SimpleNamespace(since="2026-01-01", until="2026-02-01")
people = {"Ada": {"commits": 5, "prs": 0, "repos": {"r"}, "chg_c": [1], "chg_p": [],
                  "ttm": [], "per_day_c": 0, "per_day_p": 0, "added": 10,
                  "removed": 2, "files": 3, "display": "Ada", "canonical": True}}
ctx = {"repos": {"r": {"commits": 5, "prs": 0, "added": 10, "removed": 2,
                       "contributors": {"Ada": 5}}},
       "seen": {"emails": set(), "logins": set()}, "automation": set()}
body = t.render(args, people, ctx)
assert any("Largest human contributor" in line for line in body), body[:3]
total = [line for line in body if line.startswith("| **Total")]
assert total and "| **0** | **0** |" in total[0], total   # no PRs: never 100 %'
  [ "$status" -eq 0 ]
}

@test "the collector writes an identity draft and stops when --identities is absent" {
  local repo bin out
  repo="${BATS_TEST_TMPDIR}/repo"
  bin="${BATS_TEST_TMPDIR}/bin"
  out="${BATS_TEST_TMPDIR}/report.md"
  mkdir -p "$repo" "$bin"
  git -C "$repo" init -q
  git -C "$repo" config user.email ada@example.com
  git -C "$repo" config user.name Ada
  echo x >"$repo/a.txt"
  git -C "$repo" add -A
  git -C "$repo" commit -qm "chore: seed"
  git -C "$repo" remote add origin git@github.com:octocat/x.git
  cat >"${bin}/gh" <<'SH'
#!/usr/bin/env bash
case "${1:-}" in
  --version) echo "gh version 2.86.0" ;;
  auth) exit 0 ;;
  *) echo '{"data":{"repository":{"nameWithOwner":"octocat/x"},"search":{"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[]}}}' ;;
esac
SH
  chmod +x "${bin}/gh"

  run env FORENSICS_GH="${bin}/gh" python3 "$LIB" --repos repo \
    --root "${BATS_TEST_TMPDIR}" --since 2026-01-01 --until 2026-02-01 \
    --out "$out" --no-mine
  [ "$status" -eq 0 ]
  [[ "$output" == *"STOP"* ]]
  [[ "$output" != *"Traceback"* ]]
  [ -f "${out}.identities.json" ]
  grep -q '"_observed"' "${out}.identities.json"
  [ ! -f "$out" ]
}

@test "loc: a commit on the window's first day is counted" {
  local repo
  repo="${BATS_TEST_TMPDIR}/dated"
  mkdir -p "$repo"
  git -C "$repo" init -q
  git -C "$repo" config user.email ada@example.com
  git -C "$repo" config user.name Ada
  echo one >"$repo/a.txt"
  git -C "$repo" add -A
  GIT_AUTHOR_DATE="2026-01-01T00:30:00+00:00" GIT_COMMITTER_DATE="2026-01-01T00:30:00+00:00" \
    git -C "$repo" commit -qm "chore: first"

  # A bare date reaches git as "now o'clock" and drops that day's earlier commits.
  run env PYTHONPATH="${MODULE}/lib" python3 -c "
import team_report as t
per_author, totals = t.loc('${BATS_TEST_TMPDIR}', 'dated', '2026-01-01', '2026-01-02')
assert totals['added'] == 1, totals
"
  [ "$status" -eq 0 ]
}

@test "an excluded contributor is resolved from any alias and left out of the tables" {
  run env PYTHONPATH="${MODULE}/lib" python3 -c '
import team_report as t
folded = {
  "Ada Lovelace": {"emails": {"ada@example.com"}, "logins": {"alovelace"}},
  "Grace Hopper": {"emails": {"grace@example.com"}, "logins": {"ghopper"}},
}
# a name, an address and a login all name the same person
assert t.resolve_exclusions(["Ada Lovelace"], folded) == {"Ada Lovelace"}
assert t.resolve_exclusions(["ada@example.com"], folded) == {"Ada Lovelace"}
assert t.resolve_exclusions(["alovelace"], folded) == {"alovelace", "Ada Lovelace"}
all_three = t.resolve_exclusions(["Ada Lovelace", "grace@example.com", " "], folded)
assert all_three == {"Ada Lovelace", "Grace Hopper"}, all_three'
  [ "$status" -eq 0 ]
}
