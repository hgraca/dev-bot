/**
 * One SlackBot tick: answer whatever the user replied to, then run whatever task is due.
 *
 * Ordering is deliberate. A reply is a human blocked on progress, so it runs before anything new
 * starts — and a task that is already waiting on an answer is not started again.
 */

import type { ExecutionOutcome } from "../../../../_shared/autobot/opencode.ts";
import type { SlackbotProject, SlackbotPrompt } from "./config.ts";
import { dueEntries } from "./cron.ts";

export interface SlackTickDeps {
    projects: SlackbotProject[];
    now: Date;
    /** True only for a project where a human devbot harness is running. */
    runningDevbot(project: SlackbotProject): boolean;
    /** The tick-wide mutex; `null` means an earlier tick is still working. */
    tryLock(): { release(): void } | null;
    /** Answer the user's replies. Runs before the prompts: a human is blocked on it. */
    handleSlack(): Promise<{ answered: string[] }>;
    runPrompt(
        project: SlackbotProject,
        prompt: SlackbotPrompt,
    ): Promise<ExecutionOutcome>;
    log(message: string): void;
}

export interface SlackTickReport {
    skipped: string | null;
    projects: string[];
    prompts: string[];
    slack: { answered: string[] };
}

function emptyReport(skipped: string): SlackTickReport {
    return {
        skipped,
        projects: [],
        prompts: [],
        slack: { answered: [] },
    };
}

export async function runTick(deps: SlackTickDeps): Promise<SlackTickReport> {
    const lock = deps.tryLock();
    if (!lock) {
        deps.log("skipped: another tick is still running");
        return emptyReport("locked");
    }

    try {
        // Replies run before the harness gate: a task's question was answered in a direct message,
        // and that answer belongs to the run that asked it even when no new work starts.
        const slack = await deps.handleSlack();

        const active = deps.projects.filter((project) =>
            deps.runningDevbot(project),
        );
        if (active.length === 0) {
            deps.log("skipped: no project has a running devbot harness");
            return { ...emptyReport("no running devbot"), slack };
        }

        const report: SlackTickReport = {
            skipped: null,
            projects: active.map((project) => project.name),
            prompts: [],
            slack,
        };
        for (const project of active) {
            for (const prompt of dueEntries(project.config.prompts, deps.now)) {
                report.prompts.push(`${project.name}: ${prompt.prompt}`);
                await deps.runPrompt(project, prompt);
            }
        }
        return report;
    } finally {
        lock.release();
    }
}
