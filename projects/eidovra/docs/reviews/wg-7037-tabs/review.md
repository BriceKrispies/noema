# WG-7037 - Tab strips: why they look flat and misaligned, and one rule set for all of them

Review only. Nothing in `spec/` was changed and nothing was built or run. Evidence is measured from the current build's screenshots
(`edit-1920x1080.png`, with `edit-1366x768.png` and `edit-1024x640.png` and their view dumps for geometry), the owner's screenshot, the
owner's reference image `spec/frontend/mockups/reference/pixel-edit-top-left.png`, the spec text, and a window of the reference editor open locally used only
for comparison. Images are in `images/`. Colours are the dark theme unless stated; contrast is the WCAG ratio.

## 1. Verdict in four lines

1. The owner's word "raised" is half right. The selected tab is not joined to its panel and has no edges, which is what "flat" is. But
   "raised" by a lighter fill, a bevel or a shadow is the wrong fix here: the surface tones in this theme are 1.13 to 1.55 apart, so
   elevation by tone cannot be seen, and shadows are banned (`tokens.md` section 7). What reads as raised is **continuity plus an edge**:
   the selected tab is the same surface as the body, has an edge on top and sides, and is open at the bottom.
2. The build deviates from the owner's own reference: the reference draws a 1 pt bright outline on the selected tab, a strip line, and a
   tab that sits above its neighbours. The build draws a fill and a 2 pt underline and nothing else.
3. "They don't align" has four separate measurable causes (section 2.5), not one.
4. The spec contradicts itself on tabs (three different descriptions, section 3.1), so the build followed the loosest of them.

## 2. Diagnosis, with measurements

Test subject: the left dock strip, frame inner box x 45..358, strip rows y 61..84 (24 pt), body from y 85. See
`images/diag-dock-strip-annotated-5x.png`, `images/diag-tab-padding-3x.png`, `images/diag-tone-ladder.png`.

### 2.1 The selected tab does not join the body (confirmed)

Pixel column x=60 down the Palettes tab:

| y | colour | what |
|---|---|---|
| 59 | `#1B1D21` | `app_background` gutter |
| 60 | `#3A404A` | frame border (`divider`) |
| 61..82 | `#1F4470` | selected fill = `selection_bg` |
| 83..84 | `#3D8BD9` | 2 pt accent underline |
| 85.. | `#22252A` | body, `panel` |

The tab's fill is a different colour from the body (`selection_bg` vs `panel`, 1.55:1) and the underline is a hard accent line **between**
the tab and the body. The tab therefore reads as a button sitting on top of a strip, not as a flap of the panel. The Noema `Tab` element
says the underline "replaces the strip's line under the tab and reads as joined to the panel below" (`noema/docs/design/ui-elements.md`
4.7), but that only works when a strip line exists to be replaced. There is none: the strip (`sunken` `#16181C`) runs straight into the
body (`#22252A`, 1.16:1 apart) with no 1 pt line at y=84 or 85 anywhere. So the underline is not a join, it is a bar.

### 2.2 Selection is shown by fill colour alone, and the tones cannot carry elevation (confirmed)

| Pair | Contrast |
|---|---|
| `panel` on `sunken` | 1.16 |
| `raised` on `panel` | 1.13 |
| `raised` on `sunken` | 1.30 |
| `selection_bg` on `panel` | 1.55 |
| `hover` on `sunken` | 1.42 |
| `divider` on `panel` / `sunken` | 1.47 / 1.70 |
| `accent` on `panel` / `sunken` | 4.31 / 4.99 |

Every neutral step is below 1.6:1. The only high-contrast, high-chroma thing in a tab is the accent. Consequences:

- A lighter "raised" fill (`raised`, as `chrome.md` 5.1 says for document tabs) would be a 1.13:1 step: invisible. This is why the owner's
  instinct to make it "raised" by tone would not work.
- Selection currently relies on a blue wash plus a 2 pt line. The line is itself weak against the wash: `accent` on `selection_bg` is
  2.78:1, below the 3:1 non-text floor, so the underline and the fill compete instead of reinforcing each other.

### 2.3 No edges, no headroom (confirmed)

- Row y=60 is the frame border, row y=61 is the tab's first row (measured on all three window sizes): the tab touches the border, so
  there are 0 pt above it. A selected tab cannot stand above its neighbours when the strip is exactly tab-high and flush to the top.
- There is no outline on any side of the selected tab (x=49 is the fill's first column with only anti-aliased corner pixels) and none on
  the unselected tab (Tilesets is `#16181C` on `#16181C`: it has no shape at all). The dividers between tabs that `chrome.md` 5.1 and
  `view-models.md` specify (1 pt `divider`) are not drawn.
- Only the top corners are rounded (radius 4), which is right; the bottom edge is a hard accent line, which is why the shape reads as a
  pill with an underline rather than a tab.

### 2.4 Underline vs fill (confirmed)

Both say "selected" on the same element, in two different mechanisms (wash and bar), at 2.78:1 against each other. In every mature editor
below, selection is one mechanism that has a clear edge (the shape), plus at most one accent that is high contrast to its surround.

### 2.5 Misalignment: four causes (all measured)

Per tab, distance from the tab edge to the icon art and from the label's end to the tab's right edge (`images/diag-tab-padding-3x.png`):

| Tab | width | left pad | right pad | icon art h | icon to label gap |
|---|---|---|---|---|---|
| Palettes | 100 | 21 | 17 | 12 | 10 |
| Tilesets | 100 | 20 | 20 | 12 | 8 |
| Brushes | 96 | 16 | 16 | 14 | 8 |
| Viewport | 100 | 16 | 14 | 11 | 8 |
| Timeline | 100 | 18 | 17 | 10 | 8 |
| Properties | 114 | 21 | 18 | 9 | 9 |
| Selection properties | 172 | 23 | 22 | 12 | 9 |

1. **Padding is not the specified 8 pt.** It is 14 to 23 px, and different on every tab. Cause: a 96 pt minimum width (`chrome.md` 5.1)
   with the content centred in it, plus per-tab widths that the view estimates at 8 pt per label byte because it cannot measure text
   (`view-models.md`, ledger of WG-6729). So content never starts at the same offset from the tab edge, and the tab is not "label
   plus 16".
2. **Icons are not one size.** The icon art is 9 to 14 px tall and 9 to 14 wide inside a nominal 16 box (drop 9x12, grid 12x12, brush
   14x14, film strip 12x10, list 12x9). The glyph tab icons are `ui:glyph.*` colour art, but Brushes and Selection properties use
   `ui:tool.*` art of a different style, so the row has two icon families.
3. **Icon colour does not follow the label colour.** Tilesets (unselected) has an icon of `#FFFFFF` next to a label of `#A3A9B3`: the
   inactive icon is the brightest thing in the strip. Palettes (selected) has an icon of `#3272B2` on `#1F4470`: 1.98:1, nearly
   invisible, next to a label of `#E6E8EB` (8.07:1). Icons are colour art from the icon palette, not tinted by the label's state.
4. **Content is not on the strip's alignment lines.** The tab starts 4 pt inside the frame (correct, `tokens.md` 4.1) but the label
   starts about 40 to 43 px in while the body's content line is 8 pt in, so the first tab's text sits on no line shared with anything below
   it. Vertical: with a 2 pt underline the visible tab is 22 rows; labels are centred about 11.0 and icons about 11.5, within 1 px of
   each other, so the baseline itself is acceptable (a result: that suspect is mostly not the problem). Vertical alignment becomes a
   problem only if the underline moves to the top (section 4 fixes the centre line at 12.5).

### 2.6 Suspects that tested clean

- Tab narrower than content: no. Every tab is wider than its content (right pad 14 to 22 px). The asymmetry (left 21, right 17 on
  Palettes) is the icon art's inset in its box, not a clipping problem.
- Icon/label baseline: 1 px at worst (above). Not the cause.
- Overflow at 1366 and 1024 windows: all tabs fit (`Selection properties` ends 4 pt before the strip end at 1911 of 1915); overflow is
  never exercised in the current screenshots.

## 3. Comparison and spec findings

### 3.1 What the spec says now (and where it disagrees with itself)

| Source | Selected tab | Join | Marker |
|---|---|---|---|
| `design-system/chrome.md` 5.1, 5.2 | document: `raised`; panel: `panel`, "merges into the body" | yes (panel tabs) | 1 pt top edge `accent`; 1 pt `divider` between tabs |
| `application-shell/view-models.md` (`view.dock`) | `panel` | yes | 1 pt top edge `accent`; divider at right edge except last |
| `design-system/egui-mapping.md` item 13, ADR-1646, Noema `Tab` | `selection_bg` | "joined underline" | 2 pt **bottom** underline `accent` (`tab_underline_w` 2) |
| `design-system/egui-mapping.md` `ds.controls` | `tab_fill` `sunken`, `tab_active_fill` `selection_bg` | | `tab_underline` `accent`, w 2, `tab_radius` 4 |
| `mockups/reference/pixel-edit-top-left.md` | accent fill, underline "that joins it to the panel" | | |
| `mockups/reference/pixel-edit-top-left.png` | blue fill, **1 pt bright outline top and sides**, strip line, underline on that line | | |
| `panels/animation-timeline.md` | tab names the panel (film-strip icon, "Timeline"); no title row | | |

The build follows ADR-1646 (third and fourth rows). The older chrome.md/view-models description (merge into body, top edge) was never
removed, so the spec has two live answers. The reference image has a feature (outline top and sides on selected tab, faint edge on the
inactive tab, strip line) that no spec table lists.

### 3.2 Mature editors (observed or from knowledge; nothing copied)

`images/compare-references.png` holds the local screenshot of the reference editor (default theme), the owner's reference and the current build.

| Editor | Selected tab | Join with body | Unselected | Accent |
|---|---|---|---|---|
| the reference editor (observed locally) | body fill, dark edge top and sides | open at the bottom, strip line broken under it | strip colour, no edge | none; the tab shape is the selection |
| VS Code | editor-background fill, same as the editor body | no line under it | tab-bar fill, 1 px separators | 1 px top bar (optional, theme dependent) |
| Blender | lighter fill than inactive, rounded top | continuous with region header | darker, no edge | none |
| Krita | docker tab: lighter fill + side edges | continuous with docker body | darker | none |
| Photoshop | panel tab: lighter fill, top edge | continuous with panel body | darker | none |

Pattern: in all five the selection is carried by **surface continuity with the body and edges**, never by a hue on a separated pill. Where
an accent exists (VS Code) it is a 1 to 2 px bar at the **top**, away from the join, so the bottom stays open.

### 3.3 Where the owner is wrong, and where right

Right: the tab should look attached and slightly above. Wrong: that does not come from a lighter or "raised" colour (1.13:1) or from any
shadow (banned). It comes from (a) same surface as body, (b) a 1 pt edge on top and sides, (c) the strip line broken under it, and
(d) 2 pt of headroom so it is physically taller than its neighbours. Also, the owner's own reference has a blue selected fill; the blue
fill and a true join cannot coexist (a blue tab cannot be the same surface as a grey body), so the owner has to choose between the
reference's blue (option B below) and a true join (option A, recommended).

## 4. The proposed rule set (applies to every tab strip)

Rule set A, "connected tab". Units are points (1 pt = 1 px at the reference density). Tokens are existing unless marked **new**.

### 4.1 Geometry (strip = `tab_strip_h` 24, unchanged)

Rows are counted from the strip top.

| Item | Rule |
|---|---|
| Strip fill | `sunken`, full inner width of the frame |
| Strip line | 1 pt `divider` on row 23, the strip's last row, across the full strip width; **broken under the selected tab** |
| Selected tab | rows 0..23 (24 tall, 2 pt taller than the others, covers the strip line); top corners radius `Radii::control` (4), bottom corners 0 |
| Selected fill | **`panel`**, the surface of the body below (see D5 for the viewport group) |
| Selected edge | 1 pt `divider` on the top and both sides, no bottom edge. New token **`ds.tab.edge`** := `divider` (`#3A404A` dark, `#C9CED6` light) |
| Selected accent | 2 pt bar in `accent`, rows 0..1, across the tab width, clipped to the rounded top corners. Existing `tab_underline_w` 2 and `tab_underline`, **moved from bottom to top** (section 4.5, reversal R1) |
| Unselected tab | rows 2..23 (22 tall, `ds.space.xxs` below the selected tab's top); no fill and no edge at rest (the strip shows), top radius 4 on hover |
| Unselected separator | 1 pt `divider`, 16 pt tall (rows 4..19), between two **adjacent unselected** tabs only; none next to the selected or hovered tab (section 4.5, reversal R3) |
| Hover (unselected) | fill `hover` rows 2..23, top radius 4, label `text_primary`; selected tab does not change on hover |
| Press | the existing `pressed` fill on the unselected tab |
| Focus | the 1 pt `focus_ring` outline inside the tab rectangle (`tokens.md` section 10), unchanged |
| Disabled tab | label and icon `text_disabled`, no hover |

### 4.2 Sizes and spacing ladder

| Item | Value | Token |
|---|---|---|
| Tab inner padding, each side | 8 | `ds.content_inset` = `ds.space.m` |
| First tab from the frame's inner left edge | 4 | `ds.space.xs` (unchanged) |
| Gap between tabs | 0 (tabs are adjacent; the separator is drawn inside the tab's right edge) | `ds.space.none` (unchanged) |
| Last tab ends at least | 4 before the strip end | `ds.space.xs` (unchanged) |
| Icon box | 16 x 16, art at most 12 x 12 centred in it | `ds.space.s` icon size 16 |
| Icon to label | 6 | `Controls.icon_gap`, `ds.space.s` |
| Tab width | `8 + icon 16 + 6 + label width + 8` for a tab with an icon; `8 + label + 8` without; **no minimum for panel tabs**; document tabs keep minimum 96 and maximum 200 with the extra width after the label (before the close glyph), never centred |
| Content centre line | one line, row 12.5 (centre of rows 2..22, the area between the accent bar and the strip line): the 16 icon box and the label's cap-height box are both centred on it, selected and unselected alike, so labels do not move when the selection moves |

### 4.3 Colours (dark / light) with contrast

| Part | Colour | Dark | Light | Contrast |
|---|---|---|---|---|
| Selected label | `text_primary` on `panel` | `#E6E8EB` on `#22252A` | `#1A1D22` on `#F5F6F8` | 12.52 / 15.63 |
| Unselected label | `text_secondary` on `sunken` | `#A3A9B3` on `#16181C` | `#4A5059` on `#DDE0E5` | 7.52 / 6.14 |
| Hovered label | `text_primary` on `hover` | `#E6E8EB` on `#2F343C` | `#1A1D22` on `#E2E6EC` | 10.20 / 13.49 |
| Accent bar | `accent` on `panel` | `#3D8BD9` on `#22252A` | `#1F6FD1` on `#F5F6F8` | 4.31 / 4.57 (non-text floor 3) |
| Edge | `divider` on `sunken` / `panel` | `#3A404A` | `#C9CED6` | 1.70 / 1.47 dark, 1.19 / 1.46 light |

The edge is 1.2 to 1.7:1, below 3:1. That is deliberate and not a failure: the edge is a shape cue, not the sole carrier of state. The
state is carried by three independent signals that each pass: the 4.31:1 accent bar, the bolder label (`body_strong`) in `text_primary`
(12.52:1 against the unselected 7.52:1) and the open join with the body. A greyscale or low-vision reading still gets the bar and the
label.

### 4.4 Icon rules

1. The icon is drawn in the label's state colour: selected `text_primary`, unselected `text_secondary`, hovered `text_primary`. It may
   never be brighter than its label (today Tilesets' icon is `#FFFFFF` over a `#A3A9B3` label) and never below 3:1 against its tab
   surface (today Palettes' drop is 1.98:1 on `#1F4470`; on the new `panel` fill the same `#3272B2` is 3.06:1, which only just passes).
2. All tab icons are one family, drawn into the 16 box with 2 pt of safe margin (visible art at most 12, centred). The mixed
   `ui:tool.*` colour art in the Brushes and Selection properties tabs is replaced by tab glyphs from the same set as drop, grid, list,
   film strip and monitor (reversal R4, decision D6).
3. Icon-only tabs (overflow, section 4.6) are 32 wide (`8 + 16 + 8`) with the name in the tooltip.

### 4.5 Reversals of earlier decisions (for the owner)

| # | What changes | Earlier decision | Why |
|---|---|---|---|
| R1 | Selected fill `selection_bg` becomes `panel`; the 2 pt accent moves from the **bottom** edge to the **top** edge | ADR-1646 item 3 (accent roles: "selected tab fill and underline"), `egui-mapping.md` item 13, `ds.controls` `tab_active_fill`/`tab_underline`, Noema `Tab` 4.7; reference image | A bottom bar closes the tab off from its body; a blue fill cannot be the body's surface. Restores `chrome.md` 5.1/5.2 and `view-models.md` (panel fill, top edge), at 2 pt instead of 1 pt |
| R2 | Tab strip gets a 1 pt strip line broken under the selected tab | none states it for the build; `view-models.md` implies no line | Without it there is nothing to join to |
| R3 | Separators are 16 pt tall and only between adjacent unselected tabs, not full height and not at the selected tab | `chrome.md` 5.1 "full strip height", `view-models.md` | Full-height lines in a 24 pt strip are heavier than the edge they sit next to |
| R4 | Tab icons are one family, tinted by label state | ADR-1180 colour glyphs in tabs; `icons.md` 7.1 | Today icons out-shine or vanish against labels |
| R5 | No 96 pt minimum width for panel tabs; padding is exactly 8 | `chrome.md` 5.1 minimum 96 | Minimum plus centring is the cause of uneven padding |
| R6 | Selected tab is 2 pt taller than the others (headroom) | `tab_strip_h` single height | Gives the "raised" read without a shadow |

### 4.6 Overflow

When the natural widths do not fit the strip (strip width minus 4 minus, if needed, a 24 pt overflow button):

1. Shrink unselected tabs evenly, label ellipsised, to a floor of icon + 3 characters (about 64); the selected tab keeps its natural
   width up to 200.
2. If still too wide, unselected tabs become icon-only (32 wide); the selected tab keeps its label.
3. If still too wide, the tabs that do not fit are removed from the strip and listed by the `ui:icon.overflow` button (24 x 24 at the
   strip's right end, `chrome.md` 5.1, a menu-styled popup, `structure.md` 4); the active tab is always on the strip and is scrolled
   into view.
4. A strip with one tab has no overflow button and no separators (unchanged, `structure.md` 4).

### 4.7 Radius

`Radii::control` (4) on the top corners of selected, hovered and pressed tabs; bottom corners 0 so the tab sits flat on the strip line
and meets the body. The dock frame stays `Radii::panel` (6); the strip is inside the frame's border, the first tab 4 pt in, so the tab's
4 pt corner and the frame's inner corner do not touch. Radii stay in `{0, 4, 6}` (INV-DS-003 holds).

### 4.8 New tokens and host fields

No new colour values. New or changed fields of `Style.controls` (a Noema general `Tab` element change, `ui-elements.md` section 9, not an
Eidovra-specific one):

| Field | Value | Replaces / adds |
|---|---|---|
| `tab_active_fill` | `panel` (was `selection_bg`) | value change |
| `tab_accent` (bar colour), `tab_accent_w` | `accent`, 2 | rename of `tab_underline`, `tab_underline_w`; position top |
| `tab_edge` | `divider` | new |
| `tab_hover_fill` | `hover` | new |
| `tab_raise` | 2 | new (headroom of the selected tab) |
| `tab_sep_h` | 16 | new (separator height) |

## 5. Where it applies: every tab strip

The rule set is one element (the Noema `Tab` inside one `Row`), so it applies to every site below with no per-site rule. Sites that exist
now are marked built.

| Strip | Where | Status |
|---|---|---|
| Dock group tab strip, every group of every workspace (about 20 workspaces; `workspaces/*.md`, `preset(id)`) | `view.dock` | built for pixel_edit: Palettes / Tilesets, Brushes, Properties / Selection properties; others as workspaces are built |
| Single-tab groups: Viewport (document group), Timeline | pixel_edit | built; the rule gives one selected tab, no separators, strip line to the right of it |
| Document tabs (close glyph, unsaved mark, reorder, overflow) | `chrome.md` 5.1, `documents-and-fullscreen.md` | not built; Viewport is the one tab now; same rule, plus close glyph 12 px, 6 pt from the right |
| Floating dock windows | `docking.md` | same strip |
| Panel-internal tab rows: palette tools (analysis tab), scene pipelines (Profiles / Pipelines / Atlas sets / Sync), dependencies (Plan view), gen graph inspector ("header and tab strip", 24 + 24) | `panels/edit-palette-tools.md`, `scene-pipelines.md`, `dependencies.md`, `gen-graph-inspector.md` | not built; use the same element. Their strip line sits on the panel body (`panel`), so they select with the same fill `panel` over a `sunken` strip. `gen_graph_inspector` stacks a 24 pt title row on a 24 pt strip, which doubles the chrome; flagged, not decided here |
| Workspace tabs | `chrome.md` row 106 | no site in the spec found; if one appears, same rule |

Related but not tabs, so not covered: segmented controls (`anim-*` "segmented switch" under 320 pt, scene terrain rules, the tool-options
bar's Mode and Channel view). They must not use the tab look, so a selected segment never reads as a tab; recommend `selected_fill`
/`selected_edge` (a boxed selection) for them.

## 6. Mockups

`images/` contains: 

- `mockup-dock-strip-1x.png` and `mockup-dock-strip-3x.png`: Palettes / Tilesets, before, rule set A (recommended) and rule set B (the
  alternative that keeps the reference's blue).
- `mockup-states-1x.png` and `mockup-states-3x.png`: rule set A with a hovered tab, a third plain tab (separators), and the selection
  moved.
- `mockup-other-strips-1x.png` and `mockup-other-strips-3x.png`: the Timeline single-tab strip, and Properties / Selection properties
  (before, A, B).

They are drawn with PIL over the real screenshot: the strip is repainted, the real label and icon pixels are kept. Limits: the icons
keep their current art (so Tilesets' icon is still white in the mockup, which section 4.4 says must change), corners are drawn at 4x and
reduced, and the 3x file is a pixel enlargement of the 1x rendering, not re-rendered text.

## 7. Open decisions for the owner

| # | Decision | Options | Recommendation |
|---|---|---|---|
| D1 | Selected fill | A: `panel`, a true join, blue only in the 2 pt bar. B: keep `selection_bg` blue and add what the reference has (1 pt accent outline top and sides, strip line, underline on the line, 2 pt higher, inactive tab with a faint `raised` fill and edge) | A. It is what every mature editor does and it fixes "flat" by continuity. B is the lowest-change route to the reference image and is mocked up; choose it if the blue-filled selected tab is part of the intended identity. B reads as raised but still cannot join the grey body |
| D2 | Accent position | top bar (A) or keep bottom underline | top. A bottom underline closes the join. This reverses ADR-1646 item 3 |
| D3 | Separators | 16 pt, only between unselected tabs, or full height as `chrome.md` | 16 pt |
| D4 | Selected-tab headroom (2 pt taller than neighbours) | yes / no | yes. It is the only literal "raised" the theme can show without shadow; cost: the strip's top row is the accent bar |
| D5 | Document group: the viewport's first row is a `raised` toolbar (`#2A2E35`), the other groups' is `panel` (`#22252A`) | (a) viewport toolbar becomes `panel` so every selected tab is `panel`; (b) the selected tab takes the colour of the row below it per group (`chrome.md` 5.1: document tabs `raised`) | (a). One token, no per-group parameter on `Tab` |
| D6 | Tab icons | (a) one-colour masks tinted by label state; (b) keep colour glyphs and add a muted icon palette state | (a). Simplest to keep icons from out-shining labels; (b) adds an icon-palette array |
| D7 | Minimum tab width | remove for panel tabs (A); keep 96 | remove; the minimum with centred content is what makes padding uneven |
| D8 | Spec cleanup | pick one description of tabs and delete the other two (`chrome.md` 5.1/5.2, `view-models.md`, `egui-mapping.md` item 13 and `ds.controls`) | do it with D1 to D7 so the spec has one answer; add a mockup-level check (a rendered strip with the three states) rather than prose |

## 8. Dependency order if accepted (no durations)

1. Decide D1 to D7 (D1 first: it fixes the token values).
2. Noema `Tab` element: top bar, side edges, hover fill, raise, separator, strip line broken under the selected tab (general change, in
   Noema; `ui-elements.md` 4.7 and 9).
3. Spec: one tab description (chrome.md 5, view-models `view.dock`, `ds.controls`), the new `Controls` fields, REQ-DS-026 restated (one
   accent bar on exactly the selected tab).
4. Eidovra: `view.dock` uses the element (no hand-built fill/edge/divider nodes), tab widths are measured by the host not estimated,
   the viewport toolbar surface (D5), tab glyph family (D6).
5. One round render of pixel_edit at the three window sizes to judge the strips against the reference, then land.

## Built result and critic round (owner decision of 2026-12-14)

Built from Noema branch wg-7037 (1ee5e3fa) and this branch; screenshots `images/built-edit-1920x1080.png`, `images/built-edit-1024x640.png`, 3x crops `images/built-dock-palettes-3x.png`, `built-dock-properties-3x.png`, `built-timeline-3x.png`, `built-viewport-3x.png`; the view dump is `built-1920x1080.view-dump`.

A fresh critic measured the screenshots. Fixed: the selected tab is the body's surface (`#22252a` over a `#16181c` strip), with a 1 px edge and the 2 px accent bar, and the strip line is broken under it; tab height, content line, padding (8 on each side) and icon and label tint are identical in all five groups at both sizes; the first tab is flush and shares the frame's rounded corner, with no sliver and no overpaint.

Open findings from that round (not fixed in this branch; each is a follow-up):
1. Should fix: the Timeline tab is `panel` but the transport toolbar band under it is `raised` (`#2a2e35`), so the join is not open there. The Viewport toolbar was changed to `panel`; the timeline toolbar needs the same (`panel/timeline`).
2. Should fix: the first tab draws its own left edge beside the frame's border, so the left line is 2 px over the tab's height and 1 px below. The first tab should omit its left edge.
3. Nit: the accent bar sits one row below the 1 px top edge; the bar could replace the edge on the selected tab.
4. Nit: the 1 px outline icon beside the bold selected label reads light.

## Follow-up: the critic's two should-fix findings

1. Any toolbar band directly under a tab strip has the `panel` surface (`chrome.md` section 5.1, "Body join"): the viewport toolbar is filled `panel`, and the timeline's transport toolbar (timeline round 8) has no fill, so the `panel` body shows. Measured in `images/built2-edit-1920x1080.png`: the selected Timeline tab and the body under it are both `#222529`.
2. A selected tab that starts the strip draws no left edge; the frame's border is the only line. Measured: at x=44..46 on rows inside the tab and below it the pixels are `#3a404a` (border), `#222529`, `#222529`, so the border is 1 px the whole height. The rule is in the host (`selected_tab_rects`, with a unit test).

Crops: `images/built2-dock-palettes-3x.png`, `built2-timeline-3x.png`, `built2-dock-properties-3x.png`; full window `built2-edit-1920x1080.png`, `built2-edit-1024x640.png`.
