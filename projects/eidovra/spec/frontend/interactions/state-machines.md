# Interaction state machines

Owner: UI. This file defines the one interaction state machine that the viewport, the layer panels and the
canvas tools use. Gesture-level bindings are in `input-mapping.md`; keyboard focus is in
`accessibility/keyboard-focus.md`. Every transition below is total: each of the 91 (state, event) pairs (seven states by thirteen events) has a cell in the
coverage matrix of §4.2.1, naming its rows or `—` (no change). TEST-UI-630 checks the table.

## 1. States and kinds

### 1.1 Kinds

```rust
pub enum ManipulationKind {
    Preview,     // every manipulation except the body drag: the value is previewed and committed once (ADR-0977, ADR-0995).
                 // Includes the camera pan and orbit (manipulation.md §7) and the collider move (manipulation.md §3.4)
    Streamed,    // PhysicsBody drag only: sim.drag_attachment issued per UI frame (ADR-0977)
    Tap,         // press and release without movement inside the tap slop (§2.3)
}
```

### 1.2 Interaction state

```rust
pub enum InteractionState {
    Idle,
    Hover { target: HitTarget, since: Timestamp },        // §8; since is the last Tick at which the target was seen
    Pressed { press: PressInfo },                         // a press before the drag or tap decision
    Dragging { drag: DragInfo },                          // a drag in preview (or Streamed) state
    Gesture { gesture: GestureInfo },                     // a pinch or a two-finger pan in progress (§2.2)
    KeyboardArmed { cursor: CanvasCursor, arm: KeyArm, since: Timestamp },  // §7
    Panel { gesture: PanelGesture },                      // any variant of the panel gesture type (dock, tab, splitter, field scrub, terrain stroke and the other panel drags of view-models.md §6; §1.3)
    PixelStroke { stroke: CanvasStroke },                      // a canvas pointer gesture of a pixel tool (WG-6781 F2; runtime.md §2.2, navigation-picking.md §4A): the press, the points so far and the press pixel, held until the release; not a row of the §2 table, the canvas is routed by app.step
}

pub struct PressInfo { pub target: Option<HitTarget>, pub at: ScreenPoint, pub since: Timestamp, pub modifiers: Modifiers, pub pointer: PointerId,
                       pub button: UiButton, pub pan_held: bool }   // pan_held: Space was held at the press (input-mapping.md §3.2)
pub struct DragInfo { pub target: DragTarget, pub kind: ManipulationKind, pub start: ScreenPoint, pub last: ScreenPoint, pub modifiers: Modifiers, pub preview: PreviewValue, pub pointer: PointerId,
                      pub sent: Option<PreviewValue> }   // Streamed only: the preview value of the last sim.drag_attachment issued (row 54); None before the first
pub struct GestureInfo { pub kind: GestureKind, pub dolly: bool, pub start_zoom: f64, pub preview_zoom: f64, pub pan_total: ScreenVector,
                         pub centre: Option<ScreenPoint> }   // `dolly` is true when the view is Perspective: then `start_zoom` and `preview_zoom` hold the perspective distance in metres (clamped to `[PERSPECTIVE_DISTANCE_MIN_M, PERSPECTIVE_DISTANCE_MAX_M]`, `preview_zoom = clamp(start_zoom / product of factors)`), otherwise the display zoom in [0.0625, 64.0] (input-mapping §4.1); pan_total is the summed pan delta in logical points; centre is the pinch centre of the last GestureChange, None until one arrives
pub enum GestureKind { Pinch, Pan }               // Pinch changes preview_zoom; Pan changes pan_total (§2.2)
pub enum KeyArm { Tool, Manipulation { target: HitTarget } }
```

- `PixelStroke { stroke }` is the canvas gesture of the pixel tools (`CanvasStroke` of `application-shell/view-models.md` §6). It is held in `UiState.interaction` and not in the window transient, so the buffer of a stroke is state that replays as data (WG-6781 F2). The §2 table covers the seven states above; the canvas pointer events are routed by `app.step` (`architecture/runtime.md` §2.2), and the `Stroke` variant has no row of that table.
- `PanelGesture` is `type:PanelGesture` of `application-shell/view-models.md` §6 (owner UI); this file defines `InteractionState` and its transitions
  and does not repeat that type.
- `ScreenPoint` is `(x, y)` in logical points, measured from the top-left corner of the viewport rectangle (the same origin as `ZoomAnchor::Screen`). `ScreenVector` is `(dx, dy)` in logical points, the difference of two `ScreenPoint`s. `Modifiers` is the Shift, Ctrl, Alt and Meta set of the
  event (`input-mapping.md` §1). `PointerId` is the platform pointer identifier; touch and pen IDs are separate.
- `PreviewValue` is the per-target preview value of `viewport/manipulation.md` §1, and for the drags that start on empty canvas the values of `canvas-drags.md` §1. `DragTarget` is `Hit(HitTarget)` or `Canvas(CanvasDrag)` (`canvas-drags.md` §1), so a drag that starts where there is no target has a defined `DragInfo` and a defined release command (`canvas-drags.md` §2).
- `CanvasCursor` is `type:CanvasCursor` of `application-shell/types.md` §1; this file does not define it.
- `since` fields are `Timestamp`s of the last `Tick` received before the event that sets them. A pointer event carries
  no time, so a press or a hover change takes the time of the most recent `Tick`.

### 1.3 Ownership

- Only one interaction state exists per viewport. It is the field `UiState.interaction` (key `interaction`, type
  `InteractionState`, default `Idle`), the single placement decided by rulings-r1 R4.3 and ADR-0146 item 2
  (`application-shell/types.md` §2). It is session-only: never persisted, never undoable, and cleared to `Idle` at
  application start. Rulings-r1 R11.1 supersedes the `UiTransient` gesture placement of ADR-0956: the boundary keeps only raw platform handles (pointer capture tokens, IME composition handles), never a gesture state, so gestures replay as data. The raw pointer path of a drag is not state; the machine keeps the start point and the last point
  only (the samples of a tool stroke belong to the ASE tool gesture, `canvas-drags.md` §2). The shell's `qry:ui.canvas_cursor` is the only query that reads the keyboard part of it
  (`accessibility/keyboard-focus.md` §3.3).
- **One gesture at a time.** Viewport gestures and panel gestures share the single field `UiState.interaction`: the variants `Hover`,
  `Pressed`, `Dragging`, `Gesture` and `KeyboardArmed` are viewport states and `Panel { gesture }` is a panel gesture
  (`application-shell/view-models.md` §6; every variant of `PanelGesture`, among them the dock, tab and splitter drags, field scrub and terrain stroke). While one is running no other
  begins (rows 42, 44 and 51). Escape, or pointer capture lost, or focus lost clears any of them to `Idle` (rows 10, 13 to 15, 20, 23, 24, 45, 48).
  A panel gesture starts with `InteractionEvent::PanelBegin`, which the shell builds from its own hit test (rows 50 and 51).
- Every time field (`PressInfo.since`, `Hover.since`, `KeyboardArmed.since`, the long-press and dwell measurements) is a
  `Timestamp` taken from an explicit `Tick` (contracts.md §8). No timer reads the host clock (DEF-UI-R1-520).

### type:PreviewValue

- **Owner:** UI

`PreviewValue` is the transient value a drag shows before its release command (`viewport/manipulation.md` §1 for the manipulation targets, `canvas-drags.md` §1 for
the drags that start on empty canvas). One variant per kind of value: the rotation of a bone handle (§2.1), the skeleton-space position of an IK end effector or pole (§2.2),
the world position of a streamed body target (§3.1), the impulse of §3.2, the pending transform of a collider (§3.4), of a stored or generated node, of a scene object and
of the key light (§4), the pixel offset of a pixel selection (`mask.move`'s `dx`, `dy`), and the values of the canvas drags.

```rust
pub enum PreviewValue {
    ToolGesture,                                                       // a marker: the samples belong to the ASE tool gesture, not to the machine
    Perspective { start: PerspectiveInspect, current: PerspectiveInspect },   // `PerspectiveInspect` drag of the perspective camera
    Pan(ScreenVector),
    Divider(f64),
    GuideAt { axis: RulerAxis, position: f64 },
    BoneRotation(Quat),                                                // manipulation.md §2.1: `rot_new`
    IkPosition(Vec3),                                                  // §2.2: the end effector or the pole, skeleton-space metres
    BodyTarget(Vec3),                                                  // §3.1: the world position of the anchor target
    Impulse(Vec3),                                                     // §3.2: N * s
    PendingTransform(Transform),                                       // §3.4 and §4: collider, node, scene object, key light
    PixelOffset { dx: i32, dy: i32 },                                  // §4.6: mask.move
}
```

### type:ScreenPoint

- **Owner:** UI

`ScreenPoint` is `(x, y)` in logical points, measured from the top-left corner of the viewport rectangle (the same origin as `ZoomAnchor::Screen`, whose `x` and `y` are `f64`).

```rust
pub struct ScreenPoint { pub x: f64, pub y: f64 }
```

### type:ScreenVector

- **Owner:** UI

`ScreenVector` is `(dx, dy)` in logical points, the difference of two `ScreenPoint`s.

```rust
pub struct ScreenVector { pub dx: f64, pub dy: f64 }
```

### type:PointerId

- **Owner:** UI

`PointerId` is the platform pointer identifier; touch and pen IDs are separate. It is an opaque boundary value that is only compared for
equality: its image is a `u64` (the platform's identifier widened, with the touch and pen identifiers kept apart by the platform adapter).

```rust
pub struct PointerId(pub u64);
```

## 2. Gesture classes and thresholds

### 2.1 Slop

- A press turns into a drag when the pointer has moved more than `DRAG_SLOP_PT = 4` logical points from `press.at`.
  Touch uses `TOUCH_DRAG_SLOP_PT = 10` points. Pen uses `DRAG_SLOP_PT`.
- A press turns into a tap when it is released with movement not beyond the slop (row 8). A tap issues the tool's click
  (`input-mapping.md` §2.1), never a manipulation command unless the target's keyboard form is a tap (§7.3).
- **Touch tap (one rule, DEF-UI-R7-589).** A touch press is a tap if and only if the pointer stays within `TOUCH_DRAG_SLOP_PT = 10` points of
  `press.at` and the release arrives before `TOUCH_LONG_PRESS_MS = 500` ms of `Tick` time have passed since `PressInfo.since`. There is no
  separate shorter duration limit and no 8-point limit. A touch press held without movement until a `Tick` with
  `now - since >= TOUCH_LONG_PRESS_MS` is a long press (row 30), not a tap. `AC-UI-554.2` states this rule.

### 2.2 Gesture events

- Trackpad and touch pinch arrive as `GestureChange { scale, centre }` events (`scale` is the multiplicative factor of the platform event;
  `centre` is the pinch centre, the centroid of the two touch points or the pointer position of a trackpad pinch, in the `ScreenPoint` frame of §1.2).
  The pinch is a transient zoom preview (`viewport/state.md` §3.2): `GestureInfo.preview_zoom` is
  `clamp(start_zoom * product of factors, 0.0625, 64.0)`, `GestureInfo.centre` is set to `centre` at every event, and the zoom is committed
  once at `GestureEnd` (rows 18, 19, 27, 28).
- **Pinch anchor (DEF-UI-R7-582).** The `viewport.set_zoom` of row 19 carries `ZoomAnchor::Screen { x, y }` with `(x, y)` equal to
  `GestureInfo.centre` of the last `GestureChange`, clamped component-wise into the view rectangle (`0 <= x <= W`, `0 <= y <= H`, `W` and `H` the
  viewport size in logical points). A centre outside the view is therefore moved to the nearest point of the view edge, so the command never meets
  `err:viewport.invalid_zoom` with reason `AnchorOutside`. A gesture whose `centre` is `None` never changes the zoom, so it issues no `set_zoom`.
- Two-finger drag on touch arrives as `PanChange { delta }` events (`delta` is the movement of the two-finger centroid since
  the previous event, in logical points). The pan is a transient preview (ADR-0995): `GestureInfo.pan_total` is the sum of
  the deltas, and `viewport.pan` with that total is committed once at `GestureEnd` (`input-mapping.md` G-23). A trackpad
  scroll is not a gesture state; it is G-07 and has no row here.
- A pinch and a pan of one two-finger touch are one `Gesture` state: a `GestureChange` in a `Pan` state, or a `PanChange`
  in a `Pinch` state, updates the other field of the same `GestureInfo`, so the gesture ends with at most one `set_zoom` and
  one `pan` command, in that order, in the same call (row 19).
- `GestureEnd` fires when the last gesture pointer lifts.

### 2.3 Tap decision

Tap is decided at release, not at press, so a press that becomes a drag never issues a tap. The tap rule is
the same for pointer, touch and pen.

## 3. Drag lifecycle

### 3.1 Commit rule

1. Press in Idle or Hover with a hit target starts `Pressed`.
2. Movement beyond the slop starts `Dragging`. The first move sets `DragInfo.preview` through the target's preview
   function (`viewport/manipulation.md` §2 to §4).
3. Each later move updates `preview` only. Modifiers are read at each move (`input-mapping.md` §3.1, DEF-UI-R1-528).
4. Release is one transition (row 12). It builds the command from the final preview value. If the value equals the start
   value no command is issued (contracts.md §4).
5. The command is applied in that same transition call (§4.3). Its result is returned in the same call. An error
   discards the preview and emits `Effect::Notify`. The state is `Idle` in every case.
6. Cancel (Escape, pointer capture lost, window focus lost) discards the preview and returns to Idle without a command
   (rows 13, 14, 15).

### 3.2 Preview persistence (DEF-UI-R1-518)

- The preview is kept in `DragInfo` for the whole `Dragging` state and drawn each frame. It is not reset by an
  unrelated redraw, a Tick or a derived-store update. It is discarded only by the transitions of §4.2 that leave
  `Dragging`.

### 3.3 Exceptions

- `Streamed` (PhysicsBody) issues `sim.drag_attachment` at most once per UI frame during `Dragging`: the command is built and applied by the
  `Tick` of the frame when the preview differs from the last value sent (row 54), with `at_step` read from the sandbox in that call
  (`viewport/manipulation.md` §1). Its release transition (row 12) issues `cmd:sim.drag_release` once (`viewport/manipulation.md` §3.1). The release transition issues
  the release only. Rows 13, 14 and 15 (cancel) issue the same single `cmd:sim.drag_release` for a Streamed drag, and no
  `cmd:sim.release_forces`; every other kind issues no command on cancel.

### 3.4 Guides and rulers

- A press on a ruler strip is a press with target `Ruler { axis }` and starts a drag `Hit(Ruler)` (kind `Preview`, preview `GuideAt`). Release inside the canvas issues `guide.create`
  with the rounded canonical position; release elsewhere issues nothing (`canvas-drags.md` §2, `viewport/overlays-inspection.md` §3.2).

## 4. Transition function

### 4.1 Events

```rust
pub enum InteractionEvent {
    PointerPress { pointer: PointerId, at: ScreenPoint, modifiers: Modifiers, hit: Option<HitTarget>, button: UiButton, pan_held: bool },
    PointerMove { pointer: PointerId, at: ScreenPoint, modifiers: Modifiers },
    PointerRelease { pointer: PointerId, at: ScreenPoint, modifiers: Modifiers },
    CaptureLost { pointer: PointerId },
    FocusLost,
    KeyDown { key: KeyCode, modifiers: Modifiers, repeat: bool },
    KeyUp { key: KeyCode },
    Escape,
    GestureChange { scale: f64, centre: ScreenPoint },
    PanChange { delta: ScreenVector },
    GestureEnd,
    Tick { now: Timestamp },
    PanelBegin { gesture: PanelGesture },   // the shell's hit test found a panel gesture to start (§1.3)
}
```

- **Time of an event.** Only `Tick` carries a time. The time of any other event is `UiState.clock_seen`, the `now` of the last `Tick` applied (the boundary
  delivers a `Tick` before the first event of each UI frame, contracts.md §8), and a guard written `now` in a row of §4.2 for a non-Tick event means that value.
- `Tick` carries the time (contracts.md §8). Timing inside the machine (auto-repeat, the Enter arm timeout of §7.2, the
  long press of §4.4 of `input-mapping.md`, the tooltip dwell of §8) uses only `Tick` timestamps; the machine never reads
  a clock (DEF-UI-R1-520).

### 4.2 Total transition table

Rows read left to right: state, event, next state, effect. A row may carry a guard in its event cell (for example
"beyond slop"); the guards of the rows of one pair partition the pair, so exactly one row applies to any input. The
coverage matrix of §4.2.1 lists every one of the 91 pairs (seven states by thirteen events) with the row or rows that
govern it, or `—`. That matrix is the one totality statement: no pair depends on an unstated rule. Row numbers are
stable and are cited by the other files of this area.

| # | State | Event | Next state | Effect |
|---|---|---|---|---|
| 1 | Idle | PointerPress with hit | Pressed | none |
| 2 | Idle | PointerPress without hit | Pressed (target None) | none |
| 3 | Idle | PointerMove with no hit target under the pointer | Idle | none |
| 4 | Idle | KeyDown (manipulation key) | KeyboardArmed | none |
| 5 | Idle | KeyDown (other) | — | key dispatch of `input-mapping.md` §3 |
| 6 | Pressed | PointerMove beyond slop | Dragging, preview from the first move; `DragInfo.target` = `drag_target(press, view)` (`canvas-drags.md` §1) | none |
| 7 | Pressed | PointerMove within slop | Pressed | none |
| 8 | Pressed | PointerRelease within slop | Idle | tool click (§2.3) |
| 9 | Pressed | PointerRelease beyond slop | Idle | the command of row 12, built from the release position, if its value differs from the start value; otherwise none |
| 10 | Pressed | CaptureLost or FocusLost | Idle | none; the press is discarded (DEF-UI-R1-516) |
| 11 | Dragging | PointerMove | Dragging (preview updated) | preview redraw; no command (a Streamed drag issues its command at the next `Tick`, row 54) |
| 12 | Dragging | PointerRelease | Idle | the command of `viewport/manipulation.md` §4.6, or of the table of `canvas-drags.md` §2 for a `Canvas` drag, the compare divider and the ruler guide, built from `preview`, applied in this call (§4.3); none if the value equals the start value; an error discards the preview and emits `Effect::Notify` |
| 13 | Dragging | Escape | Idle | preview discarded; for kind Streamed, `cmd:sim.drag_release` once (§3.3) |
| 14 | Dragging | CaptureLost | Idle | preview discarded; for kind Streamed, `cmd:sim.drag_release` once (§3.3) |
| 15 | Dragging | FocusLost | Idle | preview discarded; for kind Streamed, `cmd:sim.drag_release` once (§3.3) |
| 16 | Hover | PointerMove off target (no hit, or a different hit target) | Idle when no hit; Hover with the new target and `since` = last Tick otherwise | none |
| 17 | Hover | PointerPress | Pressed | none |
| 18 | Gesture (either kind) | GestureChange | Gesture (kind unchanged; `preview_zoom` = clamp of `start_zoom` times the product of factors, or of `start_zoom` divided by it when `dolly`; `centre` = the event's `centre`) | preview redraw |
| 19 | Gesture (either kind) | GestureEnd | Idle | for either kind, in this call as one `Command::Transaction`: if the quantised value `v` of `input-mapping.md` §4.1 differs from `start_zoom`, `viewport.set_zoom` with `Set(v)` and `anchor` = `ZoomAnchor::Screen` at `GestureInfo.centre` clamped into the view (§2.2, DEF-UI-R7-582); then, if `pan_total` is not zero, `viewport.pan` with `pan_total`; otherwise none. With `dolly` true the pinch commits instead one `viewport.set_perspective` with `distance` = `preview_zoom` when it differs from `start_zoom` (G-35), and a non-zero `pan_total` moves the pivot in that same `set_perspective` (`viewport/manipulation.md` §7); no `set_zoom` and no `viewport.pan` is issued |
| 20 | Gesture (either kind) | CaptureLost, FocusLost or Escape | Idle | preview discarded; no command |
| 21 | KeyboardArmed | KeyDown Enter (second press, not a repeat), with `KeyArm::Manipulation`, or with `KeyArm::Tool` and `now - since < ENTER_TAP_WINDOW_MS` (`now` = `clock_seen`, §4.1) | Idle | the armed command applied in this call (§7.2); a tool arm issues the tool click |
| 22 | KeyboardArmed | KeyDown arrow | KeyboardArmed (preview moved by the key step) | preview redraw |
| 23 | KeyboardArmed | Escape | Idle | preview discarded |
| 24 | KeyboardArmed | FocusLost or CaptureLost | Idle | preview discarded |
| 25 | KeyboardArmed with `KeyArm::Tool` | Tick with `now - since >= ENTER_TAP_WINDOW_MS` | Idle | the tool arm is dropped; no command (§7.2) |
| 26 | Idle, Hover, Pressed, Dragging or KeyboardArmed | GestureEnd; and, for KeyboardArmed only, PanChange | same state | none (a stray end changes nothing; Idle and Hover start a pan by row 32; Pressed and Dragging start a gesture by row 56) |
| 27 | Idle | GestureChange | Gesture (`kind` = `Pinch`, `dolly` = the view is Perspective, `pan_total` = zero, `centre` = the event's `centre`; `start_zoom` = current display zoom, or the perspective distance when `dolly`; `preview_zoom` = clamp of start times the scale, or of start divided by it when `dolly`) | preview redraw |
| 28 | Hover | GestureChange | Gesture (`kind` = `Pinch`, `centre` as row 27; the hover target is dropped) | preview redraw |
| 29 | Hover | Tick | Hover (`since` unchanged) | none; the tooltip is a view of `since` and the last Tick (§8) |
| 30 | Pressed | Tick with a touch press and `now - since >= TOUCH_LONG_PRESS_MS` | Idle | the secondary action of the press target (`input-mapping.md` §4.4); the press is consumed |
| 31 | Idle | Tick | Idle | none; the Tick is the new last-Tick time |
| 32 | Idle or Hover | PanChange | Gesture of kind Pan (`start_zoom` = `preview_zoom` = current display zoom; `pan_total` = the first delta; `centre` = None; the hover target is dropped) | preview redraw |
| 33 | Gesture (either kind) | PanChange | Gesture (kind unchanged; `pan_total` += delta; `centre` unchanged) | preview redraw |
| 34 | Withdrawn | merged into row 18, which covers both kinds | none | none |
| 35 | Withdrawn | merged into row 33, which covers both kinds | none | none |
| 36 | Idle | PointerMove with a hit target under the pointer | Hover (`target` = the hit, `since` = last Tick) | none; hover redraw |
| 37 | Hover | PointerMove on the same target | Hover (`since` unchanged) | none |
| 38 | Pressed | KeyDown, KeyUp, or a Tick that row 30 does not match (a Tick of a non-touch press at any time, or of a touch press with `now - since < TOUCH_LONG_PRESS_MS`; the complement of row 30's guard) | Pressed | none (row 30 handles a touch long press; a mouse or pen press has no long press) |
| 39 | Dragging | KeyDown or KeyUp | Dragging | none (a held modifier is read at the next move, `input-mapping.md` §1) |
| 40 | Hover | KeyDown (manipulation key) | KeyboardArmed (as row 4; the hover target is dropped) | none |
| 41 | Hover | FocusLost or CaptureLost | Idle | none |
| 42 | Gesture | PointerPress | Gesture | none (a press is ignored while a gesture runs) |
| 43 | Hover | KeyDown (not a manipulation key) | Hover | key dispatch of `input-mapping.md` §3 |
| 44 | KeyboardArmed | PointerPress | Pressed (as rows 1 and 2; the arm and its preview are discarded) | none |
| 45 | Pressed | Escape | Idle | none; the press is discarded |
| 46 | KeyboardArmed | KeyDown of any key other than Enter (not a repeat) and the arrows, or an Enter auto-repeat | KeyboardArmed | none |
| 47 | Panel | PointerPress, PointerMove, PointerRelease, KeyDown, KeyUp or Tick | `Panel` with the next `PanelGesture`, or `Idle`, as the panel gesture rules give for the event (`application-shell/docking.md` §8, `view-models.md` §6) | the one command of the gesture on release, none otherwise (`view-models.md` §6) |
| 48 | Panel | Escape, CaptureLost or FocusLost | Idle | none; the gesture and its preview are discarded |
| 49 | Panel | GestureChange, PanChange or GestureEnd | Panel | none (ignored while a panel gesture runs) |
| 50 | Idle or Hover | PanelBegin | Panel (`gesture` = the event's gesture; the hover target is dropped) | none |
| 51 | Pressed, Dragging, Gesture, KeyboardArmed or Panel | PanelBegin | same state | none (one gesture at a time, §1.3) |
| 52 | KeyboardArmed with `KeyArm::Tool` | KeyDown Enter (second press, not a repeat) with `now - since >= ENTER_TAP_WINDOW_MS` | Idle | none; the tool arm is dropped and the Enter is consumed, so a new first Enter is needed (`AC-UI-559.2`) |
| 53 | KeyboardArmed with `KeyArm::Manipulation`, or with `KeyArm::Tool` and `now - since < ENTER_TAP_WINDOW_MS` | Tick | same state | none (the complement of row 25's guard) |
| 54 | Dragging of kind Streamed | Tick, when `preview` differs from `sent` | Dragging (`sent` = `preview`) | one `sim.drag_attachment { anchor, position, at_step }` with `at_step` = `state.step` of the sandbox, read in this call (`viewport/manipulation.md` §1) |
| 55 | Dragging of any other kind, or of kind Streamed with `preview` equal to `sent` | Tick | Dragging | none (the preview is kept, §3.2) |
| 56 | Pressed or Dragging | GestureChange or PanChange (a second touch point arrives) | Gesture (kind `Pinch` with `centre` as row 27 for a GestureChange; kind `Pan` as row 32 for a PanChange) | the press or drag is discarded with no command; for a Streamed drag, `cmd:sim.drag_release` once with `at_step` = `state.step` (§3.3) |

#### 4.2.1 Coverage matrix

Each cell names the row or rows of §4.2 that govern the pair (several rows when guards partition it), or `—`: the pair
is listed as having no effect and no state change. Rows 34 and 35 are withdrawn and appear in no cell.

| State | PointerPress | PointerMove | PointerRelease | CaptureLost | FocusLost | KeyDown | KeyUp | Escape | GestureChange | PanChange | GestureEnd | Tick | PanelBegin |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Idle | 1, 2 | 3, 36 | — | — | — | 4, 5 | — | — | 27 | 32 | 26 | 31 | 50 |
| Hover | 17 | 16, 37 | — | 41 | 41 | 40, 43 | — | — | 28 | 32 | 26 | 29 | 50 |
| Pressed | — | 6, 7 | 8, 9 | 10 | 10 | 38 | 38 | 45 | 56 | 56 | 26 | 30, 38 (30 for a touch press at or past `TOUCH_LONG_PRESS_MS`, 38 for every other Tick) | 51 |
| Dragging | — | 11 | 12 | 14 | 15 | 39 | 39 | 13 | 56 | 56 | 26 | 54, 55 (54 for a Streamed drag whose preview differs from `sent`, 55 otherwise) | 51 |
| Gesture | 42 | — | — | 20 | 20 | — | — | 20 | 18 | 33 | 19 | — | 51 |
| KeyboardArmed | 44 | — | — | 24 | 24 | 21, 22, 46, 52 (21 and 52 are the second Enter, split by the window; 22 arrows; 46 other keys) | — | 23 | — | 26 | 26 | 25, 53 (25 for a tool arm past the window, 53 otherwise) | 51 |
| Panel | 47 | 47 | 47 | 48 | 48 | 47 | 47 | 48 | 49 | 49 | 49 | 47 | 51 |

- Totality: the matrix has 91 cells, each filled. A `—` cell is a chosen no-op (a PointerRelease in Idle, a PointerMove in
  Gesture, a Tick in Gesture), not an omission. A cell with several rows is complete when the guards of its rows partition the
  pair, and each such cell names the split: (Pressed, Tick) rows 30 and 38, (Dragging, Tick) rows 54 and 55, (KeyboardArmed, Tick)
  rows 25 and 53, (KeyboardArmed, KeyDown) rows 21, 22, 46 and 52. No pair relies on an unstated rule. TEST-UI-630 generates the
  91 pairs, checks that every cell is filled, that each listed row's state and event match its cells, and that the guards of a
  pair's rows are disjoint and cover the pair.
- Rows 9 and 10 are the only paths from Pressed to an extra state besides row 56 (a second touch point); Pressed never commits directly (row 9 commits in the
  same transition as its release).

### 4.3 Commit is synchronous (DEF-UI-R1-516)

- Committing is not a state. A release is one transition (rows 9 and 12): the command is built from the preview, passed
  to `transition(command)` of contracts.md §4 in the same call, and its result is applied in that call. The machine never
  waits on a job or a timer for a command. Asynchronous work (renders) is a `Job` effect, not a commit.
- A transition handles exactly one event and returns, so no event arrives while a command is being applied; no event
  queue exists.

## 5. Hit priority

Hit targets are evaluated in this order; the first class that yields a candidate wins, and within a class the nearest depth
wins (`viewport/commands.md` `qry:viewport.hit_test`):

1. Gizmo handles (`viewport/manipulation.md` §4.3).
2. Joint and IK handles (joint rings, IK end effectors, IK poles).
3. Rulers, guides and the compare divider.
4. Physics handles (bodies, colliders).
5. Scene objects and lights.
6. Canvas pixels.

- The keyboard Down of §7 evaluates this same order at the canvas cursor (DEF-UI-R1-502). The Tab-like cycle key
  `Ctrl+.` moves to the next candidate and `Ctrl+,` to the previous one (`input-mapping.md` §5).

## 6. Pixel probe timing

- Pointer moves within one UI frame coalesce to the last position. The probe query is issued at most once per frame
  (`viewport/overlays-inspection.md` §5).

## 7. Keyboard model

### 7.1 Virtual pointer (DEF-UI-R1-502)

- The keyboard canvas cursor is a virtual pointer, `type:CanvasCursor` (`application-shell/types.md` §1), keyed by
  `PanelId`, with `x` and `y` in logical points inside the canvas. Arrow keys move it by one canonical pixel, or by
  `Shift+Arrow` by 8 pixels, while the cursor is on (`interactions/input-mapping.md` §3.5 is the one statement of the arrow binding;
  `accessibility/keyboard-focus.md` §3.1 gives the step and the conversion to a raster pixel).
- The virtual pointer generates the same events as the pointer. Its position goes to `qry:viewport.hit_test` with
  `radius_pt = 0` (`viewport/commands.md`).
- Each viewport has its own cursor (DEF-UI-R1-514), and the shell query `qry:ui.canvas_cursor`
  (`application-shell/commands-queries.md`, CI-UI-09) returns the cursor of the focused viewport.

### 7.2 Enter model (DEF-UI-R1-502, DEF-UI-R1-519)

- Enter is the only key that starts and ends a keyboard manipulation, following ADR-0978 and ADR-0989. The commit is
  the second press, never a release (the press-again model):
  1. **First Enter** (KeyDown Enter when Idle, §4.2 row 4) arms the hit target under the cursor, in the hit priority of
     §5 (`KeyArm::Manipulation`), or, if no manipulation target is under the cursor, arms the tool (`KeyArm::Tool`).
     Arming issues no command. The arm records `since` from the `Tick` of the press.
  2. **Arrow keys** move the preview (row 22). Holding an arrow auto-repeats (§7.4).
  3. **Second Enter** (a new press, not an auto-repeat) commits (row 21). The committed value is the preview value; if it
     equals the start value no command is issued.
  4. **Escape** cancels (row 23).
- **Keyboard click (DEF-UI-R1-502).** A keyboard press without movement is the tool's click. For a tool arm, the first
  Enter followed by a second Enter with no arrow key in between issues the tool's pointer-equivalent command
  (`input-mapping.md` §2.1) at the cursor, which is how a keyboard user places one pixel or runs a fill. The second Enter
  must come within `ENTER_TAP_WINDOW_MS = 600` ms of `since` (`input-mapping.md` §6), measured with the time of that Enter (`clock_seen`, §4.1):
  row 21 applies it when `now - since < 600` ms, and row 52 consumes it and issues nothing when `now - since >= 600` ms. A tool arm that
  no Enter reaches is dropped by row 25 at the first `Tick` past the window. Either way a new first Enter is needed.
- A second Enter with a `KeyArm::Manipulation` and no movement issues no command, because the value equals the start.
  A manipulation arm has no timeout: it waits for its second Enter or Escape.
- The keyboard forms of §7.3 are the same commands as the pointer forms for the same final value (REQ-UI-559).

### 7.3 Keyboard forms per ManipulationKind

| Kind | Keyboard form |
|---|---|
| Joint rotation (bone) | arm on the joint ring; `Left`/`Right` adjust the angle by `JOINT_SNAP_RAD` (Shift: by 1 degree); second Enter commits `pose.set_bone` |
| IK end effector | arm on the handle; arrows move the target in the drag plane by one canonical pixel; second Enter commits `pose.set_ik_target` (position) |
| IK pole | arm on the pole handle; arrows move the pole as above; second Enter commits `pose.set_ik_target` (pole field only, manipulation.md §2.2) |
| Physics body (Streamed) | arm on the body; arrows move the preview of the attachment position; second Enter issues one `Command::Transaction` of `sim.drag_attachment { anchor, position, at_step }` then `sim.drag_release { anchor, at_step }`, so the body moves to the final position and is released. The pointer's per-frame stream is not used from the keyboard |
| Physics impulse | arm with Shift+Enter on a dynamic body; arrows set the impulse direction; second Enter applies `sim.apply_impulse` once |
| Physics collider | arm on the collider; arrows move the kinematic collider preview; second Enter commits `sim.move_collider` once (manipulation.md §3.4) |
| Gizmo handle | arm with Enter on the handle (hit priority of §5); `Ctrl+.` and `Ctrl+,` select the other handles under the cursor; arrows change the value; second Enter commits the gizmo command of manipulation.md §4.6 |
| Light | arm on the light gizmo; arrows move the light; second Enter commits the ART light edit (CI-UI-14) |
| Pixel selection | arm on the floating selection; arrows move it by one pixel; second Enter commits `mask.move` |
| Guide | arm on the guide in the canvas; arrows move the guide; second Enter commits `guide.move` |
| Canvas pixel (tool click) | no arm target; first Enter arms the tool; second Enter with no arrow in between is the tool's click at the cursor (G-19) |

### 7.4 Auto-repeat

- Holding an arrow key repeats the key step at `KEY_REPEAT_MS = 40` ms, timed by `Tick` (§4.1). Each repeat step is one
  preview update, so a held arrow produces no command until Enter.

### 7.5 Keyboard Shift and Ctrl rules

- The modifiers of each KeyDown are read at that key. `Shift+Up` and `Shift+Down` in the Layers panel change the selection
  range with one `selection.set` Replace of the full range (`selection-commands.md`, DEF-UI-R1-553).

## 8. Hover and tooltip

- Hover is computed by `qry:viewport.hit_test` at the pointer position after each move, coalesced to one query per UI frame.
- Hover shows a 2-point outline thickening of the hot target (`accessibility/colour-blind.md` §7). Hover issues no command.
- Tooltip dwell: the tooltip is a view computed from `Hover.since` and the last `Tick`. It is shown when
  `now - since >= TOOLTIP_DWELL_MS = 500` ms, and not for a dwell of less than 500 ms (DEF-UI-R1-520). The view reads
  no clock; a scripted sequence of `Tick` times therefore drives it (TEST-UI-649).

## 9. Budget

- The machine performs at most one `qry:viewport.hit_test` and one `qry:viewport.pixel_at` per UI frame (DEF-UI-R1-554).
  Per frame the bound is `HIT_TEST_BUDGET_PER_FRAME = 2` queries, the limit of the transition, measured at the call site
  and not by a clock.
- Streamed body drags issue at most one `sim.drag_attachment` per frame (§3.3).
- **Latency budget (DEF-UI-R1-554).** `LATENCY_BUDGET_P95_MS = 33.3`: the p95 of pointer event to drawn preview, and
  the p95 of pointer event to commit submit, is at most 33.3 ms at every refresh rate up to 120 Hz. The value is absolute,
  not a frame count: it is two frames at 60 Hz and four frames at 120 Hz. The 120 Hz streamed body case must meet it
  (`REQ-UI-557`, AC-UI-557.1).

## 10. Test references

- TEST-UI-630 enumerates the product of states and events of §4.1 and checks the coverage matrix of §4.2.1 (91 filled cells,
  disjoint guards per pair) and that every row names a state and event of §1.2 and §4.1.
- TEST-UI-631 checks the keyboard model of §7.2 against ADR-0978 and ADR-0989 (Enter twice commits).
- TEST-UI-632 checks §4.3: a release applies its command and returns to Idle within the same call.
- TEST-UI-649 checks the touch long press of `input-mapping.md` §4.4 (row 30) and the tooltip dwell of §8 (row 29): both
  fire at the scripted `Tick` time, and a replay of the same `Tick` sequence fires them at the same step.
