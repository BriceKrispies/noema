# Native branch queries (WG-7138)

A branch is one arm of a Noema kernel `ite` or `case`. Ask about a stored
definition, or scan the selected snapshot for contradictory paths.

```sh
noema-query --db demo.db branches --all --dead
noema-query --db demo.db branches paths.range
noema-query --db demo.db branches paths.range --cases samples.json > report.json
noema-query --db demo.db branches paths.range --verify report.json
```

Add `--base REV` to select a historical revision number. Use the same
`--dead` filter when replaying a filtered report. A branch identity consists
of the snapshot, definition and structural path. `T` and `F` record which
arm was taken. `case:0` selects constructor zero. Paths refer to native
expressions, including code the translator generated. A path can move after
an edit.

## Example

Save the following as `demo.noema` and run
`noema-lang commit --db demo.db --in demo.noema --author example`.

```noema
module paths.
def $range :: arrow(int, [], int).
$range(X) := ( prim(intLt, [lit(int(10)), X]) ->
    ( prim(intLt, [X, lit(int(5))]) -> lit(int(0)) ; lit(int(1)) ) ; lit(int(2)) ).
```

Use these inputs in `samples.json`.

```json
[{"id":"ten","args":[10]}, {"id":"eleven","args":[11]}]
```

| Arm | Result | Evidence |
| --- | --- | --- |
| `root/body/T` | witnessed-reachable | eleven |
| `root/body/F` | witnessed-reachable | ten |
| `root/body/T/T` | proven-unreachable | `root/arg ≥ 11` and `root/arg ≤ 4` |
| `root/body/T/F` | witnessed-reachable | eleven |

With only the first input the outer true arm is **unobserved**. Without
completed samples it is **unknown**. The impossible arm keeps its
contradiction in both queries. A witnessed contradiction stops the query
with an error.

## Evidence and scope

Each branch carries its enclosing conditions, normalized necessary facts,
a conflicting pair when one exists, and the IDs of executions that entered
it. A witness proves entry even if execution later throws. Repeated hits
appear in order in the case trace. The native command accepts JSON integers,
booleans, strings and null (unit) for monomorphic scalar arguments and
optional ordered `answers` to effects. It checks argument and answer types.
Each segment has 200,000 steps, with up to 128 answers. A trace holds at most
4,096 entries. Truncation, missing answers and fuel exhaustion are explicit.
Incomplete runs alone cannot turn a missing observation into a verdict.

`--verify` takes the inputs from the saved report, recomputes both static
evidence and execution on the selected revision and compares the whole
result. This checks reproducibility. It does not authenticate who selected
the inputs.

The checker reasons about exact unbounded integer comparisons with constants,
Boolean variables, negation, necessary conjuncts, literal results, constructor
tags and repeated identical tests in an unchanged environment. The last
rule requires the kernel checker to derive a Boolean with an empty effect
row. The analysis forgets variable positions across pattern bindings and
drops repeated-test assumptions at each binder. Unknown calls, missing
callers and missing tests do not establish dead code. Floating-point and
wrapping operations do not use integer bounds.

`Noema.Query.Branches.clash_sound` proves that a conflicting pair of
normalized bounds cannot hold for one integer. The binding analysis and
execution observer have separate differential tests in `scripts/test.sh`.
The observer places temporary markers on arm entry and removes them before
the reference machine steps. It never commits a probe.

## Datalog

The base relations are computed on demand from the current stored snapshot.
Use this rule with `noema-query --db demo.db datalog FILE`.

```prolog
dead(D, Edge, Binding, Left, Right) :-
  native_branch(D, Edge, _, "proven-unreachable"),
  native_conflict(D, Edge, Binding, Left, Right).
? dead(D, Edge, Binding, Left, Right).
```

`native_branch(D, Edge, Arm, Status)` supplies static verdicts only.
`native_guard(D, Edge, Ancestor, Arm, Test)` includes the path's own test.
Join on both definition and edge. Use the translation relation to restrict
the answer to source-backed definitions on a stored project.

```prolog
source_dead(File, Line, D, Edge) :-
  fact("translation", _, D, _, File, Line),
  native_branch(D, Edge, _, "proven-unreachable").
? source_dead(File, Line, D, Edge).
```

The line identifies the declaration. Use the JSON command with D for the
full path and with samples for dynamic evidence.

## Stored TypeScript

```sh
noema-ts project runtime --db web.db --repo web branches src/widgets/load.ts:resolveWidgetName --cases plugins/typescript/agreement/web.cases.tsv
```

The adapter runs the selected TSV cases, including calls through other
entry points, with their recorded host answers. It compares each outcome
and request log against an uninstrumented run. Each trace carries the
SHA-256 of the input line. The origin locates the source declaration.
Native arms do not necessarily correspond one-to-one with source branches.
In particular a TypeScript `number` is not a Noema unbounded integer.
