# Parity matrix, part C: sprite structure, timeline, tilemaps, slices, grid

Owner: PXL (part C). Baseline: pixel editor v1.3.18 (`../baseline.md`). Sources used by this matrix: the pixel editor documentation
pages named in the rows.
Pages that were not readable on 2026-12-07 are named as such; every row that depends on them is `specified` by a decision, marked
`deliberate-difference` or `specified` with its ADR.

## 1. Format

Columns: Feature, pixel editor source, REQ, cmd / qry, Status. Status is `specified` (the file or page agrees with the specification) or
`deliberate-difference` followed by the ADR (the page is silent or the specification chooses differently).

Source codes: **L** Layers page (`https://www.pixel-editor.org/docs/layers/`); **T** Timeline page
(`https://www.pixel-editor.org/docs/timeline/`); **G** Tags page (`https://www.pixel-editor.org/docs/tags/`); **O** Onion Skinning page
(`https://www.pixel-editor.org/docs/onion-skinning/`); **S** Slices page (`https://www.pixel-editor.org/docs/slices/`); **M** Tilemap page
(`https://www.pixel-editor.org/docs/tilemap/`); **silent** no page read states the behaviour.

## 2. Matrix

| Feature | pixel editor source | REQ | cmd / qry | Status |
|---|---|---|---|---|
| Sprite as frames by layers | L | REQ-PXL-400 | qry:sprite.info | specified (`structure/types.md` §1) |
| Sprite creation with background or transparent layer | L (background default for opaque colour; a transparent sprite starts with one empty cel at (Layer 1, frame 1)) | REQ-PXL-497 | cmd:sprite.create | specified (`structure/sprite.md` §1, ADR-1648) |
| Sprite duplicate | silent | REQ-PXL-497 | cmd:sprite.duplicate | specified |
| Canvas size with anchor | silent | REQ-PXL-252 | cmd:image.canvas_size | specified (the command of this row, Undo class `Edit` named `Canvas Size`, stated once; its delegated step is cmd:sprite.resize_canvas with REQ-PXL-496, the only command that changes the canvas offset and reached by the user only through cmd:image.canvas_size (defined once in `color-image/canvas-and-size.md` §2.2), anchor offset and insets decided in `sprite.md` §1) |
| Canvas size limits | silent | REQ-PXL-498 | cmd:sprite.create | specified |
| Pixel ratio | silent (not on read pages) | REQ-PXL-404 | cmd:sprite.set_properties | specified |
| Layer types: image, group, tilemap | L, M | REQ-PXL-412 | cmd:layer.create | specified |
| Background layer (opaque, one, bottom) | L | REQ-PXL-422, REQ-PXL-423 | cmd:layer.convert_background | deliberate-difference ADR-0460 and `structure/layers.md` §3 (fixed opacity, blend and reference; refused conversion; stored colour) |
| Transparent layer | L | REQ-PXL-410 | cmd:layer.create | specified |
| Layer visible | L (Shift+X) | REQ-PXL-416 | cmd:layer.set_properties | specified |
| Layer lock (no editing, no move) | L | REQ-PXL-416 | cmd:layer.set_properties | specified (`locked` as the inverse of Editable; lock table `structure/layers.md` §4.1) |
| Continuous layer | L | REQ-PXL-418, REQ-PXL-441 | cmd:layer.set_properties, cmd:frame.create | specified (`cels.md` §4.2) |
| Prefer linked cels | silent | REQ-PXL-418, REQ-PXL-463 | cmd:layer.set_properties | specified (`cels.md` §4.1) |
| Group layer and collapse | silent | REQ-PXL-421, REQ-PXL-419 | cmd:layer.group, cmd:layer.ungroup, cmd:layer.move | specified (group defaults in `structure/layers.md` §2) |
| Group compositing | silent on order | RAS ADR-0356 (no part-C REQ) | qry:layer.tree | specified (`raster/compositing.md` §8.7; z-index order of groups is REQ-PXL-462) |
| Layer blend modes (19) | silent | REQ-PXL-417 | cmd:layer.set_properties | specified (RAS formulas) |
| Layer opacity | L (layer properties) | REQ-PXL-417 | cmd:layer.set_properties | specified |
| Reference layer | silent | REQ-PXL-424 | cmd:layer.set_properties | deliberate-difference ADR-0461 (export exclusion decided) |
| Duplicate layer | silent (Copy page linked, not readable) | REQ-PXL-414 | cmd:layer.duplicate | specified |
| Move layer | L (linked page; stacking in timeline) | REQ-PXL-419, REQ-PXL-420 | cmd:layer.move | specified |
| Layer user data | silent | REQ-PXL-403 | cmd:layer.set_properties | specified |
| Layer name rules | L (name option) | REQ-PXL-415 | cmd:layer.set_properties | specified |
| Convert layer to tilemap | M (Convert To > Tilemap, active grid) | REQ-PXL-576 | cmd:layer.convert_to_tilemap | specified (algorithm in `tilemaps/tilemap-edit.md` §3) |
| New layer and new frame keys | T (Shift+N, Alt+N) | REQ-PXL-551 | cmd:layer.create, cmd:frame.create | specified (`timeline/index.md` §3) |
| Frame insert, delete, duplicate | T (new frame Alt+N; move and copy linked) | REQ-PXL-440, REQ-PXL-442, REQ-PXL-443 | cmd:frame.create, cmd:frame.delete, cmd:frame.duplicate | specified |
| Frame move and reverse | silent (move page linked) | REQ-PXL-444, REQ-PXL-445 | cmd:frame.move, cmd:frame.reverse | specified (tag rules in `frames.md` §5) |
| Frame duration in milliseconds | silent | REQ-PXL-446 | cmd:frame.set_duration | specified (range 1..=65535 is a decision, ADR-0462) |
| Frame user data | silent | REQ-PXL-447 | cmd:frame.set_user_data | specified |
| Cel per layer and frame | L (cels) | REQ-PXL-468, REQ-PXL-469 | cmd:cel.create, cmd:cel.delete | specified |
| Cel position, opacity | silent | REQ-PXL-460, REQ-PXL-461 | cmd:cel.set_properties | specified |
| Cel z-index | silent | REQ-PXL-462 | cmd:cel.set_properties | deliberate-difference ADR-0458 (group extension for sprites without groups) |
| Linked cels | L (prefer linked) | REQ-PXL-464, REQ-PXL-465, REQ-PXL-467 | cmd:cel.link, cmd:cel.unlink | deliberate-difference ADR-0459 (holder id and re-homing) |
| Move and copy cels | T (linked page); silent on copy semantics | REQ-PXL-470, REQ-PXL-471 | cmd:cel.move | deliberate-difference, decided in `structure/cels.md` §7 (copy is independent); Ctrl-drag key ADR-0462 |
| Tilemap cel | M | REQ-PXL-570, REQ-PXL-571 | cmd:tilemap.create | specified |
| Tilemap Draw Pixels and Draw Tiles | M (Space+Tab) | REQ-PXL-575 | cmd:tilemap.set_edit_mode, cmd:tilemap.set_cells | specified |
| Tileset Manual, Auto, Stack | M (Space+1, +2, +3) | REQ-PXL-564, REQ-PXL-565 | cmd:tileset.write_tile | specified (`tilemaps/tilesets.md` §4.2) |
| Tile 0 is empty | M | REQ-PXL-560, REQ-PXL-565 | cmd:tileset.create | specified |
| Tile flip and rotate bits | silent | REQ-PXL-568, INV-PXL-406 | cmd:tilemap.set_cells | deliberate-difference ADR-0464 (rotation as flag combination) |
| Tileset base index | silent | REQ-PXL-563 | cmd:tileset.set_properties | deliberate-difference ADR-0464 (export offset) |
| Tile removal and compaction | M (Auto removes unused) | REQ-PXL-566 | cmd:tileset.remove_unused | specified |
| Tileset in use refusal | silent | REQ-PXL-562 | cmd:tileset.delete | specified |
| Tag from and to, creation from range | G (New Tag, F2) | REQ-PXL-490, REQ-PXL-491 | cmd:tag.create | specified (F2 Loop default in `timeline/behaviour.md` §2) |
| Tag direction Forward, Reverse, Ping-pong | G | REQ-PXL-493 | cmd:tag.set_properties | specified |
| Tag Ping-pong reverse | G silent | REQ-PXL-493 | cmd:tag.set_properties | deliberate-difference ADR-0463 (end frames not repeated) |
| Tag repeat count | silent | REQ-PXL-494, REQ-PXL-531 | cmd:tag.set_properties | specified (`animation/references.md` §3); deliberate-difference ADR-0463 superseded by ADR-0488 (0 unbounded in play, one cycle in export) |
| Tag colour and user data | G silent on colour | REQ-PXL-403, REQ-PXL-494 | cmd:tag.set_properties | deliberate-difference ADR-0463 (default black) |
| Slices and bounds | S | REQ-PXL-500, REQ-PXL-501 | cmd:slice.create, cmd:slice.set_key | specified |
| Slice keys per frame | S (JSON keys) | REQ-PXL-500, REQ-PXL-502 | cmd:slice.set_key, cmd:slice.delete_key | specified (decision ADR-0465 for later keys) |
| Slice hidden key (zero size) | silent | REQ-PXL-501 | cmd:slice.set_key | specified |
| Nine-slice centre | S | REQ-PXL-501 | cmd:slice.set_key | specified (relative centre, ADR-0465) |
| Slice pivot | S | REQ-PXL-501 | cmd:slice.set_key | specified (inside bounds, ADR-0465) |
| Slice user data and name | S (name and user info), silent on UI | REQ-PXL-503 | cmd:slice.set_properties | specified (unique names, ADR-0465) |
| Pixel grid | silent on read pages | REQ-PXL-510 | cmd:grid.set | specified (cell 1 grid, `grid-guides.md` §1.1) |
| Custom grid and default | silent | REQ-PXL-510 | cmd:grid.set, cmd:grid.reset | specified (default in ADR-0465) |
| Snap to grid and guides | silent | REQ-PXL-512 | qry:grid.snap | specified (ADR-0465 tolerance) |
| Guides create, move, delete | silent | REQ-PXL-511 | cmd:guide.create, cmd:guide.move, cmd:guide.delete | specified |
| Onion skin on and range | O (F3, Configure Timeline) | REQ-PXL-540, REQ-PXL-541 | cmd:onion.set, qry:onion.get | specified |
| Onion skin tint (red before, blue after) | O | REQ-PXL-545 | cmd:onion.set | specified (defaults in `timeline/onion-skin.md` §1.1) |
| Onion skin opacity, blend, loop tag | O (opacity and loop not stated) | REQ-PXL-542, REQ-PXL-543, REQ-PXL-545 | qry:onion.plan | deliberate-difference ADR-0466 (onion composite of §3 of `timeline/onion-skin.md`) |
| Playback scopes, play once, tag cycles | T (linked page), G | REQ-PXL-530, REQ-PXL-531, REQ-PXL-532, REQ-PXL-553 | cmd:frame.play, qry:frame.playback_at | deliberate-difference ADR-0466 (loop section is a tag); sprite-tag sequence is ANI's (ADR-0488, AC-PXL-531.2) |
| Preview windows | T (preview of playback; not described) | REQ-PXL-534 | qry:frame.playback_at, cmd:frame.play | deliberate-difference ADR-0466 (preview is a view of the visible layers, `timeline/playback.md` §10) |
| Seek to frame | T (frame selection, not described) | REQ-PXL-533 | cmd:frame.seek | specified |
| F2 tag names | G (New Tag, F2) | REQ-PXL-554 | cmd:tag.create | deliberate-difference, decided in `timeline/behaviour.md` §4.1 (first unused Loop name) |
| Timeline selection, drag move or copy | T (linked pages; silent on copy key) | REQ-PXL-550, REQ-PXL-551, REQ-PXL-552 | cmd:frame.move, cmd:frame.duplicate, cmd:cel.move | deliberate-difference ADR-0462 (Ctrl-drag copies) |
| User data on every entity | silent | REQ-PXL-403 | cmd:sprite.set_properties, cmd:frame.set_user_data | specified |
| Undo of every structure command | silent (ADR-0152, PER) | REQ-PXL-401, REQ-PXL-420 | all cmd:sprite, cmd:frame, cmd:layer, cmd:cel | specified |

## 3. Re-audit

A new pixel editor release follows `../baseline.md` §5. The rows whose source is **T**, **G**, **O**, **S**, **M** or **L** are re-read first,
because the pages named as linked were not readable on 2026-12-07.
