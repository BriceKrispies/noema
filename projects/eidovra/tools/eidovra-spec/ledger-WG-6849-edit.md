# Ledger of slice edit (WG-6849)

Scope: owner brief section 2 (Non-Destructive Editing) in full, and section 8 (Professional Pixel-Art Utilities) except animation painting and timelapse. Files: `spec/editor/non-destructive/fx-*.md`, `pt-*.md`; `spec/raster/dither-brush.md`, `palette-tools.md`, `hardware-profiles.md`, `tools-errors.md`; `spec/frontend/panels/edit-*.md`; `spec/decisions/ADR-1350.md` to `ADR-1368.md`. Change requests to other owners: `requests-WG-6849-edit.md`. No file of `spec/editor/pixel/` was changed; the only edit outside my new files is one paragraph in my own `spec/raster/palette.md` §6.4.

## 1. Owner questions (hard to reverse)

| Id | Question | Options | Recommendation |
|---|---|---|---|
| Q1 | Where does non-destructive layer state live? (ADR-1350) | (a) side table `Sprite.fx` keyed by layer id, layer type unchanged; (b) fields on the PXL `Layer` | (a). Every existing document and parity requirement stays valid and encodes unchanged. Taken provisionally; (b) changes the layer encoding. |
| Q2 | What does a `.classic-sprite` export do with effects, masks, clones, smart objects, vector and text layers? | (a) flatten and report the loss (`qry:fx.export_loss`); (b) write an extension chunk that the reference ignores | (a) for the first release: it keeps the file bytes readable by the reference editor and reports the loss; (b) when the owner wants a lossless round trip of Eidovra projects through `.classic-sprite`. |
| Q3 | Text layers: which fonts? | (a) bundled and project-embedded TrueType only, through the existing text engine (deterministic); (b) also system fonts | (a). System fonts differ per host and break determinism (contracts §10); bitmap fonts cover the pixel-art case. |
| Q4 | Linked smart objects: what locators and who reads files? | (a) project-relative paths and https only, read only by the boundary adapter, bytes passed in the command (ADR-1356); (b) any path | (a). A saved project must never make the core read an absolute or foreign path. |
| Q5 | Saved-format additions: `Sprite.cycles`, `Sprite.palette_policy`, `Sprite.hardware`, `Sprite.fx`, `Project.{fx_presets, bitmap_fonts, reference_boards, dither_tiles, hw_profiles}` | (a) all omitted when empty, one schema bump with a migration (request row 8); (b) one table per feature with separate versions | (a). Old projects encode byte for byte the same. |
| Q6 | Mask layers: are they ordinary layers or outside the tree? (ADR-1353) | (a) a `Mask { owner }` kind outside the layer tree; (b) ordinary hidden layers | (a). Existing tools paint them without a new tool; flatten and export see no extra layer. |
| Q7 | Built-in console data (NES `nes-2c02` master palette and the other 10 profiles) | (a) bundled as data tables in the spec with a source note per value; (b) loaded from user files | (a). The values are facts about hardware, not content of a licensed work; the owner should confirm the palette values against a primary reference before release. |
| Q8 | Pressure and touch preferences stored as `Preferences.input` (ADR-1368) | (a) one record with fixed fields; (b) scalar preference keys per field | (a). A curve is a list; a record is read by later versions, so this is hard to reverse. |
| Q9 | Mechanical decision tables for the `fx`, `smart`, `vector`, `dither`, `hw`, `palette`, `font`, `refboard` and `input` commands | (a) prose refusal rules now, tables later; (b) tables now | (a) taken: the refusal rules are exact in prose and every error code is defined; a later pass can convert them. Reversible, listed for the owner's information. |

## 2. Reversible decisions taken

| Id | Decision | Where |
|---|---|---|
| D1 | Evaluation order source, transform, crop, modifiers, corrections, layer mask, clip, composite (ADR-1352) | `fx-model.md` §3 |
| D2 | Indexed opacity is a dithered coverage by the 4 by 4 Bayer rank (ADR-1351) | `fx-model.md` §4 |
| D3 | Transform stored as exact integers: angle in 1/1024 degree, scale as reduced ratio, always resampled from the source (ADR-1354) | `fx-transform.md` |
| D4 | Vector geometry in Fix8; integer flattening and stroking; sin and cos through `libm` (ADR-1357) | `fx-vector.md` |
| D5 | Generated or baked output keeps manual corrections as correction cels with basis hashes; drift is reported and resolved by the user (ADR-1358); derived layers use the existing override system | `fx-bake.md` |
| D6 | Dither tile rank rule: on when `L == 255` or `rank * 256 < L * n` (ADR-1360) | `dither-brush.md` |
| D7 | OKLab Q12 fixed point for ramps, harmonisation, analysis and optimisation (ADR-1361) | `palette-tools.md` |
| D8 | Hardware profiles are data with typed rules; validation reports, snapping is separate (ADR-1364, ADR-1365) | `hardware-profiles.md` |
| D9 | Bitmap font layout, atlas packing and the BMFont text descriptor are pure integer functions (ADR-1366) | `pt-fonts.md` |
| D10 | Reference boards are project assets; presentation is session state; never reach a composite (ADR-1367) | `pt-refboard.md` |
| D11 | Pressure curve and gestures are UI-boundary preferences like the Stabilizer (ADR-1368) | `pt-input.md` |
| D12 | Font editor is a panel set with a requested preset, not a new workspace file | `panels/edit-font-panels.md` |
| D13 | Panel and menu rows are defined in the `edit-*` files; the shell registry is asked to reference them (requests rows 24 and 25) | `panels/edit-*.md` |

## 3. Source never silently destroyed; loss on export

| Rule | Where |
|---|---|
| Source pixels stay intact under effects, transforms, crops and masks until `destructive: true` is passed to a commit command (`err:fx.destructive_required` otherwise) | `fx-transform.md`, `fx-masks.md`, `fx-bake.md` |
| Manual corrections over generated or baked output survive source changes; drift is reported and resolved by the user | `fx-bake.md` §4 |
| Deleting a font or a dither tile that is in use needs a replacement; deleting a painted mask needs `confirm_painted` | `pt-fonts.md`, `dither-brush.md`, `fx-masks.md` |
| Export loss: `qry:fx.export_loss` (effects, masks, clones, smart objects, vector and text) and the cycle loss of REQ-RAS-117 | `fx-bake.md`, `palette-tools.md` |

## 4. Coverage table

Columns: brief bullet, authoritative spec ids, frontend behaviour, MCP command or query, acceptance criteria. MCP tool names are the command names with dots replaced by underscores (`cmd:fx.modifier_add` is `fx_modifier_add`).

### 4.1 Section 2, Non-Destructive Editing

| Brief bullet | Spec ids | Frontend | MCP | Acceptance criteria |
|---|---|---|---|---|
| Adjustment layers | REQ-EDIT-104, REQ-EDIT-101 | `ui:menu.layer.new_adjustment`, `ui:panel.fx_params` (REQ-UI-2102) | `fx_adjustment_create`, `fx_param_set` | AC-EDIT-104.1, AC-EDIT-104.2 |
| Clipping masks | REQ-EDIT-121 | `ui:menu.layer.clip`, `ui:panel.fx_masks` (REQ-UI-2103) | `fx_clip_set`, `fx_clip_chain` | AC-EDIT-121.1, AC-EDIT-121.2 |
| Layer masks | REQ-EDIT-120 | `ui:panel.fx_masks` (REQ-UI-2103), `ui:menu.layer.mask.add` | `fx_mask_create`, `fx_mask_set`, `fx_mask_delete`, `fx_mask_apply`, `fx_mask_get` | AC-EDIT-120.1 to AC-EDIT-120.4 |
| Group masks | REQ-EDIT-122 | `ui:panel.fx_masks` (a group is an active layer) | `fx_mask_create` on a group | AC-EDIT-122.1 |
| Live outlines | REQ-EDIT-105, REQ-EDIT-102 | `ui:panel.fx_stack` (REQ-UI-2100), `ui:panel.fx_params` | `fx_modifier_add` with `Outline` | AC-EDIT-105.1 to AC-EDIT-105.3 |
| Live drop shadows | REQ-EDIT-105 | `ui:panel.fx_stack`, `ui:panel.fx_params` | `fx_modifier_add` with `Shadow` (kind `Drop`) | AC-EDIT-105.1 to AC-EDIT-105.3 |
| Inner and outer shadows | REQ-EDIT-105 | as above | `fx_modifier_add` with `Shadow` (kind `Inner`, `Outer`) | AC-EDIT-105.1 to AC-EDIT-105.3 |
| Gradient maps | REQ-EDIT-106 | `ui:menu.layer.new_adjustment`, `ui:panel.fx_params` | `fx_adjustment_create`, `fx_modifier_add` | AC-EDIT-106.1 |
| Non-destructive colour replacement and palette remapping | REQ-EDIT-106, REQ-EDIT-162 | `ui:panel.fx_params` | `fx_modifier_add` with `ReplaceColor` or `PaletteRemap`; `fx_remap_indices` is applied by palette commands | AC-EDIT-106.2, AC-EDIT-162.1 |
| Non-destructive transformations | REQ-EDIT-130 | `ui:panel.fx_transform` (REQ-UI-2105), `ui:menu.edit.transform_layer` | `fx_transform_set`, `fx_transform_compose`, `fx_transform_commit`, `fx_transform_preview` | AC-EDIT-130.1 to AC-EDIT-130.4 |
| Clone layers | REQ-EDIT-140 | `ui:menu.layer.clone`, `ui:panel.fx_smart` (REQ-UI-2106) | `smart_clone_create`, `smart_clone_set`, `smart_usage` | AC-EDIT-140.1, AC-EDIT-140.2 |
| Embedded smart objects | REQ-EDIT-141 | `ui:menu.layer.convert_to_smart_object`, `ui:panel.fx_smart` | `smart_create`, `smart_duplicate`, `smart_set_frame_map`, `smart_status` | AC-EDIT-141.1 to AC-EDIT-141.3 |
| Externally linked smart objects | REQ-EDIT-142 | `ui:menu.file.place_linked`, `ui:panel.fx_smart` | `smart_link_create`, `smart_link_refresh`, `smart_link_relink`, `smart_embed` | AC-EDIT-142.1 to AC-EDIT-142.3 |
| Reorderable effect and modifier stacks | REQ-EDIT-101 | `ui:panel.fx_stack` (REQ-UI-2100) | `fx_modifier_add`, `fx_modifier_remove`, `fx_modifier_move`, `fx_stack_get` | AC-EDIT-101.1 to AC-EDIT-101.3 |
| Per-effect enablement, opacity and masking | REQ-EDIT-102 | `ui:panel.fx_stack`, `ui:panel.fx_masks` | `fx_modifier_set`, `fx_modifier_set_mask` | AC-EDIT-102.1 to AC-EDIT-102.4 |
| Editable vector layers rasterised pixel-aware | REQ-EDIT-150 | `ui:menu.layer.new_vector`, `ui:panel.vector_inspector` (REQ-UI-2108) | `vector_layer_create`, `vector_get` | AC-EDIT-150.1 to AC-EDIT-150.3 |
| Editable geometric shapes | REQ-EDIT-151 | `ui:tool.vector_rect`, `vector_ellipse`, `vector_polygon`, `vector_line`, `vector_pen`, `ui:panel.vector_inspector` | `vector_shape_add`, `vector_shape_set`, `vector_shape_remove`, `vector_shape_reorder`, `vector_path_edit`, `vector_shape_to_path`, `vector_hit_test` | AC-EDIT-151.1 to AC-EDIT-151.3 |
| Editable text layers | REQ-EDIT-152, REQ-EDIT-153 | `ui:menu.layer.new_text`, `ui:panel.vector_inspector` | `vector_text_create`, `vector_text_set` | AC-EDIT-152.1, AC-EDIT-152.2, AC-EDIT-153.1 |
| Non-destructive cropping | REQ-EDIT-131 | `ui:panel.fx_transform` (crop rows) | `fx_crop_set`, `fx_crop_commit`, `fx_crop_outside` | AC-EDIT-131.1 |
| Reusable effect presets | REQ-EDIT-107 | `ui:panel.fx_stack` preset menu | `fx_preset_save`, `fx_preset_apply`, `fx_preset_delete`, `fx_preset_list` | AC-EDIT-107.1 |
| Explicit baking and rasterisation | REQ-EDIT-160 | `ui:menu.layer.rasterize`, `ui:panel.fx_stack` (REQ-UI-2101) | `fx_bake`, `fx_bake_plan` | AC-EDIT-160.1 to AC-EDIT-160.3 |
| Repeated transformations do not degrade | REQ-EDIT-130, INV-EDIT-130 | `ui:panel.fx_transform` (REQ-UI-2105) | `fx_transform_set` | AC-EDIT-130.1, AC-EDIT-130.2, AC-UI-2105.1 |
| Source data intact until a destructive commit | REQ-EDIT-160, REQ-EDIT-161, INV-EDIT-160 to 162 | confirmation choices in `ui:panel.fx_transform`, `fx_masks`, `fx_stack` | `fx_transform_commit`, `fx_crop_commit`, `fx_mask_apply`, `fx_bake` (all need `destructive`) | AC-EDIT-160.1, AC-EDIT-161.1 to AC-EDIT-161.3 |
| Effects respect pixel boundaries, indexed colour, transparency, palette constraints, pixel resolution | REQ-EDIT-102, REQ-EDIT-162, INV-EDIT-102 to 104, ADR-1351 | `ui:panel.fx_stack` grid warnings, menu gating by colour mode | `fx_grid_report`, `fx_evaluate` | AC-EDIT-102.1 to AC-EDIT-102.4, AC-EDIT-162.1 |
| Manual corrections survive source changes | REQ-EDIT-161 | `ui:panel.fx_corrections` (REQ-UI-2107) | `fx_correction_paint`, `fx_correction_clear`, `fx_correction_resolve`, `fx_correction_drift` | AC-EDIT-161.1 to AC-EDIT-161.3 |
| Loss on export reported | REQ-EDIT-164 | export panel (request row 13) | `fx_export_loss` | AC-EDIT-164.1 |
| Effect parameters keyframeable | REQ-EDIT-103 | key marker in `ui:panel.fx_params` | `fx_params`, `fx_param_set`, `fx_evaluate` with overrides | AC-EDIT-103.1, AC-EDIT-103.2 |

### 4.2 Section 8, Professional Pixel-Art Utilities (in scope)

| Brief bullet | Spec ids | Frontend | MCP | Acceptance criteria |
|---|---|---|---|---|
| Real-time patterned dithering brushes | REQ-RAS-101 | `ui:panel.dither_tiles` (REQ-UI-2109) "Use as brush" | `tool_set_settings` with the dither field (PXL, row 10) | AC-RAS-101.1 to AC-RAS-101.3 |
| Configurable dithering patterns | REQ-RAS-100, REQ-RAS-103 | `ui:panel.dither_tiles` | `dither_tile_list`, `dither_tile_get`, `dither_level_strip`, `dither_fill_region` | AC-RAS-100.1 to AC-RAS-100.3, AC-RAS-103.1 |
| Custom dithering pattern creation | REQ-RAS-102 | `ui:panel.dither_tiles`, `ui:menu.edit.dither_tile_from_selection` | `dither_tile_create`, `dither_tile_update`, `dither_tile_delete`, `dither_tile_from_image` | AC-RAS-102.1, AC-RAS-102.2 |
| Automatic palette ramp generation | REQ-RAS-110, REQ-RAS-111 | `ui:panel.palette_tools` Ramp tab (REQ-UI-2110) | `palette_ramp_generate`, `palette_ramp_preview` | AC-RAS-110.1 to AC-RAS-110.3, AC-RAS-111.1 |
| Palette harmonisation | REQ-RAS-112 | `ui:panel.palette_tools` Harmonise tab | `palette_harmonize`, `palette_harmonize_preview` | AC-RAS-112.1, AC-RAS-112.2 |
| Palette analysis | REQ-RAS-113 | `ui:panel.palette_tools` Analyse tab | `palette_analyze` | AC-RAS-113.1 |
| Palette optimisation | REQ-RAS-114 | `ui:panel.palette_tools` Optimise tab | `palette_optimize`, `palette_optimize_plan` | AC-RAS-114.1, AC-RAS-114.2 |
| Palette compliance validation | REQ-RAS-115 | `ui:panel.palette_compliance` (REQ-UI-2111) | `palette_policy_set`, `palette_compliance` | AC-RAS-115.1, AC-RAS-115.2 |
| Colour cycling animation | REQ-RAS-116, REQ-RAS-117 | `ui:panel.palette_cycling` (REQ-UI-2112) | `palette_cycle_add`, `palette_cycle_set`, `palette_cycle_remove`, `palette_cycle_bake`, `palette_cycle_frame` | AC-RAS-116.1, AC-RAS-116.2, AC-RAS-117.1 |
| Configurable retro hardware constraints | REQ-RAS-120, REQ-RAS-121 | `ui:panel.hardware_profile` (REQ-UI-2113) | `hw_profile_create`, `hw_profile_update`, `hw_profile_delete`, `hw_profile_list`, `hw_profile_get` | AC-RAS-120.1, AC-RAS-121.1 |
| Validation against console palette, tile, sprite and resolution restrictions | REQ-RAS-122, REQ-RAS-123, REQ-RAS-124 | `ui:panel.hardware_profile`, `ui:menu.sprite.hardware_profile` | `hw_validate`, `hw_apply`, `hw_snap_colours` | AC-RAS-122.1, AC-RAS-122.2, AC-RAS-123.1, AC-RAS-123.2, AC-RAS-124.1 |
| Bitmap font creation and editing | REQ-EDIT-170, REQ-EDIT-171, REQ-EDIT-175 | `ui:panel.font_library` (REQ-UI-2117), `ui:panel.font_glyph_editor` (REQ-UI-2118) | `font_create`, `font_delete`, `font_glyph_set`, `font_glyph_paint`, `font_glyph_remove`, `font_glyph_from_region`, `font_import_sheet`, `font_from_outline`, `font_list`, `font_get` | AC-EDIT-170.1, AC-EDIT-171.1 to AC-EDIT-171.3, AC-EDIT-175.1 |
| Glyph spacing and font metrics | REQ-EDIT-172, REQ-EDIT-173 | `ui:panel.font_metrics` (REQ-UI-2119), `ui:panel.font_kerning` (REQ-UI-2120) | `font_set_metrics`, `font_kerning_set`, `font_measure`, `font_render` | AC-EDIT-172.1, AC-EDIT-173.1, AC-EDIT-173.2 |
| Bitmap font atlas export | REQ-EDIT-174 | `ui:panel.font_library` Export | `font_atlas` | AC-EDIT-174.1, AC-EDIT-174.2 |
| Floating reference image boards | REQ-EDIT-180, REQ-EDIT-181 | `ui:panel.reference_board` (REQ-UI-2114), `ui:menu.view.reference_boards` | `refboard_board_create`, `refboard_board_set`, `refboard_board_delete`, `refboard_item_add`, `refboard_item_replace`, `refboard_item_set`, `refboard_item_remove`, `refboard_item_reorder` | AC-EDIT-180.1, AC-EDIT-180.2, AC-EDIT-181.1 |
| Multiple simultaneously visible references | REQ-EDIT-183 | several `ui:panel.reference_board` instances, floating, docked, overlay | `refboard_list`, `refboard_get` | AC-EDIT-183.1, AC-UI-2114.1 |
| Reference organisation | REQ-EDIT-182, REQ-EDIT-184 | folder tree, search, Arrange menu, eyedropper, use as layer, extract palette (REQ-UI-2115) | `refboard_folder_set`, `refboard_items_arrange`, `refboard_search`, `refboard_sample`, `refboard_item_to_layer`, `refboard_palette_extract` | AC-EDIT-182.1, AC-EDIT-182.2, AC-EDIT-184.1, AC-EDIT-184.2 |
| Pressure-sensitive stylus input | REQ-EDIT-190 | `ui:panel.input_settings` (REQ-UI-2116) | `input_get`, `input_pressure_map` | AC-EDIT-190.1 to AC-EDIT-190.3 |
| Configurable pressure curves | REQ-EDIT-190, REQ-EDIT-191 | `ui:panel.input_settings` curve editor | `input_pressure_set`, `input_reset` | AC-EDIT-191.1, AC-EDIT-191.2 |
| Touch input | REQ-EDIT-193, REQ-EDIT-194 | `ui:panel.input_settings` touch rows | `input_recognise` | AC-EDIT-193.1, AC-EDIT-193.2, AC-EDIT-194.1 |
| Configurable touch gestures | REQ-EDIT-192 | `ui:panel.input_settings` gesture table | `input_touch_set`, `input_reset` | AC-EDIT-192.1, AC-EDIT-192.2 |
| Integrates with drawing, animation, palette and project management | REQ-RAS-101 (drawing), REQ-EDIT-103 and REQ-RAS-117 (animation), REQ-RAS-124 and REQ-EDIT-162 (palette), REQ-EDIT-180 and REQ-EDIT-170 (project data) | panels above; requests rows 2, 5, 6, 10, 11 | as above | AC-RAS-124.1, AC-EDIT-103.2, AC-EDIT-162.1 |

## 5. Checks run

`python -I tools/specval.py` and `--check`: the only remaining errors are the ones of request row 20 (the work-package list and the requirement total, files owned by VER). `python -I tools/noema_forms.py --selftest` and `cd tools/eidovra-spec && python translate.py selftest`: pass.
