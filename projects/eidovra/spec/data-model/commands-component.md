# Commands: component

Owner: DATA. Namespace `component` (contracts §9.1). Shared rules are in `operations.md` §1. The payload enum is
`ComponentCommand`. Components are addressed by `(node, key)`, never by an id of their own (ADR-0203).

### type:ComponentCommand — Payload enum of the `component` namespace

- **Owner:** DATA

```rust
pub enum ComponentCommand {
    Add    { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, component: Component },
    Remove { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, key: ComponentKey },
    Set    { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, component: Component },
}
```

### Common checks

- **Key settability.** `Provenance` is set by the model itself (node creation, duplication, bake) and `Semantic`
  is set only by `node.set_semantic_tags`. `PhysicsDefaults` is set only by PHY's `cmd:physics.material_set` and
  `cmd:physics.force_default_set`, which write it through this shared validation (DEF-DATA-R11-122). A `component.add`,
  `component.set` or `component.remove` command naming any of the three keys returns `err:component.key_not_settable`
  with `key`, on a root node and on any other node alike, after the gates and the node lookup. No such command adds,
  replaces or removes a `PhysicsDefaults` component, so the per-asset and root-only rule of INV-DATA-016 is never reached
  through these commands.
- **Node lookup.** A node id absent from the stored tree returns `err:component.generated_readonly` when its
  origin is `Derived` (generator-owned), and `err:node.not_found` otherwise.
- **Owner validation.** The payload is validated by its owner's validator (components.md §2). Its issues are
  returned in `err:component.invalid_payload`, `details.issues`, each `{ rule, severity, message }`.
- **Cross rules.** After the change, the asset must satisfy INV-DATA-016 (Surface needs Geometry on its node; Skin
  needs Geometry on its node and a Skeleton in the asset; at most one Skeleton per asset) and INV-DATA-019, 020 for
  extensions. A violation of INV-DATA-016 caused by `component.add` or `component.set` returns
  `err:component.invalid_payload` with `issues` holding `{ rule: "INV-DATA-016", severity: "error", message }`
  (errors.md §2.2; DEF-DATA-R1-006). The same violation caused by `component.remove` is the reject rule below.

### cmd:component.add — Add a component under a key the node does not have

- **Satisfies:** REQ-DATA-031, REQ-DATA-015, REQ-DATA-016, REQ-DATA-019
- **Gating:** REQ-DATA-031, REQ-DATA-015, REQ-DATA-016, REQ-DATA-019, REQ-DATA-034
- **Effects:** none
- **Limits:** limit.data_extension_payload_max, limit.data_extensions_per_node_max
- **Payload:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, component: Component }`.
- **Result:** `DataReceipt::None`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found` (PER), `err:asset.not_found`, `err:node.not_found`, `err:component.generated_readonly`, `err:component.key_not_settable`, `err:component.already_present`, `err:component.invalid_payload`, `err:component.limit_exceeded` (extension count or payload size).
- **Undo:** One undo step removes the component.
- **Surfaces:** MCP tool `component_add`; CLI `eidovra component add`. UI: the inspector's "add component" menu binds to this command (UI owner, `_interfaces.md`).

Algorithm:

1. Gates; node lookup (common checks).
2. `key = component.key()`; if `key` is `Provenance`, `Semantic` or `PhysicsDefaults`, return `err:component.key_not_settable` with `key`.
3. If `node.components` has `key`, return `err:component.already_present`.
4. Owner validation of the payload; any issue returns `err:component.invalid_payload`.
5. Extension payload: `payload.len() <= MAX_EXTENSION_PAYLOAD_BYTES`, the schema is not reserved, and the node has fewer than `MAX_EXTENSIONS_PER_NODE` extensions; otherwise `err:component.limit_exceeded` or `err:component.invalid_payload`.
6. Insert `(key, component)` into `node.components`.
7. Cross rules on the asset (INV-DATA-016) and validation; any failure returns its error and the input state.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-034` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-031` |
| 5 | `node.derived_absent(State, Project, Document, Asset, Node)` | `err:component.generated_readonly` | `AC-DATA-031.3` |
| 6 | `\+ map.has(nodes(asset(State, Project, Document, Asset)), Node)` | `err:node.not_found` | `AC-DATA-031.3` |
| 7 | `component.key_reserved(component.key(Component))` | `err:component.key_not_settable` | `AC-DATA-031.3` |
| 8 | `map.has(components(node(State, Project, Document, Asset, Node)), component.key(Component))` | `err:component.already_present` | `REQ-DATA-031` |
| 9 | `component.payload_invalid(Component)` | `err:component.invalid_payload` | `REQ-DATA-015` |
| 10 | `component.is_extension(Component) and extension.bytes(Component) > limit.data_extension_payload_max` | `err:component.limit_exceeded` | `REQ-DATA-019` |
| 11 | `component.is_extension(Component) and component.schema_reserved(Component)` | `err:component.invalid_payload` | `REQ-DATA-019` |
| 12 | `component.is_extension(Component) and map.len(extensions(node(State, Project, Document, Asset, Node))) >= limit.data_extensions_per_node_max` | `err:component.limit_exceeded` | `REQ-DATA-019` |
| 13 | `component.cross_rule_fails(State, Project, Document, Asset, Node, Component)` | `err:component.invalid_payload` | `INV-DATA-016` |
| 14 | `true` | `ok(component.added_state(State, Project, Document, Asset, Node, Component), data.none, [])` | `REQ-DATA-031`, `REQ-DATA-016` |

The payload fields are the variables `Project`, `Document`, `Asset`, `Node` and `Component`; `State` is the application state before the command.
The rows are the checks of the common checks and of the algorithm, in their order: the gates, the node lookup, key settability, the
already-present check (step 3), the owner validation (step 4), the extension checks (step 5, in the order the step states them) and the
cross rules (step 7). `projects(State)`, `open_projects(session(State))`, `documents(...)`, `assets(...)`, `nodes(...)` and `components(...)`
are the stored maps of the state (project-document.md section 1, asset-node.md, components.md), and `session(State)` is the session state.
`node.derived_absent(...)` is true when Node is not a key of the asset's `nodes` and its origin is `Derived` (identity.md). `component.key(C)` is the
key of the component variant C, and `component.key_reserved(K)` is true for the keys `Provenance`, `Semantic` and `PhysicsDefaults`.
`component.is_extension(C)` is true for the `Extension` variant; `extension.bytes(C)` is the canonical payload size of C in bytes;
`component.schema_reserved(C)` is true when the schema id of C is reserved (components.md). `component.payload_invalid(C)` is true when the
owner validator of C (components.md section 2) reports an issue. `extensions(N)` is the set of components of node N under an `Extension` key.
`component.cross_rule_fails(...)` is true when the asset after the insertion violates INV-DATA-016. `component.added_state` is the state in
which the component is stored under its key (algorithm step 6). `data.none` is `DataReceipt::None`. Step 7 validates the asset after the insertion;
its failure is row 13.

### cmd:component.remove — Remove the component under a key

- **Satisfies:** REQ-DATA-031, REQ-DATA-021
- **Gating:** REQ-DATA-031, REQ-DATA-021, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, key: ComponentKey }`.
- **Result:** `DataReceipt::None`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found` (PER), `err:asset.not_found`, `err:node.not_found`, `err:component.generated_readonly`, `err:component.key_not_settable`, `err:component.not_found`, `err:component.in_use` (details `node`, `key`, `referrers`).
- **Undo:** One undo step restores the component with its payload.
- **Surfaces:** MCP tool `component_remove`; CLI `eidovra component remove`. UI: the inspector's remove button binds to this command (UI owner, `_interfaces.md`).

Algorithm:

1. Gates; node lookup; key settability (`Provenance`, `Semantic` and `PhysicsDefaults` are refused).
2. `key` must be in `node.components`, else `err:component.not_found`.
3. Reject rules, checked before any change:
   - Removing `Geometry` while the node has `Surface` or `Skin`: `err:component.in_use` with those keys as referrers (INV-DATA-016).
   - Removing `Skeleton` while the asset has any `Skin`, `Sockets` or `Colliders` component that names a bone of it (R08, R09, R10): `err:component.in_use` listing each referrer. Removing it when no such referrer exists removes the bones with it; R23 (bone parent, Cascade) then removes the bones of the skeleton's subtrees, which are the bones of that skeleton only.
4. Remove the entry. Validation of the asset must report no error.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-034` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-031` |
| 5 | `node.derived_absent(State, Project, Document, Asset, Node)` | `err:component.generated_readonly` | `AC-DATA-031.3` |
| 6 | `\+ map.has(nodes(asset(State, Project, Document, Asset)), Node)` | `err:node.not_found` | `AC-DATA-031.3` |
| 7 | `component.key_reserved(Key)` | `err:component.key_not_settable` | `AC-DATA-031.3` |
| 8 | `\+ map.has(components(node(State, Project, Document, Asset, Node)), Key)` | `err:component.not_found` | `REQ-DATA-031` |
| 9 | `list.nonempty(component.referrers(State, Project, Document, Asset, Node, Key))` | `err:component.in_use` | `AC-DATA-031.2`, `INV-DATA-016` |
| 10 | `true` | `ok(component.removed_state(State, Project, Document, Asset, Node, Key), data.none, [])` | `REQ-DATA-031`, `REQ-DATA-021` |

The payload fields are the variables `Project`, `Document`, `Asset`, `Node` and `Key`. The accessors are those of `component.add`.
`component.referrers(...)` is the list of referrers of step 3: for `Geometry`, the `Surface` and `Skin` keys of the node; for `Skeleton`, each
`Skin`, `Sockets` and `Colliders` component of the asset that names a bone of the skeleton (R08, R09, R10), as `{ rule, id }`. The
`Key` of row 7 is settable only when it is not one of the reserved keys (common checks). `component.removed_state` is the state with the entry
removed, the bones of the skeleton removed with it (R23) when the skeleton is removed.

### cmd:component.set — Replace the payload of an existing component

- **Satisfies:** REQ-DATA-031, REQ-DATA-015, REQ-DATA-016
- **Gating:** REQ-DATA-031, REQ-DATA-015, REQ-DATA-016, REQ-DATA-019, REQ-DATA-034
- **Effects:** none
- **Limits:** limit.data_extension_payload_max
- **Payload:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, component: Component }`. The key is `component.key()`.
- **Result:** `DataReceipt::None`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found` (PER), `err:asset.not_found`, `err:node.not_found`, `err:component.generated_readonly`, `err:component.key_not_settable`, `err:component.not_found`, `err:component.invalid_payload`, `err:component.limit_exceeded`, `err:component.in_use`.
- **Undo:** One undo step restores the previous payload.
- **Surfaces:** MCP tool `component_set`; CLI `eidovra component set`. UI: the component inspector binds to this command (UI owner, `_interfaces.md`).

Algorithm: as `component.add` steps 1, 2, 4 and 5, with step 3 replaced by "the key must exist" (`err:component.not_found`).
Step 2 (key settability) applies here too, so `component.set` refuses `Provenance`, `Semantic` and `PhysicsDefaults` before any change. The
replacement is applied to a copy; the reject rules of `component.remove` step 3 are checked against the resulting state,
and any reference that would become dangling returns `err:component.in_use`. A replacement equal to the stored value is a
no-op.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-034` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-031` |
| 5 | `node.derived_absent(State, Project, Document, Asset, Node)` | `err:component.generated_readonly` | `AC-DATA-031.3` |
| 6 | `\+ map.has(nodes(asset(State, Project, Document, Asset)), Node)` | `err:node.not_found` | `AC-DATA-031.3` |
| 7 | `component.key_reserved(component.key(Component))` | `err:component.key_not_settable` | `AC-DATA-031.3` |
| 8 | `\+ map.has(components(node(State, Project, Document, Asset, Node)), component.key(Component))` | `err:component.not_found` | `REQ-DATA-031` |
| 9 | `component.payload_invalid(Component)` | `err:component.invalid_payload` | `REQ-DATA-015` |
| 10 | `component.is_extension(Component) and extension.bytes(Component) > limit.data_extension_payload_max` | `err:component.limit_exceeded` | `REQ-DATA-019` |
| 11 | `component.is_extension(Component) and component.schema_reserved(Component)` | `err:component.invalid_payload` | `REQ-DATA-019` |
| 12 | `component.same_as_stored(State, Project, Document, Asset, Node, Component)` | `ok(State, data.none, [])` | `REQ-DATA-031` |
| 13 | `component.cross_rule_fails(State, Project, Document, Asset, Node, Component)` | `err:component.invalid_payload` | `INV-DATA-016` |
| 14 | `component.dangling_after_set(State, Project, Document, Asset, Node, Component)` | `err:component.in_use` | `REQ-DATA-031`, `AC-DATA-031.2` |
| 15 | `true` | `ok(component.set_state(State, Project, Document, Asset, Node, Component), data.none, [])` | `REQ-DATA-031`, `REQ-DATA-016` |

The payload fields are the variables `Project`, `Document`, `Asset`, `Node` and `Component`. The accessors are those of `component.add`. The rows
follow the algorithm of `component.set`: steps 1, 2, 4 and 5 of `component.add`, with the presence check replaced by row 8. The extension
count of step 5 of `component.add` does not apply to a replacement: it adds no extension, so the count stays the same and the replacement is
refused by its size (row 10) and its schema (row 11) alone. `component.same_as_stored` is true when
the stored component under the key equals Component; the no-op row is placed before the cross rules because a stored state already satisfies
them. `component.dangling_after_set(...)` is true when the resulting state holds a reference to a missing key or node, which the reject rules of
`component.remove` step 3 detect on the resulting state. `component.set_state` is the state with the replacement stored under the key.

## Requirements

### REQ-DATA-031 — Component commands keep one component per key and every payload valid

- **Statement:** `component.add`, `component.remove` and `component.set` store at most one component per key, pass every payload through its owner's validator and the DATA cross rules, and never leave a reference dangling. They never change a component of another node.
- **Priority:** must

#### AC-DATA-031.1 — Add and set validity

- **Criterion:** For 100,000 random component commands with random payloads (valid and invalid), the output is `Ok` exactly when the owner validator accepts the payload and the cross rules hold on the result, and on `Ok` the node has at most one component per key and `validate.asset` reports zero issues: 100% classification accuracy.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, component_command_case,
        holds(is_ok(data.component_outcome(C)) == (data.owner_accepts(C) and data.cross_rules_hold_after(C)))
        & (holds(is_ok(data.component_outcome(C)))
            => holds(data.at_most_one_per_key(data.result_node(C))
                and array.len(validate.asset_issues(data.result_asset(C))) == 0))).
evidence := sampled(gen.ComponentCommand, 100000).
```

#### AC-DATA-031.2 — Remove reject rules

- **Criterion:** For 10,000 random assets, removing the Skeleton of an asset that has a Skin returns `err:component.in_use` listing the Skin's node, and removing an unreferenced component returns `Ok` with that key absent, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, asset,
        holds(data.has_skin(A))
        => holds(cmd:component.remove(project(A), document(A), asset(A), data.skeleton_node(A), Skeleton(), state(A)) == Err("component.in_use")
            and data.error_nodes(cmd:component.remove(project(A), document(A), asset(A), data.skeleton_node(A), Skeleton(), state(A))) == [data.skin_node(A)]))
    & all(A, asset,
        holds(data.has_unreferenced_component(A))
        => holds(is_ok(cmd:component.remove(project(A), document(A), asset(A), data.unreferenced_node(A), data.unreferenced_key(A), state(A)))
            and data.key_present_after_remove(A) == false)).
evidence := [sampled(gen.Asset, 10000), sampled(gen.Asset, 10000)].
```

#### AC-DATA-031.3 — Settable keys

- **Criterion:** For 10,000 commands naming the `Provenance`, `Semantic` or `PhysicsDefaults` key, on a root node and on a non-root node, through `component.add`, `component.remove` or `component.set`, every one returns `err:component.key_not_settable` with `key` and the state is unchanged. The same commands on a node that is absent from the stored tree return `err:node.not_found`, or `err:component.generated_readonly` for a generator-owned node, as the common checks state.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, reserved_key_command,
        (holds(data.key_of(C) == Provenance() or data.key_of(C) == Semantic() or data.key_of(C) == PhysicsDefaults())
            => holds(data.component_outcome(C) == Err("component.key_not_settable")
                and data.error_detail(data.component_outcome(C)) == "key"
                and content_hash(state_after(C)) == content_hash(state(C)))))
    & all(C, absent_node_command,
        (holds(data.generator_owned(C))
            => holds(data.component_outcome(C) == Err("component.generated_readonly")))
        & (holds((\+ data.generator_owned(C)))
            => holds(data.component_outcome(C) == Err("node.not_found")))).
evidence := [sampled(gen.ReservedKeyCommand, 10000), sampled(gen.AbsentNodeCommand, 10000)].
```

## Testing requirements

TEST-DATA-031 in `tests.md`.
