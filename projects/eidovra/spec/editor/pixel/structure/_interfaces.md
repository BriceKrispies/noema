# Interfaces of part C (ASE structure, timeline, tilemaps)

Owner: ASE (part C). This file lists what part C needs from other owners (Consumes), what part C provides to them
(Provides), and where the contracts or the partition disagree with a decision (Contract issues). It covers the
directories `structure/`, `timeline/`, `tilemaps/` and `parity/part-c.md`.

## Partition of identifiers used by part C

Rulings-r1 R6.3 fixes the partition of the area code `ASE`: part A 001 to 199, part B 200 to 399, part C 400 to 599, part D 600 to 799.

| Kind | Range used by part C | Note |
|---|---|---|
| Requirements | REQ-ASE-400 to REQ-ASE-578 | Within 400 to 599 |
| Acceptance criteria | AC-ASE-4xx.n, AC-ASE-5xx.n with the number of their requirement | Same numbers as their requirement |
| Tests | TEST-ASE-400 to TEST-ASE-578 | Numbers equal to the requirements they verify where practical |
| Invariants | INV-ASE-400 to INV-ASE-408 | `structure/types.md` §11, `tilemaps/tilesets.md` §8 |
| Decisions | ADR-0457 to ADR-0466, ADR-0483, ADR-0488 | `decisions/`; ADR-0483 is the frame-duration decision (`structure/frames.md` §2); ADR-0488 (sprite-tag playback) supersedes the repeat sentence of ADR-0463. No other number of 0450 to 0499 is claimed by part C; ADR-0470 and ADR-0479 to ADR-0480 are part B, ADR-0481, ADR-0482, ADR-0484 and ADR-0485 part D, ADR-0486 and ADR-0487 part B and ADR-0490 to ADR-0499 part D, as recorded in the one ADR table of `editor/pixel-editor/_interfaces.md` (Partition of the ASE area) |

## Consumes

| Owner | Identifier | What part C needs |
|---|---|---|
| ARCH | `Command` enum variants `Sprite`, `Frame`, `Layer`, `Cel`, `Tag`, `Slice`, `Tileset`, `Tilemap`, `Grid`, `Guide`, `Onion` (`architecture/commands.md`) | Routing of the command payloads of this part |
| ARCH | `CommandReceipt` variants of this part (`architecture/commands.md` §4.2) | Receipts: `Sprite`, `Frame` (carries `PlaybackReceipt`), `Layer`, `Cel`, `Tag`, `Slice`, `Grid`, `Guide`, `Tilemap`, `Tileset`, `Onion` (rulings-r1 R2.12) |
| ARCH | `CommandEnvelope`, `ExecutionMode::DryRun`, `CommandError`, `ErrorCode`, `ErrorDetails` (`contracts.md` §4, §16) | Error and dry-run semantics for every command of this part |
| ARCH | `DocumentView` (`architecture/state-model.md`) | Fields `onion: OnionSettings`, `preview: PreviewState`, `tile_edit: TileEditMode`, `tileset_edit: TilesetEditMode` per open document; see Contract issue 4 and DEF-ARCH-R2-430 for the playback record |
| ARCH | `Effect::Timer` and `Command::App(AppCommand::Tick { now })` (`architecture/commands.md`, rulings-r1 R2.5) | Clock for playback redraws (`timeline/index.md` §4) |
| ARCH | `Effect::Notify` | Limit notices (for example a frame count near 65535, a pixel total near the budget) |
| ARCH | History rule: a command that leaves the document equal to its previous state adds no entry (`timeline/behaviour.md` §2) | Used by part C no-op writes |
| DATA | `Id<T>`, `IdKind`, prefixes `spr`, `frm`, `lay`, `cel`, `tag`, `slc`, `tls`, `tlm`, `gde` (`data-model/identity.md`, `prefixes.md` §1) | Identities of every entity; `gde` for `Guide` is in the table (rulings-r1 R3.5) |
| REN | `FrameRange { first, last }` (`rendering/camera.md` §1, REN-owned; DATA defers to it in `data-model/project-document.md` §3) | Inclusive index range over `frame_order` (`first <= last`, both frames in the range) used by frame and tag payloads. One representation (contracts §17 rule 2); part C defines no range type of its own (DEF-ASE-R2-130) |
| DATA | `Document`, `Document.sprites`, `DocumentMetadata` (`data-model/project-document.md`) | The document value that holds sprites; every command payload carries `document: Id<Document>` (rulings-r1 R3.6) |
| DATA | `ProjectState` counters and `id_counters` (ADR-0152) | Allocation of new ids; undo never lowers counters |
| DATA | `Timestamp` (`data-model/identity.md`) | Playback time values |
| DATA | `err:document.not_found` (`data-model/errors.md`) | Error for a command naming a missing document |
| RAS | `PixelBuffer`, `Rgba8`, `ColorMode`, `Palette`, `RasterRect` (`raster/pixel-buffer.md`, `raster/colour-modes.md`, `raster/palette.md`) | Cel pixels, tile pixels, colours, palettes, rectangles |
| RAS | `BlendMode`, `CompositeParams`, the composite function (`raster/compositing.md` §8.1 to §8.4, `raster/blend-modes.md`) | Layer and cel opacity and blend; onion composite (`timeline/onion-skin.md` §3); integer arithmetic (ADR-0016) |
| RAS | Groups composite rule (`raster/compositing.md` §8.7) | Composition of group buffers; onion frames use the normal flatten |
| RAS | `round_half_even` rounding (`contracts.md` §10.7) | Snap rounding, sprite canvas centring |
| RAS | Pixel equality of `PixelBuffer` | Tileset `Auto` mode, conversion deduplication, duplicate checks |
| ANI | `type:PlaybackState` (`animation/time.md` §4; rulings-r1 R8) | State of the sprite playback record (`timeline/playback.md` §2) |
| ANI | The sprite-tag sequence table of `animation/drivers.md` §5.1 and the local-time rule of `animation/time.md` §2 | The played sequence of a tag with a repeat count (ADR-0488) |
| PER | History entry per command, undo and redo, undo cursor (`persistence/`) | One entry per undoable command of this part; session commands and no-op writes add none |
| PER | Revision and checkpoint of the document | Persisting sprites |
| PER | Canonical encoding of `Sprite`, `Tileset` and `Tilemap` (`data-model/serialization.md`) | Encoding rules; the derived cel index is not encoded (`structure/types.md` §7.2) |
| PART A | `DrawTarget` and `cmd:draw.*` (`tools/stroke-model.md`) | Writes go to image cels and linked holders; the tile editor uses `cmd:tileset.write_tile` |
| PART A | `err:draw.layer_locked`, `err:draw.layer_not_paintable`, `err:draw.color_mode_mismatch`, `err:draw.target_not_found` (`tools/errors.md`) | Errors returned by drawing on part C structures |
| PART B | `err:image.tileset_present` (`decisions/ADR-0470.md` item 3) | Refusal of `sprite.resize_canvas` on sprites with tilesets or tilemap layers (`structure/sprite.md` §1) |
| PART B | `cmd:image.canvas_size` (`color-image/canvas-and-size.md` §2.1, the part B rule) delegates its size and offset change to `cmd:sprite.resize_canvas` with `CanvasPlacement::Insets`, and its pixel selection follows the same offset | One owner of canvas resizing (DEF-ASE-R1-409); Contract issue 6 |
| PART B | `mask.*`, the palette edit and the colour mode conversion of a sprite | Sprite colour mode change is part B's command, not defined here (see Provides) |
| PART D | File format of sprites (`.ase` chunks) and the layer, cel, tag, slice and tileset encodings | Mapping of the flags and bit values of §Provides; the codec used by `REQ-ASE-578` fixtures |
| PART D | Committed pixel editor v1.3.18 fixtures with provenance (`parity/part-c.md` §3) | Golden comparisons of REQ-ASE-578 |
| EXP | Sprite sheets are `ExportTarget::Atlas` built from `sheet.*` (rulings-r1 R6.1); PNG and GIF codecs (R6.2) | Outside this part; the tag sequences of `structure/tags.md` §3 are the frames an export of a tag writes |
| SEC | `Capability` for structure and timeline commands (`security/`) | MCP permission for each command namespace |
| MCP | Generated tool names from commands (ADR-0800: `<ns>_<verb>`) | Tools named `sprite_*`, `frame_*`, `layer_*`, `cel_*`, `tag_*`, `slice_*`, `tileset_*`, `tilemap_*`, `grid_*`, `guide_*`, `onion_*` |
| UI | Panels `ui:panel.timeline`, `ui:control.timeline.configure`, `ui:panel.properties`, `ui:panel.tilesets`, `ui:panel.viewport`, `ui:menu.file.new_sprite` (`frontend/panels/`) | Surfaces named in every command |
| UI | Menus of the menu tables (`frontend/application-shell/menus-*.md`): `ui:menu.file.new_sprite`, `ui:menu.file.close_document`, `ui:menu.image.canvas_size`, `ui:menu.sprite.*` (`new_frame`, `delete_frame`, `duplicate_frame`, `reverse_frames`, `new_tag`, `delete_tag`, `new_slice`, `new_tileset`, `new_tilemap`, `new_guide`, `properties`, `delete`, `play`, `stop`), `ui:menu.layer.new`, `ui:menu.layer.new_group`, `ui:menu.layer.delete`, `ui:menu.layer.duplicate`, `ui:menu.layer.ungroup`, `ui:menu.layer.properties`, `ui:menu.layer.convert_background`, `ui:menu.layer.to_tilemap`, `ui:menu.view.grid`, `ui:menu.view.guides`, `ui:menu.view.onion` | Menu paths named in the `Surfaces` field of each command |
| UI | Menu, tool and panel ids named in `Surfaces`: `ui:menu.cel.link`, `ui:menu.cel.unlink`, `ui:menu.cel.new_cel`, `ui:menu.cel.clear`, `ui:menu.slice.new_key`, `ui:menu.slice.delete_key`, `ui:menu.slice.delete`, `ui:menu.tileset.remove_unused` (rows of `frontend/application-shell/menus-sprite-generate-geometry-rig.md`); `ui:menu.view.grid_settings`, `ui:menu.view.grid_reset`, `ui:menu.view.clear_guides` (rows of `frontend/application-shell/menus-file-edit-view-image-layer-select.md`); `ui:tool.slice`, `ui:tool.tile_draw` (rows of `frontend/application-shell/menus-tools-window-settings-help.md`); the preview window `ui:panel.preview` (row of `frontend/application-shell/panel-registry.md` §1) | Named in `Surfaces`; each id is defined by the shell's menu, tool and panel tables (DEF-ASE-R3-627 corrected this line). Contract issue 8 records the remaining UI check |
| UI | Selection of frames, layers and cels (`selection.*`) | Arguments of commands; not document state (rulings-r1 R4.4) |
| PLAT | Timer precision (`platforms/`) | Frame timing jitter, handled by the viewport |
| VER | Golden-image harness for `REQ-ASE-578` fixtures (`verification/`) | Runs the comparisons of §Provides |

## Provides

| To | Identifier | What part C provides |
|---|---|---|
| ARCH | `Sprite`, `Frame`, `Layer`, `LayerKind`, `Cel`, `CelContent`, `Tilemap`, `TileCell`, `Tag`, `Slice`, `Grid`, `Guide`, `UserData` (`structure/types.md`) | Types of the `Sprite` value and its commands |
| ARCH | `cmd:sprite.*`, `cmd:frame.*`, `cmd:layer.*`, `cmd:cel.*`, `cmd:tag.*`, `cmd:slice.*`, `cmd:tileset.*`, `cmd:tilemap.*`, `cmd:grid.*`, `cmd:guide.*`, `cmd:onion.*`, `qry:` of the same namespaces | Command and query payloads and results; every command payload carries `document: Id<Document>` (rulings-r1 R3.6). Queries keep the sprite id as their routing key, because their results are read-only |
| ARCH | `OnionSettings`, `PreviewState`, `TileEditMode`, `TilesetEditMode` (`timeline/onion-skin.md` §1.1, `timeline/playback.md` §10, `tilemaps/tilesets.md` §12) | Session value types of `DocumentView` |
| ARCH | `SpritePlayback` (`timeline/playback.md` §2) | The sprite playback record of one open document; ARCH stores it (DEF-ARCH-R2-430) |
| ARCH | `StructureRule` (`structure/types.md` §15.1) | Closed set of rule names of `qry:sprite.validate` |
| ANI | `type:TagDirection` (`structure/types.md` §9; codes 0 to 3, Forward, Reverse, PingPong, PingPongReverse) | ANI names the direction of a sprite-tag clip by this identifier (DEF-ASE-R2-580) |
| ARCH | `FrameReceipt` with `playback`, `LayerReceipt` with `removed` (`structure/frames.md` §8, `structure/layers.md` §9) | Receipt payloads for the `CommandReceipt` variants |
| EDIT | `sprite_add_raster_layer(project, replica, sprite, name) -> Result<(ProjectState, Id<Layer>), AseError>` and `sprite_write_cel(project, replica, sprite, layer, frame, origin, pixels) -> Result<(ProjectState, Id<Cel>), AseError>` (`pure-functions.md` §3 and §4), with `type:AseError` (§2) | Resolves DEF-ASE-R7-870. EDIT calls them inside `bake.raster_detach` (ADR-0520) and returns their codes unchanged; `replica` is the replica of the command envelope, which `alloc_authored` needs |
| PART A | `Cel`, `Layer`, `Frame`, `Tilemap`, `TileCell` identities and the holder rule (ADR-0459) | Draw commands resolve the holder of a linked cel before writing; locked layers refuse writes (`structure/layers.md` §4.1) |
| PART A | `Tileset` tile write rules (`tilesets.md` §4.2, §5.1) | Tile pixels are written through `cmd:tileset.write_tile` |
| PART B | `Sprite.palette` and `Sprite.colour_mode` as data | Part B edits them with its own commands |
| PART B | `cmd:sprite.resize_canvas` with `CanvasPlacement` as the single canvas-size owner | Part B's canvas operation delegates to it (Consumes) |
| PART D | Flag and bit definitions: `LayerFlags` (`locked` as the inverse of the file's Editable bit), `TileCell` bits 29 to 31 and the index mask, `TagDirection` codes 0 to 3, `SliceKey` zero-width as `Hidden`, `base_index` as export offset, `Frame.duration_ms` as the WORD value, `Layer.background_colour` as the background layer's colour | Encoding and decoding mapping; part D owns the byte layout |
| EXP | `qry:sprite.info`, `qry:frame.list`, `qry:cel.list`, `qry:slice.list` with frame, `qry:tag.list`, `qry:tileset.list` | Data for sprite sheets, JSON and atlas exports |
| UI | `qry:frame.playback_at`, `qry:onion.plan`, `qry:grid.snap`, `qry:layer.tree` | Viewport and timeline data, pure |
| MCP | Payload schemas of every command of this part | Generated MCP and CLI schemas |
| VER | Golden suites: sprites from generated command sequences (TEST-ASE-400), flatten tests (TEST-ASE-416), tile rotation (TEST-ASE-566), pixel editor fixtures (TEST-ASE-578) | Cross-platform hash suites |

## Contract issues

1. **Identifier partition.** Resolved. The one table is the partition of `editor/pixel-editor/_interfaces.md` (Partition of the ASE area), which gives every ADR number of 0450 to 0499 to exactly one part. Part C holds REQ, AC, INV and TEST numbers 400 to 599 (rulings-r1 R6.3) and the ADR numbers 0457 to 0466, 0483 (frame duration) and 0488 (sprite-tag playback). ADR-0467 to ADR-0470 are part B (ADR-0470 is canvas and size), ADR-0481, ADR-0482 and ADR-0484 (sheet packing) are part D. This file's Partition table repeats that row and adds no number of its own.
2. **Guide prefix.** Resolved: `data-model/prefixes.md` has the row `gde` for `Guide` (rulings-r1 R3.5). `Id<Guide>` can be created.
3. **Onion command namespace.** Resolved. `architecture/commands.md` lists `Onion(OnionCommand)` (`onion.*`, ASE) and `architecture/queries.md` lists
   `Onion(OnionQuery)`, so `cmd:onion.set` and `qry:onion.*` route through the command enum.
4. **Session fields.** Resolved by rulings-r1 R4.1 for onion settings, the preview state and the two edit modes: `architecture/state-model.md` `DocumentView`
   holds them. The sprite playback record is not in `DocumentView` in that file, which names `SessionState.animation[document]` as the only playback store.
   Part C needs its own record there (`timeline/playback.md` §2). **Open, ARCH:** DEF-ARCH-R2-430.
5. **Interfaces of colour mode change.** Changing a sprite's colour mode is listed under part B's indexed operations. Part C does not define it
   and `cmd:sprite.create` uses the RAS `ColorMode` only.
6. **Canvas size owner.** Closed. `structure/sprite.md` §1 is the single owner of the canvas size primitive and of the offset, slice, guide, grid and selection movement (DEF-ASE-R1-409). `CanvasPlacement::Anchor` and `CanvasPlacement::Insets` express every change; AC-ASE-496.4 and AC-ASE-496.5 state the rules. The part B rule is `color-image/canvas-and-size.md` §2.1: `cmd:image.canvas_size` (REQ-ASE-252) is the user command of the Canvas Size row and delegates its size and offset change to `cmd:sprite.resize_canvas` with `CanvasPlacement::Insets`, keeping only its trim step (§2.2). A resampling size change is part B's `image.sprite_size`, which does not call this command (`sprite.md` §1).
7. **Contract §7.1 frame duration.** Resolved (rulings-r1 R6.4, ADR-0483): `Frame.duration_ms` is `u32` with the range 1..=65535 (`structure/types.md` §4,
   `structure/frames.md` §2); zero is refused with `err:frame.invalid_duration`. A zero-duration import is stored as 1 ms by part D with a diagnostic, so zero never reaches the model.
8. **UI surfaces.** Resolved. Every menu, tool and panel id named in `Surfaces` has a row in the shell: `ui:panel.preview`, `ui:panel.tilesets` and its mode groups in `frontend/application-shell/panel-registry.md` (§1 and §1.3), the cel, slice and tileset items in `menus-sprite-generate-geometry-rig.md`, the grid and guide items in `menus-file-edit-view-image-layer-select.md`, and `ui:tool.slice` and `ui:tool.tile_draw` in `menus-tools-window-settings-help.md`. Part C keeps those ids in its `Surfaces` fields and defines none of them.
9. **Shared sprite-tag test.** `TEST-ASE-531` compares `qry:frame.playback_at` with the ANI clip made from the same tag (AC-ASE-531.2). The clip side is
   ANI's test, which must exist for the same generated tags. **Open, ANI:** DEF-ANI-R2-433.
10. **Sprite-tag playback owner.** Resolved by ADR-0488: the played sequence of a tag with a repeat count is ANI's table (`animation/drivers.md` §5.1), and the
    repeat count is the file format's pass count. The `PlaybackState` type is ANI's (rulings-r1 R8). The ADR-0463 status and the ADR-0466 amendment are
    recorded in the decision files by their owner: **Open, ASE:** DEF-ASE-R3-342 (ADR-0463 and ADR-0466 files).
11. **Receipts.** Resolved in this part (rulings-r1 R2.12): `cmd:frame.play`, `cmd:frame.stop` and `cmd:frame.seek` return `FrameReceipt` with `playback`, and
    `cmd:layer.delete` returns `LayerReceipt` with `removed` and `removed_cels`. `LayerDeleteReceipt` is no longer defined. ARCH's `CommandReceipt` has one
    variant per namespace, so no ASE receipt needs a new variant.
12. **Document field of commands.** Resolved in this part (rulings-r1 R3.6): every command payload of this part carries `document: Id<Document>`. Queries are
    not changed by that ruling and keep the sprite id as routing key.
13. **Names used by other parts.** Part D and the shortcut table name a layer-creation command and a sprite-summary query that this part does not define.
    The defined names are the layer-creation command of `structure/layers.md` and the sprite-summary query of `structure/sprite.md`. **Open, ASE:** DEF-ASE-R2-437.
    `term:sprite` is defined by `domain/concepts.md`, which rulings-r1 R8 assigns to ASE; DOM must reference it. **Open, DOM:** DEF-DOM-R2-438.
14. **Decision-record alignment.** ADR-0015 (the core is emitted by Noema): the property checks of this part are agreement checks between the emitted code and
    Noema's reference machine (`structure/index.md` §19). ADR-0016 (integer pixel pipeline): the onion composite (`timeline/onion-skin.md` §3) is RAS integer
    arithmetic, and the snapping arithmetic is pointer interaction before the raster boundary (`structure/grid-guides.md` §4.1).
