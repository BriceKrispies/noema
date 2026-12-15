# Render and camera commands and queries

REN owns the namespaces `render` and `camera` (`contracts.md` section 9.1). The former `light` namespace is withdrawn: the key light is the
art direction's `LightConvention`, and its command is ART's `cmd:artdir.*` (ADR-0417). This file defines every command and query of REN, the
errors they return that are not defined by `pipeline.md` section 8, the undo behaviour and the surfaces. MCP tools are generated from these
definitions (ADR-0010), and the CLI forms are generated the same way (`automation/`).

Conventions:

- A command that changes a document is undoable through a PER revision; its undo restores the exact prior value.
- A command that changes only `ui` or `session` state is not undoable (`contracts.md` section 3).
- A command that starts a job returns `Effect::Job` and its result arrives later as `Command::EffectResult` (`contracts.md` section 14). It
  never changes a document by itself.
- Every command that addresses document content carries `document: Id<Document>` in its payload, so routing never searches (rulings-r1 R3.6).
  The commands of this file that do so are the render binding commands, `cmd:render.canonical`, `cmd:render.request_preview` and
  `cmd:camera.snap_target`, and every camera command whose target is a `Binding`, because `CameraTarget::Binding` carries the document too. A command whose `document` is not in the project returns `err:document.not_found` (PER); one whose document is not open returns
  `err:document.not_open` (PER). A viewport camera addresses no document content (`ui` state, `viewport/state.md`) and carries no document.

## 1. Data values used by the commands

### type:CameraTarget

- **Owner:** REN

```rust
/// Reference to a viewport or to a binding camera. The viewport identifier is UI's PanelId.
pub enum CameraTarget {
    Viewport(PanelId),               // UI ViewportState, not undoable
    Binding { document: Id<Document>, binding: Id<RenderBinding> },   // camera.md section 5, undoable; the document holds the binding (R3.6)
}
```

### type:ZoomValue

- **Owner:** REN

```rust
pub enum ZoomValue {
    Export(ZoomLevel),               // integer 1..=8, binding cameras only
    Display(DisplayZoom),            // fractional, viewport cameras only
}
```

### type:RenderBindingValue

- **Owner:** REN

```rust
/// Payload of render.binding_create and render.binding_update: a RenderBinding without its id and without detached_frames.
pub struct RenderBindingValue {
    pub sprite: Id<Sprite>,          // camera.md section 5.4 (sprite contract)
    pub source: BindingSource,       // camera.md section 5.3, type:BindingSource (a RenderSource without its time)
    pub camera: Camera,              // camera.md section 1
    pub frame_range: FrameRange,     // camera.md section 5
    pub output: RenderOutputSpec,    // pipeline.md section 2; its mode is RenderMode::View for a binding
    pub shadows: bool,               // RenderRequest.shadows (lighting-shadows.md section 2)
}
// The stored RenderBinding also has detached_frames (camera.md section 5). It is set only by EDIT's bake.raster_detach, so a
// binding_update takes the stored detached_frames unchanged, and the value above cannot set it.
```

### type:PixelInspection

- **Owner:** REN

```rust
/// Pixel query result for qry:render.inspect_pixel. Every value is read from the stored canonical output.
pub struct PixelInspection {
    pub colour: Rgba8,                       // RAS; the composed colour of the output, alpha 0 when uncovered
    pub palette_index: Option<PaletteIndex>, // RAS; the opaque palette index before fragments, None when uncovered
    pub band: u8,                            // ShadingBuffer.band (ArtPixel band, after hysteresis and dither)
    pub dithered: bool,                      // ShadingBuffer flags bit 2
    pub outlined: bool,                      // ShadingBuffer flags bit 3
    pub depth: u32,                          // DepthImage depth code (rasterization.md section 1.2), NO_DEPTH (0) if uncovered
    pub part: u16,
    pub material: u16,
    pub anchor: Option<SurfaceAnchor>,       // ANCHOR channel (pipeline.md section 2): instance, part, rest-pose texel; None when uncovered
    pub fragments: u8,                       // ShadingBuffer.fragments, visible fragments kept
}
```

The inspected values are those of the request's stored output. They never come from the GPU preview (contracts.md section 13). `depth` needs the
`DEPTH` channel, `part` the `PART` channel, `material` the `MATERIAL` channel and `anchor` the `ANCHOR` channel. The query needs all four channels:
when one is not stored it returns `err:render.channel_absent` with the first missing channel in the order DEPTH, PART, MATERIAL, ANCHOR (section 4).
`band`, `palette_index`, `dithered`, `outlined`, `fragments` and `colour` are always stored.

### type:RenderReceipt

- **Owner:** REN

```rust
/// Receipt of a `render.*` command, carried as `CommandReceipt::Render` (ARCH). Each variant names what the command produced.
pub enum RenderReceipt {
    BindingCreated { id: Id<RenderBinding> },   // render.binding_create
    BindingUpdated { id: Id<RenderBinding> },   // render.binding_update
    BindingDeleted { id: Id<RenderBinding> },   // render.binding_delete
    CanonicalPlanned(CanonicalRenderPlan),      // render.canonical
    PreviewRequested { mode: PreviewMode },     // render.request_preview
}
```

### type:CameraReceipt

- **Owner:** REN

```rust
/// Receipt of a `camera.*` command, carried as `CommandReceipt::Camera` (ARCH): the camera of the target after the command.
pub struct CameraReceipt { pub target: CameraTarget, pub camera: Camera }
```

The `light` namespace defines no command (ADR-0417, `index.md`), so REN defines no light receipt.

### Lights and the commands that place them (DEF-REN-R3-121)

REN defines no `cmd:light.*` and no `qry:light.*` command, and no light table exists in `Document` (ruling R9.1). Each kind of light
has one owner, and no REN command touches them:

| Light | Where it lives | Command that places or changes it | Owner |
|---|---|---|---|
| The key light | `ArtDirection.light` (`LightConvention`, ADR-0417) | `cmd:artdir.*` | ART |
| Additional point and spot lights | ENV scene objects of kind `SceneObjectKind::Light` in an ENV `Scene` (ruling R9.1; ADR-0132 superseded on this point) | the ENV scene-object commands of `cmd:scene.*` (`environments/commands-scene.md`) | ENV |

Selection of light scene objects goes through `SelectionTarget::SceneObject` and `SelectionScope::AllLights` (UI). A light scene object
carries no geometry and is never gathered (`pipeline.md` section 3, step 4), and a `RenderRequest` has no light list (`pipeline.md`
section 2), so the canonical renderer does not light with additional lights. The only light input of a render is the key light, read
through the art direction hash.

### type:PixelDiffInput

- **Owner:** REN

```rust
/// Input of `JobKind::PixelDiffCount` (ARCH, viewport comparison). Both buffers are canonical colour bytes of one size and one colour mode.
pub struct PixelDiffInput {
    pub width: u32,
    pub height: u32,
    pub mode: ColorMode,        // RAS; the colour mode of both outputs (Indexed: one byte per pixel; Rgba: four bytes per pixel)
    pub first: Arc<[u8]>,       // colour bytes of the first RenderOutput, row-major, `width * height` pixels
    pub second: Arc<[u8]>,      // colour bytes of the second RenderOutput, same layout
}
```

A pair whose sizes or colour modes differ is not a valid input: the job is not started on it, and the request that would start it fails with
`err:render.invalid_view` (`reason = "size_mismatch"`).

### type:PixelDiffOutput

- **Owner:** REN

```rust
/// Output of `JobKind::PixelDiffCount`. The job walks the pixels in row order and compares the colour bytes of the two buffers exactly;
/// the count is a pure function of the two inputs.
pub struct PixelDiffOutput {
    pub compared: u64,          // width * height
    pub differing: u64,         // pixels whose colour bytes are not equal, counted exactly
}
```

### type:SourceBounds

- **Owner:** REN

```rust
/// Content box of a render binding's source in canonical pixels of the binding camera's view, returned by `qry:render.source_bounds`.
/// Half-open: a pixel `(x, y)` lies in the box when `x0 <= x < x1` and `y0 <= y < y1`. `empty` is true when the source has no vertex.
pub struct SourceBounds { pub empty: bool, pub x0: i32, pub y0: i32, pub x1: i32, pub y1: i32 }
```

### type:PreviewMode

- **Owner:** REN

```rust
/// Presentation mode of the viewport preview.
pub enum PreviewMode {
    Canonical,   // the canonical output of the request is shown (a job renders it first)
    Gpu,         // the GPU output is shown where its features are computed on the GPU (gpu-capabilities.md section 2)
}
```

### type:CanonicalRenderPlan

- **Owner:** REN

```rust
/// Result of cmd:render.canonical: the chain's job and its frame hashes, known before the job runs.
pub struct CanonicalRenderPlan {
    pub job: JobId,                  // ARCH; the single ordered job of the chain (ADR-0418)
    pub hashes: Vec<ContentHash>,    // one request hash per requested frame, in frame order
}
```

## 2. Commands

The predicates of the decision tables below that no clause defines (`camera.target_exists`, `projection.invalid`, `render.source_missing`, and the like) are the checks that the section cited in the `Ref` cell of the row states in prose or in a table (`camera.md` section 1.1 and 5.4, `pipeline.md` section 7). The block below fixes the accessors that several commands share.

```noema render.accessors
def render.document_in_project :: app_state -> id(document) -> bool.
def render.document_open :: app_state -> id(document) -> bool.
def camera.target_exists :: app_state -> camera_target -> bool.
def camera.of :: app_state -> camera_target -> camera.
def camera.ppm :: app_state -> camera_target -> f64.
def camera.document_of :: camera_target -> id(document).
def camera.is_viewport :: camera_target -> bool.
render.document_in_project(State, Document) := map.has(documents(project_of(State)), Document).
render.document_open(State, Document) := set.has(open_documents(session(State)), Document).
camera.is_viewport(Viewport(_)) := true.
camera.is_viewport(Binding(_, _)) := false.
camera.document_of(Binding(Document, _)) := Document.
```

### type:CameraCommand — Payload enum of the `camera` namespace

- **Owner:** REN

One variant per `cmd:camera.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum CameraCommand {
    Set { target: CameraTarget, camera: Camera },
    SetZoom { target: CameraTarget, zoom: ZoomValue },
    Pan { target: CameraTarget, dx: i32, dy: i32 },
    SnapTarget { document: Id<Document>, binding: Id<RenderBinding> },
    Reset { target: CameraTarget },
}
```

### cmd:camera.set — Replace a camera

- **Satisfies:** REQ-REN-050, REQ-REN-052, REQ-REN-054
- **Gating:** REQ-REN-050, REQ-REN-052, REQ-REN-054, REQ-REN-051, REQ-REN-060, REQ-REN-061, REQ-UI-500, REQ-UI-503
- **Effects:** none
- **Limits:** limit.render_view_dim_max, limit.render_camera_target_max, limit.render_origin_bound, limit.render_origin_margin, limit.render_export_zoom_min, limit.render_export_zoom_max, limit.render_display_zoom_min, limit.render_display_zoom_max
- **Payload:** `{ target: CameraTarget, camera: Camera }`
- **Result:** `Camera`, the stored value after validation.
- **Errors:** `err:camera.not_found`, `err:camera.invalid_projection`, `err:camera.projection_degenerate`, `err:camera.invalid_zoom`,
  `err:render.invalid_view`.
- **Undo:** Binding: the previous `Camera` is restored. Viewport: not undoable (`ui`).
- **Surfaces:** UI: the camera fields of the viewport panel (`ui:panel.viewport`); MCP tool `camera_set`; CLI `eidovra camera set`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ camera.target_exists(State, Target)` | `err:camera.not_found` | `REQ-REN-050` |
| 2 | `camera.view_size_invalid(Camera)` | `err:render.invalid_view` | `REQ-REN-054` |
| 3 | `camera.target_invalid(Camera)` | `err:camera.invalid_projection` | `REQ-REN-054` |
| 4 | `projection.invalid(projection(Camera), camera.ppm(State, Target))` | `err:camera.invalid_projection` | `REQ-REN-054` |
| 5 | `projection.degenerate(projection(Camera), camera.ppm(State, Target))` | `err:camera.projection_degenerate` | `REQ-REN-054` |
| 6 | `camera.origin_out_of_bound(Camera, camera.ppm(State, Target))` | `err:camera.invalid_projection` | `REQ-REN-054` |
| 7 | `camera.export_zoom_invalid(Camera)` | `err:camera.invalid_zoom` | `REQ-REN-050` |
| 8 | `camera.display_zoom_invalid(Camera)` | `err:camera.invalid_zoom` | `REQ-REN-051` |
| 9 | `camera.is_viewport(Target)` | `ok(camera.set_state(State, Target, Camera), Camera, [])` | `REQ-REN-054`, `REQ-REN-061` |
| 10 | `true` | `ok(camera.set_state(State, Target, Camera), Camera, [])` | `REQ-REN-054`, `REQ-REN-061` |

```noema camera.validate
def camera.view_size_invalid :: camera -> bool.
def camera.target_invalid :: camera -> bool.
def camera.origin_out_of_bound :: camera -> f64 -> bool.
def camera.export_zoom_invalid :: camera -> bool.
def camera.display_zoom_invalid :: camera -> bool.
camera.view_size_invalid(C) := view_width(C) < 1 or view_width(C) > limit.render_view_dim_max or view_height(C) < 1 or view_height(C) > limit.render_view_dim_max.
camera.target_invalid(C) := (\+ vec3.finite(target(C))) or vec3.max_abs(target(C)) > limit.render_camera_target_max.
camera.origin_out_of_bound(C, Ppm) := abs(raster_x(snapped_target(C, Ppm))) + limit.render_origin_margin > limit.render_origin_bound or abs(raster_y(snapped_target(C, Ppm))) + limit.render_origin_margin > limit.render_origin_bound.
camera.export_zoom_invalid(C) := export_zoom(C) < limit.render_export_zoom_min or export_zoom(C) > limit.render_export_zoom_max.
camera.display_zoom_invalid(C) := (\+ float.finite(display_zoom(C))) or display_zoom(C) < limit.render_display_zoom_min or display_zoom(C) > limit.render_display_zoom_max.
```

The rows 2 to 8 are the six checks of `camera.md` section 1.1 in their stated order (`validate_camera`; check 3 gives rows 4 and 5, and the first failure decides). Row 9 is a `Viewport` target, a `ui` change that is not undoable and records no revision; row 10 is a `Binding` target, undone by restoring the previous `Camera` (`REQ-REN-061`).

### cmd:camera.set_zoom — Change zoom

- **Satisfies:** REQ-REN-050, REQ-REN-051
- **Gating:** REQ-REN-050, REQ-REN-051, REQ-REN-060, REQ-REN-061, REQ-UI-500
- **Effects:** none
- **Limits:** limit.render_export_zoom_min, limit.render_export_zoom_max, limit.render_display_zoom_min, limit.render_display_zoom_max
- **Payload:** `{ target: CameraTarget, zoom: ZoomValue }`. `Export` requires a `Binding` target; `Display` requires a `Viewport` target.
- **Result:** `Camera`.
- **Errors:** `err:camera.not_found`, `err:camera.invalid_zoom`, `err:camera.zoom_kind_mismatch`.
- **Undo:** Binding: previous zoom restored. Viewport: not undoable.
- **Surfaces:** UI: the zoom control of the viewport panel (`ui:panel.viewport`), with the zoom-in and zoom-out shortcuts of the viewport (integer
  steps for `Export`, and the integer levels `1..=64` for `Display`); MCP tool `camera_set_zoom`; CLI `eidovra camera zoom`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ camera.target_exists(State, Target)` | `err:camera.not_found` | `REQ-REN-050` |
| 2 | `camera.zoom_out_of_range(Zoom)` | `err:camera.invalid_zoom` | `REQ-REN-050`, `REQ-REN-051` |
| 3 | `camera.zoom_kind_mismatch(Target, Zoom)` | `err:camera.zoom_kind_mismatch` | `REQ-REN-050`, `REQ-REN-051` |
| 4 | `camera.is_viewport(Target)` | `ok(camera.with_zoom(State, Target, Zoom), camera.with_zoom_value(camera.of(State, Target), Zoom), [])` | `REQ-REN-051` |
| 5 | `true` | `ok(camera.with_zoom(State, Target, Zoom), camera.with_zoom_value(camera.of(State, Target), Zoom), [])` | `REQ-REN-050`, `REQ-REN-061` |

```noema camera.zoom
def camera.zoom_out_of_range :: zoom_value -> bool.
def camera.zoom_kind_mismatch :: camera_target -> zoom_value -> bool.
camera.zoom_out_of_range(Export(Z)) := Z < limit.render_export_zoom_min or Z > limit.render_export_zoom_max.
camera.zoom_out_of_range(Display(Z)) := (\+ float.finite(Z)) or Z < limit.render_display_zoom_min or Z > limit.render_display_zoom_max.
camera.zoom_kind_mismatch(Viewport(_), Export(_)) := true.
camera.zoom_kind_mismatch(Binding(_, _), Display(_)) := true.
camera.zoom_kind_mismatch(_, _) := false.
```

The rows follow the order of the `Errors` line. A zoom of the wrong kind that is also out of range returns `err:camera.invalid_zoom` (row 2), because that code is listed first.

### cmd:camera.pan — Move the target by whole canonical pixels

- **Satisfies:** REQ-REN-052
- **Gating:** REQ-REN-052, REQ-REN-060, REQ-REN-061
- **Effects:** none
- **Limits:** limit.render_pan_max
- **Generator:** gen.CameraPan
- **Payload:** `{ target: CameraTarget, dx: i32, dy: i32 }`, canonical pixels; positive `dx` right, positive `dy` down.
- **Result:** `Camera`.
- **Errors:** `err:camera.not_found`, `err:camera.pan_out_of_range`.
- **Undo:** Binding: previous target restored. Viewport: not undoable.
- **Surfaces:** UI: pan drag and arrow keys in the viewport panel (`ui:panel.viewport`); MCP tool `camera_pan`; CLI `eidovra camera pan`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ camera.target_exists(State, Target)` | `err:camera.not_found` | `REQ-REN-052` |
| 2 | `abs(Dx) > limit.render_pan_max or abs(Dy) > limit.render_pan_max` | `err:camera.pan_out_of_range` | `AC-REN-052.3` |
| 3 | `camera.is_viewport(Target)` | `ok(camera.panned_state(State, Target, Dx, Dy), camera.panned(camera.of(State, Target), Dx, Dy), [])` | `REQ-REN-052` |
| 4 | `true` | `ok(camera.panned_state(State, Target, Dx, Dy), camera.panned(camera.of(State, Target), Dx, Dy), [])` | `REQ-REN-052`, `REQ-REN-061` |

```noema camera.pan
def camera.panned :: camera -> i32 -> i32 -> camera.
camera.panned(C, Dx, Dy) := with_target(C, vec3.add(target(C), mat3.apply_inverse(projection_matrix(C), vec3(Dx, Dy, 0)))).
```

```noema gen.CameraPan
def gen.CameraPan :: u64 -> u64 -> pan_delta.
gen.CameraPan(Seed, Case) := PanDelta(rand.range(seed.derive(Seed, "dx"), Case, -1000, 1000), rand.range(seed.derive(Seed, "dy"), Case, -1000, 1000)).
```

`camera.panned` is the formula of `camera.md` section 4.2, `target' = target + M^-1 * (dx, dy, 0)`; the matrix is `M` of `projection.md` section 2.1. The viewport may pan fractionally (`camera.md` section 4.3), but this command takes integers. `|dx|` and `|dy|` equal to `2^20` succeed (AC-REN-052.3).

### cmd:camera.snap_target — Apply target snapping to a binding camera

- **Satisfies:** REQ-REN-052
- **Gating:** REQ-REN-052, REQ-REN-054, REQ-REN-060, REQ-REN-061
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, binding: Id<RenderBinding> }`
- **Result:** `Camera`, with `target` replaced by the snapped target of `camera.md` section 4.1.
- **Errors:** `err:render.not_found`, `err:document.not_found`, `err:document.not_open`.
- **Undo:** Previous target restored.
- **Surfaces:** UI: the render menu entry "Snap camera" (the render menu of the application shell); MCP tool `camera_snap_target`; CLI `eidovra camera snap`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ render.document_in_project(State, Document)` | `err:document.not_found` | `REQ-REN-052` |
| 2 | `\+ render.document_open(State, Document)` | `err:document.not_open` | `REQ-REN-052` |
| 3 | `\+ render_binding.exists(State, Document, Binding)` | `err:render.not_found` | `REQ-REN-052` |
| 4 | `true` | `ok(camera.snapped_state(State, Document, Binding), camera.snapped(render.binding_camera(State, Document, Binding), camera.ppm(State, Binding(Document, Binding))), [])` | `REQ-REN-052`, `REQ-REN-054` |

The rows test the document before the binding, because the binding is looked up inside the document (rulings-r1 R3.6); the `Errors` line lists the document codes first, then `err:render.not_found`. `camera.snapped` is the snapped target of `camera.md` section 4.1: the camera with `target` replaced.

### cmd:camera.reset — Restore the default camera

- **Satisfies:** REQ-REN-001, REQ-REN-052
- **Gating:** REQ-REN-001, REQ-REN-052, REQ-REN-060, REQ-REN-061
- **Effects:** none
- **Limits:** none
- **Payload:** `{ target: CameraTarget }`
- **Result:** `Camera` equal to the default of `camera.md` section 1.
- **Errors:** `err:camera.not_found`.
- **Undo:** Binding: previous camera restored. Viewport: not undoable.
- **Surfaces:** UI: the reset control of the viewport panel (`ui:panel.viewport`); MCP tool `camera_reset`; CLI `eidovra camera reset`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ camera.target_exists(State, Target)` | `err:camera.not_found` | `REQ-REN-052` |
| 2 | `camera.is_viewport(Target)` | `ok(camera.set_state(State, Target, camera.default()), camera.default(), [])` | `REQ-REN-001` |
| 3 | `true` | `ok(camera.set_state(State, Target, camera.default()), camera.default(), [])` | `REQ-REN-001`, `REQ-REN-061` |

```noema camera.default
def camera.default :: camera.
camera.default() := Camera(DEFAULT_PROJECTION, vec3(0, 0, 0), 256, 256, ZoomLevel(1), DisplayZoom(1.0)).
```

### type:RenderCommand — Payload enum of the `render` namespace

- **Owner:** REN

One variant per `cmd:render.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum RenderCommand {
    BindingCreate { document: Id<Document>, value: RenderBindingValue },
    BindingUpdate { document: Id<Document>, id: Id<RenderBinding>, value: RenderBindingValue },
    BindingDelete { document: Id<Document>, id: Id<RenderBinding> },
    Canonical { document: Id<Document>, binding: Id<RenderBinding>, frames: Option<FrameRange> },
    RequestPreview { document: Id<Document>, target: CameraTarget, source: RenderSource, art: ContentHash, shadows: bool, mode: PreviewMode },
}
```

### cmd:render.binding_create — Create a render binding

- **Satisfies:** REQ-REN-053, REQ-REN-010, REQ-REN-011, REQ-REN-054
- **Gating:** REQ-REN-053, REQ-REN-010, REQ-REN-011, REQ-REN-054, REQ-AUTO-009, REQ-REN-060, REQ-REN-061, REQ-SCN-501, REQ-UI-856
- **Effects:** none
- **Limits:** limit.render_frames_max
- **Payload:** `{ document: Id<Document>, value: RenderBindingValue }`
- **Result:** `Id<RenderBinding>`.
- **Errors:** `err:document.not_found` and `err:document.not_open` (PER), `err:render.source_not_found`, `err:render.sprite_not_found`, `err:render.invalid_view` (reasons `sprite_size` and
  `frames_missing` of `camera.md` section 5.4, among others), `err:render.sprite_layer_missing`, `err:render.invalid_channels`,
  `err:render.unsupported_colour_mode`, `err:render.limit_exceeded`, `err:camera.invalid_projection`, `err:camera.projection_degenerate`,
  `err:camera.invalid_zoom`.
- **Undo:** Deletes the binding.
- **Surfaces:** UI: the add action of the render bindings panel (a UI panel named by UI in its registry), which first runs PXL's `cmd:image.create_derived_layer` (REQ-PXL-262) when the chosen sprite has no derived layer, so the layer is created first in the same history entry as the binding; MCP tool `render_binding_create`; CLI `eidovra render binding create`. `cmd:render.binding_create` itself never creates the derived layer; a sprite without one is refused with `err:render.sprite_layer_missing`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ render.document_in_project(State, Document)` | `err:document.not_found` | `REQ-REN-053` |
| 2 | `\+ render.document_open(State, Document)` | `err:document.not_open` | `REQ-REN-053` |
| 3 | `render.source_missing(State, Document, source(Value))` | `err:render.source_not_found` | `REQ-REN-053` |
| 4 | `\+ sprite.exists(State, Document, sprite(Value))` | `err:render.sprite_not_found` | `REQ-REN-053` |
| 5 | `render.binding_view_invalid(State, Document, Value)` | `err:render.invalid_view` | `AC-REN-053.1`, `AC-REN-053.2` |
| 6 | `\+ sprite.has_derived_layer(State, Document, sprite(Value))` | `err:render.sprite_layer_missing` | `AC-REN-053.2` |
| 7 | `\+ render.channels_valid(output(Value))` | `err:render.invalid_channels` | `REQ-REN-011` |
| 8 | `colour(output(Value)) \== Rgba() and colour(output(Value)) \== Indexed()` | `err:render.unsupported_colour_mode` | `REQ-REN-011` |
| 9 | `render.frame_range_length(frame_range(Value)) > limit.render_frames_max` | `err:render.limit_exceeded` | `AC-REN-053.1` |
| 10 | `camera.target_invalid(camera(Value)) or projection.invalid(projection(camera(Value)), ppm(State, Document)) or camera.origin_out_of_bound(camera(Value), ppm(State, Document))` | `err:camera.invalid_projection` | `REQ-REN-054` |
| 11 | `projection.degenerate(projection(camera(Value)), ppm(State, Document))` | `err:camera.projection_degenerate` | `REQ-REN-054` |
| 12 | `camera.export_zoom_invalid(camera(Value)) or camera.display_zoom_invalid(camera(Value))` | `err:camera.invalid_zoom` | `REQ-REN-050`, `REQ-REN-051` |
| 13 | `true` | `ok(render.binding_added(State, Document, Value), BindingCreated(render.next_binding_id(State)), [])` | `REQ-REN-053`, `REQ-REN-061` |

```noema render.binding_value
def render.binding_view_invalid :: app_state -> id(document) -> render_binding_value -> bool.
def render.sprite_size_differs :: app_state -> id(document) -> render_binding_value -> bool.
def render.frames_missing :: app_state -> id(document) -> render_binding_value -> bool.
def render.frame_range_length :: frame_range -> u64.
render.frame_range_length(R) := last(R) - first(R) + 1.
render.sprite_size_differs(State, Document, V) := sprite.width(State, Document, sprite(V)) \== view_width(camera(V)) or sprite.height(State, Document, sprite(V)) \== view_height(camera(V)).
render.frames_missing(State, Document, V) := last(frame_range(V)) >= frame.count(State, Document, sprite(V)).
render.binding_view_invalid(State, Document, V) := camera.view_size_invalid(camera(V)) or first(frame_range(V)) > last(frame_range(V)) or render.sprite_size_differs(State, Document, V) or render.frames_missing(State, Document, V) or mode(output(V)) \== View().
```

Rows 3 to 12 apply, in the order of the `Errors` line, the validation of the camera (`camera.md` section 1.1, block `camera.validate` of `cmd:camera.set`), of the sprite contract (`camera.md` section 5.4, rules 1 to 3) and of the frame range (AC-REN-053.1). `err:render.invalid_view` covers the reasons `frame_range` (`first > last`), `sprite_size`, `frames_missing`, the view size of the camera and the output mode `PartSurface` (`composition.md`, reason `part_surface`); the output mode of a binding is `View` (`type:RenderBindingValue`). The `Errors` line does not say when `err:render.limit_exceeded` occurs for this command; row 9 is the frame count of AC-REN-053.1, the only limit that file states for a binding.

### cmd:render.binding_update — Replace a render binding's value

- **Satisfies:** REQ-REN-053, REQ-REN-011
- **Gating:** REQ-REN-053, REQ-REN-011, REQ-REN-054, REQ-REN-060, REQ-REN-061, REQ-UI-856
- **Effects:** none
- **Limits:** limit.render_frames_max
- **Payload:** `{ document: Id<Document>, id: Id<RenderBinding>, value: RenderBindingValue }`
- **Result:** `RenderBindingValue`, the stored value.
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:render.not_found`, and every error of `render.binding_create`: `err:render.source_not_found`, `err:render.sprite_not_found`, `err:render.invalid_view`, `err:render.sprite_layer_missing`, `err:render.invalid_channels`, `err:render.unsupported_colour_mode`, `err:render.limit_exceeded`, `err:camera.invalid_projection`, `err:camera.projection_degenerate`, `err:camera.invalid_zoom`.
- **Undo:** Previous value restored.
- **Surfaces:** UI: the edit action of the render bindings panel (a UI panel named by UI in its registry); MCP tool `render_binding_update`; CLI `eidovra render binding update`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ render.document_in_project(State, Document)` | `err:document.not_found` | `REQ-REN-053` |
| 2 | `\+ render.document_open(State, Document)` | `err:document.not_open` | `REQ-REN-053` |
| 3 | `\+ render_binding.exists(State, Document, Id)` | `err:render.not_found` | `REQ-REN-053` |
| 4 | `render.source_missing(State, Document, source(Value))` | `err:render.source_not_found` | `REQ-REN-053` |
| 5 | `\+ sprite.exists(State, Document, sprite(Value))` | `err:render.sprite_not_found` | `REQ-REN-053` |
| 6 | `render.binding_view_invalid(State, Document, Value) or render.detached_outside(State, Document, Id, frame_range(Value))` | `err:render.invalid_view` | `AC-REN-053.1`, `AC-REN-053.2` |
| 7 | `\+ sprite.has_derived_layer(State, Document, sprite(Value))` | `err:render.sprite_layer_missing` | `AC-REN-053.2` |
| 8 | `\+ render.channels_valid(output(Value))` | `err:render.invalid_channels` | `REQ-REN-011` |
| 9 | `colour(output(Value)) \== Rgba() and colour(output(Value)) \== Indexed()` | `err:render.unsupported_colour_mode` | `REQ-REN-011` |
| 10 | `render.frame_range_length(frame_range(Value)) > limit.render_frames_max` | `err:render.limit_exceeded` | `AC-REN-053.1` |
| 11 | `camera.target_invalid(camera(Value)) or projection.invalid(projection(camera(Value)), ppm(State, Document)) or camera.origin_out_of_bound(camera(Value), ppm(State, Document))` | `err:camera.invalid_projection` | `REQ-REN-054` |
| 12 | `projection.degenerate(projection(camera(Value)), ppm(State, Document))` | `err:camera.projection_degenerate` | `REQ-REN-054` |
| 13 | `camera.export_zoom_invalid(camera(Value)) or camera.display_zoom_invalid(camera(Value))` | `err:camera.invalid_zoom` | `REQ-REN-050`, `REQ-REN-051` |
| 14 | `true` | `ok(render.binding_replaced(State, Document, Id, Value), Value, [])` | `REQ-REN-053`, `REQ-REN-061` |

The rows after row 3 are the rows 3 to 12 of `cmd:render.binding_create` on the new `Value`; the stored `detached_frames` is kept (`type:RenderBindingValue`). Row 6 adds the check that every entry of `detached_frames` lies inside the new `frame_range` (`camera.md` section 5, "Validation checks every entry against `frame_range`"); that refusal returns `err:render.invalid_view` with reason `frame_range`.

### cmd:render.binding_delete — Delete a render binding

- **Satisfies:** REQ-REN-053
- **Gating:** REQ-REN-053, REQ-EDIT-013, REQ-REN-060, REQ-REN-061, REQ-REN-064, REQ-UI-856
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, id: Id<RenderBinding> }`
- **Result:** `()`.
- **Errors:** `err:render.not_found`, `err:document.not_found`, `err:document.not_open`.
- **Undo:** Restores the binding with its id. Renders it referenced stay in the derived store (content addressed).
- **Surfaces:** UI: the delete action of the render bindings panel (a UI panel named by UI in its registry); MCP tool `render_binding_delete`; CLI `eidovra render binding delete`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ render.document_in_project(State, Document)` | `err:document.not_found` | `REQ-REN-053` |
| 2 | `\+ render.document_open(State, Document)` | `err:document.not_open` | `REQ-REN-053` |
| 3 | `\+ render_binding.exists(State, Document, Id)` | `err:render.not_found` | `REQ-REN-053` |
| 4 | `true` | `ok(render.binding_removed(State, Document, Id), unit, [])` | `REQ-REN-053`, `REQ-REN-061` |

### cmd:render.canonical — Render a binding's frames canonically into the derived store

- **Satisfies:** REQ-REN-010, REQ-REN-012, REQ-REN-062
- **Gating:** REQ-REN-010, REQ-REN-012, REQ-REN-062, REQ-AUTO-017, REQ-MCP-011, REQ-REN-017, REQ-REN-060, REQ-REN-063, REQ-UI-857
- **Effects:** eff:Job
- **Limits:** limit.render_frames_max
- **Payload:** `{ document: Id<Document>, binding: Id<RenderBinding>, frames: Option<FrameRange> }`. `None` renders the whole `frame_range`; a sub-range renders its frames
  as a chain that starts at a request whose `temporal` is the hash of the frame before it, so the sub-range has the same hashes as the whole.
- **Result:** `RenderReceipt::CanonicalPlanned(CanonicalRenderPlan)`. Frames listed in the binding's `detached_frames` are skipped (camera.md
  section 5); the chain is built over the other frames in order. The effect is one `Effect::Job(JobRequest)` with `JobKind::CanonicalRender` over
  the ordered frames of the chain (ADR-0418). On completion, `Command::EffectResult` stores each `RenderOutput` under its request hash in the
  derived store, and stores the `RenderRequest` value beside it under the same hash, so that `cmd:artdir.check_render` (ART) can read the request
  it checks (`err:artdir.buffer_not_found` when no request is stored for the hash). The hashes are computed from the request values before the
  job runs.
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:render.not_found`, `err:render.invalid_time`, `err:render.limit_exceeded`
  (`limit = "frames"` or `"memory"`), and every error of `render.binding_create` that the stored binding could raise: `err:render.source_not_found`, `err:render.sprite_not_found`, `err:render.invalid_view`, `err:render.sprite_layer_missing`, `err:render.invalid_channels`, `err:render.unsupported_colour_mode`, `err:camera.invalid_projection`, `err:camera.projection_degenerate`, `err:camera.invalid_zoom`.
- **Undo:** Not undoable: the derived store is never undone and the document is unchanged.
- **Surfaces:** UI: the render menu entry "Render canonical" (the render menu of the application shell); MCP tool `render_canonical`; CLI `eidovra render canonical`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ render.document_in_project(State, Document)` | `err:document.not_found` | `REQ-REN-062` |
| 2 | `\+ render.document_open(State, Document)` | `err:document.not_open` | `REQ-REN-062` |
| 3 | `\+ render_binding.exists(State, Document, Binding)` | `err:render.not_found` | `REQ-REN-062` |
| 4 | `render.frame_time_invalid(State, Document, Binding, Frames)` | `err:render.invalid_time` | `REQ-REN-011` |
| 5 | `render.chain_length(State, Document, Binding, Frames) > limit.render_frames_max or render.plan_exceeds_memory(State, Document, Binding, Frames)` | `err:render.limit_exceeded` | `REQ-REN-011`, `AC-REN-053.1` |
| 6 | `render.source_missing(State, Document, source(render.binding_value(State, Document, Binding)))` | `err:render.source_not_found` | `REQ-REN-062` |
| 7 | `\+ sprite.exists(State, Document, sprite(render.binding_value(State, Document, Binding)))` | `err:render.sprite_not_found` | `REQ-REN-062` |
| 8 | `render.binding_view_invalid(State, Document, render.binding_value(State, Document, Binding))` | `err:render.invalid_view` | `REQ-REN-062` |
| 9 | `\+ sprite.has_derived_layer(State, Document, sprite(render.binding_value(State, Document, Binding)))` | `err:render.sprite_layer_missing` | `REQ-REN-062` |
| 10 | `\+ render.channels_valid(output(render.binding_value(State, Document, Binding)))` | `err:render.invalid_channels` | `REQ-REN-062` |
| 11 | `colour(output(render.binding_value(State, Document, Binding))) \== Rgba() and colour(output(render.binding_value(State, Document, Binding))) \== Indexed()` | `err:render.unsupported_colour_mode` | `REQ-REN-062` |
| 12 | `camera.target_invalid(camera(render.binding_value(State, Document, Binding))) or projection.invalid(projection(camera(render.binding_value(State, Document, Binding))), ppm(State, Document)) or camera.origin_out_of_bound(camera(render.binding_value(State, Document, Binding)), ppm(State, Document))` | `err:camera.invalid_projection` | `REQ-REN-062` |
| 13 | `projection.degenerate(projection(camera(render.binding_value(State, Document, Binding))), ppm(State, Document))` | `err:camera.projection_degenerate` | `REQ-REN-062` |
| 14 | `camera.export_zoom_invalid(camera(render.binding_value(State, Document, Binding))) or camera.display_zoom_invalid(camera(render.binding_value(State, Document, Binding)))` | `err:camera.invalid_zoom` | `REQ-REN-062` |
| 15 | `true` | `ok(State, CanonicalPlanned(render.plan(State, Document, Binding, Frames)), [Job(canonical_render_job(render.plan(State, Document, Binding, Frames)))])` | `REQ-REN-062`, `AC-REN-062.1`, `AC-REN-062.2` |

The command changes no state: the derived store is written by the `EffectResult` of the job, and the document is unchanged. Row 5 is the frame count of the chain (the binding frames minus its `detached_frames`) and the planned bytes of the request (`pipeline.md` section 7, limit `memory`). The re-check rows 6 to 14 are the create errors that the stored binding could raise, because the sprite or the source may have changed since the binding was stored.

### cmd:render.request_preview — Request an interactive preview of a view

- **Satisfies:** REQ-REN-070, REQ-REN-072, REQ-REN-075
- **Gating:** REQ-REN-070, REQ-REN-072, REQ-REN-075, REQ-MCP-012, REQ-REN-017, REQ-REN-060, REQ-UI-500
- **Effects:** eff:Job, eff:Gpu - `Canonical` requests the job only (the `Gpu` effect follows its `EffectResult`); `Gpu` requests the preview and the job
- **Limits:** none
- **Payload:** `{ document: Id<Document>, target: CameraTarget, source: RenderSource, art: ContentHash, shadows: bool, mode: PreviewMode }`. The
  view is the viewport camera of `target`, at zoom 1. `document` is the document that holds `source` (`RenderSource::Asset` or `Scene`).
- **Result:** the preview state is stored in `session` (`mode`, `pending`). The effect depends on `mode`:
  - `Canonical`: `Effect::Job(JobRequest)` with `JobKind::CanonicalRender` for the one frame. When its `EffectResult` arrives, the core emits
    `Effect::Gpu(GpuRequest::Preview { mode: Canonical, fallback: <that hash>, .. })`, which presents the canonical output with
    `presented_from = Canonical`.
  - `Gpu`: `Effect::Gpu(GpuRequest::Preview { .. })` (`gpu-architecture.md` section 4). The canonical output of the same request is also
    requested as a job, so that the fallback hash exists when a feature needs it.
- **Errors:** `err:camera.not_found`, `err:document.not_found`, `err:document.not_open`, `err:render.invalid_view`,
  `err:render.source_not_found`, `err:render.invalid_time`.
- **Undo:** Not undoable (`session`).
- **Surfaces:** UI: the preview mode control of the viewport panel (`ui:panel.viewport`); MCP tool `render_request_preview`; CLI: none (`UI: none`, the
  CLI renders canonically through `render.canonical`, and a preview needs a window or browser surface).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ camera.target_exists(State, Target)` | `err:camera.not_found` | `REQ-REN-070` |
| 2 | `\+ render.document_in_project(State, Document)` | `err:document.not_found` | `REQ-REN-070` |
| 3 | `\+ render.document_open(State, Document)` | `err:document.not_open` | `REQ-REN-070` |
| 4 | `render.preview_view_invalid(State, Target)` | `err:render.invalid_view` | `REQ-REN-070` |
| 5 | `render.source_missing(State, Document, Source)` | `err:render.source_not_found` | `REQ-REN-070` |
| 6 | `render.time_invalid(Source)` | `err:render.invalid_time` | `REQ-REN-011` |
| 7 | `Mode == Canonical()` | `ok(render.preview_state(State, Mode), PreviewRequested(Mode), [Job(canonical_render_job(render.preview_request(State, Target, Source, Art, Shadows)))])` | `REQ-REN-070`, `REQ-REN-072`, `REQ-REN-062` |
| 8 | `true` | `ok(render.preview_state(State, Mode), PreviewRequested(Mode), [Gpu(preview(render.preview_request(State, Target, Source, Art, Shadows), Mode)), Job(canonical_render_job(render.preview_request(State, Target, Source, Art, Shadows)))])` | `REQ-REN-070`, `REQ-REN-075` |

No view-size row is needed: the view of a camera that passed `camera.md` section 1.1 has at most `4096 x 4096 = 16 777 216` pixels, the limit of `pipeline.md` section 7 check 2, so no request is refused for its size. The `Canonical` mode returns only the job; when its `EffectResult` arrives the core emits `Effect::Gpu(GpuRequest::Preview { mode: Canonical, .. })` (the second step of the `Result` field, not part of this transition). The new state holds the preview state in `session` (`mode`, `pending`); no document changes and no revision is recorded.

## 3. Queries

### type:RenderQuery — Payload enum of the `render` namespace

- **Owner:** REN

One variant per `qry:render.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum RenderQuery {
    InspectPixel { request: ContentHash, x: u32, y: u32 },
    CacheStatus { binding: Id<RenderBinding> },
    PassTimings,
    SourceBounds { binding: Id<RenderBinding> },
}
```

### qry:render.inspect_pixel — Read one pixel of a stored canonical render

- **Satisfies:** REQ-REN-010, REQ-REN-012, REQ-REN-040
- **Gating:** REQ-REN-010, REQ-REN-012, REQ-REN-040, REQ-REN-060, REQ-SCN-312, REQ-UI-509, REQ-UI-858
- **Limits:** none
- **Parameters:** `{ request: ContentHash, x: u32, y: u32 }`, `x` and `y` within the render's width and height. `request` is the content hash of a
  canonical `RenderRequest` (the hash that `cmd:render.canonical` stored, and the `viewport_request_hash` of `viewport/state.md` section 1.4.1).
- **Result:** `PixelInspection`, read from the stored `RenderOutput` of `request`. It is the stored output, whether or not the output was
  produced by the GPU (contracts section 13).
- **Errors:** `err:render.cache_miss` when no output is stored under `request` (the output is absent), `err:render.out_of_bounds`,
  `err:render.channel_absent` (a field of `PixelInspection` needs a channel the stored output does not hold).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ render.output_stored(State, Request)` | `err:render.cache_miss` | `REQ-REN-010` |
| 2 | `X >= render.stored_width(State, Request) or Y >= render.stored_height(State, Request)` | `err:render.out_of_bounds` | `REQ-REN-010` |
| 3 | `render.first_missing_channel(State, Request) \== None()` | `err:render.channel_absent` | `AC-REN-060.2` |
| 4 | `true` | `ok(render.pixel_inspection(State, Request, X, Y))` | `REQ-REN-040`, `REQ-REN-012`, `AC-REN-060.2` |

The `channel` payload of row 3 is the first missing channel in the order `DEPTH`, `PART`, `MATERIAL`, `ANCHOR` (`type:PixelInspection`); `x` and `y` are `u32` and the lower bound is the type.

### qry:render.cache_status — Report whether a binding's frames are rendered

- **Satisfies:** REQ-REN-063
- **Gating:** REQ-REN-063, REQ-AUTO-017, REQ-REN-016, REQ-REN-017, REQ-UI-384, REQ-UI-857
- **Limits:** none
- **Parameters:** `{ binding: Id<RenderBinding> }`
- **Result:** `Vec<(u32, Option<ContentHash>, bool)>`: frame, request hash (`None` for a detached frame, which has no procedural request),
  present in the derived store (always `false` for a detached frame).
- **Errors:** `err:render.not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ render.binding_exists_any(State, Binding)` | `err:render.not_found` | `REQ-REN-063` |
| 2 | `true` | `ok(render.cache_rows(State, Binding))` | `REQ-REN-063`, `AC-REN-063.1` |

```noema render.cache_rows
def render.cache_rows :: app_state -> id(render_binding) -> array(cache_row).
render.cache_rows(State, Binding) := array.map(render.cache_row(State, Binding), render.binding_frames(State, Binding)).
render.cache_row(State, Binding, F) := (set.has(detached_frames(render.binding_of(State, Binding)), F) -> CacheRow(F, None(), false) ; CacheRow(F, Some(render.frame_hash(State, Binding, F)), store.has(derived_store(State), render.frame_hash(State, Binding, F)))).
```

### qry:render.pass_timings — Report the per-pass timings of the last GPU presentation

- **Satisfies:** REQ-REN-065
- **Gating:** REQ-REN-065, REQ-REN-060
- **Limits:** none
- **Parameters:** none
- **Result:** `PassTimings` (`gpu-architecture.md` section 4): `supported` and, when supported, the timed passes of the most recent `Gpu`
  presentation in graph order, and `dispatches`, the per-dispatch entries (`cs_depth_max`, `cs_ordinal_min`, `cs_resolve`, and
  `cs_shadow_depth_max` when G2 ran) in microseconds, in graph order. Every dispatch that ran has exactly one entry when `supported` is true. The query reads `session.gpu_timings` (`SessionState.gpu_timings: Option<PassTimings>`, ADR-0140) and
  nothing else. It never reads the GPU adapter, because a query reads `AppState` only (`contracts.md` section 4). The presentation result
  writes that field: `Command::EffectResult` carrying `GpuOutput::Presented { timings }` (`gpu-architecture.md` section 4) stores `timings`
  in `SessionState.gpu_timings`, and no other command writes it. While `gpu_timings` is `None` (no presentation has completed), the reply
  is `supported = false` with no pass list. `supported` is `false` on a backend that does not report `TimestampQuery` (ADR-1641), where the timers are not available, and the reply
  then carries no pass list.
- **Errors:** none. An unsupported timer is `supported = false`, not an error.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `gpu_timings(session(State)) == None()` | `ok(PassTimings(false, [], []))` | `REQ-REN-065` |
| 2 | `\+ supported(option.get(gpu_timings(session(State))))` | `ok(PassTimings(false, [], []))` | `REQ-REN-065`, `AC-REN-065.1` |
| 3 | `true` | `ok(option.get(gpu_timings(session(State))))` | `REQ-REN-065`, `AC-REN-065.1` |

### qry:render.source_bounds — Content box of a binding's source

- **Satisfies:** REQ-REN-053
- **Gating:** REQ-REN-053, REQ-REN-060
- **Limits:** none
- **Parameters:** `{ binding: Id<RenderBinding> }`
- **Result:** `SourceBounds`. The box is the smallest integer rectangle, in canonical pixels relative to the origin of the binding camera's view
  (`ViewSpec` of `camera.md` section 4.1; `(0, 0)` is the view's top-left pixel), that contains the projection in `f64` (`projection.md`
  section 2, at the binding's `ViewSpec.origin` subtracted) of every vertex of the rest-pose
  geometry of the source: the effective asset of `RenderSource::Asset`, or the objects of `RenderSource::Scene` in their band selection (light
  objects carry no geometry). `x0 = floor(min x)`, `y0 = floor(min y)`, `x1 = ceil(max x)` and `y1 = ceil(max y)` of those projected positions.
  A source with no vertex gives `empty = true`. The query reads state only and never a render.
- **Errors:** `err:render.not_found` (the binding does not exist), `err:render.source_not_found` (a referenced asset or scene is missing).
- **Surfaces:** UI: the fit action of the viewport (`ui:panel.viewport`, `FitTarget::Content`); MCP tool `render_source_bounds`; CLI
  `eidovra render source-bounds`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ render.binding_exists_any(State, Binding)` | `err:render.not_found` | `REQ-REN-053` |
| 2 | `render.source_missing_of_binding(State, Binding)` | `err:render.source_not_found` | `REQ-REN-053` |
| 3 | `true` | `ok(render.source_bounds_of(render.projected_vertices(State, Binding)))` | `REQ-REN-053` |

```noema render.source_bounds
def render.source_bounds_of :: array(raster_pos) -> source_bounds.
render.source_bounds_of(Points) := (array.len(Points) == 0 -> SourceBounds(true, 0, 0, 0, 0) ; SourceBounds(false, float.floor(array.min(array.map(raster_x, Points))), float.floor(array.min(array.map(raster_y, Points))), float.ceil(array.max(array.map(raster_x, Points))), float.ceil(array.max(array.map(raster_y, Points))))).
```

`render.projected_vertices` are the `f64` projections (`projection.md` section 2, minus the binding's `ViewSpec.origin`) of every vertex of the rest-pose geometry of the source. `floor` and `ceil` are the exact `f64` operations and each result is an `i32`: every projected position lies inside the origin bound of `2^30` (`camera.md` section 1.1 check 4), so the results fit. The empty box has the four fields of the result equal to zero: `empty` is `true` and the other four fields are `0`.

### type:CameraQuery — Payload enum of the `camera` namespace

- **Owner:** REN

One variant per `qry:camera.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum CameraQuery {
    Get { target: CameraTarget },
}
```

### qry:camera.get — Read a camera

- **Satisfies:** REQ-REN-050
- **Gating:** REQ-REN-050, REQ-REN-060
- **Limits:** none
- **Parameters:** `{ target: CameraTarget }`
- **Result:** `Camera`
- **Errors:** `err:camera.not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ camera.target_exists(State, Target)` | `err:camera.not_found` | `REQ-REN-050` |
| 2 | `true` | `ok(camera.of(State, Target))` | `REQ-REN-050` |

## 4. Errors not defined by other sections

Every code below is returned by a command or query of this file. The render codes of `pipeline.md` section 8 and the GPU codes of
`gpu-architecture.md` section 8 are defined there. The one exception is `err:camera.export_too_large`, which the export command of EXP returns
(`camera.md` section 2) and which no command of this file returns; it is defined here so that its name has one definition.

| Code | Meaning | Payload |
|---|---|---|
| `err:camera.not_found` | The camera target does not exist. | `target` |
| `err:camera.pan_out_of_range` | A pan delta exceeds `2^20` pixels. | `dx`, `dy` |
| `err:camera.zoom_kind_mismatch` | `Export` zoom given for a viewport, or `Display` zoom for a binding. | `target` |
| `err:camera.invalid_zoom` | An export zoom outside `1..=8`, or a display zoom outside `[0.0625, 64.0]` or non-finite (`camera.md` section 2). | `zoom` |
| `err:camera.invalid_projection` | A projection, ppm or camera field is non-finite, out of range, or a bound is exceeded (`projection.md` section 4, `camera.md` section 1.1). | `field` |
| `err:camera.projection_degenerate` | The projection depth vector is zero, or its condition number exceeds `KAPPA_MAX` (`projection.md` section 4). `ProjectionError::Degenerate` has no fields. | none |
| `err:camera.export_too_large` | The export size exceeds `16384` on a side or `2^28` pixels (`camera.md` section 2). Returned by EXP's export command. | `width`, `height` |
| `err:render.not_found` | The binding id does not exist. | `id` |
| `err:render.sprite_not_found` | The binding's sprite does not exist. | `sprite` |
| `err:render.sprite_layer_missing` | The binding's sprite holds no image layer with the derived flag (`camera.md` section 5.4, rule 3). | `sprite` |
| `err:render.out_of_bounds` | A pixel query lies outside the render. | `x`, `y` |
| `err:render.channel_absent` | A pixel query needs a channel that the stored render does not hold (`DEPTH`, `PART`, `MATERIAL` or `ANCHOR`). | `channel` |

Codes that `pipeline.md` section 8 and `gpu-architecture.md` section 8 define and that commands of this file return: `err:render.invalid_view`,
`err:render.too_large`, `err:render.invalid_channels`, `err:render.unsupported_colour_mode`, `err:render.invalid_time`,
`err:render.source_not_found`, `err:render.cache_miss`, `err:render.limit_exceeded`, `err:render.gpu_device_lost`.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.render_view_dim_max` | `4096` | pixels | `REQ-REN-054` |
| `limit.render_camera_target_max` | `1048576` | metres | `REQ-REN-054` |
| `limit.render_origin_bound` | `1073741824` | pixels | `REQ-REN-054` |
| `limit.render_origin_margin` | `4096` | pixels | `REQ-REN-054` |
| `limit.render_export_zoom_min` | `1` | factor | `REQ-REN-050` |
| `limit.render_export_zoom_max` | `8` | factor | `REQ-REN-050` |
| `limit.render_display_zoom_min` | `0.0625` | factor | `REQ-REN-051` |
| `limit.render_display_zoom_max` | `64.0` | factor | `REQ-REN-051` |
| `limit.render_pan_max` | `1048576` | pixels | `AC-REN-052.3` |
| `limit.render_frames_max` | `4096` | frames | `AC-REN-053.1` |
| `limit.render_pixels_max` | `16777216` | pixels | `REQ-REN-011` |

## 5. Requirements

### REQ-REN-060 — Command surfaces

- **Statement:** Every command and query of this file SHALL have a stated MCP tool and CLI form, and every command SHALL list its errors and its
  undo behaviour.
- **Priority:** must

#### AC-REN-060.1 — Complete surface table

- **Criterion:** For each `cmd:` and `qry:` in this file, the `Surfaces` or `Errors` field is present and non-empty (100% of the 10 commands and 5
  queries, checked by `tools/specval.py`).
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["enumerate every cmd: and qry: entry of rendering/commands.md", "read the Surfaces and Errors field of each entry and check it is present and non-empty", "check the counts with tools/specval.py"].
expect := [commands_counted == 10, queries_counted == 5, entries_with_surfaces_or_errors == commands_counted + queries_counted].
```

#### AC-REN-060.2 — Pixel inspection reads stored channels only

- **Criterion:** `qry:render.inspect_pixel` reads every field of `PixelInspection` from the stored output of its request. For a stored render with
  `channels = COLOUR | PART | MATERIAL | ANCHOR` (no `DEPTH`) it returns `err:render.channel_absent` with `channel = "depth"` for every pixel; for a
  stored render with `channels = COLOUR | DEPTH | PART | MATERIAL | ANCHOR` it returns every field, equal to the stored channel values at that pixel
  (exact, 100 pixels of one render).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, render_pixel,
        holds(qry:render.inspect_pixel(fixture.render_state_stored(channels_colour_part_material_anchor()), x(P), y(P)) == Err("render.channel_absent")
              and render.error_channel(qry:render.inspect_pixel(fixture.render_state_stored(channels_colour_part_material_anchor()), x(P), y(P))) == "depth"))
    & all(P, render_pixel,
        holds(qry:render.inspect_pixel(fixture.render_state_stored(channels_colour_depth_part_material_anchor()), x(P), y(P))
              == Ok(render.stored_pixel_inspection(fixture.render_state_stored(channels_colour_depth_part_material_anchor()), x(P), y(P))))).
evidence := [sampled(gen.RenderPixel, 100), sampled(gen.RenderPixel, 100)].
```

### REQ-REN-061 — Undo of document changes

- **Statement:** A binding or binding-camera command SHALL be undone by restoring the exact prior value, and a viewport or derived-store command
  SHALL NOT be undoable.
- **Priority:** must

#### AC-REN-061.1 — Exact restore

- **Criterion:** For a sequence of 100 random binding and camera commands on the reference project, executing then undoing each in reverse yields a
  document equal (byte-equal canonical encoding) to the original, in 100% of 100 sequences.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(100, sequence_of(100, binding_and_camera_command)), reference_project()].
do := [execute_each_in_order(sequence), undo_each_in_reverse(sequence)].
expect := [bytes_equal(canonical_document_after_undo, canonical_document_original), sequences_restored == 100].
```

### REQ-REN-062 — Canonical render is a job

- **Statement:** `render.canonical` and the canonical preview SHALL return `Effect::Job` and SHALL NOT render inside `transition`.
- **Priority:** must

#### AC-REN-062.1 — No render in transition

- **Criterion:** A call to `transition` with `render.canonical` on the reference binding returns exactly one `Effect::Job` and makes zero calls
  into the rasteriser (instrumented counter equal to zero).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(render.transition_effects(render.canonical_command(render.reference_binding())))  == 1
                  and render.is_job_effect(array.at(render.transition_effects(render.canonical_command(render.reference_binding())), 0)))
    & holds(render.rasteriser_calls(render.canonical_command(render.reference_binding())) == 0).
evidence := [concrete, concrete].
```

#### AC-REN-062.2 — Hashes are known before the job runs

- **Criterion:** For a binding of 8 frames, `CanonicalRenderPlan.hashes` is computed with no job run, and equals the hashes of the 8 requests the
  job later stores (8 of 8, exact).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [binding(frames(8))].
do := [compute_canonical_render_plan_hashes_without_running_job(), run_job(), read_stored_request_hashes()].
expect := [plan_hashes == stored_request_hashes, count_equal_hashes == 8].
```

### REQ-REN-063 — Derived renders are content addressed

- **Statement:** Each frame's render SHALL be stored under the hash of its `RenderRequest`, and `qry:render.cache_status` SHALL report presence
  exactly.
- **Priority:** must

#### AC-REN-063.1 — Cache status is exact

- **Criterion:** After `render.canonical` for 8 frames, `qry:render.cache_status` reports 8 present entries; after changing the art direction's key
  light `to_light`, every frame reports absent (8 of 8, exact) for `ref-scene-basic`.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [reference_binding("ref-scene-basic", 8)].
do := [render_canonical(8), change_art_direction_key_light(to_light)].
expect := [cache_status_present_after_render == 8, cache_status_absent_after_key_light_change == 8].
```

### REQ-REN-064 — Deletion of referenced sources

- **Statement:** Deleting an asset used by a binding SHALL remove the binding by cascade, with its derived renders remaining in the derived store.
  Deleting the sprite, a clip or a scene used by a binding SHALL be refused by the reference rules of DATA (`data-model/references.md`), so that
  override layers and the inputs of a binding are never removed silently.
- **Priority:** must

#### AC-REN-064.1 — Cascade removes the binding

- **Criterion:** Deleting the asset of one binding of `ref-scene-basic` removes exactly that binding (count of bindings goes from 1 to 0) and
  leaves its stored renders present in the derived store (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.binding_count(fixture.render_state("ref-scene-basic")) == 1
                  and render.binding_count(render.after_asset_delete(fixture.render_state("ref-scene-basic"))) == 0
                  and render.binding_removed_only(render.after_asset_delete(fixture.render_state("ref-scene-basic")), fixture.render_state("ref-scene-basic")))
    & holds(render.derived_renders_present(render.after_asset_delete(fixture.render_state("ref-scene-basic"))) == true).
evidence := [concrete, concrete].
```

#### AC-REN-064.2 — Sprite deletion is refused

- **Criterion:** Deleting the sprite of one binding of `ref-scene-basic` is refused and the binding count stays at 1 (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.sprite_delete_result(fixture.render_state("ref-scene-basic")) == Err("sprite.in_use")
                  and render.binding_count(fixture.render_state("ref-scene-basic")) == 1).
evidence := concrete.
```

### REQ-REN-065 — Pass timings are reported, never asserted

- **Statement:** `qry:render.pass_timings` SHALL report the timed passes of the most recent `Gpu` presentation in graph order, and SHALL report
  `supported = false` where the timers are unavailable.
- **Priority:** must

#### AC-REN-065.1 — Pass list follows the graph

- **Criterion:** On a native adapter, the pass list of the `ref-scene-basic` preview is the executed subsequence of `[G0, G1, G2, G3, G6, G7]`
  in that order (exact), and the dispatch list is `[cs_depth_max, cs_ordinal_min, cs_resolve]` followed by `cs_shadow_depth_max` when the
  request's shadows flag is true (exact), each dispatch with one entry in microseconds; on a backend that does not report `TimestampQuery` (`simulated_backend(capabilities([]))`) `supported` is `false` and the
  pass list and the dispatch list are absent (exact).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [native_adapter(), reference_preview("ref-scene-basic", shadows(true)), no_timestamp_backend()].
do := [preview_ref_scene_basic_native(), preview_ref_scene_basic_no_timestamp()].
expect := [executed_passes == subsequence(["G0", "G1", "G2", "G3", "G6", "G7"]), dispatch_list == ["cs_depth_max", "cs_ordinal_min", "cs_resolve", "cs_shadow_depth_max"], each_dispatch_entries_in_microseconds == true, no_timestamp_supported == false, no_timestamp_pass_list_absent == true, no_timestamp_dispatch_list_absent == true].
```

## 6. Invariants

#### INV-REN-060 — Queries have no effects

- **Statement:** `qry:render.*` and `qry:camera.*` return no `Effect` and do not change state.
- **Verification:** property

```formal
statement := all(Q, render_or_camera_query_call,
        holds(array.len(render.query_effects(Q)) == 0)
        & holds(render.state_after_query(Q) == state_of(Q))).
evidence := universal.
```

## 7. Types owned by this file

Types used above that are defined elsewhere: `Id<Sprite>` (PXL), `Id<RenderBinding>` (DATA prefix `rbd_`), `PanelId` (UI), `Rgba8`, `PaletteIndex`
(RAS), `JobId` and `JobRequest` (ARCH), `ContentHash` (DATA), `Clip` (ANI), `Scene` and `SceneObject` (ENV), `Asset` (DATA), `RenderSource`,
`RenderOutputSpec`, `FrameRange`, `Camera`, `ZoomLevel`, `DisplayZoom`, `SurfaceAnchor`, `BindingSource` (REN, `pipeline.md`, `camera.md`).
