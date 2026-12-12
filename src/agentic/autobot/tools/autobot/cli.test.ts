import { describe, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import {
    readEnvFile,
    repoReference,
    resumeEnv,
    runCommentCommand,
    runSayCommand,
} from "./cli.ts";
import type { ManagedProject } from "./config.ts";

const projects: ManagedProject[] = [
    { name: "core", path: "/gete/core", devbotDir: ".agents" },
    { name: "dev-bot", path: "/gete/dev-bot", devbotDir: ".agents" },
];

describe("repoReference", () => {
    test("finds the bracketed repo prefix", () => {
        const reference = repoReference("[dev-bot] add a thing", projects);
        expect(reference.kind).toBe("found");
        expect(reference.kind === "found" && reference.project.name).toBe(
            "dev-bot",
        );
    });

    test("maps the transfers alias onto core", () => {
        const reference = repoReference("[transfers] bump dev-tools", projects);
        expect(reference.kind === "found" && reference.project.name).toBe(
            "core",
        );
    });

    test("ignores case", () => {
        const reference = repoReference("[Dev-Bot] x", projects);
        expect(reference.kind === "found" && reference.project.name).toBe(
            "dev-bot",
        );
    });

    test("reports no prefix as none", () => {
        expect(repoReference("no repo named here", projects)).toEqual({
            kind: "none",
        });
    });

    test("reports an unknown prefix as unknown, not none", () => {
        expect(repoReference("[not-a-managed-repo] x", projects)).toEqual({
            kind: "unknown",
            name: "not-a-managed-repo",
        });
    });

    test("copes with leading whitespace", () => {
        const reference = repoReference("   [core] x", projects);
        expect(reference.kind === "found" && reference.project.name).toBe(
            "core",
        );
    });
});

describe("say", () => {
    const transport =
        (posted: Array<{ channel: string; text: string; threadTs?: string }>) =>
        () => ({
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
        });

    test("posts into the ticket thread and opens it once", async () => {
        const home = mkdtempSync(join(tmpdir(), "autobot-say-"));
        const root = join(home, "repo");
        mkdirSync(join(root, ".agents"), { recursive: true });
        writeFileSync(
            join(root, ".devbot.global.jsonc"),
            JSON.stringify({ projects: [root] }),
            "utf8",
        );
        writeFileSync(
            join(root, ".devbot.project.jsonc"),
            JSON.stringify({
                autobot: {
                    poll_slack: true,
                    slack_user_email: "you@example.com",
                    slack_bot_token: "xoxb-1",
                    jira_assignees: [],
                },
            }),
            "utf8",
        );
        const posted: Array<{
            channel: string;
            text: string;
            threadTs?: string;
        }> = [];
        const env = { DEV_BOT_ROOT: root, XDG_STATE_HOME: join(home, "state") };
        const first = await runSayCommand(
            ["--ticket", "ARC-1", "Working on", "it"],
            env,
            root,
            transport(posted) as never,
        );
        expect(first.subject).toBe("ARC-1");
        expect(posted[0]).toEqual({ channel: "D456", text: "Working on it" });
        await runSayCommand(
            ["--ticket", "ARC-1", "Done"],
            env,
            root,
            transport(posted) as never,
        );
        expect(posted[1]?.threadTs).toBe("1700000000.000100");
    });

    test("refuses a run with no subject", async () => {
        await expect(
            runSayCommand(["hi"], { DEV_BOT_ROOT: "/nope" }, "/nope"),
        ).rejects.toThrow("no subject");
    });

    test("a scheduled task posts without a ticket, into its own thread", async () => {
        const home = mkdtempSync(join(tmpdir(), "autobot-task-say-"));
        const root = join(home, "repo");
        mkdirSync(join(root, ".agents"), { recursive: true });
        writeFileSync(
            join(root, ".devbot.global.jsonc"),
            JSON.stringify({ projects: [root] }),
            "utf8",
        );
        writeFileSync(
            join(root, ".devbot.project.jsonc"),
            JSON.stringify({
                autobot: {
                    poll_slack: true,
                    slack_user_email: "you@example.com",
                    slack_bot_token: "xoxb-1",
                    jira_assignees: [],
                    prompts: [{ schedule: "0 9 * * *", prompt: "triage" }],
                },
            }),
            "utf8",
        );
        const posted: Array<{
            channel: string;
            text: string;
            threadTs?: string;
        }> = [];
        const env = {
            DEV_BOT_ROOT: root,
            XDG_STATE_HOME: join(home, "state"),
            DEV_BOT_AUTOBOT_PROMPT: "triage",
        };
        const first = await runSayCommand(
            ["Morning", "report"],
            env,
            root,
            transport(posted) as never,
        );
        expect(first.subject).toBe("triage");
        expect(posted[0]).toEqual({
            channel: "D456",
            text: "Morning report",
        });
        await runSayCommand(["Done"], env, root, transport(posted) as never);
        expect(posted[1]?.threadTs).toBe("1700000000.000100");
    });

    test("a ticket and a task with the same id do not share a thread", async () => {
        const home = mkdtempSync(join(tmpdir(), "autobot-split-say-"));
        const root = join(home, "repo");
        mkdirSync(join(root, ".agents"), { recursive: true });
        writeFileSync(
            join(root, ".devbot.global.jsonc"),
            JSON.stringify({ projects: [root] }),
            "utf8",
        );
        writeFileSync(
            join(root, ".devbot.project.jsonc"),
            JSON.stringify({
                autobot: {
                    poll_slack: true,
                    slack_user_email: "you@example.com",
                    slack_bot_token: "xoxb-1",
                    jira_assignees: [],
                },
            }),
            "utf8",
        );
        const posted: Array<{
            channel: string;
            text: string;
            threadTs?: string;
        }> = [];
        const env = {
            DEV_BOT_ROOT: root,
            XDG_STATE_HOME: join(home, "state"),
        };
        await runSayCommand(
            ["--ticket", "triage", "on the ticket"],
            env,
            root,
            transport(posted) as never,
        );
        await runSayCommand(
            ["in the task"],
            { ...env, DEV_BOT_AUTOBOT_PROMPT: "triage" },
            root,
            transport(posted) as never,
        );
        // The second post must not join the thread the first one opened.
        expect(posted[1]?.threadTs).toBeUndefined();
    });
});

describe("comment", () => {
    const jira = {
        poll_jira: true,
        jira_base_url: "https://example.atlassian.net",
        jira_email: "you@example.com",
        jira_api_token: "${JIRA_API_TOKEN}",
    };

    function fixture(config: Record<string, unknown>) {
        const home = mkdtempSync(join(tmpdir(), "autobot-comment-"));
        const root = join(home, "repo");
        mkdirSync(join(root, ".agents"), { recursive: true });
        writeFileSync(
            join(root, ".devbot.global.jsonc"),
            JSON.stringify({ projects: [root] }),
            "utf8",
        );
        writeFileSync(
            join(root, ".devbot.project.jsonc"),
            JSON.stringify({ autobot: { jira_assignees: [], ...config } }),
            "utf8",
        );
        return {
            home,
            root,
            env: { DEV_BOT_ROOT: root, XDG_STATE_HOME: join(home, "state") },
        };
    }

    const recorder = () => {
        const posted: Array<{ ticket: string; body: string }> = [];
        const transport = () => ({
            addComment: async (ticket: string, body: string) => {
                posted.push({ ticket, body });
            },
        });
        return { posted, transport: transport as never };
    };

    test("mentions the person an answer is wanted from, by default", async () => {
        const { root, env } = fixture(jira);
        const { posted, transport } = recorder();
        const result = await runCommentCommand(
            ["Which", "repo?"],
            {
                ...env,
                JIRA_API_TOKEN: "t",
                DEV_BOT_AUTOBOT_TICKET: "ARC-1",
                DEV_BOT_AUTOBOT_MENTION: "[~accountid:abc]",
            },
            root,
            transport,
        );
        expect(result).toEqual({
            commented: true,
            ticket: "ARC-1",
            mentioned: true,
        });
        expect(posted).toEqual([
            { ticket: "ARC-1", body: "[~accountid:abc]\n\nWhich repo?" },
        ]);
    });

    test("--no-mention posts the text alone, for a checkpoint nobody must answer", async () => {
        const { root, env } = fixture(jira);
        const { posted, transport } = recorder();
        const result = await runCommentCommand(
            ["--no-mention", "Item", "1", "done"],
            {
                ...env,
                JIRA_API_TOKEN: "t",
                DEV_BOT_AUTOBOT_TICKET: "ARC-1",
                DEV_BOT_AUTOBOT_MENTION: "[~accountid:abc]",
            },
            root,
            transport,
        );
        expect(result.mentioned).toBe(false);
        expect(posted).toEqual([{ ticket: "ARC-1", body: "Item 1 done" }]);
    });

    test("posts without a mention when the run carries none", async () => {
        const { root, env } = fixture(jira);
        const { posted, transport } = recorder();
        const result = await runCommentCommand(
            ["hello"],
            { ...env, JIRA_API_TOKEN: "t", DEV_BOT_AUTOBOT_TICKET: "ARC-1" },
            root,
            transport,
        );
        expect(result.mentioned).toBe(false);
        expect(posted).toEqual([{ ticket: "ARC-1", body: "hello" }]);
    });

    test("takes the ticket from --ticket when the environment has none", async () => {
        const { root, env } = fixture(jira);
        const { posted, transport } = recorder();
        await runCommentCommand(
            ["--ticket", "ARC-9", "hi"],
            { ...env, JIRA_API_TOKEN: "t" },
            root,
            transport,
        );
        expect(posted[0]?.ticket).toBe("ARC-9");
    });

    test("--ticket is refused inside a run", async () => {
        await expect(
            runCommentCommand(
                ["--ticket", "ARC-2", "hi"],
                {
                    DEV_BOT_ROOT: "/nope",
                    DEV_BOT_AUTOBOT_TICKET: "ARC-1",
                },
                "/nope",
                (() => ({ addComment: async () => undefined })) as never,
            ),
        ).rejects.toThrow("--ticket is a hand check");
    });

    test("refuses a run with no ticket, before posting anything", async () => {
        await expect(
            runCommentCommand(["hi"], { DEV_BOT_ROOT: "/nope" }, "/nope"),
        ).rejects.toThrow("no ticket");
    });

    test("refuses an empty comment", async () => {
        await expect(
            runCommentCommand(
                [],
                { DEV_BOT_ROOT: "/nope", DEV_BOT_AUTOBOT_TICKET: "ARC-1" },
                "/nope",
            ),
        ).rejects.toThrow("no comment given");
    });

    test("resolves the Jira token from the env file when the child env has none", async () => {
        const { home, root, env } = fixture(jira);
        const envFile = join(home, "autobot.env");
        writeFileSync(envFile, "export JIRA_API_TOKEN=from-file\n", "utf8");
        const tokens: string[] = [];
        const transport = (connection: { token: string }) => {
            tokens.push(connection.token);
            return { addComment: async () => undefined };
        };
        await runCommentCommand(
            ["hello"],
            {
                ...env,
                DEV_BOT_AUTOBOT_TICKET: "ARC-1",
                DEV_BOT_AUTOBOT_ENV: envFile,
            },
            root,
            transport as never,
        );
        expect(tokens).toEqual(["from-file"]);
    });
});

describe("say resolves its own credentials", () => {
    test("reads an exported pair out of the env file", () => {
        const values = readEnvFile(
            '# comment\nexport SLACK_BOT_TOKEN=xoxb-1\nJIRA_API_TOKEN="jira"\nnot a pair\n',
        );
        expect(values.SLACK_BOT_TOKEN).toBe("xoxb-1");
        expect(values.JIRA_API_TOKEN).toBe("jira");
    });

    test("resolves ${SLACK_BOT_TOKEN} from the env file when the child env has none", async () => {
        const home = mkdtempSync(join(tmpdir(), "autobot-say-env-"));
        const root = join(home, "repo");
        mkdirSync(join(root, ".agents"), { recursive: true });
        writeFileSync(
            join(root, ".devbot.global.jsonc"),
            JSON.stringify({ projects: [root] }),
            "utf8",
        );
        writeFileSync(
            join(root, ".devbot.project.jsonc"),
            JSON.stringify({
                autobot: {
                    poll_slack: true,
                    slack_user_email: "you@example.com",
                    slack_bot_token: "${SLACK_BOT_TOKEN}",
                    jira_assignees: [],
                },
            }),
            "utf8",
        );
        const envFile = join(home, "autobot.env");
        writeFileSync(
            envFile,
            "export SLACK_BOT_TOKEN=xoxb-from-file\n",
            "utf8",
        );
        const tokens: string[] = [];
        const transport = (token: string) => {
            tokens.push(token);
            return {
                resolveUser: async () => "U123",
                openDm: async () => "D456",
                post: async () => "1767261600.000100",
                history: async () => [],
                replies: async () => [],
            };
        };
        await runSayCommand(
            ["hello"],
            {
                DEV_BOT_ROOT: root,
                XDG_STATE_HOME: join(home, "state"),
                DEV_BOT_AUTOBOT_PROMPT: "triage",
                DEV_BOT_AUTOBOT_ENV: envFile,
            },
            root,
            transport as never,
        );
        expect(tokens).toEqual(["xoxb-from-file"]);
    });
});

describe("say flag contract", () => {
    const setup = () => {
        const home = mkdtempSync(join(tmpdir(), "autobot-say-"));
        const root = join(home, "repo");
        mkdirSync(join(root, ".agents"), { recursive: true });
        writeFileSync(
            join(root, ".devbot.global.jsonc"),
            JSON.stringify({ projects: [root] }),
            "utf8",
        );
        writeFileSync(
            join(root, ".devbot.project.jsonc"),
            JSON.stringify({
                autobot: {
                    poll_slack: true,
                    slack_user_email: "you@example.com",
                    slack_bot_token: "xoxb-1",
                    jira_assignees: [],
                },
            }),
            "utf8",
        );
        const posted: unknown[] = [];
        const transport = () => ({
            resolveUser: async () => "U123",
            openDm: async () => "D456",
            post: async (channel: string, text: string, threadTs?: string) => {
                posted.push({ channel, text, threadTs });
                return "1767261600.000100";
            },
            history: async () => [],
            replies: async () => [],
        });
        return {
            root,
            posted,
            transport,
            env: { DEV_BOT_ROOT: root, XDG_STATE_HOME: join(home, "state") },
        };
    };

    test("--ask without --phase is refused before posting", async () => {
        const { root, posted, transport, env } = setup();
        await expect(
            runSayCommand(
                ["--ask", "Ready?"],
                { ...env, DEV_BOT_AUTOBOT_TICKET: "ARC-1" },
                root,
                transport as never,
            ),
        ).rejects.toThrow("--ask needs --phase");
        expect(posted).toHaveLength(0);
    });

    test("--phase without --ask is refused", async () => {
        const { root, transport, env } = setup();
        await expect(
            runSayCommand(
                ["--phase", "refining", "hello"],
                { ...env, DEV_BOT_AUTOBOT_TICKET: "ARC-1" },
                root,
                transport as never,
            ),
        ).rejects.toThrow("--phase only makes sense with --ask");
    });

    test("an unknown phase never reaches Slack", async () => {
        const { root, posted, transport, env } = setup();
        await expect(
            runSayCommand(
                ["--ask", "--phase", "awating_plan", "Ready?"],
                { ...env, DEV_BOT_AUTOBOT_TICKET: "ARC-1" },
                root,
                transport as never,
            ),
        ).rejects.toThrow("--phase must be one of");
        expect(posted).toHaveLength(0);
    });

    test("--ask with a phase posts and parks a task", async () => {
        const { root, posted, transport, env } = setup();
        const result = await runSayCommand(
            ["--ask", "--phase", "awaiting_restate", "Shall I?"],
            { ...env, DEV_BOT_AUTOBOT_PROMPT: "daily-triage" },
            root,
            transport as never,
        );
        expect(posted).toHaveLength(1);
        expect(result.subject).toBe("daily-triage");
    });

    test("--ticket is refused inside a ticket run", async () => {
        const { root, posted, transport, env } = setup();
        await expect(
            runSayCommand(
                ["--ticket", "ARC-2", "hello"],
                { ...env, DEV_BOT_AUTOBOT_TICKET: "ARC-1" },
                root,
                transport as never,
            ),
        ).rejects.toThrow("--ticket is a hand check");
        expect(posted).toHaveLength(0);
    });

    test("--ticket is refused inside a task run too", async () => {
        const { root, posted, transport, env } = setup();
        await expect(
            runSayCommand(
                ["--ticket", "ARC-2", "hello"],
                { ...env, DEV_BOT_AUTOBOT_PROMPT: "daily" },
                root,
                transport as never,
            ),
        ).rejects.toThrow("--ticket is a hand check");
        expect(posted).toHaveLength(0);
    });

    test("a ticket run cannot say anything: it talks on the ticket", async () => {
        const { root, posted, transport, env } = setup();
        await expect(
            runSayCommand(
                ["hello"],
                { ...env, DEV_BOT_AUTOBOT_TICKET: "ARC-1" },
                root,
                transport as never,
            ),
        ).rejects.toThrow("talks on the ticket");
        expect(posted).toHaveLength(0);
    });

    test("--ask is refused for a ticket, even when asked by hand", async () => {
        const { root, posted, transport, env } = setup();
        await expect(
            runSayCommand(
                ["--ask", "--phase", "refining", "--ticket", "ARC-1", "Ready?"],
                env,
                root,
                transport as never,
            ),
        ).rejects.toThrow("--ask is for scheduled tasks");
        expect(posted).toHaveLength(0);
    });
});

describe("resumeEnv", () => {
    test("a ticket park resumes as that ticket", () => {
        expect(resumeEnv({ ticket: "ARC-1", session: "ses_1" })).toEqual({
            DEV_BOT_AUTOBOT_TICKET: "ARC-1",
            DEV_BOT_AUTOBOT_SESSION: "ses_1",
        });
    });

    test("a task park resumes as that task, never as a ticket", () => {
        expect(
            resumeEnv({ ticket: "daily-triage", prompt: "daily-triage" }),
        ).toEqual({ DEV_BOT_AUTOBOT_PROMPT: "daily-triage" });
    });

    test("carries no session when the park has none", () => {
        expect(resumeEnv({ ticket: "ARC-1" })).not.toHaveProperty(
            "DEV_BOT_AUTOBOT_SESSION",
        );
    });
});
