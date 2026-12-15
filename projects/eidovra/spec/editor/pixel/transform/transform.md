# Transform: move, free transform, flip, quarter turns, pivot

Owner: PXL (Part B). Namespace `transform` (contracts §9.1). Sampling algorithms are in `resampling.md` of this
directory. The selection that scopes a transform is in `../selection/state.md`; the cels written are an `OpScope`
(`../selection/state.md` §2). The derived-layer rules of bound sprites are in `../selection/index.md` §13 (ADR-0486).

Requirements REQ-PXL-230 to REQ-PXL-237, invariants INV-PXL-204 and INV-PXL-205 and tests TEST-PXL-214 to TEST-PXL-217
are defined here (with `resampling.md` for the sampling algorithms).

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-230 | Move selection content by integer offsets |
| Requirement | REQ-PXL-231 | Free transform: rotation, scale and skew as one affine matrix |
| Requirement | REQ-PXL-232 | Pivot handling |
| Requirement | REQ-PXL-233 | Flip horizontal and vertical |
| Requirement | REQ-PXL-234 | Quarter turns (90, 180, 270 degrees) |
| Requirement | REQ-PXL-235 | Resampling methods |
| Requirement | REQ-PXL-236 | Preview equals apply |
| Requirement | REQ-PXL-237 | The selection follows the transformed content |
| Invariant | INV-PXL-204 | Integer transforms are exact |
| Invariant | INV-PXL-205 | Preview and apply agree |
| Command | cmd:transform.apply | Free transform (affine) of the scoped content and mask |
| Command | cmd:transform.move | Integer translation of the scoped content and mask |
| Command | cmd:transform.flip | Flip horizontal or vertical |
| Command | cmd:transform.rotate_quarter | Rotate by 90, 180 or 270 degrees |
| Query | qry:transform.preview | Bounds and pixel count that `apply` would produce |
| Type | type:Affine2 | 2-D affine map |
| Type | type:TransformOp | One operation of a free transform |
| Type | type:ResampleMethod | Nearest or RotSprite |
| Type | type:FlipAxis | Horizontal or vertical |
| Type | type:QuarterTurn | Cw90, Cw180, Cw270 |
| Type | type:FlipTarget | Mask or Sprite |
| Type | type:TransformPreview | Result of `qry:transform.preview` |

Types used, not redefined: `OpScope`, `MaskState`, `ScopeReceipt` (`../selection/state.md`), `DrawReceipt` (Part A,
`stroke-model.md` §2), `Vec2` (GEO), `RasterRect`, `PixelBuffer`, `RasterMask` (RAS), `Id<Sprite>`, `Id<Frame>`,
`Id<Layer>`, `Id<Document>` (Part C and DATA).

## 2. Data structures

### type:Affine2

- **Owner:** PXL

Maps a point `(x, y)` to `(a·x + c·y + e, b·x + d·y + f)`. Components are `f64`, finite.

```rust
pub struct Affine2 { pub a: f64, pub b: f64, pub c: f64, pub d: f64, pub e: f64, pub f: f64 }
```

- `determinant = a·d − b·c`. A matrix with `determinant` of absolute value below `1e-12` is singular (`err:transform.singular`).
- Composition `M2 ∘ M1` is the usual product, computed with `+ − ×` only in the fixed order written in the code
  (ADR-0008, contracts §10.2).
- The inverse is `(1/det) · adj`; the division is `f64` and correctly rounded.

### type:TransformOp

- **Owner:** PXL

```rust
pub enum TransformOp {
    Translate { dx: f64, dy: f64 },   // canvas units; each finite, |dx|, |dy| ≤ 65536, else err:transform.translate_out_of_range
    Rotate { angle: f64 },            // radians; finite; |angle| ≤ 2π·1024 (values beyond are reduced by eidovra-math before use)
    Scale { sx: f64, sy: f64 },       // each with 1/256 ≤ |s| ≤ 256; negative values mirror
    Skew { kx: f64, ky: f64 },        // tangents; each finite, |k| ≤ 16
}
```

`Rotate` uses `cos` and `sin` from the `eidovra-math` wrapper (contracts §10.3), never from `std`.

### type:ResampleMethod

- **Owner:** PXL

```rust
pub enum ResampleMethod { Nearest, RotSprite }
```

`Nearest` is the default for every transform. `RotSprite` is valid for every list of `TransformOp`; a list of `Rotate` and
`Translate` uses the RAS rotation; a list with `Scale` or `Skew` uses the general form of `classic-gaps/resize-rotate.md` §3.1 (ADR-1208). `resampling.md` §3 defines both.

### type:FlipAxis

- **Owner:** PXL

```rust
pub enum FlipAxis { Horizontal, Vertical }
```

### type:QuarterTurn

- **Owner:** PXL

```rust
pub enum QuarterTurn { Cw90, Cw180, Cw270 }
```

### type:FlipTarget

- **Owner:** PXL

```rust
pub enum FlipTarget { Mask, Sprite }
```

### type:TransformPreview

- **Owner:** PXL

```rust
pub struct TransformPreview {
    pub dest_bounds: Option<RasterRect>,   // bounds of the transformed content clipped to the canvas; None when empty
    pub changed_pixels: u64,               // destination pixels whose value would change
    pub mask_bounds: Option<RasterRect>,   // bounds of the transformed mask clipped to the canvas
}
```

## 3. Matrix from operations and pivot

Let `p = (px, py)` be the pivot (`Vec2`, canvas coordinates; finite and in `[-65536, 65536]` each, else
`err:transform.invalid_pivot`). Each op `O_i` is an `Affine2` about the pivot:
`A_i = T(p) · L_i · T(−p)`, where `L_i` is the linear part (translation for `Translate`, the rotation, scale or skew
matrix for the others, with `Rotate` using `cos θ`, `sin θ` from `eidovra-math`).

Operations apply in list order: the total matrix is `M = A_n ∘ … ∘ A_1`. Default pivot is the centre of the scope
bounds of §4.1, `((min x + max x)/2, (min y + max y)/2)` in `f64` over the half-open cel regions, computed by the boundary
and passed in the payload (the core does not infer it; ADR-0469). When the scope bounds are empty the boundary uses the
bounds of the mask, and the canvas centre `(W/2, H/2)` when there is no mask either.

Operations are validated before use: `1/256 ≤ |sx|, |sy| ≤ 256` and `|kx|, |ky| ≤ 16`, else
`err:transform.scale_out_of_range` or `err:transform.skew_out_of_range`; a finite `Translate` with `|dx|` or `|dy|` above
65536 is `err:transform.translate_out_of_range`; a non-finite value is `err:transform.invalid_matrix`. The offsets of
`cmd:transform.move` (`i32`) obey the same 65536 bound. Up to 64 operations (`err:transform.too_many_ops`).

## 4. Applying a matrix

### 4.1 Regions

All coordinates are canvas coordinates (contracts §7.2); the matrix `M` and the pivot are canvas coordinates too. A cel with
origin `(ox, oy)` and stored size `(w, h)` holds its pixel `(u, v)`, `0 ≤ u < w`, `0 ≤ v < h`, at canvas position
`(ox + u, oy + v)`. The origin is added once, here (`selection/state.md` §3.4). The **cel region** of a cel is
`[ox, ox + w) × [oy, oy + h)`. The **scope bounds** are the bounding rectangle of the cel regions of the scope cels; they
are empty when no scope cel has stored pixels. When the scope has no stored pixels and there is no mask, the command changes
nothing (§9).

### 4.2 Write rule for content

Each scope cel `c` is transformed on its own, in this order. Before step 1 the command takes a **snapshot** `S_c` of the
stored pixels and origin of `c` (its pre-transform values); steps 2 and 3 read `S_c` and never the cleared cel, so clearing
does not change what is sampled.

1. **Clear.** Every stored pixel of `c` is set to the transparent value of the mode. Nothing of the source survives in place
   unless the destination covers it again.
2. **Destination box.** `D_c` is the axis-aligned box `[⌊min x⌋, ⌈max x⌉) × [⌊min y⌋, ⌈max y⌉)` of the four corners of the
   transformed cel region `M(cel region of c)`.
3. **Sample.** With `Nearest`, each destination pixel centre `(X + 0.5, Y + 0.5)` maps back to `(u, v) = M⁻¹(X + 0.5, Y + 0.5)`,
   and takes the value of the snapshot `S_c` at `(⌊u⌋, ⌊v⌋)`, transparent outside the cel region (`resampling.md` §1). With `RotSprite` the box
   and the sampling are those of `resampling.md` §3.4.
4. **Write.** Destination pixels inside the canvas receive the sampled values. Pixels of `D_c` outside the canvas are dropped
   (INV-PXL-202; the canvas does not grow).
5. **Cel update.** The cel's origin becomes `(max(X0, 0), max(Y0, 0))` for the box origin `(X0, Y0)`, and its stored size
   becomes the part of `D_c` inside the canvas. A cel whose stored pixels are then all transparent is removed by the cel
   removal rule of part C (`_interfaces.md` §2).

A transform never creates a cel: a scope entry without a cel is skipped and counted (`selection/state.md` §2). The command's
`changed_pixels` counts the positions of every scope cel whose stored value differs from its value before the command; a
position is counted once.

### 4.3 Mask rule

When `current` is `Some(m)` and `method` is `Nearest`, the mask is transformed with the same matrix and nearest sampling of its one-bit values (under `RotSprite` it follows `classic-gaps/resize-rotate.md` §3.2), over the
box `D_m` of the four corners of the mask bounds. A destination pixel `(X, Y)` of `D_m` inside the canvas is in the new mask
iff `⌊M⁻¹(X + 0.5, Y + 0.5)⌋` is in the old mask (REQ-PXL-237). The new mask is exactly that set; the old mask is replaced
and its pixels outside `D_m` are not kept. An empty result is stored as `None`. The mask change follows `state.md` §3.1.

### 4.4 Errors and limits

A non-invertible `M` (`|det| < 1e-12`) is `err:transform.singular`. A destination box `D_c` or `D_m` larger than 8192 on a side
or 16,777,216 pixels is `err:transform.result_too_large`, checked for every box before any pixel is written. A RotSprite
source region above 256 pixels on a side, or a RotSprite scope with more than 4 cels that have stored pixels, is
`err:transform.work_limit_exceeded` (`resampling.md` §3.3).

A `Cels` scope that names a derived cel of a bound sprite is refused with `err:transform.derived_layer` before any pixel is
read. A `target = Sprite` operation on a sprite that has a derived layer is refused the same way. An `OpScope::Sprite` skips
derived layers and counts them in `skipped_layers` (`../selection/index.md` §13, ADR-0486). Every scoped command returns
`ScopeReceipt`, whose `skipped_cels` and `skipped_layers` report what the scope skipped (`../selection/state.md` §2).

## 5. Commands

**Execution model.** Every command of this file runs synchronously inside `transition` as pure work whose bound is a named
constant (ADR-1063, ADR-0471, contracts.md §14); none runs as an `Effect::Job`. The bounds are `MAX_DEST_SIDE` (8192) and
`MAX_COMMAND_WORK` (`color-image/canvas-and-size.md` §8) for every command, and for the RotSprite method the constants of
`resampling.md` §3.3: `ROTSPRITE_MAX_SIDE` (256) and `ROTSPRITE_MAX_CELS` (4). `rotate_rotsprite` is called as one bounded
synchronous function; it has no job step and no cancellation point, and RAS defines no `JobKind` for it. AC-PXL-235.3 is the
perf-regression criterion that ADR-1063 requires.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.pivot_max` | `65536` | pixels | `REQ-PXL-232` |
| `limit.scale_max` | `256` | factor | `REQ-PXL-231` |
| `limit.skew_max` | `16` | tangent | `REQ-PXL-231` |
| `limit.translate_max` | `65536` | pixels | `REQ-PXL-231` |
| `limit.ops_max` | `64` | operations | `REQ-PXL-231` |
| `limit.dest_side_max` | `8192` | pixels | `REQ-PXL-231` |
| `limit.dest_area_max` | `16777216` | pixels | `REQ-PXL-231` |
| `limit.rotsprite_side_max` | `256` | pixels | `REQ-PXL-235` |
| `limit.rotsprite_cels_max` | `4` | cels | `REQ-PXL-235` |
| `limit.rotsprite_dest_side_max` | `512` | pixels per destination box side of a general-form RotSprite (`classic-gaps/resize-rotate.md` §3.3) | `REQ-PXL-906` |

### type:TransformCommand — Payload enum of the `transform` namespace

- **Owner:** PXL

One variant per `cmd:transform.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum TransformCommand {
    Apply { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, pivot: Vec2, ops: Vec<TransformOp>, method: ResampleMethod },
    Move { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, dx: i32, dy: i32 },
    Flip { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, axis: FlipAxis, target: FlipTarget },
    RotateQuarter { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, turns: QuarterTurn, target: FlipTarget },
    MoveDrop { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, dx: i32, dy: i32, drop: SelectionDrop, copy: bool, background: PixelValue },
    ApplyDrop { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, pivot: Vec2, ops: Vec<TransformOp>, method: ResampleMethod, drop: SelectionDrop, copy: bool, background: PixelValue },
}
```

### cmd:transform.apply — Free transform

- **Satisfies:** REQ-PXL-231, REQ-PXL-232, REQ-PXL-235, REQ-PXL-237, REQ-PXL-233
- **Gating:** REQ-PXL-231, REQ-PXL-232, REQ-PXL-235, REQ-PXL-237, REQ-PXL-233
- **Effects:** none
- **Limits:** limit.pivot_max, limit.scale_max, limit.skew_max, limit.translate_max, limit.ops_max, limit.dest_side_max, limit.dest_area_max, limit.rotsprite_side_max, limit.rotsprite_cels_max, limit.rotsprite_dest_side_max
- **Payload:** `ApplyTransform { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, pivot: Vec2, ops: Vec<TransformOp>, method: ResampleMethod }`.
- **Result:** `ScopeReceipt` (`CommandReceipt::Transform`): `draw.changed_pixels` counts destination pixels whose value changed
  in any cel; `draw.bounds` is the union of destination cel bounds; `draw.tiles_touched` counts copied tiles.
- **Errors:** err:transform.target_not_found, err:transform.layer_locked, err:transform.layer_not_paintable,
  err:transform.derived_layer, err:transform.invalid_pivot, err:transform.invalid_matrix, err:transform.scale_out_of_range,
  err:transform.skew_out_of_range, err:transform.translate_out_of_range, err:transform.too_many_ops, err:transform.singular,
  err:transform.result_too_large, err:transform.work_limit_exceeded
- **Undo:** Undoable, one entry covering every changed cel and the mask. Undo restores the pre-transform tiles and mask.
- **Surfaces:** Edit > Transform (Ctrl+T) and the selection handles of the Move tool (drag: preview via
  `qry:transform.preview`, commit on release with this command); MCP tool `transform_apply`; CLI
  `eidovra transform apply --input <file.json>`.

Tiled Mode: with the Tiled Mode of the sprite other than `Off` (`tiled.mode_of(State, document, sprite)`, `classic-gaps/tiled-drawing.md` §3.2), the destination cells of the transformed content are folded into the canvas, a cell reached twice taking the later destination cell in row-major order (§2 and §4.5 of that file, REQ-PXL-876, ADR-1201). With `Off` nothing changes.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ scope_target_exists(State, Document, Sprite, Scope)` | `err:transform.target_not_found` | `REQ-PXL-230`, `REQ-PXL-231` |
| 2 | `scope_has_locked_layer(State, Document, Sprite, Scope)` | `err:transform.layer_locked` | `REQ-PXL-416` |
| 3 | `scope_has_tilemap_layer(State, Document, Sprite, Scope)` | `err:transform.layer_not_paintable` | `REQ-PXL-412` |
| 4 | `scope_has_derived_cel(State, Document, Sprite, Scope)` | `err:transform.derived_layer` | `ADR-0486` |
| 5 | `\+ finite_pivot(Pivot) or pivot_x(Pivot) > limit.pivot_max or pivot_x(Pivot) < 0 - limit.pivot_max or pivot_y(Pivot) > limit.pivot_max or pivot_y(Pivot) < 0 - limit.pivot_max` | `err:transform.invalid_pivot` | `REQ-PXL-232` |
| 6 | `\+ finite_ops(Ops)` | `err:transform.invalid_matrix` | `REQ-PXL-231`, `AC-PXL-231.5` |
| 7 | `scale_out_of_range(Ops, limit.scale_max)` | `err:transform.scale_out_of_range` | `REQ-PXL-231` |
| 8 | `skew_out_of_range(Ops, limit.skew_max)` | `err:transform.skew_out_of_range` | `REQ-PXL-231` |
| 9 | `translate_out_of_range(Ops, limit.translate_max)` | `err:transform.translate_out_of_range` | `AC-PXL-231.5` |
| 10 | `list_len(Ops) > limit.ops_max` | `err:transform.too_many_ops` | `REQ-PXL-231` |
| 11 | `abs(matrix_det(Ops, Pivot)) < 1e-12` | `err:transform.singular` | `REQ-PXL-231` |
| 12 | `dest_side(State, Document, Sprite, Scope, Ops, Pivot) > limit.dest_side_max or dest_area(State, Document, Sprite, Scope, Ops, Pivot) > limit.dest_area_max` | `err:transform.result_too_large` | `REQ-PXL-231` |
| 13 | `method_is_rotsprite(Method) and (rotsprite_cels(State, Document, Sprite, Scope) > limit.rotsprite_cels_max or rotsprite_side(State, Document, Sprite, Scope) > limit.rotsprite_side_max or rotsprite_dest_side(State, Document, Sprite, Scope, Ops, Pivot) > limit.rotsprite_dest_side_max) or command_work_exceeded(State, Document, Sprite, Scope)` | `err:transform.work_limit_exceeded` | `AC-PXL-235.2`, `ADR-1063` |
| 14 | `true` | `ok(transform.applied_state(State, Document, Sprite, Scope, Ops, Pivot, Method), transform.scope_receipt(State, Document, Sprite, Scope), [])` | `REQ-PXL-231`, `REQ-PXL-232`, `REQ-PXL-235`, `REQ-PXL-237` |

The payload fields are `Document`, `Sprite`, `Scope`, `Pivot`, `Ops` (a list of `TransformOp`) and `Method` (a `ResampleMethod`). The rows follow the order of the `Errors` field, which is also the order in which section 3 validates the pivot and then the operations. The matrix is `M = A_n ∘ … ∘ A_1` of section 3; `matrix_det` is the determinant of that matrix, and `rotsprite_dest_side` is the largest side of a destination box of a general-form RotSprite (`classic-gaps/resize-rotate.md` §3.1; 0 for a list of `Rotate` and `Translate` only and for `Nearest`); the side of a cel region or of the mask bounds counts in `rotsprite_side` (§3.3 there). The limits are those of section 3 and section 4.4 (`limit.scale_max` stands for the range `1/256 ≤ |s| ≤ 256`: `scale_out_of_range` holds when `|s| × limit.scale_max < 1` or `|s| > limit.scale_max`). The command work bound is the named constant of `color-image/canvas-and-size.md` section 8 (ADR-1063), so it has no limit atom here.


### cmd:transform.move — Move content by integer offsets

- **Satisfies:** REQ-PXL-230, REQ-PXL-237, REQ-PXL-236
- **Gating:** REQ-PXL-230, REQ-PXL-231, REQ-PXL-236, REQ-PXL-237
- **Effects:** none
- **Limits:** limit.translate_max, limit.dest_side_max, limit.dest_area_max
- **Generator:** gen.TransformMove
- **Payload:** `MoveContent { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, dx: i32, dy: i32 }`.
- **Result:** `ScopeReceipt` (`CommandReceipt::Transform`).
- **Errors:** err:transform.target_not_found, err:transform.layer_locked, err:transform.layer_not_paintable,
  err:transform.derived_layer, err:transform.translate_out_of_range, err:transform.result_too_large,
  err:transform.work_limit_exceeded
- **Undo:** Undoable, one entry.
- **Surfaces:** Move tool drag (commit on release); keyboard arrows in the reference editor's Move tool (its drawing documentation
  lists the Move tool at Ctrl/⌘ or V); MCP tool `transform_move`; CLI `eidovra transform move`.
- **Equality:** `move(dx, dy)` equals `apply` with `ops = [Translate{dx, dy}]` and method `Nearest` exactly (INV-PXL-204).

Tiled Mode: with the Tiled Mode of the sprite other than `Off` (`tiled.mode_of(State, document, sprite)`, `classic-gaps/tiled-drawing.md` §3.2), the destination cells are folded on the wrapped axes, so content moved past an edge re-enters on the opposite side (§2 and §4.5 of that file, REQ-PXL-876, ADR-1201). With `Off` nothing changes.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ scope_target_exists(State, Document, Sprite, Scope)` | `err:transform.target_not_found` | `REQ-PXL-230` |
| 2 | `scope_has_locked_layer(State, Document, Sprite, Scope)` | `err:transform.layer_locked` | `REQ-PXL-416` |
| 3 | `scope_has_tilemap_layer(State, Document, Sprite, Scope)` | `err:transform.layer_not_paintable` | `REQ-PXL-412` |
| 4 | `scope_has_derived_cel(State, Document, Sprite, Scope)` | `err:transform.derived_layer` | `ADR-0486` |
| 5 | `abs(Dx) > limit.translate_max or abs(Dy) > limit.translate_max` | `err:transform.translate_out_of_range` | `AC-PXL-231.5` |
| 6 | `move_dest_side(State, Document, Sprite, Scope, Dx, Dy) > limit.dest_side_max or move_dest_area(State, Document, Sprite, Scope, Dx, Dy) > limit.dest_area_max` | `err:transform.result_too_large` | `REQ-PXL-230`, `REQ-PXL-231` |
| 7 | `command_work_exceeded(State, Document, Sprite, Scope)` | `err:transform.work_limit_exceeded` | `ADR-1063` |
| 8 | `true` | `ok(transform.moved_state(State, Document, Sprite, Scope, Dx, Dy), transform.scope_receipt(State, Document, Sprite, Scope), [])` | `REQ-PXL-230`, `REQ-PXL-237`, `INV-PXL-204` |

The payload fields are `Document`, `Sprite`, `Scope`, `Dx` and `Dy` (`i32`). The rows follow the order of the `Errors` field. `move(dx, dy)` is `apply` with `Translate{dx, dy}` and `Nearest` (Equality of this command), so rows 5 to 7 are the rows of that apply that concern a translation.

```noema gen.TransformMove
def gen.TransformMove :: u64 -> u64 -> id(document) -> id(sprite) -> scope -> transform_move.
gen.TransformMove(Seed, Case, Document, Sprite, Scope) :=
    MoveContent(Document, Sprite, Scope,
                rand.range(seed.derive(Seed, "dx"), Case, 0 - 64, 64),
                rand.range(seed.derive(Seed, "dy"), Case, 0 - 64, 64)).
```

The generator draws offsets from -64 to 64, inside `limit.translate_max`, for the scope passed in; AC-PXL-230.1 asks for random cels, masks and offsets drawn from a fixed seed.


### cmd:transform.flip — Flip

- **Satisfies:** REQ-PXL-233, REQ-PXL-237
- **Gating:** REQ-PXL-232, REQ-PXL-233, REQ-PXL-237
- **Effects:** none
- **Limits:** none
- **Generator:** gen.TransformFlip
- **Payload:** `FlipContent { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, axis: FlipAxis, target: FlipTarget }`.
  `target = Mask` mirrors the content and the mask about the centre of the region of §5 (the mask bounds, or the scope bounds of
  §4.1 when there is no mask). `target = Sprite` requires `OpScope::Sprite` of the same sprite (else
  `err:transform.target_not_found`) and mirrors the whole canvas (below).
- **Result:** `ScopeReceipt` (`CommandReceipt::Transform`).
- **Errors:** err:transform.target_not_found, err:transform.layer_locked, err:transform.layer_not_paintable,
  err:transform.derived_layer, err:transform.work_limit_exceeded
- **Undo:** Undoable, one entry.
- **Surfaces:** Edit > Flip > Horizontal / Vertical (Sprite or Mask target, as in the reference editor's documented Flip command with
  `target` "sprite" or "mask"); MCP tool `transform_flip`; CLI `eidovra transform flip`.

Exact formula, for a region of `w` columns starting at `x0` (mask target: its region; sprite target: `x0 = 0`, `w = W`):
`x' = 2·x0 + w − 1 − x`. The vertical axis is analogous with `y0`, `h`. For a mask target the region's pixels move under this
map; the region's cel storage is extended to cover the region before the write (new pixels transparent), and the mask moves
with the same map. The result is exact for every colour mode.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ scope_target_exists(State, Document, Sprite, Scope) or (target_is_sprite(Target) and \+ scope_is_sprite(Scope, Sprite))` | `err:transform.target_not_found` | `REQ-PXL-233` |
| 2 | `scope_has_locked_layer(State, Document, Sprite, Scope)` | `err:transform.layer_locked` | `REQ-PXL-416` |
| 3 | `scope_has_tilemap_layer(State, Document, Sprite, Scope)` | `err:transform.layer_not_paintable` | `REQ-PXL-412` |
| 4 | `scope_has_derived_cel(State, Document, Sprite, Scope)` | `err:transform.derived_layer` | `ADR-0486` |
| 5 | `command_work_exceeded(State, Document, Sprite, Scope)` | `err:transform.work_limit_exceeded` | `ADR-1063` |
| 6 | `true` | `ok(transform.flipped_state(State, Document, Sprite, Scope, Axis, Target), transform.scope_receipt(State, Document, Sprite, Scope), [])` | `REQ-PXL-233`, `REQ-PXL-237`, `AC-PXL-232.2` |

The payload fields are `Document`, `Sprite`, `Scope`, `Axis` and `Target`. A sprite target needs `OpScope::Sprite` of the same sprite (row 1). Row 1 is first, as the first code of the `Errors` field. The mirror map is the exact formula of this section, `x' = 2·x0 + w − 1 − x`.

```noema transform.flip_map
def transform.flip_map :: u64 -> u64 -> u64 -> u64.
transform.flip_map(X0, W, X) := 2 * X0 + W - 1 - X.
```

```noema gen.TransformFlip
def gen.TransformFlip :: u64 -> u64 -> id(document) -> id(sprite) -> scope -> transform_flip.
gen.TransformFlip(Seed, Case, Document, Sprite, Scope) :=
    FlipContent(Document, Sprite, Scope,
                rand.pick(seed.derive(Seed, "axis"), Case, [Horizontal(), Vertical()]),
                rand.pick(seed.derive(Seed, "target"), Case, [Mask(), Sprite()])).
```


### cmd:transform.rotate_quarter — Quarter turns

- **Satisfies:** REQ-PXL-234, REQ-PXL-237
- **Gating:** REQ-PXL-234, REQ-PXL-237
- **Effects:** none
- **Limits:** limit.dest_side_max, limit.dest_area_max
- **Payload:** `QuarterRotate { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, turns: QuarterTurn, target: FlipTarget }`.
- **Result:** `ScopeReceipt` (`CommandReceipt::Transform`).
- **Errors:** err:transform.target_not_found, err:transform.layer_locked, err:transform.layer_not_paintable,
  err:transform.derived_layer, err:transform.work_limit_exceeded, err:transform.result_too_large
- **Undo:** Undoable, one entry.
- **Surfaces:** Edit > Rotate > 90 / 180 / 270 (the reference editor's documented Edit > Rotate menu gives 90° and 180° for a selection;
  270° is the same command with the opposite direction, ADR-0469); MCP tool `transform_rotate_quarter`; CLI
  `eidovra transform rotate`.

Mask target, `Cw90` (rotation clockwise in raster orientation, +y down): the region `R` is the mask bounds, or the scope
bounds when there is no mask. Its size is `w × h` with top-left `(x0, y0)`. A pixel at local `(u, v)` (`0 ≤ u < w`,
`0 ≤ v < h`) moves to local `(h − 1 − v, u)` in a region of size `h × w`. The new top-left is
`(x0 + ⌊(w − h)/2⌋, y0 + ⌊(h − w)/2⌋)`, using floor division, so the new region is centred on the old one. This shift belongs to
the mask target only. `Cw180` maps `(u, v)` to `(w − 1 − u, h − 1 − v)`, same region. `Cw270` maps `(u, v)` to `(v, w − 1 − u)` in
the `h × w` region, with the same top-left rule. All are exact permutations.

Sprite target: the canvas origin stays `(0, 0)`, and the region is the whole canvas `[0, W) × [0, H)`. The canvas maps are:

| Turn or flip | Canvas pixel `(x, y)` moves to | New canvas size |
|---|---|---|
| `Cw90` | `(H − 1 − y, x)` | `H × W` |
| `Cw180` | `(W − 1 − x, H − 1 − y)` | `W × H` |
| `Cw270` | `(y, W − 1 − x)` | `H × W` |
| Flip horizontal | `(W − 1 − x, y)` | `W × H` |
| Flip vertical | `(x, H − 1 − y)` | `W × H` |

Every cel of every image layer moves with the same map. A cel with origin `(ox, oy)` and stored size `(w, h)` gets the new
origin of the minimum of its mapped corners, and its stored pixels are the same values in the rotated or mirrored order:
`Cw90` gives origin `(H − oy − h, ox)` and stored size `h × w`; `Cw180` gives `(W − ox − w, H − oy − h)` and `w × h`;
`Cw270` gives `(oy, W − ox − w)` and `h × w`; flip horizontal gives `(W − ox − w, oy)` and `w × h`; flip vertical gives
`(ox, H − oy − h)` and `w × h`. The mask, when present, moves with the same map (AC-PXL-232.2). Locked image layers are refused
(`err:transform.layer_locked`); a tilemap layer is refused (`err:transform.layer_not_paintable`); a sprite with a derived layer
is refused (`err:transform.derived_layer`, `../selection/index.md` §13); group layers hold no cels; hidden layers and
reference-flagged layers move with the canvas. The canvas size change of `Cw90` and `Cw270` (the new size is `H × W`) is the position and size rule of part C's
`cmd:sprite.resize_canvas` (`_interfaces.md` §2), applied as one step of this command; no cel pixel is clipped, because every
mapped corner lies inside the new canvas. An empty cel stays empty.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ scope_target_exists(State, Document, Sprite, Scope) or (target_is_sprite(Target) and \+ scope_is_sprite(Scope, Sprite))` | `err:transform.target_not_found` | `REQ-PXL-234` |
| 2 | `scope_has_locked_layer(State, Document, Sprite, Scope)` | `err:transform.layer_locked` | `REQ-PXL-416` |
| 3 | `scope_has_tilemap_layer(State, Document, Sprite, Scope)` | `err:transform.layer_not_paintable` | `REQ-PXL-412` |
| 4 | `scope_has_derived_cel(State, Document, Sprite, Scope)` | `err:transform.derived_layer` | `ADR-0486` |
| 5 | `command_work_exceeded(State, Document, Sprite, Scope)` | `err:transform.work_limit_exceeded` | `ADR-1063` |
| 6 | `quarter_dest_side(State, Document, Sprite, Scope, Turns, Target) > limit.dest_side_max or quarter_dest_area(State, Document, Sprite, Scope, Turns, Target) > limit.dest_area_max` | `err:transform.result_too_large` | `REQ-PXL-234`, `REQ-PXL-231` |
| 7 | `true` | `ok(transform.turned_state(State, Document, Sprite, Scope, Turns, Target), transform.scope_receipt(State, Document, Sprite, Scope), [])` | `REQ-PXL-234`, `REQ-PXL-237`, `AC-PXL-234.2` |

The payload fields are `Document`, `Sprite`, `Scope`, `Turns` (a `QuarterTurn`) and `Target`. The rows follow the order of the `Errors` field. For a sprite target the canvas maps and the new size `H × W` of section 5 are applied; a mask target uses the region rule of section 5 and no canvas size change, so row 6 is false for it.

```noema transform.quarter_map
def transform.cw90_x :: u64 -> u64 -> u64 -> u64.
transform.cw90_x(H, _, Y) := H - 1 - Y.

def transform.cw90_y :: u64 -> u64 -> u64.
transform.cw90_y(_, X) := X.

def transform.cw180_x :: u64 -> u64 -> u64.
transform.cw180_x(W, X) := W - 1 - X.

def transform.cw180_y :: u64 -> u64 -> u64.
transform.cw180_y(H, Y) := H - 1 - Y.
```

The block gives the canvas maps for `Cw90` and `Cw180` with the sprite target (`(x, y)` moves to `(H − 1 − y, x)` and `(W − 1 − x, H − 1 − y)`); `Cw270` and the mask target use the maps of section 5 as stated there.


### type:TransformQuery — Payload enum of the `transform` namespace

- **Owner:** PXL

One variant per `qry:transform.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum TransformQuery {
    Preview { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, pivot: Vec2, ops: Vec<TransformOp>, method: ResampleMethod },
}
```

### qry:transform.preview — Preview a free transform

- **Satisfies:** REQ-PXL-236
- **Gating:** REQ-PXL-230, REQ-PXL-231, REQ-PXL-235, REQ-PXL-236
- **Limits:** limit.pivot_max, limit.scale_max, limit.skew_max, limit.translate_max, limit.ops_max, limit.dest_side_max, limit.dest_area_max, limit.rotsprite_side_max, limit.rotsprite_cels_max, limit.rotsprite_dest_side_max
- **Parameters:** as `cmd:transform.apply`; the parameters of `cmd:transform.move` are converted to those of an apply with `Translate`.
- **Result:** `TransformPreview`.
- **Errors:** err:transform.target_not_found, err:transform.invalid_pivot, err:transform.invalid_matrix, err:transform.scale_out_of_range, err:transform.skew_out_of_range, err:transform.translate_out_of_range, err:transform.too_many_ops, err:transform.singular, err:transform.result_too_large, err:transform.work_limit_exceeded. The codes of `cmd:transform.apply` except err:transform.layer_locked, err:transform.layer_not_paintable and err:transform.derived_layer (a preview of a locked or derived layer is allowed, as for drawing in Part A).
  err:transform.derived_layer (a preview of a locked or derived layer is allowed, as for drawing in Part A).
- **Surfaces:** the live preview of the Move tool and of the free transform handles; MCP tool `transform_preview`; CLI
  `eidovra transform preview`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ scope_target_exists(State, Document, Sprite, Scope)` | `err:transform.target_not_found` | `REQ-PXL-230`, `REQ-PXL-231` |
| 2 | `scope_has_locked_layer(State, Document, Sprite, Scope)` | `err:transform.layer_locked` | `REQ-PXL-416` |
| 3 | `scope_has_tilemap_layer(State, Document, Sprite, Scope)` | `err:transform.layer_not_paintable` | `REQ-PXL-412` |
| 4 | `scope_has_derived_cel(State, Document, Sprite, Scope)` | `err:transform.derived_layer` | `ADR-0486` |
| 5 | `\+ finite_pivot(Pivot) or pivot_x(Pivot) > limit.pivot_max or pivot_x(Pivot) < 0 - limit.pivot_max or pivot_y(Pivot) > limit.pivot_max or pivot_y(Pivot) < 0 - limit.pivot_max` | `err:transform.invalid_pivot` | `REQ-PXL-232` |
| 6 | `\+ finite_ops(Ops)` | `err:transform.invalid_matrix` | `REQ-PXL-231`, `AC-PXL-231.5` |
| 7 | `scale_out_of_range(Ops, limit.scale_max)` | `err:transform.scale_out_of_range` | `REQ-PXL-231` |
| 8 | `skew_out_of_range(Ops, limit.skew_max)` | `err:transform.skew_out_of_range` | `REQ-PXL-231` |
| 9 | `translate_out_of_range(Ops, limit.translate_max)` | `err:transform.translate_out_of_range` | `AC-PXL-231.5` |
| 10 | `list_len(Ops) > limit.ops_max` | `err:transform.too_many_ops` | `REQ-PXL-231` |
| 11 | `abs(matrix_det(Ops, Pivot)) < 1e-12` | `err:transform.singular` | `REQ-PXL-231` |
| 12 | `dest_side(State, Document, Sprite, Scope, Ops, Pivot) > limit.dest_side_max or dest_area(State, Document, Sprite, Scope, Ops, Pivot) > limit.dest_area_max` | `err:transform.result_too_large` | `REQ-PXL-231` |
| 13 | `method_is_rotsprite(Method) and (rotsprite_cels(State, Document, Sprite, Scope) > limit.rotsprite_cels_max or rotsprite_side(State, Document, Sprite, Scope) > limit.rotsprite_side_max or rotsprite_dest_side(State, Document, Sprite, Scope, Ops, Pivot) > limit.rotsprite_dest_side_max) or command_work_exceeded(State, Document, Sprite, Scope)` | `err:transform.work_limit_exceeded` | `AC-PXL-235.2`, `ADR-1063` |
| 14 | `true` | `ok(transform.preview_of(State, Document, Sprite, Scope, Ops, Pivot, Method))` | `REQ-PXL-236`, `INV-PXL-205` |

The payload fields are those of `cmd:transform.apply`. Rows 2 to 4 are absent: a preview of a locked or derived layer is allowed (the Errors line). The result is `TransformPreview`, computed by the function that the apply uses for its destination box and changed pixels (INV-PXL-205).


## 6. Requirements

### REQ-PXL-230 — Move content by integer offsets

- **Statement:** `transform.move` translates the scoped content and mask by `(dx, dy)` exactly, with no resampling.
- **Priority:** must

#### AC-PXL-230.1 — Exact translation

- **Criterion:** For 1,000 random cels, masks and offsets drawn from a fixed seed recorded in the test, every destination pixel
  equals the source pixel at `(x − dx, y − dy)` and is transparent when that pixel is outside the source region; zero differing
  pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl_move_case,
        holds(array.all(transform.canvas_cells(before(T), document(T), sprite(T)),
                Cell => transform.scope_pixel(transform.moved_state(before(T), document(T), sprite(T), scope(T), dx(T), dy(T)), document(T), sprite(T), scope(T), draw.cell_x(Cell), draw.cell_y(Cell))
                        == transform.scope_pixel(before(T), document(T), sprite(T), scope(T), draw.cell_x(Cell) - dx(T), draw.cell_y(Cell) - dy(T))))).
evidence := sampled(gen.TransformMove, 1000).
```

#### AC-PXL-230.2 — The source is cleared

- **Criterion:** For 1,000 random cels with one opaque pixel at a random position and an offset `(dx, dy)` with both
  `|dx|, |dy| ≥ 1` such that the destination stays on the canvas: after `transform.move`, the source position is transparent
  and the destination position holds the opaque value. Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl_opaque_move_case,
        holds(transform.scope_pixel(transform.moved_state(before(T), document(T), sprite(T), scope(T), dx(T), dy(T)), document(T), sprite(T), scope(T), px(T), py(T))
              == color_mode.empty_value(colour_mode(sprite_of(before(T), document(T), sprite(T))))
              and transform.scope_pixel(transform.moved_state(before(T), document(T), sprite(T), scope(T), dx(T), dy(T)), document(T), sprite(T), scope(T), px(T) + dx(T), py(T) + dy(T))
                  == value(T))).
evidence := sampled(gen.OpaquePixelMove, 1000).
```

### REQ-PXL-231 — Free transform

- **Statement:** `transform.apply` maps content by the matrix of §3 with the sampling of §4 and the method given.
- **Priority:** must

#### AC-PXL-231.1 — Matrix application

- **Criterion:** For 500 random ops lists of rotations, scales and skews, the nearest-sampled result equals the reference
  implementation of §4 with the same matrix (computed in `f64` in the same order), zero differing pixels; the reference uses
  the same `eidovra-math` cos and sin.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(500, "ops_list_of_rotations_scales_and_skews"), method(Nearest())].
golden := reference_implementation("transform.md section 4", f64_same_order, eidovra_math_cos_sin).
tolerance := exact.
expect := [differing_pixels == 0].
```

#### AC-PXL-231.2 — Rotation by 360 degrees is the identity on the grid

- **Criterion:** For 200 random cels drawn from a fixed seed recorded in the test, `Rotate{angle: f64::TAU}` (reduced by
  eidovra-math) with `ResampleMethod::Nearest` returns the input bit-identically: every destination pixel centre maps back within
  `1e-9` of its own centre, so each `⌊·⌋` gives the same pixel. Zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl_transform_case,
        holds(transform.scope_cels(transform.applied_state(before(T), document(T), sprite(T), scope(T), [Rotate(2.0 * math.pi)], pivot(T), Nearest()), document(T), sprite(T), scope(T))
              == transform.scope_cels(before(T), document(T), sprite(T), scope(T)))).
evidence := sampled(gen.TransformCel, 200, "transform-seed").
```

#### AC-PXL-231.4 — Nearest identity returns the cel unchanged

- **Criterion:** For 500 random cels in each of the three colour modes drawn from a fixed seed recorded in the test, `transform.apply` with `ops = [Scale{sx: 1.0, sy: 1.0}]` (and, separately, `[Translate{dx: 0.0, dy: 0.0}]`) and `Nearest` leaves every scope cel's origin, stored size and pixels bit-identical to the input, so the sampling reads the snapshot of §4.2 and not the cleared cel; `changed_pixels = 0`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, color_mode,
        all(T, pxl_transform_case,
            holds(transform.scope_cels(transform.applied_state(before(T), document(T), sprite(T), scope(T), [Scale(1.0, 1.0)], pivot(T), Nearest()), document(T), sprite(T), scope(T))
                  == transform.scope_cels(before(T), document(T), sprite(T), scope(T))
                  and transform.scope_cels(transform.applied_state(before(T), document(T), sprite(T), scope(T), [Translate(0.0, 0.0)], pivot(T), Nearest()), document(T), sprite(T), scope(T))
                      == transform.scope_cels(before(T), document(T), sprite(T), scope(T))
                  and changed_pixels(transform.scope_receipt(before(T), document(T), sprite(T), scope(T))) == 0))).
evidence := sampled_each(gen.TransformCelOfMode, 500, "transform-seed").
```

#### AC-PXL-231.5 — Translation range

- **Criterion:** For 1,000 random `Translate` ops with `|dx|` or `|dy|` in `(65536, 1e12]`, and for `cmd:transform.move` with `|dx|` or `|dy|` above 65536 (`i32` values up to `i32::MAX`), `cmd:transform.apply`, `cmd:transform.move` and `qry:transform.preview` return err:transform.translate_out_of_range and change nothing; translations with `|dx|, |dy| ≤ 65536` are not refused by this rule, and a non-finite translation returns err:transform.invalid_matrix. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, pxl_translate_case,
        (holds(f64.abs(tx(T)) > f64.of_int(limit.translate_max) or f64.abs(ty(T)) > f64.of_int(limit.translate_max))
         => holds(cmd:transform.apply(document(T), sprite(T), scope(T), pivot(T), [Translate(tx(T), ty(T))], Nearest(), before(T)) == Err("transform.translate_out_of_range")
                  and qry:transform.preview(document(T), sprite(T), scope(T), pivot(T), [Translate(tx(T), ty(T))], Nearest(), before(T)) == Err("transform.translate_out_of_range")))
        & (holds(f64.abs(tx(T)) =< f64.of_int(limit.translate_max) and f64.abs(ty(T)) =< f64.of_int(limit.translate_max))
           => holds(not_err(cmd:transform.apply(document(T), sprite(T), scope(T), pivot(T), [Translate(tx(T), ty(T))], Nearest(), before(T)), "transform.translate_out_of_range"))))
    & all(T, pxl_move_case,
        holds(abs(dx(T)) > limit.translate_max or abs(dy(T)) > limit.translate_max)
        => holds(cmd:transform.move(document(T), sprite(T), scope(T), dx(T), dy(T), before(T)) == Err("transform.translate_out_of_range")))
    & all(K, pxl_non_finite,
        holds(cmd:transform.apply(pxl.fixture_document(), pxl.fixture_sprite(), pxl.fixture_scope(), pxl.fixture_pivot(), [Translate(pxl.non_finite_value(K), 0.0)], Nearest(), pxl.fixture_state())
              == Err("transform.invalid_matrix"))).
evidence := [sampled(gen.TranslateOutOfRange, 1000), sampled(gen.MoveOffset, 1000), exhaustive].
```

#### AC-PXL-231.3 — RotSprite placement

- **Criterion:** For 200 random cels with sides from 1 to 256 and rotations of 45 degrees, the RotSprite output equals the RAS
  `rotate_rotsprite` output of the same region, placed by the rule of `transform/resampling.md` §3.4; zero differing pixels.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(200, "cels_with_side_1_to_256"), ops([Rotate(math.pi / 4.0)]), method(RotSprite())].
golden := ras_rotate_rotsprite_output("resampling.md section 3.4 placement").
tolerance := exact.
expect := [differing_pixels == 0].
```

### REQ-PXL-232 — Pivot handling

- **Statement:** Every op is applied about the payload pivot, and the default pivot is chosen by the boundary as the centre of the
  scope bounds.
- **Priority:** must

#### AC-PXL-232.1 — Pivot is a fixed point of pure scale

- **Criterion:** For `Scale{sx, sy}` about pivot `p` with `p` on the pixel grid, the pivot's centre maps to itself to within 1e-9
  canvas units, for 1,000 random pivots and scales; zero violations beyond that tolerance.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(T, pxl_scale_pivot_case,
        holds(f64.abs(a(transform.matrix([Scale(sx(T), sy(T))], pivot(T))) * pivot_x(pivot(T)) + c(transform.matrix([Scale(sx(T), sy(T))], pivot(T))) * pivot_y(pivot(T)) + e(transform.matrix([Scale(sx(T), sy(T))], pivot(T))) - pivot_x(pivot(T))) =< 1.0e-9
              and f64.abs(b(transform.matrix([Scale(sx(T), sy(T))], pivot(T))) * pivot_x(pivot(T)) + d(transform.matrix([Scale(sx(T), sy(T))], pivot(T))) * pivot_y(pivot(T)) + f(transform.matrix([Scale(sx(T), sy(T))], pivot(T))) - pivot_y(pivot(T))) =< 1.0e-9)).
evidence := sampled(gen.ScaleAboutGridPivot, 1000).
```

#### AC-PXL-232.3 — Default pivot is the centre of the scope bounds

- **Criterion:** For 1,000 random scopes (single cel, several cels at different origins, and `OpScope::Sprite`) drawn from a fixed seed recorded in the test, the payload that the boundary builds for `cmd:transform.apply` without a user pivot has `pivot` equal to the centre of the scope bounds of §4.1 as defined in §3, bit for bit; for scopes with empty bounds it equals the centre of the mask bounds, or `(W/2, H/2)` without a mask. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl_transform_case,
        holds(( option.is_some(transform.scope_bounds(before(T), document(T), sprite(T), scope(T))) -> transform.default_pivot(before(T), document(T), sprite(T), scope(T)) == Vec2((f64.of_int(x(option.get(transform.scope_bounds(before(T), document(T), sprite(T), scope(T))))) + f64.of_int(x(option.get(transform.scope_bounds(before(T), document(T), sprite(T), scope(T)))) + width(option.get(transform.scope_bounds(before(T), document(T), sprite(T), scope(T)))))) / 2.0, (f64.of_int(y(option.get(transform.scope_bounds(before(T), document(T), sprite(T), scope(T))))) + f64.of_int(y(option.get(transform.scope_bounds(before(T), document(T), sprite(T), scope(T)))) + height(option.get(transform.scope_bounds(before(T), document(T), sprite(T), scope(T)))))) / 2.0)
              ; option.is_some(transform.mask_bounds(before(T), document(T), sprite(T))) -> transform.default_pivot(before(T), document(T), sprite(T), scope(T)) == Vec2((f64.of_int(x(option.get(transform.mask_bounds(before(T), document(T), sprite(T))))) + f64.of_int(x(option.get(transform.mask_bounds(before(T), document(T), sprite(T)))) + width(option.get(transform.mask_bounds(before(T), document(T), sprite(T)))))) / 2.0, (f64.of_int(y(option.get(transform.mask_bounds(before(T), document(T), sprite(T))))) + f64.of_int(y(option.get(transform.mask_bounds(before(T), document(T), sprite(T)))) + height(option.get(transform.mask_bounds(before(T), document(T), sprite(T)))))) / 2.0)
              ; transform.default_pivot(before(T), document(T), sprite(T), scope(T)) == Vec2(f64.of_int(width(size(sprite_of(before(T), document(T), sprite(T))))) / 2.0, f64.of_int(height(size(sprite_of(before(T), document(T), sprite(T))))) / 2.0) ))).
evidence := sampled(gen.TransformScope, 1000, "transform-seed").
```

### REQ-PXL-233 — Flip

- **Statement:** Flip mirrors the region by the exact formula of §5 for the target.
- **Priority:** must

#### AC-PXL-233.1 — Flip twice is identity

- **Criterion:** For 1,000 random cels, masks, axes and targets drawn from a fixed seed recorded in the test, flipping twice on
  the same axis gives the original content and mask bit-identically; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, pxl_flip_case,
        holds(transform.flipped_state(transform.flipped_state(before(F), document(F), sprite(F), scope(F), axis(F), target(F)), document(F), sprite(F), scope(F), axis(F), target(F))
              == before(F))).
evidence := sampled(gen.FlipCase, 1000, "transform-seed").
```

### REQ-PXL-234 — Quarter turns

- **Statement:** Quarter turns are the exact integer mappings of §5.
- **Priority:** must

#### AC-PXL-234.1 — Four quarter turns are identity

- **Criterion:** For 1,000 random cels and masks drawn from a fixed seed recorded in the test, four `Cw90` turns of the mask
  target return the original content and mask bit-identically; `Cw180` twice likewise; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, pxl_quarter_turn_case,
        holds(transform.turned_state(transform.turned_state(transform.turned_state(transform.turned_state(before(Q), document(Q), sprite(Q), scope(Q), Cw90(), Mask()), document(Q), sprite(Q), scope(Q), Cw90(), Mask()), document(Q), sprite(Q), scope(Q), Cw90(), Mask()), document(Q), sprite(Q), scope(Q), Cw90(), Mask()) == before(Q) and transform.turned_state(transform.turned_state(before(Q), document(Q), sprite(Q), scope(Q), Cw180(), Mask()), document(Q), sprite(Q), scope(Q), Cw180(), Mask()) == before(Q))).
evidence := sampled(gen.QuarterTurnCase, 1000, "transform-seed").
```

### REQ-PXL-235 — Resampling methods

- **Statement:** The two methods are `Nearest` (Fast Rotation, any ops) and `RotSprite` (any ops), as
  `resampling.md` and `classic-gaps/resize-rotate.md` §3 define them (ADR-1208).
- **Priority:** must

#### AC-PXL-235.1 — RotSprite accepts every operation list

- **Criterion:** For 1,000 random op lists containing a scale or skew that pass every other check of `cmd:transform.apply`, `RotSprite` returns an `Ok` receipt, and the result equals the general form of `classic-gaps/resize-rotate.md` §3.1; zero refusals by method.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, pxl_transform_case,
        holds(method(T) == RotSprite() and array.any(ops(T), O => transform.is_scale_or_skew(O)))
        => holds(result.is_ok(cmd:transform.apply(document(T), sprite(T), scope(T), pivot(T), ops(T), method(T), before(T))))).
evidence := sampled(gen.RotSpriteScaleOrSkew, 1000).
```

#### AC-PXL-235.2 — RotSprite bounds

- **Criterion:** A `RotSprite` apply or preview whose scope holds more than `ROTSPRITE_MAX_CELS` (4) cels with stored pixels returns err:transform.work_limit_exceeded before any pixel is read; one with a cel whose source region exceeds 256 pixels on a side returns the same code; a scope of exactly 4 cels of 256 × 256 pixels is accepted. Zero exceptions in 100 trials each.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, pxl_transform_case,
        holds(method(T) == RotSprite() and transform.rotsprite_cels(before(T), document(T), sprite(T), scope(T)) > limit.rotsprite_cels_max)
        => holds(cmd:transform.apply(document(T), sprite(T), scope(T), pivot(T), ops(T), method(T), before(T)) == Err("transform.work_limit_exceeded")
                 and qry:transform.preview(document(T), sprite(T), scope(T), pivot(T), ops(T), method(T), before(T)) == Err("transform.work_limit_exceeded")))
    & all(T, pxl_transform_case,
        holds(method(T) == RotSprite() and transform.rotsprite_side(before(T), document(T), sprite(T), scope(T)) > limit.rotsprite_side_max)
        => holds(cmd:transform.apply(document(T), sprite(T), scope(T), pivot(T), ops(T), method(T), before(T)) == Err("transform.work_limit_exceeded")
                 and qry:transform.preview(document(T), sprite(T), scope(T), pivot(T), ops(T), method(T), before(T)) == Err("transform.work_limit_exceeded")))
    & all(T, pxl_transform_case,
        holds(method(T) == RotSprite() and transform.rotsprite_cels(before(T), document(T), sprite(T), scope(T)) == limit.rotsprite_cels_max
              and transform.rotsprite_side(before(T), document(T), sprite(T), scope(T)) == limit.rotsprite_side_max)
        => holds(not_err(cmd:transform.apply(document(T), sprite(T), scope(T), pivot(T), ops(T), method(T), before(T)), "transform.work_limit_exceeded"))).
evidence := [sampled(gen.RotSpriteOverCels, 100), sampled(gen.RotSpriteOverSide, 100), sampled(gen.RotSpriteAtLimits, 100)].
```

#### AC-PXL-235.3 — RotSprite runs inline within its budget

- **Criterion:** The largest admitted RotSprite workload (4 cels of 256 × 256 pixels, rotation 45 degrees, RGBA) completes inside one `transition` with p95 ≤ 2,000 ms on HW-A, the verdict using the median of three runs (ADR-1052); no `Effect::Job` is emitted by the command.
- **Verification:** perf-regression
- **Class:** approximate (2,000 ms)

```test
kind := perf_regression.
workload := "WL-ROT-MAX".
hardware := "HW-A".
percentile := 95.
threshold := 2000.
runs := 3.
```

#### AC-PXL-235.4 — RotSprite with a fractional translation

- **Criterion:** For 500 random cels and ops `[Rotate{θ}, Translate{dx, dy}]` with fractional `dx`, `dy`, the RAS output is the same buffer as for `[Rotate{θ}]` alone, and its box origin is `(⌊c′x − W′/2⌋, ⌊c′y − H′/2⌋)` of `resampling.md` §3.4 with `c′` computed from the full matrix, so a fractional translation is rounded toward minus infinity by that floor. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl_rotate_translate_case,
        holds(ras.rotate_rotsprite_buffer(before(T), document(T), sprite(T), scope(T), [Rotate(theta(T)), Translate(tx(T), ty(T))])
              == ras.rotate_rotsprite_buffer(before(T), document(T), sprite(T), scope(T), [Rotate(theta(T))])
              and transform.rotsprite_box_origin(before(T), document(T), sprite(T), scope(T), [Rotate(theta(T)), Translate(tx(T), ty(T))])
                  == transform.rotsprite_box_origin_floor(before(T), document(T), sprite(T), scope(T), [Rotate(theta(T)), Translate(tx(T), ty(T))]))).
evidence := sampled(gen.RotateFractionalTranslate, 500).
```

### REQ-PXL-236 — Preview equals apply

- **Statement:** `qry:transform.preview` reports exactly the bounds and changed-pixel count that the matching command produces.
- **Priority:** must

#### AC-PXL-236.1 — Preview agrees with apply

- **Criterion:** For 1,000 random transforms, the preview's `dest_bounds`, `mask_bounds` and `changed_pixels` equal the receipt
  of the apply on the same state; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl_transform_case,
        holds(dest_bounds(qry:transform.preview(document(T), sprite(T), scope(T), pivot(T), ops(T), method(T), before(T)))
              == transform.receipt_dest_bounds(transform.scope_receipt(before(T), document(T), sprite(T), scope(T)))
              and mask_bounds(transform.preview_of(before(T), document(T), sprite(T), scope(T), ops(T), pivot(T), method(T)))
                  == transform.receipt_mask_bounds(transform.scope_receipt(before(T), document(T), sprite(T), scope(T)))
              and changed_pixels(transform.preview_of(before(T), document(T), sprite(T), scope(T), ops(T), pivot(T), method(T)))
                  == changed_pixels(transform.scope_receipt(before(T), document(T), sprite(T), scope(T))))).
evidence := sampled(gen.RandomTransform, 1000).
```

### REQ-PXL-237 — The selection follows the content

- **Statement:** A transform, move, flip or quarter turn with a mask transforms the mask with the same map, so that the
  selection still covers the moved content.
- **Priority:** must

#### AC-PXL-237.1 — Mask image equals content image

- **Criterion:** For 1,000 random transforms with a mask drawn from a fixed seed recorded in the test, the new mask equals the
  set of destination pixels whose back-mapped source pixel is in the old mask (§4), restricted to the destination box and the
  canvas; zero differing pixels. For `Nearest` only (for RotSprite the content is not sampled per pixel; `resampling.md` §3.2).
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl_transform_case,
        holds(method(T) == Nearest())
        => holds(array.sort(transform.mask_cells(transform.applied_state(before(T), document(T), sprite(T), scope(T), ops(T), pivot(T), method(T)), document(T), sprite(T)))
                 == array.sort(transform.back_mapped_mask_cells(before(T), document(T), sprite(T), scope(T), ops(T), pivot(T))))).
evidence := sampled(gen.TransformWithMask, 1000, "transform-seed").
```

#### AC-PXL-232.2 — Sprite flip mirrors the mask with the content

- **Criterion:** For 500 random sprites with a non-empty mask, a `FlipTarget::Sprite` flip mirrors the mask with the same map as
  the content (§5); flipping twice restores the mask bit-identically. Zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_sprite_mask_case,
        holds(transform.mask_cells(transform.flipped_state(before(S), document(S), sprite(S), scope(S), axis(S), Sprite()), document(S), sprite(S))
              == transform.mirrored_mask_cells(before(S), document(S), sprite(S), axis(S))
              and transform.mask_cells(transform.flipped_state(transform.flipped_state(before(S), document(S), sprite(S), scope(S), axis(S), Sprite()), document(S), sprite(S), scope(S), axis(S), Sprite()), document(S), sprite(S))
                  == transform.mask_cells(before(S), document(S), sprite(S)))).
evidence := sampled(gen.SpriteWithMask, 500).
```

#### AC-PXL-234.2 — Sprite rotation keeps cel positions

- **Criterion:** For 500 random sprites with two cels at different origins, a `QuarterRotate` with `target = Sprite` and `Cw90`
  gives each cel the origin `(H − oy − h, ox)` and stored size `(h, w)` of §5, and four turns restore every origin and pixel;
  zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_two_cel_sprite_case,
        holds(array.all(transform.scope_cels(transform.turned_state(before(S), document(S), sprite(S), scope(S), Cw90(), Sprite()), document(S), sprite(S), scope(S)),
                Cel => cel_origin(Cel) == transform.cw90_origin(before(S), document(S), sprite(S), cel_id(Cel))
                       and cel_size(Cel) == transform.cw90_size(before(S), document(S), sprite(S), cel_id(Cel)))
              and transform.scope_cels(transform.turned_state(transform.turned_state(transform.turned_state(transform.turned_state(before(S), document(S), sprite(S), scope(S), Cw90(), Sprite()), document(S), sprite(S), scope(S), Cw90(), Sprite()), document(S), sprite(S), scope(S), Cw90(), Sprite()), document(S), sprite(S), scope(S), Cw90(), Sprite()), document(S), sprite(S), scope(S))
                  == transform.scope_cels(before(S), document(S), sprite(S), scope(S)))).
evidence := sampled(gen.TwoCelSprite, 500).
```

## 7. Invariants

#### INV-PXL-204 — Integer transforms are exact

- **Statement:** For a matrix with integer entries and determinant ±1 (translations, flips, quarter turns), the nearest-sampled
  result is a permutation of source values with no interpolation, and `move` equals the apply with `Translate`.
- **Verification:** property

```formal
statement := all(T, pxl_transform_case,
        holds(transform.is_integer_unimodular(transform.matrix(ops(T), pivot(T))) and method(T) == Nearest())
        => holds(array.sort(transform.scope_values(transform.applied_state(before(T), document(T), sprite(T), scope(T), ops(T), pivot(T), method(T)), document(T), sprite(T), scope(T)))
                 == array.sort(transform.scope_values(before(T), document(T), sprite(T), scope(T))))
        & holds(transform.moved_state(before(T), document(T), sprite(T), scope(T), dx(T), dy(T))
                == transform.applied_state(before(T), document(T), sprite(T), scope(T), [Translate(f64.of_int(dx(T)), f64.of_int(dy(T)))], pivot(T), Nearest()))).
evidence := universal.
```

#### INV-PXL-205 — Preview and apply agree

- **Statement:** `qry:transform.preview` and `cmd:transform.apply` compute the destination box and changed pixels by the same
  function.
- **Verification:** property

```formal
statement := all(T, pxl_transform_case,
        holds(dest_bounds(transform.preview_of(before(T), document(T), sprite(T), scope(T), ops(T), pivot(T), method(T)))
              == transform.receipt_dest_bounds(transform.scope_receipt(before(T), document(T), sprite(T), scope(T)))
              and changed_pixels(transform.preview_of(before(T), document(T), sprite(T), scope(T), ops(T), pivot(T), method(T)))
                  == changed_pixels(transform.scope_receipt(before(T), document(T), sprite(T), scope(T))))).
evidence := universal.
```

## 8. Testing requirements

### TEST-PXL-214 — Verification of AC-PXL-230.1, AC-PXL-230.2, INV-PXL-204

- **Verifies:** AC-PXL-230.1, AC-PXL-230.2, INV-PXL-204
- **Method:** property translation comparison over seeded random cels in all colour modes (AC-PXL-230.1), and the source-clearing
  unit test (AC-PXL-230.2).

### TEST-PXL-215 — Verification of AC-PXL-231.1, AC-PXL-231.2, AC-PXL-231.3, AC-PXL-231.4, AC-PXL-231.5, AC-PXL-232.1, AC-PXL-232.3

- **Verifies:** AC-PXL-231.1, AC-PXL-231.2, AC-PXL-231.3, AC-PXL-231.4, AC-PXL-231.5, AC-PXL-232.1, AC-PXL-232.3
- **Method:** golden-image comparison of the nearest method against the §4 reference, the exact identity of AC-PXL-231.2, and
  the RotSprite placement of AC-PXL-231.3.

### TEST-PXL-216 — Verification of AC-PXL-232.2, AC-PXL-233.1, AC-PXL-234.1, AC-PXL-234.2, AC-PXL-237.1

- **Verifies:** AC-PXL-232.2, AC-PXL-233.1, AC-PXL-234.1, AC-PXL-234.2, AC-PXL-237.1
- **Method:** property tests of flip and quarter-turn involutions, sprite flip of the mask, and sprite-rotation origins; property
  mask-follows-content check.

### TEST-PXL-217 — Verification of AC-PXL-235.1, AC-PXL-235.2, AC-PXL-235.4, AC-PXL-236.1, INV-PXL-205

- **Verifies:** AC-PXL-235.1, AC-PXL-235.2, AC-PXL-235.4, AC-PXL-236.1, INV-PXL-205
- **Method:** unit test of the method rule and of the RotSprite bounds; property test of the fractional translation and of preview against apply.

### TEST-PXL-228 — Verification of AC-PXL-235.3

- **Verifies:** AC-PXL-235.3
- **Method:** perf-regression run on HW-A with the reference harness (ADR-1059, once per stack); median of three runs (ADR-1052).

## 9. Edge cases

| Case | Result |
|---|---|
| Empty scope (no cel content, no mask) | Receipt with `draw.changed_pixels = 0`; history entry with no change |
| Destination box larger than the canvas | Clipped at the canvas edge; content outside is dropped |
| Ops that map all content outside the canvas | Not an error. The source is cleared (§4.2 step 1) and nothing is written, so `changed_pixels` equals the number of non-transparent stored pixels of the scope cels |
| Scope with a cel whose origin is away from `(0, 0)` | The cel region is mapped in canvas coordinates (§4.1); the origin is added once |
| Mask target flip with no mask and empty scope bounds | Nothing changes; `changed_pixels = 0` |
| `Scale{sx: -1, sy: 1}` about a pivot | Horizontal mirror about the pivot line |
| Quarter turn of a one-pixel mask | Same mask (the region is 1 × 1) |
| `RotSprite` with `Rotate{0}` only | Identity on the grid; equal to `Nearest` |
| `Cels` scope naming a derived cel of a bound sprite | `err:transform.derived_layer`; nothing changes |

## 10. Errors

Codes are in `../selection/errors.md`.

## Generated cases of the criteria

The record types below are the cases that the generators of this file's criteria produce. They are verification inputs, not part of the product model; a criterion draws the parts of a case with the accessors named here.

### type:PxlMoveCase

- **Owner:** PXL

One move of the scope content by integer offsets.

```rust
pub struct PxlMoveCase {
    pub before: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub scope: OpScope,
    pub dx: i32,
    pub dy: i32,
}
```

### type:PxlOpaqueMoveCase

- **Owner:** PXL

A move of a sprite that holds one opaque pixel `value` at `(px, py)`.

```rust
pub struct PxlOpaqueMoveCase {
    pub before: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub scope: OpScope,
    pub dx: i32,
    pub dy: i32,
    pub px: i32,
    pub py: i32,
    pub value: PixelValue,
}
```

### type:PxlTransformCase

- **Owner:** PXL

One free transform applied to a state.

```rust
pub struct PxlTransformCase {
    pub before: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub scope: OpScope,
    pub pivot: Vec2,
    pub ops: Vec<TransformOp>,
    pub method: ResampleMethod,
    pub dx: i32,                // the offsets of the equivalent `cmd:transform.move`
    pub dy: i32,
}
```

### type:PxlTranslateCase

- **Owner:** PXL

A free transform made of one `Translate` with a real offset.

```rust
pub struct PxlTranslateCase {
    pub before: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub scope: OpScope,
    pub pivot: Vec2,
    pub tx: f64,
    pub ty: f64,
}
```

### type:PxlNonFinite

- **Owner:** PXL

A non-finite `f64`: a `NaN`, positive infinity or negative infinity.

```rust
pub enum PxlNonFinite { NotANumber, PositiveInfinity, NegativeInfinity }
```

### type:PxlScalePivotCase

- **Owner:** PXL

A scale about a pivot.

```rust
pub struct PxlScalePivotCase {
    pub sx: f64,
    pub sy: f64,
    pub pivot: Vec2,
}
```

### type:PxlFlipCase

- **Owner:** PXL

One flip of the scope content.

```rust
pub struct PxlFlipCase {
    pub before: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub scope: OpScope,
    pub axis: FlipAxis,
    pub target: FlipTarget,
}
```

### type:PxlQuarterTurnCase

- **Owner:** PXL

A state on which quarter turns are applied.

```rust
pub struct PxlQuarterTurnCase {
    pub before: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub scope: OpScope,
}
```

### type:PxlRotateTranslateCase

- **Owner:** PXL

A RotSprite rotation by `theta` followed by a fractional translation.

```rust
pub struct PxlRotateTranslateCase {
    pub before: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub scope: OpScope,
    pub theta: f64,
    pub tx: f64,
    pub ty: f64,
}
```

### type:PxlSpriteMaskCase

- **Owner:** PXL

A sprite with a mask that is flipped over the whole sprite.

```rust
pub struct PxlSpriteMaskCase {
    pub before: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub scope: OpScope,
    pub axis: FlipAxis,
}
```

### type:PxlTwoCelSpriteCase

- **Owner:** PXL

A sprite with two cels of different sizes and origins that is turned.

```rust
pub struct PxlTwoCelSpriteCase {
    pub before: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub scope: OpScope,
}
```

