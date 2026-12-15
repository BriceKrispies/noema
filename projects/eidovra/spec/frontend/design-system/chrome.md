# Chrome styling: tooltip, menu, tab, scrollbar, inspector, timeline

Values reference `tokens.md` and `color.md` tokens; no new values are introduced here except the
explicitly named ones. The behaviour of these elements is in `../components/` and the shell
documents.

## 1. Purpose and scope

Defines the appearance of the chrome elements that are not ordinary controls: tooltips, menus and
context menus, document and panel tabs, scrollbars, property inspector groups and timeline cells.

## 2. Surfaces and elevation

- Elevation is expressed only by surface tone and a 1 pt border, never by shadow. `Shadow::NONE`
  is used for `window_shadow` and `popup_shadow` (`egui-mapping.md` section 3).
- Surface order, back to front: `app_background`, `panel`, `raised`, popups over everything.
- Popups (menus, tooltips, dropdown lists, colour picker, dialogs) are `raised` with a 1 pt
  `divider` border. Tooltips and menus have radius 0; dropdown lists and the colour picker popup
  have radius 2 (`tokens.md` section 7).

### 2.1 The pressed look (WG-6783)

A button that is held looks pushed into its surface. The look is made of surface tone and edges only, never a shadow (section 2), and
it is the same for every kind of button: tool strip buttons, toolbar and context bar buttons and chips, dialog push buttons, icon
buttons, and toggle buttons in either state.

**While held.** "Held" means the primary pointer button was pressed on the enabled button and is still down. Moving the pointer off the
button while it is still down keeps the look (the press is captured by the button), and releasing it anywhere ends the look; only a
release on the button activates it (`components/` press rules). While held, the button is drawn as follows, in its own rectangle of
`w` by `h` points at the top-left corner `(x, y)`:

| Part | Pixels at scale 1.0 | Colour |
|---|---|---|
| Fill | the whole rectangle, under the parts below | `pressed` |
| Top edge | the row `y`, columns `x` to `x + w - 1` | `pressed_edge_dark` |
| Left edge | the column `x`, rows `y` to `y + h - 1` | `pressed_edge_dark` |
| Bottom edge | the row `y + h - 1`, columns `x + 1` to `x + w - 1` | `pressed_edge_light` |
| Right edge | the column `x + w - 1`, rows `y + 1` to `y + h - 2` | `pressed_edge_light` |
| Content | the label text or the icon mask, drawn at its rest position moved 1 point right and 1 point down; clipped to the fill inside the edges | the content colour of the button's state (`color.md` section 3) |

The edge is 1 pt wide and replaces the 1 pt `control_border` of the rest look for as long as the button is held. The dark edge takes the
two corners where a dark and a light side meet (top right and bottom left), so the top-left half of the outline reads as the shadow side
of a recess and the bottom-right half as its lit side, with no blur and no alpha. At a scale `s` other than 1.0 the edge is
`round_half_even(s)` physical pixels wide (at least 1) and the content moves by the same amount.

**Release.** On release the button is drawn in its rest or hover look in the same frame as the release, before the activation's
result is shown.

**Precedence.** For a button, the first row that holds decides the look:

| # | Condition | Look |
|---|---|---|
| 1 | Disabled | the Disabled row of `color.md` section 3; a disabled button is never drawn pressed |
| 2 | Held | the pressed look above, whatever the button's selected, checked or hovered state; a checked toggle shows its `on_accent` glyph as its content |
| 3 | Selected or checked | the Checked toggle row of `color.md` section 3 (a tool strip slot of the active tool: `selection_bg`) |
| 4 | Hovered | the Hover row |
| 5 | Rest | the Control default row (tool strip and option fields: `control_fill`) |

The focus ring (`color.md` section 5) is drawn over every row of this table. Rows, cells and menu items are not buttons and keep the table of
`color.md` section 3.1.

**Where it is drawn.** The application's style gives the host the pressed look once per frame (`egui-mapping.md`; the host draws the look
of a held button itself, because "held" is pointer state inside one frame that no application event reports). The look is the
`pressed` field of `std.ui.Style` (Noema's `docs/design/std-ui-icon-pressed.md`, owner decision B1 of 2026-12-12): `ds.style` gives the fill,
the two edge colours, the edge width and the content offset of the table above, and the host draws them over a `Button` or `IconButton`
while the primary pointer button is held on it.


### 2.2 Cell controls (WG-7007, ADR-1648 item 13)

Rows, cells and menu items are not buttons (`color.md` section 3.1), and a button in a toolbar, bar or form keeps the frame of section 2.1. A control
in a cell of a grid (the timeline's eye, lock and layer mode, and its header options) is a **cell control**: a Noema `CellButton`, which has
the fields of a `FaceButton` and is drawn with no frame. Its rectangle is the cell's interior (the cell less its left and top grid line:
23 x 23 at Standard density, 19 x 19 at Compact). It paints only its rectangle, to every edge of it and no pixel outside, with no stroke, radius,
gap, inset, bevel or content offset.

| State | Fill of the whole rectangle | Face |
|---|---|---|
| Rest | none (the surface behind shows: the cells' `raised`, or the active row's `grid_cross`) | the glyph in its rest colours |
| Hovered | `hover` (`Style.widgets[hovered].weak_bg_fill`) | the glyph in its hover colours |
| Held | `pressed` (`Style.widgets[active].weak_bg_fill`) | the glyph does not move |
| Latched (`selected`) | `pressed`, at rest and when hovered (hover never makes a latched cell look less latched) | the glyph in its pressed colours |
| Disabled | none in every state, no hover and no pressed fill | the glyph in `icon_disabled` |
| Keyboard focus | unchanged fill, plus a 1 pt `text_primary` ring inset 2 points inside the rectangle on all four sides | unchanged |

Priority: disabled, held, latched, hovered, rest. A control whose state is a different glyph (an eye and a closed eye, a lock and an unlocked lock,
the three layer modes) is never `selected`, so it can never take the latched fill or the accent look of a tool button; a control with one glyph and a
latched state (Onion skin) shows it as the latched fill. The focus ring is inside the rectangle because a cell has no gap: the ring outside it, as
`tokens.md` section 10 draws it for a control with a gap, would cover the grid lines and the neighbouring cell. The ring is `text_primary` (7.7:1
or more on every cell fill) and not `focus_ring`, which is 2.39:1 on the dark active row.

## 3. Tooltip and explainer (WG-6857, ADR-1553)

A tooltip names what the pointer rests on. The explainer is the same tooltip expanded in place into a longer text: what the element does, how
to use it, its shortcuts and where the manual covers it. The application gives the host the text and the settings in the frame (`tip` and
`help` of the node, `Style.tooltips`; Noema's `docs/design/std-ui-tooltips.md`), and the host shows, expands, positions and clamps it, so the
behaviour is the same for every element and a recorded input trace replays it exactly.

### 3.1 The tooltip

| Property | Value |
|---|---|
| Surface | `raised`, border 1 pt `divider`, radius 0 |
| Text | `small` (11 pt Inter 400), `text_primary` |
| Padding | 6 pt horizontal, 4 pt vertical |
| Maximum width | 280 pt (`PanelMetrics::tooltip_max_w`, read by `ShellMetrics::tooltip_max_width`); longer text wraps at word boundaries |
| Show delay | `Preferences.tooltips.delay_ms`, default 500 ms (`tokens.md` section 9, `Motion::tooltip_delay_ms`), of pointer rest; the tooltip appears and hides in one frame, with no fade (`tokens.md` section 9) |
| Hide | on pointer leave, on press, on a key press in the window other than the expand key (section 3.4), on Escape, and when the target changes |
| Text shown | the node's `tip`; when the `tip` is empty, the node's accessible label, so no element is without a tooltip |
| Shortcut line | `Label` then two spaces then the chord in `text_secondary`, same line when it fits, else a second line; the node's `tip` carries it after a tab and the host draws it in `weak_text` |
| Chord text | `Mod` is shown as `Ctrl` on Windows and Linux and `Cmd` on macOS (ADR-0497); keys are written as in the keymap file |
| Position | below the control, 6 pt gap, above it when there is no room below, then clamped inside the window; over a target larger than 96 pt high or 480 pt wide, from the pointer |

A disabled element shows its tooltip too: its `tip` is the reason it is disabled when the command layer supplies one (the disabled reason of
`qry:ui.menu_state`), and its label otherwise. (Before WG-6857 a disabled control showed a tooltip only when a reason existed; the owner's
decision of 2026-12-13 is that everything on screen has one.)

### 3.2 Coverage: every interactive element has a tip rule

Every element of the classes below carries `tip` and `help` on its node, taken from the help table of `application-shell/help.md` by the id of
the node (tools by `100 + slot`, menu rows by their entry id); an element with no table row has an empty `tip` and `help`, so it
shows its label and has no explainer.

| Class | Node | Tip source | Notes |
|---|---|---|---|
| Buttons: tool strip, toolbar, context bar chips, dialog push buttons | `GlyphButton`, `IconButton`, `Button` | table row of the node id | a toggle's tip names its state |
| Fields and number fields: property rows, dialog fields, filter fields | `Field`, `Number` | table row of the node id | the tip of a field with a unit names the unit |
| List rows: layers, frames, palette entries, assets, recent files | the row's `Button`, or a `Hint` over the row | the row's table class row (`help.row`) with the row's name | one `Hint` per row; rows never overlap |
| Tabs: document tabs, panel tabs, workspace tabs | `Button` | table row of the tab kind | the tip of a document tab is the file path |
| Canvas | `Canvas` | table row of the canvas | the tip is the sprite, zoom and tool in use |
| Canvas overlays: rulers, guides, grid, selection handles, slice and tile edges, onion skin markers | `Hint` over the overlay's rectangle | table row of the overlay | the hint is drawn over the canvas and under the cursor |
| Status-bar segments: cursor position, selection size, frame and layer, colour mode, zoom, agent indicator | `Hint` over the segment | table row of the segment | |
| Menu bar titles, menu rows, submenu rows | `Menu`, `Entry`, `Sub` | table row of the entry id, which is its command | the tip of a row with a chord shows the chord |
| Window and panel chrome: panel header, splitter, collapse button | `Hint` or `Button` | table row of the panel | the help of a panel row is the panel's help |

Not covered: scrollbar thumbs and the host's own text-edit caret (the host draws them and they have no node), and decoration with no
interaction (fills, borders, lines, labels).

### 3.3 Settings

The settings are `Preferences.tooltips` (`application-shell/types.md` section 2, ADR-1553), set by `cmd:prefs.set` and shown in Preferences,
group Appearance, under "Help and tooltips":

| Setting | Values | Default |
|---|---|---|
| Show tooltips | on, off | on |
| Tooltip delay | 0 to 2000 ms in steps of 50 | 500 ms |
| Explain on keyboard focus | on, off | on |
| Explainer key | a chord, rebound in the Keyboard Shortcuts dialog as the command `cmd:ui.explain` in the context `Tooltip` | `F1` |

`ds.style` copies the first three into `Style.tooltips` and the chord of `cmd:ui.explain` in the context `Tooltip` for the profile in use
(`ui.explain_key`, `application-shell/help.md` section 4). With Show tooltips off the host shows nothing and the expand key does nothing, and
`F1` keeps its Global meaning (section 3.4).

### 3.4 Expanding to the explainer

While a tooltip target exists (the pointer rests on an element, or, with Explain on keyboard focus on, the keyboard focus is on one) the
explainer key shows the explainer at once, without waiting for the delay. The key again, Escape, a press, any other key, or the target
changing collapses it. Escape on a tooltip that is not expanded hides it until the target changes. An element with no `help` has no
explainer and the key does nothing.

**Exception to "hide on key press".** The explainer key is the one key that does not hide the tooltip. Every other key press in the window
hides it, so a tooltip never stays over the place where the user starts to type.

**No shadowing of the Global F1.** `F1` is bound in the Global context to `cmd:ui.palette_open` with the Settings chip, "Help and settings"
(`workspaces/cross-workspace-ui.md` section 1). The explainer key is the command `cmd:ui.explain` in the context `Tooltip`, which exists only
while a tooltip target exists and the setting is on, and it is resolved before Global (`editor/pixel/shortcuts/index.md` section 2.2).
With nothing under the pointer and no focus target, `F1` is not shadowed and opens the palette on the Settings chip as before. No
default `Canvas`, `Timeline` or tool binding is `F1`, and the `Tooltip` context holds only this one command, so no drawing key is shadowed
(REQ-UI-2207).

### 3.5 The explainer

| Property | Value |
|---|---|
| Surface, border, radius, text colour | those of the tooltip (section 3.1) |
| Maximum size | 420 pt wide and 360 pt high; text beyond the height is cut with an ellipsis and the last line of the explainer points to the manual |
| Title | the tip text (the label, or the tip), `body` (13 pt), then the shortcut in `text_secondary` |
| Body | the element's `help`: plain text, `small`, wrapped at the width, paragraphs separated by a blank line |
| Footer | "`<key>` or Escape closes", `text_secondary` |
| Position | as the tooltip (section 3.1), with the larger size |

The `help` text is organised in the same four sections for every element, each a paragraph that starts with its words and is left out when
the element has nothing to say under it:

1. **What it does.** One or two sentences, with no jargon the label does not already use.
2. **How to use it.** The pointer and keyboard way, with the modifier variants.
3. **Shortcuts.** The related chords, written as in the keymap (`Mod` shown as the platform's key); read from the keymap, never typed into
   the text, so a rebinding is shown (section 4 of `help.md`).
4. **Manual.** "Manual: <page>", the page of the documentation that covers the element (`HelpTarget::Documentation`, opened by
   the Help menu's Documentation row (`cmd:ui.open_external`)).

### 3.6 Accessibility

- The accessible description of an element is its `tip`; while its explainer is shown it is the `tip`, a line break and the `help`, so a
  screen reader announces the longer text when the explainer opens (`accessibility/screen-readers.md`).
- The tooltip and the explainer never take keyboard focus and are not in the tab order. Focus stays on the element, so the explainer key and
  Escape work from the keyboard alone with Explain on keyboard focus on.
- With keyboard focus the tooltip shows after the same delay as with the pointer, and the explainer key expands it.
- The text uses the tokens of the theme in use, so the high-contrast theme applies (`accessibility/colour-blind.md`). No part of the
  explainer depends on colour alone, and nothing animates (`accessibility/reduced-motion.md`).
- Every element of section 3.2 has a label, so every element has a tooltip text even when no one wrote a `tip`.

### 3.7 MCP and tests

The text is readable by agents: `qry:ui.help_text` returns the tip and the help of an element by its id (`application-shell/help.md`
section 5), so an agent and a person read the same words.

## 4. Menu and context menu

| Property | Compact | Standard |
|---|---|---|
| Row height | 20 | 24 |
| Left padding | 8 | 8 |
| Icon slot | 16 px icon in 20 pt wide slot | 16 px icon in 24 pt slot |
| Right padding | 8 | 8 |
| Label | `body` | `body` |
| Shortcut text | `small`, `text_secondary`, right aligned | same |
| Submenu indicator | `ui:icon.menu_submenu` (12 px) at 8 pt from right | same |
| Check indicator | `ui:icon.menu_check` (12 px) in the icon slot | same |
| Separator | 1 pt `divider` line, `xs` (4 pt) above and below | same |
| Popup width | minimum 200, maximum 360 (`menu_width` is the minimum) | same |

Item states:

| State | Fill | Text |
|---|---|---|
| Enabled | none | `text_primary` |
| Highlighted (pointer or arrow key) | `selection_bg` | `text_primary` |
| Disabled | none; `selection_bg` while highlighted by the arrow keys | `text_disabled`; disabled items are highlighted by the arrow keys but never activated |
| Checked | none (check glyph only) | `text_primary` |

The precedence of these states, for a row that is also selected, hovered or pressed, is the table of
`color.md` section 3.1.

Menu bar: height `menu_bar_h`; items use `body`; the open title uses the Highlighted state (section 4.1).

### 4.1 Menu bar titles (WG-6997, ADR-1647)

The titles of the menu bar read as separate items because each is a target of its own on a surface of its own. The owner
chose this look (WG-6997, 2026-12-14).
Eidovra draws each hovered or open title as a rounded box inset from the bar's edges, with small gaps between
titles, on a menu bar whose surface differs from the panels.

| Property | Value |
|---|---|
| Bar surface | `menu_bar` (`color.md` section 2), its own token, darker than `panel` and `raised`; its bottom row is the `divider` edge (`view.bar_edge`) |
| Title row | `view.menu_titles_rect`: from `ds.menu_title_gap` (4) to the document info, `ds.menu_title_inset_y` (2) below the bar's top and 2 above its edge line, so 19 points high at the 24-point bar |
| Title box | the label width plus `Controls.pad_x` (`ds.content_inset`, 8) on each side, the title row's full height, corner radius of the `hovered` widget state (4) |
| Gap between titles | `ds.menu_title_gap` (4), the frame's item spacing |
| Idle | no fill, `text_primary` |
| Hovered | fill `menu_hover` over the whole box (`Controls.popup_hover`, the same fill as a hovered menu row), `text_primary`, no outline |
| Open | fill `selection_bg` over the whole box (the `open` widget state, as an open dropdown), `text_primary`, no outline; distinct from Hovered while the pointer is still over it |
| Document info (right) | its last text ends on the window's right content line (`W - 8`) |

The host draws the titles (Noema `std.ui` `MenuBar`): a title's padding is the frame's `Controls.pad_x`, the gap between
titles is the frame's item spacing, a title is the full height of the `MenuBar` rectangle, the hovered title takes
`Controls.popup_hover` and the title of the open menu the `open` widget state (`docs/design/ui-elements.md` of Noema,
principle 6), so the application states each value once, in the style and the title row.
Context menus open at the pointer, clamped inside the window, and close on Escape, on outside press
or on activation.

## 5. Tabs

One rule for every tab strip of the application (ADR-1649, owner decision of 2026-12-14, "the connected tab"): the dock groups of every
workspace, the document tabs, and the tab rows inside panels. It is drawn by the `Tab` and `TabStrip` elements of `std.ui`
(`egui-mapping.md` section 6, `Style.controls.tab_*`); a view never draws a tab from a fill, an edge and a label of its own. Lengths are
points; `tokens.md` section 4.1 gives the spacing as tokens.

### 5.1 The rule

| Property | Value |
|---|---|
| Strip | height `tab_strip_h` (24), fill `sunken` (`tab_fill`), full inner width of the frame, its top corners rounded `ds.radius.control` (4, `tab_radius`) so that the strip and the first tab share the frame's corner (the frame is `ds.radius.panel` 6 and its border 1 pt, so the inner radius is 5, clamped to the allowed radius 4: `INV-DS-003`); a 1 pt line in `divider` (`tab_edge`) on its last row across the whole strip, broken under the selected tab |
| Selected tab | the surface of the body below it: fill `panel` (`tab_active_fill`); 1 pt `divider` (`tab_edge`) on its top and its two sides and none on its bottom, so it is open to the body; the strip's full height (24), `tab_raise` (`ds.space.xxs`, 2) taller than an unselected tab, which covers the strip line; top corners radius 4 (`ds.radius.control`), bottom corners 0 |
| Body join | the selected tab and the first row of the body under it are one surface: any toolbar band directly under a tab strip (the viewport toolbar, the timeline's transport toolbar) has the `panel` surface (filled `panel`, or no fill so that the `panel` body shows; the timeline's transport toolbar has none), never `raised`; a tab group whose body is `sunken` starts it below such a band |
| Accent | a 2 pt bar (`tab_accent_w`) in `accent` (`tab_accent`) along the top of the selected tab, clipped to its rounded top corners; on the selected tab only, and no accent at the bottom |
| Unselected tab | no fill and no edge at rest (the strip shows); starts `tab_raise` below the strip's top; label `body`, `text_secondary` (`tab_text`) |
| Hover (unselected) | fill `hover` (`tab_hover_fill`) from `tab_raise` below the top to the strip line, top corners radius 4; label and icon `text_primary` (`tab_active_text`); a selected tab does not change on hover |
| Separator | between two adjacent unselected tabs only: 1 pt `divider`, `tab_sep_h` (16) tall, centred on the strip; none next to the selected tab or a hovered tab |
| Padding | `ds.content_inset` (8) on each side of the content: `8, icon, ds.space.s (6), label, 8`; a tab with no icon is `8, label, 8`; no minimum width; a tab is as wide as its content, at most 200, a longer label ends in an ellipsis |
| Gap between tabs | none: tabs are adjacent, the separator is drawn on the shared edge; the first tab is flush with the frame's inner left edge (no inset: no sliver of strip shows between the frame and the tab) and the last ends at least `ds.space.xs` (4, `tab_inset`) before its inner right edge |
| Content line | one line, at the middle of the rows from `tab_raise` to the strip line (row 12.5 of 24): the icon box and the label's cap height are centred on it, selected or not, so a label never moves when the selection moves |
| Icon | 16 x 16 box, the art at most 12 x 12 centred in it (2 pt safe margin), one-colour mask (`PicMask`, `icons.md` section 7.3) tinted by the label's state colour: `text_primary` selected or hovered, `text_secondary` otherwise, `text_disabled` disabled; an icon is never brighter than its label |
| Label | selected: `body_strong`, `text_primary`; unselected `body`, `text_secondary` |
| Focus | the 1 pt focus outline of `tokens.md` section 10 inside the tab rectangle |
| Disabled | label and icon `text_disabled`, no hover fill |

Contrast: `text_primary` on `panel` 12.52, `text_secondary` on `sunken` 7.52, `text_primary` on `hover` 8.65, `accent` on `panel` 4.31 (dark; light
4.57). The edge is a shape cue of 1.2 to 1.7 against its neighbours and is not the sole carrier of the state: the accent bar, the
`text_primary` and bolder label and the open join carry it independently.

### 5.2 Overflow

When the natural widths do not fit the strip, in this order: (1) the unselected tabs shrink, the longest first, their labels ending in an
ellipsis, to their icon and three characters; (2) the unselected tabs that have an icon become the icon alone (`8 + 16 + 8` = 32 wide, the
name is the tip); (3) the last unselected tabs leave the strip and are listed, in order, by the overflow button, `tab_strip_h` square at
the strip's right end (the chevron mark, the hover fill of a hovered tab), which opens a popup row per hidden tab; choosing a row
activates that tab. The selected tab keeps its natural width and is never hidden, so the active tab is always on the strip. A strip with
one tab has no overflow button and no separator.

### 5.3 Document tabs

Document tabs follow 5.1 and add: the close glyph `ui:icon.close` (12 px) at the right, 6 pt from the edge, shown on the selected tab and on
the hover of any tab (the tab is `8, icon, 6, label, 6, close 12, 6` wide); the unsaved mark, a 4 by 4 px filled square in `text_secondary`
immediately left of the label; a minimum width of 96 and a maximum of 200 with the extra width after the label (never centred); a
document tab's tip is the file path. Panel tabs have no minimum width. Keyboard focus on a tab is the focus outline of `tokens.md`
section 10 around the tab rectangle.

## 6. Scrollbars

| Property | Compact | Standard |
|---|---|---|
| Width | 6 | 8 |
| Pointer hit column | 24 | 24 (`scroll_hit_w`, `tokens.md` section 5.2, thumb drawn centred in it) |
| Thumb | `control_border`, radius 0 | same |
| Track | not drawn | not drawn |
| Minimum thumb length | 24 | 24 |
| Visibility | shown only when content exceeds the viewport | same |
| Floating | no: the bar takes layout width | same |

Scrollbars are never translucent. They appear at the viewport edge with no margin beyond
`scroll_bar_w`.

## 7. Inspector and property rows

- Group header: height 24 (both densities); `small` text in `text_secondary`; disclosure
  `ui:icon.disclosure_open` / `ui:icon.disclosure_closed` (12 px) at the left, 4 pt from the edge;
  1 pt `divider` line below the header.
- Group body: `panel_padding` indent of `indent` (12 or 14). Group separation: 12 pt (`l`).
- Property row: slot 24 pt (both densities); label in `body` `text_secondary` in the label column;
  value in the value column in the control's style (`controls.md`).
- Label column width: 40 % of the inspector width, minimum 96 pt; value column takes the rest.
- Mixed value shows an em dash in the value (`controls.md` section 7).
- Row hover: no fill (rows are not targets); the value control's hover applies.

## 8. Timeline

| Property | Compact | Standard |
|---|---|---|
| Track row height | 20 | 24 |
| Frame column width at zoom 1 | 12 pt | 12 pt |
| Frame ruler text | `numeric_small`, `text_secondary`; label every 1 frame when a frame is 16 pt or wider, every 5 frames from 8 pt to under 16 pt, every 10 frames below 8 pt | same |
| Ruler height | 20 | 24 |
| Grid lines | 1 pt `divider` between frame columns, shown at zoom at least 8 pt per frame | same |
| Playhead | 1 pt `accent` vertical line through all tracks and the ruler | same |
| Cel cell | fill `raised`; empty cell is no fill | same |
| Selected cel | fill `selection_bg` | same |
| Tag band | fill `sunken`, label `small` `text_primary` | same |
| Key marker | 8 by 8 px diamond filled `text_primary`; selected key filled `accent` | same |
| Track label | `body`, `text_secondary`; selected track `text_primary` | same |

Zoom range and frame widths are defined by the timeline behaviour owner; the styling values above
hold at any zoom. The pixel timeline `ui:panel.timeline` (`panels/animation-timeline.md` section 7, ADR-1648)
takes them with differences of its own: its default column is 24 pt (zoom 2), so each frame cell is
square and numbered; its playhead is 2 pt of `accent`; a cel is a 12 pt filled dot in a cell with no fill, an empty
crossing is empty (only the active empty cell shows its `text_primary` ring, ADR-1648 item 13), and the active cel is the lighter `cel_active` fill with its dot (or that ring), never an outline; the current frame's
column and the active layer's row, every cell of it included, are tinted the muted slate `grid_cross` (the cross-hair, distinct from `hover`), the current frame's header cell and the active row's first cell carrying a 2 pt `accent` bar (the tab rule's family, ADR-1649); one 1 pt `grid_line` outline encloses the grid and its field; its header row is in the rows' `raised` tone,
set apart by the grid line under it; the grid ends at the last frame, and the body beside and below it is the `grid_field`, a grey set apart from the cells (ADR-1648 item 13); a 1 pt `grid_line` line is on every cell edge, the layer columns and the name column included; and the eye, lock and layer mode are frameless cell controls (section 2.2). Key markers are 8 px across. The pointer target of a key is the timeline cell that
contains it: a 12 pt wide by `timeline_row_h` rectangle, class E2 of ADR-0958. The 24 pt rule does not
apply to timeline cells, because they are cells of a keyboard-operable grid (`numeric-and-curves.md`
section 4.3).

## 9. Requirements

### REQ-DS-023 — Flat popup elevation

- **Statement:** Popups are distinguished from the surface behind them by fill and 1 pt border only.
- **Priority:** must

#### AC-DS-023.1 — No shadow painted

- **Criterion:** In a golden rendering of a menu over the viewport, the pixels adjacent to the menu's outer edge outside the border equal the underlying surface pixels exactly (no darkening band).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("menu over the viewport")].
golden := underlying_surface_pixels.
tolerance := exact.
expect := [pixels_adjacent_to_menu_outer_edge_outside_border == underlying_surface_pixels].
```

### REQ-DS-024 — Tooltip contract

- **Statement:** Tooltips follow section 3: every interactive element shows one, the explainer key expands it, and the settings of section 3.3 are honoured.
- **Priority:** must

#### AC-DS-024.1 — Delay

- **Criterion:** A tooltip appears 500 ms after pointer rest on a control with tooltip text, with a tolerance of plus or minus 20 ms, and not before 480 ms.
- **Verification:** ui-interaction
- **Class:** approximate

```test
kind := ui_interaction.
given := [fixture("control with tooltip text"), fixture("pointer at rest on the control")].
do := [rest_pointer_on_control, wait_for_tooltip].
expect := [tooltip_shown_ms >= 480.0, f64.abs(tooltip_shown_ms - 500.0) =< 20.0].
```

#### AC-DS-024.2 — Clamp inside window

- **Criterion:** A tooltip anchored at the bottom-right corner of the window is placed fully inside the window bounds.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("window"), fixture("control anchored at the bottom-right corner of the window")].
do := [show_tooltip_at_bottom_right_anchor].
expect := [tooltip_fully_inside_window == true].
```

#### AC-DS-024.3 — Every element has a tooltip

- **Criterion:** In every frame of the application, every node of the classes of section 3.2 has a tooltip text: its `tip` or, when that is empty, its label.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(N, ui.help_node, holds(\+ (ui.tooltip_text(N) == ""))).
evidence := static("the frame of app.view, every node of the classes of section 3.2").
```

#### AC-DS-024.4 — The explainer key expands and collapses

- **Criterion:** With a tooltip target that has a non-empty `help`, the explainer key shows the explainer in the same frame, whatever the delay; the key again, Escape, another key, a press and the pointer leaving each collapse it; a target with an empty `help` is unchanged by the key; with Show tooltips off nothing is shown.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("button with tip and help"), fixture("pointer at rest on the button")].
do := [press_explain_key, press_explain_key, press_explain_key, press_escape, press_escape].
expect := [shown_after(1) == Explainer(), shown_after(2) == Tip_or_none(), shown_after(3) == Explainer(), shown_after(4) == Tip_or_none(), shown_after(5) == Hidden()].
```

#### AC-DS-024.5 — The explainer fits

- **Criterion:** The explainer is at most 420 pt wide and 360 pt high and lies fully inside the window, at every window size of the reference set.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("window"), fixture("element with a long help text at each corner of the window")].
do := [press_explain_key_at_each_corner].
expect := [explainer_width =< 420.0, explainer_height =< 360.0, explainer_fully_inside_window == true].
```

#### AC-DS-024.6 — The Global F1 is not shadowed

- **Criterion:** With no tooltip target, the key `F1` runs `cmd:ui.palette_open` with the Settings chip; with a target it runs `cmd:ui.explain` and not the palette; the keymap rows of every other context are unchanged.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.f1_without_target == CommandRef("ui.palette_open") and ui.f1_with_target == CommandRef("ui.explain") and ui.drawing_keys_unshadowed).
evidence := concrete.
```

### REQ-DS-025 — Menu row geometry

- **Statement:** Menu rows use the heights and paddings of section 4.
- **Priority:** must

#### AC-DS-025.1 — Row height

- **Criterion:** In Compact, every menu row is 20 pt tall and every separator is 1 pt plus 6 pt margin, measured in a golden rendering of a menu with eight items and one separator.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [menu(items(8), separators(1), density(Compact()))].
golden := menu_rendering(Compact()).
tolerance := exact.
expect := [every_row_height_pt == 20, every_separator_height_pt == 1, every_separator_margin_pt == 6].
```

### REQ-DS-026 — Tab styling

- **Statement:** Every tab strip follows section 5 (ADR-1649): the selected tab is the body's surface with a 2 pt accent bar on its top, 1 pt edges on top and sides, open at the bottom, and 2 pt taller than the others; unselected tabs are bare; no tab has an accent anywhere else.
- **Priority:** must

#### AC-DS-026.1 — Single active edge

- **Criterion:** In a strip with three tabs, the accent bar appears on exactly one tab, the active tab, along its top and nowhere else; the active tab's fill equals the body's fill; the strip line is absent under the active tab and present under the others; the active tab's top is 2 pt above the others' in a golden rendering.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [tab_strip(tabs(3))].
golden := tab_strip_rendering.
tolerance := exact.
expect := [accent_bar_tab_count == 1, accent_bar_tab == active_tab, accent_bar_edge == top, active_fill == body_fill, strip_line_under_active == false, strip_line_under_others == true, active_top_above_others_pt == 2].
```

#### AC-DS-026.2 — Tab geometry

- **Criterion:** In a strip of the tabs Palettes and Tilesets at 1920 x 1080, the first tab starts at the frame's inner left edge with no inset and its top-left corner has radius 4, concentric with the frame's rounded corner, each tab's icon starts 8 pt from the tab's left edge, its label ends 8 pt from the tab's right edge, the icon and the label are 6 pt apart, the tab is as wide as that content with no minimum, the active tab's top is 2 pt above the other's, and a 16 pt separator stands only between two inactive tabs, in a golden rendering.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [tab_strip(tabs(3), active(0))].
golden := tab_strip_geometry.
tolerance := exact.
expect := [first_tab_inset_pt == 0, first_tab_top_left_radius_pt == 4, tab_pad_left_pt == 8, tab_pad_right_pt == 8, tab_icon_label_gap_pt == 6, tab_min_width_pt == 0, active_top_above_others_pt == 2, separator_count == 1, separator_height_pt == 16].
```

#### AC-DS-026.3 — Tabs that do not fit

- **Criterion:** In a strip whose tabs do not fit, the inactive tabs first shrink with an ellipsis, then show their icon alone, then the last inactive tabs leave to the overflow menu in order, and the active tab is on the strip in every case, in a golden rendering of each step.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [tab_strip(tabs(6), active(5), width_steps(4))].
golden := tab_strip_overflow.
tolerance := exact.
expect := [step1_ellipsis == true, step2_icon_only == true, step3_overflow_menu == true, active_tab_on_strip_all_steps == true].
```

#### AC-DS-026.4 — Tab icons follow their label

- **Criterion:** Every tab icon is a one-colour mask drawn in its label's state colour, never brighter than its label and at least 3 to 1 against its tab's surface, in a golden rendering of an active, a hovered and an inactive tab.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [tab_strip(tabs(3), active(0), hover(1))].
golden := tab_strip_icons.
tolerance := exact.
expect := [icon_is_mask == true, icon_brighter_than_label_count == 0, icon_contrast_min >= 3].
```

### REQ-DS-027 — Scrollbar and timeline geometry

- **Statement:** Scrollbars and timeline cells use the values of sections 6 and 8.
- **Priority:** must

#### AC-DS-027.1 — Scrollbar width

- **Criterion:** The scrollbar of a scroll area with overflow has width 6 pt in Compact and 8 pt in Standard.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [scroll_area(overflow(true))].
golden := scroll_area_rendering.
tolerance := exact.
expect := [scrollbar_width_pt(Compact()) == 6, scrollbar_width_pt(Standard()) == 8].
```

#### AC-DS-027.2 — Frame column width

- **Criterion:** At timeline zoom 1, the distance between two adjacent frame grid lines is 12 pt, within 0.5 physical pixel at scale 1.0.
- **Verification:** unit
- **Class:** approximate

```formal
statement := holds(f64.abs(ds.frame_column_px(1.0, 1.0) - 12.0) =< 0.5).
evidence := concrete.
```

### REQ-DS-028 — A held button looks pressed in

- **Statement:** While the primary pointer button is held on an enabled button of any kind, the button is drawn with the pressed look
  of section 2.1 (fill `pressed`, 1 pt inset edge, content moved 1 point right and down), in both themes, and with no shadow; on release
  it returns to its rest or hover look in the same frame.
- **Priority:** must

#### AC-DS-028.1 — Exact pixels of a held tool strip button

- **Criterion:** In the `pixel_edit` workspace at 1920 x 1080 and scale 1.0, dark theme, the Eraser button of the tool strip (slot 8, id 108,
  rectangle `x = 8`, `y = 384`, 32 x 32 points, `ws.pixel_edit.tool_slot_y(1080, 8)`) is held by a pointer press at its centre that is not released.
  In the window's capture: every pixel of the row `y = 384` for `x = 8..39` and of the column `x = 8` for `y = 384..415` is `#16181C`; every
  pixel of the row `y = 415` for `x = 9..39` and of the column `x = 39` for `y = 385..414` is `#4B525D`; every pixel of the interior
  `x = 9..38`, `y = 385..414` that is not covered by the button's content is `#343A43`; and the content pixels of the held capture equal the content
  pixels of the rest capture moved by `(+1, +1)`. The same capture in the light theme has `#7A808B`, `#FFFFFF` and `#D6DBE3` in the same places.
  After the release, the 32 x 32 region equals the rest (or hover) capture of the same button exactly. No pixel outside the button's rectangle
  differs between the held and the rest capture.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("pixel_edit workspace at 1920 x 1080, scale 1.0, dark theme"), fixture("tool strip slot 8 Eraser button, id 108, rectangle x = 8, y = 384, 32 x 32 points")].
do := [pointer_press_and_hold(centre(rect(8, ws.pixel_edit.tool_slot_y(1080, 8), 32, 32))), capture_held, switch_theme(1), capture_held_light, release_pointer, capture_released].
golden := rest_capture.
tolerance := exact.
expect := [pixels_row(384, 8, 39) == "#16181C", pixels_column(8, 384, 415) == "#16181C", pixels_row(415, 9, 39) == "#4B525D", pixels_column(39, 385, 414) == "#4B525D", interior_uncovered_pixels(9, 38, 385, 414) == "#343A43", held_content == shift(rest_content, 1, 1), light_pixels_row(384, 8, 39) == "#7A808B", light_pixels_column(8, 384, 415) == "#7A808B", light_pixels_row(415, 9, 39) == "#FFFFFF", light_pixels_column(39, 385, 414) == "#FFFFFF", light_interior_uncovered_pixels(9, 38, 385, 414) == "#D6DBE3", released_region_32x32 == rest_or_hover_region_32x32, pixels_outside_button_rect_differing_from_rest == 0].
```

#### AC-DS-028.2 — No shadow, every button kind

- **Criterion:** For one button of each kind of section 2.1 (tool strip, context bar chip, dialog push button, icon button, a checked and an
  unchecked toggle), held in each theme, the pixels outside the button's rectangle equal those of the rest capture (no shadow and no glow), and the
  four edges and the fill have the colours of section 2.1.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [button_each_kind(tool_strip, context_bar_chip, dialog_push_button, icon_button, toggle_checked, toggle_unchecked), themes([0, 1])].
do := [hold_each_button].
golden := rest_capture.
tolerance := exact.
expect := [pixels_outside_button_rect == rest_pixels_outside_button_rect, held_top_edge(0) == theme.pressed_edge_dark(0), held_left_edge(0) == theme.pressed_edge_dark(0), held_bottom_edge(0) == theme.pressed_edge_light(0), held_right_edge(0) == theme.pressed_edge_light(0), held_fill(0) == theme.pressed(0), held_top_edge(1) == theme.pressed_edge_dark(1), held_left_edge(1) == theme.pressed_edge_dark(1), held_bottom_edge(1) == theme.pressed_edge_light(1), held_right_edge(1) == theme.pressed_edge_light(1), held_fill(1) == theme.pressed(1)].
```

## 10. Invariants

### INV-DS-006 — Chrome colours are tokens

- **Statement:** Every chrome element's colour is one of the tokens of `color.md` section 2.1.
- **Verification:** static-analysis

```formal
statement := all(E, ds.chrome_element,
        holds(ds.is_token_colour(0, ds.element_colour(0, E)) and ds.is_token_colour(1, ds.element_colour(1, E)))).
evidence := static("the colour tokens of color.md section 2.1").
```

## 11. Testing requirements

- TEST-DS-029 verifies AC-DS-023.1, AC-DS-025.1, AC-DS-026.1, AC-DS-026.2, AC-DS-026.3, AC-DS-026.4, AC-DS-027.1 (golden-image set).
- TEST-DS-030 verifies AC-DS-024.1, AC-DS-024.2 (ui-interaction).
- TEST-DS-031 verifies AC-DS-027.2 and INV-DS-006 (unit and static-analysis).
- TEST-DS-035 verifies AC-DS-028.1 and AC-DS-028.2 (golden-image of held buttons).

### TEST-DS-029 — Chrome golden set

- **Verifies:** AC-DS-023.1, AC-DS-025.1, AC-DS-026.1, AC-DS-026.2, AC-DS-026.3, AC-DS-026.4, AC-DS-027.1
- **Method:** golden-image, both themes, both densities.

### TEST-DS-030 — Tooltip behaviour

- **Verifies:** AC-DS-024.1, AC-DS-024.2, AC-DS-024.3, AC-DS-024.4, AC-DS-024.5, AC-DS-024.6
- **Method:** ui-interaction with a simulated clock (the UI test clock, not wall time); the host's tests of Noema `std.ui` cover show, expand, collapse, disabled, off, the delay and the clamp, and `noema-app window --drive` shows a tool strip button's tooltip and explainer.

### TEST-DS-035 — Held buttons

- **Verifies:** AC-DS-028.1, AC-DS-028.2
- **Method:** golden-image, both themes, scale 1.0: a window driven by an input trace that presses each button and does not release it
  (`noema-app window --drive`), captured, then the same trace with the release, captured; region comparison of the button rectangle and of
  the rest of the window.

### TEST-DS-031 — Timeline geometry and token use

- **Verifies:** AC-DS-027.2, INV-DS-006
- **Method:** unit and static-analysis.

## 12. Edge cases

- A tab label with only spaces: rendered with width of the minimum tab width.
- A menu opened at the bottom edge with insufficient room: opens upward, clamped inside the window.
- A timeline zoomed so that a frame is narrower than 8 pt: grid lines are hidden; cels and keys stay drawn.

## 13. Platform considerations

Browser: the tooltip is drawn by egui, never by the browser's native tooltip, so the delay and
styling are identical. Native: identical.

## 14. Security considerations

None. Tooltip text is UI-owned text, escaped by egui; no markup is interpreted.
