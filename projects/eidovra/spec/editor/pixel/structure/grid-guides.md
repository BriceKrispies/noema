# Grid, pixel grid, guides and snapping data

Owner: PXL (part C). Defines `cmd:grid.*`, `cmd:guide.*`, `qry:grid.*`, `qry:guide.*` and the snapping rule as a pure
query. The types `Grid`, `GridCell` and `Guide` are in `types.md` §9. Drawing the grid and the pointer behaviour are UI
(`ui:panel.viewport`, `ui:tool.*`); this file fixes the data and the arithmetic they use.

Sources: the pixel editor documentation pages for the grid and the guides were not readable on 2026-12-07; the
grid settings and snap behaviour below are decisions (ADR-0465 for names and tolerance; the arithmetic is fully stated here).
The pixel editor Timeline page mentions the Configure Timeline button only (`https://www.pixel-editor.org/docs/timeline/`).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.grid_cell_max` | `65535` | pixels | `REQ-PXL-510` |
| `limit.grid_origin_abs_max` | `65536` | pixels | `REQ-PXL-510` |
| `limit.guide_count_max` | `1024` | guides | `REQ-PXL-511` |
| `limit.guide_position_abs_max` | `65536` | pixels | `REQ-PXL-511` |

The accessors of the decision tables are the maps of the sprite value (`types.md` section 3): `guides(S)` is its guide map and `sprite_of(State, Document, Sprite)`
is the sprite value. The snap query (section 4) has no decision table over floats: the grammar of mechanical-forms.md has no float literal, so the arithmetic of
section 4.1 is stated in prose only.

## 1. Grid

### 1.1 Model

- The sprite has exactly one `Grid` (`types.md` §9). It is document state: saved with the sprite and undoable.
- The **pixel grid** is the grid with cell `1 x 1` and origin `(0, 0)`. It is not a separate object: a grid of cell 1 is drawn as the pixel grid. The viewport
  draws it only at zoom levels the UI sets (UI-owned).
- The **tile grid** of a tilemap layer is its tileset's tile size (`tilemaps/tilemap-edit.md` §1.2), whatever the sprite grid is. The sprite grid is an input only to `cmd:layer.convert_to_tilemap` (`tilemaps/index.md` §3), and changing the grid later does not change any tilemap.

### 1.2 Default

`origin = (0, 0)`, `cell = 16 x 16`, `colour = #0096E8` opaque (decision, ADR-0465), `visible = true`, `snap = false` (owner decision 2026-12-12, WG-6836-g-3: the pixel editor's default is off; ADR-1261).

```noema grid.default
def grid.default :: grid.
grid.default := Grid(Position(0, 0), GridCell(16, 16), Rgba8(0, 150, 232, 255), true, false).
```

### type:GridCommand — Payload enum of the `grid` namespace

- **Owner:** PXL

One variant per `cmd:grid.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum GridCommand {
    Set { document: Id<Document>, sprite: Id<Sprite>, origin: Option<Position>, cell: Option<GridCell>, colour: Option<Rgba8>, visible: Option<bool>, snap: Option<bool> },
    Reset { document: Id<Document>, sprite: Id<Sprite> },
}
```

### cmd:grid.set — Set the grid

- **Satisfies:** REQ-PXL-510
- **Gating:** REQ-PXL-404, REQ-PXL-497, REQ-PXL-510
- **Effects:** none
- **Limits:** limit.grid_cell_max, limit.grid_origin_abs_max
- **Payload:** `GridSet { document: Id<Document>, sprite: Id<Sprite>, origin: Option<Position>, cell: Option<GridCell>, colour: Option<Rgba8>, visible: Option<bool>, snap: Option<bool> }`.
- **Result:** `GridReceipt { grid: Grid }` (type §3).
- **Errors:** err:document.not_found, err:sprite.not_found, err:grid.invalid_cell, err:grid.invalid_origin
- **Undo:** Undoable as one entry: restores the previous grid.
- **Surfaces:** UI: `ui:menu.view.grid_settings` (grid settings dialog), `ui:panel.properties` of the sprite grid; MCP `grid_set`; CLI `eidovra grid set`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `grid.cell_out(Cell, limit.grid_cell_max)` | `err:grid.invalid_cell` | `REQ-PXL-510`, `REQ-PXL-404` |
| 4 | `grid.origin_out(Origin, limit.grid_origin_abs_max)` | `err:grid.invalid_origin` | `REQ-PXL-510`, `REQ-PXL-404` |
| 5 | `true` | `ok(grid.set_state(State, Document, Sprite, Origin, Cell, Colour, Visible, Snap), GridReceipt(grid.set_result(State, Document, Sprite, Origin, Cell, Colour, Visible, Snap)), [])` | `REQ-PXL-510`, `AC-PXL-510.1` |

The rows follow the `Errors` line with `err:document.not_found` first. `grid.cell_out` and `grid.origin_out` are false for an absent (`None`) field, and
each is true when a present value is outside the range of section 7 (a cell of `1..=65535` in each dimension, an origin of `-65536..=65536` in each).

### cmd:grid.reset — Restore the default grid

- **Satisfies:** REQ-PXL-510
- **Gating:** REQ-PXL-497, REQ-PXL-510
- **Effects:** none
- **Limits:** none
- **Payload:** `GridReset { document: Id<Document>, sprite: Id<Sprite> }`.
- **Result:** `GridReceipt`.
- **Errors:** err:document.not_found, err:sprite.not_found
- **Undo:** Undoable as one entry.
- **Surfaces:** UI: `ui:menu.view.grid_reset`; MCP `grid_reset`; CLI `eidovra grid reset`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `true` | `ok(grid.reset_state(State, Document, Sprite), GridReceipt(grid.default()), [])` | `REQ-PXL-510`, `AC-PXL-510.1` |

The rows follow the `Errors` line with `err:document.not_found` first. `grid.default()` is the grid of section 1.2.

### type:GridQuery — Payload enum of the `grid` namespace

- **Owner:** PXL

One variant per `qry:grid.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum GridQuery {
    Get { sprite: Id<Sprite> },
    Snap { sprite: Id<Sprite>, point: (f64, f64) },
}
```

### qry:grid.get — Read the grid

- **Satisfies:** REQ-PXL-510
- **Gating:** REQ-PXL-510
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite> }`.
- **Result:** `Grid`.
- **Errors:** err:sprite.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 2 | `true` | `ok(grid.of_sprite(State, Sprite))` | `REQ-PXL-510`, `AC-PXL-510.1` |

The sprite has exactly one grid, so the result is that grid, unchanged.

## 2. Guides

### type:GuideCommand — Payload enum of the `guide` namespace

- **Owner:** PXL

One variant per `cmd:guide.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum GuideCommand {
    Create { document: Id<Document>, sprite: Id<Sprite>, orientation: Orientation, position: i32 },
    Move { document: Id<Document>, sprite: Id<Sprite>, guide: Id<Guide>, position: i32 },
    Delete { document: Id<Document>, sprite: Id<Sprite>, guide: Id<Guide> },
    Clear { document: Id<Document>, sprite: Id<Sprite> },
}
```

### cmd:guide.create — Create a guide

- **Satisfies:** REQ-PXL-511
- **Gating:** REQ-PXL-401, REQ-PXL-404, REQ-PXL-497, REQ-PXL-511
- **Effects:** none
- **Limits:** limit.guide_count_max, limit.guide_position_abs_max, limit.id_counter_max
- **Payload:** `GuideCreate { document: Id<Document>, sprite: Id<Sprite>, orientation: Orientation, position: i32 }`.
- **Result:** `GuideReceipt` (type §3): `guide` is the new id, or the existing id with `created = false` when the line already exists (§2.1).
- **Errors:** err:document.not_found, err:sprite.not_found, err:guide.invalid_position, err:guide.limit_exceeded, err:validate.id_exhausted
- **Undo:** Undoable as one entry: removes the guide.
- **Surfaces:** UI: drag from the ruler in `ui:panel.viewport`; `ui:menu.view.guides` (via the form, panel or submenu it opens); MCP `guide_create`; CLI `eidovra guide create`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `guide.position_out(Position, limit.guide_position_abs_max)` | `err:guide.invalid_position` | `REQ-PXL-404`, `REQ-PXL-511` |
| 4 | `guide.line_exists(State, Document, Sprite, Orientation, Position)` | `ok(State, GuideReceipt(Some(guide.line_id(State, Document, Sprite, Orientation, Position)), false), [])` | `REQ-PXL-511`, `AC-PXL-511.1` |
| 5 | `sprite.guide_count(State, Document, Sprite) >= limit.guide_count_max` | `err:guide.limit_exceeded` | `REQ-PXL-511`, `AC-PXL-511.1` |
| 6 | `guide.create_ids_exhausted(State, Replica, Document, Sprite, limit.id_counter_max)` | `err:validate.id_exhausted` | `REQ-PXL-401` |
| 7 | `true` | `ok(guide.created_state(State, Replica, Document, Sprite, Orientation, Position), GuideReceipt(Some(guide.new_id(State, Replica, Document, Sprite)), true), [])` | `REQ-PXL-511`, `AC-PXL-511.1` |

The rows follow the `Errors` line with `err:document.not_found` first. Row 4 comes before the limit row, because a line that already exists returns its id
and adds no guide, so it cannot exceed the limit (section 2.1). It changes nothing and emits no effect.

### cmd:guide.move — Move a guide

- **Satisfies:** REQ-PXL-511
- **Gating:** REQ-PXL-404, REQ-PXL-497, REQ-PXL-511
- **Effects:** none
- **Limits:** limit.guide_position_abs_max
- **Payload:** `GuideMove { document: Id<Document>, sprite: Id<Sprite>, guide: Id<Guide>, position: i32 }`.
- **Result:** `GuideReceipt`.
- **Errors:** err:document.not_found, err:sprite.not_found, err:guide.not_found, err:guide.invalid_position, err:guide.position_taken
- **Undo:** Undoable as one entry.
- **Surfaces:** UI: drag of a guide in `ui:panel.viewport`; MCP `guide_move`; CLI `eidovra guide move`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `\+ guide.exists(State, Document, Sprite, Guide)` | `err:guide.not_found` | `REQ-PXL-511` |
| 4 | `guide.position_out(Position, limit.guide_position_abs_max)` | `err:guide.invalid_position` | `REQ-PXL-404`, `REQ-PXL-511` |
| 5 | `guide.position_of(State, Document, Sprite, Guide) == Position` | `ok(State, GuideReceipt(Some(Guide), false), [])` | `REQ-PXL-511`, `AC-PXL-511.2` |
| 6 | `guide.position_taken_by_other(State, Document, Sprite, Guide, Position)` | `err:guide.position_taken` | `REQ-PXL-511`, `AC-PXL-511.2` |
| 7 | `true` | `ok(guide.moved_state(State, Document, Sprite, Guide, Position), GuideReceipt(Some(Guide), false), [])` | `REQ-PXL-511`, `AC-PXL-511.2` |

The rows follow the `Errors` line with `err:document.not_found` first. Row 5 is the no-op of the Semantics paragraph (a move to the current position changes
nothing and emits no effect). `guide.position_taken_by_other` looks only at the other guides of the same orientation, so it is false for the guide itself.

```noema guide.rules
def guide.position_out :: i32 -> i32 -> bool.
guide.position_out(P, Max) := P < 0 - Max or P > Max.

def guide.on_line :: orientation -> i32 -> guide -> bool.
guide.on_line(O, P, G) := orientation(G) == O and position(G) == P.

def guide.line_exists :: app_state -> id(document) -> id(sprite) -> orientation -> i32 -> bool.
guide.line_exists(S, D, Sp, O, P) := array.any(guide.on_line(O, P), map.values(guides(sprite_of(S, D, Sp)))).

def guide.taken_by :: guide -> i32 -> guide -> bool.
guide.taken_by(Own, P, G) := id(G) \== id(Own) and orientation(G) == orientation(Own) and position(G) == P.

def guide.position_taken_by_other :: app_state -> id(document) -> id(sprite) -> id(guide) -> i32 -> bool.
guide.position_taken_by_other(S, D, Sp, Gid, P) := array.any(guide.taken_by(map.get(guides(sprite_of(S, D, Sp)), Gid), P), map.values(guides(sprite_of(S, D, Sp)))).
```

**Semantics.** A move to the guide's current position is a no-op. A move onto a position of another guide with the same orientation is refused with
`err:guide.position_taken` and changes nothing: the move never merges guides, so no guide id is ever dropped by a move (decision of this file).

### cmd:guide.delete — Delete a guide

- **Satisfies:** REQ-PXL-511
- **Gating:** REQ-PXL-497, REQ-PXL-511
- **Effects:** none
- **Limits:** none
- **Payload:** `GuideDelete { document: Id<Document>, sprite: Id<Sprite>, guide: Id<Guide> }`.
- **Result:** `GuideReceipt`.
- **Errors:** err:document.not_found, err:sprite.not_found, err:guide.not_found
- **Undo:** Undoable as one entry: restores the guide with its id.
- **Surfaces:** UI: drag a guide off the canvas, `ui:menu.view.guides` (via the form, panel or submenu it opens); MCP `guide_delete`; CLI `eidovra guide delete`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `\+ guide.exists(State, Document, Sprite, Guide)` | `err:guide.not_found` | `REQ-PXL-511` |
| 4 | `true` | `ok(guide.removed_state(State, Document, Sprite, Guide), GuideReceipt(Some(Guide), false), [])` | `REQ-PXL-511` |

The rows follow the `Errors` line with `err:document.not_found` first.

### cmd:guide.clear — Delete every guide

- **Satisfies:** REQ-PXL-511
- **Gating:** REQ-PXL-497, REQ-PXL-511
- **Effects:** none
- **Limits:** none
- **Payload:** `GuideClear { document: Id<Document>, sprite: Id<Sprite> }`.
- **Result:** `GuideReceipt` with `guide` absent.
- **Errors:** err:document.not_found, err:sprite.not_found
- **Undo:** Undoable as one entry: restores every guide with its id.
- **Surfaces:** UI: `ui:menu.view.clear_guides`; MCP `guide_clear`; CLI `eidovra guide clear`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `true` | `ok(guide.cleared_state(State, Document, Sprite), GuideReceipt(None(), false), [])` | `REQ-PXL-511` |

The rows follow the `Errors` line with `err:document.not_found` first. The receipt has no guide, as the type comment of section 3 says for `guide.clear`.

### type:GuideQuery — Payload enum of the `guide` namespace

- **Owner:** PXL

One variant per `qry:guide.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum GuideQuery {
    List { sprite: Id<Sprite> },
}
```

### qry:guide.list — List guides

- **Satisfies:** REQ-PXL-511
- **Gating:** REQ-PXL-511
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite> }`.
- **Result:** `Vector<Guide>` sorted by orientation (horizontal first), then position, then id.
- **Errors:** err:sprite.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 2 | `true` | `ok(guide.sorted_list(State, Sprite))` | `REQ-PXL-511` |

`guide.sorted_list` is the guide list in the order of the Result line.

### 2.1 Guide rules

- A guide position is an `i32` in `-65536..=65536`; a guide off the canvas is kept (it is a value, not a drawing).
- Guides are not cels and are not exported. They are not affected by frame or layer commands.
- Guides are unique per orientation and position (decision: two guides at one position are one line). Creating a guide at an existing
  orientation and position returns the existing guide's id with `GuideReceipt.created = false` and changes nothing.
- Guide limit: 1024 per sprite (`err:guide.limit_exceeded`).
- Canvas placement: `cmd:sprite.resize_canvas` adds the canvas offset to the grid origin and to the position of every guide on its orientation's axis, and
  keeps every guide (`sprite.md` §1, AC-PXL-496.2).

## 3. Types

### type:GridReceipt

- **Owner:** PXL

```rust
pub struct GridReceipt { pub grid: Grid }
```

### type:GuideReceipt

- **Owner:** PXL

```rust
pub struct GuideReceipt {
    pub guide: Option<Id<Guide>>,     // None for guide.clear
    pub created: bool,                // true only when guide.create added a new line
}
```

## 4. Snapping

### 4.1 Arithmetic

Snapping is a pure function of the point, the grid, the guides and a tolerance. It is exposed as `qry:grid.snap`.

Input: point `p = (px, py)` in canvas coordinates (`f64`, finite); grid `g` (origin `o`, cell `(cw, ch)`, `snap`); guides `G`; tolerance
`t = 2.0` canvas pixels (decision, ADR-0465).

1. **Guides first.** For each axis, the guide nearest to the point's coordinate on that axis is taken among guides of the matching orientation
   whose distance is `<= t`; ties go to the lower position, then the lower id. If one is found on an axis, that coordinate becomes the guide position.
2. **Grid second.** On an axis not snapped by a guide, if `g.snap` is true, the coordinate becomes `o + round_half_even((c - o) / cell) * cell`, with
   `round_half_even` from `contracts.md` §10.7 and the division in `f64`.
3. Output: the snapped point and, per axis, which rule applied (`SnapRule`, §4.2).

Snapping is pointer interaction arithmetic before any raster stage, so it is outside the integer pixel pipeline of ADR-0016; its only output that reaches
a pixel is the integer cel or grid position that a command then stores (`cmd:cel.move`, `cmd:grid.set`), and the rounding is `round_half_even` (`contracts.md` §10.7).

Example: origin `(0, 0)`, cell `16`, point `x = 23.0`: `23/16 = 1.4375`, rounds to 1, snapped `x = 16.0`. With a guide at `x = 22` and `t = 2`,
the guide wins: `x = 22.0`.

### qry:grid.snap — Snap a point

- **Satisfies:** REQ-PXL-512
- **Gating:** REQ-PXL-512
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite>, point: (f64, f64) }`.
- **Result:** `SnapResult` (§4.2).
- **Errors:** err:sprite.not_found, err:grid.invalid_point

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 2 | `\+ finite(Point)` | `err:grid.invalid_point` | `REQ-PXL-512` |
| 3 | `true` | `ok(grid.snap_point(State, Sprite, Point))` | `REQ-PXL-512`, `AC-PXL-512.1` |

`finite(Point)` holds when both coordinates are finite (`contracts.md` section 10.4). `grid.snap_point` is the function of section 4.1, which is pure
in the point, the grid, the guides and the tolerance.

### 4.2 Types of the snap query

### type:SnapResult

- **Owner:** PXL

```rust
pub struct SnapResult {
    pub point: (f64, f64),            // the snapped point, finite (contracts §10.4)
    pub x_rule: SnapRule,
    pub y_rule: SnapRule,
}
```

### type:SnapRule

- **Owner:** PXL

```rust
pub enum SnapRule {
    None,                 // the axis was not snapped (grid off or no guide in tolerance)
    Grid,                 // snapped to the grid (step 2 of §4.1)
    Guide(Id<Guide>),     // snapped to the guide (step 1 of §4.1)
}
```

## 5. Requirements

### REQ-PXL-510 — The grid is one document value with a default

- **Statement:** A sprite has exactly one grid with the defaults of §1.2; setting or resetting it is undoable.
- **Priority:** must

#### AC-PXL-510.1 — Defaults and grid undo

- **Criterion:** A new sprite's `qry:grid.get` equals the default of §1.2; for 300 random settings, set followed by undo restores the previous grid by `PartialEq`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_new_sprite_case,
        holds(qry:grid.get(sprite(sprite.created_receipt(state(C), replica(C), background(C))), sprite.created_state(state(C), replica(C), document(C), name(C), size(C), colour_mode(C), pixel_ratio(C), background(C))) == Ok(grid.default())))
    & all(G, pxl_grid_setting_case,
        holds(grid(sprite_of(history.undone_state(grid.set_state(state(G), document(G), sprite(G), origin(G), cell(G), colour(G), visible(G), snap(G)), actor(G), document(G)), document(G), sprite(G)))
              == grid(sprite_of(state(G), document(G), sprite(G))))).
evidence := [universal, sampled(gen.GridSetting, 300)].
```

### REQ-PXL-511 — Guides are unique per orientation and position

- **Statement:** A sprite holds at most one guide per orientation and position, and at most 1024 guides.
- **Priority:** must

#### AC-PXL-511.1 — Uniqueness and limit

- **Criterion:** Creating a guide at an existing orientation and position returns the existing id with `created = false`; the 1025th distinct guide returns `err:guide.limit_exceeded`; checked for 500 random sequences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_guide_sequence_case,
        (holds(guide.line_exists(state(S), document(S), sprite(S), orientation(S), position(S)))
         => holds(case(cmd:guide.create(document(S), sprite(S), orientation(S), position(S), replica(S), state(S)), [Ok(R) => fst(R) == state(S) and snd(R) == [], Err(_) => false])))
        & (holds(sprite.guide_count(state(S), document(S), sprite(S)) == limit.guide_count_max
                 and (\+ guide.line_exists(state(S), document(S), sprite(S), orientation(S), position(S)))
                 and (\+ guide.position_out(position(S), limit.guide_position_abs_max)))
           => holds(cmd:guide.create(document(S), sprite(S), orientation(S), position(S), replica(S), state(S)) == Err("guide.limit_exceeded")))).
evidence := sampled(gen.GuideSequence, 500).
```

#### AC-PXL-511.2 — Moves keep the orientation and position pairs unique

- **Criterion:** For 500 random sequences of creates, moves and deletes, the pairs (orientation, position) of the guide list are unique after every command; a move onto
  another guide's pair returns `err:guide.position_taken` and changes nothing; a move to the guide's own position changes nothing (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_guide_mutation_sequence_case,
        holds(array.all(guide.states_after(state(S), commands(S)), St => \+ array.has_repeat(array.map(map.values(guides(sprite_of(St, document(S), sprite(S)))), G => [orientation(G), position(G)]))))
        & (holds(map.has(guides(sprite_of(state(S), document(S), sprite(S))), guide(S))
                 and (\+ guide.position_out(position(S), limit.guide_position_abs_max))
                 and guide.position_taken_by_other(state(S), document(S), sprite(S), guide(S), position(S)))
           => holds(cmd:guide.move(document(S), sprite(S), guide(S), position(S), state(S)) == Err("guide.position_taken")))
        & (holds(map.has(guides(sprite_of(state(S), document(S), sprite(S))), guide(S))
                 and (\+ guide.position_out(position(S), limit.guide_position_abs_max))
                 and guide.position_of(state(S), document(S), sprite(S), guide(S)) == position(S))
           => holds(case(cmd:guide.move(document(S), sprite(S), guide(S), position(S), state(S)), [Ok(R) => fst(R) == state(S) and snd(R) == [], Err(_) => false])))).
evidence := sampled(gen.GuideMutationSequence, 500).
```

### REQ-PXL-512 — Snapping is a pure function with a fixed priority

- **Statement:** Snapping applies guides before the grid, the tie rules of §4.1, and no other rule.
- **Priority:** must

#### AC-PXL-512.1 — Snap equals the reference function

- **Criterion:** For 10,000 random points, grids and guide sets, `qry:grid.snap` equals the reference function of §4.1 with zero tolerance, and calling it twice returns equal results.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pxl_snap_case,
        holds(qry:grid.snap(sprite(P), point(P), state(P))
              == Ok(grid.snap_reference(grid(sprite_of(state(P), document(P), sprite(P))), guides(sprite_of(state(P), document(P), sprite(P))), point(P))))
        & holds(qry:grid.snap(sprite(P), point(P), state(P)) == qry:grid.snap(sprite(P), point(P), pxl.rebuilt_state(state(P))))).
evidence := sampled(gen.SnapCase, 10000).
```

## 6. Tests

### TEST-PXL-510 — Grid defaults and undo
- **Verifies:** AC-PXL-510.1
- **Method:** New sprite check and 300 set-undo cycles.

### TEST-PXL-511 — Guide uniqueness
- **Verifies:** AC-PXL-511.1, AC-PXL-511.2
- **Method:** 500 random create sequences with the limit (AC-PXL-511.1); 500 random create, move and delete sequences checking pair uniqueness (AC-PXL-511.2).

### TEST-PXL-512 — Snap reference
- **Verifies:** AC-PXL-512.1
- **Method:** 10,000 random snap queries against the reference function, including the two worked examples of §4.1 as fixed cases.

## 7. Limits

| Quantity | Limit | Error |
|---|---|---|
| Guides per sprite | 1024 | `err:guide.limit_exceeded` |
| Guide position | -65536..=65536 | `err:guide.invalid_position` |
| Grid cell | 1..=65535 each | `err:grid.invalid_cell` |
| Grid origin | -65536..=65536 each | `err:grid.invalid_origin` |
| Snap tolerance | 2.0 canvas pixels (fixed) | not configurable |
