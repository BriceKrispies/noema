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

The common pattern: keep each language's own detail where it lives, and meet at derived levels that are
language-neutral by construction.

## The levels

| Level | Holds | Scope | Example node or fact |
|---|---|---|---|
| L0 concrete | tokens, trivia (whitespace, comments), a lossless syntax tree | per language | the token `items`, the gap `" "` after it |
| L1 AST | typed syntax; every name bound to its declaration | per language | `get` handler, its parameter `id` bound at line 4 |
| L2 core | a small semantic core per language family: imperative/OO with closures; functional; declarative | per family | `let x = e in ...`, `case`, closure capture |
| L3 behaviour | calls, reads, writes, emits, throws, awaits | universal | `calls(getItem, loadItem)`, `reads(loadItem, orders)` |
| L4 system | services, routes, tables, events, deployments | universal | `provides(api, "GET /items/{id}")`, `table(orders)` |
| L5 spec | a model of the system: entities, operations, invariants | universal | "an order belongs to exactly one user" |

L0 to L2 differ per language or family. L3 to L5 use one vocabulary for every language: that is where a question
about the whole codebase is asked.

### Where noema is today

The repository already has three representation layers (`docs/VISION.md`, "Three layers of representation"). The
levels above refine them:

| Level | Today | State |
|---|---|---|
| L0 | layer 1: NSYN syntax trees (`Noema/Layer1/Model.lean`, `plugins/syntax/FORMAT.md`), tokens and gaps, `Region` nodes for embedded languages; printing gives the original bytes, measured over every tracked file of the test corpora | built |
| L1 | layer-2 constructs with stable keys (`Noema/Layer2/Contract.lean`) linked to layer-1 spans; the query index reads them as `construct(Name, Kind, File, StartLine, EndLine)`. Name binding inside bodies exists only where a language's own front end supplies it (rustc's MIR); tree-sitter languages have constructs but no binding | partial |
| L2 | the kernel (layer 3) is one semantic core, reached by a checked translation from Rust MIR, nyn NMIR and a JavaScript subset; the dialects (MIR, NMIR) sit between L1 and L2. There is no per-family core, and SQL and the configuration languages have no L2 | partial, one core |
| L3 | `fact(Rel, Src, Dst, How, File, Line)` rows with `calls`, `effect`, `reads`, `writes`; `unknown(Rel, Src, Hint, Reason, File, Line)` for what no link step resolved | partial |
| L4 | `provides`, `consumes`, `navigates` facts for routes and HTTP clients; no services, tables, events or deployments as nodes of their own | partial |
| L5 | none | none |

Facts today are rows, not trees, and are produced by plugin extractors (`Noema/Query/Facts.lean`), not by rules.
Rewrite rules exist only on kernel terms (`Noema/Rewrite/Rules.lean`: first-order patterns, side conditions, a
soundness theorem per rule). The proposal generalises both: facts derived by rules from lower levels, and rewrites
on any level's trees.

## Rules that keep levels from sprawling

### Provenance

Every node or fact above L0 links to the lower nodes it came from, down to source spans. Layer 2 already does this
(`l2.Link` down to layer-1 nodes, `l2.Translation` up to kernel definitions); every new level does the same.

Queries go **up for meaning** and **down for location**: "which entry points write `orders`" is answered at L3/L4;
"where" follows the links to an L0 span that a reviewer can open.

### Raising is analysis, lowering is synthesis

| Direction | Nature | May lose information | May fail | On failure |
|---|---|---|---|---|
| raise (L0 to L5) | analysis | yes | yes | an `unknown` row with a reason, never a guess |
| lower (L5 to L0) | synthesis | no | no, once allowed | the level is not writable |

A raised fact is a claim; an `unknown` is an honest gap that a query can count and a rewrite can refuse on. A
lowering must be correct, because its output is source someone will ship. So the writer emits only from levels
that have a lowering path to L0. A level without one is read-only: it can guard a rewrite, but not be the place a
rewrite happens.

### Each level declares what it cannot express

A level states its limits as data, so a missing capability is a named refusal, not silent loss. Languages need not
share L2; they meet at L3 and above.

* An SQL string inside application code raises straight to L3/L4 (`reads(listOrders, orders)`, `table(orders)`)
  with no L2 of its own.
* An infrastructure resource (a queue, a bucket, a database) has L0, L1 and L4, and no L2 or L3: it does not run.
* A functional language and an OO language have different L2 cores and the same L3.

### Edit at the lowest level that holds the meaning

| Change | Level | Why there |
|---|---|---|
| rename a function | L1 | needs binding, nothing more |
| extract a function | L2 | needs scope, captures and evaluation order |
| move `GET /items/{id}` from one service to another | L4, lowered into two places | the route, its handler and its client calls change together |
| inline a constant | L1 or L2 | L1 if the value is a literal, L2 if evaluation order matters |

A higher level is used only when no lower one can say what changes. A change made at L4 is lowered into concrete
edits at L0 in each affected file, each linked back to the L4 change that caused it.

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
* **Re-derive after every rewrite.** After a transaction the changed files are raised again, by re-ingesting them
  or incrementally, and the derived levels are compared before and after through a behaviour fingerprint (next).
* **One writer per language.** The L0 printer is shared (it prints trees); pretty-printing a new node is per
  language, and a language without it can only take edits that reuse existing spans.
* **Writing into another language** is `docs/design/writers-and-translation.md`.

## Behaviour fingerprint

A projection of the observable L3/L4 relations of a codebase:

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
* A rewrite whose guard or target touches code that yields `unknown` facts is refused: the fingerprint cannot vouch
  for what it cannot see.
* Static agreement is not enough on its own. The runtime check replays a recorded corpus (the codebase's tests, or
  captured traffic) on the old and the new build and compares outputs, and line coverage must show the corpus
  actually ran the changed code. A rewrite in code the corpus never reaches is reported as unverified.

This mirrors the fidelity rule of `docs/VISION.md`: the text level is proved by printing, the meaning level by
agreement on outputs.

## Self-hosting

Noema treats its own languages like any other.

* **The IR language has its own plugin.** Its rules, queries and level schemas are absorbed like source, so they
  are facts that can be queried and rewritten. Uses: lint rules (a rule that never fires, a guard that is always
  true); stratification and termination checks written as queries over rules; optimising a query by rewriting it
  (reordering literals, pushing filters into aggregates); migrating every rule when a level schema changes.
* **Schemas and raising/lowering in the IR language.** A level's node kinds, and the rules that raise L1 to L3 and
  lower L2 to L1, are IR programs. Adding a language then means writing IR programs, not Lean code. Prior art:
  language workbenches (Spoofax, Rascal), Lisp homoiconicity, Prolog meta-interpreters. The raising half starts with
  fact extractors as rules (`docs/design/extractors-as-rules.md`).
* **Noema's own Lean source through a Lean plugin.** Lean's frontend exposes elaborated terms with every name
  resolved, so the Lean plugin gets L1 and much of L2 nearly for free. This meets the existing decision that the
  kernel's definitions move into the store (`docs/VISION.md`, "How the current work fits").
* **Safety of self-edits.**
  * A small trusted kernel stays in Lean: the store, the tier-1 evaluator, and the checks that guard them (`#guard`s
    and proofs). Tier 2 and every schema are untrusted programs it runs.
  * A pinned stage0 (as Lean keeps its own stage0) can always rebuild noema if a self-edit breaks the running one.
  * A self-edit passes the same fingerprint check as any other rewrite, with noema's own tests as the replay corpus.
* **Prove the writer on the IR language first.** Its grammar is tiny, so its plugin is the cheapest place to show a
  lossless L0, a byte-identical round trip and print-only-what-changed before taking them to larger languages.

## Pitfalls

| Pitfall | Risk | Response |
|---|---|---|
| name binding and hygiene | a rename captures another name; a moved or inlined body refers to the wrong binding | binders as first-class in terms (λProlog's treatment of binders, higher-order abstract syntax); rewrites at L1+ act on bound names, never on strings |
| Prolog's operational baggage | cut, clause order and depth-first search make meaning depend on evaluation; left recursion loops | tier 2 stays declarative; anything order-dependent goes into an explicit, named strategy (Stratego-style), not clause order |
| scale | top-down resolution over a whole codebase is slow | bulk questions stay bottom-up in tier 1; tier 2 is for targeted rewrites over the rows tier 1 selected |
| per-language writers | pretty-printing new nodes is real work per language | print verbatim from spans wherever possible; restrict edits in a language without a printer to span reuse |
| levels drifting apart | a raised fact outlives the code it came from | facts are derived, never edited by hand; every transaction re-derives what it touched |
| over-trusting raised facts | a guard reads a fact that is a guess | raising never guesses (`unknown` instead), and rewrites refuse on `unknown` |

## Build order

1. Lossless L0/L1 and an identical round trip for one language, or for the IR language itself. (L0 holds today for
   NSYN files; L1 binding does not.)
2. Compound terms in the store, readable from Datalog (a term is a relation of its nodes, or a built-in that
   destructures it).
3. Rewrite rules on syntax trees with Datalog guards, writing changed files through the print-only-what-changed
   writer.
4. Re-derivation after a transaction, and a fingerprint diff that refuses unintended changes and `unknown`s.
5. Name binding and hygiene, so renames, moves and inlining are safe.
6. L2 for a family when one rewrite is wanted in two languages of it.
7. Authoring at L3/L4 (and later L5), with lowering into L0 edits.

Steps 1 to 4 already give a working loop: absorb, change by rule, write back, and check that behaviour held.
Each later step widens which changes the loop can make safely.
