# Datalog over the query index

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
    (`P` is the first `N` segments of a `/` path);
  * `route_match(R1, R2)`: two routes `[prefix:]VERB /path` agree: the same prefix, the same verb or `*`, the same
    number of segments, each equal or `{}` on either side (a route template against a concrete path).
    `route_tail(R, N, T)`: `T` is `R` without its first `N` path segments (what a gateway that strips a prefix forwards).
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

The anonymous function a test registrar (`test`, `it`, `describe` and their modifiers) or a route registration takes is a construct, named `test(title)` or `GET /path`, so tests and handlers can be sources of facts.

A prelude of rules names the common relations: `calls(A, B)`, `effect(A, E)`, `consumes(A, E)`, `provides(A, E)`,
`reads(A, X)`, `writes(A, X)`, `lines(F, L)`.

## Where it lives

The language, its evaluation and the base relations are pure core (`Noema/Query/Datalog/Syntax.lean`, `Eval.lean`,
`Base.lean`): nothing in them knows a language, and their checks are `#guard`s that run in `lake build`.
`noema-query --db DB [--repo R] datalog FILE...` (or `-e TEXT`) loads the index once and answers every query of the
programs, each answer after a `### line N: relation` header and followed by its row count.

`plugins/query/datalog/callers-cents.dl` states `callers` (calls, and calls through HTTP endpoints) as rules;
`plugins/query/examples.sh` checks that it gives the engine's resolved rows one for one.

## Not yet

* An answer does not carry the derivation of each row (`why`); the base rows carry their file and line.
* `effects`, `users` and `readers` are not yet stated as rules, and the unresolved sections of the hand-written answers
  have no rule form.
* Most of a run's time is loading the snapshot, which every `noema-query` command pays; evaluation itself is seconds.
