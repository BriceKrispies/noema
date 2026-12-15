# Tags: animation ranges, direction, repeat, colour and user data

Owner: PXL (part C). Defines `cmd:tag.*` and `qry:tag.*`, the meaning of a tag's direction and repeat count,
and the rules that keep tags consistent with frame commands. The type `Tag`, `TagName` and `TagDirection` are in
`types.md` §9.

Sources: the pixel editor Tags documentation (`https://www.pixel-editor.org/docs/tags/`): a tag marks an animation inside
a sprite; created from a selected frame range (New Tag, F2); direction Forward, Reverse and Ping-pong. The pixel editor
file format specification gives the direction codes 0 Forward, 1 Reverse, 2 Ping-pong, 3 Ping-pong Reverse and the repeat
WORD with 0 meaning unspecified (`https://github.com/pixel-editor/pixel-editor/blob/main/docs/pxl-file-specs.md`). The documentation
page does not describe ping-pong reverse, repeat, colour or user data; their rules below are decisions (ADR-0463).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.tag_count_max` | `1024` | tags | `REQ-PXL-490` |
| `limit.tag_name_max` | `64` | bytes | `REQ-PXL-491` |
| `limit.user_text_max` | `4096` | bytes | `REQ-PXL-403` |

## 1. Tag identity

- A tag has an id, a name, a frame range (`from`, `to` as frame ids, inclusive in `frame_order`), a direction, a repeat count,
  a colour and user data.
- Names are unique within one sprite (case-sensitive, compared as UTF-8 byte strings after no normalisation).
- Tags may overlap. Tags have no order of their own; queries sort them (§5.1).

## 2. Direction

Let `F = [f_0, ..., f_{n-1}]` be the frames of the tag in `frame_order` from `from` to `to` inclusive, with `n >= 1`.
A **cycle** is the sequence of frames played before the animation repeats:

| Direction | Cycle (frame indices in `F`) | Length |
|---|---|---|
| `Forward` | `0, 1, ..., n-1` | n |
| `Reverse` | `n-1, n-2, ..., 0` | n |
| `PingPong` | `0, 1, ..., n-1, n-2, ..., 1` | `2n - 2` when n >= 2; `1` when n = 1 |
| `PingPongReverse` | `n-1, ..., 1, 0, 1, ..., n-2` | `2n - 2` when n >= 2; `1` when n = 1 |

The ping-pong cycle does not repeat its end frames (`f_0` and `f_{n-1}` appear once per cycle). Decision ADR-0463: this makes
a looping ping-pong animation have no doubled frame at the turns. For `n = 2`, `PingPong` is `0, 1` (length 2), which is the
same as `Forward`; this is correct because a two-frame ping-pong has no interior frame.

## 3. Repeat count

The played sequence of a tag is decided by its repeat count as ADR-0488 states; the table is that of `animation/drivers.md` §5.1 and is not restated here. ADR-0488 supersedes the repeat sentence of ADR-0463.

- `repeat = 0`: the cycle repeats without bound in playback. An export of the tag (sprite sheet or animation output) writes one cycle.
- `repeat = r` with `r >= 1`: playback plays the sequence `S_r` of `drivers.md` §5.1 once, then stops on its last entry (`timeline/playback.md` §3.3).
  For `Forward` and `Reverse` that is the cycle `r` times. For `PingPong` and `PingPongReverse` it is the cycle `floor(r / 2)` times, followed by one
  pass in one direction when `r` is odd: repeat 1 plays one direction only, and repeat 2 plays one direction and then the reverse (the pixel editor
  file specification, `animation/references.md` §3).
- An export of the tag writes exactly the frames that playback plays, so the exported sequence is `S_r`, or one cycle for `repeat = 0`. A file format
  that stores the repeat count (part D) writes the same value `r`.

Playback is defined in `timeline/playback.md`. The repeat count does not change the frames of the tag or the content of any cel.

## 4. Commands

### type:TagCommand — Payload enum of the `tag` namespace

- **Owner:** PXL

One variant per `cmd:tag.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum TagCommand {
    Create { document: Id<Document>, sprite: Id<Sprite>, name: TagName, frames: FrameRange, direction: TagDirection, repeat: u16, colour: Option<Rgba8>, user_data: UserData },
    Delete { document: Id<Document>, sprite: Id<Sprite>, tag: Id<Tag> },
    SetProperties { document: Id<Document>, sprite: Id<Sprite>, tag: Id<Tag>, patch: TagPatch },
}
```

### cmd:tag.create — Create a tag

- **Satisfies:** REQ-PXL-490, REQ-PXL-491
- **Gating:** REQ-PXL-490, REQ-PXL-491, REQ-PXL-494, REQ-PXL-497
- **Effects:** none
- **Limits:** limit.tag_count_max, limit.tag_name_max, limit.user_text_max
- **Generator:** gen.TagCreate
- **Payload:** `TagCreate { document: Id<Document>, sprite: Id<Sprite>, name: TagName, frames: FrameRange, direction: TagDirection, repeat: u16, colour: Option<Rgba8>, user_data: UserData }`. `colour` defaults to opaque black `Rgba8 { r: 0, g: 0, b: 0, a: 255 }` (decision ADR-0463).
- **Result:** `TagReceipt { tag: Id<Tag> }` (type §6).
- **Errors:** err:sprite.not_found, err:tag.name_taken, err:tag.invalid_name, err:frame.invalid_range, err:tag.invalid_property, err:tag.limit_exceeded, err:document.not_found, err:validate.id_exhausted
- **Undo:** Undoable as one entry: removes the tag.
- **Surfaces:** UI: `ui:panel.timeline` "New tag" from a frame selection, `ui:menu.sprite.new_tag` (F2 creates a tag named by `timeline/behaviour.md` §4.1, the first unused name of "Loop", "Loop 2", ..., with direction Forward); MCP `tag_create`; CLI `eidovra tag create`.

**Semantics.** The range is converted to the ids of its frames at the first and last index. The name must be unique. A range whose `last` is not inside the sprite is refused with `err:frame.invalid_range`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-490` |
| 3 | `tag.name_in_use(State, Document, Sprite, Name)` | `err:tag.name_taken` | `REQ-PXL-491`, `AC-PXL-491.1` |
| 4 | `str.byte_len(Name) < 1 or str.byte_len(Name) > limit.tag_name_max` | `err:tag.invalid_name` | `REQ-PXL-491` |
| 5 | `frame.range_last_outside(State, Document, Sprite, Frames) or frame.range_reversed(Frames)` | `err:frame.invalid_range` | `REQ-PXL-490` |
| 6 | `tag.user_text_bytes(UserData) > limit.user_text_max` | `err:tag.invalid_property` | `REQ-PXL-403` |
| 7 | `tag.count(State, Document, Sprite) >= limit.tag_count_max` | `err:tag.limit_exceeded` | `REQ-PXL-490` |
| 8 | `id.exhausted(State, Replica, 1)` | `err:validate.id_exhausted` | `REQ-PXL-401` |
| 9 | `true` | `ok(tag.created_state(State, Replica, Document, Sprite, Name, Frames, Direction, Repeat, Colour, UserData), tag.created_receipt(State, Replica), [])` | `REQ-PXL-490`, `REQ-PXL-491` |

Row 8 is the id check of `sprite.md` section 1: `id.exhausted(State, Replica, N)` holds when the counter of `Replica` plus `N` minus one reaches `limit.id_counter_max`. The new tag takes one id.

`Frames` is the payload's `FrameRange`, inclusive in `frame_order`; `Colour` is the payload's `Option<Rgba8>`, and `tag.created_state` stores opaque black when it is `None` (ADR-0463). Row 5 covers the range whose last index is outside the sprite, which the Semantics paragraph refuses with `err:frame.invalid_range`, and the range whose first index is after its last, which is never stored: both are `err:frame.invalid_range`. The order is the `Errors` order after the document and sprite checks.

```noema gen.TagCreate
def gen.TagCreate :: u64 -> u64 -> id(document) -> id(sprite) -> u64 -> tag_create.
gen.TagCreate(Seed, Case, Document, Sprite, FrameCount) :=
    First is rand.range(seed.derive(Seed, "first"), Case, 0, FrameCount - 1),
    TagCreate(Document, Sprite,
        TagName(str.printable_ascii(seed.derive(Seed, "name"), Case, rand.range(seed.derive(Seed, "name_len"), Case, 1, limit.tag_name_max))),
        FrameRange(First, First + rand.range(seed.derive(Seed, "span"), Case, 0, FrameCount - 1 - First)),
        rand.pick(seed.derive(Seed, "direction"), Case, [Forward(), Reverse(), PingPong(), PingPongReverse()]),
        rand.range(seed.derive(Seed, "repeat"), Case, 0, 65535),
        rand.pick(seed.derive(Seed, "colour"), Case, [None(), Some(Rgba8(0, 0, 0, 255))]),
        UserData(None())).
```

### cmd:tag.delete — Delete a tag

- **Satisfies:** REQ-PXL-492
- **Gating:** REQ-PXL-492, REQ-PXL-497
- **Effects:** none
- **Limits:** none
- **Payload:** `TagDelete { document: Id<Document>, sprite: Id<Sprite>, tag: Id<Tag> }`.
- **Result:** `TagReceipt`.
- **Errors:** err:sprite.not_found, err:tag.not_found, err:document.not_found
- **Undo:** Undoable as one entry: restores the tag with its id, range, direction, repeat, colour and user data.
- **Surfaces:** UI: `ui:menu.sprite.delete_tag`, tag context menu in `ui:panel.timeline`; MCP `tag_delete`; CLI `eidovra tag delete`.

**Semantics.** Deleting a tag never deletes frames or cels.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-492` |
| 3 | `\+ tag.exists(State, Document, Sprite, Tag)` | `err:tag.not_found` | `REQ-PXL-492` |
| 4 | `true` | `ok(tag.removed_state(State, Document, Sprite, Tag), TagReceipt(None()), [])` | `REQ-PXL-492`, `AC-PXL-492.1` |

Deleting a tag changes no frame, layer or cel (Semantics), so the state change is the tag set only.

### cmd:tag.set_properties — Set tag properties

- **Satisfies:** REQ-PXL-493, REQ-PXL-494
- **Gating:** REQ-PXL-490, REQ-PXL-491, REQ-PXL-493, REQ-PXL-494, REQ-PXL-497
- **Effects:** none
- **Limits:** limit.tag_name_max, limit.user_text_max
- **Generator:** gen.TagSetProperties
- **Payload:** `TagSetProperties { document: Id<Document>, sprite: Id<Sprite>, tag: Id<Tag>, patch: TagPatch }` where `TagPatch` has optional `name`, `frames: FrameRange`, `direction`, `repeat`, `colour`, `user_data`.
- **Result:** `TagReceipt`.
- **Errors:** err:sprite.not_found, err:tag.not_found, err:tag.name_taken, err:tag.invalid_name, err:frame.invalid_range, err:tag.invalid_property, err:document.not_found
- **Undo:** Undoable as one entry with the previous values of the patched fields.
- **Surfaces:** UI: `ui:panel.properties` of a tag (the tag properties dialog, opened by a double-click on the tag header in `ui:panel.timeline`, `timeline/behaviour.md` §4.2), `ui:panel.timeline` tag header and its end handles (`ui:control.timeline.tag_handle`, a drag of an end sends `frames` only, `classic-gaps/timeline-marks.md` §3); MCP `tag_set_properties`; CLI `eidovra tag set`.

**Semantics.** Changing `frames` re-computes `from` and `to` from the index range. A range with `from` after `to` is never stored (the payload
range is an inclusive `FrameRange` (REN); the boundary rejects a range whose `last` is outside the sprite with `err:frame.invalid_range`).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-491` |
| 3 | `\+ tag.exists(State, Document, Sprite, Tag)` | `err:tag.not_found` | `REQ-PXL-491` |
| 4 | `tag.patch_name_in_use(State, Document, Sprite, Tag, Patch)` | `err:tag.name_taken` | `REQ-PXL-491`, `AC-PXL-491.1` |
| 5 | `tag.patch_name_invalid(Patch, limit.tag_name_max)` | `err:tag.invalid_name` | `REQ-PXL-491` |
| 6 | `tag.patch_range_invalid(State, Document, Sprite, Patch)` | `err:frame.invalid_range` | `REQ-PXL-490` |
| 7 | `tag.patch_user_text_bytes(Patch) > limit.user_text_max` | `err:tag.invalid_property` | `REQ-PXL-403` |
| 8 | `true` | `ok(tag.patched_state(State, Document, Sprite, Tag, Patch), TagReceipt(Some(Tag)), [])` | `REQ-PXL-493`, `REQ-PXL-494` |

`Patch` is the `TagPatch` of the payload. Row 4 is a name that another tag of the sprite already has; a patch that keeps the tag's own name is not a conflict. Row 6 is the range check of row 5 of `cmd:tag.create` applied to a patched `frames`. Changing `frames` recomputes `from` and `to` from the index range (Semantics). Direction and repeat are stored as given (`REQ-PXL-493`, `REQ-PXL-494`).

```noema gen.TagSetProperties
def gen.TagSetProperties :: u64 -> u64 -> id(document) -> id(sprite) -> id(tag) -> tag_set_properties.
gen.TagSetProperties(Seed, Case, Document, Sprite, Tag) :=
    TagSetProperties(Document, Sprite, Tag,
        TagPatch(Some(TagName(str.printable_ascii(seed.derive(Seed, "name"), Case, rand.range(seed.derive(Seed, "name_len"), Case, 1, limit.tag_name_max)))),
                 None(), None(), None(), None(), None())).
```

### type:TagQuery — Payload enum of the `tag` namespace

- **Owner:** PXL

One variant per `qry:tag.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum TagQuery {
    List { sprite: Id<Sprite> },
    Get { sprite: Id<Sprite>, tag: Id<Tag> },
}
```

### qry:tag.list — List tags

- **Satisfies:** REQ-PXL-495
- **Gating:** REQ-PXL-495
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite> }`.
- **Result:** `Vector<TagInfo>` where `TagInfo { id, name, from_index: u32, to_index: u32, direction, repeat, colour, frame_count: u32, user_data }`, sorted by `from_index`, then `to_index`, then name bytes, then id.
- **Errors:** err:sprite.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite)` | `err:sprite.not_found` | `REQ-PXL-495` |
| 2 | `true` | `ok(tag.sorted_infos(State, Sprite))` | `REQ-PXL-495`, `AC-PXL-495.1` |

`tag.sorted_infos` lists the `TagInfo` values sorted by `from_index`, `to_index`, name bytes and id, as the Result line states. The query changes no state.

### qry:tag.get — Read one tag

- **Satisfies:** REQ-PXL-495
- **Gating:** REQ-PXL-495
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite>, tag: Id<Tag> }`.
- **Result:** `TagInfo`.
- **Errors:** err:sprite.not_found, err:tag.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite)` | `err:sprite.not_found` | `REQ-PXL-495` |
| 2 | `\+ tag.exists_in_sprite(State, Sprite, Tag)` | `err:tag.not_found` | `REQ-PXL-495` |
| 3 | `true` | `ok(tag.info(State, Sprite, Tag))` | `REQ-PXL-495` |

`tag.info(State, Sprite, Tag)` is the `TagInfo` of the tag. The query changes no state.

## 5. Requirements

### REQ-PXL-490 — A tag names a contiguous range of frames

- **Statement:** A tag covers the frames from `from` to `to` inclusive in `frame_order`; the frames it covers are contiguous in the order.
- **Priority:** must

#### AC-PXL-490.1 — Range contiguity and order

- **Criterion:** For 1000 random tags on random sprites, every frame between `from` and `to` in `frame_order` is covered and no other frame is, and `from` precedes or equals `to` (INV-PXL-403).
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl_random_tag_case,
        all(J, u32,
            holds(J < array.len(frame_order(sprite_of(state(T), document(T), sprite(T)))))
            => holds(case(qry:frame.list(sprite(T), state(T)),
                          [ Ok(R) => array.any(tags(array.at(frame_infos(R), J)), X => X == tag(T))
                                     == (frame.index_of(frame_order(sprite_of(state(T), document(T), sprite(T))), from(map.get(tags(sprite_of(state(T), document(T), sprite(T))), tag(T)))) =< J and J =< frame.index_of(frame_order(sprite_of(state(T), document(T), sprite(T))), to(map.get(tags(sprite_of(state(T), document(T), sprite(T))), tag(T)))))
                          , Err(_) => false ])))
        & holds(frame.index_of(frame_order(sprite_of(state(T), document(T), sprite(T))), from(map.get(tags(sprite_of(state(T), document(T), sprite(T))), tag(T)))) =< frame.index_of(frame_order(sprite_of(state(T), document(T), sprite(T))), to(map.get(tags(sprite_of(state(T), document(T), sprite(T))), tag(T)))))).
evidence := sampled(gen.RandomTag, 1000).
```

### REQ-PXL-491 — Tag names are unique

- **Statement:** No two tags of one sprite have the same name.
- **Priority:** must

#### AC-PXL-491.1 — Duplicate names refused

- **Criterion:** Creating or renaming to an existing name returns `err:tag.name_taken` and leaves the state unchanged; checked for 500 random name sets.
- **Verification:** property
- **Class:** exact

```formal
statement := all(N, pxl_tag_name_case,
        (holds(tag.name_in_use(state(N), document(N), sprite(N), name(N))) => holds(cmd:tag.create(document(N), sprite(N), name(N), frames(N), direction(N), repeat(N), colour(N), user_data(N), replica(N), state(N)) == Err("tag.name_taken")))
        & (holds(tag.patch_name_in_use(state(N), document(N), sprite(N), tag(N), patch(N))) => holds(cmd:tag.set_properties(document(N), sprite(N), tag(N), patch(N), state(N)) == Err("tag.name_taken")))).
evidence := sampled(gen.TagNameSet, 500).
```

### REQ-PXL-492 — Tag deletion keeps frames and cels

- **Statement:** Deleting a tag changes no frame, layer or cel.
- **Priority:** must

#### AC-PXL-492.1 — Delete changes only the tag set

- **Criterion:** For 300 random deletions, every frame, layer and cel is equal by `PartialEq` before and after.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, pxl_tag_deletion_case,
        holds(frames(sprite_of(tag.removed_state(state(D), document(D), sprite(D), tag(D)), document(D), sprite(D))) == frames(sprite_of(state(D), document(D), sprite(D))) and layers(sprite_of(tag.removed_state(state(D), document(D), sprite(D), tag(D)), document(D), sprite(D))) == layers(sprite_of(state(D), document(D), sprite(D))) and cels(sprite_of(tag.removed_state(state(D), document(D), sprite(D), tag(D)), document(D), sprite(D))) == cels(sprite_of(state(D), document(D), sprite(D))))).
evidence := sampled(gen.TagDeletion, 300).
```

### REQ-PXL-493 — Direction cycles match §2

- **Statement:** The playback cycle of each direction is the table of §2 for every n.
- **Priority:** must

#### AC-PXL-493.1 — Cycle table for every length

- **Criterion:** For n in 1..=1000 and each direction, the cycle computed by the reference function equals the table row, zero tolerance; for n = 2, PingPong and Forward produce the same cycle.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(D, tag_direction,
        all(N, u16,
            holds(1 =< N and N =< 1000)
            => holds(anim.tag_cycle(D, N) == case(D,
                      [ Forward() => array.tabulate(N, I, I)
                      , Reverse() => array.tabulate(N, I, N - 1 - I)
                      , PingPong() => ( N == 1 -> [0] ; array.tabulate(2 * N - 2, I, ( I < N -> I ; 2 * N - 2 - I )) )
                      , PingPongReverse() => ( N == 1 -> [0] ; array.tabulate(2 * N - 2, I, ( I < N -> N - 1 - I ; I - N + 1 )) ) ]))))
    & holds(anim.tag_cycle(PingPong(), 2) == anim.tag_cycle(Forward(), 2)).
evidence := [exhaustive, concrete].
```

### REQ-PXL-494 — Repeat count is stored and bounded

- **Statement:** `repeat` is a `u16`; 0 means unbounded in playback and one cycle in export (§3).
- **Priority:** must

#### AC-PXL-494.1 — Repeat round trip

- **Criterion:** Values 0, 1, 65535 are stored and read back unchanged; repeat 65536 cannot be expressed in the payload type and is rejected by the decoder with `err:tag.invalid_property`.
- **Verification:** unit
- **Class:** exact
```formal
statement := holds(array.all([0, 1, 65535], R => tag.listed_repeat(pxl.tag_fixture(), R) == R)
                   and tag.decode_payload("tag.create", tag.json_with_repeat(65536)) == Err("tag.invalid_property")
                   and tag.decode_payload("tag.set_properties", tag.json_with_repeat(65536)) == Err("tag.invalid_property")).
evidence := concrete.
```

#### AC-PXL-494.2 — Export length equals the played sequence

- **Criterion:** For 300 random tags, the exported frame sequence of the tag equals the playback sequence of `timeline/playback.md` §3.1 for the tag with `once` false
  (one cycle `C` entries for repeat 0; the sequence `S_r` of `animation/drivers.md` §5.1 for repeat `r >= 1`), entry by entry, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl_random_tag_case,
        holds(tag.export_sequence(state(T), sprite(T), tag(T)) == playback.sequence(state(T), sprite(T), Tag(tag(T)), false))).
evidence := sampled(gen.RandomTag, 300).
```

### REQ-PXL-495 — Tag listing order

- **Statement:** `qry:tag.list` sorts by from index, to index, name bytes and id.
- **Priority:** must

#### AC-PXL-495.1 — Sorted listing

- **Criterion:** For 500 random sprites, the listing is sorted by the four keys in order and its length equals the number of tags, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_sprite_case,
        all(J, u32,
            holds(J + 1 < array.len(tag.sorted_infos(state(S), sprite(S))))
            => holds(tag.list_key_le(array.at(tag.sorted_infos(state(S), sprite(S)), J), array.at(tag.sorted_infos(state(S), sprite(S)), J + 1))))
        & holds(array.len(tag.sorted_infos(state(S), sprite(S))) == map.size(tags(sprite_of(state(S), document(S), sprite(S)))))).
evidence := sampled(gen.Sprite, 500).
```

## 6. Types

### type:TagReceipt

- **Owner:** PXL

```rust
pub struct TagReceipt { pub tag: Option<Id<Tag>> }   // None for delete
```

### type:TagPatch

- **Owner:** PXL

```rust
pub struct TagPatch {
    pub name: Option<TagName>,
    pub frames: Option<FrameRange>,   // REN type, inclusive (rendering/camera.md §1), over frame_order
    pub direction: Option<TagDirection>,
    pub repeat: Option<u16>,
    pub colour: Option<Rgba8>,        // RAS type
    pub user_data: Option<UserData>,
}
```

## 7. Tests

### TEST-PXL-490 — Tag ranges
- **Verifies:** AC-PXL-490.1
- **Method:** 1000 random tags over random frame orders, coverage check.

### TEST-PXL-491 — Tag name uniqueness
- **Verifies:** AC-PXL-491.1
- **Method:** 500 random name sets with create and rename.

### TEST-PXL-492 — Tag delete isolation
- **Verifies:** AC-PXL-492.1
- **Method:** 300 deletions with equality checks on frames, layers and cels.

### TEST-PXL-493 — Direction cycles
- **Verifies:** AC-PXL-493.1
- **Method:** Exhaustive over n in 1..=1000 against the reference cycle function written from the §2 table.

### TEST-PXL-494 — Repeat bounds
- **Verifies:** AC-PXL-494.1, AC-PXL-494.2
- **Method:** Unit tests at 0, 1, 65535 and the decoder test for 65536; 300 random tags compared with the export and playback sequences.

### TEST-PXL-495 — Tag listing order
- **Verifies:** AC-PXL-495.1
- **Method:** 500 random sprites with a sorted-order check.

## 8. Tag and frame command interaction

The table of `frames.md` §5 applies: create, delete, duplicate, move, reverse. A tag that has no surviving frame after `frame.delete` is deleted by
the delete command's cascade, not kept empty (`frames.md` §5.1, `types.md` §15).

## 9. Limits

| Quantity | Limit | Error |
|---|---|---|
| Tags per sprite | 1024 | `err:tag.limit_exceeded` |
| Tag name | 1..=64 bytes UTF-8 | `err:tag.invalid_name` |
| User data text | 4096 bytes (`types.md` §10) | `err:tag.invalid_property` |
