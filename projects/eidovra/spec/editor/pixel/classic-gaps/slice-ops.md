# Parity gaps: slice copy, paste, duplicate and move with content

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-970 to REQ-PXL-973 and TEST-PXL-970 to TEST-PXL-973. Decisions: ADR-1224.
The commands are in the `slice` namespace (`structure/slices.md`, owner PXL). The types `Slice`, `SliceKey`, `SliceBounds`, `SliceName` and `Position` are in `structure/types.md` §9.

Sources, fetched 2026-12-12. The pixel editor Slices page (https://www.pixel-editor.org/docs/slices/) states: the slice tool (Shift+C) creates a region by a drag, a drag of a selected set moves it, dragging its corners
or edges resizes it, Delete removes it, and a double-click opens its properties. It is silent on copying, pasting, duplicating and on moving content. The release notes (https://www.pixel-editor.org/release-notes/) state
"Added slices copy & paste and duplication" (v1.3.15.1; the pixel editor blog lists it in v1.3.15, "New possibility to duplicate slices (or Edit > Copy & Paste)") and, in v1.3.11-beta1, "Added "Transform" checkbox to move
slices with its content" (the checkbox is in the context bar of the slice tool). Both are pixel editor features. The documents do not describe the names of pasted slices, the offset of a paste, which pixels move or how overlaps resolve, so
those rules are Eidovra decisions (ADR-1224) and are marked as such.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-970 | Copy and paste of slices through the slice clipboard |
| Requirement | REQ-PXL-971 | Duplicate slices with all their keys |
| Requirement | REQ-PXL-972 | Move slices with or without the content under them |
| Requirement | REQ-PXL-973 | The Transform checkbox of the slice tool |
| Command | cmd:slice.copy | Copy slices into the slice clipboard |
| Command | cmd:slice.paste | Paste the slice clipboard into the sprite |
| Command | cmd:slice.duplicate | Duplicate slices with all their keys |
| Command | cmd:slice.move | Move slices, and with Transform the cel pixels under them |
| Type | type:SliceClip | One copied slice |
| Type | type:SliceClipboardState | Session holder of the slice clipboard |
| Type | type:SliceMoveReceipt | Result of a move |

## 2. Types

### type:SliceClip

- **Owner:** PXL

```rust
pub struct SliceClip {
    pub name: SliceName,
    pub colour: Rgba8,
    pub user_data: UserData,
    pub key: SliceKey,       // the key resolved at the frame of the copy (structure/slices.md §5.2)
}
```

### type:SliceClipboardState

- **Owner:** PXL

The session holder of copied slices. It is a field of `SessionState` (ARCH) next to `ClipboardState` (`selection/clipboard.md` §2); it is not part of any document, is not saved and is never undone. It is separate from the pixel
clipboard, so copying slices never replaces copied pixels and the reverse. A system clipboard write is not made (no standard slice format exists).

```rust
pub struct SliceClipboardState {
    pub content: Option<Vec<SliceClip>>,   // in the order of the copied ids; None when nothing was copied
}
```

### type:SliceMoveReceipt

- **Owner:** PXL

```rust
pub struct SliceMoveReceipt {
    pub moved: Vec<Id<Slice>>,    // the moved slices, in the order of the payload
    pub changed_pixels: u32,      // pixels of the cel written by Transform, 0 without it
}
```

### Additions to the enum of the slice namespace

The variants `Copy`, `Paste`, `Duplicate` and `Move` are added to `SliceCommand` in `structure/slices.md` §3 and the receipt `SliceReceipt` gains no field: paste and duplicate return `SliceReceipt` with `slice` the first new slice, and `SliceCopyIds` below.

### type:SliceCopyIds

- **Owner:** PXL

```rust
pub struct SliceCopyIds {
    pub slices: Vec<Id<Slice>>,   // the new slices, in the order of the clipboard or of the payload
}
```

## 3. Names of pasted and duplicated slices

Slice names are unique in a sprite (`structure/slices.md` §5.3). A paste or duplicate gives each new slice the first free name of the sequence `<base> copy`, `<base> copy 2`, `<base> copy 3`, ...,
where `<base>` is the source name truncated, at a UTF-8 character boundary, to `128 - byte_len(suffix)` bytes (decision, as `cmd:layer.duplicate` appends ` copy`, `classic-gaps/layer-merge.md` and `structure/layers.md` §4).
"Free" means that no slice of the sprite has the name, including slices created earlier in the same command, which are taken in order. The function is `slice.copy_name`.

## 4. Copy, paste and duplicate

### cmd:slice.copy — Copy slices into the slice clipboard

- **Satisfies:** REQ-PXL-970
- **Gating:** REQ-PXL-497, REQ-PXL-970
- **Effects:** none
- **Limits:** none
- **Payload:** `SliceCopy { document: Id<Document>, sprite: Id<Sprite>, frame: Id<Frame>, slices: Vec<Id<Slice>> }`. `frame` is the frame whose resolved keys are copied.
- **Result:** `SliceClipInfo { count: u32 }`, the number of slices now on the clipboard.
- **Errors:** err:sprite.not_found, err:frame.not_found, err:slice.empty_selection, err:slice.not_found, err:slice.key_not_found, err:document.not_found
- **Undo:** NoEntry (session state, as `cmd:clipboard.copy`).
- **Surfaces:** UI: `ui:menu.slice.copy` (Edit > Copy while the slice tool has a slice selection) and the chord `Mod+C` in the keymap context `Timeline:slice`; MCP tool `slice_copy`; CLI `eidovra slice copy`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-970` |
| 3 | `\+ frame.exists(State, Document, Sprite, Frame)` | `err:frame.not_found` | `REQ-PXL-970` |
| 4 | `array.len(Slices) == 0` | `err:slice.empty_selection` | `REQ-PXL-970` |
| 5 | `slice.any_missing(State, Document, Sprite, Slices)` | `err:slice.not_found` | `REQ-PXL-970` |
| 6 | `slice.any_absent_at(State, Document, Sprite, Slices, Frame)` | `err:slice.key_not_found` | `REQ-PXL-970` |
| 7 | `true` | `ok(slice.copied_state(State, Document, Sprite, Frame, Slices), SliceClipInfo(array.len(Slices)), [])` | `REQ-PXL-970`, `AC-PXL-970.2` |

A slice is absent at the frame when it has no key at or before it (`structure/slices.md` §5.2); a slice whose resolved key is `Hidden` is copied with that key. The copy replaces the whole content of the slice clipboard.

### cmd:slice.paste — Paste the slice clipboard into the sprite

- **Satisfies:** REQ-PXL-970
- **Gating:** REQ-PXL-497, REQ-PXL-970, REQ-PXL-501, REQ-PXL-503
- **Effects:** none
- **Limits:** limit.slice_count_max
- **Payload:** `SlicePaste { document: Id<Document>, sprite: Id<Sprite>, frame: Id<Frame>, offset: Position }`. The boundary supplies `Position { x: 0, y: 0 }` when the caller gives none, which is paste in place (decision, as `cmd:clipboard.paste` without a position).
- **Result:** `SliceCopyIds`.
- **Errors:** err:sprite.not_found, err:frame.not_found, err:slice.clipboard_empty, err:slice.invalid_bounds, err:slice.limit_exceeded, err:document.not_found, err:validate.id_exhausted
- **Undo:** Undoable as one history entry: removes every pasted slice.
- **Surfaces:** UI: `ui:menu.slice.paste` (Edit > Paste while the slice tool is active and the slice clipboard is not empty) and the chord `Mod+V` in the keymap context `Timeline:slice`; MCP tool `slice_paste`; CLI `eidovra slice paste`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-970` |
| 3 | `\+ frame.exists(State, Document, Sprite, Frame)` | `err:frame.not_found` | `REQ-PXL-970` |
| 4 | `slice.clipboard_is_empty(State)` | `err:slice.clipboard_empty` | `REQ-PXL-970`, `AC-PXL-970.4` |
| 5 | `slice.paste_bounds_invalid(State, Offset)` | `err:slice.invalid_bounds` | `REQ-PXL-501`, `AC-PXL-970.4` |
| 6 | `slice.count(State, Document, Sprite) + slice.clipboard_count(State) > limit.slice_count_max` | `err:slice.limit_exceeded` | `REQ-PXL-500`, `AC-PXL-970.4` |
| 7 | `id.exhausted(State, Replica, slice.clipboard_count(State))` | `err:validate.id_exhausted` | `REQ-PXL-401` |
| 8 | `true` | `ok(slice.pasted_state(State, Replica, Document, Sprite, Frame, Offset), slice.pasted_ids(State, Replica, Document, Sprite), [])` | `REQ-PXL-970`, `AC-PXL-970.1` |

`slice.paste_bounds_invalid` holds when a clipped key, translated by `Offset`, has a coordinate outside `i32` (the size and the nine-slice centre and pivot are relative and do not change, `structure/slices.md` §5.1). A `Hidden` key stays `Hidden`.

**Semantics.** For each clip in clipboard order, one new slice is created with a new id, the name of §3, the clip's colour and user data, and exactly one key at `Frame`: the clip's key with its bounds origin translated by `Offset`. No existing slice and no existing key
changes. The clipboard is unchanged by a paste, so a second paste adds a second set.

### cmd:slice.duplicate — Duplicate slices with all their keys

- **Satisfies:** REQ-PXL-971
- **Gating:** REQ-PXL-497, REQ-PXL-971, REQ-PXL-501, REQ-PXL-503
- **Effects:** none
- **Limits:** limit.slice_count_max
- **Payload:** `SliceDuplicate { document: Id<Document>, sprite: Id<Sprite>, slices: Vec<Id<Slice>>, offset: Position }`. The boundary supplies `Position { x: 0, y: 0 }` when the caller gives none.
- **Result:** `SliceCopyIds`.
- **Errors:** err:sprite.not_found, err:slice.empty_selection, err:slice.not_found, err:slice.invalid_bounds, err:slice.limit_exceeded, err:document.not_found, err:validate.id_exhausted
- **Undo:** Undoable as one history entry: removes every duplicate.
- **Surfaces:** UI: `ui:menu.slice.duplicate` (no default chord: `Mod+D` is `cmd:mask.deselect`); MCP tool `slice_duplicate`; CLI `eidovra slice duplicate`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-971` |
| 3 | `array.len(Slices) == 0` | `err:slice.empty_selection` | `REQ-PXL-971` |
| 4 | `slice.any_missing(State, Document, Sprite, Slices)` | `err:slice.not_found` | `REQ-PXL-971` |
| 5 | `slice.duplicate_bounds_invalid(State, Document, Sprite, Slices, Offset)` | `err:slice.invalid_bounds` | `REQ-PXL-501`, `AC-PXL-971.2` |
| 6 | `slice.count(State, Document, Sprite) + array.len(Slices) > limit.slice_count_max` | `err:slice.limit_exceeded` | `REQ-PXL-500`, `AC-PXL-971.2` |
| 7 | `id.exhausted(State, Replica, array.len(Slices))` | `err:validate.id_exhausted` | `REQ-PXL-401` |
| 8 | `true` | `ok(slice.duplicated_state(State, Replica, Document, Sprite, Slices, Offset), slice.duplicated_ids(State, Replica, Document, Sprite, Slices), [])` | `REQ-PXL-971`, `AC-PXL-971.1` |

**Semantics.** For each source slice in payload order, a new slice with a new id, the name of §3, the same colour and user data, and a key at every frame where the source has a key, equal to the source key with its bounds origin translated by `Offset`. The sources are unchanged. A duplicate differs from copy and paste in
that it keeps every key, not only the key resolved at one frame, and does not use the clipboard.

## 5. Move, with or without content

The slice tool drag of a selected set (the Slices page: "drag to move") sends `cmd:slice.move`; a drag of a corner or an edge changes one key and keeps sending `cmd:slice.set_key`.

### cmd:slice.move — Move slices and optionally the content under them

- **Satisfies:** REQ-PXL-972
- **Gating:** REQ-PXL-497, REQ-PXL-501, REQ-PXL-502, REQ-PXL-972
- **Effects:** none
- **Limits:** none
- **Payload:** `SliceMove { document: Id<Document>, sprite: Id<Sprite>, frame: Id<Frame>, slices: Vec<Id<Slice>>, delta: Position, content_layer: Option<Id<Layer>> }`. `content_layer: None` is Transform off; `Some(layer)` is Transform on and names the layer whose cel at `frame` supplies the content (the active layer of the timeline).
- **Result:** `SliceMoveReceipt`.
- **Errors:** err:sprite.not_found, err:frame.not_found, err:slice.empty_selection, err:slice.not_found, err:slice.key_not_found, err:slice.invalid_bounds, err:layer.not_found, err:layer.locked, err:layer.not_image, err:document.not_found
- **Undo:** Undoable as one history entry: restores every replaced key and, with Transform, the cel's previous pixels.
- **Surfaces:** UI: `ui:tool.slice` drag of the selected slices, with the `ui:toolbar.context.slice_transform` (via the form, panel or submenu it opens) checkbox; MCP tool `slice_move`; CLI `eidovra slice move`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-972` |
| 3 | `\+ frame.exists(State, Document, Sprite, Frame)` | `err:frame.not_found` | `REQ-PXL-972` |
| 4 | `array.len(Slices) == 0` | `err:slice.empty_selection` | `REQ-PXL-972` |
| 5 | `slice.any_missing(State, Document, Sprite, Slices)` | `err:slice.not_found` | `REQ-PXL-972` |
| 6 | `slice.any_absent_at(State, Document, Sprite, Slices, Frame)` | `err:slice.key_not_found` | `REQ-PXL-972` |
| 7 | `slice.move_bounds_invalid(State, Document, Sprite, Slices, Frame, Delta)` | `err:slice.invalid_bounds` | `REQ-PXL-501`, `AC-PXL-972.3` |
| 8 | `slice.content_layer_missing(State, Document, Sprite, ContentLayer)` | `err:layer.not_found` | `REQ-PXL-972`, `AC-PXL-972.3` |
| 9 | `slice.content_layer_not_image(State, Document, Sprite, ContentLayer)` | `err:layer.not_image` | `REQ-PXL-972`, `AC-PXL-972.3` |
| 10 | `slice.content_layer_locked(State, Document, Sprite, ContentLayer)` | `err:layer.locked` | `REQ-PXL-972`, `AC-PXL-972.3` |
| 11 | `true` | `ok(slice.moved_state(State, Document, Sprite, Frame, Slices, Delta, ContentLayer), slice.move_receipt(State, Document, Sprite, Frame, Slices, Delta, ContentLayer), [])` | `REQ-PXL-972`, `AC-PXL-972.1`, `AC-PXL-972.2` |

Rows 8 to 10 apply only when `ContentLayer` is `Some`. The content layer is checked against the lock table of `structure/layers.md` §4.1 as a pixel edit of that layer (a reference or derived layer is refused by the same rows as any pixel edit).

**Semantics (decisions; the documents do not describe the content rule).** For each slice in `Slices`, its key at `Frame` is replaced as `cmd:slice.set_key` replaces it: the resolved key of `Frame` with its bounds origin translated by `Delta`; a key that does not exist at `Frame` is created by this (a slice whose resolved key is
earlier gets a new key at `Frame`), and keys at other frames are unchanged. A `Hidden` key stays `Hidden`. With `ContentLayer = Some(L)` and a cel of `L` at `Frame` (a layer without a cel there moves only the slices):

1. Let `R_i` be the old bounds rectangle of slice `i`, clipped to the cel's bounds. The pixels of the cel inside every `R_i` are lifted first, from the pixels before the command.
2. Every lifted rectangle is cleared to the transparent value of the mode in the cel.
3. In payload order, each lifted rectangle is drawn at `R_i` translated by `Delta`: a lifted pixel that is not transparent replaces the pixel under it, a transparent one leaves it; pixels outside the cel are dropped. The cel grows to hold the destination pixels that fall inside the sprite canvas (the rule of `cmd:cel.move`), and pixels outside the sprite canvas are dropped.
4. A linked cel is written through its holder like any pixel edit (`structure/cels.md` §5).

A `Hidden` key has no rectangle and lifts nothing. `changed_pixels` counts the pixels whose value differs after the command.

## 6. The Transform checkbox

`ui:toolbar.context.slice_transform` is a checkbox in the context bar while `ui:tool.slice` is active, labelled "Transform", and its state is the user preference `slices.transform` (bool, default off, `classic/part-d-preferences.md` §1.10), written by `cmd:prefs.set`. The checkbox state
is read by the UI when it builds the payload of `cmd:slice.move`: on gives `content_layer = Some(active layer)` and off gives `None`. No core state holds it, so the command stays pure and the checkbox adds no field to `ToolSettings`. Toggling it sends only `cmd:prefs.set`.

The slices selected in the slice tool are UI tool state (`SliceToolSelection { slices: Vec<Id<Slice>> }`), not `selection.items`: `SelectionTarget` has no slice variant, and the keymap context `Timeline:slice` of `shortcuts/index.md` §2.2 means "the slice tool has a slice selection". A `SelectionTarget::Slice` is a possible later change of the UI owner; the choice is reversible and is recorded in the ledger of WG-6836-c.

## 7. Requirements

### REQ-PXL-970 — Copy and paste of slices

- **Statement:** `cmd:slice.copy` stores the keys resolved at a frame, `cmd:slice.paste` creates one new uniquely named slice per clip with exactly one key at the target frame translated by the offset, copy changes no document, and no existing slice changes.
- **Priority:** must

#### AC-PXL-970.1 — Paste creates exactly the clipped slices

- **Criterion:** For 300 random sprites, clipboards of 1 to 8 clips and offsets, a paste adds exactly one slice per clip; each new slice has the clip's colour and user data, exactly one key at the target frame equal to the clip's key with its bounds origin translated by the offset, a name that no earlier slice has, and every slice that existed before is equal by `PartialEq` before and after, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_slice_paste_case,
        holds(case(cmd:slice.paste(document(K), sprite(K), frame(K), offset(K), replica(K), state(K)),
                   [ Ok(R) => slice.count(slice.pasted_state(state(K), replica(K), document(K), sprite(K), frame(K), offset(K)), document(K), sprite(K))
                              == slice.count(state(K), document(K), sprite(K)) + slice.clipboard_count(state(K))
                              and slice.pasted_match_clips(state(K), replica(K), document(K), sprite(K), frame(K), offset(K))
                              and slice.pasted_names_fresh(state(K), replica(K), document(K), sprite(K), frame(K), offset(K))
                              and slice.existing_unchanged(state(K), slice.pasted_state(state(K), replica(K), document(K), sprite(K), frame(K), offset(K)), document(K), sprite(K))
                   , Err(_) => false ]))).
evidence := sampled(gen.SlicePasteCase, 300).
```

#### AC-PXL-970.2 — Copy reads and does not write

- **Criterion:** For 300 random sprites, slices and frames, the clipboard after `cmd:slice.copy` holds, in payload order, the name, colour, user data and the key resolved at the frame of each slice, and the sprite and the history length are equal before and after, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_slice_copy_case,
        holds(slice.clipboard_content(slice.copied_state(state(K), document(K), sprite(K), frame(K), slices(K))) == slice.reference_clips(state(K), document(K), sprite(K), frame(K), slices(K))
              and sprite_of(slice.copied_state(state(K), document(K), sprite(K), frame(K), slices(K)), document(K), sprite(K)) == sprite_of(state(K), document(K), sprite(K))
              and pxl.history_length(slice.copied_state(state(K), document(K), sprite(K), frame(K), slices(K)), document(K)) == pxl.history_length(state(K), document(K)))).
evidence := sampled(gen.SliceCopyCase, 300).
```

#### AC-PXL-970.3 — Copy names

- **Criterion:** A slice `Button` with no slice named `Button copy` is pasted as `Button copy`; with `Button copy` taken as `Button copy 2`; with both taken as `Button copy 3`; two clips of the same name pasted together get `Button copy` and `Button copy 2`; and a source name of 128 bytes gives a name of at most 128 bytes that ends in ` copy`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(slice.copy_name(["Button"], "Button") == "Button copy"
              and slice.copy_name(["Button", "Button copy"], "Button") == "Button copy 2"
              and slice.copy_name(["Button", "Button copy", "Button copy 2"], "Button") == "Button copy 3"
              and slice.copy_name(["Button", "Button copy"], "Button") \== "Button copy"
              and str.byte_len(slice.copy_name([slice.name_128()], slice.name_128())) =< limit.slice_name_max
              and str.ends_with(slice.copy_name([slice.name_128()], slice.name_128()), " copy")).
evidence := concrete.
```

#### AC-PXL-970.4 — Refusals leave the state unchanged

- **Criterion:** A paste with an empty slice clipboard returns `slice.clipboard_empty`; a paste whose offset moves a bound outside `i32` returns `slice.invalid_bounds`; a paste that would make 4097 slices returns `slice.limit_exceeded`; in each case the sprite is equal before and after.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(cmd:slice.paste(document(slice.empty_clipboard_fixture()), sprite(slice.empty_clipboard_fixture()), frame(slice.empty_clipboard_fixture()), Position(0, 0), replica(slice.empty_clipboard_fixture()), state(slice.empty_clipboard_fixture())) == Err("slice.clipboard_empty")
              and cmd:slice.paste(document(slice.offset_fixture()), sprite(slice.offset_fixture()), frame(slice.offset_fixture()), Position(2147483647, 0), replica(slice.offset_fixture()), state(slice.offset_fixture())) == Err("slice.invalid_bounds")
              and cmd:slice.paste(document(slice.full_fixture()), sprite(slice.full_fixture()), frame(slice.full_fixture()), Position(0, 0), replica(slice.full_fixture()), state(slice.full_fixture())) == Err("slice.limit_exceeded")).
evidence := concrete.
```

### REQ-PXL-971 — Duplicate slices

- **Statement:** `cmd:slice.duplicate` creates, per source slice, a new uniquely named slice with the colour, the user data and a key at every frame of the source, translated by the offset, and changes no source.
- **Priority:** must

#### AC-PXL-971.1 — Duplicates keep every key

- **Criterion:** For 300 random sprites, source sets of 1 to 8 slices and offsets, each duplicate has a key at exactly the frames of its source, each equal to the source key translated by the offset, the colour and user data of the source and a name of §3, and every source is equal before and after, zero tolerance; one undo removes all duplicates.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_slice_duplicate_case,
        holds(slice.duplicates_match(state(K), replica(K), document(K), sprite(K), slices(K), offset(K))
              and slice.sources_unchanged(state(K), slice.duplicated_state(state(K), replica(K), document(K), sprite(K), slices(K), offset(K)), document(K), sprite(K), slices(K))
              and sprite_of(history.undone_state(slice.duplicated_state(state(K), replica(K), document(K), sprite(K), slices(K), offset(K)), actor(K), document(K)), document(K), sprite(K)) == sprite_of(state(K), document(K), sprite(K)))).
evidence := sampled(gen.SliceDuplicateCase, 300).
```

#### AC-PXL-971.2 — Refusals

- **Criterion:** An empty slice list returns `slice.empty_selection`, an unknown id returns `slice.not_found`, a duplicate that would make 4097 slices returns `slice.limit_exceeded`, and in each case the sprite is equal before and after.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(cmd:slice.duplicate(document(slice.full_fixture()), sprite(slice.full_fixture()), [], Position(0, 0), replica(slice.full_fixture()), state(slice.full_fixture())) == Err("slice.empty_selection")
              and cmd:slice.duplicate(document(slice.full_fixture()), sprite(slice.full_fixture()), [slice.unknown_id()], Position(0, 0), replica(slice.full_fixture()), state(slice.full_fixture())) == Err("slice.not_found")
              and cmd:slice.duplicate(document(slice.full_fixture()), sprite(slice.full_fixture()), [slice.first_id(slice.full_fixture())], Position(0, 0), replica(slice.full_fixture()), state(slice.full_fixture())) == Err("slice.limit_exceeded")).
evidence := concrete.
```

### REQ-PXL-972 — Move slices with or without content

- **Statement:** `cmd:slice.move` translates the key of each slice at the frame by the delta and, with a content layer, moves the cel pixels under the old bounds by the rule of §5, as one history entry.
- **Priority:** must

#### AC-PXL-972.1 — Move without content

- **Criterion:** For 300 random sprites, slice sets and deltas with `content_layer = None`, the key of each moved slice at the frame equals its resolved key with its bounds origin translated by the delta, every key at another frame is unchanged, and every cel pixel is unchanged, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_slice_move_case,
        holds(content_layer(K) == None())
        => holds(slice.keys_moved_correctly(state(K), slice.moved_state(state(K), document(K), sprite(K), frame(K), slices(K), delta(K), None()), document(K), sprite(K), frame(K), slices(K), delta(K))
                 and slice.cel_pixels_equal(state(K), slice.moved_state(state(K), document(K), sprite(K), frame(K), slices(K), delta(K), None()), document(K), sprite(K)))).
evidence := sampled(gen.SliceMoveCase, 300).
```

#### AC-PXL-972.2 — Move with content

- **Criterion:** For 300 random sprites with an image layer, slice sets (overlapping and not) and deltas, the cel of the content layer after the move equals the reference of §5 steps 1 to 4 on every pixel, the keys equal those of AC-PXL-972.1, and `changed_pixels` equals the number of differing pixels, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_slice_move_case,
        all(L, id(layer),
            holds(content_layer(K) == Some(L))
            => holds(slice.cel_pixels(slice.moved_state(state(K), document(K), sprite(K), frame(K), slices(K), delta(K), Some(L)), document(K), sprite(K), L, frame(K))
                     == slice.reference_move_pixels(state(K), document(K), sprite(K), L, frame(K), slices(K), delta(K))
                     and slice.keys_moved_correctly(state(K), slice.moved_state(state(K), document(K), sprite(K), frame(K), slices(K), delta(K), Some(L)), document(K), sprite(K), frame(K), slices(K), delta(K))))).
evidence := sampled(gen.SliceMoveContentCase, 300).
```

#### AC-PXL-972.3 — Refusals and undo

- **Criterion:** A content layer that is locked returns `layer.locked`, a tilemap or group layer returns `layer.not_image`, an unknown layer returns `layer.not_found`, a delta that moves a bound outside `i32` returns `slice.invalid_bounds`, and in each case the sprite is equal before and after; for 300 random moves, one undo restores the sprite exactly, keys and pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_slice_move_case,
        holds(slice.move_refusal_matches(state(K), document(K), sprite(K), frame(K), slices(K), delta(K), content_layer(K)))
        & holds(sprite_of(history.undone_state(slice.moved_state(state(K), document(K), sprite(K), frame(K), slices(K), delta(K), content_layer(K)), actor(K), document(K)), document(K), sprite(K)) == sprite_of(state(K), document(K), sprite(K)))).
evidence := sampled(gen.SliceMoveCase, 300).
```

### REQ-PXL-973 — The Transform checkbox

- **Statement:** The Transform checkbox of the slice tool is the preference `slices.transform` (default off); a slice drag sends `cmd:slice.move` with the active layer as `content_layer` exactly when it is on, and toggling it sends only `cmd:prefs.set`.
- **Priority:** must

#### AC-PXL-973.1 — Checkbox and drag

- **Criterion:** With the slice tool active and one slice selected, a drag of the slice by (5, 3) with the checkbox off sends one `cmd:slice.move` with `content_layer: None`; after one click on the checkbox (one `cmd:prefs.set` for `slices.transform` and no slice command) the same drag sends one `cmd:slice.move` with `content_layer: Some(active layer)`; a fresh profile has the checkbox off.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [tool("ui:tool.slice"), sprite_with_slice(), active_layer(), fresh_profile()].
do := [drag_slice(5, 3), click("ui:toolbar.context.slice_transform"), drag_slice(5, 3)].
expect := [checkbox_initial == false, first_drag_envelope == cmd:slice.move(delta(Position(5, 3)), content_layer(None())), toggle_envelopes == [cmd:prefs.set(change(ToolDefault(key("slices.transform"))))], second_drag_envelope == cmd:slice.move(delta(Position(5, 3)), content_layer(Some(active_layer()))), envelopes_per_drag == 1].
```

## 8. Tests

### TEST-PXL-970 — Slice copy and paste
- **Verifies:** AC-PXL-970.1, AC-PXL-970.2, AC-PXL-970.3, AC-PXL-970.4
- **Method:** property over 300 cases each, fixed names, and refusal fixtures.

### TEST-PXL-971 — Slice duplicate
- **Verifies:** AC-PXL-971.1, AC-PXL-971.2
- **Method:** property over 300 duplications and refusal fixtures.

### TEST-PXL-972 — Slice move
- **Verifies:** AC-PXL-972.1, AC-PXL-972.2, AC-PXL-972.3
- **Method:** property over 300 moves against a reference function for keys and pixels.

### TEST-PXL-973 — Transform checkbox
- **Verifies:** AC-PXL-973.1
- **Method:** one ui-interaction run.

## 9. Generated cases of the criteria

### type:PxlSlicePasteCase

- **Owner:** PXL

```rust
/// A state, a sprite with a non-empty slice clipboard, a frame and an offset (AC-PXL-970.1).
pub struct PxlSlicePasteCase {
    pub document: Id<Document>,
    pub frame: Id<Frame>,
    pub offset: Position,
    pub replica: ReplicaId,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:PxlSliceCopyCase

- **Owner:** PXL

```rust
/// A state, a frame and the slices to copy (AC-PXL-970.2).
pub struct PxlSliceCopyCase {
    pub document: Id<Document>,
    pub frame: Id<Frame>,
    pub slices: Vec<Id<Slice>>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:PxlSliceDuplicateCase

- **Owner:** PXL

```rust
/// A state, the slices to duplicate and an offset (AC-PXL-971.1).
pub struct PxlSliceDuplicateCase {
    pub actor: ActorId,
    pub document: Id<Document>,
    pub offset: Position,
    pub replica: ReplicaId,
    pub slices: Vec<Id<Slice>>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```

### type:PxlSliceMoveCase

- **Owner:** PXL

```rust
/// A state, a frame, the slices to move, a delta and an optional content layer (AC-PXL-972.1 to AC-PXL-972.3).
pub struct PxlSliceMoveCase {
    pub actor: ActorId,
    pub content_layer: Option<Id<Layer>>,
    pub delta: Position,
    pub document: Id<Document>,
    pub frame: Id<Frame>,
    pub slices: Vec<Id<Slice>>,
    pub sprite: Id<Sprite>,
    pub state: AppState,
}
```
