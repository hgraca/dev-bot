import { describe, expect, test } from "bun:test";

import type { JirabotProject } from "./config.ts";
import type { ExecutionOutcome } from "./executor.ts";
import type { FollowupAction } from "./followups.ts";
import type { JiraPollItem } from "./jira.ts";
import type { MutexHandle } from "../../../../_shared/autobot/mutex.ts";
import { mergeConfigs, runTick, type TickDeps } from "./tick.ts";

const project = (
    name: string,
    over: Partial<JirabotProject["config"]> = {},
): JirabotProject => ({
    name,
    path: `/<ORG>/${name}`,
    devbotDir: ".agents",
    harness: "opencode",
    config: {
        pollJira: false,
        pollGithub: false,
        ...over,
        jiraAssignees: [],
    },
});

const ticket = (
    key: string,
    state: JiraPollItem["state"] = null,
): JiraPollItem => ({
    key,
    summary: "",
    status: "",
    assigneeId: "bot",
    pendingComments: [],
    reporterId: "reporter",
    state,
});

function fakeDeps(overrides: Partial<TickDeps> = {}) {
    const calls: string[] = [];
    let released = false;
    const lock: MutexHandle = {
        path: "/tmp/tick.lock",
        release() {
            released = true;
            calls.push("release");
        },
    };
    const deps: TickDeps = {
        instance: "me",
        projects: [],
        now: new Date(2026, 10, 11, 18, 30, 0, 0),
        runningDevbot: () => true,
        tryLock: () => lock,
        pollJira: async () => {
            calls.push("pollJira");
            return [];
        },
        pollGithub: async (tickets) => {
            calls.push(`pollGithub:${tickets.length}`);
            return [];
        },
        execute: async (action: FollowupAction): Promise<ExecutionOutcome> => {
            calls.push(`execute:${action.kind}`);
            return { kind: action.kind, performed: true };
        },
        log: () => {},
        ...overrides,
    };
    return { deps, calls, wasReleased: () => released };
}

describe("mergeConfigs", () => {
    test("is all-off when every project is off", () => {
        expect(mergeConfigs([project("a")])).toEqual({
            pollJira: false,
            pollGithub: false,
            jiraAssignees: [],
            maxAgentRunsPerTick: 1,
        });
    });

    test("takes the smallest per-tick agent-run cap of the live projects", () => {
        expect(
            mergeConfigs([
                project("a", { maxAgentRunsPerTick: 3 }),
                project("b", { maxAgentRunsPerTick: 2 }),
                project("c"),
            ]).maxAgentRunsPerTick,
        ).toBe(1);
    });
});

describe("runTick", () => {
    test("skips when another tick holds the lock", async () => {
        const { deps, calls } = fakeDeps({
            tryLock: () => null,
            projects: [project("a")],
        });
        const report = await runTick(deps);
        expect(report.skipped).toBe("locked");
        expect(calls).toEqual([]);
    });

    test("skips when no project has a running devbot", async () => {
        const { deps } = fakeDeps({
            projects: [project("a")],
            runningDevbot: () => false,
        });
        const report = await runTick(deps);
        expect(report.skipped).toBe("no running devbot");
    });

    test("does no polling when every switch is off", async () => {
        const { deps, calls } = fakeDeps({ projects: [project("a")] });
        await runTick(deps);
        expect(calls).toEqual(["release"]);
    });

    test("polls Jira and executes the decision", async () => {
        const { deps, calls } = fakeDeps({
            projects: [project("a", { pollJira: true })],
            pollJira: async () => {
                calls.push("pollJira");
                return [ticket("ARC-1")];
            },
        });
        const report = await runTick(deps);
        expect(calls).toEqual(["pollJira", "execute:start", "release"]);
        expect(report.actions[0]?.kind).toBe("start");
    });

    test("polls GitHub only when a project asked for it", async () => {
        const { deps, calls } = fakeDeps({
            projects: [project("a", { pollJira: true })],
        });
        await runTick(deps);
        expect(calls).not.toContain("pollGithub:0");
    });

    test("polls GitHub with the Jira tickets when enabled", async () => {
        const { deps, calls } = fakeDeps({
            projects: [project("a", { pollGithub: true })],
            pollJira: async () => [ticket("ARC-1"), ticket("ARC-2")],
        });
        await runTick(deps);
        expect(calls).toContain("pollGithub:2");
    });

    test("ignores a project with no running devbot when another is live", async () => {
        const { deps, calls } = fakeDeps({
            projects: [project("a", { pollJira: true }), project("b", {})],
            runningDevbot: (project) => project.name === "a",
        });
        const report = await runTick(deps);
        expect(report.projects).toEqual(["a"]);
        expect(calls).toContain("pollJira");
    });

    test("polls nothing when only the stopped project would have polled", async () => {
        const { deps, calls } = fakeDeps({
            projects: [project("a", { pollJira: true }), project("b", {})],
            runningDevbot: (project) => project.name === "b",
        });
        const report = await runTick(deps);
        expect(report.projects).toEqual(["b"]);
        expect(calls).not.toContain("pollJira");
        expect(calls).toEqual(["release"]);
    });

    test("releases the lock even when an action throws", async () => {
        const { deps, wasReleased } = fakeDeps({
            projects: [project("a", { pollJira: true })],
            pollJira: async () => [ticket("ARC-1")],
            execute: async () => {
                throw new Error("boom");
            },
        });
        await expect(runTick(deps)).rejects.toThrow("boom");
        expect(wasReleased()).toBe(true);
    });

    test("runs at most one agent action per tick by default and defers the rest", async () => {
        const { deps, calls } = fakeDeps({
            projects: [project("a", { pollJira: true })],
            pollJira: async () => {
                calls.push("pollJira");
                return [ticket("ARC-1"), ticket("ARC-2"), ticket("ARC-3")];
            },
        });
        const report = await runTick(deps);
        expect(calls).toEqual(["pollJira", "execute:start", "release"]);
        expect(report.actions.map((action) => action.performed)).toEqual([
            true,
            false,
            false,
        ]);
        expect(report.actions[1]?.reason).toContain("cap");
    });

    test("honours a configured per-tick agent-run cap", async () => {
        const { deps, calls } = fakeDeps({
            projects: [
                project("a", { pollJira: true, maxAgentRunsPerTick: 2 }),
            ],
            pollJira: async () => {
                calls.push("pollJira");
                return [ticket("ARC-1"), ticket("ARC-2"), ticket("ARC-3")];
            },
        });
        const report = await runTick(deps);
        expect(calls).toEqual([
            "pollJira",
            "execute:start",
            "execute:start",
            "release",
        ]);
        expect(report.actions.map((action) => action.performed)).toEqual([
            true,
            true,
            false,
        ]);
    });

    test("does not count non-agent actions against the cap", async () => {
        const foreign = {
            instance: "other@host",
            project: "a",
            session: "ses_1",
        };
        const { deps, calls } = fakeDeps({
            projects: [project("a", { pollJira: true })],
            pollJira: async () => {
                calls.push("pollJira");
                return [
                    ticket("ARC-1"),
                    ticket("ARC-2", foreign),
                    ticket("ARC-3"),
                ];
            },
        });
        const report = await runTick(deps);
        expect(calls).toEqual([
            "pollJira",
            "execute:start",
            "execute:reconcile",
            "release",
        ]);
        expect(
            report.actions.map(
                (action) => `${action.kind}:${action.performed}`,
            ),
        ).toEqual(["start:true", "reconcile:true", "start:false"]);
    });

    test("a failed agent action does not spend the cap", async () => {
        const { deps, calls } = fakeDeps({
            projects: [project("a", { pollJira: true })],
            pollJira: async () => {
                calls.push("pollJira");
                return [ticket("ARC-1"), ticket("ARC-2")];
            },
            execute: async (action) => {
                calls.push(`execute:${action.ticket.key}`);
                return {
                    kind: action.kind,
                    performed: action.ticket.key !== "ARC-1",
                };
            },
        });
        const report = await runTick(deps);
        expect(calls).toEqual([
            "pollJira",
            "execute:ARC-1",
            "execute:ARC-2",
            "release",
        ]);
        expect(report.actions.map((action) => action.performed)).toEqual([
            false,
            true,
        ]);
    });
});
