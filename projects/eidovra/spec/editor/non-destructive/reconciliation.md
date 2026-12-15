# EDIT reconciliation: surviving regeneration, geometry and view changes

Owner: EDIT. Basis: `model.md` (entries, anchors, conflicts), `precedence.md` (base tree and effective tree), contracts §3 (manual
modifications may enter conflict state and are never silently discarded), §6.3 (derived ids), §10 (determinism), §14
(jobs). Requirements REQ-EDIT-011 to REQ-EDIT-013 are defined in `requirements-behaviour.md`. Decisions: ADR-0502, ADR-0503,
ADR-0508, ADR-0509 to ADR-0512 (entry identity, stretch baseline, pixel identity and palette remap) and ADR-0516
(the caller of the remap).

## 1. When reconciliation runs

Reconciliation is a **pure post-transition step**. It is part of the same transaction as the command that caused it.

1. The step `edit.reconcile` (`edit_reconcile`, below; ARCH transition.md §2.5) runs after every successful top-level command, in
   `Execute` and `DryRun`, for each document that holds an override layer or a conflict. It builds the `ReconcileInput` of the
   document from the state alone and calls `reconcile_document`. The outcome is a function of that input, so the step needs no
   record of what the command changed. The derived store caches the outcome under `reconcile_key(input)` (model.md §9.1), which is
   built from `BaseHash` (model.md §9.1; defined when entries are unresolved), the binding, skeleton, scene-object and art inputs,
   and the document's layers and conflicts; a hit returns the stored outcome (ADR-0503, ADR-0518). A palette reorder reaches the
   step as changed layers: its pixel remap is a stored change made by `remap_pixel_payloads` in the same transaction, before
   reconciliation (ADR-0512 §4).
2. **Regeneration.** The output of a `GeneratorEval` job is stored by `cmd:effect.result` (ARCH effects-jobs.md). Reconciliation of
   a regenerated instance therefore runs in that transition, the first state that holds the output, and not in
   `cmd:generator.instance_set_params` or `instance_set_seed`, whose transition only requests the job (ADR-0518). While the output
   of an asset's current run key is absent, the asset is listed in `ReconcileInput::unavailable` and the layers it hosts are left as
   they are, neither resolved nor parked. `cmd:conflict.reconcile` reconciles on demand (AC-EDIT-023.4).
3. `cmd:conflict.reconcile` runs the same function explicitly for one document. It is idempotent (§9).
4. `DryRun` runs the step and returns its `ReconcileOutcome` as the preview of the command (contracts §4). For a command whose
   inputs are all in state this equals the outcome of `Execute` (AC-EDIT-012.2). A `DryRun` of a SYN generator command returns the
   job request effect and no EDIT preview, because the output that would be reconciled does not exist before the job completes
   (AC-EDIT-012.3).
5. Scope (DEF-EDIT-R1-026): when the only difference from the cached input is the pixel entries of one binding
   (`override.pixel_paint`), the step re-resolves only the entries of that binding and recomputes no `BaseTree`, because tier 4 is
   not part of the tree (precedence.md §5). Otherwise it rebuilds the `BaseTree` of the assets whose `BaseHash` key changed;
   unchanged assets are read from the derived store, keyed by their input hash (ADR-0503).

```rust
/// Fails only when a conflict id cannot be allocated (DEF-EDIT-R7-304). Conflict ids come from DATA's `alloc_authored`,
/// threaded through a copy of `project`, so `ReconcileOutcome::counters` is the `id_counters` of the final copy.
/// `ModelError::IdExhausted` is returned when the counter of `replica` is `u64::MAX`.
pub fn reconcile_document(
    input: &ReconcileInput,
    replica: ReplicaId,                  // from the envelope; used only to allocate conflict ids
    project: &ProjectState,              // DATA; read only through `alloc_authored`
) -> Result<ReconcileOutcome, ModelError>;

/// Palette reorder remap (ADR-0512 §4, ADR-0516). Called by every RAS `cmd:palette.*` command that returns a
/// `PaletteIndexMap`, inside its transaction and before reconciliation. `sprite` is the sprite whose palette `map`
/// belongs to (the target of the palette command). Rewrites `pixels` of the Pixel payloads, parked ones included, of the
/// entries whose render binding (`RenderBinding::sprite`) is `sprite`, when that sprite is Indexed. Every other payload is
/// returned unchanged: payloads bound to another sprite of the document, and RGBA and Grayscale payloads. Fails only when
/// `map` is not total over the palette size of `sprite`.
pub fn remap_pixel_payloads(document: &Document, sprite: Id<Sprite>, map: &PaletteIndexMap) -> Result<Document, EditError>;

/// The post-transition step registered as `edit.reconcile` (ARCH transition.md §2.5; DEF-ARCH-R2-109). It builds the
/// `ReconcileInput` of each document from the state alone: `base_tree` of each asset of the document whose output is in the
/// derived store (keyed by instance output hash), the assets whose output is absent, `view_hash`, frame range and view size
/// of each binding (REN, model.md §9.1), bones and scene objects of the project, and the art direction view. It calls
/// `reconcile_document` with `ctx.replica` and `state.project`, and returns the state with the outcome applied, in the same
/// revision. A `ModelError::IdExhausted` refuses the transition with `err:validate.id_exhausted`, and the input state is returned
/// unchanged. There is no other refusal: conflicts are keyed by entry (INV-EDIT-006), so their number never exceeds the entry
/// count, which `MAX_ENTRIES_PER_DOCUMENT` bounds (ADR-0518). Pure; reads no clock and no state outside its arguments.
pub fn edit_reconcile(state: AppState, ctx: &CommandContext) -> Result<(AppState, Vec<Effect>), CommandError>;
```

### type:ReconcileInput — Inputs of one reconciliation

- **Owner:** EDIT

```rust
pub struct ReconcileInput<'a> {
    pub document: &'a Document,                               // layers and conflicts before reconciliation
    pub base: &'a OrdMap<Id<Asset>, BaseTree>,                // precedence.md §3.1: tier-0 tree of each asset of the document whose output is available
    pub unavailable: &'a OrdSet<Id<Asset>>,                   // assets of the document whose generator output is absent from the derived store
    pub views: &'a OrdMap<Id<RenderBinding>, ViewState>,      // view identity, frame range and size per binding (REN)
    pub skeletons: &'a OrdMap<Id<Asset>, OrdSet<BoneId>>,      // bones per asset (RIG)
    pub scene_objects: &'a OrdSet<Id<SceneObject>>,           // ENV placements of the project
    pub scene_object_asset: &'a OrdMap<Id<SceneObject>, Id<Asset>>, // ENV-2: `ObjectContent::Asset { asset: AssetRef { asset, .. }, .. }` of each placement; absent for `Generated` content and lights
    pub art: &'a ArtDirectionView,                            // ramp steps, material ids (ART)
}
```

### type:ViewState — Frame range and view identity of one binding

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct ViewState {
    pub view_hash: ContentHash,      // model.md §9.1 (view identity; excludes the frame range)
    pub frame_range: FrameRange,     // REN `RenderBinding::frame_range`, inclusive `[first, last]`: the frames the render produces. The one definition of pixel frame validity (model.md §6.2)
    pub view_width: u32,             // view raster size in pixels (REN ViewSpec)
    pub view_height: u32,
}
```

### type:ReconcileOutcome — Result of one reconciliation

- **Owner:** EDIT

```rust
pub struct ReconcileOutcome {
    pub layers: OrdMap<Id<OverrideLayer>, OverrideLayer>,    // entries with updated state (records only via acceptance)
    pub conflicts: OrdMap<Id<Conflict>, Conflict>,           // full replacement of the document's conflicts
    pub counters: OrdMap<ReplicaId, u64>,                    // `ProjectState::id_counters` after the allocations; advanced only by new conflict ids
    pub changed: bool,                                       // false when the outcome equals the input (idempotence)
}
```

`ReconcileOutcome::conflicts` is a complete replacement. A conflict whose entry was removed is absent from the new map.

## 2. Anchor resolution

For each entry `e` of each layer `l` (key order), the resolution is one of:

### type:Resolution — Anchor resolution result

- **Owner:** EDIT

```rust
pub enum Resolution {
    /// `part` is `Some` for a Surface anchor: the `PartId` that evaluation uses. It equals `anchor.part`, except for a
    /// generated node with a `Mesh` body, where it is read from the `qry:generator.parts` row of equal `raw` (section 2.2).
    Resolved { stretched: bool, part: Option<PartId> },
    Unresolved { kind: ConflictKind, candidates: Vec<EditAnchor> },
}
```

| Anchor | Resolved when | Unresolved kind |
|---|---|---|
| `Object { node }` | `node` is a key of `base[asset(l)].nodes` | `AnchorRemoved` or `AnchorMoved` (§3) |
| `Surface { node, part, u, v }` | the node resolves (as Object), its geometry or surface map contains the effective part (`part`, or the part found by `record.raw` under §2.2), and the part's `SurfaceKind` equals `record.surface.kind` | node not found: the Object rule; part absent: `PartRemoved`; kind differs: `SurfaceKindChanged` |
| `Bone { asset, bone }` | `bone` is in `skeletons[asset]` | `BoneRemoved` |
| `World { scene_object }` | `scene_object` is in `scene_objects` | `SceneObjectRemoved` |
| `Pixel { binding, frame }` | the binding is in `views`, `frame_range.first <= frame <= frame_range.last`, and `view_hash` equals the entry's `payload.view_hash` | binding absent: `BindingRemoved`; frame outside `frame_range`: `FrameRemoved`; hash differs: `ViewChanged` |

**Resolution tree and hosts (DEF-EDIT-R7-300, ADR-0518, ADR-0519).** Every rule of this section reads the `BaseTree` of the host asset
`asset(l)` of the layer (for a Bone anchor, `base[anchor.asset]`) and never calls `effective_asset`, so it is defined whatever the
entries hold, including Active entries that no longer resolve. A layer whose host asset is in `unavailable` is skipped. An asset that
is in neither `base` nor `unavailable` is absent from the document, and its tree is empty: its Object and Surface entries are
`AnchorRemoved` (no candidates, §3) and its Bone entries `BoneRemoved`. A `Binding` host absent from `views` gives `BindingRemoved`
and a `SceneObject` host absent from `scene_objects` gives `SceneObjectRemoved`, by the table below. Reconciliation never removes the
layer (an orphan layer is valid, INV-EDIT-001).

Additional rules for payloads, applied after the anchor rule and producing the same unresolved outcomes:

- `Geometry` payload: the node must have `Geometry::Mesh` (GEO). Otherwise `NoGeometry`. Its centre `mesh_surface_point`
  must succeed; failure is `PartRemoved` when the part is absent, otherwise `NoGeometry`.
- `Surface` payload with `SurfaceAttr::Ramp { ramp, step }`: if the ramp is absent or `step >= ramp.steps.len()`, `RampMissing`.
- `Surface` payload with `SurfaceAttr::Material(m)`: if `m` is absent from the library, `MaterialMissing`.
- `Pixel` payload: no palette rule applies here. A pixel payload is an index (Indexed sprite) or an encoded value
  (RGBA, Grayscale) of the sprite's own colour mode (ADR-0512 §1); a colour-mode change is a view change (§5), so it
  parks the entry as `ViewChanged` through the view rule above. A change of the bound sprite id or of the render source
  identity changes `view_hash` too, so it reuses `ViewChanged` and needs no further kind: for an Asset source, a change of
  asset, pose or clip id; for a Scene source, a change of scene id or band selection (model.md §9.1; ADR-0512 §2;
  AC-EDIT-018.5 and AC-EDIT-018.7). A change of clip time, scene time, frame range or the sprite's frame count does not change `view_hash`; a frame range change is a `FrameRemoved` outcome (model.md §9.1).

`Resolved { stretched: true }` is set for a Surface anchor when `extent_new / extent_baseline` is outside
`[REPROJECT_STRETCH_MIN, REPROJECT_STRETCH_MAX]` on either axis, where `extent_baseline` is the extent in `record.surface`
(ADR-0511). The baseline is the extent at the last acceptance of the entry (§2.1); it is not the extent of the previous
reconciliation, so a sequence of small steps cannot drift past the bound unnoticed (AC-EDIT-013.4).

### 2.1 Recorded anchor state

Every entry carries an `AnchorRecord` (model.md §3). It is the only place where EDIT keeps a copy of another owner's
data, and it exists so that reconciliation can compare old and new state without a second history:

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct AnchorRecord {
    /// Set when the anchor node is generated: its DerivationKey at the last acceptance.
    pub derivation: Option<DerivationKey>,
    /// Set for Surface anchors: the part's SurfaceKind and the extent baseline at the last acceptance.
    pub surface: Option<(SurfaceKind, Vec2)>,
    /// Set for Surface anchors on a generated node with a `Mesh` body: the `raw` value of the surface at the last acceptance.
    pub raw: Option<u32>,
}
```

`raw` is read from `surfaces[k].raw` of the `qry:generator.parts` row of the anchor's node whose `part` equals the anchor's `part`, and is
written together with `surface` by the same commands. The record is written only by the acceptance commands: `cmd:override.entry_add` (the record is the anchor's current state),
`cmd:override.entry_set` (when the anchor is Active and its payload is Surface or Geometry, the record is refreshed), `cmd:conflict.reanchor`
(the record of the candidate's current state), and `cmd:conflict.keep` on `SurfaceStretched` (the extent is re-baselined to
the current extent). Reconciliation never writes `record`. An unresolved or stretched entry keeps its old record, which is
the baseline for the next comparison (ADR-0511).

### 2.2 Part lineage across regeneration

A Surface anchor names the `PartId` (GEO) of a part of a generated node. A `PartId` follows its part key only as far as SYN
guarantees (`synthesis/generated-parts.md` section 1.5): for a `Shape` body the part keeps its position, and for a `Mesh` body
`PartId(k)` is a rank among the distinct raw `Mesh3::parts` values, stable only while the raw values at positions 0 to k are
unchanged. SYN's identity invariance (AC-SYN-017.1) concerns part keys and derived node ids, not that rank. The §2 table decides
every outcome, with these two causes of `PartRemoved`:

- **The part is gone from a node that still resolves.** `anchor.part` names no surface of the node (a `Shape` body or a stored node
  with fewer surfaces). A removed part key removes its derived node, so it is `AnchorRemoved` or `AnchorMoved` (§3), not this kind.
- **The raw value is gone (`Mesh` body).** The part key is kept, but no row of the node has `raw == Some(r)` for the `record.raw`
  value `r` of the anchor. This is `PartRemoved` even when the surface count is equal and `anchor.part` still exists.

A regeneration that changes only extremity kinds, for example `foot_kind` from `Paw` to `Hoof` (SCN-01 step 16), keeps every part key.
Its reconciliation list is empty for the Surface anchors whose raw value (`Mesh` body) or part position (`Shape` body) is unchanged,
and only for them. An anchor on a surface that the new extremity does not contain, such as the surface of a Paw toe, is `PartRemoved`
by the second cause. The expected list of a scenario that tests reconciliation (`REQ-SCN-105`) is therefore the set of anchors whose
part key is in the first `qry:generator.parts` result and whose raw value (or part) is absent from the second, computed from those two
results and never assumed.

The mapping from a generated part key to its `PartId` is defined by SYN in `synthesis/generated-parts.md` section 1 (REQ-SYN-040), and
`qry:generator.parts` returns the rows. The Surface anchor of a generated node takes `node` and `surfaces[k].part` from one row of
that query, found by `key` (and `ordinal` when a key repeats).

**Mesh-bodied generated nodes.** `PartId(k)` of a `Mesh` body is a rank among the distinct raw `Mesh3::parts` values, so it follows
the surface only while the raw values at positions 0 to k are unchanged (`synthesis/generated-parts.md` section 1.5). The anchor
therefore does not trust `anchor.part` alone when `record.raw` is `Some(r)`. Reconciliation reads the row `base[host].rows[node]`
(the `qry:generator.parts` row of the node) and decides:

1. A row with `raw == Some(r)` exists: the effective part is that row's `part`, and `Resolved { part: Some(that part) }` is returned. The
   stored anchor is not rewritten (INV-EDIT-005); when that `part` differs from `anchor.part`, the evaluation still uses the row's value.
2. No row has `raw == Some(r)`: the surface is gone, and the result is `Unresolved { kind: PartRemoved, candidates }` with the
   candidates of §3.1, whatever `anchor.part` now names. This holds even when the surface count is equal and `anchor.part` still exists.

For a stored or shadowed node (no row) or a `Shape` body, `record.raw` is ignored, the effective part is `anchor.part`, and `PartRemoved`
follows the table above (decision: ADR-0517; acceptance: AC-EDIT-013.7).

## 3. Candidate search

The rule of this section gives candidates for `AnchorRemoved` and `AnchorMoved` only; the other kinds use §3.1. Both
kinds here need `record.derivation`, so authored anchors always have no candidates.

```text
Input:  old DerivationKey k = (instance i, node_path p, semantic s, ordinal o), part (for Surface anchors).
Index:  built once per reconciliation, over the host asset of the entry's layer only (DEF-EDIT-R1-008): for each
        generated node n' of `base[host asset]`, key (i', s') -> [(o', n', parts(n'))] in ascending node id order.
        Object and Surface entries of a layer hosted by one asset never see candidates of another asset.
Search: S := index[(i, s)]                      // same instance and same semantic key; ordinal may differ
        if Surface anchor: S := S filtered to nodes that contain `part`
        sort S by (|o' - o|, o', node id)      // nearest ordinal first, then lower ordinal, then id
        candidates := the anchors Object{n'} or Surface{n', part, u, v} (same u, v) of the first 8 of S
        kind := AnchorMoved if S is non-empty, else AnchorRemoved
```

Semantic keys identify structural roles (SYN seeds-and-keys.md). A candidate with the same semantic key and another
ordinal is the same role, so the author can re-anchor to it; a candidate with a different semantic key is never proposed,
because it would be a different part of the creature. The candidate order is the order of the list, and the list is
deterministic.

No candidate is ever applied automatically. Re-anchoring is always a `conflict.reanchor` command (INV-EDIT-005).

### 3.1 Candidates of the other kinds that allow `Reanchor`

Every kind of model.md §7.1 whose `Reanchor` cell is "allowed" has a candidate rule here. Each list is deterministic and
truncated to `MAX_CANDIDATES_PER_CONFLICT`. Candidates are computed during reconciliation and stored in the conflict.

| Kind | Candidate rule (in this order) | Anchor of each candidate |
|---|---|---|
| `PartRemoved` | Every other part of the same node that has a surface, in ascending `PartId` order | `Surface { node, part', u, v }`, same `(u, v)` |
| `SurfaceKindChanged` | Every other part of the same node whose `SurfaceKind` equals `record.surface.kind`, ascending `PartId` | `Surface { node, part', u, v }`, same `(u, v)` |
| `FrameRemoved` | Frames `f` with `first <= f <= last` of the `frame_range` of the same binding without a Pixel entry of this layer, ordered by `(|f - old_frame|, f)` | `Pixel { binding, frame: f }` |
| `BoneRemoved` | Bones of `skeletons[asset]` in ascending `BoneId` order | `Bone { asset, bone }` |
| `SceneObjectRemoved` | Scene objects in `scene_objects` that instance the same asset as the removed one (ENV-2), ascending id | `World { scene_object }` |

`RampMissing` and `MaterialMissing` have no candidates and no `Reanchor`: the payload names the missing item, so the author
corrects it with `cmd:override.entry_set` (model.md §7.1). `NoGeometry`, `BindingRemoved`, `SurfaceStretched` and
`ViewChanged` have no `Reanchor` either. A candidate of §3.1 is applied only through `conflict.reanchor`, under the same
rule as §3 (INV-EDIT-005).

## 4. Conflict creation, update and closure

Conflicts are keyed by `(layer, entry)`. The algorithm below produces the `conflicts` map and the layers' entry states.

```text
for layer l in key order, skipping layers whose host asset is in `unavailable` (§2):
  for entry e in key order:
    r := resolve(l, e)                                       // §2
    c := existing conflict for (l.id, e.key), if any
    match r:
      Resolved{stretched: false}:
          e.state := Active; e.record := unchanged            // only acceptance writes records (§2.1)
          if c exists: remove c                                // closure, §4.1 (any kind, including SurfaceStretched)
      Resolved{stretched: true}:
          e.state := Active; e.record := unchanged             // the old record is the stretch baseline (ADR-0511)
          c := upsert(c, kind = SurfaceStretched, candidates = [], preview = stretch preview)
      Unresolved{kind, candidates}:
          if e.state was Active: e.last_good := e.payload      // the payload as last applied (§4.2)
          e.state := Parked
          c := upsert(c, kind, candidates[..8] from §3 or §3.1, preview, last_good = e.last_good)
                 if c.kind changed from the existing conflict: acknowledged := false
                 if c is new: (id, project) := alloc_authored::<Conflict>(project, replica)?   // DATA identity.md §4.1
```

`upsert` keeps the existing `id` and `acknowledged` when the kind does not change, and creates a new id only when
no conflict exists for the `(layer, entry)` pair. The `?` of the allocation is the only way the function fails (§1). No entry is
left Parked without a conflict, so INV-EDIT-005 and INV-EDIT-006 hold on every outcome, and the conflict count is at most the entry
count (ADR-0518).

### 4.1 Closure

A conflict closes automatically when its entry resolves again (for example, the derived id reappears after a parameter
change). Closure removes the conflict from the document and sets the entry Active. This is not a user decision and is
recorded in history only as the revision that caused it.

### 4.2 `last_good`

`last_good` is the payload the entry had when it last applied to the effective tree, that is, the payload at the transition
from `Active` to `Parked` (DEF-EDIT-R1-013). It is written at that transition and is not rewritten while the entry stays
parked. Consequences, stated once and tested by AC-EDIT-014.5:

- `cmd:override.entry_set` on a parked entry changes `payload` but not `last_good`. The author's edit is applied to the tree
  only when the entry resolves (§4.1 closure) or is kept.
- `conflict.bake` reads `last_good` (bake.md §5), so the materialized effect is the one the tree last showed, which is the
  effect the author saw before the anchor went missing.
- A parked entry that resolves again becomes Active with its current `payload`, and its `last_good` is discarded with the
  conflict.

## 5. State transitions

Entry state: `Active` and `Parked` are the only states. The transitions are:

| From | Event | To | Conflict |
|---|---|---|---|
| Active | reconciliation, anchor resolves, no stretch | Active | none |
| Active | reconciliation, anchor resolves, stretch | Active | `SurfaceStretched` open |
| Active | reconciliation, anchor unresolved | Parked | new or updated, `acknowledged = false`, `last_good` written |
| Parked | reconciliation, anchor resolves | Active | closed (removed) |
| Parked | `conflict.keep` | Parked | `acknowledged = true` |
| Parked | `conflict.keep` on `ViewChanged` | Active (re-baselined) | closed; `payload.view_hash` re-stamped to the current view; refused with `err:override.pixel_outside_view` when a covered pixel lies outside the new view |
| Parked | `conflict.reanchor` with a valid candidate | Active | closed; `anchor` replaced |
| Parked | `conflict.discard` | entry removed | closed |
| Parked | `override.entry_set` (payload change) | Parked, or Active when the anchor now resolves | the conflict is updated by reconciliation; closed when the entry resolves (AC-EDIT-014.5) |
| Active | `conflict.keep` on `SurfaceStretched` | Active | closed; `record.surface` re-baselined to the current extent (ADR-0511) |

`conflict.keep` on `ViewChanged` re-stamps `payload.view_hash` to the current `view_hash`. That is the only way
EDIT changes a payload's view identity, and it is an explicit command. A pixel edit is never reinterpreted for another view
without that command (ADR-0508). Before re-stamping, the command checks that every covered pixel lies inside the new view
(`ViewState::view_width` and `view_height`), and refuses with `err:override.pixel_outside_view` otherwise (DEF-EDIT-R1-024).
It also refuses when the sprite's colour mode no longer equals the payload's mode (`err:override.pixel_mode_mismatch`).

## 6. "Cannot be reconciled"

An entry **cannot be reconciled** when reconciliation leaves it `Parked`. That happens exactly when its anchor rule of §2
returns `Unresolved`, or its payload rule returns `Unresolved`. An entry can also be parked while its anchor resolves, for
the `ViewChanged` kind, because the pixels were painted for another view.

An entry that is `Active` with a `SurfaceStretched` conflict **has been reconciled**: it applies, and the conflict only
informs the author. Stretch is not a failure.

Nothing else is a failure: a parked entry is preserved with its payload, its record, its last good effect and its
conflict. No reconciliation outcome deletes data (INV-EDIT-004).

## 7. Preview

`ConflictPreview` (model.md §7) is computed during reconciliation, not on request, so a dry run and a real transition
show the same previews.

| Field | Computed as |
|---|---|
| `old_position_m` | The object-space position of the anchor evaluated on the new base tree (tier 0, ADR-0510), when the anchor's node still exists (the node origin for Object anchors, `mesh_surface_point` for Surface anchors whose part exists). `None` when the node is absent. The previous tree is not stored, so the old position is never reconstructed. |
| `candidate_positions_m` | for each candidate, the same position function on the new tree |
| `affected_rect` | for Pixel entries, the bounding box of `coverage` in the view raster (RAS `RasterRect`); for Surface entries, `None` |
| `render_hash` | BLAKE3 of the canonical encoding of the render request for (binding, frame) with the entry's payload applied and without it, so REN can produce a before/after thumbnail by hash |

For `AnchorRemoved` and `AnchorMoved` the old node no longer exists, so the preview shows the candidates only. A bake of
a parked entry uses `last_good` (§4.2), not this preview.

## 8. Edge cases

| Case | Outcome |
|---|---|
| Layer host absent (asset, binding or scene object deleted by DATA, REN or ENV, or absent after a merge) | The layer is an orphan and is valid (ADR-0519). Reconciliation parks every entry by §2 (`AnchorRemoved`, `BoneRemoved`, `BindingRemoved` or `SceneObjectRemoved`, with no candidates) and removes neither the layer nor an entry nor a conflict (INV-EDIT-004). The author discards the entries, or deletes the layer, or undoes the deletion of the host. |
| Host asset exists but its generator output is absent | The layer is skipped; its entries and conflicts are unchanged until the output is stored (§1 item 2). |
| Stretch baseline after a long series of small extent changes | The baseline stays at the acceptance extent, so the cumulative ratio is checked on every step (AC-EDIT-013.4). |
| Parked entry whose sprite colour mode changes | `ViewChanged`; `conflict.keep` is refused while the mode differs from the payload mode (§5). |
| Frame added to a sprite | No conflict while `frame_range` is unchanged. Pixel entries of other frames stay Active; the sprite's frame count is not part of `view_hash` (AC-EDIT-018.4). |
| `frame_range` of a binding narrowed or widened | Entries on frames that leave the range are parked with `FrameRemoved`; entries on frames that return to the range resolve again and their conflict closes in the same transition (§4.1; AC-EDIT-009.7). An unrendered frame outside the range cannot hold an Active entry. |
| Node reparented but same derived id | Resolved; no change. Surface and Object anchors resolve by id. |
| Same semantic key at two ordinals after a change | Each entry resolves by its own id if the id exists; the one without an id is `AnchorMoved` with the candidates of §3. |
| Generator instance removed | Its derived nodes disappear; Object and Surface entries on them are `AnchorRemoved` (no candidates, because `index[(i,s)]` is empty). The instance is gone, so candidates are empty by definition. |
| Shadowed generated node (baked) | Its id is a stored node; the entry resolves as Object or Surface on the stored copy (precedence.md §4). |
| Stretch and removal of the same part in one command | `PartRemoved` wins: the rule of §2 is evaluated first. |
| Conflict with `acknowledged = true` whose anchor reappears | Closed; the entry is Active. |
| Conflict whose entry is in a disabled layer | Reconciliation runs on disabled layers too. A disabled layer is not applied but its entries still resolve, so conflicts stay accurate. |

## 9. Determinism, idempotence and complexity

- Iteration is in key order everywhere (layers, entries, nodes, candidates). Conflict ids are allocated in that order.
- `reconcile_document(reconcile_document(x).input) == reconcile_document(x)` for every input x: the second run finds all
  conflicts and states unchanged and allocates no id (`changed = false`). INV-EDIT-007 states this.
- Complexity: the candidate index is built in `O(N log N)` for `N` generated nodes; each entry resolves in `O(log N)`.
  Total cost is `O((E + N) log N)` for `E` entries.
- The function never reads the clock, the derived cache or any state outside its input (contracts §2, §8).

**Drift (WG-6849, ADR-1514).** When the anchor of a pixel entry resolves but the region hash of the new product differs from `base_region_hash`, the entry becomes `Drifted` (`Applied(Drifted)` of `architecture/derived-content.md` §6.3 row 2) and stays applied; it is never rebased automatically, and `cmd:override.accept_drift` is the only way back to `Active`. A parked entry follows the park rule above. A content change of the source never parks a pixel entry whose anchor resolves (animation/pixel-bake.md rules C1 to C8).
