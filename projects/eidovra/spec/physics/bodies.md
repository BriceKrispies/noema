# Bodies: PhysicsBody and its kinds

Owner: PHY. Requirements: REQ-PHY-004, REQ-PHY-005. Storage: `Component::PhysicsBody` (DATA, at most one per node,
`data-model/components.md`). Colliders and constraints are separate components (`colliders.md`, `constraints.md`).

## 1. Component payload

### type:PhysicsBody — Physical parameters of one node

- **Owner:** PHY

```rust
/// Payload of `Component::PhysicsBody`. Stored on a node; the node's world transform (DATA) is the initial
/// placement. Every field is validated by `physics.body_set` (`commands.md`) before storage.
#[derive(Clone, Debug, PartialEq)]
pub struct PhysicsBody {
    pub motion: MotionType,
    pub kind: BodyKind,
    pub mass: MassSpec,
    pub material: PhysicalMaterial,      // default material of colliders of this body without their own
    pub gravity_scale: f64,              // dimensionless, in [0, 4]; multiplies the gravity force field of every particle or rigid body of this body (`forces-fields.md` §4)
    pub linear_damping: f64,             // 1/s, in [0, 100]; `solver.md` §4 applies it to velocity
    pub angular_damping: f64,            // 1/s, in [0, 100]
    pub drag_area: f64,                  // m^2, in (0, 1e4]; reference area for wind drag (`forces-fields.md` §4)
}
```

- **Field rules:** `gravity_scale`, `linear_damping`, `angular_damping`, `drag_area` must be finite and inside the
  stated ranges, else `err:physics.invalid_parameter` with `path` naming the field.
- **Default:** `gravity_scale = 1.0`, `linear_damping = 0.0`, `angular_damping = 0.0`, `drag_area` = π · r² where r
  is the largest collider radius of the body (sphere radius, capsule radius, or half of the largest cross-section
  extent of other shapes), computed at `physics.body_set` time and stored explicitly.

### type:MotionType — How a body is driven

- **Owner:** PHY

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MotionType {
    /// Integrated by the solver under forces and constraints. Requires `MassSpec` > 0.
    Dynamic,
    /// Pose set by `SimInput::SetColliderTarget` (`sim-state.md` §4.2 step 4, §5) and held until the next such input, not by the
    /// solver. Infinite mass to the solver. A `Driven` root (§3.4) is a kinematic particle with its own input.
    Kinematic,
    /// Never moves. Infinite mass. Used by `Anchored` bodies and by ground colliders.
    Static,
}
```

### type:MassSpec — How the mass of a body is set

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum MassSpec {
    /// Mass in kilograms, `0 < mass <= MAX_BODY_MASS` (sim-state.md §8).
    Explicit { kilograms: f64 },
    /// Mass = `material.density` x total collider volume (§4). Requires at least one finite-volume collider.
    FromDensity,
}
```

## 2. Body kinds

### type:BodyKind — What simulated structure a body is

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum BodyKind {
    /// One rigid body: the node's position and orientation, inertia from its colliders (§4).
    Rigid,
    /// The bones under `root` (RIG `Bone`, all descendants) each become one rigid body. Consecutive bones are joined
    /// by a `Hinge` constraint whose limits come from the bone's RIG `JointLimit`. Every bone needs a `Collider`
    /// that names it (err:physics.articulated_missing_collider otherwise).
    Articulated { root: Id<Bone> },
    /// A chain of particles with distance and bending constraints. Bending is required.
    BeamChain(ChainSpec),
    /// A chain of particles with distance constraints. Bending is optional (hair, vines, tails).
    ParticleChain(ChainSpec),
    /// The vertices of the node's `Geometry` mesh become particles; edges become distance constraints and
    /// interior edges of triangle pairs become dihedral (bending) constraints.
    DeformableMesh(DeformableSpec),
    /// A static body whose `pins` are attachment points for other bodies' `Anchor` constraints (§5).
    Anchored { pins: Vec<PinSpec> },
}
```

### type:ChainSpec — Parameters of a particle chain

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct ChainSpec {
    pub source: ChainSource,
    pub particle_mass: f64,                 // kg per particle, in (0, MAX_BODY_MASS]
    pub radius: ChainValues,                // m, each in [MIN_RADIUS, 1.0]; collision and wind-drag radius of each particle. `PerElement` has length `n` (one per particle)
    pub stretch_compliance: Option<ChainValues>, // m/N, each finite and `>= 0`; `PerElement` has length `n - 1` (one per segment). None: derived from the material (§6.1)
    pub bending_compliance: Option<ChainValues>, // m/N, each finite and `> 0`, for the `Bending` constraints (§6.1); `PerElement` has length `n - 2` (one per interior particle). None: derived from the material for BeamChain, absent for ParticleChain
    pub root: RootSpec,
}

#[derive(Clone, Debug, PartialEq)]
pub enum ChainSource {
    /// RIG bones in parent-to-child order; each consecutive pair is one segment. Particle `i` sits at the head of
    /// bone `i`; the last particle sits at the tail of the last bone. Bones must form a chain (each is the child of the previous).
    Bones(Vec<Id<Bone>>),
    /// Points of a polyline in node-local space (GEO `Polyline`), at least 2 points, consecutive points distinct.
    Polyline(Polyline3),
}

#[derive(Clone, Debug, PartialEq)]
pub enum RootSpec {
    /// The first particle is not constrained.
    Free,
    /// The first particle is held at its initial position by an `Anchor` constraint with compliance 0 and no break force.
    /// The pin is unbreakable; a breakable attachment is an authored `Anchor` (`models.md` §9.1).
    Pinned,
    /// The first particle is kinematic. Its position each step is the `SetDriverTarget` input of its body (§3.4).
    /// `bone` names the RIG bone the caller evaluates; it must be a bone of the asset (`err:physics.bone_not_found`).
    Driven { bone: Id<Bone> },
}
```

- **Per-element values (ADR-0289):** `ChainValues` (below) is `Uniform(v)` (the value applies to every element) or `PerElement(values)`.
  For a chain of `n` particles and `N = n - 1` segments, `radius` has `n = N + 1` entries (particle `i` has `radius[i]`), `stretch_compliance` has `N`
  entries (segment `i` joins particles `i` and `i + 1`) and `bending_compliance` has `N - 1 = n - 2` entries (entry `j - 1` belongs to the interior
  particle `j`, for `1 <= j <= n - 2`). An entry list of any other length is refused with `err:physics.invalid_parameter` and `path` `radius`,
  `stretch_compliance` or `bending_compliance`. Stretch compliance of a segment may be `0` (a hard segment, INV-PHY-004). The collision
  proxy and the wind-drag radius of particle `i` is its own `radius[i]` (`colliders.md` §2, particle proxies). The Distance constraint of `constraints.md` §3.1 accepts
  `rest = 0` (a junction of two coincident particles), so a chain builder or a `ConstraintKind::Distance` authored by GRM at a branch point is valid.
- **Segments:** a chain of `n` particles has `n - 1` segments. `n` is between 2 and `MAX_CHAIN_PARTICLES` (`sim-state.md` §8).
- **Rest lengths:** the rest length of segment `i` is the distance between particles `i` and `i+1` at build time.
  Zero-length segments are rejected (err:physics.degenerate_chain).

### type:ChainValues — One value or one value per element

- **Owner:** PHY

```rust
/// One value for the whole chain, or one value per element (ADR-0289). Grammar chains (GRM) emit `PerElement`.
#[derive(Clone, Debug, PartialEq)]
pub enum ChainValues {
    Uniform(f64),
    PerElement(Vec<f64>),
}
```

The length and range rules are those of the per-element bullet of `ChainSpec` above and of §7.

### type:DeformableSpec — Parameters of a deformable mesh body

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct DeformableSpec {
    pub pins: Vec<PinSpec>,                 // vertices held by Anchor constraints (`PinSpec::Vertex` only), in ascending vertex order; see sim-state.md §4.2 step 7
    pub stretch_compliance: Option<f64>,    // m/N; None: derived from the material per edge (§6.1)
    pub bending_compliance: Option<f64>,    // rad/(N m); None: no dihedral constraints
    pub total_mass: f64,                    // kg, in (0, MAX_BODY_MASS]; split equally over vertices
}

#[derive(Clone, Debug, PartialEq)]
pub enum PinSpec {
    /// Index of a vertex of the node's `Geometry` mesh (GEO `Mesh3`), `< vertex_count`.
    Vertex(u32),
    /// A fixed point in node-local space. On an `Anchored` body it is an attachment point; on a `DeformableMesh` it is refused,
    /// because no particle sits there (`err:physics.invalid_parameter`, `path` `pins[k]`).
    Point { local: Vec3 },
}
```

## 3. Particle and rigid state, and how each kind becomes simulation entities

Every body kind compiles, when the simulation is built (`sim-state.md` §4), into the entities below. The compile
rules are part of the contract: an implementer must produce the same entity counts and orders.

| Kind | Rigid bodies | Particles | Constraints generated |
|---|---|---|---|
| `Rigid` | 1 | 0 | none (contacts only) |
| `Articulated` | one per bone in the subtree | 0 | per non-root bone, the joint of the table of §5: one `Hinge` (`Hinge`, `Fixed`), one `Ball` plus one `ConeTwist` (`Ball`), or one `Ball` (`Free`) |
| `BeamChain` | 0 | `n` | `Distance` per segment; `Bending` per interior particle triple; `Anchor` if `Pinned` |
| `ParticleChain` | 0 | `n` | `Distance` per segment; `Bending` per triple if `bending_compliance` is set; `Anchor` if `Pinned` |
| `DeformableMesh` | 0 | one per vertex | `Distance` per unique edge; `Dihedral` per interior edge; `Anchor` per pin |
| `Anchored` | 1, `Static` | 0 | none; pins are read by other bodies' `Anchor` constraints |

### 3.1 Particle state

```rust
/// Dynamic state of one particle. Lives in `SimState` (sim-state.md §2).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ParticleState {
    pub position: Vec3,      // world metres
    pub velocity: Vec3,      // metres per second
    pub inv_mass: f64,       // 1/kg; 0.0 for kinematic or pinned particles
    pub radius: f64,         // m
}
```

### 3.2 Rigid state

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RigidState {
    pub position: Vec3,        // centre of mass, world metres
    pub orientation: Quat,     // unit quaternion (GEO `Quat`), world from body
    pub velocity: Vec3,        // m/s
    pub angular_velocity: Vec3, // rad/s, world frame
    pub inv_mass: f64,         // 1/kg; 0.0 for Kinematic and Static
    pub inv_inertia_body: Vec3, // diagonal of the inverse inertia tensor in body frame, 1/(kg m^2); 0.0 components allowed
}
```

- The inverse inertia tensor in world space is `R · diag(inv_inertia_body) · Rᵀ` where `R` is the rotation matrix of
  `orientation`. Inertia is diagonal in the body frame by construction because the body frame is the principal frame
  computed once at build time (`bodies.md` §4.2 rule 3).
- **Kinematic rigid bodies.** The pose of a `Kinematic` body changes only at step 1, by its `SetColliderTarget` input (`sim-state.md` §5),
  and it is held between inputs. In a step with such an input, `velocity = (p_new − p_old) / step_time` and `angular_velocity` is the
  rotation vector of `q_new · conj(q_old)` divided by `step_time`; the rotation vector of a unit quaternion `(w, v)` is taken with `w >= 0`
  (negate both parts first if `w < 0`) and equals `2 · atan2(|v|, w) · v / |v|`, or zero when `v = 0`. In a step without an input both are
  zero. `step_time = 1 / step_rate`. `p_old` and `q_old` are the pose at the end of the previous step. A `Driven` root uses the same rule
  with its particle (§3.4).

```noema bodies.kinematic_velocity
def bodies.rotation_vector :: quat -> v3.
bodies.rotation_vector(Q) :=
    Q1 is ( quat.w(Q) < 0.0 -> quat.neg(Q) ; Q ),
    V is quat.vec(Q1),
    L is f64.sqrt(v3.dot(V, V)),
    ( L == 0.0 -> v3.zero() ; v3.div(v3.scale(V, 2.0 * math.atan2(L, quat.w(Q1))), L) ).

def bodies.kinematic_velocity :: v3 -> v3 -> f64 -> v3.
bodies.kinematic_velocity(PNew, POld, StepTime) := v3.div(v3.sub(PNew, POld), StepTime).

def bodies.kinematic_angular_velocity :: quat -> quat -> f64 -> v3.
bodies.kinematic_angular_velocity(QNew, QOld, StepTime) :=
    v3.div(bodies.rotation_vector(quat.mul(QNew, quat.conj(QOld))), StepTime).
```

Both functions return the zero vector in a step without a `SetColliderTarget` input. `StepTime` is `units.step_time` (`dimensionality-units.md` §3.1); `v3.zero()` is the vector `(0.0, 0.0, 0.0)`. In `bodies.rotation_vector`, `L` is `f64.sqrt(v3.dot(V, V))` with the dot product `(x·x + y·y) + z·z`, the components taken in the order x, y, z; `L == 0.0` is the exact zero vector of the text (`v = 0`).

### 3.3 Anchored pins

- A pin on an `Anchored` body is a world point `anchored.transform ∘ local`. The `Anchor` constraint of a child
  measures its distance to this point; the point never moves unless the `Anchored` body is `Kinematic`.

### 3.4 Driven roots

- A `Driven` root is kinematic. Its target position for a step is the latest `SetDriverTarget` input for its particle
  (`sim-state.md` §5, `BodyRef`). Until the first such input it stays at its build position. The caller (animation or RIG
  evaluation, outside PHY) produces these inputs. Replayed and baked runs use the inputs recorded with the run
  (`recording-modes.md` §2), so PHY never evaluates a RIG pose. Its velocity is `(new − old) / step_time`, where
  `step_time = 1 / step_rate`; this is a pure function of the recorded inputs.

### 3.5 Placement of rigid bodies and bones

Every body frame is fixed at build, so the placement of each collider is a function of the node data and nothing else.

- **Rigid and Anchored nodes.** Let `W` be `NodePhysics::world` (unit scale; a body-bearing node with another scale is refused, `sim-state.md` §4.1).
  Let `N = (c, P)` be the body frame in node space: `c` the centre of mass of §4.2 step 2 and `P` the principal rotation of §4.2 rule 3.
  The body transform in world is `B = W ∘ N`, that is `B.translation = W.translation + W.rotation · c` and `B.rotation = W.rotation · P`.
  The build sets `RigidState::position = B.translation` and `RigidState::orientation = B.rotation`. Each collider of the body stores
  `ColliderState::local = N⁻¹ ∘ Collider::local` (body space) and is placed at `B ∘ local` in every step.
- **Articulated bones.** A bone `b` has the rest frame `(RestBone::head, RestBone::rest)` in world. Let `N_b = (c_b, P_b)` in bone-local
  coordinates, where `c_b` and `P_b` are the centre of mass and principal rotation of the colliders that name `b` (§4.2 applied to them).
  The body transform is `B_b = (head + rest · c_b, rest · P_b)`, the stored collider local is `N_b⁻¹ ∘ Collider::local`, and the joint
  frames of §5 are those of `P_b`.
- **Accuracy.** For a body with one collider, `c` is set to that collider's centroid directly, without the mass-weighted sum of §4.2
  step 2 (which can round). For a collider whose `local.translation` is its centroid, `(N⁻¹ ∘ local).translation` is exactly zero, so the
  placed centre `B.translation + B.rotation · (N⁻¹ ∘ local).translation` equals `W(local.translation)` bit for bit. For several colliders
  the placement agrees with `W ∘ Collider::local` within `1e-12` m.

## 4. Mass, volume and inertia

### 4.1 Volume of a collider

| Shape | Volume (m³) |
|---|---|
| `Sphere { radius }` | `4/3 · π · r³` |
| `Capsule { a, b, radius }` | `π r² L + 4/3 π r³`, `L = |b − a|` |
| `Box { half_extents: (hx, hy, hz) }` | `8 hx hy hz` |
| `Cylinder { radius, half_height }` | `π r² · 2 · half_height` (full height is `2 · half_height`) |
| `Prism { vertices, y_min, y_max }` | `A · (y_max − y_min)`, `A` the polygon area by the shoelace formula |
| `Ellipsoid { radii }` | `4/3 · π · r_x r_y r_z` |
| `ConvexHull { vertices }` | the sum of `|det(a − O, b − O, c − O)| / 6` over the facet triangles of `colliders.md` §1.1, `O` the mean of the vertices |
| `Plane` | infinite; a body with a `Plane` collider and `FromDensity` mass is rejected (err:physics.infinite_volume) |

### 4.2 Mass and inertia of a rigid body

1. `FromDensity`: `m = density · Σ V_c` over colliders `c` of the node. `Explicit`: `m` is given. Each collider's
   share of the mass is `m_c = m · V_c / Σ V_c` (equal shares when `Explicit`).
2. The centre of mass is `Σ m_c · x_c / m`, with `x_c` the collider's centroid in node space (the centre of the
   shape; for a capsule the midpoint of `a` and `b`; for a prism the polygon centroid at mid height).
3. The inertia tensor about the centre of mass is the sum over colliders of each shape's inertia about its own
   centroid, rotated into node space, plus the parallel-axis term `m_c (|d|² I − d dᵀ)` with `d = x_c − x_cm`.
   The tensor is diagonalised once at build time; the eigenvectors define the body frame and `inv_inertia_body`
   holds the reciprocals of the eigenvalues. The eigenvalues are sorted ascending (equal ones by the lower eigenvector index), each
   eigenvector is normalised, and the matrix `P` with these eigenvectors as columns is made a rotation by negating its third column
   when `det P < 0`. `P` is the principal rotation of §3.5. Eigen-decomposition uses the Jacobi method with a fixed sweep count of
   10 and off-diagonal threshold of `1e-14` relative to the trace; it is deterministic because the sweep order is fixed.
4. Principal inertia of primitives (about the centroid, full extents `w`, `h`, `d` for boxes): sphere `2/5 m r²`;
   box `I_x = m (h² + d²)/12`, `I_y = m (w² + d²)/12`, `I_z = m (w² + h²)/12`;
   cylinder about its axis `1/2 m r²` and transverse `m (3 r² + h²)/12` with full height `h`; capsule uses the
   cylinder of length `L` plus two hemispheres, each hemisphere contributing `2/5 m_h r²` about the axis and
   `m_h (2/5 r² + (L/2)²)` transversally, with `m_h` the hemisphere mass; prism uses the fan triangulation of its
   polygon, each triangle contributing the polyhedral mass-property formulas of Eberly (see `references.md` [EBE]).
   Ellipsoid with semi-axes `r_x, r_y, r_z`: `I_x = m (r_y² + r_z²) / 5`, and cyclically. ConvexHull: the polyhedral formulas of
   [EBE] over the facet triangles of `colliders.md` §1.1.
5. A zero inertia component after diagonalisation is an error (err:physics.degenerate_inertia) unless the body is
   `Kinematic` or `Static`, in which case the inverse is set to 0.

Notation of the blocks of this file: `f64` arithmetic follows the float rule of `traceability/mechanical-forms.md` section 2; `v3.*` and `quat.*` are the componentwise or Hamilton operations of GEO, evaluated in the component order x, y, z (w last for a quaternion).

```noema bodies.mass
def bodies.volume_sphere :: f64 -> f64.
bodies.volume_sphere(R) := ((4.0 / 3.0) * math.pi) * ((R * R) * R).

def bodies.volume_box :: f64 -> f64 -> f64 -> f64.
bodies.volume_box(Hx, Hy, Hz) := ((8.0 * Hx) * Hy) * Hz.

def bodies.volume_cylinder :: f64 -> f64 -> f64.
bodies.volume_cylinder(R, HalfHeight) := ((math.pi * (R * R)) * 2.0) * HalfHeight.

def bodies.mass_share :: f64 -> f64 -> f64 -> f64.
bodies.mass_share(M, Vc, VSum) := (M * Vc) / VSum.

def bodies.inertia_sphere :: f64 -> f64 -> f64.
bodies.inertia_sphere(M, R) := ((2.0 / 5.0) * M) * (R * R).

def bodies.inertia_box :: f64 -> f64 -> f64 -> f64 -> v3.
bodies.inertia_box(M, W, H, D) :=
    v3.make((M * ((H * H) + (D * D))) / 12.0,
            (M * ((W * W) + (D * D))) / 12.0,
            (M * ((W * W) + (H * H))) / 12.0).
```

The block restates the volume table of §4.1 for `Sphere`, `Box` and `Cylinder`, the collider share of §4.2 rule 1 and the principal inertia of a sphere and a box of §4.2 rule 4. The text prints these formulas without parentheses (`4/3 · π · r³`, `m (h² + d²)/12`); the block reads each printed formula left to right with `x²` as `x · x` and `r³` as `(r · r) · r`, the quotient `4/3` as the `f64` division `4.0 / 3.0`, and `math.pi` as the binary64 value nearest to π (`0x400921FB54442D18`). The other shapes, the sums over colliders (`Σ V_c`, `Σ m_c · x_c`, each a fixed-tree reduction over the colliders in build order, `determinism.md` section 3 rule 2), the parallel-axis term and the Jacobi diagonalisation are not given clauses.

## 5. Articulated bodies and joints

- An `Articulated` body's bones are the RIG bones in the subtree of `root`, in preorder. If `root` is not a bone of the asset, the build returns `err:physics.bone_not_found`. Each bone's rigid body has inertia computed from the colliders that name the bone (§4.2 applied to those colliders only). The build pose of an articulated body is the RIG rest pose (`RestBone` of `sim-state.md` §4.1), so the zero of every joint limit below is the RIG rest frame (`rigging/data-structures.md` §3.2).
- Each non-root bone `c` with parent `p` produces joint constraints from its RIG `JointLimit` (`rigging/data-structures.md` §3.4), with `a` = the parent rigid body and `b` = the bone's rigid body. The joint point of the pair is the head of `c`, which is the rest point of the joint. Its endpoints are `a.local` = the head of `c` minus the centre of mass of `p`, and `b.local` = the head of `c` minus the centre of mass of `c`, both at rest in body coordinates (`RestBone::head` and the centres of mass of §4.2 at build). The joint axes are bone-local:

  | RIG `JointLimit` | PHY constraints (`constraints.md` §3.3, §3.8, §3.9) |
  |---|---|
  | `Hinge { axis, min, max }` | one `Hinge` with `axis_a = axis_b =` the bone-local axis, `limit = Some((min, max))`, `alpha = 0` |
  | `Ball { swing_y, swing_z, twist_min, twist_max }` | one `Ball` (anchor coincidence) and one `ConeTwist` with `axis` = bone-local X, `y_axis` = bone-local Y, `z_axis` = bone-local Z, and the four parameters unchanged |
  | `Fixed` | one `Hinge` with `limit = Some((0.0, 0.0))` and the bone-local Y axis; the twist lock comes from the limit and the swing lock from the axis alignment |
  | `Free` | one `Ball` only (no rotational limit) |

- Frames: constraints act in body frames, and each body's inertia is diagonal in its principal frame (§4.2 rule 3). At build, the
  fixed rotation `P` between the bone-local frame and the principal frame is applied to every joint axis and every endpoint `local`
  of this section. The same fixed rotation acts on both ends of a joint, so the joint angles of `constraints.md` §3.3 are the bone-local
  angles. The build pose is the RIG rest pose for every bone, so every limit of the table is measured from the rest pose.
- Every constraint named in the table has `break_force = None`. A `Hinge` endpoint and a `Ball` endpoint are rigid bodies (`constraints.md` §3.3, §3.9), so a bone that is a particle (`ChainSource::Bones`) cannot carry a joint of this table.
- The root bone has no joint. Every non-root bone carries exactly one `JointLimit` (`rigging/data-structures.md` REQ-RIG-003), so no default is needed.
- The joint rules are RIG's: PHY reads the limit and the bone frames through `_interfaces.md` and does not redefine them.
## 6. Material-derived compliances

### 6.1 Stretch and bending from Young's modulus

For a segment of rest length `L` made of a circular section of radius `r`:

- Cross-section area `A = π r²`; second moment of area `I = π r⁴ / 4`.
- Stretch compliance (m/N), for a `Distance` constraint: `alpha_stretch = L / (E · A)`. The exponent of `L` is 1, since a
  stretch `ΔL` under force `F` is `F L / (E A)`.
- Bending compliance (m/N), for the `Bending` constraint of `constraints.md` §3.6:
  `alpha_bend = L³ / (2 · E · I)` = `2 · L³ / (π · E · r⁴)`. The exponent of `L` is 3, so the unit is
  `m³ / (Pa · m⁴) = m/N`. Derivation (ADR-0610): the second difference `d = p0 − 2 p1 + p2` of three points spaced `L` along
  a circular arc of constant curvature `κ` has `|d| = L² κ`, so a `Bending` constraint of compliance `alpha` stores
  `½ |d|² / alpha = ½ L⁴ κ² / alpha`. The Euler–Bernoulli energy of the two segments that the triple spans is
  `½ E I κ² · 2L = E I κ² L`. Equating the two energies gives `alpha = L³ / (2 · E · I)`.
- The rotational unit rad/(N·m) belongs to angle-based constraints only: the `Dihedral` constraint of a `DeformableMesh`.

`E = material.youngs_modulus`. For the stretch compliance of segment `i`, `A = π r_i²` with `r_i = (radius[i] + radius[i+1]) / 2`; for the bending
compliance at interior particle `j`, `r = radius[j]` and `L` is the mean of the two adjacent rest lengths. An explicit `*_compliance` entry in the
payload (`Uniform` or `PerElement`, ADR-0289) overrides the derived value for the elements it covers; a grammar chain gives every entry, so PHY derives nothing for it.

For a `DeformableMesh` (a membrane of thickness `t = material.thickness`, default 0.002 m; `forces-fields.md` §1):

- Stretch compliance of edge `e`, with rest length `ℓ_e` and adjacent triangle areas `A_L` and `A_R` (`A_R = 0` on a boundary
  edge): `alpha_stretch = ℓ_e² / (E · t · (A_L + A_R))` (m/N). On a uniform square grid of spacing `s`, each cell split by one
  diagonal into two triangles of area `s² / 2`, the three edge classes have these values: an interior axis-aligned edge (length `s`,
  `A_L + A_R = s²`) has `1 / (E · t)`; an interior diagonal (length `s√2`) has `2 / (E · t)`; a boundary edge (length `s`, `A_R = 0`)
  has `2 / (E · t)`. A uniform grid therefore has two stiffness values, and the single value `1 / (E · t)` holds only on interior
  axis-aligned edges. Every edge uses its own value from this formula, so irregular meshes are never given a constant that does not fit them.
- Bending compliance of every dihedral: `alpha_bend = 1 / (E · t³ / 12)` (rad/(N·m)). This value does not depend on the
  edge geometry; it is a stated approximation of the membrane model (`models.md` §5).

### 6.2 Material-derived damping

- Internal damping of constraints uses `material.damping` (1/s) as the rate of the velocity damping in
  `constraints.md` §5, so that a constraint's relative velocity decays at that rate.

## 7. Validation summary

| Rule | Error |
|---|---|
| `mass` or `total_mass` not finite, `<= 0`, or `> MAX_BODY_MASS` | `err:physics.invalid_parameter` |
| `FromDensity` with an infinite-volume collider | `err:physics.infinite_volume` |
| Zero inertia on a dynamic body after diagonalisation | `err:physics.degenerate_inertia` |
| Chain with fewer than 2 particles, or with a zero-length segment | `err:physics.degenerate_chain` |
| `bending_compliance` present with an entry that is not finite or is `<= 0` (a `BeamChain` with `None` is valid: it derives the value by §6.1) | `err:physics.invalid_parameter` with `path` `bending_compliance` |
| `stretch_compliance` present with an entry that is not finite or is `< 0` (zero is valid, ADR-0289) | `err:physics.invalid_parameter` with `path` `stretch_compliance` |
| `radius` entry outside `[MIN_RADIUS, 1.0]` or not finite | `err:physics.invalid_parameter` with `path` `radius` |
| A `PerElement` list of the wrong length (`radius`: `n`; `stretch_compliance`: `n - 1`; `bending_compliance`: `n - 2`, §2) | `err:physics.invalid_parameter` with `path` of the field |
| `Articulated` bone without a naming collider | `err:physics.articulated_missing_collider` |
| Pin index out of range | `err:physics.invalid_parameter` with `path` `pins[k]` |
| `PinSpec::Point` on a `DeformableMesh`, or two pins that name one vertex | `err:physics.invalid_parameter` with `path` `pins[k]` |
| Body-bearing node whose `NodePhysics::world` scale is not unit | `err:physics.invalid_parameter` with `path` `world` |
| Node already has a `PhysicsBody` in `body_set` | replaced; no error (`commands.md` `physics.body_set`) |
| `FromDensity` body whose colliders all have zero volume (for example a flat disc only) | `err:physics.invalid_parameter` with `path` `mass` |
| `Articulated` root, `Driven` root bone or chain bone (`ChainSource::Bones`) that is not a bone of the asset | `err:physics.bone_not_found` |
