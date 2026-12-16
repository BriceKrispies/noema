# C# ingestion parity: resolver relations, derived facts and rule files (NM-18)

Status: design, written before the implementation (NM-19). It fixes the contract that NM-20 to NM-34 build against.
It adopts `docs/design/extractors-as-rules.md` for C#: the exporter parses and resolves, and every piece of framework
knowledge is a rule file.

## Goal

C# ingestion reaches the capability level of a mature Roslyn code-mapping analyser. Such an analyser answers, for each
entry point (a route, a `Main`, a message consumer): which tables it reads and writes, which procedures it calls, which
messages it publishes and who consumes them, which log calls it reaches and which exceptions it swallows, under which
branch conditions. It also answers which members a change touched and which entry points' answers moved.

Today the C# plugin has symbols, `calls` between members of the export, P/Invoke and reflection effects, SQL text
records and a hand-coded minimal-API route extractor. Framework knowledge is Lean code (`CsharpExport/Routes.lean`, the
route and `ffi:` branches of `CsharpExport/Query.lean`, `CsharpExport/SqlLinks.lean`), and the exporter names one
corpus's projects.

Rule of this design: **no framework name appears in the exporter or in Lean plugin code.** The exporter reports what
the C# compiler knows: declarations, types, constant values, resolved targets and control dependence. That holds for
`Microsoft.AspNetCore` as for the program's own namespaces. The rules recognise frameworks: which call registers a
route, which interface marks a consumer, which method writes a row. The audit enforces the rule:
`noemaaudit` refuses a string literal naming a framework namespace in `plugins/csharp/**/*.lean` and
`plugins/csharp/exporter/**/*.cs`. The list of namespaces is data in the audit.

## The resolver relations (NM-21)

The exporter writes them as `row` lines of a fact file (below). Each becomes a reserved base relation of the Datalog,
next to `construct`, `fact`, `unknown`, `body` and `file`.

### Ids

One id scheme names a C# symbol everywhere: the layer-2 construct, the link steps' facts and unknowns, the resolver
rows, the derived rows and their lowered edges (NM-38).

| Id | Form | Example |
|---|---|---|
| symbol in the repository | the construct name: the dialect, the assembly simple name and the Roslyn documentation id, `csharp-roslyn:<assembly>:<documentation id>` | `csharp-roslyn:Shop.Orders:M:Shop.Orders.OrderService.Place(Shop.Orders.Order)` |
| symbol outside it | `lib:<assembly simple name>:<documentation id>` | `lib:System.Data:M:System.Data.IDbCommand.ExecuteNonQuery` |
| type reference (constructed, array, pointer, type parameter) | `tref:` and Roslyn's fully qualified display form, assembly-free | `tref:global::Shop.Bus.IConsumer<global::Shop.Orders.OrderPlaced>` |
| type parameter | `tref:!<n>` (of the type) or `tref:!!<n>` (of the method), within its declaring symbol | `tref:!!0` |
| local function | `<member id>#<name>@<byte offset of its name>` | `csharp-roslyn:Shop.Orders:M:...Place(...)#Check@4088` |
| local or parameter | `local:<owner symbol>#<name>@<byte offset of the declarator>` | `local:csharp-roslyn:Shop.Orders:M:...Place(...)#msg@4120` |
| syntax node | `<path>#<pre-order index>` of the layer-1 tree (as `extractors-as-rules.md`) | `src/Orders/OrderService.cs#812` |

Rules join a symbol with `construct`, `fact` and `unknown` with no mapping, because a repository symbol id is its
construct name (`<dialect>:<key>`, the key being `<assembly>:<documentation id>`). The assembly is part of every symbol
id, repository and library alike, because a documentation id is unique only within an assembly: two projects'
top-level statements both give `M:Program.{Main}$(System.String[])`, and a type may be
declared with one full name in two projects. The documentation id already says the kind of symbol (`T:`, `M:`, `P:`,
`F:`, `E:`, `N:`), so the id carries no other kind tag. A namespace has no assembly of its own; one is written as the
declaring compilation's (`csharp-roslyn:<assembly>:N:...`), as only declared namespaces get ids. A `tref:` names a use
of a type, not the type itself; `type_ref` gives its definition. Every documentation id is the compiler's own
(`ISymbol.GetDocumentationCommentId`, or the original definition's for a constructed member). Assemblies are named by
simple name only. A library's version is a manifest row (NM-26).

**Sites.** The exporter gives sites as `path` plus a byte range, as `commit-facts` takes them. The commit maps the range
to the layer-1 node with exactly that range. If no node has it, the commit takes the smallest node that holds the range
and adds an `unknown site.inexact` row naming the range, so a mismatch between Roslyn and tree-sitter is never silent.

### Relations

All relation names are language-neutral. Kinds and values are per-dialect vocabularies, listed in `plugins/csharp/FORMAT.md`.
The TypeScript, Rust and Python exporters fill the same relations as their resolvers allow (column "Shared").

| Relation | Rows | Shared |
|---|---|---|
| `decl(Sym, Kind, Name, Container, Node)` | every declared symbol of the repository. Kind: `namespace type method ctor property field event indexer operator local_function`. Container is the enclosing symbol or `""`. | yes |
| `type_kind(Sym, K)` | `class struct record record_struct interface enum delegate` | yes |
| `modifier(Sym, M)` | `public private protected internal static abstract virtual override sealed async extern partial readonly const new` | yes |
| `inherits(Type, Base)` | the direct base, as a `tref:` | yes |
| `implements(Type, Iface)` | each interface, direct or inherited, as a `tref:`, with `Direct` in `implements_direct(Type, Iface)` | yes |
| `type_ref(Ref, Def)` | a `tref:` and its definition symbol (`lib:` or repository) | yes |
| `type_ref_arg(Ref, I, Arg)` | the I-th type argument of a constructed `tref:` | yes |
| `type_param(Sym, I, Name)` | the type parameters of a type or method | yes |
| `type_param_constraint(Sym, I, Kind, Ref)` | a constraint on the I-th type parameter: `Kind` is `type` (with the `tref:` in `Ref`), `class`, `struct`, `new`, `notnull` or `unmanaged` (`Ref` empty) | yes |
| `overrides(Member, Base)` | Roslyn's `OverriddenMember`, one step | yes |
| `implements_member(Member, IfaceMember)` | `FindImplementationForInterfaceMember` over every interface of every type of the repository, including implementations inherited from a base | yes |
| `member_type(Sym, Ref)` | return, property, field, event or indexer type | yes |
| `param(Sym, I, Name, Ref)` | parameters | yes |
| `attribute(Sym, Class, Index, Name, Value)` | see below | yes |
| `call(Site, Caller, Target, Kind)` | every invocation, creation and member access the compiler bound. Kind: `invoke create get set add remove base delegate`. The Target is a repository or `lib:` symbol, never a guess. A call of an interface or virtual member names that member; dispatch is a rule. | yes |
| `call_type_arg(Site, I, Ref)` | the method's type arguments at a generic call | yes |
| `receiver(Site, Ref)` | the static type of the receiver expression | yes |
| `arg(Site, I, Param, Node)` | argument I (after named and optional arguments are matched), the parameter it binds, and its expression node | yes |
| `value_type(Node, Ref)` | the static type of an expression node: every argument, initialiser, assigned value and returned value | yes |
| `const_value(Node, Value)` | the compiler's constant value of an expression node, in invariant text. A string is its text, `null` is `null`, a `typeof` is its `tref:`, a `nameof` is its text. | yes |
| `assign(Site, Target, Value)` | an assignment or initialiser. Target: a member symbol, a `local:`, or `elem:` and an indexer's symbol. Value: the node. | yes |
| `lambda(Node, Owner, Kind)` | a lambda or anonymous method. Kind: `delegate` or `expression_tree` (converted to `Expression<T>`). | dialect values |
| `catch(Node, Owner, Ref, Var)` | a catch clause, with its exception type (`""` for a bare catch) and its variable `local:` or `""`; `catch_filter(Node, Expr)` | yes |
| `throw(Node, Owner, Ref)` | a throw. Ref is `""` for a rethrow (`throw;`). | yes |
| `guard(Site, Alt, Cond, Polarity)` | the control dependence of a call or assignment site. Site holds when, for some Alt, every Cond of that Alt evaluates to Polarity (`1` or `0`). | yes |
| `metric(Sym, Name, N)` | `loc` and `complexity` (decision points of the body's control-flow graph, plus one) | yes |

**Attributes.** `attribute(Sym, Class, Index, Name, Value)` has one row per argument. Index is the attribute's position
among Sym's attributes (from 0). Class is its constructor's containing type, as a `lib:` or repository symbol. Name is
`#k` for the k-th constructor argument, or the property or field name for a named argument. Value is the argument's
`const_value`. An attribute with no arguments gives one row with Name `""` and Value `""`. An array argument gives one
row per element, named `#k[j]`. Assembly and module attributes take the symbol `asm:<assembly>`. Every symbol kind
carries attributes: types, members, parameters (as `local:` ids), return values (Name prefixed `return:`).

**Guards** are code, not rules. Control dependence needs the method's control-flow graph, and Roslyn builds one
(`ControlFlowGraph.Create`). An early `if (x) return;` makes the later sites depend on `!x`, which a tree walk misses.
The exporter takes the conditions of the dominating branches, short-circuit operators, `??`, switch arms and
catch/filter edges. It caps them at 8 conditions per site and 6 alternatives. A site that exceeds a cap gets the
`unknown guard.capped` row instead of truncated rows. Cond is the condition's node, and its text comes from `text`.

### How rows reach Datalog

A fact file gains a third line kind:

```
row     <relation> <col1> ... <colN> <path> <site>
```

`commit-facts` checks the relation and its arity against the schema in `Noema/Query/Relations.lean` (pure, every
relation above with its column kinds, `#guard`ed). It turns `path`/`site` into a node id as above and commits one
`q.Row` object per relation per file. `Base.lean` loads them as base relations. A relation not in the schema is refused
by name (`row.unknown_relation`). This is the general path: any exporter, of any language, adds resolver rows the same
way.

The rows are exported per build unit (`docs/design/build-units.md`, the C# section) and keyed by the file that holds
them. That keeps the incremental `commit-facts --replace` of a changed file exact.

## Syntax relations and `derive` (NM-22)

NM-22 builds steps 1 and 2 of `extractors-as-rules.md` for every language: `node`, `child`, `text`, `literal`,
`resolves`, `encloses`, `manifest` and `region`, with indexes by kind and by parent. It adds `noema-query derive` with
rule provenance (`rule:<file>:<line>@<object id>`), `fired(Rule, N)`, the zero-rows report, near-miss `unknown`s, and
the byte-identical double-derive fixture. What C# changes:

* **`literal` comes from the compiler.** A C# literal (verbatim, raw, UTF-8, char, an interpolated string with no holes)
  takes its `const_value`, so there is no second unescaper beside Roslyn's.
* **`resolves(Ref, Decl)` for C#** is the union of `call` targets and the exporter's name-reference rows: the nodes of
  identifiers and member accesses that bind to a symbol, including `lib:` symbols. TypeScript's comes from its checker.
* **New value built-ins**, all code and all bounded:

| Built-in | Bound | Gives |
|---|---|---|
| `eval_string(Node, Value)` | Node | the string an expression evaluates to: constants, `+`, interpolation, `string.Concat`/`Format` of constants, locals followed to a single assignment, depth 12. Unknown parts are `{}`. |
| `inside(Node, Ancestor)` | both | Node lies within Ancestor's byte range in the same file |
| `sql_touch(Text, Kind, Name)` | Text | (since NM-30 a base relation the parse pass of `plugins/sql/touch.sh` commits, not a built-in) the tables read and written, procedures executed and functions called by an SQL text, parsed by the SQL plugin's grammar (Kind `read write proc function`). Text the parser refuses gives `Kind = "unparsed"`. CTE names, table variables and temp tables are not tables. |
| `route_join(A, B, R)` | A, B | a route template joined to a prefix (`~/` resets it) |
| `route_fill(T, Name, Value, R)` | all but R | a template with the token `[Name]` or `{Name}` replaced |
| `display(Ref, S)` | Ref | a `tref:` without `global::`, generic arguments as written |
| `lower(S, L)` | S | S in lower case, the compared form of a key space a binding declares case-insensitive (NM-39) |

String-building built-ins (`eval_string`, `route_join`, `route_fill`, `display`) may not appear in a recursive
component: the checker refuses that (`datalog.constructs_in_recursion`). That keeps the set of strings finite, the
property `extractors-as-rules.md` asks for.

### Where rule files live

```
rules/common/*.dl     language-neutral: dispatch, liveness, reachability, sinks, impact
rules/csharp/*.dl     .NET framework knowledge
rules/<lang>/*.dl     the same for every other language, as their extractors migrate
rules/**/<name>.expected   the fixture: the rows the file must derive on the corpus
```

The rules sit in one tree, not under each plugin, for three reasons. Rules are store data rather than plugin code.
`derive` loads one set and stratifies it as one program. And `common/` rules serve every language, so no plugin owns
them. A file's header gives `% exports:`, `% languages:` (the zero-rows check is scoped by it) and `% task:`.

### Framework files bind roles; shared rules do the work (NM-35)

DI containers, mediators, message buses and web frameworks are all one shape: something registers a handler under
a key, and a dispatch site finds the handlers for a key, possibly wrapped in a chain. A framework rule file therefore
holds only **role bindings**: which members register, which members dispatch and with which key (a type argument,
the run-time type of an argument, a string), which interfaces are handler contracts, which are wrappers and what
their `next` is. The matching, ordering and chaining live once, in `rules/common`:

| File | Derives | What it decides |
|---|---|---|
| `common/registry.dl` | `registered(Reg, Contract, Key, Impl, Order, Site)`, `dispatches_to(Reg, Contract, Key, Impl, Order, Site)` | key matching by subtype, interface and open generic closed under its constraints; run-time key types from `value-types.dl`; order and multiplicity (a duplicate registration delivers twice); fan-out to one or all; unmatched keys and never-dispatched registrations as unknowns |
| `common/pipeline.dl` | `wraps(Wrapper, Key, Order, Site)`, `next_of(Wrapper, Next, Site)` | chains from a dispatch site through each applicable wrapper's `next` call to the terminal handler |
| `common/keyed.dl` | `key_match(Provider, Consumer, Key, Site)` | string keys: route templates, message identities, setting keys, with `route_match` and identity overrides |
| `common/value-types.dl` | `may_be(Node, Type, Site)` | the run-time types an expression may hold, through locals, ternary branches, assignments and parameters; `object`-typed values that cannot be narrowed are an unknown, never all types |

A framework file that contains matching, ordering or chain logic is a review failure: that logic belongs in
`common/`, where every library and language gets it. A second library of the same kind is supported by a binding
file alone.

### As built (NM-22)

Where the contract above left a choice open, NM-22 took the following; each is open to the owner.

* **Row storage.** The type is `q.Rows` (`q.rows:<relation>:<path>`), not `q.Row`: `q.Row` is already the stored report
  row (`Noema/Query/Report.lean`). A file's row set is replaced whole when the file is committed again.
* **Node columns** of a `row` line are written as sites (`bLO-HI` or `SL:SC-EL:EC`) in the row's file. When several
  nodes have the range exactly, the deepest is taken (an `argument` and the expression it wraps share a range; the
  expression is what `arg` and `value_type` mean).
* **`resolves` and `manifest`** are schema relations like the others: an exporter writes its name references as
  `row resolves`, and `resolves` also holds every `call` site and target. Configuration readers (NM-26) write
  `row manifest`.
* **Exported heads** have two or three columns, `(Src, [Dst,] Site)`; `unknown_x(Src, [Hint,] Site)` gives
  `derived_unknown(x, Src, Hint, <file stem>.x, File, Line)`. Wider heads are declared (NM-37, below); an undeclared
  one is refused by name (`derive.head_undeclared`).
* **Region trees.** A region's embedded tree has node ids `<host node id>/<j>`, its `File` is the host node id and
  its offsets are those of the decoded text. A rule places such a node at its region.
* **Literals** are cooked from the grammar's `LiteralForm` (`Noema/Layer1/Plugin.lean`, filled by each syntax plugin);
  C# takes `const_value` for its literal kinds (`fromResolver`).
* **`eval_string`** follows constants, literals, `+`, parentheses, template texts (`{}` per hole) and single
  assignments, and folds the calls a rule file declares (NM-37, below).
* **`sql_touch`** is refused by name (`datalog.builtin_unavailable`). It parses SQL with the SQL plugin's tree-sitter
  grammar, which the pure evaluator cannot run. Options for NM-30: the shell parses every distinct candidate text
  before evaluation (texts from `literal` and `eval_string` of the sink arguments, a two-pass run), or an SQL parser
  in Lean.
* **Recursion check.** A rule naming a string-building built-in is refused when its head is in a recursive component
  (`datalog.constructs_in_recursion`; `Noema.Query.Datalog.evaluate_no_constructs_in_recursion`). This is the
  component reading of decision 4; the evaluator's strata merge unrelated relations, so "recursive stratum" has no
  sharper meaning.
* **Replacement.** `derive` removes the last run's objects (`q.derived:`, `q.rule:`, `q.row:derive:`, `q.derivation`)
  that the new run does not give, as authorized changes of the transaction.

### As built (NM-37)

* **Declared heads.** A rule file declares a head of any arity in its header, the site last:

  ```
  % exports: route
  % schema: route(Handler: str, Verb: str, Path: str, Site: node)
  % lower: route(H, V, P, S) -> provides H http:V P
  ```

  Column types are `str`, `nat` and `node`. `load` checks the declaration: exported by its file, not a base or prelude
  relation, not a near miss, one declaration per relation across files (`derive.schema_conflict`), every rule of the
  head at its arity (`derive.schema_arity`). Each row is checked against it (`derive.column_type`;
  `derive.column_not_node` for a `node` column that is no layer-1 node; `derive.site_not_node`).
* **Storage.** The rows are `q.DRows` objects, one per relation and file of the site, as resolver rows are:
  `q.drows:<relation>:<path>`, holding the declaration, the rule set and each row's columns, provenance and placed
  site (`Noema.Query.Derived`). They belong to the derivation and are replaced with it. A later query program reads
  them as a reserved base relation under the head's name and columns (`? route(H, V, P, S).`); `derive` never does.
* **Lowering.** A `% lower:` line maps each row to an edge of the fact vocabulary (`calls reads writes defines
  provides consumes effect`; `derive.lower` otherwise). The source is the first word after the relation and the
  destination the rest; a run of letters, digits and `_` equal to a pattern variable is replaced by its column. The
  edge is a `q.Derived` edge at the row's site with the row's provenance (`Noema.Query.Lowering.apply_site`,
  `Noema.Query.parseLower_edge`), so the prelude's edge relations read it through `derived`. `noema-query`'s
  `callers`, `effects`, `users`, `readers`, `stats` and `check` read every derived edge of the vocabulary beside the
  link steps' facts; a query program's `fact` stays the link steps' own.
* **Folding.** `eval_string` folds a call node whose targets (`resolves`, which holds every `call` site and target)
  carry exactly one kind in `fold_member(Member, Kind)`: `concat`, `join` (separator first) or `format` (format text
  first; `{k}`, `{k,align}`, `{k:spec}`, `{{`, `}}`), over the `arg` nodes in order. The evaluator names no member;
  `rules/csharp/string-folds.dl` declares the string members by documentation id. A rule naming `eval_string` reads
  all of `fold_member`, so it is stratified after it; several files may add to `fold_member`. Format overloads with a
  format provider first are not declared.
* **Determinism and fixtures.** Declared rows are sorted on their text and deduplicated; the digest covers them after
  the edge rows, so a run with no declared head keeps its NM-22 digest. `.expected` files hold them as
  `derived_row <relation> <columns before the site> <rule> <file>:<line>` lines. On the Quarry layer-1 store, a scratch
  file declaring a five-column head gave 26 rows and 26 lowered edges; two derives gave the same digest and
  `derive --check` passed.

### Measurements (NM-22)

On the Quarry layer-1 store (`scripts/quarry-layer1.sh`, 1,023 files, 41 MB database), `noema-query datalog --stats`
under the sandbox. The rest of `scripts/quarry-store.sh` (constructs and facts) changes only `encloses`'s sources.

| Relation | Rows | Text bytes | Build alone |
|---|---|---|---|
| `node` | 1,080,633 | 134 MB | 1.8 s |
| `node` of one kind (`call_expression`) | 24,518 | 3.3 MB | 1.8 s |
| `child` | 1,079,606 | 121 MB | 1.9 s |
| `text` | 762,882 | 44 MB | 1.5 s |
| `literal` | 13,686 | 1.1 MB | 2.8 s |
| `region` | 29 | 2 KB | 2.1 s |
| `encloses` | 1,080,633 | 113 MB | 1.8 s |
| all six | 4.0 M | 413 MB | 3.4 s |

The store opens in 2.7 to 3.4 s. Walking every tree costs about 1.8 s of each build; the rest is making the rows.
Peak memory is 585 MB with no syntax relation, 0.9 to 1.0 GB with one, 1.8 GB with all six. `derive` of
`rules/common/api-paths.dl` (42 rows) runs in 12.6 s wall: open 3 s, base 2.3 s, evaluation 3.7 s, peak 1.9 GB. Two
runs give the same digest.

### As built (NM-21)

The exporter writes the rows as NSEM 3 `row` records (`plugins/csharp/FORMAT.md`, "Resolver rows"), and
`noema-csharp facts` writes them as `row` lines. Choices taken, each open to the owner:

* **Schema.** `type_param_constraint(Sym, I, Kind, Ref)` was missing from `Noema/Query/Relations.lean` and is added.
  The exporter's `unknown guard.capped` is written as an `unknown` fact (relation `guard`), not as a row.
* **Ids.** Replaced by NM-38 ("Ids" above): a repository symbol is `csharp-roslyn:<assembly>:<doc id>`, the construct
  name. A local function is its member's id, `#<name>@<offset>` (Roslyn gives it no documentation id). Local and
  parameter offsets are those of the name, which is the declarator's start for a local.
* **`tref:`.** A tuple is written as its `ValueTuple`, a nullable value type as `T?` (Roslyn's display); arrays and
  pointers have no `type_ref`.
* **`arg` Param** is the parameter's name, not a `local:` id: a library method's parameter has no place in the sources.
* **Files outside layer 1.** Rows of the SDK's generated sources (`obj/`) and of source generators are exported but
  not written as facts; the old facts of those files (`calls`, effects, refusals) are now left out the same way.
* **Guards** keep only the conditions a site is control dependent on (post-dominators of the whole graph), so the exit
  condition of a loop does not guard the code after it. A `??`/`?.` condition is its operand, polarity 1 for null.
* **Retired here:** the interface-implementor guess of `CsharpExport/Query.lean` (on Quarry every old candidate is an
  `implements_member` row), and the dead route branch of `Query.lean`. The virtual-dispatch unknown and the Lean
  `consumes ffi:` went in NM-25.
* **Not exported** (until NM-25): the name-reference rows of `resolves`.
* **Measured** on Quarry against a layer-1 store: 3,384 rows committed, none refused, 16 `site.inexact` (file-scoped
  namespace declarations, whose Roslyn range runs to the end of the file, a few conditions, and three top-level calls).

### As built (NM-26)

Project and configuration files are layer-1 trees, and their meaning is in rules. Choices taken, each open to the
owner:

* **XML plugin.** `tree-sitter-xml` 0.7.0 (`LANGUAGE_XML`, `plugins/syntax/grammars.json`) claims `.xml`, `.csproj`,
  `.vbproj`, `.fsproj`, `.props`, `.targets`, `.config`, `.slnx`, `.nuspec` and `.resx`, which were `syn.Config` byte
  objects before. A text `.sln` has no grammar and stays bytes, so `solution_project` reads `.slnx` only.
* **Data paths.** A plugin may declare a `DataForm` (`Noema/Layer1/Plugin.lean`) beside its `LiteralForm`: which
  node kinds are members (and which child names them), which are sequences, which are scalars. JSON and XML declare
  one. `SynRel` walks the tree into the `@datapath` relation, and the built-in `data_key(Node, Sep, Key)` joins a
  node's path with a separator: `Depot:Plugins:ReportFormatter` for appsettings.json, `configuration/appSettings/add`
  for an App.config element. The `:` separator is a .NET convention, so it is named in `rules/csharp/config-dotnet.dl`,
  not in Lean.
* **Built-ins.** `concat(A, B, C)` and `strip_prefix(S, P, Rest)` are added, and `data_key` as above; `concat` and
  `data_key` build strings and are refused in recursion (decision 4). A setting forwarder (a member passing its own
  parameter on as a key) is recursive without them.
* **Rules.** `rules/common/xml.dl` names elements, attributes and text. `rules/common/setting.dl` matches keys to
  readers for any language through roles that a binding defines: `config_tree`, `config_pair`, `key_member`,
  `key_source`, `section_member`, `binds_type`, `receiver_expr` and `framework_reads`.
  `rules/csharp/config-dotnet.dl` binds them for appsettings, App.config and Web.config, the configuration indexer,
  `GetValue`, `GetConnectionString`, `GetSection`, `ConfigurationManager.AppSettings` and `ConnectionStrings`, an EF6
  context's `name=` constructor, and `Configure<T>`, `Get<T>` and `Bind`. Each role is a helper that only one file
  may define (`derive.helper_shared`), so a second binding (another language's) would need its own role names, or
  the roles moved to declared relations.
* **`rules/csharp/msbuild.dl`** reads the project files as written, with no evaluation: `project_sdk`,
  `project_property` (unconditioned; a conditioned one is `msbuild.property_conditional`), `package_ref` (from
  PackageReference and packages.config), `project_ref`, `assembly_ref` and `solution_project`.
* **Restore inventory.** `obj/project.assets.json` is not in layer 1, so the exporter writes each library it lists
  as `row manifest` (`File` the project, `Key` `restore.<type>:<name>`, `Value` the version), keyed by the project
  file. `restored_package` places those rows at the project's root element. On the Depot, they and the one
  packages.config give exactly `corpus/dotnet-depot/feed-packages.txt`.
* **Heads.** `reads_setting(Fn, Key, Site)` is a declared head (NM-37) lowered to `reads Fn setting:<key>`, the edge
  the settings plugin's links already write, so `readers` and `users` answer from it. The lowering table said
  `consumes` and is corrected (owner decision, 2026-12-15).
* **Keys compare exactly** (until NM-39, which compares .NET configuration keys without case: `key_case`).
* **Fixtures** are made on a store that has the Depot's C# rows (`scripts/quarry-store.sh` with `cs/depot.nsem`);
  `rules/common/api-paths.expected` gains the Depot's two endpoints there.

### As built (NM-25)

`rules/common/dispatch.dl`, `liveness.dl`, `guards.dl`, `call.dl`, `entry.dl`, `reach.dl` and the bindings
`rules/csharp/ffi.dl`, `entry.dl` and `call.dl`, each with its `.expected`. The fixture store is the Quarry layer-1 store
(`scripts/quarry-layer1.sh`) with the C# constructs, facts and rows of both corpora committed (`noema-csharp l2` and
`facts` of the Quarry export with prefix `dotnet` and of the Depot export with prefix `dotnet-depot`); `api-paths.expected`
was rewritten on it (two Depot minimal-API rows, which need the C# rows). Choices taken, each open to the owner:

* **`lowered`.** A rule could not see what another rule's `% lower:` gives, so `reach.dl` could not find sinks without
  naming every sink relation. `derive` now offers the edges its own declared heads lower to as the reserved relation
  `lowered(Rel, Src, Dst, Site)`: the rules that read it, directly or through their dependencies, run in a second
  pass over the first pass's relations (`Derive.evaluateLowered`); a lowered head that reads it is refused
  (`derive.lowered_cycle`). Ids in it are the rows', which since NM-38 are the constructs' names.
* **`hop(From, To, Kind, Site)`** is the one traversal relation (the interface agreed with NM-35): `dispatch.dl` derives
  `call` (a resolved call to a repository member, not a create, delegate or expression-tree call) and `dispatch`;
  `liveness.dl` derives `create` (constructor, instance initialisers of the type and its bases, static constructor and
  static initialisers on creation or static use) and `callback` (members of a created type that implement or override
  a library contract, and method groups). `reach.dl` walks only `hop`.
* **Dispatch.** Candidates of a call to an abstract or virtual member are the concrete repository implementations
  (`implements_member`, `overrides`, transitively). A closed generic receiver narrows them to the types whose own
  `implements`/`inherits` reference is the receiver, or an open generic whose arguments do not clash with it and whose
  parameter constraints the arguments meet; an overriding member below the implementation takes the call when the
  holder inherits it. With no narrowing every concrete implementation is a candidate. `dispatch.no_impl` (no
  candidate: a library-only implementation, or none) and `dispatch.ambiguous` (count, more than one candidate) are near
  misses. A type implementing one generic interface twice, and library-inherited implementations, are not narrowed.
* **Unknowns.** `call.delegate` (in `common/call.dl`) is every `delegate` call; `call.reflection` (in `csharp/call.dl`,
  not `reflection.dl`, so the reason reads `call.`) is a call of `Activator.CreateInstance`, `MethodBase.Invoke`,
  `PropertyInfo.GetValue`/`SetValue`, `Type.InvokeMember`, `Delegate.DynamicInvoke` or an expression's `Compile`.
  `call.dynamic` is not a rule: the exporter writes no row for an unbound `dynamic` operation, so the Lean step's
  `dynamic` and reflection effect unknowns stay. Calls inside an expression-tree lambda are not hops.
* **Liveness.** `built(T)` from a creation's `value_type` (the exporter now writes it at every object creation),
  `used(T)` from any call of a member; `callback(T, M)`; `liveness.dead_override` is an override of a library contract
  in a type that is never built in the repository (DI construction arrives with NM-28). Implicit base-constructor
  chaining is not modelled.
* **Guards.** `guarded(Fn, Alt, Cond, Polarity, Site)` from the exporter's `guard` rows of call and assignment sites;
  Cond stays a node, and `reach` renders its source text.
* **Entries.** `entry(Fn, Kind, Name, Site)` from `entry_role` rows, which binding files export (helpers cannot be
  shared across files, so `entry_role` is a declared head of its own); `csharp/entry.dl` gives static `Main` and the
  synthesized entry point of top-level statements (the exporter now writes its `decl`). Two projects with top-level
  statements gave one id here; since NM-38 each is its assembly's (`csharp-roslyn:Quarry.Service:M:Program.{Main}$(...)`
  and `csharp-roslyn:Quarry.Depot.Web:M:Program.{Main}$(...)`), and their walks are separate.
* **Reach.** `reaches(E, Fn, Depth, Bus, Site)` with the least depth and least keyed-hop count, `reach_step` for the
  hops of the shortest walks, and `sink(E, Kind, Target, Fn, Site)` for every `reads`, `writes`, `consumes` or
  `provides` edge in `lowered` of a reached function and every call of a `sql.proc:`. Depth stops at 32 and keyed hops
  at 8 (`reach.truncated`, at the hop cut). `noema-query reach ENTRY` prints each sink with the rule that derived it,
  one shortest path and the guards of every hop, then the near misses of the reached functions.
* **FFI.** `ffi_import(Fn, Library, Entry, Site)` from the `DllImport`/`LibraryImport` attribute rows (the `EntryPoint`
  argument, else the method's name; an `extern` without one is bound by its name), lowered to `consumes Fn ffi:Entry`.
  On Quarry it gives the three imports the Lean step gave (that step wrote `quarry_fee_quote` twice, once per partial
  declaration), so the Lean branch is deleted.
* **`resolves`** now holds method groups at the reference, so a method passed as a delegate is a `callback` hop.

Rows on the fixture store: `dispatches` 38 (and 38 lowered `calls`), `calls_resolved` 367, `hop` 485 (284 call, 38
dispatch, 151 create, 12 callback), `built` 50, `used` 158, `callback` 4, `guarded` 965, `entry_role` and `entry` 3,
`reaches` 117, `reach_step` 148, `sink` 3, `ffi_import` 3 (3 `consumes`); unknowns `call.delegate` 16,
`call.reflection` 5, `dispatch.no_impl` 2, `dispatch.ambiguous` 2, `liveness.dead_override` 44, `reach.truncated` 0.
A full derive of all eleven files evaluates in about 12 s.

### As built (NM-35)

The four shared files, three bindings and a syntax file are in `rules/`; on the Quarry store (layer 1 of the whole
corpus plus the C# rows of `corpus/dotnet` and `corpus/dotnet-depot`) they derive 177 rows in `registry.dl`, 63 in
`pipeline.dl`, 5 in `keyed.dl` and 25 in `value-types.dl`, and the MediatR rows agree with the run-time oracles
(`corpus/dotnet-depot/expected/mediator-*.txt`) on every resolved list and every behaviour order. Choices taken, each
open to the owner:

* **Roles.** A binding file only states facts and small rules of roles a shared file names in its header,
  `% roles: registers_role, dispatch_role, ...`. A role is a helper any file may add to and none may export
  (`derive.role_exported`); without the header two binding files filling one relation are refused
  (`derive.helper_shared`). A shared file hands its own results to another shared file the same way (registry.dl's
  `matched`, `dpoint`, `spec_type`, `handler_member`; value-types.dl's `run_type`, `lambda_value`).
* **`hop`** is declared, with the same schema text, in each file that derives it (registry, pipeline and keyed beside
  NM-25's dispatch and liveness); no `hop.dl` was needed, as several files may derive one exported relation. It is
  not lowered. `reach.dl` walks the three new kinds like the others; a "keyed" hop counts toward the bus bound. The
  worker's `Main` (now running `NightlyJobs` with `--nightly`) reaches the filters and runners through "pipeline" and
  "registry" hops and the signal handlers through a "keyed" one (bus 1). A controller action is not an entry until
  the route rules (NM-27), so the Web program reaches no MediatR send yet; `wraps` and `next_of` already hold the
  chains a route entry will walk.
* **liveness.dl** treats a `resolves` row as a method group only when its target is not a parameter: the parameter
  declarations added here would otherwise make every parameter read a callback.
* **Fixture store.** The NM-25 recipe (layer 1, `noema-csharp l2` and `facts` of both corpora), with the Quarry
  export's restore inventory left out, as on the store the NM-26 fixtures were made on.
* **Top-level programs** of two projects shared the id `Program.{Main}$`, so they were one registry root; since NM-38
  each assembly's is its own root. Registries are matched by build unit as before.
* **Exporter rows added.** `decl` of kind `parameter` (a member's parameters, at their syntax); `resolves` for every
  read or write of a local or parameter; and `const_value` for every `typeof`. The first two carry
  values through locals and parameters, the third reads a scan filter `t != typeof(X)`.
* **Registries.** A registry is the member with no caller that every registration runs from (walking calls and module
  callbacks up), and it serves the dispatch sites of its own build unit: the files under the folder of the nearest project file
  (`unit_file(".csproj")`), now that project files are in layer 1. Two registrations are ordered at the deepest
  member both run through, by the end of the call each runs under (an inner call ends first); inside one
  configuration call by phase (a binding's number for each registration route), then position; inside one scan,
  closed before open, then by type declaration (file path, then offset). Two registrations the rules cannot order are
  `registry.order_ambiguous`.
* **MediatR's scan** registers every closed handler interface it finds and, for notification and exception handlers,
  closes each candidate over every key another candidate names that is a subtype of its own (the base-class and
  marker-interface handlers above); open handlers come after the closed ones and close over a dispatched key when it
  meets their constraints. Constraints are checked over the repository's types only; a `new()`, `unmanaged` or
  library-typed constraint is `registry.constraint_unchecked`.
* **Scan filters** are understood in two shapes, `t => t != typeof(X)` and a test of the type's name against a
  constant (`t.Name.EndsWith("Notifier")`, the string members named in `rules/csharp/syntax-roles.dl`); any other
  predicate makes the scan `registry.scan_filtered` and it registers nothing.
* **Not modelled here** (NM-28): lifetimes, injection of a resolved service into a constructor (`IEnumerable<T>`
  parameters included), `Populate`'s copy of a service collection beyond the call order it already follows, Autofac
  `IDisposable` exclusion from `AsImplementedInterfaces`. (NM-29): exception handlers filtered by exception type, bus
  bindings, identity override bindings (`keyed.dl` supports them; no binding fills them yet).
* **Second library.** `rules/csharp/jobs-binding.dl` binds the depot worker's own job relay and signal board
  (`corpus/dotnet-depot/Quarry.Depot.Worker/Jobs`, scenario `dotnet-depot-job-relay`): runners by job type, open
  runners under their constraint, filters in order with their `next`, topics as routes. It needs no rule of its own.
* **api-paths.expected** gained the two rows of `Quarry.Depot.Web/Endpoints/PartsEndpoints.cs`, which the store of
  the whole corpus now holds.

### As built (NM-38)

The id scheme of "Ids" above, in every place a C# symbol is named. Choices taken, each open to the owner:

* **Format.** `csharp-roslyn:<assembly>:<doc id>` for a repository symbol, the same shape as `lib:<assembly>:<doc id>`.
  `csharp-roslyn` is the dialect's name, so the id is the construct's name with no mapping; the dialect keeps its name
  (the other dialects are `<language>-<front end>` too). The kind prefixes `csharp.method:`, `csharp.type:` ... stay
  only as the store's object ids of constructs, which no rule or query sees.
* **NSEM 4.** A `project` record names its assembly. `noema-csharp l2` keys each construct `<assembly>:<doc id>` from
  its segment; the `type`, `member`, `body`, `const` and `text` records keep bare documentation ids, which the
  layer-3 translation and the agreement oracle look members up by, so layer 3 is unchanged.
* **Link-step facts.** A `body` record names a call's target by documentation id only. `noema-csharp facts` takes the
  caller's own assembly when it declares that id (the compiler binds a name to its own source first), else the one
  assembly of the export that does; several are an `unknown calls` naming them. On Quarry and the Depot no call is
  ambiguous, and every Lean `calls` edge (102 between repository members) is a `call` row's caller and target.
* **Constructs from rows.** A declared symbol of a construct kind that has no `type` or `member` record (the
  synthesized entry point of top-level statements, a primary constructor, an indexer, an operator) is a construct
  made from its `decl` row, placed by the row's bytes in the stored tree. Adding `member` records instead would change
  layer 3: the translation reads a missing constructor record as a positional record. On the fixture store every
  construct has a `decl` row of the same id, and every `decl` of kind type, method, ctor, property, indexer or
  operator has a construct (35 did not before: 32 primary constructors, one indexer, the two top-level programs).
  Fields (110), events (1) and namespaces (57) have no construct kind in the dialect and stay row-only.
* **Liveness.** `live_type` also holds for a type whose member a `registry`, `pipeline` or `keyed` hop runs (and its
  bases): the registry builds it. `liveness.dead_override` falls from 44 to 19 on the fixture store; the rest are
  framework callbacks no binding names (filters, HTTP handlers, area registrations, bus consumers, a source
  generator, the model builder) and two registered handlers nothing dispatches.
* **What did not change.** On the fixture store every rule file derives the same rows as before once ids are
  normalised, except `liveness.dl` (25 fewer `dead_override`) and the construct names `api-paths.dl` reads through
  `encloses`. The two top-level programs reach 63 and 35 functions, each only in its own solution's assemblies;
  their registries are separate roots (41 registrations of the Depot web program, 19 of the worker, 6 of the legacy
  application).
* **Open.** A `tref:` is still assembly-free, so two repository types of one full name would share their type uses
  (a `type_ref` to each). On the fixture store the only such `tref:` is an anonymous type (documentation id `T:`) of
  two assemblies; no `tref:global::Program` is written. Library types already share theirs across runtimes
  (`tref:int` names the type in each core library).

## The capabilities

Each catalogue line gives the base relations it reads, its rule file, its derived relations and its near-miss
unknowns. In "Unknowns", a reason written with a dot is an `unknown` row. **Every exported head is also lowered to the
existing fact vocabulary**, so the engine's `callers`, `effects` and `users` answer from C# with no change:

| Derived row | Lowered to |
|---|---|
| a table read | `reads A sql.table:<name>` |
| a table write | `writes A sql.table:<name>` |
| a procedure call | `calls A sql.proc:<name>` |
| a route | `provides H http:VERB /path` |
| a message | `provides P msg:<type>` and `consumes C msg:<type>` |
| a setting | `reads A setting:<key>` |
| a native call | `consumes A ffi:<entry>` |

| # | Capability | Base relations | Rule file | Derives | Unknowns | Key |
|---|---|---|---|---|---|---|
| 1 | Loading any `.sln`, `.slnx` or `.csproj`; package references from `project.assets.json`; `packages.config` hint paths; load health; restore check | (code) | none | `unit(Project, Path, Status)` rows | `load.missing_project`, `load.unrestored`, `load.stale_hint`, `load.unresolved_type` (CS0246, CS0234, CS0012, CS0122, with counts) | NM-20 |
| 2 | Symbol table, attributes, generics, metrics | the resolver relations above | none | none | none | NM-21 |
| 3 | Calls: interface, abstract and virtual dispatch, narrowed by generic instantiation and by receiver hierarchy; library calls kept; delegates, reflection and `dynamic` named; expression-tree lambdas not executed | `call`, `receiver`, `implements_member`, `overrides`, `type_ref_arg`, `lambda` | `common/dispatch.dl`, `common/call.dl`, `csharp/call.dl` | `dispatches(Caller, Target, Impl, Site)`, `calls_resolved(A, B, Site)`, `hop` | `dispatch.no_impl`, `dispatch.ambiguous` (with count), `call.delegate`, `call.reflection`, `call.dynamic` | NM-25 |
| 4 | Liveness: built and used types, callbacks into members that implement contracts from outside the repository, constructors and initialisers reached by construction | `call` kind `create`, `implements_member`, `overrides`, `decl` | `common/liveness.dl` | `built(T)`, `used(T)`, `callback(T, M)` | `liveness.dead_override` | NM-25 |
| 5 | DI registrations (Microsoft DI, Autofac, including lambda registrations and assembly scanning), lifetimes, keyed services, resolution and constructor injection | `call`, `call_type_arg`, `arg`, `lambda`, `value_type`, `decl`, `param`, `attribute`; `registered` (registry.dl) | `common/di.dl`, `csharp/di-binding.dl` (as built) | `binds(Service, Impl, Lifetime, Site)`, `captive(Singleton, Scoped, Site)`, `hop` (registry) to each built type's constructor; feeds `built` through `built_by` | `di.never_resolved`, `di.unregistered`, `di.factory_opaque`, `di.resolve_untyped`, `di.ctor_ambiguous`, `di.populated_late`, `registry.scan_filtered`, `registry.scan_unresolved` | NM-28 |
| 6 | Mediator: request to handler by type argument; send and publish sites by argument static type; notifications; pipeline behaviours, pre- and post-processors and exception handlers wrapping each send, closed or open generic, applied when the request satisfies the behaviour's type-parameter constraints, ordered by registration | `implements`, `type_ref_arg`, `type_param_constraint`, `implements_member`, `call`, `arg`, `value_type`, DI `binds` (NM-28) | `csharp/mediator.dl` | `handles(Request, Handler)`, `sends(Site, Request)`, `wraps(Request, Behaviour, Order)`, `calls` from the send to each wrapper and from a behaviour's `next` call to the next wrapper or the handler | `mediator.not_concrete`, `mediator.no_handler`, `mediator.unhandled_request`, `mediator.behaviour_unregistered`, `mediator.behaviour_order_unknown` | NM-29 |
| 7 | Message bus: consumers by consumer interface; payload static type (ternary branches, object locals followed to their assignments); polymorphic match over bases and interfaces; identity override attribute; generic forwarders | `implements`, `type_ref_arg`, `call`, `call_type_arg`, `arg`, `value_type`, `assign`, `attribute` | `csharp/bus.dl` | `consumes_msg(Consumer, Msg)`, `publishes(Site, Msg)`, `forwarder(M, I)`, `delivers(Site, Consumer)` | `bus.no_consumer`, `bus.payload_not_concrete`, `bus.unpublished_consumer` | NM-29 |
| 8 | ORM: context and set inventory, `[Table]` and fluent `ToTable`, keys, navigations, foreign keys, `Include`/`ThenInclude` paths, join tables, table-per-type, `SaveChanges` as flush; model configuration excluded from sinks | `inherits`, `decl`, `member_type`, `type_ref`, `type_ref_arg`, `attribute`, `call`, `call_type_arg`, `arg`, `receiver`, `lambda`, `overrides`, `implements_member`, `eval_string`; runtime rows (14b) | `common/orm.dl` (matching, ordering of the table sources), `csharp/orm-ef.dl` (EF Core and EF6 roles) | `entity(Ctx, T, Set, Site)`, `table_of(T, Table, Source, Site)`, `entity_key`, `navigation(T, P, Target, Many, Site)`, `foreign_key`, `join_table`, `include_path(Fn, Root, Path, Site)`, `orm_read(Fn, T, Table, Site)`, `orm_write(Fn, T, Table, Site)`, `flush(Fn, Ctx, Site)` | `orm.convention_name`, `orm.key_by_convention`, `orm.include_unresolved`, `orm.entity_open`, `orm.flush_tracked`, `orm.table_mismatch` | NM-30 |
| 9 | SQL sinks: command text, command constructors, Dapper, raw-SQL APIs; constant folding; tables and procedures | `call`, `arg`, `assign`, `const_value`, `child`, `resolves`, `eval_string`, `sql_touch` (base rows of `plugins/sql/touch.sh`) | `common/sql.dl` (text to touches), `csharp/sql-ado.dl`, `csharp/sql-dapper.dl`, `csharp/sql-raw.dl` (which arguments are SQL) | `sql_text(Fn, Text, Mode, Site)`, `table_read(Fn, T, Site)`, `table_write(Fn, T, Site)`, `table_define(Fn, T, Site)`, `proc_call(Fn, P, Site)` | `sql.dynamic` (holes left), `sql.unparsed`, `sql.partial`, `sql.not_parsed`, `sql.text_unknown` | NM-30 |

| 6 | Mediator: request to handler by type argument; send and publish sites by the run-time type of the argument; notifications fan out; pipeline behaviours, pre- and post-processors and exception handlers wrapping each send (closed or open generic, applied when the request meets the behaviour's constraints, ordered by registration); exception handlers keyed by exception type; stream requests | `implements`, `type_ref_arg`, `type_param_constraint`, `implements_member`, `call`, `call_type_arg`, `arg`, `value_type`, `throw` | `csharp/mediator-binding.dl` over `common/registry.dl`, `common/pipeline.dl`, `common/role-calls.dl` (as built) | `registered`, `dispatches_to`, `wraps`, `next_of`, `on_error(Handler, Key, Exception, Site)`, `hop`, `role_call` (lowered to `calls`) | `registry.unmatched` (unhandled request), `registry.never_dispatched`, `registry.never_registered` (behaviour implemented, never registered), `registry.order_ambiguous`, `registry.constraint_unchecked`, `registry.key_unnarrowed`, `pipeline.error_unthrown` | NM-35, NM-29 |
| 7 | Message bus: consumers by consumer interface; publish, send and respond sites with the message type from the type argument, the run-time type of an object argument (ternary branches, object locals followed to their assignments) or a `Type` argument; delivery over bases and interfaces; identity override attribute; generic forwarders by fixed point; send endpoint addresses; consumers as entry points | `implements`, `type_ref_arg`, `call`, `call_type_arg`, `arg`, `value_type`, `assign`, `attribute`, `decl` | `csharp/bus-binding.dl` over `common/keyed.dl`, `common/registry.dl`, `common/value-types.dl` (as built) | `key_match`, `keyed_provides` and `keyed_consumes` (lowered to `provides`/`consumes msg:<urn>`), `keyed_address`, `entry_role` (consumer), `hop` (keyed), `registered` (consumers) | `keyed.unprovided` (a message no consumer takes), `keyed.unconsumed` (a consumer nothing publishes), `keyed.address_unevaluated`, `value-types.unnarrowed` (payload not concrete) | NM-29 |
| 8 | ORM: context and set inventory, `[Table]` and fluent `ToTable`, keys, navigations, `Include` paths, join tables, table-per-type, `SaveChanges` as flush; model configuration excluded from sinks | `member_type`, `type_ref_arg`, `attribute`, `call`, `arg`, `eval_string`; runtime rows (14b) | `csharp/orm-ef.dl` | `entity(T, Ctx)`, `table_of(T, Table, Source)`, `navigation(T, P, Target)`, `orm_read(Site, T)`, `orm_write(Site, T)`, `flush(Site)` | `orm.table_by_convention` (the CLR name, without a runtime row), `orm.include_unresolved` | NM-30 |
| 9 | SQL sinks: command text, command constructors, Dapper, raw-SQL APIs; constant folding; tables and procedures | `call`, `arg`, `assign`, `const_value`, `eval_string`, `sql_touch` | `common/sql.dl` (text to touches), `csharp/sql-ado.dl`, `csharp/sql-dapper.dl`, `csharp/sql-raw.dl` (which arguments are SQL) | `sql_text(Site, Text)`, `table_read(Fn, T, Site)`, `table_write(Fn, T, Site)`, `proc_call(Fn, P, Site)` | `sql.dynamic` (holes left), `sql.unparsed` | NM-30 |
| 10 | Web routes: controllers, attribute and conventional routes, areas, minimal APIs and groups, filters and their hooks, model-binding validation | `decl`, `inherits`, `attribute`, `modifier`, `call`, `arg`, `const_value`, `route_join`, `route_fill` | `csharp/aspnet-mvc.dl`, `csharp/aspnet-minimal.dl`, `csharp/aspnet-filters.dl` | `route(Handler, Verb, Path, Site)`, `filter_of(Action, Filter)`, `binds_model(Action, Type)` | `route.template_dynamic`, `route.handler_unresolved` | NM-27 |
| 11 | Logging and errors: log calls by level across logging libraries, catch sites, rethrows, silent catches | `call`, `arg`, `const_value`, `catch`, `catch_filter`, `throw`, `resolves`, `inside`, `hop`, `eval_string` | `common/log.dl`, `common/catches.dl`, `csharp/logging-binding.dl` (the logging members, levels and parameters, as role facts) | `log_call(Fn, Level, Member, Site)`, `log_exception`, `log_template`, `log_flush`, `catch_site`, `catch_logs`, `catch_logs_exception`, `catch_throws`, `catch_empty`, `catch_filtered`, `catch_swallows`, `silent_catch(Fn, Type, Site)` | `log.unknown_level`, `catches.exception_kept`, `catches.opaque_call` | NM-31 |

| 8 | ORM: context and set inventory, `[Table]` and fluent `ToTable`, keys, navigations, `Include` paths, join tables, table-per-type, `SaveChanges` as flush; model configuration excluded from sinks | `member_type`, `type_ref_arg`, `attribute`, `call`, `arg`, `eval_string`; runtime rows (14b) | `csharp/orm-ef.dl` | `entity(T, Ctx)`, `table_of(T, Table, Source)`, `navigation(T, P, Target)`, `orm_read(Site, T)`, `orm_write(Site, T)`, `flush(Site)` | `orm.table_by_convention` (the CLR name, without a runtime row), `orm.include_unresolved` | NM-30 |
| 9 | SQL sinks: command text, command constructors, Dapper, raw-SQL APIs; constant folding; tables and procedures | `call`, `arg`, `assign`, `const_value`, `eval_string`, `sql_touch` | `common/sql.dl` (text to touches), `csharp/sql-ado.dl`, `csharp/sql-dapper.dl`, `csharp/sql-raw.dl` (which arguments are SQL) | `sql_text(Site, Text)`, `table_read(Fn, T, Site)`, `table_write(Fn, T, Site)`, `proc_call(Fn, P, Site)` | `sql.dynamic` (holes left), `sql.unparsed` | NM-30 |
| 10 | Web routes: controllers, attribute and conventional routes, areas, minimal APIs and groups, configured handlers, filters and their hooks, model-binding validation | `decl`, `inherits`, `attribute`, `modifier`, `param`, `call`, `arg`, `assign`, `resolves`, `lambda`, `const_value`, XML elements; `route_join`, `route_fill`, `route_norm`, `segments`, `split_at` | `common/routes.dl`, `common/anon-fn.dl`, `common/pipeline.dl` (hosted wrappers); bindings `csharp/aspnet-mvc.dl`, `csharp/aspnet-minimal.dl`, `csharp/aspnet-filters.dl` | `route(Handler, Verb, Path, Site)` lowered to `provides`, `route_template`, `entry_role` "route", `wraps(Filter, Handler, Order)`, `hop` pipeline and callback, `binds_model(Handler, Type, Source)`, `validates(Type, Member, Attribute)`, `anon_fn`, `anon_call` | `route.template_dynamic`, `route.handler_unresolved`, `route.group_too_deep` | NM-27 |
| 11 | Logging and errors: log calls by level across logging libraries, catch sites, rethrows, silent catches | `call`, `receiver`, `catch`, `throw`, `inside` | `csharp/logging.dl` (a table of logging members and levels, as facts of the file), `common/catches.dl` | `log_call(Site, Fn, Level)`, `catch_logs(C)`, `catch_rethrows(C)`, `silent_catch(C)` | `log.unknown_level` | NM-31 |
| 12 | Branch guards on each call and sink | `guard`, `text` | `common/guards.dl` | `guarded(Fn, Alt, Cond, Polarity, Site)` | `guard.capped` (from the exporter) | NM-21, NM-25 |
| 13 | Entry points and bounded reachability to sinks across bus hops | everything above | `csharp/entry.dl`, `common/entry.dl`, `common/reach.dl` | `entry(E, Kind, Name, Site)`, `reaches(E, Fn, Depth, Bus, Site)` (Bus < 8), `reach_step`, `sink(E, Kind, Target, Fn, Site)` | `reach.truncated` | NM-25 |
| 14 | Project and configuration data: project and package references with versions, `Directory.Build.props`, `app.config`/`web.config`/`appsettings*.json` keys joined to the code that reads them | `manifest`, `call`, `arg`, `eval_string` | `common/setting.dl`, `csharp/config-dotnet.dl`, `csharp/msbuild.dl` (as built) | `setting`, `reads_setting(Fn, Key, Site)`, `unread_setting`, `package_ref`, `restored_package`, `project_property` | `setting.key_dynamic`, `setting.undeclared` | NM-26 |
| 14b | Runtime model oracle: an ORM's real mapping (pluralised names, implicit join tables) | `orm_entity`, `orm_column`, `orm_join`, `orm_join_column`, `orm_inherits`, `evidence` (base, from the oracle run; see "As built (NM-32)") | read by `csharp/orm-ef.dl` | `table_of` Source `runtime` | `orm.runtime_unavailable`, `orm.context_unconstructible`, `orm.model_failed`, `orm.manifest_token_unknown`, `orm.not_table` | NM-32 |
| 15 | Change impact between two snapshots: changed members, split into logic, signature and mechanical; entry points whose sinks moved, with the changes that explain them | `decl`, `decl_hash`, `decl_part`, `call`, `guard`, `param`, `member_type`, `modifier`, `attribute`, `lambda`; `entry`, `sink`, `reaches`, `hop` of both snapshots' derives | `common/impact.dl`, `csharp/impact-binding.dl` (comparison files, run by `noema-query impact`; as built) | `changed(M, Class)`, `callee_moved`, `entry_moved`, `sinks_moved(Kind, Name, SinkKind, Target, Side)`, `explains` | `impact.unpaired`, `impact.unexplained` | NM-34 |
| 16 | Parity gate: scenario checks, rule fixtures, load health, scenario oracles, two-store impact, capability checklist | the `.expected` fixtures; the `oracle` entries of `corpus/scenarios/dotnet-*.json`; `scripts/csharp-parity.json` | `scripts/csharp-parity.sh`, `scripts/csharp-impact.sh`, `corpus/tools/check_scenarios.py` (as built) | the checklist: each capability implemented, partial with its gap tasks, or missing | a drift, a frozen oracle row that moves, an uncovered fact or a missing capability fails | NM-33 |

The generic corpus that exercises every line is NM-23 (`corpus/dotnet`, extended; invented app, offline restore).

### What stays code, and why

| Code | Why it cannot be a rule |
|---|---|
| Loading, MSBuild evaluation, restore state (NM-20) | project evaluation is MSBuild's job; a rule copy would be wrong |
| Every resolver relation (NM-21) | overload resolution, inference, generic construction, constant folding and interface mapping are the compiler's work |
| `guard` | needs the control-flow graph |
| `eval_string`, `sql_touch`, `route_join`, `route_fill`, `display` | they build strings or parse a language, which bottom-up Datalog must not do |
| Parsing configuration files (NM-26) | parsing; these are layer-1 data dialects. As built, the parse is the grammar's and the data path `data_key`'s; the keys are rules |
| The runtime oracle (NM-32) | it runs the program's own built model under the sandbox |
| Pairing members across two snapshots (NM-34) | a diff over two stores; classification then reads `body` |

Everything else is rules: which base type makes a controller, which interface makes a consumer, which method name
writes, which logger member logs at which level.

### Sketches

Checked against `Noema/Query/Datalog/Syntax.lean`. `dispatches` covers interface calls, and the narrowing to a
constructed interface is the `type_ref_arg` join in `impl_of`:

```
% exports: dispatches, unknown_no_impl
% languages: csharp typescript
% task: NM-25
impl_of(M, I) :- implements_member(M, I).
impl_of(M, I) :- overrides(M, I).
impl_of(M, I) :- overrides(M, B), impl_of(B, I).
dispatches(Site, M) :- call(Site, _, I, _), impl_of(M, I), !modifier(M, "abstract").
unknown_no_impl(Site, I) :- call(Site, _, I, _), modifier(I, "abstract"), !dispatches(Site, _).
```

The consumer side of the bus, with no framework name in code:

```
% exports: consumes_msg
% languages: csharp
consumer_iface(D) :- decl(D, "type", "IConsumer", _, _), type_param(D, 0, _).
consumes_msg(C, Msg) :- implements(C, R), type_ref(R, D), consumer_iface(D), type_ref_arg(R, 0, Msg),
  !modifier(C, "abstract").
```

`consumer_iface` matches a library interface by its documentation id prefix in the real file. The sketch matches by
name only to stay short, and is not the rule.

## Retiring the C#-specific code

Each step runs old and new on the corpus and compares the rows one for one, as `plugins/query/examples.sh` compares
`callers-cents.dl` with the engine. A difference is settled, as a rule bug or a Lean bug, before the Lean path is
deleted.

| Code | Replaced by | Comparison | Key |
|---|---|---|---|
| `CsharpExport/Routes.lean` (minimal-API routes from layer-1 text) | `csharp/aspnet-minimal.dl` | done (NM-27): its 7 `calls` rows are among the `anon_call` rows, its 11 `provides` keys are derived, the 5 `PartsEndpoints` ones with the group prefix it missed; `Routes.lean` and `route-facts` are gone | NM-27 |
| The route branch of `CsharpExport/Query.lean` (the `Map...` invocation check, which cuts 70 characters where the prefix is 65 and is never reached) | deleted with the above | done (NM-21): it gave no rows | NM-27 |
| The `ffi:` branch of `Query.lean` (names the method rather than the entry point) | `csharp/ffi.dl`, over `attribute` rows of the import attributes (`EntryPoint` named argument, else the method name) | done (NM-25): the same three imports on Quarry | NM-21, NM-25 |
| Interface-implementor guessing by documentation-id suffix, then the virtual-dispatch unknown | `common/dispatch.dl` over `implements_member` | done (NM-21, NM-25): every one of the 27 sites of the old unknown has `dispatches` rows or a near miss | NM-25 |
| `CsharpExport/SqlLinks.lean` and the `text` record | `csharp/sql-*.dl` plus `sql_touch` (the parse pass of `plugins/sql/touch.sh`); the `text` record is kept for layer 3 (agreement) only | done (NM-30): its last output (12 links, 1 refusal) is reproduced by `table_read`/`table_write`; `noema-csharp sql` and the link step are gone | NM-30 |
| The exporter's corpus project list and SchemaGen special case | NM-20 loading; source generators run through the compilation's own generator drivers from the project's analyzer references | done (NM-20): any `.sln`, `.slnx` or `.csproj` loads; the generators run from the analyzer references. The layer-3 oracle still loads the SchemaGen assembly by name | NM-20 |

The layer-3 work (translation, agreement, coverage) is untouched. It reads the `body` operation records, which stay.

### As built (NM-32)

The oracle is plugin C# code in `plugins/csharp/oracle` (format and refusals in `plugins/csharp/FORMAT.md`, "Runtime
model oracle"). Choices taken, each open to the owner:

* **Relations.** The contract's single `runtime_model(Ctx, Kind, A, B)` is replaced by typed relations, because a join
  needs six columns and a column needs its table: `orm_entity(Ctx, ClrType, Table, Schema)`,
  `orm_column(Ctx, ClrType, Property, Table, Column, Nullable)`, `orm_join(Ctx, Table, EntityA, NavA, EntityB, NavB)`,
  `orm_join_column(Ctx, Table, Entity, Column)` and `orm_inherits(Ctx, ClrType, Base, Strategy)` (`tph`, `tpt`,
  `tpc`). A column row is the type's own: a property inherited into the base type's table is the base type's row.
* **Trust ledger.** There is no ledger object in the store yet. Each context the oracle read has an
  `evidence(Ctx, "oracle-run", SOURCE)` row (adapter, ORM assembly version, runtime), so a rule or a query can tell
  oracle rows from source rows; the oracle and the .NET Framework runtime are rows of the trusted base in
  `docs/SECURITY.md`.
* **Where it runs.** As a mode of the export tool (`--model`), not a second build: the exporter's loader builds the
  entry (with `CopyLocalLockFileAssemblies=true`) and passes the built projects to the oracle library. The oracle's
  adapters bind to the program's own ORM late, so no ORM version is pinned by the oracle.
* **Placing rows.** The oracle knows types, not places. `noema-csharp model-facts` keys each row at its subject's
  `decl` in the export: the mapped type, else the context.
* **EF6 needs no server, and no connection.** A context's constructor creates its connection, and inside the
  AppContainer even creating a SQL Server connection fails (its performance counters are refused). So the model is
  built as the context builds it, without the context: a `DbModelBuilder` of the context's version, its `DbSet`
  types registered, its own `OnModelCreating` run on an instance whose constructor never ran, and `Build` for the
  provider the configuration names with a fixed manifest token. What this leaves out: model set-up done in a
  context's constructor, and a context whose connection names another provider than the configuration's single one.
  It runs on the host's .NET Framework (the program's own runtime) in an application domain configured by the
  program's `Web.config`; the alternative, EF6 on .NET, needs a SQL client package the Depot does not ship.
* **Measured.** In the sandbox (`tool.dotnet-model-oracle` on the Depot): two runs give the same bytes, and the rows
  equal an unsandboxed run's. The exporter's build publishes the SDK's `Microsoft.CodeAnalysis.CSharp.dll`, which in
  SDK 10.0.403 is 19 MB, over the tools' 16 MB output cap; that is not this task's change (the check raised the cap
  in its local tool objects only).

On the Depot the oracle's rows equal `corpus/dotnet-depot/expected/depot-context.create.sql` table for table and
column for column: the convention-named join table `PartWorkOrder (PartsId, WorkOrdersId)`,
`technician_certifications (CertificationsId, TechniciansId)`, TPT `powered_tools`/`hand_tools` keyed by `Id`, and
`work_orders.TechnicianId` the only nullable column. The EF6 context gives `counter_items`, `loanable_tools` and
`consumables` (TPT), `members`, `skills`, `loans` and the join table `member_skills (MemberId, SkillId)`, as the ORM
scenario states.

## Owner decisions (2026-12-15, NM-19)

All seven questions raised with this design were decided as recommended:

| # | Question | Decision |
|---|---|---|
| 1 | How resolver rows are stored | `row` lines in the existing fact files, committed as `q.Row` objects per relation and file |
| 2 | Rule set and snapshot id | the rule set's id is kept beside the snapshot id; `derive` stamps each derived row with it |
| 3 | Heuristic matches | precise rules give facts; a heuristic match (a table named after its class, a `*Repository<T>` shape, a literal that only looks like SQL) gives an `unknown` row with the hint, never a fact or a confidence grade |
| 4 | String-building built-ins | `eval_string`, `route_join`, `route_fill` and `display` are allowed in non-recursive strata only, and the evaluator checks it |
| 5 | Running the program's own code for the ORM oracle (NM-32) | allowed, opt-in per ingest, sandboxed (`execWork`), recorded in the trust ledger |
| 6 | .NET Framework projects | the reference-assembly and web-targets packages are staged as pinned toolchain objects under the SDK's MSBuild; no Visual Studio install is required |
| 7 | Where guards come from | the exporter, from Roslyn's control-flow graph |

## Owner decisions on the NM-22 open points (2026-12-15)

| Point | Decision |
|---|---|
| Exported heads wider than `(Src, [Dst,] Site)` | allowed at any arity, `Site` last, stored as typed derived row relations (`q.Rows`); a rule may also lower a wide head to the edge vocabulary so the existing queries answer from it (NM-37; built as `q.DRows`, see "As built (NM-37)") |
| SQL text to touches (`sql_touch`) | two passes: `derive` yields the candidate SQL texts, the shell parses them with the pinned SQL tooling of `plugins/sql`, and the resulting `sql_touch` rows feed a second pass (NM-30) |
| Folding `string.Concat`, `string.Format` and the like in `eval_string` | a rule file declares the concatenating and formatting members as facts and `eval_string` reads them; no member names in the evaluator (NM-37) |
| `q.Rows` as the row-object type; the other choices listed under "As built (NM-22)" | accepted |

### As built (NM-31)

`rules/common/log.dl`, `rules/common/catches.dl` and the binding `rules/csharp/logging-binding.dl`, each with its
`.expected`, on the NM-35 fixture store. Choices taken, each open to the owner:

* **Files.** The log-call matching is a shared file of its own, `common/log.dl`, not part of `catches.dl`: an unknown's
  reason is `<file stem>.<name>`, so `log.unknown_level` needs a file named `log.dl`, and any language's logging binding
  fills the same roles. The binding file holds role facts only (members, levels, level enums, exception and template
  parameters, flush members) and the two catch syntax roles (`catch_body`, `catch_trivia`), kept there rather than in
  `syntax-roles.dl` to stay clear of the parallel tasks' files.
* **Heads.** The catalogue's `log_call(Site, Fn, Level)` is `log_call(Fn, Level, Member, Site)`, site last, lowered to
  `effect Fn log:<level>`. `reach.dl` gains `sink_edge("effect")`, so `noema-query reach` lists every reached log call.
  The exception argument (`log_exception(Fn, Arg, Site)`), the template (`log_template(Fn, Template, Site)`, by
  `eval_string`) and `log_flush(Fn, Member, Site)` (`CloseAndFlush`, which logs nothing) are separate heads.
* **Levels** are one vocabulary for every library: trace, debug, information, warning, error, critical (Serilog
  `Verbose` is trace, `Fatal` critical; log4net `Fatal` critical). A level argument is read from its `const_value`
  (an enum constant is its number) through `level_value`; anything else is `log.unknown_level`.
* **The exception passed** is the argument bound to the parameter a binding names (`exception` in all three
  libraries), not any argument typed as an exception: the library exception types have no `inherits` rows.
* **Catches.** A catch logs when a log call lies in it or a call in it reaches one within `max_log_hops` (3) hops,
  keyed hops not followed (a message or route delivery is not the catch's own handling). Its throws are those of the
  innermost catch holding them: `rethrow` (`throw;`), `wrap` (a created exception takes the caught variable as an
  argument) or `replace`. The catalogue's `catch_rethrows` is `catch_throws(Fn, How, Throw, Site)`. A catch that throws
  nothing swallows; with no log it is silent, unless the caught exception is read in it (other than by a log call) or
  it calls through a delegate: those are `catches.exception_kept` and `catches.opaque_call`, never `silent_catch`
  (decision 3). `silent_catch(Fn, Type, Site)` is the query the acceptance criterion asks for.
* **Rows** on the fixture store: `log_call` 44 (and 44 lowered effects), `log_exception` 12, `log_template` 44,
  `log_flush` 2; `catch_site` 16, `catch_logs` 9 (all direct), `catch_logs_exception` 9, `catch_throws` 6 (5 rethrow,
  1 wrap), `catch_empty` 3, `catch_filtered` 0, `catch_swallows` 10, `silent_catch` 5; unknowns `catches.exception_kept`
  1, `log.unknown_level` 0. Every expectation of `dotnet-depot-logging-errors` is a row, the twelve
  `notified {Notification}` templates included; the mediator's exception handler for `CloseWorkOrder` is a `registry`
  row (NM-35), not a catch. Beyond the scenario's files, `JobRelay.RunAllAsync` and Quarry's
  `MaintenanceRunner.ResolveRule` are silent and empty, and `ContinueOnErrorPublisher.Publish`, which collects the
  exception and throws an `AggregateException` after its loop, is `catches.exception_kept`.
* **Shared fixture.** `reach.expected` gains four `sink` rows (`effect log:...` of the two top-level programs). Bus
  consumers are not entries yet, so their log calls are not sinks of any entry.

### As built (NM-28)

`rules/common/di.dl` (new) does dependency injection over `registry.dl`'s `registered` rows; `rules/csharp/di-binding.dl`
binds Microsoft DI and Autofac to it and to `registry.dl`. Choices taken, each open to the owner:

* **Shared file, not two bindings.** The catalogue named `di-microsoft.dl` and `di-autofac.dl`; one binding file holds
  both (NM-35 had started it), and everything that is not a member's role is in `common/di.dl`: lifetimes, activation,
  keys, matching a service to registrations, last-wins and sequences, constructor injection, captives and the
  unknowns. Its roles: `lifetime_role`, `resolve_role`, `resolve_key_role`, `reg_key_role`, `param_key_role`,
  `inject_wrap_role` and `copy_role`.
* **A container is a registry root** (NM-35). Resolution at a call is served by the roots whose registrations share
  the call's build unit; a constructor parameter is served by the root that built the type. Every registry that
  registers by type is taken to build and inject, so the worker's job relay counts as one; its runners have no
  constructor parameters.
* **Lifetimes.** The registering member gives the default (`AddScoped`, `RegisterInstance` singleton, Autofac
  registrations per dependency, `RegisterApiControllers` per request, `AddDbContext` scoped), a chained lifetime call
  that is not itself a registration overrides it. Autofac's `InstancePerRequest` and matching-scope lifetimes are
  read as `scoped`. `binds` holds only registrations with a lifetime, so the mediator scan's own registrations
  (MediatR binds no lifetime) are not rows, though they are resolved and injected like the rest.
* **Activation.** A registration whose implementation comes from a lambda is a factory: resolving it is a registry hop
  to the constructor the lambda's returned creation calls, and its parameters are the lambda's, not injected. An
  instance registration builds nothing. Every other registration builds its type: a `built_by(F, T, Site)` row (a
  role `liveness.dl` reads as a creation, so initialisers, static constructors and library callbacks follow) and a
  registry hop to its only instance constructor, whose parameters are resolved in the same container. A type with
  more than one constructor is `di.ctor_ambiguous` and is not injected.
* **Who asks.** A resolution call (`resolve_role`), a parameter of a type being built, and any registry, pipeline or
  keyed hop into a non-constructor member of a registered type (a dispatched handler, a wrapper, later a consumer or
  controller once NM-27 and NM-29 give such hops). The hop's source is the function that has the type built.
* **Matching.** A service matches registrations of its definition: unkeyed and non-generic by definition, a closed
  generic by its exact type use (the registration's service or an implemented interface), an open registration when
  each argument meets the constraint of the implementation's type parameter it fills (repository types only), a
  keyed contract by its key argument. Service keys (`AddKeyed*`, `Keyed`, `Named`, keyed getters,
  `[FromKeyedServices]`, `[KeyFilter]`) are compared as constants; an unkeyed registration serves only an unkeyed
  resolution. One service takes the last matching registration in the root's order; `IEnumerable<T>`
  (`inject_wrap_role`) and `GetServices` take every one.
* **Unknowns.** `di.never_resolved`: a registration with a lifetime that no resolution, injection or dispatch takes
  (a registration shadowed by a later one included). `di.unregistered`: a repository service a resolution or a
  built type's parameter asks for with no registration; library services (loggers, buses, options) are not
  reported, as the library's own registration calls are not expanded. `di.factory_opaque`: a factory lambda whose
  returned type is not narrowed. `di.resolve_untyped`: a resolution by a `Type` that is not a constant.
  `di.populated_late`: a registration on a collection after it was copied into a container (`copy_role`, Autofac's
  `Populate`). Captive dependencies are `captive(Singleton, Scoped, Site)` rows, a finding rather than an unknown.
* **registry.dl additions** (appended, so no existing rule moved): `exclude_role` (Autofac `Except`),
  `skip_iface_role` (`AsImplementedInterfaces` leaves out `IDisposable` and `IAsyncDisposable`), a `chain` scan as
  itself or under a spec service, module callbacks by instance (`asks_type` for `callback_role`), specs up to index
  3 or 4, and `registry.scan_unresolved` for a scan whose assembly the rules cannot name. On the fixture store
  `registry.dl` derives the same 177 rows.
* **MVC's service filter** (`Filters.AddService<T>`) is bound as a resolution: it is the container that builds the
  filter, so its hooks are live.

On the fixture store (the NM-35 recipe on integration after NM-38): 31 `binds` rows, every Microsoft DI and Autofac
registration of `dotnet-depot-di-registrations` with its lifetime; 47 registry hops to constructors; 16
`di.never_resolved` (among them `IQuoteFormatter`, and the services only controllers or bus consumers take, which no
binding builds yet) and one `di.resolve_untyped` (the legacy MVC resolver's `Resolve(type)`). `liveness.dl` builds 61
more types and `dead_override` falls from 19 to 16 (the EF context's `OnModelCreating` and the audit filter's two
hooks); the worker's `Main` reaches `DepotDispatcher`'s constructor and the outbox's initialiser, the web program the
audit filter's hooks. `IEnumerable<INotifier>` in `RepairEscalatedConsumer` and captives were checked with a scratch
binding that registers the consumer and gives it a keyed hop: both notifiers are injected, and a singleton mediator
scan makes `ScheduleRepairHandler` hold the scoped `RepairScheduler`. No captive and no `di.unregistered` row is on
the corpus.

### As built (NM-30)

**SQL.** `rules/common/sql.dl` is the matching; three binding files name the roles. `sql_member(Id, Param, Mode)`
says which argument of a call is SQL (`text`, `params` for interpolated strings, whose holes are parameters),
`sql_setter` a property whose assignment sets a command's text, `sql_proc_arg` and `sql_proc_setter` the argument or
property whose constant marks the text as a procedure name (`CommandType.StoredProcedure` folds to `4`). A setter is
matched to the command it sets through the receiver of the assignment and the creation the holder was assigned
from, so `new SqlCommand { CommandText = ..., CommandType = ... }` and `cmd.CommandType = ...` both count.
`sql_text(Fn, Text, Mode, Site)` is the folded text; `table_read`, `table_write`, `table_define` (DDL) and
`proc_call` come from `sql_touch` and lower to `reads`/`writes`/`defines Fn sql.table:<name>` and
`calls Fn sql.proc:<name>`, which `reach.dl` already counts as sinks.

**Two passes.** `sql_touch(Text, Kind, Name)` is no longer a refused built-in: it is a base relation in the schema
(`Relations.lean`) whose rows `plugins/sql/touch.sh DB REPO [DERIVE-ARGS]` commits between two derives. The script
derives, reads `sql_text` with the new `noema-query rows REL` command, parses each distinct text once with the
pinned grammar (`nsyn-export tree --grammar sql`, tree-sitter-sequel 0.3.13), and writes rows: `read`, `write`,
`define`, `proc`, `statement` (the statement kind), `error` (a partial parse, Name the count) or `unparsed`. All
programs run in the sandbox. Grammar gaps handled in the script, not the rules: `EXEC`/`EXECUTE` by its first two
words; `$name` read as `@name`; holes become a placeholder name and come back as `{}`; CTE names, `#temp` and `@table`
variables are not tables.

**Unknowns.** `sql.dynamic` (holes left; the hint names what the known part touches, for example
`read parts in: SELECT PartNumber FROM parts ORDER BY {}`), `sql.partial`, `sql.unparsed`, `sql.not_parsed` (the
first pass, before the parse), `sql.text_unknown` (no fold).

**ORM.** `rules/common/orm.dl` holds the matching and the order of the table sources: a runtime oracle row
(`orm_entity`, `orm_join`, NM-32) wins, then a fluent `ToTable`, then `[Table]`; with none the name is
`orm.convention_name`, as is an unnamed join table (owner decision 3). A fluent or attribute name that disagrees
with the runtime row is `orm.table_mismatch`. `rules/csharp/orm-ef.dl` binds EF Core and EF6: context bases, set
types, `Set<T>`, `Entity<T>`, `ToTable`, `[Table]`, `[Key]`, `HasKey`, the TPT/TPC/TPH strategy calls,
`HasOne`/`HasMany`/`HasRequired`/`HasOptional` then `HasForeignKey`, `UsingEntity(name)`, EF6 `Map(m => m.ToTable)`,
the set writes (`Add`, `Remove`, `Update` and their range forms), `SaveChanges*`, `Include` (lambda and string path),
`ThenInclude`, and `OnModelCreating` / `IEntityTypeConfiguration<T>.Configure` as configuration. A use of a set reads
its type's tables (its own, its bases' unless TPC, and its derived types'); a use that is the receiver of a write
role writes its own and its bases' tables; an include reads the target's tables and the join table of a
many-to-many step. `flush` rows have no table: a member that reads and then flushes gets `orm.flush_tracked` per
table it read. Other unknowns: `orm.key_by_convention`, `orm.include_unresolved`, `orm.entity_open` (`Set<T>` with
`T` a type parameter, as in `EfRepository<T>`).

**Retirement.** `noema-csharp sql` and the link step of `SqlLinks.lean` are gone. Its last output on Quarry (12
links, 1 refusal) is reproduced row for row by `table_read`/`table_write`; the refusal, `UtilizationReport`, now
folds and reads `reservations` and `tools`; the 4 Depot refusals ("no table in the schema") are rows. `TextRec`,
`decodeText`, `tokens` and `refsOf` stay for layer 3.

**Fixtures.** `rules/common/sql.expected` and `orm.expected` are of a store with both corpora, the oracle's model
rows (`noema-csharp model-facts`) and one run of `touch.sh`; without the model rows `table_of` falls back to
fluent and attribute names and `PartWorkOrder` becomes `orm.convention_name`. `rules/common/reach.expected` gains
16 sink rows (SQL tables reached from the two `Main` entries) and is left for its owner to regenerate. A
fixture line now writes a line break inside a column as `\n` or `\r` (`Derive.fixtureLines`): multi-line SQL texts
would otherwise split a row over several lines and be rewritten by the repository's end-of-line rule.

**Open.** The injection path from a route value to a dynamic text is not a row here. Indexes, required/optional,
cascade and join-table columns are not modelled. Controller actions are not entries yet, so most ORM sinks are
reached only once routing lands.

## As built (NM-27)

Web routes are rules over shared logic. `rules/common/routes.dl` holds every matching, joining and filling step;
the framework files bind roles only: `csharp/aspnet-mvc.dl` (ASP.NET Core MVC and Web API, Web API 2, MVC 5, IIS
handlers in `Web.config`, model binding), `csharp/aspnet-minimal.dl` (map, group and pass-through calls) and
`csharp/aspnet-filters.dl` (filter contracts, global registrations, endpoint filters, next delegates).

- `route(Handler, Verb, Path, Site)` is lowered to `provides Handler http:VERB /path`. `Path` is in the compared form
  (`route_norm`: leading `/`, no empty or `~` segments, every parameter `{}`), because the engine links `consumes` to
  `provides` by equal strings; the raw template and the route name are in `route_template`. Verb `*` is any verb
  (MVC conventional routes without a verb attribute). Controller and action names keep their declared case.
- Attribute routes: class prefixes (`[Route]`, `[RoutePrefix]`), `~/` overrides, `[controller]`, `[action]`, `[area]`
  tokens, verb attributes with or without templates, `AcceptVerbs` (positional verbs, named `Route`), `[NonAction]`.
- Conventional tables (`MapControllerRoute`, `MapAreaControllerRoute`, `MapHttpRoute`, `MapRoute`, an area
  registration's `MapRoute`): the template is cut into segments; defaults come from the anonymous object's member
  assignments, optional segments from `UrlParameter.Optional`/`RouteParameter.Optional` and `{x?}`. A table is matched
  to the holders of its family in the same build unit (`site_unit`/`sym_unit` of registry.dl), by area: a table with an
  area argument serves that area, `{area}` serves every holder with an area attribute, any other table only
  holders without one; an area registration's table serves the holders in its namespace. Each action fills
  `{controller}`, `{action}` and `{area}`; every trailing run of segments that is optional or defaulted (and, for
  Web API, a parameter the action has no parameter for) may be left off, so `/`, `/Home`, `/Home/Index` and
  `/Home/Index/{}` are all routes of `HomeController.Index`. Web API verbs come from the attribute, else the name prefix.
- Minimal APIs: a `Map{Get,Post,...}` call's handler is a method group (`resolves`) or a lambda, which becomes the
  function `lambda:<node>` (`common/anon-fn.dl`, with `anon_call` lowered to `calls` and the lambda's own hops). The
  builder is followed through locals, `MapGroup` and pass-through calls (`AddEndpointFilter`); prefixes join over at
  most four nested groups (string building may not recurse), deeper ones are `unknown_group_too_deep`.
- Configured handlers: an `<add path verb type>` element in a `handlers` element routes to the method of the named type
  that implements `IHttpHandler.ProcessRequest` (`GET /queue.ashx` in the Kiosk).
- Each route is an entry point (`entry_role(H, "route", "VERB /path", Site)`); `entry.dl` accepts `lambda:` functions.
  The query engine treats `lambda:` like `route:` and `file:` as a pseudo source, so callers continue through it.
- Filters (`pipeline.dl`, hosted wrappers): routes.dl hands over `hosted_role(Handler, Family, Holder, Site)`,
  `hosted_group` and `hosted_builder`; global registrations (type argument of `AddService<T>`, run-time type of an
  `Add(new T())` argument through `asks_type`) attach to every handler of the family in the unit, filter attributes on
  a holder or an action attach to it, group endpoint-filter lambdas to every endpoint under the group. `wraps` orders
  them global, holder, handler, group; `hop pipeline` runs from the handler to each hook and from a hook's
  next-delegate call back to the handler.
- Model binding: `binds_model` for a routed action's class parameter with its source, `validates` for the checked
  property attributes, and `hop callback` from the action to `IValidatableObject.Validate`.
- New built-ins: `strip_suffix`, `split_at`, `route_norm`; `route_fill` also replaces `{name:constraint}`,
  `{name=default}` and `{name?}`.

On the Depot every route of `dotnet-depot-web-routes` and `dotnet-depot-web-routes-legacy` is derived, with the
filters and validation those scenarios name; `reach "POST /work-orders"` walks from `WorkOrdersController.Open`
through the global audit filter, `OpenWorkOrderForm.Validate` and the MediatR send into the behaviours, the
pre-processor, `OpenWorkOrderHandler` and the notification handlers.

`CsharpExport/Routes.lean` and `noema-csharp route-facts` are gone. Against its output on Quarry: its 7 `calls` rows
are among the 15 `anon_call` rows (the other 8 are property reads in the `/quote` lambda and the three `/api/parts`
lambdas it had no rows for); its 11 `provides` rows have the same `http:` keys for the 6 Quarry.Service routes and the
Depot `/health`, and its 5 `PartsEndpoints` rows (`/{}`, `/stock/{}`, `/`, `/`, `/check`, the group prefix missing)
are now `/api/parts/{}`, `/api/parts/stock/{}`, `/api/parts`, `/api/parts/shortages`, `/api/parts/shortages/check`.
The provider is the lambda (`lambda:<node>`) or the method, not `route:VERB /path`. `scripts/quarry-store.sh` runs
`noema-query derive` after committing the facts.

Not done: MVC 5 attribute routes and Razor Pages; route constraints are not checked; `liveness.dead_override` is still
reported for `OpenWorkOrderForm.Validate` (model binding does not count as construction in liveness.dl).

### As built (NM-29)

The mediator binding is finished and the message bus is a binding file, `rules/csharp/bus-binding.dl` (MassTransit 8),
over generic additions to `common/keyed.dl`, `common/registry.dl`, `common/pipeline.dl` and `common/value-types.dl`, and
one new shared file, `common/role-calls.dl`. On the fixture store (the NM-35 store with the NM-38 ids) the bus rows
agree with every expectation of `dotnet-depot-bus-consumers` except the queue name of the one send (below); the MediatR
rows are unchanged from NM-35, so they still agree with `expected/mediator-*.txt`. Choices taken, each open to the owner:

* **Message identity is the wire URN.** `urn:message:<namespace>:<name>` (`key_identity_form`), or the `[MessageUrn]`
  value with `urn:` (`useDefaultPrefix: false`) or `urn:message:` before it (`key_identity_prefix`). The namespace is the
  type's display name without `.<name>`, which needed one built-in: `strip_suffix(S, Suffix, Rest)` (the evaluator,
  `Noema/Query/Datalog/Eval.lean`; not a string constructor, so allowed in recursion). Nested and generic message types
  fall back to the display name, which is not MassTransit's form for them.
* **Delivery is keyed, not registered.** A publish, send or respond site names the identity of its message type and of
  each repository base class and interface of it (`key_supertypes`), and a consumer's `Consume` takes the identity of
  its `IConsumer<T>` argument (`key_member_provider`); `key_match` joins them across processes, so the Web program's
  publish reaches the worker's consumers. The hop is "keyed" and counts toward the bus bound. Whether the consumer is
  registered in the receiving process is not a condition of delivery; consumer registrations are `registered` rows of
  their own (`AddConsumers` with its predicate as a scan filter, `AddConsumer<T>`, each consumer as itself).
* **Message type at a site.** A generic overload takes its type argument; a type argument that is a type parameter of
  the calling method takes every type argument the method's own callers pass, to a fixed point
  (`value-types.dl`'s `run_targ`), which is how `Forward<T>` publishes `InventoryCounted` and `RepairCancelled`. An
  `object` overload takes the run-time types of its argument (`may_be`), a `Type` overload the `typeof` constant.
* **Lowering.** Every name a site publishes is a `provides P msg:<urn>` edge, the message's own and its bases' and
  interfaces' (MassTransit publishes to each), and every consumer a `consumes C msg:<urn>` edge, through two declared
  heads `keyed_provides` and `keyed_consumes` that any key space may lower with `key_lower`. `reach` lists them as sinks.
* **Consumers are entry points.** `keyed.dl` exports `entry_role` (same schema as `csharp/entry.dl`) for each member
  provider of a key space bound with `key_entry`; the name is the identity it consumes.
* **Send endpoints.** `keyed_address(Fn, Key, Address, Site)` gives the address a send's endpoint was obtained for
  (`GetSendEndpoint`, a `Uri` made from a string folded as that string). The Depot's address is `queue:{}`: its hole
  is `WorkerSettings.ReorderQueue`, a property assigned from the setting `Depot.ReorderQueue`, and no rule yet joins a
  member's value to the setting it is assigned from. It is `keyed.address_unevaluated`, and the consumer endpoint's
  name (`e.Name = settings.ReorderQueue`) is not read, so a send is delivered by identity like a publish.
* **Unknowns.** A site whose message no consumer takes under any of its names is `keyed.unprovided`
  (`InventoryCounted`); a consumer no site reaches is `keyed.unconsumed` (`ToolRetiredConsumer`). A signal topic keeps
  its NM-35 unknowns.
* **Exception handlers by exception type.** `error_key_role(Contract, ArgIndex)` names the exception type argument;
  `on_error(Handler, Key, Exception, Site)` gives it per send (`CloseWorkOrderMissingHandler` for `CloseWorkOrder` and
  `InvalidOperationException`, as the oracle has it). Which exception escapes is decided at run time, so the hop stays;
  when no throw in the repository code the chain reaches (over every hop except those at a keyed site, which run in another process) is of that type or a subtype,
  the handler runs only on a library exception and is `pipeline.error_unthrown` (the Depot's one handler is: no
  repository code of the close chain throws). Handlers are not ordered by the specificity of the thrown type.
* **Calls rows.** `common/role-calls.dl` lowers every "registry" and "pipeline" hop to `calls` (`role_call`), so a send
  is a `calls` edge to its outermost repository wrapper and its handler, and each wrapper's `next` a `calls` edge to the
  next wrapper or the handler, and a container build (`di.dl`) a `calls` edge to the constructor, except at a keyed site;
  `callers` and `effects` read them.
* **Registry additions.** A scan's own predicate argument filters it (`AddConsumers(filter, assembly)`); `asm_role`
  "receiver" reads `typeof(X).Assembly`; `registry.never_registered` names a concrete type implementing a dispatched contract
  that nothing registers (`CachingBehavior<,>`, and the worker's `ArchiveRunner`, as the job-relay scenario says).
* **Consumers and DI.** Each consumer is a `registered` row of its process's container, so `di.dl` (NM-28) builds it
  when a keyed hop runs its `Consume` and injects its constructor: `IEnumerable<INotifier>` in `RepairEscalatedConsumer`
  is built from both notifiers (`built` rows); `PagerNotifier` declares no constructor, so it has no constructor hop.
* **Stream requests and the rest of MediatR.** `CreateStream` (generic and `object`) dispatches to the one
  `IStreamRequestHandler<,>` of the request's run-time type, wrapped by `IStreamPipelineBehavior<,>` registrations
  (`AddStreamBehavior`, `AddOpenStreamBehavior`, phase 45, after the request behaviors), and the scan registers stream
  handlers; `AddBehavior(Type, Type)` is bound. `Send(object)` was already bound by NM-35. The Depot has no stream
  request, so these rows are bound but not exercised by a fixture.
* **Rows on the fixture store.** `keyed.dl` 83 (5 before), `registry.dl` 185 (177), `pipeline.dl` 65 (63),
  `value-types.dl` 27 (25), `role-calls.dl` 204. Fixtures of other files that change only because of the new hops and
  entries were not rewritten: `common/entry.expected` (+6 consumer entries), `common/di.expected` (consumer constructors
  built through the scanned registrations, so the three `di.never_resolved` of the worker go), `common/liveness.expected` (5 fewer
  `dead_override`: the reached consumers; built rows of the consumers and their services), `common/reach.expected`.
* **Not modelled.** Consumer definitions (`ConsumerDefinition<T>`) beyond `AddConsumer<T, TDefinition>`, endpoint
  names and the queue a send reaches, request/response clients, sagas and routing slips, a consumer type implementing
  `IConsumer<T>` for two messages (each `Consume` takes both identities), and a consumer whose `Consume` is inherited
  from an abstract base.

### As built (NM-34)

Change impact is a comparison program, `rules/common/impact.dl` with the binding `rules/csharp/impact-binding.dl`, run by
`noema-query impact` over two snapshots (`Noema.Query.Impact`, `NoemaShell.QuerySource.impact`). Choices taken, each
open to the owner:

* **Two snapshots in one program.** A snapshot is a revision of the store, named by number or branch
  (`branch.create` names the base). `noema-query --db DB impact --base REV --head REV` loads both and gives the program
  every base relation and every declared head of each snapshot's last derive under its side's prefix: `base_decl`,
  `head_call`, `base_sink`, `head_reaches`. No relation gains a snapshot column and the evaluator is unchanged; a prefixed
  relation is only a renamed base relation. A file whose header says `% compare: base head` is a comparison file:
  `derive` leaves it out, and `impact` loads every such file as one program (`% exports:` names its answer, `% roles:`
  lets a binding add to a shared relation, as for `derive`). The rows are printed one per line,
  `relation<TAB>columns`, an `unknown_x(Src, Hint)` as `unknown<TAB>impact.x<TAB>Src<TAB>Hint`; `--check` and
  `--write-expected` use the file's `.expected`. Built-ins that read base relations themselves (`eval_string`, `inside`)
  see neither side.
* **Two stores, for now.** The store refuses a changed layer-1 file or construct that the transaction does not
  authorize, and `noema-syntax commit` and `noema-csharp l2` on integration authorize none, so the second snapshot of a
  repository cannot yet be committed over the first. `--base-db` and `--head-db` take each side from a store of its own;
  once an incremental ingest commits the changed files (NM-3, NM-7), both sides are revisions of one store with no change
  here.
* **What code adds.** Pairing is by id (NM-38 ids name the same symbol in both snapshots), so the rules pair. Code adds
  two base relations every program may read (`Noema.Query.Datalog.declHashes`): `decl_hash(Sym, Tokens, Text)`, the
  SHA-256 of a `decl` row's node tokens (layout and comments left out) and of its exact bytes, and
  `decl_part(Sym, Index, Kind, Tokens)`, the token hash of each syntax child (comments left out) with its kind.
* **Classes.** Members (`method ctor property field event indexer operator`) are `added`, `deleted`, `logic` (a body
  part's tokens differ, the callee set `(target, kind)` differs, or the count of guard conditions on the calls to a
  target differs), `signature` (only the signature: `param`, `member_type`, `modifier`, `attribute`, `type_param` rows,
  or a child that is not the body) or `mechanical` (the text differs and the tokens do not: layout, comments). A
  declaration with no body part (an enum member, an abstract member) is `logic` when its tokens change and its signature
  rows do not. The binding names the body children: `block`, `arrow_expression_clause`, `accessor_list`,
  `constructor_initializer`, and every child after an initialiser's `=` (`body_after`). `callee_moved(M, Target, Kind,
  Side)` says which calls moved.
* **Entries and sinks.** Entry points are paired by kind, name and function, or by kind and name alone when each side
  has one (a lambda's function `lambda:<node>` names a node index, which an edit above it moves). `sinks_moved(Kind,
  Name, SinkKind, Target, Side)` is a `(kind, target)` of `sink` one side of a pair has and the other lacks, gained or
  lost; `entry_moved` is an entry only one side has. `explains(Kind, Name, SinkKind, Target, M)` names each changed
  member (not mechanical) on the way: from the sink's function back over `hop` rows of functions the entry `reaches`,
  a `lambda:` function to the member it is written in (`lambda` Owner) and a local function to its container.
* **Unknowns.** `impact.unpaired`: a deleted and an added member of one container, kind and name (a parameter type
  change moves the documentation id, so the two may be one member: that is a guess, decision 3, and they stay deleted
  and added), and an entry several functions share by kind and name whose function has no same-id counterpart.
  `impact.unexplained`: a moved sink no changed member explains (a configuration file, the SQL pass, a rule change).
* **Fixture.** `rules/common/impact.expected` is the output of the oracle scenario: the base store is the NM-35 recipe on
  integration (layer 1, `noema-csharp l2` and `facts` of both corpora, `derive` with `plugins/sql/touch.sh`), the head
  store the same with `corpus/dotnet-depot/changes/shortages-join-work-orders.patch` applied before layer 1 and the Depot
  export. It is checked with `impact --base main --base-db BASE --head main --head-db HEAD --check`; `derive --check`
  does not read it.

**Scenario** (`dotnet-depot-change-impact`). The one changed member is `StockReports.BelowReorderLevel`, `logic` (its
block's tokens; callees and guards are the same); no other member of either corpus is reported. Every moved sink is
`reads sql.table:PartWorkOrder` gained, each explained by `BelowReorderLevel`; `parts` is read on both sides. It moves for
`GET /api/parts/shortages`, `POST /api/parts/shortages/check` and the conventional routes of `Home/Shortages`
(`* /Home/Shortages`, `* /Home/Shortages/{}`), as the scenario states, and for four entries it does not list:
`GET /api/parts/{}`, `GET /api/parts/stock/{}`, `POST /api/parts` and the Web program's `Main`. Those four reach
`BelowReorderLevel` in the reach rows of both snapshots: the parts group's endpoint filter is a lambda whose `next` hop
(`pipeline.dl`, NM-27) goes to every handler of the group, so each group route reaches `CheckShortages`; and the
top-level program reaches the endpoint lambdas. The comparison reports what `reach` derives; narrowing a filter's
`next` to the route it wraps belongs to `pipeline.dl`. No `POST /work-orders`, admin, stock-admin, legacy or worker entry
moves. The same two stores with `--base`/`--head` swapped give the same rows with `lost`; one snapshot against itself
gives no row.

A second head store with two more edits to the same file (a comment and a reflow inside `OverdueAsync`, an
`[Obsolete]` attribute on `PurgeAudit`) gives `OverdueAsync` `mechanical` and `PurgeAudit` `signature` beside
`BelowReorderLevel` `logic`, and the same moved sinks.

### As built (NM-39)

The integration pass over the framework bindings (NM-26 to NM-31), which were built on separate stores.

* **One fixture store.** `scripts/csharp-fixture-store.sh OUT [--exports DIR] [--check | --write-expected]` builds
  the store every `rules/**/*.expected` is derived on: layer 1 of `corpus/` with the XML grammar, the sandboxed C#
  exports of Quarry and the Depot and the Depot's model oracle (`export-quarry.sh`, `run-export.py --model-oracle`,
  with `NUPKG_DIR`, `SDK_VERSION`, `RUNTIME_VERSION`), the constructs, facts, resolver rows and model rows committed
  once, then the two derives around the SQL parse (`plugins/sql/touch.sh`). `touch.sh` now fails when its second
  derive fails or reports a drift, and grants `rules/` writable only for `--write-expected`. Three runs (two with
  `--exports`, one from the sources) give the same digest.
* **The 125 refused rows** of NM-29's store came from an exporter built before the XML grammar: layer 1 had no
  `.csproj` trees, so every restore-inventory row keyed by a project file was refused ("not a file of layer 1"). With
  the rebuilt `nsyn-export` the commit refuses 0 rows. The script checks the grammar first.
* **The tool output cap** is per output file; the build step's tool now has a 64 MB cap (`BUILD_LIM` in
  `export-quarry.sh`), since SDK 10.0.403 publishes a 19 MB compiler assembly. The other tools keep 16 MB.
* **Chains per dispatch site** (`common/pipeline.dl`, `registry.dl`, `di.dl`, `liveness.dl`, `anon-fn.dl`,
  `reach.dl`). An open-generic wrapper has one `next` call, so the plain `hop` from it reached every handler of every
  chain it wraps: `POST /work-orders` reached `GetWorkOrderHandler` and `CloseWorkOrderHandler`. Two context-carrying
  relations now sit beside `hop`: `hop_enter(From, To, Kind, Ctx, Site)` enters a chain (a send to its outermost
  wrapper, a hosted handler to its hook or group lambda) and names the chain by its dispatch site (or the hosted
  handler); `hop_within(...)` is a step inside one chain (a `next` call, the constructor of the handler that
  step builds (`built_by_in`), and that type's initialisers and callbacks). `reach.dl` walks `at(Entry, Fn, Ctx,
  Depth, Bus)`: a free hop (a `hop` with no context row) clears the context, `hop_enter` sets it and `hop_within`
  continues only within the context it was entered with. `hop` rows are kept, so `role-calls`, `liveness` and the
  `calls` edges are unchanged. A DI constructor hop into an open-generic type has one target (the type's one
  constructor), so it needs no context; its open-generic parameters (`IEnumerable<IValidator<TRequest>>`) match no
  registration, an under-approximation that is not a leak.
* **Addresses from settings** (`common/keyed.dl`, `setting.dl`; `value_hole` in `csharp/syntax-roles.dl`). An
  address with one hole (`$"queue:{_settings.ReorderQueue}"`) is filled with the strings the hole's expression may
  hold: constants, the configured value of a setting read (`setting_read_value`), through the `??` and conditional
  roles of `value-types.dl`, and through locals, fields and properties to every value assigned. A member initialiser
  is dropped when every creation of its type assigns the member in its object initialiser and no container builds the
  type. The Depot's reorder send is `queue:parts-reorder`; `keyed.address_unevaluated` is gone from the fixture.
* **Case-insensitive keys.** `key_case(Space, "insensitive")` is a role a binding declares: the route families
  (`mvc`, `webapi`, `mvc5`, `handler` in `aspnet-mvc.dl`, `endpoint` in `aspnet-minimal.dl`) and `setting`
  (`config-dotnet.dl`). The shared rules compare the lower-case form (the built-in `lower`, idempotent and allowed in
  recursion): `route` and the `http:` provides carry the lowered path (`route_template` keeps the declared case),
  `reads_setting` and the `setting:` edges the lowered key, and `keyed.dl` matches lowered keys of a declared space.
  Other languages declare nothing and compare as before.
* **Fixture changes** against the per-task fixtures, all from the other tasks' sinks, hops and entries or from the
  above: `entry` 3 to 74 (65 routes of NM-27, 9 of them lambdas; 6 consumers of NM-29); `di` +23 registry hops into
  controllers and consumers, +1 factory hop, +7 `hop_within`, 3 fewer `never_resolved` (the worker's notifiers and
  supplier client, NM-29); `liveness` 10 fewer `dead_override` (the `OnModelCreating` and audit filter hooks of NM-28,
  the `RequireDepotKey` hooks of NM-27, the five `Consume` of NM-29), built, used, callback and hop rows of those, +13
  `hop_within`; `pipeline` +73 `hop_enter`, +29 `hop_within`, +1 `on_error` and +1 `error_unthrown` of
  `CloseWorkOrderMissingHandler` (NM-29); `role-calls` +94 calls of the new hops; `value-types` +1 `may_be` of the
  global audit filter (NM-27); `keyed` the filled address; `routes` and `setting` the lowered keys; `anon-fn` rule
  lines only; `reach` the entries above, the old three entries gaining only sinks and reaches (SQL tables of NM-30,
  log effects of NM-31, bus and `/api/parts` keys of NM-27 and NM-29).
* **Reach per route**, functions reached on the store before and after the chain contexts: `WorkOrdersController.Open`
  126 to 110 (the rest is the bus hop into the worker), `Close` 124 to 26, `Details` 121 to 30, `ArchiveOrder` 121 to
  16, `AssetsController.Retire` 40 to 26, `Inspect` 40 to 16, `AddPowered` 40 to 9, `Get`, `Exists`, `ServiceDue` 40 to
  8, `PartsEndpoints.CheckShortages` 24 to 13, `CreatePart` 24 to 4, its lambdas 24 to 3 or 4; the three `Main`
  entries, the consumers and the other routes are unchanged. No function was gained; every lost one was a handler or
  wrapper of another request (global filters' `next` reached every handler).
* **Change impact** (NM-34, merged into this pass). The group filter's `next` is a `hop_within` of the route being
  walked, so on the two NM-34 stores re-derived with these rules `rules/common/impact.expected` moves only for
  `GET /api/parts/shortages`, `POST /api/parts/shortages/check`, `* /home/shortages` and `* /home/shortages/{}` (paths
  now lower-case), and the Web program's `Main`, which reaches the shortages lambda itself. `GET /api/parts/{}`,
  `GET /api/parts/stock/{}` and `POST /api/parts` no longer reach `BelowReorderLevel`.
* **Open points.** A keyed site inside a generic forwarder is still one site for every caller of the forwarder. A
  mixed-case consumer key from another language does not link to a lowered C# provider: the engine compares edge
  names as written. The query examples (`plugins/query/expected/*`) all mix in Rust, TypeScript or Python answers and
  need the full cross-language store (NM-33); none was regenerated here.

### As built (NM-33)

The parity gate (catalogue row 16).

* **One command.** `scripts/csharp-parity.sh [OUT] [--exports DIR] [--head-depot FILE]` (default `out/csharp-parity`)
  runs six checks and fails on any of them: the scenario files validate; the fixture store
  (`scripts/csharp-fixture-store.sh`, its second derive committed) passes `derive --check` on every rule fixture;
  `noema-csharp check` of both exports reports no unloaded project, load problem, diagnostic or newer-compiler
  analyzer; every scenario oracle gives its frozen rows on that store; the two-store change impact equals
  `rules/common/impact.expected`; and the capability checklist has no missing capability. Without `--exports` the
  store step runs the sandboxed exports, the model oracle and the agreement cases (`run-export.py --model-oracle`).
* **Scenario oracles.** Each `corpus/scenarios/dotnet-*.json` has an `oracle` list (format in `corpus/CONTRACT.md`)
  that covers each `expected` fact (fact 0 is the `whyHard` of the 19 Quarry scenarios, which have no `expected`): a
  Datalog program defining `o` with its frozen rows (an empty answer marked `absent`), a gap with its task, a check the
  gate runs another way (`impact`, `load-health`, `export`, `agreement`) or a note that the fact is run-time
  behaviour. `corpus/tools/check_scenarios.py` validates the coverage (stdlib only), `--emit-oracle` writes all
  queries as one program (each `o` and `o_*` renamed per entry), `--check-oracle` compares the answers and
  `--freeze-oracle` rewrites the rows (line endings of each file kept). 283 queries over the 43 scenarios.
* **Oracle rows are sources too.** Layer 1 ingests the scenario files, so a frozen row that is itself a literal some
  rule matches changes that rule's fixture: route rows written as `/api/...` strings gave 21 new `api_path` rows. The
  route oracles answer with entry names (`GET /api/assets/{}`), which no rule reads as a path.
* **Checklist.** `scripts/csharp-parity.json` maps each capability to its rule fixtures and scenarios; a capability
  is `missing` with neither, `partial` when an oracle entry of its scenarios names a gap task, else `implemented`.
  Every `dotnet-*` scenario must belong to a capability.
* **Change impact.** `scripts/csharp-impact.sh OUT --base-db DB --exports DIR [--head-depot FILE]`: a detached worktree
  of `HEAD` with the patch applied and staged there (layer 1 reads the index), the head Depot export by
  `run-export.py --depot-only --corpus <worktree>/corpus` (the tool still sees `corpus/...`), the head store by
  `csharp-fixture-store.sh` with `CORPUS` (`scripts/quarry-layer1.sh` reads `CORPUS`, default `corpus`) and the base
  Quarry export and model rows, then `impact --check`. The base is now the fixture store, which also holds the model
  oracle's rows: the fixture is unchanged.
* **Framework names.** `noemaaudit` refuses a framework namespace (web, mediator, bus, ORM, data access, DI, logging,
  configuration, jobs: 25 names, matched as whole dotted names) in a tracked file under `plugins/csharp/exporter/`,
  `plugins/csharp/CsharpExport/` or `plugins/csharp/CsharpMain.lean`; `plugins/csharp/oracle/` is the declared
  exception (it runs the program's own ORM). `manifest/framework-names-allowlist.tsv` counts the lines per file, with
  the blocking task; a stale row is refused. Three comments were reworded; the 22 remaining lines are layer 3 (the
  translation's host-effect table, `Kernel.lean`'s library models, the agreement host in `Generic.cs` and
  `Program.cs`, the exporter's package references), all under NM-40. `NoemaAuditFixture/framework-reference.cs` is the
  refused case of `scripts/audit-fixture.sh`.
* **Pinned toolchain.** SDK 10.0.204 and runtime 10.0.8 (with the ASP.NET Core and Windows Desktop runtimes) installed
  by the official `dotnet-install.ps1` into the user's local toolchain folder, no admin. `run-export.py` on it: the
  build, the Quarry and Depot exports and the model oracle each identical twice, all agreement cases (19 member cases
  and the fixture cases) exit 0. Against the 10.0.403 exports of NM-39 the exports differ only in analyzer paths, the
  build root and the oracle's runtime string, plus one more analyzer without generators under 10.0.204; no refused
  analyzer. The sandbox's 64 MB output cap (`BUILD_LIM`) already holds the 19 MB compiler assembly. The store built
  from these exports derives the same rows.
* **Gaps found** (tasks under NM-18, tag `csharp`): NM-41 request and route values flowing into SQL text; NM-42
  delegate call candidates; NM-43 registrations made inside library registration calls; NM-44 host conventions and
  framework callbacks no binding names; NM-45 an open generic repository closed over the dispatched type; NM-46 the
  ORM oracle's column types and delete behaviour; NM-47 configuration-driven reflection joins; NM-48 the conventional
  route table and implicit API responses; NM-49 synthesized record members, property-targeted attributes, init
  accessors, removed partial calls and with-expressions; NM-50 `nuget.config` sources; NM-51 the query examples below.
* **Query examples not regenerated.** The full Quarry store (`scripts/quarry-store.sh`) cannot be built on this
  machine, so `plugins/query/expected/*` and `quarry-gaps.txt` are unchanged. Missing: the Rust MIR exports (the
  exporter needs toolchain `nightly-2026-04-16` with `rustc-dev` and `llvm-tools`; only stable, 1.96.0 and 1.97 MSVC
  are installed, the exporter is not built and no `.nmrx` or `rs.nsyb` exists); the TypeScript checker export
  (`TSLIB`: no global `typescript` 5.0.2 package; node is 26.14.0, pinned 24.15.0); the Python facts (the pinned
  CPython 3.10.6 at `C:\python` is absent, so `out/pyrt` cannot be staged). Nothing was downloaded, as the corpus
  contract requires. On a store of the other inputs (layer 1, both C# exports, SQL definitions and facts, settings
  facts) the examples differ from the files in three ways. (1) Every Rust and TypeScript site's construct falls back
  to its file (`file:server/src/db.rs` for `rust-mir:quarry_server::db::TOOLS_SQL`), and the six examples keyed by a
  Rust or Python name find nothing: missing inputs only. (2) C# changes since the files were written:
  `callers-run-maintenance` starts at `lambda:dotnet/Quarry.Service/Program.cs#962` instead of
  `route:POST /maintenance/run` (NM-27 ids; the lambda provides `http:POST /maintenance/run`, so the TypeScript
  fetch-wrapper link should return with the full store); seven more reflection and native-boundary sites of the
  resolver (NM-21); `users-audit-events` gains the write of `MaintenanceRunner.AuditRunAsync` and
  `users-sql-ddl-tools` three reads of `tools` from C# (NM-30's `common/sql.dl`). (3) The Depot export is in the
  store, so the unresolved-site lists gain its 48 reflection and dynamic sites. Regenerating the files is left to a
  machine with the pinned toolchains (NM-51).
