---
name: review-doc-checks
description: "Review checks: claims, procedures, runbook commands and obligations."
---

# Doc Checks

Read when the diff touches prose, a skill, an agent or a runbook.

Numbered 1..5 within this file. Report a finding with the check's
own text, not its number, because numbers differ between slices.

1. **Documentation must match implementation** — verify docs against the code: failure semantics (what retries vs fails immediately), external endpoint formats (official, not remembered), configuration behaviour. A doc that contradicts the code is a finding.

- Code comments and docblocks are docs too: a docblock that contradicts the implementation (e.g. says OPTIONS is included while the code removes it), or a **duplicated stale docblock** left behind an edit, is a finding.
- When the change alters **when a setting is honoured**, the prose describing that setting is part of the change: a sentence that stays true of the library yet false of the configuration it sits in — an empty list still allows every caller, while the new gate makes the list mandatory — misleads the next operator even though no clause in it is factually wrong.
- An **amendment banner is not an amendment**: when a note or doc supersedes an earlier instruction, mark the retired instruction in the paragraph it governs — or remove it. A banner above a paragraph that still tells the reader to do the old thing is a finding; the reader follows the paragraph, not the banner.
- **A documented config key is checked against every emitter of it**: when the change shows or instructs a setting, find the code that writes that setting and verify the spelling per variant (one adapter per harness, mode or version). A doc that shows only one variant's key, or an instruction that names a key the variant does not use, leaves the setting untouched in the other variants — a finding even when the same file explains the distinction a paragraph earlier.
- **When the change alters a mechanism, re-read every sentence that describes it** — another paragraph of the same page, a sibling page, a table row — not only the lines the change touched. A stale claim left standing in the same document is the defect, and the diff hides it by construction: the edited paragraph is checked and its neighbour is not. Grep the document for the mechanism's name and read each hit.
- **A tool's discovery metadata is documentation too**: the description a harness reads to advertise the tool (a frontmatter or header block, an `mcp-meta` payload, a manifest entry). It sits above the edited code and outside the diff, so it is the part of the file a mechanism change leaves behind — re-read it against what the tool now does, and a stale default, flag list or capability claim in it is the finding.
- **A stated limit names the value it bounds, not the one it was derived from**: when the change documents a cap — a bucket ceiling, a page size, a timeout, a retry count — say which derived figure is limited and whether the underlying observations are recorded in full. "Anything slower still clamps" reads as clamping the measurement itself, so a reader who needs the raw value concludes it is unavailable and goes looking elsewhere; the sentence is true of the percentile and false of the data, which is the failure this check exists for.
- **A prohibition is verified in the code that enforces it.** When the change adds or leans on a `MUST` / `MUST NOT` in instruction text — an agent skill, a rule file, a spec — name the code path that enforces it and check that path exists. Instruction text forbidding something the script allows is a finding on the script: the prose reads as a guarantee, and the only thing standing between a caller and the forbidden action is a sentence it may never have loaded. A rule that genuinely has no code behind it is stated as such where it is written, so a reader can tell a guard from an appeal.
- **A new instruction is read against the ones beside it**: when the change adds a rule to a file that directs behaviour — an agent profile, a skill, a checklist, a runbook — check it against the section's preamble and the rules immediately around it. A rule that reverses what the paragraph above asserts (a state declared invalid beside a preamble describing it as normal), restates a limit the preamble already sets, or names a state the neighbouring rule says cannot occur is a finding, even though every sentence is true on its own. The reader follows the section as a whole, and the contradiction lands on whichever half it reads last.

2. **Documentation and runbooks issue only scoped, reversible commands** — when the change adds or edits documentation, a learning note, or a runbook containing shell commands:

- **Destructive commands need a scope and a way back** — `migrate:fresh`, `DROP`, `rm -rf`, or `--force` against state the reader may not be able to recreate must say what it destroys and when it is safe: a disposable database, a backup, or a schema-preserving alternative. A command that is safe in a throwaway container is not safe when the same page hands it to a developer against a shared volume.
- **Permission widening is a security change** — `chmod -R 777` and `a+rwx` on a host bind mount expose every file under it to every local user. Prefer restoring ownership to the configured UID/GID and keeping owner/group modes; check what the change exposes, not only that it unblocks the run.
- WARNING; BLOCKER when the command destroys data the reader cannot recreate or widens access on a shared host path.

3. **An obligation stated in one place is discharged where it is performed** — when the change adds or rewrites a document that assigns duties in one place and carries them out in another: a step-answer table, a requirements index, a checklist pointing at later sections, a policy summary above the procedure.

- For every row, clause or pointer that says a thing must happen at a named place — "name it at hand-over", "the report lists it", "see step 7" — open that place and confirm it does it. A summary promising a disclosure the detailed step never instructs is the commonest shape: each half reads correctly alone, and the reader who acts follows the detail.
- Check the inverse too: a rule stated only in the detail is invisible to a reader working from the summary, and the summary is usually all a surface-level read covers.
- Confirm the two agree on terms as well as substance: the summary says "always" while the detail says "when available", or each names a different field of the same record.
- Ask what a reader who follows only the summary produces against one who follows only the detail — the answer must be the same artifact.
- The documentation check above is a document against the code; this checks a document against itself, one level inward.
- WARNING; BLOCKER when the undischarged obligation is a safety, disclosure or gate step.

4. **A rule lifted out of a narrow document drops that audience's particulars** — when a rule moves from a stack-, product- or module-specific document into one that now serves every consumer:

- Re-read every clause for content only the old audience can act on: a named interface, attribute, CLI flag, type marker or framework term the new reader does not have. Either scope the clause to where it applies, or leave it in the narrow document behind a pointer. A clause the new reader cannot act on is read as noise at best and as a requirement at worst, and it produces findings against code that never had the concept.
- Treat a threshold, count or convention that encoded the old stack's tooling the same way: state the property it protects, then the stack's form of it.
- Check what the move left behind — the narrow document keeps a pointer to the new home, and the new home claims no route it no longer has.
- WARNING; BLOCKER when the surviving clause is guidance a reader would follow into a wrong placement or a false finding.

5. **A rule agrees with the rules beside it that share its subject** — when the change states where something belongs, or which of two mechanisms applies:

- Read the document that defines the vocabulary the rule borrows — component, layer, tool, consumer, store — and the rules immediately around it, then state the outcome each gives for the same subject. A rule that sends an artefact one way while the sentence above sends it another leaves the reader picking one at random, and the wrong pick is as likely as the right one.
- Where the two statements genuinely govern different cases, write the exception into the rule rather than leaving the reader to work out which applies.
- A rule that contradicts a purity, ownership or boundary statement in the document it lives in is a defect of the rule, not a licence to reinterpret the statement.
- WARNING; BLOCKER when the contradiction sits on the path a reader follows to place new code.
