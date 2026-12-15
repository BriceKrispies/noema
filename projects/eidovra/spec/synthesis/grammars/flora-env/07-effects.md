# 07 — Particle and atmospheric effect grammars

Effects are described, not simulated. A particle effect is a fixed set of samples, each with a birth
position, a velocity and a phase, plus a closed-form law that gives its position at any time `t`. An
atmospheric effect is a slab of fog or mist, or a set of wrapped particles for rain, snow or dust. The
grammar never advances state: the position at time `t` is a pure function of the sample and `t` (contracts
§8: time enters only as an explicit input, and never as the wall clock). Consumers (REN for draw,
ANI for playback, PHY for wind) evaluate the law; GRM only fixes it.

Two kinds, `FxParticle` (plan `ParticleEffectPlan`) and `FxAtmosphere` (plan `AtmosphericEffectPlan`), use
the common model of 01. Stages used: `Envelope` (validation), `Surface` (the atmosphere slab), `Emit` (FxParticle samples) or
`Atmosphere` (FxAtmosphere samples), `Materials`, `Assemble`. `Skeleton`, `Radii`, `Foliage`, `Displace`, `Facets`, `Physics`, `Colliders`, `Readability` are skipped; 09 applies
only its sub-pixel rule to samples (09 §3 rule R2 for particles). `wind = None`.

## 1. Particle effect

### 1.1 Plan

### type:ParticleEffectPlan

- **Owner:** GRM

```rust
pub struct ParticleEffectPlan {
    pub header: GrmPlanHeader,        // kind must be GrmKind::FxParticle
    pub run: GrmRunInput,                        // 01 §1.3: seed, art direction, ordinal base
    pub shape: EmitterShape,          // where births occur, §1.2
    pub count: u32,                   // number of samples, 1 to MAX_PARTICLES_PER_EMITTER
    pub lifetime_s: f64,              // period of every sample's phase, seconds
    pub speed_mps: f64,               // initial speed of every sample
    pub direction: Vec3,              // initial direction, normalised by validation
    pub spread_rad: f64,              // half-angle of the launch cone
    pub gravity_mps2: f64,            // acceleration magnitude along -Y, metre per second squared (negative pulls up)
    pub size_m: f64,                  // nominal particle diameter
    pub band: u8,                     // colour band index into the particle material's ramp (ART)
}

pub enum EmitterShape {
    Point,                            // all births at the origin
    Disc { radius_m: f64 },           // uniform in the disc of the xz plane
    Box { half_extents: Vec3 },       // uniform in the box, centred on the origin
}
```

| Field | Unit | min | default | max | jitter |
|---|---|---|---|---|---|
| `count` | Count | 1 | 256 | 4096 | 0.10 |
| `lifetime_s` | Second | 0.1 | 1.5 | 10.0 | 0.10 |
| `speed_mps` | MetrePerSecond | 0.0 | 1.2 | 10.0 | 0.20 |
| `spread_rad` | Radian | 0.0 | 0.4 | 3.141592653589793 | 0.00 |
| `gravity_mps2` | MetrePerSecondSquared | -20.0 | 0.0 | 20.0 | 0.00 |
| `size_m` | Metre | 0.002 | 0.03 | 0.2 | 0.15 |
| `band` | Count | 0 | 0 | 11 | 0.00 |
| `radius_m` (Disc) | Metre | 0.0 | 0.2 | 10.0 | 0.10 |
| `half_extents` (Box) | Metre | 0.0 | 0.3 | 10.0 | 0.10 |

Relations and rules (failure `err:grm.emitter_invalid` with `{field, value}` for ranges, and
`err:grm.param_relation_violated` for relations):

- `|direction| >= 1e-6`; the stored direction is `direction / |direction|`. A shorter vector is an error.
- `count <= MAX_PARTICLES_PER_EMITTER` (4096, 01 §8.1); a larger count returns `err:grm.budget_exceeded`.
- `band` is checked against the ramp length of the particle material when ART supplies it (09 §4). A
  value at or above the ramp length is clamped to `ramp_len - 1` by 09 §4, not rejected.
- `speed_mps * lifetime_s + 0.5 * |gravity_mps2| * lifetime_s^2 <= 40.0`: a sample travels at most 40 m over one
  lifetime, the displacement of the law of §1.4 including gravity. This bounds the output (§1.5).

### 1.2 Birth positions

Draw indices use stage streams indexed by sample number, not part streams (01a §4.1): sample `i` takes its
draws from `S(emit, sample)` at indices `7i + k`, `k = 0 .. 6`:

| `k` | Use |
|---|---|
| 0 | phase `phase_i = lifetime_s * u0` |
| 1 | shape draw `u1` |
| 2 | shape draw `u2` |
| 3 | launch polar draw `u3` |
| 4 | launch azimuth draw `u4` |
| 5 | shape draw `u5` (the z coordinate of a Box birth) |
| 6 | size draw `u6` |

Birth position `p0_i` by shape:

- `Point`: `(0, 0, 0)`.
- `Disc`: `r = radius_m * sqrt(u1)`, `theta = 2 pi u2`, `p0 = (r cos theta, 0, r sin theta)`. The square
  root gives uniform area density.
- `Box` with half-extents `(hx, hy, hz)`: the box uses `u1` for x, `u2` for y and `u5` for z, so the
  block stays fixed: `p0 = ((2 u1 - 1) hx, (2 u2 - 1) hy, (2 u5 - 1) hz)`. The launch draws `u3` and `u4`
  and the size draw `u6` are unused by the position.

### 1.3 Launch velocity

Let `d` be the normalised direction. Choose the helper axis `h = (1, 0, 0)` unless `|d.x| > 0.9`, in which
case `h = (0, 0, 1)`. The basis is `e1 = normalize(h x d)`, `e2 = d x e1`. Polar angle
`a = spread_rad * u3` and azimuth `phi = 2 pi u4`:

```
v0_i = speed_mps * ( cos(a) d + sin(a) ( cos(phi) e1 + sin(phi) e2 ) )
```

`cos`, `sin` and `pi` come from `eidovra-math` (contracts §10.3); the cross products and `normalize` are
built from `+ - *` and `sqrt`.

### 1.4 Law of motion

The phase is the initial age. The state at time `t` (seconds, the explicit input of §1.5) is

```
age(t)  = phase_i + t  -  lifetime_s * floor((phase_i + t) / lifetime_s)      // age in [0, lifetime_s)
p(t)    = p0_i + v0_i * age(t) + 0.5 * g * age(t)^2,   g = (0, -gravity_mps2, 0)
size(t) = size_i * (1 - age(t) / lifetime_s)
```

`size_i = size_m * (1 + 0.2 * (2 * u6 - 1))` is the nominal size of the sample, stored in the part; it uses
its own draw `u6`, not `u5`, so size and birth position are independent. The shrink factor
`1 - age / lifetime_s` is part of the law and is evaluated by the consumer from `age(t)`.

The wrap at `lifetime_s` is a discontinuity by design: a sample is reborn at `p0_i` when its age wraps. A
consumer that needs continuous motion uses several samples with staggered phases; GRM always emits
independent phases, so the set of samples covers the period evenly only in expectation.

### 1.5 Output

- `parts`: one `PartGeometry::Particle { position: p0_i, velocity: v0_i, phase_s: phase_i, size: size_i }`
  per sample, key `particle.sample`, region `Particle`, ordinal `i`.
- `bounds`: the box of the law over all samples. For each sample and each axis `a`, the position is
  `p0_a + v0_a * age + 0.5 * g_a * age^2` with `age` in `[0, lifetime_s]`. A quadratic in `age` attains its extremes at
  `age = 0`, at `age = lifetime_s`, or at its vertex `age* = -v0_a / g_a` when `g_a != 0` and `0 < age* < lifetime_s`. The
  bounds are the box of these candidate points over all samples, expanded by the largest sample size `size_i`.
- `physics`, `colliders`: empty. A particle effect is visual; if a consumer needs a physical
  effect, it uses PHY with the same sample parameters (08 §1 says no second physics representation).

## 2. Atmosphere

### 2.1 Plan

### type:AtmosphericEffectPlan

- **Owner:** GRM

```rust
pub struct AtmosphericEffectPlan {
    pub header: GrmPlanHeader,        // kind must be GrmKind::FxAtmosphere
    pub run: GrmRunInput,                        // 01 §1.3: seed, art direction, ordinal base
    pub kind: AtmosphereKind,
    pub extent_m: f64,                // side of the square domain in x and z
    pub layer_height_m: f64,          // bottom of the layer above y = 0
    pub layer_thickness_m: f64,       // vertical size of the layer
    pub velocity_mps: Vec3,           // constant drift of every particle; ignored by Fog
    pub count: u32,                   // particles; must be 0 for Fog
    pub size_m: f64,                  // particle diameter; ignored by Fog
    pub band: u8,                     // colour band of the layer's material (ART)
}

pub enum AtmosphereKind {
    Fog,      // a slab, no particles
    Rain,     // wrapped particles falling with velocity_mps
    Snow,     // wrapped particles, same law as Rain
    Dust,     // wrapped particles, same law as Rain
}
```

Mist is removed. Earlier drafts gave Mist the same output as Fog, differing only in band; a kind with an identical
output is a second name for one law, so it is dropped (AC-GRM-552.3). A mist is a Fog plan with another band.

Default. The default `AtmosphericEffectPlan` has `kind = Rain` and `count = 800`, which validates. The default of `count`
(800) applies to the particle kinds; a Fog plan must set `count = 0` (§2.1 relation), and the table default is not used
for Fog.

| Field | Unit | min | default | max | jitter |
|---|---|---|---|---|---|
| `extent_m` | Metre | 4.0 | 60.0 | 200.0 | 0.10 |
| `layer_height_m` | Metre | 0.0 | 2.0 | 30.0 | 0.00 |
| `layer_thickness_m` | Metre | 0.5 | 6.0 | 30.0 | 0.10 |
| `velocity_mps` components | MetrePerSecond | -12.0 | (0, -8, 0) for Rain | 12.0 | 0.10 |
| `count` | Count | 0 | 800 | 4096 | 0.10 |
| `size_m` | Metre | 0.002 | 0.02 | 0.05 | 0.10 |
| `band` | Count | 0 | 0 | 11 | 0.00 |

Relations (`err:grm.param_relation_violated`): `Fog` has `count == 0`; `Rain`, `Snow` and `Dust` have `count >= 1`;
`|velocity_mps| > 0` for Rain, Snow and Dust. `count` above 4096 gives `err:grm.budget_exceeded`. A velocity
component outside `[-12, 12]` gives `err:grm.emitter_invalid`.

### 2.2 Slab (Fog)

One `PartGeometry::Box { centre, half_extents }` with key `atmosphere.slab`, region `Particle`, ordinal 0,
`centre = (0, layer_height_m + T/2, 0)` and `half_extents = (E/2, T/2, E/2)` with `E = extent_m`,
`T = layer_thickness_m`. No particles. The `band` is carried in the part's `colour_band` (01 §6).

### 2.3 Wrapped particles (Rain, Snow, Dust)

The domain box has origin `o = (-E/2, layer_height_m, -E/2)` and size `b = (E, T, E)`. Sample `i`
(`0 <= i < count`) draws three positions from `S(atmosphere, sample)` at indices `3i + k`:

```
p0_i = o + ( u0 * E, u1 * T, u2 * E )            // uniform in the box
```

The state at time `t` is the wrapped position of each axis:

```
q_a(t) = p0_i,a - o_a + v_a * t
p_a(t) = o_a + ( q_a(t) - floor(q_a(t) / b_a) * b_a )      for a in {x, y, z}
```

so every particle stays inside the box for all `t`. The stored part is
`PartGeometry::Particle { position: p0_i, velocity: velocity_mps, phase_s: 0.0, size: size_m }`, key
`atmosphere.particle`, region `Particle`, ordinal `i`. `phase_s` is unused by this law and is `0.0` by
convention.

The wrap uses `floor` of a correctly rounded quotient. The admissible time is `|t| <= T_MAX = 86400 s`
(one day), a constant of this grammar. For that range `|v_a t| <= 12 * 86400 = 1 036 800 m`, and the
correctly rounded computation of `q_a(t)` keeps the result inside the closed box `[o, o + b]` (AC-GRM-552.4).
A consumer that needs a larger time reduces `t` modulo the period of the law first; GRM does not define a
larger range.

## 3. Determinism and invariants

- All samples come from the streams of §1.2 and §2.3 with fixed indices, so sample `i` is identical whatever
  the count is (raising `count` appends samples and changes no earlier sample). This follows from the
  index forms `7i + k` (particles, §1.2) and `3i + k` (atmosphere, §2.3) (INV-GRM-550).
- Positions and velocities are finite (contracts §10.4). A `speed_mps * lifetime_s` above 40 is rejected.
- `count == 0` on a Rain, Snow or Dust plan is rejected (§2.1), so every atmospheric particle output has at
  least one part.

## 4. Edge cases

| Case | Required behaviour |
|---|---|
| `spread_rad = 0` | All samples launch along `d`; the basis of §1.3 is still computed, and `cos(0) = 1`, `sin(0) = 0`. Valid. |
| `gravity_mps2 < 0` | Samples accelerate upward. Valid. |
| `Disc` with `radius_m = 0` | All births at the origin, like `Point`. Valid. |
| `layer_thickness_m > extent_m` | Valid; particles wrap in a box taller than wide. |
| `lifetime_s` below 0.1 | Rejected by the range of §1.1. |

## 5. Constants and references

- `g` is not a constant here: gravity is the plan's `gravity_mps2`, a game-scale value, not the physical
  constant of 05 §2.7.
- Particle motion as a closed-form function of time is standard for fixed effects; the shrink and wrap laws
  are this specification's and are fully stated above.
- Reference for the box wrap: `floor`-based periodic wrapping, the same as periodic boundary conditions
  with period `b_a` on each axis.
