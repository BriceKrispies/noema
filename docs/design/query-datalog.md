# Datalog over the query index

## Requesting facts as a query needs them

```sh
noema-query --demand DIR datalog -e '? preview_measure(N,"left").'
noema-query --demand DIR --scope left --scope right datalog -e '? preview_measure(N,K).'
```

A provider advertises a finite set of keys and families of relations for one
immutable snapshot. A key can represent a file, package or other unit. Each
family is either global or available separately for every key. A query requests
one complete block per required family and key. The provider can compute several
relations together without requiring other families to run.

`NoemaShell.Demand` plans over the prepared Datalog program, including rule
bodies, negation and aggregates. A string literal in a declared partition column
selects one key. An open occurrence or a relation without such a column requires
the whole family. Output ordering and limits never truncate required inputs.
Repeat `--scope KEY` to restrict the partition universe explicitly. Global facts
still cover the whole snapshot. A literal outside the selected scope is an error.

The producer owns a fresh directory. Its `catalog.json` has this shape.

```json
{"schema":"noema.demand.v1","snapshot":"one","producer":"metrics",
 "keys":["left","right"],
 "groups":[{"partitioned":true,
            "relations":[{"name":"preview_measure","arity":2,"key":2}]}]}
```

The `key` field is a one-based column, or zero when pruning by that relation
would be unsound. Group and key indices are zero-based. Only numeric indices
become paths. A global group uses index zero. The client signals a cache miss
by creating an empty `requests/0-0` file. The producer atomically publishes
`blocks/0-0.json` with all declared relations in order, including empty ones.

```json
{"schema":"noema.demand.block.v1","snapshot":"one","producer":"metrics",
 "id":"0-0","scope":"left",
 "relations":[{"name":"preview_measure","arity":2,"rows":[[3,"left"]]}]}
```

The provider publishes `status.json` with the producer and snapshot identities
and a state of `opening`, `serving`, `checked-inputs`, `closed` or `failed`.
Readers wait for every required block, subject to `--wait-ms` (default 180000).
A closed source can answer from its existing blocks. Failed sources, missing
blocks, mixed identities and malformed rows cause an error. A provider must
supply complete rows for each advertised partition. The checks on the wire
cannot establish that a compiler or other producer satisfies that contract.
The results are read-only observations, isolated from committed revisions.

`runtime/demand/node.cjs` implements the producer side. Supply a callback per
family and call `drain()` between checks or `serveUntil()` while idle. An
undefined result defers a block until a check has finished. An empty relation
is a positive assertion of completeness. See `scripts/check-demand.cjs` for a
provider that has no language dependency.

## Stored indexes

`noema-query` answers fixed questions (`callers`, `effects`, `users`, `readers`) with hand-written functions over the
index of one snapshot (`Noema/Query/Index.lean`). Questions about a whole program (which bodies are duplicated, which
functions are called most, which are longest, which effects a package reaches) are joins, groups and counts over the
same index. This note fixes a small Datalog for them (owner decision, 2026-12-09): the index's constructs and facts
are relations, a question is a set of rules, and every answer is computed from the store only.

## The language

```
% the most-called functions outside tests
hot(F, N) :- construct(F, _, _, _, _), N = count A : (calls(A, F), !test(A)), N > 0.
test(A)   :- construct(A, _, File, _, _), contains(File, "/test/").
? hot(F, N) order by N desc limit 10.
```

* **Terms**: a variable (starts with an upper-case letter or `_`; `_` alone is a fresh wildcard), a string `"..."`
  (escapes `\"`, `\\`, `\n`, `\t`), a natural number.
* **Rule**: `head :- literal, ..., literal.` A fact is a rule with no body; it must be ground.
* **Literals**, read left to right:
  * `p(t, ...)`: a relation, base or derived;
  * `!p(t, ...)`: negation; every variable in it must already be bound;
  * `E1 op E2` with `op` one of `= != < <= > >=`. `X = E` binds `X` when `X` is unbound and `E` is bound. Expressions
    are terms joined by `+` and `-` on numbers (`-` stops at zero);
  * `N = count X, Y : lit, ...`: the number of distinct `(X, Y)` the inner literals give for the bindings so far.
    `sum V : ...` adds numbers; `min V : ...` and `max V : ...` take the least and greatest value, numbers before
    strings, and give no row for an empty set. Without parentheses the inner literals run to the end of the rule;
    `N = count X : (lit, ...), more` ends them at `)`;
  * built-in tests on strings: `starts_with(S, P)`, `ends_with(S, P)`, `contains(S, P)`, and `segments(Path, N, P)`
    (`P` is the first `N` segments of a `/` path); `strip_suffix(S, X, R)` (`R` is `S` without the suffix `X`) and
    `split_at(S, Sep, H, T)` (`S` split at the first `Sep`) bind their last arguments (NM-27);
  * `route_match(R1, R2)`: two routes `[prefix:]VERB /path` agree: the same prefix, the same verb or `*`, the same
    number of segments, each equal or `{}` on either side (a route template against a concrete path).
    `route_tail(R, N, T)`: `T` is `R` without its first `N` path segments (what a gateway that strips a prefix forwards).
  * `inside(Node, Ancestor)`: both bound; `Node` lies within `Ancestor`'s byte range in the same file.
  * value built-ins (NM-22), each binding its last argument from the others: `eval_string(Node, S)` (the string an
    expression evaluates to, depth 12: its `const_value`, its `literal`, a template's text with `{}` for each hole, the
    parts of `+` and of parentheses, a call of a member the program declares in `fold_member(Member, Kind)` folded over
    its `arg` values (Kind `concat`, `join` with the separator first, `format` with the format text first and `{k}`,
    `{k,align}`, `{k:spec}` replaced), the single value assigned to what it `resolves` to; any other part is `{}`;
    a rule naming `eval_string` reads the whole of `fold_member`, so it sits in a later stratum (NM-37)),
    `route_join(A, B, R)` (`B` under the prefix `A`; `~/` drops the prefix), `route_fill(T, Name, Value, R)` (every
    `[Name]` and `{Name}` of `T` replaced, and every parameter `{Name:constraint}`, `{Name=default}`, `{Name?}`),
    `route_norm(T, P)` (the compared form of a route path: a leading `/`, no empty or `~` segment, each `{...}` as `{}`;
    NM-27), `display(Ref, S)` (a `tref:` without the prefix and `global::`). `lower(S, L)` (`L` is `S` in lower case, the compared
    form of a key a binding declares case-insensitive; NM-39) is idempotent, so it builds no new strings in recursion.
    `eval_string`, `route_join`, `route_fill`, `route_norm` and `display` build strings: a rule naming one may not be in a recursive
    component (`datalog.constructs_in_recursion`), so the strings a program can make stay finite
    (`Noema.Query.Datalog.evaluate_no_constructs_in_recursion`). `sql_touch(Text, Kind, Name)` is not a built-in:
    the pure evaluator cannot run the SQL plugin's parser, so it is a base relation of rows that
    `plugins/sql/touch.sh` commits between two `derive` passes (NM-30).
* **Query**: `? p(t, ...) [order by V [desc], ...] [limit N].` Rows are printed tab-separated, sorted by every column
  unless `order by` says otherwise.
* Comments run from `%` to the end of the line.

## Meaning

Stratified Datalog with aggregation. A relation used under `!` or inside an aggregate must be computed in an earlier
stratum than the rule that uses it; a program where it cannot be is refused (`datalog.unstratifiable`, naming the
cycle). Each stratum is computed bottom-up to its fixpoint, semi-naively. Every rule must be safe: each variable of the
head, of a negation, of a comparison other than a binding `=`, and of an aggregate's result is bound by an earlier
literal (`datalog.unsafe`, naming the variable). Evaluation has a fuel bound on rounds; running out is a named refusal
(`datalog.fuel`), never a partial answer.

Base relations, from the index (the predicates are reserved and cannot be heads):

| relation | rows |
|---|---|
| `construct(Name, Kind, File, StartLine, EndLine)` | every construct; an unlinked one has an empty file and zero lines |
| `fact(Rel, Src, Dst, How, File, Line)` | every resolved fact (`calls`, `effect`, `consumes`, `provides`, `navigates`, `reads`, `writes`, ...); in TypeScript a route registration `.get("/p", handler)` makes `provides` (how `route-registration`), an HTTP client call on a path `x.post(`${base}/p`)` makes `consumes` (how `http-client BASE`) and `x.goto(path)` makes `navigates`. A URL built from constants, helpers, `a ?? "/default"` and properties of a constant object is expanded across files; `new Request(url)` counts as a request, and a function that passes its first parameter to a fetch wrapper is a wrapper. A rendered component `<Foo/>` is a `calls` (how `jsx-element`); a call through an interface member is a `calls` of the one same-named function in the declaring file (how `interface-member`). Text a user reads makes `shows` (`ui:Text` from JSX text, `aria-label`/`label`/`title`/`placeholder`/`alt` attributes and `label`/`title` properties; `ui-testid:ID` from `data-testid`), and a test locator (`getByRole(r, {name})`, `getByText`, `getByLabel`, ... `getByTestId`) makes `locates` of the same; a pattern name is an unknown `locates` |
| `unknown(Rel, Src, Hint, Reason, File, Line)` | every relation no link step could resolve, with its reason |
| `fact_span(Rel, Src, Target, Evidence, Status, File, SL, SC, EL, EC)` | each resolved or unknown fact with its complete source span. Status is `resolved` or `unknown`. The latter carries the target hint and reason. Coordinates use one-based lines and UTF-8 byte columns with an exclusive end. |
| `body(Name, Hash)` | the SHA-256 of a construct's tokens, comments and layout left out, and every token equal to its own short name left out, so two copies under different names agree |
| `file(Path)` | every layer-1 file |
| `node(Id, Kind, File, Start, End)`, `child(Parent, Index, Child)`, `text(Id, Token)`, `literal(Id, Value)`, `region(Host, Lang, Child)`, `encloses(Construct, Node)` | the syntax relations of layer 1 (`Noema.Query.SynRel`, `docs/design/extractors-as-rules.md`); a node id is `<path>#<pre-order index>` |
| the resolver relations: `decl`, `type_kind`, `modifier`, `inherits`, `implements`, `implements_direct`, `type_ref`, `type_ref_arg`, `type_param`, `overrides`, `implements_member`, `member_type`, `param`, `attribute`, `call`, `call_type_arg`, `receiver`, `arg`, `value_type`, `const_value`, `assign`, `lambda`, `catch`, `catch_filter`, `throw`, `guard`, `metric`, `resolves`, `manifest` | the `row` lines exporters commit (`Noema.Query.Relations`, `docs/design/csharp-parity.md`); `resolves` also holds every `call` site and target |
| `decl_hash(Sym, Tokens, Text)`, `decl_part(Sym, Index, Kind, Tokens)` | the hashes of each `decl` row's node: the SHA-256 of its tokens (layout and comments left out) and of its exact bytes, and the token hash of each syntax child (comments left out) with its kind (NM-34, change impact) |
| `derived(Rel, Src, Dst, How, File, Line)`, `derived_unknown(Rel, Src, Hint, Reason, File, Line)` | the rows of the last `derive` (`Noema.Query.Derive`) |
| `fired(Rule, N)` | each rule's row count in the last `derive`, the rule named `<file>:<line>` |
| a declared head of the last `derive`, under its own name and columns (`route(Handler, Verb, Path, Site)`) | the typed rows a rule file declares with `% schema:` (`q.DRows`, NM-37); read by query programs, never by `derive` |

Relations are made on demand: a program gets the rows of the relations it names and those its built-ins read. When
every `node` literal names its kind, only nodes of those kinds are made.

The anonymous function a test registrar (`test`, `it`, `describe` and their modifiers) or a route registration takes is a construct, named `test(title)` or `GET /path`, so tests and handlers can be sources of facts.

A prelude of rules names the common relations: `calls(A, B)`, `effect(A, E)`, `consumes(A, E)`, `provides(A, E)`,
`reads(A, X)`, `writes(A, X)`, `lines(F, L)`. Each of the six relations unions the link steps' `fact` rows and the
`derived` rows of the same name, which include the edges a declared head is lowered to (`% lower:`). `derive` itself
runs without the prelude, so rules never read derived rows. Inside one `derive`, the edges its own declared heads are
lowered to are the reserved relation `lowered(Rel, Src, Dst, Site)` (NM-25): the rules that read it run in a second
pass over the first pass's relations, and a lowered head that reads `lowered` is refused (`derive.lowered_cycle`).

## Where it lives

The language, its evaluation and the base relations are pure core (`Noema/Query/Datalog/Syntax.lean`, `Eval.lean`,
`Base.lean`): nothing in them knows a language, and their checks are `#guard`s that run in `lake build`.
`noema-query --db DB [--repo R] datalog FILE...` (or `-e TEXT`) loads the index once and answers every query of the
programs, each answer after a `### line N: relation` header and followed by its row count; `--stats` prints the size
of each base relation and the load and answer times. `noema-query --db DB derive --repo R [--rules DIR]` evaluates
every rule file under `rules/` as one program and commits the derived rows (`docs/design/extractors-as-rules.md`);
`--check` compares each file's rows with its `.expected` fixture instead, `--write-expected` writes them. A helper
belongs to its file, except the relations a file names under `% roles:`: any file may add rules to a role and none
exports one, so framework binding files fill the roles the shared files in `rules/common` read (NM-35).

`noema-query --db DB [--repo R] impact --base REV --head REV [--rules DIR] [--check | --write-expected]` compares two
revisions of the store (a number or a branch name; `branch.create` names one). It evaluates the comparison files under
`rules/` (header `% compare: base head`, which `derive` leaves out) over both snapshots at once: every base relation and
declared head of a snapshot is read under its side's prefix (`base_decl`, `head_sink`), and the exported heads are printed
one row per line (`Noema.Query.Impact`, `rules/common/impact.dl`, `docs/design/csharp-parity.md`, "As built (NM-34)").

`plugins/query/datalog/callers-cents.dl` states `callers` (calls, and calls through HTTP endpoints) as rules;
`plugins/query/examples.sh` checks that it gives the engine's resolved rows one for one.

## Not yet

* An answer does not carry the derivation of each row (`why`); the base rows carry their file and line.
* `effects`, `users` and `readers` are not yet stated as rules, and the unresolved sections of the hand-written answers
  have no rule form.
* Most of a run's time is loading the snapshot, which every `noema-query` command pays; evaluation itself is seconds.
