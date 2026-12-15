# Drags that start on empty canvas

Owner: UI. `state-machines.md` §3 defines the drag lifecycle for a hit target. This file defines the drags that start where no manipulation target
is: the tool stroke (G-02), the orbit (G-04), the pan (G-08), the compare divider (G-26) and the ruler guide drag, so that each has a defined
`DragInfo` and a defined release command (DEF-UI-R11-580). The types are used by `state-machines.md` §1.2.

## 1. Types and the choice of drag

```rust
/// What a drag acts on. `Hit` is every drag whose press had a manipulation target; `Canvas` is a drag that starts on empty canvas.
pub enum DragTarget { Hit(HitTarget), Canvas(CanvasDrag) }
pub enum CanvasDrag { ToolStroke, Orbit, Pan }

/// Chosen once, at the first move beyond the slop (state-machines.md row 6), from the press and the view kind.
pub fn drag_target(press: &PressInfo, view: ViewKind) -> DragTarget;
```

`PressInfo.button: UiButton` and `PressInfo.pan_held: bool` (the `Space` key was held at the press) come from the `PointerPress` event
(`state-machines.md` §4.1). The rules apply in order and the first that matches decides:

1. A navigation press: `button` is `Middle`, or `pan_held`. The result is `Pan` or `Orbit` by the table of `input-mapping.md` §3.2 (middle without
   Shift orbits in a Perspective view and pans in an orthographic view; Shift, or Space with the primary button, pans in both). A navigation press wins over a hit target.
2. `press.target` is `Some(h)` and `h` is not `CanvasPixel`: `Hit(h)`. This covers the manipulation targets of `viewport/manipulation.md` §1, the
   gizmo handles, `Ruler` and `CompareDivider`.
3. Otherwise (`press.target` is `None` or `CanvasPixel`): `Canvas(Orbit)` in a Perspective view, because the canvas tools are disabled there
   (`viewport/manipulation.md` §7), and `Canvas(ToolStroke)` in every other view. A Secondary press follows the same rule.

`ManipulationKind` is `Preview` for every drag of this file. The preview values are `PreviewValue::ToolGesture` (a marker: the samples belong to the ASE
tool gesture, not to the machine), `PreviewValue::Perspective { start, current }` (`PerspectiveInspect`), `PreviewValue::Pan(ScreenVector)`,
`PreviewValue::Divider(f64)` and `PreviewValue::GuideAt { axis: RulerAxis, position: f64 }`.

## 2. Release commands

Row 12 of `state-machines.md` builds the command of the dragged target from `preview` in the same call. The commands of these drags are:

| Drag | Preview on each move | Command on release | Payload | No command when |
|---|---|---|---|---|
| `Canvas(ToolStroke)` | the pointer move is passed to the ASE tool gesture of `editor/pixel-editor/tools/navigation-picking.md` §4A, which owns the samples and the tool snapshots; the preview is its `qry:draw.preview` | the one command that gesture returns on release: `cmd:draw.stroke` for a stroke tool, or the `mask.*` selection command of a selection tool | built by the gesture (`StrokeInput` with `points`, `button`, `settings` and `symmetry` snapshots fixed at the press) | the gesture was cancelled or returns no command; Escape, capture loss and focus loss cancel it (rows 13 to 15) |
| `Canvas(Orbit)` | `current` = `start` with `yaw += dx_pt * ORBIT_RAD_PER_PT` and `pitch += dy_pt * ORBIT_RAD_PER_PT` from the total drag delta, pitch clamped and yaw wrapped (`viewport/manipulation.md` §7) | `cmd:viewport.set_perspective` (G-27) | `{ panel, perspective: current }` | `current == start`; precondition: `perspective_active` is true |
| `Canvas(Pan)` in an orthographic view | `Pan(last - start)`, the total delta in logical points | `cmd:viewport.pan` (G-08) | `{ panel, dx, dy }` = the total delta; the content moves with the pointer | the total is `(0, 0)`; a pan clamped by the target limit still issues the command and sets `PanLimitReached` |
| `Canvas(Pan)` in a Perspective view | `current` = `start` with the pivot moved by the formula of `viewport/manipulation.md` §7 | `cmd:viewport.set_perspective` (G-08) | `{ panel, perspective: current }` | `current == start` |
| `Hit(CompareDivider)` | `Divider(clamp((x - canvas_left) / canvas_width, 0, 1))`, `x` the pointer position in logical points | `cmd:viewport.compare_set` (G-26) | `{ panel, compare: Some(c) }` where `c` is the stored `CompareState` with `divider` replaced by the preview value | the value equals the stored `divider`; precondition: `compare` is `Some` with mode `Split` (the divider is hit-tested only then) |
| `Hit(Ruler { axis })` | `GuideAt { axis, position }`, the canonical position under the pointer | `cmd:guide.create` | `{ document, sprite, orientation = axis, position = round_half_even(position) }` (`editor/pixel-editor/structure/grid-guides.md` §2) | the release is over a ruler strip or outside the canvas (`viewport/overlays-inspection.md` §3.2) |

- A drag of this file is cancelled like every other (Escape, `CaptureLost`, `FocusLost`: rows 13 to 15): the preview is discarded and no command is issued.
- Pressing and releasing within the slop never reaches this table: row 8 issues the tool click (`input-mapping.md` §2.1). A middle or Space press released within the slop issues nothing.
- Each row is the same command that the MCP tool and CLI form of that command issue, so a scripted drag and an agent call are equal for the same final value (REQ-UI-555).

## 3. Tests

TEST-UI-591 drives each drag of §2 through the transition table of `state-machines.md` §4.2: press, moves beyond the slop, release, cancel (AC-UI-555.4).
