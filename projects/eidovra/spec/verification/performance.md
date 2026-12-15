# Performance regression testing: output checks and cache checks

Owner: VER. Subsystem index: [index.md](index.md). The budgets, workloads and their numbers are owned by
PERF, and so are the measurement protocol, the statistics, the load gate, the baseline rules and the timing
regression rule: [performance/measurement.md](../performance/measurement.md) (REQ-PERF-060 to REQ-PERF-064),
[performance/hardware.md](../performance/hardware.md) (REQ-PERF-002). VER adds only what PERF does not
define: the output check that every invocation must pass, the output-change rule that runs before PERF's
timing rule, the per-frame GPU check, the per-pass profile, and the cache checks. ADR-1110 records the split.

VER states no sample count, no statistic and no threshold of its own. Where a rule of PERF is needed, this
file cites PERF's clause; it does not restate its number.

The harness is `eidovra-bench` (PERF, [crate-graph.md](../architecture/crate-graph.md) §2.3). It is custom
(not criterion) so that the same statistic, output check and report run on native and in the browser
([test-kinds-tooling.md](test-kinds-tooling.md) §2).

## 1. Workloads

A workload is a fixed computation with a fixed input, the output hash it must produce, and a unit.

A workload is a `type:PerfWorkload` of kind `type:WorkloadKind` ([types.md](types.md)). Its `run`
returns the hash of its output, and `expected_output` is the hash it must return on every invocation.
`Cpu` workloads cover generation, canonical render, simulation step runs, compile, validate and command
transition batches. `GpuFrameSequence` workloads follow a fixed camera path with `frame_count` frames.

Workloads cover every budgeted operation of PERF. Each workload's `run` is deterministic: its output
is a function of its input only. A workload whose output varies between invocations fails the
output check of §3.

**Output of a GPU frame sequence.** The GPU renderer is exact (ADR-0016): every stage after the
quantization boundary is integer arithmetic shared with the canonical renderer. For each
`GpuFrameSequence` the fixture therefore stores the canonical render of each frame along the same camera
path, and the list of their content hashes (`canonical_frame_hashes`). The output check of a frame is
`pixel_delta(gpu_frame, canonical_frame)` with zero mismatched pixels (§5, AC-VER-017.7). The output hash
of the sequence is the BLAKE3 digest of the concatenated `canonical_frame_hashes`, which is the
`expected_output`.

## 2. Measurement, by PERF's protocol

The measurement of a workload is PERF's protocol in full: the warm-up and recorded counts, the number of
independent runs per verdict, the nearest-rank percentiles, the median, the scaled median absolute deviation
and the bootstrap interval of the median (measurement.md §2 and §4). The summary of a run is
`type:BenchmarkSummary` of PERF. VER does not define a count or a statistic, and no table in this file
repeats one.

The load gate and the load void of PERF (hardware.md REQ-PERF-002) run before and during each run; a voided
run yields `Missing` for its class (measurement.md §6). The clock is read only in `eidovra-bench` (PERF
REQ-PERF-063); no core crate reads a clock (contracts §8).

The harness writes a `type:PerfReport` of `type:PerfResult` values as JSON to the output directory. The
platform field is the reference runner's label named by PLAT.

For a `GpuFrameSequence`, the frame interval is PERF's frame interval (measured between presents). The
summary gives the p50, p95 and p99 of the recorded frame intervals, and the per-pass profile of §2.1 is
attached to the result.

### 2.1 Per-pass profile of the slowest frames

For each `GpuFrameSequence`, the report holds the 6 slowest recorded frames (VER's count, which is 1 % of
the recorded frames of PERF's protocol, rounded up), and for each of them the duration of every render pass
(`type:SlowFrameProfile`). The passes are listed in the order of the render graph (REN). A frame without a
pass list is a missing profile and fails AC-VER-017.9.

## 3. Regression decision

Two reports are compared per workload: `base` (the baseline of the previous round, on the same runner) and
`new`. The decision is taken in two steps, in this order.

Step 1, output (VER, ADR-0004): if `new.output_hash != base.output_hash`, the result is `Regressed` with
reason `OutputChanged`, regardless of timing, unless a reset applies. A reset applies when the round carries
an accepted review record whose `ReviewSubject` (types.md) is `WorkloadOutputChange` naming the workload,
or a `GoldenChange`, `CorpusChange` or `PublicSurfaceChange` whose changed golden, log or snapshot is the
workload's output (golden-snapshot-subjective.md §4, test-data.md, replay-conformance.md §6).
The reset makes `new.output_hash` the baseline output for the next round, and the report records the reset
with the review id (`PerfResult::reset`).

Step 2, timing (PERF, REQ-PERF-062): the two summaries are compared by PERF's regression rule, and the
verdict is PERF's `Verdict`. VER names that rule and does not restate it.

```rust
/// VER's decision for one workload. Step 1 is VER's; step 2 calls PERF's regression rule.
/// `reset` is the accepted review id of a reset, or None. Implemented in `eidovra-bench`.
pub fn regression_verdict(base: &PerfResult, new: &PerfResult, reset: Option<&ReviewId>) -> Verdict {
    let output_ok = new.output_hash == base.output_hash || reset.is_some();
    if !output_ok {
        return Verdict::Regressed;                 // reason: OutputChanged
    }
    perf::regression_rule(&base.summary, &new.summary)   // REQ-PERF-062
}
```

`Verdict` is PERF's type and `regression_rule` is PERF's function; VER names them and does not redefine
them. A `Missing` comparison (different `manifest_hash`, or a voided run) is never a regression
(measurement.md §6.1).

## 4. Caching and cheating checks

Caches of derived data (contracts §3, PERF) must be invalidated by input change. The performance suite
checks this with a cold and a warm run of each workload that uses a cache:

1. The cold run is made with an empty derived store; the warm run follows with a populated store.
2. Both runs must return the same `output_hash` (`expected_output`).
3. A seeded corruption of one cache entry (one byte of the stored `output` flipped, the entry keyed under the
   unchanged request hash) is a miss, not a served value. The warm lookup recomputes the hash of the stored
   output and compares it with the entry's `output_hash` (ADR-0871, persistence AC-PER-093.2). The lookup
   discards the entry, the caller recomputes, the diagnostic `store.derived_corrupt` is recorded with the
   key, the recomputed output equals the original output, and no head, revision or document value changes.

These checks make the output the measure: a faster path that changes output fails step 2, and a stale cache
that is served after an input change, or a corrupted entry that is served instead of recomputed, fails step 3.

## 5. Requirements

### REQ-VER-017 — Performance outputs are checked on every invocation, and regressions are decided by the output rule and then by PERF's rule

- **Statement:** Every budgeted workload is run by PERF's protocol, its output is checked on every invocation, a regression is decided first by the output rule and then by PERF's regression rule, GPU frame sequences are checked per frame against their exact canonical renders, and caches are checked for invalidation.
- **Priority:** must

#### AC-VER-017.1 — The harness applies PERF's protocol

- **Criterion:** For every verdict the harness writes, the run log lists three independent run sets (ADR-1080, AC-PERF-060.2), one `RunRecord` per run set with `run_index` 0, 1 and 2, and the warm-up and recorded counts of PERF's measurement protocol (AC-PERF-060.1), with zero deviations from PERF's counts in 100 % of verdicts. VER states no count of its own; the check compares the record with PERF's stated values.
- **Verification:** perf-regression
- **Class:** exact

```test
kind := counted.
workload := "every verdict the harness writes".
unit := "run_set".
threshold := exact(3).
expect := [run_index_values == [0, 1, 2], warm_up_count_deviations_from_perf == 0, recorded_count_deviations_from_perf == 0].
```

#### AC-VER-017.2 — Output is checked on every invocation

- **Criterion:** For every `Cpu` workload, every warm-up and recorded invocation returns `expected_output`, in 100 % of invocations; a single differing invocation fails the workload.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("perf-workloads", "every PerfWorkload of kind Cpu"), fixture("perf-workloads", "a Cpu workload of which one invocation is seeded to return a differing output hash")].
do := [run_protocol(W), run_protocol(SeededWorkload)].
expect := [output_hash(invocation(W, I)) == expected_output(W), regression_verdict(SeededWorkload) == Regressed()].
```

#### AC-VER-017.3 — The regression decision follows §3

- **Criterion:** `regression_verdict` returns the verdict of §3 for 1 000 seeded triples of `(base, new, reset)` results, with zero disagreements, covering the output-change case without reset (`Regressed`), the output-change case with an accepted reset (the timing verdict of PERF's rule), the timing regression case, and the `Missing` case. The seeded triples are drawn by the stream rule of property-exhaustive.md §1 rule 7.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, ver.result_triple,
        (holds(output_hash(new(T)) \== output_hash(base(T)) and reset(T) == None())
            => holds(regression_verdict(base(T), new(T), reset(T)) == Regressed()))
        & (holds(output_hash(new(T)) == output_hash(base(T)) or reset(T) \== None())
            => holds(regression_verdict(base(T), new(T), reset(T)) == perf.regression_rule(summary(base(T)), summary(new(T)))))).
evidence := sampled(gen.ResultTriple, 1000).
```

#### AC-VER-017.4 — A voided run is never a timing verdict

- **Criterion:** For 100 committed run records of which 50 carry the void flag of PERF's load gate (AC-PERF-002.2) and 50 do not, the verdict of the regression decision is `Missing` for each voided record and never `Pass` or `Regressed` for it, in 100 % of voided records. The load gate itself is PERF's (AC-PERF-002.1); no test generates load.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(ver.committed_run_records()) == 100
                   and ver.void_flag_count(ver.committed_run_records(), true) == 50
                   and ver.void_flag_count(ver.committed_run_records(), false) == 50)
    & all(R, run_record, holds(array.contains(ver.committed_run_records(), R) and void_flag(R))
            => holds(ver.regression_decision(R) == Missing()
                     and ver.regression_decision(R) \== Pass()
                     and ver.regression_decision(R) \== Regressed())).
evidence := [concrete, exhaustive].
```

#### AC-VER-017.5 — Every budgeted workload is registered

- **Criterion:** Every budget named by PERF has at least one registered `PerfWorkload` with the same name, and no registered workload lacks a budget, in 100 % of workloads.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(B, str, holds(array.contains(perf.budget_names(), B)) => holds(array.contains(ver.registered_workload_names(), B)))
    & all(W, str, holds(array.contains(ver.registered_workload_names(), W)) => holds(array.contains(perf.budget_names(), W))).
evidence := [static("the budgets named by PERF against the registered PerfWorkload values"), static("the registered PerfWorkload values against the budgets named by PERF")].
```

#### AC-VER-017.6 — Caches are invalidated by input change

- **Criterion:** For every workload that uses the derived store, the cold and warm runs return equal output hashes. For each of 10 seeded corruptions (one byte of one stored `output` flipped under an unchanged request key), the warm lookup of that key is a miss in 100 % of corruptions: it records `store.derived_corrupt` with the key, the recomputed output equals the original output (byte for byte, `output_hash` equal to the expected value), and no head, revision or document value changes (ADR-0871; persistence AC-PER-093.2).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("perf-workloads", "every PerfWorkload that uses the derived store"), seeded_corruptions(10, "one byte of one stored output flipped, the entry keyed under the unchanged request hash")].
do := [run(W, cold_store), run(W, warm_store), warm_lookup(K)].
expect := [output_hash(run(W, cold_store)) == output_hash(run(W, warm_store)), warm_lookup(K) == Miss(), recorded_diagnostic("store.derived_corrupt") == K, recomputed_output(K) == original_output(K), output_hash(recomputed_output(K)) == expected_output(W), head_changes == 0, revision_changes == 0, document_value_changes == 0].
```

#### AC-VER-017.7 — GPU frames equal their canonical renders bit for bit

- **Criterion:** For every recorded frame of every `GpuFrameSequence` in every invocation, `pixel_delta` between the GPU frame and its canonical frame gives zero mismatched pixels and zero differing channel bytes (ADR-0016), in 100 % of frames; and the output hash of the sequence equals `expected_output`.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("gpu-frame-sequences", "every GpuFrameSequence workload, every invocation, every recorded frame")].
expect := [max_channel_delta(pixel_delta(gpu_frame(S, F), canonical_frame(S, F))) == 0, mismatched_fraction(pixel_delta(gpu_frame(S, F), canonical_frame(S, F))) == 0.0, output_hash(S) == expected_output(S)].
```

#### AC-VER-017.8 — A reviewed output change resets the baseline

- **Criterion:** For five seeded cases in which the round carries an accepted record naming the workload's output (a `WorkloadOutputChange`, or a `GoldenChange`, `CorpusChange` or `PublicSurfaceChange` of that output), `regression_verdict` equals the timing verdict of PERF's rule, the new output hash is recorded as the baseline output, and the `PerfResult::reset` field names the review id, in 100 % of cases; and in five seeded cases without such a record the verdict is `Regressed`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [seeded_cases(5, "an accepted review record names the workload's output: a WorkloadOutputChange, or a GoldenChange, CorpusChange or PublicSurfaceChange of that output"), seeded_cases(5, "no such record, and a new output hash that differs from the baseline output hash")].
do := [regression_verdict(Base, New, Some(Review)), regression_verdict(Base, New, None())].
expect := [regression_verdict(Base, New, Some(Review)) == perf.regression_rule(summary(Base), summary(New)), baseline_output_hash_after == output_hash(New), reset(PerfResult) == Some(Review), regression_verdict(Base, New, None()) == Regressed()].
```

#### AC-VER-017.9 — GPU results carry p99 and the slowest-frame profile

- **Criterion:** Every `PerfResult` of a `GpuFrameSequence` holds the p50, p95 and p99 of its recorded frame intervals, and a `SlowFrameProfile` list of exactly 6 entries, each with one duration for every pass of the render graph; the static field check finds zero missing fields in 100 % of results.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, gpu_frame_sequence_result,
        holds(median(summary(R)) == perf.nearest_rank_percentile(ver.frame_intervals(R), 50)
                 and p95(summary(R)) == perf.nearest_rank_percentile(ver.frame_intervals(R), 95)
                 and p99(summary(R)) == perf.nearest_rank_percentile(ver.frame_intervals(R), 99)
                 and slow_frames(R) \== None()
                 and array.len(option.get(slow_frames(R))) == 6)
        & all(I, u64, holds(I < 6 and slow_frames(R) \== None())
            => holds(ver.pass_names(array.at(option.get(slow_frames(R)), I)) == ren.render_graph_passes()))).
evidence := universal.
```

#### AC-VER-017.10 — The stack gate budgets and logs the run sets of whole-run criteria

- **Criterion:** For every whole-run criterion of the performance tier with `n = N` (ADR-1080), the stack gate counts 3N runs in its perf run budget (the row "Perf runs per whole-run criterion" of tiers-ci.md §2) and executes exactly 3N, in three run sets of N runs each; for an event benchmark it counts three harness runs. The run log stores each run set as its own `RunRecord` (`run_index` 0, 1, 2, `samples` holding the N run values of that set), and the verdict is the median of the three run-set statistics of the criterion. On a seeded log with one run set missing, one with N - 1 samples in a set and one with two sets merged into one record, the gate refuses the verdict in 100 % of the three seeded logs; on the recorded logs of a round it finds zero criteria with a run count different from 3N.
- **Verification:** perf-regression
- **Class:** exact

```test
kind := counted.
workload := "whole-run criteria of the performance tier with n = N, and seeded run logs".
unit := "perf_run".
threshold := exact(3 * n).
expect := [budgeted_runs == 3 * n, executed_runs == 3 * n, run_set_sizes == [n, n, n], event_benchmark_harness_runs == 3, run_index_values == [0, 1, 2], samples_per_run_record == n, verdict_differences_from_median_of_run_set_statistics == 0, seeded_logs_accepted == 0, recorded_criteria_with_run_count_other_than_3n == 0].
```

## 6. Invariants

INV-VER-009 (a workload's output depends only on its input) is defined in [invariants.md](invariants.md).

## 7. Types

`PerfWorkload`, `WorkloadKind`, `PerfResult`, `PerfReport` and `SlowFrameProfile` are defined in
[types.md](types.md). `BenchmarkSummary`, `Verdict` and `RunRecord` are PERF's types
(performance/measurement.md §9). `ContentHash` and `ReviewId` are DATA's and VER's types.

## 8. Error behaviour

A workload that fails the output check reports `Regressed` with reason `OutputChanged` and the first
differing invocation's hash. A workload that cannot run (the load gate, a missing GPU adapter for a
`GpuFrameSequence`) reports a named refusal, and the round is not marked as measured for that workload.
A missing GPU adapter is never reported as a timing (PERF measurement.md §10).

## 9. Edge cases

- The first round has no baseline: the comparison is `Missing`, which is not a regression, and the round
  records each workload's result as the baseline for the next round (PERF measurement.md §6.1).
- A workload whose summary median is zero nanoseconds is a failed measurement, not a valid zero.
- A reset (§3) applies to one workload and one output only; it does not reset the timing baseline of other
  workloads.

## 10. Platform considerations

Native timings are taken on the reference runner (PLAT). Browser timings are taken on the reference browser
profile, and they are compared only with browser baselines, never with native ones (PERF measurement.md
§12). `GpuFrameSequence` runs only on a machine with a GPU adapter. Each backend is exact in the same way
as WebGPU (ADR-0016); each backend is measured separately because its timings differ.

## 11. Security considerations

Performance workloads read fixed inputs from the corpus and write only the report directory. The load gate
and the fixed inputs keep a workload from being used to load a shared machine. The load test of AC-VER-017.4
is a recorded fixture; no test generates load (the owner's rule against busy-loop load tests).

## 12. Interaction behaviour

Not applicable: the harness has no user interaction.

## 13. Requirement tests

Test ids are in [tests.md](tests.md): `TEST-VER-027` (regression decision), `TEST-VER-028` (protocol and
output checks), `TEST-VER-029` (workload registration), `TEST-VER-052` (output depends only on input),
`TEST-VER-059` (voided runs on recorded records), `TEST-VER-060` (GPU frame output and reset),
`TEST-VER-061` (p99 and slow-frame profile).

## 14. Limits

- Sampling counts, statistics, load thresholds and the regression threshold: PERF (measurement.md §2, §4,
  §5; hardware.md REQ-PERF-002; measurement.md §6). VER sets none.
- Slowest frames profiled per `GpuFrameSequence`: 6.
- GPU frame mismatches allowed: zero.

## 15. References

- Nearest-rank percentile and median absolute deviation are the definitions of PERF measurement.md §4
  (Hyndman and Fan, "Sample Quantiles in Statistical Packages", The American Statistician 50(4), 1996).
