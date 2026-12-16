# NSEM: the C# semantic export (WG-6542)

The exporter (`plugins/csharp/exporter/NoemaCsExport`, compiled against the selected SDK's own Roslyn) writes one text file per run: `nsem 4`, then one
record per line, tab-separated fields. `plugins/csharp/CsharpExport/Model.lean` decodes it (every field checked against
its class) and encodes it back; a file is exact when its records encode to its bytes (`noema-csharp check`). The record
shapes are the `schema` list in `Model.lean`.

## Projects and assemblies

A `project` record (name, number of files, assembly name) starts the records of one compilation. Documentation ids
are unique only within an assembly, so every repository id is qualified by the assembly of the segment that holds it
(NM-38, "Ids" below): `noema-csharp l2` keys a construct `<assembly>:<doc id>`, and `facts` names it
`csharp-roslyn:<assembly>:<doc id>`. The `type`, `member`, `body`, `const` and `text` records keep the bare
documentation id, which the layer-3 translation and the agreement oracle look members up by.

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

## Build settings and the tool runs

The export runs as tool runs of one staged .NET SDK tree (`scripts/export-quarry.sh`, `scripts/run-export.py`):

1. `msbuild -restore -t:Build` of the exporter, with `-m:1` and `-p:UseAppHost=false`. `-m:1` is required: MSBuild's
   out-of-process worker nodes cannot start inside the AppContainer (`Cannot acquire required number of nodes`), so one
   worker is used (the cap is two). `UseAppHost=false` because the apphost pack is not staged. The projects the agreement
   oracle runs are built with it (`NoemaOracleProjects`), and the build's post-build step copies the files the export and
   the oracle load into the output holes (`NoemaPublishFiles`, `NoemaPublishOut`).
2. `tool.dotnet-csharp-export`: the staged `dotnet.exe` itself, with the built `NoemaCsExport.dll` and the entry to load
   (`corpus/dotnet/Quarry.sln`, `corpus/dotnet-depot/Quarry.Depot.slnx`, or the fixture's project). The host is the
   sandboxed process. It runs the SDK's MSBuild in its own process (one node, as `-m:1`): restore from the staged feed,
   build, and a design-time build of each project (below). The compiler processes the build starts are children of it.
   The Quarry and Depot exports each run twice and must be the same bytes.

The shared ASP.NET Core runtime is staged because the program's runtime configuration requires it (the oracle uses its
query types). `execWork` is true: the tool loads what it builds.

## Loading (NM-20)

The exporter loads any `.sln`, `.slnx` or project file (`Loader.cs`), with no list of projects of its own:

* Microsoft.Build.Locator registers the SDK the entry's folder selects (global.json included); MSBuild runs in-process.
* The entry is restored (as `msbuild -restore`) and built. The SDK's NuGet does not restore packages.config, so the
  exporter unpacks each package a project's packages.config lists from the local sources (RestoreSources, the global
  packages folder, local nuget.config sources) into the solution's `packages/` folder before the build. A solution
  whose own restore or build fails (a listed project is missing) is restored and built project by project.
* Each C# project of the solution, and each project they reference that it does not list, is built at design time:
  `Compile` with `SkipCompilerExecution`, `ProvideCommandLineArgs`, `BuildProjectReferences=false` and a `NonExistentFile`
  input so that `CoreCompile` runs. Its `CscCommandLineArgs` are parsed by Roslyn's own command-line parser: sources,
  defines, language version, nullable, unsafe, output kind, references, analyzers, additional files and analyzer configs
  all come from it. A multi-targeted project is one compilation per target framework, named `Name(tfm)`.
* A project whose design-time build gives no command line is loaded from its evaluation (`evaluation` mode): its Compile
  items and compiler properties, HintPath references, referenced projects' outputs and its packages' compile assemblies
  from `obj/project.assets.json`.
* Every analyzer the command line names is loaded and its source generators run on the compilation (no generator is
  named in the exporter). The exporter is built against the compiler assemblies of the SDK that builds it
  (`sdk/<version>/Roslyn/bincore`, NM-36), so the generators the SDK and its targeting packs ship (interop, regex,
  ASP.NET Core, Razor) are never newer than it and run; their sources are exported as `gen` files. An analyzer built
  against a newer compiler still is refused by Roslyn and recorded (`newer-compiler`, with the version).
* Projects are ordered by dependency depth, then by name. Paths are relative to the root (the solution's folder, or the
  folder above a project's own), or anchored at `{nuget}/` or `{dotnet}/`.
* Load health is data: `load`, `unloaded`, `loaded`, `analyzer`, `loadproblem` and `loaddiag` records (shapes in
  `Model.lean`), counted in the census (`unloaded.*`, `load.*`, `analyzer.*`, `diag.*`). `noema-csharp check` lists every
  one that is not a success.
* The parity fixtures use the Release compiler command line. The checked execution and semantic package
  path uses the Debug command line to match the agreement assemblies, including conditional method bodies.
  The runner checks the configuration recorded in the load record.

The exporter reads each project's evaluated preprocessor symbols and runs the SDK's source generators.
It parses the active branches with those symbols and binds partial implementations. Compiler and generator
problems appear in the load records. SDK implementations supply binding information.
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
  that is not a constant is `{?}` and is counted as unresolved. The rules link each statement to its tables (`rules/common/sql.dl`, NM-30).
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

## Resolver rows (NM-21, NSEM 3; assembly-qualified ids NSEM 4)

Version 3 adds the `row` record: the resolver relations of `docs/design/csharp-parity.md` ("The resolver relations"),
with the names and columns of `Noema/Query/Relations.lean`. A record is `row`, the relation, the file (hex), the byte
range the row is keyed by (two nats, `LO HI`, `HI` excluded), then one hex field per column. A node column is the byte
range `bLO-HI` of a node in the same file. Byte offsets count the file's UTF-8 bytes, a byte-order mark included. Rows
follow the `text` records of their project, keyed by the tree that holds them; a project's identical rows are written
once and counted in its census as `row.<relation>`. `noema-csharp check` checks each row's column kinds
(`CsharpExport.Rows`), and `noema-csharp facts` writes the rows of the repository's own files (`file` records of kind
`src`) as `row` lines of the fact file, for `noema-query commit-facts`; rows of SDK-generated and source-generated files
are counted in a comment line, since those files are not in layer 1 (`--no-rows` leaves the rows out).

`manifest` rows (NM-26) are the restore inventory: one per library of a project's `obj/project.assets.json`
(`File` the project file, `Key` `restore.<type>:<name>` with type `package` or `project`, `Value` the version), keyed
by the project file at `0 0`, after the project's `loaded` record and once per project file. `noema-csharp facts`
writes them for the loaded project files and prefixes `File` like the row's path.

Ids:

* a repository symbol is `csharp-roslyn:<assembly>:<documentation id>`, the name of its layer-2 construct (the
  dialect, then the construct key): `csharp-roslyn:Quarry.Service:M:Program.{Main}$(System.String[])`. The documentation
  id is the original definition's (a constructed member's definition; an extension method's static form) and says
  the kind (`T:`, `M:`, `P:`, `F:`, `E:`, `N:`). A symbol is in the repository when its assembly is one the entry
  loads; every other symbol is `lib:<assembly>:<documentation id>`, the same shape. A namespace spans assemblies: it
  is written as the compilation's own (`csharp-roslyn:<this assembly>:N:...`), since only declared namespaces have ids;
* a local function is `<id of its member>#<name>@<byte offset of its name>`;
* a local or parameter is `local:<owner id>#<name>@<byte offset of its name>` (`@-` when it has no place in the
  sources); the owner is the member whose body declares it (an anonymous function's enclosing member, an accessor's
  property or event, a local function itself);
* a type use is `tref:` and Roslyn's fully qualified display (`global::`, keywords for the special types, `T?` for a
  nullable value type, arguments separated by `, `); a tuple is its `ValueTuple` type; a type parameter is `!<n>` of a
  type or `!!<n>` of a method; an unbound generic type (`typeof(X<,>)`) is its definition, `X<!0, !1>`; a type the
  compilation cannot resolve is `?<name>` and has no `type_ref`. Each file writes `type_ref` and `type_ref_arg` for every
  type use it holds (arguments included), keyed at the first use;
* assembly and module attributes take the symbol `asm:<assembly>`.

What each relation holds, where the design leaves it open:

* `decl` Kind: `namespace type method ctor property field event indexer operator local_function parameter`. A namespace
  declaration `namespace A.B` declares `A` and `A.B`. A parameter is declared by its syntax, with its `local:` id and
  its member as container. A primary constructor is declared by the parameter list, a
  record's positional property by its parameter. Name is the metadata name (`.ctor`, `op_Addition`, `this[]`).
  `type_kind`, `modifier`, `inherits`, `implements`, `implements_direct`, `type_param`, `type_param_constraint` and
  `implements_member` are written once per type, at its first declaration (by file, then position).
* `modifier` is the symbol's: accessibility (`protected internal` is two rows, `private protected` too), `static`,
  `abstract` (interface members and interfaces are abstract), `virtual`, `override`, `sealed` (structs and enums are),
  `extern`, `async`, `readonly` (fields, readonly structs and members), `const`; `partial` and `new` from the
  declaration's own keywords.
* `implements_member(Member, IfaceMember)`: for every interface of every class, struct and record, the member
  `FindImplementationForInterfaceMember` gives (it may be a base's, a library's), for every abstract or virtual
  method, property and event of the interface.
* `call` Kind: `invoke`; `create`; `get` and `set` (properties, indexers and fields: a compound assignment and an
  increment are both); `add`, `remove` (`+=`/`-=` of an event, at the assignment); `base` (`base.M()` and
  `: base(...)`); `delegate` (a delegate's `Invoke`). The caller is the member of the body (anonymous functions are
  their enclosing member's). A call the compiler did not bind (`dynamic`, an anonymous type's member) has no row.
* `resolves(Node, Sym)` holds every `call` site and its target, and (NM-25) every method group: a method named
  without a call (`Register(Handle)`, `new Func<int>(Count)`, `AppDomain.Resolve += OnResolve`) at the reference,
  and (NM-35) every read or write of a local or parameter, naming its `local:` id.
* `decl` of the synthesized entry point of top-level statements is written at the first global statement (NM-25),
  with its `modifier`, `member_type` and `params` rows, so it is a declared method like `Main`.
* `receiver` is the static type of the instance (an implicit `this` too); for an extension method written as a member
  call, of the receiver expression.
* `arg(Site, I, Param, Node)`: I is the parameter's position, Param its name; an omitted optional argument has no row;
  each element of an expanded `params` argument is a row of the same I.
* `value_type` and `const_value` are given for every argument, initialiser, assigned and returned value (implicit
  conversions removed: the type is the expression's own), and for the branches of a conditional, `??` and switch
  expression value, and (NM-25) for every object creation at its own node; `const_value` also for every literal and
  every `typeof`. A constant is its invariant text: a string its text, `null`, `true`/`false`, a char itself, numbers
  and enum values as numbers; a `typeof` is its `tref:`.
* `assign` Target: a member id, a `local:`, `elem:<indexer id>` or `elem:` (an array element); declarators with an
  initialiser and field and property initialisers are assignments (the site is the declarator).
* `attribute` Value: as `const_value`; a `typeof` argument is its `tref:`, an empty array argument a row named `#k[]`.
* `metric`: `loc` (the lines of the declaration) for methods, constructors, operators, properties, indexers, events
  with accessors and local functions; `complexity` (conditional blocks of the body's control-flow graph, plus one; a
  property's accessors added) where a body has a graph.
* `guard(Site, Alt, Cond, Polarity)` for every `call` and `assign` site: the path conditions from the entry (and from
  each catch, filter and finally region) to the site's block of Roslyn's control-flow graph, back edges cut, as an OR
  of ANDs, simplified (absorption, and two alternatives that differ in one condition's outcome merged); a condition the
  site does not depend on (the site post-dominates it, also through the conditions it does depend on) is dropped, so a
  site after an `if` or a loop is unguarded. Cond is the branch value's node; a `??` or `?.` condition is its operand,
  with polarity 1 meaning "is null". An unconditional site has no rows. Past 8 conditions or 6 alternatives the site
  has the row `unknown(guard, Caller, Site, guard.capped)` instead, written as an `unknown` fact.

## Runtime model oracle (NM-32)

Some mapping facts exist only once an ORM has built its model: a table named by convention, the join table of a
many-to-many pair that the sources never name, the tables a type hierarchy spreads over. The oracle asks the program's
own model for them. It runs the program's code, so it is opt-in per ingest (`run-export.py --model-oracle`) and runs
in the sandbox as `tool.dotnet-model-oracle`: the exporter with `--model`, which loads and builds the entry as an export
does (with `CopyLocalLockFileAssemblies=true`, so each project's output folder holds its dependencies) and then hands
the built projects to `NoemaModelOracle` (`plugins/csharp/oracle`) instead of exporting. ORM knowledge lives only
there, as adapters; the exporter and the Lean plugin name no ORM.

* **.NET projects** load in a load context of their own (their deps.json). A context type is built by the program's
  design-time factory if it has one, else by its options constructor with the relational provider found in the
  project's output (a `Use...(builder, connectionString)` extension of an assembly built on the relational layer; two
  providers are refused by name), else by its parameterless constructor. The connection string is never used. The
  design-time model is read: each entity's table and schema, each property's column in that table and its
  nullability, the base type and mapping strategy, and the join entity of each many-to-many pair.
* **.NET Framework projects** run on the .NET Framework: `NoemaModelOracle.Fx.exe` (a net48 build of the oracle, a child
  process) loads the project in an application domain whose base is its output folder and whose configuration is its
  own `Web.config` or `App.config`. No context is constructed (its constructor creates a connection, which fails in
  the AppContainer): a `DbModelBuilder` of the context's version registers its `DbSet` types and runs its own
  `OnModelCreating`, and builds for the provider the configuration's connection strings name (one; two are
  `orm.provider_ambiguous`) with a fixed manifest token (`orm.manifest_token_unknown` for an unlisted provider). The
  model is written as EDMX and read from its mapping and storage parts. A store set that only an association maps is a
  join table.

The output (`nmodel 1`) is one line per row of `orm_entity`, `orm_column`, `orm_join`, `orm_join_column`,
`orm_inherits` and `evidence` (`Noema/Query/Relations.lean`) or per refusal (`unknown REASON SUBJECT HINT`), sorted and
distinct, fields escaped as in a fact file. Subjects are the exporter's symbol ids. Every context whose rows were given
has an `evidence(Ctx, oracle-run, SOURCE)` row naming the adapter, the ORM's assembly version and the runtime: the
trust ledger's entry for those rows (docs/SECURITY.md, "Trusted base"). Refusals: `orm.unbuilt`,
`orm.runtime_unavailable`, `orm.context_unconstructible`, `orm.model_failed`, `orm.manifest_token_unknown`, `orm.provider_ambiguous`,
`orm.not_table` (an entity mapped to a view, function or query). `noema-csharp model-check` decodes the file and checks
that it re-encodes to the same bytes; `noema-csharp model-facts MODEL --export EXPORT --prefix DIR` writes its rows as
`row` lines placed at the subject's declaration (`decl`), the type for `orm_entity`, `orm_column` and `orm_inherits`,
else the context; a refusal becomes an `unknown` fact of relation `orm`.
