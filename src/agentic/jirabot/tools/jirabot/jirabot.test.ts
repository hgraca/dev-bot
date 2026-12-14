import { describe, expect, test } from "bun:test";
import { existsSync, readFileSync } from "node:fs";

import { COMMANDS, commandFor } from "./jirabot.ts";

describe("commandFor", () => {
    test("names every subcommand it accepts", () => {
        for (const command of COMMANDS) {
            expect(commandFor([command, "rest"])).toBe(command);
        }
        expect(COMMANDS).toContain("comment");
        expect(COMMANDS).not.toContain("say");
    });

    test("refuses anything else rather than falling through", () => {
        expect(commandFor([])).toBeNull();
        expect(commandFor(["commenting"])).toBeNull();
        expect(commandFor(["--help"])).toBeNull();
    });
});

describe("the shell wrapper", () => {
    test("execs an entrypoint that exists", () => {
        const root = new URL(".", import.meta.url);
        const sh = readFileSync(new URL("jirabot.sh", root), "utf8");
        const target = /exec bun run "\$\{SCRIPT_DIR\}\/([^"]+)"/.exec(sh)?.[1];
        expect(target).toBeDefined();
        expect(existsSync(new URL(target as string, root))).toBe(true);
    });
});
