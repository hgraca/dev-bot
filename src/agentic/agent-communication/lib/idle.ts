// src/agentic/agent-communication/lib/idle.ts
// Pure decisions for the idle pass: the message
// that ended the turn, and the marker to publish.

/** The last assistant message, if any. */
export function lastAssistantMessage(messages: unknown): any | undefined {
    return [...(Array.isArray(messages) ? messages : [])]
        .reverse()
        .find((m: any) => roleOf(m) === "assistant");
}

/** A message's role, whichever shape the harness reports it in. */
function roleOf(message: any): string {
    return String(message?.info?.role ?? message?.role ?? "");
}

/**
 * The messages of the turn ending at `messages`' last entry: everything after
 * the last user message. A host writes one message per step, so a turn's tool
 * calls and its closing text land in different messages — judging one message
 * calls a real delegation unbacked. A single message is its own turn.
 */
export function turnMessages(messages: unknown): any[] {
    if (!Array.isArray(messages)) {
        return messages && typeof messages === "object" ? [messages] : [];
    }
    const items = messages.filter((m) => m && typeof m === "object");
    let start = 0;
    items.forEach((m: any, i) => {
        if (roleOf(m) === "user") start = i + 1;
    });
    return items.slice(start);
}

/** A message's text parts, as the validator reads them. */
export function textParts(message: any): Array<{ type: "text"; text: string }> {
    return (Array.isArray(message?.parts) ? message.parts : [])
        .filter((p: any) => p?.type === "text")
        .map((p: any) => ({ type: "text", text: String(p.text ?? "") }));
}

/**
 * Tool parts flattened for the validator's wait check,
 * whose shape differs between harness generations.
 */
export function waitEvidenceParts(
    message: any,
): Array<{ type: "tool"; tool: string; status: string; background: boolean }> {
    return (
        (Array.isArray(message?.parts) ? message.parts : [])
            // v1 names a tool part `tool`, a v2 host names it `name`.
            .filter(
                (p: any) =>
                    p?.type === "tool" &&
                    typeof (p?.tool ?? p?.name) === "string",
            )
            .map((p: any) => {
                const status =
                    typeof p?.status === "string"
                        ? p.status
                        : typeof p?.state === "string"
                          ? p.state
                          : String(p?.state?.status ?? "");
                const input = p?.state?.input ?? p?.input ?? {};
                return {
                    type: "tool" as const,
                    // Hosts disagree on case and on the async flag's name; the predicate
                    // sees one spelling. A flattened part carries its own fields.
                    tool: String(p.tool ?? p.name).toLowerCase(),
                    status,
                    background:
                        p?.background === true ||
                        p?.background === "true" ||
                        input?.background === true ||
                        input?.background === "true" ||
                        input?.run_in_background === true ||
                        input?.run_in_background === "true",
                };
            })
    );
}

/**
 * A finding: the message broke a rule. 1 is any other failure, 3 is a
 * wait claim with nothing started behind it.
 */
export function isFinding(status: number | null | undefined): boolean {
    return status === 1 || status === 3;
}

/**
 * A real result (0 pass, a finding) marks the message
 * checked; anything else stays retryable.
 */
export function isCheckedStatus(status: number | null | undefined): boolean {
    return status === 0 || isFinding(status);
}

/** The marker the validator named on its pass line, if it named one. */
export function markerFromOutput(output: string): string | undefined {
    return /terminal marker found: ([A-Z_]+)/.exec(String(output ?? ""))?.[1];
}

/**
 * Whether the message ends on `marker` — the module's own claim rule: the
 * marker leads the last non-empty line.
 */
export function claimsMarker(text: string, marker: string): boolean {
    const stripped = text.replace(/\n```[^\n]*\n?$/, "").trimEnd();
    const last =
        stripped
            .split("\n")
            .filter((line) => line.trim())
            .pop() ?? "";
    return last.startsWith(`[${marker}]`);
}

/** Whether the message ends on [WAITING_FOR_PTY]. */
export function claimsWait(text: string): boolean {
    return claimsMarker(text, "WAITING_FOR_PTY");
}

/** Whether the message ends on [WAITING_FOR_SUBAGENT]. */
export function claimsSubagent(text: string): boolean {
    return claimsMarker(text, "WAITING_FOR_SUBAGENT");
}

/**
 * Only a pass names a marker; a finding (1) clears it,
 * and a failed invocation (2 / null) publishes nothing.
 */
export function markerForReport(
    status: number | null | undefined,
    stdout: string,
): string | undefined {
    return status === 0 ? markerFromOutput(stdout) : undefined;
}
