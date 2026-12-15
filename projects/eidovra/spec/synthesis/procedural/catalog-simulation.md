# Eidos catalog: particles, fluids, terrain, vegetation and effect presets

Owner: SYN. Identifiers REQ-SYN-1415..1419, TEST-SYN-1415. Solver rules: `physics/vfx-simulation.md`. Conventions as `catalog-image.md`.

## 1. Particles

| Op | Signature | Par | Fuel | Semantics |
|---|---|---|---|---|
| `particles_stateless` | `(emitter: EmitterSpec, w: Int, h: Int, loop_period: Option<Time> = None) -> Particles` | W | `1 + alive_count * 4` | `physics/vfx-simulation.md` sections 2 and 3; positions in a `w x h` pixel space whose origin is the raster centre; Loop: safe when periodic |
| `particles_filter` | `(p: Particles, mask: F) -> Particles` | W | `1 + n` | keeps particles whose position falls on a mask value above 0.5, order preserved |
| `particles_to_raster` | `(p: Particles, w: Int, h: Int, mode: Str, colour_ramp: Str, size_curve: Curve01) -> R` | W | `2 + n * area` | `mode` in `dots` (one pixel, centre rounding half to even), `discs` (centre-sample coverage of radius `size/2`), `streaks` (the segment of the last `k` frames' positions, Bresenham); colour is the ramp step `floor(age / lifetime * n)`; draw order is index ascending, later wins |
| `particles_to_field` | `(p: Particles, w, h, radius: Int) -> F` | W | `2 + n * radius` | additive density, clamped to 1.0 |

## 2. Fluids

| Op | Signature | Par | Fuel | Semantics |
|---|---|---|---|---|
| `fluid_sim` | `(w: Int, h: Int, params: FluidParams, sources: F, obstacles: Option<F>, frames: Int) -> FluidSeq` | W | `10 + frames * pressure_iterations * w * h / 64` | one sim node; its frames come from the simulation job (`vfx-simulation.md` section 5); `FluidSeq` is a handle, not a stored value |
| `fluid_frame` | `(s: FluidSeq, channel: Str) -> F` | W | 1 | frame `frame_index` of `density`, `temperature`, `speed` or `vorticity`; requests the job result |
| `loop_crossfade` | `(s: FluidSeq, k: Int) -> FluidSeq` | W | 1 | blends the last `k` frames into the first `k` with weights `(i + 1) / (k + 1)` on the output field; the receipt sets `approximate_loop = true` |

`FluidSeq` values never enter a pure per-frame demand: a graph using `fluid_frame` is evaluated through `JobKind::VfxSim`; its fuel is charged to the job.

## 3. Terrain

Terrain here is a 2D height field raster for sprites, tiles and backdrops. The environment terrain model (`environments/model-terrain-biome.md`) is a different value, owned by ENV; a height `Field` may be handed to it by the bake target `Terrain` only through ENV's own import command (request in the ledger), and this subsystem defines no ENV state.

| Op | Signature | Par | Semantics |
|---|---|---|---|
| `terrain_fbm` | `(w, h, scale, octaves, lacunarity, gain, stream) -> F` | P | `field_noise` shaped by `(n^persistence)` ridge options `kind` in `fbm`, `ridged`, `billow` |
| `terrain_erode_thermal` | `(h: F, iterations: Int, talus: Real) -> F` | W | fixed `iterations` of the 8-neighbour thermal rule in row-major order with a double buffer; at most 256 iterations |
| `terrain_erode_hydraulic` | `(h: F, droplets: Int, stream: Str, params: ErodeParams) -> F` | W | droplets are simulated in index order, each with its own draw `draw_u64(stream, i)`; sequential by definition (no parallel result differs); at most 200 000 droplets |
| `terrain_terrace` | `(h: F, steps: Int, sharp: Real) -> F` | P | quantises heights into `steps` plateaus |
| `terrain_to_tiles` | `(h: F, rules: TileRuleSet) -> TileMap` | W | assigns tile ids by height bands and slope with the auto-tiling rules of the tileset (PXL tilemap values); bake target `Tileset` |
| `terrain_shade` | `(h: F, light: Vec2, ramp: Str) -> R` | T(1) | hill-shading by the sprite-space normal and a flat 2D light direction, quantised to the ramp |

## 4. Vegetation

Vegetation uses the Eidos plant grammars (GRM) through the library mount; this subsystem adds no growth model.

| Op | Signature | Semantics |
|---|---|---|
| `vegetation_plant` | `(library: Str, params: ParamMap, seed_stream: Str) -> Part` | instantiates a native or Eidos generator mounted under `library` (class `plant` of `libraries-and-mounts.md`) with the given parameters; the result is a `Part` as any generator output |
| `vegetation_scatter_raster` | `(sprite: R, mask: F, density: Real, min_gap: Int, stream: Str) -> R` | dart throwing with exact grid acceptance on the mask (`scatter_dart` rule, `nodes/surface-and-composition.md` section 4.1), stamping `sprite` at accepted integer positions, later positions drawn over earlier ones; refuses (does not return fewer) when the count cannot be placed |
| `vegetation_rasterize` | `(plant: Part, w, h, projection: Str) -> R` | `rasterize` with the 3D pipeline of `rendering/pixel-3d.md` |

## 5. Effect presets

Presets are native generators mounted under the library `vfx` (`libraries-and-mounts.md` section 1; same mount and version rules). Each is a graph over the operations above, with exposed parameters and a declared loop where marked. They are data, not code paths: a preset is replaced or forked like any generator.

| Preset | Built from | Loop | Exposed parameters (name: type, range) |
|---|---|---|---|
| `vfx.fire` | `noise_loop` field, `field_distance` falloff from a base mask, `field_to_ramp` | yes | `height: Int 4..256`, `flicker: Real 0..1`, `ramp: Str`, `bands: Int 2..8`, `wind: Real -1..1` |
| `vfx.smoke` | `particles_stateless` + `particles_to_raster` `discs`, or `fluid_sim` | particles yes, fluid with crossfade | `rate: Real`, `rise: Real`, `spread: Real`, `size: Range`, `ramp: Str` |
| `vfx.explosion` | `particles_stateless` burst (`rate` high, short lifetime) + shockwave ring `shape_field` + flash | no (one-shot) | `radius: Int`, `duration_frames: Int 4..64`, `debris: Int 0..512`, `ramp: Str` |
| `vfx.sparks` | `particles_stateless` with gravity and `streaks` | yes | `count_per_s: Real`, `speed: Range`, `gravity: Real`, `life: Real`, `ramp: Str` |
| `vfx.rain`, `vfx.snow` | `particles_stateless` over a field, periodic | yes | `density: Real`, `angle: Angle`, `speed: Range`, `layers: Int 1..4` |
| `vfx.water_surface` | `warp_noise`, `noise_loop`, `field_to_ramp` | yes | `wave_scale: Real`, `speed_cycles: Int`, `ramp: Str`, `foam: Real` |
| `vfx.magic_aura` | `particles_stateless` orbiting emitter (angle range) + `outline_raster` | yes | `orbit_radius: Int`, `count: Int`, `ramp: Str`, `pulse_cycles: Int` |

### REQ-SYN-1415 — Presets are ordinary generators

- **Statement:** Every preset is a generator of the `vfx` library with a stable name, version, exposed parameters of the table, and (where marked) a declared loop; instantiating one is `cmd:generator.instance_create`, and no preset has behaviour that a user generator with the same graph would lack.
- **Priority:** must

#### AC-SYN-1415.1 — Loop presets are seamless

- **Criterion:** For each of the 6 loop presets with 20 sampled parameter sets each, frame `f` and `f + period_frames` are byte-identical over `f` in 0..=2*period_frames, and the check passes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Preset, syn.loop_preset,
        all(Case, syn.preset_case,
            all(F, i64, holds(F >= 0 and F =< 2 * syn.period(Case))
                => holds(syn.frame_hash(Case, F) == syn.frame_hash(Case, F + syn.period(Case)))))).
evidence := sampled(gen.PresetCase, 20).
```

### REQ-SYN-1416 — Simulation nodes run as jobs and report approximation

- **Statement:** A graph with `fluid_sim` is evaluated by one `VfxSim` job per sim node; a crossfaded loop sets `approximate_loop = true` in the receipt; a stateless-only graph never starts a `VfxSim` job.
- **Priority:** must

#### AC-SYN-1416.1 — Job kinds

- **Criterion:** An instance of `vfx.smoke` using the fluid mode starts exactly 1 `VfxSim` job and reports `approximate_loop = true` when a loop is declared; the particle mode starts 0 and reports `approximate_loop = false`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("vfx-smoke-fluid-loop"), fixture("vfx-smoke-particles-loop")].
do := [A is syn.evaluate_summary(Fluid), B is syn.evaluate_summary(Particles)].
expect := [syn.vfx_job_count(A) == 1, syn.approximate_loop(A) == true, syn.vfx_job_count(B) == 0, syn.approximate_loop(B) == false].
```

### REQ-SYN-1417 — Sequential terrain operations are specified, not parallelised

- **Statement:** `terrain_erode_hydraulic` and `terrain_erode_thermal` produce the result of their stated sequential order regardless of thread count.
- **Priority:** must

#### AC-SYN-1417.1 — Thread independence

- **Criterion:** For 100 generated heightfields of 128 x 128 and 1..=16 threads, the eroded field equals the single-thread field in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, syn.erode_case,
        all(T, i64, holds(T >= 1 and T =< 16)
            => holds(syn.erode_with_threads(Case, T) == syn.erode_with_threads(Case, 1)))).
evidence := sampled(gen.ErodeCase, 100).
```

### TEST-SYN-1415 — Simulation catalogue
- **Verifies:** AC-SYN-1415.1, AC-SYN-1416.1, AC-SYN-1417.1
- **Method:** property
