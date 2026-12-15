# Preferences: per-option table (PXL part D)

Owner: PXL (part D). Identifiers: REQ-PXL-727, TEST-PXL-727. The category mapping, the requirements REQ-PXL-720..726 are in `classic/part-d-session.md` §2 (ADR-0498 cites §2.1 and §2.3 there). This file is the complete per-option table that §2.1 summarises.

Keys are `prefs.<group>.<key>` in the UI preferences file (`contracts.md` §9.2). A value of "UI-stored" means the value is held by the UI and its behaviour belongs to the owner named in `part-d-session.md` §2.1.

## 1. Per-option table

### 1.1 General (`general`)

| Key | Type | Range | Default |
|---|---|---|---|
| `general.ui_mode` | enum | `single_window`, `multi_window` | `single_window` |
| `general.theme_mode` | enum | `light`, `dark` | `light` |
| `general.screen_scaling` | enum (percent) | 100, 150, 200, 250, 300 | 200 |
| `general.ui_scaling` | enum (percent) | 100, 125, 150, 200 | 100 |
| `general.language` | enum | `en` and the id of every enabled language contribution (`classic-gaps/extensions.md` §4.3, §6) | `en` |
| `general.show_menu_bar` | bool | macOS only; stored and inert elsewhere | on |
| `general.show_file_dialog` | bool | | on |
| `general.show_home_tab` | bool | | on |
| `general.expand_menu_on_hover` | bool | | off |
| `general.draw_palette_separation` | bool | | on |
| `general.palette_swatch_size` | enum (px) | 8, 12, 16, 24, 32 | 16 |
| `general.palette_separation_px` | integer | 0..=8 | 2 |
| `general.pinned_palette_presets` | list of ids | `pal_` ids of the library | empty |
| `general.share_crash_data` | bool | | off |

### 1.2 Tablet (`tablet`)

No named options. Pressure and pen-button settings are PLAT input (`navigation-picking.md` §4) and are not stored here.

### 1.3 Files (`files`)

| Key | Type | Range | Default |
|---|---|---|---|
| `files.default_extensions` | list of format ids | ids of `formats/types.md` `FormatId` | `["pxl"]` |
| `files.recent_limit` | integer | 0..=16 | 16 |
| `files.closed_retention_min` | integer (minutes) | 0..=1440 | 15 |
| `files.recover_enabled` | bool | | on |
| `files.recover_interval_s` | integer | 5..=3600 | 60 |

### 1.4 Color (`color`)

| Key | Type | Range | Default |
|---|---|---|---|
| `color.alpha_step` | integer | 1..=255 | 1 |
| `color.opacity_max` | integer | 1..=100 (percent) | 100 |
| `color.colour_management` | bool | label "Color Management"; display transform and file policy (`classic-gaps/colour-management.md` §5) | on |
| `color.working_rgb_space` | text | `sRGB` or a profile name | `sRGB` |
| `color.files_with_profile` | enum | `disable`, `embedded`, `convert`, `assign`, `ask` | `embedded` |
| `color.missing_profile` | enum | `disable`, `assign`, `ask` | `assign` |
| `color.window_profile` | enum | `monitor`, `srgb`, `specific` | `monitor` |
| `color.window_profile_name` | text | a profile name | empty |
| `color.pick_desktop` | bool | label "Pick colours from the desktop"; allows the Desktop source of `cmd:color.pick_screen` on native hosts whose `CAP-PLAT-DESKTOP-PICK` is `Available`; stored and inert in the browser | off |

### 1.5 Alerts (`alerts`)

| Key | Type | Range | Default |
|---|---|---|---|
| `alerts.<alert_id>.dismissed` | bool | one per alert id | off |

### 1.6 Editor (`editor`)

| Key | Type | Range | Default |
|---|---|---|---|
| `editor.zoom_with_wheel` | bool | | on |
| `editor.zoom_from_centre_wheel` | bool | | off |
| `editor.zoom_from_centre_keys` | bool | | off |
| `editor.show_scrollbars` | bool | | on |
| `editor.auto_scroll_edges` | bool | | on |
| `editor.auto_fit_on_open` | bool | | off |
| `editor.preview_straight_line` | bool | | on |
| `editor.discard_custom_brush_on_eyedropper` | bool | | off |
| `editor.downsampling` | enum | `nearest`, `bilinear`, `bilinear_mipmap` | `bilinear_mipmap` |
| `editor.right_click` | enum | `context_menu`, `secondary_colour` | `secondary_colour` |
| `editor.stabilizer` | bool | | off |
| `editor.stabilizer_factor` | integer | `0..=64` | 16 |

### 1.7 Selection (`selection`, behaviour in part B)

| Key | Type | Range | Default |
|---|---|---|---|
| `selection.adjust_mode` | enum | `auto`, `opaque`, `transparent` | `auto` |
| `selection.keep_after_delete` | bool | | on |
| `selection.show_edges_when_modified` | bool | | on |
| `selection.move_edges` | bool | | on |
| `selection.disable_handles_on_modifiers` | bool | | off |
| `selection.move_in_add_mode` | bool | | off |
| `selection.grid_tile_double_click` | bool | | off |
| `selection.snap_to_grid` | bool | | off |
| `selection.rotation_algorithm` | enum | `fast`, `rotsprite` | `fast` |
| `selection.rotsprite_right_angles` | bool | | on |
| `selection.transform_selected_layers_frames` | bool | | off |

### 1.8 Timeline (`timeline`, behaviour in part C)

| Key | Type | Range | Default |
|---|---|---|---|
| `timeline.show_auto` | bool | | on |
| `timeline.rewind_on_stop` | bool | | off |
| `timeline.default_first_frame` | integer | 0 or 1 | 1 |
| `timeline.keep_selection` | bool | | on |
| `timeline.select_on_click` | enum | `frame`, `layer` | `frame` |
| `timeline.drag_drop_edges` | bool | | on |

### 1.9 Cursors (`cursors`)

| Key | Type | Range | Default |
|---|---|---|---|
| `cursors.native` | bool | | off |
| `cursors.scale` | enum | 1, 2 | 1 |
| `cursors.crosshair` | enum | `off`, `small`, `full` | `small` |
| `cursors.brush_preview_style` | enum | `none`, `edges`, `full`, `full_all_tools`, `full_and_edges` | `full` |
| `cursors.tile_preview_style` | enum | `none`, `edges`, `full`, `full_all_tools`, `full_and_edges` | `full` |
| `cursors.edge_colour` | colour | RGBA8 | `(255, 255, 255, 255)` |

### 1.10 Background, grid, guides and slices

| Key | Type | Range | Default |
|---|---|---|---|
| `background.new_document` | enum | `transparent`, `colour` | `transparent` |
| `background.colour` | colour | RGBA8 | `(255, 255, 255, 255)` |
| `grid.new_x`, `grid.new_y` | integer | 1..=1024 | 16 |
| `grid.colour` | colour | RGBA8 | `(0, 0, 0, 255)` |
| `grid.opacity` | integer | 0..=255 | 128 |
| `grid.pixel_visible` | bool | | off |
| `grid.pixel_colour` | colour | RGBA8 | `(0, 0, 0, 255)` |
| `guides.layer_edge_colour` | colour | RGBA8 | `(255, 0, 0, 255)` |
| `guides.auto_colour` | colour | RGBA8 | `(0, 255, 255, 255)` |
| `slices.default_colour` | colour | RGBA8 | `(0, 0, 255, 255)` |
| `slices.transform` | bool | | off |

### 1.11 Undo (`undo`, behaviour in `part-d-session.md` §4)

| Key | Type | Range | Default |
|---|---|---|---|
| `undo.limit` | integer | 1..=1000 | 100 |
| `undo.go_to_modified` | bool | | off |
| `undo.non_linear` | bool | | off |
| `undo.show_tooltip` | bool | | on |

### 1.12 Theme (`theme`)

| Key | Type | Range | Default |
|---|---|---|---|
| `theme.font` | DS token | `ThemeTokens` font ids | DS default |
| `theme.mini_font` | DS token | `ThemeTokens` font ids | DS default |
| `theme.custom` | option of content reference | an enabled theme contribution (`classic-gaps/extensions.md` §4.1) or none | none |

### 1.14 Extensions and experimental

### 1.15 View and brush (`view`, `brush`)

| Key | Type | Range | Default |
|---|---|---|---|
| `view.show_extras` | bool | | on |
| `view.show_layer_edges` | bool | | off |
| `view.show_selection_edges` | bool | | on |
| `view.show_auto_guides` | bool | | on |
| `view.show_brush_preview` | bool | | on |
| `view.show_brush_preview_in_preview` | bool | | off |
| `brush.slots` | object | at most 64 entries, keys 0 to 63 | `{}` |

The `view` rows persist the View > Show toggles (`classic-gaps/view.md` §3.3, ADR-1202); `view.show_brush_preview` is the single source of the brush preview value and replaced `cursors.brush_preview`. `brush.slots` persists the brush slots (`classic-gaps/brush-slots.md` §2.1, ADR-1199).

`extensions` has no keys; its state is the extension store (`part-d-session.md` REQ-PXL-724, `classic-gaps/extensions.md`). `experimental` has no
named keys; its feature flags belong to UI.

### 1.16 Filters (`filters`)

| Key | Type | Range | Default |
|---|---|---|---|
| `filters.user_convolution_matrices` | list of `ConvolutionMatrix` | at most `limit.convolution_library_max` (64) entries with unique names; changed only by `cmd:prefs.convolution_matrix_save` and `cmd:prefs.convolution_matrix_delete` | empty |

### 1.17 Scripts (`scripts`)

| Key | Type | Range | Default |
|---|---|---|---|
| `scripts.grants` | list of `ScriptGrantRecord` | at most 1024 records; each is the script path, the SHA-256 of its text and the granted capability (`classic-gaps/scripting.md` section 1.2) | empty |

## 2. Requirements and acceptance criteria

### REQ-PXL-727 — Per-option table

- **Statement:** Every option of `part-d-session.md` §2.1 has a row in §1 of this file with a type, range, default and basis, and every default that `part-d-session.md` §2.3 states equals the default here.
- **Priority:** must

#### AC-PXL-727.1 — Table equals the registry

- **Criterion:** The set of keys in the preference registry equals the set of keys in §1 (set equality, zero differences), every key's default when the file is absent equals the default of §1; the check is a unit test with the table as a fixture. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_preference_key,
        holds(map.has(pxl.preference_registry(), K) == map.has(pxl.preference_table(), K))
        & (holds(map.has(pxl.preference_table(), K))
           => holds(map.get(pxl.preference_registry(), K) == map.get(pxl.preference_table(), K)))).
evidence := exhaustive.
```

#### AC-PXL-727.2 — Tables are written in agreement

- **Criterion:** The default column of §1 and the defaults of `part-d-session.md` §2.3 name the same value for every key they share, compared line by line. Zero differences.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["compare, line by line, the default column of section 1 of this file with the defaults of part-d-session.md section 2.3, for every key both name"].
expect := [differing_defaults == 0].
```

## 3. Tests

### TEST-PXL-727 — Verification of AC-PXL-727.1 and AC-PXL-727.2
- **Verifies:** AC-PXL-727.1, AC-PXL-727.2
- **Method:** registry comparison against §1 on a fresh profile; set equality of keys.

## 4. Platform and interaction notes

- Preference files are written by PLAT. Keys hold no secrets and no paths other than `files.recent_*`, which are
  data, not commands.
- The keymap is stored under `shortcuts/index.md` §2 and is not in this table. The selected key set is the preference `keymap.key_set` (option of content reference, an enabled key set or none, default none; `classic-gaps/extensions.md` §5.2).
- Each group's panel shows the options of this table; Reset restores one group (REQ-PXL-722).

## 5. References

- ADR-0498 (`decisions/`)

## Generated cases of the criteria

The generated cases of the criteria of this file.

### type:PxlPreferenceKey

- **Owner:** PXL

```rust
/// One preference key of section 1; the alert keys `alerts.<alert_id>.dismissed` are one variant, `AlertsDismissed`.
pub enum PxlPreferenceKey {
    GeneralUiMode,
    GeneralThemeMode,
    GeneralScreenScaling,
    GeneralUiScaling,
    GeneralLanguage,
    GeneralShowMenuBar,
    GeneralShowFileDialog,
    GeneralShowHomeTab,
    GeneralExpandMenuOnHover,
    GeneralDrawPaletteSeparation,
    GeneralShareCrashData,
    FilesDefaultExtensions,
    FilesRecentLimit,
    FilesClosedRetentionMin,
    FilesRecoverEnabled,
    FilesRecoverIntervalS,
    ColorAlphaStep,
    ColorOpacityMax,
    ColorColourManagement,
    AlertsDismissed,
    EditorZoomWithWheel,
    EditorZoomFromCentreWheel,
    EditorZoomFromCentreKeys,
    EditorShowScrollbars,
    EditorAutoScrollEdges,
    EditorAutoFitOnOpen,
    EditorPreviewStraightLine,
    EditorDiscardCustomBrushOnEyedropper,
    EditorDownsampling,
    EditorRightClick,
    EditorStabilizer,
    EditorStabilizerFactor,
    SelectionAdjustMode,
    SelectionKeepAfterDelete,
    SelectionShowEdgesWhenModified,
    SelectionMoveEdges,
    SelectionDisableHandlesOnModifiers,
    SelectionMoveInAddMode,
    SelectionGridTileDoubleClick,
    SelectionSnapToGrid,
    SelectionRotspriteRightAngles,
    SelectionTransformSelectedLayersFrames,
    TimelineShowAuto,
    TimelineRewindOnStop,
    TimelineDefaultFirstFrame,
    TimelineKeepSelection,
    TimelineSelectOnClick,
    TimelineDragDropEdges,
    CursorsNative,
    CursorsScale,
    CursorsCrosshair,
    CursorsBrushPreviewStyle,
    CursorsTilePreviewStyle,
    CursorsEdgeColour,
    BackgroundNewDocument,
    BackgroundColour,
    GridColour,
    GridOpacity,
    GridPixelVisible,
    GridPixelColour,
    GuidesLayerEdgeColour,
    GuidesAutoColour,
    SlicesDefaultColour,
    UndoLimit,
    UndoGoToModified,
    UndoNonLinear,
    UndoShowTooltip,
    ThemeFont,
    ThemeMiniFont,
}
```
