/**
 * `slackbot tick` and `slackbot say`: the scheduled-task half of AutoBot.
 *
 * A task has no ticket. It runs on a cron schedule, talks to one person over a Slack direct message,
 * and parks a question the reply will resume. Everything here resolves paths, environment and process
 * boundaries; the decisions live in the pure modules.
 */

import { createHash } from "node:crypto";
import {
    mkdirSync,
    readFileSync,
    readdirSync,
    rmSync,
    writeFileSync,
} from "node:fs";
import { join } from "node:path";

import {
    runAgent,
    type AgentRunRequest,
    type AgentRunResult,
} from "../../../../_shared/autobot/opencode.ts";
import {
    binaryFor,
    envWithFile,
    recordSessionIndex,
    required,
    stateRoot,
    type CliEnv,
} from "../../../../_shared/autobot/runtime.ts";
import {
    loadProjects,
    parseSlackbotProfiles,
    promptId,
    slackConnections,
    type SlackbotProject,
} from "./config.ts";
import { resolveEnvReference } from "../../../../_shared/autobot/envref.ts";
import {
    PARK_PHASES,
    parkBelongsTo,
    parkFileName,
    parsePark,
    taskIsParked,
    threadKey,
    serialisePark,
    type Park,
    type ParkPhase,
} from "./park.ts";
import { projectHasRunningDevbot } from "../../../../_shared/autobot/lock.ts";
import { acquireMutex } from "../../../../_shared/autobot/mutex.ts";
import { createSlackClient, type SlackTransport } from "./slack.ts";
import { answerPrompt, runSlackPass } from "./slackrun.ts";
import { runTick } from "./tick.ts";

/** Per-connection conversation state: who the bot talks to, in which channel, and how far it read. */
interface ConversationState {
    userId: string;
    channelId: string;
    /** Newest message already handled. */
    watermark?: string;
    /** Thread per task, so a task's conversation stays contiguous. */
    threads?: Record<string, string>;
}

function slackRoot(env: CliEnv): string {
    return join(stateRoot(env), "devbot", "slackbot");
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

/**
 * The connection's parks, and whether every one of them could be read.
 *
 * A park that cannot be parsed is left on disk — deleting it would lose a question the user saw —
 * but the set it was part of is then incomplete: a reply in its thread would match nothing, and a
 * pass that carried on would advance the watermark past that answer for good.
 */
function readParks(
    env: CliEnv,
    key: string,
): { parks: Park[]; complete: boolean } {
    const dir = parksDir(env, key);
    let names: string[] = [];
    try {
        names = readdirSync(dir);
    } catch (error) {
        // Only a missing directory is an empty set; any other failure hides parks.
        const code = (error as { code?: string }).code;
        return { parks: [], complete: code === "ENOENT" };
    }
    const parks: Park[] = [];
    let complete = true;
    for (const name of names) {
        if (!name.endsWith(".json")) continue;
        try {
            parks.push(
                parsePark(JSON.parse(readFileSync(join(dir, name), "utf8"))),
            );
        } catch {
            complete = false;
            console.warn(`WARN: unreadable park ${join(dir, name)}`);
        }
    }
    return { parks, complete };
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
 * becomes known.
 */
export function attachSession(
    env: CliEnv,
    groups: Array<{ key: string }>,
    id: string,
    session: string,
    projectName: string,
): void {
    for (const group of groups) {
        for (const park of readParks(env, group.key).parks) {
            // Task parks only: a ticket may share the id, and its park must not take this session.
            if (!parkBelongsTo(park, "task", id, projectName)) continue;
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

function stateDirFor(project: SlackbotProject): string {
    return join(project.path, project.devbotDir, "state", "devbot");
}

/** The managed project a command runs inside: an exact path, or a directory below one. */
function projectFor(
    env: CliEnv,
    cwd: string,
    command: string,
): SlackbotProject {
    const projects = loadProjects(required(env, "DEV_BOT_ROOT"));
    const project =
        projects.find((candidate) => candidate.path === cwd) ??
        projects.find((candidate) => cwd.startsWith(`${candidate.path}/`));
    if (!project)
        throw new Error(`${command}: ${cwd} is not a managed project`);
    return project;
}

/**
 * The environment a resumed run carries.
 *
 * Exported because getting it wrong fails quietly: the run would simply message a thread keyed by a
 * task that no longer exists.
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

export interface SayOptions {
    text: string;
    phase?: ParkPhase;
}

/**
 * `slackbot say` — post one message to the user's direct message, and optionally park the run.
 *
 * The agent calls this instead of holding a Slack token: the token is resolved here from the project
 * configuration and never enters the prompt.
 */
export async function runSayCommand(
    argv: string[],
    env: CliEnv = process.env,
    cwd: string = process.cwd(),
    transport: (token: string) => SlackTransport = createSlackClient,
): Promise<{ posted: boolean; subject: string; threadTs: string }> {
    let phase: ParkPhase | undefined;
    let ask = false;
    const task = env.DEV_BOT_AUTOBOT_PROMPT ?? "";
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
        words.push(arg);
    }
    const text = words.join(" ").trim();
    if (text === "") throw new Error("slackbot say: no message given");
    if (
        phase !== undefined &&
        !(PARK_PHASES as readonly string[]).includes(phase)
    ) {
        throw new Error(
            `slackbot say: --phase must be one of ${PARK_PHASES.join(", ")}`,
        );
    }
    if (ask && phase === undefined) {
        throw new Error(
            `slackbot say: --ask needs --phase (${PARK_PHASES.join(", ")})`,
        );
    }
    if (!ask && phase !== undefined) {
        throw new Error("slackbot say: --phase only makes sense with --ask");
    }
    if (task === "") {
        throw new Error(
            "slackbot say: no task — run from a SlackBot task, or set DEV_BOT_AUTOBOT_PROMPT",
        );
    }

    const project = projectFor(env, cwd, "slackbot say");
    const resolved = envWithFile(env);
    const group = slackConnections(
        [project],
        (value) => resolveEnvReference(value, resolved),
        "all",
    )[0];
    if (!group) {
        throw new Error(
            `slackbot say: ${project.name} has no slack_user_email and slack_bot_token configured`,
        );
    }

    const client = transport(group.connection.token);
    const key = connectionKey(group.connection.email, group.connection.token);
    const store = await conversation(client, group.connection.email, env, key);
    const keyed = threadKey(project.name, `prompt:${task}`);
    const threadTs = store.threads?.[keyed];
    const posted = await client.post(store.channelId, text, threadTs);
    // The first message of a task opens its thread; every later one joins it.
    const thread = threadTs ?? posted;
    writeConversation(env, key, {
        ...store,
        threads: { ...(store.threads ?? {}), [keyed]: thread },
    });

    if (ask && phase !== undefined) {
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

    return { posted: true, subject: task, threadTs: thread };
}

/** One SlackBot tick: answer replies, then run whatever task is due. */
/**
 * What a tick test may replace: the Slack transport factory and the agent runner. Defaults are the
 * real ones.
 */
export interface TickCommandDeps {
    transport?: (token: string) => SlackTransport;
    runAgent?: (
        request: AgentRunRequest,
        command: string,
    ) => Promise<AgentRunResult>;
}

export async function runTickCommand(
    env: CliEnv = process.env,
    deps: TickCommandDeps = {},
) {
    const transport = deps.transport ?? createSlackClient;
    const root = required(env, "DEV_BOT_ROOT");
    const projects = loadProjects(root, (message) =>
        console.warn(`WARN: ${message}`),
    );
    const withClients = (mode: "polling" | "all") =>
        slackConnections(
            projects,
            (value) => resolveEnvReference(value, envWithFile(env)),
            mode,
        ).map((group) => ({
            ...group,
            key: connectionKey(group.connection.email, group.connection.token),
            client: transport(group.connection.token),
        }));
    // `all` for park lookups — a task with a configured pair still has a park to find with
    // `poll_slack` off. Replies however are read only for connections whose project asks for it.
    const groups = withClients("all");
    const pollGroups = withClients("polling");

    // Not `live`: a parked question stays answerable after the harness exits, and a reply still
    // resumes the work the user is answering. Only *new* work is gated on a running harness.
    const handleSlack = async (): Promise<{ answered: string[] }> => {
        const answered: string[] = [];
        for (const group of pollGroups) {
            const store = await conversation(
                group.client,
                group.connection.email,
                env,
                group.key,
            );
            const parks = readParks(env, group.key);
            if (!parks.complete) {
                console.warn(
                    `WARN: an unreadable park in ${group.key} — skipping the pass so no reply is lost`,
                );
                continue;
            }
            const report = await runSlackPass({
                channel: store.channelId,
                connection: store.userId,
                watermark: store.watermark,
                parks: () => parks.parks,
                history: (oldest) =>
                    group.client.history(store.channelId, oldest),
                replies: (threadTs) =>
                    group.client.replies(store.channelId, threadTs),
                answer: async (park, text) => {
                    const project = projects.find(
                        (candidate) => candidate.name === park.project,
                    );
                    if (!project)
                        return {
                            ok: false,
                            reason: `unknown project ${park.project}`,
                        };
                    const result = await withAgent(project, {
                        session: park.session ?? null,
                        prompt: answerPrompt(park, text),
                        env: {
                            ...resumeEnv(park),
                        },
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
        projects,
        now: new Date(),
        runningDevbot: (project) =>
            projectHasRunningDevbot(stateDirFor(project)),
        handleSlack,
        tryLock: () => acquireMutex(join(slackRoot(env), "tick.lock")),
        runPrompt: async (project, prompt) => {
            const id = promptId(prompt);
            // A task waiting on an answer must not start a second run: it would write the same park
            // and the reply would resume whichever run happened to be there.
            const readable = groups.map((group) => readParks(env, group.key));
            if (readable.some((entry) => !entry.complete)) {
                // An unreadable park may be this task's own question; starting again would overwrite
                // it, and skipping loses nothing because the next tick retries.
                return {
                    kind: "prompt",
                    performed: false,
                    reason: "a park could not be read",
                };
            }
            if (
                readable.some((entry) =>
                    taskIsParked(entry.parks, id, project.name),
                )
            ) {
                return {
                    kind: "prompt",
                    performed: false,
                    reason: "waiting on an answer",
                };
            }
            const result = await withAgent(project, {
                session: null,
                prompt: prompt.prompt,
                env: { DEV_BOT_AUTOBOT_PROMPT: id },
            });
            if (result.ok && result.session) {
                recordSessionIndex(env, result.session);
                attachSession(env, groups, id, result.session, project.name);
            }
            return {
                kind: "prompt",
                performed: result.ok,
                reason: result.summary,
            };
        },
        log: (message) => console.log(message),
    });

    /**
     * Start one session in the project's own checkout with its own binary.
     *
     * An unsupported host or a missing executable is a per-task failure with a readable reason, not an
     * exception that aborts the tick.
     */
    async function withAgent(
        project: SlackbotProject,
        request: {
            session: string | null;
            prompt: string;
            env: Record<string, string>;
        },
    ) {
        try {
            const request_: AgentRunRequest = {
                project: { name: project.name, path: project.path },
                session: request.session,
                ticketKey: "",
                prompt: request.prompt,
                env: request.env,
            };
            if (deps.runAgent !== undefined) {
                return await deps.runAgent(request_, "");
            }
            return await runAgent(request_, binaryFor(root, project.harness));
        } catch (error) {
            return { ok: false, summary: (error as Error).message };
        }
    }
}
