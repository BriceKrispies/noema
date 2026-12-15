# Eidos commands and queries

Owner: SYN. Defines the `generator` and `variation` command namespaces (contracts §9.1) and the `generator` and `variation`
query namespaces. The `Command` and `QueryRequest` enums are ARCH's (`architecture/commands.md` §1); SYN defines the payload
enums `GeneratorCommand`, `VariationCommand`, `GeneratorQuery` and `VariationQuery` that they hold.

Every command in this file is applied by `transition` and returns effects as data. Evaluation is always an `Effect::Job`
(`contracts.md` §14). Surfaces follow `architecture/commands.md` §5: an MCP tool named after the command (`generator_create`,
`variation_materialize`, ...) generated from the registry (ADR-0010), and a CLI form `eidovra <namespace> <verb>`.

## 1. Shared types

### type:ParamMap

- **Owner:** SYN

Parameters addressed by name; values are `GenValue` (`graph-model.md` §3).

```rust
pub type ParamMap = OrdMap<SmolStr, GenValue>;
```

### type:VariationDefinition

- **Owner:** SYN

The authored definition of a variation set without its id (`variation.md` §1).

```rust
pub struct VariationDefinition {
    pub name: SmolStr,
    pub base: Id<GeneratorInstance>,
    pub count: u32,
    pub base_seed: Seed,
    pub varied: OrdMap<SmolStr, ParamDistribution>,
    pub locked: OrdSet<SmolStr>,
}
```

### type:GeneratorSummary

- **Owner:** SYN

One row of the generator library (`qry:generator.list`).

```rust
pub struct GeneratorSummary {
    pub id: Id<Generator>,
    pub name: SmolStr,
    pub latest_version: u32,
    pub instance_count: u32,
    pub origin: GeneratorOrigin,     // libraries-and-mounts.md §1; Native for the fourteen libraries of §2 there
}
```

### type:InstanceStatus

- **Owner:** SYN

Status of an instance output (`instances-and-versioning.md` §5.2).

```rust
pub enum InstanceStatus {
    Current { run_key: ContentHash },
    Pending { run_key: ContentHash, job: JobId },
    Failed { run_key: ContentHash, error: GenError },   // errors.md §2; held in session state
    Stale { last_run_key: ContentHash },
    NotRun,
}
```

### type:NodeView

- **Owner:** SYN

One node of an inspected graph. No values are included.

```rust
pub struct NodeView {
    pub key: SmolStr,
    pub node_path: GenNodePath,
    pub kind: SmolStr,                // "param" | "const" | "alias" | "field" | "call"
    pub op: Option<SmolStr>,          // the catalog op for calls
    pub ty: GenType,                  // declared or inferred type (types.md §8)
    pub is_output: bool,
    pub span: Span,
}
```

### type:GraphEdit

- **Owner:** SYN

One structural edit of a generator graph, sent by the node editor (`frontend/panels/generator-graph.md`, ADR-0963). The edits of
one command apply in list order to the graph of the latest version; validity is checked once, on the result.

```rust
pub enum GraphEdit {
    AddNode { kind: NewNodeKind, pos: (i32, i32) },    // the key is allocated by §3 cmd:generator.graph_edit; no key is sent
    DeleteNode { key: GenNodeKey },
    Connect { from: GenNodeKey, to: GenPort },         // from: a value node of the root scope (§3 cmd:generator.graph_edit); to: an input of a call
    Disconnect { to: GenPort },
    SetLiteral { key: GenNodeKey, value: GenValue },   // a const node's value, or a param node's default
    MoveNode { key: GenNodeKey, pos: (i32, i32) },     // presentation only (Generator::layout)
}

/// An input of a call: an argument of the call node, or one item of a list argument when `index` is Some.
pub struct GenPort { pub node: GenNodeKey, pub arg: SmolStr, pub index: Option<u32> }

pub enum NewNodeKind {
    Const { value: GenValue },                                              // `let k = <literal>;`
    Param { ty: GenType, default: GenValue, range: Option<(GenValue, GenValue)> },
    Call { op: SmolStr },                                                   // a catalog operation, without arguments
}
```

## 2. Payload enums

### type:GeneratorCommand

- **Owner:** SYN

Payload of `Command::Generator` (`architecture/commands.md` §1).

```rust
pub enum GeneratorCommand {
    Create { project: Id<Project>, name: SmolStr, source: SmolStr },
    ReplaceSource { project: Id<Project>, generator: Id<Generator>, source: SmolStr },
    Rename { project: Id<Project>, generator: Id<Generator>, name: SmolStr },
    Delete { project: Id<Project>, generator: Id<Generator> },
    InstanceCreate {
        document: Id<Document>,
        generator: Id<Generator>,
        version: Option<u32>,            // None means the latest version
        overrides: ParamMap,
        seed: u64,                       // supplied by the caller; the core never draws seeds (contracts §12)
        label: SmolStr,
    },
    InstanceSetParams { document: Id<Document>, instance: Id<GeneratorInstance>, set: ParamMap, unset: Vec<SmolStr> },
    InstanceSetSeed { document: Id<Document>, instance: Id<GeneratorInstance>, seed: u64 },
    InstanceSetVersion { document: Id<Document>, instance: Id<GeneratorInstance>, version: u32 },
    InstanceDelete { document: Id<Document>, instance: Id<GeneratorInstance> },
    InstanceMount { document: Id<Document>, instance: Id<GeneratorInstance>, asset: Id<Asset>, node: Id<Node> },   // §3, libraries-and-mounts.md §5
    Evaluate { document: Id<Document>, instance: Id<GeneratorInstance>, limits: Option<ResourceLimits>, library_budgets: OrdMap<SmolStr, u64> },
    GraphEdit { project: Id<Project>, document: Id<Document>, generator: Id<Generator>, version: u32, edits: Vec<GraphEdit> },   // cmd:generator.graph_edit (§3)
}

```

### type:VariationCommand

- **Owner:** SYN

Payload of `Command::Variation`.

```rust
pub enum VariationCommand {
    Create { document: Id<Document>, definition: VariationDefinition },
    Update { document: Id<Document>, set: Id<VariationSet>, definition: VariationDefinition },
    Delete { document: Id<Document>, set: Id<VariationSet> },
    Generate { document: Id<Document>, set: Id<VariationSet>, members: Option<Vec<u32>> },
    Materialize { document: Id<Document>, set: Id<VariationSet>, members: Vec<u32> },
}

```

### type:GeneratorQuery

- **Owner:** SYN

Payload of `QueryRequest::Generator`. Queries never change state (contracts §4).

```rust
pub enum GeneratorQuery {
    List { project: Id<Project> },
    Get { generator: Id<Generator>, version: Option<u32> },
    Check { source: SmolStr },
    Format { source: SmolStr },
    Inspect { document: Id<Document>, instance: Id<GeneratorInstance> },
    Output { document: Id<Document>, instance: Id<GeneratorInstance>, output: SmolStr },
    Status { document: Id<Document>, instance: Id<GeneratorInstance> },
    Parts { document: Id<Document>, instance: Id<GeneratorInstance>, output: Option<SmolStr> },   // generated-parts.md §2
    Artifacts { document: Id<Document>, instance: Id<GeneratorInstance> },                          // libraries-and-mounts.md §4
}

```

### type:VariationQuery

- **Owner:** SYN

Payload of `QueryRequest::Variation`.

```rust
pub enum VariationQuery {
    List { document: Id<Document> },
    Get { document: Id<Document>, set: Id<VariationSet> },
    Member { document: Id<Document>, set: Id<VariationSet>, index: u32 },
    Members { document: Id<Document>, set: Id<VariationSet>, from: u32, to: u32 },   // half-open; to - from <= 64
}
```

### type:GeneratorReceipt

- **Owner:** SYN

The result of a `generator.*` command, the payload of `CommandReceipt::Generator` (`architecture/commands.md` §4.2, ADR-0141).

```rust
pub enum GeneratorReceipt {
    Created { generator: Id<Generator>, version: u32 },                 // cmd:generator.create
    Source { version: u32, new_version: bool },                         // cmd:generator.replace_source
    GraphEdited { version: u32, new_version: bool, allocated: Vec<GenNodeKey> },   // cmd:generator.graph_edit (§3)
    InstanceCreated { instance: Id<GeneratorInstance> },                // cmd:generator.instance_create
    Evaluated { job: Option<JobId> },                                   // cmd:generator.evaluate; None when Current
    Unit,                                                               // rename, delete, instance_* other than create, mount
}
```

### type:VariationReceipt

- **Owner:** SYN

The result of a `variation.*` command, the payload of `CommandReceipt::Variation`.

```rust
pub enum VariationReceipt {
    Created { set: Id<VariationSet> },                                  // cmd:variation.create
    Jobs { jobs: Vec<JobId> },                                          // cmd:variation.generate, in index order
    Materialized { instances: Vec<Id<GeneratorInstance>> },             // cmd:variation.materialize, in the order of members
    Unit,                                                               // cmd:variation.update, cmd:variation.delete
}
```

## 3. Commands

The decision tables below use the accessors of the block `syn.access`. They name what the owning sections define and add no rule: `syn.generators(State)` is the library of the open project, native libraries included (`libraries-and-mounts.md` section 3); the library commands `cmd:generator.create` to `cmd:generator.graph_edit` read `syn.library(State, Project)`, the library of their `project` field; `syn.first_error(Source)` is the first violation of the validity order of `graph-model.md` section 8 (parse errors first), or `None()` when the source is valid (`errors.md` section 6); `syn.canonical(Source)` is `print(G)` (`syntax.md` section 8.1); `syn.instances(State, Document)` is the map of the instances of the document, empty when the document is not in the project . The error code of a row is the `err:` id of the code of `errors.md` section 3. Where a command lists no order of its checks, the rows follow the order of its `Errors` field, and the rows of a validity family follow the order of the family's rule table.

```noema syn.access
def syn.generators :: app_state -> map(id(generator), generator).
def syn.library :: app_state -> id(project) -> map(id(generator), generator).
def syn.is_native :: id(generator) -> bool.
def syn.latest_version :: generator -> u32.
def syn.latest_source :: generator -> str.
def syn.canonical :: str -> str.
def syn.first_error :: str -> option(error_code).
def syn.first_version :: str -> generator_version.
def syn.library_name_used :: app_state -> id(project) -> str -> bool.
def syn.name_used_by_other :: app_state -> id(project) -> id(generator) -> str -> bool.
def syn.instance_count :: app_state -> id(generator) -> u64.
def syn.instances :: app_state -> id(document) -> map(id(instance), instance).
def syn.project_of :: app_state -> id(project).
def syn.with_library :: app_state -> id(project) -> map(id(generator), generator) -> app_state.
def syn.new_generator_id :: app_state -> id(generator).
def syn.new_instance_id :: app_state -> id(instance).
def syn.eval_request :: app_state -> id(document) -> id(instance) -> job_request.
```


### cmd:generator.create — Add a generator to the library

- **Satisfies:** REQ-SYN-028, REQ-SYN-020
- **Gating:** REQ-SYN-020, REQ-SYN-028, REQ-SYN-038, REQ-SYN-042
- **Effects:** none
- **Limits:** limit.generator_name_bytes_min, limit.generator_name_bytes_max
- **Payload:** `Create { project: Id<Project>, name: SmolStr, source: SmolStr }`, `project: Id<Project>` being the project whose library is edited. `source` is Eidos text (`syntax.md`).
- **Result:** `{ generator: Id<Generator>, version: 1 }`. The source is parsed, validated and printed canonically; version 1 is stored.
- **Errors:** `err:project.not_found`, `err:generator.invalid_argument` (arg `name`, reason `bad_name`) when `name` does not match `[a-z0-9][a-z0-9._-]*` in 1 to 64 bytes; `err:generator.name_taken`; every validity error of `errors.md` §3 that the source produces (syntax, unknown_op,
  type_mismatch, unit_mismatch, invalid_literal, no_output, migration_invalid, limit_exceeded and the others). The validity codes are `err:generator.syntax`, `err:generator.unsupported_language_version`, `err:generator.duplicate_name`, `err:generator.unknown_name`, `err:generator.forward_reference`, `err:generator.unknown_op`, `err:generator.missing_argument`, `err:generator.unknown_argument`, `err:generator.duplicate_argument`, `err:generator.type_mismatch`, `err:generator.unit_mismatch`, `err:generator.invalid_literal`, `err:generator.invalid_argument`, `err:generator.non_finite`, `err:generator.limit_exceeded`, `err:generator.no_output`, `err:generator.param_out_of_range`, `err:generator.migration_invalid`.
- **Undo:** Reverts to the state before the command (one history step). Nothing is evaluated.
- **Surfaces:** MCP `generator_create`; CLI `eidovra generator create --name <n> --file <path>`; UI: the generator library panel,
  whose identifier is owned by UI (`_interfaces.md`).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-SYN-028` |
| 2 | `str.bytes(Name) < limit.generator_name_bytes_min or str.bytes(Name) > limit.generator_name_bytes_max or (\+ str.matches(Name, "[a-z0-9][a-z0-9._-]*"))` | `err:generator.invalid_argument` | `AC-SYN-042.3`, `REQ-SYN-042` |
| 3 | `syn.first_error(Source) == Some(err:generator.syntax)` | `err:generator.syntax` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 4 | `syn.first_error(Source) == Some(err:generator.unsupported_language_version)` | `err:generator.unsupported_language_version` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 5 | `syn.first_error(Source) == Some(err:generator.duplicate_name)` | `err:generator.duplicate_name` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 6 | `syn.first_error(Source) == Some(err:generator.unknown_name)` | `err:generator.unknown_name` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 7 | `syn.first_error(Source) == Some(err:generator.forward_reference)` | `err:generator.forward_reference` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 8 | `syn.first_error(Source) == Some(err:generator.unknown_op)` | `err:generator.unknown_op` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 9 | `syn.first_error(Source) == Some(err:generator.missing_argument)` | `err:generator.missing_argument` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 10 | `syn.first_error(Source) == Some(err:generator.unknown_argument)` | `err:generator.unknown_argument` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 11 | `syn.first_error(Source) == Some(err:generator.duplicate_argument)` | `err:generator.duplicate_argument` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 12 | `syn.first_error(Source) == Some(err:generator.type_mismatch)` | `err:generator.type_mismatch` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 13 | `syn.first_error(Source) == Some(err:generator.unit_mismatch)` | `err:generator.unit_mismatch` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 14 | `syn.first_error(Source) == Some(err:generator.invalid_literal)` | `err:generator.invalid_literal` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 15 | `syn.first_error(Source) == Some(err:generator.invalid_argument)` | `err:generator.invalid_argument` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 16 | `syn.first_error(Source) == Some(err:generator.non_finite)` | `err:generator.non_finite` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 17 | `syn.first_error(Source) == Some(err:generator.limit_exceeded)` | `err:generator.limit_exceeded` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 18 | `syn.first_error(Source) == Some(err:generator.no_output)` | `err:generator.no_output` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 19 | `syn.first_error(Source) == Some(err:generator.param_out_of_range)` | `err:generator.param_out_of_range` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 20 | `syn.first_error(Source) == Some(err:generator.migration_invalid)` | `err:generator.migration_invalid` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 21 | `syn.library_name_used(State, Project, Name)` | `err:generator.name_taken` | `REQ-SYN-028`, `AC-SYN-038.2` |
| 22 | `true` | `ok(syn.created_state(State, Project, Name, Source), Created(syn.new_generator_id(State), 1), [])` | `REQ-SYN-028`, `REQ-SYN-020` |

```noema syn.generator_create
def syn.created_state :: app_state -> id(project) -> str -> str -> app_state.
syn.created_state(State, Project, Name, Source) :=
    syn.with_library(State, Project, map.insert(syn.library(State, Project), syn.new_generator_id(State),
        Generator(syn.new_generator_id(State), Name, [syn.first_version(Source)], 0, map.empty()))).
```

The rows follow the numbered steps of the Algorithm below: step 0 (the name grammar), steps 1 and 2 (parse then validate, so the code of the first violation of `errors.md` section 6), step 3 (`name_taken`). The `Errors` field lists the codes of the validity rows explicitly; they are the codes of rules G1 to G10 of `graph-model.md` section 8 and the parse error `err:generator.syntax`.

Algorithm:
0. If `name` does not match the grammar of `instances-and-versioning.md` §2, return `err:generator.invalid_argument` (arg `name`, reason `bad_name`).
1. Parse `source` (`syntax.md`). On error, return it.
2. Validate the graph (`graph-model.md` §8). On error, return it.
3. If `name` is in the library, or is the name of a native library (`libraries-and-mounts.md` §2), return `err:generator.name_taken`.
4. Create `Generator { id = allocate authored gen_ id, name, versions = [version 1 from the graph], next_node_index = 0, layout = empty }`.

### cmd:generator.replace_source — Replace the source of a generator

- **Satisfies:** REQ-SYN-020, REQ-SYN-021
- **Gating:** REQ-SYN-020, REQ-SYN-021, REQ-SYN-038
- **Effects:** none
- **Limits:** none
- **Payload:** `ReplaceSource { project: Id<Project>, generator: Id<Generator>, source: SmolStr }`, `project: Id<Project>` being the project whose library is edited.
- **Result:** `{ version: u32, new_version: bool }`. `new_version` is false only when the canonical text equals the latest version's source (`instances-and-versioning.md` §2.2).
- **Errors:** `err:project.not_found`, `err:generator.not_found`; `err:generator.native_readonly` for a native library id (`libraries-and-mounts.md` §3, N4); every validity error of the new source. The validity codes are `err:generator.syntax`, `err:generator.unsupported_language_version`, `err:generator.duplicate_name`, `err:generator.unknown_name`, `err:generator.forward_reference`, `err:generator.unknown_op`, `err:generator.missing_argument`, `err:generator.unknown_argument`, `err:generator.duplicate_argument`, `err:generator.type_mismatch`, `err:generator.unit_mismatch`, `err:generator.invalid_literal`, `err:generator.invalid_argument`, `err:generator.non_finite`, `err:generator.limit_exceeded`, `err:generator.no_output`, `err:generator.param_out_of_range`, `err:generator.migration_invalid`.
- **Undo:** Restores the previous source and version list. Instances are not changed by this command.
- **Surfaces:** MCP `generator_replace_source`; CLI `eidovra generator replace-source`; UI: the generator editor, identifier owned by UI.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-SYN-020` |
| 2 | `\+ generator.exists(State, Project, Generator)` | `err:generator.not_found` | `REQ-SYN-020` |
| 3 | `syn.is_native(Generator)` | `err:generator.native_readonly` | `AC-SYN-038.2`, `REQ-SYN-038` |
| 4 | `syn.first_error(Source) == Some(err:generator.syntax)` | `err:generator.syntax` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 5 | `syn.first_error(Source) == Some(err:generator.unsupported_language_version)` | `err:generator.unsupported_language_version` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 6 | `syn.first_error(Source) == Some(err:generator.duplicate_name)` | `err:generator.duplicate_name` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 7 | `syn.first_error(Source) == Some(err:generator.unknown_name)` | `err:generator.unknown_name` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 8 | `syn.first_error(Source) == Some(err:generator.forward_reference)` | `err:generator.forward_reference` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 9 | `syn.first_error(Source) == Some(err:generator.unknown_op)` | `err:generator.unknown_op` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 10 | `syn.first_error(Source) == Some(err:generator.missing_argument)` | `err:generator.missing_argument` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 11 | `syn.first_error(Source) == Some(err:generator.unknown_argument)` | `err:generator.unknown_argument` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 12 | `syn.first_error(Source) == Some(err:generator.duplicate_argument)` | `err:generator.duplicate_argument` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 13 | `syn.first_error(Source) == Some(err:generator.type_mismatch)` | `err:generator.type_mismatch` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 14 | `syn.first_error(Source) == Some(err:generator.unit_mismatch)` | `err:generator.unit_mismatch` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 15 | `syn.first_error(Source) == Some(err:generator.invalid_literal)` | `err:generator.invalid_literal` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 16 | `syn.first_error(Source) == Some(err:generator.invalid_argument)` | `err:generator.invalid_argument` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 17 | `syn.first_error(Source) == Some(err:generator.non_finite)` | `err:generator.non_finite` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 18 | `syn.first_error(Source) == Some(err:generator.limit_exceeded)` | `err:generator.limit_exceeded` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 19 | `syn.first_error(Source) == Some(err:generator.no_output)` | `err:generator.no_output` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 20 | `syn.first_error(Source) == Some(err:generator.param_out_of_range)` | `err:generator.param_out_of_range` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 21 | `syn.first_error(Source) == Some(err:generator.migration_invalid)` | `err:generator.migration_invalid` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 22 | `true` | `ok(syn.replaced_state(State, Project, Generator, Source), Source(syn.replaced_version(map.get(syn.library(State, Project), Generator), Source), syn.canonical(Source) \== syn.latest_source(map.get(syn.library(State, Project), Generator))), [])` | `REQ-SYN-020`, `REQ-SYN-021` |

```noema syn.generator_replace_source
def syn.replaced_version :: generator -> str -> u32.
syn.replaced_version(G, Source) :=
    (syn.canonical(Source) == syn.latest_source(G) -> syn.latest_version(G) ; syn.latest_version(G) + 1).

def syn.replaced_state :: app_state -> id(project) -> id(generator) -> str -> app_state.
syn.replaced_state(State, Project, Id, Source) :=
    (syn.canonical(Source) == syn.latest_source(map.get(syn.library(State, Project), Id))
        -> State
        ; syn.with_library(State, Project, map.insert(syn.library(State, Project), Id,
              generator.append_version(map.get(syn.library(State, Project), Id), syn.canonical(Source))))).
```

The version list is unchanged when the canonical text equals the latest source (ADR-0265, `instances-and-versioning.md` section 2.2); the history entry is still recorded, as for every command that returns `ok`. Validity rows are those of `cmd:generator.create`.

Algorithm: parse and validate (as §3 `generator.create` steps 1 and 2); compare the canonical text with the latest version's source; append a version unless they are equal (ADR-0265).

### cmd:generator.rename — Rename a generator in the library

- **Satisfies:** REQ-SYN-028, REQ-SYN-020
- **Gating:** REQ-SYN-020, REQ-SYN-028, REQ-SYN-038, REQ-SYN-042
- **Effects:** none
- **Limits:** limit.generator_name_bytes_min, limit.generator_name_bytes_max
- **Payload:** `Rename { project: Id<Project>, generator: Id<Generator>, name: SmolStr }`, `project: Id<Project>` being the project whose library is edited. `name` matches `[a-z0-9][a-z0-9._-]*`, 1 to 64 bytes.
- **Result:** `()`.
- **Errors:** `err:project.not_found`, `err:generator.not_found`; `err:generator.native_readonly` for a native library id (`libraries-and-mounts.md` §3, N4); `err:generator.name_taken` when another generator has the name; `err:generator.invalid_argument` (arg `name`, reason `bad_name`) when the name does not match the grammar.
- **Undo:** Restores the previous name.
- **Surfaces:** MCP `generator_rename`; CLI `eidovra generator rename --generator <id> --name <n>`; UI: the generator library panel, owned by UI.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-SYN-028` |
| 2 | `\+ generator.exists(State, Project, Generator)` | `err:generator.not_found` | `REQ-SYN-020` |
| 3 | `syn.is_native(Generator)` | `err:generator.native_readonly` | `AC-SYN-038.2`, `REQ-SYN-038` |
| 4 | `syn.name_used_by_other(State, Project, Generator, Name)` | `err:generator.name_taken` | `REQ-SYN-028`, `AC-SYN-028.2` |
| 5 | `str.bytes(Name) < limit.generator_name_bytes_min or str.bytes(Name) > limit.generator_name_bytes_max or (\+ str.matches(Name, "[a-z0-9][a-z0-9._-]*"))` | `err:generator.invalid_argument` | `AC-SYN-042.3`, `REQ-SYN-042` |
| 6 | `true` | `ok(syn.renamed_state(State, Project, Generator, Name), Unit(), [])` | `REQ-SYN-028`, `REQ-SYN-020` |

```noema syn.generator_rename
def syn.renamed_state :: app_state -> id(project) -> id(generator) -> str -> app_state.
syn.renamed_state(State, Project, Id, Name) :=
    syn.with_library(State, Project, map.insert(syn.library(State, Project), Id, generator.with_name(map.get(syn.library(State, Project), Id), Name))).
```

The rows follow the `Errors` field. A stored name always satisfies the grammar (`create` and `rename` are the only writers), so a name that fails row 4 cannot also fail row 3 and the order of those two rows is not observable.

### cmd:generator.delete — Remove a generator from the library

- **Satisfies:** REQ-SYN-028, REQ-SYN-020
- **Gating:** REQ-SYN-020, REQ-SYN-028, REQ-SYN-038
- **Effects:** none
- **Limits:** none
- **Payload:** `Delete { project: Id<Project>, generator: Id<Generator> }`, `project: Id<Project>` being the project whose library is edited.
- **Result:** `()`.
- **Errors:** `err:project.not_found`, `err:generator.not_found`; `err:generator.native_readonly` for a native library id (`libraries-and-mounts.md` §3, N4); `err:generator.in_use` (details `count` = instances of this generator in all documents).
- **Undo:** Restores the generator with all versions.
- **Surfaces:** MCP `generator_delete`; CLI `eidovra generator delete`; UI: generator library context menu, owned by UI.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-SYN-028` |
| 2 | `\+ generator.exists(State, Project, Generator)` | `err:generator.not_found` | `REQ-SYN-020` |
| 3 | `syn.is_native(Generator)` | `err:generator.native_readonly` | `AC-SYN-038.2`, `REQ-SYN-038` |
| 4 | `syn.instance_count(State, Generator) > 0` | `err:generator.in_use` | `REQ-SYN-020`, `REQ-SYN-028` |
| 5 | `true` | `ok(syn.with_library(State, Project, map.remove(syn.library(State, Project), Generator)), Unit(), [])` | `REQ-SYN-028`, `REQ-SYN-020` |

`syn.instance_count` counts the instances of the generator in every document (the details `count` of `err:generator.in_use`).

### cmd:generator.graph_edit — Apply structural edits to a generator graph

- **Satisfies:** REQ-SYN-020, REQ-SYN-004, REQ-SYN-024
- **Gating:** REQ-SYN-004, REQ-SYN-020, REQ-SYN-024, REQ-SYN-038
- **Effects:** none
- **Limits:** none
- **Generator:** gen.GraphEdit
- **Payload:** `GraphEdit { project: Id<Project>, document: Id<Document>, generator: Id<Generator>, version: u32, edits: Vec<GraphEdit> }`, `project: Id<Project>` being the project whose library is edited. `document: Id<Document>` is the document whose editor sends the
  command (rulings-r1 R3.6); it is checked first among the payload checks. `edits: Vec<GraphEdit>` (§1). `version` names the version the editor shows; the
  edits apply to the latest version, so `version` must be that version.
- **Result:** `{ version: u32, new_version: bool, allocated: Vec<GenNodeKey> }`. `version` is the latest version after the command.
  `new_version` is false when the canonical text does not change (an empty list, or only `MoveNode` edits); when it is true,
  `version` is the number of the appended version. `allocated` lists the keys given to the `AddNode` edits, in order.
- **Errors:** `err:project.not_found`, `err:document.not_found` when `document` is not in the project; `err:generator.not_found`; `err:generator.native_readonly` for a native library id (`libraries-and-mounts.md` §3, N4); `err:generator.not_latest_version` (details `generator`, `version`) when `version` is not
  the latest; `err:generator.unknown_name` when an edit names a node that does not exist, or a `Connect` source `from` names no node of the root scope;
  `err:generator.unknown_argument` when a port names an argument the call does not have; `err:generator.invalid_argument` with
  reason `bad_port` (an `index` outside the list, or a port on a node that is not a call), `not_literal` (`SetLiteral` on a node
  that is neither a const nor a param) or `not_call` (`Disconnect` on a non-call); `err:generator.limit_exceeded` when the node
  count would exceed `max_nodes`; and every validity error of the resulting source (`errors.md` §3). The validity codes are `err:generator.syntax`, `err:generator.unsupported_language_version`, `err:generator.duplicate_name`, `err:generator.unknown_name`, `err:generator.forward_reference`, `err:generator.unknown_op`, `err:generator.missing_argument`, `err:generator.unknown_argument`, `err:generator.duplicate_argument`, `err:generator.type_mismatch`, `err:generator.unit_mismatch`, `err:generator.invalid_literal`, `err:generator.invalid_argument`, `err:generator.non_finite`, `err:generator.limit_exceeded`, `err:generator.no_output`, `err:generator.param_out_of_range`, `err:generator.migration_invalid`. The reason `bad_source` of `err:generator.invalid_argument` is that of step 3 below.
- **Undo:** Restores the previous source, versions, `next_node_index` and `Generator::layout` as one step.
- **Surfaces:** MCP `generator_graph_edit`; CLI `eidovra generator graph-edit`; UI: `ui:panel.generator_graph` (every gesture of
  its Editing table sends one command).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-SYN-020` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-020` |
| 3 | `\+ generator.exists(State, Project, Generator)` | `err:generator.not_found` | `REQ-SYN-020` |
| 4 | `syn.is_native(Generator)` | `err:generator.native_readonly` | `AC-SYN-038.2`, `REQ-SYN-038` |
| 5 | `Version \== syn.latest_version(map.get(syn.library(State, Project), Generator))` | `err:generator.not_latest_version` | `REQ-SYN-020` |
| 6 | `syn.edit_error(map.get(syn.library(State, Project), Generator), Edits) == Some(err:generator.unknown_name)` | `err:generator.unknown_name` | `AC-SYN-020.4`, `REQ-SYN-020` |
| 7 | `syn.edit_error(map.get(syn.library(State, Project), Generator), Edits) == Some(err:generator.unknown_argument)` | `err:generator.unknown_argument` | `REQ-SYN-020` |
| 8 | `syn.edit_error(map.get(syn.library(State, Project), Generator), Edits) == Some(err:generator.invalid_argument)` | `err:generator.invalid_argument` | `AC-SYN-020.4`, `REQ-SYN-020` |
| 9 | `syn.first_error(syn.edited_source(map.get(syn.library(State, Project), Generator), Edits)) == Some(err:generator.syntax)` | `err:generator.syntax` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 10 | `syn.first_error(syn.edited_source(map.get(syn.library(State, Project), Generator), Edits)) == Some(err:generator.unsupported_language_version)` | `err:generator.unsupported_language_version` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 11 | `syn.first_error(syn.edited_source(map.get(syn.library(State, Project), Generator), Edits)) == Some(err:generator.duplicate_name)` | `err:generator.duplicate_name` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 12 | `syn.first_error(syn.edited_source(map.get(syn.library(State, Project), Generator), Edits)) == Some(err:generator.forward_reference)` | `err:generator.forward_reference` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 13 | `syn.first_error(syn.edited_source(map.get(syn.library(State, Project), Generator), Edits)) == Some(err:generator.unknown_op)` | `err:generator.unknown_op` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 14 | `syn.first_error(syn.edited_source(map.get(syn.library(State, Project), Generator), Edits)) == Some(err:generator.missing_argument)` | `err:generator.missing_argument` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 15 | `syn.first_error(syn.edited_source(map.get(syn.library(State, Project), Generator), Edits)) == Some(err:generator.duplicate_argument)` | `err:generator.duplicate_argument` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 16 | `syn.first_error(syn.edited_source(map.get(syn.library(State, Project), Generator), Edits)) == Some(err:generator.type_mismatch)` | `err:generator.type_mismatch` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 17 | `syn.first_error(syn.edited_source(map.get(syn.library(State, Project), Generator), Edits)) == Some(err:generator.unit_mismatch)` | `err:generator.unit_mismatch` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 18 | `syn.first_error(syn.edited_source(map.get(syn.library(State, Project), Generator), Edits)) == Some(err:generator.invalid_literal)` | `err:generator.invalid_literal` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 19 | `syn.first_error(syn.edited_source(map.get(syn.library(State, Project), Generator), Edits)) == Some(err:generator.non_finite)` | `err:generator.non_finite` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 20 | `syn.first_error(syn.edited_source(map.get(syn.library(State, Project), Generator), Edits)) == Some(err:generator.limit_exceeded)` | `err:generator.limit_exceeded` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 21 | `syn.first_error(syn.edited_source(map.get(syn.library(State, Project), Generator), Edits)) == Some(err:generator.no_output)` | `err:generator.no_output` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 22 | `syn.first_error(syn.edited_source(map.get(syn.library(State, Project), Generator), Edits)) == Some(err:generator.param_out_of_range)` | `err:generator.param_out_of_range` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 23 | `syn.first_error(syn.edited_source(map.get(syn.library(State, Project), Generator), Edits)) == Some(err:generator.migration_invalid)` | `err:generator.migration_invalid` | `REQ-SYN-004`, `AC-SYN-004.2` |
| 24 | `true` | `ok(syn.graph_edited_state(State, Project, Generator, Edits), GraphEdited(syn.edited_version(map.get(syn.library(State, Project), Generator), Edits), syn.edit_changes_text(map.get(syn.library(State, Project), Generator), Edits), syn.allocated_keys(map.get(syn.library(State, Project), Generator), Edits)), [])` | `REQ-SYN-020`, `REQ-SYN-024`, `AC-SYN-020.3` |

```noema syn.generator_graph_edit
def syn.edit_error :: generator -> array(graph_edit) -> option(error_code).
syn.edit_error(G, Edits) := array.first_some(syn.edit_errors(syn.latest_graph(G), Edits)).

def syn.edit_step_error :: graph -> graph_edit -> option(error_code).
syn.edit_step_error(G, AddNode(Kind, Pos)) := None().
syn.edit_step_error(G, MoveNode(Key, Pos)) :=
    (graph.has_node(G, Key) -> None() ; Some(err:generator.unknown_name)).
syn.edit_step_error(G, DeleteNode(Key)) :=
    (graph.has_node(G, Key) -> None() ; Some(err:generator.unknown_name)).
syn.edit_step_error(G, SetLiteral(Key, Value)) :=
    (graph.has_node(G, Key)
        -> (graph.is_const_or_param(G, Key) -> None() ; Some(err:generator.invalid_argument))
        ; Some(err:generator.unknown_name)).
syn.edit_step_error(G, Disconnect(To)) :=
    (graph.has_node(G, port.node(To))
        -> (graph.is_call(G, port.node(To))
            -> (graph.call_has_arg(G, To) -> None() ; Some(err:generator.unknown_argument))
            ; Some(err:generator.invalid_argument))
        ; Some(err:generator.unknown_name)).
syn.edit_step_error(G, Connect(From, To)) :=
    (graph.has_node(G, From)
        -> (graph.is_value_node(G, From)
            -> syn.port_error(G, To)
            ; Some(err:generator.invalid_argument))
        ; Some(err:generator.unknown_name)).

def syn.port_error :: graph -> gen_port -> option(error_code).
syn.port_error(G, To) :=
    (graph.has_node(G, port.node(To))
        -> (graph.is_call(G, port.node(To))
            -> (graph.call_has_arg(G, To) -> None() ; Some(err:generator.unknown_argument))
            ; Some(err:generator.invalid_argument))
        ; Some(err:generator.unknown_name)).

def syn.fresh_key :: graph -> u32 -> str.
syn.fresh_key(G, C) :=
    (graph.has_key_anywhere(G, str.concat("n", u32.decimal(C))) -> syn.fresh_key(G, C + 1) ; str.concat("n", u32.decimal(C))).
```

The edits are checked in list order and the first failing edit decides (`Edits` apply "in list order", `type:GraphEdit`); each `edit_step_error` is evaluated on the graph that the earlier edits produced. A `Connect` source that is an `output` declaration or a node of a scope block is `invalid_argument` with reason `bad_source`, and a source that names no node is `unknown_name` (AC-SYN-020.4). The reasons `bad_port`, `not_literal` and `not_call` are the reasons of the other `invalid_argument` rows, as the `Errors` field names them. After the edits the resulting source is validated once; the validity rows are those of `cmd:generator.create`, in the order of `errors.md` section 6, and the three codes `unknown_name`, `unknown_argument` and `invalid_argument` are decided by the edit rows (rows 6 to 8), which are read before the result is validated: the edits remove the arguments that name a deleted node (step 2), so the result introduces none of them. The row order is the precedence rule of `errors.md` section 6: the edit rows come first, in list order, and the validity of the edited result is checked after them, in the validity order of `graph-model.md` section 8.

Algorithm, applied to the source graph `G` of the latest version, edit by edit (every step is pure):

1. `AddNode { kind, pos }`: allocate the key `"n" + decimal(c)`, where `c` is `next_node_index` and `c` is increased by one until
   no node of `G` in any scope has that key; set `next_node_index` to `c + 1`. Append the node to the root scope, with the
   kind of `NewNodeKind` (`Call` nodes have no arguments, so the result is valid only after later edits supply them). Set
   `layout[key] = pos`.
2. `DeleteNode { key }`: remove the node and its layout entry. Every argument that names it is removed when it is optional or a
   list item; a required operand left empty is caught by validity (`err:generator.missing_argument`).
3. `Connect { from, to }`: `from` must be a **value node**: a node of the root scope of `graph-model.md` §4 with `is_output == false`, which is any `let` binding (`Const`, `Alias`, `Field` or call node) or any `param`. An `output` declaration is a sink and is never a source, and a node declared inside a scope block is local to that block and is never a source. A source that names no node is `err:generator.unknown_name`; an output or a scope-block node is `err:generator.invalid_argument` with reason `bad_source`, and the graph is unchanged. `to` must name a call and an argument (or list item) of it. The argument, or list item, becomes
   `GenOperand::Name(from)`. When `from` is declared after `to.node`, the node `from` and every node it transitively depends on that
   is declared after `to.node` move, in their existing relative order, to just before `to.node`. The move changes the printed order
   only; no key or value changes.
4. `Disconnect { to }`: removes the argument or list item named by `to`, as in step 2.
5. `SetLiteral { key, value }`: a const node takes `value` (its type must equal the node's inferred type); a param node takes
   `value` as its default (`err:generator.param_out_of_range` by §3.2 of `instances-and-versioning.md`).
6. `MoveNode { key, pos }`: set `layout[key] = pos`. No source change.

After all edits: drop every layout entry whose key is not a node; print the graph canonically; validate it (`graph-model.md` §8).
If the canonical text equals the latest version's `source`, the result is `new_version = false`; otherwise a version `latest + 1` is
appended (`instances-and-versioning.md` §2.2). A `Connect` that would form a dependency cycle is `err:generator.forward_reference`
after the move, because the move is not possible through a cycle.

The result is determined by the generator record and the edit list alone: no randomness and no clock are used (contracts §12).

```noema gen.GraphEdit
def gen.GraphEdit :: u64 -> u64 -> array(graph_edit).
gen.GraphEdit(Seed, Case) :=
    array.generate(rand.range(Seed, Case, 0, 8), gen.graph_edit_at(Seed, Case)).

def gen.graph_edit_at :: u64 -> u64 -> u64 -> graph_edit.
gen.graph_edit_at(Seed, Case, I) :=
    rand.pick(seed.derive(Seed, "kind"), Case * 16 + I,
        [AddNode(Const(Int(rand.range(seed.derive(Seed, "lit"), Case * 16 + I, 0, 1000))), gen.graph_pos(Seed, Case, I)),
         DeleteNode(gen.graph_key(Seed, Case, I)),
         Connect(gen.graph_key(Seed, Case, I), GenPort(gen.graph_key(seed.derive(Seed, "to"), Case, I), "a", None())),
         Disconnect(GenPort(gen.graph_key(seed.derive(Seed, "to"), Case, I), "a", None())),
         SetLiteral(gen.graph_key(Seed, Case, I), Int(rand.range(seed.derive(Seed, "lit"), Case * 16 + I, 0, 1000))),
         MoveNode(gen.graph_key(Seed, Case, I), gen.graph_pos(Seed, Case, I))]).

def gen.graph_key :: u64 -> u64 -> u64 -> str.
gen.graph_key(Seed, Case, I) := str.concat("n", u64.decimal(rand.range(seed.derive(Seed, "key"), Case * 16 + I, 0, 15))).

def gen.graph_pos :: u64 -> u64 -> u64 -> pair(i32, i32).
gen.graph_pos(Seed, Case, I) :=
    pair(rand.range(seed.derive(Seed, "x"), Case * 16 + I, 0, 400), rand.range(seed.derive(Seed, "y"), Case * 16 + I, 0, 400)).
```

`gen.GraphEdit` is the list of edits of AC-SYN-020.3: zero to eight edits drawn from the six kinds, with keys among `n0` to `n15`. The criterion applies the list to random valid graphs, which are not generated here (they are an input of the test, not a payload), so some edits name nodes that the graph lacks and are refused; the criterion compares two applications of the same list.

### cmd:generator.instance_create — Add an instance to a document

- **Satisfies:** REQ-SYN-020, REQ-SYN-022, REQ-SYN-023
- **Gating:** REQ-SCN-109, REQ-SCN-213, REQ-SCN-318, REQ-SCN-501, REQ-SCN-512, REQ-SYN-020, REQ-SYN-022, REQ-SYN-023, REQ-SYN-038
- **Effects:** eff:Job: the Job is the `GeneratorEval` evaluation of the new instance (`instances-and-versioning.md` section 5.3)
- **Limits:** limit.instance_label_bytes_max
- **Payload:** `InstanceCreate { document: Id<Document>, generator: Id<Generator>, version: Option<u32>, overrides: ParamMap, seed: u64, label: SmolStr }`. `seed` is supplied by the caller. `generator` may be a native library id; `version` is then `None` or `1` (`libraries-and-mounts.md` §3, N2).
- **Result:** `{ instance: Id<GeneratorInstance> }`. The instance id is allocated by the authored-id rule (contracts §6.2).
- **Errors:** `err:document.not_found`, `err:generator.not_found`; `err:generator.unknown_version`; `err:generator.unknown_name`;
  `err:generator.type_mismatch`; `err:generator.non_finite`; `err:generator.param_out_of_range`; `err:generator.limit_exceeded`. The validation codes are `err:generator.unknown_name`, `err:generator.type_mismatch`, `err:generator.non_finite`, `err:generator.param_out_of_range` and `err:generator.limit_exceeded`, in the order of the table of `instances-and-versioning.md` section 3.2.
- **Undo:** Removes the instance.
- **Surfaces:** MCP `generator_instance_create`; CLI `eidovra generator instance-create`; UI: the scene and asset panels, owned by UI.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-020` |
| 2 | `\+ map.has(syn.generators(State), Generator)` | `err:generator.not_found` | `REQ-SYN-020` |
| 3 | `syn.version_unknown(State, Generator, Version)` | `err:generator.unknown_version` | `AC-SYN-038.3`, `REQ-SYN-020` |
| 4 | `syn.override_error(syn.resolved_version(State, Generator, Version), Overrides) == Some(err:generator.unknown_name)` | `err:generator.unknown_name` | `AC-SYN-020.2` |
| 5 | `syn.override_error(syn.resolved_version(State, Generator, Version), Overrides) == Some(err:generator.type_mismatch)` | `err:generator.type_mismatch` | `AC-SYN-020.2` |
| 6 | `syn.override_error(syn.resolved_version(State, Generator, Version), Overrides) == Some(err:generator.non_finite)` | `err:generator.non_finite` | `AC-SYN-020.2` |
| 7 | `syn.override_error(syn.resolved_version(State, Generator, Version), Overrides) == Some(err:generator.param_out_of_range)` | `err:generator.param_out_of_range` | `AC-SYN-020.2` |
| 8 | `syn.override_error(syn.resolved_version(State, Generator, Version), Overrides) == Some(err:generator.limit_exceeded)` | `err:generator.limit_exceeded` | `AC-SYN-020.2` |
| 9 | `str.bytes(Label) > limit.instance_label_bytes_max` | `err:generator.limit_exceeded` | `REQ-SYN-020` |
| 10 | `true` | `ok(syn.instance_created_state(State, Document, Generator, Version, Overrides, Seed, Label), InstanceCreated(syn.new_instance_id(State)), [Job(syn.eval_request(syn.instance_created_state(State, Document, Generator, Version, Overrides, Seed, Label), Document, syn.new_instance_id(State)))])` | `REQ-SYN-020`, `REQ-SYN-022`, `REQ-SYN-023` |

```noema syn.generator_instance_create
def syn.version_unknown :: app_state -> id(generator) -> option(u32) -> bool.
syn.version_unknown(State, Generator, None()) := false.
syn.version_unknown(State, Generator, Some(V)) :=
    V < 1 or V > syn.latest_version(map.get(syn.generators(State), Generator))
    or (syn.is_native(Generator) and V \== 1).

def syn.resolved_version :: app_state -> id(generator) -> option(u32) -> u32.
syn.resolved_version(State, Generator, None()) := syn.latest_version(map.get(syn.generators(State), Generator)).
syn.resolved_version(State, Generator, Some(V)) := V.

def syn.override_error :: u32 -> map(str, gen_value) -> option(error_code).
syn.override_error(Version, Overrides) :=
    array.first_some(array.map(syn.entry_error(Version), map.entries(Overrides))).

def syn.entry_error :: u32 -> pair(str, gen_value) -> option(error_code).
syn.entry_error(Version, Entry) :=
    ((\+ param.declared(Version, pair.name(Entry))) -> Some(err:generator.unknown_name)
    ; (\+ param.type_equal(Version, pair.name(Entry), pair.value(Entry))) -> Some(err:generator.type_mismatch)
    ; (\+ gen_value.finite(pair.value(Entry))) -> Some(err:generator.non_finite)
    ; (\+ param.in_range(Version, pair.name(Entry), pair.value(Entry))) -> Some(err:generator.param_out_of_range)
    ; (\+ gen_value.str_within_limit(pair.value(Entry))) -> Some(err:generator.limit_exceeded)
    ; None()).
```

`syn.entry_error` lists the checks of the table of `instances-and-versioning.md` section 3.2 in the order of that table, and `syn.override_error` takes the entries in ascending key order (contracts section 2 rule 7); for each entry the checks of the table of 3.2 run in the order of that table, and the first failing entry decides. For a native library the validation is that of the version 1 record. The effect `Job` is the evaluation of the new instance (`instances-and-versioning.md` section 5.3), requested before the history entry is appended.

### cmd:generator.instance_set_params — Change parameter overrides

- **Satisfies:** REQ-SYN-020, REQ-SYN-022
- **Gating:** REQ-EDIT-012, REQ-PERF-017, REQ-SCN-109, REQ-SCN-213, REQ-SYN-020, REQ-SYN-022
- **Effects:** eff:Job: one `GeneratorEval` job for the instance's new run key
- **Limits:** none
- **Payload:** `InstanceSetParams { document: Id<Document>, instance: Id<GeneratorInstance>, set: ParamMap, unset: Vec<SmolStr> }`. `unset` names parameters that return to their default.
- **Result:** `()`.
- **Errors:** `err:document.not_found`, `err:generator.instance_not_found`; the validation errors of `instances-and-versioning.md` §3.2 for each `set` entry.
  A name in `unset` that is not a parameter is `err:generator.unknown_name`. The validation codes are `err:generator.unknown_name`, `err:generator.type_mismatch`, `err:generator.non_finite`, `err:generator.param_out_of_range` and `err:generator.limit_exceeded`.
- **Undo:** Restores the previous overrides.
- **Surfaces:** MCP `generator_instance_set_params`; CLI `eidovra generator instance-set-params`; UI: instance inspector, owned by UI.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-020` |
| 2 | `\+ generator_instance.exists(State, Document, Instance)` | `err:generator.instance_not_found` | `REQ-SYN-020` |
| 3 | `syn.override_error(syn.instance_version(State, Document, Instance), Set) == Some(err:generator.unknown_name)` | `err:generator.unknown_name` | `AC-SYN-020.2` |
| 4 | `syn.override_error(syn.instance_version(State, Document, Instance), Set) == Some(err:generator.type_mismatch)` | `err:generator.type_mismatch` | `AC-SYN-020.2` |
| 5 | `syn.override_error(syn.instance_version(State, Document, Instance), Set) == Some(err:generator.non_finite)` | `err:generator.non_finite` | `AC-SYN-020.2` |
| 6 | `syn.override_error(syn.instance_version(State, Document, Instance), Set) == Some(err:generator.param_out_of_range)` | `err:generator.param_out_of_range` | `AC-SYN-020.2` |
| 7 | `syn.override_error(syn.instance_version(State, Document, Instance), Set) == Some(err:generator.limit_exceeded)` | `err:generator.limit_exceeded` | `AC-SYN-020.2` |
| 8 | `syn.unset_unknown(State, Document, Instance, Unset)` | `err:generator.unknown_name` | `REQ-SYN-020` |
| 9 | `true` | `ok(syn.params_set_state(State, Document, Instance, Set, Unset), Unit(), [Job(syn.eval_request(syn.params_set_state(State, Document, Instance, Set, Unset), Document, Instance))])` | `REQ-SYN-020`, `REQ-SYN-022` |

```noema syn.generator_instance_set_params
def syn.params_set_state :: app_state -> id(document) -> id(instance) -> map(str, gen_value) -> array(str) -> app_state.
syn.params_set_state(State, Document, Instance, Set, Unset) :=
    syn.with_overrides(State, Document, Instance,
        map.merge(map.remove_all(syn.instance_overrides(State, Document, Instance), Unset), Set)).
```

The `set` errors come before the `unset` error, in the order of the payload fields, and a name in both `unset` and `set` is applied as unset then set, so the set value wins. The job is requested for the instance's new run key (`instances-and-versioning.md` section 5).

### cmd:generator.instance_set_seed — Change an instance seed

- **Satisfies:** REQ-SYN-020, REQ-SYN-018
- **Gating:** REQ-SYN-018, REQ-SYN-020
- **Effects:** eff:Job: one `GeneratorEval` job
- **Limits:** none
- **Payload:** `InstanceSetSeed { document: Id<Document>, instance: Id<GeneratorInstance>, seed: u64 }`.
- **Result:** `()`.
- **Errors:** `err:document.not_found`, `err:generator.instance_not_found`.
- **Undo:** Restores the previous seed.
- **Surfaces:** MCP `generator_instance_set_seed`; CLI `eidovra generator instance-set-seed`; UI: instance inspector, owned by UI.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-020` |
| 2 | `\+ generator_instance.exists(State, Document, Instance)` | `err:generator.instance_not_found` | `REQ-SYN-020` |
| 3 | `true` | `ok(syn.seed_set_state(State, Document, Instance, Seed), Unit(), [Job(syn.eval_request(syn.seed_set_state(State, Document, Instance, Seed), Document, Instance))])` | `REQ-SYN-018`, `REQ-SYN-020` |

```noema syn.generator_instance_set_seed
def syn.seed_set_state :: app_state -> id(document) -> id(instance) -> u64 -> app_state.
syn.seed_set_state(State, Document, Instance, Seed) := syn.with_seed(State, Document, Instance, Seed).
```

### cmd:generator.instance_set_version — Pin an instance to a version

- **Satisfies:** REQ-SYN-021
- **Gating:** REQ-SYN-021, REQ-SYN-042
- **Effects:** eff:Job: one `GeneratorEval` job, except for a target equal to the pinned version (no job)
- **Limits:** none
- **Payload:** `InstanceSetVersion { document: Id<Document>, instance: Id<GeneratorInstance>, version: u32 }`.
- **Result:** `()`. A target equal to the pinned version is a no-op: it returns `()`, changes no state, records no undo step and
  emits no job (AC-SYN-021.2).
- **Errors:** `err:document.not_found`, `err:generator.instance_not_found`; `err:generator.unknown_version`; `err:generator.version_downgrade`;
  `err:generator.migration_invalid` (a migration block of the chain breaks M1 to M4, which validity prevents for stored versions,
  `instances-and-versioning.md` §4.4); and the validation errors of `instances-and-versioning.md` §3.2 for the first override that the
  target version does not accept after migration. The validation codes are `err:generator.unknown_name`, `err:generator.type_mismatch`, `err:generator.non_finite`, `err:generator.param_out_of_range` and `err:generator.limit_exceeded`.
- **Undo:** Restores the previous version and overrides.
- **Surfaces:** MCP `generator_instance_set_version`; CLI `eidovra generator instance-set-version`; UI: instance inspector, owned by UI.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-021` |
| 2 | `\+ generator_instance.exists(State, Document, Instance)` | `err:generator.instance_not_found` | `REQ-SYN-021` |
| 3 | `Version == syn.instance_version(State, Document, Instance)` | `ok(State, Unit(), [])` | `AC-SYN-021.2`, `REQ-SYN-021` |
| 4 | `Version < 1 or Version > syn.latest_version(map.get(syn.generators(State), syn.instance_generator(State, Document, Instance)))` | `err:generator.unknown_version` | `REQ-SYN-021` |
| 5 | `Version < syn.instance_version(State, Document, Instance)` | `err:generator.version_downgrade` | `AC-SYN-021.2`, `REQ-SYN-021` |
| 6 | `syn.migration_error(State, Document, Instance, Version) == Some(err:generator.migration_invalid)` | `err:generator.migration_invalid` | `AC-SYN-042.4`, `REQ-SYN-021` |
| 7 | `syn.migration_error(State, Document, Instance, Version) == Some(err:generator.unknown_name)` | `err:generator.unknown_name` | `AC-SYN-042.4`, `AC-SYN-020.2` |
| 8 | `syn.migration_error(State, Document, Instance, Version) == Some(err:generator.type_mismatch)` | `err:generator.type_mismatch` | `AC-SYN-042.4`, `AC-SYN-020.2` |
| 9 | `syn.migration_error(State, Document, Instance, Version) == Some(err:generator.non_finite)` | `err:generator.non_finite` | `AC-SYN-042.4`, `AC-SYN-020.2` |
| 10 | `syn.migration_error(State, Document, Instance, Version) == Some(err:generator.param_out_of_range)` | `err:generator.param_out_of_range` | `AC-SYN-042.4`, `AC-SYN-020.2` |
| 11 | `syn.migration_error(State, Document, Instance, Version) == Some(err:generator.limit_exceeded)` | `err:generator.limit_exceeded` | `AC-SYN-042.4`, `AC-SYN-020.2` |
| 12 | `true` | `ok(syn.version_set_state(State, Document, Instance, Version), Unit(), [Job(syn.eval_request(syn.version_set_state(State, Document, Instance, Version), Document, Instance))])` | `REQ-SYN-021` |

```noema syn.generator_instance_set_version
def syn.migration_error :: app_state -> id(document) -> id(instance) -> u32 -> option(error_code).
def syn.version_set_state :: app_state -> id(document) -> id(instance) -> u32 -> app_state.
```

Row 2 is the no-op of AC-SYN-021.2: the state is returned unchanged, no job is emitted and no history entry is recorded, so the effect list is empty. `syn.migration_error` is the first failure of the migration chain of `instances-and-versioning.md` section 4.2 (a rule M1 to M4 break is `migration_invalid`, and no other failure is, section 4.4), then of the validation of section 3.2 for the first override that the target version does not accept after migration; `syn.version_set_state` applies that chain and sets `version`.

Algorithm: when the target equals the pinned version, return `()`; otherwise apply the migration chain of `instances-and-versioning.md` §4.2; validate the result (§4.4); set `version`.

### cmd:generator.instance_delete — Remove an instance

- **Satisfies:** REQ-SYN-020
- **Gating:** REQ-SYN-020
- **Effects:** none
- **Limits:** none
- **Payload:** `InstanceDelete { document: Id<Document>, instance: Id<GeneratorInstance> }`.
- **Result:** `()`.
- **Errors:** `err:document.not_found`, `err:generator.instance_not_found`.
- **Undo:** Restores the instance with its overrides and seed.
- **Surfaces:** MCP `generator_instance_delete`; CLI `eidovra generator instance-delete`; UI: scene and asset panels, owned by UI.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-020` |
| 2 | `\+ generator_instance.exists(State, Document, Instance)` | `err:generator.instance_not_found` | `REQ-SYN-020` |
| 3 | `true` | `ok(syn.instance_deleted_state(State, Document, Instance), Unit(), [])` | `REQ-SYN-020` |

```noema syn.generator_instance_delete
def syn.instance_deleted_state :: app_state -> id(document) -> id(instance) -> app_state.
syn.instance_deleted_state(State, Document, Instance) := syn.with_instance_removed(State, Document, Instance).
```

The mount command `cmd:generator.instance_mount` (the `InstanceMount` variant of §2) is defined in `libraries-and-mounts.md` §5, with
its payload, errors, undo and surfaces.

### cmd:generator.evaluate — Evaluate an instance

- **Satisfies:** REQ-SYN-023, REQ-SYN-020
- **Gating:** REQ-SYN-020, REQ-SYN-023, REQ-SYN-036
- **Effects:** eff:Job: one `GeneratorEval` job
- **Limits:** none
- **Payload:** `Evaluate { document: Id<Document>, instance: Id<GeneratorInstance>, limits: Option<ResourceLimits>, library_budgets: OrdMap<SmolStr, u64> }`. `limits` may only lower the defaults (`limits-and-fuel.md` §2).
  `library_budgets` lowers the declared budgets of a native generator library for this run (`limits-and-fuel.md` §2.1); it is
  empty for an Eidos generator, and the empty map is the default.
- **Result:** `{ job: JobId }`, or `{ job: null }` when the status is already `Current`.
- **Errors:** `err:document.not_found`, `err:generator.instance_not_found`; `err:generator.limit_exceeded` when `limits` is outside its bounds; and when
  a requested budget of `library_budgets` is above the upper bound the library declares (details `limit` = the budget name,
  `value` = the requested budget, `max` = the declared upper bound; a raised value is never clamped and never accepted); the
  request is refused before any work is done; `err:generator.unknown_name` when `library_budgets` names a budget the library does
  not declare.
- **Undo:** None. Evaluation changes only the derived store, and derived data is never undone (`contracts.md` §3).
- **Surfaces:** MCP `generator_evaluate`; CLI `eidovra generator evaluate`; UI: `ui:panel.generation_params` (its Re-run control);
  the viewport also requests evaluation as needed.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-023` |
| 2 | `\+ generator_instance.exists(State, Document, Instance)` | `err:generator.instance_not_found` | `REQ-SYN-020` |
| 3 | `syn.limits_out_of_bounds(Limits) or syn.budget_above_declared(State, Document, Instance, LibraryBudgets)` | `err:generator.limit_exceeded` | `AC-SYN-036.1`, `REQ-SYN-036` |
| 4 | `syn.budget_unknown(State, Document, Instance, LibraryBudgets)` | `err:generator.unknown_name` | `AC-SYN-036.1`, `REQ-SYN-036` |
| 5 | `syn.status(State, Document, Instance) == status.current` | `ok(State, Evaluated(None()), [])` | `REQ-SYN-023`, `REQ-SYN-020` |
| 6 | `true` | `ok(State, Evaluated(Some(syn.job_of(State, Document, Instance))), [Job(syn.eval_request(State, Document, Instance))])` | `REQ-SYN-023`, `REQ-SYN-020` |

```noema syn.generator_evaluate
def syn.limits_out_of_bounds :: option(resource_limits) -> bool.
def syn.budget_above_declared :: app_state -> id(document) -> id(instance) -> map(str, u64) -> bool.
def syn.budget_unknown :: app_state -> id(document) -> id(instance) -> map(str, u64) -> bool.
def syn.job_of :: app_state -> id(document) -> id(instance) -> id(job).
def syn.status :: app_state -> id(document) -> id(instance) -> instance_status.
```

An evaluation changes only the derived store and is never undone (`contracts.md` section 3), so no history entry is appended and the effect list holds the one `Job`. A request that is refused emits nothing: the checks are made before any work is done. `syn.limits_out_of_bounds` holds when a limit is above the default of `limits-and-fuel.md` section 2 or below its minimum, and `syn.budget_above_declared` when a requested budget is above the upper bound the library declares (`limits-and-fuel.md` section 2.1); a raised value is never clamped.

### cmd:variation.create — Create a variation set

- **Satisfies:** REQ-SYN-025, REQ-SYN-026
- **Gating:** REQ-SCN-501, REQ-SCN-512, REQ-SYN-025, REQ-SYN-026
- **Effects:** none
- **Limits:** limit.variation_count_min, limit.variation_count_max, limit.variation_param_name_bytes_max, limit.variation_varied_max
- **Payload:** `Create { document: Id<Document>, definition: VariationDefinition }`.
- **Result:** `{ set: Id<VariationSet> }`.
- **Errors:** `err:document.not_found`, `err:variation.name_taken`, `err:variation.invalid_count`, `err:variation.locked_param`, `err:variation.too_many_varied`,
  `err:variation.name_too_long`, `err:variation.invalid_distribution`, `err:generator.instance_not_found`, `err:generator.unknown_name`.
- **Undo:** Removes the set.
- **Surfaces:** MCP `variation_create`; CLI `eidovra variation create`; UI: variation panel, owned by UI.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-025` |
| 2 | `variation.count(Definition) < limit.variation_count_min or variation.count(Definition) > limit.variation_count_max` | `err:variation.invalid_count` | `AC-SYN-025.1`, `REQ-SYN-025` |
| 3 | `\+ generator_instance.exists(State, Document, variation.base(Definition))` | `err:generator.instance_not_found` | `AC-SYN-025.1`, `REQ-SYN-025` |
| 4 | `syn.definition_unknown_param(State, Document, Definition)` | `err:generator.unknown_name` | `AC-SYN-025.1`, `REQ-SYN-025` |
| 5 | `syn.definition_locked_param(Definition)` | `err:variation.locked_param` | `AC-SYN-025.1`, `REQ-SYN-025` |
| 6 | `map.size(variation.varied(Definition)) > limit.variation_varied_max` | `err:variation.too_many_varied` | `AC-SYN-025.1`, `REQ-SYN-025` |
| 7 | `syn.definition_name_too_long(Definition)` | `err:variation.name_too_long` | `AC-SYN-025.1`, `REQ-SYN-025` |
| 8 | `syn.definition_bad_distribution(State, Document, Definition)` | `err:variation.invalid_distribution` | `AC-SYN-025.1`, `REQ-SYN-026` |
| 9 | `syn.set_name_used(State, Document, variation.name(Definition))` | `err:variation.name_taken` | `AC-SYN-025.1`, `REQ-SYN-025` |
| 10 | `true` | `ok(syn.variation_added_state(State, Document, Definition), Created(syn.new_set_id(State)), [])` | `REQ-SYN-025`, `REQ-SYN-026` |

The rows V1 to V7 are the rules of `variation.md` section 2 in the order of that table; the first failing row decides. Rule V5 has two codes, and the row for `too_many_varied` comes first, as in the `Errors` field. The order is that of the rules V1 to V7, which the `Errors` field does not give.

```noema syn.variation_rules
def syn.variation_sets :: app_state -> id(document) -> map(id(variation_set), variation_set).
def syn.definition_unknown_param :: app_state -> id(document) -> variation_definition -> bool.
def syn.definition_locked_param :: variation_definition -> bool.
def syn.definition_name_too_long :: variation_definition -> bool.
syn.definition_name_too_long(D) := array.any(map.keys(variation.varied(D)), syn.bytes_over(limit.variation_param_name_bytes_max)).

def syn.bytes_over :: u64 -> str -> bool.
syn.bytes_over(Max, Name) := str.bytes(Name) > Max.

def syn.definition_bad_distribution :: app_state -> id(document) -> variation_definition -> bool.
def syn.set_name_used :: app_state -> id(document) -> str -> bool.
def syn.set_name_used_by_other :: app_state -> id(document) -> id(variation_set) -> str -> bool.
def syn.variation_added_state :: app_state -> id(document) -> variation_definition -> app_state.
def syn.variation_replaced_state :: app_state -> id(document) -> id(variation_set) -> variation_definition -> app_state.
def syn.member_count :: app_state -> id(document) -> id(variation_set) -> u32.
def syn.member_status :: app_state -> id(document) -> id(variation_set) -> u32 -> variation_member_status.
def syn.member_materialized :: app_state -> id(document) -> id(variation_set) -> u32 -> bool.
def syn.member_job_requests :: app_state -> id(document) -> id(variation_set) -> option(array(u32)) -> array(job_request).
def syn.materialized_state :: app_state -> id(document) -> id(variation_set) -> array(u32) -> app_state.
def syn.materialized_ids :: app_state -> id(document) -> id(variation_set) -> array(u32) -> array(id(instance)).
```

### cmd:variation.update — Replace a variation set's definition

- **Satisfies:** REQ-SYN-025
- **Gating:** REQ-SYN-025
- **Effects:** none
- **Limits:** limit.variation_count_min, limit.variation_count_max, limit.variation_varied_max
- **Payload:** `Update { document: Id<Document>, set: Id<VariationSet>, definition: VariationDefinition }`. The definition replaces the previous one as a whole.
- **Result:** `()`.
- **Errors:** `err:document.not_found`, `err:variation.not_found`, and every error of `cmd:variation.create`: `err:variation.name_taken`, `err:variation.invalid_count`, `err:variation.locked_param`, `err:variation.too_many_varied`, `err:variation.name_too_long`, `err:variation.invalid_distribution`, `err:generator.instance_not_found`, `err:generator.unknown_name`.
- **Undo:** Restores the previous definition.
- **Surfaces:** MCP `variation_update`; CLI `eidovra variation update`; UI: variation panel, owned by UI.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-025` |
| 2 | `\+ map.has(syn.variation_sets(State, Document), Set)` | `err:variation.not_found` | `REQ-SYN-025` |
| 3 | `variation.count(Definition) < limit.variation_count_min or variation.count(Definition) > limit.variation_count_max` | `err:variation.invalid_count` | `AC-SYN-025.1`, `REQ-SYN-025` |
| 4 | `\+ generator_instance.exists(State, Document, variation.base(Definition))` | `err:generator.instance_not_found` | `AC-SYN-025.1`, `REQ-SYN-025` |
| 5 | `syn.definition_unknown_param(State, Document, Definition)` | `err:generator.unknown_name` | `AC-SYN-025.1`, `REQ-SYN-025` |
| 6 | `syn.definition_locked_param(Definition)` | `err:variation.locked_param` | `AC-SYN-025.1`, `REQ-SYN-025` |
| 7 | `map.size(variation.varied(Definition)) > limit.variation_varied_max` | `err:variation.too_many_varied` | `AC-SYN-025.1`, `REQ-SYN-025` |
| 8 | `syn.definition_name_too_long(Definition)` | `err:variation.name_too_long` | `AC-SYN-025.1`, `REQ-SYN-025` |
| 9 | `syn.definition_bad_distribution(State, Document, Definition)` | `err:variation.invalid_distribution` | `AC-SYN-025.1`, `REQ-SYN-026` |
| 10 | `syn.set_name_used_by_other(State, Document, Set, variation.name(Definition))` | `err:variation.name_taken` | `AC-SYN-025.1`, `REQ-SYN-025` |
| 11 | `true` | `ok(syn.variation_replaced_state(State, Document, Set, Definition), Unit(), [])` | `REQ-SYN-025` |

The rows after row 2 are those of `cmd:variation.create`; the name check of rule V7 is made among the other sets, so the set being replaced never takes its own name as taken.

### cmd:variation.delete — Remove a variation set

- **Satisfies:** REQ-SYN-025
- **Gating:** REQ-SYN-025
- **Effects:** none
- **Limits:** none
- **Payload:** `Delete { document: Id<Document>, set: Id<VariationSet> }`.
- **Result:** `()`.
- **Errors:** `err:document.not_found`, `err:variation.not_found`.
- **Undo:** Restores the set.
- **Surfaces:** MCP `variation_delete`; CLI `eidovra variation delete`; UI: variation panel, owned by UI.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-025` |
| 2 | `\+ map.has(syn.variation_sets(State, Document), Set)` | `err:variation.not_found` | `REQ-SYN-025` |
| 3 | `true` | `ok(syn.with_variation_sets(State, Document, map.remove(syn.variation_sets(State, Document), Set)), Unit(), [])` | `REQ-SYN-025` |

### cmd:variation.generate — Evaluate members of a set

- **Satisfies:** REQ-SYN-027, REQ-SYN-023
- **Gating:** REQ-SYN-023, REQ-SYN-027
- **Effects:** eff:Job: one `GeneratorEval` job per member
- **Limits:** none
- **Payload:** `Generate { document: Id<Document>, set: Id<VariationSet>, members: Option<Vec<u32>> }`. `None` means all members `0..count`.
- **Result:** `{ jobs: Vec<JobId> }`, one per member whose status is not `Current`, in index order.
- **Errors:** `err:document.not_found`, `err:variation.not_found`; `err:variation.member_out_of_range` for any index outside `0..count`.
- **Undo:** None (derived data).
- **Surfaces:** MCP `variation_generate`; CLI `eidovra variation generate`; UI: variation panel, owned by UI.
- **Effects:** one `Effect::Job` of kind `GeneratorEval` per member (`variation.md` §4).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-027` |
| 2 | `\+ map.has(syn.variation_sets(State, Document), Set)` | `err:variation.not_found` | `REQ-SYN-027` |
| 3 | `syn.members_out_of_range(State, Document, Set, Members)` | `err:variation.member_out_of_range` | `REQ-SYN-027`, `AC-SYN-025.1` |
| 4 | `true` | `ok(State, Jobs(syn.member_job_ids(State, Document, Set, Members)), [Job(each(syn.member_job_requests(State, Document, Set, Members)))])` | `REQ-SYN-027`, `REQ-SYN-023` |

```noema syn.variation_generate
def syn.members_out_of_range :: app_state -> id(document) -> id(variation_set) -> option(array(u32)) -> bool.
syn.members_out_of_range(State, Document, Set, None()) := false.
syn.members_out_of_range(State, Document, Set, Some(L)) := array.any(L, syn.index_out_of_count(syn.member_count(State, Document, Set))).

def syn.index_out_of_count :: u32 -> u32 -> bool.
syn.index_out_of_count(Count, K) := K >= Count.

def syn.member_job_ids :: app_state -> id(document) -> id(variation_set) -> option(array(u32)) -> array(id(job)).
```

A member whose status is `Current` has no job; the jobs and the effects are in ascending index order (the term `each(Requests)` stands for one `Job` effect per request of the array, in array order: the effect list of a command with a variable number of effects has no other cell form), one per member whose status is not `Current` (the `Result` field). `None` means every index of `0..count`. A generation changes only derived data, so no history entry is appended (`Undo: None`).

### cmd:variation.materialize — Create instances from members

- **Satisfies:** REQ-SYN-027, REQ-SYN-025
- **Gating:** REQ-SCN-501, REQ-SCN-512, REQ-SYN-025, REQ-SYN-027
- **Effects:** none
- **Limits:** none
- **Payload:** `Materialize { document: Id<Document>, set: Id<VariationSet>, members: Vec<u32> }`.
- **Result:** `{ instances: Vec<Id<GeneratorInstance>> }`, in the order of `members`.
- **Errors:** `err:document.not_found`, `err:variation.not_found`; `err:variation.member_out_of_range`; `err:variation.already_materialized` (details
  `index`, `instance`) for a member that the document already holds as an instance (`variation.md` §5). The whole list is checked
  before any instance is created, so a failing list creates nothing.
- **Undo:** Removes the created instances as one transaction.
- **Surfaces:** MCP `variation_materialize`; CLI `eidovra variation materialize`; UI: variation panel, owned by UI.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-027` |
| 2 | `\+ map.has(syn.variation_sets(State, Document), Set)` | `err:variation.not_found` | `REQ-SYN-027` |
| 3 | `array.any(Members, syn.index_out_of_count(syn.member_count(State, Document, Set)))` | `err:variation.member_out_of_range` | `REQ-SYN-027` |
| 4 | `array.any(Members, syn.member_materialized(State, Document, Set)) or array.has_repeat(Members)` | `err:variation.already_materialized` | `AC-SYN-027.3`, `REQ-SYN-027` |
| 5 | `true` | `ok(syn.materialized_state(State, Document, Set, Members), Materialized(syn.materialized_ids(State, Document, Set, Members)), [])` | `REQ-SYN-025`, `REQ-SYN-027`, `AC-SYN-027.2` |

The whole list is checked before any instance is created, so a refused list creates nothing; the created instances have `generator` and `version` of the base, and the overrides, seed and label of `variation.md` section 5.

Algorithm: for each index, compute `member(set, base, version, k)` (`variation.md` §3), check that no instance of the document
has the same generator, version, overrides and seed (`variation.md` §5), and create an instance with the rules of
`variation.md` §5. The created instances are authored data.

## 4. Queries

### qry:generator.list — List library generators

- **Satisfies:** REQ-SYN-028
- **Gating:** REQ-SCN-109, REQ-SYN-028, REQ-SYN-038
- **Limits:** none
- **Parameters:** `{ project: Id<Project> }`.
- **Result:** `Vec<GeneratorSummary>` in ascending id order. The fourteen native libraries come first, because their replica is 0 (`libraries-and-mounts.md` §3, N1). The `origin` field tells native libraries from Eidos generators; no filter is needed.
- **Errors:** `err:project.not_found` (the project does not exist), none beyond the envelope.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-SYN-028` |
| 2 | `true` | `ok(array.sort_by_id(array.map(syn.summary_of, map.values(syn.generators(State)))))` | `REQ-SYN-028`, `AC-SYN-038.1` |

```noema syn.generator_list
def syn.summary_of :: generator -> generator_summary.
syn.summary_of(G) := GeneratorSummary(generator.id(G), generator.name(G), syn.latest_version(G), syn.instance_total(G), generator.origin(G)).
def syn.instance_total :: generator -> u64.
```

The order is ascending id; the native libraries come first because their replica is 0 (`libraries-and-mounts.md` section 3, N1). Row 1 tests the project: a project that does not exist gives `err:project.not_found`, the code of the project gate (ADR-0092 item 5).

### qry:generator.get — Read a generator version

- **Satisfies:** REQ-SYN-028
- **Gating:** REQ-SYN-028
- **Limits:** none
- **Parameters:** `{ generator: Id<Generator>, version: Option<u32> }`; `version` None means the latest.
- **Result:** the `GeneratorVersion` (`instances-and-versioning.md` §2) including its `params` and `outputs`.
- **Errors:** `err:generator.not_found`, `err:generator.unknown_version`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(syn.generators(State), Generator)` | `err:generator.not_found` | `REQ-SYN-028` |
| 2 | `syn.version_unknown(State, Generator, Version)` | `err:generator.unknown_version` | `REQ-SYN-028` |
| 3 | `true` | `ok(syn.version_record(State, Generator, Version))` | `REQ-SYN-028` |

`syn.version_unknown` is the accessor of `cmd:generator.instance_create`; `version` `None` is the latest version, and the version record includes `params` and `outputs`.

### qry:generator.check — Check a source without storing it

- **Satisfies:** REQ-SYN-028, REQ-SYN-004
- **Gating:** REQ-SYN-004, REQ-SYN-028, REQ-SYN-042
- **Limits:** none
- **Parameters:** `{ source: SmolStr }`.
- **Result:** `Vec<GenError>` of `errors.md` §2: every error that the check finds, with spans and graph paths, at most one per node
  (the one of the earliest rule below). The order is the validity order of `graph-model.md` §8: first by rule in the order G10, G1, G2, G3,
  G4, G5, G6, G7, G8, G9, and within one rule by declaration order of the node (a pre-order walk of the source). An empty vector means
  the source is valid. The first entry equals the error that validation returns (`errors.md` §6), for every source, including a
  source whose violations are not in declaration order: a G1 violation on line 5 precedes a G2 violation on line 2 (AC-SYN-042.1).
- **Errors:** none; a source that fails to parse returns a single syntax error in the vector.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(syn.check_errors(Source))` | `REQ-SYN-004`, `AC-SYN-042.1` |

```noema syn.generator_check
def syn.check_errors :: str -> array(gen_error).
```

`syn.check_errors(Source)` is the vector of `Result`: every violation of the validity order of `graph-model.md` section 8, one per node at most, ordered by rule in the order G10, G1, G2, G3, G4, G5, G6, G7, G8, G9 and within a rule by declaration order; a source that fails to parse gives the vector of its single syntax error. Its first entry equals `syn.first_error(Source)` (AC-SYN-042.1).

### qry:generator.format — Canonical text of a source

- **Satisfies:** REQ-SYN-004
- **Gating:** REQ-SYN-004, REQ-SYN-007
- **Limits:** none
- **Parameters:** `{ source: SmolStr }`.
- **Result:** `String`: `print(G)` (`syntax.md` §8.1). Idempotent: formatting the result returns it unchanged.
- **Errors:** the parse and validity errors of the source. The codes are `err:generator.syntax`, `err:generator.unsupported_language_version`, `err:generator.duplicate_name`, `err:generator.unknown_name`, `err:generator.forward_reference`, `err:generator.unknown_op`, `err:generator.missing_argument`, `err:generator.unknown_argument`, `err:generator.duplicate_argument`, `err:generator.type_mismatch`, `err:generator.unit_mismatch`, `err:generator.invalid_literal`, `err:generator.invalid_argument`, `err:generator.non_finite`, `err:generator.limit_exceeded`, `err:generator.no_output`, `err:generator.param_out_of_range`, `err:generator.migration_invalid`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `syn.first_error(Source) == Some(err:generator.syntax)` | `err:generator.syntax` | `REQ-SYN-004`, `REQ-SYN-007` |
| 2 | `syn.first_error(Source) == Some(err:generator.unsupported_language_version)` | `err:generator.unsupported_language_version` | `REQ-SYN-004`, `REQ-SYN-007` |
| 3 | `syn.first_error(Source) == Some(err:generator.duplicate_name)` | `err:generator.duplicate_name` | `REQ-SYN-004`, `REQ-SYN-007` |
| 4 | `syn.first_error(Source) == Some(err:generator.unknown_name)` | `err:generator.unknown_name` | `REQ-SYN-004`, `REQ-SYN-007` |
| 5 | `syn.first_error(Source) == Some(err:generator.forward_reference)` | `err:generator.forward_reference` | `REQ-SYN-004`, `REQ-SYN-007` |
| 6 | `syn.first_error(Source) == Some(err:generator.unknown_op)` | `err:generator.unknown_op` | `REQ-SYN-004`, `REQ-SYN-007` |
| 7 | `syn.first_error(Source) == Some(err:generator.missing_argument)` | `err:generator.missing_argument` | `REQ-SYN-004`, `REQ-SYN-007` |
| 8 | `syn.first_error(Source) == Some(err:generator.unknown_argument)` | `err:generator.unknown_argument` | `REQ-SYN-004`, `REQ-SYN-007` |
| 9 | `syn.first_error(Source) == Some(err:generator.duplicate_argument)` | `err:generator.duplicate_argument` | `REQ-SYN-004`, `REQ-SYN-007` |
| 10 | `syn.first_error(Source) == Some(err:generator.type_mismatch)` | `err:generator.type_mismatch` | `REQ-SYN-004`, `REQ-SYN-007` |
| 11 | `syn.first_error(Source) == Some(err:generator.unit_mismatch)` | `err:generator.unit_mismatch` | `REQ-SYN-004`, `REQ-SYN-007` |
| 12 | `syn.first_error(Source) == Some(err:generator.invalid_literal)` | `err:generator.invalid_literal` | `REQ-SYN-004`, `REQ-SYN-007` |
| 13 | `syn.first_error(Source) == Some(err:generator.invalid_argument)` | `err:generator.invalid_argument` | `REQ-SYN-004`, `REQ-SYN-007` |
| 14 | `syn.first_error(Source) == Some(err:generator.non_finite)` | `err:generator.non_finite` | `REQ-SYN-004`, `REQ-SYN-007` |
| 15 | `syn.first_error(Source) == Some(err:generator.limit_exceeded)` | `err:generator.limit_exceeded` | `REQ-SYN-004`, `REQ-SYN-007` |
| 16 | `syn.first_error(Source) == Some(err:generator.no_output)` | `err:generator.no_output` | `REQ-SYN-004`, `REQ-SYN-007` |
| 17 | `syn.first_error(Source) == Some(err:generator.param_out_of_range)` | `err:generator.param_out_of_range` | `REQ-SYN-004`, `REQ-SYN-007` |
| 18 | `syn.first_error(Source) == Some(err:generator.migration_invalid)` | `err:generator.migration_invalid` | `REQ-SYN-004`, `REQ-SYN-007` |
| 19 | `true` | `ok(syn.canonical(Source))` | `REQ-SYN-007`, `AC-SYN-007.1`, `AC-SYN-007.2` |

`syn.canonical(Source)` is `print(G)`; the result is idempotent (AC-SYN-007.1).

### qry:generator.inspect — Read the graph of an instance's version

- **Satisfies:** REQ-SYN-029, REQ-SYN-033
- **Gating:** REQ-SCN-213, REQ-SCN-512, REQ-SYN-029, REQ-SYN-033
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, instance: Id<GeneratorInstance> }`.
- **Result:** `Vec<NodeView>` in declaration order, including scope nodes with their node paths. No values are returned.
- **Errors:** `err:document.not_found`, `err:generator.instance_not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-029` |
| 2 | `\+ generator_instance.exists(State, Document, Instance)` | `err:generator.instance_not_found` | `REQ-SYN-033` |
| 3 | `true` | `ok(syn.node_views(State, Document, Instance))` | `REQ-SYN-029`, `REQ-SYN-033` |

```noema syn.generator_inspect
def syn.node_views :: app_state -> id(document) -> id(instance) -> array(node_view).
```

`syn.node_views` lists the nodes of the instance's pinned version in declaration order, scope nodes included with their node paths, and no values.

### qry:generator.output — Read one output value

- **Satisfies:** REQ-SYN-033, REQ-SYN-023
- **Gating:** REQ-SCN-205, REQ-SCN-213, REQ-SCN-318, REQ-SCN-512, REQ-SYN-023, REQ-SYN-033, REQ-SYN-042
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, instance: Id<GeneratorInstance>, output: SmolStr }`.
- **Result:** `GenValue` of the output under the instance's current run key (status `Current`); or the output of the latest run
  (the most recently stored `GenerationOutput` of the instance) when the status is `Stale`, or when the status is `Pending` and an
  earlier output exists (the status is in `qry:generator.status`, so a caller sees that the value is not current).
- **Errors:** `err:document.not_found`, `err:generator.instance_not_found`; `err:generator.unknown_output`; `err:generator.output_not_available` with details
  `key` and `status` when no output is readable: status `NotRun` or `Failed`, or status `Pending` with no earlier output (the
  details `status` is then `Pending`). A `Failed` status with an earlier output is still an error: a failed run is not replaced by
  an older value.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-033` |
| 2 | `\+ generator_instance.exists(State, Document, Instance)` | `err:generator.instance_not_found` | `REQ-SYN-033` |
| 3 | `\+ syn.has_output(State, Document, Instance, Output)` | `err:generator.unknown_output` | `REQ-SYN-033`, `REQ-SYN-042` |
| 4 | `syn.readable_output(State, Document, Instance, Output) == None()` | `err:generator.output_not_available` | `AC-SYN-042.2`, `REQ-SYN-023` |
| 5 | `true` | `ok(syn.readable_value(State, Document, Instance, Output))` | `REQ-SYN-023`, `REQ-SYN-033` |

```noema syn.generator_output
def syn.has_output :: app_state -> id(document) -> id(instance) -> str -> bool.
def syn.latest_run_output :: app_state -> id(document) -> id(instance) -> str -> option(gen_value).
def syn.current_output :: app_state -> id(document) -> id(instance) -> str -> option(gen_value).

def syn.readable_output :: app_state -> id(document) -> id(instance) -> str -> option(gen_value).
syn.readable_output(State, Document, Instance, Output) :=
    (syn.status_kind(State, Document, Instance) == status.current -> syn.current_output(State, Document, Instance, Output)
    ; syn.status_kind(State, Document, Instance) == status.stale -> syn.latest_run_output(State, Document, Instance, Output)
    ; syn.status_kind(State, Document, Instance) == status.pending -> syn.latest_run_output(State, Document, Instance, Output)
    ; None()).

def syn.status_kind :: app_state -> id(document) -> id(instance) -> status_kind.
def syn.readable_value :: app_state -> id(document) -> id(instance) -> str -> gen_value.
```

A `Current` status reads the output of the current run key; `Stale`, and `Pending` with an earlier output, read the output of the latest run (the most recently stored `GenerationOutput`); `Pending` with no earlier output, `NotRun` and `Failed` give no value, and a `Failed` status with an earlier output is still `output_not_available` (the `Errors` field). The details `status` of the error is the status. `syn.latest_run_output` is `None()` when no earlier output exists.

### qry:generator.status — Read an instance's status

- **Satisfies:** REQ-SYN-023, REQ-SYN-033
- **Gating:** REQ-SCN-101, REQ-SCN-109, REQ-SCN-213, REQ-SCN-318, REQ-SCN-512, REQ-SYN-023, REQ-SYN-033
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, instance: Id<GeneratorInstance> }`.
- **Result:** `InstanceStatus` (§1). A `Failed` status carries the `GenError` of the last failed run for the current run key.
- **Errors:** `err:document.not_found`, `err:generator.instance_not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-023` |
| 2 | `\+ generator_instance.exists(State, Document, Instance)` | `err:generator.instance_not_found` | `REQ-SYN-033` |
| 3 | `true` | `ok(syn.status(State, Document, Instance))` | `REQ-SYN-023`, `AC-SYN-023.3`, `REQ-SYN-033` |

A `Failed` status carries the `GenError` of the last failed run for the current run key (`syn.status` is the accessor of `cmd:generator.evaluate`).

### qry:variation.list — List variation sets

- **Satisfies:** REQ-SYN-025
- **Gating:** REQ-SYN-025
- **Limits:** none
- **Parameters:** `{ document: Id<Document> }`.
- **Result:** `Vec<(Id<VariationSet>, SmolStr, u32)>` of id, name and member count, ascending id order.
- **Errors:** `err:document.not_found` (the document is not in the project), none beyond the envelope.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-025` |
| 2 | `true` | `ok(array.sort_by_id(array.map(syn.set_row, map.values(syn.variation_sets(State, Document)))))` | `REQ-SYN-025` |

```noema syn.variation_list
def syn.set_row :: variation_set -> triple(id(variation_set), str, u32).
syn.set_row(S) := triple(variation_set.id(S), variation_set.name(S), variation_set.count(S)).
```

### qry:variation.get — Read a variation set

- **Satisfies:** REQ-SYN-025
- **Gating:** REQ-SYN-025
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, set: Id<VariationSet> }`.
- **Result:** the `VariationSet` (`variation.md` §1).
- **Errors:** `err:document.not_found`, `err:variation.not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-025` |
| 2 | `\+ map.has(syn.variation_sets(State, Document), Set)` | `err:variation.not_found` | `REQ-SYN-025` |
| 3 | `true` | `ok(map.get(syn.variation_sets(State, Document), Set))` | `REQ-SYN-025` |

### qry:variation.member — Read the configuration of one member

- **Satisfies:** REQ-SYN-026
- **Gating:** REQ-SCN-502, REQ-SYN-026
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, set: Id<VariationSet>, index: u32 }`.
- **Result:** `VariationMemberStatus` (`variation.md` §3 and §5): the member configuration and the instance that holds it, if any. Computed without evaluation.
- **Errors:** `err:document.not_found`, `err:variation.not_found`, `err:variation.member_out_of_range`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-026` |
| 2 | `\+ map.has(syn.variation_sets(State, Document), Set)` | `err:variation.not_found` | `REQ-SYN-026` |
| 3 | `Index >= syn.member_count(State, Document, Set)` | `err:variation.member_out_of_range` | `REQ-SYN-026` |
| 4 | `true` | `ok(syn.member_status(State, Document, Set, Index))` | `REQ-SYN-026`, `AC-SYN-027.3` |

### qry:variation.members — Read a range of member configurations

- **Satisfies:** REQ-SYN-026
- **Gating:** REQ-SYN-026
- **Limits:** limit.variation_members_range_max
- **Parameters:** `{ document: Id<Document>, set: Id<VariationSet>, from: u32, to: u32 }`; the half-open range is limited to 64 members.
- **Result:** `Vec<VariationMemberStatus>`, in ascending index order.
- **Errors:** `err:document.not_found`, `err:variation.not_found`, `err:variation.member_out_of_range` (when `to > count` or `from > to`), `err:variation.invalid_count` when `to - from > 64`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-026` |
| 2 | `\+ map.has(syn.variation_sets(State, Document), Set)` | `err:variation.not_found` | `REQ-SYN-026` |
| 3 | `To > syn.member_count(State, Document, Set) or From > To` | `err:variation.member_out_of_range` | `REQ-SYN-026` |
| 4 | `To - From > limit.variation_members_range_max` | `err:variation.invalid_count` | `REQ-SYN-026` |
| 5 | `true` | `ok(syn.member_statuses(State, Document, Set, From, To))` | `REQ-SYN-026` |

```noema syn.variation_members
def syn.member_statuses :: app_state -> id(document) -> id(variation_set) -> u32 -> u32 -> array(variation_member_status).
syn.member_statuses(State, Document, Set, From, To) :=
    array.map(syn.member_status(State, Document, Set), array.range(From, To)).
```

## 5. Requirements and tests

Each command satisfies the requirements listed with it. The MCP and CLI forms are generated (ADR-0010); their conformance is
TEST-SYN-024 in `tests.md`.
