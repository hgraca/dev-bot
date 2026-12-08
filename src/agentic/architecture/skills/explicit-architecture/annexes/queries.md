# Queries

Where a query belongs. The team keeps this as a decision tree, and an agent that writes or moves a query without
walking it gets told so. Ask the branches in order and stop at the first that fits.

## Shared kernel

A query object that another component dispatches is a shared-kernel contract, and importing it is the one sanctioned
exception to "components cannot depend on each other". The contract crosses; the implementation does not. The query
and its handler stay in the component that owns the data they read — the component whose entities the query reads, and
the only one allowed to change them. Never in the component that dispatches it.

Membership is a classification, not a folder: each artifact stays where its owner keeps it. What crosses is the whole
contract — the query, the DTOs and value objects it takes, the DTOs its handler returns, and the exceptions it throws.
The handler, the entities, the repositories and the schema stay behind: reaching any of those across a boundary is the
defect the contract exists to prevent.

## The tree

Ask in this order. The first branch that fits decides, and the rest do not apply — a query used by another class is a
query object, not a private method.

1. **Is it used outside this class today?** Another class calls it, in this component or another one. Extract a **query
   object**, in the component that owns the data it reads — not the one that calls it.
2. **Is it reused only inside this class?** It belongs **in a private method of this class**. Most queries land here.
3. **Is it a single use?** A single-use query is **built directly where it is needed** — on a domain entity, which
   reaches the database through the language overlay, or in the class that needs it.

Once a query object exists:

4. **Is it bound to one (or two) endpoints?** Mark it cacheable at the first or second level — in a
   `get-e/message-bus` codebase that is `FirstLevelCacheableQuery` (array cache, kept for the process lifetime)
   and/or `SecondLevelCacheableQuery` (Redis, needs the serializable `T`). A codebase without such markers leaves this
   branch unused; it never forces a placement decision.

In an ORM codebase, a query with more than two `where` conditions is a query object whatever the branches above say:
`devbot:make-tests` requires it to be testable on its own.

## Then

- **Tools are enforced only on controllers and command handlers.** Loading the query as part of the use case is
  usually enough. A query also becomes a query object when a controller or handler needs a specific tool: the branches
  above and the tool requirement are independent reasons, and either one is enough.
- **A query object with one consumer in its own component** follows the consumer-scoped placement rule:
  `Query/<QueryName>/` inside the controller's or the use case's own folder. One shared between consumers lives at
  `Application/Query/<QueryName>/`. A query another component dispatches is the exception to both: it stays with its
  handler in the component that owns the data, however few consumers it has.
- **Return types crossing a boundary** — DTOs and value objects — are marked `#[Sharable]` in a PHP codebase that
  provides it, as are the exceptions thrown out of a component.
- **Repository interfaces sit next to the interface they serve** (Domain). The implementation is an infrastructure
  concern that "just so happens" to be where the database is reached.

## What this catches

The recurring failure is one query written twice. A concrete correction this rule produced: a writer repeated
`where('invoice_draft_id', …)` in two places, and two adapters carried an identical batch-job lookup — four call sites
for one query, which became one named accessor on each side.

Before adding a second copy of a query, name it once and call it twice. An entity whose row is claimed, transitioned or
looked up from more than one place owns that operation as a named method.

## See also

- `devbot:software-development` — the craft hub that routes PHP work here
- `devbot:make-tests` — how a query object is tested
