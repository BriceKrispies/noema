# Requirements: propagation, preset, commands and surfaces

### REQ-ART-026 — Change propagation

- **Statement:** A change to the effective art direction invalidates exactly the derived data that depend on it, and never changes authored data or golden files.
- **Priority:** must

#### AC-ART-026.1 — Hash identity

- **Criterion:** `art_direction_hash` is the BLAKE3 digest of the canonical encoding of the effective `ArtDirection` with the schema version prefix. Two values have equal hashes if and only if their canonical encodings are equal. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, art_direction, holds(art_direction_hash(D) == blake3_digest(artdir.canonical_bytes(D))))
    & all(P, pair(art_direction, art_direction), holds((art_direction_hash(first(P)) == art_direction_hash(second(P))) == (artdir.canonical_bytes(first(P)) == artdir.canonical_bytes(second(P))))).
evidence := [universal, universal].
```

#### AC-ART-026.2 — Render requests carry the hash

- **Criterion:** Every `RenderRequest` that uses art direction includes `art_direction_hash`, and a cached render is served only when the hash of the request equals the hash of the cached entry. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [render_request_using_art_direction(), cached_render_entry(cached_hash)].
do := [build_render_request(), lookup_cached_render(render_request)].
expect := [request_carries_art_direction_hash == true, served_from_cache == false or request_hash == cached_hash].
```

#### AC-ART-026.3 — Goldens and overrides are not rewritten

- **Criterion:** An art direction command other than `cmd:artdir.golden_regenerate` changes no golden file and no override layer pixel data. A diff of the project state and the golden directory after the command contains only the `ArtDirection` value, the derived store entries keyed by the old hash, the stored report of `check_render` and the revision metadata. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_state, golden_directory, override_layers].
do := [each_art_direction_command_except("cmd:artdir.golden_regenerate")].
expect := [golden_files_changed == 0, override_layer_pixels_changed == 0, state_diff_kinds == ["ArtDirection", "derived_store_entries_keyed_by_old_hash", "check_render_report", "revision_metadata"]].
```

#### AC-ART-026.4 — Surface-anchored content survives scale changes

- **Criterion:** Changing `pixels_per_metre` changes the placement of surface-anchored override layers on the output raster but not their stored content. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [surface_anchored_override_layer, project_state].
do := [change("pixels_per_metre")].
expect := [placement_changed == true, bytes_equal(layer_content_before, layer_content_after)].
```

### REQ-ART-029 — Initial preset

- **Statement:** `ArtDirPreset::Initial` is exactly the preset of `preset.md`, and it is valid.
- **Priority:** must

#### AC-ART-029.1 — Preset is valid

- **Criterion:** `ArtDirection::preset(ArtDirPreset::Initial)` passes `validate_art_direction` with no error and with every family mapped. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(art_direction.validate(art_direction.initial) == Ok())
    & all(F, material_family, holds(map.has(family_ramps(art_direction.initial), F))).
evidence := [concrete, exhaustive].
```

#### AC-ART-029.2 — Palette and ramps

- **Criterion:** The preset palette has 50 entries, equal to the table of `preset.md` in index order, and ramp `r` has steps `5r .. 5r + 4`, equal to the table. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(palette.len(palette(art_direction.initial)) == 50)
    & holds(palette(art_direction.initial) == art_preset.palette)
    & all(R, u8, holds(R =< 9) => holds(artdir.ramp_steps_at(art_direction.initial, R) == art_preset.ramp_steps(R))).
evidence := [concrete, concrete, exhaustive].
```

#### AC-ART-029.3 — Scalar values

- **Criterion:** Every scalar field of the preset equals the value in the scalar table of `preset.md`, including the encoded thresholds in Q16 `[41039, 52278, 61007]`, the transition width `5243` in Q16, and the atmosphere distances `1536` and `23040` in 1/256 metre (`preset.md`, ADR-0426). Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(schema_version(art_direction.initial) == 1
    and pixels_per_metre(art_direction.initial) == 16.0
    and projection(art_direction.initial) == ProjectionPresetKey("dimetric-2-1")
    and ambient(shading(art_direction.initial)) == 0.25
    and thresholds(shading(art_direction.initial)) == [41039, 52278, 61007]
    and band_steps(shading(art_direction.initial)) == [0, 2, 3, 4]
    and to_light(light(art_direction.initial)) == Vec3(-0.5773502691896258, 0.5773502691896258, 0.5773502691896258)
    and cast_shadow_zeroes_diffuse(light(art_direction.initial)) == true
    and kind(dither(art_direction.initial)) == Bayer4()
    and transition_width(dither(art_direction.initial)) == 5243
    and allowed_families(dither(art_direction.initial)) == [Foliage(), Wood(), Earth(), Stone(), Fur(), Skin(), Fabric(), Scale()]
    and max_window_density(dither(art_direction.initial)) == 0.5
    and anchor(dither(art_direction.initial)) == SurfaceMetric()
    and mode(outline(art_direction.initial)) == Selective()
    and interior(outline(art_direction.initial)) == true
    and interior_depth_threshold_m(outline(art_direction.initial)) == 0.25
    and colour(outline(art_direction.initial)) == RampStep(0)
    and excluded_families(outline(art_direction.initial)) == [Glow()]
    and near_m(atmosphere(art_direction.initial)) == 6.0
    and artdir.q8_metres(near_m(atmosphere(art_direction.initial))) == 1536
    and far_m(atmosphere(art_direction.initial)) == 90.0
    and artdir.q8_metres(far_m(atmosphere(art_direction.initial))) == 23040
    and levels(atmosphere(art_direction.initial)) == 3
    and haze_ramp(atmosphere(art_direction.initial)) == RampId("haze-sky")
    and per_m2_base(detail(art_direction.initial)) == 6.0
    and falloff_m(detail(art_direction.initial)) == 40.0
    and min_feature_px(detail(art_direction.initial)) == 2
    and reference_height_m(scale(art_direction.initial)) == 1.6
    and min_environment_ratio(scale(art_direction.initial)) == 8.0
    and max_colours_per_asset(constraints(art_direction.initial)) == 32
    and min_feature_area_px(constraints(art_direction.initial)) == 3
    and max_small_feature_fraction(constraints(art_direction.initial)) == 0.0
    and max_orphan_fraction(constraints(art_direction.initial)) == 0.002
    and min_outline_continuity(constraints(art_direction.initial)) == 0.98
    and max_banding_fraction(constraints(art_direction.initial)) == 0.005
    and max_global_dither_fraction(constraints(art_direction.initial)) == 0.25
    and min_readability_half(constraints(art_direction.initial)) == 0.80
    and min_readability_quarter(constraints(art_direction.initial)) == 0.60
    and min_character_px(constraints(art_direction.initial)) == 16
    and min_pattern_period_px(constraints(art_direction.initial)) == 2.0).
evidence := concrete.
```

### REQ-ART-030 — Command atomicity, dry run and undo

- **Statement:** Every art direction and material command is validated before it changes state, is atomic, can be dry-run, and is undone through the revision history, except `cmd:artdir.golden_regenerate` and `cmd:artdir.check_render`. These two are the only exceptions, and both are stated in AC-ART-030.4.
- **Priority:** must

#### AC-ART-030.1 — Refusal leaves state unchanged

- **Criterion:** When a command returns an error, the returned state is the input state, byte-identical in canonical encoding. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pair(app_state, art_command), holds(is_error(artdir.execute(first(P), second(P))) => (artdir.canonical_bytes(state(artdir.execute(first(P), second(P)))) == artdir.canonical_bytes(first(P))))).
evidence := universal.
```

#### AC-ART-030.2 — Dry run

- **Criterion:** With `ExecutionMode::DryRun` the command returns the same state and the same effects as `Execute`, with each effect replaced by its description. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, pair(app_state, art_command), holds(state(artdir.dry_run(first(P), second(P))) == state(artdir.execute(first(P), second(P))) and effects(artdir.dry_run(first(P), second(P))) == array.map(effect.describe, effects(artdir.execute(first(P), second(P)))))).
evidence := universal.
```

#### AC-ART-030.3 — Undo restores the previous value

- **Criterion:** After an undoable command and its undo through the revision cursor, the project art direction and material libraries are byte-identical to their values before the command. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_art_direction, material_libraries, revision_cursor].
do := [undoable_art_direction_or_material_command(), undo_through_revision_cursor()].
expect := [bytes_equal(art_direction_after_undo, art_direction_before_command), bytes_equal(material_libraries_after_undo, material_libraries_before_command)].
```

#### AC-ART-030.4 — Golden regeneration and render check are the explicit exceptions

- **Criterion:** `cmd:artdir.golden_regenerate` is not undone by the revision cursor. Its effect on the golden file and manifest is permanent, every previous digest remains in the golden's `history`, and a later regeneration with the earlier image is a new revision. `cmd:artdir.check_render` is also not undone, because it writes derived data only. No other art direction or material command is exempt. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [golden_manifest_entry, golden_file, golden_revision_history, stored_render_request, stored_render_buffer_of_earlier_image].
do := [cmd:artdir.golden_regenerate(new_image), undo_through_revision_cursor(), cmd:artdir.golden_regenerate(earlier_image), cmd:artdir.check_render(render_hash), undo_through_revision_cursor()].
expect := [golden_file_after_undo == golden_file_regenerated, previous_digests_in_history == true, earlier_image_regenerated_as_new_revision == true, check_render_undone == false, undo_exempt_commands == ["cmd:artdir.golden_regenerate", "cmd:artdir.check_render"]].
```

### REQ-ART-031 — Command surfaces

- **Statement:** Every art direction and material command and query is reachable through MCP and the CLI, and its surfaces are stated.
- **Priority:** must

#### AC-ART-031.1 — Generated MCP tools

- **Criterion:** After registry generation every `cmd:artdir.*`, `cmd:material.*`, `qry:artdir.*` and `qry:material.*` in the command files has an MCP tool whose input schema is generated from its payload fields. Exact.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [command_files(["commands-artdir.md", "commands-material.md"]), generated_registry()].
do := [generate_registry(), list_mcp_tools()].
expect := [covered_prefixes == ["cmd:artdir.", "cmd:material.", "qry:artdir.", "qry:material."], every_command_and_query_has_mcp_tool == true, input_schema_generated_from_payload == true].
```

#### AC-ART-031.2 — Surfaces stated

- **Criterion:** Every command definition in `commands-artdir.md` and `commands-material.md` has a `Surfaces` field naming an MCP tool and a CLI form, and a graphical control or the statement `UI: none` with a reason. Exact.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, artdir.command_definition, holds(mcp_tool(surfaces(C)) \== "" and cli_form(surfaces(C)) \== "" and (is_graphical_control(ui(surfaces(C))) or has_ui_none_reason(ui(surfaces(C)))))).
evidence := static("Surfaces fields of commands-artdir.md and commands-material.md").
```
