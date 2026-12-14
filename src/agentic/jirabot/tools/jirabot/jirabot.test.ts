import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";

import { COMMANDS, commandFor } from "./jirabot.ts";

const WRAPPER = new URL("jirabot.sh", import.meta.url).pathname;

function runWrapper(args: string[]): {
    code: number;
    stdout: string;
    stderr: string;
} {
    const proc = Bun.spawnSync(["bash", WRAPPER, ...args], {
        stdout: "pipe",
        stderr: "pipe",
    });
    return {
        code: proc.exitCode,
        stdout: proc.stdout.toString(),
        stderr: proc.stderr.toString(),
    };
}

describe("commandFor", () => {
    test("accepts exactly tick, cleanup and comment", () => {
        expect(COMMANDS).toEqual(["tick", "cleanup", "comment"]);
        for (const command of COMMANDS) {
            expect(commandFor([command, "rest"])).toBe(command);
        }
    });

    test("refuses anything else rather than falling through", () => {
        expect(commandFor([])).toBeNull();
        expect(commandFor(["commenting"])).toBeNull();
        expect(commandFor(["--help"])).toBeNull();
    });
});

describe("the shell wrapper", () => {
    test("execs this module's own entrypoint", () => {
        const sh = readFileSync(WRAPPER, "utf8");
        const target = /exec bun run "\$\{SCRIPT_DIR\}\/([^"]+)"/.exec(sh)?.[1];
        expect(target).toBe("jirabot.ts");
    });

    test("advertises jirabot and its real commands", () => {
        const result = runWrapper(["mcp-meta"]);
        expect(result.code).toBe(0);
        const meta = JSON.parse(result.stdout) as {
            name: string;
            parameters: { properties: { args: { description: string } } };
        };
        expect(meta.name).toBe("jirabot");
        const args = meta.parameters.properties.args.description;
        expect(args).toContain("tick");
        expect(args).toContain("cleanup");
        expect(args).toContain("comment");
        expect(args).not.toContain("say");
    });

    test("names itself in the usage line", () => {
        const result = runWrapper(["nonsense"]);
        expect(result.code).toBe(2);
        expect(result.stderr).toContain(
            "usage: jirabot <tick|cleanup|comment>",
        );
    });
});
