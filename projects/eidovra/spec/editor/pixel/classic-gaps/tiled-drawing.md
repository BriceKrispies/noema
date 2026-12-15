# Parity gaps: Tiled Mode drawing that wraps into the repeated copies

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-874 to REQ-PXL-876, TEST-PXL-874 to TEST-PXL-876. Decision: ADR-1201, which supersedes ADR-0489, ADR-1152 and ADR-1158 where they say that no draw command writes into the repeated copies and that strokes are not wrapped. The display, the session setting and the export independence of ADR-1152 are unchanged and are restated by ADR-1201. Contracts: §9.1, INV-PXL-010 (a draw payload carries every value it uses).

Sources, fetched 2026-12-12. The pixel editor Tiled Mode page (https://www.pixel-editor.org/docs/tiled-mode/) says only that the mode is a simple way to draw patterns quickly and that it is under View > Tiled Mode; it names no option and no behaviour. The pixel editor release notes (https://www.pixel-editor.org/release-notes/) show which operations act in the mode: Magic Wand (v1.3.11), straight lines drawn with Shift and click (v1.3.13, v1.3.14.2), moving the selection (v1.3.17-beta1), copying a floating image (v1.3.17) and editor scrolling (v1.3-beta2). The pages are silent on the rule itself, so the one rule of §2 is an Eidovra decision; it is the rule that makes a pattern drawn across an edge continue on the opposite edge, which is what "draw patterns quickly" needs.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-874 | The wrapping rule, strokes, shapes and symmetry copies |
| Requirement | REQ-PXL-875 | Paint bucket, gradient, wand and region selections wrap |
| Requirement | REQ-PXL-876 | Move selection, move content, transform and paste wrap |

No command or query is defined here. The three draw payloads gain one field (`tiled`, §3.1) and the commands of §4.4 and §4.5 read the session value.

## 2. The wrapping rule

One rule serves every command. Let `M` be the Tiled Mode (`Off`, `Both`, `XAxis`, `YAxis`) and `(w, h)` the canvas size of the sprite. `M` wraps the x axis when it is `Both` or `XAxis`, and the y axis when it is `Both` or `YAxis`. For an integer cell `(x, y)` of the unbounded plane:

- **fold**: `fold(M, (x, y))` replaces `x` by its Euclidean remainder `x mod w` when `M` wraps x (a value in `0..w`), and `y` by `y mod h` when `M` wraps y; a coordinate on an axis that is not wrapped is kept.
- **inside**: `(x, y)` is inside the canvas under `M` when, on each axis, the axis is wrapped or the coordinate is in `0..w` (respectively `0..h`). Every cell of the plane is inside under `Both`; under `Off` the test is the plain canvas test.

A command works in two steps. It first computes its cells, values and visits on the unbounded plane exactly as it does with `Off` (geometry, the Bresenham path, the symmetry copies, the brush masks, the pixel-perfect filter, the shape outlines, the order of the visits). It then applies the rule at the point where it reads or writes the sprite:

1. **Writes.** A pixel visit at `p` is written at `fold(M, p)` when `p` is inside the canvas under `M`, and discarded otherwise. Visits are applied in their unfolded order, so two visits that fold to the same cell are two ink applications in that order (as two overlapping stamps are with `Off`, stroke-model §4 step 8); the later one acts on the value the earlier one left.
2. **Reads.** A command that reads the sprite at a cell (the neighbours of Blur and Jumble, the search of the bucket and the wand, the sample image at a cell, the selection mask test of step 9) reads at `fold(M, cell)`. The cell next to the right edge of a wrapped x axis is the cell of column 0, the cell above row 0 of a wrapped y axis is the cell of row `h − 1`.
3. **Canvas-anchored values.** A value that is a function of the canvas position of a cell (the `Source` alignment of a Pattern brush, `brushes.md` §3.7) is evaluated at the folded cell, so a cell shows the same value whichever copy was drawn in. A value relative to the stamp or to the stroke start (the `Destination` and `PaintBrush` alignments, the brush mask offsets) is evaluated on the plane and is not folded.
4. **Limits.** The coordinate range, the point counts, the stamp work and the other limits are those of the command with `Off`; they count the unfolded visits.

With `Off` the rule is the identity on every cell inside the canvas and discards every cell outside it, which is what each command does today.

```noema tiled.wrap
def tiled.wraps_x :: tiled_mode -> bool.
tiled.wraps_x(M) := case(M, [ Off() => false, Both() => true, XAxis() => true, YAxis() => false ]).

def tiled.wraps_y :: tiled_mode -> bool.
tiled.wraps_y(M) := case(M, [ Off() => false, Both() => true, XAxis() => false, YAxis() => true ]).

def tiled.fold_axis :: bool -> int -> int -> int.
tiled.fold_axis(Wraps, N, V) :=
    ( Wraps -> ( V >= 0 -> V rem N ; (N - ((0 - V) rem N)) rem N ) ; V ).

def tiled.fold :: tiled_mode -> int -> int -> (int, int) -> (int, int).
tiled.fold(M, W, H, Cell) :=
    case(Cell, [ Mk(X, Y) => (tiled.fold_axis(tiled.wraps_x(M), W, X), tiled.fold_axis(tiled.wraps_y(M), H, Y)) ]).

def tiled.in_canvas :: tiled_mode -> int -> int -> (int, int) -> bool.
tiled.in_canvas(M, W, H, Cell) :=
    case(Cell, [ Mk(X, Y) => ((tiled.wraps_x(M) or (X >= 0 and X < W)) and (tiled.wraps_y(M) or (Y >= 0 and Y < H))) ]).

def tiled.nearest_axis :: bool -> int -> f64 -> f64 -> f64.
tiled.nearest_axis(Wraps, N, P0, P) :=
    ( Wraps -> P - f64.of_int(N) * f64.floor(((P - P0) / f64.of_int(N)) + 0.5) ; P ).

def tiled.mode_of :: app_state -> id(document) -> id(sprite) -> tiled_mode.
tiled.mode_of(State, Document, Sprite) :=
    case(map.find(tiled_mode(session(State)), TiledKey(Document, Sprite)), [ Some(M) => M, None() => Off() ]).

def tiled.of_target :: app_state -> draw_target -> tiled_mode.
tiled.of_target(State, Target) :=
    case(Target, [ Cel(C) => case(sprite.owner(State, sprite(C)), [ Some(D) => tiled.mode_of(State, D, sprite(C)), None() => Off() ]), Override(_, _, _) => Off() ]).
```

`tiled.nearest_axis` is the nearest image of a coordinate to a reference point, used by the gradient (§4.3): on a wrapped axis of size `N` it moves `P` by a multiple of `N` into `[P0 − N/2, P0 + N/2)`.

## 3. Where the mode comes from

### 3.1 The draw payloads carry a snapshot

`StrokeInput` (`tools/stroke-model.md` §2), `FillInput` and `GradientInput` (`tools/fill-gradient-effects.md`) have a last field `tiled: TiledMode`, the value of the sprite's Tiled Mode at the moment the gesture began. It is part of the payload because a draw payload carries every value it uses (INV-PXL-010, ADR-0452): the stroke is replayable and previewable from the payload alone, and a change of the session mode during a gesture does not change that gesture. The boundary of the interface fills it from `tiled.of_target`. A caller of the MCP tools, the CLI or the SDK that omits the field gets `Off` (decided by the owner 2026-12-12 as recommended: the payload is self-contained and a replay never depends on the session; a caller that wants the user's mode reads it with the query of the mode and sends it).

`qry:draw.preview` reads the same field, so a preview equals the execution (stroke-model §4, last paragraph). An `Override` target (stroke-model §4.2) is `Off`: the view raster of a binding is not a sprite canvas.

### 3.2 The other commands read the session value

The selection commands, `cmd:transform.move`, `cmd:transform.apply` and the paste commands (§4.4, §4.5) act on a document and a sprite named in their payload, and read `SessionState.tiled_mode` for that pair as they read the selection and the clipboard. The session value is part of the replayed state (`cmd:tool.set_tiled_mode` is an envelope of the log), so a replay reproduces the result. No payload of those commands changes.

### 3.3 What the mode still does not reach

Tiled Mode stays a session value. It is stored in no revision and no file, and it is read by no export, render or derived-cache input (state-model S18). A drawing made under the mode is an ordinary change of the document: the pixels it wrote are in the document, and exports, the canonical render and the content hash depend on those pixels and on nothing else. The display of the copies is unchanged (REQ-PXL-809, `frontend/viewport/tiled-mode.md`). The hit test of a pointer over a copy still reports the result of a position outside the canvas, with the plane coordinate of the pointer (AC-PXL-809.2); a gesture that starts or continues there is not refused, and the plane coordinates are the samples of the payload, which the boundary already supplies for a pointer outside the canvas (`navigation-picking.md` §4 rules 1 and 7).

## 4. Application to each command

### 4.1 Stroke tools (`cmd:draw.stroke`, `qry:draw.preview`)

Pencil, Eraser, Spray, Line, Curve, Rectangle, FilledRectangle, Ellipse, FilledEllipse, Contour, Polygon, Blur and Jumble. Steps 1 to 8 of the pipeline (`tools/stroke-model.md` §4) run on the plane. Step 9 is the rule of §2 (writes and selection test at the folded cell) and the growth of the cel is to the folded cell, so a cel never grows beyond the canvas. Symmetry copies (`symmetry-dynamics.md` §2) are copies on the plane and are folded like the original, so a mirrored copy that falls outside the canvas on a wrapped axis continues on the opposite side. Shapes (`shapes.md` §3) are outlines and fills on the plane. Spray dots and Jumble positions are drawn on the plane from the seed and folded. Blur and Jumble read the stroke-start snapshot at the folded neighbour cell (rule 2), so the kernel of a cell on a wrapped edge uses the cells of the opposite edge. The Eraser clears at the folded cell.

### 4.2 Paint bucket (`cmd:draw.fill`)

The seed is tested with `tiled.in_canvas`, so `err:draw.point_out_of_canvas` is returned only for a seed outside the canvas on an axis that is not wrapped. The region of §1.3 of `tools/fill-gradient-effects.md` is searched on the torus of the wrapped axes: the four neighbours of a cell are the folded cells next to it, so a contiguous region that touches an edge continues on the opposite edge. A non-contiguous fill is unchanged. The fill writes the cells of the region once each.

### 4.3 Gradient (`cmd:draw.gradient`)

The gradient covers the canvas cells (and the selection) as with `Off`; it adds no copies. The parameter `t` of a cell (`tools/fill-gradient-effects.md` §3.2) is computed at the position `p` of the cell centre moved to its nearest image to the gradient start on each wrapped axis (`tiled.nearest_axis` with `P0` the coordinate of `start`), so the gradient is the one seen from the start point in the repeated copies: the cells beyond the half size of a wrapped axis take the value of the neighbouring copy, not of a distant corner.

### 4.4 Region selections and moving the selection

- `cmd:mask.select_rect`, `cmd:mask.select_ellipse`, `cmd:mask.select_lasso` and `cmd:mask.select_polygon`: the shape is rasterised on the plane and its cells are folded, instead of being clipped to the canvas. A rectangle that crosses a wrapped edge selects the cells on both sides of it. The combine table (`state.md` §3.2) and the work limit (the bounding box of the rectangle) are unchanged.
- `cmd:mask.magic_wand`: the contiguous region is searched on the torus (rule 2), as the bucket's; the seed test uses `tiled.in_canvas`, so `err:mask.seed_out_of_canvas` applies only to an axis that is not wrapped. Select by colour has no connectivity and is unchanged.
- `cmd:mask.move`: the shifted mask is folded instead of clipped on a wrapped axis, so cells that leave one side re-enter the opposite side and no cell is dropped on that axis; the empty-result rule and `err:mask.result_out_of_range` (the coordinate range) are unchanged.

### 4.5 Moving content, transforms and paste

- `cmd:transform.move`: the content of the scope moves by `(dx, dy)` and the destination cells are folded, so content that moves past a wrapped edge re-enters on the opposite side. On an axis that is not wrapped the move is as with `Off`.
- `cmd:transform.apply`: the destination cells of the transformed content are folded; where two destination cells fold to the same cell the one that comes later in row-major order of the unfolded destination wins. The resampling reads the source content as with `Off` (the source is the selected content, which does not wrap).
- `cmd:clipboard.paste` and `cmd:clipboard.paste_as_new_layer`: the pixels of the clipboard are written at the folded cells, so a paste that crosses a wrapped edge appears on both sides. The offset test `err:clipboard.offset_out_of_range` is the test of `tiled.in_canvas` applied to the rectangle's cells, so it fires only when the rectangle lies wholly outside the canvas on an axis that is not wrapped.

Not affected, because they never write beyond or read beyond a region: `cmd:transform.flip`, `cmd:transform.rotate_quarter` (they act inside the bounds of their own content), the colour and image adjustments and filters of `color-image/`, crop, trim, flatten, and the canvas and sprite size commands. A later requirement may add the neighbourhood reads of the outline filter; it is not part of the mode here because the pixel editor's release notes name none.

## 5. Requirements

### REQ-PXL-874 — The wrapping rule, strokes, shapes and symmetry copies

- **Statement:** With a payload `tiled` other than `Off`, `cmd:draw.stroke` and `qry:draw.preview` compute on the unbounded plane and apply the rule of §2 at step 9, for every stroke tool, every shape and every symmetry copy (§4.1); with `Off` the pixels are those of a payload that never had the field.
- **Priority:** must

#### AC-PXL-874.1 — Folded writes

- **Criterion:** For 1,000 random strokes of each of the 13 stroke tools on canvases of 1 to 64 pixels per side, in each of the four modes, the changed cells equal the set obtained by running the stroke with `Off` on a canvas that is the plane (a canvas of 3 times the side, the stroke translated into its centre copy) and folding every written cell by the rule of §2, with the later visit acting on the value of the earlier one; with `Off` the changed cells equal those of a payload without the field. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, tiled_mode, all(C, pxl_tiled_stroke_case,
        (holds(tiled.mode_field(payload(C)) == M)
         => holds(draw.applied_pixels(payload(C))
                  == tiled.folded_pixels(M, width(canvas_size(C)), height(canvas_size(C)), draw.applied_visits_on_plane(payload(C), plane_size(C)))))
        & (holds(tiled.mode_field(payload(C)) == M and M == Off())
           => holds(draw.applied_pixels(payload(C)) == draw.applied_pixels(tiled.without_field(payload(C))))))).
evidence := sampled_each(gen.TiledStrokeCase, 1000).
```

#### AC-PXL-874.2 — Symmetry copies and shapes continue across the edge

- **Criterion:** For 1,000 random strokes with each of the 16 symmetry toggle combinations and each rectangle, ellipse and polygon tool, in mode `Both`, the written cells equal the folded union of the cells of every symmetry copy (`symmetry-dynamics.md` §2.2.1) on the plane, and a cell written on the plane at `(x, y)` and one written at `(x + w, y)` or `(x, y + h)` are the same cell. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_tiled_stroke_case,
        holds(tiled.mode_field(payload(C)) == Both())
        => holds(array.sort(array.dedup(draw.written_cells(payload(C))))
                 == array.sort(array.dedup(array.map(Cell => tiled.fold(Both(), width(canvas_size(C)), height(canvas_size(C)), Cell),
                         array.fold(shape.concat_cells, [], array.map(draw.centre_cells, symmetry.copies(payload(C))))))))).
evidence := sampled(gen.TiledSymmetryShapeCase, 1000).
```

#### AC-PXL-874.3 — Reads and canvas-anchored values wrap

- **Criterion:** For 500 random Blur and Jumble strokes, and 500 random strokes with a Pattern brush of `Source` alignment, in each of the four modes, each neighbour read of a cell on a wrapped edge returns the cell on the opposite edge, and a Pattern `Source` cell is the pattern cell of the folded position (so one canvas cell shows one value whichever copy was drawn in); the stroke-start snapshot is the one of §2 rule 2. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, tiled_mode, all(C, pxl_tiled_read_case,
        holds(tiled.mode_field(payload(C)) == M)
        => (holds(array.all(draw.neighbour_reads(payload(C)), R => read_cell(R) == tiled.fold(M, width(canvas_size(C)), height(canvas_size(C)), asked_cell(R))))
            & holds(array.all(draw.source_pattern_visits(payload(C)), V => pattern_cell(V) == brush.source_pattern_cell(tiled.fold(M, width(canvas_size(C)), height(canvas_size(C)), visit_cell(V)), brush_origin(C))))))).
evidence := sampled_each(gen.TiledReadCase, 500).
```

#### AC-PXL-874.4 — Preview equals execution, replay and independence

- **Criterion:** For 500 random payloads in each mode, `qry:draw.preview` returns the changes that `cmd:draw.stroke` then writes, replaying the payload on a state whose session Tiled Mode differs gives the same pixels, the cel never grows beyond the canvas, and the export bytes, the canonical render and the history length differ from a drawing with `Off` only through the changed pixels (the document content hash is a function of the pixels). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_tiled_stroke_case,
        holds(draw.preview_changes(state(C), payload(C)) == draw.written_changes(state(C), payload(C))
              and draw.applied_state(state(C), replica(C), payload(C)) == draw.applied_state(tool.with_tiled(state(C), other_mode(C)), replica(C), payload(C))
              and draw.cel_within_canvas(draw.applied_state(state(C), replica(C), payload(C)))
              and history.length(draw.applied_state(state(C), replica(C), payload(C)), document(C)) == history.length(state(C), document(C)) + 1)).
evidence := sampled(gen.TiledStrokeCase, 500).
```

### REQ-PXL-875 — Paint bucket, gradient, wand and region selections wrap

- **Statement:** With the Tiled Mode of the sprite other than `Off`, `cmd:draw.fill`, `cmd:draw.gradient`, `cmd:mask.magic_wand` and the four region selections follow §4.2, §4.3 and §4.4 and the rule of §2.
- **Priority:** must

#### AC-PXL-875.1 — Bucket and wand search the torus

- **Criterion:** For 1,000 random images of up to 32 by 32 cells, seeds (including seeds outside the canvas on a wrapped axis) and tolerances, in each of the four modes, the contiguous region of `cmd:draw.fill` and of `cmd:mask.magic_wand` equals the connected component of matching cells of the graph whose edges join each cell to the folded cells next to it, a seed outside the canvas on a wrapped axis is folded and accepted, and a seed outside the canvas on an axis that is not wrapped returns err:draw.point_out_of_canvas (err:mask.seed_out_of_canvas for the wand). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, tiled_mode, all(C, pxl_tiled_region_case,
        holds(tiled.mode_field(fill_input(C)) == M)
        => (holds(fill.region(state(C), fill_input(C)) == tiled.component(M, width(canvas_size(C)), height(canvas_size(C)), matches(C), tiled.fold(M, width(canvas_size(C)), height(canvas_size(C)), (x(fill_input(C)), y(fill_input(C))))))
            & holds(mask.wand_region(state(C), wand_options(C)) == tiled.component(M, width(canvas_size(C)), height(canvas_size(C)), matches(C), tiled.fold(M, width(canvas_size(C)), height(canvas_size(C)), (seed_x(wand_options(C)), seed_y(wand_options(C))))))
            & holds((cmd:draw.fill(fill_input(C), state(C)) == Err("draw.point_out_of_canvas")) == (\+ tiled.in_canvas(M, width(canvas_size(C)), height(canvas_size(C)), (x(fill_input(C)), y(fill_input(C))))))))).
evidence := sampled_each(gen.TiledRegionCase, 1000).
```

#### AC-PXL-875.2 — Gradient takes the nearest image

- **Criterion:** For 1,000 random gradients (both kinds) on canvases of 1 to 64 per side, in each of the four modes, the parameter `t` of every cell equals the parameter of `tiled.nearest_axis` of its centre to the start point on each wrapped axis, the cells written are the canvas cells (and the selection), no cell is written twice, and with `Off` the result equals a payload without the field. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, tiled_mode, all(C, pxl_tiled_gradient_case,
        holds(tiled.mode_field_gradient(payload(C)) == M)
        => (holds(array.all(gradient.cells(state(C), payload(C)),
                 K => gradient.parameter(state(C), payload(C), K)
                      == gradient.parameter_at(payload(C), (tiled.nearest_axis(tiled.wraps_x(M), width(canvas_size(C)), x(start(payload(C))), f64.of_int(fst(K)) + 0.5),
                                                              tiled.nearest_axis(tiled.wraps_y(M), height(canvas_size(C)), y(start(payload(C))), f64.of_int(snd(K)) + 0.5)))))
            & holds(array.has_repeat(gradient.cells(state(C), payload(C))) == false)))).
evidence := sampled_each(gen.TiledGradientCase, 1000).
```

#### AC-PXL-875.3 — Region selections fold

- **Criterion:** For 1,000 random rectangles, ellipses, lassos and polygons that cross the edges of canvases of 1 to 64 per side, in each of the four modes, the mask equals the set of the shape's plane cells folded by §2 (the plane cells outside the canvas on an axis that is not wrapped are dropped), combined with the previous mask by the table of `selection/state.md` §3.2. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, tiled_mode, all(C, pxl_tiled_selection_case,
        holds(tiled.mode_of(state(C), document(C), sprite(C)) == M)
        => holds(mask.after_region(state(C), document(C), sprite(C), region(C), combine(C))
                 == mask.combine_with(mask.current_of(state(C), document(C), sprite(C)), combine(C),
                                      tiled.folded_cells(M, width(canvas_size(C)), height(canvas_size(C)), mask.plane_cells(region(C))))))).
evidence := sampled_each(gen.TiledSelectionCase, 1000).
```

### REQ-PXL-876 — Move selection, move content, transform and paste wrap

- **Statement:** With the Tiled Mode of the sprite other than `Off`, `cmd:mask.move`, `cmd:transform.move`, `cmd:transform.apply`, `cmd:clipboard.paste` and `cmd:clipboard.paste_as_new_layer` fold their destination cells by the rule of §2 and follow §4.4 and §4.5.
- **Priority:** must

#### AC-PXL-876.1 — Move selection and move content

- **Criterion:** For 1,000 random masks, contents and offsets (including offsets larger than the canvas), in each of the four modes, `cmd:mask.move` gives the folded shifted mask and `cmd:transform.move` gives a cel whose pixel at each cell is the source pixel at the cell shifted back by `(dx, dy)` and folded on the wrapped axes, with no pixel lost on a wrapped axis; with `Off` the results equal those of the commands without the mode. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, tiled_mode, all(C, pxl_tiled_move_case,
        holds(tiled.mode_of(state(C), document(C), sprite(C)) == M)
        => (holds(mask.current_of(mask.after_move(state(C), document(C), sprite(C), dx(C), dy(C)), document(C), sprite(C))
                  == tiled.folded_shift(M, width(canvas_size(C)), height(canvas_size(C)), mask.current_of(state(C), document(C), sprite(C)), dx(C), dy(C)))
            & holds(array.all(array.range(0, width(canvas_size(C)) * height(canvas_size(C))),
                    K => transform.scope_pixel(transform.moved_state(state(C), document(C), sprite(C), scope(C), dx(C), dy(C)), document(C), sprite(C), scope(C), draw.cell_x_of(K, canvas_size(C)), draw.cell_y_of(K, canvas_size(C)))
                         == transform.scope_pixel(state(C), document(C), sprite(C), scope(C),
                                                  fst(tiled.shifted_back(M, canvas_size(C), K, dx(C), dy(C))),
                                                  snd(tiled.shifted_back(M, canvas_size(C), K, dx(C), dy(C))))))))).
evidence := sampled_each(gen.TiledMoveCase, 1000).
```

#### AC-PXL-876.2 — Transform and paste

- **Criterion:** For 1,000 random transforms and 1,000 random pastes whose destination crosses a wrapped edge, in each of the four modes, every destination cell is written at its folded cell, a cell reached twice takes the value of the later destination cell in row-major order, the pixels of a paste that crosses a wrapped edge appear on both sides, and err:clipboard.offset_out_of_range is returned only for a rectangle wholly outside the canvas on an axis that is not wrapped. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, tiled_mode, all(C, pxl_tiled_paste_case,
        holds(tiled.mode_of(state(C), document(C), sprite(C)) == M)
        => holds(clipboard.pasted_cells(state(C), document(C), sprite(C), target(C), position(C))
                 == tiled.folded_writes(M, width(canvas_size(C)), height(canvas_size(C)), clipboard.plane_writes(state(C), position(C))))))
    & all(M, tiled_mode, all(C, pxl_tiled_paste_case,
        holds(tiled.mode_of(state(C), document(C), sprite(C)) == M)
        => holds((cmd:clipboard.paste(document(C), sprite(C), target(C), position(C), state(C)) == Err("clipboard.offset_out_of_range"))
                 == array.all(clipboard.plane_cells(state(C), position(C)), Cell => (\+ tiled.in_canvas(M, width(canvas_size(C)), height(canvas_size(C)), Cell))))))
    & all(M, tiled_mode, all(T, pxl_tiled_transform_case,
        holds(tiled.mode_of(state(T), document(T), sprite(T)) == M)
        => holds(transform.destination_writes(state(T), document(T), sprite(T), scope(T), ops(T), pivot(T), method(T))
                 == tiled.folded_writes(M, width(canvas_size(T)), height(canvas_size(T)), transform.plane_writes(state(T), document(T), sprite(T), scope(T), ops(T), pivot(T), method(T)))))).
evidence := [sampled_each(gen.TiledPasteCase, 1000), sampled_each(gen.TiledPasteCase, 1000), sampled_each(gen.TiledTransformCase, 1000)].
```

#### AC-PXL-876.3 — Commands the mode does not touch

- **Criterion:** For 500 random inputs of each of `cmd:transform.flip`, `cmd:transform.rotate_quarter`, `cmd:image.crop`, `cmd:image.trim`, `cmd:image.flatten` and the adjustments of `color-image/adjustments.md`, in each of the four modes, the resulting state equals the state with `Off`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, tiled_mode, all(C, pxl_tiled_unaffected_case,
        holds(cmd.apply(tool.with_tiled(state(C), M), command(C)) == cmd.apply(tool.with_tiled(state(C), Off()), command(C))))).
evidence := sampled_each(gen.TiledUnaffectedCase, 500).
```

## 6. Tests

### TEST-PXL-874 — Verification of the wrapping rule on stroke tools

- **Verifies:** AC-PXL-874.1, AC-PXL-874.2, AC-PXL-874.3, AC-PXL-874.4
- **Method:** property tests over the four modes comparing a stroke with the folded result of the same stroke on a plane canvas; replay and preview comparisons.

### TEST-PXL-875 — Verification of the bucket, gradient and region selections

- **Verifies:** AC-PXL-875.1, AC-PXL-875.2, AC-PXL-875.3
- **Method:** property tests comparing each result with an independent flood fill on the torus, the nearest-image gradient formula and the folded shape cells.

### TEST-PXL-876 — Verification of move, transform and paste

- **Verifies:** AC-PXL-876.1, AC-PXL-876.2, AC-PXL-876.3
- **Method:** property tests comparing each result with the folded shift or the folded destination cells, and the unaffected commands with their result under `Off`.

## Generated cases of the criteria

The record types below are the cases that the generators of this file's criteria produce. They are verification inputs, not part of the product model.

### type:PxlTiledStrokeCase

- **Owner:** PXL

A stroke payload with a canvas and the state it is applied to.

```rust
pub struct PxlTiledStrokeCase {
    pub state: AppState,
    pub replica: Replica,
    pub document: Id<Document>,
    pub payload: StrokeInput,
    pub canvas_size: Size,       // the canvas of the target sprite
    pub plane_size: Size,        // three times the canvas on each side, the plane canvas of AC-PXL-874.1
    pub other_mode: TiledMode,   // a session mode different from the payload's
}
```

### type:PxlTiledReadCase

- **Owner:** PXL

A Blur, Jumble or Pattern-brush stroke with its canvas.

```rust
pub struct PxlTiledReadCase { pub payload: StrokeInput, pub canvas_size: Size, pub brush_origin: (i32, i32) }
```

### type:PxlTiledRegionCase

- **Owner:** PXL

An image with a seed, a fill payload and a wand option set that match the same cells.

```rust
pub struct PxlTiledRegionCase {
    pub state: AppState,
    pub fill_input: FillInput,
    pub wand_options: WandOptions,
    pub canvas_size: Size,
    pub matches: Vec<bool>,      // row-major, one flag per canvas cell
}
```

### type:PxlTiledGradientCase

- **Owner:** PXL

```rust
pub struct PxlTiledGradientCase { pub state: AppState, pub payload: GradientInput, pub canvas_size: Size }
```

### type:PxlTiledSelectionCase

- **Owner:** PXL

```rust
pub struct PxlTiledSelectionCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub region: MaskRegion,      // a rectangle, ellipse, lasso or polygon of the unbounded plane
    pub combine: MaskCombine,
    pub canvas_size: Size,
}
```

### type:PxlTiledMoveCase

- **Owner:** PXL

```rust
pub struct PxlTiledMoveCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub scope: OpScope,
    pub dx: i32,
    pub dy: i32,
    pub canvas_size: Size,
}
```

### type:PxlTiledPasteCase

- **Owner:** PXL

```rust
pub struct PxlTiledPasteCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub target: CelTarget,
    pub position: Option<(i32, i32)>,
    pub canvas_size: Size,
}
```

### type:PxlTiledTransformCase

- **Owner:** PXL

```rust
pub struct PxlTiledTransformCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub scope: OpScope,
    pub ops: Vec<TransformOp>,
    pub pivot: Vec2,
    pub method: ResampleMethod,
    pub canvas_size: Size,
}
```

### type:PxlTiledUnaffectedCase

- **Owner:** PXL

```rust
pub struct PxlTiledUnaffectedCase { pub state: AppState, pub command: Command }
```
