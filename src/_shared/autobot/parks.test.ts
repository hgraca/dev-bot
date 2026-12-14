import { describe, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import { parkedSessionIds } from "./parks.ts";

const park = (over: Record<string, unknown> = {}) =>
    JSON.stringify({
        ticket: "ARC-1",
        project: "core",
        connection: "U1",
        channel: "D1",
        threadTs: "1.1",
        phase: "refining",
        question: "Shall I?",
        askedAt: "1.1",
        ...over,
    });

describe("parkedSessionIds", () => {
    function fixture(files: Record<string, string>) {
        const root = mkdtempSync(join(tmpdir(), "parks-"));
        for (const [name, content] of Object.entries(files)) {
            const [connection, file] = name.split("/");
            mkdirSync(join(root, connection!), { recursive: true });
            writeFileSync(join(root, connection!, file!), content, "utf8");
        }
        return root;
    }

    test("collects the session each park names", () => {
        const root = fixture({
            "abc/a.json": park({ session: "ses_1" }),
            "abc/b.json": park(),
        });
        expect(parkedSessionIds(root)).toEqual({
            sessions: ["ses_1"],
            complete: true,
        });
    });

    test("an unreadable park makes the set incomplete, not smaller", () => {
        const root = fixture({
            "abc/a.json": park({ session: "ses_1" }),
            "abc/b.json": "{not json",
        });
        expect(parkedSessionIds(root)).toEqual({
            sessions: ["ses_1"],
            complete: false,
        });
    });

    test("a park missing a required field is damaged", () => {
        const { question: _q, ...rest } = JSON.parse(
            park({ session: "ses_1" }),
        );
        const root = fixture({
            "abc/a.json": JSON.stringify(rest),
            "abc/b.json": park({ phase: "bogus", session: "ses_2" }),
        });
        expect(parkedSessionIds(root)).toEqual({
            sessions: [],
            complete: false,
        });
    });

    test("a park missing its identity fields is damaged, not empty", () => {
        const root = fixture({ "abc/a.json": "{}" });
        expect(parkedSessionIds(root)).toEqual({
            sessions: [],
            complete: false,
        });
    });

    test("a park with no session yet is still a readable park", () => {
        const root = fixture({ "abc/a.json": park() });
        expect(parkedSessionIds(root)).toEqual({
            sessions: [],
            complete: true,
        });
    });

    test("a park whose session is not a string is damaged", () => {
        const root = fixture({ "abc/a.json": park({ session: 123 }) });
        expect(parkedSessionIds(root)).toEqual({
            sessions: [],
            complete: false,
        });
    });

    test("an absent parks directory is empty, not unreadable", () => {
        expect(
            parkedSessionIds(join(tmpdir(), "definitely-missing-parks")),
        ).toEqual({ sessions: [], complete: true });
    });
});
