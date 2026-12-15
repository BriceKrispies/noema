# Pixel-art 3D rendering: cameras, presets, directional sets, mixed 2D and 3D, reference renders

Owner: REN. Identifiers REQ-REN-1400..1419, INV-REN-1400, TEST-REN-1400. Decisions: ADR-1407 (camera presets are values), ADR-1408 (directional sets are groups of bindings with a view yaw). Perspective in rendered pixels was owner-decided on 2026-12-12 (ADR-1517); the saved form of the yaw field is owner-decided in ADR-1519. Frontend: `frontend/workspaces/three-d.md`, `frontend/panels/gen-camera-presets.md`, `frontend/panels/gen-directional-sprites.md`, `frontend/panels/gen-viewport-3d.md`.

**Shared model (WG-6849 integration, ADR-1513).** A render baked to layers or sheets carries a `BakeStamp`, and a re-render keeps manual pixels by the re-bake cases of `architecture/derived-content.md` §6.5. A directional set has one binding per direction, so each direction has its own frame identity and corrections (§6.2 there).

## 1. What already answers the brief

The canonical renderer already renders to a pixel grid that is independent of the viewport (`camera.md` section 2, INV-REN-051), is palette-constrained (`output-outlines-transparency.md` section 1, ART ramps and bands), shades in palette bands with ordered dither and surface-anchored patterns (ART `pixel-rules.md`), draws pixel-aware outlines without removing coverage (INV-REN-042) and composes manual corrections over a render as EDIT tier-4 pixel overlays (`composition.md` section 2.4). This file does not restate them. It adds what the 3D workspace still lacks.

| Brief bullet | Where it is answered |
|---|---|
| Orthographic cameras | existing `Projection` (`Front`, `Axonometric`) |
| Configurable isometric projections | section 2 (`IsoSpec`) |
| Perspective cameras | section 3 (`ProjectionFamily::Perspective`, ADR-1517) |
| Reusable camera presets | section 4 |
| Pixel resolution independent of viewport resolution | `Camera.view_width`, `view_height`; INV-REN-051; viewport zoom is `display_zoom` only |
| Palette-constrained rendering, pixel-aware lighting, outlines, dithering | existing ART rules; additional lights in `material-lighting.md` |
| Importing models, hierarchies, modifiers, 3D skeletal animation | `geometry/model-import.md`, RIG and ANI (existing) |
| Directional sprites (4, 8, arbitrary) | section 5 |
| Mixed 2D and 3D, depth-aware compositing | section 6 |
| 3D reference layers | section 7 |
| Baking into editable pixels and sprite sheets, manual correction | section 8 |

## 2. Configurable isometric projections

```rust
pub enum IsoSpec {
    /// Named presets: Dimetric2to1 (existing default), TrueIsometric (pitch pi/6), Military, Oblique { cabinet: bool }, Front.
    Preset(IsoPreset),
    /// Angles of the view: `yaw` about world Y (0 = the default dimetric heading), `pitch` elevation of the view above the ground plane, in (0, pi/2) radians (the panel shows degrees and converts at the edge).
    Angles { yaw: f64, pitch: f64 },
    /// Pixel-exact slope of ground X: `run` pixels right per `rise` pixels down (1 <= rise <= run <= 16), so ground lines are clean pixel stairs; Z mirrors X.
    Slope { run: u8, rise: u8 },
}
```

### type:IsoPreset

- **Owner:** REN

```rust
pub enum IsoPreset { Dimetric2to1, TrueIsometric, Military, Oblique { cabinet: bool }, Front }   // Dimetric2to1 is the existing default; TrueIsometric is pi/6 radians
```

`qry:camera.iso_projection(IsoSpec) -> Projection` is the pure map to the existing `Projection`. `Slope` gives `ground_x = (1, rise / run)`, `ground_z = (-1, rise / run)`, `vertical = 1`, exactly representable at power-of-two `ppm` when `run` is a power of two (otherwise the result reports `exact = false`). `Angles` gives `ground_x = (cos(yaw), sin(yaw) * sin(pitch))`, `ground_z = (-sin(yaw), cos(yaw) * sin(pitch))`, `vertical = cos(pitch)` in f64 with libm, then validated by `validate_projection` (`projection.md` section 4). `TrueIsometric` is `Angles { yaw: 45, pitch: 35.264389682754654 }`. Applying a result is `cmd:camera.set` (existing). The result is a `Projection` value; no new projection family exists for isometric.

### REQ-REN-1400 — Isometric specifications produce valid projections

- **Statement:** For every `IsoSpec` whose fields are in range, `qry:camera.iso_projection` returns a projection accepted by `validate_projection`; `Slope { run: 2, rise: 1 }` equals the default `Dimetric2to1` projection field by field; out-of-range fields return `err:camera.invalid_projection`.
- **Priority:** must

#### AC-REN-1400.1 — Slope 2:1 is the default

- **Criterion:** `qry:camera.iso_projection(Slope { run: 2, rise: 1 })` equals `Dimetric2to1` in all five scalar fields, and for 1,000 generated in-range specs the result validates.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(ren.iso_projection(Slope(2, 1)) == ren.dimetric_2_to_1())
        & all(Spec, ren.iso_spec_in_range, holds(ren.projection_valid(ren.iso_projection(Spec)))).
evidence := [concrete, sampled(gen.IsoSpecInRange, 1000)].
```

## 3. Perspective

Perspective cameras are allowed in canonical pixels (owner-decided 2026-12-12, ADR-1517, contracts section 7.3 amended). A camera whose `Projection.family` is `Perspective` renders by the integer pipeline of section 3.1, which `projection.md` section 2.3 states step by step with its validation (check 8 of section 4) and its criteria (REQ-REN-1430..1433). The 3D workspace's free inspection view is a different thing and stays session state:

- `PerspectiveView { fov_y, near, far }` of the free view is **viewport-only session state** (no document field, no effect on any canonical output), validated: `fov_y` in `[10, 120]` degrees (a viewport-state value in degrees at the UI edge, not a stored angle; the canonical camera's `fov_y` is in radians, `projection.md` section 1), `0 < near < far <= 10000` m. It never occurs in a `RenderRequest` (INV-REN-1400). A canonical perspective camera is edited as the `perspective` member of a binding camera's projection (`cmd:camera.set`), and the free view can copy its values (a UI action, not a document link).
- Every statement in this file written for `Projection` applies to a perspective projection, except object-origin snapping (not applied) and the integer-zoom note of section 4, which concerns the finished image.

### 3.1 Semantics

Vertices are transformed in f64 (no FMA) by the view matrix of the camera pose and divided by `w`; screen positions are rounded half to even to 1/256 pixel and depth to `2^-16` m; coverage uses the existing top-left integer edge rule; attributes interpolate perspective-correctly as `(a/w) / (1/w)` with `a/w` and `1/w` carried in Q32.32 integers and divided in `i128` with half-even rounding; near-plane clipping is Sutherland-Hodgman against `z = near` before projection, in vertex order. The key light shadow map remains orthographic. Outlines, dither and bands are screen-space ART rules and unchanged. The normative text is `projection.md` section 2.3; this paragraph is its summary.

## 4. Camera presets

```rust
pub struct CameraPreset {
    pub id: Id<CameraPreset>,            // library id, prefix `cpr_` (request to DATA)
    pub name: SmolStr,                   // [a-z0-9][a-z0-9_-]{0,63}, unique in the project library
    pub projection: Projection,          // validated
    pub view_width: u32, pub view_height: u32,    // 1..=4096
    pub pixels_per_metre: Option<f64>,   // advisory; applying a preset never changes the art direction
    pub iso: Option<IsoSpec>,            // the specification the projection came from, kept for editing
    pub tags: Vec<SmolStr>,
}
```

A preset is a value in the project library (ADR-1407). Applying it **copies** its fields into the target `Camera` or binding (`cmd:camera.preset_apply`); there is no reference from a camera to a preset, so contracts section 3.1 ("no table of cameras") still holds: the library holds named values, not the cameras in use. The shipped presets are `dimetric-2-1`, `isometric-true`, `isometric-slope-2-1`, `military`, `oblique-cabinet`, `front`, `top-down` (`Angles { yaw: 0, pitch: 89.9 }`) and `perspective-40` (`Perspective40` of `projection.md` section 1.1).

### REQ-REN-1401 — Presets are validated values and applying copies

- **Statement:** `cmd:camera.preset_create` and `cmd:camera.preset_update` store a preset only when its projection validates and its size is in range; `cmd:camera.preset_apply` sets the target camera's projection, `view_width` and `view_height` to the preset's and changes nothing else; later preset edits never change cameras that applied it.
- **Priority:** must

#### AC-REN-1401.1 — Apply is a copy

- **Criterion:** After applying preset `isometric-true` to a binding camera and then updating the preset's pitch, the binding camera's projection equals the value at apply time.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("binding-camera-default"), fixture("preset-isometric-true")].
do := [A is ren.apply_preset(Binding, Preset), B is ren.update_preset_pitch(A, Preset, 0.5235987755982988)].
expect := [ren.binding_projection(B) == ren.preset_projection_at_apply(Preset)].
```

## 5. Directional sprite sets

A **directional set** renders one asset (optionally with a clip) from several headings into one sprite.

```rust
pub struct DirectionalSet {
    pub id: Id<DirectionalSet>,           // authored id, prefix `dst_`
    pub name: SmolStr,
    pub asset: Id<Asset>, pub clip: Option<Id<Clip>>,
    pub camera: Camera,                   // shared; display_zoom 1.0
    pub directions: DirectionList,
    pub frames_per_direction: FrameRange, // the clip frames rendered per direction
    pub sprite: Id<Sprite>,               // receives all directions
    pub mirror: Vec<MirrorPair>,          // optional: direction `target` is the horizontal flip of direction `source`
}
pub enum DirectionList {
    Four,                                 // S, E, N, W at yaw 0, 16384, 32768, 49152 (units of 1/65536 turn)
    Eight,                                // S, SE, E, NE, N, NW, W, SW at 8192-unit steps
    Custom { names: Vec<SmolStr>, start_turns: u16, count: u8 },   // count 1..=64, names unique, one per direction
}
pub struct MirrorPair { pub source: SmolStr, pub target: SmolStr }
```

- **View yaw.** The heading of direction `i` is a rotation of the asset about world Y by `yaw_turns = (start + i * round_half_even(65536 / count)) mod 65536`. Counts that divide 65536 are exact; others report `step_rounded`. `RenderSource::Asset` and `BindingSource::Asset` gain the field `yaw_turns: u16` (default 0; owner question WG-6849-gen-4 for the saved form). The rotation is applied about the asset root's world origin after the node transforms and before projection; it enters the request hash, the gather stage (`pipeline.md` section 3) and the `view_hash` inputs. Yaw 0 is today's behaviour.
- **Bindings.** A set owns one `RenderBinding` per rendered direction, each with `BindingSource::Asset { yaw_turns }`, the shared camera, `frame_range` covering that direction's slice of the sprite (`i * F .. (i + 1) * F - 1`, `F` frames per direction) and the same derived layer. Binding frame ranges of one sprite must be disjoint (`err:render.binding_overlap`, new rule of `camera.md` section 5.4).
- **Tags.** Direction `i` has the sprite tag named by its direction name over its frame slice (ASE tags, `cmd:tag.create`).
- **Mirroring.** Listed `mirror` targets are not rendered: their cels are the pixel-exact horizontal flip of the source direction's composed cel (overlays included), reported in the receipt as `mirrored`. It is opt-in; the artist asserts symmetry; nothing is mirrored unless listed.
- **Corrections.** Pixel overlays (EDIT tier 4) anchor per binding and frame, so each rendered direction keeps its own corrections across regeneration. A mirrored cel has no overlay of its own: it follows its source, and editing it asks to detach it first (`cmd:bake.raster_detach`, EDIT).
- **Rendering.** `cmd:render.directional_render` requests `cmd:render.canonical` for every rendered binding; the result is the union of the existing canonical results.

### REQ-REN-1402 — Direction headings are exact and complete

- **Statement:** `Four` yields yaws 0, 16384, 32768 and 49152; `Eight` yields multiples of 8192; `Custom` with count `n` yields `n` distinct yaws `(start + i * round_half_even(65536 / n)) mod 65536`, in direction order, with `step_rounded` when `65536 mod n \== 0`; the number of rendered bindings equals `directions - mirrored`.
- **Priority:** must

#### AC-REN-1402.1 — Yaws

- **Criterion:** For `Four`, `Eight` and the values of `n` in 2..=64 for `Custom` with 3 random starts each (192 sets), the yaw list matches the formula and the binding count equals directions minus mirrored.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Set, ren.direction_set_case,
        holds(ren.yaws(Set) == ren.expected_yaws(Set))
        & holds(ren.rendered_binding_count(Set) == ren.direction_count(Set) - ren.mirrored_count(Set))).
evidence := sampled(gen.DirectionSetCase, 192).
```

### REQ-REN-1403 — Rendering is independent per direction and per frame

- **Statement:** A direction's cels depend only on the asset, the clip frame, the camera, the art direction and the yaw; rendering one direction alone gives the same bytes as rendering the set.
- **Priority:** must

#### AC-REN-1403.1 — Same bytes alone and in a set

- **Criterion:** For the fixture character (8 directions, 6 frames each), each direction's 6 cels rendered alone equal the cels of the set render in 48 of 48 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("character-8-dir-6-frames")].
do := [Whole is ren.render_set(Fixture), Alone is ren.render_each_direction(Fixture)].
expect := [ren.cel_hashes(Whole) == ren.cel_hashes(Alone)].
```

### REQ-REN-1404 — Mirrored directions are exact flips and are reported

- **Statement:** Each mirrored direction's cel is the horizontal flip of its source cel at the same frame; the receipt lists mirrored directions; a mirror pair naming an unknown direction is refused with `err:render.invalid_direction`.
- **Priority:** must

#### AC-REN-1404.1 — Flip

- **Criterion:** For the fixture set with pair `W <- E`, each of 6 W cels equals the horizontal flip of the E cel at the same frame, and the receipt's `mirrored` list is `["W"]`; a pair naming `Q` fails with `err:render.invalid_direction`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ren.mirrored_cels_equal_flips(ren.fixture_mirror_set()))
        & holds(ren.mirrored_list(ren.fixture_mirror_set()) == ["W"])
        & holds(ren.create_error(ren.fixture_mirror_unknown_direction()) == Err("render.invalid_direction")).
evidence := [concrete, concrete, concrete].
```

## 6. Mixed 2D and 3D, depth-aware compositing

A scene (ENV) already holds 3D assets with bands. This section adds 2D sprite placements that take part in depth comparison.

- A scene object whose content is a **sprite** (2D) carries `plane_depth_m: f64` (one depth for the whole sprite) and optionally a **depth channel** (`material-lighting.md` section 2, channel `depth`, decoded by the one rule of `material-lighting.md` section 2.3, `near_m + (v / 255) * (far_m - near_m)` of the group's `DepthRange`, and added to `plane_depth_m`; the sum is quantised once by `raster.depth_units` of `rasterization.md` section 1.2, and no other mapping of the channel exists). Placement fields are requested of ENV (object content kind `Sprite2d`); this file defines their meaning for composition.
- In `RenderSource::Scene` the sprite is rasterised **as a fragment source** at S5: each covered pixel becomes a fragment with the pixel's depth (plane or channel) and its palette colour, entering the same fragment list as translucent surfaces (`output-outlines-transparency.md` section 4), with the same occlusion rule (equal depth is occluded by the earlier object in `object_order`), the same cap of 8 and the same composition at S10. Opaque 2D pixels also write the depth buffer.
- 2D pixels are not shaded by the key light unless the sprite has a normal channel, in which case `material-lighting.md` section 5 applies. Otherwise they are used as painted.
- Depth units and direction follow `projection.md` section 2 (larger depth is nearer).

### REQ-REN-1405 — 2D sprites occlude and are occluded by depth

- **Statement:** For a scene with a 2D sprite at plane depth `d` and a 3D box, every pixel where both cover shows the nearer one by the depth rule, with equal depth showing the later in `object_order` (the rule of `rasterization.md` section 5); a sprite with a depth channel compares per pixel.
- **Priority:** must

#### AC-REN-1405.1 — Occlusion

- **Criterion:** In the fixture with a sprite at `d = 2.0` m and a box spanning depth 1.0 to 3.0 m, the overlap pixels with box depth above 2.0 show the box, those below 2.0 show the sprite, and those equal to 2.0 show the later object in `object_order`, in 100% of overlap pixels.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scene-sprite-box-overlap")].
golden := ["golden/scene-sprite-box-overlap.png"].
tolerance := exact.
```

## 7. 3D reference renders

A **render reference** is a read-only image of a 3D view shown in a sprite editor for manual drawing and tracing. It is not a layer of the sprite and is never exported or flattened.

```rust
pub struct RenderReference {
    pub id: Id<RenderReference>,          // authored id, prefix `rrf_`
    pub sprite: Id<Sprite>,
    pub source: BindingSource, pub camera: Camera, pub frame_range: FrameRange,   // frame f of the sprite shows frame f of the range, clamped
    pub opacity: f64,                     // 0..=1
    pub placement: RefPlacement,          // Behind or AboveAll
    pub visible: bool,
}
```

### type:RefPlacement

- **Owner:** REN

```rust
pub enum RefPlacement { Behind, AboveAll }   // behind the sprite's layers, or above every layer
```

Its pixels are the canonical render of the request (derived store, not the document). The sprite size must equal the camera view size or `err:render.invalid_view`. Tracing is ordinary painting on a normal layer. A request to ASE asks that such a reference be excluded from export, flatten and `sprite.encode`.

### REQ-REN-1406 — Render references never reach output

- **Statement:** A render reference never appears in an export, a flatten, an encode or a layer count; it appears in the viewport with its opacity; deleting its source asset removes it by cascade.
- **Priority:** must

#### AC-REN-1406.1 — Excluded

- **Criterion:** For a sprite with 3 layers and 1 visible render reference at opacity 0.5, the PNG export, the flatten and the layer count equal those of the same sprite without the reference in 3 of 3 checks.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("sprite-3-layers-with-render-reference")].
do := [A is ren.export_png(Fixture), B is ren.flatten(Fixture), C is ren.layer_count(Fixture)].
expect := [A == ren.export_png(ren.without_reference(Fixture)), B == ren.flatten(ren.without_reference(Fixture)), C == 3].
```

## 8. Baking 3D to pixel art, sprite sheets and corrections

| Need | Mechanism (existing unless marked) |
|---|---|
| Bake a render into editable layers | the binding's derived layer plus tier-4 overlays (painting on a derived cel writes a `PixelEdit`, `editor/non-destructive/overrides-commands.md`); destructive copy per frame is `cmd:bake.raster_detach` |
| Bake a range or directional set to plain raster | `cmd:render.detach_range` (new): one history entry applying `bake.raster_detach` to every frame of a binding or set |
| Bake a 3D animation to a sprite sheet | `cmd:render.canonical` over the range, then the export pipeline of EXP (`export/atlas-sheet.md`); a directional set exports with its direction tags |
| Regenerate after changing the 3D source | the next canonical render; overlays reconcile (EDIT); detached frames are skipped |
| Manual correction of rendered output | tier-4 overlays; corrections survive regeneration by anchor reconciliation; frames that cannot reconcile become conflicts (EDIT), never silent loss |

### REQ-REN-1407 — Detaching a range is one history entry

- **Statement:** `cmd:render.detach_range` applies the raster detach to every non-detached frame of the binding or set in one history entry, skips detached frames, and fails atomically with the first error.
- **Priority:** must

#### AC-REN-1407.1 — One entry

- **Criterion:** Detaching a 12-frame binding with 2 frames already detached detaches 10 frames, records 1 history entry, and one undo restores the 10 frames' derived state.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("binding-12-frames-2-detached")].
do := [A is ren.detach_range(Fixture), B is ren.undo(A)].
expect := [ren.detached_count(A) == 12, ren.history_entries_added(A) == 1, ren.detached_count(B) == 2].
```

### INV-REN-1400 — Viewport state never reaches a canonical request

- **Statement:** No field of the 3D workspace's session state (orbit, perspective view, display zoom, overlays, selection) occurs in any `RenderRequest`, request hash or derived-store key.
- **Verification:** static-analysis

```formal
statement := holds(ren.session_fields_in_requests() == 0).
evidence := static("traceability comparison: 3D workspace session fields against RenderRequest fields").
```

### TEST-REN-1400 — Pixel 3D
- **Verifies:** AC-REN-1400.1, AC-REN-1401.1, AC-REN-1402.1, AC-REN-1403.1, AC-REN-1404.1, AC-REN-1405.1, AC-REN-1406.1, AC-REN-1407.1, INV-REN-1400
- **Method:** integration

## 9. Commands and queries

```rust
pub enum CameraCommandAdded {
    PresetCreate { preset: CameraPresetValue },
    PresetUpdate { preset: Id<CameraPreset>, value: CameraPresetValue },
    PresetDelete { preset: Id<CameraPreset> },
    PresetApply { preset: Id<CameraPreset>, target: CameraTarget },
}
pub enum RenderCommandAdded {
    DirectionalCreate { set: DirectionalSetValue },
    DirectionalUpdate { set: Id<DirectionalSet>, value: DirectionalSetValue },
    DirectionalDelete { set: Id<DirectionalSet> },
    DirectionalRender { set: Id<DirectionalSet> },
    ReferenceCreate { reference: RenderReferenceValue },
    ReferenceUpdate { reference: Id<RenderReference>, value: RenderReferenceValue },
    ReferenceDelete { reference: Id<RenderReference> },
    DetachRange { target: DetachTarget },      // Binding(Id<RenderBinding>) or Set(Id<DirectionalSet>)
}
```

### cmd:camera.preset_create — Add a camera preset to the library

- **Satisfies:** REQ-REN-1401
- **Gating:** REQ-REN-1401
- **Effects:** none
- **Limits:** at most 256 presets
- **Payload:** `PresetCreate`.
- **Result:** `{ preset: Id<CameraPreset> }`.
- **Errors:** `err:camera.invalid_projection`, `err:render.invalid_view`, `err:camera.duplicate_name`, `err:camera.limit_exceeded`.
- **Undo:** one entry.
- **Surfaces:** MCP `camera_preset_create`; CLI `eidovra camera preset-create`; UI `ui:panel.gen_camera_presets`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `ren.projection_invalid(Preset)` | `err:camera.invalid_projection` | `REQ-REN-1401` |
| 2 | `ren.view_size_invalid(Preset)` | `err:render.invalid_view` | `REQ-REN-1401` |
| 3 | `ren.preset_name_taken(State, Preset)` | `err:camera.duplicate_name` | `REQ-REN-1401` |
| 4 | `ren.preset_count(State) >= 256` | `err:camera.limit_exceeded` | `REQ-REN-1401` |
| 5 | `true` | `ok(ren.with_preset(State, Preset), Created(ren.next_preset_id(State)), [])` | `REQ-REN-1401` |

### cmd:camera.preset_update — Replace a camera preset

- **Satisfies:** REQ-REN-1401
- **Gating:** REQ-REN-1401
- **Effects:** none
- **Limits:** none
- **Payload:** `PresetUpdate`.
- **Result:** `{}`.
- **Errors:** `err:camera.preset_not_found`, `err:camera.invalid_projection`, `err:render.invalid_view`, `err:camera.duplicate_name`.
- **Undo:** one entry.
- **Surfaces:** MCP `camera_preset_update`; CLI `eidovra camera preset-update`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.preset_exists(State, PresetId)` | `err:camera.preset_not_found` | `REQ-REN-1401` |
| 2 | `ren.projection_invalid(Value)` | `err:camera.invalid_projection` | `REQ-REN-1401` |
| 3 | `ren.view_size_invalid(Value)` | `err:render.invalid_view` | `REQ-REN-1401` |
| 4 | `ren.preset_name_taken_by_other(State, PresetId, Value)` | `err:camera.duplicate_name` | `REQ-REN-1401` |
| 5 | `true` | `ok(ren.with_preset_replaced(State, PresetId, Value), Updated(), [])` | `REQ-REN-1401` |

### cmd:camera.preset_delete — Remove a camera preset

- **Satisfies:** REQ-REN-1401
- **Gating:** REQ-REN-1401
- **Effects:** none
- **Limits:** none
- **Payload:** `PresetDelete`.
- **Result:** `{}`.
- **Errors:** `err:camera.preset_not_found`.
- **Undo:** one entry.
- **Surfaces:** MCP `camera_preset_delete`; CLI `eidovra camera preset-delete`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.preset_exists(State, PresetId)` | `err:camera.preset_not_found` | `REQ-REN-1401` |
| 2 | `true` | `ok(ren.without_preset(State, PresetId), Deleted(), [])` | `REQ-REN-1401` |

### cmd:camera.preset_apply — Copy a preset into a camera

- **Satisfies:** REQ-REN-1401
- **Gating:** REQ-REN-1401
- **Effects:** none
- **Limits:** none
- **Payload:** `PresetApply`.
- **Result:** the `CameraReceipt` of `cmd:camera.set`.
- **Errors:** `err:camera.preset_not_found`, `err:render.invalid_view`, and the codes of `cmd:camera.set` for the target.
- **Undo:** as `cmd:camera.set`.
- **Surfaces:** MCP `camera_preset_apply`; CLI `eidovra camera preset-apply`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.preset_exists(State, PresetId)` | `err:camera.preset_not_found` | `REQ-REN-1401` |
| 2 | `ren.apply_invalid(State, PresetId, Target)` | `err:render.invalid_view` | `REQ-REN-1401` |
| 3 | `true` | `ok(ren.with_camera_from_preset(State, PresetId, Target), Applied(), [])` | `REQ-REN-1401` |

### cmd:render.directional_create — Create a directional set

- **Satisfies:** REQ-REN-1402, REQ-REN-1404
- **Gating:** REQ-REN-1402, REQ-REN-1404
- **Effects:** none
- **Limits:** at most 64 directions, total frames at most 4096
- **Payload:** `DirectionalCreate`.
- **Result:** `{ set: Id<DirectionalSet>, bindings: Vec<Id<RenderBinding>> }`.
- **Errors:** `err:render.invalid_direction`, `err:render.invalid_view`, `err:render.sprite_layer_missing`, `err:render.binding_overlap`, `err:render.limit_exceeded`.
- **Undo:** one entry (set, bindings, tags).
- **Surfaces:** MCP `render_directional_create`; CLI `eidovra render directional-create`; UI `ui:panel.gen_directional_sprites`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `ren.directions_invalid(Set)` | `err:render.invalid_direction` | `REQ-REN-1402` |
| 2 | `ren.set_frames_over_limit(Set)` | `err:render.limit_exceeded` | `REQ-REN-1402` |
| 3 | `ren.set_sprite_size_differs(State, Set)` | `err:render.invalid_view` | `REQ-REN-1402` |
| 4 | `\+ ren.set_sprite_has_derived_layer(State, Set)` | `err:render.sprite_layer_missing` | `REQ-REN-1402` |
| 5 | `ren.set_ranges_overlap(State, Set)` | `err:render.binding_overlap` | `REQ-REN-1402` |
| 6 | `true` | `ok(ren.with_set(State, Set), Created(ren.next_set_id(State), ren.binding_ids(State, Set)), [])` | `REQ-REN-1402` |

### cmd:render.directional_update — Replace a directional set

- **Satisfies:** REQ-REN-1402, REQ-REN-1404
- **Gating:** REQ-REN-1402, REQ-REN-1404
- **Effects:** none
- **Limits:** as create
- **Payload:** `DirectionalUpdate`.
- **Result:** `{ bindings: Vec<Id<RenderBinding>> }`.
- **Errors:** `err:render.directional_not_found` and the codes of create.
- **Undo:** one entry.
- **Surfaces:** MCP `render_directional_update`; CLI `eidovra render directional-update`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.set_exists(State, SetId)` | `err:render.directional_not_found` | `REQ-REN-1402` |
| 2 | `ren.directions_invalid(Value)` | `err:render.invalid_direction` | `REQ-REN-1402` |
| 3 | `ren.set_ranges_overlap(State, Value)` | `err:render.binding_overlap` | `REQ-REN-1402` |
| 4 | `true` | `ok(ren.with_set_replaced(State, SetId, Value), Updated(ren.binding_ids(State, Value)), [])` | `REQ-REN-1402` |

### cmd:render.directional_delete — Remove a directional set

- **Satisfies:** REQ-REN-1402
- **Gating:** REQ-REN-1402
- **Effects:** none
- **Limits:** none
- **Payload:** `DirectionalDelete`.
- **Result:** `{}`; the set's bindings and tags are removed; cels, overlays and the sprite remain as authored data.
- **Errors:** `err:render.directional_not_found`.
- **Undo:** one entry.
- **Surfaces:** MCP `render_directional_delete`; CLI `eidovra render directional-delete`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.set_exists(State, SetId)` | `err:render.directional_not_found` | `REQ-REN-1402` |
| 2 | `true` | `ok(ren.without_set(State, SetId), Deleted(), [])` | `REQ-REN-1402` |

### cmd:render.directional_render — Render every direction of a set

- **Satisfies:** REQ-REN-1403
- **Gating:** REQ-REN-1403
- **Effects:** eff:Job: one canonical render job per rendered binding
- **Limits:** as `cmd:render.canonical`
- **Payload:** `DirectionalRender`.
- **Result:** `{ jobs: Vec<JobId>, mirrored: Vec<SmolStr> }`.
- **Errors:** `err:render.directional_not_found` and the codes of `cmd:render.canonical`.
- **Undo:** none (derived data).
- **Surfaces:** MCP `render_directional_render`; CLI `eidovra render directional-render`; UI Render all directions.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.set_exists(State, SetId)` | `err:render.directional_not_found` | `REQ-REN-1403` |
| 2 | `true` | `ok(State, Rendering(ren.mirrored_names(State, SetId)), ren.canonical_jobs_of_set(State, SetId))` | `REQ-REN-1403` |

### cmd:render.reference_create — Show a 3D view as a reference

- **Satisfies:** REQ-REN-1406
- **Gating:** REQ-REN-1406
- **Effects:** none
- **Limits:** at most 8 references per sprite
- **Payload:** `ReferenceCreate`.
- **Result:** `{ reference: Id<RenderReference> }`.
- **Errors:** `err:render.invalid_view`, `err:render.source_not_found`, `err:render.limit_exceeded`.
- **Undo:** one entry.
- **Surfaces:** MCP `render_reference_create`; CLI `eidovra render reference-create`; UI `ui:control.viewport.three_d_view` (via the form, panel or submenu it opens) Show as reference.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `ren.reference_size_differs(State, Reference)` | `err:render.invalid_view` | `REQ-REN-1406` |
| 2 | `\+ ren.reference_source_exists(State, Reference)` | `err:render.source_not_found` | `REQ-REN-1406` |
| 3 | `ren.reference_count(State, Reference) >= 8` | `err:render.limit_exceeded` | `REQ-REN-1406` |
| 4 | `true` | `ok(ren.with_reference(State, Reference), Created(ren.next_reference_id(State)), [])` | `REQ-REN-1406` |

### cmd:render.reference_update — Change a render reference

- **Satisfies:** REQ-REN-1406
- **Gating:** REQ-REN-1406
- **Effects:** none
- **Limits:** none
- **Payload:** `ReferenceUpdate`.
- **Result:** `{}`.
- **Errors:** `err:render.reference_not_found`, `err:render.invalid_view`, `err:render.source_not_found`.
- **Undo:** one entry.
- **Surfaces:** MCP `render_reference_update`; CLI `eidovra render reference-update`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.reference_exists(State, ReferenceId)` | `err:render.reference_not_found` | `REQ-REN-1406` |
| 2 | `ren.reference_size_differs(State, Value)` | `err:render.invalid_view` | `REQ-REN-1406` |
| 3 | `true` | `ok(ren.with_reference_replaced(State, ReferenceId, Value), Updated(), [])` | `REQ-REN-1406` |

### cmd:render.reference_delete — Remove a render reference

- **Satisfies:** REQ-REN-1406
- **Gating:** REQ-REN-1406
- **Effects:** none
- **Limits:** none
- **Payload:** `ReferenceDelete`.
- **Result:** `{}`.
- **Errors:** `err:render.reference_not_found`.
- **Undo:** one entry.
- **Surfaces:** MCP `render_reference_delete`; CLI `eidovra render reference-delete`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.reference_exists(State, ReferenceId)` | `err:render.reference_not_found` | `REQ-REN-1406` |
| 2 | `true` | `ok(ren.without_reference(State, ReferenceId), Deleted(), [])` | `REQ-REN-1406` |

### cmd:render.detach_range — Detach every frame of a binding or set to plain raster

- **Satisfies:** REQ-REN-1407
- **Gating:** REQ-REN-1407
- **Effects:** none (it composes `cmd:bake.raster_detach` over the range; the renders it copies must exist, else `err:render.not_rendered`)
- **Limits:** frames at most 4096
- **Payload:** `DetachRange`.
- **Result:** `{ detached: u32, skipped: u32 }`.
- **Errors:** `err:render.binding_not_found`, `err:render.directional_not_found`, `err:render.not_rendered`.
- **Undo:** one entry.
- **Surfaces:** MCP `render_detach_range`; CLI `eidovra render detach-range`; UI Bake to pixels.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.detach_target_exists(State, Target)` | `err:render.binding_not_found` | `REQ-REN-1407` |
| 2 | `\+ ren.all_frames_rendered(State, Target)` | `err:render.not_rendered` | `REQ-REN-1407` |
| 3 | `true` | `ok(ren.with_range_detached(State, Target), Detached(ren.detach_count(State, Target), ren.skip_count(State, Target)), [])` | `REQ-REN-1407` |

### qry:camera.iso_projection — Projection of an isometric specification

- **Satisfies:** REQ-REN-1400
- **Gating:** REQ-REN-1400
- **Limits:** none
- **Parameters:** `{ spec: IsoSpec }`.
- **Result:** `{ projection: Projection, exact: bool }`.
- **Errors:** `err:camera.invalid_projection`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.iso_spec_in_range(Spec)` | `err:camera.invalid_projection` | `REQ-REN-1400` |
| 2 | `true` | `ok(ren.iso_projection_with_exactness(Spec))` | `REQ-REN-1400` |

### qry:camera.preset_list — List camera presets

- **Satisfies:** REQ-REN-1401
- **Gating:** REQ-REN-1401
- **Limits:** none
- **Parameters:** `{ tag: Option<SmolStr> }`.
- **Result:** `Vec<CameraPreset>` ordered by name; the shipped presets are always present.
- **Errors:** none.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ren.presets_matching(State, Tag))` | `REQ-REN-1401` |

### qry:render.directional_status — State of a directional set

- **Satisfies:** REQ-REN-1403
- **Gating:** REQ-REN-1403
- **Limits:** none
- **Parameters:** `{ set: Id<DirectionalSet> }`.
- **Result:** per direction `{ name, yaw_turns, rendered: bool, mirrored_from: Option<SmolStr>, frames, stale: bool, overlay_entries: u32, conflicts: u32 }`.
- **Errors:** `err:render.directional_not_found`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.set_exists(State, SetId)` | `err:render.directional_not_found` | `REQ-REN-1403` |
| 2 | `true` | `ok(ren.directional_status_of(State, SetId))` | `REQ-REN-1403` |

## 10. Errors added

| Code | When | Details |
|---|---|---|
| `err:camera.preset_not_found` | unknown preset id | `preset` |
| `err:camera.duplicate_name` | a preset name is taken | `name` |
| `err:camera.limit_exceeded` | more than 256 presets | `max` |
| `err:render.invalid_direction` | a direction list, name or mirror pair is invalid | `reason` |
| `err:render.binding_overlap` | two bindings of one sprite have overlapping frame ranges | `first`, `second` |
| `err:render.directional_not_found` | unknown set id | `set` |
| `err:render.reference_not_found` | unknown reference id | `reference` |
| `err:render.binding_not_found` | unknown binding id (if not already defined by `commands.md` section 4) | `binding` |
| `err:render.not_rendered` | a frame has no canonical render in the derived store | `frame` |

## Terms (WG-6849)

- **Directional set** (`term:directional-set`): A group of render bindings of one asset with integer yaw per direction (4, 8 or custom) and a tag per direction.
- **Camera preset** (`term:camera-preset`): A library value of projection, orientation and pixel scale applied to a binding camera by copy.
- **Render reference** (`term:render-reference`): A hidden layer holding a rendered image of the 3D model, never exported or flattened, used to trace over.
- **Pixel preview** (`term:pixel-preview`): The view of the 3D scene at the configured pixel resolution, integer-scaled for display, beside the free 3D view.
