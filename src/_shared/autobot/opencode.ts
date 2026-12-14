/**
 * Running an agent session, and the housekeeping that surrounds one.
 *
 * Both modules start opencode sessions, so the spawn, the credential-scrubbing child environment and
 * the session CLI live here rather than in either of them.
 */

import type { SessionSummary } from "./cleanup.ts";

export interface AgentRunRequest {
    project: { name: string; path: string };
    /** Existing session to continue, or `null` to start one. */
    session: string | null;
    ticketKey: string;
    prompt: string;
    /** Extra environment for the run, so the agent can address its own ticket or task. */
    env?: Record<string, string>;
}

/** What one action did, reported back into a tick. */
export interface ExecutionOutcome {
    kind: string;
    performed: boolean;
    reason?: string;
}

export interface AgentRunResult {
    ok: boolean;
    /** Session id, required when the run started a new session. */
    session?: string;
    summary?: string;
}

export interface CommandResult {
    code: number;
    stdout: string;
    stderr: string;
}

/** Run a child process in `cwd` and collect its output. */
/**
 * Variables stripped from a child's environment.
 *
 * The cron entry sources `~/.config/devbot/autobot.env`, so the Jira and Slack credentials live in
 * the tick's environment. The agent is told it never holds the Slack token — an inherited variable
 * would make that untrue, and any tool it runs could print it.
 */
const SECRET_ENV = /^(JIRA_|SLACK_|GH_TOKEN$|GITHUB_TOKEN$)/;

/** The environment a child may see: the parent's, minus the credentials AutoBot keeps to itself. */
export function childEnv(
    parent: Record<string, string | undefined>,
    extra?: Record<string, string>,
): Record<string, string> {
    const env: Record<string, string> = {};
    for (const [key, value] of Object.entries(parent)) {
        if (value === undefined || SECRET_ENV.test(key)) continue;
        env[key] = value;
    }
    return { ...env, ...(extra ?? {}) };
}

export async function runCommand(
    command: string,
    args: string[],
    cwd: string,
    env?: Record<string, string>,
): Promise<CommandResult> {
    const proc = Bun.spawn([command, ...args], {
        cwd,
        stdin: "ignore",
        stdout: "pipe",
        stderr: "pipe",
        env: childEnv(process.env, env),
    });
    const [stdout, stderr] = await Promise.all([
        new Response(proc.stdout).text(),
        new Response(proc.stderr).text(),
    ]);
    return { code: await proc.exited, stdout, stderr };
}

const SESSION_KEYS = new Set(["sessionid", "session_id", "session"]);

function collectSessionIds(
    value: unknown,
    depth: number,
    found: Set<string>,
): void {
    if (depth > 6 || value === null || typeof value !== "object") return;
    if (Array.isArray(value)) {
        for (const item of value) collectSessionIds(item, depth + 1, found);
        return;
    }
    for (const [key, item] of Object.entries(
        value as Record<string, unknown>,
    )) {
        if (typeof item === "string") {
            if (/^ses_[A-Za-z0-9]+$/.test(item)) {
                found.add(item);
            } else if (
                SESSION_KEYS.has(key.toLowerCase()) &&
                item.trim() !== ""
            ) {
                found.add(item);
            }
            continue;
        }
        collectSessionIds(item, depth + 1, found);
    }
}

/**
 * The session id out of an `opencode run --format json` stream.
 *
 * The event schema is not contractual, so this walks the JSON looking for a `ses_…` value rather than
 * depending on a field path.
 */
export function extractSessionId(output: string): string | null {
    const found = new Set<string>();
    for (const line of output.split("\n")) {
        const trimmed = line.trim();
        if (trimmed === "" || !trimmed.startsWith("{")) continue;
        try {
            collectSessionIds(JSON.parse(trimmed), 0, found);
        } catch {
            continue;
        }
    }
    const ids = [...found].filter((id) => id.startsWith("ses_"));
    return ids[0] ?? [...found][0] ?? null;
}

/** `gh pr list --json number,url,state` output. */

export async function runAgent(
    request: AgentRunRequest,
    command: string = "opencode",
): Promise<AgentRunResult> {
    const args = ["run", "--format", "json", "--auto"];
    if (request.session) args.push("--session", request.session);
    args.push(request.prompt);

    const result = await runCommand(
        command,
        args,
        request.project.path,
        request.env,
    );
    if (result.code !== 0) {
        return {
            ok: false,
            summary: result.stderr.trim() || `opencode exited ${result.code}`,
        };
    }
    const session =
        extractSessionId(result.stdout) ?? request.session ?? undefined;
    if (!session) {
        return { ok: false, summary: "opencode produced no session id" };
    }
    return { ok: true, session };
}

/**
 * `opencode session list --format json` output.
 *
 * `updated` is epoch milliseconds; an entry without a usable id or timestamp is dropped, because the
 * cleanup pass keeps anything it cannot reason about.
 */
export function parseSessionList(payload: string): SessionSummary[] {
    let parsed: unknown;
    try {
        parsed = JSON.parse(payload);
    } catch {
        return [];
    }
    if (!Array.isArray(parsed)) return [];
    const sessions: SessionSummary[] = [];
    for (const item of parsed) {
        if (item === null || typeof item !== "object") continue;
        const record = item as Record<string, unknown>;
        if (typeof record.id !== "string" || record.id === "") continue;
        if (
            typeof record.updated !== "number" ||
            !Number.isFinite(record.updated)
        )
            continue;
        sessions.push({
            id: record.id,
            updatedAt: new Date(record.updated).toISOString(),
        });
    }
    return sessions;
}

export async function listOpencodeSessions(
    cwd: string,
    command = "opencode",
): Promise<SessionSummary[]> {
    const result = await runCommand(
        command,
        ["session", "list", "--format", "json", "-n", "500"],
        cwd,
    );
    if (result.code !== 0) {
        throw new Error(
            `opencode session list failed: ${result.stderr.trim()}`,
        );
    }
    return parseSessionList(result.stdout);
}

export async function deleteOpencodeSession(
    id: string,
    cwd: string,
    command = "opencode",
): Promise<void> {
    const result = await runCommand(command, ["session", "delete", id], cwd);
    if (result.code !== 0) {
        throw new Error(
            `opencode session delete ${id} failed: ${result.stderr.trim()}`,
        );
    }
}

export async function vacuumOpencodeDatabase(
    cwd: string,
    command = "opencode",
): Promise<void> {
    const result = await runCommand(command, ["db", "VACUUM;"], cwd);
    if (result.code !== 0) {
        throw new Error(`opencode db VACUUM failed: ${result.stderr.trim()}`);
    }
}
