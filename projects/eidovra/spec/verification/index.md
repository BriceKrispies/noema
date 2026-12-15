# Verification (VER): test architecture, property and conformance testing, formal correctness

Owner area: VER. Identifier range: `REQ-VER-001`–`999`, `INV-VER-001`–`999`, `TEST-VER-*`, ADR range
`1100`–`1149` (ADR-1100 to ADR-1112 are used here). Binding background: [contracts.md](../architecture/contracts.md)
(highest authority), [identifiers.md](../traceability/identifiers.md) (identifier syntax, method
list), [glossary-core.md](../architecture/glossary-core.md), and brief sections 2, 19 and 23 of
[source-brief.md](../requirements/source-brief.md).

Documents of this subsystem:

| Document | Covers |
|---|---|
| [test-kinds-tooling.md](test-kinds-tooling.md) | The 17 methods mapped to tools, crate locations and tiers; pinned tool properties |
| [tiers-ci.md](tiers-ci.md) | Routine and heavy tiers, the `heavy` feature rule, budgets, binary limits, gates G1 to G7 |
| [property-exhaustive.md](property-exhaustive.md) | Property configuration, seeds, finite-domain rule and budgets, round-trip tests |
| [numerics.md](numerics.md) | Tolerance classes, `within`, ULP distance, default tolerances, stability sweeps |
| [replay-conformance.md](replay-conformance.md) | Replay logs, replay algorithm, corpus, native and browser conformance reports |
| [golden-snapshot-subjective.md](golden-snapshot-subjective.md) | Golden records and comparison, snapshots, the six-item rubric, review records |
| [test-data.md](test-data.md) | Data locations, provenance, hashes and size limits, path confinement |
| [fuzzing.md](fuzzing.md) | 30 fuzz targets (24 decoder targets bijective with the registry entry points, 6 function and text targets), with oracles, sanitizer, Linux runs, memory limit, crash regressions |
| [command-conformance.md](command-conformance.md) | Generated per-command suite: fixtures, errors, undo, boundary payloads |
| [ui-mcp-tests.md](ui-mcp-tests.md) | `egui_kittest` surface tests; MCP contract tests and transports |
| [e2e.md](e2e.md) | End-to-end scenarios: the capability inventory, one scripted human-driven scenario per capability, checks, evidence, the runner |
| [performance.md](performance.md) | Output checks, the regression decision's output step, GPU frame checks and cache checks; the protocol and statistics are PERF's |
| [coverage-mutation.md](coverage-mutation.md) | Line and branch gate over 22 core crates, exclusion register, mutation score |
| [property-catalogue.md](property-catalogue.md) | Property catalogue for foundation and domain subsystems |
| [traceability.md](traceability.md) | Method compatibility, two-stage check, traceability report |
| [invariants.md](invariants.md) | INV-VER-001 to INV-VER-009 |
| [types.md](types.md) | Every type owned by VER, with its Rust definition |
| [tests.md](tests.md) | Every `TEST-VER-*` with `Verifies` and `Method` |
| [tests-catalogue.md](tests-catalogue.md) | `TEST-VER-071` to `TEST-VER-081`: runner tests of the property catalogue |
| [tests-prd.md](tests-prd.md), [tests-prd-surfaces.md](tests-prd-surfaces.md) | `TEST-VER-083` to `TEST-VER-130`: runner tests of the product-level criteria `AC-PRD-*` (ruling R12.2) |
| [validator-fixtures.md](validator-fixtures.md) | Negative fixture sets of the specification validator (REQ-VER-023) |
| [_interfaces.md](_interfaces.md) | Consumes, provides and contract issues |

The sections below follow the 20 sections of the subsystem template (spec/README.md), in order.

## 1. Purpose

VER defines how Eidovra's correctness is shown. It fixes which kinds of test exist, which tool runs each
kind, how tests are grouped into tiers and gated, how floating-point results are compared, which
properties every subsystem must test, how the browser and native builds are shown to agree, and how
each acceptance criterion of the specification is traced to a test. Other areas state what must be true;
VER states how it is shown.

## 2. Scope

In scope: the methods of identifiers §5; the test tools and their pins; the test tiers and budgets; the
gates the coordinator runs; property, exhaustive, round-trip, numerical, golden, snapshot, replay,
conformance, fuzz, UI, MCP-contract, performance, coverage and mutation testing; the test data
directories; subjective visual evaluation; the traceability check between the specification and code;
the command conformance suite and property catalogue; the test-crate `eidovra-conformance` and its binaries.

Out of scope: the content of each subsystem's properties beyond the catalogue (their owners); the budget
numbers of performance (PERF); the reference runner and pinned versions (PLAT); the rules of the
specification validator (the principal's `tools/specval.py`).

## 3. Responsibilities

- Define the 17 methods' tools, placement and tiers ([test-kinds-tooling.md](test-kinds-tooling.md)).
- Define tiers, budgets and the gates G1 to G7 that the coordinator runs ([tiers-ci.md](tiers-ci.md)).
- Define the comparison of approximate results and the stability tests ([numerics.md](numerics.md)).
- Define determinism tests: replay, conformance across platforms ([replay-conformance.md](replay-conformance.md)).
- Define golden images, snapshots and the subjective rubric ([golden-snapshot-subjective.md](golden-snapshot-subjective.md)).
- Define fuzz targets and their oracles ([fuzzing.md](fuzzing.md)).
- Define the generated command suite and the MCP and UI contract tests ([command-conformance.md](command-conformance.md), [ui-mcp-tests.md](ui-mcp-tests.md)).
- Define the coverage and mutation gates ([coverage-mutation.md](coverage-mutation.md)) and the performance protocol ([performance.md](performance.md)).
- Define the traceability conventions and the two-stage check ([traceability.md](traceability.md)).
- Own the types of §6 and the test-crate `eidovra-conformance`.

## 4. Explicit non-responsibilities

- VER does not define commands, queries or error codes. Its namespace allocation is "(none)" (contracts §9.1).
- VER does not decide the correctness of any domain operation; each owner states its properties and VER
  states how they are tested.
- VER does not set performance budget numbers (PERF) or pinned tool versions (PLAT).
- VER does not run tests or builds in an agent session; it defines what the coordinator runs (ADR-1101).
- VER does not validate the specification's identifiers; the principal's validator does (ADR-0013).

## 5. Dependencies

- ARCH: the transition, query, seeds, effects, `eidovra-macros` registry, `eidovra-archlint` (see [_interfaces.md](_interfaces.md)).
- DATA, PER: canonical encoding, hashes, identifiers, history grouping, pack records.
- Domain owners (SYN, GEO, RAS, REN, ART, PXL, EDIT, RIG, PHY, ANI, ENV, EXP): the functions and entry points their properties test.
- MCP, AUTO, UI: the surfaces tested by [ui-mcp-tests.md](ui-mcp-tests.md) and the CLI parser of [fuzzing.md](fuzzing.md).
- PLAT: pinned toolchains, reference runner, browser versions. PERF: budgets. SEC: denied crate list.
- Principal: the specification validator, which runs Stage A of the traceability check.

## 6. Data structures

Every VER-owned type is defined in [types.md](types.md) with its Rust code and owner. The groups are:

- Test configuration: `TestTier`, `PropertyConfig`, `PropertyClass`, `PersistedFailures`, `DataManifest`, `DataManifestEntry`, `ExhaustiveDomain`, `PropertyReport`.
- Comparison: `ToleranceClass`, `ToleranceSpec`, `PixelDelta`.
- Replay and conformance: `ReplayLog`, `ReplayHeader`, `ReplayStep`, `ExpectedOutcome`, `ReplayVerdict`, `CorpusManifest`, `ConformanceReport`, `PlatformId`.
- Golden, review and data: `GoldenRecord`, `GoldenManifestEntry`, `ReviewRecord`, `RubricScore`, `DataProvenance`.
- Command and interface conformance: `CommandFixture`, `FixtureCase`, `CommandDescriptor`, `UndoKind`, `RecordingSink`, `NullGpu`, `ToolContract`.
- Performance, coverage, traceability: `PerfWorkload`, `PerfReport`, `PerfResult`, `SlowFrameProfile`, `CoverageExclusion`, `MutationRun`, `TraceabilityReport`.

Term definitions used by these documents:

- **Golden record** (`term:golden-record`): The canonical raw pixels of one reference render, compared bit for bit with a fresh canonical render of the same scene.
- **Replay log** (`term:replay-log`): A recorded sequence of command envelopes with the state and effect hashes the core must reproduce when it replays them.
- **Tolerance class** (`term:tolerance-class`): The one of `exact`, `approximate` and `subjective` that decides how an acceptance criterion's result is compared.
- **Routine tier** (`term:routine-tier`): The tests that run on every stack without the `heavy` feature, within the routine budget.
- **Heavy tier** (`term:heavy-tier`): All tests, including those gated by the `heavy` feature, run once per stack by the coordinator.
- **Subjective rubric** (`term:subjective-rubric`): The six integer items, each scored 1 to 5, by which a human judges a reference scene.

## 7. Public interfaces

VER defines no commands (`cmd:`), queries (`qry:`), errors (`err:`) or UI elements (`ui:`), and it
is not exposed through MCP or the CLI of the application. Its public interfaces are the binaries of
`eidovra-conformance` and the functions of its test library:

| Interface | Form | Purpose |
|---|---|---|
| `conformance run --corpus <dir> --out <file>` | Native binary, `conformance` | Replay the corpus, write a `ConformanceReport` |
| `conformance golden update --scene <name> --out <fresh dir>` | Native binary | Regenerate one golden into a fresh directory; refuses an existing directory |
| `conformance corpus regenerate --out <fresh dir>` | Native binary | Regenerate the replay corpus into a fresh directory |
| `traceability --stack <tip> --out <dir>` | Native binary | Stage B of [traceability.md](traceability.md); writes a `TraceabilityReport` |
| Performance harness (`eidovra-bench`, owned by PERF) | Native tool binary, not a `conformance` binary | Runs the workloads under PERF's protocol and applies the output rule of [performance.md](performance.md) §3; VER owns the output check only |
| `replay(&ReplayLog) -> ReplayVerdict` | Library function, pure | Used by the corpus runner and by tests |
| `within`, `ulp_distance`, `pixel_delta`, `PropertyConfig::for_test` | Library functions | Used by every test that compares or seeds |

Every binary exits with status 0 on success and non-zero on any failure, and writes its report under the
given output directory. A binary never writes into a directory that already exists unless it is the
report directory of a single run.

## 8. Functional transformations

The test pipeline is a sequence of pure transformations of recorded data:

1. Source files and the registry walk → `CommandDescriptor` list and tool contracts.
2. Corpus logs → `ReplayVerdict` per log → `ConformanceReport` → `report_hash`.
3. Scene fixtures → canonical renders → `GoldenRecord` → comparison with committed goldens.
4. Test sources and `tests.md` files → `TraceabilityReport` (Stage B).
5. Perf samples → `PerfResult` → `Verdict` (performance.md §3) with the previous round's verdict.
6. Mutation and coverage reports → per-crate scores and the gate decisions.

No step reads the clock except the timer of the performance harness `eidovra-bench` (PERF REQ-PERF-063), and no step writes outside its output directory.

## 9. Algorithms

Each algorithm is stated where it is used:

- Replay: the loop of [replay-conformance.md](replay-conformance.md) §3.
- Comparator and ULP distance: [numerics.md](numerics.md) §2 and §3.
- Seed derivation for tests: `stream_seed("test:" + path)` of property-exhaustive.md §1 rule 1 (root seed `TEST_ROOT_SEED` and `Seed::derive` of contracts §12).
- Finite-domain rule and budgets: [property-exhaustive.md](property-exhaustive.md) §2.
- Nearest-colour reference: brute-force argmin in OKLab with ties to the lowest index (contracts §11).
- Round-trip property: the loop of [property-exhaustive.md](property-exhaustive.md) §3.
- Percentiles, median, scaled median absolute deviation and bootstrap interval: PERF's statistics, not VER's (performance/measurement.md §4; [performance.md](performance.md) §2 cites it).
- Regression decision: [performance.md](performance.md) §3.
- Mutation score: [coverage-mutation.md](coverage-mutation.md) §5.
- Stage B traceability: [traceability.md](traceability.md) §3.

## 10. State transitions

Test runs have a lifecycle per test: `Defined` (identifier in the specification), `Present` (identifier in code
exactly once), `Running`, then `Passed` or `Failed`. A gate passes only when every test it includes is
`Passed`, with one exception: a `Skipped` test (`type:TestState`) is accepted only where the gate names its
condition. The conditions are in tiers-ci.md §3 rule 2: the GPU preview tests on a machine whose probe reports
no GPU adapter (G3, golden-snapshot-subjective.md §10). A skip on a machine that reports an adapter fails the
gate, and a skip under any other gate fails it too.

Golden records move through `Current` (committed and matching the render) to `Changed` (a new render with a
different content hash) to `Accepted` (a `GoldenChange` review record accepted by a reviewer other than the
implementer) or `Reverted`. A golden never moves from `Changed` to `Current` without a review record.

Review records have the states `Proposed`, `Accepted` and `Rejected`; a record becomes `Accepted` only when its
pass rule holds (for rubric records) or its subject is named (for other kinds).

## 11. Mathematical semantics

- `within(a, b, s)` holds iff `|a − b| <= abs + rel · max(|a|, |b|)` for finite arguments (numerics.md §2).
- `ulp_distance` maps each finite `f64` to an ordered integer key, so the distance of two values of the same
  sign is the count of representable values between them, and zero and negative zero have distance zero.
- `MutationRun::score` is `caught / (caught + missed)`, where equivalent (allowlisted) mutants are removed from the viable set before the count (coverage-mutation.md §5).
- The exhaustive budget is the sum of domain sizes, and the property case counts are integers.

## 12. Invariants

The invariants are in [invariants.md](invariants.md): INV-VER-001 (data hash integrity), INV-VER-002 (replay
is a function of the log), INV-VER-003 (comparator symmetric and NaN-free), INV-VER-004 (test randomness from
derived seeds), INV-VER-005 (every criterion and invariant has a test), INV-VER-006 (routine is a subset of
heavy), INV-VER-007 (conformance equality across platforms), INV-VER-008 (fuzz oracles depend only on input and
result), INV-VER-009 (workload output depends only on input).

## 13. Error behaviour

A test failure is a value, not a silent pass: the test harness reports the test id, the criterion, the
minimal counterexample or the first differing record, and exits non-zero. Test code may panic to signal failure:
panics are allowed in test code only, and the no-panic rule of contracts §16 applies to non-test code of core
crates (rulings-r1 R7.6; [_interfaces.md](_interfaces.md) contract issue 1). A gate never
retries a failing test with another seed or another tolerance; a retry would hide the failure. Malformed
test data is a failure with the file name and the field, never a skip.

## 14. Edge cases

The edge cases are stated with the mechanism they affect: empty domains and empty logs ([property-exhaustive.md](property-exhaustive.md) §8,
[replay-conformance.md](replay-conformance.md) §10), zero MAD and first-round baselines ([performance.md](performance.md) §9),
criteria with no branches ([coverage-mutation.md](coverage-mutation.md) §9), signed zeros in exact and approximate
comparisons ([numerics.md](numerics.md) §9), empty fuzz inputs ([fuzzing.md](fuzzing.md) §9), and missing GPU adapters
([performance.md](performance.md) §8).

## 15. Resource constraints

| Resource | Limit | Where |
|---|---|---|
| Routine test execution | ≤ 120 s on the reference runner | [tiers-ci.md](tiers-ci.md) §2 |
| Heavy test execution | ≤ 1800 s | [tiers-ci.md](tiers-ci.md) §2 |
| Build jobs and test threads | ≤ 4 each | [tiers-ci.md](tiers-ci.md) §2 |
| Test process memory | ≤ 4 GiB | [tiers-ci.md](tiers-ci.md) §2 |
| Fuzz memory, per input timeout, smoke time | 2048 MiB, 5 s, 60 s | [fuzzing.md](fuzzing.md) §3 |
| Property cases | 64 routine, 10 000 heavy | [property-exhaustive.md](property-exhaustive.md) §1 |
| Exhaustive budget | 2^20 routine, 2^26 heavy cases | [property-exhaustive.md](property-exhaustive.md) §2.1 |
| Test data | 64 MiB total; golden 4 MiB; replay log 256 KiB; fuzz seed 64 KiB | [test-data.md](test-data.md) §3 |
| Coverage exclusions | at most 2 % of each core crate | [coverage-mutation.md](coverage-mutation.md) §3 |
| Mutation score | at least 0.90 per core crate | [coverage-mutation.md](coverage-mutation.md) §5 |
| Performance sampling counts | PERF's protocol (no VER count) | [performance.md](performance.md) §2, performance/measurement.md §2 |

## 16. Platform considerations

Development host: Windows. Fuzzing: Linux x86-64 only. Coverage and mutation: native Linux. Conformance:
x86-64 Linux, aarch64 Linux, x86-64 Windows, wasm32 in headless Chrome and Firefox. UI tests: native, no GPU.
Golden previews: where a GPU adapter exists, compared exactly (zero mismatched pixels, ADR-0016); every backend is held to the same exact rule ([golden-snapshot-subjective.md](golden-snapshot-subjective.md) §10). Platform differences inside the core are
defects, not test variants (contracts §10, [replay-conformance.md](replay-conformance.md) §11).

## 17. Security considerations

Tests read only committed data and their own generated inputs; no test opens a network socket (AC-VER-012.3).
Decoders of untrusted input are fuzz targets with memory and time limits ([fuzzing.md](fuzzing.md) §11). Loaders
confine paths ([test-data.md](test-data.md) §5). Review records and the traceability report contain no secrets
and no paths outside the repository.

## 18. Interaction behaviour

The human-facing parts of VER are the review workflow (the reviewer records scores for a scene, and a second person
judges the change) and the review of exclusions and allowlists. The UI tests drive the UI with synthetic input and
assert on emitted commands; no test uses a real pointer or window ([ui-mcp-tests.md](ui-mcp-tests.md) §10).

## 19. Testing requirements

The tests of this subsystem are in [tests.md](tests.md): `TEST-VER-001` to `TEST-VER-130` (the range is the identifiers defined in tests.md, tests-catalogue.md, tests-prd.md and tests-prd-surfaces.md and is checked against the registry by `python tools/specval.py --check`). Each requirement is
verified by the tests named in its file's "Requirement tests" section. The owners of other areas write their
own `TEST-<CODE>-*` entries against the criteria of [property-catalogue.md](property-catalogue.md) and of their
own requirements.

## 20. Acceptance criteria

The requirements of this subsystem and their files:

| Requirement | Subject | File |
|---|---|---|
| REQ-VER-001 | Methods mapped to tools; tools pinned | [test-kinds-tooling.md](test-kinds-tooling.md) |
| REQ-VER-002 | Tiers, budgets, gates | [tiers-ci.md](tiers-ci.md) |
| REQ-VER-003 | Property configuration and seeds | [property-exhaustive.md](property-exhaustive.md) |
| REQ-VER-004 | Exhaustive finite domains and budget | [property-exhaustive.md](property-exhaustive.md) |
| REQ-VER-005 | Tolerance classes and numerical stability | [numerics.md](numerics.md) |
| REQ-VER-006 | Round-trip and canonical encoding | [property-exhaustive.md](property-exhaustive.md) |
| REQ-VER-007 | Deterministic replay | [replay-conformance.md](replay-conformance.md) |
| REQ-VER-008 | Native and browser conformance | [replay-conformance.md](replay-conformance.md) |
| REQ-VER-009 | Golden images | [golden-snapshot-subjective.md](golden-snapshot-subjective.md) |
| REQ-VER-010 | Snapshots | [golden-snapshot-subjective.md](golden-snapshot-subjective.md) |
| REQ-VER-011 | Subjective visual evaluation | [golden-snapshot-subjective.md](golden-snapshot-subjective.md) |
| REQ-VER-012 | Test data | [test-data.md](test-data.md) |
| REQ-VER-013 | Fuzzing | [fuzzing.md](fuzzing.md) |
| REQ-VER-014 | Command conformance suite | [command-conformance.md](command-conformance.md) |
| REQ-VER-015 | UI interaction tests | [ui-mcp-tests.md](ui-mcp-tests.md) |
| REQ-VER-016 | MCP contract tests | [ui-mcp-tests.md](ui-mcp-tests.md) |
| REQ-VER-017 | Performance regression | [performance.md](performance.md) |
| REQ-VER-018 | Coverage | [coverage-mutation.md](coverage-mutation.md) |
| REQ-VER-019 | Mutation testing | [coverage-mutation.md](coverage-mutation.md) |
| REQ-VER-020 | Property catalogue: foundation | [property-catalogue.md](property-catalogue.md) |
| REQ-VER-021 | Property catalogue: domain | [property-catalogue.md](property-catalogue.md) |
| REQ-VER-022 | Traceability of criteria to tests | [traceability.md](traceability.md) |
| REQ-VER-023 | Validator rules per area | [traceability.md](traceability.md) |
| REQ-VER-024 | pixel editor 1.3.18 recorded fixtures | [test-data.md](test-data.md) |

Decisions of this subsystem are recorded as ADR-1100 (tooling), ADR-1101 (tiers and stacks), ADR-1102
(exhaustive domains), ADR-1103 (golden storage), ADR-1104 (conformance and fuzz platforms), ADR-1105
(coverage and mutation gates), ADR-1106 (MCP protocol version) and ADR-1107 (test data), ADR-1108 (Noema agreement via the conformance method), ADR-1109 (state and undo hashes), ADR-1110 (performance statistics owned by PERF), ADR-1111 (fuzz target set bijection with decoders) and ADR-1112 (golden keys and PNG comparison through decoded pixels).

## References

- Model Context Protocol, tools specification 2025-11-25 (input and output schemas are JSON Schema 2020-12): https://modelcontextprotocol.io/specification/2025-11-25/server/tools
- MCP SEP-2106, tool input and output schemas conform to JSON Schema 2020-12: https://modelcontextprotocol.io/seps/2106-json-schema-2020-12
- MCP 2026-07-28 release candidate (not adopted; ADR-1106): https://blog.modelcontextprotocol.io/posts/2026-07-28-release-candidate/
- egui_kittest, headless egui testing with AccessKit and accessibility checks: https://docs.rs/egui_kittest
- cargo-llvm-cov, branch coverage needs nightly (`--branch`, `-Z coverage-options`): https://github.com/taiki-e/cargo-llvm-cov and https://github.com/taiki-e/cargo-llvm-cov/issues/8
- cargo-mutants, `--in-diff`, outcomes caught, missed and unviable: https://mutants.rs/
- cargo-fuzz and libFuzzer, `fuzz init`, `fuzz run`, `tmin`, `cmin`: https://rust-fuzz.github.io/book/cargo-fuzz.html
- wasm-bindgen-test, running in headless browsers: https://rustwasm.github.io/docs/wasm-bindgen/wasm-bindgen-test/browsers.html
- ADR-0110, no property-testing crate; property tests draw from `eidovra-seed` ([decisions/ADR-0110.md](../decisions/ADR-0110.md)).
- insta snapshot modes and CI behaviour (`INSTA_UPDATE=no`): https://docs.rs/insta/latest/insta/
- jsonschema crate, draft 2020-12 entry point: https://docs.rs/jsonschema/latest/jsonschema/
- IEEE 754-2019, correctly rounded arithmetic: https://standards.ieee.org/ieee/754/6210/
