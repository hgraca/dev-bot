#!/usr/bin/env bun
/**
 * devbot tool autobot — scheduled agent work for the projects a devbot harness runs in.
 *
 * `tick` is one locked pass of Slack replies, follow-ups and due prompts; `cleanup` reclaims
 * sessions; `comment` is a ticket run talking on its ticket; `say` is a scheduled task's message.
 */

import {
    runCleanupCommand,
    runCommentCommand,
    runSayCommand,
    runTickCommand,
} from "./cli.ts";

/** Every subcommand, named once so the dispatch and its refusal cannot drift apart. */
export const COMMANDS = ["tick", "cleanup", "say", "comment"] as const;
export type Command = (typeof COMMANDS)[number];

/** The subcommand named by argv, or `null` when it is not one of them. */
export function commandFor(argv: string[]): Command | null {
    const [command] = argv;
    return (COMMANDS as readonly string[]).includes(command ?? "")
        ? (command as Command)
        : null;
}

async function main(argv: string[]): Promise<number> {
    const command = commandFor(argv);
    if (command === "tick") {
        const report = await runTickCommand();
        console.log(JSON.stringify(report, null, 2));
        return 0;
    }
    if (command === "cleanup") {
        const report = await runCleanupCommand();
        console.log(JSON.stringify(report, null, 2));
        return 0;
    }
    if (command === "say") {
        const result = await runSayCommand(argv.slice(1));
        console.log(JSON.stringify(result, null, 2));
        return 0;
    }
    if (command === "comment") {
        const result = await runCommentCommand(argv.slice(1));
        console.log(JSON.stringify(result, null, 2));
        return 0;
    }
    console.error(`usage: autobot <${COMMANDS.join("|")}>`);
    return 2;
}

if (import.meta.main) {
    try {
        process.exit(await main(process.argv.slice(2)));
    } catch (error) {
        console.error(`FATAL: ${(error as Error).message}`);
        process.exit(1);
    }
}
