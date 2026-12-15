# Selection state: the mask of a sprite, its modes and its saved slots

Owner: PXL (Part B). Namespace `mask` (contracts.md §9.1: `mask.*` is the pixel selection of a sprite, document
state, undoable). This file defines the state that every selection command and every clipped pixel operation reads.
The commands are in `commands.md`; the shape algorithms in `shapes-and-wand.md`; modification and saved slots in
`modify-and-slots.md`.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-200 | Mask state lives in the sprite and is undoable |
| Requirement | REQ-PXL-204 | Selection combine modes |
| Requirement | REQ-PXL-212 | Mask scope and clipping of every pixel operation |
| Requirement | REQ-PXL-213 | Bound sprites: derived layers are read-only |
| Invariant | INV-PXL-200 | A mask is either absent or non-empty and lies in the coordinate range |
| Invariant | INV-PXL-201 | Mask commands never change pixels |
| Invariant | INV-PXL-202 | Pixel operations write only inside the mask |
| Type | type:MaskState | The mask state of one sprite |
| Type | type:MaskShape | The geometry of a new selection |
| Type | type:MaskCombine | Replace, Add, Subtract, Intersect |
| Type | type:SavedMaskSlot | Index of a saved selection, 0 to 15 |
| Type | type:OpScope | The cels a pixel operation writes |
| Type | type:WandOptions | Seed, tolerance, contiguity and sample source of the magic wand |
| Type | type:PxlCommandCase | One generated case of a criterion: a state, a command to apply to it, and the actor |
| Type | type:PxlBaseCase | A state, a command, the sprite it names and a frame: the base of the cases that add layers. |
| Type | type:PxlBoundCase | A base case and the layers of a bound sprite: one override layer, one plain layer and one derived layer. |
| Type | type:PxlCommandSequence | A state, a sprite and at most eight mask commands applied in order. |

Types from other owners used here, not redefined: `RasterMask`, `RasterRect`, `PixelValue`, `PaletteIndex`,
`ColorMode`, `Palette`, `PixelBuffer` (RAS); `Vec2` (GEO); `SampleSource`, `CelTarget`, `PointerButton` (PXL
Part A, `colour.md` §2 and `stroke-model.md` §2); `Id`, `Sprite`, `Frame`, `Layer`, `Cel`, `LayerKind` (PXL Part C,
`_interfaces.md`).

## 2. Data structures

### type:MaskState

- **Owner:** PXL

The selection of one sprite. It is a field of the sprite named `mask` (`Sprite.mask: MaskState`); part C adds the field to
its `Sprite` type, and the request is recorded in `_interfaces.md` §2 (Part C row). PER serialises the field with the sprite
under that name (`_interfaces.md` §2, PER row). It is document state: every change is a command with one history entry (REQ-PXL-200). The selection is per sprite, not per
layer and not per session; the session object selection of UI and `selection.*` (contracts §9.1) is a different thing.

```rust
pub struct MaskState {
    pub current: Option<RasterMask>,                  // None: no selection. Some: never empty (INV-PXL-200)
    pub previous: Option<RasterMask>,                 // the mask that the last deselect or replace removed
    pub saved: OrdMap<SavedMaskSlot, RasterMask>,     // named saved selections, at most 16 entries (§4)
}
```

`MaskState::default()` is `{ current: None, previous: None, saved: empty }`. `OrdMap` is the ordered persistent map
of ADR-0009.

### type:SavedMaskSlot

- **Owner:** PXL

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct SavedMaskSlot(pub u8);   // valid range 0..=15; construction outside the range is err:mask.slot_out_of_range
```

### type:MaskCombine

- **Owner:** PXL

How a new shape or a new wand result combines with `current`. The boundary maps the pointer modifiers to it
(`navigation-picking.md` of Part A defines the key rules for the tools; Part B's rule is in §3.2 below).

```rust
pub enum MaskCombine { Replace, Add, Subtract, Intersect }
```

### type:MaskShape

- **Owner:** PXL

The geometry of a new selection, in raster coordinates (contracts §7.2: origin at the canvas top-left, +x right, +y
down, pixel `(x, y)` covers `[x, x+1) × [y, y+1)`).

```rust
pub enum MaskShape {
    Rect { rect: RasterRect },                      // rectangular marquee: pixel-aligned rectangle
    RoundedRect { rect: RasterRect, corner_radius: u16 }, // rectangular marquee with a corner radius (shapes-and-wand.md §2.4)
    Ellipse { rect: RasterRect },                   // elliptical marquee inscribed in rect
    Lasso { points: Vec<Vec2> },                    // freehand closed path; the closing segment is implicit
    Polygon { vertices: Vec<Vec2> },                // polygonal lasso; closed
}
```

Limits and validation are in `shapes-and-wand.md` §2 and the error codes are in `errors.md`.

### type:WandOptions

- **Owner:** PXL

Parameters of the magic wand and of select-by-color (`shapes-and-wand.md` §4 and §5).

```rust
pub struct WandOptions {
    pub seed_x: i32,              // seed pixel; unused by select-by-color
    pub seed_y: i32,
    pub tolerance: u8,            // 0..=255, passed to the RAS tolerance test (ADR-0476)
    pub contiguous: bool,         // true: only pixels connected to the seed; false: every matching pixel
    pub sample: SampleSource,     // Layer: the target cel only; VisibleComposite: visible layers composited at the frame
}
```

### type:OpScope

- **Owner:** PXL

The cels that a pixel operation (transform, colour replacement, adjustment, filter, crop-free image operation) writes.
Every pixel-writing operation in Part B takes one `OpScope`. The core never reads the timeline selection; the boundary
converts the user's timeline selection into the explicit list (ADR-0473).

```rust
pub enum OpScope {
    Cels(Vec<CelTarget>),                  // explicit cels; at most 10,000 entries (§4)
    Sprite { sprite: Id<Sprite> },          // every cel of every frame of every paintable, unlocked, non-derived image layer
}
```

- `Cels` entries name a layer and frame. An entry whose cel does not exist is skipped and counted in the receipt
  (`skipped_cels`), not an error, because an empty cel is transparent everywhere and the operation has nothing to do
  there. An entry whose layer does not exist is `err:mask.target_not_found`; a locked layer is
  `err:image.layer_locked`; a group or tilemap layer, or an image layer with the reference flag (ADR-0461 and
  `structure/layers.md` §5), is `err:image.layer_not_paintable`. A reference layer is an image layer by kind
  (`structure/types.md` §2 lists `LayerKind` as Image, Group and Tilemap only), so the refusal is decided by its flag.
- `Sprite` skips locked layers and non-paintable layers silently and counts them in `skipped_layers`. Non-paintable
  means a group or tilemap layer or an image layer with the reference flag. On a bound sprite it also skips every derived
  layer (a derived layer is read-only, REQ-PXL-213) and counts it in `skipped_layers`; the derived cels stay bit-identical
  (ADR-0486). A hidden layer is not skipped: it is written by both scopes. Visibility affects only composites (the visible-composite sample of `shapes-and-wand.md` §4.1, copy
  merged and flatten with `visible_only`), never the writes of an operation.
- All `CelTarget.sprite` values of a `Cels` list must equal the command's sprite id, else
  `err:mask.target_not_found`.
- Every Part B command that names a target (`OpScope::Cels`, the wand, select by colour, select by content and the
  clipboard commands) takes a `CelTarget`, the cel form of Part A's `DrawTarget` (`tools/stroke-model.md` §2). The
  `DrawTarget::Override` form exists only in Part A's `draw.*` commands; Part B has no operation on an override pixel
  entry, so no Part B payload can carry one and no refusal code for it is needed (ADR-0473).

### type:ScopeReceipt

- **Owner:** PXL

The result of every pixel-writing command that takes an `OpScope` (`transform.*` with a scope, `image.adjustments`, filters,
`image.replace_color`, `image.clear`). `draw` is Part A's `DrawReceipt`. `skipped_cels` counts `Cels` entries whose cel does not exist and
`Sprite`-scope cels that are absent from their layer; `skipped_layers` counts the layers that an `OpScope::Sprite` skips
(locked, non-paintable or derived; §2 above and `selection/index.md` §13). A `Cels` scope never skips a layer: it refuses
(`err:image.derived_layer` and its siblings).

```rust
pub struct ScopeReceipt {
    pub draw: DrawReceipt,        // Part A, stroke-model.md §2: changed_pixels, tiles_touched, bounds
    pub skipped_cels: u32,
    pub skipped_layers: u32,
}
```

### type:ImageReceipt

- **Owner:** PXL

The receipt of the `image.*` namespace (ARCH's `CommandReceipt` carries it as one variant, `rulings-r1` R2.12). Scope writes
return `Scope`; whole-sprite commands return `Convert` (`color-image/convert-replace.md` §5).

```rust
pub enum ImageReceipt {
    Scope(ScopeReceipt),
    Convert(ConvertReceipt),      // type of color-image/convert-replace.md §5
}
```

## 3. Behaviour

### 3.1 Change model

Every Part B command that changes `MaskState` (the `mask.*` commands of `commands.md`, and the transform commands of
`transform/transform.md` that move the mask) produces exactly one new `MaskState`. The `previous` rule is:

1. When a command changes a non-empty `current` to a different value, `previous` becomes the old `current`.
2. When a command changes `current` from `None` to a value, `previous` is unchanged.
3. When a command leaves `current` equal to its old value, `previous` is unchanged.
4. `save` and `delete_saved` change `saved` only and leave `previous` unchanged.

`cmd:mask.reselect` sets `current := previous` and then applies rule 1 or rule 2 to the value it replaces, so a second
reselect returns to the same selection (AC-PXL-207.2).

### 3.2 Combine rule

Let `old = current` (empty if `None`) and `new` the mask produced by the shape or wand. The result is:

| `MaskCombine` | Result |
|---|---|
| `Replace` | `new` |
| `Add` | `old ∪ new` (`old` empty: `new`) |
| `Subtract` | `old − new`; empty result becomes `None` |
| `Intersect` | `old ∩ new`; empty result becomes `None` |

A new mask that is empty after clipping (a rectangle entirely outside the canvas) is combined by the same table: `Replace` and
`Intersect` give `None`; `Add` and `Subtract` leave `old` unchanged (AC-PXL-201.2).

Subtract and Intersect with `old = None` produce `None` (nothing is selected, nothing to subtract from). Union,
difference and intersection are the RAS boolean operations on `RasterMask` (`fill-and-masks.md`, consumed).

Boundary modifier mapping (UI; not a core rule; recorded in ADR-1194, which supersedes ADR-0018 and so restores the modifier sentence of ADR-0473 item 2): a drag with the primary button is `Replace`; a primary drag with
Shift is `Add`; a primary drag with Alt and Shift is `Subtract`; a primary drag with Ctrl and Shift is `Intersect`; a drag with the secondary button is `Subtract`, and with Shift `Intersect` (the last is an Eidovra extra kept from ADR-0018).
These are the combine modifiers of the reference editor's selection documentation. The key meanings
are those of `editor/pixel/tools/navigation-picking.md` §5, the single source of modifier meanings for every part, and the
conflict with the press-phase switches there (Alt is the temporary Eyedropper, Ctrl the temporary Move) is resolved by the exact-chord rule of
`selection/drop-and-modifiers.md` §5: on a selection tool a switch applies only when its modifier is held alone, and a chord with Shift is a combine chord.
The other action modifiers (translating, scaling and rotating a selection) are in `selection/drop-and-modifiers.md` §4 to §7.

```noema mask.change
def mask.stored :: raster_mask -> option(raster_mask).
mask.stored(M) := ( raster.pixel_count(M) == 0 -> None() ; Some(M) ).

def mask.union_opt :: option(raster_mask) -> option(raster_mask) -> option(raster_mask).
mask.union_opt(O, N) := case(O, [ None() => N
                                , Some(A) => case(N, [ None() => Some(A), Some(B) => Some(raster.union(A, B)) ]) ]).

def mask.subtract_opt :: option(raster_mask) -> option(raster_mask) -> option(raster_mask).
mask.subtract_opt(O, N) := case(O, [ None() => None()
                                   , Some(A) => case(N, [ None() => Some(A), Some(B) => mask.stored(raster.subtract(A, B)) ]) ]).

def mask.intersect_opt :: option(raster_mask) -> option(raster_mask) -> option(raster_mask).
mask.intersect_opt(O, N) := case(O, [ None() => None()
                                    , Some(A) => case(N, [ None() => None(), Some(B) => mask.stored(raster.intersect(A, B)) ]) ]).

def mask.combine :: option(raster_mask) -> option(raster_mask) -> mask_combine -> option(raster_mask).
mask.combine(O, N, X) := case(X, [ Replace() => N
                                 , Add() => mask.union_opt(O, N)
                                 , Subtract() => mask.subtract_opt(O, N)
                                 , Intersect() => mask.intersect_opt(O, N) ]).

def mask.changed :: mask_state -> option(raster_mask) -> mask_state.
mask.changed(M, New) := MaskState(New, case(current(M), [ None() => previous(M)
                                                        , Some(Old) => ( New == Some(Old) -> previous(M) ; Some(Old) ) ]), saved(M)).

def mask.current_of :: app_state -> id(document) -> id(sprite) -> option(raster_mask).
mask.current_of(State, Document, Sprite) := current(mask(sprite_of(State, Document, Sprite))).

def mask.previous_of :: app_state -> id(document) -> id(sprite) -> option(raster_mask).
mask.previous_of(State, Document, Sprite) := previous(mask(sprite_of(State, Document, Sprite))).

def sprite.with_mask :: sprite -> mask_state -> sprite.
sprite.with_mask(S, V) := Sprite(id(S), name(S), size(S), colour_mode(S), pixel_ratio(S), palette(S), frames(S), frame_order(S), layers(S), root_layers(S), cels(S), tilemaps(S), tilesets(S), tags(S), slices(S), grid(S), guides(S), user_data(S), V, fx(S), hardware(S), cycles(S), palette_policy(S), material_groups(S), bake_links(S), directional_sets(S), render_references(S)).

def mask.with_state :: app_state -> id(document) -> id(sprite) -> mask_state -> app_state.
mask.with_state(State, Document, Sprite, M) :=
    with_sprites(State, Document, map.insert(sprites(document_of(State, Document)), Sprite, sprite.with_mask(sprite_of(State, Document, Sprite), M))).

def mask.after_deselect :: app_state -> id(document) -> id(sprite) -> app_state.
mask.after_deselect(State, Document, Sprite) :=
    mask.with_state(State, Document, Sprite, mask.changed(mask(sprite_of(State, Document, Sprite)), None())).

def mask.after_reselect :: app_state -> id(document) -> id(sprite) -> app_state.
mask.after_reselect(State, Document, Sprite) :=
    mask.with_state(State, Document, Sprite, mask.changed(mask(sprite_of(State, Document, Sprite)), previous(mask(sprite_of(State, Document, Sprite))))).
```

### 3.3 Clipping rule

Every pixel operation that writes a cel (`transform.*`, `image.*` writing operations, `clipboard.paste`, `draw.*` of
Part A through the Part A clip) writes only pixels whose coordinates are inside `current` when `current` is `Some`
(INV-PXL-202). When `current` is `None`, the whole cel is the target. The clip is applied per pixel as the coverage of
`current` at that pixel (a `RasterMask` is one-bit per pixel, so coverage is 0 or 1 and no blending at edges occurs).

### 3.4 Mask coordinates versus cel coordinates

A `RasterMask` is in sprite (canvas) coordinates. A cel is positioned in the canvas by its origin (part C). The clip
of a cel pixel at canvas position `(x, y)` is `current.contains(x, y)`. Cel origin is never added twice.

The canvas of a sprite is the rectangle at the origin of its size.

```noema pxl.canvas
def pxl.canvas :: sprite -> raster_rect.
pxl.canvas(S) := RasterRect(0, 0, width(size(S)), height(size(S))).
```

## 4. Limits

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.mask_slot_max` | `15` | slot index | `REQ-PXL-210` |
| `limit.mask_vertices_min` | `3` | vertices | `REQ-PXL-203` |
| `limit.mask_vertices_max` | `10000` | vertices | `REQ-PXL-203` |
| `limit.mask_points_max` | `200000` | points | `REQ-PXL-203` |
| `limit.mask_coord_max` | `65536` | raster coordinate units | `REQ-PXL-203` |
| `limit.mask_modify_min` | `1` | pixels | `REQ-PXL-208` |
| `limit.mask_modify_max` | `64` | pixels | `REQ-PXL-208` |
| `limit.mask_cels_max` | `10000` | cels | `REQ-PXL-212` |
| `limit.mask_work_max` | `16777216` | pixels | `REQ-PXL-200` |


| Limit | Value | Enforced by |
|---|---|---|
| Saved mask slots per sprite | 16 | err:mask.slot_out_of_range |
| Vertices of a polygonal lasso | 10,000 | err:mask.too_many_vertices |
| Points of a freehand lasso | 200,000 (3,200,000 bytes at 16 bytes per `Vec2`, inside the 4 MiB command envelope of `architecture/rulings-r1.md` R2.11) | err:mask.too_many_points |
| Coordinate range of shape points | `[-65536.0, 65536.0]` per axis | err:mask.invalid_point |
| Cels in one `OpScope::Cels` | 10,000 | err:mask.work_limit_exceeded |
| Modify amount | 1 to 64 pixels | err:mask.invalid_modify_amount |
| Mask pixels evaluated per command | 16,777,216 | err:mask.work_limit_exceeded |
| Tolerance | 0 to 255 | `u8` type; JSON values outside it are rejected by the envelope decoder with err:mask.invalid_tolerance |

The per-command work limit counts pixels of the mask's bounding box, not pixels set, so it is computed before any
evaluation from `RasterRect` arithmetic.

## 5. Invariants

#### INV-PXL-200 — Mask well-formedness

- **Statement:** `MaskState.current` and `MaskState.previous` are either `None` or hold a `RasterMask` with at least one
  set pixel whose bounds lie inside the coordinate range of `RasterRect` (`pixel-buffer.md`). `saved` has at most 16
  entries, each non-empty. No command produces a state violating this; a result that would be empty is stored as `None`.
- **Verification:** property

```formal
statement := all(K, pxl_command_case,
        holds(array.all([current(mask(pxl.after(K))), previous(mask(pxl.after(K)))],
                        Slot => array.all(option.items(Slot), M => raster.pixel_count(M) >= 1 and raster.bounds_in_range(M)))
              and array.len(map.values(saved(mask(pxl.after(K))))) =< limit.mask_slot_max + 1
              and array.all(map.values(saved(mask(pxl.after(K)))), M => raster.pixel_count(M) >= 1))).
evidence := universal.
```

#### INV-PXL-201 — Mask commands never change pixels

- **Statement:** Every `mask.*` command leaves every cel's `PixelBuffer` value bit-identical; only `MaskState` changes.
- **Verification:** property

```formal
statement := all(K, pxl_command_case,
        holds(command.namespace(command(K)) == "mask")
        => (holds(cels(pxl.after(K)) == cels(pxl.before(K)))
            & holds(sprite.with_mask(pxl.after(K), mask(pxl.before(K))) == pxl.before(K)))).
evidence := universal.
```

#### INV-PXL-202 — Pixel operations write only inside the mask

- **Statement:** For every Part B pixel-writing command with `current = Some(m)`, every changed pixel `(x, y)` satisfies
  `m.contains(x, y)`; pixels outside `m` are bit-identical before and after.
- **Verification:** property

```formal
statement := all(K, pxl_command_case, all(M, raster_mask,
        (holds(command.is_writing(command(K)) and current(mask(pxl.before(K))) == Some(M))
         => holds(array.all(map.values(cels(pxl.before(K))),
                  Ce => array.all(pxl.changed_pixels(Ce, pxl.cel_after(K, Ce)), P => raster.contains(M, fst(P), snd(P)))))))).
evidence := universal.
```

## 6. Requirements

### REQ-PXL-200 — Mask state lives in the sprite and is undoable

- **Statement:** The selection of a sprite is `MaskState` stored in the sprite. Each `mask.*` command that changes it is
  one history entry (PER), and undo restores the previous `MaskState` exactly.
- **Priority:** must

#### AC-PXL-200.1 — Undo restores the mask exactly

- **Criterion:** For 10,000 random sequences of 1 to 8 `mask.*` commands applied to random sprites, undoing all of them
  yields a `MaskState` equal (`==`) to the initial one; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_sequence,
        holds(1 =< array.len(commands(K)) and array.len(commands(K)) =< 8)
        => holds(mask(sprite_of(pxl.undone_all(K), document(K), sprite(K))) == mask(sprite_of(state(K), document(K), sprite(K))))).
evidence := sampled(gen.MaskCommandSequence, 10000).
```

#### AC-PXL-200.2 — Selection is not stored per layer

- **Criterion:** After `mask.select_rect` on sprite S, reading the mask from any layer or frame of S returns the same
  `current`; the `MaskState` has one entry for the sprite. Verified over 1,000 random sprites with 1 to 8 layers.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_rect_case,
        all(L, id(layer), all(F, id(frame),
            (holds(sprite.has_layer(L, sprite_of(pxl.rect_selected(K), document(K), sprite(K))) and sprite.has_frame(F, sprite_of(pxl.rect_selected(K), document(K), sprite(K))))
             => holds(pxl.clip_mask_of_cel(sprite_of(pxl.rect_selected(K), document(K), sprite(K)), L, F)
                      == current(mask(sprite_of(pxl.rect_selected(K), document(K), sprite(K))))))))).
evidence := sampled(gen.SpriteWithLayers, 1000).
```

### REQ-PXL-204 — Selection combine modes

- **Statement:** Every shape and wand command takes a `MaskCombine` and applies the rule of §3.2 exactly.
- **Priority:** must

#### AC-PXL-204.1 — Combine table

- **Criterion:** On a 2 × 2 canvas, for every ordered pair (old, new) drawn from the 16 values `None` and the 15
  non-empty masks, and each of the four modes (1,024 checks), the result equals the rule of §3.2, including the `None`
  cases; zero mismatches.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(O, pxl.mask_2x2, all(N, pxl.mask_2x2, all(X, mask_combine,
        holds(mask.combine(O, N, X)
              == case(X, [ Replace() => N
                         , Add() => mask.union_opt(O, N)
                         , Subtract() => mask.subtract_opt(O, N)
                         , Intersect() => mask.intersect_opt(O, N) ]))))).
evidence := exhaustive.
```

#### AC-PXL-204.2 — Commands apply the combine rule

- **Criterion:** For each selection command that takes `MaskCombine` and each of the four modes, over 500 random initial
  masks, the result equals the rule of §3.2 applied to the command's own mask; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, mask_combine, all(K, pxl_command_case,
        holds(command.has_combine(command(K)))
        => holds(pxl.result_mask(K, S) == mask.combine(current(mask(pxl.before(K))), pxl.result_mask(K, Replace()), S)))).
evidence := sampled_each(gen.CommandCaseOfStratum, 500).
```

### REQ-PXL-212 — Mask scope and clipping

- **Statement:** Every pixel-writing Part B command applies the clipping rule of §3.3 to the cels named by its
  `OpScope`, and reports skipped cels and layers in its receipt.
- **Priority:** must

#### AC-PXL-212.1 — Clipping holds for every writing command

- **Criterion:** For each Part B writing command and 500 random masks and scopes, INV-PXL-202 holds; zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case, all(M, raster_mask,
        (holds(command.is_writing(command(K)) and current(mask(pxl.before(K))) == Some(M))
         => holds(array.all(map.values(cels(pxl.before(K))),
                  Ce => array.all(pxl.changed_pixels(Ce, pxl.cel_after(K, Ce)), P => raster.contains(M, fst(P), snd(P)))))))).
evidence := sampled(gen.WritingCommandMaskScope, 500).
```

#### AC-PXL-212.3 — Reference and hidden layers in both scopes

- **Criterion:** For 500 random sprites that contain one reference image layer and one hidden image layer each, with an
  `OpScope::Sprite` over the sprite and an `OpScope::Cels` naming a cel of each: the reference layer's cel is unchanged and
  counted in `skipped_layers` under `Sprite` and refused with `err:image.layer_not_paintable` under `Cels`; the hidden
  layer's cel is written under both scopes. Zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_layers_case,
        holds(pxl.cel_of(pxl.run(base(K), Sprite(sprite(base(K)))), base(K), reference(K)) == pxl.cel_of(state(base(K)), base(K), reference(K)))
        & holds(skipped_layers(pxl.receipt(base(K), Sprite(sprite(base(K))))) == pxl.skippable_layers(sprite_of(state(base(K)), document(base(K)), sprite(base(K)))))
        & holds(cmd.apply(state(base(K)), command.with_scope(command(base(K)), Cels([CelTarget(sprite(base(K)), frame(base(K)), reference(K))]))) == Err("image.layer_not_paintable"))
        & holds(pxl.cel_of(pxl.run(base(K), Sprite(sprite(base(K)))), base(K), hidden(K)) \== pxl.cel_of(state(base(K)), base(K), hidden(K)))
        & holds(pxl.cel_of(pxl.run(base(K), Cels([CelTarget(sprite(base(K)), frame(base(K)), hidden(K))])), base(K), hidden(K)) \== pxl.cel_of(state(base(K)), base(K), hidden(K)))).
evidence := sampled(gen.ReferenceAndHiddenSprite, 500).
```

#### AC-PXL-212.2 — Skipped counts are exact

- **Criterion:** A `Sprite` scope over a sprite with `L` locked layers, `G` group layers, `T` tilemap layers and `D` derived
  layers, reports `skipped_layers = L + G + T + D`. The test draws only sprites in which each layer has at most one of these
  properties, so each skipped layer is counted once; `D` is zero for an unbound sprite. Checked for 1,000 random sprites;
  zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_layers_case,
        holds(array.count(map.values(layers(sprite_of(state(base(K)), document(base(K)), sprite(base(K))))),
                          L => locked(flags(L)) or kind(L) == Group() or ((\+ layer.kind_is_image(kind(L))) and kind(L) \== Group()) or derived(flags(L)))
              == array.count(map.values(layers(sprite_of(state(base(K)), document(base(K)), sprite(base(K))))), L => locked(flags(L)))
                 + array.count(map.values(layers(sprite_of(state(base(K)), document(base(K)), sprite(base(K))))), L => kind(L) == Group())
                 + array.count(map.values(layers(sprite_of(state(base(K)), document(base(K)), sprite(base(K))))), L => (\+ layer.kind_is_image(kind(L))) and kind(L) \== Group())
                 + array.count(map.values(layers(sprite_of(state(base(K)), document(base(K)), sprite(base(K))))), L => derived(flags(L))))
        => holds(skipped_layers(pxl.receipt(base(K), Sprite(sprite(base(K)))))
                 == array.count(map.values(layers(sprite_of(state(base(K)), document(base(K)), sprite(base(K))))), L => locked(flags(L)))
                    + array.count(map.values(layers(sprite_of(state(base(K)), document(base(K)), sprite(base(K))))), L => kind(L) == Group())
                    + array.count(map.values(layers(sprite_of(state(base(K)), document(base(K)), sprite(base(K))))), L => (\+ layer.kind_is_image(kind(L))) and kind(L) \== Group())
                    + array.count(map.values(layers(sprite_of(state(base(K)), document(base(K)), sprite(base(K))))), L => derived(flags(L))))).
evidence := sampled(gen.SkipCountSprite, 1000).
```

### REQ-PXL-213 — Bound sprites: derived layers are read-only

- **Statement:** On a sprite bound by a render binding (`contracts.md` §3.1), a derived layer is read-only for every Part B
  writing command. Override layers and plain raster layers are written as ordinary image layers, in their own stored space;
  the edit space and the conflict rules are EDIT's (`editor/non-destructive/`) and are not checked here.
- **Priority:** must

#### AC-PXL-213.1 — Derived layers are skipped or refused

- **Criterion:** For 500 random bound sprites with derived, override and plain image layers: an `OpScope::Sprite` writes every override and plain cel, leaves every derived cel bit-identical, and reports the derived layers in `skipped_layers`; an `OpScope::Cels` entry naming a derived cel returns `err:image.derived_layer` and changes nothing. Zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_bound_case,
        holds(pxl.cel_of(pxl.run(base(K), Sprite(sprite(base(K)))), base(K), override_layer(K)) \== pxl.cel_of(state(base(K)), base(K), override_layer(K))
              and pxl.cel_of(pxl.run(base(K), Sprite(sprite(base(K)))), base(K), plain(K)) \== pxl.cel_of(state(base(K)), base(K), plain(K)))
        & holds(pxl.cel_of(pxl.run(base(K), Sprite(sprite(base(K)))), base(K), derived(K)) == pxl.cel_of(state(base(K)), base(K), derived(K)))
        & holds(skipped_layers(pxl.receipt(base(K), Sprite(sprite(base(K)))))
                == array.count(map.values(layers(sprite_of(state(base(K)), document(base(K)), sprite(base(K))))), L => derived(flags(L))))
        & holds(cmd.apply(state(base(K)), command.with_scope(command(base(K)), Cels([CelTarget(sprite(base(K)), frame(base(K)), derived(K))]))) == Err("image.derived_layer"))).
evidence := sampled(gen.BoundDerivedOverridePlain, 500).
```

#### AC-PXL-213.2 — Every writing command refuses or skips derived layers

- **Criterion:** For 500 random bound sprites with one derived, one override and one plain image layer, and for each writing
  command of `selection/index.md` §13 (`image.*`; `transform.*` with a `Cels` scope; `clipboard.cut`, `clipboard.paste` and
  `clipboard.layer_from_selection` with `cut`): a `Cels` scope or target that names the derived cel returns the derived-layer
  error of its namespace (`err:image.derived_layer`, `err:transform.derived_layer` or `err:clipboard.derived_layer`) and changes
  nothing; an `OpScope::Sprite` leaves the derived cel bit-identical, counts its layer in `skipped_layers` and writes the override
  and plain cels. Every whole-sprite command (`image.canvas_size`, `image.sprite_size`, `image.crop`, `image.trim`,
  `image.flatten`, `image.convert_mode`, `image.quantize`, and `transform.flip` or `transform.rotate_quarter` with
  `FlipTarget::Sprite`) returns its derived-layer error on each of the 500 sprites and changes nothing. Zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_bound_case,
        holds(command.is_writing(command(base(K))))
        => (holds(cmd.apply(state(base(K)), command.with_scope(command(base(K)), Cels([CelTarget(sprite(base(K)), frame(base(K)), derived(K))])))
                  == Err(command.derived_error(command(base(K)))))
            & holds(pxl.cel_of(pxl.run(base(K), Sprite(sprite(base(K)))), base(K), derived(K)) == pxl.cel_of(state(base(K)), base(K), derived(K)))
            & holds(skipped_layers(pxl.receipt(base(K), Sprite(sprite(base(K)))))
                    == array.count(map.values(layers(sprite_of(state(base(K)), document(base(K)), sprite(base(K))))), L => derived(flags(L))))
            & holds(pxl.cel_of(pxl.run(base(K), Sprite(sprite(base(K)))), base(K), override_layer(K)) \== pxl.cel_of(state(base(K)), base(K), override_layer(K))
                    and pxl.cel_of(pxl.run(base(K), Sprite(sprite(base(K)))), base(K), plain(K)) \== pxl.cel_of(state(base(K)), base(K), plain(K)))))
    & all(K, pxl_bound_case,
        holds(command.is_whole_sprite(command(base(K))))
        => holds(cmd.apply(state(base(K)), command(base(K))) == Err(command.derived_error(command(base(K)))))).
evidence := [sampled(gen.BoundDerivedOverridePlain, 500), sampled(gen.BoundDerivedOverridePlain, 500)].
```

## 7. Testing requirements

### TEST-PXL-200 — Verification of INV-PXL-200, AC-PXL-204.1

- **Verifies:** INV-PXL-200, AC-PXL-204.1
- **Method:** exhaustive combine table of AC-PXL-204.1 (the 16 values of a 2 × 2 canvas, 1,024 checks) and property tests for well-formedness after each command.

### TEST-PXL-201 — Verification of AC-PXL-200.1, INV-PXL-201

- **Verifies:** AC-PXL-200.1, INV-PXL-201, AC-PXL-200.2
- **Method:** property test of undo over random command sequences; pixel buffers compared bit for bit before and after each mask command.

### TEST-PXL-202 — Verification of INV-PXL-202, AC-PXL-212.1

- **Verifies:** INV-PXL-202, AC-PXL-212.1, AC-PXL-212.2, AC-PXL-212.3, AC-PXL-213.1, AC-PXL-213.2
- **Method:** property test over every writing command with random masks and scopes; skipped-count unit test over random sprites; unit test of reference and hidden layers in both scopes (AC-PXL-212.3).

## 8. Generated cases of the criteria

The `formal` blocks of the acceptance criteria quantify over generated cases. `PxlCommandCase` is the case "apply one command to one state" that the blocks of every file of the area read through `state(K)`, `command(K)` and `actor(K)`; the other forms of a case (`pxl.before(K)`, `pxl.after(K)`) are defined from these fields.

### type:PxlCommandCase

- **Owner:** PXL

```rust
pub struct PxlCommandCase {
    pub state: AppState,        // the state the command is applied to
    pub command: Command,       // the command applied (its payload names the document and the sprite)
    pub actor: ActorId,         // the actor whose history the command is recorded in
}
```

### type:PxlBaseCase

- **Owner:** PXL

```rust
/// A state, a command, the sprite it names and a frame: the base of the cases that add layers.
pub struct PxlBaseCase {
    pub state: AppState,   // the state the command is applied to
    pub command: Command,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub frame: Id<Frame>,
}
```

### type:PxlBoundCase

- **Owner:** PXL

```rust
/// A base case and the layers of a bound sprite: one override layer, one plain layer and one derived layer.
pub struct PxlBoundCase {
    pub base: PxlBaseCase,
    pub override_layer: Id<Layer>,
    pub plain: Id<Layer>,
    pub derived: Id<Layer>,
}
```

### type:PxlCommandSequence

- **Owner:** PXL

```rust
/// A state, a sprite and at most eight mask commands applied in order.
pub struct PxlCommandSequence {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub commands: Vec<Command>,
}
```
