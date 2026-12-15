# Parity gaps: Solo Layer, New Empty Frame, Constant Frame Rate, tag groups, files dropped on the timeline

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-933 to REQ-PXL-937 and TEST-PXL-933 to TEST-PXL-937. Decisions: ADR-1215.
The commands are in the `layer`, `frame` and `sprite` namespaces (contracts §9.1), whose owner is PXL; the layer tree, frames, tags and transfer rules they use are in `structure/layers.md`, `structure/frames.md`, `structure/tags.md` and `classic-gaps/transfer-profile.md`.

Sources, fetched 2026-12-12. The release notes (https://www.pixel-editor.org/release-notes/) say that v1.3.16 added a Solo Layer command that can be bound to a key, that v1.3.18 separates timeline tags into groups, and that v1.3.11-beta1 added dropping files on the timeline to import them as layers, frames or cels (fixed in v1.3.12-beta1 and v1.3.14).
The issue behind Solo Layer (https://github.com/pixel-editor/pixel-editor/issues/5291) says that it is the keyboard form of Alt+click on a layer's eye icon, that it works on several selected layers, and that no menu item or chord was planned. The page https://www.pixel-editor.org/docs/focus-tag/ describes a tag band as a timeline row in which several tags are grouped.
The menu definition of the application (https://github.com/pixel-editor/pixel-editor/blob/main/data/gui.xml) gives New Frame its four contents, with New Empty Frame on Alt+B, and gives the entry Frame > Constant Frame Rate, which is Frame Properties applied to all frames; the source `doc_api.cpp` shows that an empty frame holds no cel in any layer.
The pull request https://github.com/pixel-editor/pixel-editor/pull/4636 describes the drop zones of the timeline (its wording on which zone does what is not consistent, and it is the author's plan, not the merged code). The Layers, Animation and Timeline pages (https://www.pixel-editor.org/docs/layers/, https://www.pixel-editor.org/docs/animation/, https://www.pixel-editor.org/docs/timeline/) are silent on all five features. Where the sources are silent the behaviour below is an Eidovra decision (ADR-1215).

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-933 | Solo Layer: show only the selected layers, and show every layer again on the second call |
| Requirement | REQ-PXL-934 | New Empty Frame: frames with no cel in any layer |
| Requirement | REQ-PXL-935 | Constant Frame Rate: one duration for every frame |
| Requirement | REQ-PXL-936 | Tag groups: a derived grouping and row assignment of overlapping tags |
| Requirement | REQ-PXL-937 | Files dropped on the timeline become layers, frames or a cel |
| Command | cmd:layer.solo | Show only the given layers |
| Command | cmd:frame.create_empty | Insert frames that hold no cel |
| Command | cmd:sprite.import_drop | Import dropped files into a sprite at a timeline drop zone |
| Query | qry:tag.groups | Read the tag groups and rows of a sprite |
| Type | type:SoloReceipt | Result of Solo Layer |
| Type | type:TagGroup | One tag group |
| Type | type:DropZone | The place of a drop on the timeline |
| Error | err:layer.solo_selection_invalid | `cmd:layer.solo` with no layer, a repeated layer or more than 256 layers |
| Error | err:sprite.drop_files_invalid | `cmd:sprite.import_drop` with no file or more than 16 files |

## 2. Solo Layer (REQ-PXL-933)

### type:SoloReceipt

- **Owner:** PXL

```rust
pub struct SoloReceipt { pub shown: Vec<Id<Layer>>, pub hidden: Vec<Id<Layer>>, pub restored: bool }
```

### cmd:layer.solo — Show only the given layers

- **Satisfies:** REQ-PXL-933
- **Gating:** REQ-PXL-497, REQ-PXL-933
- **Effects:** none
- **Limits:** none
- **Payload:** `LayerSolo { document: Id<Document>, sprite: Id<Sprite>, layers: Vec<Id<Layer>> }`. `layers` is the selected layers: 1 to 256 distinct layers of the sprite.
- **Result:** `SoloReceipt { shown: Vec<Id<Layer>>, hidden: Vec<Id<Layer>>, restored: bool }`. `shown` and `hidden` are the layers whose `visible` flag the command changed to true and to false, each in the preorder of `structure/layers.md` §1. `restored` is true when the command took the second branch of the Semantics paragraph.
- **Errors:** err:document.not_found, err:sprite.not_found, err:layer.not_found, err:layer.solo_selection_invalid
- **Undo:** Undoable as one history entry labelled "Solo layer" (decision ADR-1215: the pixel editor's own command is reported not to be undoable, and Eidovra's visibility is document state, which `cmd:layer.set_properties` makes undoable). Undo restores every changed `visible` flag.
- **Surfaces:** UI: `ui:menu.layer.solo` and the eye icon of a layer header with Alt held (the gesture of the pixel editor page, one `cmd:layer.solo` with that layer, or with the whole layer selection when the layer is part of it); no default chord (the sources name none); MCP tool `layer_solo`; CLI `eidovra layer solo`.

**Decision predicates of §2.** `layer.solo_selection_bad(Layers)` holds when `Layers` is empty, has a repeated entry, or has more than 256 entries. `layer.solo_keep(State, Document, Sprite, Layers)` is the set of layers that stay visible: each layer of `Layers`, each ancestor group of such a layer, and each descendant of such a layer that is a group. `layer.solo_holds(State, Document, Sprite, Layers)` holds when every layer of the keep set that is in `Layers` or is an ancestor of one is visible and every other layer of the sprite that is not in the keep set is hidden (the solo state).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-497` |
| 3 | `layer.solo_selection_bad(Layers)` | `err:layer.solo_selection_invalid` | `REQ-PXL-933` |
| 4 | `layer.solo_missing(State, Document, Sprite, Layers)` | `err:layer.not_found` | `REQ-PXL-933` |
| 5 | `true` | `ok(layer.solo_state(State, Document, Sprite, Layers), layer.solo_receipt(State, Document, Sprite, Layers), [])` | `REQ-PXL-933` |

The rows follow the `Errors` line with `err:document.not_found` first. `layer.solo_missing` holds when a layer of `Layers` is not in the sprite.

**Semantics.** the pixel editor's pages do not say how the second use works; the rule is an Eidovra decision (ADR-1215).

1. When `layer.solo_holds` is false, the command sets `visible` true on every layer of `Layers` and on each of their ancestor groups, sets `visible` false on every layer that is not in the keep set, and leaves the descendants of a selected group as they are. `restored` is false.
2. When `layer.solo_holds` is true, the command sets `visible` true on every layer of the sprite. `restored` is true.
3. A locked layer, a reference layer, a derived layer and the background layer change their `visible` flag like any other: `visible` is allowed on a locked layer (`structure/layers.md` §2, `cmd:layer.set_properties`). Nothing but `visible` changes.
4. A layer that is already in its target state is not in `shown` or `hidden`.

## 3. New Empty Frame (REQ-PXL-934)

In pixel editor the New Frame entry (Alt+N) copies the current frame's cels and New Empty Frame (Alt+B) adds a frame with no cel in any layer; the audit asked for "an empty frame with a background fill". The page of the Layers documentation does not describe a fill for new frames and the source adds no cel, so no fill is specified (ADR-1215): the background layer needs no cel to look opaque, because every flatten composites a missing or transparent background pixel as `Layer.background_colour` (REQ-PXL-423).
Eidovra's `cmd:frame.create` creates the cels that the prefer-linked and continuous rules of `structure/cels.md` §4 give, and `cmd:frame.duplicate` copies cels, so New Empty Frame is the command that creates none.

### cmd:frame.create_empty — Insert frames that hold no cel

- **Satisfies:** REQ-PXL-934
- **Gating:** REQ-PXL-401, REQ-PXL-404, REQ-PXL-416, REQ-PXL-497, REQ-PXL-934
- **Effects:** none
- **Limits:** limit.frame_count_max, limit.frame_insert_count_max, limit.frame_duration_max, limit.id_counter_max
- **Payload:** `FrameCreateEmpty { document: Id<Document>, sprite: Id<Sprite>, at_index: u32, count: u16, duration_ms: Option<u32> }`. The fields have the meaning and range of `FrameCreate` (`structure/frames.md` §3).
- **Result:** `FrameReceipt { created: Vector<Id<Frame>>, created_cels: u32 }` with `created_cels` 0.
- **Errors:** err:document.not_found, err:sprite.not_found, err:frame.invalid_index, err:frame.invalid_duration, err:frame.limit_exceeded, err:frame.invalid_count, err:validate.id_exhausted
- **Undo:** Undoable as one entry. Undo removes the created frames.
- **Surfaces:** UI: `ui:menu.sprite.new_empty_frame` (Alt+B), the "New empty frame" entry of the timeline's new-frame menu; MCP `frame_create_empty`; CLI `eidovra frame create-empty`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `AtIndex > frame.count(State, Document, Sprite)` | `err:frame.invalid_index` | `REQ-PXL-934` |
| 4 | `frame.duration_out(DurationMs, limit.frame_duration_max)` | `err:frame.invalid_duration` | `REQ-PXL-446` |
| 5 | `frame.count(State, Document, Sprite) + Count > limit.frame_count_max` | `err:frame.limit_exceeded` | `REQ-PXL-404` |
| 6 | `Count < 1 or Count > limit.frame_insert_count_max` | `err:frame.invalid_count` | `REQ-PXL-404` |
| 7 | `frame.create_ids_exhausted(State, Replica, Document, Sprite, AtIndex, Count, limit.id_counter_max)` | `err:validate.id_exhausted` | `REQ-PXL-401` |
| 8 | `true` | `ok(frame.created_empty_state(State, Replica, Document, Sprite, AtIndex, Count, DurationMs), FrameReceipt(frame.created_ids(State, Replica, Document, Sprite, AtIndex, Count), 0, 0, None()), [])` | `REQ-PXL-934` |

The rows are those of `cmd:frame.create` without the two cel rows, because no cel is created (rows 7 and 8 of that table). `frame.created_empty_state` is the state of `frame.created_state` of `structure/frames.md` §3 with no cel creation: the frames, their ids, their durations and the tag rule of `structure/frames.md` §5.2 are the same.

**Semantics.** New frames are inserted before the frame at `at_index`, or at the end when `at_index == len`, with duration `duration_ms` (default 100). No cel is created in any layer, whatever the prefer-linked and continuous flags of the layers, and frames inserted strictly inside a tag's range are inside the tag (`structure/frames.md` §5.2).

## 4. Constant Frame Rate (REQ-PXL-935)

the pixel editor's Frame > Constant Frame Rate is Frame Properties run on all frames: one duration for every frame. Eidovra has the command already, `cmd:frame.set_duration` with the range of every frame, so no second command is added.
The menu row `ui:menu.sprite.constant_frame_rate` (label "Constant frame rate…") opens the parameter form of `cmd:frame.set_duration` with `frames` fixed to the range from the first frame to the last frame (`FrameRange { first: first frame, last: last frame }`) and the field Duration (1 to 65535 ms, default the duration of the active frame); it has no default chord. The duration of a sprite with a constant frame rate of `d` ms is `d` times the frame count.
The command does not change tags, cels or any other frame property, and one history entry covers every frame.

## 5. Tag groups (REQ-PXL-936)

The release notes say only that tags are now separated into groups in the timeline, and the docs page on focus-tag calls a timeline row in which several tags are grouped a tag band. No source says whether a group is stored, how a tag joins one, or what the separation looks like. Eidovra decision (ADR-1215), taken as the choice that keeps the stored state and every file format unchanged: a tag group is a derived presentation, computed from the tag ranges and stored nowhere.
This is a rule decided by the owner on 2026-12-12 (as recommended): groups are derived and nothing is stored. `Tag` has no group field, no list of named groups is saved, no display order of rows is saved, and a user cannot name groups or assign a tag to one; the `.pixel-editor` tag chunk and user data are unchanged. A group is recomputed from the tag ranges every time it is needed, so two states with the same tags have the same groups.

### type:TagGroup

- **Owner:** PXL

```rust
pub struct TagGroup {
    pub index: u32,                // 0, 1, 2 ... in order of first frame
    pub first_index: u32,          // frame index of the earliest frame of any tag of the group
    pub last_index: u32,           // frame index of the latest frame of any tag of the group
    pub rows: Vec<Vec<Id<Tag>>>,   // row 0 is the top row; the tags of a row are in order of from_index and never share a frame
}
```

### qry:tag.groups — Read the tag groups and rows of a sprite

- **Satisfies:** REQ-PXL-936
- **Gating:** REQ-PXL-936
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite> }`.
- **Result:** `Vec<TagGroup>` in order of `first_index`.
- **Errors:** err:sprite.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite)` | `err:sprite.not_found` | `REQ-PXL-936` |
| 2 | `true` | `ok(tag.groups(State, Sprite))` | `REQ-PXL-936` |

**Rules.** Let the tags be ordered as `qry:tag.list` orders them (`from_index`, `to_index`, name bytes, id).

1. Two tags are connected when their frame ranges share at least one frame. A group is a connected component of that relation: the tags of a group form one chain of overlaps, and no tag of one group shares a frame with a tag of another. A tag that overlaps nothing is a group of one tag.
2. The rows of a group are assigned in the tag order: a tag goes to the first row whose last tag ends before the frame at which the tag starts, and opens a new row when there is none. A group therefore has as many rows as its largest set of tags that share one frame.
3. The groups are in order of `first_index`, then of the tag order of their first tag.
4. The query changes no state, and `cmd:tag.create`, `cmd:tag.delete`, `cmd:tag.set_properties` and every frame command change the groups only through the tag ranges. No history entry, file field or project field holds a group.

The timeline draws the groups as the tag band of `frontend/panels/animation-timeline.md` (REQ-UI-403): each row is one row of the band, the groups are separated by a gap of one frame column where two groups meet, and the band is as high as its largest number of rows; the pixel metrics are a decision of the UI owner. Focusing a group (a double-click on its row), which hides the other tags and limits playback to the group's tags, is not specified here (the focus-tag decision of ADR-0466 stays one active tag).

## 6. Files dropped on the timeline (REQ-PXL-937)

### type:DropZone

- **Owner:** PXL

```rust
/// The three results of a drop. The zone names the result and not the place of the pointer, because the sources describe the places inconsistently; the UI maps its drop rectangles to a zone (§6 rule 1).
pub enum DropZone {
    AsLayers { above_layer: Option<Id<Layer>> },   // each file becomes new layers, above that layer in its parent (None: the top of the root)
    AsFrames { after_frame: Option<Id<Frame>> },   // the frames of each file are inserted after that frame (None: at the start)
    OnCel { layer: Id<Layer>, frame: Id<Frame> },  // a file with one image replaces that cel's image
}
```

### cmd:sprite.import_drop — Import dropped files into a sprite

- **Satisfies:** REQ-PXL-937
- **Gating:** REQ-PXL-497, REQ-PXL-811, REQ-PXL-937
- **Effects:** none
- **Limits:** limit.authored_pixels_max
- **Payload:** `SpriteImportDrop { document: Id<Document>, sprite: Id<Sprite>, files: Vec<ContentHash>, zone: DropZone }`. `files` are the blobs that PLAT staged from the dropped files (1 to 16, in drop order); the command reads no path and no file (`contracts.md` §2 rule 5).
- **Result:** `DropReceipt { frames: Vec<Id<Frame>>, layers: Vec<Id<Layer>>, cels: Vec<(Id<Layer>, Id<Frame>)> }`, the ids created, in the order of `TransferReceipt` (`classic-gaps/transfer-profile.md` §2.1).
- **Errors:** err:document.not_found, err:sprite.not_found, err:layer.not_found, err:frame.not_found, err:sprite.drop_files_invalid, err:sprite.format_unsupported, err:layer.locked, err:layer.not_image, err:sprite.transfer_tilemap_unsupported, err:sprite.transfer_frame_missing, err:frame.limit_exceeded, err:layer.limit_exceeded, err:cel.limit_exceeded, err:sprite.pixel_budget_exceeded, and the decode errors of the file's format (`formats/`), which are returned by the decode before row 5.
- **Undo:** Undoable as one entry of the document's history, labelled "Drop files", whatever the number of files (class Edit).
- **Surfaces:** UI: a file drop on the timeline (`ui:panel.timeline`), whose drop rectangles are mapped to a zone by §6 rule 1; MCP tool `sprite_import_drop`; CLI `eidovra sprite import-drop`. The command is reached on native hosts and on the web. A dropped file becomes a staged blob by the platform event `FileDropEvent` (`platforms/types.md` §2) and a drop outside the timeline is `cmd:sprite.import` per file (§6 rules 8 and 9).

**Decision predicates of §6.** `drop.files_bad(Files)` holds when `Files` is empty or has more than 16 entries. `drop.zone_layer_missing(State, Document, Sprite, Zone)` and `drop.zone_frame_missing(State, Document, Sprite, Zone)` hold when the layer, or the frame, named by the zone is not in the sprite, and `drop.zone_layer_locked(State, Document, Sprite, Zone)` and `drop.zone_layer_not_image(State, Document, Sprite, Zone)` hold when the cel's layer of an `OnCel` zone is locked, or is not an image layer. `drop.undecodable(State, Files)` holds when a file's format is not an import format of `formats/types.md` §1.1. `drop.frame_missing`, `drop.has_tilemap`, `drop.frame_limit_exceeded`, `drop.layer_limit_exceeded`, `drop.cel_limit_exceeded` and `drop.authored_after` are the corresponding predicates of `cmd:sprite.transfer` (`classic-gaps/transfer-profile.md` §2.1) applied to the decoded sprite and the zone.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-497` |
| 3 | `drop.files_bad(Files)` | `err:sprite.drop_files_invalid` | `REQ-PXL-937` |
| 4 | `drop.zone_layer_missing(State, Document, Sprite, Zone)` | `err:layer.not_found` | `REQ-PXL-937` |
| 5 | `drop.zone_frame_missing(State, Document, Sprite, Zone)` | `err:frame.not_found` | `REQ-PXL-937` |
| 6 | `drop.undecodable(State, Files)` | `err:sprite.format_unsupported` | `REQ-PXL-937` |
| 7 | `drop.zone_layer_locked(State, Document, Sprite, Zone)` | `err:layer.locked` | `REQ-PXL-937` |
| 8 | `drop.zone_layer_not_image(State, Document, Sprite, Zone)` | `err:layer.not_image` | `REQ-PXL-937` |
| 9 | `drop.frame_missing(State, Document, Sprite, Files, Zone)` | `err:sprite.transfer_frame_missing` | `REQ-PXL-811`, `REQ-PXL-937` |
| 10 | `drop.has_tilemap(State, Files)` | `err:sprite.transfer_tilemap_unsupported` | `REQ-PXL-811`, `REQ-PXL-937` |
| 11 | `drop.frame_limit_exceeded(State, Document, Sprite, Files, Zone)` | `err:frame.limit_exceeded` | `REQ-PXL-811`, `REQ-PXL-937` |
| 12 | `drop.layer_limit_exceeded(State, Document, Sprite, Files, Zone)` | `err:layer.limit_exceeded` | `REQ-PXL-811`, `REQ-PXL-937` |
| 13 | `drop.cel_limit_exceeded(State, Document, Sprite, Files, Zone)` | `err:cel.limit_exceeded` | `REQ-PXL-811`, `REQ-PXL-937` |
| 14 | `drop.authored_after(State, Document, Sprite, Files, Zone) > limit.authored_pixels_max` | `err:sprite.pixel_budget_exceeded` | `REQ-PXL-499` |
| 15 | `true` | `ok(drop.imported_state(State, Document, Sprite, Files, Zone), drop.receipt(State, Document, Sprite, Files, Zone), [])` | `REQ-PXL-937` |

The rows follow the `Errors` line with `err:document.not_found` first. The decode errors of a file (`err:sprite.format_magic` and the others of `formats/`) are returned by the decode of row 5, before any change. Rows 4 and 5 are the two missing-item refusals, and the later rows follow the order of the `Errors` line.

**Semantics (decision ADR-1215; the sources do not specify them).**

1. **Zones.** The UI maps a drop on the layer list, between two layer rows or below the last, to `AsLayers` with the layer above the gap; a drop on the frame header or between two frame columns to `AsFrames` with the frame before the gap; a drop on a cel to `OnCel`. A drop on a cel whose file does not hold one image is an `AsLayers` drop above that cel's layer (rule 4).
2. **Decoding.** Each file is decoded by the importer of its format (`formats/index.md`) into a sprite value that is not added to the session; the importer's refusals and limits apply. The decoded sprite is converted to the colour mode of the target sprite by the clipboard rule of `selection/clipboard.md` §4 (nearest colour in the target palette, no dithering, ADR-0478); an Indexed target keeps its palette, which the drop never changes. Animated GIF files decode with all their frames, as `cmd:sprite.import` does.
3. **AsLayers.** Every layer of the decoded sprite becomes a new target layer by the rules of `cmd:sprite.transfer` for `TransferItems::Layers`, above `above_layer`; the frame at position `k` of the file lands on the target frame at position `k`, and a file with more frames than the target refuses with `err:sprite.transfer_frame_missing` (drop it on the frame header to add the frames). Layers keep the file's names and properties.
4. **OnCel.** When the decoded sprite has exactly one layer and one frame, the image replaces the image of the cel at `(layer, frame)`: the cel's bounds become the image's bounds at position (0, 0), its opacity, z-index and user data are kept, and an absent cel is created; a linked cel is made independent first (`structure/cels.md` §5). Otherwise the drop is `AsLayers` above `layer`.
5. **AsFrames.** The frames of the decoded sprite become new target frames after `after_frame` by the rules of `cmd:sprite.transfer` for `TransferItems::Frames`, with the file's durations; the layers are matched by kind and name path as that command states.
6. **Several files.** The files are processed in drop order, each against the state left by the previous one; the zone of the second and later files is the zone shifted by what the previous files created (`AsLayers`: above the last layer created; `AsFrames`: after the last frame created; `OnCel`: the next frame). A refusal of any file refuses the whole command with no change.
7. **Tilemaps.** A dropped sprite with a tilemap layer is refused with `err:sprite.transfer_tilemap_unsupported`, as `cmd:sprite.transfer` refuses it.
8. **Outside the timeline.** A drop outside the timeline (on the canvas, the tab strip, the welcome tab or any other part of the window) is not this command: the UI issues one `cmd:sprite.import` per staged file in drop order, each creating a new document in the active project (the pixel editor behaviour of opening an image dropped from another application as a new document), and no history entry is added to an existing document. A file whose format is not an import format is refused by that command with its own error and the other files still open.
9. **Staging and authority (decided by the owner 2026-12-12 as recommended).** A drop is a user pick: the platform event `FileDropEvent` (`platforms/types.md` §2) carries the bytes read under the limits of a pick (at most 536,870,912 bytes a file, at most 16 files), the boundary stages them as blobs, and the UI issues the command with their `ContentHash`es, so the command and `cmd:sprite.import` need no capability beyond the one an `Open` pick needs, and the same size and format limits apply. Only a drop on the application window by the user's gesture produces the event; no MCP tool, CLI command or script can produce a drop (they stage their own blobs and call `cmd:sprite.import_drop` directly, under their own grants). `omitted` and `rejected` of the event are shown to the user as one notification and are not passed to the command. A cancelled or empty event (no file read) issues no command.

## 7. UI rows defined here

The menu tables of `frontend/application-shell/menus-file-edit-view-image-layer-select.md` and `menus-sprite-generate-geometry-rig.md` are numbered by position, so this file defines the rows and the UI owner merges them: `ui:menu.layer.solo` after `ui:menu.layer.merge_down`, and `ui:menu.sprite.new_empty_frame` after `ui:menu.sprite.new_frame` and `ui:menu.sprite.constant_frame_rate` after `ui:menu.sprite.frame_duration`.

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.layer.solo` | Solo layer | `cmd:layer.solo { document: <active document>, sprite: <active sprite>, layers: <selected layers> }` | — | `layer_selected` | — | Shows only the selected layers, or every layer again when only they are shown (REQ-PXL-933). |
| `ui:menu.sprite.new_empty_frame` | New empty frame | `cmd:frame.create_empty { at_index: after the active frame, count: 1 }` | `Alt+B` | `sprite_active` | — | Adds a frame after the active frame that holds no cel (REQ-PXL-934). |
| `ui:menu.sprite.constant_frame_rate` | Constant frame rate… | `cmd:frame.set_duration` (form; `frames` fixed to every frame) | — | `sprite_active` | — | Sets one duration on every frame (REQ-PXL-935). |

## 8. Requirements

### REQ-PXL-933 — Solo Layer

- **Statement:** `cmd:layer.solo` makes the given layers and their ancestor groups visible and every layer outside them and their descendant groups hidden; when that state already holds it makes every layer visible; it changes nothing but `visible` flags and is one history entry.
- **Priority:** should

#### AC-PXL-933.1 — The solo state

- **Criterion:** For 500 generated sprites (layers and groups to depth 4, random `visible`, `locked`, `reference` and `derived` flags) and random selections of 1 to 6 layers for which the solo state does not hold, after `cmd:layer.solo` every selected layer and every ancestor group of a selected layer is visible, every layer outside the selected layers, their ancestors and the descendants of selected groups is hidden, the descendants of selected groups keep their flags, and no field other than `visible` of any layer differs. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        (holds(\+ layer.solo_holds(pxl.before(K), document(command(K)), sprite(command(K)), layers(command(K))))
            => holds(layer.solo_after_matches(pxl.before(K), pxl.after(K), layers(command(K)))))).
evidence := sampled(gen.SoloSprite, 500).
```

#### AC-PXL-933.2 — The second call and undo

- **Criterion:** For 300 generated sprites and selections, a second `cmd:layer.solo` with the same layers makes `visible` true on every layer of the sprite and returns `restored` true; one `cmd:history.undo` of either call restores the flags before it; each call adds one history entry. Zero differences.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(300, "sprites with groups to depth 4", "selections of 1 to 6 layers")].
do := [cmd("cmd:layer.solo"), cmd("cmd:layer.solo"), cmd("cmd:history.undo")].
expect := [all_layers_visible_after_second_call == true, restored_after_second_call == true, visible_flags_after_undo == visible_flags_after_first_call, history_entries_added_per_call == 1].
```

#### AC-PXL-933.3 — Refusals

- **Criterion:** An empty selection, a selection with a repeated layer and a selection of 257 layers return `err:layer.solo_selection_invalid`, and a layer id that is not in the sprite returns `err:layer.not_found`, each with the document equal by `PartialEq` before and after. 100 of 100 runs.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(cmd.apply(state(K), command(K)) == Err(code(K))
              and pxl.after(K) == pxl.before(K))).
evidence := sampled(gen.SoloRefusal, 100).
```

### REQ-PXL-934 — New Empty Frame

- **Statement:** `cmd:frame.create_empty` inserts the frames with the given duration at the given index and creates no cel in any layer, whatever the layers' prefer-linked and continuous flags; ids, limits, refusals and the tag rule are those of `cmd:frame.create`.
- **Priority:** should

#### AC-PXL-934.1 — No cel is created

- **Criterion:** For 500 generated sprites (random prefer-linked and continuous flags, random cels, tags) and random insertions of 1 to 8 frames, the cel set after the command equals the cel set before by `PartialEq`, `created_cels` is 0, the created frames have no cel in any layer, and the frame durations and tag ranges equal those that `cmd:frame.create` gives for the same arguments. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(cels(pxl.after(K)) == cels(pxl.before(K))
              and frame.durations(pxl.after(K)) == frame.durations(frame.created_state(pxl.before(K), replica(K), document(command(K)), sprite(command(K)), at_index(command(K)), count(command(K)), duration_ms(command(K))))
              and tag.ranges(pxl.after(K)) == tag.ranges(frame.created_state(pxl.before(K), replica(K), document(command(K)), sprite(command(K)), at_index(command(K)), count(command(K)), duration_ms(command(K)))))).
evidence := sampled(gen.EmptyFrameInsert, 500).
```

#### AC-PXL-934.2 — Refusals

- **Criterion:** An index above the frame count, a duration of 0 or above 65535, a count of 0 or above 256 and a result above 65535 frames return `err:frame.invalid_index`, `err:frame.invalid_duration`, `err:frame.invalid_count` and `err:frame.limit_exceeded`, with the sprite equal by `PartialEq` before and after; one `cmd:history.undo` of a success removes exactly the created frames. 100 of 100 runs.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(cmd.apply(state(K), command(K)) == Err(code(K))
              and pxl.after(K) == pxl.before(K))).
evidence := sampled(gen.EmptyFrameRefusal, 100).
```

### REQ-PXL-935 — Constant Frame Rate

- **Statement:** `cmd:frame.set_duration` over the range from the first frame to the last frame gives every frame the same duration as one history entry, the Frame > Constant Frame Rate menu row issues exactly that command, and no other frame, cel or tag value changes.
- **Priority:** should

#### AC-PXL-935.1 — One duration on every frame

- **Criterion:** For 300 generated sprites of 1 to 200 frames and durations drawn from 1 to 65535, the menu row's command leaves every frame with the duration drawn, the total duration equals the frame count times that duration, cels and tags are equal by `PartialEq` before and after, and one undo restores the previous durations. Zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(300, "sprites of 1 to 200 frames", "durations from 1 to 65535")].
do := [click("ui:menu.sprite.constant_frame_rate"), cmd("cmd:frame.set_duration"), cmd("cmd:history.undo")].
expect := [every_frame_duration_equals_drawn_duration == true, total_duration_equals_frame_count_times_duration == true, cels_and_tags_unchanged == true, durations_after_undo_equal_durations_before == true].
```

### REQ-PXL-936 — Tag groups

- **Statement:** `qry:tag.groups` returns the connected components of the tag ranges as groups, each with rows assigned by the rule of §5, derived from the tag ranges alone and stored nowhere.
- **Priority:** should

#### AC-PXL-936.1 — Groups and rows

- **Criterion:** For 500 generated sprites with 0 to 40 tags of random ranges, the groups returned equal the connected components of the overlap relation, every tag is in exactly one group and one row, the tags of one row share no frame, a tag is in the first row whose last tag ends before it starts, the number of rows of a group equals the largest number of its tags that share one frame, and the groups are in order of `first_index`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_query_case,
        holds(tag.groups(state(K), sprite(K)) == tag.reference_groups(state(K), sprite(K)))).
evidence := sampled(gen.TagRanges, 500).
```

#### AC-PXL-936.2 — Derived, not stored

- **Criterion:** For 300 generated sequences of tag and frame commands, the groups after each command equal the groups computed from the tag ranges after it, `qry:tag.groups` leaves the session state equal by `PartialEq`, and the saved bytes of the sprite (`format Pxl`) of two sprites with equal tags are equal. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, pxl_tag_command_run,
        holds(tag.groups(final_state(R), sprite(R)) == tag.reference_groups(final_state(R), sprite(R))
              and state_after_query(R) == final_state(R))).
evidence := sampled(gen.TagCommandRun, 300).
```

### REQ-PXL-937 — Files dropped on the timeline

- **Statement:** `cmd:sprite.import_drop` imports 1 to 16 staged files into a sprite as new layers, as new frames or as the image of one cel by the rules of §6, as one history entry and with no change when any file is refused.
- **Priority:** should

#### AC-PXL-937.1 — Each zone

- **Criterion:** For each of the 3 zones and each of the 5 import formats `Pxl`, `Png`, `Gif`, `Bmp` and `Jpeg`, with 20 generated sprites of each of the 3 colour modes as the target (180 cases per zone), the target after the command holds the layers, frames or cel image that §6 rules 3 to 5 give, equal by `PartialEq` to the reference built by `cmd:sprite.transfer` or by the cel replacement, and the history grows by exactly one entry. Zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(180, "target sprites in each colour mode", "dropped files of formats Pxl, Png, Gif, Bmp, Jpeg", "zones AsLayers, AsFrames, OnCel")].
do := [cmd("cmd:sprite.import_drop")].
expect := [target_equals_reference_for_zone == true, history_entries_added == 1].
```

#### AC-PXL-937.2 — Refusals and atomicity

- **Criterion:** An empty file list and a list of 17 files return `err:sprite.drop_files_invalid`; a file of an unsupported format returns `err:sprite.format_unsupported`; a drop on a locked layer's cel returns `err:layer.locked`; a drop on a tilemap layer's cel returns `err:layer.not_image`; a list of three files of which the third is refused changes nothing; each leaves the document equal by `PartialEq` before and after. 100 of 100 runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "targets with locked layers and tilemap layers", "file lists of 0, 3 and 17 files", "files of unsupported formats")].
do := [cmd("cmd:sprite.import_drop")].
expect := [error_code_matches_row_of_decision_table == true, document_equal_before_and_after == true].
```

#### AC-PXL-937.3 — A drop is a user pick

- **Criterion:** A `FileDropEvent` of 3 readable files dropped on the timeline gives the UI 3 staged `ContentHash`es in drop order and one `cmd:sprite.import_drop` envelope (one history entry); the same event dropped on the canvas gives 3 `cmd:sprite.import` envelopes and no history entry of an existing document; a file above 536,870,912 bytes is listed in `rejected` as `TooLarge` with no byte read and is not passed to a command; a drop of 17 files stages 16 and reports `omitted` 1; a directory is `Directory`; no path or `FileToken` reaches either command. 100 of 100 generated drops.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "drops of 0 to 17 files, some above the size limit, some directories", "drop positions on the timeline and outside it")].
do := [event("FileDropEvent")].
expect := [timeline_drop_issues_one_import_drop == true, outside_drop_issues_one_import_per_file == true, oversize_file_not_read == true, omitted_count_equals_files_beyond_16 == true, no_path_in_envelopes == true].
```

## 9. Tests

### TEST-PXL-933 — Verification of Solo Layer

- **Verifies:** AC-PXL-933.1, AC-PXL-933.2, AC-PXL-933.3
- **Method:** property test against a reference of §2 over generated layer trees, a replay test of the second call and of undo, and a table unit test of the refusals.

### TEST-PXL-934 — Verification of New Empty Frame

- **Verifies:** AC-PXL-934.1, AC-PXL-934.2
- **Method:** property test comparing the cel set before and after, and a table unit test of the refusals with a state-equality check.

### TEST-PXL-935 — Verification of Constant Frame Rate

- **Verifies:** AC-PXL-935.1
- **Method:** integration test through the menu row, with a durations comparison and an undo check.

### TEST-PXL-936 — Verification of tag groups

- **Verifies:** AC-PXL-936.1, AC-PXL-936.2
- **Method:** property test against a reference implementation of the overlap components and the row rule, and a property test over command runs.

### TEST-PXL-937 — Verification of the timeline drop

- **Verifies:** AC-PXL-937.1, AC-PXL-937.2, AC-PXL-937.3
- **Method:** integration test per zone against `cmd:sprite.transfer` and the cel replacement, a table test of the refusals, and a host-double test of the drop event.

## 10. Errors and other tables

| Code | Meaning | Returned by |
|---|---|---|
| `err:layer.solo_selection_invalid` | The layer list is empty, has a repeated layer or has more than 256 layers. | `cmd:layer.solo` |
| `err:sprite.drop_files_invalid` | The file list is empty or has more than 16 files. | `cmd:sprite.import_drop` |

The payload enums gain one variant each: `FrameCommand::CreateEmpty` (`structure/frames.md` §3), `LayerCommand::Solo` (`classic-gaps/layer-merge.md` §2) and the `sprite` namespace's `ImportDrop`. The lock table of `structure/layers.md` §4.1 gains the row that `cmd:layer.solo` is allowed on a locked layer, because it changes only `visible`; the lock table of `cmd:sprite.import_drop` is the one of `cmd:cel.create` for the `OnCel` zone and of `cmd:sprite.transfer` otherwise.
