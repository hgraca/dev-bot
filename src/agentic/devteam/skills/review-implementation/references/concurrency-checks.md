---
name: review-concurrency-checks
description: "Review checks: writers, locks, races, atomicity and ownership."
---

# Concurrency Checks

Read when the diff writes state another process can also write.

Numbered 1..27 within this file. Report a finding with the check's
own text, not its number, because numbers differ between slices.

1. **TOCTOU / concurrent modification** — after an external/network call, **re-read (with lock) and verify the input still matches** before persisting; never write a stale model captured before the call.

- **A transition between two writers is claimed, not checked.** Where a write can race another writer of the same record, a read followed by a save loses whichever writer lands second. Require the transition as one conditional write (`UPDATE … WHERE <expected state>`, zero rows meaning the claim was lost) or a row lock both writers take, and require the losing path to abandon its work rather than overwrite the winner's.
- **The lock covers the read that decides the write, not only the write.** Taking the guard after fetching the state it is meant to protect leaves the fetch's answer stale by the time the guard is held: two callers both read "nothing there yet", then both create. Acquire the lock first, read inside it, and decide from that read — and where the state is read to _skip_ work (an existence check, a "have I already made one" probe), treat it as a write path, because that decision is what creates the duplicate.
- **A predicate derived before the lock is stale once the lock is held.** Where a decision such as "definition changed / unchanged", "work pending" or "free port" is computed before acquiring the lock and then acted on after, the state that produced it may have moved while waiting: a second process can publish the same result, and the first then redoes it and recreates or overwrites the shared thing. Recompute the derived value under the lock from the state present then, or hold the lock across the derivation and the action together.
- **A value computed from the existing rows needs its owner locked.** When an insert takes its position, sequence or name from the rows already there (`MAX(col) + 1`, a count, "first free name"), there is no row to claim yet: lock the parent that owns the sequence (`SELECT … FOR UPDATE` on the owning row, before the aggregate read), or add a unique constraint on `(owner, value)` with a retry, or let the database generate it. The lock must live in the insert's own transaction — establish whether a framework or bus middleware opens it rather than the handler, and that every entry point passes through it — and every other writer of the same column (reorder, move, copy) must take the same lock. BLOCKER when the duplicated value drives ordering, identity or money.
- **The race test must come from another session.** A test that changes the record on the same connection — or inside the test's own transaction — proves the branch runs, not that the guard holds: it passes against a read-then-write implementation too. Require a second connection for the competing write, or a direct check of the store's snapshot-versus-locking-read semantics, and ask which one the test does.
- **A side effect reachable from concurrent callers is claimed atomically before it runs, and its completion write is surfaced.** Where two callers can cause the same external effect — a send, a charge, a publish — from one shared record, require the claim to be one conditional write that only one caller wins, so the loser abandons instead of performing the effect twice. The write that marks completion must not be swallowed: if it fails after the effect ran, the record still reads pending and the next retry repeats the effect, so surface that failure rather than reporting success. A claim that can outlive a crash needs a bounded lease and a retry path that respects it.

2. **Concurrent-race recovery guards the actual failing operation** — when code catches a DB constraint violation (e.g. MySQL 1062 unique-key) to recover a concurrent race (re-fetch instead of failing):

- Verify the guarded call is where the exception is actually thrown. In Eloquent, `Model::new()` builds an **unsaved** model — the insert happens at `save()`, so a try/catch around a repository `create()` only works if that method persists before returning. A recovery wrapped around a non-persisting "create" is dead code: the losing request still surfaces an uncaught `QueryException`.
- Check the recovery path: after catching the violation, re-fetch the row and continue idempotently (both racing requests succeed), or map to the intended domain exception.

3. **A side effect reachable from two recovery paths runs at most once** — when the change adds a fallback that performs the same effect an earlier step may already have performed (a heal after a reconcile, a retry after a repair, a second migration pass, a re-deploy):

- Enumerate every path in the run that can perform the effect, **including the ones the change did not add**, and check the second cannot fire after the first has. Two branches that each rebuild, recreate or migrate the same target are a finding even when each is correct alone: the pair turns one intended action into two on shared infrastructure.
- Require the run to **record that the effect was attempted** and consult that record, rather than re-deriving it from the state it just mutated. The state the first path changed is the input the second path misreads — the target the first path just recreated is briefly not yet running, which is precisely what the second path reads as "still broken".
- Decide which branch owns the decision and gate the other on the record: the intended outcome is one action, one verification and a report, not two attempts at the same target.
- WARNING; BLOCKER when the effect touches shared infrastructure or destroys work — a force-recreate, a deploy, a destructive migration, a data rewrite.

4. **Every writer of the same file or state honours the same guard** — when the change adds a guard to one path that writes a shared artifact (a config file, a link farm, a manifest, a lock):

- Enumerate every writer of that artifact and check each applies the same condition. A guard inside a helper while another path writes the same entry directly is a guard bypassed, and a test that exercises only the guarded path cannot see it.
- Check the order the writers run in. A reconciliation pass that runs before the guarded step will write entries the guard would have refused.
- Where a writer matches text — a key, a section header — verify the matcher against the spellings a user's file can legally contain, not only the one the generator emits. A narrow matcher that fails to recognise an existing entry appends a second one, and the parser keeps the last: the user's array is silently replaced.
- WARNING; BLOCKER when the unguarded writer overwrites or discards user data.

5. **A generated ref or identifier is unique under concurrency** — when the change generates a branch name, temporary path, lock key or id from a timestamp:

- Verify the generator cannot collide between two runs in the same second. A second-resolution timestamp alone is not unique; add a session nonce (a PID or random suffix) or retry on collision.
- Check the collision path: the second run must fail loudly or retry, not silently take the first run's branch or overwrite its work.
- WARNING; BLOCKER when the collision loses or mixes another run's commits.

6. **A cleanup is decided by the store that proves the fact, and clears every store the artefact occupies** — when a change removes something it did not create, or reports it as absent:

- Separate the stores that answer "does this exist?" and ask which one decides. Git's index and `HEAD` disagree for a staged new file — the index has it, `HEAD` does not — so a test written against the index (`git ls-files`) takes the branch that assumes version control holds the path, and the restore it calls fails or does nothing. Ask `git cat-file -e "HEAD:$path"` for presence in history and the index only for what is staged; the same split appears in package manifests versus installed trees, and in a registry entry versus the artifact on disk.
- Removing the artifact is not removing the record. A file deleted from the worktree leaves its index entry behind, so `git status` reports a deletion waiting to be committed — the same residue in a new shape. Clear every store the artefact occupies as part of the removal, and make that idempotent (`|| true`) for the paths that were never registered.
- Do not decide what to undo from the current state when the goal is a pre-change state. Current dirt may predate the change, and reverting it destroys work the change never touched; only state the code itself created can be reverted safely, and any other path is reported.
- **A name derived from a lossy key is not an owner.** When the identifier a delete or an adopt step is keyed on is built by normalising or truncating user input, several inputs collapse onto one identifier, so the lookup can land on something another actor created. Require an ownership marker written when the object was created, read it before any destructive step, and refuse a mismatch; a lookup that finds nothing is the same problem one step later, so distinguish "absent" from "could not be read" and never proceed on the second.
- WARNING; BLOCKER when the wrong store makes the code act destructively — a delete taken for a restore, a restore taken for a delete, or one actor's object taken for another's.

7. **A periodic task changes nothing it did not need to change** — when a change adds or edits something that runs on a schedule (CronJob, timer, cron entry, watch loop):

- Require idempotence: a second run reports nothing to do and rewrites no secret, mints no credential and restarts no workload.
- Beware a probe that behaves differently where the task runs — a private CA, a DNS name that only resolves outside a pod: a liveness check that fails there turns reuse into "mint afresh on every run".
- Verify by running it twice and comparing the resulting state, never the exit code alone: a one-minute schedule hides the churn behind a workload that is always restarting.
- WARNING; BLOCKER when the task restarts a workload on every run.

8. **A claim of ownership covers exactly what the code wrote** — when a change decides which entries in a shared file belong to it, so it may delete them later (generated config keys, plugin or hook declarations, provisioned records, injected lines in a file the user also edits):

- Name the writer set. Every path that inserts must record the insertion at the moment it succeeds, and a path whose insert is skipped must record nothing: a helper that exits 0 for "already present" makes a bare exit-status branch claim an entry it never wrote, and the next cleanup then deletes the user's own entry of that name.
- Never re-derive ownership from the current source of truth. Comparing the entry against the declaration that produced it orphans it as soon as a release changes that declaration — a renamed command, a new URL — leaving the stale entry in place and blaming the user for it. Treating the name as the code's namespace is the same mistake from the other side: a user can reuse any name.
- Bound the claim to what the code can actually write. A name present on a second surface the code never writes to (another config file, another table) is the user's entry, whatever it is called; a sweep that deletes from every surface carrying the name deletes state the code did not create.
- Give the record a lifecycle, not just an append. Drop the claim when its artefact is confirmed gone — a claim that outlives its entry deletes a later user entry of the same name — and fail the operation when the record cannot be rewritten, rather than reporting success with the claim still standing.
- Bootstrap honestly. A run with no record proves nothing, so it must leave every pre-existing entry untouched and say so. Residue the user can remove is recoverable; a silent deletion is not.
- WARNING; BLOCKER when the deletion removes state the code did not write, or removes it while printing success.

9. **A sweep by name is anchored, and a list of "our old names" is still only a name** — when a change deletes or migrates entries by matching a name:

- Test the whole name or an anchored prefix. A fixed-string or substring search also matches mid-name, so a sweep for `db-` takes `mydb-extra` with it; anchoring with a caret under a literal match does not anchor, it looks for a literal caret.
- A hardcoded list of names the code once wrote is evidence of history, not of ownership. Whatever rule governs the live entries must govern the retired ones too — otherwise the cleanup reintroduces precisely the deletion that rule exists to prevent, on entries it can no longer attribute.
- Check the enumeration source as well as the match: a sweep that lists its candidates from the file it edits can never find a claimed entry that is already gone, so its claim is permanent. Enumeration must cover the record as well as the current state.
- WARNING; BLOCKER when a key outside the intended family would be deleted, or an unattributable entry is deleted on the strength of its name.

10. **An operation on a shared collection touches only entries the caller created** — when a change reads a store several actors write (a git index, a queue, a shared cache, a collaborative document) and then acts on what it finds there:

- Ask who created the entry, not whether it relates to the caller's arguments. An entry matched only because the caller named the other half of it belongs to whoever put it there, and completing it — deleting the source side of a rename, cancelling a paired job, closing a linked record — removes another actor's work from under them. This is decided **inside one operation**, which is what makes it a different question from the ownership record a later cleanup keeps (`concurrency-checks.md`).
- When the store cannot tell the two apart, make the completion opt-in: a flag the caller sets, or the entry named explicitly. A default that guesses produces a commit or a mutation that looks correct and carries someone else's change.
- Keep the conservative behaviour in the default path and say what the widened one does in the same description. A tool that advertises "nothing else can ride along" and then rides along on a matching name is the finding, not a documentation nit.
- Require a test for the foreign case: another actor's entry present, the caller's operation naming the related item, that entry still untouched afterwards — and a second test that the opt-in path does complete the caller's own.
- WARNING; BLOCKER when the completion publishes or destroys another actor's pending, staged or uncommitted work.

11. **Sibling writes that must agree are written atomically** — when one logical mutation writes two or more values that have to move together (a cost and the sales figure derived from it, a balance and its ledger row, a row and its denormalised copy):

- Establish where each write happens: two calls, two `update()`s, a loop over related rows. Two sequential writes are two chances to stop in between, and a guard or exception raised by the second leaves the first committed.
- Require them to be one transaction, or require the failure to leave nothing behind — and say which guarantee the code relies on. "The two calls are adjacent" is not a guarantee.
- Where a transaction is added, check what the first write already fired that the rollback cannot retract: events, queued jobs, cache invalidation, index refreshes. The transaction makes the database whole; it does not make the notifications whole.
- BLOCKER when a partial state is reachable and the second write can refuse.

12. **A side effect dispatched during a write is deferred until that write commits — along every path to it** — when a mutation emits notifications, webhooks, projection or search refreshes, queue jobs or bus commands:

- Enumerate **every** path from the write to the effect before calling it deferred: the model's own observers and events, any event the write dispatches whose listeners dispatch further work, and any static binding that maps a dispatched event to a queued command — listener tables, routing or bus configuration. Covering the call site the diff touches while a routing table still maps an event to the same effect is the commonest miss, because the mapping is the path nobody greps.
- Check each path's timing against the open transaction: work queued inside it can run for a write that later rolls back, and an external signal cannot be recalled.
- Establish what the dispatch layer already guarantees before adding a wrapper. A queue or bus that defers to commit by default makes a manual wrapper redundant, and a redundant wrapper is its own defect: it invites the opposite correction from the next reader.
- BLOCKER when a rolled-back write still emits an external effect; WARNING when the timing is unspecified and the change neither establishes nor states it.

13. **A destructive step is authorized by something unique to its owner, not by a shared name** — when a change deletes, overwrites or tears down resources it attributes by a name, label, prefix or pattern (a compose project, a namespace, a container prefix, a directory name):

- Prove the identifier cannot be shared before acting on it. A name derived from a directory or a branch is reused by a second checkout of the same repository, and a stopped sibling leaves nothing live for the name to distinguish.
- Capture ownership from the artefact while it still exists — what is attached to it, what references it — and destroy only what that evidence covers. Anything else wearing the name is kept and reported.
- Require a case with a second owner carrying the same name and a resource of its own.
- WARNING; BLOCKER when the step destroys data its owner cannot recreate.

14. **A new teardown path takes the locks and gates the existing one takes** — when the change adds a code path that removes, recreates or rewrites a resource another path already removes (a container, a service, a record, a directory):

- Find the existing removal path and read its invariants before writing the new one: the liveness gate that refuses while a user still holds the resource, the lock that serialises it against a concurrent start, the orphan semantics it relies on. A new `rm`-equivalent that checks none of them removes a resource out from under a live consumer, which is worse than leaving it standing.
- Prefer **deleting the duplicate over re-implementing the gate**: a path that already owns teardown under the right locks makes a second one a race, and the smaller change is to stop doing the second thing and say where the first one lives.
- When the consumer may still be using the resource — a process started before this release, a session that predates the change — require the removal to be deferred, not merely locked.
- WARNING; BLOCKER when the resource is shared or its removal interrupts a live consumer.

15. **A timed lock is reviewed for liveness, not only for exclusion** — when the change takes a lease, a lock with a TTL or any other claim that expires (a `Lease`, a `SET NX PX`, a row with `expires_at`):

- **The holder must keep it alive for as long as it works.** A lock taken once and never renewed is sound only if the work provably finishes inside the duration; otherwise a run longer than the TTL loses the lock mid-write while still mutating the state it was protecting. Require a renewal at a safe fraction of the duration, and require the duration to be the taker's own — a takeover that inherits the previous run's shorter one expires early.
- **A renewal or takeover is one conditional write.** Read-then-write in two calls loses the race: another run can take over in between, and the renewal then revives a claim it no longer owns. Require the write to test the state it read — the holder **and** the timestamp it last wrote — and to treat a failed test as lost, never retried blind.
- **An expired claim is never renewed.** A delayed renewal after the TTL has passed resurrects a lock a waiting run has already treated as free. Require the renewal to refuse when the remaining time is at or below zero, before it writes.
- **Acquisition fails closed.** Ask what the code does when the lock cannot be read or its timestamp cannot be parsed: reading that as "free" is the second writer the lock exists to prevent. Require "unreadable" to be a distinct state from "absent", and require the run to retry or skip rather than claim.
- **A release is bound to the holder, and only the holder.** A get-then-delete release removes whichever lock is there when it lands, a successor's included; require a conditional write or an expiry a stale renewal cannot match, and check that a renewal already in flight cannot revive the released claim.
- **A take is confirmed.** After a create or a takeover, a read that cannot confirm it must release rather than hold: otherwise the claim is held for its full duration by a run that reported failure and exited.

- WARNING; BLOCKER when two runs can hold the claim at once, or a run keeps mutating state after losing it.

16. **A temporary change records what it found, and its inverse restores exactly that** — when a change alters a state for the duration of an operation (a maintenance or read-only mode, a feature flag, a schedule disabled, a workload scaled down) and puts it back afterwards:

- The prior state has to be **read and remembered**, not assumed: a cleanup that restores "off" undoes a state somebody else set on purpose, and one that assumes "on" leaves a system serving nothing. Require the code to capture the state it found and to clear only what it set, including on every failure path.
- A state read that can fail is not a default value. An `if get … ; then` that reads an error as "absent", or `value="$(query || true)"` that reads an empty answer as "off", decides a fact nobody established: distinguish "answered no" from "could not ask", and fail when it is the latter.
- A command whose failure leaves the system changed must not have that failure ignored: `|| true`, `2>/dev/null` or `cmd || echo` on a state-changing step reports success while the state differs.
- Every failure path runs the inverse and still reports the failure; a path that reports success must have cleared the state.
- BLOCKER when the temporary state gates writes or availability and a path can skip its inverse. WARNING when the inverse exists but is best-effort on a path that reports success.

17. **A rotation's completion marker is written after its effects, and its effects never wait on what they create** — when the change rotates a credential or key shared by more than one component (secrets, certificates, tokens, plugin keys):

- Order the steps so every side effect the marker claims completed has already succeeded: restarting a workload with `rollout restart` returns immediately, so wait for the rollout (or its readiness) before recording the new hash; if anything short of completion updates the marker, a blocked rollout suppresses the next run's retry and leaves the two sides on different keys.
- Do not make the rotation wait on a resource that depends on the value being written: writing the secret needs to precede any readiness wait for a pod that mounts it, or a fresh cluster deadlocks on the secret it is about to create.
- Require idempotence under partial failure: a crash between writing one of two copies, between restarting two workloads, or between restart and marker must make the next run converge to the same state (marker stale ⇒ repeat), not strand the pair. Test each boundary.
- WARNING; BLOCKER when a partial failure or blocked rollout leaves components on different keys with no path to recover.

18. **Concurrent operations are credited only for the effect each performed** — when several in-flight operations share one mutable target (a per-user hold, a resource's single status field, one protected action) and each can observe the target's terminal state:

- A success predicate over the shared end state ("configured", "armed: false", "absent") is true for every concurrent caller once one of them completes the change, so a sibling that never performed its action observes that predicate and reports success. It also passes when an ordinary unrelated operation completed it. Require the outcome to be attributed to the operation that caused it — a per-operation completion record, a claim on the shared target only that operation can satisfy, or invalidating every sibling hold when one completes — and make the losing siblings fail rather than report the winner's success.
- Check the cleanup path for the same asymmetry: when an operation completes a shared change and a sibling still holds the setting, leaving the sibling's hold in place lets its later callback accept the already-finished end state as its own success.
- WARNING; BLOCKER when the misattributed success grants an outcome, unlocks an irreversible action, or is the only evidence the change happened.

19. **A script run by an orchestrator that does not serialise it writes a shared host path like any other concurrent writer** — when a change adds a script, hook or target that downloads, builds or stamps a shared host artefact (a build cache, generated data, a dependency tree):

- Check whether the runner can invoke it concurrently before assuming it cannot: parallel jobs, two operator terminals and two checkouts sharing one working tree all run the same hook or target at once, and a fixed download path (`.part`), output directory or stamp overwritten mid-write leaves a corrupt artefact. Do not rely on the caller to schedule it — require the script itself to take a lock covering the download, the work and the publication of the stamped result.
- Require the lock to be bounded and fail closed: wait with a timeout and abort with an actionable message, never fall through unlocked when acquisition times out.
- Re-evaluate the skip decision under the lock, so a run that waited sees the finished artefact and skips; and write the artefact's success stamp only after the complete pipeline, under the same lock, never before a step that can fail.
- WARNING; BLOCKER when concurrent runs can leave a partial or corrupt shared artefact.

20. **A cleanup of a store another controller writes pauses and drains that writer before deleting** — when a change deletes data under a path a long-running controller also reads and writes (a sync loop, a build worker, a watcher):

- Pausing or removing the controller after the delete lets an in-flight fetch or build recreate the data after cleanup and before the completion record. Quiesce the writer first — scale it down or pause it, then wait for its in-flight jobs, pods or requests to finish — and only then delete, verify absence, and resume.
- A lookup that fails while checking the controller's state is not proof it is absent; treat only a confirmed absence as safe to proceed.
- Test the ordering with an in-flight write: it must be drained before the delete and unable to repopulate the path after.
- WARNING; BLOCKER when an in-flight writer can recreate or retain data the cleanup claims removed.

21. **A mutable shared slot is replaced atomically and never deleted by a cleanup that only knows its name** — when several writers replace a name-keyed entry (a request slot, pointer file, latest manifest) while a cleanup, expiry or other actor can remove files around it:

- Keep the mutable slot as the only path keyed by the shared name; write it atomically (temp file plus rename) and publish each operation's result and data under an immutable unique id. Expiry and cleanup remove only those immutable artefacts after verifying the id — never the slot or a file keyed by the mutable name, because a replacement queued between the read and the `rm` is deleted; re-reading before deleting is still a TOCTOU. A cleanup that cannot prove ownership leaves the entry.
- An operation that finds an active slot owned by another identity leaves it untouched instead of overwriting it, replacing it only after it has expired or failed.
- Test a replacement arriving between cleanup's read and delete (and a stale session facing a new owner's active slot) and assert the new request survives.
- WARNING; BLOCKER when a cleanup or stale actor can delete or overwrite another actor's in-flight work.

22. **A concurrency bound is held until the resource it bounds is released** — when a change caps in-flight work to bound memory, file handles or connections:

- Check what the counter actually guards: a body read and parsed into in-memory buffers, then processed or uploaded after the counter is released, is unbounded again — the retained buffers outlive the limit. Hold the counter around the whole lifetime of those buffers, with release in a `finally` on every exit.
- Do the arithmetic against the platform's real limit: worst-case bytes per request times the cap, including the copies parsing and re-encoding make, not the nominal body size alone; lower either the cap or the per-request bound until the worst case fits with headroom.
- Contract-test both the refusal and the release, and keep the releasing code inside the bounded scope rather than in the reader that returns the buffers.
- WARNING; BLOCKER when concurrent maximum-sized requests can exceed the process limit.

23. **A state transition that triggers a side effect is decided by the conditional write** — when a change reads a record's current value to decide whether to notify, mail, emit or otherwise act on a change:

- Two concurrent writers read the same prior value, both write, and both act — or the second acts on a state it overwrote. Make the write itself conditional on the transition (`WHERE status <> $new`, `WHERE version = $expected`) and act only when the statement reports it changed a row; or hold a lock across the read, the write and the decision.
- Do not rely on a re-check before the write to serialise it: the gap between the check and the write is the race. The conditional predicate in the write statement is the single decision point.
- Test that a repeat of the same transition performs no side effect, and that two concurrent differing transitions each account for what the store actually holds afterwards.
- WARNING; BLOCKER when duplicate or contradictory notifications, charges or audit entries can result.

24. **A failed batch is restored losslessly and no writer adds while its write is in flight** — when a change buffers records in memory, writes them in batches and re-queues the batch on failure:

- Restore everything the batch took: a capacity cap applied during the restore silently drops the entries that do not fit, so counts come back while some keys (visitor hashes, unique ids) are lost and retries undercount. Allow the restore to exceed the cap and make the caller flush before accepting new input, or keep a separate retry queue outside the cap.
- Serialise new input against the in-flight write: while the batch is being written, another request can fill the collection and make the restore collide with it. Have producers await the in-flight flush before adding, and allow only one flush at a time, sharing its promise with callers.
- Test a failed write with the cap filled in the meantime, assert every original entry comes back, then a retry flushes them all.
- WARNING; BLOCKER when a failed write loses buffered records or double-counts on retry.

25. **A write started per request without awaiting is bounded and sized against the store's pool** — when a change fires a database or network write for every request without waiting for it:

- Bound the backlog: an unbounded queue of fire-and-forget promises grows with traffic while the store pool holds only a handful of connections, so a burst builds a memory backlog that competes with request-path operations. Buffer events and flush them in batches, or cap the pending queue and drop with a signal.
- Size the cap and flush cadence against the pool's connection limit and the store's latency, and keep the refusal path observable rather than silent.
- Test the cap: fill the queue, assert the excess is refused or reported, and assert a flush drains it in one batched write.
- WARNING; BLOCKER when a traffic burst can exhaust memory or starve the pool.

26. **A lock serialises only work run on the session that took it, against writers that take it** — when the change guards state with a database lock, a named lock or a session-scoped advisory lock:

- Establish which connection runs the guarded work. A database advisory lock belongs to the session that acquired it: taking it on one client and then running the guarded statements through a pool, or through a helper that checks out its own connection, serialises nothing — the other session runs unlocked. Run the guarded statements on the same session that holds the lock, and check every helper called inside the critical section uses it rather than opening another.
- A predicate-guarded write excludes only the writers it locked out. A `DELETE … WHERE NOT EXISTS`, a count check or a conditional insert written under a lock is raced by any writer that does not take the same lock — that writer commits between the snapshot the statement reads and the delete or insert it performs. Enumerate every writer of those rows and require each to take the same lock, or take a table or row lock (or a serializable transaction) that blocks them for the statement's duration.
- Hold the lock across the whole sequence it protects — the read that decides, the file operations and the publication — not only the database statement in the middle. Where the lock's backing service can be absent, the path must fail closed or skip, never run its statements unlocked.
- Test across two sessions: a caller taking the same lock must wait, and a writer that does not take it must be shown to break the invariant the lock claims.
- WARNING; BLOCKER when the guarded action deletes, rewrites or attributes state across processes and the lock lives on another session or is not taken by a competing writer.

27. **A reservation is one exclusive claim on a shared name, and a sweep never reaps a live attempt** — when processes claim a key in a shared directory (a pending request, a namespace, a queue slot) and a later sweep removes entries it believes abandoned:

- Scanning the directory and then writing a fresh uniquely named entry reserves nothing: two callers both observe the key free and both proceed under their own names. The claim is one exclusive creation of a stable name (`O_EXCL`, `link`, `mkdir` or a conditional write), where "already exists" means the claim was lost and the caller reads the winner back; a rename into the slot replaces unconditionally and so cannot be the claim. A per-attempt name records an attempt, it does not exclude a competitor.
- Record the cleanup identity durably before the data that derives it is minimised or removed. A cleanup marker carrying the attempt's token, written before finalisation, lets a retry remove exactly the entries the attempt created after the original record is gone; a retry with no token must not fall back to a name or holder match that can take a successor's entry.
- A sweep cannot treat a two-step creation as abandoned: an entry whose companion is not written yet belongs to a live attempt. Age entries by a window longer than the creation path, or a lease the author renews, and move the candidate aside before inspecting it so a replacement at the path is not the one unlinked.
- Test the interleavings: two concurrent claims produce one winner; a sweep between an attempt's two steps leaves it alive; a retry with the marker removes its reservations and no newer one.
- WARNING; BLOCKER when two callers can both hold the claim, or a sweep can delete another attempt's live entry.

28. **A step an event triggers does not depend on another handler of the same event having finished** — when the change adds work to a routine that fires on the same event as another (two CI workflows on one merge, a webhook handler beside a scheduler, two consumers of one message):

- Event-driven handlers are not ordered. Each one must gate on the state it needs — check readiness and skip with a warning, or defer — or the work belongs in the same ordered path as the effect it depends on. A step that assumes a sibling handler's effect can run first and write against a target the sibling has not prepared, or fail the event for a legitimately pending step.
- Enumerate the handlers the event starts and ask which of them can finish second; an order that holds only by chance is the defect.
- Test the gate: with the dependency absent the step must report and change nothing, not fail the event or write against an unprepared target.
- WARNING; BLOCKER when the out-of-order run leaves partially applied state or takes a running system down.

29. **A decision two parallel units each take from shared state is taken once** — when two jobs, steps or workers run concurrently and each reads shared state to decide what to do (reuse or build, skip or apply, claim or release):

- Both units read before either writes: the second sees the state as the first leaves it, and the two reach opposite decisions from the same input — one reuses what the other is about to replace. Take the decision once, in a single unit or step, and hand it down, or serialise the units so only one reads before the other writes.
- Ask whether the thing looked up can appear mid-decision (a partner record, a tag, a marker, a lock row): seeing it present at the second read and absent at the first is the ordinary case, not a contradiction.
- Test the interleaving: shared state changes between the deciding unit's first and second read.
- WARNING; BLOCKER when the split decision leaves two halves that must agree inconsistent.
