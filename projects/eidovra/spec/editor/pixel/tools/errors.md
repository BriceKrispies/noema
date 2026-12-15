# Error codes of the drawing, brush, tool and colour commands

Owner: PXL (Part A). Each code is defined by a table row whose first cell is the identifier in backticks
(identifiers.md §3.2). Every command lists the codes it can return (its `Errors` field), and the `Returned by`
column of each row here names the same commands. Errors are values: an error leaves the state unchanged
(contracts.md §4, §16). The `details` payload of each error is the typed Rust variant of the owner's error enum; the
code is the stable string.

## 1. Codes

### 1.1 draw

| Code | Meaning | Returned by |
|---|---|---|
| `err:draw.stroke_empty` | The stroke has no points. | `draw.stroke`, `draw.preview` |
| `err:draw.too_many_points` | More than 65,536 points, or a polygon with more than 10,000 vertices; for `draw.preview`, more than 1,000 points (stroke-model §6). | `draw.stroke`, `draw.preview` |
| `err:draw.invalid_point` | A point has a non-finite coordinate, a coordinate outside `[-65536, 65536]`, a pressure outside `[0, 1]`, a decreasing `t_us`, or a span above 3,600,000,000 µs; a sample with phase `Cancel`, `Down` on a sample other than the first, `Up` on a sample other than the last, or a last phase other than `Up` for `draw.stroke` (stroke-model §2 rule 7); samples with different `eraser` values (rule 8); a tilt component that is not finite or is outside `[-90, 90]` (rule 9); or a gradient endpoint is non-finite. A payload built by the boundary never reaches this code, because the boundary drops such samples (`navigation-picking.md` §4 rules 1 and 7). | `draw.stroke`, `draw.gradient`, `draw.preview` |
| `err:draw.invalid_settings` | A value of the payload is outside its range: brush diameter outside 1 to 256 (257 included), a brush angle that is not finite, spray density, shape or polygon vertex count, a Silhouette or Pattern body that violates INV-PXL-007, a Library brush with no body or a built-in brush with one, a `tool` that differs from `settings.tool`, a non-zero `rotation` on a tool other than the four rectangle and ellipse tools, `closed = true` on a tool other than Polygon, a `symmetry` axis that is `None` (`stroke-model.md` §2 rules 3 to 6), or `eraser = true` with a `tool` or `settings.tool` other than Eraser (rule 8). | `draw.stroke`, `draw.preview`, `draw.text`, `draw.text_preview` |
| `err:draw.payload_too_large` | The serialised request body exceeds 4,194,304 bytes, the size of one command envelope (rulings-r1 R2.11; `stroke-model.md` §6). Returned by the envelope decoder before `transition`. | `draw.stroke`, `draw.fill`, `draw.gradient`, `draw.preview` (as the decoder's code), `draw.text`, `draw.text_preview` |
| `err:draw.color_mode_mismatch` | A payload colour's variant does not match the sprite's mode, (blur and jumble work on Indexed sprites, ADR-1250). Session colour commands never return this code: they store a colour in the mode it is given, and an `Indexed` colour with no sprite is refused with `err:color.sprite_required` (`colour.md` §5 and §6). | `draw.stroke`, `draw.fill`, `draw.gradient`, `draw.preview`, `draw.text`, `draw.text_preview` |
| `err:draw.palette_index_out_of_range` | An `Indexed` payload colour is not less than the palette length and is not the transparent index. This is the drawing-payload owner of the palette-index condition; the session commands use `err:color.index_out_of_range` for the same condition on a session colour. | `draw.stroke`, `draw.fill`, `draw.gradient`, `draw.preview`, `draw.text`, `draw.text_preview` |
| `err:draw.target_not_found` | The sprite, frame or layer named by the target does not exist, or the `sprite` named by `color.set_foreground` or `color.set_background` does not exist. A frame with no cel at the layer is not an error: the cel is created by the growth rule (`stroke-model.md` §4 step 2). | `draw.stroke`, `draw.fill`, `draw.gradient`, `draw.preview`, `brush.create_custom`, `color.sample`, `color.set_foreground`, `color.set_background`, `draw.text`, `draw.text_preview` |
| `err:draw.layer_locked` | The layer is locked. Previews are exempt (stroke-model §5). `brush.create_custom` returns it only when `cut` is true; a create without `cut` reads the cel and is accepted (`brushes.md` §4 rule 6). | `draw.stroke`, `draw.fill`, `draw.gradient`, `brush.create_custom`, `draw.text` |
| `err:draw.layer_not_paintable` | The layer is not an image layer (group, tilemap or reference layer; part C). A hidden image layer is paintable. | `draw.stroke`, `draw.fill`, `draw.gradient`, `draw.preview`, `brush.create_custom`, `draw.text`, `draw.text_preview` |
| `err:draw.work_limit_exceeded` | A limit of stroke-model §6, INV-PXL-009 or REQ-PXL-052 would be exceeded. Nothing is written. | `draw.stroke`, `draw.fill`, `draw.gradient`, `draw.preview`, `draw.text`, `draw.text_preview` |
| `err:draw.not_supported` | The stroke or fill asks for a tool, brush, symmetry, dynamics, pixel-perfect option, ink, colour mode, ink opacity or target that the first slice of the draw pipeline does not apply (`stroke-model.md` section 4.0; WG-6877). Nothing is written. | `draw.stroke`, `draw.preview`, `draw.fill` |
| `err:draw.text_empty` | The text of a text command has no scalar value (`text-tool.md` section 3). | `draw.text`, `draw.text_preview` |
| `err:draw.text_too_long` | The text has more than 4,096 Unicode scalar values (`limit.text_chars_max`). | `draw.text`, `draw.text_preview` |
| `err:draw.font_unavailable` | The `FontRef` of the text settings names an embedded font that the project does not hold (`text-tool.md` section 7). Nothing is substituted and nothing changes. | `draw.text`, `draw.text_preview` |
| `err:text.font_invalid` | The bytes of a font import fail the parse of `text-tool.md` section 4A step 1 (not a TrueType font with `glyf` outlines, a bad offset, a missing table). | `text.font_import` |
| `err:text.font_too_large` | The bytes of a font import are empty or longer than `limit.font_embedded_max`. | `text.font_import` |
| `err:text.font_limit` | A font exceeds `limit.font_glyphs_max`, `limit.font_points_max`, `limit.font_composite_depth_max` or `limit.font_lookups_max`, or the project already holds `limit.fonts_per_project_max` embedded fonts. | `text.font_import` |
| `err:text.font_not_found` | The hash names no embedded font of the project. | `text.font_remove` |
| `err:draw.point_out_of_canvas` | The bucket seed cell is outside the canvas. | `draw.fill` |
[checks: PC-C1-66, AC-PXL-1420.1]

### 1.2 brush

| Code | Meaning | Returned by |
|---|---|---|
| `err:brush.not_found` | No library brush has the id. | `brush.recolour`, `brush.delete`, `brush.get`, `brush.set_active`, `tool.set_settings` (when the stored `BrushChoice` names a missing brush) |
| `err:brush.not_silhouette` | `recolour` names a Pattern brush. | `brush.recolour` |
| `err:brush.source_empty` | The rectangle's intersection with the cel is fully transparent, or the selection mask holds no visible pixel of the cel. | `brush.create_custom` |
| `err:brush.too_large` | The intersection is wider or taller than 256 pixels. | `brush.create_custom` |
| `err:brush.name_conflict` | Another brush of the project has the same name. | `brush.create_custom` |
| `err:brush.invalid_name` | The name is empty, longer than 64 scalar values, or contains a control character. | `brush.create_custom` |
| `err:brush.slot_not_found` | No brush slot has the key. | `brush.save_slot`, `brush.set_slot_lock`, `brush.apply_slot`, `brush.delete_slot` |
| `err:brush.slot_full` | The session already holds 64 brush slots. | `brush.save_slot` |
| `err:brush.slot_all_locked` | Save Brush Here on a slot whose four parameters are all locked; nothing can be overwritten. | `brush.save_slot` |
| `err:brush.library_full` | The library already holds 1,000 brushes. | `brush.create_custom` |

### 1.3 color

| Code | Meaning | Returned by |
|---|---|---|
| `err:color.index_out_of_range` | An `Indexed` session colour's index is not less than the sprite palette length and is not the transparent index. | `color.set_foreground`, `color.set_background` |
| `err:color.screen_source_unavailable` | A `ScreenSample` whose source is `Desktop` while `colour.desktop_pick_allowed` is false (the preference `color.pick_desktop` is off, or `CAP-PLAT-DESKTOP-PICK` is not `Available`, always so in the browser), or from an actor that is not the interactive user (`classic-gaps/colour-ui.md` §9). | `color.pick_screen` |
| `err:color.sprite_required` | An `Indexed` session colour is given without a `sprite`, so no palette exists to check its index (`colour.md` §6). | `color.set_foreground`, `color.set_background` |
| `err:color.sample_out_of_bounds` | The sampled coordinate is outside the canvas (including `i32::MIN` and `i32::MAX`). | `color.sample` |

the retired code color.mode_mismatch (not defined): a session colour is stored in the mode it is given (an `Indexed` colour needs a sprite, `err:color.sprite_required`), and the mode check is made by
`err:draw.color_mode_mismatch` when a payload is built (ADR-0453). It is not defined. [checks: AC-PXL-1420.6]

### 1.4 tool

| Code | Meaning | Returned by |
|---|---|---|
| `err:tool.unknown` | The `ToolId` is not a variant of `type:ToolId` (`stroke-model.md` §2). | `tool.select` |
| `err:tool.temporary_active` | `tool.select` with `temporary = true` was issued while `ToolState.previous` is `Some`: temporary switches do not nest (`navigation-picking.md` §5.2). | `tool.select` |
| `err:tool.no_previous` | `tool.restore` was issued and `ToolState.previous` is `None`. | `tool.restore` |
| `err:tool.setting_out_of_range` | A `ToolSettings` field, a shade ramp (2 to 256 entries), a brush diameter or angle, a symmetry axis, a shape rotation, or a dynamics row is out of range (colour.md §3, symmetry-dynamics.md §2 to §3). A brush diameter outside 1 to 256 (for example 257) or a non-finite angle returns this code only from `tool.set_settings` and `brush.set_active`; in a `draw.stroke`, `draw.gradient` or `draw.preview` payload the same diameter or angle returns err:draw.invalid_settings (`stroke-model.md` §6). The other values of this row (shade ramp, symmetry axis, shape rotation of a setting, dynamics row) return this code in every context that carries them. | `tool.set_settings`, `tool.set_symmetry`, `brush.set_active`, `draw.stroke`, `draw.fill`, `draw.gradient`, `draw.preview` |
| `err:tool.invalid_combination` | A setting is used on a tool that cannot use it (pixel-perfect on a tool other than Pencil or Eraser; a brush on Eyedropper, Hand, Zoom, Move, Paint Bucket or Gradient; Shading with the gradient). | `tool.set_settings`, `brush.set_active`, `draw.stroke`, `draw.gradient`, `draw.preview` |

### 1.5 Override-target codes owned by EDIT

The codes below are defined by EDIT (`editor/non-destructive/errors.md`). They are listed here, with their identifiers in
the second column, because the drawing commands return them for an `Override` target (`stroke-model.md` §4.2). This table
defines nothing; the owner is the first column.

| Owner | Code | Returned by (for an `Override` target) |
|---|---|---|
| EDIT | err:override.layer_not_found | `draw.stroke`, `draw.fill`, `draw.gradient`, `draw.preview` |
| EDIT | err:override.target_not_found | `draw.stroke`, `draw.fill`, `draw.gradient`, `draw.preview` |
| EDIT | err:override.frame_out_of_range | `draw.stroke`, `draw.fill`, `draw.gradient`, `draw.preview` |
| EDIT | err:override.pixel_mode_mismatch | `draw.stroke`, `draw.fill`, `draw.gradient`, `draw.preview` |
| EDIT | err:override.pixel_view_mismatch | `draw.stroke`, `draw.fill`, `draw.gradient`, `draw.preview` |
| EDIT | err:override.pixel_entry_parked | `draw.stroke`, `draw.fill`, `draw.gradient`, `draw.preview` |
| EDIT | err:override.limit_exceeded | `draw.stroke`, `draw.fill`, `draw.gradient`, `draw.preview` |

### 1.6 sprite buffer access

| Code | Meaning | Returned by |
|---|---|---|
| `err:sprite.buffer_set_mismatch` | `set_cel_buffers` received a Vec whose length differs from the enumeration of `cel_buffers`, or an entry whose width or height differs from the entry it replaces (REQ-PXL-054). The colour-mode case is `err:raster.mode_mismatch` and the absent sprite is `err:sprite.not_found`. | `set_cel_buffers` (a state function, inside the transition of every sprite-target `palette.*` command that moves indices) |

## 2. Rules

1. A code is returned only for the cases written in its meaning. A command with an invalid payload returns the first
   failing code in the order of its payload validation: the order of the rows of its decision table, which follow the
   command's `Errors` field with the payload decoder (`err:draw.payload_too_large`) first (`stroke-model.md`, the text
   under the decision table of `cmd:draw.stroke`). That order is not the numbering of the rules of `stroke-model.md` §2:
   the point-count limit of §6 comes before the point rules, and the point rules (§2 rules 7 to 9) come before the
   settings rules (§2 rules 1, 3, 4, 6 and 8). For `cmd:draw.stroke` the payload checks are, in order (ADR-1645 P5):
   | Order | Fault | Code |
   |---|---|---|
   | 1 | the serialised body is larger than `limit.command_body_max` | `err:draw.payload_too_large` |
   | 2 | no points | `err:draw.stroke_empty` |
   | 3 | more points than the tool's limit (65,536 for Pencil, §6) | `err:draw.too_many_points` |
   | 4 | a point fault of §2 rules 7 to 9 (a `Cancel` phase, a phase out of place, a non-finite or out-of-range value, mixed `eraser`) | `err:draw.invalid_point` |
   | 5 | a settings fault of §2 rules 1, 3, 4, 6 and 8 (a rotation outside `[-π, π]`, a brush diameter outside `1..=256`) | `err:draw.invalid_settings` |
   A payload with faults of two orders returns the code of the smaller order.
   The condition of a code is the `When` of the row that returns it in the command's decision table, and the first matching row decides (ADR-1643 item 3). [checks: AC-PXL-1421.1]
2. Session commands (`color.*`, `tool.*`) never change document state, so their errors never change it either.
3. `err:draw.layer_locked` is never returned by `draw.preview` (stroke-model §5).
4. Each condition has one code. Where two commands report the same condition on different data (a payload colour
   and a session colour), the code is owned by the data: `err:draw.palette_index_out_of_range` for payloads and
   `err:color.index_out_of_range` for session colours. The retired code color.mode_mismatch is not defined.
5. Every code named in a command's `Errors` field appears in this file (§1.1 to §1.4, or the EDIT table of §1.5) with
   that command in its `Returned by` column, and every code in §1.1 to §1.4 is returned by at least one command.
   The `draw.preview` row lists exactly the codes of `cmd:draw.stroke` except err:draw.layer_locked. This consistency is checked over the registry by the
   traceability check of `classic/part-a.md` (AC-PXL-001.1), and each code has an acceptance criterion that exercises
   it (AC-PXL-003.3, AC-PXL-004.2, AC-PXL-014.5, AC-PXL-025.3, AC-PXL-032.2, AC-PXL-035.2, AC-PXL-036.3,
   AC-PXL-037.3, AC-PXL-043.2, AC-PXL-045.2, AC-PXL-045.3, AC-PXL-051.2).
[checks: PC-C1-67, PC-C1-68, AC-PXL-1421.2, AC-PXL-1421.3, AC-PXL-1421.4, AC-PXL-1420.2, AC-PXL-1420.3, AC-PXL-1420.4, AC-PXL-1420.5]

## 3. References

- contracts.md §16 (error model), identifiers.md §3.2 (table-row definitions).
- ADR-0453 (colour conversion at the boundary), ADR-0472 (tool state and restore).

## 4. Requirements

### REQ-PXL-1420 — Error registry: one definition per code, traceable to the commands

- **Statement:** Each error code is defined once in §1, every code named in a command's `Errors` field is listed with that command, and the `draw.preview` row lists the codes of `cmd:draw.stroke` except `err:draw.layer_locked`.
- **Priority:** must

#### AC-PXL-1420.1 — The retired code is not defined

- **Criterion:** The retired code `color.mode_mismatch` is not defined in any table of §1. Fails when the code `color.mode_mismatch` has a row in the registry of §1.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(error_registry.defined("color.mode_mismatch") == false).
evidence := static("the code tables of errors.md section 1").
```

#### AC-PXL-1420.2 — Each condition has one code

- **Criterion:** Each condition that a command reports has exactly one code in §1, and where two commands report the same condition on different data each uses the code its data owns (§2 rule 4). Fails when one condition has two codes in the registry, or when the palette-index condition on a payload uses `err:color.index_out_of_range`.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(error_registry.each_condition_has_one_code())
    & holds(error_registry.palette_index_code() \== "color.index_out_of_range").
evidence := [static("the traceability check of errors.md section 2 rule 4"), static("the palette-index row of the section 1 registry")].
```

#### AC-PXL-1420.3 — Errors fields and registry rows agree

- **Criterion:** Every code in the `Errors` field of every command has a row in §1 or §1.5 that names that command in its `Returned by` column, and every code of §1 is returned by at least one command (§2 rule 5). Fails when an `Errors` code has no row naming its command, or a code of §1 is returned by no command.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, command_name, holds(array.all(errors_field(C), E => error_registry.lists(E, C))))
    & all(E, registry_code, holds(array.len(error_registry.commands_of(E)) >= 1)).
evidence := [static("traceability check of errors.md section 1 against the Errors fields of the commands"), static("traceability check of errors.md section 1 for codes returned by no command")].
```

#### AC-PXL-1420.4 — The draw.preview codes are the stroke codes without layer_locked

- **Criterion:** The set of codes in the `Errors` field of `qry:draw.preview` equals the set of codes in the `Errors` field of `cmd:draw.stroke` with `err:draw.layer_locked` removed. Fails when a code is in one set and not in the other.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(codes.set_equal(errors_field("draw.preview"), array.filter(errors_field("draw.stroke"), E => E \== "draw.layer_locked"))).
evidence := concrete.
```

#### AC-PXL-1420.5 — Each code has an acceptance criterion

- **Criterion:** Each code of §1 is named by an acceptance criterion that exercises it, as §2 rule 5 lists. Fails when a code of §1 is named by no acceptance criterion.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(E, registry_code, holds(error_registry.exercised_by_ac(E))).
evidence := static("traceability check of each code against the AC citations of errors.md section 2 rule 5").
```

#### AC-PXL-1420.6 — A session colour is stored in the mode it is given, and no session command returns a mode mismatch

- **Criterion:** No session colour command returns `err:draw.color_mode_mismatch`; a session colour of mode RGBA, Gray or Indexed is stored in that mode unless it is an `Indexed` colour with no sprite, which returns `err:color.sprite_required` (§1.3, `colour.md` §6, ADR-1643 item 2). Fails when a session colour command returns `err:draw.color_mode_mismatch`, or refuses a colour the table of `colour.md` §6 admits.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_colour_set_case,
        holds(not_err(cmd:color.set_foreground(colour(K), sprite(K), state(K)), "draw.color_mode_mismatch")
              and not_err(cmd:color.set_background(colour(K), sprite(K), state(K)), "draw.color_mode_mismatch")
              and (colour.storable(state(K), colour(K), sprite(K))
                   => result.is_ok(cmd:color.set_foreground(colour(K), sprite(K), state(K)))))).
evidence := sampled(gen.ColourSetCase, 1000).
```

### REQ-PXL-1421 — Error return rules

- **Statement:** A code is returned only in the case its meaning gives; a command with several invalid payload checks returns the code of the first failing check in the stated order; a failing session command changes no state; `qry:draw.preview` never returns `err:draw.layer_locked`.
- **Priority:** must

#### AC-PXL-1421.1 — A code is returned only for its meaning

- **Criterion:** For every command, each error code it returns is returned only in a case its meaning in §1 describes (§2 rule 1). Fails when a command returns a code in a case its meaning does not describe.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, registry_code,
        holds(array.all(returned_by(E), C => decision_table.has_row_returning(C, E))
              and array.all(commands_with_row_returning(E), C => array.any(returned_by(E), R => R == C)))).
evidence := static("traceability check of each code of the registry against the err: outcomes of the decision tables of the commands named in its Returned by column (ADR-1643 item 3: the condition of a code is the When of its row, the first matching row decides)").
```

#### AC-PXL-1421.2 — The first failing check decides the code

- **Criterion:** For every command whose payload breaks two or more checks of its validation order (the rows of its decision table, in the order of §2 rule 1; for `cmd:draw.stroke` the table of §2 rule 1), the command returns the code of the first failing check in that order. For `cmd:draw.stroke` every pair of the orders 2 to 5 that one payload can break together is checked: no points with a settings fault, too many points with a point fault, too many points with a settings fault, and a point fault with a settings fault. Fails when the returned code belongs to a later check, or to no check.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
               P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
               Bad is fx.with_sample(P, 0, fx.sample_phase(array.at(points(P), 0), Cancel())),
               fx.refused(fx.stroke(F, fx.with_rotation(Bad, 4.0))) == "draw.invalid_point")))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
             P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), [(1, 1), (2, 2)]),
             Many is fx.with_points(P, fx.mouse_points(fx.cells_n(65537))),
             fx.refused(fx.stroke(F, fx.with_rotation(fx.with_points(P, []), 4.0))) == "draw.stroke_empty"
             and fx.refused(fx.stroke(F, fx.with_sample(Many, 0, fx.sample_phase(array.at(points(Many), 0), Cancel())))) == "draw.too_many_points"
             and fx.refused(fx.stroke(F, fx.with_rotation(Many, 4.0))) == "draw.too_many_points"
             and fx.refused(fx.stroke(F, fx.with_rotation(P, 4.0))) == "draw.invalid_settings")).
evidence := [sampled(1000), concrete].
```

#### AC-PXL-1421.3 — A failing session command leaves the state unchanged

- **Criterion:** A `color.*` or `tool.*` command that fails returns its error and leaves the document state and the session state unchanged, and a session command that succeeds leaves the document state unchanged. Fails when a failing session command changes the document state or the session state, or a succeeding one changes the document state.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("session", "a document with sprite S and no previous tool")].
do := [cmd:color.set_foreground(indexed_colour(300), sprite("S")), cmd:tool.restore(), cmd:tool.select("Pencil", false)].
expect := [result(1) == Err("color.index_out_of_range"), result(2) == Err("tool.no_previous"), at(1, document) == at(0, document), at(1, session) == at(0, session), at(2, document) == at(0, document), at(2, session) == at(0, session), at(3, document) == at(0, document)].
```

```noema fixture.locked_sprite
def fixture.locked_sprite :: sprite_size -> color_mode -> fixture_sprite.
fixture.locked_sprite(Size, Mode) :=
    F0 is fixture.sprite(Size, Mode),
    S is fx.next(cmd:layer.set_properties(document(F0), sprite(F0), layer(F0),
                 LayerPatch(None(), None(), Some(true), None(), None(), None(), None(), None(), None(), None(), None(), None()), state(F0))),
    FixtureSprite(S, document(F0), sprite(F0), frame(F0), layer(F0), layers(F0)).
```

#### AC-PXL-1421.4 — draw.preview never returns layer_locked

- **Criterion:** For every stroke input on any layer, locked or not, `qry:draw.preview` does not return `err:draw.layer_locked`. Fails when some call of `qry:draw.preview` returns `err:draw.layer_locked`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.locked_sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              fx.preview(F, P) \== Err("draw.layer_locked"))))
    & all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              fx.preview(F, P) \== Err("draw.layer_locked")))).
evidence := [universal, universal].
```

## 5. Testing requirements

### TEST-PXL-1427 — Verification of AC-PXL-1420.1 to AC-PXL-1420.6

- **Verifies:** AC-PXL-1420.1, AC-PXL-1420.2, AC-PXL-1420.3, AC-PXL-1420.4, AC-PXL-1420.5, AC-PXL-1420.6
- **Method:** static checks of the registry and of the `Errors` fields by the traceability check; one unit comparison of the two code sets.

### TEST-PXL-1428 — Verification of AC-PXL-1421.1 to AC-PXL-1421.4

- **Verifies:** AC-PXL-1421.1, AC-PXL-1421.2, AC-PXL-1421.3, AC-PXL-1421.4
- **Method:** property test over payloads that break several checks and over stroke inputs on locked layers; integration test of two failing session commands.
