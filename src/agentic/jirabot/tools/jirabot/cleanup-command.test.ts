import { describe, expect, test } from "bun:test";
import { existsSync, mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import { runCleanupCommand } from "./cli.ts";

function fixture(config: string | Record<string, unknown>) {
    const home = mkdtempSync(join(tmpdir(), "jirabot-cleanup-"));
    const root = join(home, "core");
    mkdirSync(join(root, ".agents", "state", "devbot"), { recursive: true });
    writeFileSync(
        join(root, ".devbot.global.jsonc"),
        JSON.stringify({ projects: [root] }),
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
    });
});
