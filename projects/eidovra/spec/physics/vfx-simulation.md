# Effect simulation: stateless particles and grid fluids for procedural graphs

Owner: PHY. Identifiers REQ-PHY-1400..1409, TEST-PHY-1400. Decisions: ADR-1403. Consumers: `synthesis/procedural/catalog-simulation.md`. This is not the sandbox solver: it has no rigid bodies, constraints or contacts and it never shares state with a sandbox. It follows the determinism rules of `determinism.md` (fixed iteration order, fixed-tree reductions, no FMA, counter-based randomness) without exception.

## 1. Two kinds, one rule

| Kind | State | Evaluation of frame `t` | Loop-safe |
|---|---|---|---|
| Stateless particles (`particles_stateless`) | none | closed form of `(seed, particle index, t)`; frames are independent | yes, when the emission is periodic (section 3) |
| Stateful grid fluid (`fluid_step`) | grid fields | frame `t` requires frames `0..t` stepped at the fixed step | no (`catalog-simulation.md` section 5) |

Rule: a graph whose output frame `t` is requested without frames `0..t-1` must use only the first kind. A graph using the second kind is evaluated by the simulation job of section 5, never by the per-frame demand path.

## 2. Stateless particles

```rust
pub struct EmitterSpec {
    pub rate_milli: u32,          // emission rate in thousandths of a particle per second, 1..=10_000_000 (an exact decimal with 3 fraction digits; there is no f64 rate)
    pub lifetime_s: f64,          // > 0, <= 60
    pub shape: EmitShape,         // Point, Line{a,b}, Disc{r}, Box{extent}, Mask{field}  (positions in metres of the effect's local space)
    pub speed: Range64,           // m/s, min <= max
    pub angle: Range64,           // radians around the emit axis
    pub size: Range64,            // pixels
    pub gravity: Vec2,            // m/s^2
    pub drag: f64,                // 1/s, >= 0
    pub wind: Vec2,               // m/s^2 (constant, not a ForceField)
    pub stream: SmolStr,
}
pub struct Particle { pub index: u64, pub age_s: f64, pub pos: Vec2, pub vel: Vec2, pub size: f64, pub seed: u64 }
```

- Particle `i` is born at `birth_i = i * 1000 / rate_milli` seconds, the exact rational, rounded once to `f64` (correctly rounded division of the two integers), with no branch on the decimal form of the rate. Its draws are `draw_u64(Seed(stream), i * 8 + k)` for `k` in `0..8` (position, speed, angle, size, spare 4); no draw depends on another particle.
- At time `t` the particle is alive iff `0 <= t - birth_i < lifetime_s`. Alive indices form the contiguous range `ceil((t - lifetime_s) * rate)..=floor(t * rate)` with `rate = rate_milli / 1000` as one correctly rounded `f64` division (open end excluded), so enumeration is by index order and costs no search.
- Position is closed form: with drag `d = 0`: `p = p0 + v0 a + 0.5 g a^2 + 0.5 w a^2`; with `d > 0`: `v(a) = (v0 - u) e^{-d a} + u` where `u = (g + w) / d`, `p(a) = p0 + u a + (v0 - u)(1 - e^{-d a}) / d`; `a` is the age. `exp` is libm.
- The result is a `Particles` value ordered by index ascending, at most `limit.max_particles` (section 7); more alive particles than the limit is `err:vfx.particle_limit` before any particle is computed.

### REQ-PHY-1400 — Stateless particles are frame-independent

- **Statement:** The particle set at time `t` is a pure function of the emitter, stream seed and `t`; evaluating frames in any order, or one frame alone, gives equal sets.
- **Priority:** must

#### AC-PHY-1400.1 — Order independence

- **Criterion:** A request whose alive count exceeds `limit.max_particles` fails with `err:vfx.particle_limit`, a fluid or checkpoint request above its limit fails with `err:vfx.limit_exceeded`, and a non-finite or out-of-range emitter or fluid field fails with `err:vfx.invalid_parameter`. For 1,000 generated emitters and frame permutations of 16 frames, the set at each frame equals the set from a run of that frame alone in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, phy.emitter_case,
        all(F, i64, holds(F >= 0 and F < 16)
            => holds(phy.particles_at(Case, F) == phy.particles_alone(Case, F)))).
evidence := sampled(gen.EmitterCase, 1000).
```

## 3. Periodic emission and loops

An emitter is **periodic with period `T`** (a `Time` in microseconds) when `N = T * rate_milli / 1_000_000_000` is an integer (the integer product is divisible; no `f64` is involved) and `lifetime_s <= T`. Then the set at `t + T` is the set at `t` with every index shifted by `N` and unchanged draws replaced by the draws of the shifted index; to make the *image* identical, a periodic emitter draws by `i mod N` (the draw index is `(i mod N) * 8 + k`), so shifted particles have the same attributes. `particles_stateless` with `loop_period` set and a non-periodic emitter is refused (`err:vfx.not_periodic`).

### REQ-PHY-1401 — Periodic emitters loop exactly

- **Statement:** For a periodic emitter, the particle set at `t` and at `t + T` agree in age, position, velocity and size for every particle, in ascending alive-index order after reducing indices modulo `N`.
- **Priority:** must

#### AC-PHY-1401.1 — Loop identity

- **Criterion:** For 500 periodic emitters and times in `[0, 2T)`, the attribute lists at `t` and `t + T` are equal in 100% of cases; a non-periodic emitter with `loop_period` set fails with `err:vfx.not_periodic`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, phy.periodic_case,
        all(S, f64, holds(S >= 0.0 and S < 2.0 * phy.period(Case))
            => holds(phy.attrs_at(Case, S) == phy.attrs_at(Case, S + phy.period(Case))))).
evidence := sampled(gen.PeriodicCase, 500).
```

## 4. Grid fluid

2D incompressible smoke and liquid-like flow on a collocated grid of `w x h` cells, `w, h` in `16..=256`, cell size 1.0 (pixel units; the graph scales).

```rust
pub struct FluidState { pub u: Field, pub v: Field, pub density: Field, pub temperature: Field, pub step: u32 }
pub struct FluidParams {
    pub dt: f64,                 // fixed step, 1/60 s default; must equal 1 / (fps * substeps)
    pub substeps: u32,           // 1..=8
    pub pressure_iterations: u32,// 1..=64, default 20 (Jacobi, fixed count, no early exit)
    pub viscosity: f64, pub buoyancy: f64, pub dissipation: f64, pub vorticity: f64,
    pub boundary: Boundary,      // Closed, Open, Wrap
}
```

Step order (fixed): add sources; buoyancy and vorticity confinement force; semi-Lagrangian advection of `u`, `v` (bilinear, backtrace by one RK2 midpoint step, clamped to the grid); Jacobi pressure projection with exactly `pressure_iterations` sweeps in row-major order reading the previous sweep's field (double-buffered, so the sweep is order-independent); advect `density` and `temperature`; apply dissipation. All reductions are fixed-tree. There is no adaptive time step and no early exit.

The canonical solver is the CPU reference. A GPU implementation may exist for the viewport only and is labelled approximate (REQ-PHY-1403).

## 5. The simulation job

`JobKind::VfxSim` evaluates frames `0..=last` and stores **checkpoints** (the full `FluidState`) every `checkpoint_interval` frames (default 32) and the requested output frames in the derived store, keyed by `(sim_node_key, frame)`. Frame `t` reads the nearest checkpoint `c <= t` and steps `t - c` frames. Results equal a run from frame 0 (REQ-PHY-1402). A change of any input of the sim node invalidates all its frames and checkpoints.

### REQ-PHY-1402 — Checkpoint resumption equals a full run

- **Statement:** The fluid state at frame `t` is equal whether computed from frame 0 or from any stored checkpoint, and equal across thread counts.
- **Priority:** must

#### AC-PHY-1402.1 — Resume

- **Criterion:** For 200 generated fluid setups over 120 frames and checkpoint intervals in `{8, 32}`, the state at each of 12 sampled frames from the nearest checkpoint equals the state from frame 0, bit for bit.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, phy.fluid_case,
        all(F, i64, holds(F >= 0 and F =< 120)
            => holds(phy.fluid_from_checkpoint(Case, F) == phy.fluid_from_start(Case, F)))).
evidence := sampled(gen.FluidCase, 200).
```

### REQ-PHY-1403 — GPU fluid is never canonical

- **Statement:** A viewport fluid preview computed by a GPU path is marked approximate; every bake, export and stored output uses the CPU reference.
- **Priority:** must

#### AC-PHY-1403.1 — Provenance

- **Criterion:** Every `ProbeResult` and bake receipt derived from a fluid node reports `provider = "vfx_sim_cpu"`, and a viewport-only preview reports `approximate = true` in 100% of 100 runs with the GPU path enabled.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("fluid-smoke-64")].
do := [Runs is phy.run_with_gpu_preview(Fixture, 100)].
expect := [phy.bake_providers(Runs) == ["vfx_sim_cpu"], phy.preview_approximate_flags(Runs) == true].
```

## 6. Obstacles and coupling

A fluid may take a `Field` mask as solid obstacles (cells with mask > 0.5 have zero velocity and reflect density) and a `Field` of velocity impulse sources per frame. It never reads rigid bodies of the sandbox. Coupling a sandbox recording to a fluid is out of scope in version 1 (recorded in `tools/eidovra-spec/ledger-WG-6849-gen.md`).

## 7. Limits

| Limit | Default | Max |
|---|---|---|
| `limit.max_particles` | 65 536 | 262 144 |
| `limit.fluid_cells` | 65 536 | 65 536 |
| `limit.fluid_frames` | 600 | 4 096 |
| `limit.vfx_checkpoint_bytes` | 268 435 456 | 268 435 456 |

A simulation whose checkpoints would exceed `vfx_checkpoint_bytes` increases the checkpoint interval first (powers of two up to 256); if it still exceeds, it is refused before the run with `err:vfx.limit_exceeded`.

## 8. Errors

| Code | When | Details |
|---|---|---|
| `err:vfx.particle_limit` | alive particles exceed `limit.max_particles` | `alive`, `max` |
| `err:vfx.not_periodic` | a loop period is declared on a non-periodic emitter | `period`, `rate` |
| `err:vfx.limit_exceeded` | a fluid or checkpoint limit is exceeded | `limit`, `value`, `max` |
| `err:vfx.invalid_parameter` | a non-finite, non-positive or out-of-range emitter or fluid parameter | `field` |

### TEST-PHY-1400 — Effect simulation
- **Verifies:** AC-PHY-1400.1, AC-PHY-1401.1, AC-PHY-1402.1, AC-PHY-1403.1
- **Method:** property
