# WG-6898: the pixel-edit top-left region against the owner's reference

Reference: `spec/frontend/mockups/reference/pixel-edit-top-left.png`; its inventory is `pixel-edit-top-left.md` next to it.
Compared with: the Eidovra specification at `e293102` (`application-shell/view-models.md`, `panels/layer-hierarchy.md`,
`viewport/state.md`, `workspaces/pixel-edit.md`, `design-system/*`, the route table of `architecture/runtime.md` section 2.2a)
and Noema's `std.ui` on the `wg-6874` branch (`Noema/Lib/Stdlib/Ui.lean`, `docs/design/app-runtime.md` sections 4 and 4.4,
`runtime/noema-host-egui/src/ui.rs`). Nothing here changes either; the Noema additions are proposed in
`docs/design/ui-elements.md` of the Noema worktree `wg-6898`.

## 1. How the view is built today, and why it cannot match

Every panel is a flat `array(ui.node)` of absolutely placed nodes (`Fill`, `Border`, `Text`, `Button`, ...). Widths are guesses
(`view.tab_w` is 8 points per label byte; the chip widths of the context bar are `ws.pixel_edit.chip_w`), nothing measures text,
and there is no node for an icon next to a label, a dropdown, a checkbox, a spin field, a slider or a thumbnail. WG-6874 replaces
placement by a content tree (`Row`, `Column`, `Grid`, `Flow`, `Overflow`, `Stack`, measured `Text` with a `Fit` policy), which
removes the guessed widths and the clipped, wrapped and concatenated text of the owner's defects 1, 2 and 4. It adds no widget.

## 2. Inventory element by element

Status words: **ok** exists and matches; **restyle** exists, the look or content changes; **new spec** the Eidovra definitions are
missing or have to be rewritten; **new Noema** `std.ui` has no node for it (named in section 3).

### 2.1 Title bar

| Inventory | Eidovra today | Noema today | Needed |
|---|---|---|---|
| app icon, app name, divider | none: ADR-0984 and REQ-UI-012 say the operating system draws the title bar and the application draws none | `WindowSetTitle` only | new spec; owner choice Q13 (custom chrome or a row below the OS bar) |
| document indicator: dot (blue when unsaved), name, `•`, `32 × 32`, `12 frames` | not specified anywhere (the window title string carries the name) | none; a dot is a rounded `Box` fill (needs `Box.radius`, Q9) | new spec: definitions of the indicator text and the dirty flag; new Noema: `Box.radius` |

### 2.2 Menu bar

| Inventory | Eidovra today | Noema today | Needed |
|---|---|---|---|
| plain text menus, evenly spaced, no boxes | `view.menus`: 18 menus, `MenuBar` node (Classic-editing parity set) | `MenuBar` | restyle only (style tokens: menu padding, no frame); the reference omits menus, the spec keeps all of them |

### 2.3 Context bar (tool options)

| Inventory | Eidovra today | Noema today | Needed |
|---|---|---|---|
| groups separated by vertical dividers | none: one bar fill, the tool name, then up to four chips at `ws.pixel_edit.chip_x` | `Fill` in a `Fixed(1)` item works as a divider | new spec: groups as `Row`s of items with dividers |
| 1. tool preset: active tool icon joined to a dropdown chevron | tool name as text, no control | none | new Noema: icon+label button (`Face`), `Dropdown`; joined look needs `Box.radius` and a shared edge; new spec: which presets (brush presets are not defined for the tool) |
| 2. `Brush Size` label + spinner with arrows, value 1 | `Button` 200 "Brush 1 px", drawn **disabled** (no route; WG-6880) | `Number` (a drag value, no arrows) | new Noema: `Spin`; new spec: a route for it (WG-6880) |
| 3. `Ink` label + dropdown (drop icon, `Ink`, chevron) | `Button` 201, drawn **disabled** (WG-6880) | none | new Noema: `Dropdown` with icon+label face; new spec: the ink list as options, a route |
| 4. symmetry dropdown (`<\|>` icon, `Symmetry X`, chevron), accent outline when on | `Button` 202 "Symmetry X" toggling `ws.pixel_edit.chip_click`; wraps in its chip (defect 2) | none | new Noema: `Dropdown`; new spec: the symmetry modes as options (off, X, Y, both) and a route that sets the mode instead of toggling; icon `symmetry` |
| 5. `Pixel-Perfect` checkbox in a framed box | `Button` 203 | none (`Button.selected` is a toggled look, not a checkbox) | new Noema: `Checkbox`; framed box is a `Box` with edge and radius |
| shared height, radius, 1-px border, text on one line | 24 points high; the text fits only by luck | measured `Fit`, `text-overflow` report (WG-6898 section 4.4 of app-runtime.md) | restyle: control tokens |
| the bar shows these controls for every tool | only when the active slot is Pencil (`view.chips`) | | new spec: option groups per tool (the reference shows the brush set); other tools keep their own groups |

### 2.4 Tool strip

| Inventory | Eidovra today | Noema today | Needed |
|---|---|---|---|
| square icon buttons, one column, even spacing | 23 `GlyphButton`s, 24 points, 32-point pitch (AC-UI-661.3) | `GlyphButton` | ok; the reference shows 10 tools, the spec keeps all 23 in the same style |
| active tool: accent fill and accent outline | `selection_bg` fill for the selected slot | `GlyphButton.selected` draws the `open` widget state | restyle: tokens for the selected control (accent fill, accent edge); the radius is Q15 |
| icons: brush, eraser, eyedropper, marquee, rectangle, line, ellipse, bucket, text, hand | all but `text` exist; `text` is the reserved slot with `ui:icon.missing` (`icons/text.script` undrawn) | | new icon: `text` |

### 2.5 Left dock group

| Inventory | Eidovra today | Noema today | Needed |
|---|---|---|---|
| tabs with icon and label (`Layer Hierarchy` with layers icon, `Tilesets` with grid icon) | `Button` with the title text only, top accent edge, 1-point divider between tabs, width 8 points per byte | none | new Noema: `Tab` (icon+label, selected look, underline); new icons: `layers`; `grid` exists as `ui:icon.cmd.view_grid` |
| active tab accent fill and underline joined to the panel; inactive muted; one baseline | active: `panel` fill, accent top edge | | restyle + new Noema tab tokens |
| sprite selector dropdown (image icon, `Sprite: Hero`, chevron) | the header text `Layers: <sprite name>` | none | new Noema: `Dropdown`; new spec: the options (the document's sprites) and a route (`cmd:sprite.activate`-style command; check it exists); icon `image` |
| icon buttons: add layer `+`, new group (folder+), duplicate, delete (trash), each with a tooltip | text buttons `+`, `grp`, `dup`, `del` (defect 6); ids 20000..20003, `grp`, `dup`, `del` disabled | `GlyphButton`/`IconButton` with `tip`/`help` | new spec: icon buttons; icons: `layer.add` (box with plus, exists, differs from the plain `+`), new `plus`, new `folder_plus`, `layer.duplicate` exists, `edit_delete` is the trash (exists); the three disabled routes are WG-6880 work |
| layer row columns: eye, [lock], thumbnail on a checkerboard, name (bold when selected), opacity dropdown, blend dropdown | one row of `Button` eye/lock (blank, defect 5, disabled), the name, opacity text, blend text, mark column; text positioned in fixed columns, reads `Layer 1100%Normal` (defect 4) | `Grid`/`Row` columns (WG-6874) | new Noema: `Image` (thumbnail), `Dropdown` x2, icon-only toggle for eye and lock (a `Face` button), bold text; new spec: a surface per layer for the thumbnail, opacity options (0 to 100 in steps), 19 blend modes as options |
| selected row: accent-tinted fill, accent outline, rounded | `selection_bg` row fill | none: a row is not a control | new Noema: a clickable row region (`Region`), `Box.radius`; new spec: clicking a row selects the layer (no id or route today) |
| empty space is plain panel background | footer `N layers` row | | keep the footer (spec requirement), restyle |
| `Tilesets` panel | `view.panel_stub` ("not drawn in this version") | | stays a stub; the tab and its icon are drawn |

### 2.6 Document dock group (Viewport)

| Inventory | Eidovra today | Noema today | Needed |
|---|---|---|---|
| tab with monitor icon + `Viewport` | `Button` tab, text only | `Tab` (new) | icon `monitor` |
| home/fit button (house icon) | none in the strip; `ui:icon.cmd.view_fit` exists (`viewport.fit`) | | new spec: the button; icon `house` (home) or reuse `view_fit`: owner of the icon set decides, reference shows a house |
| zoom dropdown `800%` | the zoom label, text, 64 points, right aligned | none | new Noema: `Dropdown`; options 6.25% .. 6400% (REQ-UI-667) |
| `−` button, zoom slider (accent fill to the value, round thumb), `+` button | none | none | new Noema: `Slider`; icons `minus`, `plus`; new spec: routes for step out, step in and slide (`viewport.set_zoom`-style command; the slider maps its position to the integer zoom steps of REQ-UI-667) |
| canvas on a two-tone checkerboard, crisp pixels, inside a darker background | `Fill` checker cells (8 points) in a `Clip`, plus a `Canvas` node | `Surface` with `Backdrop::Checker` (WG-6874 section 6) | ok once the viewport moves to `Surface` (WG-6874 step 8); the darker frame is a `Box` |

### 2.7 Global look

| Inventory | Eidovra today | Needed |
|---|---|---|
| dark theme, near-black background, lighter panels, subtle 1-px borders | `ThemeTokens` dark colours, `divider` 1 point | restyle (values) |
| rounded corners on controls and panels | `Radii` is 0 or 2 only, INV-DS-003 forbids any other | owner choice Q15: allow a radius of 4 (and 6 for panels) |
| one blue accent for active, selected and on states | `accent` is limited to the roles of `egui-mapping.md` section 4 | extend the accent-role list with: selected tab, selected row edge, active tool, symmetry outline, checkbox fill, slider fill |
| white primary, grey secondary text; one size per role | `text_primary`, `text_secondary`, `ds.size.body` | ok; add a `strong` role for the selected layer name (needs Q10) |
| generous even padding; every label on one line | fixed rectangles | WG-6874 measured layout and the `text-overflow` report |
| one consistent line-icon set | 16 px masks, one stroke, plus the colour glyphs of section 7.2 | the new icons are drawn through `tools/eidovra-icon` (section 4 below) |

## 3. General UI elements Noema's `std.ui` lacks

All of them are used by this region, none is Eidovra-specific, and none exists in `std.ui` on `wg-6874` (checked against
`Ui.lean`: nodes `Fill`, `Border`, `Line`, `Text`, `Button`, `Field`, `Number`, `Canvas`, `Clip`, `MenuBar`, `Icon`, `IconButton`,
`GlyphIcon`, `GlyphButton`, `Hint`, `Surface` and the `El` containers of app-runtime.md 4.1).

| # | Element | Used by |
|---|---|---|
| 1 | dropdown / combobox (icon, text, chevron, option list, one choice) | sprite selector, ink, symmetry, opacity, blend, zoom, tool preset |
| 2 | checkbox | Pixel-Perfect |
| 3 | spin field (text field with up and down arrows) | brush size |
| 4 | slider (track, accent fill, round thumb) | zoom |
| 5 | image thumbnail (a surface fitted into a box on a checkerboard, no events) | layer thumbnail |
| 6 | icon+label tab with a selected underline | Layer Hierarchy, Tilesets, Viewport |
| 7 | icon+label button, and an icon-only button with a tooltip that follows the same face model | tool preset, add layer, new group, duplicate, delete, home, minus, plus, eye, lock |
| 8 | a clickable region around a row (selected look, one id) | layer row selection |
| 9 | a rounded corner radius on `Box` (fill and edge) | dot, framed checkbox, selected row, viewport frame, joined split button |
| 10 | a semantic group (a named region with no layout effect), and an icon identity in the view dump | the semantic check (WG-6898 step 4); the dump today holds geometry, text and flags only |
| 11 | a strong (bold) font | selected layer name |

The proposal for each is `docs/design/ui-elements.md` (Noema worktree `wg-6898`); it waits for the owner.

## 4. Icons the set lacks (drawn through `tools/eidovra-icon`, workshop palette, once an app build exists)

Present in the inventory of `design-system/icons.md` section 5: `view_grid` (grid), `edit_delete` (trash), `layer.visible` /
`layer.hidden` (eye), `layer.locked` (lock), `layer.duplicate`, `layer.add`, `disclosure_open` (a 12 px chevron), `menu_check`,
`view_fit`. Missing and to be drawn as scripts under `tools/eidovra-icon/icons/`:

`layers`, `image`, `folder_plus`, `monitor`, `house`, `drop` (ink), `symmetry` (`<|>`), `text` (reserved slot, already named),
`plus`, `minus`, `chevron_down` (16 px; the 12 px disclosure is not it), `chevron_up` and `chevron_down` small for the spin
arrows, `check` (for the checkbox), and the colour `brush` already exists. Each is also a row of the inventory table and a
`ui:icon.*` definition. Drawing needs the app, so it waits for the build; the scripts and rows are written in the spec phase.

## 5. Eidovra spec work implied (step 3)

- `view.title_bar` (new), `view.context_bar` (rewritten as groups), `view.tool_strip` (restyled), `view.dock` tabs (rewritten),
  `view.layers` (rewritten), `view.viewport` strip (new controls), and the token set (radii, borders, accent roles, text roles,
  control height and padding).
- A route-table row for every new control. New ids: title bar none (display only), context bar `200 + C` re-numbered by group,
  `300 + ...` tabs unchanged, layers header `20000..20003` keep their ids, `20004` sprite selector, row `Region` ids, per-row
  opacity and blend dropdowns, viewport strip ids. Routes that do not exist yet are `disabled` rows that point at WG-6880, not
  invented ones.
- Everything written against the proposed elements and marked pending until the owner approves them.

## 6. Order of work, by dependency

1. Owner answers the choices of `ui-elements.md` (Q1 to Q15).
2. Noema: the approved elements and `Box.radius` on top of WG-6874's `El` (host drawing, events, tokens, dump fields).
3. Eidovra spec: the definitions, tokens, icons scripts, routes, the semantic inventory as data and `tools/semantic_check.py`.
4. WG-6874 lands (the layout and the `text-overflow` report); then translate, commit, emit, build, `--view-dump`, icon
   drawing, side-by-side screenshot.

## 9. Status after the specification rewrite

The view definitions of the region are rewritten on the std.ui look elements (info row, context bar groups, tool strip, tabs with icons, layers toolbar and rows, viewport toolbar), the tokens carry radii 0, 4 and 6 and the control look (`ds.controls`), the route table has a row for every new control, the 16 icon scripts exist and `tools/semantic_check.py` holds the inventory (`pixel-edit-top-left.yaml`) against the definitions and against a view dump. What still waits for a built application: drawing the icons (their glyphs are placeholders), the dump check of `tools/layout_check.py`, and the decisions listed in ADR-1646 (implementation notes).
