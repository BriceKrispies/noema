# Test tiers, budgets and CI gates

Owner: VER. Subsystem index: [index.md](index.md). The routine tier is kept small and fast so that
every stack can run it; everything heavy is a separate tier that runs once per stack, on the
coordinator, never per change.

## 1. Tiers

| Tier | Selected by | Contents | Who runs it |
|---|---|---|---|
| `static` | always | `cargo fmt --check`, `cargo check --workspace`, `cargo clippy --workspace --all-targets -- -D warnings`, `eidovra-archlint`, `cargo deny check`, `cargo vet --locked` (every dependency audited or exempted), `python tools/specval.py --check` | Any agent for the files it touched (cheap checks only) and the coordinator on every stack |

The Rust-level checks of the `static` tier (clippy, `eidovra-archlint`) run on the trusted runtime and on
the code emitted by Noema, as regression checks. Purity, totality and the absence of hidden state of the
functional core are discharged by Noema's kernel when each definition is committed, and VER cites that
evidence through the Noema audit record of the stack tip (ADR-0015, ADR-1108 item 4). They are not
re-derived here.
| `routine` | default `cargo test --workspace` with no feature | Every test not gated by `heavy`, and the routine static-analysis checks of data, manifests and reviews (TEST-VER-013, TEST-VER-065) | Coordinator, on every stack tip |
| `heavy` | `cargo test --workspace --features heavy` | Every test, including the `heavy`-gated ones; property tests at 10 000 cases; full exhaustive domains; full corpus; full golden set and full regeneration; full UI and MCP suites | Coordinator, once per stack |
| `conformance` | `conformance run` on each native runner, and `wasm-pack test --headless --chrome` and `--firefox` for the wasm conformance test in the integration binary of `eidovra-conformance` | The replay corpus on every `PlatformId` of replay-conformance.md §5; export hashes; the Noema reference-machine agreement run of ADR-1108 | Coordinator, once per stack, on each registered runner |
| `wasm` | `wasm-pack test --headless --chrome` and `--firefox` on the wasm-capable test crates | Wasm tests other than conformance | Coordinator, once per stack |
| `fuzz-smoke` | `cargo +nightly fuzz run <target> -- -max_total_time=60 -rss_limit_mb=2048` for each target in [fuzzing.md](fuzzing.md) §2 | Bounded fuzz run on Linux x86-64 | Coordinator, once per stack |
| `coverage` | `cargo +nightly llvm-cov --branch --workspace --features heavy` on core crates | Coverage report and exclusion check | Coordinator, once per stack |
| `mutants` | `cargo mutants --in-diff <stack-base-diff>` on core crates | Mutation run restricted to changed lines | Coordinator, once per stack |
| `perf` | `eidovra-bench` harness (PERF); output and cache checks of [performance.md](performance.md) | Fixed workloads under PERF's protocol | Coordinator, once per performance round |
| `review` | Subjective rubric and records; see [golden-snapshot-subjective.md](golden-snapshot-subjective.md) | Human visual judgement | Human reviewer, once per round |

The `heavy` feature is the only switch between routine and heavy. Each test function is either
unconditional (routine) or annotated `#[cfg(feature = "heavy")]` (heavy only). There is no
third kind. A test that is heavy by cost is gated; a test that is routine is never gated.

Tests of the `conformance` tier and the `wasm` tier are not `#[test]` functions of the routine suite:
the native conformance runner is a `[[bin]]` tool and the wasm conformance test is compiled into the
integration test binary under `cfg(target_arch = "wasm32")`.

### 1.1 Test binary layout per crate

A crate has at most three test binaries. A test binary is a `[[test]]` target or the library unit-test
target; `[[bin]]` tool targets (the conformance runner, the traceability binary, the performance harness) are
not test binaries and are not counted.

1. The library unit-test target (`#[cfg(test)]` modules in `src/`).
2. `tests/integration/main.rs`, with `mod` declarations for integration tests, including the wasm
   conformance test under `cfg(target_arch = "wasm32")`.
3. `tests/properties/main.rs`, with `mod` declarations for the `exhaustive` tests of the crate. The random-input
   tests of the `property`, `numerical` and `round-trip` kinds live in `eidovra-conformance` (test-kinds-tooling.md
   §3 rule 1), so no other crate has this binary for them.

`eidovra-conformance` therefore has exactly three test binaries, and its `[[bin]]` tools are outside
the count. A crate that needs more than three test binaries is a deficiency against this file.

## 2. Budgets

All budgets are measured on the reference runner (the performance-reference machine that PLAT and
PERF name), on a warm build cache, with the stated parallelism.

| Budget | Limit | Measured as | Rationale |
|---|---|---|---|
| Routine test execution | ≤ 120 s | Wall time of the `cargo test --workspace` execution phase, compilation excluded | The owner requires a fast routine suite; a suite over two minutes is not run by people or agents |
| Routine test count per crate | ≤ 400 hand-written test functions | Count of `#[test]` functions reported by `cargo test -- --list` that are not in the `generated_commands` module of `eidovra-conformance` | Keeps the suite reviewable; a larger crate splits its tests by subject, not by count |
| Generated test functions | one per registry command for each of TEST-VER-019 and TEST-VER-020, and one per `ToolContract` for TEST-VER-021, all in `eidovra-conformance` module `generated_commands` | Sum of the `functions` of the `GeneratedCheckList` of command-conformance and ui-mcp-tests (traceability.md §1), equal to the count of `#[test]` functions in that module | The generator emits one function per command and test id (command-conformance.md §2), so the count follows the registry and is excluded from the cap above |
| Heavy test execution | ≤ 1800 s | Wall time of `cargo test --workspace --features heavy` execution phase | One heavy run per stack; the limit bounds the coordinator's stack verification |
| Build jobs | ≤ 4 | `CARGO_BUILD_JOBS` | Bounds the machine during a stack |
| Test threads | ≤ 4 | `RUST_TEST_THREADS` | Same bound for the execution phase |
| Test process memory | ≤ 4 GiB per test binary | Process working-set limit through a Job Object or `ulimit -v` in CI | Tests that exceed it fail rather than starve the machine |
| Fuzz process memory | ≤ 2048 MiB | libFuzzer `-rss_limit_mb=2048` | See [fuzzing.md](fuzzing.md) |
| Fuzz smoke per target | 60 s | libFuzzer `-max_total_time=60` | Stack-bounded smoke; campaigns are separate |
| Perf runs per whole-run criterion | Exactly 3N runs for a criterion with `n = N`, in three run sets; three harness runs for an event benchmark | Count of `samples` per `RunRecord` of the run log, one record per run set (AC-VER-017.10) | ADR-1080 makes the verdict the median over three run sets; the G6 budget counts them |
| Test data size | ≤ 64 MiB total under test data directories | Sum of file sizes in the directories named in [test-data.md](test-data.md) §1 | Repository size |

## 3. CI gates

A gate is a set of tiers that must pass for a stack to be accepted. Failing output identifies the
gate, the test ids and the artifacts. A test in a gate has one of the states of `type:TestState`
([types.md](types.md)); the gate passes only when every test it includes is `Passed`, or is `Skipped`
on a condition the gate names.

| Gate | Tiers | When | Blocks |
|---|---|---|---|
| G1 `static` | `static`, and the static-analysis checks of the static tier | Every change by its agent; every stack | Any change, and the stack |
| G2 `routine` | `routine`, including the routine data and review checks (TEST-VER-013, TEST-VER-065) | Every stack | Stack acceptance |
| G3 `full` | `heavy`, `conformance` (every registered `PlatformId` runner and the agreement run of ADR-1108), `wasm`, `ui` (in `heavy`), `mcp` transport (in `heavy`) | Every stack tip on the integration line | Stack acceptance |
| G4 `fuzz` | `fuzz-smoke` | Every stack tip | Stack acceptance |
| G5 `quality` | `coverage`, `mutants` | Every stack tip | Stack acceptance on the rules of [coverage-mutation.md](coverage-mutation.md) |
| G6 `perf` | `perf` | Performance round | Round landing when a rule of [performance.md](performance.md) fails |
| G7 `review` | `review` | Round | Round landing when the rubric fails |

Rules for the gates:

1. A platform whose runner is not available is recorded as `not run` in G3, and G3 fails. No gate
   accepts a missing platform.
2. A `Skipped` test is accepted only where the gate names the condition: the GPU preview tests on a
   machine whose probe reports no adapter (golden-snapshot-subjective.md §10). On any other machine a
   skip fails the gate.
3. Each static-analysis check of this file runs in G1 (the static tier) or in G2 (the routine tier), as
   the table above states; a check that is not in either tier does not exist.

Agents never run G2 to G7. This follows the owner's stacked-testing rule: tests run once on the
stack, by the coordinator.

## 4. Requirements

### REQ-VER-002 — Tiers, budgets and gates are fixed and separate

- **Statement:** Every test belongs to the routine tier or the heavy tier by the `heavy` feature alone; the routine tier fits its budget on the reference runner; heavy, conformance, wasm, fuzz, coverage, mutation, performance and review runs are separate gates that the coordinator runs once per stack or round.
- **Priority:** must

#### AC-VER-002.1 — Routine execution fits its budget

- **Criterion:** On the reference runner with a warm build cache and `RUST_TEST_THREADS=4`, the execution phase of `cargo test --workspace` completes in at most 120 s wall time, and the measured value is recorded in the test report.
- **Verification:** perf-regression
- **Class:** exact

```test
kind := perf_regression.
workload := "cargo test --workspace, execution phase, warm build cache, RUST_TEST_THREADS=4".
hardware := "HW-A".
percentile := 100.
threshold := [bound(execution_wall_time_s, 120)].
expect := [ver.recorded_in_test_report(execution_wall_time_s)].
```

#### AC-VER-002.2 — Every test has exactly one tier

- **Criterion:** For every `#[test]` in the workspace, the test is either unconditional or carries `#[cfg(feature = "heavy")]`; a `#[test]` with any other `cfg` or `ignore` attribute is reported by the tier check and fails G2; the check reports zero such tests at the stack tip.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(T, test_function,
        holds((\+ ver.has_other_cfg(T)) and (\+ ver.has_ignore(T))))
    & all(T, test_function,
        holds(ver.has_other_cfg(T) or ver.has_ignore(T))
        => holds(ver.reported_by_tier_check(T) and ver.gate_fails("G2")))
    & holds(array.len(ver.stack_tip_tests_with_other_cfg_or_ignore()) == 0).
evidence := [static("every test attribute in the workspace"), static("the tier check"), concrete].
```

#### AC-VER-002.3 — Heavy is a superset of routine

- **Criterion:** The set of test names listed by `cargo test --workspace -- --list` with the `heavy` feature contains every name listed without it; the difference is only tests gated by `heavy`.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(N, test_name,
        holds(ver.is_listed(N, Routine())) => holds(ver.is_listed(N, Heavy())))
    & all(N, test_name,
        holds(ver.is_listed(N, Heavy()) and (\+ ver.is_listed(N, Routine()))) => holds(ver.is_gated_by_heavy(N))).
evidence := [static("cargo test --workspace -- --list with and without the heavy feature"), static("cargo test --workspace -- --list with and without the heavy feature")].
```

#### AC-VER-002.4 — Heavy and wasm runs are coordinator checks only

- **Criterion:** Each change's agent session runs only the `static` tier; the stack record names the coordinator run of G2 to G7 for the stack tip, and an agent record that reports a heavy, conformance, wasm, fuzz, coverage, mutation or perf run in its own session is refused.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["the reviewer reads the record of each change agent session", "the reviewer reads the stack record for the stack tip", "the reviewer refuses an agent record that reports a heavy, conformance, wasm, fuzz, coverage, mutation or perf run"].
expect := [ver.tiers_run_in_session(Session) == ["static"], ver.coordinator_runs_named(StackRecord) == ["G2", "G3", "G4", "G5", "G6", "G7"], ver.is_refused(AgentRecord) == ver.reports_non_static_run(AgentRecord)].
```

#### AC-VER-002.5 — Concurrency is capped

- **Criterion:** The CI configuration sets `CARGO_BUILD_JOBS` to at most 4 and `RUST_TEST_THREADS` to at most 4 for every gate, and the configuration check fails any gate that omits either variable.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(G, ci_gate,
        holds(ver.ci_sets(G, "CARGO_BUILD_JOBS") and ver.ci_value(G, "CARGO_BUILD_JOBS") =< 4
              and ver.ci_sets(G, "RUST_TEST_THREADS") and ver.ci_value(G, "RUST_TEST_THREADS") =< 4))
    & all(G, ci_gate,
        holds((\+ ver.ci_sets(G, "CARGO_BUILD_JOBS")) or (\+ ver.ci_sets(G, "RUST_TEST_THREADS")))
        => holds(ver.configuration_check_fails(G))).
evidence := [static("the CI configuration of every gate"), static("the configuration check")].
```

#### AC-VER-002.6 — At most three test binaries per crate

- **Criterion:** Each crate under `crates/` has at most three test binaries as §1.1 defines, counted as the library unit target plus the `[[test]]` targets, verified by listing the `[[test]]` targets and the library unit target from `cargo metadata`; `[[bin]]` tool targets are not counted. A fourth test binary fails G1.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(K, crate_under_crates,
        holds(ver.lib_unit_target_count(K) + ver.test_target_count(K) =< 3))
    & all(K, crate_under_crates,
        holds(ver.lib_unit_target_count(K) + ver.test_target_count(K) > 3) => holds(ver.gate_fails("G1"))).
evidence := [static("cargo metadata of each crate under crates/"), static("cargo metadata of each crate under crates/")].
```

#### AC-VER-002.7 — An unaudited or unexempted dependency fails the static tier

- **Criterion:** The static tier runs `cargo vet --locked` and `cargo deny check`, and a stack whose lock file holds a dependency that `cargo vet` reports as neither audited nor exempted is refused at gate G1, in 100 % of seeded lock files (one with an unaudited dependency and one with an unexempted dependency, each refused); the static check names the dependency and the gate. The tier's commands are named in §1 and in test-kinds-tooling.md §1 and §2.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(ver.tier_runs("static", "cargo vet --locked") and ver.tier_runs("static", "cargo deny check"))
    & all(L, seeded_lock_file,
        holds(ver.refusal(L) == Refused("G1", ver.seeded_dependency(L))))
    & all(D, command_naming_section,
        holds(ver.section_names(D, "cargo vet --locked") and ver.section_names(D, "cargo deny check"))).
evidence := [static("the static tier commands of section 1"), sampled(gen.SeededLockFile, 2), static("tiers-ci.md section 1 and test-kinds-tooling.md sections 1 and 2")].
```
