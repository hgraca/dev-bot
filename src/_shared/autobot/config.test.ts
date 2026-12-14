import { describe, expect, test } from "bun:test";

import { parseJsonc, parseManagedProjects, stripJsonc } from "./config.ts";

describe("stripJsonc", () => {
    test("leaves plain JSON untouched", () => {
        const json = '{"a":1,"b":[1,2]}';
        expect(stripJsonc(json)).toBe(json);
    });

    test("removes line comments", () => {
        expect(stripJsonc('{\n  // note\n  "a": 1\n}')).toBe(
            '{\n  \n  "a": 1\n}',
        );
    });

    test("removes block comments", () => {
        expect(stripJsonc('{ /* note */ "a": 1 }')).toBe('{  "a": 1 }');
    });

    test("removes a trailing comma before }", () => {
        expect(parseJsonc('{"a": 1,}')).toEqual({ a: 1 });
    });

    test("removes a trailing comma before ]", () => {
        expect(parseJsonc("[1, 2, ]")).toEqual([1, 2]);
    });

    test("removes a trailing comma followed by a comment then }", () => {
        expect(parseJsonc('{"a": 1, // last\n}')).toEqual({ a: 1 });
    });

    test("keeps a comma inside a string", () => {
        expect(parseJsonc('{"a": "x,}"}')).toEqual({ a: "x,}" });
    });

    test("keeps a comment marker inside a string", () => {
        expect(parseJsonc('{"a": "https://example.com"}')).toEqual({
            a: "https://example.com",
        });
    });

    test("keeps an escaped quote inside a string", () => {
        expect(parseJsonc('{"a": "say \\"hi\\""}')).toEqual({ a: 'say "hi"' });
    });

    test("drops an unterminated block comment instead of hanging", () => {
        expect(parseJsonc('{"a": 1} /* trailing')).toEqual({ a: 1 });
    });
});

describe("parseManagedProjects", () => {
    test("returns an empty list when projects is absent", () => {
        expect(parseManagedProjects({})).toEqual([]);
    });

    test("maps paths to name, path and runtime directory", () => {
        expect(
            parseManagedProjects({ projects: ["/gete/core", "/gete/dev-bot"] }),
        ).toEqual([
            { name: "core", path: "/gete/core", devbotDir: ".agents" },
            { name: "dev-bot", path: "/gete/dev-bot", devbotDir: ".agents" },
        ]);
    });

    test("uses the global devbot_dir as the default", () => {
        expect(
            parseManagedProjects({
                devbot_dir: ".devbot",
                projects: ["/gete/core"],
            }),
        ).toEqual([{ name: "core", path: "/gete/core", devbotDir: ".devbot" }]);
    });

    test("drops a trailing slash", () => {
        expect(parseManagedProjects({ projects: ["/gete/core/"] })).toEqual([
            { name: "core", path: "/gete/core", devbotDir: ".agents" },
        ]);
    });

    test("rejects a devbot_dir that escapes the project", () => {
        expect(() =>
            parseManagedProjects({
                devbot_dir: "../etc",
                projects: ["/gete/core"],
            }),
        ).toThrow(/relative path without/);
        expect(() =>
            parseManagedProjects({
                devbot_dir: "/etc",
                projects: ["/gete/core"],
            }),
        ).toThrow(/relative path without/);
    });

    test("accepts a nested devbot_dir", () => {
        expect(
            parseManagedProjects({
                devbot_dir: ".state/autobot",
                projects: ["/gete/core"],
            }),
        ).toEqual([
            { name: "core", path: "/gete/core", devbotDir: ".state/autobot" },
        ]);
    });

    test("rejects a non-array projects value", () => {
        expect(() => parseManagedProjects({ projects: "/gete/core" })).toThrow(
            /"projects" must be an array/,
        );
    });

    test("rejects a non-string project entry", () => {
        expect(() => parseManagedProjects({ projects: [42] })).toThrow(
            /projects\[0\] must be a non-empty path/,
        );
    });
});
