import { describe, expect, test } from "bun:test";

import { startTickMetrics, type MetricsClock } from "./metrics.ts";

function fakeClock() {
    let uptime = 1000;
    let cpu = { user: 10_000, system: 5_000 };
    let rss = 30 * 1024 * 1024;
    const clock: MetricsClock = {
        uptime: () => uptime,
        cpu: () => cpu,
        rss: () => rss,
    };
    return {
        clock,
        setUptime(ms: number) {
            uptime = ms;
        },
        setCpu(userMs: number, sysMs: number) {
            cpu = { user: userMs * 1000, system: sysMs * 1000 };
        },
        setRss(bytes: number) {
            rss = bytes;
        },
    };
}

describe("startTickMetrics", () => {
    test("reports process uptime, CPU and RSS in the report's units", () => {
        const fake = fakeClock();
        const recorder = startTickMetrics(fake.clock);

        fake.setUptime(1250);
        fake.setCpu(40, 21);
        fake.setRss(29 * 1024 * 1024);

        expect(recorder.finish()).toEqual({
            duration_ms: 1250,
            cpu_user_ms: 40,
            cpu_sys_ms: 21,
            rss_mb: 29,
            jira_calls: 0,
            agent_runs: 0,
            agent_run_ms: [],
        });
    });

    test("counts Jira calls and records every agent run's duration", () => {
        const fake = fakeClock();
        const recorder = startTickMetrics(fake.clock);

        recorder.recordJiraCall();
        recorder.recordJiraCall();
        recorder.recordAgentRun(1200.4);
        recorder.recordAgentRun(800.6);

        const metrics = recorder.finish();
        expect(metrics.jira_calls).toBe(2);
        expect(metrics.agent_runs).toBe(2);
        expect(metrics.agent_run_ms).toEqual([1200, 801]);
    });

    test("a finished sample is not changed by later runs", () => {
        const fake = fakeClock();
        const recorder = startTickMetrics(fake.clock);
        recorder.recordAgentRun(10);
        const first = recorder.finish();

        recorder.recordAgentRun(20);

        expect(first.agent_run_ms).toEqual([10]);
    });

    test("defaults to the process clock and returns non-negative numbers", () => {
        const first = startTickMetrics();
        first.recordJiraCall();
        const metrics = first.finish();
        expect(metrics.duration_ms).toBeGreaterThanOrEqual(0);
        expect(metrics.cpu_user_ms).toBeGreaterThanOrEqual(0);
        expect(metrics.cpu_sys_ms).toBeGreaterThanOrEqual(0);
        expect(metrics.rss_mb).toBeGreaterThan(0);
        expect(metrics.jira_calls).toBe(1);
    });
});
