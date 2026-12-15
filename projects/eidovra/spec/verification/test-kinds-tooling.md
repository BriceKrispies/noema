# Test kinds and tooling

Owner: VER. Subsystem index: [index.md](index.md). Methods are the closed list of identifiers.md §5.
This file maps every method to one tool, one crate location and one tier, and pins the tools.

## 1. Method to tool and placement

Every acceptance criterion names exactly one method in its `Verification` field. Every `TEST-*`
names the same method in its `Method` field, or names a method that is a stricter form of it
(for example a `fuzz` test may verify a `property` AC only where the AC says so explicitly).

| Method | Tool and mechanism | Where the test lives | Tier (see [tiers-ci.md](tiers-ci.md)) |
|---|---|---|---|
| `unit` | Built-in `cargo test`, `#[test]` functions with fixed inputs | `crates/<crate>/src/**` in `#[cfg(test)]` modules (library unit target) | routine |
| `property` | `eidovra-seed` generators (`draw_u64`, `draw_unit_f64`) with the random stream rule of [property-exhaustive.md](property-exhaustive.md) §1 rule 7; no property-testing crate (ADR-0110); no shrinking, failures replayed from a committed failure file | `crates/eidovra-conformance/tests/properties/` (property tests of every crate, since no crate carries a property-testing dependency) | routine (64 cases), heavy (10 000 cases) |
| `exhaustive` | Plain loops over a finite domain, decided by [property-exhaustive.md](property-exhaustive.md) §2 | `crates/<crate>/tests/properties/exhaustive_*.rs` module | routine up to 2^16 inputs, heavy up to 2^20 |
| `integration` | Built-in `cargo test` over the public API of several crates in one process | `crates/<crate>/tests/integration/main.rs` | routine |
| `golden-image` | `eidovra-conformance` golden harness; canonical renderer output compared bit-exact with `GoldenRecord` | Data in `crates/eidovra-conformance/goldens/`; tests in `crates/eidovra-conformance/tests/integration/golden_*.rs` | routine (subset), heavy (all) |
| `snapshot` | `insta` 1.x, committed `.snap` files, `INSTA_UPDATE=no` in CI | `crates/eidovra-conformance/tests/integration/snapshots/` (`insta` is a tool-only crate, crate-graph §4) | routine |
| `replay` | `eidovra-conformance` replay runner over `ReplayLog` | Data in `crates/eidovra-conformance/corpus/` | routine (first 50 logs), heavy (all) |
| `numerical` | Plain tests over sampled inputs (`eidovra-seed` generators) compared with `ToleranceSpec`; see [numerics.md](numerics.md) | `crates/eidovra-conformance/tests/properties/numerical_*.rs` | routine (fixed samples), heavy (10 000 samples) |
| `round-trip` | Generated values through `serde` and the canonical postcard encoders (`eidovra-seed` generators), plus fixed vectors | `crates/eidovra-conformance/tests/properties/roundtrip_*.rs` | routine, heavy |
| `fuzz` | `cargo-fuzz` 0.12+ with `libfuzzer-sys`, the nightly toolchain pinned by PLAT, AddressSanitizer, targets in `fuzz/fuzz_targets/` (fuzzing.md §10) | `fuzz/` at workspace root | heavy smoke; nightly campaign |
| `conformance` | `eidovra-conformance` native binary plus `wasm-bindgen-test` run through `wasm-pack test --headless` in Chrome and Firefox; and the Noema agreement run between the emitted core and the reference machine (ADR-1108) | `crates/eidovra-conformance/src/bin/conformance.rs`, the wasm test under `cfg(target_arch = "wasm32")` in `crates/eidovra-conformance/tests/integration/`, and the agreement record of Noema | heavy (conformance gate G3) |
| `ui-interaction` | `egui_kittest` (`Harness`, `get_by_label`, `click`, `run`) with the same egui version as `egui`, no `wgpu` feature | `crates/eidovra-conformance/tests/integration/ui_*.rs`, reaching `eidovra-ui` through its public API (`egui_kittest` is a tool-only crate, crate-graph §4) |
| `mcp-contract` | `jsonschema` crate (draft 2020-12 entry point `draft202012`), dev-dependency of `eidovra-conformance` only, plus the registry walk in [ui-mcp-tests.md](ui-mcp-tests.md) | `crates/eidovra-conformance/tests/integration/contract_*.rs`, reaching `eidovra-mcp` through its public API |
| `perf-regression` | `eidovra-bench` custom harness of PERF (not criterion); output and cache checks of [performance.md](performance.md) | `crates/eidovra-bench` (tool crate, crate-graph §2.3) | performance round only |
| `static-analysis` | `tools/landing.py` (specification: `tools/specval.py --check`, the selftests of `noema_forms.py`, `specval_checks.py` and `translate.py`, and `translate.py roots-check`, which fails when `app.init`, `app.step` or `app.view` reach a hole or an undeclared name, WG-6860), `eidovra-archlint` (ARCH), `cargo clippy` with the denied lints of ARCH, `cargo deny`, `cargo vet`, `cargo llvm-cov` report reader, `cargo-mutants` report reader, and the validators of the data, manifest, review and register files | repository configuration files, CI scripts and the `eidovra-conformance` validators | static tier (clippy, deny, vet), routine (validators of data, manifests, reviews), heavy (llvm-cov, mutants) |
| `human-visual` | Rubric in [golden-snapshot-subjective.md](golden-snapshot-subjective.md) §3 and a `ReviewRecord` | `review-records/` at the repository root ([test-data.md](test-data.md) §1) | heavy, on a round |
| `inspection` | A reviewer reads a document or a process record; allowed only for documents and process | Not automated | per round |

### 1.1 Rules for the table

1. A method with no row is not available. Adding a method needs a new ADR; the identifiers file
   fixes the list.
2. `inspection` is refused for any AC whose subject is runtime behaviour. A reviewer checks each
   new AC against this rule and records the check in the review of the change.
3. Each tool is used only through the crate or binary named above. A test that calls another
   tool for the same method is a deficiency against this file.
4. Agreement between the emitted core and the Noema reference machine is verified with the method
   `conformance` (ADR-1108). It is not a separate method and adds no row to §1.
5. Test states are those of `type:TestState` (types.md). A test that is not run in a gate is not
   `Passed`; a `Skipped` state is accepted only where tiers-ci.md §3 names it.
6. The Rust-level static checks (clippy with the denied lints, `eidovra-archlint`) apply to the trusted
   runtime and to the code emitted by Noema for the core, as regression checks. The core's purity and
   totality are discharged by Noema's kernel (ADR-0015, ADR-1108 item 4), so no method of this table
   re-proves them.

### 1.2 Agreement catalogue for pure functions of the core

Under ADR-0015 the functional core is emitted by Noema from Noema definitions, so the tests of a pure core
function are not only tests of hand-written Rust: each pure function named below is checked for agreement
between the Rust emitted by Noema and Noema's reference machine, by the `conformance` method (rule 4 of §1.1).
The catalogue names the functions that security/tests.md (SEC, header) lists and the parsers it refers to.

| Function (`fn`) | Owner of the definition | Input set X (per function) |
|---|---|---|
| `authorize`, `authorize_query`, `required_permissions`, `covers`, `scope_covers` | SEC (security/capabilities.md §4, §8; ARCH module `authz`) | The inputs of the owner's property and exhaustive tests of security/tests.md that call the function (for example TEST-SEC-004, TEST-SEC-065), in canonical encoding. Each exhaustive test enumerates its set; each property test draws a stated count from a stated seed, and the record lists the drawn inputs |
| `Capability::parse` (with `Capability::text` as its inverse) | SEC (security/capabilities.md §8) | The finite set X_parse, the union of three enumerated parts, in canonical encoding (UTF-8 bytes of each text): (a) every text of the canonical name table of capabilities.md §8.1, and every `read.<ns>` and `write.<ns>` for each namespace `<ns>` of contracts §9.1; (b) every text of length 0 to 3 bytes over the 27-symbol alphabet `a` to `z` and `.`, which is 20 440 texts; (c) the 10 boundary texts `""`, `diag.read`, `read.diag`, `Read.ui`, `read..ui`, `read.ui ` (trailing space), `read.` followed by 35 `a` (40 bytes), `read.` followed by 36 `a` (41 bytes), `host.clock` with the prefix `write.`, and `read.ui` with a 2-byte UTF-8 letter in place of its `i`. Each text of X_parse is one input of the agreement check; the record lists the texts by count and by the canonical encoding of each |
| `contain_text` | SEC (security/filesystem-scope.md) | The 100 path vectors of test-data.md §1 and the corpus of filesystem-scope.md AC-SEC-015.1, plus the corpus of `fuzz_path_contain` (fuzzing.md §2.1 row 12) |
| `decode_command`, `decode_query`, `decode_batch_line` (the core decoders of U7 and U11) | ARCH, MCP, AUTO | The committed seed corpus and regression files of the fuzz targets of fuzzing.md rows 8, 9 and 14 (test-data.md §1), in canonical encoding; the corpus is finite and each file is at most 64 KiB |

The agreement check for one function `f` and each input `x` of its set X is: the emitted Rust and Noema's
reference machine both evaluate `f(x)`, and the two results are equal in canonical encoding. The class is
`exact` (no tolerance). The set X of each function is recorded in the agreement record by the canonical
encoding of each input, so that the check can be reproduced from the record alone.

The property, exhaustive, round-trip and fuzz tests of these functions run on the emitted code as a regression
check: their methods, inputs and oracles are unchanged, and they are not a substitute for the agreement check.

## 2. Pinned tools

The pinned versions live in `platforms/tool-pins.md` §1 (PLAT; the nightly toolchain is pinned there as `nightly-2026-12-07`, and `platforms/technology-baseline.md` §2.2a points to that file). VER states the required
properties of each pin; PLAT chooses the number.

| Tool | Required property | Verified capability |
|---|---|---|
| `eidovra-seed` generators | `draw_u64` and `draw_unit_f64` of contracts §12 from `stream_seed("test:" + test path)`; a generator is a pure function of the seed and the case index | [ADR-0110](../decisions/ADR-0110.md); crate-graph §4 (`proptest` is allowed in no crate) |
| `insta` | Snapshot modes including `no`; `cargo insta review`; inline snapshots | [insta docs](https://docs.rs/insta/latest/insta/) |
| `cargo-fuzz` with `libfuzzer-sys` | `fuzz_target!` harness, `Arbitrary` derive for structured input, `-rss_limit_mb` and `-max_total_time` flags | [cargo-fuzz guide](https://rust-fuzz.github.io/book/cargo-fuzz.html); Linux and macOS only, not Windows |
| `egui_kittest` | `Harness` with accessibility checks, `get_by_label`, `click`, `run`, optional `wgpu` and `snapshot` features | [egui_kittest docs](https://docs.rs/egui_kittest) |
| `wasm-bindgen-test` and `wasm-pack` | `wasm-pack test --headless --chrome` and `--firefox`, browser drivers `chromedriver` and `geckodriver` | [wasm-bindgen guide, browsers](https://rustwasm.github.io/docs/wasm-bindgen/wasm-bindgen-test/browsers.html) |
| Nightly toolchain | One nightly version, pinned by PLAT, used for `cargo-fuzz` (fuzzing.md §3) and `cargo-llvm-cov --branch`; it has the `llvm-tools` component. pinned in `platforms/tool-pins.md` §1 as `nightly-2026-12-07` | Rust release channel manifests |
| `cargo-llvm-cov` | `--branch` requires a nightly toolchain and the `llvm-tools` component | [cargo-llvm-cov](https://github.com/taiki-e/cargo-llvm-cov), [issue 8](https://github.com/taiki-e/cargo-llvm-cov/issues/8) |
| `cargo-mutants` | `--in-diff`, `--re`, `--exclude-re`, `--timeout`, `--shard`, `--test-tool` | [cargo-mutants](https://mutants.rs/) |
| `jsonschema` | Draft 2020-12 validation with `should_validate_formats` off by default | [jsonschema docs](https://docs.rs/jsonschema/latest/jsonschema/) |
| `cargo-vet` | `cargo vet --locked` checks that every dependency in the lock file is audited or exempted, with the exemptions file committed | [cargo-vet book](https://mozilla.github.io/cargo-vet/) |
| Noema agreement runner | The Noema reference machine and its agreement record for the emitted core (ADR-1108); the record format is Noema's, and VER names only the run and its gate | Noema repository (`C:\dev\noema`), named in verification/_interfaces.md |

Criterion is not used. The performance harness is custom so that it can emit the statistic of
[performance.md](performance.md) §2 and run identically on native and in the browser.

## 3. Placement rules

1. Test code is in the crate it tests, or in `eidovra-conformance` when it needs several crates,
   the wasm host, corpus data, or an external test crate (`insta`, `egui_kittest`, `jsonschema`,
   `wasm-bindgen-test`), which crate-graph §4 allows only to `eidovra-conformance`. `eidovra-conformance` is a tool crate (crate-graph §2.3) that is
   a dev-dependency only.
2. Each crate has at most the three test binaries of [tiers-ci.md](tiers-ci.md) §1.1. Binary
   count is limited because every binary is a separate link step; the limit is enforced by
   AC-VER-002.6.
3. Test code never reads wall-clock time, environment variables that change results, or OS
   randomness. Test seeds come from `stream_seed` with the key text `"test:" + <test path>`
   (INV-VER-004).
4. Test code never performs network access. Fixtures are committed data
   (REQ-VER-012).
5. `unsafe` is forbidden in test code, with the single exception of the `libfuzzer-sys` glue
   generated by `cargo fuzz`.

## 4. Platform notes

- Windows (the development host) runs every method except `fuzz`, which runs on Linux x86-64 in CI.
- `cargo-llvm-cov` measures native builds only. The core crates are platform-independent by
  construction (contracts §10), so native coverage is accepted as the coverage of the core.
- `wasm-bindgen-test` requires a browser. Headless Chrome and Firefox are the two browsers required
  by REQ-VER-008.
- `egui_kittest` runs without a GPU and without a window; the `wgpu` feature is not enabled in tests.

## 5. Requirements

### REQ-VER-001 — Every verification method has one tool and one placement

- **Statement:** Every method of identifiers §5 has exactly one row in §1 of this file, naming one tool, one crate location and one tier, and every tool used by the test suite is pinned as §2 requires.
- **Priority:** must

#### AC-VER-001.1 — The method table is complete

- **Criterion:** The table in §1 contains 17 rows, one for each method of identifiers §5, in identifiers order, and each row names a non-empty tool, location and tier.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.len(ver.method_table()) == 17)
    & holds(ver.table_methods() == ver.identifiers_methods())
    & all(R, method_table_row, holds(tool(R) \== "" and location(R) \== "" and tier(R) \== "")).
evidence := [static("the method table of test-kinds-tooling.md section 1 against identifiers.md section 5"), static("the method table of test-kinds-tooling.md section 1 against identifiers.md section 5"), static("the rows of the method table")].
```

#### AC-VER-001.2 — Inspection is limited to documents and process

- **Criterion:** No `AC-*` whose subject is runtime behaviour names `inspection` as its method; a reviewer confirms this for every AC added or changed in a round, and the record names each AC checked.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["the reviewer lists every AC added or changed in the round", "the reviewer confirms for each that its subject is not runtime behaviour or that its method is not inspection", "the review record names each AC checked"].
expect := [ver.runtime_criteria_using_inspection(Round) == [], ver.checked_criteria(Record) == ver.changed_criteria(Round)].
```

#### AC-VER-001.3 — Every pinned tool has a recorded property

- **Criterion:** Each tool named in §2 appears in `platforms/tool-pins.md` §1 with a pinned version, and the workspace lock file contains exactly the versions pinned there; a mismatch fails the routine tier.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(T, tool_named_in_section_2,
        holds(ver.pinned_version(T) \== None() and ver.locked_version(T) == ver.pinned_version(T)))
    & all(T, tool_named_in_section_2,
        holds(ver.locked_version(T) \== ver.pinned_version(T)) => holds((\+ ver.routine_tier_passes()))).
evidence := [static("platforms/tool-pins.md section 1 and the workspace lock file"), static("platforms/tool-pins.md section 1 and the workspace lock file")].
```

#### AC-VER-001.4 — Every pure core function named in the catalogue has an agreement check

- **Criterion:** For each function of the catalogue of §1.2, the agreement record of the stack tip holds a passing check for every input of its set X (a finite set, enumerated or drawn with a stated count and seed as §1.2 states), with zero disagreements between the emitted Rust and the Noema reference machine, in 100 % of functions and inputs; and the catalogue names every function of security/tests.md's header list, in 100 % of those names.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("agreement-catalogue", "every function of test-kinds-tooling.md section 1.2"), fixture("agreement-input-set", "the set X of each function, enumerated or drawn with its stated count and seed")].
reference := ["the Noema reference machine of ADR-1108"].
tolerance := exact.
expect := [ver.agreement_check(F, X) == Passed(), ver.canonical_bytes(ver.emitted_eval(F, X)) == ver.canonical_bytes(ver.reference_eval(F, X)), array.any(ver.catalogue_functions(), Same(H))].
```
