// src/agentic/agent-communication/lib/idle.ts
// Pure decisions for the idle pass: the message
// that ended the turn, and the marker to publish.

/** The last assistant message, if any. */
export function lastAssistantMessage(messages: unknown): any | undefined {
  return [...(Array.isArray(messages) ? messages : [])]
    .reverse()
    .find((m: any) => m?.info?.role === "assistant")
}

/** A message's text parts, as the validator reads them. */
export function textParts(message: any): Array<{ type: "text"; text: string }> {
  return (Array.isArray(message?.parts) ? message.parts : [])
    .filter((p: any) => p?.type === "text")
    .map((p: any) => ({ type: "text", text: String(p.text ?? "") }))
}

/**
 * Tool parts flattened for the validator's wait check,
 * whose shape differs between harness generations.
 */
export function waitEvidenceParts(
  message: any,
): Array<{ type: "tool"; tool: string; status: string; background: boolean }> {
  return (Array.isArray(message?.parts) ? message.parts : [])
    // v1 names a tool part `tool`, a v2 host names it `name`.
    .filter((p: any) => p?.type === "tool" && typeof (p?.tool ?? p?.name) === "string")
    .map((p: any) => {
      const status = typeof p?.state === "string" ? p.state : String(p?.state?.status ?? "")
      const input = p?.state?.input ?? p?.input ?? {}
      return {
        type: "tool" as const,
        tool: String(p.tool ?? p.name),
        status,
        background: input?.background === true || input?.background === "true",
      }
    })
}

/**
 * A finding: the message broke a rule. 1 is any other failure, 3 is a
 * wait claim with nothing started behind it.
 */
export function isFinding(status: number | null | undefined): boolean {
  return status === 1 || status === 3
}

/**
 * A real result (0 pass, a finding) marks the message
 * checked; anything else stays retryable.
 */
export function isCheckedStatus(status: number | null | undefined): boolean {
  return status === 0 || isFinding(status)
}

/** The marker the validator named on its pass line, if it named one. */
export function markerFromOutput(output: string): string | undefined {
  return /terminal marker found: ([A-Z_]+)/.exec(String(output ?? ""))?.[1]
}

/**
 * Whether the message ends on [WAITING_FOR_PTY] — the module's own
 * claim rule: the marker leads the last non-empty line.
 */
export function claimsWait(text: string): boolean {
  const stripped = text.replace(/\n```[^\n]*\n?$/, "").trimEnd()
  const last = stripped.split("\n").filter((line) => line.trim()).pop() ?? ""
  return last.startsWith("[WAITING_FOR_PTY]")
}

/**
 * Only a pass names a marker; a finding (1) clears it,
 * and a failed invocation (2 / null) publishes nothing.
 */
export function markerForReport(
  status: number | null | undefined,
  stdout: string,
): string | undefined {
  return status === 0 ? markerFromOutput(stdout) : undefined
}
