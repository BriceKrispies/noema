# Product requirements: unified semantics, programmatic access, frontend and architecture of the expansion

Owner: PRD. Source: `docs/briefs/expansion-2026-12-12.md` sections 9 to 12 (written by WG-6849, slice `arch`). Each REQ-PRD states one product obligation and names the area requirements that realise it in its `Realised by` field. Slice `arch` uses the numbers 150 to 155 and reserves 156 to 159.

### REQ-PRD-150 — One model for sources, products, references, overrides and corrections
- **Statement:** Every capability of the expansion stores authored data separately from derived data, evaluates in one fixed stage order, resolves references and overrides by one ranked rule, propagates a change of a shared definition to every holder, and never destroys manual pixels, geometry or property overrides when the source they were made over changes.
- **Priority:** must
- **Realised by:** REQ-ARCH-200, REQ-ARCH-202, REQ-ARCH-203, REQ-ARCH-204, REQ-ARCH-205, REQ-ARCH-206, REQ-ARCH-207, REQ-ARCH-208, REQ-EDIT-011, REQ-EDIT-013

#### AC-PRD-150.1 — Corrections survive the workflow
- **Criterion:** The scenario SCN-07 run leaves every correction entry present after a drawing edit, a bone rename and a re-bake (AC-SCN-651.1), and no saved byte depends on a derived product (AC-ARCH-201.1).
- **Verification:** integration (TEST-SCN-651)
- **Class:** exact

```test
kind := integration.
given := [scenario("SCN-07")].
do := [run_workflow_with_edits, count_correction_entries, clear_derived_and_save_twice].
expect := [entries_lost == 0, saved_files_byte_equal == true].
```

### REQ-PRD-151 — The twelve-step character workflow is complete through both interfaces
- **Statement:** The workflow of brief section 10 (create, rig, animate, equip, add effects and material maps, generate directional sets, instantiate, modify and propagate, retain overrides, preview under scene lighting, export through a persistent profile, and do all of it through the graphical interface or MCP) is specified step by step with the operation of each interface.
- **Priority:** must
- **Realised by:** REQ-SCN-650, REQ-SCN-651, REQ-SCN-652, REQ-ARCH-209

#### AC-PRD-151.1 — Both interfaces reach the same state
- **Criterion:** The graphical and the MCP run of steps 1 to 11 of SCN-07 end with equal normalised content hashes (AC-SCN-650.1).
- **Verification:** integration (TEST-SCN-650)
- **Class:** exact

```test
kind := integration.
given := [scenario("SCN-07")].
do := [run_gui_and_mcp, compare_normalised_hashes].
expect := [normalised_content_hash_equal == true].
```

### REQ-PRD-152 — Every meaningful capability is available programmatically with the interface's semantics
- **Statement:** MCP exposes every command and query, discovery by domain, machine-readable contracts, previews, viewport captures, intermediate products, validation, bulk and atomic operations, and diagnostics; the graphical interface sends only commands that are MCP tools.
- **Priority:** must
- **Realised by:** REQ-MCP-016, REQ-MCP-100, REQ-MCP-101, REQ-MCP-102, REQ-MCP-103, REQ-MCP-104, REQ-ARCH-211, REQ-ARCH-220, REQ-ARCH-221, REQ-ARCH-222, REQ-UI-2211

#### AC-PRD-152.1 — No privileged interface operation
- **Criterion:** The element-to-tool audit of AC-MCP-100.1 passes and the same-state test of AC-MCP-100.2 passes on 300 payloads.
- **Verification:** static-analysis (TEST-MCP-100)
- **Class:** exact

```formal
statement := holds(ui.dispatcher_commands() == ui.documented_commands()).
evidence := static("audit of the dispatcher arms against the documented commands").
```

### REQ-PRD-153 — A professional, restrained workspace system that keeps drawing simple
- **Statement:** The product has drawing, animation, rigging, procedural graph, 3D, material, scene and asset-management workspaces over one shell, with dockable panels, multiple viewports, context-sensitive inspectors, a command palette and global search, customizable shortcuts and persistent layouts, progress and cancellation, and accessible diagnostics; the default drawing workspace is unchanged by the expansion.
- **Priority:** must
- **Realised by:** REQ-UI-2203, REQ-UI-2200, REQ-UI-2201, REQ-UI-2202, REQ-UI-2204, REQ-UI-2205, REQ-UI-2206, REQ-UI-2207, REQ-UI-2208, REQ-UI-2209, REQ-UI-2210, REQ-UI-050

#### AC-PRD-153.1 — Drawing workspace unchanged
- **Criterion:** The panel set of `preset(pixel_edit)` equals the baseline set (the set of AC-UI-2203.1, which ADR-1648 changed by moving the layer list into the timeline) and the input counts of the 40 drawing tasks equal the baseline (AC-UI-2203.1, AC-UI-2203.2).
- **Verification:** unit (TEST-UI-2200)
- **Class:** exact

```formal
statement := holds(ui.preset_panels("pixel_edit") == ["ui:panel.palettes", "ui:panel.tilesets", "ui:panel.brushes", "ui:panel.timeline", "ui:panel.properties", "ui:panel.selection_properties"]).
evidence := concrete.
```

### REQ-PRD-154 — Measurable performance for large projects, timelines and long sessions
- **Statement:** Budgets, workloads and memory accounts are stated for projects of thousands of assets, timelines of thousands of frames, rigs, procedural graphs, 3D and lighting, shared-asset propagation and bakes; background computation never blocks the frame, is prioritized by visibility and is cancellable; a long session does not slow down.
- **Priority:** must
- **Realised by:** REQ-PERF-100, REQ-PERF-101, REQ-PERF-102, REQ-PERF-103, REQ-PERF-104, REQ-PERF-105, REQ-PERF-106, REQ-PERF-107, REQ-PERF-108, REQ-ARCH-210

#### AC-PRD-154.1 — Idle frames cost a constant
- **Criterion:** On the workload WL-EXP-IDLE the p95 program view time is at most 2 ms (AC-PERF-100.1).
- **Verification:** perf-regression (TEST-PERF-100)
- **Class:** exact

```test
kind := perf_regression.
workload := "WL-EXP-IDLE".
hardware := "HW-A".
percentile := 95.
threshold := 2.
runs := 3.
```

### REQ-PRD-155 — Architectural constraints hold across the expansion
- **Statement:** The Rust implementation and purely functional core are preserved; evaluation is deterministic; effects stay at boundaries; operations are transactional, undoable and incremental; platform differences are capability rows, not code paths of the shell; and the expansion adds no second definition of an existing concept, operation, invariant or interface.
- **Priority:** must
- **Realised by:** REQ-ARCH-001, REQ-ARCH-202, REQ-ARCH-203, REQ-ARCH-208, REQ-UI-2208, REQ-PERF-106

#### AC-PRD-155.1 — Evaluation is deterministic across platforms
- **Criterion:** The stage trace of a mixed document gives equal product hashes on native and wasm (AC-ARCH-202.1).
- **Verification:** integration (TEST-ARCH-201)
- **Class:** exact

```test
kind := integration.
given := [mixed_pipeline_document, platforms(["native", "wasm"])].
do := [evaluate_with_stage_trace_on_each_platform].
expect := [product_hashes_equal_across_platforms == true].
```

## Tests

### TEST-PRD-150 — Corrections survive the workflow and derived data is not source
- **Verifies:** AC-PRD-150.1
- **Method:** integration. Runs SCN-07 with its edits and re-bake, counts correction entries after each, then clears the derived layer and saves twice (TEST-SCN-651, TEST-ARCH-200).

### TEST-PRD-151 — Both interfaces reach the same state
- **Verifies:** AC-PRD-151.1
- **Method:** integration. Runs steps 1 to 11 of SCN-07 through the graphical interface and through MCP and compares normalised content hashes (TEST-SCN-650).

### TEST-PRD-152 — No privileged interface operation
- **Verifies:** AC-PRD-152.1
- **Method:** static-analysis. The audit of TEST-MCP-100 over the dispatcher arms.

### TEST-PRD-153 — Drawing workspace unchanged
- **Verifies:** AC-PRD-153.1
- **Method:** unit. The preset panel list of TEST-UI-2200.

### TEST-PRD-154 — Idle frame cost
- **Verifies:** AC-PRD-154.1
- **Method:** perf-regression. TEST-PERF-100 on WL-EXP-IDLE.

### TEST-PRD-155 — Deterministic evaluation across platforms
- **Verifies:** AC-PRD-155.1
- **Method:** integration. TEST-ARCH-201 on native and wasm.