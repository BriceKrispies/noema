# Test registry

Owner: ARCH. Subsystem index: [index.md](index.md). Each TEST verifies one or more acceptance
criteria or invariants of the ARCH documents. Methods follow identifiers.md §5. Every TEST id named in an
ARCH document is defined here, and every AC and INV of ARCH is named in the `Verifies` field of at least
one TEST (the check is performed by the coordinator on the stack tip).

Test runs are stack checks: they run once per stack on the integrated tree (REQ-ARCH-121), at most two
jobs, and the routine ARCH set completes under the stack budget of the test suite. Per-change agents run only
`cargo check`, formatting and clippy.

## Requirements

### REQ-ARCH-124 — Every ARCH error code and core line is exercised
- **Statement:** Every `err:` code named in an ARCH error table has a test whose `Verifies` names this
  requirement, and the functional core is covered by its tests.
- **Priority:** must

#### AC-ARCH-124.1 — Each error code has a test
- **Criterion:** Each code of the tables in transition.md §7, effects-jobs.md §6, runtime.md, queries.md §4.1, gates-requirements.md,
  diagnostics.md and seeds.md §2 is produced by at least one test. Codes not named by TEST-ARCH-085 to
  TEST-ARCH-088 are covered by the tests named in the same table row. Zero codes without a test.
- **Verification:** unit (TEST-ARCH-085, TEST-ARCH-086, TEST-ARCH-087, TEST-ARCH-088, TEST-ARCH-141, TEST-ARCH-142)
- **Class:** exact

```formal
statement := holds(arch.error_codes_without_test() == 0).
evidence := static("traceability comparison of the error tables of transition.md section 7, effects-jobs.md section 6, runtime.md, queries.md section 4.1, gates-requirements.md, diagnostics.md and seeds.md section 2 with the tests of tests.md").
```

#### AC-ARCH-124.2 — Core coverage
- **Criterion:** Line coverage of `eidovra-core`, measured by VER over its unit and conformance tests on the stack tip, is 100 percent. Branch coverage is reported; any branch left uncovered is listed with its reason in the coverage report and is not silently excluded. The report is part of the stack verification output.
- **Verification:** static-analysis (TEST-ARCH-089)
- **Class:** exact

```formal
statement := holds(coverage.line_percent("eidovra-core") == 100.0 and coverage.branch_report_present("eidovra-core") and coverage.uncovered_branches_all_listed("eidovra-core") and coverage.report_in_stack_output()).
evidence := static("VER coverage run over the unit and conformance tests of eidovra-core on the stack tip").
```

### REQ-ARCH-125 — Static registries are sorted and unique
- **Statement:** The `WAKE_SOURCES` and `TICK_SUBSCRIBERS` tables of runtime.md §4 and ADR-0116 and the `POST_TRANSITION_STEPS` registry of transition.md §2.5 and ADR-0127 are the three static registries; each is a static array whose names are sorted and unique.
- **Priority:** must

#### AC-ARCH-125.1 — Names sorted and unique
- **Criterion:** The names of each of the three static registries (`WAKE_SOURCES`, `TICK_SUBSCRIBERS`, `POST_TRANSITION_STEPS`) are in strictly ascending byte order with no duplicates, checked on the stack tip. Zero violations.
- **Verification:** static-analysis (TEST-ARCH-130)
- **Class:** exact

```formal
statement := all(R, static_registry,
        holds(array.any(["WAKE_SOURCES", "TICK_SUBSCRIBERS", "POST_TRANSITION_STEPS"], Same(registry.name(R))))
        => all(I, u64, (holds(I + 1 < array.len(registry.entry_names(R)))
            => holds(str.bytes_less(array.get(registry.entry_names(R), I), array.get(registry.entry_names(R), I + 1)))))).
evidence := static("archlint read of the three registries on the stack tip").
```

## Tests

### TEST-ARCH-001 — Workspace member set is exact

- **Verifies:** AC-ARCH-001.1
- **Method:** Fixture workspace listing the 47 member names of crate-graph §2 (27 core, 14 boundary, 6 tool; ADR-0107, ADR-0023); archlint ARCH-LINT-001 run; and a second fixture with one extra member, which must fail.

### TEST-ARCH-002 — Manifest class and owner metadata

- **Verifies:** AC-ARCH-001.2
- **Method:** Archlint ARCH-LINT-002 on the workspace and on one fixture manifest with a wrong owner.

### TEST-ARCH-003 — Dependency edges equal the permitted set

- **Verifies:** AC-ARCH-002.1, AC-ARCH-002.2, INV-ARCH-001
- **Method:** Archlint ARCH-LINT-020 both directions, with a fixture that adds one forbidden edge and one that omits a listed edge. INV-ARCH-001 holds because every stack verification runs this test on the integrated tree.

### TEST-ARCH-004 — Transitive closure of core crates

- **Verifies:** AC-ARCH-003.1, AC-ARCH-003.2
- **Method:** Archlint ARCH-LINT-021 on the resolve graph for both targets; cargo deny check bans on the stack tip.

### TEST-ARCH-005 — No effectful path in core source

- **Verifies:** AC-ARCH-004.1, AC-ARCH-036.1
- **Method:** Archlint ARCH-LINT-008 on the workspace; fixture with std::fs in core must fail; fixture with `std::process::exit` in core must fail (the exit-path rule of REQ-ARCH-036).

### TEST-ARCH-006 — Binary targets are the four listed

- **Verifies:** AC-ARCH-005.1
- **Method:** Archlint ARCH-LINT-001 binary check against cargo metadata.

### TEST-ARCH-010 — AppState destructuring test

- **Verifies:** AC-ARCH-010.1, AC-ARCH-011.2
- **Method:** Compile-time test that destructures `AppState { project, session, ui, derived }` with no `..`; a compile failure of the test is the failure.

### TEST-ARCH-011 — Undoable-state property

- **Verifies:** AC-ARCH-010.2
- **Method:** Property test: 1000 random app/diag/selection/prefs commands; project ContentHash compared before and after each non-project command. Fixed seed.

### TEST-ARCH-012 — Session rules S1-S24 and derived budget over random sequences

- **Verifies:** AC-ARCH-011.1, AC-ARCH-011.3, AC-ARCH-014.1, INV-ARCH-005, INV-ARCH-012
- **Method:** Property test: 10 000 random sequences of 20 commands, fixed seed, each starting from `AppState::initial` of a generated `RuntimeStartup`. After each transition run `check_session_rules` (transition.md §2.3 step 2), which checks every rule S1 to S24 of state-model §2.1, and check `derived.total_bytes <= policy.max_bytes` and the sum invariant.

### TEST-ARCH-013 — Bounds and deterministic ring trimming

- **Verifies:** AC-ARCH-012.1, AC-ARCH-012.2, AC-ARCH-012.3
- **Method:** Unit tests: TIMERS_MAX+1 timer sets; 1025 cancelled effect results; 1030 diagnostic records into capacity 1024; ACTORS_MAX+1 distinct actors (the 1025th returns err:app.actor_limit); 4097 effects in flight (the next returns err:effect.in_flight_limit); 1 100 open-and-close cycles of agent sessions with `evict_actor` (the entries stay within 64 agent actors plus the fixed ones, rules S10 and S15 hold, no err:app.actor_limit).

### TEST-ARCH-014 — Content addressing of derived entries

- **Verifies:** AC-ARCH-014.2, INV-ARCH-004
- **Method:** Property test over 10 000 random inputs: equal canonical encodings give equal keys; second insertion leaves total_bytes and the store unchanged and returns AlreadyPresent (incremental-computation.md §2).

### TEST-ARCH-015 — Canonical encoding of AppState is deterministic

- **Verifies:** INV-ARCH-003
- **Method:** Round-trip test: encode twice and compare bytes; encode, decode, encode again and compare.

### TEST-ARCH-016 — Layer types hold values only, and no hidden randomness or silenced lints

- **Verifies:** INV-ARCH-002, INV-ARCH-013, INV-ARCH-014
- **Method:** Archlint ARCH-LINT-004, ARCH-LINT-005, ARCH-LINT-006 and ARCH-LINT-015 on the workspace (static), with their violating fixtures run by TEST-ARCH-120. Zero diagnostics on the tree.

### TEST-ARCH-020 — Variant table and namespace count

- **Verifies:** AC-ARCH-020.1, AC-ARCH-020.2, AC-ARCH-023.1
- **Method:** Unit test comparing the Command variant count with the 73 namespaces of contracts 9.1 (5 ARCH, 68 others); the variant list of commands.md §1 compared with ARCH-LINT-018; sample error per err: row compared with its details keys.

### TEST-ARCH-021 — JSON shape round trip and rejection

- **Verifies:** AC-ARCH-021.1, AC-ARCH-021.2, AC-ARCH-021.3, INV-ARCH-006
- **Method:** Generated sample for every variant: JSON round trip, re-serialization bytes equal; extra and missing field cases; CommandId(2^53) and ReplicaId as strings.

### TEST-ARCH-022 — Envelope validation codes

- **Verifies:** AC-ARCH-022.1
- **Method:** Unit tests for CommandId(0), 65-byte ActorId, uppercase ActorId, stale id; each leaves state unchanged.

### TEST-ARCH-030 — Quit requires a clean session

- **Verifies:** AC-ARCH-030.1
- **Method:** Unit test: two open documents, one dirty; quit is refused with the dirty id; after `cmd:project.close` with `confirmed = true` the quit succeeds; a payload naming `force` is rejected; a property run over generated command sequences that never set `confirmed` finds no state with `quit_requested` and a dirty document.

### TEST-ARCH-031 — Transaction atomicity

- **Verifies:** AC-ARCH-031.1, AC-ARCH-043.1
- **Method:** Property test: 10 000 random transactions of length 1-50 with one failing index; state hash unchanged and error path begins with Index(i).

### TEST-ARCH-032 — Nested, oversize and `sim.step` transaction rejection

- **Verifies:** AC-ARCH-032.1, AC-ARCH-032.2, AC-ARCH-032.3
- **Method:** Unit tests: nested transaction at index 1 with a counting sub-command; 4097 commands with a state-changing sub-command that must not run; a transaction with a `sim.step` at index 1 (refused with `[Index(1)]`, nothing applied) and the same `sim.step` alone (accepted).

### TEST-ARCH-033 — Timer firing order and boundary

- **Verifies:** AC-ARCH-033.1
- **Method:** Unit test: timers b@100, a@100, c@101 with ticks 99, 100, 101.

### TEST-ARCH-040 — transition never panics

- **Verifies:** AC-ARCH-040.1
- **Method:** Fuzz target: arbitrary bytes into JSON deserialization then transition; the fuzz run is a coordinator stack check with a fixed time budget; zero panics or aborts.

### TEST-ARCH-041 — Err leaves input intact; success bumps epoch and actor id

- **Verifies:** AC-ARCH-040.2, INV-ARCH-007
- **Method:** Property test: 10 000 random (state, envelope) pairs; hash of input before and after; on Ok check epoch +1 and last_command_per_actor.

### TEST-ARCH-042 — Envelope check order

- **Verifies:** AC-ARCH-041.1
- **Method:** Exhaustive test over the 16 subsets of failing checks 1-4 in transition.md §2.1; returned code equals the lowest failing check.

### TEST-ARCH-043 — Precondition checked before dispatch

- **Verifies:** AC-ARCH-042.1
- **Method:** Unit test with a counting handler double; failing and passing preconditions over 100 cases.

### TEST-ARCH-044 — Dry run equals execute and never runs the runner

- **Verifies:** AC-ARCH-044.1, AC-ARCH-044.2, AC-ARCH-048.1, AC-ARCH-074.1
- **Method:** Property test on 10 000 envelopes comparing canonical encodings of DryRun and Execute outputs (effects identical, ADR-0111); counting runner records zero calls for 1000 dry-run envelopes through apply.

### TEST-ARCH-045 — Wake time consistency

- **Verifies:** AC-ARCH-045.1
- **Method:** Property test over random timer_set and timer_clear sequences checking S7 and the count of Timer effects against armed_wake changes.

### TEST-ARCH-046 — Cross-platform determinism of transition

- **Verifies:** AC-ARCH-046.1
- **Method:** Conformance: the corpus of AC-ARCH-046.1 (transition.md), generated from `Seed(0x4549_444F_5652_4101)` with `StreamKey("arch.transition.corpus")`, of 1000 (state, envelope) pairs; canonical output hashes compared on native x86-64, native aarch64 and wasm32.

### TEST-ARCH-047 — Authorization ordering

- **Verifies:** AC-ARCH-047.1
- **Method:** Unit test with a counting handler double: an envelope that is both unauthorized and has a failing precondition returns the authorization error; the precondition and the handler are not reached (transition.md §2.4, ADR-1000).

### TEST-ARCH-050 — query is pure

- **Verifies:** AC-ARCH-050.1, INV-ARCH-008
- **Method:** Property test: 10 000 random (state, request) pairs; state hash before and after; results equal for equal states.

### TEST-ARCH-051 — Status reflects the state

- **Verifies:** AC-ARCH-050.2
- **Method:** Unit test over 100 generated states: quit flag and dirty document list.

### TEST-ARCH-052 — Job query answers and list limits

- **Verifies:** AC-ARCH-051.1, AC-ARCH-051.2
- **Method:** Integration: 100 completed jobs answered by job.get as Done; list limits 0, 1, 1000, 1001.

### TEST-ARCH-053 — Query error shape

- **Verifies:** AC-ARCH-052.1
- **Method:** Round-trip test over every query error code of queries.md: JSON keys equal code, message, path, details.

### TEST-ARCH-054 — Query enum equals the qry: registry

- **Verifies:** AC-ARCH-053.1
- **Method:** Static: the mapped names of `QueryRequest` compared with the `qry:` identifiers of `spec/traceability/registry.json`; archlint ARCH-LINT-019 on the stack tip; zero differences.

### TEST-ARCH-060 — Effect ids are deterministic and unique

- **Verifies:** AC-ARCH-060.1, INV-ARCH-009
- **Method:** Property test over 10 000 random transactions: ids pairwise distinct; repeated run gives equal ids; in-flight set equals expected set.

### TEST-ARCH-061 — Cancelled results ignored

- **Verifies:** AC-ARCH-061.1
- **Method:** Unit test: 1000 cancellations followed by Done results; derived and session encodings unchanged.

### TEST-ARCH-062 — Cancellation status table

- **Verifies:** AC-ARCH-062.1
- **Method:** Exhaustive test over the five JobStatus values for job.cancel and job.progress; covers err:job.not_cancellable and err:job.not_found.

### TEST-ARCH-063 — Step round trip does not change output

- **Verifies:** AC-ARCH-063.1
- **Method:** Replay test: for each JobKind and 100 inputs, run with and without a canonical round trip of JobState after every step; outputs byte-identical.

### TEST-ARCH-064 — Step work budget

- **Verifies:** AC-ARCH-063.2
- **Method:** Perf-regression: record work units reported by each step on the reference workloads of performance/workloads.md (WL-GEN and the workloads of that file that exercise each kind, per AC-ARCH-063.2); none above JOB_STEP_BUDGET_UNITS.

### TEST-ARCH-065 — Output threshold and spill

- **Verifies:** AC-ARCH-065.1
- **Method:** Unit test: outputs of 1 048 576 and 1 048 577 bytes, 100 each; inline and spilled classes as stated, and the blob store holds the spilled bytes under content_hash.

### TEST-ARCH-066 — Hash mismatch rejected

- **Verifies:** AC-ARCH-065.2
- **Method:** Unit test: 1000 random corruptions of inline results; each returns err:effect.result_mismatch and changes no state.

### TEST-ARCH-067 — Lifecycle table rows observed

- **Verifies:** AC-ARCH-066.1, AC-ARCH-066.3
- **Method:** Scripted scenario test driving each row L1 to L9 of effects-jobs.md §3.4 once; the status, effects_in_flight and cancelled_effects membership after each row match the table. Second scenario: one effect of each of the 13 kinds returned by a transition, the in-flight set equals the six result-bearing ids, and one `cmd:effect.result` per id is applied without `err:effect.unknown_effect`.

### TEST-ARCH-068 — Out-of-order results are applied

- **Verifies:** AC-ARCH-066.2, AC-ARCH-077.1, AC-ARCH-077.2
- **Method:** Property test: 1000 jobs started, results applied in a random permutation of completion order with system actor ids; every job reaches Done, every derived entry is present, and no err:app.stale_command_id is returned (100 permutations). Unit part: a result and a tick under `system` are applied, and the same two commands under agent, `cli`, `sdk` and unknown actors return err:permission.denied.

### TEST-ARCH-069 — Missing input fails before start

- **Verifies:** AC-ARCH-067.1
- **Method:** Unit test: a ByHash input absent from the blob source yields err:job.input_missing with details.hash; the start counter stays at 0; 100 cases.

### TEST-ARCH-070 — Single writer

- **Verifies:** AC-ARCH-070.1, AC-ARCH-013.1
- **Method:** Static analysis: archlint ARCH-LINT-012 over the workspace; zero writes to session or app state outside transition and Runtime::apply.

### TEST-ARCH-071 — Arrival order preserved

- **Verifies:** AC-ARCH-071.1
- **Method:** Property test: 10 000 random interleavings of three producers; applied command ids equal inbox order.

### TEST-ARCH-072 — Frame ordering in the native loop

- **Verifies:** AC-ARCH-071.2
- **Method:** UI-interaction test with a headless frame driver over 1000 frames; a widget command from frame N is applied before frame N+1 builds.

### TEST-ARCH-073 — Rejections do not enter diag

- **Verifies:** AC-ARCH-072.1
- **Method:** Unit test: 1000 rejected envelopes; diag.records length and derived hash unchanged.

### TEST-ARCH-171 — Create routes before the replica is set

- **Verifies:** AC-ARCH-072.2
- **Method:** Unit test: the window of `app.init` with `replica` `None`; each create route (a New project submit, a New sprite submit with and without an open document, a layer `+` click) yields `LogWrite(err:app.replica_missing)` and the window is equal to the window before the step; then one `Started` event and the same routes succeed.

### TEST-ARCH-074 — Native wake accuracy

- **Verifies:** AC-ARCH-073.1
- **Method:** Perf-regression on the native reference host: 1000 wakes armed 100 ms ahead; measured delivery times recorded; pass if 99 percent lie in [t, t+2 ms] and none is earlier than t (zero early deliveries), as AC-ARCH-073.1 and the timer contract of runtime.md §5 state.

### TEST-ARCH-075 — Apply does not block on jobs

- **Verifies:** AC-ARCH-075.1, AC-ARCH-075.2, AC-ARCH-075.3, AC-ARCH-075.4
- **Method:** Integration test: a runner that hands each job to a pool whose job never completes; 1000 subsequent envelopes still apply (run returns after handing off each job, ordering rule 2). Unit check of AC-ARCH-075.2 and AC-ARCH-075.3: the `Started` step on `app.init` opens a 64 x 64 sprite and issues no command that touches a disk, and the New sprite form defaults to 64 x 64. Unit check of AC-ARCH-075.4: the first bind of a document fits the view once the window size is known, in either order of `Started` and `Resized`, and a re-activation keeps zoom and pan.

### TEST-ARCH-076 — Replay reproduces the state

- **Verifies:** INV-ARCH-010
- **Method:** Replay test: a recorded envelope log replayed from the initial state yields the same final canonical hash.

### TEST-ARCH-077 — Effect ordering and executor faults

- **Verifies:** AC-ARCH-076.1, AC-ARCH-076.2
- **Method:** Unit tests with a recording runner: 1000 random effect lists whose synchronous effects are observed in list order, whose job effects start in list order and whose CancelJob follows the earlier jobs; and an executor that panics on native yields err:effect.executor_fault with no state change beyond the in-flight removal (100 of 100 injected faults).

### TEST-ARCH-078 — Browser wake accuracy

- **Verifies:** AC-ARCH-073.2
- **Method:** Perf-regression on the browser reference configuration: 1000 wakes armed 100 ms ahead; none earlier than t (zero early deliveries); 99 percent within [t, t+10 ms] (the 4 ms nested-timer clamp of runtime.md §5 plus margin), as AC-ARCH-073.2 states.

### TEST-ARCH-079 — Headless wake accuracy

- **Verifies:** AC-ARCH-073.3
- **Method:** Perf-regression on the headless reference host with the tolerances of AC-ARCH-073.1.

### TEST-ARCH-080 — Events in effect order

- **Verifies:** AC-ARCH-080.1, INV-ARCH-011
- **Method:** Property test: 10 000 random command sequences; subscriber received list equals emitted list; no overflow in this test.

### TEST-ARCH-081 — Lagged count is exact

- **Verifies:** AC-ARCH-081.1
- **Method:** Unit test: 1030 events to an unread subscriber; first read is Lagged{6}; next read is the 7th event; 100 trials.

### TEST-ARCH-082 — Owned event vocabulary closed

- **Verifies:** AC-ARCH-082.1
- **Method:** Static test: archlint ARCH-LINT-022 over the workspace specifications against the table of domain-events.md §7.

### TEST-ARCH-083 — Inbox bound and refusal

- **Verifies:** AC-ARCH-078.1, AC-ARCH-077.3
- **Method:** Unit test: 1024 host submissions pending; the 1025th returns Outcome::Rejected(err:app.inbox_full) with details.limit 1024; no pending input is lost; system inputs submitted in the same period are all applied. Envelope part: actor `system` from a host, `id == 0` and an invalid replica each return err:app.invalid_envelope with the field `actor`, `id` and `replica`, and state is unchanged.

### TEST-ARCH-084 — Browser fault validation

- **Verifies:** AC-ARCH-079.1
- **Method:** Unit test in the browser build's harness: 100 injected malformed executor outputs each become an EffectResult failure (err:effect.executor_fault) and none reaches apply as a panic.

### TEST-ARCH-085 — Effect result errors

- **Verifies:** AC-ARCH-124.1
- **Method:** Unit tests: a result for an id in neither set returns err:effect.unknown_effect (L9); an outcome variant that does not match the effect kind returns err:effect.invalid_result; both leave state unchanged. Covers the codes of effects-jobs.md §6 and runtime.md §3.

### TEST-ARCH-086 — Job step and progress errors

- **Verifies:** AC-ARCH-124.1
- **Method:** Unit tests: a step returning JobError yields err:job.step_failed with details job and inner_code (the job becomes Failed); a job charged more than TOOL_FUEL_MAX for a synchronous call yields err:job.fuel_exhausted with details charged and budget (TEST-ARCH-166); cmd:job.progress with done > total > 0 returns err:job.invalid_progress with details done and total.

### TEST-ARCH-087 — Job table limits

- **Verifies:** AC-ARCH-124.1
- **Method:** Unit tests: JOB_RECORDS_MAX records with none finished returns err:job.table_full with details limit and actual; 64 active jobs for one actor makes the 65th return err:job.table_full.

### TEST-ARCH-088 — Key validation errors

- **Verifies:** AC-ARCH-124.1
- **Method:** Unit tests (the codes `err:diag.invalid_record` and `err:app.host_stopped` are produced by TEST-ARCH-141 and TEST-ARCH-142): an app.timer_set key that is invalid returns err:app.timer_key_invalid; StreamKey::new on the empty string, on 257 bytes and on a string containing NUL each returns err:app.invalid_stream_key with details len.

### TEST-ARCH-089 — Core line coverage

- **Verifies:** AC-ARCH-124.2
- **Method:** Coverage run by VER over the unit and conformance tests of eidovra-core on the stack tip; line coverage 100 percent; branch coverage and any exclusions reported in the stack output.

### TEST-ARCH-090 — Store entries immutable and content keyed

- **Verifies:** AC-ARCH-090.1
- **Method:** Property test: 10 000 random inputs, double insertion equals single insertion by canonical hash.

### TEST-ARCH-091 — Budget invariant and pinned inputs under random use

- **Verifies:** AC-ARCH-091.1, AC-ARCH-091.2, AC-ARCH-091.3
- **Method:** Unit part: a spilled output of 8 192 bytes under `max_bytes = 4 096` is refused, the derived store is unchanged and the owner handler receives it once (100 cases). Property test over the TEST-ARCH-012 sequences: no transition leaves total_bytes above max_bytes except refused insertions; and a full store with a pinned oldest entry evicts others and never the pinned one, and a store whose entries are all pinned refuses the insertion (1000 cases).

### TEST-ARCH-092 — Deterministic eviction

- **Verifies:** AC-ARCH-092.1
- **Method:** Conformance: 1000 random stores with forced eviction; removed-key sequences compared between native and wasm; and a step test that after each transition of the TEST-ARCH-012 sequences `derived.epoch == session.epoch` (transition.md §2 step 6) and that two stores with equal contents but different `last_used_epoch` evict by `(last_used_epoch, key)`.

### TEST-ARCH-093 — Unchanged input is a cache hit

- **Verifies:** AC-ARCH-093.1
- **Method:** Integration: same generator request twice; job pool step count is zero on the second run, over 100 requests.

### TEST-ARCH-094 — Diagnostic ring trimming and sequence numbers

- **Verifies:** AC-ARCH-094.1, AC-ARCH-094.2
- **Method:** Unit tests: 1030 appends into capacity 1024; clear then 10 appends with sequence checks.

### TEST-ARCH-095 — Diagnostic query limits

- **Verifies:** AC-ARCH-095.1
- **Method:** Unit test: limits 0, 1, 1024, 1025 (err:diag.invalid_limit for 0 and 1025 with details max 1024).

### TEST-ARCH-100 — Seed derivation matches the algorithm

- **Verifies:** AC-ARCH-100.1
- **Method:** Conformance: the 20 reference (seed, key) pairs of AC-ARCH-100.1 in `crates/eidovra-seed/tests/vectors.rs` compared with the committed values, which an independent BLAKE3 derive-key implementation and a second implementation of seeds.md §1 produced.

### TEST-ARCH-101 — Key independence and counter-draw range

- **Verifies:** AC-ARCH-100.2, AC-ARCH-101.1
- **Method:** Property tests: 10 000 seeds with keys a, b, ab pairwise distinct; 1 000 000 (seed, index) pairs with range and formula checks.

### TEST-ARCH-102 — SplitMix64 reference outputs

- **Verifies:** AC-ARCH-101.2
- **Method:** Conformance: draw_u64(Seed(0), i) for i in 1..=16 compared with the published SplitMix64 outputs k = 1..16 as stated in AC-ARCH-101.2; index 0 checked to return 0.

### TEST-ARCH-110 — Lint configuration rejects violations

- **Verifies:** AC-ARCH-110.3
- **Method:** Integration: fixture crate with one unwrap, one HashMap and one f64::sin in a core crate; cargo clippy must report three denials and exit non-zero.

### TEST-ARCH-111 — Disallowed lists enforced

- **Verifies:** AC-ARCH-111.1
- **Method:** Integration: fixture crate with one use per entry of enforcement-lints §2.1 (35) and §2.2 (47); one diagnostic per entry, 82 in total.

### TEST-ARCH-112 — Forbidden crates refused by deny

- **Verifies:** AC-ARCH-112.1
- **Method:** Static: cargo deny check bans passes on the tip and fails on a fixture adding rand to eidovra-core (the fixture copy of the manifest, enforcement-lints §5).

### TEST-ARCH-113 — Lint tables and canonical clippy.toml inherited

- **Verifies:** AC-ARCH-110.1, AC-ARCH-110.2
- **Method:** Static: archlint ARCH-LINT-027 (every member has `[lints] workspace = true`) and ARCH-LINT-028 (each of the 27 core clippy.toml files is byte-identical to enforcement-lints §2.3) on the stack tip.

### TEST-ARCH-120 — Archlint self-test

- **Verifies:** AC-ARCH-120.1
- **Method:** Unit: eidovra-archlint --self-test over 68 fixtures (the 56 rule fixtures, violating and passing, of archlint.md §4 and the 12 named fixtures of archlint.md §4.1, including ARCH-LINT-019/host-answered-* and ARCH-LINT-022/cross-area-emitter-*); expected diagnostics compared.

### TEST-ARCH-121 — Rule table completeness

- **Verifies:** AC-ARCH-120.2
- **Method:** Static: the fixture directory names compared with the rule IDs of archlint.md §3 and with the 12 named fixture directories of archlint.md §4.1; zero differences in both comparisons.

### TEST-ARCH-122 — Archlint on the stack tip

- **Verifies:** AC-ARCH-121.1
- **Method:** Static: eidovra-archlint --workspace . on the integrated tree; exit code 0 required.

### TEST-ARCH-130 — Static registries are sorted and unique

- **Verifies:** AC-ARCH-125.1
- **Method:** Static: the name lists of `WAKE_SOURCES`, `TICK_SUBSCRIBERS` and `POST_TRANSITION_STEPS` read from their source and compared with their sorted, deduplicated form.

### TEST-ARCH-131 — Emitted core agrees with the Noema reference machine

- **Verifies:** AC-ARCH-046.1
- **Method:** Conformance (ADR-0015): `eidovra-conformance` runs the emitted Rust `transition` and `query` of every core crate, and the Noema reference machine, on the same corpus of AC-ARCH-046.1, and compares the canonical encodings of states and effect lists. Zero differences on the stack tip.

### TEST-ARCH-132 — Effect kind mapping

- **Verifies:** AC-ARCH-068.1
- **Method:** Unit test: one value per `Effect` variant and per `ClipboardRequest` variant; `effect_kind` returns the kind of §2.1, and the table is compared between native and browser test builds.

### TEST-ARCH-123 — Archlint fails closed

- **Verifies:** AC-ARCH-122.1, INV-ARCH-015
- **Method:** Unit: the fixtures `exit-2/syntax-error`, `exit-2/missing-manifest` and `exit-2/unreadable-file` of archlint.md §4.1 each exit 2; none exits 0.

### TEST-ARCH-133 — Session view commands change only their field

- **Verifies:** AC-ARCH-015.1
- **Method:** Property test: for each of `cmd:onion.set`, `cmd:frame.play`, `cmd:frame.stop`, `cmd:frame.seek` and `cmd:tilemap.set_edit_mode`, 1000 random valid payloads on random states; compare the canonical encodings of `project`, `ui` and every part of `session` other than the named `DocumentView` field (for `cmd:tilemap.set_edit_mode` the two fields `tile_edit` and `tileset_edit`), `epoch`, `last_command_per_actor` and the wake fields. Zero differences.

### TEST-ARCH-134 — Stale base revision leaves the job result unapplied

- **Verifies:** AC-ARCH-069.1
- **Method:** Unit and property test: 1000 jobs with a base revision advanced by one revision before their result arrives, and 1000 with the base still the head; check the status, the absence of a derived entry and the byte identity of `project` for the stale cases, and the application of the result for the current cases.

### TEST-ARCH-135 — Withdrawal of one owner's wake does not clear another's

- **Verifies:** AC-ARCH-126.1
- **Method:** Property test: 10 000 random sequences of `anim.play`, `anim.pause` and `anim.stop` interleaved with the contribution of a second test `WakeSource`; after each step, `armed_wake` equals the minimum of the remaining contributions, and no `TimerRequest::Cancel` is emitted while a contribution is `Some`.

### TEST-ARCH-136 — Selection and the live simulation are per actor

- **Verifies:** AC-ARCH-128.1, AC-ARCH-128.2
- **Method:** Property test over 1000 random interleavings of `selection.*` and `sim.*` commands from two actors on one document: each actor's `SelectionSet` equals the set obtained by applying only its own commands to an empty set, the other actor's entry is byte-identical across each command, closing the document leaves no `selection` key for it, and `sim` holds exactly the keys of the actors between their `sim.init` and `sim.stop`.

### TEST-ARCH-139 — Closed-document expiry and tiled mode

- **Verifies:** AC-ARCH-129.1, AC-ARCH-129.2
- **Method:** Property test: 200 generated sequences of `document.close` and `app.tick` for each retention value in {0, 1, 15, 1440}; after each tick the expiry rule S17 holds, the list stays within 16 records and a replay of the envelope log equals the original state; for 200 generated documents a changed `tiled_mode` leaves every derived key, export byte and golden render byte unchanged, and closing removes the entries.

### TEST-ARCH-137 — Derived output hash is verified on lookup

- **Verifies:** AC-ARCH-127.1, AC-ARCH-127.2
- **Method:** Property test: 1000 stored outputs with one flipped byte under an unchanged key yield `MemoDecision::Corrupt`, `store_discard`, one `store.derived_corrupt` diagnostic and a recomputed output equal to the original, with the canonical hash of `project` unchanged; and 10 000 writer-built entries verify and give `Hit`, while a changed `output_hash` field alone fails `verify_entry`.

### TEST-ARCH-138 — Job id vectors

- **Verifies:** AC-ARCH-060.2, AC-ARCH-093.2
- **Method:** Conformance test: for 1000 fixed `EffectId` values, `derive_job_id` equals the vector produced by the construction of ADR-0145 with the context `eidovra.job-id.v1` and the material `b"job" || canonical(effect)`, checked against the pinned `blake3` crate's `derive_key`; the origin bit is set and the text form has the prefix `job_`. Second part: `memo_key` for the two rows of `V-CACHE-KEY` equals the key in `vectors/cache-key.tsv`, which the command `conformance vectors cache-key` writes from the emitted core.

### TEST-ARCH-140 — Effect owner table is complete

- **Verifies:** AC-ARCH-064.1
- **Method:** Static: count the rows of the table of effects-jobs.md §1.1 and compare with the 15 variants of `Effect` (equal, 15; ADR-1602), and check that each row names exactly one area code of identifiers.md §1; zero differences.

### TEST-ARCH-141 — Diagnostic record validation

- **Verifies:** AC-ARCH-124.1
- **Method:** Unit test: `cmd:diag.record` with an empty `message`, a 513-byte `message`, an empty `source`, a 33-byte `source` and a `source` that does not match `[a-z][a-z0-9_]{0,31}` each returns `err:diag.invalid_record` with `details.field` (`message` or `source`) and `details.limit` (512 or 32), and leaves the ring unchanged.

### TEST-ARCH-142 — Dropped reply channel

- **Verifies:** AC-ARCH-124.1
- **Method:** Unit test: a `ReplyTo` is dropped before the runtime replies (the host stops); the waiting submitter observes `Outcome::Rejected(err:app.host_stopped)` with no details (commands.md §4.1, runtime.md §1.2).

## Fixture coverage

The archlint fixture pairs of [archlint.md](archlint.md) §4 are verified by TEST-ARCH-120 and TEST-ARCH-121; the lint fixtures of [enforcement-lints.md](enforcement-lints.md) by TEST-ARCH-110 and TEST-ARCH-111.

## Coverage of ids

| Range | Owner document | Subject |
|---|---|---|
| TEST-ARCH-001 to 006 | crate-graph.md, archlint.md | workspace and graph |
| TEST-ARCH-010 to 016 | state-model.md, incremental-computation.md | layers and store |
| TEST-ARCH-020 to 022 | commands.md | command shape |
| TEST-ARCH-030 to 047 | transition.md | transition |
| TEST-ARCH-050 to 054 | queries.md | queries |
| TEST-ARCH-060 to 069 | effects-jobs.md | effects and jobs |
| TEST-ARCH-133 | state-model.md | session view commands (REQ-ARCH-015) |
| TEST-ARCH-134 | effects-jobs.md | base revision guard (REQ-ARCH-069) |
| TEST-ARCH-135 | state-model.md | wake contributions (REQ-ARCH-126) |
| TEST-ARCH-136 | state-model.md | selection and simulation per actor (REQ-ARCH-128) |
| TEST-ARCH-137 | incremental-computation.md | derived output hash (REQ-ARCH-127) |
| TEST-ARCH-139 | state-model.md, commands.md | closed-document expiry and tiled mode (REQ-ARCH-129) |
| TEST-ARCH-140 | effects-jobs.md | effect owner table (REQ-ARCH-064) |
| TEST-ARCH-141, 142 | diagnostics.md, runtime.md | error codes without another test (REQ-ARCH-124) |
| TEST-ARCH-138 | effects-jobs.md, ADR-0145 | job id vectors |
| TEST-ARCH-070 to 084 | runtime.md | runtime |
| TEST-ARCH-080 to 082 | domain-events.md | events |
| TEST-ARCH-085 to 089 | effects-jobs, runtime, seeds, state-model | error codes and coverage (REQ-ARCH-124) |
| TEST-ARCH-090 to 095 | incremental-computation.md, diagnostics.md | derived store and diagnostics |
| TEST-ARCH-100 to 102 | seeds.md | seeds |
| TEST-ARCH-110 to 113 | enforcement-lints.md | lints |
| TEST-ARCH-130 | runtime.md, ADR-0116 | static registries |
| TEST-ARCH-131 to 132 | transition.md, effects-jobs.md, ADR-0015 | Noema agreement and effect kinds |
| TEST-ARCH-120 to 123 | archlint.md | archlint |
| TEST-ARCH-160 to 170 | gates-requirements.md | project gate, effect egress, historic inputs, step errors, host-answered queries, start-up input, job time and fuel, event emission, receipts, owner functions, off-frame turn of large transactions |
