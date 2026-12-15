# Effects and jobs: requirements

Owner: ARCH. Subsystem index: [index.md](index.md). The definitions these requirements verify are in [effects-jobs.md](effects-jobs.md); the error codes are its §6.

## Requirements

### REQ-ARCH-060 — Every effect has a deterministic id
- **Statement:** The id of each effect is `EffectId { actor, command, index }` as defined in §2 and is the same for equal inputs.
- **Priority:** must

#### AC-ARCH-060.1 — Ids are unique and stable
- **Criterion:** For 10 000 random transactions the effect ids within one transition are pairwise distinct and equal across two runs. Zero violations.
- **Verification:** property (TEST-ARCH-060)
- **Class:** exact

```formal
statement := all(T, transaction,
        all(I, u64, all(J, u64, (holds(I < J and J < array.len(arch.effect_ids(T)))
            => holds(array.get(arch.effect_ids(T), I) \== array.get(arch.effect_ids(T), J)))))
      & holds(arch.effect_ids(T) == arch.effect_ids_second_run(T))).
evidence := sampled(gen.Transaction, 10000).
```

#### AC-ARCH-060.2 — Job ids follow the derived-id construction
- **Criterion:** For 1000 fixed `EffectId` values, `derive_job_id` equals the 128-bit vector of the construction of ADR-0145 (context `eidovra.job-id.v1`, material `b"job" || canonical(effect)`, little-endian low 127 bits, origin bit set), and the text form begins with `job_`. Zero differences.
- **Verification:** conformance (TEST-ARCH-138)
- **Class:** exact

```test
kind := conformance.
given := [fixed_effect_ids(1000)].
reference := "ADR-0145".
tolerance := exact.
expect := [differing_job_ids == 0, job_text_prefix == "job_"].
```

### REQ-ARCH-061 — Results of cancelled jobs never reach state
- **Statement:** A result whose id is in `cancelled_effects` is ignored and changes nothing.
- **Priority:** must

#### AC-ARCH-061.1 — Ignored result
- **Criterion:** After `job.cancel`, delivering the job's `Done` result leaves `derived` and `session` byte-identical. Zero violations over 1000 cancellations.
- **Verification:** unit (TEST-ARCH-061)
- **Class:** exact

```formal
statement := all(C, arch.cancelled_job_case, holds(arch.derived_after_done(C) == arch.derived_before(C) and arch.session_after_done(C) == arch.session_before(C))).
evidence := sampled(gen.CancelledJobCase, 1000).
```

### REQ-ARCH-062 — Cancellation rules
- **Statement:** Only `Queued` and `Running` jobs can be cancelled; the others return `err:job.not_cancellable`.
- **Priority:** must

#### AC-ARCH-062.1 — Status table
- **Criterion:** For each of the five `JobStatus` values, `job.cancel` succeeds exactly for `Queued` and `Running`. Five of five cases.
- **Verification:** exhaustive (TEST-ARCH-062)
- **Class:** exact

```formal
statement := all(St, job_status, holds(arch.cancel_succeeds(St) == (St == Queued() or St == Running()))).
evidence := exhaustive.
```

### REQ-ARCH-063 — Jobs are pure resumable steps
- **Statement:** Each `JobDef` is a pure step machine whose state between steps is canonical bytes, and a job run in one piece equals the same job run with a serialize/deserialize round trip between every step.
- **Priority:** must

#### AC-ARCH-063.1 — Round-trip between steps does not change output
- **Criterion:** For each `JobKind` and 100 generated inputs, the output bytes with and without a canonical round trip of `JobState` after every step are identical. Zero differences.
- **Verification:** replay (TEST-ARCH-063)
- **Class:** exact

```test
kind := replay.
given := [each_job_kind, generated_job_inputs(100)].
do := [run_in_one_piece, run_with_canonical_round_trip_after_every_step].
expect := [output_difference_count == 0].
```

#### AC-ARCH-063.2 — Step work is bounded
- **Criterion:** Every `step` call reports at most `JOB_STEP_BUDGET_UNITS = 2^20` work units for every kind on the reference workloads of `performance/workloads.md` that exercise each kind (`WL-GEN` for `GeneratorEval`, and the workloads of that file for the other four kinds). Zero steps over budget.
- **Verification:** perf-regression (TEST-ARCH-064)
- **Class:** exact
- **Test:** ? The criterion says "every kind" but names the workloads only for "the other four kinds" (WL-GEN for GeneratorEval); `JobKind` has <!--n:variants:JobKind-->20 variants, so nineteen kinds besides GeneratorEval. Also no hardware (HW-) id is named, and the percentile and pass share are not stated (the readings: a 100th percentile with every run passing). Which workload ids cover each kind, which hardware, and is the bound a 100th percentile?

### REQ-ARCH-064 — Effect request ownership is complete
- **Statement:** Every variant of `Effect` has a request type with exactly one owner listed in §1.1.
- **Priority:** must

#### AC-ARCH-064.1 — Owner table complete
- **Criterion:** The number of rows of §1.1 equals the number of variants of `Effect` (15, ADR-1602), and each row names one area code. Zero differences.
- **Verification:** static-analysis (TEST-ARCH-140)
- **Class:** exact

```formal
statement := holds(array.len(arch.effect_owner_rows()) == 15) & all(R, arch.effect_owner_row, holds(arch.names_one_area_code(R))).
evidence := [static("TEST-ARCH-140"), static("TEST-ARCH-140")].
```

### REQ-ARCH-065 — Job outputs are bounded and checked
- **Statement:** A job output of at most `JOB_OUTPUT_INLINE_MAX` bytes travels inline, a larger one is spilled, and every output's hash is checked against its bytes (§3.4 R2).
- **Priority:** must

#### AC-ARCH-065.1 — Threshold and spill
- **Criterion:** An output of exactly 1 048 576 bytes is `JobPayload::Inline`, and one of 1 048 577 bytes is `JobPayload::Spilled` with `len` equal to its length; the blob store holds the bytes under `content_hash` after the result is submitted. Zero violations over 100 outputs at each size.
- **Verification:** unit (TEST-ARCH-065)
- **Class:** exact

```formal
statement := all(O, job_result, holds(len(O) == 1048576) => holds(payload(O) == Inline(output_bytes(O))))
        & all(O, job_result, holds(len(O) == 1048577)
            => holds(is_spilled(payload(O)) and spilled_len(payload(O)) == len(O)
                     and blob.get(arch.blob_store_after_submit(O), content_hash(O)) == Some(output_bytes(O)))).
evidence := [sampled(gen.JobResultOfLen(1048576), 100), sampled(gen.JobResultOfLen(1048577), 100)].
```

#### AC-ARCH-065.2 — Hash mismatch rejected
- **Criterion:** An inline result whose `content_hash` differs from `blake3::hash` of its bytes returns `err:effect.result_mismatch` and changes no state; 1000 random corruptions give zero accepted results.
- **Verification:** unit (TEST-ARCH-066)
- **Class:** exact

```formal
statement := all(C, effect_corruption, holds(cmd:effect.result(C) == Err("effect.result_mismatch") and arch.state_after_result(C) == arch.state_before(C))).
evidence := sampled(gen.EffectCorruption, 1000).
```

### REQ-ARCH-066 — Job lifecycle is the table of §3.4
- **Statement:** Every row of the lifecycle table L1 to L9 holds, and no other transition of a job's status occurs.
- **Priority:** must

#### AC-ARCH-066.1 — Every row observed
- **Criterion:** A scripted scenario test drives each of the rows L1 to L9 once and checks the resulting status, `effects_in_flight` membership and `cancelled_effects` membership against the table. Nine of nine rows.
- **Verification:** unit (TEST-ARCH-067)
- **Class:** exact

```formal
statement := all(R, lifecycle_row,
        holds(arch.status_after_row(R) == arch.table_status(R)
              and arch.in_flight_member_after_row(R) == arch.table_in_flight_member(R)
              and arch.cancelled_member_after_row(R) == arch.table_cancelled_member(R))).
evidence := exhaustive.
```

#### AC-ARCH-066.2 — Out-of-order results are applied
- **Criterion:** 1000 jobs started, then their results applied in a random permutation of completion order (with system actor ids), leaves every job `Done` and every derived entry present. Zero losses.
- **Verification:** property (TEST-ARCH-068)
- **Class:** exact
- **Formal:** ? The criterion gives 1000 jobs in one random completion order and no number of permutations or cases. Is the statement one permutation of the 1000 jobs (one case), or the property checked over N random permutations (and if so, what N)?

#### AC-ARCH-066.3 — Every result-bearing kind is applied
- **Criterion:** One effect of each of the six kinds `Store`, `Job`, `Gpu`, `ClipboardRead`, `WriteFiles` and `PickFile` is returned by a transition, and `effects_in_flight` holds exactly those six ids afterwards (rule S3); a matching `EffectResult` for each, submitted through `cmd:effect.result` under the actor `system`, is applied (the `Gpu` `Presented` result sets `session.gpu_timings`, the others reach their owner's handler), each id leaves `effects_in_flight`, and none returns `err:effect.unknown_effect`. An effect of each of the seven kinds that expect no result is returned and none is inserted. Thirteen of thirteen kinds.
- **Verification:** unit (TEST-ARCH-067)
- **Class:** exact

```formal
statement := all(K, effect_kind,
        (holds(arch.expects_result(K))
            => (holds(array.any(arch.in_flight_after_return(K), Same(arch.effect_id(K))))
                & holds(is_ok(cmd:effect.result(arch.result_for(K), actor_system())))
                & holds(cmd:effect.result(arch.result_for(K), actor_system()) \== Err("effect.unknown_effect"))
                & holds((\+ array.any(arch.in_flight_after_result(K), Same(arch.effect_id(K)))))))
      & (holds((\+ arch.expects_result(K)))
            => holds((\+ array.any(arch.in_flight_after_return(K), Same(arch.effect_id(K))))))
      & (holds(K == Gpu())
            => holds(gpu_timings(session(arch.state_after_result(K))) == arch.presented_timings(arch.result_for(K)))))
    & holds(arch.in_flight_after_returning_all_result_kinds() == arch.result_kind_effect_ids()
            and array.len(arch.result_kind_effect_ids()) == 6).
evidence := [exhaustive, concrete].
```

### REQ-ARCH-067 — Inputs are resolved before start
- **Statement:** `start` receives resolved bytes only; an unresolvable `ByHash` input yields `err:job.input_missing` from the adapter, and no `step` runs.
- **Priority:** must

#### AC-ARCH-067.1 — Missing input fails before start
- **Criterion:** A `ByHash` input whose hash is absent from the blob source yields an `EffectResult` failure with `err:job.input_missing` and `details.hash` equal to the requested hash; the `start` counter stays at 0. 100 of 100 cases.
- **Verification:** unit (TEST-ARCH-069)
- **Class:** exact

```formal
statement := all(H, content_hash, holds((\+ arch.blob_source_has(H))) => holds(arch.input_result(H) == Err("job.input_missing") and arch.input_failure_hash(H) == H and arch.start_calls(H) == 0)).
evidence := sampled(gen.AbsentHash, 100).
```

### REQ-ARCH-069 — A job result commits only against its base revision
- **Statement:** When a job request carries a base revision, its result is applied only if the head of the branch still equals that revision; otherwise the job is `Failed` with `err:job.base_revision_stale` and nothing else changes (rule R6, row L10).
- **Priority:** must

#### AC-ARCH-069.1 — Stale base leaves the result unapplied
- **Criterion:** For 1000 jobs whose base revision is advanced by one revision before their result arrives, the job status is `Failed` with `err:job.base_revision_stale`, `derived` has no entry under the job's `cache_key`, and the `project` value is byte-identical to its value before the result; for 1000 jobs whose base is still the head, the result is applied. Zero violations in both cases.
- **Verification:** unit (TEST-ARCH-134)
- **Class:** exact

```formal
statement := all(J, arch.stale_base_job, holds(arch.job_status(J) == Failed() and arch.job_outcome(J) == Err("job.base_revision_stale") and (\+ arch.derived_has_entry(J)) and arch.project_bytes(J) == arch.project_bytes_before(J))) & all(J, arch.current_base_job, holds(arch.result_applied(J))).
evidence := [sampled(gen.StaleBaseJob, 1000), sampled(gen.CurrentBaseJob, 1000)].
```

### REQ-ARCH-068 — Effect kinds are total and pure
- **Statement:** `effect_kind` maps every `Effect` value to exactly one `EffectKind` (§2.1), and the mapping is the same on every host.
- **Priority:** must

#### AC-ARCH-068.1 — Mapping table
- **Criterion:** For each of the 14 `Effect` variants, and for each of the 4 `ClipboardRequest` variants (`Read`, `WriteText`, `WriteImage`, `WriteHtml`), `effect_kind` returns the kind stated in §2.1 (`Read` gives `ClipboardRead`; the three write variants give `ClipboardWrite`). 18 of 18 cases, and the mapping is identical in native and browser builds.
- **Verification:** unit (TEST-ARCH-132)
- **Class:** exact

```formal
statement := all(E, effect_variant, holds(effect_kind(E) == effect.table_kind(E)))
    & all(R, clipboard_request, holds(effect_kind(Clipboard(R)) == (R == Read() -> ClipboardRead() ; ClipboardWrite()))).
evidence := [exhaustive, exhaustive].
```
