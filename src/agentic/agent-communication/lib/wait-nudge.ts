// src/agentic/agent-communication/lib/wait-nudge.ts
// The call that ends on [WAITING_FOR_PTY] while nothing runs
// earns one sentence, delivered verbatim by every host.

import { claimsWait } from "./idle"

/** The sentence a wait claim without a wait earns; the validator prints it too. */
export const NUDGE_TEXT =
  "[agent-communication] [WAITING_FOR_PTY] claims a wait, but this message started no wait — spawn the PTY or the background job first, then end the turn on the marker"

interface Running {
  sessionID?: string
}

/**
 * The nudge a turn earns, or null when it earned none. `background`
 * is the host's list of running work: a descendant's entry wakes that
 * session, not this one, so only this session's own work counts.
 */
export function waitClaimNudge(
  text: string,
  background: unknown,
  sessionID: string,
): string | null {
  if (!Array.isArray(background)) return null
  if (background.some((entry) => (entry as Running)?.sessionID === sessionID)) return null
  return claimsWait(text) ? NUDGE_TEXT : null
}
