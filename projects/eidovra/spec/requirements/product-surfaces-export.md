# Product requirements: MCP, headless operation, security and export

Owner: PRD. Source: `requirements/source-brief.md` sections 15 and 16. See `product.md` for the section map.

### REQ-PRD-083 — MCP is a first-class interface over the shared command and query API

- **Statement:** The complete application is operable through MCP as a first-class interface, not as an automation wrapper around the graphical interface. The UI, MCP server, CLI, SDK and automated tests use the same underlying command and query APIs.
- **Priority:** must
- **Realised by:** REQ-MCP-016, REQ-MCP-017, REQ-AUTO-002, REQ-AUTO-007, REQ-ARCH-020, REQ-SYN-028, REQ-EDIT-025, REQ-UI-100

#### AC-PRD-083.1 — One command gives one result on every surface

- **Criterion:** For each command in the fixture set, the MCP tool, the CLI form and the in-process call return structured results that are equal, as REQ-AUTO-002 and REQ-AUTO-007 require.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [command_fixture_set].
do := [call_mcp_tool, call_cli_form, call_in_process].
expect := [mcp_structured_result == in_process_structured_result, cli_structured_result == in_process_structured_result].
```

### REQ-PRD-084 — Every document-level operation has a programmatic equivalent

- **Statement:** Every document-level operation exposed to a human has an equivalent programmatic operation.
- **Priority:** must
- **Realised by:** REQ-AUTO-001, REQ-MCP-016, REQ-VER-014, REQ-VER-015

#### AC-PRD-084.1 — Every command is reachable from the CLI and MCP

- **Criterion:** Every command in the command registry is reachable from the CLI (REQ-AUTO-001) and as an MCP tool (REQ-MCP-016), and the generated command suite (REQ-VER-014) passes for every command.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [command_registry].
do := [invoke_each_command_from_cli, list_mcp_tools].
expect := [every_command_reachable_from_cli == true, every_command_reachable_as_mcp_tool == true, generated_command_suite_passes_for_every_command == true].
```

### REQ-PRD-085 — MCP tools for every required domain

- **Statement:** MCP tools exist for project management, document management, asset synthesis, asset inspection, pixel editing, brush operations, selection, layer management, geometry manipulation, skeleton manipulation, animation, physics, scene composition, art direction, rendering, export, validation, diagnostics and revision management.
- **Priority:** must
- **Realised by:** REQ-MCP-012, REQ-MCP-016, REQ-MCP-017, REQ-DATA-032, REQ-REN-060, REQ-SYN-028, REQ-EDIT-025

#### AC-PRD-085.1 — Each domain has at least one generated tool with the stated name

- **Criterion:** Each domain listed in this requirement has at least one generated MCP tool, and each tool name equals its command identifier with dots replaced by underscores as REQ-MCP-012 states.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [every_domain_listed_by_this_requirement].
do := [list_generated_mcp_tools].
expect := [each_domain_has_at_least_one_generated_tool == true, tool_name_equals_command_identifier_with_dots_replaced_by_underscores == true].
```

### REQ-PRD-086 — High-level semantic and individual pixel-level operations

- **Statement:** MCP supports both high-level semantic operations and individual pixel-level operations, and each returns the same result as the in-process call.
- **Priority:** must
- **Realised by:** REQ-ASE-002, REQ-ASE-005, REQ-SYN-028, REQ-MCP-016

#### AC-PRD-086.1 — Single-pixel and semantic calls succeed and match in-process results

- **Criterion:** A single-pixel stroke tool call and a semantic generation tool call both succeed through MCP, and each result equals the result of the same command made in-process.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [single_pixel_stroke_tool_call, semantic_generation_tool_call].
do := [call_each_through_mcp, call_each_in_process].
expect := [stroke_mcp_call_succeeds == true, generation_mcp_call_succeeds == true, stroke_mcp_result == stroke_in_process_result, generation_mcp_result == generation_in_process_result].
```

### REQ-PRD-087 — Tool names, descriptions, schemas and discovery

- **Statement:** MCP specifies tool names and descriptions, input schemas, output schemas, error schemas, resource discovery, capability discovery and deterministic paginated lists.
- **Priority:** must
- **Realised by:** REQ-MCP-003, REQ-MCP-005, REQ-MCP-013, REQ-MCP-014, REQ-MCP-015, REQ-MCP-023, REQ-MCP-029

#### AC-PRD-087.1 — Generated schemas equal payload types and lists are deterministic

- **Criterion:** Each generated input schema equals the payload type of its command as REQ-MCP-013 states, each tool lists its error codes, and two consecutive tool and resource list requests return identical pages.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [generated_tools_and_resources].
do := [list_tools_twice_consecutively, list_resources_twice_consecutively].
expect := [each_generated_input_schema_equals_command_payload_type == true, each_tool_lists_its_error_codes == true, tool_list_page_1 == tool_list_page_2, resource_list_page_1 == resource_list_page_2].
```

### REQ-PRD-088 — Batch operations, atomic transactions, dry runs, cancellation and progress

- **Statement:** MCP supports batch operations with ordered results, atomic transactions, dry runs, cancellation and progress reporting for long-running calls.
- **Priority:** must
- **Realised by:** REQ-MCP-018, REQ-MCP-019, REQ-MCP-020, REQ-MCP-007, REQ-MCP-008, REQ-AUTO-004, REQ-AUTO-005, REQ-AUTO-015

#### AC-PRD-088.1 — Failing batch reports its prefix; atomic transaction applies nothing

- **Criterion:** A batch containing an injected failing command reports the applied prefix and the failing index as REQ-AUTO-015 states, and an atomic transaction with an injected failure leaves the document unchanged.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [batch_with_injected_failing_command, atomic_transaction_with_injected_failure].
do := [run_batch, run_transaction].
expect := [reported_applied_prefix == commands_applied_before_failure, reported_failing_index == index_of_failing_command, document_after_transaction == document_before_transaction].
```

### REQ-PRD-089 — Revision preconditions, concurrency, isolation, permissions and audit

- **Statement:** MCP supports revision preconditions, concurrent agent operation with conflict detection, isolated experimental revisions, permission boundaries, audit history and structured diagnostics.
- **Priority:** must
- **Realised by:** REQ-MCP-025, REQ-MCP-026, REQ-MCP-027, REQ-MCP-028, REQ-SEC-002, REQ-SEC-003, REQ-SEC-007, REQ-PER-063

#### AC-PRD-089.1 — Stale preconditions conflict and leave the branch unchanged

- **Criterion:** When two agent sessions write with one stale precondition, the second receives a conflict error from the optimistic precondition of REQ-MCP-028, its branch head is unchanged under the promotion rule of REQ-MCP-026, and every agent call appears exactly once in the audit record (REQ-MCP-025).
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [two_agent_sessions, one_stale_precondition].
do := [first_session_writes, second_session_writes_with_stale_precondition, promote_branch].
expect := [second_session_receives_conflict_error == true, branch_head_unchanged == true, every_agent_call_appears_exactly_once_in_audit_record == true].
```

### REQ-PRD-090 — Agents retrieve previews, inspect, compare, simulate and iterate

- **Statement:** Agents can retrieve rendered previews, inspect underlying data, compare revisions, run simulations, evaluate results and iteratively modify their work.
- **Priority:** must
- **Realised by:** REQ-MCP-011, REQ-MCP-021, REQ-MCP-024, REQ-MCP-041, REQ-PHY-035, REQ-PHY-037

#### AC-PRD-090.1 — A preview returns the canonical render

- **Criterion:** A preview request returns image content whose pixels equal the canonical render of the same request, and a revision comparison returns the bounded, paginated diff that REQ-MCP-021 states.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [preview_request, revision_pair].
do := [request_preview, compare_revisions].
expect := [preview_image_pixels == canonical_render_pixels_of_same_request, revision_diff_bounded == true, revision_diff_paginated == true].
```

### REQ-PRD-091 — Headless operation without a window

- **Statement:** The product supports headless operation without opening an application window, with rendered output equal to native canonical output.
- **Priority:** must
- **Realised by:** REQ-PLAT-029, REQ-MCP-034, REQ-AUTO-009

#### AC-PRD-091.1 — Headless renders equal native canonical renders

- **Criterion:** The headless binary runs a batch on a machine with no display, and each rendered output's bytes equal the native canonical render bytes for the same request (REQ-AUTO-009).
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [batch_request, machine_without_display].
reference := ["native_canonical_render_bytes"].
tolerance := exact.
expect := [each_rendered_output_bytes == native_canonical_render_bytes_of_same_request].
```

### REQ-PRD-092 — Native MCP hosting and secure browser-session integration

- **Statement:** Native MCP hosting and secure browser-session integration with an external Rust MCP host are specified, accounting for browser sandboxing, process spawning limits, filesystem restrictions and network security. Browser WebAssembly is not an unrestricted native MCP server.
- **Priority:** must
- **Realised by:** REQ-MCP-031, REQ-MCP-032, REQ-MCP-033, REQ-PLAT-015, REQ-PLAT-016, REQ-SEC-010, REQ-SEC-011, REQ-SEC-015, REQ-SEC-031

#### AC-PRD-092.1 — Foreign origins and missing tokens are refused and browser spawns nothing

- **Criterion:** A request from a foreign origin or without a token is refused by REQ-MCP-031 and REQ-MCP-032, and the browser build starts no child process in the REQ-PLAT-016 conformance run.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [request_from_foreign_origin, request_without_token, browser_build].
do := [send_each_request, run_conformance_run("REQ-PLAT-016")].
expect := [foreign_origin_request_refused_by("REQ-MCP-031") == true, request_without_token_refused_by("REQ-MCP-032") == true, child_processes_started_by_browser_build == 0].
```

### REQ-PRD-093 — Capability isolation, threat mitigations and audit integrity

- **Statement:** Access is governed by capabilities with least privilege by default, each threat in the threat model has a mitigation requirement or a recorded accepted risk, secrets never reach project data, logs or errors, and the audit chain detects tampering.
- **Priority:** must
- **Realised by:** REQ-SEC-001, REQ-SEC-002, REQ-SEC-004, REQ-SEC-024, REQ-SEC-025, REQ-SEC-026, REQ-SEC-027, REQ-SEC-029, REQ-SEC-032

#### AC-PRD-093.1 — Every threat maps to a mitigation and the audit chain verifies

- **Criterion:** Every threat in the threat model maps to a mitigation requirement or a recorded accepted risk (REQ-SEC-032), and an audit chain with one altered record fails verification under REQ-SEC-027.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [threat_model, audit_chain_with_one_altered_record].
reference := ["REQ-SEC-032", "REQ-SEC-027"].
expect := [each_threat_maps_to_mitigation_or_recorded_accepted_risk == true, altered_audit_chain_verification_passes == false].
```

### REQ-PRD-094 — Engine-independent compilation architecture

- **Statement:** Asset compilation is a general-purpose, engine-independent architecture. A compile is a pure job, equal request hashes produce byte-identical packages, writes are atomic per package and export profiles are validated values.
- **Priority:** must
- **Realised by:** REQ-EXP-001, REQ-EXP-002, REQ-EXP-003, REQ-EXP-004, REQ-EXP-005, REQ-EXP-006

#### AC-PRD-094.1 — Equal request hashes give byte-identical packages

- **Criterion:** Two compile runs of the same request hash produce byte-identical packages on native and on wasm32, and a compile that fails leaves no partial package on disk.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [compile_request].
reference := ["native_package"].
tolerance := exact.
expect := [package_of_first_native_run == package_of_second_native_run, package_wasm32 == native_package, partial_package_files_after_failed_compile == 0].
```

### REQ-PRD-095 — Raster and map exports

- **Statement:** The product exports PNG, layered PNG, sprite atlases, sprite sheets, animated image exports, depth maps, normal maps, collision masks, material masks and palette exports.
- **Priority:** must
- **Realised by:** REQ-EXP-010, REQ-EXP-011, REQ-EXP-012, REQ-EXP-013, REQ-EXP-014, REQ-EXP-015, REQ-EXP-016, REQ-EXP-017, REQ-EXP-020, REQ-EXP-023

#### AC-PRD-095.1 — Each export matches its golden output exactly

- **Criterion:** Each export golden fixture decodes to exactly the pixels, depth values, normals, masks, palette bytes or metadata that the stated export requirement defines.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [each_export_golden_fixture].
do := [decode_each_golden_fixture].
golden := ["content_defined_by_stated_export_requirement"].
tolerance := exact.
expect := [decoded_content_equals_stated_pixels_depth_normals_masks_palette_or_metadata == true].
```

### REQ-PRD-096 — Metadata exports for rigs, clips, physics, scenes and packages

- **Statement:** The product exports skeleton metadata, joint and IK metadata, attachment metadata, skinning weights, deformable geometry, animation clips, physics descriptions, scene descriptions and native editable asset packages.
- **Priority:** must
- **Realised by:** REQ-EXP-037, REQ-EXP-040, REQ-EXP-041, REQ-EXP-042, REQ-EXP-043, REQ-EXP-044, REQ-EXP-045, REQ-EXP-046, REQ-EXP-047

#### AC-PRD-096.1 — Skinning sums to one and native packages round-trip

- **Criterion:** Skinning weights in each export sum to one within the rule of REQ-EXP-043, and a native package written and read back reproduces every entity and digest exactly (REQ-EXP-037).
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [each_export].
forward := [write_native_package].
backward := [read_native_package_back].
expect := [skinning_weight_sum_within_req_exp_043_rule == true, every_entity_reproduced_exactly == true, every_digest_reproduced_exactly == true].
```

### REQ-PRD-097 — Coordinate conventions, units, identifiers, schema versions and colour spaces

- **Statement:** Exports specify coordinate conventions, units, attachment origins, identifiers, schema versions, colour spaces, texture sampling requirements and metadata contracts.
- **Priority:** must
- **Realised by:** REQ-EXP-031, REQ-EXP-032, REQ-EXP-033, REQ-EXP-035, REQ-EXP-036, REQ-DATA-002, REQ-DATA-005

#### AC-PRD-097.1 — Manifests declare units and colour space and consumers refuse undeclared units

- **Criterion:** Every export manifest declares its units and colour space, and the reference consumer refuses a manifest with an undeclared unit as REQ-EXP-032 states.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [every_export_manifest, manifest_with_undeclared_unit].
reference := ["REQ-EXP-032"].
expect := [every_manifest_declares_units == true, every_manifest_declares_colour_space == true, reference_consumer_refuses_undeclared_unit == true].
```

### REQ-PRD-098 — Engine interoperability

- **Statement:** An independent game engine can reconstruct, render, articulate, animate and physically interact with exported assets, by the exact contract the export specification defines.
- **Priority:** must
- **Realised by:** REQ-EXP-050, REQ-EXP-051, REQ-EXP-052, REQ-EXP-053, REQ-EXP-054

#### AC-PRD-098.1 — Reference consumer reconstructs and plays every golden asset

- **Criterion:** The reference consumer reconstructs each golden sprite exactly (REQ-EXP-050), draws depth-ordered layers in the stated order (REQ-EXP-051), and plays each exported clip with the stated samples (REQ-EXP-053).
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [each_golden_sprite, depth_ordered_layers, each_exported_clip].
reference := ["REQ-EXP-050", "REQ-EXP-051", "REQ-EXP-053"].
expect := [reconstructed_sprite == golden_sprite, layer_draw_order == order_stated_by("REQ-EXP-051"), clip_samples_played == samples_stated_by("REQ-EXP-053")].
```

### REQ-PRD-099 — Engine consumption needs no synthesis application

- **Statement:** An engine consumes compiled assets without the full synthesis application, and a reference consumer contract demonstrates the interoperability.
- **Priority:** must
- **Realised by:** REQ-EXP-055, REQ-EXP-060, REQ-EXP-061, REQ-EXP-062

#### AC-PRD-099.1 — The reference consumer reads the golden corpus without the application

- **Criterion:** The reference consumer, built with no dependency on any application crate, reads the golden corpus of REQ-EXP-061 with zero differences from the reference outputs, and the native package conformance reader (REQ-EXP-062) accepts every package.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [reference_consumer_built_without_application_crate_dependency, golden_corpus("REQ-EXP-061")].
reference := ["reference_outputs"].
expect := [differences_from_reference_outputs == 0, application_crate_dependencies == 0, conformance_reader_accepts_every_package == true].
```
