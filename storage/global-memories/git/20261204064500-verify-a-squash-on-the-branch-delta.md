---
date: 2026-12-04
keywords: ["git", "rebase", "autosquash", "patch-id", "fixup"]
aliases: ["verify a squash dropped nothing", "tree equality after a rebase", "patch-id ignores whitespace"]
trigger-on: ["git-autosquash-verification", "squash-fixups"]
---

## Verify a squash on the branch delta, and know what each identity can prove

A resumed `git rebase --continue` can silently skip a fixup and still print "Successfully rebased", so the fold must be verified by content, not by the exit message. `HEAD^{tree}` is exact — it catches every change, a whitespace-only fixup included — but only while the base has not moved; the procedure fetches `origin/<default>` immediately before the rebase, so when the base advanced the tree legitimately carries it and an unconditional tree check pushes a correct squash into a `reset --hard` loop. `git diff origin/<default>...HEAD | git patch-id --stable` is the identity that survives a moved base, because patch-id ignores hunk line numbers and whitespace — the same property that makes it blind to a whitespace-only fixup. So: tree equality while `origin/<default>` is unchanged, patch-id when it moved, and never a raw `git hash-object` of the diff, whose hunk headers move with the base. Branch the check on the base's sha (`if [ "$(git rev-parse origin/<default>)" = "$base" ]`), never chain the two tests with `&&` — the first failure would short-circuit the fallback.
