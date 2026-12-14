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

@test "the command excludes auto-deploying gitops repos by default" {
  run bash -c "tr '\n' ' ' < '$COMMAND'"
  [[ "$output" == *"auto-deploying GitOps repos"* ]]
  [[ "$output" == *'`syncPolicy.automated`'* ]]
  [[ "$output" == *'a Flux `Kustomization` reconciling this repo with apply on'* ]]
  [[ "$output" == *"a workflow triggered by a push to the default branch whose job deploys"* ]]
}

@test "the command refuses manual-sync or source-only manifests as evidence" {
  run bash -c "tr '\n' ' ' < '$COMMAND'"
  [[ "$output" == *"Exclude a repo only on configuration that shows its default branch"* ]]
  [[ "$output" == *"A manual-sync Application, a Flux \`GitRepository\` alone"* ]]
  [[ "$output" == *"is not evidence"* ]]
}

@test "the command checks repo contents, not names, and defines the default branch" {
  run bash -c "tr '\n' ' ' < '$COMMAND'"
  [[ "$output" == *"Decide from file contents, not names"* ]]
  [[ "$output" == *"git/trees/<default>?recursive=1"* ]]
  [[ "$output" == *"--jq .default_branch"* ]]
  [[ "$output" == *"only a place to look, never the evidence"* ]]
}

@test "the command never asks whether to exclude gitops repos, it says so" {
  run bash -c "tr '\n' ' ' < '$COMMAND'"
  [[ "$output" == *"Never ask whether to exclude them; exclude them and say so."* ]]
}

@test "the command keeps infrastructure and observability repos in scope" {
  run bash -c "tr '\n' ' ' < '$COMMAND'"
  [[ "$output" == *"Infrastructure and observability repos"* ]]
  [[ "$output" == *"only an automatic deployment on push puts a repo out"* ]]
}

@test "the command includes an explicitly named repo even when the default dropped it" {
  run bash -c "tr '\n' ' ' < '$COMMAND'"
  [[ "$output" == *"names explicitly is included even when the default dropped it"* ]]
}

@test "the command's repo table carries the in-scope/excluded status column" {
  grep -qF '`in scope`' "$COMMAND"
  grep -qF '`excluded — deploys on push`' "$COMMAND"
}

@test "the default selection holds only in-scope repos" {
  run bash -c "tr '\n' ' ' < '$COMMAND'"
  [[ "$output" == *"The default selection is every non-archived, non-fork in-scope repo"* ]]
  [[ "$output" == *"the excluded ones stay out of it"* ]]
}

@test "the command reports the gitops repos it excluded by default" {
  run bash -c "tr '\n' ' ' < '$COMMAND'"
  [[ "$output" == *"naming the GitOps repos excluded by default"* ]]
}

@test "the command points at the forensics skill instead of restating the views" {
  grep -qF 'devbot:forensics' "$COMMAND"
  ! grep -qF 'Tornhill' "$COMMAND"
}

@test "the command says --exclude reaches the headline and concentration figures" {
  run bash -c "tr '\n' ' ' < '$COMMAND'"
  [[ "$output" == *"Repo-concentration totals and shares"* ]]
  [[ "$output" != *"per-developer tables only"* ]]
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

@test "render: an excluded developer is not counted as automation" {
  run env PYTHONPATH="${MODULE}/lib" python3 -c '
import types, team_report as t
args = types.SimpleNamespace(since="2026-01-01", until="2026-02-01")

def person(name, commits, prs):
    return {"commits": commits, "prs": prs, "repos": {"r"}, "chg_c": [1], "chg_p": [1],
            "ttm": [1], "per_day_c": 0, "per_day_p": 0, "added": 10, "removed": 2,
            "files": 3, "display": name, "canonical": True}

people = {"Ada": person("Ada", 5, 1), "Bob": person("Bob", 7, 2),
          "Dependabot": person("Dependabot", 1, 0)}
ctx = {"repos": {"r": {"commits": 13, "prs": 3, "added": 30, "removed": 6,
                       "contributors": {"Ada": 5, "Bob": 7, "Dependabot": 1}}},
       "seen": {"emails": set(), "logins": set()},
       "automation": {"Dependabot"}, "excluded": {"Bob"}}
body = t.render(args, people, ctx)
headline = [line for line in body if line.startswith("- Human work:")][0]
assert headline == ("- Human work: **5 commits / 1 PR**; automation accounts for "
                    "1 commit and 0 PRs; 7 commits / 2 PRs from 1 excluded developer."), headline'
  [ "$status" -eq 0 ]
}

@test "render: the excluded clause survives a window with no commits" {
  run env PYTHONPATH="${MODULE}/lib" python3 -c '
import types, team_report as t
args = types.SimpleNamespace(since="2026-01-01", until="2026-02-01")

def person(name, commits, prs):
    return {"commits": commits, "prs": prs, "repos": {"r"}, "chg_c": [], "chg_p": [1],
            "ttm": [1], "per_day_c": 0, "per_day_p": 0, "added": 0, "removed": 0,
            "files": 0, "display": name, "canonical": True}

people = {"Ada": person("Ada", 0, 1), "Bob": person("Bob", 0, 2)}
ctx = {"repos": {"r": {"commits": 0, "prs": 3, "added": 0, "removed": 0,
                       "contributors": {}}},
       "seen": {"emails": set(), "logins": set()},
       "automation": set(), "excluded": {"Bob"}}
body = t.render(args, people, ctx)
headline = [line for line in body if line.startswith("- Human work:")][0]
assert "**0 commits / 1 PR**" in headline, headline
assert "2 PRs from 1 excluded developer" in headline, headline'
  [ "$status" -eq 0 ]
}

@test "render: repo concentration is recomputed without the excluded developer" {
  run env PYTHONPATH="${MODULE}/lib" python3 -c '
import types, team_report as t
args = types.SimpleNamespace(since="2026-01-01", until="2026-02-01")

def person(name, commits, prs):
    return {"commits": commits, "prs": prs, "repos": {"r"}, "chg_c": [1], "chg_p": [1],
            "ttm": [1], "per_day_c": 0, "per_day_p": 0, "added": 10, "removed": 2,
            "files": 3, "display": name, "canonical": True}

people = {"Ada": person("Ada", 5, 1), "Bob": person("Bob", 7, 2), "Cy": person("Cy", 10, 3)}
ctx = {"repos": {"alpha": {"commits": 25, "prs": 3, "added": 30, "removed": 6,
                           "contributors": {"Ada": 5, "Bob": 20}},
                 "beta": {"commits": 10, "prs": 3, "added": 10, "removed": 2,
                          "contributors": {"Cy": 10}},
                 "gamma": {"commits": 3, "prs": 0, "added": 3, "removed": 0,
                           "contributors": {"Bob": 3}}},
       "seen": {"emails": set(), "logins": set()},
       "automation": set(), "excluded": {"Bob"}}
body = t.render(args, people, ctx)
section = "\n".join(body).split("## Repo concentration")[1].split("## Analysis")[0]
rows = [line for line in section.splitlines() if line.startswith("| alpha") or
        line.startswith("| beta") or line.startswith("| gamma")]
assert [r.split("|")[1].strip() for r in rows] == ["beta", "alpha", "gamma"], rows
assert rows[1].startswith("| alpha | 5 | 1 |"), rows[1]
assert "no remaining contributor" in rows[2], rows[2]
assert "exclude the developer(s) removed at the user" in section, section'
  [ "$status" -eq 0 ]
}

# A repo whose project pins a TypeScript the engine cannot use is mineable once a
# scratch engine exists, so `ensure_engines` provisions instead of aborting.
@test "ensure_engines provisions a scratch engine for a provisionable failure" {
  local project="${BATS_TEST_TMPDIR}/repo" stub="${BATS_TEST_TMPDIR}/forensics.sh"
  local counter="${BATS_TEST_TMPDIR}/provisioned"
  mkdir -p "${project}/src"
  printf 'export const a = 1;\n' >"${project}/src/a.ts"
  git -C "${project}" init -q
  git -C "${project}" add -A >/dev/null
  git -C "${project}" -c user.email=t@example.com -c user.name=t commit -qm seed

  cat >"${stub}" <<'STUB'
#!/usr/bin/env bash
case "${1:-}" in
  doctor)
    if [[ -f "${COUNTER}" ]]; then
      printf '{"ok":true,"doctor":[{"ok":true,"lang":"ts"}],"errors":[]}\n'
      exit 0
    fi
    printf '%s\n' '{"ok":false,"doctor":[{"ok":false,"lang":"ts","error":"typescript 7.x is not supported (the compiler API was removed)","hint":"run: plugin.sh provision","engine":{"via":"project"},"provisionable":true}],"errors":[]}'
    exit 1
    ;;
  provision)
    : >"${COUNTER}"
    printf '{"ok":true}\n'
    exit 0
    ;;
esac
exit 0
STUB

  run env PYTHONPATH="${MODULE}/lib" STUB="${stub}" PROJECT="${project}" COUNTER="${counter}" \
    python3 -c '
import os, team_report as t
t.Forensics(os.environ["STUB"]).ensure_engines(os.environ["PROJECT"])
'
  [ "$status" -eq 0 ]
  [ -f "${counter}" ]
}

@test "ensure_engines reports a failure that survives provisioning, after one attempt" {
  local project="${BATS_TEST_TMPDIR}/repo" stub="${BATS_TEST_TMPDIR}/forensics.sh"
  local counter="${BATS_TEST_TMPDIR}/provisions"
  mkdir -p "${project}/src"
  printf 'export const a = 1;\n' >"${project}/src/a.ts"
  git -C "${project}" init -q
  git -C "${project}" add -A >/dev/null
  git -C "${project}" -c user.email=t@example.com -c user.name=t commit -qm seed

  # Doctor never recovers: the loop must stop after one attempt per language
  # rather than provisioning forever.
  cat >"${stub}" <<'STUB'
#!/usr/bin/env bash
case "${1:-}" in
  doctor)
    printf '%s\n' '{"ok":false,"doctor":[{"ok":false,"lang":"ts","error":"no TypeScript engine found","hint":"add typescript to the project"}],"errors":[]}'
    exit 1
    ;;
  provision)
    echo x >>"${COUNTER}"
    printf '{"ok":true}\n'
    exit 0
    ;;
esac
exit 0
STUB

  run env PYTHONPATH="${MODULE}/lib" STUB="${stub}" PROJECT="${project}" COUNTER="${counter}" \
    python3 -c '
import os, team_report as t
try:
    t.Forensics(os.environ["STUB"]).ensure_engines(os.environ["PROJECT"])
except RuntimeError as exc:
    assert "no TypeScript engine found" in str(exc), exc
else:
    raise SystemExit("ensure_engines should have raised")
'
  [ "$status" -eq 0 ]
  [ "$(wc -l <"${counter}")" -eq 1 ]
}
