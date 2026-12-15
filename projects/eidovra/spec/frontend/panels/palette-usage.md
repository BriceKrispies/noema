# Palette usage

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-826 to REQ-UI-827. The usage count per index is RAS's
(`qry:palette.usage`, `PaletteUsage`, `pixels` from `index_usage`). The registry row `ui:panel.palette_usage` is in
`application-shell/panel-registry.md` §1.

## Palette usage panel (`ui:panel.palette_usage`)

Shows, for every index of the sprite palette, how many pixels use it across the document's cels. It is a read-only view;
an index can be selected to inspect it, and a used index can be sent to the palette remap dialog.

### Layout (px)

```
+-- Palette usage ----------------------------------------- [sort: index v] --+ 24
| Idx  Swatch  Name          Pixels   Cels   Share                           | 20
|   0  [chk]   transparent   0        0      0.0 %                           | 20
|   6  [ ]     bark dark     14       3      2.8 %                           | 20
|  15  [ ]     bark light    0         0     0.0 %  (unused)                 | 20
+------------------------------------------------------------------------------+
| 16 of 32 indices used · 500 pixels counted                                  | 20
+------------------------------------------------------------------------------+
```

- The rows are sorted by index or by pixels, chosen in the header. Unused indices are marked "(unused)" in text.

### Data source

- `qry:palette.usage` with `PaletteTarget::Sprite` for the counts; `qry:palette.get` for names and swatches.
- The cel count per index is the number of cels of the document whose pixels hold the index, read from the same query
  result (RAS); the panel never scans pixels itself.

### Controls

| Control | Command |
|---|---|
| Header sort | Local; sends no command |
| Row click | `cmd:selection.set` with `SelectionTarget::PaletteEntry(u8)` (`common.md` §5 rule 2) |
| Remap | Opens `ui:panel.palette_remap` for the focused used index; sends no command |

The panel sends no command that changes the palette or the pixels.

### Selection

The selected index is the `PaletteEntry` item of `selection.items`. The palettes panel shows the same index, because both
read the same set.

### States

| State | Text |
|---|---|
| Library palette active | "Usage is shown for sprite palettes. Library palettes are not used by pixels." |
| No sprite | "No sprite is active." |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Copy index (local action `CopyText` of the decimal index); Show in palettes (local action `OpenPanel(Palettes)`); Remap (for a used index only).

### Keyboard

Listbox model; Enter selects the focused index; Remap for a used index is in the context menu.

### Accessibility

Each row name reads the index, name, pixel count and cel count, for example "Index 6, bark dark, 14 pixels in 3 cels".

### Native and browser

Identical.

### REQ-UI-826 — Counts from the query
- **Statement:** The pixel count of each row is the `pixels` count of `qry:palette.usage` for that index, and the footer totals are the sums of those counts.
- **Priority:** must

#### AC-UI-826.1 — Counts and totals
- **Criterion:** For a usage array with index 6 = 14, index 0 = 0 and all others summing to 486, the row of index 6 shows 14, the footer reads "500 pixels counted", and the number of indices with a count above zero is shown as used, with zero differences.
- **Verification:** unit
- **Class:** exact
- **Formal:** ? The criterion gives index 6 = 14, index 0 = 0 and 'all others summing to 486' (total 500), which does not fix the array: is it one fixed fixture (the layout shows 32 entries with 16 used, but index 15 is shown unused and the other counts are not given) or every array with these values (unstated sample size)? The expected 'used' count is not a constant either way: it is the number of indices with a count above zero of the array, so only the fixture is open.

### REQ-UI-827 — Read only
- **Statement:** The panel sends no command that changes the palette or the pixels; Remap opens the remap dialog and sends nothing itself.
- **Priority:** must

#### AC-UI-827.1 — No envelope
- **Criterion:** Sorting, selecting and opening the remap dialog from 20 rows sends zero envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("palette-usage-rows", 20), panel("ui:panel.palette_usage"), dialog("ui:panel.palette_remap")].
do := [click(header_sort), click(row(1)), click(remap(row(1)))].
expect := [envelopes_sent == 0].
```

### TEST-UI-826 — Counts
- **Verifies:** AC-UI-826.1
- **Method:** unit

### TEST-UI-827 — Read only
- **Verifies:** AC-UI-827.1
- **Method:** ui-interaction
