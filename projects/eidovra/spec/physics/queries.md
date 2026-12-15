# Queries: physics.* and sim.*

Owner: PHY (namespaces `physics`, `sim`). Requirements: REQ-PHY-035, REQ-PHY-040, REQ-PHY-041. Queries are answered by
`query(state, request)` (contracts §4) and never change state. Dispatch: `QueryRequest::Physics(PhysicsQuery)` and
`QueryRequest::Sim(SimQuery)` (ARCH `architecture/queries.md`). MCP tools are generated as `physics_describe`, `sim_state`
(one tool per query; ADR-0010).

Queries about the sandbox read the session's `SimSession`. A sandbox query with no session returns `err:sim.not_initialised`.

## 1. Types

### type:PhysicsQuery — Variants of the `physics` query namespace

- **Owner:** PHY

```rust
pub enum PhysicsQuery {
    Describe(DescribeArgs),     // qry:physics.describe
    Check(CheckArgs),           // qry:physics.check
}
```

### type:SimQuery — Variants of the `sim` query namespace

- **Owner:** PHY

```rust
pub enum SimQuery {
    State,                      // qry:sim.state
    Bodies,                     // qry:sim.bodies
    Colliders,                  // qry:sim.colliders
    Body(BodyQueryArgs),        // qry:sim.body
    Contacts,                   // qry:sim.contacts
    Events(EventsArgs),         // qry:sim.events
    Diagnostics,                // qry:sim.diagnostics
    FieldSample(FieldSampleArgs), // qry:sim.field_sample
    Energy,                     // qry:sim.energy
    RecordingInfo(RecordingInfoArgs), // qry:sim.recording_info
    Recordings,                       // qry:sim.recordings
}

/// Result of a `PhysicsQuery`, one variant per query of §2 (`QueryRequest::Physics`).
pub enum PhysicsQueryResult {
    Describe(PhysicalDescription),   // qry:physics.describe
    Check(CheckReport),              // qry:physics.check
}

/// Result of a `SimQuery`, one variant per query of §2 (`QueryRequest::Sim`), in the order of `SimQuery`.
pub enum SimQueryResult {
    State(SimStateSummary),          // qry:sim.state
    Bodies(Vec<BodyView>),           // qry:sim.bodies
    Colliders(Vec<SimColliderEntry>),// qry:sim.colliders
    Body(BodyView),                  // qry:sim.body
    Contacts(Vec<ContactView>),      // qry:sim.contacts
    Events(Vec<TimedEvent>),         // qry:sim.events
    Diagnostics(DiagnosticsView),    // qry:sim.diagnostics
    FieldSample(FieldSample),        // qry:sim.field_sample
    Energy(EnergyReport),            // qry:sim.energy
    RecordingInfo(RecordingInfo),    // qry:sim.recording_info
    Recordings(Vec<RecordingEntry>), // qry:sim.recordings
}

pub struct DescribeArgs { pub project: Id<Project>, pub document: Id<Document>, pub asset: Id<Asset> }
pub struct CheckArgs { pub project: Id<Project>, pub document: Id<Document>, pub asset: Id<Asset>, pub config: SimConfig }
pub struct BodyQueryArgs { pub body: BodyId }                     // the stable id of sandbox-control.md §2, as returned by a viewport hit test
pub struct EventsArgs { pub from_step: u64, pub limit: u32 }           // limit in 1..=MAX_EVENTS_PER_STEP * 64
pub struct FieldSampleArgs { pub field: u32, pub position: Vec2 }     // world XZ
pub struct RecordingInfoArgs { pub recording: ContentHash }
```

### type:SimStateSummary — Result of `qry:sim.state`

- **Owner:** PHY

```rust
pub struct SimStateSummary {
    pub mode: SimRunMode,
    pub recording: bool,
    pub step: u64,
    pub time_seconds: f64,            // step / step_rate, correctly rounded
    pub step_rate: u32,
    pub substeps: u32,
    pub particle_count: u32,
    pub rigid_count: u32,
    pub constraint_alive: u32,
    pub constraint_broken: u32,
    pub collider_count: u32,
    pub pending_inputs: u32,
    pub state_hash: ContentHash,      // determinism.md §4
}
```

### type:BodyView — Result of `qry:sim.body`

- **Owner:** PHY

```rust
pub struct BodyView {
    pub id: BodyId,                  // stable identifier (sandbox-control.md §2)
    pub body: BodyRef,
    pub anchors: Vec<AnchorRef>,     // anchors of this body in AnchorRef order; empty when the body has none (§2, qry:sim.body)
    pub position: Vec3,              // world; particle or centre of mass
    pub orientation: Option<Quat>,   // rigid bodies only
    pub velocity: Vec3,
    pub angular_velocity: Option<Vec3>,
    pub mass: f64,                   // 0.0 for non-dynamic
    pub net_force_last_step: Vec3,   // sum of applied and field forces in the last step (diagnostic; zero before the first step)
    pub constraint_refs: Vec<u32>,   // indices of constraints that name this body, ascending
}
```

### type:ContactView — One contact pair of the last step

- **Owner:** PHY

```rust
pub struct ContactView {
    pub body_a: Option<BodyRef>,    // None for a `Fixed` collider (ADR-1167 decision 5)
    pub body_b: Option<BodyRef>,
    pub normal: Vec3,               // from b to a (colliders.md §4.1)
    pub points: Vec<ContactPointView>,   // at most MAX_CONTACTS_PER_PAIR, manifold order
    pub friction: f64,              // combined static friction (solver.md §5.2)
    pub restitution: f64,           // combined (solver.md §5.3)
}

pub struct ContactPointView { pub position: Vec3, pub separation: f64, pub normal_impulse: f64, pub tangent_impulse: Vec2 }
```

### type:DiagnosticsView — Result of `qry:sim.diagnostics`

- **Owner:** PHY

```rust
pub struct DiagnosticsView {
    pub speed_clamps: u64,
    pub tunnel_risk: u64,
    pub constraint_breaks: u64,
    pub penetration_clipped: u64,
    pub max_speed: f64,
    pub max_substep_displacement: f64,   // largest |v| · h over all bodies at the last substep, m
    pub smallest_radius: f64,            // m; half the smallest thickness of a collider or particle proxy, the threshold for tunnel_risk (solver.md §9.1)
    pub degenerate_projections: u64,     // cumulative; projections skipped by the 1e-12 normalisation rule (solver.md §6, sim-state.md §2)
}
```

### type:FieldSample — Result of `qry:sim.field_sample`

- **Owner:** PHY

```rust
pub enum FieldSample {
    Vegetation { displacement: Vec2, velocity: Vec2 },   // bilinear sample of the cell values (§2.1)
    Water { height: f64, vertical_velocity: f64 },
}
```

### type:EnergyReport — Result of `qry:sim.energy`

- **Owner:** PHY

```rust
pub struct EnergyReport {
    pub kinetic: f64,        // J: sum over dynamic bodies and particles, §2.2
    pub potential: f64,      // J: gravitational potential energy of the dynamic entities, §2.2
    pub elastic: f64,        // J: sum over alive constraints of ½ · alpha · (λ / h²)², §2.2
}
```

### type:RecordingInfo — Result of `qry:sim.recording_info`

- **Owner:** PHY

```rust
pub struct RecordingInfo {
    pub hash: ContentHash,
    pub steps: u64,
    pub input_count: u64,
    pub checkpoint_count: u64,
    pub event_count: u64,
    pub has_frames: bool,
    pub encoded_bytes: u64,      // size of the canonical encoding (§2 of recording-modes.md)
}
```

### type:CheckReport — Result of `qry:physics.check`

- **Owner:** PHY

```rust
pub struct CheckReport {
    pub ok: bool,
    pub errors: Vec<CheckError>,   // empty when ok; the same codes as the build, all of them, in build order
    pub body_count: u32,
    pub particle_count: u32,
    pub constraint_count: u32,
    pub collider_count: u32,
}

pub struct CheckError { pub code: ErrorCode, pub path: Vec<PathSegment> }   // ARCH ErrorCode, PathSegment
```

## 2. Queries

### qry:physics.describe — Exportable physical description of an asset

- **Satisfies:** REQ-PHY-040, REQ-PHY-038
- **Gating:** REQ-PHY-040, REQ-PHY-038
- **Limits:** none
- **Parameters:** `DescribeArgs`
- **Result:** `PhysicalDescription` (`recording-modes.md` §5)
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found` (PER), `err:asset.not_found` (DATA), `err:physics.invalid_parameter` (when the authored data does not build; see `qry:physics.check`)

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-PHY-040` |
| 4 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-PHY-040` |
| 5 | `build.first_error(State, Actor, asset_scope(Asset), default_config) \== none` | `err:physics.invalid_parameter` | `REQ-PHY-040` |
| 6 | `true` | `ok(physics.description_of(State, Document, Asset))` | `REQ-PHY-040`, `REQ-PHY-038` |

The text reads "(when the authored data does not build; see `qry:physics.check`)" and the build errors have the codes of `qry:physics.check`; the Errors field lists only `err:physics.invalid_parameter`, so another build code (for example `err:physics.degenerate_inertia`) is reported as `err:physics.invalid_parameter` by this row; `qry:physics.check` lists the build codes.

Pure function of the authored data and the rest pose. Contains no state and no step index.

### qry:physics.check — Build an asset's simulation without keeping it

- **Satisfies:** REQ-PHY-011, REQ-PHY-036, REQ-PHY-043
- **Gating:** REQ-PHY-011, REQ-PHY-036, REQ-PHY-043
- **Limits:** none
- **Parameters:** `CheckArgs`
- **Result:** `CheckReport`
- **Errors:** `err:validate.project_not_open`, `err:asset.not_found` (DATA)

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-PHY-036` |
| 3 | `true` | `ok(physics.check_report(State, Asset, Config))` | `REQ-PHY-011`, `REQ-PHY-036`, `REQ-PHY-043` |

A report with `ok = false` is a successful query: every build error of the asset in build order is a value of `CheckReport::errors`, not an outcome of this table.

Runs `build_sim` and returns every build error of the asset in build order, instead of stopping at the first. A `CheckReport` with
`ok = false` is a successful query. Use this to show all problems of an asset in one pass.

### qry:sim.state — Summary of the sandbox session

- **Satisfies:** REQ-PHY-035, REQ-PHY-033
- **Gating:** REQ-PHY-035, REQ-PHY-033
- **Limits:** none
- **Parameters:** none
- **Result:** `SimStateSummary`
- **Errors:** `err:sim.not_initialised`

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-035` |
| 2 | `true` | `ok(sim.summary(State, Actor))` | `REQ-PHY-035`, `REQ-PHY-033` |

### qry:sim.bodies — Positions and velocities of every body

- **Satisfies:** REQ-PHY-035
- **Gating:** REQ-PHY-035
- **Limits:** limit.max_query_rows
- **Parameters:** none
- **Result:** `Vec<BodyView>` in build order (rigid bodies first, then particles)
- **Errors:** `err:sim.not_initialised`, `err:sim.limit_exceeded` (more than `MAX_QUERY_ROWS = 65536` rows requested)

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-035` |
| 2 | `sim.body_count(State, Actor) > limit.max_query_rows` | `err:sim.limit_exceeded` | `REQ-PHY-035` |
| 3 | `true` | `ok(sim.body_views(State, Actor))` | `REQ-PHY-035` |

The rows of the result are the bodies in build order, rigid bodies first, then particles. The text says "more than `MAX_QUERY_ROWS` rows requested"; the query has no row-count parameter, so the table tests the number of rows the result would have (`sim.body_count`).

### qry:sim.body — One body's state

- **Satisfies:** REQ-PHY-035
- **Gating:** REQ-PHY-035
- **Limits:** none
- **Parameters:** `BodyQueryArgs`
- **Result:** `BodyView`
- **Errors:** `err:sim.not_initialised`, `err:sim.body_not_found`

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-035` |
| 2 | `\+ sim.body_exists(State, Actor, Body)` | `err:sim.body_not_found` | `REQ-PHY-035` |
| 3 | `true` | `ok(sim.body_view(State, Actor, Body))` | `REQ-PHY-035` |

The body is named by its `BodyId`, resolved with `resolve_body` (`sandbox-control.md` §2); an id not in the build table returns `err:sim.body_not_found`.
`BodyView::anchors` lists, in `AnchorRef` order, every entry of `SimState::anchor_ids` that belongs to the body: an `AnchorRef::Constraint` whose
`Anchor` constraint names the body as its `body` endpoint, an `AnchorRef::RootPinned` whose `node` is the body's owner, and an `AnchorRef::DeformablePin`
whose `node` is the body's owner (a `DeformableMesh` body lists one per pin; `sim-state.md` §4.2 step 7).
A client therefore finds the anchor to drag from this query and never reads `SimState`. A body whose `anchors` is empty cannot be dragged with
`cmd:sim.drag_attachment`: no `AnchorRef` exists for it, and a client must not issue the command (the command with an `AnchorRef` not in the build
table fails with `err:sim.anchor_not_found`).

### qry:sim.colliders — Colliders of the build with their stable ids

- **Satisfies:** REQ-PHY-068
- **Gating:** REQ-PHY-068
- **Limits:** limit.max_query_rows
- **Parameters:** none
- **Result:** `Vec<SimColliderEntry>` in build order (the index order of `SimState::colliders`)
- **Errors:** `err:sim.not_initialised`, `err:sim.limit_exceeded` (more than `MAX_QUERY_ROWS` rows requested)

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-035` |
| 2 | `sim.collider_count(State, Actor) > limit.max_query_rows` | `err:sim.limit_exceeded` | `REQ-PHY-068` |
| 3 | `true` | `ok(sim.collider_entries(State, Actor))` | `REQ-PHY-068` |

```rust
pub struct SimColliderEntry {
    pub id: ColliderId,          // stable identifier of sandbox-control.md §2.1
    pub index: u32,              // index in SimState::colliders; equals SimState::collider_ids[id]
    pub owner: ColliderOwner,    // colliders.md §1
    pub role: ColliderRole,      // colliders.md §1
    pub kinematic: bool,         // true when sim.move_collider is accepted for this collider
}
```

Every collider of the build appears exactly once. The query reads the state and changes nothing.

### qry:sim.contacts — Contact pairs of the last step

- **Satisfies:** REQ-PHY-035, REQ-PHY-033
- **Gating:** REQ-PHY-035, REQ-PHY-033
- **Limits:** none
- **Parameters:** none
- **Result:** `Vec<ContactView>` in pair order (`colliders.md` §3.2)
- **Errors:** `err:sim.not_initialised`

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-035` |
| 2 | `true` | `ok(sim.contact_views(State, Actor))` | `REQ-PHY-035`, `REQ-PHY-033` |

### qry:sim.events — Events since a step

- **Satisfies:** REQ-PHY-035, REQ-PHY-031
- **Gating:** REQ-PHY-035, REQ-PHY-031
- **Limits:** limit.max_events_per_step
- **Parameters:** `EventsArgs`
- **Result:** `Vec<TimedEvent>` with `step >= from_step`, at most `limit` entries, ascending by step
- **Errors:** `err:sim.not_initialised`, `err:sim.input_out_of_range` (`limit` out of range)

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-035` |
| 2 | `Limit < 1 or Limit > limit.max_events_per_step * 64` | `err:sim.input_out_of_range` | `REQ-PHY-035`, `REQ-PHY-031` |
| 3 | `true` | `ok(sim.events_since(State, Actor, FromStep, Limit))` | `REQ-PHY-035`, `REQ-PHY-031` |

The range `1..=MAX_EVENTS_PER_STEP * 64` is the one of the `EventsArgs` comment (`limit in 1..=MAX_EVENTS_PER_STEP * 64`).

### qry:sim.diagnostics — Counters and stability measures

- **Satisfies:** REQ-PHY-017, REQ-PHY-035
- **Gating:** REQ-PHY-017, REQ-PHY-035
- **Limits:** none
- **Parameters:** none
- **Result:** `DiagnosticsView` (every counter of `Diagnostics`, `sim-state.md` §2, including `degenerate_projections`)
- **Errors:** `err:sim.not_initialised`

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-035` |
| 2 | `true` | `ok(sim.diagnostics_view(State, Actor))` | `REQ-PHY-017`, `REQ-PHY-035` |

### qry:sim.field_sample — Sample a displacement field

- **Satisfies:** REQ-PHY-024, REQ-PHY-025, REQ-PHY-035
- **Gating:** REQ-PHY-024, REQ-PHY-025, REQ-PHY-035
- **Limits:** none
- **Parameters:** `FieldSampleArgs`
- **Result:** `FieldSample`
- **Errors:** `err:sim.not_initialised`, `err:sim.field_not_found`

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-035` |
| 2 | `\+ sim.field_exists(State, Actor, Field)` | `err:sim.field_not_found` | `REQ-PHY-024` |
| 3 | `true` | `ok(sim.field_sample_of(State, Actor, Field, Position))` | `REQ-PHY-024`, `REQ-PHY-025`, `REQ-PHY-035` |

```noema sim.bilinear
def sim.cell_coord :: f64 -> f64 -> f64 -> f64.
sim.cell_coord(P, Origin, CellSize) := ((P - Origin) / CellSize) - 0.5.

def sim.bilinear :: f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> f64.
sim.bilinear(Fx, Fz, V00, V10, V01, V11) :=
    (((((1.0 - Fx) * (1.0 - Fz)) * V00 + (Fx * (1.0 - Fz)) * V10) + ((1.0 - Fx) * Fz) * V01) + (Fx * Fz) * V11).
```

The block restates section 2.1 of this file. `f64` arithmetic follows the float rule of `traceability/mechanical-forms.md` section 2. `Fx` and `Fz` are the fractional parts `cx − floor(cx)` and `cz − floor(cz)` of the cell coordinate after clamping each axis to `[0, dims − 1]`, taken in the order x then z (section 2.1); a position outside the grid on an axis therefore has fraction 0 on that axis. `V00 V10 V01 V11` are the cell values at `(x0, z0)`, `(x1, z0)`, `(x0, z1)`, `(x1, z1)` with `x0 = clamp(floor(cx), 0, dx − 1)`, `x1 = clamp(floor(cx) + 1, 0, dx − 1)` and likewise for z; the sum is the four weighted products added left to right in the order of the block. The product form of the weights is the one written in the block: `(1 − Fx)(1 − Fz)`, `Fx(1 − Fz)`, `(1 − Fx)Fz` and `Fx Fz`. `Vegetation` samples the two components of `displacement` and `velocity` with this function component by component; `Water` samples `height` and `vertical_velocity`.

#### 2.1 Bilinear sampling

For position `p` in the field's XZ grid, the cell-centre coordinate is `c = (p − origin) / cell_size − (0.5, 0.5)`, so that cell
`(ix, iz)` holds its value at `c = (ix, iz)` (`forces-fields.md` §5.1 cell convention). The four cells around `c` are `floor(c)` and its
neighbours clamped to `[0, dims − 1]`; the weights are the fractional parts of `c` after each axis of `c` is clamped to `[0, dims − 1]`, computed with `f64` operations in the order x then z.
The sample is the weighted sum in the order (x0,z0), (x1,z0), (x0,z1), (x1,z1). A position outside the grid on an axis therefore takes the value of the nearest edge cell on that axis exactly: its clamped fraction is 0.

#### 2.2 Energy

- `kinetic = Σ ½ · m · |v|² + Σ_k ω_b,k² / (2 · inv_inertia_body_k)` over dynamic bodies and particles. `ω_b = Rᵀ · ω` is the
  angular velocity in the body frame, and `k` ranges over the components with `inv_inertia_body_k > 0`. Particles have no
  rotational term.
- `potential = Σ_g Σ_e −m_e · (g_g · x_e) · gravity_scale_e`, over every `Gravity` field `g_g` and every dynamic entity `e` with
  mass `m_e`, position `x_e` (centre of mass for rigid bodies) and `gravity_scale_e` of its body. Dot products are in `f64` in
  the component order x, y, z.
- `elastic = Σ_k ½ · alpha_k · |λ_k / h²|²` over alive constraints `k` in build order, with `λ_k` the multiplier of the last
  substep. `|λ / h²|²` is the sum of the squares of the components for multi-component constraints.

`elastic` is a diagnostic, not an energy conservation law: XPBD is dissipative by design. The units are joules for all three.

### qry:sim.energy — Energy diagnostics of the current state

- **Satisfies:** REQ-PHY-035, REQ-PHY-016
- **Gating:** REQ-PHY-035, REQ-PHY-016
- **Limits:** none
- **Parameters:** none
- **Result:** `EnergyReport` (§2.2)
- **Errors:** `err:sim.not_initialised`

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sim.exists(State, Actor)` | `err:sim.not_initialised` | `REQ-PHY-035` |
| 2 | `true` | `ok(sim.energy_report(State, Actor))` | `REQ-PHY-035`, `REQ-PHY-016` |

```noema sim.energy
def sim.kinetic_term :: f64 -> f64 -> f64.
sim.kinetic_term(M, V2) := (0.5 * M) * V2.

def sim.elastic_term :: f64 -> f64 -> f64.
sim.elastic_term(Alpha, L2) := (0.5 * Alpha) * L2.
```

Section 2.2 of this file states the three sums; the block gives the two per-element terms, `1/2 · m · |v|²` and `1/2 · alpha · |λ / h²|²`, with `V2` the sum of squares of the velocity components and `L2` the sum of squares of the components of `λ / h²`, each operation rounded by the float rule of `traceability/mechanical-forms.md` section 2. Each sum is a fixed-tree reduction (`determinism.md` section 3 rule 2) over its list in ascending order: the kinetic and the potential sums over the dynamic bodies in build order and then the particles, the potential over the `Gravity` fields in list order and then the entities, and the elastic sum over the alive constraints in build order. The potential term is `((−m_e) · (g_g · x_e)) · gravity_scale_e`, the dot product in the order x, y, z; the rotational term of an entity is `Σ_k (ω_b,k · ω_b,k) / (2 · inv_inertia_body_k)` over the components with `inv_inertia_body_k > 0`, the terms added in the order k = x, y, z; an empty sum is `0.0`.

### qry:sim.recording_info — Summary of a recording

- **Satisfies:** REQ-PHY-037
- **Gating:** REQ-PHY-037
- **Limits:** none
- **Parameters:** `RecordingInfoArgs`
- **Result:** `RecordingInfo`
- **Errors:** `err:sim.recording_inactive` (hash in neither `derived` nor the project store, `details.hash`; lookup order of `recording-modes.md` §2.4), `err:sim.recording_corrupt` (the hash does not match the record)

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ recording.found(State, Actor, Recording)` | `err:sim.recording_inactive` | `REQ-PHY-037` |
| 2 | `recording.hash_mismatch(State, Recording)` | `err:sim.recording_corrupt` | `REQ-PHY-037` |
| 3 | `true` | `ok(recording.info_of(State, Recording))` | `REQ-PHY-037` |

### qry:sim.recordings — List stored recordings and bakes

- **Satisfies:** REQ-PHY-049
- **Gating:** REQ-PHY-049
- **Limits:** none
- **Parameters:** none
- **Result:** `Vec<RecordingEntry>` ordered by `hash`, one entry per recording and per bake (`recording-modes.md` §2.4)
- **Errors:** `err:validate.project_not_open` (DATA)

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ session.project_open(State, Actor)` | `err:validate.project_not_open` | `REQ-PHY-049` |
| 2 | `true` | `ok(recording.entries_by_hash(State, Actor))` | `REQ-PHY-049` |

```rust
pub struct RecordingEntry {
    pub hash: ContentHash,
    pub kind: RecordingKind,
    pub steps: u64,                    // a recording: end_step − initial.step; a bake: the steps of its recording
    pub stored: StoreLocation,
}

pub enum RecordingKind { Recording, Baked { recording: ContentHash, selection_hash: ContentHash } }
pub enum StoreLocation { Object, Derived, Both }   // Object: project store; Derived: derived store only
```

The query reads the project store and `derived`, and changes nothing.

## 3. Query result limits

`MAX_QUERY_ROWS` (`sim-state.md` §8, 65536); a query whose result would exceed it returns `err:sim.limit_exceeded` with `details.limit = MAX_QUERY_ROWS`.
`qry:sim.events` is bounded by `limit`.

## 4. Decision tables

The decision tables of this file are the mechanical form of ADR-1116 (`traceability/mechanical-forms.md` section 3): the rows are tested in order, the first row whose `When` holds decides, and the last row is `true`. The prose above each table stays and is the text the table restates; a disagreement between them is a deficiency. In a table, a payload field is its capitalised name (`Document`, `Clip`), `State` is the application state before the command, and `Replica` is the replica of the command envelope, which `alloc_authored` uses. A name with dots (`clip.in_document`, `binding.exists`) is a check that the `Errors` text of the section describes in words, and `<noun>.<verb>_state(State, ..)` is the state that the section's Algorithm, Result or Undo text builds from `State`; neither is defined further here, and a translator reads the section text for what each one does. A query answers `ok(Result)`. `Actor` is the `ActorId` of the request, the key of the session.

Where several checks of a table fail, the first row whose `When` holds decides, so the gates come first and then the checks in the order of the `Errors` field, unless the section's Algorithm text states another order.
