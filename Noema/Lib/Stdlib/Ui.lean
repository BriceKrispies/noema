import Noema.Lib.Stdlib.Build
/-!
# The application and frame types of the standard library (WG-6710)

An application is three definitions: `init` (its first state), `step` (state, time and a `std.app.Event` to the next
state and the `std.app.Command`s for the host) and `view` (state, width `i32` and height `i32` of the drawing area in logical points, to a `std.ui.Frame`).  A host draws the frame and
reports input as events; it knows these types and nothing about the application.  The frame is retained and fully
positioned: the program computes every rectangle, colour and text, so two hosts draw the same picture and a host
holds no layout or colour of its own.

Lengths are logical points (`i32` rectangles; `f64` for stroke widths, font sizes and spacing, which a host converts
to its own float once).  Colours are 8-bit sRGB with straight alpha.  A canvas pixel is a packed `0xAABBGGRR` word.

| Type | Constructors |
|---|---|
| `std.ui.Color` | `Mk(r: u8, g: u8, b: u8, a: u8)` |
| `std.ui.Rect` | `Mk(x: i32, y: i32, w: i32, h: i32)`, the top-left corner and the size |
| `std.ui.Font` | `Proportional \| Monospace \| Strong` |
| `std.ui.Align` | `Start \| Center \| End` |
| `std.ui.Label` | `Mk(first: u8, rest: str)`: an accessibility label, not empty by construction |
| `std.ui.Text` | `Mk(text: str, size: f64, font: Font, color: Color)` |
| `std.ui.Name` | `Mk(text: str)`: a node's name, built only from a string literal (`std.ui.name("save")`), lower-case ASCII kebab of 1 to 48 characters |
| `std.ui.Key` | `NoKey \| KeyNum(u64) \| KeyText(str)`: which item of a list a node is |
| `std.ui.Role` | `Auto \| Toggle \| Radio`: how a button behaves where its constructor does not say |
| `std.ui.At` | `Mk(name: Name, key: Key, role: Role, id: u32)`: a node's address segment and its routing id (`id` is what events carry) |
| `std.ui.Extent` | `Whole \| Window(first: u32, total: u32)`: which items of a list the frame holds |
| `std.ui.Scope` | `Panel \| List(Extent) \| Row \| Dialog \| Popup \| Toolbar \| GroupScope` |
| `std.ui.MenuItem` | `Entry(at: At, label: Label, shortcut: str, enabled: bool, checked: bool, tip: str, help: str) \| Separator \| Sub(name: Name, label: Label, items: array(MenuItem), tip: str, help: str)` |
| `std.ui.Menu` | `Mk(name: Name, title: Label, items: array(MenuItem), tip: str, help: str)` |
| `std.ui.Node` | `Fill(Rect, Color) \| Border(Rect, width: f64, Color) \| Line(x0: i32, y0: i32, x1: i32, y1: i32, width: f64, Color) \| Text(Rect, Text, h: Align, v: Align) \| Button(at: At, Rect, Label, Text, enabled: bool, selected: bool, tip: str, help: str) \| Field(at: At, Rect, Label, value: str, tip: str, help: str) \| Number(at: At, Rect, Label, value: i64, min: i64, max: i64, tip: str, help: str) \| Canvas(at: At, Rect, Label, w: u32, h: u32, pixels: array(u32), revision: u64, damage: Rect, tip: str, help: str) \| Clip(Rect, array(Node)) \| MenuBar(Rect, array(Menu)) \| Icon(Rect, Mask, Color) \| IconButton(at: At, Rect, Label, Mask, enabled: bool, selected: bool, tip: str, help: str) \| GlyphIcon(Rect, Glyph, state: u8) \| GlyphButton(at: At, Rect, Label, Glyph, enabled: bool, selected: bool, tip: str, help: str) \| Hint(Rect, Label, tip: str, help: str) \| Surface(at: At, Rect, Label, view: SurfaceView, overlay: array(Mark), tip: str, help: str) \| Panel(Rect, fill: Color, edge: Color, edge_width: f64, radius: u8) \| FaceButton(at: At, Rect, Label, Face, enabled: bool, selected: bool, tip: str, help: str) \| Dropdown(at: At, Rect, Label, Face, options: array(ChoiceItem), selected: u32, enabled: bool, tip: str, help: str) \| Checkbox(at: At, Rect, Label, checked: bool, Text, enabled: bool, tip: str, help: str) \| Spin(at: At, Rect, Label, value: i64, min: i64, max: i64, step: i64, enabled: bool, tip: str, help: str) \| Slider(at: At, Rect, Label, value: i64, min: i64, max: i64, step: i64, enabled: bool, tip: str, help: str) \| Image(at: At, Rect, Label, surface: u32, backdrop: Backdrop, tip: str, help: str) \| Tab(at: At, Rect, Label, Face, selected: bool, enabled: bool, tip: str, help: str) \| Region(at: At, Rect, Label, selected: bool, enabled: bool, tip: str, help: str, array(Node)) \| Group(Rect, Label, array(Node)) \| Scoped(Rect, at: At, kind: Scope, Label, array(Node)) \| NamedText(Rect, at: At, Text, h: Align, v: Align) \| TabStrip(at: At, Rect, label: Label, tabs: array(TabItem), selected: u32)` |
| `std.ui.FitSnap` | `FitExact \| FitSteps`: how a fitted scale is rounded: `FitExact` is the floor in thousandths; `FitSteps` is the largest whole number not above the fit when the fit is 1 or more, else the largest of 1/2, 1/4, 1/8, 1/16 not above it (1/16 when the fit is smaller) |
| `std.ui.Zoom` | `ZoomFit(snap: FitSnap, margin: u32) \| ZoomScale(milli: u32)`: the points one surface pixel covers, in thousandths, or the scale at which the surface fits the node less `margin` points free on each side, snapped by `snap` |
| `std.ui.Mark` | `MarkLine(x0, y0, x1, y1: i64, width: f64, Color) \| MarkRect(x, y, w, h: i64, width: f64, Color) \| MarkCells(x, y: i32, w, h: u32, bits: array(u8), Color)`: an overlay in surface coordinates (thousandths of a pixel for `MarkLine` and `MarkRect`, whole pixels for `MarkCells`, whose `bits` are `w * h` bytes `0` or `1`) |
| `std.ui.Cursor` | `NoCursor \| OutlineCursor(Mask, dx: i32, dy: i32) \| CrossCursor`: what the host draws at the pointer over a surface (`OutlineCursor`: the mask's set cells in surface pixels, its top left at the pointer's pixel plus `dx, dy`) |
| `std.ui.Backdrop` | `NoBackdrop \| Checker(a: Color, b: Color, cell: u32)`: what is drawn under the surface: nothing, or a checkerboard of `cell`-point squares, `a` at the surface's top left |
| `std.ui.SurfaceView` | `Mk(surface: u32, zoom: Zoom, cx: i64, cy: i64, layers: array(u32), backdrop: Backdrop, hover: bool, cursor: Cursor)`: `cx, cy` the surface point (thousandths of a pixel) at the centre of the node; `layers` other surfaces drawn over it |
| `std.ui.Pic` | `NoPic \| PicGlyph(name: str, Glyph) \| PicMask(name: str, Mask)`: the picture of a face; the name (`ui:icon.layer.visible`) is for the view dump and the checks, never for drawing |
| `std.ui.Trail` | `NoTrail \| Chevron` |
| `std.ui.Face` | `Mk(pic: Pic, text: Text, show_text: bool, trail: Trail)`: what a button, tab, dropdown or option shows; `show_text` false is an icon-only face |
| `std.ui.ChoiceItem` | `Mk(label: Label, face: Face, enabled: bool)`: one row of a dropdown's list |
| `std.ui.TabItem` | `Mk(at: At, label: Label, face: Face, enabled: bool, tip: str, help: str)`: one tab of a `TabStrip` |
| `std.ui.Marks` | `Mk(chevron: Mask, check: Mask, spin_up: Mask, spin_down: Mask)`: the marks the host draws on a dropdown, checkbox and spin field, in the colour of the state |
| `std.ui.Controls` | `Mk(pad_x, icon_gap, text_gap, check_size: i32, check_radius: u8, check_on, check_off_edge, check_mark: Color, slider_track_h: i32, slider_track, slider_fill: Color, slider_thumb_r: i32, slider_thumb, tab_fill, tab_text, tab_active_fill, tab_active_text, tab_accent: Color, tab_accent_w: i32, tab_radius: u8, popup_fill, popup_edge: Color, popup_edge_width: f64, popup_radius: u8, popup_hover: Color, popup_row_h: i32, marks: Marks, selected_fill, selected_edge, tab_edge, tab_hover_fill: Color, tab_raise, tab_sep_h, tab_inset: i32)`: the look tokens of the nodes below |
| `std.ui.Mask` | `Mk(w: u32, h: u32, bits: array(u8))`: `w * h` bytes, row-major from the top left, each `0` (clear) or `1` (set); a host refuses any other byte and any other length |
| `std.ui.Glyph` | `Mk(w: u32, h: u32, cells: array(u8))`: a palette-indexed colour icon, `w * h` bytes, row-major from the top left; cell `0` is transparent, cell `k` (1 or more) is slot `k` of the icon palette (`palette[k - 1]`); a host refuses a length other than `w * h` and a cell larger than the number of slots |
| `std.ui.IconPalette` | `Mk(rest: array(Color), hover: array(Color), pressed: array(Color), disabled: array(Color))`: the colour of each slot (slot `k` is element `k - 1`) in each button state; the four arrays have the same length, which is the number of slots (the type fixes none) |
| `std.ui.Pressed` | `Mk(fill: Color, edge_dark: Color, edge_light: Color, edge_width: f64, offset: i32)`: the look of a `Button` or `IconButton` while the primary pointer button is held on it |
| `std.ui.WidgetVisuals` | `Mk(bg_fill, weak_bg_fill: Color, bg_stroke_width: f64, bg_stroke: Color, corner_radius: u8, fg_stroke_width: f64, fg_stroke: Color, expansion: f64)` |
| `std.ui.TextStyle` | `Mk(name: str, size: f64, font: Font)`; the names `Small`, `Body`, `Monospace`, `Button` and `Heading` are the host's built-in styles, any other name is a named style |
| `std.ui.Tooltips` | `Mk(enabled: bool, delay_ms: u32, expand_on_focus: bool, expand_key: str, tip_max_width: u32, help_max_width: u32, help_max_height: u32)` |
| `std.ui.Style` | `Mk(dark_mode: bool, panel_fill, window_fill: Color, window_stroke_width: f64, window_stroke, faint_bg, extreme_bg, text_edit_bg, warn_fg, error_fg, hyperlink, weak_text, selection_bg: Color, selection_stroke_width: f64, selection_stroke: Color, widgets: array(WidgetVisuals), item_spacing_x, item_spacing_y, button_padding_x, button_padding_y, menu_margin, window_margin, interact_size_x, interact_size_y, icon_width, icon_spacing, scroll_bar_width: f64, text_styles: array(TextStyle), animation_time: f64, pressed: Pressed, icons: IconPalette, tooltips: Tooltips, controls: Controls)`; `widgets` holds the five states `noninteractive`, `inactive`, `hovered`, `active`, `open` in that order |
| `std.ui.Frame` | `Mk(style: Style, background: Color, nodes: array(Node), title: str, bindings: array(std.app.Binding))`; nodes are drawn in order, later over earlier |
| `std.app.Binding` | `Mk(chord: str, scope: str, description: str)`: a key binding the program declares (`Ctrl+Z`, `F2`), the selector of the node it applies to (`""` for the whole window) and what it does; the program still receives `Key` events |
| `std.app.Event` | `Click(id: u32, info: ClickInfo)` (how it was clicked, WG-6874 C15: `ClickInfo(button: MouseButton, count: u8, mods: Mods, source: ClickSource, key: Key)`, `key` the key of the clicked node (WG-6968), `MouseButton = Primary \| Secondary \| Middle \| Back \| Forward`, `count` 1 for a single click and 2 for the second click of a double click, `Mods(shift, alt, primary, platform: bool)` where `primary` is Ctrl on Windows and Linux and Command on macOS and `platform` the other, `ClickSource = Mouse \| Pen \| Touch \| Keyboard \| Assistive`, `Keyboard` being Enter or Space on a focused control, count 1, `Assistive` an assistive technology's activation; the other events' `mods: u8` are bit 0 Shift, 1 Ctrl, 2 Alt, 3 Command) `\| NumberChanged(u32, i64) \| TextChanged(u32, str) \| MenuPick(u32) \| CanvasPointer(id: u32, x: u32, y: u32, down: bool, mods: u8) \| Tick \| StoreDone(u64)`, the host answers below, then `Started(entropy: u64)`, then `FieldCommitted(id: u32, text: str) \| NumberCommitted(id: u32, value: i64)`, then `Wheel(x: i32, y: i32, w: i32, h: i32, dx: i32, dy: i32, unit: u8, mods: u8) \| Key(key: str, pressed: bool, repeat: bool, mods: u8)`, then `Fault(phase: u8, job: u64, def: str, message: str)`, then `SurfacePointer(id: u32, x: i64, y: i64, phase: u8, buttons: u8, mods: u8, scale: u32)`, then `Toggled(id: u32, on: bool) \| Choice(id: u32, index: u32)` |
| `std.app.Command` | `WindowSetTitle(str) \| ClipboardWrite(str) \| LogWrite(str) \| StorageWrite(str, str) \| StoreAppend(u64, str) \| TimerWakeAt(u64) \| TimerCancel \| WindowClose`, the trusted runtime's declared operations in their order (`Codegen.App.commandProblems` checks it) |

The elements of a tool UI (WG-6898, `docs/design/ui-elements.md`, owner decisions of 2026-12-13).  Each is an absolute node with
a `Rect` here; the content tree of `docs/design/app-runtime.md` gives them as `El` leaves without it.  A `Face` is what a button,
tab, dropdown or option shows: a picture (`Pic`, with its icon name), a text drawn on one line and an optional chevron.
`FaceButton` is a `Button` with a face (event `Click(id)`); `Tab` is a `FaceButton` drawn as a tab (the style's `controls.tab_*`:
a selected tab has the active fill, an accent bar of `tab_accent_w` points along its top edge and a 1-point `tab_edge` on its top and sides; see `TabStrip`); `Dropdown` shows `face`
closed and, when clicked or opened by Enter, Space or Alt+Down, a popup of `options` below it (above when there is no room), the
choice of which sends `Choice(id, index)` (Escape or a click elsewhere sends nothing); its open state is the host's and changes
only by recorded input; `selected` at or past the number of options, and no options, are refused as `refused:ui.dropdown`.
`Checkbox` draws a box of `controls.check_size` and the text, sends `Toggled(id, on)` with the value it would have, and is drawn
from `checked` alone.  `Spin` is a one-line number field with up and down arrows (`controls.marks`) that step by `step` on
click, Up, Down and the wheel; it reports `NumberChanged` and `NumberCommitted` as `Number` does.  `Slider` is a track filled
to `value`, with a round thumb, reporting the same two events (`NumberCommitted` on release).  `Image` shows the host surface
`surface` (below) whole, fitted into its rectangle and centred, nearest neighbour, over its `backdrop`; no event comes of it.
Its pixels are written by the surface commands, never carried by the view (WG-6874, `docs/design/app-runtime.md` 6: a
thumbnail is patched when it changes, so a view that shows it costs nothing for its pixels).  `Region` is a clickable area: a press and release that no control inside took
sends `Click(id)`; `Group` names a region and draws and sends nothing; both draw their children.  `Panel` is a filled, bordered
rectangle with rounded corners (`radius` points).  Font `Strong` is the bold weight of the proportional family.  A face text
that does not fit its rectangle on one line is a `text-overflow` finding by node and id (the host never wraps it).  The
elements appear in the view dump with their icon name and group.

`CellButton` is a `FaceButton` for a cell of a grid (the same fields, event `Click(id)`, address and view-dump line kind `cell_button`):
it is drawn with no frame.  At rest it paints its face and nothing else; hovered it fills its whole rectangle with
`Style.widgets[hovered].weak_bg_fill`; held, or `selected`, with `Style.widgets[active].weak_bg_fill` (a hovered `selected` cell keeps
that fill); disabled, no fill in any state and the face dimmed.  No stroke, radius, expansion, bevel or content offset: the fill
reaches every pixel of the rectangle and none outside it.  Keyboard focus draws a 1-point ring in the `Style.widgets[active]`
text colour, inset 2 points inside the rectangle (docs/design/ui-cell-button.md).  `Style` is unchanged.

The three host operations at the end of `std.app.Command`, each performed only under its granted authority (default deny):

| Constructor | Authority | Fields | Answer |
|---|---|---|---|
| `OpenUrl(url)` | `app.open_url` | the URL; only `https:` unless the grant names more schemes | no success event; `HostRefused(0, reason)` when refused |
| `PickFile(id, title)` | `app.pick_file` | a request id and the filter / title text for the dialog | `FilePicked(id, path)`, `FilePickCancelled(id)` or `HostRefused(id, reason)` |
| `WriteFile(id, path, contents)` | `app.write_file` | a request id, the path and the contents as text; the path must lie in a directory the grant names (no `..`, no escape through a symbolic link) | `FileWritten(id)` or `HostRefused(id, reason)` |

`reason` is a code `<operation>.<cause>`: `open_url.authority-not-granted`, `open_url.scheme-not-allowed`,
`write_file.path-outside-grant`, `write_file.io-error`, `pick_file.no-dialog-backend` (a host without a file dialog) and so on.

`Started(entropy)` is the first event of every run, delivered exactly once before any other event and before the first
frame: 64 bits the host draws from the operating system (a run's identity, such as a writer id, comes from it; the
program reads no other randomness).  A trace records it as its first input, so a replay delivers the same value, and a
replay of a trace that does not start with it is refused.

An `Icon` draws the set pixels of its mask in its colour, scaled to its rectangle with no smoothing (the rectangle is
meant to be an integer multiple of the mask).  An `IconButton` is a `Button` whose content is the mask, tinted with the
text colour of the widget state it is drawn in.  While the primary pointer button is held on an enabled `Button` or
`IconButton`, the host draws `Style.pressed` in place of its own visuals: the rectangle in `fill`, an inset edge
`edge_width` points wide (top and left `edge_dark`, including the top-right and bottom-left corners; bottom and right
`edge_light`), and the content moved `offset` points right and down; on release the button is drawn at rest again.
Owner decisions A1 and B1 of `docs/design/std-ui-icon-pressed.md` (2026-12-12).

The minimum control size (WG-6861) is the style metric `Style.interact_size_x` by `interact_size_y`, which the program reads when
it lays out a frame.  A `Button`, a `Number` and a `Field` whose rectangle is smaller than it is a defect of the program: the host
draws the node in exactly its own rectangle (it never grows a node, so a neighbour is never overlapped by a control the program
did not place there) and reports the node by kind, id and label as undersized (stderr once, and `Layout.undersized` of the
host).  An `IconButton`, a `GlyphButton` and a `Canvas` are exactly their rectangle and have no minimum.  The same finding, and
the findings of two nodes that take space sharing area and of a control outside its `Clip` or the window, are what the input
script's `expect layout` checks over a whole frame; it names every node and stops the script, whatever the application.

A `Glyph` is the colour form of an icon (WG-6830).  The mask form stays as it is: a mask is the one-slot case of a glyph whose
only slot takes the tint of the widget state, so `Icon` and `IconButton` are not migrated and keep rendering as before.  A
`GlyphIcon` and a `GlyphButton` draw every non-zero cell in the colour the style's `icons` palette gives its slot in the
button state; the host draws each cell as one solid block scaled to the rectangle, with no smoothing, so the pixels are exact.
The theme is the style: a program ships one `IconPalette` per theme in the `Style` it builds.  `GlyphIcon` names its state
(`0` rest, `1` hover, `2` pressed, `3` disabled; any other value is refused as `refused:ui.glyph`).  A `GlyphButton` is in the
state the host knows: disabled when not enabled, else pressed while the primary pointer button is held on it or when `selected`,
else hover while the pointer is over it, else rest.  A malformed glyph, an unequal palette or a cell outside the palette is
refused as `refused:ui.glyph`.

`FieldCommitted` and `NumberCommitted` (WG-6831) report the final text or value of a `Field` or `Number` when the host sees
it committed: the field loses focus by Enter, by Tab or by a click elsewhere, and Escape was not what ended the edit.  They
come after the `TextChanged` or `NumberChanged` of the same frame, so a program that keeps a draft takes the value from
`...Changed` and applies it on the commit, and restores its stored value when focus is lost without one.  A trace records
the input (keys, pointer), not the event, so a replay produces the commit again.

`CanvasPointer` carries `mods`, the modifier bits held (shift 1, ctrl 2, alt 4, logo 8).  `Wheel` and `Key` (WG-6866,
`docs/design/app-wheel-key-events.md`) report the mouse wheel and the keyboard: `Wheel(x, y, w, h, dx, dy, unit, mods)` is one
wheel delta at the pointer position `x, y` (points, floor) in a drawing area of `w` by `h` points (the size `view` is
called with), `dx, dy` in thousandths of `unit` (`0` points, `1` lines, `2`
pages), positive `dy` up; `Key(key, pressed, repeat, mods)` is one press, repeat or release of the key `Key::name()` names in
egui, not reported while a `Field` or `Number` has keyboard focus.  The clipboard shortcuts arrive as `Key("C" | "X" | "V",
true, false, command)`.

`Fault(phase, job, def, message)` (WG-6874, `docs/design/app-runtime.md` 7.3) tells the program that its own code
failed and was contained: `phase` `0` a step (the state stayed as it was before the event and none of the step's
commands ran), `1` a view (the last frame stays on screen), `2` a job's `done`, `3` a command; `job` is the id of the job
for phase `2`, else `0`; `def` is the definition that failed and `message` the failure.  It is queued for the next
advance.  A fault while the program handles a `Fault` event is recorded and not reported again, so a handler that fails
cannot loop.

`std.ui.lazy(f, a)` (WG-6874) is `f(a)`; the Rust target keeps its results, so a view that wraps a subtree in
`lazy(view_of_panel, panel_model)` recomputes the subtree only when the model is not *same* as at an earlier call
there (equal scalars bit for bit, shared values the same pointer or equal part by part).  `f` is a definition, given
with any leading arguments (`lazy(view.panel(Theme), Model)`); the leading arguments are part of the key.

Surfaces (WG-6874, `docs/design/app-runtime.md` section 6).  A surface is an RGBA image the host keeps (pixels packed
`0xAABBGGRR` as for `Canvas`), identified by a `u32` and written only by the commands `SurfaceAlloc(id, w, h, fill)`
(create or replace it, every pixel `fill`), `SurfacePatch(id, x, y, w, h, pixels)` (replace the rectangle; `w * h`
pixels, row major), `SurfaceFill(id, x, y, w, h, color)` and `SurfaceFree(id)`, under the authority `ui.surface`.  A
rectangle outside the surface, a wrong pixel count, an unknown id or a size of `0` is refused and answered with
`HostRefused(id, "surface.<op>.<reason>")`.  So no pixel passes through `view`: the program patches what changed, the host
uploads only the patched tiles (256 by 256 pixels), and the node `Surface(id, Rect, Label, view, overlay, tip, help)` shows
the surface `view.surface` in its rectangle at `view.zoom` with the surface point `view.cx, view.cy` at the node's centre,
then `view.layers` over it, then the `overlay` marks, then the cursor.  A press on a `Surface`, every pointer sample while
it is held, and the release arrive as `SurfacePointer(id, x, y, phase, buttons, mods, scale)`: `x, y` in thousandths of a
surface pixel (floor), `phase` `0` press, `1` move while pressed, `2` release, `3` hover (only with `view.hover`),
`buttons` primary 1, secondary 2, middle 4, `scale` the zoom in use in thousandths (so a program that shows `ZoomFit` (the snapped scale) can
zoom from it).

A `Canvas` carries a `revision` and a `damage` rectangle so that a host re-uploads only what changed (WG-6837, owner
decision Q5 of WG-6834, 2026-12-12).  `revision` `0` means unversioned: the host compares the pixels with what it holds for
the canvas `id` and uploads them all when they differ.  A revision other than `0` is the program's promise that every
`Canvas` it draws with this `id` and this revision has the same `w`, `h` and `pixels`, so the host uploads nothing and
compares nothing while the revision stays the same.  `damage` is a rectangle in canvas pixels (`x`, `y` from the top left,
`w`, `h`), and the promise that every pixel outside it equals the pixel of revision `revision - 1` of the same `id`; an
empty rectangle (`w` or `h` `0`) says nothing changed.  A host that holds revision `revision - 1` (not `0`) of the canvas at the
same size uploads only the damaged pixels; in every other case (no texture yet, another size, a revision skipped or older) it
uploads the whole canvas.  So a program that recomposes only part of an image names that part, and one that cannot say
uses a new revision with the whole canvas as its damage.  A damage rectangle that does not lie inside the canvas (a negative
component, or its right edge past the canvas width or its bottom edge past the canvas height) is refused as
`refused:ui.canvas`.

Tooltips and the explainer (WG-6857, owner decision of 2026-12-13; `docs/design/std-ui-tooltips.md`).  Every interactive
node (`Button`, `IconButton`, `GlyphButton`, `Field`, `Number`, `Canvas`, a menu title, a menu `Entry` and a `Sub`) carries a short
`tip` and a long `help`, both `""` when the program has nothing to say; `Hint(Rect, Label, tip, help)` gives the same to a
region that is not a control (a status-bar segment, a list row, a canvas overlay).  The host shows a tooltip for whatever the
pointer rests on (or, with `expand_on_focus`, the keyboard focus rests on) after `delay_ms` milliseconds: the `tip` text, or the
node's `Label` when the `tip` is empty, so nothing on screen is without one.  A `tip` may end with a tab and a shortcut, which the
host draws after the text in the style's `weak_text` colour.  While a tooltip target is hovered or focused the key named by
`expand_key` (an egui key name such as `F1`, with optional `Ctrl+`, `Shift+` and `Alt+` prefixes) expands the tooltip in place
into the explainer, at once and without waiting for the delay: the `tip` as a heading and the `help` below it, wrapped at
`help_max_width` points and cut at `help_max_height` points.  The key again, `Escape`, a press, any other key, or the pointer
leaving the target collapses it; `Escape` on a tooltip that is not expanded hides it.  A target with an empty `help` has no
explainer and the key does nothing.  `enabled` false shows no tooltip and ignores the key.  The tooltip is placed below the
target (6 points gap), above it when there is no room below, and clamped inside the window.  A disabled node still shows
its tooltip: the program puts the reason in the `tip`.  The state is the host's (pointer position, the input clock and the
keys of a trace), no event reports it, so a replay shows the same tooltips.

A `Button`, `IconButton`, `Field`, `Number` or `Canvas` reports its events with its `id`; `MenuPick` carries the `id` of the
`Entry` picked.  The size of the drawing area is not an event: `view` takes it as input.

Semantic addresses (WG-6968, `docs/design/ui-addressing.md`).  Every interactive node carries an `At`: a name, a key, a role
and the routing `id`.  A node's address is the address of its nearest addressed ancestor, `/`, and its own segment
`name[#key]` (`layers/layer#12/visibility`, `recent/file#'a.png'`); `Scoped` (a panel, list, row, dialog, popup, toolbar or
group that draws only its children), a `Region` and `NamedText` are addressed too, and every other node is transparent.  A
`Menu` and a `Sub` are addressed by their `name`; a dropdown's options are `<dropdown>/~option#<index>`, host names start with
`~`.  The view dump, intents, traces and the accessibility tree (`author_id`) name nodes by address and never by `id`; two
nodes may share an `id`, never an address.  The build refuses a name that is not a literal or not of the name grammar, an
empty name, two siblings of one array literal with one name and no key, and a node built once per element of a repeated
construction without a key (`address.*`, `Codegen.Address`); a frame with two nodes at one address is refused in a test host
(`refused:ui.address.duplicate`), and in a shipped build drawn with both nodes' addresses withheld and reported.
-/
namespace Noema.Stdlib

open Noema Noema.Regex.Dsl

private def ui (n : String) : Ty := .adt ("std.ui." ++ n) []
private def appT (n : String) : Ty := .adt ("std.app." ++ n) []
private def c (n : String) (fs : List Ty) : CtorDecl := ⟨n, fs⟩
private def rec (fs : List Ty) : TypeDecl := ⟨0, [c "Mk" fs]⟩
private def sum (cs : List CtorDecl) : TypeDecl := ⟨0, cs⟩

def uiTypes : List (TypeId × TypeDecl) :=
  let color := ui "Color"; let rect := ui "Rect"; let font := ui "Font"; let align := ui "Align"
  let label := ui "Label"; let text := ui "Text"
  let face := ui "Face"; let node := ui "Node"; let addr := ui "At"
  [ ("std.ui.Color", rec [.u8, .u8, .u8, .u8]),
    ("std.ui.Rect", rec [.i32, .i32, .i32, .i32]),
    ("std.ui.Font", sum [c "Proportional" [], c "Monospace" [], c "Strong" []]),
    ("std.ui.Align", sum [c "Start" [], c "Center" [], c "End" []]),
    ("std.ui.Label", rec [.u8, .str]),
    ("std.ui.Text", rec [.str, .f64, font, color]),
    ("std.ui.Name", rec [.str]),
    ("std.ui.Key", sum [c "NoKey" [], c "KeyNum" [.u64], c "KeyText" [.str]]),
    ("std.ui.Role", sum [c "Auto" [], c "Toggle" [], c "Radio" []]),
    ("std.ui.At", rec [ui "Name", ui "Key", ui "Role", .u32]),
    ("std.ui.Extent", sum [c "Whole" [], c "Window" [.u32, .u32]]),
    ("std.ui.Scope", sum [c "Panel" [], c "List" [ui "Extent"], c "Row" [], c "Dialog" [], c "Popup" [], c "Toolbar" [],
                          c "GroupScope" []]),
    ("std.ui.MenuItem", sum [c "Entry" [addr, label, .str, .bool, .bool, .str, .str], c "Separator" [],
                             c "Sub" [ui "Name", label, .array (ui "MenuItem"), .str, .str]]),
    ("std.ui.Menu", rec [ui "Name", label, .array (ui "MenuItem"), .str, .str]),
    ("std.ui.Mask", rec [.u32, .u32, .array .u8]),
    ("std.ui.Glyph", rec [.u32, .u32, .array .u8]),
    ("std.ui.IconPalette", rec [.array color, .array color, .array color, .array color]),
    ("std.ui.Pressed", rec [color, color, color, .f64, .i32]),
    ("std.ui.Pic", sum [c "NoPic" [], c "PicGlyph" [.str, ui "Glyph"], c "PicMask" [.str, ui "Mask"]]),
    ("std.ui.Trail", sum [c "NoTrail" [], c "Chevron" []]),
    ("std.ui.Face", rec [ui "Pic", text, .bool, ui "Trail"]),
    ("std.ui.ChoiceItem", rec [label, face, .bool]),
    ("std.ui.TabItem", rec [addr, label, face, .bool, .str, .str]),
    ("std.ui.Marks", rec [ui "Mask", ui "Mask", ui "Mask", ui "Mask"]),
    ("std.ui.Controls", rec
      ([.i32, .i32, .i32, .i32, .u8, color, color, color, .i32, color, color, .i32, color, color, color, color, color, color, .i32, .u8,
        color, color, .f64, .u8, color, .i32, ui "Marks", color, color, color, color, .i32, .i32, .i32])),
    ("std.ui.Node", sum
      [ c "Fill" [rect, color],
        c "Border" [rect, .f64, color],
        c "Line" [.i32, .i32, .i32, .i32, .f64, color],
        c "Text" [rect, text, align, align],
        c "Button" [addr, rect, label, text, .bool, .bool, .str, .str],
        c "Field" [addr, rect, label, .str, .str, .str],
        c "Number" [addr, rect, label, .i64, .i64, .i64, .str, .str],
        c "Canvas" [addr, rect, label, .u32, .u32, .array .u32, .u64, rect, .str, .str],
        c "Clip" [rect, .array (ui "Node")],
        c "MenuBar" [rect, .array (ui "Menu")],
        c "Icon" [rect, ui "Mask", color],
        c "IconButton" [addr, rect, label, ui "Mask", .bool, .bool, .str, .str],
        c "GlyphIcon" [rect, ui "Glyph", .u8],
        c "GlyphButton" [addr, rect, label, ui "Glyph", .bool, .bool, .str, .str],
        c "Hint" [rect, label, .str, .str],
        c "Surface" [addr, rect, label, ui "SurfaceView", .array (ui "Mark"), .str, .str],
        c "Panel" [rect, color, color, .f64, .u8],
        c "FaceButton" [addr, rect, label, face, .bool, .bool, .str, .str],
        c "Dropdown" [addr, rect, label, face, .array (ui "ChoiceItem"), .u32, .bool, .str, .str],
        c "Checkbox" [addr, rect, label, .bool, text, .bool, .str, .str],
        c "Spin" [addr, rect, label, .i64, .i64, .i64, .i64, .bool, .str, .str],
        c "Slider" [addr, rect, label, .i64, .i64, .i64, .i64, .bool, .str, .str],
        c "Image" [addr, rect, label, .u32, ui "Backdrop", .str, .str],
        c "Tab" [addr, rect, label, face, .bool, .bool, .str, .str],
        c "Region" [addr, rect, label, .bool, .bool, .str, .str, .array node],
        c "Group" [rect, label, .array node],
        c "Scoped" [rect, addr, ui "Scope", label, .array node],
        c "NamedText" [rect, addr, text, align, align],
        c "TabStrip" [addr, rect, label, .array (ui "TabItem"), .u32],
        c "CellButton" [addr, rect, label, face, .bool, .bool, .str, .str] ]),
    ("std.ui.FitSnap", sum [c "FitExact" [], c "FitSteps" []]),
    ("std.ui.Zoom", sum [c "ZoomFit" [ui "FitSnap", .u32], c "ZoomScale" [.u32]]),
    ("std.ui.Mark", sum
      [ c "MarkLine" [.i64, .i64, .i64, .i64, .f64, color], c "MarkRect" [.i64, .i64, .i64, .i64, .f64, color],
        c "MarkCells" [.i32, .i32, .u32, .u32, .array .u8, color] ]),
    ("std.ui.Cursor", sum [c "NoCursor" [], c "OutlineCursor" [ui "Mask", .i32, .i32], c "CrossCursor" []]),
    ("std.ui.Backdrop", sum [c "NoBackdrop" [], c "Checker" [color, color, .u32]]),
    ("std.ui.SurfaceView", rec [.u32, ui "Zoom", .i64, .i64, .array .u32, ui "Backdrop", .bool, ui "Cursor"]),
    ("std.ui.Tooltips", rec [.bool, .u32, .bool, .str, .u32, .u32, .u32]),
    ("std.ui.WidgetVisuals", rec [color, color, .f64, color, .u8, .f64, color, .f64]),
    ("std.ui.TextStyle", rec [.str, .f64, font]),
    ("std.ui.Style", rec
      ([.bool, color, color, .f64] ++ List.replicate 8 color ++ [color, .f64, color, .array (ui "WidgetVisuals")] ++
       List.replicate 11 .f64 ++ [.array (ui "TextStyle"), .f64, ui "Pressed", ui "IconPalette", ui "Tooltips", ui "Controls"])),
    ("std.ui.Frame", rec [ui "Style", color, .array (ui "Node"), .str, .array (appT "Binding")]),
    ("std.app.Binding", rec [.str, .str, .str]),
    ("std.app.MouseButton", sum [c "Primary" [], c "Secondary" [], c "Middle" [], c "Back" [], c "Forward" []]),
    ("std.app.ClickSource", sum [c "Mouse" [], c "Pen" [], c "Touch" [], c "Keyboard" [], c "Assistive" []]),
    ("std.app.Mods", rec [.bool, .bool, .bool, .bool]),
    ("std.app.ClickInfo", rec [appT "MouseButton", .u8, appT "Mods", appT "ClickSource", ui "Key"]),
    ("std.app.Event", sum
      [ c "Click" [.u32, appT "ClickInfo"], c "NumberChanged" [.u32, .i64], c "TextChanged" [.u32, .str], c "MenuPick" [.u32],
        c "CanvasPointer" [.u32, .u32, .u32, .bool, .u8], c "Tick" [], c "StoreDone" [.u64],
        c "FilePicked" [.u64, .str], c "FilePickCancelled" [.u64], c "FileWritten" [.u64], c "HostRefused" [.u64, .str],
        c "Started" [.u64], c "FieldCommitted" [.u32, .str], c "NumberCommitted" [.u32, .i64],
        c "Wheel" [.i32, .i32, .i32, .i32, .i32, .i32, .u8, .u8], c "Key" [.str, .bool, .bool, .u8],
        c "Fault" [.u8, .u64, .str, .str],
        c "SurfacePointer" [.u32, .i64, .i64, .u8, .u8, .u8, .u32],
        c "Toggled" [.u32, .bool], c "Choice" [.u32, .u32] ]),
    ("std.app.Command", sum
      [ c "WindowSetTitle" [.str], c "ClipboardWrite" [.str], c "LogWrite" [.str], c "StorageWrite" [.str, .str],
        c "StoreAppend" [.u64, .str], c "TimerWakeAt" [.u64], c "TimerCancel" [], c "WindowClose" [],
        c "OpenUrl" [.str], c "PickFile" [.u64, .str], c "WriteFile" [.u64, .str, .str],
        c "SurfaceAlloc" [.u32, .u32, .u32, .u32], c "SurfacePatch" [.u32, .u32, .u32, .u32, .u32, .array .u32],
        c "SurfaceFill" [.u32, .u32, .u32, .u32, .u32, .u32], c "SurfaceFree" [.u32] ]) ]

/-- `std.ui.lazy(f, a)` is `f(a)` (WG-6874, `docs/design/app-runtime.md` section 5.1).  The Rust target keeps the
results of its calls: a call at the same place whose function is the same definition with *same* leading arguments,
and whose argument is *same*, returns the kept result.  Every other target, the reference machine and the build-time
checks read it as the definition it is. -/
def lazyDef : DefDecl := gdef 2 [.arrow (tv 0) [] (tv 1), tv 0] (tv 1) (a2 fun f a => appB f a)

/-- `std.ui.name(s)` is `std.ui.Name.Mk(s)` (WG-6968): accepted by the build only with a string literal argument
(`address.name-literal`), so the names of an application are readable from its source. -/
def nameDef : DefDecl := gdef 0 [.str] (.adt "std.ui.Name" []) (a1 fun s => conT "std.ui.Name" [] 0 [s])

def uiObjects : Objs :=
  uiTypes.map (fun (n, d) => (n, SemObject.type d)) ++ defs [("std.ui.lazy", lazyDef), ("std.ui.name", nameDef)]

end Noema.Stdlib
