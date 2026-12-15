# Palette composition, fragments, outline hand-off and temporal state

This file specifies the stages after the key light of `pipeline.md`: S8 `Outline` (hand-off), S5 and S9 (fragments), S10 `Compose`
(palette composition and the back-to-front order) and S11 `Temporal` (band memory), with the fragment cap and its storage. The
per-pixel rules that these stages use are owned by ART and are not restated here:

| Rule | Owner | Where |
|---|---|---|
| Shading value, band quantisation, dither windows, pattern delta, atmosphere levels, palette index of a surface | ART | `rendering/art-direction/pixel-rules.md`, function `shade_pixel` |
| Outline placement and colour | ART | `pixel-rules.md`, "Outline pass" |
| Ramps as palette indices, `ColorRamp.steps` | ART | `model.md`, ADR-0400 |
| Palette, transparent index, nearest entry, `BlendMode::Normal` | RAS | `raster/colour-modes.md` |

REN owns the buffers, the order of evaluation, the fragment storage and the temporal memory (ADR-0417).

## 1. Palette composition (S10)

The colour of a pixel is a palette entry. ART never emits an RGBA value, and REN never maps a colour to the palette: ART ramps hold
`PaletteIndex` values (ADR-0400), so the index of a covered opaque pixel is `ArtPixel.index`.

For `ColorMode::Indexed` output, one `u8` per pixel:

```
opaque covered pixel p:   colour(p) = ArtPixel(p).index             // present: flags bit 1
uncovered pixel p:        colour(p) = palette.transparent_index     // RAS designated transparent index
```

For `ColorMode::Rgba` output, straight alpha:

```
opaque covered pixel p:   colour(p) = palette[ArtPixel(p).index] with alpha 255
uncovered pixel p:        colour(p) = (0, 0, 0, 0)
```

The palette is `ArtDirection.palette`; its entries are `Rgba8` with alpha 255 (ART), and `palette.transparent_index` is the RAS designated
index. An opaque pixel never takes the transparent index, because every ART index is a palette entry that is not the transparent index
(ART validation refuses a ramp that names it).

## 2. Patterns, dither and haze (S7, delegated)

Surface patterns (ART `sample_pattern`, a tone delta in `{-1, 0, +1}` applied to the shading step), dither (ART `DitherKind` windows
anchored to `surface_metric_q`, `surface_metric_q >> 8`), and atmospheric haze (ART `atmosphere_level` and the haze ramp) are
evaluated inside `shade_pixel` by S7 (`lighting-shadows.md` section 3). REN passes the inputs: the pattern sample, the surface metric, the
view distance and the previous band. REN does not implement a pattern, a dither matrix or a haze rule.

## 3. Outline hand-off (S8)

S8 builds one `OutlineSample` per pixel of its window, and calls the ART pass `outline_pass(policy, width, height, samples, pixels)` once per band
step (`rendering/art-direction/pixel-rules.md`, "Outline pass"; ADR-0433). A render therefore makes `NB` calls, each over the band window of
`band-steps.md` section 2 (the band's rows and one apron row on each side). The window holds the whole-frame rows, so the outlined rows equal those
of one call over the whole buffer (AC-REN-026.1). The arguments are:

- `policy`: the `OutlinePolicy` of the effective `ArtDirection`;
- `width`, `height`: the view width and the window height (band rows plus apron rows);
- `samples`: one `OutlineSample { covered, family, asset, depth, colour }` per pixel, row-major, built by REN from the G-buffer:
  `covered` is `GBuffer.covered`; `family` is the family of the winner's material (`RenderInputs.materials`), `None` when the pixel has no
  material; `asset` is the asset of the winner's object (`GatheredInstance.asset`), `None` for an uncovered pixel; `depth` is
  `GBuffer.depth` (the depth code `DC` of `rasterization.md` section 1.2, ADR-0432); and `colour` is
  `outline_colour(policy, art, material)` of the winner's material, `None` when the pixel has no material;
- `pixels`: the `ArtPixel` of each pixel from S7, row-major.

The pass reads, per pixel, the coverage, the material family, the asset, the depth and the outline colour, and it changes only the index
and the outlined flag of covered pixels. REN stores the result in `ShadingBuffer.flags` (bit 3, outlined) and `index`.

Consequences fixed by this stage:

- The outline never removes coverage: the covered set after S8 equals the covered set of S4 (`rasterization.md`).
- Outlines are not drawn on uncovered background, because the ART pass changes covered pixels only.
- Fragments are not outlined. A fragment is a transparent surface sample and the outline pass runs on opaque pixels only; this is the
  visual result of the stage and is stated here so it is not an accident.
- A pixel that is dithered and outlined keeps `dithered = true` in its flags; the outline wins for the colour (ART rule).

## 4. Fragments: non-opaque materials (S5, S9, S10)

Materials that are not opaque (ADR-0413) produce fragments. A fragment is one surface sample of a non-opaque triangle that covers a pixel
centre (`rasterization.md` sections 1 and 2).

### 4.1 Fragment record

```rust
/// One surface sample of a non-opaque material, at a pixel centre. Stored in S9 with its colour index filled in. A fragment does not store its
/// draw key: the primitive ordinal (rasterization.md section 5) is the rank of the key, so "key ascending" means "ordinal ascending" (ADR-0430).
pub struct Fragment {
    pub depth: u32,            // depth code DC at the pixel centre, rasterization.md section 1.2 (ADR-0432)
    pub primitive: u32,        // ordinal of the triangle in RasterScene.primitives; its instance, asset, normal and metric follow from it (section 4.3)
    pub material: u16,         // material index, RenderInputs.materials (the primitive's material)
    pub alpha: u8,             // material alpha, 1..=254 (255 is opaque; 0 is not stored)
    pub index: u8,             // palette index of the shaded colour (ArtPixel.index of section 4.3; always present for a fragment)
    pub texel: u32,            // rest-pose anchor texel of the sample (rasterization.md section 4.4)
}

/// Fragments of one view. Flat storage with a counted prefix layout (ADR-0418).
pub struct FragmentLists {
    pub width: u32,
    pub height: u32,
    pub counts: Arc<[u8]>,     // visible fragments kept per pixel, 0..=MAX_FRAGMENTS_PER_PIXEL, row-major
    pub offsets: Arc<[u32]>,   // start of each pixel's run in `entries`; length width*height + 1
    pub entries: Arc<[Fragment]>, // nearest-first within each pixel run: depth descending, then primitive ordinal ascending
}

pub const MAX_FRAGMENTS_PER_PIXEL: usize = 8;
pub const MAX_FRAGMENT_ENTRIES: u64 = 16_777_216;
```

The record is 16 bytes (`B_frag = 16`, `pipeline.md` section 12). S5 runs after S4 in the same band step and reads the G-buffer rows of its band.

### 4.2 Generation (S5): counted two-pass build

1. **Setup.** Use the triangle setup, edge functions and top-left predicate of `rasterization.md` sections 1 and 2, for the
   non-opaque triangles only. Triangles are processed in draw-key order per 64-row band.
2. **Count pass.** For each sample that covers a pixel centre, compute its depth by `rasterization.md` section 3 and test visibility
   (section 4.4). Count the visible samples per pixel. The count of a pixel is capped at 8 for storage; the excess is added to
   `fragments_dropped`.
3. **Budget.** The sum of the kept counts is the number of entries. If it exceeds `MAX_FRAGMENT_ENTRIES`, the stage fails with
   `err:render.limit_exceeded` (`limit = "fragments"`) before any entry is written.
4. **Offsets.** Prefix sum of the kept counts gives `offsets`. The allocation is one flat `Vec<Fragment>` of the exact total.
5. **Fill pass.** Each band writes the entries of its own rows, sorted nearest-first by `(depth desc, primitive asc)`. Bands write disjoint rows,
   so the result is independent of the worker count (`rasterization.md` section 7).

### 4.3 Shading of fragments (S9)

Each kept fragment is shaded by `shade_pixel`, with the same rules as an opaque pixel, except these fixed inputs. Its primitive `p` is
`RasterScene.primitives[primitive]`; the instance is `p.instance`, and the asset is `GatheredInstance.asset` of that instance:

- `covered = true`, the material `p.material` and that asset, the integer normal and the depth of section 3 of `rasterization.md` interpolated at
  the pixel centre on `p` (the normal is encoded and decoded by `rasterization.md` section 4.3), and the view distance as in
  `lighting-shadows.md` section 3.2;
- `surface_metric_q` is the rest-pose metric of `p` interpolated at the pixel centre by `rasterization.md` section 3, so a transparent surface keeps
  its dither phase and pattern under pose (AC-REN-043.3);
- `temporal_band = None`: fragments do not read or write the band memory (section 5), so the hysteresis rule is not applied to them;
- `in_shadow` is the shadow lookup at the fragment receiver of `lighting-shadows.md` section 2.4, computed with the same shadow map as the
  opaque pass.

The result sets `Fragment.index`. A covered input always yields a palette index from `shade_pixel`, so a fragment never has an absent index;
an error returned by ART aborts S9 with its render error (`pipeline.md` section 8).

### 4.4 Occlusion rule

A fragment `f` at pixel `p` is **visible** only when the opaque winner at `p` is not in front of it:

```
visible(f, p) = not covered(p) or depth(p) < f.depth
```

An opaque surface at equal depth occludes the fragment (`<`, not `<=`). This is the rule that equal-depth ties go to the opaque winner;
it is stated here because fragments do not take part in the winner comparison of `rasterization.md` section 5. Fragments that fail this rule
are discarded and are not counted in `fragments_dropped`.

### 4.5 Composition (S10)

For a pixel with visible fragments, after the colour of section 1:

1. Start from the opaque colour (the palette index, or the transparent value when uncovered).
2. Composite the kept fragments **back to front**: the farthest first, which is the reverse of the stored order.
   - `Rgba` output: each fragment is composited with `BlendMode::Normal` of RAS (integer over operator on encoded values) with its colour
     `palette[index]` and its alpha.
   - `Indexed` output: a palette index has no partial alpha, so a fragment with `alpha >= 128` replaces the colour with its index and a
     fragment with `alpha < 128` is skipped. The value 128 is used only here.
3. The outline flag of section 3 is not applied to fragments.

### 4.6 Cap

At most 8 visible fragments per pixel are kept: the nearest eight (largest depth first, ties by smallest primitive ordinal). Each dropped fragment
increments `RenderDiagnostics.fragments_dropped`. The cap is a fixed integer, not a quality setting, and does not depend on the view size or
the thread count.

## 5. Temporal state (S11)

### 5.1 State

`TemporalState` (`pipeline.md` section 6) holds `frame_index` and `band_map`, keyed by `SurfaceAnchor { instance, part, texel }`. Two
instances of one asset never share a key.

### 5.2 Update

After S8, for each covered opaque pixel `p`:

```
band_map_next[anchor(p)] = ArtPixel(p).band        // the band ART chose for p, after hysteresis and dither (the outline does not change bands)
```

- `band_map_next` is built from scratch each frame: it contains only anchors visible in this frame, so it never grows beyond the number of
  visible surface anchors.
- If two covered pixels share an anchor, the stored band is the band of the covered pixel with the **smallest row-major index**
  `y * width + x` among them (AC-REN-045.3). Under the texel rule this occurs only when one texel covers two pixels. The rule is a total
  order on pixels, so the next frame's input does not depend on the order in which pixels are processed.
- `frame_index` is `previous.frame_index + 1` when `previous` is present, and `0` otherwise.
- The output `TemporalState` is returned in `RenderOutput.temporal`.

The next frame reads `band_map` as `temporal_band` of its `ShadeInput` (`lighting-shadows.md` section 3.2). The hysteresis rule of ART decides
the band from that value, so the band of a surface changes only when its shading value crosses a threshold by more than the half-width
(ART, in the fixed-point form of its `HYSTERESIS_HALF_WIDTH`).

### 5.3 Stability guarantees

- A surface whose shading value stays on one side of its thresholds keeps its band across frames.
- A surface that moves across a threshold changes band only after its shading value is past the threshold by at least the half-width, so a
  pose that oscillates within the half-width produces no band change.
- Dither and pattern depend only on the rest-pose surface metric, so they do not change when the pose changes; their appearance on a moving
  surface is constant relative to the surface.

## 6. Limits and errors

| Limit | Value | Behaviour |
|---|---|---|
| Fragment entries kept per render | 16 777 216 | `err:render.limit_exceeded` (`limit = "fragments"`) before allocation (section 4.2) |
| Fragments kept per pixel | 8 | not an error; counted in `fragments_dropped` |
| Palette entries | 256 | refused by RAS and ART validation |

| Error | Stage | Meaning |
|---|---|---|
| `err:render.nonfinite` | S5, S7, S9, S10 | A computed fragment depth, shading input or colour value is not finite (`pipeline.md` section 8). |
| `err:render.limit_exceeded` | S5 | The fragment entries exceed `MAX_FRAGMENT_ENTRIES` (`limit = "fragments"`). |

## 7. Requirements

### REQ-REN-040 — Palette composition from ART indices

- **Statement:** The colour of every covered opaque pixel SHALL be the palette index that ART returned (`Indexed`) or the palette entry of that
  index with alpha 255 (`Rgba`), and every uncovered pixel SHALL be the transparent value of section 1.
- **Priority:** must

#### AC-REN-040.1 — Colour equals the ART index

- **Criterion:** For `ref-scene-basic`, for every covered opaque pixel the `Indexed` colour equals `ArtPixel.index` and the `Rgba` colour equals
  `palette[ArtPixel.index]` with alpha 255 (100% of covered pixels, exact); for every uncovered pixel the `Indexed` value is the palette
  `transparent_index` and the `Rgba` value is `(0, 0, 0, 0)` (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, covered_opaque_pixel_of_basic,
        holds(render.indexed_colour(P) == index(art.pixel(P))
              and render.rgba_colour(P) == palette.entry_rgba(index(art.pixel(P)), 255)))
    & all(P, uncovered_pixel_of_basic,
        holds(render.indexed_colour(P) == palette.transparent_index()
              and render.rgba_colour(P) == rgba(0, 0, 0, 0))).
evidence := [exhaustive, exhaustive].
```

### REQ-REN-041 — Dither is evaluated by ART with surface anchoring

- **Statement:** Dither SHALL be the ART rule of `pixel-rules.md` evaluated through `shade_pixel` at the rest-pose surface metric, so that a
  surface point keeps its dither decision when the pose changes.
- **Priority:** must

#### AC-REN-041.1 — Dither density

- **Criterion:** For the flat plane of `ref-scene-dither-ramp` whose shading value equals a threshold `t` of its `ShadingBands` (so `f = 0.5` in
  the window of `t`), each 4 by 4 tile of the Bayer 4 kind has exactly 8 of 16 texels that step up (exact count, golden-image).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [scene("ref-scene-dither-ramp"), flat_plane_shading_value_equal_threshold("t"), dither_kind("Bayer4")].
do := [render_dither_tiles()].
golden := bayer4_expected_tiles().
tolerance := exact.
expect := [texels_stepping_up_per_tile == 8, tiles_of_4x4_with_exactly_8_of_16 == tiles_checked].
```

#### AC-REN-041.2 — Dither is pose-stable

- **Criterion:** For `ref-scene-walk` at two poses, every surface point visible in both has the same dither decision and the same band (100% of
  points, exact).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [scene("ref-scene-walk"), poses(2)].
do := [render_pose(1), render_pose(2)].
expect := [visible_points_same_dither_decision == visible_points_count, visible_points_same_band == visible_points_count].
```

### REQ-REN-042 — Outline never removes coverage

- **Statement:** The outline hand-off SHALL change only the index and the outlined flag of covered pixels, and SHALL leave the covered set
  unchanged.
- **Priority:** must

#### AC-REN-042.1 — Coverage preserved

- **Criterion:** For `ref-scene-outline` in all three reference views, the covered set after S8 equals the covered set of S4 (set equality), and
  every pixel whose `outlined` flag is set is covered (exact).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [scene("ref-scene-outline"), reference_views(3)].
do := [render_each_reference_view()].
golden := covered_set_after_s4_of_each_view().
tolerance := exact.
expect := [covered_set_after_s8 == covered_set_after_s4, outlined_pixels_all_covered == true].
```

#### AC-REN-042.2 — Silhouette pixels are outlined

- **Criterion:** For `ref-scene-thin-silhouette` with the outline mode `Selective` or `Full`, every covered pixel with an uncovered 4-neighbour
  is outlined (count of such pixels equals the count of outlined pixels on the silhouette, exact).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [scene("ref-scene-thin-silhouette"), outline_mode_one_of(Selective(), Full())].
do := [render_silhouette()].
golden := outlined_pixels_expected_on_silhouette().
tolerance := exact.
expect := [pixels_with_uncovered_4_neighbour == outlined_pixels_on_silhouette].
```

### REQ-REN-043 — Fragments and transparency

- **Statement:** Non-opaque materials SHALL produce fragments as in section 4, composited back to front as in section 4.5, with equal-depth opaque
  surfaces occluding fragments.
- **Priority:** must

#### AC-REN-043.1 — Back-to-front order

- **Criterion:** For three fragments with depths `d1 > d2 > d3` at one pixel, all with alpha 128 and palette colours `c1, c2, c3`, the composite equals
  the RAS `BlendMode::Normal` result of applying `d3`, then `d2`, then `d1` (integer equality, 10 000 random cases).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(X, three_fragment_case,
        holds(alpha_of(X, 1) == 128 and alpha_of(X, 2) == 128 and alpha_of(X, 3) == 128
              and depth_of(X, 1) > depth_of(X, 2) and depth_of(X, 2) > depth_of(X, 3))
        => holds(render.composite_fragments(X)
                 == ras.composite_over(ras.composite_over(ras.composite_over(render.pixel_backdrop(X), colour_of(X, 3), 128, Normal()),
                                                          colour_of(X, 2), 128, Normal()),
                                       colour_of(X, 1), 128, Normal()))).
evidence := sampled(gen.ThreeFragmentCase, 10000).
```

#### AC-REN-043.2 — Equal depth is occluded

- **Criterion:** A fragment at depth `D` with an opaque winner at depth `D` at the same pixel is not visible in 100% of 1 000 generated cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, opaque_winner_same_depth_case, holds(render.fragment_visible(C) == false)).
evidence := sampled(gen.OpaqueWinnerCase, 1000).
```

#### AC-REN-043.3 — Transparent surface keeps its shading under pose

- **Criterion:** For a fragment of the reference scene `ref-scene-transparent` posed at two poses with the same rest-pose texel, the fragment's
  `index` and `flags` are equal in both poses (100% of fragments, exact).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [scene("ref-scene-transparent"), poses(2), same_rest_pose_texel()].
do := [render_pose(1), render_pose(2)].
expect := [fragment_index_and_flags_equal_in_both_poses == true].
```

#### AC-REN-043.4 — Zero-alpha material is invisible

- **Criterion:** For `ref-scene-transparent` with the box of material 2 given alpha 0, the `RenderOutput` (colour, depth, part, material,
  shading buffer and temporal state) equals the render of the same scene with that box removed (byte-equal), `triangles_culled` of the
  alpha-0 render exceeds that of the render without the box by 12, and `fragments_stored` is 0 (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.render_output(scene_transparent_box_alpha0()) == render.render_output(scene_transparent_without_box()))
    & holds(render.triangles_culled(scene_transparent_box_alpha0()) - render.triangles_culled(scene_transparent_without_box()) == 12)
    & holds(render.fragments_stored(scene_transparent_box_alpha0()) == 0).
evidence := [concrete, concrete, concrete].
```

### REQ-REN-044 — Fragment cap

- **Statement:** At most 8 visible fragments per pixel SHALL be kept, nearest first, and every drop SHALL be counted.
- **Priority:** must

#### AC-REN-044.1 — Nearest eight kept

- **Criterion:** For 12 visible fragments at one pixel, exactly the 8 nearest are kept and `fragments_dropped` increases by 4 (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.kept_fragments(twelve_visible_fragments()) == nearest_eight(twelve_visible_fragments()))
    & holds(render.fragments_dropped_delta(twelve_visible_fragments()) == 4).
evidence := [concrete, concrete].
```

#### AC-REN-044.2 — Entry budget refused before allocation

- **Criterion:** A render whose visible fragments exceed `MAX_FRAGMENT_ENTRIES` returns `err:render.limit_exceeded` with `limit = "fragments"`, and the
  allocation counter for `entries` is zero.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.render(render.scene_with_visible_fragments_over(limit.render_max_fragment_entries)) == Err("render.limit_exceeded")
                  and render.error_limit(render.render(render.scene_with_visible_fragments_over(limit.render_max_fragment_entries))) == "fragments"
                  and render.allocation_count(render.scene_with_visible_fragments_over(limit.render_max_fragment_entries), "entries") == 0).
evidence := concrete.
```

### REQ-REN-045 — Temporal band stability

- **Statement:** The band of a surface SHALL change across frames only as the ART hysteresis rule allows, and `band_map` SHALL contain only anchors
  visible in the current frame.
- **Priority:** must

#### AC-REN-045.1 — No flicker under oscillation

- **Criterion:** For a surface whose shading value oscillates over 1 000 frames between `T - D` and `T + D` (`T` the threshold between two bands,
  `D` a value strictly inside ART's hysteresis half-width in its fixed-point units, `ref-scene-temporal` with the normals `n_f` stated there), the band
  is constant across all 1 000 frames (exact).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [scene("ref-scene-temporal"), normals("n_f"), oscillating_shading_value(frames(1000), between("T - D", "T + D")), d_strictly_inside_art_hysteresis_half_width()].
do := [run_frames(1000)].
expect := [distinct_bands_across_1000_frames == 1].
```

#### AC-REN-045.2 — Map holds only visible anchors

- **Criterion:** After a frame in which 100 anchors are visible, `band_map.len() == 100` exactly, for the reference scene `ref-scene-temporal`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.band_map_len(frame_with_visible_anchors(100), "ref-scene-temporal") == 100).
evidence := concrete.
```

#### AC-REN-045.3 — Shared anchor takes the band of the smaller pixel index

- **Criterion:** In a constructed render where one rest-pose texel covers two covered opaque pixels `p` and `q` with `index(p) < index(q)`
  (row-major) and `ArtPixel.band` values `b_p != b_q`, the stored `band_map` entry of that anchor equals `b_p`, for every case of the
  construction (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, shared_anchor_case,
        holds(row_major_index(p(C)) < row_major_index(q(C)) and band(art.pixel(p(C))) \== band(art.pixel(q(C))))
        => holds(render.band_map_entry(render.constructed_render(C), render.shared_anchor(C)) == band(art.pixel(p(C))))).
evidence := exhaustive.
```

### REQ-REN-046 — Surface-space pattern

- **Statement:** Pattern offsets SHALL be sampled by ART at the rest-pose surface metric, with offsets limited to `{-1, 0, +1}` steps, and the same
  sample SHALL be obtained in two poses.
- **Priority:** must

#### AC-REN-046.1 — Pattern moves with the surface

- **Criterion:** For `ref-scene-walk` at two poses, the `sample_pattern` delta of each visible rest-pose texel is equal in both poses (100% of
  texels, exact).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [scene("ref-scene-walk"), poses(2)].
do := [render_pose(1), render_pose(2)].
expect := [sample_pattern_delta_equal_every_visible_texel == visible_texels_count].
```

## 8. Invariants

#### INV-REN-040 — Outline does not change coverage

- **Statement:** For every view, the covered set of `ShadingBuffer` equals the covered set of the G-buffer.
- **Verification:** property

```formal
statement := all(F, view_of_render, holds(shading.covered_set(F) == gbuffer.covered_set(F))).
evidence := universal.
```

#### INV-REN-041 — Fragment visibility is a pure depth rule

- **Statement:** A fragment is visible at a pixel if and only if `visible(f, p)` of section 4.4 holds; no other input changes the decision.
- **Verification:** property

```formal
statement := all(F, fragment, all(P, pixel,
        holds(render.fragment_is_visible(F, P) == render.visible(F, P))
        & all(I, other_render_input, holds(render.fragment_is_visible_with(F, P, I) == render.fragment_is_visible(F, P))))).
evidence := universal.
```

#### INV-REN-042 — Temporal map is rebuilt per frame

- **Statement:** The output `band_map` key set equals the set of anchors covered by opaque pixels in that frame.
- **Verification:** property

```formal
statement := all(F, frame_render, holds(render.band_map_keys(F) == covered_anchors_by_opaque_pixels(F))).
evidence := universal.
```

## 9. Platform and resource notes

- All arithmetic in this file is exact integer arithmetic (ADR-0016, ADR-0425). The ART rules that run inside `shade_pixel` are the integer
  rules of `pixel-rules.md`; no `f64` is read after the quantization boundary.
- The fragment storage is one flat allocation of the exact total (section 4.2); no per-pixel allocation exists.

## 10. References

- `rendering/art-direction/pixel-rules.md` (`shade_pixel`, outline pass, dither, pattern, atmosphere), `model.md` (ADR-0400 palette indices).
- Microsoft, "Rasterization Rules" (top-left convention), https://learn.microsoft.com/en-us/windows/win32/direct3d11/d3d10-graphics-programming-guide-rasterizer-stage-rules.
- ADR-0403 (surface-anchored dither), ADR-0413 (material classes), ADR-0415 and ADR-0422 (temporal stability and its amendment), ADR-0417 (ART owns
  the shading rules), ADR-0418 (counted fragment storage and the byte budget).
