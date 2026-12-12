import { describe, expect, test } from "bun:test";

import { COMMANDS, commandFor } from "./autobot.ts";

describe("commandFor", () => {
    test("names every subcommand it accepts", () => {
        for (const command of COMMANDS) {
            expect(commandFor([command, "rest"])).toBe(command);
        }
        expect(COMMANDS).toContain("comment");
    });

    test("refuses anything else rather than falling through", () => {
        expect(commandFor([])).toBeNull();
        expect(commandFor(["commenting"])).toBeNull();
        expect(commandFor(["--help"])).toBeNull();
    });
});
