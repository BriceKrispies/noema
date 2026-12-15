# Colour ramps

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-836 to REQ-UI-837. Ramps, their bands and their derivation are ART's
(`cmd:artdir.ramp_create`, `cmd:artdir.ramp_update`, `cmd:artdir.ramp_remove`, `cmd:artdir.ramp_derive`,
`cmd:artdir.set_family_ramp`; `qry:artdir.effective`). Ramps are integer tables generated once from `f64` reference definitions
(ADR-0016). The registry row `ui:panel.ramps` is in `application-shell/panel-registry.md` §1.

## Colour ramps panel (`ui:panel.ramps`)

Lists the colour ramps of the art direction, shows each ramp's bands as swatches, and creates, derives, updates and removes
ramps. A ramp is the ordered list of colours that shading bands select from, so the panel shows the bands in order from
shadow to light.

### Layout (px)

```
+-- Colour ramps ----------------------------- [+ ramp] [derive] [del] --+ 24
| Ramp          Family    Bands   Preview                               | 20
| bark          warm      4       [■■■■]                                | 20
| moss          green     5       [■■■■■]                               | 20
+-------------------------------------------------------------------------+
| Bark  · bands shadow → light                                            | 20
|  [ 0 #3B2A1E ] [ 1 #5E4530 ] [ 2 #8A6A48 ] [ 3 #C2A27A ]                | 32
|  Family ramp: warm  (set on the art direction)                          | 20
+-------------------------------------------------------------------------+
```

- Band swatches are 32 × 32 px with the band index under each swatch.

### Data source

- `qry:artdir.effective` for the ramp list and the family ramp of the art direction.

### Controls

| Control | Command |
|---|---|
| `+ ramp` | `cmd:artdir.ramp_create` with the band list chosen |
| `derive` | `cmd:artdir.ramp_derive`, which appends derived colours to the focused ramp |
| `del` | `cmd:artdir.ramp_remove`, after confirmation |
| Band colour edit | `cmd:artdir.ramp_update` with the whole ramp value |
| Family ramp choice | `cmd:artdir.set_family_ramp` |

Each edit sends one command. Derive is one envelope regardless of how many colours it appends.

### Selection

The focused ramp and the focused band are panel-local focus. Ramps and bands are not `SelectionTarget` kinds.

### States

| State | Text |
|---|---|
| No ramps | "No colour ramps. Use + ramp." |
| Ramp in use by the family | Delete disabled with the reason "Set as the family ramp; choose another first" |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Edit band colour; Derive; Set as family ramp; Delete (when not the family ramp).

### Keyboard

Listbox model for ramps; Left and Right move the band focus; Enter edits the focused band's colour.

### Accessibility

Each band name reads its index and colour hex, for example "Band 2 of bark, #8A6A48". Swatches carry the index as text.

### Native and browser

Identical.

### REQ-UI-836 — Bands in order
- **Statement:** The band strip shows the bands of the focused ramp in their index order, from shadow (index 0) to light.
- **Priority:** must

#### AC-UI-836.1 — Band order
- **Criterion:** For a ramp stored with bands 0 to 3, the strip shows four swatches in index order with the hex of each band, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, ui.ramp, holds(ui.band_count(R) == 4) => holds(ui.strip_swatch_hex(R) == ui.hex_by_index(R))).
evidence := universal.
```

### REQ-UI-837 — Derive is one command
- **Statement:** Derive sends exactly one `cmd:artdir.ramp_derive`, whatever the number of colours it appends.
- **Priority:** must

#### AC-UI-837.1 — One envelope
- **Criterion:** Derive on a ramp of four bands sends one `cmd:artdir.ramp_derive` envelope, and the ramp then has the number of bands the command reports, with zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [ramp_with_four_bands()].
do := [activate(derive())].
expect := [ramp_derive_envelopes == 1, bands_after_derive == reported_band_count].
```

### TEST-UI-836 — Band order
- **Verifies:** AC-UI-836.1
- **Method:** unit

### TEST-UI-837 — Derive envelope
- **Verifies:** AC-UI-837.1
- **Method:** ui-interaction
