// Behaviour tests for the wait-claim nudge: a v2 session that ends on
// [WAITING_FOR_PTY] with nothing running is steered back in the same
// execution, driven through a fake plugin context.

import { describe, test, expect } from "bun:test"
import { NUDGE_TEXT, SUBAGENT_NUDGE_TEXT } from "../../../../agentic/agent-communication/lib/wait-nudge"
import { register, SUBAGENT_NUDGE_DESCRIPTION } from "./lib"

function turn(text: string, parts: unknown[] = []) {
  return { type: "assistant", id: "m1", content: [{ type: "text", text }, ...parts] }
}

function fakeCtx(entries: () => unknown[], failing = false) {
  const handlers: Array<{ name: string; run: (input: any) => Promise<void> }> = []
  const sent: any[] = []
  const ctx = {
    session: {
      hook: async (name: string, run: (input: any) => Promise<void>) => {
        handlers.push({ name, run })
      },
      context: async () => {
        if (failing) throw new Error("context unavailable")
        return entries()
      },
      synthetic: async (input: any) => {
        sent.push(input)
        return input
      },
    },
  }
  return { ctx, handlers, sent }
}

async function idle(ctx: any, handlers: any[], background: unknown) {
  await register(ctx, { log: { warn() {} } })
  await handlers[0].run({ sessionID: "s1", background })
}

describe("register", () => {
  test("hooks the experimental idle pass", async () => {
    const { ctx, handlers } = fakeCtx(() => [turn("Working.\n[WAITING_FOR_PTY]")])
    await register(ctx, { log: { warn() {} } })
    expect(handlers).toHaveLength(1)
    expect(handlers[0].name).toBe("experimental.idle")
  })

  test("nudges a wait claim with nothing running", async () => {
    const { ctx, handlers, sent } = fakeCtx(() => [turn("Waiting.\n[WAITING_FOR_PTY]")])
    await idle(ctx, handlers, [])

    expect(sent).toHaveLength(1)
    expect(sent[0]).toEqual({
      sessionID: "s1",
      text: NUDGE_TEXT,
      description: "devbot: [WAITING_FOR_PTY] without a wait",
      delivery: "steer",
    })
  })

  test("stays quiet while a shell is still running", async () => {
    const { ctx, handlers, sent } = fakeCtx(() => [turn("Waiting.\n[WAITING_FOR_PTY]")])
    await idle(ctx, handlers, [{ kind: "shell", sessionID: "s1", shellID: "sh1", command: "make" }])
    expect(sent).toHaveLength(0)
  })

  test("stays quiet for a turn that claims another marker", async () => {
    const { ctx, handlers, sent } = fakeCtx(() => [turn("Done.\n[PARTIAL]")])
    await idle(ctx, handlers, [])
    expect(sent).toHaveLength(0)
  })

  test("nudges a delegation claim with no delegation running", async () => {
    const { ctx, handlers, sent } = fakeCtx(() => [turn("Scout is gathering.\n[WAITING_FOR_SUBAGENT]")])
    await idle(ctx, handlers, [])

    expect(sent).toHaveLength(1)
    expect(sent[0]).toEqual({
      sessionID: "s1",
      text: SUBAGENT_NUDGE_TEXT,
      description: SUBAGENT_NUDGE_DESCRIPTION,
      delivery: "steer",
    })
  })

  test("stays quiet when the message carries a completed delegation", async () => {
    const call = { type: "tool", name: "subagent", state: { status: "completed" } }
    const { ctx, handlers, sent } = fakeCtx(() => [
      turn("Waiting.\n[WAITING_FOR_SUBAGENT]", [call]),
    ])
    await idle(ctx, handlers, [])
    expect(sent).toHaveLength(0)
  })

  test("a delegation in an earlier message of the same turn backs the claim", async () => {
    // A host writes one message per step, so the call and the closing text are
    // never in the same message. Reading only the last one calls a real
    // delegation unbacked and steers the agent back for nothing.
    const call = { type: "tool", name: "subagent", state: { status: "completed" } }
    const { ctx, handlers, sent } = fakeCtx(() => [
      { type: "user", id: "u1", content: [{ type: "text", text: "gather context" }] },
      { type: "assistant", id: "a1", content: [call] },
      {
        type: "assistant",
        id: "a2",
        content: [{ type: "text", text: "Scout is gathering.\n[WAITING_FOR_SUBAGENT]" }],
      },
    ])
    await idle(ctx, handlers, [])
    expect(sent).toHaveLength(0)
  })

  test("a delegation from an earlier turn backs nothing", async () => {
    const call = { type: "tool", name: "subagent", state: { status: "completed" } }
    const { ctx, handlers, sent } = fakeCtx(() => [
      { type: "user", id: "u1", content: [{ type: "text", text: "gather context" }] },
      { type: "assistant", id: "a1", content: [call] },
      { type: "user", id: "u2", content: [{ type: "text", text: "now something else" }] },
      {
        type: "assistant",
        id: "a2",
        content: [{ type: "text", text: "Scout is gathering.\n[WAITING_FOR_SUBAGENT]" }],
      },
    ])
    await idle(ctx, handlers, [])
    expect(sent).toHaveLength(1)
  })

  test("stays quiet when the session has no messages", async () => {
    const { ctx, handlers, sent } = fakeCtx(() => [])
    await idle(ctx, handlers, [])
    expect(sent).toHaveLength(0)
  })

  test("the same message delivered twice is judged once", async () => {
    // The pre-idle pass runs again when background work finishes; one claim
    // must not buy two model turns.
    const { ctx, handlers, sent } = fakeCtx(() => [turn("Waiting.\n[WAITING_FOR_PTY]")])
    await register(ctx, { log: { warn() {} } })
    await handlers[0].run({ sessionID: "s1", background: [] })
    await handlers[0].run({ sessionID: "s1", background: [] })
    expect(sent).toHaveLength(1)
  })

  test("a claim that was true when made is not nudged once the wait ends", async () => {
    // The pass re-runs when the session's own work finishes, with the same
    // last message. That message was legitimate then, so the second run is
    // judged, not re-decided.
    const own = [{ kind: "shell", sessionID: "s1", shellID: "sh1", command: "make" }]
    const { ctx, handlers, sent } = fakeCtx(() => [turn("Waiting.\n[WAITING_FOR_PTY]")])
    await register(ctx, { log: { warn() {} } })
    await handlers[0].run({ sessionID: "s1", background: own })
    await handlers[0].run({ sessionID: "s1", background: [] })
    expect(sent).toHaveLength(0)
  })

  test("a failed send is retried on the next idle", async () => {
    // Recording before the send would let one transient host failure silence
    // the nudge for the rest of the message's life.
    let attempts = 0
    const { ctx, handlers } = fakeCtx(() => [turn("Waiting.\n[WAITING_FOR_PTY]")])
    ctx.session.synthetic = async () => {
      attempts += 1
      if (attempts === 1) throw new Error("transient host failure")
    }
    await register(ctx, { log: { warn() {} } })
    await handlers[0].run({ sessionID: "s1", background: [] })
    await handlers[0].run({ sessionID: "s1", background: [] })
    expect(attempts).toBe(2)
  })

  test("a later message is judged on its own", async () => {
    let entries: unknown[] = [turn("Waiting.\n[WAITING_FOR_PTY]")]
    const { ctx, handlers, sent } = fakeCtx(() => entries)
    await register(ctx, { log: { warn() {} } })
    await handlers[0].run({ sessionID: "s1", background: [] })

    entries = [
      { type: "assistant", id: "m2", content: [{ type: "text", text: "Waiting.\n[WAITING_FOR_PTY]" }] },
    ]
    await handlers[0].run({ sessionID: "s1", background: [] })
    expect(sent).toHaveLength(2)
  })

  test("a failed context read sends nothing and never rejects", async () => {
    const { ctx, handlers, sent } = fakeCtx(() => [], true)
    await idle(ctx, handlers, [])
    expect(sent).toHaveLength(0)
  })
})
