# Colour tokens, surfaces and contrast

Colours are sRGB 8-bit values written `#RRGGBB`, opaque, except the two tokens written `#RRGGBBAA`
in section 2.1. The dark theme is the default (`ThemeId::Dark`). The light theme is `ThemeId::Light`.

## 1. Rules

- One accent colour, `accent`, used only for the roles listed in `egui-mapping.md` section 4 (the
  single accent-role list). It is never a text colour, never a text background and never a
  translucent overlay. Components that need an accent-coloured shape cite that list.
- Text colours are only `text_primary`, `text_secondary`, `text_disabled`, and the four state text
  colours `error`, `warning`, `success`, `info`. `accent` is not a text colour in either theme.
- Status is never conveyed by colour alone: an error, warning, success or info message always has
  a text label and a glyph from the status keys of `icons.md` section 6.
- No token is a gradient. The two translucent-looking tokens of section 2 are opaque values
  computed from the accent (section 2.2), so no token has alpha except `selection_overlay`.

## 2. ThemeColors

### type:Color32

- **Owner:** DS

`egui::Color32` of the toolkit: four `u8` channels `r, g, b, a`, the alpha premultiplied, as the toolkit stores them.

```rust
pub struct Color32(pub [u8; 4]);   // r, g, b, a (premultiplied alpha)
```

### type:ThemeColors

- **Owner:** DS

```rust
use egui::Color32;

pub struct ThemeColors {
    // Surface hierarchy, back to front
    pub app_background: Color32,    // window background, behind all docks
    pub sunken: Color32,            // text fields, numeric fields, tree and list wells
    pub panel: Color32,             // docked panel body
    pub raised: Color32,            // buttons, popups, tooltips, dialogs (an active tab is `panel`, the body's surface)
    pub menu_bar: Color32,          // the menu bar's surface, its own band colour (WG-6997)
    pub viewport_checker_a: Color32,
    pub viewport_checker_b: Color32,
    // Interaction fills
    pub hover: Color32,             // fill of any hovered control or row
    pub menu_hover: Color32,        // a hovered menu title and a hovered menu or dropdown row (WG-6997)
    pub pressed: Color32,           // fill while a control is held down
    pub pressed_edge_dark: Color32, // top and left inset edge of a held button (chrome.md section 2.1)
    pub pressed_edge_light: Color32, // bottom and right inset edge of a held button (chrome.md section 2.1)
    pub control_fill: Color32,      // resting fill of workspace tool buttons and option fields (section 3)
    pub disabled_bg: Color32,
    pub selection_bg: Color32,      // selected row, selected text, selected cells
    // Lines
    pub divider: Color32,           // decorative 1 pt separators
    pub control_border: Color32,    // 1 pt border of a control that needs a visible boundary
    pub grid_line: Color32,         // 1 pt line of a cell grid (the timeline), at least 4.5:1 on raised (ADR-1648)
    pub grid_cross: Color32,        // tint of a cell grid's current column and active row, distinct from hover (ADR-1648)
    pub cel_active: Color32,        // fill of a cell grid's active cell, lighter than grid_cross (ADR-1648 item 12a)
    pub grid_field: Color32,        // the field beside and below a cell grid's cells, set apart from the cells' raised (ADR-1648 item 13)
    // Text
    pub text_primary: Color32,
    pub text_secondary: Color32,
    pub text_disabled: Color32,
    pub icon_disabled: Color32,     // outline slot of a disabled icon, at least 3:1 on raised and panel (ADR-1648)
    // Accent and focus
    pub accent: Color32,            // accent-role list, egui-mapping.md section 4
    pub accent_hover: Color32,      // accent fill on hover of a checked toggle, no text
    pub focus_ring: Color32,        // = accent in both themes
    pub on_accent: Color32,         // glyph colour on accent fills
    pub accent_fill: Color32,       // fill of the one selected item that carries on_accent text (ADR-1648)
    pub selection_overlay: Color32, // viewport selection outline, RGBA with alpha 0xE6 (section 2.2)
    pub drop_target_fill: Color32,  // opaque tint of accent over panel, section 2.2
    // States
    pub error: Color32,
    pub warning: Color32,
    pub success: Color32,
    pub info: Color32,
}
```

### 2.1 Values

| Token | Dark | Light |
|---|---|---|
| `app_background` | `#1B1D21` | `#E9EBEE` |
| `sunken` | `#16181C` | `#DDE0E5` |
| `panel` | `#22252A` | `#F5F6F8` |
| `raised` | `#2A2E35` | `#FFFFFF` |
| `menu_bar` | `#141619` | `#D3D7DD` |
| `viewport_checker_a` | `#2E3238` | `#D5D9E0` |
| `viewport_checker_b` | `#383D45` | `#E8EBF0` |
| `hover` | `#383F4A` | `#E2E6EC` |
| `menu_hover` | `#3C4350` | `#B0B8C4` |
| `pressed` | `#3F4655` | `#D6DBE3` |
| `pressed_edge_dark` | `#16181C` | `#7A808B` |
| `pressed_edge_light` | `#4B525D` | `#FFFFFF` |
| `control_fill` | `#2F343C` | `#E2E6EC` |
| `disabled_bg` | `#1F2227` | `#EEF0F3` |
| `selection_bg` | `#1F4470` | `#CFE3FA` |
| `divider` | `#3A404A` | `#C9CED6` |
| `control_border` | `#7A8190` | `#7A808B` |
| `grid_line` | `#969CA8` | `#646A74` |
| `grid_cross` | `#434D5F` | `#C8D0DD` |
| `cel_active` | `#626D84` | `#9AA7BC` |
| `grid_field` | `#373D47` | `#EDEFF3` |
| `text_primary` | `#E6E8EB` | `#1A1D22` |
| `text_secondary` | `#A3A9B3` | `#4A5059` |
| `text_disabled` | `#5F6670` | `#9AA1AB` |
| `icon_disabled` | `#7C828C` | `#868C96` |
| `accent` | `#3D8BD9` | `#1F6FD1` |
| `accent_hover` | `#448FDB` | `#195FB5` |
| `focus_ring` | `#3D8BD9` | `#1F6FD1` |
| `on_accent` | `#FFFFFF` | `#FFFFFF` |
| `accent_fill` | `#2F78C6` | `#1F6FD1` |
| `selection_overlay` | `#3D8BD9E6` | `#1F6FD1E6` |
| `drop_target_fill` | `#293E56` | `#C0D4EE` |
| `error` | `#F2766B` | `#B3261E` |
| `warning` | `#E0A23B` | `#8A5A00` |
| `success` | `#4CAF7A` | `#1E7A46` |
| `info` | `#6CB6F5` | `#1864A8` |

**Grid, selection and icon contrast (ADR-1648).** Three tokens carry rules rather than looks. `grid_line` is the 1-point line of a
cell grid (the timeline): at least 4.5:1 on `raised`, the grid's table fill, and at least 3:1 on the `hover`, `selection_bg` and `grid_field` tints its
lines cross, so a grid reads as a table and not as faint scoring (`control_border` is 3.49:1 and stays the border of controls).
A grid's selection is one family with the tabs' (the tab rule of ADR-1649): surfaces stay neutral and the accent is a 2-point bar or edge. `grid_cross` is the
muted slate of a grid's current column and active row (the cross-hair), its current item's header cell and its selected row's name cell, which
carry a 2-point `accent` bar; it is told from the `raised` field (at least 1.5:1) and from `hover` (at least 1.2:1), with `grid_line` at least
3:1 and text at least 4.5:1 on it. `cel_active` is the lighter neutral fill of the active cell, where the column and the row cross: at least
1.5:1 on `grid_cross`, with `text_primary` at least 3:1 on it. The position line is 2 points of `accent`. A grid uses no saturated fill for
selection (`accent_fill` and `selection_bg` are not used in it; ADR-1648 item 12b, replacing item 11c). `accent_fill` remains the filled
accent of controls, with `on_accent` text at 4.5:1. `icon_disabled` is the outline slot of a disabled icon (`icons.md` section 7.1): at
least 3:1 on `raised` and `panel`, so a disabled control is told from an enabled one by its colour, never by vanishing. The ratios are in
section 4.2.

`accent_hover` changed from `#4C9AE6` to `#448FDB` (dark) so that white glyphs on it pass 3:1
(section 4.2). Light `accent_hover` is unchanged.

`control_fill` has the values `hover` had before ADR-1648 item 13 (`#2F343C` dark, `#E2E6EC` light): its light value equals `hover`'s, its dark
value is the previous dark `hover`, so the resting fill of the workspace controls (tool buttons and option fields, `frontend/workspaces/`)
does not change when the dark `hover` is raised to be visible on a frameless grid cell. It is a separate token so that those controls name
their resting fill by role. Its luminances are the previous `hover`'s (section 4.2), so its contrast ratios are the previous `hover`'s.

**Hover, pressed and the field of a grid (ADR-1648 item 13).** A cell control with no frame (`CellButton`, `chrome.md` section 2.3) shows
hover and pressed only by its fill, so the dark `hover` and `pressed` are lighter than they were: `hover` `#383F4A` is 1.28:1 on
`raised` (was 1.09:1) and `pressed` `#3F4655` is 1.44:1 (was 1.19:1); the light values are unchanged (1.25:1 and 1.39:1). `grid_field`
is the colour of the field beside and below a grid's cells: a grey set apart from the cells' `raised` (1.25:1 dark, lighter than the
cells; 1.15:1 light, where it is darker than the white cells, because nothing is lighter than white), with the hint text
(`text_secondary`) at least 4.5:1 on it and `grid_line` at least 3:1 on it. The consequence of the lighter dark `hover` and `pressed` is
in section 4.2: `text_secondary` and `error` are no longer placed on them.

Selection text is `text_primary` in both themes. Selected text on `selection_bg` is therefore the
same colour token as unselected text.

**The two themes as definitions (WG-6729).** The `Dark` and `Light` columns of the table above are the definitions `theme.dark.<token>` and `theme.light.<token>` (28 each), each a `ui.color`
(`std.ui.Color`: four 8-bit channels, straight alpha; `#RRGGBB` is alpha 255 and `selection_overlay` is alpha `0xE6`), and `theme.<token>(T)` is the colour of the theme `T` (0 `ThemeId::Dark`, 1 `ThemeId::Light`).
They are the only colours the view uses (`INV-DS-006`: every chrome colour is a token). The theme in use is `ds.theme_id(State)` (`egui-mapping.md` section 1.1), read from `UiState.prefs` (ADR-1162).

```noema ds.theme_dark
def theme.dark.app_background :: ui.color.
theme.dark.app_background := Color(27, 29, 33, 255).

def theme.dark.sunken :: ui.color.
theme.dark.sunken := Color(22, 24, 28, 255).

def theme.dark.panel :: ui.color.
theme.dark.panel := Color(34, 37, 42, 255).

def theme.dark.raised :: ui.color.
theme.dark.raised := Color(42, 46, 53, 255).

def theme.dark.viewport_checker_a :: ui.color.
theme.dark.viewport_checker_a := Color(46, 50, 56, 255).

def theme.dark.viewport_checker_b :: ui.color.
theme.dark.viewport_checker_b := Color(56, 61, 69, 255).

def theme.dark.menu_bar :: ui.color.
theme.dark.menu_bar := Color(20, 22, 25, 255).

def theme.dark.menu_hover :: ui.color.
theme.dark.menu_hover := Color(60, 67, 80, 255).

def theme.dark.hover :: ui.color.
theme.dark.hover := Color(56, 63, 74, 255).

def theme.dark.pressed :: ui.color.
theme.dark.pressed := Color(63, 70, 85, 255).

def theme.dark.pressed_edge_dark :: ui.color.
theme.dark.pressed_edge_dark := Color(22, 24, 28, 255).

def theme.dark.pressed_edge_light :: ui.color.
theme.dark.pressed_edge_light := Color(75, 82, 93, 255).

def theme.dark.control_fill :: ui.color.
theme.dark.control_fill := Color(47, 52, 60, 255).

def theme.dark.disabled_bg :: ui.color.
theme.dark.disabled_bg := Color(31, 34, 39, 255).

def theme.dark.selection_bg :: ui.color.
theme.dark.selection_bg := Color(31, 68, 112, 255).

def theme.dark.divider :: ui.color.
theme.dark.divider := Color(58, 64, 74, 255).

def theme.dark.control_border :: ui.color.
theme.dark.control_border := Color(122, 129, 144, 255).

def theme.dark.text_primary :: ui.color.
theme.dark.text_primary := Color(230, 232, 235, 255).

def theme.dark.text_secondary :: ui.color.
theme.dark.text_secondary := Color(163, 169, 179, 255).

def theme.dark.text_disabled :: ui.color.
theme.dark.text_disabled := Color(95, 102, 112, 255).

def theme.dark.accent :: ui.color.
theme.dark.accent := Color(61, 139, 217, 255).

def theme.dark.accent_hover :: ui.color.
theme.dark.accent_hover := Color(68, 143, 219, 255).

def theme.dark.focus_ring :: ui.color.
theme.dark.focus_ring := Color(61, 139, 217, 255).

def theme.dark.on_accent :: ui.color.
theme.dark.on_accent := Color(255, 255, 255, 255).

def theme.dark.accent_fill :: ui.color.
theme.dark.accent_fill := Color(47, 120, 198, 255).

def theme.dark.grid_line :: ui.color.
theme.dark.grid_line := Color(150, 156, 168, 255).

def theme.dark.grid_cross :: ui.color.
theme.dark.grid_cross := Color(67, 77, 95, 255).

def theme.dark.cel_active :: ui.color.
theme.dark.cel_active := Color(98, 109, 132, 255).

def theme.dark.grid_field :: ui.color.
theme.dark.grid_field := Color(55, 61, 71, 255).

def theme.dark.icon_disabled :: ui.color.
theme.dark.icon_disabled := Color(124, 130, 140, 255).

def theme.dark.selection_overlay :: ui.color.
theme.dark.selection_overlay := Color(61, 139, 217, 230).

def theme.dark.drop_target_fill :: ui.color.
theme.dark.drop_target_fill := Color(41, 62, 86, 255).

def theme.dark.error :: ui.color.
theme.dark.error := Color(242, 118, 107, 255).

def theme.dark.warning :: ui.color.
theme.dark.warning := Color(224, 162, 59, 255).

def theme.dark.success :: ui.color.
theme.dark.success := Color(76, 175, 122, 255).

def theme.dark.info :: ui.color.
theme.dark.info := Color(108, 182, 245, 255).
```

```noema ds.theme_light
def theme.light.app_background :: ui.color.
theme.light.app_background := Color(233, 235, 238, 255).

def theme.light.sunken :: ui.color.
theme.light.sunken := Color(221, 224, 229, 255).

def theme.light.panel :: ui.color.
theme.light.panel := Color(245, 246, 248, 255).

def theme.light.raised :: ui.color.
theme.light.raised := Color(255, 255, 255, 255).

def theme.light.viewport_checker_a :: ui.color.
theme.light.viewport_checker_a := Color(213, 217, 224, 255).

def theme.light.viewport_checker_b :: ui.color.
theme.light.viewport_checker_b := Color(232, 235, 240, 255).

def theme.light.menu_bar :: ui.color.
theme.light.menu_bar := Color(211, 215, 221, 255).

def theme.light.menu_hover :: ui.color.
theme.light.menu_hover := Color(176, 184, 196, 255).

def theme.light.hover :: ui.color.
theme.light.hover := Color(226, 230, 236, 255).

def theme.light.pressed :: ui.color.
theme.light.pressed := Color(214, 219, 227, 255).

def theme.light.pressed_edge_dark :: ui.color.
theme.light.pressed_edge_dark := Color(122, 128, 139, 255).

def theme.light.pressed_edge_light :: ui.color.
theme.light.pressed_edge_light := Color(255, 255, 255, 255).

def theme.light.control_fill :: ui.color.
theme.light.control_fill := Color(226, 230, 236, 255).

def theme.light.disabled_bg :: ui.color.
theme.light.disabled_bg := Color(238, 240, 243, 255).

def theme.light.selection_bg :: ui.color.
theme.light.selection_bg := Color(207, 227, 250, 255).

def theme.light.divider :: ui.color.
theme.light.divider := Color(201, 206, 214, 255).

def theme.light.control_border :: ui.color.
theme.light.control_border := Color(122, 128, 139, 255).

def theme.light.text_primary :: ui.color.
theme.light.text_primary := Color(26, 29, 34, 255).

def theme.light.text_secondary :: ui.color.
theme.light.text_secondary := Color(74, 80, 89, 255).

def theme.light.text_disabled :: ui.color.
theme.light.text_disabled := Color(154, 161, 171, 255).

def theme.light.accent :: ui.color.
theme.light.accent := Color(31, 111, 209, 255).

def theme.light.accent_hover :: ui.color.
theme.light.accent_hover := Color(25, 95, 181, 255).

def theme.light.focus_ring :: ui.color.
theme.light.focus_ring := Color(31, 111, 209, 255).

def theme.light.on_accent :: ui.color.
theme.light.on_accent := Color(255, 255, 255, 255).

def theme.light.accent_fill :: ui.color.
theme.light.accent_fill := Color(31, 111, 209, 255).

def theme.light.grid_line :: ui.color.
theme.light.grid_line := Color(100, 106, 116, 255).

def theme.light.grid_cross :: ui.color.
theme.light.grid_cross := Color(200, 208, 221, 255).

def theme.light.cel_active :: ui.color.
theme.light.cel_active := Color(154, 167, 188, 255).

def theme.light.grid_field :: ui.color.
theme.light.grid_field := Color(237, 239, 243, 255).

def theme.light.icon_disabled :: ui.color.
theme.light.icon_disabled := Color(134, 140, 150, 255).

def theme.light.selection_overlay :: ui.color.
theme.light.selection_overlay := Color(31, 111, 209, 230).

def theme.light.drop_target_fill :: ui.color.
theme.light.drop_target_fill := Color(192, 212, 238, 255).

def theme.light.error :: ui.color.
theme.light.error := Color(179, 38, 30, 255).

def theme.light.warning :: ui.color.
theme.light.warning := Color(138, 90, 0, 255).

def theme.light.success :: ui.color.
theme.light.success := Color(30, 122, 70, 255).

def theme.light.info :: ui.color.
theme.light.info := Color(24, 100, 168, 255).
```

```noema ds.theme
def theme.app_background :: int -> ui.color.
theme.app_background(T) := ( T == 0 -> theme.dark.app_background ; theme.light.app_background ).

def theme.sunken :: int -> ui.color.
theme.sunken(T) := ( T == 0 -> theme.dark.sunken ; theme.light.sunken ).

def theme.panel :: int -> ui.color.
theme.panel(T) := ( T == 0 -> theme.dark.panel ; theme.light.panel ).

def theme.raised :: int -> ui.color.
theme.raised(T) := ( T == 0 -> theme.dark.raised ; theme.light.raised ).

def theme.viewport_checker_a :: int -> ui.color.
theme.viewport_checker_a(T) := ( T == 0 -> theme.dark.viewport_checker_a ; theme.light.viewport_checker_a ).

def theme.viewport_checker_b :: int -> ui.color.
theme.viewport_checker_b(T) := ( T == 0 -> theme.dark.viewport_checker_b ; theme.light.viewport_checker_b ).

def theme.menu_bar :: int -> ui.color.
theme.menu_bar(T) := ( T == 0 -> theme.dark.menu_bar ; theme.light.menu_bar ).

def theme.menu_hover :: int -> ui.color.
theme.menu_hover(T) := ( T == 0 -> theme.dark.menu_hover ; theme.light.menu_hover ).

def theme.hover :: int -> ui.color.
theme.hover(T) := ( T == 0 -> theme.dark.hover ; theme.light.hover ).

def theme.pressed :: int -> ui.color.
theme.pressed(T) := ( T == 0 -> theme.dark.pressed ; theme.light.pressed ).

def theme.pressed_edge_dark :: int -> ui.color.
theme.pressed_edge_dark(T) := ( T == 0 -> theme.dark.pressed_edge_dark ; theme.light.pressed_edge_dark ).

def theme.pressed_edge_light :: int -> ui.color.
theme.pressed_edge_light(T) := ( T == 0 -> theme.dark.pressed_edge_light ; theme.light.pressed_edge_light ).

def theme.control_fill :: int -> ui.color.
theme.control_fill(T) := ( T == 0 -> theme.dark.control_fill ; theme.light.control_fill ).

def theme.disabled_bg :: int -> ui.color.
theme.disabled_bg(T) := ( T == 0 -> theme.dark.disabled_bg ; theme.light.disabled_bg ).

def theme.selection_bg :: int -> ui.color.
theme.selection_bg(T) := ( T == 0 -> theme.dark.selection_bg ; theme.light.selection_bg ).

def theme.divider :: int -> ui.color.
theme.divider(T) := ( T == 0 -> theme.dark.divider ; theme.light.divider ).

def theme.control_border :: int -> ui.color.
theme.control_border(T) := ( T == 0 -> theme.dark.control_border ; theme.light.control_border ).

def theme.text_primary :: int -> ui.color.
theme.text_primary(T) := ( T == 0 -> theme.dark.text_primary ; theme.light.text_primary ).

def theme.text_secondary :: int -> ui.color.
theme.text_secondary(T) := ( T == 0 -> theme.dark.text_secondary ; theme.light.text_secondary ).

def theme.text_disabled :: int -> ui.color.
theme.text_disabled(T) := ( T == 0 -> theme.dark.text_disabled ; theme.light.text_disabled ).

def theme.accent :: int -> ui.color.
theme.accent(T) := ( T == 0 -> theme.dark.accent ; theme.light.accent ).

def theme.accent_hover :: int -> ui.color.
theme.accent_hover(T) := ( T == 0 -> theme.dark.accent_hover ; theme.light.accent_hover ).

def theme.focus_ring :: int -> ui.color.
theme.focus_ring(T) := ( T == 0 -> theme.dark.focus_ring ; theme.light.focus_ring ).

def theme.on_accent :: int -> ui.color.
theme.on_accent(T) := ( T == 0 -> theme.dark.on_accent ; theme.light.on_accent ).

def theme.accent_fill :: int -> ui.color.
theme.accent_fill(T) := ( T == 0 -> theme.dark.accent_fill ; theme.light.accent_fill ).

def theme.grid_line :: int -> ui.color.
theme.grid_line(T) := ( T == 0 -> theme.dark.grid_line ; theme.light.grid_line ).

def theme.grid_cross :: int -> ui.color.
theme.grid_cross(T) := ( T == 0 -> theme.dark.grid_cross ; theme.light.grid_cross ).

def theme.cel_active :: int -> ui.color.
theme.cel_active(T) := ( T == 0 -> theme.dark.cel_active ; theme.light.cel_active ).

def theme.grid_field :: int -> ui.color.
theme.grid_field(T) := ( T == 0 -> theme.dark.grid_field ; theme.light.grid_field ).

def theme.icon_disabled :: int -> ui.color.
theme.icon_disabled(T) := ( T == 0 -> theme.dark.icon_disabled ; theme.light.icon_disabled ).

def theme.selection_overlay :: int -> ui.color.
theme.selection_overlay(T) := ( T == 0 -> theme.dark.selection_overlay ; theme.light.selection_overlay ).

def theme.drop_target_fill :: int -> ui.color.
theme.drop_target_fill(T) := ( T == 0 -> theme.dark.drop_target_fill ; theme.light.drop_target_fill ).

def theme.error :: int -> ui.color.
theme.error(T) := ( T == 0 -> theme.dark.error ; theme.light.error ).

def theme.warning :: int -> ui.color.
theme.warning(T) := ( T == 0 -> theme.dark.warning ; theme.light.warning ).

def theme.success :: int -> ui.color.
theme.success(T) := ( T == 0 -> theme.dark.success ; theme.light.success ).

def theme.info :: int -> ui.color.
theme.info(T) := ( T == 0 -> theme.dark.info ; theme.light.info ).
```

### 2.2 Derived colours

- `selection_overlay` is `accent` with alpha 0.9, that is alpha `round_half_even(0.9 x 255) = 230 =
  0xE6`. It is the only colour token with alpha. It is drawn over canvas pixels only, never over text.
- `drop_target_fill` is the opaque result of `accent` at 25 % over `panel`, per channel
  `round_half_even(0.25 a + 0.75 p)`. Dark: `(61, 139, 217)` over `(34, 37, 42)` gives `(41, 62, 86)` =
  `#293E56`. Light: `(31, 111, 209)` over `(245, 246, 248)` gives `(192, 212, 238)` = `#C0D4EE`.
  The drop-target outline uses `accent`; only the target area uses this fill.

## 3. State colour map

| State | Fill | Text | Border |
|---|---|---|---|
| Control default | `raised` | `text_primary` | `control_border` |
| Hover | `hover` | `text_primary` | `control_border` |
| Pressed (held) | `pressed` | `text_primary`, content moved 1 px right and 1 px down | the inset edge of `chrome.md` section 2.1: `pressed_edge_dark` top and left, `pressed_edge_light` bottom and right, in place of `control_border` |
| Focused | unchanged | unchanged | unchanged, plus `focus_ring` outline (section 5) |
| Workspace tool button or option field, rest | `control_fill` (hover `hover`; held: the Pressed (held) row) | `text_primary` | `control_border` |
| Selected row or cell | `selection_bg` | `text_primary` | none |
| Disabled | `disabled_bg` | `text_disabled` | `divider` |
| Error | unchanged | `error` for the message; field border `error` | `error` 1 pt |
| Warning | unchanged | `warning` for the message | unchanged |
| Checked toggle | `accent` | `on_accent` glyph | `accent` |
| Checked toggle hover | `accent_hover` | `on_accent` glyph | `accent_hover` |
| Destructive button label | `raised`, `hover` or `pressed` | `error` in default (on `raised`); `text_primary` when hovered or pressed | `control_border` |
| Text field caret | n/a | caret `accent` 1 pt wide | n/a |

Chrome surfaces not listed use the surface hierarchy: `app_background` behind docks, `panel` for
docked panel bodies, `sunken` inside fields and wells, `raised` for popups and dialogs.

### 3.1 Rows, cells and menu items

Rows, cells and menu items are not controls, so they use this table. Precedence is top to bottom;
the first row whose condition holds sets the fill and text. Focus (section 5) overlays every row.

| Condition | Fill | Text |
|---|---|---|
| Selected and disabled | `selection_bg` | `text_disabled` |
| Selected | `selection_bg` (hover and press do not change it) | `text_primary` |
| Highlighted (arrow key or pointer) and disabled | `selection_bg` | `text_disabled` |
| Highlighted and enabled | `selection_bg` | `text_primary` |
| Disabled | none | `text_disabled` |
| Pressed | `pressed` | `text_primary` |
| Hovered | `hover` | `text_primary` |
| Default | none | `text_primary` |

A checked menu item keeps the fill of its row state and draws `ui:icon.menu_check` in the text
colour of that state. A disabled, unhighlighted menu item has no fill.

## 4. Contrast

### 4.1 Method

Relative luminance of an sRGB colour with channel values `c_8` (0 to 255): `c = c_8 / 255`,
`lin(c) = c / 12.92` if `c <= 0.03928`, else `((c + 0.055) / 1.055)^2.4`, and
`L = 0.2126 lin(R) + 0.7152 lin(G) + 0.0722 lin(B)`. Ratio `CR = (L_light + 0.05) / (L_dark + 0.05)`.
The thresholds are WCAG 2.2 SC 1.4.3 (text: 4.5:1 normal text) and SC 1.4.11 (non-text
boundaries and indicators: 3:1). Disabled controls are exempt from both (WCAG 2.2, "inactive
user interface components"), and their ratios are listed for information.

The computed check (AC-DS-012.1) compares the unrounded ratio with the threshold. Printed values are
rounded to two decimals only for display.

### 4.2 Computed ratios

Dark theme. Luminances: app_background 0.01219, sunken 0.00908, panel 0.01829, raised 0.02703,
selection_bg 0.05590, hover 0.04890, pressed 0.06093, control_fill 0.03385, grid_field 0.04605, text_primary 0.80515, text_secondary 0.39442,
text_disabled 0.13102, accent 0.24448, accent_hover 0.2599, error 0.32901, warning 0.42001,
success 0.33600, info 0.43220, control_border 0.21877, menu_bar 0.00793, menu_hover 0.05554, grid_line 0.33088,
accent_fill 0.18114, icon_disabled 0.22144, grid_cross 0.07327, cel_active 0.15200.

| Pair | Ratio | Threshold | Result |
|---|---|---|---|
| text_primary on app_background | 13.75 | 4.5 | pass |
| text_primary on sunken | 14.47 | 4.5 | pass |
| text_primary on panel | 12.52 | 4.5 | pass |
| text_primary on raised | 11.10 | 4.5 | pass |
| text_primary on hover | 8.65 | 4.5 | pass |
| text_primary on menu_bar | 14.77 | 4.5 | pass |
| text_secondary on menu_bar | 7.67 | 4.5 | pass |
| text_primary on menu_hover | 8.10 | 4.5 | pass |
| text_primary on pressed | 7.71 | 4.5 | pass |
| text_primary on control_fill | 10.20 | 4.5 | pass |
| control_border on control_fill | 3.21 | 3.0 | pass |
| text_primary on selection_bg | 8.08 | 4.5 | pass |
| text_secondary on sunken | 7.52 | 4.5 | pass |
| text_secondary on panel | 6.51 | 4.5 | pass |
| text_secondary on raised | 5.77 | 4.5 | pass |
| text_secondary on hover | 4.49 | 4.5 | fail: not a permitted placement (section 4.3) |
| text_secondary on pressed | 4.00 | 4.5 | fail: not a permitted placement (section 4.3) |
| error on panel | 5.55 | 4.5 | pass |
| error on raised | 4.92 | 4.5 | pass |
| error on hover | 3.83 | 4.5 | fail: not a permitted placement (section 4.3) |
| error on pressed | 3.42 | 4.5 | fail: not a permitted placement (section 4.3) |
| warning on panel | 6.88 | 4.5 | pass |
| success on panel | 5.65 | 4.5 | pass |
| info on panel | 7.06 | 4.5 | pass |
| on_accent on accent | 3.57 | 3.0 | pass for glyphs only; not used for text |
| on_accent on accent_hover | 3.39 | 3.0 | pass for glyphs only |
| accent on panel (focus ring) | 4.31 | 3.0 | pass |
| accent on raised (focus ring) | 3.82 | 3.0 | pass |
| control_border on raised | 3.49 | 3.0 | pass |
| control_border on panel | 3.94 | 3.0 | pass |
| grid_line on raised | 4.94 | 4.5 | pass (ADR-1648: a cell grid line is held to the text threshold) |
| grid_line on hover | 3.85 | 3.0 | pass |
| grid_line on selection_bg | 3.59 | 3.0 | pass |
| on_accent on accent_fill | 4.54 | 4.5 | pass, text allowed |
| accent_fill on raised | 3.00 | 3.0 | pass |
| icon_disabled on raised | 3.52 | 3.0 | pass |
| icon_disabled on panel | 3.97 | 3.0 | pass |
| grid_cross on raised | 1.60 | tint | the cross-hair tint, a muted slate told from the `raised` field (ADR-1648 item 12b) |
| grid_cross on hover | 1.25 | tint | told from `hover` |
| grid_line on grid_cross | 3.09 | 3.0 | pass |
| text_primary on grid_cross | 6.94 | 4.5 | pass, text allowed (the active layer's name, a cel dot on a tinted crossing) |
| accent on raised | 3.83 | 3.0 | pass (the playback head; the 2 pt bars stand against `raised` on one side) |
| accent on grid_cross | 2.39 | bar | the 2 pt selection bar of the active name cell and the current frame's header cell; the bar is told by its hue and its place (the accent bar of the tab rule of ADR-1649) |
| cel_active on grid_cross | 1.64 | tint | the active cell, lighter than the cross-hair it stands in (ADR-1648 item 12a) |
| cel_active on raised | 2.62 | tint | |
| text_primary on cel_active | 4.23 | 3.0 | pass (the active cel's dot, or the ring of an empty active cell) |
| raised on panel | 1.13 | surface | the timeline's field below its toolbar (ADR-1648 item 11b) |
| text_disabled on raised | 2.35 | faint | the ring of an empty crossing, faint on purpose (ADR-1648 item 11a) |
| text_disabled on panel | 2.65 | exempt | information |
| hover on raised | 1.28 | fill | a hovered frameless cell is told from the cell at rest (ADR-1648 item 13) |
| pressed on raised | 1.44 | fill | a held or latched frameless cell |
| pressed on grid_cross | 1.11 | fill | a held cell in the active row barely changes; the held state is short and the glyph does not move (ADR-1648 item 13) |
| grid_field on raised | 1.25 | surface | the field beside and below the cells, lighter than the cells (ADR-1648 item 13) |
| grid_field on grid_cross | 1.28 | tint | the cross-hair is told from the field |
| text_primary on grid_field | 8.91 | 4.5 | pass |
| text_secondary on grid_field | 4.62 | 4.5 | pass (the empty-state hint on the field) |
| grid_line on grid_field | 3.97 | 3.0 | pass |

Light theme. Luminances: app_background 0.82850, panel 0.92091, raised 1.00000, sunken 0.74324,
hover 0.78823, pressed 0.70506, grid_field 0.86209, selection_bg 0.75100, text_primary 0.01211, text_secondary 0.07918,
text_disabled 0.35316, accent 0.16290, error 0.11061, warning 0.12711, success 0.14656,
info 0.12125, control_border 0.21436, menu_bar 0.67670, menu_hover 0.47497, grid_line 0.14278, accent_fill 0.16264,
icon_disabled 0.26027, grid_cross 0.62612, cel_active 0.38138.

| Pair | Ratio | Threshold | Result |
|---|---|---|---|
| text_primary on app_background | 14.14 | 4.5 | pass |
| text_primary on panel | 15.63 | 4.5 | pass |
| text_primary on raised | 16.90 | 4.5 | pass |
| text_primary on hover | 13.50 | 4.5 | pass |
| text_primary on menu_bar | 11.69 | 4.5 | pass |
| text_secondary on menu_bar | 5.63 | 4.5 | pass |
| text_primary on menu_hover | 8.45 | 4.5 | pass |
| text_primary on pressed | 12.15 | 4.5 | pass |
| text_primary on control_fill | 13.50 | 4.5 | pass |
| control_border on control_fill | 3.17 | 3.0 | pass |
| text_primary on selection_bg | 12.90 | 4.5 | pass |
| text_secondary on sunken | 6.14 | 4.5 | pass |
| text_secondary on app_background | 6.80 | 4.5 | pass |
| text_secondary on panel | 7.52 | 4.5 | pass |
| text_secondary on raised | 8.13 | 4.5 | pass |
| text_secondary on hover | 6.49 | 4.5 | pass |
| text_secondary on pressed | 5.85 | 4.5 | pass |
| error on panel | 6.05 | 4.5 | pass |
| error on raised | 6.54 | 4.5 | pass |
| warning on panel | 5.48 | 4.5 | pass |
| success on panel | 4.94 | 4.5 | pass |
| info on panel | 5.67 | 4.5 | pass |
| on_accent on accent | 4.93 | 3.0 | pass for glyphs only |
| on_accent on accent_hover | 4.93 or more | 3.0 | pass for glyphs only: `accent_hover` has lower channels than `accent` |
| control_border on panel | 3.67 | 3.0 | pass |
| control_border on raised | 3.97 | 3.0 | pass |
| grid_line on raised | 5.45 | 4.5 | pass |
| grid_line on hover | 4.35 | 3.0 | pass |
| grid_line on selection_bg | 4.16 | 3.0 | pass |
| on_accent on accent_fill | 4.94 | 4.5 | pass, text allowed |
| accent_fill on raised | 4.94 | 3.0 | pass |
| icon_disabled on raised | 3.38 | 3.0 | pass |
| icon_disabled on panel | 3.13 | 3.0 | pass |
| grid_cross on raised | 1.55 | tint | the cross-hair tint, a muted slate |
| grid_cross on hover | 1.24 | tint | told from `hover` |
| grid_line on grid_cross | 3.51 | 3.0 | pass |
| text_primary on grid_cross | 10.88 | 4.5 | pass, text allowed |
| accent on raised | 4.94 | 3.0 | pass |
| accent on grid_cross | 3.18 | 3.0 | pass |
| cel_active on grid_cross | 1.57 | tint | the active cell |
| cel_active on raised | 2.43 | tint | |
| text_primary on cel_active | 6.94 | 3.0 | pass |
| raised on panel | 1.08 | surface | the timeline's field below its toolbar |
| text_disabled on raised | 2.61 | faint | the ring of an empty crossing |
| text_disabled on panel | 2.41 | exempt | information |
| grid_field on raised | 1.15 | surface | the field is darker than the white cells: nothing is lighter than white (ADR-1648 item 13) |
| grid_field on grid_cross | 1.35 | tint | the cross-hair is told from the field |
| text_primary on grid_field | 14.68 | 4.5 | pass |
| text_secondary on grid_field | 7.06 | 4.5 | pass (the empty-state hint on the field) |
| grid_line on grid_field | 4.73 | 3.0 | pass |

No accent text pair exists: `accent` is not a text colour (section 1). The light minimum text ratio
for `text_primary`, `text_secondary` and the four state colours on a placed surface is 4.94
(`success` on `panel`).

### 4.3 Placements (INV-DS-001 scope)

The text colour placements that the component documents make are exactly the pairs of section 4.2
whose text token is one of `text_primary`, `text_secondary`, `error`, `warning`, `success`, `info`,
and whose surface is `panel`, `raised`, `sunken`, `hover`, `pressed`, `control_fill`, `selection_bg`,
`grid_field` or `app_background`, and whose ratio passes (a pair marked fail in section 4.2 is not a placement). A component may place
`error` text only on `panel` or `raised`, and `text_secondary` text only on surfaces other than the dark `hover` and `pressed`. Error text on
`hover` or `pressed` is not a placement, so the Destructive button label changes to `text_primary` when hovered or pressed
(section 3; ADR-1648 item 13).

Non-text glyphs use the 3:1 rule of SC 1.4.11 against the fill they sit on: the checked-toggle glyph
`on_accent` on `accent` (3.57:1 dark, 4.93:1 light) and on `accent_hover` (3.39:1 dark).

## 5. Focus indicator

- Single focus token set (ADR-0959): colour `ThemeColors::focus_ring` (equal to `accent`, section 2.1);
  width `Strokes::focus_w` = 1.0 pt; offset: the inner edge is 1 pt outside the visual rectangle, so the outer
  edge is 2 pt outside (`tokens.md` section 10). This is the only focus indicator. No second contrasting line
  and no black or white focus colour exists in either theme.
- Shown exactly when keyboard modality is set (`UiState.keyboard_modality`, a field of the shell state
  `UiState` of `frontend/application-shell/types.md` section 1, default `false`, session-only). Its only
  writer is `cmd:ui.focus_set { region, via }`, which sets it to `via == Keyboard` (`frontend/application-shell/focus-and-keyboard.md`
  section 7; `accessibility/keyboard-focus.md` section 5; ADR-0024 item 1). This is the only
  visibility rule: no control class shows the ring without keyboard modality, and modal dialogs do not
  either. A pointer press sends `cmd:ui.focus_set` with `via: Pointer`, which clears keyboard modality and hides the ring until the next keyboard focus
  change or key press in the window sends `via: Keyboard` (ADR-0959). AC-DS-013.3 tests the click case.
- Contrast: 4.31 (dark, panel), 3.82 (dark, raised), 4.56 (light, panel), 4.93 (light, raised),
  all at least 3:1 per SC 1.4.11.
- Focus is never shown by colour change of the fill alone.

## 6. Viewport backdrop

- The canvas backdrop behind transparent pixels is a checkerboard of `viewport_checker_a` and
  `viewport_checker_b`. The cell is 8 pt on the screen, that is `cell_px = round_half_even(8 x
  pixels_per_point)` device pixels, and is fixed in screen space: it does not change with the viewport
  zoom. The checkerboard origin is the device pixel of the canvas origin, so every cell starts at
  `origin + k x cell_px`. At zoom 1.5 and `pixels_per_point` 2.0 the cell is 16 device pixels.
- The checker is not a text surface and carries no contrast requirement.
- The selection outline overlay is drawn with `selection_overlay` (section 2). It is drawn over
  canvas pixels, never over text.

## 7. Requirements

### REQ-DS-010 — Dark theme is the default

- **Statement:** The dark theme is `ThemeId::Dark`, the default for new preferences and for any invalid stored theme value, and it exposes every token of section 2.1.
- **Priority:** must

#### AC-DS-010.1 — Default theme

- **Criterion:** The default `Preferences` value produces `ThemeId::Dark` and `DensityMode::Compact`. A unit test asserts both.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ds.theme_id_of_preferences(preferences.default) == 0 and density(preferences.default) == Compact()).
evidence := concrete.
```

#### AC-DS-010.2 — Token completeness

- **Criterion:** Both `ThemeColors` values have all 26 fields set to a value from section 2.1; a unit test iterates the struct fields by serialising to a map and asserts 26 entries per theme, each matching the table byte for byte.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ds.colour_entry_count(0) == 26 and ds.colour_entry_count(1) == 26)
    & all(F, ds.colour_field,
        holds(ds.theme_colour(0, F) == ds.colour_table(0, F) and ds.theme_colour(1, F) == ds.colour_table(1, F))).
evidence := [concrete, exhaustive].
```

### REQ-DS-011 — Light theme

- **Statement:** The light theme uses the values of section 2.1 and is selectable independently of density.
- **Priority:** must

#### AC-DS-011.1 — Theme switch

- **Criterion:** Switching `ThemeId` from Dark to Light changes only colour values in the egui style; a test compares the style before and after and asserts that fonts, spacing and sizes are equal.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ds.theme_id(ds.default_state()) == 0 and ds.non_colour_fields(ds.style(ds.with_theme(ds.default_state(), 1))) == ds.non_colour_fields(ds.style(ds.default_state()))).
evidence := concrete.
```

### REQ-DS-012 — Text contrast

- **Statement:** Every text colour pair of section 4.2 meets its listed threshold, unrounded.
- **Priority:** must

#### AC-DS-012.1 — Computed ratios meet thresholds

- **Criterion:** A unit test computes every non-exempt pair of section 4.2 from the hex values with the method of section 4.1 and asserts that the unrounded ratio is at least the threshold. Two-decimal printed values must equal the rounding of the unrounded ratio.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, ds.contrast_pair,
        holds(ds.contrast_exempt(P) or ds.contrast_ratio(P) >= ds.contrast_threshold(P))
        & holds(ds.printed_ratio(P) == ds.round_2dp(ds.contrast_ratio(P)))).
evidence := exhaustive.
```

#### AC-DS-012.2 — Rendered text contrast

- **Criterion:** A golden rendering of a control row in each theme, with each text colour on each surface of section 4.3, is sampled at glyph interior pixels. Glyph interiors at 1.0 scale are solid, so the sampled ratio equals the computed ratio to within `AA_TOLERANCE` = 0.01. The test fails when any sampled ratio is below the threshold or differs from the computed ratio by more than `AA_TOLERANCE`.
- **Verification:** golden-image
- **Class:** approximate
- **Tolerance:** 0.01 in ratio.

```test
kind := golden_image.
given := [golden_rendering(each_theme, control_row), each_text_colour_on_each_surface(section_4_3), sampled_glyph_interior_pixels].
golden := computed_contrast_ratios.
tolerance := abs(0.01).
expect := [sampled_ratio >= threshold, f64.abs(sampled_ratio - computed_ratio) =< 0.01].
```

### REQ-DS-013 — Focus indicator visible

- **Statement:** A focused control shows the `focus_ring` outline when keyboard modality is set and meets 3:1 against every adjacent surface it touches.
- **Priority:** must

#### AC-DS-013.1 — Focus ring contrast

- **Criterion:** The focus ring ratio against `panel` and `raised` is at least 3.0 in both themes (values in section 4.2).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, ds.focus_surface,
        holds(ds.focus_ring_ratio(0, S) >= 3.0 and ds.focus_ring_ratio(1, S) >= 3.0)).
evidence := exhaustive.
```

#### AC-DS-013.2 — Focus is not colour-only

- **Criterion:** With keyboard focus on a control, the outline pixels appear in the golden image of TEST-DS-011 at the 1 pt band of `tokens.md` section 10, and the fill pixels are unchanged; checked by pixel diff of the fill region.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("control with keyboard focus")].
golden := "TEST-DS-011".
tolerance := exact.
expect := [outline_pixels_at_1pt_band == present, fill_region_pixel_diff == 0].
```

#### AC-DS-013.3 — Pointer press clears the ring

- **Criterion:** A pointer press on a control with keyboard modality set clears the modality and removes the outline in the next frame. A subsequent Tab shows the ring on the newly focused control (ui-interaction).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("control with keyboard modality set")].
do := [pointer_press(control), next_frame, key("Tab")].
expect := [keyboard_modality_after_press == false, focus_outline_visible_next_frame(control) == false, focus_outline_visible_after_tab(newly_focused_control) == true].
```

### REQ-DS-014 — Status messages carry glyph and text

- **Statement:** Error, warning, success and info messages show a status glyph and a text label in addition to their colour.
- **Priority:** must

#### AC-DS-014.1 — Status glyph present

- **Criterion:** Every status message component in `../components/` renders the glyph `ui:icon.status.error`, `ui:icon.status.warning`, `ui:icon.status.success` or `ui:icon.status.info` (or the `_12` key inline) from `icons.md` section 5 before the text.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [every_status_message_component(components)].
do := [render_each_status_component].
expect := [every_status_glyph_before_text == true, every_status_glyph_key_in(["ui:icon.status.error", "ui:icon.status.warning", "ui:icon.status.success", "ui:icon.status.info", "ui:icon.status.error_12", "ui:icon.status.warning_12", "ui:icon.status.success_12", "ui:icon.status.info_12"]) == true].
```

### REQ-DS-015 — Accent discipline

- **Statement:** The accent colour is used only for the roles of the single accent-role list in `egui-mapping.md` section 4, and is never a text colour or a text background.
- **Priority:** should

#### AC-DS-015.1 — Accent usage

- **Criterion:** A static search of `eidovra-ui` finds `accent`, `accent_hover`, `focus_ring` and `selection_overlay` used only at the call sites that `egui-mapping.md` section 4 lists.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(U, ds.colour_use,
        holds(ds.uses_accent_token(U) => ds.listed_in_mapping_section_4(U))).
evidence := static("the call-site list of egui-mapping.md section 4").
```

## 8. Invariants

### INV-DS-001 — Text contrast holds

- **Statement:** For every text colour token T and every surface token S of the placements of section 4.3, the ratio of T on S is at least 4.5 unless T is `text_disabled`.
- **Verification:** unit

```formal
statement := all(T, ds.text_colour_token, all(S, ds.surface_token,
        holds(ds.is_placement(T, S)) => holds(T == TextDisabled() or (ds.contrast_ratio(0, T, S) >= 4.5 and ds.contrast_ratio(1, T, S) >= 4.5)))).
evidence := exhaustive.
```

## 9. Testing requirements

- TEST-DS-016 verifies AC-DS-010.1, AC-DS-010.2, AC-DS-011.1 (unit).
- TEST-DS-017 verifies AC-DS-012.1, AC-DS-013.1, INV-DS-001 (unit, computed ratios).
- TEST-DS-018 verifies AC-DS-012.2, AC-DS-013.2 (golden-image in both themes).
- TEST-DS-019 verifies AC-DS-014.1 (ui-interaction over status components).
- TEST-DS-020 verifies AC-DS-015.1 (static-analysis).
- TEST-DS-034 verifies AC-DS-013.3 (ui-interaction).

### TEST-DS-016 — Theme defaults and token completeness

- **Verifies:** AC-DS-010.1, AC-DS-010.2, AC-DS-011.1
- **Method:** unit.

### TEST-DS-017 — Computed contrast

- **Verifies:** AC-DS-012.1, AC-DS-013.1, INV-DS-001
- **Method:** unit over the constants in section 2.1, computing ratios with the formulas in section 4.1.

### TEST-DS-018 — Golden contrast and focus

- **Verifies:** AC-DS-012.2, AC-DS-013.2
- **Method:** golden-image of the control row golden set (TEST-DS-011) in both themes.

### TEST-DS-019 — Status glyphs

- **Verifies:** AC-DS-014.1
- **Method:** ui-interaction over every status component in the catalogue.

### TEST-DS-020 — Accent call sites

- **Verifies:** AC-DS-015.1
- **Method:** static-analysis.

### TEST-DS-034 — Focus ring and pointer

- **Verifies:** AC-DS-013.3
- **Method:** ui-interaction.

## 10. Edge cases

- A user theme file with a colour outside the token set is not supported; themes are compile-time
  constants in version 1 (ADR-0950).
- High-DPI scaling does not change colours.

## 11. Resource constraints

Twenty-six colours per theme, 52 colour constants in total. Constant memory.

## 12. Platform considerations

Colour values are passed to egui unchanged as sRGB `Color32` values; the UI applies no colour
conversion of its own. Wide-gamut displays are not colour-managed in version 1 (ADR-0950).

Canvas pixels reach the display as their stored encoded values with no conversion (contracts section 11;
ADR-0016): the canvas texture is `Rgba8Unorm`, and the value drawn for a pixel is the canonical value. The
chrome colours above are not part of the canonical pixel pipeline and carry no exactness requirement beyond
the contrast checks of section 4.

## 13. Security considerations

None. Colours are compile-time constants.
