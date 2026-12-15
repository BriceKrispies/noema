# Performance architecture (PERF)

Owner: PERF. Area code `PERF`, identifiers `REQ-PERF-001` to `REQ-PERF-064`, `AC-PERF-*`, `INV-PERF-*` and
`TEST-PERF-*`, ADRs `ADR-1050` to `ADR-1086`. This index covers the twenty template sections of
`spec/README.md` in order. Focused files:

| File | Covers |
|---|---|
| [hardware.md](hardware.md) | Reference hardware classes HW-A, HW-B, HW-C-GPU and REF-ST; probe and quiet-machine rules; reference runner inventory (§3a) |
| [workloads.md](workloads.md) | Seeded reference workloads, manifests and the catalogue of sizes and counts |
| [expanded-workloads.md](expanded-workloads.md) | Workload assumptions, workloads, budgets and memory accounts of the expanded product (REQ-PERF-100 to 108) |
| [budgets.md](budgets.md) | Shared budget constants, budgets adopted from other owners, index of every budget |
| [budgets-interactive.md](budgets-interactive.md) | Startup, brush, stroke and undo, viewport, large sprites, timelines, MCP batches, browser |
| [budgets-scale.md](budgets-scale.md) | Generators, incremental regeneration, physics, forests, asset libraries, scene edits, compilation, environment edits and queries (§9) |
| [memory.md](memory.md) | Memory pools, undo retention, job byte peaks, GPU memory, adopted ENV and EDIT byte figures |
| [input-to-photon.md](input-to-photon.md) | The brush path, its stamps, stage bounds, inline flatten and the non-blocking rule |
| [techniques-structural.md](techniques-structural.md) | Structural sharing, spatial indexing and chunk sizes |
| [techniques-incremental.md](techniques-incremental.md) | Memoization keys, invalidation by key, exact closures, bounded job steps, output preservation |
| [parallelism.md](parallelism.md) | Where parallelism may appear and the fixed-tree reduction |
| [techniques-gpu.md](techniques-gpu.md) | Instancing, uploads, the tile atlas, exact visibility passes (REQ-PERF-054) and the degraded fallback without compute |
| [measurement.md](measurement.md) | Sampling protocol, statistics, budget and regression rules, clock, gate placement, run record |
| [tests.md](tests.md) | Test catalogue TEST-PERF-001 to TEST-PERF-046 |
| [_interfaces.md](_interfaces.md) | Consumes, Provides and contract issues |

## 1. Purpose

PERF makes the performance requirements of the brief measurable and keeps the design that meets them
explicit. It fixes three things: the machines and workloads on which every number is measured, the budgets
themselves as bounds on percentiles, and the techniques (structural sharing, memoization, bounded jobs,
deterministic parallelism, GPU instancing and uploads) that let the functional core meet the budgets without
mutating state. It states no measured result. Every budget is a requirement to be verified by the harness.

Under ADR-0015 the functional core that these budgets measure is authored as Noema definitions and emitted as
Rust and WGSL. Where this directory says "core" or names a core crate, it means that emitted code, and the
purity rules that the emitted code must keep are regression checks against Noema's kernel guarantee. Budgets are
measured on the emitted code and on the trusted runtime; the GPU output is held to exact agreement with the
canonical output (ADR-0016).

## 2. Scope

- The budgets of the brief's section 18: startup, brush responsiveness, viewport rendering, large sprite
  documents, large animation timelines, generator evaluation, incremental regeneration, physics simulation,
  large forests of trees, bushes, rocks and field patches (`workloads.md` §3.1 lists what version 1 does not measure), large asset libraries, scene editing, undo history, memory, GPU memory, browser execution,
  MCP batch operations and asset compilation.
- The functional techniques named by the brief: structural sharing, spatial indexing, dependency
  invalidation, incremental evaluation, parallel computation, GPU acceleration, instancing, and caching.
- The benchmark harness, the statistics, the regression gate and the performance tests.
- The budgets that other owners stated and asked PERF to measure (`budgets.md` §3).

## 3. Responsibilities

- Define the reference hardware classes and workloads, and keep them reproducible (`hardware.md`, `workloads.md`).
- Define every performance budget with its class, workload, percentile and tolerance (budget files).
- Define the shared constants of the budget table and their single definition (`budgets.md` §2).
- Define the memoization granularity, the work units of jobs and the byte budgets used by the owners (`techniques-incremental.md`, `budgets.md`).
- Define the sharing, indexing and chunking rules and the deterministic reduction (`techniques-structural.md`, `parallelism.md`).
- Define the GPU batching, upload and atlas rules of the viewport (`techniques-gpu.md`).
- Define the measurement protocol, statistics, gates and run record (`measurement.md`).
- Verify every budget with `perf-regression` tests on its class, and every optimization against the goldens (`tests.md`).

## 4. Explicit non-responsibilities

- PERF does not define domain behaviour, data layouts or algorithms of the owners. A data structure is specified by its owner (DATA, RAS, GEO, ENV, PHY, REN); PERF specifies its sharing or access rule and its budget.
- PERF does not own the error codes of a budget refusal; the owner whose limit is exceeded owns the code (`_interfaces.md`, CI-PERF-01).
- PERF does not own the test strategy, the stack gate or the golden image set; VER does. PERF owns the performance tests and their criteria.
- PERF does not own the GPU renderer's features, the render pipeline or the viewport layout (REN, UI). It states the budgets they must meet.
- PERF does not choose a vendor or a product for the reference machines; it defines the rows that a machine must meet.
- PERF does not measure the photons on the screen. The brush budget is stated to the `present` call (ADR-1058).

## 5. Dependencies

PERF depends on ARCH (derived store, job protocol, runtime loop, crate graph), DATA (hashes, tree limits),
RAS (tiles), PXL (commands and stroke model), REN (canonical flatten, GPU adapter), ENV (instances, regeneration,
spatial index), PHY (scenes and step model), SYN (generator graphs and fuel), EDIT, EXP, ANI, PER, PLAT, MCP,
UI, VER, SEC and AUTO. The list and what is needed from each is in [_interfaces.md](_interfaces.md) (Consumes).
PERF depends on no other owner's measured numbers beyond the budgets it adopts.

## 6. Data structures

The types of PERF are listed in the files that define them:

- `HardwareClass`, `CpuSpec`, `GpuSpec`, `DisplaySpec`, `BrowserSpec` (`hardware.md` §2).
- `ReferenceWorkload`, `WorkloadFamily`, `WorkloadManifest` (`workloads.md` §§2–3).
- `BudgetConstant` (`budgets.md` §2).
- `FlattenedTileKey` (`techniques-incremental.md` §1).
- `ReductionTree` (`parallelism.md` §2, with the evaluators `fixed_tree_reduce` in the core and `fixed_tree_reduce_parallel` in the job adapter).
- `MemoryAccount` (`memory.md` §1).
- `RunRecord`, `BenchmarkSummary`, `Verdict` (`measurement.md` §§9).

The data structures of the application are owned elsewhere and are not repeated here; the sharing rules that
apply to them are in `techniques-structural.md` §1.

## 7. Public interfaces

PERF exposes no commands or queries (`_interfaces.md`). Its public interfaces are:

- The constants of `eidovra-base::budgets`, read by owners' code.
- `fixed_tree_reduce`, called by core reductions.
- The workload builders of `eidovra-workloads` (ADR-1076), called by the harness and by tests.
- The harness entry point of the tool crate `eidovra-bench`, whose command name is AUTO's (`_interfaces.md`, AUTO).

## 8. Functional transformations

- Workload construction: `(PERF_WORKLOAD_ROOT, workload id) → fixture value` by the formulas of `workloads.md` §3, pure.
- Summary: `sample set → BenchmarkSummary` by the statistics of `measurement.md` §4, pure, in the tool crate.
- Verdict: `(run-set p95 triple, bound) → Verdict` by `measurement.md` §6, pure; for the p99 bound of REQ-PERF-011 the run-set p99 triple is used (ADR-1080).
- Stroke pipeline: `dab → (state, effects)` with the inline flatten of `input-to-photon.md` §2, pure.
- Reduction: `sequence → value` by `fixed_tree_reduce`, pure.

## 9. Algorithms

- Nearest-rank percentiles and the seeded bootstrap of the median (`measurement.md` §4, ADR-1053).
- `fixed_tree_reduce`: chunk fold of `CHUNK_LEN` items, then pairwise levels (`parallelism.md` §2, ADR-1056).
- Retained undo bytes by allocation identity (`memory.md` §2.2, ADR-1060).
- Downstream closure for incremental regeneration (`techniques-incremental.md` §2, owners' dependency structure).
- Atlas replacement by least recently drawn slot with lowest-index tie-break (`techniques-gpu.md` §3).
- Upload scheduling by priority and cap (`techniques-gpu.md` §2).
- Regression rule with the 5 % threshold and disjoint intervals (`measurement.md` §6).

## 10. State transitions

PERF defines no state of its own. The states it describes are those of the harness run: `planned → probed →
(voided | sampled) → summarised → verdict`, where `voided` comes from the load gate (REQ-PERF-002) and
`unmatched` from the probe (REQ-PERF-001). The brush path's states are the stamps of `input-to-photon.md` §1.

## 11. Mathematical semantics

- The budget verdict is the comparison `median(p95_1, p95_2, p95_3) ≤ bound` (`measurement.md` §6); for the p99 bound it is `median(p99_1, p99_2, p99_3) ≤ bound`.
- The percentile `P_q` of `n` samples is `x_(ceil(q·n/100))`.
- `fixed_tree_reduce` computes the value of the binary tree whose shape is fixed by `n` and `CHUNK_LEN` (`parallelism.md` §2).
- The visible tile count at zoom 1 is at most `(⌈W/64⌉ + 1) · (⌈H/64⌉ + 1)` (`techniques-gpu.md` §3).
- The design latency sum `16.7 + 0.5 + 3.0 + 2.0 + 8.0 = 30.2 ms` is the bound of `input-to-photon.md` §3.

## 12. Invariants

INV-PERF-001 (class identity in results), INV-PERF-002 (workloads never bypass the domain), INV-PERF-003
(budgets are not state), INV-PERF-004 (bytes counted once), INV-PERF-005 (sharing never changes a value),
INV-PERF-006 (no hidden cache), INV-PERF-007 (the core is single-threaded in its semantics), INV-PERF-008 (the
viewport never changes a domain value), INV-PERF-009 (stamps are monotonic). Each is stated in the file that
owns its subject.

## 13. Error behaviour

- A budget exceedance or missing class is a gate result, not an application error (`measurement.md` §10).
- A harness error aborts the run with a typed harness error and no verdict.
- An owner's limit refusal (for example REN's memory refusal, REQ-PERF-031) is the owner's error; PERF adds none.
- A job that exceeds its work-unit bound is an owner bug; the step is split, never truncated (`techniques-incremental.md` §8).

## 14. Edge cases

Each file states its own edge cases: a probe with a different physical core count (`hardware.md` §8), a
workload whose manifest changes (`workloads.md` §7), a void run (`measurement.md` §11), an empty reduction and
`n` at a chunk boundary (`parallelism.md` §7), a dab on a tile boundary (`input-to-photon.md` §7), and an
atlas at its slot capacity (`techniques-gpu.md` §8).

## 15. Resource constraints

The numbers that bound resources are these, each defined once in `budgets.md` §2 or in the file named:

| Resource | Bound | Where |
|---|---|---|
| Derived store, native and browser | 1 GiB and 256 MiB | `budgets.md` §2, ADR-1055 |
| Job peak, native and browser | 1 GiB and 256 MiB | `budgets.md` §2, REQ-PERF-031 |
| Job step | 2^20 work units | `budgets.md` §2, ADR-1054 |
| Upload per frame | 4 MiB | `budgets.md` §2 |
| Atlas | 4 pages of 2048 × 2048, 16 MiB each | `techniques-gpu.md` §3 |
| Browser workers | at most 4 | `budgets.md` §2 |
| Non-derived working set, native | 1.5 GiB excluding derived | `memory.md` REQ-PERF-024 |
| Non-derived wasm linear memory, all instances | 1 GiB excluding derived | `memory.md` REQ-PERF-024, §10 |
| GPU, viewport and instances | 128 MiB each | `memory.md` REQ-PERF-025 |
| Undo retention | 256 MiB (100 entries), 512 MiB (1000 entries) native | `memory.md` REQ-PERF-023 |
| Combined footprint (implied, not a constant) | Sum of the separate bounds: 2.75 GiB native, 1.5 GiB browser | `memory.md` §1 |

## 16. Platform considerations

- Native: `HW-A` on Windows 10 build 19045 or later, or Windows 11, both x64, or Linux x86-64 with Vulkan; `HW-B` on Windows 11 x64 (`hardware.md` section 3, ADR-1071); the single-thread reference `REF-ST`.
- Browser: `HW-C-GPU` (WebGPU only, ADR-1640). Performance clock at 100 µs without cross-origin isolation (`hardware.md` §5). Wasm memory is sampled as `WebAssembly.Memory` length (`memory.md` §10).
- Determinism across targets (x86-64, aarch64, wasm32) is guaranteed by the fixed reduction, integer raster paths, exact GPU agreement (ADR-0016) and the same job protocol; the budgets are measured per class, not per target.

## 17. Security considerations

- The harness and the named boundary timing modules are the only code that reads a clock (REQ-PERF-063, `measurement.md` §7). The hardware identifiers are read by the harness probe only (`measurement.md` §13).
- Limits that bound allocation from untrusted input are owners' limits enforced before allocation; the budgets here are measured confirmations of them (`memory.md` §11).
- Workloads carry no network or file references (`workloads.md` §9).
- Chunks and indexes use their owners' limits, so a hostile input cannot force an unbounded index (`techniques-structural.md` §8).

## 18. Interaction behaviour

PERF states no user-facing behaviour, except the responsiveness bounds that users perceive: the brush dab on
the frame that receives it (REQ-PERF-011, REQ-PERF-051), the stale-tile rule of the viewport (`techniques-gpu.md`
§11), and the frame interval of the viewport (REQ-PERF-014). The presentation of these to users belongs to UI.

## 19. Testing requirements

The testing requirements are the TEST-PERF identifiers of [tests.md](tests.md) and the methods named in their
`Verifies` fields. Every budget is verified by a `perf-regression` test on its class; every optimization is
verified by the golden replay of TEST-PERF-031. Tests run at the stack tier, not per change (REQ-PERF-064).

## 20. Acceptance criteria

The acceptance criteria are the `AC-PERF-*` criteria of the files above. The requirements of this subsystem are:

- Hardware and measurement: REQ-PERF-001, 002, 060 to 064.
- Workloads: REQ-PERF-003, 004, 005.
- Budgets: REQ-PERF-010 to 022, 023 to 026, 027, 028, 029, 030.
- Memory: REQ-PERF-023, 024, 025, 031.
- Techniques: REQ-PERF-040 to 052.

## Terms

- **Reference hardware class** (`term:reference-hardware-class`): A named machine specification (HW-A, HW-B, HW-C-GPU) on which a budget is measured; defined by the rows of `hardware.md` §3.
- **Reference workload** (`term:reference-workload`): A fixed, seeded input whose manifest is recorded and against which a budget is measured (`workloads.md`).
- **Performance budget** (`term:performance-budget`): An absolute upper bound on a percentile of measured samples, on one class and one workload, with zero tolerance above the bound (`budgets.md` §1, ADR-1052).
- **Photon proxy** (`term:photon-proxy`): The return of the `present` call that displays an input's result, used as the end of input-to-photon latency because scan-out cannot be observed (`input-to-photon.md` §1).
- **Structural sharing** (`term:structural-sharing`): Reuse of unchanged nodes and payloads between versions of a persistent value, so that an edit allocates only the changed paths (`techniques-structural.md` §1).
- **Fixed-tree reduction** (`term:fixed-tree-reduction`): A reduction whose grouping of operations depends only on the input length, giving one result for every thread count (`parallelism.md` §2).
- **Downstream closure** (`term:downstream-closure`): The set of requests whose inputs transitively depend on an edited input, which is the exact set an incremental recomputation must redo (`techniques-incremental.md` §2).
- **Retained undo bytes** (`term:retained-undo-bytes`): The sum of sizes of distinct allocations reachable from an undo history and not from the current state (`memory.md` §2.2).
- **Work unit** (`term:work-unit`): The counted unit of job work whose per-step bound is `JOB_STEP_BUDGET_UNITS` (`techniques-incremental.md` §4).

## References

- imbl 7.0.2 documentation: https://docs.rs/imbl/latest/imbl/
- wgpu 31.0.1 `Limits`: https://docs.rs/wgpu/latest/wgpu/struct.Limits.html
- WebGPU specification, limits: https://www.w3.org/TR/webgpu/#limits
- MDN, `Performance.now()`: https://developer.mozilla.org/en-US/docs/Web/API/Performance/now
- MDN, `WebAssembly.Memory`: https://developer.mozilla.org/en-US/docs/WebAssembly/JavaScript_interface/Memory/Memory
- rayon 1.12.0, `ParallelIterator`: https://docs.rs/rayon/latest/rayon/iter/trait.ParallelIterator.html
- criterion 0.8.2, `Criterion`: https://docs.rs/criterion/latest/criterion/struct.Criterion.html
- R. J. Hyndman and Y. Fan, "Sample Quantiles in Statistical Packages", The American Statistician 50(4), 1996.
