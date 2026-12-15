# Frames: create, delete, duplicate, move, reverse, duration

Owner: ASE (part C). Defines `cmd:frame.*` and `qry:frame.*`, the frame duration rules, and how frames
interact with cels and tags. The type `Frame` is in `types.md` §4.

Sources: the pixel editor Timeline and Animation documentation pages (`https://www.pixel-editor.org/docs/timeline/`,
New Frame is Alt+N; the frame move and copy pages are linked from it and were not readable on 2026-12-07).
Duration is in milliseconds with a WORD range in the file format (`https://github.com/pixel-editor/pixel-editor/blob/main/docs/ase-file-specs.md`).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.frame_count_max` | `65535` | frames | `REQ-ASE-404` |
| `limit.frame_insert_count_max` | `256` | frames | `REQ-ASE-404` |
| `limit.frame_duration_max` | `65535` | milliseconds | `REQ-ASE-446` |

The cel limit `limit.cel_count_max` is declared in the Limits table at the top of `cels.md`, and the pixel budget `limit.authored_pixels_max` in
`sprite.md`. The accessors of the decision tables are the maps of the sprite value (`types.md` section 3); `frame_count(S)` is the length of `frame_order`
of the sprite value S, and `sprite_of(State, Document, Sprite)` is that value.

## 1. Model

- A sprite's frames are the ordered list `Sprite.frame_order`. Index 0 is the first frame. Frame indices are
  derived from this list. A command names frames by id, or by an inclusive index range `FrameRange`
  (`rendering/camera.md` §1, REN's type: `first <= last`, both frames in the range) interpreted against the list at the time the command is applied.
- A frame holds no cels. Cels belong to (layer, frame) crossings (`cels.md`).
- Frame ids are allocated when frames are created. Moving a frame never changes its id.

## 2. Duration

- `Frame.duration_ms` is a `u32` (contracts §7.1, `types.md` §4), valid range 1..=65535 milliseconds (the file format's WORD). Zero and
  values above 65535 are refused with `err:frame.invalid_duration`. Zero is refused, because a zero-duration frame has no
  playback meaning (decision recorded in ADR-0462; ADR-0483 records that the model never holds zero). Rulings-r1 R6.4 fixes the import side: the file import of part D stores a zero-duration frame as 1 ms and
  emits a diagnostic, so no zero value ever reaches this model.
- The default duration of a new frame is 100 milliseconds (decision: the value pixel editor uses for new frames is not on the
  pages read; the default is fixed here so that every agent creates the same frame).
- Total duration of a sprite is the sum of `duration_ms` over `frame_order`, in milliseconds, as `u64`.

## 3. Commands

### type:FrameCommand — Payload enum of the `frame` namespace

- **Owner:** ASE

One variant per `cmd:frame.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum FrameCommand {
    Create { document: Id<Document>, sprite: Id<Sprite>, at_index: u32, count: u16, duration_ms: Option<u32> },
    CreateEmpty { document: Id<Document>, sprite: Id<Sprite>, at_index: u32, count: u16, duration_ms: Option<u32> },
    Delete { document: Id<Document>, sprite: Id<Sprite>, frames: FrameRange },
    Duplicate { document: Id<Document>, sprite: Id<Sprite>, frames: FrameRange, at_index: u32 },
    Move { document: Id<Document>, sprite: Id<Sprite>, frames: FrameRange, to_index: u32 },
    Reverse { document: Id<Document>, sprite: Id<Sprite>, frames: FrameRange },
    SetDuration { document: Id<Document>, sprite: Id<Sprite>, frames: FrameRange, duration_ms: u32 },
    SetUserData { document: Id<Document>, sprite: Id<Sprite>, frame: Id<Frame>, user_data: UserData },
    Play { document: Id<Document>, sprite: Id<Sprite>, scope: PlaybackScope, once: bool, now: Timestamp },
    Stop { document: Id<Document>, now: Timestamp },
    Seek { document: Id<Document>, frame: Id<Frame> },
}
```

### cmd:frame.create — Insert frames

- **Satisfies:** REQ-ASE-440, REQ-ASE-441
- **Gating:** REQ-ASE-401, REQ-ASE-404, REQ-ASE-416, REQ-ASE-440, REQ-ASE-441, REQ-ASE-463, REQ-ASE-497, REQ-ASE-499
- **Effects:** none
- **Limits:** limit.frame_count_max, limit.frame_insert_count_max, limit.frame_duration_max, limit.cel_count_max, limit.authored_pixels_max, limit.id_counter_max
- **Payload:** `FrameCreate { document: Id<Document>, sprite: Id<Sprite>, at_index: u32, count: u16, duration_ms: Option<u32> }`. `at_index` is in `0..=len`.
  `count` is in `1..=256`. `duration_ms` defaults to 100.
- **Result:** `FrameReceipt { created: Vector<Id<Frame>>, created_cels: u32 }`.
- **Errors:** err:document.not_found, err:sprite.not_found, err:frame.invalid_index, err:frame.invalid_duration, err:frame.limit_exceeded, err:frame.invalid_count, err:cel.limit_exceeded, err:sprite.pixel_budget_exceeded, err:validate.id_exhausted
- **Undo:** Undoable as one entry. Undo removes the created frames and their cels.
- **Surfaces:** UI: `ui:panel.timeline` "New frame" button, `ui:menu.sprite.new_frame` (Alt+N); MCP `frame_create`; CLI `eidovra frame create`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `AtIndex > frame.total(State, Document, Sprite)` | `err:frame.invalid_index` | `REQ-ASE-440`, `AC-ASE-440.1` |
| 4 | `frame.duration_out(DurationMs, limit.frame_duration_max)` | `err:frame.invalid_duration` | `REQ-ASE-446`, `AC-ASE-446.1` |
| 5 | `frame.total(State, Document, Sprite) + Count > limit.frame_count_max` | `err:frame.limit_exceeded` | `REQ-ASE-404` |
| 6 | `Count < 1 or Count > limit.frame_insert_count_max` | `err:frame.invalid_count` | `REQ-ASE-404` |
| 7 | `sprite.cel_count(State, Document, Sprite) + frame.created_cel_count(State, Document, Sprite, AtIndex, Count) > limit.cel_count_max` | `err:cel.limit_exceeded` | `REQ-ASE-404` |
| 8 | `frame.created_pixels(State, Document, Sprite, AtIndex, Count) + sprite.authored_pixels(State, Document, Sprite) > limit.authored_pixels_max` | `err:sprite.pixel_budget_exceeded` | `REQ-ASE-499` |
| 9 | `frame.create_ids_exhausted(State, Replica, Document, Sprite, AtIndex, Count, limit.id_counter_max)` | `err:validate.id_exhausted` | `REQ-ASE-401` |
| 10 | `true` | `ok(frame.created_state(State, Replica, Document, Sprite, AtIndex, Count, DurationMs), FrameReceipt(frame.created_ids(State, Replica, Document, Sprite, AtIndex, Count), frame.created_cel_count(State, Document, Sprite, AtIndex, Count), 0, None()), [])` | `REQ-ASE-440`, `REQ-ASE-441`, `REQ-ASE-463` |

The rows follow the `Errors` line with `err:document.not_found` first. `DurationMs` absent means 100 (section 2), and `frame.duration_out` is false for an
absent duration. `frame.created_cel_count` counts the cels the prefer-linked and continuous rules of `cels.md` section 4 create. Row 7 is the cel count of
section 9 of this file; the code is the one `cels.md` section 11 names. The ids of the created frames are taken first, in index order, and then the ids of
the created cels by frame and then by layer, in the order of allocated ids of `sprite.md` section 1.

**Semantics.** New frames are inserted before the frame at `at_index`, or at the end when `at_index == len`. Cels are created at the inserted frames
only by the prefer-linked rule of `cels.md` §4.1 and the continuous rule of `cels.md` §4.2, in block order; no other cel is created. Frames inserted
strictly inside a tag's range are inside the tag (§5.2).

**Definitions (ADR-1648).** The rows above are formal: `frame.total` is the length of `frame_order` of the sprite (no failure for a missing sprite: rows 1 and 2 come first); a duration is out of range when it is
present and outside `1..=limit.frame_duration_max`. The rules of `cels.md` §4 give a cel at every inserted frame of a layer `L` that is an image layer
with `prefer_linked_cels` or `continuous` set and has a cel `e` at a frame before `at_index` (the nearest such frame): an inserted frame's nearest earlier
cel is `e` itself or a cel made from `e` at an earlier inserted frame, so every inserted frame of `L` takes its cel from `e`. With `prefer_linked_cels`
the cel is `Linked` to the holder of `e`; otherwise it is an `Image` holding a copy of the pixels of `e` (of its holder when `e` is linked). Position,
opacity and z-index are those of `e`, `user_data` is empty. The ids are allocated in one sequence: the `count` frames in index order, then the cels by
inserted frame and, within a frame, by layer in the walk order of the layers (`sprite.md` section 1, depth first, each group followed by its members).
The created pixels are the areas of the copies; a linked cel counts nothing (REQ-ASE-499).

```noema frame.create
def frame.total :: app_state -> id(document) -> id(sprite) -> int.
frame.total(S, D, Sp) := array.len(frame_order(sprite_of(S, D, Sp))).

def frame.duration_out :: option(u32) -> int -> bool.
frame.duration_out(None(), _) := false.
frame.duration_out(Some(Ms), Max) := Ms < 1 or Ms > Max.

def frame.duration_of :: option(u32) -> u32.
frame.duration_of(None()) := 100.
frame.duration_of(Some(Ms)) := Ms.

def frame.no_layers :: array(id(layer)).
frame.no_layers := array.empty().

def frame.rev :: array(id(layer)) -> array(id(layer)).
frame.rev(A) := array.tabulate(array.len(A), I, array.at(A, array.len(A) - 1 - I)).

def frame.walk_step :: sprite -> (array(id(layer)), array(id(layer))) -> (array(id(layer)), array(id(layer))).
frame.walk_step(Sp, Acc) :=
    Stack is fst(Acc),
    Top is array.at(Stack, array.len(Stack) - 1),
    Rest is array.tabulate(array.len(Stack) - 1, K, array.at(Stack, K)),
    Kids is case(map.find(layers(Sp), Top), [ None() => frame.no_layers, Some(Ly) => children(Ly) ]),
    ( array.concat(Rest, frame.rev(Kids)), array.push(snd(Acc), Top) ).

def frame.walk_go :: sprite -> (array(id(layer)), array(id(layer))) -> array(id(layer)).
frame.walk_go(Sp, Acc) := ( array.len(fst(Acc)) == 0 -> snd(Acc) ; frame.walk_go(Sp, frame.walk_step(Sp, Acc)) ).

def frame.layer_walk :: sprite -> array(id(layer)) -> array(id(layer)).
frame.layer_walk(Sp, Ids) := frame.walk_go(Sp, (frame.rev(Ids), frame.no_layers)).

def frame.cel_match :: id(layer) -> id(frame) -> option(cel) -> cel -> option(cel).
frame.cel_match(L, F, Acc, C) := ( layer(C) == L and frame(C) == F -> Some(C) ; Acc ).

def frame.cel_in :: sprite -> id(layer) -> id(frame) -> option(cel).
frame.cel_in(Sp, L, F) := array.fold(frame.cel_match(L, F), None(), map.values(cels(Sp))).

def frame.source_step :: sprite -> id(layer) -> option(cel) -> int -> option(cel).
frame.source_step(Sp, L, Acc, I) :=
    case(frame.cel_in(Sp, L, array.at(frame_order(Sp), I)), [ None() => Acc, Some(C) => Some(C) ]).

def frame.source_cel :: sprite -> id(layer) -> int -> option(cel).
frame.source_cel(Sp, L, AtIndex) := array.fold(frame.source_step(Sp, L), None(), array.range(0, AtIndex)).

def frame.rule_applies :: sprite -> int -> id(layer) -> bool.
frame.rule_applies(Sp, AtIndex, L) :=
    case(map.find(layers(Sp), L),
         [ None() => false
         , Some(Ly) => ( layer.kind_is_image(kind(Ly)) and (prefer_linked_cels(flags(Ly)) or continuous(flags(Ly)))
                         -> case(frame.source_cel(Sp, L, AtIndex), [ None() => false, Some(_) => true ])
                         ; false ) ]).

def frame.rule_add :: sprite -> int -> array(id(layer)) -> id(layer) -> array(id(layer)).
frame.rule_add(Sp, AtIndex, Acc, L) := ( frame.rule_applies(Sp, AtIndex, L) -> array.push(Acc, L) ; Acc ).

def frame.rule_layers :: sprite -> int -> array(id(layer)).
frame.rule_layers(Sp, AtIndex) := array.fold(frame.rule_add(Sp, AtIndex), frame.no_layers, frame.layer_walk(Sp, root_layers(Sp))).

def frame.created_cel_count :: app_state -> id(document) -> id(sprite) -> u32 -> u16 -> int.
frame.created_cel_count(S, D, Sp, AtIndex, Count) := Count * array.len(frame.rule_layers(sprite_of(S, D, Sp), AtIndex)).

def frame.is_linking :: sprite -> id(layer) -> bool.
frame.is_linking(Sp, L) := case(map.find(layers(Sp), L), [ None() => false, Some(Ly) => prefer_linked_cels(flags(Ly)) ]).

def frame.holder :: cel -> id(cel).
frame.holder(E) := case(content(E), [ Linked(H) => H, _ => id(E) ]).

def frame.source_buffer :: sprite -> cel -> pixel_buffer.
frame.source_buffer(Sp, E) :=
    case(content(E),
         [ Image(B) => B
         , Linked(H) => case(map.find(cels(Sp), H), [ Some(Hc) => case(content(Hc), [ Image(B) => B, _ => pixel_buffer.filled(colour_mode(Sp), size(Sp), color_mode.empty_value(colour_mode(Sp))) ])
                                                    , None() => pixel_buffer.filled(colour_mode(Sp), size(Sp), color_mode.empty_value(colour_mode(Sp))) ])
         , Tilemap(_) => pixel_buffer.filled(colour_mode(Sp), size(Sp), color_mode.empty_value(colour_mode(Sp))) ]).

def frame.copy_area :: sprite -> int -> int -> id(layer) -> int.
frame.copy_area(Sp, AtIndex, Acc, L) :=
    ( frame.is_linking(Sp, L) -> Acc
    ; case(frame.source_cel(Sp, L, AtIndex), [ None() => Acc, Some(E) => Acc + pixel_buffer.area(frame.source_buffer(Sp, E)) ]) ).

def frame.created_pixels :: app_state -> id(document) -> id(sprite) -> u32 -> u16 -> int.
frame.created_pixels(S, D, Sp, AtIndex, Count) :=
    X is sprite_of(S, D, Sp),
    Count * array.fold(frame.copy_area(X, AtIndex), 0, frame.rule_layers(X, AtIndex)).

def frame.id_need :: app_state -> id(document) -> id(sprite) -> u32 -> u16 -> int.
frame.id_need(S, D, Sp, AtIndex, Count) := Count + frame.created_cel_count(S, D, Sp, AtIndex, Count).

def frame.create_ids_exhausted :: app_state -> replica_id -> id(document) -> id(sprite) -> u32 -> u16 -> int -> bool.
frame.create_ids_exhausted(S, R, D, Sp, AtIndex, Count, Max) :=
    alloc.counter(project(S), R) + frame.id_need(S, D, Sp, AtIndex, Count) - 1 >= Max.

def frame.all_ids :: app_state -> replica_id -> id(document) -> id(sprite) -> u32 -> u16 -> array(id(any)).
frame.all_ids(S, R, D, Sp, AtIndex, Count) := alloc.sequence(project(S), R, frame.id_need(S, D, Sp, AtIndex, Count)).

def frame.created_ids :: app_state -> replica_id -> id(document) -> id(sprite) -> u32 -> u16 -> array(id(frame)).
frame.created_ids(S, R, D, Sp, AtIndex, Count) := array.tabulate(Count, I, array.at(frame.all_ids(S, R, D, Sp, AtIndex, Count), I)).

def frame.order_item :: array(id(frame)) -> array(id(frame)) -> int -> int -> id(frame).
frame.order_item(Order, New, AtIndex, I) :=
    ( I < AtIndex -> array.at(Order, I)
    ; ( I < AtIndex + array.len(New) -> array.at(New, I - AtIndex) ; array.at(Order, I - array.len(New)) ) ).

def frame.add_frame :: u32 -> map(id(frame), frame) -> id(frame) -> map(id(frame), frame).
frame.add_frame(Dur, Acc, F) := map.insert(Acc, F, Frame(F, Dur, user_data.empty())).

def frame.made_cel :: sprite -> int -> id(cel) -> id(layer) -> id(frame) -> cel.
frame.made_cel(Sp, AtIndex, C, L, F) :=
    case(frame.source_cel(Sp, L, AtIndex),
         [ None() => Cel(C, L, F, Image(pixel_buffer.filled(colour_mode(Sp), size(Sp), color_mode.empty_value(colour_mode(Sp)))), Position(0, 0), 255, 0, user_data.empty())
         , Some(E) => Cel(C, L, F, ( frame.is_linking(Sp, L) -> Linked(frame.holder(E)) ; Image(frame.source_buffer(Sp, E)) ),
                          position(E), opacity(E), z_index(E), user_data.empty()) ]).

def frame.add_cel :: sprite -> int -> array(id(any)) -> array(id(layer)) -> int -> map(id(cel), cel) -> int -> map(id(cel), cel).
frame.add_cel(Sp, AtIndex, Ids, Ls, Count, Acc, K) :=
    NL is array.len(Ls),
    C is array.at(Ids, Count + K),
    map.insert(Acc, C, frame.made_cel(Sp, AtIndex, C, array.at(Ls, K rem NL), array.at(Ids, K / NL))).

def frame.inserted :: sprite -> array(id(any)) -> u32 -> u16 -> u32 -> sprite.
frame.inserted(Sp, Ids, AtIndex, Count, Dur) :=
    New is array.tabulate(Count, I, array.at(Ids, I)),
    Ls is frame.rule_layers(Sp, AtIndex),
    Order is array.tabulate(array.len(frame_order(Sp)) + Count, I, frame.order_item(frame_order(Sp), New, AtIndex, I)),
    Frames is array.fold(frame.add_frame(Dur), frames(Sp), New),
    Cels is array.fold(frame.add_cel(Sp, AtIndex, Ids, Ls, Count), cels(Sp), array.range(0, Count * array.len(Ls))),
    Sprite(id(Sp), name(Sp), size(Sp), colour_mode(Sp), pixel_ratio(Sp), palette(Sp), Frames, Order, layers(Sp), root_layers(Sp), Cels, tilemaps(Sp), tilesets(Sp), tags(Sp), slices(Sp), grid(Sp), guides(Sp), user_data(Sp), mask(Sp), fx(Sp), hardware(Sp), cycles(Sp), palette_policy(Sp), material_groups(Sp), bake_links(Sp), directional_sets(Sp), render_references(Sp)).

def frame.created_state :: app_state -> replica_id -> id(document) -> id(sprite) -> u32 -> u16 -> option(u32) -> app_state.
frame.created_state(S, R, D, Sp, AtIndex, Count, DurationMs) :=
    Ids is frame.all_ids(S, R, D, Sp, AtIndex, Count),
    alloc.advance(sprite.with_sprite(S, D, frame.inserted(sprite_of(S, D, Sp), Ids, AtIndex, Count, frame.duration_of(DurationMs))), R, array.len(Ids)).
```

### cmd:frame.delete — Delete frames

- **Satisfies:** REQ-ASE-442
- **Gating:** REQ-ASE-416, REQ-ASE-442, REQ-ASE-497
- **Effects:** none
- **Limits:** none
- **Payload:** `FrameDelete { document: Id<Document>, sprite: Id<Sprite>, frames: FrameRange }`. The range must have `last < len` (`first <= last` holds by the type).
- **Result:** `FrameReceipt` with `created` empty and `removed_cels` set to the number of cels removed.
- **Errors:** err:document.not_found, err:sprite.not_found, err:frame.invalid_range, err:frame.last_frame
- **Undo:** Undoable as one entry: restores frames, cels and tag ranges.
- **Surfaces:** UI: `ui:menu.sprite.delete_frame` and the timeline frame header; MCP `frame_delete`; CLI `eidovra frame delete`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `last(Frames) >= frame.count(State, Document, Sprite)` | `err:frame.invalid_range` | `REQ-ASE-442`, `AC-ASE-442.2` |
| 4 | `frame_range.size(Frames) >= frame.count(State, Document, Sprite)` | `err:frame.last_frame` | `REQ-ASE-442`, `AC-ASE-442.1` |
| 5 | `true` | `ok(active.after_delete_frames(frame.deleted_state(State, Document, Sprite, Frames), Document, frame.removed_ids(State, Document, Sprite, Frames)), FrameReceipt([], 0, frame.removed_cel_count(State, Document, Sprite, Frames), None()), [])` | `REQ-ASE-442`, `AC-ASE-442.2`, ADR-1163 |

`frame.removed_ids(S, D, Sp, Frames)` is the list of the ids of the frames that `frame.deleted_state` removes. When the active frame of `D` (`active[D].frame`, `architecture/state-model.md` section 2.3) is one of them, the same transition sets it to `None` (WG-6751 follow-up Q1; `active.after_delete_frames`).

The rows follow the `Errors` line with `err:document.not_found` first. `frame_range.size` is `last - first + 1`. The tag rule of section 5.1 and the
holder re-homing of `cels.md` section 5.3 run in the state term. Cels on a locked layer are removed (decision ADR-0462, lock table of `layers.md`).

**Semantics.** The sprite must keep one frame (`err:frame.last_frame`). Cels at the deleted frames are removed, including cels on locked layers: a lock
protects pixels from edits, and deleting a whole frame is not an edit of pixels (decision ADR-0462). Tags are adjusted by
the tag rule of §5.1. Linked cels whose image holder is deleted are re-homed by cels.md §5.3 in the same transaction.

### cmd:frame.duplicate — Duplicate frames

- **Satisfies:** REQ-ASE-443
- **Gating:** REQ-ASE-401, REQ-ASE-403, REQ-ASE-404, REQ-ASE-416, REQ-ASE-440, REQ-ASE-443, REQ-ASE-497, REQ-ASE-499
- **Effects:** none
- **Limits:** limit.frame_count_max, limit.frame_insert_count_max, limit.cel_count_max, limit.authored_pixels_max, limit.id_counter_max
- **Payload:** `FrameDuplicate { document: Id<Document>, sprite: Id<Sprite>, frames: FrameRange, at_index: u32 }`. `at_index` is the insertion index of the copies, as for `frame.create`.
- **Result:** `FrameReceipt` with `created` in order.
- **Errors:** err:document.not_found, err:sprite.not_found, err:frame.invalid_range, err:frame.invalid_index, err:frame.limit_exceeded, err:frame.invalid_count, err:cel.limit_exceeded, err:sprite.pixel_budget_exceeded, err:validate.id_exhausted
- **Undo:** Undoable as one entry.
- **Surfaces:** UI: `ui:menu.sprite.duplicate_frame`; MCP `frame_duplicate`; CLI `eidovra frame duplicate`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `last(Frames) >= frame.count(State, Document, Sprite)` | `err:frame.invalid_range` | `REQ-ASE-443` |
| 4 | `AtIndex > frame.count(State, Document, Sprite)` | `err:frame.invalid_index` | `REQ-ASE-440`, `AC-ASE-440.2` |
| 5 | `frame.count(State, Document, Sprite) + frame_range.size(Frames) > limit.frame_count_max` | `err:frame.limit_exceeded` | `REQ-ASE-404` |
| 6 | `frame_range.size(Frames) < 1 or frame_range.size(Frames) > limit.frame_insert_count_max` | `err:frame.invalid_count` | `REQ-ASE-404` |
| 7 | `sprite.cel_count(State, Document, Sprite) + frame.copied_cel_count(State, Document, Sprite, Frames) > limit.cel_count_max` | `err:cel.limit_exceeded` | `REQ-ASE-404` |
| 8 | `sprite.authored_pixels(State, Document, Sprite) + frame.copied_pixels(State, Document, Sprite, Frames) > limit.authored_pixels_max` | `err:sprite.pixel_budget_exceeded` | `REQ-ASE-499` |
| 9 | `frame.duplicate_ids_exhausted(State, Replica, Document, Sprite, Frames, limit.id_counter_max)` | `err:validate.id_exhausted` | `REQ-ASE-401` |
| 10 | `true` | `ok(frame.duplicated_state(State, Replica, Document, Sprite, Frames, AtIndex), FrameReceipt(frame.duplicated_ids(State, Replica, Document, Sprite, Frames), frame.copied_cel_count(State, Document, Sprite, Frames), 0, None()), [])` | `REQ-ASE-443`, `REQ-ASE-440` |

The rows follow the `Errors` line with `err:document.not_found` first. Row 6 applies the 256 of section 9 to the range size, since a duplicate has no `count`
field. The ids of the copies are taken in the order of allocated ids of `sprite.md` section 1: the copied frames in `frame_order`, then the copied cels by frame and then by layer. The copied cels are the cels of the range (Semantics paragraph), and a copied linked cel whose holder lies outside the range becomes an image, which
is what `frame.copied_pixels` counts. Tags are not copied, and the tag rule of section 5.2 applies to `AtIndex`.

**Semantics.** Every copied frame gets a new id. Every cel at a copied frame is copied to the new frame with a new id. A linked cel
whose image holder is also copied is copied as a linked cel to the copy of that holder (cels.md §7). A linked cel whose holder is
outside the range is copied as a new image cel with copied pixels. Tags are not copied. Slice keys at a copied frame are copied to the
new frame (`slices.md` §2.1), so every slice keeps its bounds at the copy. The copies are inside a tag exactly when the insertion index
is strictly inside its range (§5.2).

### cmd:frame.move — Move a block of frames

- **Satisfies:** REQ-ASE-444
- **Gating:** REQ-ASE-416, REQ-ASE-444, REQ-ASE-447, REQ-ASE-497
- **Effects:** none
- **Limits:** none
- **Payload:** `FrameMove { document: Id<Document>, sprite: Id<Sprite>, frames: FrameRange, to_index: u32 }`. `to_index` is the index in the list after the block is
  removed, in `0..=(len - block_len)`.
- **Result:** `FrameReceipt`.
- **Errors:** err:document.not_found, err:sprite.not_found, err:frame.invalid_range, err:frame.invalid_index, err:frame.splits_tag, err:layer.locked
- **Undo:** Undoable as one entry: restores the previous order.
- **Surfaces:** UI: drag of frame headers in `ui:panel.timeline` (`timeline/behaviour.md` §3); MCP `frame_move`; CLI `eidovra frame move`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `last(Frames) >= frame.count(State, Document, Sprite)` | `err:frame.invalid_range` | `REQ-ASE-444` |
| 4 | `ToIndex > frame.count(State, Document, Sprite) - frame_range.size(Frames)` | `err:frame.invalid_index` | `REQ-ASE-444`, `AC-ASE-444.1` |
| 5 | `frame.splits_tag(State, Document, Sprite, Frames)` | `err:frame.splits_tag` | `REQ-ASE-444`, `AC-ASE-444.2` |
| 6 | `frame.range_has_locked_cel(State, Document, Sprite, Frames)` | `err:layer.locked` | `REQ-ASE-416` |
| 7 | `true` | `ok(frame.moved_state(State, Document, Sprite, Frames, ToIndex), FrameReceipt([], 0, 0, None()), [])` | `REQ-ASE-444`, `AC-ASE-444.1` |

The rows follow the `Errors` line with `err:document.not_found` first. `ToIndex` is the index in the list after the block is removed, so the bound of row 4 is
`len - block_len`. `frame.splits_tag` is the predicate of section 5.1 (exactly one tag end inside the block) and `frame.range_has_locked_cel` is the lock
row of `layers.md` section 4.1 for `cmd:frame.move`.

**Semantics.** The block keeps its internal order. Tags that have exactly one of their ends inside the block are refused with `err:frame.splits_tag`
(§5.1); tags with both ends inside move with the block, and tags with both ends outside keep their ends. A block that lands strictly inside a tag's
range (§5.2) makes those frames part of the tag, because a tag's membership is its frame order between its ends. A block that contains a cel of a
locked layer is refused with `err:layer.locked` (lock table, `layers.md` §4.1), because those cels change their frame.

### cmd:frame.reverse — Reverse a range of frames

- **Satisfies:** REQ-ASE-445
- **Gating:** REQ-ASE-416, REQ-ASE-445, REQ-ASE-447, REQ-ASE-497
- **Effects:** none
- **Limits:** none
- **Payload:** `FrameReverse { document: Id<Document>, sprite: Id<Sprite>, frames: FrameRange }`; the range must contain at least two frames.
- **Result:** `FrameReceipt`.
- **Errors:** err:document.not_found, err:sprite.not_found, err:frame.invalid_range, err:frame.splits_tag, err:layer.locked
- **Undo:** Undoable as one entry.
- **Surfaces:** UI: `ui:menu.sprite.reverse_frames` (Sprite > Reverse frames); MCP `frame_reverse`; CLI `eidovra frame reverse`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `last(Frames) >= frame.count(State, Document, Sprite) or frame_range.size(Frames) < 2` | `err:frame.invalid_range` | `REQ-ASE-445` |
| 4 | `frame.splits_tag(State, Document, Sprite, Frames)` | `err:frame.splits_tag` | `REQ-ASE-445`, `AC-ASE-445.1` |
| 5 | `frame.range_has_locked_cel(State, Document, Sprite, Frames)` | `err:layer.locked` | `REQ-ASE-416` |
| 6 | `true` | `ok(frame.reversed_state(State, Document, Sprite, Frames), FrameReceipt([], 0, 0, None()), [])` | `REQ-ASE-445`, `AC-ASE-445.1` |

The rows follow the `Errors` line with `err:document.not_found` first. The Payload line requires at least two frames, and a one-frame range is refused with
`err:frame.invalid_range`, the code the Errors line gives for a range that does not fit the sprite. For `frame.splits_tag` the predicate is the one of
section 5 for a range: exactly one tag end inside the range is refused, and two ends inside swap as the Semantics paragraph says.

**Semantics.** The list order of the range is reversed; frame ids and durations move with their frames, so a frame keeps its duration.
Tags with both ends inside the range swap `from` and `to` so that `from` still precedes `to` in the new order (INV-ASE-403).
Cels move with their frames; no cel content changes. A range containing a cel of a locked layer is refused with `err:layer.locked`, as for `frame.move`.

### cmd:frame.set_duration — Set the duration of frames

- **Satisfies:** REQ-ASE-446
- **Gating:** REQ-ASE-404, REQ-ASE-446, REQ-ASE-497
- **Effects:** none
- **Limits:** limit.frame_duration_max
- **Payload:** `FrameSetDuration { document: Id<Document>, sprite: Id<Sprite>, frames: FrameRange, duration_ms: u32 }`.
- **Result:** `FrameReceipt` with empty `created`.
- **Errors:** err:document.not_found, err:sprite.not_found, err:frame.invalid_range, err:frame.invalid_duration
- **Undo:** Undoable as one entry: restores each frame's previous duration.
- **Surfaces:** UI: `ui:panel.timeline` frame properties field "Duration"; MCP `frame_set_duration`; CLI `eidovra frame duration`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `last(Frames) >= frame.count(State, Document, Sprite)` | `err:frame.invalid_range` | `REQ-ASE-446` |
| 4 | `DurationMs < 1 or DurationMs > limit.frame_duration_max` | `err:frame.invalid_duration` | `REQ-ASE-446`, `AC-ASE-446.1` |
| 5 | `true` | `ok(frame.duration_state(State, Document, Sprite, Frames, DurationMs), FrameReceipt([], 0, 0, None()), [])` | `REQ-ASE-446` |

The rows follow the `Errors` line with `err:document.not_found` first. `DurationMs` is the `u32` of the payload; a value above the limit is refused.

### cmd:frame.set_user_data — Set frame user data

- **Satisfies:** REQ-ASE-447
- **Gating:** REQ-ASE-403, REQ-ASE-447, REQ-ASE-497
- **Effects:** none
- **Limits:** none
- **Payload:** `FrameSetUserData { document: Id<Document>, sprite: Id<Sprite>, frame: Id<Frame>, user_data: UserData }`.
- **Result:** `FrameReceipt`.
- **Errors:** err:document.not_found, err:sprite.not_found, err:frame.not_found, err:frame.invalid_property
- **Undo:** Undoable as one entry.
- **Surfaces:** UI: `ui:panel.properties` of a frame; MCP `frame_set_user_data`; CLI `eidovra frame user-data`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `\+ frame.exists(State, Document, Sprite, Frame)` | `err:frame.not_found` | `REQ-ASE-447` |
| 4 | `frame.user_data_invalid(UserData)` | `err:frame.invalid_property` | `REQ-ASE-447` |
| 5 | `true` | `ok(frame.user_data_state(State, Document, Sprite, Frame, UserData), FrameReceipt([], 0, 0, None()), [])` | `REQ-ASE-447`, `AC-ASE-447.1` |

The rows follow the `Errors` line with `err:document.not_found` first. `frame.user_data_invalid` is true when the value is outside the limits of
`types.md` section 10, which are not restated here.

### type:FrameQuery — Payload enum of the `frame` namespace

- **Owner:** ASE

One variant per `qry:frame.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum FrameQuery {
    List { sprite: Id<Sprite> },
    PlaybackAt { sprite: Id<Sprite>, playback: SpritePlayback, now: Timestamp },
}
```

### qry:frame.list — List frames

- **Satisfies:** REQ-ASE-448
- **Gating:** REQ-ASE-448
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite> }`.
- **Result:** `Vector<FrameInfo>` (type §8) in index order, and `total_duration_ms: u64`.
- **Errors:** err:sprite.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 2 | `true` | `ok(frame.list_of(State, Sprite))` | `REQ-ASE-448`, `AC-ASE-448.1` |

The result is the `Vector<FrameInfo>` in index order together with `total_duration_ms`, the sum of the durations (`AC-ASE-448.1`).

## 4. Requirements

### REQ-ASE-440 — Frame insertion places frames at the index

- **Statement:** A created frame block appears at `at_index` in `frame_order`, and the order of the other frames is unchanged.
- **Priority:** must

#### AC-ASE-440.1 — Insertion order

- **Criterion:** For 1000 random insertions into sprites of up to 100 frames, the other frames keep their relative order, and the created block occupies `at_index..at_index+count`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, ase_frame_op_case,
        holds(array.len(frame_order(frame.after_create(I))) == array.len(frame_order(frame.before(I))) + count(I))
        & all(J, u32,
            holds(J < array.len(frame_order(frame.after_create(I))))
            => holds(array.at(frame_order(frame.after_create(I)), J)
                     == ( J < at_index(I) -> array.at(frame_order(frame.before(I)), J)
                        ; ( J < at_index(I) + count(I) -> array.at(frame.new_ids(I), J - at_index(I))
                          ; array.at(frame_order(frame.before(I)), J - count(I)) ))))).
evidence := sampled(gen.Insertion, 1000).
```

#### AC-ASE-440.2 — Insertion at a tag boundary

- **Criterion:** For 1000 random tags and insertions, a block inserted at index `from` or at index `to + 1` of its tag is outside the tag (its frames are not between
  the tag's ends), and a block inserted at any index `i` with `from < i <= to` is inside it; checked against the membership rule of §5.2 (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, ase_tag_insertion_case,
        all(K, u16,
            holds(K < count(I))
            => ((holds(at_index(I) == frame.index_of(frame_order(frame.before(I)), from(map.get(tags(frame.before(I)), tag(I)))) or at_index(I) == frame.index_of(frame_order(frame.before(I)), to(map.get(tags(frame.before(I)), tag(I)))) + 1)
                 => holds(\+ tag.contains(frame_order(frame.after_create(I)), map.get(tags(frame.after_create(I)), tag(I)), array.at(frame.new_ids(I), K))))
                & (holds(frame.index_of(frame_order(frame.before(I)), from(map.get(tags(frame.before(I)), tag(I)))) < at_index(I) and at_index(I) =< frame.index_of(frame_order(frame.before(I)), to(map.get(tags(frame.before(I)), tag(I)))))
                   => holds(tag.contains(frame_order(frame.after_create(I)), map.get(tags(frame.after_create(I)), tag(I)), array.at(frame.new_ids(I), K))))))).
evidence := sampled(gen.TagInsertion, 1000).
```

### REQ-ASE-441 — Created frames get continuous cels only where the layer asks

- **Statement:** A created frame has a cel on a layer only when the layer is `continuous` and the previous frame has a cel there (cels.md §4.2).
- **Priority:** must

#### AC-ASE-441.1 — Continuous rule

- **Criterion:** For 500 random sprites, the cels created by `frame.create` are exactly those of the continuous rule; checked by set equality.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, ase_frame_op_case,
        all(L, id(layer),
            holds(map.has(layers(frame.after_create(I)), L)
                  and cel.layer_is_image(frame.created_state(state(I), replica(I), document(I), sprite(I), at_index(I), count(I), None()), document(I), sprite(I), L)
                  and (\+ prefer_linked_cels(flags(layer.of(frame.created_state(state(I), replica(I), document(I), sprite(I), at_index(I), count(I), None()), document(I), sprite(I), L)))))
            => all(K, u32,
                holds(K < count(I))
                => holds(cel.exists_at(frame.created_state(state(I), replica(I), document(I), sprite(I), at_index(I), count(I), None()), document(I), sprite(I), L, array.at(frame.new_ids(I), K))
                         == (continuous(flags(layer.of(frame.created_state(state(I), replica(I), document(I), sprite(I), at_index(I), count(I), None()), document(I), sprite(I), L)))
                             and option.is_some(cel.nearest_before(frame.after_create(I), L, array.at(frame.new_ids(I), K)))))))).
evidence := sampled(gen.SpriteFrameOp, 500).
```

### REQ-ASE-442 — Deleting frames

- **Statement:** Deleting frames removes exactly their cels and keeps at least one frame.
- **Priority:** must

#### AC-ASE-442.1 — Last frame is kept

- **Criterion:** Deleting the only frame returns `err:frame.last_frame`; deleting all but one frame succeeds for every sprite of up to 100 frames.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(N, u8,
        holds(1 =< N and N =< 100)
        => (holds(N == 1)
            => holds(cmd:frame.delete(document(frame.fixture(N)), sprite(frame.fixture(N)), FrameRange(0, 0), state(frame.fixture(N))) == Err("frame.last_frame")))
        & (holds(N >= 2)
           => holds(case(cmd:frame.delete(document(frame.fixture(N)), sprite(frame.fixture(N)), FrameRange(0, N - 2), state(frame.fixture(N))), [Ok(_) => true, Err(_) => false])))).
evidence := exhaustive.
```

#### AC-ASE-442.2 — Tag survivors after deletion

- **Criterion:** For a sprite of frames A B C D E with a tag from B to D: deleting {B} leaves the tag from C to D; deleting {B, D} leaves it from C to C;
  deleting {B, C, D} deletes the tag. For a single-frame tag over B with B deleted, the tag is deleted. For 500 random deletions, every surviving tag has
  `from` at or before `to` in `frame_order` (INV-ASE-403) and covers exactly the survivors between its old ends, by the reference function of §5.1 (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := holds(tag.range_after_deletion(["A", "B", "C", "D", "E"], "B", "D", ["B"]) == Some(["C", "D"])
              and tag.range_after_deletion(["A", "B", "C", "D", "E"], "B", "D", ["B", "D"]) == Some(["C", "C"])
              and tag.range_after_deletion(["A", "B", "C", "D", "E"], "B", "D", ["B", "C", "D"]) == None()
              and tag.range_after_deletion(["A", "B", "C", "D", "E"], "B", "B", ["B"]) == None())
    & all(D, ase_random_deletion_case,
        all(T, id(tag),
            holds(map.has(tags(frame.before(D)), T))
            => holds(case(tag.range_after_deletion(frame_order(frame.before(D)), from(map.get(tags(frame.before(D)), T)), to(map.get(tags(frame.before(D)), T)), frame.removed_ids(state(D), document(D), sprite(D), frames(D))),
                 [ Some(R) => (map.has(tags(frame.after_delete(D)), T)
                               and from(map.get(tags(frame.after_delete(D)), T)) == array.at(R, 0) and to(map.get(tags(frame.after_delete(D)), T)) == array.at(R, 1)
                               and frame.index_of(frame_order(frame.after_delete(D)), from(map.get(tags(frame.after_delete(D)), T))) =< frame.index_of(frame_order(frame.after_delete(D)), to(map.get(tags(frame.after_delete(D)), T))))
                 , None() => \+ map.has(tags(frame.after_delete(D)), T) ])))).
evidence := [concrete, sampled(gen.RandomDeletion, 500)].
```

### REQ-ASE-443 — Duplicating frames preserves content

- **Statement:** A duplicated frame has the same pixels as its source in every layer and the same duration; ids are new.
- **Priority:** must

#### AC-ASE-443.1 — Duplicate content equality

- **Criterion:** For 300 generated sprites and random ranges, every copied image cel's pixel buffer equals its source (zero tolerance) and no id is shared.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, ase_frame_op_case,
        all(K, u32,
            holds(K < frame_range.size(frames(R)))
            => all(L, id(layer),
                holds(map.has(layers(frame.after_duplicate(R)), L))
                => holds(cel.pixels_of(frame.after_duplicate(R), cel.at(frame.after_duplicate(R), L, array.at(frame.copy_ids(R), K)))
                         == cel.pixels_of(frame.after_duplicate(R), cel.at(frame.after_duplicate(R), L, array.at(frame_order(frame.before(R)), first(frames(R)) + K))))))
        & holds(map.size(frames(frame.after_duplicate(R))) == map.size(frames(frame.before(R))) + frame_range.size(frames(R))
                and map.size(cels(frame.after_duplicate(R))) == map.size(cels(frame.before(R))) + frame.copied_cel_count(state(R), document(R), sprite(R), frames(R)))).
evidence := sampled(gen.SpriteWithRange, 300).
```

### REQ-ASE-444 — Moving a block of frames

- **Statement:** A move keeps all frame and cel ids and produces the order defined in §3.
- **Priority:** must

#### AC-ASE-444.1 — Move result order

- **Criterion:** For 1000 random moves, the resulting order equals the order computed by a reference list operation (remove block, insert at index), zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, ase_frame_op_case,
        holds(frame_order(frame.after_move(M))
              == array.move_block(frame_order(frame.before(M)), first(frames(M)), last(frames(M)), to_index(M)))).
evidence := sampled(gen.RandomMove, 1000).
```

#### AC-ASE-444.2 — A block landing inside a tag joins it

- **Criterion:** For 500 random moves of a block with both tag ends outside it, the frames of each tag after the move are exactly the frames between its unchanged
  ends in the new order, by the reference membership rule of §5.2 (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, ase_block_move_case,
        all(T, id(tag),
            holds(map.has(tags(frame.before(M)), T)
                  and (\+ frame.in_range(frame_order(frame.before(M)), frames(M), from(map.get(tags(frame.before(M)), T))))
                  and (\+ frame.in_range(frame_order(frame.before(M)), frames(M), to(map.get(tags(frame.before(M)), T)))))
            => all(F, id(frame),
                holds(map.has(frames(frame.before(M)), F))
                => holds(tag.contains(frame_order(frame.after_move(M)), map.get(tags(frame.after_move(M)), T), F)
                         == (frame.index_of(frame_order(frame.after_move(M)), from(map.get(tags(frame.before(M)), T))) =< frame.index_of(frame_order(frame.after_move(M)), F)
                             and frame.index_of(frame_order(frame.after_move(M)), F) =< frame.index_of(frame_order(frame.after_move(M)), to(map.get(tags(frame.before(M)), T)))))))).
evidence := sampled(gen.BlockMove, 500).
```

### REQ-ASE-445 — Reversing frames swaps contained tag ends

- **Statement:** Reversing a range reverses the frames, keeps every cel with its frame, and swaps the ends of the tags that lie inside the range.
- **Priority:** must

#### AC-ASE-445.1 — Reverse twice is the identity

- **Criterion:** For 500 random ranges, reversing twice gives the original frame order, durations, cels and tags (`PartialEq`).
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, ase_frame_op_case,
        holds(frame_order(frame.after_reverse_twice(R)) == frame_order(frame.before(R)))
        & all(F, id(frame),
            holds(map.has(frames(frame.before(R)), F))
            => holds(duration_ms(map.get(frames(frame.after_reverse_twice(R)), F)) == duration_ms(map.get(frames(frame.before(R)), F))))
        & holds(cels(frame.after_reverse_twice(R)) == cels(frame.before(R)))
        & holds(tags(frame.after_reverse_twice(R)) == tags(frame.before(R)))).
evidence := sampled(gen.RandomRange, 500).
```

### REQ-ASE-446 — Duration bounds

- **Statement:** Frame durations are integers in 1..=65535 milliseconds.
- **Priority:** must

#### AC-ASE-446.1 — Bounds

- **Criterion:** Durations 0 and 65536 are refused with `err:frame.invalid_duration`; 1 and 65535 are accepted.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(cmd:frame.set_duration(document(frame.fixture(1)), sprite(frame.fixture(1)), FrameRange(0, 0), 0, state(frame.fixture(1))) == Err("frame.invalid_duration")
              and cmd:frame.set_duration(document(frame.fixture(1)), sprite(frame.fixture(1)), FrameRange(0, 0), 65536, state(frame.fixture(1))) == Err("frame.invalid_duration")
              and case(cmd:frame.set_duration(document(frame.fixture(1)), sprite(frame.fixture(1)), FrameRange(0, 0), 1, state(frame.fixture(1))), [Ok(_) => true, Err(_) => false])
              and case(cmd:frame.set_duration(document(frame.fixture(1)), sprite(frame.fixture(1)), FrameRange(0, 0), 65535, state(frame.fixture(1))), [Ok(_) => true, Err(_) => false])).
evidence := concrete.
```

### REQ-ASE-447 — Frame user data

- **Statement:** A frame's user data is set only by `frame.set_user_data` and is preserved by every other frame command.
- **Priority:** must

#### AC-ASE-447.1 — User data preserved by move and reverse

- **Criterion:** For 300 random frames, a move and a reverse keep user data (`PartialEq`).
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, ase_frame_op_case,
        all(G, id(frame),
            holds(map.has(frames(frame.before(F)), G))
            => holds(user_data(map.get(frames(frame.after_move(F)), G)) == user_data(map.get(frames(frame.before(F)), G))
                     and user_data(map.get(frames(frame.after_reverse(F)), G)) == user_data(map.get(frames(frame.before(F)), G))))).
evidence := sampled(gen.Frame, 300).
```

### REQ-ASE-448 — Frame listing

- **Statement:** `qry:frame.list` reports every frame in index order with its derived index and total duration, without changing state.
- **Priority:** must

#### AC-ASE-448.1 — Total duration equals the sum

- **Criterion:** For 500 random sprites, `total_duration_ms` equals the sum of the durations in the list, and the indices are 0..len-1.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, ase_frame_op_case,
        holds(total_duration_ms(frame.list_of(state(S), sprite(S))) == array.fold(frame_infos(frame.list_of(state(S), sprite(S))), 0, [Acc, E] => Acc + duration_ms(E)))
        & all(J, u32,
            holds(J < array.len(frame_infos(frame.list_of(state(S), sprite(S)))))
            => holds(index(array.at(frame_infos(frame.list_of(state(S), sprite(S))), J)) == J))).
evidence := sampled(gen.SpriteFrameOp, 500).
```

## 5. Tags and frame commands

Tags store frame ids (`types.md` §9). A tag's membership is every frame from its `from` to its `to` in `frame_order`, inclusive. Every rule
below keeps that membership consistent. The table is the summary; §5.1 and §5.2 are the exact rules.

| Command | Effect on a tag |
|---|---|
| `frame.create` | The tag's `from` and `to` are unchanged. A block inserted strictly inside the tag (§5.2) is inside the tag; one inserted at `from` or after `to` is outside it. |
| `frame.delete` | The tag keeps the surviving frames between its old ends; if none survive it is deleted (§5.1). |
| `frame.duplicate` | Tags are not copied. The copies are inside a tag as `frame.create` decides (§5.2). |
| `frame.move` | Refused when exactly one end is inside the block (`err:frame.splits_tag`). A block with both ends outside may land inside the tag (§5.2). |
| `frame.reverse` | Refused when exactly one end is inside the range; swaps the ends when both are inside. |

### 5.1 Deletion rule (total)

Let `F` be `frame_order` before the deletion, `[a, b]` the indices of the tag's `from` and `to` in `F`, and `D` the set of deleted frames. Let
`S = { F[i] : a <= i <= b and F[i] not in D }`, the survivors between the old ends. Then:

- If `S` is empty, the tag is deleted (`cmd:frame.delete` cascades to the tag; the undo restores it).
- Otherwise `from` := the first element of `S` and `to` := the last element of `S`, in the new order.

Examples on frames A B C D E: tag B..C with `{B, C}` deleted: `S` is empty, the tag is deleted. Tag B..D with `{B}` deleted: `S = {C, D}`, the tag
becomes C..D. A one-frame tag over B with B deleted: deleted. `from` precedes `to` after every deletion, so INV-ASE-403 holds.

### 5.2 Insertion boundary rule (total)

A block inserted at insertion index `i` (the index in the list before insertion at which the block goes, as in `frame.create`) lies strictly inside a tag
with ends at indices `a <= b` exactly when `a < i <= b`. Otherwise it lies outside, so an insertion at `a` (before `from`) and at `b + 1` (after `to`) are
outside. Tag membership after the insertion is the frame order between the unchanged ends, so a block strictly inside becomes part of the tag, and no other
block does. The rule applies to `frame.create` and `frame.duplicate` with `i = at_index`, and to `frame.move` with `i = to_index` and `a`, `b` the
tag's indices in the list after the moved block is removed.

The position of a frame is its index in `frame_order`; `frame.index_of` is the number of positions whose prefix of the order does not yet hold the frame, which is the index of its first occurrence. The ends of a tag, a block range and the size of a range are read through it.

```noema frame.order
def frame_range.size :: frame_range -> u32.
frame_range.size(R) := (last(R) - first(R)) + 1.

def frame.prefix_lacks :: array(id(frame)) -> id(frame) -> int -> bool.
frame.prefix_lacks(Order, F, P) := array.count(frame.same(F), array.take(Order, P + 1)) == 0.

def frame.index_of :: array(id(frame)) -> id(frame) -> int.
frame.index_of(Order, F) := array.count(frame.prefix_lacks(Order, F), array.tabulate(array.len(Order), I, I)).

def frame.in_range :: array(id(frame)) -> frame_range -> id(frame) -> bool.
frame.in_range(Order, R, F) := first(R) =< frame.index_of(Order, F) and frame.index_of(Order, F) =< last(R).

def tag.contains :: array(id(frame)) -> tag -> id(frame) -> bool.
tag.contains(Order, T, F) := frame.index_of(Order, from(T)) =< frame.index_of(Order, F) and frame.index_of(Order, F) =< frame.index_of(Order, to(T)).
```

## 6. Duplicated frame ids

Ids of duplicated frames and cels come from the replica counter at apply time (ADR-0152). A duplicate of a
duplicate has different ids from its source.

## 7. Tests

### TEST-ASE-440 — Frame insertion order
- **Verifies:** AC-ASE-440.1, AC-ASE-440.2
- **Method:** 1000 random insertions with a reference list model; 1000 random tag boundary insertions with the §5.2 membership rule.

### TEST-ASE-441 — Continuous cel rule on frame creation
- **Verifies:** AC-ASE-441.1
- **Method:** 500 random sprites with random continuous flags; set equality with the rule.

### TEST-ASE-442 — Frame delete and last frame
- **Verifies:** AC-ASE-442.1, AC-ASE-442.2
- **Method:** Exhaustive over lengths 1..=100 with the last-frame refusal; the worked examples of AC-ASE-442.2 and 500 random deletions against the §5.1 reference.

### TEST-ASE-443 — Frame duplicate content
- **Verifies:** AC-ASE-443.1
- **Method:** 300 sprites, random ranges, pixel equality and id disjointness.

### TEST-ASE-444 — Frame move order
- **Verifies:** AC-ASE-444.1, AC-ASE-444.2
- **Method:** 1000 random moves against the reference list operation; 500 moves with the tag membership reference.

### TEST-ASE-445 — Reverse twice identity
- **Verifies:** AC-ASE-445.1
- **Method:** 500 random ranges, two reversals, equality check.

### TEST-ASE-446 — Duration bounds
- **Verifies:** AC-ASE-446.1
- **Method:** Table test on 0, 1, 65535, 65536.

### TEST-ASE-447 — Frame user data preserved
- **Verifies:** AC-ASE-447.1
- **Method:** 300 random frames through move and reverse.

### TEST-ASE-448 — Frame list totals
- **Verifies:** AC-ASE-448.1
- **Method:** 500 random sprites, sum and index check.

## 8. Types

### type:FrameReceipt

- **Owner:** ASE

```rust
pub struct FrameReceipt {
    pub created: Vector<Id<Frame>>,   // in index order; empty for delete, move, reverse, set_duration
    pub created_cels: u32,            // cels created by the prefer-linked or continuous rule, or by duplication
    pub removed_cels: u32,            // cels removed by delete
    pub playback: Option<PlaybackReceipt>, // set by cmd:frame.play, cmd:frame.stop and cmd:frame.seek (timeline/playback.md §5); None otherwise
}
```

### type:FrameInfo

- **Owner:** ASE

```rust
pub struct FrameInfo {
    pub index: u32,                   // position in frame_order (derived)
    pub id: Id<Frame>,
    pub duration_ms: u32,             // 1..=65535
    pub cel_layers: u32,              // number of layers with a cel at the frame
    pub tags: Vector<Id<Tag>>,        // tags whose membership (§5.1 and §5.2) contains the frame
}
```

## 9. Resource limits

| Quantity | Limit | Error |
|---|---|---|
| Frames per sprite | 65535 (file format WORD) | `err:frame.limit_exceeded` |
| Frames per `frame.create` or `frame.duplicate` | 256 | `err:frame.invalid_count` |
| Cels per sprite | 1,000,000 (`cels.md` §11) | `err:cel.limit_exceeded` |
