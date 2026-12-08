// src/agentic/agent-communication/lib/wait-nudge.ts
// A turn-ender with nothing behind it earns
// the same sentence the validator prints.

import { claimsSubagent, claimsWait, textParts, waitEvidenceParts } from "./idle"

/** The sentence a wait claim without a wait earns; the validator prints it too. */
export const NUDGE_TEXT =
  "[agent-communication] [WAITING_FOR_PTY] claims a wait, but this message started no wait — spawn the PTY or the background job first, then end the turn on the marker"

/**
 * The sentence a delegation claim earns;
 * the validator prints it too.
 */
export const SUBAGENT_NUDGE_TEXT =
  "[agent-communication] [WAITING_FOR_SUBAGENT] claims a delegation, but this message delegated nothing — call the subagent first, then end the turn on the marker"

interface Running {
  sessionID?: string
  kind?: string
}

/**
 * The nudge a wait claim earns, or null.
 * Only this session's own work counts.
 */
export function waitClaimNudge(
  text: string,
  background: unknown,
  sessionID: string,
): string | null {
  if (!Array.isArray(background)) return null
  const waiting = background.some((entry) => {
    const work = entry as Running
    return work?.sessionID === sessionID && work?.kind !== "subagent"
  })
  if (waiting) return null
  return claimsWait(text) ? NUDGE_TEXT : null
}

/**
 * The nudge a delegation claim earns, or null.
 * Takes the message: one normalisation site.
 */
export function subagentClaimNudge(message: { parts?: unknown[] } | undefined): string | null {
  if (!claimsSubagent(textParts(message).map((part) => part.text).join("\n"))) return null
  const delegated = waitEvidenceParts(message).some(
    (part) =>
      part.status !== "error" &&
      (part.tool === "subagent" ||
        ((part.tool === "task" || part.tool === "agent") && part.background)),
  )
  return delegated ? null : SUBAGENT_NUDGE_TEXT
}
