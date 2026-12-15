# Design tokens

All values are in egui points (logical pixels) unless marked otherwise. Colours are sRGB 8-bit and
are specified in `color.md`. This document is the authority for every non-colour visual constant of
`eidovra-ui`, including the values that the application shell and the component documents must use
(section 6.1).

## 1. ThemeTokens

### type:ThemeTokens

- **Owner:** DS

The value set of one theme and one density. Exactly four values exist: `(Dark, Compact)`,
`(Dark, Standard)`, `(Light, Compact)`, `(Light, Standard)`. They are `const` items in
`eidovra-ui::theme::tokens`, built from the tables in this document and `color.md`.

```rust
use egui::Color32;

pub const TOKEN_SCHEMA_VERSION: u32 = 1;

pub struct ThemeTokens {
    pub schema_version: u32,        // TOKEN_SCHEMA_VERSION
    pub theme: ThemeId,
    pub density: DensityMode,
    pub colors: ThemeColors,        // color.md section 2
    pub icon_palette: IconPalette,  // icons.md section 7.1: six slots in four states, per theme
    pub typography: Typography,     // section 3
    pub spacing: SpacingScale,      // section 4
    pub metrics: Metrics,           // section 5, density-dependent
    pub panels: PanelMetrics,       // section 6, density-independent
    pub strokes: Strokes,           // section 7
    pub radii: Radii,               // section 7
    pub motion: Motion,             // section 9
}

pub struct IconPalette {
    pub rest: [Color32; 6],         // slots 1..6: outline, metal, wood, paint, accent, highlight (slot 0 is transparent)
    pub hover: [Color32; 6],
    pub pressed: [Color32; 6],      // also a selected (checked) button
    pub disabled: [Color32; 6],
}

pub struct Typography {
    pub body: TextToken,
    pub body_strong: TextToken,
    pub small: TextToken,
    pub heading: TextToken,
    pub numeric: TextToken,         // tabular figures for values
    pub numeric_small: TextToken,
    pub code: TextToken,
}

pub struct TextToken {
    pub family: FontKey,            // section 3.1
    pub size_pt: f32,
    pub row_height_pt: f32,         // layout row height used by components
}

pub enum FontKey {
    InterRegular,
    InterMedium,
    InterSemiBold,
    JetBrainsMonoRegular,
}

pub struct SpacingScale {
    pub none: f32,   // 0.0
    pub xxs: f32,    // 2.0
    pub xs: f32,     // 4.0
    pub s: f32,      // 6.0
    pub m: f32,      // 8.0
    pub l: f32,      // 12.0
    pub xl: f32,     // 16.0
}

pub struct Metrics {
    pub control_visual_h: f32,      // visible height of buttons, fields, dropdowns
    pub control_slot_h: f32,        // layout slot and minimum pointer hit height
    pub icon_button_visual: f32,
    pub menu_row_h: f32,
    pub tree_row_h: f32,
    pub table_row_h: f32,
    pub timeline_row_h: f32,
    pub tab_strip_h: f32,
    pub status_bar_h: f32,
    pub panel_title_h: f32,
    pub toolbar_h: f32,
    pub menu_bar_h: f32,
    pub panel_padding: f32,
    pub item_spacing: egui::Vec2,
    pub indent: f32,
    pub scroll_bar_w: f32,
    pub scroll_hit_w: f32,          // section 5, pointer hit column of a scrollbar
    pub column_resize_hit_w: f32,   // section 5
}

pub struct PanelMetrics {
    pub side_default_w: f32,        // 240.0
    pub side_min_w: f32,            // 160.0
    pub bottom_default_h: f32,      // 240.0, a bottom group whose panel declares no preferred extent; a fitted group (SecondFit) is its content's extent (ADR-1648)
    pub bottom_min_h: f32,          // 96.0
    pub viewport_min_w: f32,        // 480.0, ADR-0992 viewport floor
    pub viewport_min_h: f32,        // 320.0, ADR-0992 viewport floor
    pub floating_default_w: f32,    // 280.0
    pub floating_default_h: f32,    // 320.0
    pub floating_min_w: f32,        // 160.0
    pub floating_min_h: f32,        // 120.0
    pub splitter_hit_w: f32,        // 8.0, pointer band of a split (ADR-0958 class E3)
    pub splitter_line_w: f32,       // 1.0
    pub splitter_min_pane: f32,     // 96.0
    pub window_min_w: f32,          // 1024.0, the one enforced window minimum (section 6)
    pub window_min_h: f32,          // 640.0
    pub max_side_fraction: f32,     // 0.6, a side panel never exceeds 60 % of window width
    pub tooltip_max_w: f32,         // 280.0, tooltip maximum width (chrome.md section 3)
}

pub struct Strokes {
    pub hairline_w: f32,            // 1.0, all borders
    pub focus_w: f32,               // 1.0
}

pub struct Radii {
    pub none: u8,                   // 0
    pub control: u8,                // 4 (ADR-1646; was 2)
    pub panel: u8,                  // 6 (ADR-1646)
}

pub struct Motion {
    pub animation_time_s: f32,      // 0.0, chrome transitions do not exist (section 9)
    pub tooltip_delay_ms: u32,      // 500
    pub view_zoom_ease_ms: u32,     // 120, viewport zoom only
    pub view_fit_ease_ms: u32,      // 200, viewport fit only
    pub spinner_period_ms: u32,     // 1000
    pub indeterminate_cycle_frames: u8, // 4
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum InputMode { Pointer, Touch }   // section 2
```

Under ADR-0015 the token tables of this document and `color.md` are the source. `eidovra-ui` is the
trusted Rust runtime, so the `const` items above are its hand-written constants, generated from or checked
against these tables; no core crate reads them, and the view model names token roles only, never values.
The static lint of AC-DS-001.1 is a regression check on the runtime, not the only enforcement.

`ThemeId`, `DensityMode` and `InputMode` are defined in section 2. `Radii::control` is `u8` because
`egui::CornerRadius` stores `u8` per corner; values above 6 are not representable in the token type
(INV-DS-003, ADR-1646).

## 2. Density modes, theme identifiers and input mode

### type:ThemeId

- **Owner:** DS

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum ThemeId { Dark, Light }
```

### type:DensityMode

- **Owner:** DS

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum DensityMode { Compact, Standard }
```

- `Compact` is the default. It is the density of the pixel editor workspace and of all new layouts.
- `Standard` increases control heights, text padding and row heights for users who choose it in
  preferences. It keeps every visual value in the same family; it changes no typography and no
  colour.

Density is a preference, not a per-workspace setting. The density value of a `ThemeTokens` is the
only input that changes the metrics in section 5.

### type:InputMode

- **Owner:** DS

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum InputMode { Pointer, Touch }
```

`InputMode::Touch` is set by the host when touch is the primary pointer; otherwise `Pointer`. It
changes hit rectangles only (section 5.2, ADR-0958), never visual values.

## 3. Typography

### 3.1 Font files

| Key | File | Licence | Source |
|---|---|---|---|
| `InterRegular` | `Inter-Regular.ttf` (Inter 4.x, weight 400) | SIL OFL 1.1 | https://github.com/rsms/inter |
| `InterMedium` | `Inter-Medium.ttf` (weight 500) | SIL OFL 1.1 | same |
| `InterSemiBold` | `Inter-SemiBold.ttf` (weight 600) | SIL OFL 1.1 | same |
| `JetBrainsMonoRegular` | `JetBrainsMono-Regular.ttf` (weight 400) | SIL OFL 1.1 | https://github.com/JetBrains/JetBrainsMono |

The files are embedded in the binary with `include_bytes!` from `eidovra-ui/assets/fonts/` and are
the only fonts the application uses for UI text. The OFL licence text is shipped next to the files as
`OFL.txt`. Inter's reserved font name is "Inter": the bundled files are unmodified, so the name
restriction does not apply to them.

Version pins (upstream release tags, checked on the GitHub releases API):

| Family | Tag | Published | Archive asset | Archive size, bytes |
|---|---|---|---|---|
| Inter 4.x | `v4.0` (https://github.com/rsms/inter/releases/tag/v4.0) | 2023-11-20 | `Inter-4.0.zip` | 27885132 |
| JetBrains Mono | `v2.304` (https://github.com/JetBrains/JetBrainsMono/releases/tag/v2.304) | 2023-01-14 | `JetBrainsMono-2.304.zip` | 5622857 |

The four `.ttf` files and `OFL.txt` are taken from these archives unmodified. The upstream API publishes
no digest for either archive, so the SHA-256 values are not taken from upstream.

**The manifest is the pin (decision of this document).** `eidovra-ui/assets/fonts/MANIFEST.toml` is the
authoritative record of the font bytes. It holds exactly five `[[file]]` entries, one for each of the four
`.ttf` files and one for `OFL.txt`. Each entry has the fields `name` (the file name of this section),
`release_tag` (`v4.0` for the Inter files and `OFL.txt`, `v2.304` for `JetBrainsMono-Regular.ttf`, as the
table above gives), `archive` (the asset name above), `archive_bytes` (the byte size above) and `sha256`
(64 lowercase hexadecimal characters, the SHA-256 of the file as vendored). The SHA-256 values are computed
from the upstream archives when the files are vendored; this specification does not state them, because it
cannot compute them. AC-DS-002.2 fails when any file's SHA-256 differs from its manifest entry, or when the
manifest does not hold exactly the five entries.

No egui default font is kept (ADR-0959). The font registry starts from `FontDefinitions::empty()`.
A glyph missing from the bundled fonts is drawn with the `.notdef` glyph of the bundled font
chosen for the run.

Fonts are not subsetted in version 1.

### 3.2 Type scale

| Token | Font | Weight | Size pt | Row height pt | Use |
|---|---|---|---|---|---|
| `body` | InterRegular | 400 | 12 | 16 | Labels, menu items, text field content |
| `body_strong` | InterMedium | 500 | 12 | 16 | Buttons, selected tree items, tab labels |
| `small` | InterRegular | 400 | 11 | 15 | Tooltips, status bar, property grid group captions, shortcut text |
| `heading` | InterSemiBold | 600 | 13 | 18 | Panel titles, dialog titles |
| `numeric` | JetBrainsMonoRegular | 400 | 12 | 16 | Numeric field values, coordinates, frame indices |
| `numeric_small` | JetBrainsMonoRegular | 400 | 11 | 15 | Timeline frame numbers, table numeric cells |
| `code` | JetBrainsMonoRegular | 400 | 11 | 15 | Command payload previews, diagnostics log |

Rules:

- Numeric values always use `numeric` or `numeric_small`, so digits align in columns.
- Font weight is only ever one of 400, 500, 600. No italic is used.
- Text is never uppercase except keyboard key glyphs in shortcut text.
- Row height is the layout height a component reserves for one line of that token. It is a fixed
  value, not the font's ascent plus descent. egui's `text_style_height` is not used for layout.
- At UI scale `f` (section 5.3) the size and row height are multiplied by `f`.

The sizes of the type scale above (points at `f = 1`) as definitions: `ds.size.<token>`, used by `ds.text_style` (`egui-mapping.md` section 2.2) and by the view
(`application-shell/view-models.md` section 1). The weights (400, 500, 600) are not part of `std.ui.Font` (see the ledger of WG-6729).

```noema ds.typography
def ds.size.small :: f64.
ds.size.small := 11.0.

def ds.size.body :: f64.
ds.size.body := 12.0.

def ds.size.heading :: f64.
ds.size.heading := 13.0.

def ds.size.numeric :: f64.
ds.size.numeric := 12.0.

def ds.size.numeric_small :: f64.
ds.size.numeric_small := 11.0.

def ds.size.code :: f64.
ds.size.code := 11.0.
```

### 3.3 Mapping onto egui TextStyle

`TextStyle::Small` -> `small`; `TextStyle::Body` -> `body`; `TextStyle::Button` -> `body_strong`;
`TextStyle::Heading` -> `heading`; `TextStyle::Monospace` -> `code`;
`TextStyle::Name("numeric")` -> `numeric`; `TextStyle::Name("numeric_small")` -> `numeric_small`.
The mapping is written once in `egui-mapping.md` section 2.

## 4. Spacing scale

Spacing is a gap or a padding between elements. Every gap and padding in any component document is
one of these values, with the use stated.

| Token | Value pt | Use |
|---|---|---|
| `none` | 0 | Flush joins, split children |
| `xxs` | 2 | Internal padding of icon cells; the 2 pt inset of a 20 pt control inside its 24 pt slot |
| `xs` | 4 | Item spacing x in Compact; menu row top and bottom padding; gap between an icon and its label |
| `s` | 6 | Gap between a property label and its value control; panel padding (Compact); item spacing x (Standard is `s`); button horizontal padding (Compact); gap after a checkbox box before its label |
| `m` | 8 | Panel padding (Standard); menu left and right padding (both densities); button horizontal padding (Standard); group gap inside a dialog |
| `l` | 12 | Gap between property groups; disclosure triangle column width |
| `xl` | 16 | Dialog inner padding; gap between a dialog body and its button row |

Non-spacing values are not in this scale. They are dimensions of section 5 (indent, icon slots,
row heights), section 5.2 (hit rectangles) and keyboard steps (`structure.md` section 5). Each is
named in its table and is not used as a gap.

The spacing scale as definitions `ds.space.<token>` (integer points; `none` is 0).

```noema ds.spacing
def ds.space.none :: int.
ds.space.none := 0.

def ds.space.xxs :: int.
ds.space.xxs := 2.

def ds.space.xs :: int.
ds.space.xs := 4.

def ds.space.s :: int.
ds.space.s := 6.

def ds.space.m :: int.
ds.space.m := 8.

def ds.space.l :: int.
ds.space.l := 12.

def ds.space.xl :: int.
ds.space.xl := 16.
```

### 4.1 The spacing system: regions, insets, gaps and content lines (WG-6997, ADR-1647)

A frame is laid out by **structure**, not by per-element padding: every region of the window owns its insets and the gaps to
its siblings, and every value comes from the scale above. The rules below are the whole system; a view definition reads the
tokens of this section and never writes a spacing number of its own. `tools/spacing_check.py` holds the running application's
view dump to them (REQ-DS-029).

**Regions.** A *band* is a strip of chrome that runs from window edge to window edge: the menu bar, the tool-options bar and the
status bar across the window, and the tool strip down its left edge between two of them (`window-and-chrome.md` section 3).
A *frame* is a dock group: a bordered panel in the work area (`docking.md`). A *container* is anything that holds content: a band,
a panel body (the `Clip` inside a frame's border, below its tab strip), a tab strip, a toolbar inside a body and a list row.

| Rule | Token | Value pt | Statement |
|---|---|---|---|
| Band to band | `none` | 0 | Bands meet edge to edge; the edge between two window bands (the menu bar, the tool-options bar, the status bar) is the 1-point `divider` line that the band draws inside its own rectangle (`view.bar_edge`), never a line of its neighbour. Bands inside a panel body have no edge line (rule "Bands by surface"). |
| Band or window edge to frame | `ds.gutter` = `xs` | 4 | No frame touches a band or the window's edge: the gutter, in `app_background`, lies between them on every side. |
| Frame to frame | `SPLITTER_W` | 5 | Two frames face each other across the splitter, the declared drag target of ADR-0992; it is the one gap that is not a spacing token, because it is a hit rectangle. |
| A frame and its cell | `ds.gutter` | 4 | The layout of `docking-layout.md` section 5.5 allocates *cells*; a frame is its cell less `ds.gutter` on every side that faces a band or the window's edge (step 5), so every rectangle table of `frontend/workspaces/` stays a table of cells. |
| Band content line | `ds.content_inset` = `m` | 8 | The first control or text of a band starts 8 points from the window's left edge and the last ends 8 points from its right edge; the tool strip's buttons stand on the same line (`x = (TOOL_STRIP_W - 32) / 2 = 8`). The menu bar's titles are boxes in their own row (`ds.menu_title_gap` from the edge, each padded by 8, `chrome.md` section 4.1), so the menu bar's first label is at 12, the one band whose content line is set by its title row. |
| Band content, across | `ds.bar_pad_y` = `xs` | 4 | A 24-point control in the 32-point tool-options bar is 4 points from its top and bottom; menu titles and status segments are the bar's full height. |
| Groups in a band | `ds.group_gap` = 2 `m` | 16 | Two groups of controls in a band are 16 points apart, with the separator rule (`view.bar_rule`) at the centre of the gap. |
| Label to its control | `ds.label_gap` = `xs` | 4 | A label is 4 points from the control it names. |
| Controls in a row | `xs` | 4 | Two neighbouring controls of one bar, toolbar or form row are 4 points apart (the timeline toolbar's buttons). It does not apply to the cells of a grid row: the eye, lock and layer mode of a timeline row are cells of the grid, meet at shared lines (rule "Rows of one list") and have no gap (rule "Cell controls"). |
| Tab strip | `xs`, `m`, `s`, `none` | 4, 8, 6, 0 | One rule for every strip (`chrome.md` section 5, ADR-1649): the first tab is flush with the frame's inner left edge (ADR-1649, owner decision of 2026-12-14: no inset, and the strip and the first tab round their top-left corner with the frame's, radius 4); a tab is `m` padding, the 16-point icon, `s` icon-to-label gap, the label, `m` padding, so as wide as its content with no minimum; tabs are adjacent (`none`) and meet at their separator or at the selected tab's edge; the selected tab stands `xxs` (2, `tab_raise`) above the others; the last tab ends at least 4 points from the inner right edge, and tabs that do not fit shrink, then become their icon, then leave to the overflow button (`chrome.md` section 5.2). |
| Body content line | `ds.content_inset` | 8 | Left-aligned content of a panel body starts 8 points from the body's left edge and right-aligned content ends 8 points from its right edge; a grid (the palette swatches) starts on the line. |
| Body content, from the top | `xs` | 4 | A control at the top of a body is at least 4 points below it; a text row is a row slot (its line is centred in `panel.row_h`), so a title row may start at the body's top. |
| List row | `ds.row_inset` = `xxs` | 2 | A row that spans the body (a layer row, its selection fill) is 2 points from each side; its own content stands on the body's content line. |
| Cell controls | `none` | 0 | A control in a cell of a grid (the timeline's eye, lock, layer mode and header options) is a `CellButton`: it has no frame, fill, border, radius, gap or inset at rest, and its hover, pressed and latched states fill the cell's whole interior (the cell less its left and top line), as `chrome.md` section 2.2 states. Framed buttons stay for toolbars, bars and forms; a list row with no grid lines (the layer hierarchy panel, the vector shapes list) keeps framed buttons until it adopts shared cell lines (follow-up, not covered by ADR-1648 item 13). |
| Rows of one list | `none` | 0 | Neighbouring rows of one list or cell grid (the layer rows of the timeline, its header row above them) meet at their shared 1-point line, like the tabs of one strip, and the cells of one grid row, icon cells and name cell included, meet at shared 1-point column lines (one line per edge, ADR-1648 item 13); a marker in a grid cell (a cel dot) is centred in the cell, `(24 - 12) / 2 = 6` from each edge (`panels/animation-timeline.md` section 7, ADR-1648). |
| Value column | `ds.content_inset` | 8 | In a label-and-value form the text of a field and a value shown as plain text start on one line: the field's text is padded by `Controls.pad_x` (`ds.content_inset`), and a plain value starts that far into the column (`panels/properties-inspector.md` section 7). |
| Fitted content | `viewport.fit_margin` = `xl` | 16 | Content scaled to fit a body (the canvas at Fit zoom) leaves 16 points on every side, so it never meets the body's toolbar or border (`viewport/state.md` section 3.9; declared to the host as `ZoomFit(FitSteps(), viewport.fit_margin)`, WG-6983). |
| Toolbar height | `ds.control_slot_h + 2 ds.bar_pad_y` | 32 | Every toolbar, the tool-options bar and a toolbar inside a body (the viewport's), is the control height plus `ds.bar_pad_y` above and below, derived and never written: `view.toolbar_h` and `shell.ref_context_bar_h` are 32, so every 24-point control in a toolbar is 4 points from its top and its bottom (WG-7002). |
| Menu title row | `ds.menu_title_inset_y` = `xxs`, `ds.menu_title_gap` = `xs` | 2, 4 | The menu titles stand in a row 2 points inside the menu bar's top and its bottom edge line, starting 4 points from the window's left edge, 4 points apart (`chrome.md` section 4.1). The menu bar is its own surface, `menu_bar` (`color.md`). |
| Cell grid width | `column_w` per real column | the last real column | A cell grid (the timeline) ends at its last real column (the last frame that fits before the right content line); no empty columns are drawn after it, and the body right of it and below its last row is one flat field, the token `grid_field`, a grey set apart from the cells' `raised` (lighter in the dark theme, darker in the light one, where `raised` is white), so the grid reads as a table on a field (ADR-1648 item 13, reversing item 11b). Its tints, marks and lines end with it (ADR-1648 item 9a, reversing item 8a; the field, item 11b). |
| Bands by surface | `none` | 0 | Inside a panel body, stacked bands (the tab strip, a body toolbar, a grid table) are told apart by their surface colours, not by 1-point lines: a body toolbar has no band fill and no edge line (it stands on the body's `panel` between the `sunken` tab strip and the grid's `raised` field, which fills the body below it). A grid's header row is not a band: it is in its rows' tone and set apart by the grid line under it and by its labels, as in classic editing. The only 1-point lines in a body are the cell grid's lines (the header's underline included, and the lines through the name column, ADR-1648 item 13 reversing the clause of item 10b that the name column has none) and the rules between toolbar groups. Holds for every panel body. |
| Fitted group | content, then the cap | toolbar + fixed rows + one row slot; at most half the split | A dock group whose panel declares a preferred extent (`SecondFit`) is exactly as high as its content: its tab strip, its toolbar, its fixed rows (the timeline's header and one row per layer) and one spare row slot, never fewer than the panel's minimum rows (the timeline: three row slots), and never more than half of its split, so the Document group keeps at least the other half. It grows and shrinks with the content every frame; a splitter drag fixes it to the dragged size (`docking.md` section 5.3). No fixed height leaves a body of empty space below its content (ADR-1648). |
| Toolbar overflow | `xs` after the last drawn control | one 24 x 24 overflow button | A toolbar declares its order and its essential controls. Essential controls are always drawn. When the controls do not fit, the other controls leave one at a time from the end of the order (never a whole group at once), the controls left close up in order with their group gaps and rules, and the overflow button stands `xs` after the last drawn control: a button face (a framed drop-down, not bare text) with the double-chevron glyph `ui:glyph.toolbar_more`, named "More controls" with the toolbar's own tooltip (`view.toolbar_more`), whose options are the controls that left, in order, each with its icon, name and enabled state, so choosing an option is pressing that control (the toolbar maps the option to the control, as the timeline's `view.timeline_more_code`). The button is enabled only while one of its controls is, so it draws like the controls it stands for (ADR-1648 item 12d). While every control fits there is no overflow button (ADR-1648 item 11d). This holds for every toolbar: the tool-options bar, a panel body's toolbar (the viewport's, the timeline's, whose essential controls are New frame and New layer) and any later one (ADR-1648 item 10a, replacing item 7d). |
| Fill | at least `xs` | 4 or more | Two spaces are not insets and are free in size: the remainder after a fixed-pitch grid's last column or row, the space after a toolbar's last control or its overflow button (rule "Toolbar overflow"), and the space between content that flows from a body's top and a footer anchored to its bottom (it grows with the frame). A fill is never less than 4 points. |

**Alignment grid.** Frames whose tops face the same band have one top edge; frames whose bottoms face the same band have one
bottom edge; frames stacked in one column share their left and right edges (the allocation guarantees it and step 5 keeps it).
Inside a container every left-aligned node starts on the container's one left content line and every right-aligned node ends
on its one right content line; every band has the window's content line, `ds.content_inset`.

**Nothing draws outside its container.** A line, a separator or an edge is derived from the rectangle of the region it belongs
to (`view.bar_rule`, `view.bar_edge`, WG-6995), so a container's insets are never broken by its own decoration.

```noema ds.spacing_system
def ds.gutter :: int.
ds.gutter := ds.space.xs.

def ds.content_inset :: int.
ds.content_inset := ds.space.m.

def ds.bar_pad_y :: int.
ds.bar_pad_y := ds.space.xs.

def ds.group_gap :: int.
ds.group_gap := 2 * ds.space.m.

def ds.label_gap :: int.
ds.label_gap := ds.space.xs.

def ds.row_inset :: int.
ds.row_inset := ds.space.xxs.

def ds.menu_title_gap :: int.
ds.menu_title_gap := ds.space.xs.

def ds.menu_title_inset_y :: int.
ds.menu_title_inset_y := ds.space.xxs.
```

## 5. Control, row and bar metrics

Values are `(Compact, Standard)`.

| Metric | Compact | Standard | Rule |
|---|---|---|---|
| `control_visual_h` | 20 | 24 | Visible height of buttons, text fields, dropdowns, numeric fields |
| `control_slot_h` | 24 | 24 | Layout height of every control; minimum pointer hit height (section 5.2) |
| `icon_button_visual` | 20 | 24 | Visible square of an icon button |
| `menu_row_h` | 20 | 24 | Menu and dropdown popup row |
| `tree_row_h` | 18 | 22 | Tree and list row |
| `table_row_h` | 18 | 22 | Table body row; header row is `table_row_h + 2` |
| `timeline_row_h` | 20 | 24 | One track row of the timeline |
| `tab_strip_h` | 24 | 24 | Document and panel tab strip |
| `status_bar_h` | 22 | 24 | Status bar |
| `panel_title_h` | 22 | 26 | Title bar of a docked or floating panel |
| `toolbar_h` | 28 | 32 | Context toolbar row |
| `menu_bar_h` | 24 | 26 | Main menu bar in the window's title region |
| `panel_padding` | 6 | 8 | Inner padding of a panel body |
| `item_spacing` | (4, 0) | (6, 4) | `(x, y)` egui item spacing |
| `indent` | 12 | 14 | Tree child indent (a dimension, not a gap) |
| `scroll_bar_w` | 6 | 8 | Scrollbar thumb width |
| `scroll_hit_w` | 24 | 24 | Pointer hit column of a scrollbar, at the viewport edge; the thumb is drawn centred in it |
| `column_resize_hit_w` | 4 | 4 | Pointer band of a table column boundary (ADR-0958 class E4) |

`control_slot_h` is 24 in both densities. In Compact, a 20 pt visual inside a 24 pt slot leaves a
2 pt inset above and below, so the visible gap between stacked controls is 4 pt. The
`item_spacing.y` of 0 in Compact is therefore correct.

The metrics of the table above that the pixel_edit view reads, as definitions. `ds.compact.*` and `ds.standard.*` are the two columns and `ds.control_visual_h(State)` the one of the density `UiState.prefs` holds (`ds.is_compact`, `egui-mapping.md` section 1.1);
`ds.control_slot_h` and `ds.tab_strip_h` are 24 at both densities.

```noema ds.metrics
def ds.compact.control_visual_h :: int.
ds.compact.control_visual_h := 20.

def ds.standard.control_visual_h :: int.
ds.standard.control_visual_h := 24.

def ds.control_visual_h :: app_state -> int.
ds.control_visual_h(State) := ( ds.is_compact(State) -> ds.compact.control_visual_h ; ds.standard.control_visual_h ).

def ds.control_slot_h :: int.
ds.control_slot_h := 24.

def ds.tab_strip_h :: int.
ds.tab_strip_h := 24.
```

### 5.2 Hit rectangles

Every pointer-interactive element has the hit rectangle of ADR-0958 rule P1 at `f = 1`: at least
24 by 24 pt. The values are the same for both densities:

| Element | Hit rule |
|---|---|
| Button, icon button, text field, numeric field, dropdown field, checkbox, radio, swatch, colour picker square, tab | its 24 pt slot (`control_slot_h`); a swatch and a checkbox use the slot, not the visual |
| Slider | the full 24 pt slot height across the rail (a press on the rail sets the value; the handle is not separately hit) |
| Curve key and curve tangent handle | a 24 by 24 pt square centred on the element, visual drawn inside |
| Close glyph of a tab | a 24 by 24 pt square centred on the glyph, clipped to the strip |
| Scrollbar | `scroll_hit_w` column at the viewport edge |
| Tree, table, menu and popup list rows; timeline track rows | class E1 of ADR-0958: full row width by row height |
| Timeline cell | class E2: the cell (12 pt wide at zoom 1, `timeline_row_h` tall; 24 by `timeline_row_h` at the default zoom of `ui:panel.timeline`, ADR-1648) |
| Grid cell control (a `CellButton`: the timeline's eye, lock, layer mode and header options) | class E2 with the timeline cell: the cell's interior, 23 by 23 pt at Standard density and 19 by 19 pt at Compact (the cell less its left and top grid line); a press exactly on a grid line reaches the row's own select action (ADR-1648 item 13). Touch raises it through the rule below |
| Splitter | class E3: `splitter_hit_w` band |
| Table column boundary | class E4: `column_resize_hit_w` band |

Touch input (`InputMode::Touch`) raises every hit rectangle to at least 32 by 32 pt, without the UI
scale (ADR-0958 rule 4). Row and visual sizes do not change.

### 5.3 UI scale

The user's UI scale `f` (`UiScale` of `application-shell/types.md` section 2, `f = percent / 100`,
range `0.75` to `2.0`) multiplies: every size and row height of section 3.2, every length of sections
4 (gaps are multiplied too), 5 (except `tooltip_delay_ms`, which is in section 9) and 6, and every
hit minimum of section 5.2. It does not multiply stroke widths, radii, icon masks (ADR-0959), colours
or durations. The multiplied values are computed by `scaled_metrics(tokens, f)` in `egui-mapping.md`
section 1.1, which returns new values and never writes the token constants.

## 6. Panel and window metrics

These values are density-independent (`PanelMetrics`):

| Metric | Value pt | Rule |
|---|---|---|
| Side panel default width | 240 | Initial width of a left or right dock column |
| Side panel minimum width | 160 | Content floor (`side_min_w`): the narrowest width at which a side panel body lays out its controls without clipping. It is not a dock-layout limit; `SIDE_DOCK_MIN_W` (200, `application-shell/types.md` section 9.1, ADR-0992) governs the layout |
| Side panel maximum width | 0.6 of window width | Upper limit, `max_side_fraction` |
| Bottom panel default height | 240 | The `b=240` of a bottom group whose panel declares no preferred extent (the log). A panel that declares one is *fitted* (`SecondFit`, `application-shell/docking.md` section 5.2): the group is its content's extent, see the rule "Fitted group" of section 4.1; the timeline of `preset(pixel_edit)` is fitted (ADR-1648) |
| Bottom panel minimum height | 96 | Content floor (`bottom_min_h`), with the same meaning as the side width; `BOTTOM_DOCK_MIN_H` (120) governs the layout |
| Viewport minimum | 480 x 320 | Dock layouts never shrink the viewport below this (ADR-0992). `ShellLimits::VIEWPORT_MIN_W` x `VIEWPORT_MIN_H` must equal these fields (AC-DS-005.4) |
| Floating panel default | 280 x 320 | Initial size of a floating panel |
| Floating panel minimum | 160 x 120 | Lower limit |
| Splitter hit width | 8 | Pointer band of a split handle (class E3) |
| Splitter line | 1 | Visual line drawn in the centre of the hit band |
| Minimum pane size inside a split | 96 | Minimum of each pane of a splitter inside a panel body (`splitter_min_pane`). Splitters of the dock tree use `min_extent` of `application-shell/docking.md` section 5.1 (`SIDE_DOCK_MIN_W` 200, `BOTTOM_DOCK_MIN_H` 120), not this value |
| Window minimum (native and browser canvas) | 1024 x 640 | The one enforced minimum (ADR-0022). Native: `ViewportBuilder::with_min_inner_size(window_min_w, window_min_h)`. Browser: the canvas is exactly 1024 x 640 CSS pixels when the page viewport is smaller, and the page scrolls on both axes. `ShellLimits::MIN_WORKSPACE_W` x `MIN_WORKSPACE_H` equal these fields (AC-DS-005.4) |
| Tooltip maximum width | 280 | `PanelMetrics::tooltip_max_w`; `chrome.md` section 3 |

The window minimum is the DS token pair `window_min_w` x `window_min_h`; the shell constants `MIN_WORKSPACE_W` x `MIN_WORKSPACE_H` carry the same number and are checked equal, so no document states a second figure (ADR-0022).

### 6.1 Shell constants and their DS values

The application shell must read each visual value from `ThemeTokens` and must not define a different
number. The shell reads them through the `ShellMetrics` functions of `application-shell/types.md` section 9.1,
and each function returns the `ThemeTokens` field named in the right-hand column. The literals of earlier
shell drafts are withdrawn (DEF-UI-R2-880). The density-dependent rows take the value of the active density.

| Shell reading (`ShellMetrics`, `application-shell/types.md` section 9.1) | Reads `ThemeTokens` field | Compact / Standard |
|---|---|---|
| `splitter_hit` | `PanelMetrics::splitter_hit_w` | 8.0 / 8.0 |
| `tooltip_max_width` | `PanelMetrics::tooltip_max_w` (`chrome.md` section 3) | 280 / 280 |
| `float_min_w`, `float_min_h` | `PanelMetrics::floating_min_w`, `floating_min_h` | 160 x 120 |
| `float_default_w`, `float_default_h` | `PanelMetrics::floating_default_w`, `floating_default_h` | 280 x 320 |
| `float_title_h` | `Metrics::panel_title_h` | 22 / 26 |
| `tab_strip_h` | `Metrics::tab_strip_h` | 24 / 24 |
| `context_bar_h` | `Metrics::toolbar_h` | 28 / 32 |
| `menu_bar_h` | `Metrics::menu_bar_h` | 24 / 26 |
| `status_bar_h` | `Metrics::status_bar_h` | 22 / 24 |

The minimum-panel rows of the earlier shell draft had no shell constant and are withdrawn (DEF-DS-R3-632);
no panel-minimum row exists in this section. The content floors `PanelMetrics::side_min_w` and `bottom_min_h`
of section 6 are not read by the shell; the dock-layout minima `SIDE_DOCK_MIN_W` and `BOTTOM_DOCK_MIN_H` of
the shell (`application-shell/types.md` section 9.1) are separate values with separate names. The viewport
floor is the one dock-layout minimum that has a DS field: `ShellLimits::VIEWPORT_MIN_W` and `VIEWPORT_MIN_H`
(480 and 320, ADR-0992) equal `PanelMetrics::viewport_min_w` and `viewport_min_h`, and AC-DS-005.4 checks it.
`MIN_WORKSPACE_W` x `H` equals `window_min_w` x `window_min_h` (1024 x 640), as `application-shell/types.md` section 9.2 states; the default workspace layout must fit that size, which `workspaces/` checks.

**Reference metric set.** The workspace layout tables are derived from the fixed reference metric set of
`application-shell/types.md` section 9.1a, which is not a single density. It is the Compact menu bar with the
Standard context bar, status bar and tab strip: `REF_MENU_BAR_H` 24 (`Metrics::menu_bar_h` at Compact),
`REF_CONTEXT_BAR_H` 32 (`Metrics::toolbar_h` at Standard), `REF_STATUS_BAR_H` 24 (`Metrics::status_bar_h` at
Standard) and `REF_TAB_STRIP_H` 24 (`Metrics::tab_strip_h` at both densities). The work area of a window of
`W x H` points under this set is `(W - 48, H - 80)`, where 48 is the tool strip width `TOOL_STRIP_W` of
`application-shell/types.md` section 9.1a. The three reference windows 1920 x 1080, 1366 x 768 and 1024 x 640
give the work areas 1872 x 1000, 1318 x 688 and 976 x 560. The golden images, the preset rectangle tests
(AC-UI-050.4) and every rectangle table use this set. The running shell reads the `ThemeTokens` values of the
active density through `ShellMetrics`; at other densities the bars differ from the reference by at most 2, 4 and
2 points, as `application-shell/types.md` section 9.1a states. The reference values are the ones the table above
gives for those two densities; no layout table restates them (DEF-DS-R4-701).

`DRAG_START_POINTS`, `DOUBLE_CLICK_MS` and the other gesture constants are not visual; they are in
`frontend/components/index.md` section 6.2.

## 7. Borders and radii

- Every border, separator, divider and outline is exactly 1 pt. No component draws a border of 2 pt
  or more. The focus ring is 1 pt as well (`color.md` section 5).
- Corner radius values are `0`, `4` (control) and `6` (panel) only (ADR-1646, owner decision 2026-12-13 for the look of `mockups/reference/pixel-edit-top-left.png`). Mapping:

| Element | Radius |
|---|---|
| Window, menu bar, status bar, menu (drop-down and context), tooltip | 0 |
| Docked panel (dock group surface), the viewport frame, popup list (dropdown list, colour picker popup) | 6 (`panel`) |
| Button, icon button, face button, text field, numeric and spin field, dropdown field, checkbox, swatch, tab (top corners), layer row, thumbnail, slider handle | 4 (`control`) |

Menus and tooltips are 0 so that every top-level surface is rectangular except popups, which are 6.
Shadows are not used (`chrome.md` section 2).

The radii as definitions (ADR-1646): `ds.radius.control` is `Radii::control` and `ds.radius.panel` is `Radii::panel`; `none` is 0.

```noema ds.radii
def ds.radius.control :: int.
ds.radius.control := 4.

def ds.radius.panel :: int.
ds.radius.panel := 6.
```

## 8. Icons

Icon sizes are 16 (default, toolbar and menu) and 12 (inline indicators, tree disclosure, tab close
glyph). Icon masks, draw multiples and the atlas are in `icons.md`.

## 9. Motion

- `animation_time_s` is `0.0`. Hover, press and focus change colour in one frame. Chrome elements
  have no transition: tooltips appear and disappear without fade, panels show and hide without slide,
  and gizmo and handle hover changes in one frame. This is a decision (ADR-0959).
- Tooltip appears after `tooltip_delay_ms` = 500 of pointer rest, and hides on pointer leave or
  press.
- Continuous motion in the chrome is limited to a spinner (one revolution every
  `spinner_period_ms` = 1000) and an indeterminate bar (a 4-frame cycle).
- The viewport's view easings are the only transitions: zoom eases over `view_zoom_ease_ms` = 120
  and fit over `view_fit_ease_ms` = 200. They belong to the viewport (`frontend/viewport/`) and
  read these values.
- Reduced motion (the user or OS setting) sets `view_zoom_ease_ms` and `view_fit_ease_ms` to 0 and
  draws spinners and indeterminate bars as static full bars.

## 10. Interaction state metrics

Every control has the same state ladder. Colours are in `color.md` section 3; these are the shape
rules:

| State | Visual change | Outline |
|---|---|---|
| Default | Base fill `raised`, border `control_border` | none |
| Hover | Fill `hover` | none |
| Pressed | Fill `pressed` while the button is down | none |
| Focused | No fill change | 1 pt `focus_ring` outline, see below; shown only when keyboard modality is set |
| Disabled | Fill `disabled_bg`, text `text_disabled`, border `divider` | none; no hover or press change |
| Error | Border `error` 1 pt | none |
| Mixed value | Value text is an em dash `—` in `text_secondary` | none |

Focus indicator (single definition, ADR-0959; the single focus token set is `color.md` section 5, colour
`ThemeColors::focus_ring`, width `Strokes::focus_w`): a 1 pt outline in `focus_ring`. Its inner edge is 1 pt
outside the control's visual rectangle, so it never overlaps the control's own border or label, and
its outer edge is 2 pt outside. It is shown exactly when keyboard modality is set (`UiState.keyboard_modality`,
written only by `cmd:ui.focus_set`: `via: Keyboard` sets it, `via: Pointer` clears it, so a pointer press hides the ring); a pointer press clears keyboard modality and hides the ring. Text fields keep
their caret regardless. This is the only focus indicator in the application.

**Cell controls (ADR-1648 item 13).** A control in a grid cell has no gap, so a ring outside its rectangle would cover the grid lines and the neighbouring cell. The one exception to the placement above: the ring of a cell control is 1 pt `text_primary`, inset 2 pt inside the cell control's rectangle on all four sides (clear of the active row's 2-point bar), shown under the same keyboard-modality rule; `focus_ring` (`accent`) is 2.39:1 on the dark active row and `text_primary` is 7.7:1 or more on every cell fill (`chrome.md` section 2.2).

## 11. Requirements

### REQ-DS-001 — One token source

- **Statement:** Every non-colour visual constant of `eidovra-ui` is defined once: either as a field of `ThemeTokens` in this document, or as a named constant of the component metrics table of `frontend/components/index.md` section 6.1, or as a named constant of the egui mapping table of `egui-mapping.md` section 5. No other numeric literal is a size, spacing, dimension, radius or border width in widget code.
- **Priority:** must

#### AC-DS-001.1 — No literal dimensions outside the token module

- **Criterion:** A static search of `eidovra-ui` source files outside `theme/tokens.rs`, `theme/egui_map.rs` and `components/metrics.rs` finds zero numeric literals used as a size, spacing, radius, or stroke argument to an egui call. The search is a `static-analysis` check added to the workspace lint set by the UI owner and run on every stack verification.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(L, ds.numeric_literal_site,
        holds(ds.in_token_module(L) or (\+ ds.is_size_spacing_radius_or_stroke_argument(L)))).
evidence := static("static search of eidovra-ui source files for numeric literals as egui size, spacing, radius or stroke arguments").
```

#### AC-DS-001.2 — Four token values

- **Criterion:** `theme_tokens` returns a value for each of the four `(ThemeId, DensityMode)` pairs, and the value's `schema_version` equals `TOKEN_SCHEMA_VERSION` (1).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, ds.theme_density_pair,
        holds(ds.schema_version(ds.theme_tokens(theme(P), density(P))) == ds.token_schema_version() and ds.token_schema_version() == 1)).
evidence := exhaustive.
```

### REQ-DS-002 — Bundled OFL fonts only

- **Statement:** The application renders all UI text with the four bundled font files listed in section 3.1 and with no other font data. The egui default fonts are not registered.
- **Priority:** must

#### AC-DS-002.1 — Font files embedded

- **Criterion:** The binary contains the four font files as static data. A run with no font files on disk and no network access renders every UI label without a missing-font error.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [binary_with_font_files_embedded, environment(no_font_files_on_disk, no_network)].
do := [render_every_ui_label].
expect := [missing_font_errors == 0, static_font_files_in_binary == 4].
```

#### AC-DS-002.2 — Font licence files and pins

- **Criterion:** `eidovra-ui/assets/fonts/` contains the four font files with the names of section 3.1, `OFL.txt`, and `MANIFEST.toml`. `MANIFEST.toml` holds exactly five `[[file]]` entries, one per font file and one for `OFL.txt`, each with the fields `name`, `release_tag`, `archive`, `archive_bytes` and `sha256` of section 3.1, where `sha256` is 64 lowercase hexadecimal characters. The SHA-256 of each file and of `OFL.txt` equals its entry's `sha256`, and each entry's `release_tag`, `archive` and `archive_bytes` equal the values of the section 3.1 table for that file.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(N, ds.fonts_dir_required_name, holds(ds.fonts_dir_contains(N)))
    & holds(ds.font_manifest_entry_count() == 5)
    & all(F, ds.font_manifest_entry, holds(ds.entry_fields_present(F) and ds.is_lower_hex_64(ds.entry_sha256(F))
        and ds.entry_sha256(F) == ds.file_sha256(ds.entry_file(F))
        and ds.entry_release_tag(F) == ds.table_release_tag(F) and ds.entry_archive(F) == ds.table_archive(F)
        and ds.entry_archive_bytes(F) == ds.table_archive_bytes(F))).
evidence := [static("eidovra-ui/assets/fonts/ listing"), static("MANIFEST.toml entry count"), static("MANIFEST.toml entries and SHA-256 of the font files and OFL.txt")].
```

#### AC-DS-002.3 — Font data size

- **Criterion:** The summed size of the four font files is at most 1,258,291 bytes (1.2 MiB).
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(ds.font_total_bytes() =< 1258291).
evidence := static("summed size of the four font files").
```

### REQ-DS-003 — Typography scale

- **Statement:** Text uses the seven type tokens of section 3.2, with the listed size, weight and row height, and no other size.
- **Priority:** must

#### AC-DS-003.1 — Sizes are exact

- **Criterion:** Each `TextToken` in `ThemeTokens::typography` has `size_pt` and `row_height_pt` equal to the values in section 3.2 at `f = 1.0`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, ds.text_token, holds(ds.text_size_pt(T, 1.0) == ds.type_scale_size_pt(T) and ds.text_row_height_pt(T, 1.0) == ds.type_scale_row_height_pt(T))).
evidence := exhaustive.
```

#### AC-DS-003.2 — Digits align in columns

- **Criterion:** In a golden rendering of a numeric column containing the strings `0123456789` and `8888888888` in the `numeric` token, every digit glyph has the same advance width, measured as the difference of consecutive glyph x positions equal to 7 physical pixels at scale 1.0 within 0.5 px.
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [golden_rendering(numeric_column, strings("0123456789", "8888888888"), token(numeric)), scale(1.0)].
golden := digit_glyph_advance_px(7).
tolerance := abs(0.5).
expect := [every_digit_advance_equal == true, max_digit_advance_error_px =< 0.5].
```

### REQ-DS-004 — Spacing scale

- **Statement:** Every gap and padding value is one of the seven values of section 4, and each named gap or padding uses the token stated in section 4.
- **Priority:** must

#### AC-DS-004.1 — Scale values

- **Criterion:** `SpacingScale` holds exactly the values 0, 2, 4, 6, 8, 12 and 16 in the fields `none`, `xxs`, `xs`, `s`, `m`, `l`, `xl`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ds.space.none == 0 and ds.space.xxs == 2 and ds.space.xs == 4 and ds.space.s == 6
        and ds.space.m == 8 and ds.space.l == 12 and ds.space.xl == 16).
evidence := concrete.
```

#### AC-DS-004.2 — Egui spacing fields name a token

- **Criterion:** Each field of `style.spacing` set by `build_style` equals the value of the token named for it in `egui-mapping.md` section 5, checked field by field in a unit test.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, ds.egui_spacing_field, holds(ds.style_spacing_field(F) == ds.token_named_by_mapping(F))).
evidence := exhaustive.
```

### REQ-DS-029 — One spacing system for every region (WG-6997)

- **Statement:** Every region of the window follows the spacing system of section 4.1: regions touch only by a declared gap (band to band 0, band or window edge to frame `ds.gutter`, frame to frame `SPLITTER_W`), every inset of content from the edge of its container is on the scale of section 4, and the content of every container stands on one left and one right content line, the window's `ds.content_inset` in every band.
- **Priority:** must

#### AC-DS-029.1 — The structural tokens are on the scale

- **Criterion:** `ds.gutter` is `ds.space.xs` (4), `ds.content_inset` is `ds.space.m` (8), `ds.bar_pad_y` is `ds.space.xs` (4), `ds.group_gap` is 16, `ds.label_gap` is `ds.space.xs` (4), `ds.row_inset` is `ds.space.xxs` (2), `ds.menu_title_gap` is `ds.space.xs` (4), `ds.menu_title_inset_y` is `ds.space.xxs` (2), and a toolbar is `ds.control_slot_h + 2 * ds.bar_pad_y` (32) high (`view.toolbar_h`, the tool-options bar `shell.ref_context_bar_h`).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ds.gutter == 4 and ds.content_inset == 8 and ds.bar_pad_y == 4
        and ds.group_gap == 16 and ds.label_gap == 4 and ds.row_inset == 2
        and ds.menu_title_gap == 4 and ds.menu_title_inset_y == 2
        and view.toolbar_h == 32 and shell.ref_context_bar_h == 32).
evidence := concrete.
```

#### AC-DS-029.2 — The built application's frame has no spacing finding

- **Criterion:** The view dump of the emitted application at start-up at 1920 x 1080 and 1366 x 768, checked by `tools/spacing_check.py` (run by `tools/layout_check.py`), has 0 findings: no two regions touch or overlap without their declared gap, no edge inset of content in a container is off the scale, and no container or band has more than one left or right content line, and no 24-point control in a toolbar or a band stands other than `ds.bar_pad_y` from its top and bottom (WG-7002). The same check reports, by name, each of the three kinds of finding on the dump of the build before WG-6997 (a dock frame touching the tool-options bar, a timeline button 0 points from its body's edge, the palette swatches 16 points in beside text 8 points in).
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
reference := clause("tokens.md section 4.1, the spacing system").
given := [built_application(), window_sizes([[1920, 1080], [1366, 768]])].
expect := [spacing_findings == 0, touch_findings_on_previous_build > 0, off_scale_findings_on_previous_build > 0, misaligned_findings_on_previous_build > 0].
```

### REQ-DS-005 — Density metrics

- **Statement:** Every control and row height is the Compact or Standard value of section 5 for the active density.
- **Priority:** must

#### AC-DS-005.1 — Compact control heights

- **Criterion:** In Compact, the laid-out height of a button, text field, dropdown and numeric field is 24 pt (slot) with a visible rectangle of 20 pt centred vertically.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [controls(button, text_field, dropdown, numeric_field), density(Compact())].
golden := control_layout(Compact()).
tolerance := exact.
expect := [laid_out_height_pt == 24, visible_rect_height_pt == 20, visible_rect_centred_vertically == true].
```

#### AC-DS-005.2 — Standard control heights

- **Criterion:** In Standard, the visible rectangle of the same controls is 24 pt tall and the slot is 24 pt tall.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [controls(button, text_field, dropdown, numeric_field), density(Standard())].
golden := control_layout(Standard()).
tolerance := exact.
expect := [visible_rect_height_pt == 24, slot_height_pt == 24].
```

#### AC-DS-005.3 — Density switch

- **Criterion:** Switching density from Compact to Standard changes every value in `Metrics` to the Standard value and changes no value in `PanelMetrics`, `SpacingScale`, `Typography` or colours. A unit test compares the two token values field by field.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, ds.metrics_field, holds(ds.metrics_field_after_switch(F) == ds.metrics_standard_value(F)))
    & all(F, ds.non_metrics_token_field, holds(ds.token_field_after_switch(F) == ds.token_field_before_switch(F))).
evidence := [exhaustive, exhaustive].
```

#### AC-DS-005.4 — Shell constants read the tokens

- **Criterion:** For each of the four `(ThemeId, DensityMode)` pairs, each `ShellMetrics` function named in a row of the section 6.1 table returns a value equal to the `ThemeTokens` field named in that row (`PanelMetrics`, `Metrics` or `Strokes`), `ShellLimits::VIEWPORT_MIN_W` and `ShellLimits::VIEWPORT_MIN_H` equal `PanelMetrics::viewport_min_w` and `PanelMetrics::viewport_min_h`, and `ShellLimits::MIN_WORKSPACE_W` and `MIN_WORKSPACE_H` equal `PanelMetrics::window_min_w` and `window_min_h` (1024 and 640), in each pair. The test fails when a row's function does not exist in the shell module, when a function returns a number that is not read from its token, or when a viewport floor or the window minimum differs from its token.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, ds.theme_density_pair, all(R, ds.shell_metric_row,
        holds(ds.shell_metric_value(R, P) == ds.token_field_value(R, P)))
    & holds(ds.shell_viewport_min_w(P) == ds.panel_viewport_min_w(P) and ds.shell_viewport_min_h(P) == ds.panel_viewport_min_h(P)
        and ds.shell_min_workspace_w(P) == ds.panel_window_min_w(P) and ds.shell_min_workspace_h(P) == ds.panel_window_min_h(P)
        and ds.panel_window_min_w(P) == 1024 and ds.panel_window_min_h(P) == 640)).
evidence := exhaustive.
```

### REQ-DS-006 — Minimum pointer target

- **Statement:** Every pointer-interactive element has a hit rectangle of at least 24 by 24 pt multiplied by the UI scale, in both densities, except the four classes E1 to E4 of ADR-0958, which have the hit rules of section 5.2. Touch input raises every hit rectangle to 32 pt.
- **Priority:** must

#### AC-DS-006.1 — Hit rectangle minimum

- **Criterion:** For every interactive element in the catalogue of `frontend/components/index.md` that is not in class E1 to E4, the `Response::interact_rect` has width and height both at least `24 f` pt, for `f` in {0.75, 1.0, 2.0}. The test iterates the catalogue entries.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [catalogue_entries("frontend/components/index.md", not(class_E1_to_E4)), scale_factors(0.75, 1.0, 2.0)].
do := [measure_interact_rect(each_entry)].
expect := [min_interact_width_pt(0.75) >= 18.0, min_interact_height_pt(0.75) >= 18.0, min_interact_width_pt(1.0) >= 24.0, min_interact_height_pt(1.0) >= 24.0, min_interact_width_pt(2.0) >= 48.0, min_interact_height_pt(2.0) >= 48.0].
```

#### AC-DS-006.2 — Hit area is not the visual area

- **Criterion:** In Compact, a pointer press at 1 pt outside the visible 20 pt rectangle but inside the 24 pt slot activates a button. Test: synthetic pointer event at `y = visual_top - 2`, expected activation count 1.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [density(Compact()), button(visual_rect_height_pt(20), slot_height_pt(24))].
do := [pointer_press(y(visual_top - 1)), pointer_press(y(visual_top - 2))].
expect := [activation_count_after_press_at(visual_top - 1) == 1, activation_count_after_press_at(visual_top - 2) == 1].
```

#### AC-DS-006.3 — Touch minimum

- **Criterion:** With `InputMode::Touch`, every hit rectangle of the catalogue, including classes E1 to E4, has width and height at least 32.0 pt at every UI scale.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [input_mode(Touch()), catalogue_entries(all_classes), ui_scales(all)].
do := [measure_interact_rect(each_entry)].
expect := [every_hit_width_pt >= 32.0, every_hit_height_pt >= 32.0].
```

### REQ-DS-007 — Borders and radii

- **Statement:** Borders are 1 pt and radii are 0, 4 or 6 pt (ADR-1646).
- **Priority:** must

#### AC-DS-007.1 — Stroke width

- **Criterion:** `Strokes::hairline_w` and `Strokes::focus_w` are both `1.0`, and no egui `Stroke` created by the UI has a width other than these two values (static check over `egui_map.rs` and component code).
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(ds.hairline_w() == 1.0 and ds.focus_w() == 1.0)
    & all(S, ds.egui_stroke, holds(ds.stroke_width(S) == ds.hairline_w() or ds.stroke_width(S) == ds.focus_w())).
evidence := [static("Strokes of egui_map.rs"), static("egui Stroke constructions in eidovra-ui")].
```

#### AC-DS-007.2 — Radius values

- **Criterion:** `Radii::none` is 0, `Radii::control` is 4 and `Radii::panel` is 6. Every `CornerRadius` the UI constructs is one of these three values in all four corners.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ds.radii_none() == 0 and ds.radii_control() == 4 and ds.radii_panel() == 6)
    & all(R, ds.corner_radius, all(K, ds.corner, holds(ds.corner_value(R, K) == 0 or ds.corner_value(R, K) == 4 or ds.corner_value(R, K) == 6))).
evidence := [concrete, static("CornerRadius constructions in eidovra-ui")].
```

### REQ-DS-008 — Flat chrome

- **Statement:** Surfaces are flat: no gradient, glow, drop shadow or blur is drawn anywhere in the chrome.
- **Priority:** must

#### AC-DS-008.1 — Shadows are none

- **Criterion:** `Visuals::window_shadow` and `Visuals::popup_shadow` equal `egui::Shadow::NONE` in both themes.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ds.window_shadow(0) == ds.shadow_none() and ds.popup_shadow(0) == ds.shadow_none() and ds.window_shadow(1) == ds.shadow_none() and ds.popup_shadow(1) == ds.shadow_none()).
evidence := concrete.
```

#### AC-DS-008.2 — No gradient fills

- **Criterion:** Every fill in the token set is a single `Color32`. The token type has no gradient variant, and a static search finds no use of `Gradient`, `Mesh` with per-vertex colour interpolation, or `Shadow` with non-zero blur in `eidovra-ui`, except the viewport canvas which is a domain image.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, ds.token_fill, holds(ds.is_single_colour(F)))
    & holds((\+ ds.token_has_gradient_variant()))
    & all(U, ds.ui_paint_use, holds(ds.is_viewport_canvas(U) or (\+ ds.uses_gradient_mesh_or_blur(U)))).
evidence := [static("token type of tokens.md"), static("token type variants of tokens.md"), static("Gradient, Mesh and Shadow uses in eidovra-ui")].
```

### REQ-DS-009 — No transitions in chrome

- **Statement:** Chrome state changes are instantaneous. Chrome elements have no transition. The only motion is a spinner, an indeterminate bar, and the viewport view easings, and reduced motion removes the view easings.
- **Priority:** must

#### AC-DS-009.1 — Animation time zero

- **Criterion:** `Style::animation_time` equals `0.0` after `apply_to_egui` in every theme and density.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, ds.theme_density_pair, holds(ds.animation_time(ds.applied_style(P)) == 0.0)).
evidence := exhaustive.
```

#### AC-DS-009.2 — Reduced motion removes view easing

- **Criterion:** With reduced motion set, `view_zoom_ease_ms` and `view_fit_ease_ms` read by the viewport are 0, and a zoom command changes the view in one frame (ui-interaction, next-frame check).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [preferences(reduced_motion(true))].
do := [zoom_command].
expect := [view_zoom_ease_ms == 0, view_fit_ease_ms == 0, view_changed_in_one_frame == true].
```

## 12. Invariants

### INV-DS-002 — Flat surfaces

- **Statement:** For every token value T, T is a single colour or a number; no token encodes a gradient, a blur radius or a spread radius.
- **Verification:** static-analysis

```formal
statement := all(T, ds.token_value, holds(ds.is_single_colour(T) or ds.is_number(T))
    & holds((\+ ds.encodes_gradient_blur_or_spread(T)))).
evidence := static("token values of tokens.md").
```

### INV-DS-003 — Radii are 0, 4 or 6

- **Statement:** Every `CornerRadius` produced from `Radii` has each corner in {0, 4, 6}.
- **Verification:** unit

```formal
statement := all(R, ds.corner_radius, all(K, ds.corner,
        holds(ds.corner_value(R, K) == 0 or ds.corner_value(R, K) == 4 or ds.corner_value(R, K) == 6))).
evidence := universal.
```

## 13. Testing requirements

- TEST-DS-010 verifies AC-DS-001.2, AC-DS-003.1, AC-DS-004.1, AC-DS-005.3 (unit, token values and density switch).
- TEST-DS-011 verifies AC-DS-005.1, AC-DS-005.2, AC-DS-003.2 (golden-image of control rows and a digit column).
- TEST-DS-012 verifies AC-DS-006.1, AC-DS-006.2, AC-DS-006.3 (ui-interaction against the component catalogue).
- TEST-DS-013 verifies AC-DS-001.1, AC-DS-002.2, AC-DS-002.3, AC-DS-007.1, AC-DS-008.2, INV-DS-002 (static-analysis).
- TEST-DS-014 verifies AC-DS-007.2, AC-DS-008.1, AC-DS-009.1, INV-DS-003 (unit).
- TEST-DS-015 verifies AC-DS-002.1 (integration, run with the font directory removed).
- TEST-DS-032 verifies AC-DS-004.2, AC-DS-005.4 (unit).
- TEST-DS-033 verifies AC-DS-009.2 (ui-interaction).
- TEST-DS-036 verifies AC-DS-029.1, AC-DS-029.2 (unit and conformance on the view dump).

### TEST-DS-010 — Token values and density switch

- **Verifies:** AC-DS-001.2, AC-DS-003.1, AC-DS-004.1, AC-DS-005.3
- **Method:** unit over `theme_tokens` for all four pairs.

### TEST-DS-011 — Control row golden images

- **Verifies:** AC-DS-005.1, AC-DS-005.2, AC-DS-003.2
- **Method:** golden-image, scale factors 1.0 and 2.0, both themes and both densities.

### TEST-DS-012 — Pointer targets

- **Verifies:** AC-DS-006.1, AC-DS-006.2, AC-DS-006.3
- **Method:** ui-interaction on the component catalogue of `../components/`.

### TEST-DS-013 — Static token checks

- **Verifies:** AC-DS-001.1, AC-DS-002.2, AC-DS-002.3, AC-DS-007.1, AC-DS-008.2, INV-DS-002
- **Method:** static-analysis run by the stack gate.

### TEST-DS-014 — Radius, shadow and motion values

- **Verifies:** AC-DS-007.2, AC-DS-008.1, AC-DS-009.1, INV-DS-003
- **Method:** unit.

### TEST-DS-015 — Fonts embedded

- **Verifies:** AC-DS-002.1
- **Method:** integration, with the `assets/fonts` directory absent from the working directory.

### TEST-DS-032 — Spacing fields and shell constants

- **Verifies:** AC-DS-004.2, AC-DS-005.4
- **Method:** unit. Three test functions: (a) for each field of `style.spacing` set by `build_style`, compare with the token of `egui-mapping.md` section 5 in all four pairs; (b) for each `ShellMetrics` function of the section 6.1 table, compare its return value with the `ThemeTokens` field named in its row in all four pairs; (c) compare `ShellLimits::VIEWPORT_MIN_W` and `ShellLimits::VIEWPORT_MIN_H` with `PanelMetrics::viewport_min_w` and `viewport_min_h` in all four pairs.

### TEST-DS-036 — Spacing system on the view dump

- **Verifies:** AC-DS-029.1, AC-DS-029.2
- **Method:** unit for the token values; conformance: `tools/layout_check.py` dumps the start-up frame of the built application (`record --view-dump`) and runs `tools/spacing_check.py --dump` on it at 1920 x 1080 and 1366 x 768; the same tool run on a dump of the build before WG-6997 reports touch, off-scale and misaligned findings.

### TEST-DS-033 — Reduced motion next frame

- **Verifies:** AC-DS-009.2
- **Method:** ui-interaction.

## 14. Edge cases

- `pixels_per_point` changes: every value above is in points and is unchanged; only physical size changes.
- A user sets Standard density while a Compact-sized popup is open: the popup is re-laid-out at the next frame.
- Missing glyph: drawn as the `.notdef` glyph of the chosen bundled font; no other font is used (ADR-0959).
- UI scale at 2.0 with Compact density: a 24 pt slot becomes 48 pt; visual sizes scale with it.

## 15. Resource constraints

- Token set: four `ThemeTokens` constants, each under 1 KiB of static data.
- Font data: at most 1.2 MiB total for the four files (`index.md` section 15).

## 16. Platform considerations

Values are identical on native and browser. Browser text is rendered by egui through the same
font files; subpixel positioning is off in both hosts so that glyph positions are integer pixels
at scale 1.0.

## 17. Security considerations

Font files are bundled and verified by hash in AC-DS-002.2; no runtime font download exists.

## 18. Interaction behaviour

Section 10 is the state ladder. Keyboard focus visibility and pointer hover apply to every control
of `../components/`.

## 19. Testing requirements

See section 13.

## 20. Acceptance criteria

The `AC-DS-*` headings in this file, sections 11 and 13.
