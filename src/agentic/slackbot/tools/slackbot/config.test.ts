import { afterEach, describe, expect, test } from "bun:test";

import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import {
    defaultSlackbotConfig,
    isSlackbotActive,
    loadProjects,
    parseSlackbotConfig,
    parseSlackbotProfiles,
    promptId,
    slackConnections,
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

const SLACK = {
    slack_user_email: "you@example.com",
    slack_bot_token: "${SLACK_BOT_TOKEN}",
};

const parse = (block: Record<string, unknown>) =>
    parseSlackbotConfig({ slackbot: block }, "p");

describe("parseSlackbotConfig", () => {
    test("is absent when the block is", () => {
        expect(parseSlackbotConfig({ jirabot: {} }, "p")).toBeNull();
    });

    test("reads the switches and the Slack pair", () => {
        expect(parse({ poll_slack: true, ...SLACK, prompts: [] })).toEqual({
            pollSlack: true,
            prompts: [],
            slackUserEmail: SLACK.slack_user_email,
            slackBotToken: SLACK.slack_bot_token,
        });
    });

    test("refuses a half-configured Slack pair", () => {
        expect(() => parse({ slack_user_email: "you@example.com" })).toThrow(
            "both or none",
        );
    });

    test("refuses polling without the pair", () => {
        expect(() => parse({ poll_slack: true })).toThrow(
            "polling slack needs",
        );
    });

    test("validates a prompt's schedule and text", () => {
        expect(() =>
            parse({ prompts: [{ schedule: "not cron at all", prompt: "x" }] }),
        ).toThrow("schedule");
        expect(() =>
            parse({ prompts: [{ schedule: "0 9 * * *", prompt: "" }] }),
        ).toThrow('"prompt" must be a non-empty string');
    });
});

describe("promptId", () => {
    test("is the name, or a hash of the text", () => {
        expect(
            promptId({ schedule: "0 9 * * *", prompt: "a", name: "daily" }),
        ).toBe("daily");
        const hashed = promptId({ schedule: "0 9 * * *", prompt: "triage" });
        expect(hashed).toMatch(/^[0-9a-f]{12}$/);
        expect(promptId({ schedule: "0 9 * * *", prompt: "other" })).not.toBe(
            hashed,
        );
    });
});

describe("prompt ids are unique", () => {
    test("two named prompts may not share a name", () => {
        expect(() =>
            parse({
                prompts: [
                    { schedule: "0 9 * * *", prompt: "a", name: "same" },
                    { schedule: "0 10 * * *", prompt: "b", name: "same" },
                ],
            }),
        ).toThrow('gives two entries the id "same"');
    });

    test("two unnamed prompts may not share their text", () => {
        expect(() =>
            parse({
                prompts: [
                    { schedule: "0 9 * * *", prompt: "triage" },
                    { schedule: "0 18 * * *", prompt: "triage" },
                ],
            }),
        ).toThrow("gives two entries the id");
    });

    test("a name may not collide with another entry's hash", () => {
        const hashed = promptId({ schedule: "0 9 * * *", prompt: "triage" });
        expect(() =>
            parse({
                prompts: [
                    { schedule: "0 9 * * *", prompt: "triage" },
                    { schedule: "0 10 * * *", prompt: "other", name: hashed },
                ],
            }),
        ).toThrow(`gives two entries the id "${hashed}"`);
    });
});

describe("isSlackbotActive", () => {
    test("a bare block is inert", () => {
        expect(isSlackbotActive(defaultSlackbotConfig())).toBe(false);
    });

    test("a prompt or a configured pair activates it", () => {
        expect(
            isSlackbotActive({
                ...defaultSlackbotConfig(),
                prompts: [{ schedule: "0 9 * * *", prompt: "x" }],
            }),
        ).toBe(true);
        expect(
            isSlackbotActive({
                ...defaultSlackbotConfig(),
                slackUserEmail: "you@example.com",
                slackBotToken: "t",
            }),
        ).toBe(true);
    });
});

describe("slackConnections", () => {
    test("groups projects that share a bot and a person", () => {
        const project = (name: string) => ({
            name,
            path: `/${name}`,
            devbotDir: ".agents",
            harness: "opencode" as const,
            config: parse({
                poll_slack: true,
                ...SLACK,
                prompts: [],
            })!,
        });
        const groups = slackConnections(
            [project("a"), project("b")],
            (value) => value,
            "all",
        );
        expect(groups).toHaveLength(1);
        expect(groups[0]?.projects.map((entry) => entry.name)).toEqual([
            "a",
            "b",
        ]);
    });
});

describe("parseSlackbotProfiles", () => {
    test("is an empty map when the global config declares none", () => {
        expect(parseSlackbotProfiles({})).toEqual({});
        expect(parseSlackbotProfiles(null)).toEqual({});
    });
});

describe("slackbot profiles and validation", () => {
    test("resolves a profile declared in the global config", () => {
        const profiles = parseSlackbotProfiles({
            slackbot: { team: { poll_slack: true, ...SLACK, prompts: [] } },
        });
        expect(
            parseSlackbotConfig({ slackbot: "team" }, "p", profiles),
        ).toEqual({
            pollSlack: true,
            prompts: [],
            slackUserEmail: SLACK.slack_user_email,
            slackBotToken: SLACK.slack_bot_token,
        });
    });

    test("refuses an unknown or empty profile, and an inherited name", () => {
        expect(() =>
            parseSlackbotConfig({ slackbot: "nope" }, "p", {}),
        ).toThrow('unknown profile "nope"');
        expect(() => parseSlackbotConfig({ slackbot: "  " }, "p", {})).toThrow(
            "names an empty profile",
        );
        // Own properties only: `__proto__` must not resolve through the prototype chain.
        expect(() =>
            parseSlackbotConfig({ slackbot: "__proto__" }, "p", {}),
        ).toThrow("unknown profile");
    });

    test("refuses a non-boolean switch, a malformed entry and a bad name", () => {
        expect(() => parse({ poll_slack: "yes" })).toThrow("must be a boolean");
        expect(() => parse({ prompts: "nope" })).toThrow("must be an array");
        expect(() => parse({ prompts: ["nope"] })).toThrow("must be an object");
        expect(() => parse({ prompts: [{ prompt: "x" }] })).toThrow("schedule");
        expect(() =>
            parse({
                prompts: [{ schedule: "0 9 * * *", prompt: "x", name: "" }],
            }),
        ).toThrow('"name" must be a non-empty string');
    });

    test("prefers the inline block over any profile", () => {
        const profiles = parseSlackbotProfiles({
            slackbot: { team: { poll_slack: true, ...SLACK, prompts: [] } },
        });
        expect(
            parseSlackbotConfig(
                { slackbot: { poll_slack: false, prompts: [] } },
                "p",
                profiles,
            )?.pollSlack,
        ).toBe(false);
    });

    test("refuses a profile that resolves to null", () => {
        expect(() =>
            parseSlackbotConfig({ slackbot: "p" }, "p", { p: null }),
        ).toThrow("must be an object or a name");
    });

    test("refuses a non-object profiles map and non-object block", () => {
        expect(() => parseSlackbotProfiles({ slackbot: [] })).toThrow(
            "must be a map of profiles",
        );
        expect(() => parseSlackbotConfig({ slackbot: [] }, "p")).toThrow(
            "must be an object or a name",
        );
        expect(() => parseSlackbotConfig("nope", "p")).toThrow(
            "project config must be a JSON object",
        );
    });
});

describe("slackConnections modes", () => {
    const project = (name: string, block: Record<string, unknown>) => ({
        name,
        path: `/${name}`,
        devbotDir: ".agents",
        harness: "opencode" as const,
        config: parse(block)!,
    });

    test("polling mode keeps only the polling project, all keeps both", () => {
        const projects = [
            project("a", { ...SLACK, prompts: [] }),
            project("b", { poll_slack: true, ...SLACK, prompts: [] }),
        ];
        const names = (groups: { projects: { name: string }[] }[]) =>
            groups.flatMap((group) =>
                group.projects.map((entry) => entry.name),
            );
        expect(names(slackConnections(projects))).toEqual(["b"]);
        expect(names(slackConnections(projects, (v) => v, "all"))).toEqual([
            "a",
            "b",
        ]);
    });

    test("a different person gets their own group", () => {
        const projects = [
            project("a", { poll_slack: true, ...SLACK, prompts: [] }),
            project("b", {
                poll_slack: true,
                slack_user_email: "other@example.com",
                slack_bot_token: "xoxb-1",
                prompts: [],
            }),
        ];
        expect(slackConnections(projects, (v) => v, "all")).toHaveLength(2);
    });
});

describe("loadProjects", () => {
    function fixture(config: Record<string, unknown>, name = "core") {
        const home = tempDir("slackbot-cfg-");
        const root = join(home, name);
        mkdirSync(join(root, ".agents"), { recursive: true });
        writeFileSync(
            join(root, ".devbot.global.jsonc"),
            JSON.stringify({ projects: [root] }),
            "utf8",
        );
        writeFileSync(
            join(root, ".devbot.project.jsonc"),
            JSON.stringify(config),
            "utf8",
        );
        return root;
    }

    test("keeps only projects whose slackbot block is active", () => {
        const root = fixture({
            slackbot: { poll_slack: true, ...SLACK, prompts: [] },
        });
        expect(loadProjects(root).map((project) => project.name)).toEqual([
            "core",
        ]);
    });

    test("resolves a profile named by the project from the global config", () => {
        const root = fixture({ slackbot: "team" });
        writeFileSync(
            join(root, ".devbot.global.jsonc"),
            JSON.stringify({
                projects: [root],
                slackbot: { team: { poll_slack: true, ...SLACK, prompts: [] } },
            }),
            "utf8",
        );
        const loaded = loadProjects(root);
        expect(loaded[0]?.config.slackBotToken).toBe(SLACK.slack_bot_token);
    });

    test("skips a project that configures only jirabot", () => {
        const root = fixture({
            jirabot: {
                poll_jira: true,
                jira_base_url: "https://x",
                jira_email: "a@b.c",
                jira_api_token: "t",
                jira_assignees: [],
            },
        });
        expect(loadProjects(root)).toEqual([]);
    });
});
