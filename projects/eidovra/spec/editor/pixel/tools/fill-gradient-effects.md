# Paint bucket, gradient, blur and jumble

Owner: PXL (Part A). The paint bucket and the gradient are commands of their own (`cmd:draw.fill`,
`cmd:draw.gradient`). Blur and Jumble are stroke tools: they run inside `cmd:draw.stroke` and use the
stamp pipeline of `stroke-model.md` §4. Every operation here is one undo step (REQ-PXL-049).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.fill_cells_max` | `16777216` | cells | `REQ-PXL-052` |
[checks: AC-PXL-052.1]

## 1. Paint bucket (REQ-PXL-014)

### 1.1 Paint bucket input

The bucket's payload is `FillInput`. It is built by the boundary from the press (`navigation-picking.md` §4A.4).

### type:FillInput

- **Owner:** PXL

```rust
pub struct FillInput {
    pub target: DrawTarget,            // stroke-model.md §2
    pub settings: ToolSettings,        // uses fill_tolerance, fill_contiguous, fill_sample, fill_connectivity, fill_stop_at_grid, ink
    pub colour: PixelValue,            // chosen by the boundary from button, converted to the sprite mode
    pub button: PointerButton,         // primary or secondary; Shading direction (ink-modes.md §4)
    pub x: i32,                        // seed cell
    pub y: i32,
    pub tiled: TiledMode,              // snapshot of the sprite's Tiled Mode (REQ-PXL-875, ADR-1201); Off for a caller that omits it
}
```

### type:DrawCommand — Payload enum of the `draw` namespace

- **Owner:** PXL

One variant per `cmd:draw.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum DrawCommand {
    Fill(FillInput),
    Gradient(GradientInput),
    Stroke(StrokeInput),
    Text(TextDrawInput),
}
```

### cmd:draw.fill — Fill a region with the paint bucket

- **Satisfies:** REQ-PXL-014, REQ-PXL-049, REQ-PXL-051, REQ-PXL-052
- **Gating:** REQ-PXL-014, REQ-PXL-040, REQ-PXL-043, REQ-PXL-049, REQ-PXL-051, REQ-PXL-052, REQ-PXL-416, REQ-PXL-424
- **Effects:** none
- **Limits:** limit.fill_cells_max, limit.command_body_max
- **Generator:** gen.FillInput
- **Payload:** `FillInput` (type:FillInput).
- **Result:** `DrawReceipt` (stroke-model.md §2).
- **Errors:** err:draw.point_out_of_canvas, err:draw.target_not_found, err:draw.layer_locked, err:draw.layer_not_paintable, err:draw.color_mode_mismatch, err:draw.palette_index_out_of_range, err:draw.work_limit_exceeded, err:draw.payload_too_large, err:tool.setting_out_of_range, err:override.layer_not_found, err:override.target_not_found, err:override.host_mismatch, err:override.frame_out_of_range, err:override.pixel_mode_mismatch, err:override.pixel_view_mismatch, err:override.pixel_entry_parked, err:override.limit_exceeded. The override codes are returned for an `Override` target only (stroke-model section 4.2). `err:override.host_mismatch` is the gate of `cmd:override.pixel_paint` that section 4.2 says the command returns, and it is listed here for that reason, err:draw.not_supported.
- **Undo:** Undoable. One history entry; undo restores the pre-fill tile contents of every touched tile.
- **Surfaces:** The Paint Bucket tool (pointer press in the viewport); MCP tool `draw.fill`; CLI `eidovra draw fill --input <file.json>`. UI: the toolbar and the viewport; no menu item.
[checks: PC-C1-69, PC-C1-70, PC-C1-71, PC-C1-72, PC-C1-73, PC-C1-74, AC-PXL-014.7, AC-PXL-052.2, AC-PXL-014.8]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `draw.fill_payload_bytes(Payload) > limit.command_body_max` | `err:draw.payload_too_large` | REQ-PXL-043 |
| 2 | `\+ draw.seed_in_canvas(State, Target, X, Y, Tiled)` | `err:draw.point_out_of_canvas` | REQ-PXL-014, `AC-PXL-014.5`, `AC-PXL-875.1` |
| 3 | `target.is_cel(Target) and \+ target.cel_target_exists(State, Target)` | `err:draw.target_not_found` | REQ-PXL-040 |
| 4 | `target.is_cel(Target) and target.cel_layer_locked(State, Target)` | `err:draw.layer_locked` | REQ-PXL-416, `AC-PXL-416.2` |
| 5 | `target.is_cel(Target) and target.cel_layer_not_paintable(State, Target)` | `err:draw.layer_not_paintable` | REQ-PXL-416, `REQ-PXL-424` |
| 6 | `target.is_cel(Target) and draw.colour_mismatch(State, Target, Colour)` | `err:draw.color_mode_mismatch` | `ADR-0453` |
| 7 | `target.is_cel(Target) and draw.palette_index_bad(State, Target, Colour)` | `err:draw.palette_index_out_of_range` | `ADR-0453` |
| 8 | `fill.canvas_cells(State, Target) > limit.fill_cells_max` | `err:draw.work_limit_exceeded` | REQ-PXL-052, `AC-PXL-052.1` |
| 9 | `draw.settings_out_of_range(Settings)` | `err:tool.setting_out_of_range` | REQ-PXL-014, `REQ-PXL-049` |
| 10 | `target.is_override(Target) and override.layer_missing(State, Target)` | `err:override.layer_not_found` | REQ-EDIT-009 |
| 11 | `target.is_override(Target) and override.binding_missing(State, Target)` | `err:override.target_not_found` | REQ-EDIT-009 |
| 12 | `target.is_override(Target) and override.host_mismatch(State, Target)` | `err:override.host_mismatch` | REQ-EDIT-009 |
| 13 | `target.is_override(Target) and override.frame_outside(State, Target)` | `err:override.frame_out_of_range` | REQ-EDIT-009 |
| 14 | `target.is_override(Target) and draw.colour_mismatch(State, Target, Colour)` | `err:override.pixel_mode_mismatch` | REQ-EDIT-009, `ADR-0453` |
| 15 | `target.is_override(Target) and override.entry_parked_view(State, Target)` | `err:override.pixel_view_mismatch` | REQ-EDIT-009 |
| 16 | `target.is_override(Target) and override.entry_parked_other(State, Target)` | `err:override.pixel_entry_parked` | REQ-EDIT-009 |
| 17 | `target.is_override(Target) and override.fill_limit_hit(State, Target, Payload)` | `err:override.limit_exceeded` | REQ-EDIT-009 |
| 18 | `\+ fill.slice_supported(State, Payload)` | `err:draw.not_supported` | REQ-PXL-002 |
| 19 | `true` | `ok(fill.applied_state(State, Replica, Payload), fill.receipt(State, Payload), [])` | REQ-PXL-014, `REQ-PXL-049` |
`Target` is the `DrawTarget` of the payload, `Payload` the `FillInput`, and `Colour`, `X`, `Y`, `Settings`, `Tiled` its fields (`Tiled` is the snapshot of the Tiled Mode, `classic-gaps/tiled-drawing.md`; with `Off` the seed test is the canvas test of this section, and a wrapped axis accepts every seed on that axis). The predicates name the prose: `target.is_cel` and `target.is_override` split the two kinds of target, so the cel rows and the override rows never both apply. `draw.seed_in_canvas` is the canvas of a cel target and the view raster of an override target (stroke-model section 4.2 step 2). `fill.canvas_cells` is the canvas cell count of the target sprite, contiguous or global (section 1.5), and `draw.setting_out_of_range` is the range rule of the settings the payload carries (shade ramp, dynamics row, shape rotation, symmetry axis). The override rows are the gates of `cmd:override.pixel_paint` that stroke-model section 4.2 applies, one row per code. `err:draw.invalid_settings` is not a code of this command: `FillInput` carries no brush, tool or shape field that the rules of `errors.md` section 1.1 check for it. Row 1 is the envelope decoder's check, which precedes every other check of a `draw.*` command (`errors.md`, `err:draw.payload_too_large`).

```noema gen.FillInput
def gen.FillInput :: u64 -> u64 -> draw_target -> pixel_value -> u64 -> u64 -> fill_input.
gen.FillInput(Seed, Case, Target, Colour, Width, Height) :=
    FillInput(Target,
        tool.fill_settings(rand.range(seed.derive(Seed, "tolerance"), Case, 0, 255),
                           rand.pick(seed.derive(Seed, "contiguous"), Case, [true, false]),
                           rand.pick(seed.derive(Seed, "sample"), Case, [Layer(), VisibleComposite()])),
        Colour,
        rand.pick(seed.derive(Seed, "button"), Case, [Primary(), Secondary()]),
        rand.range(seed.derive(Seed, "x"), Case, 0, Width - 1),
        rand.range(seed.derive(Seed, "y"), Case, 0, Height - 1),
        Off()).
```

The predicates of the decision table of `cmd:draw.fill` (rows 2 and 8 to 9, and the function of row 9 named there) are the rules
stated above. `draw.seed_in_canvas` is tested for both kinds of target: row 2 has no `target.is_cel` guard, and for an override target the seed must lie in the view raster of the binding (stroke-model section 4.2 step 2; an unresolved binding passes row 2 and is refused by rows 10 to 13), with `err:draw.point_out_of_canvas` (ADR-1643 item 7; ledger WG-6781-C). [checks: PC-C1-75, PC-C1-76, AC-PXL-014.5]

```noema fill.predicates
def draw.seed_in_sprite :: option(sprite) -> int -> int -> tiled_mode -> bool.
draw.seed_in_sprite(SpOpt, X, Y, Tiled) :=
    case(SpOpt, [ None() => false,
                  Some(Sp) => tiled.in_canvas(Tiled, width(size(Sp)), height(size(Sp)), (X, Y)) ]).

def draw.seed_in_canvas :: app_state -> draw_target -> int -> int -> tiled_mode -> bool.
draw.seed_in_canvas(State, T, X, Y, Tiled) :=
    case(T, [ Cel(_) => draw.seed_in_sprite(target.sprite(State, T), X, Y, Tiled),
              Override(_, _, _) => override.seed_in_view_raster(State, T, X, Y) ]).

def override.seed_in_view_raster :: app_state -> draw_target -> int -> int -> bool.
override.seed_in_view_raster(State, T, X, Y) :=
    case(T,
         [ Cel(_) => true,
           Override(_, B, _) => case(target.holder(State, T),
                                     [ None() => true,
                                       Some(D) => case(target.find_binding(D, B),
                                                       [ None() => true,
                                                         Some(Rb) => X >= 0 and Y >= 0 and X < view_width(camera(Rb)) and Y < view_height(camera(Rb)) ]) ]) ]).

def fill.slice_supported :: app_state -> fill_input -> bool.
fill.slice_supported(State, P) :=
    target.is_cel(target(P)) and draw.ink_supported(InkParams(ink(settings(P)), colour(P), 255, None(), draw.transparent_index(State, target(P))))
    and ink_opacity(settings(P)) == 255.
```

## 1.2 Sample image

The matched value is read from the sample image of `settings.fill_sample` at the seed cell:

- `SampleSource::Layer`: the target layer's cel. Cells outside the cel bounds are transparent.
- `SampleSource::VisibleComposite`: `flatten(mode, layers, rect, palette)` of RAS (`raster/compositing.md` §8.5), with
  `mode` the sprite's colour mode, `layers` the visible layers of the target frame in bottom-to-top order, `rect` the
  canvas rectangle, and `palette` the sprite palette when the mode is Indexed (`None` otherwise).

The written values always come from the target layer (§1.4). The sample image only decides which cells match. The
`VisibleComposite` sample is the reference to the visible layers of the pixel editor Paint Bucket (`classic-gaps/tool-options.md`
§6.2), and `fill.visible_sample` defines it; a hidden layer does not take part in it. [checks: PC-C1-77, PC-C1-78, AC-PXL-014.9, AC-PXL-014.10]

### 1.3 Matching and region

Let `v0` be the sample at the seed cell. A cell `q` matches when `distance(sample(q), v0) ≤ tolerance`:

| Mode | distance |
|---|---|
| RGBA | `max(|Δr|, |Δg|, |Δb|, |Δa|)` on the 8-bit channels |
| Grayscale | `max(|Δv|, |Δa|)` |
| Indexed | `0` if the indices are equal, else `255` (RAS `raster/fill-and-masks.md` §8.1, `d_idx`): tolerance `0..=254` matches only equal indices and tolerance 255 matches every index |

The seed cell must be inside the canvas (err:draw.point_out_of_canvas). The region is:

- **Contiguous** (`fill_contiguous = true`): the cells reached from the seed by steps through matching cells,
  computed by breadth-first search with an explicit queue. A step goes to a neighbour by `fill_connectivity`
  (`Four`: left, right, up, down; `Eight`: those and the four diagonals) and, while Stop at grid is in effect, never
  across a grid line (`classic-gaps/tool-options.md` §6.1). The result is a set, so the visiting order does not change it.
- **Global** (`fill_contiguous = false`): every matching cell of the canvas.
[checks: PC-C1-79, PC-C1-80, AC-PXL-014.11, AC-PXL-014.12, AC-PXL-014.13, AC-PXL-014.1]

Cells outside the canvas are never in the region. The active selection mask (part B) is applied **during** the
search, not after it: a cell outside the mask is non-matching for the purpose of the search, so the breadth-first
search never passes through it. The seed cell must lie inside the mask, otherwise the region is empty and nothing is
written. In global mode the region is the matching cells that are inside the mask. Without an active mask every canvas
cell passes. Thus a fill cannot leak through a masked-off area (AC-PXL-014.3). The work bound of REQ-PXL-052 applies
to the canvas cell count. [checks: PC-C1-81, AC-PXL-014.14, AC-PXL-014.15, AC-PXL-014.16, AC-PXL-052.3]

### 1.4 Writing

Each cell of the region receives one `ink_apply` (`ink-modes.md` §2) with `src = colour` and `a8 = ink.effective_a8(255, ink_opacity)` (`ink-modes.md` §2.6; 255 at the default opacity),
with `dst` the target layer's current value at the cell (the layer, not the sample image). Shading (§4 of
`ink-modes.md`) moves each matched cell one ramp step, once. The bucket has no brush and no dynamics.
Symmetry does not mirror the bucket (ADR-0454). [checks: PC-C1-82, AC-PXL-014.21, AC-PXL-014.17, AC-PXL-1100.2]

The target cel is resolved by the rule of `stroke-model.md` §4 step 2: a linked cel writes to its holder, and an
absent cel is created at commit only when at least one written cell has a non-transparent value, with the bounding box
of those cells; when there is none (the region is empty, or every cell is outside the canvas or the mask) no cel is
created. Shading moves the region cells as §4 of `ink-modes.md` says. [checks: PC-C1-83, PC-C1-84, AC-PXL-014.18, AC-PXL-014.19]

The blocks below state §1.2 to §1.4. The layer sample (`SampleSource::Layer`) reads the target cel's image
(through its holder when linked), and cells outside the cel are transparent (`ras.pixel_at`). The visible-composite sample
is the RAS flatten of the visible layers at the target frame (`fill.visible_sample` of `classic-gaps/tool-options.md` §6.2, which
replaced the `unreachable("draw.slice.sample-visible-composite")` arm of ledger WG-6781-C, "Remaining"). The 4-connected region
with no grid stop (`fill.region_scan`) is the set of
matching cells of §1.3, computed by the scanline fill of `raster/fill-and-masks.md` §8.2 step 4 (marking on push, a visited
array of `width * height` entries indexed by `y * width + x`, so each cell is marked and tested in constant time). Its result is the
set of §1.3; the order of its cells is the order of the scan, which no output depends on (ledger WG-6781-C, row 27 as amended by row 46). The work bound counts the canvas cells, not the cells of that search (section 1.5; ADR-1645 P4, which replaces ledger
WG-6781-C, row 28).

```noema fill.region
def fill.sample :: sprite -> draw_target -> int -> int -> pixel_value.
fill.sample(Sp, T, X, Y) :=
    ras.pixel_at(draw.base_image(Sp, T), X - draw.origin_x(Sp, T), Y - draw.origin_y(Sp, T)).

def fill.sample_of :: sprite -> draw_target -> sample_source -> int -> int -> pixel_value.
fill.sample_of(Sp, T, Src, X, Y) :=
    case(Src, [ Layer() => fill.sample(Sp, T, X, Y),
                VisibleComposite() => fill.visible_sample(Sp, T, X, Y) ]).

def fill.matches :: sprite -> draw_target -> sample_source -> pixel_value -> int -> (int, int) -> bool.
fill.matches(Sp, T, Src, V0, Tol, Q) :=
    case(Q, [ Mk(X, Y) => draw.clip_cell(Sp, Q) and raster.tol_dist(fill.sample_of(Sp, T, Src, X, Y), V0) =< Tol ]).

def fill.idx :: sprite -> int -> int -> int.
fill.idx(Sp, X, Y) := Y * width(size(Sp)) + X.

def fill.visited :: (array(bool), array((int, int, int)), array((int, int))) -> int -> bool.
fill.visited(St, I) := case(St, [ Mk(Vis, Q, C) => array.at(Vis, I) ]).

def fill.free :: sprite -> draw_target -> sample_source -> pixel_value -> int -> (array(bool), array((int, int, int)), array((int, int))) -> int -> int -> bool.
fill.free(Sp, T, Src, V0, Tol, St, X, Y) :=
    ( draw.clip_cell(Sp, (X, Y))
      -> ( fill.matches(Sp, T, Src, V0, Tol, (X, Y)) and \+ fill.visited(St, fill.idx(Sp, X, Y)) )
      ; false ).

def fill.mark :: sprite -> (array(bool), array((int, int, int)), array((int, int))) -> int -> int -> (array(bool), array((int, int, int)), array((int, int))).
fill.mark(Sp, St, X, Y) :=
    case(St, [ Mk(Vis, Q, C) => (array.set(Vis, fill.idx(Sp, X, Y), true), Q, array.push(C, (X, Y))) ]).

def fill.push_span :: (array(bool), array((int, int, int)), array((int, int))) -> int -> int -> int -> (array(bool), array((int, int, int)), array((int, int))).
fill.push_span(St, Y, X, E) := case(St, [ Mk(Vis, Q, C) => (Vis, array.push(Q, (Y, X, E)), C) ]).

def fill.extend_left :: sprite -> draw_target -> sample_source -> pixel_value -> int -> (array(bool), array((int, int, int)), array((int, int))) -> int -> int -> ((array(bool), array((int, int, int)), array((int, int))), int).
fill.extend_left(Sp, T, Src, V0, Tol, St, X, Y) :=
    ( fill.free(Sp, T, Src, V0, Tol, St, X - 1, Y)
      -> fill.extend_left(Sp, T, Src, V0, Tol, fill.mark(Sp, St, X - 1, Y), X - 1, Y)
      ; (St, X) ).

def fill.extend_right :: sprite -> draw_target -> sample_source -> pixel_value -> int -> (array(bool), array((int, int, int)), array((int, int))) -> int -> int -> ((array(bool), array((int, int, int)), array((int, int))), int).
fill.extend_right(Sp, T, Src, V0, Tol, St, X, Y) :=
    ( fill.free(Sp, T, Src, V0, Tol, St, X + 1, Y)
      -> fill.extend_right(Sp, T, Src, V0, Tol, fill.mark(Sp, St, X + 1, Y), X + 1, Y)
      ; (St, X) ).

def fill.run_end :: sprite -> draw_target -> sample_source -> pixel_value -> int -> (array(bool), array((int, int, int)), array((int, int))) -> int -> int -> int -> ((array(bool), array((int, int, int)), array((int, int))), int).
fill.run_end(Sp, T, Src, V0, Tol, St, X, Y, R) :=
    ( X + 1 =< R and fill.free(Sp, T, Src, V0, Tol, St, X + 1, Y)
      -> fill.run_end(Sp, T, Src, V0, Tol, fill.mark(Sp, St, X + 1, Y), X + 1, Y, R)
      ; (St, X) ).

def fill.push_row :: sprite -> draw_target -> sample_source -> pixel_value -> int -> (array(bool), array((int, int, int)), array((int, int))) -> int -> int -> int -> (array(bool), array((int, int, int)), array((int, int))).
fill.push_row(Sp, T, Src, V0, Tol, St, Y, X, R) :=
    ( X > R -> St
    ; fill.free(Sp, T, Src, V0, Tol, St, X, Y)
      -> case(fill.run_end(Sp, T, Src, V0, Tol, fill.mark(Sp, St, X, Y), X, Y, R),
              [ Mk(St2, E) => fill.push_row(Sp, T, Src, V0, Tol, fill.push_span(St2, Y, X, E), Y, E + 1, R) ])
      ; fill.push_row(Sp, T, Src, V0, Tol, St, Y, X + 1, R) ).

def fill.pop_span :: sprite -> draw_target -> sample_source -> pixel_value -> int -> (array(bool), array((int, int, int)), array((int, int))) -> (int, int, int) -> (array(bool), array((int, int, int)), array((int, int))).
fill.pop_span(Sp, T, Src, V0, Tol, St, Span) :=
    case(Span, [ Mk(Y, XL, XR) =>
        case(fill.extend_left(Sp, T, Src, V0, Tol, St, XL, Y), [ Mk(St1, L) =>
        case(fill.extend_right(Sp, T, Src, V0, Tol, St1, XR, Y), [ Mk(St2, R) =>
        fill.push_row(Sp, T, Src, V0, Tol, fill.push_row(Sp, T, Src, V0, Tol, St2, Y - 1, L, R), Y + 1, L, R) ]) ]) ]).

def fill.scan :: sprite -> draw_target -> sample_source -> pixel_value -> int -> (array(bool), array((int, int, int)), array((int, int))) -> int -> (array(bool), array((int, int, int)), array((int, int))).
fill.scan(Sp, T, Src, V0, Tol, St, I) :=
    case(St, [ Mk(Vis, Q, C) =>
        ( I >= array.len(Q) -> St
        ; fill.scan(Sp, T, Src, V0, Tol, fill.pop_span(Sp, T, Src, V0, Tol, St, array.at(Q, I)), I + 1) ) ]).

def fill.scan_region :: sprite -> draw_target -> sample_source -> pixel_value -> int -> int -> int -> array((int, int)).
fill.scan_region(Sp, T, Src, V0, Tol, X, Y) :=
    case(fill.scan(Sp, T, Src, V0, Tol,
                   ( array.set(array.tabulate(width(size(Sp)) * height(size(Sp)), K, false), fill.idx(Sp, X, Y), true),
                     [ (Y, X, X) ],
                     [ (X, Y) ] ),
                   0),
         [ Mk(Vis, Q, C) => C ]).

def fill.index_cell :: int -> int -> (int, int).
fill.index_cell(W, K) := (ras.rem_euclid(K, W), K / W).

def fill.global :: sprite -> draw_target -> sample_source -> pixel_value -> int -> array((int, int)).
fill.global(Sp, T, Src, V0, Tol) :=
    array.filter(fill.matches(Sp, T, Src, V0, Tol),
                 array.tabulate(width(size(Sp)) * height(size(Sp)), fill.index_cell(width(size(Sp))))).

def fill.region_scan :: sprite -> draw_target -> tool_settings -> int -> int -> array((int, int)).
fill.region_scan(Sp, T, Set, X, Y) :=
    V0 is fill.sample_of(Sp, T, fill_sample(Set), X, Y),
    Tol is fill_tolerance(Set),
    ( fill.matches(Sp, T, fill_sample(Set), V0, Tol, (X, Y))
      -> ( fill_contiguous(Set) -> fill.scan_region(Sp, T, fill_sample(Set), V0, Tol, X, Y)
         ; fill.global(Sp, T, fill_sample(Set), V0, Tol) )
      ; [] ).

def fill.region :: sprite -> draw_target -> tool_settings -> int -> int -> array((int, int)).
fill.region(Sp, T, Set, X, Y) :=
    ( fill_contiguous(Set) and (\+ fill.scan_applies(Sp, Set))
      -> fill.region_general(Sp, T, Set, X, Y)
      ; fill.region_scan(Sp, T, Set, X, Y) ).

def draw.fill_payload_bytes :: fill_input -> int.
draw.fill_payload_bytes(P) := array.len(canon.encode.FillInput(P)).

def draw.gradient_payload_bytes :: gradient_input -> int.
draw.gradient_payload_bytes(P) := array.len(canon.encode.GradientInput(P)).

def fill.cells :: app_state -> fill_input -> array((int, int)).
fill.cells(S, P) :=
    case(target.sprite(S, target(P)),
         [ None() => [],
           Some(Sp) => fill.region(Sp, target(P), settings(P), x(P), y(P)) ]).

def fill.applied_state :: app_state -> replica_id -> fill_input -> app_state.
fill.applied_state(S, R, P) :=
    draw.commit(S, R, target(P), InkParams(ink(settings(P)), colour(P), 255, None(), draw.transparent_index(S, target(P))), fill.cells(S, P)).

def fill.receipt :: app_state -> fill_input -> draw_receipt.
fill.receipt(S, P) :=
    draw.receipt_for(S, target(P), InkParams(ink(settings(P)), colour(P), 255, None(), draw.transparent_index(S, target(P))), fill.cells(S, P)).

def fill.canvas_cells :: app_state -> draw_target -> int.
fill.canvas_cells(S, T) :=
    case(T,
         [ Override(_, _, _) => 0,
           Cel(_) => case(target.sprite(S, T),
                          [ None() => 0,
                            Some(Sp) => width(size(Sp)) * height(size(Sp)) ]) ]).
```

### 1.5 Limits

Canvas cells of the target sprite, at most 16,777,216, for a contiguous and a global fill alike. A fill on a larger
canvas returns err:draw.work_limit_exceeded before any write, even when the region it would fill is small. The bound is
the canvas cell count, as section 1.3 states, because a caller can read it (`qry:sprite.info`) before it submits the
fill, and a search count can be known only by running the search (ADR-1645 P4). [checks: AC-PXL-052.4]

## 2. Tolerance

`fill_tolerance` is `u8` in `0..=255` (colour.md §3). Tolerance 0 matches only equal values. The distances
of §1.3 are integers, so tolerance comparisons are exact. The metric is the one of RAS `flood_mask` (`raster/fill-and-masks.md` §8.1), which the magic
wand of Part B also uses (`../selection/shapes-and-wand.md` §4.2), so the bucket and the wand select the same cells on the same input. [checks: PC-C1-85, PC-C1-86, PC-C1-87, AC-PXL-014.20]

## 3. Gradient (REQ-PXL-015)

### type:GradientKind — Gradient kind (§3.1)

- **Owner:** PXL

```rust
pub enum GradientKind { Linear, Radial }
```

### type:GradientInput — Gradient input (§3.1)

- **Owner:** PXL

```rust
pub struct GradientInput {
    pub target: DrawTarget,
    pub settings: ToolSettings,        // gradient_kind, gradient_dither, ink (must not be Shading)
    pub start: Vec2,                   // GEO type, continuous raster position
    pub end: Vec2,
    pub start_colour: PixelValue,      // foreground, converted to the sprite mode
    pub end_colour: PixelValue,        // background, converted to the sprite mode
    pub tiled: TiledMode,              // snapshot of the sprite's Tiled Mode (REQ-PXL-875, ADR-1201); Off for a caller that omits it
}
```

### cmd:draw.gradient — Draw a linear or radial gradient

- **Satisfies:** REQ-PXL-015, REQ-PXL-049, REQ-PXL-052
- **Gating:** REQ-PXL-015, REQ-PXL-040, REQ-PXL-043, REQ-PXL-049, REQ-PXL-052, REQ-PXL-416, REQ-PXL-424
- **Effects:** none
- **Limits:** limit.fill_cells_max, limit.command_body_max
- **Generator:** gen.GradientInput
- **Payload:** `GradientInput` (type:GradientInput).
- **Result:** `DrawReceipt` (stroke-model.md §2).
- **Errors:** err:draw.target_not_found, err:draw.layer_locked, err:draw.layer_not_paintable, err:draw.color_mode_mismatch, err:draw.palette_index_out_of_range, err:draw.work_limit_exceeded, err:draw.invalid_point, err:draw.payload_too_large, err:tool.setting_out_of_range, err:tool.invalid_combination, err:override.layer_not_found, err:override.target_not_found, err:override.host_mismatch, err:override.frame_out_of_range, err:override.pixel_mode_mismatch, err:override.pixel_view_mismatch, err:override.pixel_entry_parked, err:override.limit_exceeded. The override codes are returned for an `Override` target only (stroke-model section 4.2).
- **Undo:** Undoable. One history entry.
- **Surfaces:** Gradient tool drag in the viewport; MCP tool `draw.gradient`; CLI `eidovra draw gradient`.
[checks: PC-C1-88, PC-C1-89, PC-C1-90, PC-C1-91, PC-C1-92]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `draw.gradient_payload_bytes(Payload) > limit.command_body_max` | `err:draw.payload_too_large` | REQ-PXL-043 |
| 2 | `target.is_cel(Target) and \+ target.cel_target_exists(State, Target)` | `err:draw.target_not_found` | REQ-PXL-040 |
| 3 | `target.is_cel(Target) and target.cel_layer_locked(State, Target)` | `err:draw.layer_locked` | REQ-PXL-416, `AC-PXL-416.2` |
| 4 | `target.is_cel(Target) and target.cel_layer_not_paintable(State, Target)` | `err:draw.layer_not_paintable` | REQ-PXL-416, `REQ-PXL-424` |
| 5 | `target.is_cel(Target) and (draw.colour_mismatch(State, Target, StartColour) or draw.colour_mismatch(State, Target, EndColour))` | `err:draw.color_mode_mismatch` | `ADR-0453` |
| 6 | `target.is_cel(Target) and (draw.palette_index_bad(State, Target, StartColour) or draw.palette_index_bad(State, Target, EndColour))` | `err:draw.palette_index_out_of_range` | `ADR-0453` |
| 7 | `gradient.canvas_cells(State, Target) > limit.fill_cells_max` | `err:draw.work_limit_exceeded` | REQ-PXL-052, `AC-PXL-052.1` |
| 8 | `draw.gradient_point_not_finite(Start, End)` | `err:draw.invalid_point` | REQ-PXL-015, `REQ-PXL-049` |
| 9 | `draw.settings_out_of_range(Settings)` | `err:tool.setting_out_of_range` | REQ-PXL-015 |
| 10 | `tool.ink_of(Settings) == Shading()` | `err:tool.invalid_combination` | REQ-PXL-015, `AC-PXL-015.3` |
| 11 | `target.is_override(Target) and override.layer_missing(State, Target)` | `err:override.layer_not_found` | REQ-EDIT-009 |
| 12 | `target.is_override(Target) and override.binding_missing(State, Target)` | `err:override.target_not_found` | REQ-EDIT-009 |
| 13 | `target.is_override(Target) and override.host_mismatch(State, Target)` | `err:override.host_mismatch` | REQ-EDIT-009 |
| 14 | `target.is_override(Target) and override.frame_outside(State, Target)` | `err:override.frame_out_of_range` | REQ-EDIT-009 |
| 15 | `target.is_override(Target) and draw.colour_mismatch(State, Target, Start)` | `err:override.pixel_mode_mismatch` | REQ-EDIT-009, `ADR-0453` |
| 16 | `target.is_override(Target) and override.entry_parked_view(State, Target)` | `err:override.pixel_view_mismatch` | REQ-EDIT-009 |
| 17 | `target.is_override(Target) and override.entry_parked_other(State, Target)` | `err:override.pixel_entry_parked` | REQ-EDIT-009 |
| 18 | `target.is_override(Target) and override.limit_hit(State, Target, Start)` | `err:override.limit_exceeded` | REQ-EDIT-009 |
| 19 | `true` | `ok(gradient.applied_state(State, Payload), draw.receipt(State, Payload), [])` | REQ-PXL-015, `REQ-PXL-049` |
`Target` is the `DrawTarget` of the payload and `Input` the `GradientInput`. `Start` and `End` are its endpoints; `draw.gradient_point_not_finite` is the rule of `errors.md` section 1.1 for `err:draw.invalid_point` on a gradient, a non-finite endpoint, and no other coordinate rule applies to a gradient. `gradient.canvas_cells` is the cell count of the canvas, or of the view raster of an override target (`REQ-PXL-052`). The row for `err:tool.invalid_combination` is the shading rule of `AC-PXL-015.3`.

```noema gen.GradientInput
def gen.GradientInput :: u64 -> u64 -> draw_target -> pixel_value -> pixel_value -> u64 -> u64 -> gradient_input.
gen.GradientInput(Seed, Case, Target, StartColour, EndColour, Width, Height) :=
    GradientInput(Target,
        tool.gradient_settings(rand.pick(seed.derive(Seed, "kind"), Case, [Linear(), Radial()]), InkNormal()),
        Vec2(rand.range(seed.derive(Seed, "x0"), Case, 0, Width - 1), rand.range(seed.derive(Seed, "y0"), Case, 0, Height - 1)),
        Vec2(rand.range(seed.derive(Seed, "x1"), Case, 0, Width - 1), rand.range(seed.derive(Seed, "y1"), Case, 0, Height - 1)),
        StartColour, EndColour, Off()).
```

### 3.2 Parameter

For a cell centre `p = (i + 0.5, j + 0.5)`, with `d = end − start`:

- Linear: `t = clamp( ((p − start)·d) / (d·d), 0, 1 )`.
- Radial: `t = clamp( |p − start| / |d| , 0, 1 )`.
- If `start = end` (`d·d = 0`), `t = 0` everywhere (solid start colour).

All operations are `f64` with `+ − × ÷` and `sqrt` (correctly rounded, contracts.md §10). [checks: PC-C1-93]

The parameter of cell `(i, j)` as a function (the operations in the order written, by the float rule of `traceability/mechanical-forms.md` section 2):

```noema gradient.parameter
def gradient.clamp01 :: f64 -> f64.
gradient.clamp01(T) := ( T < 0.0 -> 0.0 ; ( T > 1.0 -> 1.0 ; T ) ).
def gradient.direction_dot :: vec2 -> vec2 -> f64.
gradient.direction_dot(Start, End) := (x(End) - x(Start)) * (x(End) - x(Start)) + (y(End) - y(Start)) * (y(End) - y(Start)).
def gradient.linear_t :: vec2 -> vec2 -> int -> int -> f64.
gradient.linear_t(Start, End, I, J) :=
    gradient.clamp01(((f64.of_int(I) + 0.5 - x(Start)) * (x(End) - x(Start)) + (f64.of_int(J) + 0.5 - y(Start)) * (y(End) - y(Start)))
                     / gradient.direction_dot(Start, End)).
def gradient.radial_t :: vec2 -> vec2 -> int -> int -> f64.
gradient.radial_t(Start, End, I, J) :=
    gradient.clamp01(f64.sqrt((f64.of_int(I) + 0.5 - x(Start)) * (f64.of_int(I) + 0.5 - x(Start))
                              + (f64.of_int(J) + 0.5 - y(Start)) * (f64.of_int(J) + 0.5 - y(Start)))
                     / f64.sqrt(gradient.direction_dot(Start, End))).
def gradient.parameter :: gradient_kind -> vec2 -> vec2 -> int -> int -> f64.
gradient.parameter(Kind, Start, End, I, J) :=
    ( gradient.direction_dot(Start, End) == 0.0
      -> 0.0
      ; ( Kind == Linear() -> gradient.linear_t(Start, End, I, J) ; gradient.radial_t(Start, End, I, J) )).
```

### 3.3 Colour

For RGBA: each channel `c = rhe_f64(c0 + (c1 − c0)·t)`, where `rhe_f64` is round half to even of an `f64`
(contracts.md §10.7), applied to all four channels. Grayscale: `v` and `a` interpolated the same way.
Indexed: both colours are looked up in the palette to RGBA (`raster/colour-modes.md`, `indexed_to_rgba`),
interpolated as RGBA, and mapped back with `nearest_index` (RAS; ties to the lowest index).

The interpolated colour is the `src` of `ink_apply` with `a8 = ink.effective_a8(255, ink_opacity)` (`ink-modes.md` §2.6), applied in row-major order over the
cells of the canvas and the selection mask. Alpha results are canonical (RAS). [checks: PC-C1-94, PC-C1-95, AC-PXL-1100.2]

**Dithering.** `gradient_dither` (`colour.md` §3) is the Gradient dithering choice of the pixel editor Context Bar: None,
Bayer Matrix 2x2, 4x4 or 8x8. With `NoDither` (the default) the colour of each cell is the one above. With a Bayer choice
the colour of each cell is `start_colour` or `end_colour` by the ordered threshold rule of `classic-gaps/tool-options.md` §7
(ADR-1190), which replaces the earlier decision that no dithering is offered; the cell still goes through `ink_apply`
and the mask. AC-PXL-015.1 and AC-PXL-015.2 are stated for `NoDither`, the setting that `tool.gradient_settings` builds. [checks: PC-C1-96, PC-C1-97, AC-PXL-015.4, AC-PXL-015.5, AC-PXL-015.6]

### 3.4 Writing region

All cells of the canvas inside the active selection mask (the whole canvas when no mask is active). The target cel is
resolved by `stroke-model.md` §4 step 2 (a linked cel writes to its holder; an absent cel is created at commit only when
a written cell has a non-transparent value), and the cel grows to contain every written cell (stroke-model §4 step 9). [checks: PC-C1-98, PC-C1-99, AC-PXL-015.7]

## 4. Blur (REQ-PXL-016, stroke tool)

Blur is a stroke tool with no ink. Its stamp rule replaces the ink application of stroke-model §4 step 8.
Reads use the **stroke-start snapshot `S`** of the cel (stroke-model §4 step 8), so no visit reads a pixel
written earlier in the same stroke. [checks: PC-C1-100, PC-C1-101]

For a visit at pixel `p` with dynamics alpha `a8`:

1. Gather the 3 × 3 window `W(p)` of cells `q = p + (dx, dy)`, `dx, dy ∈ {−1, 0, 1}`, restricted to the canvas.
   A cell inside the canvas but outside the cel bounds has `S(q) = transparent`.
2. Let `n` be the number of window cells inside the canvas (`1..=9`), and in RGBA mode let
   `A = Σ alpha(S(q))`. Premultiplied colour sums: `P_c = Σ c(S(q)) · alpha(S(q))` per colour channel.
3. Averaged value `B`: `alpha_B = rhe(A, n)`; each colour channel `c_B = rhe(P_c, A)` when `A > 0`, else 0.
4. Blend with the destination: each channel `v' = rhe(dst.k · (255 − a8) + B.k · a8, 255)` including alpha,
   then canonicalise.

Grayscale: the same rule with `v` as the colour channel. Indexed (ADR-1250, which replaces the earlier refusal; the pixel editor's Blur ink has an Indexed
form): each window cell `q` inside the canvas whose index is not the transparent index (the transparent index counts as a pixel only on a
Background layer) and whose palette entry has alpha above 0 contributes its palette entry; with `m` such cells and sums `R, G, B, A` of the entry channels,
the averaged value is `(rhe(R, m), rhe(G, m), rhe(B, m), rhe(A, n))` (`m = 0` leaves the pixel unchanged). It is blended with the palette
entry of the destination index (alpha 0 for the transparent index) as step 4 (`rhe` of `dst.k · (255 − a8) + B.k · a8` over 255), and the result is the transparent index when the
blended alpha is below 128, otherwise the nearest palette entry by the rule of `color-image/convert-replace.md` §4.2 (squared Euclidean distance over the integer Q12 OKLab tables, ties to the lowest
index). Blur uses the brush, symmetry and dynamics of the stroke as usual. [checks: PC-C1-102, AC-PXL-016.3, AC-PXL-1070.3, AC-PXL-016.4]

## 5. Jumble (REQ-PXL-017, stroke tool)

Jumble replaces pixels with pixels taken from the neighbourhood. It is seeded and uses the snapshot `S`. [checks: AC-PXL-017.1]

Let `n` be the visit counter over the whole stroke, in visit order, starting at 0. For a visit at `p`:

1. `r1 = draw_u64(seed, 2n)`. The visit is jumbled when `(r1 mod 255) < a8` (so probability `a8 / 255`).
   When it is not jumbled, the pixel is unchanged. The rule is the exact count of the seeded draws: the visit is
   jumbled exactly when the integer `r1 mod 255` is less than `a8`, so over the 255 residues of the draw the
   jumble count is exactly `a8` (not a probability).
2. `k = draw_u64(seed, 2n + 1) mod 9`. The offset is entry `k` of the row-major list of the 3 × 3 offsets
   `(−1,−1), (0,−1), (1,−1), (−1,0), (0,0), (1,0), (−1,1), (0,1), (1,1)`.
3. If `p + offset` is outside the canvas, the pixel is unchanged. Else the pixel becomes `S(p + offset)`
   (transparent outside the cel bounds), a copy with no blending.
[checks: AC-PXL-017.2, AC-PXL-017.3, AC-PXL-017.4, AC-PXL-017.1]

The counter `n` advances for every visit, jumbled or not, so the sequence is independent of the outcome.
Jumble is deterministic for a payload (contracts.md §12). On an Indexed sprite the index of `S(p + offset)` is copied (the same rule on indices, ADR-1250; the pixel editor's Jumble has an Indexed form). [checks: AC-PXL-017.5]

## 6. Requirements

### REQ-PXL-014 — Paint bucket

- **Statement:** The paint bucket writes the region of §1.3 with one ink application per cell (§1.4), using the sample rules of §1.2.
- **Priority:** must

```noema fixture.colour
def fixture.colour :: array(int) -> pixel_value.
fixture.colour(C) := Rgba(Rgba8(array.at(C, 0), array.at(C, 1), array.at(C, 2), array.at(C, 3))).

def fixture.paint_dot :: fixture_sprite -> array(int) -> fixture_sprite.
fixture.paint_dot(F, D) :=
    FixtureSprite(fx.next(fx.stroke(F, fx.stroke_input(F, Pencil(),
                  fixture.colour([array.at(D, 2), array.at(D, 3), array.at(D, 4), array.at(D, 5)]),
                  [(array.at(D, 0), array.at(D, 1)), (array.at(D, 0), array.at(D, 1))]))),
                  document(F), sprite(F), frame(F), layer(F), layers(F)).

def fixture.painted :: sprite_size -> array(array(int)) -> fixture_sprite.
fixture.painted(Size, Dots) := array.fold(fixture.paint_dot, fixture.sprite(Size, Rgba()), Dots).
```

```noema fixture.fill
def fixture.fill_settings :: app_state -> int -> bool -> sample_source -> tool_settings.
fixture.fill_settings(S, Tol, Contig, Src) :=
    B is fx.settings(S, PaintBucket()),
    ToolSettings(tool(B), brush(B), ink(B), pixel_perfect(B), shade_ramp(B), spray_density(B), Tol, Contig, Src,
                 gradient_kind(B), shape_rotation(B), dynamics(B), shape_filled(B), corner_radius(B), text(B),
                 pick_mode(B), pick_source(B), move_auto_select(B), fill_connectivity(B), fill_stop_at_grid(B),
                 gradient_dither(B), ink_opacity(B)).

def fixture.fill_input :: fixture_sprite -> tool_settings -> pixel_value -> pointer_button -> int -> int -> fill_input.
fixture.fill_input(F, Set, Colour, Button, X, Y) := FillInput(fixture.target(F), Set, Colour, Button, X, Y, Off()).
```


#### AC-PXL-014.1 — Contiguous region

- **Criterion:** For 2,000 random images (up to 64 × 64, RGBA) and random seeds, the contiguous region equals the 4-connected component of matching cells found by an independent flood fill. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, (array(array(range(int, 0, 255), 6, 6), 0, 64), array(range(int, 0, 255), 5, 5)),
        holds((Dots is fst(C), Ps is snd(C), W is 1 + array.at(Ps, 0) rem 64, H is 1 + array.at(Ps, 1) rem 64, X is array.at(Ps, 2), Y is array.at(Ps, 3), Tol is array.at(Ps, 4),
               F is fixture.painted(SpriteSize(W, H), Dots), S0 is state(F),
               P is fixture.fill_input(F, fixture.fill_settings(S0, Tol, true, Layer()), fixture.colour([0, 0, 0, 255]), Primary(), X, Y),
               R is cmd:draw.fill(target(P), settings(P), colour(P), x(P), y(P), tiled(P), P, fx.replica, S0),
               obs.layer_image(fx.after(R, S0), F, layer(F), W, H)
                   == raster.flood_fill_image(obs.layer_image(S0, F, layer(F), W, H), W, H, X, Y, Tol, colour(P))))).
evidence := sampled(2000).
```

#### AC-PXL-014.2 — Tolerance rule

- **Criterion:** For 10,000 random RGBA pairs and tolerances `0..=255`, the match predicate equals `max channel difference ≤ tolerance`. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, array(range(int, 0, 255), 9, 9),
        holds((A is fixture.colour([array.at(P, 0), array.at(P, 1), array.at(P, 2), array.at(P, 3)]),
               B is fixture.colour([array.at(P, 4), array.at(P, 5), array.at(P, 6), array.at(P, 7)]),
               T is array.at(P, 8),
               (raster.tol_dist(A, B) =< T) == (colour.max_channel_difference(A, B) =< T)))).
evidence := sampled(10000).
```

#### AC-PXL-014.3 — Mask stops the search

- **Criterion:** For 2,000 random RGBA images (up to 64 × 64) with two same-coloured regions separated by a masked-off band, and random seeds inside one region, the contiguous fill writes exactly the matching cells of the seed's region inside the mask, and nothing across the band. A seed outside the mask writes nothing. Zero differences against an independent flood fill that treats masked-off cells as non-matching.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, pxl_masked_two_region_case,
        (holds(raster.contains(mask(I), x(I), y(I)))
         => holds(array.sort(fill.cells(state(I), input(I))) == array.sort(pxl.flood_reference_masked(sprite(I), target(I), settings(I), mask(I), x(I), y(I)))))
        & (holds(\+ raster.contains(mask(I), x(I), y(I)))
           => holds(fill.cells(state(I), input(I)) == []))).
evidence := sampled(gen.MaskedTwoRegionImage, 2000).
```

#### AC-PXL-014.6 — Indexed tolerance matches the wand

- **Criterion:** For 1,000 random Indexed images (up to 64 × 64) with random seeds and tolerances `0..=255`, in both contiguous and global modes and with no mask, the cells written by the paint bucket equal the cells selected by `cmd:mask.magic_wand` with the same sample, seed, tolerance and contiguity; with tolerance 255 both are every cell reachable (contiguous) or every cell (global), and with tolerance 254 both are only the cells whose index equals the seed index. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, pxl_indexed_fill_case,
        holds(array.sort(fill.cells(state(I), input(I)))
              == raster.cells(wand.reference_region(wand.sample(state(I), document(I), sprite_id(I), target(I), fill_sample(settings(I))),
                                                    x(I), y(I), fill_tolerance(settings(I)), fill_contiguous(settings(I)))))
        & (holds(fill_tolerance(settings(I)) == 255)
           => holds(array.len(fill.cells(state(I), input(I))) == width(size(sprite(I))) * height(size(sprite(I)))))
        & (holds(fill_tolerance(settings(I)) == 254)
           => holds(array.all(fill.cells(state(I), input(I)),
                              C => fill.sample(sprite(I), target(I), fst(C), snd(C)) == fill.sample(sprite(I), target(I), x(I), y(I)))))).
evidence := sampled(gen.IndexedFillCase, 1000).
```

#### AC-PXL-014.5 — Seed outside the canvas

- **Criterion:** `cmd:draw.fill` with a seed cell outside the canvas returns err:draw.point_out_of_canvas for 1,000 random seeds, including cells beyond `i32` bounds of the canvas, and changes no state; for an `Override` target whose binding resolves, the canvas is the view raster of the binding and a seed outside it returns the same code for 1,000 random seeds (ADR-1643 item 7). Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, array(range(int, -2147483648, 2147483647), 2, 2),
        holds((X is array.at(S, 0), Y is array.at(S, 1), X < 0 or X >= 64 or Y < 0 or Y >= 64))
        => holds((X is array.at(S, 0), Y is array.at(S, 1),
                  F is fixture.sprite(SpriteSize(64, 64), Rgba()),
                  P is fixture.fill_input(F, fixture.fill_settings(state(F), 0, true, Layer()), fixture.colour([0, 0, 0, 255]), Primary(), X, Y),
                  cmd:draw.fill(target(P), settings(P), colour(P), x(P), y(P), tiled(P), P, fx.replica, state(F)) == Err("draw.point_out_of_canvas"))))
    & all(S, pxl_override_seed_outside_view_raster_case,
        holds(cmd:draw.fill(target(input(S)), settings(input(S)), colour(input(S)), x(input(S)), y(input(S)), tiled(input(S)), input(S), replica(S), state(S)) == Err("draw.point_out_of_canvas"))).
evidence := [sampled(1000), sampled(gen.SeedOutsideViewRaster, 1000)].
```

#### AC-PXL-014.4 — Bucket into a frame with no cel

- **Criterion:** For 1,000 random fills into frames without a cel, a cel is created with bounds equal to the bounding box of the written cells, or no cel is created when the region is empty (`stroke-model.md` §4 step 2). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, pxl_fill_into_empty_frame_case,
        holds(draw.target_cel_bounds(fill.applied_state(state(F), replica(F), input(F)), target(input(F)))
              == pxl.bounding_box(fill.cells(state(F), input(F))))).
evidence := sampled(gen.FillIntoFrameWithoutCel, 1000).
```

#### AC-PXL-014.7 — Seed outside the canvas changes no state

- **Criterion:** cmd:draw.fill with a seed cell outside the canvas returns err:draw.point_out_of_canvas and changes no state. Fails when the result is any other value or the state after the command differs from the state before it.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, array(range(int, -2147483648, 2147483647), 2, 2),
        holds((X is array.at(S, 0), Y is array.at(S, 1), X < 0 or X >= 64 or Y < 0 or Y >= 64))
        => holds((X is array.at(S, 0), Y is array.at(S, 1),
                  F is fixture.sprite(SpriteSize(64, 64), Rgba()),
                  P is fixture.fill_input(F, fixture.fill_settings(state(F), 0, true, Layer()), fixture.colour([0, 0, 0, 255]), Primary(), X, Y),
                  R is cmd:draw.fill(target(P), settings(P), colour(P), x(P), y(P), tiled(P), P, fx.replica, state(F)),
                  fx.refused(R) == "draw.point_out_of_canvas" and fx.after(R, state(F)) == state(F)))).
evidence := universal.
```

#### AC-PXL-014.8 — Override codes only for an Override target

- **Criterion:** A fill whose target is not an Override target returns no override code (stroke-model section 4.2). Fails when a fill with a non-Override target returns an override code.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Ps, array(range(int, 0, 255), 5, 5),
        holds((W is 1 + array.at(Ps, 0) rem 64, H is 1 + array.at(Ps, 1) rem 64, X is array.at(Ps, 2), Y is array.at(Ps, 3), Tol is array.at(Ps, 4),
               F is fixture.sprite(SpriteSize(W, H), Rgba()), S0 is state(F),
               P is fixture.fill_input(F, fixture.fill_settings(S0, Tol, true, Layer()), fixture.colour([0, 0, 0, 255]), Primary(), X, Y),
               R is cmd:draw.fill(target(P), settings(P), colour(P), x(P), y(P), tiled(P), P, fx.replica, S0),
               array.all(["override.layer_not_found", "override.target_not_found", "override.host_mismatch", "override.frame_out_of_range", "override.pixel_mode_mismatch", "override.pixel_view_mismatch", "override.pixel_entry_parked", "override.limit_exceeded"], K => fx.refused(R) \== K)))).
evidence := universal.
```

#### AC-PXL-014.9 — Written values come from the target layer

- **Criterion:** A fill whose sample image differs from the target layer writes values equal to the target layer's values (section 1.4). Fails when any written value differs from the target layer's value at that cell.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("paint-bucket-target-layer"), fixture("sample-image-other-layer")].
do := [cmd_draw_fill(seed, sample_image(other_layer))].
golden := reference_fill_output(target_layer).
tolerance := exact.
expect := [written_values == target_layer_values].
```

#### AC-PXL-014.10 — Hidden layer takes no part in VisibleComposite

- **Criterion:** A fill with the VisibleComposite sample takes no part of a hidden layer: the hidden layer does not affect which cells match. Fails when the set of matched cells changes with the hidden layer present.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("composite-with-hidden-layer", hidden_layer)].
do := [cmd_draw_fill(seed, sample(VisibleComposite()))].
golden := reference_fill_output(composite_without_hidden_layer).
tolerance := exact.
expect := [matched_cells == reference_matched_cells].
```

#### AC-PXL-014.11 — Eight connectivity includes the four diagonals

- **Criterion:** A contiguous fill with Eight connectivity includes the diagonal neighbours: those of Four and the four diagonals. Fails when a diagonal neighbour of a matched cell is not in the region.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("diagonal-neighbour-pattern")].
do := [cmd_draw_fill(seed, connectivity(Eight()))].
golden := reference_fill_output(eight_connected).
tolerance := exact.
expect := [region_includes_diagonal_neighbours == true].
```

#### AC-PXL-014.12 — Stop at grid does not cross a grid line

- **Criterion:** A contiguous fill with Stop at grid on does not cross a grid line. Fails when the region contains cells on both sides of a grid line.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("grid-lines-on", stop_at_grid(true))].
do := [cmd_draw_fill(seed, stop_at_grid(true))].
golden := reference_fill_output(stop_at_grid).
tolerance := exact.
expect := [region_crosses_grid_line == false].
```

#### AC-PXL-014.13 — Global fill writes every matching canvas cell

- **Criterion:** A global fill (fill_contiguous false) writes the region of every matching cell of the canvas. Fails when a matching canvas cell is missing from the region or a non-matching cell is in it.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("matching-cells-not-connected")].
do := [cmd_draw_fill(seed, fill_contiguous(false))].
golden := reference_fill_output(global).
tolerance := exact.
expect := [region == every_matching_canvas_cell].
```

#### AC-PXL-014.14 — No cell outside the canvas is written

- **Criterion:** Cells outside the canvas are never in the region of a fill or a gradient, for a seed or cells near the canvas edge. Fails when a cell outside the canvas is written by a fill or a gradient.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("seed-and-cells-near-canvas-edge")].
do := [cmd_draw_fill(seed_near_edge), cmd_draw_gradient(near_edge)].
golden := reference_fill_output(inside_canvas_only).
tolerance := exact.
expect := [cells_written_outside_canvas == 0].
```

#### AC-PXL-014.15 — Global fill with a mask

- **Criterion:** In global mode the region is the matching cells that are inside the active mask. Fails when the region contains a matching cell outside the mask or lacks a matching cell inside it.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("global-fill-with-mask")].
do := [cmd_draw_fill(seed, fill_contiguous(false))].
golden := reference_fill_output(global_masked).
tolerance := exact.
expect := [region == matching_cells_inside_mask].
```

#### AC-PXL-014.16 — Without an active mask every canvas cell is a candidate

- **Criterion:** Without an active mask every canvas cell passes the mask test. Fails when a canvas cell is rejected by the mask test while no mask is active.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("no-active-mask")].
do := [cmd_draw_fill(seed)].
golden := reference_fill_output(no_mask).
tolerance := exact.
expect := [every_canvas_cell_candidate == true].
```

#### AC-PXL-014.17 — Symmetry does not mirror the bucket

- **Criterion:** Symmetry does not mirror the paint bucket (ADR-0454): a fill with symmetry on writes the same cells as the fill with symmetry off. Fails when the fill with symmetry on writes any cell that the fill with symmetry off does not write, or the reverse.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("symmetry-on-bucket")].
do := [cmd_draw_fill(seed)].
golden := reference_fill_output(symmetry_off).
tolerance := exact.
expect := [written_cells == reference_written_cells].
```

#### AC-PXL-014.18 — Empty region creates no cel

- **Criterion:** When the region is empty, or every cell is outside the canvas or the mask, no cel is created. Fails when a cel is created for such a fill into a frame with no cel.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, fill_into_frame_without_cel, holds(fill.region_empty(F) or fill.all_cells_outside_or_masked(F)) => holds(draw.cel_created(F) == false)).
evidence := universal.
```

#### AC-PXL-014.19 — Transparent written cells create no cel

- **Criterion:** A cel is created at commit only when at least one written cell has a non-transparent value; when every written cell is transparent, no cel is created. Fails when a cel is created with only transparent written cells, or is not created when one written cell is non-transparent.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("frame-without-cel"), fixture("all-written-cells-transparent")].
do := [cmd_draw_fill(seed), commit()].
golden := reference_commit(no_cel).
tolerance := exact.
expect := [cel_created_all_transparent == false, cel_created_one_non_transparent == true].
```

#### AC-PXL-014.20 — Bucket and wand select the same cells

- **Criterion:** The paint bucket and the magic wand, on the same input and tolerance, select the same cells. Fails when the cells selected by the paint bucket differ from those selected by the magic wand on any input.
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, fill_input, holds(draw.bucket_selected_cells(F) == mask.wand_selected_cells(F))).
evidence := universal.
```

#### AC-PXL-014.21 — Shading moves each matched cell one ramp step, once

- **Criterion:** A paint bucket fill with Shading moves each matched cell one ramp step, once. Fails when a matched cell moves by other than one ramp step or moves more than once.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("shading-ramp-sprite"), fixture("matched-region")].
do := [cmd_draw_fill(seed, ink(Shading()))].
expect := [each_matched_cell_ramp_step == 1, matched_cell_moves_per_cell == 1].
```

### REQ-PXL-015 — Gradient

- **Statement:** The gradient writes the colours of §3.3 at the parameters of §3.2 over the region of §3.4.
- **Priority:** must

#### AC-PXL-015.1 — Linear endpoints

- **Criterion:** For 1,000 random linear gradients with `start ≠ end` and arbitrary continuous `start` and `end`, (a) the cell whose centre is nearest `start` has `0 ≤ t ≤ √2 / (2·|d|)`, and the cell nearest `end` has `1 − √2 / (2·|d|) ≤ t ≤ 1`, where `t` is computed by §3.2; (b) for 1,000 further gradients whose `start` is a cell centre, the cell at `start` has `t = 0` exactly, and its colour equals `start_colour`. Zero violations. The bound of (a) holds because the nearest cell centre lies within `√2/2` of `start` (or `end`), so its projection on `d` is at most that distance times `|d|`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, pxl_linear_gradient_case,
        holds(array.all([f64.sqrt((x(end(G)) - x(start(G))) * (x(end(G)) - x(start(G))) + (y(end(G)) - y(start(G))) * (y(end(G)) - y(start(G))))],
                        L => 0.0 =< gradient.parameter(Linear(), start(G), end(G), fst(gradient.nearest_cell(start(G))), snd(gradient.nearest_cell(start(G))))
                             and gradient.parameter(Linear(), start(G), end(G), fst(gradient.nearest_cell(start(G))), snd(gradient.nearest_cell(start(G))))
                                   =< f64.sqrt(2.0) / (2.0 * L)
                             and 1.0 - f64.sqrt(2.0) / (2.0 * L)
                                   =< gradient.parameter(Linear(), start(G), end(G), fst(gradient.nearest_cell(end(G))), snd(gradient.nearest_cell(end(G))))
                             and gradient.parameter(Linear(), start(G), end(G), fst(gradient.nearest_cell(end(G))), snd(gradient.nearest_cell(end(G)))) =< 1.0)))
    & all(G, pxl_linear_gradient_cell_centre_case,
        holds(gradient.parameter(Linear(), start(G), end(G), cell_i(G), cell_j(G)) == 0.0
              and gradient.colour_at(input(G), cell_i(G), cell_j(G)) == start_colour(input(G)))).
evidence := [sampled(gen.LinearGradient, 1000), sampled(gen.LinearGradientStartOnCellCentre, 1000)].
```

#### AC-PXL-015.2 — Radial parameter

- **Criterion:** For 1,000 random radial gradients, every cell's `t` equals `clamp(|p − start| / |d|, 0, 1)` exactly in `f64`, and the written colour equals the §3.3 rounding of that `t`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, pxl_radial_gradient_case,
        holds(array.all(gradient.cells(state(G), input(G)),
                        C => array.all([f64.sqrt((f64.of_int(fst(C)) + 0.5 - x(start(G))) * (f64.of_int(fst(C)) + 0.5 - x(start(G)))
                                                 + (f64.of_int(snd(C)) + 0.5 - y(start(G))) * (f64.of_int(snd(C)) + 0.5 - y(start(G))))
                                          / f64.sqrt((x(end(G)) - x(start(G))) * (x(end(G)) - x(start(G))) + (y(end(G)) - y(start(G))) * (y(end(G)) - y(start(G))))],
                                         R => gradient.parameter(Radial(), start(G), end(G), fst(C), snd(C)) == ( R < 0.0 -> 0.0 ; R > 1.0 -> 1.0 ; R )
                                              and gradient.written_colour(state(G), input(G), fst(C), snd(C))
                                                  == gradient.rounded_colour(colour_mode(sprite(G)), start_colour(input(G)), end_colour(input(G)),
                                                                             gradient.parameter(Radial(), start(G), end(G), fst(C), snd(C))))))).
evidence := sampled(gen.RadialGradient, 1000).
```

```noema fixture.gradient
def fixture.gradient_settings :: app_state -> ink_mode -> tool_settings.
fixture.gradient_settings(S, Ink) :=
    B is fx.settings(S, Gradient()),
    ToolSettings(tool(B), brush(B), Ink, pixel_perfect(B), shade_ramp(B), spray_density(B), fill_tolerance(B), fill_contiguous(B),
                 fill_sample(B), gradient_kind(B), shape_rotation(B), dynamics(B), shape_filled(B), corner_radius(B), text(B),
                 pick_mode(B), pick_source(B), move_auto_select(B), fill_connectivity(B), fill_stop_at_grid(B),
                 gradient_dither(B), ink_opacity(B)).

def fixture.gradient_input :: fixture_sprite -> tool_settings -> vec2 -> vec2 -> pixel_value -> pixel_value -> gradient_input.
fixture.gradient_input(F, Set, Start, End, SC, EC) := GradientInput(fixture.target(F), Set, Start, End, SC, EC, Off()).
```


#### AC-PXL-015.3 — Shading rejected

- **Criterion:** A gradient with ink `Shading` returns err:tool.invalid_combination for 1,000 random inputs; zero acceptances.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, array(range(int, 0, 63), 6, 6),
        holds((W is 1 + array.at(C, 0), H is 1 + array.at(C, 1),
               F is fixture.sprite(SpriteSize(W, H), Rgba()),
               P is fixture.gradient_input(F, fixture.gradient_settings(state(F), Shading()),
                                           Vec2(f64.of_int(array.at(C, 2)), f64.of_int(array.at(C, 3))),
                                           Vec2(f64.of_int(array.at(C, 4)), f64.of_int(array.at(C, 5))),
                                           fixture.colour([0, 0, 0, 255]), fixture.colour([255, 255, 255, 255])),
               cmd:draw.gradient(target(P), settings(P), start(P), end(P), start_colour(P), end_colour(P), P, state(F)) == Err("tool.invalid_combination")))).
evidence := sampled(1000).
```

#### AC-PXL-015.4 — NoDither gives the interpolated colour of each cell

- **Criterion:** With NoDither (the default) the colour of each cell is the interpolated colour of section 3.3 at the cell's parameter. Fails when a cell's colour is not that interpolated colour.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, gradient_input, holds(dither(G) == NoDither()) => holds(array.all(draw.gradient_cells(G), C => draw.cell_colour(G, C) == gradient.interpolated_colour(G, draw.cell_t(G, C))))).
evidence := universal.
```

#### AC-PXL-015.5 — Bayer threshold choice

- **Criterion:** With a Bayer dither choice each cell is start_colour or end_colour by the ordered threshold rule of classic-gaps/tool-options.md section 7. Fails when a cell takes a colour other than the one this rule gives.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("gradient-bayer-dither")].
do := [cmd_draw_gradient(dither(Bayer()))].
golden := reference_gradient_threshold(ordered_threshold_rule).
tolerance := exact.
expect := [each_cell_start_or_end_colour == true, each_cell_by_threshold_rule == true].
```

#### AC-PXL-015.6 — Gradient cells go through ink_apply and the mask

- **Criterion:** With a Bayer choice each gradient cell still goes through ink_apply and the mask. Fails when a cell is written without ink_apply or without the mask.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("gradient-bayer-dither-with-mask")].
do := [cmd_draw_gradient(dither(Bayer()))].
golden := reference_gradient_ink_apply().
tolerance := exact.
expect := [each_written_cell_through_ink_apply == true, each_written_cell_through_mask == true].
```

#### AC-PXL-015.7 — Gradient region with and without a mask

- **Criterion:** All cells of the canvas inside the active selection mask are the written region; with no active mask the region is the whole canvas. Fails when the written region differs from the canvas cells inside the mask, or with no active mask it differs from the whole canvas.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("gradient-with-active-mask"), fixture("gradient-no-active-mask")].
do := [cmd_draw_gradient(), cmd_draw_gradient()].
golden := reference_gradient_region().
tolerance := exact.
expect := [written_region_with_mask == canvas_cells_inside_mask, written_region_without_mask == whole_canvas].
```

### REQ-PXL-016 — Blur

- **Statement:** Blur averages the window of §4 from the stroke-start snapshot and blends it by the dynamics alpha.
- **Priority:** must

#### AC-PXL-016.1 — Window average

- **Criterion:** For 10,000 random 3 × 3 neighbourhoods (including canvas-edge and cel-edge cases), the blurred value equals the §4 formula computed with exact integers. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(N, pxl_blur_window_case,
        holds(blur.visit(snapshot(N), dst(N), x(N), y(N), a8(N))
              == blur.blend(blur.average(blur.window(snapshot(N), x(N), y(N))), dst(N), a8(N)))).
evidence := sampled(gen.BlurWindowCase, 10000).
```

#### AC-PXL-016.2 — Snapshot reads

- **Criterion:** For 1,000 random strokes, the output equals the output of the same stroke computed with every visit reading the stroke-start snapshot (a separate reference pass). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_blur_stroke_case,
        holds(blur.output(state(S), stroke(S))
              == blur.snapshot_pass(draw.base_image(sprite(S), target(S)), stroke(S)))).
evidence := sampled(gen.BlurStroke, 1000).
```

#### AC-PXL-016.3 — Blur on Grayscale uses the value channel

- **Criterion:** On a Grayscale sprite the window average is the same rule with v as the colour channel. Fails when a Grayscale blur averages any channel other than v.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("grayscale-sprite")].
do := [blur_stroke()].
golden := reference_blur_grayscale().
tolerance := exact.
expect := [window_average_channel == v].
```

#### AC-PXL-016.4 — Blur uses the brush, symmetry and dynamics

- **Criterion:** Blur uses the brush, symmetry and dynamics of the stroke as for any other stroke. Fails when a blur stroke's output differs from the same stroke's output computed with the brush, symmetry and dynamics of the stroke.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("blur-with-brush-symmetry-dynamics")].
do := [blur_stroke()].
golden := reference_blur_stroke_as_usual().
tolerance := exact.
expect := [output == reference_output].
```

### REQ-PXL-017 — Jumble

- **Statement:** Jumble copies neighbour pixels by the seeded rule of §5.
- **Priority:** must

#### AC-PXL-017.1 — Seeded sequence

- **Criterion:** For 1,000 random strokes, the output is recomputed exactly from the payload, and the number of jumbled visits equals the count of `r1 mod 255 < a8` over the visit counter. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_jumble_stroke_case,
        holds(jumble.output(state(S), stroke(S)) == jumble.reference_output(draw.base_image(sprite(S), target(S)), stroke(S))
              and array.count(jumble.visits(state(S), stroke(S)), V => jumbled(V))
                  == array.count(jumble.visits(state(S), stroke(S)), V => r1(V) rem 255 < a8(V)))).
evidence := sampled(gen.JumbleStroke, 1000).
```

#### AC-PXL-017.2 — Jumble offset is entry k of the row-major offsets

- **Criterion:** The offset of a jumble visit is entry k of the row-major list of the 3 x 3 offsets. Fails when the offset of a visit is not the entry at its index in that list.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, range(int, 0, 8),
        holds(jumble.offset_at(K) == array.at([(-1, -1), (0, -1), (1, -1), (-1, 0), (0, 0), (1, 0), (-1, 1), (0, 1), (1, 1)], K))).
evidence := exhaustive.
```

#### AC-PXL-017.3 — Jumble source outside the canvas leaves the pixel unchanged

- **Criterion:** If p + offset is outside the canvas, the jumble visit leaves the pixel unchanged. Fails when such a pixel changes.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("jumble-source-outside-canvas")].
do := [jumble_stroke()].
golden := reference_jumble_unchanged().
tolerance := exact.
expect := [pixel_unchanged == true].
```

#### AC-PXL-017.4 — Jumble copies the source pixel without blending

- **Criterion:** Otherwise the jumble visit makes the pixel a copy of S(p + offset), with no blending. Fails when the pixel is not a copy of S at p + offset, or blending changes it.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("jumble-source-inside-canvas")].
do := [jumble_stroke()].
golden := reference_jumble_copy().
tolerance := exact.
expect := [pixel == S(p_plus_offset), blended == false].
```

#### AC-PXL-017.5 — Jumble counter advances for every visit

- **Criterion:** The counter n advances for every visit, jumbled or not, so the sequence is independent of the outcome. Fails when the counter does not advance by one on a visit, or advances only on jumbled visits.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(V, jumble_visit, holds(jumble.counter_after(V) == jumble.counter_before(V) + 1)).
evidence := universal.
```

### REQ-PXL-1070 — Blur and Jumble on Indexed sprites

- **Statement:** On an Indexed sprite Blur averages the palette colours of its window and writes the nearest palette entry, and Jumble copies the index of a neighbour, by §4 and §5, instead of being refused.
- **Priority:** must

#### AC-PXL-1070.1 — Indexed Blur

- **Criterion:** For 2,000 random Indexed neighbourhoods (with transparent indices, canvas edges and Background and non-Background layers) and every `a8` in 0..=255, the written index equals the Indexed rule of §4; no stroke returns `err:draw.color_mode_mismatch` for the Blur tool on an Indexed sprite. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(N, pxl_indexed_blur_case,
        holds(blur.visit_indexed(snapshot(N), palette(N), dst(N), x(N), y(N), a8(N)) == blur.reference_indexed(snapshot(N), palette(N), dst(N), x(N), y(N), a8(N)))).
evidence := sampled(gen.IndexedBlurCase, 2000).
```

#### AC-PXL-1070.2 — Indexed Jumble

- **Criterion:** For 1,000 random Indexed strokes the output equals the §5 rule applied to indices and every written index is an index of the snapshot; the Jumble tool is not refused. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_indexed_jumble_case,
        holds(jumble.output(state(S), stroke(S)) == jumble.reference_output(draw.base_image(sprite(S), target(S)), stroke(S)))).
evidence := sampled(gen.IndexedJumbleStroke, 1000).
```

#### AC-PXL-1070.3 — Indexed Blur writes the nearest palette entry

- **Criterion:** On an Indexed blur stroke the nearest palette entry is written, by the rule of color-image/convert-replace.md section 4.2. Fails when the written index is not the nearest palette entry given by that rule.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, indexed_blur_case, holds(draw.written_index(S) == convert.nearest_palette_entry(draw.blur_colour(S), palette(S)))).
evidence := universal.
```

### TEST-PXL-1070 — Verification of Blur and Jumble on Indexed sprites

- **Verifies:** AC-PXL-1070.1, AC-PXL-1070.2, AC-PXL-1070.3
- **Method:** property tests against references written from the pixel editor's Indexed ink rules.

### REQ-PXL-049 — One undo step per drawing operation

- **Statement:** Each `draw.stroke`, `draw.fill` and `draw.gradient` command is exactly one history entry, however many cells it changes.
- **Priority:** must

#### AC-PXL-049.1 — Undo round trip

- **Criterion:** For 1,000 random fills, gradients and strokes, one undo restores the input tile contents bit for bit and one redo restores the output contents bit for bit; the history grows by 1 each time. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, fills_gradients_and_strokes())].
forward := [apply_fill_gradient_or_stroke()].
backward := [undo(), redo()].
samples := 1000.
expect := [tiles_after_undo == tiles_before_apply, tiles_after_redo == tiles_after_apply,
           pxl_history_length_after_apply == pxl_history_length_before_apply + 1,
           pxl_history_length_after_undo == pxl_history_length_before_apply,
           pxl_history_length_after_redo == pxl_history_length_before_apply + 1].
```

### REQ-PXL-052 — Work limits for fill and gradient

- **Statement:** Fill and gradient reject work above fixed limits before writing.
- **Priority:** must

#### AC-PXL-052.1 — Limit rejections

- **Criterion:** A fill on a canvas of more than 16,777,216 cells returns err:draw.work_limit_exceeded with zero cells changed. A gradient over a canvas of more than 16,777,216 cells returns the same error. Checked for 100 random large inputs; zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, (range(int, 0, 4096), range(int, 0, 4096)),
        holds((F is fixture.sprite(SpriteSize(4097, 4097), Rgba()),
               P is fixture.fill_input(F, fixture.fill_settings(state(F), 0, true, Layer()), fixture.colour([0, 0, 0, 255]), Primary(), fst(C), snd(C)),
               cmd:draw.fill(target(P), settings(P), colour(P), x(P), y(P), tiled(P), P, fx.replica, state(F)) == Err("draw.work_limit_exceeded"))))
    & all(G, (range(int, 0, 4096), range(int, 0, 4096)),
        holds((F is fixture.sprite(SpriteSize(4097, 4097), Rgba()),
               P is fixture.gradient_input(F, fixture.gradient_settings(state(F), Simple()),
                                           Vec2(f64.of_int(fst(G)), f64.of_int(snd(G))), Vec2(f64.of_int(4096), f64.of_int(4096)),
                                           fixture.colour([0, 0, 0, 255]), fixture.colour([255, 255, 255, 255])),
               cmd:draw.gradient(target(P), settings(P), start(P), end(P), start_colour(P), end_colour(P), P, state(F)) == Err("draw.work_limit_exceeded")))).
evidence := [sampled(100), sampled(100)].
```

#### AC-PXL-052.2 — Search over the limit is refused before any write

- **Criterion:** A contiguous fill on a canvas of more than limit.fill_cells_max cells returns err:draw.work_limit_exceeded before any write, with zero cells changed, even when its region is one cell. Fails when such a fill writes a cell or returns another result.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(W, range(int, 4097, 4160), all(H, range(int, 4097, 4160),
        holds((F is fixture.sprite(SpriteSize(W, H), Rgba()),
               P is fixture.fill_input(F, fixture.fill_settings(state(F), 0, true, Layer()), fixture.colour([0, 0, 0, 255]), Primary(), 0, 0),
               fx.refused(cmd:draw.fill(target(P), settings(P), colour(P), x(P), y(P), tiled(P), P, fx.replica, state(F))) == "draw.work_limit_exceeded")))).
evidence := sampled(100).
```

#### AC-PXL-052.3 — Canvas cell count over the limit is refused

- **Criterion:** A fill over the canvas cell limit returns err:draw.work_limit_exceeded: the work bound of REQ-PXL-052 applies to the canvas cell count. Fails when a fill whose canvas cell count exceeds limit.fill_cells_max returns any other result.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(W, range(int, 4097, 4160), all(H, range(int, 4097, 4160), all(C, one_of(bool, [true, false]),
        holds((F is fixture.sprite(SpriteSize(W, H), Rgba()),
               P is fixture.fill_input(F, fixture.fill_settings(state(F), 0, C, Layer()), fixture.colour([0, 0, 0, 255]), Primary(), W - 1, H - 1),
               fx.refused(cmd:draw.fill(target(P), settings(P), colour(P), x(P), y(P), tiled(P), P, fx.replica, state(F))) == "draw.work_limit_exceeded"))))).
evidence := sampled(100).
```

#### AC-PXL-052.4 — Limit value and the larger request

- **Criterion:** limit.fill_cells_max equals 16,777,216 cells, and a fill on a canvas of more than 16,777,216 cells returns err:draw.work_limit_exceeded before any write, while a fill on a canvas of exactly 16,777,216 cells is not refused by this bound. Fails when the limit has another value or such a fill writes before refusing.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(limit.fill_cells_max == 16777216)
    & holds((F is fixture.sprite(SpriteSize(4097, 4096), Rgba()),
             P is fixture.fill_input(F, fixture.fill_settings(state(F), 0, true, Layer()), fixture.colour([0, 0, 0, 255]), Primary(), 0, 0),
             fx.refused(cmd:draw.fill(target(P), settings(P), colour(P), x(P), y(P), tiled(P), P, fx.replica, state(F))) == "draw.work_limit_exceeded"))
    & holds((F is fixture.sprite(SpriteSize(4096, 4096), Rgba()),
             P is fixture.fill_input(F, fixture.fill_settings(state(F), 0, true, Layer()), fixture.colour([0, 0, 0, 255]), Primary(), 0, 0),
             fx.refused(cmd:draw.fill(target(P), settings(P), colour(P), x(P), y(P), tiled(P), P, fx.replica, state(F))) \== "draw.work_limit_exceeded")).
evidence := [concrete, concrete, concrete].
```

## 7. Testing requirements

### TEST-PXL-045 — Verification of AC-PXL-014.1

- **Verifies:** AC-PXL-014.1
- **Method:** property test against an independent flood fill.

### TEST-PXL-073 — Verification of AC-PXL-014.3, AC-PXL-014.4, AC-PXL-014.5

- **Verifies:** AC-PXL-014.3, AC-PXL-014.4, AC-PXL-014.5
- **Method:** property test of masked contiguous fills against an independent flood fill; property test of fills into frames without a cel; unit test of seeds outside the canvas.

### TEST-PXL-046 — Verification of AC-PXL-014.2, AC-PXL-014.6

- **Verifies:** AC-PXL-014.2, AC-PXL-014.6
- **Method:** exhaustive table test; property test of the Indexed distance against the magic wand.

### TEST-PXL-047 — Verification of AC-PXL-015.1, AC-PXL-015.2

- **Verifies:** AC-PXL-015.1, AC-PXL-015.2, AC-PXL-015.4, AC-PXL-015.5, AC-PXL-015.6, AC-PXL-015.7
- **Method:** property tests.

### TEST-PXL-048 — Verification of AC-PXL-015.3

- **Verifies:** AC-PXL-015.3
- **Method:** unit test.

### TEST-PXL-051 — Verification of AC-PXL-016.1

- **Verifies:** AC-PXL-016.1, AC-PXL-016.3, AC-PXL-016.4
- **Method:** exhaustive comparison.

### TEST-PXL-052 — Verification of AC-PXL-016.2

- **Verifies:** AC-PXL-016.2
- **Method:** property test with reference pass.

### TEST-PXL-053 — Verification of AC-PXL-017.1

- **Verifies:** AC-PXL-017.1, AC-PXL-017.2, AC-PXL-017.3, AC-PXL-017.4, AC-PXL-017.5
- **Method:** property test.

### TEST-PXL-054 — Verification of AC-PXL-049.1

- **Verifies:** AC-PXL-049.1
- **Method:** round-trip sequence tests.

### TEST-PXL-055 — Verification of AC-PXL-052.1

- **Verifies:** AC-PXL-052.1, AC-PXL-052.2, AC-PXL-052.3, AC-PXL-052.4
- **Method:** unit tests.


### TEST-PXL-1445 — Verification of AC-PXL-014.7 to AC-PXL-014.20

- **Verifies:** AC-PXL-014.7, AC-PXL-014.8, AC-PXL-014.9, AC-PXL-014.10, AC-PXL-014.11, AC-PXL-014.12, AC-PXL-014.13, AC-PXL-014.14, AC-PXL-014.15, AC-PXL-014.16, AC-PXL-014.17, AC-PXL-014.18, AC-PXL-014.19, AC-PXL-014.20
- **Method:** unit and property checks of the formal criteria; golden-image comparisons against the reference outputs that each criterion names, at zero tolerance.

### TEST-PXL-1446 — Verification of AC-PXL-014.21

- **Verifies:** AC-PXL-014.21
- **Method:** scripted integration run of the Shading ramp with the matched region, checked against the ramp step of each cell.

## 8. References

- S2 (paint bucket is a painting tool that writes with the foreground colour on left click, background on right).
- `ink-modes.md`, `stroke-model.md`, `colour.md`; RAS `raster/colour-modes.md`, `raster/compositing.md`; contracts.md §10, §12.

## 9. Generated cases of the criteria

The records the generators of the criteria of this file produce; each is one generated case, drawn by the `gen.*` named in the criterion.

### type:PxlFillRegionCase

- **Owner:** PXL

```rust
/// A seed cell on the target of a sprite (AC-PXL-014.1).
pub struct PxlFillRegionCase {
    pub sprite: Sprite,
    pub target: DrawTarget,
    pub settings: ToolSettings,
    pub x: i32,
    pub y: i32,
}
```

### type:PxlRgbaPairToleranceCase

- **Owner:** PXL

```rust
/// Two RGBA values compared at a fill tolerance (AC-PXL-014.2).
pub struct PxlRgbaPairToleranceCase {
    pub sprite: Sprite,
    pub target: DrawTarget,
    pub source: SampleSource,
    pub a: PixelValue,
    pub b: PixelValue,
    pub tolerance: i32,
}
```

### type:PxlMaskedTwoRegionCase

- **Owner:** PXL

```rust
/// A two-region image under a selection mask, filled from one seed (AC-PXL-014.3).
pub struct PxlMaskedTwoRegionCase {
    pub state: AppState,
    pub input: FillInput,
    pub sprite: Sprite,
    pub target: DrawTarget,
    pub settings: ToolSettings,
    pub mask: RasterMask,
    pub x: i32,
    pub y: i32,
}
```

### type:PxlIndexedFillCase

- **Owner:** PXL

```rust
/// A fill of an Indexed sprite (AC-PXL-014.6).
pub struct PxlIndexedFillCase {
    pub state: AppState,
    pub input: FillInput,
    pub document: Id<Document>,
    pub sprite_id: Id<Sprite>,
    pub sprite: Sprite,
    pub target: DrawTarget,
    pub settings: ToolSettings,
    pub x: i32,
    pub y: i32,
}
```

### type:PxlSeedOutsideCanvasCase

- **Owner:** PXL

```rust
/// A fill whose seed lies outside the canvas (AC-PXL-014.5).
pub struct PxlSeedOutsideCanvasCase {
    pub input: FillInput,
    pub replica: ReplicaId,
    pub state: AppState,
}
```

### type:PxlFillIntoEmptyFrameCase

- **Owner:** PXL

```rust
/// A fill into a frame that has no cel on the layer (AC-PXL-014.4).
pub struct PxlFillIntoEmptyFrameCase {
    pub state: AppState,
    pub replica: ReplicaId,
    pub input: FillInput,
}
```

### type:PxlLinearGradientCase

- **Owner:** PXL

```rust
/// The two end points of a linear gradient (AC-PXL-015.1).
pub struct PxlLinearGradientCase {
    pub start: Vec2,
    pub end: Vec2,
}
```

### type:PxlLinearGradientCellCentreCase

- **Owner:** PXL

```rust
/// A linear gradient that starts on a cell centre (AC-PXL-015.1).
pub struct PxlLinearGradientCellCentreCase {
    pub start: Vec2,
    pub end: Vec2,
    pub cell_i: i32,
    pub cell_j: i32,
    pub input: GradientInput,
}
```

### type:PxlRadialGradientCase

- **Owner:** PXL

```rust
/// A radial gradient (AC-PXL-015.2).
pub struct PxlRadialGradientCase {
    pub state: AppState,
    pub input: GradientInput,
    pub start: Vec2,
    pub end: Vec2,
    pub sprite: Sprite,
}
```

### type:PxlShadingGradientCase

- **Owner:** PXL

```rust
/// A gradient with the Shading ink (AC-PXL-015.3).
pub struct PxlShadingGradientCase {
    pub state: AppState,
    pub input: GradientInput,
}
```

### type:PxlBlurWindowCase

- **Owner:** PXL

```rust
/// One blur visit: the snapshot, the destination pixel and the dynamics alpha (AC-PXL-016.1).
pub struct PxlBlurWindowCase {
    pub snapshot: PixelBuffer,
    pub dst: PixelValue,
    pub x: i32,
    pub y: i32,
    pub a8: u8,
}
```

### type:PxlBlurStrokeCase

- **Owner:** PXL

```rust
/// A Blur stroke on a target (AC-PXL-016.2).
pub struct PxlBlurStrokeCase {
    pub state: AppState,
    pub stroke: StrokeInput,
    pub sprite: Sprite,
    pub target: DrawTarget,
}
```

### type:PxlJumbleStrokeCase

- **Owner:** PXL

```rust
/// A Jumble stroke on a target (AC-PXL-017.1).
pub struct PxlJumbleStrokeCase {
    pub state: AppState,
    pub stroke: StrokeInput,
    pub sprite: Sprite,
    pub target: DrawTarget,
}
```

### type:PxlFillOverWorkLimitCase

- **Owner:** PXL

```rust
/// A fill whose search visits more cells than `limit.fill_cells_max` (AC-PXL-052.1).
pub struct PxlFillOverWorkLimitCase {
    pub state: AppState,
    pub input: FillInput,
    pub replica: ReplicaId,
}
```

### type:PxlGradientOverCanvasLimitCase

- **Owner:** PXL

```rust
/// A gradient over a canvas larger than `limit.fill_cells_max` cells (AC-PXL-052.1).
pub struct PxlGradientOverCanvasLimitCase {
    pub state: AppState,
    pub input: GradientInput,
}
```
