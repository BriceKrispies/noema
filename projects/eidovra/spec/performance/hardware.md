# Reference hardware classes

Owner: PERF. Subsystem index: [index.md](index.md). Decision: [ADR-1050](../decisions/ADR-1050.md).

This file fixes the machines on which every performance budget of [budgets.md](budgets.md) is measured.
A number has no meaning without the machine that produced it, so the classes below are part of the
requirement: a budget is verified only on its class, and a measurement taken elsewhere is recorded as
informational and never gates a stack.

## 1. Purpose and scope

Four reference classes cover the four runtime profiles of the application:

| Code | Profile | Used for |
|---|---|---|
| `HW-A` | Native desktop, discrete GPU | Primary native budgets; single-thread reference (`REF-ST`) |
| `HW-B` | Native laptop, integrated GPU | Lower native budgets; the minimum supported native machine |
| `HW-C-GPU` | Browser on `HW-B`, WebGPU enabled | Browser budgets on the WebGPU path |

Native aarch64, Firefox and Safari are conformance targets (contracts §10 and VER) and have no performance
class in version 1 (ADR-1640). A budget is never extrapolated to a class that is not listed here.

`REF-ST` is the single-thread reference used by PHY's single-thread budgets (`physics/performance.md`
§4). It is one core of `HW-A` with the other cores idle.

## 2. The class record

### type:HardwareClass

- **Owner:** PERF

```rust
pub struct HardwareClass {
    pub code: &'static str,              // "HW-A", "HW-B", "HW-C-GPU"
    pub cpu: CpuSpec,
    pub memory_bytes_min: u64,           // installed physical memory, minimum
    pub storage: StorageSpec,
    pub gpu: GpuSpec,
    pub display: DisplaySpec,
    pub os: &'static str,
    pub browser: Option<BrowserSpec>,    // Some for HW-C-* only
}

pub struct CpuSpec {
    pub arch: CpuArch,                   // X86_64 for all version-1 classes
    pub physical_cores: u32,             // exact row: the probe's physical core count equals this value (section 8)
    pub sustained_ghz_min: f64,          // all-core sustained clock under load (see section 4)
}

pub enum CpuArch { X86_64 }

pub struct StorageSpec {
    pub kind: StorageKind,               // Nvme only in version 1
    pub sequential_read_bytes_per_s_min: u64,
}

pub enum StorageKind { Nvme }

pub struct GpuSpec {
    pub kind: GpuKind,
    pub memory_bytes_min: u64,           // dedicated VRAM for Discrete; addressable shared memory for Integrated
    pub native_backends: &'static [NativeBackend],
    pub feature_floor: GpuFeatureFloor,
}

pub enum GpuKind { Discrete, Integrated }

pub enum NativeBackend { Vulkan, Dx12 }

pub enum GpuFeatureFloor {
    Native,        // Vulkan 1.3 or DirectX 12 feature level 12_0 or later
    WebGpu,        // WebGPU adapter with the required limits of browser-host section 3.5
}

pub struct DisplaySpec {
    pub width_px: u32,                   // logical width of the measured window
    pub height_px: u32,
    pub refresh_hz: u32,
    pub scale_factor: f64,               // 1.0 in every class
}

pub struct BrowserSpec {
    pub engine: BrowserEngine,
    pub webgpu_enabled: bool,
}

pub enum BrowserEngine { ChromiumStable }
```

## 3. The classes

| Field | `HW-A` | `HW-B` | `HW-C-GPU` |
|---|---|---|---|
| CPU | x86-64, 8 physical cores (16 threads) | x86-64, 6 physical cores (12 threads) | `HW-B` |
| Sustained clock, all cores | ≥ 4.0 GHz | ≥ 3.0 GHz | `HW-B` |
| Installed memory | ≥ 32 GiB | ≥ 16 GiB | ≥ 16 GiB |
| Storage | NVMe, ≥ 2 GB/s sequential read | NVMe, ≥ 1 GB/s sequential read | `HW-B` |
| GPU kind | Discrete | Integrated | Integrated |
| GPU memory | ≥ 8 GiB dedicated | ≥ 2 GiB addressable shared | `HW-B` |
| Native backend | Vulkan 1.3 or DX12 FL 12_0 | Vulkan 1.3 or DX12 FL 12_0 | n/a |
| Feature floor | Native | Native | WebGPU, the required limits of browser-host section 3.5 |
| Display | 1920 × 1080, 60 Hz, scale 1.0 | 1920 × 1080, 60 Hz, scale 1.0 | same |
| OS | Windows 10 build 19045 or later, or Windows 11, both x64; Linux x86-64 with Vulkan | Windows 11 x64 | Windows 11 x64 |
| Browser | n/a | n/a | Chromium stable, WebGPU on |
| Power | AC, high-performance plan | AC, balanced plan | AC, balanced plan |

The class values are normative. Every row has one of three types, and the probe comparator of AC-PERF-001.1 applies the type of each row:

- **Equality** rows must match exactly: CPU architecture, physical core count (SMT threads are not a separate row), GPU kind, native backend family, feature floor, display width, height, refresh and scale factor, browser engine and WebGPU flag, and the power plan. A machine with more or fewer physical cores is not an instance, even when it is faster.
- **Minimum** rows are satisfied by an equal or larger value: sustained clock (`sustained_ghz_min`), installed memory (`memory_bytes_min`), storage sequential read (`sequential_read_bytes_per_s_min`) and GPU memory (`GpuSpec.memory_bytes_min`). A faster or larger machine that satisfies every other row is an instance; a value below the row is not.
- **Set** rows are satisfied by any listed value: the OS row, and the native backend row (Vulkan 1.3 or DirectX 12 feature level 12_0).

A machine is an instance of a class only when it satisfies every row under its type (ADR-1077). A run on a non-matching machine is recorded with `class = "unmatched"` and is never
compared to a budget.

The reference classes are concrete hardware that the verification environment must own; the
specification does not require any particular vendor, only the rows above.

## 3a. Reference runner inventory

The stack gate runs the timed tiers and the performance harness on one physical machine, the reference runner of
`platforms/tool-pins.md` §2 (ADR-1059). That machine is recorded here so that every run can show which class it realizes.

### type:RunnerInventoryEntry

- **Owner:** PERF

```rust
pub struct RunnerInventoryEntry {
    pub runner: &'static str,                 // "RUN-REF-1": the single reference runner of platforms/tool-pins.md §2
    pub os: &'static str,                     // "Windows 10 build 19045 or later, x86-64" (tool-pins §2)
    pub named_rows: &'static [&'static str],  // rows of section 3 that the probe compares for the class
    pub class: Option<&'static str>,          // Some("HW-A") only when probe_record matches every named row
    pub probe_record: Option<&'static str>,   // identifier of the stored probe of RUN-REF-1; None until captured
}
```

- **RUN-REF-1 rows.** `named_rows` is the full `HW-A` column of section 3: the CPU row (x86-64, 8 physical cores, sustained
  clock at least 4.0 GHz), the installed memory row (at least 32 GiB), the storage row (NVMe, at least 2 GB/s sequential
  read), the GPU rows (Discrete, at least 8 GiB dedicated memory, Vulkan 1.3 or DX12 feature level 12_0), the display row
  (1920 × 1080, 60 Hz, scale 1.0), and the OS row of section 3. Each named row is compared under its type (section 3).
- **Class realization.** RUN-REF-1 realizes `HW-A` only when a probe record of RUN-REF-1 is stored and satisfies every named
  row under its type (AC-PERF-001.1, AC-PERF-001.2). Until `probe_record` is `Some`, `class` is `None`, and every run of RUN-REF-1 is
  recorded `unmatched` and compared with no budget (section 7).
- **Capture.** The probe is taken once on the runner when it is set up and is repeated in the run header of each stack.
  The physical values of the machine are the values of that probe record, not a statement of this specification.

## 4. Requirements

### REQ-PERF-001 — Reference classes are fixed and every measurement names its class
- **Statement:** Each performance measurement names exactly one `HardwareClass` code from section 3, and a measurement whose probe does not match the class record is not compared with any budget.
- **Priority:** must

#### AC-PERF-001.1 — Probe rejects a mismatched machine
- **Criterion:** For 12 synthetic probe records, each failing exactly one row of `HW-A` under its type, and each otherwise equal to `HW-A`: CPU architecture (equality, another architecture), physical cores (equality, 6 or 16), sustained clock (minimum, 3.9 GHz), installed memory (minimum, 16 GiB), storage kind (equality, not NVMe), GPU kind (equality, Integrated), GPU memory (minimum, 4 GiB), native backend (set, neither Vulkan 1.3 nor DX12 feature level 12_0), OS (set, outside the `HW-A` OS row), display width and height (equality, 2560 × 1440), refresh (equality, 144 Hz), and scale factor (equality, 1.25), the harness marks the run `unmatched` and emits no budget verdict. 12 of 12 cases.
- **Verification:** unit (TEST-PERF-002)
- **Class:** exact

```formal
statement := all(P, perf.probe_mismatch_case,
        holds(array.len(perf.failing_rows(P)) == 1
              and class(perf.harness_run(P)) == "unmatched"
              and perf.budget_verdicts(perf.harness_run(P)) == [])).
evidence := exhaustive.
```

#### AC-PERF-001.2 — Matching probe is accepted
- **Criterion:** A probe record equal to the `HW-A` row is accepted, and so is a record that exceeds each minimum row of `HW-A` (sustained clock 5.0 GHz and installed memory 64 GiB, with every other field equal), so 2 of 2 accepted records are matched. The four class records of section 3 each have every field set (no `Option` absent for its class), 4 of 4 records complete.
- **Verification:** unit (TEST-PERF-002)
- **Class:** exact

```formal
statement := all(P, perf.accepted_probe_case, holds(perf.probe_accepted(P)))
    & all(K, hardware_class, holds(perf.record_complete(K))).
evidence := [exhaustive, exhaustive].
```

### REQ-PERF-002 — The machine is quiet before a measured run
- **Statement:** A measured run starts only when the host shows no competing load, and the run is void if the load changes during the run.
- **Priority:** must

#### AC-PERF-002.1 — Idle gate before start
- **Criterion:** Before each run the harness samples the summed CPU utilisation, in percentage points of one logical core, of every process outside the benchmark process tree (the harness and its children) over 5 s. Total capacity is the logical core count times 100 percentage points. A run starts only if the mean is at most 10 % of total capacity, which is 160 percentage points on `HW-A` (16 logical cores). A run above that threshold is not started. Zero runs start above the threshold in the verification log.
- **Verification:** integration (TEST-PERF-003)
- **Class:** exact

```test
kind := integration.
given := [host("HW-A"), logical_cores(16), sample_window_s(5), idle_gate_threshold(160.0)].
do := [start_each_run()].
expect := [runs_started_above_threshold == 0, sampled_mean_points =< 160.0].
```

#### AC-PERF-002.2 — Load during a run voids it
- **Criterion:** Sampling the same utilisation once per second during the run, a run is voided when any one-second sample exceeds 25 % of total capacity, which is 400 percentage points on `HW-A`. The injected load is a fixed set of ten recorded load traces (TEST-PERF-003), each containing at least one one-second sample above 400 percentage points. Each trace is replayed as the load of one test run, and the sampler voids all 10 of 10 runs.
- **Verification:** integration (TEST-PERF-003)
- **Class:** exact

```test
kind := integration.
given := [host("HW-A"), total_capacity_points(1600), void_threshold_points(400), load_traces(10)].
do := [array.tabulate(10, I => replay_trace(I))].
expect := [traces_with_sample_above_400 == 10, runs_voided == 10].
```

## 5. Single-thread and timing sources

- The single-thread reference `REF-ST` is pinned to one core of `HW-A` with affinity set by the harness; other cores are idle.
- Native time comes from the monotonic clock of the standard library in the tool crate. Its resolution is recorded in the run header.
- Browser time comes from `performance.now()`. Browsers coarsen its resolution to 100 µs without cross-origin isolation and 5 µs with it (MDN, *Performance.now*, cited in References). Version 1 does not require cross-origin isolation (ADR-0005), so the browser resolution assumed by every browser budget is 100 µs. Browser latency budgets are therefore never below 0.1 ms of resolution error.
- The clock is read only in the tool crate that hosts the harness (`measurement.md` §7). No core crate reads a clock (contracts §8).

## 6. Invariants

### INV-PERF-001 — Class identity is part of every result
- **Statement:** Every recorded measurement carries the class code, the probe record and the build identifier, and no two records with different class codes are merged into one statistic.
- **Verification:** unit (TEST-PERF-002)

```formal
statement := all(R, run_record,
        holds(str.byte_len(class(R)) >= 1 and str.byte_len(probe(R)) >= 1 and str.byte_len(build(R)) >= 1))
    & all(S, perf.statistic,
        holds(array.all(perf.records_of(S), R => class(R) == class(array.get(perf.records_of(S), 0))))).
evidence := [universal, universal].
```

## 7. Error behaviour

A probe mismatch is not an error of the application. It produces a run record with `class = "unmatched"` and the probe fields that differ. The harness exits with status 0 for an unmatched run and writes no budget verdict; the gate of `measurement.md` §8 treats an unmatched run as a missing measurement and fails the stack only if the class was required for that stack.

## 8. Edge cases

- A machine with more or fewer physical cores than the class row does not match the probe, even when it has more cores. `physical_cores` is an equality, so a 16-core machine is `unmatched` for `HW-A`.
- A discrete GPU on a laptop is `HW-A` only if it satisfies every `HW-A` row; a laptop with a discrete GPU and 16 GiB memory is `HW-B`-unmatched and is informational.
- A browser without WebGPU is not supported (ADR-1640) and has no performance class: it is shown the unsupported page, which is not measured.

## 9. Platform notes

- wgpu backends and limits differ by backend; the class records only the native backend family and the feature floor. The limits actually reported by the adapter are logged in the run header and checked against the defaults of `rendering/gpu-capabilities.md`.
- The browser classes use the same physical machine as `HW-B`, so the browser budgets are compared with the native `HW-B` budgets of the same workload to show the browser overhead.

## 10. Security considerations

The probe reads hardware identifiers and driver strings. They are stored in the local run record only and are never sent by the harness. The run record contains no user path or account name (SEC: no ambient authority in the harness outside the tool crate).

## 11. Interaction behaviour

Not applicable: the hardware classes define a measurement environment, not a user-facing behaviour. The application shows no class information to users.

## 12. Testing requirements

- TEST-PERF-002 (unit): probe equality, the twelve mismatch cases of AC-PERF-001.1 and the four complete records.
- TEST-PERF-003 (integration): idle gate and load-void behaviour of AC-PERF-002.1 and AC-PERF-002.2.

## 13. Acceptance criteria

The acceptance criteria are AC-PERF-001.1, AC-PERF-001.2, AC-PERF-002.1 and AC-PERF-002.2.

## References

- MDN, *Performance: now() method* (resolution 5 µs isolated, 100 µs non-isolated): https://developer.mozilla.org/en-US/docs/Web/API/Performance/now
- wgpu `Limits` (wgpu 30.0.2 documentation; the limits a backend reports): https://docs.rs/wgpu/latest/wgpu/struct.Limits.html
