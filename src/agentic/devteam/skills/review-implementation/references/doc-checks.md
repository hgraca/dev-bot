---
name: review-doc-checks
description: "Review checks: claims, procedures, runbook commands and obligations."
---

# Doc Checks

Read when the diff touches prose, a skill, an agent or a runbook.

Numbered 1..11 within this file. Report a finding with the check's
own text, not its number, because numbers differ between slices.

1. **Documentation must match implementation** — verify docs against the code: failure semantics (what retries vs fails immediately), external endpoint formats (official, not remembered), configuration behaviour. A doc that contradicts the code is a finding.

- Code comments and docblocks are docs too: a docblock that contradicts the implementation (e.g. says OPTIONS is included while the code removes it), or a **duplicated stale docblock** left behind an edit, is a finding.
- When the change alters **when a setting is honoured**, the prose describing that setting is part of the change: a sentence that stays true of the library yet false of the configuration it sits in — an empty list still allows every caller, while the new gate makes the list mandatory — misleads the next operator even though no clause in it is factually wrong.
- An **amendment banner is not an amendment**: when a note or doc supersedes an earlier instruction, mark the retired instruction in the paragraph it governs — or remove it. A banner above a paragraph that still tells the reader to do the old thing is a finding; the reader follows the paragraph, not the banner.
- **A documented config key is checked against every emitter of it**: when the change shows or instructs a setting, find the code that writes that setting and verify the spelling per variant (one adapter per harness, mode or version). A doc that shows only one variant's key, or an instruction that names a key the variant does not use, leaves the setting untouched in the other variants — a finding even when the same file explains the distinction a paragraph earlier.
- **When the change alters a mechanism, re-read every sentence that describes it** — another paragraph of the same page, a sibling page, a table row — not only the lines the change touched. A stale claim left standing in the same document is the defect, and the diff hides it by construction: the edited paragraph is checked and its neighbour is not. Grep the document for the mechanism's name and read each hit.
- **A tool's discovery metadata is documentation too**: the description a harness reads to advertise the tool (a frontmatter or header block, an `mcp-meta` payload, a manifest entry). It sits above the edited code and outside the diff, so it is the part of the file a mechanism change leaves behind — re-read it against what the tool now does, and a stale default, flag list or capability claim in it is the finding.
- **A control's own description is documentation too**: the label or help text shown beside a variable, option or flag (a dashboard variable description, a CLI flag's help). When the change widens or narrows what the control affects, or adds a second consumer, update the description the reader sets it by — one still naming the original scope contradicts the new behaviour where the user meets it.
- **A stated limit names the value it bounds, not the one it was derived from**: when the change documents a cap — a bucket ceiling, a page size, a timeout, a retry count — say which derived figure is limited and whether the underlying observations are recorded in full. "Anything slower still clamps" reads as clamping the measurement itself, so a reader who needs the raw value concludes it is unavailable and goes looking elsewhere; the sentence is true of the percentile and false of the data, which is the failure this check exists for.
- **A prohibition is verified in the code that enforces it.** When the change adds or leans on a `MUST` / `MUST NOT` in instruction text — an agent skill, a rule file, a spec — name the code path that enforces it and check that path exists. Instruction text forbidding something the script allows is a finding on the script: the prose reads as a guarantee, and the only thing standing between a caller and the forbidden action is a sentence it may never have loaded. A rule that genuinely has no code behind it is stated as such where it is written, so a reader can tell a guard from an appeal.
- **A new instruction is read against the ones beside it**: when the change adds a rule to a file that directs behaviour — an agent profile, a skill, a checklist, a runbook — check it against the section's preamble and the rules immediately around it. A rule that reverses what the paragraph above asserts (a state declared invalid beside a preamble describing it as normal), restates a limit the preamble already sets, or names a state the neighbouring rule says cannot occur is a finding, even though every sentence is true on its own. The reader follows the section as a whole, and the contradiction lands on whichever half it reads last.
- **A relative attribute list is re-resolved against the emitter**: when a change adds or removes an attribute in one row of a documented metric, field or option table, read every row that refers to that row by relative wording — "as above", "same as", "plus …" — and verify each emitter actually emits the inherited set. A row whose "as above" silently inherits an attribute its emitter never sets is a finding.
- **A claimed label or grouping is checked at every emitter it names**: when docs say a new label, dimension or identity lets a family of metrics be grouped or filtered, open the writer of every metric the sentence names — including lifecycle, recorder and export paths, not only the primary collector — and confirm the attribute is set there. A metric named in the claim whose writer never sets the label is a finding, or the claim is narrowed to the metrics that carry it.
- **A claim of absence is verified against the tree, not accepted**: when prose asserts that something has no equivalent, does not exist, or is not covered — a retired mechanism, a missing feature, a gap in the suite — search for the counter-example before approving. The concept often exists under another name (a probe for a container healthcheck, a restart policy, a claim for a volume), and a note that says "no analogue" where an analogue exists misleads the next reader more than silence would. Say what is not _tested_ or not _migrated_ — a claim the tree can prove — rather than what does not exist, which it usually disproves.
- **An accepted-input change is checked against every documented invocation** — when a tool, command or option grows or narrows the inputs it accepts (a new flag, a positional type, a name form), every signature, usage line and example that spells the old shape is updated in the same change — the guide's prose and code blocks, the tool's `--help`, and its discovery metadata. A caller following a stale signature uses a form the change just stopped accepting, or misses the new one; a remaining old-shape invocation is a finding.
- **A claim about how a number is computed is verified against the query or emitter, not the display's own prose**: when documentation says what a panel, metric or report counts, read the steps that produce it — what is de-duplicated and at which key, what is summed over and from which grain, which column a filter compares, and whether a bucket is per item or whole-service. A summary written from the display label inherits whatever the label elides: a de-duplication taken on a finer identity than the charted series (one value per exporter before summing types and priorities), a filter reading a stored column rather than the resource attribute, or a state that carries both per-item and whole-service buckets. State the grain and the order the numbers pass through where a reader would otherwise take the displayed series for the raw one.
- **A cadence is stated in the unit the reader observes, not an internal wrapper**: when prose says how often a mechanism acts or reports — "once per process", "once per connection", "one per worker" — name the unit the consumer sees (per export, per request, per message) and say what still covers the case where two instances run in that unit. An internal lifecycle unit reads as a one-off for that unit's lifetime, and it drops the caveat that keeps a downstream safeguard necessary.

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

6. **A default a document declares has its exceptions in the mechanism, not only in the prose** — when the change makes an action unconditional (it runs by default, on every caller) and names or keeps an exception to it:

- Take each exception the text offers — "unless the human said so", "unless the caller takes it over", "skipped by X" — and find the step, parameter or state that produces it. An exception no step captures is unreachable: the reader has nowhere to say it and a caller nothing to pass, so the rule is absolute in practice while reading as conditional.
- When two documents divide the same action — one owns it, the other declares it takes the action over — confirm the owner can actually hand it over, and that the action still happens exactly once. A division of labour written only in prose runs twice or not at all.
- Check the reverse of a named exception too: an action made unconditional for every caller leaves no room for a driver whose own steps require it to happen later.
- WARNING; BLOCKER when the unreachable exception is the only way to avoid an action the reader cannot undo — a posted review, a published push.

7. **A value has the same required shape at every site that mandates it** — when the change defines the form of a value an agent or caller must emit — a status marker, a token, a filename, a header, a commit subject — read every rule that constrains that value and confirm they agree on its shape:

- A site that requires the value **alone on its line** while another requires a suffix **on the same line** cannot both be met, and the emitter follows whichever rule it read last. Where a suffix is genuinely needed, say so once in the rule that defines the format and make the other sites repeat it, rather than leaving them to imply the stricter shape.
- Check the parser against the prose: what it **accepts** (a match anywhere in the input) and what it treats as **authoritative** (a match anchored to a position) are two different contracts, and prose that merges them produces a third the emitter cannot satisfy.
- When the change itself introduces the suffix, the sentence it adds is the one to fix; a neighbouring rule that predates it is corrected in the same pass, because the reader meets both.
- WARNING; BLOCKER when the contradiction leaves the value unemittable — every shape the rules permit is rejected by something that reads it.

8. **A remedy that re-dispatches work first establishes the work is not in flight** — when the change routes a report to an action — re-delegate, retry, restart, resume, re-request — take each case the routing names and ask what the reporter could still be doing:

- A status that means "cannot continue" is also what a reporter says when its own downstream work is still running, so a remedy that re-dispatches the remainder launches a second copy of a task in flight. The routing names that state and its own action — read what the running work returned, wait for it, escalate when its result cannot reach you — separately from the stop it shares a label with.
- Treat a retry the same way: retrying a step another actor is currently running is a duplicate, not a recovery.
- Read the summary the report carries, not only its label: when the routing already branches on that summary, the in-flight case belongs in the branch, and a rule that keys on the label alone loses it.
- WARNING; BLOCKER when the duplicate action writes state the first copy also writes.

9. **A selection rule's evidence proves its criterion, and its default set carries the exclusion** — when the change defines which items a procedure selects, excludes, skips or acts on by default:

- For every signal the rule accepts as proof of a behaviour, verify the signal establishes that behaviour: a resource, flag or annotation that can also exist in a non-triggering mode — a controller set to manual runs rather than automatic, a source declared without being applied, a record registered without being enabled — does not prove it. Name the field or event that makes the behaviour certain; a rule that decides on a mode it never bounded selects the wrong set.
- Re-read every quantifier the document still applies to the same set — every, all, default, non-archived — and confirm it yields the set the new rule defines. A default selection that still sweeps in what the rule excludes contradicts it where the reader acts.
- WARNING; BLOCKER when the rule decides what a destructive, spend-bearing or one-way action touches.

10. **An instruction that asks the user a question stops the run until it is answered** — when the change adds or rewrites instruction text that tells an agent to ask the user something — a command, a skill, an agent profile:

- The prose says what control does between the question and the reply — "reply … and stop, waiting for the reply" — not only what to ask. A bare "ask for X" reads as a step the agent passes through, so the remaining steps run with the answer still missing. Check every ask path, a re-ask branch included.
- Check the unexpected reply as well: a stray or non-answering reply resolves to a named outcome (re-ask, stop) rather than falling through the same gap.
- WARNING; BLOCKER when the steps after the question act on state the answer supplies or are irreversible.

11. **A prose line does not begin with a Markdown sigil it means as text** — when a change edits Markdown prose, a document, a README or a reference slice:

- Read the rendered form: a wrapped line that starts with `>`, `#`, `-`, `*`, `+`, a number with `.`, or a `|` becomes a blockquote, heading, list or table instead of continuing the sentence. An inequality such as `>1 month` or `<1 s` pushed to column one by a rewrap is the common accident.
- Keep such text on the previous line, reword it so the sigil is not first, or escape the character; re-read the whole edited block after reflowing, because the wrap the change introduced is what moved it.
- WARNING; BLOCKER when the rendered page changes the meaning of an instruction or hides it.
