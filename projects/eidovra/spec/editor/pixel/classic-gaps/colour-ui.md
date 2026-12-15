# Parity gaps: colour selector, not-in-palette warning, palette gradient, presets, hex copy, view options, screen pick

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-960 to REQ-PXL-966 and TEST-PXL-960 to TEST-PXL-966. Decisions: ADR-1223.
The UI definitions that carry these requirements are in `frontend/panels/colour.md` and `frontend/panels/palettes.md`. The palette commands added here
are in the `palette` namespace, whose owner is RAS (`raster/palette.md`); the command `cmd:color.pick_screen` is in the `color` namespace (`colour.md`).

Sources, fetched 2026-12-12. The reference editor's Color Bar page (no address kept) states: a click on the foreground swatch opens a popup to
choose a colour with RGB or HSB sliders, and a warning icon appears when the colour is not in the palette, which a click adds to the palette. The release notes
(no address kept) state: an early beta "Added HSL palette gradients" and "Added support to pick colors from the desktop"; an early release candidate "Fixed
normal color wheel"; v1.3.3 "New button to reload palette presets" and "Copy palette colors as hex values into native clipboard"; v1.3.6 "Fixed picking colors
from desktop outside the main window"; a later point release "Added pin icon to the Palette presets + performance improvements". The reference palette page (no address kept)
answers 404, and the Color Bar page is silent on the colour wheel, HSL, gradients, presets, hex copy and swatch size. Every rule below that those pages do not
state is an Eidovra decision (ADR-1223) and is marked as a decision. Features verified: all seven are features of the reference editor (the colour-wheel and HSL tabs are
confirmed by the release notes and by the reference editor's community forum; the swatch size and separation options come from the preferences page option
"Draw palette separation" (S-PREFS) and the palette zoom of the Color Bar, which the pages do not describe, so their ranges are decisions).

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-960 | Colour selector popup: RGB, HSV, HSL, Gray and Index sliders and the colour wheel |
| Requirement | REQ-PXL-961 | Warning icon for a colour that is not in the palette, and its click |
| Requirement | REQ-PXL-962 | Palette gradient between two entries in RGB or HSL |
| Requirement | REQ-PXL-963 | Palette presets: apply, list, pin, reload |
| Requirement | REQ-PXL-964 | Copy palette colours as hex |
| Requirement | REQ-PXL-965 | Palette view options: swatch size and separation |
| Requirement | REQ-PXL-966 | Colour pick from outside the sprite: in-app window pick and desktop pick |
| Command | cmd:palette.gradient | Fill the entries between two palette indices with a gradient |
| Command | cmd:palette.apply_library | Replace a palette by a library palette (apply a preset) |
| Command | cmd:color.pick_screen | Set the foreground or background colour from a screen sample |
| Query | qry:palette.library | List the library palettes of a project (the preset list) |
| Type | type:ColourSlot | Foreground or background |
| Type | type:SelectorModel | The model of the sliders of the colour selector |
| Type | type:ColourSelectorState | View state of the colour selector popup |
| Type | type:GradientSpace | Colour space of a palette gradient |
| Type | type:LibraryInfo | One row of the preset list |
| Type | type:ScreenSample | A colour read from a screen, with its source |

## 2. Types

### type:ColourSlot

- **Owner:** PXL

```rust
pub enum ColourSlot {
    Foreground,
    Background,
}
```

### type:SelectorModel

- **Owner:** PXL

```rust
pub enum SelectorModel {
    Rgb,     // red, green, blue and alpha, each 0..=255
    Hsv,     // hue 0..=359 degrees, saturation 0..=100, value 0..=100, alpha 0..=255
    Hsl,     // hue 0..=359 degrees, saturation 0..=100, lightness 0..=100, alpha 0..=255
    Gray,    // one value 0..=255 and alpha 0..=255 (offered for a Grayscale sprite)
    Index,   // one palette index (offered for an Indexed sprite)
}
```

### type:ColourSelectorState

- **Owner:** PXL

The view state of the popup (`ui:control.colour.selector`). It is panel state of the UI, is not in any document, is not saved and is never undone.

```rust
pub struct ColourSelectorState {
    pub slot: ColourSlot,
    pub model: SelectorModel,
    pub hue: f64,         // degrees in [0, 360); kept while saturation or value is 0 so a grey does not lose its hue
    pub saturation: f64,  // 0.0..=1.0 in the model Hsv or Hsl
    pub third: f64,       // value (Hsv) or lightness (Hsl), 0.0..=1.0
}
```

### type:GradientSpace

- **Owner:** PXL

```rust
pub enum GradientSpace {
    Rgb,
    Hsl,
}
```

### type:LibraryInfo

- **Owner:** RAS

```rust
pub struct LibraryInfo {
    pub id: Id<LibraryPalette>,
    pub name: PaletteName,
    pub len: u16,
}
```

### type:ScreenSample

- **Owner:** PXL

The value the boundary reads from a screen and gives to `cmd:color.pick_screen`. The core never reads a screen (§8).

```rust
pub enum ScreenSource {
    AppWindow,   // the last frame this application presented in its own window, including panels and the canvas
    Desktop,     // any pixel of the user's desktop, including other applications
}

pub struct ScreenSample {
    pub source: ScreenSource,
    pub rgba: Rgba8,
}
```

## 3. Colour selector popup (REQ-PXL-960)

The popup opens from a click on the foreground or background swatch of `ui:panel.color` (`frontend/panels/colour.md`). It has a model strip, the sliders of the
chosen model, a hex field, an alpha slider and a colour wheel, and it sends only `cmd:color.set_foreground` or `cmd:color.set_background`; it adds no command.

**Models offered (decision).** Rgba sprite: `Rgb`, `Hsv`, `Hsl`. Grayscale sprite: `Gray`, `Rgb`, `Hsv`, `Hsl`. Indexed sprite: `Index` only, because a colour of an Indexed
sprite is a palette index (`colour.md` §2, ADR-0453) and a colour that is not in the palette is added with the warning icon of §4. The reference page names RGB and HSB
sliders; HSL, Gray and Index are decisions taken from the release notes and the tab names the application shows.

**Conversions (decision, pure and exact).** Let `r`, `g`, `b` be the channels as reals in `[0, 1]` (the 8-bit value divided by 255), `M = max(r, g, b)`, `m = min(r, g, b)`,
`C = M - m`. The hue in degrees is `0` when `C = 0`, else `60 * (((g - b) / C) mod 6)` when `M = r`, `60 * ((b - r) / C + 2)` when `M = g`, `60 * ((r - g) / C + 4)` when `M = b`.
HSV: `V = M`, `S = 0` when `M = 0` else `C / M`. HSL: `L = (M + m) / 2`, `S = 0` when `C = 0` else `C / (1 - |2L - 1|)`. The inverse is the standard sextant
construction with `C = V * S` (HSV) or `C = (1 - |2L - 1|) * S` (HSL). The inverse result is rounded to the 8-bit channel by `floor(x * 255 + 0.5)` clamped to 0..=255, on IEEE
doubles with the float rule of `mechanical-forms.md` section 2. The functions are `colour.hsv_of_rgb`, `colour.rgb_of_hsv`, `colour.hsl_of_rgb` and `colour.rgb_of_hsl`.

**Slider rules.**

1. A slider change recomputes the other models from the stored `ColourSelectorState`, not from the rounded 8-bit colour, so a drag of saturation to 0 and back restores the hue.
2. Each committed change (pointer release, Enter in a field, a key step) sends exactly one command for the slot of the popup, with `PixelValue::Rgba` carrying the converted colour and
   the alpha of the slider; a drag sends no command until its release, and the swatch previews the value meanwhile.
3. The colour wheel is a disc of hue (the angle) and saturation (the radius) for the model `Hsv` or `Hsl` with the value or lightness slider beside it. A press inside the disc sets hue and
   saturation from its position, a press outside the disc is ignored. The wheel is drawn from the same conversion functions.
4. `Gray` sends `PixelValue::Gray`; `Index` sends `PixelValue::Indexed` with the sprite id, so the rules of `cmd:color.set_foreground` apply to both.

### REQ-PXL-960 — Colour selector popup

- **Statement:** The colour selector converts between RGB, HSV and HSL exactly as §3 states, keeps the hue of a grey while it is edited, and each committed change sends one colour command for its slot.
- **Priority:** must

#### AC-PXL-960.1 — Round trip of the models

- **Criterion:** For 100,000 random 8-bit RGB colours, converting to HSV and back and converting to HSL and back returns the colour unchanged in every channel, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rgba8,
        holds(colour.rgb_of_hsv(colour.hsv_of_rgb(C)) == C and colour.rgb_of_hsl(colour.hsl_of_rgb(C)) == C)).
evidence := sampled(gen.RgbaColour, 100000).
```

#### AC-PXL-960.2 — Fixed conversions

- **Criterion:** Pure red `(255, 0, 0)` is hue 0, saturation 100, value 100 in HSV and hue 0, saturation 100, lightness 50 in HSL; mid grey `(128, 128, 128)` has saturation 0; and HSV `(120, 100, 100)` is `(0, 255, 0)`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(colour.hsv_of_rgb(Rgba8(255, 0, 0, 255)) == Hsv(0.0, 1.0, 1.0)
              and colour.hsl_of_rgb(Rgba8(255, 0, 0, 255)) == Hsl(0.0, 1.0, 0.5)
              and colour.saturation_percent(Rgba8(128, 128, 128, 255)) == 0
              and colour.rgb_of_hsv(Hsv(120.0, 1.0, 1.0)) == Rgba8(0, 255, 0, 255)).
evidence := concrete.
```

#### AC-PXL-960.3 — One command per commit and the hue of a grey

- **Criterion:** With the popup open on the foreground slot of an RGBA sprite, dragging the saturation slider from 40 to 0 and releasing sends exactly one `cmd:color.set_foreground` and no command during the drag; the hue slider still shows the hue it had before the drag; dragging saturation back to 40 and releasing restores the colour it had before, zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.color"), rgba_sprite(), foreground(Rgba(Rgba8(200, 80, 80, 255))), popup("ui:control.colour.selector", model("Hsv"))].
do := [drag(slider("saturation"), from(40), to(0)), release(), drag(slider("saturation"), from(0), to(40)), release()].
expect := [envelopes_during_drag == 0, envelopes_per_release == 1, hue_slider_after_first_release == hue_slider_before, foreground_after_second_release == foreground_before].
```

## 4. Warning icon: colour not in the palette (REQ-PXL-961)

`ui:control.colour.not_in_palette` is an icon button beside the swatch of a slot in `ui:panel.color` and in the popup. It is shown when `colour.in_palette(Palette, Colour)` is
false for the slot's colour, and only for a sprite whose mode is Rgba or Grayscale (every colour of an Indexed sprite is an index of the palette). `colour.in_palette` holds when some entry
of the palette has the same four channels as the colour; a Gray colour is compared as `(v, v, v, a)` (`colour.gray_to_rgba`, `raster/colour-modes.md`). The comparison is exact and ignores the
entry's name. The click sends `cmd:palette.add` with `target = PaletteTarget::Sprite`, `at = None`, the colour as `rgba` and `name = None` (`raster/palette.md`), which appends the colour. When the
palette already has 256 entries the command is refused with `err:palette.size_limit` and the icon stays; the refusal is shown as a notification. After a successful add the icon is no longer shown, because the
colour is now in the palette. The tooltip reads "Color not in palette. Click to add it." and the accessible name reads "Foreground colour is not in the palette, add it" (or "Background").

### REQ-PXL-961 — Not-in-palette warning

- **Statement:** The warning icon of a slot is shown exactly when the slot's colour is not an entry of the palette of an Rgba or Grayscale sprite, and its click appends that colour to the palette with one `cmd:palette.add`.
- **Priority:** must

#### AC-PXL-961.1 — Visibility rule

- **Criterion:** For 1,000 random palettes, colours and sprite modes, the icon is shown if and only if the mode is Rgba or Grayscale and no palette entry equals the colour in all four channels (Gray compared as `(v, v, v, a)`).
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_colour_palette_case,
        holds(colour.warning_shown(colour_mode(K), palette(K), colour(K))
              == (colour.mode_is_free(colour_mode(K)) and (\+ array.any(entries(palette(K)), E => rgba(E) == colour.as_rgba(colour(K))))))).
evidence := sampled(gen.ColourPaletteCase, 1000).
```

#### AC-PXL-961.2 — Click adds the colour

- **Criterion:** With an RGBA sprite whose palette has 31 entries and a foreground colour `(12, 34, 56, 255)` that is not among them, a click on the icon sends one `cmd:palette.add` with `at: None` and that colour, the palette then has 32 entries with the colour last, and the icon is gone; with a palette of 256 entries the click returns `palette.size_limit`, the palette is unchanged and the icon stays.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [rgba_sprite(), palette_entries(31), foreground(Rgba(Rgba8(12, 34, 56, 255))), panel("ui:panel.color")].
do := [click("ui:control.colour.not_in_palette"), fill_palette_to(256), set_foreground(Rgba(Rgba8(1, 2, 3, 255))), click("ui:control.colour.not_in_palette")].
expect := [first_envelope == cmd:palette.add(target(Sprite()), at(None()), rgba(Rgba8(12, 34, 56, 255)), name(None())), palette_len_after_first == 32, last_entry_after_first == Rgba8(12, 34, 56, 255), icon_shown_after_first == false, second_result == Err("palette.size_limit"), palette_len_after_second == 256, icon_shown_after_second == true].
```

## 5. Palette gradient (REQ-PXL-962)

### Additions to the enum of the palette namespace

The variants `Gradient` and `ApplyLibrary` are added to `PaletteCommand` in `raster/palette.md` §6.5; their sections are here.

### cmd:palette.gradient — Fill the entries between two indices with a gradient

- **Satisfies:** REQ-PXL-962
- **Gating:** REQ-PXL-962
- **Effects:** none
- **Limits:** none
- **Payload:** `PaletteGradient { project: Id<Project>, target: PaletteTarget, from: PaletteIndex, to: PaletteIndex, space: GradientSpace }`. `from` and `to` may be given in either order: let `lo` be the smaller and `hi` the larger of the two indices, and `d = hi - lo`.
- **Result:** `{ changed: u16 }`, the number of entries written (`d - 1`).
- **Errors:** err:palette.library_not_found, err:sprite.not_found, err:palette.index_out_of_range, err:palette.gradient_range
- **Undo:** Undoable as one document revision (PER); every pixel that uses a changed index changes colour in the same revision, and no index moves. For a library palette (`PaletteTarget::Library`) the step is a `ProjectEdit` (`persistence/history-undo.md` §2.1) on the project stack.
- **Surfaces:** UI: `ui:control.palettes.gradient` (the Gradient entry of the palette's menu, enabled when the selection holds at least two palette entries; it uses the smallest and the largest selected index and the model of the choice RGB or HSL); MCP tool `palette.gradient`; CLI `eidovra palette gradient`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Target == Library(L) and \+ palette.library_exists(State, L)` | `err:palette.library_not_found` | `AC-RAS-022.4` |
| 2 | `Target == Sprite(D, S) and \+ sprite.known(State, S)` | `err:sprite.not_found` | `AC-RAS-022.4` |
| 3 | `colour.index_value(From) >= palette.length(State, Target) or colour.index_value(To) >= palette.length(State, Target)` | `err:palette.index_out_of_range` | `REQ-PXL-962` |
| 4 | `palette.gradient_span(From, To) < 2` | `err:palette.gradient_range` | `REQ-PXL-962`, `AC-PXL-962.3` |
| 5 | `true` | `ok(palette.gradient_state(State, Target, From, To, Space), palette.gradient_result(From, To), [])` | `REQ-PXL-962`, `AC-PXL-962.1` |

`palette.gradient_span(From, To)` is the absolute difference of the two index values. A span of 0 or 1 has no entry between the ends, so it is refused rather than reported as a no-op. The target rows follow the order of `cmd:palette.edit`; the command writes colours only (no remap rows, as `cmd:palette.edit`).

**Semantics (decisions; the reference editor's formulas are not documented).** Entries `lo` and `hi`, every entry outside `lo..=hi` and every entry name are unchanged. For `k` from 1 to `d - 1`, the entry at `lo + k` takes:

- `Rgb`: each channel, alpha included, `(c_lo * (d - k) + c_hi * k + d / 2) / d` in integer arithmetic (rounded half up; all operands non-negative).
- `Hsl`: the endpoints are converted by `colour.hsl_of_rgb` (§3). Saturation and lightness are interpolated linearly with `t = k / d`. The hue goes the shorter way round the circle: with `h = (h_hi - h_lo)` reduced to `(-180, 180]` degrees, the hue is `h_lo + h * t` reduced to `[0, 360)`; a difference of exactly 180 goes in the increasing direction. When one endpoint has saturation 0 its hue is replaced by the other endpoint's hue, so a grey to colour gradient does not sweep through hues; when both have saturation 0 the hue is 0. The result is converted back by `colour.rgb_of_hsl`, with alpha interpolated as in `Rgb`.

```noema palette.gradient
def palette.gradient_span :: palette_index -> palette_index -> int.
palette.gradient_span(From, To) :=
    ( colour.index_value(From) > colour.index_value(To)
      -> colour.index_value(From) - colour.index_value(To)
    ; colour.index_value(To) - colour.index_value(From) ).

def palette.gradient_channel :: int -> int -> int -> int -> int.
palette.gradient_channel(C0, C1, D, K) := (C0 * (D - K) + C1 * K + D / 2) / D.
```

### REQ-PXL-962 — Palette gradient

- **Statement:** `cmd:palette.gradient` writes the `d - 1` entries between two palette indices by the interpolation of §5 in RGB or HSL, changes no other entry, no name and no index, and refuses a span below 2.
- **Priority:** must

#### AC-PXL-962.1 — Only the interior changes

- **Criterion:** For 500 random palettes, index pairs (in either order) with a span of at least 2, and both spaces, every entry outside `lo + 1 ..= hi - 1` equals its value before the command, the palette length and every entry name are unchanged, and each `Rgb` interior channel equals `(c_lo * (d - k) + c_hi * k + d / 2) / d`, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_palette_gradient_case,
        holds(palette.length(palette.gradient_state(state(K), target(K), from(K), to(K), space(K)), target(K)) == palette.length(state(K), target(K)))
        & all(I, int,
            holds(I >= 0 and I < palette.length(state(K), target(K)))
            => (holds(name(array.at(entries(palette.of(palette.gradient_state(state(K), target(K), from(K), to(K), space(K)), target(K))), I)) == name(array.at(entries(palette.of(state(K), target(K))), I)))
                & (holds(I =< palette.gradient_lo(from(K), to(K)) or I >= palette.gradient_hi(from(K), to(K)))
                   => holds(array.at(entries(palette.of(palette.gradient_state(state(K), target(K), from(K), to(K), space(K)), target(K))), I) == array.at(entries(palette.of(state(K), target(K))), I)))))
        & (holds(space(K) == Rgb())
           => all(J, int,
               holds(J > palette.gradient_lo(from(K), to(K)) and J < palette.gradient_hi(from(K), to(K)))
               => holds(r(rgba(array.at(entries(palette.of(palette.gradient_state(state(K), target(K), from(K), to(K), space(K)), target(K))), J)))
                        == palette.gradient_channel(r(rgba(array.at(entries(palette.of(state(K), target(K))), palette.gradient_lo(from(K), to(K))))),
                                                    r(rgba(array.at(entries(palette.of(state(K), target(K))), palette.gradient_hi(from(K), to(K))))),
                                                    palette.gradient_span(from(K), to(K)),
                                                    J - palette.gradient_lo(from(K), to(K))))))).
evidence := sampled(gen.PaletteGradientCase, 500).
```

#### AC-PXL-962.2 — Fixed midpoints

- **Criterion:** A gradient over three entries whose ends are `(255, 0, 0, 255)` and `(0, 0, 255, 255)` writes `(128, 0, 128, 255)` in `Rgb` and `(255, 0, 255, 255)` in `Hsl` (the hue goes the short way, through 300 degrees).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(colour.gradient_entry(Rgb(), Rgba8(255, 0, 0, 255), Rgba8(0, 0, 255, 255), 2, 1) == Rgba8(128, 0, 128, 255)
              and colour.gradient_entry(Hsl(), Rgba8(255, 0, 0, 255), Rgba8(0, 0, 255, 255), 2, 1) == Rgba8(255, 0, 255, 255)).
evidence := concrete.
```

#### AC-PXL-962.3 — Spans below 2 are refused

- **Criterion:** For indices `(5, 5)` and `(5, 6)` and `(6, 5)` the command returns `palette.gradient_range` and the palette is unchanged; for `(5, 7)` it succeeds and changes exactly one entry, the one at index 6.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(palette.gradient_span(PaletteIndex(5), PaletteIndex(5)) < 2 and palette.gradient_span(PaletteIndex(5), PaletteIndex(6)) < 2
              and palette.gradient_span(PaletteIndex(6), PaletteIndex(5)) < 2 and palette.gradient_span(PaletteIndex(5), PaletteIndex(7)) == 2).
evidence := concrete.
```

#### AC-PXL-962.4 — The dialog sends one command

- **Criterion:** With entries 3 and 9 selected in `ui:panel.palettes`, choosing Gradient and then HSL sends one `cmd:palette.gradient` with `from: 3`, `to: 9` and `space: Hsl`, and the five entries 4 to 8 change; with one entry selected the Gradient entry is disabled and sends nothing.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.palettes"), palette_entries(16), selection(palette_entries([3, 9]))].
do := [click("ui:control.palettes.gradient"), choose("Hsl")].
expect := [envelopes_sent == 1, envelope == cmd:palette.gradient(from(PaletteIndex(3)), to(PaletteIndex(9)), space(Hsl())), entries_changed == [4, 5, 6, 7, 8], gradient_entry_enabled_with_one_selected == false].
```

## 6. Palette presets (REQ-PXL-963)

A preset is a palette of the project's palette library (`LibraryPalette`, `raster/palette.md` §6; `cmd:palette.library_create` saves one). The release notes add a pin icon and a reload
button to the reference editor's preset list; in Eidovra the list is the library, so:

- **List.** `qry:palette.library` returns the library palettes in the order of §6.1, and the Presets list of `ui:control.palettes.presets` shows them, pinned ones first (the pin is a user preference,
  decision below).
- **Apply.** Choosing a preset sends `cmd:palette.apply_library` for the sprite palette.
- **Pin.** The pin icon of a row toggles the id in the user preference `general.pinned_palette_presets` (a list of `pal_` ids, `part-d-preferences.md` §1.1) through `cmd:prefs.set`. A pin never changes the library or the
  project store, so it is not in any document and is not undone with the document. A pinned id that is no longer in the library is ignored by the list and is dropped by the next toggle.
- **Reload.** The Reload button repeats `qry:palette.library` and redraws the list, so a library palette created by another session, an agent or a branch merge appears. It sends no command.
- **Source of presets.** The reference editor's presets are palette files in a user folder, which Reload rescans. In Eidovra, presets are the project's palette library only (decided by the owner 2026-12-12 as recommended): palette files of a user folder are not part of presets, no folder grant and no directory-list effect exists for them, and Reload re-reads the library and nothing else. A palette file reaches the library through `cmd:palette.import` (a file the user picks) followed by `cmd:palette.library_create`.

### qry:palette.library — List the library palettes

- **Satisfies:** REQ-PXL-963
- **Gating:** REQ-PXL-963
- **Limits:** none
- **Parameters:** `{ project: Id<Project> }`.
- **Result:** `Vector<LibraryInfo>` sorted by the name bytes, then by the id.
- **Errors:** err:project.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.known(State, Project)` | `err:project.not_found` | `REQ-PXL-963` |
| 2 | `true` | `ok(palette.library_infos(State, Project))` | `REQ-PXL-963`, `AC-PXL-963.1` |

`palette.library_infos` lists one `LibraryInfo` per library palette of the project, sorted as the Result line states. The query changes no state.

### cmd:palette.apply_library — Replace a palette by a library palette

- **Satisfies:** REQ-PXL-963
- **Gating:** REQ-PXL-963
- **Effects:** none
- **Limits:** none
- **Payload:** `PaletteApplyLibrary { project: Id<Project>, target: PaletteTarget, source: Id<LibraryPalette> }`. `target` is a sprite palette; a `Library` target is refused by row 1 (a library palette is copied with `cmd:palette.library_create`).
- **Result:** `{ map: PaletteIndexMap }`, the map of `apply_import` (`raster/palette.md` §8.6).
- **Errors:** err:palette.library_not_found, err:palette.not_a_sprite_target, err:sprite.not_found, err:palette.entry_in_use, err:palette.entry_is_transparent, err:raster.index_unmapped, err:raster.tile_limit_exceeded, err:override.palette_remap_invalid, err:raster.mode_mismatch, err:sprite.buffer_set_mismatch, err:palette.remap_too_large
- **Undo:** Undoable as one document revision (PER). For a library palette (`PaletteTarget::Library`) the step is a `ProjectEdit` (`persistence/history-undo.md` §2.1) on the project stack.
- **Surfaces:** UI: `ui:control.palettes.presets` (choose a preset); MCP tool `palette.apply_library`; CLI `eidovra palette apply-library`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `palette.target_is_library(Target)` | `err:palette.not_a_sprite_target` | `REQ-PXL-963` |
| 2 | `\+ palette.library_exists(State, Source)` | `err:palette.library_not_found` | `AC-RAS-022.4` |
| 3 | `\+ sprite.known(State, palette.target_sprite(Target))` | `err:sprite.not_found` | `AC-RAS-022.4` |
| 4 | `palette.remap_exceeds_bounds(State, Target)` | `err:palette.remap_too_large` | `REQ-RAS-021` |
| 5 | `palette.apply_drops_used_index(State, Target, Source)` | `err:palette.entry_in_use` | `AC-RAS-021.5`, `AC-RAS-021.8` |
| 6 | `palette.apply_drops_transparent(State, Target, Source)` | `err:palette.entry_is_transparent` | `AC-RAS-021.5`, `AC-RAS-021.10` |
| 7 | `palette.remap_unmapped(State, Target, apply_import(Target, Source))` | `err:raster.index_unmapped` | `REQ-RAS-021` |
| 8 | `palette.remap_tile_limit(State, Target, apply_import(Target, Source))` | `err:raster.tile_limit_exceeded` | `REQ-RAS-021` |
| 9 | `palette.buffer_mode_differs(State, Target)` | `err:raster.mode_mismatch` | `REQ-RAS-021`, `AC-RAS-021.4` |
| 10 | `palette.buffer_set_mismatch(State, Target, apply_import(Target, Source))` | `err:sprite.buffer_set_mismatch` | `REQ-RAS-021` |
| 11 | `palette.payload_map_invalid(apply_import(Target, Source))` | `err:override.palette_remap_invalid` | `REQ-RAS-021` |
| 12 | `true` | `ok(palette.applied_state(State, Target, Source), palette.apply_result(State, Target, Source), [])` | `REQ-PXL-963`, `AC-PXL-963.2` |

The command is `cmd:palette.import` with the entries of a library palette in place of parsed file bytes: the replacement, the checks of `raster/palette.md` §8.6 and the remap of §8.4 are the same, and the entry names are copied with the colours. The checks of §8.6 are skipped for a sprite in Rgba or Grayscale mode (§8.4.1), which the predicates test.

### REQ-PXL-963 — Palette presets

- **Statement:** The preset list is the library palettes sorted by name bytes then id, applying a preset replaces the sprite palette exactly as an import of the same entries, pinning changes only the user preference, and Reload sends no command.
- **Priority:** must

#### AC-PXL-963.1 — List order

- **Criterion:** For 300 random libraries, `qry:palette.library` returns every library palette once, sorted by name bytes then id, with `len` equal to the entry count, and the list is unchanged by 10 repeated calls (Reload sends no command).
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_palette_library_case,
        holds(case(qry:palette.library(project(K), state(K)),
                   [ Ok(R) => array.len(R) == map.size(palettes(libraries(map.get(projects(project(state(K))), project(K)))))
                              and palette.library_sorted(R)
                   , Err(_) => false ]))).
evidence := sampled(gen.PaletteLibraryCase, 300).
```

#### AC-PXL-963.2 — Apply equals import of the same entries

- **Criterion:** For 300 random sprites and library palettes, the sprite palette after `cmd:palette.apply_library` equals the library palette's entries, names included, and the returned index map equals `apply_import(p_old, p_new)` of `raster/palette.md` §8.6, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_palette_apply_case,
        holds(palette.of(palette.applied_state(state(K), target(K), source(K)), target(K)) == palette(palette.library_palette(state(K), source(K)))
              and palette.apply_map(state(K), target(K), source(K)) == apply_import(palette.of(state(K), target(K)), palette(palette.library_palette(state(K), source(K)))))).
evidence := sampled(gen.PaletteApplyCase, 300).
```

#### AC-PXL-963.3 — Pin and reload

- **Criterion:** Pinning preset `pal_a` sends one `cmd:prefs.set` for `general.pinned_palette_presets` and no palette command, and the list shows it first; a preset created by `cmd:palette.library_create` after the list was shown appears after Reload, which sends no envelope.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.palettes"), library_palettes(3), control("ui:control.palettes.presets")].
do := [click(pin("pal_a")), create_library_palette_elsewhere(), click(reload())].
expect := [envelope_after_pin == cmd:prefs.set(key("general.pinned_palette_presets")), palette_envelopes_after_pin == 0, first_row_after_pin == "pal_a", rows_after_reload == 4, envelopes_on_reload == 0].
```

## 7. Copy palette colours as hex (REQ-PXL-964)

The Copy hex action of the palette panel (context menu row of `ui:panel.palettes`, and `Mod+C` while the swatch grid has the focus) copies the colours of the selected palette entries to the system clipboard as text:
one `panel.hex_text` per entry (`#RRGGBB`, with `AA` appended when the alpha is not 255), in ascending index order, separated by a line feed, with no trailing line feed. One entry gives one line with no
line feed. With no entry selected the focused entry is copied. The text goes through the local action `CopyText` (`frontend/panels/common.md` §6) and `Effect::Clipboard`; it sends no command and changes no document.

```noema panel.hex_copy
def panel.hex_lines :: array(rgba8) -> int -> str.
panel.hex_lines(Cs, I) :=
    ( I >= array.len(Cs) -> ""
    ; ( I == array.len(Cs) - 1
        -> panel.hex_text(array.at(Cs, I))
      ; str.concat(str.concat(panel.hex_text(array.at(Cs, I)), "\n"), panel.hex_lines(Cs, I + 1)) ) ).
```

### REQ-PXL-964 — Copy as hex

- **Statement:** Copy hex puts the hex text of the selected palette entries on the clipboard, one line per entry in ascending index order, and sends no command.
- **Priority:** must

#### AC-PXL-964.1 — Text of the copy

- **Criterion:** Copying the colours `(107, 79, 58, 255)` and `(242, 235, 221, 128)` gives the text `#6B4F3A` and `#F2EBDD80` joined by one line feed; a single colour gives its one line with no line feed; for 500 random colour lists the text has one line per colour, each equal to `panel.hex_text` of the colour, and `panel.hex_parse` of each line returns the colour.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(panel.hex_lines([Rgba8(107, 79, 58, 255), Rgba8(242, 235, 221, 128)], 0) == "#6B4F3A\n#F2EBDD80"
              and panel.hex_lines([Rgba8(107, 79, 58, 255)], 0) == "#6B4F3A")
    & all(L, array(rgba8),
        holds(array.len(L) >= 1)
        => (holds(str.line_count(panel.hex_lines(L, 0)) == array.len(L))
            & all(I, int,
                holds(I >= 0 and I < array.len(L))
                => holds(str.line_at(panel.hex_lines(L, 0), I) == panel.hex_text(array.at(L, I))
                         and panel.hex_parse(str.line_at(panel.hex_lines(L, 0), I)) == Some(array.at(L, I)))))).
evidence := [concrete, sampled(gen.RgbaList, 500)].
```

#### AC-PXL-964.2 — No command

- **Criterion:** Selecting entries 2 to 5 and choosing Copy hex puts four lines on the clipboard and sends zero envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.palettes"), palette_entries(16), selection(palette_entries([2, 3, 4, 5]))].
do := [choose("Copy hex")].
expect := [clipboard_line_count == 4, envelopes_sent == 0].
```

## 8. Palette view options (REQ-PXL-965)

The reference editor's preferences page offers the option "Draw palette separation" (S-PREFS); the swatch size and the separation width are decisions (the Color Bar page is silent). The panel header of
`ui:panel.palettes` has `ui:control.palettes.view_options`, a popup with two fields that write the user preferences of `part-d-preferences.md` §1.1:

| Preference | Range | Default | Meaning |
|---|---|---|---|
| `general.palette_swatch_size` | one of 8, 12, 16, 24, 32 (px) | 16 | the drawn side of a swatch |
| `general.palette_separation_px` | 0 to 8 (px) | 2 | the gap between swatches when `general.draw_palette_separation` is on |
| `general.draw_palette_separation` | bool | on | when off the gap is 0 whatever `palette_separation_px` says |

The grid has as many columns as fit the body: `C = max(1, (body width - 16 + gap) / pitch)`, the left and right margins being the body's content inset `ds.content_inset` (8, `frontend/design-system/tokens.md` section 4.1, WG-6997; the left margin was 16, off the content line of the panel's text). The pitch is `size + gap` and the swatch of index `n` is at `x = 8 + (n mod C) * pitch`, `y = 32 + (n / C) * pitch` from the top left of the body (below the header row, which is `ds.space.xs` from the body's top, and `ds.space.xs` under it), so the defaults (16 and 2) give the pitch 18 of `frontend/panels/palettes.md` REQ-UI-385. The hit rectangle of a swatch is the larger of the swatch and the 22 px rectangle of `common.md` §9.1, and the hit rule there resolves overlaps. The options are view settings; they send `cmd:prefs.set` and no palette command.

```noema palette.view
def palette.view_gap :: bool -> int -> int.
palette.view_gap(Draw, Sep) := ( Draw -> Sep ; 0 ).

def palette.view_columns :: int -> int -> int -> int.
palette.view_columns(Size, Gap, BodyW) := max(1, (BodyW - 2 * ds.content_inset + Gap) / (Size + Gap)).

def palette.view_swatch_x :: int -> int -> int -> int -> int.
palette.view_swatch_x(Size, Gap, Cols, N) := ds.content_inset + (N rem Cols) * (Size + Gap).

def palette.view_swatch_y :: int -> int -> int -> int -> int.
palette.view_swatch_y(Size, Gap, Cols, N) := 32 + (N / Cols) * (Size + Gap).
```

### REQ-PXL-965 — Swatch size and separation

- **Statement:** The palette grid is laid out from the swatch size and the separation preferences by the rule of §8, and the defaults reproduce the 18 px pitch.
- **Priority:** must

#### AC-PXL-965.1 — Geometry

- **Criterion:** For each of the 5 sizes, separations 0 to 8, both values of the draw flag, 1 to 32 columns, over 256 indices, the swatch position equals the formula of §8 with the gap `0` when the flag is off, zero differences; the defaults give `x = 8 + (n mod C) * 18` and `y = 32 + (n / C) * 18`, and for the defaults `C` is `max(1, (body width - 14) / 18)`, so the last swatch of a row ends at least 8 px inside the body.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Size, one_of(int, [8, 12, 16, 24, 32]), all(Sep, range(int, 0, 8), all(Cols, range(int, 1, 32), all(N, range(int, 0, 255),
        holds(palette.view_swatch_x(Size, palette.view_gap(false, Sep), Cols, N) == 8 + (N rem Cols) * Size
                 and palette.view_swatch_x(Size, palette.view_gap(true, Sep), Cols, N) == 8 + (N rem Cols) * (Size + Sep)
                 and palette.view_swatch_y(Size, palette.view_gap(true, Sep), Cols, N) == 32 + (N / Cols) * (Size + Sep)))))).
evidence := exhaustive.
```

#### AC-PXL-965.2 — Options write preferences only

- **Criterion:** Choosing size 24 and separation 4 in the popup sends two `cmd:prefs.set` for `general.palette_swatch_size` and `general.palette_separation_px` and no palette command, and the swatch of index 17 then lies at `x = 8 + 1 * 28 = 36`, `y = 32 + 1 * 28 = 60`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.palettes"), palette_entries(32), control("ui:control.palettes.view_options")].
do := [choose(swatch_size(24)), choose(separation(4))].
expect := [envelope_keys == ["general.palette_swatch_size", "general.palette_separation_px"], palette_envelopes == 0, swatch_x(17) == 36, swatch_y(17) == 60].
```

## 9. Colour pick from outside the sprite (REQ-PXL-966)

The reference editor can pick a colour from the desktop with the eyedropper, including outside its own window (release notes of an early beta and of a point release). Reading the pixels of other applications is a
platform capability and a security matter: it needs a screen-capture permission on some systems, is impossible in a browser, and lets a program see what the user sees. The owner decided on 2026-12-12 (as recommended): the desktop source exists on native hosts only, on a user gesture, behind the preference `color.pick_desktop` (default off), never in the browser and never by an agent. The specification has two sources:

- **`AppWindow` (the in-app fallback; specified and available on every host).** The pointer in the pick mode of `ui:control.colour.pick_screen` samples the last frame that Eidovra presented in its own window, so the
  user can pick a colour from a panel, a swatch, a reference image or the canvas, anywhere in the window. The boundary reads one pixel of its own presented frame (`Effect::SampleWindowPixel`, PLAT, ADR-1273; the request is `WindowPixelRequest { x, y }`, the answer `WindowPixelOutput::Sampled(Rgba8)`), which reveals nothing the application does not already draw.
- **`Desktop` (native hosts, behind a preference).** A pixel of the user's desktop outside the application, read through the host's screen-capture permission by `Effect::SampleDesktopPixel` (PLAT, ADR-1273, a variant of the `Effect` enum next to `Effect::SampleWindowPixel`). `cmd:color.pick_screen` accepts it only when `colour.desktop_pick_allowed(State)` holds, and that predicate is true exactly when all of these hold: the preference `color.pick_desktop` is on; the capability `CAP-PLAT-DESKTOP-PICK` (`platforms/capability-matrix.md`) is `Available` in the capability report; and the host is native (the capability is `Unavailable` with `Refuse` in the browser, so the third condition follows from the second). The default of the preference is off, so a fresh profile refuses `Desktop` with `err:color.screen_source_unavailable`.
- **The Desktop branch of the pick mode.** When `colour.desktop_pick_allowed` holds, the pick control of §9 offers a second option, "Desktop", beside the default window pick (the drop-down of the pick button). Choosing it and then pressing the button starts one user gesture: the UI issues the effect `Effect::SampleDesktopPixel(DesktopPixelRequest { })` (an interactive request: the platform lets the user click one point of the desktop, by an overlay or the operating system's picker, and returns the colour under it), and the answer `DesktopPixelOutput::Sampled(Rgba8)` becomes the `rgba` of a `ScreenSample` of source `Desktop` in one `cmd:color.pick_screen`; `DesktopPixelOutput::Cancelled` (Escape, or a second press of the button) sends nothing. A permission refusal by the operating system is `err:platform.capability_unavailable` (capability `CAP-PLAT-DESKTOP-PICK`), shown as a notification, and sends no command. Exactly one pixel is read per gesture; no image is kept, saved or sent; the pick never repeats without a new gesture.
- **Never by an agent.** No MCP tool and no CLI command exists for `cmd:color.pick_screen`, and the command refuses a `Desktop` sample whose actor is not the interactive user actor with `err:color.screen_source_unavailable` (table row 1). A script or an SDK actor can therefore never read a desktop pixel.

### Addition to the enum of the color namespace

The variant `PickScreen { sample: ScreenSample, slot: ColourSlot }` is added to `ColorCommand` in `colour.md` §6.

### cmd:color.pick_screen — Set a slot colour from a screen sample

- **Satisfies:** REQ-PXL-966, REQ-PXL-035
- **Gating:** REQ-PXL-035, REQ-PXL-966
- **Effects:** none
- **Limits:** none
- **Payload:** `ColorPickScreen { sample: ScreenSample, slot: ColourSlot }`. The boundary reads the pixel and fills `sample`; the core never reads a screen.
- **Result:** `ColorState` after the change.
- **Errors:** err:color.screen_source_unavailable
- **Undo:** Not undoable (session state, as `cmd:color.set_foreground`).
- **Surfaces:** UI: `ui:control.colour.pick_screen` (the pick button of the popup and of `ui:panel.color`, held key none by default); no MCP tool and no CLI command (an agent never reads a screen: a `Desktop` sample from a non-user actor is refused).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `colour.screen_source_refused(State, Actor, Sample)` | `err:color.screen_source_unavailable` | `REQ-PXL-966`, `AC-PXL-966.2`, `AC-PXL-966.4` |
| 2 | `true` | `ok(colour.picked_state(State, Sample, Slot), colour.state(colour.picked_state(State, Sample, Slot)), [])` | `REQ-PXL-966`, `AC-PXL-966.1` |

`colour.screen_source_refused` holds when the source of `Sample` is `Desktop` and either `colour.desktop_pick_allowed(State)` is false (the preference `color.pick_desktop` is off or `CAP-PLAT-DESKTOP-PICK` is not `Available`) or `Actor` is not the interactive user actor. `colour.picked_state` stores `PixelValue::Rgba(rgba(Sample))` in the slot exactly as `cmd:color.set_foreground` or `cmd:color.set_background` stores an RGBA colour (no conversion here; the boundary converts at payload build, `colour.md` §5).

### REQ-PXL-966 — Pick from outside the sprite

- **Statement:** `cmd:color.pick_screen` stores an `AppWindow` sample in the named slot as an RGBA colour, never reads a screen itself, and stores a `Desktop` sample the same way only when `colour.desktop_pick_allowed` holds and the actor is the interactive user; otherwise it refuses it with `err:color.screen_source_unavailable`.
- **Priority:** must

#### AC-PXL-966.1 — Window sample stored

- **Criterion:** For 500 random `AppWindow` samples and both slots, the command succeeds and the slot holds `PixelValue::Rgba` of the sample, the other slot is unchanged, zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_screen_pick_case,
        holds(source(sample(K)) == AppWindow())
        => holds(case(cmd:color.pick_screen(sample(K), slot(K), state(K)), [Ok(S) => colour.slot_value(S, slot(K)) == Rgba(rgba(sample(K))) and colour.slot_value(S, colour.other_slot(slot(K))) == colour.slot_value(state(K), colour.other_slot(slot(K))), Err(_) => false]))).
evidence := sampled(gen.ScreenPickCase, 500).
```

#### AC-PXL-966.2 — Desktop sample refused

- **Criterion:** With `colour.desktop_pick_allowed` false (the preference `color.pick_desktop` off, which is the default, or the capability not `Available`, including every browser state), a `Desktop` sample returns `color.screen_source_unavailable` and the colour state is unchanged.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_screen_pick_case,
        holds(source(sample(K)) == Desktop() and (\+ colour.desktop_pick_allowed(state(K))))
        => holds(cmd:color.pick_screen(sample(K), slot(K), state(K)) == Err("color.screen_source_unavailable"))).
evidence := sampled(gen.ScreenPickCase, 500).
```

#### AC-PXL-966.4 — Desktop sample on a native host, and never by an agent

- **Criterion:** With `color.pick_desktop` on and `CAP-PLAT-DESKTOP-PICK` `Available`, one pick gesture issues exactly one `Effect::SampleDesktopPixel` and, on `Sampled`, exactly one `cmd:color.pick_screen` with source `Desktop` and that colour, and the slot holds it as `PixelValue::Rgba`; `Cancelled` sends no command; a second gesture is needed for a second pixel. With the capability `Unavailable` (every browser state) the option "Desktop" is absent. The same command from an agent session or script actor returns `color.screen_source_unavailable` with the state unchanged even with the preference on. 100 of 100 generated cases.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(100, "preference on or off", "capability Available or Unavailable", "user or agent actor", "Sampled or Cancelled")].
do := [click("ui:control.colour.pick_screen"), choose("Desktop"), press("ui:control.colour.pick_screen")].
expect := [effects_issued_per_gesture == 1, command_envelopes_on_sampled == 1, command_envelopes_on_cancelled == 0, desktop_option_absent_when_unavailable == true, agent_desktop_sample_refused == true].
```

#### AC-PXL-966.3 — The pick mode samples the window

- **Criterion:** In the pick mode of `ui:control.colour.pick_screen`, a press over the swatch grid of `ui:panel.palettes` at a swatch of colour `(107, 79, 58, 255)` sends one `cmd:color.pick_screen` with source `AppWindow` and that colour; Escape leaves the mode and sends nothing.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.color"), panel("ui:panel.palettes"), swatch_colour(Rgba8(107, 79, 58, 255))].
do := [click("ui:control.colour.pick_screen"), press(swatch(6)), click("ui:control.colour.pick_screen"), key("Escape")].
expect := [envelope_after_press == cmd:color.pick_screen(source(AppWindow()), rgba(Rgba8(107, 79, 58, 255))), envelopes_after_escape == 0].
```

## 10. Tests

### TEST-PXL-960 — Colour selector
- **Verifies:** AC-PXL-960.1, AC-PXL-960.2, AC-PXL-960.3
- **Method:** property over 100,000 colours, fixed values, and one ui-interaction run.

### TEST-PXL-961 — Not-in-palette warning
- **Verifies:** AC-PXL-961.1, AC-PXL-961.2
- **Method:** property over 1,000 cases and one integration run.

### TEST-PXL-962 — Palette gradient
- **Verifies:** AC-PXL-962.1, AC-PXL-962.2, AC-PXL-962.3, AC-PXL-962.4
- **Method:** property over 500 cases, fixed values, and one ui-interaction run.

### TEST-PXL-963 — Palette presets
- **Verifies:** AC-PXL-963.1, AC-PXL-963.2, AC-PXL-963.3
- **Method:** property over 300 cases each, and one ui-interaction run.

### TEST-PXL-964 — Copy as hex
- **Verifies:** AC-PXL-964.1, AC-PXL-964.2
- **Method:** property over 500 colour lists and one ui-interaction run.

### TEST-PXL-965 — Palette view options
- **Verifies:** AC-PXL-965.1, AC-PXL-965.2
- **Method:** exhaustive geometry check and one ui-interaction run.

### TEST-PXL-966 — Pick from outside the sprite
- **Verifies:** AC-PXL-966.1, AC-PXL-966.2, AC-PXL-966.3, AC-PXL-966.4
- **Method:** property over 500 samples, a refusal check, and one ui-interaction run.

## 11. Generated cases of the criteria

### type:PxlColourPaletteCase

- **Owner:** PXL

```rust
/// A sprite colour mode, a palette and a session colour (AC-PXL-961.1).
pub struct PxlColourPaletteCase {
    pub colour: PixelValue,
    pub colour_mode: ColorMode,
    pub palette: Palette,
}
```

### type:PxlPaletteGradientCase

- **Owner:** PXL

```rust
/// A state, a palette target, two indices and a gradient space (AC-PXL-962.1).
pub struct PxlPaletteGradientCase {
    pub from: PaletteIndex,
    pub space: GradientSpace,
    pub state: AppState,
    pub target: PaletteTarget,
    pub to: PaletteIndex,
}
```

### type:PxlPaletteLibraryCase

- **Owner:** PXL

```rust
/// A state and a project whose library holds random palettes (AC-PXL-963.1).
pub struct PxlPaletteLibraryCase {
    pub project: Id<Project>,
    pub state: AppState,
}
```

### type:PxlPaletteApplyCase

- **Owner:** PXL

```rust
/// A state, a sprite palette target and a library palette (AC-PXL-963.2).
pub struct PxlPaletteApplyCase {
    pub source: Id<LibraryPalette>,
    pub state: AppState,
    pub target: PaletteTarget,
}
```

### type:PxlScreenPickCase

- **Owner:** PXL

```rust
/// A state, a screen sample and a slot (AC-PXL-966.1, AC-PXL-966.2).
pub struct PxlScreenPickCase {
    pub sample: ScreenSample,
    pub slot: ColourSlot,
    pub state: AppState,
}
```
