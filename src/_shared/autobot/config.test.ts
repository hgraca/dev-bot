import { describe, expect, test } from "bun:test";

import {
    collectProjects,
    parseJsonc,
    parseManagedProjects,
    stripJsonc,
} from "./config.ts";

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
            parseManagedProjects({ projects: ["/<ORG>/core", "/<ORG>/dev-bot"] }),
        ).toEqual([
            { name: "core", path: "/<ORG>/core", devbotDir: ".agents" },
            { name: "dev-bot", path: "/<ORG>/dev-bot", devbotDir: ".agents" },
        ]);
    });

    test("uses the global devbot_dir as the default", () => {
        expect(
            parseManagedProjects({
                devbot_dir: ".devbot",
                projects: ["/<ORG>/core"],
            }),
        ).toEqual([{ name: "core", path: "/<ORG>/core", devbotDir: ".devbot" }]);
    });

    test("drops a trailing slash", () => {
        expect(parseManagedProjects({ projects: ["/<ORG>/core/"] })).toEqual([
            { name: "core", path: "/<ORG>/core", devbotDir: ".agents" },
        ]);
    });

    test("rejects a devbot_dir that escapes the project", () => {
        expect(() =>
            parseManagedProjects({
                devbot_dir: "../etc",
                projects: ["/<ORG>/core"],
            }),
        ).toThrow(/relative path without/);
        expect(() =>
            parseManagedProjects({
                devbot_dir: "/etc",
                projects: ["/<ORG>/core"],
            }),
        ).toThrow(/relative path without/);
    });

    test("accepts a nested devbot_dir", () => {
        expect(
            parseManagedProjects({
                devbot_dir: ".state/autobot",
                projects: ["/<ORG>/core"],
            }),
        ).toEqual([
            { name: "core", path: "/<ORG>/core", devbotDir: ".state/autobot" },
        ]);
    });

    test("rejects a non-array projects value", () => {
        expect(() => parseManagedProjects({ projects: "/<ORG>/core" })).toThrow(
            /"projects" must be an array/,
        );
    });

    test("rejects a non-string project entry", () => {
        expect(() => parseManagedProjects({ projects: [42] })).toThrow(
            /projects\[0\] must be a non-empty path/,
        );
    });
});

describe("collectProjects", () => {
    const parse = (raw: unknown) => {
        if (raw === null || typeof raw !== "object") return null;
        const block = (raw as Record<string, unknown>).thing;
        return block === undefined || block === null
            ? null
            : (block as { on?: boolean });
    };
    const active = (config: { on?: boolean }) => config.on === true;

    test("keeps active projects and skips the rest", () => {
        const projects = collectProjects(
            { projects: ["/a", "/b"] },
            (path) => ({ thing: path === "/a" ? { on: true } : { on: false } }),
            parse,
            active,
            {},
        );
        expect(projects.map((project) => project.name)).toEqual(["a"]);
    });

    test("reports a bad project without failing the list", () => {
        const messages: string[] = [];
        const projects = collectProjects(
            { projects: ["/a", "/b"] },
            (path) => {
                if (path === "/a") throw new Error("broken");
                return { thing: { on: true } };
            },
            parse,
            active,
            {},
            "global config",
            (message) => messages.push(message),
        );
        expect(projects.map((project) => project.name)).toEqual(["b"]);
        expect(messages[0]).toContain("broken");
    });

    test("rejects two active projects sharing a basename", () => {
        expect(() =>
            collectProjects(
                { projects: ["/one/core", "/two/core"] },
                () => ({ thing: { on: true } }),
                parse,
                active,
                {},
            ),
        ).toThrow("duplicate project name");
    });

    test("a project devbot_dir overrides the global default", () => {
        const projects = collectProjects(
            { projects: ["/a"] },
            () => ({ thing: { on: true }, devbot_dir: ".custom" }),
            parse,
            active,
            {},
        );
        expect(projects[0]?.devbotDir).toBe(".custom");
    });
});
