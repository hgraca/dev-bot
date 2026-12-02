---
date: 2026-12-02
keywords: ["devbot", "skills", "SKILL.MD", "external-modules", "case-sensitivity"]
aliases: ["uppercase SKILL.MD", "skill discovery casing"]
trigger-on: ["skill-discovery", "external-module-skill-harvest"]
---

## Skill discovery matches `SKILL.md` case-sensitively, and upstreams ship `SKILL.MD`

Every harvest in this toolkit looks for the literal name `SKILL.md`: the Claude Code flattener
walks `find … -name SKILL.md`, and the OpenCode host derives a skill's id from the `SKILL.md`
parent directory. A vendored repository that ships `SKILL.MD` — `amplitude/builder-skills` does,
for `monitor-experiments` — is therefore an invisible skill: no warning, it simply never appears
in the palette, which reads as "the module forgot to ship it".

Two fixes are needed, because the failures are independent. The walks over fetched or vendored
content use `find -iname SKILL.md` (the two `external-modules` harvests and the Claude flattener)
so a case variant is still found and linked under the canonical lowercase name. The OpenCode side
cannot be fixed in a walk — the host does the discovery — so the external-modules mirror step
renames case variants to `SKILL.md` inside each declared `skills` path, after validating the path
map (no absolute path, no `..`) and only for a managed `vendor/` clone, never a `local_path`
module whose tree belongs to the user.
