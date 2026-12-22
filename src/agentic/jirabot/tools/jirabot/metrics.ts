/**
 * One tick's performance sample, printed with the report.
 *
 * A tick is its own process, so the sample is the process itself: wall time since start, CPU
 * consumed, resident set size, the Jira requests it made and the agent runs it started. CPU and
 * RSS are this process's own; an agent child's are not counted here.
 */

export interface TickMetrics {
    /** Milliseconds since the tick process started, to the report. */
    duration_ms: number;
    cpu_user_ms: number;
    cpu_sys_ms: number;
    rss_mb: number;
    jira_calls: number;
    agent_runs: number;
    /** Wall time of each agent run, in launch order. */
    agent_run_ms: number[];
}

export interface MetricsClock {
    /** Milliseconds since process start, as `process.uptime()` gives it (times 1000). */
    uptime(): number;
    /** Cumulative CPU in microseconds, as `process.cpuUsage()` returns it. */
    cpu(): { user: number; system: number };
    /** Resident set size in bytes, as `process.memoryUsage().rss` returns it. */
    rss(): number;
}

export interface TickMetricsRecorder {
    recordJiraCall(): void;
    recordAgentRun(ms: number): void;
    finish(): TickMetrics;
}

const processClock: MetricsClock = {
    uptime: () => process.uptime() * 1000,
    cpu: () => process.cpuUsage(),
    rss: () => process.memoryUsage().rss,
};

export function startTickMetrics(
    clock: MetricsClock = processClock,
): TickMetricsRecorder {
    let jiraCalls = 0;
    const agentRunMs: number[] = [];

    return {
        recordJiraCall() {
            jiraCalls += 1;
        },
        recordAgentRun(ms: number) {
            agentRunMs.push(Math.round(ms));
        },
        finish(): TickMetrics {
            const cpu = clock.cpu();
            return {
                duration_ms: Math.round(clock.uptime()),
                cpu_user_ms: Math.round(cpu.user / 1000),
                cpu_sys_ms: Math.round(cpu.system / 1000),
                rss_mb: Math.round(clock.rss() / 1024 / 1024),
                jira_calls: jiraCalls,
                agent_runs: agentRunMs.length,
                agent_run_ms: [...agentRunMs],
            };
        },
    };
}
