/**
 * The `autobot tick` command: read the workspace configuration, wire the real transports, run one tick.
 *
 * Everything that decides *what* happens lives in the pure modules; this file only resolves paths,
 * environment and process boundaries.
 */

import { createHash } from "node:crypto";
import {
    existsSync,
    mkdirSync,
    readFileSync,
    readdirSync,
    rmSync,
    writeFileSync,
} from "node:fs";
import { hostname } from "node:os";
import { join } from "node:path";

import {
    collectOptedInProjects,
    effectiveAssignees,
    jiraConnections,
    promptId,
    slackConnections,
    type AutobotProject,
    type JiraConnection,
    type ManagedProject,
} from "./config.ts";
import { parseJsonc } from "../../../../_shared/autobot/config.ts";
import {
    cleanupSessions,
    referencedSessions,
    type CleanupReport,
    type SessionSummary,
} from "../../../../_shared/autobot/cleanup.ts";
import type { AgentRunRequest, ExecutorDeps, ProjectRef } from "./executor.ts";
import { executeAction } from "./executor.ts";
import { pollGithub } from "./github.ts";
import {
    DEFAULT_HARNESS,
    resolveAgentBinary,
    type Harness,
} from "../../../../_shared/autobot/harness.ts";
import {
    renderCommand,
    stripFrontmatter,
} from "../../../../_shared/autobot/command-body.ts";
import { resolveEnvReference } from "../../../../_shared/autobot/envref.ts";
import {
    PARK_PHASES,
    parkBelongsTo,
    parkFileName,
    parsePark,
    serialisePark,
    taskIsParked,
    threadKey,
    type Park,
    type ParkPhase,
} from "./park.ts";
import { pollJira } from "./jira.ts";
import {
    projectHasRunningDevbot,
    sweepDeadLocks,
} from "../../../../_shared/autobot/lock.ts";
import { acquireMutex } from "../../../../_shared/autobot/mutex.ts";
import { serialiseState } from "./state.ts";
import { createSlackClient, type SlackTransport } from "./slack.ts";
import { answerPrompt, runSlackPass } from "./slackrun.ts";
import { runTick, type TickReport } from "./tick.ts";
import {
    createGithubTransport,
    createJiraClient,
    deleteOpencodeSession,
    listOpencodeSessions,
    runAgent,
    vacuumOpencodeDatabase,
    type JiraClient,
} from "./transports.ts";

export interface CliEnv {
    [key: string]: string | undefined;
}

/** `[core] …` in a summary names the repo; `transfers` is `core`'s label. */
const REPO_ALIASES: Record<string, string> = { transfers: "core" };
const REPO_PREFIX = /^\s*\[([^\]]+)\]/;

/** What a ticket's summary says about its repository. */
export type RepoReference =
    | { kind: "none" }
    | { kind: "unknown"; name: string }
    | { kind: "found"; project: ManagedProject };

/**
 * Resolve the bracketed repo prefix.
 *
 * "No prefix" and "a prefix naming something unknown" are different answers: the first may fall back
 * to the workspace root, the second must not — a prefix is an instruction, and quietly running in the
 * root would work the wrong checkout.
 */
export function repoReference(
    summary: string,
    projects: ManagedProject[],
): RepoReference {
    const match = REPO_PREFIX.exec(summary);
    if (!match) return { kind: "none" };
    const raw = (match[1] ?? "").trim().toLowerCase();
    const name = REPO_ALIASES[raw] ?? raw;
    const project = projects.find(
        (candidate) => candidate.name.toLowerCase() === name,
    );
    return project
        ? { kind: "found", project }
        : { kind: "unknown", name: raw };
}

function sessionIndexDir(env: CliEnv): string {
    return join(stateRoot(env), "devbot", "autobot", "sessions");
}

function readSessionIndex(env: CliEnv): Set<string> {
    try {
        return new Set(readdirSync(sessionIndexDir(env)));
    } catch {
        return new Set();
    }
}

function recordSessionIndex(env: CliEnv, sessionId: string): void {
    try {
        mkdirSync(sessionIndexDir(env), { recursive: true });
        writeFileSync(join(sessionIndexDir(env), sessionId), "", { flag: "a" });
    } catch {
        // The index is housekeeping; a failure must not stop a run.
    }
}

function forgetSession(env: CliEnv, sessionId: string): void {
    try {
        rmSync(join(sessionIndexDir(env), sessionId), { force: true });
    } catch {
        // ignore
    }
}

/**
 * The `KEY=value` pairs of an `autobot.env` file, read without a shell.
 *
 * The file is how the cron entry supplies the credentials, and it is also how `say` resolves them when
 * running inside an agent: the child environment deliberately carries no `SLACK_*` variable, so the
 * token is looked up here at the moment it is needed and never becomes something the agent could echo.
 */
export function readEnvFile(contents: string): Record<string, string> {
    const values: Record<string, string> = {};
    for (const line of contents.split("\n")) {
        const match = /^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$/.exec(
            line,
        );
        if (!match) continue;
        const key = match[1] ?? "";
        let value = (match[2] ?? "").trim();
        if (
            (value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'"))
        ) {
            value = value.slice(1, -1);
        }
        if (key !== "") values[key] = value;
    }
    return values;
}

/** The environment plus the pairs from the configured env file; a real variable always wins. */
function envWithFile(env: CliEnv): CliEnv {
    const file =
        env.DEV_BOT_AUTOBOT_ENV ??
        join(env.HOME ?? "", ".config", "devbot", "autobot.env");
    try {
        return { ...readEnvFile(readFileSync(file, "utf8")), ...env };
    } catch {
        return env;
    }
}

function stateRoot(env: CliEnv): string {
    if (env.XDG_STATE_HOME && env.XDG_STATE_HOME.trim() !== "")
        return env.XDG_STATE_HOME;
    return join(env.HOME ?? process.env.HOME ?? ".", ".local", "state");
}

/** One client per distinct Jira connection, so instances stay independent of each other. */
function jiraClients(
    projects: AutobotProject[],
    env: CliEnv,
    mode: "polling" | "all" = "polling",
) {
    return jiraConnections(
        projects,
        (value) => resolveEnvReference(value, env),
        mode,
    ).map((group) => ({
        id: `${group.connection.baseUrl}\u0000${group.connection.email}\u0000${group.connection.token}`,
        ...group,
        client: createJiraClient(group.connection),
    }));
}

/** Per-connection conversation state: who the bot talks to, in which channel, and how far it read. */
interface ConversationState {
    userId: string;
    channelId: string;
    /** Newest message already handled. */
    watermark?: string;
    /** Thread per ticket, so a ticket's conversation stays contiguous. */
    threads?: Record<string, string>;
}

function slackRoot(env: CliEnv): string {
    return join(stateRoot(env), "devbot", "autobot", "slack");
}

/**
 * The on-disk name of a connection. The email and token are hashed rather than used: a token is a
 * credential and has no business in a path.
 */
function connectionKey(email: string, token: string): string {
    return createHash("sha256")
        .update(`${email}\u0000${token}`)
        .digest("hex")
        .slice(0, 16);
}

function readConversation(env: CliEnv, key: string): ConversationState | null {
    try {
        const raw = JSON.parse(
            readFileSync(join(slackRoot(env), `${key}.json`), "utf8"),
        ) as unknown;
        if (raw === null || typeof raw !== "object") return null;
        const record = raw as Record<string, unknown>;
        if (
            typeof record.userId !== "string" ||
            typeof record.channelId !== "string"
        )
            return null;
        return {
            userId: record.userId,
            channelId: record.channelId,
            ...(typeof record.watermark === "string"
                ? { watermark: record.watermark }
                : {}),
            ...(record.threads !== null && typeof record.threads === "object"
                ? { threads: record.threads as Record<string, string> }
                : {}),
        };
    } catch {
        return null;
    }
}

function writeConversation(
    env: CliEnv,
    key: string,
    state: ConversationState,
): void {
    mkdirSync(slackRoot(env), { recursive: true });
    writeFileSync(
        join(slackRoot(env), `${key}.json`),
        JSON.stringify(state),
        "utf8",
    );
}

function parksDir(env: CliEnv, key: string): string {
    return join(slackRoot(env), "parks", key);
}

function readParks(env: CliEnv, key: string): Park[] {
    const dir = parksDir(env, key);
    let names: string[] = [];
    try {
        names = readdirSync(dir);
    } catch {
        return [];
    }
    const parks: Park[] = [];
    for (const name of names) {
        if (!name.endsWith(".json")) continue;
        try {
            parks.push(
                parsePark(JSON.parse(readFileSync(join(dir, name), "utf8"))),
            );
        } catch {
            // A park that cannot be read is left alone: deleting it would lose a question the user saw.
            console.warn(`WARN: unreadable park ${join(dir, name)}`);
        }
    }
    return parks;
}

function writePark(env: CliEnv, key: string, park: Park): void {
    const dir = parksDir(env, key);
    mkdirSync(dir, { recursive: true });
    writeFileSync(join(dir, parkFileName(park)), serialisePark(park), "utf8");
}

/**
 * Give the park a run wrote the session that owns it.
 *
 * A question asked during the run that creates the session cannot name it, so this is where the id
 * becomes known. Scoped by project because two Jira sites can return the same ticket key, and a
 * task's id shares this field.
 */
function attachSession(
    env: CliEnv,
    groups: Array<{ key: string }>,
    kind: "ticket" | "task",
    subject: string,
    session: string,
    projectName: string,
): void {
    for (const group of groups) {
        for (const park of readParks(env, group.key)) {
            if (!parkBelongsTo(park, kind, subject, projectName)) continue;
            writePark(env, group.key, { ...park, session });
        }
    }
}

/**
 * Remove one park, and only if it is still the one that was answered.
 *
 * A resumed run may ask a follow-up question and overwrite the file while it runs; deleting then
 * would strand that question with no way to resume it.
 */
function clearPark(env: CliEnv, key: string, park: Park): void {
    const file = join(parksDir(env, key), parkFileName(park));
    try {
        const current = parsePark(JSON.parse(readFileSync(file, "utf8")));
        if (current.askedAt !== park.askedAt) return;
    } catch {
        return;
    }
    rmSync(file, { force: true });
}

/** Resolve the conversation once and keep it: the user id and channel never change. */
async function conversation(
    client: SlackTransport,
    email: string,
    env: CliEnv,
    key: string,
): Promise<ConversationState> {
    const cached = readConversation(env, key);
    if (cached) return cached;
    const userId = await client.resolveUser(email);
    const channelId = await client.openDm(userId);
    const state: ConversationState = { userId, channelId };
    writeConversation(env, key, state);
    return state;
}

function stateDirFor(project: AutobotProject): string {
    return join(project.path, project.devbotDir, "state", "devbot");
}

function toRef(project: AutobotProject | null) {
    return project ? { name: project.name, path: project.path } : null;
}

function required(env: CliEnv, key: string): string {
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

function binaryFor(root: string, harness: Harness): string {
    const key = `${root}\u0000${harness}`;
    const cached = binaryCache.get(key);
    if (cached !== undefined) return cached;
    const binary = resolveAgentBinary(harness, root);
    binaryCache.set(key, binary);
    return binary;
}

/** Where the AutoBot command's body lives, relative to the dev-bot install root. */
const START_COMMAND_FILE = join(
    "src",
    "agentic",
    "autobot",
    "commands",
    "autobot-work.md",
);

/**
 * Last resort when the command file is unreadable: the same instruction in one line. It is not the
 * preferred path — the file is the single source of truth — but a broken install should still start the
 * ticket rather than hand the agent a bare ticket key with no instructions.
 */
const FALLBACK_START_PROMPT =
    "Work ticket $ARGUMENTS to an open pull request, following `devbot:auto-dev` with " +
    "`devbot:autobot-mode` for everything the unattended run changes. " +
    "Sign every comment with `authored by AutoBot`.";

/**
 * The prompt that starts a run: the AutoBot command's body with the ticket substituted.
 *
 * Sent as plain text rather than as a slash command, because 2.x does not dispatch one from a run
 * message.
 */
function startPromptFor(root: string, ticketKey: string): string {
    let body = FALLBACK_START_PROMPT;
    try {
        body = stripFrontmatter(
            readFileSync(join(root, START_COMMAND_FILE), "utf8"),
        );
    } catch {
        // A missing command file is a broken install, not a reason to skip the ticket.
    }
    return renderCommand(body || FALLBACK_START_PROMPT, ticketKey);
}

function loadProjects(
    root: string,
    onError?: (message: string) => void,
): AutobotProject[] {
    const globalPath = join(root, ".devbot.global.jsonc");
    if (!existsSync(globalPath)) {
        throw new Error(`no global configuration at ${globalPath}`);
    }
    const globalConfig = parseJsonc(readFileSync(globalPath, "utf8"));
    return collectOptedInProjects(
        globalConfig,
        (projectPath) => {
            const file = join(projectPath, ".devbot.project.jsonc");
            return existsSync(file)
                ? parseJsonc(readFileSync(file, "utf8"))
                : null;
        },
        "global config",
        onError,
    );
}

export async function runTickCommand(
    env: CliEnv = process.env,
): Promise<TickReport> {
    const root = required(env, "DEV_BOT_ROOT");
    const instance = `autobot@${hostname()}`;

    const projects = loadProjects(root, (message) =>
        console.warn(`WARN: ${message}`),
    );
    // Poll only the projects whose harness is running: a stopped project's site must not produce work.
    const live = projects.filter((project) =>
        projectHasRunningDevbot(stateDirFor(project)),
    );
    const jiraGroups = jiraClients(live, env);
    // Not `live`: a parked question stays answerable after the harness exits, and a reply still
    // resumes the work the user is answering. Only *new* work is gated on a running harness.
    const slackGroups = slackConnections(projects, (value) =>
        resolveEnvReference(value, env),
    ).map((group) => ({
        ...group,
        key: connectionKey(group.connection.email, group.connection.token),
        client: createSlackClient(group.connection.token),
    }));

    // With no repository named, the session starts at the workspace root: every sibling checkout is
    // under it, and the agent resolves the owning project from the files it touches.
    const rootProject =
        projects.find(
            (project) =>
                project.path === root &&
                projectHasRunningDevbot(stateDirFor(project)),
        ) ?? null;

    const pathForTicket = (
        ticketKey: string,
        connection?: string,
    ): string | null => {
        const item = jiraItems.find(
            (ticket) =>
                ticket.key === ticketKey &&
                (ticket.connection ?? "") === (connection ?? ""),
        );
        if (!item) return null;
        const name = item.state?.project;
        if (name) {
            const project = projects.find(
                (candidate) => candidate.name === name,
            );
            return project && projectHasRunningDevbot(stateDirFor(project))
                ? project.path
                : null;
        }
        const reference = repoReference(item.summary, projects);
        if (reference.kind === "found") {
            return projectHasRunningDevbot(stateDirFor(reference.project))
                ? reference.project.path
                : null;
        }
        if (reference.kind === "unknown") return null;
        return rootProject?.path ?? null;
    };

    // Filled by the poll below; `pathForTicket` reads it when GitHub is queried.
    let jiraItems: Awaited<ReturnType<typeof pollJira>> = [];

    // The host a request's project runs. `resolveProject` only ever returns a managed project, so the
    // lookup succeeds; the default keeps a stale path from reaching a host that cannot run it.
    const harnessForRef = (ref: ProjectRef): Harness =>
        projects.find((candidate) => candidate.path === ref.path)?.harness ??
        DEFAULT_HARNESS;

    // Every path that starts a run — a ticket, a Slack answer, a scheduled prompt — goes through here,
    // so each one spawns the project's own binary. An unsupported host or a missing executable is a
    // per-ticket failure with a readable reason, not an exception that aborts the whole tick.
    const runAgentFor = async (harness: Harness, request: AgentRunRequest) => {
        try {
            return await runAgent(request, binaryFor(root, harness));
        } catch (error) {
            return { ok: false, summary: (error as Error).message };
        }
    };

    // Every side effect goes through the connection that found the ticket: two Jira sites can share an
    // issue key, so a single client keyed by key would write to the wrong one.
    const depsFor = (
        client: (typeof jiraGroups)[number]["client"],
        connectionId: string,
    ): ExecutorDeps => ({
        instance,
        runAgent: (request) =>
            runAgentFor(harnessForRef(request.project), request),
        startPrompt: (ticketKey) => startPromptFor(root, ticketKey),
        saveState: (ticketKey, state) =>
            client.setState(ticketKey, serialiseState(state)),
        clearState: (ticketKey) => client.setState(ticketKey, null),
        comment: (ticketKey, body) => client.addComment(ticketKey, body),
        closeTicket: (ticketKey, requestedBy) =>
            client.closeIssue(ticketKey, requestedBy),
        addLabels: (ticketKey, labels) => client.addLabels(ticketKey, labels),
        removeLabel: (ticketKey, label) => client.removeLabel(ticketKey, label),
        resolveProject: (ticketKey, state) => {
            const usable = (
                candidate: AutobotProject | null,
            ): AutobotProject | null =>
                candidate && projectHasRunningDevbot(stateDirFor(candidate))
                    ? candidate
                    : null;
            if (state) {
                return toRef(
                    usable(
                        projects.find(
                            (candidate) => candidate.name === state.project,
                        ) ?? null,
                    ),
                );
            }
            const item = jiraItems.find(
                (ticket) =>
                    ticket.key === ticketKey &&
                    (ticket.connection ?? "") === connectionId,
            );
            const reference: RepoReference = item
                ? repoReference(item.summary, projects)
                : { kind: "none" };
            // A prefix is an instruction: an unknown or not-live repository is a miss, never the root.
            if (reference.kind === "found")
                return toRef(usable(reference.project));
            if (reference.kind === "unknown") return null;
            return toRef(rootProject);
        },
        recordSession: (sessionId) => {
            recordSessionIndex(env, sessionId);
            return Promise.resolve();
        },
        attachSession: async (ticketKey, session, projectName) =>
            attachSession(
                env,
                slackGroups,
                "ticket",
                ticketKey,
                session,
                projectName,
            ),
    });

    const depsByConnection = new Map(
        jiraGroups.map((group) => [group.id, depsFor(group.client, group.id)]),
    );

    const handleSlack = async (): Promise<{ answered: string[] }> => {
        const answered: string[] = [];
        for (const group of slackGroups) {
            const store = await conversation(
                group.client,
                group.connection.email,
                env,
                group.key,
            );
            const report = await runSlackPass({
                channel: store.channelId,
                connection: store.userId,
                watermark: store.watermark,
                parks: () => readParks(env, group.key),
                history: (oldest) =>
                    group.client.history(store.channelId, oldest),
                replies: (threadTs) =>
                    group.client.replies(store.channelId, threadTs),
                answer: async (park, text) => {
                    // The park names its project, so a reply resumes in the checkout the work belongs
                    // to — even after the human harness has stopped: the user is answering a question
                    // AutoBot asked, and that answer must not be stranded.
                    const project = projects.find(
                        (candidate) => candidate.name === park.project,
                    );
                    if (!project)
                        return {
                            ok: false,
                            reason: `unknown project ${park.project}`,
                        };
                    const result = await runAgentFor(project.harness, {
                        project: { name: project.name, path: project.path },
                        session: park.session ?? null,
                        ticketKey: park.ticket,
                        prompt: answerPrompt(park, text),
                        env: resumeEnv(park),
                    });
                    return {
                        ok: result.ok,
                        reason: result.summary,
                        session: result.session,
                    };
                },
                clearPark: (park) => clearPark(env, group.key, park),
                log: (message) => console.log(message),
            });
            answered.push(...report.answered);
            writeConversation(env, group.key, {
                ...store,
                watermark: report.watermark,
            });
        }
        return { answered };
    };

    return runTick({
        instance,
        projects,
        now: new Date(),
        runningDevbot: (project) =>
            projectHasRunningDevbot(stateDirFor(project)),
        tryLock: () =>
            acquireMutex(
                join(stateRoot(env), "devbot", "autobot", "tick.lock"),
            ),
        handleSlack,
        pollJira: async () => {
            if (jiraGroups.length === 0) {
                throw new Error(
                    "autobot: polling is enabled but no active project sets jira_base_url, jira_email and jira_api_token",
                );
            }
            const polled: Awaited<ReturnType<typeof pollJira>> = [];
            for (const group of jiraGroups) {
                const items = await pollJira({
                    transport: group.client,
                    assignees: effectiveAssignees(group.projects),
                    onError: (message) => console.warn(`WARN: ${message}`),
                });
                for (const item of items)
                    polled.push({ ...item, connection: group.id });
            }
            jiraItems = polled;
            for (const project of projects)
                sweepDeadLocks(stateDirFor(project));
            return jiraItems;
        },
        pollGithub: (tickets) =>
            pollGithub({
                tickets,
                transport: createGithubTransport(pathForTicket),
            }),
        execute: (action) => {
            const deps = depsByConnection.get(action.ticket.connection ?? "");
            if (!deps) {
                throw new Error(
                    "autobot: no Jira connection is configured for this ticket",
                );
            }
            return executeAction(action, deps);
        },
        runPrompt: async (project, prompt) => {
            const id = promptId(prompt);
            // A task waiting on an answer must not start a second run: it would write the same park
            // and the reply would resume whichever run happened to be there.
            if (
                slackGroups.some((group) =>
                    taskIsParked(readParks(env, group.key), id, project.name),
                )
            ) {
                return {
                    kind: "prompt",
                    performed: false,
                    reason: "waiting on an answer",
                };
            }
            const result = await runAgentFor(project.harness, {
                project: { name: project.name, path: project.path },
                session: null,
                ticketKey: "",
                prompt: prompt.prompt,
                // A task has no ticket; this is what `say` addresses and keys its thread by.
                env: { DEV_BOT_AUTOBOT_PROMPT: id },
            });
            if (result.ok && result.session) {
                recordSessionIndex(env, result.session);
                // A question the task asked is answered on a later tick; the resume has to land in
                // the session that asked it, not in a fresh one.
                await attachSession(
                    env,
                    slackGroups,
                    "task",
                    id,
                    result.session,
                    project.name,
                );
            }
            return {
                kind: "prompt",
                performed: result.ok,
                reason: result.summary,
            };
        },
        log: (message) => console.log(message),
    });
}

export interface SayOptions {
    text: string;
    ticket: string;
    phase?: ParkPhase;
}

/**
 * The managed project a command runs inside: an exact path, or a directory below one.
 *
 * Shared by `say` and `comment`, which both act on behalf of the checkout the agent is working in.
 */
function projectFor(env: CliEnv, cwd: string, command: string): AutobotProject {
    const projects = loadProjects(required(env, "DEV_BOT_ROOT"));
    const project =
        projects.find((candidate) => candidate.path === cwd) ??
        projects.find((candidate) => cwd.startsWith(`${candidate.path}/`));
    if (!project)
        throw new Error(`${command}: ${cwd} is not a managed project`);
    return project;
}

/**
 * `autobot say` — post one message to the user's direct message, and optionally park the run.
 *
 * The agent calls this instead of holding a Slack token: the token is resolved here from the project
 * configuration and never enters the prompt. The ticket comes from the environment the executor set,
 * so the agent does not have to name it on every line.
 *
 * `--ask` writes the park record. That record is what turns "I asked" into "the next tick knows a
 * reply is expected" — without it the question would be a message nobody is waiting for.
 */
export async function runSayCommand(
    argv: string[],
    env: CliEnv = process.env,
    cwd: string = process.cwd(),
    transport: (token: string) => SlackTransport = createSlackClient,
): Promise<{ posted: boolean; subject: string; threadTs: string }> {
    let phase: ParkPhase | undefined;
    let ask = false;
    // The environment is authoritative inside a run; `--ticket` is a hand check, outside one.
    const envTicket = env.DEV_BOT_AUTOBOT_TICKET ?? "";
    const task = env.DEV_BOT_AUTOBOT_PROMPT ?? "";
    const inRun = envTicket !== "" || task !== "";
    let ticket = envTicket;
    const words: string[] = [];
    for (let i = 0; i < argv.length; i += 1) {
        const arg = argv[i] ?? "";
        if (arg === "--ask") {
            ask = true;
            continue;
        }
        if (arg === "--phase") {
            phase = argv[++i] as ParkPhase;
            continue;
        }
        if (arg === "--ticket") {
            if (inRun)
                throw new Error(
                    "autobot say: --ticket is a hand check — a run names its own subject",
                );
            ticket = argv[++i] ?? "";
            continue;
        }
        words.push(arg);
    }
    const text = words.join(" ").trim();
    if (text === "") throw new Error("autobot say: no message given");
    // Validate before posting: a typo must not leave a question on Slack that nothing will resume.
    if (
        phase !== undefined &&
        !(PARK_PHASES as readonly string[]).includes(phase)
    ) {
        throw new Error(
            `autobot say: --phase must be one of ${PARK_PHASES.join(", ")}`,
        );
    }
    if (ask && phase === undefined) {
        throw new Error(
            `autobot say: --ask needs --phase (${PARK_PHASES.join(", ")})`,
        );
    }
    if (!ask && phase !== undefined) {
        throw new Error("autobot say: --phase only makes sense with --ask");
    }
    if (ticket === "" && task === "") {
        throw new Error(
            "autobot say: no subject — pass --ticket KEY, or run from an AutoBot task",
        );
    }
    // A ticket run talks on the ticket and nowhere else.
    if (envTicket !== "") {
        throw new Error(
            "autobot say: a ticket run talks on the ticket — use `devbot tool autobot comment`",
        );
    }
    if (ask && task === "") {
        throw new Error(
            "autobot say: --ask is for scheduled tasks — a ticket asks on the ticket with `devbot tool autobot comment`",
        );
    }

    const project = projectFor(env, cwd, "autobot say");

    // The token is resolved here, at the moment it is needed: the agent's environment carries no
    // `SLACK_*` variable, so the value comes from the env file instead.
    const resolved = envWithFile(env);
    const group = slackConnections(
        [project],
        (value) => resolveEnvReference(value, resolved),
        "all",
    )[0];
    if (!group) {
        throw new Error(
            `autobot say: ${project.name} has no slack_user_email and slack_bot_token configured`,
        );
    }

    const client = transport(group.connection.token);
    const key = connectionKey(group.connection.email, group.connection.token);
    const store = await conversation(client, group.connection.email, env, key);
    // Keyed by project as well as subject: two sites can share a ticket key on one connection, and a
    // task's id must not collide with one.
    const keyed = threadKey(
        project.name,
        ticket === "" ? `prompt:${task}` : ticket,
    );
    const threadTs = store.threads?.[keyed];
    const posted = await client.post(store.channelId, text, threadTs);
    // The first message of a subject opens its thread; every later one joins it.
    const thread = threadTs ?? posted;
    writeConversation(env, key, {
        ...store,
        threads: { ...(store.threads ?? {}), [keyed]: thread },
    });

    if (ask && phase !== undefined) {
        // `--ask` was refused without a task above, so `task` is the subject here.
        writePark(env, key, {
            ticket: task,
            prompt: task,
            project: project.name,
            connection: store.userId,
            channel: store.channelId,
            threadTs: thread,
            phase,
            question: text,
            askedAt: posted,
            ...(env.DEV_BOT_AUTOBOT_SESSION === undefined ||
            env.DEV_BOT_AUTOBOT_SESSION === ""
                ? {}
                : { session: env.DEV_BOT_AUTOBOT_SESSION }),
        });
    }

    // The subject is the ticket key or the task's id: whatever the thread is keyed by.
    return {
        posted: true,
        subject: ticket === "" ? task : ticket,
        threadTs: thread,
    };
}

/**
 * The environment a resumed run carries: the task it is, or the ticket it is.
 *
 * Exported because getting it backwards fails quietly — the run would simply comment on an issue
 * named after a task.
 */
export function resumeEnv(
    park: Pick<Park, "ticket" | "prompt" | "session">,
): Record<string, string> {
    return {
        ...(park.prompt === undefined
            ? { DEV_BOT_AUTOBOT_TICKET: park.ticket }
            : { DEV_BOT_AUTOBOT_PROMPT: park.prompt }),
        ...(park.session === undefined
            ? {}
            : { DEV_BOT_AUTOBOT_SESSION: park.session }),
    };
}

/**
 * `autobot comment` — post one comment on the ticket this run is working.
 *
 * The ticket path talks on the ticket, never on Slack. The Jira client signs the body, so the next
 * tick can tell AutoBot's own comment from a human's; the mention is the one the executor placed in
 * the environment, which is where the ticket's fields are already known — so nothing is read back
 * here and the agent never handles an account id.
 */
export async function runCommentCommand(
    argv: string[],
    env: CliEnv = process.env,
    cwd: string = process.cwd(),
    transport: (
        connection: JiraConnection,
    ) => Pick<JiraClient, "addComment"> = (connection) =>
        createJiraClient(connection),
): Promise<{ commented: boolean; ticket: string; mentioned: boolean }> {
    let mention = true;
    // The environment is authoritative inside a run; `--ticket` is a hand check, outside one.
    const envTicket = env.DEV_BOT_AUTOBOT_TICKET ?? "";
    const inRun = envTicket !== "" || (env.DEV_BOT_AUTOBOT_PROMPT ?? "") !== "";
    let ticket = envTicket;
    const words: string[] = [];
    for (let i = 0; i < argv.length; i += 1) {
        const arg = argv[i] ?? "";
        if (arg === "--no-mention") {
            mention = false;
            continue;
        }
        if (arg === "--ticket") {
            if (inRun)
                throw new Error(
                    "autobot comment: --ticket is a hand check — a run writes on its own ticket",
                );
            ticket = argv[++i] ?? "";
            continue;
        }
        words.push(arg);
    }
    const text = words.join(" ").trim();
    if (text === "") throw new Error("autobot comment: no comment given");
    if (ticket === "") {
        throw new Error(
            "autobot comment: no ticket — pass --ticket KEY or run from an AutoBot session",
        );
    }

    const project = projectFor(env, cwd, "autobot comment");
    // The connection is resolved at the moment it is needed, from the env file: the agent's own
    // environment carries no Jira credential.
    const resolved = envWithFile(env);
    const group = jiraConnections(
        [project],
        (value) => resolveEnvReference(value, resolved),
        "all",
    )[0];
    if (!group) {
        throw new Error(
            `autobot comment: ${project.name} has no jira_base_url, jira_email and jira_api_token configured`,
        );
    }

    const tag = mention ? (env.DEV_BOT_AUTOBOT_MENTION ?? "") : "";
    const body = tag === "" ? text : `${tag}\n\n${text}`;
    await transport(group.connection).addComment(ticket, body);
    return { commented: true, ticket, mentioned: tag !== "" };
}

/**
 * Delete opencode sessions no ticket points at, then reclaim the space.
 *
 * Deterministic on purpose: this is the one job that must not be handed to a model. Run it from its
 * own crontab line rather than from a configured prompt.
 */
export async function runCleanupCommand(
    env: CliEnv = process.env,
): Promise<CleanupReport> {
    const root = required(env, "DEV_BOT_ROOT");

    // A live harness owns the opencode store: deleting sessions or vacuuming under it can block or
    // corrupt the database. Cleanup waits for a quiet machine.
    const managed = loadProjects(root, (message) =>
        console.warn(`WARN: ${message}`),
    );
    if (
        managed.some((project) => projectHasRunningDevbot(stateDirFor(project)))
    ) {
        console.warn("WARN: a devbot harness is running — skipping cleanup");
        return { deleted: [], kept: 0 };
    }

    // Cleanup must not delete a session a tick is using right now.
    const lock = acquireMutex(
        join(stateRoot(env), "devbot", "autobot", "tick.lock"),
    );
    if (!lock) {
        console.warn("WARN: a tick is running — skipping cleanup");
        return { deleted: [], kept: 0 };
    }
    try {
        return await cleanupLocked(env, root);
    } finally {
        lock.release();
    }
}

async function cleanupLocked(
    env: CliEnv,
    root: string,
): Promise<CleanupReport> {
    const managed = loadProjects(root, (message) =>
        console.warn(`WARN: ${message}`),
    );
    // Cleanup must cover every site it scans, so it polls all configured connections, not only the
    // ones whose poll switches are on.
    const groups = jiraClients(managed, env, "all");
    if (groups.length === 0) {
        // Without a connection the referenced sessions cannot be known, and deleting blind is worse than
        // not cleaning.
        console.warn(
            "WARN: no Jira connection is configured — skipping cleanup",
        );
        return { deleted: [], kept: 0 };
    }

    let pollFailed = false;
    const items: Awaited<ReturnType<typeof pollJira>> = [];
    for (const group of groups) {
        const polled = await pollJira({
            transport: group.client,
            onError: (message) => {
                pollFailed = true;
                console.warn(`WARN: ${message}`);
            },
        });
        items.push(...polled);
    }
    if (pollFailed) {
        // A ticket whose state could not be read would look unreferenced, so its session would be deleted.
        console.warn(
            "WARN: a ticket could not be read — skipping cleanup this run",
        );
        return { deleted: [], kept: 0 };
    }

    // A task's park is the only reference to its session, so it counts exactly like ticket state:
    // deleting one would strand a question the user has not answered yet.
    const parks = slackConnections(
        managed,
        (value) => resolveEnvReference(value, envWithFile(env)),
        "all",
    ).flatMap((group) =>
        readParks(
            env,
            connectionKey(group.connection.email, group.connection.token),
        ),
    );
    const referenced = referencedSessions(items, parks);

    // Only sessions this module created are candidates: the index is written when a session starts, so
    // a developer's own sessions in the same project directory are never touched.
    const owned = readSessionIndex(env);
    const projectBySession = new Map<string, AutobotProject>();
    const sessions: SessionSummary[] = [];
    for (const project of managed) {
        // A project with no connection cannot have its referenced sessions known, so its sessions are
        // never candidates — deleting them would be deleting on partial evidence.
        if (!project.config.jiraBaseUrl) {
            console.warn(
                `WARN: ${project.name} has no Jira connection — its sessions are excluded from cleanup`,
            );
            continue;
        }
        // Only an OpenCode host keeps sessions this pass can see and delete.
        let binary: string;
        try {
            binary = binaryFor(root, project.harness);
        } catch (error) {
            console.warn(
                `WARN: ${project.name}: ${(error as Error).message} — its sessions are excluded from cleanup`,
            );
            continue;
        }
        for (const session of await listOpencodeSessions(
            project.path,
            binary,
        )) {
            if (!owned.has(session.id) || projectBySession.has(session.id))
                continue;
            projectBySession.set(session.id, project);
            sessions.push(session);
        }
    }

    // Which hosts this pass actually deleted from decides whether it compacts at all: v2 has no `db`
    // subcommand, and a v2-only pass must never run v1's vacuum over the shared store.
    const deletedHarnesses = new Set<Harness>();

    return cleanupSessions({
        sessions,
        referenced,
        now: new Date(),
        deleteSession: async (id) => {
            const project = projectBySession.get(id);
            const harness = project?.harness ?? DEFAULT_HARNESS;
            // `session delete` resolves against its working directory, the same one that listed it.
            await deleteOpencodeSession(
                id,
                project?.path ?? root,
                binaryFor(root, harness),
            );
            deletedHarnesses.add(harness);
            forgetSession(env, id);
        },
        vacuum: async () => {
            if (!deletedHarnesses.has("opencode")) return;
            await vacuumOpencodeDatabase(root, binaryFor(root, "opencode"));
        },
    });
}
