/**
 * Configuration every AutoBot module reads: the managed-project list from the global devbot config,
 * each project's runtime directory and harness, and the JSONC stripper those files need.
 *
 * Pure — file reading is injected — so the whole thing is unit-testable without touching disk. A
 * module owns its own block; this file knows nothing about what a block contains.
 */

import { join } from "node:path";

import { harnessFor, type Harness } from "./harness.ts";

export interface ManagedProject {
    name: string;
    path: string;
    /** Per-project runtime directory holding `state/`, defaulting to `.agents`. */
    devbotDir: string;
}

/** A managed project whose own config selected this module. */
export interface SelectedProject<T> extends ManagedProject {
    config: T;
    harness: Harness;
}

function skipTrivia(text: string, from: number): number {
    let i = from;
    while (i < text.length) {
        const ch = text[i];
        if (ch === " " || ch === "\t" || ch === "\n" || ch === "\r") {
            i += 1;
            continue;
        }
        if (ch === "/" && text[i + 1] === "/") {
            const nl = text.indexOf("\n", i);
            i = nl === -1 ? text.length : nl;
            continue;
        }
        if (ch === "/" && text[i + 1] === "*") {
            const end = text.indexOf("*/", i + 2);
            i = end === -1 ? text.length : end + 2;
            continue;
        }
        break;
    }
    return i;
}

/**
 * Strip `//` and block comments plus trailing commas. String-aware: comment markers and commas
 * inside string literals are copied verbatim.
 */
export function stripJsonc(text: string): string {
    let out = "";
    let i = 0;
    while (i < text.length) {
        const ch = text[i];

        if (ch === '"') {
            let j = i + 1;
            while (j < text.length) {
                if (text[j] === "\\") {
                    j += 2;
                    continue;
                }
                if (text[j] === '"') {
                    j += 1;
                    break;
                }
                j += 1;
            }
            out += text.slice(i, j);
            i = j;
            continue;
        }

        if (ch === "/" && text[i + 1] === "/") {
            const nl = text.indexOf("\n", i);
            i = nl === -1 ? text.length : nl;
            continue;
        }

        if (ch === "/" && text[i + 1] === "*") {
            const end = text.indexOf("*/", i + 2);
            i = end === -1 ? text.length : end + 2;
            continue;
        }

        if (ch === ",") {
            const next = skipTrivia(text, i + 1);
            if (text[next] === "}" || text[next] === "]") {
                i += 1;
                continue;
            }
        }

        out += ch;
        i += 1;
    }
    return out;
}

export function parseJsonc(text: string): unknown {
    return JSON.parse(stripJsonc(text));
}

const DEFAULT_DEVBOT_DIR = ".agents";
const DEVBOT_DIR_SEGMENT = /^[A-Za-z0-9._-]+$/;

/** A relative path whose every component is safe: no absolute root, no `.` or `..`. */
function isSafeRelativePath(value: string): boolean {
    if (value.startsWith("/")) return false;
    return value
        .split("/")
        .every(
            (segment) =>
                segment !== "" &&
                segment !== "." &&
                segment !== ".." &&
                DEVBOT_DIR_SEGMENT.test(segment),
        );
}

function readDevbotDir(config: unknown, fallback: string): string {
    if (
        config !== null &&
        typeof config === "object" &&
        !Array.isArray(config)
    ) {
        const raw = (config as Record<string, unknown>).devbot_dir;
        if (typeof raw === "string" && raw.trim() !== "") {
            const value = raw.trim();
            if (!isSafeRelativePath(value)) {
                throw new Error(
                    `"devbot_dir" must be a relative path without "..", got "${value}"`,
                );
            }
            return value;
        }
    }
    return fallback;
}

/** Read the managed-project list from the global devbot config. */
export function parseManagedProjects(
    globalConfig: unknown,
    source = "global config",
): ManagedProject[] {
    if (
        globalConfig === null ||
        typeof globalConfig !== "object" ||
        Array.isArray(globalConfig)
    ) {
        throw new Error(`${source}: must be a JSON object`);
    }
    const raw = (globalConfig as Record<string, unknown>).projects;
    if (raw === undefined || raw === null) return [];
    if (!Array.isArray(raw)) {
        throw new Error(`${source}: "projects" must be an array of paths`);
    }
    const defaultDevbotDir = readDevbotDir(globalConfig, DEFAULT_DEVBOT_DIR);
    return raw.map((item, index) => {
        if (typeof item !== "string" || item.trim() === "") {
            throw new Error(
                `${source}: projects[${index}] must be a non-empty path string`,
            );
        }
        const path = item.trim().replace(/\/+$/, "");
        return {
            name: path.split("/").pop() ?? path,
            path,
            devbotDir: defaultDevbotDir,
        };
    });
}

/** A registered project with the host it runs, before any module's block is read. */
export interface RegisteredProject extends ManagedProject {
    harness: Harness;
    /** The project's own config, untouched: a caller that needs another module's block reads it here. */
    raw: unknown;
}

/**
 * Every managed project in the global config, whatever modules its own config selects.
 *
 * Housekeeping needs this: a session is in the shared store whichever module started it, so the
 * clean-up pass has to see the projects of both.
 */
export function collectRegisteredProjects(
    globalConfig: unknown,
    readProjectConfig: (projectPath: string) => unknown | null,
    source = "global config",
    onError?: (message: string) => void,
): RegisteredProject[] {
    const projects: RegisteredProject[] = [];
    for (const project of parseManagedProjects(globalConfig, source)) {
        try {
            const raw = readProjectConfig(project.path);
            // A project without its own config is kept with `raw: null`: it configures no module,
            // but it is still a checkout a harness may be running in.
            projects.push({
                ...project,
                devbotDir:
                    raw === null
                        ? project.devbotDir
                        : readDevbotDir(raw, project.devbotDir),
                harness: harnessFor(raw, globalConfig),
                raw,
            });
        } catch (error) {
            onError?.(`${project.path}: ${(error as Error).message}`);
        }
    }
    return projects;
}

/**
 * Walk the managed projects and keep those whose block is present and active.
 *
 * `parse` returns the module's own config or `null` when the block is absent, and `isActive` decides
 * whether a parsed config does any work. One unreadable project must not stop the others.
 */
export function collectProjects<T>(
    globalConfig: unknown,
    readProjectConfig: (projectPath: string) => unknown | null,
    parse: (
        config: unknown,
        source: string,
        profiles: Record<string, unknown>,
    ) => T | null,
    isActive: (config: T) => boolean,
    profiles: Record<string, unknown>,
    source = "global config",
    onError?: (message: string) => void,
): SelectedProject<T>[] {
    const projects: SelectedProject<T>[] = [];
    for (const project of parseManagedProjects(globalConfig, source)) {
        try {
            const raw = readProjectConfig(project.path);
            if (raw === null) continue;
            const config = parse(
                raw,
                `${project.path}/.devbot.project.jsonc`,
                profiles,
            );
            if (config === null || !isActive(config)) continue;
            projects.push({
                ...project,
                devbotDir: readDevbotDir(raw, project.devbotDir),
                config,
                harness: harnessFor(raw, globalConfig),
            });
        } catch (error) {
            onError?.(`${project.path}: ${(error as Error).message}`);
        }
    }

    // The name is persisted in a ticket's state and resolved back to a path. Two checkouts sharing a
    // basename would route a continuation to whichever registered first.
    const seen = new Set<string>();
    for (const project of projects) {
        if (seen.has(project.name)) {
            throw new Error(
                `duplicate project name "${project.name}": rename one checkout or remove it from projects`,
            );
        }
        seen.add(project.name);
    }
    return projects;
}
