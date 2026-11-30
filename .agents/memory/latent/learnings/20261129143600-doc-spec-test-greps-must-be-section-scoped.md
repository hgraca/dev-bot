---
date: 2026-11-29
keywords: ["audit", "audit.md", "spec test", "grep", "scoping"]
aliases: ["doc-spec test", "checklist regression test", "audit spec"]
see: ["learnings/20260927194831-01-audit-checklist-drift-external-modules.md"]
---

# A doc-spec test's greps must be scoped to the section they pin

`bin/tests/sync_run_outputs_tests.bats` guards `src/tools/devbot-cli/commands/audit.md` by grepping it. A file-wide `grep -qF` proves only that a phrase exists **somewhere** in a 270-line document, and the mutations that matter all stay green: move the rule into a NOTE elsewhere, keep the phrase while inverting the verdict next to it, or drop `--project` from one of four calls.

## The shape that holds

Extract the block and grep the extraction, with a vacuity guard so an empty extraction cannot pass:

```bash
sed -n '/^- \*\*Codebase index/,/^## /p' "$spec" >"$probe"
[ -s "$probe" ]
run grep -qF -- 'indexed and non-empty' "$probe"
```

Assert the extraction stops where it should — `grep -qF 'Vault cold-start protocol' "$probe"` with `assert_failure` proves §5 did not leak into the §4 probe. Verify the red property against `origin/main:audit.md` (`| wc -c` → 0), not just the green one against the branch.

## Pin clauses, not just vocabulary

Naming the four verbs proves the probe is mentioned; it does not prove it still requires a non-zero count, a file under the project, a source body, a single retry, or the two verdicts. Copilot's remote rounds on GET-E/dev-bot#246 made this point three times in three different shapes — each round was a narrower version of "the test pins words, not behaviour". Listing the behavioural clauses in the assertion loop closes all three at once.
