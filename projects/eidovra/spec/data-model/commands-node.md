# Commands: node

Owner: DATA. Namespace `node` (contracts §9.1). Shared rules are in `operations.md` §1. Hierarchy rules
(subtree, cycle, depth, root, index, fan-out, generator-owned) are in `asset-node.md` §5 and are not repeated
here except where a command applies them. The payload enum is `NodeCommand`:

### type:NodeCommand — Payload enum of the `node` namespace

- **Owner:** DATA

```rust
pub enum NodeCommand {
    Create           { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, parent: Id<Node>, index: u32, name: NodeName, transform: NodeTransform },
    Delete           { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node> },
    Reparent         { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, new_parent: Id<Node>, index: u32 },
    Reorder          { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, index: u32 },
    Rename           { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, name: NodeName },
    SetTransform     { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, transform: NodeTransform },
    SetSemanticTags  { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, tags: Vec<SemanticTag> },
}
```

### Common checks

Every command below first runs the gates of `operations.md` §1 and then:

- **Asset.** `asset` is in `document.assets`; otherwise `err:asset.not_found`.
- **Node lookup.** Each node id is looked up in `asset.nodes`. A missing id whose origin is `Derived` is
  generator-owned and returns `err:node.generated_readonly`; a missing authored id returns `err:node.not_found`.
- **Parent map.** Commands that need depth or parent relations build a local `OrdMap<Id<Node>, Id<Node>>`
  (child to parent) once, by one pass over `children`. This is a value the command constructs itself.

Accessors used in the decision tables of this file: `projects(State)`, `open_projects(session(State))`,
`documents(project(State, Project))`, `assets(document(State, Project, Document))`, `nodes(asset(...))` and `children(node(...))`
are the stored maps and lists of the state (project-document.md section 1, asset-node.md), and `session(State)` is the session state.
`node.derived_absent(State, Project, Document, Asset, N)` is true when N is not a key of the asset's `nodes` and its origin is `Derived`
(identity.md). `root(Asset)` is `asset.root`, `parent(Asset, N)` the parent of N in the parent map, `depth(Asset, N)` the number of edges from
the root to N, and `transform(N)` the stored `NodeTransform` of N. `data.none` is `DataReceipt::None`. `id.counter_exhausted(State, Project,
Replica, Count)` is true when allocating Count ids from the counter of Replica fails when the last counter it would allocate, `c + Count - 1`, is at least `limit.id_counter_max`
(identity.md section 4.1).

### cmd:node.create — Add a node under a parent

- **Satisfies:** REQ-DATA-030, REQ-DATA-011, REQ-DATA-014
- **Gating:** REQ-DATA-030, REQ-DATA-011, REQ-DATA-014, REQ-DATA-034
- **Effects:** none
- **Limits:** limit.data_children_per_node_max, limit.data_nodes_per_asset_max, limit.data_tree_depth_max, limit.data_scale_min, limit.data_scale_max, limit.data_translation_max
- **Payload:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, parent: Id<Node>, index: u32, name: NodeName, transform: NodeTransform }`.
- **Result:** `DataReceipt::NodeCreated { node }`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found` (PER), `err:asset.not_found`, `err:node.not_found` (parent authored and absent), `err:node.generated_readonly` (parent generator-owned), `err:node.index_out_of_range`, `err:node.depth_exceeded`, `err:node.limit_exceeded`, `err:validate.invalid_name`, `err:validate.invalid_transform`, `err:validate.id_exhausted`. The per-asset node count is checked by `err:node.limit_exceeded` (step 4).
- **Undo:** One undo step removes the node. The allocated counter is not restored.
- **Surfaces:** MCP tool `node_create`; CLI `eidovra node create`. UI: the asset outliner's "add child" action and the viewport's "new part" action bind to this command (UI owner, `_interfaces.md`).

Algorithm:

1. Gates; asset lookup; parent lookup (as "Node lookup" above).
2. Name grammar; transform validation (`NodeTransform::validate`, INV-DATA-008, ADR-0215).
3. `index <= len(parent.children)`, else `err:node.index_out_of_range` (`index`, `len`).
4. `len(parent.children) < MAX_CHILDREN_PER_NODE` and `asset.nodes.len() < MAX_NODES_PER_ASSET`, else `err:node.limit_exceeded`.
5. `depth(parent) + 1 <= MAX_TREE_DEPTH`, else `err:node.depth_exceeded`.
6. `id = alloc_authored::<Node>(state, replica)`. The node is `{ id, name, children: [], transform, components: { Provenance: Authored } }`.
7. Insert `id` into `parent.children` at `index`; insert the node into `asset.nodes`.
8. Validation of the asset must report no error.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-034` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-030` |
| 5 | `node.derived_absent(State, Project, Document, Asset, Parent)` | `err:node.generated_readonly` | `AC-DATA-030.4` |
| 6 | `\+ map.has(nodes(asset(State, Project, Document, Asset)), Parent)` | `err:node.not_found` | `AC-DATA-030.4` |
| 7 | `name.invalid(Name)` | `err:validate.invalid_name` | `INV-DATA-006` |
| 8 | `transform.invalid(Transform, limit.data_scale_min, limit.data_scale_max, limit.data_translation_max)` | `err:validate.invalid_transform` | `INV-DATA-008`, `ADR-0215` |
| 9 | `Index > list.len(children(node(State, Project, Document, Asset, Parent)))` | `err:node.index_out_of_range` | `REQ-DATA-011` |
| 10 | `list.len(children(node(State, Project, Document, Asset, Parent))) >= limit.data_children_per_node_max or map.len(nodes(asset(State, Project, Document, Asset))) >= limit.data_nodes_per_asset_max` | `err:node.limit_exceeded` | `REQ-DATA-030` |
| 11 | `depth(Asset, Parent) + 1 > limit.data_tree_depth_max` | `err:node.depth_exceeded` | `REQ-DATA-011` |
| 12 | `id.counter_exhausted(State, Project, Replica, 1)` | `err:validate.id_exhausted` | `REQ-DATA-028` |
| 13 | `true` | `ok(node.created_state(State, Project, Document, Asset, Parent, Index, Name, Transform, Replica), NodeCreated(node.created_id(State, Replica)), [])` | `REQ-DATA-030`, `REQ-DATA-014` |

The payload fields are the variables `Project`, `Document`, `Asset`, `Parent`, `Index`, `Name` and `Transform`; `State` is the application state
before the command and `Replica` the replica of the command envelope. The rows are the steps of the algorithm in order (step 1 gates and
lookups, step 2 name and transform, step 3 index, step 4 limits, step 5 depth, step 6 id allocation). Row 8 is the transform check of step 2:
`transform.invalid` includes the rotation rule of GEO, which DATA does not name, and its scale and translation bounds are the three limits
of this row. `node.created_state` is the state with the node inserted at `Index` under `Parent` (steps 6 and 7), and `node.created_id` is the id
of step 6. The validation of step 8 is `operations.md` section 1, step 5; it has no row of its own, and a failure would return the rule's code
and the input state.

### cmd:node.delete — Delete a node and its subtree

- **Satisfies:** REQ-DATA-030, REQ-DATA-021
- **Gating:** REQ-DATA-030, REQ-DATA-021, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node> }`.
- **Result:** `DataReceipt::None`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found` (PER), `err:asset.not_found`, `err:node.not_found`, `err:node.root_protected`, `err:node.generated_readonly` (node is generator-owned), `err:node.in_use` (details `node`, `referrers`).
- **Undo:** One undo step restores the subtree and its components from the previous revision. Overrides and conflicts were not changed by the deletion (step 4), so nothing of them is restored.
- **Surfaces:** MCP tool `node_delete`; CLI `eidovra node delete`. UI: the outliner's delete action and the viewport's delete key bind to this command (UI owner, `_interfaces.md`).

Algorithm:

1. Gates; lookups; `node != asset.root` (else `err:node.root_protected`).
2. `subtree(node)` is computed in DFS preorder. If the node is not stored (generator-owned), return `err:node.generated_readonly`.
3. Reject rules (R07, R08, R09, R10, R11, R26), checked before any cascade (references.md §1, precedence): if any component of any node of the asset refers to a node of the subtree (an animation channel target, a collider's node, a constraint endpoint), or a socket or bone maps to one (a bone of a skeleton held on a node of the subtree, R08 to R10), or a subtree node is the value of a `generator_mounts` entry (R26), return `err:node.in_use` with `referrers` (each `{ rule, id }`, sorted by rule then id). Nothing changes. A bone is removed with the node that holds its skeleton (components.md §2).
4. No cascade reaches overrides (ADR-0519, DEF-DATA-R7-870): no `Conflict` and no override-layer entry is removed or changed, even when it names a node of the subtree (R19, R20 are not cascades). The entries whose anchors no longer resolve are parked by EDIT's reconciliation (`editor/non-destructive/reconciliation.md` §2). The command raises no EDIT error.
5. Remove the subtree's nodes from `asset.nodes`, and remove `node` from its parent's `children`.
6. Validation of the asset must report no error (INV-DATA-004, 015).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-034` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-030` |
| 5 | `node.derived_absent(State, Project, Document, Asset, Node)` | `err:node.generated_readonly` | `AC-DATA-030.4` |
| 6 | `\+ map.has(nodes(asset(State, Project, Document, Asset)), Node)` | `err:node.not_found` | `REQ-DATA-030` |
| 7 | `Node == root(asset(State, Project, Document, Asset))` | `err:node.root_protected` | `REQ-DATA-030` |
| 8 | `list.nonempty(node.referrers(State, Project, Document, Asset, Node))` | `err:node.in_use` | `AC-DATA-030.3` |
| 9 | `true` | `ok(node.deleted_state(State, Project, Document, Asset, Node), data.none, [])` | `AC-DATA-030.2`, `REQ-DATA-030` |

The payload fields are the variables `Project`, `Document`, `Asset` and `Node`; the accessors are those of `node.create`. `node.referrers`
is the list of the referrers of step 3, as `{ rule, id }` sorted by rule and then id, and it is empty when no subtree node is referenced.
`node.deleted_state` is the state of steps 4 and 5: the subtree removed from `nodes` and from the children of its parent, and
`Document::overrides` and `Document::conflicts` unchanged.

### cmd:node.reparent — Move a node under another parent

- **Satisfies:** REQ-DATA-030, REQ-DATA-011
- **Gating:** REQ-DATA-030, REQ-DATA-011, REQ-DATA-034
- **Effects:** none
- **Limits:** limit.data_tree_depth_max, limit.data_children_per_node_max, limit.data_nodes_per_asset_max
- **Generator:** gen.NodeReparent
- **Payload:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, new_parent: Id<Node>, index: u32 }`.
- **Result:** `DataReceipt::None`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found` (PER), `err:asset.not_found`, `err:node.not_found`, `err:node.root_protected`, `err:node.generated_readonly` (`node` or `new_parent` generator-owned), `err:node.cycle`, `err:node.depth_exceeded`, `err:node.index_out_of_range`, `err:node.limit_exceeded`.
- **Undo:** One undo step restores the previous parent and index.
- **Surfaces:** MCP tool `node_reparent`; CLI `eidovra node reparent`. UI: drag and drop in the outliner binds to this command (UI owner, `_interfaces.md`).

Algorithm:

1. Gates; lookups for `node` and `new_parent`.
2. `node == root` returns `err:node.root_protected`. `node` or `new_parent` generator-owned returns `err:node.generated_readonly`.
3. Cycle: if `new_parent` is in `subtree(node)` (checked by walking up the parent map from `new_parent`), return `err:node.cycle` with `node` and `ancestor = node`.
4. Let `old_parent` be the current parent. If `new_parent == old_parent` and `index` equals the current position, return `Ok` with no change (no-op).
5. Index: the valid range is `0 ..= len(new_parent.children)` after removing `node` from `old_parent` when they are the same parent. Otherwise `err:node.index_out_of_range`.
6. Depth: let `h = max depth of subtree(node) relative to node`. The new deepest level is `depth(new_parent) + 1 + h`. If it exceeds `MAX_TREE_DEPTH`, return `err:node.depth_exceeded` with `node` and the new depth.
7. Fan-out: if `new_parent` differs from `old_parent` and `len(new_parent.children) + 1 > MAX_CHILDREN_PER_NODE`, return `err:node.limit_exceeded`.
8. Apply: remove `node` from `old_parent.children`, insert at `index` into `new_parent.children`. Ids and components are unchanged.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-034` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-030` |
| 5 | `node.derived_absent(State, Project, Document, Asset, Node) or node.derived_absent(State, Project, Document, Asset, NewParent)` | `err:node.generated_readonly` | `AC-DATA-030.4` |
| 6 | `\+ map.has(nodes(asset(State, Project, Document, Asset)), Node) or \+ map.has(nodes(asset(State, Project, Document, Asset)), NewParent)` | `err:node.not_found` | `REQ-DATA-030` |
| 7 | `Node == root(asset(State, Project, Document, Asset))` | `err:node.root_protected` | `REQ-DATA-030` |
| 8 | `node.in_subtree(Asset, NewParent, Node)` | `err:node.cycle` | `AC-DATA-030.1` |
| 9 | `NewParent == parent(Asset, Node) and Index == position(Asset, Node)` | `ok(State, data.none, [])` | `AC-DATA-030.1` |
| 10 | `Index > list.len(children_after_detach(Asset, NewParent, Node))` | `err:node.index_out_of_range` | `REQ-DATA-011` |
| 11 | `depth(Asset, NewParent) + 1 + node.height(Asset, Node) > limit.data_tree_depth_max` | `err:node.depth_exceeded` | `REQ-DATA-011` |
| 12 | `NewParent \== parent(Asset, Node) and list.len(children(node(State, Project, Document, Asset, NewParent))) + 1 > limit.data_children_per_node_max` | `err:node.limit_exceeded` | `REQ-DATA-030` |
| 13 | `true` | `ok(node.reparented_state(State, Project, Document, Asset, Node, NewParent, Index), data.none, [])` | `AC-DATA-030.1`, `REQ-DATA-011` |

The payload fields are the variables `Project`, `Document`, `Asset`, `Node`, `NewParent` and `Index`. The rows are the algorithm steps in order:
the lookups (step 1), the generator-owned and root checks (step 2), the cycle (step 3), the no-op (step 4), the index (step 5), the depth
(step 6) and the fan-out (step 7). `node.in_subtree(Asset, N, M)` is true when N is in `subtree(Asset, M)`; `node.height(Asset, M)` is the
largest depth of `subtree(Asset, M)` relative to M; `position(Asset, M)` is the index of M among its parent's children;
`children_after_detach(Asset, P, M)` is the child list of P with M removed when M is a child of P. `node.reparented_state` is the state with
M removed from the children of its old parent and inserted at `Index` in those of NewParent, with ids and components unchanged (step 8).

**Generator.** `gen.NodeReparent` draws the moved node, the new parent and the index of AC-DATA-030.1 over a generated tree. The draws index the
nodes of the tree in preorder, so the fixture maps them to stored ids.

```noema gen.NodeReparent
def gen.NodeReparent :: u64 -> u64 -> reparent_draw.
gen.NodeReparent(Seed, Case) :=
    ReparentDraw(rand.range(seed.derive(Seed, "node"), Case, 0, limit.data_nodes_per_asset_max - 1),
                 rand.range(seed.derive(Seed, "parent"), Case, 0, limit.data_nodes_per_asset_max - 1),
                 rand.range(seed.derive(Seed, "index"), Case, 0, limit.data_children_per_node_max)).
```

### cmd:node.reorder — Change the position of a node among its siblings

- **Satisfies:** REQ-DATA-030, REQ-DATA-011
- **Gating:** REQ-DATA-030, REQ-DATA-011, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, index: u32 }`.
- **Result:** `DataReceipt::None`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found` (PER), `err:asset.not_found`, `err:node.not_found`, `err:node.root_protected`, `err:node.generated_readonly`, `err:node.index_out_of_range`.
- **Undo:** One undo step restores the previous index.
- **Surfaces:** MCP tool `node_reorder`; CLI `eidovra node reorder`. UI: drag within siblings in the outliner binds to this command (UI owner, `_interfaces.md`).

Algorithm: `index` is validated against `0 ..= len(parent.children) - 1` (the sibling set). The node is removed and inserted at `index`. An unchanged index is a no-op. The root returns `err:node.root_protected`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-034` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-030` |
| 5 | `node.derived_absent(State, Project, Document, Asset, Node)` | `err:node.generated_readonly` | `AC-DATA-030.4` |
| 6 | `\+ map.has(nodes(asset(State, Project, Document, Asset)), Node)` | `err:node.not_found` | `REQ-DATA-030` |
| 7 | `Node == root(asset(State, Project, Document, Asset))` | `err:node.root_protected` | `REQ-DATA-030` |
| 8 | `Index >= list.len(children(node(State, Project, Document, Asset, parent(Asset, Node))))` | `err:node.index_out_of_range` | `REQ-DATA-011` |
| 9 | `Index == position(Asset, Node)` | `ok(State, data.none, [])` | `REQ-DATA-030` |
| 10 | `true` | `ok(node.reordered_state(State, Project, Document, Asset, Node, Index), data.none, [])` | `REQ-DATA-030`, `REQ-DATA-011` |

The payload fields are the variables `Project`, `Document`, `Asset`, `Node` and `Index`. The sibling set is the child list of the parent, so the
valid range is `0 ..= len - 1` (row 8); the root has no parent and is refused by row 7 first. `position` and `parent` are as in `node.reparent`.
`node.reordered_state` removes the node and inserts it at `Index` among its siblings.

### cmd:node.rename — Change the name of a node

- **Satisfies:** REQ-DATA-030, REQ-DATA-010
- **Gating:** REQ-DATA-030, REQ-DATA-010, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, name: NodeName }`.
- **Result:** `DataReceipt::None`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found` (PER), `err:asset.not_found`, `err:node.not_found`, `err:node.generated_readonly`, `err:validate.invalid_name`.
- **Undo:** One undo step restores the previous name.
- **Surfaces:** MCP tool `node_rename`; CLI `eidovra node rename`. UI: the outliner's rename field binds to this command (UI owner, `_interfaces.md`).

Algorithm: set `node.name`. A rename to the same name is a no-op.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-034` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-030` |
| 5 | `node.derived_absent(State, Project, Document, Asset, Node)` | `err:node.generated_readonly` | `AC-DATA-030.4` |
| 6 | `\+ map.has(nodes(asset(State, Project, Document, Asset)), Node)` | `err:node.not_found` | `REQ-DATA-030` |
| 7 | `name.invalid(Name)` | `err:validate.invalid_name` | `INV-DATA-006` |
| 8 | `true` | `ok(node.renamed_state(State, Project, Document, Asset, Node, Name), data.none, [])` | `REQ-DATA-010`, `REQ-DATA-030` |

The payload fields are the variables `Project`, `Document`, `Asset`, `Node` and `Name`. `name.invalid` is the name grammar of project-document.md
section 4. `node.renamed_state` sets `node.name` to Name; when Name equals the stored name it is the input state.

### cmd:node.set_transform — Change the local transform of a node

- **Satisfies:** REQ-DATA-030, REQ-DATA-013
- **Gating:** REQ-DATA-030, REQ-DATA-013, REQ-DATA-034
- **Effects:** none
- **Limits:** limit.data_scale_min, limit.data_scale_max, limit.data_translation_max
- **Payload:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, transform: NodeTransform }`.
- **Result:** `DataReceipt::None`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found` (PER), `err:asset.not_found`, `err:node.not_found`, `err:node.generated_readonly`, `err:validate.invalid_transform` (details `reason`).
- **Undo:** One undo step restores the previous transform.
- **Surfaces:** MCP tool `node_set_transform`; CLI `eidovra node set-transform`. UI: the transform inspector and viewport gizmos bind to this command (UI owner, `_interfaces.md`).

Algorithm: validate the transform (INV-DATA-008 rules; no silent normalization of the rotation); set `node.transform`.
An unchanged transform is a no-op. Changing a transform changes world transforms of the subtree, which are derived
values and are recomputed on query (asset-node.md §4.1).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-034` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-030` |
| 5 | `node.derived_absent(State, Project, Document, Asset, Node)` | `err:node.generated_readonly` | `AC-DATA-030.4` |
| 6 | `\+ map.has(nodes(asset(State, Project, Document, Asset)), Node)` | `err:node.not_found` | `REQ-DATA-030` |
| 7 | `transform.invalid(Transform, limit.data_scale_min, limit.data_scale_max, limit.data_translation_max)` | `err:validate.invalid_transform` | `INV-DATA-008` |
| 8 | `Transform == transform(node(State, Project, Document, Asset, Node))` | `ok(State, data.none, [])` | `REQ-DATA-013` |
| 9 | `true` | `ok(node.transform_set_state(State, Project, Document, Asset, Node, Transform), data.none, [])` | `REQ-DATA-013`, `AC-DATA-030.5` |

The payload fields are the variables `Project`, `Document`, `Asset`, `Node` and `Transform`. `transform.invalid` is the validation of
INV-DATA-008; the rotation is checked by GEO, which names its constant, and the scale and translation bounds are the three limits of this
row. Row 8 is the no-op of the algorithm: the transform is unchanged, and the world transforms, which are derived, are not recomputed.
`node.transform_set_state` is the state with `node.transform` set to Transform.

### cmd:node.set_semantic_tags — Replace the tag set of a node

- **Satisfies:** REQ-DATA-030, REQ-DATA-018
- **Gating:** REQ-DATA-030, REQ-DATA-018, REQ-DATA-034
- **Effects:** none
- **Limits:** limit.data_tags_per_node_max
- **Payload:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, tags: [SemanticTag] }`. `tags` may be empty; an empty list removes the `Semantic` component.
- **Result:** `DataReceipt::None`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found` (PER), `err:asset.not_found`, `err:node.not_found`, `err:node.generated_readonly`, `err:component.unknown_tag` (details `tag`), `err:component.invalid_payload` (duplicate tag, or category placement rule INV-DATA-018), `err:component.limit_exceeded` (more than `MAX_TAGS_PER_NODE`).
- **Undo:** One undo step restores the previous tag set.
- **Surfaces:** MCP tool `node_set_semantic_tags`; CLI `eidovra node set-semantic-tags`. UI: the tag editor in the inspector binds to this command (UI owner, `_interfaces.md`).

Algorithm:

1. Gates; lookups.
2. Each tag string passes `SemanticTag::new`; the first unknown returns `err:component.unknown_tag`.
3. Duplicates return `err:component.invalid_payload`; more than `MAX_TAGS_PER_NODE` returns `err:component.limit_exceeded`.
4. A `category.*` tag is allowed only when `node == asset.root`, and at most one; otherwise `err:component.invalid_payload` with rule INV-DATA-018.
5. If `tags` is empty, remove the `Semantic` component. Otherwise set `Semantic(SemanticTags(tags))`.
6. Validation of the asset must report no error.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-034` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-030` |
| 5 | `node.derived_absent(State, Project, Document, Asset, Node)` | `err:node.generated_readonly` | `AC-DATA-030.4` |
| 6 | `\+ map.has(nodes(asset(State, Project, Document, Asset)), Node)` | `err:node.not_found` | `REQ-DATA-030` |
| 7 | `tags.unknown(Tags)` | `err:component.unknown_tag` | `REQ-DATA-018` |
| 8 | `tags.duplicate(Tags)` | `err:component.invalid_payload` | `REQ-DATA-018` |
| 9 | `list.len(Tags) > limit.data_tags_per_node_max` | `err:component.limit_exceeded` | `REQ-DATA-018` |
| 10 | `tags.category_misplaced(Asset, Node, Tags)` | `err:component.invalid_payload` | `INV-DATA-018` |
| 11 | `true` | `ok(node.tags_set_state(State, Project, Document, Asset, Node, Tags), data.none, [])` | `REQ-DATA-018` |

The payload fields are the variables `Project`, `Document`, `Asset`, `Node` and `Tags`. The rows are the steps in order: the lookups (step 1),
each tag through `SemanticTag::new` (step 2), duplicates and the count (step 3), the `category.*` placement (step 4). `tags.unknown(Tags)` is
true when a string of Tags does not pass `SemanticTag::new` (the vocabulary and the length bound of components.md section 5.1); a tag longer
than the bound is refused through this row: every refusal of `SemanticTag::new` is `err:component.unknown_tag`. `tags.duplicate(Tags)` is true when Tags
holds a repeated tag; `tags.category_misplaced(Asset, Node, Tags)` is true when Tags holds a `category.*` tag and Node is not the root of
Asset, or holds more than one. `node.tags_set_state` removes the `Semantic` component for an empty list and sets
`Semantic(SemanticTags(Tags))` otherwise (step 5).

## Requirements

### REQ-DATA-030 — Node commands change the stored tree only through the hierarchy rules

- **Statement:** `node.create`, `node.delete`, `node.reparent`, `node.reorder`, `node.rename`, `node.set_transform` and `node.set_semantic_tags` change only the named asset, apply the rules of asset-node.md §5 and the reference rules of references.md, and leave every other node unchanged.
- **Priority:** must

#### AC-DATA-030.1 — Reparent correctness

- **Criterion:** For 100,000 random reparent commands on random stored trees, the outcome is `Ok` exactly when the target is not in the moved subtree, the root is not moved, the depth limit holds, the index is in range and the fan-out limit holds; on `Ok` the resulting tree satisfies INV-DATA-004 and the moved subtree's ids and components are unchanged. Classification accuracy 100%.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, reparent_draw,
        holds(is_ok(data.reparent_outcome(D)) == ((\+ data.target_in_moved_subtree(D)) and (\+ data.moves_root(D))
            and data.depth_within_limit(D) and data.index_in_range(D) and data.fanout_within_limit(D)))
        & (holds(is_ok(data.reparent_outcome(D)))
            => holds(array.len(validate.asset_issues_rule(data.result_asset(D), "INV-DATA-004")) == 0
                and data.moved_subtree_unchanged(D)))).
evidence := sampled(gen.NodeReparent, 100000).
```

#### AC-DATA-030.2 — Delete cascade

- **Criterion:** For 10,000 random deletes of subtrees with no external reference, the resulting asset contains exactly the nodes not in the subtree, `Document::overrides` and `Document::conflicts` are byte-identical to their values before the command (entries and conflicts that name a removed node stay, ADR-0519), and the result satisfies INV-DATA-004 in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, node_delete_case,
        (holds((\+ data.has_external_reference(C)))
            => holds(data.result_node_ids(C) == data.nodes_outside_subtree(C)
                and canon.encode(overrides(data.document_after(C))) == canon.encode(overrides(data.document_before(C)))
                and canon.encode(conflicts(data.document_after(C))) == canon.encode(conflicts(data.document_before(C)))
                and array.len(validate.asset_issues_rule(data.result_asset(C), "INV-DATA-004")) == 0))).
evidence := sampled(gen.NodeDelete, 10000).
```

#### AC-DATA-030.3 — Reject rule

- **Criterion:** For 10,000 random subtrees with one collider naming a node in the subtree, `node.delete` returns `err:node.in_use` with that collider's rule in `referrers`, and the state is unchanged, in 100% of cases. For 10,000 random subtrees that contain a bone named by a Skin influence (R08), or the value of a generator mount (R26), `node.delete` also returns `err:node.in_use` with that rule, and the state is unchanged, in 100% of cases, including when a Cascade row would also apply (precedence, references.md §1).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, collider_delete_case,
        holds(data.node_delete_outcome(C) == Err("node.in_use")
            and array.contains(data.error_referrer_rules(C), data.collider_rule())
            and content_hash(state_after(C)) == content_hash(state(C))))
    & all(C, bone_or_mount_delete_case,
        holds(data.node_delete_outcome(C) == Err("node.in_use")
            and array.contains(data.error_referrer_rules(C), data.case_rule(C))
            and content_hash(state_after(C)) == content_hash(state(C)))
        & (holds(data.cascade_applies(C)) => holds(data.node_delete_outcome(C) == Err("node.in_use")))).
evidence := [sampled(gen.ColliderDeleteCase, 10000), sampled(gen.BoneOrMountDeleteCase, 10000)].
```

#### AC-DATA-030.4 — Generator-owned rejection

- **Criterion:** For 50,000 random node commands whose target or parent is a derived id absent from the stored tree, 100% are rejected with `err:node.generated_readonly` and the state is unchanged (equal `ContentHash`).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, derived_absent_node_command,
        holds(data.node_command_outcome(C) == Err("node.generated_readonly")
            and content_hash(state_after(C)) == content_hash(state(C)))).
evidence := sampled(gen.DerivedAbsentNodeCommand, 50000).
```

#### AC-DATA-030.5 — Transform fidelity

- **Criterion:** For 100,000 random valid `NodeTransform` values (both variants), `node.set_transform` followed by `qry:node.get` returns a transform whose canonical bytes equal the submitted transform's bytes, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, node_transform,
        holds(canon.encode(data.read_back_transform(T)) == canon.encode(T))).
evidence := sampled(gen.NodeTransform, 100000).
```

## Testing requirements

TEST-DATA-030 in `tests.md`.
