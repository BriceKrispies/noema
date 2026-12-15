# Input mapping: pointer, touch, pen, trackpad and keyboard

Owner: UI. This file maps every input gesture to a state-machine event (`interactions/state-machines.md` §4.1) or a
command. Row identifiers G-NN are the gesture registry; the registry is the single list that the ACs of
`interactions/requirements.md` refer to. Keyboard shortcuts are listed by element id in `accessibility/keyboard-focus.md`
and in `editor/pixel-editor/shortcuts/index.md` §5.

## 1. Modifiers

- `Shift`, `Ctrl` (Cmd on macOS), `Alt` and `Meta` are read from each event (DEF-UI-R1-528). A move that updates a preview
  reads the modifiers of that move, so holding or releasing a key during a drag changes the preview at the next move.
  The value committed on release is computed from the modifiers of the release event.
- `Ctrl` is the modifier that disables snapping for a move (`viewport/manipulation.md` §4.4). `Shift` constrains or snaps
  (per target, `viewport/manipulation.md` §2.1 and §4.4).

- **Buttons (DEF-UI-R11-580).** `pub enum UiButton { Primary, Secondary, Middle }` is the button of a pointer press as the boundary delivers it: the pen eraser end and a pen
  barrel button are `Secondary` (§2.3), touch and a pen tip are `Primary`. The press event carries it, with `pan_held` (the `Space` key was held), into
  `PressInfo` (`state-machines.md` §1.2); the choice of drag from them is `canvas-drags.md` §1.

```rust
pub enum UiButton { Primary, Secondary, Middle }
```

## 2. Pointer clicks and the tool click

### 2.1 Tool click

- A press and release within the tap slop (`state-machines.md` §2.1) on canvas issues the active tool's click command
  (paint, erase, select, fill, eyedropper). The tool owns the command; the viewport forwards the canvas point in canonical
  pixel coordinates.
- A tool click is the same command the keyboard tap of `state-machines.md` §7.2 issues (REQ-UI-559).

### 2.2 Wheel

| Gesture | `WheelBehaviour` (`viewport/state.md` §1.5) | Target | Command |
|---|---|---|---|
| G-03 wheel, no modifier, `Line` delta | `LinePixelPan` or `Zoom` | zoom around the pointer | `viewport.set_zoom` with `Screen` anchor at the pointer; one step of `In` or `Out` per notch |
| G-30 wheel, no modifier, `Line` delta | `Pan` | vertical pan | `viewport.pan` with `dx` = 0 and `dy` = `-notches * WHEEL_LINE_PT`, committed per notch |
| G-07 wheel, no modifier, `Pixel` delta (trackpad scroll) | `LinePixelPan` or `Pan` | pan | `viewport.pan` with the summed delta committed at gesture end (ADR-0995) |
| G-31 wheel, no modifier, `Pixel` delta | `Zoom` | zoom around the pointer | the pixel deltas are accumulated; each time the accumulated absolute value reaches `WHEEL_LINE_PT` one `viewport.set_zoom` step (`In` for a negative sum, `Out` for a positive one) with `Screen` anchor at the pointer is issued and `WHEEL_LINE_PT` is subtracted |
| G-05 Ctrl+wheel | orthographic views | zoom around the pointer, pixel-precise `Set` | `viewport.set_zoom` with `Screen` anchor; the step is the nearest committable value (§4.1). In a Perspective view Ctrl+wheel is the dolly G-28 |
| G-06 Shift+wheel | any | horizontal pan | `viewport.pan` with `dx` = the wheel delta in points (`notches * WHEEL_LINE_PT` for a `Line` delta), `dy` = 0 |

- **Wheel behaviour (DEF-UI-R7-591).** The preference `ViewportPrefs.wheel` selects among the unmodified rows by wheel unit: three values by two
  units give six cells, filled by G-03 (`Line`, `LinePixelPan` and `Zoom`), G-30 (`Line`, `Pan`), G-07 (`Pixel`, `LinePixelPan` and `Pan`) and
  G-31 (`Pixel`, `Zoom`). Ctrl+wheel and Shift+wheel ignore the preference. In a Perspective view the unmodified wheel and Ctrl+wheel both dolly (G-28) and never change the display zoom (DEF-UI-R11-584).
- `WHEEL_LINE_PT = 40` logical points is the size of one `Line` notch when a line delta is converted to points (G-06, G-30) and the pixel
  distance that is one zoom step for `Pixel` deltas (G-31). `Pixel` deltas are already in logical points.

- **Zoom anchor (DEF-UI-R1-509).** G-03, G-05 and G-31 are zoom gestures whose anchor is the pointer: the
  `ZoomAnchor::Screen { x, y }` of the pointer position in logical points inside the view. A pointer outside the
  canvas but inside the viewport uses the nearest canvas edge point. Keyboard and menu steps use
  `ZoomAnchor::ViewCentre`.
- The wheel's line delta maps to one zoom step per notch; a notch larger than one step is clamped to one step
  per event.

### 2.3 Pen

- Pen input is required (rulings-r1 R5.4; ADR-0910 is superseded on this point). A pen press delivers the pressure, tilt
  and eraser end of the PLAT `PointerSample` (`eraser: bool`, rulings-r1 R5.5). The viewport uses the pen's eraser end as
  `UiButton::Secondary` (REQ-UI-552) and passes the pressure and tilt to the canvas tool unchanged; the tool owns the
  stroke response. A host without a pen binding reports `Degraded` with pressure 1.0 (`platforms/`). Pen tap and drag
  follow §2.1 and `state-machines.md` §2.

## 3. Pointer drags and keys in the viewport

### 3.1 Drag and modifiers

| Gesture | Target | Preview and commit |
|---|---|---|
| G-01 primary drag on a manipulation target | target per `viewport/manipulation.md` §1 | preview; one command on release (Streamed for bodies, ADR-0977) |
| G-02 primary drag on canvas | the tool (paint, select, move) | the tool's stroke or selection command on release (G-34, `canvas-drags.md` §2) |
| G-04 primary drag on empty canvas, Perspective view | orbit | preview; `viewport.set_perspective` on release (G-27) |

A drag that starts on empty canvas (G-02, G-04, G-08, G-26 and the ruler drag) is a `Dragging` state whose `DragInfo.target` is a `CanvasDrag` (or the `Ruler` or `CompareDivider` hit target) and whose release
command is listed in `canvas-drags.md` §2.

### 3.2 Pan

- **One binding for the middle button (DEF-UI-R11-583).** The result of a drag is chosen at the first move beyond the slop from the button, the held
  `Space` key, `Shift` at the press and the view kind:

  | Drag | Orthographic view | Perspective view |
  |---|---|---|
  | Middle button, no Shift | pan | orbit |
  | Middle button with Shift | pan | pan (pivot) |
  | Space held, primary button (ADR-0976) | pan | pan (pivot) |
  | Primary button on empty canvas, no Space | the tool stroke (G-02) | orbit |

  An orthographic pan is a preview (ADR-0995); `viewport.pan` with the total delta is issued on release (G-08). The Perspective pan moves the pivot by the
  formula of `viewport/manipulation.md` §7 and is committed as one `viewport.set_perspective` on release. Shift is read at the press, so the choice does not change during the drag.
- Pan is clamped by the target limits (`viewport/state.md` §4.3); a clamped pan sets the warning `PanLimitReached`.

### 3.3 Zoom by drag

- Not bound in the default keymap. Zoom by drag would conflict with the scrub gesture of the timeline.

### 3.4 Impulse

- Shift held on a press on a dynamic body starts the impulse preview (`viewport/manipulation.md` §3.2). Release issues
  `sim.apply_impulse` once.

### 3.5 Keyboard in the canvas

**The arrow binding (one statement, DEF-UI-R7-580).** With the canvas focused, the plain arrow keys do one of three things, chosen by two facts: whether
the canvas cursor is on (turned on and off by `F8`, `accessibility/keyboard-focus.md` §4.4, ADR-0978) and whether the view is Perspective.

| Key | Cursor on (any view) | Cursor off, orthographic view | Cursor off, Perspective view |
|---|---|---|---|
| Arrow keys | move the canvas cursor by one canonical pixel (`z` logical points, `keyboard-focus.md` §3.1) | pan the view by 1 canonical pixel through `cmd:camera.pan` with a `Viewport` target and integer `dx`, `dy` (`viewport/state.md` §4.2) | orbit by `ORBIT_KEY_RAD` per press (`viewport/manipulation.md` §7) |
| Shift+Arrow | move the cursor 8 canonical pixels | pan by 8 canonical pixels | orbit by `8 * ORBIT_KEY_RAD` |
| Ctrl+Arrow Up/Down | none | none | dolly (`exp(-0.1)` per press) |
| Enter | arm, then commit (`state-machines.md` §7.2) | no effect | no effect |
| Escape | cancel an armed manipulation or the tool | cancel | cancel |
| Ctrl+. | next hit candidate under the cursor (cycle forward) | none | none |
| Ctrl+, | previous hit candidate under the cursor (cycle backward) | none | none |

- The sign of the orthographic pan is that of `viewport/state.md` §4.2: Arrow Right moves the view right, so the content moves left.
- Ctrl+Arrow Up and Down dolly in a Perspective view whether or not the cursor is on, and do nothing in an orthographic view.
- `viewport/state.md` §4.2, AC-UI-502.3 and `accessibility/keyboard-focus.md` §3.1 cite this table and state no binding of their own.
- `Ctrl+.` and `Ctrl+,` cycle the candidates of `qry:viewport.hit_test` at the cursor in the hit priority order of
  `state-machines.md` §5 (DEF-UI-R1-519). They do not change the selection; a commit uses the candidate that is current.

### 3.6 Canvas context rows (DEF-UI-R5-667)

With the viewport focused the keymap context `Canvas` applies (`application-shell/focus-and-keyboard.md` §4.1, order: active tool, `Canvas`,
`Timeline:<kind>`, `Timeline`, `Global`). Its rows are:

| Key | Command |
|---|---|
| `Delete` | `cmd:image.clear` (clears the masked pixels of the active cel, keeps the selection) |
| `1`, `2`, `3`, `4`, `5`, `6` | `cmd:viewport.set_zoom` with `Level(1)`, `Level(2)`, `Level(4)`, `Level(8)`, `Level(16)`, `Level(32)` and `anchor: ViewCentre` (REQ-ASE-807) |

`Delete` is never a manipulation key (Enter is the only one): it does not arm a keyboard manipulation (`state-machines.md` §7.2), so row 5 of the transition table
dispatches it. The same rows are listed in `viewport/commands.md` §2.1.

## 4. Touch, trackpad and gesture events

### 4.1 Pinch quantisation (DEF-UI-R1-510)

- **In a Perspective view (DEF-UI-R11-584)** the pinch is a dolly, not a display zoom: the preview is a transient distance
  `clamp(start_distance / product of factors, PERSPECTIVE_DISTANCE_MIN_M, PERSPECTIVE_DISTANCE_MAX_M)`, stored in `GestureInfo` (`state-machines.md`
  §1.2) and never in `ViewportState` while the gesture runs; the end issues one `viewport.set_perspective` with that distance when it differs from the start, and no `set_zoom`.
  The rest of this section is the orthographic rule.
- A pinch produces a transient `Set` preview with the continuous scale, clamped to `[0.0625, 64.0]`. The preview is a
  transient display value of the viewport and is never committed while the gesture runs (`viewport/state.md` §3.2).
- At gesture end the committed display zoom is the nearest committable value in the logarithmic scale: among the
  `DISPLAY_ZOOM_STEPS` table values and the multiples of 0.25 in `[0.25, 64.0]`, the value `v` that minimises
  `|ln(v) - ln(z_pinch)|`. Ties go to the larger value. The committed value is then the only value that
  `viewport.set_zoom` with `Set(v)` stores; a continuous value is never stored in `ViewportState` (DEF-UI-R1-510).
- `viewport.set_zoom` with `Set(v)` and a `Screen` anchor is issued once. The anchor is `GestureInfo.centre` of the last `GestureChange`,
  clamped into the view (`state-machines.md` §2.2, row 19), so a pinch centre outside the view anchors at the nearest view edge point.

### 4.2 Pinch gesture events

- G-21 pinch update: preview only (`viewport/state.md` §3.2; `state-machines.md` §2.2).
- G-22 pinch end: `GestureEnd` (row 19 of `state-machines.md` §4.2, which applies the quantised commit of §4.1 in the same call).
- G-23 two-finger drag: `PanChange` events (`state-machines.md` §2.2 and §4.2 rows 32, 33 and 56) are a pan preview of a `Gesture` state of kind Pan; `GestureEnd` (row 19) commits `viewport.pan` with the summed delta once, at finger lift (ADR-0995).

### 4.3 Rotate gesture (withdrawn, DEF-UI-R11-585)

- There is no trackpad rotate gesture. PLAT delivers a pinch (`PinchInput`, a multiplicative delta and a position) and a scroll, and no rotation
  (`platforms/types.md` §5), and the state machine has no rotation event (`state-machines.md` §4.1). A host rotation event is ignored by the
  boundary. Perspective yaw is changed by the orbit drag (G-04), the middle-button orbit and the keyboard orbit (G-25).

### 4.4 Touch thresholds (DEF-UI-R1-525)

- Touch hit areas are at least `TOUCH_HIT_MIN_PT = 32` points in each dimension (`viewport/manipulation.md` §4.2), not
  scaled by the UI scale (ADR-0982).
- Touch drag slop is `TOUCH_DRAG_SLOP_PT = 10` points (`state-machines.md` §2.1). A touch press is a tap if and only if it stays within that slop and
  is released before the long press (`state-machines.md` §2.1, AC-UI-554.2).
- A touch press that holds for `TOUCH_LONG_PRESS_MS = 500` ms without movement is the secondary action of the target,
  detected by `Tick`.

## 5. Gesture registry

Each G-row names one gesture. The ACs of `interactions/requirements.md` and the tests of TEST-UI-629..640 reference these
identifiers. Rows are complete for the viewport; a gesture not listed here has no binding.

| ID | Gesture | Input | Target | Preview | Command |
|---|---|---|---|---|---|
| G-01 | drag manipulation target | primary drag | §1 of manipulation.md | yes | target command on release |
| G-02 | drag on canvas | primary drag | tool | tool-defined | tool command |
| G-03 | zoom wheel | wheel line (`WheelBehaviour::LinePixelPan` or `Zoom`) | view | no | `set_zoom`, `Screen` anchor |
| G-04 | orbit Perspective | primary drag on empty canvas, or middle drag without Shift, in a Perspective view | camera | yes | `set_perspective` on release (G-27) |
| G-05 | zoom wheel precise | Ctrl+wheel in an orthographic view (in Perspective it is G-28) | view | no | `set_zoom` `Set`, `Screen` anchor |
| G-06 | horizontal pan | Shift+wheel | view | no | `pan` |
| G-07 | scroll pan | wheel pixel delta (`WheelBehaviour::LinePixelPan` or `Pan`) | view | summed | `pan` at gesture end |
| G-08 | pan drag | middle drag in an orthographic view; Shift+middle drag in a Perspective view; Space+primary drag in either (§3.2) | view | yes | `pan` on release (orthographic); `set_perspective` with the moved pivot on release (Perspective) |
| G-09 | fit | Ctrl+0 | view | no | `fit` |
| G-10 | actual size | Ctrl+1 | view | no | `set_zoom` `Actual` |
| G-11 | zoom in | Ctrl+= | view | no | `set_zoom` `In`, `ViewCentre` |
| G-12 | zoom out | Ctrl+- | view | no | `set_zoom` `Out`, `ViewCentre` |
| G-13 | perspective toggle | Shift+P | view | no | `set_view` |
| G-14 | isolate selected layers | Shift+Q | layers | no | `isolate` |
| G-15 | pixel probe toggle | Shift+I | view | no | `set_pixel_probe` |
| G-16 | cycle hit candidate forward | Ctrl+. | cursor | no | none (changes the armed candidate) |
| G-17 | cycle hit candidate backward | Ctrl+, | cursor | no | none |
| G-18 | arm or commit keyboard manipulation | Enter | cursor | per §7.2 | target command on second Enter |
| G-19 | keyboard tool click | Enter, Enter | cursor | no | tool click |
| G-20 | cancel | Escape | any | discard | none |
| G-21 | pinch update | pinch in an orthographic view (Perspective: G-35) | view | yes | none until end |
| G-22 | pinch end | pinch end in an orthographic view | view | no | `set_zoom` `Set` quantised (§4.1) |
| G-23 | two-finger pan | touch two-finger drag | view | yes | `pan` at finger lift |
| G-24 | withdrawn (no trackpad rotate, §4.3) | none | — | — | none |
| G-25 | keyboard orbit | Arrow in Perspective with the cursor off (§3.5) | camera | no | `set_perspective` per press |
| G-26 | compare divider | drag divider | compare | yes | `compare_set` on release |
| G-27 | orbit commit | G-04 release | camera | — | `set_perspective` |
| G-28 | dolly | in Perspective: wheel (every `WheelBehaviour`), Ctrl+wheel, or Ctrl+Arrow Up/Down (§3.5) | camera | no | `set_perspective` per notch (`distance *= exp(-0.1 * steps)`; a `Pixel` delta is accumulated by `WHEEL_LINE_PT` as G-31) |
| G-29 | Perspective reset | Ctrl+Shift+0 | camera | no | `reset_perspective` |
| G-30 | line wheel pan | wheel line delta with `WheelBehaviour::Pan` | view | no | `pan` per notch |
| G-31 | pixel wheel zoom | wheel pixel delta with `WheelBehaviour::Zoom` | view | no | `set_zoom` `In` or `Out` per `WHEEL_LINE_PT`, `Screen` anchor |
| G-32 | keyboard pan | Arrow in an orthographic view with the cursor off (§3.5) | view | no | `camera.pan` (`Viewport` target), integer pixels |
| G-33 | canvas cursor toggle | F8 | cursor | no | none (shell focus rule, `keyboard-focus.md` §4.4) |
| G-34 | tool stroke drag | the primary or secondary drag of G-02 in an orthographic view | tool | yes | the tool's stroke command on release (`canvas-drags.md` §2) |
| G-35 | pinch dolly | pinch in a Perspective view | camera | yes | `set_perspective` with `distance = start / product of factors`, clamped, at pinch end (§4.1) |

- G-01 covers every target of `viewport/manipulation.md` §1; the per-target command is the one listed there.
- G-16 and G-17 never issue commands. The keyboard Enter then commits the candidate that is current.

## 6. Key timing

- Auto-repeat for arrow keys is `KEY_REPEAT_MS = 40` (`state-machines.md` §7.4). Auto-repeat of Enter is ignored: the
  second Enter must be a new press (KeyDown with `repeat == false`).
- The tool-arm window of `state-machines.md` §4.2 rows 21, 25 and 52 is `ENTER_TAP_WINDOW_MS = 600`, measured by `Tick` time from the
  first Enter: a second Enter inside it clicks (row 21), a second Enter after it is consumed and issues nothing (row 52), and a `Tick` after it
  drops the arm (row 25). It applies to tool arms only (state-machines §7.2).
- `TOUCH_LONG_PRESS_MS = 500` and `TOOLTIP_DWELL_MS = 500` are measured by `Tick` from `PressInfo.since` and from the
  first `Tick` that saw the hot target. Both are replayable from the command log because they are functions of Tick
  times (DEF-UI-R1-520).

## 7. Test references

- TEST-UI-629 checks that every G-row has its command or no-op as stated.
- TEST-UI-633 checks G-03, G-05 and G-06 with the pointer at a known position: the canvas point under the pointer is the same
  before and after the zoom (anchor preservation, `viewport/state.md` §3.3).
- TEST-UI-634 checks the quantisation of §4.1 on a grid of pinch scales.
- TEST-UI-635 checks the Arrow conditions of §3.5 for the three columns of its table (cursor on; cursor off in an orthographic view; cursor off in a Perspective view).
