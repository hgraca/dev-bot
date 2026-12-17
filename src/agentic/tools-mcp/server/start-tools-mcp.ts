#!/usr/bin/env bun

import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

const PROJECT_DIR = process.env.TOOLS_MCP_PROJECT_DIR || process.cwd();

function getDevbotDir(): string {
    try {
        const configPath = path.join(PROJECT_DIR, ".devbot.project.jsonc");
        const raw = fs.readFileSync(configPath, "utf-8");
        // Strip JSONC comments
        const stripped = raw
            .replace(/\/\/.*$/gm, "")
            .replace(/\/\*[\s\S]*?\*\//g, "");
        const config = JSON.parse(stripped);
        return config.devbot_dir || ".agents";
    } catch {
        return ".agents";
    }
}

const devbotDir = getDevbotDir();

const TOOLS_DIRS = [path.join(PROJECT_DIR, devbotDir, "tools")].filter((d) => {
    try {
        return fs.statSync(d).isDirectory();
    } catch {
        return false;
    }
});

const SERVER_NAME = "devbot-tools";
const SERVER_VERSION = "0.2.0";

// Default per-tool wall-clock bound, overridable per tool through its mcp-meta.
// When the MCP client gives up waiting, nothing else stops the tool subprocess —
// a hung or slow tool (and its children, e.g. qmd/llama.cpp holding GPU memory)
// would keep running indefinitely (orphan).
const DEFAULT_TOOL_TIMEOUT_MS = 120_000;

function toolTimeoutMs(): number {
    const raw = Number(process.env.TOOLS_MCP_TIMEOUT_MS);
    return validTimeout(raw) ?? DEFAULT_TOOL_TIMEOUT_MS;
}

interface ToolDef {
    name: string;
    description: string;
    inputSchema: {
        type: "object";
        properties: Record<string, unknown>;
        required?: string[];
    };
    scriptPath: string;
    timeoutMs?: number;
    // mcp-meta's `inProcess`: run in the server,
    // not in a spawned subprocess.
    inProcess?: string;
}

// Bun and Node clamp a timer delay above 2^31-1 ms to 1 ms, so an out-of-range
// bound would kill the tool instantly instead of extending it — the opposite of
// what it declares. Both bounds below reject anything past this ceiling.
const MAX_TIMEOUT_MS = 2_147_483_647;

// A tool may override its own wall-clock bound: a datasource reload outlives the
// default by design. Only a real JSON number within the timer's range counts —
// `Number("5000")` and `Number(true)` would let a malformed mcp-meta become a
// working bound (the latter a 1 ms one) — so anything else falls back to the
// server bound instead of removing it.
function validTimeout(value: unknown): number | undefined {
    if (typeof value !== "number") return undefined;
    return Number.isSafeInteger(value) && value > 0 && value <= MAX_TIMEOUT_MS
        ? value
        : undefined;
}

// In-process handlers, keyed by mcp-meta's
// `inProcess`. Needs the server's own heap.
type InProcessHandler = (args: string[]) => Promise<string>;

async function serverHeapSnapshot(args: string[]): Promise<string> {
    const out =
        args[0]?.trim() ||
        path.join(os.tmpdir(), `devbot-heap-${Date.now()}.heapsnapshot`);
    const buf = Bun.generateHeapSnapshot("v8", "arraybuffer");
    writePrivate(out, new Uint8Array(buf));
    return `Wrote ${(buf.byteLength / 1e6).toFixed(1)} MB V8 heap snapshot (pid ${process.pid}) to ${out}`;
}

function writePrivate(out: string, data: Uint8Array): void {
    // "wx" fails on an existing path or symlink.
    const fd = fs.openSync(out, "wx", 0o600);
    try {
        fs.writeFileSync(fd, data);
        fs.fchmodSync(fd, 0o600);
    } finally {
        fs.closeSync(fd);
    }
}

const IN_PROCESS_HANDLERS: Record<string, InProcessHandler> = {
    "server-heap-snapshot": serverHeapSnapshot,
};

function isKnownHandler(value: unknown): value is string {
    return (
        typeof value === "string" && Object.hasOwn(IN_PROCESS_HANDLERS, value)
    );
}

async function runMcpMeta(
    scriptPath: string,
): Promise<{
    name: string;
    description: string;
    parameters?: object;
    timeoutMs?: number;
    inProcess?: unknown;
} | null> {
    const proc = Bun.spawn(["bash", scriptPath, "mcp-meta"], {
        stdout: "pipe",
        stderr: "pipe",
    });

    const chunks: Uint8Array[] = [];
    const reader = proc.stdout.getReader();
    while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        chunks.push(value);
    }

    const exitCode = await proc.exited;
    if (exitCode !== 0) {
        log(`mcp-meta failed for ${scriptPath} (exit ${exitCode})`);
        return null;
    }

    const totalLength = chunks.reduce((sum, c) => sum + c.length, 0);
    const joined = new Uint8Array(totalLength);
    let offset = 0;
    for (const c of chunks) {
        joined.set(c, offset);
        offset += c.length;
    }
    const raw = new TextDecoder().decode(joined).trim();

    try {
        const data = JSON.parse(raw);
        if (
            typeof data === "object" &&
            data !== null &&
            typeof data.name === "string"
        ) {
            return data;
        }
        log(`mcp-meta for ${scriptPath} returned JSON without a "name" field`);
    } catch {
        log(
            `mcp-meta for ${scriptPath} returned invalid JSON: ${raw.slice(0, 200)}`,
        );
    }
    return null;
}

async function discoverTools(): Promise<ToolDef[]> {
    const tools: ToolDef[] = [];

    for (const toolsDir of TOOLS_DIRS) {
        let entries: string[];
        try {
            entries = fs.readdirSync(toolsDir);
        } catch {
            continue;
        }

        for (const entry of entries) {
            if (!entry.endsWith(".mcp.sh")) continue;
            const scriptPath = path.join(toolsDir, entry);

            let stat: fs.Stats;
            try {
                stat = fs.statSync(scriptPath);
                if (!stat.isFile()) continue;
            } catch {
                continue;
            }

            const meta = await runMcpMeta(scriptPath);

            if (meta && meta.name && meta.description) {
                let inProcess: string | undefined;
                if ("inProcess" in meta) {
                    if (!isKnownHandler(meta.inProcess)) {
                        log(
                            `skipping ${entry}: unknown inProcess handler '${String(meta.inProcess)}'`,
                        );
                        continue;
                    }
                    inProcess = meta.inProcess;
                }
                tools.push({
                    name: meta.name,
                    description: meta.description,
                    inputSchema:
                        (meta.parameters as ToolDef["inputSchema"]) ?? {
                            type: "object",
                            properties: {},
                        },
                    scriptPath,
                    timeoutMs: validTimeout(meta.timeoutMs),
                    inProcess,
                });
            } else {
                log(`skipping ${entry}: mcp-meta missing name/description`);
            }
        }
    }

    if (tools.length === 0) {
        log(
            `WARNING: no tools discovered in ${TOOLS_DIRS.join(", ") || "(no tools dirs)"}`,
        );
    } else {
        log(`discovered ${tools.length} tool(s)`);
    }

    return tools;
}

// Discovery is expensive (one mcp-meta subprocess per tool) and its result is
// stable for the server's lifetime, so it is memoized: the first request builds
// the list (and logs once), every later `tools/list` and `tools/call` reuses
// the cache. Without this, the server re-discovered and re-logged on every
// round-trip — log spam plus 12 subprocess spawns per call (audit-18 NOTE).
let toolsCache: ToolDef[] | null = null;

async function getTools(): Promise<ToolDef[]> {
    if (toolsCache === null) {
        toolsCache = await discoverTools();
    }
    return toolsCache;
}

function toMCPTool(tool: ToolDef) {
    return {
        name: tool.name,
        description: tool.description,
        inputSchema: tool.inputSchema,
    };
}

function sendJSON(data: unknown) {
    process.stdout.write(JSON.stringify(data) + "\n");
}

function log(msg: string) {
    // [YYYY-MM-DD HH:MM:SS] prefix — matches the shell _log_file format used
    // by the other dev-bot file logs (e.g. .agents/logs/graphify-mcp.log).
    const ts = new Date()
        .toISOString()
        .replace("T", " ")
        .replace(/\.\d+Z$/, "");
    process.stderr.write(`[${ts}] [tools-mcp] ${msg}\n`);
}

function bufferToString(buf: Uint8Array[]): string {
    const totalLength = buf.reduce((sum, chunk) => sum + chunk.length, 0);
    const joined = new Uint8Array(totalLength);
    let offset = 0;
    for (const chunk of buf) {
        joined.set(chunk, offset);
        offset += chunk.length;
    }
    return new TextDecoder().decode(joined);
}

async function callTool(
    tool: ToolDef,
    args: Record<string, unknown>,
): Promise<string> {
    const scriptArgs: string[] = [];

    if (Array.isArray(args.args)) {
        scriptArgs.push(...args.args.map(String));
    }

    if (tool.inProcess) {
        return await IN_PROCESS_HANDLERS[tool.inProcess](scriptArgs);
    }

    if (!fs.existsSync(tool.scriptPath)) {
        throw new Error(
            `Tool '${tool.name}' script is missing: ${tool.scriptPath} — run devbot reinit to repair the tool farm.`,
        );
    }

    return new Promise((resolve, reject) => {
        const proc = Bun.spawn(["bash", tool.scriptPath, ...scriptArgs], {
            stdout: "pipe",
            stderr: "pipe",
            detached: true, // own process group so a timeout can kill the whole tree
        });

        const chunks: Uint8Array[] = [];
        const errChunks: Uint8Array[] = [];
        let timedOut = false;

        const killTree = (signal: "SIGTERM" | "SIGKILL") => {
            try {
                process.kill(-proc.pid, signal); // negative pid = whole group (detached)
            } catch {
                try {
                    proc.kill(signal);
                } catch {
                    /* already exited */
                }
            }
        };

        const timeoutMs = tool.timeoutMs ?? toolTimeoutMs();
        const termTimer = setTimeout(() => {
            timedOut = true;
            killTree("SIGTERM");
        }, timeoutMs);
        const killTimer = setTimeout(
            () => killTree("SIGKILL"),
            Math.min(timeoutMs + 5_000, MAX_TIMEOUT_MS),
        );
        for (const timer of [termTimer, killTimer])
            (timer as { unref?: () => void }).unref?.();

        const reader = proc.stdout.getReader();
        const errReader = proc.stderr.getReader();

        function readLoop() {
            reader.read().then(({ done, value }) => {
                if (done) return;
                chunks.push(value);
                readLoop();
            });
        }
        readLoop();

        function readErrLoop() {
            errReader.read().then(({ done, value }) => {
                if (done) return;
                errChunks.push(value);
                readErrLoop();
            });
        }
        readErrLoop();

        proc.exited
            .then((exitCode) => {
                clearTimeout(termTimer);
                clearTimeout(killTimer);
                const output = bufferToString(chunks);
                const errOutput = bufferToString(errChunks);

                if (timedOut) {
                    reject(
                        new Error(
                            `Tool '${tool.name}' timed out after ${timeoutMs}ms and was killed.\n${errOutput || output}`.trim(),
                        ),
                    );
                    return;
                }

                if (exitCode !== 0) {
                    reject(
                        new Error(
                            `Script exited with code ${exitCode}\n${errOutput || output}`.trim(),
                        ),
                    );
                } else {
                    // A tool can exit 0 having produced nothing but a diagnostic on stderr
                    // — search-memories failing open on a stale index is the canonical
                    // case, and the generic "completed successfully" line used to hide the
                    // only explanation the agent could act on. Non-empty stdout is left
                    // alone: appending to it would break machine-readable (--json) output.
                    resolve(
                        output.trim() ||
                            errOutput.trim() ||
                            `Tool '${tool.name}' completed successfully.`,
                    );
                }
            })
            .catch(reject);
    });
}

async function handleRequest(msg: string): Promise<void> {
    let req: {
        jsonrpc?: string;
        id?: unknown;
        method?: string;
        params?: Record<string, unknown>;
    };
    try {
        req = JSON.parse(msg);
    } catch {
        log(`Failed to parse request: ${msg.slice(0, 200)}`);
        return;
    }

    if (!req || req.jsonrpc !== "2.0") return;

    const { id, method, params } = req;

    if (method === "initialize") {
        sendJSON({
            jsonrpc: "2.0",
            id,
            result: {
                protocolVersion: "2024-11-05",
                capabilities: { tools: {} },
                serverInfo: { name: SERVER_NAME, version: SERVER_VERSION },
            },
        });
        return;
    }

    if (method === "notifications/initialized") {
        return;
    }

    if (method === "tools/list") {
        const tools = await getTools();
        sendJSON({
            jsonrpc: "2.0",
            id,
            result: { tools: tools.map(toMCPTool) },
        });
        return;
    }

    if (method === "tools/call") {
        const toolName = params?.name as string | undefined;
        const toolArgs = (params?.arguments as Record<string, unknown>) ?? {};

        if (!toolName) {
            sendJSON({
                jsonrpc: "2.0",
                id,
                error: { code: -32602, message: "Missing tool name" },
            });
            return;
        }

        const tools = await getTools();
        const tool = tools.find((t) => t.name === toolName);
        if (!tool) {
            sendJSON({
                jsonrpc: "2.0",
                id,
                error: { code: -32601, message: `Unknown tool: ${toolName}` },
            });
            return;
        }

        try {
            const result = await callTool(tool, toolArgs);
            sendJSON({
                jsonrpc: "2.0",
                id,
                result: {
                    content: [{ type: "text", text: result }],
                },
            });
        } catch (err) {
            sendJSON({
                jsonrpc: "2.0",
                id,
                result: {
                    content: [
                        {
                            type: "text",
                            text: `Error: ${(err as Error).message}`,
                        },
                    ],
                    isError: true,
                },
            });
        }
        return;
    }

    if (method === "ping") {
        sendJSON({ jsonrpc: "2.0", id, result: {} });
        return;
    }

    sendJSON({
        jsonrpc: "2.0",
        id,
        error: { code: -32601, message: `Method not found: ${method}` },
    });
}

async function main() {
    log(
        `Starting (project: ${PROJECT_DIR}, tools dirs: ${TOOLS_DIRS.join(", ") || "(none)"})`,
    );

    const decoder = new TextDecoder();
    let buffer = "";

    const reader = Bun.stdin.stream().getReader();

    while (true) {
        const { done, value } = await reader.read();
        if (done) break;

        buffer += decoder.decode(value, { stream: true });
        const lines = buffer.split("\n");
        buffer = lines.pop() ?? "";

        for (const line of lines) {
            const trimmed = line.trim();
            if (!trimmed) continue;
            await handleRequest(trimmed);
        }
    }
}

main().catch((err) => {
    log(`Fatal error: ${err.message}`);
    process.exit(1);
});
