---
name: review-test-checks
description: "Review checks: assertions, fixtures, doubles, coverage and resource lifetime."
---

# Test Checks

Read when the diff touches tests, fixtures or snapshots.

Numbered 1..31 within this file. Report a finding with the check's
own text, not its number, because numbers differ between slices.

1. **A test fixture reproduces the production artifact's real shape** — when a test builds the input a production path consumes (a record file, a config, a generated fixture, a captured payload): compare the fixture against the producer for the properties the code depends on — permissions, encoding, format, and the type each value carries — substituting stable test values for environment-specific ones such as temp paths, timestamps and versions. A fixture **more permissive than reality** — an execute bit set on a file the producer writes with ordinary permissions, a hand-built mapping where the runtime passes a model object — hides exactly the defect the test exists to catch, and keeps the suite green while the real path is broken. Ask what the test would do if the fixture carried production's shape and access semantics: when the answer is "fail", the fixture is the defect. Reserve literal-content equality for deterministic records. Check the fixture's **controls** as well as its content: a knob that cannot express a state the test names — an empty value a `${VAR:-default}` expansion silently turns into the default, a flag with two positions for a three-state input — makes the test a second copy of its neighbour, asserting a different case than the one its name claims while passing either way. Check the double's **declared type** as well as its values: a widened input type — `Partial<HostPayload>`, `any`, or a cast — erases requiredness the producer enforces, so the double can emit a shape reality never produces while every assertion still passes; tie the double and its emitter to the producer's own type. WARNING; BLOCKER when the test is the only evidence for a behaviour change.

2. **A test releases every long-lived resource it starts** — when the change adds or modifies a test that starts a timer, a subscription, a watcher, a server or a background task:

- Require the test to call the disposer before it returns, inside a `finally`. A test that starts a resource and asserts on it without releasing it leaves that resource running into every later test in the same process, and a leaked interval or subscription can keep the run alive after the last assertion.
- Check that the production code **offers** a release path, and that the test uses the same one the runtime does. A test that cannot dispose is evidence the API has no cleanup, which is the real finding.
- A fixture that hands back a disposer and a test that ignores it is the commonest shape of this defect, and it survives review because the test passes and the suite stays green.
- WARNING; BLOCKER when the leaked work reaches shared state — spawning processes, writing files, mutating the fixture other tests read.

3. **Several entries that share one resource are each exercised on a first run** — when a declaration lists more than one entry over the same underlying resource (one clone, one cache, one connection, one output directory):

- Run the first-run path, not just the update path. The first entry provisions the shared resource; a later entry that finds it present can skip its own provisioning entirely, leaving its slice materialised nowhere while every update path stays green.
- Compare how every consumer groups those entries. When one caller collects all of them by the shared key and another passes only its own, that asymmetry is the defect — name both call sites.
- Assert the post-condition of each entry independently after a fresh run: every declared path exists, and the test that proves it does not start from an already-provisioned fixture.
- WARNING.

4. **A new test file merges with existing coverage instead of replacing it** — when the change adds tests where a test file may already exist: read the file before writing it, because replacing it deletes every regression it carried and the deletion is invisible in review — the new file reads as an addition and the remaining cases stay green. Keep the existing cases and add the new ones; removing a test is a deliberate, separately justified act. WARNING; BLOCKER when the deleted coverage was the only guard on a behaviour the change does not otherwise test.

5. **Cleanup restores the state it found, from a snapshot, and proves it** — when a change makes something outlive the scope that was supposed to contain it (a test that commits the transaction around it, a fixture that writes outside the sandbox, a job that must undo its own side effects):

- Derive the restore from the state captured before the change ran, not from the rows, files or keys the author remembered creating. A factory, ORM or install step creates more than the code names, and every name omitted from the hand-written list survives.
- Delete by identity — the set difference against the snapshot — rather than by count or by "delete everything that was there", so pre-existing records in a non-empty store are left alone.
- Assert the restore against that same snapshot, covering the whole scope rather than the entries the cleanup knows about: a store that still differs names itself, and a source that starts writing somewhere new fails loudly instead of leaking.
- Never skip what the mechanism cannot handle. A case it cannot restore is reported by the assertion, not passed over — silence is the same defect as the leak.
- WARNING; BLOCKER when the leftover state is visible to later runs, later requests or another tenant.

6. **A change that edits parallel implementations must prove each one is exercised** — when the same logic is duplicated across several implementations (one per language, per workflow variant, per adapter) and the change edits more than one:

- Name every implementation the change touches, and check the tests actually drive each. A harness written for one shape leaves the others unverified, and their diffs look identical to the covered one.
- Treat a harness that cannot drive an implementation as an untested change, not a covered one: extend the harness, or add a check that pins the shared contract for the ones it cannot run.
- Require evidence per implementation, not per change.
- WARNING; BLOCKER when the untested implementation is the one the change was made for.

7. **A value shared by several producers is pinned for every producer, not a sample** — when a change alters a constant, a config default or a bucket set that several instruments, handlers or emitters read:

- Enumerate every consumer of the value and require the pin to assert each one. A test that checks a single consumer passes while its siblings keep the old behaviour, and the shared constant makes that divergence invisible in the diff — the changed line looks like it covers all of them.
- Read the pin as coverage of an example unless it names the whole set: a single-entry assertion under a plural test name is the shape that hides the gap.
- Require the enumeration to come from something that fails when a consumer is added — one assertion per consumer, or a whole-array comparison across all of them — rather than a list the author maintained by hand.
- WARNING; BLOCKER when the unpinned consumer is the one the change exists to fix.

8. **A payload shape change breaks the tests you did not touch.** When the changeset adds, removes or renames a field on a value the code emits or accepts — a response payload, a DTO, a serialized array, an event — search the whole suite for assertions on the **old** shape (exact-array comparisons, literal JSON, snapshot files) and require each updated in the same changeset. A new key is not additive to a test that compares the whole array: it turns an untouched, green test red, and a scoped run of only the changed files will not show it. WARNING; BLOCKER when that stale assertion is the only coverage of the shape the change shipped.

9. **A test class does not re-declare what its base class provides** — when a test class imports traits or mixins the base test class already supplies:

- Flag the redundant import: a trait applied twice can change behaviour subtly, and the duplicate reads as intent.
- WARNING.

10. **A prose pin asserts the property in one matcher** — when a test pins documented behaviour with a `grep` over a skill or doc file:

- Require the property in **one** matcher. Two independent greps each pass while the sentence between them is gone, so the promise in the test name — order, gating, adjacency — silently stops being asserted.
- WARNING.

11. **A set documented twice is asserted as one list against both** — when a set of items is documented in two artefacts that must agree, a skill and a tool's output, or a table and the file generated from it:

- Require **one** list asserted against both. A test asserting a representative sample passes while the two artefacts diverge on the rest, and the divergence is what a reader acts on: name the check for the agreement, not for an example of it.
- WARNING.

12. **A test that pins prose must assert its clauses, not its vocabulary.** Enumerate what the pinned passage _requires_ — a threshold, a path, a single retry, one verdict per case, every named variant — and require one assertion per clause. A test naming every tool the passage mentions, while asserting the condition attached to none of them, stays green as those conditions are deleted, and it reads as coverage. Scope the assertions to the passage itself — extract it, assert the extraction is non-empty, and assert where it stops — so a rule moved elsewhere in the file cannot satisfy them; a whole-file matcher accepts the deletion of the block it was named for. WARNING; BLOCKER when the test is the only guard on the behaviour.

13. **Prove the new check can fail** — break the input it guards deliberately (delete the block, reword one bullet, remove the anchor) and confirm the test reports it. A test whose failing case has never been exercised is a claim, not a check. Three shapes pass while asserting nothing, and all three look correct when read: a scan whose path or glob resolves wrong, so its loop runs zero times; a matcher loose enough to accept a different input (a heading found anywhere above, rather than the one adjacent to what it labels); and a comparison that relates only the copies to each other, which a synchronized rewrite in all of them satisfies. Require a mutation check for each new guard, and a scan that asserts what it scanned — an **exact** count, never a floor, because a floor also passes when the reader starts and then dies part-way.

- **A sample is not an inventory.** A handful of marker strings plus a size floor passes while a
  different item is deleted, because nothing asserts the set. Enumerate every part the guard covers
  and, per part, require an exact count or the identities themselves — then a deletion changes the
  assertion instead of hiding behind a representative example. WARNING; BLOCKER when the test is the only evidence for a behaviour change.
- **Match a delimited list by its tokens, and test both ends.** A pattern meant to match one item
  of a list (a token in a bracketed, comma-separated or quoted sequence) must reject a non-member
  and accept the final item beside its closing delimiter; a character class or boundary anchor can
  miss the last item, or degrade into matching almost any line, while a probe against a middle item
  passes. Tokenise the list and compare members when the syntax allows it, and mutation-test by
  dropping the final and a non-existent item.

14. A Test Double Satisfies the Contract It Replaces

When a change adds or edits a stub, fake or mock — of a binary, an HTTP client, an engine — the double is now the specification the test runs against, and a double that misreads its input makes the test pass over a path production never takes:

- List the arguments the production code passes to the stubbed call, then read how the stub reads them. A loop that shifts through `"$@"` and then reads `"$2"` sees an empty value; a `-o`/`--output` flag read by position breaks the moment the argument order changes. Require the stub to capture each value it needs in the branch that matches it, and to write the path it was actually given.
- When the production code validates the artefact after the call — parses it, checks its shape, resolves a path it records — the stub must emit something that passes that validation. A stub that writes nothing, or writes a payload the validator rejects, silently tests a failure path while the test's name claims success.
- When the production code publishes, renames or moves the artefact, the stub must produce it at the path the code will move, or the row under test never completes and the assertion is about the double, not the behaviour.
- Check the assertion's target: a test that only counts invocations is satisfied by a stub that models nothing. Where the test's name claims an artefact, a state or a root, require the assertion to read the artefact back.
- Model the absence of an optional flag or selector as its own case, never a wildcard. A double whose flagless branch matches every entry lets the test stay green after the flag's call is deleted, while the real tool keeps the entry the deleted call was meant to remove. Require the double to distinguish each command form the production code issues — with the flag and without it — and a test that fails when either call goes away.
- WARNING; BLOCKER when that double is the only coverage of the contract.

15. An Assertion Only the Subject Can Satisfy

When a test asserts a side effect — a log line, a marker file, a counter, a row — verify nothing else in the test can produce the same evidence:

- Name every path in the test that reaches the assertion: the harness (a `timeout`, a retry wrapper, a fixture's teardown, a sibling process, a scheduler), the system under test, and the fixture. An assertion the harness can satisfy passes while the subject does nothing — the harness's own trigger produces the log, the marker or the exit, and the test reports success for behaviour it never exercised.
- Where the harness can manufacture the evidence, require a bound it cannot fake: an elapsed-time window shorter than its own trigger, an ordering assertion, an absence assertion on the trigger path, or a marker only the subject writes and the harness never touches.
- Verify the assertion fails when the subject's behaviour is removed — the cheapest proof. A test whose assertion survives stubbing out the behaviour is asserting the harness, not the change.
- WARNING; BLOCKER when that assertion is the only evidence for the behaviour the change ships.

16. **A guard over a split artefact reads every part the split created** — when a change moves content out of one file into several that are loaded together (a skill into reference slices, a manifest into fragments, a test file per theme):

- Repoint every guard that read the original to the whole corpus it became. A guard written before the split, or added beside it, that still reads only the parent file passes while a rule reintroduced into one part goes unnoticed — and the split's whole premise is that a property lives in exactly one part.
- Assert the guard's coverage structurally: enumerate the parts from the tree and fail when one is missing from the set, rather than grepping a list the author maintains.
- WARNING; BLOCKER when the guard is the only thing keeping the old content from returning.

17. **A test that pins text the change removes is updated in the same changeset** — when the change replaces a literal, a regular expression, a URL or a message the suite greps for:

- Search the whole suite for the **old** text and the old shape before calling the change done: a contract test that greps a source file for the removed expression fails on the full run even though the new behaviour is correct, and a scoped run of the files the diff touched never shows it.
- Update the pin to assert the new property, not merely delete the failing line: assert the new symbol, the derived value, and the case the old grep implied.
- Extend the search to docs, fixtures and scripts: any matcher on the old text is part of the changeset.
- WARNING; BLOCKER when the suite is the only contract on that behaviour and it now fails.

18. **A test builds the conditions it depends on, never the checkout's own state** — when a test needs a marker file, an environment value or a config entry to be present or absent:

- Establish it in a temporary tree the test owns — a stand-in built from the real files copied into a `mktemp -d` — and remove it in a trap. Creating and then deleting it inside the real directory the developer's checkout depends on means an interrupted run leaves that state changed, parking or unparking whatever the marker controls.
- Pin every environment value the assertion depends on. A test that inherits the caller's environment passes or fails for a reason the diff never shows, and the failure reproduces only on the machine whose value differs.
- Drive both directions from the test — the absent case and the present case — and assert the control (the stand-in without the marker), so a rule that never fired cannot read as a pass.
- WARNING; BLOCKER when the state the test mutates outlives it, or its answer depends on how the checkout happens to be configured.

19. **An invariant over a self-declared set cannot see an undeclared member** — when a test asserts that every member of a set carries a marker, a classification or a header, and picks its members by testing for that marker:

- The selection is circular: an item that should carry the marker and does not is never inspected, so the guard passes over exactly the drift it claims to prevent. Derive the membership from the artefact — the tree, an explicit manifest, a complete list — and check the marker against that membership.
- Where the set's membership cannot be derived, require an independent positive check over the unmarked members — scanning them for the behaviour the marker denotes — and prove it fails on a planted unmarked member.
- WARNING; BLOCKER when the guard is the only claim that the classification is complete.

20. **A test that writes to a live shared store names only what it created** — when a test writes, deletes or asserts against a store a real user also owns (a live object bucket, a shared database, a production-like drive):

- Generate a per-run unique identifier for every object, row or key the test creates; a fixed name overwrites a pre-existing user record and a cleanup that deletes by that name removes the user's data. Cleanup then removes only the identifiers this run created.
- Derive any expected listing or assertion from that run's identifiers, never from "the store is empty" or a fixed fixture name.
- WARNING; BLOCKER when a test can overwrite or delete live data it did not create.

21. **A pattern assertion uses the matcher that interprets the pattern** — when a test asserts a value by shape (a digest, version string, timestamp or regex):

- Match the matcher to the pattern: a fixed-string matcher reads a regex literal (`[0-9a-f]{64}`, `.*`, anchors) as ordinary characters, so the test fails on a valid value or passes only on the literal text. Use the regex matcher for a pattern and the fixed-string matcher for text that contains regex metacharacters.
- Check the failing direction too: a matcher that treats a pattern literally can never reject a wrong value; prove the assertion fails on a near-miss value.
- WARNING; BLOCKER when the test is the only guard on the property.

22. **Teardown releases every durable hold it armed, through the owning API, before resetting the backing system** — when a test arms durable server-side state (a hold, an armed action, a queued entry, a lock) through an API and its cleanup resets the system that stores it:

- Capture every token, id or key the flow created — each one its own response carried, not the last one overwritten — and release each through the same API that armed it, inside a `finally` so an assertion failure still cleans up. Resetting the backing system can clear the visible symptom while the service's own durable record survives and changes the outcome of later runs.
- Release before resetting, not after: the reset may make the armed item unknown to the owning API, leaving its record unremovable.
- WARNING; BLOCKER when the leftover durable state alters a later run's outcome.

23. **A test that depends on an environment-gated feature skips where that feature is absent** — when the diff adds or changes a test exercising an app, route, service or seeded behaviour that the project deploys only in some environments (an environment allow-list, a disabled marker, or a per-environment feature flag):

- Identify the availability rule the deployment uses and verify the test follows the same predicate — skip where the feature is absent, and keep the environment-independent assertions (layout, routing, configuration shared everywhere) in a test that runs in every environment.
- **The skip runs before the first interaction with the gated surface.** A test that navigates to the gated page or asserts its elements before reaching its `skip` fails where the feature is absent, because the section is hidden or the route answers 404. Place the guard at the start of the test — before navigation or setup that needs the feature — or split the environment-independent assertions into their own test.
- Flag a test that asserts a positive state backed by that feature — an inbox, a seeded account, a hostname, a configured integration — but runs unconditionally in environments the feature is not deployed in: it fails where the absence is correct. A negative assertion cannot rescue it, because a test that passes before the feature's UI settles proves nothing.
- WARNING; BLOCKER when the test fails the suite in an environment the project supports.

24. **A test asserts each promised behaviour, through the path that exhibits it** — when a change states user-visible behaviour (controls hidden, a record recreated after removal, a screen absent) and the test checks only an identifier or a field:

- Enumerate the behaviours the change promises and require one assertion per behaviour, exercised through the path that produces it: the UI state the user meets, the request that triggers recreation, the absent element. A field on a record passes while both behaviours regress.
- Where the behaviour needs an action to observe (delete then reload), perform the action and assert the resulting state, not only that the initial record exists.
- WARNING; BLOCKER when the test is the only evidence for a behaviour the change ships.

25. **A handler test drives the bus and asserts the outcome** — when a change adds or edits an integration test for a message handler (command, query, event):

- Require the test to dispatch the message through the real message bus — the bus's test-dispatch helper or the container's dispatcher — instead of instantiating the handler with a mocked dispatcher: the bus is what resolves and wires the handler in production, and a directly constructed handler leaves the wiring and its middleware untested.
- Assert the observable outcome — the returned value, the stored rows, the emitted or reported evidence — not that a collaborator was or was not called: a never/once expectation on the dispatcher asserts the implementation shape and breaks on an equivalent restructuring.
- When a fault branch cannot be produced from real data, inject the failure at the bus boundary through a named fake (a dispatcher decorator, a failing double in the test-support namespace), and keep the dispatch itself on the real bus.
- WARNING; BLOCKER when the test is the only evidence for a behaviour change.

26. **A test against single-slot state clears earlier results before asserting fresh data** — when production reuses an existing ready or preparing result for a member/account (a queue slot, latest artefact, single active export) until it is consumed or expires:

- Consume or clear any existing ready or preparing result at the start, then seed per-run unique probe data before queueing the fresh operation. Otherwise a retry or previous run serves the old artefact: a fixed marker may pass from stale data and a fresh marker fails against the old artefact.
- Reload or re-read the UI state after consuming the old result so the assertion waits for the new operation rather than the stale ready link.
- Test the retry path after a failure that leaves a ready result behind, and assert the fresh probe data appears.
- WARNING; BLOCKER when stale state can satisfy or fail the assertion instead of the current run's data.

27. **A test's timeout budget covers the sum of the waits it can perform** — when a test has more than one bounded wait, polling loop or retry leg:

- Sum every wait the test can execute — setup, first wait, second wait, teardown — and make the overall test timeout larger than that sum with headroom. A per-wait timeout that is individually reasonable can exceed the test timeout when two run in sequence, so a valid slow path fails before its assertion.
- Derive both the wait constant and the test timeout from one shared value rather than duplicating literals.
- WARNING; BLOCKER when a correct slow run times out before checking its result.

28. **A guard scanning a structured artefact for a forbidden value enumerates every field that can hold it** — when a test asserts that a file (a dashboard, a manifest, a config) carries no reference to a forbidden source, table or symbol:

- Derive the scanned paths from the artefact's structure — queries, variables or discovery fields, annotations, alerts — not from the fields the diff changed. A scan over the panel query alone passes while a variable query still points at the source.
- Cover each shape with a case that plants the forbidden value there and asserts the guard fails; a guard proven only on the paths it already visits cannot see the sibling.
- WARNING; BLOCKER when the guard is the only evidence the artefact carries no such reference.

29. **A test pinning a formula or expression asserts the operation and its operands, not an identifier's presence** — when a test checks that a query or computation uses an input (a subtraction, a filter, an exclusion, a divisor):

- Assert the shape that carries the meaning — the operand position, the operator, the predicate — not that the identifier appears somewhere in the text. A regression that leaves the name in a join or a comment and removes the arithmetic still passes and silently reports the wrong result.
- Pin the smallest fragment that includes the operation, or render the resolved expression (placeholders substituted, whitespace normalised) and compare it, so moving the name to an unrelated clause fails.
- Prove the assertion fails with the operation removed and the name still present.
- WARNING; BLOCKER when the test is the only guard on a computed result.

30. **A test's cleanup guard opens before the creating action and runs on every outcome** — when a change adds or edits a test whose flow creates a durable resource (an account, a document, a Job, a record) that it removes or schedules for removal afterwards:

- Open the guarded block before the action that can create the resource — the submit click, the API call — not after it succeeds: a timeout or a lost navigation after the server accepted the creation skips the cleanup and leaves the resource behind. The trigger is inside the guard, along with every assertion that follows it.
- Capture the identity the cleanup needs — name, id, token — at creation, or derive it deterministically before the flow starts. Recording it only once a later step succeeds (a title appears, the URL matches) leaves the teardown unable to find a resource the test did create. A per-run unique name chosen up front serves both the creation and the cleanup.
- Run the cleanup on timeout and failure as well as success. A disposal conditioned on the test reaching its terminal step (`if (finished)`) skips exactly the case it exists for, and a TTL or expiry that starts only after a resource completes does not clean up one that is still running.
- WARNING; BLOCKER when the leftover is visible to later runs, later requests or another tenant, or holds shared capacity.

31. **A cleanup failure is surfaced, never swallowed** — when a test removes or schedules removal of what it created, in a `finally`, an `afterEach` or a catch handler:

- Do not absorb the cleanup's own error: `.catch(() => {})`, an empty `catch`, or a log-only branch turns a resource that could not be removed into a passing test, and the next run meets the leftover with no record of why.
- When the test itself already failed, keep the original failure — let it stand — and report the cleanup error beside it; when the test would otherwise pass, let the cleanup error fail it.
- Exercise the reporting branch once by making the cleanup fail, so the path that surfaces the error is known to run.
- WARNING; BLOCKER when a silent cleanup failure leaves state that changes a later run's outcome.

32. **A test that overrides bound or cached state does so before the consumer resolves it** — when a change adds or edits a test that changes configuration or a container binding the application reads through an instance resolved during setup (a booted application, a logger channel, a resolved service):

- Apply the override before the first resolution — an environment hook or app-creation callback, not the test body or a setup hook that runs after the parent has booted and built its singletons. Forgetting a cached instance afterwards does not replace a reference the already-built object holds.
- Prove the override took effect through the consumer the code under test uses, or rebuild that consumer after the change.
- WARNING; BLOCKER when the assertion only passes because the consumer resolves late, so an ordering change flips the test for reasons the diff does not show.
