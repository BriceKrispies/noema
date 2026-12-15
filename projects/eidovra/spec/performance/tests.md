# Performance tests

Owner: PERF. Subsystem index: [index.md](index.md). Test strategy and the stack gate belong to VER
(`verification/`); the identifiers below are PERF's and name the tests that verify this subsystem's
acceptance criteria.

Methods follow `traceability/identifiers.md` §5. A `perf-regression` test runs the harness of
[measurement.md](measurement.md) on the class named in the criterion; it is never run per change
(REQ-PERF-064). A `unit`, `property`, `static-analysis` or `replay` test runs on the cheap check or on
the stack, as VER assigns; none of them measures time, except the statistics tests, which measure nothing.

## 1. Test catalogue

### TEST-PERF-001 — Statistics on known vectors
- **Verifies:** AC-PERF-061.1, AC-PERF-062.1
- **Method:** unit. Nearest-rank percentiles, median, scaled MAD and the seeded bootstrap interval are checked against 20 hand-computed vectors, including n = 1, n = 2 and tied values. Exact equality.

### TEST-PERF-002 — Probe and class records
- **Verifies:** AC-PERF-001.1, AC-PERF-001.2, INV-PERF-001
- **Method:** unit. The 12 single-field mismatch probes and the `HW-A` equal probe of AC-PERF-001.1 are fed to the probe comparator; the four class records are checked for completeness.

### TEST-PERF-003 — Idle and load gates
- **Verifies:** AC-PERF-002.1, AC-PERF-002.2
- **Method:** integration. The start decisions (AC-PERF-002.1) replay recorded idle utilisation traces, and the void decisions (AC-PERF-002.2) replay ten recorded load traces, captured once from a host under competing load and stored as fixtures; each of those traces is the injected load of one test run. The start and void decisions of the gate's sampler are compared with the decisions stated for each trace. No load is generated on the host, and the replayed traces are the only load source of this test.

### TEST-PERF-004 — Workload construction and manifests
- **Verifies:** AC-PERF-003.1, AC-PERF-003.2, AC-PERF-004.1, AC-PERF-005.1, INV-PERF-002
- **Method:** replay (the four builds of AC-PERF-003.1 for each of the 14 workloads of its replay set, each workload's manifest) and unit (counts, stored bytes, refusal on 10 injected mismatches). Static-analysis confirms that the `eidovra-workloads` crate reaches the domain only through its constructors and commands.

### TEST-PERF-005 — Startup
- **Verifies:** AC-PERF-010.1, AC-PERF-010.2, AC-PERF-010.3
- **Method:** perf-regression. Process launches (native) and navigations (browser) are timed to the first presented frame on the classes of the criteria, in run sets of measurement.md §2.1, and each verdict is the median of three run sets.

### TEST-PERF-006 — Brush input-to-photon and stage bounds
- **Verifies:** AC-PERF-011.1, AC-PERF-011.2, AC-PERF-011.3, AC-PERF-011.4, AC-PERF-011.5, AC-PERF-051.6, INV-PERF-009
- **Method:** perf-regression. 1000 dabs of `WL-DAB-SPR` (`WL-SPR-A` at zoom 4) with the stamps of [input-to-photon.md](input-to-photon.md) §1; end-to-end and stage percentiles per class.

### TEST-PERF-007 — Stroke commit and undo timings
- **Verifies:** AC-PERF-012.1, AC-PERF-013.1, AC-PERF-013.2
- **Method:** perf-regression for timings (`WL-STK` commits, `WL-UNDO-100` undo and redo). Unit for the allocation count of AC-PERF-013.2 (zero new tile payloads during undo and redo, measured by the counting allocator).

### TEST-PERF-008 — Viewport frame intervals and draw calls
- **Verifies:** AC-PERF-014.1, AC-PERF-014.2, AC-PERF-014.3, AC-PERF-014.4, AC-PERF-014.5, AC-PERF-054.4, AC-PERF-054.5
- **Method:** perf-regression. 120 warm-up and 600 measured frames at each view; the draw-submission count of the forest view is read from the GPU adapter's submission counter. For AC-PERF-054.4 and AC-PERF-054.5, each measured frame reads `qry:render.pass_timings` (`rendering/commands.md`), whose result carries `PassTimings.dispatches` (`rendering/gpu-architecture.md` section 4), and the run records, in microseconds, the p95 of the entry named `cs_depth_max`, `cs_ordinal_min` and `cs_resolve` (G1) and, when shadows are on, `cs_shadow_depth_max` (G2). The run record also lists the features reported `Degraded` (AC-PERF-054.5).

### TEST-PERF-009 — Large raster operations
- **Verifies:** AC-PERF-015.1, AC-PERF-015.2, AC-PERF-015.3, AC-PERF-015.4
- **Method:** perf-regression on `REF-ST` and `HW-A` for the flatten, fill and composite workloads.

### TEST-PERF-010 — Timeline operations and playback
- **Verifies:** AC-PERF-016.1, AC-PERF-016.2, AC-PERF-016.3, AC-PERF-016.4
- **Method:** perf-regression. Seeks at frames drawn by the stream `perf.seek` (AC-PERF-016.1), playback of 600 frames with the missed-presentation count, the insert and duration transactions.

### TEST-PERF-011 — MCP batch throughput
- **Verifies:** AC-PERF-028.1, AC-PERF-028.2, AC-PERF-028.3
- **Method:** perf-regression through the headless host. The `WL-MCP` transaction, the envelope decode and the `qry:app.status` round trip over localhost.

### TEST-PERF-012 — Browser transfer, workers and stalls
- **Verifies:** AC-PERF-026.1, AC-PERF-026.2, AC-PERF-026.3
- **Method:** unit for the worker count (32 values of `hardwareConcurrency`), perf-regression for the frame stall count, and an exact byte count of the gzip-9 bundle for AC-PERF-026.1.

### TEST-PERF-013 — Generator evaluation
- **Verifies:** AC-PERF-017.1, AC-PERF-017.2, AC-PERF-017.3
- **Method:** perf-regression on `WL-GEN`: cold job wall time, inline parse and validate, inline single-parameter edit.

### TEST-PERF-014 — Incremental regeneration timings
- **Verifies:** AC-PERF-018.2, AC-PERF-018.3, AC-PERF-018.4
- **Method:** perf-regression for the edit and scatter timings. The exact closure of AC-PERF-018.1 is checked by TEST-PERF-029.

### TEST-PERF-015 — Physics budgets
- **Verifies:** AC-PERF-019.1, AC-PERF-019.2, AC-PERF-019.3
- **Method:** perf-regression with the scenes of `physics/tests.md` TEST-PHY-050 (Scene A) and `physics/performance.md` §4 (Scene B), on `REF-ST` for the step and build and on `HW-A` for the inline and job values.

### TEST-PERF-016 — Forest queries and canonical forest render
- **Verifies:** AC-PERF-020.1, AC-PERF-020.2, AC-PERF-020.3
- **Method:** perf-regression for ray picks and the visible set on `WL-FOR-L`; the canonical render job of `WL-CAN-VIEW`. The ENV byte figures of [memory.md](memory.md) §6 are checked by the same runs.

### TEST-PERF-017 — Asset library open and query
- **Verifies:** AC-PERF-021.1, AC-PERF-021.2
- **Method:** perf-regression on `WL-LIB`.

### TEST-PERF-018 — Scene edits and adopted DATA and EDIT times
- **Verifies:** AC-PERF-022.1, AC-PERF-022.2, AC-PERF-022.3, AC-PERF-022.4, AC-PERF-022.5
- **Method:** perf-regression for the transitions on `WL-FOR-M`, and for `validate.asset` and world transforms on `WL-ASSET-MAX`, and for the effective-tree composition with 1000 overrides.

### TEST-PERF-019 — Asset compilation
- **Verifies:** AC-PERF-029.1, AC-PERF-029.2, AC-PERF-029.3, AC-PERF-029.4
- **Method:** perf-regression for the cold single asset and the cold full library; exact count of job steps for the warm recompilation (AC-PERF-029.3).

### TEST-PERF-020 — Budget constants
- **Verifies:** AC-PERF-027.1, AC-PERF-027.2, AC-PERF-030.2, INV-PERF-003
- **Method:** unit for the 22 values of budgets.md section 2 (AC-PERF-027.1); static-analysis for the single definition and for the no-state rule (no budget check writes into state).

### TEST-PERF-021 — Animation machine step budget adopted
- **Verifies:** AC-PERF-030.1
- **Method:** perf-regression. The ANI machine of `animation/state-machine.md` AC-ANI-040.1 (1024 transitions, 16 conditions), on `REF-ST`, p95 at most 1 ms; the comparison count is verified exactly by the owner's test. This test also records the adoption rows of `budgets.md` §3 as covered.

### TEST-PERF-022 — Undo retention
- **Verifies:** AC-PERF-023.1, AC-PERF-023.2, AC-PERF-023.3
- **Method:** perf-regression for the retained bytes of `WL-UNDO-100` and `WL-UNDO-1000`; property for the sharing count of AC-PERF-023.3 against the reference walk and the upper bound (ADR-1069).

### TEST-PERF-023 — Pre-allocation refusal of oversized jobs
- **Verifies:** AC-PERF-031.1, AC-PERF-031.2
- **Method:** unit. Twenty render requests of 2048 × 2048 with `F = MAX_FRAGMENT_ENTRIES`, whose planned bytes exceed `JOB_BYTE_BUDGET_BROWSER` (memory.md §3); the allocation counter is read before and after each refusal. Measured peaks of the render jobs of AC-PERF-031.2 are read from the counting allocator's job attribution (`memory.md` §3.1).

### TEST-PERF-024 — Working sets and the no-double-count rule
- **Verifies:** AC-PERF-024.1, AC-PERF-024.2, AC-PERF-024.3, INV-PERF-004
- **Method:** perf-regression for the native and browser working sets with the derived cache at its budget; unit for the partition of bytes into the three pools.

### TEST-PERF-025 — GPU bounds and steady-state allocation
- **Verifies:** AC-PERF-025.1, AC-PERF-025.2, AC-PERF-025.3
- **Method:** perf-regression with the GPU allocation counter of `eidovra-gpu` over 600 measured frames after 120 warm-up frames.

### TEST-PERF-026 — Structural sharing
- **Verifies:** AC-PERF-040.1, AC-PERF-040.2, AC-PERF-040.3, INV-PERF-005
- **Method:** property for the touched-tile allocation count and pointer identity over 500 random strokes; perf-regression for the copy budget of `WL-STK`; property for canonical-encoding equality of shared and deep-copied values.

### TEST-PERF-027 — Index exactness and chunk equality
- **Verifies:** AC-PERF-041.1, AC-PERF-041.2, AC-PERF-041.3, AC-PERF-042.1, AC-PERF-042.2
- **Method:** property against brute force for the BVH, the scene index and the broad phase; property for stripe equality; replay for the scatter union (the owner's proof, `TEST-ENV-029`, is cited by the criterion).

### TEST-PERF-028 — Memoization transparency
- **Verifies:** AC-PERF-043.1, AC-PERF-043.2, AC-PERF-043.3
- **Method:** property over 1000 random requests per kind, and over `WL-GEN` and the forest scatter with a 1 MiB budget, and over random edits of cels not overlapping a tile.

### TEST-PERF-029 — Exact downstream closures
- **Verifies:** AC-PERF-018.1, AC-PERF-044.1, AC-PERF-044.2
- **Method:** property. 500 random generator node edits against a reference traversal (AC-PERF-044.1, and the `WL-GEN-EDIT` closure of AC-PERF-018.1); 200 random scatter rule edits against the key comparison (AC-PERF-044.2).

### TEST-PERF-030 — Job step bounds and unit sums
- **Verifies:** AC-PERF-045.1, AC-PERF-045.2
- **Method:** perf-regression (the recorded step units on the reference inputs of all twenty `JobKind` variants, with every form and phase of `Geometry` on `WL-GEO-CHK`, `WL-GEO-SUB`, `WL-GEO-TRI` and `WL-GEO-BVH`, `techniques-incremental.md` §4) and property (sum of units against a separate counter over 100 generated inputs per kind).

### TEST-PERF-031 — Goldens and the no-scene-path rule
- **Verifies:** AC-PERF-052.1, AC-PERF-052.2, INV-PERF-006
- **Method:** replay of every golden image of the verification suite, before and after a performance change, byte comparison; static-analysis for the absence of scene-specific paths and of hidden caches.

### TEST-PERF-032 — Core purity of parallelism and job equality
- **Verifies:** AC-PERF-047.1, AC-PERF-047.2, INV-PERF-007
- **Method:** static-analysis of the emitted core crates' dependency graph and sources (a regression check of the purity that Noema's kernel guarantees, ADR-0015); replay of `WL-FOR-S` scatter, `WL-LIB` compile and `WL-CAN-256` stripes with 1, 2, 4, 8 and 16 workers.

### TEST-PERF-033 — Fixed-tree reduction
- **Verifies:** AC-PERF-046.1, AC-PERF-046.2, AC-PERF-046.3
- **Method:** property over 10 000 random `f64` sequences, comparing `fixed_tree_reduce` with `fixed_tree_reduce_parallel` at 1 to 16 pool workers; agreement of the emitted `fixed_tree_reduce` with Noema's reference machine on 1000 of those sequences (ADR-0015); property on the recorded application sequence for a non-associative operation; unit for the empty and single-element cases.

### TEST-PERF-034 — Instanced batches and viewport purity
- **Verifies:** AC-PERF-048.1, AC-PERF-048.2, INV-PERF-008
- **Method:** perf-regression for the submission count on `WL-FOR-L` over 600 frames; property for the instance buffer equal to the visible set; static-analysis that no GPU type is written into `AppState`.

### TEST-PERF-035 — Upload bytes and cap
- **Verifies:** AC-PERF-049.1, AC-PERF-049.2, AC-PERF-049.3
- **Method:** perf-regression for the 1000 dabs of `WL-DAB-SPR` (upload bytes per frame); exact count for the 1000-tile burst of `WL-LRG`; property for the staleness bound over 1000 change sequences (AC-PERF-049.3).

### TEST-PERF-036 — Atlas limits, capacity and exactness
- **Verifies:** AC-PERF-050.1, AC-PERF-050.2, AC-PERF-050.3
- **Method:** unit for page creation on the fallback limits (20 creations); property over 2000 random viewport sizes from 640 × 480 to 3840 × 2160 on the 16-pixel grid; property for the atlas-equals-canonical bytes of 2000 random tiles (AC-PERF-050.3), read back from the atlas slots.

### TEST-PERF-037 — Brush path non-blocking and stamps
- **Verifies:** AC-PERF-051.1, AC-PERF-051.2, AC-PERF-051.3, AC-PERF-051.4, AC-PERF-051.5, INV-PERF-009
- **Method:** unit for the blocking-wait counter over the 1000 dabs of `WL-DAB-SPR`; perf-regression for same-frame completion; property for monotonic stamps; unit for the preview-equals-commit pixels and the one-entry-per-stroke count (AC-PERF-051.3, 051.4); unit for the zero preview count past the 1000th point (AC-PERF-051.5).

### TEST-PERF-038 — Sampling protocol
- **Verifies:** AC-PERF-060.1, AC-PERF-060.2
- **Method:** unit. Ten test runs per benchmark kind; the recorded warm-up count, sample count and run count of each are compared with the protocol.

### TEST-PERF-039 — Verdict, regression and false-alarm rules
- **Verifies:** AC-PERF-061.1, AC-PERF-061.2, AC-PERF-062.1, AC-PERF-062.2, AC-PERF-062.3
- **Method:** unit for the verdict and rule tables (1000 synthetic triples and 1000 synthetic pairs); property for the false-alarm count over 200 synthetic pairs from one known distribution (AC-PERF-062.2); unit for the baseline rules (AC-PERF-062.3).

### TEST-PERF-040 — Clock placement and resolution record
- **Verifies:** AC-PERF-063.1, AC-PERF-063.2
- **Method:** static-analysis for clock APIs outside the allowed modules; unit for the resolution record of 10 000 consecutive reads, present in 100 of 100 runs.

### TEST-PERF-041 — Gate placement and failure report
- **Verifies:** AC-PERF-064.1, AC-PERF-064.2
- **Method:** unit on the run log format of each stack (one invocation per required class) and on the failure report for 10 injected failures.

### TEST-PERF-042 — Pack open on HW-A
- **Verifies:** AC-PERF-065.1
- **Method:** perf-regression. Opens `WL-PACK-A` (1 000 000 records, file length from its manifest) with the harness of [measurement.md](measurement.md) on `HW-A`, 20 runs after the warm-up of AC-PERF-060.1, and reports the 95th percentile of the open time.

### TEST-PERF-043 — Undo-stack rebuild on HW-A
- **Verifies:** AC-PERF-066.1, AC-PERF-066.2
- **Method:** perf-regression. Opens `WL-OPEN-HIST` 20 times on `HW-A` and reports the p95 of the History step time (AC-PERF-066.1). The objects read by the History step are counted by the store's read counter in each run and compared exactly with `DAG_WALK_MAX` + 2 × 100 × 1 per document (AC-PERF-066.2).

### TEST-PERF-044 — Exact GPU visibility
- **Verifies:** AC-PERF-054.1, AC-PERF-054.2, AC-PERF-054.3, AC-PERF-054.6, INV-PERF-008
- **Method:** replay for AC-PERF-054.1: the GPU winner buffers after pass 2 of 10 frames of `WL-SPR-A` at zoom 4 and of the `WL-VIEW` view of `WL-FOR-M` are compared pixel by pixel with the canonical winner rule. Unit for AC-PERF-054.2: the byte count of the visibility buffers equals 8 × W × H for the view sizes of the criterion. Static-analysis for AC-PERF-054.3: the pipeline descriptions of the GPU adapter are scanned for depth-stencil state, and only the overlay pipelines of `techniques-gpu.md` §4 carry it. Unit for AC-PERF-054.6: the per-frame dispatch names and counts and the winner buffer byte counts equal the counts of the criterion.

### TEST-PERF-045 — Environment operations on HW-A
- **Verifies:** AC-PERF-053.1, AC-PERF-053.2, AC-PERF-053.3, AC-PERF-053.4
- **Method:** perf-regression. Each operation of `budgets-scale.md` §9 is run on `WL-FOR-M` with the harness on `HW-A`, with the sample counts stated in its criterion, and the p95 of the transition time (or of the call time for the queries) is compared with its bound.

### TEST-PERF-046 — The canvas composite
- **Verifies:** AC-PERF-067.1, AC-PERF-067.2, AC-PERF-067.3, AC-PERF-067.4, AC-PERF-067.5
- **Method:** property for AC-PERF-067.1 and 067.2: the 10 000 sequences of TEST-ARCH-012 are replayed and `composite.consistent` is checked on every resulting state and `composite.damage_holds` on every pair of consecutive states. Static-analysis for AC-PERF-067.3: the definitions reachable from `view.viewport` in the translation of `tools/eidovra-spec` are searched for `map.values` applied to `cels(...)`, and those reachable from `app.view` for calls of `composite.full`, `composite.pixel` and `composite.refresh`. Perf-regression for AC-PERF-067.4 and 067.5: `tools/eidovra-soak/soak.py` runs the `soakD` and `pilot64` scripts on the built application with `NOEMA_TELEMETRY` and reports the median view time at 1 and 13 layers and at 64 x 64.

## 2. Coverage

Every acceptance criterion of this subsystem appears in at least one `Verifies` field above. Every
invariant appears in at least one. The validator checks that each `Verifies` target exists; the coverage
of this list is checked by reading the `Verifies` fields against the criteria of the files of this
directory.

## 3. Quality rules for tests of this subsystem

- A perf-regression test reports percentiles of the run records of [measurement.md](measurement.md) §9 and never a single sample.
- A test that uses a workload uses it through `eidovra-workloads` and checks its manifest first (TEST-PERF-004).
- A test never weakens a bound to pass: a bound changes only by a recorded decision that edits the criterion and its ADR.
- Tests of performance optimizations also run the golden replay of TEST-PERF-031.
- Core behaviour is checked by agreement: the emitted Rust of each core definition must agree with Noema's
  reference machine on the same inputs, and the subsystem criteria of this directory are checked on that
  emitted code (ADR-0015). The static-analysis tests of this file are regression checks of the emitted code.
- The output of an exact GPU path is compared exactly, never by tolerance: the viewport's bytes equal the canonical bytes (ADR-0016,
  AC-PERF-050.3). A GPU preview (`contracts.md` §13, ADR-1561) is not compared byte for byte.
