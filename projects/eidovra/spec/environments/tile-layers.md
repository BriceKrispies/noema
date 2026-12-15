# Scene tile layers: orthogonal, isometric and hexagonal grids

Owner: ENV. Decisions: ADR-1453 (tile layers are scene content with sparse chunks and stored intent), ADR-1454 (grid geometry in exact integer arithmetic).
Extends `model-scene.md`: a scene gains tile layers next to its continuous objects. Sprite-level tilemaps (`editor/pixel-editor/tilemaps/`) stay what they are:
the editing surface of a tileset's tile images inside a sprite. A **tile layer** places those tiles in the world of a scene.
Terrain transitions, rule-based placement and weighted variants are in `tile-rules.md`. Requirements: REQ-ENV-140 to REQ-ENV-146.

## 1. Purpose and terms

- **Tile layer** (`term:tile-layer`): A scene layer that holds a sparse grid of cells on one grid configuration and draws the tiles of one tile kit.
- **Grid configuration** (`term:grid-configuration`): The kind (orthogonal, isometric, hexagonal), cell size and origin that map integer cell coordinates to layer pixels.
- **Cell** (`term:cell`): One integer coordinate `(c, r)` of a tile layer. Its content is empty, a terrain intent, or an explicit tile.
- **Terrain intent** (`term:terrain-intent`): The stored fact "this cell is painted as terrain T". The tile drawn for it is derived by the rules of the tile kit.
- **Explicit tile** (`term:explicit-tile`): A stored tile reference that the rules never change. It is how a manual correction is kept.

A scene may hold several tile layers, each with its own grid configuration. A scene with an orthogonal ground layer, an isometric building layer and a hexagonal
overworld layer is valid; layers do not share cells.

## 2. Grid configurations

### type:GridConfig

- **Owner:** ENV

```rust
pub struct GridConfig {
    pub kind: GridKind,
    /// Cell box size in layer pixels. 4..=512 each. For `Isometric`, both are even. For `Hexagonal`, see the kind.
    pub cell_w: u16,
    pub cell_h: u16,
    /// Layer-pixel position of the centre of cell (0, 0) minus half the cell box, i.e. the top-left of cell (0, 0) for `Orthogonal`.
    pub origin: Vec2i,
}

pub enum GridKind {
    /// Rectangular cells; columns grow east, rows grow south.
    Orthogonal,
    /// Diamond cells of box `cell_w x cell_h` (any ratio; 2:1 is the dimetric default). Cell (c, r): c grows toward south-east, r toward south-west.
    Isometric,
    /// Hexagonal cells in offset coordinates.
    Hexagonal { orientation: HexOrientation, stagger: HexStagger, side: u16 },
}

/// PointyTop: rows are offset horizontally, `stagger_axis = y`. FlatTop: columns are offset vertically, `stagger_axis = x`.
pub enum HexOrientation { PointyTop, FlatTop }
/// Which parity of rows (PointyTop) or columns (FlatTop) is shifted by half a cell.
pub enum HexStagger { Odd, Even }
```

### type:Vec2i

- **Owner:** ENV

```rust
pub struct Vec2i { pub x: i32, pub y: i32 }
```

Layer space is a pixel plane of integers, `+x` east and `+y` south as seen from above for a ground-plane layer (`LayerPlane::Ground`), and `+x` east and `+y` down for a wall-plane layer
(`LayerPlane::Wall`). `LayerPlane::Ground` maps layer pixel `(x, y)` to world `(X, Z) = (x / ppm, y / ppm)` at height `elevation_m`; `Wall` maps it to `(X, Y) = (x / ppm, -y / ppm)` at depth
`Z = elevation_m`, where `ppm` is the effective `pixels_per_metre` (contracts §7.1). Validation of `GridConfig` (`err:tilelayer.grid_invalid`): sizes in range; `Isometric` has
even `cell_w` and `cell_h`; `Hexagonal` has `side` in `1..=cell_h - 1` for `PointyTop` and `1..=cell_w - 1` for `FlatTop`, with `cell_w` even and `cell_h + side` even for `PointyTop`,
`cell_h` even and `cell_w + side` even for `FlatTop`.

### 2.1 Cell to layer pixels

`cell_origin(g, c, r) -> Vec2i` is the top-left of the cell box (all arithmetic in `i64`, exact):

| Kind | `x` | `y` |
|---|---|---|
| Orthogonal | `origin.x + c * cell_w` | `origin.y + r * cell_h` |
| Isometric | `origin.x + (c - r) * cell_w / 2` | `origin.y + (c + r) * cell_h / 2` |
| Hexagonal PointyTop | `origin.x + c * cell_w + shift_r * cell_w / 2` | `origin.y + r * (cell_h + side) / 2` |
| Hexagonal FlatTop | `origin.x + c * (cell_w + side) / 2` | `origin.y + r * cell_h + shift_c * cell_h / 2` |

with `shift_r = 1` if `r mod 2` equals the stagger parity (`Odd` = 1, `Even` = 0) else 0, using the mathematical (non-negative) modulus for negative `r`; `shift_c` likewise with `c mod 2`. The
cell centre is `cell_origin + (cell_w / 2, cell_h / 2)` for every kind (the centre is in half pixels only when a size is odd, which `Orthogonal` allows, so centres are held in doubled
units, `centre2 = 2 * origin + (cell_w, cell_h)`).

### 2.2 Layer pixel to cell

`cell_at(g, p) -> (c, r)` is total over `i32` pixel positions; with `X = p.x - origin.x`, `Y = p.y - origin.y`:

- **Orthogonal:** `(floor_div(X, cell_w), floor_div(Y, cell_h))`.
- **Isometric:** with `D = cell_w * cell_h` and a shift of the origin so that the cell (0, 0) has its diamond centred at `(cell_w / 2, cell_h / 2)`: `X' = X - cell_w / 2`, `Y' = Y - cell_h / 2`,
  `c = floor_div(X' * cell_h + Y' * cell_w + D / 2, D)`, `r = floor_div(Y' * cell_w - X' * cell_h + D / 2, D)`. A point on a shared diamond edge belongs to the cell with the greater `(c, r)` in this
  formula's half-open convention (the `+ D / 2` and `floor_div` give the closed lower, open upper side). `D` is even because both sizes are even.
- **Hexagonal:** the cell whose centre is nearest to `p` by squared Euclidean distance in doubled units among the cells of the 3 x 3 block of the rectangular guess
  (`Orthogonal` formula with the cell pitch of the kind); an exact tie goes to the smaller `(r, c)` in lexicographic order. For regular hexagons this is containment; for other cell sizes it is the
  nearest-centre partition, which is the definition (ADR-1454).

`floor_div` is the floor division of integers (toward negative infinity).

### 2.3 Neighbours

`neighbours(g, c, r, mode) -> Vec<(Direction, (c, r))>` in the fixed order of each table.

| Kind | `mode = Edges` | `mode = Edges and corners` |
|---|---|---|
| Orthogonal | N `(c, r-1)`, E `(c+1, r)`, S `(c, r+1)`, W `(c-1, r)` | N, NE `(c+1, r-1)`, E, SE `(c+1, r+1)`, S, SW `(c-1, r+1)`, W, NW `(c-1, r-1)` |
| Isometric | the screen directions of the diamond: NE `(c, r-1)`, SE `(c+1, r)`, SW `(c, r+1)`, NW `(c-1, r)` | the four above plus N `(c-1, r-1)`, E `(c+1, r-1)`, S `(c+1, r+1)`, W `(c-1, r+1)` (the cells that share a diamond corner), in the order N, NE, E, SE, S, SW, W, NW |
| Hexagonal PointyTop, row shifted (`shift_r = 1`) | E `(c+1, r)`, SE `(c+1, r+1)`, SW `(c, r+1)`, W `(c-1, r)`, NW `(c, r-1)`, NE `(c+1, r-1)` | six only; `Edges and corners` equals `Edges` for hexagons |
| Hexagonal PointyTop, row not shifted | E `(c+1, r)`, SE `(c, r+1)`, SW `(c-1, r+1)`, W `(c-1, r)`, NW `(c-1, r-1)`, NE `(c, r-1)` | as above |
| Hexagonal FlatTop, column shifted (`shift_c = 1`) | N `(c, r-1)`, NE `(c+1, r)`, SE `(c+1, r+1)`, S `(c, r+1)`, SW `(c-1, r+1)`, NW `(c-1, r)` | six only |
| Hexagonal FlatTop, column not shifted | N `(c, r-1)`, NE `(c+1, r-1)`, SE `(c+1, r)`, S `(c, r+1)`, SW `(c-1, r)`, NW `(c-1, r-1)` | six only |

The neighbour relation is symmetric: `b` is the neighbour of `a` in direction `d` if and only if `a` is the neighbour of `b` in the opposite direction.

### 2.4 Vertices of a cell

Terrain matching (`tile-rules.md`) uses the vertices of a cell: 4 for `Orthogonal` and `Isometric` (named by the corner directions NW, NE, SE, SW for orthogonal and N, E, S, W for isometric, in this
order), 6 for `Hexagonal` (the direction between two neighbours, in the order of the neighbour table). A vertex is shared by the cells around it: 4 cells for orthogonal and isometric, 3 for hexagonal. `vertex_cells(g, c, r, k)`
returns the cells that share vertex `k` of cell `(c, r)`, in ascending `(r, c)` order.

## 3. The tile layer value

### type:TileLayer

- **Owner:** ENV

```rust
/// Entity prefix `tly`. Stored in `Scene::tile_layers`; the draw order among tile layers is `Scene::tile_layer_order`.
pub struct TileLayer {
    pub id: Id<TileLayer>,
    pub name: EnvName,
    pub grid: GridConfig,
    pub kit: TileKitRef,                     // tile-rules.md §1; project-scoped reference (R48)
    pub plane: LayerPlane,
    pub elevation_m: f64,                    // finite, |value| <= MAX_HEIGHT_M
    pub band_override: Option<SmolStr>,      // as SceneObject; None assigns the band by depth (depth-render.md §2)
    pub occlusion: TileOcclusion,
    pub render_order: RenderOrder,
    pub visible: bool,
    pub opacity: u8,                         // 255 = opaque; applied by REN at composition (Normal blend); an indexed output requires 255
    pub seed: Seed,                          // explicit data; the variant and chance draws derive from it (tile-rules.md §4)
    pub props: OrdMap<PropKey, PropScalar>,  // custom properties (composition.md §4.5)
    pub chunks: OrdMap<ChunkKey, CellChunk>,
}

pub enum LayerPlane { Ground, Wall }

pub enum TileOcclusion {
    /// The whole layer is one slab in its band; objects are in front of or behind the layer as a whole.
    Flat,
    /// Each cell has its own depth (the projection depth of the cell's base centre), so objects interleave with the layer cell by cell (walls, roofs, iso buildings).
    PerCell,
}

/// The order cells are drawn, as in the tiled map formats. Isometric layers use `RightDown`, which is the painter's order of the diamond grid.
pub enum RenderOrder { RightDown, RightUp, LeftDown, LeftUp }
```

### type:ChunkKey

- **Owner:** ENV

```rust
/// A chunk is a `CHUNK_SIDE x CHUNK_SIDE` block of cells, `CHUNK_SIDE = 16`. `(floor_div(c, 16), floor_div(r, 16))`.
pub struct ChunkKey { pub cx: i16, pub cy: i16 }

/// Dense cells in row-major order, 256 entries; a chunk with only `Empty` cells is not stored (INV-ENV-032).
pub struct CellChunk { pub cells: Box<[Cell; 256]> }

pub enum Cell {
    Empty,
    /// Terrain intent: this cell is painted as terrain `t` (1..=255) of the layer's kit.
    Terrain(TerrainId),
    /// An explicit tile. Never changed by rules, rule edits, kit edits or re-resolution.
    Tile(TileRef),
}

/// As ASE `TileCell`: an index into the kit's tileset and the flip and transpose flags.
pub struct TileRef { pub index: u32, pub flags: TileFlags }
```

### type:TileFlags

- **Owner:** ENV

```rust
/// The flip and transpose bits of an ASE `TileCell` (editor/pixel-editor/structure/types.md), as three booleans.
pub struct TileFlags { pub flip_x: bool, pub flip_y: bool, pub diagonal: bool }
```

Cell coordinates are `i16`-chunked, so `c`, `r` are in `[-32768, 32767]` (`MAX_CELL_COORD`). The stored form of a layer is the sorted chunk map (ADR-0009), each chunk a canonical dense array; the encoded form is run-length compressed
by DATA serialization. Terrain intent plus explicit tiles is the **entire** authoritative content: the resolved tile of a `Terrain` cell is derived and is never stored (ADR-1453), so a change to the kit's rules changes
the drawn tiles of intent cells and never an explicit tile.

### 3.1 Scene fields

`Scene` gains `tile_layers: OrdMap<Id<TileLayer>, TileLayer>` and `tile_layer_order: Vec<Id<TileLayer>>` (a permutation of the keys; lower index draws first among layers of the same band). The limits are in
`limits.md` §8: at most 64 tile layers per scene, 4 194 304 non-empty cells per layer, 16 384 chunks per layer.

### 3.2 Collision and metadata

Collision is derived from the kit's tile metadata (`tile-rules.md` §1): `qry:tilelayer.colliders` returns the world-space shapes of the tiles in a rectangle of cells, transformed by the cell origin and the tile flags. Orthogonal
axis-aligned boxes may be merged (`merge = true`): within each chunk row, runs of adjacent cells with an identical single box shape are merged left to right, then vertically adjacent runs with equal x-extent are merged top to bottom, deterministically.
Tile and cell custom properties are the kit's `TileMeta.props` and the layer's `props`; per-cell properties do not exist (a per-cell fact is an explicit tile of a variant tile with its own `TileMeta`).

## 4. Editing

All edits are whole-value commands on the layer in namespace `tilelayer` (owner ENV). A brush stroke in the UI is one command at pointer release (one undo step).

### type:TileLayerCommand — Payload enum of the `tilelayer` namespace

- **Owner:** ENV

```rust
pub enum TileLayerCommand {
    Create     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, name: EnvName, grid: GridConfig, kit: TileKitRef, plane: LayerPlane, elevation_m: f64, seed: Seed },
    Delete     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, layer: Id<TileLayer> },
    SetProperties { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, layer: Id<TileLayer>, name: EnvName, plane: LayerPlane, elevation_m: f64, band_override: Option<SmolStr>, occlusion: TileOcclusion, render_order: RenderOrder, visible: bool, opacity: u8, seed: Seed },
    SetKit     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, layer: Id<TileLayer>, kit: TileKitRef },
    Reorder    { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, layer: Id<TileLayer>, index: u32 },
    EditCells  { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, layer: Id<TileLayer>, edits: Vec<CellEdit> },
    Fill       { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, layer: Id<TileLayer>, region: FillRegion, value: Cell },
    PinRegion  { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, layer: Id<TileLayer>, rect: CellRect },
    Convert    { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, layer: Id<TileLayer>, grid: GridConfig },
}

/// `value = None` clears the cell. At most `limit.env_cell_edits_max` = 65 536 edits; a coordinate appears at most once.
pub struct CellEdit { pub c: i32, pub r: i32, pub value: Option<Cell> }
pub struct CellRect { pub c0: i32, pub r0: i32, pub c1: i32, pub r1: i32 }   // inclusive, c0 <= c1, r0 <= r1
pub enum FillRegion {
    Rect(CellRect),
    /// Flood from `(c, r)` through neighbours (edges mode) whose current cell equals the cell at the start (same variant and value), within `bound`.
    Flood { c: i32, r: i32, bound: CellRect },
}
```

### cmd:tilelayer.create — Create a tile layer

- **Satisfies:** REQ-ENV-140
- **Payload:** `{ project, document, scene, name, grid, kit, plane, elevation_m, seed }`
- **Result:** `Id<TileLayer>`, an authored id allocated by DATA (prefix `tly`).
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:tilelayer.grid_invalid`, `err:tilelayer.kit_not_found`, `err:tilelayer.kit_grid_mismatch`, `err:scene.name_taken`, `err:scene.limit_exceeded`, `err:validate.invalid_name`, `err:validate.id_exhausted`
- **Undo:** One step removes the layer.
- **Surfaces:** MCP tool `tilelayer_create`; CLI `eidovra tilelayer create`; UI: `ui:panel.scene_tile_layers` "+" button.

The layer is appended to `tile_layer_order`. A kit with a `grid_hint` that differs in kind from `grid.kind` is `err:tilelayer.kit_grid_mismatch`.

### cmd:tilelayer.delete — Delete a tile layer

- **Satisfies:** REQ-ENV-140
- **Payload:** `{ project, document, scene, layer, confirm_lose: u32 }`, where `confirm_lose` is the number of chunks of the layer that the dry run reports for the same state.
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:tilelayer.not_found`, `err:destructive.confirm_mismatch` (details `expected`, `actual`)
- **Undo:** One undo step restores the layer with every chunk.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies always; removes the layer and every chunk of it (its authored cells); the dry run reports the counts by kind (chunks, non-empty cells) and the chunk keys in ascending order. A `confirm_lose` that differs from the dry-run count is refused with `err:destructive.confirm_mismatch` and changes nothing.
- **Surfaces:** MCP tool `tilelayer_delete`; CLI `eidovra tilelayer delete`; UI: `ui:panel.scene_tile_layers` context menu Delete, which shows the dry-run count of chunks before the action is enabled.

### cmd:tilelayer.set_properties — Replace the properties of a layer

- **Satisfies:** REQ-ENV-140
- **Payload:** `{ project, document, scene, layer, name, plane, elevation_m, band_override, occlusion, render_order, visible, opacity, seed }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:tilelayer.not_found`, `err:scene.band_not_found`, `err:scene.name_taken`, `err:validate.invalid_name`, `err:tilelayer.value_invalid`
- **Undo:** One step restores the previous values.
- **Surfaces:** MCP tool `tilelayer_set_properties`; CLI `eidovra tilelayer set-properties`; UI: `ui:panel.scene_tile_layers` properties group.

The whole value is replaced (payload rules of `commands-scene.md`); the grid and kit are changed only by `cmd:tilelayer.convert` and `cmd:tilelayer.set_kit`. A changed `seed` re-draws every variant and chance (derived data only).

### cmd:tilelayer.set_kit — Rebind the tile kit of a layer

- **Satisfies:** REQ-ENV-141
- **Payload:** `{ project, document, scene, layer, kit }`
- **Result:** `TileKitRebind { explicit_tiles_out_of_range: u32, terrains_unknown: u32 }`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:tilelayer.not_found`, `err:tilelayer.kit_not_found`, `err:tilelayer.kit_grid_mismatch`
- **Undo:** One step restores the previous kit.
- **Surfaces:** MCP tool `tilelayer_set_kit`; CLI `eidovra tilelayer set-kit`; UI: `ui:panel.scene_tile_layers` Kit field.

No cell is changed. An explicit tile whose index is absent from the new kit's tileset is kept and counted in `explicit_tiles_out_of_range` (it draws as the kit's missing marker in edit views and exports with a warning); a
`Terrain` intent whose id the new kit does not define is kept, counted in `terrains_unknown`, resolves to `Unresolved`, and is listed by `qry:tilerule.validate`. Nothing is dropped (ADR-1453).

### cmd:tilelayer.reorder — Move a layer in the draw order

- **Satisfies:** REQ-ENV-140
- **Payload:** `{ project, document, scene, layer, index: u32 }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:tilelayer.not_found`, `err:scene.object_index_invalid`
- **Undo:** One step restores the order.
- **Surfaces:** MCP tool `tilelayer_reorder`; CLI `eidovra tilelayer reorder`; UI: drag in `ui:panel.scene_tile_layers`.

### cmd:tilelayer.edit_cells — Write, replace or clear cells

- **Satisfies:** REQ-ENV-141, REQ-ENV-142
- **Payload:** `{ project, document, scene, layer, edits: Vec<CellEdit> }`
- **Result:** `CellEditResult { written: u32, cleared: u32, unchanged: u32, resolved_changed: u32 }`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:tilelayer.not_found`, `err:tilelayer.cell_out_of_range`, `err:tilelayer.duplicate_cell`, `err:tilelayer.value_invalid`, `err:scene.limit_exceeded`
- **Undo:** One step restores every edited cell and removes chunks that the command created.
- **Surfaces:** MCP tool `tilelayer_edit_cells`; CLI `eidovra tilelayer edit-cells`; UI: the tile brush, eraser and stamp tools of `ui:panel.scene_tile_editor` at pointer release.

`Cell::Terrain(t)` requires `t` in the kit's terrains; `Cell::Tile(TileRef)` requires `index` in `0..tileset.tiles.len()` (an index beyond is `err:tilelayer.value_invalid`) and valid flags (`DIAGONAL` only on square tiles). The edits are
applied atomically; an invalid edit rejects the whole command. `resolved_changed` is the number of cells whose derived tile changed (the edited cells and their ring-1 neighbours), a count the UI shows in its status line.

### cmd:tilelayer.fill — Fill a region

- **Satisfies:** REQ-ENV-141
- **Payload:** `{ project, document, scene, layer, region: FillRegion, value: Cell }`
- **Result:** `CellEditResult`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:tilelayer.not_found`, `err:tilelayer.cell_out_of_range`, `err:tilelayer.value_invalid`, `err:scene.limit_exceeded`
- **Undo:** One step restores the previous cells.
- **Surfaces:** MCP tool `tilelayer_fill`; CLI `eidovra tilelayer fill`; UI: the bucket tool of `ui:panel.scene_tile_editor`.

A flood region visits at most `limit.env_cell_edits_max` cells; a larger flood is `err:scene.limit_exceeded`. The visit order is breadth-first in the neighbour order of §2.3 (`Edges`), so the result does not depend on
an iteration order of the implementation.

### cmd:tilelayer.pin_region — Make the resolved tiles of a region explicit

- **Satisfies:** REQ-ENV-142
- **Payload:** `{ project, document, scene, layer, rect: CellRect }`
- **Result:** `u32`, the number of cells converted from `Terrain` to `Tile`.
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:tilelayer.not_found`, `err:tilelayer.cell_out_of_range`, `err:tilelayer.unresolved_cells`
- **Undo:** One step restores the intent cells.
- **Surfaces:** MCP tool `tilelayer_pin_region`; CLI `eidovra tilelayer pin-region`; UI: `ui:panel.scene_tile_editor` "Pin region", the "Bake tiles" entry of the layer context menu.

Each `Terrain` cell of the rectangle becomes the `Tile` it currently resolves to (the explicit bake of the region: the artist can now edit each tile freely and the rules no longer touch them). An unresolved
cell in the region is `err:tilelayer.unresolved_cells` (details `cells`) and nothing is changed.

### cmd:tilelayer.convert — Change the grid configuration of a layer

- **Satisfies:** REQ-ENV-140
- **Payload:** `{ project, document, scene, layer, grid: GridConfig }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:tilelayer.not_found`, `err:tilelayer.grid_invalid`, `err:tilelayer.kit_grid_mismatch`
- **Undo:** One step restores the grid.
- **Surfaces:** MCP tool `tilelayer_convert`; CLI `eidovra tilelayer convert`; UI: `ui:panel.scene_tile_layers` Grid group.

Changing only the cell size, origin or hex stagger of a grid of the **same kind** is allowed: cell coordinates and content are unchanged and the layer is redrawn on the new geometry. A change of kind is `err:tilelayer.kit_grid_mismatch`
(the neighbour structure differs, so the intent has no meaning; the artist creates a new layer and copies by `edit_cells`).

## 5. Queries

### qry:tilelayer.get — A tile layer without cells

- **Satisfies:** REQ-ENV-140
- **Parameters:** `{ project, document, scene, layer }`
- **Result:** `TileLayerInfo { id, name, grid, kit, plane, elevation_m, band_override, occlusion, render_order, visible, opacity, seed, chunk_count, cell_count, bounds: Option<CellRect> }`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:tilelayer.not_found`

### qry:tilelayer.list — Tile layers of a scene in draw order

- **Satisfies:** REQ-ENV-140
- **Parameters:** `{ project, document, scene }`
- **Result:** `Vec<TileLayerInfo>` in `tile_layer_order`; a bounded set (at most 64).
- **Errors:** `err:document.not_found`, `err:scene.not_found`

### qry:tilelayer.cells — The stored cells of a rectangle

- **Satisfies:** REQ-ENV-141
- **Parameters:** `{ project, document, scene, layer, rect: CellRect, resolve: bool }`
- **Result:** `Vec<CellRow { c, r, cell: Cell, resolved: Option<ResolvedTile> }>` in `(r, c)` order, non-empty cells only; `rect` area at most 65 536 cells. With `resolve = true`, `resolved` is the derived tile (`tile-rules.md` §4).
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:tilelayer.not_found`, `err:tilelayer.cell_out_of_range`, `err:scene.limit_exceeded`

### qry:tilelayer.cell_info — Why a cell resolves as it does

- **Satisfies:** REQ-ENV-142
- **Parameters:** `{ project, document, scene, layer, c: i32, r: i32 }`
- **Result:** `CellInfo { cell: Cell, resolved: Option<ResolvedTile>, stage: ResolveStage, rule: Option<RuleId>, vertex_terrains: Vec<TerrainId>, candidates: Vec<(TileRef, u32)>, draw: Option<u64> }` where `ResolveStage` is `Explicit | PatternRule | TerrainSet | Fill | Unresolved`.
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:tilelayer.not_found`, `err:tilelayer.cell_out_of_range`

### qry:tilelayer.convert_coords — Cell and pixel conversions

- **Satisfies:** REQ-ENV-143
- **Parameters:** `{ project, document, scene, layer, from: CoordIn }` with `CoordIn = Cell(i32, i32) | LayerPixel(i32, i32) | World(f64, f64)`
- **Result:** `{ cell: (i32, i32), origin_px: (i32, i32), centre_px2: (i64, i64), world_centre: (f64, f64), neighbours: Vec<(Direction, i32, i32)> }`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:tilelayer.not_found`, `err:tilelayer.cell_out_of_range`, `err:tilelayer.value_invalid`

`World` is converted to a layer pixel by the plane mapping of §2 and `floor(value * ppm)` per axis, so a point maps to the pixel that contains it, and then by `cell_at`.

### qry:tilelayer.colliders — Collision shapes of a region

- **Satisfies:** REQ-ENV-143
- **Parameters:** `{ project, document, scene, layer, rect: CellRect, merge: bool }`
- **Result:** `Vec<TileCollider { c, r, shape: ColliderShape, world_transform: Transform, properties: OrdMap<PropKey, PropScalar> }>` in `(r, c)` order.
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:tilelayer.not_found`, `err:tilelayer.cell_out_of_range`, `err:scene.limit_exceeded`

## 6. Reference rows

| Row | Field | Target | Cardinality | Scope | Delete policy | Copy | Import |
|---|---|---|---|---|---|---|---|
| R48 | `TileLayer::kit` | `TileKit` | 1 | project (any document) | Reject | Keep | Keep; must resolve in the destination project |
| R49 | `TileKit::tileset` | `Tileset` (ASE) | 1 | project (any document, via its sprite) | Reject | Keep | as R48 |

## 7. Evaluation and invalidation

The drawn tiles of a layer are a derived function of `(layer chunks, kit, seed, grid)` (`tile-rules.md` §4). A cell edit in rectangle `R` recomputes the cells of `R` expanded by one ring (edit class P of `incremental.md` §5, extended by
`tile-rules.md` §6); an edit of the kit recomputes the layer's intent cells and no explicit tile; a change of the underlying tileset image changes the pixels only (the references are indexes). The derived store key of a chunk is the hash of
the chunk, its eight neighbouring chunks' boundary rows and columns, the kit hash, the grid and the seed.

## 8. Requirements

### REQ-ENV-140 — Tile layers on three grid kinds
- **Statement:** A scene holds up to 64 tile layers, each with its own orthogonal, isometric or hexagonal grid configuration, kit, plane, band and draw order.
- **Priority:** must

#### AC-ENV-140.1 — Cell and pixel conversions are exact inverses
- **Criterion:** For each of the 3 grid kinds (hexagonal with each of the 4 orientation and stagger pairs) and 10000 generated cells in `[-32768, 32767]` squared and valid sizes, `cell_at(g, centre_px(cell_origin(g, c, r)))` equals `(c, r)`, with zero failures.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, grid_cell_case, holds(env.cell_at(grid(G), env.centre_px(grid(G), cell(G))) == cell(G))).
evidence := sampled(gen.GridCellCase, 10000).
```

#### AC-ENV-140.2 — Neighbour relation is symmetric
- **Criterion:** For 10000 generated cells on each grid kind, `b` is the neighbour of `a` in direction `d` if and only if `a` is the neighbour of `b` in the opposite direction of `d`; orthogonal and isometric cells have 4 and 8 neighbours in the two modes and hexagonal cells have 6.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, grid_cell_case, holds(env.neighbours_symmetric(grid(G), cell(G))) & holds(env.neighbour_count_ok(grid(G)))).
evidence := sampled(gen.GridCellCase, 10000).
```

#### AC-ENV-140.3 — Grid validation
- **Criterion:** `cmd:tilelayer.create` returns `err:tilelayer.grid_invalid` for an isometric grid with odd `cell_w`, for a hexagonal PointyTop grid with `side` equal to `cell_h`, and for a size of 3 or 513, and the scene is unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_kit("grass"), grids([isometric(33, 16), hex_pointy(32, 32, 32), orthogonal(3, 16), orthogonal(513, 16)])].
do := [tilelayer_create_each_grid()].
expect := [every_error_is("tilelayer.grid_invalid"), scene_unchanged].
```

#### AC-ENV-140.4 — Reorder and delete round trip
- **Criterion:** After creating 3 layers with content, reordering one and deleting another, two `history.undo` steps restore the earlier `tile_layer_order` and chunk maps byte for byte. A `cmd:tilelayer.delete` whose `confirm_lose` differs from the dry-run chunk count is refused with `err:destructive.confirm_mismatch` and changes nothing.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [scene_with_tile_layers(3), cells_per_layer(500)].
forward := [tilelayer_reorder(1, 0), tilelayer_delete(2)].
backward := [undo(), undo()].
expect := [bytes_equal(document_after, document_before)].
```

### REQ-ENV-141 — Sparse stored intent
- **Statement:** A tile layer stores sparse chunks of terrain intent and explicit tiles, never resolved tiles; empty chunks are not stored; edits are atomic whole commands.
- **Priority:** must

#### AC-ENV-141.1 — Edit atomicity and chunk hygiene
- **Criterion:** A `cmd:tilelayer.edit_cells` containing 1 invalid edit among 1000 changes nothing; clearing every cell of a chunk removes the chunk from storage; a duplicate coordinate returns `err:tilelayer.duplicate_cell`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [tile_layer_with_cells(3000)].
do := [edit_cells_with_one_invalid_of(1000), edit_cells_clear_chunk(0, 0), edit_cells_duplicate_coordinate()].
expect := [layer_unchanged_after(1), chunk_absent_after(2), error_code(3) == "tilelayer.duplicate_cell"].
```

#### AC-ENV-141.2 — Rebinding a kit drops nothing
- **Criterion:** `cmd:tilelayer.set_kit` to a kit with fewer tiles and fewer terrains leaves every stored cell value unchanged, and the result counts equal the number of explicit tiles beyond the new tile range and of intent cells with unknown terrains.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, rebind_case, holds(env.cells_after_rebind(L) == env.cells_before_rebind(L)) & holds(env.rebind_counts_ok(L))).
evidence := sampled(gen.RebindCase, 1000).
```

#### AC-ENV-141.3 — Flood fill is order independent
- **Criterion:** For 1000 generated layers and start cells, `cmd:tilelayer.fill` with a flood region equals the reference breadth-first fill on the neighbour order of §2.3, on all three grid kinds.
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, flood_case, holds(env.flood_fill(F) == env.reference_flood_fill(F))).
evidence := sampled(gen.FloodCase, 1000).
```

### REQ-ENV-142 — Explicit tiles are manual corrections
- **Statement:** An explicit tile is never changed by a rule edit, a kit edit, a seed change, a re-resolution or a neighbour edit; `pin_region` converts resolved tiles to explicit tiles without changing what is drawn.
- **Priority:** must

#### AC-ENV-142.1 — Pin keeps the drawing
- **Criterion:** After `cmd:tilelayer.pin_region`, the drawn tile of every cell of the region equals its drawn tile before, with zero differences, and an edit of the kit's rules changes none of the pinned cells.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [tile_layer_with_terrain_cells(400), kit_with_rules, drawn_before(region)].
do := [pin_region(region), kit_rule_update(), drawn_after(region)].
expect := [drawn_after_pin_equals_before, pinned_cells_unchanged_after_rule_edit].
```

#### AC-ENV-142.2 — Explicit tiles are exempt from re-resolution
- **Criterion:** For 1000 generated layers with a mix of cells, changing the seed, the rule order or the terrain priorities changes the resolved tile of no `Cell::Tile`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, tile_layer_case, holds(env.explicit_tiles(L) == env.explicit_tiles_after_kit_change(L))).
evidence := sampled(gen.TileLayerCase, 1000).
```

### REQ-ENV-143 — Coordinates and collision queries
- **Statement:** `qry:tilelayer.convert_coords` and `qry:tilelayer.colliders` answer in exact integer arithmetic for the layer's grid and plane; merged boxes cover exactly the union of the unmerged boxes.
- **Priority:** must

#### AC-ENV-143.1 — Merged colliders cover the same area
- **Criterion:** For 1000 generated orthogonal layers of box-collision tiles, the union of the merged boxes equals the union of the unmerged boxes and no two merged boxes overlap.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, collider_layer_case, holds(env.union_area(env.merged_boxes(L)) == env.union_area(env.unmerged_boxes(L))) & holds(env.pairwise_disjoint(env.merged_boxes(L)))).
evidence := sampled(gen.ColliderLayerCase, 1000).
```

#### AC-ENV-143.2 — Isometric pick at diamond edges
- **Criterion:** For an isometric grid 64 by 32, the layer pixels `(32, 0)`, `(31, 15)`, `(63, 16)` and `(0, 16)` map to cells (0, 0), (0, 0), (0, 0) and (0, 1), and every pixel of a 64 by 32 box maps to exactly one cell.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(env.cell_at(env.grid_iso(64, 32), vec2i(32, 0)) == [0, 0]) & holds(env.cell_at(env.grid_iso(64, 32), vec2i(31, 15)) == [0, 0]) & holds(env.cell_at(env.grid_iso(64, 32), vec2i(63, 16)) == [0, 0]) & holds(env.cell_at(env.grid_iso(64, 32), vec2i(0, 16)) == [0, 1]).
evidence := [concrete, concrete, concrete, concrete].
```

### REQ-ENV-144 — Rendering order and occlusion
- **Statement:** Tile layers draw in their band by `tile_layer_order` and the layer's render order; a `PerCell` layer's cells have projection depth at their base centre and interleave with objects; a `Flat` layer is one slab.
- **Priority:** must

#### AC-ENV-144.1 — Per-cell occlusion
- **Criterion:** In the canonical fixture of an isometric `PerCell` wall layer with one object between two rows, the object is covered by the near row and covers the far row, and the render equals the stored golden.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("iso_wall_layer_with_object"), view(canonical)].
golden := stored_golden_image(criterion("AC-ENV-144.1")).
tolerance := exact.
expect := [render_equals_golden, object_between_rows_occluded_by_near_row].
```

### REQ-ENV-145 — Scale and incremental recomputation
- **Statement:** A tile layer of 1,000,000 non-empty cells opens in a bounded time, and a one-cell edit recomputes only the cell and its ring-1 neighbours.
- **Priority:** must

#### AC-ENV-145.1 — One-cell edit recomputes nine cells
- **Criterion:** For 1000 generated edits of one cell on each grid kind, the set of re-resolved cells equals the cell and its neighbours (9 for orthogonal and isometric with corners, 7 for hexagonal), and no other derived tile is recomputed.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, single_cell_edit, holds(env.recomputed_cells(E) == env.ring_one(E))).
evidence := sampled(gen.SingleCellEdit, 1000).
```

#### AC-ENV-145.2 — Large layer budget
- **Criterion:** Resolving every cell of a 1,000,000-cell orthogonal layer with the fixture kit completes within 2000 ms on HW-A at the 95th percentile of 20 runs, and a pointer-release edit of 4096 cells within 50 ms.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-TILE-L".
hardware := "HW-A".
percentile := [95, 95].
threshold := [2000, 50].
runs := 20.
```

### REQ-ENV-146 — Tile layers compose with nested scenes and overlays
- **Statement:** A nested scene's tile layers are drawn at the nested object's transform; a tile layer is not overridable per instance except through the schema of `composition.md` §2.2 (`visible`, `transform`).
- **Priority:** should

#### AC-ENV-146.1 — Nested tile layer transform
- **Criterion:** A scene nested at a translation of (10, 0, 5) m places the nested layer's cell (0, 0) at its layer position plus (10, 5) m in the container's ground plane, within 1e-9 m.
- **Verification:** integration
- **Class:** approximate

```test
kind := integration.
given := [scene_with_tile_layer("inner"), container_with_nested("inner", translation(10.0, 0.0, 5.0))].
do := [world_centre_of_cell("inner_layer", 0, 0)].
expect := [abs(world_x - (inner_x + 10.0)) =< 1.0e-9, abs(world_z - (inner_z + 5.0)) =< 1.0e-9].
```

## 9. Invariants

### INV-ENV-032 — No empty chunks, no resolved tiles in storage
- **Statement:** A stored tile layer has no chunk whose cells are all `Empty`, and stores no resolved tile of a `Terrain` cell.
- **Verification:** property

```formal
statement := all(L, tile_layer_case, holds(env.no_empty_chunks(L)) & holds(env.no_resolved_tiles_stored(L))).
evidence := universal.
```

## 10. Tests

### TEST-ENV-140 — Grid geometry suite
- **Verifies:** AC-ENV-140.1, AC-ENV-140.2, AC-ENV-140.3, AC-ENV-143.2
- **Method:** property tests over generated grids and cells; unit tests of the isometric edge pixels; the integration test of grid validation.

### TEST-ENV-141 — Layer lifecycle and storage suite
- **Verifies:** AC-ENV-140.4, AC-ENV-141.1, AC-ENV-141.2, AC-ENV-141.3
- **Method:** integration and round-trip tests with chunked fixtures; property tests of rebinding and flood fill against a reference implementation.

### TEST-ENV-142 — Explicit tile suite
- **Verifies:** AC-ENV-142.1, AC-ENV-142.2
- **Method:** integration test of pinning; property test over generated layers and kit changes.

### TEST-ENV-143 — Collider and coordinate query suite
- **Verifies:** AC-ENV-143.1
- **Method:** property test of merge equivalence over generated box-collision layers.

### TEST-ENV-144 — Occlusion golden
- **Verifies:** AC-ENV-144.1, AC-ENV-146.1
- **Method:** golden-image comparison on the fixture; integration test of the nested transform.

### TEST-ENV-145 — Incremental and scale suite
- **Verifies:** AC-ENV-145.1, AC-ENV-145.2, INV-ENV-032
- **Method:** property tests of the recompute set and of storage hygiene; the performance regression on the stated workload.
