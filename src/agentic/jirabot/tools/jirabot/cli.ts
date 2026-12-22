import { hostname } from "node:os";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { createHash } from "node:crypto";

import {
    effectiveAssignees,
    jiraConnections,
    loadCleanupProjects,
    loadProjects,
    type JirabotConfig,
    type JirabotProject,
    type JiraConnection,
} from "./config.ts";
import type { ManagedProject } from "../../../../_shared/autobot/config.ts";
import {
    cleanupSessions,
    referencedSessions,
    type CleanupReport,
    type SessionSummary,
} from "../../../../_shared/autobot/cleanup.ts";
import type {
    AgentRunRequest,
    AgentRunResult,
    ExecutionOutcome,
} from "../../../../_shared/autobot/opencode.ts";
import { executeAction } from "./executor.ts";
import type { ExecutorDeps, ProjectRef } from "./executor.ts";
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
    deleteOpencodeSession,
    listOpencodeSessions,
    runAgent,
    vacuumOpencodeDatabase,
} from "../../../../_shared/autobot/opencode.ts";
import {
    binaryFor,
    envWithFile,
    forgetSession,
    readEnvFile,
    readSessionIndex,
    recordSessionIndex,
    required,
    stateRoot,
    type CliEnv,
} from "../../../../_shared/autobot/runtime.ts";
import { parkedSessionIds } from "../../../../_shared/autobot/parks.ts";
import { pollJira } from "./jira.ts";
import {
    isProcessAlive,
    projectHasRunningDevbot,
    sweepDeadLocks,
} from "../../../../_shared/autobot/lock.ts";
import { acquireMutex } from "../../../../_shared/autobot/mutex.ts";
import { serialiseState } from "./state.ts";
import { runTick, type TickReport } from "./tick.ts";
import { startTickMetrics, type TickMetrics } from "./metrics.ts";
import {
    createGithubTransport,
    createJiraClient,
    type JiraClient,
} from "./transports.ts";

/**
 * The `autobot tick` command: read the workspace configuration, wire the real transports, run one tick.
 *
 * Everything that decides *what* happens lives in the pure modules; this file only resolves paths,
 * environment and process boundaries.
 */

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

/**
 * The `KEY=value` pairs of an `autobot.env` file, read without a shell.
 *
 * The file is how the cron entry supplies the credentials, and it is also how `say` resolves them when
 * running inside an agent: the child environment deliberately carries no `SLACK_*` variable, so the
 * token is looked up here at the moment it is needed and never becomes something the agent could echo.
 */
/**
 * What a clean-up test may replace: the Jira transport, the liveness probe, and the three opencode
 * session calls. Defaults are the real ones.
 */
export interface CleanupDeps {
    jiraTransport?: (connection: JiraConnection) => JiraClient;
    isAlive?: (pid: number) => boolean;
    listSessions?: (cwd: string, command: string) => Promise<SessionSummary[]>;
    deleteSession?: (id: string, cwd: string, command: string) => Promise<void>;
    vacuum?: (cwd: string, command: string) => Promise<void>;
}

/** One client per distinct Jira connection, so instances stay independent of each other. */
function jiraClients(
    projects: JirabotProject[],
    env: CliEnv,
    mode: "polling" | "all" = "polling",
    transport: (connection: JiraConnection) => JiraClient = createJiraClient,
) {
    return jiraConnections(
        projects,
        (value) => resolveEnvReference(value, env),
        mode,
    ).map((group) => ({
        id: `${group.connection.baseUrl}\u0000${group.connection.email}\u0000${group.connection.token}`,
        ...group,
        client: transport(group.connection),
    }));
}

/** The module's per-project runtime directory, holding the harness lock and state. */
function stateDirFor(project: { path: string; devbotDir: string }): string {
    return join(project.path, project.devbotDir, "state", "devbot");
}

function toRef(project: JirabotProject | null) {
    return project ? { name: project.name, path: project.path } : null;
}
const START_COMMAND_FILE = join(
    "src",
    "agentic",
    "jirabot",
    "commands",
    "jirabot-work.md",
);

/**
 * Last resort when the command file is unreadable: the same instruction in one line. It is not the
 * preferred path — the file is the single source of truth — but a broken install should still start the
 * ticket rather than hand the agent a bare ticket key with no instructions.
 */
const FALLBACK_START_PROMPT =
    "Work ticket $ARGUMENTS to an open pull request, following `devbot:auto-dev` with " +
    "`devbot:jirabot-mode` for everything the unattended run changes. " +
    "Sign every comment with `authored by AutoBot`.";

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

export async function runTickCommand(
    env: CliEnv = process.env,
): Promise<TickReport & { metrics: TickMetrics }> {
    const metrics = startTickMetrics();
    const root = required(env, "DEV_BOT_ROOT");
    const instance = `jirabot@${hostname()}`;

    const projects = loadProjects(root, (message) =>
        console.warn(`WARN: ${message}`),
    );
    // Poll only the projects whose harness is running: a stopped project's site must not produce work.
    const live = projects.filter((project) =>
        projectHasRunningDevbot(stateDirFor(project)),
    );
    const jiraGroups = jiraClients(live, env, "polling", (connection) =>
        createJiraClient(connection, undefined, () => metrics.recordJiraCall()),
    );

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
            const project = projects.find(
                (candidate) => candidate.name === reference.project.name,
            );
            return project && projectHasRunningDevbot(stateDirFor(project))
                ? project.path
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
        const startedAt = performance.now();
        try {
            return await runAgent(request, binaryFor(root, harness));
        } catch (error) {
            return { ok: false, summary: (error as Error).message };
        } finally {
            metrics.recordAgentRun(performance.now() - startedAt);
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
                candidate: JirabotProject | null,
            ): JirabotProject | null =>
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
                return toRef(
                    usable(
                        projects.find(
                            (candidate) =>
                                candidate.name === reference.project.name,
                        ) ?? null,
                    ),
                );
            if (reference.kind === "unknown") return null;
            return toRef(rootProject);
        },
        recordSession: (sessionId) => {
            recordSessionIndex(env, sessionId);
            return Promise.resolve();
        },
    });

    const depsByConnection = new Map(
        jiraGroups.map((group) => [group.id, depsFor(group.client, group.id)]),
    );

    const report = await runTick({
        instance,
        projects,
        now: new Date(),
        runningDevbot: (project) =>
            projectHasRunningDevbot(stateDirFor(project)),
        tryLock: () =>
            acquireMutex(
                join(stateRoot(env), "devbot", "jirabot", "tick.lock"),
            ),
        pollJira: async () => {
            if (jiraGroups.length === 0) {
                throw new Error(
                    "jirabot: polling is enabled but no active project sets jira_base_url, jira_email and jira_api_token",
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
                    "jirabot: no Jira connection is configured for this ticket",
                );
            }
            return executeAction(action, deps);
        },
        log: (message) => console.log(message),
    });
    return { ...report, metrics: metrics.finish() };
}

/** The managed project a command runs inside: an exact path, or a directory below one. */
function projectFor(env: CliEnv, cwd: string, command: string): JirabotProject {
    const projects = loadProjects(required(env, "DEV_BOT_ROOT"));
    const project =
        projects.find((candidate) => candidate.path === cwd) ??
        projects.find((candidate) => cwd.startsWith(`${candidate.path}/`));
    if (!project)
        throw new Error(`${command}: ${cwd} is not a managed project`);
    return project;
}

/**
 * `jirabot comment` — post one comment on the ticket this run is working.
 *
 * The ticket path talks on the ticket, never on Slack. The Jira client signs the body, so the next
 * tick can tell JiraBot's own comment from a human's; the mention is the one the executor placed in
 * the environment, which is where the ticket's fields are already known.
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
                    "jirabot comment: --ticket is a hand check — a run writes on its own ticket",
                );
            ticket = argv[++i] ?? "";
            continue;
        }
        words.push(arg);
    }
    const text = words.join(" ").trim();
    if (text === "") throw new Error("jirabot comment: no comment given");
    if (ticket === "") {
        throw new Error(
            "jirabot comment: no ticket — pass --ticket KEY or run from an AutoBot session",
        );
    }

    const project = projectFor(env, cwd, "jirabot comment");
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
            `jirabot comment: ${project.name} has no jira_base_url, jira_email and jira_api_token configured`,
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
    deps: CleanupDeps = {},
): Promise<CleanupReport> {
    const root = required(env, "DEV_BOT_ROOT");
    const isAlive = deps.isAlive ?? isProcessAlive;

    // A live harness owns the opencode store: deleting sessions or vacuuming under it can block or
    // corrupt the database. Cleanup waits for a quiet machine.
    // Every registered project, not only the ticket pollers: a harness running in a SlackBot-only
    // project owns the same OpenCode store.
    const managed = loadCleanupProjects(root, (message) =>
        console.warn(`WARN: ${message}`),
    );
    if (!managed.complete) {
        // A project could not be read: its harness lock and sessions are invisible to this pass.
        console.warn(
            "WARN: a project could not be read — skipping cleanup this run",
        );
        return { deleted: [], kept: 0 };
    }
    if (
        managed.projects.some((project) =>
            projectHasRunningDevbot(stateDirFor(project), isAlive),
        )
    ) {
        console.warn("WARN: a devbot harness is running — skipping cleanup");
        return { deleted: [], kept: 0 };
    }

    // Cleanup must not delete a session a tick is using right now — and the two modules share the
    // session store, so it takes both locks.
    const lock = acquireMutex(
        join(stateRoot(env), "devbot", "jirabot", "tick.lock"),
    );
    if (!lock) {
        console.warn("WARN: a tick is running — skipping cleanup");
        return { deleted: [], kept: 0 };
    }
    try {
        const slackLock = acquireMutex(
            join(stateRoot(env), "devbot", "slackbot", "tick.lock"),
        );
        if (!slackLock) {
            console.warn("WARN: a slackbot tick is running — skipping cleanup");
            return { deleted: [], kept: 0 };
        }
        try {
            // A harness can start between the first check and the locks: liveness is re-read here,
            // where nothing this pass starts can race it.
            const projects = loadCleanupProjects(root, (message) =>
                console.warn(`WARN: ${message}`),
            ).projects;
            if (
                projects.some((project) =>
                    projectHasRunningDevbot(stateDirFor(project), isAlive),
                )
            ) {
                console.warn(
                    "WARN: a devbot harness is running — skipping cleanup",
                );
                return { deleted: [], kept: 0 };
            }
            return await cleanupLocked(env, root, deps, isAlive);
        } finally {
            slackLock.release();
        }
    } finally {
        lock.release();
    }
}

async function cleanupLocked(
    env: CliEnv,
    root: string,
    deps: CleanupDeps,
    isAlive: (pid: number) => boolean,
): Promise<CleanupReport> {
    // Every registered project with its configurations resolved: clean-up lists sessions from the
    // shared store and polls every site it can reach, so a project switched off or configuring only
    // SlackBot still has to be accounted for.
    const loaded = loadCleanupProjects(root, (message) =>
        console.warn(`WARN: ${message}`),
    );
    if (!loaded.complete) {
        console.warn(
            "WARN: a project could not be read — skipping cleanup this run",
        );
        return { deleted: [], kept: 0 };
    }
    const registered = loaded.projects;
    const jiraProjects: JirabotProject[] = registered
        .filter((project) => project.jirabotConfig?.jiraBaseUrl !== undefined)
        .map((project) => ({
            ...project,
            config: project.jirabotConfig as JirabotConfig,
        }));
    // Cleanup must cover every site it scans, so it polls all configured connections, not only the
    // ones whose poll switches are on.
    const groups = jiraClients(
        jiraProjects,
        env,
        "all",
        deps.jiraTransport ?? createJiraClient,
    );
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
    const parked = parkedSessionIds(
        join(stateRoot(env), "devbot", "slackbot", "parks"),
    );
    if (!parked.complete) {
        // A session whose only record is an unreadable park would look unreferenced.
        console.warn(
            "WARN: a park could not be read — skipping cleanup this run",
        );
        return { deleted: [], kept: 0 };
    }
    const referenced = referencedSessions(
        items,
        parked.sessions.map((session) => ({ session })),
    );

    // Only sessions this module created are candidates: the index is written when a session starts, so
    // a developer's own sessions in the same project directory are never touched.
    const owned = readSessionIndex(env);
    const projectBySession = new Map<
        string,
        { path: string; harness: Harness }
    >();
    const sessions: SessionSummary[] = [];
    for (const project of registered) {
        // A session is referenced through a ticket's state or a task's park. A project that configures
        // neither cannot have its references known, so its sessions are never candidates — deleting
        // them would be deleting on partial evidence. Profiles are resolved before this question.
        const referencesKnown =
            !project.unknownJiraReferences &&
            (project.jirabotConfig?.jiraBaseUrl !== undefined ||
                project.slackConfigured);
        if (!referencesKnown) {
            console.warn(
                `WARN: ${project.name} configures neither a Jira nor a Slack connection — its sessions are excluded from cleanup`,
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
        for (const session of await (deps.listSessions ?? listOpencodeSessions)(
            project.path,
            binary,
        )) {
            if (!owned.has(session.id) || projectBySession.has(session.id))
                continue;
            projectBySession.set(
                session.id,
                project as unknown as JirabotProject,
            );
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
            await (deps.deleteSession ?? deleteOpencodeSession)(
                id,
                project?.path ?? root,
                binaryFor(root, harness),
            );
            deletedHarnesses.add(harness);
            forgetSession(env, id);
        },
        vacuum: async () => {
            if (!deletedHarnesses.has("opencode")) return;
            await (deps.vacuum ?? vacuumOpencodeDatabase)(
                root,
                binaryFor(root, "opencode"),
            );
        },
    });
}
