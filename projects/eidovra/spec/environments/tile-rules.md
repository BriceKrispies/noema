# Tile kits, terrain transitions, rule-based placement and weighted variants

Owner: ENV. Decisions: ADR-1455 (terrain by vertex dominance with stored cell intent), ADR-1456 (variant and chance draws are keyed by cell, not by order).
Companion of `tile-layers.md`. A **tile kit** holds what a tile layer needs to turn painted terrain into tiles: the tileset, per-tile metadata, terrain types with priorities,
terrain sets that match vertex and edge labels, and ordered pattern rules. Requirements: REQ-ENV-150 to REQ-ENV-156.

## 1. The tile kit

- **Tile kit** (`term:tile-kit`): A document value that names a tileset and defines how terrain intent resolves to tiles on a grid kind.
- **Terrain type** (`term:terrain-type`): A named material of a tile kit (grass, dirt, water) with a priority that decides which terrain dominates a shared vertex.
- **Terrain set** (`term:terrain-set`): A group of tiles labelled with the terrain at each of their vertices, edges or both, from which transitions are chosen.
- **Pattern rule** (`term:pattern-rule`): An ordered rule that matches the neighbourhood of a cell and outputs weighted tiles.

### type:TileKit

- **Owner:** ENV

```rust
/// Entity prefix `tkt`. Stored in `Document::tile_kits` (DATA request CR-ENV-2). It is document content, so agent envelopes may edit it
/// (it is not a `Libraries` entry, `persistence/library-scope.md` §1), and it is referenced project-wide by `TileKitRef` (R48).
pub struct TileKit {
    pub id: Id<TileKit>,
    pub name: EnvName,
    pub tileset: TilesetRef,                       // R49
    pub grid_hint: Option<GridKind>,               // the grid kind the labels are written for; None: orthogonal
    pub terrains: Vec<TerrainType>,                // 1..=32
    pub sets: Vec<TerrainSet>,                     // 0..=8
    pub rules: Vec<PlacementRule>,                 // 0..=256, evaluated in list order
    pub tiles: OrdMap<u32, TileMeta>,              // by tile index; absent index = `TileMeta::default()`
    pub missing_tile: Option<u32>,                 // drawn in edit views for `Unresolved` cells; never exported
}

pub struct TileKitRef { pub project: Id<Project>, pub document: Id<Document>, pub kit: Id<TileKit> }
pub struct TilesetRef { pub document: Id<Document>, pub sprite: Id<Sprite>, pub tileset: Id<Tileset> }

pub struct TerrainType {
    pub id: TerrainId,           // u8 in 1..=255, unique in the kit, never reused after deletion within a revision chain
    pub name: EnvName,
    pub priority: u8,            // higher dominates a shared vertex or edge (§3); equal priority: the lower id dominates
    pub colour: [u8; 3],         // editor display only
    pub fill: Vec<WeightedTile>, // tiles for a cell whose vertices are all this terrain, used when no set matches (§4 stage 4); may be empty
}

pub struct WeightedTile { pub tile: TileRef, pub weight: u16 }   // weight 1..=1000

pub struct TileMeta {
    pub weight: u16,                              // 1..=1000, default 100: the selection weight among equally good matches (§4)
    pub collision: Vec<TileShape>,                // in tile pixel space; at most 8 shapes
    pub props: OrdMap<PropKey, PropScalar>,       // at most 32
    pub terrain_labels: Option<Labels>,           // the terrain this tile represents, used to match its neighbours when the tile is explicit (§3.3)
}

/// Tile-space shapes, in tile pixels with the origin at the tile's top-left; converted to PHY colliders by `qry:tilelayer.colliders`.
pub enum TileShape { Box { x: i32, y: i32, w: u32, h: u32 }, Polygon(Vec<Vec2i>), Circle { cx: i32, cy: i32, r: u32 } }
```

### type:TerrainId

- **Owner:** ENV

```rust
pub struct TerrainId(pub u8);   // 1..=255, unique in the kit, never reused after deletion within a revision chain
```

`Polygon` has 3 to 16 vertices, is simple (no self-intersection) and is convex or is decomposed for physics by PHY's rule for concave polygons (`physics/colliders.md`).

## 2. Terrain sets

### type:TerrainSet

- **Owner:** ENV

```rust
pub struct TerrainSet {
    pub id: u8,                       // 1..=8
    pub name: EnvName,
    pub mode: MatchMode,
    pub terrains: Vec<TerrainId>,     // the terrains this set transitions between, 2..=8
    pub tiles: Vec<SetTile>,          // at most 4096
}

/// Corner: only vertex labels are compared. Edge: only edge labels. Mixed: both.
pub enum MatchMode { Corner, Edge, Mixed }

pub struct SetTile { pub tile: TileRef, pub labels: Labels }

/// Terrain per vertex and per edge in the order of `tile-layers.md` §2.3 and §2.4. 0 means "not labelled".
pub struct Labels { pub vertices: Vec<TerrainId>, pub edges: Vec<TerrainId> }   // lengths 4 (orthogonal, isometric) or 6 (hexagonal), or 0 when unused by the mode
```

A set tile's `tile.flags` may be non-trivial (a flipped tile). The labels describe the tile **as drawn with its flags**; the editor's "generate flips" action
(`ui:panel.scene_terrain_rules`) writes the flipped variants of a tile as additional `SetTile` entries with permuted labels, so matching never reasons about flags.

## 3. Vertex and edge dominance

### 3.1 Terrain at a vertex

`vertex_terrain(layer, vertex)` where the vertex is shared by the cells `vertex_cells` (`tile-layers.md` §2.4): for each such cell take its terrain `t(cell)`:
`Terrain(t)` gives `t`; `Empty` gives 0; an explicit `Tile` gives the vertex label of its `TileMeta.terrain_labels` at the matching vertex when present (§3.3), else 0. The vertex terrain is the
`t` of the greatest `(priority, -id)` among them, where terrain 0 has priority `-1`. A vertex of only empty cells has terrain 0.

### 3.2 Terrain on an edge

`edge_terrain` is the same rule over the two cells that share the edge.

### 3.3 Explicit tiles in matching

An explicit tile with `terrain_labels` contributes those labels to its neighbours' vertex and edge terrains, so a hand-placed tile still gets matching transitions around it. An explicit tile without labels contributes 0 (empty) and its neighbours resolve as if
that cell were empty. The explicit tile itself is never re-resolved.

## 4. Resolution of a cell

`resolve_cell(layer, kit, c, r) -> Resolved` is a pure function of the layer's cells within one ring of `(c, r)` (`tile-layers.md` §2.3, mode `Edges and corners`), the kit, the grid and the seed. It never reads further than that ring (INV-ENV-033).

```text
resolve_cell(c, r):
    cell = layer.cell(c, r)
    if cell is Empty:                  return Resolved::None
    if cell is Tile(ref):              return Resolved::Tile(ref, stage = Explicit)
    t = terrain of cell                                   // Cell::Terrain(t)
    1. for rule in kit.rules (list order), applying rule.symmetry variants in the order of §5:
           if rule.applies_to == t and rule.pattern matches the ring of (c, r):
               if chance_draw(layer.seed, c, r, rule.id) < rule.chance:       // §4.1
                   return Resolved::Tile(weighted_pick(rule.output, draw(layer.seed, c, r, 0)), stage = PatternRule)
               // the rule matched but its chance failed: later rules are still tried unless rule.stop
               if rule.stop: break
    2. set = the first terrain set in kit.sets whose `terrains` contains t
       if set exists:
           required = (vertex_terrain for each vertex of the cell, edge_terrain for each edge)   // by set.mode
           best = the SetTiles of the set with the highest score(required, tile.labels)
                  score = number of labels equal to the required label (compared by position)
           if best has score == number of compared labels:                     // exact match
               return Resolved::Tile(weighted_pick(best, draw(layer.seed, c, r, 0)), stage = TerrainSet)
           else if best is non-empty and score >= 1:
               return Resolved::Tile(weighted_pick(best, draw(...)), stage = TerrainSet, exact = false)   // flagged by qry:tilerule.validate
    3. if terrain t has fill tiles:    return Resolved::Tile(weighted_pick(t.fill, draw(layer.seed, c, r, 0)), stage = Fill)
    4. return Resolved::Unresolved                         // the layer shows kit.missing_tile in edit views; exports omit the cell and warn
```

(Stage numbers in the text and the pseudocode are the same four steps; the result of `qry:tilelayer.cell_info` names the stage.) A pattern rule runs before the terrain
set so that decoration and special tiles override the general transition (the order used by auto-layer rule systems); a kit with no rules resolves by the set alone.

### 4.1 Draws and weighted picks

All randomness is keyed by the cell and the stage, never by the order of edits (ADR-1456):

```text
cell_seed(layer, c, r)       = layer.seed.derive(StreamKey("tile." + dec(c) + "." + dec(r)))        // dec: decimal, '-' for negative
draw(layer.seed, c, r, k)    = draw_u64(cell_seed(layer, c, r), k)                                   // k = 0 variant pick, k = 1 + rule.id chance
chance_draw(.., rule_id)     = draw(layer.seed, c, r, 1 + rule_id) as a value in [0, 10000)          // (draw * 10000) >> 64, 128-bit product
weighted_pick(list, d)       : total = sum of weights (a tile's weight is its entry weight, or `TileMeta.weight` for a set tile)
                               x = (d * total) >> 64 (128-bit product); the first entry whose cumulative weight exceeds x
```

`weighted_pick` over a list with all weights equal is a uniform choice. The list is in a canonical order: entries sorted by `(tile.index, tile.flags)` ascending, so permuting the authored list does not change the result for equal weights.

## 5. Pattern rules

### type:PlacementRule

- **Owner:** ENV

```rust
pub struct PlacementRule {
    pub id: u16,                       // unique in the kit, stable; it keys the chance draw (§4.1)
    pub name: EnvName,
    pub applies_to: TerrainId,
    /// One condition per neighbour in the order of `tile-layers.md` §2.3 `Edges and corners`: 8 for orthogonal and isometric, 6 for hexagonal.
    pub pattern: Vec<NeighbourCond>,
    pub output: Vec<WeightedTile>,     // 1..=32
    pub chance: u16,                   // 1..=10000 (parts per 10000); 10000 = always
    pub symmetry: Symmetry,
    pub stop: bool,                    // if the rule matched but its chance failed, stop trying later rules
    pub enabled: bool,
}

pub enum NeighbourCond {
    Any,
    Empty,                // the neighbour cell is Empty
    Same,                 // Terrain(applies_to)
    Other,                // any non-empty cell that is not Terrain(applies_to)
    Terrain(TerrainId),
    NotTerrain(TerrainId),
    Explicit,             // a Cell::Tile
}

/// The extra variants of the pattern, tried after the pattern itself, in the order listed; each variant applies the matching flags to the output tile.
pub enum Symmetry { None, FlipX, FlipY, FlipXY, Rotate4 }
```

`FlipX` adds the mirror of the pattern in the x axis (and `FLIP_X` on the output); `FlipY` the y mirror; `FlipXY` adds `FlipX`, `FlipY` and both; `Rotate4` adds the rotations by 90, 180 and 270 degrees (valid for orthogonal and isometric
grids with square tile sizes, not hexagonal grids: `err:tilerule.rule_invalid`). The permutation of the 8 neighbour positions for each variant is the table of `tile-layers.md` §2.3 under the geometric operation; a rule whose pattern is symmetric under an operation does not duplicate matches.

## 6. Incremental resolution

An edit that changes the cells of a set `E` changes the resolved tile of the cells in `E` and their ring-1 neighbours and no other cell (INV-ENV-033). Edit class P of `incremental.md` §5 (added by this file):

| Class | Edit | Recomputed | Not recomputed |
|---|---|---|---|
| P | `tilelayer.edit_cells`, `tilelayer.fill`, `tilelayer.pin_region` over cell set `E` | `resolve_cell` for `E` expanded by one ring, chunk render sets of the affected chunks | every other chunk, other layers, scatter |
| Q | `tilerule.kit_update` | every intent cell of every layer that names the kit, in the loaded chunks first; explicit tiles are untouched | other kits' layers |

## 7. Commands and queries (namespace `tilerule`, owner ENV)

### type:TileRuleCommand — Payload enum of the `tilerule` namespace

- **Owner:** ENV

```rust
pub enum TileRuleCommand {
    KitCreate  { project: Id<Project>, document: Id<Document>, name: EnvName, tileset: TilesetRef, grid_hint: Option<GridKind> },
    KitUpdate  { project: Id<Project>, document: Id<Document>, kit: Id<TileKit>, value: TileKitValue },
    KitDelete  { project: Id<Project>, document: Id<Document>, kit: Id<TileKit> },
    KitDuplicate { project: Id<Project>, document: Id<Document>, kit: Id<TileKit>, name: EnvName },
    GenerateSet { project: Id<Project>, document: Id<Document>, kit: Id<TileKit>, set: u8, layout: SetLayout },
    GenerateFlips { project: Id<Project>, document: Id<Document>, kit: Id<TileKit>, set: u8, symmetry: Symmetry },
}

/// Every field of `TileKit` except `id`; the whole value replaces the kit (payload rules of `commands-scene.md`).
pub struct TileKitValue {
    pub name: EnvName, pub tileset: TilesetRef, pub grid_hint: Option<GridKind>, pub terrains: Vec<TerrainType>, pub sets: Vec<TerrainSet>,
    pub rules: Vec<PlacementRule>, pub tiles: OrdMap<u32, TileMeta>, pub missing_tile: Option<u32>,
}

/// How `GenerateSet` reads tile positions in the tileset: a standard blob or wang arrangement, row-major from `first_index`.
pub enum SetLayout { Corner16 { first_index: u32, terrain_a: TerrainId, terrain_b: TerrainId }, Edge16 { first_index: u32, terrain_a: TerrainId, terrain_b: TerrainId }, Blob47 { first_index: u32, terrain: TerrainId, other: TerrainId } }
```

### cmd:tilerule.kit_create — Create a tile kit

- **Satisfies:** REQ-ENV-150
- **Payload:** `{ project, document, name, tileset, grid_hint }`
- **Result:** `Id<TileKit>`, authored (prefix `tkt`).
- **Errors:** `err:document.not_found`, `err:tilerule.tileset_not_found`, `err:tilerule.name_taken`, `err:validate.invalid_name`, `err:validate.id_exhausted`
- **Undo:** One step removes the kit.
- **Surfaces:** MCP tool `tilerule_kit_create`; CLI `eidovra tilerule kit-create`; UI: `ui:panel.scene_terrain_rules` "+" button; `ui:panel.tilesets` context menu "Create tile kit".

The new kit has one terrain (id 1, priority 1, no fill), no set and no rule.

### cmd:tilerule.kit_update — Replace a tile kit

- **Satisfies:** REQ-ENV-150, REQ-ENV-151, REQ-ENV-152, REQ-ENV-153
- **Payload:** `{ project, document, kit, value: TileKitValue }`
- **Result:** `KitUpdateReport { intent_cells_affected: u64, layers_affected: u32, unknown_terrains: u32 }`
- **Errors:** `err:document.not_found`, `err:tilerule.kit_not_found`, `err:tilerule.tileset_not_found`, `err:tilerule.name_taken`, `err:tilerule.terrain_invalid`, `err:tilerule.set_invalid`, `err:tilerule.rule_invalid`, `err:tilerule.weight_invalid`, `err:tilerule.limit_exceeded`, `err:validate.invalid_name`
- **Undo:** One step restores the previous kit value.
- **Surfaces:** MCP tool `tilerule_kit_update`; CLI `eidovra tilerule kit-update`; UI: every edit of `ui:panel.scene_terrain_rules` (one command per committed edit).

Validation order: names; terrain ids unique and in `1..=255`; priorities; each set's terrains are terrains of the kit and its tiles' label lengths equal the grid hint's vertex and edge counts (4 or 6, or 0 when the mode does not use them);
each set tile's index is in the tileset; rule ids unique; `pattern.len()` equals the neighbour count of the grid hint; weights in `1..=1000`; `chance` in `1..=10000`; `Rotate4` not on a hexagonal hint; counts within `limits.md` §8. A terrain removed while cells still use it is **allowed**:
the cells keep their intent, resolve to `Unresolved`, and are counted in `unknown_terrains` (nothing is deleted from the layers, ADR-1453). The report counts, over the project's layers that name the kit, the intent cells whose derived tile may change.

### cmd:tilerule.kit_delete — Delete a tile kit

- **Satisfies:** REQ-ENV-150
- **Payload:** `{ project, document, kit }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:tilerule.kit_not_found`, `err:tilerule.kit_in_use`
- **Undo:** One step restores the kit.
- **Surfaces:** MCP tool `tilerule_kit_delete`; CLI `eidovra tilerule kit-delete`; UI: `ui:panel.scene_terrain_rules` context menu Delete.

Refused while a tile layer of any document names the kit (row R48, policy `Reject`); `details.referrers` lists the layers.

### cmd:tilerule.kit_duplicate — Copy a tile kit

- **Satisfies:** REQ-ENV-150
- **Payload:** `{ project, document, kit, name }`
- **Result:** `Id<TileKit>`
- **Errors:** `err:document.not_found`, `err:tilerule.kit_not_found`, `err:tilerule.name_taken`, `err:validate.invalid_name`, `err:validate.id_exhausted`
- **Undo:** One step removes the copy.
- **Surfaces:** MCP tool `tilerule_kit_duplicate`; CLI `eidovra tilerule kit-duplicate`; UI: `ui:panel.scene_terrain_rules` context menu Duplicate.

### cmd:tilerule.generate_set — Fill a terrain set from a standard tileset arrangement

- **Satisfies:** REQ-ENV-151
- **Payload:** `{ project, document, kit, set, layout }`
- **Result:** `u32`, the number of set tiles written.
- **Errors:** `err:document.not_found`, `err:tilerule.kit_not_found`, `err:tilerule.set_invalid`, `err:tilerule.terrain_invalid`, `err:tilerule.tileset_range`
- **Undo:** One step restores the previous set tiles.
- **Surfaces:** MCP tool `tilerule_generate_set`; CLI `eidovra tilerule generate-set`; UI: `ui:panel.scene_terrain_rules` "Generate from arrangement".

`Corner16` assigns the 16 labelings of 4 vertices over two terrains in binary order of the vertex labels (`terrain_a` = bit 0, `terrain_b` = bit 1, vertex order of `tile-layers.md` §2.4, least significant bit first), to the tiles `first_index .. first_index + 16`. `Edge16`
does the same over edges. `Blob47` assigns the 47 distinct 8-neighbour masks (corner bits set only when both adjacent edges are set) in ascending mask value to `first_index ..` (orthogonal and isometric grids only: `err:tilerule.set_invalid` for a hexagonal hint).
A layout that runs past the end of the tileset is `err:tilerule.tileset_range`.

### cmd:tilerule.generate_flips — Add the flipped and rotated variants of a set

- **Satisfies:** REQ-ENV-151
- **Payload:** `{ project, document, kit, set, symmetry }`
- **Result:** `u32`, the number of set tiles added (variants whose labels already exist with the same flags are not added).
- **Errors:** `err:document.not_found`, `err:tilerule.kit_not_found`, `err:tilerule.set_invalid`, `err:tilerule.rule_invalid`
- **Undo:** One step removes the added tiles.
- **Surfaces:** MCP tool `tilerule_generate_flips`; CLI `eidovra tilerule generate-flips`; UI: `ui:panel.scene_terrain_rules` "Generate flips".

### qry:tilerule.kit_get — One tile kit

- **Satisfies:** REQ-ENV-150
- **Parameters:** `{ project, document, kit }`
- **Result:** `TileKitValue` with its `id`.
- **Errors:** `err:document.not_found`, `err:tilerule.kit_not_found`

### qry:tilerule.kit_list — Tile kits of the project

- **Satisfies:** REQ-ENV-150
- **Parameters:** `{ project, after: Option<(Id<Document>, Id<TileKit>)>, limit: u32 }` (at most 512)
- **Result:** `Vec<KitSummary { document, kit, name, tileset, terrain_count, set_count, rule_count, layers_using: u32 }>` ordered by `(document, kit)`.
- **Errors:** `err:project.not_found`

### qry:tilerule.preview — Resolve a hypothetical paint without storing it

- **Satisfies:** REQ-ENV-152
- **Parameters:** `{ project, document, scene, layer, edits: Vec<CellEdit> }` (at most 4096 edits)
- **Result:** `Vec<(i32, i32, ResolvedTile)>` for every cell whose derived tile would change, in `(r, c)` order, computed exactly as `cmd:tilelayer.edit_cells` would.
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:tilelayer.not_found`, `err:tilelayer.cell_out_of_range`, `err:tilelayer.value_invalid`

This is how the brush shows its result under the pointer without a command; it is the dry run of `edit_cells` for the changed-cell list (`ExecutionMode::DryRun`) in query form so that agents can ask the same.

### qry:tilerule.validate — Completeness report of a kit

- **Satisfies:** REQ-ENV-153
- **Parameters:** `{ project, document, kit, layer: Option<Id<TileLayer>> }`
- **Result:** `KitReport { missing_labelings: Vec<MissingLabeling>, unreachable_tiles: Vec<TileRef>, rule_conflicts: Vec<(u16, u16)>, unresolved_cells: u64, inexact_cells: u64, terrains_unused: Vec<TerrainId> }` with `missing_labelings` capped at 256 entries (`truncated: bool`).
- **Errors:** `err:document.not_found`, `err:tilerule.kit_not_found`, `err:tilerule.layer_kit_mismatch`

`missing_labelings` lists, per set, the vertex or edge labelings reachable by dominance (§3) for which no set tile has an exact match; `unreachable_tiles` lists set tiles whose labeling is impossible under the priorities (for example a vertex of a lower-priority terrain
next to three cells that dominate it in every arrangement); `rule_conflicts` lists pairs of rules `(earlier, later)` where the later rule's pattern is matched by every ring that matches the earlier (shadowed) and the earlier has `chance = 10000`. With `layer`, `unresolved_cells` and `inexact_cells` count the layer's cells.

## 8. Requirements

### REQ-ENV-150 — Tile kits as shared document values
- **Statement:** A tile kit is a document value referenced project-wide; deleting a kit that a layer names is refused; a kit validates against its grid hint and tileset.
- **Priority:** must

#### AC-ENV-150.1 — Kit validation rows
- **Criterion:** `cmd:tilerule.kit_update` rejects, each with its own code and leaving the kit unchanged: duplicate terrain ids (`err:tilerule.terrain_invalid`), a set tile with 5 vertex labels on an orthogonal hint (`err:tilerule.set_invalid`), a rule with 7 pattern entries on an orthogonal hint, a weight of 0 or 1001 (`err:tilerule.weight_invalid`) and a `Rotate4` rule on a hexagonal hint (`err:tilerule.rule_invalid`).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [kit_orthogonal_two_terrains, kit_hex_two_terrains].
do := [update_duplicate_terrain_ids(), update_set_tile_five_vertices(), update_rule_seven_pattern_entries(), update_weight_zero(), update_weight_1001(), update_rotate4_on_hex()].
expect := [error_codes == ["tilerule.terrain_invalid", "tilerule.set_invalid", "tilerule.rule_invalid", "tilerule.weight_invalid", "tilerule.weight_invalid", "tilerule.rule_invalid"], kit_unchanged_after_each].
```

#### AC-ENV-150.2 — In-use deletion
- **Criterion:** `cmd:tilerule.kit_delete` of a kit named by tile layers in two documents returns `err:tilerule.kit_in_use` with both layers in `details.referrers`; after the layers are deleted the delete succeeds and one undo restores the kit.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents(2), kit("grass"), tile_layer_naming_kit_in_each_document].
do := [kit_delete("grass"), delete_both_layers(), kit_delete("grass"), undo()].
expect := [error_code(1) == "tilerule.kit_in_use", referrers_count(1) == 2, delete_succeeds(3), kit_present_after(4)].
```

### REQ-ENV-151 — Terrain transitions by vertex dominance
- **Statement:** The terrain at a vertex is the highest-priority terrain among the cells that share it; a terrain-set cell resolves to the tile whose labels equal the required labels, and generated arrangements fill a set from the tileset.
- **Priority:** must

#### AC-ENV-151.1 — Dominance and exact match
- **Criterion:** For 10000 generated orthogonal layers over a complete 2-terrain `Corner16` set, every non-empty intent cell resolves at stage `TerrainSet` with an exact label match, and its tile labels equal the dominance labels of its four vertices.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, corner_layer_case, holds(env.all_cells_exact_match(L)) & holds(env.tile_labels_equal_vertex_terrains(L))).
evidence := sampled(gen.CornerLayerCase, 10000).
```

#### AC-ENV-151.2 — Single patch blob
- **Criterion:** A single dirt cell (priority 2) among grass cells (priority 1) on an orthogonal layer with a `Corner16` set resolves to the all-dirt tile at the centre and to the tile with exactly one dirt vertex at each of the four diagonal neighbours and the tile with exactly two adjacent dirt vertices at each of the four edge neighbours.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(env.single_patch_labels(env.fixture_grass_dirt()) == env.expected_patch_labels()).
evidence := concrete.
```

#### AC-ENV-151.3 — Hexagonal vertices
- **Criterion:** On a PointyTop hexagonal layer a vertex is shared by exactly 3 cells, `vertex_cells` is symmetric (every cell lists the same set for a shared vertex) and dominance over 3 cells equals dominance over the sorted triple, for 10000 generated vertices.
- **Verification:** property
- **Class:** exact

```formal
statement := all(V, hex_vertex_case, holds(env.vertex_cell_count(V) == 3) & holds(env.vertex_cells_symmetric(V)) & holds(env.dominance(V) == env.dominance_of_sorted(V))).
evidence := sampled(gen.HexVertexCase, 10000).
```

#### AC-ENV-151.4 — Generated arrangements
- **Criterion:** `cmd:tilerule.generate_set` with `Corner16` writes 16 tiles whose labelings are the 16 distinct binary labelings, `Blob47` writes 47 tiles with 47 distinct masks and no mask with a corner bit set without both adjacent edge bits, and a layout past the end of the tileset returns `err:tilerule.tileset_range`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(env.generated_corner16_labelings_distinct()) & holds(env.generated_blob47_masks_distinct_and_valid()) & holds(env.generate_set_error_past_end() == Err("tilerule.tileset_range")).
evidence := [concrete, concrete, concrete].
```

### REQ-ENV-152 — Rule-based placement and automatic adjacency
- **Statement:** Pattern rules evaluate in list order before terrain sets, with symmetry variants, a chance, and a stop flag; the first firing rule decides; the result never depends on the order of edits.
- **Priority:** must

#### AC-ENV-152.1 — Order independence
- **Criterion:** For 1000 generated layers, painting the same final set of intent cells in two random orders, in one command or several, gives the same resolved tile for every cell.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, paint_pair_case, holds(env.resolved_tiles(env.paint_in_order_a(P)) == env.resolved_tiles(env.paint_in_order_b(P)))).
evidence := sampled(gen.PaintPairCase, 1000).
```

#### AC-ENV-152.2 — Rule precedence and chance
- **Criterion:** In the fixture with two rules matching the same ring, the earlier rule wins when its chance draw passes, the later rule applies when the earlier chance fails and `stop` is false, and no later rule applies when `stop` is true, over 1000 seeds.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, rule_chance_case, holds(env.applied_rule(S) == env.expected_applied_rule(S))).
evidence := sampled(gen.RuleChanceCase, 1000).
```

#### AC-ENV-152.3 — Symmetry variants
- **Criterion:** A rule with `FlipX` matches the mirrored ring and outputs the tile with `FLIP_X` toggled, `Rotate4` adds exactly the three rotations, and a pattern that is symmetric under the operation does not match twice.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(env.flipx_variant_matches_mirror()) & holds(env.rotate4_variant_count() == 3) & holds(env.symmetric_pattern_matches_once()).
evidence := [concrete, concrete, concrete].
```

#### AC-ENV-152.4 — Preview equals the command
- **Criterion:** For 1000 generated edits, the changed cells and tiles of `qry:tilerule.preview` equal those reported after `cmd:tilelayer.edit_cells` with the same edits, with zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, preview_edit_case, holds(env.preview_tiles(E) == env.changed_tiles_after_command(E))).
evidence := sampled(gen.PreviewEditCase, 1000).
```

### REQ-ENV-153 — Weighted variants, seeded
- **Statement:** Among equally good tiles the choice is by weight and a draw keyed by the layer seed and the cell; changing a seed redraws and changing nothing leaves every tile identical; the variant frequencies follow the weights.
- **Priority:** must

#### AC-ENV-153.1 — Frequencies follow weights
- **Criterion:** For 3 variants of weights 100, 300 and 600 over a 200 by 200 layer of one terrain, the counts of the variants are within 3 percentage points of 10, 30 and 60 percent for 20 seeds.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(S, variant_seed_case, holds(env.variant_share_error(S) =< 0.03)).
evidence := sampled(gen.VariantSeedCase, 20).
```

#### AC-ENV-153.2 — Draws are keyed by cell
- **Criterion:** The weighted pick of a cell is a function of `(seed, c, r, kit)` alone: translating the layer origin by whole chunks changes no pick for a layer built with translated coordinates but the same cell keys, and shuffling the authored order of the variants with equal weights changes no pick.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pick_case, holds(env.pick(C) == env.pick_after_shuffle(C)) & holds(env.pick(C) == env.pick_for_cell_key(C))).
evidence := sampled(gen.PickCase, 10000).
```

#### AC-ENV-153.3 — Validation report
- **Criterion:** `qry:tilerule.validate` of a 2-terrain `Corner16` set missing 3 of the 16 tiles lists exactly those 3 labelings, and of a kit with a shadowed rule lists the pair; `missing_labelings` is capped at 256 with `truncated = true` above it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [kit_corner_set_missing_three_tiles, kit_with_shadowed_rule, kit_with_300_missing_labelings].
do := [validate("kit1"), validate("kit2"), validate("kit3")].
expect := [missing_count(1) == 3, rule_conflicts(2) == [[1, 2]], missing_count(3) == 256, truncated(3)].
```

### REQ-ENV-154 — Manual tiles survive rule and kit edits
- **Statement:** Editing rules, set tiles, priorities or terrains never changes, deletes or re-places an explicit tile or a stored intent cell; the effect is reported.
- **Priority:** must

#### AC-ENV-154.1 — Kit edit report
- **Criterion:** After `cmd:tilerule.kit_update` removes a terrain used by 1,000 intent cells and changes priorities, the stored cells of every layer are byte-identical to before, `unknown_terrains` equals 1,000, and one undo restores the kit.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [tile_layer_with_terrain_cells(1000), explicit_tiles(50)].
do := [kit_update_remove_terrain_and_change_priorities(), undo()].
expect := [stored_cells_bytes_equal_before, unknown_terrains(1) == 1000, kit_restored_after(2)].
```

### REQ-ENV-155 — Tile metadata and collision
- **Statement:** A tile has a weight, up to 8 collision shapes in tile pixel space and up to 32 custom properties; the shapes are the source of the layer's colliders.
- **Priority:** must

#### AC-ENV-155.1 — Shape validity
- **Criterion:** A polygon with 2 or 17 vertices, a self-intersecting polygon and a box with zero width are refused by `cmd:tilerule.kit_update` with `err:tilerule.tile_meta_invalid`, and the kit is unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [kit_orthogonal_two_terrains].
do := [update_polygon_vertices(2), update_polygon_vertices(17), update_self_intersecting_polygon(), update_zero_width_box()].
expect := [every_error_is("tilerule.tile_meta_invalid"), kit_unchanged_after_each].
```

### REQ-ENV-156 — Kit and rule evaluation is bounded and incremental
- **Statement:** A kit edit recomputes only intent cells of layers that name it, loaded chunks first; resolution of a layer of 1,000,000 intent cells with 256 rules completes in bounded time.
- **Priority:** should

#### AC-ENV-156.1 — Rule scale
- **Criterion:** Resolving a 1,000,000-cell layer with a kit of 256 rules and 8 sets completes within 4000 ms on HW-A at the 95th percentile of 10 runs.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-TILE-L".
hardware := "HW-A".
percentile := 95.
threshold := 4000.
runs := 10.
```

## 9. Invariants

### INV-ENV-033 — Resolution is local
- **Statement:** The resolved tile of a cell is a function of the cells within one ring, the kit, the grid and the seed, and of nothing else.
- **Verification:** property

```formal
statement := all(C, resolve_locality_case, holds(env.resolve_cell(layer(C), cell(C)) == env.resolve_cell(env.layer_with_far_cells_changed(C), cell(C)))).
evidence := universal.
```

## 10. Tests

### TEST-ENV-150 — Kit commands and validation
- **Verifies:** AC-ENV-150.1, AC-ENV-150.2, AC-ENV-155.1, AC-ENV-154.1
- **Method:** integration tests of the kit commands, their error rows and the report of an update.

### TEST-ENV-151 — Terrain transition suite
- **Verifies:** AC-ENV-151.1, AC-ENV-151.2, AC-ENV-151.3, AC-ENV-151.4
- **Method:** property tests over generated layers and sets against a reference implementation of dominance; unit tests of the fixtures.

### TEST-ENV-152 — Rule suite
- **Verifies:** AC-ENV-152.1, AC-ENV-152.2, AC-ENV-152.3, AC-ENV-152.4
- **Method:** property tests of order independence, rule precedence and preview equality; unit tests of symmetry variants.

### TEST-ENV-153 — Variant suite
- **Verifies:** AC-ENV-153.1, AC-ENV-153.2, AC-ENV-153.3
- **Method:** statistical property test over seeds; property test of draw keys; integration test of the validation report.

### TEST-ENV-156 — Rule performance and locality
- **Verifies:** AC-ENV-156.1, INV-ENV-033
- **Method:** the performance regression on the stated workload; the locality property over generated layers.
