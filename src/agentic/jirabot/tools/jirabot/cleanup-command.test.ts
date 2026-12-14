import { afterEach, describe, expect, test } from "bun:test";
import {
    existsSync,
    mkdirSync,
    mkdtempSync,
    rmSync,
    writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import { runCleanupCommand } from "./cli.ts";
import { serialiseState } from "./state.ts";

const created: string[] = [];
afterEach(() => {
    for (const dir of created.splice(0))
        rmSync(dir, { recursive: true, force: true });
});

function tempDir(prefix: string): string {
    const dir = mkdtempSync(join(tmpdir(), prefix));
    created.push(dir);
    return dir;
}

function fixture(config: string | Record<string, unknown>) {
    const home = tempDir("jirabot-cleanup-");
    const root = join(home, "core");
    mkdirSync(join(root, ".agents", "state", "devbot"), { recursive: true });
    writeFileSync(
        join(root, ".devbot.global.jsonc"),
        JSON.stringify({ projects: [root], harness: "opencode-v2" }),
        "utf8",
    );
    writeFileSync(
        join(root, ".devbot.project.jsonc"),
        typeof config === "string" ? config : JSON.stringify(config),
        "utf8",
    );
    return {
        home,
        root,
        state: join(home, "state"),
        env: { DEV_BOT_ROOT: root, XDG_STATE_HOME: join(home, "state") },
    };
}

const customField = "customfield_10877";

const CONNECTED = {
    jirabot: {
        poll_jira: true,
        jira_base_url: "https://example.atlassian.net",
        jira_email: "you@example.com",
        jira_api_token: "t",
        jira_assignees: [],
    },
};

describe("runCleanupCommand guards", () => {
    test("skips when a project config cannot be read", async () => {
        const { env, state } = fixture("{ not json");
        expect(await runCleanupCommand(env)).toEqual({
            deleted: [],
            kept: 0,
        });
        // The pass returned before taking either module lock.
        expect(existsSync(join(state, "devbot", "jirabot"))).toBe(false);
    });

    test("skips while a human harness is running in the project", async () => {
        const { root, env } = fixture(CONNECTED);
        const lockDir = join(root, ".agents", "state", "devbot");
        writeFileSync(
            join(lockDir, `${process.pid}.json`),
            JSON.stringify({ pid: process.pid, kind: "session" }),
            "utf8",
        );
        expect(await runCleanupCommand(env)).toEqual({
            deleted: [],
            kept: 0,
        });
    });

    test("skips while a SlackBot tick holds its lock, and releases its own", async () => {
        const { env, state } = fixture(CONNECTED);
        const slackLock = join(state, "devbot", "slackbot", "tick.lock");
        mkdirSync(slackLock, { recursive: true });
        writeFileSync(
            join(slackLock, "owner"),
            JSON.stringify({ pid: process.pid, at: Date.now() }),
            "utf8",
        );
        expect(await runCleanupCommand(env)).toEqual({
            deleted: [],
            kept: 0,
        });
        // JiraBot's own lock was released on the way out.
        expect(existsSync(join(state, "devbot", "jirabot", "tick.lock"))).toBe(
            false,
        );
        // The parent directories remain from the locks that were held: the skip came after both
        // were taken, not before.
        expect(existsSync(join(state, "devbot", "jirabot"))).toBe(true);
        expect(existsSync(join(state, "devbot", "slackbot"))).toBe(true);
    });
});

describe("cleanup deletion guards", () => {
    const connected = {
        jirabot: {
            poll_jira: true,
            jira_base_url: "https://example.atlassian.net",
            jira_email: "you@example.com",
            jira_api_token: "t",
            jira_assignees: [],
        },
    };

    function transport(issues: unknown[] = []) {
        const calls = { search: 0, delete: 0 };
        return {
            calls,
            client: () => ({
                search: async () => {
                    calls.search += 1;
                    return issues;
                },
                comments: async () => [],
            }),
            listSessions: async () => [
                { id: "ses_owned", updatedAt: new Date(0).toISOString() },
            ],
            deleteSession: async () => {
                calls.delete += 1;
            },
        };
    }

    function seedOwned(env: { XDG_STATE_HOME?: string }, id = "ses_owned") {
        const dir = join(
            env.XDG_STATE_HOME ?? "",
            "devbot",
            "bots",
            "sessions",
        );
        mkdirSync(dir, { recursive: true });
        writeFileSync(join(dir, id), "", "utf8");
    }

    test("a held JiraBot lock skips and takes no slackbot lock", async () => {
        const { env, state } = fixture(connected);
        const lock = join(state, "devbot", "jirabot", "tick.lock");
        mkdirSync(lock, { recursive: true });
        writeFileSync(
            join(lock, "owner"),
            JSON.stringify({ pid: process.pid, at: Date.now() }),
            "utf8",
        );
        expect(await runCleanupCommand(env)).toEqual({ deleted: [], kept: 0 });
        expect(existsSync(join(state, "devbot", "slackbot", "tick.lock"))).toBe(
            false,
        );
    });

    test("a running harness skips before any lock is taken", async () => {
        const { root, env, state } = fixture(connected);
        writeFileSync(
            join(root, ".agents", "state", "devbot", `${process.pid}.json`),
            JSON.stringify({ pid: process.pid, kind: "session" }),
            "utf8",
        );
        expect(await runCleanupCommand(env)).toEqual({ deleted: [], kept: 0 });
        expect(existsSync(join(state, "devbot", "jirabot"))).toBe(false);
    });

    test("a failed Jira read skips the whole pass", async () => {
        const { env } = fixture(connected);
        seedOwned(env);
        const fake = transport();
        const result = await runCleanupCommand(env, {
            jiraTransport: (() => ({
                search: async () => [
                    { key: "ARC-1", fields: { assignee: null } },
                ],
                comments: async () => {
                    throw new Error("jira comment read failed");
                },
            })) as never,
            listSessions: fake.listSessions,
            deleteSession: fake.deleteSession,
        });
        expect(result).toEqual({ deleted: [], kept: 0 });
        expect(fake.calls.delete).toBe(0);
    });

    test("an unreadable park skips the pass rather than delete its session", async () => {
        const { env, home } = fixture(connected);
        seedOwned(env);
        const parks = join(home, "state", "devbot", "slackbot", "parks", "c");
        mkdirSync(parks, { recursive: true });
        writeFileSync(join(parks, "broken.json"), "{ not json", "utf8");
        const fake = transport();
        const result = await runCleanupCommand(env, {
            jiraTransport: fake.client as never,
            listSessions: fake.listSessions,
            deleteSession: fake.deleteSession,
        });
        expect(result).toEqual({ deleted: [], kept: 0 });
        expect(fake.calls.delete).toBe(0);
    });

    test("deletes an owned session nothing references", async () => {
        const { env } = fixture(connected);
        seedOwned(env);
        const fake = transport();
        const deleted: string[] = [];
        const result = await runCleanupCommand(env, {
            jiraTransport: fake.client as never,
            listSessions: fake.listSessions,
            deleteSession: async (id) => {
                deleted.push(id);
            },
        });
        expect(deleted).toEqual(["ses_owned"]);
        expect(result.deleted).toEqual(["ses_owned"]);
    });

    test("keeps a session a ticket's state references", async () => {
        const { env } = fixture(connected);
        seedOwned(env);
        const state = serialiseState({
            instance: "h",
            project: "core",
            session: "ses_owned",
        });
        const fake = transport([
            {
                key: "ARC-1",
                fields: {
                    summary: "[core] work",
                    assignee: null,
                    [customField]: state,
                },
            },
        ]);
        const deleted: string[] = [];
        await runCleanupCommand(env, {
            jiraTransport: fake.client as never,
            listSessions: fake.listSessions,
            deleteSession: async (id) => {
                deleted.push(id);
            },
        });
        expect(deleted).toEqual([]);
    });

    test("a malformed jirabot block keeps that project's sessions out of the candidates", async () => {
        const home = tempDir("jirabot-cleanup-");
        const good = join(home, "good");
        const bad = join(home, "bad");
        for (const dir of [good, bad]) {
            mkdirSync(join(dir, ".agents", "state", "devbot"), {
                recursive: true,
            });
        }
        writeFileSync(
            join(good, ".devbot.project.jsonc"),
            JSON.stringify(connected),
            "utf8",
        );
        // Malformed jirabot block + a valid Slack pair: Slack is configured, Jira is not readable.
        writeFileSync(
            join(bad, ".devbot.project.jsonc"),
            JSON.stringify({
                jirabot: { poll_jira: true },
                slackbot: { slack_bot_token: "x" },
            }),
            "utf8",
        );
        writeFileSync(
            join(good, ".devbot.global.jsonc"),
            JSON.stringify({
                projects: [good, bad],
                harness: "opencode-v2",
            }),
            "utf8",
        );
        const env = { DEV_BOT_ROOT: good, XDG_STATE_HOME: join(home, "state") };
        seedOwned(env, "ses_good");
        seedOwned(env, "ses_bad");
        const listed: string[] = [];
        const deleted: string[] = [];
        await runCleanupCommand(env, {
            jiraTransport: transport().client as never,
            listSessions: async (cwd) => {
                listed.push(cwd);
                return [
                    {
                        id: cwd === good ? "ses_good" : "ses_bad",
                        updatedAt: new Date(0).toISOString(),
                    },
                ];
            },
            deleteSession: async (id) => {
                deleted.push(id);
            },
        });
        expect(listed).toEqual([good]);
        expect(deleted).toEqual(["ses_good"]);
    });

    test("re-checks liveness once the locks are held", async () => {
        const { root, env, state } = fixture(connected);
        seedOwned(env);
        writeFileSync(
            join(root, ".agents", "state", "devbot", "4242.json"),
            JSON.stringify({ pid: 4242, kind: "session" }),
            "utf8",
        );
        // Gone on the first check, running by the time the locks are held.
        let calls = 0;
        const deleted: string[] = [];
        const result = await runCleanupCommand(env, {
            isAlive: () => {
                calls += 1;
                return calls > 1;
            },
            jiraTransport: transport().client as never,
            listSessions: transport().listSessions,
            deleteSession: async (id) => {
                deleted.push(id);
            },
        });
        expect(result).toEqual({ deleted: [], kept: 0 });
        expect(deleted).toEqual([]);
        expect(existsSync(join(state, "devbot", "jirabot", "tick.lock"))).toBe(
            false,
        );
        // The parent directories remain from the locks that were held: the skip came after both
        // were taken, not before.
        expect(existsSync(join(state, "devbot", "jirabot"))).toBe(true);
        expect(existsSync(join(state, "devbot", "slackbot"))).toBe(true);
    });
});
