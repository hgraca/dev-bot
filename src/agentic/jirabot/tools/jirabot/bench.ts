#!/usr/bin/env bun
/**
 * Idle-tick benchmark: run the real `devbot tool jirabot tick` N times and summarise its load.
 *
 * Each run is the cron entrypoint, so the wall time includes the bash dispatch and Bun startup, and
 * the tick's own report supplies CPU, RSS and Jira-call counts. With no project configured for
 * jirabot the tick takes its skip path — the steady-state cost of the cron line every minute. It
 * refuses to run when a project does configure jirabot: those ticks would be real ones.
 *
 *   bun run src/agentic/jirabot/tools/jirabot/bench.ts [runs] [--allow-configured]
 */

import { join } from "node:path";

import { loadProjects } from "./config.ts";

const ROOT = join(import.meta.dir, "..", "..", "..", "..", "..");
const DEV_BOT = join(ROOT, "bin", "devbot");

export interface BenchSample {
    wall_ms: number;
    duration_ms: number;
    cpu_user_ms: number;
    cpu_sys_ms: number;
    rss_mb: number;
    jira_calls: number;
    agent_runs: number;
}

interface ReportMetrics {
    duration_ms: number;
    cpu_user_ms: number;
    cpu_sys_ms: number;
    rss_mb: number;
    jira_calls: number;
    agent_runs: number;
}

/**
 * The report is the last JSON object stdout holds that parses to one with metrics; earlier lines
 * are the tick's log. A pretty-printed report nests action objects that also start with `{`, so
 * each candidate is tried until a complete report is found.
 */
export function parseReport(stdout: string): ReportMetrics {
    const lines = stdout.split("\n");
    let sawObject = false;
    for (let index = lines.length - 1; index >= 0; index -= 1) {
        if (!(lines[index] ?? "").trim().startsWith("{")) continue;
        let parsed: unknown;
        try {
            parsed = JSON.parse(lines.slice(index).join("\n"));
        } catch {
            continue;
        }
        if (parsed === null || typeof parsed !== "object") continue;
        sawObject = true;
        const metrics = (parsed as { metrics?: ReportMetrics }).metrics;
        if (metrics) return metrics;
    }
    if (sawObject) throw new Error("tick report carries no metrics");
    throw new Error("tick printed no report");
}

export interface BenchArgs {
    runs: number;
    allowConfigured: boolean;
}

/** `bench.ts [runs] [--allow-configured]`; anything else is a usage error. */
export function parseArgs(argv: string[]): BenchArgs {
    const allowConfigured = argv.includes("--allow-configured");
    const unexpected = argv.find(
        (arg) => arg.startsWith("--") && arg !== "--allow-configured",
    );
    if (unexpected !== undefined) {
        throw new Error(`unknown option ${unexpected}`);
    }
    const positional = argv.filter((arg) => !arg.startsWith("--"));
    const runs = Number(positional[0] ?? 20);
    if (positional.length > 1 || !Number.isInteger(runs) || runs < 1) {
        throw new Error("usage: bench.ts [runs] [--allow-configured]");
    }
    return { runs, allowConfigured };
}

/**
 * Active jirabot projects in the install — their ticks would poll and could start runs. Throws when
 * the configuration cannot be inspected (a global or project config cannot be read, or a block is
 * invalid), so the caller refuses instead of guessing.
 */
export function activeProjects(root: string = ROOT): number {
    const problems: string[] = [];
    const projects = loadProjects(root, (message) => problems.push(message));
    if (problems.length > 0) throw new Error(problems.join("; "));
    return projects.length;
}

/** Nearest-rank percentile over a sample; `p` is 0-100. */
export function percentile(values: number[], p: number): number {
    if (values.length === 0) return 0;
    const sorted = [...values].sort((a, b) => a - b);
    const rank = Math.ceil((p / 100) * sorted.length);
    return sorted[Math.min(sorted.length - 1, Math.max(0, rank - 1))]!;
}

async function runOnce(): Promise<BenchSample> {
    const startedAt = performance.now();
    const proc = Bun.spawn([DEV_BOT, "tool", "jirabot", "tick"], {
        cwd: ROOT,
        stdout: "pipe",
        stderr: "pipe",
        env: process.env,
    });
    const [stdout, stderr, code] = await Promise.all([
        new Response(proc.stdout).text(),
        new Response(proc.stderr).text(),
        proc.exited,
    ]);
    const wall_ms = Math.round(performance.now() - startedAt);
    if (code !== 0) {
        throw new Error(
            `tick exited ${code}: ${stderr.trim() || stdout.trim()}`,
        );
    }
    const metrics = parseReport(stdout);
    return { wall_ms, ...metrics };
}

function main(): void {
    let args: BenchArgs;
    try {
        args = parseArgs(process.argv.slice(2));
    } catch (error) {
        console.error((error as Error).message);
        process.exit(2);
    }
    if (!args.allowConfigured) {
        let active: number;
        try {
            active = activeProjects();
        } catch (error) {
            console.error(
                `ERROR: cannot verify jirabot is unconfigured (${(error as Error).message}) — pass --allow-configured to run anyway.`,
            );
            process.exit(2);
        }
        if (active > 0) {
            console.error(
                "ERROR: a project configures jirabot — this benchmark runs real ticks that can start agent sessions. Pass --allow-configured to measure the working path.",
            );
            process.exit(2);
        }
    }
    const runs = args.runs;
    const samples: BenchSample[] = [];

    async function loop(): Promise<void> {
        for (let i = 0; i < runs; i += 1) {
            samples.push(await runOnce());
        }
    }

    loop().then(
        () => {
            const columns = (
                [
                    "wall_ms",
                    "duration_ms",
                    "cpu_user_ms",
                    "cpu_sys_ms",
                    "rss_mb",
                ] as const
            ).map((key) => {
                const values = samples.map((sample) => sample[key]);
                return {
                    metric: key,
                    p50: percentile(values, 50),
                    p95: percentile(values, 95),
                    max: Math.max(...values),
                };
            });
            console.log(`jirabot tick benchmark — ${runs} runs`);
            console.log("metric        p50    p95    max");
            for (const row of columns) {
                console.log(
                    `${row.metric.padEnd(13)} ${String(row.p50).padStart(4)}   ${String(row.p95).padStart(4)}   ${String(row.max).padStart(4)}`,
                );
            }
            console.log(
                `jira_calls: ${samples.reduce((sum, s) => sum + s.jira_calls, 0)}  agent_runs: ${samples.reduce((sum, s) => sum + s.agent_runs, 0)}`,
            );
        },
        (error: Error) => {
            console.error(`FATAL: ${error.message}`);
            process.exit(1);
        },
    );
}

if (import.meta.main) {
    main();
}
