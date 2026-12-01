---
date: 2026-12-01
keywords: ["shell", "heredoc", "here-document", "quoting"]
aliases: ["nested heredoc", "PY terminator", "truncated command"]
trigger-on: ["shell-heredoc-write", "python-via-heredoc"]
---

## A nested heredoc terminator silently truncates the command you wrote

Writing a shell command whose Python heredoc contains *another* heredoc with the same terminator (`python3 - <<'PY' … subprocess/dockerfile text containing <<'PY' … PY … PY`) ends the outer heredoc at the inner `PY`. Everything after it is executed as shell — imports become commands, `p.write_text(...)` becomes a command — and the edit you thought you made never happens. It can surface as an unrelated permission or guard rejection rather than a syntax error, which is what makes it expensive: the failure names a different thing than the cause. Two habits avoid it: give every nested heredoc a distinct terminator (`<<'RECORD_MAP'`), and for programmatic file edits prefer the editor tool over `python3 - <<'EOF'` — no shell parses the content, so quoting and terminators cannot bite.
