# Memory budgets: resident, undo retention, job bytes and GPU

Owner: PERF. Subsystem index: [index.md](index.md). Decision: [ADR-1060](../decisions/ADR-1060.md). Budget files: [budgets.md](budgets.md),
[budgets-interactive.md](budgets-interactive.md), [budgets-scale.md](budgets-scale.md).

Memory is measured in three separate pools, because they are bounded by different owners and freed
differently: the **non-derived** process memory (project, session, UI, allocator, runtime), the
**derived** cache (`DerivedStore`, bounded by ARCH's policy with PERF's constants), and the **GPU**
resources (wgpu allocations of `eidovra-gpu`). A total is their sum; no pool is hidden in another.

## 1. Accounting categories

### type:MemoryAccount

- **Owner:** PERF

```rust
pub struct MemoryAccount {
    pub non_derived_bytes: u64,      // maximum over samples of (working set minus derived.total_bytes), both read at one sample (native)
                                     //   or the sum of WebAssembly.Memory.buffer.byteLength over all instances (browser)
    pub derived_bytes: u64,          // DerivedStore::total_bytes (ARCH INV-ARCH-005)
    pub undo_retained_bytes: u64,    // counted by section 2.2; a subset of non_derived_bytes
    pub gpu_bytes: u64,              // sum of live wgpu buffer and texture allocations (eidovra-gpu)
    pub job_peak_bytes: u64,         // largest single-job peak, section 3
}
```

- `undo_retained_bytes` is a subset of `non_derived_bytes`, never added to it.
- `gpu_bytes` is never added to `non_derived_bytes`, because a discrete GPU's memory is not in the process working set. The combined footprint is bounded by the sum of the separate pool bounds, which is an implied ceiling and not a separate constant: native 1.5 GiB + 1 GiB + 256 MiB = 2.75 GiB (`non_derived_bytes`, `derived_bytes`, viewport and instance buffers at 128 MiB each); browser 1 GiB + 256 MiB + 256 MiB = 1.5 GiB. ADR-1060 gives the undo rule.
- The working set is `WorkingSetSize` (Windows, `GetProcessMemoryInfo`) and `VmRSS` (Linux), read at each frame boundary and at the end of each measured run; these are the sample points. `non_derived_bytes` is the maximum over the sample points of the working set minus `derived_bytes`, both read at the same sample point. The peak counters `PeakWorkingSetSize` and `VmHWM` are not used, because a peak is a maximum over the process lifetime and cannot be paired with a value at one instant. On the browser, the same points read the sum of `WebAssembly.Memory.buffer.byteLength` over the main-thread instance and every worker instance (section 10).

## 2. Structural sharing and undo retention

### 2.1 Tile and node arithmetic

- RGBA tile: `64 × 64 × 4 = 16 384` bytes (ADR-0350). Grayscale tile: `64 × 64 × 2 = 8 192` bytes. Indexed tile: `64 × 64 × 1 = 4 096` bytes.
- Map node: an `imbl::OrdMap` node holds up to 64 values (imbl documentation, cited in References). Its byte size is measured, not assumed; the budget is stated on the measured retained bytes of section 2.2.
- A stroke commit allocates new payloads only for the tiles it writes and new map path nodes only for the changed entries (ADR-0009, ADR-0350). Its retained cost is `new_tiles × tile_bytes + new_nodes × node_bytes + command_payload_bytes`.

### 2.2 Retained bytes of an undo history

Each undo entry of PER holds the root of the pre-state of its command, and each redo entry holds the post-state root (ADR-1069). Let `R_H` be the set of these roots and `R_cur` the root of the current state. Then

```
retained(H) = Σ over distinct allocations a reachable from R_H and not reachable from R_cur of size(a)
```

Allocations are identified by address. `size(a)` is the allocation size of a tile payload (`Arc<Tile>`, RAS), of a map node (measured, section 2.1) or of a command payload. The sum is computed by a reachability walk in the tool crate. The walk first collects the addresses reachable from `R_cur`, then visits the nodes reachable from `R_H`, and sums the sizes of those whose address is not in the first set, counting each address once. Its cost is linear in the number of distinct nodes reachable from `R_H` and `R_cur`. It uses the `ContentWalk` of PER (`performance/_interfaces.md` Consumes). The core counts nothing (contracts §2).

### REQ-PERF-023 — Undo retention is bounded and counted by sharing
- **Statement:** The retained bytes of the reference histories are bounded, and every retained byte is counted once, by allocation identity.
- **Priority:** must

#### AC-PERF-023.1 — 100-entry history
- **Criterion:** After `WL-UNDO-100` (100 strokes) on `WL-STK`'s cel, `retained(H)` is at most 256 MiB (268 435 456 bytes) on `HW-A` and `HW-B`, and at most 128 MiB (134 217 728 bytes) on the browser classes. Measured once per run, n = 10 runs.
- **Verification:** perf-regression (TEST-PERF-022)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-UNDO-100".
hardware := ["HW-A", "HW-B", "HW-C-GPU"].
percentile := 100.
threshold := [perf.bound_at("HW-A", 100, 268435456), perf.bound_at("HW-B", 100, 268435456), perf.bound_at("HW-C-GPU", 100, 134217728)].
runs := 10.
expect := [cel_of == "WL-STK", strokes == 100, measured_once_per_run == true].
```

#### AC-PERF-023.2 — 1000-entry stress history
- **Criterion:** After `WL-UNDO-1000` (1000 strokes of 100 points), `retained(H)` is at most 512 MiB on `HW-A` and `HW-B`, and at most 256 MiB on the browser classes. n = 5 runs.
- **Verification:** perf-regression (TEST-PERF-022)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-UNDO-1000".
hardware := ["HW-A", "HW-B", "HW-C-GPU"].
percentile := 100.
threshold := [perf.bound_at("HW-A", 100, 536870912), perf.bound_at("HW-B", 100, 536870912), perf.bound_at("HW-C-GPU", 100, 268435456)].
runs := 5.
expect := [strokes == 1000, points_per_stroke == 100].
```

#### AC-PERF-023.3 — Sharing is exact
- **Criterion:** For 1000 random stroke sequences of 1 to 20 strokes each on a 256 × 256 cel, the value of `retained(H)` from the reachability walk of section 2.2 equals the value from an independent reference walk over the same graph (a second implementation that collects addresses into a set), with zero differences. Also `retained(H) ≤ Σ_k (new_tiles_k × tile_bytes + new_nodes_k × node_bytes + payload_k)`, where `new_*` are counted from the transitions, holds for every sequence, with zero violations.
- **Verification:** property (TEST-PERF-022)
- **Class:** exact

```formal
statement := all(H, perf.stroke_sequence_history,
        holds(perf.retained(H) == perf.retained_reference_walk(H)
              and perf.retained(H) =< perf.new_allocation_bound(H))).
evidence := sampled(gen.StrokeSequence, 1000).
```

## 3. Job peak bytes

Every `Effect::Job` declares its peak working set before it starts; a job whose declared or measured peak
is refused by its owner with the owner's limit error. For a render (REN) the refusal is `err:render.limit_exceeded`
with `limit = "memory"`, and its threshold is `RENDER_BYTE_BUDGET` (1 GiB, ADR-0418) on native hosts and
`JOB_BYTE_BUDGET_BROWSER` (256 MiB) on the browser profile (ADR-1079).

The declared peak of a render is its planned byte count `P` of `rendering/pipeline.md` section 12, computed from
the request before any allocation:

- `P = W*H*B_pix + F*B_frag + channels + R`, with `B_pix = 29` bytes per pixel (the G-buffer record), `B_frag = 24`
  bytes per fragment entry (`output-outlines-transparency.md` section 4.1), `F` the fragment entry count, which is at
  most `MAX_FRAGMENT_ENTRIES` = 16 777 216 (ADR-0418), `R` the `RasterScene` term of `rasterization.md` section 1.4 (zero
  for an empty scene), and the optional channels of `pipeline.md` section 6.
- The shading buffer adds 4 bytes per pixel and the colour buffer 1 byte per pixel when `Indexed` or 4 when `Rgba`
  (`pipeline.md` section 12).
- Examples, with no optional channels and an empty scene. At 1024 × 1024 with `F = 8·W·H` (8 388 608 entries):
  `P = 30 408 704 + 201 326 592 + 4 194 304 + 4 194 304 = 240 123 904` bytes (229 MiB), within 256 MiB. At 2048 × 2048
  with `F = MAX_FRAGMENT_ENTRIES`: `P = 121 634 816 + 402 653 184 + 16 777 216 + 16 777 216 = 557 842 432` bytes (532 MiB),
  above 256 MiB and within 1 GiB.
- A request whose fragment entries would exceed `MAX_FRAGMENT_ENTRIES` is refused with `limit = "fragments"` before allocation.

### 3.1 Measured job peak

The harness attributes every live allocation of a job to the job id that was active on the allocating thread, with the counting allocator of the tool crate. A job's measured peak is the maximum, over its step boundaries and its `Done`, of the bytes live and attributed to it. The declared peak of a render job is `P` of section 3 for its request. A job whose owner declares no peak is `undeclared`, which fails AC-PERF-031.2.

### REQ-PERF-031 — Declared job peaks are checked before allocation
- **Statement:** A job's declared peak is checked against its profile's `JOB_BYTE_BUDGET_*` before the job allocates, and a job whose measured peak exceeds its declared peak is a failure of the owner's test.
- **Priority:** must

#### AC-PERF-031.1 — Refusal before allocation
- **Criterion:** For 20 render requests of 2048 × 2048 with `F = MAX_FRAGMENT_ENTRIES` (planned bytes `P = 557 842 432` each, section 3), on the browser profile, each is refused with `err:render.limit_exceeded` (`limit = "memory"`) before any allocation (allocation counter zero), in 20 of 20 cases. The same requests are accepted on native hosts, since `P` is within `RENDER_BYTE_BUDGET`, and a 1024 × 1024 request with `F = 8·W·H` (`P = 240 123 904`) is accepted on the browser profile.
- **Verification:** unit (TEST-PERF-023)
- **Class:** exact

```formal
statement := all(Q, perf.wide_render_request,
        holds(perf.browser_outcome(Q) == Err("render.limit_exceeded")
              and perf.refusal_limit(Q) == "memory"
              and perf.allocations_before_refusal(Q) == 0)
        & holds(perf.native_accepts(Q)))
    & holds(perf.browser_accepts(perf.render_request(1024, 1024, 8))).
evidence := [exhaustive, concrete].
```

#### AC-PERF-031.2 — Measured peak does not exceed declared peak
- **Criterion:** For the render jobs `WL-CAN-256` (canonical flatten, 256 × 256) and `WL-CAN-VIEW` (1920 × 1080), the measured job peak is at most the declared peak of section 3 in every run, with zero exceedances over 5 runs each, and no job of this set is `undeclared`. Tolerance: 0 % above the declared peak.
- **Verification:** perf-regression (TEST-PERF-023)
- **Class:** exact

```test
kind := counted.
workload := ["WL-CAN-256", "WL-CAN-VIEW"].
unit := "job_peak_byte".
threshold := at_most(declared_job_peak("memory.md section 3")).
runs := 5.
expect := [runs_over_declared_peak == 0, undeclared_jobs == 0].
```

## 4. Bake raster copies

EDIT's bake never flattens or copies pixel content (ADR-0505). Its raster copy cost is therefore zero
bytes of new tile payload: a bake of a generated node reuses the existing stored geometry and adds only
the stored node records it materialises. The bake's added bytes are the encoded size of those records,
bounded by `MAX_NODES_PER_ASSET` (DATA).

## 5. Memory and GPU requirements

### REQ-PERF-024 — Non-derived memory is bounded on each profile
- **Statement:** The non-derived working set of the reference workload stays within the bound of its profile, with the derived cache at its own budget on top.
- **Priority:** must

#### AC-PERF-024.1 — Native working set
- **Criterion:** With `WL-SPR-A` open, `WL-UNDO-100` applied, and the viewport at zoom 4, the peak `non_derived_bytes` is at most 1.5 GiB (1 610 612 736 bytes) on `HW-A` and on `HW-B`, over n = 5 runs. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-024)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-SPR-A".
hardware := ["HW-A", "HW-B"].
percentile := 100.
threshold := [perf.bound_at("HW-A", 100, 1610612736), perf.bound_at("HW-B", 100, 1610612736)].
runs := 5.
expect := [undo_workload == "WL-UNDO-100", zoom == 4, viewport == "WL-VIEW"].
```

#### AC-PERF-024.2 — Derived cache at its budget
- **Criterion:** With the same state and the derived store filled to `DERIVED_BUDGET_NATIVE`, `derived_bytes` never exceeds `DERIVED_BUDGET_NATIVE` at any measured instant, and the peak `non_derived_bytes` stays at most the value of AC-PERF-024.1. Zero violations over the run.
- **Verification:** perf-regression (TEST-PERF-024)
- **Class:** exact

```test
kind := perf_regression.
workload := "WL-SPR-A".
hardware := ["HW-A", "HW-B"].
percentile := 100.
threshold := [perf.bound_at("HW-A", 100, limit.derived_budget_native), perf.bound_at("HW-B", 100, limit.derived_budget_native), bound(non_derived_working_set, "AC-PERF-024.1")].
expect := [derived_store_filled_to_budget == true, derived_bytes_violations == 0].
```

#### AC-PERF-024.3 — Browser linear memory
- **Criterion:** With the same state on `HW-C-GPU`, the peak `non_derived_bytes` (the sum of all wasm linear memories of section 10) is at most 1 GiB (1 073 741 824 bytes), and `derived_bytes` never exceeds `DERIVED_BUDGET_BROWSER`. n = 5 runs each. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-024)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-SPR-A".
hardware := ["HW-C-GPU"].
percentile := 100.
threshold := [perf.bound_at("HW-C-GPU", 100, limit.derived_budget_native), perf.bound_at("HW-C-GPU", 100, limit.derived_budget_browser)].
runs := 5.
expect := [same_state_as == "AC-PERF-024.1", wasm_memories_summed == true].
```

### REQ-PERF-025 — GPU memory is bounded and steady after warm-up
- **Statement:** The viewport and the instance buffers stay within their GPU bounds, and steady-state frames allocate no GPU memory.
- **Priority:** must

#### AC-PERF-025.1 — Viewport resources
- **Criterion:** `gpu_bytes` of the viewport resources for `WL-SPR-A` at zoom 4 (tile atlas pages, pipelines, uniform and vertex buffers, and on the WebGPU path the visibility buffers of AC-PERF-054.2, which are 16 588 800 bytes at `WL-VIEW`; the swap chain excluded) is at most 128 MiB (134 217 728 bytes) on `HW-A`, `HW-B` and both browser classes. The atlas accounts for at most `ATLAS_PAGES_MAX` pages of 16 MiB. n = 5 runs.
- **Verification:** perf-regression (TEST-PERF-025)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-SPR-A".
hardware := ["HW-A", "HW-B", "HW-C-GPU"].
percentile := 100.
threshold := [perf.bound_at("HW-A", 100, 134217728), perf.bound_at("HW-B", 100, 134217728), perf.bound_at("HW-C-GPU", 100, 134217728)].
runs := 5.
expect := [zoom == 4, atlas_pages =< limit.atlas_pages_max, swap_chain_excluded == true, visibility_buffer_bytes == 16588800].
```

#### AC-PERF-025.2 — Forest instance buffers
- **Criterion:** The instance buffers for `WL-FOR-L` (its 90 000 objects; each translation-only instance is one 24-byte `InstanceOffset` record of REN `UploadKind::Instances`, `gpu-architecture.md` §10, `rendering/rasterization.md` §1.4 and `rendering/gpu-shaders.md` binding 2, so 2 160 000 bytes for 90 000 such records, and instances with other transforms are uploaded as their own parts and counted by their allocation size; the domain `InstanceSet` record of `ENV` is 108 bytes and is not uploaded) are at most 128 MiB (134 217 728 bytes) on `HW-A`, `HW-B` and `HW-C-GPU`. Measured by allocation size. Zero violations.
- **Verification:** perf-regression (TEST-PERF-025)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-L".
hardware := ["HW-A", "HW-B", "HW-C-GPU"].
percentile := 100.
threshold := [perf.bound_at("HW-A", 100, 134217728), perf.bound_at("HW-B", 100, 134217728), perf.bound_at("HW-C-GPU", 100, 134217728)].
expect := [translation_only_records == 90000, translation_only_bytes == 2160000, instance_record_bytes == 24, measured_by == AllocationSize()].
```

#### AC-PERF-025.3 — No steady-state GPU allocation
- **Criterion:** Over 600 measured frames of `WL-FOR-L` and of `WL-SPR-A` at zoom 4 after 120 warm-up frames, the number of GPU buffer or texture allocations created during measured frames is zero, and the number of bytes allocated is zero. Zero allocations in both views.
- **Verification:** perf-regression (TEST-PERF-025)
- **Class:** exact

```test
kind := counted.
workload := ["WL-FOR-L", "WL-SPR-A"].
unit := "gpu_buffer_or_texture_allocation".
threshold := exact(0).
given := [warmup_frames(120), measured_frames(600), view("WL-SPR-A", zoom(4))].
runs := 600.
expect := [bytes_allocated_in_measured_frames == 0].
```

## 6. ENV budgets adopted

The byte figures of `environments/limits.md` §6 are the per-job and per-result memory of ENV and are
adopted without change. They are verified with the forest workloads by TEST-PERF-016 and are not separate
budgets:

- Tile candidate memory: at most 1.5 MiB per tile job (`MAX_CANDIDATES_PER_TILE · 24` bytes).
- Tile placement memory: at most 5 MiB per tile result (`MAX_PLACEMENTS_PER_TILE · 80` bytes).
- Terrain build memory: `5 · MAX_TERRAIN_SAMPLES` bytes. At the 262 144 samples of `WL-FOR-*` this is 1 310 720 bytes (1.25 MiB, computed as 5 × 262 144). At `MAX_TERRAIN_SAMPLES` (1 050 625 samples, `environments/limits.md` §2) it is 5 253 125 bytes (5.01 MiB, the figure of `environments/limits.md` §6 rounded to 5 MiB). Both figures are the same formula at different sample counts.
- Instance set memory: at most 6.75 MiB per set (`MAX_INSTANCES_PER_SET · 108` bytes).

## 7. Invariants

### INV-PERF-004 — Derived and undo bytes are never double counted
- **Statement:** A byte is counted in exactly one of `non_derived_bytes`, `derived_bytes` and `gpu_bytes`, and `undo_retained_bytes` is a subset of `non_derived_bytes`.
- **Verification:** unit (TEST-PERF-024)

```formal
statement := all(B, perf.counted_byte, holds(perf.counted_in_count(B) == 1))
    & all(S, perf.memory_state,
        holds(array.all(perf.undo_retained_bytes(S), perf.is_member_of_non_derived(S)))).
evidence := [universal, universal].
```

## 8. Error behaviour

- A budget exceedance during a measured run is a failed measurement, not a runtime error of the application. The application's own limits return their owner's errors (section 3); PERF does not add an error code.
- `DerivedStore` eviction is the mechanism that keeps `derived_bytes` within budget (ARCH REQ-ARCH-091); a value larger than the budget is not cached and its job is still `Done` (ARCH incremental-computation.md §2).

## 9. Edge cases

- A 4096 × 4096 canvas with every tile occupied (`WL-LRG`) is 4096 tiles, below `MAX_TILES_PER_BUFFER` (65 536, RAS `raster/pixel-buffer.md`).
- An undo entry that touches no tile (a pure property change) retains only its command payload; its retained bytes are the payload size.
- A GPU device loss during a measured run voids the run; it is not counted as a memory figure.

## 10. Platform considerations

- Native: the process working set includes driver allocations that are not GPU resources; the harness reports them within `non_derived_bytes` on Windows and Linux, and this is stated in the run header.
- Browser: the wasm linear memory grows monotonically in 64 KiB pages (WebAssembly JS API, cited in References); the harness samples its byte length, not the browser process, so the browser's own memory is outside this budget. The browser account is the sum of the byte lengths over the main-thread instance and every worker instance; each worker instance is a separate linear memory (ADR-0005), and there are at most `BROWSER_WORKERS_MAX` workers. The worker count is recorded in `RunRecord.workers`.
- The visibility buffers of AC-PERF-054.2 are allocated only on a backend that reports `Compute` and `AtomicU32` (`rendering/gpu-capabilities.md`, REQ-REN-1435). Every browser class of the release gate reports both, so the bound of AC-PERF-025.1 is measured with them allocated.

## 11. Security considerations

Memory bounds are the defence against allocation exhaustion from untrusted payloads: the limits of the owners (DATA `MAX_COMMAND_PAYLOAD_BYTES`, REN fragment limits, ENV candidate limits) are enforced before allocation, and the budgets here are the measured confirmation.

## 12. Interaction behaviour

Not applicable as a user-facing behaviour. The application shows memory figures only in diagnostics (`diag`); their presentation belongs to UI.

## 13. Testing requirements

- TEST-PERF-022 (property, perf-regression): undo retention of the two histories and the exact sharing count.
- TEST-PERF-023 (unit): pre-allocation refusal of oversized jobs.
- TEST-PERF-024 (perf-regression, unit): working-set bounds, derived bound, browser linear memory and the no-double-count invariant.
- TEST-PERF-025 (perf-regression): GPU bounds and the steady-state allocation count.

## 14. Acceptance criteria

REQ-PERF-023 (AC-PERF-023.1 to 023.3), REQ-PERF-031 (AC-PERF-031.1), REQ-PERF-024 (AC-PERF-024.1 to 024.3) and REQ-PERF-025 (AC-PERF-025.1 to 025.3). REQ-PERF-031 is the job-peak requirement; REQ-PERF-024 is the working-set requirement.

## References

- imbl 7.0.2 documentation, `OrdMap` (B+ tree, up to 64 values per node) and structural sharing: https://docs.rs/imbl/latest/imbl/
- WebAssembly JavaScript API, `Memory` (64 KiB pages, 65 536 pages maximum for 32-bit memories): https://developer.mozilla.org/en-US/docs/WebAssembly/JavaScript_interface/Memory/Memory
- wgpu `Limits` (wgpu 31.0.1 documentation): https://docs.rs/wgpu/latest/wgpu/struct.Limits.html
