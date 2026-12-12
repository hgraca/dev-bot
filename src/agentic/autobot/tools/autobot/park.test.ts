import { describe, expect, test } from "bun:test";

import {
    parkFileName,
    threadKey,
    matchPark,
    parkBelongsTo,
    parsePark,
    serialisePark,
    taskIsParked,
    type Park,
} from "./park.ts";

const at = (iso: string): string => String(Date.parse(iso) / 1000);

const park = (over: Partial<Park> = {}): Park => ({
    ticket: "ARC-1",
    project: "dev-bot",
    connection: "U123",
    channel: "D456",
    threadTs: "1700000000.000100",
    phase: "awaiting_plan",
    question: "Shall I start with the skill?",
    askedAt: at("2026-01-01T10:00:00.000Z"),
    ...over,
});

describe("park record", () => {
    test("round-trips through its wire form", () => {
        expect(parsePark(JSON.parse(serialisePark(park())))).toEqual(park());
    });

    test("rejects a phase it does not know", () => {
        expect(() => parsePark({ ...park(), phase: "sleeping" })).toThrow(
            '"phase" must be one of',
        );
    });

    test("carries a task's identity, so the resumed run stays that task", () => {
        const task = park({ ticket: "daily-triage", prompt: "daily-triage" });
        expect(parsePark(JSON.parse(serialisePark(task)))).toEqual(task);
        // A ticket park has no `prompt`, and that absence must survive the round trip.
        expect(parsePark(JSON.parse(serialisePark(park())))).not.toHaveProperty(
            "prompt",
        );
    });

    test("rejects a missing question", () => {
        expect(() => parsePark({ ...park(), question: "" })).toThrow(
            '"question" must be a non-empty',
        );
    });
});

describe("matchPark", () => {
    test("a threaded reply belongs to that thread", () => {
        const parks = [
            park(),
            park({ ticket: "ARC-2", threadTs: "1700000009.000900" }),
        ];
        expect(matchPark(parks, "D456", "1700000009.000900")?.ticket).toBe(
            "ARC-2",
        );
    });

    test("a bare reply addresses the only parked ticket", () => {
        expect(matchPark([park()], "D456", undefined)?.ticket).toBe("ARC-1");
    });

    test("a bare reply is ignored while several are parked", () => {
        expect(
            matchPark([park(), park({ ticket: "ARC-2" })], "D456", undefined),
        ).toBeNull();
    });

    test("another channel never matches", () => {
        expect(matchPark([park()], "D999", "1700000000.000100")).toBeNull();
    });

    test("an unknown thread does not fall through to the channel", () => {
        expect(matchPark([park()], "D456", "1700000099.009900")).toBeNull();
    });
});

describe("parkFileName", () => {
    test("keeps the project and ticket apart", () => {
        // The separator is `--`, so hyphens inside either half are encoded.
        expect(parkFileName({ project: "dev-bot", ticket: "ARC-1" })).toBe(
            "dev%2dbot--ARC%2d1.json",
        );
    });

    test("cannot leave the parks directory", () => {
        const name = parkFileName({
            project: "../../etc",
            ticket: "../../passwd",
        });
        expect(name).not.toContain("/");
        expect(name.endsWith(".json")).toBe(true);
    });

    test("the halves cannot forge the separator", () => {
        expect(threadKey("a--b", "c")).not.toBe(threadKey("a", "b--c"));
    });

    test("threads are keyed by project too", () => {
        expect(threadKey("a", "ARC-1")).not.toBe(threadKey("b", "ARC-1"));
    });

    test("separates two sites that share a key", () => {
        expect(parkFileName({ project: "a", ticket: "ARC-1" })).not.toBe(
            parkFileName({ project: "b", ticket: "ARC-1" }),
        );
    });
});

describe("parkFileName", () => {
    test("a task cannot take the file of a ticket with the same key", () => {
        const ticketFile = parkFileName({ project: "core", ticket: "ARC-1" });
        const taskFile = parkFileName({
            project: "core",
            ticket: "ARC-1",
            prompt: "ARC-1",
        });
        expect(taskFile).not.toBe(ticketFile);
    });
});

describe("parkBelongsTo", () => {
    test("a ticket run only attaches to a ticket park", () => {
        const ticketPark = park({ ticket: "ARC-1", project: "core" });
        const taskPark = park({
            ticket: "ARC-1",
            project: "core",
            prompt: "ARC-1",
        });
        expect(parkBelongsTo(ticketPark, "ticket", "ARC-1", "core")).toBe(true);
        expect(parkBelongsTo(taskPark, "ticket", "ARC-1", "core")).toBe(false);
        expect(parkBelongsTo(taskPark, "task", "ARC-1", "core")).toBe(true);
        expect(parkBelongsTo(ticketPark, "task", "ARC-1", "core")).toBe(false);
        expect(parkBelongsTo(taskPark, "task", "ARC-1", "other")).toBe(false);
    });
});

describe("taskIsParked", () => {
    test("a task waiting on an answer is not due to run again", () => {
        const parks = [
            park({ ticket: "daily", project: "core", prompt: "daily" }),
        ];
        expect(taskIsParked(parks, "daily", "core")).toBe(true);
        expect(taskIsParked(parks, "daily", "other")).toBe(false);
        expect(taskIsParked(parks, "weekly", "core")).toBe(false);
        expect(taskIsParked([], "daily", "core")).toBe(false);
    });

    test("a legacy ticket park is not a waiting task", () => {
        const legacy = [park({ ticket: "ARC-1", project: "core" })];
        expect(taskIsParked(legacy, "ARC-1", "core")).toBe(false);
    });
});
