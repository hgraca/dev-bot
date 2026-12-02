// src/harnesses/opencode-v2/hooks/agent-communication-wait-nudge/lib.ts
// A v2 session that ends on [WAITING_FOR_PTY] with nothing of its own
// running is steered back before it goes idle.

import { lastAssistantMessage, textParts } from "../../../../agentic/agent-communication/lib/idle"
import { waitClaimNudge } from "../../../../agentic/agent-communication/lib/wait-nudge"
import { v2Client } from "../agent-communication-idle/lib"

export const NUDGE_DESCRIPTION = "devbot: [WAITING_FOR_PTY] without a wait"

export interface NudgeDeps {
  log?: { warn(message: string): void }
}

const silent = { warn() {} }

/** Register the nudge on the host's own pre-idle pass. */
export async function register(ctx: any, deps: NudgeDeps = {}): Promise<void> {
  const log = deps.log ?? silent
  const client = v2Client(ctx)
  // sessionID -> the assistant message already judged. The pass re-runs when
  // background work ends, so one claim must not be judged twice.
  const checked = new Map<string, string>()

  await ctx.session.hook("experimental.idle", async ({ sessionID, background }: any) => {
    try {
      const messages = (await client.session.messages({ path: { id: sessionID } })).data
      const last = lastAssistantMessage(messages)
      const messageID: string | undefined = last?.info?.id
      if (!last || !messageID || checked.get(sessionID) === messageID) return

      const text = textParts(last)
        .map((part) => part.text)
        .join("\n")

      const nudge = waitClaimNudge(text, background, sessionID)
      if (!nudge) {
        // Judged and quiet: a later idle on this message decides nothing new.
        checked.set(sessionID, messageID)
        return
      }

      await ctx.session.synthetic({
        sessionID,
        text: nudge,
        description: NUDGE_DESCRIPTION,
        delivery: "steer",
      })
      // Only a delivered nudge is judged; a failed send must be retried.
      checked.set(sessionID, messageID)
    } catch (e) {
      log.warn(`wait nudge failed: ${e instanceof Error ? e.message : String(e)}`)
    }
  })
}
