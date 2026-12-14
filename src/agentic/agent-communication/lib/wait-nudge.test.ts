// Unit tests for the turn-ender nudge: a claim with
// nothing behind it earns one sentence.

import { describe, test, expect } from "bun:test";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
    NUDGE_TEXT,
    SUBAGENT_NUDGE_TEXT,
    subagentClaimNudge,
    waitClaimNudge,
} from "./wait-nudge";
import { textParts, turnMessages, waitEvidenceParts } from "./idle";

const SESSION = "ses_1";
const own = {
    kind: "shell",
    sessionID: SESSION,
    shellID: "sh_1",
    command: "make test",
};

describe("waitClaimNudge", () => {
    test("nudges when the marker ends the message and nothing of ours runs", () => {
        expect(
            waitClaimNudge(
                "Waiting on the deploy.\n[WAITING_FOR_PTY]",
                [],
                SESSION,
            ),
        ).toBe(NUDGE_TEXT);
    });

    test("stays quiet while this session's shell is still running", () => {
        expect(
            waitClaimNudge("Waiting.\n[WAITING_FOR_PTY]", [own], SESSION),
        ).toBeNull();
    });

    test("an entry the host does not tag still backs a pty claim", () => {
        expect(
            waitClaimNudge(
                "Waiting.\n[WAITING_FOR_PTY]",
                [{ sessionID: SESSION }],
                SESSION,
            ),
        ).toBeNull();
    });

    test("a running delegation backs no pty claim — that is the other marker", () => {
        const background = [
            {
                kind: "subagent",
                sessionID: SESSION,
                childSessionID: "ses_2",
                agent: "scout",
            },
        ];
        expect(waitClaimNudge("[WAITING_FOR_PTY]", background, SESSION)).toBe(
            NUDGE_TEXT,
        );
    });

    test("nudges while only a descendant's work runs — it wakes the descendant, not us", () => {
        const background = [
            {
                kind: "shell",
                sessionID: "ses_child",
                shellID: "sh_2",
                command: "x",
            },
        ];
        expect(waitClaimNudge("[WAITING_FOR_PTY]", background, SESSION)).toBe(
            NUDGE_TEXT,
        );
    });

    test("stays quiet for a marker that is not the wait claim", () => {
        expect(
            waitClaimNudge("Done for now.\n[BLOCKED]", [], SESSION),
        ).toBeNull();
    });

    test("stays quiet with no marker at all", () => {
        expect(
            waitClaimNudge("Just an ordinary turn.", [], SESSION),
        ).toBeNull();
    });

    test("stays quiet when the marker is only quoted — a claim leads the last line", () => {
        // The repository's own prose mentions the marker on nearly every turn.
        expect(
            waitClaimNudge(
                "The [WAITING_FOR_PTY] marker asserts a running wait.\n[FINISHED]",
                [],
                SESSION,
            ),
        ).toBeNull();
    });

    test("nudges when the marker follows a stripped trailing fence", () => {
        expect(
            waitClaimNudge("Waiting.\n[WAITING_FOR_PTY]\n```", [], SESSION),
        ).toBe(NUDGE_TEXT);
    });

    test("stays quiet when the harness reports no background state at all", () => {
        expect(
            waitClaimNudge("[WAITING_FOR_PTY]", undefined, SESSION),
        ).toBeNull();
    });

    test("stays quiet for empty text", () => {
        expect(waitClaimNudge("", [], SESSION)).toBeNull();
    });
});

describe("parity with the validator", () => {
    test("the validator prints exactly NUDGE_TEXT for the same turn", () => {
        // The v2 plugin imports the constant, the Stop hook reads the script's
        // stderr: anything but equality leaves one host saying something else.
        const dir = mkdtempSync(join(tmpdir(), "wait-nudge-"));
        const file = join(dir, "message.json");
        writeFileSync(
            file,
            JSON.stringify({
                info: { role: "assistant" },
                parts: [
                    { type: "text", text: "Waiting.\n\n[WAITING_FOR_PTY]" },
                ],
            }),
        );

        const tool = join(
            import.meta.dir,
            "../tools/agent-communication.mcp.sh",
        );
        const run = Bun.spawnSync([
            "bash",
            tool,
            "--msg-file",
            file,
            "--require-wait",
        ]);
        rmSync(dir, { recursive: true, force: true });

        expect(run.exitCode).toBe(3);
        expect(run.stderr.toString().trim()).toBe(NUDGE_TEXT);
    });

    test("the validator prints exactly SUBAGENT_NUDGE_TEXT for the same turn", () => {
        const dir = mkdtempSync(join(tmpdir(), "wait-nudge-"));
        const file = join(dir, "message.json");
        writeFileSync(
            file,
            JSON.stringify({
                info: { role: "assistant" },
                parts: [
                    {
                        type: "text",
                        text: "Waiting.\n\n[WAITING_FOR_SUBAGENT]",
                    },
                ],
            }),
        );

        const tool = join(
            import.meta.dir,
            "../tools/agent-communication.mcp.sh",
        );
        const run = Bun.spawnSync([
            "bash",
            tool,
            "--msg-file",
            file,
            "--require-wait",
        ]);
        rmSync(dir, { recursive: true, force: true });

        expect(run.exitCode).toBe(3);
        expect(run.stderr.toString().trim()).toBe(SUBAGENT_NUDGE_TEXT);
    });

    test("a completed delegation satisfies both readers on the same message", () => {
        // The host's background list cannot see a child that already finished.
        // The nudge reads the raw v2 block, the validator the flattened part the
        // hook writes, so this pins the mapping on both sides at once.
        const text = "Scout is gathering.\n\n[WAITING_FOR_SUBAGENT]";
        const raw = turn(text, [
            { type: "tool", name: "subagent", state: { status: "completed" } },
        ]);
        const flattened = {
            info: { role: "assistant" },
            parts: [{ type: "text", text }, ...waitEvidenceParts(raw)],
        };

        const dir = mkdtempSync(join(tmpdir(), "wait-nudge-"));
        const file = join(dir, "message.json");
        const tool = join(
            import.meta.dir,
            "../tools/agent-communication.mcp.sh",
        );
        const runTo = (message: unknown) => {
            writeFileSync(file, JSON.stringify(message));
            return Bun.spawnSync([
                "bash",
                tool,
                "--msg-file",
                file,
                "--require-wait",
            ]);
        };

        const run = runTo(flattened);
        expect(run.exitCode).toBe(0);
        expect(subagentClaimNudge(raw)).toBeNull();

        // The same turn without the call: both readers must say unbacked.
        const bare = turn(text);
        const bareRun = runTo({
            info: { role: "assistant" },
            parts: [{ type: "text", text }],
        });
        rmSync(dir, { recursive: true, force: true });

        expect(bareRun.exitCode).toBe(3);
        expect(subagentClaimNudge(bare)).toBe(SUBAGENT_NUDGE_TEXT);
    });

    // The turn rule is implemented twice — `turnMessages` in TypeScript, `scope`
    // in jq — so each shape is asserted against both readers at once. A later edit
    // to either copy is then caught by the pair disagreeing.
    function runOn(messages: unknown) {
        const dir = mkdtempSync(join(tmpdir(), "wait-nudge-"));
        const file = join(dir, "message.json");
        writeFileSync(file, JSON.stringify(messages));
        const tool = join(
            import.meta.dir,
            "../tools/agent-communication.mcp.sh",
        );
        const run = Bun.spawnSync([
            "bash",
            tool,
            "--msg-file",
            file,
            "--require-wait",
        ]);
        rmSync(dir, { recursive: true, force: true });
        return run;
    }

    function asValidatorEntries(messages: any[]) {
        // Reality: the hook hands over the turn's messages, each flattened as one
        // assistant entry. The jq `scope` then sees no user boundary to cut at,
        // exactly as `turnMessages` already cut it on this side.
        return turnMessages(messages).map((message) => ({
            info: { role: "assistant" },
            parts: [...textParts(message), ...waitEvidenceParts(message)],
        }));
    }

    const delegation = {
        type: "tool",
        name: "subagent",
        state: { status: "completed" },
    };
    const prompt = {
        info: { role: "user" },
        parts: [{ type: "text", text: "go" }],
    };
    const claim = "[WAITING_FOR_SUBAGENT]";

    test("both readers back a delegation raised earlier in the same turn", () => {
        const messages = [
            prompt,
            turn("Running scout.", [delegation]),
            turn(claim),
        ];

        expect(subagentClaimNudge(messages)).toBeNull();
        expect(runOn(asValidatorEntries(messages)).exitCode).toBe(0);
    });

    test("both readers reject a delegation from an earlier turn", () => {
        const messages = [
            prompt,
            turn("Running scout.", [delegation]),
            {
                info: { role: "user" },
                parts: [{ type: "text", text: "next thing" }],
            },
            turn(claim),
        ];

        expect(subagentClaimNudge(messages)).toBe(SUBAGENT_NUDGE_TEXT);
        expect(runOn(asValidatorEntries(messages)).exitCode).toBe(3);
    });

    test("both readers stay quiet on an empty turn", () => {
        expect(subagentClaimNudge([])).toBeNull();
        expect(runOn([]).exitCode).toBe(0);
    });

    test("both readers stay quiet when the turn ends on a user entry", () => {
        const messages = [prompt, turn("Running scout.", [delegation]), prompt];

        expect(subagentClaimNudge(messages)).toBeNull();
        expect(runOn(asValidatorEntries(messages)).exitCode).toBe(0);
    });
});

function turn(text: string, parts: unknown[] = []): any {
    return {
        info: { role: "assistant" },
        parts: [{ type: "text", text }, ...parts],
    };
}

describe("subagentClaimNudge", () => {
    const call = {
        type: "tool",
        name: "subagent",
        state: { status: "completed" },
    };

    test("nudges when the marker ends the message and nothing was delegated", () => {
        expect(subagentClaimNudge(turn("[WAITING_FOR_SUBAGENT]"))).toBe(
            SUBAGENT_NUDGE_TEXT,
        );
    });

    test("stays quiet when the message carries a completed delegation", () => {
        expect(
            subagentClaimNudge(turn("[WAITING_FOR_SUBAGENT]", [call])),
        ).toBeNull();
    });

    test("a failed delegation is not a delegation", () => {
        const failed = {
            type: "tool",
            name: "subagent",
            state: { status: "error" },
        };
        expect(
            subagentClaimNudge(turn("[WAITING_FOR_SUBAGENT]", [failed])),
        ).toBe(SUBAGENT_NUDGE_TEXT);
    });

    test("a backgrounded shell does not back a delegation claim", () => {
        const shell = {
            type: "tool",
            name: "shell",
            state: { status: "completed", input: { background: true } },
        };
        expect(
            subagentClaimNudge(turn("[WAITING_FOR_SUBAGENT]", [shell])),
        ).toBe(SUBAGENT_NUDGE_TEXT);
    });

    test("a background task call backs the claim", () => {
        // Claude Code's async delegation reaches the predicate as `task`.
        const task = {
            type: "tool",
            name: "Task",
            state: { status: "completed", input: { run_in_background: true } },
        };
        expect(
            subagentClaimNudge(turn("[WAITING_FOR_SUBAGENT]", [task])),
        ).toBeNull();
    });

    test("a blocking task call backs nothing", () => {
        const task = {
            type: "tool",
            name: "Task",
            state: { status: "completed", input: {} },
        };
        expect(subagentClaimNudge(turn("[WAITING_FOR_SUBAGENT]", [task]))).toBe(
            SUBAGENT_NUDGE_TEXT,
        );
    });

    test("stays quiet when there is no message to judge", () => {
        expect(subagentClaimNudge(undefined)).toBeNull();
    });

    test("stays quiet for another marker", () => {
        expect(subagentClaimNudge(turn("Done.\n[BLOCKED]"))).toBeNull();
    });

    test("stays quiet when the wait marker ends the message instead", () => {
        // One turn ends on one marker; the delegation check must not judge a pty claim.
        expect(
            subagentClaimNudge(turn("Waiting.\n[WAITING_FOR_PTY]")),
        ).toBeNull();
    });
});
