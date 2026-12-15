# Ledger WG-6736: the bodies of the pixel_edit panels, as formula blocks reached from `app.view`

Blocks added (each beside the text it restates; `view.panels` is reached from `app.view` through `view.nodes`, drawn after `view.dock` and before the tool strip):

| File | Blocks | Definitions |
|---|---|---|
| `frontend/panels/common.md` section 9.1 | `panel.metrics` | `panel.header_h`, `row_h`, `prop_row_h`, `field_h`, `label_w`, `indent_w`, `disclosure_sz` |
| `frontend/application-shell/view-models.md` (panel bodies) | `view.panel_helpers`, `view.panels`; `view.nodes` gains `view.panels` | `view.int_text`, `view.open_document`, `view.active_sprite`, `view.primary_target`, `view.body_x/y/w/h`, `view.title_node`, `view.empty_node`, `view.panels` |
| `frontend/panels/layer-hierarchy.md` section 7 | `view.layers_data`, `view.layers` | `view.blend_label`, `view.layer_at`, `view.layer_subtree`, `view.layer_row` (builds the section 6 `LayerRow`), `view.layers` and its nodes |
| `frontend/panels/palettes.md` section 7 | `view.palettes` | swatch grid, transparent-index mark, footer, `view.palettes` |
| `frontend/viewport/state.md` section 10 | `view.viewport` | `view.zoom_text` (the zoom label), `view.viewport` |
| `frontend/panels/animation-timeline.md` section 7 | `view.timeline` | tag band, frame numbers, layer rows, cel cells, `view.timeline` |
| `frontend/panels/properties-inspector.md` section 7 | `view.properties` | document sheet, layer sheet, `view.properties` |

Floats: the only float operation is `z * 10000.0` in `view.zoom_hundredths` (one binary64 multiplication, ADR-1160), rounded half-even to an integer by `math.round_half_even`; every other length is an integer point.
Checks: `translate.py translate` gives the same `holes.json` as the translation of `wg-6710-app` (9,124 holes, none new, none gone) and the same `.nl` for every file but the seven above; the closure of `$app.view` in the generated `.nl`
has 722 definitions (628 before) and no hole in it; `specval --check` reports only ADR-0520; `census.py` reports 0 holes.

## Questions for the coordinator

None of these is decided here; the reading used meanwhile is stated.

- **Q1. Event ids of the panel controls (interface shared with `app.step`; extends Q4 of ledger WG-6729).** The canvas node of the viewport (WG-6781) takes id `60000` (`ledger-WG-6781-d.md` row 1); it is not a control event but is a `Canvas` id of the same interface. The ids already taken are the tool strip `100 + K`, the context bar `200 + C` and the menus `1000 * (m + 1) + n`,
  which reach 17999. Reading used, all above that range: layers header `+`, `grp`, `dup`, `del` 20000 to 20003; palette size field 20100; layer sheet `Name`, `Visible`, `Locked`, `Opacity` 20200 to 20203; document
  sheet `Name` 20210; layer panel row `r` (from 0 at the first drawn row, in depth-first order) eye `30000 + 2 r`, lock `30001 + 2 r`; timeline row `r` eye `40000 + 2 r`, lock `40001 + 2 r`; timeline cel cell
  `1000000 + 1000 r + c` (`c` the frame column from 0). A row id names a row position, not a layer, so `app.step` must derive the layer from the same depth-first order and the same collapse rule. Options: keep the
  numbers (a table in `application-shell/commands-queries.md`), or let an event carry the target (a `std.ui` change).
- **Q2. How the viewport shows a sprite (core model shape; the canvas is not drawn).** `ViewportBinding.source` is a `RenderSource`, `Asset` or `Scene`; a sprite is neither (`viewport/state.md` section 1.4); the canonical output
  is the stored `RenderOutput` of `viewport_request_hash`, for which no definition exists, and `rendering/pipeline.md` does not mention sprites; `raster/compositing.md` and `blend-modes.md` have no formula block (only
  `colour.canonicalise`, `palette.default` and a few others in `raster/` do); no block maps a sprite pixel to a viewport point (`rendering/projection.md` section 2 maps a world point through `camera.projection` and
  `camera.target`, and `pixel-edit.md` section 5 says the canvas is "centred", which the camera does not state). Needed, in dependency order: the RAS blocks (`div255`, `divr`, tile lookup of `pixel-buffer.md` section 8.1,
  `blend-modes.md` sections 3 and 4, `composite_pixel`, `flatten` with groups, `indexed_to_rgba`); a statement of what a sprite viewport binds to and of the map from sprite space to the view; the derived-store read of the
  output. Reading used: the canvas is absent, so the viewport body is the `sunken` fill with the zoom label.
  **Decided (WG-6781, decision R1):** the active sprite's frame is drawn as one `Canvas` node, with the checker behind it; see `tools/eidovra-spec/ledger-WG-6781-d.md`.
- **Q3. The active sprite, layer and frame of a document (core model shape).** `Document.sprites` is a map and no field names the active one; no field names the active layer or the current frame either
  (`documents-and-fullscreen.md` section 2 says "the active sprite"; `view-models.md` section 3.2 lists `layer_selected`, `frame_selected` as session selections). Reading used: the first sprite in id order; the
  current frame is not read (the timeline draws no head, the footer no frame number).
  Decided by ADR-1163 (item 3) and applied in WG-6751: `SessionState.active` holds the active sprite, layer and frame per open document, initialised by `active.initial_for`; `view.active_sprite` reads it.
- **Q4. Reading the interactive actor's selection.** `SessionState.selection` is keyed by `(ActorId, document)` and the specification names "the interactive actor" without giving its `ActorId` (`ActorId` is a string
  newtype; `"system"` is the one reserved value, ADR-0118). A view cannot read `selection.items`. Reading used: the primary item only, `UiState.selection_primary` of the active document (ADR-0027), which is the interactive
  actor's primary and needs no actor id. Consequence: only the primary layer row, cel cell and palette swatch are marked selected, `grp`, `dup`, `del` are drawn disabled, the "N selected" counts are not drawn, and a
  multi-selection shows the sheet of its primary item. Options: state the actor value (a definition `ui.actor`), or mirror the interactive actor's set into `UiState`.
- **Q5. Which value holds a group's collapse.** `LayerFlags.collapsed` (a document value, undoable, `structure/layers.md`) and `PanelLocalState.collapsed` (`RowKey` set, a panel value, `common.md` section 3) both exist, and
  `UiState.panel_states` holds `PanelUiState { collapsed: bool, options }`, which is a third thing. Reading used: the layer flag; the children of a collapsed group are not listed in the layer panel or the timeline.
- **Q6. `std.ui` gaps that the bodies meet (public interface of the standard library).** No icon node: the eye, lock, disclosure, layer-type and group icons of the layer panel and timeline are an empty `Button` or the letters
  `v` and `>`, the type icon column stays empty. No drop-down node: the `lib` and `sort` controls of the palette panel, the blend drop-down of the layer panel and layer sheet and the kind hint of the document sheet are
  absent or text. No disabled state on `Number` and `Field`: the opacity of a background layer is text. No text measurement: the header button widths (24 and 40 points) and the footer text are fixed slots, and the
  title is not ellipsised. No font weight: section headers (`v General`) are not bold. No way to draw a checker, a dashed outline or a chain stripe except by `Fill` nodes.

## Decided from the text

| Point | Choice | Basis |
|---|---|---|
| Reaching the active document | `active_document` -> `OpenDocument.branch` -> `BranchDef.project` -> `Project.documents`; a missing link is "no document" | `documents-and-fullscreen.md` section 2; `state-model.md` (`OpenDocument`); `BranchDef.project` of `revisions-branches.md`; `document_of(State, D)` of the specification is not a definition (73 holes) and defining it would change the translation of the files that use it |
| Panel data state | `NoDocument` and a document with no sprite show the same text | `common.md` section 2 (rule 3, `EmptyReason::NoDocument`); the States tables name "No sprite is active" |
| Empty state of the layers panel | Title `Layers`, text "No sprite is active. Open or create a sprite.", no header buttons | `layer-hierarchy.md` States; Controls (`+` "always with an active sprite") |
| Empty state of the palettes panel | Title `Palettes`, text "No sprite is active.", no swatches, not the default palette | `palettes.md` States; `palette.default` is the palette `cmd:sprite.create` gives, not a panel state (the task text suggested the default palette: the panel document governs) |
| Empty state of the timeline | Title `Timeline`, grid replaced by "No sprite is active. Open or create a sprite." | `animation-timeline.md` States, first row |
| Empty state of the properties panel | Title `Properties` only | `properties-inspector.md`: the document sheet "is never empty", and has nothing to show without a document; no text is given |
| Empty state of the viewport | The `sunken` body only; the zoom label is drawn | `state.md` section 1.4 ("None shows nothing"); `documents-and-fullscreen.md` section 2 names "the empty state defined by `viewport/`" and `viewport/` defines none |
| Header row inside the body | Present (24 points) in the layers, palettes, timeline and properties bodies | the Layout drawings of each panel document and `PANEL_HEADER_H`; the mockup has none (its rows start under the tab strip), the panel documents govern |
| Layer row order | Depth first, bottom first at each level, children after their group, indent `INDENT_W` | `layer-hierarchy.md` REQ-UI-325 and AC-UI-325.1, `structure/layers.md` section 1; the Layout drawing is the same list |
| Row columns | eye 22, lock 22, disclosure 12 at the indent, 16 empty icon column, name, opacity 64, blend 88, mark 24 | `layer-hierarchy.md` Layout (the first six); the mark column width is not stated (the drawing shows `bg` after the blend column) |
| Opacity text | `round_half_even(opacity * 100 / 255)` and `%` | `LayerRow.opacity` comment ("shown as percent rounded half-even"), `math.round_half_even_div` |
| Header buttons | `+` enabled, `grp`, `dup`, `del` disabled; 24 and 40 points wide | Q4; widths from 8 points per byte plus 16 (`view.tab_w` rule) |
| Footer of the layers panel | "N layers" | the drawing "5 layers · 1 selected"; the selected count is not readable (Q4) |
| Palette swatches | `x = 16 + (n mod 16) * 18`, `y = 24 + floor(n / 16) * 18`, 16 by 16, from the top left of the body, straight alpha as `Color(r, g, b, a)` | `palettes.md` REQ-UI-385, AC-UI-385.1 |
| Transparent mark | Four 8-point cells in `viewport_checker_a` and `viewport_checker_b` over the swatch of the `Indexed` transparent index, only when that index is inside the palette | `palettes.md` Layout ("checker pattern in the swatch"); the cell size is not stated: the 8 points and the two tokens are those of `color.md` section 6 |
| Selected swatch | A 1-point `accent` border one point outside the swatch, for a primary `PaletteEntry` | `palettes.md` Selection ("selected by click"); the mark is not stated |
| Palette footer | "N of 256 entries", " · index I selected" when the primary item is a palette entry, " · transparent index T" for an Indexed sprite | `palettes.md` Layout footer ("32 of 256 entries · index 6 selected · transparent index 0"); the text for a non-Indexed sprite is not given, so it has no third part |
| Palette not drawn | colour editor, readout line, nearest-colour line, `lib` and `sort` drop-downs, 22-point hit rectangles | need `qry:palette.nearest` and the OKLab conversion (no block), a selection read (Q4), drop-downs (Q6) |
| Palette size field | `Number`, id 20100, 1 to 256 | `palettes.md` Controls (`Size field (1 to 256)`, `cmd:palette.resize`) |
| Timeline `column_w` | 16 | Metrics table (default zoom step 2); `PanelLocalState::zoom_step` is not in `UiState.panel_states` |
| Timeline frame numbers | frame `c + 1` over column `c` when `c mod 2 = 0` | Metrics table (label step `ceil(24 / column_w)`) |
| Timeline cel | a `Button` of the cel rectangle (left + 1, `column_w - 2`, top + 2, height 16), selected when the primary item is that cel; the 1-point `divider` dot at the centre of an empty crossing | Metrics table; the colour of the dot and the look of a cel are the style's (no token is named) |
| Tag band | tag `colour` rectangle over its frame range clipped to the drawn columns, the name in `text_primary` over it | Metrics table (tag band 16), `type:Tag`; text colour on an arbitrary tag colour is not stated |
| Timeline not drawn | playback buttons, loop, onion, Configure; playback head; onion band; footer line; linked-cel stripe | playback and onion state are session values read by `qry:frame.playback_at`, `qry:onion.get` (no definition), and Q3 (no current frame) |
| Properties sheets drawn | document sheet (nothing selected) and layer sheet (primary is a layer) | `properties-inspector.md` Sheet selection and Layout; the other kinds' sheets are "the owner's" and are not stated in a form that can be drawn |
| Layer sheet content | `General` (`Name`, `Visible`, `Locked`), `Appearance` (`Opacity` percent 0 to 100, `Blend`) | Layout drawing; the `Reference` section of the drawing reads "(none for this kind)" for a layer that has a reference flag (`layers.md`), so it is not drawn |
| Opacity unit of the `Number` | percent; the command value is 0 to 255 | `properties-inspector.md` Layout (`[ 80 ] %`); the conversion belongs to the `app.step` handler of id 20203 |
| Kind hint | the display name of the `DocumentKind` variant as text | `cmd:document.set_kind` has a drop-down in the specification; no drop-down node (Q6) |
| Sprite size | "W × H" | `qry:sprite.info` dimensions "read-only"; the format is not given |
| Zoom label | the display zoom as a percent, up to two decimals without trailing zeros, `numeric` style, right aligned in the tab strip of the Document group, 8 points from the edge, 64 points wide; always drawn | mockup (`400%` in the strip); `pixel-edit.md` section 5 says "the viewport's status row", which no document defines; REQ-UI-667 gives the range 6.25% to 6400%; the table values have at most two decimals |
| Display zoom source | `UiState.viewports[ui:panel.viewport].camera.display_zoom`, the default state when the map has none | `state.md` sections 1.1, 1.3 and 6 |
| Draw order | bodies after the whole dock (surfaces, strips, tabs, the viewport fill) and before the tool strip, context bar, status bar and menu bar | `app.view` ("later over earlier") |
| `map.get` on a layer id | a dangling id in `root_layers` or `children` stops the view with the named domain failure of `map.get` | `layers.md` invariants (every listed id is in `layers`); no repair is invented |

## Differences from the mockup that remain

The mockup draws no header row (rows under the strip), a palette of 16 swatches in two rows with no transparent mark, a timeline with six cells and a `Frame` row, a properties sheet of four lines, a viewport canvas with a
sprite at 400 percent and a dashed selection outline. The panel documents govern the first four; the canvas and the outline are Q2.

## Translator gaps met (nothing worked around with a different meaning)

- `case` takes flat patterns only (`tr.nested-pattern-in-case`): `Some(Layer(X))` is written as two nested `case` forms.
- No integer-to-text builtin and no float-to-text: `view.int_text` (non-negative integers) and the zoom in hundredths of a percent.
- No `array.find`, `array.filter`, `array.fold`, `array.concat`: the cel lookup, the frame index and the row count are recursions over an index, `view.cat` is the concatenation of two arrays.
- A fixed-arity `array.tabulate` evaluates every node of the arity, so every definition a node needs on its own index is guarded by the node's index (`view.timeline_cell`).

## What an open document shows (for the coordinator's first state with a document)

Open document with one sprite of the `cmd:sprite.create` shape (one 100 ms frame, `Layer 1` or `Background` with a cel, default palette, Rgba), no selection, at 1920 x 1080: the layers body `Layers: <name>` with `+` enabled
and one row (eye on, lock off, name, `100%`, `Normal`, `bg` for a background layer); the palettes body `Palette: <name> (16 colours)`, size field 16 and 16 swatches in one row (grey ramp 0, 17, ..., 255) and the footer
"16 of 256 entries"; the timeline `Timeline: <name>`, tag band empty, frame number `1` over column 0, one layer row with a cel button at column 0 for a background layer or a dot for a layer with no cel; the properties body
`Properties` with `Name` (the document name), `Kind` and `Size`; the viewport `400%`, no canvas. An Indexed sprite adds the checker over its transparent swatch. A primary selection of that layer (`cmd:selection.set` with a
`Layer` target, then `selection_primary`) selects its row, changes the properties body to the layer sheet and selects the cel cell of that layer when it has a cel.
