# Camera, zoom, movement snapping and render bindings

This file specifies `type:Camera`, the zoom model (ADR-0414, amended by ADR-0422), the rules that keep canonical views pixel-aligned
when the camera moves, and the render binding that connects an asset view to a sprite. It is referenced by `projection.md`,
`pipeline.md` (`ViewSpec`) and `commands.md`.

## 1. Camera

### type:ZoomLevel

- **Owner:** REN

```rust
/// Integer zoom for export. Valid values 1..=8 (ADR-0414). Canonical renders never carry a zoom.
pub struct ZoomLevel(pub u8);
```

### type:DisplayZoom

- **Owner:** REN

```rust
/// Display scale for the interactive viewport only. Never reaches RenderRequest or a file. Range `[0.0625, 64.0]` (rulings R5.3):
/// 6.25% to 6400%, the zoom range of pixel editor parity. The pixel-perfect levels are the integers `1..=64`.
pub struct DisplayZoom(pub f64);
```

### type:Camera

- **Owner:** REN

```rust
/// A view placement. `target` is the world point at the centre of the view.
pub struct Camera {
    pub projection: Projection,      // projection.md section 1; the default is DEFAULT_PROJECTION
    pub target: Vec3,                // GEO Vec3, metres, finite
    pub view_width: u32,             // canonical pixels, 1..=4096
    pub view_height: u32,            // canonical pixels, 1..=4096
    pub export_zoom: ZoomLevel,      // applied by the export path only (section 3)
    pub display_zoom: DisplayZoom,   // viewport only; a binding camera stores 1.0
}
```

- `Camera` is a value. Two cameras with equal fields are equal. No table of cameras exists in any document (contracts section 3.1, ADR-0417).
- REN defines no light entity and no light table. The key light is `ArtDirection.light` (ADR-0417). Additional lights are ENV scene objects of
  kind `Light` (ruling R9.1, which supersedes ADR-0132 on this point); they carry no geometry and the canonical renderer does not light with
  them, because a request has no light list (`pipeline.md` sections 2 and 3).
- A binding's camera stores `display_zoom = DisplayZoom(1.0)`; the field exists so that one type serves viewport and binding.
- Defaults: `projection = DEFAULT_PROJECTION` (`projection.md` section 3), `target = (0, 0, 0)`, `view_width = view_height = 256`,
  `export_zoom = ZoomLevel(1)`, `display_zoom = DisplayZoom(1.0)`.

### 1.1 Validation

`fn validate_camera(c: &Camera, ppm: f64) -> Result<ValidCamera, CameraError>` is pure. `ppm` is the effective art direction's
`pixels_per_metre`. Checks run in this order and the first failure is returned:

| Order | Check | Error |
|---|---|---|
| 1 | `view_width` and `view_height` in `1..=4096` | `err:render.invalid_view` |
| 2 | `target` components finite and `|target| <= 2^20` | `err:camera.invalid_projection` (`field = "target"`) |
| 3 | `validate_projection(projection, ppm)` succeeds (`projection.md` section 4) | `err:camera.invalid_projection` or `err:camera.projection_degenerate` |
| 4 | The snapped target raster position `r` (section 4.1, computed with the validated projection) satisfies `|r.x| + 4096 <= 2^30` and `|r.y| + 4096 <= 2^30` | `err:camera.invalid_projection` (`field = "target"`) |
| 5 | `export_zoom.0` in `1..=8` | `err:camera.invalid_zoom` |
| 6 | `display_zoom.0` finite and in `[0.0625, 64.0]` | `err:camera.invalid_zoom` |

Check 2 measures `|target|` as the Euclidean length of the `Vec3` target (the square root of the sum of the squares of its three components, in `f64` under the float rule of `traceability/mechanical-forms.md` section 2); it is a norm, not a per-component bound. Check 4 is the origin bound of `pipeline.md` section 7 check 9, applied to the camera. Every camera that passes check 4 gives a view origin
inside `2^30` for any view of at most 4096 pixels, so no valid camera fails the request validation for its origin (DEF-REN-R1-039).

```rust
pub struct ValidCamera {
    pub camera: Camera,
    pub projection: ValidProjection,     // projection.md section 4
    pub origin: RasterPos,               // section 4.1
    pub snapped_target_depth: f64,       // metres, the depth of the snapped target (ViewSpec.target_depth)
}

pub enum CameraError {
    InvalidView { reason: SmolStr },                  // err:render.invalid_view
    InvalidProjection { field: SmolStr },             // err:camera.invalid_projection
    ProjectionDegenerate,                             // err:camera.projection_degenerate
    InvalidZoom { zoom: f64 },                        // err:camera.invalid_zoom
    ExportTooLarge { width: u64, height: u64 },       // err:camera.export_too_large (returned by the EXP export path, section 2)
    PanOutOfRange { dx: i64, dy: i64 },               // err:camera.pan_out_of_range
}
```

`ValidCamera` is the only form the pipeline accepts; its `origin` is computed by section 4.1.

## 2. Zoom

- **Canonical zoom is always 1.** Stages S0 to S12 run at zoom 1 (`pipeline.md` section 10, INV-REN-011). `ViewSpec` has no zoom field.
- **Export zoom** is an integer `z` in `1..=8`. Each canonical pixel becomes a `z x z` block of equal pixels (nearest neighbour). No
  filtering, blending or fractional scale is used. The export size is `(z * view_width, z * view_height)`. The export is refused with
  `err:camera.export_too_large` when `z * view_width > 16384`, or `z * view_height > 16384`, or `z^2 * view_width * view_height > 2^28`
  (268 435 456 output pixels). The limits are checked before the export stage allocates. The check belongs to the EXP export command, which
  calls it; no command of `commands.md` returns this error.
- **Display zoom** is a factor in `[0.0625, 64.0]` (rulings R5.3, pixel editor parity from 6.25% to 6400%) used by the viewport to place canonical
  pixels on the screen. The integer levels `1..=64` are the pixel-perfect levels: each canonical pixel is an exact block of screen pixels.
  Fractional levels are allowed (ADR-0422, which amends ADR-0414 for the viewport); the viewport then shows nearest-neighbour scaled pixels
  whose edges fall on screen points, so pixels may differ in screen size by one device pixel. Display zoom never changes a buffer or a file.

The zoom checks of section 1.1 (checks 5 and 6) and the pan bound of section 4.2, as functions of the value alone:

```noema camera.value_checks
def camera.validate_export_zoom :: int -> result(bool, str).
def camera.validate_display_zoom :: f64 -> result(bool, str).
def camera.validate_pan :: int -> result(bool, str).
camera.validate_export_zoom(Z) := ( Z < limit.render_export_zoom_min or Z > limit.render_export_zoom_max -> Err("camera.invalid_zoom") ; Ok(true) ).
camera.validate_display_zoom(Z) := ( (\+ f64.finite(Z)) or Z < limit.render_display_zoom_min or Z > limit.render_display_zoom_max -> Err("camera.invalid_zoom") ; Ok(true) ).
camera.validate_pan(D) := ( D > limit.render_pan_max or D < 0 - limit.render_pan_max -> Err("camera.pan_out_of_range") ; Ok(true) ).
```

## 3. Export scaling

```
export_pixel(X, Y) = canonical_pixel(floor(X / z), floor(Y / z))    for X in 0..z*W, Y in 0..z*H
```

`floor` is integer division. Every channel of the canonical output (colour, depth, part, material, normal, uv, coverage) is scaled the same
way. A canonical buffer is never resized in place; the export stage produces a new buffer (EXP).

## 4. Movement and snapping

### 4.1 Target snapping

The canonical view origin is an integer raster position, so that canonical pixel edges land on the raster lattice.

```
r = project(target).raster                                        // f64, projection.md section 2, at ppm
view_origin.x = round_half_even(r.x) - floor(view_width / 2)      // i32
view_origin.y = round_half_even(r.y) - floor(view_height / 2)     // i32
```

`floor(view_width / 2)` and `floor(view_height / 2)` are the centre offsets for odd and even sizes alike: for an odd width the centre pixel is
pixel `floor(width / 2)`. The snapped target is the world point whose raster position is `view_origin + (floor(view_width / 2),
floor(view_height / 2))`, obtained by `M^-1` at the target's depth. Its depth is `ValidCamera.snapped_target_depth`, the `target_depth` of
`ViewSpec`. The render never uses an unsnapped target. The origin satisfies `|view_origin| <= 2^30` by check 4 of section 1.1.

For a `Perspective` projection (ADR-1517) there is no snapping: `view.origin = (0, 0)` and the target is the centre pixel by construction, because the raster position of step 4 of `projection.md` section 2.3 already adds `floor(view_width / 2)` and `floor(view_height / 2)`. Check 4 of section 1.1 is evaluated on the raster extent of the frustum corners at `near` and is satisfied whenever `view_width` and `view_height` are at most `4096`.

### 4.2 Pan

`camera.pan` moves the target by an integer raster delta `(dx, dy)` in canonical pixels:

```
delta_world = M^-1 * (dx, dy, 0)        // projection.md section 2.1, depth component 0
target'     = target + delta_world
```

Because the depth component is zero, a pan keeps the target's depth. (A `Perspective` camera pans by `projection.md` section 2.3, last paragraph.) The integer delta keeps the snapped origin on the lattice after
snapping. `|dx|, |dy| <= 2^20`, otherwise `err:camera.pan_out_of_range`.

### 4.3 Viewport movement

Viewport pans may be fractional for smooth movement. A fractional pan changes only `target` (a display offset). The canonical render of the
same camera is taken after section 4.1, so it is always pixel-aligned.

### 4.4 Object placement

Object origins are snapped by `projection.md` section 6 and only in the render. The camera snapping above does not move objects, and no stored
position changes.

## 5. Render binding

A **render binding** connects an asset view to a sprite (`contracts.md` section 3.1). The sprite's derived layers receive the canonical
render. The binding also hosts the pixel overrides of EDIT: the Active pixel entries of its frames are composed over the render as tier 4
(`composition.md` section 2.4). Those entries are EDIT values; no binding command writes them.

### type:RenderBinding

- **Owner:** REN

```rust
/// A connection from an asset or scene view to a sprite, stored in the document. The camera is inline: a binding owns its camera, and no
/// other value refers to it; DATA reference row R15 (`data-model/references.md`) must be withdrawn to match.
pub struct RenderBinding {
    pub id: Id<RenderBinding>,        // authored id (DATA prefix table: `rbd_`)
    pub sprite: Id<Sprite>,           // ASE; receives the derived layers (section 5.4)
    pub source: BindingSource,        // section 5.3, type:BindingSource; its clip and scene references are the only other references of the binding
    pub camera: Camera,               // this camera; display_zoom fixed at 1.0
    pub frame_range: FrameRange,      // sprite frames the render produces (section 5.2)
    pub output: RenderOutputSpec,     // pipeline.md section 2
    pub shadows: bool,                // RenderRequest.shadows of every frame (lighting-shadows.md section 2); stored, so the request hash is determined by the binding
    pub detached_frames: OrdSet<u32>, // frames detached to plain raster by bake.raster_detach (EDIT, ADR-0506); REN-1 of EDIT
    /// Added by WG-6849 (pending OQ-6849-anim-1, ADR-1516). Maps a sprite frame to the source time of the asset clip (`animation/pixel-bake.md` §2). Default: origin 0, speed 1000.
    pub time_map: FrameTimeMap,
    /// Added by WG-6849 (pending OQ-6849-anim-1). Per sprite frame, the content hash of the source the artist last accepted over a drifted correction (derived-content.md §6.3). Empty by default.
    pub accepted_sources: OrdMap<u32, ContentHash>,
}
```

The key light is not a property of the binding: it is `ArtDirection.light` of the effective art direction (ADR-0417).

`detached_frames` holds the frame indices (sprite frame numbers, each inside `frame_range`) whose procedural render has been replaced by a
plain raster cel. A detached frame is not rendered procedurally: `cmd:render.canonical` skips it and `qry:render.cache_status` reports it
with no request hash (`commands.md` section 3). A binding whose frame range no longer contains a detached frame keeps the entry only while
the frame exists. Validation checks every entry against `frame_range`; the frame-removal outcome of EDIT reconciliation (`FrameRemoved`) governs
the pixel entries of a removed frame.

### type:FrameRange

- **Owner:** REN

```rust
/// Inclusive frame range of the sprite, 0-based frame indices (last < frame count). first <= last; the range length is at most 4096.
pub struct FrameRange { pub first: u32, pub last: u32 }
```

- One render per frame of `frame_range`. Each frame's `RenderSource.time` is the frame's start time in the sprite's timeline (ASE frame
  durations in milliseconds, converted to `TimeUs` by ANI). A stored binding holds no time (section 5.3, type:BindingSource), so the time exists only in the
  requests built from it. The frame index does not select a clip.
- The binding is a document value and is undoable through `render.binding_*` commands (`commands.md`).
- Deleting a referenced asset removes the binding by cascade. Deleting the sprite, a clip or a scene that a binding references is refused
  (reference rule Reject of DATA, `data-model/references.md`), because the sprite holds the override layers and the clip and scene are
  inputs the author still needs to see. This is the policy of REQ-REN-064 (`commands.md` section 5).
- No render is stored in the document. A binding is a value; its renders are derived-store entries keyed by request hash.

### 5.1 Chains and derived layers

A binding of `n` frames is a chain of `n` requests (ADR-0418). Frame `f` of the chain has the request
`RenderRequest { ..., temporal: hash(request of frame f-1) or None for f = first }`. Every request hash of the chain is therefore known from
the binding value and the art direction hash, before any render runs.

The sprite's derived layer for frame `f` holds the content hash of that frame's request. This reference lives in the `derived` layer, not in
the project layer (contracts.md section 3): the project stores the binding, and the derived layer stores the hashes. Changing any field of
the binding, the scene, the source or the art direction hash changes the request hashes, so the derived layers become stale and are rendered
again (`performance/` owns the policy).

### 5.2 Missing hashes

When a derived-store entry named by a derived layer is absent, the derived layer reports `absent` through `qry:render.cache_status`, and the
viewport and the exporter request a canonical render of that frame with `cmd:render.canonical`. A missing entry is never an error for the
user; it is a cache miss that the next render fills.

### 5.3 View identity inputs (EDIT, REN-3)

The view identity `view_hash(binding)` and the `ViewState` record are owned by EDIT (`editor/non-destructive/model.md` section 9.1 and
`reconciliation.md` section 2). REN supplies every input that EDIT's identity reads, and no other field:

| Input | REN value | Source |
|---|---|---|
| `ViewSpec` | `ViewSpec` of the binding's camera (`pipeline.md` section 2) | this file, sections 1 and 4 |
| `Camera` | the binding's `Camera`, with `display_zoom = DisplayZoom(1.0)` | section 1 |
| `Projection` | `Camera.projection` | `projection.md` section 1 |
| sprite id and colour mode | `RenderBinding.sprite` and the colour mode of that sprite | ASE (`Sprite`) |
| identity of `RenderSource` | `Asset`: `asset`, `pose` (content hash) and `clip` (`Option<Id<Clip>>`); `Scene`: `scene` and `bands` | `pipeline.md` section 2 |

The clock time of `RenderSource` (`time`) is not an input, so a change of clip time leaves the identity unchanged. The `recording` of
`RenderSource::Asset` is not named by the view identity; it is part of `RenderRequest.source` and therefore of the request hash. The frame count is not an
input either (EDIT `model.md` section 9.1). The `ViewState` fields that REN supplies are `view_width = Camera.view_width`,
`view_height = Camera.view_height`, and `frame_count`, the number of frames of the bound sprite (ASE `Sprite`). REN defines no other view field,
and REN does not define the `ViewState` type, which belongs to EDIT. EDIT's `view_hash` rule names the asset, pose and clip identities of
`RenderSource` only; whether the scene identity of a `Scene` source belongs in it is raised to EDIT as DEF-EDIT-R3-260, together with the record
of this answer in `editor/non-destructive/_interfaces.md`.

### type:BindingSource

- **Owner:** REN

```rust
/// The source of a stored render binding: `RenderSource` (pipeline.md section 2) without its clock time. Each frame's request takes
/// `time` from the frame's start time (section 5, FrameRange). A stored binding holds no time, so two bindings cannot differ only in a time.
pub enum BindingSource {
    Asset { asset: Id<Asset>, pose: Option<ContentHash>, clip: Option<Id<Clip>>, recording: Option<ContentHash>, outfit: Option<Id<SkinSet>>, slot_choices: OrdMap<Id<Slot>, SlotChoice> }, // `outfit` and `slot_choices` added by WG-6849 (ADR-1516, ADR-1519; rigging/outfits.md §3 row 2: per-slot choices beat the set; omitted when empty)
    Scene { scene: Id<Scene>, bands: BandSelectionSet },
}
```

### 5.4 Sprite contract (both source kinds)

The sprite `RenderBinding.sprite` receives the derived layers of every render of the binding. The contract is the same for `RenderSource::Asset`
and `RenderSource::Scene`: a scene render is one image of the scene in all bands (`BandSelectionSet::All`) or in one band
(`BandSelectionSet::One`), written to the sprite exactly as an asset render is (`pipeline.md` section 2). A binding is valid only when its
sprite satisfies these rules, checked by `render.binding_create` and `render.binding_update`, in this order:

| Order | Rule | Error |
|---|---|---|
| 1 | Canvas size: the sprite's width and height equal `Camera.view_width` and `Camera.view_height`. Every derived cel then aligns with the canonical view, and ASE refuses any canvas-size change of a bound sprite (ADR-0486). | `err:render.invalid_view` with `reason = "sprite_size"` |
| 2 | Frames: the sprite has a frame for every index of `frame_range`, that is `frame_range.last` is below the sprite's frame count. | `err:render.invalid_view` with `reason = "frames_missing"` |
| 3 | Derived layer: the sprite holds at least one image layer with the derived flag of ASE (REQ-ASE-213). That layer is created by ASE's `cmd:image.create_derived_layer` (REQ-ASE-262, `editor/pixel-editor/selection/derived-layers.md` section 4), which must run before `cmd:render.binding_create`; `cmd:render.binding_create` never creates the layer. Frame `f` of the binding records the request hash of frame `f` in that layer (section 5.1); no pixel of a render is written into an ASE cel. | `err:render.sprite_layer_missing` |

The sprite's frame durations are not changed by a render. A sprite that fails any rule is never bound: the binding command is refused and the
document is unchanged.

## 6. Undo

Binding changes are document changes and undo through PER revisions. Viewport camera changes are `ui` state and are not undoable
(contracts.md section 3). A camera change that belongs to a binding is undoable. `detached_frames` changes only through EDIT's
`bake.raster_detach` and are undone with it (EDIT `bake.md` section 6).

## 7. Requirements

### REQ-REN-050 — Integer zoom for canonical and export output

- **Statement:** Canonical output SHALL be at zoom 1; export SHALL scale by an integer `z` in `1..=8` by nearest-neighbour replication, and
  fractional zoom SHALL NOT alter any canonical buffer or exported file.
- **Priority:** must

#### AC-REN-050.1 — Export block replication

- **Criterion:** For a canonical 3 x 2 buffer and `z = 4`, the export is 12 x 8 and every export pixel equals the canonical pixel
  `(floor(X/4), floor(Y/4))` (all 96 export pixels checked).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(camera.export_size(canonical_buffer(3, 2), 4) == pair(12, 8))
    & all(P, export_pixel_96, holds(camera.export_pixel(canonical_buffer(3, 2), 4, P)
        == camera.canonical_pixel(canonical_buffer(3, 2), int.floor_div(x(P), 4), int.floor_div(y(P), 4)))).
evidence := [concrete, exhaustive].
```

#### AC-REN-050.2 — Zoom bounds

- **Criterion:** `export_zoom` values `0` and `9` return `err:camera.invalid_zoom`; values `1` and `8` validate.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(camera.validate_export_zoom(0) == Err("camera.invalid_zoom"))
    & holds(camera.validate_export_zoom(9) == Err("camera.invalid_zoom"))
    & holds(camera.validate_export_zoom(1) == Ok())
    & holds(camera.validate_export_zoom(8) == Ok()).
evidence := [concrete, concrete, concrete, concrete].
```

#### AC-REN-050.3 — Export size limit

- **Criterion:** A 4096 by 4096 canonical view at `z = 8` returns `err:camera.export_too_large` (32768 by 32768 exceeds 16384); a 2048 by 2048
  view at `z = 4` (8192 by 8192, `2^26` pixels) validates; a 2048 by 2048 view at `z = 8` (16384 by 16384, `2^28` pixels) validates.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(camera.validate_canonical(canonical_view(4096, 4096), 8) == Err("camera.export_too_large"))
    & holds(camera.validate_canonical(canonical_view(2048, 2048), 4) == Ok())
    & holds(camera.validate_canonical(canonical_view(2048, 2048), 8) == Ok()).
evidence := [concrete, concrete, concrete].
```

### REQ-REN-051 — Display zoom is viewport-only

- **Statement:** `DisplayZoom` SHALL be valid in `[0.0625, 64.0]`, SHALL be finite, and SHALL NOT be accepted by any `RenderRequest` path.
- **Priority:** must

#### AC-REN-051.1 — Display zoom out of range

- **Criterion:** `DisplayZoom` values `0.0624`, `64.01`, `NaN` return `err:camera.invalid_zoom`; `0.0625`, `1.5`, `64.0` validate, and the
  integer levels `1..=64` all validate (`1.5` is valid for display only).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(camera.validate_display_zoom(0.0624) == Err("camera.invalid_zoom"))
    & holds(camera.validate_display_zoom(64.01) == Err("camera.invalid_zoom"))
    & holds(camera.validate_display_zoom(f64.nan()) == Err("camera.invalid_zoom"))
    & holds(camera.validate_display_zoom(0.0625) == Ok())
    & holds(camera.validate_display_zoom(1.5) == Ok())
    & holds(camera.validate_display_zoom(64.0) == Ok())
    & all(L, display_zoom_level_1_to_64, holds(camera.validate_display_zoom(level_value(L)) == Ok())).
evidence := [concrete, concrete, concrete, concrete, concrete, concrete, exhaustive].
```

### REQ-REN-052 — Target snapping and integer pan

- **Statement:** The canonical view origin SHALL be integer, computed by section 4.1, and pan SHALL move the target by an integer canonical-pixel
  delta through section 4.2 with depth preserved.
- **Priority:** must

#### AC-REN-052.1 — Origin is integer

- **Criterion:** For 10 000 pseudo-random targets with `|target| <= 1000` (`Seed(52)`), `view_origin` is an `i32` pair and
  `round_half_even(r.x) - floor(w/2)` equals it exactly, for odd and even widths alike.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, camera_origin_case,
        holds(i32.fits(x(camera.view_origin(C))) and i32.fits(y(camera.view_origin(C)))
              and f64.of_int(x(camera.view_origin(C))) == f64.round_half_even(x(camera.raster_position(C))) - f64.of_int(int.floor_div(view_width(C), 2))
              and f64.of_int(y(camera.view_origin(C))) == f64.round_half_even(y(camera.raster_position(C))) - f64.of_int(int.floor_div(view_height(C), 2)))).
evidence := sampled(gen.CameraOriginCase, 10000, "52").
```

#### AC-REN-052.2 — Pan preserves depth

- **Criterion:** For `DEFAULT_PROJECTION` and 1 000 random integer pans with `|dx|, |dy| <= 1000`, the depth of the target after pan equals the depth
  before within `1e-12` metres.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(Q, camera_pan_case,
        holds(f64.abs(camera.target_depth(projection.default(), camera.panned_case(projection.default(), Q)) - camera.target_depth(projection.default(), camera.start_of(Q))) =< 1.0e-12)).
evidence := sampled(gen.CameraPanCase, 1000).
```

#### AC-REN-052.3 — Pan out of range

- **Criterion:** `dx = 2^20 + 1` returns `err:camera.pan_out_of_range`, and `dx = 2^20` succeeds.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(camera.validate_pan(1048577) == Err("camera.pan_out_of_range"))
    & holds(camera.validate_pan(1048576) == Ok()).
evidence := [concrete, concrete].
```

#### AC-REN-052.4 — Centre pixel of an odd view

- **Criterion:** For a view of width 5 and height 3 with a target snapped to raster position `(10, 10)`, the snapped target lies on the
  raster position `(10, 10)` (`view_origin = (8, 9)`), which is pixel `(2, 1)` of the view (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(camera.snap_target(canonical_view(5, 3), pair(10, 10)) == pair(10, 10))
    & holds(camera.view_origin(canonical_view(5, 3), pair(10, 10)) == pair(8, 9))
    & holds(camera.view_pixel(canonical_view(5, 3), pair(10, 10)) == pair(2, 1)).
evidence := [concrete, concrete, concrete].
```

### REQ-REN-053 — Binding frame range and validation

- **Statement:** A render binding SHALL carry a valid frame range and a validated camera, and SHALL produce exactly one render per frame of its range.
- **Priority:** must

#### AC-REN-053.1 — Frame range

- **Criterion:** A binding with `first = 5, last = 4` returns `err:render.invalid_view` (reason `frame_range`); `first = 0, last = 4095` validates
  (4096 frames); `last - first + 1 = 4097` returns `err:render.limit_exceeded` with `limit = "frames"`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.validate_frames(5, 4) == Err("render.invalid_view") and render.error_reason(render.validate_frames(5, 4)) == "frame_range")
    & holds(render.validate_frames(0, 4095) == Ok())
    & holds(render.validate_frames(0, 4096) == Err("render.limit_exceeded") and render.error_limit(render.validate_frames(0, 4096)) == "frames").
evidence := [concrete, concrete, concrete].
```

#### AC-REN-053.2 — Sprite contract of a binding (section 5.4)

- **Criterion:** For `ref-scene-basic` with an 8-frame binding of 256 by 256 camera and a Scene or Asset source, four `render.binding_create`
  calls are made: (a) a 256 by 256 sprite with 8 frames and one derived layer succeeds; (b) the same with a 255 by 256 canvas returns
  `err:render.invalid_view` with `reason = "sprite_size"`; (c) a sprite with 7 frames returns `err:render.invalid_view` with
  `reason = "frames_missing"`; (d) a sprite with no derived layer returns `err:render.sprite_layer_missing`. Each refusal leaves the binding
  count and the document unchanged (exact, 4 of 4 cases for each of the two source kinds).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, binding_source_kind, all(D, ref_scene_basic_document,
        holds(render.is_ok(render.binding_create(D, K, render.sprite(256, 256, 8, 1))))
        & holds(render.binding_create(D, K, render.sprite(255, 256, 8, 1)) == Err("render.invalid_view")
                and render.error_reason(render.binding_create(D, K, render.sprite(255, 256, 8, 1))) == "sprite_size"
                and render.document_after(D, K, render.sprite(255, 256, 8, 1)) == D)
        & holds(render.binding_create(D, K, render.sprite(256, 256, 7, 1)) == Err("render.invalid_view")
                and render.error_reason(render.binding_create(D, K, render.sprite(256, 256, 7, 1))) == "frames_missing"
                and render.document_after(D, K, render.sprite(256, 256, 7, 1)) == D)
        & holds(render.binding_create(D, K, render.sprite(256, 256, 8, 0)) == Err("render.sprite_layer_missing")
                and render.document_after(D, K, render.sprite(256, 256, 8, 0)) == D))).
evidence := exhaustive.
```

### REQ-REN-054 — Camera validation depends on the art direction density

- **Statement:** `validate_camera` SHALL take `ppm` from the effective art direction and SHALL refuse a camera whose snapped target is outside the origin
  bound.
- **Priority:** must

#### AC-REN-054.1 — Origin bound at the largest density

- **Criterion:** For a seeded set of 10 000 cameras (`Seed(54)`: targets drawn with `|target| <= 2^20`, projections with `ppm` in `[1, 256]` and
  ground components in `[-8, 8]`, all drawn by `draw_unit_f64`), `validate_camera` succeeds exactly when the projection passes checks 3 and 6 of
  `projection.md` section 4 and the snapped target raster position satisfies check 4 of section 1.1. The count of disagreements is zero (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, camera_sample_case, holds((camera.validate(C) == Ok())
        == (projection.check_passes(camera.projection(C), 3)
            and projection.check_passes(camera.projection(C), 6)
            and camera.target_check_passes(C, 4)))).
evidence := sampled(gen.CameraSample, 10000, "54").
```

## 8. Invariants

#### INV-REN-050 — Canonical origin is integer

- **Statement:** Every `ValidCamera` has an integer `origin` computed by section 4.1; no stage receives a fractional origin.
- **Verification:** static-analysis

```formal
statement := all(C, valid_camera,
        holds(f64.of_int(x(camera.origin(C))) == f64.round_half_even(x(camera.raster_position(C))) - f64.of_int(int.floor_div(view_width(C), 2))
              and f64.of_int(y(camera.origin(C))) == f64.round_half_even(y(camera.raster_position(C))) - f64.of_int(int.floor_div(view_height(C), 2))))
    & all(S, render_stage, holds(render.stage_origin_input_type(S) == "i32_pair")).
evidence := [static("origin of every ValidCamera against camera.md section 4.1"), static("origin input type of every stage")].
```

#### INV-REN-051 — Display zoom never reaches the pipeline

- **Statement:** `RenderRequest` contains no `DisplayZoom` and no zoom of any kind; the only zoom of the system is `ZoomLevel` on export.
- **Verification:** static-analysis

```formal
statement := all(F, render_request_field, holds((\+ render.is_zoom_field(F))))
    & all(Z, zoom_kind_of_system, holds(Z == ExportZoomLevel())).
evidence := [static("RenderRequest fields of camera.md"), static("zoom kinds of the system in camera.md")].
```

## 9. Edge cases

- A target exactly at a half-pixel raster position rounds to even (`projection.md` section 4.1 rule of `round_half_even`).
- A pan of zero is valid and produces the same camera.
- A view of odd width uses `floor(w/2)` for the centre offset, so the centre pixel is `floor(w/2)` (AC-REN-052.4).

## 10. Resource constraints

- A `Camera` is a fixed-size value of under 128 bytes.
- A binding with 4096 frames stores one request hash per frame in the derived layers, not 4096 requests.

## 11. Platform notes

- Camera maths uses `projection.md` section 2 operations only.
- Display zoom is applied by the GPU or egui layer (`gpu-architecture.md`), never by a canonical stage.

## 12. References

- ADR-0414 (integer zoom for canonical output, amended for the viewport by ADR-0422), ADR-0410 (projection, amended by ADR-0422),
  ADR-0417 (one key light, from the art direction), ADR-0418 (chains of request hashes).
- `projection.md` sections 4 and 6, `pipeline.md` sections 2 and 7.
