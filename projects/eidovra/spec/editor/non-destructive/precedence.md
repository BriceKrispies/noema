# EDIT precedence, effective tree composition and dependency tracking

Owner: EDIT. Basis: `model.md` (types), contracts §3 and §7.2, DATA asset-node.md §1 (stored and effective trees),
SYN instances-and-versioning.md §3 (instance parameter overrides). Decisions: ADR-0501 (tier 1 is SYN's), ADR-0503
(composition is pure and recomputed), ADR-0507 (geometry offsets are fields).

## 1. Precedence statement (normative)

For each attribute `A` of an effective node, the value of `A` is the value set by the **highest tier that sets `A`**.
Tiers, lowest first:

### type:Tier — Precedence tier

- **Owner:** EDIT

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum Tier {
    /// Tier 0. Generator output: the value the generator computes from its version, effective parameters and seed
    /// (SYN). For a stored node: the authored or baked value (DATA).
    Generator = 0,
    /// Tier 1. Parameter overrides: the instance parameter values of SYN `GeneratorInstance::overrides`, applied
    /// before generation. They are not EDIT entries (ADR-0501, rulings-r1 R6.11; the store is SYN's). They change the generator output; EDIT's tiers are
    /// applied to that output, so a parameter change regenerates and EDIT reapplies its entries (reconciliation.md).
    Parameter = 1,
    /// Tier 2. Geometry and transform overrides (`OverridePayload::Geometry`, `OverridePayload::Transform`).
    Geometry = 2,
    /// Tier 3. Surface attribute overrides (`OverridePayload::Surface`).
    Surface = 3,
    /// Tier 4. Pixel overrides (`OverridePayload::Pixel`), applied to rendered pixels, after shading.
    Pixel = 4,
}
```

Consequences that every implementation must reproduce:

1. A tier-4 value wins over tier-3, tier-3 over tier-2, tier-2 over tier-1, tier-1 over tier-0 for the same
   attribute. Pixel values are the last word for the pixels they cover.
2. Tier 2 is not one attribute: a geometry offset changes vertex positions, and a transform delta changes the
   node frame. Both are applied in the order of §3 and compose; neither replaces the other.
3. A tier-1 parameter change never removes an EDIT entry. It can only make the entry's anchor unresolved, which is a
   reconciliation outcome (reconciliation.md), not a precedence outcome.

## 2. Application order

Within a tier, application order is fixed:

1. Layers in ascending `Id<OverrideLayer>` order (`OrdMap` key order of `Document::overrides`).
2. Within a layer, entries in ascending `OverrideEntryKey` order.
3. Only layers with `enabled == true` and entries with `state == Active` are applied. Disabled and parked entries
   are skipped, and skipping never changes the order of the others.

Within tier 2, geometry offsets and transform deltas are applied in the order of §3.2. Within tier 3 and tier 4, a later
entry overwrites an earlier one wherever their regions overlap (last writer wins).

## 3. Composition of the effective asset

### 3.1 Inputs and output

### type:EffectiveInput — Inputs of the composition

- **Owner:** EDIT

```rust
pub struct EffectiveInput<'a> {
    pub document: &'a Document,          // stored trees, override layers, shadowing (bake.md §2)
    pub asset: Id<Asset>,
    /// Generator output for every generator instance of the document, keyed by instance id, as derived data (SYN).
    /// A missing entry is `err:override.output_unavailable`; the caller must first request the evaluation job.
    pub outputs: &'a OrdMap<Id<GeneratorInstance>, GenerationOutput>,
    pub art: &'a ArtDirectionView,       // ART: palette, ramps, materials, band count (rendering/art-direction/model.md)
}
```

### type:EffectiveAsset — Effective asset value

- **Owner:** EDIT

```rust
pub fn effective_asset(input: &EffectiveInput) -> Result<EffectiveAsset, EditError>;

/// The same composition with the named parked entries treated as Active for this computation only, each with the payload
/// its conflict holds as `last_good` in place of its current payload. Used only by `conflict.bake` to compute its
/// exactness baseline (bake.md §5, ADR-0514). `forced` lists (layer, entry) pairs; each is applied in its position of §2
/// order. Pure; no state is changed.
pub fn effective_asset_with_forced(
    input: &EffectiveInput,
    forced: &[(Id<OverrideLayer>, OverrideEntryKey)],
) -> Result<EffectiveAsset, EditError>;

/// Precondition of these two functions only (DEF-EDIT-R1-016, DEF-EDIT-R7-300): they are evaluated on a state in which
/// reconciliation has run for the asset (reconciliation.md §1), so that every Active entry resolves in `base_tree` of the
/// same input. An Active entry that does not is an internal inconsistency (INV-EDIT-005) and returns
/// `Err(EditError::OverrideAnchorUnresolved { anchor })`; the composition never marks conflicts and never skips an entry
/// silently. Reconciliation itself never calls these functions: it resolves against `base_tree`, which has no precondition.
pub struct EffectiveAsset {
    /// Every node of the effective tree, keyed by id, in ascending key order.
    pub nodes: OrdMap<Id<Node>, EffectiveNode>,
    /// Per (node, part): the surface region edits in application order (tier 3).
    pub surface_maps: OrdMap<(Id<Node>, PartId), Vec<SurfaceRegionEdit>>,
    /// Transform deltas of bone and scene-object anchors, in application order. Consumed by RIG and ENV.
    pub frame_deltas: OrdMap<FrameKey, Vec<TransformDelta>>,
    pub hash: ContentHash,               // EffectiveHash, model.md §9.1
}
```

### type:BaseTree — Tier-0 tree of one asset, the tree that reconciliation resolves against

- **Owner:** EDIT

```rust
/// Step 1 of §3.2 and nothing else: the stored tree of `asset`, shadowing applied, generated nodes at tier 0, and no override
/// entry of any layer or state applied (ADR-0518). It reads no entry, so it is defined for a document that holds Active
/// entries that no longer resolve. `Err` only for `OverrideOutputUnavailable` (the output of an instance of the asset is absent).
/// Pure; `effective_asset` starts from the same value.
pub fn base_tree(input: &EffectiveInput) -> Result<BaseTree, EditError>;

pub struct BaseTree {
    pub nodes: OrdMap<Id<Node>, EffectiveNode>,    // tier-0 values; `EffectiveNode::transform` is the tier-0 transform as Affine3
    pub rows: OrdMap<Id<Node>, GeneratedPartRow>,  // SYN rows of `qry:generator.parts` of the generated, unshadowed nodes (synthesis/generated-parts.md §2)
    pub hash: ContentHash,                         // BaseHash, model.md §9.1
}
```

### type:EffectiveNode — One node of the effective tree

- **Owner:** EDIT

```rust
pub struct EffectiveNode {
    pub id: Id<Node>,
    pub provenance: Provenance,          // DATA, unchanged by overrides
    pub transform: Affine3,              // GEO, after tier 2 object deltas (§3.2 step 3); composed as Affine3 (REQ-GEO-003)
    pub geometry: Option<Mesh3>,         // GEO, after tier 2 geometry offsets (§3.2 step 2)
    /// Attribute values that tier 0 computed and tier 2 did not change; read by RIG, REN and EXP.
    pub generator_attrs: OrdMap<SmolStr, GenValue>,
}
```

### type:FrameKey — Frame addressed by a transform delta

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum FrameKey { Bone(Id<Asset>, BoneId), Placement(Id<SceneObject>) }
```

`EffectiveNode::geometry` is `None` when the node carries no mesh (for example a `Shape` that was not baked; such a node
cannot receive a geometry offset, see `NoGeometry`). `GenValue` is SYN's value type; `Transform`, `Mesh3`, `PartId`
are GEO's.

### 3.2 Algorithm

The function is pure. Every step iterates in the key order of §2, and every floating-point operation is one of `+ - * /`,
comparison or `sqrt` (contracts §10), so the result is bit-identical on every platform.

```text
Step 1 (this step alone is `base_tree`, §3.1). Start from the stored tree of `asset` (DATA). Every stored node is an EffectiveNode with its authored or
        baked components. Shadowing: for each generator instance of the document, each generated node whose derived
        id is also a stored node id is dropped from the generator output (its stored copy wins; bake.md §2.3).
        Generated nodes not shadowed are added with provenance Generated and their tier-0 attributes.
        Let M0(node) := the tier-0 mesh of each node, the value after this step. It is the only mesh on which
        centres are evaluated (ADR-0510).
Step 2. Tier 2, geometry. For each enabled layer, for each Active Geometry entry E (anchor Surface { node, part, u, v }):
          a. If node is absent from the tree, or has no mesh: return Err(OverrideAnchorUnresolved) (guard; §3.1).
          b. c := mesh_surface_point(M0(node), part, u, v)  (GEO, on the tier-0 mesh; error => Err(OverrideAnchorUnresolved), a guard that an Active entry never reaches: `cmd:override.entry_add` refuses a centre that cannot be evaluated with `err:override.surface_invalid` (`reason` = `centre_not_covered`, overrides-commands.md step 3a), and reconciliation parks an entry whose centre later fails, reconciliation.md §2)
             c is computed from M0 and is not recomputed after earlier offsets (ADR-0510).
          c. For each vertex p of node.geometry, in index order:
               d := sqrt((p.x-c.x)^2 + (p.y-c.y)^2 + (p.z-c.z)^2)
               if d < r: t := d / r; w := 1 - (3 t^2 - 2 t^3) for Smooth, or w := 1 - t for Linear
                         p := p + w * delta
          d. node.geometry is replaced by the result (vertex count unchanged; a topology-changing
             operation is not an EDIT operation). Offsets apply to the rest-pose mesh before skinning (ADR-0510).
Step 3. Tier 2, transform. For each enabled layer, for each Active Transform entry E:
          Object anchor:   node.transform := node.transform ∘ Affine3::from_transform(D)   (D in the node's own frame)
          BoneLocal:       frame_deltas[Bone(asset, bone)].push(D)           (RIG composes the rest frame with `compose_bone_rest`, §3.5)
          World anchor:    frame_deltas[Placement(scene_object)].push(D)     (ENV composes placements with `compose_placement`, §3.5)
          where D = T(translation) R(rotation) S(scale) and ∘ is GEO's Affine3 composition (REQ-GEO-003).
Step 4. Tier 3, surface. For each enabled layer, for each Active Surface entry E:
          surface_maps[(node, anchor.part)].push(E.payload)
        Lookup for a sample (u, v) of part p on node n: the last pushed region that contains (u, v) under
        u0 <= u < u1 and v0 <= v < v1 gives the attribute; no region gives the generator attribute.
Step 5. Compute EffectiveHash (model.md §9.1). Tier 4 is not part of `effective_asset`; it is applied per render
        (§5 below) because it depends on the binding view.
```

### 3.3 Equivalence and identity rules

- Steps 2 and 3 do not change node ids. They change geometry and transform values only.
- An anchor that resolves in step 1 always gives the same derived or authored node in step 2 and step 3. The composition
  never looks up a node by position.
- Steps 2 to 4 for an entry that has no tier-0 counterpart (an authored node) are identical to those for a generated node.
- The result of `effective_asset` is independent of the order of the document's `BTreeMap`/`OrdMap` construction
  (all iteration is by key), of thread count, and of the derived cache (contracts §3: the derived store is a cache).

### 3.4 Complexity

Step 2 costs `O(sum over active geometry entries of V(node))` where `V(node)` is the vertex count of the anchor node. The
limits of model.md §6.1 bound the entry count (MAX_GEOMETRY_OFFSETS_PER_NODE 256) and the vertex count per mesh
(GEO `MAX_MESH_VERTICES` = 1,048,576, `geometry/mesh3.md`). Step 4 costs `O(R)` per lookup where `R` is the number of regions of one part
(MAX_SURFACE_REGIONS_PER_NODE 1,024). Step 1 and step 3 are `O(N log N)` in the node count.

### 3.5 Composition of frame deltas (DEF-EDIT-R11-301, DEF-EDIT-R11-303)

`frame_deltas` is consumed by RIG and ENV. EDIT owns the arithmetic of the composition, so that no consumer chooses a side
or an order. Two pure functions of `eidovra-edit`, using only GEO's `Affine3::from_transform` and `Affine3::compose`
(REQ-GEO-003, contracts §10), with `F(D) := Affine3::from_transform(Transform { translation: D.translation_m, rotation: D.rotation, scale: D.scale })`
and the deltas in the order of `frame_deltas[key]` (layer key order, then entry key order, §2):

```rust
/// Bone-local delta: the delta is expressed in the bone's rest frame and multiplies on the right of the rest transform.
/// result = rest ∘ F(D1) ∘ F(D2) ∘ ... ∘ F(Dn), a left fold. `deltas` empty: result == *rest, bit for bit.
pub fn compose_bone_rest(rest: &Affine3, deltas: &[TransformDelta]) -> Affine3;
/// World delta: each delta multiplies on the left of the placement transform, so a later delta acts last.
/// result = F(Dn) ∘ ... ∘ F(D2) ∘ F(D1) ∘ placement. `deltas` empty: result == *placement, bit for bit.
pub fn compose_placement(placement: &Affine3, deltas: &[TransformDelta]) -> Affine3;
```

What EDIT requires of the consumers (cross-area needs RIG-1 and ENV-1 in `_interfaces.md`; the consumers' own rules are theirs):
RIG evaluates `compose_bone_rest` on the rest local transform of the bone (`L_rest(b)`, `rigging/transform-fk.md` section 1.2) before the pose is applied, so
that the posed local transform of the bone is built on the composed rest frame; ENV evaluates `compose_placement` on the
placement transform of the scene object before any placement-derived value (ground snapping, bounds, spatial index) is
computed from it. A key whose bone or scene object is absent has no entry in `frame_deltas`: such an entry is Parked
(`BoneRemoved`, `SceneObjectRemoved`) and `effective_asset` never reads a Parked entry, so a consumer never meets a missing target.
The effect on IK targets, joint limits, ground snapping and bounds is defined by RIG and ENV (DEF-RIG-R11-801, DEF-ENV-R11-802).

## 4. Shadowing and bake interaction

A generated node whose derived id is in the stored tree is shadowed (step 1). A baked node therefore freezes:
regeneration changes the generator output, but the stored copy is used. Overrides anchored to a shadowed node apply to the
stored copy exactly as they would apply to a generated node (they resolve by id). This is what makes bake a freeze, not a
copy with a new identity (bake.md §2).

## 5. Pixel composition (tier 4)

Tier 4 is applied by the canonical renderer (REN) after shading, for each binding frame `(b, f)`:

```text
out := rendered(b, f)                         // REN: derived layers, tiers 0 to 3 applied
for each Active Pixel entry E of layers in key order with E.anchor == Pixel { binding: b, frame: f }:
    for each pixel x in E.payload.coverage:   // RAS RasterMask, canonical grid of the binding view
        out[x] := E.payload.pixels[x]          // Clear patches stored the transparent value (overrides-commands.md)
```

The loop above is EDIT's definition of tier 4, and REN applies it exactly once: the canonical render of a binding frame, and the render result that the derived store keeps under the request hash (which includes `override_hash(binding)`), are the tiers 0 to 4 result, `out` after the loop. No other component applies the loop to a canonical render, except the idempotence check B of `bake.raster_detach` (bake.md §6.2), which applies it again to a value that already contains it and requires an unchanged result.

The overlay is exact integer work (contracts §10 rule 6). It is the last stage after the quantization boundary of ADR-0016, so
the GPU viewport applies the same integer overlay as the canonical renderer and shows the same pixels, with no tolerance
(contracts §13). Pixel values are palette indices or encoded colour values of the sprite's colour mode; no colour conversion
happens in the overlay. Coverage outside the view raster is impossible by
validation (`err:override.pixel_outside_view`).

## 6. Art direction and tier 3 colour

A `SurfaceAttr::Ramp { ramp, step }` resolves to the palette entry `ramp.steps[step]` of the current art direction at
render time (ADR-0504). The value is therefore not copied into the override, and an art direction change to the ramp
reaches the surface without a new entry. If `step` is not less than the ramp's step count, or the ramp is absent, the
entry is in conflict (`RampMissing`) and parks; it never renders a guessed colour.

## 7. Dependency tracking

### type:Dependency — One dependency of an entry

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Dependency {
    /// The anchor node (derived or authored id). Changes of its geometry, transform or existence affect the entry.
    Node(Id<Node>),
    /// The generator instance that produces a derived anchor node (SYN). Parameter, seed, version or output changes.
    Instance(Id<GeneratorInstance>),
    /// A bone of the asset's skeleton (RIG).
    Bone(Id<Asset>, BoneId),
    /// A scene object placement (ENV).
    SceneObject(Id<SceneObject>),
    /// A binding (REN): its view, frame range and sprite.
    Binding(Id<RenderBinding>),
    /// A ramp of the art direction (ART): its steps and palette.
    Ramp(RampId),
    /// A material of the library (ART).
    Material(Id<Material>),
}
```

There is no palette dependency. A palette reorder changes pixel payloads by a stored remap in the palette command's
transaction (ADR-0512 §4), not by an entry that depends on the palette.

### 7.1 Derivation table

| Entry | Dependencies |
|---|---|
| Geometry, anchor Surface on node `n` | `Node(n)`; if `n` is generated, `Instance(key.generator_instance)` |
| Transform, anchor Object on `n` | `Node(n)`; `Instance` as above when generated |
| Transform, anchor BoneLocal | `Bone(asset, bone)` |
| Transform, anchor World | `SceneObject(s)` |
| Surface, anchor Surface on `n` | `Node(n)`; `Instance` when generated; `Ramp(r)` for `SurfaceAttr::Ramp`; `Material(m)` for `SurfaceAttr::Material` |
| Pixel | `Binding(b)` |

`override.dependencies` returns this set for one entry. The set is recomputed on each call from the entry and the document,
so it cannot go stale.

### 7.2 Invalidation (what each dependency change causes)

| Change | Effect on EDIT |
|---|---|
| Generator instance parameter, seed or version change (SYN) | Regeneration; reconciliation of all entries with `Instance(i)` |
| Geometry command on a stored node (GEO) | Reconciliation of entries on that node: their anchors still resolve, `SurfaceStretched` is checked |
| Node deletion or reparent (DATA) | Reconciliation of entries on that node (`AnchorRemoved` or unchanged). DATA removes no entry and no conflict (ADR-0519). |
| Deletion of a host: asset, render binding or scene object (DATA, REN, ENV) | The layer stays as an orphan and reconciliation parks its entries (`AnchorRemoved`, `BoneRemoved`, `BindingRemoved` or `SceneObjectRemoved`, reconciliation.md §2; ADR-0519) |
| Bone add, remove or rest change (RIG) | Reconciliation of `Bone` entries |
| Scene object change (ENV) | Reconciliation of `SceneObject` entries |
| Binding view, frame range or sprite change (REN) | `ViewChanged` / `FrameRemoved` checks; `override_hash(b)` changes |
| Ramp or material change (ART) | `RampMissing` / `MaterialMissing` checks; no change to stored entries |
| Palette reorder of a sprite palette (RAS `cmd:palette.*` returning a `PaletteIndexMap`) | `remap_pixel_payloads` runs in that command's transaction before reconciliation; no entry is parked (ADR-0512 §4, ADR-0516) |
| Palette entry change without reorder, or art direction slot change (ART) | No EDIT change: pixel payloads are indices, surface entries are ramp steps, and slots keep their index (REQ-ART-034) |

Every change above is a document state change. The post-transition step (reconciliation.md §1) runs after the command
that made it, inside the same revision. No EDIT state is invalidated by time or by the derived cache.

## 8. Edge cases

| Case | Required behaviour |
|---|---|
| Two geometry offsets with identical centre and radius | Applied in key order; the second acts on the output of the first. |
| Geometry offset whose anchor point cannot be evaluated on the tier-0 mesh | At `entry_add` the command is refused with `err:override.surface_invalid` (`reason` = `centre_not_covered`) and no entry exists. After a regeneration, reconciliation parks the entry with `PartRemoved` when the part is absent, otherwise with `NoGeometry` (reconciliation.md §2). `effective_asset` is never reached with such an Active entry. |
| Two geometry offsets on one node, the second centred on the first one's displaced surface | Both centres are taken from the tier-0 mesh (§3.2 step 2b), so the second centre does not move with the first offset. |
| Transform delta with a negative scale component | Refused at validation with `err:override.transform_invalid` (`reason` = `scale_not_positive`, ADR-0513). |
| Surface region that spans the whole part | Valid; every sample of the part takes the attribute (subject to later regions). |
| Surface region on a periodic part with `u1 = 1` | Valid; `u` in `[u0, 1)` is covered; sample `u = 1` belongs to `u = 0` and is not covered by this rectangle. |
| Pixel entry on a disabled layer | Not applied; the layer keeps the entry. |
| Transform delta with rotation applied on a node whose translation is zero | Composition formula §3.2 step 3 applies; no special case. |
| Layer disabled, then re-enabled | Entries apply again in the same order; no history effect on the result. |

**Corrections and stages (WG-6849, ADR-1514).** A tier 4 correction applies at the end of its `target_stage` (`Shade`, `Stack` or `Constrain`) and before the stages that follow it (`architecture/derived-content.md` §3 rule 2); there is one order for corrections and effects. 