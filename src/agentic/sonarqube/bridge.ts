#!/usr/bin/env bun
// src/agentic/sonarqube/bridge.ts
// Bridge MCP stdio (newline-delimited JSON-RPC) to a Streamable HTTP gateway.
//
// The harness always talks stdio to this process; the shared SonarQube MCP
// container listens on loopback HTTP. One request is in flight at a time so
// initialize completes (and carries the session id) before the next message.

const url = process.argv[2];
if (!url) {
  process.stderr.write("FATAL: bridge.ts requires the gateway URL\n");
  process.exit(1);
}

const token = process.env.SONARQUBE_TOKEN ?? "";
const org = process.env.SONARQUBE_ORG ?? "";
const toolsets = process.env.SONARQUBE_TOOLSETS ?? "";
const readOnly = process.env.SONARQUBE_READ_ONLY ?? "";
let sessionId: string | null = null;
let protocolVersion: string | null = null;
let initializeId: unknown = undefined;
let chain: Promise<void> = Promise.resolve();

function writeMessage(message: any): Promise<void> {
  if (
    initializeId !== undefined &&
    message?.id === initializeId &&
    typeof message?.result?.protocolVersion === "string"
  ) {
    protocolVersion = message.result.protocolVersion;
  }
  chain = chain.then(() => {
    process.stdout.write(`${JSON.stringify(message)}\n`);
  });
  return chain;
}

function errorReply(id: unknown, message: string) {
  return {
    jsonrpc: "2.0",
    id: id ?? null,
    error: { code: -32000, message },
  };
}

async function emitSse(body: ReadableStream<Uint8Array>) {
  const reader = body.getReader();
  const decoder = new TextDecoder();
  let buffer = "";
  let dataLines: string[] = [];
  const flush = async () => {
    if (dataLines.length === 0) return;
    const data = dataLines.join("\n");
    dataLines = [];
    if (!data.trim()) return;
    const parsed = JSON.parse(data);
    for (const item of Array.isArray(parsed) ? parsed : [parsed]) {
      await writeMessage(item);
    }
  };
  const processLine = async (raw: string) => {
    const line = raw.endsWith("\r") ? raw.slice(0, -1) : raw;
    if (line === "") {
      await flush();
    } else if (line.startsWith("data:")) {
      dataLines.push(line.slice(5).replace(/^ /, ""));
    }
  };
  while (true) {
    const { value, done } = await reader.read();
    if (done) break;
    buffer += decoder.decode(value, { stream: true });
    let idx;
    while ((idx = buffer.indexOf("\n")) >= 0) {
      const line = buffer.slice(0, idx);
      buffer = buffer.slice(idx + 1);
      await processLine(line);
    }
  }
  buffer += decoder.decode();
  if (buffer) await processLine(buffer);
  await flush();
}

async function handle(raw: string) {
  let message: any;
  try {
    message = JSON.parse(raw);
  } catch {
    await writeMessage(errorReply(null, "invalid JSON-RPC message"));
    return;
  }
  const id = message?.id;
  if (message?.method === "initialize") initializeId = id;
  const headers: Record<string, string> = {
    "content-type": "application/json",
    accept: "application/json, text/event-stream",
  };
  if (token) headers.authorization = `Bearer ${token}`;
  if (org) headers.SONARQUBE_ORG = org;
  if (toolsets) headers.SONARQUBE_TOOLSETS = toolsets;
  if (readOnly) headers.SONARQUBE_READ_ONLY = readOnly;
  if (sessionId) headers["mcp-session-id"] = sessionId;
  if (protocolVersion) headers["mcp-protocol-version"] = protocolVersion;

  let response: Response;
  try {
    response = await fetch(url, {
      method: "POST",
      headers,
      body: JSON.stringify(message),
    });
  } catch (error) {
    const reason = error instanceof Error ? error.message : String(error);
    if (id !== undefined) await writeMessage(errorReply(id, `gateway unreachable: ${reason}`));
    else process.stderr.write(`WARN: gateway unreachable: ${reason}\n`);
    return;
  }

  const replySession = response.headers.get("mcp-session-id");
  if (replySession) sessionId = replySession;

  if (response.status === 202 || response.status === 204 || response.status === 205) {
    return;
  }
  if (!response.ok) {
    const body = (await response.text()).slice(0, 300);
    const msg = `HTTP ${response.status}${body ? `: ${body}` : ""}`;
    if (id !== undefined) await writeMessage(errorReply(id, msg));
    else process.stderr.write(`WARN: tool notification failed — ${msg}\n`);
    return;
  }

  const contentType = response.headers.get("content-type") ?? "";

  if (contentType.includes("text/event-stream") && response.body) {
    await emitSse(response.body);
    return;
  }
  const text = await response.text();
  if (!text.trim()) return;
  const parsed = JSON.parse(text);
  for (const item of Array.isArray(parsed) ? parsed : [parsed]) {
    await writeMessage(item);
  }
}

async function main() {
  const reader = Bun.stdin.stream().getReader();
  const decoder = new TextDecoder();
  let buffer = "";
  let idx = -1;
  const drain = async () => {
    while ((idx = buffer.indexOf("\n")) >= 0) {
      const line = buffer.slice(0, idx).trim();
      buffer = buffer.slice(idx + 1);
      if (line) await handle(line);
    }
  };
  while (true) {
    const { value, done } = await reader.read();
    if (done) break;
    buffer += decoder.decode(value, { stream: true });
    await drain();
  }
  buffer += decoder.decode();
  await drain();
  if (buffer.trim()) await handle(buffer.trim());
  await chain;
}

main().catch((error) => {
  process.stderr.write(`FATAL: ${error instanceof Error ? error.message : String(error)}\n`);
  process.exit(1);
});
