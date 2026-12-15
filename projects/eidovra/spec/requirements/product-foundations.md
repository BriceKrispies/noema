# Product requirements: foundations

Owner: PRD. Source: `requirements/source-brief.md` sections 1, 2, 3 and 5 (see `product.md` for the section map). Each REQ-PRD states one product obligation and names the area requirements that realise it in its `Realised by` field. Verification of an obligation is performed on those area requirements and their acceptance criteria.

### REQ-PRD-001 — Product scope

- **Statement:** The product combines full classic-editing functional parity, procedural pixel-art synthesis, semantic and anatomical generation, skeletal rigging and inverse kinematics, physically responsive assets, frame-based, skeletal and procedural animation, layered 2.5D environment synthesis, interactive physics experimentation, manual asset editing, engine-independent export, comprehensive MCP integration, and native and browser execution. It is a structured asset synthesis, manipulation, simulation, rendering and compilation environment, and it is not an image generation application.
- **Priority:** must
- **Realised by:** REQ-ARCH-001, REQ-PXL-720, REQ-GEO-001, REQ-RIG-001, REQ-PHY-001, REQ-ANI-001, REQ-ENV-001, REQ-EXP-001, REQ-MCP-001, REQ-PLAT-001, REQ-UI-010

#### AC-PRD-001.1 — Every combined capability is realised

- **Criterion:** Each of the twelve capabilities named in brief section 1 is realised by at least one area requirement listed in the `Realised by` fields of this file set, and the coverage table in `product.md` maps brief sections 1 and 24 to at least one REQ-PRD each.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := [for_each_capability_of(brief_section(1), 12, realised_by_at_least_one_requirement("Realised by")), coverage_table("product.md", [brief_section(1), brief_section(24)], at_least_one("REQ-PRD"))].
expect := [uncovered_capabilities == 0, unmapped_sections == 0].
```

### REQ-PRD-002 — Rust and the named technology stack

- **Statement:** All application logic is Rust, using wgpu with WGSL shaders, egui hosted by eframe, and WebAssembly for the browser. No React, TypeScript, Electron, handwritten JavaScript application logic or separate browser frontend exists. Generated WebAssembly bindings and a minimal bootstrap are the only browser artefacts outside Rust, and they contain no application logic.
- **Priority:** must
- **Realised by:** REQ-PLAT-001, REQ-PLAT-021, REQ-PLAT-022

#### AC-PRD-002.1 — Stack is pinned and no application JavaScript exists

- **Criterion:** The pinned technology baseline names Rust, wgpu, egui, eframe, wasm-bindgen and WGSL, and a static scan of the browser bootstrap directory finds no file that contains application logic other than the generated bindings and the bootstrap (REQ-PLAT-021).
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.any(baseline.pinned_names(), str.same("Rust"))
              and array.any(baseline.pinned_names(), str.same("wgpu"))
              and array.any(baseline.pinned_names(), str.same("egui"))
              and array.any(baseline.pinned_names(), str.same("eframe"))
              and array.any(baseline.pinned_names(), str.same("wasm-bindgen"))
              and array.any(baseline.pinned_names(), str.same("WGSL")))
    & all(B, bootstrap_directory_file,
        holds(bootstrap.contains_application_logic(B)) => holds(bootstrap.is_generated_binding_or_bootstrap(B))).
evidence := [static("pinned technology baseline"), static("static scan of the browser bootstrap directory (REQ-PLAT-021)")].
```

### REQ-PRD-003 — One application for native and browser builds

- **Statement:** Native desktop and browser builds share the same application logic, domain model, rendering architecture and user interface implementation. A document opened in either build yields the same domain results.
- **Priority:** must
- **Realised by:** REQ-PLAT-002, REQ-VER-008, REQ-UI-010, REQ-PLAT-003

#### AC-PRD-003.1 — Native and browser conformance runs agree

- **Criterion:** The conformance suite run on the native target and on the wasm32 target produces identical state hashes, identical document serializations and identical canonical render bytes for every shared fixture.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [every_shared_fixture].
reference := [native_target_run].
tolerance := exact.
expect := [state_hash_wasm32 == state_hash_native, document_serialization_wasm32 == document_serialization_native, canonical_render_bytes_wasm32 == canonical_render_bytes_native].
```

### REQ-PRD-004 — Platform limitations are handled without silent removal

- **Statement:** Every platform or GPU limitation is handled by a stated mechanism: a fallback to the canonical CPU path that changes only speed, a stated degraded mode with a defined behaviour, or a refusal with a typed error. No required functionality is removed silently on any platform.
- **Priority:** must
- **Realised by:** REQ-PLAT-022, REQ-REN-073, REQ-REN-075, REQ-PLAT-024

#### AC-PRD-004.1 — Every capability has a stated outcome per platform

- **Criterion:** For every capability row in the platform capability matrix, the outcome on each supported platform is exactly one of supported, degraded with a named fallback, or refused with a named error code, and the conformance run (REQ-PLAT-024) reports no row with an unnamed outcome.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [every_capability_row_of_platform_capability_matrix, every_supported_platform].
reference := ["platform_capability_matrix", "REQ-PLAT-024"].
expect := [outcome_is_exactly_one_of(supported, degraded_with_named_fallback, refused_with_named_error_code) == true, conformance_run_rows_with_unnamed_outcome == 0].
```

### REQ-PRD-005 — Purely functional transition model

- **Statement:** Every state change is a pure transition from state and a command envelope to either a new state with a list of effects or a typed error. The core is total over its input type and, on error, the input state is unchanged. Dry runs return exactly the state and effects that execution would return and execute nothing.
- **Priority:** must
- **Realised by:** REQ-ARCH-040, REQ-ARCH-044, REQ-ARCH-046, REQ-ARCH-050, REQ-ARCH-047

#### AC-PRD-005.1 — Transition is total and leaves state unchanged on error

- **Criterion:** Fuzzing the transition with arbitrary command envelopes produces only an Ok result or a typed CommandError, never a panic, and for every Err result the input AppState is byte-equal to its pre-call value.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(C, arch.state_envelope_pair,
        holds((\+ arch.panics(app.transition(state(C), envelope(C)))))
        & holds(result.is_ok(app.transition(state(C), envelope(C))) or result.is_command_error(app.transition(state(C), envelope(C))))
        & (holds(result.is_command_error(app.transition(state(C), envelope(C))))
           => holds(codec.canonical_bytes(state(C)) == codec.canonical_bytes(state_before_call(C))))).
evidence := universal.
```

### REQ-PRD-006 — Prohibited constructs are absent from the domain

- **Statement:** The domain architecture prohibits global mutable state, ambient authority, hidden dependencies, interior mutability, mutable references in domain APIs, in-place domain state mutation, implicit randomness, implicit time dependencies, uncontrolled side effects, stateful service objects, business logic in UI handlers or infrastructure adapters, and platform-specific logic in the functional core.
- **Priority:** must
- **Realised by:** REQ-ARCH-003, REQ-ARCH-004, REQ-ARCH-110, REQ-ARCH-111, REQ-PERF-063, REQ-SEC-004

#### AC-PRD-006.1 — Core crates pass the static prohibition checks

- **Criterion:** The lint configuration denies interior mutability, global state and ambient-authority APIs in every core crate, and the architecture check (REQ-ARCH-121) reports zero violations on the stack tip.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(K, core_crate,
        holds(lint.denies_in(K, interior_mutability()) and lint.denies_in(K, global_state()) and lint.denies_in(K, ambient_authority())))
    & holds(arch.violation_count("REQ-ARCH-121") == 0).
evidence := [static("lint configuration of every core crate"), static("architecture check REQ-ARCH-121 on the stack tip")].
```

### REQ-PRD-007 — Explicit seeds, explicit time, explicit stepping

- **Statement:** Randomness comes only from explicit seeds. Time enters the core only as explicit inputs. Simulation advances only by explicit step counts. Generated, rendered and exported results, recorded simulation runs and baked simulations never depend on wall-clock time. The live sandbox of a session depends on the wall clock only through the step count that the core derives from each `Tick` command's `now` (ruling R2.5; `physics/sandbox-control.md` section 1), and its simulated state is otherwise a function of its initial state, its inputs and its step count.
- **Priority:** must
- **Realised by:** REQ-ARCH-100, REQ-ARCH-101, REQ-PHY-055, REQ-ANI-013, REQ-ENV-003, REQ-SYN-018

#### AC-PRD-007.1 — Repeated runs are bit-identical for fixed inputs

- **Criterion:** For a fixed seed, fixed parameters and a fixed step count, repeated runs of generation and simulation on the same target produce bit-identical outputs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixed_seed, fixed_parameters, fixed_step_count].
do := [run_generation_twice_on_same_target, run_simulation_twice_on_same_target].
expect := [generation_outputs_bit_identical == true, simulation_outputs_bit_identical == true].
```

#### AC-PRD-007.2 — Wall-clock input changes no generated, rendered, recorded, baked or exported value

- **Criterion:** Two runs whose `Tick` commands produce the same owed step counts, in the same order, and differ only in the `now` value of those ticks, produce identical generated outputs, rendered bytes, recorded simulation runs, baked simulations and export packages.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [run_a_with_tick_commands, run_b_with_tick_commands_same_owed_step_counts_same_order_differing_only_in_now].
do := [replay(run_a), replay(run_b)].
expect := [generated_outputs_identical == true, rendered_bytes_identical == true, recorded_simulation_runs_identical == true, baked_simulations_identical == true, export_packages_identical == true].
```

#### AC-PRD-007.3 — Live sandbox state depends on time only through the owed step count

- **Criterion:** Two live sandbox runs with an identical initial state and identical owed step count sequences produce equal simulated state, compared on every `SimState` field except `tick_accounted`. `tick_accounted` is the only field that records the host time (`physics/sandbox-control.md` section 1: it is set to `now_us · step_rate` at `sim.play` and advanced by the steps run), so the comparison excludes it by definition.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [live_sandbox_run_a, live_sandbox_run_b, identical_initial_state, identical_owed_step_count_sequence].
do := [run_both_sandbox_runs].
expect := [sim_state_equal_on_every_field_except(["tick_accounted"]) == true].
```

### REQ-PRD-008 — The architecture is enforced, not only described

- **Statement:** The architecture rules are enforced by dependency-graph checks, lints, fixture pairs for each rule and automated checks run on every stack, so that a violation fails a check rather than passing review by inspection alone.
- **Priority:** must
- **Realised by:** REQ-ARCH-002, REQ-ARCH-120, REQ-ARCH-121, REQ-ARCH-122, REQ-VER-001

#### AC-PRD-008.1 — Every rule has a passing and a failing fixture

- **Criterion:** Each architecture rule has a fixture pair in which the violating fixture is rejected with its stated exit code and the conforming fixture is accepted, and the stack tip passes the architecture check with the exit code of REQ-ARCH-122.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(R, architecture_rule,
        holds(arch.violating_fixture_exit_code(R) == arch.stated_exit_code(R))
        & holds(arch.conforming_fixture_accepted(R)))
    & holds(arch.check_exit_code_on_stack_tip() == arch.exit_code_of("REQ-ARCH-122")).
evidence := [exhaustive, static("architecture check on the stack tip")].
```

### REQ-PRD-009 — Everything is explicit, serialisable data

- **Statement:** Assets, generators, geometry, pixels, materials, palettes, rigs, animations, constraints, physical properties, scenes, tools, commands, preferences, layouts, export configurations and art direction are explicit serializable data with one canonical encoding each.
- **Priority:** must
- **Realised by:** REQ-DATA-024, REQ-DATA-023, REQ-DATA-025, REQ-PER-001, REQ-DATA-008

#### AC-PRD-009.1 — Canonical encodings round-trip exactly

- **Criterion:** Every top-level data type named in the data model encodes to canonical JSON and to canonical binary form, decodes back to a value equal to the original, and re-encodes to identical bytes.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [every_top_level_data_type_named_in_data_model].
forward := [encode_canonical_json, encode_canonical_binary].
backward := [decode_each_encoding].
expect := [decoded_value == original_value, re_encoded_bytes == original_bytes].
```

### REQ-PRD-010 — An asset is a semantic object, not a picture

- **Statement:** An asset is a structured semantic object from which visual, physical, animated and runtime representations are derived. No asset is stored as a PNG as its source of truth.
- **Priority:** must
- **Realised by:** REQ-DATA-011, REQ-DATA-008, REQ-DOM-010, REQ-DOM-002

#### AC-PRD-010.1 — Derived representations come from stored fields only

- **Criterion:** For each example asset in the data model, its rendered, rigged, simulated and exported representations are computed from its stored semantic fields, and the stored document contains no raster payload that is the source of any of them.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [every_example_asset_in_data_model].
do := [compute_render_rig_simulation_export_from_stored_semantic_fields, inspect_stored_document].
expect := [each_representation_computed_from_semantic_fields == true, stored_raster_payload_that_sources_a_representation == 0].
```

### REQ-PRD-011 — Seven content categories with defined lifecycle

- **Statement:** The product distinguishes authored source data, procedurally generated data, manual modifications, derived representations, simulation state, rendered outputs and compiled exports. Each category has a defined owner layer, identity kind, dependencies, versioning rule, invalidation rule and persistence rule.
- **Priority:** must
- **Realised by:** REQ-DOM-001, REQ-DOM-002, REQ-DOM-004, REQ-DOM-008, REQ-PER-001, REQ-ARCH-010, REQ-ARCH-014

#### AC-PRD-011.1 — Each category has its state layer, one identity kind, one invalidation rule and one persistence rule

- **Criterion:** The category table in `domain/lifecycle.md` section 1 has a row for each of the seven categories C1 to C7 (simulation state, C5, has two rows: live and recorded run). Every row names one identity kind, one invalidation rule and one persistence rule in its `Identity`, `Invalidated when` and `Persisted` columns. Each row's `Layer` column names the state layer or layers that `architecture/contracts.md` section 3 assigns to that category (simulation state: `session` for the live row and `derived` for the recorded row). The `Persisted` column of each row agrees with the persistence column of the layer table in contracts section 3.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["read the category table of domain/lifecycle.md section 1", "compare each row's Layer column with architecture/contracts.md section 3 and each Persisted column with the persistence column of that layer table"].
expect := [rows_for_categories_C1_to_C7 == true, category_C5_has_two_rows == true, identity_invalidation_persistence_columns_named_per_row == true, layer_column_matches_contracts_section_3 == true, simulation_state_layers == ["session", "derived"], persisted_column_agrees_with_contracts == true].
```

#### AC-PRD-011.2 — Each category states its dependencies and versioning rule

- **Criterion:** Every row of the category table in `domain/lifecycle.md` section 1 has a non-empty `Depends on` column and a non-empty `Versioning` column, and each `Versioning` entry names the schema, generator, renderer, simulator or exporter version that the category records with its data (in its object header or in its request or input hash).
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["read every row of the category table of domain/lifecycle.md section 1", "read each Versioning entry against the object header or request or input hash that records it"].
expect := [depends_on_column_non_empty_each_row == true, versioning_column_non_empty_each_row == true, versioning_names_recorded_version_each_row == true].
```

### REQ-PRD-012 — Every abstraction has a justified responsibility

- **Statement:** Each abstraction in the product has a concrete responsibility and a stated reason to exist, and no content kind requires a separate asset architecture.
- **Priority:** should
- **Realised by:** REQ-DOM-010, REQ-ARCH-001

#### AC-PRD-012.1 — Every content kind uses the single document model

- **Criterion:** The data model defines one Document type holding every content kind, and each content kind named in the domain specification (creature, sprite, tree, forest scene) has a valid example expressed in that one type.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["check that the data model defines one Document type holding every content kind", "check for each of creature, sprite, tree and forest scene a valid example expressed in that one type"].
expect := [document_type_count == 1, document_holds_every_content_kind == true, valid_example_for_creature == true, valid_example_for_sprite == true, valid_example_for_tree == true, valid_example_for_forest_scene == true].
```

### REQ-PRD-013 — Canonical asset model: identity, structure, geometry and pixels

- **Statement:** The asset representation supports stable identities, semantic components, hierarchical relationships, local and global coordinate systems, transformations, planar and volumetric geometry, pixel surfaces, and materials with procedural patterns, with precise types and validation rules for each.
- **Priority:** must
- **Realised by:** REQ-DATA-001, REQ-DATA-004, REQ-DATA-011, REQ-DATA-015, REQ-DATA-012, REQ-GEO-002, REQ-GEO-030, REQ-GEO-010, REQ-RAS-090, REQ-ART-018

#### AC-PRD-013.1 — Every listed concept has a validated fixture

- **Criterion:** An asset fixture containing one instance of each listed concept validates with no issue, and each mutation of a single field that breaks its stated rule is rejected with the error code its owner requirement names.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(data.validate(accepted_asset_fixture_with_one_instance_per_concept()) == Ok())
    & all(M, single_field_mutation_breaking_rule,
        holds(data.validate(apply_mutation(M)) == Err(owner_error_code(M)))).
evidence := [concrete, exhaustive].
```

### REQ-PRD-014 — Canonical asset model: articulation, physics, animation and render representation

- **Statement:** The asset representation supports skeletons, joints, skinning weights, attachment sockets, collision geometry, physical constraints, animation channels, simulation parameters, rendering layers, occlusion and depth, and it does so in the same asset architecture as every other content kind.
- **Priority:** must
- **Realised by:** REQ-RIG-001, REQ-RIG-003, REQ-RIG-005, REQ-RIG-031, REQ-PHY-006, REQ-PHY-013, REQ-ANI-003, REQ-REN-019, REQ-REN-002

#### AC-PRD-014.1 — Each representation validates its accept and reject fixtures

- **Criterion:** A skeleton, socket, joint limit, skin influence list, collider, constraint, animation channel and render layer each pass their owner's validation for the accepted fixture and are rejected with the owner's stated code for the rejected fixture.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, owner_element_kind,
        holds(owner.validate(accepted_fixture(K)) == Ok())
        & holds(owner.validate(rejected_fixture(K)) == Err(owner_stated_code(K)))).
evidence := exhaustive.
```

### REQ-PRD-015 — References stay valid through every lifecycle operation

- **Statement:** Every reference between entities is an id, and it remains valid through editing, regeneration, duplication, deletion, import, export and document revision. A reference whose target is deleted follows its declared policy (cascade, nullify or reject), and a dangling reference is a validation error.
- **Priority:** must
- **Realised by:** REQ-DATA-020, REQ-DATA-021, REQ-DATA-022, REQ-DOM-003, REQ-PER-099, REQ-EXP-037

#### AC-PRD-015.1 — No operation leaves a dangling reference

- **Criterion:** Over generated sequences of edit, regenerate, duplicate, delete, import, export and revert operations, validation after each step reports zero dangling references, and each deletion of a referenced target produces exactly the outcome its reference field's declared policy states.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, operation_sequence,
        holds(array.all(data.states_after_each_step(S), data.has_no_dangling_reference)))
    & all(D, deletion_of_referenced_target,
        holds(data.deletion_outcome(D) == data.declared_policy_outcome(D))).
evidence := [universal, universal].
```
