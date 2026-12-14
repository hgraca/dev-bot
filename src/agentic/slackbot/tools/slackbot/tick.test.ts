import { describe, expect, test } from "bun:test";

import type { SlackbotProject } from "./config.ts";
import { runTick, type SlackTickDeps } from "./tick.ts";

const project = (
    name: string,
    prompts: SlackbotProject["config"]["prompts"] = [],
    over: Partial<SlackbotProject["config"]> = {},
): SlackbotProject => ({
    name,
    path: `/${name}`,
    devbotDir: ".agents",
    harness: "opencode",
    config: { pollSlack: false, prompts, ...over },
});

function fakeDeps(over: Partial<SlackTickDeps> = {}): SlackTickDeps & {
    released: () => boolean;
} {
    let released = false;
    const deps = {
        projects: [project("a")],
        now: new Date(2026, 10, 11, 9, 0, 0),
        runningDevbot: () => true,
        tryLock: () => ({
            release: () => {
                released = true;
            },
        }),
        handleSlack: async () => ({ answered: [] }),
        runPrompt: async () => ({ kind: "prompt", performed: true }),
        log: () => {},
        ...over,
    };
    return Object.assign(deps, { released: () => released });
}

describe("runTick", () => {
    test("skips when an earlier tick holds the lock", async () => {
        const result = await runTick(fakeDeps({ tryLock: () => null }));
        expect(result.skipped).toBe("locked");
    });

    test("answers Slack before running a due prompt", async () => {
        const calls: string[] = [];
        await runTick(
            fakeDeps({
                projects: [
                    project("a", [{ schedule: "* * * * *", prompt: "tick" }]),
                ],
                handleSlack: async () => {
                    calls.push("slack");
                    return { answered: ["task-1"] };
                },
                runPrompt: async () => {
                    calls.push("prompt");
                    return { kind: "prompt", performed: true };
                },
            }),
        );
        expect(calls).toEqual(["slack", "prompt"]);
    });

    test("runs only the prompts whose schedule is due", async () => {
        const ran: string[] = [];
        const result = await runTick(
            fakeDeps({
                projects: [
                    project("a", [
                        { schedule: "0 9 * * *", prompt: "morning" },
                        { schedule: "0 3 * * *", prompt: "nightly" },
                    ]),
                ],
                runPrompt: async (_project, prompt) => {
                    ran.push(prompt.prompt);
                    return { kind: "prompt", performed: true };
                },
            }),
        );
        expect(ran).toEqual(["morning"]);
        expect(result.prompts).toEqual(["a: morning"]);
    });

    test("answers Slack but runs no prompt without a running harness", async () => {
        const ran: string[] = [];
        const result = await runTick(
            fakeDeps({
                projects: [
                    project("a", [{ schedule: "* * * * *", prompt: "x" }]),
                ],
                runningDevbot: () => false,
                handleSlack: async () => ({ answered: ["task-1"] }),
                runPrompt: async () => {
                    ran.push("x");
                    return { kind: "prompt", performed: true };
                },
            }),
        );
        expect(result.skipped).toBe("no running devbot");
        expect(result.slack.answered).toEqual(["task-1"]);
        expect(ran).toEqual([]);
    });

    test("releases the lock after a normal pass", async () => {
        const deps = fakeDeps();
        await runTick(deps);
        expect(deps.released()).toBe(true);
    });

    test("releases the lock when a pass throws", async () => {
        const deps = fakeDeps({
            handleSlack: async () => {
                throw new Error("slack down");
            },
        });
        await expect(runTick(deps)).rejects.toThrow("slack down");
        expect(deps.released()).toBe(true);
    });
});
