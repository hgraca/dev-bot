/**
 * JiraBot configuration: the `jirabot` block of a project config, and the global profiles it may
 * name.
 *
 * Pure — file reading is injected — so the whole thing is testable without touching disk. A project
 * that configures a `slackbot` block and no `jirabot` one simply does not poll tickets here.
 */

import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";

import {
    collectProjects,
    collectRegisteredProjects,
    parseJsonc,
    type RegisteredProject,
    type SelectedProject,
} from "../../../../_shared/autobot/config.ts";

export interface JirabotConfig {
    pollJira: boolean;
    pollGithub: boolean;
    /** Jira connection for the projects JiraBot works. Values may be environment references. */
    jiraBaseUrl?: string;
    jiraEmail?: string;
    jiraApiToken?: string;
    /**
     * Only pick up tickets assigned to one of these people.
     *
     * Required whenever the block is present: an empty array means pick up nothing, so a project
     * must say which it wants rather than inherit a default by omission.
     */
    jiraAssignees: string[];
    /**
     * The most agent runs (start, continue, review) one tick may launch. Defaults to 1 so a
     * backlog of labelled tickets cannot start a burst of sessions in a single tick. The tick uses
     * the smallest value across the live projects.
     */
    maxAgentRunsPerTick?: number;
}

export type JirabotProject = SelectedProject<JirabotConfig>;

/** A block with every switch off. A project carrying only these defaults is inert. */
export function defaultJirabotConfig(): JirabotConfig {
    return {
        pollJira: false,
        pollGithub: false,
        jiraAssignees: [],
    };
}

function readFlag(value: unknown, key: string, where: string): boolean {
    if (value === undefined) return false;
    if (typeof value !== "boolean") {
        throw new Error(`${where}: "jirabot.${key}" must be a boolean`);
    }
    return value;
}

function optionalString(
    value: unknown,
    key: string,
    where: string,
): string | undefined {
    if (value === undefined || value === null) return undefined;
    if (typeof value !== "string" || value.trim() === "") {
        throw new Error(
            `${where}: "jirabot.${key}" must be a non-empty string`,
        );
    }
    return value;
}

/** Optional positive integer; unset means the tick's default cap. */
function readMaxAgentRuns(value: unknown, where: string): number | undefined {
    if (value === undefined || value === null) return undefined;
    if (typeof value !== "number" || !Number.isInteger(value) || value < 1) {
        throw new Error(
            `${where}: "jirabot.max_agent_runs_per_tick" must be a positive integer`,
        );
    }
    return value;
}

/** Required, and each entry a non-empty string: an empty list is a deliberate pause. */
function readAssignees(value: unknown, where: string): string[] {
    if (value === undefined || value === null) {
        throw new Error(
            `${where}: "jirabot.jira_assignees" is required — [] picks up nothing`,
        );
    }
    if (!Array.isArray(value)) {
        throw new Error(`${where}: "jirabot.jira_assignees" must be an array`);
    }
    return value.map((entry, index) => {
        if (typeof entry !== "string" || entry.trim() === "") {
            throw new Error(
                `${where}: jirabot.jira_assignees[${index}] must be a non-empty string`,
            );
        }
        return entry;
    });
}

/** The connection fields, all three or none: a half-configured site is a typo. */
function readConnection(
    block: Record<string, unknown>,
    where: string,
): { baseUrl?: string; email?: string; token?: string } {
    const baseUrl = optionalString(block.jira_base_url, "jira_base_url", where);
    const email = optionalString(block.jira_email, "jira_email", where);
    const token = optionalString(block.jira_api_token, "jira_api_token", where);
    const set = [baseUrl, email, token].filter(
        (value) => value !== undefined,
    ).length;
    if (set !== 0 && set !== 3) {
        throw new Error(
            `${where}: "jirabot" sets ${set} of jira_base_url, jira_email and jira_api_token — all three or none`,
        );
    }
    return { baseUrl, email, token };
}

/**
 * Read the `jirabot` block out of one project config.
 *
 * Returns `null` only when the block is absent — an absent block is the opt-out, not an error.
 */
export function parseJirabotConfig(
    config: unknown,
    source: string,
    profiles: JirabotProfiles = {},
): JirabotConfig | null {
    if (
        config === null ||
        typeof config !== "object" ||
        Array.isArray(config)
    ) {
        throw new Error(`${source}: project config must be a JSON object`);
    }
    let raw = (config as Record<string, unknown>).jirabot;
    if (raw === undefined || raw === null) return null;
    // A string names a profile; an object is the configuration itself.
    if (typeof raw === "string") {
        const name = raw.trim();
        if (name === "")
            throw new Error(`${source}: "jirabot" names an empty profile`);
        // Own properties only: `in` would accept `__proto__`.
        if (!Object.hasOwn(profiles, name)) {
            throw new Error(
                `${source}: "jirabot" names unknown profile "${name}"`,
            );
        }
        raw = profiles[name];
    }
    if (raw === null || typeof raw !== "object" || Array.isArray(raw)) {
        throw new Error(`${source}: "jirabot" must be an object or a name`);
    }
    const block = raw as Record<string, unknown>;
    const connection = readConnection(block, source);
    const parsed: JirabotConfig = {
        pollJira: readFlag(block.poll_jira, "poll_jira", source),
        pollGithub: readFlag(block.poll_github, "poll_github", source),
        jiraAssignees: readAssignees(block.jira_assignees, source),
    };
    const maxAgentRuns = readMaxAgentRuns(
        block.max_agent_runs_per_tick,
        source,
    );
    if (maxAgentRuns !== undefined) {
        parsed.maxAgentRunsPerTick = maxAgentRuns;
    }
    // Only carry the connection when it is configured: an absent one must not appear as a property.
    if (connection.baseUrl !== undefined) {
        parsed.jiraBaseUrl = connection.baseUrl;
        parsed.jiraEmail = connection.email;
        parsed.jiraApiToken = connection.token;
    }
    if (
        (parsed.pollJira || parsed.pollGithub) &&
        parsed.jiraBaseUrl === undefined
    ) {
        throw new Error(
            `${source}: polling needs jira_base_url, jira_email and jira_api_token in this project`,
        );
    }
    return parsed;
}

/** Named profiles declared once in the global config and referenced by name from a project. */
export type JirabotProfiles = Record<string, unknown>;

/** The `jirabot` profiles map from the global config; an absent map means there are none. */
export function parseJirabotProfiles(
    globalConfig: unknown,
    source = "global config",
): JirabotProfiles {
    if (
        globalConfig === null ||
        typeof globalConfig !== "object" ||
        Array.isArray(globalConfig)
    ) {
        return {};
    }
    const raw = (globalConfig as Record<string, unknown>).jirabot;
    if (raw === undefined || raw === null) return {};
    if (typeof raw !== "object" || Array.isArray(raw)) {
        throw new Error(`${source}: "jirabot" must be a map of profiles`);
    }
    return raw as JirabotProfiles;
}

export interface JiraConnection {
    baseUrl: string;
    email: string;
    token: string;
}

export interface JiraGroup {
    connection: JiraConnection;
    /** The projects that use this connection. */
    projects: JirabotProject[];
}

/**
 * The Jira connections the projects configure, one group per distinct connection.
 *
 * Instances are independent and may legitimately point at different Jira sites, so projects are
 * grouped rather than forced to agree.
 */
export function jiraConnections(
    projects: JirabotProject[],
    resolve: (value: string) => string = (value) => value,
    /** `polling` is the tick's view; `all` is cleanup's, which must cover every site it scans. */
    mode: "polling" | "all" = "polling",
): JiraGroup[] {
    const groups = new Map<string, JiraGroup>();
    for (const project of projects) {
        // A project that only runs prompts has no business being polled by the tick.
        if (
            mode === "polling" &&
            !project.config.pollJira &&
            !project.config.pollGithub
        )
            continue;
        const { jiraBaseUrl, jiraEmail, jiraApiToken } = project.config;
        if (!jiraBaseUrl || !jiraEmail || !jiraApiToken) continue;
        const connection = {
            baseUrl: resolve(jiraBaseUrl).replace(/\/+$/, ""),
            email: resolve(jiraEmail),
            token: resolve(jiraApiToken),
        };
        const key = `${connection.baseUrl}\u0000${connection.email}\u0000${connection.token}`;
        const existing = groups.get(key);
        if (existing) {
            existing.projects.push(project);
            continue;
        }
        groups.set(key, { connection, projects: [project] });
    }
    return [...groups.values()];
}

/** The assignee filter a connection's projects agree on: the union of their lists. */
export function effectiveAssignees(projects: JirabotProject[]): string[] {
    return [
        ...new Set(projects.flatMap((project) => project.config.jiraAssignees)),
    ];
}

/** True when the block does any work. An all-defaults block is inert. */
export function isJirabotActive(config: JirabotConfig): boolean {
    return config.pollJira || config.pollGithub;
}

/**
 * The projects whose `jirabot` block is active, read from the install's global config.
 *
 * Every module needs the same walk, so the shared core owns the loop and this only supplies the
 * parser and the activity test.
 */
export function loadProjects(
    root: string,
    onError?: (message: string) => void,
): JirabotProject[] {
    const globalPath = join(root, ".devbot.global.jsonc");
    if (!existsSync(globalPath)) {
        throw new Error(`no global configuration at ${globalPath}`);
    }
    const globalConfig = parseJsonc(readFileSync(globalPath, "utf8"));
    return collectProjects(
        globalConfig,
        (projectPath) => {
            const file = join(projectPath, ".devbot.project.jsonc");
            return existsSync(file)
                ? parseJsonc(readFileSync(file, "utf8"))
                : null;
        },
        parseJirabotConfig,
        isJirabotActive,
        parseJirabotProfiles(globalConfig),
        "global config",
        onError,
    );
}

/** A registered project with the two facts the clean-up pass needs, profiles resolved. */
export interface CleanupProject extends RegisteredProject {
    /** The project's own JiraBot config, parsed — absent block is `null`, inactive is still parsed. */
    jirabotConfig: JirabotConfig | null;
    /** True when the project configures a Slack connection, inline or through a profile. */
    slackConfigured: boolean;
    /**
     * True when the project has a JiraBot block that could not be parsed.
     *
     * Its ticket states are then unknown, so its sessions are not deletion candidates whatever its
     * Slack configuration says.
     */
    unknownJiraReferences: boolean;
}

export interface CleanupProjects {
    projects: CleanupProject[];
    /**
     * False when a project could not be read at all.
     *
     * Registration itself is incomplete then — a project's harness lock and sessions are invisible —
     * so a clean-up pass must not delete anything on that evidence.
     */
    complete: boolean;
}

/**
 * Resolve whether a project declares a Slack connection, inline or through a global profile.
 *
 * Read loosely: the block is SlackBot's, and JiraBot only needs to know whether task sessions can
 * be referenced at all before it dares delete one.
 */
function slackConfigured(
    raw: unknown,
    profiles: Record<string, unknown>,
): boolean {
    if (raw === null || typeof raw !== "object") return false;
    let block = (raw as Record<string, unknown>).slackbot;
    if (typeof block === "string") block = profiles[block];
    if (block === null || typeof block !== "object" || Array.isArray(block)) {
        return false;
    }
    return (
        typeof (block as Record<string, unknown>).slack_bot_token === "string"
    );
}

/**
 * Every registered project, for the clean-up pass, with its configurations resolved.
 *
 * Clean-up lists sessions from the shared store and polls every site it can reach, so it works from
 * the registered set: a project switched off (`poll_jira: false`) or configuring only SlackBot still
 * owns sessions that must be accounted for.
 */
export function loadCleanupProjects(
    root: string,
    onError?: (message: string) => void,
): CleanupProjects {
    const globalPath = join(root, ".devbot.global.jsonc");
    if (!existsSync(globalPath)) {
        throw new Error(`no global configuration at ${globalPath}`);
    }
    const globalConfig = parseJsonc(readFileSync(globalPath, "utf8"));
    const jiraProfiles = parseJirabotProfiles(globalConfig);
    const slackProfilesRaw = (globalConfig as Record<string, unknown>).slackbot;
    const slackProfiles =
        slackProfilesRaw !== null &&
        typeof slackProfilesRaw === "object" &&
        !Array.isArray(slackProfilesRaw)
            ? (slackProfilesRaw as Record<string, unknown>)
            : {};
    let complete = true;
    const registered = collectRegisteredProjects(
        globalConfig,
        (projectPath) => {
            const file = join(projectPath, ".devbot.project.jsonc");
            return existsSync(file)
                ? parseJsonc(readFileSync(file, "utf8"))
                : null;
        },
        "global config",
        (message) => {
            complete = false;
            onError?.(message);
        },
    );
    const projects = registered.map((project) => {
        let config: JirabotConfig | null = null;
        let unknownJiraReferences = false;
        if (project.raw === null) {
            return {
                ...project,
                jirabotConfig: null,
                slackConfigured: false,
                unknownJiraReferences: false,
            };
        }
        try {
            config = parseJirabotConfig(
                project.raw,
                `${project.path}/.devbot.project.jsonc`,
                jiraProfiles,
            );
        } catch (error) {
            // A malformed JiraBot block leaves its ticket states unknown: the project is reported,
            // left out of the Jira poll, and its sessions are never candidates.
            unknownJiraReferences = true;
            onError?.(`${project.path}: ${(error as Error).message}`);
        }
        return {
            ...project,
            jirabotConfig: config,
            slackConfigured: slackConfigured(project.raw, slackProfiles),
            unknownJiraReferences,
        };
    });
    return { projects, complete };
}
