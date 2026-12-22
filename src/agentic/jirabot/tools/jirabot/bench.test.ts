import { describe, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import { activeProjects, parseArgs, parseReport, percentile } from "./bench.ts";

describe("parseReport", () => {
    test("reads the metrics from the report line after the tick's log lines", () => {
        const stdout = [
            "skipped: no project has a running devbot harness",
            JSON.stringify({
                skipped: "no running devbot",
                projects: [],
                actions: [],
                metrics: {
                    duration_ms: 11,
                    cpu_user_ms: 25,
                    cpu_sys_ms: 32,
                    rss_mb: 28,
                    jira_calls: 0,
                    agent_runs: 0,
                },
            }),
        ].join("\n");
        expect(parseReport(stdout).duration_ms).toBe(11);
    });

    test("refuses output with no report or no metrics", () => {
        expect(() => parseReport("only logs")).toThrow("no report");
        expect(() => parseReport('{"skipped":"locked"}')).toThrow("no metrics");
    });

    test("reads a pretty-printed report that spans several lines", () => {
        const stdout = [
            "skipped: no project has a running devbot harness",
            JSON.stringify(
                {
                    skipped: "no running devbot",
                    projects: [],
                    actions: [{ kind: "start", performed: true }],
                    metrics: {
                        duration_ms: 11,
                        cpu_user_ms: 25,
                        cpu_sys_ms: 32,
                        rss_mb: 28,
                        jira_calls: 0,
                        agent_runs: 0,
                    },
                },
                null,
                2,
            ),
        ].join("\n");
        expect(parseReport(stdout).duration_ms).toBe(11);
    });
});

describe("parseArgs", () => {
    test("defaults to 20 runs without --allow-configured", () => {
        expect(parseArgs([])).toEqual({ runs: 20, allowConfigured: false });
    });

    test("reads the run count and --allow-configured in either order", () => {
        expect(parseArgs(["5", "--allow-configured"])).toEqual({
            runs: 5,
            allowConfigured: true,
        });
        expect(parseArgs(["--allow-configured", "5"])).toEqual({
            runs: 5,
            allowConfigured: true,
        });
    });

    test("refuses a bad run count or an unknown option", () => {
        for (const argv of [["0"], ["-1"], ["1.5"], ["x"], ["1", "2"]]) {
            expect(() => parseArgs(argv)).toThrow("usage");
        }
        expect(() => parseArgs(["--force"])).toThrow("unknown option");
    });
});

describe("percentile", () => {
    test("returns the nearest-rank percentile", () => {
        const values = [10, 20, 30, 40, 50, 60, 70, 80, 90, 100];
        expect(percentile(values, 50)).toBe(50);
        expect(percentile(values, 95)).toBe(100);
        expect(percentile([], 50)).toBe(0);
    });
});

describe("activeProjects", () => {
    test("throws rather than guessing when the configuration cannot be read", () => {
        const root = mkdtempSync(join(tmpdir(), "jirabot-bench-"));
        try {
            expect(() => activeProjects(root)).toThrow();
            writeFileSync(
                join(root, ".devbot.global.jsonc"),
                "{ not json",
                "utf8",
            );
            expect(() => activeProjects(root)).toThrow();
            writeFileSync(
                join(root, ".devbot.global.jsonc"),
                JSON.stringify({ projects: [] }),
                "utf8",
            );
            expect(activeProjects(root)).toBe(0);
        } finally {
            rmSync(root, { recursive: true, force: true });
        }
    });

    test("throws when a project configuration cannot be read", () => {
        const root = mkdtempSync(join(tmpdir(), "jirabot-bench-"));
        try {
            const project = join(root, "proj");
            mkdirSync(project, { recursive: true });
            writeFileSync(
                join(root, ".devbot.global.jsonc"),
                JSON.stringify({ projects: [project] }),
                "utf8",
            );
            writeFileSync(
                join(project, ".devbot.project.jsonc"),
                JSON.stringify({ jirabot: { poll_jira: true } }),
                "utf8",
            );
            expect(() => activeProjects(root)).toThrow("jira_assignees");
        } finally {
            rmSync(root, { recursive: true, force: true });
        }
    });
});
