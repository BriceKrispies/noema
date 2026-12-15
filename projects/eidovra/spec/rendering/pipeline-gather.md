# Canonical render pipeline: S0 Gather and S1 PoseDeform

This file holds sections 3 and 4 of `pipeline.md`, moved here to keep each file small. The section numbers and the text are unchanged, and the
references `pipeline.md` section 3 and section 4 mean the sections below. The types they use are defined in `pipeline.md`.

## 3. S0 Gather

**Input:** `RenderRequest`, `RenderInputs`. **Output:** `GatheredScene`.

```rust
pub struct GatheredScene {
    pub instances: Vec<GatheredInstance>,   // ordered; order is the draw-order key base
    pub parts: Vec<GatheredPart>,           // every (instance, part) pair, in instance order then part order
    pub projection: Option<ValidProjection>, // validated once (projection.md section 4); None for RenderMode::PartSurface, which has no validated projection (the equality test of check 3 on the request values still ran in S0)
    pub view: ValidView,
    pub lattices: Arc<[Option<PatternLattice>]>, // ART lattice form of each material's pattern, index i for material i + 1 (step 8)
    pub shading: ShadingConstants,          // ART value `shading_constants(&art.shading, &art.light)`, derived once before the boundary (step 9)
}

pub struct GatheredInstance {
    pub object: Option<Id<SceneObject>>,    // ENV; None for RenderSource::Asset
    pub asset: Id<Asset>,
    pub world: Transform,                   // GEO Transform, world from object space
    pub instance_index: u32,                // position in `instances`; object value stored in the G-buffer is instance_index + 1
    pub draw_position: u32,                 // position of the object in Scene::object_order (ENV, ADR-0716); 0 for RenderSource::Asset (ADR-0430)
    pub in_view: bool,                      // world AABB meets the view slab (step 4); false instances cast shadows but are not drawn
}

pub struct GatheredPart {
    pub part: u16,                          // part id within the asset (DATA), 1..=4095; 0 is "no part"
    pub material: u16,                      // material index into RenderInputs.materials, 1..=4095; 0 is "none"
    pub instance_index: u32,
}
```

Algorithm:

1. Validate the request (section 7).
2. For `RenderMode::View`, validate `ViewSpec.projection` with `validate_projection(projection, art.pixels_per_metre)` (`projection.md`
   section 4). Validate `ViewSpec` with `validate_view` (section 7, check 9) in both modes.
3. For `RenderSource::Asset`, produce one instance at `Transform::identity()` (GEO) with the render haze `art.atmosphere`; its `in_view` is set by
   the view-slab test of step 4.
4. For `RenderSource::Scene`, read the scene's objects in `Scene::object_order` (ENV), and set each object's `draw_position` to its index in
   that order. The band selection of `BandSelectionSet` (section 2) decides which objects are kept: `All` keeps every object with the
   offset and haze of the flattened render, and `One(band)` keeps the objects of that band with their band's offset and haze. Objects of kind `Light` (ENV `SceneObjectKind::Light`, rulings R9.1) carry no geometry and are never gathered. Keep the
   remaining objects whose band is in `bands`. The **render offset** of an object is `(256 * sel.parallax.dx, 256 * sel.parallax.dy)` in
   1/256 pixel for `One(sel)` and `(0, 0)` for `All`; it is applied as the translation offset of `rasterization.md` section 1.4, so the
   parallax is integer and exact. The **render haze** is `sel.haze`, or `Scene::atmosphere.default_haze` when `sel.haze` is `None`, for
   `One(sel)`; `Scene::atmosphere.default_haze` for `All`. S7 calls `shade_pixel` with the art direction whose `atmosphere` is the render
   haze (`lighting-shadows.md` section 4). Then keep only objects whose world AABB (GEO `Aabb3` of the posed rest geometry, shifted by the
   render offset) intersects the view slab, and set `in_view` to the result. Every kept object is gathered, whether or not it is in view: an object
   outside the view slab is a shadow caster that is never drawn (`lighting-shadows.md` section 2.2). The view slab is the infinite prism over the view
   rectangle; the test is exact in `f64` against the four raster edges.
   A scatter member is an object of `object_order` like any other; its position is the one ENV assigns, which orders members by their member
   keys, and REN never reorders them.
5. Resolve every asset of the selected asset set (the boundary rule above, formed before the view-slab test of step 4) and the scene from `RenderInputs`, and
   for `RenderSource::Asset` the clip, pose and recording the source names (`reason` `"clip"`, `"pose"`, `"recording"` when absent or stale, `pipeline.md`
   section 8). An asset is taken as its `EffectiveAsset` (tiers 0 to 3 applied,
   `composition.md` section 2), looked up by hash in `RenderInputs.effective`; a scene's objects are resolved the same way. A scene or
   `EffectiveAsset` that is not in `RenderInputs` is `err:render.source_not_found` (`reason = "scene"` or `reason = "asset"`).
   Then recompute `RenderRequest.effective` from the resolved hashes (section 2) and compare it with the request; a difference is
   `err:render.source_not_found` with `reason = "effective"`. Recompute `override_hash` of `RenderInputs.overlays` (EDIT
   `model.md` section 9.1) and compare it with `RenderRequest.overrides`; a difference is `err:render.source_not_found` with
   `reason = "overlay"`, so a missing or stale pixel entry is always refused, never silently dropped.
6. Build `parts` in instance order, then part order of the asset. A part that appears in several instances is listed once
   per instance.
7. A material index that does not resolve in `RenderInputs.materials` is `err:render.source_not_found` with `reason = "material"`.
8. For each entry of `RenderInputs.materials` that has a pattern, compute its lattice form once, before the quantization boundary:
   `lattices[i] = pattern_lattice(pat, art.pixels_per_metre)?` (ART, `lighting-shadows.md` section 3.3, ADR-0428 decision 2). The
   table is `GatheredScene.lattices`; S7 reads `sample_pattern` only from it.
9. Obtain the quantized shading inputs once, before the quantization boundary: `shading = shading_constants(&art.shading, &art.light)?` (ART,
   `art-direction/model.md`, `type:ShadingConstants`). `AMBIENT_Q15` and `LIGHT_Q14` therefore come from the stored `f64` fields of the art
   direction here and from nowhere else: validation of the art direction does not round or store them, and no stage after the boundary reads the
   `f64` fields. The value is `GatheredScene.shading`, and S7 passes it to every `shade_pixel` call (`lighting-shadows.md` section 3.3). An
   `ArtDirError::LightInvalid` is `err:render.invalid_light_direction` and `BandsInvalid` propagates as `err:artdir.bands_invalid`; either way S0
   aborts with no partial output.
10. Compute the byte plan `P` of `pipeline.md` section 12 from the request and the counts of steps 3 to 6 (`V`, `T`, `I`, `Pa`), before S1 allocates
    any array. A plan above the threshold of the host profile is `err:render.limit_exceeded` (`limit = "memory"`, `value = P`).

## 4. S1 PoseDeform

For each instance, evaluate the posed geometry of every part of its asset:

- S1 evaluates every gathered instance, including those with `in_view = false`, because they cast shadows.
- If `RenderSource::Asset.pose` is `Some(hash)`, the pose is `RenderInputs.poses[hash]` (RIG `Pose`). Otherwise the rest pose is used.
- If `RenderSource::Asset.clip` is given, the clip `RenderInputs.clips[clip]` (ANI) is sampled at `time` and the sampled pose is evaluated.
- If `RenderSource::Asset.recording` is `Some(hash)`, the PHY `SimRecording` `RenderInputs.recordings[hash]` is applied after skinning. The recorded vertex positions
  replace the skinned ones for the frame index `frame = (time_us as u128 * step_rate as u128) / 1_000_000`, where `time_us` is the
  `TimeUs` value of the source and `step_rate` the recording's `u32` steps per second. The division is integer division, so the index
  of a time on a step boundary is exact (contracts.md section 10 rule 6).

The output is `PosedGeometry`:

```rust
pub struct PosedGeometry {
    pub parts: Vec<PosedPart>,     // same order as GatheredScene.parts
}

pub struct PosedPart {
    pub part: u16,
    pub material: u16,
    pub instance_index: u32,
    pub vertices: Arc<[PosedVertex]>,    // world space after the instance transform
    pub triangles: Arc<[[u32; 3]]>,      // indices into `vertices`, counter-clockwise seen from outside
    pub rest_uv: Arc<[[f64; 2]]>,        // surface uv of the REST pose, per vertex; never changed by pose
}

pub struct PosedVertex {
    pub position: Vec3,            // GEO Vec3, world space, metres, f64
    pub normal: Vec3,              // unit, world space; normalised with one sqrt in f64
    pub uv: [f64; 2],              // surface uv of the current pose, in [0, 1]
}
```

Rules:

- Skinning is linear blend skinning in `f64`: `x' = sum_j w_j * (M_j * B_j^-1) * x`, with bone matrices `M_j` and bind inverses
  `B_j^-1` from RIG. Weights are normalised by RIG; REN does not renormalise them.
- `rest_uv` comes from the asset's rest geometry and is never changed by pose. Dither and pattern (ART, through
  `surface_metric_q`) and the temporal anchor (section 4.4 of `rasterization.md`) use it, so they are stable under pose.
- Triangles keep the winding of the asset. Back-face culling is applied in S3 (`rasterization.md` section 1.3).
