/**
 * One JiraBot tick: decide what a ticket needs, then run it.
 *
 * Follow-ups run first because a human is blocked on them; scheduled work is SlackBot's and does not
 * exist here. A ticket's follow-up is decided against the union of the running projects' switches,
 * because tickets are global while config is per project.
 */

import type { JirabotConfig, JirabotProject } from "./config.ts";
import type { ExecutionOutcome } from "../../../../_shared/autobot/opencode.ts";
import { decideFollowups, type FollowupAction } from "./followups.ts";
import type { GithubPollItem } from "./github.ts";
import type { JiraPollItem } from "./jira.ts";
import type { MutexHandle } from "../../../../_shared/autobot/mutex.ts";

export interface TickDeps {
    /** This harness's instance id. */
    instance: string;
    projects: JirabotProject[];
    now: Date;
    /** True only for a project where a human devbot harness is running. */
    runningDevbot(project: JirabotProject): boolean;
    /** The tick-wide mutex; `null` means an earlier tick is still working. */
    tryLock(): MutexHandle | null;
    pollJira(): Promise<JiraPollItem[]>;
    pollGithub(tickets: JiraPollItem[]): Promise<GithubPollItem[]>;
    execute(action: FollowupAction): Promise<ExecutionOutcome>;
    log(message: string): void;
}

export interface TickReport {
    skipped: string | null;
    projects: string[];
    actions: ExecutionOutcome[];
}

/** The poll switches of every running project, OR-ed together, as a config the decision can read. */
export function mergeConfigs(projects: JirabotProject[]): JirabotConfig {
    return {
        pollJira: projects.some((project) => project.config.pollJira),
        pollGithub: projects.some((project) => project.config.pollGithub),
        jiraAssignees: [],
    };
}

function emptyReport(skipped: string): TickReport {
    return { skipped, projects: [], actions: [] };
}

export async function runTick(deps: TickDeps): Promise<TickReport> {
    const lock = deps.tryLock();
    if (!lock) {
        deps.log("skipped: another tick is still running");
        return emptyReport("locked");
    }

    try {
        const active = deps.projects.filter((project) =>
            deps.runningDevbot(project),
        );
        if (active.length === 0) {
            deps.log("skipped: no project has a running devbot harness");
            return emptyReport("no running devbot");
        }

        const report: TickReport = {
            skipped: null,
            projects: active.map((project) => project.name),
            actions: [],
        };
        const config = mergeConfigs(active);

        if (config.pollJira || config.pollGithub) {
            const jira = await deps.pollJira();
            const github = config.pollGithub ? await deps.pollGithub(jira) : [];
            const actions = decideFollowups({
                jira,
                github,
                config,
                instance: deps.instance,
                liveInstances: [deps.instance],
            });
            for (const action of actions) {
                report.actions.push(await deps.execute(action));
            }
        }

        return report;
    } finally {
        lock.release();
    }
}
