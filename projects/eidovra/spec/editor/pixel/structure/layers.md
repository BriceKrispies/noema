# Layers, groups, background and reference layers

Owner: PXL (part C). Defines the layer commands `cmd:layer.*` and queries `qry:layer.*`, the layer tree
rules, the background and reference layer semantics, and the blend and opacity of layers. The types
`Layer`, `LayerKind`, `LayerFlags` and `LayerName` are defined in `types.md` §5.

pixel editor references: the Layers documentation page (`https://www.pixel-editor.org/docs/layers/`: layer types background,
transparent, group and tilemap; options name, visible, locked, continuous; the move, copy and group pages are linked
from it and were not readable on 2026-12-07). The file format layer flags (visible, editable, lock movement,
background, prefer linked cels, group collapsed, reference) and the layer blend mode codes are from the
pixel editor file format specification `https://github.com/pixel-editor/pixel-editor/blob/main/docs/pxl-file-specs.md`.
Decisions the documentation does not state are marked **decision** and given a rationale.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.layer_count_max` | `4096` | layers | `REQ-PXL-411` |
| `limit.layer_name_max` | `128` | bytes | `REQ-PXL-415` |
| `limit.layer_group_members_max` | `1024` | layers | `REQ-PXL-421` |

## 1. Tree rules

1. The sprite has one ordered tree of layers. `Sprite.root_layers` is the bottom-first order of top-level
   layers. Each group's `children` is its bottom-first order.
2. Stacking order is the order used for compositing: lower index first, higher index drawn on top
   (`raster/compositing.md` §8.7 for groups).
3. A group holds layers of any kind except a background layer (layers.md §3) and a group may be empty.
4. A layer's depth is the number of groups above it. Depth is derived; it is never stored.
5. Nothing is stored for a parent. `qry:layer.tree` reports parents (§2.3).

## 2. Commands and queries

### cmd:layer.create — Create a layer

- **Satisfies:** REQ-PXL-410, REQ-PXL-411, REQ-PXL-412
- **Gating:** REQ-PXL-410, REQ-PXL-411, REQ-PXL-412, REQ-PXL-415, REQ-PXL-424, REQ-PXL-497
- **Effects:** none
- **Limits:** limit.layer_count_max, limit.layer_name_max
- **Generator:** gen.LayerCreate
- **Payload:** `LayerCreate { document: Id<Document>, sprite: Id<Sprite>, kind: LayerKind, name: LayerName, placement: LayerPlacement, flags: LayerFlags, opacity: u8, blend: BlendMode }`. `flags.derived` must be false and `flags.background` must be false (`err:layer.invalid_property` otherwise, `types.md` §5 `LayerFlags`; a background exists only through `cmd:layer.convert_background`, which stores its colour, so `LayerCreate` has no colour field). `flags.reference` true on a kind other than `Image` is `err:layer.reference_requires_image`. Every other flag, including `locked` and `movement_locked`, is accepted as given. `LayerPlacement` is `Root { above: Option<Id<Layer>> }` or `InGroup { group: Id<Layer>, above: Option<Id<Layer>> }`, where `above: None` means the top of the list. `kind: LayerKind::Tilemap { tileset }` requires the tileset to exist and to have the sprite's colour mode (tilemaps/tilesets.md §2). `BlendMode` is RAS's. The payload is validated before any change.
- **Result:** `LayerReceipt { layer: Id<Layer>, parent: Option<Id<Layer>>, index_in_parent: u32 }`.
- **Errors:** err:sprite.not_found, err:layer.invalid_name, err:layer.invalid_property, err:layer.not_group, err:layer.limit_exceeded, err:layer.reference_requires_image, err:layer.tileset_not_found, err:layer.tileset_mode_mismatch, err:layer.invalid_placement, err:document.not_found, err:validate.id_exhausted
- **Undo:** Undoable as one history entry. Undo removes the layer. Redo recreates it with the same id.
- **Surfaces:** UI: `ui:panel.timeline` "New layer" button and `ui:menu.layer.new` (Shift+N, `timeline/index.md` §3); MCP tool `layer_create`; CLI `eidovra layer create`.

**Semantics.** The new layer has no cels. Cels are created later (cels.md §3). A new image layer's pixels are
created when the first cel is created. A layer created with `kind = Group` holds no children. For a payload with `kind = Image`, `placement = Root { above: None }`, `opacity = 255`, `blend = Normal` and flags that set only
`visible`, the command produces the state of `sprite_add_raster_layer` (`pure-functions.md` §3). That function is the one
`cmd:bake.raster_detach` calls (REQ-PXL-579).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-410` |
| 3 | `layer.name_invalid(Name)` | `err:layer.invalid_name` | `REQ-PXL-415`, `AC-PXL-415.1` |
| 4 | `flags.derived(Flags) or flags.background(Flags)` | `err:layer.invalid_property` | `AC-PXL-410.2`, `AC-PXL-410.3` |
| 5 | `layer.placement_group_not_group(State, Document, Sprite, Placement)` | `err:layer.not_group` | `REQ-PXL-410` |
| 6 | `layer.total(State, Document, Sprite) >= limit.layer_count_max` | `err:layer.limit_exceeded` | `REQ-PXL-411`, `AC-PXL-411.1` |
| 7 | `flags.reference(Flags) and \+ layer.kind_is_image(Kind)` | `err:layer.reference_requires_image` | `AC-PXL-410.3`, `AC-PXL-424.2` |
| 8 | `layer.tileset_missing(State, Document, Sprite, Kind)` | `err:layer.tileset_not_found` | `REQ-PXL-560` |
| 9 | `layer.tileset_mode_differs(State, Document, Sprite, Kind)` | `err:layer.tileset_mode_mismatch` | `REQ-PXL-560` |
| 10 | `layer.placement_invalid(State, Document, Sprite, Placement)` | `err:layer.invalid_placement` | `REQ-PXL-410` |
| 11 | `id.exhausted(State, Replica, 1)` | `err:validate.id_exhausted` | `REQ-PXL-401` |
| 12 | `true` | `ok(layer.created_state(State, Replica, Document, Sprite, Kind, Name, Placement, Flags, Opacity, Blend), layer.created_receipt(State, Replica, Document, Sprite, Placement), [])` | `REQ-PXL-410`, `REQ-PXL-412` |

Row 11 is the id check of `sprite.md` section 1: `id.exhausted(State, Replica, N)` holds when the counter of `Replica` plus `N` minus one reaches `limit.id_counter_max`. The new layer takes one id.

The rows follow the `Errors` line after the document and sprite checks, which `AC-PXL-497.2` puts first. `Placement` is the `LayerPlacement` of the payload, `Kind` its `LayerKind`, `Flags` its `LayerFlags`. The predicates name what the prose says: `layer.name_invalid(N)` holds when `N` is shorter than 1 byte or longer than `limit.layer_name_max` bytes, or has a byte of U+0000..U+001F or U+007F (`REQ-PXL-415`); `layer.count` counts the groups and the layers of the sprite (`REQ-PXL-411`). The new layer's id and `Replica` come from `alloc_authored` (`REQ-PXL-410`). The row 2 check is the sprite check of the part C commands, and a sprite that is absent from an open document is reported there.

```noema gen.LayerCreate
def gen.LayerCreate :: u64 -> u64 -> id(document) -> id(sprite) -> layer_create.
gen.LayerCreate(Seed, Case, Document, Sprite) :=
    LayerCreate(Document, Sprite, Image(),
        LayerName(str.printable_ascii(seed.derive(Seed, "name"), Case, rand.range(seed.derive(Seed, "name_len"), Case, 1, limit.layer_name_max))),
        Root(None()),
        LayerFlags(true, false, false, false, false, rand.pick(seed.derive(Seed, "derived"), Case, [true, false]), false, false, false),
        rand.range(seed.derive(Seed, "opacity"), Case, 0, 255),
        Normal()).
```

The state that `cmd:layer.create` builds for a payload that passes the rows of its table is the following. The new layer's id is the first
id of `alloc.sequence` for `Replica` (`data-model/identity.md` section 4.1). The new layer is inserted into the list of its placement, after the layer
`above` (`above: None` appends it at the top of the list); a group placement adds it to the `children` of the group. A layer is never placed above
a layer that is not in that list (`layer.placement_invalid`).

```noema layer.create
def layer.name_text :: layer_name -> str.
layer.name_text(LayerName(N)) := N.

def layer.name_invalid :: layer_name -> bool.
layer.name_invalid(Name) :=
    T is layer.name_text(Name),
    ( ( str.byte_len(T) < 1 or str.byte_len(T) > limit.layer_name_max ) -> true ; sprite.name_has_control(T, 0) ).

def flags.derived :: layer_flags -> bool.
flags.derived(F) := derived(F).

def flags.background :: layer_flags -> bool.
flags.background(F) := background(F).

def flags.reference :: layer_flags -> bool.
flags.reference(F) := reference(F).

def layer.vacant :: id(layer) -> layer.
layer.vacant(L) :=
    Layer(L, LayerName(""), Image(), LayerFlags(false, false, false, false, false, false, false, false, false),
          255, Normal(), None(), [], user_data.empty()).

def layer.of :: app_state -> id(document) -> id(sprite) -> id(layer) -> layer.
layer.of(S, D, Sp, L) :=
    case(layer.lookup(S, D, Sp, L), [ Some(Ly) => Ly, None() => layer.vacant(L) ]).

def layer.total :: app_state -> id(document) -> id(sprite) -> int.
layer.total(S, D, Sp) := case(sprite.lookup(S, D, Sp), [ Some(X) => layer.count_in(X), None() => 0 ]).

def layer.is_locked :: app_state -> id(document) -> id(sprite) -> id(layer) -> bool.
layer.is_locked(S, D, Sp, L) := locked(flags(layer.of(S, D, Sp, L))).

def layer.kind_is_group :: layer_kind -> bool.
layer.kind_is_group(K) := case(K, [ Group() => true, Image() => false, Tilemap(_) => false, Adjustment() => false, Clone() => false, Smart() => false, Vector() => false, Text() => false, Mask(_) => false ]).

def layer.kind_is_image :: layer_kind -> bool.
layer.kind_is_image(K) := case(K, [ Image() => true, Group() => false, Tilemap(_) => false, Adjustment() => false, Clone() => false, Smart() => false, Vector() => false, Text() => false, Mask(_) => false ]).

def layer.is_group :: app_state -> id(document) -> id(sprite) -> id(layer) -> bool.
layer.is_group(S, D, Sp, L) := layer.kind_is_group(kind(layer.of(S, D, Sp, L))).

def layer.placement_group_not_group :: app_state -> id(document) -> id(sprite) -> layer_placement -> bool.
layer.placement_group_not_group(S, D, Sp, P) :=
    case(P, [ Root(_) => false
            , InGroup(G, _) => ( map.has(layers(sprite_of(S, D, Sp)), G) -> (\+ layer.is_group(S, D, Sp, G)) ; false ) ]).

def layer.same :: id(layer) -> id(layer) -> bool.
layer.same(X, Y) := X == Y.

def layer.listed :: id(layer) -> array(id(layer)) -> bool.
layer.listed(X, A) := array.any(A, layer.same(X)).

def layer.child_of :: id(layer) -> layer -> bool.
layer.child_of(X, G) := layer.listed(X, children(G)).

def layer.index_step :: id(layer) -> array(id(layer)) -> int -> int -> int.
layer.index_step(X, A, Acc, I) := ( Acc < 0 and array.at(A, I) == X -> I ; Acc ).

def layer.index_of :: id(layer) -> array(id(layer)) -> int.
layer.index_of(X, A) := array.fold(layer.index_step(X, A), 0 - 1, array.range(0, array.len(A))).

def layer.item :: array(id(layer)) -> int -> id(layer).
layer.item(A, I) := array.at(A, I).

def layer.item_from :: array(id(layer)) -> int -> int -> id(layer).
layer.item_from(A, N, I) := array.at(A, N + I).

def layer.insert_at :: array(id(layer)) -> int -> id(layer) -> array(id(layer)).
layer.insert_at(A, Pos, L) :=
    array.concat(array.concat(array.tabulate(Pos, layer.item(A)), [L]), array.tabulate(array.len(A) - Pos, layer.item_from(A, Pos))).

def layer.insert_into :: array(id(layer)) -> option(id(layer)) -> id(layer) -> array(id(layer)).
layer.insert_into(A, Above, L) :=
    case(Above, [ None() => array.concat(A, [L])
                , Some(X) => layer.insert_at(A, layer.index_of(X, A) + 1, L) ]).

def layer.position_of_insert :: array(id(layer)) -> option(id(layer)) -> int.
layer.position_of_insert(A, Above) :=
    case(Above, [ None() => array.len(A), Some(X) => layer.index_of(X, A) + 1 ]).

def layer.placement_invalid :: app_state -> id(document) -> id(sprite) -> layer_placement -> bool.
layer.placement_invalid(S, D, Sp, P) :=
    case(P, [ Root(Above) => case(Above, [ None() => false, Some(X) => \+ layer.listed(X, root_layers(sprite_of(S, D, Sp))) ])
            , InGroup(G, Above) =>
                ( (\+ map.has(layers(sprite_of(S, D, Sp)), G)) -> true
                ; ( (\+ layer.is_group(S, D, Sp, G)) -> true
                  ; case(Above, [ None() => false, Some(X) => \+ layer.listed(X, children(layer.of(S, D, Sp, G))) ]) ) ) ]).

def layer.inserted :: sprite -> layer -> layer_placement -> sprite.
layer.inserted(Sp, NewLayer, P) :=
    case(P, [ Root(Above) =>
                sprite.with_root_layers(sprite.with_layers(Sp, map.insert(layers(Sp), id(NewLayer), NewLayer)),
                    layer.insert_into(root_layers(Sp), Above, id(NewLayer)))
            , InGroup(G, Above) => layer.inserted_group(Sp, NewLayer, G, Above) ]).

def layer.inserted_group :: sprite -> layer -> id(layer) -> option(id(layer)) -> sprite.
layer.inserted_group(Sp, NewLayer, G, Above) :=
    Sp1 is sprite.with_layers(Sp, map.insert(layers(Sp), id(NewLayer), NewLayer)),
    case(map.find(layers(Sp1), G),
         [ None() => Sp
         , Some(Gr) => sprite.with_layers(Sp1, map.insert(layers(Sp1), G,
                           layer.with_children(Gr, layer.insert_into(children(Gr), Above, id(NewLayer))))) ]).

def layer.tileset_missing :: app_state -> id(document) -> id(sprite) -> layer_kind -> bool.
layer.tileset_missing(S, D, Sp, K) :=
    case(K, [ Tilemap(T) => \+ map.has(tilesets(sprite_of(S, D, Sp)), T), Image() => false, Group() => false, Adjustment() => false, Clone() => false, Smart() => false, Vector() => false, Text() => false, Mask(_) => false ]).

def layer.tileset_mode_differs :: app_state -> id(document) -> id(sprite) -> layer_kind -> bool.
layer.tileset_mode_differs(S, D, Sp, K) :=
    case(K, [ Tilemap(T) => case(map.find(tilesets(sprite_of(S, D, Sp)), T),
                                 [ Some(Ts) => mode(array.at(tiles(Ts), 0)) \== colour_mode(sprite_of(S, D, Sp))
                                 , None() => false ])
            , Image() => false, Group() => false, Adjustment() => false, Clone() => false, Smart() => false, Vector() => false, Text() => false, Mask(_) => false ]).

def layer.with_children :: layer -> array(id(layer)) -> layer.
layer.with_children(L, V) := Layer(id(L), name(L), kind(L), flags(L), opacity(L), blend(L), background_colour(L), V, user_data(L)).

def layer.new_id :: app_state -> replica_id -> id(layer).
layer.new_id(S, R) := array.at(alloc.sequence(project(S), R, 1), 0).

def layer.make :: id(layer) -> layer_name -> layer_kind -> layer_flags -> u8 -> blend_mode -> layer.
layer.make(L, Name, Kind, Flags, Opacity, Blend) := Layer(L, Name, Kind, Flags, Opacity, Blend, None(), [], user_data.empty()).

def layer.created_state :: app_state -> replica_id -> id(document) -> id(sprite) -> layer_kind -> layer_name -> layer_placement -> layer_flags -> u8 -> blend_mode -> app_state.
layer.created_state(S, R, D, Sp, Kind, Name, Placement, Flags, Opacity, Blend) :=
    L is layer.new_id(S, R),
    NewLayer is layer.make(L, Name, Kind, Flags, Opacity, Blend),
    alloc.advance(sprite.with_sprite_in(S, D, layer.inserted(sprite_of(S, D, Sp), NewLayer, Placement), composite.no_rect), R, 1).

def layer.created_receipt :: app_state -> replica_id -> id(document) -> id(sprite) -> layer_placement -> layer_receipt.
layer.created_receipt(S, R, D, Sp, Placement) :=
    LayerReceipt(layer.new_id(S, R),
                 case(Placement, [ Root(_) => None(), InGroup(G, _) => Some(G) ]),
                 layer.position_of_insert(
                     case(Placement, [ Root(_) => root_layers(sprite_of(S, D, Sp)), InGroup(G, _) => children(layer.of(S, D, Sp, G)) ]),
                     case(Placement, [ Root(A) => A, InGroup(_, A) => A ])),
                 [], [], 0).
```

### cmd:layer.delete — Delete a layer and its descendants

- **Satisfies:** REQ-PXL-413
- **Gating:** REQ-PXL-410, REQ-PXL-413, REQ-PXL-416, REQ-PXL-497
- **Effects:** none
- **Limits:** none
- **Payload:** `LayerDelete { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer> }`.
- **Result:** `LayerReceipt` whose `removed` lists every deleted layer (the layer and its descendants) and whose `removed_cels` counts the cels removed.
- **Errors:** err:layer.not_found, err:layer.last_layer, err:document.not_found
- **Undo:** Undoable as one entry. Undo restores every removed layer, cel and tilemap with its original ids and
  order. Ids are not reissued (ADR-0152).
- **Surfaces:** UI: `ui:menu.layer.delete`, `ui:panel.timeline` layer header menu; MCP `layer_delete`; CLI `eidovra layer delete`.

**Semantics.** The layer and all its descendants are removed with all their cels. A locked layer can be deleted (it never returns `err:layer.locked`, AC-PXL-413.2), and so can a derived layer (`selection/derived-layers.md` §2), which is the only way a sprite stops having one.
The sprite must keep at least one layer after the delete (`err:layer.last_layer` otherwise). A linked cel of
another layer cannot exist (INV-PXL-402 is per layer), so no re-homing happens.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ layer.exists(State, Document, Sprite, Layer)` | `err:layer.not_found` | `REQ-PXL-413` |
| 3 | `layer.total(State, Document, Sprite) - layer.subtree_size(State, Document, Sprite, Layer) < 1` | `err:layer.last_layer` | `REQ-PXL-413` |
| 4 | `true` | `ok(active.after_delete_layers(layer.removed_state(State, Document, Sprite, Layer), Document, removed(layer.removed_receipt(State, Document, Sprite, Layer))), layer.removed_receipt(State, Document, Sprite, Layer), [])` | `REQ-PXL-413`, `AC-PXL-413.2`, ADR-1163 |

`layer.exists` is false when the sprite is not a sprite of the document, so an unknown sprite is reported as `err:layer.not_found`; `Errors` has no sprite code for this command. `layer.subtree_size` counts the layer and its descendants, and the check keeps one layer (`REQ-PXL-413`). A locked layer or a derived layer is deleted like any other (`AC-PXL-413.2`, `selection/derived-layers.md` section 2), so no row tests a lock.

### cmd:layer.duplicate — Duplicate a layer

- **Satisfies:** REQ-PXL-414
- **Gating:** REQ-PXL-410, REQ-PXL-411, REQ-PXL-414, REQ-PXL-416, REQ-PXL-422, REQ-PXL-497
- **Effects:** none
- **Limits:** limit.layer_count_max
- **Generator:** gen.LayerDuplicate
- **Payload:** `LayerDuplicate { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, placement: LayerPlacement }`. `placement` is the position of the copy; default `Root` above the source when omitted by the boundary.
- **Result:** `LayerReceipt` whose `created` field lists the ids of every copied layer, root first, then descendants in depth-first order.
- **Errors:** err:sprite.not_found, err:layer.not_found, err:layer.limit_exceeded, err:layer.background_exists, err:layer.invalid_placement, err:document.not_found, err:validate.id_exhausted
- **Undo:** Undoable as one entry. Undo removes all created layers and cels.
- **Surfaces:** UI: `ui:menu.layer.duplicate`; MCP `layer_duplicate`; CLI `eidovra layer duplicate`.

**Semantics.** Every layer of the subtree gets new ids (`lay`), every cel of each copied layer gets a new id (`cel`),
and each image cel's pixels are copied (structural sharing of `PixelBuffer` tiles is allowed because tiles are immutable,
RAS REQ-RAS-003). Linked cels in the copy link to the copied image holder (cels.md §5.2). A duplicated background layer
is refused: `err:layer.background_exists`, because a second background is not allowed (§3). A duplicate of a derived layer has `derived` false and every other flag equal. A duplicate of a locked layer is allowed,
because the source is only read (§4.1). The copy's name is the source name with the suffix ` copy` (decision: a fixed suffix, so duplication is
deterministic). The base is truncated, at a UTF-8 character boundary, to at most 123 bytes before the suffix is added, so the copy's name is
at most 128 bytes and never refused (AC-PXL-414.2).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-414` |
| 3 | `\+ layer.exists(State, Document, Sprite, Layer)` | `err:layer.not_found` | `REQ-PXL-414` |
| 4 | `layer.total(State, Document, Sprite) + layer.subtree_size(State, Document, Sprite, Layer) > limit.layer_count_max` | `err:layer.limit_exceeded` | `REQ-PXL-411` |
| 5 | `layer.is_background(State, Document, Sprite, Layer)` | `err:layer.background_exists` | `AC-PXL-422.1` |
| 6 | `layer.placement_invalid(State, Document, Sprite, Placement)` | `err:layer.invalid_placement` | `REQ-PXL-414` |
| 7 | `id.exhausted(State, Replica, layer.copy_id_count(State, Document, Sprite, Layer))` | `err:validate.id_exhausted` | `REQ-PXL-401` |
| 8 | `true` | `ok(layer.duplicated_state(State, Replica, Document, Sprite, Layer, Placement), layer.duplicated_receipt(State, Replica, Document, Sprite, Layer, Placement), [])` | `REQ-PXL-414`, `AC-PXL-414.1` |

Row 7 is the id check of `sprite.md` section 1: `id.exhausted(State, Replica, N)` holds when the counter of `Replica` plus `N` minus one reaches `limit.id_counter_max`. `layer.copy_id_count` is the number of layers of the copied subtree plus the number of cels of those layers, since every one of them gets a new id (Semantics paragraph).

Row 5 is the second-background refusal of the prose: a background is unique (`AC-PXL-422.1`), so a copy of a background cannot be made, and no copy is ever a background (section 1, rule 3), so `err:layer.background_must_be_root` is not a code of this command. `Placement` is the position of the copy; the boundary supplies its default. The copy's name, ids and flags follow the Semantics paragraph.

```noema gen.LayerDuplicate
def gen.LayerDuplicate :: u64 -> u64 -> id(document) -> id(sprite) -> id(layer) -> layer_duplicate.
gen.LayerDuplicate(Seed, Case, Document, Sprite, Layer) :=
    LayerDuplicate(Document, Sprite, Layer,
        rand.pick(seed.derive(Seed, "placement"), Case, [Root(None()), InGroup(Layer, None())])).
```

### cmd:layer.set_properties — Set layer properties

- **Satisfies:** REQ-PXL-415, REQ-PXL-416, REQ-PXL-417, REQ-PXL-418
- **Gating:** REQ-PXL-410, REQ-PXL-415, REQ-PXL-416, REQ-PXL-417, REQ-PXL-418, REQ-PXL-422, REQ-PXL-424, REQ-PXL-497
- **Effects:** none
- **Limits:** limit.layer_name_max
- **Generator:** gen.LayerSetProperties
- **Payload:** `LayerSetProperties { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, patch: LayerPatch }` where `LayerPatch` is an optional field per property: `name`, `visible`, `locked`, `movement_locked`, `opacity`, `blend`, `prefer_linked_cels`, `continuous`, `collapsed`, `reference`, `user_data`, and `tileset` (refused: §4). There is no `derived` field: the flag cannot be set or cleared by this command.
- **Result:** `LayerReceipt`.
- **Errors:** err:layer.not_found, err:layer.invalid_name, err:layer.invalid_property, err:layer.background_fixed_property, err:layer.reference_requires_image, err:layer.tileset_change_refused, err:layer.locked, err:document.not_found
- **Undo:** Undoable as one entry: the layer's previous values of every patched field. Changing `visible`, `locked` and `collapsed` is undoable (decision: all document state of a layer is undoable).
- **Surfaces:** UI: `ui:panel.timeline` layer header (eye and lock icons, name field), `ui:menu.layer.properties` (Shift+P); MCP `layer_set_properties`; CLI `eidovra layer set`.

**Semantics.** Each field is validated against its type: opacity 0..=255, blend a RAS `BlendMode`, flags boolean. The
background layer refuses `opacity` other than 255 and `blend` other than `Normal` (§3). A locked layer refuses a patch of `opacity`,
`blend` or `reference`, because those change its output (§4.1); the patch of `name`, `visible`, `locked`, `movement_locked`, `collapsed`,
`prefer_linked_cels`, `continuous` and `user_data` is allowed on a locked layer. A patch with no field is `err:layer.invalid_property`.
`visible` is a document property, so the viewport and export both follow it.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ layer.exists(State, Document, Sprite, Layer)` | `err:layer.not_found` | `REQ-PXL-415` |
| 3 | `layer.patch_name_invalid(Patch)` | `err:layer.invalid_name` | `REQ-PXL-415`, `AC-PXL-415.1` |
| 4 | `layer.patch_empty(Patch)` | `err:layer.invalid_property` | `REQ-PXL-415` |
| 5 | `layer.patch_breaks_background(State, Document, Sprite, Layer, Patch)` | `err:layer.background_fixed_property` | `AC-PXL-422.2`, `REQ-PXL-422` |
| 6 | `layer.patch_sets_reference_true(Patch) and \+ layer.is_image(State, Document, Sprite, Layer)` | `err:layer.reference_requires_image` | `AC-PXL-424.2` |
| 7 | `layer.patch_sets_tileset(Patch)` | `err:layer.tileset_change_refused` | `REQ-PXL-412` |
| 8 | `layer.is_locked(State, Document, Sprite, Layer) and layer.patch_touches_locked(Patch)` | `err:layer.locked` | `REQ-PXL-416`, `AC-PXL-416.3` |
| 9 | `true` | `ok(layer.patched_state(State, Document, Sprite, Layer, Patch), layer.patched_receipt(State, Document, Sprite, Layer), [])` | `REQ-PXL-415`, `REQ-PXL-418` |

`Patch` is the `LayerPatch` of the payload. `layer.patch_touches_locked(Patch)` holds when the patch sets `opacity`, `blend` or `reference`, the three fields that a lock refuses (section 4.1); the other fields are allowed on a locked layer. `layer.patch_breaks_background` holds when the patch sets an opacity other than 255 or a blend other than `Normal` on the background (section 3). The row order is the order of the `Errors` line; `layer.patch_empty` is the rule that a patch with no field is `err:layer.invalid_property`. Row 7 refuses a `tileset` patch: the tileset of a layer is fixed by its kind (REQ-PXL-412, section 4), so no patch changes it.

```noema gen.LayerSetProperties
def gen.LayerSetProperties :: u64 -> u64 -> id(document) -> id(sprite) -> id(layer) -> layer_set_properties.
gen.LayerSetProperties(Seed, Case, Document, Sprite, Layer) :=
    LayerSetProperties(Document, Sprite, Layer,
        LayerPatch(rand.pick(seed.derive(Seed, "field"), Case,
            [ Name(LayerName(str.printable_ascii(seed.derive(Seed, "name"), Case, rand.range(seed.derive(Seed, "name_len"), Case, 1, limit.layer_name_max)))),
              Visible(rand.pick(seed.derive(Seed, "visible"), Case, [true, false])),
              Locked(rand.pick(seed.derive(Seed, "locked"), Case, [true, false])),
              MovementLocked(rand.pick(seed.derive(Seed, "movement"), Case, [true, false])),
              Opacity(rand.range(seed.derive(Seed, "opacity"), Case, 0, 255)),
              Blend(Normal()),
              PreferLinkedCels(rand.pick(seed.derive(Seed, "linked"), Case, [true, false])),
              Continuous(rand.pick(seed.derive(Seed, "continuous"), Case, [true, false])),
              Collapsed(rand.pick(seed.derive(Seed, "collapsed"), Case, [true, false])),
              Reference(rand.pick(seed.derive(Seed, "reference"), Case, [true, false])) ]))).
```

### cmd:layer.move — Move a layer or group

- **Satisfies:** REQ-PXL-419, REQ-PXL-420
- **Gating:** REQ-PXL-416, REQ-PXL-419, REQ-PXL-420, REQ-PXL-422, REQ-PXL-497
- **Effects:** none
- **Limits:** none
- **Generator:** gen.LayerMove
- **Payload:** `LayerMove { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, placement: LayerPlacement }`. The destination parent must not be the layer itself or a descendant of it.
- **Result:** `LayerReceipt`.
- **Errors:** err:layer.not_found, err:layer.locked, err:layer.cycle, err:layer.not_group, err:layer.background_immovable, err:layer.invalid_placement, err:document.not_found
- **Undo:** Undoable as one entry: the previous parent and index list of every affected sibling list.
- **Surfaces:** UI: drag in `ui:panel.timeline` layer header; MCP `layer_move`; CLI `eidovra layer move`.

**Semantics.** The layer is removed from its old sibling list and inserted at the placement. A group moves with all its descendants
and their cels. The background layer cannot move (`err:layer.background_immovable`). A layer with `flags.locked` or `flags.movement_locked` cannot move
(`err:layer.locked`). A move never changes ids or cel content.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ layer.exists(State, Document, Sprite, Layer)` | `err:layer.not_found` | `REQ-PXL-419` |
| 3 | `layer.subtree_has_move_lock(State, Document, Sprite, Layer)` | `err:layer.locked` | `REQ-PXL-416`, `AC-PXL-416.4` |
| 4 | `layer.placement_in_subtree(State, Document, Sprite, Layer, Placement)` | `err:layer.cycle` | `AC-PXL-419.1` |
| 5 | `layer.placement_group_not_group(State, Document, Sprite, Placement)` | `err:layer.not_group` | `REQ-PXL-419` |
| 6 | `layer.is_background(State, Document, Sprite, Layer)` | `err:layer.background_immovable` | `REQ-PXL-422` |
| 7 | `layer.placement_invalid(State, Document, Sprite, Placement)` | `err:layer.invalid_placement` | `REQ-PXL-419` |
| 8 | `true` | `ok(layer.moved_state(State, Document, Sprite, Layer, Placement), layer.moved_receipt(State, Document, Sprite, Layer, Placement), [])` | `REQ-PXL-420`, `AC-PXL-420.1` |

`layer.subtree_has_move_lock` holds when the layer or a descendant has `flags.locked`, or has `flags.movement_locked` (section 4.1, rows of `cmd:layer.move`). `layer.placement_in_subtree` is the cycle test of `AC-PXL-419.1`: the destination parent is the layer or one of its descendants. The background is refused in row 6 before any placement check, and a background is always a root layer, so `err:layer.background_must_be_root` is not a code of this command. The move keeps every id and every cel, as `REQ-PXL-419` states.

```noema gen.LayerMove
def gen.LayerMove :: u64 -> u64 -> id(document) -> id(sprite) -> id(layer) -> id(layer) -> layer_move.
gen.LayerMove(Seed, Case, Document, Sprite, Layer, Parent) :=
    LayerMove(Document, Sprite, Layer,
        rand.pick(seed.derive(Seed, "placement"), Case, [Root(None()), InGroup(Parent, None())])).
```

### cmd:layer.group — Group layers

- **Satisfies:** REQ-PXL-421
- **Gating:** REQ-PXL-415, REQ-PXL-416, REQ-PXL-421, REQ-PXL-422, REQ-PXL-497
- **Effects:** none
- **Limits:** limit.layer_group_members_max, limit.layer_name_max
- **Generator:** gen.LayerGroup
- **Payload:** `LayerGroup { document: Id<Document>, sprite: Id<Sprite>, layers: Vector<Id<Layer>>, group_name: LayerName }`.
- **Result:** `LayerReceipt` for the new group.
- **Errors:** err:layer.not_found, err:layer.mixed_parents, err:layer.invalid_placement, err:layer.background_immovable, err:layer.invalid_name, err:layer.limit_exceeded, err:layer.locked, err:document.not_found, err:validate.id_exhausted
- **Undo:** Undoable as one entry. Undo restores each member's position.
- **Surfaces:** UI: `ui:menu.layer.new_group` (Ctrl+G, decision: Ctrl+G, which the documentation does not state); MCP `layer_group`; CLI `eidovra layer group`.

**Semantics.** All listed layers must have the same parent (`err:layer.mixed_parents` otherwise). The new group is placed where the
lowest member was; members keep their relative order. A payload that lists the same id twice is refused with
`err:layer.invalid_placement`. A locked member is refused with `err:layer.locked`, because its placement changes (§4.1).

**Group defaults (decision).** The new group layer has `kind = Group`, `opacity = 255`, `blend = Normal`, `flags` all false except
`visible = true`, `collapsed = false`, `name = group_name`, no user data and no `background_colour`. These values are the same for every
group, so the payload carries only the members and the name (AC-PXL-421.2).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `layer.any_missing(State, Document, Sprite, Layers)` | `err:layer.not_found` | `REQ-PXL-421` |
| 3 | `layer.parents_differ(State, Document, Sprite, Layers)` | `err:layer.mixed_parents` | `REQ-PXL-421` |
| 4 | `layer.has_duplicate_ids(Layers)` | `err:layer.invalid_placement` | `REQ-PXL-421` |
| 5 | `layer.any_is_background(State, Document, Sprite, Layers)` | `err:layer.background_immovable` | `REQ-PXL-422` |
| 6 | `layer.name_invalid(GroupName)` | `err:layer.invalid_name` | `REQ-PXL-415`, `AC-PXL-415.1` |
| 7 | `array.len(Layers) < 1 or array.len(Layers) > limit.layer_group_members_max` | `err:layer.limit_exceeded` | `REQ-PXL-421` |
| 8 | `layer.any_member_locked(State, Document, Sprite, Layers)` | `err:layer.locked` | `REQ-PXL-416`, `AC-PXL-416.3` |
| 9 | `id.exhausted(State, Replica, 1)` | `err:validate.id_exhausted` | `REQ-PXL-401` |
| 10 | `true` | `ok(layer.grouped_state(State, Replica, Document, Sprite, Layers, GroupName), layer.grouped_receipt(State, Replica, Document, Sprite, Layers, GroupName), [])` | `REQ-PXL-421`, `AC-PXL-421.2` |

Row 9 is the id check of `sprite.md` section 1: `id.exhausted(State, Replica, N)` holds when the counter of `Replica` plus `N` minus one reaches `limit.id_counter_max`. The new group takes one id.

`layer.any_member_locked` holds when a member has `flags.locked` or `flags.movement_locked`, because grouping changes its placement (section 4.1). Row 4 is the duplicate-id refusal of the Semantics paragraph; it is listed in `Errors` here because the paragraph names its code. Row 7 counts the members of the `layers` vector against the bound of the payload, `1..=1024`: an empty vector is refused with `err:layer.limit_exceeded` as well as a vector above the bound, because the bound's code is that of the count. The new group takes the default values of the "Group defaults" paragraph.

```noema gen.LayerGroup
def gen.LayerGroup :: u64 -> u64 -> id(document) -> id(sprite) -> vector(id(layer)) -> layer_group.
gen.LayerGroup(Seed, Case, Document, Sprite, Members) :=
    LayerGroup(Document, Sprite, Members,
        LayerName(str.printable_ascii(seed.derive(Seed, "name"), Case, rand.range(seed.derive(Seed, "name_len"), Case, 1, limit.layer_name_max)))).
```

### cmd:layer.ungroup — Dissolve a group

- **Satisfies:** REQ-PXL-421
- **Gating:** REQ-PXL-416, REQ-PXL-421, REQ-PXL-497
- **Effects:** none
- **Limits:** none
- **Payload:** `LayerUngroup { document: Id<Document>, sprite: Id<Sprite>, group: Id<Layer> }`.
- **Result:** `LayerReceipt` with `created` naming the former children in order.
- **Errors:** err:layer.not_found, err:layer.not_group, err:layer.locked, err:document.not_found
- **Undo:** Undoable as one entry.
- **Surfaces:** UI: `ui:menu.layer.ungroup`; MCP `layer_ungroup`; CLI `eidovra layer ungroup`.

**Semantics.** The children are placed into the group's parent at the group's position, in their order. The group layer is removed.
Its cels are removed (groups have no cels; an existing cel on a group is a violation and cannot occur, INV-PXL-400).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ layer.exists(State, Document, Sprite, Group)` | `err:layer.not_found` | `REQ-PXL-421` |
| 3 | `\+ layer.is_group(State, Document, Sprite, Group)` | `err:layer.not_group` | `REQ-PXL-421` |
| 4 | `layer.group_or_child_locked(State, Document, Sprite, Group)` | `err:layer.locked` | `REQ-PXL-416`, `AC-PXL-416.3` |
| 5 | `true` | `ok(layer.ungrouped_state(State, Document, Sprite, Group), layer.ungrouped_receipt(State, Document, Sprite, Group), [])` | `REQ-PXL-421`, `AC-PXL-421.1` |

`layer.group_or_child_locked` holds when the group or one of its children has `flags.locked` or `flags.movement_locked`, because the children change parent (section 4.1). The receipt's `created` field names the former children in order.

### cmd:layer.convert_background — Convert between background and transparent

- **Satisfies:** REQ-PXL-422, REQ-PXL-423
- **Gating:** REQ-PXL-416, REQ-PXL-422, REQ-PXL-423, REQ-PXL-497, REQ-PXL-499
- **Effects:** none
- **Limits:** limit.authored_pixels_max
- **Generator:** gen.LayerConvertBackground
- **Payload:** `LayerConvertBackground { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, to: BackgroundTarget }` with `BackgroundTarget` defined in §9 as
  `Background { fill: PixelValue }` or `Transparent`. `fill` is the colour in the sprite's colour mode; the boundary converts it (ADR-0453).
- **Result:** `LayerReceipt`.
- **Errors:** err:layer.not_found, err:layer.not_image, err:layer.background_exists, err:layer.background_fixed_property, err:layer.locked, err:layer.background_must_be_root, err:sprite.pixel_budget_exceeded, err:document.not_found
- **Undo:** Undoable as one entry: restores flags, `background_colour`, position, and every cel of the layer.
- **Surfaces:** UI: `ui:menu.layer.convert_background` (its form selects the target, `to: BackgroundTarget`); MCP `layer_convert_background`; CLI `eidovra layer convert`.

**Semantics.** `Background { fill }` on a non-background image layer:

0. Refused with `err:layer.background_must_be_root` when the layer has a parent group; the layer is not removed from its group, and the user moves it to the root first with `cmd:layer.move` (decision: a background is the first entry of `root_layers` and a conversion never regroups).
1. Refused with `err:layer.background_fixed_property` unless the layer already has opacity 255, blend `Normal` and `reference` false.
   The layer is not normalised silently. `visible` is not constrained: a hidden background is simply not drawn.
2. Sets `flags.background`, stores `background_colour = Some(fill)` (INV-PXL-408), moves the layer, already a root layer, to `root_layers[0]` (§3).
3. Every transparent pixel of every cel of the layer becomes `fill`, and an opaque image cel filled with `fill` is created at every
   frame where the layer has no cel. The created cels are counted against the pixel budget (`structure/sprite.md` REQ-PXL-499).

`Transparent` clears `flags.background` and `background_colour` and leaves pixels unchanged. Converting a layer that has children is
refused (`err:layer.not_image`). A locked layer is refused (`err:layer.locked`), because the conversion edits its pixels.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ layer.exists(State, Document, Sprite, Layer)` | `err:layer.not_found` | `REQ-PXL-422` |
| 3 | `\+ layer.is_image(State, Document, Sprite, Layer) or layer.has_children(State, Document, Sprite, Layer)` | `err:layer.not_image` | `REQ-PXL-412` |
| 4 | `layer.to_background(To) and layer.other_background_exists(State, Document, Sprite, Layer)` | `err:layer.background_exists` | `AC-PXL-422.1` |
| 5 | `layer.to_background(To) and layer.has_parent_group(State, Document, Sprite, Layer)` | `err:layer.background_must_be_root` | `AC-PXL-422.4` |
| 6 | `layer.to_background(To) and layer.background_fixed_violation(State, Document, Sprite, Layer)` | `err:layer.background_fixed_property` | `AC-PXL-422.3` |
| 7 | `layer.is_locked(State, Document, Sprite, Layer)` | `err:layer.locked` | `REQ-PXL-416`, `AC-PXL-416.3` |
| 8 | `layer.to_background(To) and layer.authored_pixels_after_convert(State, Document, Sprite, Layer) > limit.authored_pixels_max` | `err:sprite.pixel_budget_exceeded` | `REQ-PXL-499`, `AC-PXL-499.1` |
| 9 | `true` | `ok(layer.converted_state(State, Document, Sprite, Layer, To), layer.converted_receipt(State, Document, Sprite, Layer), [])` | `REQ-PXL-422`, `REQ-PXL-423` |

`To` is the `BackgroundTarget` of the payload. `layer.to_background(To)` holds for `Background { fill }` only: rows 4 to 6 and 8 concern that target, and a conversion to `Transparent` is refused only by rows 1 to 3 and 7. The order follows the numbered steps of the Semantics paragraph (step 0 is row 5, step 1 is row 6, step 3 is row 8), with the checks the prose does not order placed in the `Errors` order. `layer.authored_pixels_after_convert` is the authored pixel count of the sprite after the conversion creates its cels, checked against `limit.authored_pixels_max` (`REQ-PXL-499`).

```noema gen.LayerConvertBackground
def gen.LayerConvertBackground :: u64 -> u64 -> id(document) -> id(sprite) -> id(layer) -> pixel_value -> layer_convert_background.
gen.LayerConvertBackground(Seed, Case, Document, Sprite, Layer, Fill) :=
    LayerConvertBackground(Document, Sprite, Layer,
        rand.pick(seed.derive(Seed, "to"), Case, [Background(Fill), Transparent()])).
```

## 3. Background layer

### REQ-PXL-422 — One opaque, fixed background at the bottom

- **Statement:** A sprite has zero or one background layer. It is the first entry of `root_layers`, is an image layer, has
  opacity 255, blend `Normal` and `reference` false, cannot be moved or grouped, and is drawn first when visible. Its `visible` and `locked`
  flags, name, user data, `collapsed`, `prefer_linked_cels` and `continuous` may take any value.
- **Priority:** must
- ADR-0460 records the decision; the colour of a converted background is a decision of this file.

#### AC-PXL-422.1 — Background is always first and unique

- **Criterion:** After 2000 random layer commands, the sprite has at most one layer with `background` set, and when present it is
  `root_layers[0]`. Checked by `qry:layer.tree` over 2000 generated states.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_random_layer_state_case,
        all(L, id(layer),
            holds(map.has(layers(sprite_of(state(S), document(S), sprite(S))), L)
                  and background(flags(map.get(layers(sprite_of(state(S), document(S), sprite(S))), L))))
            => holds(array.at(root_layers(sprite_of(state(S), document(S), sprite(S))), 0) == L))).
evidence := sampled(gen.RandomLayerCommands, 2000).
```

#### AC-PXL-422.2 — Fixed properties are refused

- **Criterion:** `cmd:layer.set_properties` with `opacity` 254 or `blend` Multiply on the background returns `err:layer.background_fixed_property`
  and leaves the state unchanged.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(cmd:layer.set_properties(document(pxl.background_fixture()), sprite(pxl.background_fixture()), layer(pxl.background_fixture()), layer.patch_of("opacity", 254), state(pxl.background_fixture())) == Err("layer.background_fixed_property")
              and cmd:layer.set_properties(document(pxl.background_fixture()), sprite(pxl.background_fixture()), layer(pxl.background_fixture()), layer.patch_of("blend", Multiply()), state(pxl.background_fixture())) == Err("layer.background_fixed_property")).
evidence := concrete.
```

#### AC-PXL-422.3 — Conversion refuses non-compliant layers

- **Criterion:** For 300 random image layers, `cmd:layer.convert_background` with `Background` succeeds exactly when the layer has opacity 255, blend
  `Normal`, `reference` false and is not locked; otherwise it returns `err:layer.background_fixed_property` or `err:layer.locked` and the state is unchanged
  (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, pxl_random_image_layer_case,
        (holds((opacity(map.get(layers(sprite_of(state(L), document(L), sprite(L))), layer(L))) == 255 and blend(map.get(layers(sprite_of(state(L), document(L), sprite(L))), layer(L))) == Normal() and (\+ reference(flags(map.get(layers(sprite_of(state(L), document(L), sprite(L))), layer(L))))) and (\+ locked(flags(map.get(layers(sprite_of(state(L), document(L), sprite(L))), layer(L))))))) => holds(case(cmd:layer.convert_background(document(L), sprite(L), layer(L), Background(fill(L)), state(L)), [Ok(_) => true, Err(_) => false])))
        & (holds(\+ (opacity(map.get(layers(sprite_of(state(L), document(L), sprite(L))), layer(L))) == 255 and blend(map.get(layers(sprite_of(state(L), document(L), sprite(L))), layer(L))) == Normal() and (\+ reference(flags(map.get(layers(sprite_of(state(L), document(L), sprite(L))), layer(L))))) and (\+ locked(flags(map.get(layers(sprite_of(state(L), document(L), sprite(L))), layer(L))))))) => holds(cmd:layer.convert_background(document(L), sprite(L), layer(L), Background(fill(L)), state(L)) == Err("layer.background_fixed_property") or cmd:layer.convert_background(document(L), sprite(L), layer(L), Background(fill(L)), state(L)) == Err("layer.locked")))).
evidence := sampled(gen.ImageLayer, 300).
```

#### AC-PXL-422.4 — A grouped layer is not converted

- **Criterion:** `cmd:layer.convert_background` with `Background` on an image layer nested in a group returns `err:layer.background_must_be_root`, leaves the state equal by `PartialEq` (the layer keeps its parent, flags and cels), and the same layer succeeds after `cmd:layer.move` to the root. Zero tolerance.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(cmd:layer.convert_background(document(pxl.nested_layer_fixture()), sprite(pxl.nested_layer_fixture()), layer(pxl.nested_layer_fixture()), Background(fill(pxl.nested_layer_fixture())), state(pxl.nested_layer_fixture())) == Err("layer.background_must_be_root")
              and case(cmd:layer.convert_background(document(pxl.nested_layer_fixture()), sprite(pxl.nested_layer_fixture()), layer(pxl.nested_layer_fixture()), Background(fill(pxl.nested_layer_fixture())), layer.moved_state(state(pxl.nested_layer_fixture()), document(pxl.nested_layer_fixture()), sprite(pxl.nested_layer_fixture()), layer(pxl.nested_layer_fixture()), Root(None()))), [Ok(_) => true, Err(_) => false])).
evidence := concrete.
```

### REQ-PXL-423 — Background pixels are opaque in every flatten

- **Statement:** The background layer contributes its pixels to every flatten and export as opaque: a transparent pixel of the background
  composites as `Layer.background_colour` (the colour stored in the layer by the convert or the sprite creation, never a session value). Erasing
  on the background writes the background colour (part A's eraser rule).
- **Priority:** must

#### AC-PXL-423.1 — Flatten of a background with transparent pixels

- **Criterion:** For 500 generated background cels with random transparent pixels, the flattened pixel equals the pixel of
  `RAS` compositing of the background colour under the cel, exactly (integer, zero tolerance).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(B, pxl_background_cel_case,
        holds(layer.flatten_pixel(sprite_of(state(B), document(B), sprite(B)), frame(B), x(B), y(B)) == ras.composite_pixel(colour.rgba(option.get(background_colour(map.get(layers(sprite_of(state(B), document(B), sprite(B))), layer(B))))), cel.pixel_at(sprite_of(state(B), document(B), sprite(B)), cel.at(sprite_of(state(B), document(B), sprite(B)), layer(B), frame(B)), x(B), y(B)), opacity(cel.at(sprite_of(state(B), document(B), sprite(B)), layer(B), frame(B))), opacity(map.get(layers(sprite_of(state(B), document(B), sprite(B))), layer(B))), blend(map.get(layers(sprite_of(state(B), document(B), sprite(B))), layer(B)))))).
evidence := sampled(gen.BackgroundCel, 500).
```

## 4. Layer tree, groups and deletion

### 4.1 Lock table

A lock (`flags.locked`) protects a layer's **content and placement**: its pixels, its cels' positions, opacity and z-index, and where it sits in the
tree. It does not protect the layer from being removed or copied, because removing or copying a whole layer or frame is structure, not an edit of
pixels (ADR-0462). The table is the single rule; `AC-PXL-416.3` runs every row over a locked layer.

| Command | Locked layer refuses it | Reason |
|---|---|---|
| `cmd:layer.set_properties` | `opacity`, `blend`, `reference` patches (`err:layer.locked`) | Those change the layer's output. Other patches are allowed. |
| `cmd:layer.delete` | no | Structure removal (decision of this file). |
| `cmd:layer.duplicate` | no | The source is only read. |
| `cmd:layer.move` | yes, for the layer or any descendant, and also when the layer has `flags.movement_locked` | Its placement changes. |
| `cmd:layer.group` | yes, for any member, and also when a member has `flags.movement_locked` | Its placement changes. |
| `cmd:layer.ungroup` | yes, for the group or any child, and also when one of them has `flags.movement_locked` | Children change parent. |
| `cmd:layer.convert_background`, `cmd:layer.convert_to_tilemap` | yes | They edit pixels. |
| `cmd:frame.create`, `cmd:frame.duplicate`, `cmd:frame.delete` | no; automatic cels are still created on a locked layer by `frame.create` | Whole-frame structure (ADR-0462). |
| `cmd:frame.move`, `cmd:frame.reverse` | yes, when a cel of a locked layer lies in the moved or reversed range | Those cels change their frame. |
| `cmd:layer.merge_down` | yes, for the source or the target (`err:layer.locked`) | It edits the target pixels and removes the source (`classic-gaps/layer-merge.md` §2 and §5; ADR-1157). |
| `cmd:cel.create`, `cmd:cel.delete`, `cmd:cel.set_properties`, `cmd:cel.link`, `cmd:cel.unlink` | yes | Direct cel edits. |
| `cmd:cel.move` | yes, for the source or destination layer | Moves cel content. |
| `cmd:cel.translate` | yes, for the layer of any named cel (`err:layer.locked`), and a Background cel is refused (`err:cel.background_immovable`) | Changes cel positions (`classic-gaps/tool-options.md` §5.2). |
| `cmd:tilemap.create`, `cmd:tilemap.set_cells`, `cmd:tilemap.resize` | yes | Direct tilemap edits. |
| `cmd:tileset.write_tile` | yes, when a locked tilemap layer uses the tileset | Its output changes (`tilesets.md` §5.1). |

A command refused by a lock returns `err:layer.locked` (or the part-A draw code `err:draw.layer_locked`) and changes nothing.

### REQ-PXL-410 — Layer creation places layers in the tree

- **Statement:** A new layer is inserted at its placement without changing the order or ids of other layers.
- **Priority:** must

#### AC-PXL-410.1 — Insertion keeps the order of the other layers

- **Criterion:** For 1000 random insertions into random trees of up to 50 layers, the sequence of previously existing layers in the depth-first order of the tree is unchanged.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, pxl_random_insertion_case,
        all(A, id(layer),
            all(Bq, id(layer),
                holds(layer.listed(A, array.map(layer.tree_nodes(state(I), sprite(I)), N => id(N))) and layer.listed(Bq, array.map(layer.tree_nodes(state(I), sprite(I)), N => id(N))))
                => holds((layer.index_of(A, array.map(layer.tree_nodes(state(I), sprite(I)), N => id(N))) < layer.index_of(Bq, array.map(layer.tree_nodes(state(I), sprite(I)), N => id(N))))
                         == (layer.index_of(A, array.map(layer.tree_nodes(layer.created_state(state(I), replica(I), document(I), sprite(I), kind(I), name(I), placement(I), flags(I), opacity(I), blend(I)), sprite(I)), N => id(N))) < layer.index_of(Bq, array.map(layer.tree_nodes(layer.created_state(state(I), replica(I), document(I), sprite(I), kind(I), name(I), placement(I), flags(I), opacity(I), blend(I)), sprite(I)), N => id(N)))))))).
evidence := sampled(gen.InsertionInTree, 1000).
```

#### AC-PXL-410.2 — The derived flag is set by no layer command

- **Criterion:** For 300 random `cmd:layer.create` payloads with `flags.derived` true, the command returns `err:layer.invalid_property` with the state unchanged; for 300 random payloads with it false the new layer has `derived` false. For 300 random `cmd:layer.set_properties` patches of every field, `derived` of the layer is unchanged. For 200 sprites with a derived layer, `cmd:layer.duplicate` of it creates a layer with `derived` false and every other flag equal, and `cmd:layer.delete` of it removes it and leaves the sprite with no derived layer (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pxl_create_payload_derived_true_case,
        holds(cmd:layer.create(document(P), sprite(P), kind(P), name(P), placement(P), flags(P), opacity(P), blend(P), replica(P), state(P)) == Err("layer.invalid_property")))
    & all(P, pxl_create_payload_derived_false_case,
        holds(derived(flags(layer.of(layer.created_state(state(P), replica(P), document(P), sprite(P), kind(P), name(P), placement(P), flags(P), opacity(P), blend(P)), document(P), sprite(P), layer(layer.created_receipt(state(P), replica(P), document(P), sprite(P), placement(P)))))) == false))
    & all(P, pxl_set_properties_patch_case,
        holds(derived(flags(layer.of(layer.patched_state(state(P), document(P), sprite(P), layer(P), patch(P)), document(P), sprite(P), layer(P))))
              == derived(flags(layer.of(state(P), document(P), sprite(P), layer(P))))))
    & all(S, pxl_derived_layer_duplicate_case,
        holds(derived(flags(layer.of(layer.duplicated_state(state(S), replica(S), document(S), sprite(S), layer(S), placement(S)), document(S), sprite(S), layer(layer.duplicated_receipt(state(S), replica(S), document(S), sprite(S), layer(S), placement(S)))))) == false
              and flags(layer.of(layer.duplicated_state(state(S), replica(S), document(S), sprite(S), layer(S), placement(S)), document(S), sprite(S), layer(layer.duplicated_receipt(state(S), replica(S), document(S), sprite(S), layer(S), placement(S))))) == layer.flags_with_derived(flags(map.get(layers(sprite_of(state(S), document(S), sprite(S))), layer(S))), false))
        & all(L, id(layer),
            holds(map.has(layers(sprite_of(layer.removed_state(state(S), document(S), sprite(S), layer(S)), document(S), sprite(S))), L)) => holds(\+ derived(flags(map.get(layers(sprite_of(layer.removed_state(state(S), document(S), sprite(S), layer(S)), document(S), sprite(S))), L)))))).
evidence := [sampled(gen.CreatePayloadDerivedTrue, 300), sampled(gen.CreatePayloadDerivedFalse, 300), sampled(gen.SetPropertiesPatch, 300), sampled(gen.DerivedLayerDuplicate, 200)].
```

### REQ-PXL-411 — Layer limit

- **Statement:** A sprite holds at most 4096 layers, counting groups.
- **Priority:** must

#### AC-PXL-410.3 — Layer creation refuses background and reference misuse

- **Criterion:** `cmd:layer.create` with `flags.background` true returns `err:layer.invalid_property` for each of the 3 kinds, and with `flags.reference` true on a Group or a Tilemap kind returns `err:layer.reference_requires_image`; each case leaves the state equal by `PartialEq` and creates no `background_colour`. With `flags.reference` true on an Image kind the command succeeds. Zero tolerance.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, pxl_layer_kind_tag,
        holds(cmd:layer.create(document(pxl.layer_fixture()), sprite(pxl.layer_fixture()), layer.kind_for(T, state(pxl.layer_fixture())), name(pxl.layer_fixture()), placement(pxl.layer_fixture()), LayerFlags(true, false, false, true, false, false, false, false, false), opacity(pxl.layer_fixture()), blend(pxl.layer_fixture()), replica(pxl.layer_fixture()), state(pxl.layer_fixture())) == Err("layer.invalid_property")))
    & all(T, pxl_non_image_kind_tag,
        holds(cmd:layer.create(document(pxl.layer_fixture()), sprite(pxl.layer_fixture()), layer.kind_for(T, state(pxl.layer_fixture())), name(pxl.layer_fixture()), placement(pxl.layer_fixture()), LayerFlags(true, false, false, false, true, false, false, false, false), opacity(pxl.layer_fixture()), blend(pxl.layer_fixture()), replica(pxl.layer_fixture()), state(pxl.layer_fixture())) == Err("layer.reference_requires_image")))
    & holds(case(cmd:layer.create(document(pxl.layer_fixture()), sprite(pxl.layer_fixture()), Image(), name(pxl.layer_fixture()), placement(pxl.layer_fixture()), LayerFlags(true, false, false, false, true, false, false, false, false), opacity(pxl.layer_fixture()), blend(pxl.layer_fixture()), replica(pxl.layer_fixture()), state(pxl.layer_fixture())),
                 [ Ok(R) => background_colour(layer.of(fst(R), document(pxl.layer_fixture()), sprite(pxl.layer_fixture()), layer.new_id(state(pxl.layer_fixture()), replica(pxl.layer_fixture())))) == None()
                 , Err(_) => false ])).
evidence := [exhaustive, exhaustive, concrete].
```

#### AC-PXL-411.1 — The 4097th layer is refused

- **Criterion:** Creating the 4097th layer returns `err:layer.limit_exceeded` and the state is unchanged.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(layer.total(state(pxl.full_layers_fixture()), document(pxl.full_layers_fixture()), sprite(pxl.full_layers_fixture())) == limit.layer_count_max
              and cmd:layer.create(document(pxl.full_layers_fixture()), sprite(pxl.full_layers_fixture()), kind(pxl.full_layers_fixture()), name(pxl.full_layers_fixture()), placement(pxl.full_layers_fixture()), flags(pxl.full_layers_fixture()), opacity(pxl.full_layers_fixture()), blend(pxl.full_layers_fixture()), replica(pxl.full_layers_fixture()), state(pxl.full_layers_fixture())) == Err("layer.limit_exceeded")).
evidence := concrete.
```

### REQ-PXL-412 — Layer kinds and their allowed content

- **Statement:** A group holds no cels. An image layer holds image cels. A tilemap layer holds tilemap cels only, and its tileset is the tileset named by its kind; no patch changes that tileset, and `cmd:layer.set_properties` refuses a `tileset` patch with `err:layer.tileset_change_refused`.
- **Priority:** must

#### AC-PXL-412.1 — Wrong content is refused

- **Criterion:** Creating an image cel on a group returns `err:cel.wrong_layer_kind`; creating an image cel on a tilemap layer returns the same code; checked for 100 random layer kinds.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, pxl_group_or_tilemap_layer_case,
        holds(cmd:cel.create(document(K), sprite(K), layer(K), frame(K), Position(0, 0), Empty((1, 1)), replica(K), state(K)) == Err("cel.wrong_layer_kind"))).
evidence := sampled(gen.RandomLayerKind, 100).
```

### REQ-PXL-413 — Deleting a layer deletes its subtree and cels

- **Statement:** Deleting a layer deletes its descendants and every cel they own, and nothing else.
- **Priority:** must

#### AC-PXL-413.1 — Delete removes exactly the subtree

- **Criterion:** For 1000 random trees and random layers, the set of removed layers equals the subtree of the layer, and the set of removed cels equals the cels of those layers. Checked by set equality.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl_random_tree_case,
        all(L, id(layer),
            holds(map.has(layers(sprite_of(state(T), document(T), sprite(T))), L))
            => holds(map.has(layers(sprite_of(layer.removed_state(state(T), document(T), sprite(T), layer(T)), document(T), sprite(T))), L) == (\+ layer.in_subtree(sprite_of(state(T), document(T), sprite(T)), layer(T), L))))
        & all(C, id(cel),
            holds(map.has(cels(sprite_of(state(T), document(T), sprite(T))), C))
            => holds(map.has(cels(sprite_of(layer.removed_state(state(T), document(T), sprite(T), layer(T)), document(T), sprite(T))), C)
                     == (\+ layer.in_subtree(sprite_of(state(T), document(T), sprite(T)), layer(T), layer(map.get(cels(sprite_of(state(T), document(T), sprite(T))), C))))))).
evidence := sampled(gen.RandomTree, 1000).
```

#### AC-PXL-413.2 — A locked layer can be deleted and the undo restores it

- **Criterion:** `cmd:layer.delete` on a layer with `flags.locked` true (and on one with `flags.movement_locked` true) succeeds, never returns `err:layer.locked`, removes the layer and its cels, and its undo restores the layer, its flags and its cels so that the state equals the state before by `PartialEq`. Zero tolerance.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(case(cmd:layer.delete(document(pxl.locked_layer_fixture()), sprite(pxl.locked_layer_fixture()), layer(pxl.locked_layer_fixture()), state(pxl.locked_layer_fixture())), [Ok(_) => true, Err(_) => false]) and sprite_of(history.undone_state(layer.removed_state(state(pxl.locked_layer_fixture()), document(pxl.locked_layer_fixture()), sprite(pxl.locked_layer_fixture()), layer(pxl.locked_layer_fixture())), actor(pxl.locked_layer_fixture()), document(pxl.locked_layer_fixture())), document(pxl.locked_layer_fixture()), sprite(pxl.locked_layer_fixture())) == sprite_of(state(pxl.locked_layer_fixture()), document(pxl.locked_layer_fixture()), sprite(pxl.locked_layer_fixture())))
    & holds(case(cmd:layer.delete(document(pxl.movement_locked_layer_fixture()), sprite(pxl.movement_locked_layer_fixture()), layer(pxl.movement_locked_layer_fixture()), state(pxl.movement_locked_layer_fixture())), [Ok(_) => true, Err(_) => false]) and sprite_of(history.undone_state(layer.removed_state(state(pxl.movement_locked_layer_fixture()), document(pxl.movement_locked_layer_fixture()), sprite(pxl.movement_locked_layer_fixture()), layer(pxl.movement_locked_layer_fixture())), actor(pxl.movement_locked_layer_fixture()), document(pxl.movement_locked_layer_fixture())), document(pxl.movement_locked_layer_fixture()), sprite(pxl.movement_locked_layer_fixture())) == sprite_of(state(pxl.movement_locked_layer_fixture()), document(pxl.movement_locked_layer_fixture()), sprite(pxl.movement_locked_layer_fixture()))).
evidence := [concrete, concrete].
```

### REQ-PXL-414 — Duplication copies the subtree with new ids

- **Statement:** A duplicated layer subtree gets new ids for every layer and cel, and its image content equals the source content in every cel.
- **Priority:** must

#### AC-PXL-414.1 — Duplicate equality of content

- **Criterion:** For 300 generated subtrees, every copied image cel's pixel buffer equals its source's (RAS `PixelBuffer` equality), and no id is shared with the source.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, pxl_subtree_case,
        holds(array.all(layer.duplicate_image_cel_pairs(state(G), replica(G), document(G), sprite(G), layer(G), placement(G)), Q => cel.pixels_of(sprite_of(layer.duplicated_state(state(G), replica(G), document(G), sprite(G), layer(G), placement(G)), document(G), sprite(G)), map.get(cels(sprite_of(layer.duplicated_state(state(G), replica(G), document(G), sprite(G), layer(G), placement(G)), document(G), sprite(G))), snd(Q))) == cel.pixels_of(sprite_of(layer.duplicated_state(state(G), replica(G), document(G), sprite(G), layer(G), placement(G)), document(G), sprite(G)), map.get(cels(sprite_of(layer.duplicated_state(state(G), replica(G), document(G), sprite(G), layer(G), placement(G)), document(G), sprite(G))), fst(Q)))))
        & holds(map.size(layers(sprite_of(layer.duplicated_state(state(G), replica(G), document(G), sprite(G), layer(G), placement(G)), document(G), sprite(G)))) == map.size(layers(sprite_of(state(G), document(G), sprite(G)))) + layer.subtree_size(state(G), document(G), sprite(G), layer(G))
                and map.size(cels(sprite_of(layer.duplicated_state(state(G), replica(G), document(G), sprite(G), layer(G), placement(G)), document(G), sprite(G)))) == map.size(cels(sprite_of(state(G), document(G), sprite(G)))) + array.len(layer.duplicate_cels(state(G), document(G), sprite(G), layer(G))))).
evidence := sampled(gen.Subtree, 300).
```

#### AC-PXL-414.2 — Copy names fit the limit

- **Criterion:** For a source name of 128 bytes and for a multibyte name of 128 bytes whose byte 123 is inside a character, the copy's name is at most 128 bytes,
  ends with ` copy`, is valid UTF-8, and the duplicate is accepted; checked by table test (zero tolerance).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(str.byte_len(layer.name_text(name(layer.of(layer.duplicated_state(state(pxl.name_128_fixture()), replica(pxl.name_128_fixture()), document(pxl.name_128_fixture()), sprite(pxl.name_128_fixture()), layer(pxl.name_128_fixture()), placement(pxl.name_128_fixture())), document(pxl.name_128_fixture()), sprite(pxl.name_128_fixture()), layer(layer.duplicated_receipt(state(pxl.name_128_fixture()), replica(pxl.name_128_fixture()), document(pxl.name_128_fixture()), sprite(pxl.name_128_fixture()), layer(pxl.name_128_fixture()), placement(pxl.name_128_fixture()))))))) =< limit.layer_name_max and str.ends_with(layer.name_text(name(layer.of(layer.duplicated_state(state(pxl.name_128_fixture()), replica(pxl.name_128_fixture()), document(pxl.name_128_fixture()), sprite(pxl.name_128_fixture()), layer(pxl.name_128_fixture()), placement(pxl.name_128_fixture())), document(pxl.name_128_fixture()), sprite(pxl.name_128_fixture()), layer(layer.duplicated_receipt(state(pxl.name_128_fixture()), replica(pxl.name_128_fixture()), document(pxl.name_128_fixture()), sprite(pxl.name_128_fixture()), layer(pxl.name_128_fixture()), placement(pxl.name_128_fixture())))))), " copy") and str.valid_utf8(layer.name_text(name(layer.of(layer.duplicated_state(state(pxl.name_128_fixture()), replica(pxl.name_128_fixture()), document(pxl.name_128_fixture()), sprite(pxl.name_128_fixture()), layer(pxl.name_128_fixture()), placement(pxl.name_128_fixture())), document(pxl.name_128_fixture()), sprite(pxl.name_128_fixture()), layer(layer.duplicated_receipt(state(pxl.name_128_fixture()), replica(pxl.name_128_fixture()), document(pxl.name_128_fixture()), sprite(pxl.name_128_fixture()), layer(pxl.name_128_fixture()), placement(pxl.name_128_fixture()))))))) and case(cmd:layer.duplicate(document(pxl.name_128_fixture()), sprite(pxl.name_128_fixture()), layer(pxl.name_128_fixture()), placement(pxl.name_128_fixture()), replica(pxl.name_128_fixture()), state(pxl.name_128_fixture())), [Ok(_) => true, Err(_) => false]))
    & holds(str.byte_len(layer.name_text(name(layer.of(layer.duplicated_state(state(pxl.multibyte_name_fixture()), replica(pxl.multibyte_name_fixture()), document(pxl.multibyte_name_fixture()), sprite(pxl.multibyte_name_fixture()), layer(pxl.multibyte_name_fixture()), placement(pxl.multibyte_name_fixture())), document(pxl.multibyte_name_fixture()), sprite(pxl.multibyte_name_fixture()), layer(layer.duplicated_receipt(state(pxl.multibyte_name_fixture()), replica(pxl.multibyte_name_fixture()), document(pxl.multibyte_name_fixture()), sprite(pxl.multibyte_name_fixture()), layer(pxl.multibyte_name_fixture()), placement(pxl.multibyte_name_fixture()))))))) =< limit.layer_name_max and str.ends_with(layer.name_text(name(layer.of(layer.duplicated_state(state(pxl.multibyte_name_fixture()), replica(pxl.multibyte_name_fixture()), document(pxl.multibyte_name_fixture()), sprite(pxl.multibyte_name_fixture()), layer(pxl.multibyte_name_fixture()), placement(pxl.multibyte_name_fixture())), document(pxl.multibyte_name_fixture()), sprite(pxl.multibyte_name_fixture()), layer(layer.duplicated_receipt(state(pxl.multibyte_name_fixture()), replica(pxl.multibyte_name_fixture()), document(pxl.multibyte_name_fixture()), sprite(pxl.multibyte_name_fixture()), layer(pxl.multibyte_name_fixture()), placement(pxl.multibyte_name_fixture())))))), " copy") and str.valid_utf8(layer.name_text(name(layer.of(layer.duplicated_state(state(pxl.multibyte_name_fixture()), replica(pxl.multibyte_name_fixture()), document(pxl.multibyte_name_fixture()), sprite(pxl.multibyte_name_fixture()), layer(pxl.multibyte_name_fixture()), placement(pxl.multibyte_name_fixture())), document(pxl.multibyte_name_fixture()), sprite(pxl.multibyte_name_fixture()), layer(layer.duplicated_receipt(state(pxl.multibyte_name_fixture()), replica(pxl.multibyte_name_fixture()), document(pxl.multibyte_name_fixture()), sprite(pxl.multibyte_name_fixture()), layer(pxl.multibyte_name_fixture()), placement(pxl.multibyte_name_fixture()))))))) and case(cmd:layer.duplicate(document(pxl.multibyte_name_fixture()), sprite(pxl.multibyte_name_fixture()), layer(pxl.multibyte_name_fixture()), placement(pxl.multibyte_name_fixture()), replica(pxl.multibyte_name_fixture()), state(pxl.multibyte_name_fixture())), [Ok(_) => true, Err(_) => false])).
evidence := [concrete, concrete].
```

### REQ-PXL-415 — Layer properties are typed and validated

- **Statement:** Every layer property has the type and range of `types.md` §5. The name rule of `types.md` §5.1 applies.
- **Priority:** must

#### AC-PXL-415.1 — Names with control characters are refused

- **Criterion:** Names containing U+0000..U+001F or U+007F, empty names and names of 129 bytes are refused with `err:layer.invalid_name`; a 128-byte name is accepted. Checked on 200 generated names.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(N, pxl_invalid_layer_name_case,
        holds(cmd:layer.create(document(N), sprite(N), kind(N), name(N), placement(N), flags(N), opacity(N), blend(N), replica(N), state(N)) == Err("layer.invalid_name")))
    & holds(case(cmd:layer.create(document(pxl.name_128_fixture()), sprite(pxl.name_128_fixture()), kind(pxl.name_128_fixture()), name(pxl.name_128_fixture()), placement(pxl.name_128_fixture()), flags(pxl.name_128_fixture()), opacity(pxl.name_128_fixture()), blend(pxl.name_128_fixture()), replica(pxl.name_128_fixture()), state(pxl.name_128_fixture())), [Ok(_) => true, Err(_) => false])).
evidence := [sampled(gen.LayerName, 200), concrete].
```

### REQ-PXL-416 — Visibility and lock

- **Statement:** A hidden layer is not drawn in viewport, flatten or export. A hidden image layer is still paintable: it accepts every edit that a visible layer accepts (AC-PXL-040.1), and visibility never affects `err:draw.layer_not_paintable`, which depends only on the layer kind, the reference flag and the lock. A locked layer refuses every edit of its cels and every move, and its visibility is still changeable. A layer with `movement_locked` refuses only move, group and ungroup.
- **Priority:** must

#### AC-PXL-416.1 — Hidden layers are excluded from flatten

- **Criterion:** For 300 generated sprites with random visibility, the flatten of a frame equals the flatten of the same sprite with hidden layers removed (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_random_visibility_sprite_case,
        holds(layer.flatten_frame(sprite_of(state(S), document(S), sprite(S)), frame(S))
              == layer.flatten_frame(sprite.without_hidden_layers(sprite_of(state(S), document(S), sprite(S))), frame(S)))).
evidence := sampled(gen.VisibilitySprite, 300).
```

#### AC-PXL-416.2 — Locked layers refuse edits

- **Criterion:** Every cel-editing command on a locked layer returns `err:layer.locked` or the draw code `err:draw.layer_locked` (part A), and the state is unchanged.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl.cel_editing_command,
        holds(pxl.locked_layer_call(C) == Err("layer.locked") or pxl.locked_layer_call(C) == Err("draw.layer_locked"))).
evidence := exhaustive.
```

#### AC-PXL-416.4 — Editable with lock movement set

- **Criterion:** For a layer decoded from a layer chunk with the Editable bit set and the lock-movement bit set (`locked` false, `movement_locked` true): `cmd:layer.move`, `cmd:layer.group` (as a member) and `cmd:layer.ungroup` (as a child or the group) return `err:layer.locked` and leave the state equal by `PartialEq`; `cmd:cel.create`, a part A draw command on its cel and `cmd:layer.set_properties` patching `opacity` succeed; a hidden layer of the same flags is still paintable. Encoding the layer writes bit 2 set and bit 4 set. Zero tolerance.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(cmd:layer.move(document(pxl.lock_movement_fixture()), sprite(pxl.lock_movement_fixture()), layer(pxl.lock_movement_fixture()), placement(pxl.lock_movement_fixture()), state(pxl.lock_movement_fixture())) == Err("layer.locked")
              and cmd:layer.group(document(pxl.lock_movement_fixture()), sprite(pxl.lock_movement_fixture()), [layer(pxl.lock_movement_fixture())], group_name(pxl.lock_movement_fixture()), replica(pxl.lock_movement_fixture()), state(pxl.lock_movement_fixture())) == Err("layer.locked")
              and cmd:layer.ungroup(document(pxl.lock_movement_child_fixture()), sprite(pxl.lock_movement_child_fixture()), group(pxl.lock_movement_child_fixture()), state(pxl.lock_movement_child_fixture())) == Err("layer.locked")
              and cmd:layer.ungroup(document(pxl.lock_movement_group_fixture()), sprite(pxl.lock_movement_group_fixture()), group(pxl.lock_movement_group_fixture()), state(pxl.lock_movement_group_fixture())) == Err("layer.locked")
              and case(cmd:cel.create(document(pxl.lock_movement_fixture()), sprite(pxl.lock_movement_fixture()), layer(pxl.lock_movement_fixture()), frame(pxl.lock_movement_fixture()), Position(0, 0), Empty((1, 1)), replica(pxl.lock_movement_fixture()), state(pxl.lock_movement_fixture())), [Ok(_) => true, Err(_) => false])
              and case(pxl.paint_call(pxl.lock_movement_fixture()), [Ok(_) => true, Err(_) => false])
              and case(cmd:layer.set_properties(document(pxl.lock_movement_fixture()), sprite(pxl.lock_movement_fixture()), layer(pxl.lock_movement_fixture()), layer.patch_of("opacity", 128), state(pxl.lock_movement_fixture())), [Ok(_) => true, Err(_) => false])
              and case(pxl.paint_call(pxl.lock_movement_hidden_fixture()), [Ok(_) => true, Err(_) => false])
              and layer.chunk_flags(layer.of(state(pxl.lock_movement_fixture()), document(pxl.lock_movement_fixture()), sprite(pxl.lock_movement_fixture()), layer(pxl.lock_movement_fixture()))) /\ 2 == 2
              and layer.chunk_flags(layer.of(state(pxl.lock_movement_fixture()), document(pxl.lock_movement_fixture()), sprite(pxl.lock_movement_fixture()), layer(pxl.lock_movement_fixture()))) /\ 4 == 4).
evidence := concrete.
```

#### AC-PXL-416.3 — The lock table of §4.1 holds for every command

- **Criterion:** For each row of the table of §4.1, a unit test runs the command over a sprite whose layer is locked and checks the result: a refused row returns
  its named code and leaves the state equal by `PartialEq`; an allowed row succeeds with the effect stated in its command's semantics. Zero tolerance.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, pxl.lock_table_row,
        (holds(pxl.lock_table_refuses(R)) => holds(pxl.lock_table_call(R) == Err(pxl.lock_table_code(R))))
        & (holds(\+ pxl.lock_table_refuses(R)) => holds(case(pxl.lock_table_call(R), [Ok(_) => true, Err(_) => false])))).
evidence := exhaustive.
```

### REQ-PXL-417 — Layer opacity and blend mode use RAS formulas

- **Statement:** A layer's contribution to a frame is the RAS compositing of its cel with `CompositeParams { cel_opacity: cel.opacity, layer_opacity: layer.opacity, blend: layer.blend }` (`raster/compositing.md` §8.1 to §8.3). Part C defines no compositing formula of its own.
- **Priority:** must

#### AC-PXL-417.1 — Layer opacity equals RAS composite

- **Criterion:** For 500 random cel and layer opacity and blend combinations on random pixels, the flattened pixel equals `raster::composite` with the same `CompositeParams` (zero tolerance).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, pxl_opacity_blend_case,
        holds(layer.flatten_pixel(sprite_of(state(C), document(C), sprite(C)), frame(C), x(C), y(C)) == ras.composite_pixel(Rgba8(0, 0, 0, 0), cel.pixel_at(sprite_of(state(C), document(C), sprite(C)), cel.at(sprite_of(state(C), document(C), sprite(C)), layer(C), frame(C)), x(C), y(C)), opacity(cel.at(sprite_of(state(C), document(C), sprite(C)), layer(C), frame(C))), opacity(map.get(layers(sprite_of(state(C), document(C), sprite(C))), layer(C))), blend(map.get(layers(sprite_of(state(C), document(C), sprite(C))), layer(C)))))).
evidence := sampled(gen.OpacityBlendCase, 500).
```

### REQ-PXL-418 — Continuous and prefer-linked flags

- **Statement:** `prefer_linked_cels` and `continuous` change only how later-created cels are made by `cmd:frame.create` (cels.md §4). Setting them never
  changes existing cels. On a tilemap layer both flags are stored and round-tripped but create no cel (decision: they apply to image layers only).
- **Priority:** must

#### AC-PXL-418.1 — Setting the flags leaves cels unchanged

- **Criterion:** Setting either flag on 200 random layers leaves every cel of the sprite equal in content, position, opacity and z-index.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, pxl_random_layer_flags_case,
        all(C, id(cel),
            holds(map.has(cels(sprite_of(state(L), document(L), sprite(L))), C))
            => holds(content(map.get(cels(sprite_of(layer.patched_state(state(L), document(L), sprite(L), layer(L), patch(L)), document(L), sprite(L))), C)) == content(map.get(cels(sprite_of(state(L), document(L), sprite(L))), C))
                     and position(map.get(cels(sprite_of(layer.patched_state(state(L), document(L), sprite(L), layer(L), patch(L)), document(L), sprite(L))), C)) == position(map.get(cels(sprite_of(state(L), document(L), sprite(L))), C))
                     and opacity(map.get(cels(sprite_of(layer.patched_state(state(L), document(L), sprite(L), layer(L), patch(L)), document(L), sprite(L))), C)) == opacity(map.get(cels(sprite_of(state(L), document(L), sprite(L))), C))
                     and z_index(map.get(cels(sprite_of(layer.patched_state(state(L), document(L), sprite(L), layer(L), patch(L)), document(L), sprite(L))), C)) == z_index(map.get(cels(sprite_of(state(L), document(L), sprite(L))), C))))).
evidence := sampled(gen.RandomLayerFlags, 200).
```

### REQ-PXL-419 — Moving layers and groups

- **Statement:** A move keeps every id and every cel. A group cannot be moved into itself or a descendant.
- **Priority:** must

#### AC-PXL-419.1 — Move never creates a cycle

- **Criterion:** For 1000 random move commands, a move into a descendant is refused with `err:layer.cycle` and every accepted move yields an acyclic tree satisfying INV-PXL-401.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, pxl_random_move_case,
        (holds(layer.placement_in_subtree(state(M), document(M), sprite(M), layer(M), placement(M)))
         => holds(cmd:layer.move(document(M), sprite(M), layer(M), placement(M), state(M)) == Err("layer.cycle")))
        & (holds(\+ layer.placement_in_subtree(state(M), document(M), sprite(M), layer(M), placement(M)))
           => holds(layer.tree_shape_valid(sprite_of(layer.moved_state(state(M), document(M), sprite(M), layer(M), placement(M)), document(M), sprite(M)))))).
evidence := sampled(gen.RandomMoveRandomMove, 1000).
```

### REQ-PXL-420 — Move is one undoable step

- **Statement:** Undoing a move restores every sibling list to its previous order.
- **Priority:** must

#### AC-PXL-420.1 — Move undo restores the tree

- **Criterion:** For 500 random moves, move followed by undo yields a tree equal to the original by `PartialEq`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, pxl_random_move_case,
        holds(layers(sprite_of(history.undone_state(layer.moved_state(state(M), document(M), sprite(M), layer(M), placement(M)), actor(M), document(M)), document(M), sprite(M))) == layers(sprite_of(state(M), document(M), sprite(M))) and root_layers(sprite_of(history.undone_state(layer.moved_state(state(M), document(M), sprite(M), layer(M), placement(M)), actor(M), document(M)), document(M), sprite(M))) == root_layers(sprite_of(state(M), document(M), sprite(M))))).
evidence := sampled(gen.RandomMoveRandomMove, 500).
```

### REQ-PXL-421 — Grouping and ungrouping preserve order and content

- **Statement:** Grouping and ungrouping keep the relative order of the layers, their ids and their cels.
- **Priority:** must

#### AC-PXL-421.1 — Group then ungroup is the identity

- **Criterion:** For 500 random sibling sets, group followed by ungroup yields the original tree by `PartialEq`, except for the group id that is removed.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_sibling_set_case,
        holds(layers(sprite_of(layer.ungrouped_state(layer.grouped_state(state(S), replica(S), document(S), sprite(S), layers(S), group_name(S)), document(S), sprite(S), layer(layer.grouped_receipt(state(S), replica(S), document(S), sprite(S), layers(S), group_name(S)))), document(S), sprite(S))) == layers(sprite_of(state(S), document(S), sprite(S))) and root_layers(sprite_of(layer.ungrouped_state(layer.grouped_state(state(S), replica(S), document(S), sprite(S), layers(S), group_name(S)), document(S), sprite(S), layer(layer.grouped_receipt(state(S), replica(S), document(S), sprite(S), layers(S), group_name(S)))), document(S), sprite(S))) == root_layers(sprite_of(state(S), document(S), sprite(S))))).
evidence := sampled(gen.SiblingSet, 500).
```

#### AC-PXL-421.2 — Group defaults

- **Criterion:** For 300 random groupings, the new group layer equals the default values of the "Group defaults" paragraph of `cmd:layer.group` in every field except
  its id, its name and its children (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, pxl_grouping_case,
        holds(kind(layer.of(layer.grouped_state(state(G), replica(G), document(G), sprite(G), layers(G), group_name(G)), document(G), sprite(G), layer(layer.grouped_receipt(state(G), replica(G), document(G), sprite(G), layers(G), group_name(G))))) == Group()
              and opacity(layer.of(layer.grouped_state(state(G), replica(G), document(G), sprite(G), layers(G), group_name(G)), document(G), sprite(G), layer(layer.grouped_receipt(state(G), replica(G), document(G), sprite(G), layers(G), group_name(G))))) == 255
              and blend(layer.of(layer.grouped_state(state(G), replica(G), document(G), sprite(G), layers(G), group_name(G)), document(G), sprite(G), layer(layer.grouped_receipt(state(G), replica(G), document(G), sprite(G), layers(G), group_name(G))))) == Normal()
              and flags(layer.of(layer.grouped_state(state(G), replica(G), document(G), sprite(G), layers(G), group_name(G)), document(G), sprite(G), layer(layer.grouped_receipt(state(G), replica(G), document(G), sprite(G), layers(G), group_name(G))))) == LayerFlags(true, false, false, false, false, false, false, false, false)
              and background_colour(layer.of(layer.grouped_state(state(G), replica(G), document(G), sprite(G), layers(G), group_name(G)), document(G), sprite(G), layer(layer.grouped_receipt(state(G), replica(G), document(G), sprite(G), layers(G), group_name(G))))) == None()
              and user_data(layer.of(layer.grouped_state(state(G), replica(G), document(G), sprite(G), layers(G), group_name(G)), document(G), sprite(G), layer(layer.grouped_receipt(state(G), replica(G), document(G), sprite(G), layers(G), group_name(G))))) == user_data.empty())).
evidence := sampled(gen.Grouping, 300).
```

## 5. Reference layers

### REQ-PXL-424 — Reference layers are visible but never exported

- **Statement:** A reference layer is an image layer with the `reference` flag. It is drawn in the viewport when visible. It is excluded from every flatten used by export, sprite sheets and the thumbnail of a sprite, and it is not paintable.
- **Priority:** must
- ADR-0461 records the decision.

#### AC-PXL-424.1 — Export output excludes reference layers

- **Criterion:** For 300 generated sprites with reference layers, the export flatten equals the flatten of the sprite with reference layers removed (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_sprite_with_reference_layers_case,
        holds(layer.export_flatten(sprite_of(state(S), document(S), sprite(S)), frame(S))
              == layer.flatten_frame(sprite.without_reference_layers(sprite_of(state(S), document(S), sprite(S))), frame(S)))).
evidence := sampled(gen.SpriteWithReferenceLayers, 300).
```

#### AC-PXL-424.2 — Reference flag requires an image layer

- **Criterion:** Setting `reference` on a group or tilemap layer returns `err:layer.reference_requires_image`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, pxl_non_image_kind_tag,
        holds(cmd:layer.set_properties(document(pxl.kind_fixture(T)), sprite(pxl.kind_fixture(T)), layer(pxl.kind_fixture(T)), layer.patch_of("reference", true), state(pxl.kind_fixture(T))) == Err("layer.reference_requires_image"))).
evidence := exhaustive.
```

## 6. Queries

### type:LayerQuery — Payload enum of the `layer` namespace

- **Owner:** PXL

One variant per `qry:layer.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum LayerQuery {
    Tree { sprite: Id<Sprite> },
    Get { sprite: Id<Sprite>, layer: Id<Layer> },
}
```

### qry:layer.tree — Read the layer tree

- **Satisfies:** REQ-PXL-410, REQ-PXL-425
- **Gating:** REQ-PXL-410, REQ-PXL-425
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite> }`.
- **Result:** `Vector<LayerNode>` in depth-first order, bottom first at each level: `LayerNode { id, name, kind, flags, opacity, blend, parent: Option<Id<Layer>>, depth: u32, cel_frames: Vector<Id<Frame>> }`.
- **Errors:** err:sprite.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite)` | `err:sprite.not_found` | `REQ-PXL-425` |
| 2 | `true` | `ok(layer.tree_nodes(State, Sprite))` | `REQ-PXL-410`, `REQ-PXL-425` |

`layer.tree_nodes(State, Sprite)` is the depth-first list of section 1, bottom first at each level (`REQ-PXL-425`). The query changes no state.

### qry:layer.get — Read one layer

- **Satisfies:** REQ-PXL-410
- **Gating:** REQ-PXL-410
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite>, layer: Id<Layer> }`.
- **Result:** `LayerNode` (as above) plus `user_data`.
- **Errors:** err:sprite.not_found, err:layer.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite)` | `err:sprite.not_found` | `REQ-PXL-410` |
| 2 | `\+ layer.exists_in_sprite(State, Sprite, Layer)` | `err:layer.not_found` | `REQ-PXL-410` |
| 3 | `true` | `ok(layer.node_with_user_data(State, Sprite, Layer))` | `REQ-PXL-410` |

`layer.node_with_user_data` is the `LayerNode` of the section with the layer's `user_data`, and the query changes no state.

### REQ-PXL-425 — Tree query is pure and ordered

- **Statement:** `qry:layer.tree` returns the tree in the order defined in §1 and never changes state.
- **Priority:** must

#### AC-PXL-425.1 — Query order matches the stored order

- **Criterion:** For 500 generated sprites, the depth-first sequence of ids from `qry:layer.tree` equals the order derived independently from `root_layers` and `children` (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_sprite_case,
        holds(case(qry:layer.tree(sprite(S), state(S)),
                   [ Ok(N) => array.map(N, X => id(X)) == layer.dfs_ids(root_layers(sprite_of(state(S), document(S), sprite(S))), layers(sprite_of(state(S), document(S), sprite(S))))
                   , Err(_) => false ]))).
evidence := sampled(gen.SpriteSprite, 500).
```

## 7. Tests

### TEST-PXL-410 — Layer insertion and tree order
- **Verifies:** AC-PXL-410.1, AC-PXL-410.2, AC-PXL-410.3, AC-PXL-425.1
- **Method:** Property test over 1000 random insertions with the tree generator of `types.md` §14, and the 300, 300, 300 and 200 generated cases of AC-PXL-410.2.

### TEST-PXL-411 — Layer limit
- **Verifies:** AC-PXL-411.1
- **Method:** Create 4097 layers in one sprite and check the 4097th.

### TEST-PXL-412 — Layer kind content rules
- **Verifies:** AC-PXL-412.1
- **Method:** For each of 100 random kinds, attempt image and tilemap cel creation.

### TEST-PXL-413 — Subtree delete
- **Verifies:** AC-PXL-413.1, AC-PXL-413.2
- **Method:** Random trees, delete, compare removed sets.

### TEST-PXL-414 — Duplicate content and ids
- **Verifies:** AC-PXL-414.1, AC-PXL-414.2
- **Method:** Duplicate 300 subtrees and compare pixel buffers and id sets; table test of the name boundaries.

### TEST-PXL-415 — Layer name rules
- **Verifies:** AC-PXL-415.1
- **Method:** Table test of 200 generated names at the boundaries 0, 1, 128, 129 bytes and control characters.

### TEST-PXL-416 — Visibility and lock behaviour
- **Verifies:** AC-PXL-416.1, AC-PXL-416.2, AC-PXL-416.3, AC-PXL-416.4
- **Method:** Flatten comparison for 300 sprites; lock refusal for each cel command kind; every row of the §4.1 table over a locked layer.

### TEST-PXL-417 — Layer blend equals RAS compositing
- **Verifies:** AC-PXL-417.1
- **Method:** Exhaustive opacity and blend combinations on random pixels against `raster::composite`.

### TEST-PXL-418 — Flags do not change existing cels
- **Verifies:** AC-PXL-418.1
- **Method:** Set flags on 200 layers and compare every cel.

### TEST-PXL-419 — Move acyclicity
- **Verifies:** AC-PXL-419.1
- **Method:** 1000 random moves with cycle attempts.

### TEST-PXL-420 — Move undo identity
- **Verifies:** AC-PXL-420.1
- **Method:** 500 random moves with undo, `PartialEq` comparison.

### TEST-PXL-421 — Group and ungroup identity
- **Verifies:** AC-PXL-421.1, AC-PXL-421.2
- **Method:** 500 random sibling sets; 300 groupings compared with the group defaults.

### TEST-PXL-422 — Background uniqueness and fixed properties
- **Verifies:** AC-PXL-422.1, AC-PXL-422.2, AC-PXL-422.3, AC-PXL-422.4
- **Method:** 2000 random commands with the uniqueness check; the two fixed-property refusals as unit tests; 300 random conversions.

### TEST-PXL-423 — Background flatten opacity
- **Verifies:** AC-PXL-423.1
- **Method:** 500 generated background cels against the RAS composite of the background colour.

### TEST-PXL-424 — Reference layers excluded from export
- **Verifies:** AC-PXL-424.1, AC-PXL-424.2
- **Method:** Export comparison for 300 sprites; kind refusal unit test.

## 8. Platform, security and resource notes

- Layer commands are platform-independent and produce bit-identical results (contracts §10).
- A payload with more than 1024 layer ids in `LayerGroup` is refused by the envelope decoder with `err:layer.limit_exceeded`.
- No layer command reads a file or a clock.

## 9. Payload and result types

### type:LayerPlacement

- **Owner:** PXL

```rust
pub enum LayerPlacement {
    Root { above: Option<Id<Layer>> },                       // None: top of root_layers
    InGroup { group: Id<Layer>, above: Option<Id<Layer>> },  // None: top of the group's children
}
```

`above` names a sibling that must already be in the target list; the new or moved layer is inserted directly
above it. A placement naming a non-sibling is `err:layer.invalid_placement`, and so is a destination group that is not a group of the sprite (`layer.placement_invalid` of the rows of `cmd:layer.create`, `cmd:layer.duplicate` and `cmd:layer.move`).

### type:LayerPatch

- **Owner:** PXL

```rust
pub struct LayerPatch {
    pub name: Option<LayerName>,
    pub visible: Option<bool>,
    pub locked: Option<bool>,
    pub movement_locked: Option<bool>,
    pub opacity: Option<u8>,
    pub blend: Option<BlendMode>,
    pub prefer_linked_cels: Option<bool>,
    pub continuous: Option<bool>,
    pub collapsed: Option<bool>,
    pub reference: Option<bool>,
    pub user_data: Option<UserData>,
    pub tileset: Option<Id<Tileset>>,      // always refused when Some (err:layer.tileset_change_refused)
}
```

### type:LayerReceipt

- **Owner:** PXL

```rust
pub struct LayerReceipt {
    pub layer: Id<Layer>,
    pub parent: Option<Id<Layer>>,
    pub index_in_parent: u32,
    pub created: Vector<Id<Layer>>,        // only for duplicate, ungroup and group (see each command)
    pub removed: Vector<Id<Layer>>,        // only for delete: the deleted layer and its descendants, in depth-first order
    pub removed_cels: u32,                 // only for delete: cels removed
}
```

### type:BackgroundTarget

- **Owner:** PXL

```rust
pub enum BackgroundTarget {
    Background { fill: PixelValue },   // fill in the sprite's colour mode (the variant of the mode); stored as Layer.background_colour
    Transparent,
}
```

### type:LayerNode

- **Owner:** PXL

```rust
pub struct LayerNode {
    pub id: Id<Layer>,
    pub name: LayerName,
    pub kind: LayerKind,
    pub flags: LayerFlags,
    pub opacity: u8,
    pub blend: BlendMode,
    pub parent: Option<Id<Layer>>,        // the group that lists the layer, or None for root layers (computed, §1.5)
    pub depth: u32,                       // number of groups above the layer (§1.4)
    pub cel_frames: Vector<Id<Frame>>,    // frames at which the layer has a cel, in frame_order
}
```

## 10. Glossary of this file

- **Background layer** (`term:background-layer`): The sprite's one opaque bottom layer, always `root_layers[0]`.
- **Reference layer** (`term:reference-layer`): An image layer drawn in the viewport and excluded from exports.
- **Group** (`term:group-layer`): A layer whose children are an ordered list of layers and which owns no cels.
