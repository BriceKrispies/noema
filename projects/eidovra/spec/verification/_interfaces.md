# VER interfaces

Owner: VER. This file lists what VER needs from other areas, what VER provides to them, and contract
issues. Other areas' types, commands and queries are referenced by their owners' names and are not
redefined here.

## Consumes

| Owner | Identifier or item | What VER needs |
|---|---|---|
| ARCH | `AppState`, `Command`, `CommandEnvelope`, `ExecutionMode`, `CommandError`, `ErrorCode`, `Effect`, `EffectResult` | The types the transition tests and replay logs encode and decode |
| ARCH | `transition`, `query` | The functions under test; `transition` total and pure (contracts §4) |
| ARCH | `Seed`, `StreamKey`, `Seed::derive`, `draw_u64`, `draw_unit_f64` | Seeds for property tests (`PropertyConfig::for_test`) and for fixtures |
| ARCH | Command registry walk: names, `Errors`, `Undo`, `Surfaces` fields of every command | Input of the generated command conformance suite ([command-conformance.md](command-conformance.md) §1) |
| ARCH | `eidovra-macros` output: the variant table of `Command` | Completeness check of the fixtures (AC-VER-014.1) |
| ARCH | `eidovra-archlint` binary and its rule identifiers | Static checks of the tiers file and the UI tests (no transition calls from UI) |
| ARCH | Lint configuration: denied lints in core crates, `clippy::disallowed_methods` | Static gate G1 |
| ARCH | `app.tick` is host-only; `eidovra-runtime` test double | Replay runner must not run effects (AC-VER-007.4) |
| DATA | `ContentHash`, `Id`, `ReplicaId`, `Timestamp` and the canonical encoder of `eidovra-base` | Golden and corpus hashes; round-trip tests; identifier bijection (AC-VER-020.5) |
| DATA | Id prefix table | Snapshot `id_prefixes` ([golden-snapshot-subjective.md](golden-snapshot-subjective.md) §5) |
| DATA | Validator for dangling references and reference-field policies | AC-VER-020.6 |
| DATA | Canonical decoder with the `ResourceLimits` of each type | Round-trip and fuzz targets (AC-VER-006.2, `canonical_decode`) |
| PER | `history.undo`, `history.redo` commands; history grouping rule (one revision per successful top-level change) | Undo checks (AC-VER-014.3) and AC-VER-020.8 |
| PER | Pack-file record reader with checksums | `store_pack` fuzz target and AC-VER-020.9 |
| PER | Object record format | AC-VER-020.9 |
| PXL | PNG and GIF readers and `Sprite` construction; their `err:` codes | `fuzz_png_decode` and `fuzz_gif_decode` fuzz targets |
| RAS | `BlendMode` variants and the integer blend formulas of raster/blend-modes.md (the oracle `blend_reference` is written by VER from those formulas, not from a table) | Exhaustive blend tests (AC-VER-004.2, AC-VER-021.1) |
| RAS | `BlendMode` variants; palette type; OKLab nearest-colour function; quantisation function | AC-VER-004.2, AC-VER-004.3, AC-VER-011.3 |
| RAS | Symmetry operations (flip, rotate) and selection invert | AC-VER-021.15 |
| SYN | Synthesis parser and pretty printer; generator evaluation with `ResourceLimits` | `synth_source` fuzz target; AC-VER-021.8, AC-VER-021.9 |
| GEO | `Transform` composition and inverse; quaternion normalisation | AC-VER-021.2 |
| RIG | IK solver entry point, forward kinematics, chain description | AC-VER-021.3 |
| PHY | Simulation configuration `SimConfig`, step function, state hash | AC-VER-021.4 |
| ANI | Channel evaluation API and key times; key-pose silhouette hash | AC-VER-021.5, AC-VER-011.4 |
| ENV | Spatial index query API, brute-force oracle access, scatter rules | AC-VER-021.6, AC-VER-021.7 |
| EXP | Export format writers and readers; atlas packing function | AC-VER-021.10, AC-VER-021.11 |
| EDIT | Override bake and conflict detection | AC-VER-021.14 |
| REN | Canonical renderer entry point for a scene at a view; GPU preview entry point; projection conventions; `GpuRequest` | Golden tests (AC-VER-009.1, AC-VER-009.3); AC-VER-021.12, AC-VER-021.13; `NullGpu` |
| REN | Depth buffer output | AC-VER-011.5 |
| ART | Reference scene list with view, palette and dither and outline policies | Golden set (golden-snapshot-subjective.md §1); AC-VER-011.3, AC-VER-011.4 |
| MCP | Tool generator, MCP naming rule, `McpToolDescriptor`, generic `transaction`, `batch` and subscription tools | Contract tests (ui-mcp-tests.md §2); `mcp_frame` fuzz target |
| MCP | Protocol version constant of the server | AC-VER-016.7 |
| MCP | Stdio, localhost HTTP and browser pairing transports | AC-VER-016.6 |
| AUTO | CLI parser entry point and subcommand list | `cli_args` fuzz target; `cli_help` snapshot |
| UI | Command output interface (the sink the UI writes envelopes to), panel entry points, shortcut table, accessibility labels | `RecordingSink` integration; AC-VER-015.1 to AC-VER-015.4 |
| UI | `ui:` surface identifiers named in `Surfaces` fields | AC-VER-014.5, AC-VER-015.1 |
| PERF | Budget names and numbers of every budgeted operation | Workload registration (AC-VER-017.5); performance budgets referenced by [performance.md](performance.md) |
| PERF | Reference workloads and the GPU frame-sequence camera path | `PerfWorkload` set |
| PLAT | `platforms/tool-pins.md` §1 (verification tool and nightly pins) and `platforms/technology-baseline.md` (stable toolchain, nightly version, egui version) | Pins of [test-kinds-tooling.md](test-kinds-tooling.md) §2 (AC-VER-001.3) |
| PLAT | Reference runner definition (CPU, memory, GPU, OS) | Budgets of [tiers-ci.md](tiers-ci.md) §2 and [performance.md](performance.md) |
| PLAT | Browser versions for headless Chrome and Firefox; `wasm-pack` command set | AC-VER-008.2 |
| PLAT | Native platform list including x86-64 Windows and aarch64 Linux | `PlatformId` |
| SEC | Denied network crates list for test binaries | AC-VER-012.3 |
| SEC | Capability names used in host-only command tests | AC-VER-014.4 |
| Noema | Emitted Rust core (ADR-0015) and its agreement record with the reference machine (ADR-1108) | `conformance` method rows of the `conformance` tier (tiers-ci.md §1) and AC-VER-008.4 |
| VER (ADR-1109), referenced by PLAT | `state_hash` and `undo_hash` definitions; PLAT references them and does not restate them (rulings-r1 R7.7) | replay-conformance.md §1.1 |
| PLAT | Nightly toolchain pin for `cargo-fuzz` and `cargo-llvm-cov --branch` (new row of the pin table; deficiency raised) | test-kinds-tooling.md §2, fuzzing.md §3 |
| Noema | Command manifest written beside the emitted core (ADR-1108 item 6) | command-conformance.md §1, ui-mcp-tests.md §2.1 |
| PLAT | Performance-reference machine and runner for each `PlatformId` (replay-conformance.md §5) | AC-VER-008.1, gate G3 |
| SCN | Reference scenario identifiers (`SCN-*`) | Scenario-to-test traceability (through [traceability.md](traceability.md)) |
| IMPL | Work-package order and stack records | Gate ordering in [tiers-ci.md](tiers-ci.md) §3 |
| Principal (`tools/specval.py`) | Stage A check of `Verifies` references, method names, forbidden phrases (exists) | [traceability.md](traceability.md) §3 |
| Principal (`tools/specval.py`) | Extension: every `approximate` AC states a numeric tolerance (AC-VER-005.2, TEST-VER-042) | [numerics.md](numerics.md) §5 |

## Provides

| Consumer | VER identifier or item | What is provided |
|---|---|---|
| All areas | `TEST-<CODE>-NNN` convention and `Verifies` rule | [traceability.md](traceability.md) §1 and §2 |
| All areas | Method table and tool pins | [test-kinds-tooling.md](test-kinds-tooling.md) §1, §2 |
| All areas | Tiers, budgets and gates G1 to G7 | [tiers-ci.md](tiers-ci.md) |
| All areas | Property configuration `PropertyConfig::for_test` and the seed rule | [property-exhaustive.md](property-exhaustive.md) §1 |
| All areas | Exhaustive budgets `ExhaustiveDomain` | [property-exhaustive.md](property-exhaustive.md) §2 |
| All areas | `ToleranceSpec`, `within`, `ulp_distance`, `pixel_delta` (exact for pixels, ADR-0016), `TOL_IDENTITY`, `TOL_SOLVER` | [numerics.md](numerics.md) §2 |
| All areas | `ReplayLog`, `ReplayVerdict`, `replay`, `fixtures::build` protocol | [replay-conformance.md](replay-conformance.md) §1 to §3 |
| All areas | `ConformanceReport`, `PlatformId`, `CorpusManifest` | [replay-conformance.md](replay-conformance.md) §4, §5 |
| All areas | `CommandFixture` and `FixtureCase` protocol for command tests | [command-conformance.md](command-conformance.md) §1 |
| All areas | Boundary payload value sets (type-directed) | [command-conformance.md](command-conformance.md) §3 |
| All areas | `GoldenRecord`, golden directory layout, `GoldenChange` review protocol | [golden-snapshot-subjective.md](golden-snapshot-subjective.md) §2, §4 |
| All areas | Subjective rubric of six items and pass rule | [golden-snapshot-subjective.md](golden-snapshot-subjective.md) §3 |
| All areas | `PerfWorkload` protocol and `regression_verdict` rule | [performance.md](performance.md) §1 to §3 |
| All areas | Coverage exclusion register and mutation allowlist | [coverage-mutation.md](coverage-mutation.md) §3, §5 |
| All areas | Fuzz target set and oracle rule | [fuzzing.md](fuzzing.md) §2, §5 |
| All areas | `RecordingSink`, `NullGpu`, UI test harness rules | [ui-mcp-tests.md](ui-mcp-tests.md) §1 |
| MCP | `ToolContract`, `ToolSample` and the contract checks | [ui-mcp-tests.md](ui-mcp-tests.md) §2 |
| All areas | Test data directories, manifests, provenance and limits | [test-data.md](test-data.md) |
| All areas | Property catalogue ACs `AC-VER-020.*` and `AC-VER-021.*` | [property-catalogue.md](property-catalogue.md) |
| Principal | Traceability report schema and Stage B binary | [traceability.md](traceability.md) §4 |
| Principal | ADR-1100 to ADR-1112 | `decisions/` (ADR-1108 to ADR-1112 added by this pass) |

## Contract issues

Each issue below is either accepted (the principal's ruling in `architecture/rulings-r1.md` is applied in
this area) or still open with its owner named.

1. **Panics in test code (accepted, rulings-r1 R7.6).** Panics are allowed in test code only. The no-panic
   rule of contracts §16 applies to non-test code of core crates. VER applies that reading in
   [index.md](index.md) §13 and needs no further ruling.
2. **Test-only effect doubles (low).** contracts §5 lists effect variants; the replay runner and the UI sink
   are test doubles that do not execute effects. VER follows §5 (effects are data) and needs no new variant.
3. **Browser glue in conformance (low).** contracts §1 and ADR-0002 allow generated wasm bindings and a
   minimal bootstrap for the browser build. The conformance runner uses `wasm-bindgen-test`, which generates
   such glue. VER treats that glue as infrastructure and writes no JavaScript application logic.
4. **State hash definition (accepted, rulings-r1 R7.7).** VER's ADR-1109 is the definition of `state_hash`
   (the BLAKE3 of the canonical encoding of the project layer including `id_counters`) and of `undo_hash`
   (the same without `id_counters`). PLAT references this definition and does not restate it. The aarch64
   Linux runner is contract issue 7.
5. **Fuzz target list (SEC, medium, open on SEC's side).** [fuzzing.md](fuzzing.md) §2 is the only list of fuzz
   targets: 24 decoder targets, one per decoder entry point of the registry, and 6 function or text targets.
   SEC's `security/untrusted-input.md` §4 must name the same targets with the same names. It names 17 of them
   today, all of which are in this list; it does not name the six format-reader targets of rows 18 to 23, and
   the six function and text targets of §2.2 are VER's own. The deficiency for SEC is listed under "Deficiencies
   raised against other areas".
6. **Stream statistics and sizes (PER, low).** REQ-PER-041 and REQ-DATA-028 both state a size bound for the same
   store record. VER uses the DATA value in test-data.md §3 and asks PER to remove the duplicate.
7. **Aarch64 runner (PLAT, medium).** replay-conformance.md §5 requires a registered runner for
   `NativeAarch64Linux`. Until one is registered, gate G3 records the platform as `not run` and fails
   (tiers-ci.md §3 rule 1).
8. **Headless golden comparison (AUTO, low, open on AUTO's side).** Decided by ADR-1112: a headless PNG passes
   when its decoded pixels equal the golden's pixels (AC-VER-009.6). VER hashes no PNG bytes, and the SHA-256 of
   PNG bytes in AC-AUTO-009.1 is EXP's encoder property (REQ-EXP-010), not a VER hash. AUTO must restate
   AC-AUTO-009.1 on decoded pixels, keyed by render request.
9. **Emission (accepted, ADR-0015, rulings-r1 R1.4).** The functional core is emitted by Noema. For the core,
   VER's test strategy is the `conformance` method (agreement with the Noema reference machine, ADR-1108) plus the
   acceptance criteria of the owners. The Rust-level lints and `eidovra-archlint` are regression checks on the
   emitted code and on the trusted runtime (test-kinds-tooling.md §1.1 rule 6; tiers-ci.md §1).
10. **Exact GPU agreement (accepted, ADR-0016, rulings-r1 R5.1).** GPU renders are compared exactly, with zero
    mismatched pixels. The tolerance `TOL_PREVIEW_PIXEL` is withdrawn (numerics.md §2.1; AC-VER-009.3,
    AC-VER-017.7). REN and PLAT consume this; REN's testing.md already states it.

## Deficiencies raised against other areas

These are entries of `spec/reviews/resolutions/r2-ver.yaml`, with the full fields of identifiers.md §7:

- **DEF-SEC-R2-820 (high).** SEC's untrusted-input.md §4 must name the targets of [fuzzing.md](fuzzing.md) §2 (contract issue 5), register the six format readers of editor/pixel/formats (fuzzing.md rows 18 to 23) as untrusted entries of §1, register the stdio JSON-RPC frame as an entry point for `fuzz_mcp_frame`, and state the sanitizer as AddressSanitizer with no undefined-behaviour sanitizer (fuzzing.md §10).
- **DEF-AUTO-R2-821 (medium).** AC-AUTO-009.1 must compare decoded pixels of the headless PNG with the golden's pixels, keyed by render request (ADR-1112; contract issue 8).
- **DEF-PLAT-R2-822 (medium).** Closed for the nightly row: `platforms/tool-pins.md` §1 pins `nightly-2026-12-07`. The state-hash reference to ADR-1109 (rulings R7.7) stays with PLAT.
