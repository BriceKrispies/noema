# Ledger WG-6781 F: canvas pointer gestures in app.step

Each row is a point the specification does not state, or states in more than one place, that the routing of `CanvasPointer` had to take a position on. The choice is the one the block makes; the basis is the text it restates.

| Row | Point | Choice | Basis |
|---|---|---|---|
| 1 | Canvas id | `CanvasPointer(Id, ...)` routes only for `Id` 60000, the canvas of the active sprite; any other id submits nothing | `frontend/viewport/state.md` section 10 (`Canvas(60000, ...)`) |
| 2 | Modal open | a press starts no gesture while a modal is open (`view.top_modal` is `Some`); the canvas is inert, as the workspace controls are | `architecture/runtime.md` section 2.2 (modal routing); `dialogs-notifications-progress.md` section 1.1 |
| 3 | Tool to command | Pencil, Eraser, Line, Rectangle, FilledRectangle, Ellipse, FilledEllipse: `cmd:draw.stroke`. PaintBucket: `cmd:draw.fill` at the press pixel. Any other tool: no gesture starts, so no command | task brief; `stroke-model.md` section 2 (`ToolId`, stroke tools of 3.1); `navigation-picking.md` section 4A |
| 4 | Tools left out | Spray (its seed is OS entropy drawn at the press, which `app.step` cannot draw), Contour, Curve, Polygon, Gradient, Blur, Jumble, Eyedropper, Hand, Zoom, Move, the selection tools, Slice, TileDraw: no gesture, no command | `navigation-picking.md` section 4 rule 8; the slice of the brief (Pencil, Eraser, Line, shapes, bucket) |
| 5 | Gesture record | `UiTransient.stroke` holds one `CanvasStroke`: the `StrokeInput` built at the press, the `Now` of the press, and the press pixel. Released (and cleared) on every release | `navigation-picking.md` section 4A.1 (snapshots fixed at the press); the brief (window transient state) |
| 6 | Snapshots at the press | target is `Cel(CelTarget(sprite, frame, layer))` of `view.active_sprite`, `view.active_frame` and `view.active_layer`; settings are `tool_settings` of the active tool (its entry is `unreachable` when absent, the invariant of `colour.md` section 3); symmetry is `ToolState.symmetry`; colour is the foreground of `ColorState`; rotation is `shape_rotation` of the settings | `stroke-model.md` section 2 (`StrokeInput`, built from the session settings at the start); `colour.md` sections 2 and 3; `view-models.md` section 1 (`view.active_*`) |
| 7 | Button | always `Primary()`, so the colour is the foreground. `CanvasPointer` carries no button, so `Secondary` cannot be routed | the `std.app.Event` declaration (`CanvasPointer(u32, u32, u32, bool)`); see the first question |
| 8 | Brush and seed | `brush_body` is `None()` (a built-in brush); `seed` is `Seed(0)`, which Pencil, Eraser, Line, the shapes and the bucket ignore | `stroke-model.md` section 2 (`brush_body` is `None` for `BuiltIn`; `seed` is ignored by other tools) |
| 9 | Points | the press adds `Down` at the press pixel with time 0; a held pointer on a pixel that differs from the last point adds `Move`; the release adds `Up` at its pixel. Samples have pressure 1.0, tilt (0.0, 0.0) and eraser false | `navigation-picking.md` section 4 rules 4 and 9; the brief (routing steps 2 and 3) |
| 10 | Time | `t_us` is `(Now - Now_at_press) * 1000` (the host time is in milliseconds, `t_us` in microseconds); a `Now` before the press gives 0 | `stroke-model.md` section 2 (`t_us` since the stroke started); `navigation-picking.md` section 4 (`t_us` from the press) |
| 11 | Pixel coordinates | the `u32` pointer coordinates widen to `f64` samples; the helpers take `int` coordinates so that the press pixel can narrow to the `i32` seed cell of the bucket (the translator coerces only between a fixed width and `int`) | `architecture/runtime.md` section 2.2 (`CanvasPointer` in canvas pixel coordinates); the translator's coercion rule (`tools/eidovra-spec/README.md`, section "Translation to the Noema language") |
| 12 | Release on error | release ends the gesture in every case; an `Err` leaves the application state unchanged and is logged by `app.after_window` as `LogWrite` of its code | `state-machines.md` section 3.1 step 5 ("the state is Idle in every case"); `runtime.md` section 2.2 (R2) |
| 13 | Bucket timing | `cmd:draw.fill` is submitted at the release, with the press pixel and the snapshot of the press | the brief (routing step 3: "submits `cmd:draw.fill` at the Down point"). `navigation-picking.md` section 4A.4 says the bucket command is sent at the press; see the questions |
| 14 | Command payload | `cmd:draw.stroke(Target, Points, Payload, State)` takes the points twice, once as `Points` and once inside `Payload.points`; the block passes the same list both times | `stroke-model.md` section 5 (`cmd:draw.stroke` signature and `StrokeInput.points`); see the questions |
| 15 | No envelope | `cmd:draw.stroke` and `cmd:draw.fill` take no envelope or `CommandId`, so the window counter `next_command` is not advanced by a gesture | the translated signatures of both commands (no `CommandEnvelope` parameter) |
| 16 | Window update without a command | a press, a move and a release that submits nothing return the window with `array.empty()` and do not call `transition.finish`, so no epoch advances for them | `runtime.md` section 2.2 (`app.accepted` restates steps 6 and 7 for accepted commands only) |
| 17 | `CanvasPointer` in the spec text | `runtime.md` section 2.2 says a canvas pointer is not yet routed; that sentence is replaced by the routing of this ledger (rows 1 to 16); `StoreDone` keeps its ledger WG-6739 row 7 | this ledger |
| 18 | Palette remap | not fixed: see "Holes that remain" and the questions | `frontend/panels/palette-remap.md` section 2 (text table, `Usage`, `Entry`) |

## Routing table

| Event | Condition | Window | Command |
|---|---|---|---|
| `CanvasPointer(60000, X, Y, true)` | no gesture, modal closed, tool in `app.canvas_drawn` and an active cel | `stroke` set to the new gesture | none |
| `CanvasPointer(60000, X, Y, true)` | gesture running | `stroke` replaced with the Move point if the pixel differs | none |
| `CanvasPointer(60000, X, Y, false)` | gesture running | `stroke` cleared | `cmd:draw.stroke` (Pencil, Eraser, Line, Rectangle, FilledRectangle, Ellipse, FilledEllipse) with the Up point appended |
| `CanvasPointer(60000, X, Y, false)` | gesture running, tool PaintBucket | `stroke` cleared | `cmd:draw.fill` at the press pixel with the snapshot's `FillInput` |
| `CanvasPointer(60000, X, Y, true)` | no gesture, tool not drawn, or no active cel | unchanged | none |
| `CanvasPointer(Id, ...)` with `Id` other than 60000 | any | unchanged | none |

## Questions for the coordinator

1. **Where the gesture lives (R11.1 conflict).** The brief puts the points in the window transient state; `view-models.md` section 6 and `frontend/interactions/state-machines.md` section 1.3 (rulings-r1 R11.1) say the boundary holds no gesture state, and `workspaces/pixel-edit.md` section 7 says the points are buffered in `UiState.interaction`. This ledger follows the brief (`UiTransient.stroke`, a new field and type `CanvasStroke`) and marks the prose of `view-models.md` section 6 as a deviation. Options: (a) keep `UiTransient.stroke`, amend R11.1; (b) move the buffer into `UiState.interaction` as a new `InteractionState` variant (a shape change of a UI-owned core type, which the state-machine table of 91 cells must then cover); (c) an `AppWindow` field. Recommendation: (b), because it keeps one gesture placement and the replay-as-data rule; it is not decided here because it changes a core type.
2. **Bucket timing.** The brief submits `cmd:draw.fill` at the release. `navigation-picking.md` section 4A.4 says the bucket sends its command at the press, with no drag and no release. The block follows the brief. Both are one command; the coordinator should pick one and fix the prose.
3. **Secondary button.** `CanvasPointer` has no button, so every press is Primary and the foreground colour is used. The right-button and eraser-end rules of `navigation-picking.md` section 4 cannot be reached. Options: the host adds a button field to `CanvasPointer` (a change of a public event shape), or the press stays Primary. Recommendation: leave it, and add the field in the next round with the host.
4. **Spray, seed and the slice.** Spray needs a seed drawn from OS entropy at the press, which a pure `app.step` cannot draw; the block leaves it unrouted. Contour is a freehand single drag in `shapes.md` section 3.5 and is also left out. Confirm both are out of this slice.
5. **Translator and text tables (palette remap).** `ui:panel.palette_remap` cannot be fixed in the spec text alone. Every text table of the spec holds `spec.view-model-variable-undeclared` (ten of them in the translation, among them `ui:panel.palette_remap`, `ui:control.art_direction.golden` and the `ui:statusbar.*` rows), because `tools/eidovra-spec/translate.py` `text_table` accepts no variable: `mechanical-forms.md` section 4 says the variables are the fields of the panel's view model and `State`, but no translator path reads those fields. Recommendation: the translator binds the fields of the panel's section 6 view-model struct (`panels/index.md` section 6) and `State` as the context. This is a translator change, which this task does not make.
6. **Duplicated points in `cmd:draw.stroke`.** The command takes `Points` and `Payload.points`. Nothing in the spec says they must agree; the block passes the same list. Either the core checks equality (a new refusal) or `Points` is removed from the command. This is a public command shape, so it is not decided here.
7. **Cancel path.** `state-machines.md` rows 13 to 15 cancel a drag on Escape, capture loss and focus loss. The host event set (`std.app.Event`) has no Escape, capture-lost or focus-lost event, so a gesture ends only on release. The gesture is also not cleared when a modal opens during it.
8. **Limits at the boundary.** `navigation-picking.md` section 4 rules 5 and 7 (the 65,536-point stop and the coordinate drop for points outside `[-65536, 65536]`) belong to the boundary, and `app.step` does not apply them. The core refuses an over-long stroke with `err:draw.too_many_points` and a non-finite point with `err:draw.invalid_point`, so an unbounded stroke is refused as a whole, not clipped. Confirm the refusal is the intended behaviour for this slice.
9. **Time monotonicity.** `t_us` relies on the host `Now` being monotone. The rule of `navigation-picking.md` section 4 rule 3 (clamp to the previous sample) is not applied; a `Now` that goes backwards gives `t_us` 0 for that sample and is not clamped to the previous one.

## Holes that remain

Reachable from `$app.step` before and after this change; these existed already (the translation of the stroke body was not reached through `app.step` before the routing).

- `$create` (`spec.unknown-function:store_request.create`), `$history_append` (`store_request.append_history`), `$document.created_state` (`document_view.initial`), `$project.baseline` (`project_root.hash`), `$project.scratch_location` (`store_location.scratch`): owned by the store and project areas, not this slice.
- `ui:panel.palette_remap` (`spec.view-model-variable-undeclared:Usage`): question 5. Reached from `$app.init` and `$app.step`.

Reached from `$app.step` through the calls of `cmd:draw.stroke` and `cmd:draw.fill` (owned by the stroke write pipeline; listed here, not fixed):

- `$cmd.draw.fill.out.18` (`spec.unknown-function:fill.applied_state`).
- `$cmd.draw.fill.when.1` (`spec.unknown-function:draw.payload_bytes`).
- `$cmd.draw.fill.when.8` (`spec.unknown-function:fill.search_visits`).
- `$cmd.draw.fill.when.15`, `$cmd.draw.fill.when.16`, `$cmd.draw.fill.when.17` (`spec.unknown-function:override.entry_parked_view`, `override.entry_parked_other`, `override.limit_hit`).
- `$cmd.draw.stroke.out.22` (`spec.unknown-function:draw.applied_state`).
- `$cmd.draw.stroke.when.1` (`spec.unknown-function:draw.payload_bytes`).
- `$cmd.draw.stroke.when.19`, `$cmd.draw.stroke.when.20`, `$cmd.draw.stroke.when.21` (`spec.unknown-function:override.entry_parked_view`, `override.entry_parked_other`, `override.limit_hit`).
- `$stroke.work_exceeded` (`spec.unknown-function:stroke.stamp_work_exceeded`).

No hole is held by a definition of this ledger: `app.canvas_*`, `app.step`, `ui_transient.with_stroke` and the `CanvasStroke` type translate with no hole.

## F2

| # | Point | Choice | Basis |
|---|---|---|---|
| F2.1 | Where the gesture in progress lives | A variant `PixelStroke { stroke: CanvasStroke }` of `InteractionState` in `UiState.interaction`; `UiTransient.stroke` removed | `workspaces/pixel-edit.md` section 7 names `UiState.interaction`; `application-shell/view-models.md` section 6 and `interactions/state-machines.md` section 1.3 (R11.1) forbid gesture state at the boundary. Applies the spec; replaces question 1 above |
| F2.2 | Variant name | `PixelStroke`, not `Stroke` | `Stroke(StrokeInput)` is already a constructor (`fill-gradient-effects.md`), and a second one would be ambiguous |
| F2.3 | Paint bucket timing | `cmd:draw.fill` at the press; no gesture starts | `interactions/navigation-picking.md` section 4A.4; replaces question 2 above |
| F2.4 | Replica of the drawing commands | `cmd:draw.stroke` and `cmd:draw.fill` get the window's replica; no replica ends with `app.replica_missing` | the tables take the context `Replica` (C2, rows 22 and 18); the create routes do the same |
| F2.5 | Which states a press starts a stroke from | `Idle` and `Hover` only; any other interaction state leaves the press inert | `state-machines.md` section 1.2: one interaction at a time |

Question F2-Q1: `PixelStroke` has no row in the transition table of `state-machines.md` section 2 (91 cells). The owner of that table should add the row.
