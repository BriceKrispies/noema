# Depth, layer partition, parallax, lighting, atmosphere and composition

Owner: ENV. Decisions: ADR-0704 (depth bands are data, never a fixed layer count), ADR-0706 (parallax offsets are whole
pixels), ADR-0705 (haze and fog are ART and GRM values), ADR-0717 (lights are scene objects). Inputs: REN `Projection` depth
(contracts §7.3, projection.md), ART `LightConvention` (the key light), REN `RenderSource::Scene` (pipeline.md §2), ART `AtmosphericPerspective`
(art-direction model.md), EXP export driver (camera.md §3).

## 1. LayerPartition

### type:LayerPartition

- **Owner:** ENV

```rust
/// Partition of the scene's depth into bands. Each band is an exported layer when `exported` is true. The number of
/// bands is data: 1 to MAX_DEPTH_BANDS (256). No code path assumes a particular count.
pub struct LayerPartition {
    /// Bands in ascending depth order: `bands[0]` is the farthest. Ranges are contiguous and disjoint (§1.2).
    pub bands: Vec<DepthBand>,
}

pub struct DepthBand {
    /// Unique within the partition. 1 to 32 bytes of `[a-z0-9_]`, first byte `[a-z]`.
    pub name: SmolStr,
    pub role: BandRole,
    /// Half-open depth range `[min, max)` in projection depth metres (contracts §7.3). `min == None` only for the
    /// first band; `max == None` only for the last band. Interior bounds are finite and `min < max`.
    pub min: Option<f64>,
    pub max: Option<f64>,
    /// Parallax factor, in [0, 2] (§3). 1.0 = the band sits on the reference plane.
    pub parallax: f64,
    /// Whether EXP exports this band as its own layer (§5).
    pub exported: bool,
}

pub enum BandRole { Background, Midground, Foreground }
```

### 1.1 Assignment of objects to bands (exact)

```rust
/// Band of an object. An explicit `SceneObject::band_override` names the band; otherwise the band whose range
/// contains the object's depth. `d` is the projection depth of the centre of the object's world bounds.
pub fn assign_band(partition: &LayerPartition, obj: &SceneObject, bounds: &Aabb3,
                   projection: &ValidProjection) -> Result<usize, EnvError>;
```

Algorithm: if `band_override` is `Some(name)`, return the index of the band named `name`, or
`Err(EnvError::BandNotFound)`. Otherwise `d = projection.depth(bounds.centre())`, and return the index `i` such that
`min_i <= d < max_i` (a missing bound counts as unbounded). Bands tile the depth axis, so exactly one index matches.
A binary search over the ordered bounds is exact.

### 1.2 Validation of a partition

| Rule | Code |
|---|---|
| 1 to 256 bands | `err:scene.layer_invalid` |
| Names unique and valid (§1) | `err:scene.layer_invalid` |
| First band `min = None`; last band `max = None`; every other bound finite | `err:scene.layer_invalid` |
| Each band `min < max` when both are present | `err:scene.layer_invalid` |
| Contiguity: `bands[i].max == bands[i+1].min` (IEEE `f64` equality, so `-0.0` and `+0.0` are equal) | `err:scene.layer_gap` |
| `parallax` finite in [0, 2] | `err:scene.layer_invalid` |
| At least one exported band | `err:scene.layer_invalid` |

Contiguity by IEEE equality means that a band boundary is a single number, written once in the partition, so no depth
falls in a gap and none is in two bands.

### 1.3 Default partition

Three bands, the default partition that clients pass to `scene.create` when they have no partition of their own: `background`
(`min = None`, `max = -4.0`, `Background`, parallax 0.5), `midground` (`[-4.0, 4.0)`, `Midground`, parallax 1.0),
`foreground` (`min = 4.0`, `max = None`, `Foreground`, parallax 1.25). All three exported. The `-4.0` and `4.0` values
are metres of projection depth.

## 2. Ordering and occlusion

Objects are not sorted by ENV. Occlusion is REN's: the rasterizer keeps the front-most fragment by depth (contracts §7.3;
rasterization.md). ENV supplies, per band, the set of objects; the band order only sets the composition order of
exported layers (§5). Depth inside a band is never used for composition. An object that straddles a band boundary (its depth
bounds meet two bands) can be occluded across the boundary by the renderer in a single render but not by the composition of
separately rendered bands. Such an object makes the export `composition_exact = false` (ADR-0711, `export_plan`).

## 3. Parallax (ADR-0706)

A band with factor `p` is drawn with an integer pixel offset relative to the reference camera:

```text
cam_px     = (dx, dy)  in whole canonical pixels, computed by `camera_delta_px` (§3, ADR-0711)
offset(p)  = ( round_half_even((1 − p) · dx),  round_half_even((1 − p) · dy) )   // i32 pair
```

`round_half_even` is contracts §10.7. Offsets are applied by translating the band's projection origin by `offset`
(REN `SnapOrigins`, projection.md §6), so the rasterized pixels stay on the pixel grid and canonical output stays exact.
Factor `1.0` gives offset `(0, 0)`; factor `0.0` gives the full camera delta.

```rust
/// Integer camera delta of a view in canonical pixels. `reference` and `target` are camera targets in world metres (contracts §7.2);
/// `ppm` is `pixels_per_metre` of the effective ArtDirection and `zoom` the view zoom. World +X maps to raster +x and world +Y
/// maps to raster -y (contracts §7.3). Errors when a component is not finite or does not fit in `i32`, as `err:scene.camera_delta_invalid`
(`details.field` names the component: `reference`, `target`, `ppm` or `zoom` for a non-finite input, and `delta` for a result that does not fit in `i32`, no single input being at fault; `details.value` is the offending number).
pub fn camera_delta_px(reference: Vec3, target: Vec3, ppm: f64, zoom: f64) -> Result<(i32, i32), EnvError>;
```

The function uses `round_half_even` and returns `(round_half_even((target.x − reference.x) · ppm · zoom), round_half_even(−(target.y − reference.y) · ppm · zoom))`,
evaluated in `f64` in that order.

```noema env.parallax
def env.parallax_axis :: f64 -> i32 -> i32.
env.parallax_axis(P, D) := round_half_even((1.0 - P) * i32.to_f64(D)).

def env.parallax_offset :: depth_band -> pair(i32, i32) -> parallax_offset.
env.parallax_offset(Band, CamPx) :=
    ParallaxOffset(env.parallax_axis(parallax(Band), pair.first(CamPx)), env.parallax_axis(parallax(Band), pair.second(CamPx))).

def env.camera_delta_px :: vec3 -> vec3 -> f64 -> f64 -> result(pair(i32, i32), err).
env.camera_delta_px(Reference, Target, Ppm, Zoom) :=
    Dx is (vec3.x(Target) - vec3.x(Reference)) * Ppm * Zoom,
    Dy is (0.0 - (vec3.y(Target) - vec3.y(Reference))) * Ppm * Zoom,
    (   (\+ f64.finite(Dx)) or (\+ f64.finite(Dy)) -> Err(err:scene.camera_delta_invalid)
    ;   Rx is round_half_even(Dx),
        Ry is round_half_even(Dy),
        (   i32.fits(Rx) and i32.fits(Ry) -> Ok(Pair(Rx, Ry))
        ;   Err(err:scene.camera_delta_invalid) ) ).
```

The block states the parallax offset and `camera_delta_px` of section 3. `round_half_even` is contracts section 10 rule 7 (an `f64` to integer conversion, ties to the even integer), `(1.0 - P)` is an `f64` subtraction and the product with the exactly converted pixel delta is one `f64` multiplication, rounded once; the camera delta is `(target.x - reference.x) * ppm * zoom` and `-(target.y - reference.y) * ppm * zoom` evaluated left to right, the negation applied to the difference first. The offending component is named in `details.field` (`reference`, `target`, `ppm` or `zoom`) for a non-finite input; a result that does not fit in `i32` names the field `delta`. The block returns the code and leaves `details` open.

### type:ParallaxOffset

- **Owner:** ENV

```rust
pub struct ParallaxOffset { pub dx: i32, pub dy: i32 }
pub fn parallax_offset(band: &DepthBand, cam_px: (i32, i32)) -> ParallaxOffset;
```

Because `(1 − p)` is computed in `f64` and then rounded once, the offset is a pure function of `(p, cam_px)`. Test
`TEST-ENV-036` checks the offsets for every `p` in steps of `1/64` and for every `cam_px` in a grid of 41 × 41 values.

## 4. Lighting

The key light of a scene is `ArtDirection.light` (`LightConvention`, ART, ADR-0417); it is the only light the canonical
renderer shades and casts shadows with. Additional point and spot lights are scene objects of kind
`SceneObjectKind::Light` (model-scene §3.x, rulings-r1 R9.1, ADR-0717). Consequences:

- A light object carries its `LightSpec` and transform only. It has no bounds, it is never assigned a depth band, and
  no render source gathers it (rendering/pipeline.md §3). Light objects therefore never change a band, a parallax
  offset, an instance set or an export plan.
- A scene with no light objects is lit by the key light and the art direction's ambient rule (ART, `ShadingBands`).
- ENV defines no shadow and no light colour. The stored `intensity` and `range_m` are read by the viewport overlay only.
- A light object is deleted like any scene object (`scene.object_delete`, which has no refusal). No stored value names an
  authored object, so no referrer can exist and no DATA row is needed (R30 is withdrawn).

## 5. Atmosphere and composition

### 5.1 Haze per band

Each band may have an `AtmosphericPerspective` (`SceneAtmosphere::band_haze`, model-scene `type:SceneAtmosphere`), and the scene has a
`default_haze` for bands without an entry. The rule that turns view distance into a ramp shift is ART's (pixel-rules.md,
REQ-ART-013). ENV only selects the value per band. An export of one band uses that band's haze; the viewport uses the
same selection.

### 5.2 Fog, particles and water

- Fog volumes: `SceneObject` values with `ObjectContent::Generated` whose instance is a GRM atmosphere slab
  (flora-env 07 §3). The slab's bounds place it in a band like any object.
- Particles: `SceneObject` values with `ObjectContent::Generated` whose instance is a GRM particle effect
  (flora-env 07 §1). Their `PartGeometry::Particle` samples are GRM's output.
- Water bodies: `SceneObject` values with `ObjectContent::Generated` whose instance is a GRM water-body plan (flora-env
  05 §2). Their `ground_snap` is `false`. The water level of the terrain (`Terrain::water_level_m`) is an input of the
  plan, not a placement rule.
- Geological formations: `SceneObject` values with `ObjectContent::Generated` whose instance is a GRM terrain-formation
  plan (flora-env 05 §1). A formation is placed inside the extent by its declared `extent_m` square (GRM `TerrainFormationPlan` field, read as
  document data), at the object's transform, is culled and banded by its bounds, and never changes the scene terrain or any accepted set (ADR-0712).

### 5.3 Export composition

### type:BandSelection

- **Owner:** ENV

```rust
pub struct BandSelection {
    pub band: SmolStr,                          // a band of `Scene::layers` with `exported == true`
    pub parallax: ParallaxOffset,               // §3, relative to the reference camera
    pub haze: Option<AtmosphericPerspective>,   // §5.1
}

pub struct ExportPlan {
    /// One selection per exported band, in composition order (back to front = band index order).
    pub selections: Vec<BandSelection>,
    /// Objects whose depth bounds meet more than one band (ADR-0711), in `ObjectKey` order.
    pub straddling: Vec<ObjectKey>,
    /// The straddling test alone: `true` exactly when `straddling` is empty. It says nothing about parallax or haze;
    /// use `composition_flattened` to decide whether the composition equals the flattened render.
    pub composition_exact: bool,
    /// `true` exactly when `composition_exact` is `true` and every selection has a zero parallax offset (`(0, 0)`) and
    /// `haze == None`. Only then does the composition equal the flattened render (AC-ENV-089.1, AC-ENV-089.2).
    pub composition_flattened: bool,
}

/// Export plan of a scene for the integer camera delta `cam_px` (`camera_delta_px`, §3). Pure function of the scene,
/// the partition and the delta.
pub fn export_plan(scene: &Scene, cam_px: (i32, i32)) -> ExportPlan;
```

Parallax of a selection is `parallax_offset(band, cam_px)` (§3). The camera delta is the only view input of an export
plan, so the plan does not depend on the viewport.

Composition (EXP): the exported bands are composited back to front in the order of `export_plan.selections` with the ordinary
Normal over operator (RAS `BlendMode::Normal`, contracts §11). Each band is a `RenderOutput` with colour and coverage
channels (REN `ChannelSet`). Composition runs after the quantization boundary, in the integer arithmetic of ADR-0016
on the encoded values, so it is byte-exact and needs no tolerance. The composition equals the flattened render when
`composition_flattened` is `true` (AC-ENV-089.1). A selection with a non-zero parallax offset or with band haze makes
`composition_flattened` `false` even when `composition_exact` is `true`, because its band then differs from the flattened
render. When `composition_flattened` is `false`, the export still proceeds with the bands as selected, and EXP reports a
`composition_inexact` warning keyed on `composition_flattened`. Its `keys` are the `straddling` keys of the plan, which
are empty when only parallax or haze differs. EXP's package manifest reports both flags for each scene target
(export/compile-pipeline.md). No output is silently different from the plan.

### 5.4 REN request for one band

REN's `RenderSource::Scene` gains a band selection (`_interfaces.md`, contract issue 2). Its `scene` field is DATA row R37
(`Reject` on deletion of the scene while a binding names it):

### type:BandSelectionSet

- **Owner:** ENV

```rust
RenderSource::Scene { scene: Id<Scene>, time: TimeUs, bands: BandSelectionSet }
pub enum BandSelectionSet { All, One(BandSelection) }
```

`All` renders the whole scene as one image (the flattened export) with parallax offset `(0, 0)` for every object and with
`Scene::atmosphere.default_haze` only; band haze is not applied to it (ADR-0711). `One` renders only the objects of that band,
with its parallax offset and its haze. The objects come from `visible_instances` (spatial-lod.md §3) with the band filter.

## 6. Scene depth inspection

`qry:scene.layer_plan` returns for each band: its name, its depth range, its role, its parallax, its haze and the
number of objects assigned to it (and of visible objects for a given view). This is the data UI uses for the depth panel
(UI owns the panel). It does not render anything.

## 7. Edge cases

| Case | Behaviour |
|---|---|
| Object exactly on a band boundary | Assigned to the band whose `min` equals the depth (half-open). |
| Object with empty bounds | Assigned by `band_override` if present; otherwise to the band containing depth `0.0` of the projection origin, and reported by `qry:scene.inspect_object`. |
| Partition with one band | Valid. A flattened export (`All`) applies no parallax, so the band's factor has no effect on it. |
| Renaming a band | A rename is a remove-and-add. `scene.set_layers` is refused with `err:scene.band_not_found` while an object `band_override` names a removed or renamed band, and with `err:scene.atmosphere_invalid` while a `band_haze` key does. Nothing is rewritten. |
| Light object (`SceneObjectKind::Light`) | Never assigned a band and never drawn; `band_override` is ignored. It is listed by `qry:scene.inspect_object` with `band = None`. |
