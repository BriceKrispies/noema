# Palette remap

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-824 to REQ-UI-825. The remap rule, the index map and the refusal
are RAS's (`raster/palette.md` §6.4 and `cmd:palette.remove` with `remap_to`; `err:palette.entry_in_use` with details
`index` and `count`). The registry row `ui:panel.palette_remap` is in `application-shell/panel-registry.md` §1.

## Palette remap panel (`ui:panel.palette_remap`)

Removes a palette index that pixels still use by remapping those pixels to another index in one command. It is the
remap form of the palettes panel's Remove dialog, reached from the palette panel or from the palette usage panel. The panel
never edits pixels; the index map returned by RAS is applied with the command's transaction.

### Layout (px)

```
+-- Palette remap: remove index 6 -------------------------------------+ 24
| Index 6 "bark dark" is used by 14 pixels in 3 cels.                  | 24
| Remap pixels to:  [ index 2 "bark mid" v ]                           | 24
| Pixels that will change: 14 (index 6 -> index 2)                     | 20
|                                              [Cancel]  [Remove]      | 28
+----------------------------------------------------------------------+
```

**Text table: ui:panel.palette_remap.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `pixel_count(Usage, Index) == 0` | `"Index {index} is not used. Remove it from the palette panel."` | `-` | `REQ-UI-824` |
| 2 | `has_name(Entry)` | `"Index {index} \"{name}\" is used by {count} {count, plural, one {pixel} other {pixels}} in {cels} {cels, plural, one {cel} other {cels}}."` | `count (en-1), cels (en-1)` | `REQ-UI-824` |
| 3 | `true` | `"Index {index} is used by {count} {count, plural, one {pixel} other {pixels}} in {cels} {cels, plural, one {cel} other {cels}}."` | `count (en-1), cels (en-1)` | `REQ-UI-824` |

`Usage` is the result of `qry:palette.usage` and `Entry` the entry of the source index from `qry:palette.get`; `{index}` is the source index in decimal, `{name}` the entry name, `{count}` the `pixels` count and `{cels}` the `cels` count of that index.
Row 1 is the "Index not used" state of the States table, row 2 is the sentence of the layout above, and row 3 is the same sentence for an entry without a name, which omits the quoted name.

### Data source

- `qry:palette.usage` for the pixel count (`pixels`) and the cel count (`cels`) of the source index.
- `qry:palette.get` for the names of the entries offered as targets.

### Controls

| Control | Command |
|---|---|
| Remap target drop-down | Local; lists the other entries of the palette, never the source index |
| Remove | `cmd:palette.remove` `{ target, index, remap_to: Some(r) }` |
| Cancel | Sends nothing |

The drop-down has no default target: Remove is disabled until a target is chosen.

### Selection

The source index is passed in by the opener as panel-local state. The panel writes no selection.

### States

| State | Text |
|---|---|
| Index not used | "Index 6 is not used. Remove it from the palette panel." (Remove is not offered) |
| No target chosen | Remove disabled with the reason "Choose a remap target" |
| Refused | The refusal line of `err:palette.entry_in_use` with the details `index` and `count`, and the palette unchanged |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

None. The dialog is keyboard and pointer driven through its controls.

### Keyboard

Tab order: target drop-down, Cancel, Remove. Enter on the focused Remove sends the command when enabled; Escape is Cancel.

### Accessibility

The dialog is a modal with the title "Palette remap". The count sentence is announced once when the dialog opens.

### Native and browser

Identical.

### REQ-UI-824 — One remap command
- **Statement:** Remove sends exactly one `cmd:palette.remove` with `remap_to` set to the chosen target, and with the source index as `index`.
- **Priority:** must

#### AC-UI-824.1 — Envelope
- **Criterion:** Removing index 6 with target 2 sends one `cmd:palette.remove` with `index` = 6 and `remap_to` = 2, and the resulting pixels that held 6 hold 2, with zero differences over the fixture sprite.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture_sprite(), palette_index(6)].
do := [choose_target(2), click("Remove")].
expect := [envelopes_sent == 1, envelope == cmd:palette.remove(index(6), remap_to(Some(2))), pixels_now_holding_2 == pixels_that_held_6_before, pixels_still_holding_6 == 0, differences == 0].
```

### REQ-UI-825 — No target, no command
- **Statement:** While no target is chosen, Remove is disabled and sends nothing; the target list never offers the source index.
- **Priority:** must

#### AC-UI-825.1 — Disabled and no self target
- **Criterion:** With no target chosen, activating Remove sends zero envelopes, and the target list of a palette of 32 entries holds 31 entries and not index 6.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [palette(entries(32)), source_index(6), no_target_chosen()].
do := [click("Remove")].
expect := [envelopes_sent == 0, target_list_length == 31, target_list_contains(6) == false].
```

### TEST-UI-824 — Remap envelope
- **Verifies:** AC-UI-824.1
- **Method:** integration

### TEST-UI-825 — Target rules
- **Verifies:** AC-UI-825.1
- **Method:** ui-interaction
