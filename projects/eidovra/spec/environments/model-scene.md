# Scene model: scenes, objects, placements, overrides

Owner: ENV. Decisions: ADR-0700 (scene as a document value), ADR-0701 (scatter members are derived, only edits are stored),
ADR-0706 (parallax offsets are whole pixels). Contract basis: contracts §3 (state layers), §6 (identity), §7 (units and
spaces), §9.2 (ENV types). Document composition is DATA's `Document::scenes` (project-document.md §2).

## 1. Purpose and placement in the model

A **scene** is a document value that places continuously positioned objects in world space (contracts §7.2: +X east,
+Y up, +Z toward the viewer, ground plane XZ at Y = 0). A scene is not a container of renders and not a layer stack:
its content is a set of placements, a terrain, biomes, scatter rules, environment parameters and a depth partition.
Anything visible in a scene is one of:

| Kind of visible content | Where it is stored | Stored as |
|---|---|---|
| Authored placement of an asset (same or other document of the project) | `Scene::objects` | `SceneObject` with `ObjectContent::Asset` |
| Authored placement of a generated object (same document) | `Scene::objects` | `SceneObject` with `ObjectContent::Generated` |
| Point or spot light (rulings-r1 R9.1, ADR-0717) | `Scene::objects` | `SceneObject` with `SceneObjectKind::Light` (no geometry, never gathered by a render source) |
| Scatter member (tree, bush, grass, rock, flower) | derived store only | `ScatterPlacement` (`scatter.md` `type:ScatterPlacement`) |
| Manual edit to a scatter member | `Scene::overrides` | `ObjectOverride` keyed by the member's `DerivationKey` (§3, member keys) |
| Terrain heights and layers | `Scene::terrains` | `Terrain` (`model-terrain-biome.md` §2) |
| Water body, geological formation, fog slab, particle emitter | `Scene::objects` | `SceneObject` with `ObjectContent::Generated` whose instance plan is a GRM kind |

Scatter members are never stored as `SceneObject` values. This is the same rule as ADR-0206 for generated asset
nodes: a stored value must not depend on generator output, so that a generator edit never makes a project invalid.

## 2. Coordinates and units used by ENV

| Quantity | Unit and representation | Source |
|---|---|---|
| World position, footprint, height | metre, `f64` (`Vec3`, `Vec2`, `Aabb2`, `Aabb3`) | contracts §7.1; GEO |
| Object placement | `Transform` (GEO): translation (metre), rotation (unit `Quat`), scale (`Vec3`, dimensionless, may be negative) | GEO `Transform` |
| Yaw about world +Y | angle in radians, `f64`, in `[0, 2π)` | contracts §7.1 |
| Time in a placement | `TimeUs(i64)` | ANI |
| Canonical pixel | `pixels_per_metre` of the effective `ArtDirection`, default 16.0 | contracts §7.1; ART |
| Tile index | `TileIndex { ix: i32, iz: i32 }` in tile units (`incremental.md` §2) | ENV |

Rotations of scene objects are restricted to yaw by validation (`REQ-ENV-006`): the `Quat` must equal
`Quat::from_axis_angle(Vec3::Y, yaw)` within `1e-12`, or the object is rejected. Pitch and roll on scene objects are
not supported in v1, because a 2.5D scene has one ground plane and the projection (REN, ADR-0410) does not show them.
Assets keep their own full rotations inside their node trees; only the placement is yaw-only.

## 3. Data structures

### type:Scene

- **Owner:** ENV

```rust
/// One scene of a document (`Document::scenes`). Entity prefix `scn` (prefixes.md).
pub struct Scene {
    pub id: Id<Scene>,                                  // prefix scn
    pub name: EnvName,                                  // `type:EnvName`
    /// World footprint in metres, XZ plane. `min <= max` componentwise. Size per side in
    /// [MIN_SCENE_EXTENT_M, MAX_SCENE_EXTENT_M] (limits.md).
    pub extent: Aabb2,
    /// Root seed of every scatter and scene stream of this scene (contracts §12). Explicit data; never derived
    /// from time or from a counter.
    pub seed: Seed,
    /// Terrains of the scene. Length 0 or 1 in v1 (`MAX_TERRAINS_PER_SCENE`, ADR-0704).
    pub terrains: OrdMap<Id<Terrain>, Terrain>,
    /// Biomes, at most `MAX_BIOMES_PER_SCENE`.
    pub biomes: OrdMap<Id<Biome>, Biome>,
    /// Scatter rules, at most `MAX_SCATTER_RULES_PER_SCENE`.
    pub scatter_rules: OrdMap<Id<ScatterRule>, ScatterRule>,
    /// Authored objects (placements, generated objects, water, formations, fog, emitters, interactive objects).
    pub objects: OrdMap<Id<SceneObject>, SceneObject>,
    /// The list order of the authored objects; lower index draws first (ADR-0716).
    /// A permutation of the keys of `objects` (INV-ENV-012). Changed only by `scene.object_add` (append),
    /// `scene.object_delete`, `scene.object_duplicate` (append) and `scene.object_move`.
    pub object_order: Vec<Id<SceneObject>>,
    /// Manual edits of scatter members, keyed by the member's `DerivationKey` (member keys, §3.x). The key's root is
    /// `DerivationRoot::ScatterRule` (rulings-r1 R3.2; DATA row R36). Ordered by DATA's `Ord` of `DerivationKey`.
    pub overrides: OrdMap<DerivationKey, ObjectOverride>,
    pub climate: Climate,                               // model-terrain-biome.md §1
    pub atmosphere: SceneAtmosphere,                    // `type:SceneAtmosphere`
    pub layers: LayerPartition,                         // depth-render.md §1
    pub chunking: ChunkConfig,                          // incremental.md §1
    pub lod: LodPolicy,                                 // spatial-lod.md §2
    pub wind: Vec<WindZone>,                            // interaction-physics.md §2, at most MAX_WIND_ZONES
    // WG-6849 addition (ADR-1513, ledger-WG-6849-scene Q-ENV-1; the other fields of that row are not declared yet).
    pub timeline: Option<SceneTimeline>,                // scene-playback.md §2; `None` until `cmd:scene.timeline_set`, omitted from the canonical encoding when `None`
}
```

Field rules:

- `objects`, `overrides`, `scatter_rules`, `biomes` and `terrains` are ordered maps (ADR-0009). Iteration order is the
  key order of their `Id` (`Id` orders by `raw`, identity.md §1).
- Lights are not a field of `Scene`. A light is a `SceneObject` of kind `SceneObjectKind::Light` (§3.x, ADR-0717),
  so it is placed, selected, saved and undone like any other scene object (rulings-r1 R9.1). The key light is
  `ArtDirection.light` (ADR-0417) and is not a scene object.
- `object_order` is the draw order of authored objects: the tie-break for exact depth ties between authored objects
  (depth-render §2, spatial-lod §5.2). Objects of one band are drawn in this order. Instance sets keep `ObjectKey` order
  (spatial-lod §5.1), which does not depend on `object_order`. Light objects are in `object_order` like any object and are never
  drawn. Scatter members are not in `object_order`: they are ordered by member key within their band, and an exact tie between a
  member and an authored object, or between two members, is decided by the winner rule on the keys (spatial-lod §5.2).
- The `seed` is a required field with no default. A scene created without a seed is an error at decode.

### type:EnvName

- **Owner:** ENV

```rust
/// Name of a scene, terrain, biome, scatter rule or scene object. Validated by the DATA name grammar
/// (project-document.md §4, `NameError`) with a maximum of 64 UTF-8 bytes. Stored normalized (Unicode NFC),
/// never silently changed.
pub struct EnvName(SmolStr);

impl EnvName {
    pub fn new(text: &str) -> Result<EnvName, NameError>;
    pub fn as_str(&self) -> &str;
}
```

Two scene objects may share a name; two biomes, two terrains or two scatter rules of one scene may not
(`err:biome.name_taken`, `err:scatter.name_taken`; the terrain uses the scene's name check `err:scene.name_taken`).

### type:SceneObject

- **Owner:** ENV

```rust
/// A stored, authored placement. Prefix `sob`. Components are not identified entities (DATA ADR-0203): the
/// collision and interaction data are fields of this value.
pub struct SceneObject {
    pub id: Id<SceneObject>,                    // prefix sob
    pub name: EnvName,
    pub kind: SceneObjectKind,                  // §3.x; a placement (`ObjectContent`) or a light
    /// Placement in world space. `translation` is the anchor point; `rotation` is yaw-only (§2); `scale` is
    /// dimensionless per axis, each component non-zero, finite.
    pub transform: Transform,                   // GEO
    /// If true, the effective height is `terrain_height(x, z) + ground_offset_m` (see "Effective height of a ground-snapped object") when the scene has a
    /// terrain whose footprint contains `(x, z)`. Otherwise the effective height is `transform.translation.y`.
    pub ground_snap: bool,
    pub ground_offset_m: f64,                   // metre, in [-MAX_GROUND_OFFSET_M, MAX_GROUND_OFFSET_M] (err:scene.ground_offset_invalid)
    /// Seed of this instance: selects variants of a `Member` (`scatter.md` §1 (`type:ScatterRule`), drives generated
    /// content for `ObjectContent::Generated`, and seeds the instance's animation phase. Explicit data.
    pub seed: Seed,
    pub visible: bool,                          // false hides the object in every output (not in edit views)
    /// Depth band selector. `None` assigns the band by depth (depth-render.md §2). `Some` assigns the band by
    /// name in `Scene::layers`, which must exist (`err:scene.band_not_found`).
    pub band_override: Option<SmolStr>,
    /// Collision shape of the object in its object space, a PHY value. `None` = no collision.
    pub collider: Option<Collider>,             // PHY
    /// Interaction spec (interaction-physics.md §1). `None` for static objects.
    pub interactive: Option<InteractiveSpec>,
}
```

Invariants of `SceneObject` are INV-ENV-010 and INV-ENV-011. Validation (REQ-ENV-004) runs on every command that
writes an object.

### Effective height of a ground-snapped object

```text
effective_height(obj, scene):
    if obj.ground_snap and scene.terrains is non-empty and terrain_height(t, grid, (x, z)) is Some(h):
        return h + obj.ground_offset_m            // h from model-terrain-biome §2.1, evaluated at query time
    else:
        return obj.transform.translation.y        // stored value
```

The effective height is a pure function of the terrain and the object, evaluated when instance sets and spatial cells are
built (`spatial-lod.md` §1.1). It is not stored. A snapped object outside the footprint, or after `terrain.delete`, uses
its stored `translation.y`: the value written by its last `scene.object_add` or `scene.object_update`, and it is reported
with `grounded = false` by `qry:scene.inspect_object`. The stored value of a snapped object is not rewritten by terrain
commands, so terrain changes are classified by their effect on instance sets (incremental §5, classes A and D).

### type:ObjectContent

- **Owner:** ENV

```rust
/// What a placement shows. Every variant names a value that exists in the same document, or an asset of the same
/// project (R17).
pub enum ObjectContent {
    /// An authored asset (DATA `Asset`). Scope: the project (any document). Deleting the asset is refused while a
    /// placement names it (DATA row R17). The clip is DATA row R28 (`Nullify`).
    Asset { asset: AssetRef, clip: Option<Id<Clip>>, time: TimeUs },
    /// A generator instance of the same document (SYN). The instance's plan determines the kind: an asset-like
    /// synthesis (creature, tree), a grammar output (water body, terrain formation, fog slab, particles) or a
    /// fauna plan. ENV never evaluates the generator; it reads the instance's output through SYN queries.
    /// The reference is DATA row R27 (`Reject`).
    Generated { instance: Id<GeneratorInstance> },
}

/// Project-scoped asset reference. `asset` is resolved through the derived `AssetLocator` of the project
/// (`data-model/project-document.md`, rebuilt on demand, ADR-0210).
pub struct AssetRef {
    pub project: Id<Project>,                   // DATA
    pub asset: Id<Asset>,                       // DATA
}
```

The `AssetLocator` lookup gives the document that holds the asset. A placement whose asset is not located is a
dangling reference and is rejected at decode (`err:validate.reference_dangling`, DATA).

### 3.x Scene object kinds and lights

```rust
/// What a stored scene object is. Prefix-free: the object's identity is its `Id<SceneObject>`.
pub enum SceneObjectKind {
    /// A placement of content: an authored asset or a generator instance (`ObjectContent`). Variant index 0.
    Placement(ObjectContent),
    /// A point or spot light (rulings-r1 R9.1, ADR-0717). Variant index 1. Carries no geometry: it has no bounds,
    /// is listed in no spatial cell, is never gathered by a render source, and never creates an instance set.
    Light(LightSpec),
}

/// Parameters of an additional light object. Values are stored and validated; the canonical renderer shades with the
/// key light only (ADR-0417), so these values drive the viewport overlay and no canonical pixel.
pub struct LightSpec {
    pub kind: LightKind,
    /// Dimensionless, finite, in [0.0, 100.0]. Default 1.0.
    pub intensity: f64,
    /// Influence radius in metres, finite, in (0.0, 1000.0]. Default 10.0.
    pub range_m: f64,
}

pub enum LightKind {
    /// Radiates in all directions from the object's translation.
    Point,
    /// Radiates inside a cone around the object's local −Y axis (rotation is yaw-only, so the axis is world −Y).
    /// `half_angle_rad` finite, in (0.0, π/2]. Default π/4.
    Spot { half_angle_rad: f64 },
}
```

The light's placement is the `transform` of its `SceneObject`, validated like any placement (REQ-ENV-006). A light has
no `collider`, `interactive`, `band_override` or `ground_snap` effect: those fields are accepted but ignored by every
output. `ScatterRule` cannot name a light. The number of light objects per scene is at most `MAX_SCENE_LIGHTS` (limits.md
§1; `err:scene.limit_exceeded`), and each `LightSpec` field is checked by `err:scene.light_invalid`.
`SelectionScope::AllLights` (UI, ADR-0138) selects the objects of this kind in the active scene.

### 3.x Member keys (scatter key withdrawn)

The former scatter key is withdrawn in favour of `DerivationKey` with a scatter-rule root (rulings-r1 R3.2; ADR-0713). Stable
identity of one scatter member: a `DerivationKey` (DATA, contracts §6.3) with

- `root = DerivationRoot::ScatterRule(rule)`,
- `node_path = []`,
- `semantic_key` = `tile.{ix}.{iz}`, the tile indices in decimal with `-` for a negative index (the grammar of DATA's
  `SemanticKey` must admit this text, DEF-DATA-R2-615),
- `ordinal = candidate`, the index of the member's candidate in the tile's candidate list (scatter.md §4.2), which
  depends only on the rule, the tile and the tile's own inputs. It does not depend on neighbouring tiles.

```rust
/// The member key of one candidate. Pure; the inverse of `member_tile`.
pub fn member_key(rule: Id<ScatterRule>, tile: TileIndex, candidate: u32) -> DerivationKey;
/// The rule, tile and candidate of a member key; `None` for a key whose root is not a scatter rule or whose
/// `semantic_key` is not `tile.{ix}.{iz}` with no `node_path`.
pub fn member_tile(key: &DerivationKey) -> Option<(Id<ScatterRule>, TileIndex, u32)>;
```

Member keys are never stored as `SceneObject` values. Ordered lists of member keys use DATA's `Ord` of `DerivationKey`;
ENV never relies on a numeric order of tiles inside a key, and sorts members by candidate index within a tile (scatter.md §7).

### type:ObjectKey

- **Owner:** ENV

```rust
/// Identity of any placed object of a scene.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum ObjectKey {
    Authored(Id<SceneObject>),
    Scatter(DerivationKey),                     // a member key (§3.x)
}
```

`ObjectKey` orders `Authored` before `Scatter`, then by the inner key in DATA's order of `DerivationKey`. The canonical
encoding of a member key is DATA's encoding of `DerivationKey` (contracts §6.3). The scatter identity is therefore fixed
by its inputs.

Derived id (ADR-0701, ADR-0713): the scatter member's identity used by external consumers is DATA's derived-id construction
of contracts §6.1 applied to its member key: the low 127 bits of `blake3::derive_key("eidovra.derived-id.v1",
canonical_encoding(DerivationKey))` with bit 127 set, an `Id<SceneObject>` of origin `derived`. ENV adds no construction of
its own (rulings-r1 R3.1, R3.2). The derived id is used only in MCP and CLI output, never in storage.

### type:ObjectOverride

- **Owner:** ENV

```rust
/// A manual edit of one scatter member. Each field is either `None` (the generated value is used) or `Some`
/// (the edit replaces the generated value). Fields are independent; no field is merged with another source.
pub struct ObjectOverride {
    pub transform: Option<Transform>,           // manual move, rotate or scale
    pub content: Option<ObjectContent>,         // replace the member's content: an asset (DATA row R35, asset scope R17) or a generator instance (row R35)
    pub seed: Option<Seed>,                     // re-roll the instance without changing its place
    /// `true` removes the member from every output (a "delete" edit). The member's key stays reserved, so the
    /// removal survives regeneration of the tile while the key still exists and the fingerprint matches.
    pub hidden: bool,
    /// The fingerprint of the member this edit was made on (scatter.md §6.1). Supplied by the caller, read from
    /// `qry:scatter.preview_tile`, and stored unchanged. An override applies only to a member with an equal
    /// fingerprint; otherwise it is an orphan (scatter.md §6.2, ADR-0708).
    pub fingerprint: MemberFingerprint,
}

```

### type:MemberFingerprint

- **Owner:** ENV

```rust
/// Identity of a scatter member's placement across regenerations (scatter.md §6.1): 16 bytes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct MemberFingerprint(pub [u8; 16]);
```

An override with all of `transform`, `content` and `seed` `None` and `hidden == false` is an error
(`err:scatter.override_empty`); clearing an override removes its entry from `overrides`. The orphan state is a pure
function of the stored override and the regenerated final set; it stores no timestamp and no counter.

### type:SceneAtmosphere

- **Owner:** ENV

```rust
/// Environment atmosphere of a scene. Haze is ART's `AtmosphericPerspective` (ART owns the ramp shift rule);
/// fog and particles are GRM kinds placed as objects. ENV defines no haze formula of its own (ADR-0705).
pub struct SceneAtmosphere {
    /// One haze setting per depth band, keyed by band name (`depth-render.md` §1). Bands without an entry use
    /// `Scene`-wide `default_haze`. Every key names a band of `Scene::layers` (INV-ENV-006).
    pub band_haze: OrdMap<SmolStr, AtmosphericPerspective>,   // ART; DATA row R31 (`haze_ramp`)
    pub default_haze: Option<AtmosphericPerspective>,         // ART; `None` = no haze
}
```

Fog volumes and particles are `SceneObject` values with `ObjectContent::Generated` naming a GRM atmosphere-slab or
particle-effect instance (flora-env 07 §3 and §1). Their extent is the instance's `GrmOutput::bounds`.

### type:InstanceSet

- **Owner:** ENV

```rust
/// Instances of one content value in one depth band, produced for the renderer and for export. The transforms
/// are ordered by `ObjectKey`. Used for large repeated vegetation (`spatial-lod.md` §5).
pub struct InstanceSet {
    pub content: ObjectContent,                 // the shared content; one asset or generated instance
    pub band: SmolStr,                          // depth band name
    pub keys: Arc<[ObjectKey]>,                 // ordered; len <= MAX_INSTANCES_PER_SET
    pub transforms: Arc<[Transform]>,           // parallel to keys; world space
}
```

Construction: `instance_sets(scene, art, finals, view, band)` is defined in `spatial-lod.md` §5.1 with its complete inputs (the
effective `ArtDirection`, the Final tile results of `spatial-lod.md` §1.3, the view and the band); `qry:scene.instance_sets` answers
it as `QueryOutcome` (queries.md). Its length bound is `MAX_INSTANCES_PER_SET = 65_536`. `Arc` is used for immutable bulk data (ADR-0009).

### Yaw placement helper

- **Owner:** ENV

```rust
/// Placement helper: builds a yaw-only `Transform` from position, yaw and uniform scale. Returns `Err` for
/// non-finite inputs and for scale outside [MIN_PLACEMENT_SCALE, MAX_PLACEMENT_SCALE].
pub fn yaw_transform(translation: Vec3, yaw_rad: f64, scale: f64) -> Result<Transform, EnvError>;
```

`yaw_transform` computes `rotation = (0, sin(yaw/2), 0, cos(yaw/2))` with the elementary `sin` and `cos` of contracts §10.3, then
normalizes it. `scale` is applied to all three axes, so the result has `scale = (s, s, s)`.

### Id remapping of scene values

- **Owner:** ENV

Duplication and import of scenes use `IdRemap` (DATA references.md §3) for `Id<SceneObject>`, `Id<Terrain>`,
`Id<Biome>` and `Id<ScatterRule>`. The remap is applied to `ObjectKey::Authored`, to the `rule` of each scatter member key
(§3.x) and to the keys of `Scene::overrides`. Overrides keyed by a member key whose rule is remapped are rewritten with the new rule
id. Tiles and candidates keep their indices because they depend on the scene only through the seed and the rule.

## 4. Scene lifecycle and state transitions

```text
absent --scene.create--> present(empty)
present --scene.object_add--> present(objects+1)
present --scene.object_update / object_delete / override_* / rule_* / terrain_* / biome_*--> present
present --scene.delete--> absent (refused by err:scene.in_use while an export profile names the scene, DATA R21)
```

Transitions are pure functions of `(Scene, command)`. No transition reads a tile result, a cache or a clock.

## 5. Scene-level invariants (summary; full list in `requirements-model.md`)

- INV-ENV-001: Every id in `objects`, `terrains`, `biomes`, `scatter_rules` and `overrides` is unique within the scene.
- INV-ENV-002: `extent` lies within `[MIN, MAX]` per side and is finite.
- INV-ENV-003: `Scene::seed` is present (no default).
- INV-ENV-004: Every light is a `SceneObject` of kind `SceneObjectKind::Light` with a valid `LightSpec`; the scene has at most `MAX_SCENE_LIGHTS` light objects.
- INV-ENV-006: Every key of `SceneAtmosphere::band_haze` names a band of `Scene::layers`.
- INV-ENV-012: `Scene::object_order` is a permutation of the keys of `Scene::objects`.

## 6. Derived content and the derived store

Derived ENV values are: scatter tile results (`scatter.md` §4.6), terrain samples (`model-terrain-biome.md` §6.2),
instance sets (`spatial-lod.md` §5.1) and visibility sets (`spatial-lod.md` §4.3). Each is a `DerivedKind` value (ARCH
incremental-computation.md §1) keyed by the canonical encoding of its inputs (§1.1 there). None is stored in
`project`. PER never encodes them.

## 7. Serialization

ENV types derive serde once (ADR-0202). Canonical postcard encoding writes fields in declaration order; ordered maps are
encoded in key order. `Scene` is part of the `Document` object (DATA serialization.md). A member key is encoded as
`DerivationKey` (contracts §6.3, variable length). Enum variants are encoded by declaration index (ADR-0202), so `ObjectContent` variants keep
their order: `Asset` is 0 and `Generated` is 1, and reordering is a major schema change. `SceneObjectKind` keeps
`Placement` at 0 and `Light` at 1; `LightKind` keeps `Point` at 0 and `Spot` at 1.

## 8. Anchor resolution for grammar vines

GRM's vine grammar (flora-env 04 §2.3) starts at `p_0`, a point in the object space of the vine. ENV resolves an
`AnchorSpec` in two steps, before the grammar runs, so the grammar holds no reference to the target output:

1. `resolve_anchor` gives the anchor in world space (below).
2. `anchor_in_vine_space(world, vine_transform)` gives `p_0 = vine_transform⁻¹ · world`, the value passed to the grammar.
   `vine_transform` is the `transform` of the vine's `SceneObject` (the placement, yaw-only, §2).

```rust
/// Resolves a grammar anchor against a target output placed at `target_transform`.
/// Returns `target_transform.apply(attachment + anchor.offset)`, where `attachment` is the attachment point of the first
/// part of `target.keys` whose key equals `anchor.key` and whose ordinal equals `anchor.ordinal` (flora-env 01 §5.2),
/// in the object space of the target output. `anchor.offset` is in metres, in that same object space.
/// Returns `Err(EnvError::AnchorNotFound)` when no part matches or the matching part has no attachment point.
pub fn resolve_anchor(anchor: &AnchorSpec, target: &GrmOutput, target_transform: &Transform)
    -> Result<Vec3, EnvError>;

/// The grammar's start point: the world anchor expressed in the vine's object space.
pub fn anchor_in_vine_space(world: Vec3, vine_transform: &Transform) -> Vec3;
```

Attachment point rule, one per `PartGeometry` kind (flora-env 01 §6), in the object space of the target output:

| `PartGeometry` kind | Attachment point |
|---|---|
| `Polyline { points, .. }` | `points[0]`; an empty list has none |
| `Point { position, .. }` | `position` |
| `Polygon`, `Ring3`, `Mesh`, `Heightfield`, `Particle`, `Box` | none: `AnchorNotFound` |

A non-finite result is not an ENV error: the vine grammar reports it as `err:grm.nonfinite_value` (flora-env 01 §10).
`AnchorNotFound` is not a stored error either: the generator that runs the vine reports it as `err:grm.anchor_unresolved`
(GRM error table, `synthesis/grammars/flora-env/01-common-model.md`, with the detail `{anchor_key}`), and no vine is
generated. The unmatched case (no part with the anchor's key and ordinal, or a matching part with no attachment point)
is specified by REQ-ENV-014 (AC-ENV-014.1, AC-ENV-014.2, TEST-ENV-110). The functions are pure and are called once per
vine member. Both frames are the object space of the vine and of the target output, which the grammar and ENV share
(raised to GRM as DEF-GRM-R2-610).
