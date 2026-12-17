---
name: devbot:review-implementation
description: "Use when reviewing a code changeset against a plan before it merges."
---

# Skill: Changeset Review

## When to Apply

- When a changeset is ready for review — the developer signalled completion, or the user asked for one
- When reviewing PR or code changeset before merge
- When the changeset is prose rather than code — documentation, a skill, a runbook, a project memory note.
  A doc-only diff is not a lighter review: every claim it makes about a command, a target, a path or an
  existing mechanism is verified against that artefact, and steps 18-22 apply unchanged. A document that
  is the only thing anyone reads before acting is the highest-risk place for an unverified sentence.

## Review Workflow

Execute these steps in order before writing any review report.

### 0. Test Evidence, Not a Test Run

Do not open a review by running the suite: every commit under review already passed it under the
commit protocol (`devbot:software-development`), so a second run repeats proved work and reads nothing
new. Take the evidence from the changeset and say where it came from — the required checks on its pull
request, or the recorded run on its commits. A failed required check is a BLOCKER; a suite you neither
read nor ran is evidence in neither direction, so record it as such.

**At most one run per review, batched at the end.** Run only when a finding needs behaviour proven that
reading cannot settle — a test that may still assert the old behaviour, a guard whose rejection case is
untested, a narrowing whose runtime branches you cannot enumerate. Collect those findings, then run
once, scoped to the files they touch (`bats-run`), never the whole suite. A second run of the same scope
is a defect in the review, not diligence.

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

The deep forms — a payload-shape change that breaks untested call sites, dead fixtures, a test that
pins prose, and a new check that cannot fail — are in `references/test-checks.md`, with the review of
test doubles and of assertions only the subject can satisfy.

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
- If the narrowed type breaks a used runtime path, it is BLOCKER — recommend the broader type with both outcomes documented instead. Deciding that is reading every branch and its callers; when reading cannot settle it, fold the question into the single scoped run step 0 allows rather than running here.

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
- When the claim attributes behaviour to a **marker, interface, attribute or flag**, locate the site
  that reads it and the moment it reads. A marker consulted at execution time — a handler middleware,
  say — changes nothing about what happens before it (dispatch, queueing, persistence), so a sentence
  crediting it with that is wrong even when the marker's own code is correct.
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
- Name every writer of that artefact and the sibling each one writes. Two writers sharing one sibling path race even though the rename itself is atomic; require either one exclusion around all of them (the same lock, held by the same process that writes) or a per-writer name — the protocol itself is the shared-writer step's. A helper extracted for several call sites must not assume its callers already coordinate: check each caller's locking, and say which one does not take it.
- Check what a pre-existing file at the sibling path does: a copy, redirect or engine `-o` **follows a symlink** there, so a write can escape to a file the destination never named. Require the sibling to be removed or created exclusively before it is written, never reused blind.
- Check the sibling's lifetime. A fixed name is self-cleaning only while the writers are serialised (the next run truncates it); a per-process name never blocks a concurrent run but accumulates one file per killed build. Require the choice to be stated and its premise — the lock, or the cleanup — to be true in the code.
- Confirm the healing path: a damaged artefact must be recognised as damaged, not merely present. A validity check that accepts any parseable file vouches for an empty or foreign one, so require the shape and provenance a rebuild depends on.
- WARNING; BLOCKER when another process reads the artefact during the window, or when the write can land outside the destination.

### 34. A Recovery Path Is Bounded, Re-entrant-Safe and Non-Amplifying

When a change adds a retry, refresh or fallback driven by a failure response — an expired token, a stale credential, a transient status:

- Bound it by a marker carried on the attempt, one replay and never a third, and require that marker to survive the replay so the same attempt cannot retry twice.
- Exclude the recovery request from the recovery, and decide that exclusion by an identity the code **sets**, not by a value the framework normalises — a URL it rewrites, a path it joins, a header spelling it changes. A recovery request that misses its own exclusion re-enters, and when it calls a coalescing helper it awaits the very promise it is inside: the outcome is a hang, not a failed request. A recovery that fails must reject.
- Require one refresh per burst: N concurrent failures share the in-flight refresh, or the recovery multiplies the load that produced the failure — often into the rate limiter that then answers with a different status and hides the cause.
- Check every caller that refreshes directly — a login or bootstrap flow, not only the failure path — goes through the same coalescing helper; an unmarked caller races it and re-opens the amplification.
- Require the property in words the code can be held to: excluded by construction, one refresh in flight, bounded replay.
- WARNING; BLOCKER when the recovery can await its own in-flight operation, or is unbounded.

### 35. A New Rule Reaches Every Site That Participates in It

When the change introduces a rule — which values count, which cases may fail, which input is authoritative — the diff usually lands it at one site and leaves the siblings carrying the old, looser behaviour:

- List every site that participates before calling the change complete: each branch that sets the same outcome flag, each caller of the helper, each entry point the rule must hold at. Grep for the flag or the helper; never read only the hunk.
- Include every alternate path the change itself documents — a fallback command, a manual recipe, an escape hatch. A rule enforced on one path and merely described on another is the hole the rule exists to close, and the fallback is where it gets bypassed.
- Check each site's predicate against the shape the value actually arrives in. A membership test for one whole item against a space-joined list never matches two items, and matches by accident when the list holds exactly one — so require a test with two or more.
- Reject a scope rule that one path honours and a sibling ignores: the command then reports the outcome of whichever path happened to run.
- WARNING; BLOCKER when a remaining site silently keeps the behaviour the rule exists to remove.

### 36. A Destructive Step Frees Before It Takes, and Trusts Only What It Verified

When a change starts, stops, replaces or prunes something that holds shared capacity — a port, a lock, a mount, a slot:

- Order it free-then-take. A process still holding the port a replacement is about to bind makes the replacement fail, and a failed start is usually not retried. Verify the stop precedes the start in every path, including an early return that skips the loop.
- Ask what the authority is when generation failed. A render, build or migration that reports failure while leaving the previous artefact on disk is not a source of truth for destroying state, and must not be replayed as a fresh generation — the previous set is still the correct one.
- Require both branches in tests: the fresh case prunes, and the failed case leaves the running set untouched — neither stopped nor recreated.
- WARNING; BLOCKER when the failed-generation path can stop, restart or delete state the last good artefact still describes.

### 37. A Diagnostic Is Inert, Emitted Once per Fault, and Order-Independent

When a change adds logging, metrics or any other diagnostic on a failure path or a per-item path:

- Require the diagnostic itself to be unable to change the outcome. A log or emit call inside a `catch`, a fallback or a best-effort branch must be wrapped so its own failure neither escapes to the caller nor skips the default value, the fallback return or the cleanup that block exists to perform — a logger that throws is the same hazard as the failure being reported, and a path that did not throw before the change must not throw after it.
- Require one emission per fault, not one per occurrence. A diagnostic on a persistent fault — an unreachable dependency, a broken connection, a provider that was never bound — fires for every item processed, so at queue or request rate it floods the log and buries the signal it exists to give. Guard it with instance or process state, and clear that state only where the fault can genuinely clear.
- Require the guards to be ordered so no fault masks another. A check for a secondary dependency placed after a primary one is unreachable whenever the primary is broken, and the report then names one cause while the system runs with two.
- Verify the tests assert the emission — that the fault warns once, and that a second occurrence does not — rather than only that the happy path stays quiet.
- WARNING; BLOCKER when an unguarded diagnostic can throw into a path that was previously safe, or when a fallback can be prevented by the diagnostic that reports it.

### 38. A Progress Marker Records What Was Applied, and Advances Only on Success

When a change decides what work is outstanding from a stored position — a marker file, a cursor, a last-processed key, a deployed-commit record — or resumes its own interrupted work:

- Require the marker to exist **before** the first attempt, not as a by-product of success. A first run whose apply fails with no marker behind it has nothing to replay from, and the next run derives its work from the state the failed attempt already reached — losing exactly the work the retry exists to recover.
- Require it to name the unit the work actually covered — the commit applied, the row processed, the object written — not the position the process happens to be at on finishing. Recording "where I am now" claims work that an intervening or concurrent update introduced.
- Advance it only when the whole unit succeeded. A run that applied part of its scope and recorded all of it loses the remainder silently, and a partial invocation — one target of several, one item of a batch — is not the same claim as a full pass.
- Check the consumer of the marker against a value that is no longer in the history (rewritten, pruned, force-pushed): it must neither crash the run nor silently replay everything.
- WARNING; BLOCKER when a failed or partial run advances the marker past work it did not do.

### 39. A Selector Matches Exactly What Its Action Handles

When a change routes work by a selector — a path filter, a glob, a label match, a pattern that chooses which action runs:

- Require the selector's coverage to **equal** the action's. Wider, and a change selects a target that does not handle it: the run goes green and the work never happens. Narrower, and the change selects nothing: the same silent gap from the other side. Enumerate the files or cases each side covers and diff the two lists; reading the pattern is how this defect survives review.
- Check a directory-wide selector against an action that applies a named subset — the ordinary shape of the defect, because the directory grows and the action's list does not.
- Check deletions. A selector built from a changed-path list sees removed paths too, and an apply-only mechanism cannot remove what the source no longer carries. Require the removal to be applied, or reported.
- Require whatever the selector matches and no action covers to be surfaced to the operator, not swallowed — the report is what turns a silent gap into a decision.
- WARNING; BLOCKER when the silent case is one the merge depends on for its effect.

### 40. A Credential Does Not Outlive Its Step, and Derived Content Never Reaches a Command

When a change handles a secret, or builds a command from content the repository now carries:

- A credential written to disk for one step stays readable by every later step, including third-party actions and anything they import. Require it to be removed by a step that runs unconditionally before the next unrelated step — a notifier, an uploader, a cache save — rather than at the end of the happy path, which a failure skips.
- Values that come from merged content — a version parsed out of a makefile or manifest, a branch or path name, a changelog line — are attacker-controlled the moment a merge can change them, whatever the repository's current trust. Require them validated against the exact shape they must hold, or passed as an argument that cannot be re-split, before they are interpolated into a shell string — especially one that runs on another host or at elevated privilege.
- Prefer an allowlist with a strict pattern over quoting or escaping: a value that is not a version, a name or a path should not reach the command at all. Quoting fixes today's payload, the pattern fixes the class.
- Check both directions of the boundary: what leaves the runner, and what the credential can still reach once the step that needed it has finished.
- WARNING; BLOCKER when either crosses into a privileged context — a remote shell, an elevated runner, a deployment host.

### 41. A Predicate Rejects the Neighbours of Its Happy Case

When a change selects a candidate — a binary, a file, a directory, a matching entry — with an existence or type test:

- Enumerate what the test accepts besides the intended kind, and reject the realistic neighbours. `-x`, and any executable-bit check, is true for a **directory**, because its execute bit means searchable; `-f` is true for a file that is not executable; a name pattern matches names it was never meant to. A predicate that accepts a neighbour returns it as the answer and fails only where the value is used, so the error names the consumer instead of the selection.
- Pair the tests the kind requires — a file **and** executable for an executable file — so a symlink to a real binary still passes while a directory or a fifo does not.
- Require a test per rejected neighbour: a fixture that is a directory, a non-executable file, or a near-miss name, asserting the predicate falls through to the next candidate rather than returning it.
- WARNING; BLOCKER when the accepted neighbour is a path the code then executes, deletes or writes through.

## Check index

The checks are split by what the diff touches, so a review reads the handful that apply instead of
every check the skill carries. The count is deliberately not restated here: it moves with every check
added, and a stale literal reads as a fact. Read `references/generic-checks.md` **always** — it holds the checks that hold for any diff.
Then open every other file whose trigger the diff meets, from `references/` beside this file.

| Read                        | When the diff                                                                                     |
| --------------------------- | ------------------------------------------------------------------------------------------------- |
| `generic-checks.md`         | always — guards, ordering, quantifiers, refusal paths                                             |
| `test-checks.md`            | touches a test, a fixture or a snapshot                                                           |
| `shell-checks.md`           | touches a script, a CLI, a Makefile or a CI workflow                                              |
| `doc-checks.md`             | touches prose: a document, a skill, an agent, a runbook                                           |
| `concurrency-checks.md`     | writes state another process can also write                                                       |
| `storage-checks.md`         | changes what is persisted, or how it is read back                                                 |
| `io-checks.md`              | calls another process or service: HTTP, a CLI, a queue — in any language, a shell script included |
| `config-checks.md`          | adds or changes configuration, a manifest or a deployment                                         |
| `ui-checks.md`              | changes what a user sees                                                                          |
| `architecture-checks.md`    | adds a class, a port, an adapter, a layer-crossing import or a registration                       |
| `packaging-checks.md`       | touches CI, a Dockerfile, a generated file or a checkout                                          |
| `php.md` / `laravel.md`     | touches PHP / a Laravel application                                                               |
| `kubernetes.md` / `make.md` | touches a manifest or a container process / a Makefile                                            |

**The index is a reading order, not a filter.** A diff that touches production code at all reads
`generic-checks.md`; when two triggers could apply, read both. A check that never ran because the
table was read too narrowly is the silent gap the _A Selector Matches Exactly What Its Action Handles_ step exists to catch, so name the
files you read in the report.

Each file numbers its checks from 1. Report a finding with the check's text, not its number: the same
number means different things in different slices.

## Review Report

Write the report into the work folder the session is working in
(`.agents/memory/work/<state>/<item>/`), as `REVIEW-<YYYY-MM-DD>-<NN>.md`. When the task has no work
folder, return the report in the reply rather than inventing a path.

### Template

> # Review Report
>
> **Verdict**: APPROVED | CHANGES REQUESTED | ESCALATED
>
> - **Check files read** — Which `references/*.md` this review opened, and the trigger that made each apply.
> - **Test evidence** — Where it came from: the required check on the pull request, the commits' own recorded run, or the one scoped run this review made and why. A suite neither read nor run is stated as such.
> - **Plan compliance** — When the task carried a plan: every step complete, and every deviation named. "No plan" when it did not.
>
> ## Escalations
>
> _If none: "None."_ A finding outside this review's scope — a product decision, an architecture
> change, work another role owns — is listed here with its target role and why it is out of scope.
> A report that escalates without a BLOCKER takes the verdict `ESCALATED`.
>
> ## Out of scope
>
> _If none: "None."_ Pre-existing defects noticed in files the changeset does not touch: one line
> each with the file and the defect. Listed here, never as findings, and not counted in the verdict.
>
> ## Findings
>
> _If none: "No findings."_
>
> ### Finding <n>: <Title>
>
> - **Severity**: BLOCKER | WARNING | INFO
> - **File path**:
> - **Check**: The check that caught it, quoted from the slice or step, never by number.
> - **Problem found**:
> - **Why it matters**:
> - **Correct approach**:

The template is not a checklist. The checks are the slices and the numbered steps; the report records
what was read and what was found. A report that reads clean for a dimension whose slice was never
opened is the failure this template exists to prevent.

### Severity Definitions

- **BLOCKER** — Must fix before merge. Breaks functionality, leaves a required check red, or violates a hard architectural rule.
- **WARNING** — Should fix. Violates conventions or likely to cause issues. When in doubt vs BLOCKER, choose BLOCKER.
- **INFO** — Consider fixing. Style or readability improvement with no functional impact.

### Handling No Findings

An APPROVED verdict still records what was read and why nothing was found. A clean report that names
its check files is evidence; silence is not.
