import { afterEach, describe, expect, test } from "bun:test";
import { createHash } from "node:crypto";
import {
    mkdirSync,
    mkdtempSync,
    readdirSync,
    readFileSync,
    rmSync,
    writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import { runTickCommand } from "./cli.ts";
import { promptId } from "./config.ts";
import { parkFileName, serialisePark, type Park } from "./park.ts";
import type { SlackMessage } from "./slack.ts";
import type { AgentRunRequest } from "../../../../_shared/autobot/opencode.ts";

const created: string[] = [];
afterEach(() => {
    for (const dir of created.splice(0))
        rmSync(dir, { recursive: true, force: true });
});

const EMAIL = "you@example.com";
const TOKEN = "xoxb-1";
const KEY = createHash("sha256")
    .update(`${EMAIL}\u0000${TOKEN}`)
    .digest("hex")
    .slice(0, 16);

const park = (over: Partial<Park> = {}): Park => ({
    ticket: "daily",
    prompt: "daily",
    project: "core",
    connection: "U1",
    channel: "D1",
    threadTs: "1.1",
    phase: "refining",
    question: "Shall I?",
    askedAt: "1.1",
    ...over,
});

function fixture(options: {
    pollSlack: boolean;
    prompts?: { schedule: string; prompt: string; name?: string }[];
    parks?: Array<Park | string>;
    running?: boolean;
}) {
    const home = mkdtempSync(join(tmpdir(), "slackbot-tick-"));
    created.push(home);
    const root = join(home, "core");
    const stateDir = join(root, ".agents", "state", "devbot");
    mkdirSync(stateDir, { recursive: true });
    if (options.running !== false) {
        writeFileSync(
            join(stateDir, `${process.pid}.json`),
            JSON.stringify({ pid: process.pid, kind: "session" }),
            "utf8",
        );
    }
    writeFileSync(
        join(root, ".devbot.global.jsonc"),
        JSON.stringify({ projects: [root] }),
        "utf8",
    );
    writeFileSync(
        join(root, ".devbot.project.jsonc"),
        JSON.stringify({
            slackbot: {
                poll_slack: options.pollSlack,
                slack_user_email: EMAIL,
                slack_bot_token: TOKEN,
                prompts: options.prompts ?? [],
            },
        }),
        "utf8",
    );
    const parksDir = join(home, "state", "devbot", "slackbot", "parks", KEY);
    if (options.parks !== undefined && options.parks.length > 0) {
        mkdirSync(parksDir, { recursive: true });
        for (const entry of options.parks) {
            const name =
                typeof entry === "string" ? "broken.json" : parkFileName(entry);
            writeFileSync(
                join(parksDir, name),
                typeof entry === "string" ? entry : serialisePark(entry),
                "utf8",
            );
        }
    }
    return {
        home,
        root,
        stateDir,
        env: { DEV_BOT_ROOT: root, XDG_STATE_HOME: join(home, "state") },
        slackDir: join(home, "state", "devbot", "slackbot"),
    };
}

function fakeTransport(messages: SlackMessage[] = []) {
    const calls = { history: 0, replies: 0 };
    const transport = () => ({
        resolveUser: async () => "U1",
        openDm: async () => "D1",
        post: async () => "3.0",
        history: async () => {
            calls.history += 1;
            return messages;
        },
        replies: async () => {
            calls.replies += 1;
            return messages;
        },
    });
    return { calls, transport };
}

describe("runTickCommand", () => {
    test("poll_slack: false reads no history but its park still blocks a due task", async () => {
        const prompt = { schedule: "* * * * *", prompt: "work" };
        const id = promptId(prompt);
        const { env } = fixture({
            pollSlack: false,
            prompts: [prompt],
            parks: [park({ ticket: id, prompt: id })],
        });
        const { calls, transport } = fakeTransport();
        const agents: AgentRunRequest[] = [];
        const report = await runTickCommand(env, {
            transport: transport as never,
            runAgent: async (request) => {
                agents.push(request);
                return { ok: true, session: "ses_1" };
            },
        });
        expect(calls.history).toBe(0);
        expect(agents).toEqual([]);
        expect(report.slack.answered).toEqual([]);
    });

    test("poll_slack: false still runs a due task that no park is waiting on", async () => {
        const { env } = fixture({
            pollSlack: false,
            prompts: [{ schedule: "* * * * *", prompt: "work" }],
        });
        const { calls, transport } = fakeTransport();
        const agents: AgentRunRequest[] = [];
        await runTickCommand(env, {
            transport: transport as never,
            runAgent: async (request) => {
                agents.push(request);
                return { ok: true, session: "ses_1" };
            },
        });
        expect(calls.history).toBe(0);
        expect(agents).toHaveLength(1);
    });

    test("an unreadable park skips the reply pass and blocks the task", async () => {
        const { env, slackDir } = fixture({
            pollSlack: true,
            prompts: [{ schedule: "* * * * *", prompt: "work" }],
            parks: ["{ not json"],
        });
        const { calls, transport } = fakeTransport([
            { ts: "2.0", userId: "U1", text: "yes", threadTs: "1.1" },
        ]);
        const agents: string[] = [];
        const report = await runTickCommand(env, {
            transport: transport as never,
            runAgent: async () => {
                agents.push("run");
                return { ok: true, session: "ses_1" };
            },
        });
        expect(calls.history).toBe(0);
        expect(agents).toEqual([]);
        expect(report.slack.answered).toEqual([]);
        // No watermark moved: the conversation's state holds none.
        const state = JSON.parse(
            readFileSync(join(slackDir, `${KEY}.json`), "utf8"),
        ) as { watermark?: string };
        expect(state.watermark).toBeUndefined();
    });

    test("a reply to a parked question resumes it and advances the watermark", async () => {
        const { env, slackDir } = fixture({
            pollSlack: true,
            parks: [park({ session: "ses_1" })],
        });
        const { calls, transport } = fakeTransport([
            { ts: "2.0", userId: "U1", text: "yes please", threadTs: "1.1" },
        ]);
        const agents: AgentRunRequest[] = [];
        const report = await runTickCommand(env, {
            transport: transport as never,
            runAgent: async (request) => {
                agents.push(request);
                return { ok: true, session: "ses_1" };
            },
        });
        expect(calls.history).toBe(1);
        expect(report.slack.answered).toEqual(["daily"]);
        expect(agents).toHaveLength(1);
        expect(agents[0]?.prompt).toContain("yes please");
        expect(agents[0]?.session).toBe("ses_1");
        expect(agents[0]?.env).toMatchObject({
            DEV_BOT_AUTOBOT_PROMPT: "daily",
            DEV_BOT_AUTOBOT_SESSION: "ses_1",
        });
        const state = JSON.parse(
            readFileSync(join(slackDir, `${KEY}.json`), "utf8"),
        ) as { watermark?: string };
        expect(state.watermark).toBe("2.0");
        // The answered park is gone.
        expect(
            readdirSync(join(slackDir, "parks", KEY)).filter((f) =>
                f.endsWith(".json"),
            ),
        ).toEqual([]);
    });
});
