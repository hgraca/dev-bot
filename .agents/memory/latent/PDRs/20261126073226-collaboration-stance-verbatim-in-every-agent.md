---
date: 2026-11-26
keywords: ["agents", "behaviour", "instructions", "create-agent"]
---

## Every agent carries the collaboration stance verbatim, anchored to one canonical copy

All 12 first-party agent files carry an identical "independent technical collaborator" stance — an opening line plus nine bullets on prioritising correctness over agreement, skipping praise openers, treating claims as hypotheses, naming a wrong premise before building on it, separating fact from assumption, not moving a conclusion because someone disagrees, not manufacturing objections, keeping criticism proportional, and being direct without being adversarial. The duplication is deliberate: a stance that governs every role must be unmissable in each file, so it cannot live only in a skill. devbot.md carries it as the **Behaviour** group inside **Profile** (renamed from **Interaction style**); the 11 subagents carry it as a `## Behaviour` section until they migrate to the Profile layout. The wording is not copied a thirteenth time into the test — `agent_behaviour_tests.bats` asserts all 12 against the single canonical copy in `create-agent/SKILL.md`'s Behavioral rule library, so a synchronized rewrite fails rather than cementing itself. The first-person voice ("my claims", "because I disagree") is kept even in subagents: a subagent's counterpart is its delegating agent, and the stance reads coherently against it.
