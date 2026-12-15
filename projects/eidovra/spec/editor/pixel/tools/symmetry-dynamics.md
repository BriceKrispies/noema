# Symmetry and dynamics

Owner: PXL (Part A). Symmetry mirrors every stroke and outline across the horizontal, vertical, right-diagonal and left-diagonal
axes, alone or combined (ADR-1197). Dynamics map pen pressure and pointer velocity to brush size, brush angle, ink alpha and the
gradient position between the foreground and background colours (ADR-1198). Dynamics are a per-tool session setting
(`ToolSettings.dynamics`, colour.md §3). Symmetry is one session value held in `ToolState` (ADR-0472, §2.5).
Both are copied into the payload of each stroke (`StrokeInput.settings` and `StrokeInput.symmetry`,
stroke-model §2), so the core applies them from the payload alone (INV-PXL-002). [checks: AC-PXL-029.5, AC-PXL-029.6, AC-PXL-028.5, AC-PXL-028.1]

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-028 | Symmetry: axes, copies and cell mirroring |
| Requirement | REQ-PXL-029 | Dynamics: pressure and velocity mapping |
| Requirement | REQ-PXL-870 | Symmetry: diagonal axes and combined copy sets (ADR-1197) |
| Requirement | REQ-PXL-871 | Dynamics: the gradient target (ADR-1198) |
| Requirement | REQ-PXL-1105 | Symmetry: moving the axes by their handles on the canvas (§2.7, ADR-1262) |
| Type | type:SymmetrySettings, type:DynamicsSettings, type:Dynamic, type:DynSource | Defined in §1 and §2 |

## 2. Symmetry (REQ-PXL-028)

### type:SymmetrySettings — Symmetry settings (§2.1)

- **Owner:** PXL

```rust
pub struct SymmetrySettings {
    pub horizontal: bool,        // mirror across a vertical axis (documented as the horizontal toggle, S7)
    pub vertical: bool,          // mirror across a horizontal axis
    pub axis_x2: Option<i32>,    // vertical axis at x = axis_x2 / 2 in raster units; None = canvas centre
    pub axis_y2: Option<i32>,    // horizontal axis at y = axis_y2 / 2; None = canvas centre
    pub right_diagonal: bool,    // mirror across the diagonal through the axis crossing that rises to the right ("/" on screen), §2.2.1
    pub left_diagonal: bool,     // mirror across the diagonal through the axis crossing that falls to the right ("\" on screen), §2.2.1
}
```

The toggle naming follows S7 (the pixel editor's horizontal and vertical toggles). A toggle named `horizontal`
mirrors **left to right**, that is it reflects x, matching the documented control. The two diagonal toggles are
the pixel editor's symmetry modes `right_diagonal` and `left_diagonal` (pixel editor 1.3.11-beta1, "diagonal symmetry"; the four
modes are named in the application's `gui.xml` menu definition, https://github.com/pixel-editor/pixel-editor/blob/main/data/gui.xml,
and the release note is at https://www.pixel-editor.org/release-notes/; the Symmetry documentation page names neither, so the
geometry of §2.2.1 is an Eidovra decision, ADR-1197). The four toggles are independent and may all be on together.

Axis positions are stored doubled so that the axis may sit in the middle of a pixel (S7). `None` means
the centre of the sprite's canvas at the moment the stroke is applied, `canvas.width / 2` or
`canvas.height / 2`. A stored `Some` value is not moved when the canvas is resized; the canvas size is
document state, so the payload stays self-contained because the boundary sends the resolved axis. [checks: AC-PXL-028.6, AC-PXL-028.7]

Resolution rule: the boundary replaces every `None` with the canvas centre before building the payload.
The payload therefore always carries `Some` values in the mirrored axes. A diagonal toggle needs both axes, because the
diagonals pass through the crossing of the two axes (§2.2.1): the boundary resolves both `None` values when `right_diagonal` or
`left_diagonal` is on. Validation: `axis_x2` and
`axis_y2` in `−131,072..=131,072`, else err:tool.setting_out_of_range. [checks: AC-PXL-870.8, AC-PXL-870.9, AC-PXL-870.10]

### 2.2 Copies

For a continuous point `(x, y)` in a stroke (stroke-model §4 step 5):

| Copy | Enabled axes | Image of `(x, y)` |
|---|---|---|
| original | none | `(x, y)` |
| H | horizontal | `(axis_x2 − x, y)` |
| V | vertical | `(x, axis_y2 − y)` |
| HV | both | `(axis_x2 − x, axis_y2 − y)` |

With both diagonal toggles off, copies are generated in the order original, H, V, HV, and only the enabled ones are present, so
the copy set has at most 4 members. With a diagonal toggle on, the copy set is the one of §2.2.1, at most 8 members
(stroke-model §6 states 8). Mirroring is an exact `f64` operation (`−`, `+` and a product by 0.5). [checks: AC-PXL-028.8, AC-PXL-028.9]

#### 2.2.1 Diagonal and combined copies (REQ-PXL-870)

The four toggles are the reflections `H`, `V`, `R` (right diagonal) and `L` (left diagonal) through the crossing `c` of the two
axes. With `a = axis_x2` and `b = axis_y2` (resolved, doubled), `c = (a / 2, b / 2)`. Let `s = (a + b) · 0.5` and
`d = (a − b) · 0.5`, each an exact `f64` value. Raster `y` grows downwards. The eight maps (the symmetries of a square about
`c`) are:

| Element | Is | Image of `(x, y)` |
|---|---|---|
| `Original` | identity | `(x, y)` |
| `ReflectX` | H | `(a − x, y)` |
| `ReflectY` | V | `(x, b − y)` |
| `Turn180` | H then V, or R then L | `(a − x, b − y)` |
| `RightDiagonal` | R, the line through `c` with direction `(1, −1)` ("/") | `(s − y, s − x)` |
| `LeftDiagonal` | L, the line through `c` with direction `(1, 1)` ("\") | `(d + y, x − d)` |
| `TurnCw` | quarter turn about `c`, clockwise on screen (H then R) | `(s − y, x − d)` |
| `TurnCcw` | quarter turn about `c`, counter-clockwise on screen (R then H) | `(d + y, s − x)` |

The copy set of a payload is the group generated by the enabled reflections, so a copy exists for every element that is a
product of enabled reflections. Let `axis_on` hold when `horizontal` or `vertical` is on, and `diag_on` when `right_diagonal` or
`left_diagonal` is on. Then: [checks: AC-PXL-870.11]

| Case | Copies, in this order |
|---|---|
| no toggle on | `Original` |
| `diag_on` is false | `Original`, `ReflectX` if `horizontal`, `ReflectY` if `vertical`, `Turn180` if both (the table of §2.2) |
| `axis_on` is false and `diag_on` is true | `Original`, `Turn180` if both diagonals are on, `RightDiagonal` if `right_diagonal`, `LeftDiagonal` if `left_diagonal` |
| `axis_on` and `diag_on` both true | all eight: `Original`, `ReflectX`, `ReflectY`, `Turn180`, `RightDiagonal`, `LeftDiagonal`, `TurnCw`, `TurnCcw` |
[checks: AC-PXL-028.10, AC-PXL-870.12, AC-PXL-870.13, AC-PXL-870.1]

The last row is the closure of a mixed set: a horizontal or vertical reflection followed by a diagonal one is a quarter turn, and
the quarter turns with the four reflections are the eight elements. Copies are in the table order, so the number of copies is
1, 2, 4 or 8. A mirrored point may fall outside the canvas (a diagonal of a non-square canvas maps part of the canvas outside it);
such a point is clipped by step 9 of the pipeline like any other. [checks: AC-PXL-870.14, AC-PXL-870.1]

### 2.3 Cell mirror

The formula below is the one of the horizontal and vertical copies. A copy of §2.2.1 that is a diagonal or a quarter turn maps the cell with
centre `(i + 0.5, j + 0.5)` to the cell that contains the image of the centre by the table of §2.2.1, `floor` of each coordinate,
computed in `f64`.

`axis_x2` is an integer, so the mirror of the centre `x = i + 0.5` is `axis_x2 − i − 0.5`, which is again a
pixel centre. Its cell is `floor(axis_x2 − i − 0.5) = axis_x2 − i − 1`. With `axis_x2 = W` (the axis at the
centre of a canvas of width `W`) the cell mirror is `W − 1 − i`, so a stroke drawn with symmetry on a
centred axis covers mirror cells exactly (AC-PXL-028.2). Other axis positions use the same integer formula
(AC-PXL-028.3). [checks: AC-PXL-028.3]

### 2.4 Which tools are mirrored

| Tool | Mirrored |
|---|---|
| Pencil, Eraser, Spray, Blur, Jumble, Line, Curve, Rectangle, Ellipse, Contour, Polygon | yes (each sample, stroke-model §4 step 5) |
| FilledRectangle, FilledEllipse | yes (each copy of the shape is a filled shape of `shapes.md` §4; the cell set is fixed by AC-PXL-011.4) |
| Paint Bucket, Gradient | no (ADR-0454; not changed by ADR-1197) |
| Eyedropper, Hand, Zoom, Move | not applicable |
[checks: PC-C2-64, AC-PXL-028.11, AC-PXL-028.12]

The stroke payload carries the symmetry snapshot in `StrokeInput.symmetry`; the core mirrors every stroke whose
`symmetry` has an enabled axis. A bucket or gradient has no symmetry field and ignores it. [checks: AC-PXL-028.13, AC-PXL-028.1]

### 2.5 Scope

Symmetry is one session value, `ToolState.symmetry` (ADR-0472). It is not per tool, not per sprite and not saved in a
document, and changing it is not undoable. It is changed by `cmd:tool.set_symmetry` and read by `qry:tool.state`. A
tool change (`cmd:tool.select`, `cmd:tool.restore`) never changes it (AC-PXL-038.2). "Reset Symmetry to Center" (S7)
is `cmd:tool.set_symmetry` with the `None` value of both axes; the drag of an axis handle on the canvas is the same command with one axis changed (§2.7). The baseline records the scope decision (`baseline.md`
§2.2). [checks: AC-PXL-028.14, AC-PXL-1105.4, AC-PXL-028.15]

### 2.7 Moving the axes by their handles (REQ-PXL-1105)

The Symmetry page (S7) says that, with a symmetry on, the axis is moved by dragging its handle on the canvas and can be placed in the middle of a pixel. The size, position and limits below are read from the pixel editor's source (https://github.com/pixel-editor/pixel-editor, `src/app/ui/editor/standby_state.cpp` for the handles and `moving_symmetry_state.cpp` for the drag, read 2026-12-12) and written in other words; pixel editor stores the axes per document, and Eidovra keeps one session value (§2.5), so the same drag changes the session value.

**Handles.** While at least one of the four toggles is on and the viewport shows the canvas, the viewport draws each axis line that a toggle uses: the vertical line at `x = axis_x2 / 2` when `horizontal` or either diagonal is on, and the horizontal line at `y = axis_y2 / 2` when `vertical` or either diagonal is on (an axis that is `None` is drawn at the canvas centre). Each drawn line has two handles, at its two ends: a square of 10 logical points, centred on the line, inside the viewport (the end of a line that is off screen is pulled to the viewport edge), on the top and bottom ends of the vertical line and the left and right ends of the horizontal line. The lines and handles are a display of the session symmetry (they are not among the extras of `classic-gaps/view.md` §3.3) and are not drawn into any export. [checks: AC-PXL-1105.5, AC-PXL-1105.6, AC-PXL-1105.3]

**Gesture states** (UI boundary; the gesture runs before any tool press, as in pixel editor, and only while no tool gesture is in progress):

| State | Event | Next state | Effect |
|---|---|---|---|
| Idle | pointer over a handle | Idle | the cursor is the horizontal resize cursor over a handle of the vertical line and the vertical resize cursor over a handle of the horizontal line |
| Idle | press Primary on a handle | Moving | capture the pointer; `axis` is the line of the handle; `start2` is the stored axis value (the canvas width, or height, for `None`: `axis_x2 = W`, `axis_y2 = H`); `start_pos` is the raster position of the press along that axis |
| Idle | press Primary elsewhere, or any other button | Idle | not this gesture; the press goes to the tool |
| Moving | pointer move | Moving | `a2 = clamp(floor(2 · (start2 / 2 + (pos − start_pos)) + 0.5), 2, 2 · (D − 1))`, with `D` the canvas width for the vertical line and the height for the horizontal line, `pos` the raster position along the axis; when `a2` differs from the stored axis value, send `cmd:tool.set_symmetry` with that axis `Some(a2)` and the other five fields unchanged; the status bar shows "Left `a2/2` Right `D − a2/2`" (vertical line) or "Top `a2/2` Bottom `D − a2/2`", one decimal |
| Moving | release | Idle | keep the value; no further command |
| Moving | Escape, or a host `Cancel` | Idle | send `cmd:tool.set_symmetry` restoring the axis value of the press (`None` stays `None`); this cancel is an Eidovra addition (pixel editor has none) |
[checks: AC-PXL-1105.7, AC-PXL-1105.8, AC-PXL-1105.9]

The value moves in steps of half a pixel (`a2` is an integer), so the axis can sit in the middle of a pixel (S7), and it stays at least one pixel inside the canvas on both sides: a canvas of width or height 1 has no valid position, and the handles of that axis do not capture a press. The drag is relative: the axis moves by the distance the pointer moved, not to the pointer. Dragging the axis back to the centre stores `Some(D)`, which draws and mirrors the same as `None`; only Reset Symmetry to Center (§2.5) stores `None`. [checks: AC-PXL-1105.10, AC-PXL-028.16, AC-PXL-1105.1]

**History.** The drag issues only `cmd:tool.set_symmetry`, which is session state and not undoable (§2.5): no history entry, no document change, no dirty mark, and Undo does not move the axis back. The toggles are never changed by the drag. [checks: AC-PXL-1105.11]

### 2.6 Rotation of mirrored copies

A mirrored copy of a rotated rectangle or ellipse (`shapes.md` §2) has the rotation that its geometry implies. With
`R` the rotation of the original (`StrokeInput.rotation`):

| Copy | Rotation of the copy |
|---|---|
| original | `R` |
| H (reflection in the vertical axis) | `−R` |
| V (reflection in the horizontal axis) | `−R` |
| HV (point reflection in the axis crossing) | `R` |
| RightDiagonal, LeftDiagonal | `π/2 − R`, then `θ − π` when it exceeds `π` |
| TurnCw, TurnCcw | `R + π/2`, then `θ − π` when it exceeds `π` |
[checks: AC-PXL-870.15, AC-PXL-870.16, AC-PXL-028.4]

Reason: a rectangle or ellipse is symmetric under a rotation by π, so an orientation `θ` is equal to `θ + π`, and a
reflection maps orientation `θ` to `−θ` (mod π). The point reflection of HV keeps orientation. The copy's centre is
the mirrored centre `c`, with the same mirror formulas as the points (§2.2 and §2.2.1). A reflection in a line at angle `φ` maps the orientation
`θ` to `2φ − θ` (mod π): the two diagonals are at `−π/4` and `π/4`, which both give `π/2 − θ` (mod π); a quarter turn adds `π/2` (mod π). The result is kept in `[−π, π]` by
subtracting `π` once when it exceeds `π`, which does not change the orientation.

## 3. Dynamics (REQ-PXL-029)

### type:DynSource — Dynamics source (§3.1)

- **Owner:** PXL

```rust
pub enum DynSource { None, Pressure, Velocity }
```

### type:Dynamic — One dynamics row (§3.1)

- **Owner:** PXL

```rust
pub struct Dynamic {
    pub source: DynSource,
    pub low: f64,     // sensor threshold handle 1 (input units)
    pub high: f64,    // sensor threshold handle 2; low < high
    pub min: f64,     // output when t = 0 (input at or below low)
    pub max: f64,     // output when t = 1 (input at or above high)
}

```

### type:DynamicsSettings — Dynamics of a brush stroke (§3.1)

- **Owner:** PXL

```rust
pub struct DynamicsSettings {
    pub size: Dynamic,     // brush diameter for Round, Square and Line; not for Silhouette or Pattern (see §3.3)
    pub shape: Dynamic,    // brush angle in radians for Square and Line
    pub ink_alpha: Dynamic,// ink alpha scale, 0.0..=1.0 (an Eidovra row; the pixel editor Dynamics menu names size, shape and gradient as the targets, S6)
    pub gradient: Dynamic, // position between the stroke colour and the second colour, 0.0..=1.0 (the pixel editor "Gradient" target, §3.7, ADR-1198)
}
```

Input units: pressure is in `[0.0, 1.0]` (stroke-model `StrokeSample.pressure`). Velocity is in pixels per
millisecond (stroke-model §4 step 4). Velocity handles must lie in `[0.0, 1000.0]`, pressure handles in
`[0.0, 1.0]`. Validation (colour.md §3 rule 6): `low < high`, `min` and `max` in the output range of the
row (size `1.0..=256.0`, shape `0.0..=π`, `ink_alpha` `0.0..=1.0`, `gradient` `0.0..=1.0`), else err:tool.setting_out_of_range. [checks: AC-PXL-029.7, AC-PXL-029.2]

Defaults (§3.4): every row has `source = None`; `source = None` means the row is not dynamic, and its value is the
static setting (diameter, brush angle, alpha 1.0, gradient position 0.0, which is the stroke colour unchanged). [checks: AC-PXL-029.8]

### 3.2 Mapping

For an input `x` of the row's source at a sample:

```text
t = clamp( (x − low) / (high − low), 0, 1 )      // sensor position, f64
out = min + (max − min) · t                       // f64
```

Which input is `x`: `Pressure` → the sample's pressure; `Velocity` → the velocity of §3.5. Mouse input has
pressure 1.0, so a pressure row evaluates at pressure 1.0 with a mouse, and it has no velocity from a single
point. [checks: AC-PXL-029.10, AC-PXL-029.11]

Row outputs:

- size: `d = clamp(round_half_even(out), 1, 256)` (integer diameter). Applied to Round, Square and Line brushes. For
  a Line brush `d` is its length (`brushes.md` §3.3: the segment spans `(d − 1)/2` either side of the centre), so a
  size dynamic changes the Line's length per element. Silhouette and Pattern brushes ignore it (brushes.md §3.6).
- shape: `θ = normalise(out)` by brushes.md §3.4. Applied to Square and Line. Round ignores it.
- ink_alpha: `a = out` (`f64` in `[0, 1]`), then `a8 = round_half_even(a · 255)`, an integer `0..=255`, used as
  the dynamics alpha `a8_dyn`; the `a8` of `ink_apply` (`ink-modes.md` §2) is `ink.effective_a8(a8_dyn, ink_opacity)` (`ink-modes.md` §2.6). With no dynamics `a8_dyn = 255`.
- gradient: `g = out` (`f64` in `[0, 1]`), the position of §3.7; with no dynamic `g = 0.0`.
[checks: AC-PXL-029.12, AC-PXL-029.13, AC-PXL-029.14, AC-PXL-029.1]

### 3.3 Rules

- A dynamic row with `source = None` gives the static value: the settings diameter, the brush angle,
  `a8 = 255` and `g = 0.0`.
- Size and shape of Silhouette and Pattern brushes are fixed by the brush body (brushes.md §3.6).
- Dynamics are evaluated per sample (stroke-model §4 step 4), so a stroke's diameter, angle and alpha change
  along its path.
[checks: AC-PXL-029.9, AC-PXL-029.15, AC-PXL-029.16]

### 3.4 Defaults

Each row: `source = None`. `size`: `low = 0.0, high = 1.0, min = 1.0, max = 1.0`. `shape`:
`low = 0.0, high = 1.0, min = 0.0, max = 0.0`. `ink_alpha`: `low = 0.0, high = 1.0, min = 1.0, max = 1.0`. `gradient`: `low = 0.0, high = 1.0, min = 0.0, max = 1.0`. The
defaults produce the static values of §3.3.

### 3.5 Velocity

For sample `k` with previous sample `k − 1`: `v_k = |p_k − p_{k−1}| / ((t_k − t_{k−1}) / 1000)` in px/ms, with
`t` in microseconds. When `t_k = t_{k−1}`, `v_k = v_{k−1}`; the first sample has `v = 0`. These are the
stroke-model §4 step 4 rules. Velocity is computed on the sample path, not the centre path. [checks: AC-PXL-029.17, AC-PXL-029.18, AC-PXL-029.19]

### 3.6 Dynamics for shapes

Shapes use the rules of §3 along their outlines (`shapes.md` §5). Filled shapes use `a8_dyn = 255` (so `a8 = ink_opacity`, `ink-modes.md` §2.6) and ignore size
dynamics. [checks: AC-PXL-029.20, AC-PXL-029.21]

### 3.7 The gradient target (REQ-PXL-871)

The pixel editor Dynamics page (https://www.pixel-editor.org/docs/dynamics/) lists three targets of a sensor, size, shape and gradient, and
describes only size; the pixel editor's behaviour for a gradient target is reported by its users as a blend between the foreground and the
background colour, and the page is silent on the formula. The rule here is an Eidovra decision (ADR-1198).

A stroke carries two colours, `colour` and `colour_end` (`stroke-model.md` §2): `colour` is the colour the stroke has without the
dynamic (the foreground colour for a primary-button stroke, the background colour for a secondary-button stroke), and `colour_end` is the other one of the
pair, so position 0 is the colour the artist chose with the button and position 1 is the opposite colour. The boundary fills
`colour_end` from `ColorState` in the sprite's mode (`colour.md` §5), as it fills `colour`.

For an element with gradient position `g` (§3.2) the source value `src` of a built-in brush (`stroke-model.md` §4.1) is the colour at `g`, `mix(colour, colour_end, g)`:

| Colour mode | `mix(c0, c1, g)` |
|---|---|
| RGBA | each of the four channels `v = round_half_even(v0 + (v1 − v0) · g)` in `f64`, clamped to `0..=255` (straight alpha, no premultiplication) |
| Grayscale | the value and alpha channels, by the same formula |
| Indexed | `c0` when `g < 0.5`, otherwise `c1` (an index has no intermediate value) |

With `g = 0.0` the colour is `c0` exactly, so a row with `source = None` changes nothing (§3.3). The row applies to the inks that read the stroke colour
(Simple, Alpha Compositing, Lock Alpha and the others of `ink-modes.md` §2 that use `src`); it has no effect on a Silhouette or Pattern body (they read no
`colour`, `stroke-model.md` §4.1), on the Shading ink (it reads no source value), on Eraser, Blur, Jumble and on the paint bucket and gradient tools (which have no stroke
dynamics). Filled shapes ignore it, as they ignore size and alpha dynamics (§3.6). [checks: AC-PXL-871.4, AC-PXL-871.3]

## 4. Invariants

```noema fixture.symmetry
def fixture.sprite_symmetry :: sprite_size -> color_mode -> symmetry_settings -> fixture_sprite.
fixture.sprite_symmetry(Size, Mode, Sym) :=
    F is fixture.sprite(Size, Mode),
    S is fx.next(cmd:tool.set_symmetry(Sym, state(F))),
    FixtureSprite(S, document(F), sprite(F), frame(F), layer(F), layers(F)).
```

#### INV-PXL-010 — Mirror and dynamics use payload values only

- **Statement:** The symmetry and dynamics values used by a stroke are the values in its `ToolSettings` snapshot and its sample data. Changing session settings without changing the payload leaves the output unchanged.
- **Verification:** property

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F0 is fixture.sprite(SpriteSize(32, 32), Rgba()),
               F1 is fixture.sprite_symmetry(SpriteSize(32, 32), Rgba(), SymmetrySettings(true, true, Some(32), Some(32), true, true)),
               P is fx.stroke_input(F0, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
               obs.layer_image(fx.after(fx.stroke(F0, P), state(F0)), F0, layer(F0), 32, 32)
               == obs.layer_image(fx.after(fx.stroke(F1, P), state(F1)), F1, layer(F1), 32, 32)))).
evidence := sampled(1000).
```

## 5. Acceptance criteria

### REQ-PXL-028 — Symmetry

- **Statement:** Symmetry mirrors each stroke and outline by §2 for the tools of §2.4, using the axes of the payload. The diagonal toggles and the combined copy sets are REQ-PXL-870.
- **Priority:** must

#### AC-PXL-028.1 — Copy set

- **Criterion:** For 1,000 random strokes and each of the four symmetry settings (both diagonal toggles off), the number of copies is 1, 2, 2 or 4 (none, one axis, both), and each copy's points equal the §2.2 formulas exactly. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        all(Tg, (bool, bool),
        holds((F is fixture.sprite_symmetry(SpriteSize(32, 32), Rgba(), SymmetrySettings(fst(Tg), snd(Tg), Some(32), Some(32), false, false)),
               P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
               array.len(symmetry.copies(P)) == ( symmetry.setting_of(symmetry(P)) == Both() -> 4 ; symmetry.setting_of(symmetry(P)) == Off() -> 1 ; 2 )
               and array.all(array.range(0, array.len(symmetry.copies(P))),
                   I => points(array.at(symmetry.copies(P), I))
                        == array.map(S => symmetry.mirror_sample(array.at(symmetry.copy_kinds(symmetry(P)), I), symmetry(P), S), points(P))))))).
evidence := sampled(1000).
```

#### AC-PXL-028.2 — Canvas-centre mirror is exact

- **Criterion:** For 1,000 random strokes (both diagonal toggles off) on canvases of random size with the axes at the canvas centre, the mirrored cells equal the cell mirror `W − 1 − i` (and `H − 1 − j`) of the original cells. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, (range(int, 32, 63), array((range(int, 0, 31), range(int, 0, 31)), 2, 16)),
        holds((F is fixture.sprite_symmetry(SpriteSize(fst(T), fst(T)), Rgba(), SymmetrySettings(true, true, Some(fst(T)), Some(fst(T)), false, false)),
               P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), snd(T)),
               array.all(array.range(0, array.len(symmetry.copies(P))),
                   I => array.sort(draw.centre_cells(array.at(symmetry.copies(P), I)))
                        == array.sort(array.map(Cell => ( array.at(symmetry.copy_kinds(symmetry(P)), I) == Horizontal() -> (fst(T) - 1 - draw.cell_x(Cell), draw.cell_y(Cell))
                                                       ; array.at(symmetry.copy_kinds(symmetry(P)), I) == Vertical() -> (draw.cell_x(Cell), fst(T) - 1 - draw.cell_y(Cell))
                                                       ; array.at(symmetry.copy_kinds(symmetry(P)), I) == Both() -> (fst(T) - 1 - draw.cell_x(Cell), fst(T) - 1 - draw.cell_y(Cell))
                                                       ; Cell ),
                                                draw.centre_cells(array.at(symmetry.copies(P), 0)))))))).
evidence := sampled(1000).
```

#### AC-PXL-028.3 — Off-centre axis

- **Criterion:** For 1,000 random axis positions, the mirrored cell of each original cell equals `floor(axis_x2 − (i + 0.5))` for the horizontal copy, and the same for vertical copies. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, (range(int, -4096, 4096), range(int, -4096, 4096)),
        all(I, range(int, 0, 31), all(J, range(int, 0, 31),
        holds(symmetry.mirror_cell(Horizontal(), fst(T), snd(T), (I, J)) == (f64.to_int(f64.floor(f64.of_int(fst(T)) - (f64.of_int(I) + 0.5))), J)
              and symmetry.mirror_cell(Vertical(), fst(T), snd(T), (I, J)) == (I, f64.to_int(f64.floor(f64.of_int(snd(T)) - (f64.of_int(J) + 0.5)))))))).
evidence := sampled(1000).
```

#### AC-PXL-028.4 — Mirrored rotation

- **Criterion:** For 1,000 random rotated rectangles and ellipses (`rotation` in `[−π, π]`, both diagonal toggles off), the rotation of each mirrored copy equals the §2.6 value exactly, and the copy's outline cells equal the outline of the mirrored original computed with that rotation (`shapes.md` §3.3, §3.4). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, (array((range(int, 0, 31), range(int, 0, 31)), 2, 16), range(f64, 0.0 - math.pi, math.pi)),
        all(Tg, (bool, bool),
        holds((F is fixture.sprite_symmetry(SpriteSize(32, 32), Rgba(), SymmetrySettings(fst(Tg), snd(Tg), Some(32), Some(32), false, false)),
               P is fx.with_rotation(fx.stroke_input(F, Rectangle(), Rgba(Rgba8(0, 0, 0, 255)), fst(T)), snd(T)),
               array.all(array.range(0, array.len(symmetry.copies(P))),
                   I => rotation(array.at(symmetry.copies(P), I)) == symmetry.copy_rotation(array.at(symmetry.copy_kinds(symmetry(P)), I), rotation(P))
                        and draw.centre_cells(array.at(symmetry.copies(P), I))
                            == draw.centre_cells(draw.with_points_and_rotation(P, array.map(S => symmetry.mirror_sample(array.at(symmetry.copy_kinds(symmetry(P)), I), symmetry(P), S), points(P)), symmetry.copy_rotation(array.at(symmetry.copy_kinds(symmetry(P)), I), rotation(P))))))))).
evidence := sampled(1000).
```

#### AC-PXL-028.5 — Symmetry is one session value in ToolState

- **Criterion:** The symmetry value is one session value held in ToolState (ADR-0472, section 2.5). Fails when the symmetry value is held anywhere other than ToolState.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, (range(int, -4096, 4096), range(int, -4096, 4096)),
        holds((F is fixture.sprite_symmetry(SpriteSize(32, 32), Rgba(), SymmetrySettings(true, false, Some(fst(T)), Some(snd(T)), false, false)),
               fx.symmetry(state(F)) == SymmetrySettings(true, false, Some(fst(T)), Some(snd(T)), false, false)))).
evidence := sampled(1000).
```

#### AC-PXL-028.6 — An axis of None is the canvas centre at the moment of the stroke

- **Criterion:** For every symmetry setting whose axis is None, the axis means the centre of the sprite's canvas at the moment the stroke is applied: in the doubled form of §2 (`axis_x2`, `axis_y2`) the resolved values are `canvas.width` and `canvas.height`, the lines `x = canvas.width / 2` and `y = canvas.height / 2` (§2.7: "`axis_x2 = W`, `axis_y2 = H`" for `None`; ADR-1645 P3). Fails when the resolved doubled axis differs from the canvas width or height at that moment.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, symmetry_settings, all(W, range(int, 1, 65535),
        holds(axis_x2(S) == None()) => holds(boundary.resolved_axis_x(S, W) == W)))
    & all(S, symmetry_settings, all(H, range(int, 1, 65535),
        holds(axis_y2(S) == None()) => holds(boundary.resolved_axis_y(S, H) == H)))
    & holds(boundary.resolved_axis_x(SymmetrySettings(true, false, None(), None(), false, false), 31) == 31).
evidence := [sampled(1000), sampled(1000), concrete].
```

#### AC-PXL-028.7 — A stored axis value is not moved by a canvas resize

- **Criterion:** When the canvas is resized, a stored Some axis value is not moved. Fails when the stored Some value after the resize differs from the value stored before it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [canvas_with_stored_axis(axis_x(Some(a)), axis_y(Some(b)))].
do := [resize_canvas(new_width, new_height)].
expect := [stored_axis_x == Some(a), stored_axis_y == Some(b)].
```

#### AC-PXL-028.8 — Both diagonal toggles off: copy order

- **Criterion:** With both diagonal toggles off, copies are generated in the order original, H, V, HV, and only the enabled ones are present, so the copy set has at most 4 members. Fails when the copy order differs from original, H, V, HV or when more than 4 copies are present.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, symmetry_settings, holds(symmetry.no_diagonal(S))
        => holds(symmetry.copy_kinds(S) == symmetry.enabled_in_order(S, [Off(), Horizontal(), Vertical(), Both()])
                 and array.len(symmetry.copy_kinds(S)) =< 4)).
evidence := universal.
```

#### AC-PXL-028.9 — Mirroring is an exact f64 operation

- **Criterion:** Mirroring is an exact f64 operation in the doubled form of §2: the mirror of a value X about the doubled axis A2 (the line at A2 / 2) is A2 - X (§2.2: `(axis_x2 − x, y)`; ADR-1645 P3), one subtraction; the midpoint of two values is their sum times 0.5. Fails when the mirror or the midpoint is computed by any other formula.
- **Verification:** numerical
- **Class:** exact

```formal
statement := all(T, (f64, f64), holds((X is fst(T), A2 is snd(T), symmetry.mirror_value(X, A2) == A2 - X)))
    & holds(symmetry.mirror_value(3.5, 31.0) == 27.5 and symmetry.midpoint(3.5, 27.5) == 15.5)
    & all(T2, (f64, f64), holds((X0 is fst(T2), X1 is snd(T2), symmetry.midpoint(X0, X1) == (X0 + X1) * 0.5))).
evidence := [universal, concrete, universal].
```

#### AC-PXL-028.10 — Diagonal toggles off with one axis: copy kinds

- **Criterion:** With diag_on false, the copies are Original, ReflectX if horizontal is enabled, ReflectY if vertical is enabled, and Turn180 if both are enabled. Fails when a copy kind is present that is not stated for the enabled axes or a stated kind is missing.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, symmetry_settings, holds(symmetry.diag_on(S) == false)
        => holds(symmetry.copy_kinds(S) == ( (horizontal(S) and vertical(S)) -> [Off(), Horizontal(), Vertical(), Both()]
                                             ; horizontal(S) -> [Off(), Horizontal()]
                                             ; vertical(S) -> [Off(), Vertical()]
                                             ; [Off()] ))).
evidence := universal.
```

#### AC-PXL-028.11 — Per-tool mirroring

- **Criterion:** Pencil, Eraser, Spray, Blur, Jumble, Line, Curve, Rectangle, Ellipse, Contour and Polygon are mirrored per sample (stroke-model section 4 step 5) when symmetry is set. Fails when one of these tools writes a sample without its mirror copies, or a tool outside this list is mirrored.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(array.any([Pencil(), Eraser(), Spray(), Blur(), Jumble(), Line(), Curve(), Rectangle(), Ellipse(), Contour(), Polygon()], X => X == tool(P))
        == symmetry.mirrored_per_sample(P))).
evidence := universal.
```

#### AC-PXL-028.12 — Paint Bucket and Gradient are not mirrored

- **Criterion:** Paint Bucket and Gradient are not mirrored by symmetry (ADR-0454, not changed by ADR-1197): the fill and gradient results do not change when symmetry is set. Fails when setting symmetry changes the fill or gradient result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Tg, (bool, bool), holds((F0 is fixture.sprite(SpriteSize(32, 32), Rgba()),
        F1 is fixture.sprite_symmetry(SpriteSize(32, 32), Rgba(), SymmetrySettings(fst(Tg), snd(Tg), Some(32), Some(32), true, true)),
        obs.layer_image(fx.after(cmd:draw.fill(fx.fill_input(F0), state(F0)), state(F0)), F0, layer(F0), 32, 32)
        == obs.layer_image(fx.after(cmd:draw.fill(fx.fill_input(F1), state(F1)), state(F1)), F1, layer(F1), 32, 32))))
    & all(Tg, (bool, bool), holds((F0 is fixture.sprite(SpriteSize(32, 32), Rgba()),
        F1 is fixture.sprite_symmetry(SpriteSize(32, 32), Rgba(), SymmetrySettings(fst(Tg), snd(Tg), Some(32), Some(32), true, true)),
        obs.layer_image(fx.after(cmd:draw.gradient(fx.gradient_input(F0), state(F0)), state(F0)), F0, layer(F0), 32, 32)
        == obs.layer_image(fx.after(cmd:draw.gradient(fx.gradient_input(F1), state(F1)), state(F1)), F1, layer(F1), 32, 32)))).
evidence := [exhaustive, exhaustive].
```

#### AC-PXL-028.13 — Paint Bucket and Gradient have no symmetry field

- **Criterion:** A paint bucket or gradient has no symmetry field and ignores symmetry. Fails when the bucket or gradient input carries a symmetry field, or when a symmetry value changes its result.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(type.has_field(fill_input_type(), "symmetry") == false and type.has_field(gradient_input_type(), "symmetry") == false).
evidence := concrete.
```

#### AC-PXL-028.14 — Symmetry is not per tool, per sprite or in a document

- **Criterion:** Symmetry is not per tool, not per sprite and not saved in a document. Fails when the symmetry value is scoped to a tool or a sprite, or is written into a saved document.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(symmetry.per_tool() == false and symmetry.per_sprite() == false and symmetry.saved_in_document() == false).
evidence := concrete.
```

#### AC-PXL-028.15 — A tool change never changes symmetry

- **Criterion:** A tool change, cmd:tool.select or cmd:tool.restore, never changes the symmetry value. Fails when either command changes the symmetry value of the tool state.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, (tool_id, bool), all(Tg, (bool, bool),
        holds((F is fixture.sprite_symmetry(SpriteSize(32, 32), Rgba(), SymmetrySettings(fst(Tg), snd(Tg), Some(32), Some(32), false, false)),
               fx.symmetry(fx.next(cmd:tool.select(fst(T), snd(T), state(F)))) == fx.symmetry(state(F))))))
    & all(Tg, (bool, bool),
        holds((F is fixture.sprite_symmetry(SpriteSize(32, 32), Rgba(), SymmetrySettings(fst(Tg), snd(Tg), Some(32), Some(32), false, false)),
               fx.symmetry(fx.next(cmd:tool.restore(state(F)))) == fx.symmetry(state(F))))).
evidence := [exhaustive, exhaustive].
```

#### AC-PXL-028.16 — Some(D) draws and mirrors as None

- **Criterion:** Dragging an axis back to the centre stores Some(D), which draws and mirrors the same as None. Fails when a stroke with the axis stored as Some(D) gives other changed cells than the same stroke with the axis stored as None.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite_symmetry(SpriteSize(32, 32), Rgba(), SymmetrySettings(true, true, Some(32), Some(32), false, false)),
               P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
               obs.layer_image(fx.after(fx.stroke(F, P), state(F)), F, layer(F), 32, 32)
               == obs.layer_image(fx.after(fx.stroke(F, shape.with_axis_some_centre(P)), state(F)), F, layer(F), 32, 32)))).
evidence := sampled(1000).
```

### REQ-PXL-029 — Dynamics

- **Statement:** Pressure, velocity and the three rows map to size, angle and alpha by §3.2 and §3.3.
- **Priority:** must

#### AC-PXL-029.1 — Mapping formula

- **Criterion:** For 100,000 random `(x, low, high, min, max)` with `low < high`, the mapped output equals §3.2 computed in `f64`, and the integer diameter equals `clamp(round_half_even(out), 1, 256)`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, (f64, dynamic),
        holds(low(snd(T)) < high(snd(T)))
        => (holds(dynamics.output(snd(T), fst(T)) == (min(snd(T)) + (max(snd(T)) - min(snd(T))) * f64.clamp((fst(T) - low(snd(T))) / (high(snd(T)) - low(snd(T))), 0.0, 1.0)))
            & holds(dynamics.diameter(snd(T), fst(T)) == int.clamp(f64.to_int(f64.round_half_even((min(snd(T)) + (max(snd(T)) - min(snd(T))) * f64.clamp((fst(T) - low(snd(T))) / (high(snd(T)) - low(snd(T))), 0.0, 1.0)))), 1, 256)))).
evidence := sampled(100000).
```

#### AC-PXL-029.2 — Validation

- **Criterion:** A row with `low ≥ high`, a pressure handle outside `[0, 1]`, or a velocity handle outside `[0, 1000]` returns err:tool.setting_out_of_range. Zero acceptances in 1,000 random invalid rows.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, dynamic,
        holds(low(R) >= high(R)
              or (source(R) == Pressure() and (low(R) < 0.0 or high(R) > 1.0))
              or (source(R) == Velocity() and (low(R) < 0.0 or high(R) > 1000.0)))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  fx.refused(cmd:tool.set_settings(fx.project(F), fx.with_dynamic(fx.settings(state(F), Pencil()), R), state(F)))
                  == "tool.setting_out_of_range"))).
evidence := sampled(1000).
```

#### AC-PXL-029.4 — Size dynamic on a Line brush

- **Criterion:** For 1,000 random Pencil strokes with the Line brush and a `size` dynamic, each stamped element's mask equals the §3.3 Line mask of that element's own `d` (its length `(d−1)/2` either side of the centre), so the output equals the union of per-element Line masks computed with the element's `d`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(brush.is_line_body(P) and size_dynamic_on(P))
        => holds(array.all(draw.centre_elements(P), E => draw.element_mask(P, E) == brush.line_mask(d(E)))
                 and array.sort(array.dedup(draw.stamp_cells(P)))
                     == array.sort(array.dedup(array.fold(shape.concat_cells, [], array.map(E => brush.line_mask_at(draw.element_centre(E), d(E)), draw.centre_elements(P))))))).
evidence := sampled(1000).
```

#### AC-PXL-029.3 — Static defaults

- **Criterion:** With all rows `source = None`, every sample has diameter equal to the settings diameter, angle equal to the brush angle and `a8 = 255`. Zero exceptions over 1,000 random strokes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(draw.no_dynamics(dynamics(settings(P))))
        => holds(array.all(array.range(0, array.len(points(P))), I => draw.static_at(P, I)))).
evidence := sampled(1000).
```

#### AC-PXL-029.5 — Pressure or velocity rows map to size, angle, alpha or gradient position

- **Criterion:** A dynamics row whose source is pressure or velocity maps to brush size, brush angle, ink alpha or the gradient position between the foreground and background colours (ADR-1198). Fails when such a row maps to any other target.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, dynamics_settings,
        holds(array.all(dynamics.rows_of(S), R => ( array.any([Pressure(), Velocity()], X => X == source(fst(R)))
                                                   => array.any([Size(), Angle(), Alpha(), Gradient()], Y => Y == snd(R)) )))).
evidence := universal.
```

#### AC-PXL-029.6 — Dynamics are a per-tool session setting

- **Criterion:** Dynamics are a per-tool session setting, ToolSettings.dynamics (colour.md section 3): storing the settings of one tool sets the `dynamics` of that tool's entry of `tool_settings` and leaves the entry of every other tool unchanged. Fails when the dynamics value is stored anywhere other than the `ToolSettings.dynamics` of the entry of its tool, or when another tool's entry changes.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, tool_settings, all(T, tool_id,
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               S2 is fx.next(cmd:tool.set_settings(fx.project(F), S, state(F))),
               dynamics(fx.settings(S2, tool(S))) == dynamics(S)
               and (T == tool(S) or obs.tool_settings(S2, T) == obs.tool_settings(state(F), T)))))).
evidence := universal.
```

#### AC-PXL-029.7 — Dynamics row validation

- **Criterion:** A dynamics row is validated by colour.md section 3 rule 6: a row with low >= high, or with min or max outside the output range of the row, returns err:tool.setting_out_of_range. Fails when such a row is accepted or refused with another code.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, (dynamic, dyn_target),
        holds(low(fst(T)) >= high(fst(T)) or min(fst(T)) < dynamic.output_lo(snd(T)) or max(fst(T)) > dynamic.output_hi(snd(T)))
        => holds(validate_row(fst(T), snd(T)) == Err("tool.setting_out_of_range"))).
evidence := universal.
```

#### AC-PXL-029.8 — Source None is the static setting

- **Criterion:** A dynamics row with source None is not dynamic, and its value is the static setting: the diameter, the brush angle, alpha 1.0 and gradient position 0.0. Fails when the value of such a row differs from these static settings.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(draw.no_dynamics(dynamics(settings(P))))
        => holds(array.all(array.range(0, array.len(points(P))), I => draw.diameter_at(P, I) == draw.static_diameter(P)
                                                                   and draw.angle_at(P, I) == draw.static_angle(P)
                                                                   and draw.alpha_at(P, I) == 1.0
                                                                   and draw.gradient_at(P, I) == 0.0))).
evidence := universal.
```

#### AC-PXL-029.9 — Source None gives the static value with a8 255

- **Criterion:** A dynamic row with source None gives the static value: the settings diameter, the brush angle, a8 = 255 and g = 0.0. Fails when the row with source None gives any other value.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(draw.no_dynamics(dynamics(settings(P))))
        => holds(array.all(array.range(0, array.len(points(P))), I => draw.angle_at(P, I) == draw.static_angle(P)
                                                                   and draw.a8_at(P, I) == 255
                                                                   and draw.gradient_at(P, I) == 0.0))).
evidence := universal.
```

#### AC-PXL-029.10 — Mouse input has pressure 1.0

- **Criterion:** Mouse input has pressure 1.0, so a pressure row evaluates at pressure 1.0 with a mouse. Fails when a pressure row evaluated from mouse input uses any other pressure.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 1, 16),
        holds(array.all(fx.mouse_points(Cells), S => pressure(S) == 1.0
                        and draw.row_value(pressure_row(), S) == draw.row_value_at(pressure_row(), 1.0)))).
evidence := sampled(1000).
```

#### AC-PXL-029.11 — Velocity from a single point

- **Criterion:** A velocity row evaluated at a single point has no velocity from a single point. Fails when a single-point stroke yields a defined velocity.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(array.len(points(P)) == 1) => holds(draw.velocity_defined(P, 0) == false)).
evidence := universal.
```

#### AC-PXL-029.12 — Size dynamic ignored by Silhouette and Pattern

- **Criterion:** A size dynamic applied to a Silhouette or Pattern brush is ignored, because the size is fixed by the brush body (brushes.md section 3.6). Fails when a size dynamic changes the output of a Silhouette or Pattern stroke.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds((brush.is_silhouette_or_pattern(P)) and size_dynamic_on(P))
        => holds(draw.stamp_cells(P) == draw.stamp_cells(without_size_dynamic(P)))).
evidence := universal.
```

#### AC-PXL-029.13 — Shape row angle normalisation

- **Criterion:** A shape row gives theta = normalise(out) by brushes.md section 3.4, applied to the Square and Line brushes; the Round brush ignores it. Fails when the Square or Line angle differs from normalise(out), or the Round angle depends on out.
- **Verification:** numerical
- **Class:** exact

```formal
statement := all(O, f64, holds(draw.shape_angle(O, Square()) == brush.normalise_angle(O) and draw.shape_angle(O, Line()) == brush.normalise_angle(O)))
    & all(T, (f64, f64), holds(draw.shape_angle_round(fst(T)) == draw.shape_angle_round(snd(T)))).
evidence := [universal, universal].
```

#### AC-PXL-029.14 — Ink alpha row

- **Criterion:** An ink_alpha row with out in [0, 1] gives a = out and a8 = round_half_even(a · 255), an integer in 0..=255. Fails when a8 differs from round_half_even(out · 255) or is outside 0..=255.
- **Verification:** numerical
- **Class:** exact

```formal
statement := all(O, f64, holds(0.0 =< O and O =< 1.0) => holds(draw.ink_alpha_a8(O) == f64.round_half_even(O * 255.0) and 0 =< draw.ink_alpha_a8(O) and draw.ink_alpha_a8(O) =< 255)).
evidence := universal.
```

#### AC-PXL-029.15 — Silhouette and Pattern size and shape are fixed by the body

- **Criterion:** Size and shape of Silhouette and Pattern brushes are fixed by the brush body (brushes.md section 3.6), so any size or shape dynamic leaves them unchanged. Fails when a size or shape dynamic changes the size or shape of a Silhouette or Pattern stroke.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(brush.is_silhouette_or_pattern(P) and (size_dynamic_on(P) or shape_dynamic_on(P)))
        => holds(draw.stroke_size(P) == draw.stroke_size(without_size_shape_dynamic(P))
                 and draw.stroke_shape(P) == draw.stroke_shape(without_size_shape_dynamic(P)))).
evidence := universal.
```

#### AC-PXL-029.16 — Dynamics evaluated per sample

- **Criterion:** Dynamics are evaluated per sample (stroke-model section 4 step 4): for each sample the diameter, the brush angle and the alpha are the values of the rows at that sample. Fails when a sample's diameter, angle or alpha is not the row value at that sample.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(dynamics_on(settings(P)))
        => holds(array.all(array.range(0, array.len(points(P))), I => draw.diameter_at(P, I) == draw.row_diameter(P, I)
                                                                   and draw.angle_at(P, I) == draw.row_angle(P, I)
                                                                   and draw.alpha_at(P, I) == draw.row_alpha(P, I)))).
evidence := universal.
```

#### AC-PXL-029.17 — Velocity formula

- **Criterion:** For sample k with previous sample k - 1, v_k = |p_k - p_(k-1)| / ((t_k - t_(k-1)) / 1000), in px/ms, with t in microseconds. Fails when a computed velocity differs from this formula.
- **Verification:** numerical
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(array.len(points(P)) >= 2) => holds(array.all(array.range(1, array.len(points(P))), K => draw.velocity_at(P, K) == f64.abs(shape.point_distance(array.at(points(P), K), array.at(points(P), K - 1))) / (f64.of_int(t_us(array.at(points(P), K)) - t_us(array.at(points(P), K - 1))) / 1000.0)))).
evidence := universal.
```

#### AC-PXL-029.18 — Zero time difference keeps the previous velocity

- **Criterion:** When t_k = t_(k-1), v_k = v_(k-1), and the first sample has v = 0. Fails when a zero time difference gives a velocity other than the previous one, or the first sample's velocity is not 0.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(array.len(points(P)) >= 2) => holds(draw.velocity_at(P, 0) == 0.0 and array.all(array.range(1, array.len(points(P))), K => (holds(t_us(array.at(points(P), K)) == t_us(array.at(points(P), K - 1))) => holds(draw.velocity_at(P, K) == draw.velocity_at(P, K - 1)))))).
evidence := universal.
```

#### AC-PXL-029.19 — Velocity is computed on the sample path

- **Criterion:** Velocity is computed on the sample path, not the centre path. Fails when the velocity path is the centre path rather than the sample path.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(array.len(points(P)) >= 2) => holds(draw.velocity_path(P) == draw.sample_path(P))).
evidence := universal.
```

#### AC-PXL-029.20 — Dynamics on shape outlines

- **Criterion:** Shapes use the rules of section 3 along their outlines (shapes.md section 5): the dynamics of an outline are evaluated along the outline path. Fails when a shape outline's dynamics are evaluated along any other path.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(shape.is_outline_tool(P) and dynamics_on(settings(P))) => holds(draw.dynamics_path(P) == shape.outline_path(P))).
evidence := universal.
```

#### AC-PXL-029.21 — Filled shapes under dynamics

- **Criterion:** Filled shapes use a8_dyn = 255, so a8 = ink_opacity, and ignore size dynamics. Fails when a filled shape's a8_dyn is not 255 or its filled cells change under a size dynamic.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input, holds(tool(settings(P)) == FilledRectangle() or tool(settings(P)) == FilledEllipse()) => holds(draw.a8_dyn(P) == 255 and shape.fill_cells(P) == shape.fill_cells(without_size_dynamic(P)))).
evidence := universal.
```

### REQ-PXL-870 — Symmetry: diagonal axes and combined copy sets

- **Statement:** The right-diagonal and left-diagonal toggles mirror each stroke and outline across the diagonals through the axis crossing, and any combination of the four toggles gives the copy set of §2.2.1 (1, 2, 4 or 8 copies in the order of its table), for the tools of §2.4 (ADR-1197).
- **Priority:** must

#### AC-PXL-870.1 — Copy set of every toggle combination

- **Criterion:** For each of the 16 combinations of the four toggles and 1,000 random strokes of each, the copies are exactly the elements of the §2.2.1 table for that combination, in that order (1 copy for none, 2 for one toggle, 4 for the two axes or the two diagonals, 8 when an axis toggle and a diagonal toggle are both on), and each copy's points equal the §2.2.1 formulas exactly. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, (pxl_symmetry_toggles, stroke_input),
        holds(symmetry.toggles_of(symmetry(snd(T))) == fst(T))
        => (holds(array.len(symmetry.copies(snd(T))) == ( symmetry.axis_on(symmetry(snd(T))) and symmetry.diag_on(symmetry(snd(T))) -> 8
                                                          ; (horizontal(symmetry(snd(T))) and vertical(symmetry(snd(T)))) or (right_diagonal(symmetry(snd(T))) and left_diagonal(symmetry(snd(T)))) -> 4
                                                          ; symmetry.axis_on(symmetry(snd(T))) or symmetry.diag_on(symmetry(snd(T))) -> 2
                                                          ; 1 ))
            & holds(array.len(symmetry.copies(snd(T))) == array.len(symmetry.elements(symmetry(snd(T)))))
            & holds(array.all(array.range(0, array.len(symmetry.copies(snd(T)))),
                    I => points(array.at(symmetry.copies(snd(T)), I))
                         == array.map(S => symmetry.element_sample(array.at(symmetry.elements(symmetry(snd(T))), I), symmetry(snd(T)), S), points(snd(T))))))).
evidence := sampled(16000).
```

#### AC-PXL-870.2 — Diagonal cell mirror

- **Criterion:** For 1,000 random cells and random doubled axes (including odd values, so the axes sit in the middle of a pixel), the cell of the `RightDiagonal`, `LeftDiagonal`, `TurnCw` and `TurnCcw` copy of a cell equals the cell that contains the image of the cell centre by the §2.2.1 formulas. On a square canvas of side `W` with both axes at the centre (`axis_x2 = axis_y2 = W`), the `RightDiagonal` cell of `(i, j)` is `(W − 1 − j, W − 1 − i)` and the `LeftDiagonal` cell is `(j, i)`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, (range(int, -4096, 4096), range(int, -4096, 4096)),
        all(I, range(int, 0, 31), all(J, range(int, 0, 31),
        holds(symmetry.element_cell(RightDiagonal(), SymmetrySettings(false, false, Some(fst(T)), Some(snd(T)), true, true), (I, J))
              == (f64.to_int(f64.floor((f64.of_int(fst(T) + snd(T)) * 0.5) - (f64.of_int(J) + 0.5))),
                  f64.to_int(f64.floor((f64.of_int(fst(T) + snd(T)) * 0.5) - (f64.of_int(I) + 0.5))))
              and symmetry.element_cell(LeftDiagonal(), SymmetrySettings(false, false, Some(fst(T)), Some(snd(T)), true, true), (I, J))
              == (f64.to_int(f64.floor((f64.of_int(fst(T) - snd(T)) * 0.5) + (f64.of_int(J) + 0.5))),
                  f64.to_int(f64.floor((f64.of_int(I) + 0.5) - (f64.of_int(fst(T) - snd(T)) * 0.5))))))))
    & all(W, range(int, 1, 31), all(I, range(int, 0, 31), all(J, range(int, 0, 31),
        holds(I < W and J < W)
        => holds(symmetry.element_cell(RightDiagonal(), symmetry.centred_square(W), (I, J)) == (W - 1 - J, W - 1 - I)
                 and symmetry.element_cell(LeftDiagonal(), symmetry.centred_square(W), (I, J)) == (J, I))))).
evidence := [sampled(1000), sampled(1000)].
```

#### AC-PXL-870.3 — The copy set is closed

- **Criterion:** For 1,000 random points whose coordinates are multiples of 0.5 in `[−1024, 1024]`, random doubled axes in `[−4096, 4096]` and each of the 16 toggle combinations, applying any copy of the set and then any copy of the set gives a point that equals the image by some copy of the set (the set is closed under composition, so no copy is missing), and every copy has an inverse in the set. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, (range(f64, -1024.0, 1024.0), range(f64, -1024.0, 1024.0)),
        all(AX, one_of(int, [-4096, 4096]), all(AY, one_of(int, [-4096, 4096]),
        all(H, bool, all(V, bool, all(RD, bool, all(LD, bool,
        holds(array.all(symmetry.elements(SymmetrySettings(H, V, Some(AX), Some(AY), RD, LD)),
                E1 => array.all(symmetry.elements(SymmetrySettings(H, V, Some(AX), Some(AY), RD, LD)),
                        E2 => array.any(symmetry.elements(SymmetrySettings(H, V, Some(AX), Some(AY), RD, LD)),
                                E3 => symmetry.element_point(E2, SymmetrySettings(H, V, Some(AX), Some(AY), RD, LD), fst(symmetry.element_point(E1, SymmetrySettings(H, V, Some(AX), Some(AY), RD, LD), fst(P), snd(P))), snd(symmetry.element_point(E1, SymmetrySettings(H, V, Some(AX), Some(AY), RD, LD), fst(P), snd(P))))
                                      == symmetry.element_point(E3, SymmetrySettings(H, V, Some(AX), Some(AY), RD, LD), fst(P), snd(P))))))))))))).
evidence := sampled(200).
```

#### AC-PXL-870.4 — Both diagonals off equals the horizontal and vertical set

- **Criterion:** For 1,000 random strokes with both diagonal toggles off, the copies of §2.2.1 are the copies of §2.2 (the same strokes in the same order), so every stroke of a session that never enables a diagonal is unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(symmetry.no_diagonal(symmetry(P)) and symmetry.axes_resolved(symmetry(P)))
        => holds(symmetry.copies(P) == array.map(symmetry.copy_of(P), symmetry.copy_kinds(symmetry(P))))).
evidence := sampled(1000).
```

#### AC-PXL-870.5 — Rotation of a diagonal copy

- **Criterion:** For 1,000 random rotated rectangles and ellipses (`rotation` in `[−π, π]`) and each combination with a diagonal toggle on, the rotation of each copy equals the §2.6 value, lies in `[−π, π]`, and is equal to the exact orientation of the mirrored shape modulo `π`, so the copy's outline cells equal the outline of the mirrored original computed with that rotation. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(symmetry.diag_on(symmetry(P)) and symmetry.axes_resolved(symmetry(P)))
        => holds(array.all(array.range(0, array.len(symmetry.copies(P))),
                I => rotation(array.at(symmetry.copies(P), I)) == symmetry.element_rotation(array.at(symmetry.elements(symmetry(P)), I), rotation(P))
                     and rotation(array.at(symmetry.copies(P), I)) >= 0.0 - math.pi
                     and rotation(array.at(symmetry.copies(P), I)) =< math.pi
                     and draw.centre_cells(array.at(symmetry.copies(P), I))
                         == draw.centre_cells(draw.with_points_and_rotation(P, array.map(S => symmetry.element_sample(array.at(symmetry.elements(symmetry(P)), I), symmetry(P), S), points(P)), symmetry.element_rotation(array.at(symmetry.elements(symmetry(P)), I), rotation(P))))))).
evidence := sampled(1000).
```

#### AC-PXL-870.6 — Diagonal axes are resolved and bounded

- **Criterion:** A stroke payload with `right_diagonal` or `left_diagonal` on and `axis_x2` or `axis_y2` equal to `None` returns err:draw.invalid_settings (the diagonals need both axes) with no state change, in 500 of 500 random payloads; `cmd:tool.set_symmetry` with either diagonal on and an axis outside `−131,072..=131,072` returns err:tool.setting_out_of_range, and with both axes `None` stores the value unchanged (the boundary resolves them). Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite_symmetry(SpriteSize(32, 32), Rgba(), SymmetrySettings(false, false, None(), None(), true, false)),
               P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
               fx.refused(fx.stroke(F, P)) == "draw.invalid_settings")))
    & all(V, range(int, -200000, 200000),
        holds(V > limit.symmetry_axis_max or V < 0 - limit.symmetry_axis_max)
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  fx.refused(cmd:tool.set_symmetry(SymmetrySettings(false, false, Some(V), Some(V), true, true), state(F)))
                  == "tool.setting_out_of_range")))
    & all(V, range(int, -200000, 200000),
        holds(V =< limit.symmetry_axis_max and V >= 0 - limit.symmetry_axis_max)
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  fx.refused(cmd:tool.set_symmetry(SymmetrySettings(false, false, Some(V), Some(V), true, true), state(F))) == ""))).
evidence := [sampled(500), sampled(1000), sampled(1000)].
```

#### AC-PXL-870.7 — Symmetry toggles in the interface

- **Criterion:** The tool options panel (`ui:panel.tool_options`) and the pixel-edit tool-options bar show four toggles (horizontal, vertical, right diagonal, left diagonal) and the Reset Symmetry to Center control. Clicking a toggle issues one `cmd:tool.set_symmetry` that changes only that toggle; Reset Symmetry to Center issues one `cmd:tool.set_symmetry` that sets both axes to `None` and leaves the four toggles unchanged; no click issues any other command. Zero differences in 100 of 100 click sequences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(100, "click sequences over the four toggles and the reset control"), "panel ui:panel.tool_options", "workspace pixel-edit tool-options bar"].
do := [click("horizontal toggle of the symmetry row"), click("vertical toggle of the symmetry row"), click("right diagonal toggle of the symmetry row"), click("left diagonal toggle of the symmetry row"), click("Reset Symmetry to Center control of the symmetry row")].
expect := [commands_per_click == 1, command_of_each_click == "cmd:tool.set_symmetry", toggles_changed_per_toggle_click == 1, axes_after_reset == None(), toggles_changed_by_reset == 0].
```

#### AC-PXL-870.8 — Boundary resolves None axes before the payload

- **Criterion:** The boundary replaces every None axis with the canvas centre before building the payload, and a stored Some value is sent unchanged. Fails when a payload carries an axis of None, or a stored Some value is changed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [canvas_with_axes(axis_x2(None()), axis_y2(None())), canvas_with_axes(axis_x2(Some(40)), axis_y2(Some(30)))].
do := [draw_stroke(boundary_payload), draw_stroke(boundary_payload)].
expect := [at(1, payload_axis_x2) == canvas_width, at(1, payload_axis_y2) == canvas_height, at(1, stored_axis_x2) == None(), at(1, stored_axis_y2) == None(), at(2, payload_axis_x2) == 40, at(2, payload_axis_y2) == 30].
```

#### AC-PXL-870.9 — Diagonal toggles resolve both None axes

- **Criterion:** When right_diagonal or left_diagonal is on, the boundary resolves both None axes to the canvas centre. Fails when either axis stays None or resolves to a value other than the canvas centre.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, symmetry_settings,
        all(W, one_of(int, [1, 2, 31, 64, 511]), all(H, one_of(int, [1, 2, 31, 64, 511]),
        holds((right_diagonal(S) or left_diagonal(S)) and axis_x2(S) == None() and axis_y2(S) == None())
        => holds(boundary.resolved_axis_x(S, W) == W and boundary.resolved_axis_y(S, H) == H)))).
evidence := universal.
```

#### AC-PXL-870.10 — Axis range bound

- **Criterion:** axis_x2 and axis_y2 must lie in -131,072..=131,072, else err:tool.setting_out_of_range. Fails when a value in that range is refused or a value outside it is accepted.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(V, i32, holds(-131072 =< V and V =< 131072) => holds(symmetry.validate_axis(V) == Ok(V))) & all(V, i32, holds(V < -131072 or V > 131072) => holds(symmetry.validate_axis(V) == Err("tool.setting_out_of_range"))).
evidence := [universal, universal].
```

#### AC-PXL-870.11 — Copy set is the group generated by the enabled reflections

- **Criterion:** The copy set of a payload is the group generated by the enabled reflections, so a copy exists for every product of enabled reflections. Fails when a product of enabled reflections has no copy, or a copy is not such a product.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, symmetry_settings, holds(symmetry.copy_set(S) == symmetry.group_generated(symmetry.enabled_reflections(S)))).
evidence := universal.
```

#### AC-PXL-870.12 — Axis off, diagonals on: copy kinds

- **Criterion:** With axis_on false and diag_on true, the copies are Original, Turn180 if both diagonals are on, RightDiagonal if right_diagonal, and LeftDiagonal if left_diagonal, in that order. Fails when a copy kind is missing, extra, or out of this order.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, symmetry_settings, holds(symmetry.axis_on(S) == false and symmetry.diag_on(S) == true)
        => holds(symmetry.elements(S) == ( (right_diagonal(S) and left_diagonal(S)) -> [Original(), Turn180(), RightDiagonal(), LeftDiagonal()]
                                           ; right_diagonal(S) -> [Original(), RightDiagonal()]
                                           ; left_diagonal(S) -> [Original(), LeftDiagonal()]
                                           ; [Original()] ))).
evidence := universal.
```

#### AC-PXL-870.13 — All eight copies in order

- **Criterion:** With axis_on and diag_on both true, all eight copies appear in the order Original, ReflectX, ReflectY, Turn180, RightDiagonal, LeftDiagonal, TurnCw, TurnCcw. Fails when the copy kinds differ from this list in content or order.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, symmetry_settings, holds(symmetry.axis_on(S) == true and symmetry.diag_on(S) == true)
        => holds(symmetry.elements(S) == [Original(), ReflectX(), ReflectY(), Turn180(), RightDiagonal(), LeftDiagonal(), TurnCw(), TurnCcw()])).
evidence := universal.
```

#### AC-PXL-870.14 — Mixed closure is a quarter turn

- **Criterion:** A horizontal or vertical reflection followed by a diagonal one is a quarter turn, and the quarter turns with the four reflections are the eight elements of the closure. Fails when a mixed composition is not a quarter turn, or the closure does not have eight elements.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(E, one_of(pxl_symmetry_element, [ReflectX(), ReflectY()]),
        all(D, one_of(pxl_symmetry_element, [RightDiagonal(), LeftDiagonal()]),
            holds(symmetry.is_quarter_turn(symmetry.compose(E, D)))))
    & holds(array.len(symmetry.elements(SymmetrySettings(true, true, Some(0), Some(0), true, true))) == 8).
evidence := [exhaustive, concrete].
```

#### AC-PXL-870.15 — Diagonal copy rotation

- **Criterion:** The rotation of a RightDiagonal or LeftDiagonal copy is pi/2 - R, and when that exceeds pi it is then reduced by pi, theta - pi. Fails when the rotation of such a copy differs from this formula.
- **Verification:** numerical
- **Class:** exact

```formal
statement := all(R, f64,
        holds(symmetry.element_rotation(RightDiagonal(), R) == ((math.pi / 2.0 - R) > math.pi -> (math.pi / 2.0 - R) - math.pi ; math.pi / 2.0 - R))
        & holds(symmetry.element_rotation(LeftDiagonal(), R) == ((math.pi / 2.0 - R) > math.pi -> (math.pi / 2.0 - R) - math.pi ; math.pi / 2.0 - R))).
evidence := universal.
```

#### AC-PXL-870.16 — Turn copy rotation

- **Criterion:** The rotation of a TurnCw or TurnCcw copy is R + pi/2, and when that exceeds pi it is then reduced by pi, theta - pi. Fails when the rotation of such a copy differs from this formula.
- **Verification:** numerical
- **Class:** exact

```formal
statement := all(R, f64,
        holds(symmetry.element_rotation(TurnCw(), R) == ((R + math.pi / 2.0) > math.pi -> (R + math.pi / 2.0) - math.pi ; R + math.pi / 2.0))
        & holds(symmetry.element_rotation(TurnCcw(), R) == ((R + math.pi / 2.0) > math.pi -> (R + math.pi / 2.0) - math.pi ; R + math.pi / 2.0))).
evidence := universal.
```

### REQ-PXL-871 — Dynamics: the gradient target

- **Statement:** The `gradient` row of `DynamicsSettings` maps pressure or velocity to a position `g` in `[0, 1]` between `colour` and `colour_end` by §3.2, and the source value of a built-in brush is `mix(colour, colour_end, g)` of §3.7 (ADR-1198).
- **Priority:** must

#### AC-PXL-871.1 — Mapping and mixing

- **Criterion:** For 100,000 random `(x, low, high, min, max)` with `low < high` and `min`, `max` in `[0, 1]`, the gradient position equals §3.2 computed in `f64`; for 10,000 random colour pairs of each of the three colour modes and positions in `[0, 1]`, `mix` equals the §3.7 table, equals `c0` at `g = 0.0` and `c1` at `g = 1.0` for RGBA and Grayscale, and for an Indexed pair equals `c0` below 0.5 and `c1` from 0.5. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, (f64, dynamic),
        holds(low(snd(T)) < high(snd(T)) and source(snd(T)) == Pressure() and 0.0 =< min(snd(T)) and min(snd(T)) =< 1.0 and 0.0 =< max(snd(T)) and max(snd(T)) =< 1.0)
        => holds(dynamics.output(snd(T), fst(T)) == (min(snd(T)) + (max(snd(T)) - min(snd(T))) * f64.clamp((fst(T) - low(snd(T))) / (high(snd(T)) - low(snd(T))), 0.0, 1.0))))
    & all(Q, (pixel_value, (pixel_value, f64)),
        holds(pixel_value.same_mode(fst(Q), fst(snd(Q))) and 0.0 =< snd(snd(Q)) and snd(snd(Q)) =< 1.0)
        => (holds(dynamics.mix(fst(Q), fst(snd(Q)), snd(snd(Q))) == dynamics.mix_by_table(fst(Q), fst(snd(Q)), snd(snd(Q))) and dynamics.mix(fst(Q), fst(snd(Q)), 0.0) == fst(Q))
            & (holds(\+ dynamics.is_indexed(fst(Q))) => holds(dynamics.mix(fst(Q), fst(snd(Q)), 1.0) == fst(snd(Q))))
            & (holds(dynamics.is_indexed(fst(Q))) => holds(dynamics.mix(fst(Q), fst(snd(Q)), snd(snd(Q))) == ( snd(snd(Q)) < 0.5 -> fst(Q) ; fst(snd(Q)) ))))).
evidence := [sampled(100000), sampled(10000)].
```

#### AC-PXL-871.2 — The gradient dynamic changes only the source colour

- **Criterion:** For 1,000 random Pencil, Line and Rectangle strokes with a built-in brush and a gradient row with a source, every element is stamped with the source value `mix(colour, colour_end, g)` of its own sample; with `source = None` the output equals the output of a payload without the row (colour `colour` everywhere); and a Silhouette or Pattern body, the Shading ink, the Eraser, Blur and Jumble produce the same pixels with and without the row. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(draw.gradient_row_on(P) and draw.uses_stroke_colour(P))
        => holds(array.all(draw.centre_elements(P), E => draw.element_source(P, E) == dynamics.mix(colour(P), colour_end(P), draw.element_gradient(P, E)))))
    & all(P, stroke_input,
        holds((\+ draw.gradient_row_on(P)) or (\+ draw.uses_stroke_colour(P)))
        => holds(draw.applied_pixels(P) == draw.applied_pixels(draw.without_gradient_row(P)))).
evidence := [sampled(1000), sampled(1000)].
```

#### AC-PXL-871.3 — Validation and defaults

- **Criterion:** A gradient row with `low ≥ high`, a handle outside the range of its source, or `min` or `max` outside `[0.0, 1.0]` returns err:tool.setting_out_of_range from `cmd:tool.set_settings`, zero acceptances in 1,000 random invalid rows; the default row is `source = None, low = 0.0, high = 1.0, min = 0.0, max = 1.0`, and a default settings value stamps the stroke colour unchanged. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, dynamic,
        holds(dynamic_invalid(R, 0.0, 1.0, 0.0))
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  fx.refused(cmd:tool.set_settings(fx.project(F), fx.with_dynamic(fx.settings(state(F), Pencil()), R), state(F)))
                  == "tool.setting_out_of_range")))
    & holds(gradient(dynamics(tool_settings.default(Pencil()))) == Dynamic(None(), 0.0, 1.0, 0.0, 1.0)).
evidence := [sampled(1000), concrete].
```

#### AC-PXL-871.4 — Gradient row has no effect on bodies that read no colour

- **Criterion:** A gradient row has no effect on a Silhouette or Pattern body (they read no colour, stroke-model section 4.1), on the Shading ink (it reads no source value), on Eraser, Blur, Jumble, on the paint bucket and gradient tools, and on filled shapes. Fails when setting the gradient row changes the result for any of these.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, stroke_input,
        holds(array.any([Eraser(), Blur(), Jumble(), FilledRectangle(), FilledEllipse()], X => X == tool(P))
              or brush.is_silhouette_or_pattern(P)
              or ink(settings(P)) == Shading())
        => holds(draw.stamp_cells(P) == draw.stamp_cells(with_gradient_row(P))))
    & all(F, fill_input, holds(draw.fill_result(with_gradient_row(F)) == draw.fill_result(F)))
    & all(G, gradient_input, holds(draw.gradient_result(with_gradient_row(G)) == draw.gradient_result(G))).
evidence := [universal, universal, universal].
```

### REQ-PXL-1105 — Symmetry axis handles

- **Statement:** The viewport draws the axis lines and their handles by the rule of §2.7, a drag of a handle moves its axis in half-pixel steps within `2..=2·(D − 1)` through `cmd:tool.set_symmetry` only, and the drag adds nothing to the history.
- **Priority:** must

#### AC-PXL-1105.1 — Axis value of a drag

- **Criterion:** For 20,000 random drags (canvas sizes 2 to 512 on each axis, a start axis of `None` or any valid value, pointer deltas of −1,000 to 1,000 in steps of 0.01, both lines), the axis value after every move equals `clamp(floor(2 · (start2 / 2 + delta) + 0.5), 2, 2 · (D − 1))`, is an integer, and never leaves `2..=2·(D − 1)`; the value after release equals the value after the last move; the other axis and the four toggles are unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, (range(int, 2, 512), range(f64, -1000.0, 1000.0)),
        all(S2, one_of(int, [2, 64, 512, 1023]),
        holds(drag.axis_after_move(S2, fst(P), snd(P))
              == int.clamp(f64.floor_to_i(2.0 * (f64.of_int(S2) / 2.0 + snd(P)) + 0.5), 2, 2 * (fst(P) - 1))))).
evidence := sampled(20000).
```

#### AC-PXL-1105.2 — Commands and history

- **Criterion:** In 1,000 generated drags the commands issued are only `cmd:tool.set_symmetry`, one for each move that changes the value, and none for a move that does not; the history length and the document hash are unchanged; Escape restores the value of the press; a press with a button other than Primary, or away from a handle, starts no drag and reaches the tool. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(1000, "drags of the handles of both axes over generated symmetry settings"), "panel ui:panel.viewport"].
do := [press("a handle of the symmetry axis"), drag("the pointer along the axis"), release("the pointer"), press("Escape during a drag")].
expect := [commands_issued == only("cmd:tool.set_symmetry"), commands_per_changed_move == 1, commands_per_unchanged_move == 0, history_length_changed == false, document_hash_changed == false, escape_restores_press_value == true, non_primary_press_starts_drag == false, off_handle_press_reaches_tool == true].
```

#### AC-PXL-1105.3 — Handles shown

- **Criterion:** For the 16 combinations of the four toggles and 100 generated viewports, a vertical line with two handles is drawn exactly when `horizontal`, `right_diagonal` or `left_diagonal` is on, a horizontal line with two handles exactly when `vertical`, `right_diagonal` or `left_diagonal` is on, none when all are off; each handle is a 10 point square centred on its line end, inside the viewport; a line at `None` is drawn at the canvas centre. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(TG, pxl_symmetry_toggles, all(V, one_of(int, [1, 64, 512]),
        holds(symmetry.handles(TG, V) == symmetry.reference_handles(TG, V)))).
evidence := exhaustive.
```

#### AC-PXL-1105.4 — Changing symmetry is not undoable

- **Criterion:** Changing the symmetry value by cmd:tool.set_symmetry is not undoable and creates no history entry. Fails when a set_symmetry command creates an undo step.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Tg, (bool, (bool, (bool, bool))),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               history.length(fx.next(cmd:tool.set_symmetry(SymmetrySettings(fst(Tg), fst(snd(Tg)), Some(32), Some(32), fst(snd(snd(Tg))), snd(snd(snd(Tg)))), state(F))))
               == history.length(state(F))))).
evidence := exhaustive.
```

#### AC-PXL-1105.5 — Axis lines and handles: size, position and off-screen pull

- **Criterion:** Each axis line has two handles, each a 10-point square centred on the line end and inside the viewport; an end of a line that is off screen is pulled to the viewport edge. Fails when a handle is not a 10-point square centred on its line end, a handle is outside the viewport, or an off-screen end is not at the viewport edge.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("symmetry-axis-off-screen", axis_end_off_screen)].
do := [show_symmetry_axes()].
expect := [handles_per_line == 2, handle_size == 10, handle_centred_on_line_end == true, handle_inside_viewport == true, off_screen_end_at_viewport_edge == true].
```

#### AC-PXL-1105.6 — Axis lines are not drawn into any export

- **Criterion:** When any export is made, the symmetry axis lines and their handles are not drawn into it. Fails when an export contains an axis line or a handle.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("sprite-with-symmetry-axes", axes_shown)].
do := [export_sprite(any_format)].
expect := [export_contains_axis_line == false, export_contains_handle == false].
```

#### AC-PXL-1105.7 — Handle cursor shapes

- **Criterion:** Over a handle of the vertical line the cursor is the horizontal resize cursor, and over a handle of the horizontal line it is the vertical resize cursor, in Idle. Fails when either cursor shape is different.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("symmetry-axes-shown", axes_shown), state(Idle())].
do := [hover(handle_of(vertical_line)), hover(handle_of(horizontal_line))].
expect := [cursor_at(1) == HorizontalResize(), cursor_at(2) == VerticalResize()].
```

#### AC-PXL-1105.8 — Moving status bar text

- **Criterion:** While a drag is in progress, the status bar shows Left a2/2 Right D - a2/2 for the vertical line, or Top a2/2 Bottom D - a2/2 for the horizontal line, to one decimal. Fails when the shown text differs from these values to one decimal.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("symmetry-axis-drag", vertical_line, canvas_width(D))].
do := [drag_handle(vertical_line, to(a2))].
expect := [status_bar_text == format_left_right(a2 / 2, D - a2 / 2, 1), status_bar_text_is_moving == true].
```

#### AC-PXL-1105.9 — Release keeps the value and sends no further command

- **Criterion:** When the pointer is released while Moving, the value is kept, the state returns to Idle, and no further command is sent. Fails when the value after release differs from the dragged value, the state is not Idle, or a command is sent after release.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("symmetry-axis-moving", state(Moving()), dragged_value(v))].
do := [release_pointer()].
expect := [stored_axis == v, handle_state == Idle(), commands_sent_after_release == 0].
```

#### AC-PXL-1105.10 — A canvas of width or height 1 has no valid axis position

- **Criterion:** On a canvas of width or height 1 there is no valid position, and the handles of that axis do not capture a press. Fails when a press on such a handle is captured or a valid position is offered.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("symmetry-canvas-width-1", canvas_width(1)), fixture("symmetry-canvas-height-1", canvas_height(1))].
do := [press(handle_of(vertical_line)), press(handle_of(horizontal_line))].
expect := [at(1, handle_captures_press) == false, at(1, valid_axis_positions) == 0, at(2, handle_captures_press) == false, at(2, valid_axis_positions) == 0].
```

#### AC-PXL-1105.11 — An axis drag issues only set_symmetry and is not undoable

- **Criterion:** An axis drag issues only cmd:tool.set_symmetry: no history entry is made, the document is unchanged, the document is not dirty, and Undo does not move the axis back. Fails when the drag makes a history entry, changes the document hash, marks the document dirty, or Undo moves the axis.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("sprite-with-history", history_length(n)), fixture("symmetry-axis", axis_x(Some(a)))].
do := [drag_axis(to(b)), undo()].
expect := [commands_sent == [cmd:tool.set_symmetry], history_length == n, document_hash_after == document_hash_before, document_dirty == false, axis_x_after_undo == b].
```

#### AC-PXL-1105.12 — Press on a handle starts the axis move

- **Criterion:** In Idle, a Primary press on a handle of the vertical axis line moves the state to Moving, captures the pointer, and stores `axis` as the vertical line, `start2` as 64 (the canvas width, for an axis of `None`) and `start_pos` as 20, the raster position of the press along that axis; for a stored axis value of `Some(40)` (`axis_x2 = 40`), `start2` is 40. Fails when the state after the press is not Moving, the pointer is not captured, or any of the three stored values differs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("RGBA sprite 64 x 32, symmetry horizontal on, vertical axis None, state Idle, ui:panel.viewport shown"), fixture("RGBA sprite 64 x 32, symmetry horizontal on, vertical axis Some(40) (axis_x2 = 40), state Idle, ui:panel.viewport shown")].
do := [pointer_press(handle("vertical", raster_x(20))), pointer_press(handle("vertical", raster_x(20)))].
expect := [at(1, state) == "Moving", at(1, pointer_captured) == true, at(1, axis) == "vertical", at(1, start2) == 64, at(1, start_pos) == 20, at(2, state) == "Moving", at(2, pointer_captured) == true, at(2, axis) == "vertical", at(2, start2) == 40, at(2, start_pos) == 20].
```

## 6. Testing requirements

### TEST-PXL-056 — Verification of AC-PXL-028.1

- **Verifies:** AC-PXL-028.1
- **Method:** exhaustive table test over symmetry settings.

### TEST-PXL-057 — Verification of AC-PXL-028.2

- **Verifies:** AC-PXL-028.2
- **Method:** property test.

### TEST-PXL-058 — Verification of AC-PXL-028.3, AC-PXL-028.4, INV-PXL-010

- **Verifies:** AC-PXL-028.3, AC-PXL-028.4, INV-PXL-010, AC-PXL-028.5, AC-PXL-028.6, AC-PXL-028.8, AC-PXL-028.9, AC-PXL-028.10, AC-PXL-028.11, AC-PXL-028.12, AC-PXL-028.13, AC-PXL-028.14, AC-PXL-028.15, AC-PXL-028.16
- **Method:** property test.

### TEST-PXL-059 — Verification of AC-PXL-029.1

- **Verifies:** AC-PXL-029.1
- **Method:** property test.

### TEST-PXL-060 — Verification of AC-PXL-029.2

- **Verifies:** AC-PXL-029.2
- **Method:** unit tests.

### TEST-PXL-870 — Verification of AC-PXL-870.1 to AC-PXL-870.7

- **Verifies:** AC-PXL-870.1, AC-PXL-870.2, AC-PXL-870.3, AC-PXL-870.4, AC-PXL-870.5, AC-PXL-870.6, AC-PXL-870.7, AC-PXL-870.9, AC-PXL-870.10, AC-PXL-870.11, AC-PXL-870.12, AC-PXL-870.13, AC-PXL-870.14, AC-PXL-870.15, AC-PXL-870.16
- **Method:** property tests over the 16 toggle combinations (copy set, order, points, cells, closure, equality with §2.2 when the diagonals are off, rotations), unit tests of the axis rules, and a UI interaction test over the four toggles and the reset control, checking the commands issued.

### TEST-PXL-871 — Verification of AC-PXL-871.1, AC-PXL-871.2, AC-PXL-871.3

- **Verifies:** AC-PXL-871.1, AC-PXL-871.2, AC-PXL-871.3, AC-PXL-871.4
- **Method:** property tests of the mapping, the colour mix of the three colour modes and the stamped source value; unit tests of validation and defaults.

### TEST-PXL-1105 — Verification of AC-PXL-1105.1, AC-PXL-1105.2, AC-PXL-1105.3

- **Verifies:** AC-PXL-1105.1, AC-PXL-1105.2, AC-PXL-1105.3, AC-PXL-1105.4, AC-PXL-1105.12
- **Method:** property tests of the axis value and the handle geometry against an independent reference, and a UI interaction test of the drag, Escape and the non-captured presses, checking the commands issued and the history.

### TEST-PXL-061 — Verification of AC-PXL-029.3, AC-PXL-029.4

- **Verifies:** AC-PXL-029.3, AC-PXL-029.4, AC-PXL-029.5, AC-PXL-029.6, AC-PXL-029.7, AC-PXL-029.8, AC-PXL-029.9, AC-PXL-029.10, AC-PXL-029.11, AC-PXL-029.12, AC-PXL-029.13, AC-PXL-029.14, AC-PXL-029.15, AC-PXL-029.16, AC-PXL-029.17, AC-PXL-029.18, AC-PXL-029.19, AC-PXL-029.20, AC-PXL-029.21
- **Method:** property test.

### TEST-PXL-1442 — Verification of AC-PXL-028.7

- **Verifies:** AC-PXL-028.7
- **Method:** integration test of the scripted canvas resize

### TEST-PXL-1443 — Verification of AC-PXL-870.8

- **Verifies:** AC-PXL-870.8
- **Method:** integration test of the boundary payload

### TEST-PXL-1444 — Verification of AC-PXL-1105.5 to AC-PXL-1105.11

- **Verifies:** AC-PXL-1105.5, AC-PXL-1105.6, AC-PXL-1105.7, AC-PXL-1105.8, AC-PXL-1105.9, AC-PXL-1105.10, AC-PXL-1105.11
- **Method:** scripted UI and integration runs (ui_interaction and integration blocks of the criteria)

## Generated cases of the criteria

The record types below are the cases that the generators of this file's criteria produce. They are verification inputs, not part of the product model; a criterion draws the parts of a case with the accessors named here.

### Copies of a payload as definitions

The copies of §2.2, their rotations of §2.6 and the cell mirror of §2.3 as definitions. The axes of a payload are resolved (`Some`, §2.1), so an unresolved axis is not a case.

```noema symmetry.copies
def symmetry.setting_of :: symmetry_settings -> pxl_symmetry_setting.
symmetry.setting_of(Sym) :=
    ( horizontal(Sym) and vertical(Sym) -> Both()
    ; horizontal(Sym) -> Horizontal()
    ; vertical(Sym) -> Vertical()
    ; Off() ).

def symmetry.copy_kinds :: symmetry_settings -> array(pxl_symmetry_setting).
symmetry.copy_kinds(Sym) :=
    array.concat(array.concat([Off()], ( horizontal(Sym) -> [Horizontal()] ; [] )),
                 array.concat(( vertical(Sym) -> [Vertical()] ; [] ),
                              ( horizontal(Sym) and vertical(Sym) -> [Both()] ; [] ))).

def symmetry.axis_x :: symmetry_settings -> f64.
symmetry.axis_x(Sym) :=
    case(axis_x2(Sym), [ Some(A) => f64.of_int(A), None() => unreachable("symmetry.axis-resolved") ]).

def symmetry.axis_y :: symmetry_settings -> f64.
symmetry.axis_y(Sym) :=
    case(axis_y2(Sym), [ Some(A) => f64.of_int(A), None() => unreachable("symmetry.axis-resolved") ]).

def symmetry.mirror_sample :: pxl_symmetry_setting -> symmetry_settings -> stroke_sample -> stroke_sample.
symmetry.mirror_sample(K, Sym, S) :=
    case(K,
         [ Off() => S,
           Horizontal() => StrokeSample(symmetry.axis_x(Sym) - x(S), y(S), pressure(S), phase(S), tilt(S), eraser(S), t_us(S)),
           Vertical() => StrokeSample(x(S), symmetry.axis_y(Sym) - y(S), pressure(S), phase(S), tilt(S), eraser(S), t_us(S)),
           Both() => StrokeSample(symmetry.axis_x(Sym) - x(S), symmetry.axis_y(Sym) - y(S), pressure(S), phase(S), tilt(S), eraser(S), t_us(S)) ]).

def symmetry.copy_rotation :: pxl_symmetry_setting -> f64 -> f64.
symmetry.copy_rotation(K, R) :=
    case(K, [ Off() => R, Horizontal() => 0.0 - R, Vertical() => 0.0 - R, Both() => R ]).

def symmetry.copy_of :: stroke_input -> pxl_symmetry_setting -> stroke_input.
symmetry.copy_of(P, K) :=
    StrokeInput(target(P), tool(P), settings(P), symmetry(P), colour(P), button(P), brush_body(P),
                array.map(symmetry.mirror_sample(K, symmetry(P)), points(P)), closed(P),
                symmetry.copy_rotation(K, rotation(P)), seed(P), colour_end(P), tiled(P)).

def symmetry.toggles_of :: symmetry_settings -> pxl_symmetry_toggles.
symmetry.toggles_of(Sym) := PxlSymmetryToggles(horizontal(Sym), vertical(Sym), right_diagonal(Sym), left_diagonal(Sym)).

def symmetry.centred_square :: int -> symmetry_settings.
symmetry.centred_square(W) := SymmetrySettings(false, false, Some(W), Some(W), true, true).

def symmetry.no_diagonal :: symmetry_settings -> bool.
symmetry.no_diagonal(Sym) := (\+ right_diagonal(Sym)) and (\+ left_diagonal(Sym)).

def symmetry.diag_on :: symmetry_settings -> bool.
symmetry.diag_on(Sym) := right_diagonal(Sym) or left_diagonal(Sym).

def symmetry.axis_on :: symmetry_settings -> bool.
symmetry.axis_on(Sym) := horizontal(Sym) or vertical(Sym).

def symmetry.elements :: symmetry_settings -> array(pxl_symmetry_element).
symmetry.elements(Sym) :=
    ( symmetry.axis_on(Sym) and symmetry.diag_on(Sym)
      -> [Original(), ReflectX(), ReflectY(), Turn180(), RightDiagonal(), LeftDiagonal(), TurnCw(), TurnCcw()]
    ; array.concat(array.concat([Original()], ( horizontal(Sym) -> [ReflectX()] ; [] )),
                   array.concat(array.concat(( vertical(Sym) -> [ReflectY()] ; [] ),
                                             ( (horizontal(Sym) and vertical(Sym)) or (right_diagonal(Sym) and left_diagonal(Sym)) -> [Turn180()] ; [] )),
                                array.concat(( right_diagonal(Sym) -> [RightDiagonal()] ; [] ),
                                             ( left_diagonal(Sym) -> [LeftDiagonal()] ; [] )))) ).

def symmetry.element_point :: pxl_symmetry_element -> symmetry_settings -> f64 -> f64 -> (f64, f64).
symmetry.element_point(E, Sym, X, Y) :=
    A is symmetry.axis_x(Sym),
    B is symmetry.axis_y(Sym),
    S is (A + B) * 0.5,
    D is (A - B) * 0.5,
    case(E,
         [ Original() => (X, Y),
           ReflectX() => (A - X, Y),
           ReflectY() => (X, B - Y),
           Turn180() => (A - X, B - Y),
           RightDiagonal() => (S - Y, S - X),
           LeftDiagonal() => (D + Y, X - D),
           TurnCw() => (S - Y, X - D),
           TurnCcw() => (D + Y, S - X) ]).

def symmetry.element_sample :: pxl_symmetry_element -> symmetry_settings -> stroke_sample -> stroke_sample.
symmetry.element_sample(E, Sym, S) :=
    case(symmetry.element_point(E, Sym, x(S), y(S)),
         [ Mk(PX, PY) => StrokeSample(PX, PY, pressure(S), phase(S), tilt(S), eraser(S), t_us(S)) ]).

def symmetry.fold_half_turn :: f64 -> f64.
symmetry.fold_half_turn(T) := ( T > math.pi -> T - math.pi ; T ).

def symmetry.element_rotation :: pxl_symmetry_element -> f64 -> f64.
symmetry.element_rotation(E, R) :=
    case(E,
         [ Original() => R,
           ReflectX() => 0.0 - R,
           ReflectY() => 0.0 - R,
           Turn180() => R,
           RightDiagonal() => symmetry.fold_half_turn((math.pi * 0.5) - R),
           LeftDiagonal() => symmetry.fold_half_turn((math.pi * 0.5) - R),
           TurnCw() => symmetry.fold_half_turn(R + (math.pi * 0.5)),
           TurnCcw() => symmetry.fold_half_turn(R + (math.pi * 0.5)) ]).

def symmetry.element_copy_of :: stroke_input -> pxl_symmetry_element -> stroke_input.
symmetry.element_copy_of(P, E) :=
    StrokeInput(target(P), tool(P), settings(P), symmetry(P), colour(P), button(P), brush_body(P),
                array.map(symmetry.element_sample(E, symmetry(P)), points(P)), closed(P),
                symmetry.element_rotation(E, rotation(P)), seed(P), colour_end(P), tiled(P)).

def symmetry.copies :: stroke_input -> array(stroke_input).
symmetry.copies(P) := array.map(symmetry.element_copy_of(P), symmetry.elements(symmetry(P))).

def symmetry.element_cell :: pxl_symmetry_element -> symmetry_settings -> (int, int) -> (int, int).
symmetry.element_cell(E, Sym, Cell) :=
    case(Cell,
         [ Mk(I, J) => case(symmetry.element_point(E, Sym, f64.of_int(I) + 0.5, f64.of_int(J) + 0.5),
                            [ Mk(PX, PY) => (f64.floor_to_i64(PX), f64.floor_to_i64(PY)) ]) ]).

def symmetry.mirror_cell :: pxl_symmetry_setting -> int -> int -> (int, int) -> (int, int).
symmetry.mirror_cell(K, X2, Y2, Cell) :=
    case(Cell,
         [ Mk(I, J) => case(K,
                            [ Off() => (I, J),
                              Horizontal() => (X2 - I - 1, J),
                              Vertical() => (I, Y2 - J - 1),
                              Both() => (X2 - I - 1, Y2 - J - 1) ]) ]).
```

### type:PxlSymmetrySetting

- **Owner:** PXL

The enabled symmetry directions of a stroke: none, horizontal, vertical or both (`symmetry-dynamics.md` section 2.2). The same four values name the copy kinds of a payload: `Off` is the original, then the mirrored copies H, V and HV.

```rust
pub enum PxlSymmetrySetting { Off, Horizontal, Vertical, Both }
```

### The colour at a gradient position as definitions

The table of section 3.7 as definitions (`dynamics.mix_by_table`); the function `dynamics.mix` of the criteria is the one the implementation provides and AC-PXL-871.1 compares it with the table.

```noema dynamics.gradient
def dynamics.is_indexed :: pixel_value -> bool.
dynamics.is_indexed(V) := case(V, [ Indexed(_) => true, Rgba(_) => false, Gray(_) => false ]).

def dynamics.mix_channel :: int -> int -> f64 -> int.
dynamics.mix_channel(A, B, G) :=
    int.clamp(f64.to_int(f64.round_half_even(f64.of_int(A) + (f64.of_int(B) - f64.of_int(A)) * G)), 0, 255).

def dynamics.mix_by_table :: pixel_value -> pixel_value -> f64 -> pixel_value.
dynamics.mix_by_table(C0, C1, G) :=
    case(C0,
         [ Rgba(P) => case(C1, [ Rgba(Q) => Rgba(Rgba8(dynamics.mix_channel(r(P), r(Q), G), dynamics.mix_channel(g(P), g(Q), G),
                                                       dynamics.mix_channel(b(P), b(Q), G), dynamics.mix_channel(a(P), a(Q), G))),
                                 _ => unreachable("dynamics.mix.mode-mismatch") ]),
           Gray(P) => case(C1, [ Gray(Q) => Gray(Gray8(dynamics.mix_channel(v(P), v(Q), G), dynamics.mix_channel(a(P), a(Q), G))),
                                 _ => unreachable("dynamics.mix.mode-mismatch") ]),
           Indexed(_) => ( G < 0.5 -> C0 ; C1 ) ]).
```

### type:PxlAxisDragCase

- **Owner:** PXL

```rust
/// A drag of one axis handle (AC-PXL-1105.1).
pub struct PxlAxisDragCase {
    pub canvas: (u32, u32),
    pub symmetry: SymmetrySettings,
    pub vertical_line: bool,
    pub moves: Vec<f64>,
}
```

### type:PxlAxisHandleCase

- **Owner:** PXL

```rust
/// The toggles, the axes and the viewport of the handles (AC-PXL-1105.3).
pub struct PxlAxisHandleCase {
    pub canvas: (u32, u32),
    pub symmetry: SymmetrySettings,
    pub viewport: (f64, f64, f64, f64),
}
```

### type:PxlSymmetryElement

- **Owner:** PXL

The eight maps of a copy set about the axis crossing (`symmetry-dynamics.md` section 2.2.1, REQ-PXL-870): the original, the reflections in the vertical axis (`ReflectX`, the horizontal toggle), the horizontal axis (`ReflectY`, the vertical toggle) and the two diagonals, the half turn and the two quarter turns.

```rust
pub enum PxlSymmetryElement { Original, ReflectX, ReflectY, Turn180, RightDiagonal, LeftDiagonal, TurnCw, TurnCcw }
```

### type:PxlSymmetryToggles

- **Owner:** PXL

One of the 16 combinations of the four symmetry toggles, the stratum of AC-PXL-870.1.

```rust
pub struct PxlSymmetryToggles { pub horizontal: bool, pub vertical: bool, pub right_diagonal: bool, pub left_diagonal: bool }
```

### type:PxlDiagonalCellCase

- **Owner:** PXL

A cell with the doubled axes of a diagonal symmetry (`symmetry-dynamics.md` section 2.3).

```rust
pub struct PxlDiagonalCellCase {
    pub mirror_x2: i32,        // the doubled x position of the vertical axis
    pub mirror_y2: i32,        // the doubled y position of the horizontal axis
    pub cell_x: i32,
    pub cell_y: i32,
    pub diagonal_symmetry: SymmetrySettings,  // both diagonals on, the axes `Some(mirror_x2)` and `Some(mirror_y2)`
}
```

### type:PxlSymmetryClosureCase

- **Owner:** PXL

A point on the half-pixel lattice with a symmetry value whose axes are `Some` (AC-PXL-870.3).

```rust
pub struct PxlSymmetryClosureCase { pub symmetry_of: SymmetrySettings, pub px: f64, pub py: f64 }
```

### type:PxlDiagonalPayloadCase

- **Owner:** PXL

A stroke payload with a diagonal toggle on and a missing axis, with the state and the `cmd:draw.stroke` command that carries it (AC-PXL-870.6).

```rust
pub struct PxlDiagonalPayloadCase { pub state: AppState, pub command: Command, pub payload: StrokeInput }
```

### type:PxlSymmetrySetCase

- **Owner:** PXL

A symmetry value with the state it is set on (AC-PXL-870.6).

```rust
pub struct PxlSymmetrySetCase { pub state: AppState, pub symmetry: SymmetrySettings }
```

### type:PxlColourMixCase

- **Owner:** PXL

Two colours of one mode and a gradient position (AC-PXL-871.1).

```rust
pub struct PxlColourMixCase { pub colour0: PixelValue, pub colour1: PixelValue, pub position: f64 }
```

### type:PxlAxisCellCase

- **Owner:** PXL

A doubled axis position and a cell to mirror (`symmetry-dynamics.md` section 2.3).

```rust
pub struct PxlAxisCellCase {
    pub mirror_x2: i32,        // the doubled x position of a vertical axis
    pub mirror_y2: i32,        // the doubled y position of a horizontal axis
    pub cell_x: i32,
    pub cell_y: i32,
}
```

### type:PxlMappingInput

- **Owner:** PXL

One dynamics row with a source value to map (`symmetry-dynamics.md` section 3.2).

```rust
pub struct PxlMappingInput {
    pub low: f64,
    pub high: f64,
    pub out_min: f64,
    pub out_max: f64,
    pub input: f64,
}
```

### type:PxlDynamicRowCase

- **Owner:** PXL

A tool-settings value whose dynamics row may be out of range, with the state and project to set it on.

```rust
pub struct PxlDynamicRowCase {
    pub state: AppState,
    pub project: Id<Project>,
    pub settings: ToolSettings,
    pub row: Dynamic,           // the row of `settings.dynamics` under test
}
```

