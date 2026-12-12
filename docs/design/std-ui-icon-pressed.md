# std.ui: a mask icon node and a pressed look (WG-6781, for WG-6783 and WG-6784)

Status: proposal. This note changes `std.ui.Node` and `std.ui.Style`, which are public interfaces of the Noema standard
library (`Noema/Lib/Stdlib/Ui.lean`). Nothing is implemented until the owner chooses.

## Owner decisions (2026-12-12)

- **A1** is adopted: `std.ui.Mask Mk(w, h, bits)` and the nodes `Icon(Rect, Mask, Color)` and
  `IconButton(id, Rect, Label, Mask, enabled, selected)`, appended to `std.ui.Node`. The tint of an `IconButton` is the
  text colour of the widget state it is drawn in. A malformed mask is refused as `refused:ui.mask`.
- **B1** is adopted: `std.ui.Pressed Mk(fill, edge_dark, edge_light, edge_width, offset)`, appended to `std.ui.Style` as
  `pressed`. The host draws it on a `Button` or `IconButton` while the primary pointer button is held on it.
- **S1**, decided in the same change, is the run's entropy: `std.app.Event.Started(entropy: u64)`, appended. The host
  delivers it exactly once, before any other event and before the first frame. The 64 bits come from the operating
  system (the keys of a fresh `RandomState`). A trace records the value as its first input, `started N`, and a replay
  delivers that value again. A replay of a trace whose first input is not `started` is refused as
  `refused:replay.no-started`. `init` stays a value. A program that needs a writer identity takes it from this event.

## Why

Two application needs are general, not specific to one application:

1. **Icons.** A tool strip, a layer row or a toolbar shows small single-colour glyphs. Today `std.ui` can draw them only as
   many `Fill` nodes, or as a `Canvas` whose colours are fixed in its pixels. Either way the glyph cannot follow the theme or the
   widget's state (hovered, disabled, selected), which the host already knows. Eidovra's icon brief
   (`spec/frontend/design-system/icons.md`: a 16 px grid, live area 1..14, a 1 px stroke, no anti-aliasing, a single-colour mask
   tinted by the theme) cannot be met.
2. **A pressed look.** A held button should look pushed in: a darker fill, an inset edge (top and left dark, bottom and right
   light) and its content moved 1 px down and right while it is held. The host owns "held": it is pointer state inside one
   frame, which the program never sees (no event reports a press without a release). egui's `active` widget visuals can change
   only the fill, the stroke and an expansion. They cannot draw a two-tone inset edge or move the content. So the host has to be
   told the look.

## Proposal A: icons

Add one type and two constructors, appended at the end of `std.ui.Node`. The existing constructor indices stay as they are.

| Item | Definition |
|---|---|
| `std.ui.Mask` | `Mk(w: u32, h: u32, bits: array(u8))`: `w * h` bytes, row-major from the top left, each `0` (clear) or `1` (set) |
| `Node.Icon` | `Icon(Rect, Mask, Color)`: the set pixels of the mask, drawn in the colour, scaled to the rectangle with no smoothing |
| `Node.IconButton` | `IconButton(id: u32, Rect, Label, Mask, enabled: bool, selected: bool)`: a button whose content is the mask, tinted with the text colour of the widget state the host draws it in (inactive, hovered, active, disabled or selected), so the theme and the state choose the tint |

Host rules:
- A mask whose byte count is not `w * h`, or that holds a byte other than `0` or `1`, is refused (`refused:ui.mask`), as a
  canvas of the wrong size is refused today.
- The rectangle should be an integer multiple of the mask (`k*w` by `k*h`). If it is not, the host scales with no smoothing
  to the rectangle and draws nothing anti-aliased.
- An `IconButton` reports `Click(id)` as a `Button` does, and has the same accessibility role and label.

Options considered:
- **A1 (recommended): the two constructors above.** An icon is data the program owns, at its exact pixels. The tint comes
  from the theme through the widget state, and the host stays generic.
- A2: a texture atlas registered once by name (`Style.icons: array(Mask)`, with nodes naming an index). This is smaller per
  frame, but it adds a second, stateful channel between program and host. The masks are small (256 bytes at 16x16), so A1's
  per-frame cost is not a problem.
- A3: an icon font. It needs a font pipeline, cannot be drawn by an agent pixel by pixel, and puts anti-aliasing out of the
  program's control. Rejected.

## Proposal B: the pressed look

Add one record and one field, appended at the end of `std.ui.Style`:

| Item | Definition |
|---|---|
| `std.ui.Pressed` | `Mk(fill: Color, edge_dark: Color, edge_light: Color, edge_width: f64, offset: i32)` |
| `Style.pressed` | the look of a `Button` or `IconButton` while the primary pointer button is held on it |

Host rule: while the primary button was pressed on an enabled `Button` or `IconButton` and is still down (egui's
`is_pointer_button_down_on`), the host draws, in place of its own visuals:
- the rectangle filled with `fill`;
- the inset edge, `edge_width` points inside the rectangle: the top and left sides in `edge_dark`, the bottom and right sides
  in `edge_light`, with each corner pixel belonging to the side that starts there (top-left dark, bottom-right light, top-right
  and bottom-left as the program's design system states);
- the content (the text, or the tinted mask) moved `offset` points right and `offset` points down.

On release the button returns to its rest or hover look in the same frame. `selected` (toggled on) and pressed together use
the pressed look. No shadow is drawn: the look is made of surface tone and edges only.

Options considered:
- **B1 (recommended): one `pressed` field in `Style`.** The look is theme data, given once per frame. The host draws it
  with no state of its own beyond what egui already tracks, and every application gets a consistent pressed look.
- B2: the pressed look on each `Button` node. This is more flexible, but every button carries five more values, and the
  look is a theme property, not a per-button one.
- B3: the program draws the pressed look itself. `std.app.Event` would gain `PressStarted(id)` and `PressEnded(id)`, the
  program would keep the held id in its state, and the view would draw `Fill` and `Line` nodes in place of the button. This
  is the purest option (the host would draw nothing of its own), but it puts per-frame presentation state into the application
  state, costs two step calls per press, and still needs a way to stop egui drawing its own `active` visuals. Not recommended.

## Consequences

- `Ui.lean` gains `std.ui.Mask` and `std.ui.Pressed`, two `Node` constructors at the end and one `Style` field at the end. The
  host model (`runtime/noema-host-egui/src/model.rs`), the frame decoder of the emitted bridge (`Codegen.HostEgui`), the pins
  in `NoemaTests/HostTest.lean` and the reference docs are updated in the same change.
- Every application that builds a `Style` must give `pressed`. Eidovra is the only one, through its design-system block
  `ds.style` (`spec/frontend/design-system/egui-mapping.md`). Its tokens for the look go into `color.md` and `chrome.md`
  (WG-6783).
- Nothing changes in the kernel or in `Noema/Core`.
