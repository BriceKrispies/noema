# Measurement harness, statistics and gates

Owner: PERF. Subsystem index: [index.md](index.md). Decisions: [ADR-1052](../decisions/ADR-1052.md) (budgets are
absolute percentiles), [ADR-1053](../decisions/ADR-1053.md) (statistics), [ADR-1059](../decisions/ADR-1059.md)
(gate placement). Tests: [tests.md](tests.md).

No performance number in this specification is a result. This file defines how a number is produced, how
it is summarised, and how it passes or fails a gate, so that two runs of the same build on the same class give
comparable numbers and a regression is detected without a false alarm from noise.

## 1. Scope

The harness measures the workloads of [workloads.md](workloads.md) on the classes of [hardware.md](hardware.md),
against the budgets of [budgets.md](budgets.md) and the other budget files. It lives in the tool crate `eidovra-bench`,
outside the functional core and never linked into an application (ARCH crate graph; rulings R7.4, CI-PERF-04). It drives the application through the same command and query surface as the
MCP host (ADR-0010), so that a benchmark cannot use a path that users do not have.

## 2. Sampling protocol

### 2.1 Meaning of n

- For event, frame, step and transition benchmarks, `n` is the number of samples recorded in one run after warm-up, and the criterion states it (for example `n = 200` in AC-PERF-013.1, `n = 500` in AC-PERF-016.1, `n = 1000` in AC-PERF-011.1). Each percentile is nearest-rank over those samples. The verdict of an event criterion is the median over three run sets, each the statistic over that criterion's n samples; the run sets are three harness runs of the same benchmark, and no criterion mixes sample counts across run sets.
- For whole-run quantities (startup, open, cold compile, full scatter, and the other whole-run criteria named in `budgets.md`, `budgets-interactive.md` and `budgets-scale.md`), the criterion names the **run**: one process launch, one open, one job or compile, or one application of a transaction on a fresh copy. `n = N` is the number of runs in one **run set**. The run-level statistic of a run set is the percentile the criterion states, nearest-rank over the N values of that set.
- A verdict of section 6 is the median over three run sets of the same benchmark on the same class (AC-PERF-060.2). For an event benchmark one run set is one harness run; for a whole-run quantity it is the N runs of the bullet above. A whole-run criterion with `n = N` therefore uses 3N runs. Each whole-run criterion states its verdict in these terms (ADR-1080).
- Minimum counts: a p95 differs from the maximum only when the count is at least 20, and a p99 only when it is at least 100 (nearest-rank index `ceil(q · n / 100)`). With nearest-rank, the p95 of a set of n values below 20 is `x_(n)`, the maximum (`ceil(0.95 · n) = n` for 1 ≤ n ≤ 19). A whole-run criterion with n = 5 or n = 10 (AC-PERF-010.2, AC-PERF-015.4, AC-PERF-018.4, AC-PERF-020.3, AC-PERF-028.1, AC-PERF-029.2) therefore states its run-set statistic as "the p95 over its n runs, which is the maximum of those n values", and the harness computes it by the same nearest-rank function as every other p95; no criterion uses a separate maximum rule. A p99 is stated only for sets of at least 100 values.

### REQ-PERF-060 — Every measurement follows one fixed sampling protocol
- **Statement:** Each benchmark records its samples after a fixed warm-up, in a fixed number of independent process runs, on a fixed workload, and discards nothing else.
- **Priority:** must

#### AC-PERF-060.1 — Warm-up and sample counts
- **Criterion:** For a frame-time benchmark, the first `BENCH_WARMUP_FRAMES` (120) frames are discarded and exactly `BENCH_MEASURED_FRAMES` (600) are recorded; for an event benchmark (dab, transition, query) the first 20 events are discarded and exactly the n that the criterion states are recorded, each event criterion stating its n and its verdict (§2.1); for a startup benchmark one process launch is discarded and the stated n launches are recorded. Zero deviations in the run record of 10 test runs per kind.
- **Verification:** unit (TEST-PERF-038)
- **Class:** exact

```formal
statement := all(K, perf.benchmark_kind, all(R, run_record,
        holds(( K == Frame() -> (warmup_discarded(R) == 120 and array.len(samples(R)) == 600)
              ; K == Event() -> (warmup_discarded(R) == 20 and array.len(samples(R)) == perf.stated_n(R))
              ; (warmup_discarded(R) == 1 and array.len(samples(R)) == perf.stated_n(R)) )))).
evidence := sampled_each(gen.RunRecordOfKind, 10).
```

#### AC-PERF-060.2 — Three independent runs
- **Criterion:** Every budget verdict is computed from three independent run sets of the same benchmark on the same class, each run set started from a freshly built workload (no state carried between run sets). Zero verdicts from fewer than three run sets.
- **Verification:** unit (TEST-PERF-038)
- **Class:** exact

```formal
statement := all(V, perf.budget_verdict_case,
        holds(array.len(records(V)) == 3
              and array.all(records(V), R => benchmark(R) == benchmark(array.get(records(V), 0))
                                             and class(R) == class(array.get(records(V), 0))
                                             and perf.freshly_built_workload(R)))).
evidence := universal.
```

## 3. Frame and latency metrics

- A **frame interval** is the time between two consecutive `present` calls, read by the frame sampler of §7 (the timing module of `eidovra-gpu`) at each `present` return, in milliseconds as `f64`. The p95 of frame intervals is the frame-time figure of REQ-PERF-014.
- A **latency sample** is one event's `t4 − t0` (ADR-1058, [input-to-photon.md](input-to-photon.md) §1).
- A **transition sample** is the time inside one call to `transition` (or `query`), excluding its effects.
- A **job wall sample** is the time from `Effect::Job` submission to the `EffectResult` that delivers its output.
- A **startup sample** is the time from process start (or navigation start) to the first presented frame.
- Counts (draw submissions, allocations, job steps, blocking waits) are integers and are not summarised by percentiles; each is compared exactly.

### type:FrameSample

- **Owner:** PERF
- **Crate:** `eidovra-ui-model` (ADR-0144). PERF defines `FrameSample` and `FrameTimings`; the crate is placement only, so `eidovra-ui` can name `HostSnapshot` without a new dependency. The harness and the sampler use these types from that crate. Their fields are plain data only: `u64`, `f64`, `Timestamp` (from `eidovra-base`) and `Vec`. They hold no `eidovra-security` type and no token.

```rust
pub struct FrameSample {
    pub frame_index: u64,        // index of the presented frame since the session started
    pub frame_ms: f64,           // frame interval of this section, in milliseconds; finite and non-negative
    pub sampled_at: Timestamp,   // boundary clock reading (contracts §8); metadata only
}
```

- The frame-time window is the most recent `PERF_WINDOW_FRAMES` (3600, `budgets.md` §2) entries, in order of `frame_index`.
  When a sample is added to a full window, the oldest entry is dropped. The window is a sampler's state at the boundary
  (`frontend/panels/performance-profiling.md`); it never enters a domain result (INV-PERF-003).
- The window reaches the performance panel through `HostSnapshot.frame_timings` (ADR-0147, `architecture/runtime.md` §6.1), whose field type is `type:FrameTimings` below. No query returns it: contracts §9.1 allocates no namespace to PERF, and a query may be defined only in its namespace owner's directory (CI-PERF-07).

### type:FrameTimings

- **Owner:** PERF
- **Crate:** `eidovra-ui-model` (ADR-0144), with `FrameSample`; plain-data fields only (§3, `type:FrameSample`).

```rust
pub struct FrameTimings {
    pub samples: Vec<FrameSample>,   // at most PERF_WINDOW_FRAMES entries, strictly increasing frame_index, oldest first
}
```

- `FrameTimings` is boundary state. It is not part of `AppState`, it is not in the conformance state hash, and it never enters a domain result (INV-PERF-003). An empty `samples` means that the sampler has no sample yet, and the panel shows its error line for that case (ADR-0147).

## 4. Statistics

Let a sample set be `x_1 … x_n` (`n ≥ 1`), sorted into `x_(1) ≤ … ≤ x_(n)`.

- **Nearest-rank percentile.** For `q` in `(0, 100]`, `P_q = x_(r)` with `r = ceil(q · n / 100)`. This is the nearest-rank definition of Hyndman and Fan's sample quantiles (References).
- **Median.** `M = P_50`.
- **Median absolute deviation, scaled.** `MAD = 1.4826 · P_50(|x_i − M|)`.
- **Bootstrap confidence interval of the median.** `B = BOOTSTRAP_RESAMPLES` (10 000) resamples. Resample `b` draws index `j_i = draw_u64(s, b · n + i) mod n` for `i = 1 … n`, where `s = PERF_WORKLOAD_ROOT.derive(&StreamKey::new("perf.boot." ‖ benchmark_id ‖ "." ‖ run_set_id))` (contracts §12; `StreamKey::new` is the only constructor, ADR-0112). The statistic of resample `b` is `M_b = P_50` of `x_(j_1) … x_(j_n)`. The 95 % interval is `[P_2.5(M_b), P_97.5(M_b)]`, both nearest-rank over the `B` values. The modulo in `j_i` is part of the definition and is not corrected for bias.
- The statistics are computed in the tool crate with `f64`. A sample that is not finite is a harness error; no statistic is computed from it.

ADR-1053 records why the bootstrap is seeded by the protocol and not by time: the same samples always give the same interval.

## 5. Noise thresholds

| Quantity | Threshold | Source |
|---|---|---|
| Relative change of a median that counts as a change | 5 % (`REGRESSION_MEDIAN_THRESHOLD` = 50 permille) | `budgets.md` §2 |
| Confidence level of the median interval | 95 % | §4 |
| Load gate before a run | Mean CPU utilisation of other processes at most 10 % of total capacity (logical cores × 100 percentage points), over 5 s | REQ-PERF-002 |
| Load void during a run | One-second sample above 25 % of total capacity | REQ-PERF-002 |

The 5 % threshold is the smallest change a regression gate reports. The criterion's noise interval handles
the rest: a change is reported only when the intervals are disjoint, as §6 states.

## 6. Budget gate and regression gate

Two checks are separate, and both are required for a stack to pass its performance tier.

### REQ-PERF-061 — Budget verdicts are absolute
- **Statement:** A budget is met when the median over three run sets (§2.1) of the run-set p95 is at most the bound of the budget, for the class and workload of the budget, with no tolerance above the bound.
- **Priority:** must

#### AC-PERF-061.1 — Verdict rule
- **Criterion:** For 1000 synthetic triples of run-set p95 values, the verdict equals `pass` exactly when the median of the triple is at most the bound, with zero differences. For the p99 bound of REQ-PERF-011, the same rule applies to 1000 synthetic triples of run-set p99 values, read from `BenchmarkSummary.p99`, with zero differences.
- **Verification:** unit (TEST-PERF-039)
- **Class:** exact

```formal
statement := all(T, perf.p95_triple,
        holds((perf.verdict(T) == Pass()) == (perf.median(T) =< perf.budget_bound(T))))
    & all(T, perf.p99_triple,
        holds((perf.verdict(T) == Pass()) == (perf.median(T) =< perf.budget_bound(T)))).
evidence := [sampled(gen.P95Triple, 1000), sampled(gen.P99Triple, 1000)].
```

#### AC-PERF-061.2 — Missing class is not a pass
- **Criterion:** A budget whose class has no matching measurement (the run is `unmatched` or voided, REQ-PERF-001) yields verdict `missing`, never `pass`, in 10 of 10 injected cases.
- **Verification:** unit (TEST-PERF-039)
- **Class:** exact

```formal
statement := all(C, perf.missing_class_case, holds(perf.verdict_of(C) == Missing())).
evidence := exhaustive.
```

### REQ-PERF-062 — Regressions are reported only when they are real
- **Statement:** A regression against a recorded baseline is reported when the median of the new samples is more than the noise threshold above the baseline median and the bootstrap intervals of the two medians do not overlap.
- **Priority:** must

#### AC-PERF-062.1 — Rule on synthetic pairs
- **Criterion:** For 1000 synthetic baseline and new sample sets drawn from known distributions, the regression rule reports a regression exactly when `(M_new − M_base) / M_base > 0.05` and `CI_lo(M_new) > CI_hi(M_base)`. Zero differences from the rule.
- **Verification:** unit (TEST-PERF-039)
- **Class:** exact

```formal
statement := all(P, perf.sample_pair,
        holds((perf.regression_reported(P) == (((perf.median_new(P) - perf.median_base(P)) / perf.median_base(P)) > 0.05
              and perf.ci_lo_new(P) > perf.ci_hi_base(P))))).
evidence := sampled(gen.SamplePair, 1000).
```

#### AC-PERF-062.2 — False alarm rate on identical builds
- **Criterion:** For 200 pairs, each pair being two independent sets of 10 samples drawn from one known distribution (normal, median 10.0 ms, sigma 0.5 ms, by Box–Muller on `draw_unit_f64` with `libm` `ln` and `cos`, from the stream `PERF_WORKLOAD_ROOT.derive("perf.gate.falsealarm")`), the rule of AC-PERF-062.1 reports a regression in at most 11 pairs.
- **Verification:** property (TEST-PERF-039)
- **Class:** approximate
- **Tolerance:** at most 11 of 200 pairs. The design rate is 2.5 %; with that rate the probability that the count exceeds 11 is 0.49 % (ADR-1067).

```formal
statement := holds(perf.regressions_among(perf.false_alarm_pairs(seed.derive("PERF_WORKLOAD_ROOT", "perf.gate.falsealarm"), 200)) =< 11).
evidence := concrete.
```

#### AC-PERF-062.3 — Baseline first run and recorded update
- **Criterion:** For 10 injected cases (a first run for a new key, a changed `manifest_hash`, an accepted update with a decision identifier, an update without one, a second accepted update for the same key), the baseline store and the regression rule produce the outcome of section 6.1 in 10 of 10 cases: `Missing` for a first run and for a changed manifest, a recorded baseline for an accepted update, a refused update for one without a decision identifier, and the previous baseline kept in the run log after each replacement.
- **Verification:** unit (TEST-PERF-039)
- **Class:** exact

```formal
statement := all(C, perf.injected_baseline_case,
        holds(( perf.case_kind(C) == FirstRun() -> perf.outcome(C) == Missing()
              ; perf.case_kind(C) == ChangedManifest() -> perf.outcome(C) == Missing()
              ; perf.case_kind(C) == AcceptedUpdate() -> perf.outcome(C) == Recorded()
              ; perf.case_kind(C) == UpdateWithoutId() -> perf.outcome(C) == Refused()
              ; perf.case_kind(C) == SecondAcceptedUpdate() -> perf.outcome(C) == Recorded() ))
        & (holds(perf.case_kind(C) == AcceptedUpdate() or perf.case_kind(C) == SecondAcceptedUpdate()) => holds(perf.previous_baseline_kept(C)))).
evidence := exhaustive.
```

### 6.1 Baseline rules

- Key: (`benchmark`, `class`, `manifest_hash`). Storage: the run log of the tool crate, one baseline record per key, holding the run set that became the baseline and its `BenchmarkSummary`.
- First run: a key without a baseline yields `Missing`. The baseline is recorded only by an explicit baseline command of the harness CLI (AUTO, ADR-1067); recording is not part of a verdict.
- Accepted update: a baseline is replaced only by a command that names the change and a decision identifier (an ADR number or a Workgraph task key). The replaced baseline stays in the run log under its identifier. A replacement without an identifier is refused.
- Regression report fields: benchmark, workload, class, `manifest_hash`, baseline run-set id, new run-set id, both medians, both 95 % intervals, the relative change and the verdict.

## 7. Harness placement and clock

### REQ-PERF-063 — Only the harness and the named boundary modules read the clock
- **Statement:** The clock is read only in the harness crate `eidovra-bench`, in the timing modules of the platform crates, in the dispatch loop and wake-up adapter of `eidovra-runtime`, in the input-translation module of `eidovra-ui` and in the timing module of `eidovra-gpu`, which is also the frame sampler (§3, §7). No core crate, and no application logic, reads a clock to make a decision, and no clock value enters `AppState`, a `Command` or an `Effect`.
- **Priority:** must

#### AC-PERF-063.1 — Static check of clock reads
- **Criterion:** A static search for clock APIs (`Instant::now`, `SystemTime::now`, `performance.now`, `Date.now`) finds occurrences only in these modules: the harness crate `eidovra-bench`; the event-delivery timing module of `eidovra-platform-native` and of `eidovra-platform-web` (stamp `t0`, PLAT); the input-translation module of `eidovra-ui` (stamp `t1`, UI); the dispatch loop and the wake-up adapter of `eidovra-runtime` (stamp `t2`, and the runtime's wake-up adapter of ARCH runtime.md §5); the timing module of `eidovra-gpu` (stamps `t3` and `t4`, REN, and the frame-boundary read of the frame sampler); and none of the core crates. Stamp reads `t0` to `t4` are compiled only under the feature `perf-stamps`, which only the harness build enables. The frame-boundary read of the frame sampler (`FrameSample.sampled_at` and `frame_ms`) is compiled in every build, in the timing module of `eidovra-gpu` and nowhere else; a release build contains no stamp read (ADR-1078).
- **Verification:** static-analysis (TEST-PERF-040)
- **Class:** exact

```formal
statement := all(O, perf.clock_api_occurrence,
        holds(perf.allowed_clock_module(perf.module_of(O)))
        & (holds(perf.is_stamp_read(O)) => holds(perf.feature_gate(O) == "perf-stamps"))
        & (holds(perf.is_frame_boundary_read(O)) => holds(perf.module_of(O) == "eidovra-gpu.timing"))).
evidence := static("static search for clock APIs").
```

#### AC-PERF-063.2 — Harness clock resolution is recorded
- **Criterion:** Every run record states the resolution of the clock it used, measured by 10 000 consecutive reads of the clock on the same host; the record is present in 100 of 100 runs of the test set.
- **Verification:** unit (TEST-PERF-040)
- **Class:** exact

```formal
statement := all(R, perf.test_set_run,
        holds(perf.run_record_has_resolution(R) and perf.resolution_reads(R) == 10000)).
evidence := exhaustive.
```

## 8. Gate placement and failure behaviour

A performance gate is a verification artefact, recorded in the verification log of the stack. It is not an
application command: it has no `cmd:`, `qry:` or `err:` identifier, and a failed gate is reported by the
gate report of AC-PERF-064.2 (rulings R7.5, CI-PERF-01).

### REQ-PERF-064 — Performance gates run once per stack on the reference runner
- **Statement:** Performance measurements run on the reference class of each budget, once per stack at the stack's verification tier, and never once per change; a failed budget or regression fails the stack and names the failing benchmark.
- **Priority:** must

#### AC-PERF-064.1 — Gate runs on the stack, not on each change
- **Criterion:** Over 20 stacks of the verification log, the number of harness invocations per stack is exactly one per required class; zero invocations for individual changes inside a stack.
- **Verification:** unit (TEST-PERF-041), applied to the run log of each stack.
- **Class:** exact
- **Note:** Per-change runs are forbidden by the stacked-round rule of the project (the coordinator runs the heavy checks once per round).

```formal
statement := all(S, perf.verification_stack,
        holds(array.all(perf.required_classes(S), K => array.count(perf.harness_invocations(S), I => perf.class_of(I) == K) == 1)
              and array.count(perf.harness_invocations(S), I => perf.is_per_change_invocation(I)) == 0)).
evidence := exhaustive.
```

#### AC-PERF-064.2 — Failure names the benchmark
- **Criterion:** For 10 injected failures (a budget exceedance, a regression, a missing class) the gate report names the benchmark id, the workload, the class, the measured value, the bound or baseline, and the verdict, in 10 of 10 reports.
- **Verification:** unit (TEST-PERF-041)
- **Class:** exact

```formal
statement := all(F, perf.injected_failure,
        holds(perf.report_has_fields(perf.gate_report(F),
            ["benchmark_id", "workload", "class", "measured_value", "bound_or_baseline", "verdict"]))).
evidence := exhaustive.
```

## 9. Run record

### type:RunRecord

- **Owner:** PERF

```rust
pub struct RunRecord {
    pub benchmark: String,            // benchmark id, e.g. "brush-dab" (the harness catalogue)
    pub workload: String,             // WL-* id of workloads.md
    pub class: String,                // HW-A, HW-B, HW-C-GPU, or "unmatched"
    pub probe: String,                // canonical text of the probe record (hardware.md §2)
    pub build: String,                // build identifier of the tested commit
    pub run_index: u8,                // 0, 1 or 2
    pub manifest_hash: ContentHash,   // workloads.md §2
    pub clock_resolution_ns: u64,     // AC-PERF-063.2
    pub warmup_discarded: u32,
    pub samples: Vec<f64>,            // ms, or counts for count benchmarks
    pub workers: u32,                 // memory.md §10: worker instances in the browser memory account (0 native)
    pub voided: bool,                 // AC-PERF-002.2
}

```

### type:BenchmarkSummary

- **Owner:** PERF

```rust
pub struct BenchmarkSummary {
    pub n: u32,
    pub median: f64,
    pub p95: f64,
    pub p99: f64,
    pub mad: f64,
    pub median_ci95: (f64, f64),      // §4
}
```

### type:Verdict

- **Owner:** PERF

```rust
pub enum Verdict { Pass, Fail, Missing, Regressed, Warn }
```

- `Verdict::Warn` is used only when the relative change of the medians is at most `REGRESSION_MEDIAN_THRESHOLD` and the two 95 % intervals are disjoint (`CI_lo(new) > CI_hi(base)` or `CI_hi(new) < CI_lo(base)`). It does not fail a stack (ADR-1067).
- `RunRecord` values are stored with the run log; they are never merged across different `class` values or different `manifest_hash` values.

## 10. Error behaviour

- A harness error (non-finite sample, probe failure, workload manifest mismatch, clock read failure) aborts the run with a typed harness error and no verdict. It never produces a `Pass`.
- A voided run (REQ-PERF-002) yields `Missing` for its class.

## 11. Edge cases

- A benchmark with `n` below the protocol count (because of a void) cannot produce a verdict until its replacement run completes; partial samples are not summarised.
- A baseline with a different `manifest_hash` is not comparable; the regression rule reports `Missing` for the comparison, not a regression.
- Equal medians with disjoint intervals are impossible by construction (the intervals contain the medians).

## 12. Platform considerations

- Native: the monotonic clock of the standard library; resolution recorded per run.
- Browser: `performance.now()` at 100 µs resolution without cross-origin isolation; the browser harness runs in the same page through the boundary timing module and reports through the same record.
- Headless: the same protocol with the headless host; frame-time benchmarks are not run headless because they need the viewport.

## 13. Security considerations

The run record contains the probe and build identifiers and no path, account name or environment variable. The harness reads the host's hardware identifiers only for the probe and stores them only in the local run log.

## 14. Interaction behaviour

Not applicable to users. The gate report is an engineering artefact.

## 15. Testing requirements

- TEST-PERF-038 (unit): sample and run counts of the protocol (AC-PERF-060.1, 060.2).
- TEST-PERF-039 (unit, property): verdict rule, regression rule and false-alarm rate (AC-PERF-061.1, 061.2, 062.1, 062.2).
- TEST-PERF-040 (static-analysis, unit): clock-read placement and recorded resolution (AC-PERF-063.1, 063.2).
- TEST-PERF-041 (unit): gate placement log format and failure report content (AC-PERF-064.1, 064.2).

## 16. Acceptance criteria

REQ-PERF-060 (AC-PERF-060.1, 060.2), REQ-PERF-061 (AC-PERF-061.1, 061.2), REQ-PERF-062 (AC-PERF-062.1, 062.2),
REQ-PERF-063 (AC-PERF-063.1, 063.2) and REQ-PERF-064 (AC-PERF-064.1, 064.2).

## References

- R. J. Hyndman and Y. Fan, "Sample Quantiles in Statistical Packages", The American Statistician 50(4), 1996 (the nearest-rank definition is their type 1 quantile).
- Criterion.rs (criterion 0.8.2 documentation) for the defaults of its bootstrap: 100 000 resamples, 95 % confidence level, significance 0.05, noise threshold 1 %. PERF uses 10 000 resamples and a 5 % threshold; the difference is deliberate, and the cited defaults are the reference for the method only: https://docs.rs/criterion/latest/criterion/struct.Criterion.html
- MDN, *Performance: now() method* (100 µs without cross-origin isolation): https://developer.mozilla.org/en-US/docs/Web/API/Performance/now
