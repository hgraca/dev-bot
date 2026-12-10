#!/usr/bin/env python3
# ---
# description: Rebuild the last assistant turn of a Claude Code transcript as validator messages
# ---
# =============================================================================
# src/agentic/agent-communication/tools/claudecode-idle.py
# Claude Code writes one JSONL record per content block, repeating the message
# id (src/harnesses/claudecode/stats.py documents the shape). The turn ends at
# the last assistant message and starts after the last real user instruction —
# a user record carrying only tool results is the harness answering a call, not
# a new instruction, so a backgrounded delegation stays inside the turn.
#
# The turn is emitted as one validator message per record: a delegation and the
# text that ends the turn are never in the same message, and judging one
# message alone reports a legitimate pause as unbacked.
#
# Transcripts grow for the life of a session, so the file is read from its end:
# a bounded window that widens until the whole turn is inside it.
# =============================================================================

import argparse
import json
import os
import sys

WINDOW_BYTES = 256 * 1024
# A turn larger than this is pathological; stop widening and accept it.
MAX_WINDOW_BYTES = 8 * 1024 * 1024


def _records(path, window):
    """Message dicts inside the trailing window, oldest first.

    Assistant and user messages are both kept: the turn starts at the last user
    instruction, so a window that does not reach one cannot be shown to hold the
    whole turn.

    Returns the records and whether the window started mid-file, which is how a
    scan knows the turn may continue before what it read.
    """
    size = os.path.getsize(path)
    start = max(0, size - window)
    with open(path, "rb") as fh:
        fh.seek(start)
        chunk = fh.read()
    if start > 0:
        # The first line is a fragment of a record outside the window.
        newline = chunk.find(b"\n")
        chunk = chunk[newline + 1 :] if newline != -1 else b""

    out = []
    for line in chunk.splitlines():
        if not line.strip():
            continue
        try:
            record = json.loads(line)
        except ValueError:
            continue
        if not isinstance(record, dict):
            continue
        message = record.get("message") if isinstance(record.get("message"), dict) else {}
        role = message.get("role") or record.get("type") or ""
        if role in ("assistant", "user"):
            out.append(message)
    return out, start > 0


def _blocks(message):
    content = message.get("content")
    if isinstance(content, list):
        return [block for block in content if isinstance(block, dict)]
    return []


def _is_user_prompt(message):
    """A user record that carries an instruction, not only a tool's answer."""
    if message.get("role") != "user":
        return False
    content = message.get("content")
    if isinstance(content, str):
        return bool(content.strip())
    blocks = _blocks(message)
    # A record with no blocks is the user speaking; tool results are the harness.
    return not blocks or any(block.get("type") != "tool_result" for block in blocks)


def _message_for(record, errored):
    """One record as one validator message: its own text, its own tool calls."""
    texts, tools = [], []
    for block in _blocks(record):
        kind = block.get("type")
        if kind == "text":
            texts.append(str(block.get("text") or ""))
        elif kind == "tool_use":
            args = block.get("input") if isinstance(block.get("input"), dict) else {}
            # The validator's wait check knows `bash`/`shell`, not `Bash`, and
            # reads a flattened status — the same shape the v2 hook writes.
            tools.append(
                {
                    "type": "tool",
                    "tool": str(block.get("name") or "").lower(),
                    "status": "error" if str(block.get("id")) in errored else "completed",
                    "background": bool(args.get("background") or args.get("run_in_background")),
                }
            )
    return {"info": {"role": "assistant"}, "parts": [{"type": "text", "text": "\n".join(texts)}] + tools}


def last_turn(path):
    """The messages of the transcript's last turn, oldest first."""
    size = os.path.getsize(path)
    window = min(WINDOW_BYTES, size)
    while True:
        records, truncated = _records(path, window)
        end = None
        for i in range(len(records) - 1, -1, -1):
            if records[i].get("role") == "assistant":
                end = i
                break
        start = None
        if end is not None:
            for i in range(end - 1, -1, -1):
                if _is_user_prompt(records[i]):
                    start = i
                    break
        # A truncated window that never reaches an instruction may be missing
        # the start of the turn: widen rather than publish a partial one.
        if not truncated or start is not None:
            break
        # Nothing left to read, or at the cap: a partial turn is not published.
        if window >= size or window >= MAX_WINDOW_BYTES:
            return []
        window = min(window * 2, size, MAX_WINDOW_BYTES)

    if end is None:
        return []
    window = records[(start + 1) if start is not None else 0 :]
    turn = [r for r in window if r.get("role") == "assistant"]
    if not turn:
        return []

    # A user record carries a call's outcome, so errors come from the whole
    # window; an errored call is not evidence the validator may accept.
    errored = {
        str(block.get("tool_use_id")): True
        for record in window
        for block in _blocks(record)
        if block.get("type") == "tool_result" and block.get("is_error")
    }
    return [_message_for(record, errored) for record in turn]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--transcript", required=True)
    args = parser.parse_args()

    messages = last_turn(args.transcript)
    if not messages:
        return 0
    text = "\n".join(part["text"] for m in messages for part in m["parts"] if part["type"] == "text")
    if not text.strip() and not any(part["type"] == "tool" for m in messages for part in m["parts"]):
        return 0
    json.dump(messages, sys.stdout)
    return 0


if __name__ == "__main__":
    sys.exit(main())
