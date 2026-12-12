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
| `std.ui.Font` | `Proportional \| Monospace` |
| `std.ui.Align` | `Start \| Center \| End` |
| `std.ui.Label` | `Mk(first: u8, rest: str)`: an accessibility label, not empty by construction |
| `std.ui.Text` | `Mk(text: str, size: f64, font: Font, color: Color)` |
| `std.ui.MenuItem` | `Entry(id: u32, label: Label, shortcut: str, enabled: bool, checked: bool) \| Separator \| Sub(label: Label, items: array(MenuItem))` |
| `std.ui.Menu` | `Mk(title: Label, items: array(MenuItem))` |
| `std.ui.Node` | `Fill(Rect, Color) \| Border(Rect, width: f64, Color) \| Line(x0: i32, y0: i32, x1: i32, y1: i32, width: f64, Color) \| Text(Rect, Text, h: Align, v: Align) \| Button(id: u32, Rect, Label, Text, enabled: bool, selected: bool) \| Field(id: u32, Rect, Label, value: str) \| Number(id: u32, Rect, Label, value: i64, min: i64, max: i64) \| Canvas(id: u32, Rect, Label, w: u32, h: u32, pixels: array(u32), revision: u64, damage: Rect) \| Clip(Rect, array(Node)) \| MenuBar(Rect, array(Menu)) \| Icon(Rect, Mask, Color) \| IconButton(id: u32, Rect, Label, Mask, enabled: bool, selected: bool) \| GlyphIcon(Rect, Glyph, state: u8) \| GlyphButton(id: u32, Rect, Label, Glyph, enabled: bool, selected: bool)` |
| `std.ui.Mask` | `Mk(w: u32, h: u32, bits: array(u8))`: `w * h` bytes, row-major from the top left, each `0` (clear) or `1` (set); a host refuses any other byte and any other length |
| `std.ui.Glyph` | `Mk(w: u32, h: u32, cells: array(u8))`: a palette-indexed colour icon, `w * h` bytes, row-major from the top left; cell `0` is transparent, cell `k` (1 or more) is slot `k` of the icon palette (`palette[k - 1]`); a host refuses a length other than `w * h` and a cell larger than the number of slots |
| `std.ui.IconPalette` | `Mk(rest: array(Color), hover: array(Color), pressed: array(Color), disabled: array(Color))`: the colour of each slot (slot `k` is element `k - 1`) in each button state; the four arrays have the same length, which is the number of slots (the type fixes none) |
| `std.ui.Pressed` | `Mk(fill: Color, edge_dark: Color, edge_light: Color, edge_width: f64, offset: i32)`: the look of a `Button` or `IconButton` while the primary pointer button is held on it |
| `std.ui.WidgetVisuals` | `Mk(bg_fill, weak_bg_fill: Color, bg_stroke_width: f64, bg_stroke: Color, corner_radius: u8, fg_stroke_width: f64, fg_stroke: Color, expansion: f64)` |
| `std.ui.TextStyle` | `Mk(name: str, size: f64, font: Font)`; the names `Small`, `Body`, `Monospace`, `Button` and `Heading` are the host's built-in styles, any other name is a named style |
| `std.ui.Style` | `Mk(dark_mode: bool, panel_fill, window_fill: Color, window_stroke_width: f64, window_stroke, faint_bg, extreme_bg, text_edit_bg, warn_fg, error_fg, hyperlink, weak_text, selection_bg: Color, selection_stroke_width: f64, selection_stroke: Color, widgets: array(WidgetVisuals), item_spacing_x, item_spacing_y, button_padding_x, button_padding_y, menu_margin, window_margin, interact_size_x, interact_size_y, icon_width, icon_spacing, scroll_bar_width: f64, text_styles: array(TextStyle), animation_time: f64, pressed: Pressed, icons: IconPalette)`; `widgets` holds the five states `noninteractive`, `inactive`, `hovered`, `active`, `open` in that order |
| `std.ui.Frame` | `Mk(style: Style, background: Color, nodes: array(Node), title: str)`; nodes are drawn in order, later over earlier |
| `std.app.Event` | `Click(u32) \| NumberChanged(u32, i64) \| TextChanged(u32, str) \| MenuPick(u32) \| CanvasPointer(id: u32, x: u32, y: u32, down: bool) \| Tick \| StoreDone(u64)`, the host answers below, then `Started(entropy: u64)`, then `FieldCommitted(id: u32, text: str) \| NumberCommitted(id: u32, value: i64)` |
| `std.app.Command` | `WindowSetTitle(str) \| ClipboardWrite(str) \| LogWrite(str) \| StorageWrite(str, str) \| StoreAppend(u64, str) \| TimerWakeAt(u64) \| TimerCancel \| WindowClose`, the trusted runtime's declared operations in their order (`Codegen.App.commandProblems` checks it) |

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

A `Button`, `IconButton`, `Field`, `Number` or `Canvas` reports its events with its `id`; `MenuPick` carries the `id` of the
`Entry` picked.  The size of the drawing area is not an event: `view` takes it as input.
-/
namespace Noema.Stdlib

open Noema

private def ui (n : String) : Ty := .adt ("std.ui." ++ n) []
private def c (n : String) (fs : List Ty) : CtorDecl := ⟨n, fs⟩
private def rec (fs : List Ty) : TypeDecl := ⟨0, [c "Mk" fs]⟩
private def sum (cs : List CtorDecl) : TypeDecl := ⟨0, cs⟩

def uiTypes : List (TypeId × TypeDecl) :=
  let color := ui "Color"; let rect := ui "Rect"; let font := ui "Font"; let align := ui "Align"
  let label := ui "Label"; let text := ui "Text"
  [ ("std.ui.Color", rec [.u8, .u8, .u8, .u8]),
    ("std.ui.Rect", rec [.i32, .i32, .i32, .i32]),
    ("std.ui.Font", sum [c "Proportional" [], c "Monospace" []]),
    ("std.ui.Align", sum [c "Start" [], c "Center" [], c "End" []]),
    ("std.ui.Label", rec [.u8, .str]),
    ("std.ui.Text", rec [.str, .f64, font, color]),
    ("std.ui.MenuItem", sum [c "Entry" [.u32, label, .str, .bool, .bool], c "Separator" [],
                             c "Sub" [label, .array (ui "MenuItem")]]),
    ("std.ui.Menu", rec [label, .array (ui "MenuItem")]),
    ("std.ui.Mask", rec [.u32, .u32, .array .u8]),
    ("std.ui.Glyph", rec [.u32, .u32, .array .u8]),
    ("std.ui.IconPalette", rec [.array color, .array color, .array color, .array color]),
    ("std.ui.Pressed", rec [color, color, color, .f64, .i32]),
    ("std.ui.Node", sum
      [ c "Fill" [rect, color],
        c "Border" [rect, .f64, color],
        c "Line" [.i32, .i32, .i32, .i32, .f64, color],
        c "Text" [rect, text, align, align],
        c "Button" [.u32, rect, label, text, .bool, .bool],
        c "Field" [.u32, rect, label, .str],
        c "Number" [.u32, rect, label, .i64, .i64, .i64],
        c "Canvas" [.u32, rect, label, .u32, .u32, .array .u32, .u64, rect],
        c "Clip" [rect, .array (ui "Node")],
        c "MenuBar" [rect, .array (ui "Menu")],
        c "Icon" [rect, ui "Mask", color],
        c "IconButton" [.u32, rect, label, ui "Mask", .bool, .bool],
        c "GlyphIcon" [rect, ui "Glyph", .u8],
        c "GlyphButton" [.u32, rect, label, ui "Glyph", .bool, .bool] ]),
    ("std.ui.WidgetVisuals", rec [color, color, .f64, color, .u8, .f64, color, .f64]),
    ("std.ui.TextStyle", rec [.str, .f64, font]),
    ("std.ui.Style", rec
      ([.bool, color, color, .f64] ++ List.replicate 8 color ++ [color, .f64, color, .array (ui "WidgetVisuals")] ++
       List.replicate 11 .f64 ++ [.array (ui "TextStyle"), .f64, ui "Pressed", ui "IconPalette"])),
    ("std.ui.Frame", rec [ui "Style", color, .array (ui "Node"), .str]),
    ("std.app.Event", sum
      [ c "Click" [.u32], c "NumberChanged" [.u32, .i64], c "TextChanged" [.u32, .str], c "MenuPick" [.u32],
        c "CanvasPointer" [.u32, .u32, .u32, .bool], c "Tick" [], c "StoreDone" [.u64],
        c "FilePicked" [.u64, .str], c "FilePickCancelled" [.u64], c "FileWritten" [.u64], c "HostRefused" [.u64, .str],
        c "Started" [.u64], c "FieldCommitted" [.u32, .str], c "NumberCommitted" [.u32, .i64] ]),
    ("std.app.Command", sum
      [ c "WindowSetTitle" [.str], c "ClipboardWrite" [.str], c "LogWrite" [.str], c "StorageWrite" [.str, .str],
        c "StoreAppend" [.u64, .str], c "TimerWakeAt" [.u64], c "TimerCancel" [], c "WindowClose" [],
        c "OpenUrl" [.str], c "PickFile" [.u64, .str], c "WriteFile" [.u64, .str, .str] ]) ]

def uiObjects : Objs := uiTypes.map fun (n, d) => (n, SemObject.type d)

end Noema.Stdlib
