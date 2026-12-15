# Translation report (9 files)

Definitions emitted: 383; types emitted: 1776; holes: 391 (99 of them are AC and INV claims whose criterion is prose).

## Per area

| area | files | sections | definitions | holes (all) | holes (claims) | lang | spec | tr |
|---|---|---|---|---|---|---|---|---|
| editor/pixel-editor | 9 | AC 92, INV 7, REQ 63, TEST 61, block 16, cmd 40, limit 29, qry 13, type 58, type_inline 15 | 383 | 391 | 99 | 0 | 247 | 45 |

## Holes by reason: Noema-language gaps

| reason | holes | distinct units | first example |
|---|---|---|---|

## Holes by reason: Specification gaps

| reason | holes | distinct units | first example |
|---|---|---|---|
| spec.unknown-function:document_of | 33 | 33 | $cmd.cel.set_properties.when.2 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:sprite.exists | 13 | 13 | $qry.cel.get.when.1 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:sprite_of | 11 | 10 | $cmd.cel.set_properties.when.3 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:sprite.frame_count | 10 | 6 | $cmd.frame.create.when.3 (editor/pixel-editor/structure/frames.md) |
| spec.unknown-function:layer.exists | 6 | 6 | $cmd.layer.delete.when.2 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.is_locked | 6 | 6 | $cmd.cel.set_properties.when.8 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:id.exhausted | 5 | 5 | $cmd.layer.create.when.11 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:sprite.authored_pixels | 5 | 5 | $cmd.cel.unlink.when.6 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:layer.to_background | 4 | 1 | $cmd.layer.convert_background.when.4 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:slice.exists | 4 | 4 | $cmd.slice.set_key.when.3 (editor/pixel-editor/structure/slices.md) |
| spec.unknown-function:sprite.cel_count | 4 | 4 | $cmd.cel.create.when.9 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:layer.count | 3 | 3 | $cmd.layer.create.when.6 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.placement_invalid | 3 | 3 | $cmd.layer.create.when.10 (editor/pixel-editor/structure/layers.md) |
| spec.ill-typed:adt-SpriteName--vs-str | 2 | 2 | $cmd.sprite.create.when.3 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:cel.layer_is_image | 2 | 2 | $cmd.cel.create.when.6 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:frame.range_has_locked_cel | 2 | 2 | $cmd.frame.move.when.6 (editor/pixel-editor/structure/frames.md) |
| spec.unknown-function:frame.splits_tag | 2 | 2 | $cmd.frame.move.when.5 (editor/pixel-editor/structure/frames.md) |
| spec.unknown-function:frame_range.size | 2 | 2 | $cmd.frame.delete.when.4 (editor/pixel-editor/structure/frames.md) |
| spec.unknown-function:guide.position_out | 2 | 2 | $cmd.guide.create.when.3 (editor/pixel-editor/structure/grid-guides.md) |
| spec.unknown-function:layer.is_background | 2 | 2 | $cmd.layer.duplicate.when.5 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.name_invalid | 2 | 2 | $cmd.layer.create.when.3 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.placement_group_not_group | 2 | 2 | $cmd.layer.create.when.5 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:slice.bounds_invalid | 2 | 2 | $cmd.slice.create.when.6 (editor/pixel-editor/structure/slices.md) |
| spec.unknown-function:slice.nine_slice_invalid | 2 | 2 | $cmd.slice.create.when.7 (editor/pixel-editor/structure/slices.md) |
| spec.unknown-function:slice.pivot_invalid | 2 | 2 | $cmd.slice.create.when.8 (editor/pixel-editor/structure/slices.md) |
| spec.unknown-function:tag.exists | 2 | 2 | $cmd.tag.delete.when.3 (editor/pixel-editor/structure/tags.md) |
| spec.unknown-function:with_sprites | 2 | 2 | $sprite.with_sprite (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-type:TagInfo | 2 | 2 | qry:tag.list (editor/pixel-editor/structure/tags.md) |
| spec.ill-typed:adt-TagName--vs-str | 1 | 1 | $cmd.tag.create.when.4 (editor/pixel-editor/structure/tags.md) |
| spec.ill-typed:adt-type:ReplicaId--vs-u64 | 1 | 1 | $cmd.sprite.create.when.6 (editor/pixel-editor/structure/sprite.md) |
| spec.ill-typed:int-vs-adt-type:PaletteIndex | 1 | 1 | $gen.PixelValue (editor/pixel-editor/structure/sprite.md) |
| spec.ill-typed:u64-vs-adt-type:ReplicaId | 1 | 1 | $sprite.ids_exhausted (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:alloc.advance | 1 | 1 | $sprite.created_state (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:alloc.sequence | 1 | 1 | $sprite.created_ids (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:canvas.new_width | 1 | 1 | $cmd.sprite.resize_canvas.when.3 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:cel.any_target_other_layer | 1 | 1 | $cmd.cel.link.when.5 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.any_target_refused | 1 | 1 | $cmd.cel.link.when.6 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.cells_layer_locked | 1 | 1 | $cmd.cel.delete.when.5 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.cells_missing | 1 | 1 | $cmd.cel.delete.when.3 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.count_after_link | 1 | 1 | $cmd.cel.link.when.7 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.create_ids_exhausted | 1 | 1 | $cmd.cel.create.when.12 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.destination_occupied | 1 | 1 | $cmd.cel.move.when.4 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.destination_same_tileset | 1 | 1 | $cmd.cel.move.when.6 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.exists_at | 1 | 1 | $cmd.cel.create.when.5 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.frame_missing | 1 | 1 | $qry.cel.list.when.3 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.is_linked | 1 | 1 | $cmd.cel.unlink.when.4 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.is_tilemap | 1 | 1 | $cmd.cel.link.when.4 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.layer_missing | 1 | 1 | $qry.cel.list.when.2 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.link_ids_exhausted | 1 | 1 | $cmd.cel.link.when.9 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.list_of | 1 | 1 | $qry.cel.list.out.4 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.move_ids_exhausted | 1 | 1 | $cmd.cel.move.when.10 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.move_layer_locked | 1 | 1 | $cmd.cel.move.when.7 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.patch_opacity_out | 1 | 1 | $cmd.cel.set_properties.when.5 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.patch_position_out | 1 | 1 | $cmd.cel.set_properties.when.4 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.patch_user_data_invalid | 1 | 1 | $cmd.cel.set_properties.when.7 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.patch_z_index_out | 1 | 1 | $cmd.cel.set_properties.when.6 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.position_out | 1 | 1 | $cmd.cel.create.when.8 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.query_resolves | 1 | 1 | $qry.cel.get.when.2 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:cel.size_invalid | 1 | 1 | $cmd.cel.create.when.7 (editor/pixel-editor/structure/cels.md) |
| spec.unknown-function:finite | 1 | 1 | $qry.grid.snap.when.2 (editor/pixel-editor/structure/grid-guides.md) |
| spec.unknown-function:flags.derived | 1 | 1 | $cmd.layer.create.when.4 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:flags.reference | 1 | 1 | $cmd.layer.create.when.7 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:frame.create_ids_exhausted | 1 | 1 | $cmd.frame.create.when.9 (editor/pixel-editor/structure/frames.md) |
| spec.unknown-function:frame.created_pixels | 1 | 1 | $cmd.frame.create.when.8 (editor/pixel-editor/structure/frames.md) |
| spec.unknown-function:frame.duplicate_ids_exhausted | 1 | 1 | $cmd.frame.duplicate.when.9 (editor/pixel-editor/structure/frames.md) |
| spec.unknown-function:frame.duration_out | 1 | 1 | $cmd.frame.create.when.4 (editor/pixel-editor/structure/frames.md) |
| spec.unknown-function:frame.exists_in_sprite | 1 | 1 | $qry.slice.list.when.2 (editor/pixel-editor/structure/slices.md) |
| spec.unknown-function:frame.list_of | 1 | 1 | $qry.frame.list.out.2 (editor/pixel-editor/structure/frames.md) |
| spec.unknown-function:frame.range_last_outside | 1 | 1 | $cmd.tag.create.when.5 (editor/pixel-editor/structure/tags.md) |
| spec.unknown-function:frame.user_data_invalid | 1 | 1 | $cmd.frame.set_user_data.when.4 (editor/pixel-editor/structure/frames.md) |
| spec.unknown-function:grid.cell_out | 1 | 1 | $cmd.grid.set.when.3 (editor/pixel-editor/structure/grid-guides.md) |
| spec.unknown-function:grid.of_sprite | 1 | 1 | $qry.grid.get.out.2 (editor/pixel-editor/structure/grid-guides.md) |
| spec.unknown-function:grid.origin_out | 1 | 1 | $cmd.grid.set.when.4 (editor/pixel-editor/structure/grid-guides.md) |
| spec.unknown-function:grid.snap_point | 1 | 1 | $qry.grid.snap.out.3 (editor/pixel-editor/structure/grid-guides.md) |
| spec.unknown-function:guide.create_ids_exhausted | 1 | 1 | $cmd.guide.create.when.6 (editor/pixel-editor/structure/grid-guides.md) |
| spec.unknown-function:guide.line_exists | 1 | 1 | $cmd.guide.create.when.4 (editor/pixel-editor/structure/grid-guides.md) |
| spec.unknown-function:guide.position_of | 1 | 1 | $cmd.guide.move.when.5 (editor/pixel-editor/structure/grid-guides.md) |
| spec.unknown-function:guide.position_taken_by_other | 1 | 1 | $cmd.guide.move.when.6 (editor/pixel-editor/structure/grid-guides.md) |
| spec.unknown-function:guide.sorted_list | 1 | 1 | $qry.guide.list.out.2 (editor/pixel-editor/structure/grid-guides.md) |
| spec.unknown-function:layer.any_is_background | 1 | 1 | $cmd.layer.group.when.5 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.any_member_locked | 1 | 1 | $cmd.layer.group.when.8 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.any_missing | 1 | 1 | $cmd.layer.group.when.2 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.exists_in_sprite | 1 | 1 | $qry.layer.get.when.2 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.group_or_child_locked | 1 | 1 | $cmd.layer.ungroup.when.4 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.has_duplicate_ids | 1 | 1 | $cmd.layer.group.when.4 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.is_group | 1 | 1 | $cmd.layer.ungroup.when.3 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.is_image | 1 | 1 | $cmd.layer.convert_background.when.3 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.node_with_user_data | 1 | 1 | $qry.layer.get.out.3 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.parents_differ | 1 | 1 | $cmd.layer.group.when.3 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.patch_breaks_background | 1 | 1 | $cmd.layer.set_properties.when.5 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.patch_empty | 1 | 1 | $cmd.layer.set_properties.when.4 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.patch_name_invalid | 1 | 1 | $cmd.layer.set_properties.when.3 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.patch_sets_reference_true | 1 | 1 | $cmd.layer.set_properties.when.6 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.patch_sets_tileset | 1 | 1 | $cmd.layer.set_properties.when.7 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.placement_in_subtree | 1 | 1 | $cmd.layer.move.when.4 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.subtree_has_move_lock | 1 | 1 | $cmd.layer.move.when.3 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.tileset_missing | 1 | 1 | $cmd.layer.create.when.8 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.tileset_mode_differs | 1 | 1 | $cmd.layer.create.when.9 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:layer.tree_nodes | 1 | 1 | $qry.layer.tree.out.2 (editor/pixel-editor/structure/layers.md) |
| spec.unknown-function:pixel_buffer.filled | 1 | 1 | $sprite.background_cel (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:slice.count | 1 | 1 | $cmd.slice.create.when.9 (editor/pixel-editor/structure/slices.md) |
| spec.unknown-function:slice.has_key | 1 | 1 | $cmd.slice.delete_key.when.4 (editor/pixel-editor/structure/slices.md) |
| spec.unknown-function:slice.name_in_use | 1 | 1 | $cmd.slice.create.when.4 (editor/pixel-editor/structure/slices.md) |
| spec.unknown-function:slice.name_invalid | 1 | 1 | $cmd.slice.create.when.5 (editor/pixel-editor/structure/slices.md) |
| spec.unknown-function:slice.patch_name | 1 | 1 | $cmd.slice.set_properties.when.5 (editor/pixel-editor/structure/slices.md) |
| spec.unknown-function:slice.patch_name_in_use | 1 | 1 | $cmd.slice.set_properties.when.4 (editor/pixel-editor/structure/slices.md) |
| spec.unknown-function:slice.patch_user_text_bytes | 1 | 1 | $cmd.slice.set_properties.when.6 (editor/pixel-editor/structure/slices.md) |
| spec.unknown-function:sprite.duplicate_ids_exhausted | 1 | 1 | $cmd.sprite.duplicate.when.5 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:sprite.guide_count | 1 | 1 | $cmd.guide.create.when.5 (editor/pixel-editor/structure/grid-guides.md) |
| spec.unknown-function:sprite.has_derived_layer | 1 | 1 | $cmd.sprite.resize_canvas.when.5 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:sprite.has_tileset_or_tilemap | 1 | 1 | $cmd.sprite.resize_canvas.when.4 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:sprite.patch_empty | 1 | 1 | $cmd.sprite.set_properties.when.5 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:sprite.patch_name_invalid | 1 | 1 | $cmd.sprite.set_properties.when.3 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:sprite.patch_pixel_ratio_invalid | 1 | 1 | $cmd.sprite.set_properties.when.4 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:sprite.structure_issues | 1 | 1 | $qry.sprite.validate.out.2 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:tag.count | 1 | 1 | $cmd.tag.create.when.7 (editor/pixel-editor/structure/tags.md) |
| spec.unknown-function:tag.exists_in_sprite | 1 | 1 | $qry.tag.get.when.2 (editor/pixel-editor/structure/tags.md) |
| spec.unknown-function:tag.name_in_use | 1 | 1 | $cmd.tag.create.when.3 (editor/pixel-editor/structure/tags.md) |
| spec.unknown-function:tag.patch_name_in_use | 1 | 1 | $cmd.tag.set_properties.when.4 (editor/pixel-editor/structure/tags.md) |
| spec.unknown-function:tag.patch_name_invalid | 1 | 1 | $cmd.tag.set_properties.when.5 (editor/pixel-editor/structure/tags.md) |
| spec.unknown-function:tag.patch_range_invalid | 1 | 1 | $cmd.tag.set_properties.when.6 (editor/pixel-editor/structure/tags.md) |
| spec.unknown-function:tag.patch_user_text_bytes | 1 | 1 | $cmd.tag.set_properties.when.7 (editor/pixel-editor/structure/tags.md) |
| spec.unknown-function:tag.user_text_bytes | 1 | 1 | $cmd.tag.create.when.6 (editor/pixel-editor/structure/tags.md) |
| spec.unknown-function:user_data.empty | 1 | 1 | $sprite.created_sprite (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-type:SpriteInfo-id-name-size-colour_mode-pixel_ratio-frame_count:-u32-layer_c | 1 | 1 | qry:sprite.info (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-type:frame | 1 | 1 | qry:slice.list (editor/pixel-editor/structure/slices.md) |
| spec.unknown-type:layer_convert_background | 1 | 1 | $gen.LayerConvertBackground (editor/pixel-editor/structure/layers.md) |
| spec.unknown-type:layer_create | 1 | 1 | $gen.LayerCreate (editor/pixel-editor/structure/layers.md) |
| spec.unknown-type:layer_duplicate | 1 | 1 | $gen.LayerDuplicate (editor/pixel-editor/structure/layers.md) |
| spec.unknown-type:layer_move | 1 | 1 | $gen.LayerMove (editor/pixel-editor/structure/layers.md) |
| spec.unknown-type:layer_set_properties | 1 | 1 | $gen.LayerSetProperties (editor/pixel-editor/structure/layers.md) |
| spec.unknown-type:slice_create | 1 | 1 | $gen.SliceCreate (editor/pixel-editor/structure/slices.md) |
| spec.unknown-type:slice_set_key | 1 | 1 | $gen.SliceSetKey (editor/pixel-editor/structure/slices.md) |
| spec.unknown-type:sprite_create | 1 | 1 | $gen.SpriteCreate (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-type:sprite_info | 1 | 1 | $sprite.info_of (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-type:tag_create | 1 | 1 | $gen.TagCreate (editor/pixel-editor/structure/tags.md) |
| spec.unknown-type:tag_set_properties | 1 | 1 | $gen.TagSetProperties (editor/pixel-editor/structure/tags.md) |
| spec.unknown-type:vector | 1 | 1 | $gen.LayerGroup (editor/pixel-editor/structure/layers.md) |

## Holes by reason: Translator gaps

| reason | holes | distinct units | first example |
|---|---|---|---|
| tr.cmd-ok-outcome-not-modelled | 42 | 42 | cmd:cel.set_properties#9 (editor/pixel-editor/structure/cels.md) |
| tr.list-literal | 2 | 2 | $gen.SliceKeyInput (editor/pixel-editor/structure/slices.md) |
| tr.rust-malformed-generic | 1 | 1 | qry:cel.get (editor/pixel-editor/structure/cels.md) |

## Claims whose criterion is prose

| reason | claims |
|---|---|
| spec.criterion-is-prose:property | 66 |
| spec.criterion-is-prose:unit | 14 |
| spec.criterion-is-prose:exhaustive | 11 |
| spec.criterion-is-prose:invariant | 7 |
| spec.criterion-is-prose:round-trip | 1 |
