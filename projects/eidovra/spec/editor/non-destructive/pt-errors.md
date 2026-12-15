# Pixel tool errors

Owner: EDIT. Namespaces `font`, `refboard` and `input`. Every code is a value (contracts §16); a refused command changes nothing.

| Code | Trigger |
|---|---|
| `err:font.atlas_too_large` | A glyph larger than the atlas page, or more pages than `limit.font_atlas_pages_max` |
| `err:font.empty_region` | `cmd:font.glyph_from_region` of a region with no ink |
| `err:font.fallback_in_use` | Removing the glyph that is the font fallback |
| `err:font.glyph_limit` | A font past `limit.font_bitmap_glyphs_max` glyphs |
| `err:font.glyph_not_found` | A scalar value that has no glyph in the font |
| `err:font.in_use` | Deleting a font that text settings or text layers reference, without a replacement |
| `err:font.invalid_glyph` | A glyph image, bearing or advance outside its limits |
| `err:font.invalid_metrics` | A metric or kerning value outside its range |
| `err:font.invalid_name` | A font name that is empty, too long or holds a control character |
| `err:font.invalid_scalar` | A scalar value that is a surrogate or above U+10FFFF |
| `err:font.invalid_scale` | A text scale outside 1..=`limit.font_bitmap_scale_max` |
| `err:font.invalid_sheet` | A glyph sheet whose cells do not fit the region or whose cell size is 0 |
| `err:font.kerning_limit` | More than `limit.font_bitmap_kerning_max` kerning pairs |
| `err:font.kind_mismatch` | A glyph of the other kind than the font (`Mono` or `Colour`) |
| `err:font.limit` | More than `limit.font_bitmap_per_project_max` fonts |
| `err:font.name_taken` | A font name already used in the project |
| `err:font.not_found` | A font id that names no font |
| `err:font.text_too_long` | A text over 65,536 scalar values |
| `err:input.binding_limit` | More than `limit.touch_bindings_max` bindings |
| `err:input.duplicate_binding` | Two gesture kinds bound to the same Undo, Redo or ToggleFullscreen action, or two bindings of one kind |
| `err:input.events_not_ordered` | Touch events whose `t_us` decreases |
| `err:input.invalid_curve` | A pressure curve outside the rules of `pt-input.md` §3 rule 4 |
| `err:input.invalid_profile` | A touch profile field outside its range |
| `err:input.too_many_events` | More than `limit.touch_events_max` events |
| `err:input.too_many_values` | More than 4,096 pressure values |
| `err:refboard.board_limit` | More than `limit.refboards_per_project_max` boards |
| `err:refboard.board_not_found` | A board id that names no board |
| `err:refboard.folder_cycle` | A folder move that would make a folder its own ancestor |
| `err:refboard.folder_depth` | A folder nested deeper than 8 levels |
| `err:refboard.folder_limit` | More than `limit.refboard_folders_max` folders |
| `err:refboard.folder_not_found` | A folder id that names no folder of the board |
| `err:refboard.image_too_large` | An image file over `limit.refboard_image_bytes_max` bytes |
| `err:refboard.invalid_arrange` | An arrangement mode with a value out of range |
| `err:refboard.invalid_colour_count` | `max_colours` outside 1..=256 |
| `err:refboard.invalid_crop` | A crop rectangle outside the image |
| `err:refboard.invalid_index` | A reorder index past the item count |
| `err:refboard.invalid_name` | A board, item or folder name that is empty, too long or holds a control character |
| `err:refboard.invalid_position` | A position outside `limit.refboard_coord_max` |
| `err:refboard.invalid_scale` | A scale with a 0 or over-large term |
| `err:refboard.invalid_snap` | A snap grid size outside 1..=1024 |
| `err:refboard.invalid_tag` | A tag that is empty, too long, holds a control character or is not lower case |
| `err:refboard.item_limit` | More than `limit.refboard_items_max` items on a board |
| `err:refboard.item_locked` | A layout edit, replace or remove of a locked item |
| `err:refboard.item_not_found` | An item id that names no item of the board |
| `err:refboard.name_taken` | A board name already used in the project |
| `err:refboard.project_bytes_exceeded` | The project total of board image bytes over the limit |
| `err:refboard.undecodable` | A file that no import decoder reads |
