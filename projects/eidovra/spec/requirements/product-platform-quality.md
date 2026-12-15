# Product requirements: persistence, performance, verification, specification process and scenarios

Owner: PRD. Source: `requirements/source-brief.md` sections 4, 17, 18, 19, 20, 21, 22, 23 and 24. See `product.md` for the section map.

### REQ-PRD-100 — Explicit versioned documents and reproducible transformations

- **Statement:** Persistence is designed around explicit versioned documents and reproducible transformations. Every stored revision can be replayed from its own pre-state, and unknown document versions are refused rather than guessed.
- **Priority:** must
- **Realised by:** REQ-PER-001, REQ-PER-094, REQ-PER-095, REQ-PER-096, REQ-PER-097, REQ-DATA-026

#### AC-PRD-100.1 — Every revision replays to its stored hash

- **Criterion:** Every stored revision in the replay fixture set replays from its own pre-state to the stored result hash. A project store whose version is greater than the reader's maximum is refused with `err:store.unsupported_format` under REQ-PER-094. A decoded object whose header major or minor is newer than `CURRENT_SCHEMA` is refused with `err:validate.schema_too_new` under REQ-DATA-026 (`data-model/serialization.md` section 5, gate rules 3 and 4). Both refusals write nothing.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [replay_fixture_set, project_store_with_version_above_reader_maximum, decoded_object_with_header_newer_than_CURRENT_SCHEMA].
do := [replay_each_stored_revision_from_pre_state, open_project_store, decode_object].
expect := [replayed_result_hash == stored_result_hash_for_every_revision, store_open == Err("store.unsupported_format"), object_decode == Err("validate.schema_too_new"), bytes_written_by_each_refusal == 0].
```

### REQ-PRD-101 — Undo, redo, command history, transactions and checkpoints

- **Statement:** The product supports undo and redo, command history, transactions and checkpoints. A transaction is one undo step.
- **Priority:** must
- **Realised by:** REQ-PER-030, REQ-PER-040, REQ-PER-041, REQ-PER-043, REQ-PER-061, REQ-PER-101

#### AC-PRD-101.1 — Undo, redo and checkpoint restore recover exact states

- **Criterion:** For each fixture history, undo and redo restore states equal to the recorded states, restoring a checkpoint yields the revision it names, and a multi-command transaction is undone by one undo step (REQ-PER-101).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [each_fixture_history].
do := [undo_and_redo_each_step, restore_each_checkpoint, undo_each_multi_command_transaction].
expect := [state_after_undo_equals_recorded_state == true, state_after_redo_equals_recorded_state == true, checkpoint_revision_equals_named_revision == true, undo_steps_for_multi_command_transaction == 1].
```

### REQ-PRD-102 — Revision branching, comparison, merge and conflict detection

- **Statement:** The product supports revision branching, revision comparisons, three-way merge and concurrent editing conflict detection, and a merge never resolves a conflict silently.
- **Priority:** must
- **Realised by:** REQ-PER-032, REQ-PER-036, REQ-PER-062, REQ-PER-063, REQ-PER-080, REQ-PER-082

#### AC-PRD-102.1 — Overlapping edits report every conflict

- **Criterion:** For each merge fixture with overlapping edits, every rule violation is reported as a conflict per REQ-PER-082, and the merged output contains no value chosen silently for a conflicting entry.
- **Verification:** property
- **Class:** exact

```formal
statement := all(V, merge_rule_violation_case,
        holds(array.any(merge.conflicts(merge_fixture(V)), conflict.names_entry(entry(V)))))
    & all(M, merge_fixture_with_overlapping_edits,
        holds(merge.silently_chosen_conflicting_value_count(M) == 0)).
evidence := [exhaustive, exhaustive].
```

### REQ-PRD-103 — Recovery after interruption and autosave

- **Statement:** The product recovers after interruption and autosaves. Recovery opens the last committed state and asks before discarding anything, and autosave never moves saved heads.
- **Priority:** must
- **Realised by:** REQ-PER-015, REQ-PER-070, REQ-PER-072, REQ-PER-073

#### AC-PRD-103.1 — Crash injection recovers exactly the last committed batch

- **Criterion:** After crash injection at each point of the write sequence, recovery opens a state equal to the last committed batch and no later batch, and autosave leaves the saved heads unchanged in every fixture.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [crash_injection_points_of_write_sequence, every_fixture].
do := [inject_crash_at_each_point, recover, run_autosave].
expect := [recovered_state == last_committed_batch_state, recovered_state_includes_no_later_batch == true, saved_heads_unchanged_by_autosave == true].
```

### REQ-PRD-104 — Import, export, migration, derived artifacts and deterministic replay

- **Statement:** The product supports import and export, document migration, dependency tracking, content-addressed derived artifacts, isolated agent experimentation and deterministic command replay.
- **Priority:** must
- **Realised by:** REQ-PER-093, REQ-PER-095, REQ-PER-096, REQ-PER-099, REQ-PER-102

#### AC-PRD-104.1 — Migration fixtures reproduce expected objects

- **Criterion:** For each prior schema version fixture, the migration produces the expected current objects exactly, and, for the same fixture, adding, removing or changing a derived artifact changes no head and no content (REQ-PER-093).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, prior_schema_version_fixture,
        holds(migration.migrate(F) == fixture.expected_current_objects(F)
              and persistence.heads(migration.with_derived_artifact_changed(F)) == persistence.heads(migration.migrate(F))
              and persistence.content(migration.with_derived_artifact_changed(F)) == persistence.content(migration.migrate(F)))).
evidence := exhaustive.
```

### REQ-PRD-105 — Storage formats and storage adapters for native and browser

- **Statement:** Document formats, schema evolution, failure recovery, transaction boundaries and storage adapters are specified for native and browser environments, and platform persistence concerns stay out of the domain model.
- **Priority:** must
- **Realised by:** REQ-PER-010, REQ-PER-020, REQ-PER-021, REQ-PER-022, REQ-PER-029, REQ-ARCH-004

#### AC-PRD-105.1 — Directory and pack forms are equivalent

- **Criterion:** A project written in directory form and in pack form opens to equal documents, and browser writes meet the durability level stated by REQ-PER-021.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [project_in_directory_form, project_in_pack_form].
reference := ["document_opened_from_directory_form"].
expect := [document_opened_from_pack_form == document_opened_from_directory_form, browser_write_durability_level == durability_stated("REQ-PER-021")].
```

### REQ-PRD-106 — Performance budgets for interactive and authoring workloads

- **Statement:** The product has measurable budgets for application startup, brush responsiveness, stroke commit, undo and redo, viewport rendering, large sprite documents and large animation timelines.
- **Priority:** must
- **Realised by:** REQ-PERF-010, REQ-PERF-011, REQ-PERF-012, REQ-PERF-013, REQ-PERF-014, REQ-PERF-015, REQ-PERF-016

#### AC-PRD-106.1 — Each budget verdict is absolute on its reference class

- **Criterion:** Each budget above is measured by the harness on its reference class with a matching manifest (REQ-PERF-004), and its verdict is the absolute comparison against the budget stated in its requirement.
- **Verification:** perf-regression
- **Class:** exact

```test
kind := perf_regression.
workload := ["WL-SPR-A", "WL-DAB-SPR", "WL-DAB-LRG", "WL-STK", "WL-UNDO-100", "WL-VIEW", "WL-FOR-M", "WL-FOR-L", "WL-CAN-256", "WL-LRG"].
hardware := ["HW-A", "HW-B", "HW-C-GPU", "REF-ST"].
percentile := 95.
threshold := ["AC-PERF-010.1", "AC-PERF-010.2", "AC-PERF-010.3", "AC-PERF-011.1", "AC-PERF-011.2", "AC-PERF-011.3", "AC-PERF-011.4", "AC-PERF-011.5", "AC-PERF-012.1", "AC-PERF-013.1", "AC-PERF-014.1", "AC-PERF-014.2", "AC-PERF-014.3", "AC-PERF-014.4", "AC-PERF-014.5", "AC-PERF-015.1", "AC-PERF-015.2", "AC-PERF-015.3", "AC-PERF-015.4", "AC-PERF-016.1", "AC-PERF-016.2", "AC-PERF-016.3", "AC-PERF-016.4"].
runs := 3.
expect := [manifest_matches_reference_class_of_each_budget == true, verdict_of_each_budget == absolute_comparison_with_bound("AC-PERF-061.1")].
```

### REQ-PRD-107 — Performance budgets for generation, simulation, scale and delivery

- **Statement:** The product has measurable budgets for generator evaluation, incremental regeneration, physics simulation, large forests, large asset libraries, scene editing, undo history, memory usage, GPU memory usage, browser execution, MCP batch operations and asset compilation.
- **Priority:** must
- **Realised by:** REQ-PERF-017, REQ-PERF-018, REQ-PERF-019, REQ-PERF-020, REQ-PERF-021, REQ-PERF-022, REQ-PERF-023, REQ-PERF-024, REQ-PERF-025, REQ-PERF-026, REQ-PERF-028, REQ-PERF-029

#### AC-PRD-107.1 — Each budget has a measured verdict on its reference class

- **Criterion:** Each budget above has a verdict from the harness on its reference class, computed under REQ-PERF-061, and the run is recorded with its manifest.
- **Verification:** perf-regression
- **Class:** exact

```test
kind := perf_regression.
workload := ["WL-GEN", "WL-GEN-EDIT", "WL-FOR-M", "WL-FOR-L", "WL-PHY-A", "WL-PHY-B", "WL-VIEW", "WL-CAN-VIEW", "WL-LIB", "WL-ASSET-MAX", "WL-STK", "WL-UNDO-100", "WL-UNDO-1000", "WL-SPR-A", "WL-MCP"].
hardware := ["HW-A", "HW-B", "HW-C-GPU", "REF-ST"].
percentile := 95.
threshold := ["AC-PERF-017.1", "AC-PERF-017.2", "AC-PERF-017.3", "AC-PERF-018.2", "AC-PERF-018.3", "AC-PERF-018.4", "AC-PERF-019.1", "AC-PERF-019.2", "AC-PERF-019.3", "AC-PERF-020.1", "AC-PERF-020.2", "AC-PERF-020.3", "AC-PERF-021.1", "AC-PERF-021.2", "AC-PERF-022.1", "AC-PERF-022.2", "AC-PERF-022.3", "AC-PERF-022.4", "AC-PERF-022.5", "AC-PERF-023.1", "AC-PERF-023.2", "AC-PERF-024.1", "AC-PERF-024.2", "AC-PERF-024.3", "AC-PERF-025.1", "AC-PERF-025.2", "AC-PERF-025.3", "AC-PERF-026.1", "AC-PERF-026.3", "AC-PERF-028.1", "AC-PERF-028.2", "AC-PERF-028.3", "AC-PERF-029.1", "AC-PERF-029.2", "AC-PERF-029.3", "AC-PERF-029.4"].
runs := 3.
expect := [verdict_of_each_budget_exists == true, verdict_of_each_budget == absolute_comparison_with_bound("AC-PERF-061.1"), run_recorded_with_manifest == true].
```

### REQ-PRD-108 — Performance techniques: sharing, indexing, invalidation, parallelism, instancing and caching

- **Statement:** Performance relies on structural sharing, spatial indexing, dependency invalidation, incremental evaluation, parallel computation with a fixed reduction shape, GPU acceleration, instancing and caching, without uncontrolled state mutation.
- **Priority:** must
- **Realised by:** REQ-RAS-003, REQ-PERF-040, REQ-PERF-041, REQ-PERF-043, REQ-PERF-044, REQ-PERF-046, REQ-PERF-048

#### AC-PRD-108.1 — Edits copy only changed payloads and indexed queries match brute force

- **Criterion:** An edit copies only the payloads and map paths it changes (REQ-PERF-040), and each indexed query answer equals the brute-force answer on every fixture.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, edit_case,
        holds(edit.copied_payload_and_path_set(E) == edit.changed_payload_and_path_set(E)))
    & all(Q, indexed_query_fixture,
        holds(index.answer(Q) == index.brute_force_answer(Q))).
evidence := [universal, exhaustive].
```

### REQ-PRD-109 — Reference workloads, hardware classes and no invented results

- **Statement:** Performance requirements name their reference workloads and hardware assumptions, the machine is quiet before measured runs, and no benchmark result is stated before a measured run exists.
- **Priority:** must
- **Realised by:** REQ-PERF-001, REQ-PERF-002, REQ-PERF-003, REQ-PERF-030, REQ-PERF-047, REQ-PERF-063

#### AC-PRD-109.1 — Each adopted budget has a recorded measured run

- **Criterion:** Every performance requirement names its reference class and workload (REQ-PERF-001 to REQ-PERF-003). The static-analysis check reads the registry at `traceability/registry.json` and finds, for every budget marked adopted, a run identifier and a manifest reference recorded by the harness (REQ-PERF-030). A budget marked adopted without both fails the check.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(R, performance_requirement,
        holds(requirement_names_reference_class(R) and requirement_names_workload(R)))
    & all(B, budget_marked_adopted,
        holds(registry.has_run_identifier(B) and registry.has_manifest_reference(B))).
evidence := [static("registry at traceability/registry.json, reference class and workload of each performance requirement"), static("registry at traceability/registry.json, run identifier and manifest reference of each adopted budget")].
```

### REQ-PRD-110 — Strongest practical correctness guarantees with defined test kinds

- **Statement:** Each subsystem states the strongest practical correctness guarantee available, and the test strategy uses property tests, exhaustive finite-domain tests, unit and integration tests, golden-image and snapshot tests, deterministic replay, numerical tests, round-trip tests, fuzzing, cross-platform conformance, UI interaction tests, MCP contract tests and performance regression tests.
- **Priority:** must
- **Realised by:** REQ-VER-001, REQ-VER-003, REQ-VER-004, REQ-VER-005, REQ-VER-006, REQ-VER-007, REQ-VER-009, REQ-VER-013

#### AC-PRD-110.1 — Every test kind has one tool and one placement

- **Criterion:** Each verification method named in the identifier rules has one tool and one placement in the verification specification, and each test kind listed in brief section 19 is assigned to at least one of those methods.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["for each verification method named in the identifier rules, check it has one tool and one placement in the verification specification", "for each test kind of brief section 19, check it is assigned to at least one verification method"].
expect := [each_method_has_one_tool_and_one_placement == true, each_test_kind_assigned_to_at_least_one_method == true].
```

### REQ-PRD-111 — Coverage of the core, mutation testing and meaningful properties

- **Statement:** The functional domain core has full unit coverage including branches where practical. Coverage is not a substitute for meaningful correctness properties, so mutation testing shows that the tests detect faults.
- **Priority:** must
- **Realised by:** REQ-VER-018, REQ-VER-019, REQ-VER-020, REQ-VER-021

#### AC-PRD-111.1 — Core coverage and mutation thresholds are enforced

- **Criterion:** Every core crate meets the line and branch thresholds of REQ-VER-018, and the mutation run of REQ-VER-019 reports the survivor count the requirement allows, and the run result is recorded per stack.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [every_core_crate].
reference := ["REQ-VER-018", "REQ-VER-019"].
expect := [line_coverage_meets_req_ver_018_threshold == true, branch_coverage_meets_req_ver_018_threshold == true, mutation_survivors_within_req_ver_019_allowance == true, run_result_recorded_per_stack == true].
```

### REQ-PRD-112 — Exact, approximate and subjective properties are classified

- **Statement:** Each property is classified as exact, approximate within a numerical tolerance, or subjective human visual evaluation. A subjective criterion is always paired with a measurable criterion under the same requirement.
- **Priority:** must
- **Realised by:** REQ-VER-005, REQ-VER-011, REQ-VER-022, REQ-ART-025

#### AC-PRD-112.1 — Every acceptance criterion has a valid class

- **Criterion:** Every acceptance criterion in the registry has class exact, approximate or subjective, and the validator reports no requirement whose only criteria are subjective.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, registry_acceptance_criterion,
        holds(criterion_class(C) == Exact() or criterion_class(C) == Approximate() or criterion_class(C) == Subjective()))
    & all(R, requirement,
        holds((\+ (array.len(criteria(R)) >= 1 and array.all(criteria(R), criterion.is_subjective))))).
evidence := [static("registry criterion classes"), static("validator subjective-only check")].
```

### REQ-PRD-113 — Every requirement has a verification method and measurable criteria, checked automatically

- **Statement:** Every requirement has an associated verification method and measurable acceptance criteria, and the specification validator automatically finds missing, duplicated and contradictory definitions and dangling references.
- **Priority:** must
- **Realised by:** REQ-VER-022, REQ-VER-023

#### AC-PRD-113.1 — The validator exits zero on the complete specification

- **Criterion:** Running the specification validator in check mode exits with status zero on the complete specification, with no error reported for any file.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(specval.check_exit_status() == 0 and specval.error_count() == 0).
evidence := static("specification validator in check mode").
```

### REQ-PRD-114 — Specification organisation, single definitions and registries

- **Statement:** The specification repository is organised by subsystem, every shared concept has a single authoritative definition with other occurrences as references, stable identifiers are used throughout, and machine-readable registries record identifiers and their relationships.
- **Priority:** must
- **Realised by:** REQ-VER-023, REQ-ARCH-125

#### AC-PRD-114.1 — Each identifier is defined once and registries are regenerated

- **Criterion:** Each identifier has exactly one defining heading or table row in the specification, and the registry and requirements index are regenerated by the validator with no stale entries.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(I, identifier,
        holds(spec.defining_site_count(I) == 1))
    & holds(specval.stale_registry_and_index_entries() == 0).
evidence := [static("identifier definition count of the validator"), static("validator regeneration of registry and requirements index")].
```

### REQ-PRD-115 — Standard subsystem document structure

- **Statement:** Each subsystem specification contains, in order, its purpose, scope, responsibilities, explicit non-responsibilities, dependencies, data structures, public interfaces, functional transformations, algorithms, state transitions, mathematical semantics, invariants, error behaviour, edge cases, resource constraints, platform considerations, security considerations, interaction behaviour, testing requirements and acceptance criteria. A section that does not apply says so in one sentence with the reason.
- **Priority:** must
- **Realised by:** REQ-VER-023

#### AC-PRD-115.1 — Each subsystem index has the twenty sections in order

- **Criterion:** The index document of each subsystem contains the twenty section headings in the stated order, and each section that does not apply contains exactly one sentence giving the reason.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["read the index document of each subsystem", "check its section headings against the stated order", "for each section that does not apply, count the sentences giving the reason"].
expect := [section_heading_count == 20, headings_in_stated_order == true, each_non_applying_section_has_exactly_one_sentence == true].
```

### REQ-PRD-116 — Implementation dependency graph and work packages

- **Statement:** The specification is followed by an implementation dependency graph identifying foundational data types, architectural boundaries, subsystem dependencies, independently implementable components, integration contracts, verification dependencies, reference scenarios and completion gates, and by work packages grouped by cohesive responsibility that reference the exact requirements and acceptance criteria they need.
- **Priority:** must
- **Realised by:** REQ-IMPL-001

#### AC-PRD-116.1 — Every work package cites its requirements and acceptance criteria

- **Criterion:** The implementation directory contains a dependency graph and a set of work packages. Every work package has a Requirements field that lists each REQ identifier the package completes; a requirement reference in that field includes every AC identifier of that requirement, so a package need not repeat AC identifiers. This is the reading of brief section 22 stated in `implementation/work-packages.md` and enforced by AC-IMPL-001.1. Every completion gate names a verifiable check, a TEST identifier defined in the registry.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["check the implementation directory contains a dependency graph and a set of work packages", "check each work package Requirements field lists each REQ it completes, and a requirement reference covers every AC of that requirement", "check each completion gate names a TEST identifier defined in the registry"].
expect := [dependency_graph_present == true, work_packages_present == true, requirements_field_lists_completed_requirements == true, requirement_reference_covers_every_ac_of_requirement == true, completion_gate_names_defined_test_identifier == true].
```

### REQ-PRD-117 — Specification production and review process

- **Statement:** The specification is produced by specialist areas and reviewed by independent reviewers who do not approve their own work. Discovered deficiencies are recorded in a central registry with the fields of the identifier rules, and deepening passes continue until the completion criteria hold.
- **Priority:** must
- **Realised by:** REQ-VER-023

#### AC-PRD-117.1 — Every deficiency entry carries its review fields

- **Criterion:** Every deficiency entry in the registry has the fields stated in the identifier rules, and every entry that is not open has a reviewed_by label different from its resolved_by label.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["check each deficiency entry of the registry against the fields stated in the identifier rules", "compare reviewed_by and resolved_by labels of each entry that is not open"].
expect := [every_deficiency_entry_has_stated_fields == true, every_non_open_entry_reviewed_by_differs_from_resolved_by == true].
```

### REQ-PRD-118 — Specification completion criteria

- **Statement:** The specification is complete only when every obligation in the completion criteria of brief section 23 holds, and unresolved blockers are reported rather than concealed.
- **Priority:** must
- **Realised by:** REQ-VER-022, REQ-VER-023

#### AC-PRD-118.1 — Completion is reported with every remaining blocker

- **Criterion:** The specification status report lists every open critical or high deficiency, and states the specification complete only when that list is empty and every row of the coverage table in product.md maps to at least one requirement.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["read the specification status report", "check it lists every open critical or high deficiency", "check the complete state against the open list and the coverage table of product.md"].
expect := [status_lists_every_open_critical_or_high_deficiency == true, status_complete == false or (open_critical_or_high_list_empty == true and every_coverage_row_of_product_md_maps_to_a_requirement == true)].
```

### REQ-PRD-119 — Creature synthesis reference scenario

- **Statement:** The creature synthesis scenario generates a patterned quadrupedal creature with articulated limbs, an automatically generated skeleton, collision geometry and IK targets; manually modifies its coloration; regenerates its anatomy; reconciles the modifications; tests its walking animation; and exports it for an independent game engine.
- **Priority:** must
- **Realised by:** REQ-GRM-072, REQ-GRM-073, REQ-GRM-074, REQ-EDIT-011, REQ-EDIT-012, REQ-RIG-010, REQ-RIG-011, REQ-RIG-021, REQ-RIG-041, REQ-RIG-050, REQ-RIG-060, REQ-RIG-063, REQ-RIG-072, REQ-RIG-074, REQ-ANI-026, REQ-ANI-033, REQ-EXP-040, REQ-EXP-052, REQ-EXP-053

#### AC-PRD-119.1 — The scenario passes as an end-to-end acceptance test

- **Criterion:** The creature synthesis scenario, run as one end-to-end acceptance test, completes every step of its scenario definition with its stated expected result, and each step's command is one listed in the command registry. Failure path: when the scenario's skeleton is given a parent cycle, the rule V03 of REQ-RIG-072 refuses it with `err:rig.invalid_skeleton` and `details.rule = "parent_cycle"`, and the anatomy and the reconciled modifications are unchanged.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [creature_synthesis_scenario_definition, skeleton_with_parent_cycle].
reference := ["scenario_definition_expected_results"].
expect := [every_step_result == stated_expected_result, every_step_command_listed_in_command_registry == true, skeleton_refusal == Err("rig.invalid_skeleton"), refusal_details_rule == "parent_cycle", anatomy_unchanged == true, reconciled_modifications_unchanged == true].
```

### REQ-PRD-120 — Interactive vegetation reference scenario

- **Statement:** The interactive vegetation scenario generates a tree, a bush and grass; inspects their structures; modifies their physical properties; applies wind; moves a character collider through the vegetation; observes the physical responses; and exports their runtime representations.
- **Priority:** must
- **Realised by:** REQ-GRM-525, REQ-GRM-526, REQ-GRM-529, REQ-PHY-023, REQ-PHY-026, REQ-PHY-028, REQ-PHY-033, REQ-PHY-037, REQ-EXP-046, REQ-EXP-047

#### AC-PRD-120.1 — The scenario passes as an end-to-end acceptance test

- **Criterion:** The interactive vegetation scenario, run as one end-to-end acceptance test, completes every step of its scenario definition with its stated expected result, including a replayed physical response that matches its recording. Failure path: a wind configuration whose parameter lies outside its stated range is refused with `err:physics.invalid_parameter` and a `path` naming the field, and the physical state is unchanged.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [interactive_vegetation_scenario_definition, wind_configuration_with_parameter_outside_stated_range].
reference := ["scenario_definition_expected_results", "recording_of_physical_response"].
expect := [every_step_result == stated_expected_result, replayed_physical_response == recording, wind_configuration_refusal == Err("physics.invalid_parameter"), refusal_path_names_field == true, physical_state_unchanged == true].
```

### REQ-PRD-121 — Environment synthesis reference scenario

- **Statement:** The environment synthesis scenario generates a layered forest with trees, bushes, flowers, grass, rocks, terrain, water, atmospheric effects and interactive creatures; edits individual objects; changes the shared art direction; inspects scene depth; and exports individual assets and the complete environment.
- **Priority:** must
- **Realised by:** REQ-ENV-020, REQ-ENV-040, REQ-ENV-066, REQ-ENV-085, REQ-ENV-086, REQ-ENV-089, REQ-ENV-093, REQ-GRM-562, REQ-EXP-010, REQ-EXP-047

#### AC-PRD-121.1 — The scenario passes as an end-to-end acceptance test

- **Criterion:** The environment synthesis scenario, run as one end-to-end acceptance test, completes every step of its scenario definition, and the art-direction change leaves every override payload unchanged (REQ-EDIT-018). Failure path: an export target that names an object removed from the scene is refused with `err:export.source_not_found`, and no output is written for that target.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [environment_synthesis_scenario_definition, export_target_naming_removed_object].
reference := ["scenario_definition_expected_results"].
expect := [every_step_completes == true, override_payloads_after_art_direction_change == override_payloads_before, export_refusal == Err("export.source_not_found"), output_written_for_target == 0].
```

### REQ-PRD-122 — Traditional pixel art reference scenario

- **Statement:** The traditional pixel art scenario creates a sprite entirely through manual pixel editing, using brushes, selections, palettes, layers, frame animation, onion skinning and sprite sheet export, without procedural generation.
- **Priority:** must
- **Realised by:** REQ-PXL-002, REQ-PXL-005, REQ-PXL-023, REQ-PXL-200, REQ-PXL-243, REQ-PXL-415, REQ-PXL-422, REQ-PXL-440, REQ-PXL-540, REQ-PXL-544, REQ-PXL-650, REQ-RAS-020, REQ-RAS-021, REQ-RAS-022

#### AC-PRD-122.1 — The scenario passes as an end-to-end acceptance test

- **Criterion:** The traditional pixel art scenario, run as one end-to-end acceptance test, completes every step of its scenario definition, every palette operation of the scenario yields the palette indices stated by REQ-RAS-021, and its exported sheet equals the golden sheet exactly. Failure path: a sheet whose packing cannot fit within the stated maximum side is refused with `err:export.atlas_overflow`, which carries `max_side` and `required_area`, and no sheet is written.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [traditional_pixel_art_scenario_definition, sheet_whose_packing_cannot_fit_maximum_side].
reference := ["golden_sheet"].
tolerance := exact.
expect := [every_step_completes == true, palette_indices == indices_stated_by("REQ-RAS-021"), exported_sheet == golden_sheet, sheet_refusal == Err("export.atlas_overflow"), refusal_carries_max_side_and_required_area == true, sheets_written == 0].
```

### REQ-PRD-123 — Autonomous MCP workflow reference scenario

- **Statement:** An external AI agent generates a family of creatures, retrieves visual previews, inspects their anatomy, corrects visual deficiencies, validates their articulation, simulates locomotion, creates isolated experimental revisions and exports the accepted assets, using MCP only.
- **Priority:** must
- **Realised by:** REQ-MCP-011, REQ-MCP-021, REQ-MCP-024, REQ-MCP-026, REQ-MCP-027, REQ-MCP-028, REQ-MCP-029, REQ-PER-036, REQ-PHY-037, REQ-RIG-072, REQ-RIG-073, REQ-ART-021, REQ-ART-022, REQ-EXP-010, REQ-EXP-040

#### AC-PRD-123.1 — The scenario passes through MCP alone

- **Criterion:** The autonomous MCP scenario, run as one end-to-end acceptance test through the MCP server alone, completes every step of its scenario definition, with every step's result equal to the in-process result of the same command (REQ-AUTO-002). Failure path: a promotion whose expected head is stale is refused with `err:branch.head_moved` (details `expected` and `actual`, PER's code under `mcp/generic-tools.md` promote) and the target branch head is unchanged, and a tool call whose capability is not granted is refused with `err:permission.denied`. A stale document precondition under REQ-MCP-028 is a different case: it is refused with `err:app.precondition_failed`, and the scenario does not exercise it here.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [autonomous_mcp_scenario_definition, promotion_with_stale_expected_head, tool_call_with_ungranted_capability].
do := [run_every_step_through_mcp_server_alone, submit_promotion, call_tool_without_capability].
expect := [every_step_result == in_process_result_of_same_command, promotion_refusal == Err("branch.head_moved"), refusal_details_carry_expected_and_actual == true, target_branch_head_unchanged == true, ungranted_call_refusal == Err("permission.denied")].
```

### REQ-PRD-124 — Cross-platform reference scenario

- **Statement:** The same project is opened and modified in the native desktop application and in the browser application, and domain behaviour, document semantics, canonical rendering, history and export results are confirmed bit-identical across the two targets, as ADR-0016 and the canonical renderer require.
- **Priority:** must
- **Realised by:** REQ-PLAT-002, REQ-PLAT-024, REQ-PER-096, REQ-PER-094, REQ-VER-008, REQ-EXP-002, REQ-REN-012, REQ-REN-072, REQ-DATA-026

#### AC-PRD-124.1 — Native and browser results agree for the scenario

- **Criterion:** Each step of the cross-platform scenario produces equal domain state hashes, equal serialized documents and equal history on native and browser, export packages are byte-identical across the two targets, and the canonical render bytes (REQ-REN-012) of every scenario view are equal on native and wasm32 with no tolerance applied. Failure path: a project store whose version is greater than the reader's maximum is refused with `err:store.unsupported_format` (REQ-PER-094), and a project containing an object whose header is newer than `CURRENT_SCHEMA` is refused with `err:validate.schema_too_new` (REQ-DATA-026). Each refusal has the same code on both targets.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [cross_platform_scenario_definition, project_store_with_version_above_reader_maximum, project_object_with_header_newer_than_CURRENT_SCHEMA].
reference := ["native_target_result"].
tolerance := exact.
expect := [domain_state_hashes_equal_native_browser == true, serialized_documents_equal_native_browser == true, history_equal_native_browser == true, export_packages_byte_identical == true, canonical_render_bytes_of_every_view_equal == true, store_refusal_native == Err("store.unsupported_format"), store_refusal_browser == Err("store.unsupported_format"), object_refusal_native == Err("validate.schema_too_new"), object_refusal_browser == Err("validate.schema_too_new")].
```

### TEST-PRD-001 — Validator check of the complete specification

- **Verifies:** AC-PRD-113.1
- **Method:** static-analysis. Runs the specification validator in check mode on the complete specification. The run must exit with status zero and must report no error for any file.

### TEST-PRD-002 — Transition totality fuzz run

- **Verifies:** AC-PRD-005.1
- **Method:** fuzz. Feeds arbitrary command envelopes to `transition` and fails on any panic, on any result other than `Ok` or a typed `CommandError`, and on any `Err` result whose input `AppState` bytes differ from the bytes before the call.

### TEST-PRD-003 — Identifier single-definition check

- **Verifies:** AC-PRD-114.1
- **Method:** static-analysis. Each identifier must have exactly one defining heading or table row in the specification. The registry and the requirements index must be regenerated by the validator with no stale entries.

### TEST-PRD-004 — MCP and CLI result equality

- **Verifies:** AC-PRD-083.1
- **Method:** mcp-contract. For each command in the fixture set, calls the MCP tool, the CLI form and the in-process call, and fails unless the three structured results are equal (REQ-AUTO-002, REQ-AUTO-007).
