# Pixel tools: reference image boards

Owner: EDIT. Identifiers: REQ-EDIT-180 to REQ-EDIT-184, TEST-EDIT-180 to TEST-EDIT-184, INV-EDIT-180 and INV-EDIT-181. Decision: ADR-1367. Command namespace `refboard` (request to ARCH for `contracts.md` §9.1). This is the owner brief section 8 items "floating reference image boards", "multiple simultaneously visible reference images" and "reference image organization". A board is a project asset that holds reference images with their layout and organisation; it is not part of any sprite and never appears in an export. The pixel editor reference layer (`editor/pixel-editor/parity-gaps/paste-reference.md`, `cmd:layer.create_reference`) is a different object: a reference layer is a layer of one sprite and is kept; a board item can be turned into one (`cmd:refboard.item_to_layer`).

Reference behaviour (own terms): PureRef-style boards, Photoshop reference windows, Krita's reference images tool and Pro Motion NG's reference windows.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.refboards_per_project_max` | `32` | boards | `REQ-EDIT-180` |
| `limit.refboard_items_max` | `512` | items on one board | `REQ-EDIT-180` |
| `limit.refboard_folders_max` | `64` | folders on one board | `REQ-EDIT-182` |
| `limit.refboard_image_bytes_max` | `33554432` | bytes of one image file | `REQ-EDIT-180` |
| `limit.refboard_project_bytes_max` | `268435456` | bytes of all board images of a project | `REQ-EDIT-180` |
| `limit.refboard_tags_per_item_max` | `16` | tags | `REQ-EDIT-182` |
| `limit.refboard_name_max` | `64` | bytes | `REQ-EDIT-180` |
| `limit.refboard_coord_max` | `1048576` | board units per axis, signed | `REQ-EDIT-181` |

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-EDIT-180 | Boards and images as project data |
| Requirement | REQ-EDIT-181 | Item layout: position, scale, rotation, opacity, visibility, lock, order |
| Requirement | REQ-EDIT-182 | Organisation: folders, tags, search, arrangement |
| Requirement | REQ-EDIT-183 | Presentation: several boards and images visible at once, floating and overlaid |
| Requirement | REQ-EDIT-184 | Use with drawing: sampling colour, reference layers, palette extraction |
| Invariant | INV-EDIT-180 | Board data never reaches an export or a composite |
| Invariant | INV-EDIT-181 | Image bytes are content-addressed and shared |
| Command | `cmd:refboard.board_create`, `cmd:refboard.board_set`, `cmd:refboard.board_delete`, `cmd:refboard.item_add`, `cmd:refboard.item_replace`, `cmd:refboard.item_set`, `cmd:refboard.item_remove`, `cmd:refboard.item_reorder`, `cmd:refboard.folder_set`, `cmd:refboard.items_arrange`, `cmd:refboard.item_to_layer`, `cmd:refboard.palette_extract` | §4 |
| Query | `qry:refboard.list`, `qry:refboard.get`, `qry:refboard.search`, `qry:refboard.sample` | §5 |

## 2. Data structures

### type:RefBoard

- **Owner:** EDIT

```rust
pub struct RefBoard {
    pub id: RefBoardId,                   // per-project counter in Project.reference_boards; never reused
    pub name: RefBoardName,               // 1..=limit.refboard_name_max bytes, no control characters, unique in the project
    pub background: Rgba8,                // the board's own background colour, default #2B2B2B opaque
    pub snap: BoardSnap,                  // None | Grid { size: u16 } (1..=1024 board units) | Items
    pub items: Vec<RefItem>,              // bottom first; at most limit.refboard_items_max
    pub folders: Vec<RefFolder>,          // at most limit.refboard_folders_max
    pub next_item: u32,                   // next RefItemId; never reused
    pub next_folder: u32,
}
pub struct RefBoardId(pub u32);
pub struct RefBoardName(pub SmolStr);
```

### type:BoardSnap

- **Owner:** EDIT

```rust
pub enum BoardSnap { None, Grid { size: u16 }, Items }   // Grid size 1..=1024 board units; Items snaps to the edges of other items
```

### type:RefTag

- **Owner:** EDIT

```rust
pub struct RefTag(pub SmolStr);   // 1..=32 scalar values, lower-case, no control characters
```

### type:RefItemName

- **Owner:** EDIT

```rust
pub struct RefItemName(pub SmolStr);   // 1..=limit.refboard_name_max bytes
```

### type:RefFolderName

- **Owner:** EDIT

```rust
pub struct RefFolderName(pub SmolStr);   // 1..=limit.refboard_name_max bytes
```

### type:RefFolderId

- **Owner:** EDIT

```rust
pub struct RefFolderId(pub u32);
```

### type:RefItem

- **Owner:** EDIT

```rust
pub struct RefItem {
    pub id: RefItemId,
    pub name: RefItemName,                  // 1..=limit.refboard_name_max bytes
    pub image: ContentHash,                 // BLAKE3-256 of the original file bytes, stored once in the object store (INV-EDIT-181)
    pub width: u32,                         // decoded size in pixels
    pub height: u32,
    pub position: (i32, i32),               // board units of the top-left corner before rotation, |v| <= limit.refboard_coord_max
    pub scale: (u32, u32),                  // ratio num / den of the item size to the image size, both 1..=65,535, stored reduced; default 1 / 1
    pub angle: f64,                         // radians about the centre, [0, 2*pi), canonical per fx-transform.md section 3 rule 2
    pub flip_x: bool,
    pub flip_y: bool,
    pub opacity: u8,                        // 0..=255, default 255
    pub visible: bool,                      // default true
    pub locked: bool,                       // default false; a locked item refuses layout edits
    pub crop: Option<RasterRect>,           // a rectangle of the image, non-destructive
    pub filter: RefFilter,                  // Nearest (default, pixel-exact) | Smooth
    pub grayscale: bool,                    // display only
    pub folder: Option<RefFolderId>,
    pub tags: Vec<RefTag>,                  // 0..=limit.refboard_tags_per_item_max, each 1..=32 scalar values, lower-case, no control characters, sorted and unique
    pub note: Option<String>,               // up to 1024 scalar values (a source or credit line)
}
pub struct RefItemId(pub u32);
pub struct RefFolder { pub id: RefFolderId, pub name: RefFolderName, pub parent: Option<RefFolderId>, pub collapsed: bool }
```

### type:RefFilter

- **Owner:** EDIT

```rust
pub enum RefFilter { Nearest, Smooth }   // Nearest is the default and pixel-exact
```

The library is `Project.reference_boards: OrdMap<RefBoardId, RefBoard>` (request to DATA, row 9). The image bytes are objects of the object store (as the smart-object caches of `fx-smart.md` §3.3). Presentation state of a board (which windows show it, window rectangles, the pan and zoom of each view) is UI session state, not project data (§3).

## 3. Rules

1. **Decoding.** An image is accepted when the ASE import decodes it (`editor/pixel-editor/formats/`: PNG, GIF first frame, and the other raster formats of `other-formats.md`) to at most 16,384 by 16,384 pixels; the original bytes are stored, never re-encoded; the decoded size is stored with the item. A file that does not decode is `err:refboard.undecodable`; a file over `limit.refboard_image_bytes_max` is `err:refboard.image_too_large`; the project total over `limit.refboard_project_bytes_max` is `err:refboard.project_bytes_exceeded`. The same bytes added twice share one object (INV-EDIT-181) and count once in the total.
2. **Layout.** The item's displayed size is `round_half_even(width * scale_num / scale_den)` by the same for height, drawn with its top-left at `position` and rotated by `angle` about its centre. `Nearest` filtering is the default so a pixel reference stays crisp at integer zoom; `Smooth` is bilinear and is a display choice. Layout edits (`position`, `scale`, `angle`, flips, `crop`) are refused on a locked item (`err:refboard.item_locked`).
3. **Order.** `items` is the draw order, bottom first. `cmd:refboard.item_reorder` moves an item to an index; folders do not change the order.
4. **Organisation.** A folder holds items by `RefItem.folder` and folders by `RefFolder.parent`; the parent chain is acyclic and at most 8 deep (`err:refboard.folder_cycle`, `err:refboard.folder_depth`). Deleting a folder moves its items and subfolders to the folder's parent (never deletes items). Tags are free text; `qry:refboard.search` finds items by name substring (case-insensitive, Unicode simple folding), tag equality and folder, combined with `and`.
5. **Arrangement.** `cmd:refboard.items_arrange` lays the given items out with `Align { edge }` (left, right, top, bottom, centre horizontally, centre vertically, about the selection bounds), `Distribute { axis, gap: Option<i32> }` (equal gaps between the displayed bounds, in the current order along the axis, or the given gap), `Grid { columns, gap }` (row-major, each cell the size of the largest item, items centred in cells) or `Pack { max_width, gap }` (shelf packing by descending displayed height, ties by id). Locked items are skipped and counted in the receipt; the order of `items` is unchanged.
6. **Presentation (UI session).** A board can be shown in a docked panel, a floating window, or as an overlay on the canvas; any number of these can exist at once, and several boards can be visible together (each panel or window shows one board; an overlay can show one item or one board). A floating board window stays above the canvas, can be resized and moved, and has "always on top" and "click-through" toggles. Opening, floating and docking use the shell's panel commands (`cmd:panel.open`, `cmd:workspace.dock_move`); no panel command is specified here. The overlay of an item on the canvas places the item in canvas pixel coordinates with its own offset, scale and opacity, and never changes the sprite.
7. **Reference only (INV-EDIT-180).** No composite, export, sheet, slice or hash of a sprite reads a board. A board belongs to the project and is saved with it; it is part of the project's undo history like any command.

## 4. Commands

All commands carry `project: Id<Project>`; an unknown project is `err:project.not_found`, an unknown board `err:refboard.board_not_found`, an unknown item `err:refboard.item_not_found`.

### cmd:refboard.board_create — Create a board

- **Satisfies:** REQ-EDIT-180
- **Payload:** `RefboardBoardCreate { project: Id<Project>, name: RefBoardName }`
- **Result:** `BoardReceipt { board: RefBoardId }`.
- **Errors:** err:project.not_found, err:refboard.invalid_name, err:refboard.name_taken, err:refboard.board_limit
- **Undo:** One entry.
- **Surfaces:** `ui:panel.reference_board` "New board", `ui:menu.view.reference_boards` (via the form, panel or submenu it opens); MCP `refboard_board_create`; CLI `eidovra refboard create`.

### cmd:refboard.board_set — Change a board

- **Satisfies:** REQ-EDIT-180
- **Payload:** `RefboardBoardSet { project: Id<Project>, board: RefBoardId, name: Option<RefBoardName>, background: Option<Rgba8>, snap: Option<BoardSnap> }`
- **Result:** `BoardReceipt`.
- **Errors:** err:project.not_found, err:refboard.board_not_found, err:refboard.invalid_name, err:refboard.name_taken, err:refboard.invalid_snap
- **Undo:** One entry.
- **Surfaces:** `ui:panel.reference_board` board menu; MCP `refboard_board_set`; CLI `eidovra refboard set`.

### cmd:refboard.board_delete — Delete a board

- **Satisfies:** REQ-EDIT-180
- **Payload:** `RefboardBoardDelete { project: Id<Project>, board: RefBoardId, confirm_lose: u32 }`
- **Result:** `BoardReceipt`.
- **Errors:** err:project.not_found, err:refboard.board_not_found, err:destructive.confirm_mismatch
- **Undo:** One entry that restores the board and its items; one undo step restores the removed content: the board and its items. The image objects stay in the store until `cmd:project.compact`.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies when always (every run); removes the board and its items; the dry run reports the counts by kind and the ids in ascending order.
- **Surfaces:** `ui:panel.reference_board` board menu "Delete board" (confirmation when the board has items, showing the dry-run count of items); MCP `refboard_board_delete`; CLI `eidovra refboard delete`.

Rules: `confirm_lose` is the number of items of the board that the dry run reports.

### cmd:refboard.item_add — Add an image

- **Satisfies:** REQ-EDIT-180
- **Payload:** `RefboardItemAdd { project: Id<Project>, board: RefBoardId, name: RefItemName, bytes: Vec<u8>, position: (i32, i32), folder: Option<RefFolderId> }`
- **Result:** `ItemReceipt { item: RefItemId, width: u32, height: u32 }`.
- **Errors:** err:project.not_found, err:refboard.board_not_found, err:refboard.undecodable, err:refboard.image_too_large, err:refboard.project_bytes_exceeded, err:refboard.item_limit, err:refboard.invalid_name, err:refboard.folder_not_found, err:refboard.invalid_position
- **Undo:** One entry.
- **Surfaces:** `ui:panel.reference_board` "Add image", drag and drop of a file, paste of an image from the clipboard; MCP `refboard_item_add`; CLI `eidovra refboard add`.

### cmd:refboard.item_replace — Replace an image, keeping the layout

- **Satisfies:** REQ-EDIT-180
- **Payload:** `RefboardItemReplace { project: Id<Project>, board: RefBoardId, item: RefItemId, bytes: Vec<u8> }`
- **Result:** `ItemReceipt`.
- **Errors:** err:project.not_found, err:refboard.board_not_found, err:refboard.item_not_found, err:refboard.item_locked, err:refboard.undecodable, err:refboard.image_too_large, err:refboard.project_bytes_exceeded
- **Undo:** One entry.
- **Surfaces:** `ui:panel.reference_board` item context menu "Replace image"; MCP `refboard_item_replace`; CLI `eidovra refboard replace`.

### cmd:refboard.item_set — Change an item

- **Satisfies:** REQ-EDIT-181, REQ-EDIT-182
- **Payload:** `RefboardItemSet { project: Id<Project>, board: RefBoardId, items: Vec<RefItemId>, name: Option<RefItemName>, position: Option<(i32, i32)>, position_delta: Option<(i32, i32)>, scale: Option<(u32, u32)>, angle: Option<f64>, flip_x: Option<bool>, flip_y: Option<bool>, opacity: Option<u8>, visible: Option<bool>, locked: Option<bool>, crop: Option<Option<RasterRect>>, filter: Option<RefFilter>, grayscale: Option<bool>, folder: Option<Option<RefFolderId>>, tags: Option<Vec<RefTag>>, note: Option<Option<String>> }`; `position` and `position_delta` are exclusive; fields apply to every item in `items`.
- **Result:** `ItemReceipt` of the last item and the count changed.
- **Errors:** err:project.not_found, err:refboard.board_not_found, err:refboard.item_not_found, err:refboard.item_locked, err:refboard.invalid_name, err:refboard.invalid_scale, err:refboard.invalid_position, err:refboard.invalid_crop, err:refboard.invalid_tag, err:refboard.folder_not_found
- **Undo:** One entry (drags and nudges coalesce).
- **Surfaces:** `ui:panel.reference_board` item handles, inspector fields and the context menu; MCP `refboard_item_set`; CLI `eidovra refboard item-set`.

### cmd:refboard.item_remove — Remove items

- **Satisfies:** REQ-EDIT-180
- **Payload:** `RefboardItemRemove { project: Id<Project>, board: RefBoardId, items: Vec<RefItemId> }`
- **Result:** `BoardReceipt`.
- **Errors:** err:project.not_found, err:refboard.board_not_found, err:refboard.item_not_found, err:refboard.item_locked
- **Undo:** One entry; the items return at their indices.
- **Surfaces:** `ui:panel.reference_board` Delete key and context menu; MCP `refboard_item_remove`; CLI `eidovra refboard remove`.

### cmd:refboard.item_reorder — Change the draw order

- **Satisfies:** REQ-EDIT-181
- **Payload:** `RefboardItemReorder { project: Id<Project>, board: RefBoardId, items: Vec<RefItemId>, to: ReorderTarget }`; `ReorderTarget` is `Front`, `Back`, `Forward` or `Backward` (one step) or `Index(u32)`.
- **Result:** `BoardReceipt`.
- **Errors:** err:project.not_found, err:refboard.board_not_found, err:refboard.item_not_found, err:refboard.invalid_index
- **Undo:** One entry.
- **Surfaces:** `ui:panel.reference_board` context menu "Bring to front", "Send to back"; MCP `refboard_item_reorder`; CLI `eidovra refboard reorder`.

### cmd:refboard.folder_set — Create, rename, move or remove a folder

- **Satisfies:** REQ-EDIT-182
- **Payload:** `RefboardFolderSet { project: Id<Project>, board: RefBoardId, op: FolderOp }`; `FolderOp` is `Create { name, parent }`, `Rename { folder, name }`, `Move { folder, parent }`, `SetCollapsed { folder, collapsed }`, `Remove { folder }`.
- **Result:** `FolderReceipt { folder: RefFolderId }`.
- **Errors:** err:project.not_found, err:refboard.board_not_found, err:refboard.folder_not_found, err:refboard.folder_limit, err:refboard.folder_cycle, err:refboard.folder_depth, err:refboard.invalid_name
- **Undo:** One entry.
- **Surfaces:** `ui:panel.reference_board` organiser tree; MCP `refboard_folder_set`; CLI `eidovra refboard folder`.

### cmd:refboard.items_arrange — Align, distribute, grid or pack

- **Satisfies:** REQ-EDIT-182
- **Payload:** `RefboardItemsArrange { project: Id<Project>, board: RefBoardId, items: Vec<RefItemId>, mode: ArrangeMode }`
- **Result:** `ArrangeReceipt { moved: u32, skipped_locked: u32 }`.
- **Errors:** err:project.not_found, err:refboard.board_not_found, err:refboard.item_not_found, err:refboard.invalid_arrange, err:refboard.invalid_position
- **Undo:** One entry.
- **Surfaces:** `ui:panel.reference_board` "Arrange" menu; MCP `refboard_items_arrange`; CLI `eidovra refboard arrange`.

### cmd:refboard.item_to_layer — Use an item as a reference layer

- **Satisfies:** REQ-EDIT-184
- **Payload:** `RefboardItemToLayer { project: Id<Project>, board: RefBoardId, item: RefItemId, document: Id<Document>, sprite: Id<Sprite>, placement: LayerPlacement, at: (i32, i32), apply_crop: bool }`
- **Result:** `LayerReceipt` (ASE) of the new reference layer.
- **Errors:** err:project.not_found, err:refboard.board_not_found, err:refboard.item_not_found, err:sprite.not_found, err:layer.invalid_placement, err:layer.limit_exceeded, err:layer.reference_image_too_large, err:validate.id_exhausted
- **Undo:** One entry.
- **Surfaces:** `ui:panel.reference_board` item context menu "Use as reference layer"; MCP `refboard_item_to_layer`; CLI `eidovra refboard to-layer`.

Rules: the command runs `cmd:layer.create_reference` with the item's decoded image (cropped when `apply_crop`; scale, rotation, opacity and flips are not applied: a reference layer keeps its own); an image over `limit.reference_image_bytes_max` bytes is `err:layer.reference_image_too_large`.

### cmd:refboard.palette_extract — Extract a palette from an item

- **Satisfies:** REQ-EDIT-184
- **Payload:** `RefboardPaletteExtract { project: Id<Project>, board: RefBoardId, item: RefItemId, max_colours: u16, method: QuantMethod, target: PaletteTarget, mode: ExtractMode }`; `ExtractMode` is `Replace`, `Append` or `NewLibraryPalette { name }`.
- **Result:** `ExtractReceipt { colours: u16 }`.
- **Errors:** err:project.not_found, err:refboard.board_not_found, err:refboard.item_not_found, err:palette.not_found, err:palette.size_limit, err:palette.name_invalid, err:refboard.invalid_colour_count
- **Undo:** One entry.
- **Surfaces:** `ui:panel.reference_board` item context menu "Extract palette"; MCP `refboard_palette_extract`; CLI `eidovra refboard palette`.

Rules: the colours are those of the image's `Quantize` (the `QuantMethod` of `editor/pixel-editor/color-image/convert-replace.md`) to at most `max_colours` (`1..=256`), then added with the palette commands' rules (`Append` stops at the palette limit with `err:palette.size_limit` and adds nothing).

## 5. Queries

### qry:refboard.list — List boards

- **Satisfies:** REQ-EDIT-180
- **Parameters:** `{ project: Id<Project> }`
- **Result:** `Vec<BoardSummary { id, name, items: u32, bytes: u64 }>` by name then id, and the project's total bytes.
- **Errors:** err:project.not_found

### qry:refboard.get — Read a board

- **Satisfies:** REQ-EDIT-180
- **Parameters:** `{ project: Id<Project>, board: RefBoardId }`
- **Result:** `RefBoard`.
- **Errors:** err:project.not_found, err:refboard.board_not_found

### qry:refboard.search — Find items

- **Satisfies:** REQ-EDIT-182
- **Parameters:** `{ project: Id<Project>, board: Option<RefBoardId>, text: Option<String>, tags: Vec<RefTag>, folder: Option<RefFolderId> }`
- **Result:** `Vec<SearchHit { board, item, name }>` in board, then draw order.
- **Errors:** err:project.not_found, err:refboard.board_not_found

### qry:refboard.sample — Read the colour under a point

- **Satisfies:** REQ-EDIT-184
- **Parameters:** `{ project: Id<Project>, board: RefBoardId, at: (i32, i32), radius: u8 }`; `at` in board units, `radius` 0..=8 averages the square of side `2 * radius + 1` source pixels (integer mean per channel, rounded half even, alpha-weighted).
- **Result:** `Option<SampleHit { item: RefItemId, colour: Rgba8 }>` for the topmost visible item with a non-transparent pixel at that point (after crop, rotation, flips and scale, nearest-pixel lookup), or `None`.
- **Errors:** err:project.not_found, err:refboard.board_not_found

## 6. Requirements

### REQ-EDIT-180 — Boards and images as project data
- **Statement:** Boards, items and their images are stored as project data under §2 with the limits of the table; image bytes are stored once by hash; a refused command changes nothing; every command is one history entry.
- **Priority:** must

#### AC-EDIT-180.1 — Images are stored once and unchanged
- **Criterion:** For 200 random sequences of adds, replaces, removes and board deletes with duplicate images, the object store holds one object per distinct hash, the stored bytes equal the added bytes bit for bit, the project byte total equals the sum over distinct hashes, and exceeding a limit (513th item, 33,554,433 bytes, total over 268,435,456 bytes) is the stated error with no change.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.refboard_sequence,
        holds(refboard.objects(S) == refboard.distinct_hashes(S)) & holds(refboard.stored_bytes_equal(S)) & holds(refboard.total_bytes(S) == refboard.reference_total(S)) & holds(refboard.limit_refusals_ok(S))).
evidence := sampled(gen.RefboardSequence, 200).
```

#### AC-EDIT-180.2 — Persistence round trip
- **Criterion:** For 200 random projects with boards, encode then decode gives equal boards, item fields and image objects; a project with no boards encodes as before this specification.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(200, "projects with 0 to 5 boards of 0 to 50 items, folders and tags"), "a project with no boards"].
forward := encode(project).
backward := decode(bytes).
expect := [boards_equal == true, image_objects_equal == true, empty_project_bytes_equal_legacy == true].
```

### REQ-EDIT-181 — Item layout
- **Statement:** Position, scale, rotation, flips, opacity, visibility, lock, crop and order follow §3 rules 2 and 3; locked items refuse layout edits; scale is stored reduced and ranges are checked.
- **Priority:** must

#### AC-EDIT-181.1 — Layout edits
- **Criterion:** For 500 random items and edits, accepted edits store the stated values (scale reduced by gcd, angle canonical in [0, 2*pi)), values out of range are the stated errors with no change, a locked item refuses `position`, `scale`, `angle`, flips and `crop` with `err:refboard.item_locked` and accepts `visible`, `opacity`, tags, note and folder; `position_delta` equals adding to the old position; one undo restores the previous item exactly.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.refboard_item_case,
        holds(refboard.item_after(C) == refboard.reference_item_after(C)) & holds(refboard.locked_refusals_ok(C)) & holds(refboard.undo_restores(C))).
evidence := sampled(gen.RefboardItemCase, 500).
```

### REQ-EDIT-182 — Organisation
- **Statement:** Folders, tags, search and arrangement follow §3 rules 4 and 5; folder removal never deletes items; arrangement is a pure function of the items and the mode; locked items are skipped.
- **Priority:** must

#### AC-EDIT-182.1 — Folders and search
- **Criterion:** For 300 random folder operation sequences the parent graph stays acyclic and at most 8 deep, removing a folder moves its items and subfolders to its parent without losing any item, the 65th folder is `err:refboard.folder_limit`, and `qry:refboard.search` equals the reference filter by name, tags and folder in draw order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.refboard_folder_sequence,
        holds(refboard.folder_graph_ok(S)) & holds(refboard.no_item_lost(S)) & holds(refboard.search_hits(S) == refboard.reference_search_hits(S))).
evidence := sampled(gen.RefboardFolderSequence, 300).
```

#### AC-EDIT-182.2 — Arrangement
- **Criterion:** For 500 random item sets and each of the arrangement modes, the resulting positions equal the reference of §3 rule 5, the draw order is unchanged, locked items have not moved and are counted, and a distribution has equal gaps (differing by at most 0 board units for the stated gap, and by at most 1 for the automatic gap).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.refboard_arrange_case,
        holds(refboard.arranged_positions(C) == refboard.reference_arranged_positions(C)) & holds(refboard.order_unchanged(C)) & holds(refboard.locked_unmoved(C))).
evidence := sampled(gen.RefboardArrangeCase, 500).
```

### REQ-EDIT-183 — Presentation
- **Statement:** Any number of boards can be shown at once in docked panels, floating windows and canvas overlays; presentation is session state that is not part of any project revision; a floating board window can stay on top and be click-through; no presentation changes a sprite.
- **Priority:** must

#### AC-EDIT-183.1 — Several boards visible, nothing saved in history
- **Criterion:** Opening 4 boards at once (2 docked, 1 floating, 1 as a canvas overlay) shows each with its own pan and zoom; moving or resizing a window, toggling always-on-top or click-through, and panning a board view create no history entry and no revision, and the sprite hash is unchanged.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := ["a project with 4 boards of 3 items each", "an open sprite"].
do := [open_panel("ui:panel.reference_board", board(1)), open_panel("ui:panel.reference_board", board(2)), float_panel(board(3)), toggle_overlay(board(4)), move_window(board(3)), toggle_always_on_top(board(3)), pan(board(1))].
expect := [visible_boards == 4, history_entries_added == 0, revisions_added == 0, sprite_hash_unchanged == true, per_board_view_independent == true].
```

### REQ-EDIT-184 — Use with drawing
- **Statement:** The eyedropper reads the colour under the pointer from a board (`qry:refboard.sample`); an item can become an ASE reference layer; a palette can be extracted from an item; board data never enters a composite or an export.
- **Priority:** must

#### AC-EDIT-184.1 — Sampling
- **Criterion:** For 500 random boards and points, `qry:refboard.sample` equals the reference nearest-pixel lookup through crop, flips, rotation and scale of the topmost visible item with a non-transparent pixel, the mean with `radius > 0` is the alpha-weighted integer mean, and a point over no item is `None`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.refboard_sample_case,
        holds(refboard.sample(C) == refboard.reference_sample(C))).
evidence := sampled(gen.RefboardSampleCase, 500).
```

#### AC-EDIT-184.2 — Reference layer and palette
- **Criterion:** `cmd:refboard.item_to_layer` creates a reference layer whose image equals the item's decoded (and cropped when asked) image and refuses an image over 3,145,728 bytes; `cmd:refboard.palette_extract` gives at most `max_colours` colours equal to the quantisation of the image; for 200 random sprites and boards no export, sheet or flatten of the sprite changes when boards change.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.refboard_layer_case,
        holds(refboard.layer_image(C) == refboard.reference_layer_image(C)) & holds(refboard.extract_palette(C) == refboard.reference_quantisation(C)) & holds(refboard.sprite_outputs_unchanged_by_boards(C))).
evidence := sampled(gen.RefboardLayerCase, 200).
```

### INV-EDIT-180 — Board data never reaches an export or a composite
- **Statement:** No composite, export, sheet or content hash of a sprite depends on any board or item.
- **Verification:** property

### INV-EDIT-181 — Image bytes are content-addressed and shared
- **Statement:** For every item, the object store holds the item's original file bytes under `RefItem.image`, once per distinct hash.
- **Verification:** property

## Tests

### TEST-EDIT-180 — Boards and images
- **Verifies:** AC-EDIT-180.1, AC-EDIT-180.2, INV-EDIT-181
- **Method:** property and round-trip tests.

### TEST-EDIT-181 — Layout
- **Verifies:** AC-EDIT-181.1
- **Method:** property test.

### TEST-EDIT-182 — Organisation
- **Verifies:** AC-EDIT-182.1, AC-EDIT-182.2
- **Method:** property tests.

### TEST-EDIT-183 — Presentation
- **Verifies:** AC-EDIT-183.1
- **Method:** UI interaction test.

### TEST-EDIT-184 — Use with drawing
- **Verifies:** AC-EDIT-184.1, AC-EDIT-184.2, INV-EDIT-180
- **Method:** property tests.

## Terms

- **Reference board** (`term:reference-board`): A project asset that holds reference images with their layout, folders and tags, shown beside or over the canvas and never exported.

## Generated cases of the criteria

### type:EditRefboardSequence

- **Owner:** EDIT

```rust
pub struct EditRefboardSequence { pub project: Id<Project>, pub commands: Vec<RefboardCommand> }
```

### type:EditRefboardItemCase

- **Owner:** EDIT

```rust
pub struct EditRefboardItemCase { pub item: RefItem, pub edit: RefboardItemSet }
```

### type:EditRefboardFolderSequence

- **Owner:** EDIT

```rust
pub struct EditRefboardFolderSequence { pub board: RefBoard, pub ops: Vec<FolderOp> }
```

### type:EditRefboardArrangeCase

- **Owner:** EDIT

```rust
pub struct EditRefboardArrangeCase { pub board: RefBoard, pub items: Vec<RefItemId>, pub mode: ArrangeMode }
```

### type:EditRefboardSampleCase

- **Owner:** EDIT

```rust
pub struct EditRefboardSampleCase { pub board: RefBoard, pub at: (i32, i32), pub radius: u8 }
```

### type:EditRefboardLayerCase

- **Owner:** EDIT

```rust
pub struct EditRefboardLayerCase { pub board: RefBoard, pub item: RefItemId, pub sprite: Id<Sprite>, pub max_colours: u16, pub apply_crop: bool }
```
