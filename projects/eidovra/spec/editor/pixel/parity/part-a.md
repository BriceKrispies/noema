# Parity matrix, part A: drawing and painting tools

Owner: ASE (Part A). Baseline: pixel editor v1.3.18 (`../baseline.md`), latest point release v1.3.18.6 (S15).

## 1. Format

Every row is one pixel editor feature of part A, or one undocumented point that the baseline (`../baseline.md` §2.2)
lists and that must be decided. Columns:

| Column | Meaning |
|---|---|
| Feature | The pixel editor feature, as the documentation names it |
| pixel editor source | The source id in `baseline.md` §2 (S2 to S8, S15, S16), or `silent` |
| REQ | The Eidovra requirement(s) that specify it |
| cmd / qry | The command or query that carries it, or `none` with the reason in the Status cell |
| Status | `specified`, or `deliberate-difference` followed by the ADR that records it. Nothing else is allowed |

A row whose pixel editor source is `silent` has its decision in the cited Eidovra file, with its rationale. A silent
row is `specified` (the decision is specified) unless Eidovra departs from a documented pixel editor behaviour, which is
a `deliberate-difference`. Silent rows are not deliberate differences by default.

## 2. Matrix

| Feature | pixel editor source | REQ | cmd / qry | Status |
|---|---|---|---|---|
| Parity baseline and re-audit | S15 | REQ-ASE-001 | none (document process) | specified (`../baseline.md` §5) |
| Stroke as one command | silent | REQ-ASE-002, REQ-ASE-004 | cmd:draw.stroke | deliberate-difference ADR-0450 |
| Stroke point validation and sampling | silent | REQ-ASE-003 | cmd:draw.stroke | specified (`tools/stroke-model.md` §4 steps 3 and 6, with ALG-BRESENHAM, the canonical direction over RAS `line_pixels`) |
| Preview Window | S2 (listed by name only, no description) | REQ-ASE-042 | qry:draw.preview | specified (`tools/stroke-model.md` §5: the preview is exact; the window is UI viewport state) |
| Pencil | S2 (B); S8 lists P | REQ-ASE-005 | cmd:draw.stroke | specified (key B by ADR-0455) |
| Eraser | S2 (E) | REQ-ASE-006 | cmd:draw.stroke | specified (`tools/pencil-eraser-spray.md` §3) |
| Spray | S2 (tool listed; behaviour silent) | REQ-ASE-007 | cmd:draw.stroke | specified (silent: tick model per centre element and radius rule of `tools/pencil-eraser-spray.md` §4) |
| Pixel-perfect mode | silent (S2 lists no behaviour) | REQ-ASE-027 | cmd:draw.stroke | specified (`tools/pencil-eraser-spray.md` §2.2: active only for a 1-pixel Round or Square brush without a size dynamic; the filter is RAS `pixel_perfect`) |
| Line | S2 (L) | REQ-ASE-008 | cmd:draw.stroke | specified (`tools/shapes.md` §3.1, ALG-BRESENHAM) |
| Curve | S2 (Shift+L) | REQ-ASE-009 | cmd:draw.stroke | specified (control points 0 to 2 and gesture of `tools/navigation-picking.md` §4A.2; silent in S2) |
| Rectangle | S2 (U) | REQ-ASE-010 | cmd:draw.stroke | specified |
| Filled Rectangle | S2 (U); the second-press rule is silent | REQ-ASE-010 | cmd:draw.stroke | specified (second press of U, `tools/navigation-picking.md` §6; silent in S2) |
| Ellipse | S2 (Shift+U) | REQ-ASE-011 | cmd:draw.stroke | specified |
| Filled Ellipse | silent | REQ-ASE-011 | cmd:draw.stroke | specified (silent: degenerate-axis rule of `tools/shapes.md` §4) |
| Contour | S2 (D, spelled "Countour" on the page) | REQ-ASE-012, REQ-ASE-831 | cmd:draw.stroke | specified (closing rule of `tools/shapes.md` §3.5; filled interior `shapes.md` §4.2, `data/gui.xml` fill=always; silent in S2) |
| Rounded rectangle (Corner Radius, key C) | Context Bar page; release 1.3.17-beta1 | REQ-ASE-832, REQ-ASE-833, REQ-ASE-837 | cmd:draw.stroke, cmd:mask.select_rounded_rect | specified (`tools/shapes.md` §4.3; ADR-1183) |
| Text tool and Insert Text | Text Tool page; release 1.3.11-beta1 | REQ-ASE-834 to REQ-ASE-838 | cmd:draw.text, qry:draw.text_preview | specified (`tools/text-tool.md`; ADR-1184) |
| Polygon | S2 (Shift+D) | REQ-ASE-013, REQ-ASE-041 | cmd:draw.stroke | specified (vertex gesture of `tools/navigation-picking.md` §4A.3; close option in payload) |
| Paint Bucket | S2 (left: foreground, right: background) | REQ-ASE-014, REQ-ASE-040, REQ-ASE-052, REQ-ASE-854, REQ-ASE-855 | cmd:draw.fill | specified (tolerance metric and region rule of `tools/fill-gradient-effects.md` §1.3; 4 or 8 connectivity, stop at grid and refer to the visible layers in `parity-gaps/tool-options.md` §6) |
| Gradient | silent (no Gradient page in S2) | REQ-ASE-015, REQ-ASE-041 | cmd:draw.gradient | specified (linear and radial; interpolation and gesture in `tools/fill-gradient-effects.md` §3 and `tools/navigation-picking.md` §4A.4) |
| Gradient dithering | Context Bar page: None, Bayer 2x2, 4x4, 8x8 (algorithm not described) | REQ-ASE-856 | cmd:draw.gradient | specified (`parity-gaps/tool-options.md` §7; ADR-1190, which replaces the earlier decision that it is not offered) |
| Blur | silent (not an ink, S3) | REQ-ASE-016 | cmd:draw.stroke | deliberate-difference ADR-0451 |
| Jumble | silent (not an ink, S3) | REQ-ASE-017 | cmd:draw.stroke | deliberate-difference ADR-0451 |
| Eyedropper | S2 (Alt or I), S8 (Alt) | REQ-ASE-020, REQ-ASE-032, REQ-ASE-850, REQ-ASE-851 | qry:color.sample, cmd:color.pick, cmd:color.set_foreground, cmd:color.set_background, cmd:tool.select (temporary), cmd:tool.restore | specified (pick mode RGB, HSV, HSL and the sample choice All Layers, Current Layer, First Reference Layer: `parity-gaps/tool-options.md` §3 and §4; picking from outside the window is not in this row) |
| Hand | S8 (H, Space) | REQ-ASE-021, REQ-ASE-032 | cmd:tool.select (temporary), cmd:tool.restore; the pan is UI viewport state | specified |
| Zoom | S2 (Z) | REQ-ASE-021 | none: viewport state, no document command (`tools/navigation-picking.md` §3) | specified |
| Move tool, drawing aspects | S2 (Ctrl or ⌘, V) | REQ-ASE-022, REQ-ASE-032, REQ-ASE-852, REQ-ASE-853 | cmd:tool.select, cmd:cel.translate | specified (`tools/navigation-picking.md` §5.2 and §7; Auto Select Layer and the drag of several cels in `parity-gaps/tool-options.md` §5) |
| Ink: Simple | S3 | REQ-ASE-018 | cmd:draw.stroke | specified (default ink) |
| Ink: Alpha Compositing | S3 | REQ-ASE-018 | cmd:draw.stroke | specified |
| Ink: Copy Alpha+Color | S3 | REQ-ASE-018 | cmd:draw.stroke | specified |
| Ink: Lock Alpha | S3 | REQ-ASE-018 | cmd:draw.stroke | specified |
| Ink: Shading | S4 | REQ-ASE-019 | cmd:draw.stroke, cmd:draw.fill | deliberate-difference ADR-0456 (once per stroke; threshold 128) |
| Brush: Round | S5 (default) | REQ-ASE-023 | cmd:tool.set_settings, cmd:brush.set_active | specified |
| Brush: Square with angle | S5 | REQ-ASE-023, REQ-ASE-024 | cmd:tool.set_settings | specified (rotation within diameter window) |
| Brush: Line with angle | S5 | REQ-ASE-023, REQ-ASE-024 | cmd:tool.set_settings | specified (size dynamic changes the Line's length) |
| Brush: size and angle | S5 | REQ-ASE-024 | cmd:tool.set_settings | specified (defaults silent, `colour.md` §4) |
| Custom brush from selection | S5 (Edit > New Brush, Ctrl+B) | REQ-ASE-025 | cmd:brush.create_custom | specified (source is a rectangle or the active selection mask, `brushes.md` §2 `BrushArea`) |
| Custom brush: colour saved with brush | S5 (Foreground/Background/Image Color) | REQ-ASE-025, REQ-ASE-045, REQ-ASE-026 | cmd:brush.recolour | specified (tint model, ADR-0452; `tools/stroke-model.md` §4.1) |
| Image brush type | S5 lists Round, Square, Line and Custom; S11 not fetched | REQ-ASE-023 | cmd:brush.set_active | specified: no image brush type; provisional until S11 is read (`baseline.md` §2.2) |
| Brush pattern alignment | S5 (source, destination, paint brush) | REQ-ASE-026 | cmd:brush.set_active | specified (`brushes.md` §3.7) |
| Brush library undo, active brush separation | silent | REQ-ASE-045 | cmd:brush.create_custom, cmd:brush.delete, cmd:brush.set_active, qry:brush.list | specified |
| Ink: Opacity field | the Context Bar page (field, 0 to 100 percent; the inks are not listed) | REQ-ASE-1100 | cmd:tool.set_settings | specified (`tools/ink-modes.md` §2.6, ADR-1263) |
| Brush preview at the cursor and snap brush to grid | silent; 1.3-rc9 and 1.3.18.4 release notes | REQ-ASE-1103, REQ-ASE-1104 | qry:draw.preview, cmd:draw.stroke | specified (`parity-gaps/brush-cursor.md`, ADR-1261) |
| Pressure: size, shape, ink alpha | S6 | REQ-ASE-029 | cmd:draw.stroke | specified (`tools/symmetry-dynamics.md` §3) |
| Velocity dynamics | S6 | REQ-ASE-029 | cmd:draw.stroke | specified |
| Stylus and trackpad input | S6 (pen pressure); trackpad silent | REQ-ASE-030, REQ-ASE-031 | cmd:draw.stroke | specified (`tools/navigation-picking.md` §4) |
| Stabilizer | the Dynamics page names the toggle only; factor and rule from the source | REQ-ASE-1101, REQ-ASE-1102 | none: the UI boundary smooths the samples before the payload is built; `cmd:draw.stroke` is unchanged | specified (`parity-gaps/stabilizer.md`, ADR-1260) |
| Symmetry: horizontal and vertical | S7 | REQ-ASE-028 | cmd:draw.stroke, cmd:tool.set_symmetry | specified |
| Symmetry: axis position | S7 (drag handle) | REQ-ASE-028, REQ-ASE-1105 | cmd:tool.set_symmetry | specified (half-pixel storage, `tools/symmetry-dynamics.md` §2.1; the drag of the handle on the canvas, §2.7, ADR-1262) |
| Symmetry: reset to centre | S7 | REQ-ASE-028 | cmd:tool.set_symmetry | specified |
| Symmetry: per sprite or per session | S7 describes one setting; scope silent | REQ-ASE-028, REQ-ASE-037 | cmd:tool.set_symmetry, qry:tool.state | specified: one session value (ADR-0472) |
| Symmetry: diagonal and combined | S7 lists horizontal and vertical only; the release notes (v1.3.11-beta1) add the diagonal modes | REQ-ASE-028, REQ-ASE-870 | cmd:tool.set_symmetry (`right_diagonal` and `left_diagonal` beside the axes) | specified: ADR-1197 (the geometry is an Eidovra decision, the page being silent); AC-ASE-870.1 fixes the copy set |
| Tiled Mode | S2 (the page says only that it is a quick way to draw patterns; the release notes show it acting on lines, the wand, selection moves and floating images) | REQ-ASE-053 | `cmd:tool.set_tiled_mode` of REQ-ASE-809 and REQ-ASE-810 (`parity-gaps/view.md`); the three draw payloads carry the mode (`parity-gaps/tiled-drawing.md`, REQ-ASE-874 to REQ-ASE-876) | specified: ADR-1201 (one wrapping rule; supersedes ADR-0489, ADR-1152 and ADR-1158 where they excluded drawing into the copies) |
| Foreground and background colour | S2 (left and right click) | REQ-ASE-031, REQ-ASE-035 | cmd:color.set_foreground, cmd:color.set_background, cmd:color.swap, cmd:color.reset | specified |
| Colour mode conversion of session colours | silent | REQ-ASE-051 | cmd:color.set_foreground, cmd:color.set_background, cmd:draw.stroke | specified (silent: boundary conversion, ADR-0453) |
| Tool keys | S2, S8 | REQ-ASE-034 | cmd:tool.select | specified (Pencil key ADR-0455; table in `tools/navigation-picking.md` §6) |
| Shift and Ctrl shape constraints | S2 (silent on constraints) | REQ-ASE-033 | cmd:draw.stroke | specified (action modifiers of `parity-gaps/action-modifiers.md`: straight line, angle snap, square, centre, rotate, move origin; `tools/navigation-picking.md` §5.3, ADR-1245, ADR-1246, ADR-1247) |
| Indexed colour ops in drawing | silent | REQ-ASE-018 | cmd:draw.stroke | specified (`tools/ink-modes.md` §2.3) |
| Undo of a drawing operation | silent | REQ-ASE-004, REQ-ASE-049 | cmd:draw.stroke, cmd:draw.fill, cmd:draw.gradient | specified |
| Drawing performance | silent | REQ-ASE-039 | cmd:draw.stroke, cmd:draw.fill, cmd:draw.gradient | specified (ADR-0471) |
| Deterministic results across platforms | silent | REQ-ASE-047, REQ-ASE-048 | all draw commands | specified (ADR-0008) |

## 3. Re-audit

A new pixel editor release follows `../baseline.md` §5: a new `part-a-<version>.md` file is written, and each changed row
gets `revised` or `superseded by ADR-NNNN`.

## 4. Requirements of this file

### REQ-ASE-001 — Parity matrix is complete for part A

- **Statement:** Every feature of the pixel editor's part-A documentation pages named in `../baseline.md` §2 has a row in §2 of this file, with a REQ, a cmd or qry (or `none` with its reason), and a status of `specified` or `deliberate-difference` with an ADR.
- **Priority:** must

#### AC-ASE-001.1 — Row coverage

- **Criterion:** An automated check over the source list S2 to S8 and S15 finds every listed part-A feature in §2 of this file, with a non-empty REQ, cmd/qry column and status column, the status beginning with `specified` or `deliberate-difference ADR-`. Every `REQ-ASE` identifier named in §2 is defined. Zero rows missing and zero rows with an empty or disallowed column.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["run the automated check over source list S2 to S8 and S15", "find each listed part-A feature in section 2 of this file", "check that each row has a non-empty REQ column, a cmd or qry column and a status column, and that the status begins with specified or deliberate-difference ADR-", "check that every REQ-ASE identifier named in section 2 is defined"].
expect := [rows_missing == 0, rows_with_empty_or_disallowed_column == 0].
```

### REQ-ASE-048 — Determinism of non-stroke operations

- **Statement:** The paint bucket, gradient, shape fills and outline paths produce bit-identical results on native x86-64, native aarch64 and wasm32 for the same inputs.
- **Priority:** must

#### AC-ASE-048.1 — Cross-platform golden for fills and shapes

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

### REQ-ASE-053 — Tiled Mode draws into the canvas by one wrapping rule

- **Statement:** Tiled Mode, the Drawing helper that the S2 page names beside Preview Window and Symmetry, draws and selects across the canvas edges by the one rule of `parity-gaps/tiled-drawing.md` §2 (REQ-ASE-874 to REQ-ASE-876, ADR-1201). Its setting and its display are specified by REQ-ASE-809 and REQ-ASE-810 (`parity-gaps/view.md`: `cmd:tool.set_tiled_mode`, a per-sprite session value stored in no revision and no file). `StrokeInput`, `FillInput` and `GradientInput` carry the mode as their last field `tiled`; no other `cmd:` or `qry:` identifier defined in `editor/pixel-editor/tools/` carries a tiled setting. ADR-0489, ADR-1152 and ADR-1158, which said that no draw command writes into a repeated copy and that strokes are not wrapped, are superseded by ADR-1201.
- **Priority:** must

#### AC-ASE-053.1 — Tiled Mode row and decision record

- **Criterion:** The row `Tiled Mode` of §2 cites REQ-ASE-053, REQ-ASE-809, REQ-ASE-810, REQ-ASE-874 to REQ-ASE-876 and ADR-1201; ADR-1201 is accepted and ADR-0489, ADR-1152 and ADR-1158 name it as their superseder; the only `cmd:` or `qry:` payloads defined in `editor/pixel-editor/tools/` with a member that names tiling are `StrokeInput`, `FillInput` and `GradientInput`, each with the single member `tiled`. Zero exceptions.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["read the Tiled Mode row of section 2 of this file", "check that it cites REQ-ASE-053, REQ-ASE-809, REQ-ASE-810, REQ-ASE-874, REQ-ASE-875, REQ-ASE-876 and ADR-1201", "check that ADR-1201 is accepted and that ADR-0489, ADR-1152 and ADR-1158 are superseded by ADR-1201", "check that the payloads in editor/pixel-editor/tools/ with a member whose name contains the word tiled are StrokeInput, FillInput and GradientInput, each with the one member tiled"].
expect := [missing_citations == 0, superseded_adrs_without_superseder == 0, tiled_members_outside_the_three_payloads == 0].
```

### REQ-ASE-054 — Pixel buffer enumeration and write for sprite-target palette commands

- **Statement:** ASE provides RAS two pure state functions, not commands, with no MCP tool and no CLI form: `cel_buffers(sprite) -> Result<Vec<PixelBuffer>, AseError>` and `set_cel_buffers(sprite, buffers) -> Result<(), AseError>` (`raster/palette.md` §8.4; `_interfaces.md` Provides). Both act on the working state of the transition of the calling command and never open a transition or a revision of their own. `cel_buffers` returns, in this order, (1) the image of every cel whose content is `CelContent::Image`, one entry per holder, in ascending frame order and, within a frame, in layer stack order from the bottom, groups walked depth first; a linked cel and a tilemap cel contribute no entry; (2) every tile of every tileset of the sprite, in the order of `Sprite.tilesets` and ascending tile index, index 0 included. Cels of hidden layers, locked layers and layers inside groups are included. `set_cel_buffers` takes a Vec of exactly the length and order of that enumeration and replaces each image and each tile by the entry at the same position; it checks every entry before it writes any: the entry's colour mode must equal the sprite's colour mode (else `err:raster.mode_mismatch`), and its width and height must equal those of the entry it replaces and the count must equal the length of the enumeration (else `err:sprite.buffer_set_mismatch`). A sprite id that is absent returns `err:sprite.not_found` from both. `set_cel_buffers` does not test layer locks, because a palette remap is not drawing; it leaves cel positions, opacity, z-index, ids and the authored pixel total unchanged; linked cels follow their holders. A failed call leaves the state unchanged. Both functions run inside the one transition of the sprite-target palette command (`add`, `remove`, `move`, `resize`, `sort`, `import`), so the new palette, the remapped buffers and the pixel-payload remap form one revision.
- **Priority:** must

#### AC-ASE-054.1 — Enumeration order and coverage

- **Criterion:** For a fixture sprite with 3 frames and 4 layers (one hidden, one locked, one inside a group, one tilemap layer with a 3-tile tileset) and 2 linked cels, `cel_buffers` returns exactly the number of `CelContent::Image` cels plus the number of tiles (index 0 included), in the order of REQ-ASE-054, and the length equals that count in 100% of 20 generated sprites of the same shape. Zero missing or extra entries.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(cel_buffers(ase.fixture_sprite("cel_buffers_3_frames_4_layers_2_links")) == Ok(ase.buffer_enumeration(ase.fixture_sprite("cel_buffers_3_frames_4_layers_2_links")))
              and array.len(ase.buffer_enumeration(ase.fixture_sprite("cel_buffers_3_frames_4_layers_2_links")))
                  == ase.image_cel_count(ase.fixture_sprite("cel_buffers_3_frames_4_layers_2_links")) + ase.tile_count(ase.fixture_sprite("cel_buffers_3_frames_4_layers_2_links")))
    & all(S, sprite,
        holds(array.len(ase.buffer_enumeration(S)) == ase.image_cel_count(S) + ase.tile_count(S))).
evidence := [concrete, sampled(gen.SameShapeSprite, 20)].
```

#### AC-ASE-054.2 — Identity write and refusals leave the state unchanged

- **Criterion:** `set_cel_buffers(sprite, cel_buffers(sprite))` leaves the BLAKE3 hash of the project state unchanged. Each of four refusals returns its code and leaves that hash unchanged: an absent sprite id (`err:sprite.not_found`), an entry in another colour mode (`err:raster.mode_mismatch`), an entry of different width or height, and a Vec one entry too short (both `err:sprite.buffer_set_mismatch`). Zero state changes in the four cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, sprite,
        holds(ase.state_hash_after(S, cel_buffers(S)) == ase.state_hash(S)))
    & holds(set_cel_buffers(ase.fixture_sprite("absent_sprite"), ase.fixture_buffers("absent_sprite")) == Err("sprite.not_found")
            and ase.state_hash_after(ase.fixture_sprite("absent_sprite"), ase.fixture_buffers("absent_sprite")) == ase.state_hash(ase.fixture_sprite("absent_sprite")))
    & holds(set_cel_buffers(ase.fixture_sprite("other_colour_mode"), ase.fixture_buffers("other_colour_mode")) == Err("raster.mode_mismatch")
            and ase.state_hash_after(ase.fixture_sprite("other_colour_mode"), ase.fixture_buffers("other_colour_mode")) == ase.state_hash(ase.fixture_sprite("other_colour_mode")))
    & holds(set_cel_buffers(ase.fixture_sprite("different_size"), ase.fixture_buffers("different_size")) == Err("sprite.buffer_set_mismatch")
            and ase.state_hash_after(ase.fixture_sprite("different_size"), ase.fixture_buffers("different_size")) == ase.state_hash(ase.fixture_sprite("different_size")))
    & holds(set_cel_buffers(ase.fixture_sprite("one_entry_short"), ase.fixture_buffers("one_entry_short")) == Err("sprite.buffer_set_mismatch")
            and ase.state_hash_after(ase.fixture_sprite("one_entry_short"), ase.fixture_buffers("one_entry_short")) == ase.state_hash(ase.fixture_sprite("one_entry_short"))).
evidence := [universal, concrete, concrete, concrete, concrete].
```

#### AC-ASE-054.3 — One transition

- **Criterion:** A `cmd:palette.remove` on a sprite target with 100 image cels, run once, produces exactly one revision and one undo step, and a forced failure of the 57th buffer of a `set_cel_buffers` call inside it leaves the project hash equal to its value before the command. Zero extra revisions, zero partial writes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("sprite_target", "100 image cels")].
do := [cmd:palette.remove(sprite_target, index), "forced failure of the 57th buffer of set_cel_buffers"].
expect := [revisions_added == 1, undo_steps_added == 1, project_hash_after_failure == project_hash_before_command, extra_revisions == 0, partial_writes == 0].
```

### TEST-ASE-071 — Verification of AC-ASE-001.1

- **Verifies:** AC-ASE-001.1
- **Method:** inspection script over the matrix (a document-process check).

### TEST-ASE-072 — Verification of AC-ASE-048.1

- **Verifies:** AC-ASE-048.1
- **Method:** conformance run of the emitted core on the three targets against Noema's reference machine (ADR-0015).

### TEST-ASE-075 — Verification of AC-ASE-053.1

- **Verifies:** AC-ASE-053.1
- **Method:** inspection script over the matrix row `Tiled Mode` of §2 and over the registry: it checks that the row cites REQ-ASE-053, REQ-ASE-809, REQ-ASE-810, REQ-ASE-874, REQ-ASE-875, REQ-ASE-876 and ADR-1201, that ADR-1201 reads status accepted and the three older ADRs read superseded by ADR-1201, and that the only fields of a `cmd:` or `qry:` defined in `editor/pixel-editor/tools/` with a name containing `tiled` are the member `tiled` of `StrokeInput`, `FillInput` and `GradientInput`. The behavioural checks are TEST-ASE-809, TEST-ASE-810 (`parity-gaps/view.md`) and TEST-ASE-874 to TEST-ASE-876 (`parity-gaps/tiled-drawing.md`).

### TEST-ASE-076 — Verification of AC-ASE-054.1, AC-ASE-054.2, AC-ASE-054.3

- **Verifies:** AC-ASE-054.1, AC-ASE-054.2, AC-ASE-054.3
- **Method:** unit tests over generated sprites for enumeration order, identity write and the four refusals; an integration test that runs `cmd:palette.remove` on a sprite target with 100 cels and counts revisions, with a fault injected at the 57th buffer.
