import { afterEach, describe, expect, test } from "bun:test";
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

import { attachSession, resumeEnv, runSayCommand } from "./cli.ts";
import { parkFileName, serialisePark, type Park } from "./park.ts";

const dirs: string[] = [];
afterEach(() => {
    for (const dir of dirs.splice(0))
        rmSync(dir, { recursive: true, force: true });
});

function fixture(projectName = "core", config: Record<string, unknown> = {}) {
    const home = mkdtempSync(join(tmpdir(), "slackbot-say-"));
    dirs.push(home);
    const root = join(home, projectName);
    mkdirSync(join(root, ".agents"), { recursive: true });
    writeFileSync(
        join(root, ".devbot.global.jsonc"),
        JSON.stringify({ projects: [root] }),
        "utf8",
    );
    writeFileSync(
        join(root, ".devbot.project.jsonc"),
        JSON.stringify({
            slackbot: {
                poll_slack: true,
                slack_user_email: "you@example.com",
                slack_bot_token: "xoxb-1",
                prompts: [],
                ...config,
            },
        }),
        "utf8",
    );
    return {
        home,
        root,
        env: { DEV_BOT_ROOT: root, XDG_STATE_HOME: join(home, "state") },
    };
}

type Posted = { channel: string; text: string; threadTs?: string };

function recordingTransport(posted: Posted[], token?: string) {
    return (received: string) => {
        if (token !== undefined)
            posted.push({
                channel: received,
                text: "",
            });
        return {
            resolveUser: async () => "U123",
            openDm: async () => "D456",
            post: async (channel: string, text: string, threadTs?: string) => {
                posted.push({
                    channel,
                    text,
                    ...(threadTs === undefined ? {} : { threadTs }),
                });
                return "1700000000.000100";
            },
            history: async () => [],
            replies: async () => [],
        };
    };
}

function parksIn(home: string): Park[] {
    const root = join(home, "state", "devbot", "slackbot", "parks");
    let connections: string[] = [];
    try {
        connections = readdirSync(root);
    } catch {
        return [];
    }
    const parks: Park[] = [];
    for (const connection of connections) {
        for (const file of readdirSync(join(root, connection))) {
            if (!file.endsWith(".json")) continue;
            parks.push(
                JSON.parse(
                    readFileSync(join(root, connection, file), "utf8"),
                ) as Park,
            );
        }
    }
    return parks;
}

describe("say", () => {
    test("posts into the task's thread and opens it once", async () => {
        const { root, home, env } = fixture();
        const posted: Posted[] = [];
        const taskEnv = { ...env, DEV_BOT_AUTOBOT_PROMPT: "daily" };
        const first = await runSayCommand(
            ["Working", "on", "it"],
            taskEnv,
            root,
            recordingTransport(posted) as never,
        );
        expect(first.subject).toBe("daily");
        expect(posted[0]).toEqual({ channel: "D456", text: "Working on it" });
        await runSayCommand(
            ["Done"],
            taskEnv,
            root,
            recordingTransport(posted) as never,
        );
        expect(posted[1]?.threadTs).toBe("1700000000.000100");
        expect(parksIn(home)).toEqual([]);
    });

    test("refuses a run with no task", async () => {
        await expect(
            runSayCommand(["hi"], { DEV_BOT_ROOT: "/nope" }, "/nope"),
        ).rejects.toThrow("no task");
    });

    test("refuses an empty message", async () => {
        await expect(
            runSayCommand(
                [],
                { DEV_BOT_ROOT: "/nope", DEV_BOT_AUTOBOT_PROMPT: "daily" },
                "/nope",
            ),
        ).rejects.toThrow("no message given");
    });

    test("--ask without --phase is refused before posting", async () => {
        const { root, env } = fixture();
        const posted: Posted[] = [];
        await expect(
            runSayCommand(
                ["--ask", "Ready?"],
                { ...env, DEV_BOT_AUTOBOT_PROMPT: "daily" },
                root,
                recordingTransport(posted) as never,
            ),
        ).rejects.toThrow("--ask needs --phase");
        expect(posted).toHaveLength(0);
    });

    test("--phase without --ask is refused", async () => {
        const { root, env } = fixture();
        await expect(
            runSayCommand(
                ["--phase", "refining", "hello"],
                { ...env, DEV_BOT_AUTOBOT_PROMPT: "daily" },
                root,
                recordingTransport([]) as never,
            ),
        ).rejects.toThrow("--phase only makes sense with --ask");
    });

    test("an unknown phase never reaches Slack", async () => {
        const { root, env } = fixture();
        const posted: Posted[] = [];
        await expect(
            runSayCommand(
                ["--ask", "--phase", "awating_plan", "Ready?"],
                { ...env, DEV_BOT_AUTOBOT_PROMPT: "daily" },
                root,
                recordingTransport(posted) as never,
            ),
        ).rejects.toThrow("--phase must be one of");
        expect(posted).toHaveLength(0);
    });

    test("--ask with a phase posts and parks the task", async () => {
        const { root, home, env } = fixture();
        const posted: Posted[] = [];
        await runSayCommand(
            ["--ask", "--phase", "awaiting_restate", "Shall I?"],
            { ...env, DEV_BOT_AUTOBOT_PROMPT: "daily" },
            root,
            recordingTransport(posted) as never,
        );
        const parks = parksIn(home);
        expect(parks).toHaveLength(1);
        expect(parks[0]).toMatchObject({
            ticket: "daily",
            prompt: "daily",
            project: "core",
            phase: "awaiting_restate",
            question: "Shall I?",
        });
    });

    test("resolves the Slack token from the env file when the env has none", async () => {
        const { root, home, env } = fixture("core", {
            slack_bot_token: "${SLACK_BOT_TOKEN}",
        });
        const envFile = join(home, "autobot.env");
        writeFileSync(
            envFile,
            "export SLACK_BOT_TOKEN=xoxb-from-file\n",
            "utf8",
        );
        const tokens: string[] = [];
        const transport = (token: string) => {
            tokens.push(token);
            return recordingTransport([])(token);
        };
        await runSayCommand(
            ["hello"],
            {
                ...env,
                DEV_BOT_AUTOBOT_PROMPT: "daily",
                DEV_BOT_AUTOBOT_ENV: envFile,
            },
            root,
            transport as never,
        );
        expect(tokens).toEqual(["xoxb-from-file"]);
    });

    test("two projects sharing a connection keep separate threads for one prompt id", async () => {
        const first = fixture("alpha");
        const second = fixture("beta");
        const shared = join(first.home, "shared");
        mkdirSync(shared, { recursive: true });
        // Same global config so both projects resolve, same Slack pair, same prompt id.
        writeFileSync(
            join(shared, ".devbot.global.jsonc"),
            JSON.stringify({ projects: [first.root, second.root] }),
            "utf8",
        );
        const posted: Posted[] = [];
        await runSayCommand(
            ["alpha one"],
            {
                ...first.env,
                DEV_BOT_ROOT: shared,
                DEV_BOT_AUTOBOT_PROMPT: "daily",
            },
            first.root,
            recordingTransport(posted) as never,
        );
        await runSayCommand(
            ["beta one"],
            {
                ...second.env,
                DEV_BOT_ROOT: shared,
                DEV_BOT_AUTOBOT_PROMPT: "daily",
            },
            second.root,
            recordingTransport(posted) as never,
        );
        // The second post is the first message of beta's thread, not a reply in alpha's.
        expect(posted[0]?.threadTs).toBeUndefined();
        expect(posted[1]?.threadTs).toBeUndefined();
    });
});

describe("resumeEnv", () => {
    test("a task park resumes as that task", () => {
        expect(
            resumeEnv({
                ticket: "daily",
                prompt: "daily",
                session: "ses_1",
            }),
        ).toEqual({
            DEV_BOT_AUTOBOT_PROMPT: "daily",
            DEV_BOT_AUTOBOT_SESSION: "ses_1",
        });
    });

    test("a ticket park resumes as that ticket", () => {
        expect(resumeEnv({ ticket: "ARC-1", session: "ses_2" })).toEqual({
            DEV_BOT_AUTOBOT_TICKET: "ARC-1",
            DEV_BOT_AUTOBOT_SESSION: "ses_2",
        });
    });

    test("carries no session when the park has none", () => {
        expect(
            resumeEnv({ ticket: "daily", prompt: "daily" }),
        ).not.toHaveProperty("DEV_BOT_AUTOBOT_SESSION");
    });
});

describe("attachSession", () => {
    const park = (over: Partial<Park> = {}): Park => ({
        ticket: "ARC-1",
        project: "core",
        connection: "U123",
        channel: "D456",
        threadTs: "1700000000.000100",
        phase: "refining",
        question: "Shall I?",
        askedAt: "1700000000.000100",
        ...over,
    });

    function seeds(env: Record<string, string>, entries: Park[]) {
        const dir = join(
            env.XDG_STATE_HOME ?? "",
            "devbot",
            "slackbot",
            "parks",
            "conn",
        );
        mkdirSync(dir, { recursive: true });
        for (const entry of entries) {
            writeFileSync(
                join(dir, parkFileName(entry)),
                serialisePark(entry),
                "utf8",
            );
        }
        return dir;
    }

    function readPark(dir: string, entry: Park): Park {
        return JSON.parse(
            readFileSync(join(dir, parkFileName(entry)), "utf8"),
        ) as Park;
    }

    test("attaches the session to the task's park only", () => {
        const { env } = fixture();
        const ticketPark = park({ ticket: "ARC-1" });
        const taskPark = park({
            ticket: "ARC-1",
            prompt: "ARC-1",
        });
        const dir = seeds(env, [ticketPark, taskPark]);

        attachSession(env, [{ key: "conn" }], "ARC-1", "ses_9", "core");

        expect(readPark(dir, taskPark).session).toBe("ses_9");
        expect(readPark(dir, ticketPark).session).toBeUndefined();
    });

    test("leaves a park of another project alone", () => {
        const { env } = fixture();
        const other = park({
            ticket: "daily",
            prompt: "daily",
            project: "beta",
        });
        const dir = seeds(env, [other]);

        attachSession(env, [{ key: "conn" }], "daily", "ses_9", "core");

        expect(readPark(dir, other).session).toBeUndefined();
    });
});
