# Colour

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-812 to REQ-UI-813; the selector, warning and pick controls of §8 carry REQ-ASE-960, REQ-ASE-961 and REQ-ASE-966 (`editor/pixel-editor/parity-gaps/colour-ui.md`). The colour picks are session state of the
pixel editing area (rulings-r1 R4.1: colour picks as RAS `PixelValue`); the colour commands are ASE's
(`cmd:color.set_foreground`, `cmd:color.set_background`, `cmd:color.swap`, `cmd:color.reset`) and the sample is
`qry:color.sample`. The registry row `ui:panel.color` is in `application-shell/panel-registry.md` §1.

## Colour panel (`ui:panel.color`)

Shows the foreground and background colours that drawing tools use, the palette index each one maps to, and the colour of
the pixel under the probe. The panel sets the picks and never draws.

### Layout (px)

```
+-- Colour -------------------------------------------------+ 24
|  [ fg swatch ]  [ bg swatch ]   [swap] [reset]            | 48
|  Foreground  #6B4F3A  index 6   RGBA 107 79 58 255        | 20
|  Background  #F2EBDD  index 15  RGBA 242 235 221 255      | 20
|  Probe       (12, 4)  #6B4F3A  index 6                    | 20
+----------------------------------------------------------+
```

- Swatches 40 × 40 px. Indexed sprites show the index; RGBA sprites show the index as "none".

### Data source

- The current picks, read as session state through `qry:app.status` and the active document's colour record.
- `qry:color.sample` for the probe readout at the probe point.

### Controls

| Control | Command |
|---|---|
| Foreground swatch edit | `cmd:color.set_foreground` with the chosen `PixelValue` |
| Background swatch edit | `cmd:color.set_background` with the chosen `PixelValue` |
| Swap | `cmd:color.swap` |
| Reset | `cmd:color.reset` (black foreground, white background) |
| Probe point field | Sends no command; calls `qry:color.sample` |
| Click on a swatch | Opens `ui:control.colour.selector` for that slot (view action) |
| Warning icon (`ui:control.colour.not_in_palette`) | `cmd:palette.add` with `target: Sprite`, `at: None` and the slot's colour |
| Pick button (`ui:control.colour.pick_screen`) | `cmd:color.pick_screen` with the pixel read by the boundary |

### Selection

The colour picks are not `selection.items`. The panel writes no selection.

### States

| State | Text |
|---|---|
| No sprite | "No sprite is active." |
| Probe outside the sprite | "The probe point is outside the sprite." |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Set foreground from probe; Set background from probe (send `cmd:color.set_foreground` or `cmd:color.set_background` with the sampled value); Swap; Reset.

### Keyboard

The panel binds no key of its own. The Swap and Reset buttons are reachable by Tab; the shortcuts of the shell menus (`ui:menu`) for the same commands apply.

### Accessibility

Each swatch name reads "Foreground, #6B4F3A, index 6". The values are text, never colour alone.

### Native and browser

Identical.

### REQ-UI-812 — Swap and reset send one command
- **Statement:** Swap and Reset each send exactly one command and change no other pick.
- **Priority:** must

#### AC-UI-812.1 — Swap
- **Criterion:** Swap sends one `cmd:color.swap` and afterwards the foreground equals the previous background and the background equals the previous foreground, with zero differences over 20 random pairs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [random_fg_bg_pairs(20)].
do := [repeat(20, swap())].
expect := [swap_envelopes_per_swap == 1, swap_differences == 0].
```

### REQ-UI-813 — Probe reads, never writes
- **Statement:** Moving the probe point sends no command; it calls `qry:color.sample` only.
- **Priority:** must

#### AC-UI-813.1 — No envelope
- **Criterion:** Moving the probe through 50 points sends zero envelopes and makes 50 `qry:color.sample` calls.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [probe_point(), points(50)].
do := [move_probe_through(50)].
expect := [envelopes_sent == 0, color_sample_queries == 50].
```

### TEST-UI-812 — Swap and reset
- **Verifies:** AC-UI-812.1
- **Method:** integration

### TEST-UI-813 — Probe is read only
- **Verifies:** AC-UI-813.1
- **Method:** ui-interaction

## 8. Colour selector, not-in-palette warning and screen pick (WG-6836)

The requirements, criteria and tests are `editor/pixel-editor/parity-gaps/colour-ui.md` (REQ-ASE-960, REQ-ASE-961, REQ-ASE-966; ADR-1223); this section is the panel's definition of the three controls. The desktop source of the pick is specified in `colour-ui.md` §9 (native hosts only, behind the preference `color.pick_desktop`, never by an agent; decided by the owner 2026-12-12).

### ui:control.colour.selector — Colour selector popup

A popup anchored to a swatch of `ui:panel.color` that opens on a click of the swatch and closes on Escape, on a click outside it, or on a second click of the swatch. It holds, top to bottom: the model strip (one button per model offered by the sprite's mode: `Rgb`, `Hsv`, `Hsl`, `Gray` or `Index`, `colour-ui.md` §3), the sliders of the chosen model each with a number field (RGB 0 to 255; hue 0 to 359, saturation 0 to 100, value or lightness 0 to 100; Gray 0 to 255; Index 0 to the palette length minus 1), an alpha slider (0 to 255) with its number field, a hex field (the rule of `palettes.md` § Paste hex), the colour wheel with the value or lightness slider beside it (models `Hsv` and `Hsl` only), and the pick button of `ui:control.colour.pick_screen`.

- Metrics: popup width 240 px; sliders 16 px high with a 4 px gap; the wheel a disc of diameter 128 px; each number field 48 px wide.
- A drag of a slider or the wheel previews the colour in the swatch and sends no command; the release, Enter in a number or hex field, and a key step (Left and Right: 1; Shift: 10) each send one `cmd:color.set_foreground` or `cmd:color.set_background` for the slot, as `colour-ui.md` §3 rules 1 to 4 state. The hex field sends nothing when its text does not parse (`err:panel.invalid_number` is shown in the field).
- Keyboard: Tab moves between the strip, the sliders and the fields; the sliders are `slider` roles with the value text "Hue 120 degrees" for the other models; the wheel is a `slider` pair "Hue" and "Saturation" with the arrow keys.
- State: `ColourSelectorState` of `colour-ui.md` §2 (view state; the model is remembered per slot for the session).

**Text table: ui:control.colour.selector.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `colour.mode_is_indexed(State)` | `"Choose a palette index. To use a colour that is not in the palette, add it to the palette first."` | `-` | `REQ-ASE-960` |
| 2 | `ui.selector_hex_invalid(State)` | `"Enter #RRGGBB or #RRGGBBAA."` | `-` | `REQ-ASE-960` |
| 3 | `ui.selector_slot_is_background(State)` | `"Background colour"` | `-` | `REQ-ASE-960` |
| 4 | `true` | `"Foreground colour"` | `-` | `REQ-ASE-960` |

### ui:control.colour.not_in_palette — Colour not in palette

A 16 × 16 px icon button (the icon `ui:icon.status.warning`) placed to the right of the swatch of a slot, and at the top right of the popup, shown by the rule of `colour-ui.md` §4. A click sends `cmd:palette.add`. The refusal `err:palette.size_limit` is shown as a notification: "The palette is full (256 colours)." Its tooltip is "Color not in palette. Click to add it."

**Text table: ui:control.colour.not_in_palette.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `ui.warning_refused_full(State)` | `"The palette is full (256 colours)."` | `-` | `REQ-ASE-961` |
| 2 | `true` | `"Color not in palette. Click to add it."` | `-` | `REQ-ASE-961` |

### ui:control.colour.pick_screen — Pick a colour from a window or the screen

A toggle button (the icon `ui:icon.tool.eyedropper`) in the popup and in the header of `ui:panel.color`. While on, the pointer is a pick cursor and a press over any pixel of the application window sends `cmd:color.pick_screen` with source `AppWindow` and the colour that the boundary read from the presented frame under the pointer, for the slot of the open popup (the foreground when no popup is open); the mode then turns off. Escape turns the mode off and sends nothing. A source `Desktop` is offered, as a second option of the button's drop-down, only when `colour.desktop_pick_allowed` holds (the preference `color.pick_desktop` is on and `CAP-PLAT-DESKTOP-PICK` is `Available`, native hosts only); with it chosen, the next press of the button starts one platform pick gesture (`Effect::SampleDesktopPixel`), whose answer is sent as `cmd:color.pick_screen` with source `Desktop`, and Escape cancels without sending. When it does not hold the control has no desktop option and the refusal text applies if a boundary sends one.

**Text table: ui:control.colour.pick_screen.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `ui.pick_refused(State)` | `"Picking colours outside the application is not available."` | `-` | `REQ-ASE-966` |
| 2 | `true` | `"Click any pixel in the window to pick its colour. Esc to cancel."` | `-` | `REQ-ASE-966` |
