# A multi-level codebase IR

Status: proposal. Nothing here is built beyond what "Where noema is today" says.

## Goal

Absorb a codebase into an IR, query it and change it freely, and write it back out as source. The IR language is a
Prolog-derived language native to noema: terms, relations and rules over one store. A change is a program in that
language; its result is new source text that a reviewer can read and a compiler can build.

This note fixes the shape of that IR: how many levels it has, what each holds, how they are linked, how a change
moves between them, and in what order to build it.

## Two tiers of one language

The Datalog of `docs/design/query-datalog.md` stays. It becomes the bottom tier of a larger language, not a thing
the larger language replaces.

| Tier | What it adds | Evaluation | Who may run it |
|---|---|---|---|
| 1. Datalog | relations, stratified negation, aggregates, string built-ins (today's `noema-query datalog`) | bottom-up, semi-naive, fuel-bounded; always terminates | any agent, on any store |
| 2. IR language | compound terms (code as trees), rewrite rules, transactional `assert`/`retract` | rule application to a fixpoint or under an explicit strategy; may fail | an agent proposing a change |

Tier 2 adds three things:

* **Compound terms.** `call(member(var("db"), "query"), [str("SELECT ...")])` is a value. A syntax tree is a term,
  so code is stored and matched as trees, not strings.
* **Rewrite rules.** A rule is a pattern, a guard and a replacement. The guard is a tier-1 body: any Datalog literal
  over the store, so a rewrite can ask "is this function called from a test" before it fires. Prior art: Stratego
  (rules plus strategies), TXL (grammar-directed rewriting), CHR (guarded multi-headed rules over a constraint store).
* **Transactions.** A change asserts and retracts terms and facts as one unit (`Noema/Txn`). Either the whole
  transaction commits and the store is re-derived, or nothing changes.

Both tiers read the same store. A tier-1 query never sees a half-applied tier-2 transaction.

## Why not one flat IR

The languages one codebase mixes differ too much for one node set: an object-oriented language with closures and
exceptions, SQL inside its strings, an infrastructure DSL that declares resources, a functional language with
pattern matching. A single IR either loses what each one means (a lowest common denominator) or grows the union of
all of them (no rule can be written against it).

Prior art takes the other route:

* **MLIR**: many dialects in one module, each with its own operations and types, lowered progressively toward a
  common target. Dialects coexist in one function.
* **CodeQL**: one schema per language, with shared library concepts (data flow, a remote source, an SQL sink)
  derived per language into a common vocabulary.
* **Glean**: per-language schemas plus derived predicates that give language-neutral views (a declaration, a
  cross-reference) over them.

The common pattern: keep each language's own detail where it lives, meet in one shared core, and answer
language-neutral questions from views derived over it.

## The levels

The levels are `docs/VISION.md`'s three layers of representation ("Three layers of representation"), numbered from
zero. There is no L3 or above: what sits above L2 is derived views, not representation.

| Level | VISION | Holds | Scope | Example node or fact |
|---|---|---|---|---|
| L0 syntax | layer 1 | tokens, trivia (whitespace, comments), a lossless syntax tree; project configuration; source provenance | one object model, node kinds per language | the token `items`, the gap `" "` after it |
| L1 dialect | layer 2 | the language's own meaning after its front end: typed constructs, every name bound to its declaration | one dialect per language | `get` handler, its parameter `id` bound at line 4 |
| L2 kernel | layer 3 | functions, types, `case`, closures, state transitions, effects and authority: the one shared kernel | one, shared by every language | `let x = e in ...`, `case`, closure capture |

Languages meet at L2, and builds are produced from it (VISION). Infrastructure shared by several dialects below the
kernel (a common closure-conversion or exception-lowering pass, say) is dialect library code, not a level of its own.

### Derived views

Questions about the whole codebase are asked of views: queries and fact rows derived from L0 to L2, each row linked
to the nodes it came from. A view is never a representation and never the place a change is made.

| View | Holds | Example fact |
|---|---|---|
| behaviour view | calls, reads, writes, emits, throws, awaits | `calls("getItem", "loadItem")`, `reads("loadItem", "orders")` |
| system view | services, routes, tables, events, deployments | `provides("api", "GET /items/{id}")`, `table("orders")` |
| spec view | entities, operations, invariants | "an order belongs to exactly one user" |

### Where noema is today

| Level or view | Today | State |
|---|---|---|
| L0 | NSYN syntax trees (`Noema/Layer1/Model.lean`, `plugins/syntax/FORMAT.md`), tokens and gaps, `Region` nodes for embedded languages; printing gives the original bytes, measured over every tracked file of the test corpora | built |
| L1 | layer-2 constructs with stable keys (`Noema/Layer2/Contract.lean`) linked to layer-1 spans; the query index reads them as `construct(Name, Kind, File, StartLine, EndLine)`. Name binding inside bodies exists only where a language's own front end supplies it (rustc's MIR, nyn's NMIR); tree-sitter languages have constructs but no binding | partial |
| L2 | the kernel, reached by a checked translation from Rust MIR, nyn NMIR and a JavaScript subset. SQL and the configuration languages have no L2 translation; each such unit is a named refusal (below) | partial |
| behaviour view | `fact(Rel, Src, Dst, How, File, Line)` rows with `calls`, `effect`, `reads`, `writes`; `unknown(Rel, Src, Hint, Reason, File, Line)` for what no link step resolved | partial |
| system view | `provides`, `consumes`, `navigates` facts for routes and HTTP clients; no services, tables, events or deployments as nodes of their own | partial |
| spec view | none | none |

Facts today are rows, not trees, and are produced by plugin extractors (`Noema/Query/Facts.lean`), not by rules.
Rewrite rules exist only on kernel terms (`Noema/Rewrite/Rules.lean`: first-order patterns, side conditions, a
soundness theorem per rule, `registry_sound`). The proposal generalises both: views derived by rules from the levels,
and rewrites on any level's trees.

## Rules that keep levels from sprawling

### Provenance

Every node above L0, and every view row, links to the lower nodes it came from, down to source spans. Layer 2
already does this (`l2.Link` down to layer-1 nodes, `l2.Translation` up to kernel definitions); every view does the
same.

Queries go **up for meaning** and **down for location**: "which entry points write `orders`" is answered in the
behaviour and system views; "where" follows the links to an L0 span that a reviewer can open.

### Raising is analysis, lowering is synthesis

| Direction | Nature | May lose information | May fail | On failure |
|---|---|---|---|---|
| raise (L0 to L2, and into the views) | analysis | yes | yes | an `unknown` row or a named refusal with a reason, never a guess |
| lower (L2 to L0) | synthesis | no | no, once allowed | the level is not writable |

A raised fact is a claim; an `unknown` is an honest gap that a query can count and a rewrite can refuse on. A
lowering must be correct, because its output is source someone will ship. So the writer emits only from levels
that have a lowering path to L0. Views have none: they can select and guard a rewrite, but not be the place it
happens.

### Each level declares what it cannot express

A level states its limits as data, so a missing capability is a named refusal, not silent loss. VISION requires
every unit at all three layers; a unit that cannot reach one is refused there with its location and counted in the
census ("How an ingestor is built", step 1), never treated as normal.

* An SQL string inside application code has no L2 translation today: a named refusal for its L2, counted. Its
  views are still derived from L0 and L1 (`reads("listOrders", "orders")`, `table("orders")`).
* An infrastructure resource (a queue, a bucket, a database) has L0, L1 and system-view rows. Its missing L2 is
  likewise a counted refusal until a kernel model of the resource exists.
* A functional language and an OO language have different dialects and meet in the same L2.

### Which way a change flows

VISION fixes the direction: a change is made at layer 3 and carried down through layer 2 into layer 1, and for code
authored in noema the store is the source. So:

* **Authored code** is changed at L2 and printed down through L1 into L0. There is no source text to edit.
* **Ingested code** may also be changed on its L0/L1 trees, with the changed files re-ingested. This loop applies
  only to ingested code, where the original source is the fixed point of reproduction.
* **Either way, every rewrite is re-checked through L2.** The changed definitions are translated to the kernel
  before and after, and the two must agree: equal kernel terms up to names where the rewrite claims to preserve
  meaning (a rename), otherwise per-function agreement with the reference machine. The behaviour fingerprint (below)
  is checked as well; it does not replace this check. A changed unit with no L2 (a refusal) cannot be vouched for
  here, and its rewrite is accepted only on runtime replay evidence that reaches it, otherwise reported unverified.

### Edit at the lowest level that holds the meaning

| Change | Level | Why there |
|---|---|---|
| rename a function | L1 | needs binding, nothing more |
| extract a function | L2 | needs scope, captures and evaluation order |
| inline a constant | L1 or L2 | L1 if the value is a literal, L2 if evaluation order matters |
| move `GET /items/{id}` from one service to another | L2, in two places, selected through the system view | the route, its handler and its client calls change together; the system view states the intended fingerprint diff |

A higher level is used only when no lower one can say what changes. A view picks the targets and states the change
intended; the change itself is L2 (or, for ingested code, L1/L0) edits in each affected file, each linked back to the
transaction that caused it.

### Mixed levels in one store, linked

Embedded languages are where a flat IR breaks: SQL in strings, JSX in a TypeScript file, templates in HTML. Each
embedded piece is held at its own language's levels, linked to the host node that contains it (`Region` at L0
today). A rename of a column then reaches the SQL text inside a string literal, through the region link, without
the host language knowing what SQL is.

## The writer

The writer turns the store back into source files.

* **Lossless L0 first.** Absorbing a codebase and writing it with no edits must give byte-identical files. This is
  the first milestone, and for files held as NSYN trees it already holds.
* **Print only what changed.** Unchanged nodes print verbatim from their original spans; only nodes a rewrite
  touched are pretty-printed, in the file's own style. Comments, blank lines and formatting of untouched code
  survive. Prior art: recast (JavaScript), rust-analyzer's syntax editing.
* **Re-check after every rewrite.** After a transaction the changed units are raised again (by re-ingesting
  ingested files, or incrementally), checked through L2 as above, and the views compared before and after through
  the behaviour fingerprint (next).
* **One writer per language.** The L0 printer is shared (it prints trees); pretty-printing a new node is per
  language, and a language without it can only take edits that reuse existing spans.
* **Writing into another language** is `docs/design/writers-and-translation.md`.

## Behaviour fingerprint

A projection of the observable relations of the behaviour and system views:

| Part | Relation, roughly |
|---|---|
| entry points, with their auth | `provides(H, Route)`, `requires(H, Auth)` |
| data read and written per entry point | the closure of `calls` from `H` joined with `reads`/`writes` |
| events emitted and consumed | `emits(H, Event)`, `consumes(H, Event)` |
| outbound calls | `consumes(H, "http-client ...")` |
| user-visible text | `shows(H, "ui:...")` |
| error responses | `throws`, status codes per entry point |

The fingerprint is a tier-1 program, so it is versioned with the codebase and readable by anyone.

Rules:

* A rewrite must leave the fingerprint unchanged unless it declares the change it intends, and then the diff must
  be exactly that change.
* **Rules are pinned.** Both sides of the diff are computed with the extractor rules and the fingerprint program as
  they stood before the transaction. One transaction may change rules or code, never both; otherwise a rule edit
  could hide the code change it ships with.
* **Refuse on `unknown` in scope.** A rewrite is refused when an `unknown` row of a relation the fingerprint reads
  (`calls`, `reads`, `writes`, `emits`, `consumes`, `provides`, `requires`, `shows`, `throws`) lies in its scope: the
  changed constructs and their transitive callees, before or after the change, plus any unresolved `calls` anywhere
  whose hint names a changed construct (it may reach the change unseen). There the fingerprint cannot vouch for what
  the change does. Unknowns outside that scope are the same on both sides and do not block; the report counts
  unresolved calls with no usable hint as residual risk, left to the runtime check.
* Static agreement is not enough on its own. The runtime check replays a recorded corpus (the codebase's tests, or
  captured traffic) on the old and the new build and compares outputs, and line coverage must show the corpus
  actually ran the changed code. A rewrite in code the corpus never reaches is reported as unverified.

This mirrors the fidelity rule of `docs/VISION.md`: the text level is proved by printing, the meaning level by
agreement on outputs.

## Self-hosting

Noema treats its own languages like any other, with one difference: who may change which kind of rule.

* **Rule classes.** Rules are data, but not all data carries the same weight.

  | Class | Effect | Who may add or edit |
  |---|---|---|
  | extractor and lint rules | produce claims (view rows, `unknown`s, lint findings); change no code and no meaning | any agent, without owner review; checked by their fixtures and `fired` counts (`docs/design/extractors-as-rules.md`) |
  | rewrite rules on kernel terms, lowering rules, level schemas | change code, meaning or what a level can hold | proposed to the owner with evidence before they are adopted (VISION, "Composing and synthesising software" and "How the current work fits"), as `Noema/Rewrite/Rules.lean` rules are today |

* **The IR language has its own plugin.** Its rules, queries and level schemas are absorbed like source, so they
  are facts that can be queried, and rewritten within the class rules above. Uses: lint rules (a rule that never
  fires, a guard that is always true); stratification and termination checks written as queries over rules;
  optimising a query by rewriting it (reordering literals, pushing filters into aggregates); migrating every rule
  when a level schema changes, once the owner has approved the schema change.
* **Schemas and raising/lowering in the IR language.** A dialect's node kinds, its translation to L2 and the rules
  that lower L2 to L1 are IR programs. Adding a language then means writing a dialect schema and its translation and
  lowering rules, owner-reviewed with their evidence, plus extractor rules, which are not. Prior art: language
  workbenches (Spoofax, Rascal), Lisp homoiconicity, Prolog meta-interpreters. The raising half starts with fact
  extractors as rules (`docs/design/extractors-as-rules.md`).
* **Noema's own Lean source through a Lean plugin.** Lean's frontend exposes elaborated terms with every name
  resolved, so the Lean plugin gets L1 nearly for free. This meets the existing decision that the kernel's
  definitions move into the store (`docs/VISION.md`, "How the current work fits").
* **Safety of self-edits.**
  * A small trusted kernel stays in Lean: the store, the tier-1 evaluator, and the checks that guard them (`#guard`s
    and proofs). Tier 2 and every schema are untrusted programs it runs.
  * A pinned stage0 (as Lean keeps its own stage0) can always rebuild noema if a self-edit breaks the running one.
  * An edit to noema's own code outside the kernel passes the same checks as any other rewrite, with noema's own
    tests as the replay corpus.
  * An edit to the kernel follows WG-6452 and WG-6453, not a fingerprint check: the store mirror with a proved
    correspondence and byte-identical generation of the Lean source, checked by Lean, and proposed to the owner
    first.
* **Prove the writer on the IR language first.** Its grammar is tiny, so its plugin is the cheapest place to show a
  lossless L0, a byte-identical round trip and print-only-what-changed before taking them to larger languages.

## Pitfalls

| Pitfall | Risk | Response |
|---|---|---|
| name binding and hygiene | a rename captures another name; a moved or inlined body refers to the wrong binding | binders as first-class in terms (λProlog's treatment of binders, higher-order abstract syntax); rewrites at L1 and L2 act on bound names, never on strings |
| Prolog's operational baggage | cut, clause order and depth-first search make meaning depend on evaluation; left recursion loops | tier 2 stays declarative; anything order-dependent goes into an explicit, named strategy (Stratego-style), not clause order |
| scale | top-down resolution over a whole codebase is slow | bulk questions stay bottom-up in tier 1; tier 2 is for targeted rewrites over the rows tier 1 selected |
| per-language writers | pretty-printing new nodes is real work per language | print verbatim from spans wherever possible; restrict edits in a language without a printer to span reuse |
| views drifting apart | a derived fact outlives the code it came from | facts are derived, never edited by hand; every transaction re-derives what it touched |
| over-trusting raised facts | a guard reads a fact that is a guess | raising never guesses (`unknown` instead), and rewrites refuse on `unknown` in their scope |

## Open questions

* **Refusals propagating up.** A unit refused at L1 or L2 still has views derived from L0. Whether a view row over
  a refused unit is marked as such, counted as an `unknown`, or left out is not settled; the census must show it
  either way.
* **Rule versions and snapshot ids.** Pinning rules per transaction needs a snapshot to name the rule set it was
  derived with; whether that id is part of the snapshot id is open (`docs/design/extractors-as-rules.md`).

## Build order

1. Lossless L0 and L1 binding with an identical round trip for one language, or for the IR language itself. (L0
   holds today for NSYN files; L1 binding does not, outside MIR and NMIR.)
2. Compound terms in the store, readable from Datalog (a term is a relation of its nodes, or a built-in that
   destructures it).
3. Rewrite rules on ingested syntax trees with Datalog guards, writing changed files through the
   print-only-what-changed writer, re-ingesting them and checking the L2 translation before and after.
4. Re-derivation after a transaction, and a fingerprint diff with pinned rules that refuses unintended changes and
   `unknown`s in scope.
5. Name binding and hygiene, so renames, moves and inlining are safe.
6. Changes made at L2 and printed down through L1 into L0, for one language with a lowering path; this is the path
   authored code takes.
7. Selecting and guarding changes through the system view (and later the spec view).

Steps 1 to 4 already give a working loop on ingested code: absorb, change by rule, write back, and check that meaning
and behaviour held. Each later step widens which changes the loop can make safely.
