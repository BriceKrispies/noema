# Build route through Noema

The implementation dependency graph and work packages (written in the integration round) start from
ADR-0015. This note fixes their first layer so later documents can reference it.

| Order | Work | Noema task | Unblocks |
|---|---|---|---|
| 1 | Native authoring interface: definitions as typed objects via the API, transactions, links to REQ/AC ids, printed views that round-trip | WG-6584 | everything authored |
| 1 | Target contract, then the Rust emitter | WG-6288, WG-6291 | every emitted crate |
| 2 | Vertical slice: palette model (RAS) and one sprite command (PXL), authored from this spec on slice-local definitions, emitted by the step 1 emitter, built native and wasm32, agreeing with the reference machine. It needs no Eidovra package, so it completes before gate G1 (dependency-graph section 10.1) | WG-6579 | WP-02, WP-03 (through WP-02), WP-07, WP-20, WP-48, which adopt or rerun its definitions |
| 3 | Trusted runtime interface for egui, eframe, wgpu; typed UI view model | WG-6581, WG-6583 | frontend, GPU renderer, platform adapters |
| 4 | WGSL target (native backends take the same WGSL through wgpu, ADR-1115; no SPIR-V printer is built); elementary float functions | WG-6580, WG-6582 | GPU path on every host, synthesis and physics maths |

The canonical pixel pipeline is decided: ADR-0016 (accepted) makes it integer arithmetic shared by the CPU and GPU
renderers, so the exact GPU paths agree with the CPU bit for bit and every other GPU path is a labelled preview (rulings-r1 R5.1; contracts.md §13, ADR-1561).

## Noema tasks and the work packages that depend on them

The implementation dependency graph ([dependency-graph.md](dependency-graph.md)) and the work packages
([work-packages.md](work-packages.md), [work-packages-2.md](work-packages-2.md),
[work-packages-3.md](work-packages-3.md)) name each Noema task in the `Depends on` field of the packages that
need it.

| Noema task | Packages (`Depends on`) |
|---|---|
| WG-6584 native authoring | WP-01, WP-05, WP-11, WP-12, WP-13 |
| WG-6288 target contract | WP-01 |
| WG-6291 Rust emitter | WP-02, WP-04, WP-05, WP-06, WP-09, WP-50 |
| WG-6579 vertical slice | WP-02, WP-03 (through WP-02), WP-07, WP-20 and WP-48. The slice completes before G1 and waits for no package; WP-07 and WP-20 adopt its definitions and rerun its agreement check on their full crates in G2, and WP-48 runs the whole-core agreement in G9 |
| WG-6580 WGSL target | WP-10 (WGSL only; ADR-1115 removes the SPIR-V-first step of ADR-0015) |
| WG-6581 trusted runtime interface | WP-03, WP-10, WP-29, WP-36, WP-39 |
| WG-6582 elementary float functions | WP-06, WP-11, WP-15, WP-16 |
| WG-6583 typed UI view model | WP-10, WP-29, WP-31 |
