# Materials, force fields, wind and displacement fields

Owner: PHY. Decisions: ADR-0607 (wind is a pure function of seed and position), ADR-0605 (displacement fields for
vegetation at scale). Requirements: REQ-PHY-022, REQ-PHY-023, REQ-PHY-024, REQ-PHY-025.

## 1. PhysicalMaterial

### type:PhysicalMaterial — The physical properties of a material

- **Owner:** PHY

```rust
/// Stored embedded in `PhysicsBody::material` and optionally in `Collider::material`. There is no material library in
/// PHY; sharing a material across assets is done by copying its values (the ART material library is visual only).
#[derive(Clone, Debug, PartialEq)]
pub struct PhysicalMaterial {
    pub density: f64,            // kg/m^3, in (0, 30000]; used by MassSpec::FromDensity
    pub youngs_modulus: f64,     // Pa, in (0, 1e12]; sets the derived compliances of bodies.md §6.1
    pub damping: f64,            // 1/s, in [0, 100]; constraint damping rate (constraints.md §5)
    pub static_friction: f64,    // dimensionless, in [0, 2]
    pub dynamic_friction: f64,   // dimensionless, in [0, static_friction]
    pub restitution: f64,        // dimensionless, in [0, 1]
    pub thickness: f64,          // m, in (0, 0.1]; membrane thickness of DeformableMesh (bodies.md §6.1)
}

impl PhysicalMaterial {
    /// The default material: density 1000 kg/m^3 (water), E = 1e9 Pa, damping 0.5 /s, static friction 0.6,
    /// dynamic friction 0.4, restitution 0.1, thickness 0.002 m. Used when no material is given.
    pub const DEFAULT: PhysicalMaterial = PhysicalMaterial {
        density: 1000.0, youngs_modulus: 1.0e9, damping: 0.5,
        static_friction: 0.6, dynamic_friction: 0.4, restitution: 0.1, thickness: 0.002,
    };
}
```

- Validation: every field inside its range and finite, else `err:physics.invalid_parameter` with `path` naming the field.
  `dynamic_friction > static_friction` is `err:physics.invalid_parameter` with `path` `dynamic_friction`.
- Friction and restitution combination for a contact pair is in `solver.md` §5.2 and §5.3.

## 2. ForceField

### type:ForceField — One force contribution of the sandbox environment

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum ForceField {
    /// Uniform acceleration `acceleration` (m/s^2). Applies to dynamic bodies and particles as `F = m · g · gravity_scale`.
    /// Default: `(0, −9.81, 0)`.
    Gravity { acceleration: Vec3 },
    /// Air flow: drag on every dynamic body and particle against the wind velocity at its position (§4). The wind is
    /// described in §3.
    Wind(WindField),
    /// Linear drag `F = −coefficient · v` (kg/s) on every dynamic body and particle, integrated implicitly (`solver.md` §2 step 3);
    /// a damping that does not depend on area and has no stability bound.
    LinearDrag { coefficient: f64 },
}
```

- `Gravity.acceleration` components finite, `|acceleration| <= 1000` m/s^2. `LinearDrag.coefficient` in `[0, 1e4]` kg/s.
- A simulation holds at most `MAX_FORCE_FIELDS = 16` fields (`sim-state.md` §8). Fields are applied in list order; the
  list order is the order of `SimConfig::force_fields`.

### type:WindField — Wind with seeded gusts

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct WindField {
    pub base_velocity: Vec3,      // m/s, components finite and |base_velocity| <= 100
    pub gust: GustSpec,
    pub seed: Seed,               // ARCH `Seed`; the gust streams are derived from it (§3.1)
    pub air_density: f64,         // kg/m^3, in (0, 10], default 1.225
    pub drag_coefficient: f64,    // dimensionless, in (0, 5], default 1.0
    pub bounds: Option<Aabb3>,    // GEO `Aabb3` in world metres; None: the wind acts everywhere. Membership and effect: §4
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct GustSpec {
    pub amplitude: f64,           // m/s, in [0, 100]; peak of one octave's contribution scale
    pub frequency: f64,           // Hz, in [0, 10]; temporal frequency of the base octave
    pub spatial_scale: f64,       // m, in (0.01, 10000]; wavelength of the base octave
    pub octaves: u8,              // in 1..=4
}
```

## 3. Gust noise

Gusts are value noise in four dimensions (x, y, z, t), evaluated as a pure function of the position, the time and the
seed. No stateful generator exists, so a gust at a position and time does not depend on previously evaluated positions.

### 3.1 Lattice values

For integer lattice coordinates `(ix, iy, iz, it)` and component `c ∈ {x, y, z}`:

```
stream_c  = seed.derive(&StreamKey::new("wind.gust." ++ c)?)   // seeds.md: Seed::derive(self, &StreamKey), StreamKey::new(&str) -> Result (contracts §12)
key       = (ix as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15)
          ^ (iy as u64).wrapping_mul(0xC2B2_AE3D_27D4_EB4F)
          ^ (iz as u64).wrapping_mul(0x1656_67B1_9E37_79F9)
          ^ (it as u64).wrapping_mul(0x27D4_EB2F_1656_67C5)
lattice_c(ix, iy, iz, it) = 2 · draw_unit_f64(stream_c, key) − 1     // in [−1, 1)
```

The four multipliers are fixed constants of this specification. `as u64` on a negative `i64` is the two's-complement
bit pattern (Rust `as` semantics), which is part of the definition.

### 3.2 Interpolation

- Fractional offsets `f = p − floor(p)` per dimension. `floor` is exact (IEEE roundToIntegral). The fade curve
  `u(f) = f³ · (f · (6f − 15) + 10)` is applied per dimension.
- The value is the 4-linear interpolation of the 16 corner lattice values with weights from `u`, in the fixed order
  "dimension x innermost, then y, z, t". Output in `[−1, 1]`.

### 3.3 Octave sum

For octave `o = 0 … octaves−1`, with lattice spacing scaled by `2^−o` in space and `2^o` in time:

```
G_c(x, t) = (Σ_o 0.5^o · noise_c(x / (spatial_scale · 0.5^o), t · frequency · 2^o)) / (Σ_o 0.5^o)
gust(x, t) = amplitude · (G_x, G_y, G_z)
```

Division by `Σ 0.5^o` keeps `|G_c| <= 1`. The sum over `o` is in ascending order of `o`.

### 3.4 Wind velocity

```
W(x, t) = base_velocity + gust(x, t)
```

`t` is the time of the substep (`dimensionality-units.md` §3.1): `t = (n + j / substeps) / step_rate`, computed in `f64` with
exactly these operations. `x` is the world position of the body's centre of mass, or of the particle.

- Over the seed ensemble the gust mean is zero: `E[gust] = 0` (lattice values are symmetric), verified statistically (AC-PHY-023.2).

## 4. Forces from fields

Forces on a dynamic body or particle with mass `m`, velocity `v`, at world position `x`, summed in the order of the field
list, then applied (`solver.md` §2 step 1):

| Field | Force |
|---|---|
| `Gravity { g }` | `m · g · gravity_scale` of the owning body (the rigid body, or each particle of a chain or mesh body) |
| `LinearDrag { c }` | `−c · v`, integrated implicitly (`solver.md` §2 step 3) |
| `Wind(w)` | `v_rel = W(x, t) − v`; `F = 0.5 · w.air_density · w.drag_coefficient · A · |v_rel| · v_rel`, with `A` = `PhysicsBody::drag_area` for a body and `π r²` for a particle of radius `r` |

- Field forces act at the centre of mass of a rigid body and produce no torque. A particle's gravity uses the `gravity_scale`
  of the `PhysicsBody` that owns the particle.
- `|v_rel|` is `sqrt(v_rel · v_rel)`, correctly rounded.
- Each particle contributes its own term with `A = π r²` for its own radius `r`; the drag on a chain is the sum over its particles.
- Kinematic and static bodies receive no field force.
- A `Wind` field with `bounds = Some(b)` acts only on a dynamic rigid body or particle whose position lies in `b`, boundaries
  included: `b.min ≤ x ≤ b.max` componentwise, in `f64`. The position `x` is the centre of mass of a rigid body and the particle
  position of a particle, both at the start of the step. An entity outside `b` receives no wind force and no drag from that field.
  `bounds = None` means every dynamic entity is in the field. The gust model of §3 is the only gust model; `bounds` changes only
  which entities it acts on.

## 5. Displacement fields

A displacement field is a regular grid of cells on the XZ plane. It replaces per-blade or per-surface-point simulation for
large repeated vegetation and for water surfaces (`performance.md` §3 gives the scaling).

### 5.1 Specification

### type:DisplacementFieldSpec — One field in a simulation

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct DisplacementFieldSpec {
    pub origin: Vec2,              // XZ position of the corner of cell (0, 0), world metres
    pub cell_size: f64,            // m, in [0.01, 10]
    pub dims: [u32; 2],            // cells along X and Z, each >= 1, product <= MAX_FIELD_CELLS (sim-state.md §8)
    pub kind: FieldKind,
}

#[derive(Clone, Debug, PartialEq)]
pub enum FieldKind {
    /// Per-cell displacement `d` (m) and velocity `v` (m/s) of vegetation tops (§6).
    Vegetation(VegetationParams),
    /// Per-cell surface height `eta` (m) and velocity of a water surface (§7).
    Water(WaterParams),
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct VegetationParams {
    pub stiffness: f64,           // 1/s^2, in (0, 1e6]; spring constant of the per-cell spring
    pub damping: f64,             // 1/s, in [0, 100]
    pub wind_response: f64,       // s, in [0, 10]; displacement target per unit wind speed
    pub push_gain: f64,           // m/s^2, in [0, 1e4]; collider push acceleration at the centre of the collider footprint
    pub push_radius: f64,         // m, in (0, 100]
    pub max_displacement: f64,    // m, in (0, 10]; hard clamp of |d|
    pub blade_height: f64,        // m, in (0, 100]; colliders whose Y range does not reach [0, blade_height] do not push
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct WaterParams {
    pub wave_speed: f64,          // m/s, in (0, 100]
    pub damping: f64,             // 1/s, in [0, 100]
}
```

**Cell convention.** The field is a grid of `dims[0] × dims[1]` square cells of side `cell_size` on the XZ plane. Cell `(ix, iz)`
is the square `[origin + (ix, iz) · cell_size, origin + (ix + 1, iz + 1) · cell_size]`, so the field covers exactly the rectangle
`[origin, origin + dims · cell_size]` on the XZ plane. `origin` is the minimum corner of that rectangle.

- Every per-cell value of a `DisplacementFieldSpec` sits at the **cell centre** `origin + (ix + 0.5, iz + 0.5) · cell_size`, and never at
  a cell corner. This holds for the vegetation values `d` and `v` and for the water values `eta` and `eta_v`. A value is the value
  of its cell, and the cell's square is the region it represents.
- Section 6 uses this placement for `W_c`, and `queries.md` §2.1 samples the field with the same placement. No other placement is
  permitted.
- A position `p` in the rectangle has the cell-centre coordinate `(p − origin) / cell_size − (0.5, 0.5)`. Cell `(ix, iz)` has its value
  at coordinate `(ix, iz)`.

### 5.2 Per-field state

Each field owns two arrays of length `nx · nz` in row-major order (`index = iz · nx + ix`):

- Vegetation: `d: Vec<Vec2>` and `v: Vec<Vec2>`, both starting at zero.
- Water: `eta: Vec<f64>` and `eta_v: Vec<f64>`, both starting at zero, plus `FieldPoke` inputs (`sim-state.md` §5). `eta_v` is the
  height rate; the wave velocity of §7 is not a separate field.

All field arrays are updated only by the canonical CPU step (ADR-0619). The viewport reads them from the state and samples them on
the GPU after the ADR-0016 quantization boundary; no GPU-side update exists and no tolerance applies to previews.

## 6. Vegetation field update

Per substep `h` (after the velocity update of `solver.md` §2 steps 1–2 for bodies; the field is updated once per substep, in
field-list order, before the constraint projection):

```
W_c   = W(cell centre, t) restricted to XZ                  (§3.4; cell centre = origin + (ix+0.5, iz+0.5) · cell_size)
d_w   = wind_response · W_c                                    target displacement from wind
push  = Σ over solid colliders k with y-range overlapping [0, blade_height]:
          gain_k(cell) · unit_dir_k(cell)                     (gain and direction below)
a     = −stiffness · (d − d_w) − damping · v + push
v    ← v + h · a
d    ← d + h · v
if |d| > max_displacement: d ← d · (max_displacement / |d|), v ← v with its component along d set to 0
```

- `gain_k(cell) = push_gain · max(0, 1 − dist_k(cell) / push_radius)`, where `dist_k(cell)` is the XZ distance from the cell centre to
  the axis-aligned XZ rectangle of collider `k`'s world AABB (0 when inside).
- `unit_dir_k(cell)` is the unit vector from the rectangle's XZ centre to the cell centre; `(1, 0)` when they coincide.
- Stability: explicit damped spring with step `h`: `stiffness · h² <= 1` and `damping · h <= 1` are checked at build time
  (`sim-state.md` §6 `err:sim.unstable_parameters`).
- A blade's bend is the bilinear sample of `d` at its root (`recording-modes.md` §3.2 for the recorded form).

## 7. Water height field update

Per substep, `c = wave_speed`, `dx = cell_size`, `h` the substep length, `lap` the five-point Laplacian with mirror
(Neumann) boundaries: at an edge, the missing neighbour is replaced by the cell's own value.

```
lap   = (eta[i+1] + eta[i−1] + eta[j+1] + eta[j−1] − 4 · eta[i,j]) / dx²
a     = c² · lap − damping · v
v    ← v + h · a
eta  ← eta + h · v
```

Stability (checked at build time, `sim-state.md` §6): Courant number `c · h / dx <= 0.7`. The Courant limit of the 2D wave
equation with this scheme is `1/√2 ≈ 0.707`; the value 0.7 gives margin.

`FieldPoke { field, cell, amount }` (sandbox input) adds `amount` (m) to `eta[cell]` at the start of the step.

## 7a. Fluid regions

A water field is driven and carried by a fluid region, which pairs one water field with a flow vector. The flow is carried as data for
bodies that sit on water (`models.md` §8); it is not simulated (no advection).

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct FluidRegion {
    pub water: DisplacementFieldSpec,   // must have kind FieldKind::Water (§5.1)
    pub flow: Vec2,                     // m/s in the field's XZ frame; each component finite, |flow| <= MAX_FLOW_SPEED = 5.0
}

impl FluidRegion {
    pub fn new(water: DisplacementFieldSpec, flow: Vec2) -> Result<FluidRegion, PhysError>;
}
```

- `new` returns `err:physics.invalid_parameter` (`path` `flow` or `water`) when a check fails.
- A body on a fluid region receives the flow only as a reference velocity for drag in `models.md` §8; the flow never adds to the
  state directly.

## 7b. Defaults

`PhysicsDefaults { material: PhysicalMaterial, force_fields: Vec<ForceField> }` is the asset-level default. It is the payload of
`Component::PhysicsDefaults` (DATA, `data-model/components.md` §2) on the root node of the asset, addressed by that node and the
component key `PhysicsDefaults`. It has no id of its own, because a component is not an identified entity (ADR-0203). It is changed only by `cmd:physics.material_set` and `cmd:physics.force_default_set`
(`commands.md` §2). A body without its own material takes `material`; a session takes `force_fields` as the initial
`SimConfig::force_fields`.

### type:PhysicsDefaults — The asset-level default material and force fields

- **Owner:** PHY

The payload of `Component::PhysicsDefaults` (DATA, `data-model/components.md` §2), as stated in the paragraph above.

```rust
pub struct PhysicsDefaults { pub material: PhysicalMaterial, pub force_fields: Vec<ForceField> }
```

## 8. Order of force accumulation

Forces on one entity accumulate in this order: applied forces (inputs of the step, in input order), then fields in list order,
each over the entity. The sum is left to right in `f64`; this fixed order is part of the determinism rule (`determinism.md`
§3).

Notation of the blocks of this file: `f64` arithmetic follows the float rule of `traceability/mechanical-forms.md` section 2; `v3.*` and `quat.*` are the componentwise or Hamilton operations of GEO, evaluated in the component order x, y, z (w last for a quaternion).

```noema forces.accumulate
def forces.accumulate :: v3 -> array(v3) -> v3.
forces.accumulate(Applied, FieldForces) := array.fold(v3.add, Applied, FieldForces).
```

`Applied` is the sum of the applied forces of the step in input order, itself the left fold of `v3.add` over the forces (the fold starts from the zero vector, so the empty list gives the zero vector; ledger WG-6755, row F1); `FieldForces` holds the contribution of each field, in list order. Left to right is the order of this section.

## 9. Errors

| Condition | Error |
|---|---|
| Any material field out of range | `err:physics.invalid_parameter` |
| Wind base velocity or gust out of range | `err:physics.invalid_parameter` |
| More than `MAX_FORCE_FIELDS` fields | `err:physics.limit_exceeded` |
| Field cell count above `MAX_FIELD_CELLS` | `err:physics.limit_exceeded` |
| `stiffness · h² > 1` or `damping · h > 1` (vegetation), Courant number `> 0.7` (water) | `err:sim.unstable_parameters` |
| Wind drag bound (`sim-state.md` §6.2) | `err:sim.unstable_parameters` with `check` `wind_drag` |

## 10. Gust noise, field forces and displacement-field updates as definitions (WG-6755)

The blocks below restate sections 3, 4, 6 and 7 for the step (`solver.md` section 12). Notation as in section 8.

### 10.1 Gust noise

The lattice value of section 3.1 reads the component stream `seed.derive(S, "wind.gust.c")`, the key of the four wrapping products (`as u64` of a negative integer is its two's complement, `x + 2^64`), and `draw_unit_f64`. The fade, the floor, the octave weights `0.5^o` (exact powers of two) and the octave sum are those of sections 3.2 and 3.3, summed in ascending order of `o`. The corners are numbered `K = 0..15` with the offset of dimension x the lowest bit of `K`, then y, z, t.

**The interpolation (ADR-1167 decision 1, REQ-PHY-071).** Section 3.2 fixes the order "dimension x innermost, then y, z, t" and does not give the form of one step. The form is the nested linear interpolation `lerp(a, b, u) = a + (b - a) * u` (one subtraction, one multiplication, one addition), applied in four rounds: round 1 combines the corner pairs `(2i, 2i + 1)` with `u_x` (eight values), round 2 the pairs of the result with `u_y` (four), round 3 with `u_z` (two) and round 4 with `u_t` (one). Each round is `forces.lerp_pairs`. At `u = 0` a step returns `a` exactly (`(b - a) * 0 = 0` for finite values); at `u = 1` it returns `a + (b - a)`, which equals `b` within one rounding of `|b|`, so the corner value is reproduced within `4e-16` for values in `[-1, 1]`.

```noema forces.gust
def forces.fade :: f64 -> f64.
forces.fade(F) := ((F * F) * F) * ((F * ((6.0 * F) - 15.0)) + 10.0).

def forces.u64_of :: int -> int.
forces.u64_of(I) := ( I < 0 -> I + 18446744073709551616 ; I ).

def forces.wrap_mul :: int -> int -> int.
forces.wrap_mul(I, K) := (forces.u64_of(I) * K) rem 18446744073709551616.

def forces.lattice_key :: int -> int -> int -> int -> u64.
forces.lattice_key(Ix, Iy, Iz, It) :=
    ((forces.wrap_mul(Ix, 0x9E3779B97F4A7C15) xor forces.wrap_mul(Iy, 0xC2B2AE3D27D4EB4F)) xor forces.wrap_mul(Iz, 0x165667B19E3779F9)) xor forces.wrap_mul(It, 0x27D4EB2F165667C5).

def forces.stream :: seed -> int -> seed.
forces.stream(Sd, C) :=
    ( C == 0 -> seed.derive(Sd, "wind.gust.x")
    ; C == 1 -> seed.derive(Sd, "wind.gust.y")
    ; seed.derive(Sd, "wind.gust.z") ).

def forces.lattice :: seed -> int -> int -> int -> int -> int -> f64.
forces.lattice(Sd, C, Ix, Iy, Iz, It) :=
    (2.0 * draw_unit_f64(forces.stream(Sd, C), forces.lattice_key(Ix, Iy, Iz, It))) - 1.0.

def forces.corner :: seed -> int -> int -> int -> int -> int -> int -> f64.
forces.corner(Sd, C, Ix, Iy, Iz, It, K) :=
    forces.lattice(Sd, C, Ix + (K rem 2), Iy + ((K / 2) rem 2), Iz + ((K / 4) rem 2), It + (K / 8)).

def forces.lerp :: f64 -> f64 -> f64 -> f64.
forces.lerp(A, B, U) := A + ((B - A) * U).

def forces.lerp_pairs :: array(f64) -> f64 -> array(f64).
forces.lerp_pairs(C, U) := array.tabulate(array.len(C) / 2, I, forces.lerp(array.at(C, 2 * I), array.at(C, (2 * I) + 1), U)).

def forces.interpolate :: array(f64) -> f64 -> f64 -> f64 -> f64 -> f64.
forces.interpolate(C, Ux, Uy, Uz, Ut) :=
    array.at(forces.lerp_pairs(forces.lerp_pairs(forces.lerp_pairs(forces.lerp_pairs(C, Ux), Uy), Uz), Ut), 0).

def forces.noise4 :: seed -> int -> f64 -> f64 -> f64 -> f64 -> f64.
forces.noise4(Sd, C, X, Y, Z, T) :=
    Ix is math.floor_to_i64(X),
    Iy is math.floor_to_i64(Y),
    Iz is math.floor_to_i64(Z),
    It is math.floor_to_i64(T),
    forces.interpolate(array.tabulate(16, K, forces.corner(Sd, C, Ix, Iy, Iz, It, K)),
        forces.fade(X - math.floor(X)), forces.fade(Y - math.floor(Y)), forces.fade(Z - math.floor(Z)), forces.fade(T - math.floor(T))).

def forces.octave_weight :: int -> f64.
forces.octave_weight(O) := 1.0 / math.pow2(O).

def forces.octave_term :: seed -> int -> v3 -> f64 -> f64 -> f64 -> int -> f64.
forces.octave_term(Sd, C, P, T, Scale, Freq, O) :=
    Sp is Scale * forces.octave_weight(O),
    forces.octave_weight(O) * forces.noise4(Sd, C, x(P) / Sp, y(P) / Sp, z(P) / Sp, (T * Freq) * math.pow2(O)).

def forces.octave_add :: seed -> int -> v3 -> f64 -> f64 -> f64 -> f64 -> int -> f64.
forces.octave_add(Sd, C, P, T, Scale, Freq, Acc, O) := Acc + forces.octave_term(Sd, C, P, T, Scale, Freq, O).

def forces.weight_add :: f64 -> int -> f64.
forces.weight_add(Acc, O) := Acc + forces.octave_weight(O).

def forces.gust_component :: wind_field -> int -> v3 -> f64 -> f64.
forces.gust_component(W, C, P, T) :=
    G is gust(W),
    array.fold(forces.octave_add(seed(W), C, P, T, spatial_scale(G), frequency(G)), 0.0, array.range(0, octaves(G)))
      / array.fold(forces.weight_add, 0.0, array.range(0, octaves(G))).

def forces.wind_velocity :: wind_field -> v3 -> f64 -> v3.
forces.wind_velocity(W, P, T) :=
    v3.add(base_velocity(W),
           v3.make(amplitude(gust(W)) * forces.gust_component(W, 0, P, T),
                   amplitude(gust(W)) * forces.gust_component(W, 1, P, T),
                   amplitude(gust(W)) * forces.gust_component(W, 2, P, T))).
```

`t` is `forces.substep_time(N, J, Substeps, StepRate) = (n + j / substeps) / step_rate` (section 3.4), each operation one binary64 operation.

```noema forces.time
def forces.substep_time :: u64 -> u32 -> u32 -> u32 -> f64.
forces.substep_time(N, J, Substeps, StepRate) :=
    (f64.from_int(N) + (f64.from_int(J) / f64.from_int(Substeps))) / f64.from_int(StepRate).
```

### 10.2 Forces on one entity

The force of one field on an entity of mass `m`, gravity scale `s`, drag area `A` (section 4: `PhysicsBody::drag_area` for a body, `π · r²` for a particle, `math.pi * (r * r)`; ledger WG-6755, row F2), at position `x` with velocity `v` at time `t`. A `LinearDrag` field has no explicit force: it is the implicit division of `solver.md` section 2 step 3. A `Wind` field with `bounds = Some(b)` acts only where `b.min <= x <= b.max` componentwise, boundaries included.

```noema forces.field
def forces.in_aabb :: aabb3 -> v3 -> bool.
forces.in_aabb(B, P) :=
    case(B, [ Aabb3(Lo, Hi) => x(Lo) =< x(P) and x(P) =< x(Hi) and y(Lo) =< y(P) and y(P) =< y(Hi) and z(Lo) =< z(P) and z(P) =< z(Hi) ]).

def forces.wind_acts :: wind_field -> v3 -> bool.
forces.wind_acts(W, P) := case(bounds(W), [ None() => true, Some(B) => forces.in_aabb(B, P) ]).

def forces.wind_force :: wind_field -> f64 -> v3 -> v3 -> f64 -> v3.
forces.wind_force(W, A, P, V, Tm) :=
    Rel is v3.sub(forces.wind_velocity(W, P, Tm), V),
    K is ((((0.5 * air_density(W)) * drag_coefficient(W)) * A) * f64.sqrt(v3.dot(Rel, Rel))),
    ( forces.wind_acts(W, P) -> v3.scale(Rel, K) ; v3.zero ).

def forces.field_force :: f64 -> f64 -> f64 -> v3 -> v3 -> f64 -> force_field -> v3.
forces.field_force(M, Sc, A, P, V, Tm, F) :=
    case(F, [ Gravity(G) => solver.gravity_force(G, M, Sc),
              Wind(W) => forces.wind_force(W, A, P, V, Tm),
              LinearDrag(_) => v3.zero ]).

def forces.particle_area :: f64 -> f64.
forces.particle_area(R) := math.pi * (R * R).
```

### 10.3 Vegetation field update

One cell per substep (section 6). `W_c` is the sum, from the zero vector and in field-list order, of the wind velocity `W(cell centre, t)` of every `Wind` field restricted to its x and z components (the specification names one `W`, a configuration may hold none or several: ledger WG-6755, row F3). `AabbLo` and `AabbHi` are the world box of a solid collider (margin zero) whose y range overlaps `[0, blade_height]`, and `Boxes` lists those in collider index order. `gain_k` and `unit_dir_k` are as stated; the clamp sets the component of `v` along the clamped `d` to zero as `v - dhat * (v . dhat)` with `dhat = d / |d|` (row F4).

```noema forces.vegetation
def forces.v2 :: f64 -> f64 -> vec2.
forces.v2(X, Y) := Vec2(X, Y).

def forces.wind_xz :: array(force_field) -> v3 -> f64 -> vec2.
forces.wind_xz(Fields, P, T) :=
    W is array.fold(forces.wind_sum(P, T), v3.zero, Fields),
    forces.v2(x(W), z(W)).

def forces.wind_sum :: v3 -> f64 -> v3 -> force_field -> v3.
forces.wind_sum(P, T, Acc, F) := case(F, [ Gravity(_) => Acc, LinearDrag(_) => Acc, Wind(W) => v3.add(Acc, forces.wind_velocity(W, P, T)) ]).

def forces.rect_dist :: f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> f64.
forces.rect_dist(Cx, Cz, MinX, MinZ, MaxX, MaxZ) :=
    Dx is solver.fmax(solver.fmax(0.0, MinX - Cx), Cx - MaxX),
    Dz is solver.fmax(solver.fmax(0.0, MinZ - Cz), Cz - MaxZ),
    f64.sqrt((Dx * Dx) + (Dz * Dz)).

def forces.push_one :: vegetation_params -> f64 -> f64 -> pair(v3, v3) -> vec2.
forces.push_one(Pr, Cx, Cz, Box) :=
    Lo is fst(Box),
    Hi is snd(Box),
    Dist is forces.rect_dist(Cx, Cz, x(Lo), z(Lo), x(Hi), z(Hi)),
    Gain is push_gain(Pr) * solver.fmax(0.0, 1.0 - (Dist / push_radius(Pr))),
    Rx is Cx - ((x(Lo) + x(Hi)) / 2.0),
    Rz is Cz - ((z(Lo) + z(Hi)) / 2.0),
    L is f64.sqrt((Rx * Rx) + (Rz * Rz)),
    ( L == 0.0 -> forces.v2(Gain * 1.0, Gain * 0.0) ; forces.v2(Gain * (Rx / L), Gain * (Rz / L)) ).

def forces.vec2_add :: vec2 -> vec2 -> vec2.
forces.vec2_add(A, B) := forces.v2(x(A) + x(B), y(A) + y(B)).

def forces.push_sum :: vegetation_params -> f64 -> f64 -> array(pair(v3, v3)) -> vec2.
forces.push_sum(Pr, Cx, Cz, Boxes) :=
    array.fold(forces.vec2_add, forces.v2(0.0, 0.0), array.map(forces.push_one(Pr, Cx, Cz), Boxes)).

def forces.blade_clamp :: f64 -> vec2 -> vec2 -> pair(vec2, vec2).
forces.blade_clamp(Max, D, V) :=
    L is f64.sqrt((x(D) * x(D)) + (y(D) * y(D))),
    ( L > Max
      -> Dn is forces.v2(x(D) * (Max / L), y(D) * (Max / L)),
         Ln is f64.sqrt((x(Dn) * x(Dn)) + (y(Dn) * y(Dn))),
         Hx is x(Dn) / Ln,
         Hy is y(Dn) / Ln,
         Dot is (x(V) * Hx) + (y(V) * Hy),
         ( Dn, forces.v2(x(V) - (Hx * Dot), y(V) - (Hy * Dot)) )
      ; ( D, V ) ).

def forces.vegetation_cell :: vegetation_params -> f64 -> vec2 -> vec2 -> vec2 -> vec2 -> pair(vec2, vec2).
forces.vegetation_cell(Pr, H, D, V, Wc, Push) :=
    Dw is forces.v2(wind_response(Pr) * x(Wc), wind_response(Pr) * y(Wc)),
    Ax is ((-stiffness(Pr)) * (x(D) - x(Dw))) - (damping(Pr) * x(V)) + x(Push),
    Ay is ((-stiffness(Pr)) * (y(D) - y(Dw))) - (damping(Pr) * y(V)) + y(Push),
    V1 is forces.v2(x(V) + (H * Ax), y(V) + (H * Ay)),
    D1 is forces.v2(x(D) + (H * x(V1)), y(D) + (H * y(V1))),
    forces.blade_clamp(max_displacement(Pr), D1, V1).
```

### 10.4 Water field update

One cell per substep (section 7), from the arrays of the substep's start: `lap` is `(((eta[i+1] + eta[i-1]) + eta[j+1]) + eta[j-1] - 4 * eta[i,j]) / dx^2`, left to right, a missing neighbour replaced by the cell's own value.

```noema forces.water
def forces.eta_at :: array(f64) -> int -> int -> int -> int -> int -> int -> f64.
forces.eta_at(Eta, Nx, Nz, Ix, Iz, Cx, Cz) :=
    ( Ix < 0 or Ix >= Nx or Iz < 0 or Iz >= Nz
      -> array.at(Eta, (Cz * Nx) + Cx)
      ; array.at(Eta, (Iz * Nx) + Ix) ).

def forces.water_cell :: water_params -> f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> pair(f64, f64).
forces.water_cell(Pr, H, Dx, Left, Right, Down, Up, Centre, Vel) :=
    Lap is ((((Right + Left) + Up) + Down) - (4.0 * Centre)) / (Dx * Dx),
    A is ((wave_speed(Pr) * wave_speed(Pr)) * Lap) - (damping(Pr) * Vel),
    V1 is Vel + (H * A),
    ( Centre + (H * V1), V1 ).
```
