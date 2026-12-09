---
name: devbot:review-implementation
description: "Use when reviewing a code changeset against a plan before it merges."
---

# Skill: Changeset Review

Systematic code review of changeset against architect's plan and project conventions.

## When to Apply

- After developer signals task completion and readiness for review
- When reviewing PR or code changeset before merge
- When the changeset is prose rather than code — documentation, a skill, a runbook, a project memory note.
  A doc-only diff is not a lighter review: every claim it makes about a command, a target, a path or an
  existing mechanism is verified against that artefact, and §18-§22 apply unchanged. A document that
  is the only thing anyone reads before acting is the highest-risk place for an unverified sentence.

## Review Workflow

Execute these steps in order before writing any review report.

### 0. Test Evidence, Not a Test Run

Do not open a review by running the suite. Every commit under review already passed it under the
commit protocol (`devbot:software-development`), so a second run repeats work the changeset proved and
reads nothing new.

Take the evidence from the changeset and say where it came from: the required checks on its pull
request, or the recorded run on its commits. A required check that failed is a BLOCKER. A suite you
neither read nor ran is not evidence either way — record it as such rather than implying a green run.

**At most one run per review, batched at the end.** Run only when a finding needs behaviour proven
that reading cannot settle — a test that may still assert the old behaviour, a guard whose rejection
case is untested, a narrowing whose runtime branches you cannot enumerate. Collect those findings
first, then run once, scoped to the files they touch (`bats-run`), never the whole suite. A second run
of the same scope in one review is a defect in the review, not diligence.

Complete the remaining steps regardless of what the evidence says.

### 1. Parameter & Argument Integrity

For every added or modified method:

- Verify every parameter used in method body. Flag parameters silently ignored in favour of hardcoded values.
- Verify call-site arguments match parameter's semantic intent, not just type.

### 2. Dead Code & Orphaned References

When class, method, or interface deleted or renamed:

- Search entire codebase for remaining references (DI bindings, config, architectural rules, baselines, routes, docs).
- Check for orphaned imports and dead container bindings.

### 3. Dependency Wiring Completeness

When constructor or factory signatures change:

- Verify all container bindings, registrations, and factories supply new parameters.
- Verify variadic/collection parameters wired, not silently defaulting to empty.
- Verify new bindings registered in the component's own wiring module, not in the root/global wiring (unless binding is cross-cutting). Component encapsulation requires each bounded context to own its wiring.

### 4. Import Hygiene

After any file modification:

- No unused imports remaining.
- No missing imports for newly referenced symbols.

### 5. Cross-file Rename Consistency

When any symbol renamed:

- Search all file types (source, config, YAML, JSON, TOML, Markdown, architectural rules, baselines).
- Verify references in comments, doc tags, and string-based references updated.
- Include **tests and test helpers**: a test that invokes the old path (`bash tools/<old>.sh`), asserts an old usage string, or lists the file for a lint or floor check is a reference too. A search scoped to the files the diff touched misses them — grep the whole tree for the old name (source, tests, fixtures, docs, scripts) and require each updated. WARNING; BLOCKER when a stale reference points at a path the diff removed.

### 6. Test Assertion Completeness

For every added or modified test method:

- Verify every assertion matches what method name claims.
- Flag any test whose name states ordering, cardinality, or conditional but whose body only asserts existence or non-null.
- Example violation: name says "after" or "before" but body never compares positions.

**Test coverage regression check** — When existing test modified, compare set of assertions before and after:

- If assertions removed or narrowed (e.g. full-row content comparison reduced to header-only), flag as WARNING unless test name also updated to reflect reduced scope.
- Test named `amounts_are_converted_using_billing_rate` that no longer asserts anything about amounts or conversion is BLOCKER — test name makes promise body must keep.
- Fixture files (`*.csv`, `*.json`, `*.xml`, snapshot files) updated in changeset but no longer loaded by any test are dead fixtures — flag as WARNING and require deletion or re-use.
- **A payload shape change breaks the tests you did not touch.** When the changeset adds, removes or renames a field on a value the code emits or accepts — a response payload, a DTO, a serialized array, an event — search the whole suite for assertions on the **old** shape (exact-array comparisons, literal JSON, snapshot files) and require each updated in the same changeset. A new key is not additive to a test that compares the whole array: it turns an untouched, green test red, and a scoped run of only the changed files will not show it. WARNING; BLOCKER when that stale assertion is the only coverage of the shape the change shipped.
- Verify test classes do NOT import traits/mixins already provided by the base test class. Redundant traits can cause subtle behavior changes.
- When a test pins documented behaviour by matching prose (a `grep` over a skill or doc file), require the property in **one** matcher: two independent greps each pass while the sentence between them is gone, so the promise in the test name — order, gating, adjacency — silently stops being asserted. WARNING.
- When a **set** of items is documented in two artefacts that must agree — a skill and a tool's output, a table and the file generated from it — require **one** list asserted against both. A test asserting a representative sample of the items passes while the two artefacts diverge on the rest, and the divergence is what a reader acts on: name the check for the agreement, not for an example of it. WARNING.
- **A test that pins prose must assert its clauses, not its vocabulary.** Enumerate what the pinned passage _requires_ — a threshold, a path, a single retry, one verdict per case, every named variant — and require one assertion per clause. A test naming every tool the passage mentions, while asserting the condition attached to none of them, stays green as those conditions are deleted, and it reads as coverage. Scope the assertions to the passage itself — extract it, assert the extraction is non-empty, and assert where it stops — so a rule moved elsewhere in the file cannot satisfy them; a whole-file matcher accepts the deletion of the block it was named for. WARNING; BLOCKER when the test is the only guard on the behaviour.
- **Prove the new check can fail** — break the input it guards deliberately (delete the block, reword one bullet, remove the anchor) and confirm the test reports it. A test whose failing case has never been exercised is a claim, not a check. Three shapes pass while asserting nothing, and all three look correct when read: a scan whose path or glob resolves wrong, so its loop runs zero times; a matcher loose enough to accept a different input (a heading found anywhere above, rather than the one adjacent to what it labels); and a comparison that relates only the copies to each other, which a synchronized rewrite in all of them satisfies. Require a mutation check for each new guard, and a scan that asserts what it scanned — an **exact** count, never a floor, because a floor also passes when the reader starts and then dies part-way. WARNING; BLOCKER when the test is the only evidence for a behaviour change.

### 7. Decorator & Wrapper Integrity

When decorator or wrapper class forwards calls to inner dependency:

- Every parameter of decorated method MUST be forwarded — flag any silently dropped.
- When inner method's signature has de-facto convention parameters not declared in interface (e.g. `$index` on `Queue::pop()`), verify decorator forwards them so inner object's behaviour not silently broken.

### 8. State-Machine Reset Placement

When method maintains mutable state accumulating across calls and resets on condition:

- Verify reset fires on correct branch. Resetting on job-found path (early return) when intent is reset only on completion (null/empty path) is BLOCKER — discards state intentionally accumulated.
- Verify every caller path that should seed accumulator does so before it is consumed. Conditional seed (`if empty → seed`) that leaves accumulator stale when non-empty is BLOCKER.

### 9. Utility Method Abstraction Bypass

When method calls sibling method to reuse logic, verify sibling's internal invariants hold for every call sequence caller produces.

- If sibling has its own state machine, check that caller does not drive it into inconsistent state (e.g. pre-registering side-channel entries then consumed out of order).
- Prefer direct computation over indirect state manipulation when sibling's state machine not designed for external driving.

### 10. N+1 Query Regression

When changeset introduces bulk-load (e.g. `where-in`, eager loading) to avoid per-row queries:

- Search entire flow for any remaining call that lazily loads same relation on individual records (e.g. `record.relation` inside loop, or called method that accesses `record.relation` internally).
- Bulk-load that coexists with per-row lazy load of same relation in same pipeline is WARNING — optimization incomplete and N+1 queries still occur.
- Check called methods (not just inline code) — helper like `fromBillingTrip()` may load `billingTrip.trip` even if handler pre-fetches trips separately.

### 11. Primitive Obsession in Commands & Boundaries

When command, query, or controller added or modified:

- Verify constructor parameters use Value Objects when one exists in domain (e.g. `UserId` not `int`, `HotelId` not `int`, `Mailbox[]` not `string[]`).
- Command accepting raw primitive when domain VO exists for that concept is WARNING.

### 12. Hardcoded Configuration Values

When application or domain layer handlers added or modified:

- Flag hardcoded URLs, hostnames, ports, API keys, or environment-dependent strings. These should be injected via constructor + config binding.
- Hardcoded values that vary per environment (dev/staging/prod) are WARNING — they break deployment flexibility and testability.
- Pure domain constants (e.g. mathematical formulas, enum values) are not configuration and should remain inline or as class constants.

### 13. Magic Values — Use Class Constants

When handler, service, or domain class uses literal numbers or strings with domain meaning:

- Flag inline magic numbers (e.g. TTL durations, retry counts, thresholds) and magic strings (e.g. email subjects, status labels) that should be class constants.
- Class constants make intent explicit, enable reuse, and simplify testing.
- Magic value used in more than one place is WARNING. Single-use magic value with non-obvious meaning is INFO.

### 14. Log Level Appropriateness

When log statement added or modified in method called repeatedly (worker loops, per-request handlers, queue consumers, scheduled tasks):

- Verify log level appropriate for call frequency. `info` or higher in hot path that fires every iteration generates high-volume logs and cost.
- Routine "nothing happened" messages (e.g. partition empty, no work found, heartbeat) should be `debug` level — flag `info`+ as WARNING.
- Actionable events (message received, error encountered, retry triggered) appropriate at `info` or higher.

### 15. Return-Type Contraction Safety

When proposing a return-type or parameter-type narrowing (in a review recommendation or the reviewed change):

- Verify every runtime branch — including pass-through, fallback, early-return, and defensive-escape-hatch paths — can produce a value assignable to the proposed type. A narrowing that excludes a legitimate branch is WARNING.
- Grep existing callers and tests for values that would violate the proposed type (e.g. custom middleware passed through unchanged when only interface types are declared).
- If the narrowed type breaks a used runtime path, it is BLOCKER — recommend the broader type with both outcomes documented instead. Deciding that is reading every branch and its callers; when reading cannot settle it, fold the question into the single scoped run §0 allows rather than running here.

### 16. Registration Completeness

When the change adds an artifact (skill, command, agent, hook, tool, migration, config file):

- Verify something asserts the system will **see** it — linked, registered, loaded, discovered — not only that the file exists and its content is correct. A test over the source file plus its manifest is not a registration test.
- Ask directly: if this artifact were never wired up, would the suite stay green? If yes, WARNING.
- For a new **tool** entry (a `*.mcp.sh`), registration is more than the file: it must answer `mcp-meta`, be named in the always-loaded tool-preference table (a routing test enforces this), and — when it runs a mutating command — respect the approval boundary its skill defines, since exposing that command to every agent over MCP bypasses the gate. A mutating tool exposed without that boundary is BLOCKER.

### 17. Hand-Maintained Coverage Lists

When a test iterates a hard-coded set — module names, file names, case tables:

- Verify the change appears in that set. If it does not, the assertion never ran and the artifact is unverified while the suite is green.
- Flag the pattern itself: a literal list that must be edited with every addition is a latent blind spot. Prefer one derived from the tree — WARNING on the pattern, not only on the omission.

### 18. Claims About Existing Mechanisms

When the diff states a fact about how an existing mechanism behaves — "it prunes", "every module does X", "the range is 10–40":

- Verify each claim against the source, or by running it. A plausible sentence in a document is a factual assertion, and unverified it becomes the next reader's wrong belief.
- A count, a range, or a "every/all" quantifier is the highest-risk form: it is cheap to check and easy to get wrong.
- A **negative or complete** claim — "only these routes are public", "nothing else reads it" — needs the full set enumerated (the route table, the registry, every call site), not a spot-check. A refutation that holds only while a dependency is healthy names that condition instead of closing the finding.
- When the claim describes a **shape the caller parses** — a response format, an output layout, an exit-code meaning — the full set is every return path of the producing function, not the happy one. Verify the format the code actually emits on its timeout, validation, empty and fallback paths too: a shape documented for the completed call and silently different on an error path ships a caller that misparses exactly the case it was documented for.
- When a change **retires** a claim — a mechanism it documents now behaves differently, or no longer exists — the diff's own line is not the scope: search the repository for the claim's wording and for the mechanism's name, and correct every occurrence, including pages and sections the diff never touched. A correction that lands in one paragraph while sibling files still teach the old behaviour gives the reader two answers, and the stale copy is the one they are more likely to find.
- An unverified claim about existing behaviour is WARNING; one that a reader would act on is BLOCKER.

### 19. Unverifiable Claims

When a claim cannot be established from the repository at all:

- The finding is the claim itself. Recommend deleting it rather than hedging it — a softened unverifiable claim still misleads.
- WARNING; BLOCKER when a reader would make a decision on it.

### 20. Exit-Status Semantics

When the diff reads a command's status to decide something:

- Enumerate the meaning of every code it can return, including the ones that mean "no answer" and "not applicable here".
- Check that no code is silently mapped to success or failure. An inverted mapping is BLOCKER when the decision it drives is destructive or irreversible.
- When a command is used as a **probe** — "is this present?", "does it exist?" — verify what it does in the absent case. Many resolvers exit `FATAL` rather than printing nothing, so "empty output means absent" inverts on the ordinary first run; require the list/query form that reports absence instead. WARNING.
- When the status comes from a **pipeline**, it is the last stage's status, and the stages before it can fail silently: `out=$(cmd | jq … | sed …)` succeeds whenever `sed` succeeds — including when `jq` printed nothing on an error. A guard on that value then reads "absent" for "the lookup broke", which is the state it exists to refuse. Require each stage whose failure matters to be its own assignment whose status is tested, or `pipefail` set before the pipeline. WARNING; BLOCKER when the value gates a destructive or irreversible step.

- `pipefail` makes a **failed stage** visible; it does not make a pipeline's boolean answer trustworthy, because a consumer that stops early is what breaks the producer. `grep -q`, `head -n1` and any reader that exits at the first hit close the pipe, the producer dies of SIGPIPE, and `pipefail` reports 141 for a pipeline that _found_ what it was looking for. `if cmd | grep -q …` then reads a match as "no match" and the branch it guards silently does not run. Require the pipe removed (`grep -q … <<<"$var"`, where the herestring writes to a file instead of a pipe), the consumer to read to the end, or the status taken from a stage whose early exit cannot happen. The failure is size-dependent — it survives testing on small input and appears on real data. WARNING; BLOCKER when the inverted answer skips a destructive or irreversible step.

### 21. Working-Directory Scope

When a command inspects or acts on a target the text has just resolved:

- Verify every call is scoped to that target — a `-C`/`--directory` equivalent, or an explicit path — not to wherever the process happens to run.
- An unscoped call answers about a different thing and usually still exits 0, so the failure is silent.
- A **repository** is a target too: `gh`, `git`, and tools taking `--project`/`--repo` resolve it from the working directory when no flag names one, so a procedure that runs from one repository and acts on another answers about the wrong one.
- A default directory written as a literal (`./.agents/…`) is the same defect where the project configures it — require the configured value, not the convention.
- A resolved **path value** is a target too: require it absolute, or re-resolved where it is used. A relative one resolves against whatever directory was current when it was produced, so a `cd` in between silently stops it resolving — and the consumer reports "not found" about a path that was found.
- WARNING; BLOCKER when what it acts on is production or irreversible.

### 22. Procedure Described as Enforcement

When the text describes a control — a gate, a check, a guard:

- Distinguish what a document instructs from what the platform guarantees. A procedural control described as enforced is worse than one described honestly, because the reader stops checking.
- An executable block **is** the procedure, not an illustration of it: when the prose promises a step — a plan preview, a verification, a confirmation — the block must contain it, and every step the block runs must be one the prose describes. Read the whole block, not the sentence that cites it.
- WARNING.

### 23. Second-Order Damage While Fixing

When the change is itself a fix, or when a later round of the same review answers earlier findings:

- Re-read the whole section around each edit, not just the edited sentence: an anchor can be dropped, a hazard the same file warns about can be reintroduced a few lines later, and counts go stale.
- Re-verify each applied fix against its own finding before closing it — a replacement that silently matched nothing looks exactly like a successful edit.
- Re-read the file's prohibitions, not only its requirements: a rule the change adds can contradict a MUST NOT a few lines away — each half correct alone, impossible together.
- WARNING; BLOCKER when the earlier round already reported the finding resolved.

### 24. Decision Tables and Retry Paths Cover Every Reachable State

When the change documents a choice — a table, an if/else procedure, a resume or retry step:

- List the states the document itself names, then check each has a row or a branch: present/absent, local/remote only, open/merged/closed, first run/rerun, declined/abandoned. A state named elsewhere in the same section but missing from the table is a finding.
- Check no unconditional step follows the table: "reuse the existing branch" in the table plus "create the branch" below it fails on the very case the table handles.
- Check the first run is a row, not an error path — the ordinary case must be the one the procedure was written for.
- WARNING; BLOCKER when the missing state makes the documented procedure fail or act on the wrong target.

### 25. A Conditional Gate Defines Its Term

When a step or check is gated on a word — "a review loop ran", "the work is landed", "finished":

- Require the term defined where the condition is introduced, and its lookalike excluded by name. The same session usually has a near-miss the reader will substitute: our own pre-pull-request review pass is not a pull-request review loop.
- Check every restatement of the gate uses the defined term; a paraphrase in a sibling file reads as a second, looser gate.
- WARNING; BLOCKER when the looser reading makes the step run where it cannot work.

### 26. A Staged Change Is Safe in Every Intermediate State

When the change lands in more than one step — a migration between systems, a mode switch on a running deployment, a rename spread across releases, or a step an operator runs by hand:

- Enumerate the states the system passes through, not only the final one, and require each to be correct rather than merely reachable. A reference that becomes meaningful only after a later step is a live fault until that step runs.
- Assume the steps run out of order, or that one is never taken. The single ordering that works is not the one to verify.
- Scrutinise every intermediate state where a name is unqualified, a default applies, or a value is resolved by fallback: a bare name resolves to wherever the fallback points, which is rarely the intended target.
- When the rollout depends on a manual step, the change must be safe if that step is skipped entirely.
- BLOCKER when an intermediate state would serve the wrong artefact or take the deployment down.

### 27. A Fixed Value Is Fixed Everywhere It Is Repeated

When the change corrects a literal — a version, an image tag, an extension pin, a port, a timeout, a mode flag — that is also carried by sibling configuration:

- Search every file type for the old literal and list the occurrences before calling the fix complete: workflows, Dockerfiles, compose files, env files, scripts and docs.
- Fix each occurrence, or state explicitly why one is deliberately left. A sibling still carrying the old value is the same defect, unfixed.
- Never assume a second file inherits the first: files that look parallel usually hold their own copy.
- WARNING; BLOCKER when the un-updated copy runs in CI or production.

### 28. A Composed Skill's Terminal Phase Runs Exactly Once

When a change composes skills, commands or procedures that each end in a terminal phase — squash, hand-over, publish, merge:

- List every unit the composition invokes and name its terminal phase. Then show where that phase runs in the composition, and confirm it runs **once**. A command that says "run the loop" and then adds its own squash step invokes the loop's finish **and** performs one, so the history is rewritten twice and the operator approves it twice.
- A composition that needs a unit's cycle but not its finish must bound the invocation explicitly ("drive its loop and gate, then stop before its finish"), or own the finish and say so. An unbounded "run X" hands the terminal phase to X silently.
- Check the read-only sibling too: a unit whose finish publishes must not be invoked for a step that only inspects.
- WARNING; BLOCKER when the duplicate terminal phase rewrites published history or repeats an irreversible action.

### 29. A Pointer to an Owner Resolves

When text assigns a behaviour to another document — "the loop owns the push", "the adapter carries the wait", "the workflow squashes the fixups":

- Open the named document and verify the behaviour is **defined there**, as a step or a stated rule, not merely named. A pointer to a rule that does not exist leaves the behaviour unowned: every reader follows the pointer and finds nothing, and nothing in the file that assigns it ever performs it.
- Check the pointer's direction when the behaviour moves: the new home names it, and the old home no longer claims it. Two documents each saying the other owns it is the same defect with both ends missing.
- The failure is silent when the unowned action is one of a sequence — the push, the re-request, the gate — because the procedure still reads as complete.
- WARNING; BLOCKER when the procedure cannot work at all without the unowned action.

### 30. Every Rendering of a Command Carries the Same Facts

When a change adds information to what a command reports — a warning, a consequence, a count, a reason:

- Read the branches that produce the command's other renderings: a machine-readable mode (`--json`), a quiet mode, a digest, a summary line. A fact added to the prose output alone is invisible to every caller that parses another one, and nothing fails: both paths still succeed.
- Require each rendering to carry the fact, or the text to say why that mode is deliberately excluded. The machine-readable mode is the one automation acts on — a consequence printed only to a human is a consequence no automated caller can weigh.
- The mirror case counts too: a field added to the machine rendering with no human counterpart leaves the operator unable to see what the caller now depends on.
- A fact that changes a decision must also reach whatever summary the caller consults instead of the output — a verdict line, an exit code, a digest — because that is what the next step reads.
- WARNING; BLOCKER when the omitted rendering is the one an automated or destructive path acts on.

### 31. A Shared Mutable Artefact Has One Writer at a Time

When a change introduces, or relies on, state written by more than one process — a shared config or ignore file, a cache, a lock, a ledger, a counter — the reads and writes interleave, and a single-run test exercises none of them:

- Name the artefact, every writer, and whether each write is a **whole-file rewrite** from a snapshot. A rewrite from a snapshot loses the other writer's entry whenever the windows overlap; a read-modify-write that merges is only safe if the read and the write happen under the same exclusion.
- Treat "documented as a known lost update" as **not a resolution** when serialisation is expressible: documenting a race hands the loss to the operator, and the document goes stale the moment someone fixes the code without revisiting it. A lost update that leaves state the tool cannot recover — a file that blocks a later cleanup, a record no path repairs — is BLOCKER.
- Judge the lock protocol on its own failure paths, not on its happy path. A lock that **writes unlocked when acquisition times out** is not a lock: the fallback re-admits the race it exists to prevent, so require a wait, a bounded failure, or a reclaim — never a silent bypass.
- Require acquisition and ownership to be **one atomic step**, with the owner recorded by the same operation. A guard that creates the lock and then stamps it leaves a window where a holder is indistinguishable from a crash, and every rule downstream — reclaim, wait, fail — has to guess.
- Require a reclaim rule that **cannot evict a live holder**: the staleness source is a timestamp written _after_ acquisition (never computed before a long wait), the takeover window is sized against the real critical section, and an unreadable owner record resolves to one named outcome rather than silence.
- Check that the wait is bounded and that the bounded outcome is stated — and that the bound is short enough not to wedge an ordinary run, long enough not to fire on a slow machine.
- Confirm the documentation describes the protocol that shipped: text claiming a run "can lose an entry" after serialisation, or naming a recovery the code no longer needs, misleads the operator into a repair that does nothing.
- Require two tests, not zero: one that pins the reclaim path and one showing a live holder is waited for. A concurrency test cannot force the race, so check that it at least pins the decision each path makes.
- WARNING; BLOCKER when the lost update is silent, permanent, or blocks a documented recovery path.

### 32. A Resolved Dependency Is Resolved Everywhere It Is Used

When the change introduces or alters how an external tool, binary, client or endpoint is obtained — a resolver, a pinned path, a base URL, a configured directory — the other uses of that dependency in the same module do not inherit it:

- Grep the bare form — the executable's name, `command -v <tool>`, the old constant or URL — across every file the module ships, and list the remaining call sites before calling the fix complete. A call that still asks the environment keeps the old failure everywhere the resolution was added to fix it.
- Check the failure shape of each bypass: a call that swallows its error (`|| true`, `2>/dev/null`, a discarded exit status) makes the skip silent, which is usually why it survives a review — the happy path where the tool happens to be on `PATH` passes.
- Require a test that exercises the bypassing path in the resolving state (the tool reachable only through the new resolution), not only the state where the two agree.
- WARNING; BLOCKER when the bypassing call is the one the change exists to fix, or when its failure is silent.

### 33. A Published Artefact Is Replaced, Never Rewritten in Place

When a change makes a generated file the thing another process reads — an index, a cache, a manifest, a compiled artefact — check how it reaches that path, because the tool that writes it usually does not publish safely:

- Name the write call and its destination. A tool given the live path directly frequently **truncates it before writing** (streamed JSON, a lock-and-rewrite, `>`), so a reader that arrives mid-write sees a truncated file and a writer killed mid-write leaves one. Require the write to go to a sibling and be **renamed** into place only on success, with every failure path removing the sibling.
- Name every writer of that artefact and the sibling each one writes. Two writers sharing one sibling path race even though the rename itself is atomic; require either one exclusion around all of them (the same lock, held by the same process that writes) or a per-writer name — the protocol itself is check 31's. A helper extracted for several call sites must not assume its callers already coordinate: check each caller's locking, and say which one does not take it.
- Check what a pre-existing file at the sibling path does: a copy, redirect or engine `-o` **follows a symlink** there, so a write can escape to a file the destination never named. Require the sibling to be removed or created exclusively before it is written, never reused blind.
- Check the sibling's lifetime. A fixed name is self-cleaning only while the writers are serialised (the next run truncates it); a per-process name never blocks a concurrent run but accumulates one file per killed build. Require the choice to be stated and its premise — the lock, or the cleanup — to be true in the code.
- Confirm the healing path: a damaged artefact must be recognised as damaged, not merely present. A validity check that accepts any parseable file vouches for an empty or foreign one, so require the shape and provenance a rebuild depends on.
- WARNING; BLOCKER when another process reads the artefact during the window, or when the write can land outside the destination.

### 34. A Test Double Satisfies the Contract It Replaces

When a change adds or edits a stub, fake or mock — of a binary, an HTTP client, an engine — the double is now the specification the test runs against, and a double that misreads its input makes the test pass over a path production never takes:

- List the arguments the production code passes to the stubbed call, then read how the stub reads them. A loop that shifts through `"$@"` and then reads `"$2"` sees an empty value; a `-o`/`--output` flag read by position breaks the moment the argument order changes. Require the stub to capture each value it needs in the branch that matches it, and to write the path it was actually given.
- When the production code validates the artefact after the call — parses it, checks its shape, resolves a path it records — the stub must emit something that passes that validation. A stub that writes nothing, or writes a payload the validator rejects, silently tests a failure path while the test's name claims success.
- When the production code publishes, renames or moves the artefact, the stub must produce it at the path the code will move, or the row under test never completes and the assertion is about the double, not the behaviour.
- Check the assertion's target: a test that only counts invocations is satisfied by a stub that models nothing. Where the test's name claims an artefact, a state or a root, require the assertion to read the artefact back.
- WARNING; BLOCKER when that double is the only coverage of the contract.

### 35. A Recovery Path Is Bounded, Re-entrant-Safe and Non-Amplifying

When a change adds a retry, refresh or fallback driven by a failure response — an expired token, a stale credential, a transient status:

- Bound it by a marker carried on the attempt, one replay and never a third, and require that marker to survive the replay so the same attempt cannot retry twice.
- Exclude the recovery request from the recovery, and decide that exclusion by an identity the code **sets**, not by a value the framework normalises — a URL it rewrites, a path it joins, a header spelling it changes. A recovery request that misses its own exclusion re-enters, and when it calls a coalescing helper it awaits the very promise it is inside: the outcome is a hang, not a failed request. A recovery that fails must reject.
- Require one refresh per burst: N concurrent failures share the in-flight refresh, or the recovery multiplies the load that produced the failure — often into the rate limiter that then answers with a different status and hides the cause.
- Check every caller that refreshes directly — a login or bootstrap flow, not only the failure path — goes through the same coalescing helper; an unmarked caller races it and re-opens the amplification.
- Require the property in words the code can be held to: excluded by construction, one refresh in flight, bounded replay.
- WARNING; BLOCKER when the recovery can await its own in-flight operation, or is unbounded.

### 36. A New Rule Reaches Every Site That Participates in It

When the change introduces a rule — which values count, which cases may fail, which input is authoritative — the diff usually lands it at one site and leaves the siblings carrying the old, looser behaviour:

- List every site that participates before calling the change complete: each branch that sets the same outcome flag, each caller of the helper, each entry point the rule must hold at. Grep for the flag or the helper; never read only the hunk.
- Check each site's predicate against the shape the value actually arrives in. A membership test for one whole item against a space-joined list never matches two items, and matches by accident when the list holds exactly one — so require a test with two or more.
- Reject a scope rule that one path honours and a sibling ignores: the command then reports the outcome of whichever path happened to run.
- WARNING; BLOCKER when a remaining site silently keeps the behaviour the rule exists to remove.

### 37. A Destructive Step Frees Before It Takes, and Trusts Only What It Verified

When a change starts, stops, replaces or prunes something that holds shared capacity — a port, a lock, a mount, a slot:

- Order it free-then-take. A process still holding the port a replacement is about to bind makes the replacement fail, and a failed start is usually not retried. Verify the stop precedes the start in every path, including an early return that skips the loop.
- Ask what the authority is when generation failed. A render, build or migration that reports failure while leaving the previous artefact on disk is not a source of truth for destroying state, and must not be replayed as a fresh generation — the previous set is still the correct one.
- Require both branches in tests: the fresh case prunes, and the failed case leaves the running set untouched — neither stopped nor recreated.
- WARNING; BLOCKER when the failed-generation path can stop, restart or delete state the last good artefact still describes.

### 38. A Diagnostic Is Inert, Emitted Once per Fault, and Order-Independent

When a change adds logging, metrics or any other diagnostic on a failure path or a per-item path:

- Require the diagnostic itself to be unable to change the outcome. A log or emit call inside a `catch`, a fallback or a best-effort branch must be wrapped so its own failure neither escapes to the caller nor skips the default value, the fallback return or the cleanup that block exists to perform — a logger that throws is the same hazard as the failure being reported, and a path that did not throw before the change must not throw after it.
- Require one emission per fault, not one per occurrence. A diagnostic on a persistent fault — an unreachable dependency, a broken connection, a provider that was never bound — fires for every item processed, so at queue or request rate it floods the log and buries the signal it exists to give. Guard it with instance or process state, and clear that state only where the fault can genuinely clear.
- Require the guards to be ordered so no fault masks another. A check for a secondary dependency placed after a primary one is unreachable whenever the primary is broken, and the report then names one cause while the system runs with two.
- Verify the tests assert the emission — that the fault warns once, and that a second occurrence does not — rather than only that the happy path stays quiet.
- WARNING; BLOCKER when an unguarded diagnostic can throw into a path that was previously safe, or when a fallback can be prevented by the diagnostic that reports it.

### 39. An Assertion Only the Subject Can Satisfy

When a test asserts a side effect — a log line, a marker file, a counter, a row — verify nothing else in the test can produce the same evidence:

- Name every path in the test that reaches the assertion: the harness (a `timeout`, a retry wrapper, a fixture's teardown, a sibling process, a scheduler), the system under test, and the fixture. An assertion the harness can satisfy passes while the subject does nothing — the harness's own trigger produces the log, the marker or the exit, and the test reports success for behaviour it never exercised.
- Where the harness can manufacture the evidence, require a bound it cannot fake: an elapsed-time window shorter than its own trigger, an ordering assertion, an absence assertion on the trigger path, or a marker only the subject writes and the harness never touches.
- Verify the assertion fails when the subject's behaviour is removed — the cheapest proof. A test whose assertion survives stubbing out the behaviour is asserting the harness, not the change.
- WARNING; BLOCKER when that assertion is the only evidence for the behaviour the change ships.

### 40. A Progress Marker Records What Was Applied, and Advances Only on Success

When a change decides what work is outstanding from a stored position — a marker file, a cursor, a last-processed key, a deployed-commit record — or resumes its own interrupted work:

- Require the marker to exist **before** the first attempt, not as a by-product of success. A first run whose apply fails with no marker behind it has nothing to replay from, and the next run derives its work from the state the failed attempt already reached — losing exactly the work the retry exists to recover.
- Require it to name the unit the work actually covered — the commit applied, the row processed, the object written — not the position the process happens to be at on finishing. Recording "where I am now" claims work that an intervening or concurrent update introduced.
- Advance it only when the whole unit succeeded. A run that applied part of its scope and recorded all of it loses the remainder silently, and a partial invocation — one target of several, one item of a batch — is not the same claim as a full pass.
- Check the consumer of the marker against a value that is no longer in the history (rewritten, pruned, force-pushed): it must neither crash the run nor silently replay everything.
- WARNING; BLOCKER when a failed or partial run advances the marker past work it did not do.

### 41. A Selector Matches Exactly What Its Action Handles

When a change routes work by a selector — a path filter, a glob, a label match, a pattern that chooses which action runs:

- Require the selector's coverage to **equal** the action's. Wider, and a change selects a target that does not handle it: the run goes green and the work never happens. Narrower, and the change selects nothing: the same silent gap from the other side. Enumerate the files or cases each side covers and diff the two lists; reading the pattern is how this defect survives review.
- Check a directory-wide selector against an action that applies a named subset — the ordinary shape of the defect, because the directory grows and the action's list does not.
- Check deletions. A selector built from a changed-path list sees removed paths too, and an apply-only mechanism cannot remove what the source no longer carries. Require the removal to be applied, or reported.
- Require whatever the selector matches and no action covers to be surfaced to the operator, not swallowed — the report is what turns a silent gap into a decision.
- WARNING; BLOCKER when the silent case is one the merge depends on for its effect.

### 42. A Credential Does Not Outlive Its Step, and Derived Content Never Reaches a Command

When a change handles a secret, or builds a command from content the repository now carries:

- A credential written to disk for one step stays readable by every later step, including third-party actions and anything they import. Require it to be removed by a step that runs unconditionally before the next unrelated step — a notifier, an uploader, a cache save — rather than at the end of the happy path, which a failure skips.
- Values that come from merged content — a version parsed out of a makefile or manifest, a branch or path name, a changelog line — are attacker-controlled the moment a merge can change them, whatever the repository's current trust. Require them validated against the exact shape they must hold, or passed as an argument that cannot be re-split, before they are interpolated into a shell string — especially one that runs on another host or at elevated privilege.
- Prefer an allowlist with a strict pattern over quoting or escaping: a value that is not a version, a name or a path should not reach the command at all. Quoting fixes today's payload, the pattern fixes the class.
- Check both directions of the boundary: what leaves the runner, and what the credential can still reach once the step that needed it has finished.
- WARNING; BLOCKER when either crosses into a privileged context — a remote shell, an elevated runner, a deployment host.

### 43. A Predicate Rejects the Neighbours of Its Happy Case

When a change selects a candidate — a binary, a file, a directory, a matching entry — with an existence or type test:

- Enumerate what the test accepts besides the intended kind, and reject the realistic neighbours. `-x`, and any executable-bit check, is true for a **directory**, because its execute bit means searchable; `-f` is true for a file that is not executable; a name pattern matches names it was never meant to. A predicate that accepts a neighbour returns it as the answer and fails only where the value is used, so the error names the consumer instead of the selection.
- Pair the tests the kind requires — a file **and** executable for an executable file — so a symlink to a real binary still passes while a directory or a fifo does not.
- Require a test per rejected neighbour: a fixture that is a directory, a non-executable file, or a near-miss name, asserting the predicate falls through to the next candidate rather than returning it.
- WARNING; BLOCKER when the accepted neighbour is a path the code then executes, deletes or writes through.

## Recurring issue types

Check the changeset against these issue types distilled from past reviews. Report a finding when one applies, even if the code "works" in the happy path. Each type names the check and the expected property.

### Generic

Issue types that apply regardless of technology stack.

1. **TOCTOU / concurrent modification** — after an external/network call, **re-read (with lock) and verify the input still matches** before persisting; never write a stale model captured before the call.
   - **A transition between two writers is claimed, not checked.** Where a write can race another writer of the same record, a read followed by a save loses whichever writer lands second. Require the transition as one conditional write (`UPDATE … WHERE <expected state>`, zero rows meaning the claim was lost) or a row lock both writers take, and require the losing path to abandon its work rather than overwrite the winner's.
   - **The race test must come from another session.** A test that changes the record on the same connection — or inside the test's own transaction — proves the branch runs, not that the guard holds: it passes against a read-then-write implementation too. Require a second connection for the competing write, or a direct check of the store's snapshot-versus-locking-read semantics, and ask which one the test does.
2. **Security/availability invariants for config-like entities** — an entity must not be routable/usable before it is fully valid; when old credentials are kept during a migration, block routing if the **security context changed**; represent "ready" as persisted derived state, not just an `enabled` flag; clearing valid fields must not take a working system offline.
3. **Migration correctness** — `down()` must restore the **exact prior schema** (including nullability/index changes); run precondition checks **before destructive operations** (MySQL DDL commits per statement); document intentional asymmetry.
   - **A configuration migration moves the value; it does not delete the key.** The retired setting's value is copied onto the replacement in **both** boolean directions: `false` is an explicit choice wherever a wider scope can be inherited — a global default a project overrode — so dropping it silently flips that scope's behaviour. Move the value only where the config names the replacement nowhere; an explicit new key is the operator's own choice and is never overwritten.
   - **The down half runs the previous release's code, so it must restore the retired key from the new one.** The old code reads the old spelling, and a skipped down half drops exactly what the up half moved; a down that writes a fixed default instead of the migrated value is the same defect one level down. Check both directions over every file the migration touches, project and per-consumer configs included, and require a test that starts from an overridden value.
4. **API contract round-trip** — every field required by a request must appear in the response representation (clients cannot round-trip otherwise); computed flags must handle **null vs empty** explicitly; cover with response tests.
5. **Documentation must match implementation** — verify docs against the code: failure semantics (what retries vs fails immediately), external endpoint formats (official, not remembered), configuration behaviour. A doc that contradicts the code is a finding.
   - Code comments and docblocks are docs too: a docblock that contradicts the implementation (e.g. says OPTIONS is included while the code removes it), or a **duplicated stale docblock** left behind an edit, is a finding.
   - When the change alters **when a setting is honoured**, the prose describing that setting is part of the change: a sentence that stays true of the library yet false of the configuration it sits in — an empty list still allows every caller, while the new gate makes the list mandatory — misleads the next operator even though no clause in it is factually wrong.
   - An **amendment banner is not an amendment**: when a note or doc supersedes an earlier instruction, mark the retired instruction in the paragraph it governs — or remove it. A banner above a paragraph that still tells the reader to do the old thing is a finding; the reader follows the paragraph, not the banner.
   - **A documented config key is checked against every emitter of it**: when the change shows or instructs a setting, find the code that writes that setting and verify the spelling per variant (one adapter per harness, mode or version). A doc that shows only one variant's key, or an instruction that names a key the variant does not use, leaves the setting untouched in the other variants — a finding even when the same file explains the distinction a paragraph earlier.
   - **When the change alters a mechanism, re-read every sentence that describes it** — another paragraph of the same page, a sibling page, a table row — not only the lines the change touched. A stale claim left standing in the same document is the defect, and the diff hides it by construction: the edited paragraph is checked and its neighbour is not. Grep the document for the mechanism's name and read each hit.
   - **A tool's discovery metadata is documentation too**: the description a harness reads to advertise the tool (a frontmatter or header block, an `mcp-meta` payload, a manifest entry). It sits above the edited code and outside the diff, so it is the part of the file a mechanism change leaves behind — re-read it against what the tool now does, and a stale default, flag list or capability claim in it is the finding.
   - **A stated limit names the value it bounds, not the one it was derived from**: when the change documents a cap — a bucket ceiling, a page size, a timeout, a retry count — say which derived figure is limited and whether the underlying observations are recorded in full. "Anything slower still clamps" reads as clamping the measurement itself, so a reader who needs the raw value concludes it is unavailable and goes looking elsewhere; the sentence is true of the percentile and false of the data, which is the failure this check exists for.
   - **A prohibition is verified in the code that enforces it.** When the change adds or leans on a `MUST` / `MUST NOT` in instruction text — an agent skill, a rule file, a spec — name the code path that enforces it and check that path exists. Instruction text forbidding something the script allows is a finding on the script: the prose reads as a guarantee, and the only thing standing between a caller and the forbidden action is a sentence it may never have loaded. A rule that genuinely has no code behind it is stated as such where it is written, so a reader can tell a guard from an appeal.
   - **A new instruction is read against the ones beside it**: when the change adds a rule to a file that directs behaviour — an agent profile, a skill, a checklist, a runbook — check it against the section's preamble and the rules immediately around it. A rule that reverses what the paragraph above asserts (a state declared invalid beside a preamble describing it as normal), restates a limit the preamble already sets, or names a state the neighbouring rule says cannot occur is a finding, even though every sentence is true on its own. The reader follows the section as a whole, and the contradiction lands on whichever half it reads last.
6. **Architecture/design smells** — ports named by domain/area (not by implementation); API inputs reduced to what cannot be derived; no duplicated output or duplicated invariants (single source of truth); queries/logic in intent-named private methods; **compare values before mutating** them; check mutation order (comparing post-mutation values is always equal).
7. **Atomic commit structure** — one logical change per commit; migration-only commits; related cleanup grouped with its change; unrelated changes not bundled.
8. **Configuration & rollout** — only non-default config values should be specified (do not replicate package defaults); env switches/flags must be safe for fresh environments (provisioning must be part of the rollout, or the switch stays off).
9. **Per-request performance** — request-path code must not do work proportional to a global structure per request:
   - Do not scan the full route collection (hundreds of routes × regex) per fallback/404 request — use the framework's compiled matcher.
   - Keep synchronous waits (e.g. Kafka `flush()`, external calls) short for request-path observers/loops; a 10s per-call stall on outage exhausts workers. Long delivery/retry windows belong in a background/outbox path, and the config comment must state which is which.
10. **Deployment/queue rollout compatibility** — deleting a queued job class breaks payloads already waiting/retrying in the queue (they must unserialize the old FQCN): keep a **compatibility shim** class delegating to the new implementation until the queue retention window elapses (note the removal date in the class), or document an explicit drain/migration rollout.
11. **Concurrent-race recovery guards the actual failing operation** — when code catches a DB constraint violation (e.g. MySQL 1062 unique-key) to recover a concurrent race (re-fetch instead of failing):
    - Verify the guarded call is where the exception is actually thrown. In Eloquent, `Model::new()` builds an **unsaved** model — the insert happens at `save()`, so a try/catch around a repository `create()` only works if that method persists before returning. A recovery wrapped around a non-persisting "create" is dead code: the losing request still surfaces an uncaught `QueryException`.
    - Check the recovery path: after catching the violation, re-fetch the row and continue idempotently (both racing requests succeed), or map to the intended domain exception.
12. **Bootstrap path for newly-gated admin capabilities** — when a new privilege flag/role (defaulting to false) gates an admin or CRUD capability:
    - Verify an operator bootstrap path exists (CLI command, seed/backfill of known accounts, or documented deployment step). A flag that ships false for every existing user and gates the only API that can create initial state (e.g. the first SAML config) locks out the first admin.
    - Do not rely on a migration backfill unless it can name the trusted accounts; an explicit CLI command is the safe default.
13. **Declared interface vs the consumer's parser** — when the change adds a schema, manifest, tool descriptor or protocol message that another component reads:
    - Read the consumer's parser and verify it can express **everything the declaration advertises**. A property the consumer drops, or a shape it reads as empty, is the finding even though each side looks correct alone — the feature works from one entry point and silently fails from the other.
    - A declaration is not a contract until something enforces it: check that a test or validator fails when the two drift, because this class of mismatch passes every happy-path test.
    - **Ask what the validator proves, not what it mentions.** A check that probes the artifact for tokens it must contain passes every artifact that contains them in the wrong place: the value set on one branch and not the other, the guard applied to one half, the clause that can move without the check noticing. Require the assertion to be structural — compare the artifact against the shape it must have, or parse it — and require the check itself to be mutation-tested: take a copy, introduce each defect the check claims to catch, and watch it fail. A validation that cannot be made to fail is not a validation.
    - WARNING; BLOCKER when the dropped value makes the feature unusable through its advertised interface.
14. **External list and event reads: paginate, filter, bound by revision** — when the change reads a remote list, timeline or event log to decide something:
    - **Paginate**, and filter to the subject (the bot, user or type meant) rather than taking the last entry — a mixed, multi-page response lets an unrelated entry end the logic or hides the one that matters.
    - **Bound by the current revision**: an append-only history keeps old answers forever, so "an entry exists" is not "the current state is answered". Compare against the current head/version, or track a cursor taken before the action.
    - Distinguish "the call failed" from "the answer was empty": a failure mapped to empty looks like a settled result and turns into a timeout or a silent skip.
    - **Push the filter into the query.** A predicate applied client-side after a bounded page (the newest N) silently drops a match that exists beyond the bound; filter upstream, or paginate until the match is found. When the upstream filter needs a canonical value — a full SHA, a resolved id — resolve it first: the short form matches nothing, and that empty answer reads as "no such record".
    - **An existence probe is a paginated read too.** "Is this already there?" answered from page one turns an item that sits beyond it into a duplicate create — and the API's own duplicate rejection, or the retry it provokes, then reads as the caller's bug rather than the lookup's. Walk the pages before deciding, cap the walk so it terminates, and let an unreadable page mean "unknown" rather than aborting a flow that used to succeed. Require the fixture to place the item on a later page: a single-page fixture passes against both implementations and is no evidence at all.
    - WARNING; BLOCKER when the read drives an irreversible action or a gate.
15. **A hand-written guard enforces the whole contract, not one token of it** — when the change validates an identifier, name or path segment itself (rather than through a framework validator):
    - Derive the contract from what the code does with the value — a filename, a namespace key, a URL segment, a user-visible id — then check the guard against every form that contract forbids: empty, whitespace, the separator alone, a trailing delimiter. A prefix or presence test that admits an empty remainder (`foo:`, `foo: bar`) passes every happy path and ships a malformed identifier into the place the guard was added to protect.
    - Require a test per rejected form. A guard whose rejection cases are untested is a comment, and the malformed value only surfaces in the artifact.
    - WARNING; BLOCKER when the value reaches the filesystem, an external namespace, or a user-visible identifier.
16. **A persisted record is consulted as a value, not as its own metadata** — when the change reads a sidecar or record file another step wrote (a stored path, id, version or flag): verify the reader validates **what it read**. An execute-bit test aimed at the record file inspects the container, not the value it holds — a record written as a scalar path with ordinary permissions fails that test permanently and rejects the correct value, so read the contents and validate the resolved value instead. Metadata checks that constrain the record itself, such as size bounds or freshness, are legitimate; they still never stand in for validating the stored value. Check the other direction too: a producer writing an unstructured scalar while the consumer parses a structured document, or one that omits the trailing newline the consumer requires, is the same defect seen from the write side. WARNING; BLOCKER when the miss silently routes the caller to a fallback that changes behaviour — a reinstall, a re-resolve, or a degraded mode that hides the correct value.
17. **A test fixture reproduces the production artifact's real shape** — when a test builds the input a production path consumes (a record file, a config, a generated fixture, a captured payload): compare the fixture against the producer for the properties the code depends on — permissions, encoding, format, and the type each value carries — substituting stable test values for environment-specific ones such as temp paths, timestamps and versions. A fixture **more permissive than reality** — an execute bit set on a file the producer writes with ordinary permissions, a hand-built mapping where the runtime passes a model object — hides exactly the defect the test exists to catch, and keeps the suite green while the real path is broken. Ask what the test would do if the fixture carried production's shape and access semantics: when the answer is "fail", the fixture is the defect. Reserve literal-content equality for deterministic records. Check the fixture's **controls** as well as its content: a knob that cannot express a state the test names — an empty value a `${VAR:-default}` expansion silently turns into the default, a flag with two positions for a three-state input — makes the test a second copy of its neighbour, asserting a different case than the one its name claims while passing either way. Check the double's **declared type** as well as its values: a widened input type — `Partial<HostPayload>`, `any`, or a cast — erases requiredness the producer enforces, so the double can emit a shape reality never produces while every assertion still passes; tie the double and its emitter to the producer's own type. WARNING; BLOCKER when the test is the only evidence for a behaviour change.
18. **Documentation and runbooks issue only scoped, reversible commands** — when the change adds or edits documentation, a learning note, or a runbook containing shell commands:
    - **Destructive commands need a scope and a way back** — `migrate:fresh`, `DROP`, `rm -rf`, or `--force` against state the reader may not be able to recreate must say what it destroys and when it is safe: a disposable database, a backup, or a schema-preserving alternative. A command that is safe in a throwaway container is not safe when the same page hands it to a developer against a shared volume.
    - **Permission widening is a security change** — `chmod -R 777` and `a+rwx` on a host bind mount expose every file under it to every local user. Prefer restoring ownership to the configured UID/GID and keeping owner/group modes; check what the change exposes, not only that it unblocks the run.
    - WARNING; BLOCKER when the command destroys data the reader cannot recreate or widens access on a shared host path.
19. **A narrowed allowlist admits every host the configuration itself declares** — when the change restricts which origins, hosts, addresses or identifiers may reach something (CORS origins, an IP allowlist, an authentication pattern, a redirect list):
    - Enumerate every value the configuration declares legitimate — the URL another config key defaults to, the hosts the deployment manifests route, the addresses an environment template ships — and test the new rule against each one. A rule that drops one is a finding: the configuration now contradicts itself, and the dropped host fails closed in production while every test that builds its own value passes.
    - Ask the inverse question the tightening invites: after this change, can the product's own declared entry point still reach what it is meant to reach? A rule narrower than the product's own published URLs is not hardening, it is an outage carrying a security rationale.
    - WARNING; BLOCKER when the dropped host is the one the deployment tells clients to use.
20. **A cached build artifact is invalidated when its inputs change** — when the change alters what a cached artifact is built from (an image's Dockerfile, extension or runtime versions, a lockfile, a toolchain pin) and something reuses that artifact by name — a build step that skips when the tag exists, a compose file pinned to a tag, a cache key, a prebuilt binary path:
    - Verify the name or key changes with the inputs: a version in the tag, a content hash in the cache key, or an explicit rebuild step. A skip-if-exists guard keyed on a name the change leaves untouched keeps serving the old artifact to every environment that already built it.
    - Ask what an **existing** environment does after pulling the change, not only a fresh one: the stale artifact meets the new requirements (an exact extension pin, a new runtime version) and fails, while CI and fresh checkouts, which always build from scratch, stay green.
    - WARNING; BLOCKER when the stale artifact cannot satisfy a requirement the same change introduces.
21. **A request parameter is validated, not coerced** — when the change reads a scalar from request input (query string, form, header) and converts it to a typed value (an integer limit, a page size, a boolean flag, an enum):
    - Verify the conversion rejects malformed input instead of casting it. A cast accepts what validation would refuse: a leading-digit string becomes its prefix (`3abc` → 3), an array becomes 1, an empty string becomes 0. Framework input helpers often cast by default — read the helper's implementation in the installed version rather than trusting its name.
    - Check that every malformed, missing and out-of-range value lands on the documented fallback or a 4xx, and that a test covers at least one non-numeric and one array input, not only the absent and valid cases.
    - WARNING; BLOCKER when the coerced value bounds a query or a resource (a limit of 0 or an unbounded page size).
22. **A skip decision is a record of completed work, and only a success may write it** — when the change lets a later run skip work because an earlier run "already did it" (a start/up probe, a done marker, a cache of a side effect, a resume checkpoint):
    - Clear the record **before** the attempt begins, not only on a failure the code anticipates: an abort in the middle — a failed step, a trap, a crash — otherwise leaves the previous success standing, and the next run skips the work this one did not finish.
    - Treat a tolerated failure as a failure for the record. A delegated script that logs a warning and exits 0 did not complete its work, so the marker must not be written on its behalf.
    - Require the record to encode the **state** it vouches for, not just the fact that a run happened: the services or artifacts it claims are running, and any configuration-derived input the work's effect depends on. When one is gone or has changed, the marker is stale and the work must run again — #20 applied to a decision record instead of a build artifact.
    - Read the skip branch's scope against the full work it bypasses, including work delegated to another script: a condition that only observes one part of it (the compose services, the last marker) permits the skip while the rest never runs.
    - Apply the same rule to a **per-subject** record — a set or map of already-handled ids, keys or messages, not a run-level marker. A subject judged to need no action may be recorded at once; one whose action **failed** must stay out of the set, or a single transient failure silences that subject permanently while the handler catches the error and every later pass returns early at the dedupe test. Require a test in which the effect throws once and succeeds on the next pass, asserting it ran again.
    - WARNING; BLOCKER when a stale record lets a required service, migration or reconciliation step be skipped.
23. **A side effect reachable from two recovery paths runs at most once** — when the change adds a fallback that performs the same effect an earlier step may already have performed (a heal after a reconcile, a retry after a repair, a second migration pass, a re-deploy):
    - Enumerate every path in the run that can perform the effect, **including the ones the change did not add**, and check the second cannot fire after the first has. Two branches that each rebuild, recreate or migrate the same target are a finding even when each is correct alone: the pair turns one intended action into two on shared infrastructure.
    - Require the run to **record that the effect was attempted** and consult that record, rather than re-deriving it from the state it just mutated. The state the first path changed is the input the second path misreads — the target the first path just recreated is briefly not yet running, which is precisely what the second path reads as "still broken".
    - Decide which branch owns the decision and gate the other on the record: the intended outcome is one action, one verification and a report, not two attempts at the same target.
    - WARNING; BLOCKER when the effect touches shared infrastructure or destroys work — a force-recreate, a deploy, a destructive migration, a data rewrite.
24. **A lookup that returns the first match is verified against a document holding several** — when the change adds a helper that locates a section, entry, row or span in a text or markup file, and a guard or check is then built on it:

- Ask how many matches the input can hold, and verify the helper's answer for each. Returning the **first** match reads as correct on a file with one occurrence and silently narrows every rule built on it: the guard validates the first section, leaves the rest unexamined, and reports green. A category that appears three times is two-thirds unguarded.
- Prove the helper discriminates before trusting the guard — one match, no match, several matches — and check that **every** match is reported, not only the first. A guard that passes all three is doing its job; one that answers the same regardless of input is not reading the input at all.
- Apply the same question to the parse boundary: a stop condition that never fires reads the remainder of the file, so a ten-line section reports seventy and clears any minimum-count threshold. Verify the extractor's count on a known section before relying on a guard that counts.
- WARNING; BLOCKER when the guard is the only evidence that the artifact is covered.

25. **A test releases every long-lived resource it starts** — when the change adds or modifies a test that starts a timer, a subscription, a watcher, a server or a background task:

- Require the test to call the disposer before it returns, inside a `finally`. A test that starts a resource and asserts on it without releasing it leaves that resource running into every later test in the same process, and a leaked interval or subscription can keep the run alive after the last assertion.
- Check that the production code **offers** a release path, and that the test uses the same one the runtime does. A test that cannot dispose is evidence the API has no cleanup, which is the real finding.
- A fixture that hands back a disposer and a test that ignores it is the commonest shape of this defect, and it survives review because the test passes and the suite stays green.
- WARNING; BLOCKER when the leaked work reaches shared state — spawning processes, writing files, mutating the fixture other tests read.

26. **Every writer of the same file or state honours the same guard** — when the change adds a guard to one path that writes a shared artifact (a config file, a link farm, a manifest, a lock):

- Enumerate every writer of that artifact and check each applies the same condition. A guard inside a helper while another path writes the same entry directly is a guard bypassed, and a test that exercises only the guarded path cannot see it.
- Check the order the writers run in. A reconciliation pass that runs before the guarded step will write entries the guard would have refused.
- Where a writer matches text — a key, a section header — verify the matcher against the spellings a user's file can legally contain, not only the one the generator emits. A narrow matcher that fails to recognise an existing entry appends a second one, and the parser keeps the last: the user's array is silently replaced.
- WARNING; BLOCKER when the unguarded writer overwrites or discards user data.

27. **A later blanket filter does not defeat an earlier always/never guarantee** — when the change states that one class of item is always (or never) handled, and a later step skips or stages items through a general filter:

- Verify the general filter cannot silently drop the guaranteed item. An "always published" rule followed by a blanket "skip anything ignored" check is two policies in one flow; the exception must be explicit, and a guaranteed item the filter rejects must be reported as an error, not skipped.
- Ask what a conservative filter — an ignore rule, an allowlist, a `check-ignore` probe — does to the guaranteed class, and test that case. A guarantee that holds only while the filter stays permissive is not a guarantee.
- WARNING; BLOCKER when the dropped item is the feature's headline behaviour or leaves user data unhandled.

28. **A reused checkout is validated, never borrowed on trust** — when a procedure reuses an existing worktree, clone or checkout another run may own (a standing-PR branch, a cached build directory, a shared temp tree):

- Require the reuse to prove the checkout is clean and at the fetched tip before writing into it; a dirty or diverged checkout carries another session's staged changes or commits into the new commit. When the proof fails, use a fresh detached worktree or report and stop.
- Check the failure mode the reuse creates: a reaped path git still registers, a branch checked out elsewhere, a worktree that cannot be removed. A fresh detached worktree avoids all three.
- WARNING; BLOCKER when the new commit can include another session's work or lose it.

29. **A generated ref or identifier is unique under concurrency** — when the change generates a branch name, temporary path, lock key or id from a timestamp:

- Verify the generator cannot collide between two runs in the same second. A second-resolution timestamp alone is not unique; add a session nonce (a PID or random suffix) or retry on collision.
- Check the collision path: the second run must fail loudly or retry, not silently take the first run's branch or overwrite its work.
- WARNING; BLOCKER when the collision loses or mixes another run's commits.

30. **A path is resolved before it is checked, copied or staged** — when ownership, ignore rules or repository identity differ across a symlink (a vault link into a shared store, a linked worktree, a bind-mounted directory):

- Verify the operation uses the resolved physical target, not the path the caller named. `check-ignore`, copy and `git add` must all see the same target-relative path; a symlink checked in one repository and staged in another either fails as ignored or lands in the wrong tree.
- Ask which repository owns the resolved path and which repository the command runs against, and test the path through the link. Resolving late — after the check but before the copy — is the same defect.
- Decide **how much** of the path to resolve. When the path names a place to look (a directory the change reads or writes inside), resolve it whole. When it names the object itself, resolve the directory chain and keep the basename: a tracked symlink is an entry in its own right, and the listing that the code compares against reports the link's path, not its target. Resolving the final component turns `link -> target` into `target`, so the computed name no longer equals the one every listing returns and the match silently misses.
- WARNING; BLOCKER when the miss silently drops the item or commits it to the wrong repository.

31. **A gate reads the declaration, not the subset that currently exists** — when the change decides "is everything required here?" by querying for the items themselves (a required-check list, a replica set, a set of migrations, an expected set of files):

- Establish what the query omits. A filtered view reports only what exists **now**, so an item that has not been created yet — a check that has not started, a job not yet scheduled, a file not yet written — is absent from the answer rather than reported missing. "All of the visible items passed" is then a vacuous truth, and the gate reports success on the one state it was built to catch.
- Resolve the expected set from the declaration instead: the repository's configured required contexts, the manifest's declared entries, the source of truth the items are derived from. Compare that set against what reported, and treat a declared-but-absent item as pending, never as satisfied.
- Treat an unreadable declaration as unknown, not as empty. A lookup that fails, is unauthorized, or returns an unparseable body must not collapse into "nothing is required" — that is the same false green by another route. An empty result is a third state too: distinguish "no items declared" from "no items yet".
- WARNING; BLOCKER when the gate's answer is reported as success or drives a merge, deploy or destructive step.

32. **A serialized key is added, renamed or dropped only with a compatibility path** — when the change alters the shape a caller parses: a JSON/CSV column, a response field, an event payload, a CLI `--json` key:

- Keep the old key, alias it, or version the shape. Removing a field a caller reads is a breaking change even when the replacement is better named, and even when nothing in this repository parses it — consumers outside the diff are exactly the ones that cannot be found by grepping for usage.
- The value's **vocabulary** counts as part of the key: a field kept under the same name but whose values change spelling (`checks_failed` → `check-failed`, an enum renamed, a status code remapped) breaks every comparison the caller wrote, and passes any check that only asserts the key still exists.
- Check the migration's whole surface: a test asserting the new key alone does not notice the removal, so require one that pins the old contract until the alias is retired.
- An **added** field is not additive to a value already in flight. A deserialiser that assigns only the keys present in the payload leaves a **typed property with no default uninitialised**, so `if ($value->newField === null)` throws for exactly the payloads the change was meant to keep working. Which declaration survives matters, and it is not the obvious one: a **promoted constructor parameter keeps no default on the property** — PHP stores it on the parameter and does not apply it on deserialise, so `__construct(public string $note = '')` is uninitialised for an older payload — while a plain property initializer (`public ?string $note = null`) is applied and carries compatibility on its own. Require the read to tolerate absence (`isset`, null-coalescing) and a test built from a payload serialized **before** the field existed: constructing the value normally fills the default and proves nothing.
- WARNING; BLOCKER when the field drives a caller's control flow or a gate.

33. **A retry's guard reaches every request the mechanism issues** — when the change retries, replays or re-issues a call, or its text asserts that a mechanism is bounded, safe or behaviour-equivalent:

- Follow the guard — a flag on the request, an attempt counter, a state marker — into **every** request the mechanism creates itself: a token or cookie fetch, a refresh, a probe. Each of those is a new request with fresh state, so a guard stored on the original does not reach it, and a failure there re-enters the same handler: the retry is unbounded while reading as "once".
- Check the dependency's failure modes, not only its success: a rejection, a **resolved non-answer** (a shared hook that returns nothing), a redirect, and a status other than the one the mechanism keys on. A mechanism that only distinguishes "worked" from "the error I retry" replays on the third shape.
- Require the original call to reject when the mechanism's own dependency fails, and never to replay a mutating request after a failed dependency.
- WARNING; BLOCKER when the nested path can re-enter the handler, or a swallowed dependency failure replays a write.

34. **A shared interceptor keeps every caller's contract** — when the change adds or modifies a response interceptor, middleware or cross-cutting hook that several call sites share:

- Verify every branch ends in the outcome the caller expects. A branch that navigates, logs or retries but **returns nothing** resolves the caller's promise with `undefined`; a caller destructuring the response then throws a `TypeError` and the real status is lost. Require a rejection on every error branch.
- Check the status read is null-safe — `error.response?.status`, not `error.response.status` — because a network failure, timeout or abort carries no response object.
- When a new call site adopts the shared hook, check what it now inherits: navigation or redirects on statuses that call legitimately receives, retries, flags. Require an explicit opt-out where a background call must not navigate, and verify the opt-out reaches every nested request the operation issues.
- WARNING; BLOCKER when a legitimate response for an adopting caller navigates the page or loses the error.

35. **A step declared non-fatal stays off the command that creates what it needs** — when text or code declares that a later step's failure costs only that step (an assignee, a label, a reviewer request, a notification applied once the object exists):

    - Enumerate **every documented form** of the sequence, including the raw fallback written for when a helper tool or wrapper is unavailable, and check the later step's flag appears on none of the earlier commands. A helper that assigns after creating while its documented fallback passes `--assignee` to the create command states a guarantee only one of the two paths honours, and the fallback is exactly the path a reader takes when the helper is missing.
    - Verify the guarantee against the platform's own ordering, never the flag's name: a client may apply post-create mutations after creation on the hosted product and resolve them before it on an enterprise edition, where the same flag aborts the creation. Name the host the guarantee holds for, or keep the step off the create command entirely.
    - Require the guard to pin the split rather than the whole section: the invocation carries the flag, and the create command carries none. An assertion that only looks for the flag anywhere in the section is satisfied by the fallback.
    - WARNING; BLOCKER when the documented path can destroy the object the sequence exists to create.

36. **A guard's scope equals the operation's scope** — when a step proves a property before acting on a range, a set or a collection (a rewrite range, a batch, an inventory), and the action then touches every element of it:

    - Compare the proof's subject against the action's subject **element by element**. Proving the named target safe while the action replays the whole range leaves every other element unproven — and the named target is the one a reviewer checks.
    - Re-prove against the state the action reads, immediately before the action runs. Elements added between proof and action — commits, entries, files — sit outside the proof, and a proof taken before a fetch describes the ref as it was, not as it is.
    - Require the proof to fail closed. A proof whose own failure reads as "nothing found" — a filter's non-zero status taken as no-match, an enumeration that errored — reports a clean result it never computed.
    - WARNING; BLOCKER when the action rewrites history, deletes, or is otherwise not recoverable from its own result.

37. **A documented command runs under the shell mode it will run in** — when the change ships a shell recipe in a document, runbook or skill:

    - Read the block as a script under `set -euo pipefail`, the mode these procedures declare. Every step must survive a stage that legitimately exits non-zero **and** still fail when a stage fails unexpectedly: `cmd | filter || true` swallows the upstream failure as readily as the filter's no-match, so guard the command whose status is expected, not the pipeline.
    - A step that must fail — a dry run whose editor aborts, a probe signalling "nothing there" by exiting non-zero — needs its status allowed explicitly **and** its intended effect verified (expected output present, target unchanged). A tolerated non-zero alone cannot distinguish the intended abort from a failure that happened before the step's own work.
    - Run the block once before approving it. Prose reliably describes recipes that cannot execute, and the block is the artefact that runs.
    - WARNING; BLOCKER when the recipe performs an irreversible or history-rewriting action.

38. **A step declared inert is inert in both directions** — when the change adds a probe, a healthcheck, a readiness check, or any step the text calls read-only, silent, or side-effect free:

    - **It must retain nothing server-side.** A probe that opens a stateful session, a connection, a lock or a temporary resource must close it on every exit path — including the success path, which is the one nobody notices. A probe running on an interval multiplies the leak by the container's lifetime, and the resource count only shows up as memory growth long after.
    - **It must write nothing it inspects.** Resolve, read and compare only: a probe that persists a value (a cache, a stamp, a config key) mutates the state it exists to describe, and a caller that trusts the probe now sees its own side effect as fact. Check the probe's whole call graph, not just its own body — every helper it invokes is part of the claim.
    - **A probe's failure must not be indistinguishable from its success.** An exit status the caller ignores, or a swallowed error that reads as "nothing there", converts a broken probe into a clean result.
    - WARNING; BLOCKER when the probe runs unattended on a schedule, or when its side effect changes what a later decision reads.

39. **A validated path is canonicalised before it is validated** — when the change accepts a filesystem path (a mount root, a workspace, an output directory) and enforces a boundary on it:

    - Normalise **first**, then apply every rule to the normalised value, and iterate the normalisation to a fixed point: one pass leaves `//`, `//foo/`, a trailing separator after stripping, and `.`/`..` segments intact, and a check satisfied by the raw form passes a value the boundary was meant to reject.
    - Refuse the filesystem root explicitly. A rule written only as "must be absolute and non-empty" accepts `/` — and `/` is the one value that turns a scoped mount into the whole host.
    - Require a test per rejected form, including the canonicalised aliases of a rejected value; a guard proven only against its literal example is a comment.
    - WARNING; BLOCKER when the value reaches a bind mount, a delete, or a path the process writes through.

40. **A configuration fixed at creation is reconciled, in full** — when the change adds or edits a resource whose configuration is applied once and then left alone (a container, a schema, a generated file, a provisioned object), and the tool in use will not reapply it:

    - Establish **what defeats reapplication** — a `--no-recreate`, a skip-if-exists, an immutable attribute — and require an explicit reconcile step. "The file is correct" is not evidence the running resource is.
    - Require the reconcile to be a whole-configuration comparison, not a hand-picked set of fields. A comparison of the two properties that happened to drift last time misses the next one added — a probe, a command flag, an environment value — and every future field joins the same blind spot.
    - Check the reconcile's own two edges: it must not churn on a clean start (a resource created moments ago is already current), and a failed reconcile must not be reported as success — an old resource that still answers its readiness check will otherwise read as reconciled, and the caller records a start that never applied the change.
    - WARNING; BLOCKER when the stale configuration is the one being tested, or when the resource serves other consumers during the window.

41. **An irreversible effect follows every refusal that can precede it** — when the change performs an effect it cannot undo (a push, a publish, a deploy, a delete, a send) and also refuses the call for one or more reasons:

    - Verify the refusal paths return **before** the effect, not after it. A helper that pushes first and then finds the branch belongs to another purpose has already changed the remote it then refuses to touch, and every later refusal shares that ordering.
    - Enumerate the refusals and the effect as one sequence, in the order the code runs them. "The check exists" is not the property; "no refusal can observe an effect it did not prevent" is.
    - Require the guard to pin the ordering, not just the outcome: assert the effect is absent on at least one refusal path, because a test that only reads the error message passes either way.
    - WARNING; BLOCKER when the effect publishes, deletes or rewrites something the caller cannot recover.

42. **A guard reads the value that takes effect, and every component of the identity** — when the change compares two things as equivalent before acting on one of them (a repository and a remote, an environment and a target, a directory and its link):

    - Read the value the operation will actually use. A push writes to a remote's **push** URL, not its fetch URL, and a symlinked path acts on its target: a guard that inspects the convenient one of the pair approves the wrong destination.
    - Compare every component that distinguishes the two. Owner and name are not an identity when the host may differ, and a path is not a target until it is resolved — an equality that drops a component admits a lookalike.
    - Refuse configurations the comparison cannot represent as one value (several push destinations, several roots) instead of silently validating one of them.
    - Ask the tool to resolve the target, and refuse when it will not. A spelled value is not the one the tool uses: a push applies `pushInsteadOf`/`insteadOf` to a URL argument and `pushurl` to a named remote, those rules differ by argument kind and do not chain, and the query that reports a resolved URL answers only part of them — so establish the destination by resolution, and refuse a target whose effective value cannot be read back rather than validating the spelling.
    - WARNING; BLOCKER when the approved destination receives an irreversible write.

43. **A credential is graded by every surface it travels** — when the change moves a secret to a process, a file or an output, or echoes a caller-supplied value that can carry one:

    - Treat a **new output** as a trigger in its own right, not only a moved secret. A line that interpolates a caller-supplied value — a URL, an endpoint, a header, a connection string — is graded even when that value is usually harmless: userinfo and query parameters carry tokens, and the new line echoes them on the success path, where nobody is looking for a leak. A pre-existing leak elsewhere in the file is not a reason to pass the new one.
    - Name each surface it reaches and grade that surface, not the intent: the process's **argv** (world-readable through `ps`), the child's **environment**, an on-disk **file** — its mode _and_ the mode of the directory holding it — the log and error paths, and any inspection or debug command the change adds (`--print-config`, `--dry-run`).
    - A fix that moves a value from the environment onto the command line has changed the surface, not removed it. The same holds for resolving a reference into a file: the file becomes the credential, so its permissions are now load-bearing.
    - An exposure noted as "acceptable if deliberate, worth one line in the docs" is not a grade. Grade by surface and reachability: argv, and a file another user can read, are findings.
    - Require the permission to be **enforced**, not attempted. `chmod … || true`, or a check that runs before the `chmod`, continues on a filesystem that ignored it, and the guarantee the docs state is then false.
    - WARNING; BLOCKER when the secret reaches argv, a file readable by another user, or an inspection command whose output is pasted into a diagnosis.

44. **A hazard documented once is applied everywhere it occurs** — when a change documents a non-obvious trap and how it is avoided in one place (a helper's comment, a wrapper, a lint exemption):

    - Search the change for the same pattern and verify each occurrence carries the avoidance. A second copy of the hazard is a finding even when the file explains the trap a few lines above — the comment is evidence that the property is known, never that it holds.
    - The same applies to a convention the change introduces ("quote paths before they enter a `bash -c` string", "never `writer | grep -q` under `pipefail`"): the review checks the whole file, not the site where the convention is described.
    - WARNING; BLOCKER when the sibling occurrence silently yields a wrong answer — a probe that reports everything missing, a guard that approves the wrong target.

45. **A layered source must not resurrect what the authoritative one rejected** — when two or more sources (config files, manifests, overlays) fill one resolved map and one of them is the authority per entry:

    - Confirm a lower-precedence source cannot supply a value for an entry the authoritative one **rejected** — a parse error or an unreadable flag drops the entry from the resolved map, and a "fill in the gaps" pass (`setdefault`, `??`, `merge` with the secondary as the target) then reports the entry as valid while the error list says otherwise.
    - Require the negative case in the tests: authoritative entry malformed **and** a duplicate in the secondary source, asserting the resolved state still reports the error.
    - WARNING; BLOCKER when the resolved answer is `enabled`/`valid` and something acts on it while the error list contradicts it.

46. **A timeout budget survives every boundary it crosses, and exceeds the wait it wraps** — when the change adds a call that may block for a long time (a poller, a watch, a deploy or rollout wait):

    - Enumerate every bound on the call: the tool's own deadline, the client's request timeout, the server's or harness's per-tool default, the proxy's idle timeout. The **smallest** one decides — a generous `--timeout` behind a shorter server default dies at the server's value, and the caller sees a transport death or a generic "killed" instead of the exit code the tool would have returned.
    - Require the outer bound to **exceed the inner wait it contains**, with headroom for the documented "re-run once longer" path, and a test asserting the relation. The two values live in different files and drift silently; a literal pin on one side does not notice the other moving.
    - Check the tool's own calls as well: an HTTP or CLI timeout that is not clamped to the time left lets one call overshoot the deadline, and an overshoot caused by the deadline must report the timeout exit code, not a runtime error.
    - WARNING; BLOCKER when the outer bound is the one that fires, making the documented contract unreachable through its advertised interface.

47. **A quantifier in the contract is honoured by every case it names** — when the change documents "every", "each", "all" or "always" about what it reports, returns, validates or preserves:

    - Enumerate the cases the quantifier covers and verify the code enumerates them. A field documented as "every ignored check" but populated only from the failing subset is a finding even though each line is correct — the contract is the union, not the interesting half.
    - Do not resolve the mismatch by narrowing the wording and leaving the code: the contract may be what a caller depends on, and the review names which side is wrong rather than picking the cheaper repair.
    - Require a test per case class (passing, failing, absent), not one representative: a quantifier proven on the failing case is the one that was certainly implemented.
    - WARNING; BLOCKER when a caller's decision depends on an omitted case.

48. **A rewrite pass over a template is idempotent, complete, and loud about what it missed** — when the change substitutes, renames or re-homes values inside a copied artifact (a rendered manifest, a generated config, a snapshot, a scaffolded file):

    - **Match every spelling the source can legally carry.** A token appears hyphenated, underscored, host-qualified, or bare depending on which field holds it, and a pass that names one form scopes the fields it happened to look at. Enumerate the spellings, derive the list from the artifact rather than from the one line that revealed the problem, and rewrite all of them in the same pass.
    - **Rewrite each match once.** Run the pass left to right over a single buffer, or make the replacement not re-match its own output. A pass applied per key over its own result substitutes twice, and the second application silently produces a name no other component looks for.
    - **Fail loudly on what it could not rewrite.** A key the pass was asked to scope but did not find is the whole defect: report it and fail. A pass that skips absent keys exits 0, leaves the copied value naming the source, and the environment then shares state with it while every log line reads as success.
    - **Do not require what the artifact cannot express.** The mirror image is as damaging: a key demanded of every application fails the ones that legitimately have none, so the requirement is derived from the artifact, not asserted over the set.
    - Require a test per spelling, one asserting the pass is idempotent, and one asserting the absent-key case fails.
    - WARNING; BLOCKER when the value the pass leaves behind names shared infrastructure, another environment, or another tenant.

49. **A narrowing filter accounts for the rows it excludes** — when the change selects rows to process (a query, a stream filter, an `array_filter`) and the result drives a verdict, an aggregate or a completeness claim:

    - Enumerate every condition the filter applies and ask what happens to a row that fails it: a NULL in a filtered column, a missing foreign key, a value outside the accepted set. The filter drops them silently, and everything downstream reports on the survivors as though they were the whole population.
    - Decide and record one outcome per excluded class: fail loudly as a data fault, store a status that explains the exclusion, or justify why the row is out of scope. "It cannot happen" belongs in that list only when a constraint enforces it.
    - Prefer refusing to compute over a clean-looking result: an aggregate that silently ignores a row is worse than one that fails, because the ignored row leaves no trace.
    - WARNING; BLOCKER when the aggregate or verdict is user-facing evidence.

50. **A runtime configuration value is validated against its domain, not just its type** — when the change reads a value at runtime (feature flag, environment variable, remote config, a persisted payload) and applies it to a computation:

    - Check the value against what the computation assumes, not only its type: a tolerance is non-negative, a ratio stays within bounds, a count is positive, a unit is one the code handles. A type test (`is_numeric`, an integer cast, an enum from string) admits values the arithmetic cannot survive.
    - Verify an out-of-domain value fails loudly and attributably, naming the key and the value, instead of falling back to a default or quietly distorting every result it touches.
    - Ask what a wrong-but-valid value does to results already stored, and whether the value is recorded alongside them so a later reader can tell what each record was computed with.
    - WARNING; BLOCKER when the value silently changes every computed result.

51. **A layered configuration keeps the derived value authoritative and an explicit empty value is an override** — when the change derives a value from an input (an account id, a host, a tenant, a resource path) and also accepts that same key from configuration:
    - Verify the derived side wins. A derived value usually exists because deriving it avoids a known failure, so a merge that lets configuration replace it reinstates that failure silently. Read the merge direction (`derived + config` versus `config + derived`) rather than the surrounding intent, and ask why the derived value exists before deciding which side may override.
    - Treat an explicitly present empty value as a value. When the higher-precedence layer carries `{}`, `[]` or `""`, a truthiness or length test — `if value:`, `[ -n "$value" ]` — reads it as missing and falls through to the inherited layer, so an operator can never clear inherited settings; only an absent or wrongly typed value may fall back.
    - Ask which layer wins for every key the change touches, including the one the derivation owns, and test each decision with both the empty and the wrong-value case.
    - WARNING; BLOCKER when the fallback reinstates the failure the change exists to prevent, or applies another project's or account's credentials.

52. **An external contract is verified against the implementation that defines it** — when the change binds to a host or library API, or parses a format another component writes:

    - Verify the call and response shapes against the installed version or the repository's own working consumer — an event payload under `data` rather than `properties`, a client envelope `{ data: [...] }` rather than a bare array, an agent entry shaped `{ info, parts }` rather than `{ type, content }`. A sibling file's naming is not evidence, and neither is the API of the previous major version.
    - For a parser, read the code that writes the format: a record per content block, a repeated message id, a second directory for delegated runs. Group and normalise from that, not from how one sample line looked.
    - A fixture built on the implementer's assumption verifies the assumption, not the integration. Take the shape from the writer or a live call.
    - WARNING; BLOCKER when the integration is inert where it ships — the happy-path test passes and nothing ever happens at runtime.

53. **A new entry honours the gates its siblings do** — when the change registers an artifact beside existing ones (a hook, a manifest entry, a plugin, a command):

    - Enumerate the gates every sibling passes — module enablement, platform, environment — and show the new one passing them too. Registration completeness asks whether the system sees it (type 16); this asks whether the gates that suppress its siblings suppress it as well.
    - A dispatcher that never consults the enablement set makes the new entry fire in every project, including the ones that switched the module off. Silence on that path is the defect, not a detail.
    - Test the suppressed case, not only the enabled one.
    - WARNING; BLOCKER when the entry performs an external side effect for a module its owner disabled.

54. **A bounded read proves termination and completeness** — when the change reads a growing file or stream through a window, or grows a scan until it finds what it needs:

    - Show where the loop stops. A cap that leaves the window at its previous size spins forever, and a hook that spins hangs the caller; every growth must change the thing the loop reads or end it.
    - A truncated read is not a complete one. When the bound is reached with the unit still incomplete, publish nothing and say so — a partial result that downstream treats as whole clears state it should have preserved.
    - Keep the per-invocation cost bounded: re-reading a file that grows for the life of a session makes every later call slower than the last.
    - Require a test at the boundary, not only below it: the size that exceeds the cap, and the input that never settles.

55. **A new external dependency is portable to every supported platform** — when the change shells out to a binary or relies on a flag:

    - Check the command exists on each supported platform, not only the one under test. GNU `timeout` is absent on macOS; prefer the repository's own `timeout`/`gtimeout` fallback or an equivalent bounded call. A budget that is correct (type 42) can still be enforced by a mechanism that is not there.
    - A failure hidden behind `|| true` or a discarded exit code turns "not installed" into "feature silently off". Distinguish the two, or bound the call in the process instead.
    - Record the platform each path was verified on, so a later reader knows what was actually exercised.
    - WARNING; BLOCKER when the feature is silently inert on a platform the project supports.

56. **A target named on the command line is not configured by naming it** — when the change documents or writes a command that selects an object by identifier (a project, a context, an environment, a workspace, a cluster) and then acts on it:

    - Separate the **selector** the tool accepts from the **configuration** it still resolves from the caller, usually a file found from the current directory. A selector that matches is not a load: `docker compose -p <project> down` reads whichever compose file the working directory resolves to, so run from a checkout carrying its own file it validates the wrong stack, and once the directory holding the original file is gone there is nothing left to load.
    - Prefer the route that needs neither, where the tool offers one: acting on the resources through the metadata the tool itself stamps on them (labels, tags, annotations) works with no file and no working directory, and is what the selector path does internally.
    - Test the removal case explicitly — "select it, then tear it down" stops working exactly when the directory that declared it no longer exists, which is when such commands are run.
    - WARNING; BLOCKER when the command destroys state or reaches a target the reader did not name.

57. **A cleanup is decided by the store that proves the fact, and clears every store the artefact occupies** — when a change removes something it did not create, or reports it as absent:

    - Separate the stores that answer "does this exist?" and ask which one decides. Git's index and `HEAD` disagree for a staged new file — the index has it, `HEAD` does not — so a test written against the index (`git ls-files`) takes the branch that assumes version control holds the path, and the restore it calls fails or does nothing. Ask `git cat-file -e "HEAD:$path"` for presence in history and the index only for what is staged; the same split appears in package manifests versus installed trees, and in a registry entry versus the artifact on disk.
    - Removing the artifact is not removing the record. A file deleted from the worktree leaves its index entry behind, so `git status` reports a deletion waiting to be committed — the same residue in a new shape. Clear every store the artefact occupies as part of the removal, and make that idempotent (`|| true`) for the paths that were never registered.
    - Do not decide what to undo from the current state when the goal is a pre-change state. Current dirt may predate the change, and reverting it destroys work the change never touched; only state the code itself created can be reverted safely, and any other path is reported.
    - **A name derived from a lossy key is not an owner.** When the identifier a delete or an adopt step is keyed on is built by normalising or truncating user input, several inputs collapse onto one identifier, so the lookup can land on something another actor created. Require an ownership marker written when the object was created, read it before any destructive step, and refuse a mismatch; a lookup that finds nothing is the same problem one step later, so distinguish "absent" from "could not be read" and never proceed on the second.
    - WARNING; BLOCKER when the wrong store makes the code act destructively — a delete taken for a restore, a restore taken for a delete, or one actor's object taken for another's.

58. **A change-detection gate reads the inputs the action consumes** — when a change decides whether to rebuild, re-apply or re-publish by comparing recorded state against a revision:

    - Compare the thing the action actually reads. A build that runs from the working tree while the gate diffs `HEAD`, or a publish that copies the checkout while the gate compares commits, is satisfied by uncommitted edits — and then records the clean revision over an artifact that contains them, so every later run trusts it.
    - Refuse what the gate cannot see: reject a dirty input under the paths the action consumes rather than proceeding, and prove the refusal with a test.
    - WARNING; BLOCKER when the action ships or deploys what the gate has just declared unchanged.

59. **A value that reaches a shell is data, never syntax** — when a change passes a value (a branch, a tag, a path, user input) into a shell command line, a Makefile recipe or a generated script:

    - Pass it out of band — an environment variable, an argv list — or quote it for the shell that parses it. Substitution into a recipe is not quoting: one apostrophe closes the string, and a `$(…)` in the value runs.
    - An argument that also names an existing command or target is a second trap: a positional value accepted beside a real target keeps that target's own prerequisites, so the command runs the target **and** the argument. Check the value against the command's names and refuse, naming the alternative spelling.
    - Validate the value against the grammar it must satisfy — a ref format, a path segment, an identifier — and reject rather than sanitise.
    - WARNING; BLOCKER when the value is attacker-influenced or the command is destructive.

60. **Asynchronous state is judged by its settled, authoritative value** — when a change polls or waits on state produced by another party (a server session, a job, a deployed build):

    - Apply the answer every time it is read, in both directions. A loop that only applies "now absent" keeps the previous state on screen when the answer flips back, and reports completion that did not happen.
    - Key cleanup to the thing being cleaned, not to unrelated state: closing a spawned window once "the session is gone" leaves it open when a session reappears, and closing it before its work lands aborts the work.
    - Place an assertion that something did not change **after** the operation settles, and assert the whole observable surface it could touch — every control, not only the one the test happened to name. Read at the moment the operation starts, it passes whether or not the operation later moves what it claims to hold.
    - WARNING; BLOCKER when the polled state or the "unchanged" assertion is the only evidence for the behaviour.

61. **A tolerance is scoped to the case that needs it** — when the change adds an exception, comparison tolerance or ignore rule to a shared helper (a field dropped before comparing, a value normalised away, a key exempted from a check):

    - Name the writer that creates the tolerated value and the condition under which it appears, then verify the tolerance fires only there. A tolerance keyed on "the value looks familiar" rather than "this writer produced it" accepts that value from every caller and every shape the helper serves.
    - Enumerate the helper's callers and the shapes it accepts, and ask of each whether the tolerated value can legitimately appear there. A tolerance wider than its producer compares a divergent record equal, so the helper reports it current — silently, and for good.
    - Prefer the narrowest predicate that still covers the producer: the format, record type or option that writes the value. Widen it only with a stated reason, in the code and in the test.
    - WARNING; BLOCKER when the widened tolerance masks the divergence the helper exists to detect.

62. **A request-supplied identifier authorises, not merely scopes** — when a handler looks a row up by an id the requester supplied (query string, body, path segment):

- Verify the lookup is constrained to what the caller is entitled to, not merely to the tenant, account or project the request already sits in. "It resolves inside this tenant" answers _whose_ data it is, not _whether this caller may have it_ — a built-in scope is not an authorisation check.
- Check what happens on a miss: a refusal, or a silent substitution of a different row the caller _is_ entitled to? Substituting serves an object the caller never asked for and hides the denial; it also breaks any caller that bound a choice to one id (a page renders generation A while the follow-up request serves B).
- Test the accessor with an id that exists and is not the caller's to see.
- WARNING; BLOCKER when the id reaches stored files, another user's data, or an action.

63. **A second write path reproduces the first path's side effects** — when a mutation is added beside an established one (a switch that patches directly next to a form that submits, a bulk action beside a single-row action):

- Enumerate what the established path does after a successful write — success callbacks, cache or derived-state invalidation, dependent-view refresh, audit trail, notifications — and verify the new path does the same, or states why not.
- Check the user-visible consequence, not the code shape: a view that keeps showing pre-write state until a manual reload is the symptom, and it is worst when it now shows the opposite of what was saved.
- WARNING; BLOCKER when the stale view contradicts the write.

64. **Every render site of a switched value honours the switch** — when a setting turns a value on or off:

- Locate every place the value is printed, not only the one the change touched: the same fact is commonly repeated on a second surface, in a summary line, or inside a generated link's query parameters.
- Verify each site reads the same flag. A guard applied to one of three render sites is a half-applied switch, and the leak is usually the one nobody looked at.
- Decide explicitly which sites the flag governs and which belong to the data itself rather than the display (an event's location inside a calendar link is the event's, not the page's), and record that decision where the guard is written.
- WARNING; BLOCKER when a value the switch was meant to silence still appears.

65. **Generated controls carry distinct accessible names** — when a list of controls is rendered from data (switches, buttons, links, per-row actions):

- Verify each control's accessible name includes its row's subject. A repeated label — "Shown", "Edit", "Remove" — renders a list that reads identically to a screen reader, and one a test cannot tell apart either.
- Check that a test asserts the name, not merely the control's presence.
- WARNING.

66. **An obligation stated in one place is discharged where it is performed** — when the change adds or rewrites a document that assigns duties in one place and carries them out in another: a step-answer table, a requirements index, a checklist pointing at later sections, a policy summary above the procedure.

- For every row, clause or pointer that says a thing must happen at a named place — "name it at hand-over", "the report lists it", "see step 7" — open that place and confirm it does it. A summary promising a disclosure the detailed step never instructs is the commonest shape: each half reads correctly alone, and the reader who acts follows the detail.
- Check the inverse too: a rule stated only in the detail is invisible to a reader working from the summary, and the summary is usually all a surface-level read covers.
- Confirm the two agree on terms as well as substance: the summary says "always" while the detail says "when available", or each names a different field of the same record.
- Ask what a reader who follows only the summary produces against one who follows only the detail — the answer must be the same artifact.
- #5 checks a document against the code; this checks a document against itself, one level inward.
- WARNING; BLOCKER when the undischarged obligation is a safety, disclosure or gate step.

67.  **A served artefact has one writer, and it is not the tier that runs untrusted code** — when a change introduces or moves a path that is built or served:

     - Name the writer of the served artefact and prove nothing else can write it. A build that can write its own "already built" marker or the served tree can vouch for a commit it did not build, and can serve whatever it likes.
     - Keep the untrusted tier's reach minimal: the clone, the marker, the served tree and every credential should be outside its mount and its environment, and it should be handed an exported tree rather than a repository.
     - Prefer a controller-owned publish (stage beside the target, rename over it) to in-place mutation, so a failed or killed build leaves the last good artefact serving.
     - WARNING; BLOCKER when the tier that runs untrusted code can write what is served.

68.  **Moving what is served ships with a migration for what already exists** — when the served path or artefact layout changes:

     - Ask what an installation built by the previous version serves after the deploy. It holds the old artefacts, not the new one, and a skip condition that compares only a revision marker will never rebuild it — every existing tenant answers nothing while a fresh environment is green.
     - Require the migration explicitly (promote what is already built, or force one rebuild) and test it against a pre-change layout, never only from scratch.
     - WARNING; BLOCKER when the deploy leaves existing installations serving nothing.

69.  **A rule that names destinations names the address the client really dials** — when a change adds an allow/deny rule that enumerates destinations (network policy, firewall, proxy allowlist, CSP, CORS):

     - Check the transport's rewriting: a service address becomes a node address and port before the packet leaves the process, so a rule naming only the service address refuses the call it was written for.
     - Prefer the narrowest selector the platform offers (pods by label) to a whole namespace, and ask what else lives in that namespace — "everything in the system namespace" includes every credential-bearing component.
     - Verify against the running system, because a wrong rule usually fails silently or reports the pre-rewrite address and reads as "the service is down".
     - WARNING; BLOCKER when the rule is what fences a credential-bearing process.

70.  **A token must carry what the provider's version requires, not only the role** — when a change authenticates to an external API with client credentials or a service account:

     - Check the provider version's acceptance rule: an audience and a dedicated client scope are commonly required on top of the role, and a hand-made audience claim may not satisfy it.
     - Treat a `401` as "this token is not acceptable here", not "the role is missing", until the token's own claims (`scope`, `aud`, `resource_access`) have been read.
     - Anything that caches such a token must drop it and retry once on `401`, or a scope change under it looks permanent.
     - WARNING; BLOCKER when the credential grants a privileged operation.

71.  **A periodic task changes nothing it did not need to change** — when a change adds or edits something that runs on a schedule (CronJob, timer, cron entry, watch loop):

     - Require idempotence: a second run reports nothing to do and rewrites no secret, mints no credential and restarts no workload.
     - Beware a probe that behaves differently where the task runs — a private CA, a DNS name that only resolves outside a pod: a liveness check that fails there turns reuse into "mint afresh on every run".
     - Verify by running it twice and comparing the resulting state, never the exit code alone: a one-minute schedule hides the churn behind a workload that is always restarting.
     - WARNING; BLOCKER when the task restarts a workload on every run.

72.  **A mirror step makes the destination equal the source, never merely newer** — when a change copies a tree into another location (a publish or staging step, an artifact export, a deploy bundle assembled by copying):

     - Check the copy is a **sync**, not an addition: a recursive copy that overwrites without deleting leaves every file the source no longer has, so content removed in the change keeps being served from the destination. The destination must be a function of the source alone, minus what is deliberately excluded.
     - Verify each exclusion is still intended and still protected: an exclude that keeps local state (a directory another party writes) is the one thing allowed to survive, and it must be excluded from the delete as well as from the copy — an exclude honoured only by the copy deletes the very state it protects.
     - Ask what a **re-run** produces after a deletion in the source, not only what a first run produces into an empty destination. That second run is the ordinary case for a cache or a checkout the step reuses.
     - WARNING; BLOCKER when the stale artifact is what the artifact's consumers serve.

73.  **A write to another system is confirmed, and an error answer is a failure** — when a change writes to an external system and then reports success (an HTTP call, a CLI mutation, a config push):

     - Verify the client treats a non-2xx answer as a failure: HTTP clients commonly exit 0 on a 4xx/5xx unless told otherwise (`curl` without `-f`, a request helper that ignores the status), so a rejected write is reported as applied and the caller proceeds on state that never changed.
     - Confirm the write landed rather than assuming it: read the object back and assert the property the write was for. This also covers the write that raced another writer of the same record — the periodic reconciler, a second operator — which the remote accepts and then overwrites; retry from a fresh read, and fail once retries are exhausted instead of reporting an update that is gone.
     - When the record is shared, read **all** the parts the step meant to change, not only the first: a write that sets a primary field and an auxiliary one can lose the auxiliary half and still pass a check aimed at the primary.
     - WARNING; BLOCKER when the reported success is the only evidence the write happened.

74.  **A behaviour gate is defined for every process that reads it** — when a change introduces a setting that switches a component's behaviour (a mode, a ref, a tenant, a read-only flag):

     - Enumerate every workload, process and entry point that reads the setting, and verify each one is given it. A setting added to the controller's environment but not to the server's is read as "unset" by the server, which then takes the default branch — the gate exists, the code tests it, and nothing it guards is in force.
     - Check the default is the safe side, because the unset case is the one that ships: an absent value must fall back to the old, restricted behaviour, never to the mode the flag was added to leave.
     - Verify the setting survives the path that renders or overrides the deployment (a template, an overlay, a per-environment rewrite) for the workloads it was added to, not only for the one it was tested against.
     - WARNING; BLOCKER when the flag is what keeps a preview, a sandbox or a tenant from writing shared state.

75.  **A successful read is validated before its absence is concluded** — when a change reads remote or stored state and treats "absent" as a legitimate answer:

     - Count **three** outcomes, not two: the call failed, the call succeeded with the shape the code expects, and the call succeeded with something else. Folding the third into "absent" is how a guard disappears — a permissions or protection read that returns an unexpected object is reported as "nothing set", and the caller then writes state that drops what it could not read.
     - Give each absence answer its own evidence. A status that means "not found" is absence; a successful response is absence only when its own body says so — an empty collection, or a documented marker — never merely because the expected field is missing from it.
     - Validate the body's type before a filter consumes it, and validate what the serialisation wrapped: a flag that concatenates pages turns an error object into a one-item list that passes a bare array check and then fails, or yields nothing, inside the shaping step.
     - WARNING; BLOCKER when the absence decides a write — a record created, a guard removed, a migration skipped — rather than only what is displayed.

76.  **A client is checked against the service's real wire format, and a tool against its runner's contract** — when the change adds code that talks to another process, service, or tool runner:

     - Read what the counterpart actually sends, not what a stub returns. A client that parses a bare JSON body works against a fixture that answers JSON and fails against a real streamable-HTTP server that frames every response as `text/event-stream` — the stub proves the mapping, never the protocol. Name the transport in the check: framing, session or correlation ids, compression, pagination.
     - Distinguish "the peer answered with an error" from "the peer answered something unparseable", and surface both. Decoding an unparseable body into an empty success reports a transport break as a clean result.
     - Match the exit-code contract of whatever executes the code. A runner that treats any non-zero exit as a failure turns a structured refusal into an error the caller cannot read, so a tool whose answer includes a refusal must signal it in the payload and exit successfully; reserve non-zero for genuine failure.
     - When the peer rejects a value, reject it at the boundary. A lookup table with a default converts a misspelled option into the default silently, which is indistinguishable from the caller's intent — validate against the documented set first, once, where every branch sees it.
     - WARNING; BLOCKER when a real deployment cannot reach the code path the tests exercise.

77.  **One input parsed twice is parsed identically** — when a change makes two components derive their values from the same input (a display name split into profile fields, a header re-parsed downstream, a value re-split by a shell step), or adds a parser beside one the repository already has for the same commit subjects, log lines, config or manifest syntax:

     - Compare the two parsers by rule, not by happy-path output: the whitespace class each splits on, empty and repeated separators, casing, and what each does past the first line. A `\s+` split and a `${value%% *}` disagree on a tab; a `read` consumes a single line and silently drops the rest.
     - Where one of the two already existed, it is the authority: read its pattern, its case rules and every optional token it allows, and require the new matcher to accept each form it accepts. The usual miss is an optional token in the middle — a ticket key, a prefix, an annotation — which moves where the delimiter sits; anchored on the old position, the new matcher files that form under its default, and the special case is lost silently because the fallback value is valid.
     - Pin the two together with a test on the input shapes the outermost one can carry — a newline, a repeated separator, a leading space — not the value the generator emits. When one parser already existed, take one case per form it accepts rather than the shapes the new pattern was written against.
     - WARNING; BLOCKER when the divergence changes a persisted or user-visible value.

78.  **A claim of ownership covers exactly what the code wrote** — when a change decides which entries in a shared file belong to it, so it may delete them later (generated config keys, plugin or hook declarations, provisioned records, injected lines in a file the user also edits):

     - Name the writer set. Every path that inserts must record the insertion at the moment it succeeds, and a path whose insert is skipped must record nothing: a helper that exits 0 for "already present" makes a bare exit-status branch claim an entry it never wrote, and the next cleanup then deletes the user's own entry of that name.
     - Never re-derive ownership from the current source of truth. Comparing the entry against the declaration that produced it orphans it as soon as a release changes that declaration — a renamed command, a new URL — leaving the stale entry in place and blaming the user for it. Treating the name as the code's namespace is the same mistake from the other side: a user can reuse any name.
     - Bound the claim to what the code can actually write. A name present on a second surface the code never writes to (another config file, another table) is the user's entry, whatever it is called; a sweep that deletes from every surface carrying the name deletes state the code did not create.
     - Give the record a lifecycle, not just an append. Drop the claim when its artefact is confirmed gone — a claim that outlives its entry deletes a later user entry of the same name — and fail the operation when the record cannot be rewritten, rather than reporting success with the claim still standing.
     - Bootstrap honestly. A run with no record proves nothing, so it must leave every pre-existing entry untouched and say so. Residue the user can remove is recoverable; a silent deletion is not.
     - WARNING; BLOCKER when the deletion removes state the code did not write, or removes it while printing success.

79.  **A sweep by name is anchored, and a list of "our old names" is still only a name** — when a change deletes or migrates entries by matching a name:

     - Test the whole name or an anchored prefix. A fixed-string or substring search also matches mid-name, so a sweep for `db-` takes `mydb-extra` with it; anchoring with a caret under a literal match does not anchor, it looks for a literal caret.
     - A hardcoded list of names the code once wrote is evidence of history, not of ownership. Whatever rule governs the live entries must govern the retired ones too — otherwise the cleanup reintroduces precisely the deletion that rule exists to prevent, on entries it can no longer attribute.
     - Check the enumeration source as well as the match: a sweep that lists its candidates from the file it edits can never find a claimed entry that is already gone, so its claim is permanent. Enumeration must cover the record as well as the current state.
     - WARNING; BLOCKER when a key outside the intended family would be deleted, or an unattributable entry is deleted on the strength of its name.

80.  **A rule extracted into one place leaves no inline copy behind** — when the change introduces a shared helper to replace logic that was inlined, the new helper is evidence of intent, not of completion:

     - Enumerate by the **expression the helper replaced**, not by the files the diff touched: search the tree for the predicate, comparison or arithmetic the helper now owns. The copy left behind is exactly the one the author did not have open, so a diff-shaped reading never finds it.
     - Check the copies that survive agree with the helper. Two sites holding the same rule with different bounds, a different default, or a different treatment of a malformed input are a defect the extraction was meant to end — and the new helper's own tests will not see them.
     - Pin it where it can regress: when the rule has a single owner, a test asserting the other sites ask it is what stops the next inline copy appearing.
     - WARNING; BLOCKER when the surviving copy disagrees with the helper, or when the helper is what a security or correctness decision depends on.

81.  **State filled from a session is cleared when the session ends, and an answer in flight cannot repaint it** — when a change adds or extends a view, panel or cache populated from an authenticated session:

     - Name what **clears** it: signing out, expiry, or a different person signing in. A view that is only ever written leaves the previous person's data on screen for the next one, which is a disclosure rather than a stale render.
     - Ask what an **in-flight request** does after that boundary. Clearing the view is not enough when a request issued before the sign-out can still resolve afterwards and write the old data back; order the answers with a generation or sequence token, and drop the ones older than the newest ask.
     - Read the guard as the reader will: a component that hides its content on a flag while its rendered values stay in the document is not cleared, and a server that keeps its own copy of the changed field keeps answering with the old value however the client paints it.
     - WARNING; BLOCKER when the leftover state is another person's data, or the value the page confirms to the user contradicts what was just saved.

82.  **A gate on "where this goes" validates the resolved destination, not the name it was handed** — when code refuses an operation based on its target (a remote, a branch, a host, an endpoint, a bucket):

     - Enumerate the layers that can rewrite the target between the name and the operation: an override of the same setting under another key, a rewrite rule on the value, a mirror or fan-out to several destinations, an alias, an environment-scoped default. Validate what the operation actually reaches; a check that passes on the name proves nothing when the name resolves elsewhere.
     - Treat an unresolvable target as a refusal, never as a default: no answer, more than one destination, or a destination outside the expected class is "undetermined", and an undetermined target is not a safe one. Falling back to a cached or local copy of the fact turns the gate into a formality.
     - Ask whether the fact being read is a **snapshot** of something the source can be asked directly — a locally cached default branch, HEAD, tag, or version. A cache is written once and not refreshed by ordinary traffic, so a rename upstream leaves it answering the old value forever; require the live read, and require the code to fail closed when the live read is unavailable.
     - WARNING; BLOCKER when the operation is destructive or irreversible and the gate can be satisfied by a target it never touches.

83.  **A wrapper allow-list is a sample, not a boundary** — when a scan, guard or sanitiser enumerates the commands that can carry or re-execute another command:

     - Treat every such list as incomplete by construction. Check it against the shell's own builtins that re-execute their arguments (`command`, `builtin`, `exec`, `eval`) and the wrappers the platform adds (`env`, `xargs`, `sudo`, `su`, `timeout`, `nohup`, container and remote clients) — a builtin missing from the list is the cheapest bypass there is, because it needs no argument mangling at all.
     - Prefer the grammar over the enumeration: the command position is reached by skipping leading assignments and option/value pairs, so derive it rather than matching names, and say what the scan does with a token it does not recognise.
     - Read the claims written around the list. "Blocks every form", "the only route", "cannot be bypassed" are claims about a boundary the list does not provide; scope them to the forms the scan recognises and let the enforcement rest on something that is not an enumeration.
     - Check the false-positive direction too: a value belonging to an option is not the option itself, so `-o +refspec` must not be read as a forced refspec, and a path argument must not be read as a flag.
     - WARNING; BLOCKER when a security control's guarantee rests on the list, or when a miss lets a prohibited operation through unchanged.

84.  **An edit to a file changes nothing outside the region it targets** — when the change rewrites a file somebody else also owns (a shell init file, a generated config, a lockfile, a file with user content), it removes or renders one marked region:

     - Establish the property as **bytes**: everything outside the region comes back identical, and the tests assert it by comparing the whole file, not by searching for expected substrings. A rewrite that reads correct line by line still differs byte for byte.
     - Check the ends the middle tests never reach: a last line with **no trailing newline**, blank lines immediately before or after the region, and repeated trailing blank lines. Streaming tools that print records terminate each one — a `print`-per-line pass silently adds the newline the file never had, and a pass that buffers blank lines to preserve interior spacing drops the ones at EOF.
     - Check the no-op path as well as the edit: a file that carries none of the region's markers must come back byte-identical and unwritten, because that is the case every user without the feature hits.
     - Require a test per edge: no-final-newline, trailing blanks, and a file with no region at all. A single round-trip test against a fixture the code itself wrote proves only self-consistency.
     - WARNING; BLOCKER when the file is the user's own configuration and the edit runs unattended, because nothing else will notice the damage.

85.  **Widening which inputs a step runs over is a behaviour change, not a selection change** — when the change makes a step run for a different, larger or broader set (one project instead of many, every target instead of the selected one, all tenants, an unset filter):

     - Ask what the step **writes**, not only whether it runs. Read the script or handler it invokes for its side effects on the received argument: priming an index, recording a verification, writing a state file. A loop that now visits more callers multiplies every write it performs, including into the ones that had opted out.
     - Separate the shared from the scoped resource before widening: a machine-level artifact (a container, a volume, a daemon) can be selected by the broadest set, while anything that lands in a caller's own tree has to keep the caller's own set. One change that moves both is the finding.
     - Check that every input still gets what it needs from someone: if the narrowed set skips preparation a widened set used to guarantee, name the other path that now provides it — a later run, a probe, a reconciliation loop — or the gap is real.
     - Require a test for each direction: an entity only the widened set includes, and one the scoping still excludes on purpose.
     - WARNING; BLOCKER when the step writes into a caller that excluded itself, or when the widened selection starts a service nothing prepares.

86.  **An operation on a shared collection touches only entries the caller created** — when a change reads a store several actors write (a git index, a queue, a shared cache, a collaborative document) and then acts on what it finds there:

     - Ask who created the entry, not whether it relates to the caller's arguments. An entry matched only because the caller named the other half of it belongs to whoever put it there, and completing it — deleting the source side of a rename, cancelling a paired job, closing a linked record — removes another actor's work from under them. This is decided **inside one operation**, which is what makes it a different question from the ownership record a later cleanup keeps (check 78).
     - When the store cannot tell the two apart, make the completion opt-in: a flag the caller sets, or the entry named explicitly. A default that guesses produces a commit or a mutation that looks correct and carries someone else's change.
     - Keep the conservative behaviour in the default path and say what the widened one does in the same description. A tool that advertises "nothing else can ride along" and then rides along on a matching name is the finding, not a documentation nit.
     - Require a test for the foreign case: another actor's entry present, the caller's operation naming the related item, that entry still untouched afterwards — and a second test that the opt-in path does complete the caller's own.
     - WARNING; BLOCKER when the completion publishes or destroys another actor's pending, staged or uncommitted work.

87.  **A narrowed contract is checked against every caller it already had** — when the change restricts what may pass (an allowlist, a permission, a route table, a matcher, a policy):

     - Enumerate every caller the system already serves before calling it done: other routes, background jobs, scripts, and **the test suites**, which are callers too. An end-to-end probe that exercises the narrowed path is exactly the caller a hand-written table forgets.
     - Distinguish the operations the table admits from the operations the flow performs. A batch endpoint and a per-item endpoint are different contracts, and admitting one does not admit the other; the same holds for read versus write on a single resource.
     - Keep the narrowing where it belongs: refuse what the flow demonstrably does not use, but never widen the whole table to whatever makes the failing case pass. The property is "every existing caller still passes, and nothing else does".

88.  **A discriminator applied to one derivation is applied to every derivation of the same set** — when the change excludes something from a collection (a `select`, a `WHERE`, a filter in a loop):

     - Find every other place the same collection is derived: a second query, a cached copy, an earlier or later stage of the same script. Excluding it once leaves the others serving it, and the excluded thing reappears downstream of the fix.
     - Match on the **structure** of the thing excluded, not on its name. A machine or synthetic account routinely satisfies a pattern written for people; only a field that says what the entry _is_ identifies it. A name-based predicate is a guess that passes review.
     - Assert the exclusion where the set is **consumed**, not only where it is first built: that is the site that would still see the excluded entry.

89.  **A derived set is not totalled when it is known incomplete** — when a response combines
     stored rows with data re-derived at read time:

     - If the derivation can be short (a rejected row, an asynchronous refresh that has not run), the
       reported totals must not be computed from it. Count only what the response actually serves, and
       say the answer is behind rather than publishing a number the data cannot justify.
     - A summary that mixes "rows I have" with "groups I just derived" needs a stated rule for the
       mismatch window — the state a consumer sees seconds after an edit, which is exactly when they
       look.
     - WARNING; BLOCKER when the number is presented as authoritative or drives a decision.

90.  **A deliberate absence is not a difference** — when a flag such as stale/changed/outdated is
     computed by comparing two sets:

     - Exclude the categories that never produce the compared artefact by design. A group that stores
       no row on purpose (out of scope, not applicable) must not read as "behind"; including it makes
       the flag permanently true and it stops carrying information.
     - The mirror case is the same check: an artefact whose category disappeared is stale, so compare
       only within the categories the derivation actually owns.
     - WARNING; BLOCKER when the flag becomes a constant for the population it exists to serve.

91.  **Sibling writes that must agree are written atomically** — when one logical mutation writes two or more values that have to move together (a cost and the sales figure derived from it, a balance and its ledger row, a row and its denormalised copy):

     - Establish where each write happens: two calls, two `update()`s, a loop over related rows. Two sequential writes are two chances to stop in between, and a guard or exception raised by the second leaves the first committed.
     - Require them to be one transaction, or require the failure to leave nothing behind — and say which guarantee the code relies on. "The two calls are adjacent" is not a guarantee.
     - Where a transaction is added, check what the first write already fired that the rollback cannot retract: events, queued jobs, cache invalidation, index refreshes. The transaction makes the database whole; it does not make the notifications whole.
     - BLOCKER when a partial state is reachable and the second write can refuse.

92.  **A side effect dispatched during a write is deferred until that write commits — along every path to it** — when a mutation emits notifications, webhooks, projection or search refreshes, queue jobs or bus commands:

     - Enumerate **every** path from the write to the effect before calling it deferred: the model's own observers and events, any event the write dispatches whose listeners dispatch further work, and any static binding that maps a dispatched event to a queued command — listener tables, routing or bus configuration. Covering the call site the diff touches while a routing table still maps an event to the same effect is the commonest miss, because the mapping is the path nobody greps.
     - Check each path's timing against the open transaction: work queued inside it can run for a write that later rolls back, and an external signal cannot be recalled.
     - Establish what the dispatch layer already guarantees before adding a wrapper. A queue or bus that defers to commit by default makes a manual wrapper redundant, and a redundant wrapper is its own defect: it invites the opposite correction from the next reader.
     - BLOCKER when a rolled-back write still emits an external effect; WARNING when the timing is unspecified and the change neither establishes nor states it.

93.  **An operand that looks like an option is passed after `--`** — when a command receives a value
     that begins with `-`: a literal flag being searched for, a pattern, a file named `-`:

     - Put `--` before it. `grep -qF '--no-track' file` reads the value as `grep`'s own option, exits 2,
       and never searches the file.
     - Read what the tool does with the unparsed operand before trusting the shape of the check: many
       exit 2 rather than 1 or 0, so a probe written as `cmd … || absent` reports "absent" on every
       input, present or not.
     - Prove the operand reached the tool: run the command against an input that carries the value and
       confirm the match, then against one that does not and confirm the miss. A check whose only
       failing case is an option error has never tested its subject.
     - WARNING; BLOCKER when the check is the only guard on the behaviour it names.

94.  **The architecture linter passing is not evidence that the dependency rule holds** — when a change adds a class, a port, an adapter, or any import that crosses a layer boundary:

     - Read the imports of every file the change touches and decide which layer each belongs to. A lint tool enforces only the rules its configuration encodes: a rule naming the modules that may not be imported leaves every other pair allowed, so a domain class importing a concrete adapter exception passes the arch target, CI's static job and a local review alike while inverting the dependency the layering exists to protect.
     - When a layer needs a failure contract, an identifier or a value from an adapter, the contract belongs in the port both sides already share — define the exception or value object beside the interface and let the adapter throw or build it. That is the only shape that needs no exception to the rule.
     - Treat "the tool is green" as a claim about the configuration, not about the code. Name the rule you checked and the files it applied to.
     - BLOCKER: the inversion reintroduces exactly the coupling the layering exists to prevent, and no automated gate will report it again.

95.  **A guard that can fail open is not a guard** — when the change adds a check, a gate or a predicate loaded from a file, a module or a shared library:
     - Verify success is tested, not mere presence. `[[ -f "$lib" ]] && source "$lib"` leaves the predicate undefined when the library is unparseable, and the caller then reads "no findings" where it should read "cannot run" — the same for an import that returns empty, a config that parses to nothing, or a helper that throws and is swallowed.
     - Require the failure to be fatal and distinguishable: a non-zero exit naming the missing piece, never an empty result. Check the caller's error mapping too — a code path that treats "could not load" as "nothing matched" is the fail-open.
     - Require a case per failure shape: absent, unparseable, and present-but-wrong. A guard whose failing cases are untested is a claim.
     - WARNING; BLOCKER when the guard protects a gate whose wrong answer is reported as success.

96.  **An additive reconciler builds the container it inserts into** — when the change adds an entry to an object, array or map that the target file may not carry yet:
     - Treat absence as a case to handle, not a no-op. A reconciler that inserts into `agents` and returns early when `agents` is missing leaves the file without the entry it exists to add, and reports success — every file seeded before that key existed never converges.
     - Verify the path for each container depth: the top-level key, the nested map, and the leaf. Each is a separate branch, each needs its own construction.
     - Require a case for a file that predates the container, not only one that already has it.
     - WARNING; BLOCKER when the un-reconciled file is the one the feature depends on.

97.  **A record that describes an action is sampled before it and keyed by identity** — when the change writes state describing what it just did (a fingerprint, a checksum, a "built at" marker, a resume point):
     - Sample the described state **before** the action runs. A fingerprint taken after a build records the tree as it is once the build is done, so a change that landed mid-build is recorded as covered by an index that never saw it.
     - Key by identity, never by a name: two entries can share a display name and differ in destination. If the map's key is a name where the identity is a pair, one entry overwrites the other or a lookup matches the wrong target.
     - Verify the write is per item the action actually touched — a whole-set record advanced by a scoped action vouches for what was not done.
     - WARNING; BLOCKER when a stale record is then read as "current" and suppresses the rebuild that would have fixed it.

98.  **A new authorization widens what an unattended process may do** — when the change grants a permission, an allow-rule or a token (to a tool palette, an MCP server, a service account, a headless run):
     - Verify the grant is scoped to the thing named, not to its container: a rule per server, not a wildcard over every server; a token per action, not a blanket credential.
     - Verify it is recorded and reversible: what was granted, by whom, and the path that retires it when the granting module or config goes away. A grant no code retires is permanent.
     - Ask what the grant silently widens: enabling a module, installing a package or adding a config entry must not enlarge what a non-interactive run may call without anyone deciding it.
     - WARNING; BLOCKER when the widened authority reaches an unattended or production path.
99.  **A value copied out of an untyped container is validated, not cast** — when the change moves values from a loosely typed container (a decoded payload, a mapper's array return, an `array<string, mixed>`) into typed properties or parameters:
     - Treat a cast as a guess rather than a conversion. It compiles on `mixed` and silently coerces whatever the producer actually put there: a collection object becomes an array of its internal state, `null` becomes `""` or `0`, an object with a string representation becomes the leading digits of that string.
     - Establish each value's real runtime type at the producer instead — declare the container's shape (an array-shape annotation, a typed DTO) and let the types flow. Where a field genuinely cannot be narrowed, accept the types the producer really emits and validate at the boundary, failing loudly on anything else rather than picking one and casting the rest away.
     - Require a test that compares the **serialised output** with the producer's own output, not the intermediate values: object-versus-array and null-versus-empty differences are invisible to an equality check on the values but change the payload every consumer parses.
     - WARNING; BLOCKER when the value crosses a service or storage boundary, where the coercion is silent and permanent.

100. **A file the change vendors or links is matched by its exact name somewhere** — when a change adds third-party files whose consumer reads a fixed filename, extension or directory shape (a skill manifest, a plugin descriptor, a config file a tool globs for):

    - Read the consumer's matching rule, not the producer's intent. An exact-name lookup — `find -name X`, `[ -f dir/X ]`, a loader that derives identity from the filename — is case-sensitive on Linux, and a name that differs only in case is a miss that reports nothing.

    - Check the artefact that actually ships. List the upstream tree and confirm the exact spelling of every file the consumer needs, extension case included; the documentation and the intended layout both describe the canonical spelling.
    - Prove the whole path end to end with an input in its upstream form: harvested, linked, then discovered by every consumer the change wires. A fixture that writes the canonical spelling into the test proves the happy path only, and stays green while the real artefact is invisible.
    - WARNING; BLOCKER when a consumer silently omits the artefact and reports success.

101. **Several entries that share one resource are each exercised on a first run** — when a declaration lists more than one entry over the same underlying resource (one clone, one cache, one connection, one output directory):

    - Run the first-run path, not just the update path. The first entry provisions the shared resource; a later entry that finds it present can skip its own provisioning entirely, leaving its slice materialised nowhere while every update path stays green.
    - Compare how every consumer groups those entries. When one caller collects all of them by the shared key and another passes only its own, that asymmetry is the defect — name both call sites.
    - Assert the post-condition of each entry independently after a fresh run: every declared path exists, and the test that proves it does not start from an already-provisioned fixture.
    - WARNING.

102. **A path from configuration reaches a destructive operation before the existing validation** — when new code derives a filesystem path from user or project configuration and then reads, writes, moves or removes through it:

    - Trace the order. When the validation that rejects absolute paths and `..` components lives in another function, a call placed above it bypasses it — validate in the function that acts, or move the action below the validated boundary.
    - Distinguish the managed tree from the user's own. An operation that is safe in a disposable checkout is not safe in a working copy the caller owns, so gate it on the ownership the code actually has rather than on the path being non-empty.
    - Test both refusals — a path that escapes its base, and a tree outside the managed one — and confirm nothing outside moved.
    - BLOCKER: a traversal, or a rewrite of a user-owned tree, cannot be undone after the fact.

103. **A record assembled from several rows takes every part from the same row** — when a change reads a value from one row and a label, limit, unit or metadata from another (the newest row, the first match, a look-ahead, a fallback):

- Verify each part of the assembled result comes from the row that supplied the value it describes. A fallback that fills a missing field from a different row pairs one row's measurement with another's scale, and the result is a plausible number under the wrong context.
- Check the fallback's precondition: it must fire only for the row the value came from, not for every row the scan passes over.
- Require a test in which the rows disagree — two rows carrying different labels — or the pairing is untested.
- WARNING; BLOCKER when the mismatched part changes a percentage, a threshold or a decision.

104. **A reported count covers exactly the set its name claims** — when a change adds or moves a counter, a total or an "N of M" figure:

- Find where the increment sits relative to every guard that skips a row. A count placed after a filter reports the subset that survived it while the field's name promises the whole set.
- Check the increment against the documented meaning, not the shape of the loop: a field counting "recorded costs contradicted" is wrong when rows without tool calls never reached the counter.
- Add a fixture whose only qualifying row is the one the guard skips.
- WARNING; BLOCKER when a reader would act on the number.

105. **A reader widened to previously-skipped rows tolerates what they hold** — when a change moves a parse, a conversion or a read ahead of a guard that used to skip rows:

- Enumerate the values the widened path now touches in stored or imported data, not the values the producer writes today. A row that was never parsed can hold anything, and one unparseable value aborts the whole command.
- Verify each conversion degrades to a documented fallback instead of raising, and that a malformed value cannot masquerade as a real one.
- Require a test with a non-numeric value in the field the change newly reads.
- WARNING; BLOCKER when one bad row makes the command unavailable.

106. **A falsy value in a data table is data, not absence** — when a lookup filters, defaults or falls back across a table of values (rates, limits, weights, multipliers):

- Verify a published zero survives the lookup. Dropping it as "no value" and substituting a neighbouring rate silently replaces a deliberate zero with a number, and the substitution is invisible in the output.
- Check that "no entry at all" and "an entry valued at zero" stay distinguishable, each with its own outcome.
- Require a fixture carrying a zero beside a non-zero value.
- WARNING; BLOCKER when the substituted value changes a cost, a score or a limit.

107. **One rule with several implementations is compared against them all** — when the change implements, copies or restates a normalisation, predicate, matcher or threshold that another path also implements (a text flattener, a claim detector, a parser, a limit):

- Find every implementation and run one input through all of them. Each looks correct alone; the defect is the pair disagreeing on an input both accept — one path treats it as a match and the other does not, and the components that disagree are usually on either side of a language or process boundary.
- Prefer collapsing to one implementation. Where the boundary prevents it (a script beside a module, a host adapter beside a library), require a test that asserts the two agree on an input exercising the rule's edge, and treat an edit to either copy as an edit to both.
- Name the input shape that splits them before accepting the pair as correct. A disagreement reachable only from a contrived value is a comment; one reachable from ordinary data is the finding.
- WARNING; BLOCKER when the two paths make opposite decisions about the same user-visible outcome.

108. **A parsed command's output is trusted only after its exit status and shape agree** — when a test, script or tool runs an external command and uses what it printed:

- Treat a non-zero exit as "no result", never as data. Output written before a failure still parses, so the caller proceeds on a half-built answer and reports success for a command that failed.
- Validate the parsed value against the contract the reader depends on — an object, the required keys, their types, non-empty values — before indexing into it. A document of the wrong shape then reads as absent instead of raising.
- Require a case per rejection: non-zero exit, empty output, and each shape the parser would otherwise accept.
- WARNING; BLOCKER when a failure reported as success feeds a later decision.

109. **An artefact is inspected without being executed when running it can act** — when a change enumerates files, plugins, servers or tools by invoking each one:

- Decide whether the artefact describes itself or does something before calling it. A wrapper that falls through to `exec` starts a real process, and a discovery sweep is not a place to start services or reach the network.
- Inspect statically where the artefact is untrusted — read it, match the declared header, skip the paths known not to answer — and assert that skipped set exactly, so an artefact that later becomes inspectable fails the check instead of staying skipped.
- Require the check to prove the exemption still holds, not only that the path exists.
- WARNING; BLOCKER when the execution can start a long-lived process, touch the network, or write.

110. **A number is normalised and bounded before it reaches arithmetic** — when a change converts a string from arguments, configuration or data into an integer:

- Normalise before computing. A digit string with a leading zero is octal to some shells and an error to others, so a value the validator accepted fails at the arithmetic instead of at the validation.
- Bound the magnitude against the limit the value must satisfy **before** multiplying, dividing or shifting. An integer that overflows wraps to a negative, slips past a maximum check, and the caller acts on nonsense.
- Require a case for a leading-zero value, an oversized value, and the largest accepted value.
- WARNING; BLOCKER when the result gates a wait, a size, a price or a limit.

111. **A value promised as one line rejects embedded line breaks** — when a change prints, logs or returns text its caller reads as a single line (a status line, a progress line, a machine-parsed field):

- Reject or normalise `\n` and `\r` in every part interpolated into it, at the boundary where the text enters rather than at the renderer.
- Follow the consumer: a caller that splits on lines turns one value into two records, and a completion notification or a tab-separated digest breaks without an error.
- Require a case with a newline in each interpolated argument.
- WARNING; BLOCKER when the split line becomes a record another step acts on.

112. **A pattern over names is tested against the sibling it must not match and every spelling it must** — when a change builds a regular expression or prefix match over identifiers (tool names, keys, verbs, file stems):

- Test the near miss as well as the hit. A word boundary matches before a hyphen or an underscore, so a short name matches a longer sibling and the rule silently widens.
- Enumerate every form the system documents for the same name — a palette prefix, a transport spelling, an alias — and accept each explicitly, rather than only the form the author was using.
- Require a case for the sibling that must not match and for each documented spelling that must.
- WARNING; BLOCKER when the widened match lets a check pass on something it never verified.

113. **A change that changes which location wins must audit every writer of it** — when the change makes one path, file or value authoritative over another (a new precedence, a fallback reordered, a generated file promoted to the source of truth):

- Find **every writer** of each candidate, not only the reader the change edits: a copy step, a generator, an install/update hook, a deploy script. A writer that still writes the newly-preferred location — with defaults or a template — silently overwrites the authority the change just gave it, and the reader that now prefers it reads the wrong thing.
- Name the writer per location in the review, and say which one the change leaves writing. A preferred path with a live writer is a finding even when the reader is correct.
- Require a test that pins the precedence with **both** locations populated, not only the one the happy path creates.
- WARNING; BLOCKER when the writer overwrites content the project owns.

114. **A branch added ahead of an existing dispatch chain is scoped to the inputs it means** — when the change inserts an early return or branch into a choke point that runs before other handlers, resolvers, middleware or exit paths (an exception renderer, a request router, a message dispatcher):

- Enumerate what else reaches that choke point, and name the inputs the new behaviour is meant to cover. A match on the exception or payload type alone widens it to every caller of every sibling handler, whose own contract then disappears silently.
- Scope the branch to the narrowest discriminator available — the route, the command, the message type — and leave the sibling handlers reachable for everything else.
- Require a case that drives the same input through a sibling path and asserts the new behaviour does not apply there.
- WARNING; BLOCKER when a sibling's documented response or exit code would change for callers outside the change's intent.

115. **Every exit path leaves the state its entry path set consistent** — when the change adds or alters an early return, an error path or a catch block in a stateful flow (a UI component, a job, a lock-guarded operation):

- Walk each exit path and confirm every flag the entry path sets is cleared or transitioned. A path that records the error and returns while leaving the pending flag set strands the consumer: a spinner that never stops, a lock never released, a job that never reports.
- Compare the paths against each other. When the success path clears a flag the failure paths must clear it too, and the asymmetry is the defect — invisible to a happy-path test. §8 covers the opposite failure, a reset that fires too early.
- Require a case per exit path asserting the terminal state, not only the error value.
- WARNING; BLOCKER when the stranded flag blocks the next operation or hides the error.

116. **Every carrier of a declared constraint is covered by the mechanism that enforces it** — when the change states one constraint in several places (a version floor, a minimum toolchain, a required flag, a per-file header) and adds a single mechanism to enforce it:

- Enumerate every carrier — each header, doc sentence and entry-point banner — and prove, file by file, that it inherits or applies the mechanism. A file that repeats the claim but never loads the guard, or loads it only after the code it constrains, is the finding, and the shared coverage that satisfies its siblings hides it.
- Verify the mechanism is reachable on the file's own execution path: a tool documented to be run directly may not pass through the wrapper that enforces.
- Require a check that fails on a carrier the mechanism does not cover, not only one that proves the mechanism works where it is present.
- WARNING; BLOCKER when the uncovered carrier is an entry point a user or agent is told to run directly.

117. **A guard runs after every extension point that can change what it guards** — when the change adds a check on a value that a configurable or extensible mechanism can also set (a version probe, a path, a flag, an environment value):

- Identify what runs later in the same load — included fragments, local override files, environment files sourced below it, plugins registered after it — and verify the checked value is the one still in force afterwards, or that the guard re-runs on it.
- Prefer resolving the value once at the top and asserting it after the last extension point, so the thing checked is exactly the thing used.
- Require a case that sets the override and proves the guard still refuses: a guard tested with no override present does not show the ordering.
- WARNING; BLOCKER when the override is documented for exactly this kind of change and the guard is the only thing standing between it and an unsupported state.

118. **A global switch is evaluated outside the caller's identity** — when a change reads a flag, toggle or kill switch that gates what is persisted, processed or reported, rather than behaviour that is genuinely per session:

- Verify the evaluation context, not just the call: a read with no explicit user may still resolve a contextual, authenticated or request-scoped one, so the same background command answers differently depending on who triggered it.
- Require an explicit system or anonymous evaluation path for a global switch, and check that the decorator or per-request override layer is skipped on that path.
- Check the default and the type: an absent flag falls to the caller's stated default, and a value of the wrong type fails rather than being coerced.
- BLOCKER when the value changes persisted state, so two executions of the same command disagree.

119. **A stored result's freshness is judged against the expected set, not only the rows that exist** — when a change stores verdicts, snapshots or reports and later marks them stale:

- Compare the expected keys — every input the producer would judge now, filtered to the scope the producer uses — with the stored keys, in both directions and per row.
- Treat a missing or nullable timestamp as changed, never as fresh: a row with no timestamp is the one a purely time-based comparison silently skips.
- Apply the producer's scope to the comparison, so an out-of-scope input that changed does not mark an unchanged report stale.
- Check the inverse case too: a stored row whose input disappeared is stale even when its own amounts still match.
- BLOCKER when a new input is silently omitted while the report says fresh.

120. **Independent verdicts do not share an exception boundary** — when one input produces several independent results (one row per rule, one check per facet):

- A shared try/catch couples them: a fault only one result needs — an ambiguous source, an unreadable section — also discards the results that could still be produced.
- Check each result has its own boundary, and that a fault removes only its own result rather than the whole group.
- Check the inverse too: a fault that genuinely invalidates the whole input must skip the group, not half of it.
- WARNING; BLOCKER when a silent discard leaves the report looking complete while a verdict is missing.

121. **A window closed at one step is not closed at the next, so the whole write sequence is walked** — when the change hardens a file it creates, writes and publishes (a temp file, a lock, a cache entry, a record swapped in by rename):

- Walk the sequence step by step against the single threat the change names: create, write, set the mode, publish. `mkstemp` closes only the create step — a following `> "$tmp"` reopens the **pathname**, so a swapped symlink captures the write; `chmod "$tmp"` after the descriptor closed follows a link re-planted in between; `rm -f` before `mv` leaves a window in which the destination is re-planted, and `mv` moves the file _into_ a symlinked directory instead of replacing the link.
- Prefer the sequence that never reopens a name: keep the descriptor, set the mode on it, and publish with a primitive that renames the entry (`os.replace`, `rename(2)`) rather than one that interprets the destination.
- Require a test per step the threat names — a planted symlink at the temp path, at the destination, and a directory symlink at the destination.
- WARNING; BLOCKER when the change is presented as removing a symlink or write-through risk and any step still leaves one.

122. **A verification the change adds can fail in the case it claims to catch** — when the change adds a check that must prove a property (a squash dropped nothing, a copy is byte-identical, a deploy matched the tree):

- Read the snippet's control flow before its prose: `a && b` stops at the first false, so a two-case check written that way never reaches its fallback, and an `if` with no reachable `else` is the same defect. Branch on the condition explicitly.
- Compare the identity against its blind spots, and state them where the check lives: a tree hash is exact only while the base is unmoved, a patch-id ignores whitespace and line numbers, a hash of a diff moves with the file it is diffed against. A sentence promising more than the comparison can prove is the finding.
- Require a case that makes the check fail for the reason it exists — a dropped hunk, one changed byte, a missing row — and a case for each precondition the text asserts.
- WARNING; BLOCKER when an irreversible step (a force-push, a publish, a reset) is authorised by that check's verdict.

123. **A safety precondition is satisfied by evidence, never by the absence of an answer** — when a change gates a destructive or irreversible step on a query whose result decides whether to proceed (is it in use, is it mounted, does anything still reference it):

- Separate "could not ask" from "nothing there". A query whose stderr is discarded and whose exit status is ignored returns an empty answer on failure, and the caller reads that empty answer as permission — the failure and the all-clear are then the same value.
- Model three states explicitly — present, absent, unanswerable — and let only "absent" authorize the step; "unanswerable" keeps the resource and reports it.
- Require a case per state, including the failed query, and assert the destructive step did not run.
- WARNING; BLOCKER when the step deletes or overwrites state that cannot be recreated.

124. **A destructive step is authorized by something unique to its owner, not by a shared name** — when a change deletes, overwrites or tears down resources it attributes by a name, label, prefix or pattern (a compose project, a namespace, a container prefix, a directory name):

- Prove the identifier cannot be shared before acting on it. A name derived from a directory or a branch is reused by a second checkout of the same repository, and a stopped sibling leaves nothing live for the name to distinguish.
- Capture ownership from the artefact while it still exists — what is attached to it, what references it — and destroy only what that evidence covers. Anything else wearing the name is kept and reported.
- Require a case with a second owner carrying the same name and a resource of its own.
- WARNING; BLOCKER when the step destroys data its owner cannot recreate.

125. **Two datasets are joined on the key both carry, not the key one of them prints** — when a change compares an identifier from a listing, command or API with a mapping keyed elsewhere (an id against a name, a path against a label, a key against a display name):

- Check the kind on both sides. A listing's short form — `-q`, a bare id column — yields identifiers while the other side is keyed by names, so every comparison misses, silently, because a non-match is a legitimate answer everywhere.
- Ask what a miss means at the call site: a guard that never fires and a cleanup that never cleans both read as success.
- Require a case where the two forms differ, and assert the join matches.
- WARNING; BLOCKER when the miss silently disables a check or leaves a resource behind.

126. **A retryable failure advertises a retry only where replay is safe and the cause is transient** — when the change maps a dependency failure to a "try again" response, status or job re-run: one exception class usually covers several causes (a selection failure, a socket reset mid-operation, a certificate rejection, an unresolvable host), so verify the classification separates the transient ones from those that need intervention; **never** attach a retry hint to an operation whose outcome is unknown — a write that may already have committed must not be replayed — and gate the hint on replay safety rather than on the error alone; and match the whole exception chain (`getPrevious()` or equivalent), since the driver error usually arrives wrapped. WARNING; BLOCKER when the advertised retry can repeat a non-idempotent effect.
127. **A cross-cutting failure handler keeps every surface's contract and silences nothing it does not intend to** — when the change adds a branch to a central error handler, middleware or reporter: a generic fallback runs for every path whose specific handler declined, so imposing one body shape there breaks the surfaces that document their own (a problem+json API, a `{code, message}` API, an HTML view) — enumerate them and scope the branch; and suppression written for an HTTP request also silences a queue worker, a CLI command or a scheduled job, where the log is the only evidence — keep the log and suppress only the alerting path. Verify the tests cover a surface that must keep its old contract and a context that must still report. WARNING; BLOCKER when the change makes a real failure invisible or breaks a documented client contract.
128. **A new test file merges with existing coverage instead of replacing it** — when the change adds tests where a test file may already exist: read the file before writing it, because replacing it deletes every regression it carried and the deletion is invisible in review — the new file reads as an addition and the remaining cases stay green. Keep the existing cases and add the new ones; removing a test is a deliberate, separately justified act. WARNING; BLOCKER when the deleted coverage was the only guard on a behaviour the change does not otherwise test.
129. **A suppression outlives its reason only until the suppressed thing is used** — when the change starts using a dependency, extension, API or code path that a static-analysis config declares unused or ignored (a dependency analyser, a linter disable, an ignored error code, an allow-list): find the suppressions naming it and remove the stale entry, because an analyser configured to ignore an "unused" package fails the build the moment that package is genuinely used — turning a green job red without touching the analysed code. WARNING; the build fails until the stale entry is removed.
130. **Cleanup restores the state it found, from a snapshot, and proves it** — when a change makes something outlive the scope that was supposed to contain it (a test that commits the transaction around it, a fixture that writes outside the sandbox, a job that must undo its own side effects):

- Derive the restore from the state captured before the change ran, not from the rows, files or keys the author remembered creating. A factory, ORM or install step creates more than the code names, and every name omitted from the hand-written list survives.
- Delete by identity — the set difference against the snapshot — rather than by count or by "delete everything that was there", so pre-existing records in a non-empty store are left alone.
- Assert the restore against that same snapshot, covering the whole scope rather than the entries the cleanup knows about: a store that still differs names itself, and a source that starts writing somewhere new fails loudly instead of leaking.
- Never skip what the mechanism cannot handle. A case it cannot restore is reported by the assertion, not passed over — silence is the same defect as the leak.
- WARNING; BLOCKER when the leftover state is visible to later runs, later requests or another tenant.

131. **An actionable verdict is a proof obligation — every input it depends on must be proven read** — when the change adds or alters something that tells a caller to **act** on state it did not write (publish this, delete this, retry this, request this):

- Enumerate every input the verdict depends on — a ref, an index, a filesystem path, a remote listing, a cached pointer — and require three answers from each, not two: **present**, **absent**, **unreadable**. Only a complete set of proven answers may produce the actionable result; anything unreadable is "unknown", which the caller must treat as do-not-act and report.
- **A cached pointer is not authority.** A symbolic ref, a previously fetched ref or a stored default survives the change it describes. Refresh from the authority and verify the target it names resolves, or the verdict is computed against a branch that no longer exists.
- **A failed read is not an absence, and an absence is not a removal.** Require the probe that separates the three — a tree listing rather than a `--verify` exit code, a stat that does not follow a symlink, a parser that reports malformed rows instead of coercing them — and a negative-path fixture per case class: missing binary, missing object, truncated page, stale ref, unresolved conflict, link in place of a file.
- **A bounds cap is a completion claim.** A page or sample limit that comes back full means the read is incomplete, so it yields unknown rather than the actionable answer.
- WARNING; BLOCKER when the actionable result can republish, resurrect or delete state another store already holds.

132. **A guard that throws is proven against every caller, not the one the author edited** — when the change adds a runtime precondition that raises (an invariant check, a `LogicException` on a state, level or flag the callee requires):

- Enumerate **every** production path that reaches the guarded call — handled synchronously and from a queue/consumer, CLI, listener, scheduler, another handler — and show the invariant holds on each. Cite the mechanism that supplies it (the framework/package configuration, the boot sequence, an enclosing middleware) or a trace of the real path; the edited call site alone is not the set.
- A test that passes because the **harness** supplies the precondition — a wrapper transaction, a pre-bound request context, an initialized singleton — evidences nothing about production. Say which mechanism the test relies on, and require the evidence to name the mechanism production uses instead.
- Require that evidence in the change's own description. A reviewer without it will raise the guard as a total failure; one who accepts it on belief ships exactly that.
- WARNING; BLOCKER when every execution of the affected job, request or command passes through the guard, because the failure mode is total rather than partial.

133. **A change that edits parallel implementations must prove each one is exercised** — when the same logic is duplicated across several implementations (one per language, per workflow variant, per adapter) and the change edits more than one:

- Name every implementation the change touches, and check the tests actually drive each. A harness written for one shape leaves the others unverified, and their diffs look identical to the covered one.
- Treat a harness that cannot drive an implementation as an untested change, not a covered one: extend the harness, or add a check that pins the shared contract for the ones it cannot run.
- Require evidence per implementation, not per change.
- WARNING; BLOCKER when the untested implementation is the one the change was made for.

134. **A value shared by several producers is pinned for every producer, not a sample** — when a change alters a constant, a config default or a bucket set that several instruments, handlers or emitters read:

- Enumerate every consumer of the value and require the pin to assert each one. A test that checks a single consumer passes while its siblings keep the old behaviour, and the shared constant makes that divergence invisible in the diff — the changed line looks like it covers all of them.
- Read the pin as coverage of an example unless it names the whole set: a single-entry assertion under a plural test name is the shape that hides the gap.
- Require the enumeration to come from something that fails when a consumer is added — one assertion per consumer, or a whole-array comparison across all of them — rather than a list the author maintained by hand.
- WARNING; BLOCKER when the unpinned consumer is the one the change exists to fix.

135. **A configuration key's spelling is verified against the vendor's documentation, not recalled** — when the change sets a setting, environment variable, option or flag:

- Check the exact key name, its units and allowed values against the official documentation for the version in use. A name recalled from an earlier release, or carried over from a sibling product with similar configuration, is not evidence.
- Treat a guessed key as a silent no-op rather than a near miss: an unrecognized environment variable or setting is accepted by the runtime and ignored, so the intended behaviour never activates and nothing raises. The diff looks right and only the behaviour is wrong.
- The same check governs a claim made about a key during review. Asserting that a setting name is correct closes the question the author asked, so it is a finding when the documentation was not consulted — verify, or say the check was not made.
- WARNING; BLOCKER when the ignored key is what makes the feature work.

136. **A new state overrides every layer the previous one painted** — when a change makes something disappear from a state (a fallback, an empty, error or paused state), the diff names one element while the rest keep painting:

- Enumerate by what paints, not by what was edited: the element the change names, the sibling media and overlaid elements it sits with, and the `::before` / `::after` grounds, scrims and pools behind it. Grep the stylesheet for the state's selector; never read only the hunk.
- A rule written for the old state travels into the new one: `color: transparent` carrying a clipped gradient leaves a blank glyph, a media element keeps painting its poster, a pseudo-element ground keeps tinting a surface it was never cut for. Each needs an explicit override in the new state, or a stated reason it does not paint there.
- Require a test that asserts the override **per state** — a sheet-parsing check that fails when one state is skipped — rather than one that reads only the selector the change touched. A state nobody pinned is the one that ships blank.
- WARNING; BLOCKER when an element is invisible, or its text unreadable, in the new state.

137. **A user-supplied configuration value is resolved as a set of unset forms, and missing configuration is not a broken artifact** — when the change reads a value the user provides (an endpoint, a path, a credential reference) and substitutes a default:

- Enumerate every form that means "unset" for the reader the code actually uses — absent, `null`, the empty string, a whitespace-only string — and treat them together. A truthiness test (`value or default`) silently converts a supplied `false`, `0` or empty list into the default too, hiding a typo; only the unset forms may fall through, and every other type must fail loudly.
- Check the **classification** of a missing value: configuration the user still has to supply is not a defect in the manifest. Skip that consumer with a notice naming the exact key and keep the rest running, and keep a malformed declaration an error — a run that aborts because one optional module is unconfigured, or a typo reported as "unconfigured", are the same defect seen from either side.
- Verify **every consumer** of the resolver receives the same context (precedence chain, section/namespace, working directory). A caller that omits it resolves the default instead, so an overridden value is replaced by the default on the next run — the feature works from one entry point and silently reverts from another.
- Require the precedence to be stated and tested in both directions: a project value wins, and only **unset** falls through to the wider scope.
- WARNING; BLOCKER when a wrong classification aborts a run or ships a value that dials the wrong target.

138. **A configuration rewrite is atomic, mode-preserving, and edits only the member it owns** — when the change rewrites a user's configuration file (a migration, a reconciler, an in-place edit):

- Write a candidate beside the original and rename it into place; never open the live file for writing. A truncated write during an interrupted run leaves the user with an empty configuration and no way back. Copy the original's mode, validate the candidate before the swap, and leave no temporary file behind.
- Locate the structure being edited with the file's own parser or scanner, never `text.index("{"` or a regex against raw text: the first brace may sit inside a comment, and the insertion then produces a document nothing can parse.
- Line-wise surgery is valid only on pretty-printed input. Refuse a document whose target member shares its line with other content rather than cutting it, and account for the separator comma the removal leaves behind.
- Replace every value that reads as **unset** (`""`, `null`, `false`, a number, whitespace) and never overwrite a value that differs from the shipped default; the down half retires only the value the up half seeded. Check the post-condition against the parsed result, not the intent.
- WARNING; BLOCKER when the rewrite can empty, corrupt or silently revert a live configuration.

139. **A new teardown path takes the locks and gates the existing one takes** — when the change adds a code path that removes, recreates or rewrites a resource another path already removes (a container, a service, a record, a directory):

- Find the existing removal path and read its invariants before writing the new one: the liveness gate that refuses while a user still holds the resource, the lock that serialises it against a concurrent start, the orphan semantics it relies on. A new `rm`-equivalent that checks none of them removes a resource out from under a live consumer, which is worse than leaving it standing.
- Prefer **deleting the duplicate over re-implementing the gate**: a path that already owns teardown under the right locks makes a second one a race, and the smaller change is to stop doing the second thing and say where the first one lives.
- When the consumer may still be using the resource — a process started before this release, a session that predates the change — require the removal to be deferred, not merely locked.
- WARNING; BLOCKER when the resource is shared or its removal interrupts a live consumer.

140. **A property applied to a class of resources is applied to every member, and the skipped members are named** — when a change sets the same field, label, tier or guard on a group of resources that share a purpose:

    - **Enumerate the class before trusting the edit.** A file holding several resources is not one resource: the first document a pattern matched is not the set, and the manifest that declares two schedulers or two workloads needs the change on both. The same service may appear as a Deployment, a Job, a scaled job and a CronJob, each with its own template.

    - Read the group from the repository, not from the diff: list every file the same service or component owns and check which of them carry the field. A change that lands on the parent and misses a sibling leaves the siblings on the old behaviour, and the omission is invisible because nothing looks wrong in the files it did touch.
    - When a member is deliberately skipped, the change says so and says why — a different image, a vendor component, a decommissioned workload. Silence is a finding, because the next reader cannot tell a decision from an oversight.
    - WARNING; BLOCKER when the skipped member is the one the change exists for, or when the class is the fleet and the skip is discovered by a metric that silently reports nothing.

141. **A value that only takes effect alongside another field is inert without it** — when the change adds or edits a configuration value a consumer reads together with something else (a label beside a selector, a tag beside a filter, a threshold beside the attribute that carries it, an annotation beside the template it decorates):

    - Verify the companion exists on the same object, and that the object reaches the consumer at all: a selector that filters on the companion excludes the object before the value is ever read, so the value is dead while every file looks correct.
    - Check the two ends agree. When the value is meant to mirror one already present elsewhere — a per-workload tier matching its service's, a name matching the deployment's, a default matching the parent — compare them, and prefer deriving the second from the first over copying it.
    - Ask what would show the value had no effect, and whether anything would. A dead setting is the quietest defect in a configuration change: nothing errors, the field is present, and the behaviour it was supposed to switch on simply never happens.
    - WARNING; BLOCKER when enabling that behaviour is the change's stated purpose.

142. **A logical record written across more than one store defines its half-state and a retry that converges** — when the change maintains one record in two or more files, rows or stores (a summary row beside a detail row, a database row beside a sidecar file, an index beside the document it indexes):

    - Enumerate every write in the sequence and the state each failure leaves. A record spanning two stores can always fail between them, so decide which half is harmless alone, publish the more critical half last, and run every validation that can fail **before** the first write rather than inside the second one.
    - Write each side in full to a temporary location and publish them back-to-back where the platform allows, and state the residual window in the change instead of claiming an atomicity the platform does not give. Two renames cannot be made one.
    - Check the lock's span, not just its presence: pinning the read that decides what is already recorded **outside** the lock that guards the append lets two runs both observe the same unit as unrecorded and write it twice.
    - Require the retry to converge. Re-running the same unit is a no-op against what is already recorded, a repair when only the other half is missing, or a reported conflict when the new value contradicts the old — never a duplicate and never a permanent refusal that strands a half-written record.
    - WARNING; BLOCKER when a failure leaves a state no retry can repair, or records the same unit twice.

143. **A query over a shared store names the rows it wants, and its order is total when a caller pairs positionally** — when the change reads a table, index or log that other writers also populate:

    - Ask what else lives in it. A shared table holds rows from another version, another tenant, a migration or a backfill, and a predicate that names only the parent — the foreign key, the directory, the owner — returns them too. Find the discriminator the canonical reader of that store already applies and use the same one, rather than inventing a second reading of the same table.
    - Check the filter against the store's real population, not the fixture's: a schema that also carries migrated legacy rows turns "every child of this parent" into "some of them are not delegations at all", and the wrong row silently displaces a correct one.
    - When the caller pairs the result with its own input — zip, index, positional grade — the ordering is part of the contract. Require a **total** order: the sort key plus a unique tiebreaker such as the row id, because two rows can share a timestamp and an engine may return either first.
    - Check the identity the caller records against collisions. A timestamp truncated to a second is not an id; two runs in the same second share it, and the second reads as already-handled.
    - WARNING; BLOCKER when a foreign row or an unstable order shifts the pairing, changes the answer, or records a value against the wrong row.

144. **A rule applied by two readers is fed by one normaliser, and every field it filters on is set** — when the change makes a decision that more than one caller reaches (a validator and a runtime guard, a CLI and a hook, a check and a repair). Check 13 is this property for a declaration and the parser that reads it; this is the same property for a decision rule with two callers:

    - Verify both callers consume the **same normalised output**, not each its own source: one reading the message and the other reading a host's running-work list will disagree about the same item, and whichever is narrower then rejects a legitimate case or stays silent on an illegitimate one. A shared predicate is only shared when its inputs are.
    - Verify the normaliser handles **every shape that reaches it — including its own output**. A pipeline may feed an already-normalised value back in, so a field read only from the nested host shape (`state.status`, `input.background`) defaults on the flattened one: the error case reads as success and the async case as blocking, while the predicate looks correct.
    - Verify each field the decision filters on is **populated by every producer**. A status or error flag that one adapter never sets makes the filter vacuous — `(.status // "ok") != "error"` passes everything — and the guard is decorative. Read the producer of each field, not only its consumer.
    - WARNING; BLOCKER when the miss lets a claim, check or recovery pass that the other reader rejects: the two readers disagreeing on one item is the defect itself.

145. **A name-keyed dispatch enumerates every producer's spelling** — when the change branches on a name it did not author — a tool name, a command, a capability, an event, a field — and more than one component emits that name (per-platform adapters, harness versions, an alias retained for compatibility):

    - Verify the predicate against what each producer actually emits: casing differs, a platform carries its own name for the same operation, and a legacy alias reaches the branch unmodified unless a single site normalises them. A branch matching one spelling silently falls through for the others.
    - Normalise at the site that assembles the value, not at each comparison; two normalisation sites are two chances to disagree.
    - Check the negation too. A name that must **not** match — a blocking call beside an asynchronous one, a dry run beside a real one — is a second spelling to pin, and the shared prefix is what makes a loose match pass.
    - WARNING; BLOCKER when a real call takes the wrong branch: the async path is judged blocking, or a live operation is refused as unstarted.

### Technology-specific

Apply the section for each technology the project uses. Each list merges issue types distilled from past reviews with technology-specific pitfalls of the generic checks above.

#### PHP

1. **Untrusted remote input (SSRF & derived-value validation)** — when code fetches or parses external URLs/metadata:
   - Enforce the URL **scheme (https)** at the adapter layer, not only in request validation (async/internal paths bypass validation).
   - Resolve and validate **all A + AAAA records** are public (private/loopback/link-local/reserved) **before** connecting; pin the validated address for the request and **disable redirects** (or validate every hop). DNS-rebinding defeats a resolve-then-connect check that does not pin.
   - Bound the response size (write callback, not unbuffered `CURLOPT_RETURNTRANSFER`) so a streaming endpoint cannot exhaust memory.
   - Validate every value parsed from the external document **before persisting** (format, length vs column size, scheme, count). Fail loudly rather than silently dropping/truncating trusted data.
   - Verify third-party API contracts against the installed code: callback **signatures** (e.g. libcurl passes the handle first), **byte counts** vs character counts in byte-oriented APIs, option value formats (e.g. IPv6 literals must be bracketed in `CURLOPT_RESOLVE`).
2. **Static Analysis Baseline Hygiene** — when a PHP static-analysis baseline file (`phparkitect.baseline.json`, `phpstan-baseline.neon`, or similar) is modified:
   - Any new entry added is BLOCKER — architecture rule states baselines must not grow (see ARCHITECTURE.md "Do not add issues to static analysis tools baselines").
   - Accept only removals. Require developer to fix violation or update architectural rule instead.
3. **`@phpstan-ignore` and Type-Masking** — when `@phpstan-ignore` or `@phpstan-ignore-next-line` comment added or already present on modified code:
   - Identify what error suppressed and whether indicates genuine type mismatch rather than PHPStan false positive.
   - Under `strict_types=1`, passing `string` where `int` declared raises `TypeError` at runtime. Eloquent commonly returns numeric strings for integer columns when attribute lacks cast. Callback typed as `fn (int $id)` applied to plucked integer column is unsafe without cast — flag as WARNING and suggest `fn (string|int $id): T => new T((int) $id)`.
   - `@phpstan-ignore` that hides real type mismatch rather than PHPStan false positive is WARNING, not acceptable suppression.
   - **Do NOT declare an existing `@phpstan-ignore` dead without verification.** Inspect the _installed_ vendor stubs for the suppressed call (`@param`/`@psalm-param`/`@phpstan-param` constraints) and run PHPStan with the referenced dependency actually installed. A suppression satisfying a stub-level constraint stricter than the raw PHP signature (e.g. `non-empty-string`, enum-like unions such as `0|1|2|3|4`) is a REAL suppression — proposing its removal without that verification is a false finding.
   - An `argument.type` error surfacing only when a dependency is missing (`class.notFound`) does NOT prove an annotation is dead — it proves the dependency was never installed.
4. **Extension Dependency Guards** — when test uses functions from optional PHP extensions (`pcntl_*`, `posix_*`, `rdkafka_*`, `imagick_*`, etc.):
   - Verify that `extension_loaded()` checks cover **all** required extensions, not just primary one. Test using both `pcntl_signal()` and `posix_kill()` must guard both `pcntl` and `posix` — flag missing guard as WARNING.
   - Check for functions from secondary extensions easy to miss (e.g. `posix_kill`/`posix_getpid` alongside `pcntl_signal`).
5. **Global State Restoration** — when test modifies global PHP process state (`pcntl_async_signals()`, `pcntl_signal()`, `ini_set()`, `putenv()`, `date_default_timezone_set()`, `error_reporting()`, or similar):
   - Verify test captures previous value before modifying and restores in `finally` block.
   - Bare restore at end of method body (not wrapped in `finally`) is WARNING — if test fails or throws, restore skipped and subsequent tests run with polluted global state.
6. **tearDown Lifecycle Safety** — when `tearDown()` or `tearDownAfterClass()` method performs multiple cleanup steps (e.g. calls external teardown, restores handler stacks, calls `parent::tearDown()`):
   - Verify steps wrapped in nested `try/finally` blocks so every cleanup step runs even if earlier one throws.
   - `parent::tearDown()` must be in innermost `finally` to guarantee PHPUnit's own cleanup always executes.
   - `tearDown()` that calls external method (framework factory, application kernel, etc.) before other cleanup without `try/finally` is WARNING — if external call throws, remaining cleanup skipped and corrupted state cascades into subsequent tests.
7. **PSR-3 Exception Logging** — when `catch` block logs via PSR-3 logger method (`->warning()`, `->error()`, `->critical()`, `->alert()`, `->emergency()`):
   - Verify context array includes `'exception' => $catchVariable`. PSR-3 spec reserves `'exception'` key so log handlers can extract full stack trace — without it, only message string captured.
   - Missing exception object in `->warning()` or `->error()` call inside catch block is WARNING.
   - Catch block that logs `$e->getMessage()` but omits `'exception' => $e` is most common pattern to flag.
8. **Error Suppression Operator** — when `@` operator used on any function or method call:
   - Flag as WARNING — `@` operator suppresses all PHP errors indiscriminately, hiding potentially important warnings and making debugging difficult.
   - Require targeted `set_error_handler`/`restore_error_handler` pair in `try/finally` block instead, so only expected warnings suppressed and unexpected ones remain observable.
   - Only acceptable use of `@` is on trivially safe operations where failure immediately checked (e.g. `@unlink()` followed by existence check).
9. **Assumed third-party security defaults** — when a change relies on a security property of a third-party library (signature requirements, validation guarantees, atomic single-use operations):
   - Verify the library's actual defaults in the installed vendor code and flag properties that are **assumed but not explicitly set**. Example: onelogin/php-saml `strict => true` does NOT imply `wantAssertionsSigned` (defaults false) — a signed response carrying an unsigned assertion is accepted unless the setting is explicit.
   - The same principle applies to any security-relevant library knob the change depends on: check the default, set it explicitly, and say so.
10. **Credentials hashed before persistence** — for every path that writes a password or credential (provisioning services, factories, seeders, imports):
    - Verify the value is hashed (`Hash::make`, bcrypt, etc.) before storage. A generated credential (`Str::random(...)`) passed raw to a model constructor or repository is stored as plaintext — flag as BLOCKER even when the password is unusable (e.g. SAML-provisioned users excluded from password login).

11. **A cast normalises, so a parsed string is not its value** — when an identifier, amount or date
    is extracted from a string and then cast:

    - `(int)`/`(float)` accept non-canonical input: `000001` becomes `1`, and a value past the
      integer range saturates to `PHP_INT_MAX`. A regex that bounds the shape (`\d+`) does not bound
      the value, so `prefix:000001:000002` resolves a row the caller never named — a 404 turned into
      someone else's record.
    - Require a canonical round-trip — `(string) (int) $digits === $digits` — or an equivalent
      check, next to the pattern itself.
    - Anchor the pattern with `\z`, not `$`: `$` also matches before a trailing newline, which the
      round-trip does not catch.
    - WARNING; BLOCKER on an identifier or a permission-bearing value.

#### Laravel

1. **Async/distributed command correctness** — for commands dispatched async (message-bus/queue):
   - Derive behaviour from **persisted state**, not a flag carried on a single queued message (a lost/retry-exhausted message silently loses the intent).
   - Make dispatch **idempotent**: a retried command must re-enqueue the lost side-effect when the persisted state says it is still pending.
   - Check-then-act races: an existence check is not atomic with a later insert — convert the resulting DB constraint failure into the intended domain exception (e.g. non-retryable conflict) instead of leaking a generic DB error that retries forever.
   - Cancellation paths must **clear persisted flags/states** — a cancelled operation must not leave a flag that permanently blocks the feature.
   - A retried command must **re-validate every dispatch-time precondition from persisted state**, not just one field. Distinguish **terminal no-op states** (cancelled, never eligible — return silently, a later re-dispatch is impossible or unnecessary) from **retryable not-ready states** (e.g. awaiting confirmation or dependency sync — throw so the bus retries). A retry that swallows a not-ready state as success permanently loses the intent.
   - Verify the **re-dispatch path exists** for every state that becomes ready without saving the aggregate that triggers the observer (e.g. confirmation or group-sync rows saved without a `Trip::save()`): if no later observer fires, the ride/job is permanently missed unless the command retries itself.
   - Do not judge atomicity on an assumed transaction boundary: establish from configuration that a transaction wrapper sits in a middleware list that actually runs for this message (dispatch-time lists carry logging and context, never the wrapper), and establish how this project **composes** those lists — a configured list may replace the defaults or merge with them, so read the semantics rather than assuming replacement. The generic rule is in `devbot:software-development` → `annexes/system-design/message-bus.md`; the `get-e/message-bus` keys (`command_bus.sync_middlewares`, `command_bus.async_middlewares.execution_middlewares`, `event_bus.execution_middlewares`, `transaction.max_nested_transactions`) are in `annexes/php/message-bus.md`.
2. **Test coverage of security-critical and infrastructure code** — adapters, middleware, and security-critical branches need **direct tests**, not only handler-level tests with fakes; cover the happy path and every rejection path; verify security claims at runtime (e.g. a signature validated by the _secondary_ key when multi-cert support is claimed).
   - A test must exercise the **real middleware stack on the path under test** — `WithoutMiddleware` (or a fake auth guard) masks exactly the auth/preflight behaviour the change is about; add a middleware-enabled test for auth-gated routes (e.g. an OPTIONS preflight must be answered before auth rejects it).
   - A test that needs a **specific host** must build the request itself: the feature-test client derives scheme and host from the app root, so an `HTTP_HOST` server var never reaches `$request->getHost()`. Construct it with `Request::create('https://host/path', 'OPTIONS', server: [...])` and invoke the unit under test directly; a test whose two sides both resolve `localhost` proves nothing about host-dependent behaviour.
   - A test that **passes via type coercion** (e.g. asserting a `string` where an `int` column stores `0`, MySQL coerces `'PHPUNIT_RIDE_ID'` to `0`) proves nothing — assert the real persisted value in its true type so the test fails if the value is never written.
3. **HTTP error/exception semantics** — a domain exception mapped to an HTTP status must carry that semantics itself and behave consistently across every response path:
   - Extend `HttpException` with the status (e.g. 409) so any path that falls through to the default renderer still returns 4xx instead of 500 — do not rely only on named handlers matching the exception.
   - Bound status-range checks to **400–499**: a `< 500` check accepts 1xx/2xx/3xx and renders a non-error page for e.g. a 302 without its `Location` header.
   - Preserve `HttpException` headers (`Allow` on 405, `WWW-Authenticate` on 401, `Retry-After` on 429) on the rendered response.
   - Only render **vetted messages** (the explicit domain exception) to signed-out users; arbitrary 4xx messages may carry internal context.
   - Apply the same exception type across **all sibling code paths** (e.g. `updateCost` and `updateSales` both throw `InvoicePeriodClosedException`), not just the path under test.
4. **Catch-all fallback & HTTP-method semantics** — when a catch-all/fallback route is added or changed:
   - Preserve real-route **405 + `Allow`** for paths registered under another verb; map only truly-unknown paths to 404. A catch-all matching every verb turns legitimate method mismatches into 404s.
   - Derive the `Allow` header from **non-fallback routes only**; if the catch-all matches every verb, an OPTIONS probe advertises methods that do not exist.
   - Answer OPTIONS **before auth middleware** for authenticated groups: register a dedicated pre-auth OPTIONS route (a fallback inside an auth group makes preflight return 401). Keep every fallback's OPTIONS branch reachable — excluding OPTIONS from a shared helper silently disables the controllers' OPTIONS handling.
   - Route registration order decides precedence for same-URI patterns; verify with a middleware-enabled test, not just a `WithoutMiddleware` one.
5. **View/layout rendering** — a view rendered as a response must extend a layout: a Blade file containing only `@section` blocks produces an **empty body** when used as the top-level view. Wrap it in the layout's `viewContent`/`contentView` slots, and add a test asserting the rendered body contains the intended content.
6. **Laravel Authorization & Policies** — when a Laravel controller's `authorize()` calls or policy methods are added or modified:
   - Verify controller `authorize()` calls pass VOs to policies, not raw primitives, when VO already constructed in controller.
   - Verify policy methods accept corresponding VO type, not primitive.
7. **API resource serialization is scalar** — for every field in a resource `toArray()` or a JSON response array:
   - Verify the value is scalar (string/int/bool/array). Backed enums must use `->value`; value objects must use `->getValue()` (or an explicit string conversion). Never rely on implicit `JsonSerializable`.
   - json_encode of a PHP backed enum (no `JsonSerializable`, no public properties) silently yields `{}` — clients receive `"status": {}` with no error. A VO that implements `JsonSerializable` works but relies on the interface staying present.
   - Response tests must assert the serialized field value (`assertJsonPath('data.status', 'active')`), not just presence — the bug only surfaces when a test reads the field.
8. **Validation bounded to DB schema** — for every string field validated by a FormRequest:
   - Verify a `max` rule matches its DB column length (`string(255)` column → `max:255`); oversized input must fail validation (4xx) before reaching the DB (500).
   - Check list-item rules too (`email_domains.*`), not just scalar top-level strings. A unique-index column (`string(255)`) exceeded by input is the common 500 leak.
9. **DB constraint-violation → field mapping** — when a handler converts a unique-key `QueryException` (MySQL 1062) into a 4xx validation error:
   - Verify the mapped field matches the actually-violated constraint, not a hardcoded field. Parse the key name from the error message (`for key 'schema.table_index'`) and map it (e.g. `*_slug_unique` → `slug`, `*_owner_key_unique` → `owner_type`); fall back to a default only for unknown keys.
   - A 400 that blames the wrong field (always `email_domains` when `slug`/`owner_key`/`idp_entity_id` was violated) misleads clients and makes conflicts unresolvable.
10. **Case-sensitive identifiers need binary collation** — when a migration creates a column that stores identifiers matched server-side (SAML entity IDs, codes, tokens):
    - Verify the column uses a case-sensitive (binary) collation, e.g. `->collation('utf8mb4_bin')`. The default `utf8mb4_unicode_ci` is case-insensitive: a UNIQUE index and lookups (`WHERE col = ?`) conflate values differing only by case.
11. **Single-use cache consumption must be atomic** — when a one-time token/correlation value is consumed from the cache:
    - Verify the consume is atomic. `Cache::pull()` is read-then-delete (get + forget): two concurrent requests can both read the same value before either delete lands, breaking single-use guarantees. Guard with a cache lock (`Cache::lock(...)->get()` + `finally` release) or an atomic GETDEL.
12. **Route params constrained to value-object constructors** — when a route parameter feeds a value-object/entity constructor (`new SomeUuid($routeParam)`):
    - Verify the route constrains the parameter (`->whereUuid('uuid')`, etc.) so malformed input is a 404, not a constructor exception (e.g. `InvalidUuidException` → 500).
13. **A hand-written matcher reproduces the framework's own matching rules** — when the change re-implements a check Laravel already performs (matching a path against a config list, comparing origins, resolving a route):
    - Verify it accepts **every shape the config key accepts**. A path list may be flat, or keyed by host with each host carrying its own list (`['portal.example.com' => ['api/*']]`); a matcher that reads only the top-level list silently drops every keyed entry, so those paths exist in configuration and never match.
    - Verify the **edge values**: `'/'` is the root path itself, not an empty prefix — trimming slashes from every entry turns it into `''`, which then matches everything or nothing depending on the matcher. Read the framework's implementation (`Illuminate\Routing\Route::hasMatchingPath`, `CorsService::isOriginAllowed`) and copy its normalisation instead of inventing one.
    - Require a test per shape the key can take — flat list, host-keyed, root path — because the flat-list test passes while the other two are dead.
    - WARNING; BLOCKER when the dropped shape or value is the one the deployment actually configures.

14. **A query-builder read bypasses the model's casts** — when a change reads a column with `value()`, `pluck()`, `DB::table()` or a raw `select` instead of loading the model:

    - Verify the caller expects the raw driver type. `Model::query()->whereKey($id)->value('is_backoffice')` returns `1`/`0`, not the `boolean` the model's `casts()` produces, so a strict `=== true` is false and the branch taken is the wrong one. The same holds for dates, enums, decimals and JSON columns.
    - Prefer the cast attribute off a loaded model (`$model->is_backoffice`); where the scalar route is deliberate, cast explicitly (`(bool) $value`, `(int)`, `CarbonImmutable::parse()`) and say why.
    - Require a test covering the value the cast decides — both sides, not only the one the fixture happens to produce.
    - WARNING; BLOCKER when the value decides authorisation, attribution, a status transition or a destructive action.

#### Kubernetes

1. **Kubernetes Manifest Consistency** — when changeset includes Kubernetes YAML manifests (any file with `apiVersion` and `kind`):

   - When multiple resources share same `apiVersion`/`kind`, verify they have consistent ArgoCD annotations (`sync-wave`, `sync-options`). Inconsistent annotations across resources of same kind is WARNING.
   - When resource uses Custom Resource `apiVersion` (not core `v1`, `apps/v1`, `batch/v1`, `networking.k8s.io/v1`, etc.), verify it has `argocd.argoproj.io/sync-options: SkipDryRunOnMissingResource=true` if CRD installed by another Application in same changeset. Missing this annotation causes ArgoCD dry-run failures on first sync — flag as WARNING.
   - When `kustomization.yaml` exists in same directory as new resource file, verify new file listed in `resources:`. Unlisted resource in Kustomize-managed directory will not be synced — flag as BLOCKER.

2. **Relocating a manifest** — when the change moves or renames a manifest, or the directory that holds it:

   - Verify every other declaration of the same object is removed in the same change. Two files declaring one object give it two owners: whichever applies last wins, and the other reports drift forever. BLOCKER.
   - Verify load-bearing metadata survives the move — `argocd.argoproj.io/*` annotations, tracking labels, and any selector a controller matches on. A relocated object that lost its `sync-wave` is not the same object. WARNING.
   - Verify the controller that rendered the old location can no longer prune it. A directory that still renders something compares the rest of its set and deletes what disappeared; only a path that no longer exists stops the comparison. Moving the last file out of a directory and moving one of several are different changes. BLOCKER when the pruned object owns resources of its own.
   - Verify the new location matches the glob the generator actually reads — name, depth and the segment that decides the namespace or destination. A directory the generator does not match is applied by nothing.

3. **The stop signal is the image's, not the convention** — when a change adds or edits a process that must shut down on termination, or the image it runs in:

   - Verify the handler covers the signal the runtime actually delivers. A container is stopped with the image's `STOPSIGNAL`, which is not necessarily SIGTERM: `php:*-fpm` images declare SIGQUIT, and a non-interactive shell ignores that signal, so a TERM-only trap never runs and the pod waits out its grace period until SIGKILL. Read the image (`docker image inspect … --format '{{.Config.StopSignal}}'`) before accepting a handler that traps one signal. WARNING; BLOCKER when nothing else stops the process.
   - Verify every trap is installed before the state it captures, and that any drain timer is stamped at the signal rather than after the wait returns. A mask snapshot taken before the handlers reports them missing; a clock started after the blocked call reports zero for a real drain.
   - Verify the work between signals is bounded. A poll or blocking read that returns only on its own timeout delays the handler by that long, so require short slices or an explicit interrupt, and compare the bound against the grace period. WARNING; BLOCKER when the bound exceeds it.
   - Verify the test delivers the real signal — the one the runtime sends — rather than the conventional one.

4. **A shared generator template is blast-radius-wide** — when the change edits an ApplicationSet, Helmfile, or any generator whose template serves many generated units:
   - A field that selects the source _type_ applies to every unit, not only the one the change targets: adding a directory-mode block to a template that also generates kustomize units switches them all, dropping their patches and generated names. BLOCKER.
   - A template that reads a per-unit key must fail closed for all of them, so verify every input carries it — one missing key stops the whole generator, not the incomplete unit. BLOCKER when the generator is what creates the objects.
   - Verify per-unit options the hand-managed predecessors carried are expressed by the template. Adoption rewrites the generated unit's whole spec, so an option the template omits is silently lost on the next reconcile. BLOCKER when the option governs how a destructive apply behaves.

5. **Destructive cluster automation** — when the change adds something that deletes or mutates cluster objects on a schedule or watch (a CronJob that reaps objects, a controller, a cleanup Job):

   - Verify every delete is **preconditioned on identity**, not just name: fetch the object's `uid` (or `resourceVersion`) and delete only while it still matches. Controller-owned names are reused — a StatefulSet `…-0` recreated between the read and the delete is a different object — so a name-only delete removes the healthy replacement. BLOCKER.
   - Verify the code that runs under a privileged ServiceAccount is **immutable and unreachable by less-privileged principals**. A script loaded from a mutable ConfigMap, or a workload any principal allowed to create pods can point at that ServiceAccount, lets its editor exercise the SA's privileges. Prefer an immutable, content-addressed script and a namespace the lower-privileged principal cannot write. BLOCKER when the SA deletes cluster-wide.
   - Verify the granted RBAC is the **minimum scope**. RBAC cannot express a field predicate ("only Failed", "only controller-owned"), so "it only deletes the right ones" is a claim about the **code**, not the role; confirm the code carries that fence and flag a cluster-wide delete without it. WARNING.
   - Verify inventory handling is **failure-honest**: a failed list or parse exits non-zero rather than reporting success; a loop over a delimited record uses a non-whitespace delimiter or sentinels so an empty field cannot shift the rest; time parsing tolerates fractional seconds; and a genuinely-zero status is distinguished from a failed read. WARNING.

#### Make

1. **Prerequisites are unordered under `make -j`** — when a target lists several prerequisites and one of them guards, checks or produces something the others depend on:

   - Enumerate the prerequisites and ask which must run **first**. Make imposes no order among siblings, so `target: guard migrate` may run `migrate` before `guard` as soon as parallelism is on, and the guard that loses the race permits exactly what it exists to prevent.
   - Require the ordering to be explicit: the guarded step invoked from the target's recipe after the guard, or the guard made a prerequisite of the guarded step itself. For every path that reaches the step, say why it still cannot bypass the guard.
   - Check that the guard is listed in `.PHONY`: a non-phony target is skipped whenever a file or directory of its name exists, so the check silently stops running. The same holds for any target whose only purpose is an action.
   - WARNING; BLOCKER when the unguarded step migrates, deploys or is otherwise irreversible.

## Review Report

Save to `<issue-folder>/REVIEW-YYYY-MM-DD-NNN.md`.

### Template

> # Review Report
>
> **Verdict**: APPROVED | CHANGES REQUESTED | ESCALATED
>
> - **Test evidence** — Where it came from: the required check on the pull request, the commits' own recorded run, or the one scoped run this review made and why. A suite neither read nor run is stated as such.
> - **Plan Compliance** — Does implementation match plan? All steps complete? Unauthorized deviations?
> - **Directory Structure** — File layout matches architecture document?
> - **Domain Quality** — Rich models (not anemic)? Value Objects for domain concepts? Classes sealed/final?
> - **Port Contracts** — Typed DTOs? No raw arrays crossing boundaries? Cross-layer exceptions at port level? No transport leaks?
> - **Application Boundary** — DTOs returned (not domain entities) to presentation?
> - **Parameter & Argument Integrity** — Parameters used? Arguments semantically correct?
> - **Dead Code & Orphaned References** — Old references removed across entire codebase?
> - **Dependency Wiring** — Registrations updated for new parameters? Variadic params wired?
> - **Import Hygiene** — No unused or missing imports?
> - **Cross-file Rename Consistency** — All references updated across all file types?
> - **Test Quality** — Descriptive names? Comprehensive coverage? Reusable named test doubles? Assertions match method name claims (ordering, cardinality, conditions)? No coverage regression (assertions not removed or narrowed without updating test name)? No orphaned fixture files? No redundant traits/mixins already provided by the base test class?
> - **Decorator & Wrapper Integrity** — All parameters forwarded through decorators? De-facto convention params forwarded?
> - **State-Machine Reset Placement** — Resets on correct branch? Every path that should seed accumulator does so?
> - **Utility Method Abstraction Bypass** — Sibling method state machine not driven into inconsistent state?
> - **N+1 Query Regression** — Bulk-loads not undermined by remaining per-row lazy loads in same pipeline (including in called helper methods)?
> - **Primitive Obsession** — Commands, queries, and controllers use VOs when domain VO exists?
> - **Hardcoded Configuration** — No hardcoded URLs, hostnames, or environment-dependent values in application/domain handlers?
> - **Magic Values** — Domain-meaningful literals extracted to class constants?
> - **Log Level Appropriateness** — Hot-path log statements use `debug` for routine "nothing happened" messages?
> - **Return-Type Contraction Safety** — Proposed type narrowings survive every runtime branch (pass-through/fallback paths) and existing callers/tests?
> - **Registration Completeness** — Would the suite stay green if the artifact were never wired up?
> - **Hand-Maintained Coverage Lists** — Does a test iterate a literal set the change is missing from?
> - **Claims About Existing Mechanisms** — Is every factual sentence about existing behaviour verified, not merely plausible?
> - **Unverifiable Claims** — Deleted rather than hedged?
> - **Exit-Status Semantics** — Every code's meaning stated, including the ones that mean "no answer"?
> - **Working-Directory Scope** — Every call scoped to the resolved target, not to the process cwd?
> - **Procedure Described as Enforcement** — Is a document's instruction kept distinct from a platform guarantee?
> - **Second-Order Damage While Fixing** — Would each applied fix survive re-reading against its own finding?
> - **Recurring Issue Types (Generic)** — TOCTOU/concurrent modification? Config-like entity invariants? Migration `down()` restores exact schema? API contract round-trip? Docs match implementation (incl. docblocks)? Docs/runbooks issue only scoped, reversible commands? Architecture/design smells? Atomic commit structure? Configuration & rollout? Per-request performance? Deployment/queue rollout compatibility? Concurrent-race recovery guards the actual failing operation (`new()` vs `save()`)? Bootstrap path for newly-gated admin capabilities? Cached build artifacts renamed or invalidated when their inputs change? Request parameters validated rather than coerced? Blanket filters not defeating an always/never guarantee? Reused checkouts validated before writing? Generated refs unique under concurrency? Symlinked paths resolved before check/copy/stage, and no further than the object they name? Request-supplied ids authorised rather than merely scoped? Second write path repeats the first path's side effects? Every render site of a switched value honours the switch? Generated controls carry distinct accessible names? Gate reads the declaration rather than the subset that exists now? Serialized key renamed or dropped only with a compatibility path (vocabulary included)? Destination established by the tool's own resolution, rewrites included, or refused? Credential graded by every surface (argv, environment, file and directory mode, logs, inspection output, and a new output of a caller-supplied value) with permissions enforced rather than attempted? A hazard documented once applied everywhere it occurs? A timeout budget that exceeds the wait it wraps and survives every boundary it crosses? A contract quantifier ("every", "all") honoured by every case it names? An operation on a shared collection touching only entries the caller created? Values copied out of an untyped container validated rather than cast?
> - **Recurring Issue Types (Technology-specific)** — For each technology in use: PHP (SSRF/untrusted remote input, baselines not grown, `@phpstan-ignore` masking real type mismatches, extension guards cover all required extensions, global state restored in `finally`, `tearDown()` wrapped in nested `try/finally`, PSR-3 logs include `'exception' => $e`, no `@` operator, assumed third-party security defaults, credentials hashed before persistence), Laravel (async command correctness, real middleware stack on tested path, HTTP error/exception semantics, catch-all fallback & HTTP-method semantics, view/layout rendering, `authorize()`/policies use VOs, API resource serialization is scalar, validation bounded to DB column lengths, DB duplicate-key handlers name the violated field, case-sensitive identifiers use binary collation, single-use cache consumption atomic, route params constrained to VO constructors, query-builder reads bypass model casts), Kubernetes (manifest consistency, `SkipDryRunOnMissingResource`, `kustomization.yaml` resources)?
> - **Code Style** — Symbols imported? No FQCNs inline? Explicit guards? Sealed/final convention?
> - **Role Compliance** — All code changes made by the developer?
> - **Documentation** — Manual config steps documented? Obsolete steps removed? Every occurrence of a retired claim corrected, not only the diff's line?
>
> ## Findings
>
> _If none: "No findings. All checks passed."_
>
> ### Finding <n>: <Title>
>
> - **Severity**: BLOCKER | WARNING | INFO
> - **File path**:
> - **Problem found**:
> - **Why it matters**:
> - **Correct approach**:
>
> ## Tools used
>
> ### SKILLS
>
> List skills used by agent while doing review, or "None."
>
> ### MCP tools
>
> List MCP tools used by agent while doing review, or "None."

### Severity Definitions

- **BLOCKER** — Must fix before merge. Breaks functionality, fails tests, or violates hard architectural rule.
- **WARNING** — Should fix. Violates conventions or likely to cause issues. When in doubt vs BLOCKER, choose BLOCKER.
- **INFO** — Consider fixing. Style or readability improvement with no functional impact.

### Handling No Findings

When verdict APPROVED, still produce full report with every section addressed. Mark each section with "No issues found." This confirms check was performed.
