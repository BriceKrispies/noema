# Extractors as rules

Status: steps 1 and 2 of the build order are built for every language (NM-22): the syntax and resolver relations,
`noema-query derive` with provenance, `fired`, the zero-rows report and fixtures. The rule files themselves (events,
auth, SQL, the TypeScript migration) are later tasks; `rules/common/api-paths.dl` shows the loop.

## Goal

Make fact extractors data. Today every piece of framework knowledge (what a route registration looks like, which
call is an HTTP client, what a test locator names) is Lean code in a plugin, and adding a library means a Lean change
and a rebuild. The proposal: the plugin stops at parsing and resolution, and the knowledge above that becomes rules in
the store, written in the Datalog of `docs/design/query-datalog.md`.

What that buys:

* **New knowledge is a rule file.** Teaching noema an events library, an auth guard or a database client is writing
  a few extractor rules, committed to the store, with no Lean change and no rebuild. This holds for extractor rules
  only: they produce claims (facts and `unknown`s) and change no code, so an agent may add or edit them without owner
  review. Rewrite rules, lowering rules and level schemas are a different class and go to the owner with evidence
  (`docs/design/multi-level-ir.md`, "Self-hosting").
* **Extractors are queryable.** A rule is a fact like any other: "which rules produce `reads`", "which rules fired
  nothing on this snapshot" are queries.
* **Extractors are rewritable.** They are the first concrete case of the self-hosting in
  `docs/design/multi-level-ir.md`: the rules that raise L0/L1 into the behaviour and system views are programs of the
  IR language, so they can be linted, migrated and optimised by the same machinery as any other code.

Prior art: **CodeQL**. Its extractors only parse and resolve names and types into a database; every framework model
(a web route, a SQL sink, a remote source) is a QL library over the stored AST. Glean's derived predicates are the
same split.

## Today

| Piece | Where | What it does |
|---|---|---|
| layer-1 trees | `Noema/Layer1/Model.lean`, `plugins/syntax/FORMAT.md` | NSYN: tokens, gaps, missing tokens, branches in pre-order, each with the pinned grammar's kind code; `Region` nodes hold an embedded language's tree with its byte range and decoding map. Tree-sitter field names are not stored |
| TypeScript facts | `plugins/typescript/TypeScriptPlugin/Query.lean` | reads the stored trees plus the checker's export (`TSX1`); hard-codes route registrations, test registrars, HTTP client calls, fetch wrappers (and functions that pass their first parameter on to one), local path helpers, the URL expander (fuel 12), locators, `shows` from JSX text and attributes, interface-member calls and JSX elements as `calls` |
| other facts | `plugins/sql/facts.sh`, `plugins/settings/facts.sh`, the Rust and C# exporters | shell or Lean per plugin, each printing a fact file |
| committing | `noema-query commit-facts`, `Noema/Query/Facts.lean` | fact files of `edge`/`unknown` rows: `rel src dst how path site` (or `rel src hint reason path site`); the site is checked against layer 1 and `@enclosing` becomes the innermost construct holding it |
| querying | `Noema/Query/Datalog/` | base relations `construct`, `fact`, `unknown`, `body`, `file`, the syntax relations below, the resolver relations (`Noema/Query/Relations.lean`), `derived`, `derived_unknown`, `fired`; prelude `calls`, `effect`, `consumes`, `provides`, `reads`, `writes` (each over `fact` and `derived`), `lines`; built-ins `starts_with`, `ends_with`, `contains`, `segments`, `route_match`, `route_tail`, `inside`, `eval_string`, `route_join`, `route_fill`, `display`, `concat`, `strip_prefix`, `data_key` (NM-26), `strip_suffix` (NM-29); aggregates `count`, `sum`, `min`, `max` |
| deriving | `Noema/Query/Derive.lean`, `noema-query derive` | every rule file under `rules/` as one program; exported heads committed as `q.Derived` with provenance and the rule set's id |
| rewriting | `Noema/Rewrite/Rules.lean` | first-order rewrite rules on kernel terms only, each with a soundness theorem |

So the query side already reads facts as relations; only their production is code.

## The line

What stays code is what rules cannot do cheaply or correctly. It is the trusted part, as the evaluator already is.

| Stays code | Why |
|---|---|
| parsing (tree-sitter through NSYN, a language's own front end) | grammars, error recovery and the lossless round trip are not rule work |
| name and type resolution (the TypeScript checker, rustc, the C# compiler) | module resolution, overloads, inference and declaration merging are a type checker; a rule-level copy would be slow and wrong |
| value built-ins: string and template evaluation with a depth bound, parsing embedded SQL, URL-against-route matching (`route_match`, `route_tail` exist) | they build or take apart strings; bottom-up Datalog over strings cannot, and must not loop |

Everything above that line becomes rules: which call shape is a route, which callee is a client, which argument is
the name of an event.

## New relations

Proposed base relations, all read-only and reserved like the current ones:

| relation | rows | source |
|---|---|---|
| `node(Id, Kind, File, Start, End)` | every syntax node (gaps left out); `Kind` is the grammar's node name, `Start`/`End` byte offsets | layer 1 |
| `child(Parent, Index, Child)` | the `Index`-th syntax child of a node, gaps not counted | layer 1 |
| `text(Id, Token)` | the text of every token node | layer 1 |
| `literal(Id, Value)` | the cooked value of a string literal with no substitution | layer 1, per language (escapes differ) |
| `resolves(Ref, Decl)` | an identifier or callee node and the declaration it names | the resolver's export |
| `encloses(Construct, Node)` | the innermost construct holding a node | constructs and layer 1 |
| `manifest(File, Key, Value)` | declared facts of a project file: `name`, `dependency`, `main`, `exports` | layer-1 config files (`syn.Config`) |
| `region(Host, Lang, Child)` | a `Region` node of a host and the root of its embedded tree | layer 1 |

Notes:

* **Ids.** A node id is `<file>#<pre-order index>`, the index NSYN items already have. It is stable for one snapshot,
  which is all a derivation needs; facts keep their path and site, never a node id.
* **No field names.** NSYN does not store tree-sitter fields, so a rule says "the callee" as `child(C, 0, Callee)` of
  a `call_expression`. That is what the Lean code does today (`(f.kids c)[0]?`). If rules turn out unreadable, the
  exporter can add fields as a separate relation without touching the blob format.
* **Declarations outside the store.** Today a callee declared in a library file makes no fact, because only code in
  the store has constructs. An extractor for a library's API needs those declarations by name, so `resolves` gives a
  declaration id for library symbols too: `lib:<package>:<qualified name>` (`lib:@acme/events:EventBus.emit`).
* **`encloses` is `@enclosing` as a relation.** `commit-facts` already computes the innermost construct of a site;
  exposing it lets a rule name the source of a fact the same way a fact file does.
* **Constructs stay.** `construct` is unchanged; `encloses` and the construct's span link it to nodes. A rule that
  needs a construct's node joins on the span.

## Extractors as rule files

One rule file per concern, committed to the store. Sketches; the examples are a generic shop app.

**Committed heads carry a site.** A rule file's header lists the relations it exports; only those are committed, and
helper relations stay local. The last column of an exported head is the matched node (`Site`), the node a reviewer
should open. `derive` turns it into file and line, checks it against layer 1 as `commit-facts` does a site, and fills
`how` with the producing rule (see "Provenance"). The Derives column below leaves the site out for brevity.

| Extractor | Pattern | Derives |
|---|---|---|
| events | a call whose callee resolves to an events client's `emit`, first argument a string literal; a subscription `on(name, handler)` | `emits(Fn, "orders.created")`, `handles_event(Handler, "orders.created")` |
| auth per route | a route handler registered inside (or chained after) a call to a guard: `authenticated`, `authorize*` | `guarded_by("GET /items/{id}", Guard)` |
| cross-package calls | an import specifier whose text equals some package's manifest `name` | `imports_pkg(File, "@acme/db")`; `calls` follows `resolves` into that package's constructs |
| SQL | an SQL region (or a string the SQL built-in parses) inside a function | `reads(Fn, "orders")`, `writes(Fn, "users")`; migrations give `table("orders")` |
| infrastructure (HCL) | resource blocks, their image, environment and network attributes | `resource`, `image`, `env_var`, `connects(A, B)` |
| HTTP clients, wrappers, locators (migration) | what `Query.lean` hard-codes today | the same `consumes`, `provides`, `locates`, `shows` rows |

**Events.** The emitting side; the handler side is the same shape on `on`.

```
% exports: emits, unknown_emits
% a call of the events client's emit with a literal name
emits(F, Name, C) :-
  node(C, "call_expression", _, _, _), child(C, 0, Callee),
  resolves(Callee, "lib:@acme/events:EventBus.emit"),
  child(C, 1, Args), child(Args, 1, A), literal(A, Name),
  encloses(F, C).

% near-miss: the method is named emit but did not resolve to the client
unknown_emits(F, C) :-
  node(C, "call_expression", _, _, _), child(C, 0, Callee),
  node(Callee, "member_expression", _, _, _), child(Callee, 2, P), text(P, "emit"),
  !resolves(Callee, _), encloses(F, C).
```

**Auth per route.** The handler constructs already exist (`GET /items/{id}`, named from the registration); the
guard is another argument of the same registration, `app.get("/items/{id}", authenticated, handler)` or
`authorize("admin")`.

```
% exports: guarded_by, unguarded
% the registration call whose arguments hold the handler
registration(Reg, Route) :-
  provides(Route, _), node(H, "arrow_function", _, _, _), encloses(Route, H),
  child(Args, _, H), child(Reg, 1, Args), node(Reg, "call_expression", _, _, _).

guard(A, G) :- node(A, "identifier", _, _, _), text(A, G), G = "authenticated".
guard(A, G) :- node(A, "call_expression", _, _, _), child(A, 0, C), text(C, G), starts_with(G, "authorize").

guarded_by(Route, G, A) :- registration(Reg, Route), child(Reg, 1, Args), child(Args, _, A), guard(A, G).
unguarded(Route, Reg) :- registration(Reg, Route), !guarded_by(Route, _, _).
```

A guard installed on a whole router (`router.use(authenticated)`) is one more rule joining the router's `use` calls to
its registrations; `unguarded` is the question a reviewer asks.

**Cross-package calls.**

```
% exports: imports_pkg
imports_pkg(File, Pkg, I) :-
  node(I, "import_statement", File, _, _), child(I, _, Src), literal(Src, Pkg),
  manifest(_, "name", Pkg).
```

With `resolves` reaching into the package's own files (the resolver follows the workspace link), the existing
`calls` rows already cross the boundary; `imports_pkg` is what lets a query ask which packages depend on `@acme/db`
when resolution did not reach.

**SQL.** Embedded SQL is the case for `region`: the host never learns SQL, and the SQL dialect's own relations
(`sql_reads(Stmt, Table)`, `sql_writes(Stmt, Table)`, from its layer-1 links) are joined through the region to the
host's enclosing function. Today SQL only becomes a region inside Markdown code blocks; a string literal in a host
language is found by a per-language script (`plugins/sql/rust-links.sh`) that parses it with the SQL grammar. Making
host string literals that parse as SQL into regions (or giving the SQL parse as a built-in over `literal`) is a
prerequisite of this file.

**Infrastructure.** HCL has no pinned grammar yet; until it does, this file is a plan. The rules are plain pattern
matches on blocks and attributes; the only built-in needed is the string evaluation of interpolations.

## Where it gets soupy, and guardrails

### Value construction through helpers

The URL expander follows identifiers to their declarations, concatenates `+` and template parts, takes the default of
`a ?? "/x"`, reads a property of a constant object, and calls a local path helper, with a fuel of 12. Recursion over
expressions is fine in Datalog: `value_of(Node, Decl)` through `resolves` is a plain join. Building a new string is
not: today's Datalog has no string constructor, and adding one makes the Herbrand universe infinite, so a fixpoint
may never come. Strings built from parts are the IR language's terms (tier 2 of `multi-level-ir.md`), not tier 1.

Guardrail: string evaluation stays a bounded built-in, `eval_string(Node, Value)`, with the depth bound inside and
`{}` for the parts it cannot know, as today. Rules decide which node to evaluate; the built-in does the evaluating.

### Scale

A syntax tree as rows is large: a node row per syntax node, a child row per edge, a token row per token, for every
file. For a mid-size monorepo we estimate hundreds of MB, against tens of MB for the facts; neither figure is
measured yet (build order, step 1). An extractor written as
`node(C, "call_expression", ...)` is a full scan of every node unless the evaluator has an index.

Guardrails:

* index `node` by kind and `child` by parent (and by child, for the walk upward); `encloses` is precomputed;
* materialise a kind's rows on demand: a program that never names `jsx_text` never loads it;
* restrict a rule file to its languages (`node` of TypeScript files only), declared in the file's header.

### Silent failure

A rule that matches nothing looks exactly like code with no such facts. One wrong field (the filter compares a node's
kind where it meant its text, or the declaration's file where it meant its name) and an extractor yields an empty
relation and a clean report. This has happened: an extractor whose filter compared the wrong field matched nothing,
and the store looked complete.

Guardrails:

* **Every extractor also emits near-misses as `unknown`.** The pattern is: the cheap part matched (the callee's name
  is `emit`), the precise part failed (it did not resolve to the client). The `unknown_emits` rule above is the
  shape; `Query.lean` already does this for every unresolved call.
* **Zero is a query.** `fired(Rule, N)` counts each rule's derived rows; a rule file whose rules give zero on a
  snapshot where its language is present is reported. Each rule file carries a fixture with expected rows, checked
  like the `#guard`s and `plugins/query/examples.sh` today.

### Ordering and stratification

Extractor rules feed each other: cross-package `calls` feeds `emits` (an emit through a helper in another package),
`provides` feeds `guarded_by`. Within one Datalog program that is ordinary stratification and the evaluator already
refuses cycles through negation. Across rule files it is not: two files evaluated separately see each other's output
only if one runs first.

Guardrail: all extractor files of a snapshot are evaluated as one program, so stratification is computed over the
whole set; or, if that is too large, in declared passes (resolution-level rules, then behaviour, then system), each
materialised in memory before the next within the same run and refused if a later pass is read by an earlier one.

Rules never read their own committed output. Derived rows are stored apart from the base facts ("How rules are
stored and run"), and `derive` does not load them: rules see each other's results only through relations of the
same program.

### Provenance

A wrong fact must lead to its rule. Every derived fact records the rule file, the rule's line and the store version
of the file, in the `how` field that today holds `checker-symbol`, `fetch-wrapper` or `route-registration`:
`rule:events.dl:4@<object id>`. The site is the layer-1 span of the head's `Site` node, so a reviewer opens both the
code and the rule. Full derivations (`why`) are listed as not yet built in `query-datalog.md` and are a later step.

## How rules are stored and run

* **Stored as objects.** A rule file is a content-addressed object of the store, versioned like source: a snapshot
  names the rule files it was derived with, so a change to a rule is a new derivation and a diff of its facts
  (whether it is also a new snapshot id is open, below).
* **Run after ingest.** `noema-query derive --repo R` evaluates every rule file over the base relations and commits
  the exported rows through the same path as `commit-facts` (sites checked against layer 1), but into their own
  relations, `derived(Rel, Src, Dst, How, File, Line)` and `derived_unknown(Rel, Src, Hint, Reason, File, Line)`,
  never into `fact` and `unknown`. Queries read them through the prelude, which unions both sources; `derive` itself
  never reads them back.
* **Full re-derivation.** Each `derive` run replaces every derived row of the snapshot from scratch. Incremental
  maintenance (re-deriving only what a changed file touches) is deferred: with negation and aggregates it needs
  deletion handling (DRed or counting), and it is not worth building before the full run is measured too slow.
* **Or on demand.** A rule file can also be passed to `noema-query datalog` with the query, for trying a rule before
  committing it.
* **Side by side during migration.** Lean plugin facts (`fact`) and rule facts (`derived`) coexist. Before a Lean
  extractor is retired, both run on the same corpus and their rows are compared one for one (as
  `plugins/query/examples.sh` compares `callers-cents.dl` with the engine today); a difference is either a rule bug or
  a Lean bug, and is settled before the switch.

## Open questions

* **Pinning rule versions to snapshot ids.** Decided (NM-19, decision 2): the rule set's id is kept beside the
  snapshot id. Every derived row carries it, and `q.derivation` records it with the id of the inputs the run read.
* **Determinism of derived rows.** Built (NM-22): rows are sorted on their text and their ids made unique before
  commit, and `derive` prints the SHA-256 of that text. Two runs over the Quarry store give the same digest; the
  `Derive.lean` guard derives over base rows in two orders and compares digests.
* **Scale.** Measured on the Quarry store: `docs/design/csharp-parity.md`, "Measurements".

## Build order

1. **Expose syntax and resolver relations to Datalog**: `node`, `child`, `text`, `literal`, `encloses`, `resolves`
   (library declarations included), with indexes by kind and parent. Measure the size and load time on a real corpus.
2. **Auth per route and events** as the first two rule files: pure pattern rules, no new built-ins, each with its
   near-miss `unknown` rules and a fixture.
3. **Cross-package calls**: `manifest` facts from package manifests, `imports_pkg`, and `resolves` across workspace
   packages.
4. **SQL** through regions: host string literals that parse as SQL become regions (or an SQL built-in over
   `literal`), joined to the SQL dialect's relations.
5. **Infrastructure**: an HCL grammar pin, then resources, images, environment and network rules.
6. **Migrate the TypeScript plugin's HTTP, wrapper and locator logic** to rules, with `eval_string` replacing the
   expander, comparing old and new facts on the same corpus before the Lean path is removed.

Steps 1 and 2 already show the loop: a new library's knowledge added without a build, with its silent failures
visible.
