# Slices: per-frame keys, nine-slice centre and pivot

Owner: PXL (part C). Defines `cmd:slice.*` and `qry:slice.*`, the key rules, the nine-slice centre and the pivot.
The types `Slice`, `SliceKey`, `SliceBounds`, `NineSliceCentre` and `SliceName` are in `types.md` §9.

Sources: the pixel editor Slices documentation (`https://www.pixel-editor.org/docs/slices/`): the slice tool (Shift+C), slice
properties (bounds, 9-slice, pivot), and the JSON export with a `keys` array holding a frame, bounds and centre per key.
The file format slice chunk (`https://github.com/pixel-editor/pixel-editor/blob/main/docs/pxl-file-specs.md`): flag 1 nine-patch,
flag 2 has pivot, a key per frame with origin, size (zero size hides the slice from that frame), centre and pivot. The
documentation does not state how the UI creates a key on a later frame, or whether the nine-slice centre is relative to
the bounds origin; those rules are decisions (ADR-0465).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.slice_count_max` | `4096` | slices | `REQ-PXL-500` |
| `limit.slice_name_max` | `128` | bytes | `REQ-PXL-503` |

## 1. Model

- A slice is a named region whose bounds change over time. Its **keys** are `SliceKey` values keyed by frame id.
- A key applies from its frame up to, not including, the next key's frame in `frame_order`, and from the last key to the end of the sprite.
- Before the first key, the slice does not exist (it is not visible and is absent from the frame's slice list). A slice is created with
  one key, so it has a first key at creation.
- A key whose `bounds` is `SliceBounds::Hidden` hides the slice from its frame onward (the file format's zero-size key).

## 2. Keys and frames

- Keys are keyed by frame id, so a frame has at most one key per slice (INV-PXL-400 style structural rule, stated here).
- Frame commands act on keys as `frames.md` §5 and `types.md` §15 state: a key at a deleted frame is deleted; a key follows its frame on move and reverse.
- A slice whose last key is deleted is deleted (the cascade of §3.3).

### 2.1 Keys of duplicated frames

`cmd:frame.duplicate` copies every key at a copied frame to the new frame (decision of this file): the copy has the same `SliceBounds`, `nine_slice` and
`pivot`, keyed by the new frame id. A slice therefore shows the same bounds at the copy as at its source. Keys of frames outside the duplicated range are
not touched. The slice's name is not changed by the copy, and names stay unique (§5.3).

## 3. Commands

### type:SliceCommand — Payload enum of the `slice` namespace

- **Owner:** PXL

One variant per `cmd:slice.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum SliceCommand {
    Create { document: Id<Document>, sprite: Id<Sprite>, name: SliceName, colour: Rgba8, frame: Id<Frame>, key: SliceKeyInput, user_data: UserData },
    SetKey { document: Id<Document>, sprite: Id<Sprite>, slice: Id<Slice>, frame: Id<Frame>, key: SliceKeyInput },
    DeleteKey { document: Id<Document>, sprite: Id<Sprite>, slice: Id<Slice>, frame: Id<Frame> },
    SetProperties { document: Id<Document>, sprite: Id<Sprite>, slice: Id<Slice>, patch: SlicePatch },
    Delete { document: Id<Document>, sprite: Id<Sprite>, slice: Id<Slice> },
    Copy { document: Id<Document>, sprite: Id<Sprite>, frame: Id<Frame>, slices: Vec<Id<Slice>> },
    Paste { document: Id<Document>, sprite: Id<Sprite>, frame: Id<Frame>, offset: Position },
    Duplicate { document: Id<Document>, sprite: Id<Sprite>, slices: Vec<Id<Slice>>, offset: Position },
    Move { document: Id<Document>, sprite: Id<Sprite>, frame: Id<Frame>, slices: Vec<Id<Slice>>, delta: Position, content_layer: Option<Id<Layer>> },
}
```

The variants `Copy`, `Paste`, `Duplicate` and `Move` are defined in `classic-gaps/slice-ops.md` (REQ-PXL-970 to REQ-PXL-973).

### cmd:slice.create — Create a slice

- **Satisfies:** REQ-PXL-500, REQ-PXL-501
- **Gating:** REQ-PXL-497, REQ-PXL-500, REQ-PXL-501, REQ-PXL-503
- **Effects:** none
- **Limits:** limit.slice_count_max, limit.slice_name_max
- **Generator:** gen.SliceCreate
- **Payload:** `SliceCreate { document: Id<Document>, sprite: Id<Sprite>, name: SliceName, colour: Rgba8, frame: Id<Frame>, key: SliceKeyInput, user_data: UserData }` where `SliceKeyInput { bounds: SliceBounds, nine_slice: Option<NineSliceCentre>, pivot: Option<Position> }`. The default of `colour` is `Rgba8 { r: 0, g: 0, b: 255, a: 255 }`: the boundary (UI, MCP, CLI) fills it when the caller gives none, and the file decoder supplies it for a slice whose user data chunk carries no colour (`formats/pxl-chunks.md` §3.3).
- **Result:** `SliceReceipt { slice: Id<Slice>, key_frame: Id<Frame> }` (type §4).
- **Errors:** err:sprite.not_found, err:frame.not_found, err:slice.name_taken, err:slice.invalid_name, err:slice.invalid_bounds, err:slice.invalid_nine_slice, err:slice.invalid_pivot, err:slice.limit_exceeded, err:document.not_found, err:validate.id_exhausted
- **Undo:** Undoable as one entry: removes the slice.
- **Surfaces:** UI: `ui:tool.slice` (Shift+C, drag then release); `ui:panel.properties` for name and nine-slice and pivot; MCP `slice_create`; CLI `eidovra slice create`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-500` |
| 3 | `\+ frame.exists(State, Document, Sprite, Frame)` | `err:frame.not_found` | `REQ-PXL-500` |
| 4 | `slice.name_in_use(State, Document, Sprite, Name)` | `err:slice.name_taken` | `REQ-PXL-503`, `AC-PXL-503.1` |
| 5 | `slice.name_invalid(Name)` | `err:slice.invalid_name` | `REQ-PXL-503` |
| 6 | `slice.bounds_invalid(Key)` | `err:slice.invalid_bounds` | `REQ-PXL-501`, `AC-PXL-501.1` |
| 7 | `slice.nine_slice_invalid(Key)` | `err:slice.invalid_nine_slice` | `REQ-PXL-501`, `AC-PXL-501.1` |
| 8 | `slice.pivot_invalid(Key)` | `err:slice.invalid_pivot` | `REQ-PXL-501`, `AC-PXL-501.1` |
| 9 | `slice.count(State, Document, Sprite) >= limit.slice_count_max` | `err:slice.limit_exceeded` | `REQ-PXL-500` |
| 10 | `id.exhausted(State, Replica, 1)` | `err:validate.id_exhausted` | `REQ-PXL-401` |
| 11 | `true` | `ok(slice.created_state(State, Replica, Document, Sprite, Name, Colour, Frame, Key, UserData), slice.created_receipt(State, Replica, Frame), [])` | `REQ-PXL-500`, `REQ-PXL-501` |

Row 10 is the id check of `sprite.md` section 1: `id.exhausted(State, Replica, N)` holds when the counter of `Replica` plus `N` minus one reaches `limit.id_counter_max`. The new slice takes one id; its key at `Frame` is a value of the slice, not an entity with an id.

`Key` is the `SliceKeyInput` of the payload. The predicates of rows 6 to 8 are the rules of section 5.1 applied to `Key`: `slice.bounds_invalid` holds when the rectangle has a side below 1 or a coordinate outside `i32`, or when a `Hidden` key has a nine-slice centre or a pivot (rules 1 and 4); `slice.nine_slice_invalid` and `slice.pivot_invalid` are rules 2 and 3. `slice.name_invalid(Name)` is the 1..=`limit.slice_name_max` bytes rule of section 8. The row order is the `Errors` order after the document and sprite checks, which `AC-PXL-497.2` puts first; the sprite and frame checks are the first two of the `Errors` line. The colour is the payload's `Colour`; the default is filled by the boundary, not by the core.

```noema gen.SliceKeyInput
def slice.rect_bounds :: raster_rect -> slice_bounds.
slice.rect_bounds(R) := Rect(R).

def slice.no_nine_slice :: option(nine_slice_centre).
slice.no_nine_slice := None().

def slice.no_pivot :: option(position).
slice.no_pivot := None().

def gen.SliceKeyInput :: u64 -> u64 -> slice_key_input.
gen.SliceKeyInput(Seed, Case) :=
    SliceKeyInput(
        rand.pick(seed.derive(Seed, "bounds"), Case,
            [ slice.rect_bounds(RasterRect(rand.range(seed.derive(Seed, "x"), Case, -1000, 1000), rand.range(seed.derive(Seed, "y"), Case, -1000, 1000),
                              rand.range(seed.derive(Seed, "w"), Case, 0, 4096), rand.range(seed.derive(Seed, "h"), Case, 0, 4096)))
            , Hidden() ]),
        rand.pick(seed.derive(Seed, "nine"), Case,
            [ slice.no_nine_slice, Some(NineSliceCentre(RasterRect(rand.range(seed.derive(Seed, "nx"), Case, -1, 4096), rand.range(seed.derive(Seed, "ny"), Case, -1, 4096),
                                                      rand.range(seed.derive(Seed, "nw"), Case, 0, 4096), rand.range(seed.derive(Seed, "nh"), Case, 0, 4096)))) ]),
        rand.pick(seed.derive(Seed, "pivot"), Case,
            [ slice.no_pivot, Some(Position(rand.range(seed.derive(Seed, "px"), Case, -1, 4096), rand.range(seed.derive(Seed, "py"), Case, -1, 4096))) ])).
```

```noema gen.SliceCreate
def gen.SliceCreate :: u64 -> u64 -> id(document) -> id(sprite) -> id(frame) -> slice_create.
gen.SliceCreate(Seed, Case, Document, Sprite, Frame) :=
    SliceCreate(Document, Sprite,
        SliceName(str.printable_ascii(seed.derive(Seed, "name"), Case, rand.range(seed.derive(Seed, "name_len"), Case, 1, limit.slice_name_max))),
        Rgba8(0, 0, 255, 255), Frame, gen.SliceKeyInput(seed.derive(Seed, "key"), Case), UserData(None())).
```

### cmd:slice.set_key — Create or replace the key of a slice at a frame

- **Satisfies:** REQ-PXL-502
- **Gating:** REQ-PXL-497, REQ-PXL-500, REQ-PXL-501, REQ-PXL-502
- **Effects:** none
- **Limits:** none
- **Generator:** gen.SliceSetKey
- **Payload:** `SliceSetKey { document: Id<Document>, sprite: Id<Sprite>, slice: Id<Slice>, frame: Id<Frame>, key: SliceKeyInput }`.
- **Result:** `SliceReceipt`.
- **Errors:** err:sprite.not_found, err:slice.not_found, err:frame.not_found, err:slice.invalid_bounds, err:slice.invalid_nine_slice, err:slice.invalid_pivot, err:document.not_found
- **Undo:** Undoable as one entry: restores the previous key or removes the new one.
- **Surfaces:** UI: `ui:tool.slice` with a frame selected (a drag of a corner or an edge replaces the key of the current frame; a drag of the whole selected set is `cmd:slice.move`, `classic-gaps/slice-ops.md`), `ui:menu.slice.new_key`; MCP `slice_set_key`; CLI `eidovra slice key`.

**Semantics.** Replacing a key changes only that frame's key; keys at later frames are unchanged. A new key on a frame that is later than the last key adds a key.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-502` |
| 3 | `\+ slice.exists(State, Document, Sprite, Slice)` | `err:slice.not_found` | `REQ-PXL-502` |
| 4 | `\+ frame.exists(State, Document, Sprite, Frame)` | `err:frame.not_found` | `REQ-PXL-502` |
| 5 | `slice.bounds_invalid(Key)` | `err:slice.invalid_bounds` | `REQ-PXL-501`, `AC-PXL-501.1` |
| 6 | `slice.nine_slice_invalid(Key)` | `err:slice.invalid_nine_slice` | `REQ-PXL-501`, `AC-PXL-501.1` |
| 7 | `slice.pivot_invalid(Key)` | `err:slice.invalid_pivot` | `REQ-PXL-501`, `AC-PXL-501.1` |
| 8 | `true` | `ok(slice.key_set_state(State, Document, Sprite, Slice, Frame, Key), slice.key_receipt(Slice, Frame), [])` | `REQ-PXL-502` |

The predicates of rows 5 to 7 are those of `cmd:slice.create` (section 5.1 applied to `Key`). The row order is the `Errors` order after the document check. The state change replaces the key of `Frame` only and adds a key on a later frame (Semantics, `REQ-PXL-502`).

```noema gen.SliceSetKey
def gen.SliceSetKey :: u64 -> u64 -> id(document) -> id(sprite) -> id(slice) -> id(frame) -> slice_set_key.
gen.SliceSetKey(Seed, Case, Document, Sprite, Slice, Frame) :=
    SliceSetKey(Document, Sprite, Slice, Frame, gen.SliceKeyInput(seed.derive(Seed, "key"), Case)).
```

### cmd:slice.delete_key — Delete the key of a slice at a frame

- **Satisfies:** REQ-PXL-502
- **Gating:** REQ-PXL-497, REQ-PXL-500, REQ-PXL-502
- **Effects:** none
- **Limits:** none
- **Payload:** `SliceDeleteKey { document: Id<Document>, sprite: Id<Sprite>, slice: Id<Slice>, frame: Id<Frame> }`.
- **Result:** `SliceReceipt` with `deleted_slice: bool`.
- **Errors:** err:sprite.not_found, err:slice.not_found, err:slice.key_not_found, err:document.not_found
- **Undo:** Undoable as one entry.
- **Surfaces:** UI: `ui:menu.slice.delete_key`; MCP `slice_delete_key`; CLI `eidovra slice key-delete`.

**Semantics.** Deleting the last key deletes the slice (cascade, `deleted_slice = true`).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-502` |
| 3 | `\+ slice.exists(State, Document, Sprite, Slice)` | `err:slice.not_found` | `REQ-PXL-502` |
| 4 | `\+ slice.has_key(State, Document, Sprite, Slice, Frame)` | `err:slice.key_not_found` | `REQ-PXL-502` |
| 5 | `true` | `ok(slice.key_deleted_state(State, Document, Sprite, Slice, Frame), slice.delete_key_receipt(State, Document, Sprite, Slice, Frame), [])` | `REQ-PXL-502`, `AC-PXL-502.1` |

`slice.delete_key_receipt` sets `deleted_slice` to true when the deleted key was the last key, and the slice is then removed with it (the cascade of the Semantics paragraph).

### cmd:slice.set_properties — Set slice name, colour and user data

- **Satisfies:** REQ-PXL-503
- **Gating:** REQ-PXL-497, REQ-PXL-503
- **Effects:** none
- **Limits:** limit.slice_name_max, limit.user_text_max
- **Payload:** `SliceSetProperties { document: Id<Document>, sprite: Id<Sprite>, slice: Id<Slice>, patch: SlicePatch }` with optional `name`, `colour`, `user_data`.
- **Result:** `SliceReceipt`.
- **Errors:** err:sprite.not_found, err:slice.not_found, err:slice.name_taken, err:slice.invalid_name, err:slice.invalid_property, err:document.not_found
- **Undo:** Undoable as one entry.
- **Surfaces:** UI: `ui:panel.properties` of a slice; MCP `slice_set_properties`; CLI `eidovra slice set`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-503` |
| 3 | `\+ slice.exists(State, Document, Sprite, Slice)` | `err:slice.not_found` | `REQ-PXL-503` |
| 4 | `slice.patch_name_in_use(State, Document, Sprite, Slice, Patch)` | `err:slice.name_taken` | `REQ-PXL-503`, `AC-PXL-503.1` |
| 5 | `str.byte_len(slice.patch_name(Patch)) < 1 or str.byte_len(slice.patch_name(Patch)) > limit.slice_name_max` | `err:slice.invalid_name` | `REQ-PXL-503` |
| 6 | `slice.patch_user_text_bytes(Patch) > limit.user_text_max` | `err:slice.invalid_property` | `REQ-PXL-503` |
| 7 | `true` | `ok(slice.patched_state(State, Document, Sprite, Slice, Patch), slice.patch_receipt(Slice), [])` | `REQ-PXL-503` |

`Patch` is the `SlicePatch` of the payload. Row 6 is the user-data size bound of `limit.user_text_max` (4096 bytes, the bound of tag user data in `tags.md` section 2), which slice user data obeys too; the refusal is `err:slice.invalid_property`.

### cmd:slice.delete — Delete a slice

- **Satisfies:** REQ-PXL-503
- **Gating:** REQ-PXL-497, REQ-PXL-503
- **Effects:** none
- **Limits:** none
- **Payload:** `SliceDelete { document: Id<Document>, sprite: Id<Sprite>, slice: Id<Slice> }`.
- **Result:** `SliceReceipt`.
- **Errors:** err:sprite.not_found, err:slice.not_found, err:document.not_found
- **Undo:** Undoable as one entry: restores every key.
- **Surfaces:** UI: `ui:menu.slice.delete` and the chord `Delete` with a slice selected (`timeline/behaviour.md` §2 row "Delete with a slice selected"; one chord, one command); MCP `slice_delete`; CLI `eidovra slice delete`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-503` |
| 3 | `\+ slice.exists(State, Document, Sprite, Slice)` | `err:slice.not_found` | `REQ-PXL-503` |
| 4 | `true` | `ok(slice.removed_state(State, Document, Sprite, Slice), slice.deleted_receipt(Slice), [])` | `REQ-PXL-503`, `AC-PXL-503.1` |

The receipt of a deletion has `slice` and `key_frame` absent and `deleted_slice` true (type `SliceReceipt`, section 4). The undo restores every key with the slice's name, colour and user data (`REQ-PXL-503`).

### type:SliceQuery — Payload enum of the `slice` namespace

- **Owner:** PXL

One variant per `qry:slice.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum SliceQuery {
    List { sprite: Id<Sprite>, frame: Option<Id<Frame>> },
}
```

### qry:slice.list — List slices and their keys

- **Satisfies:** REQ-PXL-504
- **Gating:** REQ-PXL-504
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite>, frame: Option<Id<Frame>> }`.
- **Result:** with `frame` absent, `Vector<SliceInfo>` where `SliceInfo { id, name, colour, keys: Vector<KeyInfo>, user_data }` and `KeyInfo { frame: Id<Frame>, frame_index: u32, key: SliceKey }`, keys in frame index order; with `frame` present, `Vector<SliceAt>` where `SliceAt { slice, key: SliceKey, key_frame: Id<Frame> }` for every slice whose first key is at or before the frame. A `Hidden` resolved key is reported and not drawn.
- **Errors:** err:sprite.not_found, err:frame.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite)` | `err:sprite.not_found` | `REQ-PXL-504` |
| 2 | `\+ frame.exists_in_sprite(State, Sprite, Frame)` | `err:frame.not_found` | `REQ-PXL-504` |
| 3 | `true` | `ok(slice.list_result(State, Sprite, Frame))` | `REQ-PXL-504`, `AC-PXL-504.1` |

`frame.exists_in_sprite(State, Sprite, None())` is true, so the frame check applies only when a frame is given. `slice.list_result` is the `SliceInfo` vector of the Result line when `Frame` is absent, and the `SliceAt` vector of section 5.2 when it is present.

## 4. Types

### type:SliceReceipt

- **Owner:** PXL

```rust
pub struct SliceReceipt {
    pub slice: Option<Id<Slice>>,     // None when the slice was deleted by delete_key
    pub key_frame: Option<Id<Frame>>,
    pub deleted_slice: bool,
}
```

### type:SliceKeyInput

- **Owner:** PXL

```rust
pub struct SliceKeyInput {
    pub bounds: SliceBounds,
    pub nine_slice: Option<NineSliceCentre>,
    pub pivot: Option<Position>,
}
```

### type:SlicePatch

- **Owner:** PXL

```rust
pub struct SlicePatch {
    pub name: Option<SliceName>,
    pub colour: Option<Rgba8>,
    pub user_data: Option<UserData>,
}
```

## 5. Rules

### 5.1 Validity of a key

For a key with `SliceBounds::Rect(r)`:

1. `r.w >= 1` and `r.h >= 1` (RAS `RasterRect` rule), the rect's coordinates within `i32`; otherwise `err:slice.invalid_bounds`. Zero-size bounds are expressed by `SliceBounds::Hidden`, not by a zero rect.
2. If `nine_slice` is `Some(n)`: `n.rect` (relative to the bounds origin) has `w >= 1`, `h >= 1` and lies inside `[0, r.w) x [0, r.h)`; otherwise `err:slice.invalid_nine_slice`.
3. If `pivot` is `Some(p)`: `0 <= p.x <= r.w` and `0 <= p.y <= r.h` (relative to the bounds origin; the far edge is allowed); otherwise `err:slice.invalid_pivot`.
4. A `Hidden` key has no `nine_slice` and no `pivot`; a key that has them is `err:slice.invalid_bounds`.

### 5.2 Resolved bounds at a frame

The bounds of slice `s` at frame index `i` are the bounds of the key with the largest frame index `<= i`; if none, the slice is absent. The
nine-slice centre and pivot of that key are reported with it. Decision ADR-0465: the centre and pivot are relative to the bounds origin of their own key.

### 5.3 Names

Slice names are unique within a sprite (decision ADR-0465, because the JSON export keys slice data by name).

### 5.4 Canvas placement

`cmd:sprite.resize_canvas` (`sprite.md` §1) adds the canvas offset to the bounds origin of every key of every slice and changes nothing else in a key:
the size, the nine-slice centre and the pivot are relative to the bounds origin and do not move. A key whose bounds lie partly or wholly outside the new
canvas is kept and is not clipped; a canvas change never removes a key or a slice. Clipping to the new canvas, if wanted, is a separate step of the
caller and removes no key. AC-PXL-496.2 states this rule.

## 6. Requirements

### REQ-PXL-500 — A slice is a region with per-frame keys

- **Statement:** A slice holds keys at frames; the key at or before a frame defines its bounds there.
- **Priority:** must

#### AC-PXL-500.1 — Resolution by last key

- **Criterion:** For 1000 random key sets, the resolved bounds at every frame equal the bounds of the last key at or before it by a reference function, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_slice_key_set_case,
        all(J, u32,
            holds(J < array.len(frame_order(sprite_of(state(K), document(K), sprite(K)))))
            => holds(case(qry:slice.list(sprite(K), Some(array.at(frame_order(sprite_of(state(K), document(K), sprite(K))), J)), state(K)), [Ok(R) => case(slice.key_in(R, slice(K)), [Some(X) => Some(bounds(X)), None() => None()]) == case(slice.last_key_at_or_before(frame_order(sprite_of(state(K), document(K), sprite(K))), keys(map.get(slices(sprite_of(state(K), document(K), sprite(K))), slice(K))), J), [Some(X) => Some(bounds(X)), None() => None()]), Err(_) => false])))).
evidence := sampled(gen.KeySet, 1000).
```

### REQ-PXL-501 — Key validity

- **Statement:** Every key satisfies the rules of §5.1 at creation and at every change.
- **Priority:** must

#### AC-PXL-501.1 — Invalid keys refused

- **Criterion:** For 1000 random key inputs, a key is accepted exactly when the four rules of §5.1 hold, by the reference predicate, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_slice_key_input_case,
        holds(case(cmd:slice.set_key(document(K), sprite(K), slice(K), frame(K), key(K), state(K)), [Ok(_) => true, Err(_) => false])
              == case(bounds(key(K)),
                  [ Rect(R) => (w(R) >= 1 and h(R) >= 1 and x(R) >= -2147483648 and x(R) =< 2147483647 and y(R) >= -2147483648 and y(R) =< 2147483647
                                and case(nine_slice(key(K)), [Some(N) => (w(rect(N)) >= 1 and h(rect(N)) >= 1 and x(rect(N)) >= 0 and y(rect(N)) >= 0 and x(rect(N)) + w(rect(N)) =< w(R) and y(rect(N)) + h(rect(N)) =< h(R)), None() => true])
                                and case(pivot(key(K)), [Some(Pv) => (x(Pv) >= 0 and x(Pv) =< w(R) and y(Pv) >= 0 and y(Pv) =< h(R)), None() => true]))
                  , Hidden() => (nine_slice(key(K)) == None() and pivot(key(K)) == None()) ]))).
evidence := sampled(gen.KeyInput, 1000).
```

### REQ-PXL-502 — Key replacement and deletion are local

- **Statement:** Setting or deleting the key of one frame changes no other key of the slice.
- **Priority:** must

#### AC-PXL-502.1 — Locality

- **Criterion:** For 500 random key operations, every other key is equal by `PartialEq` before and after, and deleting the last key deletes the slice.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, pxl_slice_key_op_case,
        all(F, id(frame),
            holds((\+ F == frame(O)) and map.has(keys(map.get(slices(sprite_of(state(O), document(O), sprite(O))), slice(O))), F))
            => holds(map.get(keys(map.get(slices(sprite_of(slice.key_set_state(state(O), document(O), sprite(O), slice(O), frame(O), key(O)), document(O), sprite(O))), slice(O))), F) == map.get(keys(map.get(slices(sprite_of(state(O), document(O), sprite(O))), slice(O))), F)
                     and map.get(keys(map.get(slices(sprite_of(slice.key_deleted_state(state(O), document(O), sprite(O), slice(O), frame(O)), document(O), sprite(O))), slice(O))), F) == map.get(keys(map.get(slices(sprite_of(state(O), document(O), sprite(O))), slice(O))), F)))
        & (holds(map.size(keys(map.get(slices(sprite_of(state(O), document(O), sprite(O))), slice(O)))) == 1 and map.has(keys(map.get(slices(sprite_of(state(O), document(O), sprite(O))), slice(O))), frame(O)))
           => holds(\+ map.has(slices(sprite_of(slice.key_deleted_state(state(O), document(O), sprite(O), slice(O), frame(O)), document(O), sprite(O))), slice(O))))).
evidence := sampled(gen.KeyOperation, 500).
```

### REQ-PXL-503 — Slice names are unique and deletion is undoable

- **Statement:** Slice names are unique within a sprite, and deleting a slice is undone exactly.
- **Priority:** must

#### AC-PXL-503.1 — Unique names and exact undo

- **Criterion:** Duplicate names return `err:slice.name_taken`; for 300 random deletions, delete followed by undo equals the original slice by `PartialEq`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(N, pxl_slice_name_case,
        (holds(slice.name_in_use(state(N), document(N), sprite(N), name(N)))
         => holds(cmd:slice.create(document(N), sprite(N), name(N), colour(N), frame(N), key(N), user_data(N), replica(N), state(N)) == Err("slice.name_taken")))
        & (holds(slice.patch_name_in_use(state(N), document(N), sprite(N), slice(N), patch(N)))
           => holds(cmd:slice.set_properties(document(N), sprite(N), slice(N), patch(N), state(N)) == Err("slice.name_taken"))))
    & all(D, pxl_slice_deletion_case,
        holds(map.get(slices(sprite_of(history.undone_state(slice.removed_state(state(D), document(D), sprite(D), slice(D)), actor(D), document(D)), document(D), sprite(D))), slice(D))
              == map.get(slices(sprite_of(state(D), document(D), sprite(D))), slice(D)))).
evidence := [universal, sampled(gen.SliceDeletion, 300)].
```

### REQ-PXL-504 — Slice queries

- **Statement:** `qry:slice.list` reports keys in frame index order and resolves bounds as §5.2, without changing state.
- **Priority:** must

#### AC-PXL-504.1 — Resolution query matches the rule

- **Criterion:** For 500 random sprites, `qry:slice.list` with a frame returns exactly the slices whose first key is at or before the frame, with the resolved key of §5.2, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_slice_list_case,
        holds(case(qry:slice.list(sprite(S), Some(frame(S)), state(S)),
                   [ Ok(R) => array.all(R, A => map.has(slices(sprite_of(state(S), document(S), sprite(S))), slice(A)))
                   , Err(_) => false ]))
        & all(Sl, id(slice),
            holds(map.has(slices(sprite_of(state(S), document(S), sprite(S))), Sl))
            => holds(case(qry:slice.list(sprite(S), Some(frame(S)), state(S)),
                          [ Ok(R) => slice.key_in(R, Sl)
                                     == slice.last_key_at_or_before(frame_order(sprite_of(state(S), document(S), sprite(S))), keys(map.get(slices(sprite_of(state(S), document(S), sprite(S))), Sl)), frame.index_of(frame_order(sprite_of(state(S), document(S), sprite(S))), frame(S)))
                          , Err(_) => false ])))).
evidence := sampled(gen.SpriteSliceList, 500).
```

### REQ-PXL-505 — Duplicated frames carry slice keys

- **Statement:** A frame duplicate gives every slice key at a copied frame an equal key at the copy, and changes no other key (§2.1).
- **Priority:** must

#### AC-PXL-505.1 — Duplicated frames carry the keys

- **Criterion:** For 300 random frame duplications, every slice key at a copied frame has an equal `SliceKey` at the copy's frame, every slice has the same name, and
  every key outside the copied range is unchanged (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, pxl_frame_op_case,
        all(Sl, id(slice),
            holds(map.has(slices(frame.before(D)), Sl))
            => (all(K, u32,
                    holds(K < frame_range.size(frames(D)) and map.has(keys(map.get(slices(frame.before(D)), Sl)), array.at(frame_order(frame.before(D)), first(frames(D)) + K)))
                    => holds(map.get(keys(map.get(slices(frame.after_duplicate(D)), Sl)), array.at(frame.copy_ids(D), K))
                             == map.get(keys(map.get(slices(frame.before(D)), Sl)), array.at(frame_order(frame.before(D)), first(frames(D)) + K))))
                & holds(name(map.get(slices(frame.after_duplicate(D)), Sl)) == name(map.get(slices(frame.before(D)), Sl)))
                & all(F, id(frame),
                    holds(map.has(keys(map.get(slices(frame.before(D)), Sl)), F) and (\+ frame.in_range(frame_order(frame.before(D)), frames(D), F)))
                    => holds(map.get(keys(map.get(slices(frame.after_duplicate(D)), Sl)), F) == map.get(keys(map.get(slices(frame.before(D)), Sl)), F)))))).
evidence := sampled(gen.FrameDuplication, 300).
```

## 7. Tests

### TEST-PXL-500 — Resolution by last key
- **Verifies:** AC-PXL-500.1
- **Method:** 1000 random key sets against a reference function.

### TEST-PXL-501 — Key validity predicate
- **Verifies:** AC-PXL-501.1
- **Method:** 1000 random inputs against the predicate of §5.1.

### TEST-PXL-502 — Key locality
- **Verifies:** AC-PXL-502.1
- **Method:** 500 random key operations with equality checks.

### TEST-PXL-503 — Slice names and undo
- **Verifies:** AC-PXL-503.1
- **Method:** Duplicate name checks and 300 delete-undo cycles.

### TEST-PXL-504 — Slice query resolution
- **Verifies:** AC-PXL-504.1
- **Method:** 500 random sprites with the reference resolution.

### TEST-PXL-505 — Slice keys of duplicated frames
- **Verifies:** AC-PXL-505.1
- **Method:** 300 random duplications with a key comparison at each copy.

## 8. Limits

| Quantity | Limit | Error |
|---|---|---|
| Slices per sprite | 4096 | `err:slice.limit_exceeded` |
| Keys per slice | the number of frames (at most 65535) | not reachable: one key per frame |
| Name | 1..=128 bytes UTF-8 | `err:slice.invalid_name` |
