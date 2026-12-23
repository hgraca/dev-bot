/**
 * CronBot configuration: the `cronbot` block of a project config, and the global profiles it may
 * name.
 *
 * Pure — file reading is injected — so the whole thing is testable without touching disk. The block
 * is the only thing this module reads: a project that configures a `jirabot` block and no
 * `cronbot` one simply does not run tasks here.
 */

import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";

import {
    collectProjects,
    parseJsonc,
    type SelectedProject,
} from "../../../../_shared/autobot/config.ts";
import { parseSchedule } from "./cron.ts";

export interface CronbotPrompt {
    schedule: string;
    prompt: string;
    /** Stable name of the prompt, and so of its Slack thread. Defaults to a hash of the text. */
    name?: string;
}

export interface CronbotConfig {
    /** Watch the Slack direct message for replies, so an unattended run can be answered. */
    pollSlack: boolean;
    prompts: CronbotPrompt[];
    /** The one person an unattended run may talk to. Values may be environment references. */
    slackUserEmail?: string;
    slackBotToken?: string;
}

export type CronbotProject = SelectedProject<CronbotConfig>;

/**
 * The stable name of a scheduled prompt: its configured `name`, or a short hash of the text.
 *
 * The Slack thread is keyed by it, so a named prompt keeps its thread across edits while an unnamed
 * one opens a new thread when its text changes.
 */
export function promptId(prompt: CronbotPrompt): string {
    if (prompt.name !== undefined) return prompt.name;
    return createHash("sha256")
        .update(prompt.prompt)
        .digest("hex")
        .slice(0, 12);
}

const DEFAULT_CRONBOT: CronbotConfig = { pollSlack: false, prompts: [] };

/** A block with every switch off. A project carrying only these defaults is inert. */
export function defaultCronbotConfig(): CronbotConfig {
    return { ...DEFAULT_CRONBOT, prompts: [] };
}

function readFlag(value: unknown, key: string, where: string): boolean {
    if (value === undefined) return false;
    if (typeof value !== "boolean") {
        throw new Error(`${where}: "cronbot.${key}" must be a boolean`);
    }
    return value;
}

/** A five-field cron expression, returned as written so the due check can re-read it. */
function validateSchedule(value: unknown, where: string): string {
    if (typeof value !== "string" || value.trim() === "") {
        throw new Error(`${where}: "schedule" must be a non-empty string`);
    }
    parseSchedule(value, where);
    return value;
}

function validatePrompt(value: unknown, where: string): string {
    if (typeof value !== "string" || value.trim() === "") {
        throw new Error(`${where}: "prompt" must be a non-empty string`);
    }
    return value;
}

/** A prompt's name becomes part of a thread key, so it is held to the same rule as the text. */
function validateName(value: unknown, where: string): string {
    if (typeof value !== "string" || value.trim() === "") {
        throw new Error(`${where}: "name" must be a non-empty string`);
    }
    return value;
}

function readPrompts(value: unknown, where: string): CronbotPrompt[] {
    if (value === undefined) return [];
    if (!Array.isArray(value)) {
        throw new Error(`${where}: "cronbot.prompts" must be an array`);
    }
    const prompts: CronbotPrompt[] = value.map((item, index) => {
        const at = `${where}: cronbot.prompts[${index}]`;
        if (item === null || typeof item !== "object" || Array.isArray(item)) {
            throw new Error(
                `${at} must be an object with "schedule" and "prompt"`,
            );
        }
        const entry = item as Record<string, unknown>;
        return {
            schedule: validateSchedule(entry.schedule, at),
            prompt: validatePrompt(entry.prompt, at),
            ...(entry.name === undefined
                ? {}
                : { name: validateName(entry.name, at) }),
        };
    });
    // One id per task, whatever produced it: two entries sharing one would share a Slack thread and
    // a park, and the later run would overwrite the question the earlier one is waiting on.
    const seen = new Set<string>();
    for (const prompt of prompts) {
        const id = promptId(prompt);
        if (seen.has(id)) {
            throw new Error(
                `${where}: "cronbot.prompts" gives two entries the id "${id}" — name the second one`,
            );
        }
        seen.add(id);
    }
    return prompts;
}

function optionalString(
    value: unknown,
    key: string,
    where: string,
): string | undefined {
    if (value === undefined || value === null) return undefined;
    if (typeof value !== "string" || value.trim() === "") {
        throw new Error(
            `${where}: "cronbot.${key}" must be a non-empty string`,
        );
    }
    return value;
}

/**
 * Read the `cronbot` block out of one project config.
 *
 * Returns `null` only when the block is absent — an absent block is the opt-out, not an error.
 */
export function parseCronbotConfig(
    config: unknown,
    source: string,
    profiles: CronbotProfiles = {},
): CronbotConfig | null {
    if (
        config === null ||
        typeof config !== "object" ||
        Array.isArray(config)
    ) {
        throw new Error(`${source}: project config must be a JSON object`);
    }
    let raw = (config as Record<string, unknown>).cronbot;
    if (raw === undefined || raw === null) return null;
    if (typeof raw === "string") {
        const name = raw.trim();
        if (name === "")
            throw new Error(`${source}: "cronbot" names an empty profile`);
        if (!Object.hasOwn(profiles, name)) {
            throw new Error(
                `${source}: "cronbot" names unknown profile "${name}"`,
            );
        }
        raw = profiles[name];
    }
    if (raw === null || typeof raw !== "object" || Array.isArray(raw)) {
        throw new Error(`${source}: "cronbot" must be an object or a name`);
    }
    const block = raw as Record<string, unknown>;
    const parsed: CronbotConfig = {
        pollSlack: readFlag(block.poll_slack, "poll_slack", source),
        prompts: readPrompts(block.prompts, source),
    };
    const email = optionalString(
        block.slack_user_email,
        "slack_user_email",
        source,
    );
    const token = optionalString(
        block.slack_bot_token,
        "slack_bot_token",
        source,
    );
    // Both or neither: a half-configured pair is a typo, not a preference.
    if ((email === undefined) !== (token === undefined)) {
        throw new Error(
            `${source}: "cronbot" sets one of slack_user_email and slack_bot_token — both or none`,
        );
    }
    if (email !== undefined) {
        parsed.slackUserEmail = email;
        parsed.slackBotToken = token;
    }
    if (parsed.pollSlack && parsed.slackBotToken === undefined) {
        throw new Error(
            `${source}: polling slack needs slack_user_email and slack_bot_token in this project`,
        );
    }
    return parsed;
}

/** Named profiles declared once in the global config and referenced by name from a project. */
export type CronbotProfiles = Record<string, unknown>;

/** The `cronbot` profiles map from the global config; an absent map means there are none. */
export function parseCronbotProfiles(
    globalConfig: unknown,
    source = "global config",
): CronbotProfiles {
    if (
        globalConfig === null ||
        typeof globalConfig !== "object" ||
        Array.isArray(globalConfig)
    ) {
        return {};
    }
    const raw = (globalConfig as Record<string, unknown>).cronbot;
    if (raw === undefined || raw === null) return {};
    if (typeof raw !== "object" || Array.isArray(raw)) {
        throw new Error(`${source}: "cronbot" must be a map of profiles`);
    }
    return raw as CronbotProfiles;
}

export interface SlackConnection {
    /** The one person the bot talks to, by email: the id is resolved from it at run time. */
    email: string;
    token: string;
}

export interface SlackGroup {
    connection: SlackConnection;
    /** The projects that use this connection. */
    projects: CronbotProject[];
}

/**
 * The Slack connections the projects configure, one group per distinct bot and user.
 *
 * The direct message is a property of the bot and the person, not of a project, so projects that
 * share both are polled once.
 */
export function slackConnections(
    projects: CronbotProject[],
    resolve: (value: string) => string = (value) => value,
    mode: "polling" | "all" = "polling",
): SlackGroup[] {
    const groups = new Map<string, SlackGroup>();
    for (const project of projects) {
        if (mode === "polling" && !project.config.pollSlack) continue;
        const { slackUserEmail, slackBotToken } = project.config;
        if (!slackUserEmail || !slackBotToken) continue;
        const connection = {
            email: resolve(slackUserEmail),
            token: resolve(slackBotToken),
        };
        const key = `${connection.email}\u0000${connection.token}`;
        const existing = groups.get(key);
        if (existing) {
            existing.projects.push(project);
            continue;
        }
        groups.set(key, { connection, projects: [project] });
    }
    return [...groups.values()];
}

/** True when the block does any work. An all-defaults block is inert. */
export function isCronbotActive(config: CronbotConfig): boolean {
    return (
        config.pollSlack ||
        config.prompts.length > 0 ||
        config.slackBotToken !== undefined
    );
}

/**
 * The projects whose `cronbot` block is active, read from the install's global config.
 *
 * Every module needs the same walk, so the shared core owns the loop and this only supplies the
 * parser and the activity test.
 */
export function loadProjects(
    root: string,
    onError?: (message: string) => void,
): CronbotProject[] {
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
        parseCronbotConfig,
        isCronbotActive,
        parseCronbotProfiles(globalConfig),
        "global config",
        onError,
    );
}
