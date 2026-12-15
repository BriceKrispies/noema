# Techniques: GPU acceleration, instancing and uploads

Owner: PERF. Subsystem index: [index.md](index.md). Owners of the GPU adapter and its features: REN
([gpu-architecture.md](../rendering/gpu-architecture.md), [gpu-capabilities.md](../rendering/gpu-capabilities.md),
[gpu-shaders.md](../rendering/gpu-shaders.md)), ENV (`InstanceSet`, LOD). Decision: [ADR-1057](../decisions/ADR-1057.md), whose display path is amended by [ADR-1061](../decisions/ADR-1061.md).

The GPU shows the viewport. It never produces an export, a golden image or a domain value (ADR-0004,
ADR-0416). This file fixes the GPU techniques that keep the viewport within its budgets: instancing of
repeated objects, uploads limited to the tiles that changed, a fixed tile atlas that fits the required browser texture size, and
steady frames that allocate nothing. Each technique is an optimization of the display path only, and the
export path is unaffected by it (REQ-PERF-052).

## 1. Instancing

- Repeated objects of a scene are drawn from one mesh per asset variant with one instance record per placement. The domain record is the `ENV` `InstanceSet` entry (transform, key and seed; 108 bytes per instance, `environments/limits.md` §6). The GPU instance record is the 24-byte `InstanceOffset` record of `UploadKind::Instances` of [gpu-architecture.md](../rendering/gpu-architecture.md) §§4 and 10 and [rasterization.md](../rendering/rasterization.md) §1.4: the integer raster offsets `x`, `y`, `d` and light offsets `lx`, `ly`, `ld` (six `i32`) of a **translation-only** instance. Instances with any other transform are uploaded as their own parts and are not instance records. The record is integer, so the GPU places each instance with the same integers as the canonical renderer and no floating-point transform reaches the GPU (ADR-0016). The instance buffer is sized by the record. The 128 MiB bounds of AC-PERF-025.1 and AC-PERF-025.2 together equal REN's 256 MiB cache cap, so both fit within it.
- A **batch** is the set of instances that share a mesh, a material set and a pipeline. One batch is one instanced draw submission.
- Instance buffers are vertex buffers with per-instance step mode. They are the only instance transport, and no storage buffer is used (ADR-0416).
- Visibility is computed on the CPU from the ENV spatial index (`environments/spatial-lod.md`) and the LOD policy; only visible instances are written to the batch's instance buffer. The visible set of a frame is a subset of the scene's instances in key order, so the instance buffer contents are reproducible.

### REQ-PERF-048 — Repeated objects are drawn as instanced batches
- **Statement:** Every visible object of a scene is drawn through a batch; the number of draw submissions per frame is the number of batches, which does not grow with the number of instances.
- **Priority:** must

#### AC-PERF-048.1 — Draw submissions equal batches
- **Criterion:** For `WL-FOR-L` at the `WL-VIEW` camera, the number of draw submissions in each measured frame equals the number of non-empty batches of that frame, with zero differences over 600 frames; the number of batches is at most 512.
- **Verification:** perf-regression (TEST-PERF-034)
- **Class:** exact

```test
kind := counted.
workload := "WL-FOR-L".
unit := "draw_submission_not_matching_a_nonempty_batch_per_frame".
threshold := exact(0).
given := [camera("WL-VIEW"), measured_frames(600)].
runs := 600.
expect := [nonempty_batches_per_frame =< 512].
```

#### AC-PERF-048.2 — Instance buffer equals the visible set
- **Criterion:** The instance records uploaded for a batch in a frame are exactly the visible instances of that batch in key order, with zero differences, for 600 frames of `WL-FOR-L` and of `WL-FOR-M`.
- **Verification:** property (TEST-PERF-034)
- **Class:** exact

```formal
statement := all(F, perf.measured_forest_frame,
        holds(perf.instance_records_uploaded(F) == perf.visible_instances_in_key_order(F))).
evidence := exhaustive.
```

## 2. Uploads

- The viewport holds a cache of flattened tiles in a tile atlas (§3). A tile is uploaded when its `FlattenedTileKey` (techniques-incremental.md §1) is new to the atlas, and never otherwise.
- Each uploaded tile is 64 × 64 × 4 = 16 384 bytes in `Rgba8Unorm` with encoded values (contracts §11). The bytes are the canonical flatten of the tile, bit for bit (ADR-0016). The viewport copies canonical bytes and never derives a tile on the GPU, so the atlas agrees exactly with the canonical output (AC-PERF-050.3).
- The upload scheduler writes at most `UPLOAD_BYTES_PER_FRAME_MAX` (4 MiB) per frame. Pending tiles are ordered by age first (the frame at which the tile became stale, oldest first), then visible before non-visible, then by distance from the view centre in tile units, then by `TileCoord` in lexicographic order. Ordering by age first is what gives the staleness bound of AC-PERF-049.3.
- A tile that is pending shows its previous content and is marked stale. The viewport shows the stale content for at most `TILE_STALE_FRAMES_MAX` frames (AC-PERF-049.3); it never shows content for a key other than the one it holds.

### REQ-PERF-049 — Uploads carry only changed tiles and respect the per-frame cap
- **Statement:** The bytes uploaded to the atlas in a frame are the bytes of the tiles whose keys changed since their last upload, capped per frame, and no unchanged tile is uploaded.
- **Priority:** must

#### AC-PERF-049.1 — Upload bytes equal changed tiles
- **Criterion:** For each of the 1000 dabs of `WL-DAB-SPR` (each touches 4 tiles on `WL-SPR-A` at zoom 4), the bytes uploaded in the frame that applies it equal `4 × 16 384 = 65 536` bytes, with zero differences; a frame with no change uploads zero bytes.
- **Verification:** perf-regression (TEST-PERF-035)
- **Class:** exact

```test
kind := counted.
workload := "WL-DAB-SPR".
unit := "uploaded_byte_per_dab_frame".
threshold := exact(4 * 16384).
given := [dabs(1000), tiles_per_dab(4), zoom(4)].
expect := [uploaded_bytes_in_frame_with_no_change == 0].
```

#### AC-PERF-049.2 — Per-frame cap
- **Criterion:** When 1000 tiles become stale at once (a whole-layer change of `WL-LRG`), no frame uploads more than 4 194 304 bytes, and all 1000 tiles are uploaded within `ceil(1000 · 16 384 / 4 194 304) = 4` frames. Zero violations.
- **Verification:** perf-regression (TEST-PERF-035)
- **Class:** exact

```test
kind := counted.
workload := "WL-LRG".
unit := "uploaded_byte_per_frame".
threshold := at_most(limit.upload_bytes_per_frame_max).
given := [stale_tiles(1000), cause("whole-layer change")].
expect := [frames_to_upload_all_tiles =< 4].
```

#### AC-PERF-049.3 — Staleness bound
- **Criterion:** For 1000 random change sequences on `WL-LRG` in which at most 1024 tiles are pending in any frame, every tile remains stale for at most `TILE_STALE_FRAMES_MAX` (4) frames after its key changes, with zero violations over the 1000 sequences. Each frame uploads at most 256 tiles (4 194 304 / 16 384), so 1024 pending tiles drain in 4 frames.
- **Verification:** property (TEST-PERF-035)
- **Class:** exact

```formal
statement := all(S, perf.change_sequence,
        holds(perf.max_pending_tiles(S) =< 1024)
        => holds(perf.max_stale_frames(S) =< 4)).
evidence := sampled(gen.ChangeSequence, 1000).
```

## 3. Tile atlas

| Property | Value | Source |
|---|---|---|
| Tile slot | 64 × 64 pixels, `Rgba8Unorm` | ADR-0350, contracts §11 |
| Page | 2048 × 2048 pixels, 32 × 32 slots, 16 MiB | `ATLAS_PAGE_SIDE_PX`, the required browser `maxTextureDimension2D` of 2048 (browser-host §3.5) |
| Pages per view | At most `ATLAS_PAGES_MAX` = 4 | `budgets.md` §2 |
| Slot capacity | 1024 per page, 4096 per view | derived |
| Replacement | Least recently drawn slot, ties broken by lowest slot index | deterministic |

The visible tile count of a view at zoom 1 is at most `(⌈W / 64⌉ + 1) × (⌈H / 64⌉ + 1)` for a viewport of
`W × H` physical pixels. For a 1920 × 1080 viewport this is 31 × 18 = 558, and for 3840 × 2160 it is
61 × 35 = 2135; both fit the 4096 slots of four pages. At zoom above 1 the count is lower.

### REQ-PERF-050 — The atlas fits the required browser texture size and every visible tile has a slot
- **Statement:** The atlas pages are no larger than the required browser texture size of `platforms/browser-host.md` section 3.5, and the number of slots is at least the visible tile count of any view the viewport supports.
- **Priority:** must

#### AC-PERF-050.1 — Page size within limits
- **Criterion:** `ATLAS_PAGE_SIDE_PX` (2048) is at most the required `maxTextureDimension2D` of `platforms/browser-host.md` section 3.5 (2048), and the page creation succeeds on `HW-C-GPU` for 20 of 20 creations.
- **Verification:** unit (TEST-PERF-036)
- **Class:** exact

```formal
statement := holds(2048 =< perf.browser_required_max_texture_dimension_2d())
    & all(C, perf.page_creation_on_hw_c_gl, holds(perf.creation_succeeds(C))).
evidence := [concrete, exhaustive].
```

#### AC-PERF-050.2 — Capacity covers the viewport
- **Criterion:** For viewports from 640 × 480 to 3840 × 2160 at zoom 1 (every size on a 16-pixel grid in that range, 2000 random sizes), the visible tile count is at most 4096 and every visible tile receives a slot, zero exceptions.
- **Verification:** property (TEST-PERF-036)
- **Class:** exact

```formal
statement := all(V, perf.viewport_grid_size,
        holds(perf.visible_tile_count_at_zoom1(V) =< 4096 and perf.every_visible_tile_has_slot(V)))
    & all(V, perf.viewport_size_zoom1,
        holds(640 =< width(V) and width(V) =< 3840 and 480 =< height(V) and height(V) =< 2160)
        => holds(perf.visible_tile_count_at_zoom1(V) =< 4096 and perf.every_visible_tile_has_slot(V))).
evidence := [exhaustive, sampled(gen.ViewportSize, 2000)].
```

#### AC-PERF-050.3 — Atlas tiles equal canonical tiles
- **Criterion:** For 1000 random tiles of `WL-SPR-A` at zoom 4 and 1000 random tiles of `WL-CAN-256`, read back from the atlas slot after upload, the bytes equal the canonical flatten of the same `FlattenedTileKey` bit for bit (ADR-0016), with zero differences.
- **Verification:** property (TEST-PERF-036)
- **Class:** exact

```formal
statement := all(T, perf.atlas_tile_case_sprite_a,
        holds(perf.atlas_tile_bytes(T) == perf.canonical_flatten_bytes(T)))
    & all(T, perf.atlas_tile_case_can_256,
        holds(perf.atlas_tile_bytes(T) == perf.canonical_flatten_bytes(T))).
evidence := [sampled(gen.AtlasTileSpriteA, 1000), sampled(gen.AtlasTileCan256, 1000)].
```

## 4. Fallback path

- Canonical features whose per-pixel visibility is decided on the GPU use three compute passes over the quantized
  primitives, not the fixed-function depth test (rulings-r1 R9.4, ADR-1073): pass 1 takes a storage-buffer `atomicMax` of
  the 32-bit quantized depth per pixel; pass 2 takes an `atomicMin` of the primitive ordinal among fragments whose depth
  equals the stored maximum; pass 3 shades the winners. The two storage buffers of AC-PERF-054.2 are allocated with the
  viewport resources and are reused every frame (AC-PERF-025.3).
- The passes are the renderer's dispatches (ADR-0429, `rendering/gpu-shaders.md` §3 and §4). G1 is three dispatches per frame, `cs_depth_max`, `cs_ordinal_min` and `cs_resolve`, over the winner buffers `winner_depth` and `winner_ordinal`, one `u32` per physical pixel each. G2 is one dispatch per frame, `cs_shadow_depth_max`, when the request's shadows flag is true, over the buffer `shadow_key`, one `u32` per shadow texel (`4 × W_s × H_s` bytes, at most 64 MiB, `rendering/lighting-shadows.md`). The GPU budget unit of the passes is therefore one `u32` per pixel of each winner buffer (8 × W × H bytes, AC-PERF-054.2) and one `u32` per shadow texel. Each dispatch has its own entry in `PassTimings.dispatches` (`rendering/gpu-architecture.md` section 4), read through `qry:render.pass_timings` (`rendering/commands.md`) for the per-dispatch p95 of AC-PERF-054.4, and the dispatch counts are exact (AC-PERF-054.6). The entry names are `cs_depth_max`, `cs_ordinal_min` and `cs_resolve` for G1 and `cs_shadow_depth_max` for G2.
- A backend without compute shaders (ADR-1641) reports those features `Degraded` and shows canonical CPU output for
  them (ADR-0416, contracts §13). That fallback is not an exemption from any frame budget (AC-PERF-054.5).
- Display-only overlays (gizmos, grids) may use the fixed-function pipeline; they are not canonical features and carry no
  visibility criterion.

### REQ-PERF-054 — Exact GPU visibility holds its memory, equality and frame budgets

- **Statement:** The compute-pass visibility path of the canonical features reproduces the canonical winner rule bit for bit, its buffers are counted in the viewport memory bound, and its frames meet the viewport budgets of REQ-PERF-014 on each class where the path runs; where the path does not run, the fallback is measured under the same budgets.
- **Priority:** must

#### AC-PERF-054.1 — Winner equality

- **Criterion:** For `WL-SPR-A` at zoom 4 and for the `WL-VIEW` view of `WL-FOR-M`, the GPU winner of every pixel (primitive ordinal and quantized depth after pass 2) equals the canonical CPU winner rule (greatest depth, then smallest primitive ordinal) in every pixel of 10 frames. Zero differing pixels.
- **Verification:** replay (TEST-PERF-044)
- **Class:** exact

```test
kind := replay.
given := [workloads([view("WL-SPR-A", zoom(4)), view("WL-FOR-M", "WL-VIEW")]), frames(10)].
expect := [differing_pixels == 0, winner_rule == GreatestDepthThenSmallestOrdinal()].
```

#### AC-PERF-054.2 — Visibility buffer bytes

- **Criterion:** The visibility buffers (one `u32` depth and one `u32` ordinal per physical pixel) occupy exactly 8 × W × H bytes, where W × H is the physical pixel count of the view. At `WL-VIEW` (1920 × 1080) that is 16 588 800 bytes, counted in `gpu_bytes` and within the 128 MiB viewport bound of AC-PERF-025.1 on `HW-A` and `HW-C-GPU`. Zero bytes differ from the formula.
- **Verification:** unit (TEST-PERF-044)
- **Class:** exact

```formal
statement := all(V, perf.physical_view,
        holds(perf.visibility_buffer_bytes(V) == 8 * width(V) * height(V) and perf.counted_in_gpu_bytes(V)))
    & holds(8 * 1920 * 1080 == 16588800 and 16588800 =< 134217728).
evidence := [universal, concrete].
```

#### AC-PERF-054.3 — No fixed-function depth for canonical features

- **Criterion:** Static search of the GPU adapter's pipeline descriptions finds zero depth-stencil states on any pipeline that draws a canonical feature; the only pipelines with depth-stencil state are the display-only overlays named in §4. Zero occurrences outside that list.
- **Verification:** static-analysis (TEST-PERF-044)
- **Class:** exact

```formal
statement := all(P, perf.gpu_pipeline,
        (holds(perf.draws_canonical_feature(P)) => holds((\+ perf.has_depth_stencil(P)))))
    & all(P, perf.gpu_pipeline,
        (holds(perf.has_depth_stencil(P)) => holds(perf.display_only_overlay(P)))).
evidence := [static("static search of the GPU adapter's pipeline descriptions"), static("static search of the GPU adapter's pipeline descriptions")].
```

#### AC-PERF-054.4 — Frame budgets with the passes active

- **Criterion:** On `HW-A`, the frame criteria AC-PERF-014.1, AC-PERF-014.2 and AC-PERF-014.3 hold with the passes active, and each run records the p95 of each pass from the per-pass timers of the renderer: `cs_depth_max`, `cs_ordinal_min` and `cs_resolve` (G1), and `cs_shadow_depth_max` (G2) when shadows are on. The pass timings carry no separate bound.
- **Verification:** perf-regression (TEST-PERF-008)
- **Class:** approximate

```test
kind := perf_regression.
workload := ["WL-SPR-A", "WL-FOR-M", "WL-FOR-L"].
hardware := "HW-A".
percentile := 95.
threshold := [bound(sprite_frame_interval, "AC-PERF-014.1"), bound(forest_m_frame_interval, "AC-PERF-014.2"), bound(forest_l_frame_interval, "AC-PERF-014.3")].
expect := [passes_active == true, per_pass_p95_recorded == ["cs_depth_max", "cs_ordinal_min", "cs_resolve", "cs_shadow_depth_max"], pass_timings_bound == none()].
```

#### AC-PERF-054.5 — Degraded fallback under the same budgets

- **Withdrawn:** superseded by AC-REN-1435.1 (ADR-1640); the browser build has no class without compute.
- **Criterion:** Withdrawn; see the Withdrawn line.
- **Verification:** perf-regression (TEST-PERF-008)
- **Class:** approximate

#### AC-PERF-054.6 — Exact dispatch and buffer counts
- **Criterion:** On `WL-FOR-M` at the `WL-VIEW` camera with shadows on, each measured frame issues exactly four compute dispatches of the visibility path, one each of `cs_depth_max`, `cs_ordinal_min`, `cs_resolve` and `cs_shadow_depth_max` (three G1 and one G2), and its winner buffers occupy `8 × W × H` bytes (G1) and `4 × W_s × H_s` bytes (G2). On `WL-SPR-A` at zoom 4 with shadows off, each frame issues exactly three dispatches, `cs_depth_max`, `cs_ordinal_min` and `cs_resolve`. Zero frames differ from these counts, and zero bytes differ from the formulas.
- **Verification:** unit (TEST-PERF-044)
- **Class:** exact

```formal
statement := all(F, perf.forest_frame_with_shadows,
        holds(perf.dispatch_count(F) == 4
              and perf.dispatch_names(F) == ["cs_depth_max", "cs_ordinal_min", "cs_resolve", "cs_shadow_depth_max"]
              and perf.g1_winner_bytes(F) == 8 * perf.width(F) * perf.height(F)
              and perf.g2_shadow_bytes(F) == 4 * perf.shadow_width(F) * perf.shadow_height(F)))
    & all(F, perf.sprite_frame_without_shadows,
        holds(perf.dispatch_count(F) == 3
              and perf.dispatch_names(F) == ["cs_depth_max", "cs_ordinal_min", "cs_resolve"])).
evidence := [universal, universal].
```

## 5. Steady-state allocation

- Instance buffers, the atlas pages and the upload staging buffer are allocated once and grown by doubling when a bound is exceeded; a growth event is a counted event.
- After 120 warm-up frames, a steady frame allocates no GPU memory (`memory.md` AC-PERF-025.3).

## 6. Invariants

### INV-PERF-008 — The viewport never changes a domain value
- **Statement:** No value produced by the GPU adapter is written to `AppState`, and every domain value is recomputed by the core from its inputs (contracts §10 rule 1).
- **Verification:** static-analysis (TEST-PERF-034)

```formal
statement := all(W, perf.adapter_output_write, holds(perf.write_target(W) \== "AppState"))
    & all(D, perf.domain_value, holds(perf.core_recomputation_from_inputs(D) == D)).
evidence := [static("static analysis of the GPU adapter's writes"), static("static analysis of the domain values of the core")].
```

## 7. Error behaviour

- A failed buffer or texture creation is a GPU error of `eidovra-gpu`; the viewport then shows the canonical output for the affected feature (ADR-0416) and reports the failure through the `diag` log. The application does not fail.
- A device loss re-creates the atlas and re-uploads the visible tiles; the re-upload follows the cap of REQ-PERF-049.

## 8. Edge cases

- A view whose visible tile count exceeds the atlas capacity (not reachable for the sizes of AC-PERF-050.2) evicts the least recently drawn slots; a tile that cannot receive a slot in the frame is shown from its canonical content by the CPU path for that frame.
- Zero instances in a batch: no draw submission (AC-PERF-048.1 counts non-empty batches).
- A zoom change moves no tile content; only the mapping of slots to the view changes.

## 9. Platform considerations

- Native backends are Vulkan, Metal and DX12 (wgpu); the limits of the adapter are logged in the run header (`hardware.md` §9).
- The browser uses WebGPU only (ADR-1640) and is measured on `HW-C-GPU`.
- Default WebGPU limits used for the budgets: `maxBufferSize` 256 MiB, `maxStorageBufferBindingSize` 128 MiB, `maxTextureDimension2D` 8192 (WebGPU specification defaults, cited in References). The atlas needs none of the storage limits. The visibility buffers of AC-PERF-054.2 need one storage binding of 8 × W × H bytes, which the default `maxStorageBufferBindingSize` of 128 MiB holds for W × H ≤ 16 777 216 physical pixels.

## 10. Security considerations

Instance records and tile bytes come from the canonical domain state and from the canonical renderer. The GPU path has no input from the network or from files beyond shader code shipped with the build.

## 11. Interaction behaviour

- A stale tile is shown with its previous content for at most `TILE_STALE_FRAMES_MAX` frames (§2, AC-PERF-049.3). Users see the previous pixels for at most `TILE_STALE_FRAMES_MAX` frames after a large change (AC-PERF-049.3).
- Interaction latency is bounded by [input-to-photon.md](input-to-photon.md), not by this file.

## 12. Testing requirements

- TEST-PERF-034 (perf-regression, property, static-analysis): batches, instance buffer equality and the no-domain-write rule (AC-PERF-048.1, 048.2, INV-PERF-008).
- TEST-PERF-035 (perf-regression): upload bytes, the per-frame cap and the staleness bound (AC-PERF-049.1, 049.2, 049.3).
- TEST-PERF-036 (unit, property): atlas page limit on the fallback, the capacity over viewport sizes and the atlas-equals-canonical equality (AC-PERF-050.1, 050.2, 050.3).
- TEST-PERF-044 (replay, unit, static-analysis): winner equality, visibility buffer bytes and the absence of depth-stencil state on canonical pipelines (AC-PERF-054.1, 054.2, 054.3).

## 13. Acceptance criteria

AC-PERF-048.1 and 048.2, AC-PERF-049.1, 049.2 and 049.3, AC-PERF-050.1, 050.2 and 050.3, and AC-PERF-054.1 to 054.6. REQ-PERF-051 is defined in [input-to-photon.md](input-to-photon.md).

## References

- WebGPU specification, default limits (`maxTextureDimension2D` 8192, `maxBufferSize` 256 MiB, `maxStorageBufferBindingSize` 128 MiB): https://www.w3.org/TR/webgpu/#limits and MDN `GPUSupportedLimits`: https://developer.mozilla.org/en-US/docs/Web/API/GPUSupportedLimits
- wgpu `Limits` (the limits a backend reports): https://docs.rs/wgpu/latest/wgpu/struct.Limits.html
