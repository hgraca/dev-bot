import { afterEach, describe, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import { parkedSessionIds } from "./parks.ts";

const dirs: string[] = [];
afterEach(() => {
    for (const dir of dirs.splice(0))
        rmSync(dir, { recursive: true, force: true });
});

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

function fixture(files: Record<string, string>) {
    const root = mkdtempSync(join(tmpdir(), "parks-"));
    dirs.push(root);
    for (const [name, content] of Object.entries(files)) {
        const [connection, file] = name.split("/");
        mkdirSync(join(root, connection!), { recursive: true });
        writeFileSync(join(root, connection!, file!), content, "utf8");
    }
    return root;
}

const REQUIRED = [
    "ticket",
    "project",
    "connection",
    "channel",
    "threadTs",
    "phase",
    "question",
    "askedAt",
];

describe("parkedSessionIds", () => {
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

    for (const field of REQUIRED) {
        test(`a park missing "${field}" is damaged, not empty`, () => {
            const full = JSON.parse(park({ session: "ses_1" })) as Record<
                string,
                unknown
            >;
            delete full[field];
            const root = fixture({ "abc/a.json": JSON.stringify(full) });
            expect(parkedSessionIds(root)).toEqual({
                sessions: [],
                complete: false,
            });
        });
    }

    test("an empty required field is damaged", () => {
        const root = fixture({ "abc/a.json": park({ question: "" }) });
        expect(parkedSessionIds(root).complete).toBe(false);
    });

    test("an unknown phase is damaged", () => {
        const root = fixture({ "abc/a.json": park({ phase: "bogus" }) });
        expect(parkedSessionIds(root).complete).toBe(false);
    });

    test("a non-string session marks the park damaged", () => {
        const root = fixture({ "abc/a.json": park({ session: 123 }) });
        expect(parkedSessionIds(root)).toEqual({
            sessions: [],
            complete: false,
        });
    });

    test("an empty session marks the park damaged", () => {
        const root = fixture({ "abc/a.json": park({ session: "" }) });
        expect(parkedSessionIds(root).complete).toBe(false);
    });

    test("a malformed optional prompt marks the park damaged", () => {
        const root = fixture({ "abc/a.json": park({ prompt: 7 }) });
        expect(parkedSessionIds(root).complete).toBe(false);
    });

    test("a park with no session yet is still a readable park", () => {
        const root = fixture({ "abc/a.json": park() });
        expect(parkedSessionIds(root)).toEqual({
            sessions: [],
            complete: true,
        });
    });

    test("an absent parks directory is empty, not unreadable", () => {
        const root = mkdtempSync(join(tmpdir(), "parks-"));
        dirs.push(root);
        expect(parkedSessionIds(join(root, "missing"))).toEqual({
            sessions: [],
            complete: true,
        });
    });

    test("a parks path that is not a directory is unreadable", () => {
        const root = mkdtempSync(join(tmpdir(), "parks-"));
        dirs.push(root);
        const file = join(root, "parks");
        writeFileSync(file, "not a directory", "utf8");
        expect(parkedSessionIds(file)).toEqual({
            sessions: [],
            complete: false,
        });
    });

    test("a connection entry that cannot be read is unreadable", () => {
        const root = fixture({ "abc/a.json": park({ session: "ses_1" }) });
        // A file where the per-connection directory is expected: readdir fails, not ENOENT.
        writeFileSync(join(root, "def"), "file", "utf8");
        expect(parkedSessionIds(root)).toEqual({
            sessions: ["ses_1"],
            complete: false,
        });
    });
});
