# Assets and nodes: stored tree, effective tree, transforms, hierarchy rules

Owner: DATA. Contract basis: `architecture/contracts.md` §3 (generated data is derived and is
materialized into the project only by an explicit bake), §3.1 (an asset is a tree of nodes), §6.4
(reference validity), §7.2 (spaces; `world = parent.world ∘ local`). Decisions: ADR-0204 (children lists
are the only hierarchy representation), ADR-0206 (generated nodes are not stored; the stored tree holds
authored and baked nodes only), ADR-0215 (`NodeTransform`: TRS or affine stored transforms). Crate: `eidovra-data`; transform types from `eidovra-geometry`.

## 1. Stored and effective trees

Two trees of nodes exist for one asset, and the model keeps them apart:

| Tree | Where it lives | Contains | Mutated by |
|---|---|---|---|
| **Stored tree** | `Asset::nodes` in `project` (persisted) | Nodes with provenance `Authored` or `Baked` | DATA commands (`node.*`, `component.*`, `asset.*`) and EDIT's `bake` |
| **Effective tree** | Computed view: stored tree, composed with the generator output of each generator instance mounted on a stored node (§2, `generator_mounts`; `derived` layer) and with override layers (EDIT) | All four provenance variants | Never stored; recomputed from its inputs |

Consequences that the rest of this file relies on:

- `Asset::nodes` never contains a node whose provenance is `Generated` or `Override`. Such nodes exist
  only in the effective tree. This keeps generated content out of persisted state, as contracts §3
  requires (`derived`, materialized only by bake).
- Every `children` list of a stored node contains only stored ids. A stored node never has a generated
  parent.
- A generator-owned (`Generated`) node is addressed by its derived id. A DATA command that names a
  derived id absent from the stored tree is rejected with `err:node.generated_readonly` (§4). The check
  uses only the id origin and the stored tree, so its result never depends on whether the `derived`
  cache is present (contracts §3: derived data is a reproducible cache).
- Override nodes (`Provenance::Override`) are EDIT's; EDIT stores them in its override layers, not in
  `Asset::nodes`.

## 2. Asset

### type:Asset — A rooted tree of nodes with a name

- **Owner:** DATA

```rust
pub struct Asset {
    pub id: Id<Asset>,
    pub name: AssetName,                          // project-document.md §4
    /// The single root. Must be a key of `nodes` (INV-DATA-004).
    pub root: Id<Node>,
    /// Every stored node of the asset, keyed by id. At most MAX_NODES_PER_ASSET entries.
    pub nodes: OrdMap<Id<Node>, Node>,
    /// Generator instances whose output is composed into this asset (DEF-DATA-R1-005; rows R25 and R26).
    /// Key: an instance of the same document. Value: the stored node of this asset that the instance's output
    /// root is attached under. At most one entry per instance in the whole document (INV-DATA-032).
    pub generator_mounts: OrdMap<Id<GeneratorInstance>, Id<Node>>,
}
```

- `generator_mounts` is the only link between a generator instance and an asset. `GeneratorInstance` (SYN) has no
  asset field, so the link is stored here, in DATA's type. A generated subtree is attached under a stored node;
  its root is the generator's output root, whose derived id is `Id::derived` of its key (identity.md §3).
- An instance with no mount produces no effective nodes in any asset. An instance mounted in one asset is mounted in
  no other asset of the same document.
- The asset's **object space** is the frame in which the root's `transform` is expressed. The root's
  parent frame is the identity, so `world(root) = root.transform.to_affine()`.
- An asset has no kind field. Its category is a semantic tag on the root node (`category.*`,
  components.md §5). A creature, a tree, a terrain patch and a structure are assets of the same type
  that differ only by tags and components.
- `asset.create` produces exactly one stored node (the root).

## 3. Node

### type:Node — One element of an asset tree

- **Owner:** DATA

```rust
pub struct Node {
    pub id: Id<Node>,
    pub name: NodeName,                               // project-document.md §4
    /// Ordered child ids. Order is significant and canonical. Each id appears at most once in the
    /// whole stored tree; the parent of a node is the unique node whose `children` contains it.
    pub children: Vec<Id<Node>>,
    /// Local transform in parent space (`type:NodeTransform`; `Trs` or `Affine`, ADR-0215).
    pub transform: NodeTransform,
    /// At most one component per key. Always contains `ComponentKey::Provenance`
    /// (INV-DATA-007). Contains `ComponentKey::Semantic` only when the tag set is non-empty (INV-DATA-009).
    pub components: OrdMap<ComponentKey, Component>,
}
```

- `parent` is not stored (ADR-0204). Parent lookup scans the asset; the cost bound is O(N) per lookup,
  with N at most `MAX_NODES_PER_ASSET`. Operations that need many parent lookups build a parent map once
  in their own local value (allowed by contracts §2 rule 3).
- `Node::transform` has type `NodeTransform` (`type:NodeTransform`, rulings-r1 R4.7, ADR-0215). For the `Trs` variant, `Transform`
  (GEO) has translation `Vec3`, rotation `Quat` and scale `Vec3`, all finite `f64` (INV-DATA-008). The identity is
  `Trs(translation (0,0,0), rotation (0,0,0,1), scale (1,1,1))`.
- Node ids are unique within a project by construction (rulings-r1 R3.6). Authored ids are allocated from distinct
  replica and counter pairs (identity.md §4.1), derived ids are kind-separated (identity.md §3.1, ADR-0209), and
  INV-DATA-029 checks the property on every project validation. A command that addresses a node names its document
  and asset in its payload, so routing never searches other documents.

**Entity declarations.** The nodes of an asset and the components of a node are stated once, as data (`architecture/state-model.md`
section 11). Node ids are unique within a project by construction (rulings-r1 R3.6, INV-DATA-029); the clause for `node` does
not state `unique(project)` yet, for the reason given with `asset` in `project-document.md` section 2.1 (the primary home of
`document` is a resolver, so `project` is not an ancestor on the chain of a node), and gains it, with the links to R3.6 and INV-DATA-029, when the generator
enumerates an ancestor through the named `stored` home of `document`. A
component that is one variant of `Component` under its own key is a singleton entity: `skeleton.exists(S, D, A, N)` holds when
the node has a `Skeleton` component, `skeleton.get(S, D, A, N)` is the `Skeleton`; a component under another variant than its
key reads as absent.

```noema data.node_entities
entity node :: [of(node), in(asset, [nodes]), code("node.not_found")].
entity component :: [of(component), in(node, [components]), code("component.not_found")].
entity skeleton :: [of(skeleton), in(node, [components, at(Skeleton()), as('Skeleton')]), code("component.not_found")].
entity skin :: [of(skin_weights), in(node, [components, at(Skin()), as('Skin')]), code("component.not_found")].
entity geometry :: [of(geometry), in(node, [components, at(Geometry()), as('Geometry')]), code("component.not_found")].
```

### type:NodeTransform — Local transform stored on a node

- **Owner:** DATA

```rust
/// Canonical encoding: variant index 0 for `Trs`, 1 for `Affine` (serialization.md §3). ADR-0215.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum NodeTransform {
    /// Translation, rotation and scale; the form of every command-created node.
    Trs(Transform),
    /// A general affine map, stored when a baked result does not decompose exactly into TRS (EDIT).
    Affine(Affine3),
}

impl NodeTransform {
    pub const IDENTITY: NodeTransform = NodeTransform::Trs(Transform::IDENTITY);
    /// `Affine3::from_transform` for `Trs`; the stored value for `Affine`. Every world transform uses this.
    pub fn to_affine(&self) -> Affine3;
    /// INV-DATA-008 for `Trs` (GEO's `Transform::validate` and the limits of ADR-0213); for `Affine`, finite entries,
    /// `|t_i| <= MAX_TRANSLATION_M` and `|det(m)| > GEO_EPS_DET` (ADR-0215). The error is `err:validate.invalid_transform`.
    pub fn validate(&self) -> Result<(), ModelError>;
}
```

- A bake (EDIT) writes `Trs` when its result decomposes exactly and `Affine` otherwise; DATA stores whichever variant
  it is given and validates it.

## 4. Coordinate systems and composition

| Frame | Definition |
|---|---|
| Node-local | The frame of `node.transform`, which maps node space into parent space. |
| Object (asset) | The parent frame of the root. `world(root)` equals `root.transform`. |
| World | Object frame composed with the asset's placement in a scene (ENV). DATA does not define placement. |

For each node `c` with parent `p`:

```
world(root) = root.transform.to_affine()
world(c)    = world(p) ∘ c.transform.to_affine()
```

where `A ∘ B` is GEO's `Affine3::compose` (applies `B` first, then `A`). The composition is affine, not
TRS: a node with non-uniform scale under a rotated parent can produce shear, so world transforms are
`Affine3` values. The multiplication order above is fixed and no caller may change it.

### 4.1 Algorithm `world_transforms`

- Input: `nodes: &OrdMap<Id<Node>, Node>`, `root: Id<Node>`. The stored tree or an effective tree
  supplied by EDIT as a map of the same type.
- Output: `Result<OrdMap<Id<Node>, Affine3>, ModelError>`; one entry per reachable node.
- Local state: `visited: OrdSet<Id<Node>>` (nodes ever entered), `on_path: OrdSet<Id<Node>>` (nodes entered and not
  yet left), and the output map. Both sets are values the function constructs itself (contracts §2 rule 3).
- Work items are `Enter(n, w)` and `Exit(n)`; the stack starts as `[Enter(root, nodes[root].transform.to_affine())]`.
- Step 0 (DEF-DATA-R7-134): if `root` is not a key of `nodes`, return `Err(err:node.not_found)` with `details.node = root`
  before any other step. An absent root is reachable with an effective tree supplied by EDIT.
- Steps:
  1. Pop an item.
  2. `Enter(n, w)`: if `n` is in `on_path`, return `Err(err:node.cycle)` with `details.node = n` and
     `details.ancestor = n`, the node that closes the cycle. Otherwise, if `n` is in `visited`, return
     `Err(err:node.multiple_parents)` with `details.node = n` (the node has two parents, which INV-DATA-004 forbids
     but which is not a cycle). Otherwise insert `n` into `visited` and `on_path`, write `n -> w` into the output,
     push `Exit(n)`, then for each child `c` of `n` in reverse `children` order, if `c` is missing from `nodes`
     return `Err(err:node.not_found)` with `details.node = c`, else push `Enter(c, w ∘ nodes[c].transform.to_affine())`.
  3. `Exit(n)`: remove `n` from `on_path`.
  4. Stop when the stack is empty.
- Complexity: O(N) node visits and O(N log N) map operations, N = number of reachable nodes.
- Traversal order is deterministic because `children` is ordered; reverse order on push makes the visit order the
  children order.
- A stored tree that satisfies INV-DATA-004 never produces either error, so both errors are reachable only from
  a tree that already violates validation (decode of corrupt data or an effective tree supplied by EDIT).

## 5. Hierarchy rules

These are the rules the commands in `operations.md` apply. Each rule names its error code.

| Rule | Statement | Error |
|---|---|---|
| Subtree | `subtree(n)` is `n` and all descendants in DFS preorder following `children`. | — |
| Cycle | Reparenting `n` under `p` is forbidden when `p` is in `subtree(n)`. | `err:node.cycle` |
| Depth | `depth(root) = 0`; `depth(child) = depth(parent) + 1`. Maximum depth `MAX_TREE_DEPTH` (64). A move that makes any node of `subtree(n)` deeper than 64 is rejected. | `err:node.depth_exceeded` |
| Root | The root cannot be deleted or reparented. | `err:node.root_protected` |
| Index | Insert and move indices are in `0..=len(children)` of the target parent, measured after removing the moved node when the parent is unchanged. | `err:node.index_out_of_range` |
| Fan-out | A node has at most `MAX_CHILDREN_PER_NODE` (4096) children. | `err:node.limit_exceeded` |
| Generator-owned | A node id that is not in the stored tree and has origin `Derived` is generator-owned (or belongs to an override). No DATA command changes it, creates a child under it, or reparents under it. | `err:node.generated_readonly` |
| Baked | A stored node with provenance `Baked` is an ordinary editable node. | — |
| Stored provenance | Only `Authored` and `Baked` may appear in the stored tree (INV-DATA-007, INV-DATA-014). No command can insert another provenance: `node.create` writes `Authored`, `asset.duplicate` writes `Authored`, and `component.add`/`component.set` refuse the `Provenance` key with `err:component.key_not_settable`. A decoder that meets another provenance returns `err:validate.decode_failed`. No command returns a code for this rule, so the rule has exactly the reachable path decode. (DEF-DATA-R1-021.) | `err:validate.decode_failed` on decode |
| Mount point | A stored node that is the value of a `generator_mounts` entry (R26) cannot be deleted while the mount exists. | `err:node.in_use` (R26) |
| Mount uniqueness | Each generator instance is mounted at most once per document (INV-DATA-032). `asset.create` and `asset.duplicate` never write a mount, and `asset.duplicate` never copies one. The command that writes a mount is SYN's or EDIT's; it must refuse a second mount of an instance, and `validate.document` reports INV-DATA-032 for a stored state that has one. | Validation issue INV-DATA-032 |

### REQ-DATA-011 — An asset is a rooted tree of nodes with stable identities

- **Statement:** The stored tree of an asset is one root node and a set of nodes in which every node except the root has exactly one parent, the root has none, there are no cycles, and every node is reachable from the root. Node identities are stable as specified in identity.md.
- **Priority:** must

#### AC-DATA-011.1 — Tree shape

- **Criterion:** For 100,000 random sequences of create, reparent and delete commands on generated assets, after every step `validate.asset` reports zero INV-DATA-004 issues, and the set of nodes reachable from the root equals `nodes.keys()` in 100% of steps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Seq, asset_command_run, all(I, u64,
        (holds(I < array.len(steps(Seq)))
            => holds(array.len(validate.asset_issues_rule(data.asset_after_step(Seq, I), "INV-DATA-004")) == 0
                     and array.as_set(tree.reachable_from_root(data.asset_after_step(Seq, I))) == array.as_set(map.keys(tree.nodes(data.asset_after_step(Seq, I)))))))).
evidence := sampled(gen.AssetCommandRun, 100000).
```

#### AC-DATA-011.2 — Creation default

- **Criterion:** `asset.create` produces an asset with `nodes.len() == 1`, `root` equal to the only key, `root.transform` equal to the identity transform, and components with exactly the key `Provenance`, plus the key `Semantic` only when the command supplied at least one tag, in 100% of 10,000 creations.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(10000, asset_fields)].
do := [cmd:asset.create(fixture.project(), fixture.document(), name(each(given)), root_name(each(given)), tags(each(given)), fixture.replica(), fixture.state())].
expect := [data.node_count(data.created_asset(each(given))) == 1,
    root(data.created_asset(each(given))) == data.root_map_key(data.created_asset(each(given))),
    transform(root_node(data.created_asset(each(given)))) == transform.identity(),
    component_keys(root_node(data.created_asset(each(given)))) == (tags(each(given)) == [] -> [Provenance()] ; [Provenance(), Semantic()])].
```

### REQ-DATA-012 — World transforms compose from the root by the fixed formula

- **Statement:** The world transform of every node is computed by the formula of §4 with the algorithm of §4.1, and every consumer of world transforms (renderer, rigging, physics, export) obtains them from this definition.
- **Priority:** must

#### AC-DATA-012.1 — Composition against a reference

- **Criterion:** For 10,000 random assets of depth up to 64 with random finite transforms, `world_transforms` agrees with an independent reference computed by multiplying 4x4 homogeneous matrices in f64 with the `eidovra-math` wrapper, with component-wise absolute difference at most 1e-12 times the largest absolute matrix entry, in 100% of nodes.
- **Verification:** numerical
- **Class:** approximate (tolerance 1e-12 relative to the largest absolute matrix entry)

```formal
statement := all(A, asset,
        all(N, id(node),
            holds(array.any(data.node_ids(A), Same(N)))
            => all(I, matrix_index,
                holds(f64.abs(data.world_entry(A, N, I) - data.reference_world_entry(A, N, I))
                    =< 1.0e-12 * data.matrix_max_abs(data.reference_world(A, N)))))).
evidence := sampled(gen.RandomAsset(64), 10000).
```

#### AC-DATA-012.2 — Bit-exact reruns

- **Criterion:** Calling `world_transforms` twice on the same asset gives bitwise-equal results for all nodes in 100% of 10,000 assets, on native and wasm32 builds.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [generated(10000, asset), platform("native"), platform("wasm32"), calls("world_transforms twice on the same asset")].
reference := first_call_on_same_build.
tolerance := exact.
expect := [bitwise_equal(second_call_result, first_call_result) == true].
```

### REQ-DATA-013 — Transforms are validated at every boundary

- **Statement:** A transform with a non-finite component, a rotation that is not a unit quaternion within the GEO tolerance, a scale component outside `MIN_SCALE <= |s| <= MAX_SCALE`, or a translation component with `|t| > MAX_TRANSLATION_M` is rejected at command ingestion and at decoding, with the single validator of GEO's limits (ADR-0213). No stored transform violates these rules.
- **Priority:** must

#### AC-DATA-013.1 — Rejection

- **Criterion:** For 100,000 generated transforms including NaN, both infinities, zero scales, scales of magnitude exactly 1e-8 and exactly 1e-8 minus one ulp, scales of exactly 1e8 and 1e8 plus one ulp, translations of exactly 1e6 and 1e6 plus one ulp, and rotations with `| |q| - 1 | = 1e-12` and `1.0000000000011e0` lengths, the validator accepts exactly the transforms with finite components, `1e-8 <= |s| <= 1e8` on every scale component, `|t| <= 1e6` on every translation component, and rotation length within 1e-12 of 1. Classification accuracy 100%.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, transform,
        holds(is_ok(data.transform_check(T)) == (transform.finite(T)
            and data.scales_within(scale(T), 1.0e-8, 1.0e8)
            and data.translations_within(translation(T), 1.0e6)
            and f64.abs(quat.norm(rotation(T)) - 1.0) =< 1.0e-12))).
evidence := sampled(gen.Transform, 100000).
```

### REQ-DATA-014 — Generator-owned nodes are never stored and cannot be changed by DATA commands

- **Statement:** The stored tree never contains a generator-owned node (provenance `Generated`) or an override node (provenance `Override`). A DATA command that names a derived id absent from the stored tree, or that would create a child under such an id, is rejected with `err:node.generated_readonly` (or `err:component.generated_readonly` for component commands). Changes to generated content go through EDIT's override commands, or through a bake that stores the node as `Baked` first.
- **Priority:** must

#### AC-DATA-014.1 — Read-only enforcement

- **Criterion:** For 50,000 random `node.*` and `component.*` commands targeting derived ids absent from the stored tree (including creation under such a parent), 100% are rejected with the code of §5 and the state is unchanged (equal `ContentHash`).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, derived_absent_command,
        holds(data.command_outcome(C) == Err(readonly_code(C))
            and content_hash(state_after(C)) == content_hash(state(C)))).
evidence := sampled(gen.DerivedAbsentCommand, 50000).
```

#### AC-DATA-014.2 — Stored form

- **Criterion:** For 10,000 generated stored assets produced by the command sequences of the test generator, no stored node has provenance `Generated` or `Override` (INV-DATA-014), in 100% of assets.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, stored_asset,
        all(N, id(node),
            holds(array.any(data.node_ids(A), Same(N)))
            => holds(data.provenance(A, N) \== Generated() and data.provenance(A, N) \== Override()))).
evidence := sampled(gen.StoredAsset, 10000).
```

### REQ-DATA-035 — Bake closure and traversal errors are exact

- **Statement:** After a bake of any generated node, every stored `children` list refers only to stored ids, and `world_transforms` returns `err:node.cycle` only for a real cycle and `err:node.multiple_parents` only for a node with two parents.
- **Priority:** must

#### AC-DATA-035.1 — Bake closure

- **Criterion:** For 10,000 generated subtrees of depth up to 8 and a bake of their root, after the bake every stored node's `children` entries are keys of the stored `nodes` map, and every generated descendant is stored with provenance `Baked` and its unchanged derived id, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, generated_subtree,
        holds(data.children_closed(data.after_bake(S))
            and data.descendants_baked_keep_ids(data.after_bake(S)))).
evidence := sampled(gen.GeneratedSubtree(8), 10000).
```

#### AC-DATA-035.2 — Traversal error classes

- **Criterion:** For 10,000 generated node maps, of which half have one injected back edge (a child that is an ancestor) and half have one node listed under two parents (with no cycle), `world_transforms` returns `err:node.cycle` exactly for the first half and `err:node.multiple_parents` exactly for the second, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, node_map_case,
        holds(is_back_edge_case(M) == (data.world_transforms(M) == Err("node.cycle")))
        & holds(is_shared_parent_case(M) == (data.world_transforms(M) == Err("node.multiple_parents")))).
evidence := sampled(gen.NodeMapCase, 10000).
```

## 6. Asset and node identity across operations

| Operation | Effect on ids |
|---|---|
| `node.create` | A new authored id from the envelope replica. |
| `node.delete` | The subtree ids are removed; reference rules of `references.md` apply. Ids are never reused (REQ-DATA-001). |
| `node.reparent`, `node.reorder`, `node.set_transform`, `node.rename`, `node.set_semantic_tags` | Ids unchanged. |
| `asset.duplicate` | Every copied stored node gets a new authored id; provenance of copies is `Authored` (`references.md` §3). |
| Regeneration (SYN and EDIT) | Generated nodes keep their derived ids when their DerivationKey recurs; they are not stored. |
| Bake (EDIT) | Copies the generated node into the stored tree with its derived id and provenance `Baked`. The id does not change. |

## 7. Edge cases

- An asset whose root is its only node: `children` is empty; the world transform equals the root transform.
- A bake (EDIT) of a generated node stores the node and, by EDIT's closure rule, every generated descendant of it,
  each as `Baked` with its own derived id. The generated ancestor chain is baked first. After any bake, no stored
  `children` list refers to a non-stored id (INV-DATA-004; DEF-DATA-R1-008). Acceptance: AC-DATA-035.1.
- A node with 4,096 children: an insert that would make it 4,097 fails with `err:node.limit_exceeded`.
- Moving a node to its current parent at its current index is a no-op: the transition returns `Ok`
  with an unchanged `ContentHash`.
- Deleting the only child of the root leaves `children` empty; this is valid.
- Deleting a node whose subtree contains any non-stored (derived) id is impossible by construction,
  because stored subtrees contain only stored ids. A baked node under a generated node is not possible:
  baking a node bakes its whole generated ancestor chain first (EDIT rule; the stored tree stays closed).

## 8. Resource constraints

| Quantity | Limit | Source |
|---|---|---|
| Nodes per asset | `MAX_NODES_PER_ASSET` = 65,536 | limits.md |
| Depth | `MAX_TREE_DEPTH` = 64 | limits.md |
| Children per node | `MAX_CHILDREN_PER_NODE` = 4,096 | limits.md |
| Assets per document | `MAX_ASSETS_PER_DOCUMENT` = 4,096 | limits.md |

Cost of `world_transforms`: O(N log N) with N up to 65,536.

## Testing requirements

TEST-DATA-011 to TEST-DATA-013 in `tests.md`. TEST-DATA-014 covers the stored-provenance rule.
