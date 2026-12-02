// Unit tests for the wait-claim nudge: a turn that ends on
// [WAITING_FOR_PTY] while its own work is not running earns one.

import { describe, test, expect } from "bun:test"
import { mkdtempSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { NUDGE_TEXT, waitClaimNudge } from "./wait-nudge"

const SESSION = "ses_1"
const own = { kind: "shell", sessionID: SESSION, shellID: "sh_1", command: "make test" }

describe("waitClaimNudge", () => {
  test("nudges when the marker ends the message and nothing of ours runs", () => {
    expect(waitClaimNudge("Waiting on the deploy.\n[WAITING_FOR_PTY]", [], SESSION)).toBe(
      NUDGE_TEXT,
    )
  })

  test("stays quiet while this session's shell is still running", () => {
    expect(waitClaimNudge("Waiting.\n[WAITING_FOR_PTY]", [own], SESSION)).toBeNull()
  })

  test("stays quiet while a subagent this session owns runs", () => {
    const background = [
      { kind: "subagent", sessionID: SESSION, childSessionID: "ses_2", agent: "scout" },
    ]
    expect(waitClaimNudge("[WAITING_FOR_PTY]", background, SESSION)).toBeNull()
  })

  test("nudges while only a descendant's work runs — it wakes the descendant, not us", () => {
    const background = [{ kind: "shell", sessionID: "ses_child", shellID: "sh_2", command: "x" }]
    expect(waitClaimNudge("[WAITING_FOR_PTY]", background, SESSION)).toBe(NUDGE_TEXT)
  })

  test("stays quiet for a marker that is not the wait claim", () => {
    expect(waitClaimNudge("Done for now.\n[PARTIAL]", [], SESSION)).toBeNull()
  })

  test("stays quiet with no marker at all", () => {
    expect(waitClaimNudge("Just an ordinary turn.", [], SESSION)).toBeNull()
  })

  test("stays quiet when the marker is only quoted — a claim leads the last line", () => {
    // The repository's own prose mentions the marker on nearly every turn.
    expect(
      waitClaimNudge("The [WAITING_FOR_PTY] marker asserts a running wait.\n[FINISHED]", [], SESSION),
    ).toBeNull()
  })

  test("nudges when the marker follows a stripped trailing fence", () => {
    expect(waitClaimNudge("Waiting.\n[WAITING_FOR_PTY]\n```", [], SESSION)).toBe(NUDGE_TEXT)
  })

  test("stays quiet when the harness reports no background state at all", () => {
    expect(waitClaimNudge("[WAITING_FOR_PTY]", undefined, SESSION)).toBeNull()
  })

  test("stays quiet for empty text", () => {
    expect(waitClaimNudge("", [], SESSION)).toBeNull()
  })
})

describe("parity with the validator", () => {
  test("the validator prints exactly NUDGE_TEXT for the same turn", () => {
    // The v2 plugin imports the constant, the Stop hook reads the script's
    // stderr: anything but equality leaves one host saying something else.
    const dir = mkdtempSync(join(tmpdir(), "wait-nudge-"))
    const file = join(dir, "message.json")
    writeFileSync(
      file,
      JSON.stringify({
        info: { role: "assistant" },
        parts: [{ type: "text", text: "Waiting.\n\n[WAITING_FOR_PTY]" }],
      }),
    )

    const tool = join(import.meta.dir, "../tools/agent-communication.mcp.sh")
    const run = Bun.spawnSync(["bash", tool, "--msg-file", file, "--require-wait"])
    rmSync(dir, { recursive: true, force: true })

    expect(run.exitCode).toBe(3)
    expect(run.stderr.toString().trim()).toBe(NUDGE_TEXT)
  })
})
