---
name: review-shell-checks
description: "Review checks: exit codes, pipelines, argv, timeouts and portability."
---

# Shell Checks

Read when the diff touches scripts, CLIs, a Makefile or workflows.

Numbered 1..31 within this file. Report a finding with the check's
own text, not its number, because numbers differ between slices.

1. **A documented command runs under the shell mode it will run in** — when the change ships a shell recipe in a document, runbook or skill:

- Read the block as a script under `set -euo pipefail`, the mode these procedures declare. Every step must survive a stage that legitimately exits non-zero **and** still fail when a stage fails unexpectedly: `cmd | filter || true` swallows the upstream failure as readily as the filter's no-match, so guard the command whose status is expected, not the pipeline.
- A step that must fail — a dry run whose editor aborts, a probe signalling "nothing there" by exiting non-zero — needs its status allowed explicitly **and** its intended effect verified (expected output present, target unchanged). A tolerated non-zero alone cannot distinguish the intended abort from a failure that happened before the step's own work.
- Read the block as the shell will run it — the parsing, the redirections, the exit status of each stage. Prose reliably describes recipes that cannot execute, so a recipe that cannot execute is the finding.
- Run it only when reading cannot settle that, folded into the single scoped run step 0 allows, and never a destructive recipe during a review.
- WARNING; BLOCKER when the recipe performs an irreversible or history-rewriting action.

2. **A timeout budget survives every boundary it crosses, and exceeds the wait it wraps** — when the change adds a call that may block for a long time (a poller, a watch, a deploy or rollout wait):

- Enumerate every bound on the call: the tool's own deadline, the client's request timeout, the server's or harness's per-tool default, the proxy's idle timeout. The **smallest** one decides — a generous `--timeout` behind a shorter server default dies at the server's value, and the caller sees a transport death or a generic "killed" instead of the exit code the tool would have returned.
- Require the outer bound to **exceed the inner wait it contains**, with headroom for the documented "re-run once longer" path, and a test asserting the relation. The two values live in different files and drift silently; a literal pin on one side does not notice the other moving.
- Check the tool's own calls as well: an HTTP or CLI timeout that is not clamped to the time left lets one call overshoot the deadline, and an overshoot caused by the deadline must report the timeout exit code, not a runtime error.
- WARNING; BLOCKER when the outer bound is the one that fires, making the documented contract unreachable through its advertised interface.

3. **A new external dependency is portable to every supported platform** — when the change shells out to a binary or relies on a flag:

- Check the command exists on each supported platform, not only the one under test. GNU `timeout` is absent on macOS; prefer the repository's own `timeout`/`gtimeout` fallback or an equivalent bounded call. A budget that is correct (SKILL.md step 42) can still be enforced by a mechanism that is not there.
- A failure hidden behind `|| true` or a discarded exit code turns "not installed" into "feature silently off". Distinguish the two, or bound the call in the process instead.
- Record the platform each path was verified on, so a later reader knows what was actually exercised.
- A bare command line is a portability hazard of its own: BSD/macOS `mktemp` requires a template (`mktemp -d "${TMPDIR:-/tmp}/name.XXXXXX"`), while GNU accepts none — check the exact invocation and its arguments on each supported platform, not just the tool's presence.
- WARNING; BLOCKER when the feature is silently inert on a platform the project supports.

4. **A target named on the command line is not configured by naming it** — when the change documents or writes a command that selects an object by identifier (a project, a context, an environment, a workspace, a cluster) and then acts on it:

- Separate the **selector** the tool accepts from the **configuration** it still resolves from the caller, usually a file found from the current directory. A selector that matches is not a load: `docker compose -p <project> down` reads whichever compose file the working directory resolves to, so run from a checkout carrying its own file it validates the wrong stack, and once the directory holding the original file is gone there is nothing left to load.
- Prefer the route that needs neither, where the tool offers one: acting on the resources through the metadata the tool itself stamps on them (labels, tags, annotations) works with no file and no working directory, and is what the selector path does internally.
- Test the removal case explicitly — "select it, then tear it down" stops working exactly when the directory that declared it no longer exists, which is when such commands are run.
- WARNING; BLOCKER when the command destroys state or reaches a target the reader did not name.

5. **A value that reaches a shell is data, never syntax** — when a change passes a value (a branch, a tag, a path, user input) into a shell command line, a Makefile recipe or a generated script:

- Pass it out of band — an environment variable, an argv list — or quote it for the shell that parses it. Substitution into a recipe is not quoting: one apostrophe closes the string, and a `$(…)` in the value runs.
- An argument that also names an existing command or target is a second trap: a positional value accepted beside a real target keeps that target's own prerequisites, so the command runs the target **and** the argument. Check the value against the command's names and refuse, naming the alternative spelling.
- Validate the value against the grammar it must satisfy — a ref format, a path segment, an identifier — and reject rather than sanitise.
- WARNING; BLOCKER when the value is attacker-influenced or the command is destructive.

6. **A wrapper allow-list is a sample, not a boundary** — when a scan, guard or sanitiser enumerates the commands that can carry or re-execute another command:

- Treat every such list as incomplete by construction. Check it against the shell's own builtins that re-execute their arguments (`command`, `builtin`, `exec`, `eval`) and the wrappers the platform adds (`env`, `xargs`, `sudo`, `su`, `timeout`, `nohup`, container and remote clients) — a builtin missing from the list is the cheapest bypass there is, because it needs no argument mangling at all.
- Prefer the grammar over the enumeration: the command position is reached by skipping leading assignments and option/value pairs, so derive it rather than matching names, and say what the scan does with a token it does not recognise.
- Read the claims written around the list. "Blocks every form", "the only route", "cannot be bypassed" are claims about a boundary the list does not provide; scope them to the forms the scan recognises and let the enforcement rest on something that is not an enumeration.
- Check the false-positive direction too: a value belonging to an option is not the option itself, so `-o +refspec` must not be read as a forced refspec, and a path argument must not be read as a flag.
- WARNING; BLOCKER when a security control's guarantee rests on the list, or when a miss lets a prohibited operation through unchanged.

7. **An operand that looks like an option is passed after `--`** — when a command receives a value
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

8. **A parsed command's output is trusted only after its exit status and shape agree** — when a test, script or tool runs an external command and uses what it printed:

- Treat a non-zero exit as "no result", never as data. Output written before a failure still parses, so the caller proceeds on a half-built answer and reports success for a command that failed.
- Validate the parsed value against the contract the reader depends on — an object, the required keys, their types, non-empty values — before indexing into it. A document of the wrong shape then reads as absent instead of raising.
- Require a case per rejection: non-zero exit, empty output, and each shape the parser would otherwise accept.
- A command whose output feeds a loop through process substitution (`while ... < <(cmd)`) or a pipeline loses the command's exit status, so an unreadable input leaves empty output that reads as success. Capture the output with a checked substitution or propagate the status, fail closed on an unreadable or missing input, and prove the unreadable case fails rather than yielding empty data.
- WARNING; BLOCKER when a failure reported as success feeds a later decision.

9. **A number is normalised and bounded before it reaches arithmetic** — when a change converts a string from arguments, configuration or data into an integer:

- Normalise before computing. A digit string with a leading zero is octal to some shells and an error to others, so a value the validator accepted fails at the arithmetic instead of at the validation.
- Bound the magnitude against the limit the value must satisfy **before** multiplying, dividing or shifting. An integer that overflows wraps to a negative, slips past a maximum check, and the caller acts on nonsense.
- Require a case for a leading-zero value, an oversized value, and the largest accepted value.
- WARNING; BLOCKER when the result gates a wait, a size, a price or a limit.

10. **A value promised as one line rejects embedded line breaks** — when a change prints, logs or returns text its caller reads as a single line (a status line, a progress line, a machine-parsed field):

- Reject or normalise `\n` and `\r` in every part interpolated into it, at the boundary where the text enters rather than at the renderer.
- Follow the consumer: a caller that splits on lines turns one value into two records, and a completion notification or a tab-separated digest breaks without an error.
- Require a case with a newline in each interpolated argument.
- WARNING; BLOCKER when the split line becomes a record another step acts on.

11. **A preflight runs before the first destructive effect** — when a script deletes, rewrites or migrates state and validates its inputs partway through:

- Order the steps by consequence, not by topic: every validation whose failure must leave the world untouched runs before the first delete, write or remote mutation. A guard placed beside the work it explains, but after an earlier destructive step, permits exactly the half-torn-down state it exists to prevent.
- Enumerate the script's destructive steps and the values its later steps need (a credential, a target URL, an issuer, a namespace), and require each to be checked at the top, or the destructive action to be deferred below every check.
- Pin the order in a test: assert the guard's line precedes the first destructive call, so a later edit cannot reorder them silently.
- WARNING; BLOCKER when a failure leaves partial, unrecoverable state.

12. **A value a script acts on is the caller's exact value** — when a script sources a defaults file (`.env`, a shared config) and derives a value from an input:

- Preserve whether the caller set the variable, not only its text: `${VAR:-default}` treats a set-but-empty value as unset, and sourcing a file after it replaces the caller's choice. Record with `${VAR+x}` before the source and restore after, including the empty case.
- Strip a suffix from the end, not from the first occurrence: `${VAR%%/a/*}` removes at the earliest `/a/`, so a value that contains `/a/` earlier loses the middle. Remove the exact final segment (`${VAR%/a/<last>}`) and test an input whose prefix repeats the delimiter.
- Feed the derived value back through the same validator the consumer applies; a derivation that silently changes the value is worse than a refusal.
- WARNING; BLOCKER when the value selects a target the script then mutates or destroys.

13. **A wrapper passes the values the command it runs reads** — when the change adds a target, task or script that invokes another script:

- A Make variable is not an environment variable: `make target VAR=x` sets a value the recipe's child sees only if the recipe forwards it (`VAR="$(VAR)" ./script`) or the Makefile exports it. A child reading `${VAR:-default}` then silently runs the default while the caller believes it chose the behaviour.
- Enumerate the child's environment reads and confirm the wrapper forwards each one, or refuses the override instead of accepting it and dropping it.
- WARNING; BLOCKER when the dropped value selects the object (a cluster, environment, namespace or tag) the wrapper then acts on.

14. **A configurable value reaches the thing that consumes it, or the knob is refused** — when the change adds an override (an image tag, a chart or schema version, a name, a key) for something a manifest or consumer fixes:

- Trace the value from the flag to the resource that actually uses it. Building or importing under a custom name while the deployment keeps requesting the fixed one is a silent no-op: the command reports success and the consumer still runs the old value.
- Prefer refusing the override when the consumer cannot take it. An accepted-but-ignored override is worse than none, because the caller believes it changed the outcome.
- WARNING; BLOCKER when the command reports success while the consumer runs the old value.

15. **A wait for readiness asserts the inputs the consumer reads, not that the object exists** — when a script or deployment waits on a dependency before starting a consumer of it (a Secret a workload reads, a config map, a datastore):

- Check the wait's predicate against the consumer's required inputs — the keys and their types — not the object's name. Existence passes while a required key is absent, and the consumer then fails to start after the wait reported success.
- Treat an older shape of the object as the realistic case: an upgrade carries a Secret written by an earlier version, missing a key added later. Require the keys, and let the step that reconciles them run before the consumer starts.
- WARNING; BLOCKER when the wait gates a rollout the caller then reports as ready.

16. **A shell wrapper's exec target and advertised identity name the entrypoint that exists** — when the change adds a wrapper script or renames the file, command or module it fronts:

- Verify the path the wrapper `exec`s exists and is this module's own entry point, not a sibling that happens to exist; a rename updates the `exec` line, the wrapper's declared name and description (its metadata branch), and the usage line together.
- Pin it with a test that names the expected target — or runs the wrapper's metadata/usage branch — rather than one that only checks that some file is there.
- WARNING; BLOCKER when every invocation dies before the entry point loads.

17. **An env-file sync detects keys with every grammar the consumer's parser accepts** — when a script decides whether a configuration key is already defined before appending or replacing it:

- Match the forms the consumer's parser accepts, not only the bare `KEY=` line: many dotenv parsers allow leading whitespace, an `export ` prefix and whitespace around `=`, and ignore comment lines. A check like `grep -q "^KEY="` misses those, appends a second assignment, and last-assignment-wins loading overrides the value that was already configured.
- Match with a pattern equivalent to the parser (for example `^[[:space:]]*(export[[:space:]]+)?KEY[[:space:]]*=`), ignore blank and `#` comment lines, and keep the existing value untouched.
- Require tests for whitespace-prefixed, `export`-prefixed and spaced assignments, and for a key that only appears in a comment.
- WARNING; BLOCKER when the appended duplicate can replace a credential or a user's configured value.

18. **A script authenticates with a credential the running service honours, after the service picked up the new configuration** — when a script (a reset, a seed, a reconciliation) logs in to a service whose credentials it or an earlier step just wrote:

- A boot-time bootstrap credential is created once at first start and does not follow the secret rotated later: a script that authenticates with it breaks as soon as the value changes. Authenticate with a credential the service reads continuously (a service-account client secret), or prove the bootstrap flow updates the stored credential.
- Run the step after every workload it depends on has restarted with the new values and reported ready; an earlier run authenticates against the old process's state.
- Pin both properties in a test: the credential kind, and the ordering against the workload restart.
- WARNING; BLOCKER when a credential rotation leaves the script unable to authenticate at all.

19. **A bulk destructive command's partial success is named, not collapsed into one failure** — when a step removes, stops or deletes several items with one command whose exit status is aggregate (`docker rm -f $ids`, `rm` with several paths, a loop that aborts on the first error):

- A batch command can remove some items and still exit non-zero; treating its non-zero status as "nothing changed" leaves the report silent about what was destroyed. Require each item to be removed separately and its own result reported, or the successful removals recorded as they happen before a failure is reported.
- Require the failure path to name both the items removed and the items that could not be removed, so the report is accurate under partial success.
- Name the report the caller depends on: a sweep that prints what it removed must still name the removed items when the batch is only partly successful.
- WARNING; BLOCKER when the report omits a destructive change the step actually made.

20. **A new workflow does not duplicate an existing one on the same trigger and purpose** — when a change adds or enables a CI workflow or automation file (a managed workflow, a sync, a scheduled job):

- List the existing files that react to the same event and perform the same action (approve, merge, label, build, deploy) before accepting the new one. Two workflows on the same trigger doing the same thing run concurrently: both approve and both merge, racing on the same review or push.
- Require the old one removed, consolidated or retargeted in the same change, including the references to it (badges, docs, branch-protection check names).
- WARNING; BLOCKER when the overlapping pair mutates the same object — a review, a merge, a label, a deployment.

21. **A workflow branch is reachable under its declared triggers** — when a change adds a condition or range keyed on an event payload field (`github.event.*`):

- Check the field exists for at least one `on:` trigger: `github.event.before` exists only on `push`, `pull_request.base` only on `pull_request`-family events. A branch gated on a field no declared trigger provides is dead code, and the protection it claims to add never runs.
- When the intent is to protect pushes, add the trigger in the same change; otherwise remove the dead branch and its comments so the workflow does not imply coverage it lacks.
- WARNING; BLOCKER when the unreachable branch is the only guard a stated property relies on.

22. **A privileged workflow accounts for the token it acts with and the code it runs** — when a change adds or edits a workflow with write permissions on a privileged event (`pull_request_target`, `contents: write`, `pull-requests: write`, merging, approving or pushing):

- Events created using `GITHUB_TOKEN` do not trigger further workflows: a merge or push performed with that token suppresses the `push`-triggered pipelines (deploy, main-branch analysis) that depend on it. Use an App installation token or PAT for the write whose downstream workflows must run, and say in the change that the extra secret is required.
- Third-party actions in that job execute with the job's write permissions and secrets: require them pinned to an immutable commit SHA, not a mutable tag or branch.
- Check the trigger's branch filter matches where the repository runs its required checks; a branch with no required checks lets the job approve and merge without a test gate.
- WARNING; BLOCKER when the job can merge or push with a token whose side effects skip a required downstream pipeline.

23. **A read loop does not treat EOF without a trailing newline as failure** — when the change scans files or lines with `read` — a `while read` loop, or `read -r x < file` feeding a scan guard:

- `read` fills the variable but exits 1 when the file's last line has no trailing newline, so `|| continue`, `|| break` or a loop condition keyed on that status silently drops a file's final line — or the whole file when its only line is that line.
- Keep the value and ignore the EOF status: capture the line first, then test the value for emptiness or run the scan on it. Require a check over a file whose last line has no newline; a guard written `read ... || continue` is the finding.
- WARNING; BLOCKER when the dropped file is the one the scan exists to check — a script missing its required header, a one-line config.

24. **An external checker's non-zero status has two meanings — separate findings from failure** — when a change runs a linter, validator or checker and reads its output (a machine-readable report, an exit code):

- One status is expected: the tool exits non-zero when it found issues, with its findings on stdout. Another is operational failure: a bad invocation, a crashed binary, or output that is not the report. Capture the status and the output separately, and branch on the documented semantics — treat the findings status as data and everything else as a failure that is reported.
- Never let the failure branch fall back to an empty findings report: "no findings" and "could not run" must produce different results, or an audit that broke reads as a pass. Validate a machine-readable payload before embedding it; a first-character or non-empty check is not validation.
- Require a test per branch: the findings status with a well-formed report, and a failure status or malformed payload that lands on the error path.
- WARNING; BLOCKER when the fallback turns a broken checker into a clean audit.

25. **A count is computed at the granularity its label promises** — when a change reports a number derived from command or listing output (`git status --porcelain`, directory listings, per-line output):

- Output can collapse items: `git status --porcelain` prints an untracked directory as one entry unless `-uall` is passed, and a listing may stop at a depth or deduplicate. A count documented as "files changed" must enumerate at file granularity, or the label must name the unit it actually counts (entries).
- Require a case where one entry collapses several items — an untracked directory holding two files — and assert the documented number.
- WARNING.

26. **A refusal the CLI exists to print is reachable for the input it describes** — when a change adds argument parsing or a validation branch to a CLI:

- Required operands are enforced during parsing, before the body runs: a positional declared `nargs="+"`, or a required option, makes the parser exit with its own message for exactly the degenerate input a later branch was written to refuse, so the command that branch names never reaches the caller. Declare the operand optional long enough for the refusal to run — or decide before parsing — and keep the requirement in a body validation the message can explain.
- Exercise the branch against its own input shape — no operands, no value — and assert the intended message and exit status, not only the call that carries operands and succeeds.
- WARNING; BLOCKER when the documented refusal can never be reached through the advertised interface.

27. **A helper that touches a shared path keeps the identity and modes its consumers run with** — when the change adds a script or command an operator runs (possibly as root or another user) against state a service also reads or writes (a shared volume, a state directory, a credentials or record file):

- Treat the path's owner, group and mode as part of the interface. A directory narrowed to `700`, or a file created with `600` by the operator's uid, locks out a service running as another uid; a file created under the operator's umask can expose it to users the service's group should exclude. Preserve the owner, group and mode the service expects, or run the operation as that identity.
- Enumerate the service's next read and write and confirm both still succeed — a helper that writes the record but leaves it unreadable has not completed the step. Test as the service's user, or assert the resulting owner and mode.
- Do not solve it by widening the mode either: keep the narrowest permissions both parties need.
- WARNING; BLOCKER when the service can no longer read or update its own state, or the helper exposes it to an unrelated user.

28. **A workflow forwards the version it pins to the action that installs it** — when a change pins a tool or runtime version in a workflow (a matrix `php-version`, an `env:` value, a job-level default) and a step installs it through a composite or third-party action:

- Confirm the step's `with:` passes that value through (`php-version: ${{ matrix.php-version }}`). An action falls back to its own default when the input is absent, so a matrix value never forwarded leaves the step installing a floating version while its label claims the pin.
- Follow every other caller of the same action in the repository: a second workflow invoking it without the input keeps its floating default too. Pass the pin to every caller, or change the action's default itself.
- WARNING; BLOCKER when the unpinned path determines what a security pin or release build installs.

29. **A cleanup removes only the artefacts it generated, and a directory only when that empties it** — when a change sweeps state a previous version wrote (a legacy cache, an index, a generated config directory):

- Delete the exact files the old version generated. A recursive removal of the containing directory also takes files the tool never wrote, so the directory goes only once removing those files leaves it empty — and name the files the generator actually produces.
- Account for every sidecar the generator creates beside them (a write-ahead log, a shared-memory file, a lock, a temp file): those survive the primary file and leave the directory non-empty, so an empty-directory check silently never fires and the remnants come back untracked.
- Test both sides: the generated file is gone, and an unrelated file in the same directory survives with the directory intact.
- WARNING; BLOCKER when the sweep deletes content the tool never wrote.

30. **A rewrite of a user-editable file validates every marker pair before rewriting** — when a change removes or rewrites a marked section of a file the user also edits (an exclude file, a config block, an injected script block):

- Locate the pair by line boundaries and remove exactly that span. A line-scanning state machine that re-enters on any start marker deletes the rest of the file when a duplicate or orphan marker follows a balanced section, and a preflight that checks only the first start against a later end marker misses it.
- Refuse an unbalanced pair and change nothing — fail closed rather than deleting from the first start to the end of the file.
- Test a file carrying a duplicate start marker, a file with an unbalanced section and one with an orphan end marker: text outside the first balanced pair must stay untouched.
- Recognise **every marker name the mechanism writes**, not only the one this change adds — another module's block shares the file — and refuse a marker whose opening and closing forms disagree; a family left out of the validator is cut as unrelated text or accepted as balanced.
- WARNING; BLOCKER when the file is user-owned and a malformed pair deletes unrelated lines.

31. **A new distinct exit status reaches every caller that branches on the script's status** — when a change gives a script, helper or Makefile recipe a new exit code or verdict:

- Enumerate every caller that inspects the status and check each handles the new code: a caller written `cmd || fallback` treats all non-zero statuses alike, so a code carrying its own instruction is swallowed by a fallback that cannot act on it and reports success with the condition still in place.
- A code meaning "fix the input first" must reach the user as that message instead of the generic fallback; the handling of the existing codes stays unchanged.
- Require a test or check per caller shape, or one pinning the new code against the generic non-zero path.
- WARNING; BLOCKER when the swallowed code leaves the reported condition unresolved while the caller succeeds.
