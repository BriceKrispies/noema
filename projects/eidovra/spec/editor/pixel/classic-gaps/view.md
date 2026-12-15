# Parity gaps: zoom presets, hold-key zoom, Tiled Mode, View > Show toggles

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-807 to REQ-PXL-810 and REQ-PXL-877, TEST-PXL-807 to TEST-PXL-810 and TEST-PXL-877. Decisions: ADR-1151 (zoom keys and hold-key zoom),
ADR-1152 (Tiled Mode, superseded by ADR-1201 where it excluded drawing into the copies; its display and session setting stand), ADR-1202 (the View > Show toggles). Contracts: §9.1 (`viewport` is UI's; `tool` is PXL's), rulings R5.3 (display zoom range and integer levels).

Sources, fetched 2026-12-07: the pixel editor Zoom page (https://www.pixel-editor.org/docs/zoom/) says that keys 1, 2, 3, 4, 5 and 6 (above the letter keys) set the zoom to 100,
200, 400, 800, 1600 and 3200 percent, and that since v1.3-beta12 a key can be configured to zoom while it is pressed and the mouse moves in a direction (the
setup is on the Drag Value page, which the Zoom page only links). The pixel editor Tiled Mode page (https://www.pixel-editor.org/docs/tiled-mode/) says only that it is a
simple method to draw patterns quickly, in the View menu under a Tiled Mode submenu; it names no option, shortcut or export behaviour. Everything else here is an
Eidovra decision and is marked.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-807 | Zoom presets on the keys 1 to 6 |
| Requirement | REQ-PXL-808 | Hold-key zoom by pointer drag |
| Requirement | REQ-PXL-809 | Tiled Mode state and display |
| Requirement | REQ-PXL-810 | Tiled Mode never reaches an export or the canonical renderer |
| Command | cmd:tool.set_tiled_mode | Set the tiled preview mode of a sprite |
| Query | qry:tool.tiled_mode | Read the tiled preview mode of a sprite |
| Type | type:TiledMode | The four modes |
| Requirement | REQ-PXL-877 | The View > Show toggles: extras, layer edges, selection edges, auto guides, brush preview |
| Command | cmd:tool.set_show | Set one View > Show toggle |
| Types | type:ShowOption, type:ShowOptions | The six toggles and their values |

## 2. Zoom

### 2.1 Presets (REQ-PXL-807)

The display zoom of Eidovra is the pixel-perfect integer level of `cmd:viewport.set_zoom` (`ZoomStep::Level(n)`, `n` in 1 to 64; rulings R5.3). the pixel editor's six
presets are display zoom 1, 2, 4, 8, 16 and 32. They are bound as follows (a decision, ADR-1151):

| Key (context Canvas) | pixel editor preset | Command | Display zoom | Also |
|---|---|---|---|---|
| `1` | 100 percent | `cmd:viewport.set_zoom` with `step: Level(1)` | 1 | `Mod+1` is `ui:menu.view.zoom_actual`, the same level |
| `2` | 200 percent | `cmd:viewport.set_zoom` with `step: Level(2)` | 2 | `ui:menu.view.zoom_level_2` (no chord) |
| `3` | 400 percent | `cmd:viewport.set_zoom` with `step: Level(4)` | 4 | `ui:menu.view.zoom_level_4` (no chord) |
| `4` | 800 percent | `cmd:viewport.set_zoom` with `step: Level(8)` | 8 | `ui:menu.view.zoom_level_8` (no chord) |
| `5` | 1600 percent | `cmd:viewport.set_zoom` with `step: Level(16)` | 16 | `ui:menu.view.zoom_level_16` |
| `6` | 3200 percent | `cmd:viewport.set_zoom` with `step: Level(32)` | 32 | `ui:menu.view.zoom_level_32` |

Each preset uses `anchor: ViewCentre`, as every keyboard zoom step does (`frontend/viewport/commands.md`). The bare digit keys apply only in the Canvas context
(`shortcuts/index.md` §2.2): with a text field focused the digit is typed, and a tool key never uses a digit, so there is no conflict. `Mod+1` stays as the
chord of `ui:menu.view.zoom_actual`; it is an Eidovra addition and equals the key `1` in effect. The submenu rows for 16 and 32 and the shortcut rows for the six keys
are `ui:menu.view.zoom_level_16` and `ui:menu.view.zoom_level_32` and the shortcut rows of `shortcuts/index.md` §5; this requirement does not depend on them, because `Level(16)` and `Level(32)` are committed by the existing command.

### 2.2 Hold-key zoom (REQ-PXL-808)

- **Drag Value** (`term:drag-value`): A held key chord plus a pointer drag that changes one named value, with a direction of increase and a distance in logical points per unit (REQ-PXL-808).

**Drag Value in Eidovra.** The pixel editor Drag Value page (https://www.pixel-editor.org/docs/drag-value/, fetched 2026-12-07) says that a key combination set under Edit > Keyboard
Shortcuts > Drag Value changes a value while it is held and the mouse moves in one direction, that the drag options give the direction of increase and the pixel distance per unit, and that the default
(Ctrl+Alt) drives Brush Size at 4 pixels per unit, left to right increasing. It names no zoom value. Eidovra decision (ADR-1155): a Drag Value binding is the pair of a `Hold:<chord>` of `shortcuts/index.md` §1 and a
`DragValueSetup { direction: DragDirection, points_per_unit: u16 }`, with `DragDirection` one of `Up`, `Down`, `Left`, `Right` (the direction of increase) and `points_per_unit` in 4 to 200 logical points. A Drag Value
binding names its target value. Zoom is the target of this requirement, with the defaults `Up` and 24; Brush Size, with the pixel editor defaults `Right` and 4, is the target of the same gesture handler and is not specified
here. The setup is stored with the user keymap entry of the chord, so a Hold chord without a setup is a plain hold binding.

The pixel editor mapping is therefore: the pixel editor's Drag Value key is the Hold chord, the pixel editor's direction of increase is `direction`, the pixel editor's pixel distance per unit is `points_per_unit`, and the dragged
zoom value is the ladder position of the display zoom, one ladder entry per unit.

A user binds a hold chord in the Canvas context to the hold-zoom gesture; no chord is bound by default, because the Zoom page names none. While the chord is held and a pointer is over the canvas,
the gesture is interpreted as follows (decision, ADR-1151 and ADR-1155):

- `p0` is the pointer position (logical points) when the chord is pressed, and the zoom anchor is `ZoomAnchor::Screen` at `p0`.
- With `d` the displacement from `p0` along the setup's direction of increase (positive when the pointer moves that way) and `u` the setup's `points_per_unit`, the step count is `n = trunc(d / u)`, truncated toward zero. With the default setup this is `trunc(dy / 24)` for upward `dy`.
- Whenever `n` changes, the gesture issues `cmd:viewport.set_zoom` with `ZoomStep::In` once per unit of increase of `n`, or `ZoomStep::Out` once per unit of decrease, so that the
  committed zoom equals the zoom at press moved by `n` entries along the ladder of display zoom steps (`DISPLAY_ZOOM_STEPS`), clamped at its ends.
- Releasing the chord ends the gesture and leaves the zoom where it is. The gesture creates no history entry and changes no document.

## 3. Tiled Mode

### 3.1 State and commands

#### type:TiledMode

- **Owner:** PXL

```rust
/// Display-only repetition of the sprite in the viewport (ADR-1152). Default `Off`.
pub enum TiledMode { Off, Both, XAxis, YAxis }
```

### cmd:tool.set_tiled_mode — Set the tiled preview mode

- **Satisfies:** REQ-PXL-809, REQ-PXL-810
- **Gating:** REQ-PXL-809, REQ-PXL-810
- **Effects:** none
- **Limits:** none
- **Payload:** `SetTiledMode { document: Id<Document>, sprite: Id<Sprite>, mode: TiledMode }`.
- **Result:** `TiledMode`, the stored value.
- **Errors:** err:sprite.not_found, err:document.not_found
- **Undo:** NoEntry (session state, part D §4.1; the value is neither saved nor part of any revision).
- **Surfaces:** UI: `ui:menu.view.tiled_mode` (via the form, panel or submenu it opens) submenu with `ui:menu.view.tiled_off`, `ui:menu.view.tiled_both`, `ui:menu.view.tiled_x` and `ui:menu.view.tiled_y` (no default chord because the pixel editor page names none); MCP tool `tool_set_tiled_mode`; CLI `eidovra tool tiled-mode`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `(\+ open_document.exists(State, Document))` | `err:document.not_found` | `REQ-PXL-809`, `REQ-PXL-810` |
| 2 | `(\+ sprite.exists(State, Document, Sprite))` | `err:sprite.not_found` | `REQ-PXL-809` |
| 3 | `true` | `ok(tool.tiled_state(State, Document, Sprite, Mode), Mode, [])` | `REQ-PXL-809`, `REQ-PXL-810` |

### qry:tool.tiled_mode — Read the tiled preview mode

- **Satisfies:** REQ-PXL-809
- **Gating:** REQ-PXL-809
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, sprite: Id<Sprite> }`.
- **Result:** `TiledMode`.
- **Errors:** err:sprite.not_found, err:document.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `(\+ open_document.exists(State, Document))` | `err:document.not_found` | `REQ-PXL-809` |
| 2 | `(\+ sprite.exists(State, Document, Sprite))` | `err:sprite.not_found` | `REQ-PXL-809` |
| 3 | `true` | `ok(tool.tiled_mode_of(State, Document, Sprite))` | `REQ-PXL-809` |

The mode is session state per sprite, `SessionState.tiled_mode`, an `OrdMap` keyed by `TiledKey = (Id<Document>, Id<Sprite>)` (`architecture/state-model.md` §2, rule S18); an absent key is `Off`. It is not written to
the `.pixel-editor` file, not stored in any revision, and is `Off` when a sprite is opened or created.

### 3.2 Display rule

With `w` and `h` the canvas size, the viewport draws, besides the sprite at offset (0, 0), copies of the same composite at offsets `(i·w, j·h)` where `i` ranges over
`-8..=8` when the mode is `Both` or `XAxis` (otherwise `i = 0`), and `j` over `-8..=8` when it is `Both` or `YAxis` (otherwise `j = 0`), limited to the copies that
intersect the visible viewport. Copies are drawn at full opacity with the same composite as the central canvas, including the onion skin and the reference layers
of the central canvas. Pointer input over a copy has the hit-test result of a position outside the canvas, with the plane coordinate of the pointer, and a gesture that starts
or continues over a copy is not refused: the draw, selection, move and paste commands wrap into the canvas by the rule of `tiled-drawing.md` §2 (REQ-PXL-874 to REQ-PXL-876, ADR-1201, which supersedes the
sentence of ADR-1152 that strokes are not wrapped).

### 3.3 View > Show toggles (REQ-PXL-877)

Sources, fetched 2026-12-12. The pixel editor application's menu definition (https://github.com/pixel-editor/pixel-editor/blob/main/data/gui.xml) has, in the View menu, the command Show Extras (shortcut Ctrl+H), a Show submenu with Layer Edges, Selection Edges, Grid, Auto Guides, Slices, Pixel Grid, Tile Numbers and Brush Preview, and a Preview submenu with Show Brush Preview in Preview; Layer Edges, Selection Edges and Auto Guides have no shortcut. The release notes (https://www.pixel-editor.org/release-notes/) say that Brush Preview in the Preview window is off by default (v1.3.10) and that Brush Preview is a global option (v1.3.12). The pixel editor documentation pages describe none of these toggles, so what each toggle draws, and the relation of Show Extras to the others, are Eidovra decisions (ADR-1202). Grid, Pixel Grid, Slices and Tile Numbers are not in this requirement: the grid and guides are REQ-PXL-510 to REQ-PXL-512.

#### type:ShowOption

- **Owner:** PXL

```rust
pub enum ShowOption { Extras, LayerEdges, SelectionEdges, AutoGuides, BrushPreview, BrushPreviewInPreview }
```

#### type:ShowOptions

- **Owner:** PXL

```rust
/// The View > Show toggles. `ToolState.show` (`colour.md` §3) holds the working copy; the values persist as the preferences `view.show_*` (§3.3 below); not saved in a document.
pub struct ShowOptions {
    pub extras: bool,                    // master switch of the extras below; default true
    pub layer_edges: bool,               // default false
    pub selection_edges: bool,           // default true
    pub auto_guides: bool,               // default true
    pub brush_preview: bool,             // default true (the preference `view.show_brush_preview`)
    pub brush_preview_in_preview: bool,  // default false (REQ-PXL-042)
}
```

The defaults restated:

```noema show_options.default
def show_options.default :: show_options.
show_options.default := ShowOptions(true, false, true, true, true, false).
```

### cmd:tool.set_show — Set one View > Show toggle

- **Satisfies:** REQ-PXL-877
- **Gating:** REQ-PXL-877
- **Effects:** none
- **Limits:** none
- **Payload:** `SetShow { option: ShowOption, visible: bool }`.
- **Result:** `ShowOptions`, the stored value after the change.
- **Errors:** none
- **Undo:** NoEntry (session state, part D §4.1; the value is neither saved nor part of any revision).
- **Surfaces:** UI: the View menu rows `ui:menu.view.show_extras` (chord `Mod+H`, the pixel editor's Ctrl+H), the submenu `ui:menu.view.show` with `ui:menu.view.show_layer_edges`, `ui:menu.view.show_selection_edges`, `ui:menu.view.show_auto_guides` and `ui:menu.view.show_brush_preview`, and `ui:menu.view.show_brush_preview_in_preview` (no chord, because pixel editor binds none to them); the options are also in `qry:tool.state`; MCP tool `tool_set_show`; CLI `eidovra tool show`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(tool.show_state(State, Option, Visible), tool.show_options_of(tool.show_state(State, Option, Visible)), [])` | `REQ-PXL-877`, `AC-PXL-877.1` |

`tool.show_state(State, Option, Visible)` is `State` with the field of `ToolState.show` named by `Option` set to `Visible` and every other field unchanged. A change of the value is not an undo entry and changes no document.

```noema tool.show
def show_options.with :: show_options -> show_option -> bool -> show_options.
show_options.with(O, Option, V) :=
    case(Option,
         [ Extras() => ShowOptions(V, layer_edges(O), selection_edges(O), auto_guides(O), brush_preview(O), brush_preview_in_preview(O)),
           LayerEdges() => ShowOptions(extras(O), V, selection_edges(O), auto_guides(O), brush_preview(O), brush_preview_in_preview(O)),
           SelectionEdges() => ShowOptions(extras(O), layer_edges(O), V, auto_guides(O), brush_preview(O), brush_preview_in_preview(O)),
           AutoGuides() => ShowOptions(extras(O), layer_edges(O), selection_edges(O), V, brush_preview(O), brush_preview_in_preview(O)),
           BrushPreview() => ShowOptions(extras(O), layer_edges(O), selection_edges(O), auto_guides(O), V, brush_preview_in_preview(O)),
           BrushPreviewInPreview() => ShowOptions(extras(O), layer_edges(O), selection_edges(O), auto_guides(O), brush_preview(O), V) ]).

def tool.show_state :: app_state -> show_option -> bool -> app_state.
tool.show_state(State, Option, Visible) :=
    T is tool(session(State)),
    tool.with_tool(State, tool_state.with_show(T, show_options.with(show(T), Option, Visible))).

def tool.show_options_of :: app_state -> show_options.
tool.show_options_of(State) := show(tool(session(State))).
```

The toggles persist as preferences (decided by the owner 2026-12-12 as recommended). The six preference rows are in the group `view` of `classic/part-d-preferences.md` §1.15:

| Option | Preference key | Type | Default |
|---|---|---|---|
| `extras` | `view.show_extras` | bool | on |
| `layer_edges` | `view.show_layer_edges` | bool | off |
| `selection_edges` | `view.show_selection_edges` | bool | on |
| `auto_guides` | `view.show_auto_guides` | bool | on |
| `brush_preview` | `view.show_brush_preview` | bool | on |
| `brush_preview_in_preview` | `view.show_brush_preview_in_preview` | bool | off |

`ToolState.show` is loaded from these preferences when the preferences are loaded (a missing key has its default), and `cmd:tool.set_show` writes the changed key through the preference store (the coalesced write of at most one file write per 500 ms) in addition to setting the field; it is still no history entry and no document change. The preference `view.show_brush_preview` replaces the former `cursors.brush_preview`, which no longer exists: the brush preview value has one source.

#### Display rules

- **Show Extras.** The extras are the helpers drawn over the canvas that are not pixels: the sprite grid and the guides (`OverlayKind::Grid` and `Guides`), and the four displays below. While `extras` is false none of them is drawn, and the stored value of every other toggle and overlay bit is unchanged, so turning the extras back on restores the view. The extras do not include the rulers, the Tiled Mode copies, the onion skin or the pixel probe.
- **Layer edges.** An outline one logical point wide around the bounds of the active layer's cel at the current frame, in the colour `guides.layer_edge_colour` (`classic/part-d-preferences.md` §1.10), drawn above the grid and below the selection edges. A layer without a cel at the frame, and a group layer, show nothing.
- **Selection edges.** The outline of the boundary of the current selection mask (`OverlayKind::SelectionOutline`, `frontend/viewport/overlays-inspection.md` §8). The toggle and the overlay bit are both required, as the grid flag and the grid overlay are (`overlays-inspection.md` §2). While the selection is being modified by dragging a handle, the edges are shown when `selection.show_edges_when_modified` is on, whatever the toggle says.
- **Auto guides.** While a Move drag or a transform drag of cel or selection content is in progress, a line in the colour `guides.auto_colour` at each x (and each y) where the left or right (top or bottom) edge of the dragged rectangle equals the left or right (top or bottom) edge of the cel of another visible layer at the frame; the lines are removed at release. They are display only and snap nothing.
- **Brush preview.** The preview of the stamp of the active brush at the pointer (`navigation-picking.md` §4A), drawn for the tools that have a brush. The value of `brush_preview` is the preference `view.show_brush_preview` (`classic/part-d-preferences.md` §1.15), so the preference and the menu row are one value.
- **Brush preview in the Preview window.** The Preview window (REQ-PXL-042) draws the same stamp preview when this toggle and `brush_preview` are both on.

## 4. Requirements

### REQ-PXL-807 — Zoom presets on the keys 1 to 6

- **Statement:** In the Canvas context the keys 1 to 6 set display zoom 1, 2, 4, 8, 16 and 32 through `cmd:viewport.set_zoom` with `Level(n)` and a view-centre anchor, and no other state changes.
- **Priority:** must

#### AC-PXL-807.1 — Level after each key

- **Criterion:** For each key 1 to 6, starting from each of 20 generated zoom levels and view sizes, the committed display zoom equals 1, 2, 4, 8, 16 and 32 respectively, the document content hash is unchanged, and the history length is unchanged. In a focused text field the digit is typed and the zoom is unchanged in 100 of 100 cases.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(20, "zoom levels and view sizes"), "context Canvas", fixture("focused text field", 100)].
do := [key("1"), key("2"), key("3"), key("4"), key("5"), key("6"), "digit key typed in the focused text field"].
expect := [zoom_after_key_1 == 1.0, zoom_after_key_2 == 2.0, zoom_after_key_3 == 4.0, zoom_after_key_4 == 8.0, zoom_after_key_5 == 16.0, zoom_after_key_6 == 32.0, content_hash_after == content_hash_before, history_length_after == history_length_before, text_field_cases_with_unchanged_zoom == 100].
```

### REQ-PXL-808 — Hold-key zoom by pointer drag

- **Statement:** While a bound hold chord is held, pointer movement along the `direction` of the chord's `DragValueSetup` (default `Up`) zooms about the press point by one ladder step per `points_per_unit` logical points (default 24, range 4 to 200), as §2.2 states, and releasing the chord ends it.
- **Priority:** should

#### AC-PXL-808.1 — Step arithmetic

- **Criterion:** For 500 generated pointer paths with a start zoom drawn from the ladder, the final committed zoom equals the start zoom moved by `trunc(d / u)` ladder entries (for each of the 4 directions and `u` of 4, 24 and 200) with clamping at 0.0625 and 64, the anchor pixel under `p0` stays within 0.5 screen points of `p0` after every step, and no history entry exists. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(500, "pointer paths", "start zoom from the ladder"), "directions Up, Down, Left, Right", "points per unit 4, 24, 200"].
do := [drag("hold chord", "each path")].
expect := [final_zoom == ladder_moved(start_zoom, trunc(d / u), limit.ui_vp_zoom_min, limit.ui_vp_zoom_max), anchor_drift_after_each_step_points =< 0.5, history_entries_created == 0].
```

### REQ-PXL-809 — Tiled Mode state and display

- **Statement:** `cmd:tool.set_tiled_mode` sets a per-sprite session mode among Off, Both, XAxis and YAxis, and the viewport draws the copies of §3.2 for it. What the mode does to drawing is REQ-PXL-874 to REQ-PXL-876 (`tiled-drawing.md`).
- **Priority:** must

#### AC-PXL-809.1 — Copies drawn

- **Criterion:** For each of the 4 modes and 50 generated canvas sizes (1 to 256 per side) and viewport sizes, the set of copy offsets drawn equals the set `(i·w, j·h)` of §3.2 intersecting the viewport, and the central canvas pixels are identical to those drawn with mode Off. Zero differences.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(50, "canvas sizes of 1 to 256 per side and viewport sizes"), Off(), Both(), XAxis(), YAxis()].
do := [cmd:tool.set_tiled_mode(document, sprite, mode), "render the viewport"].
golden := "the set of offsets (i*w, j*h) of section 3.2 that intersect the viewport".
tolerance := exact.
expect := [drawn_copy_offsets == golden, central_canvas_pixels == central_canvas_pixels_in_mode_off].
```

#### AC-PXL-809.2 — Pointer in a copy

- **Criterion:** For 200 generated pointer positions over copies, `qry:viewport.hit_test` reports the same result as for a position outside the canvas, and a stroke starting there is not refused: it writes the cells that the rule of `tiled-drawing.md` §2 gives for its plane samples (the pixels of the same stroke drawn at the position folded into the canvas, when the stroke is a single dab). Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(200, "pointer positions over copies")].
do := [qry:viewport.hit_test(position), "stroke starting at the position"].
expect := [hit_test_result == hit_test_result_outside_canvas, stroke_refused == false, stroke_written_cells == folded_cells_of_plane_stroke].
```

### REQ-PXL-810 — Tiled Mode never reaches an export or the canonical renderer

- **Statement:** Setting the tiled mode changes no document value, no revision, no history entry, no encoded file, no sprite sheet and no canonical render output, and the mode is never part of an export; a drawing made under the mode is an ordinary change of pixels (REQ-PXL-874).
- **Priority:** must

#### AC-PXL-810.1 — Independence

- **Criterion:** For 200 generated sprites, the content hash of the document, the bytes of `qry:sprite.encode` (every format of `formats/`), the bytes of `cmd:sheet.export`, and the canonical render of a bound sprite are identical in all 4 modes, and `cmd:tool.set_tiled_mode` adds no history entry. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_tiled_case, all(M, tiled_mode,
        holds(document.object_hash(document_of(tool.tiled_state(state(C), document(C), sprite(C), M), document(C))) == document.object_hash(document_of(state(C), document(C))))
        & all(F, format_id,
            holds(qry:sprite.encode(tool.tiled_state(state(C), document(C), sprite(C), M), sprite(C), pxl.export_options(F)) == qry:sprite.encode(state(C), sprite(C), pxl.export_options(F))))
        & holds(cmd:sheet.export(tool.tiled_state(state(C), document(C), sprite(C), M), sheet_request(C)) == cmd:sheet.export(state(C), sheet_request(C)))
        & holds(pxl.canonical_render(tool.tiled_state(state(C), document(C), sprite(C), M), sprite(C)) == pxl.canonical_render(state(C), sprite(C)))
        & holds(history.length(tool.tiled_state(state(C), document(C), sprite(C), M), document(C)) == history.length(state(C), document(C))))).
evidence := sampled(gen.TiledCase, 200).
```

### REQ-PXL-877 — The View > Show toggles

- **Statement:** `cmd:tool.set_show` sets one of the six toggles of `ShowOptions`, stored in `ToolState.show` with the defaults of §3.3, and the viewport draws the extras, layer edges, selection edges, auto guides and brush preview by the display rules of §3.3; the View menu has a row for each toggle.
- **Priority:** should

#### AC-PXL-877.1 — Set one toggle

- **Criterion:** For each of the 6 toggles and both values, from 200 generated states, `cmd:tool.set_show` stores the value in the named field and in the preference key of §3.3 for that option, leaves the other five fields and keys, the symmetry, the active tool and the tool settings unchanged, adds no history entry and changes no document hash; the initial value of `ToolState.show` with no stored preference is the defaults of §3.3, and with stored preferences is their values after a restart. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, show_option, all(V, bool, all(C, pxl_show_case,
        holds(show_options.with(show(tool(session(tool.show_state(state(C), O, V)))), O, V) == show(tool(session(tool.show_state(state(C), O, V))))
              and array.all(array.filter(P => P \== O, show_option.all()),
                    P => show_options.field(show(tool(session(tool.show_state(state(C), O, V)))), P) == show_options.field(show(tool(session(state(C)))), P))
              and symmetry(tool(session(tool.show_state(state(C), O, V)))) == symmetry(tool(session(state(C))))
              and active(tool(session(tool.show_state(state(C), O, V)))) == active(tool(session(state(C))))
              and tool_settings(session(tool.show_state(state(C), O, V))) == tool_settings(session(state(C)))
              and history.length(tool.show_state(state(C), O, V), document(C)) == history.length(state(C), document(C))
              and document.object_hash(document_of(tool.show_state(state(C), O, V), document(C))) == document.object_hash(document_of(state(C), document(C))))
        & holds(show(tool_state.default) == ShowOptions(true, false, true, true, true, false))))).
evidence := sampled(gen.ShowCase, 200).
```

#### AC-PXL-877.2 — What is drawn

- **Criterion:** For each of the 32 combinations of the five display toggles (`extras`, `layer_edges`, `selection_edges`, `auto_guides`, `brush_preview`), on a fixture with an active cel, a selection, two layers with cels, a Move drag in progress and the pointer over the canvas with a Pencil, the viewport draw list contains the layer-edge outline, the selection edges, the auto-guide lines and the brush preview exactly when `extras` and the toggle of each are both on (the selection edges also need `OverlayKind::SelectionOutline`), the grid and guides are drawn only when `extras` is on, and the stored values of the toggles and overlay bits are the same after a draw with `extras` off. Zero differences.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("sprite with two layers, a selection, a Move drag in progress and the pointer over the canvas"), combinations(32, ["extras", "layer_edges", "selection_edges", "auto_guides", "brush_preview"])].
golden := "the draw list with each extra present exactly when extras and its own toggle are on".
tolerance := exact.
do := [cmd:tool.set_show(option, visible), "render the viewport"].
expect := [draw_list_extras == golden, stored_toggles_after_draw == stored_toggles_before_draw].
```

#### AC-PXL-877.3 — The View menu rows

- **Criterion:** The View menu has the rows `ui:menu.view.show_extras`, `ui:menu.view.show`, `ui:menu.view.show_layer_edges`, `ui:menu.view.show_selection_edges`, `ui:menu.view.show_auto_guides`, `ui:menu.view.show_brush_preview` and `ui:menu.view.show_brush_preview_in_preview`; picking each leaf row issues exactly one `cmd:tool.set_show` with the option of the row and the negation of its checked state; the checked state of each row equals the stored toggle; `Mod+H` issues the command of `ui:menu.view.show_extras`; the rows are enabled whenever a document is open. Zero differences in 200 of 200 menu contexts.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(200, "menu contexts with a document open and toggles set at random")].
do := [click("ui:menu.view.show_extras"), click("ui:menu.view.show_layer_edges"), click("ui:menu.view.show_selection_edges"), click("ui:menu.view.show_auto_guides"), click("ui:menu.view.show_brush_preview"), click("ui:menu.view.show_brush_preview_in_preview"), key("Mod+H")].
expect := [commands_per_pick == 1, command_of_each_pick == "cmd:tool.set_show", visible_sent == not(checked_before), checked_after == stored_toggle, mod_h_command == command_of("ui:menu.view.show_extras")].
```

## 5. Tests

### TEST-PXL-807 — Verification of the zoom preset criteria

- **Verifies:** AC-PXL-807.1
- **Method:** UI interaction test over the six keys and a focused text field, checking the committed zoom, the document hash and the history length.

### TEST-PXL-808 — Verification of the hold-key zoom criterion

- **Verifies:** AC-PXL-808.1
- **Method:** scripted pointer paths through the viewport interaction layer, comparing with the reference ladder arithmetic.

### TEST-PXL-809 — Verification of the tiled display criteria

- **Verifies:** AC-PXL-809.1, AC-PXL-809.2
- **Method:** golden-image comparison of the viewport draw list per mode; hit-test comparison against the outside-canvas result.

### TEST-PXL-810 — Verification of tiled independence

- **Verifies:** AC-PXL-810.1
- **Method:** property test comparing document hash, encode bytes, sheet bytes and canonical render bytes across the four modes.

### TEST-PXL-877 — Verification of the View > Show toggles

- **Verifies:** AC-PXL-877.1, AC-PXL-877.2, AC-PXL-877.3
- **Method:** property test of the command over the six toggles; golden-image comparison of the viewport draw list over the 32 combinations; UI interaction test of the menu rows and the chord.

## Generated cases of the criteria

The generated cases of the criteria of this file.

### type:PxlTiledCase

- **Owner:** PXL

```rust
/// A sprite with a sheet export request, for the tiled display modes.
pub struct PxlTiledCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub sheet_request: Command,
}
```

### type:PxlShowCase

- **Owner:** PXL

A state with a document, for the show toggles.

```rust
pub struct PxlShowCase { pub state: AppState, pub document: Id<Document> }
```
