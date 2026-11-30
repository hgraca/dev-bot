---
date: 2026-11-29
keywords: ["skill-test", "description", "bats", "discovery", "grep"]
aliases: ["trigger test passes while discovery is broken", "skill frontmatter assertion"]
---

# A skill's trigger test must read the description line, not the file

A test named "the skill's description triggers on X" that greps the whole `SKILL.md` cannot fail for
the property it names: the trigger phrases also appear in the body (in `## When to Apply`, in prose),
so deleting them from the frontmatter leaves the suite green while skill discovery — which matches the
description alone — is broken. Extract the line and assert against that:

```bash
desc="$(sed -n 's/^description: "\(.*\)"$/\1/p' "$skill")"
for phrase in "protect the default branch" "require a status check"; do
  [[ "$desc" == *"$phrase"* ]] || { echo "description does not trigger on: $phrase"; return 1; }
done
```

Two further rules for content assertions on markdown, both learned from a review loop: assert a
phrase only in the surface that is supposed to carry it, and make the match line-break independent
(`tr '\n' ' ' | tr -s ' '` before matching) — prose wraps, and a wrap is not a missing claim. When two
artefacts must agree (a skill and a tool's output, say), keep **one** list in the test file and assert
both surfaces against it, so neither can drift while the other is updated.
