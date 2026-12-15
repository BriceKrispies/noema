# Interfaces of the design system (DS)

## Provides

| Identifier | Kind | Used by |
|---|---|---|
| `type:ThemeTokens` | type (`tokens.md` section 1) | every frontend document; `build_style` |
| `type:ThemeId`, `type:DensityMode`, `type:InputMode` | types (`tokens.md` section 2) | preferences (UI), shell, PLAT host input report |
| `type:ThemeColors` | type (`color.md` section 2) | components, chrome |
| `type:IconId`, `type:IconRasterRef` | types (`icons.md` sections 2, 2.1) | components, toolbars, menus |
| `ui:icon.*` keys of `icons.md` section 5 | UI element table rows | every component that draws an icon |
| `theme_tokens`, `build_style`, `scaled_metrics`, `apply_to_egui`, `font_definitions`, `icon_texture` | functions (`index.md` section 7, `egui-mapping.md` sections 1.1 to 1.3) | UI runtime |
| `REQ-DS-001` to `REQ-DS-027`, `INV-DS-001` to `INV-DS-006`, `TEST-DS-010` to `TEST-DS-034` | requirements, invariants, tests | verification |
| `ADR-0950` to `ADR-0959` | decisions (ADR-0958 and ADR-0959 amend ADR-0951 to ADR-0954) | all frontend |

## Consumes

| Owner | Identifier or item | What DS needs |
|---|---|---|
| UI (preferences, another frontend document) | the stored theme and density preferences | a value of `ThemeId` and `DensityMode`, defaulting to `Dark` and `Compact` when invalid; the change events that trigger `apply_to_egui` |
| UI (shell, `application-shell/types.md` section 2) | `UiScale(pub u16)` | percent in 75..=200 in steps of 5; DS uses `f = percent / 100` (`tokens.md` section 5.3) |
| UI (shell) | window scale factor source | the host `pixels_per_point`, clamped by DS to `[1.0, 4.0]` |
| PLAT | host scale factor, touch-primary report and font byte embedding | the host reports `pixels_per_point` and `InputMode`; the build embeds the four font files; no runtime font fetch |
| UI (`UiState.keyboard_modality`, `frontend/application-shell/types.md` section 1; writer `cmd:ui.focus_set` via Keyboard or Pointer, `frontend/application-shell/focus-and-keyboard.md` section 7) | `keyboard_modality` field | the focus ring is shown exactly when this field is `true` (`color.md` section 5) |
| ASE | `ToolId` values and command names of `icons.md` section 5 | the serial names of tools (`rectangular_marquee`, `pencil`, ..., the <!--n:variants:ToolId-->29 variants of `editor/pixel-editor/tools/stroke-model.md` section 2) and commands (`document.create`, `clipboard.copy`, `layer.create`, `cel.clear`, `guide.set_visible`, `onion.set_enabled`, `frame.create`, `frame.remove`, `frame.duplicate`, `cel.link`) as ASE defines them; DS names only, it defines no identifier |
| PER | command names of `icons.md` section 5 | `project.open`, `project.save`, `history.undo`, `history.redo` as PER defines them |
| EXP | `export.run` (`icons.md` section 5) | the name as EXP defines it |
| ANI | `anim.play`, `anim.pause`, `anim.stop`, `key.set` (`icons.md` section 5) | the names as ANI defines them |
| UI (command owner for `viewport.*`, `ui.*`, `prefs.*`, `panel.*`) | `viewport.set_grid`, `viewport.fit`, `ui.open_help`, `ui.search`, `ui.overflow`, `prefs.open`, `panel.pin`, `panel.float`, `panel.maximize` | the names as UI defines them; `ui.overflow` has no command, the glyph only |
| UI (dispatch rules) | `ExecutionMode` values | contracts.md section 4 provides the type; no change requested |

Requested of the owner of `prefs.*` (UI, contracts.md section 9.1): a preference for theme with values
`Dark` and `Light`, a preference for density with values `Compact` and `Standard`, and a preference
for UI scale of type `UiScale`, all stored as the enum variants or newtypes of the owning documents.

## Requested changes (other documents, routed by the coordinator)

The design system's values are authoritative (`tokens.md` section 6.1). The following documents
contain numbers that differ from them. Their owners change the documents; DS does not edit them. Each
request is a round-2 deficiency for the owning area: item 1 is DEF-UI-R2-880, item 2 is DEF-UI-R2-881,
items 3 and 4 are DEF-UI-R2-882 and DEF-UI-R2-883, item 5 is DEF-UI-R2-884 and item 6 is DEF-UI-R2-885
(`reviews/resolutions/r2-ds.yaml`).

1. **UI shell (`frontend/application-shell/types.md` section 4).** Replace each constant listed in
   `tokens.md` section 6.1 with a read of the named `ThemeTokens` field: `SPLITTER_HIT` (8.0),
   `TOOLTIP_MAX_WIDTH` (280), `FLOAT_MIN_W/H` (160 x 120),
   `FLOAT_TITLE_H` (`panel_title_h`), `TAB_STRIP_H` (24), `CONTEXT_BAR_H` (`toolbar_h`), `MENU_BAR_H`
   (`menu_bar_h`), `STATUS_BAR_H` (`status_bar_h`). `MIN_WORKSPACE_*` equals `window_min_w` x `window_min_h`
   (1024 x 640, ADR-0022). `DRAG_START_POINTS` and `DOUBLE_CLICK_MS` move to
   `frontend/components/index.md` section 6.
2. **Docking (`frontend/application-shell/docking.md` section 8, lines with 360 x 280).** The floating
   default is `PanelMetrics::floating_default_w` x `floating_default_h` = 280 x 320.
3. **Focus ring (`frontend/application-shell/focus-and-keyboard.md` section 7).** The ring is the single
   1 pt `focus_ring` outline of `tokens.md` section 10 and `color.md` section 5, not a 2-point outline
   (ADR-0959).
4. **Colour-blind palette (`frontend/accessibility/colour-blind.md` section 2).** The focus ring is not
   a black and white pair; it is the `focus_ring` token only (ADR-0959).
5. **Reduced motion (`frontend/accessibility/reduced-motion.md` section 2).** Remove the tooltip fade
   (100 ms), the panel show and hide slide (150 ms) and the gizmo hover emphasis (80 ms): chrome has no
   transitions (ADR-0959). Keep zoom easing (120 ms) and fit easing (200 ms) as `Motion` fields, read by
   the viewport, set to 0 under reduced motion (`tokens.md` section 9).
6. **UI scaling (`frontend/accessibility/ui-scaling.md`).** Icons are not multiplied by the UI scale
   (ADR-0958, ADR-0959). The touch minimum is 32 pt at every UI scale (`tokens.md` section 5.2).

Status at round 3 (conv-r3-ds): item 1 is applied by the shell (`application-shell/types.md` section 9.1, which
reads `ShellMetrics` from `ThemeTokens`). Items 2 to 5 remain open with their owners; their round-3 restatements are
DEF-UI-R3-642 (item 2), DEF-UI-R3-640 (item 3), DEF-UI-R3-641 (item 4) and DEF-UI-R3-643 (item 5), recorded in
`reviews/resolutions/r3-ds.yaml`. Item 6 remains DEF-UI-R2-885. Control-fill is defined by `color.md` section 2.1
(`ThemeColors::control_fill`); its citation by the workspace documents is DEF-UI-R3-644.

Status at round 4 (conv-r4-ds): the DS side of item 1 is complete, including the viewport floor of ADR-0992
(`tokens.md` section 6, 480 x 320, checked against `ShellLimits` by AC-DS-005.4 and TEST-DS-032 (c)). The
floating default of item 2 is `ShellMetrics::float_default_w` x `float_default_h` (280 x 320); in the current tree
`docking.md` section 8 (lines 263 and 396) reads that function, so no 360 x 280
figure remains there. Control-fill is defined in `color.md` section 2.1; the workspace documents still say no such
token exists, raised as DEF-UI-R4-705. Resolutions are recorded in `reviews/resolutions/r4-ds.yaml`.

Status at round 5 (conv-r5-ds): the `MIN_PANEL_W` and `MIN_PANEL_H` names of item 1 are withdrawn (DEF-DS-R3-632).
`tokens.md` section 6.1 holds no MIN_PANEL row and no shell constant reads those names, so the list above names
only `ShellMetrics` readings that exist. The dock-layout minima stay `SIDE_DOCK_MIN_W` (200) and `BOTTOM_DOCK_MIN_H`
(120) of `application-shell/types.md` section 9.1; the content floors are `PanelMetrics::side_min_w` (160) and
`bottom_min_h` (96). The viewport floor is 480 x 320 in both documents. The reference metric set of the workspace
layout tables is the one of `application-shell/types.md` section 9.1a (work area `W - 40`, `H - 80`), as
`tokens.md` section 6.1 states (DEF-DS-R4-701).

## Contract issues

1. **egui 0.38.0 names.** Verified on docs.rs: `FontDefinitions::empty()` (egui 0.38.0) and the
   accesskit 0.25.2 `Role` variants used by the components (`ColorWell`, `ListBox`, `ListBoxOption`,
   `SpinButton`, `Slider`, `Splitter`, `Tree`, `TreeItem`, `Table`, `ColumnHeader`, `Row`, `Cell`,
   `TabList`, `Tab`, `TabPanel`, `RadioButton`, `RadioGroup`, `CheckBox`, `ComboBox`, `TextInput`,
   `Image`, `Group`, `Button`). Still provisional: the names listed in `egui-mapping.md` section 8
   (`Visuals::handle_shape`, `ScrollStyle` fields, `Context::set_style_of` and `set_theme`,
   `Style::interaction`, `Widgets` and `WidgetVisuals` fields). The implementer confirms each on
   docs.rs or the crate source and records the crate path and line in this item before the first build.
2. **Font metrics.** `tokens.md` section 3.2 fixes row heights in points rather than deriving them
   from font metrics. egui lays text out with the font's own metrics, so a glyph run may be taller
   than the row height for some strings; components clip to the row. The PLAT or renderer owner is
   asked to confirm that clipping is acceptable (no change to the values).
3. **Font pins.** `tokens.md` section 3.1 pins the release tags and archive sizes, taken from the upstream
   GitHub releases API (which publishes no digest for either archive). The manifest is the pin: the per-file
   SHA-256 values are recorded in `eidovra-ui/assets/fonts/MANIFEST.toml` when the files are vendored from
   those archives, and AC-DS-002.2 is checked against that file. The hash values do not exist in this
   specification; the vendoring step is the only point where they can be computed.
4. **Undo grouping of repeated keys.** `numeric-and-curves.md` section 1.4 leaves the grouping of
   auto-repeat key presses to the history owner (PER). Requested: a rule that repeated presses of
   the same field within a fixed window form one undo entry.
5. **Golden set digest.** `icons.md` section 10 names `eidovra-ui/assets/icons/golden/SHA256SUMS`,
   written when the generator output is first produced.

## Decisions recorded here (not contract issues)

- The `Radii` and `Strokes` types hold `u8` and `f32`, the egui field types, so that the token set maps
  without conversion (ADR-0950).
- Tooltip and menu text chords follow ADR-0497 for `Mod`.
- Fonts: four files only, no egui defaults (ADR-0959).
- Pointer targets: ADR-0958 rule P1 with classes E1 to E4 and the touch minimum.
- Icons: one 1x mask per key, drawn at `k = round_half_even(s)` device pixels per mask pixel (ADR-0959).
