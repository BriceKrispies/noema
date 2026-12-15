# Techniques: deterministic parallelism

Owner: PERF. Subsystem index: [index.md](index.md). Decision: [ADR-1056](../decisions/ADR-1056.md). Related: [techniques-incremental.md](techniques-incremental.md)
(job steps), [techniques-gpu.md](techniques-gpu.md), ARCH [effects-jobs.md](../architecture/effects-jobs.md),
ADR-0005 (no shared-memory wasm threads), ADR-0008 (fixed reduction shape).

Parallel execution is used for speed and must never change a result. The contract is that a parallel run
and a sequential run are bit-identical (contracts §10 rule 5). This file fixes where parallelism may appear,
and the one reduction shape that every parallel reduction in the core uses.

## 1. Where parallelism may appear

| Location | Parallel? | Rule |
|---|---|---|
| Functional core, emitted from Noema definitions (`eidovra-core`, `eidovra-geometry`, `eidovra-raster`, `eidovra-synth`, `eidovra-physics`, `eidovra-render-core`, and all other pure crates; ADR-0015) | No threads, no thread pool, no `rayon` | Core functions are sequential. `fixed_tree_reduce` (§2) is the only reduction in the core and is evaluated sequentially (ADR-1065). |
| Job adapter `eidovra-jobs` | Yes | Native: a thread pool runs job steps. Browser: a pool of Web Workers, each an instance of the same module (ADR-0005). `rayon` may be used only inside `eidovra-jobs`. |
| Independent jobs | Yes | Tile scatter jobs, per-asset compile jobs, per-frame composite jobs. Their outputs are keyed by content and combined in a fixed order (§4). |
| Stripes of one canonical render | Yes, through the job adapter only | Stripes are independent (AC-PERF-042.1); the composition is in stripe order. |
| Physics step | No | `physics/performance.md` §5: no parallel iterator in the step, build, broad phase, narrow phase or hash. Parallelism is across simulations and jobs only. |
| GPU | Yes (GPU work is parallel by nature) | GPU results are not domain state (contracts §10 rule 1). |

### REQ-PERF-047 — Parallelism is confined to the job adapter and to independent jobs
- **Statement:** No core crate depends on a thread pool or on `rayon`, and every parallel execution in the application is either inside `eidovra-jobs` or a set of independent jobs whose outputs are combined in a fixed order.
- **Priority:** must

#### AC-PERF-047.1 — Dependency check
- **Criterion:** The crate dependency graph of the emitted core crates (the set listed in `architecture/crate-graph.md` as pure) contains no edge to `rayon`, `crossbeam`, `std::thread`, `std::sync` primitives beyond `Arc`, or `wasm-bindgen-futures`, zero occurrences in `cargo metadata` and in a source search of the emitted core crates. Noema's kernel guarantees the absence of effects in the core (ADR-0015); this check is the regression check of that guarantee in the emitted Rust, not the primary enforcement.
- **Verification:** static-analysis (TEST-PERF-032)
- **Class:** exact

```formal
statement := all(C, perf.emitted_core_crate,
        holds(array.len(perf.forbidden_dependencies(C)) == 0
              and perf.forbidden_source_occurrences(C) == 0)).
evidence := static("cargo metadata and a source search of the emitted core crates").
```

#### AC-PERF-047.2 — Parallel equals sequential for jobs
- **Criterion:** For `WL-FOR-S` scatter, `WL-LIB` compile and `WL-CAN-256` stripes, the output of a run with the job pool at 1 worker equals the output with 2, 4, 8 and 16 workers, byte for byte, with zero differences over 5 runs per configuration.
- **Verification:** replay (TEST-PERF-032)
- **Class:** exact

```test
kind := replay.
given := [workloads(["WL-FOR-S", "WL-LIB", "WL-CAN-256"]), runs_per_configuration(5)].
do := [run_job_pool(1), run_job_pool(2), run_job_pool(4), run_job_pool(8), run_job_pool(16)].
expect := [byte_differences == 0].
```

## 2. Fixed-tree reduction

Any reduction over a sequence in the core (a sum of pixel contributions, a sum of forces, a fold of
bounding boxes) uses this shape. The shape depends only on the length `n` of the sequence and on
`CHUNK_LEN` (`budgets.md` §2), never on the number of threads or on scheduling.

### type:ReductionTree

- **Owner:** PERF

```rust
pub struct ReductionTree {
    pub n: usize,           // the length of the sequence the tree reduces
    pub chunk_len: usize,  // CHUNK_LEN (1024)
}

impl ReductionTree {
    pub fn new(n: usize) -> ReductionTree {
        ReductionTree { n, chunk_len: CHUNK_LEN }
    }
}

/// Sequential deterministic reduction in the core. `op` need not be associative: the grouping is fixed by the
/// length of `items`, through `ReductionTree::new(items.len())`. Returns `None` only for an empty input.
/// No caller supplies a tree, so no length mismatch can occur (ADR-1075, which amends the signature of ADR-1065).
pub fn fixed_tree_reduce<T: Clone>(items: &[T], op: impl Fn(&T, &T) -> T) -> Option<T> {
    if items.is_empty() {
        return None;
    }
    let tree = ReductionTree::new(items.len());
    // Stage 1: chunk values. Chunk i covers items[i*chunk_len .. min((i+1)*chunk_len, n)],
    // folded left to right starting from its first item.
    let mut level: Vec<T> = items
        .chunks(tree.chunk_len)
        .map(|chunk| {
            let mut acc = chunk[0].clone();
            for x in &chunk[1..] {
                acc = op(&acc, x);
            }
            acc
        })
        .collect();
    // Stage 2: pairwise levels. Pair (0,1), (2,3), ...; an odd last element is carried unchanged.
    while level.len() > 1 {
        let mut next = Vec::with_capacity((level.len() + 1) / 2);
        let mut j = 0;
        while j < level.len() {
            if j + 1 < level.len() {
                next.push(op(&level[j], &level[j + 1]));
            } else {
                next.push(level[j].clone());
            }
            j += 2;
        }
        level = next;
    }
    level.pop()
}
```

- `fixed_tree_reduce` is defined in `eidovra-math` (crate graph) as a Noema definition, and the Rust block above is the shape of the code emitted from it (ADR-0015). The emitted code and the definition must agree (AC-PERF-046.1).
- `CHUNK_LEN` is the constant of `budgets.md` §2, `1024`.
- The grouping in the code above is the only grouping allowed. The core evaluates it sequentially. The parallel evaluator of section 2.1 performs the same applications.
- The sequence of applications of `op` is a function of `n = items.len()` only; a parallel implementation must perform exactly the applications listed above, with the same operands.
- Scalar `f64` sums use `op = |a, b| a + b`. `+` is correctly rounded (contracts §10 rule 2), so the fixed grouping gives one bit pattern on every platform.

The rayon documentation states that `reduce` gives non-deterministic results unless `op` is associative and that
the reduction tree is not specified (rayon 1.12.0, cited in References). `fixed_tree_reduce` is the replacement
for every core use; it does not rely on associativity, and it fixes the tree instead of leaving it to the scheduler.

### 2.1 Parallel evaluator in the job adapter

```rust
// In eidovra-jobs only (ADR-1065, signature as amended by ADR-1075). Performs exactly the applications of
// fixed_tree_reduce for items.len(), with the same operands.
pub fn fixed_tree_reduce_parallel<T: Clone + Send + Sync>(
    items: &[T],
    op: impl Fn(&T, &T) -> T + Sync,
    pool: &JobPool,   // the eidovra-jobs pool (ARCH)
) -> Option<T>;
```

- Chunk values are computed concurrently, one chunk per pool task. Each pairwise level is computed concurrently after the level before it has completed. The result is the sequential result, bit for bit.

### REQ-PERF-046 — Reductions give one result for every thread count
- **Statement:** `fixed_tree_reduce` returns the same bits for every input, and a parallel evaluation that performs the same applications returns the same bits as the sequential evaluation.
- **Priority:** must

#### AC-PERF-046.1 — Sequential equals parallel for random sums
- **Criterion:** For 10 000 random `f64` sequences of length 0 to 100 000 (lengths drawn from the seeded stream `PERF_WORKLOAD_ROOT.derive(&StreamKey::new("perf.reduce.len"))`), the result of `fixed_tree_reduce_parallel` (section 2.1) with 1, 2, 4, 8 and 16 pool workers equals the result of `fixed_tree_reduce` bitwise (`to_bits` equal), with zero differences. For 1000 of those sequences, the sequential result of the emitted `fixed_tree_reduce` equals the result of Noema's reference machine on the same Noema definition and inputs, bitwise, with zero differences (ADR-0015).
- **Verification:** property (TEST-PERF-033)
- **Class:** exact

```formal
statement := all(X, perf.f64_sequence,
        holds(perf.parallel_bits(X, 1) == perf.sequential_bits(X)
              and perf.parallel_bits(X, 2) == perf.sequential_bits(X)
              and perf.parallel_bits(X, 4) == perf.sequential_bits(X)
              and perf.parallel_bits(X, 8) == perf.sequential_bits(X)
              and perf.parallel_bits(X, 16) == perf.sequential_bits(X)))
    & all(X, perf.f64_sequence,
        holds(perf.emitted_bits(X) == perf.reference_machine_bits(X))).
evidence := [sampled(gen.F64Sequence, 10000, "perf.reduce.len"), sampled(gen.F64Sequence, 1000, "perf.reduce.len")].
```

#### AC-PERF-046.2 — Shape depends only on n
- **Criterion:** For `op(a, b) = a + b · 0.5`, a non-associative function, 1000 random sequences give the same result on each of the 5 thread counts of AC-PERF-046.1, and the recorded sequence of `op` applications equals the sequence specified above for the length, with zero differences.
- **Verification:** property (TEST-PERF-033)
- **Class:** exact
```formal
statement := all(X, perf.f64_sequence,
        holds(array.all([1, 2, 4, 8, 16], N => perf.parallel_bits_with_op(X, N) == perf.sequential_bits_with_op(X))
              and perf.recorded_applications(X) == perf.specified_applications(array.len(X)))).
evidence := sampled(gen.F64Sequence, 1000).
```

#### AC-PERF-046.3 — Empty and single-element inputs
- **Criterion:** `fixed_tree_reduce` of an empty slice returns `None`, and of a single element returns that element by clone, with zero exceptions over 100 cases each.
- **Verification:** unit (TEST-PERF-033)
- **Class:** exact

```formal
statement := holds(perf.fixed_tree_reduce([]) == None())
    & all(E, f64, holds(perf.fixed_tree_reduce([E]) == Some(E))).
evidence := [concrete, sampled(gen.SingleElement, 100)].
```

## 3. Job scheduling and result order

- Job results re-enter the core as `Command::EffectResult` (contracts §14). The order of arrival of results is not deterministic; the core's result must not depend on it.
- Two facts make this hold: a `DerivedStore` insertion of an existing key is a no-op (ARCH INV-ARCH-004), and two results with the same key carry the same bytes because the key is the hash of the request. Session state records which jobs are active, and it is a set, not a sequence, for the purpose of results.
- Results for independent jobs are applied in the order of their `EffectId` when a transition must combine them (tile order for scatter, stripe order for canonical renders). The `EffectId` is derived from the command id and the effect index (contracts §5), so this order is fixed by the command, not by the scheduler.

## 4. Pool sizes

| Profile | Pool | Size |
|---|---|---|
| Native | `eidovra-jobs` thread pool | `max(1, logical_cores − 1)`, leaving one logical core for the UI thread |
| Browser | Web Worker pool | `clamp(hardwareConcurrency - 1, 1, 4)` (`platforms/browser-host.md` section 7.1, owner of the formula; `BROWSER_WORKERS_MAX` of `budgets.md` §2 names its maximum) |
| Headless and CLI | Same as native | Same rule; `--jobs N` (AUTO) may override the count, and the output is unchanged by it (AC-PERF-047.2) |

The pool size never changes a result (AC-PERF-047.2). It changes only the time of a job.

## 5. Invariants

### INV-PERF-007 — The core is single-threaded in its semantics
- **Statement:** Every function of the core returns the same value whatever the caller's scheduling, and the parallel evaluator of section 2.1 returns the value of the sequential function for every worker count.
- **Verification:** replay (TEST-PERF-032)

```test
kind := replay.
given := [workloads(["WL-FOR-S", "WL-LIB", "WL-CAN-256"]), worker_counts([1, 2, 4, 8, 16]), runs_per_configuration(5)].
do := [run_job_pool(1), run_job_pool(2), run_job_pool(4), run_job_pool(8), run_job_pool(16)].
expect := [byte_differences == 0].
```

## 6. Error behaviour

- A job that panics on a worker is a job failure: the worker reports `Failed` with `err:job.step_failed` (ARCH). Core functions do not panic (contracts §16).
- A reduction over a sequence longer than the owner's limit is refused by the owner before the reduction.

## 7. Edge cases

- `n` is exactly a multiple of `CHUNK_LEN`: there is no short final chunk; the pairwise stage starts with `n / CHUNK_LEN` values.
- `n = 1` or `n = CHUNK_LEN`: one chunk, no pairwise stage.
- A `NaN` in the input is impossible in domain state (contracts §10 rule 4); the reduction does not check for it.

## 8. Platform considerations

- Native x86-64 and aarch64 both perform IEEE `+` correctly rounded, so the same grouping gives the same bits. No FMA is used (contracts §10 rule 2).
- wasm32 has no shared-memory threads in version 1 (ADR-0005); the browser pool is a set of Web Workers, which never share memory, and each worker performs the same applications as the sequential run.

## 9. Security considerations

Parallel jobs receive only canonical bytes and return canonical bytes. A worker cannot write to another job's state, so a malicious or faulty job cannot race another job's result.

## 10. Interaction behaviour

Not applicable. Parallelism is not visible to users except as job durations.

## 11. Testing requirements

- TEST-PERF-032 (replay, static-analysis): dependency check of the core and the 1/2/4/8/16-worker equality of jobs (AC-PERF-047.1, 047.2, INV-PERF-007).
- TEST-PERF-033 (property, unit): reduction equality across thread counts, the shape, and the edge cases (AC-PERF-046.1 to 046.3).

## 12. Acceptance criteria

AC-PERF-046.1 to 046.3 and AC-PERF-047.1 to 047.2, as listed in §§1–2.

## References

- rayon 1.12.0, `ParallelIterator::reduce` (order of application not specified; `op` must be associative for deterministic results): https://docs.rs/rayon/latest/rayon/iter/trait.ParallelIterator.html
- IEEE 754-2019, basic operations are correctly rounded (the basis of contracts §10 rule 2).
