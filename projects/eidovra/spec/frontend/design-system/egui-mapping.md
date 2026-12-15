# Mapping tokens onto egui 0.38.0

Pinned by ADR-0900: `egui = "=0.38.0"`, `eframe = "=0.38.0"`.

Verification status of the names used here:

- **Verified on docs.rs for egui 0.38.0:** `Visuals` and `Spacing` field names used in sections 3 and
  5; `FontDefinitions::empty()` (section 1.3).
- **Provisional, owner DS (this document):** the names listed in section 8. Each is confirmed against
  the pinned crate before the first build, and the mapping intent (values) is binding in every case.
  Only the spelling may change.

## 1. Functions

### 1.1 build_style

```rust
pub fn build_style(tokens: &ThemeTokens, ui_scale: f64, input: InputMode) -> egui::Style;
pub fn scaled_metrics(tokens: &ThemeTokens, ui_scale: f64) -> ScaledMetrics;
```

- **Inputs:** one `ThemeTokens` value (`tokens.md` section 1); the UI scale `ui_scale` = `UiScale`
  percent divided by 100, in `[0.75, 2.0]` (`tokens.md` section 5.3); the `InputMode` (`tokens.md`
  section 2).
- **Output:** an `egui::Style` value. Pure: no context, no global state, no I/O. Calling it twice
  with the same input returns equal styles (TEST-DS-025).
- **Algorithm:** start from `egui::Style::default()`, then assign every field listed in sections 2
  to 6 and `Style::animation_time` (section 9) and `Style::interaction.tooltip_delay` (section 9 of
  `tokens.md`). Length fields are taken from `scaled_metrics(tokens, ui_scale)`, which multiplies the
  values of `tokens.md` sections 3.2, 4 and 5, and the hit minimums (section 5.2 of `tokens.md`), by
  `ui_scale`. Stroke widths, radii, colours and durations are not multiplied. Fields not listed keep the
  egui default and are listed in section 7.
- **`ScaledMetrics`** is a struct of the same field names as `Metrics` and `PanelMetrics` in
  `tokens.md`, with `f32` values. It is computed, never stored in a constant.

### 1.2 apply_to_egui

```rust
pub fn apply_to_egui(ctx: &egui::Context, active: &ThemeTokens, ui_scale: f64, input: InputMode);
```

- **Inputs:** the context; the active token set (its `theme` is the theme in use); the UI scale; the
  input mode.
- **Output:** none. Effect: the egui styles of **both** themes are replaced. The active one is
  `build_style(active, ui_scale, input)`. The inactive one is `build_style(theme_tokens(other,
  active.density), ui_scale, input)`, where `other` is the other `ThemeId`. The theme in use is set
  to `active.theme`.
- **Algorithm:** `ctx.set_style_of(egui::Theme::Dark, ...)` and `ctx.set_style_of(egui::Theme::Light,
  ...)` for the two styles, `egui::Theme::Dark` for `ThemeId::Dark` and `egui::Theme::Light` for
  `ThemeId::Light`; then `ctx.set_theme(...)` with the matching `ThemePreference`.
- **Errors:** none. The function cannot fail.
- **Triggers:** start; any change of `ThemeId`, `DensityMode`, `UiScale` or `InputMode`. Because both
  styles are rewritten on every call, a density change cannot leave the inactive theme at the old
  density, and a later theme switch shows the current density. Not per frame.

### 1.3 fonts

```rust
pub fn font_definitions() -> egui::FontDefinitions;
```

Returns `egui::FontDefinitions::empty()` (verified for 0.38.0) with the four bundled fonts inserted
(section 2.1). No egui default font is inserted (ADR-0959). Called once at start by the eframe
creation callback, before the first frame.

**Theme, density and scale as definitions (WG-6729, ADR-1162).** `build_style` takes the three from the preferences of the state, `UiState.prefs` (`application-shell/types.md` section 1):
`ds.theme_id(State)` is the `ThemeId` of `Preferences.theme` (`System` resolves to the `ThemeId` the host's colour-scheme report names and to `Dark` when the host reports nothing, `types.md` section 2.1; the report is
not part of the state, so `System` is `Dark` here), `ds.is_compact(State)` holds when `Preferences.density` is `Compact`, and `ds.scale(State)` is `Preferences.ui_scale` percent divided by 100 (one float division,
ADR-1160).

```noema ds.prefs
def ds.theme_id :: app_state -> int.
ds.theme_id(State) := case(theme(prefs(ui(State))), [ System() => 0, Light() => 1, Dark() => 0 ]).

def ds.is_compact :: app_state -> bool.
ds.is_compact(State) := case(density(prefs(ui(State))), [ Compact() => true, Standard() => false ]).

def ds.scale :: app_state -> f64.
ds.scale(State) := case(ui_scale(prefs(ui(State))), [ UiScale(P) => f64.of_int(P) / 100.0 ]).

def ds.px :: app_state -> f64 -> f64 -> f64.
ds.px(State, C, S) := ( ds.is_compact(State) -> C ; S ) * ds.scale(State).
```

## 2. Fonts and text styles

### 2.1 Font registration

| Font key (egui name) | Bytes from | Family |
|---|---|---|
| `inter-regular` | `include_bytes!("../assets/fonts/Inter-Regular.ttf")` | `Proportional`, only entry |
| `inter-medium` | `Inter-Medium.ttf` | `FontFamily::Name("inter-medium")` |
| `inter-semibold` | `Inter-SemiBold.ttf` | `FontFamily::Name("inter-semibold")` |
| `jetbrains-mono-regular` | `JetBrainsMono-Regular.ttf` | `Monospace`, only entry, and `FontFamily::Name("jetbrains-mono-regular")` |

`Proportional` is `[inter-regular]` and `Monospace` is `[jetbrains-mono-regular]`. Font data is
inserted with `FontData::from_static`.

### 2.2 TextStyle mapping

| egui key | Font | Size pt at `f = 1` | Token |
|---|---|---|---|
| `TextStyle::Small` | Proportional, Inter 400 | 11 | `small` |
| `TextStyle::Body` | Proportional, Inter 400 | 12 | `body` |
| `TextStyle::Button` | `FontFamily::Name("inter-medium")` | 12 | `body_strong` |
| `TextStyle::Heading` | `FontFamily::Name("inter-semibold")` | 13 | `heading` |
| `TextStyle::Monospace` | Monospace, JetBrains Mono 400 | 11 | `code` |
| `TextStyle::Name("numeric")` | `FontFamily::Name("jetbrains-mono-regular")` | 12 | `numeric` |
| `TextStyle::Name("numeric_small")` | Monospace | 11 | `numeric_small` |

`style.text_styles` is replaced with exactly these seven entries, with each size multiplied by
`ui_scale`. `style.override_font_id` is `None`.

`ds.text_style(State, I)` is the entry `I` of `style.text_styles`, `I` in `0..6` in the order of the table above (Small, Body, Button, Heading, Monospace, numeric, numeric_small),
each size multiplied by `ds.scale(State)`. `std.ui.Font` has two families, `Proportional` and `Monospace`, so the weights of `Button` (Inter Medium) and `Heading` (Inter SemiBold) are not stated
(ledger of WG-6729).

```noema ds.text_style
def ds.text_style :: app_state -> int -> ui.text_style.
ds.text_style(State, I) :=
    ( I == 0 -> TextStyle("Small", ds.size.small * ds.scale(State), Proportional())
    ; I == 1 -> TextStyle("Body", ds.size.body * ds.scale(State), Proportional())
    ; I == 2 -> TextStyle("Button", ds.size.body * ds.scale(State), Proportional())
    ; I == 3 -> TextStyle("Heading", ds.size.heading * ds.scale(State), Proportional())
    ; I == 4 -> TextStyle("Monospace", ds.size.code * ds.scale(State), Monospace())
    ; I == 5 -> TextStyle("numeric", ds.size.numeric * ds.scale(State), Monospace())
    ; TextStyle("numeric_small", ds.size.numeric_small * ds.scale(State), Monospace()) ).
```

## 3. Visuals

Values are `(Dark, Light)`. `C(x)` means the colour token `x` of `color.md` section 2.1 in the theme.

| Field | Value |
|---|---|
| `dark_mode` | `true`, `false` |
| `override_text_color` | `None` |
| `weak_text_color` | `Some(C(text_secondary))` |
| `weak_text_alpha` | `1.0` (unused once `weak_text_color` is set) |
| `hyperlink_color` | `C(info)` |
| `faint_bg_color` | `C(panel)` |
| `extreme_bg_color` | `C(sunken)` |
| `text_edit_bg_color` | `Some(C(sunken))` |
| `warn_fg_color` | `C(warning)` |
| `error_fg_color` | `C(error)` |
| `window_fill` | `C(raised)` |
| `window_stroke` | `Stroke { width: 1.0, color: C(divider) }` |
| `window_corner_radius` | `CornerRadius::same(0)` |
| `menu_corner_radius` | `CornerRadius::same(0)` (menus, including context menus, are radius 0; `tokens.md` section 7) |
| `window_shadow` | `Shadow::NONE` |
| `popup_shadow` | `Shadow::NONE` |
| `panel_fill` | `C(panel)` |
| `window_highlight_topmost` | `false` |
| `resize_corner_size` | `6.0` (named constant `RESIZE_CORNER_PT`, section 5.2) |
| `button_frame` | `true` |
| `collapsing_header_frame` | `false` |
| `indent_has_left_vline` | `false` |
| `slider_trailing_fill` | `false` |
| `image_loading_spinners` | `false` |
| `interact_cursor` | `None` |
| `disabled_alpha` | `1.0`: disabled widgets are styled explicitly with `text_disabled` and `disabled_bg` by the component layer |
| `text_cursor` | `TextCursorStyle { stroke: Stroke { width: 1.0, color: C(accent) }, ..default }` |
| `striped` | `false` (deprecated in 0.38, set for clarity) |
| `handle_shape` | `HandleShape::Rect { aspect_ratio: 0.5 }` (provisional, section 8) |
| `clip_rect_margin` | default (deprecated) |
| `grid`, `table` | default |
| `code` | default |
| `numeric_color_space`, `text_options`, `ime_composition` | default |

### 3.1 Selection

`visuals.selection.bg_fill = C(selection_bg)`; `visuals.selection.stroke = Stroke { width: 1.0,
color: C(accent) }`. The selection stroke is the outline of a selected selectable label, the `accent` role of
section 4, item 8. It is not a focus indicator: the focus ring of `tokens.md` section 10 (`focus_ring`) is the only
focus indicator, and a selected label draws its selection stroke whether or not keyboard modality is set.

### 3.2 Widget states

`visuals.widgets` has five `WidgetVisuals`: `noninteractive`, `inactive`, `hovered`, `active`,
`open`. Each `WidgetVisuals` has `bg_fill`, `weak_bg_fill`, `bg_stroke`, `corner_radius`,
`fg_stroke`, `expansion`.

| Widget state | bg_fill | weak_bg_fill | bg_stroke | corner_radius | fg_stroke | expansion |
|---|---|---|---|---|---|---|
| `noninteractive` | `C(panel)` | `C(panel)` | 1.0 `C(divider)` | 0 | 1.0 `C(text_primary)` | 0.0 |
| `inactive` (default control) | `C(raised)` | `C(raised)` | 1.0 `C(control_border)` | 4 | 1.0 `C(text_primary)` | 0.0 |
| `hovered` | `C(hover)` | `C(hover)` | 1.0 `C(control_border)` | 4 | 1.0 `C(text_primary)` | 0.0 |
| `active` (pressed) | `C(pressed)` | `C(pressed)` | 1.0 `C(control_border)` | 4 | 1.0 `C(text_primary)` | 0.0 |
| `open` (popup owner) | `C(selection_bg)` | `C(selection_bg)` | 1.0 `C(control_border)` | 4 | 1.0 `C(text_primary)` | 0.0 |

The `open` state fills the owner of an open popup with `selection_bg`, so an open menu title reads as the Highlighted row of its menu (`chrome.md` section 4.1, WG-6997); the host draws a menu title with the `hovered` and `open` fills over its whole padded box.

`expansion` is 0.0 for every state: no widget grows on hover, which keeps layout stable. Stroke
widths are 1.0 everywhere (`tokens.md` section 7).

Checked and active toggles are drawn by the component layer, not by these states (`controls.md`).

`ds.widget_visuals(T, I)` is the row `I` of the table above, `I` in `0..4` in the order noninteractive, inactive, hovered, active, open (the order of `std.ui.Style.widgets`) in the theme `T`.
The fields are `bg_fill`, `weak_bg_fill`, `bg_stroke` width and colour, `corner_radius`, `fg_stroke` width and colour, `expansion`.

```noema ds.widget_visuals
def ds.widget_visuals :: int -> int -> ui.widget_visuals.
ds.widget_visuals(T, I) :=
    ( I == 0 -> WidgetVisuals(theme.panel(T), theme.panel(T), 1.0, theme.divider(T), 0, 1.0, theme.text_primary(T), 0.0)
    ; I == 1 -> WidgetVisuals(theme.raised(T), theme.raised(T), 1.0, theme.control_border(T), 4, 1.0, theme.text_primary(T), 0.0)
    ; I == 2 -> WidgetVisuals(theme.hover(T), theme.hover(T), 1.0, theme.control_border(T), 4, 1.0, theme.text_primary(T), 0.0)
    ; I == 3 -> WidgetVisuals(theme.pressed(T), theme.pressed(T), 1.0, theme.control_border(T), 4, 1.0, theme.text_primary(T), 0.0)
    ; WidgetVisuals(theme.selection_bg(T), theme.selection_bg(T), 1.0, theme.control_border(T), 4, 1.0, theme.text_primary(T), 0.0) ).
```

### 3.3 Component-applied tokens

Tokens with no egui field are read by components or by the shell. Each row names its reader.

| Token | Reader |
|---|---|
| `app_background` | shell root frame, painted behind all docks |
| `success` | status components (`controls.md` section 1.4, `structure.md` section 2.7) |
| `on_accent` | checked toggle and checkbox glyphs (`controls.md` sections 3, 4) |
| `accent_hover` | checked toggle hover (`controls.md` section 3) |
| `viewport_checker_a`, `viewport_checker_b` | viewport canvas backdrop (`color.md` section 6) |
| `selection_overlay` | viewport selection outline |
| `drop_target_fill` | docking and tree drop target area (`docking.md` section 8.4) |
| `focus_ring` | focus outline of every control (`tokens.md` section 10) |

## 4. Accent call sites

The **single accent-role list**. Only these places may use `C(accent)`, `C(focus_ring)`,
`C(accent_hover)` or `C(selection_overlay)`. Every component document cites this list and no other.
`color.md` REQ-DS-015 enforces it.

1. Focus outline of any control (`tokens.md` section 10).
2. Fill of a checked toggle and of a checked radio dot background.
3. Accent bar of the selected tab of a tab strip (2 pt along its top edge, `Style.controls.tab_accent`; ADR-1649).
4. Text caret (`text_cursor`).
5. Selection outline overlay in the viewport (`color.md` section 6).
6. Progress bar fill and the slider filled track, `C(accent)` at 1.0 alpha.
7. Drop-target outline (insertion line or target outline) during docking, tree drag and table drag.
8. Selection stroke of a selected selectable label (section 3.1).
9. Playhead: the 1 pt vertical line of the timeline and of the curve widget.
10. Selected curve keys and selected timeline key markers.
11. Splitter hover and drag line (1 pt).
12. Border of a `DefaultAction` button (1 pt).
13. The outline of the selected tool slot, the selected layer row and the symmetry control while symmetry is on (1 pt).
14. Slider filled track (`Style.controls.slider_fill`) and the fill of a checked checkbox (`Style.controls.check_on`); items 2 and 6 for the `std.ui` elements.
15. The unsaved-document dot of the info row (`documents-and-fullscreen.md`).

The drop-target **area** fill is `drop_target_fill`, not accent (item 7 is the outline only).

## 5. Spacing and metric mapping

`style.spacing` is set from `ScaledMetrics` and `SpacingScale` for the active density.

| Spacing field | Compact | Standard | Token |
|---|---|---|---|
| `item_spacing` | `(xs, 0)` = `(4.0, 0.0)` | `(s, xs)` = `(6.0, 4.0)` | section 4 of `tokens.md` |
| `window_margin` | `Margin::same(s)` = 6 | `Margin::same(m)` = 8 | panel padding |
| `button_padding` | `(s, 0)` = `(6.0, 0.0)` | `(m, 0)` = `(8.0, 0.0)` | button horizontal padding |
| `menu_margin` | left and right `m` = 8, top and bottom `xs` = 4 | left and right `m` = 8, top and bottom `s` = 6 | menu padding |
| `indent` | 12.0 | 14.0 | `Metrics::indent` |
| `interact_size` | `(24.0, 24.0)` x `ui_scale` for `Pointer`; `(32.0, 32.0)` for `Touch`, not multiplied (ADR-0958) | `tokens.md` section 5.2 |
| `slider_width` | `SLIDER_LEN_PT` = 120.0 | 120.0 | section 5.2 |
| `slider_rail_height` | `SLIDER_RAIL_PT` = 4.0 | 4.0 | section 5.2 |
| `combo_width` | `COMBO_MIN_PT` = 120.0 | 120.0 | section 5.2 |
| `combo_height` | `Metrics::control_slot_h` = 24.0 | 24.0 | |
| `text_edit_width` | `TEXT_EDIT_W_PT` = 160.0 | 160.0 | section 5.2 |
| `extra_text_line_spacing` | 0.0 | 0.0 | |
| `icon_width` | `ICON_SLOT_PT` = 14.0 | 14.0 | section 5.2 |
| `icon_width_inner` | `ICON_INNER_PT` = 8.0 | 8.0 | section 5.2 |
| `icon_spacing` | `s` = 6.0 | 6.0 | section 4 of `tokens.md` |
| `default_area_size` | `DEFAULT_AREA_PT` = (240.0, 200.0) | same | section 5.2 |
| `tooltip_max_w` | 280.0 | 280.0 | `PanelMetrics::tooltip_max_w`, `chrome.md` section 3 |
| `menu_width` | 200.0 | 200.0 | `chrome.md` section 4 (minimum width) |
| `menu_spacing` | 0.0 | `xxs` = 2.0 | |
| `indent_ends_with_horizontal_line` | `false` | `false` | |
| `scroll` | `ScrollStyle` per section 6 | same | |

Every value is multiplied by `ui_scale` in `ScaledMetrics`, except the spacing of `xs`, `s` and `m`
values that are themselves scaled through their token. The egui field receives the scaled number.

### 5.1 Derived values

`combo_height` equals `control_slot_h`. `window_margin` is the panel padding. `menu_margin` is the menu
popup padding.

`interact_size` is the minimum control size (WG-6861). Noema's host does not apply it: it draws a `Button`, a `Number` or a `Field` in exactly the rectangle the view gives it, and reports one smaller than `interact_size` by kind,
id and label instead of growing it (`std.ui`, the minimum control size is a style metric the program reads). The view therefore gives every such node `ds.control_slot_h` points or more in each direction, which is
`interact_size` at the reference scale; the layout rule of `application-shell/view-models.md` section 1 (REQ-UI-112) checks it for every panel and workspace.

### 5.2 Named egui-level constants

These constants are the single definition of the egui-level dimensions used by the components and by
this mapping. They are in `egui_map.rs` and in no other file.

| Constant | Value pt | Used by |
|---|---|---|
| `RESIZE_CORNER_PT` | 6.0 | egui resize corner (`resize_corner_size`) |
| `SLIDER_LEN_PT` | 120.0 | slider rail length minimum (`numeric-and-curves.md` section 2.1) |
| `SLIDER_RAIL_PT` | 4.0 | slider rail and filled track height |
| `COMBO_MIN_PT` | 120.0 | egui combo width default |
| `TEXT_EDIT_W_PT` | 160.0 | egui text edit default width |
| `ICON_SLOT_PT` | 14.0 | icon slot width of an egui-drawn row |
| `ICON_INNER_PT` | 8.0 | icon inner width of an egui-drawn row |
| `DEFAULT_AREA_PT` | (240.0, 200.0) | egui default area size |

Component dimensions are in the metrics table of `frontend/components/index.md` section 6.1.

## 6. Scrollbars

`style.spacing.scroll` is a `ScrollStyle` set to the solid, non-floating variant with bar width
`scroll_bar_w` of `Metrics` (6 Compact, 8 Standard). The pointer hit column is `scroll_hit_w` (24 pt,
`tokens.md` section 5), with the thumb drawn centred in it at the viewport edge. The thumb colour is
`C(control_border)` in both themes, fully opaque; the track is not drawn (transparent). Exact field
names of `ScrollStyle` are provisional (section 8); the required values are these.

**`build_style` as a definition (WG-6729).** `ds.style(State)` is `build_style(tokens, ui_scale, Pointer)` as a `std.ui.Style`, with the theme, density and scale of `UiState.prefs` (`ds.theme_id`, `ds.is_compact`,
`ds.scale`, ADR-1162; REQ-DS-020). The fields of `std.ui.Style` take, in their order: `dark_mode` (section 3: true for the dark theme); `panel_fill` `C(panel)`; `window_fill` `C(raised)`; `window_stroke` 1.0 `C(divider)`;
`faint_bg` `C(panel)`; `extreme_bg` `C(sunken)`; `text_edit_bg` `C(sunken)`; `warn_fg` `C(warning)`; `error_fg` `C(error)`; `hyperlink` `C(info)`; `weak_text` `C(text_secondary)`; `selection_bg` `C(selection_bg)`; the
selection stroke 1.0 `C(accent)` (section 3.1); the five `widgets` (section 3.2); then the lengths of sections 5 and 6, each a Compact and a Standard value multiplied by the scale (`ds.px`): `item_spacing` (4, 0) or (6, 4),
`button_padding` (6, 0) or (8, 0), `menu_margin` 8, `window_margin` 6 or 8, `interact_size` (24, 24), `icon_width` 14, `icon_spacing` 6, `scroll_bar_width` 6 or 8; the seven `text_styles` (section 2.2); `animation_time` 0.0
(section 7); and `pressed`, the look of a held button (`chrome.md` section 2.1, owner decision B1 of Noema's
`docs/design/std-ui-icon-pressed.md`): fill `C(pressed)`, `edge_dark` `C(pressed_edge_dark)`, `edge_light` `C(pressed_edge_light)`,
and an edge width and content offset of `round_half_even(s)` points, at least 1, for the scale `s` (`ds.pressed_step`); and `icons`, the icon palette of the theme (`icons.md` section 7.1, `theme.icon_palette(T)`); and `tooltips` (WG-6857, ADR-1553; `chrome.md` section 3.3): the three tooltip preferences of `UiState.prefs`, the explain key of the keymap (`ui.explain_key`, `application-shell/help.md` section 4), the tooltip maximum width 280 (`PanelMetrics::tooltip_max_w`) and the explainer maximum width and height 420 and 360. Stroke widths, radii and durations are not multiplied. `std.ui.Style.menu_margin` is one number, while section 5 gives `menu_margin` two (left and right 8, top and bottom 4 or 6): the horizontal value is taken
(ledger of WG-6729). The fields of section 7 that the std type does not carry are not stated.

**The look controls (ADR-1646).** `ds.controls(T)` is `Style.controls` (Noema `docs/design/ui-elements.md` section 9): the tokens
the host reads to draw `Checkbox`, `Slider`, `Tab`, `TabStrip`, `Dropdown` popups and the marks.
The tab tokens are the rule of `chrome.md` section 5 (ADR-1649): `tab_fill` `sunken` (the strip), `tab_text` `text_secondary`, `tab_active_fill` `panel` (the body's surface), `tab_active_text` `text_primary`,
`tab_accent` `accent` and `tab_accent_w` 2 (the bar on the top of the selected tab), `tab_radius` 4, `tab_edge` `divider`, `tab_hover_fill` `hover`, `tab_raise` `ds.space.xxs`, `tab_sep_h` 16 and `tab_inset` `ds.space.xs` (the free space at the strip's end; the first tab is flush with its start). Every colour is a theme token; every radius is `Radii::control` (4) or `Radii::panel` (6).
The marks are 1-bit masks written as text (`#` covered, `.` empty), so the host holds no icon art.
The face padding `pad_x` is `ds.content_inset` (8, `tokens.md` section 4.1): the padding of every face and of every menu bar title (`chrome.md` section 4.1, WG-6997).

```noema ds.controls
def ds.mask.of :: str -> int -> int -> ui.mask.
ds.mask.of(S, W, H) := Mask(W, H, array.tabulate(W * H, I, ( str.byte_at(S, I) == 35 -> 1 ; 0 ))).

def ds.marks :: ui.marks.
ds.marks := Marks(ds.mask.of("#.....#.#...#...#.#.....#...", 7, 4), ds.mask.of("........#.......###.....##.##...##...##.##.....###.......#.....", 9, 7),
                  ds.mask.of("...#.....###...#####.#######", 7, 4), ds.mask.of("#######.#####...###.....#...", 7, 4)).

def ds.controls :: int -> ui.controls.
ds.controls(T) :=
    Controls(ds.content_inset, 6, 4, 14, 3, theme.accent(T), theme.control_border(T), theme.on_accent(T),
             4, theme.divider(T), theme.accent(T), 6, theme.text_primary(T),
             theme.sunken(T), theme.text_secondary(T), theme.panel(T), theme.text_primary(T), theme.accent(T), 2, 4,
             theme.raised(T), theme.divider(T), 1.0, 4, theme.menu_hover(T), 24, ds.marks, theme.selection_bg(T), theme.accent(T),
             theme.divider(T), theme.hover(T), ds.space.xxs, 16, ds.space.xs).

```

```noema ds.style
def ds.style :: app_state -> ui.style.
ds.style(State) :=
    T is ds.theme_id(State),
    Style(ds.theme_id(State) == 0, theme.panel(T), theme.raised(T), 1.0, theme.divider(T),
          theme.panel(T), theme.sunken(T), theme.sunken(T), theme.warning(T), theme.error(T),
          theme.info(T), theme.text_secondary(T),
          theme.selection_bg(T), 1.0, theme.accent(T),
          array.tabulate(5, I, ds.widget_visuals(T, I)),
          ds.px(State, 4.0, 6.0), ds.px(State, 0.0, 4.0), ds.px(State, 6.0, 8.0), ds.px(State, 0.0, 0.0),
          ds.px(State, 8.0, 8.0), ds.px(State, 6.0, 8.0), ds.px(State, 24.0, 24.0), ds.px(State, 24.0, 24.0),
          ds.px(State, 14.0, 14.0), ds.px(State, 6.0, 6.0), ds.px(State, 6.0, 8.0),
          array.tabulate(7, I, ds.text_style(State, I)),
          0.0,
          Pressed(theme.pressed(T), theme.pressed_edge_dark(T), theme.pressed_edge_light(T),
                  f64.of_int(ds.pressed_step(State)), ds.pressed_step(State)),
          theme.icon_palette(T),
          Tooltips(tips_enabled(tooltips(prefs(ui(State)))), tips_delay_ms(tooltips(prefs(ui(State)))),
                   tips_explain_on_focus(tooltips(prefs(ui(State)))), ui.explain_key(State), 280, 420, 360),
          ds.controls(T)).

def ds.pressed_step :: app_state -> i32.
ds.pressed_step(State) := max(1, f64.round_half_even(ds.scale(State))).
```

## 7. Fields left at egui default

These fields are not used by the UI and keep the egui 0.38.0 default: `Style::debug`,
`Style::explanation_tooltips`, `Style::wrap_mode`, and the `Visuals` fields `text_options` and
`numeric_color_space`. Any other field added by a later egui version is left at its default until a
new ADR maps it.

Set by `build_style` outside sections 3 to 6:

- `Style::animation_time = 0.0` (`tokens.md` section 9; chrome has no transitions).
- `Style::interaction.tooltip_delay = Motion::tooltip_delay_ms / 1000` (`tokens.md` section 9). The
  chrome tooltip is drawn by egui with this delay, so the tooltip delay is set from the token only.

## 8. Provisional names

The following names are from the design and are not yet confirmed against the egui 0.38.0 source:

- `Visuals::handle_shape` with `HandleShape::Rect { aspect_ratio }`.
- `ScrollStyle` field names for the solid, non-floating variant and bar width.
- `Context::set_style_of` and `Context::set_theme` signatures in egui 0.38.0.
- `Style::interaction` and its `tooltip_delay` field.
- `Widgets`, `WidgetVisuals`, `Selection`, `Stroke` and `CornerRadius` field names used in section 3.

Confirmation is a build precondition. The implementer records the crate path and line of each name in
`frontend/design-system/_interfaces.md` (Contract issues, item 1). Until then the names are provisional
and the mapping's intent is binding.

### 8.1 AccessKit roles used by the components (verified)

The role names used by `frontend/components/` are variants of the `accesskit::Role` enum of accesskit
0.25.2, the version egui 0.38.0 pins. They were checked on docs.rs (`enum.Role.html`, crate version shown
as 0.25.2) when this table was written; every name below is a variant of that enum. A component names a
role only from this table. A role missing from the table is a deficiency against the component document,
never a closest-role substitution.

| Role variant | Used for | Component section |
|---|---|---|
| `Button` | push button, icon button, plain command button | `controls.md` sections 2 and 3 |
| `CheckBox` | checkbox, tri-state checkbox | `controls.md` section 4 |
| `RadioButton` | radio option | `controls.md` section 4 |
| `RadioGroup` | container of radio options | `controls.md` section 4 |
| `ComboBox` | dropdown field | `controls.md` section 5 |
| `ListBox` | dropdown popup list | `controls.md` section 5 |
| `ListBoxOption` | row of the dropdown popup list | `controls.md` section 5 |
| `TextInput` | single-line text field | `controls.md` section 6 |
| `SpinButton` | numeric field | `numeric-and-curves.md` section 1 |
| `Slider` | slider | `numeric-and-curves.md` section 2 |
| `ColorWell` | colour swatch and colour picker square | `controls.md` section 8 |
| `Group` | curve plot with a label; property row group | `numeric-and-curves.md` section 3; `structure.md` section 6 |
| `Image` | curve key marker | `numeric-and-curves.md` section 3 |
| `Cell` | timeline cell; table cell | `numeric-and-curves.md` section 4; `structure.md` section 3 |
| `Tree` | tree container | `structure.md` section 2 |
| `TreeItem` | tree row | `structure.md` section 2 |
| `Table` | table container | `structure.md` section 3 |
| `ColumnHeader` | table column header | `structure.md` section 3 |
| `Row` | table row | `structure.md` section 3 |
| `TabList` | tab strip | `structure.md` section 4 |
| `Tab` | tab | `structure.md` section 4 |
| `TabPanel` | panel shown by the active tab | `structure.md` section 4 |
| `Splitter` | splitter handle | `structure.md` section 5 |

The table is the complete set for the catalogue. `Switch` is not in the catalogue (`controls.md` section 4 and ADR-0955).

## 9. Requirements

### REQ-DS-019 — One pure style builder

- **Statement:** The egui style is produced only by `build_style` from a `ThemeTokens` value, a UI scale and an input mode, and every field in sections 3 to 6 and section 7's two explicit assignments is assigned from those inputs.
- **Priority:** must

#### AC-DS-019.1 — Determinism

- **Criterion:** `build_style(t, u, i) == build_style(t, u, i)` for each of the four token sets, for `u` in {0.75, 1.0, 2.0} and both `InputMode` values, comparing all fields in sections 3 to 7 by value.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, ds.style_prefs_case, all(M, input_mode,
        holds(ds.style_in_mode(ds.state_of(P), M) == ds.style_in_mode(ds.state_rebuilt_of(P), M)))).
evidence := exhaustive.
```

#### AC-DS-019.2 — Completeness

- **Criterion:** A test sets every field named in sections 3 to 6 and the two section 7 assignments to a sentinel value, calls `build_style`, and asserts each sentinel was overwritten by the token-derived value. Fields of section 7 not named as assignments are asserted unchanged from `Style::default()`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, ds.style_field_named,
        holds(ds.build_style_field_from_sentinel(F) == ds.token_derived_value(F) and ds.build_style_field_from_sentinel(F) \== ds.sentinel(F)))
    & all(F, ds.style_field_section_7_unnamed, holds(ds.build_style_field_from_sentinel(F) == ds.style_default_field(F))).
evidence := [exhaustive, exhaustive].
```

### REQ-DS-020 — Theme, density and scale switch within one frame

- **Statement:** A theme, density, UI scale or input-mode change takes effect on the next frame with no intermediate state drawn, and both theme styles are rewritten on every change.
- **Priority:** must

#### AC-DS-020.1 — Next-frame application

- **Criterion:** After a `ThemeId` change command is processed, the frame that follows draws with the new theme; a ui-interaction test records the rendered colour of `app_background` in frame N+1 and asserts it equals the new theme value.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [app(theme("dark"))].
do := [command(theme_change("light")), next_frame].
expect := [app_background_rendered_frame_n_plus_1 == theme.app_background(1)].
```

#### AC-DS-020.2 — Both themes rewritten

- **Criterion:** Starting in Dark Compact, change density to Standard, then switch to Light: after the switch the Light style's `interact_size`, `item_spacing` and text sizes equal the Standard values (unit test over the two styles returned by the style context).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preferences(theme("dark"), density(Compact()))].
do := [density_change(Standard()), theme_change("light")].
expect := [light_style_interact_size == standard_interact_size, light_style_item_spacing == standard_item_spacing, light_style_text_sizes == standard_text_sizes].
```

### REQ-DS-021 — Font registration once

- **Statement:** Fonts are registered once at start and never re-registered on theme, density or scale change.
- **Priority:** must

#### AC-DS-021.1 — Single registration

- **Criterion:** `font_definitions()` is called exactly once per process (a counter in the creation callback asserts 1) across a run that switches theme, density and UI scale five times.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [application_run(counter_on_font_definitions)].
do := [repeat(5, [switch_theme, switch_density, switch_ui_scale])].
expect := [font_definitions_calls == 1].
```

### REQ-DS-022 — Scale factor handling

- **Statement:** The host scale factor (`pixels_per_point`) is clamped to `[1.0, 4.0]`; the UI scale is `UiScale` percent over 100 in `[0.75, 2.0]`; every token value stays in points.
- **Priority:** must

#### AC-DS-022.1 — Clamp

- **Criterion:** Scale values 0.5, 1.0, 2.0 and 5.0 for `pixels_per_point` produce 1.0, 1.0, 2.0 and 4.0; UI scales 0.5, 0.75, 1.0 and 2.5 produce 0.75, 0.75, 1.0 and 2.0; no `ThemeTokens` value changes.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ds.clamp_pixels_per_point(0.5) == 1.0 and ds.clamp_pixels_per_point(1.0) == 1.0 and ds.clamp_pixels_per_point(2.0) == 2.0 and ds.clamp_pixels_per_point(5.0) == 4.0
        and ds.clamp_ui_scale(0.5) == 0.75 and ds.clamp_ui_scale(0.75) == 0.75 and ds.clamp_ui_scale(1.0) == 1.0 and ds.clamp_ui_scale(2.5) == 2.0
        and ds.theme_tokens_after_scaling == ds.theme_tokens).
evidence := concrete.
```

#### AC-DS-022.2 — Scaled metrics

- **Criterion:** At UI scale 1.5 the `scaled_metrics` value of `control_slot_h` in Compact is 36.0 and of `panel_padding` is 9.0; `scaled_metrics` never writes a token constant (unit test compares the constant before and after).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(control_slot_h(ds.scaled_metrics(ds.compact_tokens(), 1.5)) == 36.0 and panel_padding(ds.scaled_metrics(ds.compact_tokens(), 1.5)) == 9.0)
    & all(U, f64,
        holds(0.75 =< U and U =< 2.0)
        => holds(ds.token_constants_after_scaled_metrics(U) == ds.token_constants())).
evidence := [concrete, universal].
```

## 10. Invariants

### INV-DS-005 — Style is a function of tokens and scale

- **Statement:** The egui style of the UI after `apply_to_egui(ctx, t, u, i)` equals `build_style(t, u, i)` in every field of sections 3 to 7, for the active theme.
- **Verification:** unit

```formal
statement := all(C, ds.style_case, all(F, ds.style_field,
        holds(ds.applied_style_field(C, F) == ds.build_style_field(C, F)))).
evidence := universal.
```

## 11. Testing requirements

- TEST-DS-025 verifies AC-DS-019.1, AC-DS-019.2, INV-DS-005 (unit).
- TEST-DS-026 verifies AC-DS-020.1, AC-DS-020.2 (ui-interaction across theme and density switches).
- TEST-DS-027 verifies AC-DS-021.1 (integration).
- TEST-DS-028 verifies AC-DS-022.1, AC-DS-022.2 (unit).

### TEST-DS-025 — Builder determinism and completeness

- **Verifies:** AC-DS-019.1, AC-DS-019.2, INV-DS-005
- **Method:** unit.

### TEST-DS-026 — Next-frame theme and density

- **Verifies:** AC-DS-020.1, AC-DS-020.2
- **Method:** ui-interaction.

### TEST-DS-027 — Single font registration

- **Verifies:** AC-DS-021.1
- **Method:** integration.

### TEST-DS-028 — Scale clamp and scaled metrics

- **Verifies:** AC-DS-022.1, AC-DS-022.2
- **Method:** unit.

## 12. Edge cases

- Host scale factor changes while a popup is open: the popup keeps its size until closed; its next
  opening uses the new scale.
- A dock layout with a sub-minimum width after a density or UI scale change: the shell clamps widths
  with `PanelMetrics` (`tokens.md` section 6) at the next layout pass.
- `UiScale` values outside `[0.75, 2.0]` are refused by the shell before `build_style` is called.

## 13. Resource constraints

`build_style` allocates one `Style` value per call (a few kilobytes); it is called at most on theme,
density, scale or input events.

## 14. Platform considerations

Identical on all hosts. The browser host sets the scale from `devicePixelRatio` through the eframe
web runner; native from winit. Font bytes are compiled into both binaries. Touch input is reported by
the host as `InputMode::Touch`.

## 15. Security considerations

No style value comes from untrusted input. Preference values are validated to enum values before
`build_style` is called.

## 16. Interaction behaviour

Theme, density and scale switches are applied from the preference command result; there is no
in-chrome animation (`tokens.md` section 9).

## 17. Error behaviour

None. `build_style`, `scaled_metrics` and `apply_to_egui` are total.

## 18. Mathematical semantics

Scale clamp: `s' = min(max(s, 1.0), 4.0)`. Point to physical: `physical = points * s'`. UI scale:
`f = clamp(percent, 75, 200) / 100`. Scaled length: `points * f`. Device multiple of an icon:
`k = round_half_even(s')` (`icons.md` section 3.1).

## 19. Testing requirements

See section 11.

## 20. Acceptance criteria

The `AC-DS-019.*` to `AC-DS-022.*` headings of section 9.

## References

- egui 0.38.0 `Visuals`, https://docs.rs/egui/0.38.0/egui/style/struct.Visuals.html
- egui 0.38.0 `Spacing`, https://docs.rs/egui/0.38.0/egui/style/struct.Spacing.html
- egui 0.38.0 `FontDefinitions`, https://docs.rs/egui/0.38.0/egui/struct.FontDefinitions.html (verified: `empty()` exists)
- egui 0.38.0 `Widgets` and `WidgetVisuals`, https://docs.rs/egui/0.38.0/egui/style/struct.Widgets.html
- egui 0.38.0 `Style`, https://docs.rs/egui/0.38.0/egui/style/struct.Style.html
- egui 0.38.0 `Context::set_style_of`, https://docs.rs/egui/0.38.0/egui/struct.Context.html
- accesskit 0.25.2 `Role`, https://docs.rs/accesskit/latest/accesskit/enum.Role.html (verified role names used by the components)
- eframe, https://github.com/emilk/egui/tree/0.38.0/crates/eframe
