# std.ui: tooltips on everything and an expandable explainer (WG-6857)

Status: owner decisions of 2026-12-13, implemented. This note changes `std.ui.Node`, `std.ui.MenuItem`, `std.ui.Menu` and
`std.ui.Style`, which are public interfaces of the Noema standard library (`Noema/Lib/Stdlib/Ui.lean`).

## Owner decisions (2026-12-13)

- Hovering over anything on screen shows its label by default.
- A key (default F1) pressed while hovering, or with keyboard focus, expands the tooltip in place into a longer explainer. The key
  again, or Escape, collapses it.
- It is configurable: tooltips on or off, the delay, whether keyboard focus counts, and the key.
- Every interactive `std.ui` node gets an optional `tip` (short) and `help` (long) text. The style carries the settings. The host
  shows the tip, expands it to the help, positions and clamps it, and replays it deterministically. General: no application code.

## Why

A tooltip is the one help every control needs and every application would otherwise draw itself, from the same pointer, clock and
key state the host already owns. The program cannot do it: no event reports a pointer that rests, and the delay is a duration of
pointer rest. So the host draws it, and the program supplies the text and the settings.

## The interface

Appended, so every existing constructor index stays:

| Where | Change |
|---|---|
| `Button`, `Field`, `Number`, `Canvas`, `IconButton`, `GlyphButton` | two last fields `tip: str`, `help: str` |
| `MenuItem.Entry`, `MenuItem.Sub`, `Menu` | two last fields `tip: str`, `help: str` |
| `Node.Hint(Rect, Label, tip: str, help: str)` | new last constructor: a region that is not a control (a status-bar segment, a list row, a canvas overlay) |
| `std.ui.Tooltips` | `Mk(enabled: bool, delay_ms: u32, expand_on_focus: bool, expand_key: str, tip_max_width: u32, help_max_width: u32, help_max_height: u32)` |
| `Style` | last field `tooltips: Tooltips` |

Every constructor that gained fields must now be given them (`""` for none), as `Canvas` did for `revision` and `damage` (WG-6837).
`Hint` is the one addition beyond the owner's "every interactive node": without it a status-bar segment or a list row of text
has nowhere to put a tip, and the program would have to overlay an invisible button that takes clicks.

## Host rules

- **Target.** The target is the topmost node with a tooltip under the pointer (a later node is over an earlier one; a node under a
  menu popup is not under the pointer), else, when `expand_on_focus`, the node that has keyboard focus.
- **Text.** The tip is `tip`, or the node's `Label` when `tip` is empty, so nothing is without one. A tip may end with a tab and a
  shortcut, drawn after the text in the `weak_text` colour. A disabled node shows its tip as well; the program puts the reason there.
- **Show.** The tip appears when the target has been the target for `delay_ms` of the input clock (`raw.time`, the frame number in a
  headless session), in the same frame, with no fade. The host asks for a repaint at the due time.
- **Hide.** The tip is hidden by the target changing, a pointer press, any key, and Escape; a press or a key keeps it hidden until
  the target changes.
- **Expand.** `expand_key` (an egui key name with optional `Ctrl+`, `Shift+`, `Alt+` prefixes; empty means no key) pressed while
  there is a target whose `help` is not empty shows the explainer at once, whatever the delay: the tip as a heading, the `help`
  text wrapped at `help_max_width`, a footer naming the key. The explainer is cut with an ellipsis at `help_max_height`. The key
  again collapses it to the tip (which then shows when due); Escape collapses it, and on a tip that is not expanded hides it; so do a
  press, another key and the target changing. With no `help`, the key does nothing. With `enabled` false nothing is shown and the
  key does nothing.
- **Place.** Below the target with a 6 point gap, above it when there is no room below, then clamped inside the window. Over a
  target larger than 96 points high or 480 wide it starts at the pointer instead.
- **Look.** The style's `window_fill` and `window_stroke`, radius 0, 6 by 4 points of padding, the `Small` text style (the heading
  of an explainer in `Body`), the noninteractive foreground colour. No shadow.
- **Accessibility.** The node's accessibility description is its tip, and its tip and help while the explainer is shown.
- **Determinism.** The state is the pointer position, the input clock and the keys of the trace. It is not an event and not program
  state, so a replay produces the same tooltips and the same transcript.

## Options considered

- Fields on the nodes (adopted, owner decision) against a wrapper node `Tip(tip, help, Node)`: the wrapper leaves every existing
  constructor alone, but nests the tree and gives a node two places to be described. The owner chose the fields.
- Tooltips drawn by egui's `on_hover_ui`: it has its own delay, no expand state, and a one frame sizing pass, which breaks the
  one-frame appearance and replay by frame count.
