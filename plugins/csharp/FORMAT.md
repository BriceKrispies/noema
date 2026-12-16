# NSEM: the C# semantic export (WG-6542)

The exporter (`plugins/csharp/exporter/NoemaCsExport`, Roslyn 4.11.0) writes one text file per run: `nsem 1`, then one
record per line, tab-separated fields. `plugins/csharp/CsharpExport/Model.lean` decodes it (every field checked against
its class) and encodes it back; a file is exact when its records encode to its bytes (`noema-csharp check`). The record
shapes are the `schema` list in `Model.lean`.

## Census

Two optional records carry information used by [semantic packages](../packages/README.md).
Like `startup`, they do not add operations to the project census.

* `binding` records the owner's documentation ID, operation ordinal, target ID,
  assembly name, assembly identity, PE filename, SHA-256 of the exact Roslyn
  reference bytes and the original declaration ID before generic substitution or
  receiver reduction. The ordinal is decimal. Other fields are lowercase hex,
  with UTF-8 for strings. Each binding must name exactly one invocation in its
  own project and have the same target. A missing binding confers no library evidence.
* `attribute` gives the property documentation ID, attribute class and first
  positional string value in UTF-8 hex, followed by four decimal literal coordinates
  in the property's file. Four zeroes mean there is no supported literal inverse.
  The writer also checks the original bytes and the complete project source hashes.

The exporter counts per project (keys `type.*`, `member.*`, `op.*`, `class.*`, `effect.*`, `refusal.*`) and writes the
counts after the records of that project. `censusProblems` therefore recounts each project's own segment (a `project`
record starts a segment) and compares it with that segment's census records.

## Build settings and the two tool runs

The export runs as two tool runs of one staged .NET SDK tree (`scripts/export-quarry.sh`, `scripts/run-export.py`):

1. `msbuild -restore -t:Build` of the exporter, with `-m:1` and `-p:UseAppHost=false`. `-m:1` is required: MSBuild's
   out-of-process worker nodes cannot start inside the AppContainer (`Cannot acquire required number of nodes`), so one
   worker is used (the cap is two). `UseAppHost=false` because the apphost pack is not staged. The build's post-build
   step copies the files the export loads into the output holes (`NoemaPublish` in the csproj).
2. The staged `dotnet.exe` itself, with the built `NoemaCsExport.dll` as its first argument, on the corpus. The host is
   the sandboxed process, not a child of MSBuild. The inputs are the build's output blobs and the corpus sources.

The shared ASP.NET Core runtime is staged because the program's runtime configuration requires it (the Quarry service
is a web project). `execWork` is true: the tool loads what it builds.

The build embeds each project's evaluated preprocessor symbols and the SDK's generated interop source.
The exporter parses the active branches with those symbols, binds partial implementations and checks
compiler and generator errors before it emits records. SDK implementations supply binding information.
The authored native declaration remains the boundary for effects. A generated schema tree uses its
`generated/<hint>` path consistently in declaration and operation spans.

## Checked project edits (WG-7077)

Run from the repository root on Windows with the staged toolchain from `plugins/csharp/scripts/export-quarry.sh`,
the release `nsyn-export` binary and the `noemacli`, `noemasandboxdemo`, `noemasyntax`, `noemaquery`
and `noemacsharp` Lake targets built. Use a fresh output directory for each command.

```sh
python -I scripts/check-csharp-witnesses.py --baseline out/cs-base
python -I scripts/check-csharp-witnesses.py --baseline out/cs-base --edit ClrType --out out/cs-type
python -I scripts/check-csharp-witnesses.py --baseline out/cs-base --edit Shape --out out/cs-shape
python -I scripts/check-csharp-witnesses.py --baseline out/cs-base --edit TryFeeInputs --out out/cs-fees
python -I scripts/check-csharp-witnesses.py --baseline out/cs-base --edit SchemaGenerator.Emit --out out/cs-hint
```

The baseline enumerates tracked C# sources, stores their syntax, rejects any raw fallback,
and builds the printed files in the sandbox. It commits constructs and facts and checks every
member suite in the agreement inventory against a fresh .NET execution. The separate library
model and regex suites have no Quarry member id. The inventory lists refusals and observations
by documentation id. An observed body passed its supplied cases only.

`noema-csharp observe-exact FILE DOC CASES ADAPTER` executes one exact documentation id.
Use `-` for a generic target, or a named input adapter for a legacy suite. The optional
`--check ANSWERS` compares ordered ids, results, exceptions and supported effects.
`--string-in OWNER INDEX OLDHEX NEWHEX` edits a literal in the operation tree before translation.
`--string INDEX OLDHEX NEWHEX` uses DOC as OWNER. Console writes add the UTF-8 hex of
`stdout ` followed by the text and actual line ending to the ordered trace.

Each edit reopens the committed syntax and verifies its file hashes against the export.
The checker predicts the new behavior, lowers the identified token, and stores a fresh tree.
It compares all semantic records, all recorded member observations and the independently
specified source and answer changes. Each build has its own root for CallerFilePath.
The checker replays callers with that root and keeps their actual traces intact.
The reverse edit must restore the sources, semantic records apart from the build root,
query facts and target results. Only a completed pair writes `verified.json`.

### Incremental source generators (WG-7078)

The generic agreement protocol passes a fresh initialization context as `G:PATH=TEXT|...`.
Paths and texts use UTF-8 hex. A dash for a text means unavailable, an empty text means present
with zero bytes, and an empty payload supplies no files. The driver preserves input order.
For direct production callbacks, `g:` supplies a live production context and `V:HEX,HEX,...` an
immutable string array. A single dash denotes a zero-length array.

The checker runs each generator in a fresh Roslyn driver. It compares the ordered source events
including the full hint and contents, checks the generated compilation, and compares the real
schema's emissions to the project export. A generator exception needs matching driver diagnostics
and target provenance. The input protocol has no filesystem lookup, cancellation or cache reuse.

For a hint rename the pre-edit operation tree predicts the new path from the real schema input.
The inverse requires a unique generated file with unchanged bytes and an unused destination.
Every location referring to the old hint must move to that predicted path. All other records
remain subject to the ordinary operation and span checks.

## Records beyond the declarations

* `const` (WG-6542, schema in `Model.lean`): a constant field, or a `static readonly` field with a constant initialiser.
  Fields: the field's documentation id (hex), its kind (`const` or `static-readonly`), its type (hex), its value as
  invariant text (hex; the type says how to read it), the relative file (hex), and the span. The value is the compiler's
  constant value, so `Quarry.Generated.SchemaColumns` table names are exported with their values. A `static readonly`
  array of constants has the kind `static-readonly-array`: its value is the elements' invariant texts joined by U+0001
  (the translation reads `QueryParsing.FeeFields` from it).
* `member property` rows: a positional record's properties are exported as member rows, so a constructor argument and
  a property read agree on the name.
* `text` (WG-6542): a string argument of a SQL sink (Dapper's `Query`/`Execute` families, `SqliteCommand`), as its
  owner, file, span, sink (hex), the kind (`constant`, `interpolated` or `dynamic`), the count of unresolved holes, the
  hole list (hex) and the folded text (hex). An interpolated string's constant holes are folded into the text; a hole
  that is not a constant is `{?}` and is counted as unresolved. `noema-csharp sql` links each statement to the schema.
* `body` (the operation tree of a member): `owner, index, parent, kind, type, class, file, span, extra`. The extra is
  per kind: an invocation or a property read the member's documentation id; a literal its value (a string its text, a
  char its UTF-16 code unit, other constants their invariant text); a local, parameter or field reference its name (a
  field its documentation id); a declarator its variable name; an argument `ArgumentKind RefKind`; a loop its kind
  (`For`, `ForEach`, `While`); a branch `Break` or `Continue`; a binary or unary operator its operator kind; an
  increment or decrement `prefix|postfix increment|decrement`; a case clause its kind (`SingleValue`, `Default`, ...).
  The children of an operation are its records in order; a loop's children are: `For`: before, condition, body,
  step; `ForEach`: collection, control variable, body; `While`: condition, body.
  A kind the translation does not cover is a `refusal` record, counted in the census.

## Layer 3 agreement and coverage (WG-6542)

`noema-csharp agree EXPORT CASES OUTPUTS [--mutate]` checks the translated kernel against the pinned runtime.

* The cases file is named for its function: `ClrType.cases.tsv`, `ToPascal.cases.tsv`, `ReadBalanced.cases.tsv`
  (recorded by `plugins/csharp/agreement/make_cases.py`, LF line endings). Its name picks the member the kernel runs
  (`Layer3.fnDoc`) and how its parameters are bound (`Layer3.bindInputs`).
* `models.cases.tsv` checks the library models (`Kernel.model`): each line names a model (a documentation id, or
  `OP:` for an operator) and its arguments; the runtime's result is in the same token format.
* Tokens: `s:HEX` (a UTF-8 string), `i:N` (int), `u:N` (uint), `c:N` (a UTF-16 code unit), `b:0|1`, `a:N,N,...`
  (char[]), `A:HEX,HEX,...` (string[]), `L:...` (a list) and `q:HEX` (the query string of a request, the stated host
  input of `TryFeeInputs`: keys are matched case-insensitively and a key's values join with `,`, as ASP.NET does).
  A result is `s:HEX`, `i:N`, `c:N`, `b:0|1`, `as:HEX,HEX,...` (string[]), `L:`, `r:` (a record, `Name=token|...`),
  `M:` (several results: the value of a member with out arguments, then each out value in order), `n:` (no value) or
  `x:TypeName` (the call threw, with the exception's runtime type name).
* More tokens: `l:N` (long), `Z:HEX,HEX` (a `List<string>`; `Z:-` is empty), `T:` (a `List<SqlTable>`: tables
  `hexname:col,col` separated by `;`, a column as in `L:`), `d:` (a `default` `ImmutableArray<string>`), `n:` (null),
  `S:` (the database store a rule is given: the oracle gives the member a proxy of the interface that answers from the
  case's `h:` answers in order and records each call), `R:` (a host answer: rows `Name=token|Name=token` separated
  by `;`, the rows a query returns or the `ToolFact` list of the store).
* `h:TOKEN` is the host's answer to the n-th effect, in order. `h:F.NAME=TOKEN` states a fact of the host that is not an
  effect and is not consumed: `newline` (what `Environment.NewLine` is; `AppendLine` appends it), `nativeAvailable`
  (whether the native fee library is loaded) and `env:NAME` (an environment variable; one not stated is not set).
* A result may end with ` @HEX~HEX...`: the trace of the member's effects, each entry the hex of `sql TEXT` (the SQL
  the engine's own `sqlite3_trace` reports, expanded) or of `store Name(arg,...)` (a call of the store, the arguments
  in the token format), compared with the effects the translation produces. A member that opens
  its own database connection runs against a scratch database that the oracle creates from `corpus/db/schema.sql`
  in the writable folder of the output file.
* A call of a member of the export is a call of a translated member: the callee (and its callees) must translate, else
  the caller is refused naming the callee. A lambda given to `Select`, `Where` or `OrderBy` (one parameter, one `return`)
  is inlined into the call (`OrderBy` takes integer keys and is stable); a delegate used as a value is refused. An
  iterator (`yield`) with a body without effects runs to completion and answers the list of its items, which is its
  meaning for a consumer that enumerates it fully; an iterator with effects is refused. Integer division on `int` and `long`
  truncates toward zero; `double` division is the IEEE operation, a double is the token `f:` and sixteen hex digits of
  its bits, and a double literal is read exactly (nearest value, ties to even). `double.ToString()` is the shortest
  round-trip digits in the runtime's layout (fixed up to 17 integer digits, `E+nn` beyond, `E-nn` below 0.001), and the
  culture's decimal separator and negative sign are stated host facts (`h:F.culture.decimal`, `h:F.culture.negative`).
  `String.Trim` and `TrimStart` remove the Unicode white space the runtime removes (U+0009 to U+000D, U+0020, U+0085,
  U+00A0, U+1680, U+2000 to U+200A, U+2028, U+2029, U+202F, U+205F, U+3000).
* The build's source path is a stated input. The corpus is built as it is, with no path map: the exporter's project
  writes `buildroot.txt` (the folder of the corpus projects as the build saw it), the export carries it as the `build`
  record, and an argument the compiler fills from the call site's file (`[CallerFilePath]`, marked `callerfile` in the
  argument's extra) is that folder and the file's path below it.
* The program's start-up state is the `startup` records: top-level statements of the service of the form
  `Type.Property = constant;` (type, constant, file and line). `Quarry.Service/Program.cs` line 13 sets
  `Dapper.DefaultTypeMap.MatchNamesWithUnderscores = true`; the oracle applies the records of the export (read from
  `export.nsem` beside the program) before it runs a member, and a kernel run states them as the facts `startup:...`.
* Out and ref arguments are extra results; a store into an array element is a statement of the kernel; `async` and
  `await` run as the sequential case (the awaited task completes before the next statement, as in the JS translation);
  `using` and `await using` dispose at the end of the scope, also when the body throws.
* The oracle is the built exporter program in its `--agree` mode (`Agree` in `Program.cs`): it runs the member by
  reflection (private members included) or the model by name, in the sandboxed runtime. `run-export.py` runs one agree
  tool run per cases file and copies the outputs to `out/csharp/<Name>.outputs.tsv`.
* The result is the agreeing and the disagreeing cases. `--mutate` runs the mutant (every literal changed); the check
  passes only if the mutant disagrees.

`noema-csharp coverage EXPORT` translates every member body in the export and prints the counts (translated, refused),
the refusals grouped by name (most frequent first), and the refused members. A refusal is named by the first construct
the translation does not cover; a call of a library member the kernel has no model of is refused as
`no model for <documentation id>`. With `--sql STATEMENTS VERDICTS` (`plugins/sql/expected/resolve-statements.txt`
and `resolve.txt`) the SQL effects of the translated members are listed with the tables and columns the sqlite
resolution gives; a statement that resolution does not contain says `columns not resolved`.

## Delegates, closures, LINQ to Objects and strings (WG-6691)

The layer-3 kernel gained a heap: `ref n` values point at cells (a captured local, shared by every lambda that names it),
`List` and `Dictionary` objects (with a version that every mutation bumps, so an enumerator throws
`InvalidOperationException` when its collection changes) and nothing else. A lambda is lifted to a function named
`OWNER/lambdaN` and made into a `clo` value with its captured cells; a method group is a closure with no captures.

* Capture: a captured local or parameter is boxed once at its declaration. A `foreach` variable that a lambda captures is
  declared again for each item (C# 5); a `for` variable is declared once, so its closures share it.
* LINQ: `Select`, `Where`, `SelectMany`, `OrderBy`/`ThenBy` (and the descending forms), `GroupBy`, `Dictionary` keys and
  values are deferred sequences, enumerated push-style so that delegate calls interleave with the consumer's body as in the
  runtime's pull order. Sorting is stable; its key delegates run once per item per level before the first item comes out,
  and not at all for fewer than two items. `ToList`, `ToArray`, `ToDictionary` (a duplicate key throws
  `ArgumentException`), `First` (empty: `InvalidOperationException`), `FirstOrDefault`, `Any`, `All`, `Count`, `Contains`,
  checked `Sum` (`OverflowException`), `Min` and `Max` (empty: `InvalidOperationException`) are the models. `Any()` and
  `Count()` over a `Select` or `OrderBy` of a collection do not call the delegates (the runtime's shortcut).
* Query syntax is lowered by the compiler (`TranslatedQuery`), which the translation trusts; a query that makes an anonymous
  type (`let`, a second `from` with a dependent range) is refused by name.
* Culture: a string comparison without a stated ordinal one (`StartsWith(string)`, `IndexOf(string)`, `ToUpper()`, and the
  ordering of string sort keys) reads the host fact `culture.compare`. The only value the models accept is
  `invariant-globalization`, the runtime mode the exporter runs in, under which comparisons are ordinal on UTF-16 units and
  case mapping is ASCII only. Without the fact the kernel is stuck.
* Arithmetic of `int`, `long` and `uint` wraps (the compiler's unchecked default); division by zero throws
  `DivideByZeroException`.
* Tokens added to the oracle: `I:1,2,3` (`List<int>`), `J:1,2,3` (`int[]`); `-` is empty.
* The adversarial fixture is `plugins/csharp/fixture/Semantics`, exported with `--fixture`; its cases are
  `plugins/csharp/agreement/fixture/*.cases.tsv`, made by `make_fixture_cases.py`. `Refusals.cs` holds the members that must
  stay refused, by name (`Last`, `Join`, a `double` sort key, an async lambda, a lambda that captures `this`, an indexed
  `Select`, `Skip`).

## Round 2 additions (WG-6696)

* `const` records of kind `static-readonly-regex` (a `static readonly Regex X = new Regex("..." [, options])` built from
  constants: the value is the options, U+0001, the pattern) and `partial-no-impl` (a partial method with no
  implementation; ECMA-334 removes its calls, arguments still evaluated).
* The `pinvoke` effect detail of a `DllImport`/`LibraryImport` declaration is `attribute|library|entry point`; calls of
  `NativeLibrary` and `Marshal` are `pinvoke` effects with the member's documentation id as detail. Reflection effects
  also cover `AssemblyLoadContext` and `AppDomain`.
* New operations decoded: try, catch clauses (`types;of;chain|variable|filter`), is-patterns, type, relational, binary
  and negated patterns, `typeof`, conditional access.
* `noema-csharp effects FILE` lists each reflection and P/Invoke effect with its location, its feeding link (the
  values that choose the target, followed through locals to literals, parameters, fields and other calls; an external
  method's feeding link is its call sites) and the assumption the call relies on.
* `agreement/regex.cases.tsv` (written by `make_regex_cases.py`): `id op options pattern input [replacement]` with op one of
  `ismatch`, `match`, `matches`, `count`, `replace`, `split`; the runtime's answers are recorded by the agreement run,
  and `noema-csharp agree EXPORT regex.cases.tsv OUTPUTS [--mutate]` compares the .NET dialect of the shared regex
  engine (`CsharpExport.Regex`) with them. A pattern the dialect refuses is reported `REFUSED id name`, never as
  agreeing; the mutant exchanges greedy and lazy quantifiers and must disagree.
