# EDIT bake: materializing derived data, flattening overrides, destructive raster

Owner: EDIT (namespace `bake`, contracts §9.1). Basis: contracts §3 (derived data is materialized only by an explicit
bake), DATA asset-node.md §1 and §4 (stored tree is closed; `Baked` provenance; `source_hash`), DATA components.md §3,
`precedence.md` (composition), `model.md` §8 (`BakeRequest`). Decisions: ADR-0505 (what bake materializes, shadowing),
ADR-0506 (destructive raster is explicit and separate), ADR-0514 (conflict.bake baseline), ADR-0515 (transform bakes, in part
superseding ADR-0513).

## 1. Principles

1. **Exactness.** A bake changes the representation of data, never the effective result. Every bake that succeeds
   leaves `EffectiveHash` (model.md §9.1) equal to its baseline (INV-EDIT-009). The baseline is the hash before the command
   for `bake.node`, `bake.instance`, `bake.layer` and `bake.raster_detach`. For `conflict.bake` the baseline is the hash of
   the composition with the parked entry forced Active (§5, ADR-0514), because that entry was not applied before the
   command. If the check fails, the bake is refused with `err:bake.hash_mismatch` and nothing changes.
2. **Reversibility.** Every bake is a document command. One undo step restores the state before the bake (DATA
   REQ-DATA-028 for counters; ids allocated by a bake are never reissued).
3. **Only derived or overridden data moves.** Bake copies generated output into the stored tree (`Baked`) and flattens
   geometry and transform overrides into it. It never converts a surface attribute override or a pixel override into
   authored geometry (ADR-0505).
4. **Freeze, not copy.** A baked node keeps its derived id. It shadows the generator output of that id from then on
   (precedence.md §4). The bake therefore freezes the node: regeneration no longer changes it.

### type:BakeCommand — Payload enum of the `bake` namespace

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum BakeCommand {
    Node { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node> },           // §2
    Instance { project: Id<Project>, document: Id<Document>, instance: Id<GeneratorInstance> },        // §3
    Layer { project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer> },                  // §4
    RasterDetach { project: Id<Project>, document: Id<Document>, binding: Id<RenderBinding>, frame: u32, confirm_lose: u32 }, // §6
}
```

The four variants are the four `cmd:bake.*` commands of this file. `BakeRequest` (model.md §8) is the same information without
the project and document, used by `qry:bake.plan`.

## 2. `bake.node` — materialize one generated node

### cmd:bake.node — Materialize a generated node and its closure

- **Satisfies:** REQ-EDIT-019, REQ-EDIT-022, REQ-EDIT-026
- **Gating:** REQ-EDIT-012, REQ-EDIT-019, REQ-EDIT-022, REQ-EDIT-023, REQ-EDIT-024, REQ-EDIT-025, REQ-EDIT-026
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node> }`. `node` is a derived id of the effective tree of `asset`.
- **Result:** `EditReceipt::Baked { baked_nodes, layers_removed: 0, detached: None }`. The ids are listed by `qry:bake.plan` (§7).
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found, err:document.not_open` (the standard gates), `err:asset.not_found` (DATA), `err:bake.not_generated` (the node is stored, `Baked` already, or absent from the effective tree), `err:bake.limit_exceeded` (`limit` = `nodes`: the closure exceeds `MAX_NODES_PER_ASSET` (DATA limits.md)), `err:bake.hash_mismatch`, `err:override.output_unavailable`, `err:validate.id_exhausted` (§8).
- **Undo:** restores the asset's stored tree, the provenance of every node of the closure, and the conflicts.
- **Surfaces:** MCP `bake_node`; CLI `eidovra bake node`. UI: `ui:control.document_hierarchy.bake_node` (the context action "Bake node" of a generated node row; panel-registry-edit-controls.md §1).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-EDIT-019` |
| 6 | `\+ bake.node_is_generated(State, Document, Asset, Node)` | `err:bake.not_generated` | `REQ-EDIT-019` |
| 7 | `bake.closure_exceeds_nodes(State, Document, Asset, Node)` | `err:bake.limit_exceeded` | `REQ-EDIT-019`, `REQ-EDIT-023` |
| 8 | `bake.output_missing(State, Document, Asset)` | `err:override.output_unavailable` | `AC-EDIT-023.4` |
| 9 | `bake.exactness_fails(State, Document, Asset, Node)` | `err:bake.hash_mismatch` | `AC-EDIT-019.1` |
| 10 | `alloc.exhausted(State, Replica, bake.new_id_count(State, Document, Asset, Node))` | `err:validate.id_exhausted` | `AC-EDIT-012.4` |
| 11 | `true` | `ok(bake.node_state(State, Document, Asset, Node, Replica), Baked(bake.stored_count(State, Document, Asset, Node), 0, None()), [])` | `REQ-EDIT-019`, `REQ-EDIT-022` |

### 2.1 Closure

`closure(N)` is the set of nodes, in the effective tree of the asset, consisting of:

1. every generated ancestor of `N` up to the root (DATA asset-node.md §5: a stored node never has a generated parent, so the
   chain is baked top down);
2. `N`;
3. every generated descendant of `N` (the generated subtree).

Stored descendants of `N` are not in the closure; their ids are already stored. Generated subtrees are closed, so the stored tree
stays closed (DATA `asset-node.md` §1, rule that stored nodes have only stored parents).

### 2.2 Algorithm

```text
Gates. N must be a generated node of the effective tree, not a key of Asset::nodes.
       Otherwise err:bake.not_generated.
C := closure(N)                                  // ordered by depth, then by node id
if |C| > MAX_NODES_PER_ASSET - |stored nodes| then err:bake.limit_exceeded.
tier0 := the generator output of each node of C (tier 0 of precedence.md §3.2, before any EDIT tier)
for n in C (depth-first, parents before children):
    stored[n.id] := Node {
        id:          n.id                                   // unchanged derived id
        name:        n.name,
        children:    the ids of n's children in C          // order of the generator output
        transform:   NodeTransform::Trs(tier0 transform of n)   // NOT the tier-2 transform; SYN generated nodes are TRS
        components:  tier0 components, with Provenance::Generated{key} replaced by
                     Provenance::Baked { key, source_hash }
        source_hash: BLAKE3 of the canonical encoding of the tier-0 node (geometry, transform, generator attributes)
    }
Asset::nodes := Asset::nodes ∪ stored                   // DATA validation of the asset must pass
EffectiveHash check (§2.3).
```

Tier-0 values are stored, not the overridden values. The overrides that anchor to the node stay overrides, and they apply to
the stored copy exactly as they applied to the generated node (precedence.md §4). This is why EffectiveHash is unchanged.

### 2.3 Exactness check

Before the command returns, the effective tree of the asset is recomputed with the new stored tree and compared to the
effective tree before the command. The comparison covers ids, geometry, transforms, generator attributes, surface maps and
frame deltas (model.md §9.1; provenance variants are excluded from the hash, because a bake changes them by design).
Mismatch: `err:bake.hash_mismatch`, state unchanged. INV-EDIT-009 states the invariant.

### 2.4 Consequences the author sees

- The baked subtree no longer changes when its generator instance changes parameters or seed. The command's preview lists
  this as `frozen_nodes`.
- Derived ids are unchanged, so every override that anchored to a baked node still applies, and no conflict opens.
- A generator change that would have removed a baked node does not remove it. The instance output no longer defines its existence.

## 3. `bake.instance` — materialize every generated node of one instance

### cmd:bake.instance — Materialize all generated nodes of an instance

- **Satisfies:** REQ-EDIT-019, REQ-EDIT-022
- **Gating:** REQ-EDIT-012, REQ-EDIT-019, REQ-EDIT-022, REQ-EDIT-023, REQ-EDIT-024, REQ-EDIT-025, REQ-EDIT-026
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, instance: Id<GeneratorInstance> }`.
- **Result:** `EditReceipt::Baked { baked_nodes, layers_removed: 0, detached: None }` (DEF-EDIT-R1-021; `baked_nodes` is the number of nodes stored over all affected assets).
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found` (the standard gates), `err:generator.instance_not_found` (SYN, `synthesis/commands.md`: the instance is not in the document), `err:bake.nothing_to_bake` (the instance produces no generated node that is not already stored), `err:bake.limit_exceeded` (`limit` = `nodes`), `err:bake.hash_mismatch`, `err:override.output_unavailable` (the output of the instance is not stored), `err:validate.id_exhausted` (§8).
- **Undo:** as `bake.node`.
- **Surfaces:** MCP `bake_instance`; CLI `eidovra bake instance`. UI: `ui:menu.generate.bake_instance`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ generator.instance_exists(State, Document, Instance)` | `err:generator.instance_not_found` | `AC-EDIT-019.4` |
| 5 | `bake.instance_nothing_to_bake(State, Document, Instance)` | `err:bake.nothing_to_bake` | `REQ-EDIT-019` |
| 6 | `bake.instance_closure_exceeds_nodes(State, Document, Instance)` | `err:bake.limit_exceeded` | `REQ-EDIT-023` |
| 7 | `bake.instance_output_missing(State, Document, Instance)` | `err:override.output_unavailable` | `AC-EDIT-023.4` |
| 8 | `bake.instance_exactness_fails(State, Document, Instance)` | `err:bake.hash_mismatch` | `AC-EDIT-019.1` |
| 9 | `alloc.exhausted(State, Replica, bake.instance_new_id_count(State, Document, Instance))` | `err:validate.id_exhausted` | `AC-EDIT-012.4` |
| 10 | `true` | `ok(bake.instance_state(State, Document, Instance, Replica), Baked(bake.instance_stored_count(State, Document, Instance), 0, None()), [])` | `REQ-EDIT-019`, `REQ-EDIT-022` |

Algorithm: `The set of nodes is every generated node of this instance in the document. Apply `bake.node`'s algorithm to the union of `closure(n)` for every generated node `n` of this instance, processed in asset key order and node key
order. Exactness is checked once for the whole command, over all affected assets.

## 4. `bake.layer` — flatten an override layer into authored data

### cmd:bake.layer — Apply a layer's geometry and transform entries to stored data and delete the layer

- **Satisfies:** REQ-EDIT-020, REQ-EDIT-022
- **Gating:** REQ-EDIT-012, REQ-EDIT-020, REQ-EDIT-022, REQ-EDIT-023, REQ-EDIT-024, REQ-EDIT-025, REQ-EDIT-026
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer> }`.
- **Result:** `EditReceipt::Baked { baked_nodes, layers_removed: 1, detached: None }`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found, err:document.not_open` (the standard gates), `err:override.layer_not_found`, `err:bake.layer_disabled` (the layer is disabled; ADR-0514 §2), `err:bake.open_conflicts` (a conflict of any kind other than `SurfaceStretched` exists for the layer; `count` is the number of such conflicts), `err:bake.unsupported_payload` (the layer has a Surface or Pixel entry, or a Transform entry whose anchor is `BoneLocal` or `World`; Geometry entries and Object-anchored Transform entries are supported; ADR-0515), `err:bake.shared_node` (another layer of the document, in any state, has a Geometry or Transform entry on a node that this layer's entries anchor to; ADR-0514 §3), `err:bake.nothing_to_bake` (the layer has no entries), `err:bake.hash_mismatch`, `err:bake.limit_exceeded`, `err:override.output_unavailable`, `err:validate.id_exhausted` (§8).
- **Undo:** restores the layer with its entries and the nodes as they were.
- **Surfaces:** MCP `bake_layer`; CLI `eidovra bake layer`. UI: `ui:control.document_hierarchy.bake_layer` (the "Bake override layer" context action of the layer row; panel-registry-edit-controls.md §1), enabled exactly when `qry:bake.plan` for `BakeRequest::Layer` has no refusal (§7): the layer is enabled, holds only Geometry entries and Transform entries anchored to `Object`, has no entry parked, no conflict other than `SurfaceStretched` and no shared node.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ override_layer.exists(State, Document, Layer)` | `err:override.layer_not_found` | `REQ-EDIT-020` |
| 6 | `layer.is_disabled(State, Document, Layer)` | `err:bake.layer_disabled` | `AC-EDIT-020.4` |
| 7 | `bake.layer_open_conflicts(State, Document, Layer) > 0` | `err:bake.open_conflicts` | `AC-EDIT-020.2` |
| 8 | `layer.has_unsupported_payload(State, Document, Layer)` | `err:bake.unsupported_payload` | `AC-EDIT-020.2` |
| 9 | `bake.layer_shares_node(State, Document, Layer)` | `err:bake.shared_node` | `AC-EDIT-020.3` |
| 10 | `layer.entry_count(State, Document, Layer) == 0` | `err:bake.nothing_to_bake` | `REQ-EDIT-020` |
| 11 | `bake.layer_closure_exceeds_nodes(State, Document, Layer)` | `err:bake.limit_exceeded` | `REQ-EDIT-023` |
| 12 | `bake.layer_output_missing(State, Document, Layer)` | `err:override.output_unavailable` | `AC-EDIT-023.4` |
| 13 | `bake.layer_exactness_fails(State, Document, Layer)` | `err:bake.hash_mismatch` | `AC-EDIT-020.1` |
| 14 | `alloc.exhausted(State, Replica, bake.layer_new_id_count(State, Document, Layer))` | `err:validate.id_exhausted` | `AC-EDIT-012.4` |
| 15 | `true` | `ok(bake.layer_state(State, Document, Layer, Replica), Baked(bake.layer_stored_count(State, Document, Layer), 1, None()), [])` | `REQ-EDIT-020`, `REQ-EDIT-022` |

Algorithm:
1. Preconditions above. All entries must be `Active` (an Active-only layer has no open conflicts other than a stretch, so this is implied).
2. Bake the closure of every anchor node of a Geometry or Object-anchored Transform entry (§2 applied per node; the set is the
   union). The stored nodes of the closure have tier-0 values.
3. Replay tier 2 geometry exactly as `precedence.md` §3.2 does, on the stored node values: for each Geometry entry in key
   order, apply the offset to the stored node's `Mesh3`, with the centre taken from the tier-0 mesh of the node (ADR-0510).
   Because the centres are taken from the tier-0 mesh, and every other Geometry entry that touches a baked node is refused
   by the shared-node rule, the replay performs the same operations in the same order as the effective composition. The
   stored values are then the effective values, bit for bit.
4. Replay tier 2 transform: for each Object-anchored Transform entry in key order, compose its delta into the stored node,
   `node.transform := Affine3(node.transform) ∘ Affine3::from_transform(D)` (precedence.md §3.2 step 3), and store the result
   as in §4.1. The shared-node rule gives the same argument as in step 3.
5. Delete the layer. The effective tree is unchanged.
6. Exactness check (§2.3) over the affected assets.

### 4.1 Transform storage (ADR-0515)

A baked node's transform is a `NodeTransform` (DATA). Let `M` be the composed `Affine3` of the node after step 4. The stored value
is `NodeTransform::Trs(t)` when `Affine3::from_transform(t) == M` bit for bit, where `t` is the result of GEO's exact decomposition
`Affine3::decompose_exact(&M)` (cross-area need GEO-2, REQ-GEO-007). `None` means only that GEO's procedure (the algorithm
under `type:Affine3`, bounded candidate search by rounding) found no `Transform` whose `from_transform` equals `M` bit for
bit; it does not prove that no such `Transform` exists. In that case the stored value is `NodeTransform::Affine(M)`, which
keeps the result exact. Both forms give the same `Affine3` and therefore the same `EffectiveHash` (§2.3).

Each Geometry entry is materialized as the stored mesh change it produces; the stored mesh therefore carries the offset, and the
entry has no separate existence afterwards. Undo restores the entry and the previous mesh. A `SurfaceStretched` conflict
of a baked entry is removed with the layer; it is informational, and the stored result is the effective result it
described. The rule that a bake never blocks on stretch is stated here and in model.md §7.1 (DEF-EDIT-R1-014).

## 5. `conflict.bake` — materialize one parked entry

Materialization of a parked entry needs an anchor node that exists in authored data. Only one kind qualifies:

| Kind | Payload | Behaviour |
|---|---|---|
| `SurfaceKindChanged` | Geometry | Allowed when the node still has a mesh and no other Geometry or Transform entry of any layer names the node. Otherwise `err:bake.shared_node`. |
| all others | any | `err:conflict.not_bakeable` (model.md §7.1). |

Algorithm (ADR-0514 §1):
1. Gates as in the table. Let `E` be the parked entry, `P := E.last_good` its payload.
2. Baseline `B := EffectiveHash` of `effective_asset_with_forced(input, [(layer, E.key)])` (precedence.md §3.1): the
   composition in which `E` is applied as if Active, in its key position. This is a pure computation; nothing is stored.
3. Store the closure of the node (§2, `bake.node` algorithm). This is exact by §2.3 and changes provenance only.
4. Replay the offset on the stored node exactly as `bake.layer` step 3 does, with `P` in place of an entry payload and
   the centre taken from the tier-0 mesh of the node (ADR-0510). Remove the entry and its conflict.
5. Check: `EffectiveHash` after the command equals `B`. Otherwise `err:bake.hash_mismatch` and nothing changes.

Why `B` is the baseline and not the hash before the command: before the command `E` is parked and its offset is absent, so
`EffectiveHash` before differs from the hash after by exactly the materialized offset. This is the only bake whose
`EffectiveHash` changes between before and after, and the change is the one the author approved when the entry was last
applied. Because the shared-node rule holds, the offset is the only tier-2 operation on the node, so the forced composition
and the stored result are the same operations on the same tier-0 mesh.

Reason for the restriction: a parked entry whose anchor is gone has no authored target. Materializing it would require inventing
one, which is a second representation of the edit. Such entries are kept (`Keep`) or removed (`Discard`).

## 6. `bake.raster_detach` — destructive raster editing of one binding frame

### cmd:bake.raster_detach — Copy the composed pixels of a binding frame into a plain raster layer and detach the frame

- **Satisfies:** REQ-EDIT-021, REQ-EDIT-022, REQ-EDIT-026
- **Gating:** REQ-EDIT-012, REQ-EDIT-021, REQ-EDIT-022, REQ-EDIT-023, REQ-EDIT-024, REQ-EDIT-025, REQ-EDIT-026
- **Effects:** none
- **Limits:** limit.detach_pixels_max
- **Payload:** `{ project: Id<Project>, document: Id<Document>, binding: Id<RenderBinding>, frame: Id<Frame>, confirm_lose: u32 }`.
- **Result:** `EditReceipt::Baked { baked_nodes: 0, layers_removed: 0, detached: Some(DetachedFrame { layer, cel }) }`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found, err:document.not_open` (the standard gates; overrides-commands.md preamble), `err:override.target_not_found` (the binding is absent), `err:override.frame_out_of_range`, `err:destructive.confirm_mismatch` (`expected`, `actual`: `confirm_lose` differs from the dry-run count), `err:bake.parked_entries` (a Pixel entry of the frame is Parked), `err:bake.hash_mismatch` (the composed pixels differ from the render request result, §6.2), `err:bake.limit_exceeded` (`limit` = `view_pixels`: the view exceeds `limit.detach_pixels_max`, see §6.3), `err:override.output_unavailable` (the render needs a generator output that is not stored), and the codes returned unchanged by the two ASE functions of §6.2, which are every code of `editor/pixel-editor/structure/pure-functions.md` §3 and §4 (`AseError`, ASE `structure/pure-functions.md` §2): `err:sprite.not_found`, `err:layer.not_found`, `err:frame.not_found`, `err:layer.invalid_name`, `err:layer.limit_exceeded`, `err:layer.locked`, `err:cel.exists`, `err:cel.wrong_layer_kind`, `err:cel.invalid_size`, `err:cel.invalid_position`, `err:cel.limit_exceeded`, `err:sprite.pixel_budget_exceeded`, `err:raster.mode_mismatch`, and `err:validate.id_exhausted` (DATA, from `alloc_authored`, §8). This is the complete set of the command's own codes. §6.2 states, for the codes that the gates and the preceding step make impossible, why they cannot occur; the handler still passes any of them through unchanged.
- **Undo:** restores the binding frame, the pixel entries of the frame and the sprite's layer stack, in one step.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies when always (every run); removes the binding frame's pixel entries and layer stack; the dry run reports the counts by kind and the ids in ascending order.
- **Surfaces:** MCP `bake_raster_detach`; CLI `eidovra bake raster-detach --confirm-lose <count>`.

`confirm_lose` is the dry run's count of the Pixel entries of the frame plus the layers of the stack that the detach replaces. UI: `ui:control.render_bindings.detach_raster` (the "Detach to raster" button of the focused binding frame in `ui:panel.render_bindings`, with the confirmation dialog that states the consequence).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `ConfirmLose \== destructive.dry_run_count(State, Document, Binding, Frame)` | `err:destructive.confirm_mismatch` | `AC-EDIT-021.1` |
| 6 | `bake.parked_pixel_count(State, Document, Binding, Frame) > 0` | `err:bake.parked_entries` | `AC-EDIT-021.4` |
| 7 | `\+ render_binding.exists(State, Document, Binding)` | `err:override.target_not_found` | `REQ-EDIT-021` |
| 8 | `\+ frame.in_range(State, Document, Binding, Frame)` | `err:override.frame_out_of_range` | `AC-EDIT-009.6` |
| 9 | `bake.view_pixels(State, Binding) > limit.detach_pixels_max` | `err:bake.limit_exceeded` | `REQ-EDIT-021`, `REQ-EDIT-023` |
| 10 | `bake.render_output_missing(State, Document, Binding, Frame)` | `err:override.output_unavailable` | `AC-EDIT-023.4` |
| 11 | `bake.check_a_fails(State, Document, Binding, Frame) or bake.check_b_fails(State, Document, Binding, Frame)` | `err:bake.hash_mismatch` | `AC-EDIT-021.2` |
| 12 | `ase.raster_detach_error(State, Project, Replica, Document, Binding, Frame) == sprite.not_found` | `err:sprite.not_found` | `AC-EDIT-021.5` |
| 13 | `ase.raster_detach_error(State, Project, Replica, Document, Binding, Frame) == layer.invalid_name` | `err:layer.invalid_name` | `AC-EDIT-021.5` |
| 14 | `ase.raster_detach_error(State, Project, Replica, Document, Binding, Frame) == layer.limit_exceeded` | `err:layer.limit_exceeded` | `AC-EDIT-021.5` |
| 15 | `ase.raster_detach_error(State, Project, Replica, Document, Binding, Frame) == layer.not_found` | `err:layer.not_found` | `AC-EDIT-021.5` |
| 16 | `ase.raster_detach_error(State, Project, Replica, Document, Binding, Frame) == frame.not_found` | `err:frame.not_found` | `AC-EDIT-021.5` |
| 17 | `ase.raster_detach_error(State, Project, Replica, Document, Binding, Frame) == layer.locked` | `err:layer.locked` | `AC-EDIT-021.5` |
| 18 | `ase.raster_detach_error(State, Project, Replica, Document, Binding, Frame) == cel.exists` | `err:cel.exists` | `AC-EDIT-021.5` |
| 19 | `ase.raster_detach_error(State, Project, Replica, Document, Binding, Frame) == cel.wrong_layer_kind` | `err:cel.wrong_layer_kind` | `AC-EDIT-021.5` |
| 20 | `ase.raster_detach_error(State, Project, Replica, Document, Binding, Frame) == cel.invalid_position` | `err:cel.invalid_position` | `AC-EDIT-021.5` |
| 21 | `ase.raster_detach_error(State, Project, Replica, Document, Binding, Frame) == cel.invalid_size` | `err:cel.invalid_size` | `AC-EDIT-021.5` |
| 22 | `ase.raster_detach_error(State, Project, Replica, Document, Binding, Frame) == cel.limit_exceeded` | `err:cel.limit_exceeded` | `AC-EDIT-021.5` |
| 23 | `ase.raster_detach_error(State, Project, Replica, Document, Binding, Frame) == sprite.pixel_budget_exceeded` | `err:sprite.pixel_budget_exceeded` | `AC-EDIT-021.5` |
| 24 | `ase.raster_detach_error(State, Project, Replica, Document, Binding, Frame) == raster.mode_mismatch` | `err:raster.mode_mismatch` | `AC-EDIT-021.5` |
| 25 | `ase.raster_detach_error(State, Project, Replica, Document, Binding, Frame) == validate.id_exhausted` | `err:validate.id_exhausted` | `AC-EDIT-021.5` |
| 26 | `true` | `ok(bake.raster_detach_state(State, Document, Binding, Frame, Replica), Baked(0, 0, Some(DetachedFrame(bake.detached_layer(State, Replica), bake.detached_cel(State, Replica)))), [])` | `REQ-EDIT-021`, `REQ-EDIT-022` |

### 6.1 Meaning

Once detached, the frame is no longer produced by the procedural render. It is a plain raster cel of the sprite that can be
edited with the pixel editor tools (ASE) without any override layer. This is the only destructive raster path. Non-destructive pixel
edits stay overrides (`override.pixel_paint`).

### 6.2 Algorithm

```text
Gates. destructive must be true. No Pixel entry of (binding, frame) may be Parked (`err:bake.parked_entries`, §8):
       a parked edit is not in the composition, so it would be deleted by step 4 without being shown.
V := view of the binding (REN ViewSpec); P := composed pixels of (binding, frame):
     P := the fresh canonical render of the request (binding, frame) with tiers 0 to 4 applied (REN). The Active Pixel
     entries are part of that render: REN applies the tier 4 overlay once, after shading (rendering/composition.md
     section 2.4, precedence.md §5), and its request carries `overrides = override_hash(binding)`. This command applies no
     overlay of its own to P, so no frame is overlaid twice. A render stored in the derived store under the same request
     hash holds the same scope, tiers 0 to 4.
Check A (when the derived store holds a render result for that request hash): hash(P) == hash(stored result). The stored
       render is a cache; the check guards against a stale or damaged cache entry. Mismatch: `err:bake.hash_mismatch`
       with `before` = hash(stored result) and `after` = hash(P).
Check B (always, so the check is never skipped and does not depend on the cache; DEF-EDIT-R1-011): let P' be P with the
       overlay loop of precedence.md §5 applied again from the Active Pixel entries of (binding, frame), in key order.
       hash(P') == hash(P) is required: every covered pixel of P already holds the value of the last Active entry that
       covers it, and every uncovered pixel is unchanged. Mismatch: `err:bake.hash_mismatch` with `before` = hash(P) and
       `after` = hash(P'). With no Active Pixel entry on the frame, P' = P and check B holds trivially.
       The receipt carries no skip flag.
One command, one handler, one undo step (ADR-0520). It is not a transaction and calls no other handler (ARCH transition.md §2.2,
ADR-0101). It calls two pure state functions of ASE (cross-area need ASE-3, signatures of ASE `structure/pure-functions.md` §3 and §4,
ADR-0521) and threads the `ProjectState` they return. `replica` is the `ReplicaId` of the command envelope; `sprite` is the sprite
bound by `binding`; `frame_id` is the `Id<Frame>` at index `frame` of `sprite.frame_order` (ASE `frames.md`); `origin` is the
`Position` of the view origin `ViewSpec.origin` (pipeline.md §2 `RasterPos`, converted field by field):
   1. `sprite_add_raster_layer(project, replica, sprite, name)` with `name` = "<binding name> f<frame>": a new plain raster layer placed above the sprite's stack. It returns the layer id.
   2. `sprite_write_cel(project, replica, sprite, layer, frame_id, origin, P)`: the cel that writes P into that layer at frame `frame_id`, at `origin`. P is a `PixelBuffer` of size `ViewSpec.width` by `ViewSpec.height`. It returns the cel id.
   An error of either function is the error of the command, unchanged, and the input state is returned as it was (§6 Errors). The two ids are the fields of `DetachedFrame`.
   3. Set RenderBinding::detached_frames to include `frame` (REN, cross-area need REN-1).
   4. Remove every Pixel entry of (binding, frame) from every layer of the document (they are now part of P).
   5. Run reconciliation: the frame no longer has pixel entries; no conflicts result.
Result: the new layer id, the cel id and the detached frame.
```

The composed pixels P are written exactly, so the detached cel is what the author saw. The composition is integer work (precedence.md §5),
so the check holds on every platform (contracts §10 rule 6).

Mechanism, rules and error set (DEF-EDIT-R7-309; ADR-0520, with the signatures and error set fixed by ADR-0521):
- **Rule that applies.** The handler is in `eidovra-edit`, which may depend on `eidovra-pixel-editor` (architecture/crate-graph.md §3,
  edge row of `eidovra-edit`). The two functions are ordinary pure calls made inside this command's transition. They are not
  commands, return no `Effect`, run no handler (transition.md §2.2) and open no transaction (ADR-0101). The command is therefore one
  atomic transition with one undo entry. Effects are not reordered by this (ADR-0106 concerns effect order only).
- **Validations applied inside `sprite_add_raster_layer`** (the checks of `cmd:layer.create` for a plain image layer placed above the
  stack): sprite exists (`err:sprite.not_found`); the name "<binding name> f<frame>" passes the layer-name grammar
  (`err:layer.invalid_name`); the layer count is below its limit (`err:layer.limit_exceeded`).
- **Validations applied inside `sprite_write_cel`** (the checks of `cmd:cel.create`): sprite exists (`err:sprite.not_found`); the
  origin components lie in `-65536..=65536` (`err:cel.invalid_position`); the size of P is valid (`err:cel.invalid_size`); the cel
  count is below its limit (`err:cel.limit_exceeded`); the authored pixel total stays within budget
  (`err:sprite.pixel_budget_exceeded`). The colour-mode check passes by construction: P holds values of the sprite's colour mode
  (precedence.md §5).
- **Codes that the bake's own steps make impossible.** The handler passes every code of the Errors line through unchanged, but
  these cannot be returned for the inputs the handler builds:
  - `err:layer.not_found` and `err:cel.wrong_layer_kind`: the layer that `sprite_write_cel` receives is the layer that
    `sprite_add_raster_layer` returned earlier in the same transition. It exists, it is an image layer and it is not the background
    layer (ASE `pure-functions.md` §3 creates an image layer with `background_colour` `None`).
  - `err:layer.locked`: that new layer is created with `locked` false (ASE `pure-functions.md` §3).
  - `err:cel.exists`: that new layer has no cels before the write, so no cel occupies (layer, frame_id).
  - `err:frame.not_found`: `frame_id` is taken from `sprite.frame_order` at the index that the gate (`frame` inside the
    `RenderBinding::frame_range`, `err:override.frame_out_of_range`) has checked; the range lies below the sprite's frame count by REN validation, so the frame exists.
  - `err:raster.mode_mismatch`: P is composed in the colour mode of the sprite (precedence.md §5).
  - The remaining codes depend on the data of the call (the name, the view size and origin, the counters and the pixel budget) and
    can occur.
- **Id allocation.** Each function allocates its id with `alloc_authored` (DATA identity.md §4.1) using `replica`. An exhausted
  counter gives `err:validate.id_exhausted`, which the function returns unchanged as the DATA code. ASE defines no code of its own
  for it.
- **Undo.** The undo entry of the command holds the `ProjectState` before the command, so one undo restores the sprite's layer
  stack and cels, `RenderBinding::detached_frames` and the pixel entries of the frame.

### 6.3 Limits

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.detach_pixels_max` | `4194304` | pixels | `REQ-EDIT-021` |

The limit is the view pixels (`view_width * view_height`) per detach, equal to 2048 x 2048. Detached frames per binding are bounded by the length of `frame_range`, enforced by REN (`detached_frames` is a set).

A view above `limit.detach_pixels_max` is refused with `err:bake.limit_exceeded`. The limit bounds the work of one command; the time
budget for raster copies is owned by PERF.

## 6a. `bake.rebake` — re-bake a stamped cel without losing manual pixels

### cmd:bake.rebake — Re-bake the cels of a layer from their source product

- **Satisfies:** REQ-ARCH-207
- **Gating:** REQ-ARCH-207, REQ-EDIT-012, REQ-EDIT-022
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, sprite: Id<Sprite>, target: RebakeTarget, policy: RebakePolicy, confirm_lose_manual: Option<u32>, dry_run: bool }` with `RebakeTarget` one of `Cels(Vec<Id<Cel>>)`, `Layer(Id<Layer>)`; `RebakePolicy` one of `PreserveCorrections` (default), `KeepCel`, `Replace`.
- **Result:** (the new product arrives as the job result of the source's owner: `GeneratorEval`, `CanonicalRender`, `AnimBake` or `LightBake`, and this command commits it) `RebakeReport { regenerated: u64, kept: u64, converged: u64, contested: u64, parked_corrections: u32, impact: ImpactReport }`. A dry run changes nothing and returns the same report.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found`, `err:document.not_open` (the standard gates), `err:bake.no_stamp`, `err:bake.confirmation_required`, `err:override.output_unavailable`.
- **Undo:** one step restores the cels and the previous bases (derived-content.md §6.5: the old cel and base stay in history).
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies when policy is `Replace` (case 4, `confirm_lose_manual`); removes the manual pixels of the stamped cels that differ from their base; the dry run reports the counts by kind and the ids in ascending order.
- **Surfaces:** MCP `bake_rebake`; CLI `eidovra bake rebake`; UI: `ui:panel.gen_bake` (Rebake), `ui:panel.anim_bake` and the re-bake dialogs of the other bakes.

The five cases are those of `architecture/derived-content.md` §6.5 and are not restated. `confirm_lose_manual` must equal the contested pixel count of the dry run under `Replace` (case 4). The per-owner entry commands (`cmd:generator.rebake`, `cmd:anim.rebake`, `cmd:render.canonical` for a stamped render bake, `cmd:lighting.bake`) evaluate the product and then apply this command to each linked cel. The stamp (`BakeStamp`, derived-content.md §6.5) is written by every bake and read here.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059` |
| 5 | `bake.unstamped_target(State, Document, Target)` | `err:bake.no_stamp` | `REQ-ARCH-207` |
| 6 | `\+ bake.product_available(State, Document, Target)` | `err:override.output_unavailable` | `REQ-ARCH-207` |
| 7 | `Policy == Replace() and \+ DryRun and bake.confirmation(ConfirmLoseManual) \== bake.contested_count(State, Document, Target)` | `err:bake.confirmation_required` | `REQ-ARCH-207` |
| 8 | `true` | `ok(bake.rebaked_state(State, Document, Target, Policy), bake.rebake_report(State, Document, Target, Policy), [])` | `REQ-ARCH-207` |

## 7. Plans and dry runs

### type:BakeQuery — Payload enum of the `bake` namespace

- **Owner:** EDIT

One variant per `qry:bake.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum BakeQuery {
    Plan { project: Id<Project>, document: Id<Document>, request: BakeRequest },
}
```

### qry:bake.plan — Describe a bake without running it

- **Satisfies:** REQ-EDIT-019, REQ-EDIT-020, REQ-EDIT-021
- **Gating:** REQ-EDIT-019, REQ-EDIT-020, REQ-EDIT-021, REQ-EDIT-024, REQ-EDIT-025
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, request: BakeRequest }` (model.md §8).
- **Result:** `BakePlan` (below), which lists every reason the command would be refused, in key order.
- **Errors:** `err:project.not_found`, `err:document.not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 3 | `true` | `ok(bake.plan_of(State, Document, Request))` | `REQ-EDIT-019`, `REQ-EDIT-020`, `REQ-EDIT-021` |

### type:BakePlan — Dry-run description of a bake

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct BakePlan {
    pub nodes_to_store: Vec<Id<Node>>,
    /// Stored nodes that will shadow generator output after the bake (precedence.md §4).
    pub frozen_nodes: Vec<Id<Node>>,
    pub layers_removed: Vec<Id<OverrideLayer>>,
    pub entries_removed: u32,
    pub raster_layers: u32,
    pub expected_effective_hash: ContentHash,
    pub refusals: Vec<BakeRefusal>,
}
```

### type:BakeRefusal — One reason a bake would be refused

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct BakeRefusal {
    pub code: ErrorCode,                 // the `err:` code the command would return
    pub entry: Option<OverrideEntryKey>,
}
```

### type:DetachedFrame — Receipt part of a raster detach

- **Owner:** EDIT

```rust
/// Receipt part of `EditReceipt::Baked` (overrides-commands.md §1) for a raster detach.
#[derive(Clone, Debug, PartialEq)]
pub struct DetachedFrame {
    pub layer: Id<Layer>,                // ASE layer of the detached raster (ASE-3)
    pub cel: Id<Cel>,                    // ASE cel of the detached frame (ASE-3)
}
```
`expected_effective_hash` equals the `EffectiveHash` after the bake, computed without changing state. For every bake except
`conflict.bake` it equals the baseline of §1 rule 1 (the hash before the bake); for `conflict.bake` it equals the forced
baseline of §5, and the plan states which baseline applies. The plan shows both values so the author can see that nothing
visible changes.

## 8. Errors

Every bake runs the post-transition step `edit.reconcile` (reconciliation.md §1), and the gates of overrides-commands.md apply to
every bake. So every bake command, and `conflict.bake`, may return `err:validate.project_not_open`, `err:project.not_found`,
`err:document.not_found` and `err:validate.id_exhausted`. The table lists the codes specific to the bake commands.

| Code | Raised by | Condition |
|---|---|---|
| see `err:validate.id_exhausted` | all bakes, `conflict.bake` | an id cannot be allocated (DATA `alloc_authored`) by the bake or by the reconciliation after it; for `bake.raster_detach` the ASE functions return it unchanged (§6.2) |
| see `err:bake.not_generated` | `bake.node` | node is stored, already `Baked`, or not in the effective tree |
| see `err:bake.nothing_to_bake` | `bake.instance`, `bake.layer` | nothing to materialize |
| see `err:bake.open_conflicts` | `bake.layer` | the layer has at least one conflict other than `SurfaceStretched` |
| see `err:bake.unsupported_payload` | `bake.layer` | the layer has a Surface or Pixel entry, or a Transform entry anchored to `BoneLocal` or `World` |
| see `err:bake.layer_disabled` | `bake.layer` | the layer is disabled (its effect is not in the tree, so the exactness check cannot be made) |
| see `err:bake.shared_node` | `bake.layer`, `conflict.bake` | another layer has a Geometry or Transform entry on a node that the bake touches (ADR-0514 §3) |
| see `err:bake.parked_entries` | `bake.raster_detach` | a Pixel entry of the frame is Parked; `count` is the number of such entries |
| see `err:destructive.confirm_mismatch` | `bake.raster_detach` | `confirm_lose` differs from the dry-run count |
| see `err:override.output_unavailable` | all bakes, `conflict.bake` | the generator output the composition needs is not stored |
| see `err:bake.hash_mismatch` | all bakes | the EffectiveHash or composed pixels differ from the baseline of §1 rule 1 |
| see `err:bake.limit_exceeded` | all bakes | `limit` in details: `nodes`, `view_pixels` |
| see `err:bake.no_stamp` | `bake.rebake` | the cel has no `BakeStamp` |
| see `err:bake.confirmation_required` | `bake.rebake` | `Replace` without the confirmed contested pixel count |

## 9. Edge cases

| Case | Behaviour |
|---|---|
| Bake a node, then delete its instance's generator | The baked node remains; it is stored. Its overrides remain. |
| Bake a node, then regenerate with a different number of siblings | Baked siblings keep their ids; new generated siblings with new ids appear. The baked node shadows only its own id. |
| Bake, then undo, then regenerate | Undo restores the generated state; the regeneration is then ordinary. |
| `bake.layer` on a layer with a BoneLocal or World Transform entry | Refused with `err:bake.unsupported_payload` before any closure is stored (ADR-0515). Nothing changes. |
| `bake.layer` with an Object Transform entry on a generated node whose ancestors are not baked | The closure of the node is stored first (§2.1), then the delta is replayed (step 4). The whole bake is one command. |
| `bake.raster_detach` on a frame with a Parked Pixel entry (`ViewChanged`, or any other kind) | Refused with `err:bake.parked_entries`. The author resolves the entry first with `conflict.keep` (which re-baselines a `ViewChanged` view) or `conflict.discard`. |
| Detach a frame of a binding whose sprite has a layer on top | The detached layer is placed above the stack, so it shows above the layers that were above the procedural render; the stacking is stated in the preview. |
