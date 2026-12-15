# Dimensionality, coordinates and units

Owner: PHY. Decision: ADR-0600. Requirements: REQ-PHY-001, REQ-PHY-002, REQ-PHY-003.

## 1. Simulation dimension

The simulation is **full three-dimensional**. Every body, particle, collider and constraint anchor is a point
or frame in world space as defined by contracts §7.2: origin at the scene origin, +X right, +Y up, +Z toward the
viewer, ground plane XZ at Y = 0, right-handed. Positions and velocities are `Vec3` (GEO) with `f64` components.

The 2.5D character of the output is a property of the render projection (contracts §7.3, REN), not of the
simulation. The simulation never reads the projection.

### 1.1 Why not a constrained two-dimensional simulation

| Option | Result for the brief's models |
|---|---|
| Two-dimensional in XY or XZ | Cannot represent a branch falling or swinging out of the picture plane, a hanging vine that swings toward the viewer, or a character collider that passes in front of a bush. Depth is needed for occlusion (brief section 13) and the renderer already has depth. |
| Full 3D with 2D authoring variants (chosen) | One solver, one collision pipeline, one data model. 2D colliders are a restricted authoring form that occupies a plane and is extruded (§2). |

Full 3D costs three components per particle instead of two. Per-particle dynamic state is 24 bytes of position
plus 24 bytes of velocity at `f64`, the size used in `performance.md` §2 and `recording-modes.md` §3.

## 2. 2D-on-XZ authoring variants

Brief section 11 asks for circle, capsule, box and convex polygon colliders "in 2D-on-XZ and 3D variants". Both
are one `ColliderShape` enum (`colliders.md` §1). A 2D-on-XZ shape is a shape whose extent along Y is either zero
or declared explicitly by `y_min` and `y_max`; the authoring rules are:

| Brief form | Shape variant | Rule |
|---|---|---|
| Circle on XZ | `Cylinder { radius, half_height }` | Extruded along Y. `half_height = 0` is a flat disc; the disc is still a volume of zero height, which PHY treats as a valid thin collider. |
| Capsule on XZ | `Capsule { a, b, radius }` | `a.y == b.y`. |
| Box on XZ | `Prism` with four vertices | Vertices given in XZ, `y_min < y_max`. |
| Convex polygon on XZ | `Prism { vertices, y_min, y_max }` | Vertices in XZ, convex, counter-clockwise seen from +Y, at least three and at most 32 vertices. |
| 3D variants | `Sphere`, `Capsule` (any axis), `Box` (oriented), `Cylinder` (axis +Y in local space), `Prism` | No extra rule. |

Validation of 2D-on-XZ rules is `err:physics.collider_invalid_shape` (`errors.md`).

## 3. Units

| Quantity | Unit | Rust type | Notes |
|---|---|---|---|
| Length, position | metre | `f64` | Contracts §7.1. |
| Velocity | metre per second | `f64` / `Vec3` | |
| Acceleration | metre per second squared | `f64` / `Vec3` | |
| Mass | kilogram | `f64` | `> 0` for dynamic bodies. |
| Density | kilogram per cubic metre | `f64` | `PhysicalMaterial::density`. |
| Young's modulus | pascal | `f64` | `PhysicalMaterial::youngs_modulus`. |
| Force | newton | `f64` | |
| Stiffness | newton per metre | `f64` | Spring stiffness only. |
| Compliance `alpha` | metre per newton | `f64` | Inverse stiffness of a constraint (`constraints.md`). |
| Linear damping rate | per second | `f64` | |
| Angle | radian | `f64` | Contracts §7.1. |
| Angular velocity | radian per second | `f64` / `Vec3` | |
| Inertia | kilogram metre squared | `f64` / `Mat3` (GEO) | |
| Time | second; the step index `n` has time `n / step_rate` | `u64` step, `u32` rate | Contracts §7.1 and §8. |
| Wind speed | metre per second | `f64` | |
| Air density | kilogram per cubic metre | `f64` | Default `1.225`. |

### 3.1 Time base

- `step_rate: u32` is the number of fixed steps per second. Default `120`. Allowed range `30..=1000`.
- `substeps: u32` is the number of solver substeps per step. Default `4`. Allowed range `1..=16`.
- `h = 1.0 / (step_rate as f64 * substeps as f64)` is the substep length, computed once when `SimConfig` is
  created. It is the only timestep value; there is no variable `dt` anywhere in PHY (REQ-PHY-011).
- Simulation time never reads a clock. The time of step `n` is `n as f64 / step_rate as f64`, which is correctly
  rounded and therefore reproducible (contracts §10.2).

```noema units.time_base
def units.substep_length :: u32 -> u32 -> f64.
units.substep_length(StepRate, Substeps) := 1.0 / (f64.from_int(StepRate) * f64.from_int(Substeps)).

def units.step_time :: u32 -> f64.
units.step_time(StepRate) := 1.0 / f64.from_int(StepRate).

def units.time_of_step :: u64 -> u32 -> f64.
units.time_of_step(N, StepRate) := f64.from_int(N) / f64.from_int(StepRate).
```

`f64.from_int` is the exact conversion of an integer below `2^53` (`determinism.md` §2 rule 5). The product `step_rate · substeps` is formed in `f64` as the text writes it (`step_rate as f64 * substeps as f64`).

def units.time_of_step :: u64 -> u32 -> f64.
units.time_of_step(N, StepRate) := f64.from_int(N) / f64.from_int(StepRate).
```

`f64.from_int` is the exact conversion of an integer below `2^53` (`determinism.md` §2 rule 5). The product `step_rate · substeps` is formed in `f64` as the text writes it (`step_rate as f64 * substeps as f64`).

### 3.2 Constants

| Name | Value | Meaning |
|---|---|---|
| `PHY_GRAVITY_Y` | `-9.81` m/s² | Default gravity, applied along -Y. |
| `PHY_DEFAULT_STEP_RATE` | `120` | Steps per second. |
| `PHY_DEFAULT_SUBSTEPS` | `4` | Substeps per step. |
| `PHY_DEFAULT_ITERATIONS` | `1` | Solver iterations per substep. |
| `PHY_AIR_DENSITY` | `1.225` kg/m³ | Default air density for quadratic drag. |

Gravity is given in `ForceField::Gravity` (`forces-fields.md` §2), not hard-coded; `PHY_GRAVITY_Y` is only the
default value of that field.
