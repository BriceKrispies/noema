# std.ui `CellButton`: a frameless control for a cell of a grid (WG-7007)

Status: decided (owner decision 5A of 2026-12-15 on WG-7007, recorded in Eidovra's `docs/design/timeline-layer-cells.md`),
implemented. This note is the ADR for the node. It is general: nothing in it names an application.

## 1. The gap

Every button node (`Button`, `IconButton`, `GlyphButton`, `FaceButton`) is painted by the host with a frame: the widget visuals'
fill, stroke, corner radius and expansion (`FaceButton` arm of `ui/controls.rs`, `GlyphButton` arm of `ui.rs`). A program
therefore cannot draw a control that is a cell of a table: the frame sits on top of the grid lines it should share, and the
control looks like a floating box. A `Region` plus `Fill` has no hover or pressed state, and no node reports hover to the
program. A general rendering capability was missing, so it belongs in Noema.

## 2. The node

```text
CellButton(at: At, Rect, Label, Face, enabled: bool, selected: bool, tip: str, help: str)
```

Exactly the fields of `FaceButton`, so a call site changes only the constructor name and a program keeps one `Face` type.
It is the last constructor of `std.ui.Node`, so the numbering of the others does not change. `Style` does not change.

| State | Painted in the node's whole rectangle |
|---|---|
| Rest | nothing but the face |
| Hovered | a fill of `Style.widgets[hovered].weak_bg_fill` |
| Held | a fill of `Style.widgets[active].weak_bg_fill`; the face does not move |
| `selected` (latched) | the held fill, at rest and when hovered |
| Disabled | no fill in any state; the face in its disabled colours |
| Keyboard focus | a 1-point ring in the colour of `Style.widgets[active]`'s text, inset 2 points inside the rectangle on all four sides |

Priority: disabled, held, selected, hovered, rest. There is no stroke, radius, expansion, bevel or content offset: the fill
reaches every pixel of the rectangle and none outside it, so a program that places the rectangle on a cell's interior gets a
hover that fills the cell to its lines. The focus ring is inside the rectangle (and not outside, as a framed button's) because a
cell has no gap, and a ring outside would cover the neighbouring cell and the lines.

Everything else follows `FaceButton`: the event is `Click(id, ClickInfo)`, the address and role are those of its `At`
(`ui-addressing.md`), the accessibility role is `Button` with the toggle state of `selected`, the view dump line kind is
`cell_button`, the layout check treats it as a control for overlap and window bounds and exempts it from the undersized check (it is
exactly its rectangle, like `IconButton` and `GlyphButton`), and the text-overflow check covers a face with text.

## 3. The script verb

`hover ID` moves the pointer to the centre of widget `ID` and presses nothing (one `Input::Move` and a frame). Until it existed a
script could reach a hover only through `hold`, which also presses. It is general; the host test of this node uses it.

## 4. Alternatives not taken

- A `frame: bool` on `FaceButton` and `GlyphButton`: changes every call site of both nodes.
- A `Style.cell` field with the three fills: changes `Style.Mk`, so every program, fixture and golden that builds a `Style`.
  The three fills already exist in `Style.widgets`; a program sets them per theme as it does for every button.
- Per-node colours on the new node: a wider node and two more fields on every call.

## 5. Checks

The host test `cell_button_fills_its_whole_rectangle_and_paints_nothing_at_rest` (`runtime/noema-host-egui/src/ui.rs`) runs one
`CellButton` through rest, hover, held, selected, hovered-selected and disabled, and reads the rectangles the frame painted: the
hover and held fills are exactly the node's rectangle, with no stroke, and nothing is painted at rest or when disabled.
