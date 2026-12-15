# Verification tool pins and reference runner

Owner: PLAT. Index: [index.md](index.md). Moved from [technology-baseline.md](technology-baseline.md) §2.2a and §2.4 to keep that file within its size budget. Pins are exact; the pin rule of technology-baseline §1 applies. Every row is read on 2026-12-07 unless it says otherwise.

## 1. Verification tools

### 1.1 Verification tool pins

These pins serve the test kinds of `verification/test-kinds-tooling.md` §2 (VER states the required properties; PLAT chooses the numbers). Crate pins are dependencies of the test and tool crates and are exact requirements. Tool binaries are installed with `cargo install --locked` at the exact version. Each row carries the facts read on 2026-12-07 from crates.io (`https://crates.io/api/v1/crates/<name>`) or the vendor release page.

| Tool | Pin | MSRV (`rust_version`) | Used by | Verified facts |
|---|---|---|---|---|
| `proptest` | `=1.12.0` | 1.88 | property and round-trip tests (`RngSeed::Fixed`, `proptest-regressions`) | Version, MSRV, created 2026-10-10; API **not verified** |
| `insta` | `=1.49.0` | 1.66 | snapshot tests (`cargo insta review`) | Version, MSRV, created 2026-10-03; API **not verified** |
| `libfuzzer-sys` | `=0.4.13` | none declared | fuzz targets, Linux and macOS only | Version, created 2026-06-04; API **not verified** |
| `cargo-fuzz` | `=0.13.2` | none declared | runs the fuzz targets | Version, created 2026-06-09; Linux and macOS only |
| `egui_kittest` | `=0.38.0` | 1.95 | UI tests without the `wgpu` feature (verification test-kinds §2) | Version and MSRV; it tracks `egui =0.38.0`; API **not verified** |
| `wasm-bindgen-test` | `=0.3.80` | 1.81 | browser tests; its `wasm-bindgen` dependency must resolve to `=0.2.130` (TEST-PLAT-001 checks it at pin time, a mismatch is a pin change by ADR) | Version, MSRV, created 2026-10-30 |
| `wasm-pack` | `=0.15.1` | none declared | `wasm-pack test --headless --chrome` and `--firefox` | Version, created 2026-10-30 |
| `chromedriver` | `=158.0.8127.107` | not applicable | browser driver for the W-CHROME stack class | Chrome for Testing last-known-good Stable version 158.0.8127.107 (read 2026-12-07); the driver is the same version as the browser build it drives |
| `geckodriver` | `=0.37.1` | not applicable | browser driver for Firefox classes (release gate) | GitHub release `v0.37.1`, published 2026-07-20; assets `geckodriver-v0.37.1-win64.zip` and `geckodriver-v0.37.1-linux64.tar.gz` |
| `jsonschema` | `=0.65.0` | 1.85 | schema validation (Draft 2020-12, formats off by default) | Version, MSRV, created 2026-12-07; API **not verified** |
| `cargo-vet` | `=0.10.3` | 1.85 | `cargo vet --locked` audit of the lock file, exemptions committed | Version, MSRV, created 2026-10-22 |
| `cargo-deny` | `=0.22.3` | 1.95.0 | static tier and SEC: crate allow-list, duplicates, licences (`build-packaging.md` §7) | Version, MSRV, created 2026-12-03 |
| `cargo-llvm-cov` | `=0.9.4` | 1.87 | branch coverage; `--branch` needs the nightly toolchain below and `llvm-tools` | Version, MSRV, created 2026-12-06 |
| `cargo-mutants` | `=27.1.0` | 1.88 | mutation testing (`--in-diff`, `--shard`, `--test-tool`) | Version, MSRV, created 2026-06-02; API **not verified** |
| `naga` (through `wgpu`, no direct pin) | no pin of its own: the naga that `wgpu` `=30.0.2` resolves, reached as `wgpu::naga` | the MSRV of `wgpu` `=30.0.2` (1.87.0, technology-baseline §2.2 and §3.1; ADR-1642) | `TEST-PLAT-081` (WGSL capability declarations of the built-in modules, and WGSL validation of the WebGPU build). The allow-list permits `naga` only in `eidovra-gpu` and through `wgpu` (crate-graph §4, ADR-0143 point 4) | wgpu re-exports its naga as `wgpu::naga` (`pub use ::wgc::naga;`, read in the local wgpu 30.0.2 source on 2026-12-08). Lock check: `Cargo.lock` holds one naga version (AC-PLAT-001.1) |
| `libjpeg-turbo` (C library, reference only) | `3.2.1` | — | reference JPEG encoder and decoder for AC-ASE-641.2 (`editor/pixel-editor/formats/other-formats.md` §4.1); conformance tests only, never linked into any shipped binary or the core | GitHub release tag `3.2.1`, marked Latest, notes "Significant changes relative to 3.2.0"; release date 27 October as shown on the page (the year 2026 is taken from the work list and **not verified** on the page) |

**JPEG codec (product).** No third-party JPEG crate is pinned. The product JPEG encoder and decoder are implemented by `eidovra-pixel-editor` from ITU-T T.81 and JFIF 1.02 (other-formats §4.1), so no JPEG code enters the core from a dependency. `libjpeg-turbo` 3.2.1 above is the reference encoding against which PSNR is measured. A change to the reference version is a change of this row only.

**Nightly toolchain (ADR-1100).** The branch coverage and fuzzing tiers need a nightly toolchain. The pin is `nightly-2026-12-07`: the nightly distribution manifest of that date exists (`https://static.rust-lang.org/dist/2026-12-07/channel-rust-nightly.toml`, read 2026-12-07) and names `1.102.0-nightly (d25cb0721 2026-12-06)`. Its use is limited to the tiers that name it. The stable pin of §2.1 stays the build toolchain. A change of the nightly date is a change of `rust-toolchain.toml` in the verification tiers and of this row together (§1 rule 3).


## 2. Reference runner

The **reference runner** is the single machine on which the stack gate runs the verification tiers that need timing (tiers-ci.md §2), the performance harness and the round's GPU and timing measurements (ADR-1059; performance/measurement.md REQ-PERF-064). Its platform facts, which PLAT owns, are:

| Fact | Value |
|---|---|
| Role | the stack runner of conformance §4 for the N-WIN and N-LIN host classes, and for the W-CHROME class through headless Chromium on the Linux side of the same runner |
| Operating system | Windows 10 22H2 (build 19045) or later, x86-64, with the Linux x86-64 environment (glibc 2.31 or later) that the Linux gate needs |
| Native GPU backends | DX12 and Vulkan (ADR-0906 order); the adapter kind and name are recorded in every run |
| Browser | Chromium at the pinned Chrome stable (`chromedriver` pin of §2.2a) for W-CHROME; WebGPU is the only browser GPU API (ADR-1640); the browser class of performance/hardware.md §1 is `HW-C-GPU` |
| Toolchain | `1.100.1` stable (§2.1) and `nightly-2026-12-07` for the tiers that name it (§2.2a) |

The CPU model, memory, GPU model and core count of the machine are the normative rows of the reference classes of performance/hardware.md (§2 and §3), not a choice of PLAT: PERF states that a budget is verified only on its class and that a non-matching machine is recorded as `unmatched`. A run on the reference runner records its class so that the match is checked, not assumed. The inventory that maps the physical runner to class `HW-A` is performance/hardware.md §3a, the entry `RUN-REF-1` (type:RunnerInventoryEntry). The runner realizes class `HW-A` only when its stored probe record equals every `HW-A` row (performance/hardware.md §3a, AC-PERF-001.1 and AC-PERF-001.2); until that record is stored the entry's `class` is `None`. Its operating system row is the `HW-A` OS row of ADR-1071 (Windows 10 build 19045).

