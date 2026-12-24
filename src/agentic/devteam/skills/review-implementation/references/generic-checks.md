---
name: review-generic-checks
description: "Review checks: guards, ordering, quantifiers and refusal paths."
---

# Generic Checks

Always read: these hold for any diff.

Numbered 1..52 within this file. Report a finding with the check's
own text, not its number, because numbers differ between slices.

1. **A lookup that returns the first match is verified against a document holding several** — when the change adds a helper that locates a section, entry, row or span in a text or markup file, and a guard or check is then built on it:

- Ask how many matches the input can hold, and verify the helper's answer for each. Returning the **first** match reads as correct on a file with one occurrence and silently narrows every rule built on it: the guard validates the first section, leaves the rest unexamined, and reports green. A category that appears three times is two-thirds unguarded.
- Prove the helper discriminates before trusting the guard — one match, no match, several matches — and check that **every** match is reported, not only the first. A guard that passes all three is doing its job; one that answers the same regardless of input is not reading the input at all.
- Apply the same question to the parse boundary: a stop condition that never fires reads the remainder of the file, so a ten-line section reports seventy and clears any minimum-count threshold. Verify the extractor's count on a known section before relying on a guard that counts.
- WARNING; BLOCKER when the guard is the only evidence that the artifact is covered.

2. **A later blanket filter does not defeat an earlier always/never guarantee** — when the change states that one class of item is always (or never) handled, and a later step skips or stages items through a general filter:

- Verify the general filter cannot silently drop the guaranteed item. An "always published" rule followed by a blanket "skip anything ignored" check is two policies in one flow; the exception must be explicit, and a guaranteed item the filter rejects must be reported as an error, not skipped.
- Ask what a conservative filter — an ignore rule, an allowlist, a `check-ignore` probe — does to the guaranteed class, and test that case. A guarantee that holds only while the filter stays permissive is not a guarantee.
- WARNING; BLOCKER when the dropped item is the feature's headline behaviour or leaves user data unhandled.

3. **A guard's scope equals the operation's scope** — when a step proves a property before acting on a range, a set or a collection (a rewrite range, a batch, an inventory), and the action then touches every element of it:

- Compare the proof's subject against the action's subject **element by element**. Proving the named target safe while the action replays the whole range leaves every other element unproven — and the named target is the one a reviewer checks.
- Re-prove against the state the action reads, immediately before the action runs. Elements added between proof and action — commits, entries, files — sit outside the proof, and a proof taken before a fetch describes the ref as it was, not as it is.
- Require the proof to fail closed. A proof whose own failure reads as "nothing found" — a filter's non-zero status taken as no-match, an enumeration that errored — reports a clean result it never computed.
- When the action covers only a filtered subset, the guard reads the same discriminator. A validator that counts every object of the kind as proven, although the action only touches the selected ones, reports the excluded objects as satisfying the guarantee: a set holding only such an object passes while nothing was applied. Require the guard to select its subjects with the action's own predicate and to reject — or explicitly exempt — a case whose only candidates are excluded.
- WARNING; BLOCKER when the action rewrites history, deletes, or is otherwise not recoverable from its own result.

4. **An irreversible effect follows every refusal that can precede it** — when the change performs an effect it cannot undo (a push, a publish, a deploy, a delete, a send) and also refuses the call for one or more reasons:

- Verify the refusal paths return **before** the effect, not after it. A helper that pushes first and then finds the branch belongs to another purpose has already changed the remote it then refuses to touch, and every later refusal shares that ordering.
- Enumerate the refusals and the effect as one sequence, in the order the code runs them. "The check exists" is not the property; "no refusal can observe an effect it did not prevent" is.
- Require the guard to pin the ordering, not just the outcome: assert the effect is absent on at least one refusal path, because a test that only reads the error message passes either way.
- Follow the refusal to the entry point the caller actually uses. A guard inside the inner step is not the property when the wrapper that invokes it first installs a secret, generates credentials or creates a directory: name the public entry point, list what it does on the way to the guarded step, and require the refusal to run before the first of them — a refused call must leave no side effect behind it.
- WARNING; BLOCKER when the effect publishes, deletes or rewrites something the caller cannot recover.

5. **A guard reads the value that takes effect, and every component of the identity** — when the change compares two things as equivalent before acting on one of them (a repository and a remote, an environment and a target, a directory and its link):

- Read the value the operation will actually use. A push writes to a remote's **push** URL, not its fetch URL, and a symlinked path acts on its target: a guard that inspects the convenient one of the pair approves the wrong destination.
- Compare every component that distinguishes the two. Owner and name are not an identity when the host may differ, and a path is not a target until it is resolved — an equality that drops a component admits a lookalike.
- Refuse configurations the comparison cannot represent as one value (several push destinations, several roots) instead of silently validating one of them.
- Ask the tool to resolve the target, and refuse when it will not. A spelled value is not the one the tool uses: a push applies `pushInsteadOf`/`insteadOf` to a URL argument and `pushurl` to a named remote, those rules differ by argument kind and do not chain, and the query that reports a resolved URL answers only part of them — so establish the destination by resolution, and refuse a target whose effective value cannot be read back rather than validating the spelling.
- WARNING; BLOCKER when the approved destination receives an irreversible write.

6. **A hazard documented once is applied everywhere it occurs** — when a change documents a non-obvious trap and how it is avoided in one place (a helper's comment, a wrapper, a lint exemption):

- Search the change for the same pattern and verify each occurrence carries the avoidance. A second copy of the hazard is a finding even when the file explains the trap a few lines above — the comment is evidence that the property is known, never that it holds.
- The same applies to a convention the change introduces ("quote paths before they enter a `bash -c` string", "never `writer | grep -q` under `pipefail`"): the review checks the whole file, not the site where the convention is described.
- WARNING; BLOCKER when the sibling occurrence silently yields a wrong answer — a probe that reports everything missing, a guard that approves the wrong target.

7. **A quantifier in the contract is honoured by every case it names** — when the change documents "every", "each", "all" or "always" about what it reports, returns, validates or preserves:

- Enumerate the cases the quantifier covers and verify the code enumerates them. A field documented as "every ignored check" but populated only from the failing subset is a finding even though each line is correct — the contract is the union, not the interesting half.
- Do not resolve the mismatch by narrowing the wording and leaving the code: the contract may be what a caller depends on, and the review names which side is wrong rather than picking the cheaper repair.
- Require a test per case class (passing, failing, absent), not one representative: a quantifier proven on the failing case is the one that was certainly implemented.
- A probe or validator claiming a set of cases (every response type, every required directive, every supported form) must actually check each case and fail when one is missing: one representative read, or validating a single directive of a multi-part contract, does not satisfy the quantifier even when every line it ran is correct.
- A case that could not be read — a request failed, a response was empty — is reported unknown or incomplete; dropping it leaves the whole check green on the cases that answered.
- When the quantifier covers a deployed artifact (a policy, a bundle, a served tree), enumerate its cases from what the deployment actually ships — every source directory, server-rendered template, public or static asset path and generated file — not only from the directory the code lives in. A case the deployment serves but the scan never reads is an omitted case.
- WARNING; BLOCKER when a caller's decision depends on an omitted case.

8. **A tolerance is scoped to the case that needs it** — when the change adds an exception, comparison tolerance or ignore rule to a shared helper (a field dropped before comparing, a value normalised away, a key exempted from a check):

- Name the writer that creates the tolerated value and the condition under which it appears, then verify the tolerance fires only there. A tolerance keyed on "the value looks familiar" rather than "this writer produced it" accepts that value from every caller and every shape the helper serves.
- Enumerate the helper's callers and the shapes it accepts, and ask of each whether the tolerated value can legitimately appear there. A tolerance wider than its producer compares a divergent record equal, so the helper reports it current — silently, and for good.
- Prefer the narrowest predicate that still covers the producer: the format, record type or option that writes the value. Widen it only with a stated reason, in the code and in the test.
- WARNING; BLOCKER when the widened tolerance masks the divergence the helper exists to detect.

9. **One input parsed twice is parsed identically** — when a change makes two components derive their values from the same input (a display name split into profile fields, a header re-parsed downstream, a value re-split by a shell step), or adds a parser beside one the repository already has for the same commit subjects, log lines, config or manifest syntax:

- Compare the two parsers by rule, not by happy-path output: the whitespace class each splits on, empty and repeated separators, casing, and what each does past the first line. A `\s+` split and a `${value%% *}` disagree on a tab; a `read` consumes a single line and silently drops the rest.
- Where one of the two already existed, it is the authority: read its pattern, its case rules and every optional token it allows, and require the new matcher to accept each form it accepts. The usual miss is an optional token in the middle — a ticket key, a prefix, an annotation — which moves where the delimiter sits; anchored on the old position, the new matcher files that form under its default, and the special case is lost silently because the fallback value is valid.
- Pin the two together with a test on the input shapes the outermost one can carry — a newline, a repeated separator, a leading space — not the value the generator emits. When one parser already existed, take one case per form it accepts rather than the shapes the new pattern was written against.
- WARNING; BLOCKER when the divergence changes a persisted or user-visible value.

10. **A rule extracted into one place leaves no inline copy behind** — when the change introduces a shared helper to replace logic that was inlined, the new helper is evidence of intent, not of completion:

- Enumerate by the **expression the helper replaced**, not by the files the diff touched: search the tree for the predicate, comparison or arithmetic the helper now owns. The copy left behind is exactly the one the author did not have open, so a diff-shaped reading never finds it.
- Check the copies that survive agree with the helper. Two sites holding the same rule with different bounds, a different default, or a different treatment of a malformed input are a defect the extraction was meant to end — and the new helper's own tests will not see them.
- Pin it where it can regress: when the rule has a single owner, a test asserting the other sites ask it is what stops the next inline copy appearing.
- WARNING; BLOCKER when the surviving copy disagrees with the helper, or when the helper is what a security or correctness decision depends on.

11. **A gate on "where this goes" validates the resolved destination, not the name it was handed** — when code refuses an operation based on its target (a remote, a branch, a host, an endpoint, a bucket):

- Enumerate the layers that can rewrite the target between the name and the operation: an override of the same setting under another key, a rewrite rule on the value, a mirror or fan-out to several destinations, an alias, an environment-scoped default. Validate what the operation actually reaches; a check that passes on the name proves nothing when the name resolves elsewhere.
- Treat an unresolvable target as a refusal, never as a default: no answer, more than one destination, or a destination outside the expected class is "undetermined", and an undetermined target is not a safe one. Falling back to a cached or local copy of the fact turns the gate into a formality.
- Ask whether the fact being read is a **snapshot** of something the source can be asked directly — a locally cached default branch, HEAD, tag, or version. A cache is written once and not refreshed by ordinary traffic, so a rename upstream leaves it answering the old value forever; require the live read, and require the code to fail closed when the live read is unavailable.
- A guard applied to one candidate of a resolution leaves the others unguarded: when a target can be named under more than one root or construction (two prefix roots, an allowed directory joined with a path that can traverse out of it), resolve every candidate and validate the value the operation actually uses — never only the branch the author remembered.
- WARNING; BLOCKER when the operation is destructive or irreversible and the gate can be satisfied by a target it never touches.

12. **Widening which inputs a step runs over is a behaviour change, not a selection change** — when the change makes a step run for a different, larger or broader set (one project instead of many, every target instead of the selected one, all tenants, an unset filter):

- Ask what the step **writes**, not only whether it runs. Read the script or handler it invokes for its side effects on the received argument: priming an index, recording a verification, writing a state file. A loop that now visits more callers multiplies every write it performs, including into the ones that had opted out.
- Separate the shared from the scoped resource before widening: a machine-level artifact (a container, a volume, a daemon) can be selected by the broadest set, while anything that lands in a caller's own tree has to keep the caller's own set. One change that moves both is the finding.
- Check that every input still gets what it needs from someone: if the narrowed set skips preparation a widened set used to guarantee, name the other path that now provides it — a later run, a probe, a reconciliation loop — or the gap is real.
- Require a test for each direction: an entity only the widened set includes, and one the scoping still excludes on purpose.
- WARNING; BLOCKER when the step writes into a caller that excluded itself, or when the widened selection starts a service nothing prepares.

13. **A narrowed contract is checked against every caller it already had** — when the change restricts what may pass (an allowlist, a permission, a route table, a matcher, a policy):

- Enumerate every caller the system already serves before calling it done: other routes, background jobs, scripts, and **the test suites**, which are callers too. An end-to-end probe that exercises the narrowed path is exactly the caller a hand-written table forgets.
- Distinguish the operations the table admits from the operations the flow performs. A batch endpoint and a per-item endpoint are different contracts, and admitting one does not admit the other; the same holds for read versus write on a single resource.
- Keep the narrowing where it belongs: refuse what the flow demonstrably does not use, but never widen the whole table to whatever makes the failing case pass. The property is "every existing caller still passes, and nothing else does".

14. **A guard that can fail open is not a guard** — when the change adds a check, a gate or a predicate loaded from a file, a module or a shared library:

- Verify success is tested, not mere presence. `[[ -f "$lib" ]] && source "$lib"` leaves the predicate undefined when the library is unparseable, and the caller then reads "no findings" where it should read "cannot run" — the same for an import that returns empty, a config that parses to nothing, or a helper that throws and is swallowed.
- Require the failure to be fatal and distinguishable: a non-zero exit naming the missing piece, never an empty result. Check the caller's error mapping too — a code path that treats "could not load" as "nothing matched" is the fail-open.
- **A read that decides whether to mutate treats unreadable as unknown and aborts before the mutation.** When a script reads existing state to decide whether a value changed — a Secret, a role, a config field — and a failed read is folded into an empty value, the change proceeds on a fact nobody established: it rotates a credential without updating its store, or overwrites a record it could not see. Require the read error to be distinct from absence, to fail closed before the first write or rotation, and to be tested with a failed read.
- Require a case per failure shape: absent, unparseable, and present-but-wrong. A guard whose failing cases are untested is a claim.
- WARNING; BLOCKER when the guard protects a gate whose wrong answer is reported as success.

15. **A value copied out of an untyped container is validated, not cast** — when the change moves values from a loosely typed container (a decoded payload, a mapper's array return, an `array<string, mixed>`) into typed properties or parameters:

- Treat a cast as a guess rather than a conversion. It compiles on `mixed` and silently coerces whatever the producer actually put there: a collection object becomes an array of its internal state, `null` becomes `""` or `0`, an object with a string representation becomes the leading digits of that string.
- Establish each value's real runtime type at the producer instead — declare the container's shape (an array-shape annotation, a typed DTO) and let the types flow. Where a field genuinely cannot be narrowed, accept the types the producer really emits and validate at the boundary, failing loudly on anything else rather than picking one and casting the rest away.
- Require a test that compares the **serialised output** with the producer's own output, not the intermediate values: object-versus-array and null-versus-empty differences are invisible to an equality check on the values but change the payload every consumer parses.
- WARNING; BLOCKER when the value crosses a service or storage boundary, where the coercion is silent and permanent.

16. **One rule with several implementations is compared against them all** — when the change implements, copies or restates a normalisation, predicate, matcher or threshold that another path also implements (a text flattener, a claim detector, a parser, a limit):

- Find every implementation and run one input through all of them. Each looks correct alone; the defect is the pair disagreeing on an input both accept — one path treats it as a match and the other does not, and the components that disagree are usually on either side of a language or process boundary.
- Prefer collapsing to one implementation. Where the boundary prevents it (a script beside a module, a host adapter beside a library), require a test that asserts the two agree on an input exercising the rule's edge, and treat an edit to either copy as an edit to both.
- When the new predicate answers an eligibility question a path already answers — may this host, name or tenant be used — read the existing rule's whole set of exclusions (a reserved-name set, a suffix or prefix ban, a normalisation) and require that rule, not just its shape test. A syntax check beside a rule that also refuses reserved names and suffixes disagrees on exactly the inputs the rule exists to refuse.
- Name the input shape that splits them before accepting the pair as correct. A disagreement reachable only from a contrived value is a comment; one reachable from ordinary data is the finding.
- Include the degraded implementation — the copy used when a module, helper or registry is missing — in the comparison. It usually simplifies the rule and silently drops a case the canonical one applies (a disambiguation, a path digest, an override lookup), so every instance two implementations are meant to distinguish collapses onto one.
- Count the paths that **build** the record, not only the ones that run the rule. Creation, adoption of an existing row, an upsert, a restore, an import and a seeder each construct the same entity, and a policy applied to one leaves the others writing their own defaults — so one input produces two different rows depending on which path took it. Run the same input through every path and compare the resulting values.
- WARNING; BLOCKER when the two paths make opposite decisions about the same user-visible outcome.

17. **A pattern over names is tested against the sibling it must not match and every spelling it must** — when a change builds a regular expression or prefix match over identifiers (tool names, keys, verbs, file stems):

- Test the near miss as well as the hit. A word boundary matches before a hyphen or an underscore, so a short name matches a longer sibling and the rule silently widens.
- Enumerate every form the system documents for the same name — a palette prefix, a transport spelling, an alias — and accept each explicitly, rather than only the form the author was using.
- Require a case for the sibling that must not match and for each documented spelling that must.
- WARNING; BLOCKER when the widened match lets a check pass on something it never verified.

18. **A branch added ahead of an existing dispatch chain is scoped to the inputs it means** — when the change inserts an early return or branch into a choke point that runs before other handlers, resolvers, middleware or exit paths (an exception renderer, a request router, a message dispatcher):

- Enumerate what else reaches that choke point, and name the inputs the new behaviour is meant to cover. A match on the exception or payload type alone widens it to every caller of every sibling handler, whose own contract then disappears silently.
- Scope the branch to the narrowest discriminator available — the route, the command, the message type — and leave the sibling handlers reachable for everything else.
- Require a case that drives the same input through a sibling path and asserts the new behaviour does not apply there.
- WARNING; BLOCKER when a sibling's documented response or exit code would change for callers outside the change's intent.

19. **Independent verdicts do not share an exception boundary** — when one input produces several independent results (one row per rule, one check per facet):

- A shared try/catch couples them: a fault only one result needs — an ambiguous source, an unreadable section — also discards the results that could still be produced.
- Check each result has its own boundary, and that a fault removes only its own result rather than the whole group.
- Check the inverse too: a fault that genuinely invalidates the whole input must skip the group, not half of it.
- WARNING; BLOCKER when a silent discard leaves the report looking complete while a verdict is missing.

20. **A verification the change adds can fail in the case it claims to catch** — when the change adds a check that must prove a property (a squash dropped nothing, a copy is byte-identical, a deploy matched the tree):

- Read the snippet's control flow before its prose: `a && b` stops at the first false, so a two-case check written that way never reaches its fallback, and an `if` with no reachable `else` is the same defect. Branch on the condition explicitly.
- Compare the identity against its blind spots, and state them where the check lives: a tree hash is exact only while the base is unmoved, a patch-id ignores whitespace and line numbers, a hash of a diff moves with the file it is diffed against. A sentence promising more than the comparison can prove is the finding.
- Require a case that makes the check fail for the reason it exists — a dropped hunk, one changed byte, a missing row — and a case for each precondition the text asserts.
- WARNING; BLOCKER when an irreversible step (a force-push, a publish, a reset) is authorised by that check's verdict.

21. **A safety precondition is satisfied by evidence, never by the absence of an answer** — when a change gates a destructive or irreversible step on a query whose result decides whether to proceed (is it in use, is it mounted, does anything still reference it):

- Separate "could not ask" from "nothing there". A query whose stderr is discarded and whose exit status is ignored returns an empty answer on failure, and the caller reads that empty answer as permission — the failure and the all-clear are then the same value.
- Model three states explicitly — present, absent, unanswerable — and let only "absent" authorize the step; "unanswerable" keeps the resource and reports it.
- Require a case per state, including the failed query, and assert the destructive step did not run.
- WARNING; BLOCKER when the step deletes or overwrites state that cannot be recreated.

22. **An actionable verdict is a proof obligation — every input it depends on must be proven read** — when the change adds or alters something that tells a caller to **act** on state it did not write (publish this, delete this, retry this, request this):

- Enumerate every input the verdict depends on — a ref, an index, a filesystem path, a remote listing, a cached pointer — and require three answers from each, not two: **present**, **absent**, **unreadable**. Only a complete set of proven answers may produce the actionable result; anything unreadable is "unknown", which the caller must treat as do-not-act and report.
- **A cached pointer is not authority.** A symbolic ref, a previously fetched ref or a stored default survives the change it describes. Refresh from the authority and verify the target it names resolves, or the verdict is computed against a branch that no longer exists.
- **A failed read is not an absence, and an absence is not a removal.** Require the probe that separates the three — a tree listing rather than a `--verify` exit code, a stat that does not follow a symlink, a parser that reports malformed rows instead of coercing them — and a negative-path fixture per case class: missing binary, missing object, truncated page, stale ref, unresolved conflict, link in place of a file.
- **A bounds cap is a completion claim.** A page or sample limit that comes back full means the read is incomplete, so it yields unknown rather than the actionable answer.
- **A record that parses is not yet validated.** When the verdict rests on records whose _absence_ reads as "nothing to protect" (a job record, a lock owner, a registry entry, a parked question), check the record's full required shape and its typed optional fields before trusting it: a syntactically valid but truncated or damaged record is unreadable, not an empty one. Compare the whole recorded identity when reclaiming or claiming one, so a record a live contender replaced in between is not taken for the dead one — and require a case per damaged shape (missing field, empty field, wrong-typed optional field) asserting the pass does not act.
- WARNING; BLOCKER when the actionable result can republish, resurrect or delete state another store already holds.

23. **A guard that throws is proven against every caller, not the one the author edited** — when the change adds a runtime precondition that raises (an invariant check, a `LogicException` on a state, level or flag the callee requires):

- Enumerate **every** production path that reaches the guarded call — handled synchronously and from a queue/consumer, CLI, listener, scheduler, another handler — and show the invariant holds on each. Cite the mechanism that supplies it (the framework/package configuration, the boot sequence, an enclosing middleware) or a trace of the real path; the edited call site alone is not the set.
- A test that passes because the **harness** supplies the precondition — a wrapper transaction, a pre-bound request context, an initialized singleton — evidences nothing about production. Say which mechanism the test relies on, and require the evidence to name the mechanism production uses instead.
- Require that evidence in the change's own description. A reviewer without it will raise the guard as a total failure; one who accepts it on belief ships exactly that.
- WARNING; BLOCKER when every execution of the affected job, request or command passes through the guard, because the failure mode is total rather than partial.

24. **A rule applied by two readers is fed by one normaliser, and every field it filters on is set** — when the change makes a decision that more than one caller reaches (a validator and a runtime guard, a CLI and a hook, a check and a repair). The declared-interface check (`io-checks.md`) is this property for a declaration and the parser that reads it; this is the same property for a decision rule with two callers:

- Verify both callers consume the **same normalised output**, not each its own source: one reading the message and the other reading a host's running-work list will disagree about the same item, and whichever is narrower then rejects a legitimate case or stays silent on an illegitimate one. A shared predicate is only shared when its inputs are.
- Verify the normaliser handles **every shape that reaches it — including its own output**. A pipeline may feed an already-normalised value back in, so a field read only from the nested host shape (`state.status`, `input.background`) defaults on the flattened one: the error case reads as success and the async case as blocking, while the predicate looks correct.
- Verify each field the decision filters on is **populated by every producer**. A status or error flag that one adapter never sets makes the filter vacuous — `(.status // "ok") != "error"` passes everything — and the guard is decorative. Read the producer of each field, not only its consumer.
- WARNING; BLOCKER when the miss lets a claim, check or recovery pass that the other reader rejects: the two readers disagreeing on one item is the defect itself.

25. **A name-keyed dispatch enumerates every producer's spelling** — when the change branches on a name it did not author — a tool name, a command, a capability, an event, a field — and more than one component emits that name (per-platform adapters, harness versions, an alias retained for compatibility):

- Verify the predicate against what each producer actually emits: casing differs, a platform carries its own name for the same operation, and a legacy alias reaches the branch unmodified unless a single site normalises them. A branch matching one spelling silently falls through for the others.
- Normalise at the site that assembles the value, not at each comparison; two normalisation sites are two chances to disagree.
- Check the negation too. A name that must **not** match — a blocking call beside an asynchronous one, a dry run beside a real one — is a second spelling to pin, and the shared prefix is what makes a loose match pass.
- WARNING; BLOCKER when a real call takes the wrong branch: the async path is judged blocking, or a live operation is refused as unstarted.

26. **A removed response field leaves every quantity it carried still derivable, with its unit** — when the change deletes, renames or narrows fields a response or event already emitted:

- Walk each removed field and name the surviving field that now carries its value. A total and its per-item split are not the same quantity: a group whose lines are not one-to-one, or lines the payload omits, leaves no item that can state the old figure. That value is lost, not moved.
- Check the **unit** too. An amount that loses its currency, timezone or scale is no longer interpretable even when the number survives. Require the unit on the value, or one report-level field that provably covers every amount it sits beside — and verify nothing a consumer reads is left outside its scope.
- Verify the removal against what a **second consumer** reads, not only the code the change touches: another repository, a different client, or a stored payload can depend on a field no test in this repository asserts. Name the evidence, and state it as unverified when it is.
- WARNING; BLOCKER when a surviving field states a quantity in the wrong unit, or under a different value than the removed one carried.

27. **Atomic commit structure** — one logical change per commit; migration-only commits; related cleanup grouped with its change; unrelated changes not bundled.

28. **A constraint on a shared input is enforced at every boundary that reads it, in the same terms** — when several components consume one value (a shell script, a makefile, a runtime service) and the change adds a validation, a parser or a derivation:

- Enumerate every consumer and require the same accepted grammar at each: a scheme check in one language and a URL parse in another disagree on a missing host, a query string, a dot segment or an empty value, so the value one validator accepts can still be rejected — or mishandled — later.
- Prefer one shared rule; where the languages prevent it, pin the agreement with a test per consumer over the same edge inputs (empty, no scheme, extra path segment).
- Check the order as well as the rule: a consumer that validates after it mutates is not equivalent to one that refuses first.
- WARNING; BLOCKER when the divergence lets a malformed value reach an irreversible step.

29. **An asynchronous bootstrap gates the work it prepares, and a navigation it starts ends it** — when the change initialises a third-party runtime, client or plugin from a value it obtains asynchronously (a session, a token, a tenant, a flag), and that runtime has an entry point of its own (an `init`, a constructor that begins work, an auto-start when the file is parsed):

- Verify what holds the entry point until the awaited value lands: a manual-init flag set before the runtime loads, an import performed after the await, or a start the caller performs itself. Source order is not runtime order — an inline script has finished its synchronous part before the await resolves, so anything that starts itself on parse has already begun, whatever the comment above the tag claims.
- Verify every path that starts a navigation also ends the bootstrap. A `location` assignment does not stop the statements after it, so the redirect path must return, throw, or otherwise leave the start unreachable; a flow that starts the runtime behind a pending redirect acts on the state the redirect is replacing.
- Verify what the caller registers or configures runs before the entry point rather than after it: handlers registered on an already-started runtime are the difference between a page that works on its second load and one that does not.
- A test asserting the two scripts' source order, or that a seeding call precedes a load in the file, proves neither property. State the mechanism that holds the start, and the one that ends the bootstrap on each redirect path.
- WARNING; BLOCKER when the runtime acts on state the awaited work replaces: an editor, a client or a listener operating on a token, a tenant or a session that is still in flight.

30. **A value assembled from parts is validated against the last consumer's limit, after assembly** — when the change builds an identifier, path or name out of several parts (a prefix plus a tenant plus a user-chosen label, a directory joined from a scope and a slug, a hostname made of a label plus a domain), and each part carries its own bound:

- Compute the worst-case length of the **whole** value against the limit that finally applies — the storage engine's key or name length, the filesystem's component limit, the DNS label or total-name limit, the protocol's header or URL bound — and compare the parts' budgets to it rather than to each other. Two parts that are each individually legal, or one part already near the ceiling on its own, produce a value the downstream system rejects only at write time.
- Check the bound where the value is composed, in the same function, not only in the per-part validators: a predicate that accepts each part in isolation and refuses nothing about the sum reads as validated and is not. Where one part is fixed by an earlier decision (an account name, a namespace, a deployed identifier), the remaining parts' budgets must be derived from the space it leaves, and zero space must be a refusal rather than a shorter name.
- Ask which producer is the authority for the limit and whether the diff duplicates it: a literal copied from another component's constant drifts silently, while a limit enforced by the consumer is only knowable from its documentation or a failing call. Name the source.
- An enforcement the composer does not carry itself is not a guarantee: when the limit is checked by a separate stage that runs only conditionally (a validator present on PATH, a renderer, a linter) or only when the consumer applies the value, the composition step must check the value it wrote and refuse. A rewrite that swaps one part for another recomputes the whole value — the replacement part can be the longer one, so a shortening swap must prove the result actually fits, and a test without the optional check present is the one that proves it.
- WARNING; BLOCKER when the over-long value is one an ordinary input produces: the write fails after the user has supplied everything, or the record is truncated and no longer resolves.

31. **A parser accepts every legal spelling of what it extracts, and validates the value it read** — when the change adds a scan or parser over structured text (markup, headers, JSON, config or CLI output) to check a property:

- Enumerate the syntax the format allows for the elements and attributes you match: quoting styles (double, single, unquoted), case-insensitivity of names, protocol-relative or relative forms, whitespace around punctuation, attribute order and optional attributes. A matcher written against the producer's spelling skips valid input without error and reports clean; require a case for each accepted spelling and for the sibling syntax that must be skipped (a link that is not an asset, a header that is not the policy).
- Do not test only for presence of an attribute or token: parse the value and verify it against the contract it must satisfy — the algorithm and encoded length of a digest, an allowed enum value, a non-empty value, the full origin when "same-origin" is the claim (scheme, host and port, not host alone). A presence check accepts an empty or malformed value and reports success.
- Exercise the spellings a literal can carry before the element you match: escaped delimiters inside a quoted string, credentials or userinfo before the host in a URL, a placeholder or template interpolation directly after a valid prefix (the extractor must still return that prefix), a trailing escape before the closing quote, and comment or prose forms that resemble the syntax. A parser that drops a legal spelling, or lets a placeholder leak into a literal it treats as static, reports clean on the input it exists to catch.
- A placeholder, identifier or conditional the parser accepts inside a literal is limited to the one syntactic position the contract defines, and every branch of a conditional must be static literal text: an identifier accepted anywhere, or one dynamic branch beside a literal one, lets runtime data pass as a fixed value.
- Require one negative case per malformed value shape and one positive case per valid form, and a case showing the parser fails on a legal spelling the generator never emits.
- WARNING; BLOCKER when the skipped spelling or unchecked value makes a security or validation check report success on the case it exists to catch.

32. **A relaxation of a shared control is scoped to the caller that needs it, and every other principal inheriting it is closed** — when a change weakens, disables or bypasses a control in a shared policy (an authentication flow, a global gate, a default middleware, a permission default) so one caller can pass:

- Enumerate every caller that inherits the control, not the one named in the task: default and public clients, anonymous paths, system tenants, every endpoint on a shared middleware. A relaxation intended for one confidential caller is inherited by every other one unless the change closes them in the same step.
- Close the unintended callers explicitly (revoke their access to the relaxed path, narrow the setting to the intended principal) and state per caller why it keeps the relaxation; "it is only used internally" is the assumption the inheritance breaks.
- Require a negative case for one unintended caller, and one for the intended caller that still works.
- WARNING; BLOCKER when an unprivileged or public caller can reach what the relaxation permits.

33. **A new read field is fed by every writer of its source** — when the change exposes data derived from another record or history table (a latest-entry timestamp, a history list, a denormalised copy), or adds a field whose change must be recorded:

- Enumerate every writer path of the source, not only the one the change edits. A writer that skips the derived row or updates only one of the fields — a backoffice update path beside the primary API path, a category-only edit beside a text edit — leaves the new read field silently stale or missing.
- Verify the trigger condition includes every field that changes the meaning of the read value; a condition on one field only leaves an edit of the other unrecorded.
- WARNING; BLOCKER when the stale read drives a user-facing decision or a finding.

34. **A derived answer is returned only when its proof completed, and a fallback is never cached** — when a change derives a value by walking, grouping or resolving a chain (a parent chain, a directory walk, a fallback configuration, a default lookup) and uses it to identify, attribute or act:

- An intermediate step is not the answer. A walking loop that advances its cursor before the next step is proven returns an unverified value when a lookup fails, comes back empty, hits a cycle or exhausts a depth bound: require the property to be established only on normal termination (the chain ended at a record with no parent), and every other exit to fall back to the safe input the caller started with.
- Ask what a bound, a cycle or an unreadable step yields — not only whether the loop ends. Each of those exits is a different way to land on a plausible-looking intermediate, and each needs a case asserting the caller's own value comes back.
- A fallback or failed lookup is not a result to cache. Caching a degraded answer pins every later call for the lifetime of the cache, so a transient failure never recovers; require only a successful resolution to be stored, and the fallback path to retry next time.
- WARNING; BLOCKER when the derived value authorises a destructive step or attributes work to an actor that did not produce it.

35. **A behaviour delegated to another component's hook is verified along that component's execution path for every input class** — when the change configures an external app, plugin or middleware to perform an action on its behalf (applying a credential, registering a route, syncing a setting):

- Read the pinned version's hook and trace what runs before the action. A hook that reads or throws on a precondition the change's inputs cannot satisfy — a credential the login flow does not store, a context the request type never carries — returns before calling the action, and the configuration and tests still look right.
- Require the component's own code to perform the action for those input classes (a job or explicit call that does not depend on the unavailable context), or exclude the class deliberately and say why.
- Test the input class that makes the precondition fail: the action must still have happened, not only that the configuration was written.
- WARNING; BLOCKER when an input class the feature serves ends up with the action never performed.

36. **A destructive cleanup protects the identities its own credentials act as, and resolves every credential's owner before removing one** — when a change deletes accounts, roles or resources it attributes by naming convention:

- Enumerate the credentials the process itself uses — the configured administrator, service-account credentials, and any cached or previously minted token that is reused on later runs — and resolve the owner of each before deleting anything. Protect every resolved owner and the account the cleanup authenticates as, not only a configured name that can change while the cached credential stays behind.
- Fail closed when an owner cannot be resolved: omitting an unresolved credential from the protected set lets the same run delete the principal that minted it, and later steps then fail against a revoked credential. An unreadable owner is "unknown", never "safe to remove".
- Test the collision: a protected principal whose name matches the class being removed, and a cached credential minted by it, must survive; a failed owner lookup must delete nothing.
- WARNING; BLOCKER when removing the principal revokes a credential the running service or later steps depend on.

37. **A teardown revokes access before deleting the data it protects** — when a change removes an account, tenant or principal together with the resources it owns:

- Order the steps by access: disable the principal's ability to authenticate before the first destructive data step, delete or destroy the data, verify its absence, and remove the identity record last. A principal left enabled until a later step can sign in between the steps and recreate through a provisioning, sign-up or first-login path what was just deleted.
- Treat a failure between steps as leaving the principal unable to sign in rather than able to rebuild the removed data; retrying the removal is safer than keeping a live identity while its owner is gone.
- Test the intermediate state: after the data is deleted and before the identity is removed, a sign-in attempt must fail and must not provision or recreate anything.
- WARNING; BLOCKER when an enabled principal can recreate or regain access to data the teardown claims removed.

38. **Removing the last restriction from a shared object widens it to every principal** — when a change removes one principal from an allow or applicability list on a shared resource (an external mount, an ACL, a group, a route allow-list):

- Read what the API means by an empty list before removing the last entry. Many platforms treat an empty applicability or allow list as "applies to everyone", so clearing the sole user or group turns the shared object global instead of narrowing it.
- Keep a per-principal removal only while another principal remains; when the entry was the last restriction, delete the object itself or use the API's removal path that takes the object away, never the one that empties its restriction set.
- Test the single-principal case: other principals must not gain access and the object must not become global.
- WARNING; BLOCKER when clearing the restriction grants other principals access to a shared resource.

39. **A user-chosen name shares no namespace with control files or directories** — when a change stores control state (a request queue, a tombstone, a reservation, a marker) beside user-owned content named by the user (a slug, a repository, a project):

- Reserve every control name at the allocator and refuse it again in the cleanup: no user-chosen name may equal a control directory or file. Enumerate every entry point that accepts the name (sign-up, import, rename, admin create) and every consumer that deletes by that name.
- A colliding name lets one member create, read or remove another's control records, and a member deletion can take out the queue every pending operation depends on. Reserving the name at creation is not enough if a cleanup can still be pointed at the control path: refuse the control path in the delete as well.
- Test the collision: a member named after a control directory is refused, and deleting a member can never touch control state.
- WARNING; BLOCKER when a user-chosen name can shadow, expose or destroy control state.

40. **A classification over an open standard enumerates the members that qualify, never the exceptions to exclude** — when a change selects the entries of a standard, schema or syntax that carry a property and feeds them into a check, aggregate or allow-list:

- A subtractive rule skips only the entries the author remembered; every member the standard adds later, or the author never saw, joins the set silently. The rule reads correct on a two-entry fixture and over-includes a member that does not carry the property.
- Enumerate the members the standard classifies as carrying the property — the closed set of source-list directives, the fields that hold an origin, the tokens that are addresses — and require the code to consume only those; stop deriving the set by excluding a named handful. If the author excluded one known exception by name, ask what other members share that trait and are not excluded.
- Require one negative case per non-qualifying member class the standard defines.
- WARNING; BLOCKER when the over-included member lets a security or validation check pass or misreport.

41. **A matcher modelled on a published standard is verified against the engines that enforce it where the prose is ambiguous** — when the change implements or asserts a matching, parsing or validation rule from a standard and the prose leaves a case unclear or disagrees with widely deployed behaviour (a wildcard's scheme coverage, a default port, a case rule):

- Do not settle the ambiguity by re-reading the prose alone. Check the canonical implementation or a conformance test suite for the behaviour the engines actually enforce (the browser engine source, a conformance dataset, the reference implementation), and state which source settles it.
- When prose and implementation disagree, model and test the implementation's behaviour for a finding check (it predicts what the consumer sees), and record the spec tension in the test name or a comment; do not silently pick either.
- Require a regression test for the ambiguous case, not only the cases the prose spells out.
- WARNING; BLOCKER when the matcher's verdict admits or rejects a value the enforcing engine would decide the other way and the check guards security or correctness.

42. **An identity is re-verified against its immutable subject at the point of use, not resolved again by a mutable login** — when code authorizes an operation by an immutable subject or id and a later step (or another process) looks the account up by a username, email, slug or handle to read, export or mutate its data:

- Resolve the account by the immutable id and compare it with the subject carried from authorization before touching data, and fail closed on a mismatch. A login or slug can be deleted and reused; an old session or queued request naming that login would otherwise serve the replacement account's data.
- Carry the immutable subject through every component in the pipeline — request record, result and builder — and verify it again where the data is read, rather than trusting a mutable name from the request alone.
- Test deleting and recreating an account with the same login between authorization and the operation: the old request must be refused and the new account's data untouched.
- WARNING; BLOCKER when data or an action crosses between identities.

43. **A value passed into a constrained prop or parameter keeps its union, not a widened primitive** — when the change introduces or calls a component, function or type whose parameter is a union of literals or a named type, and the value comes from an inferred object, an array literal, a default or a widened declaration:

- Trace the value from its declaration to the call site: an object or array literal declared without the target type infers a widened primitive (`icon: string` for a literal whose prop accepts a union of icon names), so a call into the narrow prop fails type-checking even though the literal at the call site looks legal. Type the intermediate value with the shared type, and export that union from its owner instead of restating it at each consumer.
- Verify both directions: the owner exports the shared type and every consumer that builds the value (constants, arrays, map callbacks) annotates it with that type rather than passing a plain string.
- Run the project's type-check or template compiler over the changed component: a build that does not type-check can pass while the editor and the type step fail.
- WARNING; BLOCKER when the component cannot be composed or built under the project's type checking.

44. **A changed value is searched for everywhere it is restated, in every spelling** — when the change moves a count, limit, default, ratio or other literal from one value to another (workers, timeouts, sizes, versions, thresholds):

- Search the tree for the **old value** before approving — the literal digits, their quoted and spaced forms, and the spelled-out number word (`10` and `ten`, `tenth`) — and read every hit. The stale mention is rarely in the changed file: a usage line, a header comment, an example in a sibling script or a doc that names the value keeps the old figure and contradicts the new one.
- Same for what is **derived** from the value: a fraction or label computed from the old figure goes stale with it.
- Grep the digits alone misses the word form when code uses `10` and prose writes `ten`; search both, case-insensitively, and discard hits that are an unrelated word.
- WARNING; BLOCKER when the stale value is one a reader acts on — a usage line, a required setting, a documented cap.

45. **Every option the change advertises can complete** — when the change adds or derives a list of options a user or operator can pick (providers, methods, channels, destinations) and wires each to a handler:

- Walk every advertised option to its handler and verify the path can reach its success outcome with the data available at runtime. An option whose handler always returns an error — a provider whose API never shares the field the flow requires, a mode whose prerequisite is never set — is either hidden from the list or given a working handler; advertising it converts a clean refusal into a failed attempt after the user commits.
- Derive the list from the same condition the handler checks, so an option cannot appear when its handler cannot succeed; adding an option to two places without that shared predicate is the defect.
- Cover the advertised list in a test: every entry can be started and, given the documented input, completes.
- The same for a range, interval or granularity the queried store cannot serve: an option reaching further back than the store's retention, or finer than its resolution, can never return data. Clamp the options to what the store keeps, or keep them and state the limit where the option is presented — and say what the surplus options are reserved for.
- WARNING; BLOCKER when the option's failure consumes user action or leaves state behind.

46. **A reconciler points consumers at a dependency only after verifying it is complete** — when a change creates or updates a dependency in the same pass that configures the consumers which will use it (a flow, a policy, a bucket, a client):

- Verify the dependency's required parts exist in their required state after the writes — read them back rather than trusting each write's exit status — and only then create or update the consumers that point at it. A reconciliation that wires consumers to a half-built flow or policy because one step failed or defaulted to disabled leaves them failing at runtime until a later pass happens to repair it.
- A failed or incomplete dependency aborts that section with a clear warning; it does not fall through to configure the consumers. Re-run the reconciliation idempotently so a subsequent pass can finish.
- Test the partial-failure path: one dependency write fails and the consumers must not be created or repointed.
- WARNING; BLOCKER when the consumers are live authentication paths that silently reject every request while wired to the incomplete dependency.

47. **A failure tolerated for one expected cause is identified by that cause, not absorbed** — when a change suppresses a non-zero status, an exception or an empty result because one specific condition is expected (an idempotent add that already exists, a probe that says "not there", a refusal already handled):

- Name the expected cause and verify the code checks for it — the status and its message, or a precondition read before the call — before treating the failure as harmless. `|| true`, a bare `catch {}`, `2>/dev/null` with the status discarded, or an ignored return value turns every failure into the tolerated one: a refused edit, a dead command, a permission error or a missing tool all read as "already done", and the run continues as though the step succeeded.
- Prefer the precondition to the error: a read-only check that the thing is already present before the call avoids the failure altogether and does not depend on the tool's error wording.
- Keep the tolerated status out of the general failure path: every other non-zero status stops the run or is propagated with its output intact, never reported as success.
- Require a case for each side — the expected condition is tolerated with no side effect, and an unexpected failure (unknown tool, invalid value, permission denied) is reported and fails the step.
- WARNING; BLOCKER when a hidden failure lets the run report a configured or applied state that never took effect.

48. **A key naming a per-instance artefact distinguishes every instance that can exist** — when a change derives a name for a per-instance artefact from an owner's name (an index, a record, a cache, a lock, a log):

- A name is unique only if the thing it names is. Linked checkouts of one repository, two registered owners that share a directory name and a copied directory all carry the same owner name, so a key built from it alone points two instances at one artefact: whichever writes last replaces the other's state, and a reader interprets it against its own input.
- Derive the identity from the instance's own resolved path (or a digest of it) whenever another instance can share the owner's name, and keep the plain name only where the registry guarantees uniqueness.
- Name the instances that can share the name and the per-instance state that collides, and require a test that creates both and asserts their keys differ.
- WARNING; BLOCKER when the shared key lets one instance overwrite or read another instance's state.

49. **A memoised derivation is keyed by every input it consumes** — when a change caches a parse or a derived answer across calls (a registry lookup, a config resolution, a path resolution):

- The key must cover the state of every file the answer was read from — mtime and size, or content — beside the argument that names it. A cache keyed by path alone serves the stale answer once the file is edited; a derived aggregate cached on the argument that produced it keeps its membership after one of the files it embodies flips its value.
- Keep the per-file cache and recompute cheap aggregates from it, or put every consumed file's state in the aggregate's key.
- Test by editing the consumed file between two calls and asserting the second call sees the change.
- WARNING; BLOCKER when stale state routes work to the wrong owner or applies a retired setting.

50. **A substitution rewrites every occurrence of a token, or says why one** — when a change replaces a token inside an identifier, path or rendered value (a name, a host, a manifest field):

- Ask how many times the token can occur in one value and exercise a value that repeats it: a single-match replace (a count of one, `index()` + `substr`, a first-match helper) reads correct on the common one-occurrence input and leaves the remainder carrying the old token — and any limit or validation applied after the rewrite then fails on the residue.
- Confirm every transform over the same token agrees on the quantifier: a sibling swap that replaces all occurrences sets the reader's expectation, and one that replaces only the first diverges on the same input.
- Re-verify the assembled value after the rewrite — its length and shape — rather than only that the token was replaced once.
- WARNING; BLOCKER when a leftover occurrence reaches an applied or deployed artefact.

51. **An edge flag on a partitioned collection belongs to the segment that owns the boundary, not its position** — when a change splits a collection into segments (range slices of a timeline, chunks of a file, buckets of a period) and attaches a first/last flag to a segment for an edge rule, fee or override:

- Verify the owner from the segment's own range or content, not the loop index: a segment that received no items, or an overlapping segment that sorts last, can carry the flag while the segment covering the boundary does not.
- A zero-item segment can legitimately own the boundary when the rule is defined on the boundary rather than on the items; define the owner as the segment whose range covers the boundary and assert it carries the flag while a zero-item or overlapping sibling does not.
- Test both directions: the owner carries the rule, and a sibling with no items carries none.
- WARNING; BLOCKER when the flag prices or attributes work to the wrong segment.

52. **A comparison of stored state against current state covers a kind the change adds** — when the change introduces a new kind of row, verdict, rule or category and an existing predicate compares stored records with what a recompute would now write (staleness, completeness, a summary, an "already computed" check):

- Enumerate the predicates that decide "does the stored state match the current input?" and walk each one against the new kind. A key that already holds a record of an older kind satisfies "has rows", while the expected record of the new kind is missing, so the predicate reports fresh while a recompute would add a row.
- Walk the expected kinds from the set the producer derives them from — the enum of kinds, the declared categories — not from the records that happen to exist. Records the stored state already has are the wrong source for what should be there.
- Require a case for "only the older kind is stored, the newer kind now applies" and for "a stored record of one kind covers only part of the new input" — a per-kind comparison passes while a sibling kind appeared or grew.
- WARNING; BLOCKER when the predicate gates a value shown as fresh, a billing decision or an optimistic-write skip.

53. **A resolver documented to return a missing target for a removed entry is checked for existence by every caller that reports success** — when a change makes a shared resolver or lookup fall back to the stored path of an entry that no longer exists, and callers consume the result:

- Read the resolver's contract: "resolves to the missing path so the caller's own check fails loudly" is an obligation on each caller, not a guarantee of failure. Walk every caller the change adds or touches and confirm each validates existence — a directory or file check — before reporting, printing or writing from the returned value.
- A caller that synthesises output from a missing target — an empty listing, default configuration, "nothing found" — turns a deleted or stale registration into a silent success; refuse with the resolver's own missing-target error instead.
- Test the removed-entry case with an entry registered in configuration whose path no longer exists.
- WARNING; BLOCKER when the caller reports a successful result for a target that does not exist.

54. **A state carried between iterations is cleared by an iteration that observed nothing** — when a loop, poll or retry keeps a value from one iteration to the next (a previous verdict, a last value, a consecutive count):

- An iteration that produced no valid observation — a transport failure, a non-success status, an unparseable or empty answer — must reset the carried state: otherwise two readings separated by an outage count as consecutive, and a verdict meant to require repetition is taken on split evidence.
- Count repetitions from the observations that actually succeeded, and say so: a clock-driven loop can skip failed iterations, so a count over time is not a count over samples.
- Test both: the same value twice must settle, and the same value either side of a failed iteration must not.
- WARNING; BLOCKER when the carried state decides whether a failure is reported or a transition is accepted.

55. **A convergent writer repairs what its previous version wrote, not only what it inserts** — when a change makes a step that skips records already present (a seeder, backfill, reconcile or fixture) write a new value, column or field:

- The records the last version created already exist, so the skip guard keeps them as they were: an environment installed before the change stays wrong after it runs. Ask what an existing installation holds after the rerun, and require the rerun to repair it rather than only fresh rows.
- Make the repair safe to repeat: target only the rows the step owns (an identifier, a marker or the value it writes), leave their other data alone, and keep it idempotent.
- Test the upgrade path: write the previous version's shape, rerun, assert the repair — a first-run test passes while every existing environment stays broken.
- WARNING; BLOCKER when an existing installation keeps the defect after the change ships.

56. **A destructive git operation is gated on landed state proven from every source that can disagree** — when a change deletes a branch, a worktree or another local ref after deciding the work landed (a cleanup, a reconcile, an archive):

- Enumerate the evidence "landed" rests on — the pull request's state and merged head, the remote-tracking ref, the local ref's tip, the default branch — and treat every pair that can disagree as its own case. A pull request that is closed but unmerged is not landed, a merged one beside a later closed one is not either, and a branch rewound to an ancestor of the merged head or a remote ref advanced past it no longer holds the work that merged.
- Check both directions, never only "nothing after the merged head": require the local tip to equal the merged head, compare a present `origin/<branch>` against it too, and with no pull request at all require both ref counts against `origin/<branch>` to be zero plus ancestry in the refreshed `origin/<default>`.
- Refuse the default branch itself as a deletion target before any evidence check (the checkout may be detached or on another branch), and treat a failed fetch or a failed query as unknown, never as landed.
- Require a test per disagreed source: closed-unmerged, merged beside a later closed pull request, rewound or advanced ref, missing remote ref, the default branch itself.
- WARNING; BLOCKER when the gate's evidence is incomplete and the operation deletes the ref.

57. **A mechanically renamed name is a legal identifier in every language that carries it, and the artefact parses** — when a change renames a name that also appears as an identifier in another language or tool (a resource label and the references to it, a manifest label key, a CSS custom property, a DNS label, a SQL identifier, a template variable):

- Pass the renamed form through each carrier's grammar before approving: a slug chosen for a hostname or display name (hyphens, mixed case) dropped into an identifier position the language restricts is a parse error, not a cosmetic mismatch, and every reference to it in the same file fails with it. Split the derived value into the identifier form each carrier needs rather than reusing one spelling everywhere.
- Run the language's own parser or validator over the changed artefacts — the syntax check, the schema validation, the template render — instead of relying on a text search: a search proves the old name is gone, never that the new name parses or that its references resolve.
- WARNING; BLOCKER when the renamed artefact fails to parse or its reference does not resolve.

58. **A handle captured before a mutating library call is not read after it** — when the change takes a node, entry or reference from a library's structure and then calls an operation that may rewrite or rebuild that structure (an AST edit, a move or a rename, a re-render):

- Capture the identity and the value each handle holds before the call, and read a handle afterwards only while it is still live: a library may replace its node objects, leaving the captured handle detached. Treat a detached handle as changed rather than dereferencing it, and never re-resolve from the structure to decide what the call did — a rewrite that silently matched nothing reads the same.
- Test with more than one edited node in the same container: a single edit is often applied in place while several edits rebuild the tree and detach every earlier handle.
- WARNING; BLOCKER when the stale handle decides a report, a count or a check that passes on a wrong value.
