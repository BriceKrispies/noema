# Ledger WG-6866: wheel and key events, Ctrl+wheel zoom at the pointer

Points the specification did not state, or states in more than one place, that the wiring of `Wheel` and `Key` had to take a position on. Each row is a choice, with where the text it rests on is.

| # | Point | Choice | Rests on |
|---|---|---|---|
| 1 | Ctrl+wheel in the sprite canvas | zooms, one table step per notch, about the pointer. `classic-gaps/wheel-actions.md` section 3 gave `BrushSize` for Ctrl with `editor.zoom_with_wheel` on (the default), against `viewport/state.md` section 1.5, `commands.md` and `interactions/input-mapping.md` G-05, which zoom. The owner's request of 2026-12-13 decides it: row 5 now reads `Zoom` in both columns; `BrushSize` stays an action the `wheel` keymap list can bind | owner request WG-6866; `wheel-actions.md` rows 5 and rule 2 amended |
| 2 | Size of the window | `Wheel` carries the drawing area (`Pw`, `Ph`), because `app.step` is not told it and the anchor rule needs the view centre. A separate resize event is not needed | Noema `docs/design/app-wheel-key-events.md` section 2.2 |
| 3 | The command | the window writes the viewport state itself (`viewport.zoomed_at`); it does not submit `cmd:viewport.set_zoom`, whose helper functions (`viewport.zoomed`, `zoom.*`) have no definition yet. The result is the committed value the command would store (`commands.md`), without an ease: `view.canvas_draw` draws the committed camera | `viewport/state.md` section 3.7, 3.8 |
| 4 | Anchor outside the view | a wheel outside the Document body is not a canvas event and does nothing; it is not an error | `wheel-actions.md` section 3 (the Canvas context) |
| 5 | Pixel deltas | one notch per 40 points of one event; the remainder is dropped. G-31 accumulates across events per surface, which needs state that `AppWindow` does not hold | `input-mapping.md` G-31; open |
| 6 | `ViewportPrefs.wheel` and `editor.zoom_with_wheel` | the defaults (`LinePixelPan`, on). The window state holds no preferences, as `view.viewport_state` already reads `viewport_prefs.default` | `view.viewport_state` |
| 7 | Rounding | `view.canvas_draw` places the canvas at integer points, so the anchor holds within `3 / z0 + 3 / z1` canonical pixels, not exactly: AC-UI-501.9 states it. `canvas_draw` now takes its left and top edges from `viewport.canvas_left` and `viewport.canvas_top`, so the criterion and the picture have one source | `viewport/state.md` section 3.8 |
| 8 | Keys | only the rows the window can perform: tool select for `B E L G U Shift+U`, zoom for `Mod+Equal Mod+Minus 1..6 Mod+1`. The keymap record of `shortcuts/index.md` is not read (no user keymap in the window state); the default table is the whole keymap. The tool keys are those of the table; totality of the tools they select is WG-6863 | `shortcuts/index.md` section 5 |
| 9 | `Mod` | Ctrl or the logo key. The window is not told the platform | `shortcuts/index.md` section 1 |
| 10 | Keys while a field has focus | not reported by the host | Noema design section 2.3 |
| 11 | Paste text | not delivered; `Mod+V` arrives as a key | Noema design section 2.3 |

## Outcome table

| Event | Condition | State after | Commands |
|---|---|---|---|
| `Wheel` with Ctrl, `Dy` positive | pointer in the body, sprite active, no modal | zoom one step up per notch, the sprite point under the pointer kept | none |
| `Wheel` with Ctrl, `Dy` negative | as above | zoom one step down per notch | none |
| `Wheel`, no modifier, `Line` | as above | as Ctrl | none |
| `Wheel`, no modifier, `Point` | as above | pan by the delta | none |
| `Wheel` with Shift | as above | pan horizontally by 40 points per notch | none |
| `Wheel` with Alt, or Ctrl+Shift, or any wheel elsewhere | any | unchanged | none |
| `Key` press `B`, `E`, `L`, `G`, `U`, `Shift+U` | no modal | the tool selected | `cmd:tool.select` effects |
| `Key` press `Mod+Equal`, `Mod+Minus`, `1`..`6`, `Mod+1` | sprite active, no modal | zoom about the view centre | none |
| `Key` release, or a chord with no row | any | unchanged | none |
