# Product requirements: synthesis and pixel rendering

Owner: PRD. Source: `requirements/source-brief.md` sections 6 and 7 (and the pixel-stability obligation of section 10). See `product.md` for the section map.

### REQ-PRD-016 — Composable synthesis language and execution kernel

- **Statement:** The product provides a general-purpose composable asset synthesis language and execution kernel whose grammar, type system, semantics, evaluation model, dependency graph, validation, termination controls, resource limits and error reporting are specified, so that every generator either evaluates to a typed result or fails with a located typed error.
- **Priority:** must
- **Realised by:** REQ-SYN-001, REQ-SYN-003, REQ-SYN-005, REQ-SYN-010, REQ-SYN-014, REQ-SYN-015, REQ-SYN-016, REQ-SYN-031

#### AC-PRD-016.1 — Limits and termination hold at their stated bounds

- **Criterion:** A program that exceeds each resource limit by one unit returns the limit's typed error, a program at exactly the limit evaluates, and every accepted program terminates under the fuel formulas of REQ-SYN-014.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [program_exceeding_each_resource_limit_by_one_unit, program_at_exactly_each_limit, every_accepted_program].
reference := ["REQ-SYN-014"].
expect := [over_limit_result_is_typed_limit_error == true, program_at_limit_evaluates == true, every_accepted_program_terminates_under_req_syn_014_fuel_formulas == true].
```

### REQ-PRD-017 — Reusable operation catalogue

- **Statement:** The synthesis catalogue provides reusable operations for shape construction, branching, extrusion, tapering, segmentation, subdivision, articulation, mirroring, symmetry, scattering, repetition, noise, displacement, pattern generation, constraint application, attachment, deformation, material assignment, rasterization, conditional generation and semantic composition, and each operation is independently testable.
- **Priority:** must
- **Realised by:** REQ-SYN-029, REQ-SYN-030, REQ-SYN-028

#### AC-PRD-017.1 — Every operation family has a golden-output test

- **Criterion:** Each operation family named in brief section 6 appears in the catalogue, and each catalogue operation has at least one golden-output snapshot that matches its stored expected output exactly.
- **Verification:** snapshot
- **Class:** exact

```test
kind := snapshot.
given := [operation_families_named_in_brief_section_6, catalogue].
golden := [stored_expected_output_of_each_catalogue_operation].
tolerance := exact.
expect := [each_operation_family_appears_in_catalogue == true, each_catalogue_operation_snapshot_matches_stored_output == true].
```

### REQ-PRD-018 — Deterministic, serialisable, versioned generators

- **Statement:** Generators are deterministic, serializable, composable, inspectable and versioned. A generator instance with the same graph hash, generator version, seed and parameters produces the same output on every supported platform.
- **Priority:** must
- **Realised by:** REQ-SYN-006, REQ-SYN-020, REQ-SYN-032, REQ-SYN-033

#### AC-PRD-018.1 — Same inputs give the same output on native and wasm32

- **Criterion:** For each generator fixture, the output on native and on wasm32 is bit-identical for the same graph hash, generator version, seed and parameters, and the serialized graph re-parses to the same graph hash.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [each_generator_fixture].
do := [run_on_native, run_on_wasm32, serialize_graph_and_reparse].
expect := [output_wasm32 == output_native, reparsed_graph_hash == graph_hash, graph_hash_generator_version_seed_and_parameters_same == true].
```

### REQ-PRD-019 — Families of related assets with controlled variation

- **Statement:** The product generates families of related assets with controlled variation and shared artistic characteristics, and each family's members share the family's art-direction values.
- **Priority:** must
- **Realised by:** REQ-SYN-025, REQ-SYN-026, REQ-SYN-027

#### AC-PRD-019.1 — Members are valid and share the family's art direction

- **Criterion:** For a variation set of N members, every member validates, every member's shared art-direction fields equal the set's values, and each member's configuration is independent of N (REQ-SYN-026).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, variation_member_case,
        holds(syn.validates(syn.member_configuration(M)))
        & holds(syn.shared_art_direction_fields(syn.member_configuration(M)) == syn.shared_art_direction_fields(syn.set_values(M))))
    & all(Q, member_count_pair_case,
        holds(index(Q) < count_a(Q) and index(Q) < count_b(Q))
        => holds(syn.member_configuration(set(Q), index(Q), count_a(Q)) == syn.member_configuration(set(Q), index(Q), count_b(Q)))).
evidence := [universal, universal].
```

### REQ-PRD-020 — Incremental regeneration of affected components only

- **Statement:** When an input changes, only the components that depend on that input are regenerated, and unrelated components keep their existing results.
- **Priority:** must
- **Realised by:** REQ-SYN-013, REQ-ARCH-093, REQ-PERF-018, REQ-PERF-044, REQ-DOM-008

#### AC-PRD-020.1 — Recomputed set equals the downstream closure

- **Criterion:** After changing one input, the set of recomputed nodes equals exactly the downstream closure of that input in the dependency graph, and the resulting output equals a full regeneration of the same inputs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, single_input_change_case,
        holds(syn.recomputed_nodes(C) == syn.downstream_closure(syn.dependency_graph(C), changed_input(C)))
        & holds(syn.output_after_change(C) == syn.full_regeneration_output(C))).
evidence := universal.
```

### REQ-PRD-021 — Creature generation grammars

- **Statement:** Domain generation grammars exist for humanoid characters, quadrupedal creatures, bipedal creatures, birds, fish, insects, reptiles and fictional anatomies, all built on one body-plan grammar.
- **Priority:** must
- **Realised by:** REQ-GRM-001, REQ-GRM-070, REQ-GRM-072, REQ-GRM-075, REQ-GRM-090, REQ-GRM-091, REQ-GRM-092, REQ-GRM-093, REQ-GRM-110

#### AC-PRD-021.1 — Each creature family yields a valid plan and skeleton

- **Criterion:** For each family template, the worked parameter set produces a plan that validates under the grammar's rules, and the produced skeleton passes the rigging validation of its family's anatomical constraints.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [each_family_template, worked_parameter_set_of_each_template].
do := [produce_plan_under_grammar, produce_skeleton].
expect := [plan_validates_under_grammar_rules == true, skeleton_passes_rigging_validation_of_family_anatomical_constraints == true].
```

### REQ-PRD-022 — Flora, terrain, water, building, prop and effect grammars

- **Statement:** Domain generation grammars exist for trees, bushes, grass, flowers, roots and vines, rocks, terrain formations, water, buildings, environmental props, and particle and atmospheric effects.
- **Priority:** must
- **Realised by:** REQ-GRM-525, REQ-GRM-526, REQ-GRM-529, REQ-GRM-531, REQ-GRM-532, REQ-GRM-534, REQ-GRM-535, REQ-GRM-539, REQ-GRM-545, REQ-GRM-546, REQ-GRM-549, REQ-GRM-550, REQ-GRM-553

#### AC-PRD-022.1 — Each kind's worked fixture passes its output contract

- **Criterion:** For each named kind, the worked parameter set produces output that satisfies the output contract of its grammar requirement, with every count, bound and ordering rule exact.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [each_named_kind, worked_parameter_set_of_each_kind].
reference := ["output_contract_of_each_grammar_requirement"].
tolerance := exact.
expect := [output_satisfies_contract_of_its_grammar_requirement == true, every_count_bound_and_ordering_rule_exact == true].
```

### REQ-PRD-023 — Pixel rendering architecture: projection and pixel grid

- **Statement:** The product renders pixel art with a dedicated architecture, not a low-resolution 3D renderer. Rendering is orthographic 2.5D, aligned to the pixel grid, uses a world-space pixel density set by the art direction, and scales pixel-perfectly at integer zoom.
- **Priority:** must
- **Realised by:** REQ-REN-001, REQ-REN-004, REQ-REN-050, REQ-REN-052, REQ-ART-002, REQ-REN-051

#### AC-PRD-023.1 — Default projection maps axes and integer zoom is exact

- **Criterion:** The default projection maps world +X to raster +x and world +Y to raster −y with no perspective division, and the integer-zoom render at zoom n equals the zoom-1 render with every pixel replicated into an n×n block, for every golden fixture.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [every_golden_fixture].
do := [apply_default_projection, render_at_integer_zoom_n, render_at_zoom_1].
golden := ["zoom_1_render_with_every_pixel_replicated_into_n_by_n_block"].
tolerance := exact.
expect := [world_plus_x_maps_to_raster_plus_x == true, world_plus_y_maps_to_raster_minus_y == true, perspective_division_applied == false, zoom_n_render == replicated_zoom_1_render].
```

### REQ-PRD-024 — Palette, colour, ramps, shading bands and dithering

- **Statement:** The renderer supports palette quantization, indexed colour, RGBA colour, colour ramps, discrete shading bands, and ordered and procedural dithering, with exact integer compositing and fixed tie rules.
- **Priority:** must
- **Realised by:** REQ-RAS-010, REQ-RAS-012, REQ-RAS-020, REQ-RAS-040, REQ-RAS-041, REQ-ART-003, REQ-ART-005, REQ-ART-006, REQ-ART-009, REQ-ART-010

#### AC-PRD-024.1 — Golden palette and dither outputs match exactly

- **Criterion:** The reference palette and ramp fixtures render to golden images that match byte for byte, the Bayer matrices equal the values stated in REQ-RAS-040, and nearest-colour ties resolve to the lowest palette index.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [reference_palette_fixtures, reference_ramp_fixtures].
do := [render_each_fixture, select_nearest_colour_on_ties].
golden := ["golden_image_of_each_fixture", "bayer_matrix_values_stated_by_REQ-RAS-040"].
tolerance := exact.
expect := [rendered_bytes == golden_image_bytes, bayer_matrices == values_stated_by("REQ-RAS-040"), nearest_colour_tie_index == lowest_palette_index].
```

### REQ-PRD-025 — Silhouettes, outlines, surface patterns, depth, transparency and occlusion

- **Statement:** The renderer preserves silhouettes, draws outlines, supports surface patterns and procedural texture synthesis, orders surfaces by depth, supports transparency and resolves occlusion.
- **Priority:** must
- **Realised by:** REQ-ART-012, REQ-ART-016, REQ-ART-017, REQ-ART-028, REQ-REN-021, REQ-REN-042, REQ-REN-043, REQ-REN-046

#### AC-PRD-025.1 — Outline pass never removes coverage

- **Criterion:** For every golden fixture with outlines enabled, the set of covered pixels equals the set covered with outlines disabled, and every pattern value equals the REQ-ART-017 formula evaluated on the fixture inputs.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [every_golden_fixture_with_outlines_enabled].
do := [render_with_outlines, render_without_outlines, evaluate_pattern_values].
golden := ["REQ-ART-017_formula_on_fixture_inputs"].
tolerance := exact.
expect := [covered_pixels_with_outlines == covered_pixels_without_outlines, every_pattern_value == art_017_formula(fixture_inputs)].
```

### REQ-PRD-026 — Lighting, shadows, atmosphere, temporal stability and camera

- **Statement:** The renderer supports a key light with shadows, atmospheric perspective, temporal pixel stability, and camera movement and zoom, without changing discrete band membership except by the stated rules.
- **Priority:** must
- **Realised by:** REQ-REN-030, REQ-REN-031, REQ-REN-034, REQ-ART-008, REQ-ART-013, REQ-REN-045, REQ-ART-019, REQ-UI-514

#### AC-PRD-026.1 — No band flicker along a fixed camera path

- **Criterion:** Over a fixed fixture camera path, no surface changes its shading band between adjacent frames except where the anchoring rule of REQ-ART-019 permits, and the golden frames match exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixed_fixture_camera_path].
do := [render_frames_along_camera_path].
golden := ["golden_frames_of_camera_path"].
tolerance := exact.
expect := [shading_band_change_between_adjacent_frames_only_where_req_art_019_permits == true, rendered_frames == golden_frames].
```

### REQ-PRD-027 — Articulated and deformable geometry keeps pixel-art appearance

- **Statement:** Articulated and deformable geometry is rasterized into pixel art whose cell boundaries and surface anchoring stay stable through movement, so that an animated character keeps its intended pixel appearance.
- **Priority:** must
- **Realised by:** REQ-REN-010, REQ-REN-020, REQ-GRM-041, REQ-ART-019

#### AC-PRD-027.1 — Cell boundaries are stable across sampled poses

- **Criterion:** For a fixed articulated fixture sampled at the poses of its reference clip, the cell boundaries are identical across all sampled poses, and each frame passes the coverage fixtures of REQ-REN-020.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixed_articulated_fixture, poses_of_reference_clip].
do := [sample_fixture_at_each_pose, render_each_frame].
golden := ["coverage_fixtures_of_REQ-REN-020"].
tolerance := exact.
expect := [cell_boundaries_identical_across_all_sampled_poses == true, each_frame_passes_coverage_fixtures == true].
```

### REQ-PRD-028 — Project-level art direction model

- **Statement:** The project holds one art-direction data model that defines the visual language shared by generated and manually authored assets, with a document-level override.
- **Priority:** must
- **Realised by:** REQ-ART-001, REQ-ART-002, REQ-ART-026

#### AC-PRD-028.1 — Resolution returns the override where present

- **Criterion:** For a project with a document-level override, art-direction resolution returns the document's own override whole when one is present and the project value otherwise, with no field merged from one into the other (REQ-ART-001), as checked by the REQ-ART-001 fixtures.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, project_state, all(D, document_of(P),
        (holds(option.is_some(art_direction_override(D)))
         => holds(art.effective_art_direction(P, Some(D)) == option.value(art_direction_override(D))))
        & (holds(option.is_none(art_direction_override(D)))
           => holds(art.effective_art_direction(P, Some(D)) == project_art_direction(P))))).
evidence := universal.
```

### REQ-PRD-029 — Initial visual target without style restriction

- **Statement:** The initial visual target is the textual preset `ArtDirPreset::Initial` of `rendering/art-direction/preset.md`, which states the visual properties that brief section 7 names as measurable values (ADR-0014: no reference images were supplied with the brief). Reference images, when supplied, are subjective-rubric material and never inputs to synthesis. The architecture is not restricted to that style: procedural texture works without exemplar images.
- **Priority:** should
- **Realised by:** REQ-ART-029, REQ-ART-028

#### AC-PRD-029.1 — Preset is valid and a non-preset style renders

- **Criterion:** The initial preset passes every REQ-ART-029 fixture, and a procedural texture rendered with no exemplar image passes the REQ-ART-028 fixtures.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [initial_preset, fixtures_of_req_art_029, procedural_texture_rendered_with_no_exemplar_image, fixtures_of_req_art_028].
do := [run_preset_fixtures, run_procedural_texture_fixtures].
expect := [initial_preset_passes_every_req_art_029_fixture == true, procedural_texture_passes_req_art_028_fixtures == true].
```

#### AC-PRD-029.2 — Each brief section 7 visual property maps to measurable preset fields

- **Criterion:** `rendering/art-direction/preset.md` names, for each of the six visual properties that brief section 7 lists (detailed natural environments, patterned creatures, small characters relative to environmental scale, layered vegetation, muted natural palettes, deliberate dithering), the measurable fields of the preset that express it, and each named field exists in the preset tables with the value stated there. The preset's `dither.kind` is `Bayer4` and its `dither.max_window_density` is `0.5`, and its palette has 50 entries.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["read rendering/art-direction/preset.md", "for each of the six visual properties of brief section 7, check the measurable fields of the preset that express it and check each named field exists in the preset tables with the value stated there"].
expect := [each_of_six_properties_names_measurable_fields == true, each_named_field_exists_with_stated_value == true, dither_kind == "Bayer4", dither_max_window_density == 0.5, palette_entry_count == 50].
```

#### AC-PRD-029.3 — Reference images, when supplied, are judged against the golden scenes

- **Criterion:** When one or more reference images are supplied to a project, a human judge compares the canonical renders of the reference scenes in `rendering/art-direction/reference-scenes.md` with those images on the six properties of AC-PRD-029.2 and records a judgement per property. The judgement changes no value of the preset; the measurable criteria AC-PRD-029.1 and AC-PRD-029.2 remain authoritative.
- **Verification:** human-visual
- **Class:** subjective

```test
kind := human_visual.
procedure := ["when one or more reference images are supplied to a project, a human judge compares the canonical renders of the reference scenes in rendering/art-direction/reference-scenes.md with those images on the six properties of AC-PRD-029.2", "the judge records a judgement per property"].
expect := [judgement_recorded_per_property == true, preset_values_changed_by_judgement == false, measurable_criteria_remain_authoritative == true].
```

### REQ-PRD-030 — Objective constraints, metrics, reference scenes and golden tests

- **Statement:** Visual quality is specified with objective visual constraints, validation metrics, reference scenes and golden-image testing, and measurable constraints are distinguished from subjective judgement.
- **Priority:** must
- **Realised by:** REQ-ART-020, REQ-ART-021, REQ-ART-022, REQ-ART-023, REQ-ART-025, REQ-VER-009, REQ-VER-011

#### AC-PRD-030.1 — Constraint reports hold exact or approximate measures only

- **Criterion:** Every measure in a constraint report declares class exact or approximate with its tolerance, every subjective review item in REQ-ART-025 is paired with at least one measure in the same requirement, and golden comparison is exact per REQ-ART-023.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [constraint_report, every_subjective_review_item_of_req_art_025].
reference := ["REQ-ART-023"].
expect := [every_measure_declares_class_exact_or_approximate_with_tolerance == true, every_subjective_review_item_paired_with_a_measure_in_same_requirement == true, golden_comparison_tolerance == exact].
```
