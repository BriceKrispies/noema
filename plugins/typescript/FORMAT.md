# TypeScript and JavaScript plugin: formats and the agreement oracle

## Stored runtime (WG-7135)

`project ingest` publishes writer inputs, compiler facts, kernel definitions,
the JavaScript runtime and their links in one checked transaction. The first
JSON line reports `runtimeComplete` and `runtimeRefusal`. A named translation
refusal keeps the source and checker model available. No partial program is
executable. A checked edit cannot turn a complete program into a refused one.
For a store made before this format, ingest again from verified project inputs.

After ingest, the following commands need only the built executable, database
and any explicit test cases. Add `--base REV` after `--repo web` to use a
historical revision.

```sh
noema-ts project runtime --db web.db --repo web status
noema-ts project runtime --db web.db --repo web export > stored.noema
noema-ts project runtime --db web.db --repo web origins src/widgets/load.ts
noema-ts project runtime --db web.db --repo web read src/widgets/load.ts:resolveWidgetName
noema-ts project runtime --db web.db --repo web effects src/widgets/load.ts:loadWidget
noema-ts project runtime --db web.db --repo web branches src/widgets/load.ts:resolveWidgetName --cases plugins/typescript/agreement/web.cases.tsv
noema-ts project runtime --db web.db --repo web observe --cases plugins/typescript/agreement/web.cases.tsv
```

See [native branch queries](../../docs/design/native-branches.md) for path conditions, witnesses and replay.

The stable key uses the project-relative file and the path of enclosing
declarations and roles. Siblings of the same role can move when reordered.
Always use the snapshot-bound edit target. A local translator key such as
`closure:373` is meaningful only in the revision that produced it.
`origins` accepts a file, writer object, construct, checker symbol or definition.
Offsets are UTF-16 offsets. The writer span uses one-based UTF-8 byte columns.
A declaration without a unique checker symbol retains a separate runtime
construct. Generated dispatch and library support use project-local bindings.
The program export recovers the unit's local names for the reference machine.

Use the ordinary query engine to find checker declarations linked to
host-capable definitions in a file.

```sh
noema-query --db web.db --repo web datalog -e 'host(S) :- fact("origin",C,S,_,"src/widgets/load.ts",_), fact("translation",C,_,_,_,_), fact("effect",C,"effect:js.host",_,_,_). ? host(S).'
```

`effect` is a possible effect from the definition type. `dependency` includes
references to functions passed as values. `requestDependencies.paths` gives a
reference path to each recognized host request helper and stops at dynamic
dispatch. `openDispatch`, the separate module initializer and the compiler's
unresolved sites restrict what one can conclude. An empty path list cannot
prove purity. The runtime never invokes a live browser or network service.
An observation binds the snapshot and revision to the SHA-256 of the input
case line, including its host answers. Its outcome includes the ordered
request trace. Missing answers produce `nohost`.

Each inventory binds its compiler inputs, rules, host protocol, types,
definitions, generated code, source facts and mappings to canonical content
IDs. Changing the inventory requires the checked producer. A fresh canonical
import checks internal consistency and assumes a trusted source. Run
`project verify` with the pinned compiler to reproduce the inventory.
This rebuild also checks effect summaries from scratch. On checked edits
the dependency certificate permits reuse of summaries whose transitive
kernel references are unchanged. Compiler checking and translation still run
for the whole compilation unit. The edit receipt reports the reuse count.

Run `python scripts/check-typescript-runtime.py` for detached execution,
comparison with the live translator, revision isolation and replay.
`scripts/check-typescript-native.py` exercises the inverse and its reversal.

## Editing native TypeScript definitions (WG-7069, WG-7070)

The project commands below accept a Noema definition as the edit. The project
remains the single store of record. A checked native read independently translates its verified writer
inputs and returns the definition, its revision identity, parameter reads,
editable result sites, direct callers and a count of unresolved calls across
the project. A preview verifies the new meaning and shows the source line
that would change. Apply repeats the checks, compares the entire preview
and commits the source and regenerated queries together. Checkout is separate.

Build `noemats`, `noemaquery`, `noemalang` and `noemasandboxdemo`. Use the
pinned compiler and Node installation with the Windows sandbox executable
next to `noema-ts`. Run from the repository root. This example uses a fresh
database and the direct widget cases. The full regression example, including
the host recordings and a reverse edit, is in
[check-typescript-native.py](../../scripts/check-typescript-native.py).

```sh
noema-ts project ingest --db web.db --repo web --root corpus/web
noema-ts project native-census --db web.db --repo web > census.json
noema-ts project native-export --db web.db --repo web > runtime.noema
noema-ts project native-read --db web.db --repo web --file src/widgets/load.ts --symbol resolveWidgetName > widget.json
```

Keep the returned `target` intact. It identifies the local store, project,
revision, snapshot, function, original definition and translator inputs.
Create a plan with that target, the edited `definition` string and a
`changes` object. Keys are case IDs. Each value is a pair of exact before
and after outcomes using the agreement encoding. Omitted cases must be
unchanged. This Python example changes only the result of the membership
test in the Noema equation.

```python
from pathlib import Path
import json

view = json.loads(Path("widget.json").read_bytes())
old = "app(ref(js.lib.includesV), X3, X1) -> X1"
new = "app(ref(js.lib.includesV), X3, X1) -> X5"
assert view["definition"].count(old) == 1
definition = view["definition"].replace(old, new)
pairs = {"w0124": ["laser-panel", "basic-card"],
         "w0126": ["laser-panel", "heavy-gauge"],
         "w0127": ["heavy-gauge", "basic-card"], "w0145": ["a", "d"]}
changes = {k: ["str:" + v.encode("utf-16be").hex() for v in pair]
           for k, pair in pairs.items()}
plan = dict(target=view["target"], definition=definition, changes=changes)
Path("plan.json").write_text(json.dumps(plan), encoding="utf8")
rows = Path("plugins/typescript/agreement/web.cases.tsv").read_bytes().splitlines()
key = b"src/widgets/load.ts:resolveWidgetName"
Path("direct.tsv").write_bytes(b"".join(r + b"\n" for r in rows if r.split(b"\t")[1] == key))
```

```sh
noema-ts project native-preview --db web.db --repo web --plan plan.json --cases direct.tsv > preview.json
noema-ts project native-apply --db web.db --repo web --plan plan.json --cases direct.tsv --receipt preview.json
```

Inspect `diff`, `callers` and `evidence` in the preview before applying.
Use the returned `rev` with `project write --base REV --db web.db --repo web
--out NEW_DIRECTORY`. To reverse an edit, read the new revision and submit
the old equation with reversed outcome pairs. Reusing a stale target fails.

### Choosing an edit

`native-export` prints the entire canonical Noema runtime, including the
library and generated dispatch definitions. It parses the text back and
checks every object before writing it. Keep the project store for exact
checkout. The runtime alone cannot recover comments, type annotations,
whitespace or other details erased by translation.

`native-census` prints and re-elaborates each source-backed definition.
Its summary separates readable equations from canonical object clauses.
Use a row's `file` and `key` with `native-read --file PATH --key KEY` to
inspect a lifted callback, method or module constant. Resolve keys again
after re-ingestion. A candidate means that the checked source has at least
one token the inverse can try. It carries no claim about which changes will
pass. Unchecked and suppressed files are excluded from the candidate count.

The following rules operate on one source owner per transaction.

- **Parameter results.** Named synchronous exports with simple typed
  parameters, strict null checks and an explicit string, number or boolean
  result can redirect one or more reads. Each `T` or `F` edge must agree
  with the compiler's return tree. The checker verifies the binding, flow
  type and identifier terminal before and after the edit. Renaming native
  binders consistently is a no-op. Receiver or guard rebinding is refused.
- **Literal expressions.** Change one or more booleans, finite nonnegative
  numeric terminals, strings or untagged template fragments inside an
  expression. Native doubles use unsigned IEEE 754 bits and native strings
  use hexadecimal UTF-16LE bytes. The example below changes an upper bound
  from six to five. An edited token must be recoverable with its original
  spelling on reversal. Other tokens retain their exact bytes.
- **Binary operators.** Change one operator within a supported precedence
  group, for example `>=` to `>`. The concrete compiler tree must differ
  only at the selected terminal.
- **Typed reads (WG-7071).** Select a different data field on the same
  receiver, or redirect a primitive value read to a visible parameter or
  earlier local constant. Both dot access and literal string indices use the
  same declaration check. The read can appear inside a call argument,
  expression or return value. Multiple independent lexical reads can change
  together, including two arguments that exchange places.

For a typed read, `expressions` includes the use's structural identity,
original declaration and alternate `choices`. These are compiler bindings,
so a shadowed name cannot select a hidden declaration. The new read must
have the same primitive type and resolve back to the original choice in
reverse. The checker compares the flow types of untouched references,
resolved call signatures, declarations and inferred computed keys. It follows
local constant uses to exclude guard, receiver, callee and write positions.
Dynamic receivers, getters, optional chains and unverified computed keys
are outside this rule. A TypeScript interface alone cannot establish the
runtime behavior of arbitrary objects. The behavior checks cover the
specific recorded inputs.

The `expressions` array lists possible source tokens. Equal literals may
share `candidatePaths`. The inverse tries up to 24 distinct proposals,
with at most 16 different scalar substitutions and 4,096 search steps.
Exhaustion, ambiguity and the absence of a match all refuse publication.
A proposal must reproduce the *entire* requested native program, preserve
compiler declaration output and pass the binding and restoration checks.
Inspect `edits` and `diffs` for the actual changes. The `delta` field lists
the structural changes when the native terms have compatible shapes.

### Lifted and inlined callbacks

Quarry's `weekendDays` filter occurs in both a lifted callback and its
enclosing function. Find the arrow in `src/settings.ts` with two numeric
terminals. Read that row and the `weekendDays` row, then change
`f64(4618441417868443648)` to `f64(4617315517961601024)` in both definitions.
Use the arrow as the primary target. Include the other definition in
`related`, an array of objects containing `key` and `definition`. Each
equation must preserve its signature, change its own body and match the
same source edit. Omitting an inlined copy fails whole-program comparison.

Set `witness` to true for an internal definition exercised through recorded
project entries. Supply the regression bundle described below. Every
changed entry needs an unchanged completed control at the same entry.
The evidence lists those entry points separately from direct calls.
Eligible exported equations also run directly without instrumentation for
cases with no host input. A replay must consume every supplied answer.

Run the three independent groups in
[check-typescript-expressions.py](../../scripts/check-typescript-expressions.py)
with the arguments `challenge`, `review` and `quarry`. They check independent
source and outcome fixtures, review counterexamples and full reversals.

### Runtime evidence

Include both a changed direct call and an unchanged control. To replay a
recorded project suite, also pass the same `--regression BUNDLE.json` to both
commands. Its `cases` field is the original cases TSV text, which must be
a prefix of the supplied rows. Its `baseline` is the recorded outcome TSV,
which must match one complete side. Its `importMap` contains the HTML for
the instrumented run. Its `supplemental` contains a completed host tape
for every recorded `nohost` stop in order, preserving the inputs and original
answers and suffixing each ID with `.complete`. Stops are negative controls.
The target also runs as a direct uninstrumented export selected by the
compiler's source-to-output mapping. Unknown callers and untested inputs
carry no behavioral guarantee.

### Obtaining typed observations (WG-7073)

Use `native-probe` on a checked, directly callable export. It generates up to
40 deterministic argument lists from the exported signature, including literal
unions, optional parameters, tuples, arrays and records. Comparisons against
constants supply additional boundary values. Provide `--cases` to replay a
specific batch against another stored project.

```sh
noema-ts project native-probe --db web.db --repo web --file src/router.ts --symbol matchRoute
```

The result contains the revision-bound `target`, input TSV in `cases`, pinned
Node result TSV in `baseline`, and observation hashes. The compiler checks
literal calls in a virtual module without running it. Each call must resolve
to the intended declaration. The emitted JS runs inside the sandbox, and
all results must match native execution. Unsupported signatures, invalid
arguments, incomplete host calls and mismatches fail the batch. The samples
do not exhaust the input domain. A probe alone earns no edit coverage.

For an edit, direct observations need a changed call and a distinct unchanged
call that type-check at both endpoints. Legacy stress cases remain part of
agreement even when they cannot establish this pair. Host-dependent entries
use explicit replay tapes and exact request traces. These are reported
separately. The checker binds receipts to the definition content, source,
symbol, compiler manifests, runtime and drivers in both directions.

### Measuring verified edits (WG-7072)

The coverage checker joins a fresh census with input and result recordings
and successful forward and reverse transactions. It checks the compiler
manifest and executable identity, call IDs, input hashes, declared changes,
unchanged controls and paired outcome hashes. A linked edit receives credit
only for the primary definition. The receipts come from trusted test runs
that check the actual checkout and restoration. They are not signed proofs.

To collect observations, point `NOEMA_TS_EVIDENCE` at a fresh JSONL file.
Run each command separately from the repository root under the heavy queue.

```sh
python scripts/check-typescript-native.py
python scripts/check-typescript-expressions.py quarry
python scripts/check-typescript-expressions.py outputs
python scripts/check-typescript-expressions.py replays
python scripts/check-typescript-expressions.py controls
python scripts/check-typescript-reads.py quarry
python scripts/check-typescript-witnesses.py --fixtures
python scripts/check-typescript-witnesses.py --out direct
python scripts/check-typescript-witnesses.py --host dom --out dom
python scripts/check-typescript-witnesses.py --host errors --out errors
python scripts/check-typescript-witnesses.py --host fetch --out fetch
```

Use a store ingested from the same Git archive as the tests. Here `web.db`
uses project name `web`. Multiple `--cases` and `--node` inputs pair in order.

```sh
python scripts/check-typescript-coverage.py --db web.db --repo web \
  --cases plugins/typescript/agreement/web.cases.tsv --node plugins/typescript/agreement/web.node.tsv \
  --cases plugins/typescript/adversarial/native/intervals.cases.tsv \
  --node plugins/typescript/adversarial/native/intervals.node.tsv \
  --cases direct/cases.tsv --node direct/node.tsv --evidence direct/evidence.jsonl \
  --cases dom/cases.tsv --node dom/node.tsv --evidence dom/evidence.jsonl \
  --cases errors/cases.tsv --node errors/node.tsv --evidence errors/evidence.jsonl \
  --cases fetch/cases.tsv --node fetch/node.tsv --evidence fetch/evidence.jsonl \
  --evidence "$NOEMA_TS_EVIDENCE" --out coverage.json
```

Each witness output directory must be fresh. The host cases predict the complete
trace, including requests made before an exception. Preview and apply check each
observation against both the sandboxed project and its native definitions in
both directions. To test receipt integrity, capture the `quarry` invocation of
`check-typescript-expressions.py` in a separate JSONL and run
`python scripts/check-typescript-receipts.py --census census.json --evidence quarry.jsonl`.

The `typescript` section counts every definition in TypeScript files, including
unchecked sources and definitions without a candidate. `verifiedWithTypedWitness`
counts those with a typed pair at a direct export, including linked equations.
Omit `--evidence` for an inventory with zero verified edits. The report
distinguishes direct observations, recorded replay at the target and
linked edits observed through another entry. A `noControl` row records
a rejected proposal where every completed observation would change.
This says nothing about a different proposal at the same site. A definition
with two distinct completed inputs can still lack a suitable unchanged
control, observable change or direct export. A missing recording at a key
does not exclude indirect execution through other entries. Run
`python scripts/check-typescript-reads.py fixtures` to exercise independent
binding, capture and receiver counterexamples outside the corpus.

## Checked project ingestion and store edits

Build `noemats` and `noemaquery`. Put the built executables on `PATH` and set
`TSLIB` to the pinned compiler's `lib` directory. Run these commands from the
repository root with a fresh destination for each checkout.

```sh
noema-ts project ingest --root corpus/web --repo web --db web.db
noema-query --db web.db callers allSlots
noema-query --db web.db references slotGrid
noema-query --db web.db types SlotCell
noema-ts project write --out web-original --repo web --db web.db
noema-ts project set-constant --file src/fees/flags.ts --symbol FeeFlag.Weekend --value 8 --repo web --db web.db
noema-ts project verify --repo web --db web.db
noema-ts project write --out web-edited --repo web --db web.db
```

Ingestion takes the program selected by `tsconfig.json`, its declarations and the
configuration files read by the compiler. Each stored source tree records compiler
node kinds, children in source order, decoded terminals and anchored lexical facts.
The native writer must reproduce every input before the source trees and cross-file
query graph are committed together. A dynamic call with an unknown runtime target
has an explicit unknown entry. A resolved TypeScript signature is independently
available through the `signature` relation in Datalog.
At each call or construction, `signature-count` gives the number of public
signatures on the callee type and `signature-return-type` gives the selected
signature's return type. A variable whose type names a class, interface or
type alias links to that declaration via `type-declaration`.

Follow `export-binding` from a module to its public name, then `binding-target`
to the original declaration. The binding carries its `binding-name` and each
applicable `export-space` (value, type, namespace). Import bindings record the
written module specifier, default/named/namespace form and explicit type-only
mode in `import-module`, `import-form` and `import-usage`.

Pass `--repo NAME` to `noema-query file-census`, `literals` or `datalog`
when selecting the project's token stream. The file census marks each
registered file as `plugin-source`. Literal searches and Datalog's `body`
hashes use the compiler's declaration spans and the native writer's tokens.

For a type alias or interface, `checker-property` enumerates named properties,
including properties of instantiated mapped types. `checker-symbol-property`
identifies a unique-symbol key by its declaration, with an explicit unknown
if the checker supplies no declaration. `checker-property-count` counts both
kinds of property. Follow `index-signature` to read the paired `index-key-type`
and `index-value-type` of each open index signature on the instantiated type.

For identifier variables, follow `value-field` to the fields of their instantiated
record type. For named functions with bodies, use `return-field`. Each target is
a `CheckerField` with a JSON array of property names in `field-path` and the
instantiated type spelling in `field-type`. The array distinguishes a dotted
property name from nested keys. Arrays, tuples, callable types and external
objects stay leaves. Recursive paths, symbol keys and expansion limits (16
levels or 512 properties per root) produce explicit unknowns. Check those
before treating the list as complete.

Join `binary-operator` with `left-binding` or `right-binding` on the owner and
operator span using `fact_span`. The operand facts identify a direct identifier
or property binding. Compound operands have no single binding.

Use `noema-query --db web.db --repo web call-sites NAME --file PATH` to list
identifier calls bound to a particular declaration. Add `--also-prefix PREFIX`
to see other bindings with similar spellings or unresolved matches. Each row
includes the original callee token and its one-based UTF-16 position.
Projects ingested before these indexes were introduced can populate them by writing
their stored sources to a new directory and ingesting that directory under
the same project name.

The extended checks require `noemalang`. Run `python scripts/check-typescript-project.py`
for Quarry and `python scripts/check-typescript-semantic.py` for the cumulative
query and edit cases. Both reimport canonical Noema clauses into a fresh database,
omitting only identical built-in declarations. This checks the stored syntax, query
facts and literal definitions. Function execution via `observe` still lowers the
reconstructed TypeScript project.

`noema-ts project show --db web.db --repo web --file PATH` prints the current
source of one file. `project edit --plan edits.json --out NEW_DIRECTORY`
applies an ordered array of edits to the same checked project, commits one
revision, and writes that revision to disk. Use `--plan -` to pipe in JSON.
Each step can select a unique declaration by file and symbol. A replacement
also supplies an exact old expression within that declaration. A later step
can address the new name assigned by an earlier step. Run `noema-ts project
--help` for a complete plan example. A failed step leaves the revision intact.

Run `python scripts/check-typescript-store-edit.py` to reproduce the frozen
maintenance trial against the build. It checks the impact report, source bytes,
compiler diagnostics and runtime behavior, and prints separate wall times for
ingestion, the indexed query and the checked edit with checkout.

When observation cannot call a definition because its translation was refused,
the result includes the lowering rule's refusal name and source location.

For a blind query trial, the author freezes the test project, questions and
SHA-256 of an independently computed answer key before distributing a store.
Give each analyst only the public questions, query CLI, their own copy of the
store and the observed results for the specified runtime cases. Record each
submission digest before opening the key. Keep fixture authors and analysts
in separate sessions. A published fixture is available for regression testing.
Use fresh source and questions for each held-out measurement.

The `duel` and `holdout` fixtures in `plugins/typescript/adversarial/query`
include compiler and Node oracles. From that directory, run
`node duel/oracle.cjs "$TSLIB"` or `node holdout/oracle.cjs "$TSLIB"`.
To score two submissions, run
`python head_to_head.py duel --key-sha256 KEY --submission FIRST FIRST_SHA --submission SECOND SECOND_SHA`.
Each exact typed answer scores one, each wrong answer deducts two, and an
explicit unknown or refusal scores zero. The output reports both item-level
results and the questions where only one analyst answered correctly.

`set-constant` accepts a scalar JSON value for an explicit const or enum member
initializer. `rename --file PATH --at LINE:COLUMN --name NAME` selects an identifier
by its one-based UTF-16 position. The compiler identifies the binding and its
references. Noema changes their stored terminals, rechecks the reconstructed
project, and compares each identifier's declaration bindings before committing the
replacement graph. Edits that require inserting an alias or expanding shorthand
produce a diagnostic.

`replace-expression --file PATH --at LINE:COLUMN --old EXACT --expression NEW`
selects a complete expression by its first character (one-based UTF-16 column)
and exact source spelling. For example, a caller can replace `fee(total)` with
`discountedFee(total)` or replace the condition of an `if` statement. The
compiler must accept the edited project with the same files. Its concrete tree
must preserve the position of the expression and every surrounding syntax node
and token. Parenthesize a replacement when needed to preserve the surrounding
operator grouping. The native writer checks every reconstructed file before
committing the edited source and query graph together.

All three edits accept `--base REV` to require a particular store revision.
The `verify` command regenerates the compiler model and checks the stored sources
and query graph. The `census` command verifies and reconstructs the stored project
and prints the native JavaScript lowering census, including named refusals.
The `observe --cases FILE` command accepts
the ordinary agreement case format below, reconstructs the stored project,
and runs its lowered functions on Noema's reference machine. It returns one
JSON record per case without requiring expected answers. The corpus comparison
in `scripts/check-typescript-project.py` also executes the selected emitted
function on Node before and after the edit.

The blind query fixtures live in `adversarial/query/`. Give the answering
agent the public questions, answer schema and a database built with
`noema-ts project ingest` on that round's `project/`. The author keeps the
source and expected answers separate until the submission has a SHA-256
digest. From `adversarial/query/`, the following commands independently
check the answer key against the pinned compiler and Node, then grade a
sealed submission.

```sh
node r1/oracle.cjs "$TSLIB" --check
node compiler-oracle.cjs r2 "$TSLIB" --check
node compiler-oracle.cjs r3 "$TSLIB" --check
python score.py r2 answers.json --sha256 "$SUBMISSION_SHA256"
```

## Oracle environment (WG-6576)

Node 24.15.0 runs the agreement (`plugins/typescript/agreement/driver.mjs`) under the sandbox launcher
(`noema-sandbox-demo.exe`). The environment the oracle sees is the launcher's, not an empty one:

* added by the launcher: `LOCALAPPDATA` (the staging directory), `SystemRoot`, `TEMP` and `TMP`
  (the probe on 2026-12-07 showed all four);
* added by the agreement: `TZ=UTC` (`--env TZ=UTC`), nothing else;
* not provided: `Intl` is part of Node's build and is present, but no construct the agreement exercises
  calls it. A construct that does must be refused or run with that fact recorded.

The oracle is therefore "pinned Node under the launcher's minimal environment, `TZ=UTC`", never "empty
environment". `NoemaShell/Sandbox.lean` documents the launcher's environment rule.

## Case files

`agreement/<function>.cases.tsv`: one case per line, tab-separated:
`id TAB construct-key TAB argument TAB ...`. Each argument is one `js.Value`:
the forms of "Value forms of the agreement" below. Lines may end CRLF: the
runner trims trailing carriage returns from every line (`JsAgree.rtrimStr`,
WG-6979 resubmission S3 -- a CR left on the last field of the last line keyed
its construct under a name no definition has).

`agreement/<function>.node.tsv`: the expectations, `id TAB output`, produced by
`node driver.mjs call MODULE CASES`. Outputs: `undef`, `null`, `bool:0`, `bool:1`, `num:<16 hex>`,
`num:nan` (any NaN), `str:<hex units>`, `throw:<name>:<message>`, and on the reference side `fail:<name>`
(a kernel refusal in the translated code) and `stuck:...`, `fuel`, `effect:...` (none expected).

Recorded sets for `legacyQuote` (`make_cases.py`):

* `e`-cases, the edge classes of each argument (NaN, signed zeros, out-of-domain classes and tiers, undefined, null);
* `d`-cases, the in-domain inputs of `corpus/CONTRACT.md`'s fee formula: classes 0..3, minutes 1..1440 (32
  boundary values plus 170 draws from `random.Random(20261207)`), tiers 0..2, both weekend values.

The owner values (`make_values.py`, `legacy-quote.values.node.tsv`), decoded from Node's bits:

| call | Node | contract (integer rule) |
|---|---|---|
| `legacyQuote(1, 15, 2, true)` | 68 | 67 |
| `legacyQuote(0, 15, 2, true)` | 23 | 22 |
| `legacyQuote(0, 15, 2, false)` | 19 | 18 |

The synthesis's 68 is the value Node gives: `75 * 1.2 * 0.75 = 67.5` rounds to 68. The contract gives 67 because
its integer division truncates 90 * 75 / 100 to 67.

## Refusals

Every refusal is named `js.refused.<name>` and counted by the census (`noema-ts js-census`): `STOP` counts the first
refusal of each construct (a top-level or namespace function or a class), `REFUSED` lists them with their location.

The TypeScript census (`noema-ts census EXPORT PROJECT`, WG-6618) takes its verdicts from this layer, so there is one
source of truth: a runtime node inside a translated function or module constant is `translated`; a runtime node inside a
refused one carries that construct's refusal name and the location layer 3 gives; module structure is classed by the
module records (`alias` refusals such as `external-module` and `unresolved-import`, otherwise linked). Every top-level
statement and binding is a piece of module evaluation or a module constant (WG-6636, WG-6979, below), and its group
node (the variable statement and its list, a namespace block) carries the aggregate outcome of its declarations:
translated exactly when every declaration translated, else the first refusal. A runtime node in a type-only or
ambient context (below an interface, a type alias, a signature or a type variable, in a signature-only declaration,
or in an ambient declaration) is `erased`, as TypeScript erases it. No runtime node of `corpus/web` is left over as
`module-statement` or `module-binding`.

Type-only syntax is erased wherever it occurs (WG-6618): parenthesized types, type arguments, `void` in a type, the
non-null `x!` and the definite-assignment `let y!: T`. A `void` expression and a logical not are runtime operators and
are not erased. The fixtures are `plugins/typescript/fixtures/erasure` (agreement cases in its `cases.tsv`).
A refusal is either permanent by decision (the owner-level ones) or the next coverage work.

Permanent (owner-level): `eval`, `function-ctor`, `with`, `locale`, `gc-observable`, `shared-memory`.
Dynamic import is modelled as a host module-load effect, literal and computed specifiers alike (WG-6979, below);
the residual `import-open` name covers only an ownerless `import(...)` keyword no construct contains.

**Date** (WG-6651, `TypeScriptPlugin.JsDate`, ECMA-262 21.4.1, decisions D19 and D20). A Date is the value `js.Value.date`
holding its time value. The oracle runs Node with `TZ=UTC`, so local time is UTC. Exact: `new Date(value)` and
`new Date(y, m, ...)` (with the two-digit year mapping), `Date.parse` and `Date.UTC`, the getters, the setters on a
temporary (`new Date(t).setHours(h)`), `toISOString` (a thrown `RangeError` for an invalid date), `toString` and
`toUTCString`. Blank input yields an invalid date. Refused by name: `js.refused.date-parse-non-iso` (a nonblank text outside the ISO forms of 21.4.1.32, at run time;
D20), `js.refused.date-clock` (the with-argument forms, and a clock read in a position translated as a pure kernel
function; in an effect position — a parameter default included — the clock is the recorded host request `[clock]`,
WG-6978, below, and a closure callback that reads it is a host-relative closure, not a pure inline),
`js.refused.date-mutation` (a setter on a Date that is not the expression itself), `js.refused.date-year-format`
(`toString` of a year outside 0 to 9999), `js.refused.date-receiver` (a Date method on a value that is not a Date).
Fixture: `fixtures/date`.
Module syntax (WG-6619, ECMA-262 16.2): imports, exports, re-exports, `export *`, namespace imports and default exports
are resolved by `TypeScriptPlugin.JsModules` (module records and linking), not refused. A name a module provides is
its export; an alias that names no export is `unresolved-import`. Refused by name, with the reason:

| name | reason |
|---|---|
| `dynamic-import` | `import(specifier)` in a position the effect sequencing does not reach (a pure callback: `callback-effect`; elsewhere `host-access-position`); in a sequenced position it is the modelled module-load effect below (WG-6979) |
| `import-open` | an ownerless computed `import(specifier)` keyword (no translated construct contains it); inside a translated construct a computed specifier loads exactly as a literal one does |
| `import-meta` | use of the `import.meta` object outside the supported direct `import.meta.url` read (see the module URL request below) |
| `external-module` | a binding of a module outside the project that the host boundary does not carry (a package, a library file, an ambient module a host import names is a host-boundary entry instead, WG-6978) |
| `unresolved-import` | an imported name the imported project module does not export (or an ambiguous star export) |
| `namespace-object` | a namespace import (`import * as N`) used as a value; `N.x` members are resolved |
| `export-equals`, `export-default-expression` | `export =` (CommonJS) and `export default` of an expression other than a name |
| `module-mutation` | a write to a module-level binding outside the cell model (WG-6636 cells carry the modelled writes; this names the remainder) |
| `module-binding` | a module-level binding that is not a translated constant: a `let`, a call result, a class, or a constant read before its module has evaluated (a reference that would throw a ReferenceError at run time) |

Module constants are evaluated in `JsModules.evalOrder`: a module after the modules it requests, a module still being
evaluated skipped (a cycle). An explicit `import type` or `export type` contributes no runtime
dependency. Top-level statements are translated as pieces of module evaluation (WG-6636, WG-6979
below): `js.mod.eval:<file>` runs the import closure's pieces in the entry module's own evaluation order before a
call, and a refused piece refuses the evaluation by name. A write to a module-level binding outside its evaluation
is a cell write (`module-mutation` names the unmodelled remainder).

By construct, the translation refuses (with the named reason), as of WG-6576:

| name | reason |
|---|---|
| `class-declaration`, `host-subclass`, `this-keyword`, `constructor`, ... | class semantics beyond the class model (decorators and host heritage are modelled since WG-6980, below) |
| `free-identifier` | an identifier no local binding, host-boundary entry or model names (a builtin given as a value, such as `Number` to `map`, is one) |
| `module-binding` | a module binding that is not a translated constant table or enum (a call result, a class, a `let`) |
| `new-expression` | a constructor outside the modelled ECMAScript constructors and the declared host boundary. The ECMAScript constructor family includes `new Promise(executor)`. |
| `property-write` | `o.k = v` on anything but a local record (DOM and host objects) |
| `callee-refused` | a call of a function that did not translate, or a global with no model |
| `function-value` | a function used as a value other than a callback of `map`/`filter` |
| `method-<name>`, `builtin-<name>`, `math-builtin`, `number-builtin` | a builtin method with no model (`replace`, `reduce`, `toFixed`, ...) |
| `regexp-*`, `method-replace`, `method-search`, `method-match`, `method-replace-all` | a regular expression outside the modelled subset (see "RegExp (WG-6621, WG-6981)" below), or a string method called with a pattern that is not a literal |
| `prototype-property` | a name on `Object.prototype` or a string or array builtin used as data |
| `rest-parameter`, `rest-pattern`, `spread-element`, `spread-assignment` | rest and spread beyond arrays and records of values |
| `computed-property-name`, `object-key` | object keys beyond names and canonical indexes |
| `increment`, `loose-equality` | operators beyond the models (`x++` in an expression, `==` beyond `== null`); the definite-assignment `!` is type-only and erased (WG-6618); `<` on strings is IsLessThan on UTF-16 code units (WG-6624) |
| `promise-interleave` | an unmodelled `Promise` static such as `Promise.race` or `Promise.any`. See “Promise jobs and async functions” for construction, `resolve`, `reject`, `all` and prototype reactions. |
| `generator`, `labelled-break`, `labelled-continue`, `var-declaration` | forms beyond the typed subset |
| `callback-effect`, `callback-async`, `callback-arity`, `closure-captures-mutable` | a callback that is not a pure closure over immutable captures |
| `mutation-in-expression`, `nested-mutation`, `table-mutated`, `module-mutation` | in-place mutation outside the alias discipline (a local mutated in place has a fresh initializer) |
| `try-shape` | a `try` statement whose parts are not a block, a catch clause with a plain binding and a block |
| `pad-length` (runtime), `object-identity` (runtime) | a library model outside its exact domain: the reference run fails with this name; the agreement counts it as a disagreement, so no recorded case uses such an input |

Runtime refusals (an `Expr.fail` in a library model) are listed with each model in `JsLibStd.lean`. Each model is
exact on its domain and a named refusal outside it:

| model | exact domain | outside it |
|---|---|---|
| `numToStr` (`String(x)`) | every number: NaN, the infinities, `-0` (gives `0`), and every finite value in the ECMAScript layout of the shortest round-trip digits (`Noema.Lib.Num`, WG-6629) | none (`TypeScriptPlugin.JsNumStr`) |
| `strToNum` (`Number(s)`) | every string: white space, sign, fractions, exponents, `Infinity`, `0x`/`0o`/`0b`, the empty string (0); text in no numeric form is NaN; the value is correctly rounded (`num.decToF64`, WG-6629) | none (`TypeScriptPlugin.JsNumStr`) |
| `padStart` | a NaN or finite length | `js.refused.pad-length` (infinite or oversized length) |
| `fmod` (`%`) | every pair of binary64 values, within the reference run's 2,000,000 steps | fuel exhaustion (huge exponent gap, e.g. `1e300 % 0.1`) |
| `slice`, `startsWith`, `endsWith`, `strIncludes`, `split` (string separator), `trim` | strings and every numeric index (NaN, negative, infinite, fractional) | none; a non-string receiver is `js.refused.shape-mismatch` |
| `trunc`, `floor`, `ceil`, `round`, `min`, `max`, `isInteger`, `isFinite` | every binary64 value | none |
| `toStr`, `toPrim`, `plusV`, `seq`, `svz` | undefined, null, booleans, numbers, strings, arrays (`join` with `,`), sets and records (`[object Set]`, `[object Object]`), and `+` on them through `ToPrimitive` | `js.refused.to-string` (functions, host values, promises), `js.refused.object-to-primitive`, `js.refused.object-identity` |
| `push`, `arrMap1/2`, `arrFilter1`, `arrFilterTruthy`, `arrJoin`, `includesV`, `arrAt`, `iterArr`, `arrSpread` | array values (sets for `iterArr` and `arrSpread`) | `js.refused.not-an-array`, `js.refused.not-iterable`, `js.refused.spread-source` |
| `arrFind1/2/3` (pure `find`), `findF`/`findGo` (heap `find`) | array values and heap arrays; a predicate of one, two or three parameters, called in order and stopping at the first truthy answer, with its captures; not found (and an empty array) is `undefined` | a non-array receiver is `js.refused.not-an-array`; a predicate with effects in the pure fold is refused by the callback rules (`js.refused.callback-effect` and kin) |
| `iterElemsV`, `iterElemsH` (host iteration) | a host handle answered with its recorded elements as an array value (a set or string answer as its elements), walked in order; any other value as `iterArr` walks it | an answer that is none of those is `js.refused.not-iterable`; inside a pure callback, `js.refused.host-iteration` |
| `getProp`, `idxGet`, `setProp`, `recMerge`, `recGet` | records (own properties in insertion order, no integer-like keys), arrays, strings (`length`), sets (`size`), errors (`name`, `message`) | `js.refused.property-of-host-value`, `js.refused.set-property` (a read of `undefined` or `null` is a TypeError, WG-6633) |
| `setFrom`, `setHas` | arrays (and undefined, null) as the source; SameValueZero with `-0` stored as `+0` | `js.refused.set-source`, `js.refused.not-a-set` |
| `awaitV`, `finishAsync` | unwrap or construct a settled `prom`/`rej` value | heap-backed suspension and scheduling use the operations below |
| `promiseResolveV`, `promiseThenV`, `promiseFinallyV`, `promiseAllV` | pure operations on settled values, including handler completion and ordered aggregation | `js.refused.promise-thenable`, `js.refused.promise-resolve-value`, `js.refused.promise-receiver` |
| `js.heap.promiseNew`, `promiseThen`, `promiseFinally`, `promiseAll`, `promiseSuspend` | promise capabilities, reaction registration and await continuations sharing a heap-wide FIFO | arbitrary thenable adoption is `js.refused.promise-thenable`. An invalid reaction receiver is `js.refused.promise-receiver` or `js.refused.promise-thenable`. |

The translator's own limit is its depth fuel (`fuelOf`: eight nested calls per node of the program): past it a
function is refused with `js.refused.depth`.

## Value forms of the agreement (WG-6576)

Arguments and outputs, one `js.Value` each: `undef`, `null`, `bool:0|1`, `num:<16 hex>` (`num:nan`),
`str:<hex units>`, `arr:[v,...]`, `set:[v,...]`, `rec:{<hex key>=v,...}` (insertion order; no integer-like keys),
`err:<hex name>:<hex message>`, `hostfn:<hex name>`, `prom:v`, `rej:v`. Library models take raw arguments: `rf:<16 hex>`
(binary64), `rs:<hex units>` (string), `rb:0|1`. A case may end with `host:a|a|...`, the answers to the host requests
in order (see “The host boundary” below). A separate `turns` field enables recorded external turns in the Node driver.
The expectation line carries the host log (`[op,operand,...]`, separated by `;`) after a tab. A thrown or rejected
error is `throw:<hex name>:<hex message>`. A non-error reason is `throw:value:<value>`.

`agreement/web.cases.tsv` and `agreement/web.node.tsv` (from `make_web_cases.py`) hold the recorded cases and Node's
answers for the translated functions of `corpus/web` and for the library models. To produce the Node side, emit the web
program with the pinned `tsc.js -p tsconfig --outDir DIST` (the emit has no source maps, so its hashes differ from
`web-build.sha256`), put `{"type":"module"}` in `DIST/package.json`, and run under the sandbox launcher
`node driver.mjs call DIST cases.tsv`; the reference side is `noema-ts js-agree EXPORT corpus/web cases.tsv expected.tsv`.

## Round 1 correctness fixes (WG-6624)

Three translated functions gave wrong answers before this change. Each is now exact, and each is pinned by a negative
fixture: a recorded Node case that the previous translation disagreed with (the adversarial projects' cases, which
the coordinator's `ts-coverage` runs check):

* relational comparison of strings (`<`, `<=`, `>`, `>=`): `IsLessThan` (ECMA-262 7.2.13), strings by UTF-16 code
  units, other pairs by `ToNumber` (`TypeScriptPlugin.JsCompare`, `js.lib.ltV`, `js.lib.leV`). Previously a string pair
  went through `ToNumber` and compared as NaN, so `'a' < 'b'` was false. Fixtures: `r1-a` `a0171`, `a0172`, `a0174`.
* elisions in array patterns (`const [, second] = xs`): an `OmittedExpression` occupies an index and binds nothing.
  Previously the holes were dropped, so the first element was bound. Fixtures: `r1-a` `a0280`, `a0281`, `a0283`.
* overloads: the signatures of an overloaded function are not constructs; a call or reference resolves to the
  implementation (the declaration with a body, `TypeScriptPlugin.JsTree`, `Tree.implOf`). Previously the first declaration,
  a signature, was the callee and was refused as `js.refused.overload`. Fixtures: `r1-b` `b0086`, `b0087`.

String truthiness is exact: a string value is true when it has at least one code unit (`js.lib.truthyVal`). The former
refusal `js.refused.string-truthiness` no longer exists.

String conversion of arrays (WG-6624): `ToString` of an array is `join(",")` of its elements (`Array.prototype.toString`),
with `undefined` and `null` elements empty; `ToPrimitive` of an array, a set, a record or an error is that string, so
`'s' + [1, 2]` and `[1] + 1` agree with Node. A set is `[object Set]`.

String methods and iteration as modelled builtins (WG-6624, `TypeScriptPlugin.JsStrings`): `trimStart`, `trimEnd`,
`repeat` and `codePointAt` are translated (no longer opaque host calls); `for...of` and spread of a string walk its code
points (a surrogate pair is one element). A `repeat` count below zero or above 2^31 is the runtime refusal
`js.refused.repeat-count` (JavaScript throws a RangeError; the model does not throw). The other string methods of the
"any other method" arm stay opaque host calls until each is modelled.

Array `reduce` (WG-6624, `TypeScriptPlugin.JsArrays`): `a.reduce(f, init)` and `a.reduce(f)` with a function-literal
callback of two parameters (accumulator, element), pure as every callback. `reduce` on an empty array without an initial
value is the thrown completion of a `TypeError` (`Reduce of empty array with no initial value`, WG-6629); a call that may throw is sequenced wherever it is (WG-6633, see "Completions in expression position"). Not yet modelled (the refusal names
stay): `sort` and `splice`; `flat` and `flatMap` are modelled in round 2 (WG-6625).

## Round 2 correctness and coverage (WG-6625)

The four wrong values of round 1 and their root causes:

* `concatArray` (`xs + "!"`) and `dynamicAdd` (array plus number) were "case on a non-constructor": `js.lib.toStr` and
  `js.lib.toPrim` passed the raw element list of an array to `js.lib.arrJoin`, which takes a value. Both now pass the value.
* `formatPadded` (`formatPadded(-7)`, one argument of a two-parameter function with a default) and `typeArgsNew`
  (`new Set<number>().size + 2`, no parameters) rendered `?`: the agreement runner passed only the arguments written in the
  case line, so the call answered a closure. The runner now completes a call the way ECMA-262 10.4.3 does, with `undefined`
  for each missing parameter; a default parameter then takes its default.
* `js.lib.toNumber` and `js.lib.truthyVal` were raw `case`s with 5 alternatives for the 14 constructors of `js.Value`.
  The case tables cover every constructor. Boolean conversion treats ordinary objects, functions, promises,
  dates and host handles as true without invoking coercion hooks. Internal completion and protocol markers
  remain refused. The host model does not represent the browser-specific `document.all` exception.

Guard: `TypeScriptPlugin.JsTranslate` has a build-time `#guard` that every library definition (`JsLib`, `JsLibStd`,
`JsCompare`, `JsStrings`, `JsArrays`, `JsHeap`) has its declared type under the library program. The kernel checker
requires one alternative per constructor, in order, and the argument types, so a mistyped library call or a short `case`
fails the build.

Coverage added:

* enum initializers (`TypeScriptPlugin.JsTranslate`, `enumExpr`): integer and string literals, parentheses, unary `+`,
  `-`, `~`, binary bitwise operators (ToInt32 and ToUint32), shifts, `+`, `-`, `*` on integers below 2^53, `+` on strings,
  and an earlier member. A member without an initializer is the previous value plus one. A numeric member keeps its reverse
  mapping; a string member has none; `const enum` translates as `enum`. Division and any other constant form are refused by
  name (`js.refused.enum-initializer`).
* rest parameters: the last kernel parameter, of type array of values; the body binds the array as a value. A direct call
  packs the arguments after the fixed parameters into that array. A spread argument in the rest region is appended element
  by element (`js.lib.restConcat`). A rest parameter in a callback or a pattern, a spread among the fixed parameters, and a
  spread into a function without a rest parameter are refused by name (`js.refused.rest-parameter`,
  `js.refused.spread-element`).
* `flat()` (depth 1) and `flatMap(f)` with a one-argument callback (`js.lib.arrFlat1`, `js.lib.arrFlatMap1`): an array
  element is spread one level, a set or any other value is appended as it is. A callback with an index parameter is refused
  by the callback arity check.

Not done in this round (the refusal names stay; each is the next work on the same list):

* `sort` (stable; the default compares by ToString), `splice`, and `sort` with a comparator: a comparator that is not a
  total order makes the result implementation-defined (V8's TimSort), so a comparator sort is refused unless it is exact.
* functions as values and callbacks without mutable captures (`js.refused.function-value`,
  `js.refused.closure-captures-mutable`); classes, `this`, `new` on user classes and mutable captures belong to WG-6620.
* BigInt literals and arithmetic (`js.refused.big-int-literal`, `js.refused.builtin-big-int`): an integer model of the
  kernel is needed first.

## Functions that thread the heap (WG-6620)

A translated function whose definition takes the heap as its last parameter (`js.Heap`) answers a `js.Res`: the value and
the final heap. The agreement runs it on `js.heap.start`, with every `arr:` and `rec:` argument turned into an object of that
heap (the nested ones first), and renders the returned value by reading references through the final heap: an ordinary object
as `rec:{...}` (own enumerable data properties, array indices ascending then insertion order), an array as `arr:[...]`.
The Node driver prints the same text for the same value, so the case files and the expectations keep their form.

## Completions in expression position (WG-6633)

A thrown completion (D9) is the value `js.Value.throw`, and it is checked wherever a may-throw node sits, not only at a
statement. The nodes that may throw are: a call of a function of the program whose `throws` flag is set (and `reduce` on
an array, which throws on an empty array without an initial value), and a property read or element read `o.p` / `o[k]`
whose receiver the checker types as possibly `undefined` or `null` (a union with one of those members, an unresolved type,
or an untyped receiver; `x!` takes the type of `x`). Optional reads are not such reads.

The translation sequences them with the expression (`needsEff`, `effExpr`, as the heap effects of WG-6620): the operands
of a node are bound in source order under `preSlot` slots that `expr` reads back, a call's checked completion propagates
(`checkThen`) to the handler or the result, and the function's `throws` flag is set, so a caller checks it in turn. A
function with no may-throw node is translated as before: its definition does not change.

A read of `undefined` or `null` throws `TypeError` with V8's message (`Cannot read properties of undefined (reading 'k')`,
`js.lib.getProp`, and `js.lib.checkNullish` for a method's receiver before its arguments are evaluated). A destructuring
pattern of a source that may be nullish is refused (`js.refused.destructure-of-nullish`), and so is a compound assignment
to a property of a nullish receiver (`js.refused.compound-on-nullable`). A call of a value that is not a function (a
parameter holding a function) is still refused by its name.

The fixture `plugins/typescript/fixtures/throw-order` records Node's answers for each operand position, the order of two
throwing operands, the reads of `undefined` and `null`, a method on an undefined receiver, element reads, `reduce` on an
empty array, and try/catch around them.

## Operators and statements of round 6 (WG-6634)

The bitwise operators `&`, `|`, `^`, `<<`, `>>`, `>>>` and the unary `~` are `js.lib.bitAnd`, `js.lib.bitOr`,
`js.lib.bitXor`, `js.lib.shl`, `js.lib.sar`, `js.lib.shr` and `js.lib.bitNot` (`TypeScriptPlugin.JsBitwise`): `ToNumber` of
each operand, then `ToInt32` or `ToUint32` (trunc modulo 2^32; NaN and the infinities give 0), shift counts modulo 32.
Their `#guard` vectors are in `TypeScriptPlugin.JsBitwiseVectors`.

`==` and `!=` are `js.lib.looseEq` (IsLooselyEqual) on the two values; numbers and strings are compared directly. An
object against a primitive is `js.refused.object-to-primitive`, and two objects of different kinds are unequal.

`do body while (cnd)` is a loop whose first pass starts at the body (`doLoopCore`); a `break` or `continue` in the body
jumps to the exit or to the test, as in `while`.

`var` is translated as `let` when no identifier with the binding's symbol starts before the declaration (`varHoisted`).
A read before the declaration is the hoisted `undefined` (ECMA-262 10.2.11) and is refused as `js.refused.var-hoisting`;
a destructuring `var` is refused the same way.

A captured, assigned `for (let ...)` binding is a cell: before each increment its value is copied into a fresh cell
(CreatePerIterationEnvironment), so closures keep their iteration's binding.

A local `const callback = (...) => ...` whose arrow refers to `callback` captures its own
cell. When the declaration executes, the arrow captures the cell and its other bindings.
The cell then receives that same function object before execution reaches the next statement.
Fixture `recursive-callback` compares recursion, function identity, and an intervening
mutation with Node. Its census also covers early reads and attempted writes. `early` wraps the arrow in an
eager call that reads the binding during initialization. `earlyTypeof` reads the binding
before the declaration. `overwrite` attempts to assign
to the const. The rule conservatively refuses a self binding used in a write target.

`++x`, `x--` and the rest of the increments on a local binding are sequenced as effects (`incEff`): the old `ToNumber`
is the value of a postfix expression, the new number that of a prefix one.

A labelled loop takes its label (`pushLoop`): `break L` and `continue L` go to the innermost enclosing loop with that
label. A labelled block that a `break` names is refused (`js.refused.labelled-break`).

`**` is `js.lib.powExact`: `x ** 0` is 1, and an integer power `b ** e` with `1 <= e <= 60` is answered when `|b^e| < 2^53`.
Every other power is `js.refused.power-approximated`, since ECMA-262 leaves its precision to the implementation.

## Built-ins of strings, numbers and parsing (WG-6635)

Each built-in is modelled once, as a kernel definition in `TypeScriptPlugin.JsStrings` (strings as UTF-16 units) or
`TypeScriptPlugin.JsNumStr` and `JsLibStd` (numbers), and follows ECMA-262 as Node runs it. A rule that the
specification leaves to the implementation is refused by name, never approximated.

* `s.substring(a[, b])`: both bounds are `ToIntegerOrInfinity` clamped into `0..len` (NaN is 0), then swapped so the
  lower comes first (`js.lib.substring`, `js.lib.posClamp`).
* `s.indexOf(p[, x])`: the first index at or after the clamped position `x` where `p` occurs, or `-1`
  (`js.lib.indexOfFrom`). A value receiver that is not a string is the runtime refusal `js.refused.shape-mismatch`.
* `s.charCodeAt(x)`: the code unit at the truncated index, NaN outside the string (`js.lib.charCodeAt`).
* `s.replaceAll(p, r)` with a string `p` and a string literal `r` that contains no `$`: every non-overlapping occurrence,
  left to right; an empty `p` matches before each unit and at the end (`js.lib.replaceAllFrom`). Refused by name: a
  regular expression `p` (`js.refused.method-replace-all`), a replacement that is not a literal
  (`js.refused.replace-all-argument`), and a replacement with `$` (`js.refused.replace-all-pattern`), since `$&` and
  `$1` are replacement patterns that are not modelled.
* `x.toFixed(f)` with a literal `f` from 0 to 20 on a number: exact on binary64, the count `floor(x * 10^f + 1/2)` taken
  in integers from the significand and exponent (`js.lib.toFixedAbs`, ties go up as the specification's "larger n");
  `NaN` gives `"NaN"`, a magnitude of `10^21` or more gives `ToString(x)`, and a negative `x` gives its magnitude with a
  sign (`-0.001` gives `"-0.00"`, `-0` gives `"0.00"`). A non-literal or larger `f` is refused
  (`js.refused.to-fixed-digits`).
* `parseFloat(s)`: the leading white space is removed, then the longest prefix that is a signed decimal literal
  (digits with an optional fraction and an optional exponent) or `Infinity` is read as `ToNumber` reads it, with the
  correctly rounded decimal reader (`js.lib.parseFloat`). No prefix is `NaN`. The argument is a string (`asStr`).
* `parseInt(s, 10)` only: the radix must be the literal `10`. A missing radix, or any other radix, is refused by name,
  since a missing radix reads `0x` prefixes. Digits beyond 15 are the runtime refusal `js.refused.parse-int-digits`
  (the value is not exact in binary64 from there on).
* `Math.sign(x)`: NaN stays NaN, a zero keeps its sign, otherwise `1` or `-1` (`js.lib.sign`). `Math.abs`, `floor`,
  `ceil`, `trunc`, `round`, `min`, `max` and `sqrt` were already modelled; they are exactly specified.
* `Math.pow` stays refused (`js.refused.math-builtin`): ECMA-262 leaves the result of `Number::exponentiate` to the
  implementation, so it is not an exact rule. The same holds for every other `Math` function that ECMA-262 marks
  implementation-approximated (`sin`, `cos`, `exp`, `log`, ...).
* `Number.EPSILON`, `Number.MIN_SAFE_INTEGER`, `Number.MAX_VALUE` and `Number.MIN_VALUE` are constants (exact binary64
  bit patterns); `Number.isSafeInteger(x)` is an integer with absolute value at most `2^53 - 1`.

Not modelled in this round (still refused by name): `Set` and `Map` methods (`js.refused.method-add`) and `new` on a
constructor (`js.refused.new-expression`), which need the heap of `JsHeap` for identity and insertion order; `Symbol`
and `BigInt` (`js.refused.builtin-symbol`, `js.refused.builtin-big-int`, `js.refused.big-int-literal`); a class static
block (`js.refused.class-static-block`), which runs statements at class definition; and spread arguments
(`js.refused.spread-element`).

## BigInt (WG-6635)

A BigInt is the constructor `big` (number 14, last) of `js.Value`, holding the kernel integer (`TypeScriptPlugin.JsBigInt`).
The agreement writes it as `big:<decimal>` (`driver.mjs`, `JsAgree.renderF`). Modelled: decimal literals (`123n`, the
export records the text of a BigInt literal); `+ - * / % **` on BigInt values (division and remainder truncate toward
zero, the remainder has the sign of the dividend, `**` needs a non-negative exponent); `<`, `<=`, `===` between BigInts
and between a BigInt and a number (exact: the number's floor is compared with the integer, and NaN is unordered); `BigInt(n)`
for an integer-valued number, a BigInt or a boolean; `x.toString()` with no argument; `typeof` is `"bigint"`; a BigInt is
truthy unless it is `0n`; `String(x)` and string concatenation of a BigInt give its decimal text.

Thrown completions: a BigInt mixed with another value in arithmetic throws a TypeError (`Cannot mix BigInt and other types,
use explicit conversions`), and a BigInt division or remainder by zero throws a RangeError (`Division by zero`), both with
V8's messages. The arithmetic operators on a value operand are sequenced with the completions (`mayThrowArith`, checked in
`binEff`), so the throw reaches the enclosing handler. Outside a callback only; in a callback the operator is not checked
yet. A negative exponent is still the named refusal `js.refused.bigint-negative-exponent`, a non-integer number given to
`BigInt` `js.refused.bigint-not-integer`, a binary, octal or hexadecimal BigInt literal `js.refused.big-int-literal`, and
`BigInt` of a string `js.refused.bigint-conversion`.

A labelled statement that is not a loop and that a `break` naming its label leaves is a join (`bj` at `1200000 + node`):
its end and each such `break` continue with the statement's continuation. An unlabelled `break` or `continue` skips it.

An object literal key `[e]` is `ToPropertyKey(e)` (`js.lib.toStr` of a primitive), evaluated before its value, when `e`
needs no effect. An array pattern whose last element is `...r` binds `r` to `js.lib.arrRest` of the array from that
position (clamped to its length). Object rest is still `js.refused.rest-pattern`.

## RegExp (WG-6621, WG-6981)

`TypeScriptPlugin.JsRegex` parses a regular-expression literal into the shared matcher form
(`Noema.Regex.Node`, ECMA-262 Annex B semantics for the subset below, strings as UTF-16 code units). The subset is
stated here; anything outside it refuses by name and is never approximated.

* **Flags:** `g`, `m`, `s`, `y`, each at most once. `i` refuses as `js.refused.regexp-flag-i`, `u` as
  `js.refused.regexp-flag-u`, any other flag letter (or a repeated flag) as `js.refused.regexp-flags`.
* **Pattern:** literal units; `.` (any unit, or any but a line terminator, with `s`); character classes `[...]`
  with ranges and negation, containing the class escapes; the escapes `\d \D \w \W \s \S` (ECMAScript
  definitions), `\b`, `\B`, the anchors `^` and `$` (`m` for multiline, otherwise `$` matches only at the end);
  capturing, non-capturing and named groups; alternation; the quantifiers `*`, `+`, `?`, `{n}`, `{n,}`, `{n,m}`,
  greedy or lazy; **positive and negative lookahead**; backreferences `\1`..`\9` to a group the pattern defines;
  and the character escapes `\t \n \v \f \r`, `\cX`, `\xHH`, `\uHHHH`, and an identity escape of a non-alphanumeric
  unit. Refused by name: lookbehind (`js.refused.regexp-lookbehind`), a named backreference `\k<name>`
  (`js.refused.regexp-named-backref`), octal escapes (`js.refused.regexp-octal-escape` and
  `js.refused.regexp-escape`), a directly quantified assertion — `^*`, `$+`, `\b*` forms
  (`js.refused.regexp-quantified-assertion`; an assertion inside a group under a quantifier, `(^)*`, is modelled
  and agrees with Node, case `a008` of `regex-quarry`), a reversed or
  class-sized range (`js.refused.regexp-class-range`, `js.refused.regexp-class-range-order`,
  `js.refused.regexp-quantifier-range`), and malformed syntax (`js.refused.regexp-syntax` and kin).
* **Uses:** `RegExp.prototype.test` on a literal; `String.prototype.search`; `replace` with a string template
  (`$$`, `$&`, `` $` ``, `$'`, `$n`, `$nn`; a named replacement `$<name>` refuses as
  `js.refused.regexp-named-replacement`) or with a function of one parameter (the match; more parameters refuse by
  the callback arity check); `match` with `g` (without `g` it refuses as `js.refused.regexp-match-exec`);
  `split` with a pattern that has no capturing group (a group refuses as `js.refused.regexp-split-captures`);
  `replaceAll` with a string pattern without `$` (a regular-expression pattern refuses as
  `js.refused.method-replace-all`). A string method whose pattern argument is not a literal refuses by its method
  name (`js.refused.method-replace`, `js.refused.method-search`, `js.refused.method-match`). A literal is modelled
  only in these call positions: a regular-expression value (`const re = /a/`, `new RegExp(...)`, `RegExp(...)`)
  refuses by name (`js.refused.regular-expression-literal`, `js.refused.new-expression`,
  `js.refused.builtin-reg-exp`). A literal is fresh at each evaluation, so `lastIndex` starts at 0; the `y` flag is
  honoured by `test`, `search`, `replace` and `match`.
* **Host-string receivers** (WG-6981): a modelled string method with a literal pattern on a string the host
  answered (`location.hash.replace(/^#/, "")`) is sequenced by `genCall` (`modelledRegexCall`): the receiver is
  read from the host, then the modelled matcher runs on that string; the call is never sent whole to the host.
* **Evidence:** `agreement/regex.cases.tsv` (68 cases) and `agreement/regex-quarry.cases.tsv` +
  `agreement/regex-quarry.node.tsv` (26 in-subset cases agree with Node, 9 outside-subset patterns refuse by
  name), run by `noema-ts js-regex CASES EXPECTED regex`. The expectations file for the first set,
  `agreement/regex.node.tsv`, is generated by `node driver.mjs regex agreement/regex.cases.tsv` and is not
  committed (generate it into an out directory before running); the `regex-quarry` expectations beside it are
  committed. Fixture `fixtures/regexp` carries the same patterns through the translator (`caseInsensitive` and
  `lookbehind` refuse `js.refused.regexp-flag-i` and `js.refused.regexp-lookbehind` there).

A may-throw call used as the receiver of a modelled string method in an unchecked position refuses as
`js.refused.call-position` (the sequencing discipline of ordinary calls, not a RegExp limit): that is the remaining
refusal of `Format.serverTime` in `corpus/web`, whose pattern `/\.\d{3}Z$/` is in the subset above.

**Census agreement (WG-6981).** The node census and the construct census now name RegExp nodes alike. Two root
causes were fixed: `JsCensus.verdictMap` excluded closure constructs from the owner map, so a node inside a
refused closure took the enclosing construct's verdict (the `router.ts` dispatch closure's literal read as
translated while the closure refused); closures are owners now. And the leftover-node name for a literal no
construct contains was `js.refused.regexp` where the translation refuses `js.refused.regular-expression-literal`;
the census uses the translation's name.

## Tagged templates with host tags, and Wasm exports (WG-6981)

* **Tagged templates.** A tag is an ordinary function value: in a checked position (a bound or returned value, an
  effect operand) `taggedTemplateHeap` calls it as a call expression is called — a host-making tag marks the
  caller host-relative, a throwing tag's completion is checked, a heap-threading tag takes the heap — in a
  heap-threading and in a plain function alike. In an unchecked expression position a tag that threads the heap
  or may throw refuses as `js.refused.call-position`, as a call there does. The `.raw` and strings-identity
  refusals (`js.refused.tagged-template-raw`, `js.refused.template-object-identity`) are unchanged. A module
  constant such as `css\`...\`` whose tag builds a host object is therefore a defined (host-relative) cell.
  Fixture `tagged-host` (a host tag in a cell and in a return; nested, it refuses `js.refused.call-position`).
* **Wasm.** The ambient `WebAssembly` global is classified host (`JsHost.Boundary`, by name: instantiation runs
  foreign module bytes, ECMA-262 section 28). `WebAssembly.instantiate` and `instantiateStreaming` are host
  operations over the recorded source argument (requests on the `WebAssembly` handle, sequenced by the host
  machinery like any other host call; `instantiateFees` in `corpus/web` is host-relative on exactly this).
  An instance's `exports` record — a member access `.exports` whose member symbol is the library's own
  declaration (symbol identity, `isWasmExportsMember`: the symbol no project source file declares), or an
  identifier bound to one through type-only wrappers (`wasmExportsF`) — is hostish: a read
  of a member (`memory`) and a call of a member are host requests on the record the host answered, typed by
  whatever interface the program casts the record to. No export name is special: any member of any such record
  is a foreign call. An `i64` result arrives as a BigInt value and converts by `ToNumber` (the correctly rounded
  integer-to-binary64 primitive, in `js.lib.toNumber`); pointer and memory values are host values (`memory.buffer`
  is a host read, `new Uint8Array(...)` a host construction) — the model holds no module bytes of its own.
  Fixture `wasm-exports` (instantiate and instantiateStreaming over recorded answers, `compute`/`alloc`/`release`
  foreign calls, the `i64` to number conversion).

## Set, Map, Symbol and static class members on the heap (WG-6635)

`TypeScriptPlugin.JsCollections`, `JsSymbols` and the static part of `JsClasses`. A function that uses a `Map`, or changes
or enumerates a `Set` (`add`, `delete`, `clear`, `forEach`, `keys`, `values`, `entries`), or hands a `Set` or `Map` to a
call, or calls `Symbol` or `Symbol.for`, threads the heap. The checker's type of the receiver (`Set<...>`, `Map<...>`,
`ReadonlySet`, `ReadonlyMap`) tells a collection method from a class method of the same name. A set that is only built,
tested and measured stays a set value; one handed to a function that does not thread the heap is read into a set value
(`demote`).

* A `Set` is a heap object of class 3 and a `Map` one of class 4. Its own properties are the entry list of ECMA-262
  24.1/24.2: one slot `%e` per entry ever added, in insertion order; `delete` and `clear` mark the slot absent and keep
  it, so the list keeps its holes. Keys are found by `SameValueZero` (`NaN` is one key; references by identity) and stored
  with `-0` as `+0`; `size` is the number of present entries. `add`, `set`, `get`, `has`, `delete`, `clear`, `forEach`
  (one function argument, called with value, key and the collection) and `size` are carried; `new Set(iterable)` and
  `new Map(entries)` take an array (a reference or a value), a set value, `undefined`/`null`, or a collection of the same
  class, anything else is the runtime refusal `js.refused.collection-source`.
* An iteration is a position in the list read again at every step: it skips an entry deleted before it is reached and
  visits one added meanwhile. `for (const x of s)`, `for (const x of m)` (a pair `[key, value]` held as an array value) and
  `for (const x of c.keys() | c.values() | c.entries())` walk the list live. A spread `[...c]`, `[...c.keys()]` copies
  the entries into an array literal (this also carries a spread of an array into an array literal on the heap). `keys()`,
  `values()` and `entries()` are not objects: used anywhere but as the source of one of these two forms they are refused
  as `js.refused.collection-iterator`. A destructuring pattern as the `for...of` variable is still `for-of-pattern`.
* A `Symbol` is a heap object of class 5 whose only property is `description`; `Symbol(d)` makes a new one (identity is
  the reference), `Symbol.for(k)` returns the registered one (the registry is a hidden property of `Object.prototype`), and
  `typeof` of it is `"symbol"` in a function that threads the heap. As a property key (`o[sym]`) a symbol is a byte string
  of odd length, which no string key can equal. Well-known symbols other than `Symbol.iterator` (WG-6638), `Symbol.keyFor`, `toString`
  of a symbol and `Object.keys`/`getOwnPropertySymbols` stay refused by name.
* A class's static fields live on its constructor object; each initialiser and each `static { }` block is
  translated as a definition and run, in order, when the starting heap is built (`js.heap.start`); one that makes host
  requests (WG-6643) runs only in its module's evaluation, as any other piece does (WG-6732). `Class.field` reads and
  writes go through the heap. When one of the initialisers of a class is refused, an access to its static fields is
  `js.refused.module-binding`. A static field is not inherited by a subclass here (`Sub.field` is refused).
* A namespace-level `const` is a module constant, and `Ns.name` reads it.
* `new f()` of an ordinary function is `js.refused.new-constructor-function`: the checker does not accept `new` on a
  function declaration under `noImplicitAny` (TS7009), and `f.prototype.m = ...` is a module-level statement.

## Mutable module bindings and top-level statements (WG-6636)

`TypeScriptPlugin.JsCensus` (`moduleCellDecls`, `initConstructs`) with `JsClasses.CellInfo` and `JsTranslate.bindCells`.

* A top-level `let` or `var`, a top-level `const` whose object is changed in place somewhere (`x.k = v`, `x[i] = v`,
  `x.push(v)`), and a top-level `const` whose initialiser is not a pure constant, is a cell of the starting heap: an object
  with one slot `v`, allocated after the objects of the classes, in module evaluation order (`JsModules.evalOrder`, each
  module after the modules it requests) and in source order within a module. A `const` that translates as a pure constant
  and is never changed in place stays a constant.
* A function that names a cell binds its reference at entry, once per name (the alias of an import included), as a
  captured assigned variable does; so every read, write, `+=`, `++` and `push` is the rule of such a variable, and an
  importer sees the exporter's reassignment (a live binding). A function that names a cell threads the heap.
* The initialiser of a cell and every top-level statement (an expression statement, `if`, a loop, `try`, a block) is a
  construct (`<file>:<name>#cell`, `<file>:#stmt<offset>`) whose definition takes the heap and answers a `js.Res`; the
  translated ones run, in module evaluation order, when `js.heap.start` is built, after the static initialisers of the
  classes that precede them. A piece that makes host requests (WG-6643) is left out of `js.heap.start` and runs only in
  its module's evaluation `js.mod.eval:<file>`, which answers its requests from the case.
* A cell whose initialiser is refused is `js.refused.module-initialiser-refused` where it is used. A refused piece of module
  evaluation that can change state (it calls, constructs, assigns, increments, awaits or tags a template) leaves the cells of
  every module its module reaches through imports unknown: a function that names one is `js.refused.module-state-unknown`.
* Temporal dead zone (ECMA-262 9.1.1.1.1). A `let` or `const` cell that code can read before its declaration has run
  (a piece of module evaluation that runs code precedes the declaration, or is it, in some entry module's evaluation
  order -- per entry since WG-6979 resubmission S2, below -- in a module that reaches the cell's module through imports)
  starts without its slot `v`; the declaration's piece defines it (`undefined` for `let x;`). A read of such a cell in a function (`js.heap.cellHas`, then the value) or a write to it before that is the
  thrown ReferenceError "Cannot access 'x' before initialization", checked where the read or write is (a `try`/`catch`
  sees it). A read directly in a piece that follows the declaration in the evaluation order needs no check. A `var` cell
  starts as `undefined`. Where the check cannot be placed (a compound assignment or an increment of such a cell) the
  function is `js.refused.module-tdz-read`.
* `pop`, `shift` and `unshift` on an array that threads the heap are `splice` (`js.heap.popF`, `shiftF`, `unshiftF`).

## Module evaluation, per-entry order and dynamic import (WG-6979)

`TypeScriptPlugin.JsModules.evalOrderFrom` (one entry's depth-first order, ECMA-262 16.2.1.6.4),
`TypeScriptPlugin.JsHost.loadModuleV/H`, the cell and statement pieces of WG-6636, and the driver's load hook.

* **Every cell has a piece.** A top-level `let` or `var` without an initialiser is a construct too (`#cell`), so
  the declaration carries a translation outcome instead of being a leftover binding. The piece differs by kind:
  a `let x;` defines the slot `undefined` at its place in the evaluation order, while a `var x;` is a heap
  identity -- instantiation already defined the binding before any evaluation ran, so its statement must not
  clobber an earlier assignment (`x = 5; var x;` reads 5, WG-6979 resubmission S1; fixture case `t011`). The
  census group rules (variable statement and list, namespace block and declaration, enum constant tables) sit
  in "Refusals" above.
* **The temporal dead zone is per entry (WG-6979 resubmission S2, final fix).** A run evaluates its closure in its entry
  module's order, so a `let`/`const` cell is TDZ-marked when in *any* entry's `evalOrderFrom` order a piece
  reaching its module precedes its declaration (in a cycle, entering through the other module reverses who is
  defined first). The judging set is every piece that can read a cell while it runs: effectful pieces, and
  pieces whose subtree references a module cell (a direct read `const y2 = bv + 1` reads nothing effectful yet
  is a TDZ read). A piece doing neither is not judged -- judging a cell's own pure initialiser (`let xs = []`)
  would mark it TDZ by itself and refuse its readers. A TDZ cell starts without its slot; a read sequenced
  anywhere is checked (`js.heap.cellHas`, then the value or the thrown ReferenceError), with the no-check
  exception only for a piece that follows the declaration in *every* relevant entry order. A read the model
  cannot sequence is refused by name instead. Fixture cases `t012`, `t015`, `t016` (the cycle entered the other
  way round, and direct reads across modules and within one file, throw at evaluation).
* **Per-entry evaluation order.** `js.mod.eval:<file>` runs the import closure's pieces in the entry module's own
  DFS order (`JsModules.evalOrderFrom` from that file), not the global file order: import order in the entry
  decides between independent modules, as Node's loader does. The nine `failureText` cases of `corpus/web` pass
  on this order: the first host piece of `index-page`'s closure is `tool-card`'s stylesheet cell, whose
  `new CSSStyleSheet` request is the recorded `nohost` log line. A refused piece still refuses the whole
  evaluation (`js.refused.module-evaluation-refused`); a piece that performs host requests is evaluated in
  order with the others, answered from the case.
* **Host-relative initialisers are modelled pieces.** A cell initialiser that is a tagged template whose tag
  makes host requests (a stylesheet builder over `new CSSStyleSheet()`) translates in heap position
  (`taggedTemplateHeap` calls the tag as a call expression is, checking its completion where the result is
  bound), so the cell is a host-relative piece of `js.mod.eval`, not a refusal that poisons every cell its
  module reaches. `js.refused.module-initialiser-refused` and `js.refused.module-state-unknown` no longer
  occur in `corpus/web`; they remain the names for a cell whose initialiser is refused by its own construct
  and for cells a refused effectful piece can reach.
* **Mutable module state is the cell of WG-6636, observed live.** A `Map` registry written through an exported
  function, a symbol-keyed raw marker (`RAW in value` reads the same heap cell), and a loader cache are heap
  cells: writers and readers in any module thread the same starting-heap object, an import names the exporter's
  cell (live binding), and the agreement runs the evaluation pieces first, so a call observes the state the
  top-level statements left. Fixture `module-eval` cases `t005`--`t007` (state across modules, init order).
* **The fixpoint settles mutual piece/callee cycles.** A piece that calls a function which reads a cell the
  piece itself writes (a registration statement calling the registry's writer) is a positive cycle the
  simultaneous rounds oscillate on once one member settles a round late. The full-round fallback
  (`js.fixpoint.seqround`) therefore translates sequentially, updating callee entries within the round, and a
  simultaneous round under the result confirms it; constructs still changing at the limit are refused
  `js.refused.fixpoint-limit` as before.
* **Exact cycles in the fallback (WG-7246).** A sequential pass updates its callable map one entry at
  a time and recomputes host reachability when a function enters or leaves the host set. The subsequent
  simultaneous pass still translates every construct. If its output repeats a previous fallback input
  exactly (all node IDs, callee fields and effect flags), the remaining sequence is periodic. Noema
  selects the input at the original final round by position within the period and executes that round,
  including its full simultaneous check. Repetition alone never qualifies as convergence. The
  `js.fixpoint.cycle` span records the period and the number of redundant rounds skipped. Partial
  rounds also depend on read sets and prior translations, so this rule applies only to the full
  fallback. The `--validate-reuse` reference reconstructs both maps per construct and runs the
  original schedule without skipping cycles.
* **Dynamic import is a host module-load effect.** `import(specifier)` (ECMA-262 16.2.1.5.2) evaluates its one
  argument in order, then performs the host request `[loadModule, specifier]` (`js.host.loadModuleV` /
  `loadModuleH`, evidence host-relative): the host loads the recorded module source for the specifier and
  answers its namespace promise. Arbitrary code the specifier denotes is never translated to definitions.
  The specifier is the evaluated runtime string (a computed widget path, a Blob URL minted by the host, a
  literal): it is recorded verbatim in the request log on both sides. Boundaries, by name: an argument count
  other than one is `js.refused.call-arity`; in a pure callback a dynamic import is
  `js.refused.callback-effect`; a member call on a namespace bound to a local (`const m = await import(x); m.f()`)
  is not carried (`js.refused.method-<name>`) -- the carried forms are the import returned or cast as a value
  and a member called on the awaited import itself, whose receiver is hostish. Fixture `module-eval` cases
  `t008`--`t010`: literal and computed specifiers resolve to the recorded file, and a Blob URL's source is the
  string recorded in the `new Blob` request.
* **The driver loads recorded sources.** During a case call the driver's resolve hook intercepts each dynamic
  import, logs and answers `[loadModule, specifier]` like any request, reads the recorded source (the resolved
  file's text, a `data:` URL's text, or the Blob argument string), and returns a `data:` wrapper module whose
  exports are host handles: calls into the loaded module are recorded `apply` requests, answered from the
  case, so kernel and Node logs and answers stay in step. Static imports of the case's module graph (loaded
  before the call) are never intercepted. A specifier that resolves to no recorded source (an uninstalled
  bare package) cannot be answered this way.

## Iteration protocol, generators and Error objects (WG-6638)

`TypeScriptPlugin.JsIter` holds the library; the translation is in `JsTranslate.lean` (`yieldEff`, `forOfProto`, `iterToArr`).

* **The protocol.** `for (const x of e)`, `[...e]` and `const [a, b] = e` walk `e` through `GetIterator`, `IteratorStep` and
  `IteratorClose` (ECMA-262 7.4) when the checker types `e` as `Generator`, `Iterator`, `IterableIterator`, `Iterable`, an
  object type with a `[Symbol.iterator]` member, or a class or interface of the program; arrays, strings, tuples, sets and
  maps keep their own walks (a protocol walk of an array value at run time uses a list iterator, object class 7, that reads the
  length at every step). `break` and a `return` through the loop call the iterator's `return()`, an exception out of the body
  calls it and ignores an error of the call, an iterator that is done is not closed, array destructuring closes an iterator
  that has more values than the pattern has positions and a pattern with a rest element reads it to the end. A `break` or
  `continue` that names the label of a loop outside a protocol loop is `js.refused.iterator-close-labelled`; a destructuring
  pattern as the `for...of` variable is still `for-of-pattern`; the iteration of a `Set` or `Map` through the protocol (typed
  as `Iterable`) is the run-time refusal `js.refused.collection-iterator`. `it.next(v)`, `it.throw(e)` and `it.return(v)` on a
  value typed as an iterator resume a generator natively (the answer is an iterator-result object `{ value, done }`) and call
  the method of any other object.
* **`Symbol.iterator`** is the well-known symbol object, made on first use and kept as a hidden property of
  `Object.prototype`; the property key it names is the byte `2` followed by the name `iterator` (a byte string of odd length,
  so a class prototype of the starting heap names it without the heap index of the symbol). A method `[Symbol.iterator]() {}`
  or `*[Symbol.iterator]() {}` of a class is carried; `{ [Symbol.iterator]: ... }` and any computed key of an object
  literal in a function that threads the heap is evaluated, then the value, then the property is defined. The other
  well-known symbols are `js.refused.well-known-symbol`.
* **Generators.** A generator function or method (`function*`, `*name() {}`) threads the heap and, when called, evaluates the
  parameters (defaults and patterns), allocates the generator object (class 6, hidden properties `%st` and `%k`) and answers
  it. `js.Value` has a last constructor `kont`: a kernel function of the heap, the sent value and the resumption mode that
  holds *the rest of the body* after the `yield`, closed over the variables it uses (loops are join points, which the closure
  captures, so a `yield` inside a loop, a `try`, a `for...of` or a `switch` is the same rule). `yield e` answers
  `genYield value continuation`; `yield* e` is a loop of continuations over the inner iterator, with the mode and the sent value
  it was resumed with, and its value is the inner return value. `js.heap.genStep` is `GeneratorResume`: a generator that is
  done answers `{ done: true }`, and a `throw(e)` is delivered at the `yield` (the `catch` and `finally` blocks run), a
  `return(v)` as the thrown marker `genRetMark v` that no `catch` catches and every `finally` runs under, which `genStep` turns
  into `{ value: v, done: true }`. A suspended generator is a value of the heap: the continuation is closed over the heap
  variable too, but the heap it resumes with is the one it is given. Refused by name: `js.refused.async-generator`,
  `js.refused.generator-host` (a generator whose function calls the host), `js.refused.yield-outside-generator`; a generator
  closure (`function*` expression) is still `js.refused.generator`; a `return`, `break` or `continue` inside a `try` with a
  `finally` runs the block first (WG-6639, below). `generatorYieldStar` of `adversarial/r1-b` declares its generators inside the
  function, which stays `js.refused.function-declaration` (a function declaration inside a function is not translated); the
  same program written with the generators at module level is in `fixtures/iteration`.
* **Error objects.** `new Error(m)`, `TypeError`, `RangeError`, `SyntaxError`, `ReferenceError`, `EvalError`, `URIError` are
  error values (`js.Value.err name message`, as before); the TypeErrors and RangeErrors of the translation are the same
  values. `e instanceof Error` holds for every error value, `e instanceof TypeError` (and the others) for the values of that
  name; `e.message` and `e.name` are read as before. A class that `extends Error` is carried: the heap has an `Error.prototype`
  object (index 2, with `name` `"Error"` and `message` `""`) that the prototype of such a class inherits from, `super(message)`
  (or the implicit constructor) defines the own non-enumerable property `message` unless the argument is `undefined`, the
  instance is an ordinary object whose prototype chain holds `Error.prototype`, so `e instanceof Error` and
  `e instanceof ApiFailure` hold and `e.name` is `"Error"` unless set. `stack` is host (not modelled); `new Error(m, options)`
  and `super(m, options)` are `js.refused.error-options`; a class extending another built-in or a host class is
  `js.refused.class-extends` as before. The instances of the built-in error constructors are values, not heap objects: an
  `Error` stored in a property keeps no identity (`e1 === e2` is a comparison of values).
* A protocol `for...of`, a `yield` or a user-iterable walk inside a local arrow or function expression (a closure) is still
  `js.refused.effect-position`; the same loop in a function of the module is translated (`fixtures/iteration`).
* A generator that is resumed (`next`, `return` or `throw`) while it runs throws the TypeError "Generator is already running"
  (GeneratorValidate): `js.heap.genStep` marks the generator executing (state 3) while its continuation runs.
* A class declared inside a function (`classIterator` of `adversarial/r1-a`) stays `js.refused.class-declaration`; it is a
  local class declaration, not an iteration form.

## `return`, `break` and `continue` through `finally`, and JSON (WG-6639)

* **`try ... finally`** (ECMA-262 14.15.3). The finally block is translated once for the normal completion and once for a throw
  that is propagated again after it, and once more *at each* `return`, `break` and `continue` inside the `try` or `catch`
  block, in the context outside the statement (`Ctx.retHook`, `LoopCtx.brkK`, `LoopCtx.cont`): the returned value is computed
  first and bound, the iterators of protocol loops inside the statement are closed, the block runs, and then the completion
  continues to where it was going, through the enclosing `finally` blocks in turn. A `return`, `break`, `continue` or `throw`
  in the finally block is a completion of the outer context, so it replaces the pending one with no further rule. The
  `js.refused.finally-abrupt` refusal is gone. Fixture `fixtures/finally-routing`.
* **`JSON.stringify`, `JSON.parse`** (`TypeScriptPlugin.JsJson`; calls are effects over the heap: `jsonEff`). Stringify is
  SerializeJSONProperty/Object/Array of ECMA-262 25.5.2: `toJSON`, a replacer function or array, `space` (number or string),
  `QuoteJSONString` with lone surrogates as `\uXXXX`, numbers by `numToStr` (`null` when not finite), omission of `undefined`
  and functions in objects and `null` in arrays, the keys in `[[OwnPropertyKeys]]` order (integer keys first), and the V8
  TypeError of a cycle (`Converting circular structure to JSON` with its path lines) and of a BigInt. Parse is the grammar of
  ECMA-404 with V8's SyntaxError message for each failure (its position, line and column, the context of an unexpected token),
  objects built with `CreateDataProperty` in order, and a reviver (`InternalizeJSONProperty`). Refused by name: a reviver that is
  not a function expression of at most two parameters without `arguments` (`js.refused.json-reviver-context`: V8 passes a
  third argument, the source text of a primitive); at run time an object of a class other than ordinary objects, arrays and
  functions (`js.refused.json-object-class`) and a cycle through an object whose constructor is neither `Object` nor `Array`
  (`js.refused.json-constructor-name`). Fixture `fixtures/json`.
* A numeric literal key of an object literal on the heap (`{ 2: x }`) is the key `"2"`; the record (value-model) literal still
  refuses it.

## Module-internal functions, class instances and error objects (WG-6640)

* The run's instrumented copy: `scripts/ts-coverage.sh` writes `OUT/webdist-inst` with `driver.mjs instrument`, a copy of the
  emitted JavaScript in the run's out directory (the corpus is only read). Each module gets an export list of its
  module-internal top-level `function` and `class` declarations (tsc emits them at column 0; a name the module already
  exports is not added twice), so a case can call a function that no export reaches. Bare import specifiers that the
  project's import map (the `<script type="importmap">` of its HTML pages) names are rewritten to the mapped files. The
  host the modules see is the recording stub host generated from the declarations (WG-6643, below); no hand-written
  stubs remain.
* A case key `new:<key>` constructs the class (`new C(args)`); its result is the instance. The agreement runs the class's
  constructor definition (`newEff` builds it the same way) and renders the instance.
* A value `new:<hex class key>(v,...)` is an instance of the class built with the values before the call, for a function
  that threads the heap (`JsAgree.importAll`); the class key is written as `str:` hex units. The class is loaded by the driver
  before the line is read (`preloaded`).
* An object whose prototype chain holds `Error.prototype` is an error to both sides: the Node driver renders
  `err:<name>:<message>` for `v instanceof Error` (and `throw:<name>:<message>` when thrown), and `JsAgree.errParts`
  reads `name` and `message` through the heap (own, then along the chain) for the same text. `Error.prototype` is the
  intrinsic object of the starting heap whose own `name` is `"Error"` and `message` is `""`.
* `corpus/web`'s `failureText` cases (`web.cases.tsv`, WG-6979): the Node side answers `nohost` with the log
  `[new,hostfn:CSSStyleSheet]` -- evaluating `index-page`'s closure under the stub host runs `tool-card`'s
  stylesheet cell first and the answers run out there. The kernel agrees: `js.mod.eval:src/pages/index-page.ts`
  runs the closure's pieces in the entry's evaluation order (WG-6979 above) and stops at the same unanswered
  request. The cases of `admin-page.ts` (`failure`) load, since its imports are only `export.ts` (`fflate`) and
  the pure modules.

## Optional chains and tagged-template identity (WG-6692)

* An optional chain (ECMA-262 OptionalChain) is translated by splitting it at each `?.` from the inside out (`chainExpr` in
  a pure position, `chainEff` in an effect position, both entered from the gates `expr` / `effExpr`): the receiver of the
  innermost `?.` is evaluated once into its slot, a nullish value ends the whole chain with `undefined` (the arguments and
  the rest of the chain are not evaluated), and otherwise the chain is translated again with that `?.` read as a plain
  access over the evaluated receiver. The translation hides the `?.` token of the link it has tested (`Tree.hideQDot`), so
  every rule for an ordinary access, call or element access applies to the rest of the chain, and a link whose `?.` is still
  visible cannot reach a rule that would ignore it. `delete a?.b` answers `true` when the chain ends. `o.f?.(x)` evaluates `o`
  and `o.f` for the test and calls with `o` as `this`; a member that may be an accessor, or a host member, is refused
  (`js.refused.optional-call-accessor`), and so is an element callee (`js.refused.optional-call-element`). Fixture
  `chain-collisions`.
* A tag that returns, stores, compares or passes on its `strings` parameter, or writes to it, is refused
  (`js.refused.template-object-identity`): ECMA-262 GetTemplateObject makes one frozen array per site, an identity the
  translation does not model. A tag that only reads the length and the elements is exact. A tag that is a namespace member
  (`N.tag`) or is parenthesised is a function of the program like an identifier tag; a tag computed at run time is refused
  (`js.refused.tagged-template-tag`).

## Tagged templates, reduce with an index, and call results in heap functions (WG-6641)

* A tagged template in a heap-threading function translates where its call's result is bound or returned
  (`taggedTemplateHeap`, through `exprTop`): the tag is called as a call expression is, with the heap appended when it
  threads it, and a tag that makes host requests or may throw is called the same way (WG-6979: a stylesheet cell
  initialiser is such a position). Nested in another expression, or as the value of a host property write, it still
  refuses by name (`js.refused.tagged-template-heap`). Fixture `tagged-heap`.
* A tag with a rest parameter takes the substitutions past its fixed parameters as its rest array (`tagArgs`). Fixture
  `tagged-rest`.
* `String.raw` of a template is the source text of each part (`rawTemplate`): a backslash stays two characters. A source
  with a CRLF line terminator inside a template is not normalised to LF as the raw strings require (not modelled).
  Fixture `string-raw`.
* `reduce(f, init)` with a callback of three parameters folds over the elements paired with their indexes
  (`js.lib.arrReduceI`). `reduce(f)` with an index still refuses (`js.refused.callback-arity`). Fixture `reduce-index`.
* A call that may throw, as the value of a property write of a heap function, is checked before the write (`heapWrite`).
  Fixture `call-write`.
* `a.join(sep)` on an array-typed receiver that needs an effect sequence (a map call, say) joins the receiver's
  elements after evaluating it (`callEff`). Its receiver with a nested callback that is itself an effect (a map of a
  map inside a heap map) fails at run time with `js.refused.not-an-array` in the agreement, which is not yet diagnosed.
  Fixture `join-effect` covers the cases that agree.
* `x instanceof Array`: decided by the checker's type of `x` (an array or a primitive), otherwise by the value's tag
  (`js.lib.isArrayV`) outside a heap function. Fixture `instance-array`.
* `o.k++` and `o.k--` as statements of a heap function change the property (`heapWrite` with `PlusPlus`/`MinusMinus`),
  and such an increment makes the function thread the heap (`needsHeapSyntax`). In an expression position they still
  refuse. Fixture `incr-property`.
* A callback's destructuring parameter (`([k, v]) => ...`) binds its pattern from the element (`cbPatterns`). Fixture
  `param-pattern`.
* Still refused by name, with the census location: a spread argument of a host (DOM) method call such as
  `tbody.replaceChildren(...rows.map(...))` (the DOM host is not modelled); local class and generator declarations inside
  a function; `[Symbol.iterator]()` members of object literals; the effect-position refusals listed by the census.

## The host boundary (WG-6643)

Owner decision D18 (`docs/proposals/js-layer3-synthesis.md`): the host is what the declarations the program compiles
against declare and Noema does not model. Nothing in the translation or the agreement names a browser API.

* **Where it comes from.** The checker export records, for every symbol declared outside the project, its declaration
  file (`ORIGIN <sym> <hex origin>`: `lib/<file>` for TypeScript's default library, `pkg/<path>` for a package under
  `node_modules`, `file/<name>` otherwise). `TypeScriptPlugin.JsHost.Boundary.of` classes a symbol as host when its origin
  is a default-library file that is not ECMAScript (`lib/lib.es*`, `lib/lib.decorators*` are ECMAScript: `lib.dom`,
  `lib.webworker`, `lib.scripthost` are not), a package's declaration (`@types/node` included), or an ambient declaration
  of the project (`declare`, a `.d.ts` file); and a binding imported from a module with no project target is a host
  module binding. The `WebAssembly` namespace is the one ECMAScript global classified host (WG-6978, below):
  its operations are host requests here, and the module semantics behind them are the Wasm family's. Other
  ECMAScript built-ins stay exact where they are modelled and refused by name where they are not (`Intl`): they are
  never host. A `Date` with no argument reads the host clock, which is a recorded host input (the request `[clock]`),
  not a host global.
* **Requests.** A host access is the effect `js.host` with an array request whose first element is the operation:
  `[global,name]` (a host global variable read), `[get,h,key]`, `[set,h,key,v]`, `[apply,f,this,args...]`,
  `[new,f,args...]`, `[clock]`, `[moduleURL,path]`, `[promiseWait]` and callback reports `[ret,v]` and `[thrown,v]`. A method call `o.m(args)` is a `get`
  made before the arguments are evaluated, then an `apply` with `this` the receiver (ECMA-262 13.3.6.1). A host global function or class and a host module binding are constant
  handles (`hostfn:<name>`, `hostfn:<module>.<export>`); reading them is not a request. Handles are identical exactly
  when their names are. On a value of the program (a record the host answered), `js.host.getV/getH`, `setV/setH` and
  `methodH` do the ordinary operation; a call of a non-host value is `js.refused.host-call-of-program-value` at run time.
* **Answers** (`host:` field of a case): a value; `thr:v` (the host throws `v`); `cb:<i>(v,...)` (the host calls the
  request's argument `i` with the values); `new:<i>(v,...)` (fewer than four digits, so never a class key of the
  `new:<hex key>(...)` argument form: the host constructs the request's argument `i`, a class of the program); and
  `call:<v>.<hex method>(v,...)` (the host calls the method of the instance of the program that holds the handle `v`).
  The program's result of the last three is reported as `[ret,v]` or `[thrown,v]`, and the next answer continues the
  original request. When the answers run out the output is `nohost`, on both sides.
* **Recorded events.** A `turns` case can deliver a callback on a later turn. Once the ready promise jobs have run,
  a pending entry result requests `[promiseWait]`. Its answer `event:<k>(v,...)` invokes the program function
  previously logged as `fn:<k>` with the supplied arguments and the current heap. Function IDs start at one.
  The callback can settle a different promise or leave the entry result pending. Its return or throw generates
  `[ret,v]` or `[thrown,v]`. Supply `undef` to acknowledge that report. The driver drains ready jobs before the
  next wait. An event must name a previously recorded function and can appear only in answer to `[promiseWait]`.
* **Module URL.** Each direct `import.meta.url` read requests `[moduleURL,path]` at that expression. For
  `src/worker.ts` the path operand is the JavaScript string `worker.js`. The translation strips a leading
  `src/` and changes a trailing `.ts` to `.js`. The Node driver installs a getter on that module’s `import.meta`
  using its emitted relative path. Supply the loader’s URL as the recorded string answer. The read is host-relative.
* **Logs.** Both sides log every request: the operation's name as text, each operand in the value form, a function of
  the program as `fn:<k>` (the order in which the case's requests first name it). A case agrees only when the output and
  the log are both identical.
* **The stub host.** `noema-ts host-boundary EXPORT PROJECT OUT` lists the boundary the program refers to:
  `GLOBAL var|const <hex name>`, `MODULE <hex specifier> <hex export>` and, for a program that reads the host clock,
  one `CLOCK` line (WG-6978: the driver then answers the program's `new Date()`/`Date.now()` from the case instead of
  the machine clock; the driver touches every lazy global of Node at startup, while the real constructors are still
  installed, so a lazy Node module is never loaded against a stub handle). A host global function or class, and a
  declared variable that is also an interface (the declaration files' pattern for a constructor such as `HTMLElement`),
  is `const`: a handle, not read by a request. `driver.mjs instrument` writes a stub module for
  each host module and `driver.mjs call` installs the globals: a `var` is read by a request, a function or class is a
  handle (a `Proxy` whose every access is a request). Each case runs on a fresh module graph (`module.registerHooks`
  appends the case to every module URL), so module evaluation and its host requests happen in every case, as in the
  translation, which drives `js.mod.eval:<file>` with the case's answers before the call.
* **Evidence classes.** The census prints `EVIDENCE exact=N host-relative=N refused=N` and marks constructs
  `TRANSLATED` (exact), `HOST-RELATIVE` (its type carries `js.host`: exact only given the host's answers) or `REFUSED`;
  `scripts/ts-coverage.sh` prints the three counts. A host-relative construct is never counted as exact.
* **Refusal names.** `js.refused.host-access-position` (a host access where its request cannot be sequenced, such as a
  host read in a parameter default), `js.refused.host-module-namespace` (a host module's binding used as a value other
  than a handle), `js.refused.host-optional-chain`, `js.refused.host-compound-assignment`, `js.refused.host-subclass` (a
  class extending a host class: its instances are made by the host's constructor and inherit host members; not modelled),
  `js.refused.host-callback-without-function` (a call-back answer in a function without the heap),
  `js.refused.host-function-in-exact-call` (at run time: a function that makes host requests reached through the invoker
  without effects, where the static reach below did not foresee it). Decorators are ECMAScript semantics, not host:
  they are applied by their own construct since WG-6980 (below), through the host invoker when their bodies call the
  host.
* **Fixtures.** `fixtures/host-boundary`: call order and arguments, a host throw caught and uncaught, a host global read,
  handle identity (same and different handles), a member write then read, an event callback the host calls (`cb:1()`),
  answers that run out; `src/element.ts` is a host subclass with `super()` and a lifecycle callback, refused
  (`js.refused.host-subclass`) and so without a case. `src/statics.ts` is a static field whose initialiser makes a host request (WG-6732), without a case: its js-census must print no `UNTYPED` line. `fixtures/host-log-negative`: the same functions against
  expectations whose results are Node's and whose logs differ (requests swapped, a request missing, a call-back report
  missing); every case must DISAGREE:
  `noema-ts js-agree <export of host-boundary> plugins/typescript/fixtures/host-boundary
  plugins/typescript/fixtures/host-log-negative/cases.tsv plugins/typescript/fixtures/host-log-negative/expected.tsv`.
* **Functions that make host requests, called by the program** (owner decision: two invokers). A closure, an
  object-literal method or a class member that makes host requests is translated with the host effect.
  `js.heap.invokeH` carries the host effect and calls every function; `js.heap.invoke` has none and refuses such a
  function at run time. A call uses `invokeH` (and its caller becomes host-relative) only where its callee may be one of
  them (`JsHost.Reach`): a method call whose property name is that of a host-requesting method or property value, a call of
  a variable bound to one, or a call of a parameter or other unknown binding when such a function escapes into the
  program (passed to a function of the program, returned, stored). A function given to the host or to a built-in does not
  escape. The built-ins that call a function value (`map`, `filter`, `forEach`, `reduce`, `sort`, collection `forEach`)
  have lifted copies `<name>.host` (`JsHost.liftHost`, made from their definitions by renaming the invoker and putting the
  host effect on the last arrow); a call passes a host-requesting callback to the lifted copy. Such a callback is never
  inlined, so its function threads the heap. Fixture `host-closures`.
* **Classes that extend a host class.** `class C extends H` where `H` is a host constructor is a class of the table
  (`ClassInfo.hostBase`). `super(args)` (or an implicit constructor) is the request `[new,H,args...]`; the instance `this`
  is an object of the program's heap, with `C.prototype`, that holds the handle the host answers under a key no program
  can name (`js.host.link`). A member the host's declarations give (`this.title`, `this.dataset`) is read, written and
  called on that handle (`js.host.getH`, `setH`); the class's own fields and methods are the program object's, exact. An
  instance sent to the host is sent as its handle. A class is a value (its constructor object, `classObjIdx`), so it can be
  given to the host, which may construct it (`new:i()`, through `js.heap.constructH`) and call its lifecycle callbacks
  (`call:v.connectedCallback()`, the instance found by its handle, `js.host.findInst`). On the Node side a handle's
  `prototype` is the handle `<name>.prototype` (no request); `new` with another new target makes an object with the new
  target's prototype linked to the answered handle, and a member read or written through the prototype handle on a
  linked instance is a request on its handle. Fixture `host-element` (`super()`, a field, a host member write, the
  callback invoked by the host, a host throw in the constructor and in the callback). A decorator that registers the
  class with the host does so through this same boundary (WG-6980, below).
* **Positions.** A call that may throw is checked where the effect sequencing binds its value (the value of a host write,
  an argument of a request). A parameter default with effects (a host read) is evaluated in sequence only when the
  argument is `undefined`. Fixture `host-positions`. Iterating a host value (`for (const x of
  root.querySelectorAll(...))`) is modelled since WG-6977 as one request `[iter, h]` answered with the recorded
  elements (see "Array.find and host iteration" below); it is not the iterator protocol run as requests on an iterator
  handle, and a live, infinite or mutating host iterator is outside that bound.
* **The no-hand-list check.** This must print nothing:

  ```sh
  grep -nE "[\"'](document|window|fetch|HTMLElement|customElements|localStorage|sessionStorage|Worker|requestAnimationFrame|querySelector(All)?|addEventListener|console|location|navigator|Blob|CSSStyleSheet|setTimeout|setInterval)[\"']" \
    plugins/typescript/TypeScriptPlugin/Js*.lean plugins/typescript/agreement/driver.mjs \
    plugins/typescript/export/tsexport.cjs scripts/ts-coverage.sh
  ```

  It covers the translation, the census, the agreement and the Node driver. `TypeScriptPlugin/Query.lean` (the
  tree-sitter query classifier, outside the ingestion path) still classes effects by callee text and is not covered.

## Modelled host globals, constructors, the Date clock and ambient declarations (WG-6978)

The host boundary is completed for the globals and constructors the declarations give, keyed only by the general
JS/BOM names and their declared signatures (nothing is keyed by a project, a file or a corpus identifier):

* **Host constructors.** A constructor the host declares (a DOM or web-worker class such as `Blob`, `URL`,
  `URLSearchParams`, `FormData`, `CSSStyleSheet`, `TextDecoder`, `Worker`, `Option`, and every other class the
  non-ECMAScript default libraries or a package declare) is a constant handle. `new C(args)` in an effect position
  is the request `[new,C,args...]` (`js.host.newV`/`newH`, through `hostEffE`); its result is a handle, and member
  reads and calls on it are requests by the member's host declaration, as for any host value. The same machinery
  carries a constructor of a host module (`new THREE.Mesh(...)`: a namespace member handle). There are no stub
  constructors: the arguments are evaluated in order and sent, the host's answer is the object, and the construct is
  host-relative evidence, exact only given the answers. Bounds, by name: a construction in a closure callback is a
  host-relative closure (never a pure inline); a construction whose position must stay a pure kernel function, or
  where its request cannot be sequenced, is refused by that position's name (`js.refused.callback-effect` where the
  pure-callback rule is what refuses it); a construction where its request cannot be sequenced is
  `js.refused.host-access-position`; a member the declarations do not give to the host on a value of the program
  keeps its builtin refusal (`js.refused.method-<name>`). ECMAScript constructors include `Set`, `Map`, `Date`,
  the error constructors, `ArrayBuffer`, typed arrays, `Proxy` and `Promise`. A Promise executor runs in the program
  and can register a callback with the host. The host-constructor examples are in `host-boundary/src/ctors.ts`
  (Blob, URLSearchParams, URL, CSSStyleSheet, TextDecoder, FormData, Worker).
* **The Date clock.** `new Date()` and `Date.now()` with no argument are the request `[clock]`
  (`js.host.clockV`/`clockH`), answered by a number of milliseconds from the case. For `new Date()` the answer goes
  through the modelled one-argument constructor (`js.date.fromValue`); for `Date.now()` through `js.date.clip` of its
  `ToNumber`. The listing carries `CLOCK` and the driver delegates every other `Date` form to the real constructor,
  so the two runs log the same request. ISO text parsing, `getTime`, `toISOString` (including its thrown RangeError
  for an invalid date, and the NaN time of a blank or out-of-range ISO text) use the Date model. A nonblank non-ISO
  text is still `js.refused.date-parse-non-iso` (D20). Bounds: a clock read with an argument keeps
  `js.refused.date-clock` (fixture `date`, `src/clockrefused.ts`, census-verified, no agreement case); a clock read
  in a closure callback (`xs.map(() => Date.now())`) is a host-relative closure, and in a position that must stay a
  pure kernel function it refuses by that position's name; an answer that is
  not a number of milliseconds fails where it is converted (an object answer is
  `js.refused.object-to-number`). `date.toISOString()` is recognised as may-throw by method name and the checker's
  type of the receiver, and a modelled call with a may-throw or host operand — a nested `toISOString()`, a string
  `slice` of one, a clock-read receiver — is sequenced through `genCall` and read through `callExpr`, instead of
  refusing as `js.refused.call-position` (a string `slice` is routed by its receiver type, never to the heap array
  method). Fixture `date` (`nowMs`, `todayIso`, `isoTrim`, `dayOfDefault`, negative/NaN/fractional clock answers,
  invalid and local ISO texts; `src/clockrefused.ts` is the with-argument refusal, census-verified, without a case).
* **Ambient declarations.** A `.d.ts` file's nodes are accounted one-for-one only after a structural check
  (`TypeScriptPlugin.JsAmbient.declarationsOnly`): no runtime statement or expression outside a type subtree, and
  every declaration without an initializer or a body. Initializers are detected from the exported value children
  beyond the declared name (the export emits no `=` token child for declarations): a second value child of a
  variable, property, enum member or parameter declaration, and a default on a binding element. The type-subtree
  walk is transparent through value wrappers (`as`, `!`, …) and suppresses only the type arguments — never the
  expression — of an `ExpressionWithTypeArguments`; an import-equals declaration and a decorator are runtime
  syntax. A verified file's runtime nodes are host-boundary declaration entries (`translated` in the census; its
  type-level nodes stay `erased`, its tokens `lexical`). A `declare module`/`declare global` subtree in a `.ts`
  file passing the same check is accounted the same way, descendants included (`JsCensus.inDeclMod`). An import of
  a module with no project target that the boundary carries is a linked host-module entry, not `external-module`
  (`JsCensus.hostAlias`); an `ExternalModuleReference` under an import type is erased with its type, elsewhere
  refused. Bounds: a file (or `declare` subtree) that fails the check is not accounted at all — its runtime
  statement, initializer and calls refuse by name through the ordinary verdicts (`module-statement`,
  `import-equals`, `external-module`, `callee-refused`, ...). Fixtures: `ambient-dts` (an ambient module, a
  verified `declare global` block in `use.ts`, and uses agreeing over the stub host) and `ambient-dts-bad` (one
  file per falsified shape — import-equals, export-assignment call, computed enum member, heritage call,
  destructure default, `as`-wrapped and identifier and regex initializers, property initializer, parameter
  default — each refusing by name in the census, attributed by file).
* **`WebAssembly`.** The namespace is a modelled host global (a constant handle): `WebAssembly.instantiate(...)` and
  `instantiateStreaming(...)` are host requests (a `get` of the member, then an `apply`), and the host answer
  supplies the instance. That is the whole of this family's claim: compiling the module and calling its exports
  (`instance.exports`, the export functions' calls) are the Wasm family's semantics, refused here by their ordinary
  names where they reach a modelled-call position, and host-relative where the host answer carries them. Fixture
  `host-boundary` (`wasmInstance`, answered with a settled result record) covers the instantiate request itself.

## Local classes, the join of a nested map, and their sub-cases (WG-6641, second part)

* A class declared in a function body is a construct of its own (`constructs`, keyed by its node), in the class table of
  the program; its statement binds nothing (`stmt`), and `new C` reads the class through the table. A reference to the
  class name before its declaration in the source is refused (`js.refused.class-use-before-declaration`). Fixture
  `local-class`. Not modelled: a class that captures a variable of its function (its member refuses with
  `js.refused.free-identifier`), and the identity of the class across calls of its function (each call makes a new class
  object in JavaScript; here it is one class, so `instanceof` on an instance of an earlier call answers as the same class).
* An effect-position join of a map's result in a heap-threading function reads the heap array through `js.heap.toArr`
  (the join of a map of a map is fixed; fixture `join-nested`).
* A function (a generator too) declared in a function body is a construct of its own, keyed by its node, and a call reads
  it through the callees of the program; its declaration statement binds nothing (hoisting). A nested function that
  captures a variable of its function refuses by name in its body; the identity of a nested function across calls of its
  enclosing function is not modelled (each call makes a new function object in JavaScript). Fixture `local-function`.
* `a.reduce(f)` without an initial value, with a callback of three parameters, folds over the (element, index) pairs
  after the first element (`js.lib.arrReduce1I`); the empty array throws as before. Fixture `reduce-index-noinit`.
* Computed method names in an object literal (`[Symbol.iterator]() {}`, `[key]() {}`) evaluate the key expression first,
  then store the function under `ToPropertyKey` of it (fillLit, heap path). Fixture `wk-iterator-method`.
* Fixture `cases.tsv` lines carry the arguments only; the expected answers are in `node.tsv`. A fourth field is passed
  to the function as an argument.
* `a.findLast(f)` of an array, with the receiver reached through type-only wrappers (`(xs as unknown as T).findLast`):
  a pure fold (`js.lib.arrFindLast1`), read as a value (`isArrayFindLast`, `genCall`). A cast answers the value of its
  operand, so `recvIsArray` and `receiverNullableF` look through `as`, `satisfies`, `!` and parentheses. Fixture
  `find-last`.
* A tagged template of a heap-threading tag nested in another expression (an operand, an argument, an array element) is
  an effect node (`isEffNode`) sequenced in `effExpr` like a call: its completion is checked, then its value is the
  operand. A pure function of the program that cannot throw is called as a value after its arguments are sequenced
  (`callEff`, identifier callee). Fixture `nested-tagged`. Still refused: a tagged template under `pure` (a callback that
  threads no heap), and a host property value (`js.refused.tagged-template-heap` in a host effect).

## Evaluation order of expressions with effects (WG-6689)

An expression with an effectful subexpression (a call that threads the heap or may throw, an `await`, an assignment, a
`++`/`--` on a property) is translated by lifting each effect into a sequence, left to right, in the order ECMA-262
prescribes, and binding its value at a slot (`preSlot`) that the surrounding expression then reads. `needsEff` decides
whether a node has such a part; `effExpr` sequences it; a node without one stays a plain kernel expression.

* **Covered positions.** Call arguments (member read, then arguments, then the call), operands of binary and unary
  operators, object and array literal members, computed keys, template parts, `&&` `||` `??` (the right operand only when
  it is reached), the conditional, `new` arguments, spread arguments, `switch` discriminant and case tests (a test runs only
  when the earlier ones have not matched), a `for-of` iterable, and `await` inside any of these.
* **Assignment as a value.** `x = e`, `o.k = e`, `o[k] = e`, and the compound forms read the target's object and key first
  and bind them, read the old value, then evaluate the right operand, then write (13.15.2). `o.k++`, `++o.k`, `o[k]--` give
  the old number (postfix) or the new one (prefix) after the write. `&&=` `||=` `??=` write only when the short circuit
  does not apply. A simple array or object destructuring assignment to locals sequences its initializer reads in order.
* **Optional chains** sequence their effects only; the short circuit of `?.` is not part of this capability.
* **Named refusals** (each has a negative case in `fixtures/eval-order`): `js.refused.destructuring-assignment` (a destructuring assignment whose target is a property),
  `js.refused.logical-assignment-target`, `js.refused.assignment-position` (an assignment target of another shape),
  `js.refused.compound-on-nullable`.
* Fixture `eval-order`: 65 functions, 133 cases, Node's answers recorded in `node.tsv`; every case agrees.

## Coverage aimed at large programs (WG-6752)

* **Calls of a function value that is neither a name nor a member** (`valueCallee?`, `callEff`): an immediately invoked
  function `(function () {...})()` or `(() => ...)()`, a call of what a call answers `f()()`, a function chosen by `?:`,
  `||` or `,`, under parentheses, `as` and `!`. The callee is evaluated first, then the arguments, and the value is called
  with `this` undefined (ECMA-262 13.3.6.1: the callee is not a Reference to a property; a module is strict code). A
  function written in place is exactly that closure; any other value is called through the host-capable invoker. A value
  that is not callable is refused at run time (`js.refused.not-callable`).
* **Calls through a property reference** (WG-7059). A grouped method `(o.f)()` and a computed method
  `o[k]()` preserve the base object. The translation evaluates the base, key and property once, before evaluating
  the arguments. An optional link tests its operand at that point. A nullish base skips the key, and a nullish
  optional callee skips the arguments. An ordinary lifted function or object method binds the receiver at the
  call site. An arrow keeps its lexical `this`. The ambient `Function.prototype.call` takes the receiver from
  its first argument. A user-defined method named `call` follows ordinary property dispatch.
* **Receiver types.** TypeScript's explicit `this` declaration occupies no JavaScript argument position.
  The function object accepts the receiver separately. A direct call in a module binds it to `undefined`.
  Fixtures `value-call`, `effect-order` and `call-references` exercise these distinctions.
* **A class that implements a host interface** (`class R extends Body implements Response`): only the `extends` clause
  makes a base class, so an `implements` clause, which names a type and is erased, no longer makes the class a host
  subclass (`js.refused.host-subclass` stays for an `extends` of a host class). Fixture `implements-host`.
* **Shorthand properties and assignment targets.** In `{ logger }`, the exported identifier names
  the property. Its `ShorthandPropertyAssignment` parent records the compiler's lexical value symbol.
  Closures capture that binding and object construction reads it at evaluation time. For a
  destructuring write, the translator also checks that the receiver of the assignment is a mutable
  local or parameter. Older exports can establish a unique module binding for a read. Ambiguous
  reads produce `js.refused.shorthand-property-assignment`. Fixture `shorthand-module` checks
  imports, shadowed names, capture after a write, and a destructuring assignment observed by a closure.
* **Dangling definitions, by root** (telemetry): the span `js.settle.dangling-roots` of a `js-census --telemetry` run names
  the definitions missing from the program that take rows down, with the number of rows each takes down
  (`danglingRoots`). `js.refused.dangling-definition` is never a cause of its own: it propagates the refusal of the
  missing definition, which the census names on that construct's own row.
* **A class of another program of the ingest** (interim, until WG-6758 links the programs): an ingest exports each
  program's own files, so a name imported from a project source file that another program exports (import target
  `E<file>`, `Tree.otherProgOf`), or a symbol whose declaration is in such a file (`ORIGIN file/<name>`, not a `.d.ts`),
  names code this program cannot translate (`fromOtherProgram`). A class whose base, or an ancestor's, is one is refused
  as `js.refused.base-in-other-program` (was `js.refused.class-extends`); `instanceof` and `new` of one as
  `js.refused.class-in-other-program` (were `js.refused.instance-of` and `js.refused.new-expression`). Only the name of
  the refusal changes.
* **A function declared in a function body that captures bindings around it** (`JsTree.closureFnDecls`): a function
  declaration that is a statement of a function body and uses a variable or parameter of a function around it (or
  another such declaration) is a closure over them, made when its declaration statement runs and bound to its name; a
  captured binding that is rebound is a cell, as for any closure. This is exact only when the hoisting of the declaration
  (ECMA-262 FunctionDeclarationInstantiation) cannot be observed: every reference to the name comes after the
  declaration, every binding it captures is declared before it, it does not refer to itself, and it is neither a
  generator nor async. Any other function declaration in a body is a function construct of its own, as before, and a
  capture there stays refused by name (`js.refused.module-mutation`, `js.refused.free-identifier`, ...). Fixture
  `closure-function` (its last case is the negative one).
* **`Promise.resolve(v)`** in a heap-threading function returns an existing modelled promise, fulfils
  `undefined`, `null`, a boolean, a number or a string, and reads `then` synchronously on an ordinary heap object.
  This static operation fulfils the object when the
  read yields `undefined`. A different `then` value gives `js.refused.promise-thenable`. Value-model objects
  and host handles outside its supported inputs give `js.refused.promise-resolve-value`.

## Promise jobs and async functions (WG-6976, WG-7056)

* **Construction.** `new Promise(executor)` calls the executor synchronously with two callable heap references
  for resolve and reject. They share one promise and one settlement lock. The first call locks the outcome,
  even if it adopts another pending promise. A throw before settlement rejects the promise with the thrown
  value. Later calls and throws leave its outcome intact. Self-resolution rejects with a `TypeError`.
* **Reaction order.** `then`, `catch` and `finally` return a fresh derived promise. A pending receiver stores its
  reactions in registration order. On settlement they enter a FIFO shared by all promises on the heap.
  Registration on an already settled receiver goes straight to that queue. The entry driver drains it after
  the synchronous turn, including when the entry returned an ordinary value or threw. Jobs added by a running
  handler go behind jobs already queued. A host-provided `prom:v` or `rej:v` uses the same heap reaction path.
* **Handler results.** `then` selects the handler for the settlement and passes its payload. An absent or
  non-callable handler propagates that settlement. A handler’s throw rejects the derived promise. A returned
  promise is adopted through queued jobs. `catch` supplies the rejection handler. `finally` calls its handler
  without arguments and preserves the original settlement after a fulfilled result. A throw or a rejected
  result from `finally` replaces the original settlement.
* **Async suspension.** A heap-threading async function runs synchronously to its first `await`, registers a
  continuation on the operand and returns its promise to the caller. Even an already fulfilled operand queues
  the continuation. It resumes with the current heap, receiving the fulfilment value or a thrown completion
  for a rejection. Successive awaits resume the same async invocation and preserve its result promise.
  Explicitly returning another promise from the body adopts it through promise resolution. The host driver can deliver a recorded event once the
  ready queue is empty and the entry result is still pending.
* **Aggregation.** `Promise.all` registers an indexed reaction for each supported input element. Each
  fulfilment fills its original index. The last fulfilment resolves the aggregate with values in input order.
  The first rejection job to run rejects the aggregate, even when an earlier input is still pending.
  An empty input fulfils with an empty array. `Promise.reject(reason)` keeps the reason as supplied.
* **Bounds.** Prototype reaction dispatch uses the checker’s native `Promise`/`Promise<...>` receiver type.
  `PromiseLike`, unions and unrelated methods still follow their own dispatch rules. A callable `then` on an
  arbitrary object is `js.refused.promise-thenable`. `Promise.race`, `Promise.any` and other unsupported statics
  give `js.refused.promise-interleave`. Construction requires one executor (`js.refused.promise-executor` for
  other arities). Async arrows, function expressions and captured local functions use the same activation
  and suspension rules as async declarations. Higher-order calls lift an async handler to a heap closure even
  when it has no `await`. Each invocation owns a separate promise and shares captured mutable bindings
  through cells. The `async-callbacks` fixture checks ordering, rejection, rebinding and reduction.
  Pure inline callbacks still reject effects, and generators follow their own rules. The value-only library helpers operate on already
  settled `prom`/`rej` values with pure handlers. Those values carry no heap identity. The exact entry drain
  gives `js.refused.promise-pending` if it reaches an unresolved promise that requires a host turn.
* **Interface methods.** A method call on a receiver the checker types as an interface the program declares, with
  a method signature of that name, is the property's function value applied through the invoker with the receiver
  as `this` (`ifaceMethod`), in an effect position like a class member's, and such a call threads the heap
  (`needsHeapIface`); any other unmodelled method keeps its `js.refused.method-<name>`. Fixture
  `fixtures/object-members` m08 (an interface-typed receiver a function answers, exact), m09 (the method reached
  through a getter: `js.refused.accessor-call` at run time) and m10 (a host handle typed as the interface:
  `js.refused.property-of-host-value` at run time).
* **The invokers type-check.** `js.heap.invoke` and `js.heap.invokeH` (`TypeScriptPlugin.JsClasses.invokeWith`)
  pack a callee's trailing rest parameter as the raw array of the remaining packed arguments
  (`js.lib.arrRestRaw`); before this change they passed the single packed element and the census reported both
  definitions `UNTYPED` (a mismatch of `array[js.Value]` against `js.Value` at the rest-parameter functions).
  The web census now prints no `UNTYPED` line.
* **Fixtures.** `fixtures/promise-resolve` cases t06–t24 (its t05 stays the thenable negative; t24 is the
  `then`-on-a-thenable negative): then values and chains, rejection handlers, adoption, a named handler and a
  parameter promise, `catch` and a handler's throw, `finally` on fulfilment and on throw, `Promise.all` order,
  plain elements and first-rejection, and the pure-value `Promise.all`. `fixtures/host-boundary` c020/c021 (renumbered at stack merge):
  a reaction on a host promise and on a program promise whose handler makes a host request, both
  `HOST-RELATIVE` with the same host log as Node. `fixtures/promise-constructor` covers first settlement,
  executor throws, deferred fulfilment and rejection through a recorded callback, exhausted event inputs,
  ordering between nested awaits and reactions, pending reaction chains and out-of-order `Promise.all` inputs.

## Array.find and host iteration (WG-6977)

* **`a.find(pred[, thisArg])`** (ECMA-262 23.1.3.9), two forms by the predicate, as `map` and `filter`:
  a predicate literal translated inline is a pure fold (`js.lib.arrFind1`, `arrFind2` or `arrFind3` by its one, two or
  three parameters, element, index and array): the elements are tested in order, the fold stops applying the predicate
  at the first truthy answer (the found element is held apart, so a later element is never tested), and no match —
  an empty array included — is `undefined`. The `thisArg` is unused there: an arrow takes no `this`, and a function
  expression that reads a `this` of its own is refused in this form (`js.refused.closure-this`). Only an effect-free
  (benign pure) `thisArg` is evaluated in order and unused in the pure form (fixture `array-find` case f10, an object
  literal); an effectful or throwing `thisArg` refuses the whole function with `js.refused.function-value` at the
  predicate — `thisArg` is threaded only by the heap form below. A predicate that makes host requests or captures a
  rebound variable is not inline and takes the heap form. The heap form (`js.heap.findF`/`findGo`, lifted to `findF.host` for a host-making predicate as
  every built-in that calls a function value is) reads the length once, reads each element at its step, and calls the
  predicate through the invoker with `thisArg` (or `undefined`) and (element, index, array), stopping at the first
  truthy answer and propagating a thrown one; a method value as the predicate (`a.find(obj.m, obj)`) is sequenced as
  a call argument. Bounds: the receiver is an array (a heap array or an array value; a host handle as the receiver
  keeps the runtime refusal), the predicate is a literal or a function value the heap invoker can call, and in the
  pure fold a heap-array receiver is read through `js.heap.toArr`, exact because a pure predicate cannot change it.
  Fixture `array-find`: first match, no match, the empty array, a captured threshold, the index and array parameters,
  a predicate whose own mutated capture records the order and the stop, and a class method predicate under a `thisArg`.
* **Host iteration** (`for (const x of h)` where `h` may be a host handle: a host access, or a value the checker types
  as a host-declared type; `mayHostColl` recognises a local only by that type text — the base name of the checker's
  type (`NodeListOf<…>`, a plain alias included) naming a boundary symbol — so an `any`- or generic-typed local
  holding a host handle at run time is not recognised: it takes the ordinary walk, runtime-refuses
  `js.refused.not-iterable`, and makes no `[iter]` request): the elements are one typed host operation,
  the request `[iter, h]` (`js.host.iterElemsV`, or `iterElemsH` with the heap, on the handle an instance holds when it
  holds one), answered with the recorded elements as an array value, which `js.lib.iterArr` reads — an array as it is,
  a set or a string as its elements — and then walked in answer order by the ordinary `for...of` walk, so a `break`
  reads no further element and a `return`/`throw` out of the body needs no close (the recorded iterator has none). On
  the Node side a handle's `Symbol.iterator` is a function that makes that same `[iter, h]` request and walks the
  answer's iterator; reading the property without calling it makes no request. Element conversion is the value model's:
  a handle element is read and called as a host value, a record element as a record, by the existing runtime dispatch.
  Bounds: the answer is the record at `GetIterator` time — a live, infinite or host-mutated iterator, and the
  iterator protocol run step by step as requests (`next`/`return` on an iterator handle), are not modelled; an answer
  that is not an array, a set or a string is the runtime refusal `js.refused.not-iterable`; only `for...of` takes this
  operation (spread, destructuring and `yield*` over a host collection keep their existing paths and refusals), and
  inside a pure callback the iteration stays `js.refused.host-iteration`. Fixture `host-iteration`: a direct
  `querySelectorAll` walk, the same through a local, a `break` that stops the reads, the empty collection, record
  elements, and a host global collection.
## Decorators, heritage and class fields (WG-6980)

* **Decorator application** (`translateClassDec` in `JsTranslate`, construct `<class>#dec`): a decorated class gets one
  extra construct, a piece of module evaluation at the class's place (with the static initialisers), whose node is the
  class's first decorator. It follows the standard evaluation (ECMA-262 class definition, as tsc 5.0.2 emits it with
  `__esDecorate`): the class's decorator expressions are evaluated in source order, then each member's in member source
  order; the applications then run in the emit's grouping — static methods/accessors, instance methods/accessors,
  static fields, instance fields, each group in source order and bottom-up per element — and the class's last,
  bottom-up. Every application calls the decorator through `js.heap.invokeH` with `(value, context)`, so the piece is
  host-relative: a decorator that registers the class with the host (a `customElements.define` in its body, the class
  passed as a value) runs as the host requests it makes, with Node agreement on the log. The context has
  `kind`, `name` and a fresh `addInitializer` function. A member also has `static`, `private` and a fresh
  `access` record with operations shared across decorators of that member. The operations include `has`,
  `get` for readable members and `set` for writable members. Invoking these functions produces
  `js.refused.decorator-context-operation`. A bare function declaration as a decorator (`@wrap`) is a value position (`funRefDecl`), as is a call
  returning one. Results: `undefined` keeps the current value (a previous decorator's replacement, threaded through
  the stack); a function replaces a method on the prototype (`Object.defineProperty` of its data descriptor) or one
  side of an accessor (`js.classes.accessorFn`, which reads the current descriptor and keeps the other side, and the
  replacement is then invoked by `[[Get]]` and `[[Set]]` like any accessor). The invoker always receives a packed
  argument list. A getter receives no arguments and a setter receives one, including when the value is an array.
  For the class itself only its own constructor object may come back, a
  different replacement class is `js.refused.decorator-result` at run time (the binding of the name cannot be remade),
  and so is a field decorator returning a function (it would evaluate the field's initialiser). A result that is neither
  `undefined` nor a function throws the standard TypeError `Function expected`. Decorators on a static method or
  accessor refuse the piece at translation time (`js.refused.decorator-static` for module-level classes); an auto-accessor (`accessor`) member is `js.refused.accessor-declaration` and makes the class
  unusable. A decorator given as a plain function declaration that needs a host call-back answer (the host constructs
  the class it is handed) is refused at run time by the host boundary's existing name
  (`js.refused.host-callback-without-function`); a decorator returned from a factory is a closure, threads the heap, and
  carries call-backs. A class whose decorator piece is refused is still usable as a class (its constructor and members
  translate as before); the piece's refusal stands on the `#dec` construct and, in module evaluation, refuses the
  module's evaluation like any refused piece. A **function-local** declaration allocates a fresh constructor and prototype on
  each evaluation. The methods share the defining lexical environment. The class's own decorator and static
  pieces run at the declaration, with abrupt completions passed to its caller. The compiler options in `OPTIONS`
  distinguish standard and legacy decorators, native and downlevel fields, and property definition versus assignment.
  Legacy decoration runs after static initialization. Instance members precede static members, then the class.
  Each group evaluates decorator expressions, parameter wrappers and metadata in compiler order and applies
  them in reverse. Parameter decorators receive the target, key and runtime parameter index. A constructor
  has an undefined key. The wrapper discards the result. Member decorators share a mutable descriptor
  snapshot until the final property definition. A field starts with an undefined descriptor.

  A `TYPEFLAGS` header lists the compiler's one-bit masks in the original TSX1 semantic order.
  Native interpretation maps each bit independently, including combined enum and literal types.
  The stored `TYPE` rows retain the compiler's original masks. Unknown bits force conservative
  handling. Historical TypeScript 6 exports use their recorded compiler version to choose the layout.

  For ES2015, ES2020, ES2022 and ESNext modules with static requests, the checked export
  includes `REQUESTS <count>` followed by one `REQUEST <node> kept` or `REQUEST <node> erased`
  per top-level import or re-export with a module specifier, in source order before the `IMPORT`
  section. The TypeScript erasure transform supplies each decision by original declaration
  identity. An import used only in a type may disappear. An emitted empty list still requests
  the module and runs its effects. Declaration files do not emit requests. Dynamic imports
  remain expressions evaluated at the call site. The checker’s `IMPORT` records retain every
  source reference and resolution. The native module graph follows the retained edges.
  Earlier exports and other module targets use the source’s explicit type modifiers.

  The checked export carries `METADATA <node> <key> <values>` in compiler order. Values are comma-separated
  runtime constructors, `class:<node>`, `undefined` or `?` for an unrepresented reference. A dash encodes an
  empty parameter array. The exporter reads TypeScript's own metadata transform. `DECGUARD <class> <reason>`
  records helper environments outside the model. Legacy helpers probe the host for `Reflect.metadata` and
  `Reflect.decorate`. An installed metadata method is read again and invoked with its real receiver.
  A delegated decoration, a changed constructor or a descriptor operation the heap cannot reproduce refuses.
  A case tagged `reflect` records and checks these observations against the emitted helpers under Node.

  When the compiler imports legacy helpers from an ES module, `INTRINSIC <file> tslib.legacy.v1`
  records a condition on that importer's runtime. Before executing any entry code, Noema requests
  `[intrinsic, importer, contract]` for each such dependency in the entry's module closure. This
  includes imports used only by functions that might never run. The host can answer with the exact
  contract string only if it establishes a side-effect-free provider with stable standard
  `__decorate`, `__param` and `__metadata` implementations for the whole activation. A package name,
  declaration file or version alone cannot establish that. Without a witness the run needs a host
  or refuses with `js.refused.intrinsic-provider`. An unrelated entry has no such precondition.
  Run `TSLIB=<typescript-lib> bash scripts/check-typescript-native-calls.sh <new-output-directory>`
  to compare both emit modes with fresh Node observations and check named refusals.
  A separate restriction applies to a decorated class *expression* in an initialiser position (`const C = class { @d m() {} }`): its piece
  is excluded from module evaluation and refuses by name at its construct, readers of the binding refuse by
  name, and the decorator's side effects do not run (a sibling function that only reads a shared log therefore
  misses them; the class itself is never silently half-applied).
* **Heritage**: an `extends` identifier through parentheses (`class C extends (Base)`) resolves as the plain identifier
  (`JsClasses.extendsIdent`). A host base is the modelled heritage of WG-6643 (`hostBase`, `super()` as `[new,H,...]`,
  the instance link): explicit and implicit constructors chain through it and the class's fields run after it. Any other
  heritage shape (a member access, a call) stays `js.refused.class-extends` through `extendsOther`.
* **Fields**: a decorated field declaration's `Decorator` children are not part of its shape (the field analyses in
  `fieldInitK` and `translateStaticField` skip them), so a decorated field initialises like any other, after `super()`
  in declaration order (the existing order, now exercised with decorators present). A constructor construct that was
  refused no longer leaves the class's constructor definition calling a missing `#init`: `initChainK` and `newEff`
  refuse `js.refused.callee-refused` there instead of dangling.
* **Ambient declarations are accounted by the verified check (WG-6978, kept at stack merge over this family's
  earlier blanket-erased rule)**: a node of a *verified* declaration file or `declare` subtree (no runtime
  statement kinds, no initializers — `JsAmbient.declarationsOnly`) is a host-boundary declaration entry; runtime
  syntax in an unverified ambient file keeps its named leftover refusal (`ambient-dts-bad`). The vendored ambient
  classes of a project therefore contribute no `js.refused.class-declaration` / `heritage-clause` /
  `method-declaration` / `property-declaration` / `constructor` names either way — verified, not blanket-erased.
* Fixture `class-decorators` (17 cases): decorator evaluation and application order across a class and its members
  (`trace`), a method called through its decoration (`greetIt`), method replacement (`repTest`), accessor replacement
  with the setter kept (`accTest`), stacked inner-replace/outer-keep for a method (`stackedTest`) and a getter
  (`stackedGetterTest`), depth-3 stacking (inner replacement kept through two `undefined` results, for a method
  (`stack3Test`) and a getter (`stack3GetterTest`)), a setter-only replacement (`setterTest`), both accessors replaced (`bothAccTest`), the
  static/instance application grouping (`orderTrace`), a sibling function beside a function-local decorated
  class (`localSibling`), field
  initialisation order through an explicit `super()` (`makeDerived`) and an implicit constructor (`makeImplicit`), host
  heritage with a field and a host member write (`makeEl`, and its throw), and registration by a class decorator
  (`regInfo`: the define requests and the host constructing the class and calling its callback, logged identically on
  both sides).
