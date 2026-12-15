# FX errors

Owner: EDIT. Namespaces `fx`, `smart`, `vector`. Every code is a value (contracts §16); a refused command changes nothing. Errors of other owners that these commands return unchanged (`err:layer.*`, `err:sprite.*`, `err:frame.*`, `err:document.not_found`, `err:validate.id_exhausted`, `err:palette.*`) keep their owner's definition.

| Code | Trigger |
|---|---|
| `err:fx.apply_needs_bake` | `cmd:fx.mask_apply` on a Group, Clone or Smart layer; bake it first (`fx-masks.md` §3 rule 9) |
| `err:fx.bake_inexact` | The evaluation hash after a bake differs from the hash before (`fx-bake.md` §2 rule 4) |
| `err:fx.bake_too_many_frames` | More than `limit.fx_bake_frames_max` frames selected |
| `err:fx.clip_chain_too_long` | A clip chain over `limit.fx_mask_chain_max` layers |
| `err:fx.clip_no_base` | `clip_to_below` on the lowest layer of its parent |
| `err:fx.colour_mode_mismatch` | A `ColourRef` of the form that the sprite's colour mode does not accept |
| `err:fx.confirm_required` | A destructive-looking deletion (painted mask) without the confirm flag |
| `err:fx.correction_limit` | A correction cel over `limit.fx_correction_tiles_per_frame_max` tiles |
| `err:fx.eval_area_exceeded` | The evaluation area passes `limit.fx_eval_area_max` or `limit.fx_transform_area_max` |
| `err:fx.index_out_of_range` | A palette index at or above the palette length |
| `err:fx.invalid_index` | A stack index outside `0..=len` |
| `err:fx.invalid_param` | A parameter outside the range of its catalogue row or a malformed record; detail `path` |
| `err:fx.mask_cycle` | A mask source that depends on the layer itself |
| `err:fx.mask_exists` | A mask already on the layer or modifier |
| `err:fx.mask_limit` | The sprite already has `limit.fx_masks_per_sprite_max` masks |
| `err:fx.mask_not_found` | The layer or modifier has no mask |
| `err:fx.mask_source_not_found` | A derived or shared mask source names a missing layer |
| `err:fx.modifier_not_found` | No modifier with that `ModifierId` in the stack |
| `err:fx.no_crop` | `cmd:fx.crop_commit` on a layer with no crop |
| `err:fx.no_drift` | A correction resolution for a tile that has no drift |
| `err:fx.no_selection` | `MaskInit::FromSelection` with an empty selection |
| `err:fx.no_transform` | `cmd:fx.transform_commit` on a layer with no transform |
| `err:fx.not_supported_on_layer` | An effect that the layer kind or colour mode cannot hold (`PaletteRemap` on non-indexed, `Inner` shadow on an unclipped Adjustment layer) |
| `err:fx.preset_limit` | The project already has `limit.fx_presets_per_project_max` presets |
| `err:fx.preset_mode_mismatch` | A preset of one colour mode applied to a sprite of another |
| `err:fx.preset_name_invalid` | A preset name outside 1..=`limit.fx_preset_name_max` bytes or with a control character |
| `err:fx.preset_not_found` | No preset with that id |
| `err:fx.scope_not_applicable` | A bake scope that the layer kind does not allow (`fx-bake.md` §2 rule 2) |
| `err:fx.source_unavailable` | `qry:fx.evaluate` on a layer whose source cannot be produced (a missing cel of a derived layer awaiting its job) |
| `err:fx.stack_empty` | `cmd:fx.preset_save` on a layer with no modifiers |
| `err:fx.stack_full` | The stack already has `limit.fx_modifiers_per_stack_max` modifiers |
| `err:fx.transform_ratio_overflow` | A composed scale ratio term over `limit.fx_transform_ratio_max` |
| `err:fx.transform_unsupported` | A transform on a Tilemap layer |
| `err:fx.unknown_format` | `qry:fx.export_loss` for a format id that no exporter defines |
| `err:fx.unknown_param` | An `FxParamPath` that names no parameter |
| `err:fx.use_bake_detach` | `cmd:fx.bake` on a derived layer; use `cmd:bake.raster_detach` |
| `err:fx.use_override` | A correction on a derived layer; use `cmd:override.pixel_paint` |
| `err:smart.clone_limit` | The source already has `limit.smart_clones_per_source_max` clones |
| `err:smart.cycle` | A clone or content reference that would close a cycle |
| `err:smart.empty_selection` | `cmd:smart.create` with no layers |
| `err:smart.instance_limit` | The sprite already has `limit.smart_instances_per_sprite_max` smart layers |
| `err:smart.link_too_large` | A linked file over `limit.smart_link_bytes_max` bytes |
| `err:smart.link_undecodable` | Linked bytes that the PXL import cannot decode; detail `import_code` |
| `err:smart.locator_invalid` | An absolute, `..`, backslash, NUL, non-https or over-long locator |
| `err:smart.nesting_exceeded` | References nested deeper than `limit.smart_nesting_max` |
| `err:smart.not_a_clone` | A clone command on a layer that is not a clone |
| `err:smart.not_linked` | A link command on a smart layer that is embedded |
| `err:smart.not_smart` | A smart command on a layer that is not a smart layer |
| `err:vector.anchor_limit` | A path or layer over the anchor limits |
| `err:vector.edge_needs_rgba` | `EdgeMode::Coverage` in an indexed sprite |
| `err:vector.font_unresolved` | A text document whose font does not resolve (reported by `qry:vector.get`, refused by `cmd:vector.text_create`) |
| `err:vector.invalid_geometry` | Coordinates beyond `limit.vector_coord_max`, radius over half the side, sides outside 3..=64, a non-finite value, or an empty path |
| `err:vector.invalid_index` | A shape index outside the list |
| `err:vector.invalid_style` | A stroke width outside 1..=`limit.vector_stroke_width_max`, a gradient with unordered stops or more than `limit.vector_gradient_stops_max`, a miter limit of 0 |
| `err:vector.invalid_text` | A text outside the length limits of `text-tool.md` or with a control character other than U+000A |
| `err:vector.not_a_path` | A path operation on a parametric shape |
| `err:vector.shape_limit` | The layer already has `limit.vector_shapes_per_layer_max` shapes |
| `err:vector.shape_locked` | An edit of a locked shape |
| `err:vector.shape_not_found` | No shape with that id |
| `err:vector.wrong_kind` | A vector command on a layer that is not a Vector layer, or a text command on one that is not a Text layer |
