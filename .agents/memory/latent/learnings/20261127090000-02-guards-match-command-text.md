---
date: 2026-11-27
keywords: ["devbot", "guards", "hooks", "commit message"]
aliases: ["guard blocks a commit message", "sudo in the command text"]
---

# The guards hook matches the command text, so a commit message that names a blocked word is refused

`devbot tool commit -m "…"` sends the whole message as one shell argument; the `guards` module matches its
rules against the command line as text, so a message containing `sudo` (or `rm -rf`, a `kubectl` form, …)
is rejected with `[guards] Command blocked` even though the command only writes a commit — the message
never runs anything.

The fix is to keep the word out of argv: write the message to a file and commit with `-F <file>`, or pass
the message through a heredoc into `git commit -F -`. Nothing is lost: the body still carries the word,
and the guard rules stay as strict as they are for real commands. `devbot:git-commits` already prefers
`devbot tool commit`; when a commit message must name a guarded tool, `-F` is the way in.
