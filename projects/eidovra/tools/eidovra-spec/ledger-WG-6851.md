# Ledger WG-6851: tool strip colour icons, the highlight rule, start-up document

Owner feedback of 2026-12-12 on the application: the strip's buttons were empty, some did not stay highlighted after a click, and the
application started with nothing open.

## Rows

| # | Question | Resolution | Where |
|---|---|---|---|
| 1 | Where do the icons come from | The 24 drawn colour icons (`icons-colour/*.script`, WG-6784). `glyph_table.py` reads the drawn `icon.png` of each and writes `ds.glyph.<tool>` (a 256 character string of slot indices) into `icons.md` section 7.2. Each drawing colour is one slot of the icon palette: `#0F1115` outline, `#9AA5B1` metal, `#B9824A` wood, `#E57B9A` paint, `#3C8DDE` accent, `#F4F1E8` highlight. The drawn icons used for this table are the outputs of the last drawing round (round C4); `glyph_table.py check --drawn DIR` compares them with the block | `design-system/icons.md` 7.2, `tools/eidovra-icon/glyph_table.py` |
| 2 | Tools without drawings | `elliptical_marquee`, `polygonal_lasso` and `text` (ADR-1181) and the two slots without a tool (Select by colour, Brush) show `ds.glyph.placeholder`: the `ui:icon.missing` square and centre point in the `paint` slot | `icons.md` 7.2 |
| 3 | Glyph in a 24 point button | The glyph is centred in a 24 x 24 grid by `ds.glyph.padded`, so each cell is one point and the host's nearest sampling is exact | `view-models.md` |
| 4 | Root cause of the highlight bug | Three tables disagreed. `active_slot` gave no slot to `Curve`, `FilledRectangle` and `FilledEllipse`, which are the second states of the Line, Rectangle and Ellipse buttons (`Shift+L`, `U` twice, `Shift+U` twice), so the key unlit the button. Slots 6 (Select by colour) and 9 (Brush) have no `ToolId`: enabled buttons whose click did nothing. Fixed by `tool_slot` (one table), `slot_enabled` (the two slots are disabled) and AC-UI-661.2 | `pixel-edit.md` 3, ADR-1551 |
| 5 | Should Select by colour and Brush gain tools or go | Not decided here. They stay as disabled placeholders; adding tools changes `ToolId` (27 serial names, `stroke-model.md` section 2) and removing slots changes the 23-slot mockup | owner |
| 6 | Start-up | ADR-1550: the `Started` step opens a project `Project` and a 32 x 32 RGBA sprite document `Sprite`, in memory; restoring the last session is specified and waits for a session record, a host read operation and saved projects | `runtime.md` 2.2, ADR-1550 |

## Spec defects found on the way (master did not emit)

The specification of Eidovra master (after WG-6836) could not be emitted: five definitions named holes. They are fixed in this
branch because the application cannot be rebuilt without them. Files outside the tool strip, icons and start-up, listed for the
agents that edit them (WG-6849):

- `editor/pixel-editor/parity-gaps/tiled-drawing.md`: `tiled.of_target` took `sprite.owner` as an id, it is an option.
- `raster/palette.md` and `persistence/commands-project-document.md`: `Libraries` has seven fields since `fonts`.
- `architecture/runtime.md`: `cmd:draw.fill` takes `Tiled` before the payload.
- `editor/pixel-editor/parity-gaps/tool-options.md`: `image.ras_flatten_frame` is not defined anywhere, so the flattened sample is the
  fold of `composite.layer_over` over the root layers (`pick.flat_rgba`); `fill.flood_general` matched a list pattern, used
  `array.drop` and a two-argument lambda in `array.fold`, none of which the translator takes.

## Fixed because the application refused to start

- The Tools menu gave the entry ids 14025 to 14027 twice: to Elliptical marquee, Polygonal lasso and Text in the Tool submenu and to
  Tool options, Brushes and New custom brush (rows 2, 4, 5 of `menu.tools.item`). The host refuses a frame with a repeated id
  (`refused:ui.id`), so the first frame failed. The rows after the Tool submenu are renumbered 14028 to 14042 as the numbering rule of
  that section says (`menu.route` of Agent access is now 14042).

## Not verified

- `draw_icon.py` assumed an empty start (it creates its own project and sprite); with the start-up document it makes a second
  project and a sprite in it. It was not run again.
