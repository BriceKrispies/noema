# Sprite structure: data types

Owner: ASE (part C). This file defines the Rust types of the sprite model: `Sprite`, its frames, layers,
cels, tilemaps, tags, slices, grid, guides, user data, and the derived indexes that make the structure
queryable. Every other file of part C refers to these types and does not redefine them.

The sprite is the pixel editor-compatible raster container named in `architecture/contracts.md` §3.1. It is
one value inside `Document.sprites` (DATA, `type:Document`). The sprite holds no pointer to its document;
every reference out of the sprite is an id (contracts §6.4).

## 1. Model overview

A sprite is a **frame sequence** (time) crossed with a **layer tree** (stacking and grouping). Each
crossing of one layer and one frame is a **cel**. A cel holds either pixels (an image), a reference to
another cel's pixels (a linked cel), or a tilemap grid. The sprite additionally owns tags (named frame
ranges), slices (rectangles keyed per frame), tilesets (tile images), the grid, guides, its palette and
user data.

```
Sprite
 ├─ frames:      frame_order  [frm_A, frm_B, frm_C, ...]          (time, left to right)
 ├─ layers:      root_layers  [lay_bg, lay_group, lay_top]        (stacking, bottom to top)
 │                 lay_group.children [lay_arm, lay_body]         (groups only)
 └─ cels:        one cel per (layer, frame) crossing at most
```

## 2. Identities and prefixes

Every entity below carries an `Id<T>` from DATA (`data-model/identity.md`). Prefixes are those of
`data-model/prefixes.md` §1; this part adds none.

| Type | Id | Prefix |
|---|---|---|
| `Sprite` | `Id<Sprite>` | `spr` |
| `Frame` | `Id<Frame>` | `frm` |
| `Layer` | `Id<Layer>` | `lay` |
| `Cel` | `Id<Cel>` | `cel` |
| `Tilemap` | `Id<Tilemap>` | `tlm` |
| `Tileset` | `Id<Tileset>` | `tls` |
| `Tag` | `Id<Tag>` | `tag` |
| `Slice` | `Id<Slice>` | `slc` |
| `Guide` | `Id<Guide>` | none in `prefixes.md`; see `_interfaces.md` Contract issues 2 |

Ids are never reused within a project, including after deletion (contracts §6.1, ADR-0152). Ids of
`Frame`, `Layer`, `Cel`, `Tag`, `Slice`, `Tileset`, `Tilemap` and `Guide` are allocated by the core from the
`ProjectState` counters (ADR-0152) through the `CommandEnvelope.replica`. A command never takes a new entity's id from
its payload. Duplication commands allocate new ids for every copied entity (frames.md §6, cels.md §7).

## 3. Sprite

### type:Sprite

- **Owner:** ASE

```rust
pub struct Sprite {
    pub id: Id<Sprite>,
    pub name: SpriteName,                          // §3.1
    pub size: SpriteSize,                          // canvas size, §3.2
    pub colour_mode: ColorMode,                    // RAS: Rgba | Grayscale | Indexed
    pub pixel_ratio: PixelRatio,                   // §3.2
    pub palette: Palette,                          // RAS type; edited by part B
    pub frames: OrdMap<Id<Frame>, Frame>,
    pub frame_order: Vector<Id<Frame>>,            // time order; the authority for frame index
    pub layers: OrdMap<Id<Layer>, Layer>,
    pub root_layers: Vector<Id<Layer>>,            // stacking order of top-level layers, bottom first
    pub cels: OrdMap<Id<Cel>, Cel>,
    pub tilemaps: OrdMap<Id<Tilemap>, Tilemap>,
    pub tilesets: OrdMap<Id<Tileset>, Tileset>,
    pub tags: OrdMap<Id<Tag>, Tag>,
    pub slices: OrdMap<Id<Slice>, Slice>,
    pub grid: Grid,
    pub guides: OrdMap<Id<Guide>, Guide>,
    pub user_data: UserData,
    pub mask: MaskState,                           // the selection of the sprite, selection/state.md §2
    // WG-6849 additions (ADR-1519, owner-decided 2026-12-12). Every field below is omitted from the canonical encoding when empty or `None`.
    pub fx: OrdMap<Id<Layer>, FxLayerState>,       // EDIT, editor/non-destructive/fx-model.md §2: the one non-destructive state of a layer (S9, side table); a layer operation carries its entry (layers.md)
    pub hardware: Option<HardwareProfileRef>,      // RAS, raster/hardware-profiles.md: the retro profile the sprite is checked against
    pub cycles: Vec<CycleRange>,                   // RAS, raster/palette-tools.md §7: palette colour-cycling ranges
    pub palette_policy: Option<ComplianceRules>,   // RAS, raster/palette-tools.md: the compliance rules of `qry:palette.compliance`
    pub material_groups: OrdMap<Id<MaterialGroup>, MaterialGroup>, // REN, rendering/material-lighting.md §2.1 (S14: a sprite-level record; the channel role of a layer is its key in `MaterialGroup.channels`, so `Layer` has no `channel_role` field)
    pub bake_links: OrdMap<Id<BakeLink>, BakeLink>, // SYN, synthesis/procedural/bake.md §2 (one per baked cel or tile)
    pub directional_sets: OrdMap<Id<DirectionalSet>, DirectionalSet>, // REN, rendering/pixel-3d.md §5
    pub render_references: OrdMap<Id<RenderReference>, RenderReference>, // REN, rendering/pixel-3d.md §7
}
```

`Sprite` is the stored, encoded form. The cel index of §7.1 is derived and never encoded (ADR-0152
analogue, §7.2). Onion-skin settings are not part of the sprite: they are session state (ADR-0466,
`timeline/onion-skin.md` §1), so no field of `Sprite` holds them.

### 3.1 Name and size

```rust
pub struct SpriteName(pub SmolStr);              // 1..=128 bytes UTF-8, no control characters (U+0000..U+001F, U+007F)

pub struct SpriteSize { pub width: u32, pub height: u32 }
// Limits: 1 <= width <= 65535 and 1 <= height <= 65535 (the file format's WORD range), and
// width * height <= 16_777_216 (4096 x 4096), the same area as one image cel (cels.md §11), so a
// canvas-sized cel of any allowed sprite is a valid cel (cels.md §11). Violations are err:sprite.invalid_size.

pub struct PixelRatio { pub x: u8, pub y: u8 }  // both >= 1; defaults to 1:1; value 0 is invalid
```

The canvas origin and the raster coordinate space are those of `contracts.md` §7.2: top-left, +x right, +y
down. A cel position is an `i32` pair in that space and may place a cel partly or wholly outside the
canvas (§cels.md §2.1).

### 3.2 Sprite-level invariants

- **INV-ASE-400** (§11): the sprite's stored structure is internally consistent (cel index, layer tree,
  frame order, linked cels, tag ranges, tilemap and tileset references).

## 4. Frame

### type:Frame

- **Owner:** ASE

```rust
pub struct Frame {
    pub id: Id<Frame>,
    pub duration_ms: u32,                // milliseconds, u32 as contracts §7.1 and rulings-r1 R6.4; valid range 1..=65535 (err:frame.invalid_duration), frames.md §2; zero never stored (ADR-0483)
    pub user_data: UserData,
}
```

A frame has no index field. Its index is its position in `Sprite.frame_order`, computed by
`qry:frame.list`. Storing the index would create a second representation of the same fact.

## 5. Layer

### type:LayerKind

- **Owner:** ASE

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LayerKind {
    Image,                              // holds image cels (Rgba, Grayscale or Indexed pixels)
    Group,                              // holds child layers; has no cels of its own
    Tilemap { tileset: Id<Tileset> },   // holds tilemap cels whose tiles come from one tileset
    // Appended by WG-6849 (ADR-1350, ADR-1353, ADR-1519). Variants are never reordered; the payload of the first five is in `Sprite.fx[id]`.
    Adjustment,                         // an effect layer with no pixels of its own; applies to the layers below
    Clone,                              // a live copy of another layer (the source id is in `fx`)
    Smart,                              // a smart object (embedded or linked source in `fx`)
    Vector,                             // an editable shape layer (shapes in `fx`)
    Text,                               // an editable text layer (text in `fx`)
    Mask { owner: Id<Layer> },          // S11: a mask outside the layer tree; in no `children` or `root_layers`, hidden from the layer list, flatten and export; `owner` is the layer it masks
}
```

A mask layer is stored in `Sprite.layers` only, with no parent; `cmd:layer.delete` of its owner deletes it with its cels, `cmd:layer.duplicate` duplicates it and remaps `owner`, and every draw command accepts it as a `DrawTarget` (the colour is converted to luma and a stroke aimed at a mask never changes the owner's pixels, `tools/stroke-model.md`). A layer that is the `channel` layer of a `MaterialGroup` has the group's synchronisation hook (`rendering/material-lighting.md` §3.1): cel move, resize, trim, frame insert and remove, duplicate, reorder, link and unlink, flips and rotations apply to every layer of the group in one history entry.

`Tilemap` carries the tileset id because a tilemap layer has exactly one tileset (`tilemaps/tilesets.md`
§1, pixel editor: "each tilemap has one associated tileset"). Changing the tileset is a conversion, not an edit
(`cmd:layer.set_properties` refuses it: `err:layer.tileset_change_refused`).

### type:LayerFlags

- **Owner:** ASE

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub struct LayerFlags {
    pub visible: bool,
    pub locked: bool,                   // locked: no pixel or cel edit; move of the layer is also refused
    pub movement_locked: bool,          // lock movement: the layer cannot move, group or ungroup; pixels stay editable
    pub background: bool,               // the one opaque background layer (layers.md §3)
    pub reference: bool,                // reference layer (layers.md §5)
    pub prefer_linked_cels: bool,       // new cels on this layer are created linked (cels.md §4.1)
    pub continuous: bool,               // new cels on this layer copy the previous cel (cels.md §4.2)
    pub collapsed: bool,                // UI state of a group in the layer tree; stored for round trip
    pub derived: bool,                  // the derived layer (selection/derived-layers.md §2); default false
}
```

`locked` is the inverse of the file format's `Editable` bit (bit 2), and `movement_locked` is the file format's lock-movement bit (bit 4); the bit mapping belongs to part D (`formats/ase-chunks.md` §3). The four combinations are all valid and all round trip: (editable, movement free) is `locked` false and `movement_locked` false; (editable, movement locked) is `locked` false and `movement_locked` true, which refuses `cmd:layer.move`, `cmd:layer.group` and `cmd:layer.ungroup` for the layer but allows pixel edits (AC-ASE-416.4); a layer with `locked` true refuses every row of the lock table of `layers.md` §4.1 whatever `movement_locked` is. `cmd:layer.move` reads `locked || movement_locked`. `movement_locked` has no meaning on a reference or background layer beyond the rules above and is not constrained by them.
`collapsed` is stored because the file format stores it; it has no effect on any operation.

`derived` is the flag of part B's derived layer (`selection/derived-layers.md` §2, `cmd:image.create_derived_layer`). Rules, each checked by
AC-ASE-410.2: (1) `cmd:layer.create` always creates a layer with `derived` false, and a `LayerCreate.flags` with `derived` true is refused with
`err:layer.invalid_property` before any change; (2) the `LayerPatch` of `cmd:layer.set_properties` has no `derived` field, so the flag can be neither set
nor cleared by it; (3) `derived` true implies `kind` is `Image` and `reference` is false, and a layer that violates this is invalid (INV-ASE-408
is unchanged; `qry:sprite.validate` reports it as `err:sprite.corrupt_structure`); (4) `cmd:layer.delete` removes a derived layer like any other layer
(`layers.md` §2), which is the only way a sprite stops having one; (5) `cmd:layer.duplicate` copies every flag except `derived`, which is false on the copy,
so a sprite never holds two derived layers through duplication. The file format has no bit for `derived`; its mapping is part D's (DEF-ASE-R6-450).

### type:Layer

- **Owner:** ASE

```rust
pub struct Layer {
    pub id: Id<Layer>,
    pub name: LayerName,                // §5.1
    pub kind: LayerKind,
    pub flags: LayerFlags,
    pub opacity: u8,                    // 0..=255; 255 opaque; layer opacity of RAS CompositeParams.layer_opacity
    pub blend: BlendMode,               // RAS type; formulas in raster/blend-modes.md §3
    pub background_colour: Option<PixelValue>, // RAS; Some exactly when flags.background is set (INV-ASE-408), the variant of the sprite's colour mode; fill of transparent background pixels
    pub children: Vector<Id<Layer>>,    // bottom first; non-empty only when kind is Group
    pub user_data: UserData,
}

pub struct LayerName(pub SmolStr);      // 1..=128 bytes UTF-8, no control characters; not unique
```

Parent of a layer is not stored. It is the group whose `children` contains the layer, or none for
`Sprite.root_layers` members. `qry:layer.tree` returns parents (layers.md §2.3). This keeps one
representation of the tree (INV-ASE-401).

### 5.1 Layer identity and name rules

Names are not unique. Identity is the id. A layer name that is empty after trimming ASCII whitespace is
rejected with `err:layer.invalid_name`. Names are compared only for display.

## 6. Cel

### type:CelContent

- **Owner:** ASE

```rust
pub enum CelContent {
    Image(PixelBuffer),           // RAS PixelBuffer; the holder of pixels, Rgba/Grayscale/Indexed per sprite mode
    Linked(Id<Cel>),              // shares the Image of the referenced cel; target holds Image (INV-ASE-402)
    Tilemap(Id<Tilemap>),         // a tilemap cel; the grid is Sprite.tilemaps[id]
}
```

### type:Cel

- **Owner:** ASE

```rust
pub struct Cel {
    pub id: Id<Cel>,
    pub layer: Id<Layer>,         // the layer that owns the cel
    pub frame: Id<Frame>,         // the frame at which the cel exists
    pub content: CelContent,
    pub position: Position,       // top-left of the cel's bounds in canvas space (i32 pixels)
    pub opacity: u8,              // 0..=255, cel opacity (RAS CompositeParams.cel_opacity)
    pub z_index: i16,             // -32768..=32767; ordering rule in cels.md §3
    pub user_data: UserData,
}

pub struct Position { pub x: i32, pub y: i32 }
```

A cel's bounds are `RasterRect { x: position.x, y: position.y, w: image.width, h: image.height }`
(RAS `type:RasterRect`). A tilemap cel's bounds are the tile grid size times the tileset tile size (tilemaps/tilemap-edit.md §2).

### 6.1 Cel domain terms

- **Cel** (`term:cel`): The content of one layer at one frame, with position, opacity and z-index.
- **Linked cel** (`term:linked-cel`): A cel whose pixels are the pixels of another cel of the same layer, so that an edit of either changes both.
- **Cel index** (`term:cel-index`): The derived map from `(layer, frame)` to the one cel at that crossing; never encoded.

## 7. Derived indexes

### 7.1 Cel index

```rust
#[derive(Clone, Debug, Default)]
pub struct CelIndex {
    pub by_crossing: OrdMap<(Id<Layer>, Id<Frame>), Id<Cel>>,
    pub by_layer: OrdMap<Id<Layer>, OrdSet<Id<Cel>>>,
    pub by_frame: OrdMap<Id<Frame>, OrdSet<Id<Cel>>>,
}
```

`CelIndex` is a function of `Sprite.cels` and is rebuilt after every decode and every transition that
changes a cel. It is kept by the core in a derived cache keyed by the sprite's `ContentHash`.

### 7.2 Derived state rule

No derived index is encoded (persistence, part D and PER). After a decode, the index is rebuilt and
verified against INV-ASE-400; a mismatch is `err:sprite.corrupt_structure`.

## 8. Tilemap and tile cell

### type:Tilemap

- **Owner:** ASE

```rust
pub struct Tilemap {
    pub id: Id<Tilemap>,
    pub width: u32,               // cells, 1..=4096
    pub height: u32,              // cells, 1..=4096; width * height <= 16_777_216
    pub cells: Vector<TileCell>,  // row-major, length width * height
}
```

### type:TileCell

- **Owner:** ASE

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Default)]
pub struct TileCell(pub u32);

impl TileCell {
    pub const INDEX_MASK: u32 = 0x1FFF_FFFF;   // bits 0..=28: tile index, 0 is the empty tile
    pub const DIAGONAL: u32 = 0x2000_0000;     // bit 29: swap x and y of the tile image (diagonal flip)
    pub const FLIP_Y: u32 = 0x4000_0000;       // bit 30: vertical flip
    pub const FLIP_X: u32 = 0x8000_0000;       // bit 31: horizontal flip
    pub fn index(self) -> u32 { self.0 & Self::INDEX_MASK }
}
```

Rotation is not a separate bit. A rotation is a combination of the three flags (`tilemaps/tilemap-edit.md` §3.2).
The bit values are Eidovra's storage encoding of a tile cell. Their mapping to the file format's tilemap
masks is part D's (`_interfaces.md` Provides).

## 9. Tags, slices, grid, guides

### type:Tag

- **Owner:** ASE

```rust
pub struct Tag {
    pub id: Id<Tag>,
    pub name: TagName,            // 1..=64 bytes UTF-8, unique within the sprite (cmd:tag.create refuses duplicates)
    pub from: Id<Frame>,          // first frame of the range, inclusive
    pub to: Id<Frame>,            // last frame of the range, inclusive
    pub direction: TagDirection,  // tags.md §2
    pub repeat: u16,              // 0 = unbounded, n = play n times (tags.md §3)
    pub colour: Rgba8,            // RAS type
    pub user_data: UserData,
}

pub struct TagName(pub SmolStr);
```

Tags store frame ids, not indices, so inserting or moving frames keeps a tag on the same frames (frames.md §5).
`from` must precede or equal `to` in `frame_order`; INV-ASE-403.

### type:TagDirection

- **Owner:** ASE

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TagDirection { Forward, Reverse, PingPong, PingPongReverse }
```

The direction of a tag (`tags.md` §2 gives the cycle of each variant). The file format stores it as the code `Forward` 0, `Reverse` 1, `PingPong` 2,
`PingPongReverse` 3 (the Tags chunk byte; part D encodes it, `formats/_interfaces.md`). Other owners name this type by its identifier.

### type:Slice

- **Owner:** ASE

```rust
pub struct Slice {
    pub id: Id<Slice>,
    pub name: SliceName,                       // 1..=128 bytes UTF-8, unique within the sprite
    pub colour: Rgba8,                         // no default in the type; the default (0, 0, 255, 255) is supplied by the boundary and the decoder (cmd:slice.create in slices.md)
    pub keys: OrdMap<Id<Frame>, SliceKey>,     // keyed by frame; bounds apply from that frame on until the next key
    pub user_data: UserData,
}

pub struct SliceName(pub SmolStr);

pub struct SliceKey {
    pub bounds: SliceBounds,
    pub nine_slice: Option<NineSliceCentre>,   // present only on a slice flagged nine-slice (slices.md §3)
    pub pivot: Option<Position>,               // relative to the bounds origin; present only when pivot is set
}

pub enum SliceBounds {
    Hidden,                     // the slice does not show from this frame on (the file format's zero width)
    Rect(RasterRect),           // RAS type; w >= 1 and h >= 1
}

pub struct NineSliceCentre { pub rect: RasterRect }  // relative to bounds origin; inside bounds
```

Slices store their keys in an `OrdMap` keyed by frame id, so the key of a frame is unique. Keys are
ordered by frame index at read time (`qry:slice.list`).

### type:Grid

- **Owner:** ASE

```rust
pub struct Grid {
    pub origin: Position,         // grid origin in canvas space
    pub cell: GridCell,           // grid-guides.md §2
    pub colour: Rgba8,
    pub visible: bool,
    pub snap: bool,               // snapping is applied by the UI from this value (grid-guides.md §4)
}

pub struct GridCell { pub width: u32, pub height: u32 }  // each 1..=65535; default 16 x 16
```

### type:Guide

- **Owner:** ASE

```rust
pub struct Guide {
    pub id: Id<Guide>,
    pub orientation: Orientation,
    pub position: i32,            // canvas pixel coordinate on the orientation's axis; i32 range limited in grid-guides.md §3
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Orientation { Horizontal, Vertical }
```

**Entity declarations.** The containers of `Sprite` are stated once, as data (`architecture/state-model.md` section 11): the members
`frame.exists(S, D, Sp, F)`, `layer.get`, `cel.count(S, D, Sp)`, `frame.ordered(S, D, Sp)` (the `frame_order` of the sprite) and
`frame.index(S, D, Sp, F)` (the position of a frame in it) are derived from them.

```noema ase.entities
entity frame :: [of(frame), in(sprite, [frames]), code("frame.not_found"), order([frame_order])].
entity layer :: [of(layer), in(sprite, [layers]), code("layer.not_found")].
entity cel :: [of(cel), in(sprite, [cels]), code("cel.not_found")].
entity tilemap :: [of(tilemap), in(sprite, [tilemaps]), code("tilemap.not_found")].
entity tileset :: [of(tileset), in(sprite, [tilesets]), code("tileset.not_found")].
entity tag :: [of(tag), in(sprite, [tags]), code("tag.not_found")].
entity slice :: [of(slice), in(sprite, [slices]), code("slice.not_found")].
entity guide :: [of(guide), in(sprite, [guides]), code("guide.not_found")].
```

## 10. User data

### type:UserData

- **Owner:** ASE

```rust
#[derive(Clone, Debug, Default, PartialEq)]
pub struct UserData {
    pub text: Option<UserText>,                       // at most 4096 bytes UTF-8, no U+0000
    pub colour: Option<Rgba8>,
    pub properties: OrdMap<PropertyKey, PropertyValue>, // at most 256 entries
}

pub struct UserText(pub String);
pub struct PropertyKey(pub SmolStr);                  // 1..=64 bytes UTF-8 with no control characters; unique in the map

#[derive(Clone, Debug, PartialEq)]
pub enum PropertyValue {
    Bool(bool),
    Int(i64),
    Float(f64),                                       // finite; NaN and infinities are rejected (contracts §10.4)
    Text(String),                                     // at most 4096 bytes
    Blob(Vec<u8>),                                    // 1..=4_194_304 bytes; appended as the fifth variant (index 4), encoded as the varint index, the varint byte length and the raw bytes (`data-model/serialization.md` §2; ADR-1272); only under the sprite key `eidovra.colour_profile.icc` (formats/ase-chunks.md §3.3); any other key with a Blob is refused
}
```

Every entity that has a `user_data` field carries exactly one `UserData`. An empty `UserData` is the default
and costs one byte in the canonical encoding (`data-model/serialization.md`). Two `UserData` values are
equal when all three fields are equal (`OrdMap` equality is key-order independent).

```noema user_data
def user_data.empty :: user_data.
user_data.empty := UserData(None(), None(), map.empty()).
```

A frame's position in `Sprite.frame_order` is its index (`type:Frame`). The test that an id is a member of that list:

```noema frame.listed
def frame.same :: id(frame) -> id(frame) -> bool.
frame.same(X, Y) := X == Y.

def frame.listed :: id(frame) -> array(id(frame)) -> bool.
frame.listed(X, A) := array.any(A, frame.same(X)).
```

## 11. Invariants of the structure

### INV-ASE-400 — Structural consistency of cels

- **Statement:** Every `Cel.layer` is in `Sprite.layers` and every `Cel.frame` is in `Sprite.frames`; the cel index of §7.1 has exactly one entry per cel and no entry for a missing cel; no `(layer, frame)` crossing has two cels.
- **Verification:** exhaustive over generated sprites (TEST-ASE-400).

```formal
statement := all(S, sprite,
        all(C, id(cel),
            holds(map.has(cels(S), C))
            => holds(map.has(layers(S), layer(map.get(cels(S), C))) and map.has(frames(S), frame(map.get(cels(S), C)))
                     and map.get(by_crossing(cel.index(S)), (layer(map.get(cels(S), C)), frame(map.get(cels(S), C)))) == C))
        & all(K, (id(layer), id(frame)),
            holds(map.has(by_crossing(cel.index(S)), K))
            => holds(map.has(cels(S), map.get(by_crossing(cel.index(S)), K))))
        & all(C1, id(cel), all(C2, id(cel),
            holds(map.has(cels(S), C1) and map.has(cels(S), C2)
                  and layer(map.get(cels(S), C1)) == layer(map.get(cels(S), C2))
                  and frame(map.get(cels(S), C1)) == frame(map.get(cels(S), C2)))
            => holds(C1 == C2)))).
evidence := universal.
```

### INV-ASE-401 — Layer tree shape

- **Statement:** Every layer id appears exactly once in `Sprite.root_layers` or in exactly one group's `children`; no layer appears in its own descendants; only `LayerKind::Group` layers have non-empty `children`.
- **Verification:** property

```formal
statement := all(S, sprite,
        all(L, id(layer),
            holds(map.has(layers(S), L))
            => holds((layer.listed(L, root_layers(S)) or array.any(layer.child_of(L), map.values(layers(S)))) and (\+ (layer.listed(L, root_layers(S)) and array.any(layer.child_of(L), map.values(layers(S)))))))
        & all(L, id(layer), all(P1, id(layer), all(P2, id(layer),
            holds(map.has(layers(S), P1) and map.has(layers(S), P2)
                  and layer.listed(L, children(map.get(layers(S), P1))) and layer.listed(L, children(map.get(layers(S), P2))))
            => holds(P1 == P2))))
        & holds(\+ array.has_repeat(root_layers(S)))
        & all(P, id(layer),
            holds(map.has(layers(S), P))
            => holds(\+ array.has_repeat(children(map.get(layers(S), P)))))
        & all(L, id(layer), all(D, id(layer),
            holds(map.has(layers(S), L) and map.has(layers(S), D) and layer.in_subtree(S, L, D) and layer.in_subtree(S, D, L))
            => holds(L == D)))
        & all(L, id(layer),
            holds(map.has(layers(S), L) and array.len(children(map.get(layers(S), L))) > 0)
            => holds(kind(map.get(layers(S), L)) == Group()))).
evidence := universal.
```

### INV-ASE-402 — Linked cel targets

- **Statement:** A `CelContent::Linked(t)` names a cel `t` of the same layer whose content is `CelContent::Image`; a linked cel never names a linked cel or a tilemap cel.
- **Verification:** property

```formal
statement := all(S, sprite,
        all(C, id(cel),
            holds(map.has(cels(S), C))
            => holds(case(content(map.get(cels(S), C)), [ Linked(T) => (map.has(cels(S), T)
                                                  and layer(map.get(cels(S), T)) == layer(map.get(cels(S), C))
                                                  and case(content(map.get(cels(S), T)), [Image(_) => true, _ => false]))
                                 , _ => true ])))).
evidence := universal.
```

### INV-ASE-403 — Tag ranges and names

- **Statement:** Each tag's `from` and `to` are in `frame_order`, `from` precedes or equals `to`, and tag names are unique.
- **Verification:** property

```formal
statement := all(S, sprite,
        all(T, id(tag),
            holds(map.has(tags(S), T))
            => holds(frame.listed(from(map.get(tags(S), T)), frame_order(S))
                     and frame.listed(to(map.get(tags(S), T)), frame_order(S))
                     and frame.index_of(frame_order(S), from(map.get(tags(S), T))) =< frame.index_of(frame_order(S), to(map.get(tags(S), T))))))
    & all(S, sprite,
        all(T1, id(tag), all(T2, id(tag),
            holds(map.has(tags(S), T1) and map.has(tags(S), T2) and name(map.get(tags(S), T1)) == name(map.get(tags(S), T2)))
            => holds(T1 == T2)))).
evidence := [universal, universal].
```

### INV-ASE-404 — Tile references in range

- **Statement:** Every `TileCell.index()` of every tilemap is less than the tile count of the tileset of the tilemap layer that owns the cel.
- **Verification:** property

```formal
statement := all(S, sprite,
        all(C, id(cel), all(M, id(tilemap),
            holds(map.has(cels(S), C) and map.has(tilemaps(S), M) and content(map.get(cels(S), C)) == Tilemap(M))
            => all(J, u32,
                holds(J < array.len(cells(map.get(tilemaps(S), M))))
                => holds(index(array.at(cells(map.get(tilemaps(S), M)), J))
                         < case(kind(map.get(layers(S), layer(map.get(cels(S), C)))),
                                [ Tilemap(Ts) => array.len(tiles(map.get(tilesets(S), Ts))), _ => 0 ])))))).
evidence := universal.
```

### INV-ASE-407 — Tilemap ownership

- **Statement:** Every `Tilemap` entity of `Sprite.tilemaps` is the content of exactly one tilemap cel, and that cel's layer is a `LayerKind::Tilemap` layer. A tilemap is created only by `cmd:tilemap.create` or `cmd:layer.convert_to_tilemap`, and is removed with its cel.
- **Verification:** property

```formal
statement := all(S, sprite,
        all(M, id(tilemap),
            holds(map.has(tilemaps(S), M))
            => holds(array.count(map.values(cels(S)), Q => content(Q) == Tilemap(M)) == 1
                     and array.all(map.values(cels(S)), Q => (content(Q) == Tilemap(M) and case(kind(map.get(layers(S), layer(Q))), [Tilemap(_) => true, _ => false])) or content(Q) \== Tilemap(M)))))
    & all(X, ase_tilemap_transition_case,
        all(M, id(tilemap),
            (holds(map.has(tilemaps(case(cmd.apply(state(X), command(X)), [Ok(P) => sprite_of(fst(P), document(X), sprite(X)), Err(_) => sprite_of(state(X), document(X), sprite(X))])), M) and (\+ map.has(tilemaps(sprite_of(state(X), document(X), sprite(X))), M)))
             => holds(ase.command_name(command(X)) == "tilemap.create" or ase.command_name(command(X)) == "layer.convert_to_tilemap"))
            & (holds(map.has(tilemaps(sprite_of(state(X), document(X), sprite(X))), M) and (\+ map.has(tilemaps(case(cmd.apply(state(X), command(X)), [Ok(P) => sprite_of(fst(P), document(X), sprite(X)), Err(_) => sprite_of(state(X), document(X), sprite(X))])), M)))
               => holds(array.count(map.values(cels(case(cmd.apply(state(X), command(X)), [Ok(P) => sprite_of(fst(P), document(X), sprite(X)), Err(_) => sprite_of(state(X), document(X), sprite(X))]))), Q => content(Q) == Tilemap(M)) == 0)))).
evidence := [universal, universal].
```

### INV-ASE-408 — Background colour

- **Statement:** `Layer.background_colour` is `Some` exactly when `Layer.flags.background` is true, and the colour is in the sprite's colour mode.
- **Verification:** property

```formal
statement := all(S, sprite,
        all(L, id(layer),
            holds(map.has(layers(S), L))
            => holds(option.is_some(background_colour(map.get(layers(S), L))) == background(flags(map.get(layers(S), L)))
                     and case(background_colour(map.get(layers(S), L)), [Some(V) => pixel_value.in_mode(colour_mode(S), V), None() => true])))).
evidence := universal.
```

## 12. Requirements

### REQ-ASE-400 — One sprite is the raster container of frames, layers and cels

- **Statement:** A sprite is one value holding its frames, layer tree, cels, tilemaps, tilesets, tags, slices, grid,
  guides, palette and user data. Every operation of part C takes and returns a sprite through the document, and no
  operation reads any other sprite or any document state.
- **Priority:** must

#### AC-ASE-400.1 — Sprite encoding contains every field of type:Sprite

- **Criterion:** Encoding a sprite with each collection non-empty and decoding it returns an equal value. The decoded value has
  the same id for every entity. Equality holds for 1000 generated sprites.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, gen.SpriteWithEveryCollection)].
forward := [qry:sprite.encode].
backward := [cmd:sprite.import].
expect := [decoded_sprite == original_sprite, sprite.ids_of(decoded_sprite) == sprite.ids_of(original_sprite), mismatches == 0].
```

#### AC-ASE-400.2 — Transition on a sprite does not read other documents

- **Criterion:** For each command of part C, the output for a document is the same when every other document of the project is
  removed. Verified for every command in this part with 100 generated states each.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase.part_c_command_kind,
        all(C, ase_command_state_case,
            holds(ase.command_kind(command(C)) == K
                  and ase.document_output(state(C), command(C), document(C))
                      == ase.document_output(ase.only_document(state(C), document(C)), command(C), document(C))))).
evidence := sampled_each(gen.PartCCommandState, 100).
```

### REQ-ASE-401 — Every entity has an id with its prefix and is never reused

- **Statement:** Sprites, frames, layers, cels, tilemaps, tilesets, tags, slices and guides carry `Id<T>` values from DATA.
  A deleted id is never allocated again in the project, including after undo (ADR-0152).
- **Priority:** must

#### AC-ASE-401.1 — Ids allocated by create commands are unique across undo

- **Criterion:** After 500 random create-and-undo sequences followed by creation of 500 entities, all ids allocated
  across the sequence are distinct, and each id's text form starts with the prefix of its type in `data-model/prefixes.md`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, ase_create_and_undo_sequence_case,
        holds((\+ array.has_repeat(cmd.allocated_ids(state(R), commands(R))))
              and array.all(cmd.allocated_ids(state(R), commands(R)), X => str.starts_with(id.to_text(X), id.prefix_of(X))))).
evidence := sampled(gen.CreateAndUndoSequence, 500).
```

### REQ-ASE-402 — Reference fields are ids and deletion follows one cascade table

- **Statement:** Every reference between entities of part C is an id. When the target of a reference is deleted, the
  reference is handled by the rule of §15 of this file: cascade, nullify or reject, as stated for each reference field.
- **Priority:** must

#### AC-ASE-402.1 — Dangling references are not produced by any command

- **Criterion:** After any sequence of 2000 random part-C commands on generated sprites, `qry:sprite.validate` reports zero issues.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, ase_command_sequence_case,
        holds(case(qry:sprite.validate(sprite(S), cmd.state_before(state(S), commands(S), array.len(commands(S)))),
                   [ Ok(Is) => array.len(Is) == 0, Err(_) => false ]))).
evidence := sampled(gen.PartCCommandSequence, 2000).
```

### REQ-ASE-403 — User data is present on every entity that carries it

- **Statement:** Sprite, frame, layer, cel, tag, slice and tileset carry one `UserData` value. User data is written only by the owning entity's property command (`cmd:sprite.set_properties`,
  `cmd:frame.set_user_data`, `cmd:layer.set_properties`, `cmd:cel.set_properties`, `cmd:tag.set_properties`,
  `cmd:slice.set_properties`, `cmd:tileset.set_properties`), and is preserved by every other command that copies the entity.
- **Priority:** must

#### AC-ASE-403.1 — User data survives duplication and undo

- **Criterion:** For 200 generated entities with random user data, duplicating and then undoing the duplication leaves the original entity's
  user data byte-equal to its value before duplication, and the duplicate has equal user data to the original.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, ase_entity_with_user_data_case,
        holds(entity.user_data(history.undone_state(entity.duplicated_state(state(E), replica(E), entity(E)), actor(E), document(E)), entity(E))
              == entity.user_data(state(E), entity(E))
              and entity.user_data(entity.duplicated_state(state(E), replica(E), entity(E)), entity.copy_id(state(E), replica(E), entity(E)))
                  == entity.user_data(state(E), entity(E)))).
evidence := sampled(gen.EntityWithUserData, 200).
```

### REQ-ASE-404 — Value limits are enforced at every boundary

- **Statement:** Every numeric or text field of part C has the limit stated in its file. A payload or a decoded value that violates the limit
  is rejected before any state changes, with the error code named by the file.
- **Priority:** must

#### AC-ASE-404.1 — Out-of-range values are rejected with the named code

- **Criterion:** For each limit stated in part C, a value one above or below the bound is rejected with the named code, and a value on the bound is accepted. Checked for every limit in parts C files by table test.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(L, ase.part_c_limit,
        holds(ase.outside_bound_call(L) == Err(ase.limit_code(L))
              and case(ase.on_bound_call(L), [Ok(_) => true, Err(_) => false]))).
evidence := exhaustive.
```

## 13. Errors and test identifiers

The error codes of this area are in `errors.md`. The test identifiers of this file are:

### TEST-ASE-400 — Structural consistency of generated sprites

- **Verifies:** INV-ASE-400, INV-ASE-401, INV-ASE-402, INV-ASE-403, INV-ASE-404, INV-ASE-407, INV-ASE-408
- **Method:** Generate 10,000 sprites by random command sequences of part C (seeded by `Seed::derive("ase.structure")`) and assert the seven invariants after every transition.

### TEST-ASE-401 — Round trip of the sprite value

- **Verifies:** AC-ASE-400.1
- **Method:** Encode and decode 1000 generated sprites and compare with `PartialEq`.

### TEST-ASE-402 — Transition independence from other documents

- **Verifies:** AC-ASE-400.2
- **Method:** For each command, run 100 generated states with and without other documents present and compare outputs.

### TEST-ASE-403 — Id uniqueness across undo

- **Verifies:** AC-ASE-401.1
- **Method:** Run the random create-and-undo sequence of the criterion and collect every allocated id.

### TEST-ASE-404 — Reference integrity after random commands

- **Verifies:** AC-ASE-402.1
- **Method:** 2000 random commands per run, `qry:sprite.validate` after each, zero issues required.

### TEST-ASE-405 — User data round trip through duplicate and undo

- **Verifies:** AC-ASE-403.1
- **Method:** Duplicate and undo for 200 generated entities and compare user data.

### TEST-ASE-406 — Limits table test

- **Verifies:** AC-ASE-404.1
- **Method:** For every limit in the part-C files, test the bound value (accepted) and the bound plus one and minus one (rejected with the code).

## 14. Terms

- **Sprite** (`term:sprite`): The pixel editor-compatible raster container of frames, layers and cels in one document.
- **Frame** (`term:frame`): One time step of a sprite; its position in `frame_order` is its index.
- **Layer** (`term:layer`): One element of the stacking tree of a sprite: an image layer, a group or a tilemap layer.

## 15. Reference deletion rules

Every reference field of part C, the rule applied when its target is deleted, and the file that owns the command.

| Reference field | Target | When the target is deleted | Owner file |
|---|---|---|---|
| `Cel.layer` | `Layer` | Cascade: every cel of the layer is deleted (and its linked dependants are re-homed, cels.md §5.3) | layers.md §4 |
| `Cel.frame` | `Frame` | Cascade: every cel at the frame is deleted | frames.md §3 |
| `CelContent::Linked(t)` | `Cel` | Re-home: the lowest-frame linked cel of the same layer becomes the image holder; if none, the reference is removed (cels.md §5.3) | cels.md §5 |
| `CelContent::Tilemap(t)` | `Tilemap` | Not deletable while a cel refers to it; deleting the cel deletes the tilemap | cels.md §6 |
| `Layer.kind` `Tilemap { tileset }` | `Tileset` | Reject: `err:tileset.in_use` | tilemaps/tilesets.md §4 |
| `TileCell.index()` | `Tileset` tiles | Not a reference deletion: tile removal re-maps indices (tilemaps/tilesets.md §5.2) | tilemaps/tilesets.md §5 |
| `Tag.from`, `Tag.to` | `Frame` | The tag keeps the surviving frames that lay between its old ends; `from` and `to` become the first and last of them; a tag with no such survivor is deleted (frames.md §5.1) | frames.md §5 |
| `Slice.keys` key | `Frame` | The key is deleted; a slice whose last key is deleted is deleted | slices.md §2 |
| `Layer.children` member | `Layer` | Cascade through the group (deleting a group deletes its descendants) | layers.md §4 |
| `CelContent::Tilemap(t)` | `Tilemap` | Deleting the cel deletes the tilemap (INV-ASE-407) | cels.md §6 |

Reference fields that name entities of other owners (`Sprite.palette`, `Cel` pixel values, `Id<Document>`)
follow the owner's rules; part C defines none.

### 15.1 Structure rule names

`qry:sprite.validate` reports a closed set of rule names. `type:StructureRule` is that set: one name per invariant of §11
(INV-ASE-400 to INV-ASE-404, INV-ASE-407 and INV-ASE-408) and one name per reference rule of the table above.

### type:StructureRule

- **Owner:** ASE

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StructureRule {
    Inv400, Inv401, Inv402, Inv403, Inv404, Inv407, Inv408,   // INV-ASE-400..404, 407, 408
    RefCelLayer,         // Cel.layer, cascade (layers.md §4)
    RefCelFrame,         // Cel.frame, cascade (frames.md §3)
    RefLinkHolder,       // CelContent::Linked, re-home (cels.md §5.3)
    RefTilemapCel,       // CelContent::Tilemap, deleted with its cel (cels.md §6)
    RefTileset,          // LayerKind::Tilemap tileset, reject (tilesets.md §5)
    RefTagFrame,         // Tag.from / Tag.to (frames.md §5)
    RefSliceFrame,       // Slice key frame (slices.md §2)
    RefChild,            // Layer.children member (layers.md §4)
}

impl StructureRule {
    /// The string written into StructureIssue.rule: "INV-ASE-400" ... "INV-ASE-408" for the invariants, and
    /// "REF-ASE-CEL-LAYER", "REF-ASE-CEL-FRAME", "REF-ASE-LINK-HOLDER", "REF-ASE-TILEMAP-CEL", "REF-ASE-TILESET",
    /// "REF-ASE-TAG-FRAME", "REF-ASE-SLICE-FRAME", "REF-ASE-CHILD" for the reference rules.
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Inv400 => "INV-ASE-400",   Self::Inv401 => "INV-ASE-401",
            Self::Inv402 => "INV-ASE-402",   Self::Inv403 => "INV-ASE-403",
            Self::Inv404 => "INV-ASE-404",   Self::Inv407 => "INV-ASE-407",
            Self::Inv408 => "INV-ASE-408",
            Self::RefCelLayer => "REF-ASE-CEL-LAYER",
            Self::RefCelFrame => "REF-ASE-CEL-FRAME",
            Self::RefLinkHolder => "REF-ASE-LINK-HOLDER",
            Self::RefTilemapCel => "REF-ASE-TILEMAP-CEL",
            Self::RefTileset => "REF-ASE-TILESET",
            Self::RefTagFrame => "REF-ASE-TAG-FRAME",
            Self::RefSliceFrame => "REF-ASE-SLICE-FRAME",
            Self::RefChild => "REF-ASE-CHILD",
        }
    }
}
```

The string set is closed: `as_str` is injective over the seven invariant names and the eight reference names above, and no other string is
ever reported.

## 16. Terms used by this file

The terms `term:sprite`, `term:frame` and `term:layer` are defined once, in §14. Errors referenced in this file are defined in `errors.md`.

## 17. Generated cases of the criteria

Each type below is the whole generated case that one criterion of part C quantifies over (`traceability/mechanical-forms.md` section 10.2): a record whose fields are the values a generator draws, read by the accessors of the criterion blocks (`state(Case)`, `layer(Case)`). A finite enum is the finite domain of an `exhaustive` or `sampled_each` stratum. The generators `gen.<Name>` are test infrastructure and stay undefined.

### type:AseAnchorAndInsetsCase

- **Owner:** ASE

```rust
pub struct AseAnchorAndInsetsCase {
    pub anchor: Anchor,
    pub document: Id<Document>,
    pub new_size: SpriteSize,
    pub placement: CanvasPlacement,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseBackgroundCelCase

- **Owner:** ASE

```rust
pub struct AseBackgroundCelCase {
    pub document: Id<Document>,
    pub frame: Id<Frame>,
    pub layer: Id<Layer>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
    pub x: i32,
    pub y: i32,
}
```

### type:AseBackgroundWriteCase

- **Owner:** ASE

```rust
pub struct AseBackgroundWriteCase {
    pub document: Id<Document>,
    pub frame: Id<Frame>,
    pub layer: Id<Layer>,
    pub origin: Position,
    pub pixels: PixelBuffer,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseBlockMoveCase

- **Owner:** ASE

```rust
pub struct AseBlockMoveCase {
    pub document: Id<Document>,
    pub frames: FrameRange,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseCommandClass

- **Owner:** ASE

```rust
pub enum AseCommandClass { Sprite, Frame, Layer, Cel, Tag, Slice, GridGuide, Tileset, Tilemap, Onion, Playback }
```

### type:AseCommandSequenceCase

- **Owner:** ASE

```rust
pub struct AseCommandSequenceCase {
    pub commands: Vec<Command>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseCommandStateCase

- **Owner:** ASE

```rust
pub struct AseCommandStateCase {
    pub command: Command,
    pub document: Id<Document>,
    pub state: AppState,
}
```

### type:AseCreateAndUndoSequenceCase

- **Owner:** ASE

```rust
pub struct AseCreateAndUndoSequenceCase {
    pub commands: Vec<Command>,
    pub state: AppState,
}
```

### type:AseCreateOrDuplicateCase

- **Owner:** ASE

```rust
pub struct AseCreateOrDuplicateCase {
    pub background: Option<PixelValue>,
    pub colour_mode: ColorMode,
    pub document: Id<Document>,
    pub name: SpriteName,
    pub pixel_ratio: PixelRatio,
    pub replica: ReplicaId,
    pub size: SpriteSize,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseCreatePayloadDerivedFalseCase

- **Owner:** ASE

```rust
pub struct AseCreatePayloadDerivedFalseCase {
    pub blend: BlendMode,
    pub document: Id<Document>,
    pub flags: LayerFlags,
    pub kind: LayerKind,
    pub layer: Id<Layer>,
    pub name: LayerName,
    pub opacity: u8,
    pub patch: LayerPatch,
    pub placement: LayerPlacement,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseCreatePayloadDerivedTrueCase

- **Owner:** ASE

```rust
pub struct AseCreatePayloadDerivedTrueCase {
    pub blend: BlendMode,
    pub document: Id<Document>,
    pub flags: LayerFlags,
    pub kind: LayerKind,
    pub layer: Id<Layer>,
    pub name: LayerName,
    pub opacity: u8,
    pub patch: LayerPatch,
    pub placement: LayerPlacement,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseDerivedLayerDuplicateCase

- **Owner:** ASE

```rust
pub struct AseDerivedLayerDuplicateCase {
    pub document: Id<Document>,
    pub layer: Id<Layer>,
    pub placement: LayerPlacement,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseEntityWithUserDataCase

- **Owner:** ASE

```rust
pub struct AseEntityWithUserDataCase {
    pub actor: ActorId,
    pub document: Id<Document>,
    pub entity: AseUserDataEntity,
    pub replica: ReplicaId,
    pub state: AppState,
}
```

### type:AseFrameOpCase

- **Owner:** ASE

```rust
pub struct AseFrameOpCase {
    pub at_index: u32,
    pub count: u16,
    pub document: Id<Document>,
    pub frames: FrameRange,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
    pub to_index: u32,
}
```

### type:AseGridSettingCase

- **Owner:** ASE

```rust
pub struct AseGridSettingCase {
    pub actor: ActorId,
    pub cell: Option<GridCell>,
    pub colour: Option<Rgba8>,
    pub document: Id<Document>,
    pub origin: Position,
    pub snap: Option<bool>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
    pub visible: Option<bool>,
}
```

### type:AseGroupOrTilemapLayerCase

- **Owner:** ASE

```rust
pub struct AseGroupOrTilemapLayerCase {
    pub document: Id<Document>,
    pub frame: Id<Frame>,
    pub layer: Id<Layer>,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseGroupingCase

- **Owner:** ASE

```rust
pub struct AseGroupingCase {
    pub document: Id<Document>,
    pub group_name: LayerName,
    pub layers: Vec<Id<Layer>>,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseGuideMutationSequenceCase

- **Owner:** ASE

```rust
pub struct AseGuideMutationSequenceCase {
    pub commands: Vec<Command>,
    pub document: Id<Document>,
    pub guide: Id<Guide>,
    pub position: i32,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseGuideSequenceCase

- **Owner:** ASE

```rust
pub struct AseGuideSequenceCase {
    pub document: Id<Document>,
    pub orientation: Orientation,
    pub position: i32,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseInvalidLayerNameCase

- **Owner:** ASE

```rust
pub struct AseInvalidLayerNameCase {
    pub blend: BlendMode,
    pub document: Id<Document>,
    pub flags: LayerFlags,
    pub kind: LayerKind,
    pub name: LayerName,
    pub opacity: u8,
    pub placement: LayerPlacement,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseLayerKindTag

- **Owner:** ASE

```rust
pub enum AseLayerKindTag { Image, Group, Tilemap }
```

### type:AseNewSpriteCase

- **Owner:** ASE

```rust
pub struct AseNewSpriteCase {
    pub background: Option<PixelValue>,
    pub colour_mode: ColorMode,
    pub document: Id<Document>,
    pub name: SpriteName,
    pub pixel_ratio: PixelRatio,
    pub replica: ReplicaId,
    pub size: SpriteSize,
    pub state: AppState,
}
```

### type:AseNonImageKindTag

- **Owner:** ASE

```rust
pub enum AseNonImageKindTag { Group, Tilemap }
```

### type:AseOpacityBlendCase

- **Owner:** ASE

```rust
pub struct AseOpacityBlendCase {
    pub document: Id<Document>,
    pub frame: Id<Frame>,
    pub layer: Id<Layer>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
    pub x: i32,
    pub y: i32,
}
```

### type:AsePixelSequenceCase

- **Owner:** ASE

```rust
pub struct AsePixelSequenceCase {
    pub commands: Vec<Command>,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseRandomCanvasPlacementCase

- **Owner:** ASE

```rust
pub struct AseRandomCanvasPlacementCase {
    pub document: Id<Document>,
    pub placement: CanvasPlacement,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseRandomDeletionCase

- **Owner:** ASE

```rust
pub struct AseRandomDeletionCase {
    pub document: Id<Document>,
    pub frames: FrameRange,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseRandomImageLayerCase

- **Owner:** ASE

```rust
pub struct AseRandomImageLayerCase {
    pub document: Id<Document>,
    pub fill: PixelValue,
    pub layer: Id<Layer>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseRandomInsertionCase

- **Owner:** ASE

```rust
pub struct AseRandomInsertionCase {
    pub blend: BlendMode,
    pub document: Id<Document>,
    pub flags: LayerFlags,
    pub kind: LayerKind,
    pub name: LayerName,
    pub opacity: u8,
    pub placement: LayerPlacement,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseRandomLayerFlagsCase

- **Owner:** ASE

```rust
pub struct AseRandomLayerFlagsCase {
    pub document: Id<Document>,
    pub layer: Id<Layer>,
    pub patch: LayerPatch,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseRandomLayerStateCase

- **Owner:** ASE

```rust
pub struct AseRandomLayerStateCase {
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseRandomMoveCase

- **Owner:** ASE

```rust
pub struct AseRandomMoveCase {
    pub actor: ActorId,
    pub document: Id<Document>,
    pub layer: Id<Layer>,
    pub placement: LayerPlacement,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseRandomTagCase

- **Owner:** ASE

```rust
pub struct AseRandomTagCase {
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
    pub tag: Id<Tag>,
}
```

### type:AseRandomTreeCase

- **Owner:** ASE

```rust
pub struct AseRandomTreeCase {
    pub document: Id<Document>,
    pub layer: Id<Layer>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseRandomVisibilitySpriteCase

- **Owner:** ASE

```rust
pub struct AseRandomVisibilitySpriteCase {
    pub document: Id<Document>,
    pub frame: Id<Frame>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseRasterLayerCase

- **Owner:** ASE

```rust
pub struct AseRasterLayerCase {
    pub document: Id<Document>,
    pub name: LayerName,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseResizeCase

- **Owner:** ASE

```rust
pub struct AseResizeCase {
    pub anchor: Anchor,
    pub document: Id<Document>,
    pub new_size: SpriteSize,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseSelectionResizeCase

- **Owner:** ASE

```rust
pub struct AseSelectionResizeCase {
    pub anchor: Anchor,
    pub document: Id<Document>,
    pub new_size: SpriteSize,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseSetPropertiesPatchCase

- **Owner:** ASE

```rust
pub struct AseSetPropertiesPatchCase {
    pub blend: BlendMode,
    pub document: Id<Document>,
    pub flags: LayerFlags,
    pub kind: LayerKind,
    pub layer: Id<Layer>,
    pub name: LayerName,
    pub opacity: u8,
    pub patch: LayerPatch,
    pub placement: LayerPlacement,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseSiblingSetCase

- **Owner:** ASE

```rust
pub struct AseSiblingSetCase {
    pub document: Id<Document>,
    pub group_name: LayerName,
    pub layers: Vec<Id<Layer>>,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseSliceDeletionCase

- **Owner:** ASE

```rust
pub struct AseSliceDeletionCase {
    pub actor: ActorId,
    pub document: Id<Document>,
    pub slice: Id<Slice>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseSliceKeyInputCase

- **Owner:** ASE

```rust
pub struct AseSliceKeyInputCase {
    pub document: Id<Document>,
    pub frame: Id<Frame>,
    pub key: SliceKeyInput,
    pub slice: Id<Slice>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseSliceKeyOpCase

- **Owner:** ASE

```rust
pub struct AseSliceKeyOpCase {
    pub document: Id<Document>,
    pub frame: Id<Frame>,
    pub key: SliceKeyInput,
    pub slice: Id<Slice>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseSliceKeySetCase

- **Owner:** ASE

```rust
pub struct AseSliceKeySetCase {
    pub document: Id<Document>,
    pub slice: Id<Slice>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseSliceListCase

- **Owner:** ASE

```rust
pub struct AseSliceListCase {
    pub document: Id<Document>,
    pub frame: Id<Frame>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseSliceNameCase

- **Owner:** ASE

```rust
pub struct AseSliceNameCase {
    pub colour: Rgba8,
    pub document: Id<Document>,
    pub frame: Id<Frame>,
    pub key: SliceKeyInput,
    pub name: SliceName,
    pub patch: SlicePatch,
    pub replica: ReplicaId,
    pub slice: Id<Slice>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
    pub user_data: UserData,
}
```

### type:AseSnapCase

- **Owner:** ASE

```rust
pub struct AseSnapCase {
    pub document: Id<Document>,
    pub point: (f64, f64),
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseSpriteCase

- **Owner:** ASE

```rust
pub struct AseSpriteCase {
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseSpriteWithDerivedLayerCase

- **Owner:** ASE

```rust
pub struct AseSpriteWithDerivedLayerCase {
    pub document: Id<Document>,
    pub placement: CanvasPlacement,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseSpriteWithReferenceLayersCase

- **Owner:** ASE

```rust
pub struct AseSpriteWithReferenceLayersCase {
    pub document: Id<Document>,
    pub frame: Id<Frame>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseSpriteWithoutDerivedLayerCase

- **Owner:** ASE

```rust
pub struct AseSpriteWithoutDerivedLayerCase {
    pub document: Id<Document>,
    pub placement: CanvasPlacement,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseSubtreeCase

- **Owner:** ASE

```rust
pub struct AseSubtreeCase {
    pub document: Id<Document>,
    pub layer: Id<Layer>,
    pub placement: LayerPlacement,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseTagDeletionCase

- **Owner:** ASE

```rust
pub struct AseTagDeletionCase {
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
    pub tag: Id<Tag>,
}
```

### type:AseTagInsertionCase

- **Owner:** ASE

```rust
pub struct AseTagInsertionCase {
    pub at_index: u32,
    pub count: u16,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
    pub tag: Id<Tag>,
}
```

### type:AseTagNameCase

- **Owner:** ASE

```rust
pub struct AseTagNameCase {
    pub colour: Option<Rgba8>,
    pub direction: TagDirection,
    pub document: Id<Document>,
    pub frames: FrameRange,
    pub name: TagName,
    pub patch: TagPatch,
    pub repeat: u16,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
    pub tag: Id<Tag>,
    pub user_data: UserData,
}
```

### type:AseTilemapTransitionCase

- **Owner:** ASE

```rust
pub struct AseTilemapTransitionCase {
    pub command: Command,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseTilesetOrTilemapSpriteCase

- **Owner:** ASE

```rust
pub struct AseTilesetOrTilemapSpriteCase {
    pub document: Id<Document>,
    pub placement: CanvasPlacement,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseWriteCelCase

- **Owner:** ASE

```rust
pub struct AseWriteCelCase {
    pub document: Id<Document>,
    pub frame: Id<Frame>,
    pub layer: Id<Layer>,
    pub origin: Position,
    pub pixels: PixelBuffer,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:AseUserDataEntity

- **Owner:** ASE

```rust
pub enum AseUserDataEntity {
    Sprite(Id<Sprite>), Frame(Id<Frame>), Layer(Id<Layer>), Cel(Id<Cel>), Tag(Id<Tag>), Slice(Id<Slice>), Tileset(Id<Tileset>),
}
```

The entities that carry user data (§10): the sprite, a frame, a layer, a cel, a tag, a slice and a tileset, the owners of the `set_user_data` and `set_properties` commands listed there.
