# Translation report (3 files)

Definitions emitted: 181; types emitted: 1776; holes: 167 (22 of them are AC and INV claims whose criterion is prose).

## Per area

| area | files | sections | definitions | holes (all) | holes (claims) | lang | spec | tr |
|---|---|---|---|---|---|---|---|---|
| editor/pixel-editor | 1 | AC 12, REQ 4, TEST 4, block 5, cmd 5, limit 5, qry 2, type 5 | 58 | 47 | 12 | 0 | 29 | 6 |
| frontend/application-shell | 1 | AC 8, REQ 7, block 1, text_table 8, type 1 | 10 | 18 | 8 | 0 | 8 | 2 |
| raster | 1 | INV 2, block 5, cmd 8, limit 3, qry 4, type 10 | 113 | 102 | 2 | 1 | 89 | 10 |

## Holes by reason: Noema-language gaps

| reason | holes | distinct units | first example |
|---|---|---|---|
| lang.no-unicode-text-primitive:str.first_char | 1 | 1 | $palette.edge_space (raster/palette.md) |

## Holes by reason: Specification gaps

| reason | holes | distinct units | first example |
|---|---|---|---|
| spec.ambiguous-constructor:Sprite | 12 | 11 | $cmd.palette.add.when.2 (raster/palette.md) |
| spec.ambiguous-constructor:Library | 11 | 11 | $cmd.palette.add.when.1 (raster/palette.md) |
| spec.unknown-function:palette.buffer_mode_differs | 6 | 6 | $cmd.palette.add.when.10 (raster/palette.md) |
| spec.unknown-function:palette.buffer_set_mismatch | 6 | 6 | $cmd.palette.add.when.11 (raster/palette.md) |
| spec.unknown-function:palette.payload_map_invalid | 6 | 6 | $cmd.palette.add.when.12 (raster/palette.md) |
| spec.unknown-function:palette.remap_exceeds_bounds | 6 | 6 | $cmd.palette.add.when.3 (raster/palette.md) |
| spec.unknown-function:palette.remap_tile_limit | 6 | 6 | $cmd.palette.add.when.9 (raster/palette.md) |
| spec.unknown-function:palette.remap_unmapped | 6 | 6 | $cmd.palette.add.when.8 (raster/palette.md) |
| spec.view-model-variable-undeclared:State | 6 | 6 | ui:control.terrain.summary (frontend/application-shell/panel-registry.md) |
| spec.unknown-function:palette.length | 5 | 4 | $cmd.palette.add.when.4 (raster/palette.md) |
| spec.unknown-function:document_of | 4 | 4 | $cmd.sprite.delete.when.2 (editor/pixel-editor/structure/sprite.md) |
| spec.free-variable-undeclared:N | 2 | 2 | $cmd.palette.add.when.6 (raster/palette.md) |
| spec.ill-typed:adt-SpriteName--vs-str | 2 | 2 | $cmd.sprite.create.when.3 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:palette.first_removed_refusal | 2 | 1 | $cmd.palette.resize.when.7 (raster/palette.md) |
| spec.unknown-function:palette.format_supported | 2 | 2 | $cmd.palette.import.when.4 (raster/palette.md) |
| spec.unknown-function:palette.growth_hits_transparent | 2 | 2 | $cmd.palette.add.when.7 (raster/palette.md) |
| spec.unknown-function:sprite.exists | 2 | 2 | $qry.sprite.validate.when.1 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:with_sprites | 2 | 2 | $sprite.with_sprite (editor/pixel-editor/structure/sprite.md) |
| spec.ambiguous-constructor:None | 1 | 1 | $cmd.palette.remove.when.7 (raster/palette.md) |
| spec.ambiguous-constructor:Store | 1 | 1 | $is_store_effect (frontend/application-shell/panel-registry.md) |
| spec.call-arity:array.tabulate | 1 | 1 | $palette.default (raster/palette.md) |
| spec.free-variable-undeclared:I | 1 | 1 | $cmd.palette.add.when.5 (raster/palette.md) |
| spec.free-variable-undeclared:J | 1 | 1 | $cmd.palette.remove.when.8 (raster/palette.md) |
| spec.ill-typed:adt-type:PaletteName--vs-str | 1 | 1 | $cmd.palette.library_create.when.1 (raster/palette.md) |
| spec.ill-typed:adt-type:ReplicaId--vs-u64 | 1 | 1 | $cmd.sprite.create.when.6 (editor/pixel-editor/structure/sprite.md) |
| spec.ill-typed:int-vs-adt-type:PaletteIndex | 1 | 1 | $gen.PixelValue (editor/pixel-editor/structure/sprite.md) |
| spec.ill-typed:u64-vs-adt-type:ReplicaId | 1 | 1 | $sprite.ids_exhausted (editor/pixel-editor/structure/sprite.md) |
| spec.ill-typed:u8-vs-adt-type:PaletteIndex | 1 | 1 | $palette.default_entry (raster/palette.md) |
| spec.unknown-function:alloc.advance | 1 | 1 | $sprite.created_state (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:alloc.sequence | 1 | 1 | $sprite.created_ids (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:canvas.new_width | 1 | 1 | $cmd.sprite.resize_canvas.when.3 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:palette.bytes_malformed | 1 | 1 | $cmd.palette.import.when.5 (raster/palette.md) |
| spec.unknown-function:palette.exported_bytes | 1 | 1 | $qry.palette.export.out.4 (raster/palette.md) |
| spec.unknown-function:palette.import_drops_transparent | 1 | 1 | $cmd.palette.import.when.9 (raster/palette.md) |
| spec.unknown-function:palette.import_drops_used_index | 1 | 1 | $cmd.palette.import.when.8 (raster/palette.md) |
| spec.unknown-function:palette.nearest_index | 1 | 1 | $qry.palette.nearest.out.4 (raster/palette.md) |
| spec.unknown-function:palette.no_index_besides | 1 | 1 | $qry.palette.nearest.when.3 (raster/palette.md) |
| spec.unknown-function:palette.of | 1 | 1 | $qry.palette.get.out.3 (raster/palette.md) |
| spec.unknown-function:palette.parsed_length | 1 | 1 | $cmd.palette.import.when.6 (raster/palette.md) |
| spec.unknown-function:palette.parsed_name_invalid | 1 | 1 | $cmd.palette.import.when.7 (raster/palette.md) |
| spec.unknown-function:palette.usage_of | 1 | 1 | $qry.palette.usage.out.3 (raster/palette.md) |
| spec.unknown-function:pixel_buffer.filled | 1 | 1 | $sprite.background_cel (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:sprite.authored_pixels | 1 | 1 | $cmd.sprite.duplicate.when.4 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:sprite.duplicate_ids_exhausted | 1 | 1 | $cmd.sprite.duplicate.when.5 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:sprite.has_derived_layer | 1 | 1 | $cmd.sprite.resize_canvas.when.5 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:sprite.has_tileset_or_tilemap | 1 | 1 | $cmd.sprite.resize_canvas.when.4 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:sprite.patch_empty | 1 | 1 | $cmd.sprite.set_properties.when.5 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:sprite.patch_name_invalid | 1 | 1 | $cmd.sprite.set_properties.when.3 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:sprite.patch_pixel_ratio_invalid | 1 | 1 | $cmd.sprite.set_properties.when.4 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:sprite.structure_issues | 1 | 1 | $qry.sprite.validate.out.2 (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-function:user_data.empty | 1 | 1 | $sprite.created_sprite (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-type:SpriteInfo-id-name-size-colour_mode-pixel_ratio-frame_count:-u32-layer_c | 1 | 1 | qry:sprite.info (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-type:palette_name_class | 1 | 1 | $gen.PaletteName (raster/palette.md) |
| spec.unknown-type:sprite_create | 1 | 1 | $gen.SpriteCreate (editor/pixel-editor/structure/sprite.md) |
| spec.unknown-type:sprite_info | 1 | 1 | $sprite.info_of (editor/pixel-editor/structure/sprite.md) |
| spec.view-model-variable-undeclared:Status | 1 | 1 | ui:statusbar.app (frontend/application-shell/panel-registry.md) |

## Holes by reason: Translator gaps

| reason | holes | distinct units | first example |
|---|---|---|---|
| tr.cmd-ok-outcome-not-modelled | 13 | 13 | cmd:sprite.create#7 (editor/pixel-editor/structure/sprite.md) |
| tr.list-literal | 2 | 2 | $sprite.layer_for (editor/pixel-editor/structure/sprite.md) |
| tr.array-higher-order:array.any | 1 | 1 | $saving (frontend/application-shell/panel-registry.md) |
| tr.qualified-term-in-expression | 1 | 1 | $palette.new (raster/palette.md) |
| tr.template-placeholder | 1 | 1 | ui:statusbar.jobs (frontend/application-shell/panel-registry.md) |

## Claims whose criterion is prose

| reason | claims |
|---|---|
| spec.criterion-is-prose:property | 10 |
| spec.criterion-is-prose:unit | 5 |
| spec.criterion-is-prose:ui-interaction | 3 |
| spec.criterion-is-prose:invariant | 2 |
| spec.criterion-is-prose:exhaustive | 1 |
| spec.criterion-is-prose:static-analysis | 1 |
