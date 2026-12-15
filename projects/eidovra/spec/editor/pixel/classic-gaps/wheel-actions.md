# Parity gaps: mouse wheel actions and Drag Value targets of the sprite editor

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-1121 to REQ-PXL-1123 and TEST-PXL-1121 to TEST-PXL-1123. Decision: ADR-1271.
The commands that the actions issue are those of `colour.md`, `brushes.md`, `structure/layers.md`, `structure/cels.md`, `timeline/playback.md`, `frontend/viewport/commands.md` and `editor-options-gaps.md` §4; this file adds no command. The keymap record of `shortcuts/index.md` §2.3 is unchanged by this file (section 7).

Sources, fetched 2026-12-12. The pixel editor Mouse Wheel page (https://www.pixel-editor.org/docs/mouse-wheel/) lists the default wheel actions for the two states of the preference "Zoom with scroll wheel" and says that Edit > Keyboard Shortcuts > Mouse Wheel sets the action of the wheel with an extra key held. The Drag Value page (https://www.pixel-editor.org/docs/drag-value/, available since v1.3-beta12) says that a key held while the mouse moves changes a value, with a direction and a pixel distance per unit, and that Ctrl+Alt changes Brush Size at 4 pixels per unit by default. The Preferences page (https://www.pixel-editor.org/docs/preferences/) has the Editor options "Zoom with scroll wheel" (on by default), "Zoom from center with scroll wheel" and, for macOS only, "Zoom sliding two fingers up or down". The Keyboard Shortcuts page (https://www.pixel-editor.org/docs/keyboard-shortcuts/) only links the two pages above. The release notes (https://www.pixel-editor.org/release-notes/) say that v1.3-beta12 added simulating the wheel with a key shortcut and a mouse drag, that v1.3-beta7 fixed Alt+wheel scrolling through tiles, that v1.3.15 fixed wheel zoom with the quick Zoom tool and that v1.3.17-beta1 lets mouse buttons, X1 and X2 included, be assigned to drag values. The source (`src/app/ui/key.h`, `src/app/ui/editor/state_with_wheel_behavior.cpp` and `data/gui.xml`, read 2026-12-12; descriptions here are in the spec's own words) has 24 wheel actions, the same list for the wheel and for Drag Value, a default mapping chosen by modifiers when the user has no customised wheel binding, and one default drag row (`BrushSize`, Ctrl+Alt, vector 4,0). The default gui.xml has no customised wheel row. Rows below marked "source" are read from the code and are not on the documentation pages; where the code and the pages disagree the page is followed. pixel editor documents no drag gesture on numeric fields: the only drag that changes a value is Drag Value, and the numeric drag field of Eidovra is a different, UI-wide gesture (section 6.3). Where the pages and the code are silent, the behaviour below is an Eidovra decision (ADR-1271).

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-1121 | The default wheel mapping of the sprite canvas and its two preferences |
| Requirement | REQ-PXL-1122 | The effect of each wheel action: step, bounds, command |
| Requirement | REQ-PXL-1123 | Drag Value targets and the numeric drag field |
| Type | type:WheelAction | The value or view that one wheel unit changes |
| Type | type:ToolGroup | The ordered tool groups that two wheel actions step through |

## 2. Wheel action and unit

### type:WheelAction

- **Owner:** PXL

```rust
/// Serial form (never stored by this file): the variant name in snake_case, as for ToolId (ADR-0202).
pub enum WheelAction {
    None, Zoom, VScroll, HScroll,
    FgColor, BgColor, FgTile, BgTile,
    Frame, BrushSize, BrushAngle,
    ToolSameGroup, ToolOtherGroup, Layer,
    InkType, InkOpacity, LayerOpacity, CelOpacity, Alpha,
    HslHue, HslSaturation, HslLightness,
    HsvHue, HsvSaturation, HsvValue,
}
```

The variants are the 25 values of the pixel editor action list (`None` and 24 actions). `None` does nothing and consumes the event.

**Unit.** A wheel event over the sprite canvas carries a delta with unit `Line` or `Pixel` (`frontend/interactions/input-mapping.md` §2.2). The event is converted to a signed count `k` of notches, positive for Down notches and negative for Up notches, where an Up notch is the direction that gesture G-03 maps to `ZoomStep::In`. A `Line` delta is `k` notches as delivered. A `Pixel` delta is accumulated per surface and per gesture, and one notch is counted each time the accumulated absolute value reaches `WHEEL_LINE_PT` (40 logical points), which is then subtracted, the rule of G-31. `VScroll`, `HScroll` and a `Pixel` delta with a non-zero horizontal component are not converted: they use the rows G-30, G-06 and G-07 as they stand. The text of the Mouse Wheel page names macOS columns with the directions reversed; that is natural scrolling, which the platform removes before it delivers the delta, so one table holds on every host.

**Increase direction.** Each action with a value has an increase notch: the notch that raises the value (`Down` unless the table says `Up`). Drag Value uses it (section 6).

## 3. The default mapping (REQ-PXL-1121)

The context is the sprite canvas: the Document region of an active sprite with the pointer over it (the Canvas context of `shortcuts/index.md` §2.2). Wheel events elsewhere keep their own rules (the timeline's Ctrl+wheel zoom in `frontend/panels/animation-timeline.md`, the tile picker in `frontend/panels/tilesets.md`, the other viewports in `input-mapping.md` §2.2). The modifiers are matched in this order, the first row that matches wins, and a modifier a row does not name is ignored:

| # | Modifiers held | `editor.zoom_with_wheel` on (default) | `editor.zoom_with_wheel` off | Source |
|---|---|---|---|---|
| 1 | the quick or selected Zoom tool is active | `Zoom` | `Zoom` | release note v1.3.15 and source |
| 2 | Alt and Shift | `BgColor`, or `BgTile` when the active layer is a tilemap layer | same | source |
| 3 | Alt | `FgColor`, or `FgTile` when the active layer is a tilemap layer | same | source |
| 4 | Ctrl and Shift | `Frame` | `Zoom` | source |
| 5 | Ctrl | `Zoom` | `Zoom` | owner decision 2026-12-13 (WG-6866) for the column on, which was `BrushSize` on the Mouse Wheel page; Mouse Wheel page for the column off |
| 6 | Shift, or a horizontal wheel delta | `HScroll` | `HScroll` | Mouse Wheel page |
| 7 | none | `Zoom` | `VScroll` | Mouse Wheel page |

Direction of the page rows: with the preference on, an Up notch zooms in, a Down notch zooms out, Shift and an Up notch scrolls left, Shift and a Down notch scrolls right, Ctrl and an Up notch zooms in and Ctrl and a Down notch zooms out (the owner's decision of 2026-12-13, WG-6866: hold Ctrl and turn the wheel to zoom at the pointer; the Mouse Wheel page has the brush size here, which stays an action a user can bind to Ctrl with the `wheel` keymap list of section 7); with the preference off, an Up notch scrolls up, a Down notch scrolls down, the Shift rows are the same, and Ctrl and an Up notch zooms in. The other rows follow the increase direction of section 4.

Rules:

1. **Preferences.** `editor.zoom_with_wheel` (default on) selects the column. `editor.zoom_from_centre_wheel` (default off) selects the anchor of every zoom of this table: `ZoomAnchor::ViewCentre` when on, `ZoomAnchor::Screen` at the pointer when off. Both are the existing preference rows of `classic/part-d-preferences.md` §1.6; this file adds no preference. The macOS-only "zoom sliding two fingers" setting is the value `Zoom` of `ViewportPrefs.wheel` for `Pixel` deltas (G-31) and needs no row.
2. **Layering over the viewport rows.** In the sprite canvas the table above takes the place of G-03, G-05, G-06 and G-30 of `input-mapping.md` §2.2: the column on gives G-03 for the unmodified wheel and G-06 for Shift, and the column off gives G-30 and G-06. Ctrl+wheel is zoom in both columns in the sprite canvas (the zoom of G-05 with the anchor of rule 1, owner decision 2026-12-13, WG-6866; the window applies it one table step per notch, `viewport/state.md` section 3.8), and G-05 as written in every other orthographic view. The `Pixel` delta rows G-07 and G-31 and `ViewportPrefs.wheel` are unchanged.
3. **Consumed.** A wheel event over the sprite canvas is always consumed, including one whose action does nothing, so a browser page never scrolls under the editor.
4. **Tilemap layers.** Rows 2 and 3 choose the tile action when the active layer is a tilemap layer and the colour action otherwise; pixel editor switches by the colour bar being in tile mode, which Eidovra derives from the active layer.
5. **Other modifier sets.** Ctrl with Alt is row 3; any set with Alt is row 2 or 3. A row names no Mod+Shift+Alt combination beyond these.
6. **Other actions.** `Alpha`, `HslHue`, `HslSaturation`, `HslLightness`, `HsvHue`, `HsvSaturation`, `HsvValue`, `InkType`, `InkOpacity`, `LayerOpacity`, `CelOpacity`, `Layer`, `BrushAngle`, `ToolSameGroup`, `ToolOtherGroup` and `Frame` for a modifier set other than row 4 have no default binding in pixel editor; they are reached by rebinding the wheel or by a Drag Value, which is the keymap question of section 7.

## 4. The effect of each action (REQ-PXL-1122)

`k` is the signed notch count of section 2, `c` is the event's number of notches `|k|`, and the effect is applied once per event as one command. "Increase" is the increase notch. Where an action cannot apply (the condition of the last column is false) the event does nothing, issues no command and is consumed.

| Action | Increase notch | One notch does | Bounds | Command issued | Applies when |
|---|---|---|---|---|---|
| `Zoom` | Up | one `ZoomStep::In` (Up) or `Out` (Down) | the ends of the ladder `DISPLAY_ZOOM_STEPS` | `cmd:viewport.set_zoom`, once per notch | always |
| `VScroll` | Up scrolls up | G-30: `WHEEL_LINE_PT` points | none | `cmd:viewport.pan`, G-30 | always |
| `HScroll` | Up scrolls left | G-06: `WHEEL_LINE_PT` points | none | `cmd:viewport.pan`, G-06 | always |
| `FgColor` | Down | the foreground moves by one palette entry | 0 to the palette length minus 1, no wrap | `cmd:color.set_foreground` with the entry as `PixelValue` (`Indexed` for an Indexed sprite, else the entry's `Rgba` or `Gray`) and `sprite: Some(active)` | the sprite has a palette |
| `BgColor` | Down | as `FgColor` for the background | as `FgColor` | `cmd:color.set_background` | as `FgColor` |
| `FgTile` | Down | the selected tile of the tile picker moves by one tile | 0 to the tile count minus 1 (tile 0 is the empty tile), no wrap | the view selection `SelectionTarget::Tile` of the picker (`frontend/panels/tilesets.md`; no command, as a click in the picker) | the active layer is a tilemap layer with a tileset |
| `BgTile` | Down | the background tile moves by one tile | as `FgTile` | the session value `bg_tile` (§7; no command) | as `FgTile` |
| `Frame` | Up | the active frame moves forward by one frame | wraps modulo the frame count | `cmd:frame.seek` with the frame reached, once per event | the sprite has a frame |
| `BrushSize` | Down | the diameter of the active tool's built-in brush changes by one pixel | `limit.brush_dim_min` to `limit.brush_dim_max` (1 to 256) | `cmd:tool.set_settings` for the active tool with `BuiltInBrush.diameter` changed | the active tool is a stroke tool whose `brush` is `BuiltIn` |
| `BrushAngle` | Down | the angle changes by one degree | the angle is read as whole degrees `round(deg(θ))`, moved, reduced modulo 180 and stored as radians (the normal range `[0, π)` of `brushes.md` §3.4) | `cmd:tool.set_settings` with `BuiltInBrush.angle` changed | as `BrushSize` |
| `ToolSameGroup` | Down | the active tool moves one step in its tool group (section 5) | wraps in the group | `cmd:tool.select` | the active tool is in a group (`TileDraw` is not) |
| `ToolOtherGroup` | Down | the active tool becomes the remembered tool of the next group (section 5) | wraps over the 12 groups | `cmd:tool.select` | the active tool is in a group |
| `Layer` | Up | the active layer moves to the next layer in browse order | wraps | `ui.layer_step { offset }` with `offset = -k` of the event (Up notches are positive offsets), the command of `editor-options-gaps.md` §4 | the sprite has a layer |
| `InkType` | Down | the ink mode of the active tool moves one entry along `Simple`, `AlphaCompositing`, `CopyAlphaColor`, `LockAlpha`, `Shading` (`tools/ink-modes.md` §1) | the ends of the list, no wrap | `cmd:tool.set_settings` with `ink` changed; the result is refused as `err:tool.invalid_combination` for a tool that cannot take it, and the event then does nothing | the active tool uses the ink (`ink-modes.md` §1) |
| `InkOpacity` | Down | the ink opacity of the active tool changes by `trunc(255 / 10)` = 25 | 0 to 255 | `cmd:tool.set_settings` with the ink opacity field changed | the ink opacity field exists (audit row C15 owns it; until it is in `ToolSettings` the action does nothing) |
| `LayerOpacity` | Down | the active layer's opacity changes by 25 | 0 to 255 | `cmd:layer.set_properties` with `patch.opacity` | the active layer is an unlocked image layer |
| `CelOpacity` | Down | the active cel's opacity changes by 25 | 0 to 255 | `cmd:cel.set_properties` with `patch.opacity` | the active layer is an unlocked image layer and has a cel in the active frame |
| `Alpha` | Down | the foreground alpha changes by 25 | 0 to 255 | `cmd:color.set_foreground` with `PixelValue::Rgba` and the new alpha | the foreground is `Rgba` |
| `HslHue` | Down | the foreground hue changes by 10 degrees | 0 to 360, no wrap | `cmd:color.set_foreground` with `PixelValue::Rgba` from `colour.rgb_of_hsl` | the foreground is `Rgba` |
| `HslSaturation`, `HslLightness` | Down | the component changes by 0.04 | 0 to 1 | as `HslHue` | as `HslHue` |
| `HsvHue` | Down | the hue changes by 10 degrees | 0 to 360, no wrap | `cmd:color.set_foreground` from `colour.rgb_of_hsv` | as `HslHue` |
| `HsvSaturation`, `HsvValue` | Down | the component changes by 0.04 | 0 to 1 | as `HsvHue` | as `HslHue` |

Rules:

1. **Notches in one event.** An event of `c` notches changes the value by `c` steps of the table in one command, with the result computed from the value before the event and clamped or wrapped once. The sign is `+` for Increase notches and `-` for the others.
2. **Opacity and alpha steps.** One notch is `trunc(255 * 1 / 10)` = 25 (pixel editor adds 25.5 and rounds; Eidovra keeps whole numbers so the value is exact): for `c` notches the change is `trunc(255 * c / 10)`.
3. **Colour model values.** The hue, saturation, lightness and value are read from the 8-bit foreground by the functions of `classic-gaps/colour-ui.md` §3 (`colour.hsl_of_rgb`, `colour.hsv_of_rgb`), changed by the step and clamped, and written back by `colour.rgb_of_hsl` or `colour.rgb_of_hsv`; the alpha is kept. The hue is clamped to 0 to 360 (360 is the same hue as 0 and does not wrap).
4. **The palette position of the foreground.** The position `p` of `FgColor` is the index of the first palette entry equal to the foreground colour in every channel. When no entry is equal, a Down notch selects entry 0 and an Up notch the last entry. The same holds for `BgColor` with the background.
5. **History.** `Zoom`, scrolls, colour actions, tool, tile, frame, brush, ink and layer-selection actions change session state or the view and create no history entry. `LayerOpacity` and `CelOpacity` each create the history entry of their command, one per wheel event (so a held wheel turn creates one entry per event, as repeated key steps do).
6. **Brush actions.** A stroke tool for `BrushSize` and `BrushAngle` is a tool of `tools/stroke-model.md` §3.1 whose `brush` is `BuiltIn`; with a `Library` brush the actions do nothing.

## 5. Tool groups

### type:ToolGroup

- **Owner:** PXL

```rust
/// The 12 groups of the pixel editor tool strip, in strip order (data/gui.xml, read 2026-12-12). A tool belongs to at most one group.
pub const TOOL_GROUPS: [&[ToolId]; 12] = [
    &[RectangularMarquee, EllipticalMarquee, Lasso, PolygonalLasso, MagicWand],
    &[Pencil, Spray],
    &[Eraser],
    &[Eyedropper],
    &[Zoom, Hand],
    &[Move, Slice],
    &[PaintBucket, Gradient],
    &[Line, Curve],
    &[Rectangle, FilledRectangle, Ellipse, FilledEllipse],
    &[Contour, Polygon],
    &[Blur, Jumble],
    &[Text],
];
```

`TileDraw` is in no group: pixel editor draws tiles by a tile mode and not by a tool, so the two group actions do nothing while it is the active tool. `ToolState` (`colour.md`) gains the session-only field `group_tool: [Option<ToolId>; 12]` (never saved, each entry `None` at the start of a session): `cmd:tool.select` stores the selected tool in its group's entry. `ToolSameGroup` selects the member `k` positions after the active tool in its group (wrapping); `ToolOtherGroup` selects, in the group `k` positions after the active tool's group (wrapping), the entry of `group_tool` when it is `Some` and the first member of the group otherwise. The field is raised for ARCH `state-model.md` §2.

## 6. Drag Value and numeric fields (REQ-PXL-1123)

### 6.1 Drag Value targets

The Drag Value gesture of `classic-gaps/view.md` §2.2 (a `Hold:<chord>` with a `DragValueSetup { direction, points_per_unit }`) is generalised from the zoom target to every action of §4, as the pixel editor's drag uses the same action list as the wheel. For an action `A` with the setup `(direction, u)`:

1. `p0` is the pointer position when the chord is pressed, and the values of the action at that moment are recorded as the start values.
2. With `d` the displacement of the pointer from `p0` along `direction` (positive when it moves that way; the other axis is ignored) the unit count is `n = trunc(d / u)`, truncated toward zero, as for zoom.
3. Whenever `n` changes, the action is applied as if `|n|` notches in the increase direction (`n > 0`) or in the opposite direction (`n < 0`) had been delivered to the start values, once, by the rule of §4. The result is computed from the start values and `n`, never from the previous drag value, so a drag that returns to `n = 0` restores the start value and a clamp at a bound does not remember the overshoot.
4. The default setup of a target is `Up` and 24 for `Zoom` (ADR-1155) and `Right` and 4 for `BrushSize` (the pixel editor default); every other target uses `Right` and 4 until the user sets one (`points_per_unit` 4 to 200, `shortcuts/index.md` §2.1).
5. Releasing the chord ends the gesture and leaves the values where they are. No history entry is created by the gesture for any action but `LayerOpacity` and `CelOpacity`; for those two the gesture sends no command while it runs (the panels show the preview value, held in the interaction state as `PanelGesture::FieldScrub` holds it) and sends one command at the release, and Escape discards the gesture (the rule of `frontend/components/numeric-and-curves.md` §1.4). The release command is one history entry.
6. Drag Value bindings beyond the zoom binding of `view.md` §2.2 are stored by the `action` field of `DragValueSetup` (section 7).

### 6.2 the pixel editor's drag vector

pixel editor stores the drag as a vector (`4.0,0.0` for Brush Size) whose sign and component give the direction and the pixels per unit. The Eidovra pair `(direction, points_per_unit)` is the same information: `Right` and 4 for `4.0,0.0`, `Left` and 4 for `-4.0,0.0`, `Down` and 4 for `0.0,4.0`, `Up` and 4 for `0.0,-4.0`. A vector with both components non-zero has no Eidovra form; the dominant axis is not guessed and the import of such a row is refused by the key set rules (`classic-gaps/extensions.md` §5.2).

### 6.3 Numeric fields

pixel editor documents no drag on a numeric field. Every numeric drag field and slider of Eidovra follows one gesture, defined by REQ-UI-207 and REQ-UI-208 (`frontend/components/numeric-and-curves.md` §1 and §2); this file adds nothing to it and records it so that the audit row has one place:

| Aspect | Rule |
|---|---|
| Gesture | a press on the field and a horizontal move of at least `NUM_DRAG_START_PT` (2 points); only the horizontal displacement counts, a vertical move changes nothing (§1.2) |
| Step | `v = round(clamp(v0 + dx * step * m, min, max), decimals)` with `v0` the value at the press and `step` the field's step per point (§1.2) |
| Bounds | the field's `min` and `max` clamp the result; a non-finite result keeps `v0` (§1.2) |
| Modifiers | none `m = 1`, Shift `0.1`, Mod `10`, Shift and Mod together `1` (§1.2); a slider uses the absolute pointer position and Shift gives relative `dx` times 0.1 (§2) |
| Undo | no command during the drag; one command at the release when the value differs from `v0`, one history entry; Escape restores `v0` and sends nothing (§1.4) |
| Not a target | the sprite-canvas Drag Value of §6.1 is held-key drag over the canvas and does not act on a field; the brush size field of the context bar shows the value because both change `BuiltInBrush.diameter` |

## 7. Keymap integration (decided by the owner 2026-12-12 as recommended, WG-6836-f33-1)

The default table of §3 is the starting mapping. Rebinding it and the Drag Value targets is stored in the keymap record of `shortcuts/index.md` §1.1, which gains the optional list `wheel: Vec<WheelBinding>`:

```rust
pub struct WheelBinding { pub modifiers: HeldModifiers, pub action: WheelAction }   // held.space is always false; serial name of the action as in §2
```

- `wheel` holds only the overrides of the user, one record per modifier set of the Canvas context, sorted by the canonical text of the modifier set (`Shift`, `Alt`, `Mod` in that order) and then by the action name, like `modifiers` (`selection/drop-and-modifiers.md` §4A). An empty list (the default) means the table of §3. A record replaces the action of its modifier set for both values of `editor.zoom_with_wheel`; a record whose action is `None` makes that modifier set do nothing (the wheel is still consumed).
- `DragValueSetup` (`shortcuts/index.md` §2.1) gains `action: Option<WheelAction>`; absent means zoom, so every existing record stays readable. A `Hold:<chord>` entry in the Canvas context whose setup has an action runs the Drag Value of §6.1 for that action.
- The default table of `shortcuts/index.md` §5 gains the entry `Hold:Mod+Alt`, Canvas, drag value `BrushSize`, `Right`, 4 (the pixel editor default, §6.1 rule 4).
- Conflict check, one action per modifier set in the Canvas context: a `wheel` record whose modifier set is empty or includes Space is refused with `err:keymap.modifier_invalid`; two records with the same set cannot exist (a new record replaces the old one). Bound by `cmd:prefs.keymap_bind` carrying the new fields; `cmd:prefs.reset` with scope `keymap` clears `wheel`.

The background tile (decided as recommended, WG-6836-f33-2): the session state next to the tile picker selection gains `bg_tile: Option<TileIndex>` (session-only, never saved, cleared when the active tileset changes); the Draw Tiles tool paints it with the secondary button. `BgTile` of §4 changes `bg_tile` by one tile in the same range as `FgTile`.

## 8. Requirements

### REQ-PXL-1121 — The default wheel mapping of the sprite canvas

- **Statement:** A wheel event over the sprite canvas maps to the action of the table of section 3 for the modifiers held and the value of `editor.zoom_with_wheel`, zooms about the pointer or the view centre by `editor.zoom_from_centre_wheel`, and is always consumed.
- **Priority:** must

#### AC-PXL-1121.1 — Mapping table

- **Criterion:** For every modifier set of Ctrl, Shift and Alt (8 sets), both values of `editor.zoom_with_wheel`, the wheel direction (Up and Down), the Zoom tool active and not active, and a tilemap and an image layer active (128 combinations), the action chosen equals the table of section 3 (and its direction rule). Zero mismatches.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(128, "modifier set x zoom_with_wheel x wheel direction x zoom tool state x layer kind")].
do := [wheel_event("sprite canvas")].
expect := [action_equals_section_3_table == true, direction_equals_section_3_rule == true].
```

#### AC-PXL-1121.2 — Zoom anchor and consumption

- **Criterion:** For 100 generated wheel events with `editor.zoom_from_centre_wheel` on, the `cmd:viewport.set_zoom` anchor is `ViewCentre`, with it off it is `Screen` at the pointer; in 100 further events whose action does nothing, no command is issued and the event is consumed. Zero deviations.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(200, "wheel events over the sprite canvas", "both values of zoom_from_centre_wheel", "actions that apply and actions that do nothing")].
do := [wheel_event("sprite canvas")].
expect := [zoom_anchor_equals_preference_rule == true, nothing_action_issues_no_command == true, event_consumed == true].
```

### REQ-PXL-1122 — The effect of each wheel action

- **Statement:** Each wheel action changes its value by the step of section 4 per notch, clamped or wrapped as that table states, with the command that table names, and does nothing and issues no command when its condition is false.
- **Priority:** must

#### AC-PXL-1122.1 — Value actions

- **Criterion:** For 1,000 generated starting values and notch counts of -20 to 20, the results of `BrushSize`, `BrushAngle`, `FgColor`, `BgColor`, `LayerOpacity`, `CelOpacity`, `Alpha`, `HslHue`, `HslSaturation`, `HslLightness`, `HsvHue`, `HsvSaturation` and `HsvValue` equal the closed forms of section 4 (clamped at the bounds, no overshoot kept, whole-number steps of rule 2, the palette position of rule 4). Zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, "starting values and notch counts from -20 to 20", "every value action of section 4")].
do := [wheel_event("sprite canvas")].
expect := [result_equals_section_4_closed_form == true, result_within_bounds == true].
```

#### AC-PXL-1122.2 — Stepping actions

- **Criterion:** For 500 generated sprites and notch counts of -30 to 30, `Frame`, `Layer`, `ToolSameGroup` and `ToolOtherGroup` wrap and `InkType` stops at the ends of its list as section 4 states, the frame reached equals `(index + k) mod count` for Up notches counted as forward, `ToolOtherGroup` selects the remembered tool of the group or its first member, and each event issues one command. Zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(500, "sprites with 1 to 40 frames, 1 to 20 layers, every active tool", "notch counts from -30 to 30")].
do := [wheel_event("sprite canvas")].
expect := [frame_equals_wrapped_index == true, tool_equals_group_rule == true, ink_clamped_at_ends == true, commands_per_event == 1].
```

#### AC-PXL-1122.3 — Conditions that fail

- **Criterion:** In 300 generated cases where the condition of the last column of section 4 is false (a `Library` brush, a locked layer, a layer with no cel in the frame, an Indexed foreground for `Alpha`, `TileDraw` active for the group actions, no tilemap layer for `FgTile`, `BgTile`), the event issues no command and changes no state. Zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(300, "wheel events whose action condition is false")].
do := [wheel_event("sprite canvas")].
expect := [commands_issued == 0, state_after == state_before].
```

### REQ-PXL-1123 — Drag Value targets and the numeric drag field

- **Statement:** A Drag Value with the setup `(direction, points_per_unit)` applies the action of its target to the start values with `n = trunc(d / points_per_unit)` units computed from the start values, with the history rule of section 6.1, and the numeric drag field follows the one gesture of REQ-UI-207 and REQ-UI-208.
- **Priority:** must

#### AC-PXL-1123.1 — Drag equals notches from the start values

- **Criterion:** For 500 generated drags (each action of section 4 with an increase direction, 8 setups, random pointer paths that return to the start 20% of the time), the value after each pointer move equals the value of applying `|n|` notches to the start values by section 4, and a path that ends at `n = 0` leaves the start values. Zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(500, "drags", "every action of section 4 with an increase notch", "setups of direction x points_per_unit", "paths that return to the start 20 percent of the time")].
do := [drag_value("Hold chord", "path")].
expect := [value_equals_start_plus_n_notches == true, zero_n_restores_start == true].
```

#### AC-PXL-1123.2 — History and preview rule

- **Criterion:** In 200 generated drags, a drag of a target other than `LayerOpacity` and `CelOpacity` creates no history entry; a drag of those two sends no command until the release, then exactly one command and one history entry, and Escape during the drag sends none and restores the start value. Zero deviations.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(200, "drags of every target", "release and Escape endings")].
do := [drag_value("Hold chord", "path")].
expect := [history_entries_equal_rule == true, commands_during_drag_equal_rule == true, escape_restores_start == true].
```

#### AC-PXL-1123.3 — Vector conversion

- **Criterion:** The pixel editor vectors `4.0,0.0`, `-4.0,0.0`, `0.0,4.0` and `0.0,-4.0` convert to `(Right, 4)`, `(Left, 4)`, `(Down, 4)` and `(Up, 4)`, and a vector with two non-zero components is refused, in 4 of 4 and 100 of 100 generated cases. Zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(104, "drag vectors: the four axis vectors and 100 vectors with two non-zero components")].
do := [convert_drag_vector("pixel editor key set row")].
expect := [axis_vectors_convert_to_setups == true, two_component_vectors_refused == true].
```

## 9. Tests

### TEST-PXL-1121 — Verification of the default wheel mapping

- **Verifies:** AC-PXL-1121.1, AC-PXL-1121.2
- **Method:** exhaustive table test over the 128 combinations and a UI interaction test of the zoom anchor and of event consumption.

### TEST-PXL-1122 — Verification of the wheel action effects

- **Verifies:** AC-PXL-1122.1, AC-PXL-1122.2, AC-PXL-1122.3
- **Method:** property tests of the closed forms and of the stepping rules over generated values, and a state-equality test of the cases whose condition is false.

### TEST-PXL-1123 — Verification of Drag Value targets

- **Verifies:** AC-PXL-1123.1, AC-PXL-1123.2, AC-PXL-1123.3
- **Method:** property test of the drag against the same notches applied to the start values, a UI interaction test of the history and preview rule, and a unit test of the vector conversion. The numeric drag field is verified by AC-UI-207.1 to AC-UI-207.8 and AC-UI-208.1 to AC-UI-208.2.
