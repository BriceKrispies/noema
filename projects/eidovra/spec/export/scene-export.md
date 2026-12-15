# Scene export: images, sequences, sheets and structured scene data

Owner: EXP. Decisions: ADR-1480 (scene structure is exported as an additive sidecar, resolved never as overlays), ADR-1481 (scene image targets render through the one canonical renderer). Requirements: REQ-EXP-190 to REQ-EXP-194.
Uses `environments/scene-playback.md` §4 (the rendering contract), `environments/composition.md` (resolution), `environments/tile-layers.md` and `tile-rules.md` (tile data), `loss-reports.md` (what an image cannot carry), `atlas-sheet.md` and `multi-atlas.md`.

## 1. Targets

`ExportTarget` gains three variants, appended after the last existing one (request CR-EXP-1) and an `AtlasSet` variant (`multi-atlas.md`):

```rust
pub enum ExportTarget {
    // ... existing variants unchanged ...
    /// One scene rendered at one time through its active camera (or a given one) to a PNG.
    SceneImage    { scene: Id<Scene>, time_us: u64, camera: Option<SceneObjectId>, size: SceneSize, zoom: ZoomLevel },
    /// A scene rendered at every sequence time to a PNG sequence, an APNG or a GIF.
    SceneSequence { scene: Id<Scene>, range: TimeRange, fps: u16, camera: Option<SceneObjectId>, size: SceneSize, encoding: SequenceEncoding },
    /// A scene rendered at the given times and packed into one sheet (atlas-sheet.md arrangements).
    SceneSheet    { scene: Id<Scene>, times_us: Vec<u64>, camera: Option<SceneObjectId>, size: SceneSize, layout: AtlasLayout },
    /// The structured data of a scene: a sidecar that keeps tile layers, nesting, properties, timeline and markers (§3).
    SceneData     { scene: Id<Scene>, tiles: TileDataMode, include: SceneDataParts },
    AtlasSet      { set: Id<AtlasSet> },
}

pub enum SceneSize { Camera, Fixed { w: u32, h: u32 } }   // Camera: the view size of the camera in pixels; Fixed: 1..=8192 per side
pub enum SequenceEncoding { PngSequence, Apng, Gif }
pub struct TimeRange { pub from_us: u64, pub to_us: u64 } // from_us < to_us <= duration (or the loop period)
pub enum TileDataMode { Resolved, ResolvedAndIntent }      // §3.2
pub struct SceneDataParts { pub tile_layers: bool, pub objects: bool, pub timeline: bool, pub markers: bool, pub properties: bool, pub colliders: bool }
```

Derived paths (extending `compile-pipeline.md` §5): `SceneImage` `{t}.png`; `SceneSequence` `{t}/{frame:W}.png`, `{t}.png` (APNG) or `{t}.gif`; `SceneSheet` `{t}.png` and `{t}.json`; `SceneData` `{t}/scene.json` and, for `Resolved*`, `{t}/tiles/{layer_slug}.bin`. The target labels are `sceneimage`, `scenesequence`, `scenesheet`, `scenedata`, `atlasset` with the position suffix.

## 2. Rendering scene images

A scene frame is `render(scene_pose(scene, t), camera, art_direction)` by `RenderSource::Scene` (`environments/scene-playback.md` §4), a pure function of the stored scene, the time and the settings; every nested scene and instance is resolved first by the evaluation order of `composition.md` §6, so the pixels show overrides, variants and tile resolution as the viewport does. The sheet uses the packing of `atlas-sheet.md` with entries named `<scene name> <time_us>`. A `Gif` sequence requires the render to be quantised by the sprite encoder rules (`gif.partial_alpha` and `gif.palette_reduced` are loss items). The loss report states, for image targets: `scene.structure_flattened`, `scene.tile_rules_resolved`, `scene.collision_dropped`, `scene.custom_properties`, `scene.camera_dropped`, `scene.timeline_baked` (sequence and sheet) — each present only when the scene has that data.

## 3. Structured scene data

`SceneData` writes `scene.json`, a canonical JSON document (the same canonical form as ERF, `runtime-format.md` section 2), so a game can load the structure instead of baked pixels. It is additive to ERF: ERF's own scene schema (`runtime-schema.md`) is unchanged, and `scene.json` carries `"schema": "eidovra.scene/1"` so a reader can ignore unknown future members.

### 3.1 Contents

| Member | Written when | Content |
|---|---|---|
| `grid` | `tile_layers` | per layer: grid kind, cell size, orientation, stagger, side, origin, layer order |
| `tilesets` | `tile_layers` | per tileset: the exported atlas entry names and rectangles of each tile id (the same names as an atlas export of the kit's tilesets) |
| `layers` | `tile_layers` | per layer: size, opacity, offset, `chunks` (§3.2) |
| `objects` | `objects` | the **resolved** objects of the scene: id, name, kind, parent, transform (exact numbers as canonical decimals), asset reference by exported name, visibility, resolved `props` |
| `nested` | `objects` | nested scenes are listed with their resolved objects flattened under a path prefix `<nested id>/...` and the stored reference as `source` so a reader can rebuild the hierarchy |
| `timeline` | `timeline` | duration, loop mode, rate, tracks with their keys, referenced clip names |
| `markers` | `markers` | name and time of each marker |
| `colliders` | `colliders` | the collider shapes of objects and tile layers (`environments/scene-editing.md` §3, `tile-layers.md` `qry:tilelayer.colliders`) |
| `properties` | `properties` | the custom properties of the scene |

Overlays and lineage are **resolved**: `scene.json` holds the values that the evaluation order yields, never the override entries, so a reader needs no inheritance logic (an overlay or variant is an authoring concept). An orphaned override entry is not written; it is reported as a warning diagnostic `override_orphaned` with its path.

### 3.2 Tile data

`Resolved` writes, per layer, `tiles/{layer_slug}.bin`: for each non-empty chunk (ascending `(row, col)`), the chunk key and `16*16` little-endian `u32` tile ids, `0xFFFF_FFFF` for empty, flip flags in the high three bits (`environments/tile-layers.md` §2). `ResolvedAndIntent` additionally writes the terrain intent per cell (`terrain id`) and the kit's rule table in `tilekit.json`, so an engine with a run-time resolver can re-resolve edited cells. Both are lossless of the resolved tiles; `Resolved` drops intent and rules (loss item `scene.tile_rules_resolved` when the target is not `SceneData`; for `SceneData` with `Resolved` it is reported with weight equal to the intent cell count).

### 3.3 Determinism

Member order, number formatting and the chunk order are fixed; the output depends only on the stored scene, the resolved kit, the time zero pose and the profile; equal inputs give equal bytes on native and wasm32.

## 4. Requirements

### REQ-EXP-190 — Scene images render the resolved scene
- **Statement:** `SceneImage`, `SceneSequence` and `SceneSheet` output the canonical render of the evaluated scene, nested scenes and overrides included; sequence times follow the contract; output is deterministic.
- **Priority:** must

#### AC-EXP-190.1 — Image equals the viewport render
- **Criterion:** For a fixture scene with a nested scene, an instance override, a variant and a tile layer, `SceneImage` at time 0 through the camera equals the canonical render of the same pose pixel for pixel, and the bytes are identical on native and wasm32.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scene_nested_override_variant_tiles"), time_us(0), camera("main")].
golden := stored_golden_image(criterion("AC-EXP-190.1")).
tolerance := exact.
```

#### AC-EXP-190.2 — Sequence frames
- **Criterion:** For a looping scene of duration 1 s at 12 fps the sequence has 12 frames at the times `round_half_up(k*1000000/12)`, the last frame is not equal to the first, and an empty range returns `err:export.frames_empty`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [looping_scene(duration_us: 1000000)].
do := [export_sequence(fps: 12), export_sequence_empty_range()].
expect := [frame_count(1) == 12, frame_times(1) == round_half_up_series(12), frame_differs(1, 11, 0), error_code(2) == "export.frames_empty"].
```

### REQ-EXP-191 — Scene data is resolved, lossless of what it carries and additive
- **Statement:** `scene.json` carries the resolved objects, tile layers, timeline, markers, colliders and properties without overlay entries; reading it back reproduces the resolved scene exactly; ERF is unchanged.
- **Priority:** must

#### AC-EXP-191.1 — Resolved scene round trip
- **Criterion:** For 1,000 generated scenes with nesting depth up to 4, overlays, variants and tile layers of every grid kind, the scene reconstructed from `scene.json` by the reference reader equals the resolved scene (objects, transforms, properties, tile ids, timeline, markers), and `scene.json` holds no override entry.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_scenes(1000)].
forward := [export_scene_data(all_parts, "ResolvedAndIntent")].
backward := [read_scene_data_with_reference_reader()].
expect := [resolved_scene_equal, no_override_entries_in_output, erf_schema_unchanged].
```

#### AC-EXP-191.2 — Orphans reported
- **Criterion:** A scene with 3 orphaned override entries exports with 3 diagnostics `override_orphaned` carrying the paths, and none of the entries appears in `scene.json`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_orphaned_entries(3)].
do := [export_scene_data()].
expect := [diagnostics_named(1, "override_orphaned") == 3, entries_in_output == 0].
```

### REQ-EXP-192 — Tile data for engines
- **Statement:** Tile chunks are written in the fixed binary layout with flips; `ResolvedAndIntent` carries intent and rules; tile names resolve to atlas entries.
- **Priority:** must

#### AC-EXP-192.1 — Tile layout and names
- **Criterion:** For 500 generated layers, every written chunk decodes to the layer's resolved tile ids and flip flags, chunk order is ascending, and every tile id's name resolves to an entry of the exported atlas of the tilesets.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, tile_layer_case, holds(exp.decoded_chunks(L) == exp.resolved_tiles(L)) & holds(exp.chunk_order_ascending(L)) & holds(exp.tile_names_resolve(L))).
evidence := sampled(gen.TileLayerCase, 500).
```

### REQ-EXP-193 — Loss is explicit for scene targets
- **Statement:** Scene image, sequence and sheet targets report the structure they cannot carry, per §2; `SceneData` reports nothing it carries and only the stated tile loss.
- **Priority:** must

#### AC-EXP-193.1 — Loss per target kind
- **Criterion:** For a scene with nesting, tile rules, colliders, custom properties, a camera and a timeline, the loss categories reported equal `{structure_flattened, tile_rules_resolved, collision_dropped, custom_properties, camera_dropped}` for `SceneImage`, add `timeline_baked` for `SceneSequence` and `SceneSheet`, and for `SceneData` with all parts and `ResolvedAndIntent` the report is empty.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [rich_scene].
do := [preview_loss("SceneImage"), preview_loss("SceneSequence"), preview_loss("SceneSheet"), preview_loss("SceneData all ResolvedAndIntent")].
expect := [categories(1) == image_set, categories(2) == image_set_plus_timeline, categories(3) == image_set_plus_timeline, categories(4) == []].
```

### REQ-EXP-194 — Scene export bounds
- **Statement:** Scene exports respect size and count limits and stay responsive.
- **Priority:** should

#### AC-EXP-194.1 — Limits
- **Criterion:** A `SceneSize::Fixed` side above 8,192 returns `err:export.target_invalid`; a sequence over 4,096 frames returns `err:export.resource_limit`; `SceneData` of a 4,194,304-cell layer completes within 2,000 ms at the 95th percentile of 10 runs on HW-A.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-TILE-L".
hardware := "HW-A".
percentile := 95.
threshold := 2000.
runs := 10.
```

## 5. Tests

### TEST-EXP-190 — Scene image suite
- **Verifies:** AC-EXP-190.1, AC-EXP-190.2, AC-EXP-194.1
- **Method:** golden render of the fixture; integration test of sequence times and limits; the performance regression.

### TEST-EXP-191 — Scene data suite
- **Verifies:** AC-EXP-191.1, AC-EXP-191.2, AC-EXP-192.1, AC-EXP-193.1
- **Method:** round-trip over generated scenes with the reference reader; property test of tile chunks; integration tests of orphans and loss categories.
