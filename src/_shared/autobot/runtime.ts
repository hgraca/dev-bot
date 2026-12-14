/**
 * Process-level plumbing both AutoBot modules share: the state root, the session index, the
 * credentials file and the harness binary.
 *
 * Nothing here decides anything — a tick and a Slack pass both need "where does state live" and
 * "which binary runs a session", and neither owns the answer.
 */

import {
    mkdirSync,
    readdirSync,
    readFileSync,
    rmSync,
    writeFileSync,
} from "node:fs";
import { join } from "node:path";

import { resolveAgentBinary, type Harness } from "./harness.ts";

export interface CliEnv {
    [key: string]: string | undefined;
}

/** The per-user state root: `XDG_STATE_HOME`, or `~/.local/state`. */
export function stateRoot(env: CliEnv): string {
    if (env.XDG_STATE_HOME && env.XDG_STATE_HOME.trim() !== "")
        return env.XDG_STATE_HOME;
    return join(env.HOME ?? process.env.HOME ?? ".", ".local", "state");
}

/**
 * The shared AutoBot state directory.
 *
 * It is shared on purpose: the session index records every session either module started, and
 * cleanup needs the whole set to know what it may delete.
 */
function botRoot(env: CliEnv): string {
    return join(stateRoot(env), "devbot", "bots");
}

function sessionIndexDir(env: CliEnv): string {
    return join(botRoot(env), "sessions");
}

export function readSessionIndex(env: CliEnv): Set<string> {
    try {
        return new Set(readdirSync(sessionIndexDir(env)));
    } catch {
        return new Set();
    }
}

export function recordSessionIndex(env: CliEnv, sessionId: string): void {
    try {
        mkdirSync(sessionIndexDir(env), { recursive: true });
        writeFileSync(join(sessionIndexDir(env), sessionId), "", { flag: "a" });
    } catch {
        // The index is housekeeping; a failure must not stop a run.
    }
}

export function forgetSession(env: CliEnv, sessionId: string): void {
    try {
        rmSync(join(sessionIndexDir(env), sessionId), { force: true });
    } catch {
        // ignore
    }
}

/**
 * The `KEY=value` pairs of an `autobot.env` file, read without a shell.
 *
 * The file is how the cron entry supplies the credentials, and it is also how a command resolves them
 * when running inside an agent: the child environment deliberately carries no `SLACK_*` or `JIRA_*`
 * variable, so a token is looked up here at the moment it is needed and never becomes something the
 * agent could echo.
 */
export function readEnvFile(contents: string): Record<string, string> {
    const values: Record<string, string> = {};
    for (const raw of contents.split("\n")) {
        const line = raw.trim();
        if (line === "" || line.startsWith("#")) continue;
        const match = /^(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$/.exec(
            line,
        );
        if (match === null) continue;
        const [, key, rest] = match as unknown as [string, string, string];
        let value = rest.trim();
        if (
            (value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'"))
        ) {
            value = value.slice(1, -1);
        }
        values[key] = value;
    }
    return values;
}

/** The environment with the credentials file's values merged underneath it. */
export function envWithFile(env: CliEnv): CliEnv {
    const file =
        env.DEV_BOT_AUTOBOT_ENV ??
        join(env.HOME ?? "", ".config", "devbot", "autobot.env");
    try {
        return { ...readEnvFile(readFileSync(file, "utf8")), ...env };
    } catch {
        return env;
    }
}

export function required(env: CliEnv, key: string): string {
    const value = env[key];
    if (value === undefined || value.trim() === "") {
        throw new Error(`missing required environment variable ${key}`);
    }
    return value;
}

/**
 * The executable for a host, resolved once per (root, host).
 *
 * The harness owns the resolution — `OPENCODE2_BIN`, a 2.x `opencode` on PATH, two install paths — so
 * it is asked rather than guessed, and asked once: a tick starts several runs.
 */
const binaryCache = new Map<string, string>();

export function binaryFor(root: string, harness: Harness): string {
    const key = `${root}\u0000${harness}`;
    const cached = binaryCache.get(key);
    if (cached !== undefined) return cached;
    const binary = resolveAgentBinary(harness, root);
    binaryCache.set(key, binary);
    return binary;
}
