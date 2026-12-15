---
date: 2026-12-14
keywords: ["php", "cli", "-r", "semicolon", "probe"]
aliases: ["php -r parse error", "unexpected end of file in Command line code"]
---

## `php -r` needs a trailing semicolon, and without it exits 255 printing only a parse error

`php -r 'echo 1'` fails on the PHP 8.5.13 builds used here with `PHP Parse error: syntax error, unexpected end of file in Command line code on line 1` and exit code 255; `php -r 'echo 1;'` works. It cost real time during an investigation: a diagnostic probe that omitted the semicolon reported "the binary rejected the probe with exit 255", which read as evidence that the runner's PHP was broken rather than as a bug in the probe.

Rule: every `-r` snippet ends with `;` (or a full statement), and when a `-r` probe fails, print the parse output _and_ re-run the same one-liner with the semicolon before drawing any conclusion about the interpreter. When the code itself is a heredoc, the missing semicolon shows up as `unexpected end of file, expecting "," or ";"` — that variant is unambiguous.
