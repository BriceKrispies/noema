# Reference scenarios: SCN-05, autonomous MCP workflow (part 2 of 2)

Owner: SCN. Part 1 ([SCN-05-autonomous-mcp.md](SCN-05-autonomous-mcp.md)) defines the scenario `SCN-05`, its preconditions and
fixtures; part 3 ([SCN-05-autonomous-mcp-3.md](SCN-05-autonomous-mcp-3.md)) holds its steps and expected result. This part defines the end-to-end requirements `REQ-SCN-500` to `REQ-SCN-512`, their acceptance criteria, the
tests that run the scenario, and the traceability of every step.

## Scenario-level failure rows

The following rows are part of SCN-05 (part 3 cites them as F1 to F9). Each is run as a separate test against the same
starting state (P1 to P10), after step 9 unless stated, and each leaves the state as stated. REQ-SCN-510 holds them.

| Row | Trigger (at which step) | Call and result | State after | Recovery |
|---|---|---|---|---|
| F1 | An agent session asks for a 65th open session. The harness opens 63 sessions (labels `creatures-b01` to `creatures-b63`, each by `agent_open` with profile `exporter-promote`, base `main`, its own token and replica) before step 2, so step 2 is the 64th. The 65th `agent_open` is sent by the bootstrap actor with the arguments of step 2 and label `creatures-c`. | `agent_open` returns `err:agent.session_limit` with `limit` 64. | No session or branch is added. The refused call comes from the bootstrap actor, which has no session log, so no audit entry is written for it (agent-sessions.md §6.2; REQ-MCP-025 covers calls with a valid session). | Close idle sessions or wait for the sweep (REQ-MCP-038). |
| F2 | A stale precondition at step 15: the human moved `main`, so the head is no longer `R1`. | `txn_execute` returns `err:app.precondition_failed` (retryable), with `details.expected` `R1` and `details.actual` the new head. | Nothing applied; the branch head is unchanged. | Read the head, repeat step 14, resubmit. |
| F3 | The export profile lists `creature-02` (not accepted) and `include_unaccepted` is false (step 19). | `export` returns `err:export.unaccepted_source` (`kind` `Asset`, `id` of `creature-02`). | Nothing compiled; no file written. | Remove the asset from the profile and export again. |
| F4 | `export` with `include_unaccepted` true, without the grant `export.unaccepted`. | `err:permission.denied` at decode step 8, with no details. | No compile job; the audit entry is `Rejected`. | Use `include_unaccepted` false. |
| F5 | The harness replaces the `FileToken` of P6 with a folder token whose canonical path lies outside the export root (filesystem-scope.md §2). The export of step 19 is run. | `export` returns `err:permission.path_refused` with `details.rule` `F-SEC-08` (the deepest existing ancestor of the intended path does not start with the root), before any file is created. | No file is written. The compiled package stays in the derived store. | Correct the token of the export directory and export again. |
| F6 | The human edits `main` during the run, after step 17 (concurrent edit, actor `user`). | `promote` returns `err:branch.head_moved` (`expected` `R0`, `actual` the human's head). | `main` keeps the human's head; `B` is unchanged; the agent's revisions are not on `main`. | Step 20 recovery (no automatic merge). |
| F7 | A step fails at step 700 of the locomotion run. The harness runs `cmd:sim.step { count: 699 }`, queues one pending input (fixture input `F7-input`: valid when queued, and rejected by PHY when it is applied at the next step, so that step fails with `err:sim.input_invalid` and `details.index` 0), then runs `cmd:sim.step { count: 1 }`, which is step 700. | The step returns `err:sim.step_failed` with `details.step` 700 and the nested cause `err:sim.input_invalid` (physics/errors.md). | The sandbox is unchanged at step 699 (PHY `sim.step` leaves the state unchanged on error); no document change. | `sim_reset`, then rerun the simulation. |
| F8 | A render evicted from the derived store, read at step 11. The harness sets the derived-store budget `policy.max_bytes` to 0 after step 10 and applies `evict(store, policy, pinned)` with no pinned entry (incremental-computation.md §4), which removes the step-10 output. | `resources/read` returns `-32002` with `data.uri`. | Derived store unchanged by the read. | `render_preview` of the same binding reproduces the same PNG bytes. |
| F9 | A call after `agent_close` (step 22). | Any tool returns `err:agent.session_closed` with `reason` `agent_request`. | Unchanged. | None; the run has ended. |

## Fixtures and golden records

The harness uses these fixed inputs. Every expected value below is reproducible from them.

- Seed of the family: `Seed(20260101)` (fauna 10-verification.md §2, the seed of every reference input).
- Golden records are `GoldenRecord` values in `crates/eidovra-conformance/goldens/`, named
  `<scene>.<view>.<width>.golden` (golden-snapshot-subjective.md §2). The scene name of this scenario is `scn-05`, so the
  files are:
  - `scn-05.creature-01.before.side.256.golden`: the canonical record of step 10 for creature-01 (before the pattern correction).
  - `scn-05.creature-01.after.side.256.golden`: the canonical record of step 15 for creature-01 (after the correction).
  - `scn-05.creature-03.before.side.256.golden`: the canonical record of step 10 for creature-03.
  - `scn-05.family.members.golden`: the canonical content hashes of the three member assets, in member order.
  - `scn-05.creature-01.locomotion.1200.golden`: the sandbox state hash and event count at step 1200 of step 16.
  - `scn-05.revisions.golden`: the entry count of the comparison of step 18.
  - `scn-05.creature-01.delta.golden`: the count of pixels that differ between the `before` and `after` canonical records of creature-01 (AC-SCN-505.3).
  - `scn-05.creature-02.payload.golden`: the BLAKE3 content hash of the compiled payload of creature-02 alone, compiled with the `ErfOptions` of P6 by the harness as the user actor (which holds `export.unaccepted`) with `include_unaccepted` true (AC-SCN-508.1).
- Each golden's BLAKE3 content hash is recorded in `crates/eidovra-conformance/goldens/manifest.bin` (VER, golden-snapshot-subjective.md §2).
  A test that names a golden file compares the fresh value with the manifest entry for that file, bit for bit.
- The PNG previews of steps 10 and 15 are not compared as bytes (ADR-1103); the canonical record is compared. The PNG bytes
  are compared between two renders of the same request (REQ-SCN-503).
- Tolerances: none. The canonical pixel pipeline is integer arithmetic (ADR-0016), so every pixel comparison is exact.

### REQ-SCN-500 — The scenario completes end to end with every step's result
- **Statement:** When the harness starts from the preconditions P1 to P10 of SCN-05 and submits the steps 1 to 22 in order, every step returns its expected observable result, every state transition takes place as stated in the table, and the expected result of SCN-05 holds at the end.
- **Priority:** must

#### AC-SCN-500.1 — Repeated runs are identical
- **Criterion:** Five consecutive runs of SCN-05 on five fresh host processes, each started from P1 to P10, produce the same sequence of (step, result, content hash, revision id) tuples. Zero deviations across the five runs, and the sequence has exactly 22 entries.
- **Verification:** replay (TEST-SCN-500)
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-05", 0), runs(5, "fresh host process")].
do := [run_steps("SCN-05", 1, 22)].
expect := [array.len(tuples(1)) == 22, tuples(1) == tuples(2), tuples(1) == tuples(3), tuples(1) == tuples(4), tuples(1) == tuples(5)].
```

#### AC-SCN-500.2 — Every step result matches its row
- **Criterion:** For each of the 22 steps, the observed result (its `applied`, `status`, `isError`, count or `err:` code) equals the value of the Expected observable result column of part 1 for that step. Zero mismatches.
- **Verification:** integration (TEST-SCN-500)
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-05", 0)].
do := [run_steps("SCN-05", 1, 22)].
expect := [array.len(steps(1, 22)) == 22, steps(1, 22) == expected_results("SCN-05")].
```

### REQ-SCN-501 — The agent works on an isolated branch until promotion
- **Statement:** From step 2 until step 20, every state change of the agent is recorded on the agent branch `B` and none on `main`, and the revision count of `B` grows by exactly the number of top-level commands applied.
- **Priority:** must

#### AC-SCN-501.1 — Main is unchanged before promotion
- **Criterion:** After each of the steps 2 to 19, the head of `main` equals `R0`, and `qry:branch.list` reports `main` with that head. Zero deviations over the five runs of AC-SCN-500.1.
- **Verification:** integration (TEST-SCN-501)
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-05", 0), runs(5, "fresh host process")].
do := [run_steps("SCN-05", 1, 19)].
expect := [array.all(array.range(2, 20), [N] => main_head(N) == "R0"), array.all(array.range(2, 20), [N] => listed_head("main", N) == "R0")].
```

#### AC-SCN-501.2 — One revision per top-level command
- **Criterion:** The batch semantics are one revision per applied item: `batch` is non-atomic and each item is a top-level command (REQ-MCP-018; REQ-PER-030). The revision count of `B` after step 9 is `R0` plus 15, the number of top-level commands of steps 4 to 9 that applied: step 4 one `cmd:generator.instance_create` (1), step 5 one `cmd:variation.create` (1), step 6 one `cmd:variation.materialize`, which is one transaction (1), step 6a three `cmd:asset.create` and three `cmd:generator.instance_mount` (6), and step 9 three `cmd:image.create_derived_layer` and three `cmd:render.binding_create` (6); steps 7 and 8 are queries and add none. `R1` is the head of `B` after the fifteenth of these revisions. After step 15 the count is `R0` plus 16 (the one `Transaction` revision of `cmd:artdir.set_pattern_tune`, whose `moved` list names `B` only and which leaves `Libraries` unchanged). Exact over the five runs.
- **Verification:** integration (TEST-SCN-501)
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-05", 0), runs(5, "fresh host process")].
do := [run_steps("SCN-05", 1, 15)].
expect := [array.len(revisions_added("4")) == 1, array.len(revisions_added("5")) == 1, array.len(revisions_added("6")) == 1, array.len(revisions_added("6a")) == 6, array.len(revisions_added("7")) == 0, array.len(revisions_added("8")) == 0, array.len(revisions_added("9")) == 6, array.len(revisions_since("R0", "B", 9)) == 15, listed_head("B", 9) == "R1", array.len(revisions_since("R0", "B", 15)) == 16, field(revision("R2"), "kind") == Transaction(), field(revision("R2"), "moved") == ["B"], libraries_of(revision("R2")) == libraries_of(revision("R1"))].
```

### REQ-SCN-502 — The family is generated reproducibly from one seed
- **Statement:** The variation set of steps 5 and 6 creates three members whose asset content hashes depend only on the base instance, the base seed and the member index.
- **Priority:** must

#### AC-SCN-502.1 — Member hashes equal the golden record
- **Criterion:** The three member asset content hashes of step 7 equal the entries of `scn-05.family.members.golden`, in member order. Exact over five runs and over five repeated materializations on a fresh host.
- **Verification:** replay (TEST-SCN-502)
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-05", 0), runs(5, "fresh host process"), repetitions(5, "materialization on a fresh host")].
do := [run_steps("SCN-05", 1, 7)].
expect := [array.len(member_hashes(7)) == 3, member_hashes(7) == golden_entries("scn-05.family.members.golden")].
```

#### AC-SCN-502.2 — Members differ only by member seed
- **Criterion:** For the three members, `qry:variation.member { document, set, index }` returns the same `overrides` map (the parameter values of the member configuration), and its `seed` equals `Seed(20260101).derive(StreamKey::new("variation.member." + decimal(k)))` for member `k` in `0..3` (variation.md §3.4). The three seeds are distinct. Exact over five runs.
- **Verification:** replay (TEST-SCN-502)
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-05", 0), runs(5, "fresh host process")].
do := [run_steps("SCN-05", 1, 7), qry:variation.member("doc_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A", "vst_01HZ7QV0W1X2Y3Z4A5B6C7D8E9", 0), qry:variation.member("doc_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A", "vst_01HZ7QV0W1X2Y3Z4A5B6C7D8E9", 1), qry:variation.member("doc_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A", "vst_01HZ7QV0W1X2Y3Z4A5B6C7D8E9", 2)].
expect := [field(result(2), "overrides") == field(result(3), "overrides"), field(result(3), "overrides") == field(result(4), "overrides"), field(result(2), "seed") == seed.derive(Seed(20260101), StreamKey("variation.member.0")), field(result(3), "seed") == seed.derive(Seed(20260101), StreamKey("variation.member.1")), field(result(4), "seed") == seed.derive(Seed(20260101), StreamKey("variation.member.2")), field(result(2), "seed") \== field(result(3), "seed"), field(result(2), "seed") \== field(result(4), "seed"), field(result(3), "seed") \== field(result(4), "seed")].
```

### REQ-SCN-503 — Previews are rendered canonically, cached and re-readable
- **Statement:** Each family member's side preview is a canonical render of its binding, shown as a 256 by 256 PNG; a repeated request is served from the derived store; an evicted render is re-rendered to the same bytes.
- **Priority:** must

#### AC-SCN-503.1 — Creature-01 and creature-03 match their golden records
- **Criterion:** The canonical record of the step 10 render of creature-01 equals `scn-05.creature-01.before.side.256.golden`, and that of creature-03 equals `scn-05.creature-03.before.side.256.golden`. Zero mismatched pixels, zero differing bytes in the record.
- **Verification:** golden-image (TEST-SCN-503)
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scn-05", 0)].
do := [run_steps("SCN-05", 1, 10)].
golden := ["scn-05.creature-01.before.side.256.golden", "scn-05.creature-03.before.side.256.golden"].
tolerance := exact.
expect := [bytes_equal(canonical_record("creature-01", 10), golden_record("scn-05.creature-01.before.side.256.golden")), mismatched_pixels(canonical_record("creature-01", 10), golden_record("scn-05.creature-01.before.side.256.golden")) == 0, bytes_equal(canonical_record("creature-03", 10), golden_record("scn-05.creature-03.before.side.256.golden")), mismatched_pixels(canonical_record("creature-03", 10), golden_record("scn-05.creature-03.before.side.256.golden")) == 0].
```

#### AC-SCN-503.2 — Cache hit submits nothing
- **Criterion:** A second `render_preview` of the same binding and frame returns `cached` true, the runtime job count increases by 0, and the PNG SHA-256 equals the first call's. Exact over 200 repetitions.
- **Verification:** integration (TEST-SCN-503)
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-05", 0), repetitions(200, "repeated render_preview")].
do := [run_steps("SCN-05", 1, 10), mcp("tools/call", "render_preview", [("document", "doc_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A"), ("binding", "rbd_01HZ7QF0A1B2C3D4E5F6G7H8J9"), ("frame", 0)]), mcp("tools/call", "render_preview", [("document", "doc_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A"), ("binding", "rbd_01HZ7QF0A1B2C3D4E5F6G7H8J9"), ("frame", 0)])].
expect := [field(result(3), "cached") == true, runtime_job_count_after(3) - runtime_job_count_after(2) == 0, png_sha256(result(3)) == png_sha256(result(2))].
```

#### AC-SCN-503.3 — Evicted render is re-rendered to the same bytes
- **Criterion:** After the derived store evicts the output of step 10, `resources/read` returns `-32002` with `data.uri` set, and the next `render_preview` produces a PNG with the same SHA-256 as the original. Exact over 100 evictions.
- **Verification:** integration (TEST-SCN-503)
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-05", 0), repetitions(100, "eviction")].
do := [run_steps("SCN-05", 1, 10), evict_derived_output(step_result(10)), mcp("resources/read", field(step_result(10), "resource_uri")), mcp("tools/call", "render_preview", [("document", "doc_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A"), ("binding", "rbd_01HZ7QF0A1B2C3D4E5F6G7H8J9"), ("frame", 0)])].
expect := [field(result(3), "code") == -32002, field(result(3), "data.uri") \== None(), png_sha256(result(4)) == png_sha256(step_result(10))].
```

### REQ-SCN-504 — Anatomy and articulation are validated before any member is accepted
- **Statement:** Each member is validated as an asset and each of its IK chains is evaluated at the rest pose and at two gait samples; a member is judged acceptable only when these checks are clean.
- **Priority:** must

#### AC-SCN-504.1 — Validation reports no error
- **Criterion:** `ValidationReport.is_valid()` is true (no issue of severity `Error`, data-model/validation.md §1) for each of the three assets at step 8. Exact over the five runs.
- **Verification:** integration (TEST-SCN-504)
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-05", 0), runs(5, "fresh host process")].
do := [run_steps("SCN-05", 1, 8)].
expect := [array.all(["ast_01HZ7QA1B2C3D4E5F6G7H8J9K0", "ast_01HZ7QA1B2C3D4E5F6G7H8J9K1", "ast_01HZ7QA1B2C3D4E5F6G7H8J9K2"], [A] => field(qry:validate.asset("prj_01HZ7Q2A8B4C6D8E0F2G4H6J8K", "doc_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A", A), "is_valid") == true)].
```

#### AC-SCN-504.2 — Every chain reaches its target
- **Criterion:** For creature-01 and creature-03, every `IkReport` at the rest pose and at the gait samples of steps 0 and 600 has `reached` true (rigging/ik.md defines `reached` as `error <= tolerance` of the chain). No joint limit is violated (`violated` false for every `JointLimitStatus`). The `qry:rig.validate` report of step 12 for creature-01 and creature-03 holds no issue with rule `ik_unreached_at_rest` (rigging/pixels-validation.md section 4.1; it covers the rest pose only, the gait samples are checked by the `IkReport` values). Exact over the five runs.
- **Verification:** integration (TEST-SCN-504)
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-05", 0), runs(5, "fresh host process")].
do := [run_steps("SCN-05", 1, 13)].
expect := [array.all(["creature-01", "creature-03"], [A] => array.all(ik_reports(A, [Rest(), GaitSample(0), GaitSample(600)]), [R] => field(R, "reached") == true)), array.all(["creature-01", "creature-03"], [A] => array.all(joint_limit_statuses(A, [Rest(), GaitSample(0), GaitSample(600)]), [S] => field(S, "violated") == false)), array.all(["creature-01", "creature-03"], [A] => (\+ array.any(rig_issues(A, 12), [I] => field(I, "rule") == "ik_unreached_at_rest")))].
```

### REQ-SCN-505 — A visual correction is dry-run, then applied atomically, then seen
- **Statement:** The agent's correction of the bars pattern is first run as a dry run that changes no state and reports clean validation, then applied as one transaction with the same commands, and the re-rendered preview shows the corrected pattern.
- **Priority:** must

#### AC-SCN-505.1 — Dry run and execution agree
- **Criterion:** `dry_run` at step 14 of `cmd:artdir.set_pattern_tune` (REQ-ART-035) returns `applied` false and `validation.is_valid()` true, the head of `B` is `R1` after it, and the `Libraries::patterns` entry of the bars pattern is unchanged. The `txn_execute` at step 15 applies exactly the commands of the dry run, with `revision_before` = `R1` and `revision_after` = `R2`. The revision at `R2` has a `moved` list that names `B` only, `main` keeps head `R0`, and the `ContentHash` of `ProjectState` and of `Libraries` is the same before and after. Exact over the five runs.
- **Verification:** integration (TEST-SCN-505)
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-05", 0), runs(5, "fresh host process")].
do := [run_steps("SCN-05", 1, 15)].
expect := [field(step_result(14), "applied") == false, field(field(step_result(14), "validation"), "is_valid") == true, listed_head("B", 14) == "R1", field(field(state_at("Libraries", 14), "patterns"), "bars") == field(field(state_at("Libraries", 13), "patterns"), "bars"), field(step_result(15), "commands") == field(step_result(14), "commands"), field(step_result(15), "revision_before") == "R1", field(step_result(15), "revision_after") == "R2", field(revision("R2"), "moved") == ["B"], listed_head("main", 15) == "R0", content_hash_of(state_at("ProjectState", 15)) == content_hash_of(state_at("ProjectState", 14)), content_hash_of(state_at("Libraries", 15)) == content_hash_of(state_at("Libraries", 14))].
```

#### AC-SCN-505.2 — The corrected preview matches its golden record
- **Criterion:** The canonical record of the step 15 render of creature-01 equals `scn-05.creature-01.after.side.256.golden`. Zero mismatched pixels.
- **Verification:** golden-image (TEST-SCN-505)
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scn-05", 0)].
do := [run_steps("SCN-05", 1, 15)].
golden := "scn-05.creature-01.after.side.256.golden".
tolerance := exact.
expect := [bytes_equal(canonical_record("creature-01", 15), golden_record("scn-05.creature-01.after.side.256.golden")), mismatched_pixels(canonical_record("creature-01", 15), golden_record("scn-05.creature-01.after.side.256.golden")) == 0].
```

#### AC-SCN-505.3 — The correction is visible
- **Criterion:** The number of pixels whose canonical values differ between the `before` and `after` canonical records of creature-01 is greater than 0 and equals the integer recorded in the golden `scn-05.creature-01.delta.golden` (the count the harness computes once from the two records and records with the goldens). Exact.
- **Verification:** golden-image (TEST-SCN-505)
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scn-05", 0)].
do := [run_steps("SCN-05", 1, 15)].
golden := "scn-05.creature-01.delta.golden".
tolerance := exact.
expect := [mismatched_pixels(canonical_record("creature-01", 10), canonical_record("creature-01", 15)) > 0, mismatched_pixels(canonical_record("creature-01", 10), canonical_record("creature-01", 15)) == golden_record("scn-05.creature-01.delta.golden")].
```

### REQ-SCN-506 — The locomotion simulation is deterministic and counted in steps
- **Statement:** The sandbox run of step 16 advances by 1200 steps, which is 10 simulated seconds at 120 steps per second, and the same input gives the same state at the same step on every run.
- **Priority:** must

#### AC-SCN-506.1 — Step count and time
- **Criterion:** `simulate` returns `status` `done` and `final_step` 1200, and `qry:sim.state` returns `step` 1200 and `time_seconds` 10.0 (1200 divided by 120). Exact over the five runs.
- **Verification:** replay (TEST-SCN-506)
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-05", 0), runs(5, "fresh host process")].
do := [run_steps("SCN-05", 1, 16), qry:sim.state()].
expect := [field(step_result(16), "status") == "done", field(step_result(16), "final_step") == 1200, field(result(2), "step") == 1200, field(result(2), "time_seconds") == 1200.0 / 120.0, field(result(2), "time_seconds") == 10.0].
```

#### AC-SCN-506.2 — State hash equals the golden record
- **Criterion:** The sandbox state hash at step 1200 equals the value in `scn-05.creature-01.locomotion.1200.golden`, and the `events` field of the step 16 `simulate` result (the events of step 1200, generic-tools.md §10) equals the count recorded there. Exact over five runs, over one run on each of the native targets x86-64 and aarch64 (contracts §10), and over one run on wasm32.
- **Verification:** replay (TEST-SCN-506)
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-05", 0), runs(5, "fresh host process"), platforms(["native-x86-64", "native-aarch64", "wasm32"])].
do := [run_steps("SCN-05", 1, 16)].
expect := [enc.state_hash(sandbox_state(step_result(16), 1200)) == field(golden_record("scn-05.creature-01.locomotion.1200.golden"), "state_hash"), field(step_result(16), "events") == field(golden_record("scn-05.creature-01.locomotion.1200.golden"), "event_count")].
```

### REQ-SCN-507 — The branch comparison is bounded and matches the golden count
- **Statement:** `compare_revisions` over the document reports the family's changes as entries of at most 1000 per page, and reports no change to `main`.
- **Priority:** must

#### AC-SCN-507.1 — Entry count and kinds
- **Criterion:** The comparison of step 18 has the entry count recorded in `scn-05.revisions.golden`, every entry has kind `added` or `modified`, and no entry has kind `removed`. Exact over the five runs.
- **Verification:** integration (TEST-SCN-507)
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-05", 0), runs(5, "fresh host process")].
do := [run_steps("SCN-05", 1, 18)].
expect := [array.len(field(step_result(18), "items")) == field(golden_record("scn-05.revisions.golden"), "entry_count"), array.all(field(step_result(18), "items"), [E] => field(E, "kind") == "added" or field(E, "kind") == "modified"), (\+ array.any(field(step_result(18), "items"), [E] => field(E, "kind") == "removed"))].
```

#### AC-SCN-507.2 — Paging on a 1001-entry diff
- **Criterion:** On the fixture `scn-05-paging` (the scenario fixture with entries added by the harness until the diff of the two revisions holds 1001 changed entries), `compare_revisions` returns a first page of 1000 entries with `nextCursor` present and a second page of 1 entry with `nextCursor` absent, and the two pages concatenate to the full diff without duplicates (REQ-MCP-021). Exact over 10 runs.
- **Verification:** integration (TEST-SCN-513)
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-05-paging", ["changed_entries", 1001]), repetitions(10, "run")].
do := [mcp("tools/call", "compare_revisions", [("document", "doc_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A"), ("from", "R0"), ("to", "R3")]), mcp("tools/call", "compare_revisions", [("document", "doc_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A"), ("from", "R0"), ("to", "R3"), ("cursor", field(result(1), "nextCursor"))])].
expect := [array.len(field(result(1), "items")) == 1000, field(result(1), "nextCursor") \== None(), array.len(field(result(2), "items")) == 1, field(result(2), "nextCursor") == None(), array.concat(field(result(1), "items"), field(result(2), "items")) == qry:revision.diff("doc_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A", "R0", "R3", None()), duplicate_count(array.concat(field(result(1), "items"), field(result(2), "items"))) == 0].
```

### REQ-SCN-508 — Only accepted assets are exported, and the gates refuse what they must
- **Statement:** The export of step 19 writes the package of the two accepted assets only, and the two refusals of the export (an unaccepted source without its flag, and the flag without its grant) happen before any file is written.
- **Priority:** must

#### AC-SCN-508.1 — Export contains the accepted assets only
- **Criterion:** The `written` list of step 19 consists of `erf.json` and the payload files that `erf.json` names; every payload entry is for creature-01 or creature-03; the payload hash of creature-02 recorded in `scn-05.creature-02.payload.golden` matches no written file (zero matches). Exact over five runs.
- **Verification:** integration (TEST-SCN-508)
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-05", 18), runs(5, "fresh host process")].
do := [run_steps("SCN-05", 19, 19)].
expect := [array.sort(field(step_result(19), "written")) == array.sort(array.concat(["erf.json"], array.map(erf_payload_entries(step_result(19)), [E] => field(E, "file")))), array.all(erf_payload_entries(step_result(19)), [E] => field(E, "asset") == "creature-01" or field(E, "asset") == "creature-03"), (\+ array.any(field(step_result(19), "written"), [F] => file_hash(F) == field(golden_record("scn-05.creature-02.payload.golden"), "payload_hash")))].
```

#### AC-SCN-508.2 — Unaccepted source is refused before compilation
- **Criterion:** With creature-02 in the profile and `include_unaccepted` false, `export` returns `err:export.unaccepted_source` with `id` of creature-02, and no compile job is requested and no file is created. Exact over 10 trials.
- **Verification:** integration (TEST-SCN-508)
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-05-failure-rows", ["F3"]), repetitions(10, "trial")].
do := [mcp("tools/call", "export", [("document", "doc_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A"), ("include_unaccepted", false)])].
expect := [result(1) == Err("export.unaccepted_source"), field(field(result(1), "details"), "id") == "creature-02", compile_jobs_requested() == 0, files_created() == 0].
```

#### AC-SCN-508.3 — The flag without its grant is refused at decode
- **Criterion:** `export` with `include_unaccepted` true returns `err:permission.denied` at decode step 8, with no details, and zero compile jobs are requested. Exact over 10 trials.
- **Verification:** mcp-contract (TEST-SCN-508)
- **Class:** exact

```test
kind := mcp_contract.
given := [fixture("scn-05-failure-rows", ["F4"]), repetitions(10, "trial")].
do := [mcp("tools/call", "export", [("document", "doc_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A"), ("include_unaccepted", true)])].
expect := [result(1) == Err("permission.denied"), decode_step_of_refusal(result(1)) == 8, field(result(1), "details") == None(), compile_jobs_requested() == 0].
```

### REQ-SCN-509 — Promotion moves main only when its head is the expected one
- **Statement:** `promote` fast-forwards `main` to the branch head when `main` still has the expected head, and refuses with the actual head otherwise.
- **Priority:** must

#### AC-SCN-509.1 — Fast-forward on the expected head
- **Criterion:** With `expected_target_head` equal to `R0` and `main` at `R0`, `promote` returns `applied` true and `result.head` `R3` (the result field of `cmd:branch.fast_forward`), and `main` has head `R3` afterwards. Exact over five runs.
- **Verification:** integration (TEST-SCN-509)
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-05", 0), runs(5, "fresh host process"), listed_head("main", 19) == "R0"].
do := [run_steps("SCN-05", 1, 19), mcp("tools/call", "promote", [("document", "doc_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A"), ("source_branch", "B"), ("target_branch", "main"), ("expected_target_head", "R0")])].
expect := [field(result(2), "applied") == true, field(field(result(2), "result"), "head") == "R3", listed_head("main", 20) == "R3"].
```

#### AC-SCN-509.2 — Moved main is refused with both heads
- **Criterion:** After the human's edit of failure row F6, `promote` returns `err:branch.head_moved` with `details.expected` `R0` and `details.actual` equal to the human's head, and `main` keeps the human's head. Exact over ten trials.
- **Verification:** integration (TEST-SCN-509)
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-05-failure-rows", ["F6"]), repetitions(10, "trial")].
do := [mcp("tools/call", "promote", [("document", "doc_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A"), ("source_branch", "B"), ("target_branch", "main"), ("expected_target_head", "R0")])].
expect := [result(1) == Err("branch.head_moved"), field(field(result(1), "details"), "expected") == "R0", field(field(result(1), "details"), "actual") == human_edit_head("F6"), listed_head("main", 20) == human_edit_head("F6")].
```

### REQ-SCN-510 — Every failure row leaves the state as stated
- **Statement:** Each failure row F1 to F9 returns the error code of its row and leaves the document, the branch heads, the sandbox and the derived store as the row states.
- **Priority:** must

#### AC-SCN-510.1 — State is unchanged by a refused call
- **Criterion:** For each of the failure rows F1 to F9 run in 10 trials, the content hash of the document, the heads of every branch and the sandbox state summary before the refused call equal the values after it. Zero deviations. (The audit entry of a refused call in a session log is the only permitted change; F1 has no session log.)
- **Verification:** integration (TEST-SCN-510)
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-05-failure-rows", ["F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9"]), repetitions(10, "trial per row")].
do := [run_failure_rows(["F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9"])].
expect := [array.all(["F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9"], [F] => field(state_around(F, "before"), "document_hash") == field(state_around(F, "after"), "document_hash")), array.all(["F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9"], [F] => field(state_around(F, "before"), "branch_heads") == field(state_around(F, "after"), "branch_heads")), array.all(["F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9"], [F] => field(state_around(F, "before"), "sandbox_summary") == field(state_around(F, "after"), "sandbox_summary")), field(state_around("F1", "after"), "audit_entries") == field(state_around("F1", "before"), "audit_entries"), array.all(["F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9"], [F] => field(state_around(F, "after"), "audit_entries") =< field(state_around(F, "before"), "audit_entries") + 1)].
```

#### AC-SCN-510.2 — Error codes match the rows
- **Criterion:** Each failure row returns exactly the `err:` code, or the `-32002` JSON-RPC code, named in its row of part 1, with `details` keys as named there. Exact over 10 trials per row.
- **Verification:** mcp-contract (TEST-SCN-510)
- **Class:** exact

```test
kind := mcp_contract.
given := [fixture("scn-05-failure-rows", ["F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9"]), repetitions(10, "trial per row")].
do := [run_failure_rows(["F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9"])].
expect := [row_result("F1") == Err("agent.session_limit"), array.sort(details_keys(row_result("F1"))) == ["limit"], row_result("F2") == Err("app.precondition_failed"), array.sort(details_keys(row_result("F2"))) == ["actual", "expected"], row_result("F3") == Err("export.unaccepted_source"), array.sort(details_keys(row_result("F3"))) == ["id", "kind"], row_result("F4") == Err("permission.denied"), array.sort(details_keys(row_result("F4"))) == [], row_result("F5") == Err("permission.path_refused"), array.sort(details_keys(row_result("F5"))) == ["rule"], row_result("F6") == Err("branch.head_moved"), array.sort(details_keys(row_result("F6"))) == ["actual", "expected"], row_result("F7") == Err("sim.step_failed"), array.sort(details_keys(row_result("F7"))) == ["cause", "step"], field(row_result("F8"), "code") == -32002, array.sort(details_keys(row_result("F8"))) == ["uri"], row_result("F9") == Err("agent.session_closed"), array.sort(details_keys(row_result("F9"))) == ["reason"]].
```

### REQ-SCN-511 — The audit records every call once with its final outcome
- **Statement:** The host audit of the session holds one entry per call of the run, in order, each with its final outcome, and no entry remains `Pending`.
- **Priority:** must

#### AC-SCN-511.1 — One entry per call, none pending
- **Criterion:** The read of step 21 (`qry:agent.audit` with `since_seq` 0) returns exactly 31 entries, one for each tool call of steps 4 to 20, with `seq` values 1 to 31 in order and no `Pending` outcome. The calls counted are those that reach decoding with the session's token: step 1 and step 2 are not counted (no session), `tools/list` and `resources/read` are not tool calls, and each MCP tool request is one call (step 4: 1; step 5: 1; step 6: 1; step 6a: 1 batch; step 7: 1; step 8: 3; step 9: 1 batch; step 10: 3; step 11: 1; step 12: 3; step 13: 4, two rounds for each of two members; step 14: 1; step 15: 4; step 16: 1; step 17: 1; step 18: 1 page; step 19: 2; step 20: 1). The total is 31, and the per-step list is the Audited column of the step-to-MCP index in part 1. The read's own entry (`seq` 32) is `Pending` when read and is excluded. The close of step 22 is entry `seq` 33, written after the read, and is not part of this check. Each failure row is a separate run, and its refused call is checked by AC-SCN-510.2. Exact over the five runs.
- **Verification:** mcp-contract (TEST-SCN-511)
- **Class:** exact

```test
kind := mcp_contract.
given := [fixture("scn-05", 0), runs(5, "fresh host process")].
do := [run_steps("SCN-05", 1, 22)].
expect := [array.len(field(step_result(21), "entries")) == 31, array.map(field(step_result(21), "entries"), [E] => field(E, "seq")) == array.range(1, 32), (\+ array.any(field(step_result(21), "entries"), [E] => field(E, "outcome") == Pending())), array.map(["4", "5", "6", "6a", "7", "8", "9", "10", "11", "12", "13", "14", "15", "16", "17", "18", "19", "20"], [S] => array.len(calls_of_step(S))) == [1, 1, 1, 1, 1, 3, 1, 3, 1, 3, 4, 1, 4, 1, 1, 1, 2, 1], field(audit_entry(32, "when_read"), "outcome") == Pending(), field(audit_entry(33, "after_close"), "tool") == "agent_close"].
```

#### AC-SCN-511.2 — Outcomes match the rows

- **Criterion:** The outcome of each of the 31 audit entries of the read of step 21 is the value of the Outcome column of the step-to-MCP index in part 1, in `seq` order: `Applied` for the 17 entries of the tools that submit an `Execute` envelope (`seq` 1 to 4, 9 to 12, 22 to 27 and 29 to 31), `Queried` for the 13 entries of the read tools (`seq` 5 to 8, 13 to 20 and 28), and `DryRun` for the one entry of `dry_run` (`seq` 21); none is `Rejected`. In the failure-row runs the entry of the refused call is `Rejected { code }` with the `err:` code of its row (F2 to F7); F1 (bootstrap actor, no session log), F8 (`resources/read` is not a tool call) and F9 (no valid session) add no entry. Exact over the five runs.
- **Verification:** mcp-contract (TEST-SCN-511)
- **Class:** exact

```test
kind := mcp_contract.
given := [fixture("scn-05", 0), runs(5, "fresh host process"), fixture("scn-05-failure-rows", ["F2", "F3", "F4", "F5", "F6", "F7"])].
do := [run_steps("SCN-05", 1, 22), run_failure_rows(["F2", "F3", "F4", "F5", "F6", "F7"])].
expect := [array.map(field(step_result(21), "entries"), [E] => field(E, "outcome")) == [Applied(), Applied(), Applied(), Applied(), Queried(), Queried(), Queried(), Queried(), Applied(), Applied(), Applied(), Applied(), Queried(), Queried(), Queried(), Queried(), Queried(), Queried(), Queried(), Queried(), DryRun(), Applied(), Applied(), Applied(), Applied(), Applied(), Applied(), Queried(), Applied(), Applied(), Applied()],
    array.count(array.map(field(step_result(21), "entries"), [E] => field(E, "outcome")), O => O == Applied()) == 17,
    array.count(array.map(field(step_result(21), "entries"), [E] => field(E, "outcome")), O => O == Queried()) == 13,
    array.count(array.map(field(step_result(21), "entries"), [E] => field(E, "outcome")), O => O == DryRun()) == 1,
    row_audit_outcome("F2") == Rejected("app.precondition_failed"),
    row_audit_outcome("F3") == Rejected("export.unaccepted_source"),
    row_audit_outcome("F4") == Rejected("permission.denied"),
    row_audit_outcome("F5") == Rejected("permission.path_refused"),
    row_audit_outcome("F6") == Rejected("branch.head_moved"),
    row_audit_outcome("F7") == Rejected("sim.step_failed")].
```

### REQ-SCN-512 — Closing the session removes its authority and keeps its branch
- **Statement:** `agent_close` ends the session, removes its grants and its branch binding, keeps its branch, and refuses every later call with `err:agent.session_closed`.
- **Priority:** must

#### AC-SCN-512.1 — Close keeps the branch and removes the binding
- **Criterion:** After step 22 the session status is `Closed` with `closed_reason` `AgentRequest`; `B` exists in `project.branches` with head `R3`; the binding `(A, doc)` is absent; the session's granted set is empty. Exact over five runs.
- **Verification:** mcp-contract (TEST-SCN-512)
- **Class:** exact

```test
kind := mcp_contract.
given := [fixture("scn-05", 0), runs(5, "fresh host process")].
do := [run_steps("SCN-05", 1, 22)].
expect := [field(session_of("A"), "status") == Closed(), field(session_of("A"), "closed_reason") == AgentRequest(), listed_head("B", 22) == "R3", session_binding("A", "doc") == None(), field(session_of("A"), "granted") == []].
```

#### AC-SCN-512.2 — Later calls are refused
- **Criterion:** Each of the first five calls after step 22 (of any tool that requires a session) returns `err:agent.session_closed` with `reason` `agent_request` and changes no state. Exact over 10 trials.
- **Verification:** mcp-contract (TEST-SCN-512)
- **Class:** exact

```test
kind := mcp_contract.
given := [fixture("scn-05", 0), repetitions(10, "trial"), generated(5, "tool_call_requiring_session")].
do := [run_steps("SCN-05", 1, 22), send_each()].
expect := [array.len(result(2)) == 5, array.all(result(2), [R] => R == Err("agent.session_closed")), array.all(result(2), [R] => field(field(R, "details"), "reason") == "agent_request"), state_around(2, "before") == state_around(2, "after")].
```

#### AC-SCN-512.3 — Panels show the closed session and the branch change
- **Criterion:** After step 22, `ui:panel.agent_sessions` lists the session with status `Closed`, and `ui:panel.agent_changes` lists the changes that branch `B` made from its base revision `R0` to its head `R3`, which are the entries of the step 18 comparison, with the same count. Exact over five runs.
- **Verification:** ui-interaction (TEST-SCN-514)
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("scn-05", 22), runs(5, "fresh host process")].
do := [open_panel("ui:panel.agent_sessions"), open_panel("ui:panel.agent_changes")].
expect := [array.any(panel_rows("ui:panel.agent_sessions"), [R] => field(R, "session") == "A" and field(R, "status") == "Closed"), field(step_result(18), "from") == "R0", field(step_result(18), "to") == "R3", panel_rows("ui:panel.agent_changes") == field(step_result(18), "items"), array.len(panel_rows("ui:panel.agent_changes")) == array.len(field(step_result(18), "items"))].
```

## Test entries

### TEST-SCN-500 — Replay of the complete scenario
- **Verifies:** AC-SCN-500.1, AC-SCN-500.2
- **Method:** replay. The harness runs SCN-05 five times on fresh host processes from P1 to P10, records every step's result and the revision id after it, and compares the five sequences with each other and with the expected values of part 1.

### TEST-SCN-501 — Branch isolation over the run
- **Verifies:** AC-SCN-501.1, AC-SCN-501.2
- **Method:** integration. After each of steps 2 to 19 the harness reads the head of `main` and the revision count of `B` through `qry:branch.list` and `qry:revision.list`, and checks them against R0 and the counts of AC-SCN-501.2.

### TEST-SCN-502 — Family determinism
- **Verifies:** AC-SCN-502.1, AC-SCN-502.2
- **Method:** replay. The harness materializes the family five times on fresh hosts with `Seed(20260101)`, compares the member hashes with `scn-05.family.members.golden`, and reads the member parameters with `qry:generator.inspect`.

### TEST-SCN-503 — Canonical previews, cache and eviction
- **Verifies:** AC-SCN-503.1, AC-SCN-503.2, AC-SCN-503.3
- **Method:** golden-image for AC-SCN-503.1 (the canonical records of steps 10 are compared with `scn-05.creature-01.before.side.256.golden` and `scn-05.creature-03.before.side.256.golden`); integration for AC-SCN-503.2 and AC-SCN-503.3 (200 repeated requests, 100 forced evictions).

### TEST-SCN-504 — Validation and articulation
- **Verifies:** AC-SCN-504.1, AC-SCN-504.2
- **Method:** integration. For AC-SCN-504.1 the harness runs the validation of step 8 and checks `ValidationReport.is_valid()` for each of the three assets. For AC-SCN-504.2 the harness runs the queries of steps 12 and 13 and checks the reported values as stated, for creature-01 and creature-03 only: the `RigIssue` list of `qry:rig.validate` in step 12 holds no issue with rule `ik_unreached_at_rest` (rigging/pixels-validation.md section 4.1), and every `IkReport` of `qry:rig.evaluate` in step 13 at the rest pose and at the gait samples of steps 0 and 600 has `reached` true, with no `JointLimitStatus` `violated` true. The step 12 `ik_unreached_at_rest` issues of creature-02 are not asserted by this test.

### TEST-SCN-505 — Dry run, correction and golden records
- **Verifies:** AC-SCN-505.1, AC-SCN-505.2, AC-SCN-505.3
- **Method:** integration for AC-SCN-505.1 (the dry run and the execution are compared command by command); golden-image for AC-SCN-505.2 and AC-SCN-505.3 (the canonical record of step 15 against `scn-05.creature-01.after.side.256.golden`, and the pixel difference against `before`).

### TEST-SCN-506 — Locomotion replay
- **Verifies:** AC-SCN-506.1, AC-SCN-506.2
- **Method:** replay. The harness runs step 16 once on each of the native targets x86-64 and aarch64 and once on wasm32, and compares the state hash and event count at step 1200 with `scn-05.creature-01.locomotion.1200.golden`.

### TEST-SCN-507 — Revision comparison
- **Verifies:** AC-SCN-507.1
- **Method:** integration. The harness runs step 18 on the scenario fixture with page size 1000 and compares the entry count and kinds with `scn-05.revisions.golden`.

### TEST-SCN-513 — Revision comparison paging
- **Verifies:** AC-SCN-507.2
- **Method:** integration. The harness runs `compare_revisions` on the fixture `scn-05-paging` and checks the page sizes, the cursor and the concatenation.

### TEST-SCN-508 — Export gates and contents
- **Verifies:** AC-SCN-508.1, AC-SCN-508.2, AC-SCN-508.3
- **Method:** integration for AC-SCN-508.1 and AC-SCN-508.2 (the written files are read back and searched for the hash of `scn-05.creature-02.payload.golden`; the refused compile is counted); mcp-contract for AC-SCN-508.3 (the decode refusal of `include_unaccepted` true).

### TEST-SCN-509 — Promotion guard
- **Verifies:** AC-SCN-509.1, AC-SCN-509.2
- **Method:** integration. The harness promotes with the expected head equal to `main` and then, in a second trial, after the human's edit of row F6.

### TEST-SCN-510 — Failure rows
- **Verifies:** AC-SCN-510.1, AC-SCN-510.2
- **Method:** integration for AC-SCN-510.1 (the state summary before and after each of F1 to F9, ten trials each); mcp-contract for AC-SCN-510.2 (the error codes and details of each row).

### TEST-SCN-511 — Audit completeness
- **Verifies:** AC-SCN-511.1, AC-SCN-511.2
- **Method:** mcp-contract. The harness reads `qry:agent.audit` at step 21 and compares the entries with the calls it made in steps 4 to 20, and their outcomes with the Outcome column of the step-to-MCP index of part 1 (and, for F2 to F7, the `Rejected` entry of each refused call).

### TEST-SCN-512 — Session close
- **Verifies:** AC-SCN-512.1, AC-SCN-512.2
- **Method:** mcp-contract. The harness reads the session view after step 22 and submits five calls after the close.

### TEST-SCN-514 — Panels observe the session and the branch
- **Verifies:** AC-SCN-512.3
- **Method:** ui-interaction. The harness opens the native application on the end state of the run and reads `ui:panel.agent_sessions` and `ui:panel.agent_changes`.

## Traceability

Every step of SCN-05 is listed with the commands and queries it submits, and the requirements of the areas that define them.
A requirement named here is the owner's requirement that the step relies on; the scenario's own requirements are the
`REQ-SCN-5NN` of this file.

| Step | Commands and queries | Requirements of the areas involved | Scenario requirements |
|---|---|---|---|
| 1 | none (protocol) | REQ-MCP-042 | REQ-SCN-500 |
| 2 | `cmd:agent.open` (sole command of the bootstrap envelope; creates the branch `B` in its transition) | REQ-MCP-025, REQ-MCP-027, REQ-MCP-042, REQ-PER-033, REQ-PER-035 | REQ-SCN-500, REQ-SCN-501 |
| 3 | none (tool list) | REQ-MCP-029 | REQ-SCN-500 |
| 4 | `cmd:generator.instance_create`, `qry:generator.status` | REQ-SYN-020, REQ-SYN-023, REQ-SYN-033 | REQ-SCN-500, REQ-SCN-502 |
| 5 | `cmd:variation.create` | REQ-SYN-025, REQ-SYN-026 | REQ-SCN-502 |
| 6 | `cmd:variation.materialize` | REQ-SYN-025, REQ-SYN-027 | REQ-SCN-501, REQ-SCN-502 |
| 7 | `qry:generator.status`, `qry:generator.output` | REQ-SYN-023, REQ-SYN-033, REQ-MCP-007 | REQ-SCN-502 |
| 8 | `qry:validate.asset` | REQ-DATA-033 | REQ-SCN-504 |
| 9 | `cmd:render.binding_create` | REQ-REN-053, REQ-REN-010, REQ-REN-011 | REQ-SCN-501, REQ-SCN-503 |
| 10 | `cmd:render.canonical`, `render_preview` (generic) | REQ-REN-010, REQ-REN-012, REQ-REN-062, REQ-MCP-011, REQ-MCP-019 | REQ-SCN-503 |
| 11 | `qry:render.cache_status`, `resources/read` of a render | REQ-MCP-041 | REQ-SCN-503 |
| 12 | `qry:asset.get`, `qry:rig.evaluate`, `qry:rig.validate`, `qry:generator.inspect` | REQ-RIG-010, REQ-RIG-072, REQ-RIG-081 | REQ-SCN-504 |
| 13 | `qry:rig.evaluate`, `qry:pose.locomotion`, `qry:pose.limit_status` | REQ-RIG-010, REQ-RIG-060, REQ-RIG-081, REQ-RIG-083 | REQ-SCN-504 |
| 14 | `cmd:artdir.set_pattern_tune` (dry run) | REQ-ART-035, REQ-ART-016, REQ-MCP-019 | REQ-SCN-505 |
| 15 | `cmd:txn.apply` over `cmd:artdir.set_pattern_tune`, `cmd:render.canonical` | REQ-MCP-020, REQ-ART-035, REQ-REN-010 | REQ-SCN-501, REQ-SCN-505 |
| 16 | `cmd:sim.init`, `cmd:sim.step` (generic `simulate`) | REQ-PHY-011, REQ-PHY-033, REQ-PHY-035 | REQ-SCN-506 |
| 17 | `cmd:txn.apply` over `cmd:asset.set_export_metadata` | REQ-DATA-029, REQ-DATA-016, REQ-DATA-031, REQ-MCP-020 | REQ-SCN-508 |
| 18 | `qry:revision.diff` (generic `compare_revisions`) | REQ-MCP-021 | REQ-SCN-507 |
| 19 | `cmd:export.profile_update`, `cmd:export.compile`, `cmd:export.write` (generic `export`) | REQ-EXP-001, REQ-EXP-002, REQ-EXP-003, REQ-EXP-004, REQ-EXP-006, REQ-EXP-008, REQ-MCP-022 | REQ-SCN-508 |
| 20 | `cmd:branch.fast_forward` (generic `promote`) | REQ-MCP-043, REQ-PER-036 | REQ-SCN-509 |
| 21 | `qry:agent.audit` | REQ-MCP-025, REQ-MCP-044 | REQ-SCN-511 |
| 22 | `cmd:agent.close` | REQ-MCP-025, REQ-MCP-038 | REQ-SCN-512 |
| Failure rows F1 to F9 | the calls of rows F1 to F9 | REQ-MCP-038, REQ-MCP-043, REQ-EXP-002, REQ-PER-036, REQ-SYN-020 | REQ-SCN-510 |
| Scenario reads and the session of the human | `qry:branch.list`, `qry:document.head`, `qry:agent.sessions` | REQ-PER-059, REQ-MCP-025 | REQ-SCN-501, REQ-SCN-511 |
