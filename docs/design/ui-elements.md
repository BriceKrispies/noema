# std.ui: the elements a real tool UI needs (WG-6898)

Status: approved by the owner on 2026-12-13 (section 12); implemented in the absolute `Node` form first, the `El` leaves follow WG-6874's content tree. This note adds nodes, events and style tokens to `std.ui` and `std.app`, which are public interfaces of the
Noema standard library (`Noema/Lib/Stdlib/Ui.lean`) used by every application. Nothing is implemented until the owner
chooses (section 12). It is written against the layout model of `docs/design/app-runtime.md` (WG-6874, branch `wg-6874`:
`std.ui.El`, `Row`, `Column`, `Stack`, `Grid`, `Flow`, `Overflow`, measured text, `Fit`, the `text-overflow` report); where
that branch is not merged yet, the names are the ones of its section 4.1.

## 1. Why

The owner's reference for Eidovra's pixel-edit workspace (a dark tool UI: icon-and-label tabs, dropdowns, a checkbox, a spin
field, a slider, thumbnails, selectable rows, rounded bordered controls) cannot be said in today's `std.ui`. The gaps are
general: every editor, inspector or dashboard needs them. None names Eidovra. The alternative, drawing each of them from
`Fill`, `Text` and `Button` in the program, would put popup logic, keyboard handling, focus and dismissal into every
application, and the host could neither measure nor check them. Measured by the owner's review of 2026-12-13 (defects 2, 4, 5, 6,
7), a control assembled from loose pieces is exactly what goes wrong.

## 2. Principles

1. **A leaf element of `El`, no `Rect`.** Each new node is an `El` leaf like `Button` (app-runtime.md 4.1): it is placed by
   the layout, hugs its measured face, and during migration it also exists as an absolute `std.ui.Node` with a `Rect`.
2. **One face model.** A button, a tab, a dropdown and a menu of options all show the same thing: an optional picture, an
   optional text and an optional trailing mark. Defined once as `Face` (section 3), measured once by the host.
3. **The host owns transient state, the program owns values.** Whether a dropdown is open, which option is highlighted and the
   spin field's draft text are host state keyed by node id, driven only by recorded input, like a `Scroll` offset and the
   `Overflow` "more" menu (app-runtime.md 4.2 rule 4, 4.4). The program receives one event when a value is chosen.
4. **The theme is the style.** The host holds no colour, radius or icon art. Every look token is in `std.ui.Style` (section 9),
   so two hosts draw the same picture.
5. **Text never wraps.** Every face text is `OneLine` (app-runtime.md 4.4); a face that does not fit its box is a
   `text-overflow` finding naming kind, id and label.
6. **A menu title is a padded box.** The titles of a `MenuBar` are padded by `Controls.pad_x` on each side, like every
   face, and the frame's item spacing apart. Each is a box the full height of the `MenuBar` rectangle, with the corner
   radius of its widget state, so an application insets the row of titles inside its bar by the rectangle it gives. A
   hovered title is filled with `Controls.popup_hover`, the fill of a hovered menu row, with no outline; the title of the
   open menu is drawn in the `open` widget state, as an open combo box is. egui's own menu style (2 points of padding, a
   short hover tint, the hover state for an open title) ran the titles together and hid which menu was open (WG-6997). A `Field` is padded the same way: its text is `Controls.pad_x` in from
   the field's left edge and centred across its whole rectangle, so a field's text and a plain value beside it share a line.
7. **Everything is nameable.** Each element carries a `Label` (accessibility name), a `tip` and a `help` as the existing
   controls do (std-ui-tooltips), and appears in the view dump with its role, label, icon name and group (section 8).

## 3. The shared parts

```text
std.ui.Pic    = NoPic | PicGlyph(name: str, Glyph) | PicMask(name: str, Mask)
std.ui.Trail  = NoTrail | Chevron
std.ui.Face   = Mk(pic: Pic, text: Text, show_text: bool, trail: Trail)
std.ui.ChoiceItem = Mk(label: Label, face: Face, enabled: bool)
```

- `Pic` carries the icon's **name** (for example `ui:icon.layer.visible`). The host draws the glyph or mask as it does for
  `GlyphIcon` and `IconButton` today (glyph slots take the style's `icons` palette in the node's state, a mask takes the text
  colour of the state); the name is only for the view dump and for the semantic check, never for drawing. `show_text` false is an
  icon-only face (the `Label` then names it, and its `tip` shows as the tooltip).
- `Trail.Chevron` draws the style's `marks.chevron` mask (section 9) at the right, tinted like the text.
- Intrinsic size of a face: `pad_x + pic width + gap + galley width (ceil) + gap + trail width + pad_x`, height at least
  `Style.interact_size_y`; parts that are absent contribute nothing and no gap. Pixels are integer points; the galley is the
  one-line measurement of app-runtime.md 4.4. A face is never narrower than `interact_size_x` when it is a button.

## 4. The elements

All shapes are `El` leaves. `id` is a `u32` unique in the frame; `enabled` false draws the disabled state, sends no event and
still shows its tooltip (the program puts the reason in `tip`).

### 4.1 `FaceButton`: icon+label button, icon-only button, split part

```text
El.FaceButton(id: u32, Label, Face, enabled: bool, selected: bool, tip: str, help: str)
```

Event: `Click(id)` (existing). `selected` draws the `open`/pressed look and sets the accessibility toggled state, as
`Button.selected` does. A toolbar icon button is a `FaceButton` with `show_text` false; the existing `IconButton` and
`GlyphButton` are the same thing with a fixed face and stay for compatibility until section 11 retires them.

Host drawing: the widget visuals of the state (`rect` with `corner_radius`, `bg_stroke`), then the face centred in the
content box. Theme tokens: `Style.widgets`, `Style.pressed`, `Style.controls` (section 9).

### 4.1a `CellButton`: a frameless cell control (WG-7007)

`CellButton` has the fields of `FaceButton` and paints no frame: nothing at rest, the rectangle filled on hover, hold and `selected`.
It is for a control in a cell of a grid. See `ui-cell-button.md`.

### 4.2 `Dropdown`: combobox with an option list

```text
El.Dropdown(id: u32, Label, face: Face, options: array(ChoiceItem), selected: u32, enabled: bool, tip: str, help: str)
```

The closed control is `face` (the program writes the face of the current choice: icon, text, `Trail.Chevron`). Hug size is the
**widest** option face plus the trailing mark, so the control does not change width when the choice changes. Opening (click,
Enter or Space, Alt+Down) shows the option list as a popup below the control (above when there is no room, clamped inside the
window), each row an `ChoiceItem.face` at the control's height; the choice under the pointer or keyboard is highlighted and
`selected` is drawn checked. Up, Down, Home, End, Enter, Escape, and a click outside work as in any combobox. The popup is
host state, never part of the program's tree; it lies over everything, like the tooltip.

Event: `Choice(id: u32, index: u32)` on picking an enabled option (appended to `std.app.Event`). Escape or an outside click
sends nothing. An out-of-range `selected` or an empty `options` is refused as `refused:ui.dropdown`.

An editable combobox (type a value) is not proposed; the zoom dropdown offers presets.

### 4.3 `Checkbox`

```text
El.Checkbox(id: u32, Label, checked: bool, text: Text, enabled: bool, tip: str, help: str)
```

A box of `Style.controls.check_size` points followed by the text; the box is filled with `check_on` and holds the style's
`marks.check` mask when checked, an empty bordered box when not. Event: `Toggled(id: u32, on: bool)` (appended): the host
sends the new value on click or Space and the program decides; the node is drawn from `checked` only, so a program that ignores
the event shows no change. Accessibility role: checkbox with the checked state.

### 4.4 `Spin`: numeric field with arrows

```text
El.Spin(id: u32, Label, value: i64, min: i64, max: i64, step: i64, enabled: bool, tip: str, help: str)
```

A one-line text field showing `value` with two small arrows (`marks.spin_up`, `marks.spin_down`) stacked at the right inside
the field. Click on an arrow, Up and Down keys, and the wheel (while focused) step by `step`; typing edits a draft; the commit
rules are those of `Number` (Enter, Tab, focus loss; Escape restores). Events: `NumberChanged(id, v)` while stepping or typing,
`NumberCommitted(id, v)` on commit (both existing). Values are clamped to `[min, max]` by the host before the event.
`Number` (a drag value) stays as it is.

### 4.5 `Slider`

```text
El.Slider(id: u32, Label, value: i64, min: i64, max: i64, step: i64, enabled: bool, tip: str, help: str)
```

A horizontal track of `Style.controls.slider_track_h`, filled with `slider_fill` from the left to the value and
`slider_track` after it, with a round thumb of radius `slider_thumb_r`. It takes the width the layout gives it (`Fill` is the
usual size). Drag, click on the track, Left/Right (by `step`) and Home/End work. Events: `NumberChanged(id, v)` during a drag or
key, `NumberCommitted(id, v)` on release (existing events; `NumberCommitted` already means "the value is final"). The
mapping between the integer and what it means (a zoom scale, a percent) is the program's.

### 4.6 `Image`: a thumbnail

```text
El.Image(Label, surface: u32, fit: Zoom, backdrop: Backdrop, tip: str, help: str)
```

The retained surface `surface` (app-runtime.md section 6) drawn into the node's box, `ZoomFit` scaling it down or up to the
largest integer-or-fractional scale that fits (nearest-neighbour, no smoothing), centred, on `backdrop` (the existing
`Checker`). It has no id, takes no pointer and sends no event; it is a picture. An unknown surface draws the backdrop only.
`Surface` stays the interactive, zoomable, pannable node.

### 4.7 `Tab` and `TabStrip` (WG-7037, owner decision of 2026-12-14: the connected tab)

```text
El.Tab(id: u32, Label, Face, selected: bool, enabled: bool, tip: str, help: str)
TabStrip(at: At, Rect, Label, tabs: array(TabItem), selected: u32)       absolute form
TabItem = Mk(at: At, label: Label, face: Face, enabled: bool, tip: str, help: str)
```

A tab is drawn by one rule, in a strip or alone (`controls.tab_*`; all lengths in points):

- A **selected** tab is the surface of the panel body below it (`tab_active_fill`), `tab_edge` (1 pt) on its top and its two sides and
  none on its bottom, an accent bar of `tab_accent_w` along its top (`tab_accent`, clipped to the rounded top corners of radius
  `tab_radius`), and it is the strip's full height: `tab_raise` taller than the unselected tabs. It covers the strip line, so it is
  open to the body.
- An **unselected** tab is bare (the strip's `tab_fill` shows), starts `tab_raise` below the top, and under the pointer is filled
  `tab_hover_fill` with the active text colour. A separator (1 pt `tab_edge`, `tab_sep_h` tall, centred) stands between two adjacent
  unselected tabs, never next to the selected tab or a hovered one.
- Picture and label share one centre line (`tab_raise` below the top to the bottom edge less the strip line) in the label's state
  colour: `tab_active_text` selected or hovered, `tab_text` otherwise. A `PicMask` is tinted by that colour, so a tab's icon is never
  brighter than its label; a `PicGlyph` keeps its palette.

`TabStrip` draws its own fill (`tab_fill`), the 1 pt strip line (`tab_edge`) along its bottom, and lays the tabs out, because only
the host can measure text. The first tab is flush with the left end (the strip's top corners are rounded by `tab_radius`, so a strip inside a rounded frame
shares its corner; a selected tab that starts the strip draws no left edge, the frame's border is already there) and the last ends at least `tab_inset` before the right end. Each tab is as wide as its face (`pad_x`, picture, `icon_gap`, text, `pad_x`; a selected tab at most 200). When the tabs do not
fit: (1) the unselected tabs shrink, longest first, their labels ending in an ellipsis, to their picture and three characters;
(2) then the unselected tabs that have a picture are the picture alone; (3) then the last unselected tabs leave the strip and are
listed by an overflow button (a chevron, as wide as the strip is high) at the strip's right end, a popup of the hidden tabs; the
selected tab is never hidden. `Click(id)` carries the tab's own id, from the strip or from the overflow menu. Accessibility: the strip
is a group, each tab a `Tab` with the selected state. A strip's tabs are addressed by their `At` under the strip's.

Keyboard: Left and Right between the tabs belong to the `El` strip of WG-6874 and are not in the absolute form.

### 4.8 `Region`: a clickable row

```text
El.Region(id: u32, Label, selected: bool, enabled: bool, tip: str, help: str, El)
```

Lays out as its child; draws nothing itself (the child's `Box` carries the selected fill and edge, so the look is the
program's), but a press and release on it that no control inside consumed sends `Click(id)`; a double click sends `Click` twice
(the program counts). Hover over it shows the tooltip of the region (`Hint`'s role). Accessibility role: list item or button
with the selected state. It is what makes a layer row, a swatch or a timeline cel selectable without a hidden button.

### 4.9 `Group`: a named region with no layout effect

```text
El.Group(Label, El)
```

Lays out as its child. It exists to name a logical group (a toolbar's option group, a panel, a layer row) for accessibility
(a labelled group) and for the view dump (section 8), so a check can say "the `Brush Size` control is in the `tool options`
group, second place". It draws nothing and sends nothing.

### 4.10 `Box.radius` and `Font.Strong`

- `std.ui.Box` gains `radius: u8` (corner radius of its fill and edge, in points; 0 as today). A dot is a `Box` of `Fixed(8)` by
  `Fixed(8)` with radius 4; a framed control, a selected row and a viewport frame use the radius too. The existing
  `WidgetVisuals.corner_radius` already does this for widgets.
- `std.ui.Font` gains `Strong` (appended): the bold weight of the proportional family, used for a selected name or a heading.
  It needs a bold face in the pinned fonts; the host refuses a build whose pinned fonts have none
  (`Codegen.HostEgui.runtime.pins`), and measurement uses it like any font.

## 5. Events appended to `std.app.Event`

| Constructor | Sent by |
|---|---|
| `Toggled(id: u32, on: bool)` | `Checkbox` |
| `Choice(id: u32, index: u32)` | `Dropdown` |

Everything else reuses `Click`, `NumberChanged` and `NumberCommitted`. A trace records the input (keys, pointer), not the event,
so a replay produces the events again (as for `FieldCommitted`).

## 6. Layout coordination with WG-6874

- Every element above is an `El` leaf with an **intrinsic size** the layout asks the host for (`Hug`): face size (section 3),
  checkbox box plus gap plus galley, spin field = galley of the widest of `min` and `max` plus arrows plus padding, slider and
  image have none of their own (`Fill` or `Fixed` is required; a `Hug` slider is refused at build as `refused:ui.size`).
- Heights default to `Style.interact_size_y` (the control height token), so a `Row` of mixed controls has one height and
  `cross: Center` aligns the rest.
- A `Grid` column of `Hug` size measures dropdown and button cells like any cell; the layer row's opacity and blend columns
  therefore line up across rows.
- `Overflow` moves a hidden dropdown, checkbox or button into the "more" menu as a plain entry with its face text; a hidden
  `Dropdown` is not offered there (a menu of menus) and is refused at build inside an `Overflow`
  (`refused:ui.overflow-dropdown`); the program puts such a control in a `Flow` instead.
- All of these participate in the `text-overflow` and `undersized` findings (section 7).

## 7. Host reports

- `text-overflow`: face text wider or taller than the content box of a `FaceButton`, `Dropdown` (closed face), `Checkbox`,
  `Tab`, `Spin` value. Same sentence shape as app-runtime.md 4.4 (`needs WxH on one line, has WxH`), same channels.
- `undersized`: below `interact_size` (WG-6861), including a `Slider` thinner than its thumb and a `Checkbox` smaller than its box.
- `overflow`: outside the window or `Clip`, unchanged.
- New, `unnamed`: a node with an empty icon name where `show_text` is false (an icon-only control must be nameable); the
  `Label` is not empty by construction, so this checks the face's `Pic` name. Reported by id and label.

## 8. The view dump (the evidence for the semantic check)

`noema-app record --view-dump` today lists kind, id, rectangle, flags and text, nothing of the icon, the group or the role
beyond the kind. WG-6898's semantic check reads it, so the format gains fields (one line per node, depth by two spaces, as now):

```text
KIND ID X Y W H FLAGS TEXT            before
KIND ID X Y W H FLAGS TEXT \t ICON \t GROUP-PATH   after: tab-separated trailing fields
```

- `KIND`: `face_button`, `dropdown`, `checkbox`, `spin`, `slider`, `image`, `tab`, `region`, `group` plus the existing kinds.
- `FLAGS`: `e` enabled, `s` selected, `c` checked, `o` open (dropdown).
- `TEXT`: label, then the face text, then for a dropdown its options joined by `|` and the selected index, for a value control
  its value, min and max.
- `ICON`: the `Pic` name or `-`.
- `GROUP-PATH`: the labels of the enclosing `Group`s and `Region`s from the root, joined by `/`.

The dump is additive (trailing fields); `tools/routes.py --dump` of Eidovra reads the first columns only and keeps working.

## 9. Style tokens, appended to `std.ui.Style`

```text
std.ui.Marks    = Mk(chevron: Mask, check: Mask, spin_up: Mask, spin_down: Mask)
std.ui.Controls = Mk(
    pad_x: i32, icon_gap: i32, text_gap: i32,
    check_size: i32, check_radius: u8, check_on: Color, check_off_edge: Color, check_mark: Color,
    slider_track_h: i32, slider_track: Color, slider_fill: Color, slider_thumb_r: i32, slider_thumb: Color,
    tab_fill: Color, tab_text: Color, tab_active_fill: Color, tab_active_text: Color,
    tab_accent: Color, tab_accent_w: i32, tab_radius: u8,
    popup_fill: Color, popup_edge: Color, popup_edge_width: f64, popup_radius: u8, popup_hover: Color, popup_row_h: i32,
    marks: Marks, selected_fill: Color, selected_edge: Color,
    tab_edge: Color, tab_hover_fill: Color, tab_raise: i32, tab_sep_h: i32, tab_inset: i32)
Style.controls  = Controls
```

The host reads these and holds no value of its own. The marks are masks (the one-colour icons Eidovra draws through its icon
pipeline), tinted by the state's text colour; the host draws no chevron or check geometry itself. The selected-control look
(accent fill and accent outline of the active tool) is `Controls.selected_fill` and `selected_edge`, drawn by a selected, enabled
`FaceButton`; the proposal had reused `Style.widgets[open]`, but that is the popup-owner look and cannot be the accent. A program
draws the symmetry control "on" outline as a `Border` over the dropdown.

## 10. Accessibility and focus

New roles in the accessibility tree (egui's `WidgetType`): `ComboBox` (value = the selected option text, expanded state),
`CheckBox` (checked), `SpinButton`/`DragValue` (value, min, max), `Slider` (value, min, max), `Tab` (selected), `Image`
(label), `ListItem` (selected) for `Region`, a labelled `Group`. All are focusable except `Image` and `Group`; Tab order is the
order of the tree. A disabled control keeps its tooltip.

## 11. Migration and determinism

- The absolute `Node` forms (with `Rect`) exist for each element so a program can migrate one panel at a time, as
  `Absolute` allows (app-runtime.md section 11); they are removed with `Absolute`.
- Existing nodes and events keep their meaning and index; the new `El` constructors, `Pic`, `Trail`, `Face`, `ChoiceItem`, `Marks`,
  `Controls`, `Box.radius`, `Font.Strong` and the two events are appended. `Style` gains `controls` at its end. Codegen's
  `Codegen.App.commandProblems`/event checks and the trace format 3 header (`sourceSha256`) change with the host source, so old
  traces are re-recorded, which format 3 already requires.
- Determinism: popup state, spin drafts and slider drags are host state changed only by recorded input; measurement is the
  integer one of app-runtime.md 4.4; nothing reads a clock except the existing tooltip delay.
- Tests (host, headless, no GPU): one per element for event, keyboard, disabled, out-of-range refusal, measurement and the
  findings of section 7; the view dump of a fixed frame as a golden.

## 12. One-way choices for the owner

**Decided 2026-12-13 (owner): Q1 to Q12 and Q14 as recommended (including `Font.Strong` with a bold face pinned into the host fonts, from the official source, its hash checked against the publisher's and recorded, and `sourceSha256` re-pinned); Q13 option (b), the OS title bar with `WindowSetTitle` carrying the document and the info row drawn as the first row inside the window (ADR-0984 amended); Q15 radii of 4 points for controls and 6 for panels, INV-DS-003 and the AC-DS criteria updated.  Recorded in Eidovra's ADR-1643.  The table below keeps the question and the recommendation.**

Each changes a public interface of `std.ui`/`std.app` or the view-dump format. Recommendation first.

| # | Choice | Options | Recommendation |
|---|---|---|---|
| Q1 | how icon+label controls are modelled | (a) one `Face(pic, text, trail)` shared by `FaceButton`, `Dropdown`, `Tab`, `Option`; (b) a node per combination (`IconLabelButton`, `IconDropdown`, `IconLabelTab`, ...); (c) widen `Button` with an optional picture | (a): one measurement, one look rule, fewer nodes; (b) multiplies nodes; (c) breaks `Button` |
| Q2 | icon identity | (a) `Pic` carries the icon name, dumped but never used for drawing; (b) no name, the check compares glyph cells; (c) the `Label` doubles as the identity | (a): the semantic check can say which icon, the name costs one string; (b) is unreadable in a failure, (c) mixes accessibility text with identity |
| Q3 | dropdown popup | (a) host-drawn popup, host state, `Choice(id, index)` event; (b) the program draws the option list in a `Stack` overlay and tracks open/closed itself | (a): focus, keyboard, dismissal, clamping solved once, replay-safe like `Overflow`'s "more"; (b) repeats that logic in every app |
| Q4 | spin field | (a) new `Spin` node, `Number` unchanged; (b) a `style` flag on `Number`; (c) host draws arrows on every `Number` | (a): no change to `Number`'s shape or its callers; (b) widens an existing node |
| Q5 | slider events | (a) reuse `NumberChanged`/`NumberCommitted`; (b) new `Slid(id, value)` event | (a): same meaning (changing, final) as `Number`; programs treat both alike |
| Q6 | checkbox | (a) new `Checkbox` and `Toggled(id, on)`; (b) `Button.selected` drawn as a box | (a): a different role for assistive technology and a different look; (b) cannot be a checkbox to a screen reader |
| Q7 | tabs | (a) new `Tab` node with style tokens and joined underline; (b) compose from `Box`, `Text` and `Button` in the program | (a): the join and baseline rule is one host rule with tokens; (b) every app reinvents it |
| Q8 | selectable rows and semantic groups | (a) `Region(id, ...)` plus `Group(Label, El)`; (b) `Region` only, groups from `Row` labels; (c) neither, hidden buttons over rows | (a): `Group` is what makes the semantic check say "in the options group"; (c) hides controls |
| Q9 | corner radius | (a) `Box.radius: u8`; (b) a `radius` on the `Fill`/`Border` leaves only | (a): one place, matches `WidgetVisuals.corner_radius` |
| Q10 | a bold weight | (a) `Font.Strong` (needs a bold face pinned in the fonts); (b) no bold: a selected name is drawn in the accent or primary colour instead | (a): the reference uses bold; the pin change is one font file and a `sourceSha256` re-pin; (b) if the owner does not want a second font weight |
| Q11 | chevron, check and spin arrows | (a) masks in `Style.controls.marks`, drawn by the program's icon pipeline; (b) vector shapes the host draws | (a): the host holds no art, every icon comes from one set; (b) two sources of art |
| Q12 | thumbnail | (a) new `Image` node over a surface, no events; (b) a `Surface` with an `interactive: false` field | (a): a picture is not a pointer target and has no id; (b) overloads `Surface`'s state |
| Q13 | title bar | (a) application-drawn window chrome (decorations off, drag region, window buttons; new commands and nodes); (b) keep the operating system's title bar (ADR-0984) and draw the reference's first row (icon, name, document indicator) as the app's own top row below it, plus `WindowSetTitle` for the OS bar; (c) the OS title only | (b): meets the inventory (it lists no window buttons), needs nothing new in Noema beyond the elements above, and keeps native snapping and accessibility; (a) is additive later and is a separate, larger interface |
| Q14 | view dump fields | (a) append `ICON` and `GROUP-PATH` as tab-separated trailing fields, new kinds; (b) a second, JSON dump (`--view-dump-json`) | (a): one dump, existing readers unchanged; (b) if you prefer a structured format for tools, at the cost of two formats |
| Q15 | the Eidovra design-token radii (an Eidovra spec rule, INV-DS-003: radii are 0 or 2) | (a) allow 4 (controls) and 6 (panels, the selected row); (b) keep 0 and 2 and accept less rounded corners than the reference | (a): the reference corners are about 4 to 6 points; INV-DS-003 and AC-DS-* change with it |

Q1 to Q12 and Q14 are Noema interface choices; Q13 spans Noema and Eidovra; Q15 is Eidovra only and is listed here so one
answer covers the look.

## 13. Order of work, by dependency

1. The owner's answers.
2. On top of WG-6874's `El` and host layout: `Pic`, `Face`, `Box.radius`, `Font.Strong`, the style tokens and marks, then the
   elements in the order `FaceButton`, `Tab`, `Region`/`Group`, `Dropdown`, `Checkbox`, `Spin`, `Slider`, `Image`; each with its
   host test and its dump fields.
3. The text findings for the new elements (section 7) join WG-6874's `text-overflow` report.
4. Eidovra consumes them (WG-6898 steps 3 and 4).

## 13. As implemented in the absolute form (WG-6898)

- The nodes are `Node` constructors 15 to 24 (`Panel`, `FaceButton`, `Dropdown`, `Checkbox`, `Spin`, `Slider`, `Image`, `Tab`, `Region`, `Group`), the events are `Toggled` and `Choice`, and `Option` is named `ChoiceItem` (a type named `Option` would clash with the standard library's). `Font.Strong` is drawn with Ubuntu Bold, pinned in `runtime/noema-host-egui/fonts` (`FONTS.md` records its source and hashes).
- `Controls` gains `selected_fill` and `selected_edge`, which a selected, enabled `FaceButton` draws (the active tool); section 9's reuse of `Style.widgets[open]` could not give an accent.
- The nodes are `Node` constructors 16 to 25 since the merge with `wg-6874`, `Surface` being 15; the events `Toggled` and `Choice` follow `Fault` and `SurfacePointer`. `Image` is `Image(id, Rect, Label, surface: u32, backdrop: Backdrop, tip, help)`: it shows the retained surface whole, always fitted (section 4.6's `fit` is not in the absolute form; a thumbnail is always fitted), and `id` is only its accessibility key. It carried its own pixels before the merge.
- `Tab` is a click target; Left and Right between the tabs of a strip belong to the `El` strip of WG-6874 and are not in the absolute form.
- `Region` draws its children and sends `Click(id)`; the selected row look is the program's own `Panel` child.
- The host text-overflow report (`layoutcheck` kind `text-overflow`) covers `FaceButton`, `Dropdown`, `Tab`, `Checkbox`, `Button`, `Spin` and `Text` against their boxes with the measurer the host draws with; `expect layout` runs it.
- The host line-outside report (`layoutcheck` kind `line-outside`, WG-6995) refuses a line or stroke that reaches outside what it
  belongs to: a `Line` (its endpoints grown by half its width), a `Border` (its rectangle) and a one-point-thick `Fill` must lie
  inside the innermost `Group`, `Region` or `Clip` around them, or, with none, inside the surface they are drawn on (the smallest
  earlier `Fill` or `Panel` at their level, not itself a line, that holds their first point), or the window.  A separator
  is a line of the bar it separates; one placed by its own coordinates can cross into a neighbour, and this names it.
- The view dump line is `KIND ID X Y W H FLAGS TEXT`, a tab, the icon name (`-` for none), a tab, and the enclosing `Group`/`Region` labels joined by `/` (`-` for none); `tools/semantic_check.py` of Eidovra reads it.
- Checked against the built `noema-lang std` output: every constructor of section 4 to 8 has the arity and field types written here, with the absolute rectangle added (before the merge with `wg-6874`, `Image` carrying its pixels; since, a surface id, above); `Controls`, `Face`, `Pic`, `Trail`, `ChoiceItem`, `Marks` and the events `Toggled` and `Choice` match as well.
