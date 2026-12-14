import { afterEach, describe, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import { repoReference, runCommentCommand } from "./cli.ts";
import type { ManagedProject } from "../../../../_shared/autobot/config.ts";

const projects: ManagedProject[] = [
    { name: "core", path: "/gete/core", devbotDir: ".agents" },
    { name: "dev-bot", path: "/gete/dev-bot", devbotDir: ".agents" },
];

const dirs: string[] = [];
afterEach(() => {
    for (const dir of dirs.splice(0))
        rmSync(dir, { recursive: true, force: true });
});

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

describe("comment", () => {
    const jira = {
        poll_jira: true,
        jira_base_url: "https://example.atlassian.net",
        jira_email: "you@example.com",
        jira_api_token: "${JIRA_API_TOKEN}",
    };

    function fixture(config: Record<string, unknown>) {
        const home = mkdtempSync(join(tmpdir(), "autobot-comment-"));
        dirs.push(home);
        const root = join(home, "repo");
        mkdirSync(join(root, ".agents"), { recursive: true });
        writeFileSync(
            join(root, ".devbot.global.jsonc"),
            JSON.stringify({ projects: [root] }),
            "utf8",
        );
        writeFileSync(
            join(root, ".devbot.project.jsonc"),
            JSON.stringify({ jirabot: { jira_assignees: [], ...config } }),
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
