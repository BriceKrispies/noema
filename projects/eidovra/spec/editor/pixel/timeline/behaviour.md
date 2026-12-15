# Timeline behaviour: selection, drag to move or copy, shortcuts and tags

Owner: PXL (part C) for the data rules and command mapping. The layout of the timeline panel, its scroll, its
colours and its pointer handling belong to UI (`ui:panel.timeline`); this file states what each interaction does
to the document, and which command carries it. A timeline interaction never has its own command namespace.

Sources: the pixel editor Timeline page (`https://www.pixel-editor.org/docs/timeline/`): show or hide with View > Timeline or
Tab; appears automatically on new frames and layers; New Layer Shift+N; New Frame Alt+N; Configure Timeline; copy and
paste of layers, frames and cels. Drag-to-move, drag-to-copy, loop sections and focus tags are on linked pages not
readable on 2026-12-07; the rules below are decisions where the documentation is silent, and are marked.

## 1. Selection

Selection is UI state (`selection.*` is UI's, `contracts.md` §9.1). The timeline selection is a set of layer ids and a
set of frame ids plus cel crossings. It is not undoable and not stored in the sprite. Part C fixes three rules:

1. A **frame range selection** is a contiguous `FrameRange` in `frame_order`; commands that take a range use it.
2. A **cel selection** is a set of `CellRef` values; cel commands use it.
3. Selecting a frame or layer never changes the document (`qry:` reads only).

## 2. Interactions and their commands

| Interaction (UI) | Document effect | Command | Undo |
|---|---|---|---|
| Alt+N, New Frame button | Insert one frame after the selection | `cmd:frame.create` (at the index after the last selected frame) | one entry |
| Shift+N, New Layer button | Insert a transparent layer above the selected layer | `cmd:layer.create` | one entry |
| Delete with cels selected | Remove the selected cels | `cmd:cel.delete` | one entry |
| Delete with frames selected | Remove the selected frames | `cmd:frame.delete` | one entry |
| Delete with layers selected | Remove the selected layers and their subtrees | `cmd:layer.delete` | one entry |
| Double-click an empty cell on an image layer | Create an empty image cel of the sprite size | `cmd:cel.create` with `Empty { size: sprite size }` | one entry |
| Double-click an empty cell on a tilemap layer | Create a tilemap cel of the sprite's size in tiles of the layer's tileset | `cmd:tilemap.create` with `width = ceil(sprite width / tile width)`, `height = ceil(sprite height / tile height)` | one entry |
| Drag frame headers | Move a block of frames | `cmd:frame.move` | one entry |
| Ctrl-drag frame headers (decision ADR-0462) | Copy a block of frames to the drop index | `cmd:frame.duplicate` | one entry |
| Drag a cell | Move the cel to another crossing | `cmd:cel.move` with `Move` | one entry |
| Ctrl-drag a cell (decision ADR-0462) | Copy the cel | `cmd:cel.move` with `Copy` | one entry |
| Drag a layer | Move the layer or group | `cmd:layer.move` | one entry |
| Eye icon of a layer | Toggle visibility | `cmd:layer.set_properties` with `visible` | one entry |
| Lock icon of a layer | Toggle lock | `cmd:layer.set_properties` with `locked` | one entry |
| Frame duration field | Set duration of the selected frames | `cmd:frame.set_duration` | one entry |
| F2 with a frame range selected | Create a tag over the range, named by §4.1 (the first unused name of `Loop`, `Loop 2`, `Loop 3`, ...), direction Forward, repeat 0 | `cmd:tag.create` | one entry |
| Double-click the tag header | Opens the tag properties dialog (UI only, `timeline/behaviour.md` §4.2; no keyboard chord) | none | none |
| Delete with a slice selected | Remove the slice and all its keys | `cmd:slice.delete` | one entry |
| Copy with slices selected (`Mod+C`, context `Timeline:slice`) | Copy the keys resolved at the current frame into the slice clipboard (`classic-gaps/slice-ops.md`) | `cmd:slice.copy` | none |
| Paste with a slice clipboard (`Mod+V`, context `Timeline:slice`) | Create one slice per copied slice, with one key at the current frame | `cmd:slice.paste` | one entry |
| Duplicate slices (menu) | Copy each selected slice with all its keys | `cmd:slice.duplicate` | one entry |
| Drag the selected slices with the slice tool | Move the keys at the current frame, and the cel pixels under them when Transform is on | `cmd:slice.move` | one entry |
| Drag an end of a tag in the tag band (`ui:control.timeline.tag_handle`) | Resize the tag at the dragged end; one command on release (`classic-gaps/timeline-marks.md` §3) | `cmd:tag.set_properties` with `frames` only | one entry |
| Click the layer mode indicator (`ui:control.timeline.layer_mode`) | Cycle Normal, Continuous, Linked (`classic-gaps/timeline-marks.md` §2) | `cmd:layer.set_properties` | one entry |
| Escape with the timeline focused | Stop playback (default chord of `shortcuts/index.md` §5, context `Timeline`) | `cmd:frame.stop` | none |
| Play, Stop, click a frame number | Playback and seek | `cmd:frame.play`, `cmd:frame.stop`, `cmd:frame.seek` | none |
| F3, onion icon | Onion skin on and off | `cmd:onion.set` | none |

Every undoable row is one history entry (contracts §4, `PER`). A command whose result leaves the document equal to its previous state (a drag onto
its own position, a `tilemap.set_cells` that writes the cells already there, a `guide.move` onto its own position) is a no-op and records no entry
(the history rule of `architecture/`, listed in `structure/_interfaces.md` Consumes). The rule is the same for every command of part C.

### 2.1 Dropping a block onto itself or into a tag split

- A frame move whose destination is inside the block is a no-op (no entry).
- A frame move or reverse that splits a tag is refused: `err:frame.splits_tag` (`structure/frames.md` §5). The UI shows the error and leaves the selection.

### 2.2 Copy of frames keeps tags out

Ctrl-drag of frames copies frames and their cels; tags are not copied (`structure/frames.md` §3, `cmd:frame.duplicate`).

## 3. Drag rules (decisions)

- A cel drag over an occupied crossing is refused with `err:cel.exists` (no implicit replace). The UI may offer the replace through `cmd:cel.link` with `replace`
  only from its own menu, not from the drag.
- A layer drag onto a group's child list places the layer above the group's first child in that list. Placement is `LayerPlacement`
  (`structure/layers.md` §9).
- A drag that would move a group into its own subtree is refused with `err:layer.cycle`.

## 4. Tags and loop sections

### 4.1 Name of a tag created by F2

F2 over a frame range creates a tag named by the first of the candidates `Loop`, `Loop 2`, `Loop 3`, ... that no tag of the sprite has (decision of
this file; tag names are unique, `structure/tags.md` §1). Two F2 commands over two ranges therefore give two tags with unique names. Opening the
properties of an existing tag is the UI's own action and changes nothing (§4.2).

### 4.2 Tag properties by pointer

The tag properties dialog (`cmd:tag.set_properties`) opens by a double-click on the tag header in `ui:panel.timeline` and from the tag context
menu. It has no keyboard chord: F2 is bound to `cmd:tag.create` only, so one chord names one command (`shortcuts/index.md` §5). Opening the dialog
changes no document data and records no history entry.

- **Loop section** (decision ADR-0466): a tag used as the playback scope (`PlaybackScope::Tag`) is a loop section. Playing a section plays its
  played sequence of `timeline/playback.md` §3.1 (its cycle, or the repeat sequence of `structure/tags.md` §3). The section is chosen in the UI; it changes no document data.
- **Focus tag** (decision ADR-0466): the active tag of the timeline, used by onion skin with `OnionLoopScope::ActiveTag` (`timeline/onion-skin.md` §2).
  Focus is session state.
- **Play once**: the `once` flag of `cmd:frame.play` (`timeline/playback.md` §3.3).

## 5. Requirements

### REQ-PXL-550 — Selection is never document state

- **Statement:** Selecting frames, layers or cels changes no document value and adds no history entry.
- **Priority:** must

#### AC-PXL-550.1 — Selection changes no document

- **Criterion:** For 300 random selections, the sprite value and the history length are equal before and after, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_selection_case,
        holds(sprite_of(timeline.select(state(S), selection(S)), document(S), sprite(S)) == sprite_of(state(S), document(S), sprite(S))
              and pxl.history_length(timeline.select(state(S), selection(S)), document(S)) == pxl.history_length(state(S), document(S)))).
evidence := sampled(gen.SelectionCase, 300).
```

### REQ-PXL-551 — Drag and drop map to the commands of §2

- **Statement:** Every drag or key interaction of §2 issues exactly the command named in its row, with the selection as its arguments.
- **Priority:** must

#### AC-PXL-551.1 — Command mapping

- **Criterion:** For each row of §2, a scripted interaction in the UI test harness produces the named command with the expected payload and one history entry (or none), zero tolerance.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("timeline-interaction-rows", 21), panel("ui:panel.timeline")].
do := [key("Alt+N"), key("Shift+N"), key("Delete"), key("Delete"), key("Delete"), double_click(empty_cell(image_layer)), double_click(empty_cell(tilemap_layer)),
       drag(frame_headers), ctrl_drag(frame_headers), drag(cell), ctrl_drag(cell), drag(layer), click(eye_icon), click(lock_icon), type(frame_duration_field),
       key("F2"), double_click(tag_header), key("Delete"), key("Escape"), click(play), key("F3")].
expect := [issued(row(1), "cmd:frame.create", entries(1)), issued(row(2), "cmd:layer.create", entries(1)), issued(row(3), "cmd:cel.delete", entries(1)),
           issued(row(4), "cmd:frame.delete", entries(1)), issued(row(5), "cmd:layer.delete", entries(1)), issued(row(6), "cmd:cel.create", entries(1)),
           issued(row(7), "cmd:tilemap.create", entries(1)), issued(row(8), "cmd:frame.move", entries(1)), issued(row(9), "cmd:frame.duplicate", entries(1)),
           issued(row(10), "cmd:cel.move", entries(1)), issued(row(11), "cmd:cel.move", entries(1)), issued(row(12), "cmd:layer.move", entries(1)),
           issued(row(13), "cmd:layer.set_properties", entries(1)), issued(row(14), "cmd:layer.set_properties", entries(1)),
           issued(row(15), "cmd:frame.set_duration", entries(1)), issued(row(16), "cmd:tag.create", entries(1)), issued(row(17), "none", entries(0)),
           issued(row(18), "cmd:slice.delete", entries(1)), issued(row(19), "cmd:frame.stop", entries(0)),
           issued(row(20), "cmd:frame.play", entries(0)), issued(row(21), "cmd:onion.set", entries(0)),
           payload(row(1), frame_index == last_selected_frame_index + 1), payload(row(6), content == Empty(sprite_size)),
           payload(row(7), width == (sprite_width + tile_width - 1) / tile_width and height == (sprite_height + tile_height - 1) / tile_height),
           payload(row(10), mode == Move()), payload(row(11), mode == Copy()), payload(row(13), patch_field == visible), payload(row(14), patch_field == locked),
           payload(row(16), name == first_unused_loop_name and direction == Forward() and repeat == 0)].
```

### REQ-PXL-552 — Refused drops leave the document unchanged

- **Statement:** A drop refused by a command error leaves the document and history unchanged and shows the error code.
- **Priority:** must

#### AC-PXL-552.1 — Refusal is a no-op

- **Criterion:** For 200 random refused drops (tag split, cycle, occupied crossing), the document and history are equal before and after, zero tolerance.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(200, refused_drops(tag_split, cycle, occupied_crossing))].
do := [drop_refused_item()].
expect := [document_after == document_before, history_length_after == history_length_before].
```

### REQ-PXL-553 — Loop sections play their cycle

- **Statement:** Playing a tag scope plays the played sequence of `timeline/playback.md` §3.1 for the tag's repeat count and the `once` flag.
- **Priority:** must

#### AC-PXL-553.1 — Section playback equals the played sequence

- **Criterion:** For 300 random tags, the frames played for `once = true` equal one cycle of `tags.md` §2, and the frames played with `once = false` equal the sequence
  of `timeline/playback.md` §3.1 (the cycle for repeat 0, `drivers.md` §5.1 otherwise), zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl_tag_playback_case,
        holds(array.all([tag_of(state(T), document(T), sprite(T), tag(T))],
                        G => array.all([tag.frames(state(T), document(T), sprite(T), tag(T))],
                                       Fs => playback.sequence(state(T), sprite(T), Tag(tag(T)), true)
                                               == array.map(anim.tag_cycle(direction(G), array.len(Fs)), I => array.get(Fs, I))
                                             and playback.sequence(state(T), sprite(T), Tag(tag(T)), false)
                                               == ( repeat(G) == 0
                                                    -> array.map(anim.tag_cycle(direction(G), array.len(Fs)), I => array.get(Fs, I))
                                                    ; anim.tag_sequence(direction(G), repeat(G), Fs) ))))).
evidence := sampled(gen.TagPlaybackCase, 300).
```

### REQ-PXL-554 — F2 names are unique

- **Statement:** A tag created by the F2 interaction has a name no other tag of the sprite has, and the interaction never fails on a name clash.
- **Priority:** must

#### AC-PXL-554.1 — F2 over two ranges

- **Criterion:** For 300 random sprites with 0 to 20 existing tags, the F2 interaction creates a tag named by §4.1 with a name that is not used, and two
  successive F2 interactions over different ranges give two tags with different names, both as in §4.1 (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_f2_case,
        holds(array.all([timeline.f2_created_name(state(S), document(S), sprite(S), range_a(S))],
                        N => N == timeline.first_unused_loop_name(tag.names(state(S), document(S), sprite(S)))
                             and (\+ array.any(tag.names(state(S), document(S), sprite(S)), M => M == N)))
              and array.all([timeline.after_f2(state(S), document(S), sprite(S), range_a(S))],
                            S2 => timeline.f2_created_name(S2, document(S), sprite(S), range_b(S))
                                    == timeline.first_unused_loop_name(tag.names(S2, document(S), sprite(S)))
                                  and timeline.f2_created_name(S2, document(S), sprite(S), range_b(S))
                                    \== timeline.f2_created_name(state(S), document(S), sprite(S), range_a(S))))).
evidence := sampled(gen.F2Case, 300).
```

## 6. Tests

### TEST-PXL-550 — Selection purity
- **Verifies:** AC-PXL-550.1
- **Method:** 300 random selections with equality checks.

### TEST-PXL-551 — Interaction mapping
- **Verifies:** AC-PXL-551.1
- **Method:** Scripted UI harness run of every row of §2.

### TEST-PXL-552 — Refused drops
- **Verifies:** AC-PXL-552.1
- **Method:** 200 random refused drops with equality checks.

### TEST-PXL-553 — Section playback
- **Verifies:** AC-PXL-553.1
- **Method:** 300 random tags against the cycle reference.

### TEST-PXL-554 — F2 unique names
- **Verifies:** AC-PXL-554.1
- **Method:** 300 random sprites with existing tags; two F2 interactions over different ranges.

## 7. Generated cases of the criteria

The records the generators of the criteria of this file produce; each is one generated case, drawn by the `gen.*` named in the criterion.

### type:PxlTagPlaybackCase

- **Owner:** PXL

```rust
/// A tag of a sprite (AC-PXL-553.1).
pub struct PxlTagPlaybackCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub tag: Id<Tag>,
}
```

### type:PxlF2Case

- **Owner:** PXL

```rust
/// Two frame ranges named in turn by F2 (AC-PXL-554.1).
pub struct PxlF2Case {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub range_a: (Id<Frame>, Id<Frame>),
    pub range_b: (Id<Frame>, Id<Frame>),
}
```
