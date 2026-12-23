/**
 * A parked run: what AutoBot asked, in which thread, and when.
 *
 * The record lives on disk rather than in the Jira state field for two reasons: the field is capped at
 * 255 characters and already carries the session, and a park is transient — it disappears the moment
 * the question is answered, which is not something a ticket's history should record.
 *
 * Parking is the mechanism that makes an unattended run possible. A run cannot wait for an answer, so
 * it asks, records the question here and ends; the next tick starts a fresh run on the reply. It is
 * the scheduled-task path only: a ticket is answered by the next comment on it, so it asks nothing.
 */

/** The phases in which a run has asked something and stopped. */
export const PARK_PHASES = [
    "refining",
    "awaiting_restate",
    "awaiting_plan",
] as const;
export type ParkPhase = (typeof PARK_PHASES)[number];

export interface Park {
    ticket: string;
    /** Managed project the run belongs to, so the resume runs in the right checkout. */
    project: string;
    /** Slack connection (the resolved user id), so two connections cannot answer each other's parks. */
    connection: string;
    channel: string;
    /** Thread the question was posted in; a reply inside it addresses this park. */
    threadTs: string;
    phase: ParkPhase;
    question: string;
    /**
     * Slack timestamp of the question, e.g. `1767261600.000100`. It is the reply watermark: a message
     * older than it cannot be the answer.
     */
    askedAt: string;
    /**
     * opencode session to resume. The first run of a ticket creates it, so a park it writes is filled
     * in afterwards by the executor.
     */
    session?: string;
    /**
     * Set when the question came from a scheduled task rather than a ticket.
     *
     * `ticket` then carries the task's id — the thread key — while the resumed run has to be told it
     * is still that task, or its next message would open a second thread.
     */
    prompt?: string;
}

function oneOfPhase(value: unknown): ParkPhase {
    const phase = typeof value === "string" ? value : "";
    if (!(PARK_PHASES as readonly string[]).includes(phase)) {
        throw new Error(
            `autobot park: "phase" must be one of ${PARK_PHASES.join(", ")}, got "${String(value)}"`,
        );
    }
    return phase as ParkPhase;
}

function text(value: unknown, key: string): string {
    if (typeof value !== "string" || value.trim() === "") {
        throw new Error(`autobot park: "${key}" must be a non-empty string`);
    }
    return value;
}

export function parsePark(raw: unknown): Park {
    if (raw === null || typeof raw !== "object" || Array.isArray(raw)) {
        throw new Error("autobot park: not a JSON object");
    }
    const record = raw as Record<string, unknown>;
    const session =
        record.session === undefined ||
        record.session === null ||
        record.session === ""
            ? undefined
            : text(record.session, "session");
    const prompt =
        record.prompt === undefined ||
        record.prompt === null ||
        record.prompt === ""
            ? undefined
            : text(record.prompt, "prompt");
    return {
        ticket: text(record.ticket, "ticket"),
        project: text(record.project, "project"),
        connection: text(record.connection, "connection"),
        channel: text(record.channel, "channel"),
        threadTs: text(record.threadTs, "threadTs"),
        phase: oneOfPhase(record.phase),
        question: text(record.question, "question"),
        askedAt: text(record.askedAt, "askedAt"),
        ...(session === undefined ? {} : { session }),
        ...(prompt === undefined ? {} : { prompt }),
    };
}

export function serialisePark(park: Park): string {
    return JSON.stringify(parsePark(park));
}

/**
 * The park a message answers.
 *
 * A reply inside a thread belongs to that thread's park. A message typed into the direct message
 * itself carries no `thread_ts`, so it addresses the only parked ticket in that channel — and is
 * ignored when several are parked, because guessing which ticket a bare "yes" belongs to is how the
 * wrong pull request gets built.
 */
export function matchPark(
    parks: Park[],
    channel: string,
    threadTs: string | undefined,
): Park | null {
    const inChannel = parks.filter((park) => park.channel === channel);
    if (threadTs !== undefined) {
        return inChannel.find((park) => park.threadTs === threadTs) ?? null;
    }
    return inChannel.length === 1 ? (inChannel[0] ?? null) : null;
}

/**
 * The on-disk name of a park.
 *
 * Both halves are external input — a Jira key comes from the API, a project name from configuration —
 * so neither is used raw: `/` would create a directory, `..` would leave the parent, and two Jira
 * sites can hand back the same key. Encoding both keeps one park per (project, ticket) and inside the
 * parks directory.
 */
export function threadKey(project: string, ticket: string): string {
    // `-` is encoded as well, so the `--` separator cannot be forged: ("a--b", "c") and ("a", "b--c")
    // must not name the same park.
    const encode = (value: string): string =>
        value.replace(
            /[^A-Za-z0-9_]/g,
            (ch) => `%${ch.charCodeAt(0).toString(16)}`,
        );
    return `${encode(project)}--${encode(ticket)}`;
}

export function parkFileName(park: {
    project: string;
    ticket: string;
    prompt?: string;
}): string {
    // A task's id is not a ticket key: namespacing it keeps a task named `ARC-1` from taking the
    // file of the real ticket `ARC-1`, which would lose one run's question.
    const subject =
        park.prompt === undefined ? park.ticket : `prompt:${park.ticket}`;
    return `${threadKey(park.project, subject)}.json`;
}

/**
 * Whether a park was written by the run now continuing it.
 *
 * The kind matters: a task's id can equal a ticket key, and the two parks must not be confused for
 * one another — attaching a session to the wrong one makes the later reply resume someone else.
 */
export function parkBelongsTo(
    park: Park,
    kind: "ticket" | "task",
    subject: string,
    project: string,
): boolean {
    if (park.project !== project) return false;
    if (kind === "ticket")
        return park.prompt === undefined && park.ticket === subject;
    return park.prompt === subject;
}

/**
 * True when a task is already waiting on an answer.
 *
 * A due prompt must not start a second run while its question is unanswered: the newer run would
 * write the same park and the reply would resume whichever one happened to be there. Only a task's
 * own park counts — a ticket park written before tasks carried this marker has no `prompt`, and
 * reading it as a waiting task would skip that task forever.
 */
export function taskIsParked(
    parks: Park[],
    id: string,
    project: string,
): boolean {
    return parks.some((park) => parkBelongsTo(park, "task", id, project));
}
