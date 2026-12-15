# Change requests of slice edit (WG-6849)

Author: slice edit. Each row names the file, what to change and why. Rows 1 to 17 are numbered because the specification files of this slice cite them as "request row N". Nothing here has been applied outside the owned paths.

## A. Core state and shared commands

| # | Owner and file | Change | Why |
|---|---|---|---|
| 1 | ASE `editor/pixel-editor/structure/layers.md` and `architecture/state-model.md` | Add `Sprite.fx: OrdMap<Id<Layer>, FxLayerState>` (type in `editor/non-destructive/fx-model.md`), omitted from the canonical encoding when empty; add `LayerKind` marker variants `Adjustment`, `Clone`, `Smart`, `Vector`, `Text` (payload in the side table) and a `Mask { owner: Id<Layer> }` kind that lives outside the layer tree and is hidden from the layer list and from flatten and export (ADR-1350, ADR-1353). Every layer operation that deletes, duplicates, groups or moves a layer carries its `FxLayerState`; duplicate remaps clone and mask references. | The one non-destructive state model for layers, groups, clones and smart objects. |
| 2 | DATA `Project` in `architecture/state-model.md` | Add `Project.fx_presets` (`FxPreset`), `Project.bitmap_fonts` (`BitmapFont`), `Project.reference_boards` (`RefBoard`), `Project.dither_tiles` and `Project.hw_profiles`. All omitted from the encoding when empty. | Reusable presets and project assets (REQ-EDIT-107, 170, 180; REQ-RAS-102, 120). |
| 3 | ASE `editor/pixel-editor/tools/stroke-model.md` | `DrawTarget` accepts a `Mask` layer, so every draw command paints a mask with its grayscale value (the colour is converted to luma); a stroke aimed at a mask never changes the owner's pixels. | Masks are painted with the ordinary tools (REQ-EDIT-120). |
| 4 | ASE `editor/pixel-editor/tools/text-tool.md` | Add a "Text layer" option to the Text tool that calls `cmd:vector.text_create` instead of `cmd:draw.text`; section 4B ("text not kept") stays the default. Add `FontRef::Bitmap(BitmapFontId)` and the rule of `pt-fonts.md` §3 rule 6 (see row 14). | Editable text layers (REQ-EDIT-153). |
| 5 | ANI (animation slice) | Allow an `FxParamPath` as a channel target (variants `Modifier`, `Transform`, `MaskDensity`, `SmartFrame`, `Shape`, `Text` of `FxParamTarget`), give the evaluator the `overrides` argument of `qry:fx.evaluate`, and name the key command used by the Effects parameters panel. | Effect parameters are keyframeable (INV-EDIT-101). |
| 6 | ANI | Add `anim.fx_overrides` to the evaluated frame state and let a palette cycle phase be a channel (`cmd:palette.cycle_set` phase). | Animated effects and cycling. |
| 7 | ASE (carrier) with RAS | `raster/palette.md` §6.4 now states that usage counts and `err:palette.entry_in_use` include references from `FxLayerState`; ASE must expose those references to `qry:palette.usage` through `Sprite.fx` (row 1). | A palette index used by an effect must not be removed silently. |
| 8 | PER `persistence/*.md` | Schema version bump with a migration that adds the empty tables of rows 1, 2, 9 and 11; round-trip tests for old projects. | Saved-format bytes. |
| 9 | DATA | `Project.dither_tiles` and `Project.hw_profiles` as in row 2; ids `DitherTileId`, `HwProfileId` allocated per project and never reused. | Dither and hardware assets. |
| 10 | ASE `editor/pixel-editor/tools/stroke-model.md` §tool settings | Add `ToolSettings.dither: Option<DitherBrush>` and stroke step 6a: the dither rank rule decides per dab pixel whether the colour is written (`raster/dither-brush.md` §4). | Real-time patterned dithering brushes (REQ-RAS-101). |
| 11 | ASE `Sprite` | Add `Sprite.hardware: Option<HardwareProfileRef>`, `Sprite.cycles: Vec<CycleRange>`, `Sprite.palette_policy: Option<ComplianceRules>`; extend `qry:sprite.info` to return them. | Retro constraints, cycling and compliance (REQ-RAS-114, 116, 120). |
| 12 | EXP `export/*.md` | An export gate may require a clean `qry:palette.compliance` and `qry:hw.validate` report (a setting; off by default). | Compliance as a hand-off check. |
| 13 | EXP | Export reports loss through `qry:fx.export_loss` for effects, masks, clones, smart objects, vector and text layers, and colour cycles that the format cannot hold (`.pixel-editor` flattens with a report unless the owner picks the extension chunk, ledger Q2). | Loss on export is reported. |
| 14 | ASE text engine | `FontRef::Bitmap(BitmapFontId)`; `TextSettings.font` and text layers with a bitmap font use `font.layout` and `font.render` of `pt-fonts.md` §3; the outline-only options are ignored for a bitmap font. | Bitmap fonts in text (REQ-EDIT-173). |
| 15 | UI `application-shell/types.md` and `commands-queries.md` | Add `Preferences.input: { pressure: PressureCurve, touch: TouchProfile }` and keys `editor.input.*`; the `cmd:input.*` commands are preference commands with no history entry. Reset groups are listed in `PrefGroup::Tools`. | Pressure curve and touch gestures (REQ-EDIT-190, 192). |
| 16 | DS `design-system/icons.md` §5 | Add icons 'eye', 'lock', 'mask' and 'key' (16 px primitives: eye outline with pupil; padlock; square with a circle cut-out; key with a round head). | Effects and vector panels. |
| 17 | UI `application-shell/workspaces-presets.md` | Add a preset `font_editor` with the tree `H[a=280, b=*]( ui:panel.font_library, H[a=*, b=300]( ui:panel.font_glyph_editor, V[a=*, b=*]( ui:panel.font_metrics, ui:panel.font_kerning )))`, primary panel `ui:panel.font_glyph_editor`, and a row in the Window menu. | Font editing set (`panels/edit-font-panels.md`). |

## B. Architecture and traceability

| # | Owner and file | Change |
|---|---|---|
| 18 | ARCH `architecture/contracts.md` §9.1 | Register the command namespaces `fx`, `smart`, `vector`, `dither`, `hw`, `font`, `refboard`, `input` as owned by EDIT (`dither` and `hw` by RAS, `input` by EDIT with UI). `palette` is already RAS's. |
| 19 | PLAT `platforms/types.md` | `TouchEvent.radius_px` and `pen_in_proximity` (palm and pen proximity) in `PointerSample` or a sibling type; contact ids stable for the life of a contact. If PLAT cannot supply a radius, the palm radius rule is off (it defaults to 0). |
| 20 | VER `implementation/*.md` and `dependency-graph.md` | Add work packages that list REQ-EDIT-101 to 107, 120 to 122, 130 to 131, 140 to 142, 150 to 153, 160 to 164, 170 to 175, 180 to 184, 190 to 194, REQ-RAS-100 to 103, 110 to 117, 120 to 124 and REQ-UI-2100 to 2120 in their `Requirements` field, and update the requirement total in `dependency-graph.md` (the validator reports "listed in no Requirements field" for each of them and a total mismatch; these are the only errors left). |
| 21 | Glossary | Terms to add (they are defined in my files): `term:bitmap-font`, `term:glyph-spacing`, `term:reference-board`, `term:pressure-curve`, `term:touch-gesture`, plus the terms of fx-model (modifier, clip chain, smart object, correction cel) if the glossary wants them there. |
| 22 | MCP and CLI surface (`mcp/*.md`, `cli/*.md`) | Every command and query listed in the ledger table has the MCP tool and CLI verb named in its Surfaces field; register them. |
| 23 | `traceability/*`, `decisions/README.md`, `glossary.md`, `reviews/deficiency-summary.md` | These are regenerated by `tools/specval.py`; this slice did not commit its regenerated copies. Regenerate once after all slices merge. |

## C. UI registry and shell rows

| # | Owner and file | Change |
|---|---|---|
| 24 | UI `application-shell/panel-registry.md` §1 | Rows ("see `ui:panel.x`" form) for `fx_stack`, `fx_params`, `fx_masks`, `fx_transform`, `fx_smart`, `fx_corrections`, `vector_inspector`, `dither_tiles`, `palette_tools`, `palette_compliance`, `palette_cycling`, `hardware_profile`, `reference_board` (several instances allowed), `input_settings`, `font_library`, `font_glyph_editor`, `font_metrics`, `font_kerning`. The definition rows are in my panel files; sides, `requires_document` and singleton values are in each file's Identity table. `common.md` §1 `PanelKind` gains the matching variants. |
| 25 | UI menus (`menus-file-edit-view-image-layer-select.md`, `menus-sprite-generate-geometry-rig.md`, `menus-tools-window-settings-help.md`) | Reference the menu and tool rows defined in the `edit-*` panel files: `ui:menu.layer.new_adjustment`, `rasterize`, `mask.add`, `clip`, `clone`, `convert_to_smart_object`, `new_vector`, `new_text`; `ui:menu.file.place_linked`; `ui:menu.edit.transform_layer`, `dither_tile_from_selection`; `ui:menu.sprite.hardware_profile`; `ui:menu.view.reference_boards`; `ui:menu.settings.pen_and_touch`; tools `vector_rect`, `vector_ellipse`, `vector_polygon`, `vector_line`, `vector_pen` (ASE adds these `ToolId` values). The 23-tool strip order is unchanged. |
| 26 | UI `panels/properties-inspector.md` | Show the Effects, Masks and Transform sections for the active layer as collapsed sections that open the dedicated panels (CL-W-26). |
| 27 | UI `panels/palettes.md` and `palette-usage.md` | Link to `ui:panel.palette_tools` and `ui:panel.palette_cycling`; the usage panel counts effect references (row 7). |
| 28 | UI `panels/layer-hierarchy.md` | Show badges for effect, mask, clip, clone, smart, vector and text layers and a clip indent; context menu entries of `ui:panel.fx_masks` and `ui:panel.fx_smart`. |

## D. Cross-slice notes

| # | To | Note |
|---|---|---|
| 29 | Animation slice | Colour cycling (`palette-tools.md` §7) plays through `qry:palette.cycle_frame` and is bakeable; the timeline can show cycles as read-only tracks. |
| 30 | Architecture slice | `qry:input.recognise` and `qry:input.pressure_map` are pure queries so the UI boundary and tests can run them; the boundary itself reads the platform events. |
