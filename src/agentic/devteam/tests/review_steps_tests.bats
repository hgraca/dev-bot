#!/usr/bin/env bats
# =============================================================================
# src/agentic/devteam/tests/review_steps_tests.bats
# Guards the properties that keep a review fast and its checks discoverable:
# the skill body stays small because the checks live in per-surface slices, the
# index names every slice and nothing else, no slice loses its numbering, and no
# instruction tells the reviewer to run the suite before reading the diff.
#
# The wording must stay generic — technique a future reviewer can apply, not a
# post-mortem naming one codebase or one reviewing tool.
# =============================================================================

setup() {
    bats_load_library bats-support
    bats_load_library bats-assert

    TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
    MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
    SKILL_DIR="${MODULE_DIR}/skills/review-implementation"
    SKILL="${SKILL_DIR}/SKILL.md"
    REFS="${SKILL_DIR}/references"
    AGENT="${MODULE_DIR}/agents/reviewer.md"

    FLAT="$BATS_TEST_TMPDIR/skill-flat.md"
    tr '\n' ' ' <"$SKILL" | tr -s ' ' >"$FLAT"

    ALL="$BATS_TEST_TMPDIR/all-flat.md"
    cat "$SKILL" "$REFS"/*.md | tr '\n' ' ' | tr -s ' ' >"$ALL"
}

@test "the skill body stays inside the size budget" {
    # The checks belong in references/, which is read on demand. A body that
    # grows past the budget is the regression this whole split exists to stop,
    # so it fails here rather than degrading every review silently.
    local n
    n="$(wc -l <"$SKILL" | tr -d ' ')"
    [ "$n" -le 500 ] || fail "SKILL.md is $n lines; a new check belongs in references/, not the step list"
}

@test "the skill carries every step it numbers, contiguously" {
    local step
    for step in \
        "Registration Completeness" \
        "Hand-Maintained Coverage Lists" \
        "Claims About Existing Mechanisms" \
        "Unverifiable Claims" \
        "Exit-Status Semantics" \
        "Working-Directory Scope" \
        "Procedure Described as Enforcement" \
        "Second-Order Damage While Fixing" \
        "Decision Tables and Retry Paths Cover Every Reachable State" \
        "A Conditional Gate Defines Its Term"; do
        run grep -qF "$step" "$SKILL"
        assert_success
    done
}

@test "each step states what to do, not just a subject" {
    # A heading with no instruction is a title, and a title catches nothing. The
    # step set is derived, never a literal window.
    local numbers expect n
    numbers="$(grep -oE '^### [0-9]+\.' "$SKILL" | grep -oE '[0-9]+' | sort -n)"
    expect="$(seq "$(printf '%s\n' "$numbers" | head -1)" "$(printf '%s\n' "$numbers" | tail -1)")"
    [ "$numbers" = "$expect" ] || fail "step numbering is not contiguous: $(printf '%s' "$numbers" | tr '\n' ' ')"

    n="$(printf '%s\n' "$numbers" | wc -l | tr -d ' ')"
    [ "$n" -ge 26 ] || fail "expected at least 26 numbered steps, found $n"

    local empty
    empty="$(awk '
        /^### 0\. /{ t=""; b=0; next }
        /^### [0-9]+\./{ if (t != "" && b == 0) print t; t=$0; b=0; next }
        /^## /{ if (t != "" && b == 0) print t; t=""; next }
        /^- /{ if (t != "") b++ }
        END{ if (t != "" && b == 0) print t }
    ' "$SKILL")"
    [ -z "$empty" ] || fail "steps with no instruction: $empty"
}

@test "the index names every slice, and every named slice exists" {
    local index block
    index="$BATS_TEST_TMPDIR/index.md"
    awk '/^## Check index/{f=1;next} /^## /{f=0} f' "$SKILL" >"$index"
    [ -s "$index" ] || fail "the check index was not found"

    # Every file on disk must be reachable from the index, or a check is
    # invisible: the reviewer never learns the file exists.
    local f name
    for f in "$REFS"/*.md; do
        name="$(basename "$f")"
        run grep -qF "$name" "$index"
        [ "$status" -eq 0 ] || fail "references/$name is not named in the check index"
    done

    # And the other direction: a row pointing at a file that does not exist
    # sends the reviewer to nothing.
    local listed
    listed="$(grep -oE '`[a-z-]+\.md`' "$index" | tr -d '`' | sort -u)"
    for name in $listed; do
        [ -f "$REFS/$name" ] || fail "the index names references/$name, which does not exist"
    done
}

@test "the index is declared a reading order, not a filter" {
    # The safety property of the split: a reviewer must not treat an unmatched
    # trigger as "no checks apply", which is the silent gap the step list warns
    # about under its own selector check.
    run grep -qF 'The index is a reading order, not a filter' "$FLAT"
    assert_success
    # The clause, not the word: "always" appears all over the file.
    run grep -qF 'Read `references/generic-checks.md` **always**' "$FLAT"
    assert_success
}

@test "every slice declares the trigger that selects it" {
    local f
    for f in "$REFS"/*.md; do
        run grep -qE '^(Always read|Read when)' "$f"
        [ "$status" -eq 0 ] || fail "references/$(basename "$f") does not state when to read it"
    done
}

@test "every slice numbers its checks from 1, contiguously" {
    local f numbers expect
    for f in "$REFS"/*.md; do
        numbers="$(grep -oE '^[0-9]+\. ' "$f" | tr -d '. ' | sort -n)"
        [ -n "$numbers" ] || fail "references/$(basename "$f") carries no numbered checks"
        expect="$(seq 1 "$(printf '%s\n' "$numbers" | tail -1)")"
        [ "$numbers" = "$expect" ] || fail "references/$(basename "$f") numbering has a gap: $(printf '%s' "$numbers" | tr '\n' ' ')"
    done
}

@test "no instruction tells the reviewer to run the suite before reading" {
    # The commit protocol already ran the suite before every commit under
    # review. A second run costs minutes and proves nothing the changeset did
    # not; the ceiling is one scoped run, batched at the end.
    local banned
    for banned in 'Run test command' 'Run the test suite' 'Run Test Suite' 'run the test suite before'; do
        # The corpus, not the body: every slice is loaded by the changed skill and
        # can carry the mandate its own file never mentions.
        run grep -qF "$banned" "$ALL"
        assert_failure
        run grep -qF "$banned" "$AGENT"
        assert_failure
    done
    run grep -qF 'At most one run per review' "$FLAT"
    assert_success
    run grep -qF 'Take the evidence from the changeset' "$FLAT"
    assert_success
    run grep -qF 'Take test evidence from the changeset' "$AGENT"
    assert_success
}

@test "every slice carries exactly the checks it is expected to" {
    # The complete inventory: one exact count per slice, every slice named. A check
    # deleted from both the step list and its slice fails here, where a sample of
    # markers and a size floor both pass. Adding or removing a check deliberately
    # means editing this table, which is the reviewable moment.
    local slice expected actual
    while read -r slice expected; do
        [ -n "$slice" ] || continue
        [ -f "$REFS/$slice" ] || fail "references/$slice is missing"
        actual="$(grep -cE '^[0-9]+\. ' "$REFS/$slice")"
        [ "$actual" -eq "$expected" ] ||
            fail "references/$slice carries $actual checks, inventory says $expected"
    done <<'INVENTORY'
architecture-checks.md 5
concurrency-checks.md 27
config-checks.md 36
doc-checks.md 11
generic-checks.md 47
io-checks.md 31
kubernetes.md 20
laravel.md 15
make.md 3
packaging-checks.md 24
php.md 12
shell-checks.md 26
storage-checks.md 26
test-checks.md 31
ui-checks.md 14
INVENTORY

    # Every file on disk is in the inventory, so a new slice cannot escape it.
    local found=0 f
    for f in "$REFS"/*.md; do found=$((found + 1)); done
    [ "$found" -eq 15 ] || fail "references/ holds $found slices; the inventory names 15"
}

@test "each section's key property survives the split" {
    # Each marker is a property the old single file carried, drawn from a different
    # section. A check deleted from both the step list and its slice is invisible to
    # the per-file numbering tests, which is exactly how the template's four
    # properties went missing.
    local marker
    local -a markers=(
        "TOCTOU / concurrent modification"
        "Atomic commit structure"
        "A test fixture reproduces the production"
        "assertions removed or narrowed"
        "The project's architecture rules reach"
        "Credentials hashed before persistence"
        "Async/distributed command correctness"
        "Kubernetes Manifest Consistency"
        "Prerequisites are unordered under"
        "no code is silently mapped to success"
        "not to wherever the process happens to run"
        "Documentation must match implementation"
    )
    for marker in "${markers[@]}"; do
        run grep -qF -- "$marker" "$ALL"
        [ "$status" -eq 0 ] || fail "property lost across the split: $marker"
    done
}

@test "the registration step asks the question that catches a never-wired artifact" {
    run grep -qF 'would the suite stay green' "$FLAT"
    assert_success
}

@test "the coverage-list step flags the pattern, not only the omission" {
    run grep -qF 'literal list that must be edited with every addition is a latent blind spot' "$FLAT"
    assert_success
}

@test "the second-order step covers a replacement that matched nothing" {
    run grep -qF 'a replacement that silently matched nothing looks exactly like a successful edit' "$FLAT"
    assert_success
}

@test "the agent points at the steps instead of restating them" {
    run grep -qF 'devbot:review-implementation' "$AGENT"
    assert_success
    # The agent carries the habit; the numbered steps belong to the skill.
    run grep -qF 'Registration Completeness' "$AGENT"
    assert_failure
}

@test "the retry check covers a shape-based claim, not only a retry" {
    # Scoped to the one item and ending where the next one starts: the sibling
    # check lives in the same slice now, so a file-level matcher would pass on
    # the neighbour's text.
    local block="$BATS_TEST_TMPDIR/retry-block.md"
    awk '/^[0-9]+\. \*\*A retry.s guard/ { print; on = 1; next }
         on && /^[0-9]+\. \*\*/ { exit }
         on { print }' "$REFS/io-checks.md" >"$block"
    [ -s "$block" ] || fail "the retry-guard item was not found in io-checks.md"
    run grep -qF 'bounded, safe or behaviour-equivalent' "$block"
    assert_success
    run grep -qF 'shared interceptor' "$block"
    assert_failure
}

@test "the agent carries none of the phrases it stopped restating" {
    local phrase
    for phrase in 'v1 typings' 'do not read code'; do
        run grep -qF "$phrase" "$AGENT"
        assert_failure
    done
}

@test "the industry-standard rule is stated once, not once per list" {
    local n
    n="$(grep -c 'industry-standard' "$AGENT")"
    [ "$n" -eq 1 ] || fail "the industry-standard rule appears $n times in the agent"
}

@test "the wording names no codebase, vendor or reviewing tool" {
    # Generic technique: a step that names one incident is not reusable. Scoped
    # to the eight-plus steps, which is where the rule was added.
    local block="${BATS_TEST_TMPDIR}/steps-block.md"
    awk '/^### 16\. /{inblock=1} /^## Check index/{inblock=0} inblock' "$SKILL" >"$block"
    [ -s "$block" ] || fail "the eight-step block was not found"

    local banned
    for banned in 'copilot' 'get-e' 'lbvd' 'pentest 2025' 'jira'; do
        run grep -qiF "$banned" "$block"
        assert_failure
    done
}
