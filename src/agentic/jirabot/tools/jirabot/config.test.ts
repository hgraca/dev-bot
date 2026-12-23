import { afterEach, describe, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import {
    defaultJirabotConfig,
    effectiveAssignees,
    isJirabotActive,
    jiraConnections,
    loadCleanupProjects,
    loadProjects,
    parseJirabotConfig,
    parseJirabotProfiles,
} from "./config.ts";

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

// Polling requires a connection, so every fixture that enables a poll carries one.
const CONN = {
    jira_base_url: "https://getinfo.atlassian.net",
    jira_email: "you@example.com",
    jira_api_token: "${JIRA_API_TOKEN}",
};

const parse = (block: Record<string, unknown>) =>
    parseJirabotConfig({ jirabot: block }, "p");

describe("defaultJirabotConfig", () => {
    test("is off in every respect", () => {
        expect(defaultJirabotConfig()).toEqual({
            pollJira: false,
            pollGithub: false,
            jiraAssignees: [],
        });
    });
});

describe("parseJirabotConfig", () => {
    test("is absent when the block is", () => {
        expect(parseJirabotConfig({ slackbot: {} }, "p")).toBeNull();
    });

    test("reads the poll flags and the connection", () => {
        expect(parse({ poll_jira: true, ...CONN, jira_assignees: [] })).toEqual(
            {
                pollJira: true,
                pollGithub: false,
                jiraAssignees: [],
                jiraBaseUrl: CONN.jira_base_url,
                jiraEmail: CONN.jira_email,
                jiraApiToken: CONN.jira_api_token,
            },
        );
    });

    test("refuses a half-configured connection", () => {
        expect(() => parse({ jira_base_url: "https://x" })).toThrow(
            "all three or none",
        );
    });

    test("refuses polling without a connection", () => {
        expect(() => parse({ poll_jira: true, jira_assignees: [] })).toThrow(
            "polling needs jira_base_url",
        );
    });

    test("requires an assignee list, and treats [] as a pause", () => {
        expect(() => parse({ ...CONN })).toThrow("jira_assignees");
        expect(parse({ ...CONN, jira_assignees: [] })?.jiraAssignees).toEqual(
            [],
        );
    });

    test("reads the per-tick agent-run cap, unset when not given", () => {
        expect(
            parse({
                ...CONN,
                jira_assignees: [],
                max_agent_runs_per_tick: 2,
            })?.maxAgentRunsPerTick,
        ).toBe(2);
        expect(
            parse({ ...CONN, jira_assignees: [] })?.maxAgentRunsPerTick,
        ).toBeUndefined();
    });

    test("refuses a per-tick agent-run cap that is not a positive integer", () => {
        for (const bad of [0, -1, 1.5, "1"]) {
            expect(() =>
                parse({
                    ...CONN,
                    jira_assignees: [],
                    max_agent_runs_per_tick: bad,
                }),
            ).toThrow("max_agent_runs_per_tick");
        }
    });

    test("resolves a profile declared in the global config", () => {
        const profiles = parseJirabotProfiles({
            jirabot: { "<ORG>": { poll_jira: true, ...CONN, jira_assignees: [] } },
        });
        expect(parseJirabotConfig({ jirabot: "<ORG>" }, "p", profiles)).toEqual({
            pollJira: true,
            pollGithub: false,
            jiraAssignees: [],
            jiraBaseUrl: CONN.jira_base_url,
            jiraEmail: CONN.jira_email,
            jiraApiToken: CONN.jira_api_token,
        });
    });

    test("refuses an unknown profile rather than falling back", () => {
        expect(() => parseJirabotConfig({ jirabot: "nope" }, "p", {})).toThrow(
            'unknown profile "nope"',
        );
    });
});

describe("isJirabotActive", () => {
    test("a bare block is inert", () => {
        expect(isJirabotActive(defaultJirabotConfig())).toBe(false);
    });

    test("either poll activates it", () => {
        expect(
            isJirabotActive({ ...defaultJirabotConfig(), pollJira: true }),
        ).toBe(true);
        expect(
            isJirabotActive({ ...defaultJirabotConfig(), pollGithub: true }),
        ).toBe(true);
    });
});

describe("jiraConnections", () => {
    const project = (name: string, block: Record<string, unknown>) => ({
        name,
        path: `/${name}`,
        devbotDir: ".agents",
        harness: "opencode" as const,
        config: parse(block)!,
    });

    test("groups projects that share a connection", () => {
        const groups = jiraConnections(
            [
                project("a", { poll_jira: true, ...CONN, jira_assignees: [] }),
                project("b", {
                    poll_github: true,
                    ...CONN,
                    jira_assignees: [],
                }),
                project("c", {
                    poll_jira: true,
                    jira_base_url: "https://other.atlassian.net",
                    jira_email: "you@example.com",
                    jira_api_token: "t",
                    jira_assignees: [],
                }),
            ],
            (value) => value,
            "all",
        );
        expect(groups).toHaveLength(2);
        expect(groups[0]?.projects.map((entry) => entry.name)).toEqual([
            "a",
            "b",
        ]);
    });

    test("polling mode skips a project that polls nothing", () => {
        expect(
            jiraConnections([project("a", { ...CONN, jira_assignees: [] })]),
        ).toHaveLength(0);
    });

    test("the assignee filter is the union of the projects' lists", () => {
        expect(
            effectiveAssignees([
                project("a", {
                    poll_jira: true,
                    ...CONN,
                    jira_assignees: ["one@example.com"],
                }),
                project("b", {
                    poll_jira: true,
                    ...CONN,
                    jira_assignees: ["one@example.com", "two@example.com"],
                }),
            ]),
        ).toEqual(["one@example.com", "two@example.com"]);
    });
});

describe("loadProjects", () => {
    function fixture(
        config: Record<string, unknown>,
        global: Record<string, unknown> = {},
        name = "core",
    ) {
        const home = tempDir("jirabot-cfg-");
        const root = join(home, name);
        mkdirSync(join(root, ".agents"), { recursive: true });
        writeFileSync(
            join(root, ".devbot.global.jsonc"),
            JSON.stringify({ projects: [root], ...global }),
            "utf8",
        );
        writeFileSync(
            join(root, ".devbot.project.jsonc"),
            JSON.stringify(config),
            "utf8",
        );
        return root;
    }

    test("keeps only projects whose block is active", () => {
        const root = fixture({
            jirabot: { poll_jira: true, ...CONN, jira_assignees: [] },
        });
        expect(loadProjects(root).map((project) => project.name)).toEqual([
            "core",
        ]);
    });

    test("resolves a profile named by the project from the global config", () => {
        const root = fixture(
            { jirabot: "team" },
            {
                jirabot: {
                    team: { poll_jira: true, ...CONN, jira_assignees: [] },
                },
            },
        );
        expect(loadProjects(root)[0]?.config.jiraBaseUrl).toBe(
            CONN.jira_base_url,
        );
    });

    test("skips a project that configured only the other module", () => {
        const root = fixture({
            slackbot: {
                poll_slack: true,
                slack_user_email: "a@b.c",
                slack_bot_token: "t",
            },
        });
        expect(loadProjects(root)).toEqual([]);
    });

    test("a project without a config file is skipped", () => {
        const home = tempDir("jirabot-cfg-");
        const root = join(home, "core");
        mkdirSync(root, { recursive: true });
        writeFileSync(
            join(root, ".devbot.global.jsonc"),
            JSON.stringify({ projects: [root] }),
            "utf8",
        );
        expect(loadProjects(root)).toEqual([]);
    });

    test("reports a bad project instead of failing the whole list", () => {
        const root = fixture({ jirabot: { poll_jira: true } });
        const messages: string[] = [];
        expect(loadProjects(root, (message) => messages.push(message))).toEqual(
            [],
        );
        expect(messages[0]).toContain("jira_assignees");
    });
});

describe("loadCleanupProjects", () => {
    function fixture(
        projectConfig: Record<string, unknown> | null,
        global: Record<string, unknown> = {},
        name = "core",
    ) {
        const home = tempDir("jirabot-cleanup-cfg-");
        const root = join(home, name);
        mkdirSync(join(root, ".agents"), { recursive: true });
        writeFileSync(
            join(root, ".devbot.global.jsonc"),
            JSON.stringify({ projects: [root], ...global }),
            "utf8",
        );
        if (projectConfig !== null) {
            writeFileSync(
                join(root, ".devbot.project.jsonc"),
                typeof projectConfig === "string"
                    ? projectConfig
                    : JSON.stringify(projectConfig),
                "utf8",
            );
        }
        return root;
    }

    test("resolves the jirabot config and sees the Slack connection", () => {
        const root = fixture({
            jirabot: { poll_jira: true, ...CONN, jira_assignees: [] },
            slackbot: { slack_user_email: "a@b.c", slack_bot_token: "t" },
        });
        const loaded = loadCleanupProjects(root);
        expect(loaded.complete).toBe(true);
        expect(loaded.projects[0]?.jirabotConfig?.jiraBaseUrl).toBe(
            CONN.jira_base_url,
        );
        expect(loaded.projects[0]?.slackConfigured).toBe(true);
        expect(loaded.projects[0]?.unknownJiraReferences).toBe(false);
    });

    test("sees a Slack connection declared through a global profile", () => {
        const root = fixture(
            { slackbot: "<ORG>-slack" },
            { slackbot: { "<ORG>-slack": { slack_bot_token: "t" } } },
        );
        expect(loadCleanupProjects(root).projects[0]?.slackConfigured).toBe(
            true,
        );
    });

    test("a slackbot-only project has no JiraBot config but its Slack is seen", () => {
        const root = fixture({
            slackbot: { slack_user_email: "a@b.c", slack_bot_token: "t" },
        });
        const project = loadCleanupProjects(root).projects[0];
        expect(project?.jirabotConfig).toBeNull();
        expect(project?.slackConfigured).toBe(true);
    });

    test("a malformed jirabot block marks references unknown and reports it", () => {
        const root = fixture({
            jirabot: { poll_jira: true },
            slackbot: { slack_bot_token: "t" },
        });
        const messages: string[] = [];
        const loaded = loadCleanupProjects(root, (message) =>
            messages.push(message),
        );
        expect(loaded.projects[0]?.unknownJiraReferences).toBe(true);
        expect(loaded.complete).toBe(true);
        expect(messages[0]).toContain("jira_assignees");
    });

    test("a project without its own config is kept for its harness lock", () => {
        const root = fixture(null);
        const loaded = loadCleanupProjects(root);
        expect(loaded.complete).toBe(true);
        expect(loaded.projects).toHaveLength(1);
        expect(loaded.projects[0]?.raw).toBeNull();
        expect(loaded.projects[0]?.jirabotConfig).toBeNull();
        expect(loaded.projects[0]?.slackConfigured).toBe(false);
    });

    test("an unreadable project config makes the read incomplete", () => {
        const root = fixture(
            "{ not json" as unknown as Record<string, unknown>,
        );
        const messages: string[] = [];
        const loaded = loadCleanupProjects(root, (message) =>
            messages.push(message),
        );
        expect(loaded.complete).toBe(false);
        expect(messages[0]).toContain("core");
    });
});

describe("jirabot profile and validation edges", () => {
    test("prefers the inline block over any profile", () => {
        const profiles = parseJirabotProfiles({
            jirabot: { team: { poll_jira: true, ...CONN, jira_assignees: [] } },
        });
        expect(
            parseJirabotConfig(
                { jirabot: { poll_jira: false, ...CONN, jira_assignees: [] } },
                "p",
                profiles,
            )?.pollJira,
        ).toBe(false);
    });

    test("refuses an unknown, empty or inherited profile name", () => {
        expect(() => parseJirabotConfig({ jirabot: "nope" }, "p", {})).toThrow(
            'unknown profile "nope"',
        );
        expect(() => parseJirabotConfig({ jirabot: "  " }, "p", {})).toThrow(
            "names an empty profile",
        );
        expect(() =>
            parseJirabotConfig({ jirabot: "__proto__" }, "p", {}),
        ).toThrow("unknown profile");
    });

    test("refuses a null profile target, a bad flags type and a bad block", () => {
        expect(() =>
            parseJirabotConfig({ jirabot: "p" }, "p", { p: null }),
        ).toThrow("must be an object or a name");
        expect(() =>
            parse({ poll_jira: "yes", ...CONN, jira_assignees: [] }),
        ).toThrow("must be a boolean");
        expect(() => parseJirabotConfig({ jirabot: [] }, "p")).toThrow(
            "must be an object or a name",
        );
        expect(() => parseJirabotConfig("nope", "p")).toThrow(
            "project config must be a JSON object",
        );
    });

    test("refuses a non-array assignee list and a blank entry", () => {
        expect(() => parse({ ...CONN, jira_assignees: "a@b.c" })).toThrow(
            "must be an array",
        );
        expect(() => parse({ ...CONN, jira_assignees: [""] })).toThrow(
            "must be a non-empty string",
        );
    });

    test("refuses a blank connection value and a bad profiles map", () => {
        expect(() => parse({ ...CONN, jira_base_url: "" })).toThrow(
            "must be a non-empty string",
        );
        expect(() => parseJirabotProfiles({ jirabot: [] })).toThrow(
            "must be a map of profiles",
        );
    });

    test("the cleanup view includes a project that polls nothing", () => {
        const project = {
            name: "a",
            path: "/a",
            devbotDir: ".agents",
            harness: "opencode" as const,
            config: parse({ ...CONN, jira_assignees: [] })!,
        };
        // No poll switches: the tick skips it, cleanup must still reach its site.
        expect(jiraConnections([project])).toHaveLength(0);
        expect(jiraConnections([project], (v) => v, "all")).toHaveLength(1);
    });
});
