# Classic-editing matrix, part A: drawing and painting tools

Owner: PXL (Part A).

## 1. Format

Every row is one feature of part A, or one point that the baseline (`../baseline.md` §2)
lists and that is decided. Columns:

| Column | Meaning |
|---|---|
| Feature | The feature |
| REQ | The Eidovra requirement(s) that specify it |
| cmd / qry | The command or query that carries it, or `none` with the reason in the Status cell |
| Status | `specified`, or `deliberate-difference` followed by the ADR that records it. Nothing else is allowed |

A row whose decision is a choice has its rationale in the cited Eidovra file. Such a row is `specified` unless Eidovra
chooses a behaviour that differs from the usual one for a pixel editor, which is a `deliberate-difference`.

## 2. Matrix

| Feature | REQ | cmd / qry | Status |
|---|---|---|---|
| Classic-editing matrix and numbering | REQ-PXL-001 | none (document process) | specified (`../baseline.md` §5) |
| Stroke as one command | REQ-PXL-002, REQ-PXL-004 | cmd:draw.stroke | deliberate-difference ADR-0450 |
| Stroke point validation and sampling | REQ-PXL-003 | cmd:draw.stroke | specified (`tools/stroke-model.md` §4 steps 3 and 6, with ALG-BRESENHAM, the canonical direction over RAS `line_pixels`) |
| Preview Window | REQ-PXL-042 | qry:draw.preview | specified (`tools/stroke-model.md` §5: the preview is exact; the window is UI viewport state) |
| Pencil | REQ-PXL-005 | cmd:draw.stroke | specified (key B by ADR-0455) |
| Eraser | REQ-PXL-006 | cmd:draw.stroke | specified (`tools/pencil-eraser-spray.md` §3) |
| Spray | REQ-PXL-007 | cmd:draw.stroke | specified (tick model per centre element and radius rule of `tools/pencil-eraser-spray.md` §4) |
| Pixel-perfect mode | REQ-PXL-027 | cmd:draw.stroke | specified (`tools/pencil-eraser-spray.md` §2.2: active only for a 1-pixel Round or Square brush without a size dynamic; the filter is RAS `pixel_perfect`) |
| Line | REQ-PXL-008 | cmd:draw.stroke | specified (`tools/shapes.md` §3.1, ALG-BRESENHAM) |
| Curve | REQ-PXL-009 | cmd:draw.stroke | specified (control points 0 to 2 and gesture of `tools/navigation-picking.md` §4A.2) |
| Rectangle | REQ-PXL-010 | cmd:draw.stroke | specified |
| Filled Rectangle | REQ-PXL-010 | cmd:draw.stroke | specified (second press of U, `tools/navigation-picking.md` §6) |
| Ellipse | REQ-PXL-011 | cmd:draw.stroke | specified |
| Filled Ellipse | REQ-PXL-011 | cmd:draw.stroke | specified (degenerate-axis rule of `tools/shapes.md` §4) |
| Contour | REQ-PXL-012, REQ-PXL-831 | cmd:draw.stroke | specified (closing rule of `tools/shapes.md` §3.5; filled interior `shapes.md` §4.2, fill always) |
| Rounded rectangle (Corner Radius, key C) | REQ-PXL-832, REQ-PXL-833, REQ-PXL-837 | cmd:draw.stroke, cmd:mask.select_rounded_rect | specified (`tools/shapes.md` §4.3; ADR-1183) |
| Text tool and Insert Text | REQ-PXL-834 to REQ-PXL-838 | cmd:draw.text, qry:draw.text_preview | specified (`tools/text-tool.md`; ADR-1184) |
| Polygon | REQ-PXL-013, REQ-PXL-041 | cmd:draw.stroke | specified (vertex gesture of `tools/navigation-picking.md` §4A.3; close option in payload) |
| Paint Bucket | REQ-PXL-014, REQ-PXL-040, REQ-PXL-052, REQ-PXL-854, REQ-PXL-855 | cmd:draw.fill | specified (tolerance metric and region rule of `tools/fill-gradient-effects.md` §1.3; 4 or 8 connectivity, stop at grid and refer to the visible layers in `classic-gaps/tool-options.md` §6) |
| Gradient | REQ-PXL-015, REQ-PXL-041 | cmd:draw.gradient | specified (linear and radial; interpolation and gesture in `tools/fill-gradient-effects.md` §3 and `tools/navigation-picking.md` §4A.4) |
| Gradient dithering | REQ-PXL-856 | cmd:draw.gradient | specified (`classic-gaps/tool-options.md` §7; ADR-1190, which replaces the earlier decision that it is not offered) |
| Blur | REQ-PXL-016 | cmd:draw.stroke | deliberate-difference ADR-0451 |
| Jumble | REQ-PXL-017 | cmd:draw.stroke | deliberate-difference ADR-0451 |
| Eyedropper | REQ-PXL-020, REQ-PXL-032, REQ-PXL-850, REQ-PXL-851 | qry:color.sample, cmd:color.pick, cmd:color.set_foreground, cmd:color.set_background, cmd:tool.select (temporary), cmd:tool.restore | specified (pick mode RGB, HSV, HSL and the sample choice All Layers, Current Layer, First Reference Layer: `classic-gaps/tool-options.md` §3 and §4; picking from outside the window is not in this row) |
| Hand | REQ-PXL-021, REQ-PXL-032 | cmd:tool.select (temporary), cmd:tool.restore; the pan is UI viewport state | specified |
| Zoom | REQ-PXL-021 | none: viewport state, no document command (`tools/navigation-picking.md` §3) | specified |
| Move tool, drawing aspects | REQ-PXL-022, REQ-PXL-032, REQ-PXL-852, REQ-PXL-853 | cmd:tool.select, cmd:cel.translate | specified (`tools/navigation-picking.md` §5.2 and §7; Auto Select Layer and the drag of several cels in `classic-gaps/tool-options.md` §5) |
| Ink: Simple | REQ-PXL-018 | cmd:draw.stroke | specified (default ink) |
| Ink: Alpha Compositing | REQ-PXL-018 | cmd:draw.stroke | specified |
| Ink: Copy Alpha+Color | REQ-PXL-018 | cmd:draw.stroke | specified |
| Ink: Lock Alpha | REQ-PXL-018 | cmd:draw.stroke | specified |
| Ink: Shading | REQ-PXL-019 | cmd:draw.stroke, cmd:draw.fill | deliberate-difference ADR-0456 (once per stroke; threshold 128) |
| Brush: Round | REQ-PXL-023 | cmd:tool.set_settings, cmd:brush.set_active | specified |
| Brush: Square with angle | REQ-PXL-023, REQ-PXL-024 | cmd:tool.set_settings | specified (rotation within diameter window) |
| Brush: Line with angle | REQ-PXL-023, REQ-PXL-024 | cmd:tool.set_settings | specified (size dynamic changes the Line's length) |
| Brush: size and angle | REQ-PXL-024 | cmd:tool.set_settings | specified (defaults in `colour.md` §4) |
| Custom brush from selection | REQ-PXL-025 | cmd:brush.create_custom | specified (source is a rectangle or the active selection mask, `brushes.md` §2 `BrushArea`) |
| Custom brush: colour saved with brush | REQ-PXL-025, REQ-PXL-045, REQ-PXL-026 | cmd:brush.recolour | specified (tint model, ADR-0452; `tools/stroke-model.md` §4.1) |
| Image brush type | REQ-PXL-023 | cmd:brush.set_active | specified: no image brush type (`baseline.md` §2) |
| Brush pattern alignment | REQ-PXL-026 | cmd:brush.set_active | specified (`brushes.md` §3.7) |
| Brush library undo, active brush separation | REQ-PXL-045 | cmd:brush.create_custom, cmd:brush.delete, cmd:brush.set_active, qry:brush.list | specified |
| Ink: Opacity field | REQ-PXL-1100 | cmd:tool.set_settings | specified (`tools/ink-modes.md` §2.6, ADR-1263) |
| Brush preview at the cursor and snap brush to grid | REQ-PXL-1103, REQ-PXL-1104 | qry:draw.preview, cmd:draw.stroke | specified (`classic-gaps/brush-cursor.md`, ADR-1261) |
| Pressure: size, shape, ink alpha | REQ-PXL-029 | cmd:draw.stroke | specified (`tools/symmetry-dynamics.md` §3) |
| Velocity dynamics | REQ-PXL-029 | cmd:draw.stroke | specified |
| Stylus and trackpad input | REQ-PXL-030, REQ-PXL-031 | cmd:draw.stroke | specified (`tools/navigation-picking.md` §4) |
| Stabilizer | REQ-PXL-1101, REQ-PXL-1102 | none: the UI boundary smooths the samples before the payload is built; `cmd:draw.stroke` is unchanged | specified (`classic-gaps/stabilizer.md`, ADR-1260) |
| Symmetry: horizontal and vertical | REQ-PXL-028 | cmd:draw.stroke, cmd:tool.set_symmetry | specified |
| Symmetry: axis position | REQ-PXL-028, REQ-PXL-1105 | cmd:tool.set_symmetry | specified (half-pixel storage, `tools/symmetry-dynamics.md` §2.1; the drag of the handle on the canvas, §2.7, ADR-1262) |
| Symmetry: reset to centre | REQ-PXL-028 | cmd:tool.set_symmetry | specified |
| Symmetry: per sprite or per session | REQ-PXL-028, REQ-PXL-037 | cmd:tool.set_symmetry, qry:tool.state | specified: one session value (ADR-0472) |
| Symmetry: diagonal and combined | REQ-PXL-028, REQ-PXL-870 | cmd:tool.set_symmetry (`right_diagonal` and `left_diagonal` beside the axes) | specified: ADR-1197 (the geometry is an Eidovra decision); AC-PXL-870.1 fixes the copy set |
| Tiled Mode | REQ-PXL-053 | `cmd:tool.set_tiled_mode` of REQ-PXL-809 and REQ-PXL-810 (`classic-gaps/view.md`); the three draw payloads carry the mode (`classic-gaps/tiled-drawing.md`, REQ-PXL-874 to REQ-PXL-876) | specified: ADR-1201 (one wrapping rule; supersedes ADR-0489, ADR-1152 and ADR-1158 where they excluded drawing into the copies) |
| Foreground and background colour | REQ-PXL-031, REQ-PXL-035 | cmd:color.set_foreground, cmd:color.set_background, cmd:color.swap, cmd:color.reset | specified |
| Colour mode conversion of session colours | REQ-PXL-051 | cmd:color.set_foreground, cmd:color.set_background, cmd:draw.stroke | specified (boundary conversion, ADR-0453) |
| Tool keys | REQ-PXL-034 | cmd:tool.select | specified (Pencil key ADR-0455; table in `tools/navigation-picking.md` §6) |
| Shift and Ctrl shape constraints | REQ-PXL-033 | cmd:draw.stroke | specified (action modifiers of `classic-gaps/action-modifiers.md`: straight line, angle snap, square, centre, rotate, move origin; `tools/navigation-picking.md` §5.3, ADR-1245, ADR-1246, ADR-1247) |
| Indexed colour ops in drawing | REQ-PXL-018 | cmd:draw.stroke | specified (`tools/ink-modes.md` §2.3) |
| Undo of a drawing operation | REQ-PXL-004, REQ-PXL-049 | cmd:draw.stroke, cmd:draw.fill, cmd:draw.gradient | specified |
| Drawing performance | REQ-PXL-039 | cmd:draw.stroke, cmd:draw.fill, cmd:draw.gradient | specified (ADR-0471) |
| Deterministic results across platforms | REQ-PXL-047, REQ-PXL-048 | all draw commands | specified (ADR-0008) |

## 3. Requirements of this file

### REQ-PXL-001 — Classic-editing matrix is complete for part A

- **Statement:** Every row of the matrix in §2 of this file is implemented, and each row has a REQ, a cmd or qry (or `none` with its reason), and a status of `specified` or `deliberate-difference` with an ADR.
- **Priority:** must

#### AC-PXL-001.1 — Row coverage

- **Criterion:** An automated check over §2 of this file finds, for every row, a non-empty REQ, cmd/qry column and status column, the status beginning with `specified` or `deliberate-difference ADR-`. Every `REQ-PXL` identifier named in §2 is defined. Zero rows missing and zero rows with an empty or disallowed column.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["run the automated check over section 2 of this file", "check that each row has a non-empty REQ column, a cmd or qry column and a status column, and that the status begins with specified or deliberate-difference ADR-", "check that every REQ-PXL identifier named in section 2 is defined"].
expect := [rows_missing == 0, rows_with_empty_or_disallowed_column == 0].
```

### REQ-PXL-048 — Determinism of non-stroke operations

- **Statement:** The paint bucket, gradient, shape fills and outline paths produce bit-identical results on native x86-64, native aarch64 and wasm32 for the same inputs.
- **Priority:** must

#### AC-PXL-048.1 — Cross-platform golden for fills and shapes

- **Criterion:** A fixed suite of 50 fills, 50 gradients and 50 shape strokes (every shape tool and both filled tools) produces, on native x86-64, native aarch64 and wasm32, BLAKE3 hashes of the canonical pixel bytes equal to those that Noema's reference machine computes from the same definitions (ADR-0015). Zero mismatches.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("fills", 50), fixture("gradients", 50), fixture("shape_strokes", 50, "every shape tool and both filled tools")].
reference := "hashes of the Noema reference machine (ADR-0015)".
tolerance := exact.
expect := [blake3_x86_64 == reference, blake3_aarch64 == reference, blake3_wasm32 == reference, mismatches == 0].
```

### REQ-PXL-053 — Tiled Mode draws into the canvas by one wrapping rule

- **Statement:** Tiled Mode, a drawing helper beside Preview Window and Symmetry, draws and selects across the canvas edges by the one rule of `classic-gaps/tiled-drawing.md` §2 (REQ-PXL-874 to REQ-PXL-876, ADR-1201). Its setting and its display are specified by REQ-PXL-809 and REQ-PXL-810 (`classic-gaps/view.md`: `cmd:tool.set_tiled_mode`, a per-sprite session value stored in no revision and no file). `StrokeInput`, `FillInput` and `GradientInput` carry the mode as their last field `tiled`; no other `cmd:` or `qry:` identifier defined in `editor/pixel/tools/` carries a tiled setting. ADR-0489, ADR-1152 and ADR-1158, which said that no draw command writes into a repeated copy and that strokes are not wrapped, are superseded by ADR-1201.
- **Priority:** must

#### AC-PXL-053.1 — Tiled Mode row and decision record

- **Criterion:** The row `Tiled Mode` of §2 cites REQ-PXL-053, REQ-PXL-809, REQ-PXL-810, REQ-PXL-874 to REQ-PXL-876 and ADR-1201; ADR-1201 is accepted and ADR-0489, ADR-1152 and ADR-1158 name it as their superseder; the only `cmd:` or `qry:` payloads defined in `editor/pixel/tools/` with a member that names tiling are `StrokeInput`, `FillInput` and `GradientInput`, each with the single member `tiled`. Zero exceptions.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["read the Tiled Mode row of section 2 of this file", "check that it cites REQ-PXL-053, REQ-PXL-809, REQ-PXL-810, REQ-PXL-874, REQ-PXL-875, REQ-PXL-876 and ADR-1201", "check that ADR-1201 is accepted and that ADR-0489, ADR-1152 and ADR-1158 are superseded by ADR-1201", "check that the payloads in editor/pixel/tools/ with a member whose name contains the word tiled are StrokeInput, FillInput and GradientInput, each with the one member tiled"].
expect := [missing_citations == 0, superseded_adrs_without_superseder == 0, tiled_members_outside_the_three_payloads == 0].
```

### REQ-PXL-054 — Pixel buffer enumeration and write for sprite-target palette commands

- **Statement:** PXL provides RAS two pure state functions, not commands, with no MCP tool and no CLI form: `cel_buffers(sprite) -> Result<Vec<PixelBuffer>, PxlError>` and `set_cel_buffers(sprite, buffers) -> Result<(), PxlError>` (`raster/palette.md` §8.4; `_interfaces.md` Provides). Both act on the working state of the transition of the calling command and never open a transition or a revision of their own. `cel_buffers` returns, in this order, (1) the image of every cel whose content is `CelContent::Image`, one entry per holder, in ascending frame order and, within a frame, in layer stack order from the bottom, groups walked depth first; a linked cel and a tilemap cel contribute no entry; (2) every tile of every tileset of the sprite, in the order of `Sprite.tilesets` and ascending tile index, index 0 included. Cels of hidden layers, locked layers and layers inside groups are included. `set_cel_buffers` takes a Vec of exactly the length and order of that enumeration and replaces each image and each tile by the entry at the same position; it checks every entry before it writes any: the entry's colour mode must equal the sprite's colour mode (else `err:raster.mode_mismatch`), and its width and height must equal those of the entry it replaces and the count must equal the length of the enumeration (else `err:sprite.buffer_set_mismatch`). A sprite id that is absent returns `err:sprite.not_found` from both. `set_cel_buffers` does not test layer locks, because a palette remap is not drawing; it leaves cel positions, opacity, z-index, ids and the authored pixel total unchanged; linked cels follow their holders. A failed call leaves the state unchanged. Both functions run inside the one transition of the sprite-target palette command (`add`, `remove`, `move`, `resize`, `sort`, `import`), so the new palette, the remapped buffers and the pixel-payload remap form one revision.
- **Priority:** must

#### AC-PXL-054.1 — Enumeration order and coverage

- **Criterion:** For a fixture sprite with 3 frames and 4 layers (one hidden, one locked, one inside a group, one tilemap layer with a 3-tile tileset) and 2 linked cels, `cel_buffers` returns exactly the number of `CelContent::Image` cels plus the number of tiles (index 0 included), in the order of REQ-PXL-054, and the length equals that count in 100% of 20 generated sprites of the same shape. Zero missing or extra entries.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(cel_buffers(pxl.fixture_sprite("cel_buffers_3_frames_4_layers_2_links")) == Ok(pxl.buffer_enumeration(pxl.fixture_sprite("cel_buffers_3_frames_4_layers_2_links")))
              and array.len(pxl.buffer_enumeration(pxl.fixture_sprite("cel_buffers_3_frames_4_layers_2_links")))
                  == pxl.image_cel_count(pxl.fixture_sprite("cel_buffers_3_frames_4_layers_2_links")) + pxl.tile_count(pxl.fixture_sprite("cel_buffers_3_frames_4_layers_2_links")))
    & all(S, sprite,
        holds(array.len(pxl.buffer_enumeration(S)) == pxl.image_cel_count(S) + pxl.tile_count(S))).
evidence := [concrete, sampled(gen.SameShapeSprite, 20)].
```

#### AC-PXL-054.2 — Identity write and refusals leave the state unchanged

- **Criterion:** `set_cel_buffers(sprite, cel_buffers(sprite))` leaves the BLAKE3 hash of the project state unchanged. Each of four refusals returns its code and leaves that hash unchanged: an absent sprite id (`err:sprite.not_found`), an entry in another colour mode (`err:raster.mode_mismatch`), an entry of different width or height, and a Vec one entry too short (both `err:sprite.buffer_set_mismatch`). Zero state changes in the four cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, sprite,
        holds(pxl.state_hash_after(S, cel_buffers(S)) == pxl.state_hash(S)))
    & holds(set_cel_buffers(pxl.fixture_sprite("absent_sprite"), pxl.fixture_buffers("absent_sprite")) == Err("sprite.not_found")
            and pxl.state_hash_after(pxl.fixture_sprite("absent_sprite"), pxl.fixture_buffers("absent_sprite")) == pxl.state_hash(pxl.fixture_sprite("absent_sprite")))
    & holds(set_cel_buffers(pxl.fixture_sprite("other_colour_mode"), pxl.fixture_buffers("other_colour_mode")) == Err("raster.mode_mismatch")
            and pxl.state_hash_after(pxl.fixture_sprite("other_colour_mode"), pxl.fixture_buffers("other_colour_mode")) == pxl.state_hash(pxl.fixture_sprite("other_colour_mode")))
    & holds(set_cel_buffers(pxl.fixture_sprite("different_size"), pxl.fixture_buffers("different_size")) == Err("sprite.buffer_set_mismatch")
            and pxl.state_hash_after(pxl.fixture_sprite("different_size"), pxl.fixture_buffers("different_size")) == pxl.state_hash(pxl.fixture_sprite("different_size")))
    & holds(set_cel_buffers(pxl.fixture_sprite("one_entry_short"), pxl.fixture_buffers("one_entry_short")) == Err("sprite.buffer_set_mismatch")
            and pxl.state_hash_after(pxl.fixture_sprite("one_entry_short"), pxl.fixture_buffers("one_entry_short")) == pxl.state_hash(pxl.fixture_sprite("one_entry_short"))).
evidence := [universal, concrete, concrete, concrete, concrete].
```

#### AC-PXL-054.3 — One transition

- **Criterion:** A `cmd:palette.remove` on a sprite target with 100 image cels, run once, produces exactly one revision and one undo step, and a forced failure of the 57th buffer of a `set_cel_buffers` call inside it leaves the project hash equal to its value before the command. Zero extra revisions, zero partial writes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("sprite_target", "100 image cels")].
do := [cmd:palette.remove(sprite_target, index), "forced failure of the 57th buffer of set_cel_buffers"].
expect := [revisions_added == 1, undo_steps_added == 1, project_hash_after_failure == project_hash_before_command, extra_revisions == 0, partial_writes == 0].
```

### TEST-PXL-071 — Verification of AC-PXL-001.1

- **Verifies:** AC-PXL-001.1
- **Method:** inspection script over the matrix (a document-process check).

### TEST-PXL-072 — Verification of AC-PXL-048.1

- **Verifies:** AC-PXL-048.1
- **Method:** conformance run of the emitted core on the three targets against Noema's reference machine (ADR-0015).

### TEST-PXL-075 — Verification of AC-PXL-053.1

- **Verifies:** AC-PXL-053.1
- **Method:** inspection script over the matrix row `Tiled Mode` of §2 and over the registry: it checks that the row cites REQ-PXL-053, REQ-PXL-809, REQ-PXL-810, REQ-PXL-874, REQ-PXL-875, REQ-PXL-876 and ADR-1201, that ADR-1201 reads status accepted and the three older ADRs read superseded by ADR-1201, and that the only fields of a `cmd:` or `qry:` defined in `editor/pixel/tools/` with a name containing `tiled` are the member `tiled` of `StrokeInput`, `FillInput` and `GradientInput`. The behavioural checks are TEST-PXL-809, TEST-PXL-810 (`classic-gaps/view.md`) and TEST-PXL-874 to TEST-PXL-876 (`classic-gaps/tiled-drawing.md`).

### TEST-PXL-076 — Verification of AC-PXL-054.1, AC-PXL-054.2, AC-PXL-054.3

- **Verifies:** AC-PXL-054.1, AC-PXL-054.2, AC-PXL-054.3
- **Method:** unit tests over generated sprites for enumeration order, identity write and the four refusals; an integration test that runs `cmd:palette.remove` on a sprite target with 100 cels and counts revisions, with a fault injected at the 57th buffer.
