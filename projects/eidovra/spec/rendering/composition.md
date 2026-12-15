# Composition: override tiers, detached frames, part surface texels and render layers

This file specifies what the canonical renderer consumes from EDIT (the non-destructive override tiers of `editor/non-destructive/precedence.md`),
how a binding's detached frames and override hash enter a render, the part surface texture mode that engine export needs (rulings R5.7), and the
`RenderLayer` component of `data-model/components.md`. It is part of the canonical pipeline of `pipeline.md`; the stages named here are the stages
of that file.

## 1. Scope

- EDIT owns the tiers and the composition of the effective tree (`EffectiveAsset`, `EffectiveNode`, `surface_maps`, `frame_deltas`). REN consumes
  them: REN does not re-derive a tier.
- The precedence of tiers 0 to 4 is EDIT's: tier 0 generator output, tier 1 SYN parameters, tier 2 geometry and transform, tier 3 surface, tier 4 pixel.
  Tiers 0 and 1 are already inside `EffectiveAsset`, so REN applies tiers 2 to 4 only, at the stages named below.

## 2. Consumption of the EDIT tiers

### 2.1 Input

A render's asset (`RenderSource::Asset.asset`, or each object of a scene) is taken as its `EffectiveAsset` value, computed by EDIT's
`effective_asset` from the stored tree, the enabled layers and the generator output. The request carries the value's identity:
`RenderRequest.effective` is the BLAKE3 hash of the `EffectiveAsset.hash` values (`EffectiveHash`, `editor/non-destructive/model.md` section 9.1) of the selected asset set, in ascending asset-id order
(`pipeline.md` boundary resolution rule; one value for `RenderSource::Asset`), so any change of a tier 0 to 3 value changes the request hash.

### 2.2 Tier 2 (geometry and transform) and frame deltas

- The mesh of each effective node is the tier-0-and-2 mesh of `EffectiveNode`. The node transforms are `Affine3` values (EDIT, rulings R4.7),
  composed in `f64` before the boundary (`pipeline.md` section 4, S1).
- `EffectiveAsset.frame_deltas` (bone and scene-object anchors) are consumed by RIG and ENV (RIG-1, ENV-1 of `editor/non-destructive/_interfaces.md`).
  REN takes the posed geometry those areas return and does not apply a `FrameKey` delta itself.

### 2.3 Tier 3 (surface)

`EffectiveAsset.surface_maps` holds, per `(node, part)`, the surface region edits in application order. REN applies each kind as follows:

| `SurfaceAttr` | Where REN applies it | Rule |
|---|---|---|
| `Material { material }` | S0 (`GatheredPart.material`) | the region must cover every texel of the part (`NU * NV` texels, `rasterization.md` section 4.4). Its material index of `RenderInputs.materials` replaces `GatheredPart.material` for the whole part, so every pixel the part wins takes it. A partial region is `err:render.material_region` (section 5). A material is one value per part in the G-buffer (`rasterization.md` section 4.1), so no per-texel material exists |
| `Ramp { ramp, step }` | S7 (through ART) | ART resolves the ramp step to its palette entry at render time (ADR-0504); a missing step is a conflict that EDIT parks, never rendered |
| `ShadingBias { bias }` | S7 (after `shade_pixel`) | the band of each sample of the region is `shaded_band(band, bias, band_count)` (EDIT `model.md` section 4, REN-4); the band is the one `shade_pixel` returned, after hysteresis |

The region of a sample is decided by its rest-pose texel (`rasterization.md` section 4.4), so a surface edit follows the surface under pose.

### 2.4 Tier 4 (pixel overlay)

After S10 `Compose` and before S11 `Temporal`, for each binding frame `(b, f)` that is rendered, the colour buffer is overwritten by the Active
pixel entries anchored at `Pixel { binding: b, frame: f }`, in layer key order then entry key order:

```text
for each Active Pixel entry E of the layers in key order with E.anchor == Pixel { binding: b, frame: f }:
    for each pixel x in E.payload.coverage:                // RAS RasterMask on the binding's view grid
        colour[x] := E.payload.pixels[x]                    // palette index (Indexed) or encoded colour (Rgba)
```

The overlay is integer work. It changes the colour buffer only: `ShadingBuffer`, `flags`, the G-buffer and the temporal state are unchanged, so
the band memory of the next frame is the one of the procedural render. The outline pass and the coverage (`output-outlines-transparency.md`
section 3) are not re-run for overlay pixels. Overlay coverage outside the view is impossible by validation (`err:override.pixel_outside_view`).

### 2.5 Override hash

`RenderRequest.overrides` is `override_hash(binding)`: BLAKE3-256 over the canonical encodings of the Active pixel entries of the binding in layer
and entry key order (EDIT `model.md` section 9.1). It is part of the request hash, so an override change invalidates every derived render of the
binding (REN-2 of EDIT; REQ-REN-016).

## 3. Part surface texture mode

Engine export needs the appearance of a part in its own surface uv, not as a view (rulings R5.7; EXP item 7).

- `RenderMode::PartSurface { part }` (`pipeline.md` section 2) renders one part of the asset. `ViewSpec.width` and `height` are the part's texel
  counts `NU` and `NV` (`rasterization.md` section 4.4), at most `65535` each (`pipeline.md` section 7, check 1). The projection is never read, but the field is not optional: a `PartSurface` request carries `ViewSpec.projection = DEFAULT_PROJECTION`, `ViewSpec.origin = (0, 0)` and `ViewSpec.target_depth = 0.0` (so a pixel's view distance is `0` and no haze applies). Check 3 of `pipeline.md` section 7 tests these three values for equality and refuses any other with `err:render.invalid_view` (`reason = "part_surface_view"`); the camera checks of `projection.md` section 4 are not run. The three values are fields of the canonical request encoding, so they enter the request hash like every field, and equal part-surface requests hash equal. The back-face test of
  `rasterization.md` section 1.3 step 1 is not run (it needs the unit depth vector `wn` of a projection, which does not exist here; culling is not applied to texel triangles in either direction), so every triangle of the part is kept. Steps 2 to 4 of section 1.3 apply.
- S3 places each triangle of the part in the texel raster: a rest-pose uv `(u, v)` of a vertex maps to the raster position
  `(256 * NU * u, 256 * NV * v)` (quantised at the boundary of `rasterization.md` section 1.2). Depth is `0` for every vertex and the normal is
  the vertex's world normal. S4 to S12 then run unchanged, so the channels of `RenderOutput` describe the texel that covers each pixel centre.
- The colour of a texel is the shaded colour of its surface point under the request's key light and art direction (S7 and S10). `shadows` is
  the request's flag. A texel with no covering triangle is uncovered (`RenderOutput.coverage` false).
- `RenderMode::PartSurface` is not allowed in a binding (`commands.md` `render.binding_create`); it is produced only for export through EXP.
- Requests with `PartSurface` use the validation of `pipeline.md` section 7 with check 1 applied to `NU` and `NV` with the PartSurface bound
  `65535` (not `4096`), and check 2 applied to `NU * NV`.

## 4. Render layers

### type:RenderLayer

- **Owner:** REN
- **Stored as:** the `Component::RenderLayer` payload of a node (`data-model/components.md`, at most one per node).

```rust
/// Layer role of one node, for export ordering and shadows. Depth is never changed by a layer: the winner rule of rasterization.md
/// section 5 decides occlusion for every node.
pub struct RenderLayer {
    pub order: u16,              // export layer order, 0..=1023; EXP and ENV group by it
    pub casts_shadow: bool,      // stored and validated; no stage reads it in v1, so every node casts (lighting-shadows.md section 2.2)
    pub receives_shadow: bool,   // stored and validated; no stage reads it in v1, so every node receives (lighting-shadows.md section 3.2)
}

impl Default for RenderLayer {
    fn default() -> RenderLayer { RenderLayer { order: 0, casts_shadow: true, receives_shadow: true } }
}
```

- A node without the component has the default. The payload is validated when it is stored: `order` above `1023` is
  `err:render.invalid_layer`.
- The two shadow flags have no effect in v1. Every instance casts (`lighting-shadows.md` section 2.2) and every receiver takes its
  `in_shadow` from the shadow lookup (section 3.2). A later revision that reads the flags changes this section and the stages of
  `lighting-shadows.md` that read them.
- `order` determines the layer partition of export (EXP names the partition; ENV's `LayerPartition` groups objects by band). Two nodes with the
  same order keep their draw-key order.

## 5. Errors

| Error | Stage | Meaning |
|---|---|---|
| `err:render.invalid_layer` | node store (DATA validation of the RenderLayer payload) | `order` is outside `0..=1023` (`field = "order"`). |
| `err:render.invalid_view` | `render.binding_create`, `render.binding_update` | A binding's output mode is `PartSurface` (`reason = "part_surface"`); the mode is for export only (section 3). |
| `err:render.material_region` | S0 | A `Material` surface edit covers fewer than every texel of its part (`part` in the payload); the edit is refused, and EDIT refuses it at store time (`composition.md` section 2.3). |

## 6. Requirements

### REQ-REN-015 — EDIT tiers are consumed, not re-derived

- **Statement:** A canonical render of a binding SHALL consume the `EffectiveAsset` of its source for tiers 2 to 4 as section 2 states, SHALL apply
  tier 3 surface edits at the stages of section 2.3, and SHALL apply tier 4 pixel entries after S10 as section 2.4 states.
- **Priority:** must

#### AC-REN-015.1 — Tier 4 overlays the colour buffer exactly

- **Criterion:** For a binding with one Active pixel entry over 10 covered pixels of frame 0 of `ref-scene-basic`, the colour buffer of the render
  equals the entry's pixels at those 10 pixels and the procedural colour elsewhere (exact), and the `ShadingBuffer` equals the one without the entry
  (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, render_pixel,
        (holds(array.any(render.reference_entry_pixels(), Same(P)))
            => holds(render.colour_at(render.with_active_entry("ref-scene-basic", render.reference_entry_pixels()), P) == render.entry_colour_at(render.reference_entry_pixels(), P)))
        & (holds(\+ array.any(render.reference_entry_pixels(), Same(P)))
            => holds(render.colour_at(render.with_active_entry("ref-scene-basic", render.reference_entry_pixels()), P) == render.colour_at(render.without_entry("ref-scene-basic"), P))))
    & holds(render.shading_buffer(render.with_active_entry("ref-scene-basic", render.reference_entry_pixels())) == render.shading_buffer(render.without_entry("ref-scene-basic"))).
evidence := [exhaustive, concrete].
```

#### AC-REN-015.2 — Tier 3 bias follows the rule

- **Criterion:** For a surface region with `ShadingBias { bias = 1 }` over the covered texels of `ref-scene-dither-ramp`, each sample of the region
  has band `min(base + 1, band_count - 1)`, where `base` is the band returned by `shade_pixel`, and no other sample changes (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, dither_ramp_sample,
        (holds(render.texel_covered(T))
            => holds(render.band_at(render.with_shading_bias("ref-scene-dither-ramp", 1), T) == int.min(render.base_band_at("ref-scene-dither-ramp", T) + 1, render.band_count("ref-scene-dither-ramp") - 1)))
        & (holds(\+ render.texel_covered(T))
            => holds(render.band_at(render.with_shading_bias("ref-scene-dither-ramp", 1), T) == render.base_band_at("ref-scene-dither-ramp", T)))).
evidence := exhaustive.
```

#### AC-REN-015.3 — Material edits are per part

- **Criterion:** For part 2 of `ref-asset-block` (material 2), a `Material { material: 4 }` edit over all `NU * NV` texels gives every pixel won by
  part 2 the `material` channel value 4 and the palette of material 4 (100% of covered pixels of part 2, exact). The same edit over `NU * NV - 1`
  texels returns `err:render.material_region` with `part = 2`, and the render produces no output (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, covered_pixel_of_part,
        holds(render.material_channel_at(render.with_material_edit("ref-asset-block", 2, 4, render.all_texels("ref-asset-block", 2)), P) == 4
              and render.palette_at(render.with_material_edit("ref-asset-block", 2, 4, render.all_texels("ref-asset-block", 2)), P) == render.palette_of_material(4)))
    & holds(render.render_result(render.with_material_edit("ref-asset-block", 2, 4, render.all_texels_but_one("ref-asset-block", 2))) == Err("render.material_region")
            and render.error_part(render.with_material_edit("ref-asset-block", 2, 4, render.all_texels_but_one("ref-asset-block", 2))) == 2
            and render.output_of(render.with_material_edit("ref-asset-block", 2, 4, render.all_texels_but_one("ref-asset-block", 2))) == None()).
evidence := [exhaustive, concrete].
```

### REQ-REN-016 — Override hash is part of the request hash

- **Statement:** Two requests that differ only in `overrides` SHALL have different request hashes, and a change of a pixel entry SHALL change the
  hash of every frame of its binding.
- **Priority:** must

#### AC-REN-016.1 — Override change invalidates every frame

- **Criterion:** After one Active pixel entry is added to a binding of 8 frames, `qry:render.cache_status` reports all 8 frames absent (8 of 8, exact).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [binding(frames(8)), active_pixel_entry_added()].
do := [qry:render.cache_status()].
expect := [frames_absent_count == 8].
```

### REQ-REN-017 — Detached frames are not rendered procedurally

- **Statement:** A frame in `RenderBinding.detached_frames` SHALL NOT be rendered by `cmd:render.canonical` or `cmd:render.request_preview`, and SHALL have no
  request hash in `qry:render.cache_status`.
- **Priority:** must

#### AC-REN-017.1 — Detached frame is skipped

- **Criterion:** For a binding of 8 frames with frame 3 detached, `cmd:render.canonical` returns a `CanonicalRenderPlan` with 7 hashes, and
  `qry:render.cache_status` reports frame 3 with `None` and present `false` (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(render.canonical_plan_hashes(fixture.render_state_detached(8, 3), fixture.render_binding_detached(8, 3))) == 7)
    & holds(array.at(render.cache_rows(fixture.render_state_detached(8, 3), fixture.render_binding_detached(8, 3)), 3) == CacheRow(3, None(), false)).
evidence := [concrete, concrete].
```

### REQ-REN-018 — Part surface texels for export

- **Statement:** `RenderMode::PartSurface` SHALL render one part into its own texel grid as section 3 states, and the render SHALL have the width and
  height of the part's texel counts.
- **Priority:** must

#### AC-REN-018.1 — Texel grid size and coverage

- **Criterion:** For the part of `ref-asset-block` with material 1 at `ppm = 16`, the `PartSurface` render has width `NU` and height `NV` equal to
  `texel_counts(16)`, and every texel covered by a triangle of the part is covered in `RenderOutput.coverage` (exact, 100% of texels).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.part_surface_width(render.reference_part("ref-asset-block", 1), 16) == nu(geo.texel_counts(render.reference_part("ref-asset-block", 1), 16))
              and render.part_surface_height(render.reference_part("ref-asset-block", 1), 16) == nv(geo.texel_counts(render.reference_part("ref-asset-block", 1), 16)))
    & all(T, part_texel,
        holds(render.texel_covered_by_triangle(render.reference_part("ref-asset-block", 1), T))
        => holds(render.coverage_at(render.part_surface(render.reference_part("ref-asset-block", 1), 16), T) == true)).
evidence := [concrete, exhaustive].
```

### REQ-REN-019 — Render layers are validated and default

- **Statement:** A node without a `RenderLayer` SHALL use the default of section 4, and a stored `order` outside `0..=1023` SHALL be refused.
- **Priority:** must

#### AC-REN-019.1 — Default and refusal

- **Criterion:** A node without the component reads `order = 0`, `casts_shadow = true`, `receives_shadow = true`; an `order` of `1024` is refused with
  `err:render.invalid_layer` and `order` of `1023` is accepted (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.layer_order(node_without_component()) == 0)
    & holds(render.casts_shadow(node_without_component()) == true)
    & holds(render.receives_shadow(node_without_component()) == true)
    & holds(render.validate_order(1024) == Err("render.invalid_layer"))
    & holds(render.validate_order(1023) == Ok()).
evidence := [concrete, concrete, concrete, concrete, concrete].
```

## 7. References

- `editor/non-destructive/precedence.md` sections 3 and 5, `model.md` sections 4 and 9.1, `bake.md` section 6, `_interfaces.md` (REN-1 to REN-4).
- `pipeline.md` sections 2, 4, 6 and 7; `rasterization.md` sections 4.4 and 5; `lighting-shadows.md` section 3; `output-outlines-transparency.md`
  section 3.
- `data-model/components.md` section 2 (RenderLayer component); ADR-0506, ADR-0508, ADR-0504; rulings R5.7, R4.7, R6.11.
