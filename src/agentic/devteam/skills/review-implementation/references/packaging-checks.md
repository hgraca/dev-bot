---
name: review-packaging-checks
description: "Review checks: builds, artifacts, generated files, vendoring and delivery."
---

# Packaging Checks

Read when the diff touches CI, a Dockerfile, a generated file or a checkout.

Numbered 1..21 within this file. Report a finding with the check's
own text, not its number, because numbers differ between slices.

1. **A cached build artifact is invalidated when its inputs change** — when the change alters what a cached artifact is built from (an image's Dockerfile, extension or runtime versions, a lockfile, a toolchain pin) and something reuses that artifact by name — a build step that skips when the tag exists, a compose file pinned to a tag, a cache key, a prebuilt binary path:

- Verify the name or key changes with the inputs: a version in the tag, a content hash in the cache key, or an explicit rebuild step. A skip-if-exists guard keyed on a name the change leaves untouched keeps serving the old artifact to every environment that already built it.
- Ask what an **existing** environment does after pulling the change, not only a fresh one: the stale artifact meets the new requirements (an exact extension pin, a new runtime version) and fails, while CI and fresh checkouts, which always build from scratch, stay green.
- WARNING; BLOCKER when the stale artifact cannot satisfy a requirement the same change introduces.

2. **A reused checkout is validated, never borrowed on trust** — when a procedure reuses an existing worktree, clone or checkout another run may own (a standing-PR branch, a cached build directory, a shared temp tree):

- Require the reuse to prove the checkout is clean and at the fetched tip before writing into it; a dirty or diverged checkout carries another session's staged changes or commits into the new commit. When the proof fails, use a fresh detached worktree or report and stop.
- Check the failure mode the reuse creates: a reaped path git still registers, a branch checked out elsewhere, a worktree that cannot be removed. A fresh detached worktree avoids all three.
- WARNING; BLOCKER when the new commit can include another session's work or lose it.

3. **A path is resolved before it is checked, copied or staged** — when ownership, ignore rules or repository identity differ across a symlink (a vault link into a shared store, a linked worktree, a bind-mounted directory):

- Verify the operation uses the resolved physical target, not the path the caller named. `check-ignore`, copy and `git add` must all see the same target-relative path; a symlink checked in one repository and staged in another either fails as ignored or lands in the wrong tree.
- Ask which repository owns the resolved path and which repository the command runs against, and test the path through the link. Resolving late — after the check but before the copy — is the same defect.
- Decide **how much** of the path to resolve. When the path names a place to look (a directory the change reads or writes inside), resolve it whole. When it names the object itself, resolve the directory chain and keep the basename: a tracked symlink is an entry in its own right, and the listing that the code compares against reports the link's path, not its target. Resolving the final component turns `link -> target` into `target`, so the computed name no longer equals the one every listing returns and the match silently misses.
- WARNING; BLOCKER when the miss silently drops the item or commits it to the wrong repository.

4. **A validated path is canonicalised before it is validated** — when the change accepts a filesystem path (a mount root, a workspace, an output directory) and enforces a boundary on it:

- Normalise **first**, then apply every rule to the normalised value, and iterate the normalisation to a fixed point: one pass leaves `//`, `//foo/`, a trailing separator after stripping, and `.`/`..` segments intact, and a check satisfied by the raw form passes a value the boundary was meant to reject.
- Refuse the filesystem root explicitly. A rule written only as "must be absolute and non-empty" accepts `/` — and `/` is the one value that turns a scoped mount into the whole host.
- Require a test per rejected form, including the canonicalised aliases of a rejected value; a guard proven only against its literal example is a comment.
- WARNING; BLOCKER when the value reaches a bind mount, a delete, or a path the process writes through.

5. **A rewrite pass over a template is idempotent, complete, and loud about what it missed** — when the change substitutes, renames or re-homes values inside a copied artifact (a rendered manifest, a generated config, a snapshot, a scaffolded file):

- **Match every spelling the source can legally carry.** A token appears hyphenated, underscored, host-qualified, or bare depending on which field holds it, and a pass that names one form scopes the fields it happened to look at. Enumerate the spellings, derive the list from the artifact rather than from the one line that revealed the problem, and rewrite all of them in the same pass.
- **Rewrite each match once.** Run the pass left to right over a single buffer, or make the replacement not re-match its own output. A pass applied per key over its own result substitutes twice, and the second application silently produces a name no other component looks for.
- **Fail loudly on what it could not rewrite.** A key the pass was asked to scope but did not find is the whole defect: report it and fail. A pass that skips absent keys exits 0, leaves the copied value naming the source, and the environment then shares state with it while every log line reads as success.
- **Do not require what the artifact cannot express.** The mirror image is as damaging: a key demanded of every application fails the ones that legitimately have none, so the requirement is derived from the artifact, not asserted over the set.
- Require a test per spelling, one asserting the pass is idempotent, and one asserting the absent-key case fails.
- WARNING; BLOCKER when the value the pass leaves behind names shared infrastructure, another environment, or another tenant.

6. **A change-detection gate reads the inputs the action consumes** — when a change decides whether to rebuild, re-apply or re-publish by comparing recorded state against a revision:

- Compare the thing the action actually reads. A build that runs from the working tree while the gate diffs `HEAD`, or a publish that copies the checkout while the gate compares commits, is satisfied by uncommitted edits — and then records the clean revision over an artifact that contains them, so every later run trusts it.
- Refuse what the gate cannot see: reject a dirty input under the paths the action consumes rather than proceeding, and prove the refusal with a test.
- WARNING; BLOCKER when the action ships or deploys what the gate has just declared unchanged.

7. **A served artefact has one writer, and it is not the tier that runs untrusted code** — when a change introduces or moves a path that is built or served:

- Name the writer of the served artefact and prove nothing else can write it. A build that can write its own "already built" marker or the served tree can vouch for a commit it did not build, and can serve whatever it likes.
- Keep the untrusted tier's reach minimal: the clone, the marker, the served tree and every credential should be outside its mount and its environment, and it should be handed an exported tree rather than a repository.
- Prefer a controller-owned publish (stage beside the target, rename over it) to in-place mutation, so a failed or killed build leaves the last good artefact serving.
- WARNING; BLOCKER when the tier that runs untrusted code can write what is served.

8. **Moving what is served ships with a migration for what already exists** — when the served path or artefact layout changes:

- Ask what an installation built by the previous version serves after the deploy. It holds the old artefacts, not the new one, and a skip condition that compares only a revision marker will never rebuild it — every existing tenant answers nothing while a fresh environment is green.
- Require the migration explicitly (promote what is already built, or force one rebuild) and test it against a pre-change layout, never only from scratch.
- WARNING; BLOCKER when the deploy leaves existing installations serving nothing.

9. **A mirror step makes the destination equal the source, never merely newer** — when a change copies a tree into another location (a publish or staging step, an artifact export, a deploy bundle assembled by copying):

- Check the copy is a **sync**, not an addition: a recursive copy that overwrites without deleting leaves every file the source no longer has, so content removed in the change keeps being served from the destination. The destination must be a function of the source alone, minus what is deliberately excluded.
- Verify each exclusion is still intended and still protected: an exclude that keeps local state (a directory another party writes) is the one thing allowed to survive, and it must be excluded from the delete as well as from the copy — an exclude honoured only by the copy deletes the very state it protects.
- Ask what a **re-run** produces after a deletion in the source, not only what a first run produces into an empty destination. That second run is the ordinary case for a cache or a checkout the step reuses.
- WARNING; BLOCKER when the stale artifact is what the artifact's consumers serve.

10. **A file the change vendors or links is matched by its exact name somewhere** — when a change adds third-party files whose consumer reads a fixed filename, extension or directory shape (a skill manifest, a plugin descriptor, a config file a tool globs for):

- Read the consumer's matching rule, not the producer's intent. An exact-name lookup — `find -name X`, `[ -f dir/X ]`, a loader that derives identity from the filename — is case-sensitive on Linux, and a name that differs only in case is a miss that reports nothing.

- Check the artefact that actually ships. List the upstream tree and confirm the exact spelling of every file the consumer needs, extension case included; the documentation and the intended layout both describe the canonical spelling.
- Prove the whole path end to end with an input in its upstream form: harvested, linked, then discovered by every consumer the change wires. A fixture that writes the canonical spelling into the test proves the happy path only, and stays green while the real artefact is invisible.
- WARNING; BLOCKER when a consumer silently omits the artefact and reports success.

11. **An artefact is inspected without being executed when running it can act** — when a change enumerates files, plugins, servers or tools by invoking each one:

- Decide whether the artefact describes itself or does something before calling it. A wrapper that falls through to `exec` starts a real process, and a discovery sweep is not a place to start services or reach the network.
- Inspect statically where the artefact is untrusted — read it, match the declared header, skip the paths known not to answer — and assert that skipped set exactly, so an artefact that later becomes inspectable fails the check instead of staying skipped.
- Require the check to prove the exemption still holds, not only that the path exists.
- WARNING; BLOCKER when the execution can start a long-lived process, touch the network, or write.

12. **Every carrier of a declared constraint is covered by the mechanism that enforces it** — when the change states one constraint in several places (a version floor, a minimum toolchain, a required flag, a per-file header) and adds a single mechanism to enforce it:

- Enumerate every carrier — each header, doc sentence and entry-point banner — and prove, file by file, that it inherits or applies the mechanism. A file that repeats the claim but never loads the guard, or loads it only after the code it constrains, is the finding, and the shared coverage that satisfies its siblings hides it.
- Verify the mechanism is reachable on the file's own execution path: a tool documented to be run directly may not pass through the wrapper that enforces.
- Require a check that fails on a carrier the mechanism does not cover, not only one that proves the mechanism works where it is present.
- WARNING; BLOCKER when the uncovered carrier is an entry point a user or agent is told to run directly.

13. **A window closed at one step is not closed at the next, so the whole write sequence is walked** — when the change hardens a file it creates, writes and publishes (a temp file, a lock, a cache entry, a record swapped in by rename):

- Walk the sequence step by step against the single threat the change names: create, write, set the mode, publish. `mkstemp` closes only the create step — a following `> "$tmp"` reopens the **pathname**, so a swapped symlink captures the write; `chmod "$tmp"` after the descriptor closed follows a link re-planted in between; `rm -f` before `mv` leaves a window in which the destination is re-planted, and `mv` moves the file _into_ a symlinked directory instead of replacing the link.
- Prefer the sequence that never reopens a name: keep the descriptor, set the mode on it, and publish with a primitive that renames the entry (`os.replace`, `rename(2)`) rather than one that interprets the destination.
- Require a test per step the threat names — a planted symlink at the temp path, at the destination, and a directory symlink at the destination.
- WARNING; BLOCKER when the change is presented as removing a symlink or write-through risk and any step still leaves one.

14. **A suppression outlives its reason only until the suppressed thing is used** — when the change starts using a dependency, extension, API or code path that a static-analysis config declares unused or ignored (a dependency analyser, a linter disable, an ignored error code, an allow-list): find the suppressions naming it and remove the stale entry, because an analyser configured to ignore an "unused" package fails the build the moment that package is genuinely used — turning a green job red without touching the analysed code. WARNING; the build fails until the stale entry is removed.

15. **A step declared non-fatal stays off the command that creates what it needs** — when text or code declares that a later step's failure costs only that step (an assignee, a label, a reviewer request, a notification applied once the object exists):

- Enumerate **every documented form** of the sequence, including the raw fallback written for when a helper tool or wrapper is unavailable, and check the later step's flag appears on none of the earlier commands. A helper that assigns after creating while its documented fallback passes `--assignee` to the create command states a guarantee only one of the two paths honours, and the fallback is exactly the path a reader takes when the helper is missing.
- Verify the guarantee against the platform's own ordering, never the flag's name: a client may apply post-create mutations after creation on the hosted product and resolve them before it on an enterprise edition, where the same flag aborts the creation. Name the host the guarantee holds for, or keep the step off the create command entirely.
- Require the guard to pin the split rather than the whole section: the invocation carries the flag, and the create command carries none. An assertion that only looks for the flag anywhere in the section is satisfied by the fallback.
- WARNING; BLOCKER when the documented path can destroy the object the sequence exists to create.

16. **A build-time credential arrives through a channel the build records** — when a change feeds a secret into a container build (an install step authenticating to a private registry or a proprietary package, an API token, a licence key):

- The channel decides what survives into the image. An `ARG` or `ENV` is recorded in the image history and in the metadata of every layer it precedes; only a mounted secret stays out. Require the secret to be mounted and the Dockerfile to read it from the mount path.
- Check both ends of the change, because half a migration is silent in both directions: a caller moved to a mount while the Dockerfile still declares an `ARG` leaves the value empty and the authenticated install runs unauthenticated, and a Dockerfile moved to a mount while a caller still passes a build argument records the secret the change was meant to hide. Enumerate every caller — the pipeline, a compose file, a local script — and verify each one uses the channel the Dockerfile reads.
- A tool that persists what it was given (a package manager writing an auth file, a config command baking a token into a manifest) keeps that content in the layer it ran in, and removing the file in a later `RUN` leaves the earlier layer intact. Require the write and its removal in the same layer, or the tool pointed at a path outside the image.
- WARNING; BLOCKER when the credential reaches a published image, or when the mismatched channel leaves the build authenticating with an empty value.

17. **A generated artefact is a function of its source, not of the previous output** — when a change adds or edits something a generator writes into an artefact that can already exist (a rendered manifest, a scaffolded config, a generated script, a snapshot):

- Ask what a rerun over the existing artefact produces. A generator that copies the artefact it finds and patches it, or skips a block once its marker is present, never applies what the change adds: the fresh render gets it, every rerun keeps the old content, and the environments that already have the artefact keep the old shape while a clean run is green.
- Require the rerun's output to equal a fresh render's — the generative path rewrites the artefact from its source, or migrates the part it reuses — and a test that renders twice over one directory and asserts the second result equals the first, seeded with the pre-change artefact so the migration is the thing exercised.
- Check the template the tool writes for a missing artefact too: it must carry every key the tool now reads, or the file it creates is born without the setting and its reader falls back without saying so.
- WARNING; BLOCKER when the artefact is one an environment already runs.

18. **A destructive cleanup owns what it recorded, never what it recognises by name** — when the change removes files from a checkout another party also edits:

- Attribution is a record, not a resemblance. A path that also exists in the tool's own package is not proof the tool wrote the consumer's copy: a project may keep its own file under the same name, and a same-named file it never created is deleted for ever. Require the deletion to consult a record of what the tool wrote, and to leave a path no run recorded alone.
- When a legacy layout must be cleaned anyway, gate it on a mode the old copy only ran in and state that in the change; a bare name match is not enough, and a consumer that hand-maintains the same files reports it as data loss.
- Enforce containment for the **writes** as well as the deletions: refuse a destination that is a symlink (a copy through it overwrites the target), a destination a directory already holds (the copy lands inside it and reports success), and one whose nearest existing parent resolves outside the project.
- Do not let one failed copy abort the run: the cleanup and the record must still execute, or earlier steps' files are left half-synced with no record of it.
- WARNING; BLOCKER when a consumer file the tool never wrote can be deleted, or a write can land outside the project.

19. **A dependency manifest edit leaves the lock's section membership in agreement** — when the change moves a package between a manifest's runtime and development sets (or edits it by hand): the committed lock must record that package in the matching section, because a production install (`--no-dev`, `--omit=dev`, `--production`) installs only the runtime set. A package the manifest requires but the lock still lists as development is absent at runtime, and the failure surfaces only where dev dependencies are not installed. Regenerate the lock in the same change and verify with a production-mode install or the manifest validator. WARNING; BLOCKER when a package the runtime code loads is left in the development section of the lock.

20. **Every runtime the shipped entry point invokes is declared by the installer and prerequisite check** — when a change adds an entry point that shells out to a runtime (a stack binary, interpreter or build tool), the module's installer and prerequisite script must require it too:

- Grep every executable the new path calls — a direct command, `command -v`, a shebang interpreter — and confirm each is checked at install and prerequisite time, failing with a clear message that names the install command. A toolkit dependency assumed present on the developer machine is absent on a consumer's and surfaces only when the first session starts the entry point.
- Add a test for the missing-runtime path, and keep the guard before any cheap work it would repeat.
- When the toolkit ships a shared helper that installs and PATHs the runtime (a provisioner other modules call), the prerequisite and installer call that helper instead of failing on `command -v`: prerequisite scripts run before any module installer, so an unconditional fatal check blocks every fresh install even though the shared installer would have provisioned it. Fail only when the helper cannot make the runtime available, and make the runtime's global package bin reachable before reporting success.
- Do not introduce a runtime beyond the module's declared prerequisites for a verification step (e.g. calling `python3` from a Bun-only installer to parse JSON); use POSIX tools or the declared runtime.
- WARNING; BLOCKER when the missing runtime surfaces only at first use while install reports success.

21. **A pinned download URL names the asset the producer actually publishes** — when a change adds or edits a download URL for a pinned release asset (a tarball, an archive, a package path):

- Verify the URL's exact path against the producer's published asset list — the release or package listing's download URLs and digests — not against the shape of a neighbouring line. The version in a URL is templated; the filename is the producer's own choice and may carry a prefix, a suffix or a different directory scheme, so a path built by pattern from the version can point at nothing while every assertion that only checks the version appears stays green.
- Confirm any digest the change pins beside the URL belongs to that same asset entry, and that the version literal comes from the single pin.
- Exercise the fetch when no test of the change does: a static assertion over the file, a render or a lint pass never runs the download, so the wrong path surfaces only at build time. State the build or fetch that was run and its exit status.
- WARNING; BLOCKER when the pinned download fails or would fetch bytes other than the pinned digest.

22. **A regenerated file does not regress a version another update already advanced** — when a change overwrites a generated or managed file from a template or source (a sync, a copy, a scaffold):

- Diff the version pins the replaced file carried against the new copy (`uses: owner/action@vX`, image tags, dependency pins). A template lagging a dependabot-made upgrade silently downgrades it.
- Require the template or source raised in the same change (or the downgrade stated and justified), never the consumer copy edited alone — the next sync would revert it again.
- WARNING; BLOCKER when the downgrade drops a fix or returns the artefact to a known-bad version.

23. **A dependency change keeps every tool the repository's own targets invoke** — when a manifest or lock change adds, upgrades or removes packages (a dependency bump, dropped transitive dependencies):

- List the binaries and packages the repo's scripts, Makefile targets and CI steps invoke, and confirm each remains installed under the new resolution. An upgrade can drop transitive dependencies the consumer's own targets relied on.
- Declare the tools the repository invokes directly in its manifest (for example root `require-dev`) in the same change, or remove the call.
- WARNING; BLOCKER when a target CI or a documented workflow runs now fails on a missing binary.

24. **An install or upgrade selects and verifies the artifact it just produced, at the version new features need** — when the change adds a version-gated flag or upgrades a third-party CLI:

- Resolve the binary the new code will execute, not whichever copy `command -v` finds first: an older install earlier on PATH shadows the freshly installed one, so the installer must prepend/link the new location and the caller must verify its version before using a flag that older builds reject.
- Check the minimum version the feature requires (e.g. `--rerank` needs >= 0.4.0) and upgrade/refuse an older binary rather than letting every later invocation fail with an unknown option.
- In the reverse direction, a test double for a package manager or installer must write to the path the installer contract expects (`$BUN_INSTALL/bin`, npm's prefix), or the passing test proves only the fixture's own assumptions.
- WARNING; BLOCKER when an old binary stays selected and every call fails.
