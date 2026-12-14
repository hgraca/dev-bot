// Unit tests for the idle pass's pure decisions: which message ended the turn,
// the parts the validator reads, and the marker that gets published.

import { describe, test, expect } from "bun:test";
import {
    claimsWait,
    isCheckedStatus,
    lastAssistantMessage,
    markerForReport,
    markerFromOutput,
    textParts,
    turnMessages,
    waitEvidenceParts,
} from "./idle";

function message(role: string, parts: unknown[] = []): Record<string, unknown> {
    return { info: { role, id: `${role}-id` }, parts };
}

describe("lastAssistantMessage", () => {
    test("returns the last assistant message among mixed roles", () => {
        const messages = [
            message("user"),
            message("assistant"),
            message("user"),
            message("assistant"),
        ];
        expect(lastAssistantMessage(messages)).toBe(messages[3]);
    });

    test("skips a trailing non-assistant message", () => {
        const messages = [message("assistant"), message("user")];
        expect(lastAssistantMessage(messages)).toBe(messages[0]);
    });

    test("returns undefined when there is no assistant message", () => {
        expect(lastAssistantMessage([message("user")])).toBeUndefined();
    });

    test("returns undefined for non-array input", () => {
        expect(lastAssistantMessage(undefined)).toBeUndefined();
    });

    test("reads a top-level role as well as info.role", () => {
        // The turn rule accepts both spellings, so the two must not disagree on a
        // payload one of them claims to support.
        expect(
            lastAssistantMessage([{ role: "assistant", parts: [] }]),
        ).toEqual({ role: "assistant", parts: [] });
    });
});

describe("turnMessages", () => {
    const user = { info: { role: "user", id: "u" }, parts: [] };
    const assistant = { info: { role: "assistant", id: "a" }, parts: [] };

    test("keeps everything after the last user message", () => {
        const a1 = { info: { role: "assistant", id: "a1" }, parts: [] };
        const a2 = { info: { role: "assistant", id: "a2" }, parts: [] };
        expect(turnMessages([user, a1, a2])).toEqual([a1, a2]);
        expect(turnMessages([user, a1, user, a2])).toEqual([a2]);
    });

    test("a delegation raised before the last user message is not in the turn", () => {
        const turn = turnMessages([user, assistant, user, assistant]);
        expect(turn).toHaveLength(1);
        expect(turn[0]).toBe(assistant);
    });

    test("an empty turn stays empty", () => {
        expect(turnMessages([user])).toEqual([]);
        expect(turnMessages([])).toEqual([]);
    });

    test("a single message is its own turn", () => {
        expect(turnMessages(assistant)).toEqual([assistant]);
        expect(turnMessages(undefined)).toEqual([]);
        expect(turnMessages("nonsense")).toEqual([]);
    });

    test("a non-object element never enters the turn", () => {
        expect(turnMessages([user, 5, assistant])).toEqual([assistant]);
    });
});

describe("textParts", () => {
    test("keeps text parts and drops the rest", () => {
        expect(
            textParts({
                parts: [
                    { type: "tool", state: "completed" },
                    { type: "text", text: "hi" },
                ],
            }),
        ).toEqual([{ type: "text", text: "hi" }]);
    });

    test("coerces missing text to an empty string", () => {
        expect(textParts({ parts: [{ type: "text" }] })).toEqual([
            { type: "text", text: "" },
        ]);
    });

    test("returns an empty list when there are no parts", () => {
        expect(textParts({})).toEqual([]);
    });
});

describe("waitEvidenceParts", () => {
    test("flattens a tool part's status and background flag", () => {
        const message = {
            parts: [
                { type: "text", text: "hi" },
                {
                    type: "tool",
                    tool: "bash",
                    state: { status: "completed", input: { background: true } },
                },
            ],
        };
        expect(waitEvidenceParts(message)).toEqual([
            {
                type: "tool",
                tool: "bash",
                status: "completed",
                background: true,
            },
        ]);
    });

    test("reads a v2 tool part, which names the tool `name`", () => {
        const parts = waitEvidenceParts({
            parts: [
                {
                    type: "tool",
                    name: "shell",
                    state: { status: "completed", input: { background: true } },
                },
            ],
        });
        expect(parts).toEqual([
            {
                type: "tool",
                tool: "shell",
                status: "completed",
                background: true,
            },
        ]);
    });

    test("reads a string state, as some harness shapes report it", () => {
        expect(
            waitEvidenceParts({
                parts: [
                    { type: "tool", tool: "pty_spawn", state: "completed" },
                ],
            }),
        ).toEqual([
            {
                type: "tool",
                tool: "pty_spawn",
                status: "completed",
                background: false,
            },
        ]);
    });

    test("lowercases the tool name and lifts run_in_background into background", () => {
        // Claude Code names the delegation `Task` and flags it `run_in_background`.
        const parts = waitEvidenceParts({
            parts: [
                {
                    type: "tool",
                    name: "Task",
                    state: {
                        status: "completed",
                        input: { run_in_background: true },
                    },
                },
            ],
        });
        expect(parts).toEqual([
            {
                type: "tool",
                tool: "task",
                status: "completed",
                background: true,
            },
        ]);
    });

    test("reads a flattened part's own status and background before nested state", () => {
        // The idle hook writes this shape into the validator's file, so an errored
        // or backgrounded call must survive the second normalisation.
        const parts = waitEvidenceParts({
            parts: [
                {
                    type: "tool",
                    tool: "Task",
                    status: "error",
                    background: true,
                },
            ],
        });
        expect(parts).toEqual([
            { type: "tool", tool: "task", status: "error", background: true },
        ]);
    });

    test("treats a background string as backgrounded", () => {
        const parts = waitEvidenceParts({
            parts: [
                {
                    type: "tool",
                    tool: "shell",
                    state: {
                        status: "completed",
                        input: { background: "true" },
                    },
                },
            ],
        });
        expect(parts[0].background).toBe(true);
    });

    test("keeps a failed part visible so the validator can reject it", () => {
        const parts = waitEvidenceParts({
            parts: [
                { type: "tool", tool: "pty_spawn", state: { status: "error" } },
            ],
        });
        expect(parts).toEqual([
            {
                type: "tool",
                tool: "pty_spawn",
                status: "error",
                background: false,
            },
        ]);
    });

    test("returns nothing for a text-only message", () => {
        expect(
            waitEvidenceParts({ parts: [{ type: "text", text: "x" }] }),
        ).toEqual([]);
        expect(waitEvidenceParts(undefined)).toEqual([]);
    });
});

describe("claimsWait", () => {
    test("true only when the marker leads the last non-empty line", () => {
        expect(claimsWait("Waiting.\n[WAITING_FOR_PTY]")).toBe(true);
        expect(claimsWait("Waiting.\n[WAITING_FOR_PTY]\n\n")).toBe(true);
        expect(
            claimsWait(
                "The [WAITING_FOR_PTY] marker asserts a wait.\n[FINISHED]",
            ),
        ).toBe(false);
        expect(claimsWait("No marker at all.")).toBe(false);
        expect(claimsWait("")).toBe(false);
    });

    test("ignores a trailing fenced block, as the validator does", () => {
        expect(claimsWait("Waiting.\n[WAITING_FOR_PTY]\n```")).toBe(true);
    });
});

describe("isCheckedStatus", () => {
    test("a pass (0) or a finding (1, 3) marks the message checked", () => {
        expect(isCheckedStatus(0)).toBe(true);
        expect(isCheckedStatus(1)).toBe(true);
        expect(isCheckedStatus(3)).toBe(true);
    });
    test("a failed invocation (2 or null) stays retryable", () => {
        expect(isCheckedStatus(2)).toBe(false);
        expect(isCheckedStatus(null)).toBe(false);
        expect(isCheckedStatus(undefined)).toBe(false);
    });
});

describe("markerFromOutput", () => {
    test("reads the terminal marker the validator named", () => {
        expect(
            markerFromOutput(
                "[agent-communication] OK — terminal marker found: BLOCKED",
            ),
        ).toBe("BLOCKED");
    });

    test("reads a marker whose name carries an underscore", () => {
        expect(
            markerFromOutput("OK — terminal marker found: NEEDS_INPUT"),
        ).toBe("NEEDS_INPUT");
    });

    test("returns nothing when the pass line names no terminal marker", () => {
        expect(markerFromOutput("OK — terminal marker found")).toBeUndefined();
    });

    test("returns nothing for a finding or empty output", () => {
        expect(
            markerFromOutput('Missing terminal marker. Last line: "hello"'),
        ).toBeUndefined();
        expect(markerFromOutput("")).toBeUndefined();
    });
});

describe("markerForReport", () => {
    test("a pass publishes the marker it named", () => {
        expect(markerForReport(0, "OK — terminal marker found: FINISHED")).toBe(
            "FINISHED",
        );
    });

    test("a pass with no terminal marker publishes none, so the token clears", () => {
        expect(
            markerForReport(0, "OK — terminal marker found"),
        ).toBeUndefined();
    });

    test("a finding clears rather than naming the message's marker", () => {
        expect(
            markerForReport(1, "OK — terminal marker found: BLOCKED"),
        ).toBeUndefined();
    });

    test("a failed invocation publishes nothing at all", () => {
        expect(markerForReport(2, "")).toBeUndefined();
        expect(markerForReport(null, "")).toBeUndefined();
    });
});
