---
date: 2026-10-26
keywords: ["phpunit", "assertion", "array_keys", "contract-test"]
aliases: ["field set assertion", "key list assertion", "assertSame pins order"]
trigger-on: ["phpunit-key-set-assertion"]
---

## Pin a payload's field set with `assertEqualsCanonicalizing`, not `assertSame`

To assert that a response exposes exactly a given set of keys, the natural one-liner is `assertSame([...], array_keys($payload))` — but PHP compares arrays by key/value pair, so for a list the integer keys are the positions and `assertSame` also pins **order**. A cosmetic reorder of the payload then fails a test that was meant to check the field set, which is a test failing on a non-defect. `assertEqualsCanonicalizing([...], array_keys($payload))` sorts both sides before comparing, so it asserts the set alone — the property a field-set contract actually cares about. Reach for `assertSame` on key lists only when order is genuinely part of the contract (e.g. a rendered sequence).
