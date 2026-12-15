# EDIT data model: override layers, edit spaces, anchors, entries

Owner: EDIT. Contract basis: `architecture/contracts.md` §3 (manual modifications are `project` state anchored in an
edit space; generated data is never edited in place), §3.1 (`Document::overrides`, `Document::conflicts`), §6.3
(derived ids anchor overrides), §7.2 (spaces), §9.2 (EDIT owns `OverrideLayer`, `EditSpace`, `EditAnchor`, `Conflict`,
`ConflictResolution`, `BakeRequest`). Decisions: ADR-0500 (storage and anchoring), ADR-0502 (anchor kinds), ADR-0507
(geometry offsets are fields, not vertex-indexed), ADR-0508 (pixel edits are view and frame specific). The Rust blocks below are
the shape of the code Noema emits from these definitions (ADR-0015).

This file defines every EDIT value type. Behaviour is in `precedence.md` (composition), `reconciliation.md`
(survival after regeneration), `conflicts-commands.md`, `overrides-commands.md` and `bake.md`.

## 1. Storage rule

1. An override never changes `Asset::nodes` (the stored tree). It is stored only as an entry of an `OverrideLayer`
   in `Document::overrides`.
2. The effective tree (DATA asset-node.md §1) is computed from stored tree, generator output and enabled override
   layers. It is never stored. Its content hash is `EffectiveHash` (§9.1).
3. Derived output (generator output, rendered layers, shaded palette indices) is never written into an override
   (art-direction propagation.md, "Manual edits"). An entry records only what the author did and the anchor it did
   it to.

## 2. Identifiers owned by EDIT

| Identifier | Form | Allocation |
|---|---|---|
| `Id<OverrideLayer>` | prefix `ovl_` (DATA prefixes.md) | authored id, `alloc_authored` (DATA identity.md §4) |
| `Id<Conflict>` | prefix `cfl_` | authored id, allocated only by reconciliation (reconciliation.md §4) |
| `OverrideEntryKey` | `(ReplicaId, u64)`, a struct with derived lexicographic `Ord`; the `u64` counts per replica within one layer | `OverrideLayer::next_entry_key[replica]`, never reused in that layer (ADR-0509) |
| `OverrideLayerName` | 1 to 128 UTF-8 bytes, DATA name grammar (project-document.md §4) | validated on construction |

The `Conflict` prefix is `cfl_` in DATA prefixes.md. No other EDIT identifier is an `Id<T>`.

## 3. Overrides and layers

### type:OverrideLayer — A named set of manual edits attached to one host

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct OverrideLayer {
    pub id: Id<OverrideLayer>,
    /// User-typed layer name (data-model/annotations.md section 1).
    #[user_authored]
    pub name: OverrideLayerName,
    /// What the layer edits. Fixed at creation; changing the host requires delete and create.
    pub host: OverrideHost,
    /// Disabled layers contribute nothing to the effective tree but keep their entries and conflicts.
    pub enabled: bool,
    /// Ordered by key. Key order is the application order within a tier (precedence.md §2).
    pub entries: OrdMap<OverrideEntryKey, OverrideEntry>,
    /// Per replica. Each counter starts at 1. A counter value is never reallocated in this layer, even after removal.
    pub next_entry_key: OrdMap<ReplicaId, u64>,
}

```

### type:OverrideEntryKey — Identity of an entry within its layer

- **Owner:** EDIT

`replica` is the replica of the command that added the entry; `counter` is that replica's next counter in the layer. Two
branches written by different replicas cannot allocate the same key (ADR-0509). Derived `Ord` is lexicographic: replica
first, then counter. The key is the entry's DiffKey segment, and branch merge is stated in `merge.md`.

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct OverrideEntryKey { pub replica: ReplicaId, pub counter: u64 }
```

Invariants of `OverrideLayer` are INV-EDIT-001 (host consistency), INV-EDIT-002 (key monotonicity per replica) and
INV-EDIT-003 (one pixel entry per binding frame).

### type:OverrideLayerName — Name of an override layer

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct OverrideLayerName(#[user_authored] SmolStr);
impl OverrideLayerName {
    /// Accepts 1..=128 UTF-8 bytes in NFC without control characters or leading/trailing whitespace
    /// (DATA project-document.md §4 name grammar). Errors: `NameError` of DATA, reported as
    /// `err:validate.invalid_name` with field `override_layer`.
    pub fn new(text: &str) -> Result<Self, NameError>;
}
```

### type:OverrideHost — The thing a layer edits

- **Owner:** EDIT

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum OverrideHost {
    /// Geometry, transform and surface edits on the nodes of one asset (stored or generated).
    Asset(Id<Asset>),
    /// Pixel edits on the render of one render binding (DATA project-document.md §3, REN camera.md §5).
    Binding(Id<RenderBinding>),
    /// World-space placement edits of one scene object (ENV).
    SceneObject(Id<SceneObject>),
}
```

Compatibility of host and payload is fixed by §6.2 and enforced by `err:override.anchor_incompatible`.

### type:OverrideEntry — One manual edit

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct OverrideEntry {
    pub key: OverrideEntryKey,
    /// Where the edit is attached. Always valid for its payload (§6.2).
    pub anchor: EditAnchor,
    pub payload: OverridePayload,
    /// `Active` entries are applied. `Parked` entries are preserved but not applied, because their anchor could not
    /// be reconciled (reconciliation.md §2). Only reconciliation changes this field; commands may set it only
    /// through `conflict.keep`, `conflict.reanchor` and `conflict.discard`.
    pub state: EntryState,
    /// Recorded anchor state, written only by acceptance commands (reconciliation.md §2.1).
    pub record: AnchorRecord,
    /// Added by WG-6849 (ADR-1514; `architecture/derived-content.md` §6.1 to §6.4). Pixel entries only; absent (zero hash) on entries of other payloads.
    /// Hash of the product region the correction was made over; a different region hash after a source change is `Applied(Drifted)`.
    pub base_region_hash: ContentHash,
    pub scope: CorrectionScope,
    /// The stage at whose end the entry applies (derived-content.md §3 rule 2). Default `Shade`.
    pub target_stage: EvalStage,
}

/// `Definition`: every instance sees the correction. `Instance(path)`: only the instance at `path` (derived-content.md §6.4).
pub enum CorrectionScope { Definition, Instance(InstancePath) }
/// Only the three stages a correction may target (`err:override.invalid_target_stage` otherwise).
pub enum EvalStage { Shade, Stack, Constrain }  // a subset of the ten stages of derived-content.md §3
```

### type:InstancePath

- **Owner:** EDIT

```rust
pub struct InstancePath(pub Vec<Id<SceneObject>>);   // the chain of containing scene objects from the outermost scene to the instance; non-empty
```

### type:EntryState — Applied or parked

- **Owner:** EDIT

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum EntryState { Active, Drifted, Parked }
/// `Drifted` is `Applied(Drifted)` of architecture/derived-content.md §6.3 row 2: applied over the new product and flagged; set only by reconciliation, cleared only by `override.accept_drift`. Property overrides of instances are the overlay entries of `environments/composition.md` (state `Orphaned` there); EDIT defines no second property payload class (ADR-1514).
```

### type:AnchorRecord — Recorded anchor state of an entry

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct AnchorRecord {
    /// Set when the anchor node is generated: its DerivationKey at the last acceptance.
    pub derivation: Option<DerivationKey>,
    /// Set for Surface anchors: the part's SurfaceKind (GEO) and extent in metres at the last acceptance. The extent
    /// is the stretch baseline (reconciliation.md §2, ADR-0511).
    pub surface: Option<(SurfaceKind, Vec2)>,
    /// Set for Surface anchors on a generated node whose part has a `Mesh` body: the `raw` value of the anchored surface
    /// (`GeneratedSurface::raw`, `synthesis/generated-parts.md` section 2) at the last acceptance. `None` for a stored
    /// node and for a `Shape` body. Reconciliation re-resolves `PartId` through it (reconciliation.md section 2.2, ADR-0517).
    pub raw: Option<u32>,
}
```

### type:OverridePayload — The edit itself

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum OverridePayload {
    /// Precedence tier 2. Displacement field on a mesh, anchored to a surface point (§4, GeometryOffset).
    Geometry(GeometryOffset),
    /// Precedence tier 2. Rigid-plus-scale delta of a node, bone rest frame or scene placement (§4, TransformDelta).
    Transform(TransformDelta),
    /// Precedence tier 3. Attribute override over a rectangle of a part's surface parameter space (§4, SurfaceRegionEdit).
    Surface(SurfaceRegionEdit),
    /// Precedence tier 4. Replacement of rendered pixels of one binding frame, under a coverage mask (§4, PixelEdit).
    Pixel(PixelEdit),
}

impl OverridePayload {
    pub fn tier(&self) -> Tier;                   // precedence.md §1
    pub fn compatible_anchor(&self, a: &EditAnchor) -> bool; // table in §6.2
}
```

## 4. Payloads

### type:GeometryOffset — Smooth radial displacement field

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct GeometryOffset {
    /// Radius of influence in metres, finite, in (0, GEOMETRY_RADIUS_MAX_M].
    pub radius_m: f64,
    /// Displacement applied at distance 0 from the centre, metres, each component in [-DELTA_MAX_M, DELTA_MAX_M].
    pub delta_m: Vec3,
    pub falloff: Falloff,
}
```

### type:Falloff — Radial falloff of a geometry offset

- **Owner:** EDIT

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Falloff {
    /// w(t) = 1 - (3t^2 - 2t^3), t = d / r, for d < r; 0 otherwise. Uses only + - * and comparisons (ADR-0008).
    Smooth,
    /// w(t) = 1 - t, for d < r; 0 otherwise.
    Linear,
}
```

The centre is the surface anchor (`EditAnchor::Surface`). Its object-space position is evaluated on the tier-0 mesh of
the node, before any tier-2 offset, by `eidovra_geometry::mesh_surface_point` (cross-area need GEO-1 in `_interfaces.md`;
precedence.md §3.2 step 2b, ADR-0510). A centre that cannot be evaluated is refused at `cmd:override.entry_add` (`err:override.surface_invalid`, `reason` = `centre_not_covered`) and parks an existing entry at reconciliation (reconciliation.md §2). Constants: §6.1.

### type:TransformDelta — Rigid-plus-scale delta

- **Owner:** EDIT

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TransformDelta {
    pub translation_m: Vec3,      // metres, each component finite, |c| <= DELTA_MAX_M
    pub rotation: Quat,           // unit quaternion, abs(norm - 1) <= GEO_EPS_UNIT, norm = sqrt(x²+y²+z²+w²)
    pub scale: Vec3,              // each component finite, MIN_SCALE (1e-8, GEO) <= c <= SCALE_DELTA_MAX; c > 0
}

pub const SCALE_DELTA_MAX: f64 = 16.0;
```

`TransformDelta::IDENTITY` is translation zero, rotation `(0,0,0,1)`, scale `(1,1,1)`. The composed matrix is
`D = T(translation) * R(rotation) * S(scale)`, composed with the node transform as GEO `Affine3` (geometry/vectors-transform.md
REQ-GEO-003), so a composed result may contain shear. Validation rejects a quaternion outside the GEO tolerance, and
negative scale components (ADR-0513, §6.1). A delta is validated, never normalized silently.

### type:SurfaceRect — Rectangle in the surface parameter space of one part

- **Owner:** EDIT

```rust
/// Half-open rectangle in the (u, v) parameter space of the part of the entry's anchor. Never wraps in u.
/// The part is not stored here: the anchor's `part` is its single source (DEF-EDIT-R1-030, ADR-0512 §3).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct SurfaceRect {
    pub u0: f64, pub v0: f64,     // inclusive; equal to the anchor's u and v by construction (INV-EDIT-011)
    pub u1: f64, pub v1: f64,     // exclusive
}
```

### type:SurfaceAttr — Attribute set on a surface region

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum SurfaceAttr {
    /// A material of the project library (ART `Material`), referenced by id.
    Material(Id<Material>),
    /// A palette colour by ramp step (ADR-0504). The step is 0-based from the darkest step of the ramp.
    Ramp { ramp: RampId, step: u8 },
    /// Shading band offset, in whole bands. Range -2..=2 (SHADING_BIAS_MAX); a value outside it is refused, never clamped.
    /// The render effect is defined by `shaded_band` (§4, shading bias function).
    ShadingBias(i8),
}
```

### type:SurfaceRegionEdit — Surface attribute override

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct SurfaceRegionEdit {
    pub rect: SurfaceRect,
    pub attr: SurfaceAttr,
}
```

The anchor of a surface region is `EditAnchor::Surface { node, part, u: rect.u0, v: rect.v0 }`. The anchor is the identity of
the edit (it is what `conflict.reanchor` moves and what the stretch baseline belongs to); the payload repeats only the
minimum corner `(u0, v0)`. This is the one justified duplicate of contracts §17 rule 2: composition reads only the payload
(precedence.md §3.2 step 4), so the rectangle must be self-contained. INV-EDIT-011 requires them equal, and every command
that writes the anchor or the payload checks it. Validation (`err:override.surface_invalid`): `0 <= u0 < u1 <= 1`,
`0 <= v0 < v1 <= 1`, `u1 - u0 >= 1e-6`, `v1 - v0 >= 1e-6`, and all four finite.

#### Shading bias function

`shaded_band(base: u8, bias: i8, band_count: u8) -> u8` = `clamp(base as i32 + bias as i32, 0, band_count as i32 - 1)`
as an integer result, where `base` is the band the renderer computed for the sample before the bias and `band_count >= 1`
is the art direction's `ShadingBands` band count (ART). EDIT defines the function; REN applies it to every sample whose
surface attribute is a `ShadingBias` (REN cross-area need in `_interfaces.md`). Integer arithmetic only (contracts §10).

### type:PixelEdit — Pixel replacement under a coverage mask

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct PixelEdit {
    // The binding and frame of the edit are the anchor's `EditAnchor::Pixel { binding, frame }` (§5). They are not repeated
    // here (ADR-0512 §3).
    /// Hash of the view the pixels were painted in (REN view identity, §9.1 `view_hash`). Checked at reconciliation.
    pub view_hash: ContentHash,
    /// Replacement values in the bound sprite's colour mode (RAS `PixelBuffer`): palette indices for an Indexed sprite,
    /// encoded RGBA or Grayscale values for those modes (ADR-0512 §1). Only pixels inside `coverage` are read.
    pub pixels: PixelBuffer,
    /// Raster coverage (RAS `RasterMask`), in the binding view's canonical pixel grid. Pixels outside it are
    /// untouched by this edit. A covered pixel holding the transparent value hides the derived pixel.
    pub coverage: RasterMask,
}
```

### type:PixelMode — How a pixel patch is written

- **Owner:** EDIT

```rust
/// How a patch is written by `override.pixel_paint` (overrides-commands.md §1). Not stored in the entry: a `Clear`
/// patch stores the transparent value in `pixels`, so the entry needs no mode.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PixelMode {
    /// Covered pixels take the patch value.
    Replace,
    /// Covered pixels take the transparent value of the sprite's colour mode (RAS), hiding the derived pixel.
    Clear,
}
```

`PixelEdit::pixels` uses the colour mode of the bound sprite (RAS ColorMode). A mismatch between the patch colour mode and the
sprite mode is `err:override.pixel_mode_mismatch`. The input `PixelPatch::pixels` of a `Clear` patch is empty; the stored
`PixelEdit::pixels` holds the transparent value for every covered pixel, so the stored entry needs no mode.

### Node addition and removal are not overrides in version 1

An override cannot add a node. DATA's `Provenance::Override { layer }` variant (components.md §3) is reserved and no EDIT
command creates it in version 1. To add a part under a generated parent, the author first bakes the parent with
`bake.node` (bake.md §2), which makes the parent stored, and then adds the child with DATA's `cmd:node.create`. The child is
then authored data and needs no override. Removing a generated node is also not an override: it is expressed by the generator
(SYN) or by a stored-tree removal after baking. Recorded in `_interfaces.md`, Contract issue 5.

## 5. Edit spaces and anchors

### type:EditSpace — The five spaces

- **Owner:** EDIT

```rust
/// The space an edit was made in. A discriminant: the payload of an anchor carries the values.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum EditSpace {
    Pixel,      // raster of one binding view and frame
    Surface,    // (part, u, v) of a node's geometry
    BoneLocal,  // rest frame of one bone (RIG)
    Object,     // node-local frame of a node (contracts §7.2)
    World,      // world frame of a scene object placement (contracts §7.2)
}
```

### type:EditAnchor — Where an entry is attached

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum EditAnchor {
    /// Space: Pixel. The binding's render of frame `frame`, valid while `frame` lies in the inclusive `RenderBinding::frame_range`
    /// of the binding (`err:override.frame_out_of_range` otherwise; §6.2).
    Pixel { binding: Id<RenderBinding>, frame: u32 },
    /// Space: Surface. `node` is a derived id for generated nodes (contracts §6.3) or an authored id.
    /// `u` and `v` are the surface parameters of `part` (GEO `SurfaceParam`), finite, in [0, 1].
    Surface { node: Id<Node>, part: PartId, u: f64, v: f64 },
    /// Space: BoneLocal. The bone of the asset's skeleton (RIG `BoneId`).
    Bone { asset: Id<Asset>, bone: BoneId },
    /// Space: Object. Derived id (generated node) or authored id (stored node).
    Object { node: Id<Node> },
    /// Space: World. The scene object placement (ENV).
    World { scene_object: Id<SceneObject> },
}

impl EditAnchor {
    pub fn space(&self) -> EditSpace;
}
```

`part` is the `PartId` of the part in the node's mesh (GEO). For a generated node, the part's identity follows its part key
and the lineage rule of `reconciliation.md` section 2.2; the `PartId` is read from one row of `qry:generator.parts` (`synthesis/generated-parts.md` section 1 and REQ-SYN-040): the Surface anchor of a
generated node takes `node` and `part` from `surfaces[k].part` of that row, and `AnchorRecord::raw` from `surfaces[k].raw`. An
anchor whose `part` names no part of the node is refused with `err:override.anchor_unresolved`.

Canonical form: `u` and `v` are stored with `-0.0` replaced by `+0.0`. Two surface anchors are the same iff their
node, part and bit patterns of `u` and `v` are equal. No anchor stores a position in any space; positions are always
derived from the anchor and the current effective tree.

## 6. Compatibility

### 6.1 Limits (numeric)

| Constant | Value | Meaning | Enforced by | Error |
|---|---|---|---|---|
| `MAX_LAYERS_PER_DOCUMENT` | 256 | override layers in one document | `override.layer_create` | `err:override.limit_exceeded` (`limit` = `layers`) |
| `MAX_ENTRIES_PER_LAYER` | 4,096 | entries in one layer | `override.entry_add` | `err:override.limit_exceeded` (`limit` = `entries`) |
| `MAX_ENTRIES_PER_DOCUMENT` | 16,384 | entries in all layers | `override.entry_add`, `override.pixel_paint` | `err:override.limit_exceeded` (`limit` = `document_entries`) |
| `MAX_GEOMETRY_OFFSETS_PER_NODE` | 256 | active geometry entries whose anchor node is the same | `override.entry_add` | `err:override.limit_exceeded` (`limit` = `geometry_per_node`) |
| `MAX_SURFACE_REGIONS_PER_NODE` | 1,024 | surface entries with the same anchor node | `override.entry_add` | `err:override.limit_exceeded` (`limit` = `surface_per_node`) |
| `MAX_PIXEL_EDITS_PER_LAYER` | 1,024 | pixel entries in one layer | `override.pixel_paint` | `err:override.limit_exceeded` (`limit` = `pixel_per_layer`) |
| `MAX_PIXEL_TILES_PER_EDIT` | 4,096 | RAS tiles in one `PixelEdit::pixels` | `override.pixel_paint` | `err:override.limit_exceeded` (`limit` = `pixel_tiles`) |
| `GEOMETRY_RADIUS_MAX_M` | 64.0 | metres | validation | `err:override.radius_out_of_range` |
| `DELTA_MAX_M` | 16.0 | metres per component | validation | `err:override.delta_out_of_range` |
| `SCALE_DELTA_MAX` | 16.0 | dimensionless | validation | `err:override.transform_invalid` (`reason` = `scale_too_large`) |
| `MIN_SCALE` | 1e-8 (GEO limit, data-model/limits.md) | dimensionless; a scale component below it, or any negative component, is refused | validation | `err:override.transform_invalid` (`reason` = `scale_too_small` or `scale_not_positive`) |
| `GEO_EPS_UNIT` | 1e-12 (GEO, `geometry/tolerances.md`; EDIT defines no second name) | `abs(norm - 1)`, `norm = sqrt(x²+y²+z²+w²)` | validation | `err:override.transform_invalid` (`reason` = `quaternion_not_unit`) |
| `MAX_MESH_VERTICES` | 1,048,576 (GEO, `geometry/mesh3.md`) | vertices per mesh; bounds the cost of tier-2 geometry (precedence.md §3.4) | GEO mesh validation | GEO's code |
| `SURFACE_MIN_WIDTH` | 1e-6 | `u1 - u0` and `v1 - v0` | validation | `err:override.surface_invalid` |
| `SHADING_BIAS_MAX` | 2 | `abs(ShadingBias)` | validation | `err:override.surface_invalid` |
| `MAX_CANDIDATES_PER_CONFLICT` | 8 | candidate anchors | reconciliation | not an error; the list is truncated in the order of reconciliation.md §3 |
| `REPROJECT_STRETCH_MAX` | 2.0 | ratio of new to old surface extent before `SurfaceStretched` | reconciliation | not an error |
| `REPROJECT_STRETCH_MIN` | 0.5 | same, lower bound | reconciliation | not an error |

**Limits table.** The constants of this section under the names that the formal blocks cite; each row states a value given above.

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.edit_layers_max` | `256` | override layers in one document (`MAX_LAYERS_PER_DOCUMENT`) | `REQ-EDIT-001` |
| `limit.edit_entries_max` | `16384` | entries in all layers of one document (`MAX_ENTRIES_PER_DOCUMENT`) | `REQ-EDIT-001` |
| `limit.edit_scale_delta_max` | `16.0` | dimensionless (`SCALE_DELTA_MAX`) | `REQ-EDIT-007` |

The 4,096-entry layer limit gives at most 16,384 entries in a document (4 full layers); the document limit is the
binding one. There is no conflict limit: at most one conflict exists per entry (INV-EDIT-006), so the document limit bounds the
conflicts too (ADR-0518), and a merge that would exceed it is refused (merge.md §2, rule 8). Limits are checked before the entry is inserted. A rejected command changes nothing (contracts §4).

### 6.2 Payload and anchor compatibility

| Payload | Compatible `EditSpace` (anchor) | Host (`OverrideHost`) | Additional requirement |
|---|---|---|---|
| `Geometry` | Surface | Asset | the anchor node holds a `Geometry::Mesh` (GEO component.md); a `Shape` or `Planar` geometry gives `err:override.requires_mesh` |
| `Transform` | Object, BoneLocal, World | Asset (Object, BoneLocal) or SceneObject (World) | Object and BoneLocal require host Asset; World requires host SceneObject. Object transform entries are baked by `bake.layer`; BoneLocal and World ones are not (bake.md §4, ADR-0515) |
| `Surface` | Surface | Asset | the part exists and has a surface (`err:geometry.surface_invalid` of GEO otherwise) |
| `Pixel` | Pixel | Binding | `frame` lies in `RenderBinding::frame_range` `[first, last]`, inclusive (`err:override.frame_out_of_range`). This is the one definition of pixel frame validity: `pixel_paint`, `bake.raster_detach`, the Pixel rule of reconciliation.md §2 and the `FrameRemoved` kind all use it, and `ViewState` carries `frame_range` (reconciliation.md §1). A pixel entry outside the range is never Active. |

`err:override.anchor_incompatible` is returned for any pair not in the table.

**Host identity (ADR-0519).** Kind compatibility is not enough: the entry must belong to the host of its layer. `override.entry_add`,
`override.entry_set` and `override.pixel_paint` check it after the table and before resolution:

| Host | The anchor must name | Refusal |
|---|---|---|
| `Asset(a)` | Object and Surface: a node that is a key of `base_tree(a).nodes`. The asset of such an anchor is the host: no other asset is searched, and node ids are unique in the project (rulings-r1 R3.6). Bone: `asset == a` | an absent node: `err:override.anchor_unresolved`; a Bone `asset` other than `a`: `err:override.host_mismatch` |
| `Binding(b)` | Pixel: `binding == b` (for `pixel_paint`, the `binding` argument equals `b`) | `err:override.host_mismatch` |
| `SceneObject(s)` | World: `scene_object == s` | `err:override.host_mismatch` |

`host_mismatch` has the details `layer` and `host`. `entry_add`, `entry_set` and `pixel_paint` on a layer whose host no longer exists are refused with
`err:override.target_not_found`; renaming, enabling, `entry_remove` and `layer_delete` still work. A host that is later deleted makes the layer an orphan, which is
valid and whose entries reconciliation parks (reconciliation.md §2, §8).

## 7. Conflicts and resolutions

### type:Conflict — A reconciliation finding that needs a decision

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct Conflict {
    pub id: Id<Conflict>,
    /// The entry the conflict concerns. Unique: at most one conflict per (layer, entry) (INV-EDIT-006).
    pub layer: Id<OverrideLayer>,
    pub entry: OverrideEntryKey,
    pub kind: ConflictKind,
    /// The anchor the entry had when it was last reconciled successfully.
    pub old_anchor: EditAnchor,
    /// Up to MAX_CANDIDATES_PER_CONFLICT anchors in the order of reconciliation.md §3. May be empty.
    pub candidates: Vec<EditAnchor>,
    pub preview: ConflictPreview,
    /// The payload as it last applied to the effective tree: written at the transition from Active to Parked and not
    /// rewritten while parked (reconciliation.md §4.2). Read by `conflict.bake` (bake.md §5).
    pub last_good: Option<OverridePayload>,
    /// Set by `conflict.keep`. An acknowledged conflict still blocks `bake.layer` until it is closed, unless its kind
    /// is `SurfaceStretched`, which never blocks a bake (bake.md §4).
    pub acknowledged: bool,
}
```

`Conflict::layer` and `Conflict::entry` are references to the entry the conflict concerns, not copies of its data: the entry
owns its payload, anchor and record, and the conflict owns only the outcome (DEF-EDIT-R1-030). The pair is the identity of
the conflict's entry and is checked by INV-EDIT-006.

### type:ConflictKind — Kind of an unresolved reconciliation outcome

- **Owner:** EDIT

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum ConflictKind {
    /// The derived id or authored id of the anchor node is absent and no candidate exists (`candidates` empty).
    AnchorRemoved,
    /// The anchor node is absent, but nodes with the same semantic key exist under other ordinals (`candidates` non-empty).
    AnchorMoved,
    /// The surface part of a surface anchor no longer exists on the node.
    PartRemoved,
    /// The part still exists but its `SurfaceKind` (GEO surface.md) changed between Periodic and Patch.
    SurfaceKindChanged,
    /// The part still exists but its extent ratio is outside [REPROJECT_STRETCH_MIN, REPROJECT_STRETCH_MAX].
    /// Informational: the entry stays Active.
    SurfaceStretched,
    /// A geometry entry's node is no longer a mesh.
    NoGeometry,
    /// `view_hash(binding)` changed: the view, camera, projection, sprite id, sprite colour mode or render source
    /// identity (ADR-0512 §2). Pixel entries of that binding park, and no other kind is used for these changes.
    ViewChanged,
    /// The frame of a pixel entry is outside the binding's `frame_range` `[first, last]` after the change (a narrowed range, or a binding
    /// whose range no longer contains the frame). A sprite frame count change alone does not raise it while the range is unchanged.
    FrameRemoved,
    /// The render binding of a pixel entry no longer exists.
    BindingRemoved,
    /// The bone of a bone anchor no longer exists in the asset's skeleton.
    BoneRemoved,
    /// The scene object of a world anchor no longer exists.
    SceneObjectRemoved,
    /// A surface attribute references a ramp that no longer exists in the art direction.
    RampMissing,
    /// A surface attribute references a material that no longer exists in the library.
    MaterialMissing,
}
```

### type:ConflictPreview — Preview of a conflict

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct ConflictPreview {
    /// Object-space position of the old anchor in the previous effective tree, when it had one.
    pub old_position_m: Option<Vec3>,
    /// World-space positions of `candidates`, in the same order. Same length as `candidates`.
    pub candidate_positions_m: Vec<Vec3>,
    /// Pixel rectangle in the binding view that the entry affects, when the entry is a pixel or view-bound edit.
    pub affected_rect: Option<RasterRect>,
    /// Content hash of the render request that shows the entry's old and new state (REN, thumbnails by hash).
    pub render_hash: ContentHash,
}
```

### type:ConflictResolution — Resolution of a conflict

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum ConflictResolution {
    /// Acknowledge a parked conflict (sets `acknowledged`; the entry stays parked). On `ViewChanged` it re-stamps the view
    /// and activates the entry. On `SurfaceStretched` it closes the conflict and re-baselines the extent (ADR-0511).
    Keep,
    /// Move the entry to one candidate. The entry becomes Active when the candidate is valid.
    Reanchor { candidate: EditAnchor },
    /// Remove the entry. Its data stays in history (undo restores it).
    Discard,
    /// Materialize the entry into authored data (bake.md §5, ADR-0514). Refused for kinds whose anchor cannot be baked.
    Bake,
}
```

### 7.1 Kinds and resolutions

| Kind | Entry state after reconciliation | `Keep` | `Reanchor` | `Discard` | `Bake` |
|---|---|---|---|---|---|
| `AnchorRemoved` | Parked | allowed | refused (no candidates) | allowed | refused (`err:conflict.not_bakeable`) |
| `AnchorMoved` | Parked | allowed | allowed with a candidate (reconciliation.md §3) | allowed | refused |
| `PartRemoved` | Parked | allowed | allowed with a candidate on the same node (reconciliation.md §3.1) | allowed | refused |
| `SurfaceKindChanged` | Parked | allowed | allowed with a candidate on the same node (reconciliation.md §3.1) | allowed | allowed for Geometry payloads when the node still has a mesh and no other Geometry or Transform entry names the node (bake.md §5) |
| `SurfaceStretched` | Active | allowed (closes it and re-baselines the extent, reconciliation.md §5) | refused | allowed | refused (a stretch conflict never blocks `bake.layer`, bake.md §4) |
| `NoGeometry` | Parked | allowed | refused | allowed | refused |
| `BindingRemoved` | Parked | allowed | refused (no candidates) | allowed | refused |
| `ViewChanged` | Parked | allowed (re-baselines the view; refused when a covered pixel lies outside the new view, `err:override.pixel_outside_view`) | refused | allowed | refused (pixel content is materialized only by `bake.raster_detach`, bake.md §6) |
| `FrameRemoved` | Parked | allowed | allowed with a candidate frame of the same binding (reconciliation.md §3.1) | allowed | refused |
| `BoneRemoved` | Parked | allowed | allowed with a candidate bone (reconciliation.md §3.1) | allowed | refused |
| `SceneObjectRemoved` | Parked | allowed | allowed with a candidate placement (reconciliation.md §3.1) | allowed | refused |
| `RampMissing` | Parked | allowed | refused: the payload is wrong, not the anchor; the author corrects it with `cmd:override.entry_set` | allowed | refused |
| `MaterialMissing` | Parked | allowed | refused: the payload is wrong, not the anchor; the author corrects it with `cmd:override.entry_set` | allowed | refused |

A candidate for `Reanchor` is valid only if it is in `candidates` of the conflict and still resolves in the current
effective tree (`err:conflict.candidate_invalid`). `Reanchor` applies the same compatibility rule of §6.2. The candidate
lists of the kinds that allow `Reanchor` are generated by reconciliation.md §3.1 and are stored with the conflict.

## 8. Behavioural types

### type:BakeRequest — Materialization request

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum BakeRequest {
    /// Materialize one generated node, its generated ancestors and its generated subtree (bake.md §2).
    Node { asset: Id<Asset>, node: Id<Node> },
    /// Materialize every generated node of one generator instance across the document (bake.md §3).
    Instance { instance: Id<GeneratorInstance> },
    /// Flatten one override layer into authored data where possible (bake.md §4).
    Layer { layer: Id<OverrideLayer> },
    /// Copy the rendered pixels of one binding frame into a plain raster layer and detach it (bake.md §6). Destructive.
    RasterDetach { binding: Id<RenderBinding>, frame: u32, confirm_lose: u32 },
}
```

### type:OverrideEntryInput — Payload of `override.entry_add`

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct OverrideEntryInput {
    pub anchor: EditAnchor,
    pub payload: OverridePayload,
}
```

Pixel entries are not added through `entry_add`; they are written only by `override.pixel_paint` (overrides-commands.md §2), which enforces INV-EDIT-003.

## 9. Derived identities

### 9.1 Hash inputs

- `EffectiveHash`: BLAKE3-256 (`blake3::hash`, not derive-key mode, ADR-0103) of the canonical encoding (DATA serialization.md)
  of the node ids, geometry, transforms (as GEO `Affine3` for each effective node, precedence.md §3.1), generator
  attributes, surface maps and frame deltas of the effective asset. The provenance variant of a node is excluded, so that
  a bake (which changes provenance only) keeps the hash (bake.md §2.3). Equal inputs give equal hashes (INV-EDIT-008).
- `view_hash(binding)`: BLAKE3-256 over the canonical encoding of the binding's `ViewSpec`, `Camera`, `Projection`, the
  sprite id, the sprite's colour mode, and the identity of `RenderSource`: for `RenderSource::Asset`, the asset id, the
  pose content hash and the clip id (`Option`); for `RenderSource::Scene`, the scene id and the band selection
  (`BandSelectionSet`: `All`, or `One` with its band). The clock time of `RenderSource` is never part of it (a change of
  clip time or of scene time leaves it unchanged; `pipeline.md` section 2 and `camera.md` section 5.3). It changes
  whenever any of those inputs change, and nothing else changes it. Neither the frame range nor the sprite's frame count is part of it (ADR-0512 §2): a
  frame range change is a `FrameRemoved` outcome, not a view change. The palette is not part of it: palette reorders are handled
  by the index remap (ADR-0512 §4), and a palette entry change never moves an index.
- `BaseHash`: BLAKE3-256 (`blake3::hash`) of the canonical encoding of the `BaseTree` of an asset (precedence.md §3.1). It reads no entry, so it is
  defined when entries are unresolved, and it is the reconciliation input hash (reconciliation.md §1).
- `reconcile_key(input)`: BLAKE3-256 of the canonical encoding of the `ReconcileInput` (reconciliation.md §1), of which `BaseHash` is the asset
  part. Equal keys give equal outcomes (INV-EDIT-007).
- `override_hash(binding)`: BLAKE3-256 over the canonical encodings of the Active pixel entries of the binding, in
  layer key order then entry key order. The derived store uses it in the render request hash (REN).
- `layer_hash(layer)`: canonical encoding of one layer, used by history and by the derived cache of bake plans.

### 9.2 Dependency data (not stored)

`qry:override.dependencies` derives, per entry, a set of `Dependency` values (precedence.md §7). Nothing is stored
for dependencies; they are recomputed from the anchor, the payload and the current effective tree, so they cannot go
stale.

## 10. Errors

Error codes are in `errors.md`. Every command returns a typed `EditError` whose variants map one-to-one onto those codes
(contracts §16). Errors are values; the core never panics on reachable input.
