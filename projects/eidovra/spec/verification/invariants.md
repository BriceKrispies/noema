# Invariants of the test architecture

Owner: VER. Subsystem index: [index.md](index.md). These invariants hold for the test architecture
itself. Each one is checked by the test named in its `Verification` line of the subsystem file, or by
the static check of [traceability.md](traceability.md).

### INV-VER-001 — Every test data file matches its manifest hash

- **Statement:** For every test data file of [test-data.md](test-data.md) §1, the BLAKE3 hash of the file's bytes equals the hash recorded for it in its directory manifest, and every manifest entry names an existing file; no test reads a file whose hash is not recorded.
- **Verification:** unit

```formal
statement := all(F, ver.test_data_file, holds(blake3(ver.file_bytes(F)) == ver.manifest_hash(F)))
    & all(E, ver.test_data_manifest_entry, holds(ver.file_exists(path(E))))
    & all(T, ver.test, all(P, str, holds(array.contains(ver.files_read_by(T), P)) => holds(option.is_some(ver.recorded_hash(P))))).
evidence := [universal, universal, universal].
```

### INV-VER-002 — A replay verdict is a function of the log

- **Statement:** For a fixed `ReplayLog` and fixture name, `replay` returns the same `ReplayVerdict` on every call and on every platform, and the verdict depends on no state outside the log and the fixture.
- **Verification:** replay

```test
kind := replay.
given := [fixed_replay_log, fixture_name, platforms([NativeX86_64Linux(), NativeAarch64Linux(), NativeX86_64Windows(), Wasm32HeadlessChrome(), Wasm32HeadlessFirefox()])].
do := [replay_repeatedly, replay_on_each_platform, replay_with_changed_ambient_state].
expect := [verdict_differences_between_calls == 0, verdict_differences_between_platforms == 0, verdict_differences_with_ambient_state == 0].
```

### INV-VER-003 — The tolerance comparator is symmetric and rejects non-finite values

- **Statement:** For finite arguments `within(a, b, s) == within(b, a, s)`, and `within` returns false whenever either argument is NaN or infinite.
- **Verification:** unit

```formal
statement := all(A, f64, all(B, f64, all(S, tolerance_spec,
        (holds(f64.finite(A) and f64.finite(B)) => holds(within(A, B, S) == within(B, A, S)))
        & (holds((\+ f64.finite(A)) or (\+ f64.finite(B))) => holds(within(A, B, S) == false))))).
evidence := universal.
```

### INV-VER-004 — Test randomness comes only from derived seeds

- **Statement:** No test or test helper draws random values from operating-system entropy, a thread-local generator, or the current time; every random value of a test is drawn from a seed derived by `stream_seed` (`TEST_ROOT_SEED.derive` of the key text `"test:" + test path`, property-exhaustive.md §1 rule 1) or from a seed fixed in a fixture.
- **Verification:** static-analysis

```formal
statement := all(T, ver.test_or_helper, all(S, str,
            holds(array.contains(ver.random_sources(T), S))
            => holds(S \== "os_entropy" and S \== "thread_local_generator" and S \== "current_time")))
    & all(V, ver.test_random_value,
            holds(seed_of(V) == seed.derive(ver.test_root_seed(), str.concat("test:", ver.test_path(V)))
                  or ver.is_fixture_seed(seed_of(V)))).
evidence := [static("the test sources and helpers"), static("the test sources and helpers")].
```

### INV-VER-005 — Every acceptance criterion and invariant has a test

- **Statement:** Every `AC-*` and `INV-*` of the specification is named in the `Verifies` field of at least one `TEST-*` definition, and that test is present in code.
- **Verification:** static-analysis

```formal
statement := all(C, str,
            holds(array.contains(spec.criterion_ids(), C))
            => holds(array.len(ver.tests_verifying(C)) >= 1))
    & all(C, str, all(T, str,
            holds(array.contains(ver.tests_verifying(C), T))
            => holds(ver.code_occurrences(T) >= 1))).
evidence := [static("the Verifies fields of the specification test definitions"), static("the test sources")].
```

### INV-VER-006 — The routine tier is a subset of the heavy tier

- **Statement:** Every test that runs in the routine tier also runs in the heavy tier with the same name and the same assertions; the heavy tier adds cases and tests but removes none.
- **Verification:** static-analysis

```formal
statement := all(T, str,
            holds(array.contains(ver.tests_in_tier(Routine()), T))
            => holds(array.contains(ver.tests_in_tier(Heavy()), T)
                     and ver.assertions_of(T, Routine()) == ver.assertions_of(T, Heavy())))
    & all(T, str, all(K, ver.test_case,
            holds(array.contains(ver.tests_in_tier(Routine()), T) and array.contains(ver.cases_of_test(T, Routine()), K))
            => holds(array.contains(ver.cases_of_test(T, Heavy()), K)))).
evidence := [static("the test lists of the routine and heavy tiers"), static("the test lists of the routine and heavy tiers")].
```

### INV-VER-007 — Conformance reports are equal across platforms

- **Statement:** For the committed corpus, the `report_hash` of the conformance report is equal on every platform of [replay-conformance.md](replay-conformance.md) §5 and equal to `CorpusManifest::expected_report_hash`.
- **Verification:** conformance

```test
kind := conformance.
given := [committed_corpus, platforms([NativeX86_64Linux(), NativeAarch64Linux(), NativeX86_64Windows(), Wasm32HeadlessChrome(), Wasm32HeadlessFirefox()])].
reference := corpus_manifest_expected_report_hash.
expect := [report_hash_differences_between_platforms == 0, report_hash_differences_from_reference == 0].
```

### INV-VER-008 — A fuzz oracle depends only on its input and the result

- **Statement:** The oracle of each fuzz target is a pure function of the input bytes and of the result of the function under test; it reads no clock, no environment, no file other than its inputs, and no state left by earlier inputs.
- **Verification:** static-analysis

```formal
statement := all(T, fuzz_target, all(A, str,
        holds(array.contains(fuzz.targets(), T) and array.contains(fuzz.oracle_reads(T), A))
        => holds(A == "input_bytes" or A == "result"))).
evidence := static("the oracle code of each fuzz target").
```

### INV-VER-009 — A performance workload's output depends only on its input

- **Statement:** For a fixed input, every invocation of a `PerfWorkload` returns the same output hash, regardless of cache state, thread count or the invocation count; a differing output fails the workload.
- **Verification:** replay

```test
kind := replay.
given := [fixture("perf-workloads", "every PerfWorkload with a fixed input"), cache_states([Cold(), Warm()]), thread_counts([1, 2, 4, 8]), repeated_invocations].
expect := [output_hash(invocation(W, Cache, Threads, I)) == output_hash(invocation(W, Cold(), 1, 0)), regression_verdict(WorkloadWithDifferingOutput) == Regressed()].
```
