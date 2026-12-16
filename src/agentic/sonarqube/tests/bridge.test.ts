import { afterAll, beforeAll, describe, expect, test } from "bun:test";

import { join } from "node:path";

const BRIDGE = join(import.meta.dir, "..", "bridge.ts");

// A minimal Streamable HTTP MCP server: records every request, answers the
// initialize with a session id and JSON, tools/list as SSE, and accepts
// notifications with 202.
interface Seen {
  method: string;
  authorization: string | null;
  sessionId: string | null;
  protocolVersion: string | null;
  org: string | null;
  toolsets: string | null;
  readOnly: string | null;
  body: any;
}

let server: ReturnType<typeof Bun.serve>;
let seen: Seen[] = [];

beforeAll(() => {
  server = Bun.serve({
    port: 0,
    hostname: "127.0.0.1",
    async fetch(req) {
      const url = new URL(req.url);
      if (req.method !== "POST" || url.pathname !== "/mcp") {
        return new Response("not found", { status: 404 });
      }
      const body = await req.json();
      seen.push({
        method: body.method,
        authorization: req.headers.get("authorization"),
        sessionId: req.headers.get("mcp-session-id"),
        protocolVersion: req.headers.get("mcp-protocol-version"),
        org: req.headers.get("sonarqube_org"),
        toolsets: req.headers.get("sonarqube_toolsets"),
        readOnly: req.headers.get("sonarqube_read_only"),
        body,
      });
      if (body.method === "notifications/initialized") {
        return new Response(null, { status: 202 });
      }
      if (body.method === "initialize") {
        return new Response(
          JSON.stringify({
            jsonrpc: "2.0",
            id: body.id,
            result: { protocolVersion: "2024-11-05", capabilities: {} },
          }),
          {
            status: 200,
            headers: {
              "content-type": "application/json",
              "mcp-session-id": "ses_test_1",
            },
          },
        );
      }
      if (body.method === "tools/list") {
        const payload = { jsonrpc: "2.0", id: body.id, result: { tools: [] } };
        const stream = new ReadableStream({
          start(controller) {
            const enc = new TextEncoder();
            controller.enqueue(
              enc.encode(`event: message\ndata: ${JSON.stringify(payload)}\n\n`),
            );
            controller.close();
          },
        });
        return new Response(stream, {
          status: 200,
          headers: { "content-type": "text/event-stream" },
        });
      }
      if (body.method === "resources/list") {
        const payload = { jsonrpc: "2.0", id: body.id, result: { resources: [] } };
        const text = `event: message\r\ndata: ${JSON.stringify(payload)}\r\n\r\n`;
        // Split inside the CRLF pair: a per-chunk CRLF replacement misses it.
        const split = text.length - 3;
        const enc = new TextEncoder();
        const stream = new ReadableStream({
          start(controller) {
            controller.enqueue(enc.encode(text.slice(0, split)));
            controller.enqueue(enc.encode(text.slice(split)));
            controller.close();
          },
        });
        return new Response(stream, {
          status: 200,
          headers: { "content-type": "text/event-stream" },
        });
      }
      if (body.method === "tools/call") {
        return new Response("unauthorized", { status: 401 });
      }
      return new Response("unexpected", { status: 500 });
    },
  });
});

afterAll(() => {
  server.stop(true);
});

function runBridge(
  messages: string[],
  env: Record<string, string> = { SONARQUBE_TOKEN: "tok_test" },
): { stdout: string[]; exited: Promise<number>; stderr: () => Promise<string> } {
  const proc = Bun.spawn(["bun", "run", BRIDGE, `http://127.0.0.1:${server.port}/mcp`], {
    stdin: "pipe",
    stdout: "pipe",
    stderr: "pipe",
    env: { ...process.env, ...env },
  });
  for (const message of messages) {
    proc.stdin.write(`${message}\n`);
  }
  void proc.stdin.end();
  const stdout: string[] = [];
  const reader = proc.stdout.getReader();
  const dec = new TextDecoder();
  let buffer = "";
  const pump = (async () => {
    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      buffer += dec.decode(value, { stream: true });
      let idx;
      while ((idx = buffer.indexOf("\n")) >= 0) {
        const line = buffer.slice(0, idx).trim();
        buffer = buffer.slice(idx + 1);
        if (line) stdout.push(line);
      }
    }
  })();
  const exited = Promise.all([pump, proc.exited]).then(() => proc.exitCode ?? 0);
  return {
    stdout,
    exited,
    stderr: async () => new Response(proc.stderr).text(),
  };
}

describe("sonarqube stdio bridge", () => {
  test("forwards JSON-RPC over Streamable HTTP and returns both JSON and SSE replies", async () => {
    seen = [];
    const run = runBridge(
      [
        JSON.stringify({
          jsonrpc: "2.0",
          id: 1,
          method: "initialize",
          params: { protocolVersion: "2025-03-26", capabilities: {}, clientInfo: { name: "t", version: "1" } },
        }),
        JSON.stringify({ jsonrpc: "2.0", method: "notifications/initialized" }),
        JSON.stringify({ jsonrpc: "2.0", id: 2, method: "tools/list", params: {} }),
      ],
      {
        SONARQUBE_TOKEN: "tok_test",
        SONARQUBE_ORG: "my-org",
        SONARQUBE_TOOLSETS: "issues",
        SONARQUBE_READ_ONLY: "true",
      },
    );
    const code = await run.exited;
    expect(code).toBe(0);
    expect(run.stdout.length).toBe(2);
    const first = JSON.parse(run.stdout[0]);
    expect(first.id).toBe(1);
    const second = JSON.parse(run.stdout[1]);
    expect(second.id).toBe(2);
    expect(second.result).toEqual({ tools: [] });

    const init = seen.find((s) => s.method === "initialize")!;
    expect(init.authorization).toBe("Bearer tok_test");
    expect(init.sessionId).toBeNull();
    expect(init.protocolVersion).toBeNull();
    expect(init.org).toBe("my-org");
    expect(init.toolsets).toBe("issues");
    expect(init.readOnly).toBe("true");
    // The session id and negotiated protocol version from the initialize reply
    // must ride on every later call.
    const list = seen.find((s) => s.method === "tools/list")!;
    expect(list.sessionId).toBe("ses_test_1");
    expect(list.protocolVersion).toBe("2024-11-05");
    // A notification is sent and produces no stdout line.
    expect(seen.some((s) => s.method === "notifications/initialized")).toBe(true);
  });

  test("parses an SSE reply whose CRLF is split across chunks", async () => {
    seen = [];
    const run = runBridge([
      JSON.stringify({ jsonrpc: "2.0", id: 3, method: "resources/list", params: {} }),
    ]);
    const code = await run.exited;
    expect(code).toBe(0);
    expect(run.stdout.length).toBe(1);
    const reply = JSON.parse(run.stdout[0]);
    expect(reply.id).toBe(3);
    expect(reply.result).toEqual({ resources: [] });
  });

  test("turns an HTTP error into a JSON-RPC error for the matching id", async () => {
    seen = [];
    const run = runBridge([
      JSON.stringify({ jsonrpc: "2.0", id: 7, method: "tools/call", params: {} }),
    ]);
    const code = await run.exited;
    expect(code).toBe(0);
    expect(run.stdout.length).toBe(1);
    const reply = JSON.parse(run.stdout[0]);
    expect(reply.id).toBe(7);
    expect(reply.error).toBeDefined();
    expect(String(reply.error.message)).toContain("401");
  });

  test("omits the Authorization header when no token is set", async () => {
    seen = [];
    const run = runBridge(
      [JSON.stringify({ jsonrpc: "2.0", id: 1, method: "initialize", params: {} })],
      { SONARQUBE_TOKEN: "" },
    );
    const code = await run.exited;
    expect(code).toBe(0);
    expect(seen[0].authorization).toBeNull();
    expect(seen[0].org).toBeNull();
    expect(seen[0].toolsets).toBeNull();
    expect(seen[0].readOnly).toBeNull();
  });
});
