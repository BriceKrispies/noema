# Classic-editing matrix, part C: sprite structure, timeline, tilemaps, slices, grid

Owner: PXL (part C). Baseline: `../baseline.md`.

## 1. Format

Columns: Feature, REQ, cmd / qry, Status. Status is `specified` (the specification states the behaviour) or
`deliberate-difference` followed by the ADR (the specification chooses a behaviour that differs from the usual one).

## 2. Matrix

| Feature | REQ | cmd / qry | Status |
|---|---|---|---|
| Sprite as frames by layers | REQ-PXL-400 | qry:sprite.info | specified (`structure/types.md` §1) |
| Sprite creation with background or transparent layer | REQ-PXL-497 | cmd:sprite.create | specified (`structure/sprite.md` §1, ADR-1648) |
| Sprite duplicate | REQ-PXL-497 | cmd:sprite.duplicate | specified |
| Canvas size with anchor | REQ-PXL-252 | cmd:image.canvas_size | specified (the command of this row, Undo class `Edit` named `Canvas Size`, stated once; its delegated step is cmd:sprite.resize_canvas with REQ-PXL-496, the only command that changes the canvas offset and reached by the user only through cmd:image.canvas_size (defined once in `color-image/canvas-and-size.md` §2.2), anchor offset and insets decided in `sprite.md` §1) |
| Canvas size limits | REQ-PXL-498 | cmd:sprite.create | specified |
| Pixel ratio | REQ-PXL-404 | cmd:sprite.set_properties | specified |
| Layer types: image, group, tilemap | REQ-PXL-412 | cmd:layer.create | specified |
| Background layer (opaque, one, bottom) | REQ-PXL-422, REQ-PXL-423 | cmd:layer.convert_background | deliberate-difference ADR-0460 and `structure/layers.md` §3 (fixed opacity, blend and reference; refused conversion; stored colour) |
| Transparent layer | REQ-PXL-410 | cmd:layer.create | specified |
| Layer visible | REQ-PXL-416 | cmd:layer.set_properties | specified |
| Layer lock (no editing, no move) | REQ-PXL-416 | cmd:layer.set_properties | specified (`locked` as the inverse of Editable; lock table `structure/layers.md` §4.1) |
| Continuous layer | REQ-PXL-418, REQ-PXL-441 | cmd:layer.set_properties, cmd:frame.create | specified (`cels.md` §4.2) |
| Prefer linked cels | REQ-PXL-418, REQ-PXL-463 | cmd:layer.set_properties | specified (`cels.md` §4.1) |
| Group layer and collapse | REQ-PXL-421, REQ-PXL-419 | cmd:layer.group, cmd:layer.ungroup, cmd:layer.move | specified (group defaults in `structure/layers.md` §2) |
| Group compositing | RAS ADR-0356 (no part-C REQ) | qry:layer.tree | specified (`raster/compositing.md` §8.7; z-index order of groups is REQ-PXL-462) |
| Layer blend modes (19) | REQ-PXL-417 | cmd:layer.set_properties | specified (RAS formulas) |
| Layer opacity | REQ-PXL-417 | cmd:layer.set_properties | specified |
| Reference layer | REQ-PXL-424 | cmd:layer.set_properties | deliberate-difference ADR-0461 (export exclusion decided) |
| Duplicate layer | REQ-PXL-414 | cmd:layer.duplicate | specified |
| Move layer | REQ-PXL-419, REQ-PXL-420 | cmd:layer.move | specified |
| Layer user data | REQ-PXL-403 | cmd:layer.set_properties | specified |
| Layer name rules | REQ-PXL-415 | cmd:layer.set_properties | specified |
| Convert layer to tilemap | REQ-PXL-576 | cmd:layer.convert_to_tilemap | specified (algorithm in `tilemaps/tilemap-edit.md` §3) |
| New layer and new frame keys | REQ-PXL-551 | cmd:layer.create, cmd:frame.create | specified (`timeline/index.md` §3) |
| Frame insert, delete, duplicate | REQ-PXL-440, REQ-PXL-442, REQ-PXL-443 | cmd:frame.create, cmd:frame.delete, cmd:frame.duplicate | specified |
| Frame move and reverse | REQ-PXL-444, REQ-PXL-445 | cmd:frame.move, cmd:frame.reverse | specified (tag rules in `frames.md` §5) |
| Frame duration in milliseconds | REQ-PXL-446 | cmd:frame.set_duration | specified (range 1..=65535 is a decision, ADR-0462) |
| Frame user data | REQ-PXL-447 | cmd:frame.set_user_data | specified |
| Cel per layer and frame | REQ-PXL-468, REQ-PXL-469 | cmd:cel.create, cmd:cel.delete | specified |
| Cel position, opacity | REQ-PXL-460, REQ-PXL-461 | cmd:cel.set_properties | specified |
| Cel z-index | REQ-PXL-462 | cmd:cel.set_properties | deliberate-difference ADR-0458 (group extension for sprites without groups) |
| Linked cels | REQ-PXL-464, REQ-PXL-465, REQ-PXL-467 | cmd:cel.link, cmd:cel.unlink | deliberate-difference ADR-0459 (holder id and re-homing) |
| Move and copy cels | REQ-PXL-470, REQ-PXL-471 | cmd:cel.move | deliberate-difference, decided in `structure/cels.md` §7 (copy is independent); Ctrl-drag key ADR-0462 |
| Tilemap cel | REQ-PXL-570, REQ-PXL-571 | cmd:tilemap.create | specified |
| Tilemap Draw Pixels and Draw Tiles | REQ-PXL-575 | cmd:tilemap.set_edit_mode, cmd:tilemap.set_cells | specified |
| Tileset Manual, Auto, Stack | REQ-PXL-564, REQ-PXL-565 | cmd:tileset.write_tile | specified (`tilemaps/tilesets.md` §4.2) |
| Tile 0 is empty | REQ-PXL-560, REQ-PXL-565 | cmd:tileset.create | specified |
| Tile flip and rotate bits | REQ-PXL-568, INV-PXL-406 | cmd:tilemap.set_cells | deliberate-difference ADR-0464 (rotation as flag combination) |
| Tileset base index | REQ-PXL-563 | cmd:tileset.set_properties | deliberate-difference ADR-0464 (export offset) |
| Tile removal and compaction | REQ-PXL-566 | cmd:tileset.remove_unused | specified |
| Tileset in use refusal | REQ-PXL-562 | cmd:tileset.delete | specified |
| Tag from and to, creation from range | REQ-PXL-490, REQ-PXL-491 | cmd:tag.create | specified (F2 Loop default in `timeline/behaviour.md` §2) |
| Tag direction Forward, Reverse, Ping-pong | REQ-PXL-493 | cmd:tag.set_properties | specified |
| Tag Ping-pong reverse | REQ-PXL-493 | cmd:tag.set_properties | deliberate-difference ADR-0463 (end frames not repeated) |
| Tag repeat count | REQ-PXL-494, REQ-PXL-531 | cmd:tag.set_properties | specified (`animation/references.md` §3); deliberate-difference ADR-0463 superseded by ADR-0488 (0 unbounded in play, one cycle in export) |
| Tag colour and user data | REQ-PXL-403, REQ-PXL-494 | cmd:tag.set_properties | deliberate-difference ADR-0463 (default black) |
| Slices and bounds | REQ-PXL-500, REQ-PXL-501 | cmd:slice.create, cmd:slice.set_key | specified |
| Slice keys per frame | REQ-PXL-500, REQ-PXL-502 | cmd:slice.set_key, cmd:slice.delete_key | specified (decision ADR-0465 for later keys) |
| Slice hidden key (zero size) | REQ-PXL-501 | cmd:slice.set_key | specified |
| Nine-slice centre | REQ-PXL-501 | cmd:slice.set_key | specified (relative centre, ADR-0465) |
| Slice pivot | REQ-PXL-501 | cmd:slice.set_key | specified (inside bounds, ADR-0465) |
| Slice user data and name | REQ-PXL-503 | cmd:slice.set_properties | specified (unique names, ADR-0465) |
| Pixel grid | REQ-PXL-510 | cmd:grid.set | specified (cell 1 grid, `grid-guides.md` §1.1) |
| Custom grid and default | REQ-PXL-510 | cmd:grid.set, cmd:grid.reset | specified (default in ADR-0465) |
| Snap to grid and guides | REQ-PXL-512 | qry:grid.snap | specified (ADR-0465 tolerance) |
| Guides create, move, delete | REQ-PXL-511 | cmd:guide.create, cmd:guide.move, cmd:guide.delete | specified |
| Onion skin on and range | REQ-PXL-540, REQ-PXL-541 | cmd:onion.set, qry:onion.get | specified |
| Onion skin tint (red before, blue after) | REQ-PXL-545 | cmd:onion.set | specified (defaults in `timeline/onion-skin.md` §1.1) |
| Onion skin opacity, blend, loop tag | REQ-PXL-542, REQ-PXL-543, REQ-PXL-545 | qry:onion.plan | deliberate-difference ADR-0466 (onion composite of §3 of `timeline/onion-skin.md`) |
| Playback scopes, play once, tag cycles | REQ-PXL-530, REQ-PXL-531, REQ-PXL-532, REQ-PXL-553 | cmd:frame.play, qry:frame.playback_at | deliberate-difference ADR-0466 (loop section is a tag); sprite-tag sequence is ANI's (ADR-0488, AC-PXL-531.2) |
| Preview windows | REQ-PXL-534 | qry:frame.playback_at, cmd:frame.play | deliberate-difference ADR-0466 (preview is a view of the visible layers, `timeline/playback.md` §10) |
| Seek to frame | REQ-PXL-533 | cmd:frame.seek | specified |
| F2 tag names | REQ-PXL-554 | cmd:tag.create | deliberate-difference, decided in `timeline/behaviour.md` §4.1 (first unused Loop name) |
| Timeline selection, drag move or copy | REQ-PXL-550, REQ-PXL-551, REQ-PXL-552 | cmd:frame.move, cmd:frame.duplicate, cmd:cel.move | deliberate-difference ADR-0462 (Ctrl-drag copies) |
| User data on every entity | REQ-PXL-403 | cmd:sprite.set_properties, cmd:frame.set_user_data | specified |
| Undo of every structure command | REQ-PXL-401, REQ-PXL-420 | all cmd:sprite, cmd:frame, cmd:layer, cmd:cel | specified |
