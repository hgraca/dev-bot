---
name: review-concurrency-checks
description: "Review checks: writers, locks, races, atomicity and ownership."
---

# Concurrency Checks

Read when the diff writes state another process can also write.

Numbered 1..14 within this file. Report a finding with the check's
own text, not its number, because numbers differ between slices.

1. **TOCTOU / concurrent modification** — after an external/network call, **re-read (with lock) and verify the input still matches** before persisting; never write a stale model captured before the call.

- **A transition between two writers is claimed, not checked.** Where a write can race another writer of the same record, a read followed by a save loses whichever writer lands second. Require the transition as one conditional write (`UPDATE … WHERE <expected state>`, zero rows meaning the claim was lost) or a row lock both writers take, and require the losing path to abandon its work rather than overwrite the winner's.
- **The race test must come from another session.** A test that changes the record on the same connection — or inside the test's own transaction — proves the branch runs, not that the guard holds: it passes against a read-then-write implementation too. Require a second connection for the competing write, or a direct check of the store's snapshot-versus-locking-read semantics, and ask which one the test does.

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
