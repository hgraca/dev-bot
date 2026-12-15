---
date: 2026-12-11
keywords: ["php", "composer", "composer-lock", "content-hash", "git-merge"]
aliases: ["recompute content-hash", "resolve lock conflict without composer", "lock hash algorithm"]
trigger-on: ["composer-lock-conflict", "composer-content-hash"]
---

## composer.lock's `content-hash` is reproducible offline, so a lock conflict can be resolved without the container

When a dependency PR conflicts only in `composer.lock` and the project's container or composer is unavailable, the conflict resolves deterministically without running composer: take the base branch's lock wholesale (`git checkout --ours` during a rebase, `--theirs` during a merge — the sides invert), replay only the one package's entry (version, source reference, dist reference and URL, support source, time), then recompute `content-hash`. Composer derives it as the md5 of the JSON object built from the keys `name, version, require, require-dev, conflict, replace, provide, minimum-stability, prefer-stable, repositories, extra` (plus `config.platform` when present), key-sorted, encoded with `/` escaped as `\/` and no added whitespace — in Python `md5(json.dumps(rel, separators=(',',':'), ensure_ascii=True).replace('/','\\/'))` over that sorted dict. Validate the implementation before trusting it by reproducing the two hashes that already exist: the base branch's `composer.json`↔lock pair and the incoming commit's pair; when both match, the third value computed for the merged `composer.json` is sound. What licenses the hand-merge is the verification, not the hash itself: diff the resolved lock against the base and require every `packages` and `packages-dev` entry to be identical except the one being bumped, which proves no transitive drift was invented. Prefer running composer in the project container when it is available — that stays the default; this is the fallback for a conflict that would otherwise block the branch.
