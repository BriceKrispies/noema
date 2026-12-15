# Test registry of the test architecture

Owner: VER. Subsystem index: [index.md](index.md). Each `TEST-VER-*` checks the acceptance criteria
and invariants of the VER files. The owners of other areas write their own `TEST-<CODE>-*` entries in
their own `tests.md`, naming the criteria of [property-catalogue.md](property-catalogue.md) and of
their own requirements. Test ids are never reused. A generated test (command-conformance.md §2,
ui-mcp-tests.md §2) carries its id in one doc comment and is counted in the generator's id list
(traceability.md §1).

### TEST-VER-001 — Tolerance comparator

- **Verifies:** AC-VER-005.1, INV-VER-003
- **Method:** unit. Symmetry over 100 000 random finite pairs; the 3 × 3 non-finite combinations.

### TEST-VER-002 — Golden manifest hash integrity

- **Verifies:** AC-VER-009.2, INV-VER-001
- **Method:** unit. Recomputes BLAKE3 of every `.golden` file and every manifest entry's content hash, for the reference-scene manifest and every request-corpus manifest.

### TEST-VER-003 — Property case counts, seeds and regression replay

- **Verifies:** AC-VER-003.1, AC-VER-003.2
- **Method:** property. Records the `PropertyReport` of seeded properties in a routine and a heavy build; runs one property twice and compares inputs; checks that distinct test paths give distinct seeds.

### TEST-VER-004 — Environment cannot change property runs; seeds are derived

- **Verifies:** AC-VER-003.3, AC-VER-003.4, INV-VER-004
- **Method:** property, unit, static-analysis. Seeded failure file replayed first; runs with `PROPTEST_RNG_SEED` and `PROPTEST_CASES` set against runs without them; static scan of the harness for environment reads and of the test sources for OS randomness and thread-local generators.

### TEST-VER-005 — Exhaustive budget and domains

- **Verifies:** AC-VER-004.1, AC-VER-004.2, AC-VER-004.3, AC-VER-004.4
- **Method:** unit, exhaustive, property. Sums the `ExhaustiveDomain` sizes against the budgets; the 65 536 `(a, b)` pairs of each `BlendMode` variant in the heavy tier, each compared with `blend_reference(mode, a, b)`, a function written in the `eidovra-conformance` test crate from the integer formulas of raster/blend-modes.md and independent of the production blend code (AC-VER-004.2, numerics.md §4 rule 5); no committed expected-value file is read. The nearest-colour grid per palette; boundary-plus-random sampling for larger domains and for the routine blend form.

### TEST-VER-006 — Round trips and canonical rejection

- **Verifies:** AC-VER-006.1, AC-VER-006.2, AC-VER-006.3
- **Method:** round-trip, unit. Generated values for each canonical type; fixed non-canonical vectors; command variant JSON byte stability.

### TEST-VER-007 — Replay of corpus, divergence location and purity

- **Verifies:** AC-VER-007.1, AC-VER-007.2, AC-VER-007.3, AC-VER-007.4, AC-VER-007.5, INV-VER-002
- **Method:** replay, unit, inspection. Replays every corpus log (routine: first 50; heavy: all); 1 000 single-hash mutations of `Ok` steps; repeated and cross-process verdict equality; zero effect-runner calls; review checklist for behaviour changes.

### TEST-VER-008 — Native and browser conformance reports

- **Verifies:** AC-VER-008.1, AC-VER-008.2, AC-VER-008.4, INV-VER-007
- **Method:** conformance. Native reports on Linux x86-64, Linux aarch64 and Windows x86-64 (a platform without a runner is recorded as not run); wasm32 in headless Chrome and Firefox; mismatch output with seeded differences.

### TEST-VER-009 — Corpus size and listing

- **Verifies:** AC-VER-008.3
- **Method:** unit. Counts steps and logs (at least 1000 steps in at least 50 logs); checks the manifest lists every file with its hash.

### TEST-VER-010 — Golden comparison

- **Verifies:** AC-VER-009.1, AC-VER-009.3, AC-VER-009.5
- **Method:** golden-image, unit. Canonical renders against goldens keyed by render request; GPU renders against the same goldens with `pixel_delta`, zero mismatched pixels (ADR-0016); golden size limits.

### TEST-VER-011 — Numerical stability sweeps

- **Verifies:** AC-VER-005.3, AC-VER-005.4, AC-VER-005.5, AC-VER-005.6
- **Method:** numerical. Scale equivariance with `TOL_IDENTITY` at `s` in {1e-6, 1, 1e6}; job-worker invariance at 1, 2, 4, 8 workers; extreme set; cancellation pairs against the TwoSum reference.

### TEST-VER-012 — Review record validation and pass rule

- **Verifies:** AC-VER-011.2
- **Method:** unit. Generates 1 000 review records and checks the validator accepts exactly the records the pass rule accepts.

### TEST-VER-013 — Golden change carries a review (gate G2)

- **Verifies:** AC-VER-009.4
- **Method:** static-analysis. Compares the manifest with its previous committed version; every changed `content_hash` needs an accepted `GoldenChange` review. Runs in the routine tier, so it is checked at gate G2.

### TEST-VER-014 — Data files are listed; full regeneration (heavy)

- **Verifies:** AC-VER-012.1, AC-VER-012.5
- **Method:** static-analysis, unit. Lists every file of each data directory against its manifest; in the heavy tier, regenerates the corpus and goldens into fresh directories and compares hashes.

### TEST-VER-015 — Data limits, network absence and path confinement

- **Verifies:** AC-VER-012.2, AC-VER-012.3, AC-VER-012.4
- **Method:** unit, static-analysis. Size sums and per-file limits; dependency trees of test binaries against the denied list, with the loopback exception of test-data.md §5; the 100 path vectors of `vectors/path-vectors.tsv`.

### TEST-VER-016 — Fuzz smoke runs

- **Verifies:** AC-VER-013.1, AC-VER-013.3
- **Method:** fuzz. Each target of fuzzing.md §2 for 60 seconds on x86-64 Linux, built with AddressSanitizer (`--sanitizer address`) and the cargo-fuzz defaults of debug assertions and overflow checks (no `-O`), with `-rss_limit_mb=2048` and `-timeout=5`; seeded over-limit input.

### TEST-VER-017 — Transition oracle detects a seeded fault

- **Verifies:** AC-VER-013.2
- **Method:** fuzz. Ten runs with distinct seeds against the `seeded-fault` build, whose fault double is described in fuzzing.md §5.

### TEST-VER-018 — Crash regressions

- **Verifies:** AC-VER-013.5
- **Method:** unit. Replays every regression input under `fuzz/corpus/*/regressions/` against its target's oracle.

### TEST-VER-019 — Command fixtures are complete

- **Verifies:** AC-VER-014.1, AC-VER-014.6
- **Method:** unit. Every registry command has a success fixture and a reachable fixture per error code; `NotUndoable` reasons are at least 20 characters; the generator's id list records the functions of `TEST-VER-019` (traceability.md §1).

### TEST-VER-020 — Command properties

- **Verifies:** AC-VER-014.2, AC-VER-014.3, AC-VER-014.4
- **Method:** property. Closed error set; undo and redo restoration of `undo_hash`; the project-change declaration of each fixture; boundary payload mutations without panic.

### TEST-VER-021 — MCP schemas, samples and output

- **Verifies:** AC-VER-014.5, AC-VER-016.1, AC-VER-016.2, AC-VER-016.5
- **Method:** mcp-contract. Meta-schema validation; success samples round-trip to commands; output validation; each command resolves to a tool.

### TEST-VER-022 — MCP negative vectors and tool names

- **Verifies:** AC-VER-016.3, AC-VER-016.4
- **Method:** mcp-contract. Negative vectors return -32602 with unchanged state; names match the pattern and the snapshot list.

### TEST-VER-023 — MCP transports, pinned version and pairing tokens

- **Verifies:** AC-VER-016.6, AC-VER-016.7, AC-VER-016.8
- **Method:** mcp-contract, static-analysis. Stdio, localhost HTTP and browser pairing sessions; a second use of a pairing token refused; an expired token refused; a disallowed Origin refused; protocol version constants.

### TEST-VER-024 — UI surfaces emit their commands without state change

- **Verifies:** AC-VER-015.1, AC-VER-015.2
- **Method:** ui-interaction. Each `ui:` surface through `egui_kittest`; state equality before and after.

### TEST-VER-025 — UI accessibility, shortcuts and GPU-free build

- **Verifies:** AC-VER-015.3, AC-VER-015.4, AC-VER-015.5
- **Method:** ui-interaction, unit, integration. Accessibility check over every panel; shortcut table conflicts; the UI test binaries built without the `wgpu` feature of `egui_kittest` and without a GPU adapter, every GPU request of the viewport tests received by the `NullGpu` double, and no GPU feature flag in the UI test targets.

### TEST-VER-026 — Catalogue structure

- **Verifies:** INV-VER-005
- **Method:** static-analysis. Checks that every criterion of REQ-VER-020 and REQ-VER-021 is named by at least one owner test entry once the owner's `tests.md` exists.

### TEST-VER-027 — Regression decision

- **Verifies:** AC-VER-017.3
- **Method:** unit. `regression_verdict` over 1 000 seeded triples against the table of performance.md §3.

### TEST-VER-028 — Performance protocol and output checks

- **Verifies:** AC-VER-002.1, AC-VER-017.1, AC-VER-017.2, AC-VER-017.6
- **Method:** perf-regression, integration. The run records against PERF's protocol counts (AC-VER-017.1); output hash on every invocation; cold and warm cache runs; seeded corruptions, each of which must be a miss recording `store.derived_corrupt` with the key, a recomputed output equal to the original output, and no change of any head, revision or document value (AC-VER-017.6; persistence AC-PER-093.2).

### TEST-VER-029 — Workload registration matches budgets

- **Verifies:** AC-VER-017.5
- **Method:** static-analysis. Compares the budget names of PERF with the registered workloads.

### TEST-VER-030 — Exclusion register

- **Verifies:** AC-VER-018.3
- **Method:** unit. Parses `coverage-exclusions.toml`; checks kinds, justification length, line ranges, invariant identifiers and the 2 % cap.

### TEST-VER-031 — Mutation score definition

- **Verifies:** AC-VER-019.3
- **Method:** unit. 1 000 seeded `MutationRun` values against the formula, including the `None` case.

### TEST-VER-032 — Coverage and mutation gates

- **Verifies:** AC-VER-018.1, AC-VER-018.2, AC-VER-019.1, AC-VER-019.2, AC-VER-019.4
- **Method:** static-analysis. Reads the llvm-cov report for the 22 core crates and the mutation report for the full and stack-diff runs; checks the job's target directory.

### TEST-VER-033 — Second reviewer for exclusions

- **Verifies:** AC-VER-018.4
- **Method:** static-analysis, inspection. The validator checks the label difference; the reviewer checks the justification of each entry.

### TEST-VER-034 — Every criterion and invariant has a test

- **Verifies:** AC-VER-022.1, AC-VER-022.2, AC-VER-022.6, INV-VER-005
- **Method:** static-analysis. Stage B items 3, 5 and the coverage of invariants.

### TEST-VER-035 — Method compatibility

- **Verifies:** AC-VER-022.3
- **Method:** static-analysis. Stage B item 4 against the table of the traceability file.

### TEST-VER-036 — Test id presence in code

- **Verifies:** AC-VER-022.4, AC-VER-022.5
- **Method:** static-analysis. Stage B items 1 and 2.

### TEST-VER-037 — Tier subset

- **Verifies:** AC-VER-002.3, INV-VER-006
- **Method:** static-analysis. Lists the tests with and without the `heavy` feature and compares.

### TEST-VER-038 — Method table and pinned tools

- **Verifies:** AC-VER-001.1, AC-VER-001.2, AC-VER-001.3
- **Method:** static-analysis, inspection. Counts the rows of the method table; compares pinned versions with the platform baseline; the reviewer checks the `inspection` uses of the round against the behaviour rule.

### TEST-VER-039 — Tier membership, concurrency and binary count

- **Verifies:** AC-VER-002.2, AC-VER-002.5, AC-VER-002.6, AC-VER-002.7
- **Method:** static-analysis. Tier attributes on every `#[test]`; CI job variables; test binary targets per crate from `cargo metadata` (test targets only; `[[bin]]` tool targets are not counted); the `cargo vet --locked` and `cargo deny check` runs of the static tier on seeded lock files, one with an unaudited and one with an unexempted dependency.

### TEST-VER-040 — Heavy and wasm runs are coordinator checks

- **Verifies:** AC-VER-002.4
- **Method:** inspection. Stack record names the coordinator's gate runs; agent records are checked.

### TEST-VER-041 — Independence of references

- **Verifies:** AC-VER-005.7
- **Method:** inspection. Reviewer checks each approximate test's `reference:` comment and function.

### TEST-VER-042 — Approximate criteria state numbers

- **Verifies:** AC-VER-005.2
- **Method:** static-analysis. Scans every approximate criterion of the specification for a numeric tolerance.

### TEST-VER-043 — Stale snapshots fail in CI

- **Verifies:** AC-VER-010.1
- **Method:** snapshot. Five seeded snapshot differences with `CI` set and `INSTA_UPDATE=no`.

### TEST-VER-044 — Public surfaces have snapshots

- **Verifies:** AC-VER-010.2
- **Method:** static-analysis. Checks the five snapshot files of the snapshot surfaces list.

### TEST-VER-045 — Public surface change review

- **Verifies:** AC-VER-010.3, AC-VER-010.4
- **Method:** static-analysis, inspection. The validator checks the `diff_hash` of each `PublicSurfaceChange` record; the reviewer reads each snapshot diff.

### TEST-VER-046 — Rubric judgement of reference scenes

- **Verifies:** AC-VER-011.1
- **Method:** human-visual. Reviewer records each reference scene's six scores and decision with the golden's content hash.

### TEST-VER-047 — Palette, dither, outline, silhouette and depth measurements

- **Verifies:** AC-VER-011.3, AC-VER-011.4, AC-VER-011.5
- **Method:** unit. Palette membership and count; dither regions; outline widths; key-pose distinctness; silhouette masks; depth order.

### TEST-VER-048 — Review judge is not the implementer

- **Verifies:** AC-VER-011.6
- **Method:** static-analysis. The validator checks each review record's reviewer and implementer labels.

### TEST-VER-049 — Data provenance

- **Verifies:** AC-VER-012.6, AC-VER-012.7
- **Method:** static-analysis, inspection. The validator checks that each data file has a provenance entry and that each `ThirdParty` entry has a source and a licence; the reviewer reads each third-party licence.

### TEST-VER-050 — Fuzz on Linux only

- **Verifies:** AC-VER-013.4
- **Method:** static-analysis. CI configuration check for fuzz jobs.

### TEST-VER-051 — Fuzz oracles depend only on input and result

- **Verifies:** INV-VER-008
- **Method:** static-analysis. Scans each fuzz target's oracle for clock, environment, file and global-state access.

### TEST-VER-052 — Performance workload output depends only on input

- **Verifies:** INV-VER-009
- **Method:** replay. Runs each workload with cold and warm caches and with 1, 2, 4 and 8 threads, and repeated invocations; compares output hashes; a workload with a differing output fails.

### TEST-VER-053 — Dry-run steps rejected; fixtures match their constants

- **Verifies:** AC-VER-007.6
- **Method:** replay, unit. Rejects a corpus of 1 000 logs with one `DryRun` step each; checks that the vectors `V-EMPTY-DOCUMENT` and `V-SPRITE-4X4` of `vectors/fixture-hashes.tsv` equal the `state_hash` of the built fixtures `empty_document` and `sprite_4x4`, and that the file is absent or hash-mismatched only as a failure.

### TEST-VER-054 — Export hashes agree across platforms

- **Verifies:** AC-VER-008.5
- **Method:** conformance. Compares the `export_hash` of every export step in each platform's report with the native reference platform.

### TEST-VER-055 — Fuzz target bijection and oracle rows

- **Verifies:** AC-VER-013.6, AC-VER-013.7
- **Method:** static-analysis. Compares the files of `fuzz/fuzz_targets/`, the `[[bin]]` entries and the rows of fuzzing.md §2 with the decoder registry, and checks each oracle cell is non-empty.

### TEST-VER-056 — Non-finite numbers are rejected

- **Verifies:** AC-VER-014.7
- **Method:** property. Substitutes `NaN`, `+inf` and `-inf` into every `f64` payload field of every success case, direct and after JSON deserialisation; checks the declared typed error and the unchanged state.

### TEST-VER-057 — Mixed-sign ULP distance

- **Verifies:** AC-VER-005.8
- **Method:** unit. Random opposite-sign pairs and the fixed pairs against the key formula; symmetry; `None` only for non-finite input.

### TEST-VER-058 — Quantisation midpoints and palette corpus declarations

- **Verifies:** AC-VER-004.5
- **Method:** exhaustive. Enumerates the 765 quantisation values and checks the rounding of each midpoint; checks the palette corpus declarations of property-exhaustive.md §2.4 against the budget sums.

### TEST-VER-059 — Load decision on recorded fixtures

- **Verifies:** AC-VER-017.4
- **Method:** unit. Evaluates the verdict of the regression decision on 100 committed run records, half carrying PERF's void flag; the voided records yield `Missing`; no load is generated.

### TEST-VER-060 — GPU frame output, preview bound and baseline reset

- **Verifies:** AC-VER-017.7, AC-VER-017.8
- **Method:** replay, integration. Per-frame `pixel_delta` against the canonical frames, zero mismatched pixels; the reset cases with and without an accepted review record.

### TEST-VER-061 — GPU result fields: p99 and slow-frame profile

- **Verifies:** AC-VER-017.9
- **Method:** unit. Checks that every `PerfResult` of a `GpuFrameSequence` holds p50, p95, p99 and six `SlowFrameProfile` entries with one duration per pass.

### TEST-VER-062 — Covered-excluded arithmetic

- **Verifies:** AC-VER-018.1, AC-VER-018.2
- **Method:** static-analysis, unit. Computes the net covered and net total counts of §2 of coverage-mutation.md on seeded reports that include covered excluded lines; checks the equality of AC-VER-018.1 and 018.2 on each.

### TEST-VER-063 — Headless PNG decodes to golden pixels

- **Verifies:** AC-VER-009.6
- **Method:** golden-image. Decodes each headless PNG of the request corpus and compares its pixels with the golden's `pixels`.

### TEST-VER-064 — Ramp, dither, key-pose and layer measurements

- **Verifies:** AC-VER-011.7, AC-VER-011.8, AC-VER-011.9, AC-VER-011.10
- **Method:** unit. Ramp order of the render's ramps; dither presence at every allowed boundary; key-pose masks against both neighbours; OKLab lightness separation of adjacent layers.

### TEST-VER-065 — Committed manifests match committed files (routine)

- **Verifies:** AC-VER-012.8
- **Method:** unit. Hash comparison of every listed file of every manifest against its recorded hash, with no regeneration.

### TEST-VER-066 — Generated test ids and function counts

- **Verifies:** AC-VER-022.7
- **Method:** static-analysis. Checks that each generated test function carries exactly one id from the generator's list and that the traceability report records the count per id.

### TEST-VER-067 — Agreement between emitted Rust and the Noema reference machine

- **Verifies:** AC-VER-001.4
- **Method:** conformance. For each function of the catalogue of test-kinds-tooling.md §1.2, runs the agreement check on every input of its set X in the agreement record of the stack tip, and checks the catalogue against the function list of security/tests.md; the property, exhaustive and fuzz tests of those functions run on the emitted code as regression.

### TEST-VER-068 — Wide integer algorithms against a 128-bit reference

- **Verifies:** AC-VER-004.6
- **Method:** property. Every `Wide<2>` and `Wide<3>` operation on the boundary words of each 32-bit word, plus 1 000 routine or 100 000 heavy operand tuples drawn by the stream rule, compared with the `u128` and `i128` reference in the test crate.

### TEST-VER-069 — Specification validator rules and their negative fixtures

- **Verifies:** AC-VER-023.1, AC-VER-023.2, AC-VER-023.3, AC-VER-023.4, AC-VER-023.5, AC-VER-023.6
- **Method:** static-analysis. Runs `tools/specval.py --check --area <CODE>` on the committed tree and on every fixture of the negative fixture sets of validator-fixtures.md (backtick-quoted identifier fragments, cross-area and duplicate definitions, criteria and invariants with no TEST, dangling codes in `Errors` fields and orphaned `err:` codes, the seven plan integrity steps, and the anti-tautology and harness rules of the formal criteria), and checks that each seeded defect is reported at its line and that no unseeded line is reported. Checks the fixture counts: 32 in `r1` (sixteen forms in two positions), 5 in `r2`, 21 in `r3`, 23 in `r4`, 8 in `r5` and 12 in `r6`; a different count is a failure.

### TEST-VER-070 — pixel editor 1.3.18 recorded fixtures

- **Verifies:** AC-VER-024.1, AC-VER-024.2, AC-VER-024.3
- **Method:** snapshot, conformance. Reads the three blend files, `opacity-order.tsv` and the six palette files of `vectors/pixel-editor-1.3.18/`, checks line counts and the manifest hashes, regenerates the input columns from the stream rule and compares them with the files, then compares RAS's results with the recorded columns and palette chunks exactly; an absent file is reported as unrecorded.

### TEST-VER-082 — Run sets of whole-run criteria are budgeted and logged separately

- **Verifies:** AC-VER-017.10
- **Method:** perf-regression. Reads the run log of a round: for each whole-run criterion of the performance tier checks that the log holds three `RunRecord` values with `run_index` 0, 1, 2, each with N samples (3N in all) and that the gate's run count equals 3N; feeds the three seeded logs (a missing set, a set with N - 1 samples, two sets merged into one record) and checks that each verdict is refused.
