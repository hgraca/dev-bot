// src/harnesses/opencode-v2/hooks/agent-communication-wait-nudge/lib.ts
// A v2 turn-ender with nothing behind it — a wait with no
// running work, a delegation with no call — is steered back.

import { lastAssistantMessage, textParts, turnMessages } from "../../../../agentic/agent-communication/lib/idle"
import { subagentClaimNudge, waitClaimNudge } from "../../../../agentic/agent-communication/lib/wait-nudge"
import { v2Client } from "../agent-communication-idle/lib"

export const NUDGE_DESCRIPTION = "devbot: [WAITING_FOR_PTY] without a wait"
export const SUBAGENT_NUDGE_DESCRIPTION = "devbot: [WAITING_FOR_SUBAGENT] without a delegation"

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
      // One boundary for both branches: the turn that ends at the last message.
      const turn = turnMessages(messages)
      const last = lastAssistantMessage(turn)
      const messageID: string | undefined = last?.info?.id
      if (!last || !messageID || checked.get(sessionID) === messageID) return

      const text = textParts(last)
        .map((part) => part.text)
        .join("\n")

      const subagent = subagentClaimNudge(messages)
      const nudge = subagent ?? waitClaimNudge(text, background, sessionID)
      if (!nudge) {
        // Judged and quiet: a later idle on this message decides nothing new.
        checked.set(sessionID, messageID)
        return
      }

      await ctx.session.synthetic({
        sessionID,
        text: nudge,
        description: subagent ? SUBAGENT_NUDGE_DESCRIPTION : NUDGE_DESCRIPTION,
        delivery: "steer",
      })
      // Only a delivered nudge is judged; a failed send must be retried.
      checked.set(sessionID, messageID)
    } catch (e) {
      log.warn(`wait nudge failed: ${e instanceof Error ? e.message : String(e)}`)
    }
  })
}
