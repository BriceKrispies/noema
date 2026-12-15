# Ledger WG-6789, branch fw8-last: the last items of the review of SCN-1, SEC-1, SYN-1 and VER-1

## scn

| Id | Readings | Choice | Text |
|---|---|---|---|
| AC-SCN-302.1 | A: add a kind field to SceneObject; B: plan kind of the instance against what the object needs | B, no schema change; `env.kind_mismatch(State, Document, Object)` declared by signature alone (body an open spec item); criterion reworded to "plan kind that the placement needs", `?` removed, formal block written | REQ-ENV-093 ("ENV defines no separate kind"); model-scene.md ObjectContent::Generated ("the instance's plan determines the kind"); errors.md `err:scene.object_kind_mismatch` |
| env.kind_mismatch arity | `kind(Object)` (no state) or State, Document, Object | State, Document, Object, as `env.water_level_mismatch`: the plan kind is read from the instance in the document | rows 10 (add) and 11 (update) of commands-scene.md; no text states which plan kind a band, role or block needs |
| cmd:scene.object_update, water level | no row, or row after the kind row | row 12 `env.water_level_mismatch(State, Document, Scene, Value)`, `REQ-ENV-103`, after the kind row as in add; rows 12-19 renumbered 13-20; Errors line, "rows 6 to 17", "Rows 18 to 20" updated | commands-scene.md row 11 of object_add; interaction-physics.md section 5 |
| SCN-03 prose arguments | inline term or step reference | `step_call("SCN-03", N, J)` for steps 1, 23, 24, 32, 34, 35 (long or read-from-run payloads); `cmd:sim.init(Scene(..), SimConfig(120, 4, 1, 20.0, [Gravity(Vec3(0.0, -9.81, 0.0))], [], false))` inline for step 37 | step 37 row of SCN-03 part 2; physics/sim-state.md SimConfig, commands.md SimScope; guide Scenario test blocks |
| SCN-04 `run_log("SCN-04")` | keep as a fixture or drop | dropped from `given` of AC-SCN-400.2 and 400.3: the run is `run_steps`, the identifiers are `step_result(N)` | guide Scenario test blocks |
| AC-SCN-400.3 `run_log.cel_ids_for` (3 conjuncts) | keep or drop | dropped: no payload of SCN-04 names a cel by identifier (they name sprite, layer and frame); the three `step_result(N) == id(cel.list ..)` conjuncts remain | SCN-04 step tables (no `cel_` id in any payload) |
| SCN-04 prose arguments (steps 17, 22, 23, 28, 30, 36) | inline records or step reference | `step_call("SCN-04", N, J)`; `qry:sheet.plan` options are `field(step_payload("SCN-04", 36, 1), "options")`; `sent_payload(2) == step_payload("SCN-04", 22, 1)`; line 189 `step_payload("SCN-04", 20, 1)` | guide (two terms added) |
| AC-SCN-409.2 `recorded_run("SCN-04")` | keep or drop | dropped from `given`; `recorded("name")` defined in the guide as the value of the recorded run | criterion text "the recorded run" |

## sec

| Id | Readings | Choice | Text |
|---|---|---|---|
| AC-SEC-004.4 connection code | (a) mcp-host only; (b) runtime and mcp-host; (c) also eidovra-mcp-bridge, eidovra-cli | (b) | crate-graph.md section 10: "enforced at the host edge (`eidovra-runtime`, `eidovra-mcp-host`)"; criterion said "the runtime's connection code" |
| crate-graph.md eidovra-bench row | (a) bench measures every crate incl. security/runtime/mcp-host (contradicts criterion); (b) exclude those three | (b): criterion is authority (capabilities.md section 3.1 "not a connection", rulings-r1 R7.4); row now excepts the three crates | crate-graph.md section 3.3 rows are exact: "An edge not listed is forbidden" (section 3) |
| edge function | invented crate.has_edge / has_edge_to_connection_code vs existing arch.normal_dependency(A, B) | reuse arch.normal_dependency | crate-graph.md AC-ARCH-002.1 block |
| arch.state_after arity 1 over a case (state-model-requirements, gates-requirements:100) | new name vs existing | arch.state_after_result(K) (already used by effects-jobs, incremental-computation) | commands.md section 4 keeps state_after(S, R) |
| arch.state_after(cmd:...) arity 1 over a result (commands-requirements:117-118) | state_after_result vs distinct | arch.state_after_outcome(R) (argument is a result, not a case) | same |
| arch.state_after(C, M) in gates-requirements:48 (M a run mode, not a result) | keep vs rename | arch.state_after_run(C, M) | M is run_mode in that block |
| arch.state_after(S, I) in transition.md:492 (I a step index) | rename | arch.state_after_step(S, I) (already used in state-model-requirements) | same |

## ver

| Id | Readings | Choice | Text |
|---|---|---|---|
| AC-VER-023.5 (fixture for "Requirements field naming an identifier outside the requirement set") | add a second step-1 fixture (eight fixtures, seven steps); or split step 1 into two steps (eight steps) | Eight fixtures, seven steps kept; new fixture `requirement-outside-set` in validator-fixtures.md section 6 | TEST-IMPL-001 step 1 in implementation/plan-integrity.md ("no Requirements field names an identifier outside this set"); the earlier ledger decision (seven steps) |

## fixture runner

| Id | Readings | Choice | Text |
|---|---|---|---|
| requirement-outside-set | add the fixture to the spec only, or also to the validator's fixture builder | both: Fx entry in tools/specval_fixtures.py, tree and manifest rebuilt with --build-fixtures; the runner passes 82 of 82 | AC-VER-023.5, TEST-IMPL-001 step 1 |
