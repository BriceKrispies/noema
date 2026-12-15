# Operations: shared command rules, queries and the validate namespace

Owner: DATA. Command namespaces `asset`, `node`, `component` and `validate` (contracts §9.1; mapping rules
in `architecture/commands.md` §1 and §2). The command definitions are in `commands-asset.md`,
`commands-node.md` and `commands-component.md`. This file fixes what every DATA command shares, the query
definitions, and the requirements on the command contract.

## 1. Shared rules for every DATA command

Every mutating DATA command applies these steps, in this order, inside the pure transition:

1. **Project gate.** `payload.project` must be in `SessionState::open_projects`. The ARCH transition checks this
   before it dispatches to DATA and returns `err:validate.project_not_open` (project-document.md §1.2, ADR-0210).
   An unknown project is `err:project.not_found` (PER).
2. **Document gate.** `payload.document` must be in the project; otherwise `err:document.not_found` (PER).
3. **Payload ingestion.** Names are normalized by checking the grammar (never silently changed), transforms
   and tags are validated, and every id is looked up. Failures return the code of the failing check before any
   state change.
4. **Algorithm.** The command's algorithm (in its own file) builds the new value. Only values the transition
   constructs are mutated (contracts §2 rule 3).
5. **Validation.** The scope of validation after a command is fixed by the table of §1.3, and the rules are those of
   `validation.md`. A violation that the command's own checks did not catch is returned with the code of
   errors.md §2.2 for that rule, and the state is unchanged.
6. **Result.** The new state, the command's result value, and the effects list. A command that changes the state appends, through the transition, one history entry for each document in its `changes`, which records the undo entry of the command
   (PER records the revision from it). A no-op emits an empty effects list.

A no-op (the new value equals the old value) returns `Ok` with an unchanged `ContentHash`, and PER records no
revision (project-document.md §6).

### 1.3 Validation scope per command (DEF-DATA-R1-007)

Let `A` be the asset a command changes, `N` the number of stored nodes of `A` (at most `MAX_NODES_PER_ASSET`), and
`D` the number of documents of the project (at most `MAX_DOCUMENTS_PER_PROJECT`). The scope is the smallest set that
can contain a violation the command introduces.

| Command family | Entities validated | Rules | Cost bound |
|---|---|---|---|
| `node.*`, `component.*` on asset `A` | the stored tree of `A`, its components, and the reference rows whose source is in `A` or whose target is in `A` within the same document (R03, R04, R06 to R11, R23, R25, R26) | INV-DATA-004, 005, 007, 008, 009, 010, 012, 014, 016, 017, 018, 019, 020, 021, 015 for those rows | O(N) node visits, O(N log N) with ordered maps |
| `asset.create` | `A` alone | the same asset rules | O(1) nodes, one node is created |
| `asset.delete` | the rows that name `A`: R17, R21, R33 and R35 across the project (the Reject rows, checked first), and R13, R25 in the document (R19 and R20 are not cascades, ADR-0519) | INV-DATA-015 for those rows | O(D · log N_max) lookups through `AssetLocator` |
| `asset.duplicate` | the copy `A'` alone, plus rows of `A'` (R01 to R11, R23 within the copy) | INV-DATA-004, 007 and 015 for the copy | O(N) |
| `asset.rename` | none beyond the name | INV-DATA-006 | O(1) |
| `asset.set_export_metadata` | the root node's `ExportMeta` component (owner validator, EXP) and the asset's rules | INV-DATA-012, 019, 020 for that component | O(1) plus one owner validation (ADR-0218) |
| import | the imported set and the rows it names outside itself (R05, R17, R18, R21, R22, R29, R31, R33) | INV-DATA-004 to 032 for the import set | O(imported entities · log) |

Acceptance: AC-DATA-034.4 bounds the node visits of one `node.*` command on a 65,536-node asset by `2N`.
Wall-clock budgets are PERF's (`_interfaces.md`, Consumes).

### 1.1 Command payload fields

- All payloads are structs with `#[serde(deny_unknown_fields)]` and no defaults (commands.md §2, rules J3
  and J4). The optional-field exception of serialization.md §6 does not apply to DATA command payloads; every
  field is required, and an empty list is written as `[]`.
- Ids in payloads are typed `Id<T>` and serialize to text ids (serialization.md §6).

### 1.2 Enum types

### type:ValidateCommand — Payload enum of the `validate` namespace

- **Owner:** DATA

```rust
/// The `validate` namespace has queries only (§4). This enum is uninhabited, so `Command::Validate`
/// cannot be constructed. ARCH must accept an uninhabited payload enum for a query-only namespace
/// (`_interfaces.md`, Contract issues).
pub enum ValidateCommand {}
```

### type:DataReceipt — Result value of a DATA command

- **Owner:** DATA

```rust
/// The result payload of every DATA command. Variants carry the ids created by the command.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum DataReceipt {
    None,                                                   // rename, delete, set, add, remove, reorder, reparent, set_transform, set_semantic_tags
    AssetCreated { asset: Id<Asset>, root: Id<Node> },
    AssetDuplicated { asset: Id<Asset>, root: Id<Node>, remap: IdRemap },
    NodeCreated { node: Id<Node> },
}
```

Serialized JSON form: `{"none": {}}`, `{"asset_created": {"asset": "...", "root": "..."}}`, and similar, by
serde external tagging (ADR-0202).

## 2. Requirements on the command contract

### REQ-DATA-034 — Every DATA command is atomic, reversible as one step and exposed to every surface

- **Statement:** A DATA command either returns `Ok` with the complete new state, or returns one `ModelError` with the state unchanged. Each successful command with a change is one undo step. Each DATA command is exposed as an MCP tool, a CLI subcommand and an SDK function generated from its definition (ADR-0010).
- **Priority:** must

#### AC-DATA-034.1 — Atomicity

- **Criterion:** For 100,000 random commands (valid and invalid) over the commands of this directory, the state after an `Err` has the same `ContentHash` as the input, and the state after an `Ok` passes `validate.document` with zero errors, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, command_case,
        (holds(is_ok(command.result(C))) => holds(validation.error_count(validation.document_report(command.result_state(C), command.project(C), command.document(C))) == 0))
        & (holds((\+ is_ok(command.result(C)))) => holds(state.content_hash(command.result_state(C)) == state.content_hash(command.input_state(C))))).
evidence := sampled(gen.CommandCase, 100000).
```

#### AC-DATA-034.2 — Dry run equivalence

- **Criterion:** For 100,000 random commands, `DryRun` returns the same result value and the same resulting state (equal `ContentHash`) as `Execute` in 100% of cases where `Execute` returns `Ok`, and the same error when `Execute` returns `Err`; `DryRun` returns the same effects as `Execute` and performs none of them.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, command_case,
        (holds(command.execute_is_ok(C)) => holds(command.dry_run_value(C) == command.execute_value(C) and state.content_hash(command.dry_run_state(C)) == state.content_hash(command.execute_state(C))))
        & (holds(command.execute_is_err(C)) => holds(command.dry_run_error(C) == command.execute_error(C)))
        & holds(command.dry_run_effects(C) == command.execute_effects(C) and command.dry_run_performed_effects(C) == [])).
evidence := sampled(gen.CommandCase, 100000).
```

#### AC-DATA-034.3 — Surface generation

- **Criterion:** For every command in `commands-*.md` and every query in §4, the MCP tool list, the CLI subcommand list and the SDK function list each contain exactly one entry with the name given in the command's `Surfaces` field, checked by the generator's test over the registry: 100% of 15 commands and 8 queries.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [command_files("commands-*.md"), commands(15), queries(8)].
do := [generator_test(surface_registry)].
expect := [surface_entry_count(mcp_tool, surfaces_field) == 1, surface_entry_count(cli_subcommand, surfaces_field) == 1, surface_entry_count(sdk_function, surfaces_field) == 1].
```

#### AC-DATA-034.4 — Validation scope bound

- **Criterion:** For a 65,536-node asset in a document of 1,024 assets, one `node.*` or `component.*` command on that asset makes at most `2N` = 131,072 node visits by the validator, counted by an instrumented visitor of the test build, and touches no other asset's nodes, in 100% of 1,000 commands. An `asset.delete` on that document visits no node of any asset other than the deleted one.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, node_or_component_command, holds(node_visit_count(C) =< 131072 and (\+ visits_other_asset_nodes(C))))
    & all(D, asset_delete_command, holds(map.size(assets(document(D))) == 1024) => holds((\+ visits_other_asset_nodes(D)))).
evidence := [sampled(gen.NodeOrComponentCommand(65536, 1024), 1000), universal].
```

## 3. Query namespaces

### type:AssetQuery

- **Owner:** DATA

```rust
pub enum AssetQuery {
    List { project: Id<Project>, document: Id<Document> },
    Get { project: Id<Project>, document: Id<Document>, asset: Id<Asset> },
}
```

### type:NodeQuery

- **Owner:** DATA

```rust
pub enum NodeQuery {
    Get { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node> },
    WorldTransforms { project: Id<Project>, document: Id<Document>, asset: Id<Asset> },
}
```

### type:ComponentQuery

- **Owner:** DATA

```rust
pub enum ComponentQuery {
    Get { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, key: ComponentKey },
}
```

### type:ValidateQuery

- **Owner:** DATA

```rust
pub enum ValidateQuery {
    Asset { project: Id<Project>, document: Id<Document>, asset: Id<Asset> },
    Document { project: Id<Project>, document: Id<Document> },
    Project { project: Id<Project> },
}
```

Queries are read-only (contracts §4) and are answered on closed projects too (project-document.md §6).

### type:AssetSummary — One row of `qry:asset.list`

- **Owner:** DATA

```rust
/// One asset of a document, as listed by `qry:asset.list`. Derived from the stored `Asset`; never stored.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AssetSummary {
    pub id: Id<Asset>,                 // JSON: text id (serialization.md §6)
    pub name: AssetName,               // JSON: string
    pub root: Id<Node>,                // JSON: text id
    /// Number of stored nodes of the asset (`Asset::nodes.len()`), at most MAX_NODES_PER_ASSET. JSON: number.
    pub node_count: u32,
    /// The `category.*` tag of the root, or `None`. JSON: string or null.
    pub category: Option<SemanticTag>,
}
```

JSON form: an object with exactly the keys `id`, `name`, `root`, `node_count`, `category`, all required, no
defaults (serialization.md §6). `category` is `null` when the root has no `category.*` tag.

### qry:asset.list — List the assets of a document

- **Satisfies:** REQ-DATA-033
- **Gating:** REQ-DATA-033
- **Limits:** none
- **Parameters:** `AssetQuery::List { project: Id<Project>, document: Id<Document> }`.
- **Result:** `Vec<AssetSummary>` in ascending asset id order (AssetSummary above).
- **Errors:** `err:project.not_found`, `err:document.not_found` (PER).
- **Surfaces:** MCP tool `asset_list`; CLI `eidovra asset list`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-033` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-033` |
| 3 | `true` | `ok(asset.summary_list(State, Project, Document))` | `REQ-DATA-033`, `AC-DATA-033.3` |

`projects(State)` and `documents(project(State, Project))` are the stored maps of project-document.md section 1. Queries are answered on
closed projects, so the project-open gate of `operations.md` section 1 does not apply. `asset.summary_list(State, Project, Document)` is the list
of `AssetSummary` rows of the document's assets in ascending id order, each with `node_count` the stored node count and `category` the root's
`category.*` tag or `None`.

### qry:asset.get — Read one asset

- **Satisfies:** REQ-DATA-033
- **Gating:** REQ-DATA-033
- **Limits:** none
- **Parameters:** `AssetQuery::Get { project: Id<Project>, document: Id<Document>, asset: Id<Asset> }`.
- **Result:** the stored `Asset` value (JSON form of serialization.md §6).
- **Errors:** `err:asset.not_found`, `err:project.not_found`, `err:document.not_found`.
- **Surfaces:** MCP tool `asset_get`; CLI `eidovra asset get`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-033` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-033` |
| 3 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-033` |
| 4 | `true` | `ok(asset.stored(State, Project, Document, Asset))` | `REQ-DATA-033`, `AC-DATA-033.1` |

`asset.stored(State, Project, Document, Asset)` is the stored `Asset` value, in the JSON form of serialization.md section 6. The accessors of
the rows are those of `qry:asset.list`.

### qry:node.get — Read one node

- **Satisfies:** REQ-DATA-033
- **Gating:** REQ-DATA-033
- **Limits:** none
- **Parameters:** `NodeQuery::Get { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node> }`.
- **Result:** the stored `Node` value.
- **Errors:** `err:node.not_found`, `err:asset.not_found`, `err:project.not_found`, `err:document.not_found`.
- **Surfaces:** MCP tool `node_get`; CLI `eidovra node get`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-033` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-033` |
| 3 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-033` |
| 4 | `\+ map.has(nodes(asset(State, Project, Document, Asset)), Node)` | `err:node.not_found` | `REQ-DATA-033` |
| 5 | `true` | `ok(node.stored(State, Project, Document, Asset, Node))` | `REQ-DATA-033`, `AC-DATA-033.1` |

`node.stored(State, Project, Document, Asset, Node)` is the stored `Node` value; `nodes(asset(...))` is the stored node map of the asset
(asset-node.md).

### qry:node.world_transforms — Read world transforms of an asset

- **Satisfies:** REQ-DATA-033, REQ-DATA-012
- **Gating:** REQ-DATA-033, REQ-DATA-012
- **Limits:** none
- **Parameters:** `NodeQuery::WorldTransforms { project: Id<Project>, document: Id<Document>, asset: Id<Asset> }`.
- **Result:** `OrdMap<Id<Node>, Affine3>` computed by asset-node.md §4.1, one entry per node.
- **Errors:** `err:node.not_found`, `err:node.cycle`, `err:node.multiple_parents`, `err:asset.not_found`, `err:project.not_found`, `err:document.not_found`.
- **Surfaces:** MCP tool `node_world_transforms`; CLI `eidovra node world-transforms`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-033` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-033` |
| 3 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-033` |
| 4 | `walk.error(State, Project, Document, Asset) == err:node.not_found` | `err:node.not_found` | `REQ-DATA-012` |
| 5 | `walk.error(State, Project, Document, Asset) == err:node.cycle` | `err:node.cycle` | `REQ-DATA-012` |
| 6 | `walk.error(State, Project, Document, Asset) == err:node.multiple_parents` | `err:node.multiple_parents` | `REQ-DATA-012` |
| 7 | `true` | `ok(world.transforms(State, Project, Document, Asset))` | `REQ-DATA-012`, `AC-DATA-033.1` |

`walk.error(State, Project, Document, Asset)` is the code of the first failing step of the walk of asset-node.md section 4.1 (step 0, a root
missing from `nodes`, and then the `Enter` steps in visit order: a child missing from `nodes`, a node on the path, a node visited twice), or
`none` when the walk completes. The walk reports the first error it meets, so the rows test the codes in the order the walk can produce them.
`world.transforms(State, Project, Document, Asset)` is the `OrdMap` of asset-node.md section 4.1 for the stored tree, one entry per node.

### qry:component.get — Read one component

- **Satisfies:** REQ-DATA-033
- **Gating:** REQ-DATA-033
- **Limits:** none
- **Parameters:** `ComponentQuery::Get { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, key: ComponentKey }`.
- **Result:** the `Component` value stored under `key`.
- **Errors:** `err:component.not_found`, `err:node.not_found`, `err:asset.not_found`, `err:project.not_found`, `err:document.not_found`.
- **Surfaces:** MCP tool `component_get`; CLI `eidovra component get`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-033` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-033` |
| 3 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-033` |
| 4 | `\+ map.has(nodes(asset(State, Project, Document, Asset)), Node)` | `err:node.not_found` | `REQ-DATA-033` |
| 5 | `\+ map.has(components(node(State, Project, Document, Asset, Node)), Key)` | `err:component.not_found` | `REQ-DATA-033` |
| 6 | `true` | `ok(component.stored(State, Project, Document, Asset, Node, Key))` | `REQ-DATA-033`, `AC-DATA-033.1` |

`component.stored(...)` is the `Component` value stored under Key on the node, and `components(node(...))` the stored component map of the node
(components.md). The accessors of the rows are those of `qry:node.get`.

### qry:validate.asset — Validate one asset

- **Satisfies:** REQ-DATA-032
- **Gating:** REQ-DATA-032, REQ-DATA-033
- **Limits:** none
- **Parameters:** `ValidateQuery::Asset { project: Id<Project>, document: Id<Document>, asset: Id<Asset> }`.
- **Result:** `ValidationReport` (validation.md §1) for the asset, including owner validator issues (INV-DATA-012). Through INV-DATA-012 it calls ANI's rules R-ANI-01 to R-ANI-14 and the warnings R-ANI-W1 and R-ANI-W2 (`animation/tests.md` §2) for the `AnimationBinding` component of the asset and for the clips, layers and machines it names; each issue appears under ANI's rule id (DEF-DATA-R7-831).
- **Errors:** `err:asset.not_found`, `err:project.not_found`, `err:document.not_found`.
- **Surfaces:** MCP tool `validate_asset`; CLI `eidovra validate asset`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-032` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-032` |
| 3 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-032` |
| 4 | `true` | `ok(validation.asset_report(State, Project, Document, Asset))` | `REQ-DATA-032`, `AC-DATA-032.1` |

`validation.asset_report(...)` is the `ValidationReport` of validation.md section 1 for the asset, with the rules of INV-DATA-012 and the ANI
rules named in the text above, sorted as validation.md section 1 states (`AC-DATA-032.2`).

### qry:validate.document — Validate one document

- **Satisfies:** REQ-DATA-032
- **Gating:** REQ-DATA-032, REQ-DATA-033
- **Limits:** none
- **Parameters:** `ValidateQuery::Document { project: Id<Project>, document: Id<Document> }`.
- **Result:** `ValidationReport` for every asset and every document-level rule (references, bindings, export profiles). It runs the `qry:validate.asset` rules of every asset, including ANI's R-ANI-01 to R-ANI-14, R-ANI-W1 and R-ANI-W2 for every `AnimationBinding` and every clip of the document (`animation/tests.md` §2), and accepts an orphan override layer (INV-DATA-015, ADR-0519). The referrer rules R-ANI-R1 and R-ANI-R2 are not run by validation: ANI reports them through `qry:clip.referrers`.
- **Errors:** `err:project.not_found`, `err:document.not_found`.
- **Surfaces:** MCP tool `validate_document`; CLI `eidovra validate document`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-032` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-032` |
| 3 | `true` | `ok(validation.document_report(State, Project, Document))` | `REQ-DATA-032`, `AC-DATA-032.1` |

`validation.document_report(State, Project, Document)` is the `ValidationReport` of the `qry:validate.asset` rules of every asset of the
document and of the document-level rules, as the text above states.

### qry:validate.project — Validate one project

- **Satisfies:** REQ-DATA-032
- **Gating:** REQ-DATA-032, REQ-DATA-033
- **Limits:** none
- **Parameters:** `ValidateQuery::Project { project: Id<Project> }`.
- **Result:** `ValidationReport` for every document of the project (every rule of `validate.document`, per document), plus
  exactly these project-level rules, each reported with its own rule id: INV-DATA-013 (export profile ids disjoint),
  INV-DATA-024 (asset and scene ids unique, locator agrees), INV-DATA-027 (counters dominate the authored ids of the
  project), INV-DATA-028 (replica validity of the authored ids and of `id_counters`); both rules exempt built-in ids of
  replica `0` (validation.md INV-DATA-027 and INV-DATA-028, identity.md §1.2, AC-DATA-001.7), INV-DATA-029 (id uniqueness within
  the project), INV-DATA-031 (project and document limits) and INV-DATA-033 (stored outgoing sets). INV-DATA-030 is an
  `AppState` rule and is not reported by this query (TEST-DATA-042). The rule set is the same for `validate.project` in every
  caller (TEST-DATA-039 cites it).
- **Errors:** `err:project.not_found`.
- **Surfaces:** MCP tool `validate_project`; CLI `eidovra validate project`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-032` |
| 2 | `true` | `ok(validation.project_report(State, Project))` | `REQ-DATA-032`, `AC-DATA-032.1` |

`validation.project_report(State, Project)` is the `ValidationReport` of `qry:validate.project`: the rules of every document of the project
(`validate.document`, per document) and the project-level rules the text above lists. `projects(State)` is the stored map of
project-document.md section 1.

### REQ-DATA-033 — Read queries return the stored model in canonical JSON, without changing state

- **Statement:** Each read query in §3 returns the stored value, or the derived value its definition names, in the JSON form of serialization.md §6, and changes no state.
- **Priority:** must

#### AC-DATA-033.1 — Read fidelity

- **Criterion:** For 10,000 generated documents, `qry:asset.get` returns an asset whose canonical encoding equals the stored asset's encoding, in 100% of cases; `qry:node.world_transforms` agrees with `world_transforms` of asset-node.md §4.1 bitwise, in 100%.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_documents(10000)].
forward := [qry:asset.get, qry:node.world_transforms].
backward := [canonical_encode].
expect := [canonical_encode(qry:asset.get) == canonical_encode(stored_asset), qry:node.world_transforms == asset_node_world_transforms].
```

#### AC-DATA-033.2 — Purity

- **Criterion:** For 10,000 random queries, the `ContentHash` of the state is unchanged by the query, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, query_case, holds(state.content_hash(query.state_after(Q)) == state.content_hash(query.state_before(Q)))).
evidence := sampled(gen.QueryCase, 10000).
```

#### AC-DATA-033.3 — AssetSummary shape

- **Criterion:** For 10,000 generated documents, `qry:asset.list` returns one `AssetSummary` per asset in ascending id order, each with exactly the keys `id`, `name`, `root`, `node_count`, `category`; `node_count` equals the stored node count and `category` equals the root's `category.*` tag or `null`, in 100% of entries.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, generated_document,
        holds(array.len(qry:asset.list(D)) == map.size(assets(D)))
        & all(I, u64, (holds(I < array.len(qry:asset.list(D)))
            => holds(summary.keys(array.get(qry:asset.list(D), I)) == ["id", "name", "root", "node_count", "category"]
                     and summary.node_count(array.get(qry:asset.list(D), I)) == asset.stored_node_count(D, summary.id(array.get(qry:asset.list(D), I)))
                     and summary.category(array.get(qry:asset.list(D), I)) == asset.root_category_tag_or_null(D, summary.id(array.get(qry:asset.list(D), I))))))
        & all(I, u64, (holds(I + 1 < array.len(qry:asset.list(D)))
            => holds(id.raw_value(summary.id(array.get(qry:asset.list(D), I))) < id.raw_value(summary.id(array.get(qry:asset.list(D), I + 1))))))).
evidence := sampled(gen.GeneratedDocument, 10000).
```

### REQ-DATA-032 — Validation queries report every issue with its rule id

- **Statement:** Each `qry:validate.*` returns a `ValidationReport` that contains every violated rule of validation.md for its scope, sorted as validation.md §1 states, and reports no issue that does not hold.
- **Priority:** must

#### AC-DATA-032.1 — Completeness and soundness

- **Criterion:** For 10,000 generated documents with 0 to 5 injected faults chosen from INV-DATA-004, 007, 008, 015, 016, 023, the report contains exactly the injected rule ids (no misses, no extras) in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, faulted_document,
        (holds(array.is_subset(injected_rules(F), ["INV-DATA-004", "INV-DATA-007", "INV-DATA-008", "INV-DATA-015", "INV-DATA-016", "INV-DATA-023"]) and array.length(injected_rules(F)) =< 5))
        => holds(array.as_set(validation.rule_ids(validation.document_report(F))) == array.as_set(injected_rules(F)))).
evidence := sampled(gen.FaultedDocument, 10000).
```

#### AC-DATA-032.2 — Report order

- **Criterion:** Two runs of the same query on equal states return reports whose serialized JSON is byte-equal in 100% of 1,000 trials.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, project_state, all(Q, validate_query,
        holds(json.encode(validation.run_query(Q, S)) == json.encode(validation.run_query(Q, canon.decode_state(canon.encode_state(S))))))).
evidence := sampled(gen.StateAndQuery, 1000).
```

## 4. Errors of queries

Queries return `QueryError` (queries.md) with the same codes as the commands that report them, and details by the
rules of commands.md E3. A query never returns an error that is not in the error list of its definition.

## Testing requirements

TEST-DATA-032 to TEST-DATA-034 in `tests.md`. Command-specific tests are listed in each `commands-*.md` file.
