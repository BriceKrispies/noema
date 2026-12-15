# Viewport commands, queries and errors

Owner: UI. This file defines the `viewport` namespace (`cmd:viewport.*`, `qry:viewport.*`), the
error codes `err:viewport.*`, and the data types used only by them. The `selection` namespace is in
`interactions/selection-commands.md`. Display zoom and camera values are changed through REN commands as
stated in §2.

All commands in this file change `ui` state only (`UiState.viewports`). None is undoable
(contracts.md §3). None produces an effect except `Effect::Notify` for refused input and the
`Effect::Job` requests the viewport needs (`render.canonical` for the canonical request of a binding and
for compare sides, `viewport/state.md` §1.4). Each command is an entry of `Command::Viewport(ViewportCommand)`
(architecture/state-model.md §1).

## 1. Data used by the commands

### type:NumberValue

- **Owner:** UI

```rust
/// A number carried in an error detail. JSON cannot encode NaN or infinity, so every detail carries the
/// classification instead of a raw f64 (contracts.md §16).
pub enum NumberValue {
    Finite(f64),
    NaN,
    PosInf,
    NegInf,
}
```

- JSON form: `Finite(v)` serialises as the JSON number `v`; the other variants serialise as the strings
  `"NaN"`, `"+Infinity"` and `"-Infinity"`. The MCP error mapping uses this form for every `details` field
  of `ViewportError`.

### type:ZoomStep

- **Owner:** UI

```rust
pub enum ZoomStep {
    In,                       // next DISPLAY_ZOOM_STEPS entry above the current zoom
    Out,                      // next entry below
    Actual,                   // display zoom 1.0 (pixel-perfect 1:1)
    Level(u8),                // one of 1..=64 (every integer entry of DISPLAY_ZOOM_STEPS); other values refused
    Fit(FitTarget),           // viewport/state.md §3.5
    Set(f64),                 // explicit display zoom; committed only when finite, in [0.0625, 64.0], and either a DISPLAY_ZOOM_STEPS entry or an exact multiple of 0.25 (state.md §3.2)
}
```

### type:ZoomAnchor

- **Owner:** UI

```rust
/// The screen point that a zoom keeps fixed (viewport/state.md §3.3).
pub enum ZoomAnchor {
    ViewCentre,               // keyboard and menu steps
    Screen { x: f64, y: f64 } // logical points, inside the view: 0 <= x <= W and 0 <= y <= H
}
```

- A `Screen` anchor that is non-finite or outside the view is refused with `err:viewport.invalid_zoom`.

### type:SetZoomArgs

- **Owner:** UI

```rust
pub struct SetZoomArgs { pub panel: PanelId, pub step: ZoomStep, pub anchor: ZoomAnchor }
```

- Wheel steps and trackpad pinch use `Screen` anchors (the pointer position or the pinch centre). Keyboard and
  menu steps use `ViewCentre`. An agent that omits the anchor gets `ViewCentre`, the stated default.

### type:ZoomRefusal

- **Owner:** UI

```rust
pub enum ZoomRefusal {
    NotFinite,        // the input is NaN or infinite
    OutOfRange,       // finite but outside [0.0625, 64.0]
    NotCommittable,   // finite and in range, but neither a table entry nor a multiple of 0.25 (Set), or not an integer level 1..=64 (Level)
    AnchorOutside,    // a Screen anchor outside the view
}
```

### type:HitKind

- **Owner:** UI

```rust
pub enum HitKind { Canvas, Gizmo, Guide, Ruler, Joint, IkEndEffector, IkPole, PhysicsBody, PhysicsCollider, KeyLight, SceneObject }
```

### type:HitCandidate

- **Owner:** UI

```rust
pub struct HitCandidate {
    pub kind: HitKind,
    pub target: HitTarget,
    pub depth: f64,                // larger = nearer (contracts.md §7.3); NaN never produced
}
```

### type:Visibility

- **Owner:** UI

`Visibility` is `On`, `Off` or `Toggle` (`cmd:viewport.set_overlay`): the bit of the overlay in the stored `OverlaySet` is set, cleared, or inverted.

```rust
pub enum Visibility { On, Off, Toggle }
```

### type:HitTarget

- **Owner:** UI

```rust
pub enum HitTarget {
    Node(Id<Node>),
    Bone(Id<Bone>),
    Chain(Id<IkChain>),
    Body { body: BodyId, anchor: Option<AnchorRef> }, // PHY BodyId and the body's anchor if it has one (physics/sandbox-control.md §2)
    Collider(ColliderId),          // PHY ColliderId (physics/sandbox-control.md §2.1)
    KeyLight,                      // the art direction key light (ADR-0417); point and spot lights are `SceneObject` (rulings-r1 R9.1)
    SceneObject(Id<SceneObject>),
    Guide(Id<Guide>),
    Ruler { axis: RulerAxis },     // a ruler strip (overlays-inspection.md §3.1)
    CompareDivider,                // the divider of a Split comparison; hit-tested only while `compare` is Some with mode Split (manipulation.md §6; interactions/canvas-drags.md §2)
    GizmoHandle(GizmoHandle),      // manipulation.md §4.3
    CanvasPixel { x: i32, y: i32 },
}

pub enum RulerAxis { Horizontal, Vertical }
```

### type:ViewportError

- **Owner:** UI

```rust
pub enum ViewportError {
    NotFound { panel: PanelId },
    DocumentNotOpen { document: Id<Document> },
    LimitExceeded { what: ViewportLimit },
    InvalidZoom { input: NumberValue, reason: ZoomRefusal },
    InvalidPan { field: &'static str, input: NumberValue },
    InvalidInput { field: &'static str, input: NumberValue },   // qry:viewport.hit_test only: a non-finite x or y, or a non-finite or out-of-range radius_pt
    ViewInvalid { cause: ErrorCode },      // REN code (err:camera.*), e.g. camera.projection_degenerate
    PerspectiveInvalid { field: &'static str, bound: f64, value: NumberValue },
    IsolationSpriteNotFound { sprite: Id<Sprite> },
    SyncGroupFull { group: SyncGroupId },
    SyncGroupMissing { group: SyncGroupId },
    CompareRevisionNotFound { revision: RevisionId },
}

pub enum ViewportLimit { Viewports, SyncGroupMembers, SyncGroups, IsolationLayers, Outline }
```

- `ViewportError` is the typed error of every command in this file. Each variant maps one-to-one onto the
  `err:viewport.*` code of §4 (contracts.md §16). `details` serialises the variant's fields with the JSON
  forms of `NumberValue` and `ZoomRefusal` (`snake_case` variant names).
- `ErrorCode` is contracts.md §16's stable code type.

## 2. Commands

### type:ViewportCommand — Payload enum of the `viewport` namespace

- **Owner:** UI

One variant per `cmd:viewport.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ViewportCommand {
    Bind { panel: PanelId, binding: Option<ViewportBinding> },
    SetView { panel: PanelId, view: ViewChoice },
    SetZoom { panel: PanelId, step: ZoomStep, anchor: ZoomAnchor },
    Pan { panel: PanelId, dx: f64, dy: f64 },
    Fit { panel: PanelId, target: FitTarget },
    SetOverlays { panel: PanelId, overlays: OverlaySet },
    SetOverlay { panel: PanelId, overlay: OverlayKind, visible: Visibility },
    SetInspect { panel: PanelId, mode: InspectMode },
    Isolate { panel: PanelId, isolation: Option<LayerIsolation> },
    SetPixelProbe { panel: PanelId, enabled: bool },
    SetPerspective { panel: PanelId, perspective: PerspectiveInspect },
    ResetPerspective { panel: PanelId },
    SetGizmo { panel: PanelId, gizmo: GizmoSettings },
    SyncSet { panel: PanelId, group: Option<SyncGroupId>, fields: SyncFields },
    CompareSet { panel: PanelId, compare: Option<CompareState> },
}
```

### cmd:viewport.bind — Set or clear what a viewport shows

- **Satisfies:** REQ-UI-500, REQ-UI-519
- **Gating:** REQ-UI-500, REQ-UI-519
- **Effects:** none
- **Limits:** none
- **Generator:** gen.ViewportBinding
- **Payload:** `{ panel: PanelId, binding: Option<ViewportBinding> }`. `None` clears the binding.
- **Result:** `ViewportState`.
- **Errors:** `err:viewport.not_found`, `err:viewport.document_not_open`.
- **Undo:** None (`ui`).
- **Behaviour:** the binding is stored as given after validation of the document. The canonical request is
  derived from it (`viewport/state.md` §1.4.1); no render starts inside the transition. The status becomes
  `Rendering` on the next frame that finds no stored output.
- **Surfaces:** UI: element `panel.viewport.source` (source picker, shown in the viewport header); MCP tool
  `viewport_bind`; CLI `eidovra viewport bind`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `binding.doc_not_open(State, Binding)` | `err:viewport.document_not_open` | `REQ-UI-500` |
| 3 | `true` | `ok(viewport.bound(State, Panel, Binding), viewport.stored(viewport.bound(State, Panel, Binding), Panel), [])` | `REQ-UI-500`, `AC-UI-500.3` |

`State` is the application state before the command; `Panel` and `Binding` (an `Option<ViewportBinding>`) are the payload fields. `viewports(S)` is the `UiState.viewports` map of `S`.
`viewport.stored(S, P)` is the `ViewportState` of `P` in `S`. `binding.doc_not_open(S, B)` holds when `B` is `Some(V)` and the document `V.document` is not a key of
`documents(session(S))`. `viewport.bound(S, P, B)` is `S` with the binding of `P` set to `B` (`None()` clears it); no render starts in the transition (state section 1.4.1), so the command has no effect.

```noema gen.ViewportBinding
def gen.ViewportBinding :: u64 -> u64 -> option(viewport.binding).
gen.ViewportBinding(Seed, Case) :=
    Some(ViewportBinding(rand.range(seed.derive(Seed, "document"), Case, 0, 3),
                         rand.pick(seed.derive(Seed, "source"), Case, [Asset(), Scene()]),
                         rand.range(seed.derive(Seed, "frame"), Case, 0, 7))).
```

The generator draws the `Some` binding of the payload: the document is an index of the golden set, the source one of the two `RenderSource` variants and the frame one of the first eight frames, all flattened (ledger). The panel is one of the viewports of the test session.

### cmd:viewport.set_view — Choose the view of a viewport

- **Satisfies:** REQ-UI-503, REQ-UI-504, REQ-UI-562
- **Gating:** REQ-UI-500, REQ-UI-503, REQ-UI-504, REQ-UI-519, REQ-UI-562
- **Effects:** none
- **Limits:** none
- **Payload:** `{ panel: PanelId, view: ViewChoice }` (`viewport/state.md` §2; the stored view is derived from `camera.projection`, ADR-0073)
- **Result:** `ViewportState` (the stored value after the change; `viewport/state.md` §1.1).
- **Errors:** `err:viewport.not_found`, `err:viewport.view_invalid` (for `Custom`, cause = REN
  code of `validate_projection`).
- **Undo:** None (`ui`).
- **Surfaces:** UI: element `menu.view.projection`, element `panel.viewport.view`; shortcut element `shortcut.viewport.perspective` (toggles `Perspective`; default `Shift+P` on the canvas context, ADR-0976); MCP tool `viewport_set_view`; CLI `eidovra viewport view`.
- **Behaviour:** `Front`, `Dimetric2to1` and `Custom(p)` replace `camera.projection` and keep
  `camera.target`, and set `perspective_active` to false (`viewport/state.md` §2 rule 4). `Perspective` keeps `camera` unchanged and sets
  `perspective_active` to true. The result's view kind is `view_kind` of the stored state. `cmd:camera.set` with a `Viewport` target that changes
  `camera.projection` changes the derived view kind and nothing else (`viewport/state.md` §2 rule 1).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `view.custom_refused(View)` | `err:viewport.view_invalid` | `REQ-UI-503`, `AC-UI-503.2` |
| 3 | `true` | `ok(viewport.viewed(State, Panel, View), viewport.stored(viewport.viewed(State, Panel, View), Panel), [])` | `REQ-UI-503`, `AC-UI-503.3` |

`State` is the application state before the command; `Panel` and `View` (a `ViewChoice`) are the payload fields. `viewports(S)` and `viewport.stored(S, P)` are as in
`cmd:viewport.bind`. `view.custom_refused(V)` holds when `V` is `Custom(p)` and REN's `validate_projection` refuses `p`; the state is then unchanged (state section 2, rule 5).
`viewport.viewed(S, P, V)` is `S` by rule 4 of state section 2: `Front`, `Dimetric2to1` and `Custom(p)` replace `camera.projection` by the preset or `p`, keep `camera.target` and set
`perspective_active` to false; `Perspective` sets `perspective_active` to true and leaves `camera` unchanged.

### cmd:viewport.set_zoom — Change display zoom

- **Satisfies:** REQ-UI-501, REQ-UI-562
- **Gating:** REQ-UI-500, REQ-UI-501, REQ-UI-519, REQ-UI-562
- **Effects:** eff:Timer
- **Limits:** limit.ui_vp_zoom_min, limit.ui_vp_zoom_max, limit.ui_vp_zoom_level_max, limit.ui_vp_zoom_quantum
- **Generator:** gen.SetZoomArgs
- **Payload:** `SetZoomArgs { panel: PanelId, step: ZoomStep, anchor: ZoomAnchor }`
- **Result:** `ViewportState`.
- **Errors:** `err:viewport.not_found`, `err:viewport.invalid_zoom` (`reason` `NotFinite`, `OutOfRange`, `NotCommittable` or `AnchorOutside`).
- **Undo:** None (`ui`).
- **Behaviour:** the new display zoom is computed by `viewport/state.md` §3.2 (`In`, `Out`, `Actual`, `Level`) or
  §3.5 (`Fit`), then applied with the anchor rule of §3.3 for `anchor` (`ViewCentre` gives `p = C`). The
  committed value is the same `DisplayZoom` that `cmd:camera.set_zoom` with a `Viewport` target produces. The
  two commands share one function in the implementation (`apply_display_zoom`). The result starts a zoom ease
  (`viewport/state.md` §3.7); the stored value is the final value at once.
- **Surfaces:** UI: element `menu.view.zoom_in`, element `menu.view.zoom_out`, element `menu.view.actual_size`,
  element `menu.view.fit`; shortcuts element `shortcut.viewport.zoom_in` (`Ctrl+=`), element `shortcut.viewport.zoom_out`
  (`Ctrl+-`), element `shortcut.viewport.actual_size` (`Ctrl+1`), element `shortcut.viewport.fit` (`Ctrl+0`), and the bare keys `1` to `6` of the `Canvas` context (§2.1),
  as the keymap of `editor/pixel-editor/shortcuts/index.md` §5.3 names them (`viewport.set_zoom`); MCP tool
  `viewport_zoom`; CLI `eidovra viewport zoom`. Wheel and pinch gestures issue this command with a `Screen`
  anchor (`interactions/input-mapping.md` §2.2, §4.2).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `zoom.is_nonfinite(Step, Anchor)` | `err:viewport.invalid_zoom` | `REQ-UI-501` |
| 3 | `zoom.out_of_range(Step, limit.ui_vp_zoom_min, limit.ui_vp_zoom_max)` | `err:viewport.invalid_zoom` | `INV-UI-500`, `REQ-UI-501` |
| 4 | `zoom.not_committable(Step, limit.ui_vp_zoom_level_max, limit.ui_vp_zoom_quantum)` | `err:viewport.invalid_zoom` | `REQ-UI-501`, `AC-UI-501.1` |
| 5 | `zoom.anchor_outside(State, Panel, Anchor)` | `err:viewport.invalid_zoom` | `REQ-UI-501`, `AC-UI-501.5` |
| 6 | `preferences.reduced_motion(State)` | `ok(viewport.zoomed(State, Panel, Step, Anchor), viewport.stored(viewport.zoomed(State, Panel, Step, Anchor), Panel), [])` | `REQ-UI-501`, `AC-UI-501.7` |
| 7 | `true` | `ok(viewport.zoomed(State, Panel, Step, Anchor), viewport.stored(viewport.zoomed(State, Panel, Step, Anchor), Panel), [Timer(Panel)])` | `REQ-UI-501`, `AC-UI-501.7` |

The payload is `SetZoomArgs`, so `Panel`, `Step` and `Anchor` are its fields; `State` is the state before the command. `viewports(S)` and `viewport.stored(S, P)` are as in `cmd:viewport.bind`.
`zoom.is_nonfinite(Step, Anchor)` holds when `Step` is `Set(v)` with `v` NaN or infinite, or `Anchor` is `Screen { x, y }` with `x` or `y` non-finite (`ZoomRefusal::NotFinite`).
`zoom.out_of_range(Step, Lo, Hi)` holds when `Step` is `Set(v)` with `v` finite and outside the closed range `[Lo, Hi]`. `zoom.not_committable(Step, Nmax, Q)` holds when
`Step` is `Level(n)` with `n < 1` or `n > Nmax`, or `Step` is `Set(v)` with `v` neither an entry of `DISPLAY_ZOOM_STEPS` (68 entries, state section 3.2) nor an integer multiple of `Q`.
`zoom.anchor_outside(S, P, A)` holds when `A` is `Screen { x, y }` and `x` or `y` lies outside `0` to the width or height of the view of `P` in logical points (`ZoomAnchor`, section 1).
`viewport.zoomed(S, P, Step, Anchor)` is `S` with the display zoom of `P` set by state section 3.2 (`In`, `Out`, `Actual`, `Level`) or section 3.5 (`Fit`), the anchor of section 3.3 held,
and the ease of section 3.7 stored; the stored value is the final value at once. `preferences.reduced_motion(S)` is `Preferences.reduced_motion` of `S` (`accessibility/reduced-motion.md` section 1);
with it on no ease is stored and no timer is requested (state section 3.7), so the list is empty. Otherwise the ease runs and requests its one `Timer(P)`, the panel flattened to its name (ledger).

```noema gen.SetZoomArgs
def gen.SetZoomArgs :: u64 -> u64 -> viewport.set_zoom_args.
gen.SetZoomArgs(Seed, Case) :=
    SetZoomArgs(rand.pick(seed.derive(Seed, "panel"), Case, ["ui:panel.viewport"]),
                rand.pick(seed.derive(Seed, "step"), Case, [In(), Out(), Actual(), Level(1), Level(2), Level(4), Level(8), Level(16), Level(32)]),
                Screen(rand.range(seed.derive(Seed, "x"), Case, 0, 1024),
                       rand.range(seed.derive(Seed, "y"), Case, 0, 1024))).
```

The generator draws the payload of the wheel and keyboard steps: a step from the keyboard and digit set, and a screen anchor of whole logical points in `0` to `1024` on each axis, flattened (ledger). The panel is the one viewport of the test session, `ui:panel.viewport` (a panel id is its full canonical text, ADR-1161).

### cmd:viewport.pan — Pan by a fractional display offset

- **Satisfies:** REQ-UI-502, REQ-UI-562
- **Gating:** REQ-UI-500, REQ-UI-502, REQ-UI-519, REQ-UI-562
- **Effects:** none
- **Limits:** none
- **Generator:** gen.ViewportPan
- **Payload:** `{ panel: PanelId, dx: f64, dy: f64 }` in logical points: the pointer delta of the gesture, positive `dx` right, `dy` down. The content moves with the pointer (`viewport/state.md` §4.1).
- **Result:** `ViewportState`.
- **Errors:** `err:viewport.not_found`, `err:viewport.invalid_pan` (`field` = `dx` or `dy`, `input` a `NumberValue` that is not finite).
- **Undo:** None.
- **Behaviour:** `viewport/state.md` §4.1. A pan that reaches the target limit is clamped and produces the
  status warning `PanLimitReached`; it is not an error. A drag pan issues one call with the total delta at release
  (ADR-0995).
- **Surfaces:** UI: pan by middle-button or Space-hold drag (`interactions/input-mapping.md` §3.2); MCP tool `viewport_pan`; CLI `eidovra viewport pan`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `\+ number.is_finite(Dx) or \+ number.is_finite(Dy)` | `err:viewport.invalid_pan` | `REQ-UI-502` |
| 3 | `true` | `ok(viewport.panned(State, Panel, Dx, Dy), viewport.stored(viewport.panned(State, Panel, Dx, Dy), Panel), [])` | `REQ-UI-502`, `AC-UI-502.3` |

The payload is `{ panel, dx, dy }`, so `Panel`, `Dx` and `Dy` are its fields; `State` is the state before the command. `viewports(S)` and `viewport.stored(S, P)` are as in `cmd:viewport.bind`.
`number.is_finite(V)` holds when the `f64` `V` is neither NaN nor infinite. `viewport.panned(S, P, Dx, Dy)` is `S` with `camera.target` of `P` moved by `(Dx, Dy) / z` canonical pixels,
as state section 4.1 gives it, and clamped component-wise to the limit of section 4.3. A clamp sets the status warning `PanLimitReached` and is not an error, so no row refuses it.

```noema gen.ViewportPan
def gen.ViewportPan :: u64 -> u64 -> viewport.pan_args.
gen.ViewportPan(Seed, Case) :=
    Pan(rand.pick(seed.derive(Seed, "panel"), Case, ["ui:panel.viewport"]),
        rand.range(seed.derive(Seed, "dx"), Case, 0, 1000) - 500,
        rand.range(seed.derive(Seed, "dy"), Case, 0, 1000) - 500).
```

The generator draws whole logical-point deltas in `-500` to `500` on each axis (flattened, ledger). The panel is as in `cmd:viewport.set_zoom`.

### cmd:viewport.fit — Fit the view to content or selection

- **Satisfies:** REQ-UI-501, REQ-UI-502, REQ-UI-562
- **Gating:** REQ-UI-500, REQ-UI-501, REQ-UI-502, REQ-UI-519, REQ-UI-562
- **Effects:** eff:Timer
- **Limits:** none
- **Payload:** `{ panel: PanelId, target: FitTarget }`
- **Result:** `ViewportState`.
- **Errors:** `err:viewport.not_found`.
- **Undo:** None.
- **Behaviour:** `viewport/state.md` §3.5. The content box of `FitTarget::Content` is REN's source bounds
  (`qry:render.source_bounds`, `type:SourceBounds`) of the binding; with no binding, with an empty content box, or with an empty selection, the fit does nothing and returns the state.
  The shell issues it with `Content` after the first bind of a document in a session (`viewport/state.md` §3.9, ADR-1644). In the application window, which shows the active sprite without a stored binding, `Content` is the canvas of that sprite (state §3.5), and the fit sets the zoom state Fit (state §3.9) instead of storing a scale.
- **Surfaces:** UI: element `menu.view.fit`, element `shortcut.viewport.fit`; MCP tool `viewport_fit`; CLI `eidovra viewport fit`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `viewport.fit_noop(State, Panel, Target)` | `ok(State, viewport.stored(State, Panel), [])` | `REQ-UI-501`, `AC-UI-501.4` |
| 3 | `preferences.reduced_motion(State)` | `ok(viewport.fitted(State, Panel, Target), viewport.stored(viewport.fitted(State, Panel, Target), Panel), [])` | `REQ-UI-501`, `AC-UI-501.7` |
| 4 | `true` | `ok(viewport.fitted(State, Panel, Target), viewport.stored(viewport.fitted(State, Panel, Target), Panel), [Timer(Panel)])` | `REQ-UI-501`, `AC-UI-501.7` |

The payload is `{ panel, target: FitTarget }`; `State` is the state before the command. `viewports(S)`, `viewport.stored(S, P)` and `preferences.reduced_motion(S)` are as in `cmd:viewport.set_zoom`; the timer request of rows 3 and 4 is the one of that command.
`viewport.fit_noop(S, P, T)` holds when `P` has no binding, when `T` is `Content` and its `SourceBounds` is empty, as state section 3.5 states, or when `T` is `Selection` and the
interactive actor's selection has no items (`SelectionSet.items`, selection-commands.md §1): an empty selection has no box to fit, so it is a no-op as empty content is. A row 2 result returns the state unchanged. `viewport.fitted(S, P, T)` is `S` with the display zoom and target of `P` set by `fit_display_zoom` of
state section 3.5 for the box of `T`, and the ease of section 3.7 stored.

### cmd:viewport.set_overlays — Set the overlay bit set

- **Satisfies:** REQ-UI-505, REQ-UI-506, REQ-UI-510, REQ-UI-515, REQ-UI-516
- **Gating:** REQ-UI-500, REQ-UI-505, REQ-UI-506, REQ-UI-510, REQ-UI-515, REQ-UI-516, REQ-UI-519
- **Effects:** none
- **Limits:** none
- **Payload:** `{ panel: PanelId, overlays: OverlaySet }`
- **Result:** `ViewportState`.
- **Errors:** `err:viewport.not_found`.
- **Undo:** None.
- **Surfaces:** UI: `element menu.view.overlays.*` (one item per `OverlayKind`, checked state = bit);
  element `panel.viewport.overlays`; MCP tool `viewport_set_overlays`; CLI `eidovra viewport overlays`.
- **Behaviour:** a complete replacement. The panel's toggle buttons issue the new full set. An
  agent that wants one flag reads the state with `qry:viewport.get` and writes the full set.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `true` | `ok(viewport.overlays_set(State, Panel, Overlays), viewport.stored(viewport.overlays_set(State, Panel, Overlays), Panel), [])` | `REQ-UI-510`, `INV-UI-501` |

The payload is `{ panel, overlays: OverlaySet }`; `State` is the state before the command, and `viewports(S)` and `viewport.stored(S, P)` are as in `cmd:viewport.bind`.
`viewport.overlays_set(S, P, O)` is `S` with the `overlays` field of `P` replaced by the bit set `O` in full (`overlays-inspection.md` section 1); no other field changes.

### cmd:viewport.set_overlay — Show, hide or toggle one overlay

- **Satisfies:** REQ-UI-505, REQ-UI-506, REQ-UI-510, REQ-UI-515, REQ-UI-516
- **Gating:** REQ-UI-500, REQ-UI-505, REQ-UI-506, REQ-UI-510, REQ-UI-515, REQ-UI-516, REQ-UI-519
- **Effects:** none
- **Limits:** none
- **Payload:** `{ panel: PanelId, overlay: OverlayKind, visible: Visibility }` where `Visibility` is `On`, `Off` or `Toggle` (the bit of `overlay` in the stored `OverlaySet` is set, cleared, or inverted).
- **Result:** `ViewportState`.
- **Errors:** `err:viewport.not_found`.
- **Undo:** None (`ui`).
- **Surfaces:** UI: element `menu.view.rulers`, element `menu.view.guides` and the other `element menu.view.overlays.*` items (checked state = bit); MCP tool `viewport_set_overlay`; CLI `eidovra viewport overlay`.
- **Behaviour:** the single-flag form used by menus and shortcuts. `cmd:viewport.set_overlays` (above) is the full-replacement form used by panels that send a whole set; both produce the same stored value for the same bit set.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `true` | `ok(viewport.overlay_set(State, Panel, Overlay, Visible), viewport.stored(viewport.overlay_set(State, Panel, Overlay, Visible), Panel), [])` | `REQ-UI-505`, `INV-UI-501` |

The payload is `{ panel, overlay: OverlayKind, visible: Visibility }`; `State` is the state before the command, and `viewports(S)` and `viewport.stored(S, P)` are as in `cmd:viewport.bind`.
`viewport.overlay_set(S, P, K, V)` is `S` with bit `K` of the overlay set of `P` set when `V` is `On()`, cleared when `V` is `Off()` and inverted when `V` is `Toggle()`. Its stored value
equals that of `viewport.overlays_set` with the same bit set (the single-flag form, section 2).

### cmd:viewport.set_inspect — Choose the inspection mode

- **Satisfies:** REQ-UI-507
- **Gating:** REQ-UI-500, REQ-UI-507, REQ-UI-519
- **Effects:** none
- **Limits:** none
- **Payload:** `{ panel: PanelId, mode: InspectMode }`
- **Result:** `ViewportState`.
- **Errors:** `err:viewport.not_found`.
- **Undo:** None.
- **Surfaces:** UI: `element menu.view.inspect.*` (Normal, Depth, Part, Band), element `panel.viewport.inspect`; MCP tool `viewport_set_inspect`; CLI `eidovra viewport inspect`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `true` | `ok(viewport.inspect_set(State, Panel, Mode), viewport.stored(viewport.inspect_set(State, Panel, Mode), Panel), [])` | `REQ-UI-507`, `AC-UI-507.2` |

The payload is `{ panel, mode: InspectMode }`; `State` is the state before the command, and `viewports(S)` and `viewport.stored(S, P)` are as in `cmd:viewport.bind`.
`viewport.inspect_set(S, P, M)` is `S` with the `inspect` field of `P` set to `M` (`overlays-inspection.md` section 3.3); the canonical bytes do not change (AC-UI-507.2).

### cmd:viewport.isolate — Isolate or un-isolate layers

- **Satisfies:** REQ-UI-508, REQ-UI-562
- **Gating:** REQ-UI-500, REQ-UI-508, REQ-UI-519, REQ-UI-562
- **Effects:** none
- **Limits:** limit.ui_vp_isolation_layers_max
- **Generator:** gen.LayerIsolation
- **Payload:** `{ panel: PanelId, isolation: Option<LayerIsolation> }`. `None` clears isolation.
- **Result:** `ViewportState`.
- **Errors:** `err:viewport.not_found`, `err:viewport.limit_exceeded` (`IsolationLayers`), `err:viewport.isolation_sprite_not_found`.
- **Undo:** None. The document's layer `visible` flags are not changed.
- **Behaviour:** isolation is a presentation filter (ADR-0987). It never changes a canonical render, a readout value or an export.
- **Surfaces:** UI: element `menu.view.isolate_layers`, element `menu.view.clear_isolation`, layer panel
  element `panel.layers.isolate` button; shortcut element `shortcut.viewport.isolate_selected` (default `Shift+Q`,
  ADR-0976); MCP tool `viewport_isolate`; CLI `eidovra viewport isolate`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `array.len(isolation.layers(Isolation)) > limit.ui_vp_isolation_layers_max` | `err:viewport.limit_exceeded` | `REQ-UI-508` |
| 3 | `isolation.sprite_missing(State, Panel, Isolation)` | `err:viewport.isolation_sprite_not_found` | `REQ-UI-508`, `AC-UI-508.2` |
| 4 | `true` | `ok(viewport.isolated(State, Panel, Isolation), viewport.stored(viewport.isolated(State, Panel, Isolation), Panel), [])` | `REQ-UI-508`, `AC-UI-508.1` |

The payload is `{ panel, isolation: Option<LayerIsolation> }`; `State` is the state before the command, and `viewports(S)` and `viewport.stored(S, P)` are as in `cmd:viewport.bind`.
`isolation.layers(I)` is the `layers` set of the `LayerIsolation` `I`, and `[]` for `None()`; `array.len` counts it. `isolation.sprite_missing(S, P, I)` holds when `I` is `Some(L)` and the sprite
`L.sprite` is not a sprite of the document bound to `P`; it is false when `P` has no binding. `viewport.isolated(S, P, I)` is `S` with the isolation of `P` set to `I`; no layer property
changes, and a layer removed later is dropped without error (`AC-UI-508.2`).

```noema gen.LayerIsolation
def gen.LayerIsolation :: u64 -> u64 -> viewport.isolation.
gen.LayerIsolation(Seed, Case) :=
    LayerIsolation(rand.range(seed.derive(Seed, "sprite"), Case, 0, 1),
                   rand.range(seed.derive(Seed, "count"), Case, 0, 256),
                   rand.pick(seed.derive(Seed, "mode"), Case, [Only(), Hide()])).
```

The generator draws a sprite index of the golden set, a layer count from `0` to the isolation maximum and an `IsolationMode`; the layers are flattened to the first `Count` layers of the sprite (ledger).

### cmd:viewport.set_pixel_probe — Enable or disable the pixel readout

- **Satisfies:** REQ-UI-509, REQ-UI-562
- **Gating:** REQ-UI-500, REQ-UI-509, REQ-UI-519, REQ-UI-562
- **Effects:** none
- **Limits:** none
- **Payload:** `{ panel: PanelId, enabled: bool }`
- **Result:** `ViewportState`.
- **Errors:** `err:viewport.not_found`.
- **Undo:** None.
- **Behaviour:** sets `ViewportState.pixel_probe`, the single representation of the probe switch (the overlay set has no probe bit).
- **Surfaces:** UI: element `menu.view.pixel_probe`, element `shortcut.viewport.pixel_probe` (default `Shift+I`; plain `I` is the Eyedropper of ASE, ADR-0976); MCP tool `viewport_set_pixel_probe`; CLI `eidovra viewport probe`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `true` | `ok(viewport.probe_set(State, Panel, Enabled), viewport.stored(viewport.probe_set(State, Panel, Enabled), Panel), [])` | `REQ-UI-509` |

The payload is `{ panel, enabled: bool }`; `State` is the state before the command, and `viewports(S)` and `viewport.stored(S, P)` are as in `cmd:viewport.bind`.
`viewport.probe_set(S, P, E)` is `S` with `pixel_probe` of `P` set to `E`, the one representation of the switch (state section 7).

### cmd:viewport.set_perspective — Set the perspective inspection camera

- **Satisfies:** REQ-UI-504, REQ-UI-514, REQ-UI-562
- **Gating:** REQ-UI-500, REQ-UI-504, REQ-UI-514, REQ-UI-519, REQ-UI-562
- **Effects:** none
- **Limits:** limit.ui_vp_distance_min, limit.ui_vp_distance_max, limit.ui_vp_fov_min, limit.ui_vp_fov_max, limit.ui_vp_pitch_abs_max, limit.ui_vp_yaw_max
- **Generator:** gen.PerspectiveInspect
- **Payload:** `{ panel: PanelId, perspective: PerspectiveInspect }`
- **Result:** `ViewportState`.
- **Errors:** `err:viewport.not_found`, `err:viewport.perspective_invalid`.
- **Undo:** None.
- **Surfaces:** UI: element `panel.viewport.perspective_fields`; MCP tool `viewport_set_perspective`; CLI `eidovra viewport perspective`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `\+ perspective.valid(Perspective, limit.ui_vp_distance_min, limit.ui_vp_distance_max, limit.ui_vp_fov_min, limit.ui_vp_fov_max, limit.ui_vp_pitch_abs_max, limit.ui_vp_yaw_max)` | `err:viewport.perspective_invalid` | `REQ-UI-504`, `AC-UI-504.2` |
| 3 | `true` | `ok(viewport.perspective_set(State, Panel, Perspective), viewport.stored(viewport.perspective_set(State, Panel, Perspective), Panel), [])` | `REQ-UI-514`, `AC-UI-514.2` |

The payload is `{ panel, perspective: PerspectiveInspect }`; `State` is the state before the command, and `viewports(S)` and `viewport.stored(S, P)` are as in `cmd:viewport.bind`.
`perspective.valid(P, Dmin, Dmax, Fmin, Fmax, Pmax, Ymax)` holds when every field of `P` is finite, `distance` lies in `[Dmin, Dmax]`, `fov_y` in `[Fmin, Fmax]` (radians), `pitch` in
`[-Pmax, Pmax]` and `yaw` in `(-Ymax, Ymax]`, the bounds of state section 5 (the Rust constants `PERSPECTIVE_*` of state section 1.1 hold the same values). `viewport.perspective_set(S, P, Q)`
is `S` with the `perspective` field of `P` set to `Q`.

```noema gen.PerspectiveInspect
def gen.PerspectiveInspect :: u64 -> u64 -> viewport.perspective.
gen.PerspectiveInspect(Seed, Case) :=
    Perspective(rand.range(seed.derive(Seed, "distance"), Case, 0, 1100),
                rand.range(seed.derive(Seed, "fov"), Case, 0, 100),
                rand.range(seed.derive(Seed, "pitch"), Case, 0, 200),
                rand.range(seed.derive(Seed, "yaw"), Case, 0, 400)).
```

The generator draws whole metres for `distance`, whole degrees converted to radians (`d * pi / 180`) for `fov_y`, and `pitch` and `yaw` in hundredths of a radian, so that values fall on both sides of each bound. The pivot is the origin (flattened, ledger).

### cmd:viewport.reset_perspective — Reset the perspective inspection camera

- **Satisfies:** REQ-UI-514, REQ-UI-562
- **Gating:** REQ-UI-500, REQ-UI-514, REQ-UI-519, REQ-UI-562
- **Effects:** none
- **Limits:** none
- **Payload:** `{ panel: PanelId }`
- **Result:** `ViewportState`.
- **Errors:** `err:viewport.not_found`.
- **Undo:** None.
- **Behaviour:** restores `PerspectiveInspect::DEFAULT` with the pivot set to the bounds centre of the selection or of the bound asset (origin when empty).
- **Surfaces:** UI: element `panel.viewport.reset_perspective`; MCP tool `viewport_reset_perspective`; CLI `eidovra viewport reset-perspective`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `true` | `ok(viewport.perspective_reset(State, Panel), viewport.stored(viewport.perspective_reset(State, Panel), Panel), [])` | `REQ-UI-514`, `AC-UI-514.1` |

The payload is `{ panel }`; `State` is the state before the command, and `viewports(S)` and `viewport.stored(S, P)` are as in `cmd:viewport.bind`. `viewport.perspective_reset(S, P)`
is `S` with the `perspective` field of `P` set to `PerspectiveInspect::DEFAULT` and its pivot set to the bounds centre of the selection or of the bound asset, the origin when
empty (state section 5).

### cmd:viewport.set_gizmo — Set gizmo mode, space and snapping

- **Satisfies:** REQ-UI-516
- **Gating:** REQ-UI-500, REQ-UI-516, REQ-UI-519
- **Effects:** none
- **Limits:** none
- **Payload:** `{ panel: PanelId, gizmo: GizmoSettings }`
- **Result:** `ViewportState`.
- **Errors:** `err:viewport.not_found`.
- **Undo:** None.
- **Surfaces:** UI: element `panel.viewport.gizmo_mode` (`W` translate, `E` rotate, `R` scale, ADR-0976 with Blender-compatible letters), element `menu.view.gizmo_space`; MCP tool `viewport_set_gizmo`; CLI `eidovra viewport gizmo`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `true` | `ok(viewport.gizmo_set(State, Panel, Gizmo), viewport.stored(viewport.gizmo_set(State, Panel, Gizmo), Panel), [])` | `REQ-UI-516`, `AC-UI-516.2` |

The payload is `{ panel, gizmo: GizmoSettings }`; `State` is the state before the command, and `viewports(S)` and `viewport.stored(S, P)` are as in `cmd:viewport.bind`.
`viewport.gizmo_set(S, P, G)` is `S` with the `gizmo` field of `P` set to `G` (`manipulation.md` section 4.1).

### cmd:viewport.sync_set — Join or leave a synchronized group

- **Satisfies:** REQ-UI-517
- **Gating:** REQ-UI-500, REQ-UI-517, REQ-UI-519
- **Effects:** none
- **Limits:** limit.ui_vp_sync_members_max, limit.ui_vp_sync_groups_max
- **Payload:** `{ panel: PanelId, group: Option<SyncGroupId>, fields: SyncFields }`. `None` removes the
  viewport from its group. `fields` replaces the group's shared fields when the group already exists
  with other members; when the group is new the fields are the group's fields. `SyncGroupId` values are
  allocated by the rule of `manipulation.md` §5.
- **Result:** `Option<SyncGroup>`: the group after the change, `None` if it was dissolved.
- **Errors:** `err:viewport.not_found`, `err:viewport.sync_group_full`, `err:viewport.sync_group_missing`
  (for an `Option` group id that is not in use and cannot be created: group count at `SYNC_GROUPS_MAX`).
- **Undo:** None.
- **Surfaces:** UI: element `panel.viewport.sync` (group menu); MCP tool `viewport_sync_set`; CLI `eidovra viewport sync`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `sync.group_full(State, Panel, Group, limit.ui_vp_sync_members_max)` | `err:viewport.sync_group_full` | `REQ-UI-517`, `AC-UI-517.2` |
| 3 | `sync.group_missing(State, Group, limit.ui_vp_sync_groups_max)` | `err:viewport.sync_group_missing` | `REQ-UI-517` |
| 4 | `true` | `ok(viewport.synced(State, Panel, Group, Fields), sync.group_after(viewport.synced(State, Panel, Group, Fields), Group), [])` | `REQ-UI-517`, `AC-UI-517.1` |

The payload is `{ panel, group: Option<SyncGroupId>, fields: SyncFields }`; `State` is the state before the command, and `viewports(S)` and `viewport.stored(S, P)` are as in `cmd:viewport.bind`.
`sync.group_full(S, P, G, Nmax)` holds when `G` is `Some(g)`, `g` is a key of `UiState.sync_groups` with `Nmax` members, and `P` is not one of them. `sync.group_missing(S, G, Gmax)`
holds when `G` is `Some(g)` and `g` is not a key of `UiState.sync_groups` and either lies outside `1` to `Gmax` or the map already holds `Gmax` keys (manipulation section 5).
`viewport.synced(S, P, G, F)` is `S` with the membership of `P` and the shared fields of group `G` changed in one transition as manipulation section 5 states; `None()` removes `P` from its
group. `sync.group_after(S, G)` is the `SyncGroup` of `G` in `S`, or `None()` when the group was dissolved.

### cmd:viewport.compare_set — Show a side-by-side revision comparison

- **Satisfies:** REQ-UI-518, REQ-UI-562
- **Gating:** REQ-UI-500, REQ-UI-518, REQ-UI-519, REQ-UI-562
- **Effects:** eff:Job
- **Limits:** none
- **Payload:** `{ panel: PanelId, compare: Option<CompareState> }`. `None` returns the viewport to normal. `CompareState.alpha_256` is the integer blend weight of `manipulation.md` §6.1 (0 to 256); a surface that takes a real `alpha` quantises it before the call.
- **Result:** `ViewportState`.
- **Errors:** `err:viewport.not_found`, `err:viewport.compare_revision_not_found`.
- **Undo:** None.
- **Surfaces:** UI: element `menu.view.compare`, element `panel.viewport.compare` (revision picker is the History panel of PER); MCP tool `viewport_compare_set`; CLI `eidovra viewport compare`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `compare.revision_missing(State, Panel, Compare)` | `err:viewport.compare_revision_not_found` | `REQ-UI-518` |
| 3 | `compare.is_none(Compare)` | `ok(viewport.compare_cleared(State, Panel), viewport.stored(viewport.compare_cleared(State, Panel), Panel), [])` | `REQ-UI-518` |
| 4 | `true` | `ok(viewport.compared(State, Panel, Compare), viewport.stored(viewport.compared(State, Panel, Compare), Panel), [Job("canonical_render", compare.side(Compare, left)), Job("canonical_render", compare.side(Compare, right))])` | `REQ-UI-518`, `AC-UI-518.1` |

The payload is `{ panel, compare: Option<CompareState> }`; `State` is the state before the command, and `viewports(S)` and `viewport.stored(S, P)` are as in `cmd:viewport.bind`.
`compare.revision_missing(S, P, C)` holds when `C` is `Some(c)` and a side of `c` is `Revision(r)` with `r` not in the document history of the document bound to `P`. `compare.is_none(C)` holds when `C` is `None()`.
`viewport.compare_cleared(S, P)` is `S` with the `compare` field of `P` set to `None()`; `viewport.compared(S, P, C)` is `S` with it set to `C`, where `alpha_256` is the value the surface quantised at the boundary (manipulation section 6.1).
`compare.side(C, Side)` is the `RevisionRef` of side `Side` of `C`, flattened to a string: `current` for `Current`, the revision id for `Revision(r)` (ledger). Each side is one `JobKind::CanonicalRender` request (manipulation section 6.1).

### 2.1 Canvas keymap rows

The viewport command surface includes the rows of the `Canvas` keymap context (`application-shell/focus-and-keyboard.md` §4.1, which
also fixes the resolution order: active tool, `Canvas`, `Timeline:<kind>`, `Timeline`, `Global`). They apply only while the viewport holds
keyboard focus (`FocusRegion::Document`) and no text field consumed the key.

| Chord (context `Canvas`) | Command | Payload |
|---|---|---|
| `Delete` | `cmd:image.clear` (ASE) | the active cel, clearing the masked pixels and keeping the selection; the viewport adds no command of its own |
| `1` | `cmd:viewport.set_zoom` | `step: Level(1)`, `anchor: ViewCentre` |
| `2` | `cmd:viewport.set_zoom` | `step: Level(2)`, `anchor: ViewCentre` |
| `3` | `cmd:viewport.set_zoom` | `step: Level(4)`, `anchor: ViewCentre` |
| `4` | `cmd:viewport.set_zoom` | `step: Level(8)`, `anchor: ViewCentre` |
| `5` | `cmd:viewport.set_zoom` | `step: Level(16)`, `anchor: ViewCentre` |
| `6` | `cmd:viewport.set_zoom` | `step: Level(32)`, `anchor: ViewCentre` |

The digit rows satisfy REQ-ASE-807 and ADR-1151 and are the chords shown on `ui:menu.view.zoom_level_1` to `ui:menu.view.zoom_level_32`. A viewport
that is not focused does not receive them, and `viewport/state.md` §3.2 applies to each `Level` step.

### 2.2 Document field of the render and camera commands the viewport sends

Every REN command that addresses document content carries `document: Id<Document>` (`rendering/commands.md` §2, rulings-r1 R3.6). The
viewport takes the document from `ViewportBinding.document` of the viewport that issues the command (`viewport/state.md` §1.4):

| Command | Payload fields the viewport fills |
|---|---|
| `cmd:render.canonical` (the `Effect::Job` of §1.4.2 and the compare sides) | `document` = `ViewportBinding.document`, `binding` = the render binding of the source, `frames` = `Some` of the bound frame range |
| `cmd:render.request_preview` | `document` = `ViewportBinding.document` (the document that holds `source`), `target` = `CameraTarget::Viewport(panel)`, `source`, `art`, `shadows`, `mode` |
| `cmd:camera.snap_target` | `document` = `ViewportBinding.document` when its target is `CameraTarget::Binding`; none for a `Viewport` target |
| `cmd:camera.set`, `cmd:camera.set_zoom`, `cmd:camera.pan`, `cmd:camera.reset` with a `Binding` target | `target = CameraTarget::Binding { document: ViewportBinding.document, binding }` |
| the same four with a `Viewport` target | no document: a viewport camera is `ui` state |

A viewport with no binding sends none of these commands.

## 3. Queries

Every query of this area is issued as `QueryEnvelope { actor, request }` and is authorized as data by the actor's
grants before it runs (rulings-r1 R2.2 and R2.3). The viewport adds no capability of its own: a query on a
viewport is allowed when the same actor may read the document it shows.

### type:ViewportQuery — Payload enum of the `viewport` namespace

- **Owner:** UI

One variant per `qry:viewport.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ViewportQuery {
    Get { panel: PanelId },
    HitTest { panel: PanelId, x: f64, y: f64, radius_pt: f64, kinds: Vec<HitKind> },
    PixelAt { panel: PanelId, x: f64, y: f64 },
}
```

### qry:viewport.get — Read one viewport's state

- **Satisfies:** REQ-UI-500, REQ-UI-519
- **Gating:** REQ-UI-500, REQ-UI-519
- **Limits:** none
- **Parameters:** `{ panel: PanelId }`
- **Result:** `ViewportState`
- **Errors:** `err:viewport.not_found`
- **Surfaces:** MCP tool `viewport_get`; CLI `eidovra viewport show`; UI: none (the panel reads state directly).
- **Behaviour:** the result is the stored value, so `ViewportStatus` in it is the status the panel shows (REQ-UI-519, TEST-UI-547).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `true` | `ok(viewport.stored(State, Panel))` | `REQ-UI-519`, `AC-UI-519.2` |

The parameter is `{ panel }`; `viewports(S)` is the `UiState.viewports` map of `S`, so `map.has(viewports(State), Panel)` holds when `Panel` is a viewport of the session. `viewport.stored(S, P)` is the stored `ViewportState` of `P` in `S`, so the result agrees with the state the panel reads (AC-UI-519.2).

### qry:viewport.hit_test — Hit candidates under a screen point

- **Satisfies:** REQ-UI-511, REQ-UI-512, REQ-UI-516, REQ-UI-519
- **Gating:** REQ-UI-511, REQ-UI-512, REQ-UI-516, REQ-UI-519
- **Limits:** limit.ui_vp_hit_radius_min, limit.ui_vp_hit_radius_max, limit.ui_vp_hit_results_max
- **Parameters:** `{ panel: PanelId, x: f64, y: f64, radius_pt: f64, kinds: Vec<HitKind> }`. `x`, `y` in logical points; `radius_pt` in `[0.0, 32.0]`. A radius of `0.0` tests the point only, which is what the keyboard virtual pointer uses (`interactions/state-machines.md` §7).
- **Result:** `Vec<HitCandidate>`, sorted by hit priority (`interactions/state-machines.md` §5: gizmo handles, then joint and IK handles, then ruler and guides, then physics, then scene objects and lights, then canvas pixels; within one class the nearest depth first). At most 64 entries; extra entries are dropped from the end.
- **Errors:** `err:viewport.not_found`, `err:viewport.invalid_input` (`field` = `x`, `y` or `radius_pt`; `input` a `NumberValue`: a non-finite `x`, `y` or `radius_pt`, or a `radius_pt` outside `[0.0, 32.0]`). The query never returns the pan error code of `cmd:viewport.pan`.
- **Surfaces:** MCP tool `viewport_hit_test`; CLI `eidovra viewport hit`; UI: the interaction layer
  uses this query for hover (`interactions/state-machines.md` §8) and the keyboard virtual pointer (§7 of the same file).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `\+ number.is_finite(X) or \+ number.is_finite(Y) or \+ number.in_closed(RadiusPt, limit.ui_vp_hit_radius_min, limit.ui_vp_hit_radius_max)` | `err:viewport.invalid_input` | `AC-UI-519.3` |
| 3 | `true` | `ok(hit.candidates(State, Panel, X, Y, RadiusPt, Kinds, limit.ui_vp_hit_results_max))` | `REQ-UI-511`, `REQ-UI-512`, `REQ-UI-516` |

The parameters are `{ panel, x, y, radius_pt, kinds }`, written `Panel`, `X`, `Y`, `Radius` and `Kinds` here; `viewports(S)` is as in `cmd:viewport.bind`, and `number.is_finite` is as in `qry:viewport.pixel_at`.
`number.in_closed(V, Lo, Hi)` holds when the `f64` `V` is finite and `Lo =< V`, `V =< Hi`. `hit.candidates(S, P, X, Y, R, Ks, N)` is the list of `HitCandidate` values of `P` under the point
with radius `R` for the kinds `Ks`, sorted by hit priority (`interactions/state-machines.md` section 5), truncated to at most `N` entries with the extra ones dropped from the end.

### qry:viewport.pixel_at — Canonical pixel under a screen point

- **Satisfies:** REQ-UI-509
- **Gating:** REQ-UI-509, REQ-UI-519
- **Limits:** none
- **Parameters:** `{ panel: PanelId, x: f64, y: f64 }`
- **Result:** `PixelInspection` (REN) of the probed raster pixel (`viewport/state.md` §7), read from the request hash of the viewport's binding, or `None` if the point is outside the canvas.
- **Errors:** `err:viewport.not_found`, `err:viewport.invalid_pan` (`x` or `y` non-finite); `err:render.cache_miss` is returned as the REN error code.
- **Surfaces:** MCP tool `viewport_pixel_at`; CLI `eidovra viewport pixel`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `\+ number.is_finite(X) or \+ number.is_finite(Y)` | `err:viewport.invalid_pan` | `AC-UI-519.3` |
| 3 | `viewport.unbound(State, Panel)` | `ok(none())` | `REQ-UI-509` |
| 4 | `viewport.outside_canvas(State, Panel, X, Y)` | `ok(none())` | `REQ-UI-509` |
| 5 | `viewport.output_missing(State, Panel)` | `err:render.cache_miss` | `REQ-UI-509` |
| 6 | `true` | `ok(render.inspection(State, Panel, X, Y))` | `REQ-UI-509`, `AC-UI-509.1` |

The parameters are `{ panel, x, y }`; `State` is the state before the query, and `viewports(S)` is as in `cmd:viewport.bind`. `number.is_finite(V)` holds when the `f64` `V` is neither NaN nor infinite.
`viewport.unbound(S, P)` holds when `P` has no binding. `viewport.outside_canvas(S, P, X, Y)` holds when the point `(X, Y)`, in logical points, lies outside the canvas of `P`.
`viewport.output_missing(S, P)` holds when `P` has a binding whose request hash (state section 1.4.1) has no stored `RenderOutput` in REN's derived store. `render.inspection(S, P, X, Y)` is the
`PixelInspection` of the probed raster pixel read from that output (state section 7). The Result is `PixelInspection` or `None`. A panel with no binding has nothing to probe, so the result is `None()` and not `err:render.cache_miss`: the cache-miss code is for a binding whose output is not yet stored.

### qry:viewport.capture — Capture what a viewport shows

- **Satisfies:** REQ-UI-2211
- **Gating:** REQ-UI-2211
- **Limits:** limit.ui_capture_pixels_max
- **Parameters:** `{ panel: PanelId, region: Option<Rect>, include_overlays: bool, at_display_scale: bool }`
- **Result:** `ViewportCapture { image: ResourceUri, width: u32, height: u32, key: ContentHash, status: ProductStatus, overlays: Vec<OverlayRecord> }`. `image` is the pixels of the viewport's canvas region as the canonical product at the viewport's current zoom and pan (nearest-neighbour scaled by the integer display scale when `at_display_scale` is true, at product resolution otherwise); it contains no interface chrome. `overlays` is the structured list of the overlays the viewport draws over the canvas (grid, guides, selection outline, gizmo handles, onion skins, correction and stale markers) with their kind, geometry in canvas pixels and the object ids they belong to, in drawing order; it is empty when `include_overlays` is false. The image is a resource of `mcp/resources.md` §1.2, read with `resources/read`.
- **Errors:** `err:viewport.not_found`, `err:viewport.capture_too_large` (details: `pixels`, `max`), `err:render.cache_miss` (REN code).
- **Surfaces:** UI: the viewport context menu "Copy view as image"; MCP tool `viewport_capture`; CLI `eidovra viewport capture`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ viewport.exists(State, Panel)` | `err:viewport.not_found` | `INV-UI-503` |
| 2 | `viewport.capture_pixels(State, Panel, Region, AtDisplayScale) > limit.ui_capture_pixels_max` | `err:viewport.capture_too_large` | `AC-UI-2211.1` |
| 3 | `viewport.output_missing(State, Panel)` | `err:render.cache_miss` | `AC-UI-2211.1` |
| 4 | `true` | `ok(viewport.capture_value(State, Panel, Region, IncludeOverlays, AtDisplayScale))` | `AC-UI-2211.1` |

An unbound viewport has no output; `viewport.output_missing` is true for it, so a capture of an unbound viewport is `err:render.cache_miss`. The capture reads the product the viewport displays, so it equals the pixels a person sees in the canvas region when the product is fresh, and carries `status` `Stale` when the displayed product is stale (`architecture/derived-content.md` §4). It is the way an agent sees what the interface shows without a screenshot of the window (REQ-MCP-102).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.ui_capture_pixels_max` | `16777216` | pixels | `REQ-UI-2211` |

### REQ-UI-2211 — A viewport can be captured as its canonical product with structured overlays
- **Statement:** `qry:viewport.capture` returns the product the viewport displays in the requested region, without chrome, with its status and the structured overlay list, bounded by `limit.ui_capture_pixels_max`.
- **Priority:** must

#### AC-UI-2211.1 — Capture equals display
- **Criterion:** For 100 random (zoom, pan, region) triples over the golden documents, the captured pixels equal the canonical product cropped to the region and scaled by the integer display scale; a request over 16 777 216 pixels is refused with `err:viewport.capture_too_large`; an unbound viewport gives `err:render.cache_miss`; a stale product gives `status` `Stale`.
- **Verification:** mcp-contract (TEST-UI-2213)
- **Class:** exact

```test
kind := mcp_contract.
given := [golden_documents, view_triples(100)].
do := [capture_each_view, capture_oversize, capture_unbound, capture_while_stale].
expect := [pixels_equal_crop_and_scale == true, oversize_error == "viewport.capture_too_large", unbound_error == "render.cache_miss", stale_status == true].
```

### TEST-UI-2213 — Viewport capture
- **Verifies:** AC-UI-2211.1
- **Method:** mcp-contract
## 4. Error codes

| Code | Raised when | Details |
|---|---|---|
| `err:viewport.not_found` | The `PanelId` is not a viewport of the current session | `panel` |
| `err:viewport.document_not_open` | `cmd:viewport.bind` names a document that is not open | `document` |
| `err:viewport.limit_exceeded` | A bound of `viewport/state.md` §1.1 would be exceeded | `what` (`ViewportLimit`) |
| `err:viewport.invalid_zoom` | Zoom refused: not finite, out of range, not committable, or anchor outside the view | `input` (`NumberValue`), `reason` (`ZoomRefusal`) |
| `err:viewport.invalid_pan` | A non-finite `dx` or `dy` of `cmd:viewport.pan`, or a non-finite `x` or `y` of `qry:viewport.pixel_at` | `field`, `input` (`NumberValue`) |
| `err:viewport.invalid_input` | `qry:viewport.hit_test` only: a non-finite `x`, `y` or `radius_pt`, or a `radius_pt` outside `[0, 32]` | `field`, `input` (`NumberValue`) |
| `err:viewport.capture_too_large` | `qry:viewport.capture` asks for more pixels than `limit.ui_capture_pixels_max` | `pixels`, `max` |
| `err:viewport.view_invalid` | Custom projection rejected by REN | `cause` (REN code) |
| `err:viewport.perspective_invalid` | Perspective field outside its bound (`viewport/state.md` §5) | `field`, `bound`, `value` (`NumberValue`) |
| `err:viewport.isolation_sprite_not_found` | Isolation names a sprite not in the document | `sprite` |
| `err:viewport.sync_group_full` | Group has `SYNC_GROUP_MEMBERS_MAX` members | `group` |
| `err:viewport.sync_group_missing` | Group id not in use and no group slot is free | `group` |
| `err:viewport.compare_revision_not_found` | A compare revision is not in the document history | `revision` |

The UI refuses input that would produce one of these with a notification; command-level errors
are values (contracts.md §16) and never panic. An error whose input is non-finite carries it as a `NumberValue`
classification, so the JSON error is always encodable.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.ui_vp_zoom_min` | `0.0625` | logical points per canonical pixel | `REQ-UI-501` |
| `limit.ui_vp_zoom_max` | `64.0` | logical points per canonical pixel | `REQ-UI-501` |
| `limit.ui_vp_zoom_level_max` | `64` | integer pixel-perfect level | `REQ-UI-501` |
| `limit.ui_vp_zoom_quantum` | `0.25` | logical points per canonical pixel (committable multiple) | `REQ-UI-501` |
| `limit.ui_vp_sync_members_max` | `4` | views in one synchronized group | `REQ-UI-517` |
| `limit.ui_vp_sync_groups_max` | `4` | synchronized groups per session | `REQ-UI-517` |
| `limit.ui_vp_isolation_layers_max` | `256` | layers in one `LayerIsolation` | `REQ-UI-508` |
| `limit.ui_vp_distance_min` | `0.05` | metres | `AC-UI-504.2` |
| `limit.ui_vp_distance_max` | `1000` | metres | `AC-UI-504.2` |
| `limit.ui_vp_fov_min` | `0.17453292519943295` | radians (pi / 18, 10 degrees) | `AC-UI-504.2` |
| `limit.ui_vp_fov_max` | `1.5707963267948966` | radians (pi / 2, 90 degrees) | `AC-UI-504.2` |
| `limit.ui_vp_pitch_abs_max` | `1.5607963267948966` | radians (pi / 2 - 0.01) | `AC-UI-504.2` |
| `limit.ui_vp_yaw_max` | `3.141592653589793` | radians (pi) | `AC-UI-504.2` |
| `limit.ui_vp_hit_radius_min` | `0` | logical points | `AC-UI-519.3` |
| `limit.ui_vp_hit_radius_max` | `32` | logical points | `AC-UI-519.3` |
| `limit.ui_vp_hit_results_max` | `64` | hit candidates per result | `REQ-UI-519` |

The Rust constants these names carry (`SYNC_GROUP_MEMBERS_MAX`, `SYNC_GROUPS_MAX`, `ISOLATION_LAYERS_MAX`, `PERSPECTIVE_DISTANCE_MIN_M` and the others) are declared in `viewport/state.md` section 1.1 and `DISPLAY_ZOOM_STEPS` in section 3.2; this table declares the atoms, and no other file of this area does.

## 5. Command invariants

The invariants of the viewport are defined once, in `requirements.md`: INV-UI-500 (zoom and target bounds),
INV-UI-501 (canonical independence) and INV-UI-502 (one stored preview and view). This file adds the
invariant of command addressing:

- **INV-UI-503:** A viewport command or query whose `PanelId` is not a viewport of the session returns
  `err:viewport.not_found` and leaves `UiState` unchanged. Verified by TEST-UI-551 over 1000 random panel
  identifiers, including the identifiers of closed viewports.

The "document hash unchanged by a viewport command" check is AC-UI-500.2 (TEST-UI-501 in `tests.md`).

## 6. MCP and CLI exposure

Every command and query above is generated as an MCP tool (ADR-0010) named by replacing the dot
with an underscore (`viewport.set_view` is `viewport_set_view`). The CLI form replaces the namespace
with `viewport` and the verb with the CLI verb in the Surfaces line. Agents use `viewport_get`
before a change; the full-replacement rule of `viewport.set_overlays` applies to them too.
