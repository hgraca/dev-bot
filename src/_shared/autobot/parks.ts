/**
 * The sessions a SlackBot park still points at.
 *
 * JiraBot owns `cleanup`, and cleanup needs the whole picture: a ticket names its session in the
 * state field, a scheduled task names one in its park. Reading the parks by file rather than through
 * SlackBot's types keeps the deletion proof honest without making one module depend on the other.
 */

import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

/** The phases a park may carry, mirroring SlackBot's `PARK_PHASES`. */
const PARK_PHASES = ["refining", "awaiting_restate", "awaiting_plan"];

/**
 * Whether a parsed value is shaped like a park at all.
 *
 * Cleanup only needs the session, but a park missing the fields that make one (an identity, a
 * thread) is damaged data: treating it as a readable park with no session would mark the set
 * complete and let the session it names be deleted.
 */
function looksLikePark(value: unknown): value is Record<string, unknown> {
    if (value === null || typeof value !== "object" || Array.isArray(value)) {
        return false;
    }
    const record = value as Record<string, unknown>;
    // Aligned with `parsePark`: every field it requires, and the phase it accepts.
    const required = [
        "ticket",
        "project",
        "connection",
        "channel",
        "threadTs",
        "phase",
        "question",
        "askedAt",
    ];
    if (
        !required.every(
            (key) => typeof record[key] === "string" && record[key] !== "",
        )
    ) {
        return false;
    }
    if (!PARK_PHASES.includes(record.phase as (typeof PARK_PHASES)[number])) {
        return false;
    }
    // Optional fields, when present, must still be well-formed: a waiting task's record with an
    // unreadable session id must not read as "no session".
    for (const key of ["session", "prompt"]) {
        if (record[key] !== undefined) {
            if (typeof record[key] !== "string" || record[key] === "")
                return false;
        }
    }
    return true;
}

export interface ParkedSessions {
    sessions: string[];
    /**
     * False when a park could not be read, so the list may be missing a reference.
     *
     * A caller that deletes on this list must skip the whole pass: a session whose only record is an
     * unreadable park would otherwise look unreferenced.
     */
    complete: boolean;
}

export function parkedSessionIds(parksRoot: string): ParkedSessions {
    const sessions: string[] = [];
    let complete = true;
    let connections: string[] = [];
    try {
        connections = readdirSync(parksRoot);
    } catch (error) {
        // No parks directory at all is an empty set; anything else (permissions, I/O) hides parks.
        const code = (error as { code?: string }).code;
        return { sessions, complete: code === "ENOENT" };
    }
    for (const connection of connections) {
        let files: string[] = [];
        try {
            files = readdirSync(join(parksRoot, connection));
        } catch {
            complete = false;
            continue;
        }
        for (const file of files) {
            if (!file.endsWith(".json")) continue;
            try {
                const park: unknown = JSON.parse(
                    readFileSync(join(parksRoot, connection, file), "utf8"),
                );
                if (!looksLikePark(park)) {
                    complete = false;
                    continue;
                }
                if (typeof park.session === "string" && park.session !== "") {
                    sessions.push(park.session);
                }
            } catch {
                // Keep reading what is readable, but say the picture is incomplete.
                complete = false;
            }
        }
    }
    return { sessions, complete };
}
