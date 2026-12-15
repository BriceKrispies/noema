# Product requirements: pixel editor parity and non-destructive editing

Owner: PRD. Source: `requirements/source-brief.md` sections 8 and 9. See `product.md` for the section map.

### REQ-PRD-031 — Versioned parity baseline and traceability matrix

- **Statement:** The pixel editor feature-parity baseline is versioned, every option of the baseline is mapped to a requirement or refused with a stated reason, and the traceability matrix is exhaustive and free of unmapped rows.
- **Priority:** must
- **Realised by:** REQ-ASE-720, REQ-ASE-680, REQ-AUTO-006

#### AC-PRD-031.1 — Matrix has no unmapped row

- **Criterion:** Every option in the pixel editor option table of the parity specification is listed in the matrix with either the identifier of an area requirement or a stated refusal reason, and the matrix contains zero rows with neither.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["compare every option row of the pixel editor option table of the parity specification with the rows of the parity matrix", "check that each option row of the matrix carries an area requirement identifier or a stated refusal reason"].
expect := [every_option_listed == true, rows_with_neither_requirement_nor_refusal == 0].
```

### REQ-PRD-032 — Drawing, painting, erasing, brushes and pressure input

- **Statement:** The product provides drawing and painting tools, pixel-perfect drawing, erasers, built-in and custom brushes, and pressure-sensitive input, each with its specified pixel result.
- **Priority:** must
- **Realised by:** REQ-ASE-002, REQ-ASE-005, REQ-ASE-020, REQ-ASE-023, REQ-RAS-051, REQ-PLAT-005, REQ-PLAT-033

#### AC-PRD-032.1 — Stroke and brush fixtures produce their stated pixels

- **Criterion:** The pixel-perfect stroke filter output on each fixture equals the REQ-RAS-051 expected output exactly, and each brush and eraser fixture renders the golden image stated by its requirement.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("pixel_perfect_stroke"), fixture("brush_fixtures"), fixture("eraser_fixtures")].
do := [apply(stroke_filter, fixture("pixel_perfect_stroke")), render(brush_or_eraser)].
golden := ["REQ-RAS-051", "golden_image_stated_by_each_brush_and_eraser_requirement"].
tolerance := exact.
expect := [stroke_output == expected_output("REQ-RAS-051"), each_rendered_image == golden_image_stated_by_requirement].
```

### REQ-PRD-033 — Lines, shapes, fills, gradients, shading and symmetry

- **Statement:** The product provides lines, geometric shapes, fill tools, gradients, shading tools and symmetry tools, each producing the exact pixels its specification states.
- **Priority:** must
- **Realised by:** REQ-RAS-050, REQ-RAS-052, REQ-RAS-053, REQ-RAS-055, REQ-ASE-008, REQ-ASE-010, REQ-ASE-011, REQ-ASE-014, REQ-ASE-018, REQ-ASE-028

#### AC-PRD-033.1 — Shape and fill fixtures match their golden images

- **Criterion:** Each line, rectangle, ellipse, fill and gradient fixture renders the golden image that its requirement states, and the symmetry fixture equals the mirrored golden image pixel for pixel.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("line"), fixture("rectangle"), fixture("ellipse"), fixture("fill"), fixture("gradient"), fixture("symmetry")].
do := [render(each_fixture)].
golden := ["golden_image_stated_by_each_requirement", "mirrored_golden_image_of_symmetry_fixture"].
tolerance := exact.
expect := [each_rendered_image == golden_image, symmetry_pixels == mirrored_golden_image_pixels].
```

### REQ-PRD-034 — Selection, masks, clipboard, transforms and RotSprite

- **Statement:** The product provides selection tools, a magic wand, masks, clipboard operations, pixel transformations, rotation and scaling, and RotSprite-compatible rotation.
- **Priority:** must
- **Realised by:** REQ-ASE-200, REQ-ASE-201, REQ-ASE-220, REQ-ASE-230, REQ-RAS-056, REQ-RAS-057, REQ-RAS-060, REQ-RAS-062

#### AC-PRD-034.1 — Magic wand and RotSprite fixtures match exactly

- **Criterion:** Each magic wand fixture selects exactly the mask stated by REQ-RAS-056, and each RotSprite rotation fixture equals its stated pixel output exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("magic_wand_fixtures"), fixture("rotsprite_rotation_fixtures")].
do := [select(magic_wand_fixture), rotate(rotsprite_fixture)].
golden := ["REQ-RAS-056", "stated_pixel_output_of_each_rotsprite_fixture"].
tolerance := exact.
expect := [selected_mask == expected_mask("REQ-RAS-056"), rotated_pixels == stated_pixel_output].
```

### REQ-PRD-035 — Colour replacement, palette editing and indexed-colour operations

- **Statement:** The product provides colour replacement, palette editing and indexed-colour operations, with the Indexed colour rules of pixel editor where pixel editor is the parity baseline.
- **Priority:** must
- **Realised by:** REQ-ASE-035, REQ-ASE-240, REQ-RAS-013, REQ-RAS-021, REQ-RAS-015

#### AC-PRD-035.1 — Indexed conversion and replacement produce stated indices

- **Criterion:** Each colour replacement and indexed conversion fixture yields exactly the palette indices stated by REQ-RAS-021 and REQ-ASE-240, and nearest-colour selection equals the REQ-RAS-013 fixture results.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, colour_replacement_or_conversion_fixture,
        holds(colour.palette_indices(F) == fixture.stated_indices(F)))
    & all(N, nearest_colour_fixture,
        holds(colour.nearest_index(N) == fixture.stated_index(N))).
evidence := [exhaustive, exhaustive].
```

### REQ-PRD-036 — Layer types, groups, blending and reference layers

- **Statement:** The product provides layer types, layer groups, layer blending with the pixel editor blend modes, and reference layers.
- **Priority:** must
- **Realised by:** REQ-ASE-415, REQ-ASE-422, REQ-RAS-030, REQ-RAS-031, REQ-RAS-033, REQ-RAS-034, REQ-RAS-035

#### AC-PRD-036.1 — Each blend mode composites to its stated value

- **Criterion:** Each blend mode named in REQ-RAS-035 composites the fixture layers to the 8-bit result that its formula states, exactly, and the layer-tree fixtures match their expected composition.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("blend_mode_fixture_layers"), fixture("layer_tree_fixtures")].
do := [composite(fixture_layers)].
golden := ["8_bit_result_of_each_blend_mode_formula_in_REQ-RAS-035", "expected_composition_of_each_layer_tree"].
tolerance := exact.
expect := [composited_pixels == golden_8_bit_result, layer_tree_composition == expected_composition].
```

### REQ-PRD-037 — Frames, cels, linked cels, tags, onion skinning and timelines

- **Statement:** The product provides animation frames, cels, linked cels, frame tags, onion skinning and the animation timeline with playback, as specified by the pixel editor-parity requirements.
- **Priority:** must
- **Realised by:** REQ-ASE-440, REQ-ASE-460, REQ-ASE-461, REQ-ASE-465, REQ-ASE-490, REQ-ASE-530, REQ-ASE-544, REQ-ASE-550

#### AC-PRD-037.1 — Linked cels and tags behave as specified

- **Criterion:** After an edit to one link of a linked cel, the pixels of every linked cel are equal, and each tag fixture resolves to exactly the contiguous frame range stated by REQ-ASE-490.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("linked_cel_group"), fixture("tag_fixtures")].
do := [edit(one_link_of_linked_cel), resolve_tag(each_tag_fixture)].
expect := [pixels_of_every_linked_cel_equal == true, tag_frame_range == frame_range_stated_by("REQ-ASE-490")].
```

### REQ-PRD-038 — Tilemaps, tilesets, slices, guides, grids and preview

- **Statement:** The product provides tilemaps, tilesets, slices, guides, grid systems and preview windows as specified.
- **Priority:** must
- **Realised by:** REQ-ASE-500, REQ-ASE-510, REQ-ASE-530, REQ-ASE-560, REQ-ASE-570

#### AC-PRD-038.1 — Tile references and slice keys hold under edits

- **Criterion:** Every tilemap cell resolves to the tile stated by REQ-ASE-560 and REQ-ASE-570 for each fixture, and slice keys follow REQ-ASE-500 under frame duplication exactly.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, tilemap_cell_case,
        holds(tilemap.resolved_tile(C) == fixture.stated_tile(C)))
    & all(G, slice_frame_duplication_fixture,
        holds(slice.keys_after_frame_duplication(G) == fixture.stated_slice_keys(G))).
evidence := [exhaustive, exhaustive].
```

### REQ-PRD-039 — Sprite sheets, import and export formats

- **Statement:** The product generates sprite sheets, imports and exports the pixel editor-compatible formats, and provides PNG import and export, each with exact pixel and metadata results.
- **Priority:** must
- **Realised by:** REQ-ASE-650, REQ-ASE-600, REQ-ASE-620, REQ-ASE-640, REQ-EXP-010, REQ-EXP-023, REQ-RAS-006

#### AC-PRD-039.1 — Format round trips are exact

- **Criterion:** Each pixel editor-format and PNG fixture imports, exports and re-imports with identical pixels, frame durations and layer data, and each generated sheet's metadata equals the pixel editor key set of REQ-EXP-023.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [fixture("pixel-editor_format_files"), fixture("png_files")].
forward := [import(fixture), export(imported_document)].
backward := [reimport(exported_file)].
expect := [reimported_pixels == original_pixels, reimported_frame_durations == original_frame_durations, reimported_layer_data == original_layer_data, generated_sheet_metadata_keys == pixel-editor_key_set("REQ-EXP-023")].
```

### REQ-PRD-040 — Keyboard shortcuts, undo and redo, preferences and multiple documents

- **Statement:** The product provides keyboard shortcuts, undo and redo, preferences, and multiple open documents, with each shortcut chord resolving as specified and each undo step restoring the exact prior state.
- **Priority:** must
- **Realised by:** REQ-ASE-700, REQ-PER-040, REQ-PER-041, REQ-PER-059, REQ-UI-100, REQ-UI-040, REQ-PLAT-012

#### AC-PRD-040.1 — Undo then redo restores the exact state

- **Criterion:** For every authored command class, applying the command, undoing it and redoing it yields a document equal to the state after the first application, and undoing it yields a document equal to the state before the command.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [every_authored_command_class].
do := [apply(command), undo(command), redo(command)].
expect := [document_after_redo == document_after_first_apply, document_after_undo == document_before_command].
```

### REQ-PRD-041 — Procedural and manual editing coexist in one document

- **Statement:** Procedural generation and manual editing coexist in the same document, and manual overrides are composed over generated data by a defined precedence.
- **Priority:** must
- **Realised by:** REQ-EDIT-001, REQ-EDIT-002, REQ-EDIT-004, REQ-DOM-004

#### AC-PRD-041.1 — Override composes over generated output by precedence

- **Criterion:** A document with a generator instance and an override layer produces the composition stated by the REQ-EDIT-005 fixtures, where every overridden entry takes the override value and every other entry takes the generated value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_with_generator_instance_and_override_layer, fixture("REQ-EDIT-005")].
do := [compose(document)].
expect := [every_overridden_entry == override_value, every_other_entry == generated_value, composition == expected_composition("REQ-EDIT-005")].
```

### REQ-PRD-042 — Manual modifications in five spaces

- **Statement:** Manual modifications are supported in pixel space, surface space, bone-local space, object space and world space.
- **Priority:** must
- **Realised by:** REQ-EDIT-002, REQ-EDIT-006, REQ-EDIT-007, REQ-EDIT-008, REQ-EDIT-009, REQ-EDIT-010, REQ-RIG-013

#### AC-PRD-042.1 — An edit in each space re-resolves after regeneration

- **Criterion:** For each of the five spaces, a fixture edit anchored in that space re-resolves to the same anchor identity after a regeneration, as stated by the REQ-EDIT-011 fixtures.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture_edit_anchored_in_each_of_five_spaces, fixture("REQ-EDIT-011")].
do := [regenerate(document)].
expect := [anchor_identity_after_regeneration == anchor_identity_before, for_each_of_five_spaces == true].
```

### REQ-PRD-043 — Manual edits survive regeneration, deformation and art-direction changes

- **Statement:** Manual edits survive procedural regeneration, geometry modification, animation, deformation and art-direction changes, in their own anchored space, or become a conflict.
- **Priority:** must
- **Realised by:** REQ-EDIT-011, REQ-EDIT-017, REQ-EDIT-018, REQ-DOM-003, REQ-DOM-004

#### AC-PRD-043.1 — Survival rule holds across the listed changes

- **Criterion:** A fixture edit whose anchor still exists after a change keeps its value under regeneration, animation, deformation and art-direction changes, and an art-direction change leaves every override payload byte-identical (REQ-EDIT-018).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture_edit_whose_anchor_still_exists].
do := [regenerate, animate, deform, change_art_direction].
expect := [edit_value_kept_under_regeneration_animation_deformation_and_art_direction == true, override_payloads_after_art_direction_change == override_payloads_before_change_byte_identical].
```

### REQ-PRD-044 — Unreconcilable modifications become resolvable conflicts

- **Statement:** When a manual modification cannot be reconciled with regenerated geometry, it is preserved and exposed as a resolvable conflict, and it is never silently discarded.
- **Priority:** must
- **Realised by:** REQ-EDIT-012, REQ-EDIT-013, REQ-EDIT-014, REQ-EDIT-015

#### AC-PRD-044.1 — No payload is dropped without an explicit resolution

- **Criterion:** A fixture whose anchor disappears produces a conflict record, and its override payload remains present in the document until an explicit resolution command is applied, as the REQ-EDIT-014 fixtures state.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture_whose_anchor_disappears, fixture("REQ-EDIT-014")].
do := [remove_anchor_and_regenerate, no_resolution_command].
expect := [conflict_record_produced == true, override_payload_present_until_explicit_resolution == true].
```

### REQ-PRD-045 — Destructive raster editing is explicit and reversible

- **Statement:** Destructive raster editing is available only when the user explicitly requests it, and it is reversible through history.
- **Priority:** must
- **Realised by:** REQ-EDIT-021, REQ-EDIT-022

#### AC-PRD-045.1 — Destructive bake then undo restores the document

- **Criterion:** Applying a destructive raster bake fixture and then undoing it restores a document equal to the pre-bake document, and applying the bake without an explicit flag is refused.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [destructive_raster_bake_fixture].
do := [apply(bake_with_explicit_flag), undo(bake), apply(bake_without_explicit_flag)].
expect := [document_after_undo == document_before_bake, bake_without_explicit_flag_refused == true].
```

### REQ-PRD-046 — Dependency tracking, precedence, conflict detection, bake and reversible transforms

- **Statement:** Dependencies are tracked, override precedence is a total order, conflicts are detected by a fixed rule table, bake operations freeze generated data, and transforms are reversible.
- **Priority:** must
- **Realised by:** REQ-EDIT-016, REQ-EDIT-004, REQ-EDIT-013, REQ-EDIT-019, REQ-EDIT-020

#### AC-PRD-046.1 — Derived dependency sets are exact and bakes preserve output

- **Criterion:** The derived dependency set of each EDIT fixture equals its exact input set, and the output of each bake equals the pre-bake composition on every sampled entry.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, edit_fixture,
        holds(edit.derived_dependency_set(E) == edit.exact_input_set(E)))
    & all(Q, bake_entry_case,
        holds(bake.output_entry(Q) == composition.pre_bake_entry(Q))).
evidence := [exhaustive, universal].
```
