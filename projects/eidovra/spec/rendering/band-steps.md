# Band steps of the CanonicalRender job

`render_canonical` (`pipeline.md`) runs as the ARCH job `JobKind::CanonicalRender` (`architecture/effects-jobs.md` section 3.3). This file fixes the
steps of that job, what each band step computes, and which value of the job state carries the output rows of a band to the job adapter. It does
not change any stage: the stages S0 to S12 and their outputs are those of `pipeline.md` section 1, and `rasterization.md` section 7 fixes the band size.

## 1. Steps of the job

The job has `1 + NB + 1` steps for `NB = ceil(H / 64)` bands (`H` the view height), executed in this order by the adapter's `step` function:

| Step | Name | Computes | Reads | Writes into `CanonicalRenderState` |
|---|---|---|---|---|
| 0 | Prepare | S0, S1, S2, S3 and S6 (the whole-frame stages: gather, pose, projection, quantization, shadow map) | request and inputs | `prepared` |
| `1 + k`, `k = 0..NB` | Band `k` | S4, S5, S7, S8, S9, S10 and the tier-4 overlay (`composition.md` section 2.4) for the rows of band `k`, with the apron of section 2 | `prepared`, `RenderInputs.previous` | `bands[k]` |
| `NB + 1` | Assemble | S11 and S12 over the concatenated bands; returns `Step::Done` | `bands` | none (the final `JobOutput`) |

**Stage entries.** Per render, S0, S1, S2, S3 and S6 are entered once (step 0), S4, S5, S7, S8, S9 and S10 once per band step (`NB` entries
each, S8 once per band on its window of section 2), and S11 and S12 once (the assemble step). The stage-entry counter of AC-REN-010.1 counts these entries.

A band step is the unit of progress and cancellation (`Progress { done: k + 1, total: NB + 2 }`). The band steps of one job read only `prepared` and the
inputs and write only their own `bands[k]`, so the adapter may run them on several workers in any order (`performance/parallelism.md`); the result is
stored by band index, so the order of completion never changes a byte (INV-REN-010).

### type:CanonicalRenderState

- **Owner:** REN

```rust
/// The canonical bytes of `JobState` for `JobKind::CanonicalRender` (ARCH P3). Holds values only; no handle.
pub struct CanonicalRenderState {
    pub request: RenderRequest,
    pub inputs: Arc<RenderInputs>,
    pub prepared: Option<Arc<PreparedRender>>,   // None before step 0; S0 to S3 and S6 outputs: GatheredScene, RasterScene, Option<ShadowMap>
    pub bands: Vec<Option<BandOutput>>,          // length NB; entry k is Some after band step 1 + k, None before
}

/// The values of step 0 that every band step reads.
pub struct PreparedRender {
    pub gathered: GatheredScene,                 // pipeline.md section 3, with `shading`
    pub raster: RasterScene,                     // rasterization.md section 1.4
    pub shadow: Option<ShadowMap>,               // lighting-shadows.md section 2
}
```

## 2. What a band step delivers

Band `k` covers the rows `[y0, y1)` with `y0 = 64 k` and `y1 = min(64 (k + 1), H)`. The step computes S4, S5 and S7 for the rows
`[max(0, y0 - 1), min(H, y1 + 1))`, the band and one **apron** row on each side that exists. The apron is needed only because the outline pass of ART has a
4-connected neighbourhood (`art-direction/pixel-rules.md`, "Outline pass"): S8 is called on that window of `width` by `(rows + apron)` samples, so
every pixel of the band has all its neighbours in the window, and a pixel on the first or last row of the view has the same missing neighbour as in the
whole frame. S9, S10 and the tier-4 overlay then run on the rows `[y0, y1)` only. The apron rows are discarded and never leave the step.

### type:BandOutput

- **Owner:** REN

```rust
/// The output rows of one band step, carried in `CanonicalRenderState.bands[k]` and so in the job state bytes visible to the adapter.
/// Every buffer holds exactly `rows` rows of `width` pixels, row-major, and is the slice of the whole-frame buffer of the same name.
pub struct BandOutput {
    pub band: u32,                              // k
    pub first_row: u32,                         // y0
    pub rows: u32,                              // y1 - y0, 1..=64
    pub colour: Arc<[u8]>,                      // rows * width * bytes per pixel (1 for Indexed, 4 for Rgba), after S10 and the tier-4 overlay
    pub shading: ShadingBuffer,                 // height == rows; the band, index, flags and fragments rows after S8
    pub depth: Option<Arc<[u32]>>,              // present when ChannelSet::DEPTH is requested; the other channels follow the same rule
    pub part: Option<Arc<[u16]>>,
    pub material: Option<Arc<[u16]>>,
    pub normal: Option<Arc<[[i16; 2]]>>,
    pub uv: Option<Arc<[[u16; 2]]>>,
    pub coverage: Option<RasterMask>,           // width * rows bits
    pub anchor: Option<Arc<[SurfaceAnchor]>>,   // ANCHOR channel rows (pipeline.md section 6)
    pub anchors: Arc<[(u32, SurfaceAnchor, u8)]>, // (row-major pixel index within the frame, anchor, band) of each covered opaque pixel, for S11
    pub fragment_counts: Arc<[u8]>,             // visible fragments kept per pixel of the band (output-outlines-transparency.md section 4.2)
    pub fragment_entries: Arc<[Fragment]>,      // the band's shaded entries, nearest-first per pixel; concatenated in band order they are `FragmentLists.entries`
}
```

The Assemble step (step `NB + 1`) concatenates the `colour`, the `shading` rows and every present channel of `bands[0]` to `bands[NB - 1]` in band order,
builds the `band_map` of S11 from `anchors` with the smallest-pixel-index rule of `output-outlines-transparency.md` section 5.2, sums
`fragment_counts` against `MAX_FRAGMENT_ENTRIES` (a total above it is `err:render.limit_exceeded`, `limit = "fragments"`, raised here before S12 constructs
the output), and S12 returns the `RenderOutput` as `JobOutput.bytes`. No band holds a value that another band's step produced.

## 3. Requirement

### REQ-REN-026 — Band steps equal the whole frame

- **Statement:** Each band step of the `CanonicalRender` job SHALL deliver the output rows of its band in `CanonicalRenderState.bands[k]` as a `BandOutput`,
  and the concatenation of those rows in band order SHALL equal the whole-frame output, byte for byte, for every worker count.
- **Priority:** must

#### AC-REN-026.1 — Concatenated band outputs equal the whole-frame output

- **Criterion:** For `ref-scene-basic`, `ref-scene-thin-silhouette` and `ref-scene-temporal` at views of height 63, 64, 65 and 200 (so the last band is
  shorter, equal to and longer than one band), and for 50 random views of the reference scenes, run with 1, 2, 3 and 8 workers: after band step `1 + k`,
  `bands[k]` is `Some` with `rows = min(64, H - 64 k)`; the concatenation of the `colour`, `shading` rows and every requested channel over `k` in band
  order equals the corresponding buffer of the `RenderOutput` of the job run with one band of height `H` (and of `render_canonical`), with zero
  differing bytes, and the final `JobOutput.bytes` is identical for the four worker counts.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, band_test_case, all(W, worker_count,
        (all(K, u64, holds(K < ren.band_count(height(C)))
            => holds(ren.band_rows(scene(C), height(C), W, K) == Some(int.min(64, height(C) - 64 * K)))))
        & (all(Ch, render_channel,
            holds(ren.band_concat(scene(C), height(C), W, Ch) == ren.whole_buffer(scene(C), height(C), Ch)
                  and ren.band_concat(scene(C), height(C), W, Ch) == ren.canonical_buffer(scene(C), height(C), Ch))))
        & holds(ren.job_output_bytes(scene(C), height(C), W) == ren.job_output_bytes(scene(C), height(C), 1))))
    & all(V, band_view, all(W, worker_count,
        (all(K, u64, holds(K < ren.band_count(height(V)))
            => holds(ren.band_rows(scene(V), height(V), W, K) == Some(int.min(64, height(V) - 64 * K)))))
        & (all(Ch, render_channel,
            holds(ren.band_concat(scene(V), height(V), W, Ch) == ren.whole_buffer(scene(V), height(V), Ch)
                  and ren.band_concat(scene(V), height(V), W, Ch) == ren.canonical_buffer(scene(V), height(V), Ch))))
        & holds(ren.job_output_bytes(scene(V), height(V), W) == ren.job_output_bytes(scene(V), height(V), 1)))).
evidence := [exhaustive, sampled(gen.BandView, 50)].
```

## 4. References

- `pipeline.md` sections 1, 3 and 6; `rasterization.md` section 7; `output-outlines-transparency.md` sections 3 to 5;
  `architecture/effects-jobs.md` section 3.3 (Step protocol, P1 to P3); `performance/techniques-structural.md` AC-PERF-042.1; ADR-1084.
