// src/harnesses/opencode/hooks/on-hooks.test.ts
// Unit tests for the output-routing decision of the generic hook adapter.
//
// Regression guard: hook stdout must never reach the plugin process stderr —
// opencode surfaces plugin stderr in the TUI, which is exactly the "lint-k8s
// findings printed on top of the TUI" bug. Hook output is appended to the
// declared `log` file, or to the shared default hook log when none is declared.

import { describe, test, expect, beforeEach, afterEach } from "bun:test"
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "fs"
import { tmpdir } from "os"
import { join } from "path"
import {
  appendToToolResult,
  commandString,
  disabledModules,
  createFileEditGate,
  createKindResolver,
  createRewriteEchoTracker,
  defaultHookLog,
  guardDecision,
  hasCommand,
  injectSessionId,
  isPtyTool,
  MAX_TRACKED_SESSIONS,
  moduleEnabled,
  readJsoncFile,
  stripJsonc,
  ptySubagentBlock,
  ptySubagentGuard,
  rememberAgent,
  resolveGlobalConfigPath,
  resolveRootSession,
  routeHookOutput,
  sessionEnvVars,
  type HookDecl,
} from "../on-hooks-utils"

const LOG = ".agents/logs/lint-k8s.log"

function hook(overrides: Partial<HookDecl> = {}): HookDecl {
  return { id: "lint-k8s", event: "file.edited", run: ["bash", "lint.sh"], ...overrides }
}

// Capture everything written to process.stderr while fn runs.
function captureStderr(fn: () => void): string[] {
  const writes: string[] = []
  const original = process.stderr.write.bind(process.stderr)
  process.stderr.write = ((chunk: unknown) => {
    writes.push(String(chunk))
    return true
  }) as typeof process.stderr.write
  try {
    fn()
  } finally {
    process.stderr.write = original
  }
  return writes
}

describe("routeHookOutput", () => {
  let root: string

  beforeEach(() => {
    root = mkdtempSync(join(tmpdir(), "on-hooks-test-"))
  })

  afterEach(() => {
    rmSync(root, { recursive: true, force: true })
  })

  test("writes non-empty stdout to the declared log file with timestamp and hook id", () => {
    routeHookOutput({ stdout: 'container "nginx" has memory limit 0\n', stderr: "" }, hook({ log: LOG }), root)

    const path = join(root, LOG)
    expect(existsSync(path)).toBe(true)
    const content = readFileSync(path, "utf8")
    expect(content).toMatch(/^\[\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z\] lint-k8s\n/)
    expect(content).toContain('container "nginx" has memory limit 0')
  })

  test("appends non-empty stderr to the log file labeled [stderr]", () => {
    routeHookOutput({ stdout: "ok\n", stderr: "warning: x\n" }, hook({ log: LOG }), root)

    const content = readFileSync(join(root, LOG), "utf8")
    expect(content).toContain("ok")
    expect(content).toContain("[stderr]\nwarning: x")
  })

  test("never emits hook output to process stderr (TUI leak regression)", () => {
    const writes = captureStderr(() => {
      routeHookOutput({ stdout: "violation\n", stderr: "warn\n" }, hook({ log: LOG }), root)
      routeHookOutput({ stdout: "noise\n", stderr: "" }, hook({}), root)
    })

    expect(writes).toEqual([])
  })

  test("routes stdout to the default hook log when no log file is declared", () => {
    routeHookOutput({ stdout: "violation\n", stderr: "" }, hook({}), root)

    const path = join(root, defaultHookLog())
    expect(existsSync(path)).toBe(true)
    const content = readFileSync(path, "utf8")
    expect(content).toContain("lint-k8s")
    expect(content).toContain("violation")
  })

  test("writes an ok marker for whitespace-only stdout and stderr (audit-57 §8)", () => {
    // Formatters are silent on success — the declared per-hook log must still
    // be created with an explicit marker so the hook's run is observable.
    routeHookOutput({ stdout: "   \n\t\n", stderr: "  \n" }, hook({ log: LOG }), root)

    const path = join(root, LOG)
    expect(existsSync(path)).toBe(true)
    const content = readFileSync(path, "utf8")
    expect(content).toContain("ok (no output)")
  })

  test("appends exit= on non-zero exit", () => {
    routeHookOutput({ stdout: "", stderr: "boom\n", exitCode: 3 }, hook({ log: LOG }), root)

    const content = readFileSync(join(root, LOG), "utf8")
    expect(content).toContain("[stderr]\nboom")
    expect(content).toContain("exit=3")
  })
})

// ── guardDecision (audit-31 §2: blocking guard fails closed) ────────────────

describe("guardDecision", () => {
  test("blocking guard with explicit blocked:true denies with the guard message", () => {
    const d = guardDecision({ stdout: '{"blocked":true,"message":"rm -rf is blocked"}', stderr: "", exitCode: 0 }, true)
    expect(d.blocked).toBe(true)
    expect(d.message).toBe("rm -rf is blocked")
  })

  test("blocking guard that allows emits no block", () => {
    const d = guardDecision({ stdout: '{"blocked":false}', stderr: "", exitCode: 0 }, true)
    expect(d.blocked).toBe(false)
  })

  test("blocking guard with non-zero exit denies (guard errored)", () => {
    const d = guardDecision({ stdout: "", stderr: "bun: command not found", exitCode: 127 }, true)
    expect(d.blocked).toBe(true)
    expect(d.message).toContain("guard temporarily unavailable")
  })

  test("blocking guard with unparseable output denies (fail closed)", () => {
    const d = guardDecision({ stdout: "not json at all", stderr: "", exitCode: 0 }, true)
    expect(d.blocked).toBe(true)
    expect(d.message).toContain("guard temporarily unavailable")
  })

  test("non-blocking hook with non-zero exit does not deny", () => {
    const d = guardDecision({ stdout: "", stderr: "boom", exitCode: 3 }, false)
    expect(d.blocked).toBe(false)
  })

  test("non-blocking hook with garbage output does not deny", () => {
    const d = guardDecision({ stdout: "noise", stderr: "", exitCode: 0 }, false)
    expect(d.blocked).toBe(false)
  })

  test("non-blocking hook with explicit blocked:true still denies", () => {
    const d = guardDecision({ stdout: '{"blocked":true,"message":"rule"}', stderr: "", exitCode: 0 }, false)
    expect(d.blocked).toBe(true)
  })
})

// ── resolveGlobalConfigPath (audit-32 FAIL: guards not enforced live) ────────
// The harness exports DEV_BOT_ROOT, not DEVBOT_ROOT; the plugin reads env
// DEVBOT_ROOT and got "" → --global-config "" → no guard rules. Resolution
// must prefer the plugin's own root (realpath, beside .devbot.global.jsonc),
// then fall back to env DEV_BOT_ROOT.

describe("resolveGlobalConfigPath", () => {
  let root: string

  beforeEach(() => {
    root = mkdtempSync(join(tmpdir(), "global-config-test-"))
  })

  afterEach(() => {
    rmSync(root, { recursive: true, force: true })
  })

  test("prefers .devbot.global.jsonc beside the plugin root", () => {
    writeFileSync(join(root, ".devbot.global.jsonc"), "{}")
    const result = resolveGlobalConfigPath(root, {})
    expect(result).toBe(join(root, ".devbot.global.jsonc"))
  })

  test("falls back to env DEV_BOT_ROOT when no config beside plugin root", () => {
    const envRoot = mkdtempSync(join(tmpdir(), "global-config-env-"))
    writeFileSync(join(envRoot, ".devbot.global.jsonc"), "{}")
    try {
      const result = resolveGlobalConfigPath(root, { DEV_BOT_ROOT: envRoot })
      expect(result).toBe(join(envRoot, ".devbot.global.jsonc"))
    } finally {
      rmSync(envRoot, { recursive: true, force: true })
    }
  })

  test("ignores env DEVBOT_ROOT (wrong spelling, never exported)", () => {
    const result = resolveGlobalConfigPath(root, { DEVBOT_ROOT: "/somewhere" })
    expect(result).toBe("")
  })

  test("returns empty string when no config and no env fallback", () => {
    const result = resolveGlobalConfigPath(root, {})
    expect(result).toBe("")
  })
})

// ── createFileEditGate (audit-32 FAIL: format-yml burst-edit race) ───────────
// Two file.edited events within ~1s spawned two concurrent format-hook runs;
// their read-modify-write interleaves corrupted the file. The gate serializes
// per file: one in-flight run at a time, and edits landing mid-run are
// coalesced into a single trailing re-run of the same stored run (which
// re-reads the file's latest content — exactly what a formatter needs).

describe("createFileEditGate", () => {
  test("never runs the same file concurrently; burst collapses to one trailing run", async () => {
    const gate = createFileEditGate()
    let started = 0
    let maxConcurrent = 0
    let inFlight = 0
    let release!: () => void
    const hold = new Promise<void>((res) => {
      release = res
    })

    const run = async () => {
      started++
      inFlight++
      maxConcurrent = Math.max(maxConcurrent, inFlight)
      await hold // hold every run open so bursts overlap the in-flight one
      inFlight--
    }

    // Burst of three edits while the first run is still in flight.
    gate("a.yml", run)
    gate("a.yml", run)
    gate("a.yml", run)

    await new Promise((r) => setTimeout(r, 5))
    expect(started).toBe(1) // only the first run started
    expect(maxConcurrent).toBe(1)

    release()
    await new Promise((r) => setTimeout(r, 10))
    // One trailing coalesced re-run — three edits do NOT become three runs.
    expect(started).toBe(2)
    expect(maxConcurrent).toBe(1)
  })

  test("a second edit after the run settled starts a fresh run", async () => {
    const gate = createFileEditGate()
    const runs: string[] = []
    let release!: () => void
    const hold = new Promise<void>((res) => {
      release = res
    })

    const run = async () => {
      runs.push("start")
      await hold
      runs.push("end")
    }

    gate("a.yml", run)
    release()
    await new Promise((r) => setTimeout(r, 5))

    // Run settled; a later event must start a new run, not be lost.
    gate("a.yml", run)
    release()
    await new Promise((r) => setTimeout(r, 5))

    expect(runs).toEqual(["start", "end", "start", "end"])
  })

  test("different files run independently", async () => {
    const gate = createFileEditGate()
    const order: string[] = []
    let releaseA!: () => void
    const holdA = new Promise<void>((res) => {
      releaseA = res
    })

    gate("a.yml", async () => {
      order.push("a-start")
      await holdA
      order.push("a-end")
    })
    gate("b.yml", async () => {
      order.push("b-done")
    })

    await new Promise((r) => setTimeout(r, 5))
    expect(order).toEqual(["a-start", "b-done"]) // b is not blocked by a
    releaseA()
    await new Promise((r) => setTimeout(r, 5))
    expect(order).toEqual(["a-start", "b-done", "a-end"])
  })

  test("a failing run does not wedge the file gate", async () => {
    const gate = createFileEditGate()
    let started = 0
    let release!: () => void
    const hold = new Promise<void>((res) => {
      release = res
    })

    const run = async () => {
      started++
      await hold
      throw new Error("hook boom")
    }

    gate("a.yml", run)
    gate("a.yml", run) // coalesced edit while the failing run is in flight
    release()
    await new Promise((r) => setTimeout(r, 10))

    // The dirty edit still gets its trailing run despite the failure.
    expect(started).toBe(2)
  })
})

// ── createRewriteEchoTracker (audit-37 §2: formatter ping-pong) ──────────────
// A format hook that rewrites a file triggers a second file.edited event from
// the watcher. Without suppression that echo re-runs every matching hook —
// lint-k8s double-fires and the formatter no-ops. The tracker recognizes the
// echo (same content signature as the adapter's last post-hook state, within a
// short window) so one user edit runs content hooks exactly once.

describe("createRewriteEchoTracker", () => {
  test("returns false when nothing was recorded for the file", () => {
    const tracker = createRewriteEchoTracker(2000)
    expect(tracker.isEcho("a.yml", "sig-A", 1000)).toBe(false)
  })

  test("a rewrite echo (same signature, within window) is detected once, then consumed", () => {
    const tracker = createRewriteEchoTracker(2000)
    tracker.record("a.yml", "sig-A", 1000)

    expect(tracker.isEcho("a.yml", "sig-A", 1100)).toBe(true)
    // Consumed — a second identical event is not suppressed again.
    expect(tracker.isEcho("a.yml", "sig-A", 1200)).toBe(false)
  })

  test("a real edit (different signature) is not an echo", () => {
    const tracker = createRewriteEchoTracker(2000)
    tracker.record("a.yml", "sig-A", 1000)

    expect(tracker.isEcho("a.yml", "sig-B", 1100)).toBe(false)
  })

  test("a stale rewrite beyond the window no longer suppresses an edit", () => {
    const tracker = createRewriteEchoTracker(2000)
    tracker.record("a.yml", "sig-A", 1000)

    expect(tracker.isEcho("a.yml", "sig-A", 5000)).toBe(false)
  })

  test("tracks files independently", () => {
    const tracker = createRewriteEchoTracker(2000)
    tracker.record("a.yml", "sig-A", 1000)

    expect(tracker.isEcho("b.yml", "sig-A", 1000)).toBe(false)
  })
})

// ── createKindResolver (audit-48 FAIL-1: format hooks fire on file create) ───
// opencode's write/edit/apply_patch tools publish file.edited AND a companion
// file.watcher.updated (event: "add" | "change"). The resolver pairs them so
// the adapter can tell a create from an edit: a file.edited is buffered until
// its companion watcher event arrives, then resolved with the real kind; if no
// watcher event arrives within the settle window it falls back to "change"
// (dispatch — backward compatible with opencode versions that publish only
// file.edited). The adapter skips content hooks that declare skipOnCreate for
// an "add" so a freshly-written file is never normalized before the agent's
// next edit — the stale-indentation splice corruption from audit-48.

describe("createKindResolver", () => {
  const wait = (ms: number) => new Promise((r) => setTimeout(r, ms))

  test("companion watcher 'add' resolves a pending file.edited as a create", async () => {
    const resolver = createKindResolver({ settleMs: 50 })
    const kinds: string[] = []
    resolver.onEdited("a.yml", (k) => kinds.push(k))
    await wait(5)
    expect(kinds).toEqual([]) // still waiting for the companion event
    resolver.onWatcher("a.yml", "add")
    await wait(5)
    expect(kinds).toEqual(["add"])
  })

  test("companion watcher 'change' resolves a pending file.edited as an edit", async () => {
    const resolver = createKindResolver({ settleMs: 50 })
    const kinds: string[] = []
    resolver.onEdited("a.yml", (k) => kinds.push(k))
    resolver.onWatcher("a.yml", "change")
    await wait(5)
    expect(kinds).toEqual(["change"])
  })

  test("no companion watcher within the settle window falls back to 'change' (dispatch)", async () => {
    const resolver = createKindResolver({ settleMs: 15 })
    const kinds: string[] = []
    resolver.onEdited("a.yml", (k) => kinds.push(k))
    await wait(40)
    expect(kinds).toEqual(["change"])
  })

  test("watcher event arriving before file.edited is remembered and consumed (out of order)", async () => {
    const resolver = createKindResolver({ settleMs: 50, rememberMs: 500 })
    const kinds: string[] = []
    resolver.onWatcher("a.yml", "add")
    resolver.onEdited("a.yml", (k) => kinds.push(k))
    await wait(5)
    expect(kinds).toEqual(["add"])
    // The remembered kind was consumed: a later file.edited with no new
    // watcher event must fall back to "change", not reuse the stale "add".
    resolver.onEdited("a.yml", (k) => kinds.push(k))
    await wait(70)
    expect(kinds).toEqual(["add", "change"])
  })

  test("a remembered kind expires after rememberMs", async () => {
    const resolver = createKindResolver({ settleMs: 15, rememberMs: 10 })
    const kinds: string[] = []
    resolver.onWatcher("a.yml", "add")
    await wait(30) // remembered kind expired
    resolver.onEdited("a.yml", (k) => kinds.push(k))
    await wait(40)
    expect(kinds).toEqual(["change"])
  })

  test("unlink cancels a pending file.edited without resolving it", async () => {
    const resolver = createKindResolver({ settleMs: 10 })
    const kinds: string[] = []
    resolver.onEdited("a.yml", (k) => kinds.push(k))
    resolver.onWatcher("a.yml", "unlink")
    await wait(30) // past the settle window — the cancelled timer must not fire
    expect(kinds).toEqual([])
  })

  test("a second file.edited while one is pending replaces the first (latest write wins)", async () => {
    const resolver = createKindResolver({ settleMs: 50 })
    const kinds: string[] = []
    resolver.onEdited("a.yml", (k) => kinds.push("first:" + k))
    resolver.onEdited("a.yml", (k) => kinds.push("second:" + k))
    resolver.onWatcher("a.yml", "change")
    await wait(5)
    expect(kinds).toEqual(["second:change"])
  })

  test("different files resolve independently", async () => {
    const resolver = createKindResolver({ settleMs: 50 })
    const kinds: string[] = []
    resolver.onEdited("a.yml", (k) => kinds.push("a:" + k))
    resolver.onEdited("b.yml", (k) => kinds.push("b:" + k))
    resolver.onWatcher("b.yml", "add")
    resolver.onWatcher("a.yml", "change")
    await wait(5)
    expect(kinds.sort()).toEqual(["a:change", "b:add"])
  })
})

// ── sessionEnvVars (grade-tools: name the session and the agent of a row) ───
// opencode does not export the session id to the AI's shell. The shell.env hook
// injects it so skills writing per-session artefacts can identify the session.
// The agent that wrote a row is recorded too, but the hook that can see it
// (chat.params) has no shell environment — so it is cached and read back here.

describe("sessionEnvVars", () => {
  test("maps a session id to the DEV_BOT_SESSION_ID env var", () => {
    expect(sessionEnvVars("ses_123")).toEqual({ DEV_BOT_SESSION_ID: "ses_123" })
  })

  test("returns an empty object when the session id is missing or blank", () => {
    expect(sessionEnvVars(undefined)).toEqual({})
    expect(sessionEnvVars("   ")).toEqual({})
  })
})

describe("rememberAgent", () => {
  test("injects the agent name beside the session id", () => {
    const cache = new Map<string, string>()
    rememberAgent("ses_1", "scout", cache)

    expect(sessionEnvVars("ses_1", cache)).toEqual({
      DEV_BOT_SESSION_ID: "ses_1",
      DEV_BOT_AGENT_NAME: "scout",
    })
  })

  test("omits the agent var for a session it has not seen", () => {
    expect(sessionEnvVars("ses_unseen", new Map())).toEqual({ DEV_BOT_SESSION_ID: "ses_unseen" })
  })

  test("ignores a blank agent name and a blank session id", () => {
    const cache = new Map<string, string>()
    rememberAgent("ses_2", "   ", cache)
    rememberAgent("   ", "scout", cache)

    expect(cache.size).toBe(0)
  })

  test("keeps the latest name when it sees the same session again", () => {
    const cache = new Map<string, string>()
    rememberAgent("ses_3", "po", cache)
    rememberAgent("ses_3", "architect", cache)

    expect(sessionEnvVars("ses_3", cache).DEV_BOT_AGENT_NAME).toBe("architect")
  })

  test("evicts the oldest session once the cache is full", () => {
    const cache = new Map<string, string>()
    for (let i = 0; i <= MAX_TRACKED_SESSIONS; i++) rememberAgent(`ses_fill_${i}`, "scout", cache)

    expect(cache.size).toBe(MAX_TRACKED_SESSIONS)
    expect(sessionEnvVars("ses_fill_0", cache).DEV_BOT_AGENT_NAME).toBeUndefined()
    expect(sessionEnvVars(`ses_fill_${MAX_TRACKED_SESSIONS}`, cache).DEV_BOT_AGENT_NAME).toBe(
      "scout",
    )
  })

  test("fills the module cache the adapter reads, so wiring needs no injection", () => {
    // The one test that exercises the default cache, so its session id must stay
    // unique across the file — module state outlives a single test.
    rememberAgent("ses_adapter_wiring_default", "developer")

    expect(sessionEnvVars("ses_adapter_wiring_default")).toEqual({
      DEV_BOT_SESSION_ID: "ses_adapter_wiring_default",
      DEV_BOT_AGENT_NAME: "developer",
    })
  })

  test("an injected cache never reads or writes the module cache", () => {
    const cache = new Map<string, string>()
    rememberAgent("ses_isolated", "scout", cache)

    // Written to the injected map, so the default cache must not have seen it…
    expect(sessionEnvVars("ses_isolated")).toEqual({ DEV_BOT_SESSION_ID: "ses_isolated" })
    // …while reading through the injected map still finds it.
    expect(sessionEnvVars("ses_isolated", cache).DEV_BOT_AGENT_NAME).toBe("scout")
  })
})

// ── resolveRootSession (a subagent's shell belongs to the top-level session) ─
// Ownership labels (throwaway containers) name the session wrap-up runs in, so
// a child session's shell call must resolve up its parentID chain. A failed
// lookup never widens ownership past the caller.

describe("resolveRootSession", () => {
  const sessions: Record<string, { parentID?: string | null } | undefined> = {
    ses_root: { parentID: null },
    ses_child: { parentID: "ses_mid" },
    ses_mid: { parentID: "ses_root" },
  }
  const getSession = async (id: string) => sessions[id]

  test("resolves a child session to the top-level session", async () => {
    expect(await resolveRootSession(getSession, "ses_child", new Map())).toBe("ses_root")
  })

  test("returns the caller's own id for a top-level session", async () => {
    expect(await resolveRootSession(getSession, "ses_root", new Map())).toBe("ses_root")
  })

  test("returns an empty string for a missing session id", async () => {
    expect(await resolveRootSession(getSession, undefined, new Map())).toBe("")
    expect(await resolveRootSession(getSession, "  ", new Map())).toBe("")
  })

  test("falls back to the caller when the lookup fails, never widening ownership", async () => {
    const failing = async () => {
      throw new Error("session store unavailable")
    }
    expect(await resolveRootSession(failing, "ses_child", new Map())).toBe("ses_child")
  })

  test("stops when the store answers nothing rather than assuming a root", async () => {
    expect(await resolveRootSession(async () => undefined, "ses_child", new Map())).toBe("ses_child")
  })

  test("falls back to the caller when the chain fails part-way", async () => {
    const partial = async (id: string) => {
      if (id === "ses_child") return sessions[id]
      throw new Error("session store went away")
    }
    // The parent it saw is not proven to be a root, so it must not be returned.
    expect(await resolveRootSession(partial, "ses_child", new Map())).toBe("ses_child")
  })

  test("falls back to the caller on a cycle or the depth bound", async () => {
    const cyclic = async (id: string) => ({ parentID: id === "ses_a" ? "ses_b" : "ses_a" })
    expect(await resolveRootSession(cyclic, "ses_a", new Map())).toBe("ses_a")
    const deep = async (id: string) => ({ parentID: `${id}_parent` })
    expect(await resolveRootSession(deep, "ses_child", new Map(), 3)).toBe("ses_child")
  })

  test("does not cache a failed lookup, so a later call finds the root", async () => {
    const cache = new Map<string, string>()
    let fail = true
    const flaky = async (id: string) => {
      if (fail) throw new Error("session store unavailable")
      return sessions[id]
    }
    expect(await resolveRootSession(flaky, "ses_child", cache)).toBe("ses_child")
    fail = false
    expect(await resolveRootSession(flaky, "ses_child", cache)).toBe("ses_root")
  })

  test("caches the answer per session id so a shell call looks up once", async () => {
    const cache = new Map<string, string>()
    let calls = 0
    const counted = async (id: string) => {
      calls += 1
      return sessions[id]
    }
    await resolveRootSession(counted, "ses_child", cache)
    const first = calls
    expect(await resolveRootSession(counted, "ses_child", cache)).toBe("ses_root")
    expect(calls).toBe(first)
  })
})

// ── commandString (guards must see the whole command on every shell channel) ─
// The bash tool passes one `command` string; a PTY is two tools with different
// shapes — `pty_spawn(command, args[])` and `pty_write(data)`. The guard hook
// feeds this normalised string to the rules engine, so a command must not slip
// past the guards just because it was launched through a PTY.

describe("commandString", () => {
  test("bash uses the command argument", () => {
    expect(commandString("bash", { command: "git status" })).toBe("git status")
  })

  test("pty_spawn joins the executable with its argument array", () => {
    expect(commandString("pty_spawn", { command: "make", args: ["test"] })).toBe("make test")
  })

  test("pty_spawn handles a missing or empty args array", () => {
    expect(commandString("pty_spawn", { command: "git" })).toBe("git")
    expect(commandString("pty_spawn", { command: "git", args: [] })).toBe("git")
  })

  test("pty_write guards the interactive input channel", () => {
    expect(commandString("pty_write", { data: "rm -rf /tmp/x" })).toBe("rm -rf /tmp/x")
  })

  test("missing values normalise to empty, never the string 'undefined'", () => {
    expect(commandString("pty_spawn", {})).toBe("")
    expect(commandString("bash", undefined)).toBe("")
    expect(commandString("pty_write", {})).toBe("")
  })
})

// ── hasCommand (an empty command has nothing for the guards to evaluate) ────
// The guards tool exits non-zero on an empty --command, and a blocking guard
// maps that to "blocked". Without this predicate an empty pty_write — a no-op —
// surfaced as "guard temporarily unavailable".

describe("hasCommand", () => {
  test("accepts a real command", () => {
    expect(hasCommand("git status")).toBe(true)
  })

  test("rejects empty and whitespace-only commands", () => {
    expect(hasCommand("")).toBe(false)
    expect(hasCommand("   ")).toBe(false)
    expect(hasCommand("\n")).toBe(false)
  })

  test("an empty pty_write normalises to no command at all", () => {
    expect(hasCommand(commandString("pty_write", { data: "" }))).toBe(false)
  })
})

// ── ptySubagentBlock (subagents must not use the PTY) ───────────────────────
// A `task` subagent runs in a child session, and `task` returns the moment that
// subagent's turn ends. A notifyOnExit PTY resumes the child session later, but
// its continuation is never surfaced to the parent — the orchestrator waits
// forever on a task that already "completed". The whole pty_* family is therefore
// blocked in child sessions (parentID set); the top-level session is unaffected.

describe("isPtyTool", () => {
  test("recognises the pty_* family, case-insensitively", () => {
    for (const tool of ["pty_spawn", "pty_write", "pty_read", "pty_list", "pty_kill"]) {
      expect(isPtyTool(tool)).toBe(true)
    }
    expect(isPtyTool("PTY_SPAWN")).toBe(true)
  })

  test("does not match other tools", () => {
    expect(isPtyTool("bash")).toBe(false)
    expect(isPtyTool("read")).toBe(false)
    expect(isPtyTool("")).toBe(false)
  })
})

describe("ptySubagentBlock", () => {
  test("blocks every pty_* tool in a child session", () => {
    for (const tool of ["pty_spawn", "pty_write", "pty_read", "pty_list", "pty_kill"]) {
      expect(ptySubagentBlock(tool, { parentID: "ses_parent" })).toBeTruthy()
    }
  })

  test("allows pty_* in a top-level session (no parent)", () => {
    expect(ptySubagentBlock("pty_spawn", {})).toBeNull()
    expect(ptySubagentBlock("pty_spawn", null)).toBeNull()
    expect(ptySubagentBlock("pty_spawn", undefined)).toBeNull()
  })

  test("never blocks a non-PTY tool, even in a child session", () => {
    expect(ptySubagentBlock("bash", { parentID: "ses_parent" })).toBeNull()
    expect(ptySubagentBlock("read", { parentID: "ses_parent" })).toBeNull()
  })
})

describe("ptySubagentGuard", () => {
  test("blocks a PTY tool when session.get reports a parent", async () => {
    const client = { session: { get: async () => ({ data: { id: "ses_c", parentID: "ses_p" } }) } }
    expect(await ptySubagentGuard(client, "pty_spawn", "ses_c")).toBeTruthy()
  })

  test("allows a PTY tool in a top-level session", async () => {
    const client = { session: { get: async () => ({ data: { id: "ses_top" } }) } }
    expect(await ptySubagentGuard(client, "pty_spawn", "ses_top")).toBeNull()
  })

  test("fails open when the session lookup throws", async () => {
    const client = {
      session: {
        get: async () => {
          throw new Error("boom")
        },
      },
    }
    expect(await ptySubagentGuard(client, "pty_spawn", "ses_c")).toBeNull()
  })

  test("never calls the client for a non-PTY tool", async () => {
    let calls = 0
    const client = {
      session: {
        get: async () => {
          calls++
          return { data: { parentID: "ses_p" } }
        },
      },
    }
    expect(await ptySubagentGuard(client, "bash", "ses_c")).toBeNull()
    expect(calls).toBe(0)
  })
})

// ── injectSessionId (session-usage: name the calling session) ────────────────
// The MCP server process is shared by every session in one opencode instance,
// so a tool cannot tell which session called it. The before hook sees the
// caller's session id and hands it to the tool explicitly.

describe("injectSessionId", () => {
  test("appends the calling session to the tool args", () => {
    const args: { args?: string[] } = { args: [] }

    expect(injectSessionId("devbot-tools_session-usage", "ses_1", args)).toBe(true)
    expect(args.args).toEqual(["--session", "ses_1"])
  })

  test("leaves another tool untouched", () => {
    const args: { args?: string[] } = { args: [] }

    expect(injectSessionId("devbot-tools_git-report", "ses_3", args)).toBe(false)
    expect(args.args).toEqual([])
  })

  test("replaces a caller-supplied --session in either form", () => {
    const spaced: { args?: string[] } = { args: ["--json", "--session", "ses_other"] }
    const inline: { args?: string[] } = { args: ["--json", "--session=ses_other"] }

    expect(injectSessionId("devbot-tools_session-usage", "ses_4", spaced)).toBe(true)
    expect(injectSessionId("devbot-tools_session-usage", "ses_4", inline)).toBe(true)
    expect(spaced.args).toEqual(["--json", "--session", "ses_4"])
    expect(inline.args).toEqual(["--json", "--session", "ses_4"])
  })

  test("ignores a missing or blank session id", () => {
    const args: { args?: string[] } = { args: [] }

    expect(injectSessionId("devbot-tools_session-usage", undefined, args)).toBe(false)
    expect(injectSessionId("devbot-tools_session-usage", "  ", args)).toBe(false)
    expect(args.args).toEqual([])
  })
})

describe("stripJsonc", () => {
  test("drops comments and trailing commas", () => {
    const text = `{
      // a note
      "modules": { "graphify": false, /* off */ },
    }`
    expect(JSON.parse(stripJsonc(text))).toEqual({ modules: { graphify: false } })
  })

  test("leaves string contents untouched", () => {
    const text = '{"url": "http://x//y", "note": "a, }", }'
    expect(JSON.parse(stripJsonc(text))).toEqual({ url: "http://x//y", note: "a, }" })
  })

  test("a BOM-prefixed config still yields its modules map", () => {
    const dir = mkdtempSync(join(tmpdir(), "bom-"))
    try {
      const path = join(dir, ".devbot.project.jsonc")
      writeFileSync(path, "\uFEFF" + '{"modules": {"graphify": false}}')
      expect(readJsoncFile(path)).toEqual({ modules: { graphify: false } })
    } finally {
      rmSync(dir, { recursive: true, force: true })
    }
  })
})

describe("moduleEnabled", () => {
  let tmp: string
  let devbot: string
  let project: string

  beforeEach(() => {
    tmp = mkdtempSync(join(tmpdir(), "mods-"))
    devbot = join(tmp, "devbot")
    project = join(tmp, "proj")
    for (const dir of [devbot, project]) {
      rmSync(dir, { recursive: true, force: true })
      mkdirSync(dir, { recursive: true })
    }
  })

  afterEach(() => rmSync(tmp, { recursive: true, force: true }))

  const writeGlobal = (body: string) => writeFileSync(join(devbot, ".devbot.global.jsonc"), body)
  const writeProject = (body: string) => writeFileSync(join(project, ".devbot.project.jsonc"), body)

  test("absent everywhere means enabled", () => {
    expect(moduleEnabled("graphify", project, devbot, {})).toBe(true)
  })

  test("global false disables a project that does not mention it", () => {
    writeGlobal('{"modules": {"graphify": false}}')
    expect(moduleEnabled("graphify", project, devbot, {})).toBe(false)
  })

  test("the project wins over the global config", () => {
    writeGlobal('{"modules": {"graphify": false}}')
    writeProject('{"modules": {"graphify": true}}')
    expect(moduleEnabled("graphify", project, devbot, {})).toBe(true)
  })

  test("a malformed config falls through to the next source", () => {
    writeProject('{"modules": {"graphify": false')
    writeGlobal('{"modules": {"graphify": false}}')
    expect(moduleEnabled("graphify", project, devbot, {})).toBe(false)
  })

  test("an unrelated module stays enabled", () => {
    writeProject('{"modules": {"graphify": false}}')
    expect(moduleEnabled("format-md", project, devbot, {})).toBe(true)
  })
})

describe("disabledModules", () => {
  test("a project path with shell syntax is not evaluated", () => {
    const tmp = mkdtempSync(join(tmpdir(), "inj-"))
    const marker = join(tmp, "pwned")
    try {
      const devbot = join(tmp, "devbot")
      mkdirSync(join(devbot, "src", "agentic", "graphify"), { recursive: true })
      writeFileSync(
        join(devbot, "src", "agentic", "graphify", "hooks.json"),
        '{"hooks": []}',
      )
      // No functions.sh, so this exercises the resolver path's argv handling
      // and the local fallback — the marker must never be created.
      const hostile = join(tmp, `x$(touch ${marker})y`)
      mkdirSync(hostile, { recursive: true })
      const result = disabledModules(hostile, devbot)
      expect(existsSync(marker)).toBe(false)
      expect(result instanceof Set).toBe(true)
    } finally {
      rmSync(tmp, { recursive: true, force: true })
    }
  })

  test("a disabled module is reported", () => {
    const tmp = mkdtempSync(join(tmpdir(), "mods-"))
    try {
      const devbot = join(tmp, "devbot")
      const project = join(tmp, "proj")
      mkdirSync(join(devbot, "src", "agentic", "graphify"), { recursive: true })
      mkdirSync(project, { recursive: true })
      writeFileSync(join(devbot, ".devbot.global.jsonc"), '{"modules": {}}')
      writeFileSync(join(project, ".devbot.project.jsonc"), '{"modules": {"graphify": false}}')
      expect(disabledModules(project, devbot).has("graphify")).toBe(true)
    } finally {
      rmSync(tmp, { recursive: true, force: true })
    }
  })
})

// ── surface: "tool-result" ───────────────────────────────────────────────────
// A hook that declares `surface` has its stdout folded into the tool result of
// the edit that triggered it, so the finding reaches the model in the same turn
// instead of only reaching a log file. The append must tolerate every result
// shape the two hosts use, and must never throw inside a tool hook.

describe("appendToToolResult", () => {
  test("appends to a string result body", () => {
    const out: any = { output: "edited 3 lines" }
    expect(appendToToolResult(out, "line 4: [gradient-text] bg-clip-text")).toBe(true)
    expect(out.output).toBe("edited 3 lines\n\nline 4: [gradient-text] bg-clip-text")
  })

  test("appends a text part to an array-content result", () => {
    const out: any = { content: [{ type: "text", text: "edited" }] }
    expect(appendToToolResult(out, "finding")).toBe(true)
    expect(out.content).toHaveLength(2)
    expect(out.content[1]).toEqual({ type: "text", text: "finding" })
  })

  test("appends to a string-content result", () => {
    const out: any = { content: "edited" }
    expect(appendToToolResult(out, "finding")).toBe(true)
    expect(out.content).toBe("edited\n\nfinding")
  })

  test("returns false on a shape with no text field", () => {
    expect(appendToToolResult({}, "finding")).toBe(false)
    expect(appendToToolResult(undefined, "finding")).toBe(false)
  })

  test("empty or whitespace findings are a no-op", () => {
    const out: any = { output: "edited" }
    expect(appendToToolResult(out, "   \n ")).toBe(false)
    expect(out.output).toBe("edited")
  })
})
