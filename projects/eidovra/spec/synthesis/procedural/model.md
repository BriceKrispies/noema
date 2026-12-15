# Procedural graphs: the one node-graph model, determinism environment, exposed parameters and loops

Owner: SYN. Identifiers REQ-SYN-1400..1419, INV-SYN-1400.., TEST-SYN-1400... Decisions: ADR-1400, ADR-1401, ADR-1402.
Companion files: `catalog-image.md` (image, texture, material, colour and shape operations), `catalog-simulation.md` (particles, fluids, terrain, vegetation, effect presets), `custom-nodes.md` (groups, custom nodes, shader nodes), `bake.md` (baking and corrections), `commands.md` (commands and queries).
Frontend: `frontend/workspaces/procedural-synthesis-images.md`, `frontend/panels/gen-graph-editor.md`, `frontend/panels/gen-graph-inspector.md`.

## 1. Purpose and the single model

Image processing, procedural textures, materials, noise, particles, fluids, terrain, vegetation and effects are authored in **one** graph model: the Eidos graph (`GenGraph`, `language/graph-model.md`). There is no second graph type, no second evaluator and no second cache. A "procedural asset" is a `Generator` (`instances-and-versioning.md` section 2) whose outputs include rasters. This file adds to Eidos only what image-domain work lacks: a loop declaration, an explicit evaluation environment, probes, and the value kinds below. Everything else (parameters, seeds, instances, variation sets, libraries, versions, migrations, fuel, memoisation) is the existing definition and is referenced, not restated (ADR-1400).

| Capability of the brief | Existing definition reused | Added here |
|---|---|---|
| Image-processing graphs, textures, materials, noise, maths and logic, colour and palette operations, shapes, sampling and transforms | `Raster(Rgba)` and `Raster(Grayscale)` of `language/types.md` section 3, `noise_gradient`, `pattern_*`, `rasterize` | operation families of `catalog-image.md` |
| Particles, fluids, terrain, vegetation, fire, smoke, explosions, sparks, weather, water, magic | libraries and mounts (`libraries-and-mounts.md`), Eidos grammars (GRM), PHY determinism rules | `catalog-simulation.md`, `physics/vfx-simulation.md` |
| Parameterised assets, exposed parameters | `ParamSpec`, `GeneratorInstance.params` | `ParamUi` presentation record (section 5) |
| Seeded variation | `variation.md`, seed streams `semantics/seeds-and-keys.md` | image-domain stream rules (section 4) |
| Custom nodes, groups, shader nodes | scopes (`graph-model.md` section 5) | `custom-nodes.md` |
| Procedural animation, seamless loops, parameter animation | ANI drivers and curves (`animation/drivers.md`, `animation/curves.md`) | `LoopSpec` (section 6), parameter targets (request to ANI) |
| Live preview, debugging | jobs, `qry:generator.parts` | probes (section 7) |
| Baking | `cmd:bake.instance` (geometry parts), `cmd:render.canonical` | raster baking with correction survival (`bake.md`) |

## 2. Value kinds added to the type system

`GenType` is a closed set (`language/types.md` section 3). This subsystem adds three variants and no other (ADR-1400). Each is a GEO or RAS value wrapped for Eidos, as `Raster` is.

```rust
/// Added variants of GenType (language/types.md section 3 gains these three; the checker rules of section 8 of that file apply unchanged).
pub enum GenTypeAdded {
    /// A bundle of named raster channels of equal size: colour, normal, height, emission, roughness, metallic, occlusion, custom. Defined in rendering/material-lighting.md section 2 (ChannelSet).
    Material,
    /// An f64 scalar grid, row-major, size w x h, 1 <= w,h and w*h <= limit.max_raster_pixels. Used for heights, masks, densities, velocity components.
    Field,
    /// A set of particles after a stateless or stateful emission (physics/vfx-simulation.md section 2).
    Particles,
}
```

| Rule | Statement |
|---|---|
| T1 | `Field` has no colour mode and no alpha. Conversion to `Raster` is explicit (`field_to_gray`, `field_to_ramp` of `catalog-image.md`). No implicit conversion exists (types principle 5). |
| T2 | Every `Raster`, `Field` and `Material` value carries its size. Two operands of a pixelwise operation must have equal size, otherwise `err:generator.size_mismatch`. There is no implicit resampling. |
| T3 | Size is never taken from a viewport or a display zoom. It is a graph value (an `Int` pair) and therefore part of node keys. |
| T4 | A size is at most `limit.max_raster_pixels` pixels (`limits-and-fuel.md` section 2) and at most 4096 per side. |
| T5 | `Particles` is a list-like value capped at `limit.max_particles` (default 65 536, `physics/vfx-simulation.md` section 7). |

## 3. The evaluation environment

"Identical evaluation environment" is a defined value, not a phrase.

```rust
pub struct EvalEnvironment {
    pub language_version: u32,               // eidos N (1)
    pub catalog_version: u32,                // catalog_version of nodes/*.md plus procedural/*.md
    pub numeric_contract: u32,               // contracts section 10 revision (f64, no FMA, libm)
    pub limits: ResourceLimits,              // the run's limits (limits-and-fuel.md section 2)
    pub art_hash: Option<ContentHash>,       // THE rule (one definition): Some(art direction hash) exactly when the demanded graph contains a rasterize node or a palette node, otherwise None; every other file refers here
    pub provider_revisions: OrdMap<SmolStr, u64>, // "rasterize", "shader_cpu", "vfx_sim": revision of each provider
    pub library_revisions: OrdMap<SmolStr, ContentHash>, // mounted native libraries and node definitions that the run demands
}
```

Outside the environment, and therefore never able to change a result: operating system, CPU model, thread count, GPU and driver, locale, wall clock, file system state, network. The `shader_gpu` path is not in the environment because it never produces canonical bytes (`custom-nodes.md` section 5).

**Determinism contract.** Two runs with equal `EvalEnvironment`, equal graph semantic hash, equal parameters, equal seed and equal `frame_time` produce byte-identical outputs and equal fuel totals. `qry:generator.environment` returns the value and its hash `env_hash`; `env_hash` enters the run key (`RunKey`, `instances-and-versioning.md` section 5).

### REQ-SYN-1400 — Evaluation environment is explicit and identity-determining

- **Statement:** A run's outputs are a pure function of its graph, parameters, seed, frame time and `EvalEnvironment`. Changing any field of the environment changes `env_hash` and makes stored results stale; changing nothing outside it never changes bytes.
- **Priority:** must

#### AC-SYN-1400.1 — Same environment, same bytes

- **Criterion:** For 2,000 generated procedural graphs with parameters, seeds and frame times, two runs with the same `EvalEnvironment` in two different processes produce equal output content hashes in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, syn.proc_case,
        holds(syn.output_hashes(syn.run(Case, 1)) == syn.output_hashes(syn.run(Case, 2)))).
evidence := sampled(gen.ProcCase, 2000).
```

#### AC-SYN-1400.2 — Environment field changes the hash

- **Criterion:** For each of the <!--n:fields:EvalEnvironment-->7 fields of `EvalEnvironment`, changing only that field changes `env_hash` and marks the instance `Stale`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Field, syn.environment_field,
        holds(syn.env_hash(syn.change_field(syn.fixture_env(), Field)) \== syn.env_hash(syn.fixture_env()))
        & holds(syn.instance_status(syn.after_env_change(Field)) == status.stale)).
evidence := exhaustive.
```

### REQ-SYN-1401 — Image-domain nodes obey the Eidos purity and fuel rules

- **Statement:** Every operation added by `catalog-image.md`, `catalog-simulation.md` and `custom-nodes.md` has a name, signature, default, fuel class and error list, is evaluated once per run, reads no state outside its arguments and the environment, and charges fuel before it allocates a raster, field or particle set.
- **Priority:** must

#### AC-SYN-1401.1 — Allocation is refused before it is made

- **Criterion:** (Operands of unequal size fail with `err:generator.size_mismatch` and two nodes sharing one stream string in a scope fail `check` with `err:generator.duplicate_stream`.) A node whose output would exceed `limit.max_raster_pixels` fails with `err:generator.limit_exceeded` naming `max_raster_pixels`, and the run's allocated bytes at the failure equal the bytes before the node in 100% of 500 generated cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, syn.oversize_case,
        holds(syn.run_error(Case) == Err("generator.limit_exceeded"))
        & holds(syn.allocated_bytes_at_failure(Case) == syn.allocated_bytes_before_node(Case))).
evidence := sampled(gen.OversizeCase, 500).
```

## 4. Seeds and streams in the image domain

- Every random draw is `draw_u64(Seed, k)` of `semantics/seeds-and-keys.md`. A node that needs randomness takes a `stream: Str` argument (as `noise_gradient` does). Two nodes with the same stream string in one scope are `err:generator.duplicate_stream` (refused by `check`, not at run time): the image-domain graph is a scope that declares the uniqueness policy of `architecture/seeds.md` section 0 rule 3.
- A per-pixel draw uses the key `(stream, x, y, frame_index_or_0)`: `hash3(Seed, x, y)` of `nodes/noise-pattern-material.md` section 1.1 with the frame index folded as `draw_u64(Seed(hash3(...)), frame)`. A pixel's value never depends on any other pixel's draw, so the result is independent of iteration order and of any tiling used for parallel evaluation.
- Parallel evaluation of an image node is permitted only when the node is declared *pointwise* or *tile-separable with a fixed halo* in its catalogue row. The canonical result equals the sequential row-major result (INV-SYN-1400).

### INV-SYN-1400 — Tiling and thread count never change a raster

- **Statement:** For every pointwise or tile-separable image operation, the output for any tile size in `{16, 64, 256}` and any thread count in `1..=16` equals the single-threaded row-major output; operands of unequal size are refused before evaluation with `err:generator.size_mismatch`, and a stream string used twice in one scope is refused by `check` with `err:generator.duplicate_stream`.
- **Verification:** property

```formal
statement := all(Case, syn.image_op_case,
        all(Tile, i64, holds(array.any([16, 64, 256], syn.same_value(Tile)))
            => holds(syn.eval_tiled(Case, Tile) == syn.eval_sequential(Case)))).
evidence := universal.
```

## 5. Exposed parameters

A graph exposes a parameter by declaring it as a `ParamSpec` (existing). `ParamUi` is presentation only; it never affects evaluation, the semantic hash or any key.

```rust
pub struct ParamUi {
    pub label: SmolStr,            // 1..=64 bytes
    pub group: Option<SmolStr>,    // panel section name, 1..=32 bytes
    pub widget: ParamWidget,       // Slider { step }, Field, Toggle, Choice, ColourIndex, SeedDice, Curve01
    pub order: u32,                // sort key within the group, ties by name
}
```

Parameters are stored in `Generator::layout`-style presentation storage next to the source (`instances-and-versioning.md` section 2.0); they follow the same persistence and undo as node positions. Commands: `cmd:generator.param_set_ui`. A parameter that is the target of an ANI track is animated (section 6).

### REQ-SYN-1402 — Presentation metadata does not change results

- **Statement:** `ParamUi` is excluded from the semantic hash and from every node key; `cmd:generator.param_set_ui` leaves every instance status unchanged.
- **Priority:** must

#### AC-SYN-1402.1 — Status unchanged

- **Criterion:** For 1,000 generated generators and UI edits, the semantic hash and every instance status before and after `cmd:generator.param_set_ui` are equal in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, syn.param_ui_case,
        holds(syn.semantic_hash(syn.after_param_ui(Case)) == syn.semantic_hash(Case))
        & holds(syn.statuses(syn.after_param_ui(Case)) == syn.statuses(Case))).
evidence := sampled(gen.ParamUiCase, 1000).
```

## 6. Time, procedural animation and seamless loops

A graph reads time through one ambient input, `frame_time: Time`, and `frame_index: Int` (both supplied by the run request, never by a clock). `frame_time = frame_index / fps` evaluated as the exact rational of ANI time (`animation/time.md`), then converted to f64 once.

```rust
pub struct LoopSpec {
    pub period_frames: u32,        // 1..=4096; the output at frame f equals the output at f + period_frames
    pub fps: Fraction,             // ANI time fraction
}
```

A generator output may declare `loop: Option<LoopSpec>`. Declaring a loop makes `check` run the **loop-safety analysis**: every path from `frame_time` or `frame_index` to the output must pass through a loop-safe operation. Loop-safe operations are the ones whose catalogue row says `Loop: safe`. They consume `phase = frame_index mod period_frames / period_frames` (exact integer remainder, then one division). The analysis is syntactic and conservative: a graph that uses time through an operation not marked safe is refused with `err:generator.loop_unsafe` naming the node.

| Loop-safe operation | Mechanism |
|---|---|
| `noise_loop(point, scale, period_cells, phase, ...)` | periodic gradient noise: lattice coordinates reduced modulo `period_cells` on the time axis, so noise at phase 1 equals noise at phase 0 exactly |
| `phase_wave(phase, kind, cycles)` | integer `cycles` per loop; sine, triangle, saw, square from `phase` |
| `scroll(raster, dx_per_loop, dy_per_loop, phase)` | integer pixel offsets per loop; wraps by modulo |
| `particles_stateless(...)` | emission with lifetime dividing the period (`physics/vfx-simulation.md` section 3) |
| Any pointwise operation of loop-safe inputs | closure |

Stateful simulations (`fluid_step`) are not loop-safe; they may declare a loop only through `loop_crossfade` (`catalog-simulation.md` section 5), which blends the last `k` frames into the first `k` and marks the output `approximate_loop` in its receipt. Approximation is reported, never silent.

### REQ-SYN-1403 — A declared loop is bit-exact or refused

- **Statement:** For an output declaring `LoopSpec`, `check` either proves every time path loop-safe, in which case frame `f` and frame `f + period_frames` are byte-identical for every `f`, or refuses with `err:generator.loop_unsafe`; a crossfaded simulation is accepted and its receipt carries `approximate_loop = true`.
- **Priority:** must

#### AC-SYN-1403.1 — Seamless

- **Criterion:** For 500 generated loop-safe graphs and periods in 1..=64, frame `f` and frame `f + period_frames` have equal content hashes for 100% of sampled `f` in `0..=3*period_frames`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, syn.loop_case,
        all(F, i64, holds(F >= 0 and F =< 3 * syn.period(Case))
            => holds(syn.frame_hash(Case, F) == syn.frame_hash(Case, F + syn.period(Case))))).
evidence := sampled(gen.LoopCase, 500).
```

#### AC-SYN-1403.2 — Unsafe path refused at check

- **Criterion:** A graph that feeds `frame_time` into `displace` without a loop-safe operation and declares a loop is refused by `qry:generator.check` with `err:generator.loop_unsafe` and the node path, and is never evaluated.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(syn.check_error(syn.fixture_unsafe_loop()) == Err("generator.loop_unsafe")).
evidence := concrete.
```

### REQ-SYN-1404 — Animation of graph parameters

- **Statement:** Any exposed numeric, colour-index or boolean parameter may be the target of an ANI track. The evaluator receives the track's value at `frame_time` as the parameter value of that frame; the instance's stored `params` are the value outside any animated run. A run of a frame range evaluates each frame independently for stateless graphs.
- **Priority:** must

#### AC-SYN-1404.1 — Value at frame

- **Criterion:** For a fixture instance whose parameter `size` has a linear track from 4.0 at frame 0 to 8.0 at frame 4, a run at frame 2 evaluates with `size == 6.0` and a run at frame 2 of the same graph with the track removed evaluates with the stored value.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(syn.param_at_frame(syn.fixture_animated_instance(), "size", 2) == 6.0).
evidence := concrete.
```

## 7. Probes, live preview and graph debugging

A **probe** is a request to retain one intermediate value of a node for inspection. Probes are session state of the editor (not document state, no undo), except that a *pinned* probe is stored in the generator's presentation layout (like node positions).

```rust
pub struct ProbeResult {
    pub node: GenNodePath,
    pub ty: GenType,
    pub size: Option<(u32, u32)>,
    pub content_hash: ContentHash,
    pub stats: ProbeStats,          // min, max, mean (f64), covered pixel count, distinct colours (capped 4096)
    pub fuel: u64,                  // fuel charged by this node alone
    pub cache_hit: bool,
    pub image: Option<ImageRef>,    // derived-store reference for rasters, fields and material channels (fields mapped by section below)
}
```

- Retaining a probe never changes any value, key, fuel total or cache decision (INV-SYN-1401). Probe retention is implemented by the evaluator's value store; it adds no node evaluation.
- A field is shown as grayscale after a fixed linear map of `[min, max]` to 0..=255 (round half to even); the map is shown with the image.
- `qry:generator.probe` evaluates the instance as a job if the node's value is not in the derived store, then returns the result. It does not run nodes that the probe does not demand.
- The live preview is the instance's evaluation with the current parameters. Parameter edits during a drag request a new job per committed value (not per pointer sample) and a running job whose inputs changed is cancelled (`cmd:job.cancel`); the preview shows the last completed result with a stale marker until the new result arrives. Preview jobs use the same evaluator as bakes, so the preview is never different from the baked bytes except through the `shader_gpu` path, which is marked (`custom-nodes.md` section 5).

### INV-SYN-1401 — Probes are observation only

- **Statement:** Evaluating with any set of probes equals evaluating with none: output hashes, fuel total and the set of node keys are equal.
- **Verification:** property

```formal
statement := all(Case, syn.probe_case,
        holds(syn.output_hashes(syn.run_with_probes(Case)) == syn.output_hashes(syn.run(Case, 1)))
        & holds(syn.fuel_total(syn.run_with_probes(Case)) == syn.fuel_total(syn.run(Case, 1)))).
evidence := universal.
```

### REQ-SYN-1405 — Intermediate outputs are inspectable

- **Statement:** For every node of a type that has an image form (`Raster`, `Field`, `Material` channel, `Particles` rendered as dots), `qry:generator.probe` returns its value hash, size, statistics and fuel; for a node that is not demanded by any output the query returns `err:generator.node_not_demanded`.
- **Priority:** must

#### AC-SYN-1405.1 — Probe result

- **Criterion:** For the fixture graph of 12 nodes, probing each demanded node returns a `ProbeResult` whose `content_hash` equals the hash of that node's value in a plain evaluation, and probing the 1 undemanded node returns `err:generator.node_not_demanded`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("proc-graph-12-nodes")].
do := [Results is syn.probe_all(Fixture), Plain is syn.node_hashes(syn.run(Fixture, 1))].
expect := [syn.probe_hashes(Results) == Plain, syn.probe_error(syn.undemanded_node(Fixture)) == Err("generator.node_not_demanded")].
```

## 8. Libraries of procedural assets and effects

Reusable assets and effects are generators and node definitions in the existing library (`libraries-and-mounts.md`, `instances-and-versioning.md`). A library entry is searchable by tag, kind (`texture`, `material`, `effect`, `terrain`, `vegetation`, `node`) and loop flag. `qry:generator.library_search` returns summaries; instantiation is `cmd:generator.instance_create` (existing). Entries retain their definition after baking (`bake.md`).

### REQ-SYN-1406 — Procedural assets keep their definition

- **Statement:** An instance baked into layers, frames or tiles keeps its `GeneratorInstance`, its version and its `BakeLink` (`bake.md`); deleting the baked pixels never deletes the instance, and deleting the instance is refused while a `BakeLink` references it.
- **Priority:** must

#### AC-SYN-1406.1 — Delete is refused

- **Criterion:** `cmd:generator.instance_delete` of an instance with 1 live `BakeLink` fails with `err:generator.instance_baked` and leaves the document equal.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(syn.apply(syn.fixture_baked_state(), syn.cmd_instance_delete()) == Err("generator.instance_baked")).
evidence := concrete.
```

### TEST-SYN-1400 — Environment and determinism
- **Verifies:** AC-SYN-1400.1, AC-SYN-1400.2, AC-SYN-1401.1, INV-SYN-1400
- **Method:** property

### TEST-SYN-1401 — Loops, parameters, probes
- **Verifies:** AC-SYN-1402.1, AC-SYN-1403.1, AC-SYN-1403.2, AC-SYN-1404.1, AC-SYN-1405.1, AC-SYN-1406.1, INV-SYN-1401
- **Method:** property

## 9. Errors added

| Code | When | Details |
|---|---|---|
| `err:generator.size_mismatch` | operands of a pixelwise operation differ in size | `left`, `right` |
| `err:generator.duplicate_stream` | two nodes of one scope share a stream string | `stream` |
| `err:generator.loop_unsafe` | a declared loop has a time path through an operation not marked loop-safe | `node` |
| `err:generator.node_not_demanded` | a probe names a node no output demands | `node` |
| `err:generator.instance_baked` | an instance is referenced by a live `BakeLink` | `links` |

## Terms (WG-6849)

- **Evaluation environment** (`term:evaluation-environment`): The seven fields (time, frame, loop period, size, seed, palette, art direction) that a procedural graph may read, excluding platform, GPU, threads, clock and locale (section 3).
- **Probe** (`term:probe`): A request to retain one intermediate value of a graph node for inspection; session state except a pinned probe stored in the generator's presentation layout.
- **Loop-safe** (`term:loop-safe`): A graph output proved by a syntactic, conservative analysis to repeat exactly after its loop period; refused at `check` when asserted and not provable.
