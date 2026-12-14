import { describe, expect, test } from "bun:test";

import {
    defaultSlackbotConfig,
    isSlackbotActive,
    parseSlackbotConfig,
    parseSlackbotProfiles,
    promptId,
    slackConnections,
} from "./config.ts";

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
