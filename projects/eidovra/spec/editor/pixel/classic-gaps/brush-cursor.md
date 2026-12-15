# Parity gaps: the brush preview at the cursor and snapping the brush to the grid

Owner: PXL (area PXL, parity gap files); the cursor drawing is rendered by UI, the snapping is done by the UI boundary that builds the stroke samples. Identifiers: REQ-PXL-1103 and REQ-PXL-1104, AC-PXL-1103.n and AC-PXL-1104.n, TEST-PXL-1103 and TEST-PXL-1104. Decision: ADR-1261.

Sources, read 2026-12-12. The pixel editor documentation describes neither. The release notes (https://www.pixel-editor.org/release-notes/) record, in 1.3-rc9, a fix of an incorrect brush preview while Snap to Grid is active, and, in 1.3.18.4 (`baseline.md` §1), a fix of the Snap to Grid alignment of brushes larger than one pixel (issue 5998 of https://github.com/pixel-editor/pixel-editor: with a 10 by 10 square brush and a 16 by 16 grid, a press at x = y = 25 must stamp the box that begins at 16, not at 32). The rest is read from the source repository: `src/app/ui/editor/brush_preview.cpp`, `src/app/tools/tool_loop_manager.cpp` (`snapToGrid`), `src/app/snap_to_grid.cpp`, `src/app/ui/editor/tool_loop_impl.cpp` and `data/pref.xml` (the options `brush_preview`, `tile_preview` and `snap_to_grid` of the cursor section, and `show.brush_preview` of the document). It is written here in other words.

## 1. What pixel editor does

**The preview.** The cursor over the canvas is drawn from three parts: a crosshair, the outline of the footprint of the active brush, and a full preview of the pixels the brush would paint. The preference "Brush Preview" chooses among None, Edges Only, Full Preview (the default), Full Preview with All Tools and Full Preview and Edges; the same choice exists for the tile cursor of a tilemap in Draw Tiles mode. View > Show > Brush Preview turns the preview off for the document, whatever the preference says. The full preview is drawn only for tools that paint a brush stamp; for tools that act on the pixels under them (Eraser, Blur, Jumble), and for a colour that is transparent on a transparent layer, the "Full" choice shows the outline instead, and "Full Preview with All Tools" shows the stamp for those tools too. The selection tools and the Slice tool show only the crosshair. With a size or angle dynamic on a freehand tool the footprint is that of the dynamic's minimum.

**Snapping.** With the document's grid snap on (View > Snap to Grid), a point that a brush tool receives is moved so that the top-left corner of the brush box lies on the nearest grid vertex. The rule of the fixed 1.3.18.4 is the one of the example above. the pixel editor's preview applies the same move only when the cursor preference `snap_to_grid` (default off) is also on, so with its default the preview and the stamp can disagree; the rule here is that they cannot.

## 2. The brush preview at the cursor (REQ-PXL-1103)

### 2.1 Settings

| Setting | Where | Values | Default |
|---|---|---|---|
| Brush Preview toggle | `ToolState.show.brush_preview`, shown as View > Show > Brush Preview (`classic-gaps/view.md` §3.3), stored as the preference `view.show_brush_preview` | on, off | on |
| Brush Preview in the Preview window | `ToolState.show.brush_preview_in_preview`, stored as `view.show_brush_preview_in_preview` | on, off | off |
| `cursors.brush_preview_style` | preference (`classic/part-d-preferences.md` §1.9) | `none`, `edges`, `full`, `full_all_tools`, `full_and_edges` | `full` |
| `cursors.tile_preview_style` | preference, used instead of the one above when the active layer is a tilemap layer in the Draw Tiles mode (`tilemaps/tilemap-edit.md` §2) | the same five values | `full` |
| `cursors.crosshair` | preference (existing) | `off`, `small`, `full` | `small` |

The crosshair is drawn by the rule of its own preference and is not changed by this section.

### 2.2 The footprint

The footprint `F` of the next dab of the active tool is the set of cells of the stamp of the brush of the active tool's settings, placed on the cursor cell after the snapping of §3, as the stamp is placed in a stroke (`brushes.md` §3, the box is `lo..=hi` in each axis around the centre cell):

- Tools that have a brush: Pencil, Eraser, Spray, Blur, Jumble, Line, Curve, Rectangle, FilledRectangle, Ellipse, FilledEllipse, Contour, Polygon and Gradient. Their footprint is the stamp of `settings.brush` of that tool.
- Paint Bucket: one cell, unless the brush is a custom (image) brush, which gives its own box.
- A tilemap layer in the Draw Tiles mode (`tilemaps/tilemap-edit.md` §2): the box of one tile of the tileset at the tile cell under the cursor (`tilemaps/tilemap-edit.md`).
- With a size or angle dynamic on Pencil, Eraser, Spray, Blur or Jumble (the freehand tools with no fill), the stamp is made with the diameter or the angle of the dynamic row's `min` instead of the static value (`symmetry-dynamics.md` §3.2; Silhouette and Pattern brushes have no dynamic).
- Every other tool (the marquees, the lassos, Magic Wand, Slice, Move, Hand, Zoom, Eyedropper and Text): no footprint; the cursor is the crosshair only.

### 2.3 What is drawn

Let `S` be the style (`cursors.brush_preview_style`, or `cursors.tile_preview_style` for a tilemap layer in Draw Tiles mode) and `T` the toggle. The cursor layer of the viewport draws two parts, the **outline** (the boundary of `F`, one logical point wide, in the colour `cursors.edge_colour`) and the **stamp** (the pixels of the dab, drawn over the canvas):

| `S` | Tools whose ink paints (Pencil, shapes, Spray, Paint Bucket, Gradient) | Tools with an effect ink (Eraser, Blur, Jumble), or a transparent colour on a transparent layer |
|---|---|---|
| `none` | no part | no part |
| `edges` | outline | outline |
| `full` | stamp | outline |
| `full_all_tools` | stamp | stamp |
| `full_and_edges` | stamp and outline | stamp and outline |

- When `T` is off, no part is drawn whatever `S` is.
- The stamp is the pixel changes of `qry:draw.preview` for a payload of one `Down` sample at the snapped cell centre with pressure 1.0, the settings snapshot, symmetry and colour of the session, the button Primary, and the target of the active layer and frame: the result of the tool, drawn above the cel exactly as the committed stroke would write it, including the mirrored copies of the symmetry and the ink opacity. It changes no document and no history. Where no target resolves (no active image layer, a locked or hidden layer, a frame without a cel on a layer that has none) or `qry:draw.preview` returns an error, the stamp is replaced by the outline.
- Neither part is drawn while a gesture is in progress (the live preview of the gesture, `navigation-picking.md` §4 rule 10, replaces it), while the pointer is outside the canvas widget, or while the active tool has no footprint.
- The Preview window draws the stamp at the same cell when `T` and `brush_preview_in_preview` are both on (`classic-gaps/view.md` §3.3).
- Update triggers: the cursor cell changes, the tool, the brush, a setting, the colour, the symmetry, the grid snap or the active layer or frame changes. At most one `qry:draw.preview` is issued per trigger.

## 3. Snapping the brush to the grid (REQ-PXL-1104)

### 3.1 When

Snapping applies when the sprite grid has `snap = true` (`structure/grid-guides.md` §1; View > Snap to Grid, which sets this flag with `cmd:grid.set`) to every sample or corner of the gestures of Pencil, Eraser, Spray, Blur, Jumble, Line, Curve, Rectangle, FilledRectangle, Ellipse, FilledEllipse, Contour, Polygon and Gradient. It does not apply to Paint Bucket, Eyedropper, Magic Wand and Text (one-point tools), to the selection tools (they have their own rule, `selection/drop-and-modifiers.md` §4 and `selection.snap_to_grid`), and not while the active layer is a tilemap layer in the Draw Tiles mode (`tilemaps/tilemap-edit.md` §2) (the tile grid decides there). There is no separate preference: the preview of §2 and the stroke use one condition.

### 3.2 The rule

Let `c = (cx, cy)` be the cell of a sample (`floor` of its raster position), `lo = (lox, loy)` the offset of the top-left cell of the stamp of the brush of the tool's settings from its centre cell (`brushes.md` §3: `lo = −((d − 1) / 2)` for a round, square or line brush of diameter `d`, `−anchor` for a custom, silhouette or pattern brush; for the dynamics of §2.2 the stamp that the press uses), `o = (ox, oy)` the grid origin and `(gw, gh)` its cell. Per axis, with `t = c + lo`:

1. `r = (t − o) mod g` (floor modulo, `0 ≤ r < g`), `q = ((t − o) − r) / g`.
2. `t' = o + q · g + (g if r > floor(g / 2) else 0)`: the nearest vertex, a tie (`r = g / 2` of an even `g`) going to the lower vertex.
3. The snapped cell is `c' = t' − lo`; the snapped position of the sample is the centre of `c'` (`c' + 0.5`).

Example: grid 16 by 16 at the origin, a 10 by 10 square brush (`lo = −4`), a sample in cell 25: `t = 21`, `r = 5`, `t' = 16`, `c' = 20`: the stamp box is `16..=25`, as issue 5998 expects. A 1 by 1 brush has `lo = 0` and moves to the nearest vertex; the same sample goes to `16`.

The snapping is applied by the UI boundary to the position of every sample it builds, after the Stabilizer (`classic-gaps/stabilizer.md` §2.4) and before the symmetry, which the core applies; the payload carries the snapped positions, so the core, a replay and an agent's payload need no setting. The press sample of a straight line from the last drawing point (`action-modifiers.md` §5.1) uses `L` as it is (a previous stroke's last cell is already snapped) and the later samples are snapped.

## 4. Requirements

### REQ-PXL-1103 — Brush preview at the cursor

- **Statement:** The cursor draws the outline and the stamp by the table of §2.3 for the footprint of §2.2, from `qry:draw.preview` and the settings of §2.1, changing no document, and draws nothing of either part when the toggle is off.
- **Priority:** must

#### AC-PXL-1103.1 — Parts by style, tool and toggle

- **Criterion:** For every combination of the five styles, the toggle, the tools of §2.2 (each ink class), a transparent colour on a transparent layer, a tilemap layer in Draw Tiles mode and an unresolved target, the parts drawn equal the table of §2.3. Zero differences over the 2,000 generated cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_brush_preview_case,
        holds(cursor.parts(C) == cursor.reference_parts(C))).
evidence := sampled(gen.BrushPreviewCase, 2000).
```

#### AC-PXL-1103.2 — The stamp is the dab

- **Criterion:** For 1,000 generated tools, brushes, inks, symmetry sets and opacities, the stamp equals the pixel changes of `cmd:draw.stroke` for the same one-sample payload applied to a copy of the sprite, and the document hash is unchanged by the preview. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_brush_dab_case,
        holds(cursor.stamp(C) == draw.reference_changes(project(C), target(C), payload(C)))
        & holds(document.object_hash(document_after_preview(C)) == document.object_hash(document_before_preview(C)))).
evidence := sampled(gen.BrushDabCase, 1000).
```

### REQ-PXL-1104 — Snap brush to grid

- **Statement:** With the sprite grid's snap on, the boundary moves the samples of the tools of §3.1 by the rule of §3.2, so that the stamp box begins on the nearest grid vertex, and the preview of REQ-PXL-1103 uses the same position.
- **Priority:** must

#### AC-PXL-1104.1 — Snapped cell

- **Criterion:** For 20,000 random grids (origin, cell 1 to 64), brushes (diameter 1 to 64, every shape, custom brushes with every anchor), and sample cells (including negative), the snapped cell equals the independent reference of §3.2; the stamp's top-left cell lies on a grid vertex; the example of §3.2 (grid 16, brush 10, cell 25) gives cell 20; with `snap = false` every sample is unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_brush_snap_case,
        holds(grid_snap.cell(C) == grid_snap.reference_cell(C))
        & holds(grid_snap.stamp_top_left_on_vertex(C))).
evidence := sampled(gen.BrushSnapCase, 20000).
```

#### AC-PXL-1104.2 — Preview equals stroke

- **Criterion:** For 1,000 generated presses with snap on, the cell of the preview's footprint centre equals the cell of the first point of the stroke the same press commits, and the tools of §3.1's exclusions are unsnapped. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_brush_snap_press_case,
        holds(cursor.footprint_centre(C) == draw.first_point_cell(C))).
evidence := sampled(gen.BrushSnapPressCase, 1000).
```

## 5. Tests

### TEST-PXL-1103 — Verification of the brush preview

- **Verifies:** AC-PXL-1103.1, AC-PXL-1103.2
- **Method:** table tests of the parts over the style, tool and toggle combinations; property test of the stamp against the committed stroke on a copy.

### TEST-PXL-1104 — Verification of snapping the brush to the grid

- **Verifies:** AC-PXL-1104.1, AC-PXL-1104.2
- **Method:** property tests against an independent reference; the example of issue 5998 as a unit test.

## Generated cases of the criteria

### type:PxlBrushPreviewCase

- **Owner:** PXL

```rust
/// A style, toggle, tool and context of the cursor (AC-PXL-1103.1).
pub struct PxlBrushPreviewCase {
    pub style: BrushPreviewStyle,
    pub toggle: bool,
    pub tool: ToolId,
    pub transparent_colour_on_transparent_layer: bool,
    pub tiles_mode: bool,
    pub target_resolves: bool,
}
```

### type:PxlBrushDabCase

- **Owner:** PXL

```rust
/// One dab previewed and the same dab committed on a copy (AC-PXL-1103.2).
pub struct PxlBrushDabCase {
    pub project: Id<Project>,
    pub target: DrawTarget,
    pub payload: StrokeInput,
}
```

### type:PxlBrushSnapCase

- **Owner:** PXL

```rust
/// A grid, a brush and a sample cell (AC-PXL-1104.1).
pub struct PxlBrushSnapCase {
    pub grid: Grid,
    pub brush: BrushChoice,
    pub cell: (i32, i32),
}
```

### type:PxlBrushSnapPressCase

- **Owner:** PXL

```rust
/// A press with snap on (AC-PXL-1104.2).
pub struct PxlBrushSnapPressCase {
    pub grid: Grid,
    pub tool: ToolId,
    pub settings: ToolSettings,
    pub press: (f64, f64),
}
```
