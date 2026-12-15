# Preferences: per-option table (PXL part D)

Owner: PXL (part D). Identifiers: REQ-PXL-727, TEST-PXL-727. The category mapping, the `pixel-editor_format` group and the requirements REQ-PXL-720..726 are in `classic/part-d-session.md` §2 (ADR-0498 cites §2.1 and §2.3 there). This file is the complete per-option table that §2.1 summarises.

Keys are `prefs.<group>.<key>` in the UI preferences file (`contracts.md` §9.2). Column "Basis" is `S-PREFS` where the pixel editor preferences page states the default, and `decision` otherwise. A value of "UI-stored" means the value is held by the UI and its behaviour belongs to the owner named in `part-d-session.md` §2.1.

## 1. Per-option table

### 1.1 General (`general`)

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `general.ui_mode` | enum | `single_window`, `multi_window` | `single_window` | decision |
| `general.theme_mode` | enum | `light`, `dark` | `light` | decision |
| `general.screen_scaling` | enum (percent) | 100, 150, 200, 250, 300 | 200 | S-PREFS |
| `general.ui_scaling` | enum (percent) | 100, 125, 150, 200 | 100 | S-PREFS |
| `general.language` | enum | `en` and the id of every enabled language contribution (`classic-gaps/extensions.md` §4.3, §6) | `en` | S-PREFS |
| `general.show_menu_bar` | bool | macOS only; stored and inert elsewhere | on | decision |
| `general.show_file_dialog` | bool | | on | decision |
| `general.show_home_tab` | bool | | on | decision |
| `general.expand_menu_on_hover` | bool | | off | S-PREFS |
| `general.draw_palette_separation` | bool | | on | decision |
| `general.palette_swatch_size` | enum (px) | 8, 12, 16, 24, 32 | 16 | decision (`classic-gaps/colour-ui.md` §8) |
| `general.palette_separation_px` | integer | 0..=8 | 2 | decision (`classic-gaps/colour-ui.md` §8) |
| `general.pinned_palette_presets` | list of ids | `pal_` ids of the library | empty | decision (`classic-gaps/colour-ui.md` §6) |
| `general.share_crash_data` | bool | | off | S-PREFS |

### 1.2 Tablet (`tablet`)

No named options on the page. Pressure and pen-button settings are PLAT input (`navigation-picking.md` §4) and are not stored here.

### 1.3 Files (`files`)

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `files.default_extensions` | list of format ids | ids of `formats/types.md` `FormatId` | `["pixel-editor"]` | decision |
| `files.recent_limit` | integer | 0..=16 | 16 | decision (ADR-1150): the range ends at `ShellLimits::RECENT_MAX` = 16 (`frontend/application-shell/index.md`), so every stored value has an effect; the Open Recent list shows `min(files.recent_limit, ShellLimits::RECENT_MAX)` entries (REQ-PXL-802) |
| `files.closed_retention_min` | integer (minutes) | 0..=1440 | 15 | decision (ADR-1150): 15 minutes, equal to the documented Data Recovery default; 0 disables the retention of closed documents (REQ-PXL-801) |
| `files.recover_enabled` | bool | | on | decision |
| `files.recover_interval_s` | integer | 5..=3600 | 60 | decision (this table; ADR-0498 assigns every default not stated by the preferences page to this table): the default equals `AUTOSAVE_INTERVAL_DEFAULT_MS` = 60,000 ms and the range equals `AUTOSAVE_INTERVAL_MIN_MS` = 5,000 ms and `AUTOSAVE_INTERVAL_MAX_MS` = 3,600,000 ms of `persistence/autosave-recovery.md` §2. This preference is the source of the autosave interval default (PER reads it; raised as DEF-PER-R4-496). Stated difference: the pixel editor's Data Recovery default is 2 minutes (120 s), and Eidovra keeps 60 s |

### 1.4 Color (`color`)

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `color.alpha_step` | integer | 1..=255 | 1 | decision |
| `color.opacity_max` | integer | 1..=100 (percent) | 100 | decision |
| `color.colour_management` | bool | label "Color Management"; display transform and file policy (`classic-gaps/colour-management.md` §5) | on | S-PREFS (`pref.xml` `color.manage`; ADR-1248) |
| `color.working_rgb_space` | text | `sRGB` or a profile name | `sRGB` | S-PREFS |
| `color.files_with_profile` | enum | `disable`, `embedded`, `convert`, `assign`, `ask` | `embedded` | S-PREFS |
| `color.missing_profile` | enum | `disable`, `assign`, `ask` | `assign` | S-PREFS |
| `color.window_profile` | enum | `monitor`, `srgb`, `specific` | `monitor` | S-PREFS |
| `color.window_profile_name` | text | a profile name | empty | S-PREFS |
| `color.pick_desktop` | bool | label "Pick colours from the desktop"; allows the Desktop source of `cmd:color.pick_screen` on native hosts whose `CAP-PLAT-DESKTOP-PICK` is `Available`; stored and inert in the browser | off | decision (ADR-1223 item 7, owner decision 2026-12-12; `classic-gaps/colour-ui.md` §9) |

### 1.5 Alerts (`alerts`)

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `alerts.<alert_id>.dismissed` | bool | one per alert id | off | decision |

### 1.6 Editor (`editor`)

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `editor.zoom_with_wheel` | bool | | on | S-PREFS |
| `editor.zoom_from_centre_wheel` | bool | | off | decision |
| `editor.zoom_from_centre_keys` | bool | | off | decision |
| `editor.show_scrollbars` | bool | | on | decision |
| `editor.auto_scroll_edges` | bool | | on | decision |
| `editor.auto_fit_on_open` | bool | | off | S-PREFS |
| `editor.preview_straight_line` | bool | | on | S-PREFS (label "Preview straight line immediately on Pencil tool"; default from pixel editor `data/pref.xml`; behaviour in `classic-gaps/action-modifiers.md` §8, ADR-1245) |
| `editor.discard_custom_brush_on_eyedropper` | bool | | off | decision |
| `editor.downsampling` | enum | `nearest`, `bilinear`, `bilinear_mipmap` | `bilinear_mipmap` | S-PREFS |
| `editor.right_click` | enum | `context_menu`, `secondary_colour` | `secondary_colour` | decision |
| `editor.stabilizer` | bool | | off | S-DYN (the Stabilizer checkbox of the Dynamics popup; behaviour in `classic-gaps/stabilizer.md`, ADR-1260) |
| `editor.stabilizer_factor` | integer | `0..=64` | 16 | S-DYN (the slider of the popup, value 16 in the pixel editor's `data/widgets/dynamics.xml`; 0 is no smoothing) |

### 1.7 Selection (`selection`, behaviour in part B)

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `selection.adjust_mode` | enum | `auto`, `opaque`, `transparent` | `auto` | decision |
| `selection.keep_after_delete` | bool | | on | decision |
| `selection.show_edges_when_modified` | bool | | on | decision |
| `selection.move_edges` | bool | | on | decision |
| `selection.disable_handles_on_modifiers` | bool | | off | decision |
| `selection.move_in_add_mode` | bool | | off | decision |
| `selection.grid_tile_double_click` | bool | | off | decision |
| `selection.snap_to_grid` | bool | | off | decision |
| `selection.rotation_algorithm` | enum | `fast`, `rotsprite` | `fast` | decision (ADR-1208) |
| `selection.rotsprite_right_angles` | bool | | on | decision |
| `selection.transform_selected_layers_frames` | bool | | off | decision |

### 1.8 Timeline (`timeline`, behaviour in part C)

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `timeline.show_auto` | bool | | on | decision |
| `timeline.rewind_on_stop` | bool | | off | decision |
| `timeline.default_first_frame` | integer | 0 or 1 | 1 | decision |
| `timeline.keep_selection` | bool | | on | decision |
| `timeline.select_on_click` | enum | `frame`, `layer` | `frame` | decision |
| `timeline.drag_drop_edges` | bool | | on | decision |

### 1.9 Cursors (`cursors`)

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `cursors.native` | bool | | off | decision |
| `cursors.scale` | enum | 1, 2 | 1 | decision |
| `cursors.crosshair` | enum | `off`, `small`, `full` | `small` | decision |
| `cursors.brush_preview_style` | enum | `none`, `edges`, `full`, `full_all_tools`, `full_and_edges` | `full` | S-DYN (the pixel editor's `cursor.brush_preview`; behaviour in `classic-gaps/brush-cursor.md` §2, ADR-1261) |
| `cursors.tile_preview_style` | enum | `none`, `edges`, `full`, `full_all_tools`, `full_and_edges` | `full` | S-DYN (the pixel editor's `cursor.tile_preview`; for a tilemap layer in the Draw Tiles mode) |
| `cursors.edge_colour` | colour | RGBA8 | `(255, 255, 255, 255)` | decision |

### 1.10 Background, grid, guides and slices

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `background.new_document` | enum | `transparent`, `colour` | `transparent` | decision |
| `background.colour` | colour | RGBA8 | `(255, 255, 255, 255)` | decision |
| `grid.new_x`, `grid.new_y` | integer | 1..=1024 | 16 | decision |
| `grid.colour` | colour | RGBA8 | `(0, 0, 0, 255)` | decision |
| `grid.opacity` | integer | 0..=255 | 128 | decision |
| `grid.pixel_visible` | bool | | off | decision |
| `grid.pixel_colour` | colour | RGBA8 | `(0, 0, 0, 255)` | decision |
| `guides.layer_edge_colour` | colour | RGBA8 | `(255, 0, 0, 255)` | decision |
| `guides.auto_colour` | colour | RGBA8 | `(0, 255, 255, 255)` | decision |
| `slices.default_colour` | colour | RGBA8 | `(0, 0, 255, 255)` | AC-PXL-606.3 of `formats/pxl-chunks-requirements.md` |
| `slices.transform` | bool | | off | decision (`classic-gaps/slice-ops.md` §6) |

### 1.11 Undo (`undo`, behaviour in `part-d-session.md` §4)

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `undo.limit` | integer | 1..=1000 | 100 | decision |
| `undo.go_to_modified` | bool | | off | decision |
| `undo.non_linear` | bool | | off | decision |
| `undo.show_tooltip` | bool | | on | decision |

### 1.12 Theme (`theme`)

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `theme.font` | DS token | `ThemeTokens` font ids | DS default | decision |
| `theme.mini_font` | DS token | `ThemeTokens` font ids | DS default | decision |
| `theme.custom` | option of content reference | an enabled theme contribution (`classic-gaps/extensions.md` §4.1) or none | none | decision |

### 1.13 pixel editor format (`pixel-editor_format`)

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `pixel-editor_format.cel_content` | enum | `compressed`, `raw` | `compressed` | decision (ADR-0498) |

### 1.14 Extensions and experimental

### 1.15 View and brush (`view`, `brush`)

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `view.show_extras` | bool | | on | decision |
| `view.show_layer_edges` | bool | | off | decision |
| `view.show_selection_edges` | bool | | on | decision |
| `view.show_auto_guides` | bool | | on | decision |
| `view.show_brush_preview` | bool | | on | decision |
| `view.show_brush_preview_in_preview` | bool | | off | decision |
| `brush.slots` | object | at most 64 entries, keys 0 to 63 | `{}` | decision |

The `view` rows persist the View > Show toggles (`classic-gaps/view.md` §3.3, ADR-1202); `view.show_brush_preview` is the single source of the brush preview value and replaced `cursors.brush_preview`. `brush.slots` persists the brush slots (`classic-gaps/brush-slots.md` §2.1, ADR-1199).

`extensions` has no keys; its state is the extension store (`part-d-session.md` REQ-PXL-724, `classic-gaps/extensions.md`). `experimental` has no
named keys; its feature flags belong to UI.

### 1.16 Filters (`filters`)

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `filters.user_convolution_matrices` | list of `ConvolutionMatrix` | at most `limit.convolution_library_max` (64) entries with unique names; changed only by `cmd:prefs.convolution_matrix_save` and `cmd:prefs.convolution_matrix_delete` | empty | decision (ADR-1209, owner decision 2026-12-12; `classic-gaps/filters-indexed.md` §2.3) |

### 1.17 Scripts (`scripts`)

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `scripts.grants` | list of `ScriptGrantRecord` | at most 1024 records; each is the script path, the SHA-256 of its text and the granted capability (`classic-gaps/scripting.md` section 1.2) | empty | decision (ADR-1238, owner decision 2026-12-12) |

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

- S-PREFS: https://www.pixel-editor.org/docs/preferences/ (fetched 2026-12-07; the stated defaults and option names)
- ADR-0498 (`decisions/`)
- S-DYN: https://www.pixel-editor.org/docs/dynamics/ and the pixel editor's `data/pref.xml` and `data/widgets/dynamics.xml` (read 2026-12-12; the option names, ranges and defaults of the Stabilizer and the preview styles)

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
    pixel editorFormatCelContent,
}
```
