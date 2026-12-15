# Viewport state, zoom and view model

Owner: UI. This file defines `ViewportState` and the value types it holds, the viewport binding that
says what a viewport shows, the zoom model of the interactive viewport, the pan and fit algorithms,
the easing of zoom and fit, the pixel probe source, the view presets and the status values. Commands
that change the state are in `commands.md`; overlays and inspection modes are in `overlays-inspection.md`;
manipulation and comparison are in `manipulation.md`.

## 1. Ownership and layer

`ViewportState` is part of `UiState` (contracts.md §3, layer `ui`). It is plain serializable data.
It is not undoable (contracts.md §3). Its persisted part is limited to the preferences listed in §1.2.
Every viewport is identified by a `PanelId` owned by the application shell. `ViewportState`, `ViewportPrefs` and
every type of this area that a `Command`, `QueryResult` or `AppState` names are core types in the state crate
`eidovra-ui-model`, and the view functions that read them are in `eidovra-view` (rulings-r1 R1.1 and R1.2;
crate-graph.md). The egui host in `eidovra-ui` only draws what `eidovra-view` returns and translates input into
commands. The camera value `Camera` and the preview mode `PreviewMode` are REN types
(`rendering/camera.md` §1, `rendering/commands.md` §1). This area does not redefine them.

### 1.1 Types

### type:ViewportState

- **Owner:** UI

```rust
/// Viewport state of one viewport panel. Stored in UiState.viewports.
/// Owner: UI. Keyed by PanelId in UiState.viewports (OrdMap, deterministic order).
pub struct ViewportState {
    pub panel: PanelId,                         // UI (shell)
    pub binding: Option<ViewportBinding>,       // §1.4: what the viewport shows; None shows nothing
    pub camera: Camera,                         // REN: projection, target, view size, display_zoom; camera.projection is the one holder of the orthographic view (§2)
    pub preview: PreviewMode,                   // REN: Canonical | Gpu
    pub perspective_active: bool,               // §2: true shows the Perspective inspection; the view kind is derived, never stored
    pub perspective: PerspectiveInspect,        // §5; used only when perspective_active is true
    pub inspect: InspectMode,                   // overlays-inspection.md §3.3
    pub overlays: OverlaySet,                   // overlays-inspection.md §1
    pub isolation: Option<LayerIsolation>,      // overlays-inspection.md §4
    pub pixel_probe: bool,                      // true: the pixel readout is enabled (§7)
    pub sync: Option<SyncGroupId>,              // manipulation.md §5
    pub compare: Option<CompareState>,          // manipulation.md §6
    pub gizmo: GizmoSettings,                   // manipulation.md §4.1
    pub ease: Option<ViewEase>,                 // §3.7: the zoom or fit ease in progress; session state of the viewport, replayable from Tick times
    pub status: ViewportStatus,                 // §8; derived for display, stored for MCP reads
    pub zoom_fit: bool,                         // §3.9: true is the zoom state Fit, the host draws the largest scale of §3.5 that fits the viewport rectangle and `camera.display_zoom` is not the drawn zoom; false is a stored scale
}
```

### type:ViewportPrefs

- **Owner:** UI

```rust
/// Persisted preference subset of the viewport (layouts and preferences only; contracts.md §3).
pub struct ViewportPrefs {
    pub wheel: WheelBehaviour,                  // §1.5; interactions/input-mapping.md §2.2
    pub default_view: ViewChoice,               // §2; a Custom choice carries its projection
    pub overlays: OverlaySet,                   // default overlay visibility for new viewports
    pub gizmo_snap: bool,                       // default true
    pub layouts: OrdMap<WorkspaceId, ViewportLayout>,   // S20, ADR-1520: views shown by the Document viewport of each workspace; absent means the preset default; omitted from the stored form when empty
}

/// How many views a workspace's Document viewport shows (S20). A UI value: never in a document, request or hash.
pub enum ViewportLayout {
    One,
    TwoUp { vertical_split: bool },   // two views, side by side (false) or stacked (true)
    Quad,                             // four views in a 2 x 2 grid
}

/// What an unmodified wheel notch does (input-mapping §2.2). The default is LinePixelPan.
pub enum WheelBehaviour {
    LinePixelPan,   // Line units zoom, Pixel units pan
    Zoom,           // both units zoom
    Pan,            // both units pan
}
```

```rust
/// Upper bounds used by this area. All are enforced by the transition that would exceed them.
pub const VIEWPORTS_MAX: usize = 8;            // viewports per workspace session (UiState.viewports)
pub const SYNC_GROUP_MEMBERS_MAX: usize = 4;   // views in one synchronized group
pub const SYNC_GROUPS_MAX: usize = 4;
pub const ISOLATION_LAYERS_MAX: usize = 256;   // layers in one LayerIsolation
pub const GUIDES_VISIBLE_MAX: usize = 256;     // guides drawn per viewport (ASE guide limit is larger; the viewport draws the first 256 by id order and reports the rest in the status)
pub const PERSPECTIVE_DISTANCE_MIN_M: f64 = 0.05;
pub const PERSPECTIVE_DISTANCE_MAX_M: f64 = 1000.0;
pub const PERSPECTIVE_FOV_MIN: f64 = 0.17453292519943295;
pub const PERSPECTIVE_FOV_MAX: f64 = 1.5707963267948966;
pub const PERSPECTIVE_FOV_DEFAULT: f64 = 0.6108652381980153;
```

### 1.2 Persistence

- `ViewportPrefs` is a field of the shell's `Preferences` (application-shell/types.md §2), stored by the
  preference store (PLAT). The reduced-motion setting is `Preferences.reduced_motion` and is not in
  `ViewportPrefs` (accessibility/reduced-motion.md §1). The workspace layout that holds `PanelId`s is persisted
  by the shell (`WorkspaceLayout`).
- `ViewportState` is not persisted. On application start every viewport starts with the values
  `ViewportState::default_for(panel, &ViewportPrefs)` (§1.3), so its `binding` is `None` until a
  document is shown in it.
- Each `ViewportState` field that holds a document id (`binding`, `LayerIsolation`, `CompareState`) is
  cleared when the referenced document is closed. The clearing is part of the document-close
  transition of PER and is observed by the viewport through the domain event, not by polling.

### 1.3 Defaults

```rust
impl ViewportState {
    pub fn default_for(panel: PanelId, prefs: &ViewportPrefs) -> ViewportState;
}
```

| Field | Default |
|---|---|
| `binding` | `None` |
| `camera` | `Camera` default of `rendering/camera.md` §1 with `projection` = the projection of `prefs.default_view` (REN `DEFAULT_PROJECTION` for the initial `Dimetric2to1`; for a `Perspective` default, `DEFAULT_PROJECTION`), `display_zoom = DisplayZoom(4.0)`, `view_width` and `view_height` set to the viewport's physical size in canonical pixels at zoom 1 (rounded down, min 1) |
| `preview` | `PreviewMode::Canonical` |
| `perspective_active` | `prefs.default_view == ViewChoice::Perspective` (initially `false`, so the derived view is `Dimetric2to1`) |
| `ease` | `None` |
| `perspective` | `PerspectiveInspect::DEFAULT` (§5) |
| `inspect` | `InspectMode::Normal` |
| `overlays` | `prefs.overlays` (initially: guides on, selection outline on, gizmos on, all others off, so grid and rulers are off) |
| `isolation`, `sync`, `compare` | `None` |
| `pixel_probe` | `false` |
| `gizmo` | `GizmoSettings { snap: prefs.gizmo_snap, ..GizmoSettings::DEFAULT }` |
| `status` | `ViewportStatus::Ready` |
| `zoom_fit` | `false` (a viewport with no document shows the default scale; the first bind of a document sets Fit, §3.9) |

**View size writer (DEF-UI-R11-581).** `camera.view_width` and `camera.view_height` are written by one transition only: the shell's layout pass.
On the first UI frame in which a viewport panel has a rectangle, and on every later frame in which the panel rectangle `(w_pt, h_pt)` in logical
points changes, `eidovra-ui` issues `cmd:camera.set` (REN, `rendering/commands.md` §2) with a `Viewport` target and the stored camera whose
`view_width = clamp(floor(w_pt * s), 1, 4096)` and `view_height = clamp(floor(h_pt * s), 1, 4096)`, where `s` is the platform scale factor of §3.4
(the panel rectangle is measured in logical points, so `w_pt * s` is its width in device pixels, independent of the UI scale `u`). That command is a REN `camera.*` command, so REQ-UI-500 already allows it. A rectangle with a zero side
issues no command and sets `ViewportStatus::Hidden` (§8). The command is not undoable and writes nothing else.

The default display zoom of 4 is a decision: at 4 times the canonical pixel size a 256 px sprite
is 1024 physical pixels, which fits a 1920 px wide window beside a panel column (ADR-0974). It is the zoom of a viewport that no
document has been bound to yet. The first bind of a document in a session sets the zoom state Fit (section 3.9, ADR-1644: the
start-up blank sprite is 64 x 64, and at 1920 by 1080 it shows at display zoom 10).

The defaults of `overlays` are the same value in this file, in `overlays-inspection.md` §1 and in
`ViewportPrefs.overlays` (contract issue CI-UI-15 in `_interfaces.md` covers the shell's copy).

The table of section 1.3 and the defaults of `ViewportPrefs` (`ViewportPrefs.wheel` is `LinePixelPan`, `default_view` is `Dimetric2to1`, `gizmo_snap` is true, section 1.1; `overlays` is `overlay_set.default` of `overlays-inspection.md` section 1), restated. `view_width` and `view_height` are written by the layout pass on the first frame that gives the panel a rectangle (the view size writer above), so the start-up value keeps the camera default of `rendering/camera.md` section 1, 256 by 256 (ledger WG-6730, row 8).

```noema viewport_state.default_for
def viewport_prefs.default :: viewport_prefs.
viewport_prefs.default := ViewportPrefs(LinePixelPan(), Dimetric2to1(), overlay_set.default, true, map.empty()).

def viewport_state.default_for :: panel_id -> viewport_prefs -> viewport_state.
viewport_state.default_for(Panel, Prefs) :=
    ViewportState(Panel, None(),
                  Camera(projection.default, Vec3(0.0, 0.0, 0.0), 256, 256, ZoomLevel(1), DisplayZoom(4.0)),
                  Canonical(), false, perspective_inspect.default, Normal(), overlays(Prefs), None(), false, None(), None(),
                  GizmoSettings(gizmo_snap(Prefs), Translate(), World()), None(), Ready(), false).
```

### 1.4 Viewport binding

### type:ViewportBinding

- **Owner:** UI

```rust
/// What one viewport shows: one REN render source of one document, at one frame. Set by cmd:viewport.bind.
pub struct ViewportBinding {
    pub document: Id<Document>,     // DATA; the document must be open
    pub source: RenderSource,       // REN rendering/pipeline.md §2; Asset or Scene variant
    pub frame: u32,                 // frame index of the bound sprite, 0-based, in sprite frame order (ASE)
}
```

- The binding is `None` for a new viewport. `cmd:viewport.bind` sets it or clears it. A binding to a
  document that is not open is refused (`err:viewport.document_not_open`).
- The binding is cleared when its document closes (§1.2). The shell rebinds the viewport when the
  user activates a document; that rebinding is one `cmd:viewport.bind` issued by the shell. The first rebind to a document in a
  session sets the zoom state Fit, as `cmd:viewport.fit` with `Content` does (section 3.9); a rebind to a document that was bound before in the
  session keeps its zoom and pan. The window, which shows the active sprite without a stored binding (section 10), does this in
  `app.bound` (`architecture/runtime.md` section 2.2).

#### 1.4.1 Canonical request of a viewport

A viewport with a binding has one canonical request. It is a pure function of the viewport state, the
document snapshot and the effective art direction (ADR-0987):

```rust
/// Builds the REN render request of the viewport's canonical view. Pure.
pub fn viewport_request(state: &ViewportState, binding: &ViewportBinding, art: ContentHash) -> RenderRequest;

/// The request hash is REN's content hash of the RenderRequest value (rendering/pipeline.md §3).
pub fn viewport_request_hash(state: &ViewportState, binding: &ViewportBinding, art: ContentHash) -> ContentHash;
```

- `RenderRequest.source` is `binding.source`. The frame's start time in the sprite timeline is the time
  of `binding.frame` (ASE frame durations).
- `RenderRequest.camera` is `state.camera` with `display_zoom` set to `DisplayZoom(1.0)`. Display zoom
  is never an input of a canonical render (INV-UI-501). The camera target is passed as it is; REN applies
  its snapping rule (`rendering/camera.md` §4.1).
- `art` is the content hash of the effective `ArtDirection` of `binding.document` (ART).
- The hash is recomputed when it is needed. It is not stored in `ViewportState`. The canonical output
  is stored by REN in the derived store under this hash, so the store is the only place the output lives.
- `ViewportStatus::Rendering { job, request }` carries the hash that the viewport waits for (§8).

#### 1.4.2 Visible content

The viewport draws the stored `RenderOutput` of `viewport_request_hash` when it is present. Otherwise it
shows `Rendering` and requests `render.canonical` through `Effect::Job`. The GPU preview of
`PreviewMode::Gpu` is drawn from the same request (`rendering/commands.md` `render.request_preview`). The GPU
pipeline is integer arithmetic after the quantization boundary, so its output is bit-identical to the canonical
output (ADR-0016). No viewport state depends on a tolerance between the two.

Where this area names the emitted code, the rules of this file are the behaviour of the Noema definitions of
the functional core (ADR-0015): the viewport state, zoom, pan, fit and the pixel probe are core functions, and the
tests of §1 to §7 check the emitted Rust against Noema's reference machine.

### 1.5 Wheel behaviour

`ViewportPrefs.wheel` is a `WheelBehaviour` (§1.2). Its three values select among the unmodified-wheel rows of the table in
`interactions/input-mapping.md` §2.2 for each wheel unit: `LinePixelPan` gives G-03 (`Line`, zoom) and G-07 (`Pixel`, pan), `Zoom` gives G-03 and G-31
(`Pixel`, zoom), and `Pan` gives G-30 (`Line`, pan) and G-07. Ctrl+wheel and Shift+wheel ignore it.

### 1.6 Tiled Mode (REQ-UI-520, REQ-ASE-053, ADR-1152, ADR-1201)

Tiled Mode is viewport display: the viewport shows repeated copies of the bound canvas. `ViewportState` has **no** tiled field
(DEF-UI-R11-581). The setting is ASE's per-sprite session value (`qry:tool.tiled_mode`) and the copy count is a function of that value, of
`camera` and of the view size; `eidovra-view` computes `TiledDisplay { mode: TiledMode, copies: u32 }` from them each frame
(`tiled-mode.md` §1). Nothing writes it, so it has no transition and no exception to REQ-UI-500. The type, the limits, the status line text
and the rule that the copies are drawn only are in `tiled-mode.md` §1; the display rule is `overlays-inspection.md` §9.

## 2. Views

### type:ViewKind

- **Owner:** UI

```rust
/// The view of a viewport. A derived tag: it is a function of the stored state and is never stored (INV-UI-502; contracts.md §17 rule 2, ADR-0073).
pub enum ViewKind {
    Front,                 // camera.projection equals the REN preset ProjectionFamily::Front
    Dimetric2to1,          // camera.projection equals REN DEFAULT_PROJECTION (Axonometric 2:1)
    Custom,                // any other projection that REN validate_projection accepts
    Perspective,           // §5: volumetric inspection; not a canonical projection
}

/// A requested view: the payload of cmd:viewport.set_view and the type of ViewportPrefs.default_view.
pub enum ViewChoice {
    Front,
    Dimetric2to1,
    Custom(Projection),    // any Projection accepted by REN validate_projection
    Perspective,
}

/// The one function that gives the view of a viewport.
pub fn view_kind(state: &ViewportState) -> ViewKind;   // Perspective if state.perspective_active; else Front, Dimetric2to1 or Custom by camera.projection (field-by-field equality)
```

Rules:

1. **One holder (DEF-UI-R7-585).** The canonical projection of a viewport is `camera.projection` and nowhere else. `ViewKind` names which
   projection it is and carries no projection value, and no field of `ViewportState` stores the view kind, so `camera.projection` and a stored
   view cannot disagree (contracts.md §17 rule 2). `cmd:camera.set` with a `Viewport` target may change `camera.projection`; the view kind is
   then recomputed by `view_kind` and is `Front`, `Dimetric2to1` or `Custom` by the new projection, with `perspective_active` unchanged
   (while it is true the view stays `Perspective` and the new projection takes effect when it is cleared).
2. `Front`, `Dimetric2to1` and `Custom` are canonical projections: parallel, or, for a `Custom` whose projection has family `Perspective`
   (ADR-1517), the canonical perspective of `projection.md` §2.3. The projection they use is the one
   REN validates (`projection.md` §4). Every pixel shown is the canonical projection of the
   content. The canonical renderer is not changed by the view kind; it is changed by `camera.projection` (INV-UI-501).
3. `Perspective` (`perspective_active`) is a viewport-only inspection of volumetric source geometry (`Mesh3` of GEO), distinct from a canonical
   perspective projection (ADR-1517). It
   produces no canonical pixels, and it never appears in a `RenderRequest`, an export or a
   golden image (contracts.md §7.3, second bullet). While it is active, `camera.projection` keeps the last orthographic projection and the canonical overlays of
   `overlays-inspection.md` §3 (pixel inspection, depth inspection) are disabled and the status
   line says `Perspective inspection: not canonical`.
4. `cmd:viewport.set_view` with `Front`, `Dimetric2to1` or `Custom(p)` replaces `camera.projection` by the preset or `p`, keeps `camera.target` and
   sets `perspective_active` to false. With `Perspective` it sets `perspective_active` to true and leaves `camera` unchanged. The camera target is
   re-snapped by REN's rule (`camera.md` §4.1) when the view is drawn at zoom 1 for a binding; the viewport keeps its fractional target.
5. A `Custom(p)` whose `p` fails `validate_projection` is refused with
   `err:viewport.view_invalid`, carrying the REN code as `details.cause`. The state is unchanged.
6. `Top` and `Side` views are `Custom` projections. Version 1 ships no preset for them (ADR-0975, amended by ADR-0073).

## 3. Zoom

### 3.1 Two kinds of zoom

| Kind | Type | Range | Changes | Undo |
|---|---|---|---|---|
| Display zoom | `DisplayZoom(f64)` (REN) | `[0.0625, 64.0]` (rulings-r1 R5.3) | `camera.display_zoom` of the viewport | none (`ui`) |
| Export zoom | `ZoomLevel(u8)` (REN) | `1..=8` | binding camera only | via REN |

The viewport never changes `ZoomLevel`. Export zoom is set through `camera.set_zoom` with a
binding target (REN). This area only handles display zoom.

Units: display zoom `z` is **logical points per canonical pixel**. At `z = 4` one canonical pixel
spans 4 logical points, and an offset of 10 logical points is `10 / 4 = 2.5` canonical pixels.

### 3.2 Zoom step table

```rust
/// Discrete display zoom levels reached by wheel steps, keyboard steps, fit and the zoom menu.
/// 68 entries in ascending order: 0.0625, 0.125, 0.25, 0.5, then every integer from 1.0 to 64.0.
pub const DISPLAY_ZOOM_STEPS: [f64; 68] = [0.0625, 0.125, 0.25, 0.5, 1.0, 2.0, /* ... */ 63.0, 64.0];
```

- Every integer level `1..=64` is a **pixel-perfect level** (rulings-r1 R5.3). At an integer level each
  canonical pixel covers an integral number of physical pixels when the display scale factor is integral (§3.4).
- Fractional levels `0.0625`, `0.125`, `0.25` and `0.5` are for overview only. They are displayed with the
  nearest-neighbour rule of REN `camera.md` §2 and the pixel-size variance it allows.
- The table is ordered; `next_step(z)` returns the smallest entry strictly greater than `z`, and
  `prev_step(z)` the largest entry strictly smaller. At the ends the step is clamped (no wrap). A wheel notch
  or `In`/`Out` moves one entry.
- A committed display zoom is an entry of this table, or any exact multiple of `0.25` in `[0.25, 64.0]`.
  A `ZoomStep::Set` value outside that set is refused (`commands.md` `ZoomRefusal`). Values that a pinch
  produces during a gesture are transient preview values and are never committed (`interactions/input-mapping.md` §4.1).

The fit rule of §3.5 and this table amend ADR-0974 (which states `[0.25, 16.0]`, a 14-entry table and an integer-only fit);
the amendment is recorded in ADR-0146 items 1 and 7, and restated in `viewport/index.md`, section "Amendment to ADR-0974". The display range `[0.0625, 64.0]` is the pixel editor parity range of 6.25 percent to 6400 percent
(rulings-r1 R5.3). It supersedes the 16x bound of ADR-0974 and ADR-0988 and the REN bound of `camera.md` §1
check 5, which REN must align (a deficiency raised for REN). The export zoom `ZoomLevel` stays `1..=8`
(ADR-0414). The bound is not a source figure taken from the brief.

### 3.3 Zoom around an anchor

Zoom keeps the canonical raster point under the anchor at the same screen point. The anchor is a
`ZoomAnchor` (`commands.md` §1): `ViewCentre` for keyboard and menu steps, `Screen { x, y }` for wheel,
Ctrl+wheel and pinch (the pointer position, or the pinch centre clamped into the view, in logical points;
`interactions/state-machines.md` §2.2).

```
Inputs:  z0 (old display zoom), z1 (new display zoom), p (anchor, screen points, logical),
         C (view centre, screen points), R0 (raster point at the view centre before the change, f64)
Step 1:  R_p = R0 + (p - C) / z0                  // raster point under the anchor, before
Step 2:  R1 = R_p - (p - C) / z1                  // raster centre after, keeps R_p under p
Step 3:  target1 = inverse_map(R1, depth = target0.depth)   // projection.md §2.1
Output:  camera.display_zoom = z1, camera.target = target1
```

Units: `(p - C)` is in logical points and `z` is logical points per canonical pixel, so `(p - C) / z`
is in canonical pixels. `inverse_map` is REN's affine inverse at the depth of the current target, so the
depth component is unchanged (`camera.md` §4.2). For `ViewCentre`, `p = C` and the formula reduces to
`R1 = R0`.

Worked example: `z0 = 4`, `z1 = 8`, anchor 10 logical points right of the view centre. `R_p = R0 + 2.5`,
`R1 = R_p - 10 / 8 = R0 + 1.25`. The canonical pixel at `R0 + 2.5` stays 10 points right of centre.

### 3.4 Physical pixel rule

**The one scale of the viewport rules (DEF-UI-R11-588).** Let `s` be the platform scale factor (the monitor scale: `devicePixelRatio` in the browser, the
native monitor scale on a desktop host; `accessibility/ui-scaling.md` §1). One logical point is `s` device pixels. The UI scale `u` does **not** enter any
rule of this area that concerns canonical pixels: the canvas is drawn in device pixels at `z * s` per canonical pixel, so the pixel-perfect rule below,
`ScaleNotIntegral`, the grid rule (`overlays-inspection.md` §2) and the view size of §1.3 are functions of `z` and `s` only. The egui value
`pixels_per_point` is `p = s * u`; it sizes chrome, gizmos and rulers (`ui-scaling.md` §3), and the host converts a pointer position from egui points to logical
points by multiplying by `u`, so `ScreenPoint` and `z` stay in logical points whatever `u` is. A UI scale of 1.25 on a platform scale of 1.0 therefore leaves
`s = 1.0`, and every level is still pixel-perfect.
The physical size of one canonical pixel is `z * s` device pixels.

1. When `z * s` is an integer, every canonical pixel edge lies on a device pixel boundary and every
   canonical pixel has exactly `z * s` device pixels. This holds for all pixel-perfect levels when
   `s` is an integer (1.0, 2.0).
2. When `z * s` is not an integer, canonical pixel `i` covers the device pixels
   `[floor(i * z * s), floor((i + 1) * z * s))` (nearest-neighbour, REN `camera.md` §2). Its width `w_i` is
   `floor(z * s)` or `ceil(z * s)` and never another value. The exact levels of a scale are those integer levels
   with `z * s` integral: for `s = 1.25` the multiples of 4 (4, 8, ..., 64); for `s = 1.5` the even levels; for
   `s = 1.0` and `s = 2.0` every integer level. The viewport draws the non-exact levels with the uneven widths
   above; it never rounds the level itself (AC-UI-501.6).
3. The view origin is snapped to a device pixel before drawing, so the grid and the canonical
   pixels never shift by sub-device amounts when the view is still.
4. Warning policy: `ScaleNotIntegral { z, scale }` is shown in the status line when `s` is not an integer
   and `z` is a pixel-perfect level for which `z * s` is not an integer. It is never shown when `s` is an
   integer, so it is never shown at the default scale of 1.0 or at 2.0. Warnings never block input.

Worked example, `s = 1.25`, `z = 3`: `z * s = 3.75`, edges at device pixels 0, 3, 7, 11, 15. Widths are
3, 4, 4, 4 and every width is 3 or 4. The four widths sum to 15, which is `4 * 3.75` rounded down.

### 3.5 Fit

```rust
pub enum FitTarget {
    Content,        // bounding box of the visible content of the bound source (§1.4), from `qry:render.source_bounds` (`type:SourceBounds`)
    Selection,      // bounding box of selection.items (manipulation.md §4.3 for gizmo bounds)
    Canvas,         // the canvas of the sprite at zoom 1
    Pixel { x: i32, y: i32, radius: u32 }, // a canonical pixel and its neighbourhood, for inspection
}
```

Algorithm `fit_display_zoom(box_px, view_px, s)`:

```
box_px  = (w, h) canonical pixels of the target (integer rounding up of the box)
view_px = (W, H) logical points of the viewport minus its margin (MARGIN = 16 points each side)
fit     = min(W / w, H / h)                       // f64, unitless (points per canonical pixel)
z       = largest entry e of DISPLAY_ZOOM_STEPS with e <= fit   // one rule for every fit value
if no entry is <= fit:
    z = 0.0625                                    // the smallest committable level
```

The content box of `FitTarget::Content` is the result of `qry:render.source_bounds` for the binding, a `type:SourceBounds`
(`x0 <= x < x1`, `y0 <= y < y1`, half-open, canonical pixels); `box_px` is `(x1 - x0, y1 - y0)`, and `SourceBounds.empty` set
means there is no content and the fit leaves the view unchanged. The probe readout of §7.2 reads `PixelInspection.depth`
as the `u32` depth code, shown only with the derived signed depth `DC - 2^31` (`overlays-inspection.md` §5).

One rule covers every fit value (DEF-UI-R1-555; it refines ADR-0974, whose integer rule is its `fit >= 1.0` case).
For `fit >= 1.0` it is the largest integer level not above `fit`, capped at 64. Below 1.0 it is the largest of
`0.0625`, `0.125`, `0.25` or `0.5` not above `fit`. The shell's menu description of fit must state this same rule
(the shell's row `ui:menu.view.zoom_fit` states it word for word, confirmed by the viewport owner in round 5). The target becomes the centre of the box, with fractional values allowed.

#### 3.5.1 Zoom rectangle

The Zoom tool's drag (`editor/pixel-editor/tools/navigation-picking.md` §3) defines a rectangle in canvas (canonical raster) pixels. The viewport fits it as a fit target with `box_px = (w, h)`, the rectangle's width and height in canonical pixels rounded up: `z` is `fit_display_zoom(box_px, view_px, s)` of this section, the largest entry of `DISPLAY_ZOOM_STEPS` not above `min(W / w, H / h)`, and the target becomes the centre of the rectangle. This is the pixel editor's rule (the largest zoom level at which the rectangle fits, centred); a rectangle of 100 x 50 pixels in a view of 1000 x 600 points (view_px 968 x 568) gives `fit = 9.68` and `z = 9.0`. A rectangle larger than the view at the smallest level leaves `z = 0.0625`. [checks: AC-ASE-021.7]

For a sprite document in the application window, which shows the active sprite without a stored binding (section 10), `Content` is the canvas of the active
sprite, `(width, height)` of its size, also when the sprite is blank: a blank sprite has a box to fit, and the fit leaves the target at the canvas centre.
The panel rectangle `(W, H)` of the algorithm is the body of the Document group of the window (`view.body_w`, `view.body_h` of group 2).

`Pixel` fit uses `z = 16.0` clamped to the largest pixel-perfect level that makes the
`(2*radius+1)` neighbourhood fit, minimum `8.0`.

### 3.6 Zoom errors

- A non-finite zoom or anchor is refused with `err:viewport.invalid_zoom` (command level, `commands.md`).
  Its details carry the input as a `NumberValue` (`commands.md` §1), never as a raw non-finite number.
- A zoom outside `[0.0625, 64.0]` after clamping is never produced: the algorithm clamps first.

### 3.7 Easing

- The durations are the `Motion` fields of the design system (ADR-0959 item 3, `design-system/tokens.md` §9):
  `Motion::view_zoom_ease_ms = 120` for zoom steps and `Motion::view_fit_ease_ms = 200` for fit, when reduced motion is
  off (`accessibility/reduced-motion.md` §2). With reduced motion on both values are 0 and the change is instant.
  These are the only transitions of the viewport chrome; no other element eases (ADR-0959 item 3).
- The easing is a function of explicit time: `t = clamp((now - start) / duration, 0, 1)`, where `now` is the
  last `Tick` time (contracts.md §8) and `start` is the `Timestamp` of the command. Its curve is
  `e(t) = 1 - (1 - t)^2` (ease-out quadratic).
- The interpolated quantity for a zoom step is `log2` of the display zoom: the drawn zoom is
  `2^(log2 z0 + e(t) * (log2 z1 - log2 z0))`. For fit it is also the target, interpolated componentwise
  with the same `e(t)`. The anchor of §3.3 is held at every frame of the ease, so the canonical point under
  the anchor does not move while the zoom changes.
- **Placement (DEF-UI-R7-583).** The easing is presentation state of the viewport, and it is replayable state, not boundary state: the stored
  `camera` holds the final value at once, and the ease in progress is the field `ViewportState.ease` of `UiState.viewports`, so a recorded `Tick`
  sequence reproduces every drawn frame (rulings-r1 R11.1: the boundary keeps only raw platform handles and never a gesture or ease state; rulings-r1 R1.2).
  The ease is written by the command that starts it (`viewport.set_zoom`, `viewport.fit`) and cleared by the `Tick` whose `now - start >= duration` and
  by the next zoom command, which replaces it (below). The drawn zoom and target are pure functions of `camera`, `ease` and the last `Tick` time.

- A new zoom that arrives during an ease retargets it: the new ease starts from the drawn zoom and target at
  the time of arrival, with its own anchor and duration. Zoom steps never queue.
- While an ease runs the viewport requests `Effect::Timer` for the next frame boundary. When it ends, no timer
  is requested.

### type:ViewEase

- **Owner:** UI

```rust
/// The zoom or fit ease in progress (§3.7). Times are Tick timestamps (contracts.md §8); no host clock is read.
pub struct ViewEase {
    pub from_zoom: f64,          // the drawn display zoom when the ease started, in [0.0625, 64.0]
    pub to_zoom: f64,            // the committed display zoom, equal to camera.display_zoom
    pub from_target: Vec3,       // the drawn camera target when the ease started
    pub to_target: Vec3,         // the committed camera target, equal to camera.target
    pub anchor: ZoomAnchor,      // the anchor held at every frame of the ease (§3.3)
    pub start: Timestamp,        // the Tick time of the command
    pub duration_ms: u32,        // Motion::view_zoom_ease_ms (120) or Motion::view_fit_ease_ms (200); no ease is stored when reduced motion makes it 0
}
```

The ease is never persisted and never an input of a canonical render (INV-UI-501).

### 3.8 The wheel and the zoom keys at the window (WG-6866)

The window applies a wheel event over the sprite canvas and the zoom keys to the `ViewportState` of `ui:panel.viewport` itself, as `app.input_step` (`architecture/runtime.md` section 2.2) routes them. Every function below is a function of the `app_state` and of the numbers of the event, so a replay of the same events gives the same states.

- **The ladder.** `viewport.ladder_at(I)` is entry `I` of `DISPLAY_ZOOM_STEPS` (section 3.2): `0.0625`, `0.125`, `0.25`, `0.5`, then `I - 3` for `I` from 4 to 67. `viewport.step_in(Z, N)` is `N` applications of `next_step` to `Z` (clamped at 64), and `viewport.step_out(Z, N)` is `N` applications of `prev_step` (clamped at 0.0625). They are defined for every committed zoom, a multiple of `0.25` as well as a table entry.
- **The anchor.** `viewport.zoomed_at(State, Px, Py, W, H, K)` zooms by `K` notches (`K` positive is `In`) about the screen point `(Px, Py)` of a window of `W` by `H` logical points. The view centre `C` is the centre of the body of the Document group, `(view.body_x + view.body_w / 2, view.body_y + view.body_h / 2)` of section 10, which is where `view.canvas_draw` centres the canvas. The rule is that of section 3.3 in the offsets `view.target_x` and `view.target_y` of the drawn camera: the offset changes by `(P - C) * (1 / z0 - 1 / z1)` on each axis, so the canonical point under `P` before and after is the same, and the anchor lies in the view because the caller checks it (a wheel outside the body is not a canvas event). `viewport.zoomed_at` writes `camera.display_zoom` and `camera.target` and nothing else, and stores no ease: `view.canvas_draw` draws the committed camera, so a stored ease would never be drawn (the stored value is the final value at once, `commands.md` `cmd:viewport.set_zoom`).
- **Rounding.** `view.canvas_draw` places the canvas at integer points: its left edge is `Bx + Bw / 2 - Wp / 2 - round(target_x * z)` with integer divisions and a rounded canvas width `Wp`. Each of the three roundings moves the canvas by less than one point, so the drawn canvas differs from the exact placement by less than 3 points on each axis, and the canonical point under the pointer differs between two states by less than `3 / z0 + 3 / z1` canonical pixels on each axis. This is the rounding of AC-UI-501.9.
- **Pan.** `viewport.panned(State, Dx, Dy)` moves the content by the pointer delta `(Dx, Dy)` in logical points as section 4.1 says: `view.target_x` and `view.target_y` each decrease by the delta over `z`.

```noema viewport.wheel
def viewport.ladder_at :: int -> f64.
viewport.ladder_at(I) :=
    ( I =< 0 -> 0.0625
    ; I == 1 -> 0.125
    ; I == 2 -> 0.25
    ; I == 3 -> 0.5
    ; f64.of_int(min(I - 3, 64)) ).

def viewport.floor_index :: f64 -> int.
viewport.floor_index(Z) :=
    ( Z < 0.125 -> 0
    ; Z < 0.25 -> 1
    ; Z < 0.5 -> 2
    ; Z < 1.0 -> 3
    ; min(67, 3 + f64.floor_to_i64(Z)) ).

def viewport.ceil_index :: f64 -> int.
viewport.ceil_index(Z) :=
    ( Z =< 0.0625 -> 0
    ; Z =< 0.125 -> 1
    ; Z =< 0.25 -> 2
    ; Z =< 0.5 -> 3
    ; ( f64.of_int(f64.floor_to_i64(Z)) < Z -> min(67, 4 + f64.floor_to_i64(Z)) ; min(67, 3 + f64.floor_to_i64(Z)) ) ).

def viewport.step_in :: f64 -> int -> f64.
viewport.step_in(Z, N) := viewport.ladder_at(min(67, viewport.floor_index(Z) + N)).

def viewport.step_out :: f64 -> int -> f64.
viewport.step_out(Z, N) := viewport.ladder_at(max(0, viewport.ceil_index(Z) - N)).

def viewport.placed :: app_state -> f64 -> f64 -> f64 -> app_state.
viewport.placed(State, Tx, Ty, Z) :=
    V is view.viewport_state(State),
    Cam is camera(V),
    V1 is ViewportState(panel(V), binding(V),
                        Camera(projection(Cam), Vec3(Tx, 0.0 - Ty, z(target(Cam))), view_width(Cam), view_height(Cam), export_zoom(Cam), DisplayZoom(Z)),
                        preview(V), perspective_active(V), perspective(V), inspect(V), overlays(V), isolation(V), pixel_probe(V),
                        sync(V), compare(V), gizmo(V), ease(V), status(V), false),
    app_state.with_ui(State, ui_state.with_viewports(ui(State), map.insert(viewports(ui(State)), ui.viewport_panel, V1))).

def viewport.zoomed_at :: app_state -> int -> int -> int -> int -> int -> app_state.
viewport.zoomed_at(State, Px, Py, W, H, K) :=
    Z0 is view.zoom_f(State),
    Z1 is ( K > 0 -> viewport.step_in(Z0, K) ; viewport.step_out(Z0, 0 - K) ),
    Cx is view.body_x(W, 2) + view.body_w(W, 2) / 2,
    Cy is view.body_y(H, view.layout_fit(State), 2) + view.body_h(H, view.layout_fit(State), 2) / 2,
    A is 1.0 / Z0 - 1.0 / Z1,
    viewport.placed(State,
                    view.target_x(State) + f64.of_int(Px - Cx) * A,
                    view.target_y(State) + f64.of_int(Py - Cy) * A,
                    Z1).

def viewport.canvas_left :: app_state -> int -> int -> int.
viewport.canvas_left(State, W, Sw) :=
    view.body_x(W, 2) + view.body_w(W, 2) / 2 - f64.round_half_even(f64.of_int(Sw) * view.zoom_f(State)) / 2
    - f64.round_half_even(view.target_x(State) * view.zoom_f(State)).

def viewport.canvas_top :: app_state -> int -> int -> int.
viewport.canvas_top(State, H, Sh) :=
    view.body_y(H, view.layout_fit(State), 2) + view.body_h(H, view.layout_fit(State), 2) / 2 - f64.round_half_even(f64.of_int(Sh) * view.zoom_f(State)) / 2
    - f64.round_half_even(view.target_y(State) * view.zoom_f(State)).

def viewport.canonical_x :: app_state -> int -> int -> int -> f64.
viewport.canonical_x(State, W, Sw, Px) := f64.of_int(Px - viewport.canvas_left(State, W, Sw)) / view.zoom_f(State).

def viewport.canonical_y :: app_state -> int -> int -> int -> f64.
viewport.canonical_y(State, H, Sh, Py) := f64.of_int(Py - viewport.canvas_top(State, H, Sh)) / view.zoom_f(State).

def viewport.zoomed_to :: app_state -> f64 -> app_state.
viewport.zoomed_to(State, Z) := viewport.placed(State, view.target_x(State), view.target_y(State), Z).

def viewport.panned :: app_state -> f64 -> f64 -> app_state.
viewport.panned(State, Dx, Dy) :=
    Z is view.zoom_f(State),
    viewport.placed(State, view.target_x(State) - Dx / Z, view.target_y(State) - Dy / Z, Z).
```

### 3.9 Fit is a zoom state; the first view of a document is Fit (WG-6975, ADR-1644)

The zoom of a viewport is either a scale (`camera.display_zoom`, `zoom_fit` false) or **Fit** (`zoom_fit` true). In Fit the host draws the content at the scale of the fit rule of section 3.5 for the laid-out rectangle of the viewport, and so follows every resize; the application holds no window size and no scale (Noema `docs/design/app-runtime.md` sections 4.3 and 6.3: `view` takes no size, the canvas node is a surface with `zoom` `ZoomFit`).

- **First view.** The first time the viewport is bound to a document in a session (start-up blank document, New, Open), the shell sets Fit (`viewport.fit_set`), as `cmd:viewport.fit` with `Content` does. When the document is bound again later in the session, the shell issues the bind only: the document keeps the zoom state it had, Fit or a scale, and its pan.
- **Where the fact is kept.** `UiTransient.viewed`, the set of the ids of the documents the viewport has been bound to in this session (`application-shell/view-models.md` section 6): session-only window state, never in `AppState`, never persisted, never undoable. A closed document may stay in it, because ids are never reused.
- **Leaving Fit.** Every zoom action (wheel, zoom keys, `cmd:viewport.set_zoom`) and every pan stores a scale and ends Fit. A zoom action from Fit starts from the scale in use, which the event reports: every surface event carries `scale` in thousandths (`app-runtime.md` section 6.4), and `viewport.zoomed_from(State, Z0, K)` below takes `Z0 = scale / 1000`. A zoom key has no pointer and no event of the surface; it uses the last scale an event of the surface reported, and with none the application's default scale (`app-runtime.md` section 6.4).
- **Fit again.** `cmd:viewport.fit` and View > Fit to window set Fit.
- **The rule the host's `ZoomFit` realises.** Eidovra needs integer levels for pixel art, so the host's Fit scale is `viewport.fit_level` of `viewport.fit_value` below: section 3.5 with its margin of 16 points on each side. The view declares it as `ZoomFit(FitSteps(), viewport.fit_margin)`: Noema's whole-number fit steps and a margin in points (`app-runtime.md` sections 6.3 and 6.4, WG-6983).

Worked example: the start-up sprite is 64 x 64 and the window is 1920 by 1080 points. The body of the Document group is 1308 by 729 points, the fit area is `1308 - 32 = 1276` by `729 - 32 = 697`, `fit = min(1276 / 64, 697 / 64) = 10.890625`, so the display zoom is 10 and the canvas is 640 by 640 points.

```noema viewport.first_fit
def viewport.fit_margin :: int.
viewport.fit_margin := 16.

def viewport.fit_value :: int -> int -> int -> int -> f64.
viewport.fit_value(Vw, Vh, Bw, Bh) :=
    f64.min(f64.of_int(max(1, Vw - 2 * viewport.fit_margin)) / f64.of_int(Bw),
            f64.of_int(max(1, Vh - 2 * viewport.fit_margin)) / f64.of_int(Bh)).

def viewport.fit_level :: f64 -> f64.
viewport.fit_level(F) := viewport.ladder_at(viewport.floor_index(F)).

def viewport.fit_set :: app_state -> app_state.
viewport.fit_set(State) :=
    V is view.viewport_state(State),
    V1 is ViewportState(panel(V), binding(V), camera(V), preview(V), perspective_active(V), perspective(V), inspect(V), overlays(V), isolation(V),
                        pixel_probe(V), sync(V), compare(V), gizmo(V), ease(V), status(V), true),
    app_state.with_ui(State, ui_state.with_viewports(ui(State), map.insert(viewports(ui(State)), ui.viewport_panel, V1))).

def viewport.zoomed_from :: app_state -> f64 -> int -> app_state.
viewport.zoomed_from(State, Z0, K) :=
    viewport.zoomed_to(State, ( K > 0 -> viewport.step_in(Z0, K) ; viewport.step_out(Z0, 0 - K) )).
```

## 4. Pan

### 4.1 Fractional display pan

`viewport.pan` takes a pointer delta `(dx, dy)` in logical points, positive `dx` right and positive `dy` down.
The content follows the pointer: a rightward drag moves the drawn content right, so the camera target moves
left by the same amount.

```
delta_raster = (dx, dy) / z                        // canonical pixels, f64
target'      = inverse_map(R_centre - delta_raster, depth = target.depth)
```

The depth component is unchanged. The viewport's `camera.target` is fractional. The canonical render of the
same camera is always taken after REN's snap (`camera.md` §4.1, §4.3), so a fractional viewport pan never
produces a non-aligned canonical buffer.

Worked example: `z = 4`, a 10-point rightward drag moves `R_centre` by `-2.5` canonical pixels, and the
canonical content moves 2.5 canonical pixels rightward on screen.

A drag pan is a preview until release (ADR-0995): the viewport draws the pending offset and issues one
`cmd:viewport.pan` with the total delta on release.

### 4.2 Integer pan

Keyboard pan moves by whole canonical pixels through REN `camera.pan` (`commands.md` of REN,
`cmd:camera.pan`, integer `dx`, `dy`). The arrow keys do this only while the canvas cursor is off and the view is orthographic (`interactions/input-mapping.md` §3.5, the one statement of the
arrow binding): a plain arrow moves by 1 canonical pixel and Shift+arrow by 8
canonical pixels. The sign follows the same rule as §4.1: Arrow
Right moves the view to the right, so the content moves left.

### 4.3 Pan limits

The target is limited to `|target| <= 2^20` (REN `camera.md` §1.1 check 2). A pan that would exceed the
limit is clamped component-wise to the limit and the status line shows `PanLimitReached`. The
clamp is not an error.

## 5. Perspective inspection

### type:PerspectiveInspect

- **Owner:** UI

```rust
/// Viewport-only camera for volumetric inspection. Never reaches REN, export or goldens.
pub struct PerspectiveInspect {
    pub pivot: Vec3,           // GEO Vec3, metres; orbit centre. DEFAULT: the origin. cmd:viewport.reset_perspective sets the bounds centre
    pub yaw: f64,              // radians, in (-pi, pi]; rotation about world +Y; wrapped by wrap_pi after every change
    pub pitch: f64,            // radians, [-pi/2 + 0.01, pi/2 - 0.01]
    pub distance: f64,         // metres, [PERSPECTIVE_DISTANCE_MIN_M, PERSPECTIVE_DISTANCE_MAX_M]
    pub fov_y: f64,            // radians, [PERSPECTIVE_FOV_MIN, PERSPECTIVE_FOV_MAX] (10 and 90 degrees); the panel shows degrees and converts at the edge (contracts section 7.1)
}

impl PerspectiveInspect {
    pub const DEFAULT: PerspectiveInspect = PerspectiveInspect {
        pivot: Vec3::ZERO, yaw: 0.6, pitch: 0.5, distance: 2.0, fov_y: PERSPECTIVE_FOV_DEFAULT,
    };
    pub fn eye(&self) -> Vec3;        // pivot + distance * (cos p sin y, sin p, cos p cos y)
    pub fn validate(&self) -> Result<(), ViewportError>;
}

/// wrap_pi maps any finite angle to (-pi, pi]: wrap_pi(x) = x - 2*pi*ceil((x - pi) / (2*pi)).
pub fn wrap_pi(x: f64) -> f64;
```

The constant `PerspectiveInspect::DEFAULT`, restated:

```noema perspective_inspect.default
def perspective_inspect.default :: perspective_inspect.
perspective_inspect.default := PerspectiveInspect(Vec3(0.0, 0.0, 0.0), 0.6, 0.5, 2.0, 35.0).
```

- Trigonometric functions come from `eidovra-math` (contracts.md §10). The perspective view is not
  a domain output, but the same wrapper is used so that the numbers shown in the status line agree
  across platforms.
- Orbit changes `yaw` and the result is wrapped by `wrap_pi`, so a yaw that leaves the range returns to it.
  `validate` accepts a yaw in `(-pi, pi]` and refuses any other finite value with `err:viewport.perspective_invalid`.
- Field of view is vertical and the aspect ratio is the viewport's physical width over height.
- Near plane: `distance * 0.01`; far plane: `distance * 100.0`. Depth precision is the GPU's; the
  perspective view does not expose depth values.
- Validation failure returns `err:viewport.perspective_invalid` with `details.field` naming the
  field, `details.bound` and `details.value` (a `NumberValue`, `commands.md` §1).
- An empty document keeps the pivot at the origin (`DEFAULT`). A document with content has its pivot reset to
  the bounds centre by `cmd:viewport.reset_perspective`.

## 6. Multiple viewports and workspaces

- One `ViewportState` exists per viewport panel. Panels are created and closed by the shell
  (`panel.*`, owned by UI). A viewport whose panel is closed is removed from `UiState.viewports`
  in the same transition.
- `VIEWPORTS_MAX = 8`. A `viewport.*` command that would create a ninth viewport is refused with
  `err:viewport.limit_exceeded`.
- The viewport identity is the `PanelId`. Moving a panel between dock areas keeps its
  `ViewportState` (ADR-0901 keeps the layout tree separate from the state).

## 7. Pixel probe

### 7.1 Probe source

The probe source is one canvas position, chosen by this precedence rule:

1. If the canvas cursor is on (`UiState.canvas_cursor` for this viewport, `accessibility/keyboard-focus.md` §3),
   the source is the cursor's raster pixel `cursor_raster(cursor, state)` (`keyboard-focus.md` §3.1, the same formula as below).
2. Otherwise, if the pointer is over the canvas, the source is the pointer position converted by the formula below.
3. Otherwise there is no source and the readout is hidden.

With `pixel_probe == true`, the pointer position over the canvas is converted to a canonical raster
coordinate `(x, y)` by the inverse of the viewport transform (§3.3 with `z` and the centre):

```
x = floor(R_centre.x + (p.x - C.x) / z)            // integer raster index
y = floor(R_centre.y + (p.y - C.y) / z)
```

### 7.2 Probe value

The probe value is read with `qry:render.inspect_pixel` (REN) on the request hash of the viewport's canonical
request, `viewport_request_hash(state, binding, art)` (§1.4.1), with `x` and `y` as the probe source. While the
request has no stored output, the readout shows `Rendering` and requests `render.canonical` with `Effect::Job`.
The probe never reads GPU output (contracts.md §13). It reads the canonical output even while isolation is on,
so the readout's colour row is canonical (ADR-0987). Probe details are in `overlays-inspection.md` §5.

## 8. Status line

`ViewportStatus` is computed from the state and displayed in element `panel.viewport.status`
(REN `rendering/commands.md` names this element). The stored value is serialised as the MCP reads it
(`qry:viewport.get`, `commands.md` §3).

### type:ViewportStatus

- **Owner:** UI

```rust
pub enum ViewportStatus {
    Ready,
    Hidden,                                          // the view has no size; the view is not drawn
    Rendering { job: JobId, request: ContentHash },  // the canonical request that the job computes (§1.4.1)
    Warning(ViewportWarning),
    Error(ViewportError),
}

pub enum ViewportWarning {
    ScaleNotIntegral { z: f64, scale: f64 },           // §3.4 rule 4
    PerspectiveNotCanonical,                           // §2 rule 3
    PanLimitReached,                                   // §4.3
    GuidesTruncated { shown: u32, total: u32 },        // state §1.1 GUIDES_VISIBLE_MAX
    GpuFallback { feature: CapabilityId },             // PLAT CapabilityId; rendering/gpu-capabilities.md §4
    GridHiddenAtZoom { physical_px: f64 },             // overlays-inspection.md §2: z * s below GRID_MIN_PHYSICAL_PX
    IsolationNoLayers,                                 // overlays-inspection.md §4
    OutlineSimplified,                                 // overlays-inspection.md §8.5
    GizmoMixedSelection,                               // manipulation.md §4.1
    CanvasSizeChanged,                                 // manipulation.md §6.3
    PixelsDiffer { count: u64 },                       // manipulation.md §6.2, exact count of differing canonical pixels
    CursorAt { x: i32, y: i32 },                       // the cursor's raster index, cursor_raster of keyboard-focus.md §3.1; shown while the canvas cursor is on
    PanLimitActive,                                    // reserved for a pan that is held at the limit by a drag
}
```

| Warning | Trigger | Field that drives it | Status text |
|---|---|---|---|
| `ScaleNotIntegral` | §3.4 rule 4 | `z`, display scale | `Scale not integral` |
| `PerspectiveNotCanonical` | `perspective_active` | `perspective_active` | `Perspective inspection: not canonical` |
| `PanLimitReached` | §4.3 clamp | `camera.target` | `Pan limit reached` |
| `GuidesTruncated` | more than `GUIDES_VISIBLE_MAX` guides | guide count | `Guides truncated: N of M shown` |
| `GpuFallback` | capability row is absent | `preview` | `GPU fallback: <feature>` |
| `GridHiddenAtZoom` | `z * s < GRID_MIN_PHYSICAL_PX` with grid on | `z`, `overlays` | `Grid hidden at this zoom` |
| `IsolationNoLayers` | `Only` isolation and no listed layer exists | `isolation` | `Isolation: no layers` |
| `OutlineSimplified` | §8.5 limit | outline vertex count | `Outline simplified` |
| `GizmoMixedSelection` | mixed kinds in `selection.items` | `gizmo`, selection | `Gizmo: mixed selection` |
| `CanvasSizeChanged` | compare sides of different sizes | `compare` | `Canvas size changed` |
| `PixelsDiffer` | compare job complete | `compare` | `N pixels differ` |
| `CursorAt` | canvas cursor on | cursor state | `Cursor x, y` |

- `ViewportStatus::Hidden` is set when the view has zero size (`viewport/index.md` §14); the
  view is not drawn and commands still succeed with a view size of at least 1.
- The status line text is the only human-readable form. The MCP form is the serialised variant and its fields,
  so an agent reads `Warning` with `ScaleNotIntegral { z, scale }` and does not parse text.
- `PanLimitActive` is reserved by this area for drags; no command produces it in version 1.
- Warnings never block input.

## 9. References

- Brief section 14 (viewport list) and section 2 (non-negotiable technical requirements), in
  `requirements/source-brief.md`.
- `rendering/camera.md` (Camera, DisplayZoom, pan and snapping), `rendering/projection.md`,
  `rendering/commands.md` (camera and render commands), `rendering/pipeline.md` §2 (RenderSource).
- ADR-0004, ADR-0414, ADR-0415, ADR-0416, ADR-0901, ADR-0974, ADR-0975, ADR-0987, ADR-0988.
- `editor/pixel-editor/tools/navigation-picking.md` (Hand, Zoom and temporary tools).
- Ease-out quadratic: `e(t) = 1 - (1 - t)^2` is a closed form; no external source is cited for it.

## 10. The body as definitions (WG-6736)

`view.viewport(State, W, H)` is what the viewport adds to the Document group of `preset(pixel_edit)` (group 2) over the `sunken` body that `view.dock` draws (`view-models.md`, view_dock). It reads the `ViewportState` of the panel
`ui:panel.viewport` in `UiState.viewports` (section 1.3 gives it when the map holds none: `viewport_state.default_for`).

**The zoom label.** At the right of the strip of the Document group, 8 points from its right edge and 64 points wide, `view.zoom_text` of the display zoom: the display zoom `z` (`camera.display_zoom`, section 3.1) as a percent,
`z * 100` written with up to two decimals and no trailing zero, then `%` ("400%" at the default zoom 4; "6.25%" at 0.0625; `workspaces/pixel-edit.md` REQ-UI-667: the range 6.25% to 6400%), in the `numeric` text style
(monospace, `text_secondary`), right aligned. The label is shown with or without a document, because the display zoom is state of the viewport, not of a document. The strip is the place the mockup gives
(`mockups/pixel-edit.svg`); `workspaces/pixel-edit.md` section 5 puts "the zoom controls and the zoom field" in "the viewport's status row", which no document defines (ledger of WG-6736).

**The canvas (WG-6781, decision R1).** When a sprite is active (`view.active_sprite`, `frontend/application-shell/view-models.md`), the body draws the composite of the sprite's active frame as one `Surface` node over the Document group body (WG-6874): the host's surface `app.surface_id`, which `app.step` patches from the composite (`architecture/runtime.md` section 2.4), at the scale `z` (`ZoomScale` of `1000 z`), or `ZoomFit` while `zoom_fit` is true (the host then draws the Fit scale of section 3.9 and the application holds none), with the surface point under the centre of the body that puts the canvas rectangle below where it was. Behind it, the backdrop `Checker` of the two tokens `viewport_checker_a` and `viewport_checker_b` (`design-system/color.md` section 6), cells of 8 points from the canvas's top left, drawn by the host. The canvas rectangle is `round(W x z)` by `round(H x z)` points for the sprite size `W x H` and the display zoom `z` (`camera.display_zoom`, section 3.1). It is centred in the Document group body (`preset(pixel_edit)` group 2 less the tab strip) and moved by the camera target: the target's `x` and `y` are the offset of the pan in canonical pixels, a pan to the right moves the content left as section 4.1 says. The pixels are those of the sprite's canvas composite (`DerivedStore.composites`, `architecture/state-model.md` section 3.1; `architecture/incremental-computation.md` section 5.1; WG-6837, ADR-1089): the straight-alpha RGBA of `raster/compositing.md` section 8.4 and the blocks of `raster/` that it names, packed for the host as `r + 256 g + 65536 b + 16777216 a` in row-major order from the top left. The view composes nothing and passes no pixel: the step writes the composite of the active document's active sprite (`view.canvas_composite`) to the surface when its revision changes. The composite is kept by `composite.refresh` at the end of every step and equals the full recomposition `composite.full` of the sprite's active frame (REQ-PERF-067). With no active frame, or no composite for the sprite, the surface is freed and the node shows only the backdrop. The sprite is not a `RenderSource` (section 1.4), so the canonical request of section 1.4.1 does not describe the composite, and it is not an entry of the content-addressed store. Without a sprite the body is the `sunken` fill and the zoom label, as before. The readings of the pan, of the projection and of the composite are in `tools/eidovra-spec/ledger-WG-6781-d.md`.

```noema view.viewport
def view.viewport_state :: app_state -> viewport_state.
view.viewport_state(State) :=
    map.get_or(viewports(ui(State)), ui.viewport_panel, viewport_state.default_for(ui.viewport_panel, viewport_prefs.default)).

def view.zoom_hundredths :: viewport_state -> int.
view.zoom_hundredths(V) := math.round_half_even(case(display_zoom(camera(V)), [ DisplayZoom(Z) => Z ]) * 10000.0).

def view.zoom_text :: int -> str.
view.zoom_text(P) :=
    str.concat(str.concat(view.int_text(P / 100),
                          ( P rem 100 == 0 -> ""
                          ; ( P rem 10 == 0 -> str.concat(".", int.to_text((P rem 100) / 10))
                            ; str.concat(( P rem 100 < 10 -> ".0" ; "." ), int.to_text(P rem 100)) ) )),
               "%").

def view.zoom_preset_index :: f64 -> int.
view.zoom_preset_index(Z) :=
    F is viewport.floor_index(Z),
    ( F >= 35 -> 8 ; F >= 19 -> 7 ; F >= 11 -> 6 ; F >= 7 -> 5 ; F >= 5 -> 4 ; F >= 4 -> 3 ; F >= 3 -> 2 ; F >= 2 -> 1 ; 0 ).

def view.zoom_preset_text :: int -> str.
view.zoom_preset_text(I) := view.zoom_text(math.round_half_even(viewport.ladder_at(app.zoom_preset(I)) * 10000.0)).

def view.zoom_options :: ui.color -> array(ui.choice_item).
view.zoom_options(C) := array.tabulate(9, I, view.choice(view.zoom_preset_text(I), view.face(NoPic(), view.zoom_preset_text(I), C, NoTrail()), true)).

def view.zoom_nodes :: app_state -> i32 -> i32 -> array(ui.node).
view.zoom_nodes(State, W, H) :=
    T is ds.theme_id(State),
    X is view.body_x(W, 2),
    Y is view.body_y(H, view.layout_fit(State), 2) - view.toolbar_h,
    Zt is view.zoom_text(view.zoom_hundredths(view.viewport_state(State))),
    Z is view.zoom_f(State),
    [ view.fill(X, Y, view.body_w(W, 2), view.toolbar_h, theme.panel(T))
    , Scoped(Rect(X + ds.content_inset, Y + ds.bar_pad_y, 332, ds.control_slot_h), At(Name("viewport-toolbar"), NoKey(), Auto(), 0), Toolbar(), view.label("Viewport toolbar"),
            [ FaceButton(At(Name("centre-view"), NoKey(), Auto(), 61000), Rect(X + ds.content_inset, Y + ds.bar_pad_y, ds.control_slot_h, ds.control_slot_h), view.label("Centre view"),
                         view.face_icon(view.pic("ui:glyph.house", ds.ui_glyph.house), theme.text_primary(T), NoTrail()), true, false,
                         help.tip(61000), help.text(61000))
            , Dropdown(At(Name("zoom"), NoKey(), Auto(), 61001), Rect(X + ds.content_inset + 28, Y + ds.bar_pad_y, 84, ds.control_slot_h), view.label("Zoom"),
                       view.face(NoPic(), Zt, theme.text_primary(T), Chevron()), view.zoom_options(theme.text_primary(T)),
                       view.zoom_preset_index(Z), true, help.tip(61001), help.text(61001))
            , FaceButton(At(Name("zoom-out"), NoKey(), Auto(), 61002), Rect(X + ds.content_inset + 116, Y + ds.bar_pad_y, ds.control_slot_h, ds.control_slot_h), view.label("Zoom out"),
                         view.face_icon(view.pic("ui:glyph.minus", ds.ui_glyph.minus), theme.text_primary(T), NoTrail()), true, false,
                         help.tip(61002), help.text(61002))
            , Slider(At(Name("zoom-level"), NoKey(), Auto(), 61003), Rect(X + ds.content_inset + 144, Y + ds.bar_pad_y, 160, ds.control_slot_h), view.label("Zoom level"), viewport.floor_index(Z), 0, 67, 1, true,
                     help.tip(61003), help.text(61003))
            , FaceButton(At(Name("zoom-in"), NoKey(), Auto(), 61004), Rect(X + ds.content_inset + 308, Y + ds.bar_pad_y, ds.control_slot_h, ds.control_slot_h), view.label("Zoom in"),
                         view.face_icon(view.pic("ui:glyph.plus", ds.ui_glyph.plus), theme.text_primary(T), NoTrail()), true, false,
                         help.tip(61004), help.text(61004)) ]) ].
```

```noema view.canvas
def view.zoom_f :: app_state -> f64.
view.zoom_f(State) :=
    case(display_zoom(camera(view.viewport_state(State))), [ DisplayZoom(Z) => Z ]).

def view.target_x :: app_state -> f64.
view.target_x(State) := x(target(camera(view.viewport_state(State)))).

def view.target_y :: app_state -> f64.
view.target_y(State) := 0.0 - y(target(camera(view.viewport_state(State)))).

def view.canvas_composite :: app_state -> sprite -> option(sprite_composite).
view.canvas_composite(State, S) :=
    case(active_document(session(State)),
         [ None() => None()
         , Some(D) => composite.shown(derived(State), D, S, view.active_frame(State)) ]).

def view.surface_centre :: int -> int -> int -> f64 -> i64.
view.surface_centre(B, Bw, Origin, Z) := f64.round_half_even(f64.of_int(2 * (B - Origin) + Bw) * 500.0 / Z).

def view.canvas_draw :: app_state -> sprite -> i32 -> i32 -> array(ui.node).
view.canvas_draw(State, S, W, H) :=
    Z is view.zoom_f(State),
    Bx is view.body_x(W, 2),
    By is view.body_y(H, view.layout_fit(State), 2),
    Bw is view.body_w(W, 2),
    Bh is view.body_h(H, view.layout_fit(State), 2),
    Left is viewport.canvas_left(State, W, width(size(S))),
    Top is viewport.canvas_top(State, H, height(size(S))),
    T is ds.theme_id(State),
    [ Surface(At(Name("canvas"), NoKey(), Auto(), 60000), Rect(Bx, By, Bw, Bh), view.label("Canvas"),
              SurfaceView(app.surface_id, ( zoom_fit(view.viewport_state(State)) -> ZoomFit(FitSteps(), viewport.fit_margin) ; ZoomScale(f64.round_half_even(Z * 1000.0)) ),
                          view.surface_centre(Bx, Bw, Left, Z), view.surface_centre(By, Bh, Top, Z), [],
                          Checker(theme.viewport_checker_a(T), theme.viewport_checker_b(T), 8), false, NoCursor()),
              [], help.tip(60000), help.text(60000)) ].

def view.canvas_nodes :: app_state -> i32 -> i32 -> array(ui.node).
view.canvas_nodes(State, W, H) :=
    case(view.active_sprite(State),
         [ None() => []
         , Some(S) => view.canvas_draw(State, S, W, H) ]).

def view.viewport :: app_state -> i32 -> i32 -> array(ui.node).
view.viewport(State, W, H) :=
    array.concat(view.canvas_nodes(State, W, H), view.zoom_nodes(State, W, H)).
```
