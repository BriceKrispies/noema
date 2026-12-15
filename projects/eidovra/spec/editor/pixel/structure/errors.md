# Error codes of the sprite structure (part C)

Owner: PXL (part C). Each code is defined by a table row whose first cell is the identifier in backticks
(`traceability/identifiers.md` §3.2). Every command and query lists the codes it can return in its `Errors` field.
Errors are values: an error leaves the state unchanged (`contracts.md` §4, §16). The `details` payload of each error is
the typed variant of the owner's error enum; the code is the stable string.

Codes of drawing, brushes and colour are in `../tools/errors.md` (part A). `err:document.not_found` is defined by DATA
(`_interfaces.md` Consumes).

## 1. sprite

| Code | Meaning | Returned by |
|---|---|---|
| `err:sprite.not_found` | No sprite with the id in the document, or the document holds no such sprite. | every `sprite.*`, `qry:sprite.*` and every command naming a sprite |
| `err:sprite.invalid_size` | Width or height outside 1..=65535, or area above 16,777,216 (REQ-PXL-498). | `sprite.create`, `sprite.resize_canvas` |
| `err:sprite.in_use` | The sprite is the target of a `Reject` reference of `data-model/references.md` (R12 a `PixelSurface` sprite, R14 a `RenderBinding`, R38 an export profile source); `details.referrers` lists them. | `sprite.delete` |
| `err:sprite.invalid_name` | Name outside 1..=128 bytes or containing a control character. | `sprite.create`, `sprite.duplicate`, `sprite.set_properties` |
| `err:sprite.invalid_pixel_ratio` | A pixel ratio component is 0. | `sprite.create`, `sprite.set_properties` |
| `err:sprite.invalid_property` | A patch with no field, or a field of the wrong type. | `sprite.set_properties` |
| `err:sprite.pixel_budget_exceeded` | The authored pixel total would exceed 67,108,864 (REQ-PXL-499). | every command that adds pixels: `cel.create`, `cel.unlink`, `cel.move` (copy), `frame.create`, `frame.duplicate`, `layer.duplicate`, `layer.convert_background`, `layer.convert_to_tilemap`, `sprite.create`, `sprite.duplicate`, `tileset.create`, `tileset.write_tile` |
| `err:sprite.corrupt_structure` | A decoded sprite violates INV-PXL-400 to INV-PXL-404, 407 or 408; reported when the cel index cannot be rebuilt. | decoding, `qry:sprite.validate` |

The former sprite-wide count code is withdrawn: the cel count is `err:cel.limit_exceeded`, the frame count `err:frame.limit_exceeded`,
and the pixel total `err:sprite.pixel_budget_exceeded` (`structure/sprite.md` REQ-PXL-499).

## 2. frame

| Code | Meaning | Returned by |
|---|---|---|
| `err:frame.not_found` | No frame with the id in the sprite. | frame, cel, tag, slice and timeline commands naming a frame |
| `err:frame.invalid_index` | An index outside `0..=len` (insert) or `0..=(len - block)` (move). | `frame.create`, `frame.duplicate`, `frame.move` |
| `err:frame.invalid_range` | An empty range, a range outside `0..len`, or a reverse range of one frame. | `frame.delete`, `frame.duplicate`, `frame.move`, `frame.reverse`, `frame.set_duration`, `tag.create`, `tag.set_properties` |
| `err:frame.invalid_count` | A count outside 1..=256. | `frame.create`, `frame.duplicate` |
| `err:frame.invalid_duration` | A duration of 0 or above 65535 milliseconds. | `frame.create`, `frame.set_duration` |
| `err:frame.invalid_property` | A user data value outside its limits, or a range given where one frame is required. | `frame.set_user_data` |
| `err:frame.last_frame` | The deletion would leave the sprite without a frame. | `frame.delete` |
| `err:frame.limit_exceeded` | More than 65535 frames. | `frame.create`, `frame.duplicate` |
| `err:frame.splits_tag` | A move or reverse would separate one end of a tag from the other (`frames.md` §5). | `frame.move`, `frame.reverse` |
| `err:frame.empty_scope` | A playback scope with no frame. | `qry:frame.playback_at` |
| `err:frame.not_in_scope` | A seek to a frame outside the playback scope. | `frame.seek` |

## 3. layer

| Code | Meaning | Returned by |
|---|---|---|
| `err:layer.not_found` | No layer with the id in the sprite. | every layer command and cel commands naming a layer |
| `err:layer.invalid_name` | Name outside 1..=128 bytes, empty after trimming, or with a control character. | `layer.create`, `layer.group`, `layer.set_properties` |
| `err:layer.invalid_property` | A property value outside its range, or a patch with no field. | `layer.set_properties`, `layer.create` |
| `err:layer.invalid_placement` | A placement names a layer that is not a sibling, a duplicate id in a group list, or a non-group parent. | `layer.create`, `layer.duplicate`, `layer.move`, `layer.group` |
| `err:layer.last_layer` | The deletion would leave the sprite without a layer. | `layer.delete` |
| `err:layer.limit_exceeded` | More than 4096 layers, or more than 1024 ids in one group command. | `layer.create`, `layer.duplicate`, `layer.group` |
| `err:layer.locked` | The layer is locked; the command edits it or moves it. | layer, cel and tilemap commands |
| `err:layer.not_group` | The target is not a group. | `layer.create`, `layer.move`, `layer.ungroup` |
| `err:layer.not_image` | The target is a group or a tilemap layer where an image layer is required. | `layer.convert_background`, `layer.convert_to_tilemap` |
| `err:layer.mixed_parents` | Layers to group do not share one parent. | `layer.group` |
| `err:layer.cycle` | A move would place a group inside its own subtree. | `layer.move` |
| `err:layer.background_exists` | A second background layer would be created or converted. | `layer.duplicate`, `layer.convert_background` |
| `err:layer.background_must_be_root` | The background must be a top-level layer. | `layer.duplicate`, `layer.convert_background` |
| `err:layer.background_immovable` | The background layer cannot be moved or grouped. | `layer.move`, `layer.group`, `layer.convert_to_tilemap` |
| `err:layer.background_fixed_property` | A property patch for the background sets opacity other than 255 or blend other than Normal or reference; or a conversion to background of a layer that is not already opaque, Normal and not reference. | `layer.set_properties`, `layer.convert_background` |
| `err:layer.linked_cels_present` | The layer holds linked cels, so it cannot be converted to a tilemap layer (`tilemaps/tilemap-edit.md` §3). | `layer.convert_to_tilemap` |
| `err:layer.reference_requires_image` | The reference flag is set on a non-image layer. | `layer.create`, `layer.set_properties` |
| `err:layer.tileset_change_refused` | A patch names a different tileset for a tilemap layer. | `layer.set_properties` |
| `err:layer.tileset_not_found` | A tilemap layer names a tileset not in the sprite. | `layer.create` |
| `err:layer.tileset_mode_mismatch` | The tileset's colour mode differs from the sprite's. | `layer.create` |

The codes of `cmd:layer.merge_down` (`err:layer.merge_no_target`, `err:layer.merge_hidden`, `err:layer.merge_reference` and `err:layer.merge_derived`) are defined once, in `classic-gaps/layer-merge.md` §5, and are not repeated here; that command also returns `err:layer.locked` and `err:layer.not_image` from this table. This resolves DEF-PXL-R8-781.

## 4. cel

| Code | Meaning | Returned by |
|---|---|---|
| `err:cel.not_found` | No cel with the id, or no cel at the named crossing. | cel commands and `qry:cel.get` |
| `err:cel.exists` | A cel already occupies the crossing, or a link would replace pixels that other cels show. | `cel.create`, `cel.link`, `cel.move`, `tilemap.create` |
| `err:cel.invalid_position` | A position component outside `-65536..=65536`. | `cel.create`, `cel.set_properties`, `tilemap.create` |
| `err:cel.invalid_opacity` | Opacity outside 0..=255. | `cel.set_properties` |
| `err:cel.invalid_z_index` | Z-index outside -32768..=32767. | `cel.set_properties` |
| `err:cel.invalid_property` | A user data value outside its limits. | `cel.set_properties` |
| `err:cel.invalid_size` | Image cel width or height outside 1..=65535, or area above 16,777,216. | `cel.create` |
| `err:cel.limit_exceeded` | More than 1,000,000 cels, 65536 link targets, or 100000 deletion cells. | `cel.create`, `cel.link`, `cel.unlink`, `cel.move` |
| `err:cel.wrong_layer_kind` | The content kind does not match the layer kind (image on a group or tilemap layer, tilemap cel on an image layer). | `cel.create`, `cel.move` |
| `err:cel.tileset_mismatch` | A tilemap cel is moved or copied to a tilemap layer whose tileset is not the cel's tileset. | `cel.move` |
| `err:cel.link_source_not_image` | The link source has no pixels of its own. | `cel.link` |
| `err:cel.link_cross_layer` | A link target is on another layer. | `cel.link` |
| `err:cel.unlink_not_linked` | The cel is not linked, or is the image holder of its group. | `cel.unlink` |

## 5. tag

| Code | Meaning | Returned by |
|---|---|---|
| `err:tag.not_found` | No tag with the id. | `tag.delete`, `tag.set_properties`, `tag.get`, `qry:tag.get`, `frame.play` with a tag scope |
| `err:tag.name_taken` | Another tag has the name. | `tag.create`, `tag.set_properties` |
| `err:tag.invalid_name` | Name outside 1..=64 bytes. | `tag.create`, `tag.set_properties` |
| `err:tag.invalid_property` | A repeat, direction, colour or user data value outside its type, or a decoder field beyond the type's range. | `tag.create`, `tag.set_properties` |
| `err:tag.limit_exceeded` | More than 1024 tags. | `tag.create` |

## 6. slice

| Code | Meaning | Returned by |
|---|---|---|
| `err:slice.not_found` | No slice with the id. | slice commands |
| `err:slice.key_not_found` | No key of the slice at the frame. | `slice.delete_key`, `slice.copy`, `slice.move` |
| `err:slice.name_taken` | Another slice has the name. | `slice.create`, `slice.set_properties` |
| `err:slice.invalid_name` | Name outside 1..=128 bytes. | `slice.create`, `slice.set_properties` |
| `err:slice.invalid_bounds` | Bounds of size zero for a non-hidden key, or a hidden key carrying nine-slice or pivot. | `slice.create`, `slice.set_key`, `slice.paste`, `slice.duplicate`, `slice.move` |
| `err:slice.invalid_nine_slice` | Centre rectangle outside the bounds or of size zero. | `slice.create`, `slice.set_key` |
| `err:slice.invalid_pivot` | Pivot outside the bounds rectangle. | `slice.create`, `slice.set_key` |
| `err:slice.invalid_property` | A colour or user data value outside its type. | `slice.set_properties` |
| `err:slice.limit_exceeded` | More than 4096 slices. | `slice.create`, `slice.paste`, `slice.duplicate` |
| `err:slice.empty_selection` | A copy, duplicate or move names no slice (`classic-gaps/slice-ops.md`). | `slice.copy`, `slice.duplicate`, `slice.move` |
| `err:slice.clipboard_empty` | A paste while the slice clipboard holds nothing (`classic-gaps/slice-ops.md`). | `slice.paste` |

## 7. tileset

| Code | Meaning | Returned by |
|---|---|---|
| `err:tileset.not_found` | No tileset with the id. | tileset and tilemap commands |
| `err:tileset.name_taken` | Another tileset has the name. | `tileset.create`, `tileset.set_properties`, `layer.convert_to_tilemap` |
| `err:tileset.invalid_name` | Name outside 1..=128 bytes. | `tileset.create`, `tileset.set_properties` |
| `err:tileset.invalid_tile_size` | Tile width or height outside 1..=256. | `tileset.create` |
| `err:tileset.invalid_property` | A base index outside 0..=65535, or a patch field of the wrong type, or a tile size in a patch. | `tileset.set_properties` |
| `err:tileset.in_use` | A tilemap layer references the tileset. | `tileset.delete` |
| `err:tileset.tile_not_found` | The tile index is not in the tileset. | `tileset.write_tile`, `qry:tileset.tile` |
| `err:tileset.empty_tile_write` | A write to tile 0. | `tileset.write_tile` |
| `err:tileset.tile_size_mismatch` | Pixels of a different size than the tileset's tile size. | `tileset.write_tile` |
| `err:tileset.cell_required` | `write_tile` in `Auto` or `Stack` without the cell to re-point (`tilesets.md` §5.1). | `tileset.write_tile` |
| `err:tileset.cell_not_allowed` | `write_tile` in `Manual` with a cell. | `tileset.write_tile` |
| `err:tileset.limit_exceeded` | More than 256 tilesets, 65536 tiles in one tileset, or more than 16,777,216 pixels of tile area in one tileset (`tilesets.md` §11). | `tileset.create`, `tileset.write_tile`, `layer.convert_to_tilemap` |

## 8. tilemap

| Code | Meaning | Returned by |
|---|---|---|
| `err:tilemap.not_found` | No tilemap with the id. | tilemap commands and queries |
| `err:tilemap.wrong_layer_kind` | The layer is not a tilemap layer. | `tilemap.create` |
| `err:tilemap.invalid_size` | Width or height outside 1..=4096, or product above 16,777,216. | `tilemap.create`, `tilemap.resize` |
| `err:tilemap.limit_exceeded` | A tilemap-wide limit would be exceeded, or a `set_cells` call has more than 16,777,216 cells (the per-call limit, `tilemap-edit.md` §8). | `tilemap.create`, `tilemap.resize`, `tilemap.set_cells` |
| `err:tilemap.out_of_bounds` | A rect or query outside the tilemap. | `tilemap.set_cells`, `qry:tilemap.cells` |
| `err:tilemap.cell_out_of_range` | A tile cell position of a write outside the tilemap. | `tileset.write_tile` |
| `err:tilemap.cell_count_mismatch` | The cell vector length differs from the rect area. | `tilemap.set_cells` |
| `err:tilemap.tile_index_out_of_range` | A cell index not present in the layer's tileset. | `tilemap.set_cells` |
| `err:tilemap.non_square_transform` | A diagonal flag on a non-square tileset. | `tilemap.set_cells` |
| `err:tilemap.invalid_grid_cell` | The grid cell used for conversion is outside 1..=256. | `layer.convert_to_tilemap` |

## 9. grid, guide and onion

| Code | Meaning | Returned by |
|---|---|---|
| `err:grid.invalid_cell` | Grid cell width or height outside 1..=65535. | `grid.set` |
| `err:grid.invalid_origin` | Grid origin outside `-65536..=65536`. | `grid.set` |
| `err:grid.invalid_point` | A non-finite point given to the snap query. | `qry:grid.snap` |
| `err:guide.not_found` | No guide with the id. | `guide.move`, `guide.delete` |
| `err:guide.invalid_position` | Guide position outside `-65536..=65536`. | `guide.create`, `guide.move` |
| `err:guide.position_taken` | A move onto the position of another guide of the same orientation (`grid-guides.md` §2). | `guide.move` |
| `err:guide.limit_exceeded` | More than 1024 guides. | `guide.create` |
| `err:onion.invalid_range` | `before` or `after` outside 0..=16. | `onion.set` |
