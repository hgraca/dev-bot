/**
 * The sessions a SlackBot park still points at.
 *
 * JiraBot owns `cleanup`, and cleanup needs the whole picture: a ticket names its session in the
 * state field, a scheduled task names one in its park. Reading the parks by file rather than through
 * SlackBot's types keeps the deletion proof honest without making one module depend on the other.
 */

import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

export function parkedSessionIds(parksRoot: string): string[] {
    const sessions: string[] = [];
    let connections: string[] = [];
    try {
        connections = readdirSync(parksRoot);
    } catch {
        return sessions;
    }
    for (const connection of connections) {
        let files: string[] = [];
        try {
            files = readdirSync(join(parksRoot, connection));
        } catch {
            continue;
        }
        for (const file of files) {
            if (!file.endsWith(".json")) continue;
            try {
                const park = JSON.parse(
                    readFileSync(join(parksRoot, connection, file), "utf8"),
                ) as Record<string, unknown>;
                if (typeof park.session === "string" && park.session !== "") {
                    sessions.push(park.session);
                }
            } catch {
                // An unreadable park is left alone: cleanup keeps what it cannot interpret.
            }
        }
    }
    return sessions;
}
