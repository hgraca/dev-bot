---
name: review-shell-checks
description: "Review checks: exit codes, pipelines, argv, timeouts and portability."
---

# Shell Checks

Read when the diff touches scripts, CLIs, a Makefile or workflows.

Numbered 1..10 within this file. Report a finding with the check's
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
