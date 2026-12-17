// src/harnesses/opencode/hooks/on-hooks.ts
// Generic harness adapter: reads every module's `hooks.json` manifest and wires
// its declared hooks into opencode's plugin API. Business logic stays in each
// module's `tools/` entry; this adapter maps events → commands (or delegates
// `plugin:` hooks).
//
// IMPORTANT: this module must export ONLY the OnHooks plugin factory. opencode
// invokes every function export of a registered plugin as a plugin factory, so
// any helper export crashes or corrupts the plugin — helpers live in the
// sibling ../on-hooks-utils.ts (outside hooks/, so the harness init never
// registers it as a plugin).

import type { Plugin } from "@opencode-ai/plugin"
import { readFileSync, readdirSync, existsSync } from "fs"
import { createHash } from "crypto"
import { join } from "path"
import { execSync } from "child_process"
import { createLogger } from "../../../_shared/logger.ts"
import { appendToToolResult, commandString, createFileEditGate, createKindResolver, createRewriteEchoTracker, defaultHookLog, guardDecision, hasCommand, disabledModules, injectSessionId, ptySubagentGuard, rememberAgent, resolveGlobalConfigPath, resolveRootSession, routeHookOutput, sessionEnvVars, ROOT_SESSION_ID_ENV, type HookDecl } from "../on-hooks-utils"

const DEV_BOT_ROOT = join(import.meta.dir, "../../../..") // repo root

function loadManifests(projectRoot: string): { moduleDir: string; hooks: HookDecl[] }[] {
  const base = join(DEV_BOT_ROOT, "src", "agentic")
  if (!existsSync(base)) return []
  const disabled = disabledModules(projectRoot, DEV_BOT_ROOT)
  const out: { moduleDir: string; hooks: HookDecl[] }[] = []
  for (const dir of readdirSync(base)) {
    const manifest = join(base, dir, "hooks.json")
    if (!existsSync(manifest)) continue
    // A module disabled for this project must not run its hooks. Enablement
    // gated only the MCP registration, so `graphify` kept firing a no-op
    // session update in projects where it is switched off.
    if (disabled.has(dir)) continue
    try {
      const parsed = JSON.parse(readFileSync(manifest, "utf8"))
      if (Array.isArray(parsed?.hooks)) out.push({ moduleDir: join(base, dir), hooks: parsed.hooks })
    } catch {
      // Skip malformed manifest.
    }
  }
  return out
}

function resolve(run: string[], ctx: Record<string, string>): string[] {
  return run.map((part) => part.replace(/\{(\w[\w-]*)\}/g, (_, key: string) => ctx[key] ?? ""))
}

async function runCommand(cmd: string[], cwd: string): Promise<{ stdout: string; stderr: string; exitCode: number }> {
  const proc = Bun.spawn(cmd, { cwd, stdout: "pipe", stderr: "pipe" })
  // Drain both streams concurrently — an undrained stderr pipe fills up and
  // blocks the child hook once the buffer exceeds ~64KB.
  const [stdout, stderr] = await Promise.all([
    new Response(proc.stdout).text(),
    new Response(proc.stderr).text(),
  ])
  const exitCode = await proc.exited
  return { stdout, stderr, exitCode }
}

// (appendLog, defaultHookLog and routeHookOutput live in ../on-hooks-utils.ts
// — see the header note about why this module cannot export them.)

export const OnHooks: Plugin = async ({ directory, worktree, project, client }) => {
  const root = worktree || project?.worktree || directory
  const logger = createLogger({
    module: "hooks",
    // audit-24 NOTE-2: route logger output to the hooks log file so hook
    // failures are captured even when plugin stderr is not.
    logFile: join(root, defaultHookLog()),
  })
  const manifests = loadManifests(root)
  // Per-file gate for file.edited hooks (audit-32: burst-edit race).
  const fileEditGate = createFileEditGate()
  // Rewrite-echo suppression (audit-37 §2: formatter ping-pong).
  const rewriteEcho = createRewriteEchoTracker()
  // Create-vs-edit classification (audit-48 FAIL-1: format-on-create corrupts).
  const kindResolver = createKindResolver()
  // audit-56 FAIL: two rapid edits while a format hook is active could drop
  // the second edit — a format run that read the file between the two tool
  // applications rewrote stale (pre-B) content over edit B. Debounce the
  // dispatch so an edit burst quiesces before any rewrite hook reads the file.
  const EDIT_DEBOUNCE_MS = 400
  const debounceTimers = new Map<string, ReturnType<typeof setTimeout>>()

  // Content signature of a file — the echo of a hook's own rewrite has the
  // same signature as the state recorded after dispatch; a real edit differs.
  function contentSig(file: string): string {
    try {
      return createHash("sha1").update(readFileSync(file)).digest("hex")
    } catch {
      return ""
    }
  }

  // Plugin-type hooks declared in module manifests: import each factory and
  // merge the handlers it returns into this adapter's dispatch. This is how
  // client-using hooks (auto-recover prompt injection, the stall watchdog)
  // stay module-owned while being wired for the opencode harness.
  const pluginHandlers: Record<string, Array<(input: any, output?: any) => Promise<void>>> = {}
  for (const { moduleDir, hooks } of manifests) {
    for (const hook of hooks) {
      if (!hook.plugin) continue
      const pluginPath = resolve([hook.plugin], { module: moduleDir })[0]
      const abs = pluginPath.startsWith("/") ? pluginPath : join(DEV_BOT_ROOT, pluginPath)
      try {
        const mod = await import(abs)
        const factory = mod?.default
        if (typeof factory !== "function") {
          logger.debug(`plugin hook ${hook.id}: no default export at ${abs}`)
          continue
        }
        const handlers = await factory({ directory, worktree, project, client })
        if (!handlers) continue
        for (const [eventName, fn] of Object.entries(handlers)) {
          if (typeof fn !== "function") continue
          ;(pluginHandlers[eventName] ??= []).push(fn as any)
        }
        logger.info(`loaded plugin hook ${hook.id} from ${abs}`)
      } catch (e) {
        logger.debug(`plugin hook ${hook.id} failed to load: ${e instanceof Error ? e.message : String(e)}`)
      }
    }
  }

  // The paths a v1 write call targets. `edit`/`write` carry one path scalar;
  // `patch`/`apply_patch` carry their targets inside the patch body, so a
  // scalar-only read would return nothing and the surface hook would never run
  // for the very tools that can touch several files (the v2 adapter parses the
  // same headers).
  function toolFileTargets(tool: string, args: any): string[] {
    if (!["edit", "write", "apply_patch", "patch"].includes(tool)) return []
    const absolute = (file: string) => (file.startsWith("/") ? file : join(root, file))
    if (tool === "patch" || tool === "apply_patch") {
      const text = String(args?.patchText ?? "")
      const files: string[] = []
      for (const line of text.split("\n")) {
        const match = /^\*\*\* (?:Update|Add|Delete) File: (.+)$/.exec(line.trim())
        if (match) files.push(absolute(match[1].trim()))
      }
      return files
    }
    const raw = args?.filePath ?? args?.file_path ?? args?.path ?? args?.file
    if (typeof raw !== "string" || !raw) return []
    return [absolute(raw)]
  }

  // Run the `surface` file hooks inline and fold their findings into the tool
  // result, so the agent reads them in the same turn instead of finding them in
  // a log later. Both the log entry and the append are kept: the log is the
  // audit trail, the append is what changes behaviour.
  async function surfaceFindings(tool: string, args: any, output: any): Promise<void> {
    const files = toolFileTargets(tool, args)
    if (files.length === 0) return
    for (const { moduleDir, hooks } of manifests) {
      for (const hook of hooks) {
        if (!hook.surface || hook.event !== "file.edited" || !hook.run) continue
        const re = hook.match?.file
        // Every matching target: a patch can edit several files, and each is an
        // edit the agent made.
        const matched = re ? files.filter((candidate) => new RegExp(re).test(candidate)) : files
        for (const file of matched) {
          const cmd = resolve(hook.run, { module: moduleDir, worktree: root, file })
          let out: { stdout: string; stderr: string; exitCode?: number }
          try {
            out = await runCommand(cmd, root)
          } catch (e) {
            logger.debug(`${hook.id} surface hook failed: ${e instanceof Error ? e.message : String(e)}`)
            continue
          }
          routeHookOutput(out, hook, root)
          if (hook.surface === "tool-result" && out.stdout.trim()) {
            if (!appendToToolResult(output, out.stdout)) {
              logger.debug(`${hook.id}: tool result shape carried no text field — findings are in the log only`)
            }
          }
        }
      }
    }
  }

  // Non-blocking event dispatch (file.edited, session.*).
  async function dispatch(eventName: string, matchFile: string | undefined, ctx: Record<string, string>, opts: { create?: boolean } = {}) {
    for (const { moduleDir, hooks } of manifests) {
      for (const hook of hooks) {
        if (hook.event !== eventName || !hook.run) continue
        // A surface hook is driven from tool.execute.after, where the tool
        // result is still mutable; running it here as well would run the
        // command twice per edit and log it twice.
        if (hook.surface) continue
        // audit-48 FAIL-1: a rewrite hook (formatter) must not run on the
        // file.edited of a file *create* — normalizing the file before the
        // agent's next edit makes opencode's fuzzy edit tool splice
        // stale-indentation hunks into it. Read-only hooks opt in to creates
        // by leaving skipOnCreate unset.
        if (opts.create && hook.skipOnCreate) continue
        const re = hook.match?.file
        if (re && matchFile !== undefined && !new RegExp(re).test(matchFile)) continue
        const contentRe = hook.match?.content
        if (contentRe && matchFile !== undefined) {
          try {
            const head = readFileSync(matchFile, "utf-8").slice(0, 4096)
            if (!new RegExp(contentRe).test(head)) continue
          } catch {
            continue
          }
        }
        const cmd = resolve(hook.run, { module: moduleDir, worktree: root, ...ctx })
        try {
          const out = await runCommand(cmd, root)
          routeHookOutput(out, hook, root)
        } catch (e) {
          logger.debug(`${hook.id} hook failed: ${e instanceof Error ? e.message : String(e)}`)
        }
      }
    }
  }

  return {
    event: async ({ event }: { event: any }) => {
      for (const fn of pluginHandlers.event ?? []) await fn({ event })
      const type = event?.type
      if (type === "file.edited") {
        const file: string = (event as any).properties?.file ?? ""
        if (file) {
          const sig = contentSig(file)
          if (rewriteEcho.isEcho(file, sig)) {
            // audit-37 §2: the watcher echo of a rewrite our own hooks just
            // performed (e.g. format-yml normalizing the file) — content is
            // unchanged since the hook wrote it, so re-dispatching would run
            // every matching hook again (lint-k8s double-fire, format no-op).
            // Drop the echo so one user edit runs content hooks exactly once.
            return
          }
          // audit-48 FAIL-1: file.edited carries no create-vs-edit flag — the
          // companion file.watcher.updated does. Buffer until it arrives (or a
          // settle timeout defaults to "change") so skipOnCreate hooks can
          // avoid normalizing a freshly-written file (see dispatch()).
          kindResolver.onEdited(file, (kind) => {
            // audit-56 FAIL: debounce the dispatch — a burst of rapid edits
            // resets the timer so a single run happens after the burst has
            // quiesced, never between two tool applications.
            const existing = debounceTimers.get(file)
            if (existing !== undefined) clearTimeout(existing)
            debounceTimers.set(
              file,
              setTimeout(() => {
                debounceTimers.delete(file)
                // audit-32 FAIL: format-yml burst race — two file.edited events
                // within ~1s ran two concurrent format hooks whose read-modify-write
                // interleaves corrupted the file. Serialize + coalesce per file: a
                // burst collapses into one in-flight run plus one trailing re-run.
                fileEditGate(file, async () => {
                  const before = contentSig(file)
                  await dispatch("file.edited", file, { file }, { create: kind === "add" })
                  const after = contentSig(file)
                  // audit-51 §2: a rewrite hook (e.g. format normalization) changed
                  // the file between two user edits — opencode's fuzzy edit tool can
                  // splice a stale-indentation oldString into the normalized content.
                  // Surface the rewrite so the agent re-reads before its next edit
                  // and so audits can trace the sequence in hooks.log.
                  if (before && after && before !== after && kind !== "add") {
                    logger.info(`file.edited hooks rewrote ${file} (format normalization?) — re-read the file before your next edit`)
                  }
                  // Record the post-hook content so the echo of a rewrite the hooks
                  // just performed is recognized (and dropped) above.
                  rewriteEcho.record(file, after)
                })
              }, EDIT_DEBOUNCE_MS),
            )
          })
        }
      } else if (type === "file.watcher.updated") {
        // Companion of the tool-published file.edited (and of external
        // changes). Only consumed here to classify creates vs edits.
        const file: string = (event as any).properties?.file ?? ""
        const kind: string = (event as any).properties?.event ?? ""
        if (file && (kind === "add" || kind === "change" || kind === "unlink")) {
          kindResolver.onWatcher(file, kind)
        }
      } else if (type === "session.created") {
        await dispatch("session.created", undefined, {})
      } else if (type === "session.idle") {
        const id = event?.properties?.sessionID || event?.properties?.info?.id || event?.properties?.id || ""
        await dispatch("session.idle", undefined, { "session-id": id })
      } else if (type === "session.error") {
        const id = event?.properties?.sessionID || event?.properties?.info?.id || event?.properties?.id || ""
        const err = event?.properties?.error?.message || event?.properties?.error?.data?.message || event?.properties?.message || ""
        await dispatch("session.error", undefined, { "session-id": id, error: err })
      }
    },

    "tool.execute.before": async (input: any, output: any) => {
      for (const fn of pluginHandlers["tool.execute.before"] ?? []) await fn(input, output)
      const tool = String(input?.tool ?? "").toLowerCase()
      // Name the caller for tools that read the session's own state — the MCP
      // server's process cannot know which session invoked it.
      injectSessionId(tool, input?.sessionID, output?.args ?? input?.args)
      // PTYs are top-level only: a `task` subagent's child session cannot surface
      // a PTY's exit notification, so a notifyOnExit PTY there hangs the task
      // (see ptySubagentGuard). Fails open on a lookup error.
      const ptyReason = await ptySubagentGuard(client, tool, input?.sessionID)
      if (ptyReason) throw new Error(`[pty-subagent] ${ptyReason}`)
      // Every shell channel must reach the guards — bash, and the two PTY tools
      // that carry an invocation (see commandString).
      const command = commandString(tool, output?.args ?? input?.args)
      // Nothing to evaluate — the guards tool would exit non-zero on an empty
      // command, which a blocking guard reads as "blocked".
      if (!hasCommand(command)) return
      for (const { moduleDir, hooks } of manifests) {
        for (const hook of hooks) {
          if (hook.event !== "command.before" || !hook.run) continue
          if (hook.match?.tool && !hook.match.tool.includes(tool)) continue

          // audit-32 FAIL: guards silently disabled — env is DEV_BOT_ROOT, not
          // DEVBOT_ROOT. Resolve from the plugin's own root (realpath, already
          // used for manifest loading above) so guards run with rules.
          const globalConfig = resolveGlobalConfigPath(DEV_BOT_ROOT, process.env)
          const projectConfig = join(root, ".devbot.project.jsonc")
          const cmd = resolve(hook.run, {
            module: moduleDir,
            worktree: root,
            command,
            "global-config": globalConfig,
            "project-config": projectConfig,
          })
          try {
            const out = await runCommand(cmd, root)
            const decision = guardDecision(out, hook.blocking)
            if (decision.blocked) {
              throw new Error(`[${hook.id}] Command blocked: ${decision.message}`)
            }
          } catch (e) {
            if (e instanceof Error && e.message.startsWith(`[${hook.id}]`)) throw e
            // The guard tool failed to execute (missing interpreter/script).
            // A blocking guard that cannot run must fail CLOSED, not silently
            // let the command through (audit-31 §2) — opencode treats an
            // exception from tool.execute.before as a block.
            if (hook.blocking) {
              throw new Error(`[${hook.id}] Command blocked: guard temporarily unavailable (failed to execute)`)
            }
            logger.debug(`${hook.id} hook failed: ${e instanceof Error ? e.message : String(e)}`)
          }
        }
      }
    },

    "tool.execute.after": async (input: any, output: any) => {
      for (const fn of pluginHandlers["tool.execute.after"] ?? []) await fn(input, output)
      const tool = String(input?.tool ?? "").toLowerCase()
      // Surface hooks run here, on the tool call itself, because this is the
      // only point where the result the agent is about to read can still be
      // changed (the debounced file.edited dispatch fires after the return).
      // A failed write must not trigger them: the file on disk is unchanged, so
      // the detector would report on content the agent never wrote (the v2
      // adapter skips the same case on event.status === "error").
      const failed = Boolean(output?.error ?? output?.metadata?.error)
      if (!failed) await surfaceFindings(tool, input?.args, output)
      if (tool !== "bash" && tool !== "shell") return
      const command = String(input?.args?.command ?? "")

      // Fire only on successful commands.
      const ec = output?.metadata?.exitCode
      if (typeof ec === "number" && ec !== 0) return
      const outStr = String(output?.output ?? "")
      if (/fatal:/i.test(outStr) || /Aborting/i.test(outStr)) return

      let hash = ""
      try {
        hash = execSync('git log -1 --format="%H"', { cwd: root, encoding: "utf8", timeout: 5000 }).trim()
      } catch {
        // No commit hash available.
      }

      for (const { moduleDir, hooks } of manifests) {
        for (const hook of hooks) {
          if (hook.event !== "command.after" || !hook.run) continue
          if (hook.match?.command && !new RegExp(hook.match.command).test(command)) continue
          const cmd = resolve(hook.run, { module: moduleDir, worktree: root, command, hash })
          try {
            const out = await runCommand(cmd, root)
            // Route output like dispatch() does — a command.after hook that
            // declares a "log" field must not have its output silently
            // discarded (mirrors the claudecode post-bash fix, audit-31 §5).
            routeHookOutput(out, hook, root)
          } catch (e) {
            logger.debug(`${hook.id} hook failed: ${e instanceof Error ? e.message : String(e)}`)
          }
        }
      }
    },

    // chat.params carries the running agent as a required field and has no shell
    // environment to write to — so stash the name for shell.env to attach to
    // that session's bash calls.
    "chat.params": async (input: any) => {
      rememberAgent(input?.sessionID, input?.agent)
    },

    "shell.env": async (input: any, output: any) => {
      Object.assign(output.env, sessionEnvVars(input?.sessionID))
      const root = await resolveRootSession(
        async (id: string) => (await client?.session?.get?.({ path: { id } }))?.data,
        input?.sessionID,
      )
      if (root) output.env[ROOT_SESSION_ID_ENV] = root
    },
  }
}
