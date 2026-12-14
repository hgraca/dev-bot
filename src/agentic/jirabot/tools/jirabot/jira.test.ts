import { describe, expect, test } from "bun:test";

import {
    buildJql,
    pendingComments,
    pollJira,
    toTicket,
    type JiraComment,
    type JiraTransport,
    type RawJiraIssue,
} from "./jira.ts";
import { sign } from "./signature.ts";
import { STATE_FIELD_ID } from "./state.ts";

const state = {
    instance: "autobot@host",
    project: "dev-bot",
    session: "ses_abc",
};

const comment = (
    id: string,
    authorId = "human",
    body = `body ${id}`,
): JiraComment => ({
    id,
    authorId,
    body,
    created: "",
});

describe("buildJql", () => {
    const terminal =
        'labels not in ("auto-bot-done", "auto-bot-abandoned", "auto-bot-blocked")';

    test("builds the new-work query from the trigger label", () => {
        expect(buildJql(STATE_FIELD_ID, "new")).toBe(
            `labels = "auto-bot" AND ${terminal} AND cf[10877] IS EMPTY ORDER BY updated ASC`,
        );
    });

    test("builds the continuation query", () => {
        expect(buildJql(STATE_FIELD_ID, "continuation")).toBe(
            `labels = "auto-bot" AND ${terminal} AND cf[10877] IS NOT EMPTY ORDER BY updated ASC`,
        );
    });

    test("adds the assignee filter", () => {
        expect(
            buildJql(STATE_FIELD_ID, "new", [
                "one@example.com",
                "two@example.com",
            ]),
        ).toContain('AND assignee in ("one@example.com", "two@example.com")');
    });

    test("escapes backslashes before quotes in an assignee", () => {
        expect(buildJql(STATE_FIELD_ID, "new", ['a\\b"c'])).toContain(
            '"a\\\\b\\"c"',
        );
    });

    test("omits the assignee filter when none is configured", () => {
        expect(buildJql(STATE_FIELD_ID, "new")).not.toContain("assignee in");
    });

    test("polls nothing when the assignee list is empty", async () => {
        const calls: string[] = [];
        const transport: JiraTransport = {
            async search(jql) {
                calls.push(jql);
                return [];
            },
            async comments() {
                return [];
            },
        };
        expect(await pollJira({ transport, assignees: [] })).toEqual([]);
        expect(calls).toEqual([]);
    });

    test("accepts a different field id", () => {
        expect(buildJql("customfield_10001")).toContain("cf[10001]");
    });

    test("rejects a field id with no digits", () => {
        expect(() => buildJql("autobot")).toThrow(/carries no field id/);
    });
});

describe("toTicket", () => {
    test("normalises a full issue", () => {
        const raw: RawJiraIssue = {
            key: "ARC-1",
            fields: {
                summary: "Do the thing",
                status: { name: "In Progress" },
                assignee: { accountId: "bot-1" },
                reporter: { accountId: "reporter-1" },
                [STATE_FIELD_ID]: JSON.stringify(state),
            },
        };
        expect(toTicket(raw)).toEqual({
            key: "ARC-1",
            summary: "Do the thing",
            status: "In Progress",
            assigneeId: "bot-1",
            reporterId: "reporter-1",
            state: {
                ...state,
                last_comment_id: undefined,
                last_review_at: undefined,
                inflight: undefined,
                phase: undefined,
                requested_by: undefined,
            },
        });
    });

    test("defaults the optional fields", () => {
        expect(toTicket({ key: "ARC-2" })).toEqual({
            key: "ARC-2",
            summary: "",
            status: "",
            assigneeId: null,
            reporterId: null,
            state: null,
        });
    });

    test("rejects an issue without a key", () => {
        expect(() => toTicket({ key: "  " })).toThrow(/without a key/);
    });

    test("propagates a malformed state payload", () => {
        expect(() =>
            toTicket({
                key: "ARC-3",
                fields: { [STATE_FIELD_ID]: "{nope", assignee: null },
            }),
        ).toThrow(/not valid JSON/);
    });
});

describe("pendingComments", () => {
    test("is empty when there are no comments", () => {
        expect(pendingComments([])).toEqual([]);
    });

    test("excludes AutoBot's own signed comments", () => {
        expect(
            pendingComments([comment("1", "me", sign("working on it"))]),
        ).toEqual([]);
    });

    test("returns every human comment, oldest first", () => {
        const result = pendingComments([
            comment("100", "a"),
            comment("9", "b"),
            comment("10", "c"),
        ]);
        expect(result.map((entry) => entry.id)).toEqual(["9", "10", "100"]);
    });

    test("keeps a human comment that merely mentions the signature", () => {
        const result = pendingComments([
            comment("5", "human", "why did you say authored by AutoBot?"),
        ]);
        expect(result.map((entry) => entry.id)).toEqual(["5"]);
    });

    test("falls back to string ordering for non-numeric ids", () => {
        const result = pendingComments([comment("b", "x"), comment("a", "y")]);
        expect(result.map((entry) => entry.id)).toEqual(["a", "b"]);
    });
});

describe("pollJira", () => {
    const newIssue: RawJiraIssue = {
        key: "ARC-10",
        fields: { summary: "new", assignee: null },
    };
    const continuedIssue: RawJiraIssue = {
        key: "ARC-11",
        fields: {
            summary: "ongoing",
            [STATE_FIELD_ID]: JSON.stringify(state),
            assignee: null,
        },
    };

    test("returns new work and continuations, fetching comments for both", async () => {
        const calls: string[] = [];
        const transport: JiraTransport = {
            async search(jql) {
                calls.push(jql);
                return jql.includes("IS NOT EMPTY")
                    ? [continuedIssue]
                    : [newIssue];
            },
            async comments(key) {
                calls.push(`comments:${key}`);
                return [
                    // Same author for both: only the signature separates AutoBot's reply from the human's.
                    {
                        id: "1",
                        authorId: "me",
                        body: sign("mine"),
                        created: "",
                    },
                    { id: "2", authorId: "me", body: "question", created: "" },
                ];
            },
        };

        const items = await pollJira({ transport });

        expect(items.map((item) => item.key)).toEqual(["ARC-10", "ARC-11"]);
        expect(items[0]?.pendingComments[0]?.body).toBe("question");
        expect(items[1]?.pendingComments[0]?.body).toBe("question");
        expect(calls).toEqual([
            buildJql(STATE_FIELD_ID, "new"),
            "comments:ARC-10",
            buildJql(STATE_FIELD_ID, "continuation"),
            "comments:ARC-11",
        ]);
    });

    test("returns nothing when the searches are empty", async () => {
        const transport: JiraTransport = {
            async search() {
                return [];
            },
            async comments() {
                return [];
            },
        };
        expect(await pollJira({ transport })).toEqual([]);
    });
});
