# Input-to-photon pipeline for brush responsiveness

Owner: PERF. Subsystem index: [index.md](index.md). Budgets: [budgets-interactive.md](budgets-interactive.md)
REQ-PERF-011. Decision: [ADR-1058](../decisions/ADR-1058.md). Runtime steps: ARCH [runtime.md](../architecture/runtime.md) §6.

The brush is the most frequent interaction, so its path from a pointer event to the presented pixels is
specified stage by stage. Each stage has its own bound, and the end-to-end bound is the sum of the stage
bounds plus one frame of wait, which the design fixes (§3). The path is non-blocking: no frame waits for a
worker.

## 1. Stages and timestamps

| Stamp | Taken at | Meaning |
|---|---|---|
| `t0` | Host, when the pointer event is delivered to the application (eframe event time, monotonic) | Input time |
| `t1` | Event translated into a `CommandEnvelope` and pushed to the inbox | After event-to-command |
| `t2` | The preview query of the dab returned its tiles (section 2.1) | After the query, including the inline flatten |
| `t3` | The paint step of the same frame finished uploading the touched atlas slots | After upload |
| `t4` | The `present` call that displays the dab returned | Photon proxy |

`t4 − t0` is the input-to-photon latency. The stamps are written only to the stamp record that the harness of `eidovra-bench` holds (its `RunRecord` samples), never to `AppState`, a `Command` or an `Effect` (contracts §8, REQ-PERF-063). Each stamp is taken by one named module: `t0` by the event-delivery timing module of `eidovra-platform-native` or `eidovra-platform-web` (PLAT); `t1` by the input-translation module of `eidovra-ui` (UI); `t2` by the dispatch loop of `eidovra-runtime`, immediately after the preview query returns; `t3` and `t4` by the timing module of `eidovra-gpu` (REN), `t4` at the return of the `present` call. Stamp code is compiled only under the `perf-stamps` feature, which the harness build enables; a release build without it contains zero stamp reads (AC-PERF-063.1). The application cannot observe scan-out, so `t4` is the photon
proxy; the budgets are stated against it and the harness says so in every run record. The interactive surface is configured with `present_mode = Fifo` and `desired_maximum_frame_latency = 1`, and its swapchain texture is acquired inside S4 (ADR-1064). PLAT owns that configuration and must state it in `platforms/` (DEF-PLAT-R7-894); PERF relies on the values of ADR-1064 until PLAT does.

Stages:

| Stage | Interval | Work | Owner |
|---|---|---|---|
| S1 event to command | `t1 − t0` | Translate the pointer sample to a `qry:draw.preview` payload fragment (UI handler, no domain logic, contracts §2 rule 9) | UI |
| S2 preview | `t2 − t1` | `qry:draw.preview` of the dab (section 2.1): validate the dab and flatten the touched tiles inline when there are at most `INLINE_FLATTEN_TILES_MAX` of them (§2) | PXL, RAS, REN |
| S3 upload | `t3 − t2` | Upload the flattened touched tiles to the atlas (techniques-gpu.md §2) | eidovra-gpu (REN) |
| S4 present | `t4 − t3` | Paint the rest of the frame and present | UI, eidovra-gpu |

## 2. Inline flatten rule

- A dab that touches at most `INLINE_FLATTEN_TILES_MAX = 4` tiles flattens those tiles inside the preview query of the dab (section 2.1). The flatten is pure (contracts §2) and is bounded by the tile count, so it runs inline; ADR-1063 and ADR-0471 (contracts §14, rulings R2.8) allow this bounded inline work. A round dab of diameter at most `INLINE_DAB_DIAMETER_PX_MAX` (64 px) touches at most four tiles, because a span of at most 64 pixels covers at most two tiles on each axis.
- A dab that touches more tiles than that is not flattened by the query. The query returns the touched-tile list and no tile bytes, and the viewport shows the previous content of those tiles (techniques-gpu.md §2) while the stroke is live. The flatten happens at commit: when the pointer is released, the transition of `cmd:draw.stroke` returns `Effect::Job(JobRequest)` with `JobKind::FlattenTiles` for the touched-tile set, which the transition hands over as the job's input by value (contracts §4 and §5, so the transition stays pure and the core never waits). The job's `EffectResult` re-enters the core as `Command::EffectResult` and writes the flattened tiles, within the bound of AC-PERF-011.5. `JobKind::FlattenTiles` is defined by ADR-1087 and is admitted by ARCH under `performance/_interfaces.md` (DEF-ARCH-R11-891).
- The threshold is a `budgets.md` §2 constant. A stroke that continues across frames previews its dabs in order (section 2.1); the inline rule applies per dab.

### 2.1 Live stroke model

While the pointer is down, each dab is computed by `qry:draw.preview` (PXL), issued as a `QueryEnvelope` that carries the session's actor (rulings R2.2), of the stroke's `StrokeInput` so far, against the committed state. The query changes no state (PXL REQ-PXL-042), so no dab is a command and no dab adds a history entry, and the query writes no `DerivedStore` entry: `query` returns the flattened preview tiles in its `QueryResult`, each keyed by its `FlattenedTileKey`. The runtime's dispatch loop then places those tiles in the viewport's preview slot, which is boundary display state of the viewport adapter of `eidovra-runtime`, outside `AppState` and outside every core crate. Transition and query never read that slot, it is not persisted, and it is cleared when the stroke commits or is cancelled. The S3 stage uploads the tiles from that slot, and the stamps of section 1 are unchanged. On pointer release, one `cmd:draw.stroke` commits the whole `StrokeInput`; it writes the pixels of the last preview and makes one history entry (ADR-1062, PXL stroke model step 10). The S2 stage of section 1 is the cost of the preview query. Until PXL provides an incremental preview of the new segment, the S2 bound is measured on strokes of at most 1000 points (AC-PERF-051.3). A gesture longer than 1000 points is previewed as follows. From its 1001st point the boundary issues no `qry:draw.preview` for that gesture (navigation-picking.md §4 rule 10; the query refuses a payload of more than 1000 points with `err:draw.too_many_points`, stroke-model.md §6). The viewport keeps the last accepted preview until the commit at release replaces it with the pixels of the whole stroke. S1 still translates each sample, S2 and S3 do not run for those samples, and the frame cost of those frames is the S4 stage alone (AC-PERF-051.5 and AC-PERF-051.6).

## 3. Bound and frame alignment

With the stage bounds of [budgets-interactive.md](budgets-interactive.md) AC-PERF-011.3:

- S1 at most 0.5 ms, S2 at most 3.0 ms, S3 at most 2.0 ms (p95 on `HW-A`).
- Wait for the next frame's update: at most one frame interval, 16.7 ms on a 60 Hz display, because pointer events are delivered at the start of the next update.
- The paint and present of that frame: at most 8.0 ms of paint before the present call on `HW-A` (the frame time bound of REQ-PERF-014 allows this).

The design sum is `16.7 + 0.5 + 3.0 + 2.0 + 8.0 = 30.2 ms`, below the 33.3 ms p95 of REQ-PERF-011. The photon model adds one refresh interval under ADR-1064 (46.9 ms in total); that figure is written to every run record and is not measured. The bound is
achievable only because S2 and S3 happen in the frame that receives the event; a design that needed a second frame
for the result would exceed it, and that is why the inline rule exists.

## 4. Non-blocking requirement

### REQ-PERF-051 — The brush path never waits for a worker
- **Statement:** No frame of the application blocks on a job result, and a dab's stages S1 to S4 complete in the frame that receives its event when the dab is inline.
- **Priority:** must

#### AC-PERF-051.1 — No blocking waits
- **Criterion:** Over the 1000 dabs of `WL-DAB-SPR` (4 tiles each), the runtime's blocking-wait counter, incremented at every blocking receive on a job channel in the frame loop, reads zero at the end of the run. Zero blocking waits.
- **Verification:** unit (TEST-PERF-037)
- **Class:** exact

```formal
statement := holds(runtime.blocking_wait_count("WL-DAB-SPR") == 0).
evidence := concrete.
```

#### AC-PERF-051.2 — Inline dabs complete in their frame
- **Criterion:** For the 1000 dabs of `WL-DAB-SPR` (each touches 4 tiles, so each is inline), the `t3` stamp of each dab falls in the same frame as its `t1` stamp, zero exceptions.
- **Verification:** perf-regression (TEST-PERF-037)
- **Class:** exact

```test
kind := counted.
workload := "WL-DAB-SPR".
unit := "dab_whose_t3_frame_differs_from_t1_frame".
threshold := exact(0).
given := [dabs(1000), tiles_per_dab(4)].
```

#### AC-PERF-051.3 — Preview equals commit
- **Criterion:** For 1000 strokes on `WL-SPR-A`, drawn from the seeded stream with sample key `AC-PERF-051.3`, each of 1 to 1000 points, the pixels of the viewport preview slot after the last `qry:draw.preview` of each stroke (§2.1) equal the pixels written by its `cmd:draw.stroke` commit, byte for byte, with zero differences. Across all preview queries of each stroke, the `DerivedStore` gains zero entries and the state hash of `AppState` is unchanged by each query.
- **Verification:** unit (TEST-PERF-037)
- **Class:** exact
```formal
statement := all(S, perf.preview_stroke,
        holds(perf.preview_slot_pixels(S) == perf.commit_pixels(S)
              and array.all(perf.preview_queries(S), Q => perf.derived_store_entries_after(Q) == perf.derived_store_entries_before(Q)
                  and perf.app_state_hash_after(Q) == perf.app_state_hash_before(Q)))).
evidence := sampled(gen.PreviewStroke(1000), 1000, "AC-PERF-051.3").
```

#### AC-PERF-051.4 — One history entry per stroke
- **Criterion:** A stroke of 1000 dabs committed by one `cmd:draw.stroke` adds exactly one history entry; 1000 such strokes add 1000 entries in total, with zero differences.
- **Verification:** unit (TEST-PERF-037)
- **Class:** exact

```formal
statement := holds(perf.history_entries_added(perf.stroke_of_dabs(1000)) == 1)
    & holds(perf.history_entries_added(perf.strokes(1000)) == 1000).
evidence := [concrete, concrete].
```

#### AC-PERF-051.5 — No preview query past the 1000th point
- **Criterion:** For 10 gestures of 10 000 points each on `WL-STK`, the number of `qry:draw.preview` calls issued for samples 1001 to 10 000 is zero, in all 90 000 such samples. Zero calls.
- **Verification:** unit (TEST-PERF-037)
- **Class:** exact

```formal
statement := holds(perf.draw_preview_calls_after_point(perf.gestures("WL-STK", 10, 10000), 1000) == 0).
evidence := concrete.
```

#### AC-PERF-051.6 — Frame cost past the 1000th point
- **Criterion:** On `HW-A`, over the frames of the gestures of AC-PERF-051.5 that receive samples 1001 to 10 000 (S2 and S3 zero in those frames), the S4 stage has p95 at most 8.0 ms and the frame interval has p95 at most 16.7 ms. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-006)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-STK".
hardware := "HW-A".
percentile := 95.
threshold := [perf.stage_bound("HW-A", "S4", 8.0), perf.bound_at("HW-A", 95, 16.7)].
expect := [frames_receiving_samples == [1001, 10000], s2_and_s3_duration_in_those_frames == 0.0].
```

## 5. Invariants

### INV-PERF-009 — Stamps are monotonic
- **Statement:** For every dab, `t0 ≤ t1 ≤ t2 ≤ t3 ≤ t4`, with all stamps taken from the monotonic clock of the host.
- **Verification:** property (TEST-PERF-037)

```formal
statement := all(D, perf.dab_stamp_record,
        holds(array.sort(perf.stamps(D)) == perf.stamps(D) and perf.clock_of_stamps(D) == Monotonic())).
evidence := universal.
```

## 6. Error behaviour

- A dab that fails validation (for example a coordinate outside the canvas) returns the owner's error from `qry:draw.preview`; no state changes, and the commit at release is refused with the same error code (contracts §4). The latency of the rejected dab is measured but is not a budget sample.
- A failed upload is reported through `diag`; the tile keeps its previous content and is retried on the next frame.

## 7. Edge cases

- The first dab of a stroke touches up to 4 tiles of an empty layer; the flatten of an empty tile is the canonical empty tile of RAS, so the first dab's upload is at most 4 tiles.
- A dab on a tile boundary touches 4 tiles (the 2 × 2 neighbourhood of a 16 px brush). Its flatten and upload cost is 4 tiles, which is the worst case of AC-PERF-011.3.
- A dab during playback (timeline running) applies to the current frame only; the timeline clock is not read by the stroke (contracts §8).
- A pen dab carries the pressure, tilt and eraser end of `PointerSample`, with `PointerKind` and `PointerPhase` (rulings R5.4 and R5.5). Its stages and bounds are those of a mouse dab, and the stroke's cost does not depend on the pen fields. A host without pen support delivers mouse samples with pressure 1.0, reports `Degraded` (PLAT), and is measured on the same bound.

## 8. Platform considerations

- Native: the monotonic clock of the standard library. Browser: `performance.now()` with 100 µs resolution without cross-origin isolation (`hardware.md` §5); the browser bounds of AC-PERF-011.2 include that resolution.
- Browser: a stage that would block the main thread for more than the frame budget is a failure of REQ-PERF-026 (AC-PERF-026.3); the job result arrives as a message and is applied at the next callback (ARCH runtime.md §6.2).

## 9. Security considerations

Pointer samples are user input and carry no code. Their numeric fields are validated by the stroke payload rules before use (PXL stroke model §4, step 1), so a malformed sample is rejected at S2 and never reaches the upload.

## 10. Interaction behaviour

- The user sees the dab on the frame that receives it when the dab is inline (AC-PERF-051.2).
- A large stroke effect that uses a job shows the previous tile content for the job's duration, which AC-PERF-011.5 bounds; no spinner or progress indicator is shown for a single dab.

## 11. Testing requirements

- TEST-PERF-037 (unit, perf-regression, property): blocking-wait counter, same-frame completion and stamp monotonicity (AC-PERF-051.1 to 051.5, INV-PERF-009). TEST-PERF-006 measures the frame cost past the 1000th point (AC-PERF-051.6).
- The stage bounds themselves are verified by TEST-PERF-006 (`budgets-interactive.md` §2).

## 12. Acceptance criteria

AC-PERF-051.1 to 051.6 (§4), and the stage and end-to-end criteria AC-PERF-011.1 to 011.3 of [budgets-interactive.md](budgets-interactive.md).
