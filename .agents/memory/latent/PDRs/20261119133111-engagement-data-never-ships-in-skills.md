---
date: 2026-11-19
keywords: ["pentest", "skill", "confidentiality", "sanitisation"]
aliases: ["engagement data in skills", "client report in src", "AMBER report"]
see: ["PDRs/20261024080246-skill-references-must-not-restate.md"]
---

## Engagement data never ships inside a skill

Stakeholder rule (2026-11-19): a skill derived from a penetration-test report carries the _method_, never
the engagement. Hostnames, endpoint paths, port numbers, report references, client and vendor names, and
the TLP marking all stay out of `src/` — `src/agentic/` is the tree `devbot install` copies into consumer
checkouts, so anything embedded there travels to every installation, and a TLP:AMBER+STRICT report cannot
be redistributed. Concretely, a regression baseline built from such a report uses placeholders
(`$PORTAL`, `<admin-list-endpoint>`) and states that the real targets are withheld; the agent asks the
user for the in-scope list at run time, and a check whose target cannot be supplied is reported as not
retestable rather than guessed. Sanitising the working tree is not enough on its own: the pre-squash
commit blob still holds the original values, so the fixups must be folded before the branch is pushed.
