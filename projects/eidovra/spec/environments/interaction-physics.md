# Interactive environmental objects, collision and environmental physics hooks

Owner: ENV. ENV places physical things in a scene and supplies the environmental inputs of a simulation. It does not
solve physics: PHY owns bodies, colliders, constraints, forces and the solver (`PhysicsBody`, `Collider`, `ForceField`,
`SimConfig`); ANI owns state machines for interaction. Inputs: GRM `FoliageWindResponse` (flora-env 08 §7.1), PHY types,
ARCH `DomainEvent`.

## 1. InteractiveSpec

### type:InteractiveSpec

- **Owner:** ENV

```rust
/// Interaction attached to a `SceneObject`. `None` = static decoration.
pub struct InteractiveSpec {
    /// How the object responds to wind (vegetation). `None` = no wind response.
    pub wind: Option<FoliageWindResponse>,        // GRM value; ENV stores it, PHY or ANI evaluates it (ADR-0278)
    /// Trigger volume that emits a domain event when a collider enters it. `None` = no trigger.
    pub trigger: Option<TriggerSpec>,
    /// Physical body of the object when it is simulated (for example a rock released by a collision).
    /// `None` = the object is kinematic: it does not move in a simulation.
    pub body: Option<PhysicsBody>,                // PHY
    /// Whether the body starts simulated (`true`) or as a static anchor (`false`) in a sandbox run.
    pub starts_dynamic: bool,
}

pub struct TriggerSpec {
    /// Trigger volume in the object's object space (a PHY `Collider` with `trigger == true`).
    pub volume: Collider,                         // PHY
    /// Name carried in the `event` payload field of `evt:scene.trigger_entered` (§1.1), 1 to 64 bytes, `[a-z][a-z0-9_.]*`.
    /// It is data, never a command and never an event name.
    pub event: SmolStr,
}
```

Limits: at most `MAX_INTERACTIVE_PER_SCENE = 4096` objects with an `InteractiveSpec`. A `TriggerSpec` volume has at
most `MAX_TRIGGER_HULL_VERTICES` = 32 vertices when it is a convex hull, the value of PHY's `MAX_CONVEX_HULL_VERTICES`
(limits §5; physics/sim-state.md §8).

Validation (`err:scene.interactive_invalid`): a `starts_dynamic == true` requires `body` to be `Some`; a
`FoliageWindResponse` requires finite fields and `drag_coefficient >= 0`; a trigger event name matches the grammar.

### 1.1 Trigger events (`evt:scene.trigger_entered`)

The sandbox input (§6) gives each trigger volume the id of its `SceneObject`. A `cmd:sim.step` run records a
`TriggerEntered` entry (physics/queries.md `qry:sim.events`), and its receipt `SimReceipt::Stepped { step, events, triggers }`
lists each of those entries as a PHY `TriggerEntry` (physics/commands.md, `cmd:sim.step`), with `owner_object` set to the
`SceneObject` id of the trigger collider's owner. `cmd:sim.step` emits no event of the `scene` namespace (ADR-0092 item 4):
it announces its own events only. The ENV command `cmd:scene.report_triggers` (commands-scene.md) consumes those entries.
For each entry, in receipt order, it looks up the object's `TriggerSpec::event` and emits one owned event. The event name
is fixed, and the user's `TriggerSpec::event` travels as data. Its payload is a `DetailValue::Map` with the fields `scene`
(`Id`, the scene), `object` (`Id`, the trigger object) and `event` (`Text`, the name). The event name matches the owner
grammar `[a-z][a-z0-9_]*`, so ARCH-LINT-022 accepts it, and the name grammar of §1 applies to the `event` field only
(AC-ENV-101.1). The command changes no state, so the scene and every other value are unchanged by it.

| Event | Payload | Emitted by |
|---|---|---|
| `evt:scene.trigger_entered` | `scene` (`Id`), `object` (`Id`), `event` (`Text`, `TriggerSpec::event`); one event per entry | `cmd:scene.report_triggers` (ENV, commands-scene.md), for each entry of its `triggers` argument, in order. The sandbox host issues it with the receipt of the step it reports. |

## 2. Wind zones

### type:WindZone

- **Owner:** ENV

```rust
/// Environmental wind for simulation and wind response. Converted to PHY's `WindField` (`forces-fields.md` §2) at
/// simulation start, so PHY holds one gust model (DEF-ENV-R1-602).
pub struct WindZone {
    pub name: EnvName,
    pub bounds: Aabb3,                            // GEO; the zone acts inside this box only
    pub direction: Vec3,                          // unit length (|d| within 1e-12 of 1), world space
    pub speed_mps: f64,                           // mean speed, [0, 60] m/s
    pub gust_amplitude: f64,                      // relative amplitude, [0, 1]
    pub gust_period_s: f64,                       // seconds, [0.1, 600] (0.1 s is the PHY frequency limit of 10 Hz)
    pub seed: Seed,                               // seed of the wind field (contracts §12); explicit
}
```

`Scene::wind` holds at most `MAX_WIND_ZONES = 16` zones.

### 2.1 Conversion to PHY's wind field (exact)

ENV has no gust model of its own. The conversion is a pure function from the zone to PHY's value:

```rust
/// The PHY wind field of one zone. Pure. Every value is a field copy or a product or quotient of the zone's fields.
pub fn wind_field(zone: &WindZone) -> WindField;
```

```text
WindField {
    base_velocity = zone.speed_mps · zone.direction                // Vec3, m/s; |base| <= 60 <= PHY limit 100
    gust = GustSpec {
        amplitude    = zone.speed_mps · zone.gust_amplitude         // m/s, in [0, 60] <= PHY limit 100
        frequency    = 1 / zone.gust_period_s                       // Hz, in [1/600, 10] <= PHY limit 10
        spatial_scale = WIND_GUST_SPATIAL_SCALE_M = 20.0            // m, constant (limits §1)
        octaves      = WIND_GUST_OCTAVES = 2                        // constant (limits §1)
    }
    seed         = zone.seed                                        // PHY derives the gust streams (forces-fields.md §3.1)
    air_density  = 1.225                                            // kg/m^3, the PHY default
    drag_coefficient = 1.0                                          // the PHY default
    bounds       = Some(zone.bounds)                                // PHY WindField::bounds (forces-fields §2, §4; REQ-PHY-063)
}
```

The sinusoidal gust, its phase and the `wind_velocity` function of earlier revisions are withdrawn: PHY's value noise
(`forces-fields.md` §3) is the only gust model. `speed_mps` and `gust_amplitude` bound the gust, so the wind speed stays
non-negative. `WindField::bounds` (`Option<Aabb3>`, PHY forces-fields §2) is the PHY field that limits the zone to its box: a dynamic
body or particle whose position lies in `bounds` (boundaries included, forces-fields §4, REQ-PHY-063) receives the wind,
and no other does. `bounds = Some(zone.bounds)` therefore makes the zone act only inside its box. The drag force is
PHY's (`forces-fields.md` §4). ENV passes no body property: `C_d` and `A` belong to the PHY body and to the PHY defaults
of the field. PHY's `bounds` field (forces-fields §2) is used as written.

```noema env.wind_field
def env.wind_base_velocity :: wind_zone -> vec3.
env.wind_base_velocity(Z) := vec3.scale(direction(Z), speed_mps(Z)).

def env.wind_gust_amplitude :: wind_zone -> f64.
env.wind_gust_amplitude(Z) := speed_mps(Z) * gust_amplitude(Z).

def env.wind_gust_frequency :: wind_zone -> f64.
env.wind_gust_frequency(Z) := 1.0 / gust_period_s(Z).

def env.wind_field :: wind_zone -> wind_field.
env.wind_field(Z) :=
    WindField(env.wind_base_velocity(Z),
              GustSpec(env.wind_gust_amplitude(Z), env.wind_gust_frequency(Z), limit.env_wind_gust_spatial_scale_m, limit.env_wind_gust_octaves),
              seed(Z), 1.225, 1.0, Some(bounds(Z))).
```

The block states `wind_field` of section 2.1. `vec3.scale(d, s)` multiplies each component of `d` by `s` (an `f64` product per component), the amplitude is the product of two `f64` fields and the frequency the quotient `1.0 / gust_period_s`; the gust spatial scale and the octave count are the constants of `limits.md` section 1, and `1.225` and `1.0` are the PHY defaults the section names (air density and drag coefficient).

### 2.2 Building a `WindZone` value from controls

The wind list is edited in the Wind zones section of `ui:panel.scene_settings` (`frontend/panels/scene-settings.md`), the one
home of the list; `ui:menu.scene.wind` opens the same section. The controls build the whole `wind: [WindZone]` value and one
Apply sends one `cmd:scene.set_wind` with it. The table is the ENV side of that mapping: the value each field of a zone must
have, so that a control can only produce a value the command accepts.

| `WindZone` field | Control input | Range, unit | Value written |
|---|---|---|---|
| `name` | text | `EnvName`, 1 to 64 UTF-8 bytes | the text, NFC normalized |
| `bounds` | six numbers `min x, y, z` and `max x, y, z` | metres, finite, `min <= max` on each axis | `Aabb3 { min, max }` |
| `direction` | azimuth `az` and elevation `el` in degrees | `az` in `[0, 360)`, `el` in `[-90, 90]` | `[sin(az)·cos(el), sin(el), cos(az)·cos(el)]` with angles in radians, `+y` up; its length is within `1e-12` of 1 |
| `speed_mps` | number | `[0, MAX_WIND_SPEED_MPS]` (60) m/s | the number |
| `gust_amplitude` | number | `[0, 1]` | the number |
| `gust_period_s` | number | `[0.1, 600]` s | the number |
| `seed` | integer or the "new seed" action | `u64` (a JSON number up to `2^53 - 1`, else a string, serialization.md section 6) | the integer; "new seed" draws a value that the control then shows, so the stored seed is always explicit (contracts section 12) |

A control that cannot produce a value inside its range keeps Apply disabled and names the field; a value that still reaches the
command out of range is refused with `err:scene.wind_invalid` and `details.field` naming the field (errors.md). The list has
at most `MAX_WIND_ZONES` rows; "add zone" is disabled at the limit and the command refuses a longer list with
`err:scene.limit_exceeded` (`details.field = "wind"`). A new zone starts as `bounds` equal to the scene extent over `[0, 64]` m of
height, `direction = [1, 0, 0]` (`az = 90`, `el = 0`), `speed_mps = 5`, `gust_amplitude = 0.25`, `gust_period_s = 4` and a drawn
seed, so the first Apply of an untouched row is valid.

## 3. Collision

- **Object colliders.** `SceneObject::collider` is a PHY `Collider` in object space. Its world placement is the object's
  transform. Colliders of asset nodes are owned by DATA/PHY (`Component::Colliders`) and are not repeated in the scene.
- **Terrain collider.** A terrain provides one PHY heightfield collider built from its `HeightField` (model-terrain-biome
  §1): `ColliderShape::Heightfield { nx: hf.nx, nz: hf.nz, cell_m: hf.cell_m, heights: collider_heights(&t.elevation, &hf) }` (PHY
  physics/colliders.md §1; the vertex `(i · cell_m, heights[j · nx + i], j · cell_m)` in collider space).

  ```rust
  /// Final heights of the terrain samples for the collider: every sample `k` of the source grid, in the same row-major
  /// order (`index = j · nx + i`), becomes `base_m + height_scale · heights[k]`. Pure. At a grid point the bilinear
  /// formula of `terrain_height` (model-terrain-biome §2.1) reduces to this value bit for bit (AC-ENV-102.1).
  pub fn collider_heights(e: &ElevationSpec, hf: &HeightField) -> Vec<f64>;
  ```

  ENV's `nx` and
  `nz` are the sample counts of the grid, so they are already PHY's vertex counts (no conversion from a size). The
  collider's world transform translates it to `(origin.x, 0, origin.y)` with yaw zero. The heights are the final heights
  after `ElevationSpec` (base and scale applied), so the collider matches what scatter and the renderer see. Square and
  rectangular grids both use PHY's heightfield form with separate sample counts per axis.
  **Collider predicate.** The terrain collider is supplied to the sandbox input if and only if the terrain's own grid
  satisfies PHY's heightfield rules: `terrain_collider_supplied(hf) = hf.nx * hf.nz <= MAX_HEIGHTFIELD_CELLS && hf.cell_m <= 10.0`.
  The count bound is `MAX_HEIGHTFIELD_CELLS` (physics/sim-state.md §8; limits §5). The cell bound is the upper end of
  PHY's `ColliderShape::Heightfield` range `cell_m` in `[0.01, 10]` (physics/colliders.md §1). The lower end is met by
  `MIN_CELL_M = 0.25` (limits §2). The predicate is pure and evaluated by ENV, so PHY never receives a grid it refuses
  with `err:physics.collider_invalid_shape` or `err:sim.limit_exceeded`. When the predicate is false the terrain has no
  terrain collider in the sandbox input: ENV does not split, resample or decimate the grid, and the terrain remains valid
  for rendering, scatter and queries (model-terrain-biome §1). A scene whose sandbox needs contacts with such a terrain
  must author a grid that satisfies the predicate.
- **Scatter members.** Scatter members carry no collider unless their content has one. A rule may not add colliders to its
  members (members are the content's own).

## 4. Interaction with a character collider

A character moving through a scene is a PHY body. Its contacts with objects are PHY contacts. ENV defines the query that
lists the colliders near a body, so PHY does not walk the whole scene:

```rust
/// Colliders whose world bounds intersect `region` (inclusive), in ascending `ObjectKey`.
pub fn colliders_in(index: &SpatialIndex, scene: &Scene, region: &Aabb3) -> Vec<(ObjectKey, Collider)>;
```

The query uses the spatial index cells of `region`'s XZ rectangle (spatial-lod.md §1.2) and then the exact bounds test.
Member colliders are included only if the member's content carries one (§3).

## 5. Water physics hooks

A water body (`ObjectContent::Generated`, GRM water plan) is simulated by PHY as a water height field: `FieldKind::Water(WaterParams)`
of a `DisplacementFieldSpec` (`forces-fields.md` §5, `models.md` §8). ENV maps the plan's grid to
`DisplacementFieldSpec { origin, cell_size, dims, kind }` from document data only, in the object's local XZ frame, and the
wave parameters of the plan to `WaterParams`:

| `WaterSource` (GRM flora-env 05 §2) | `origin` (object space, XZ) | `cell_size` | `dims` |
|---|---|---|---|
| `Basin { grid }` | `(0, 0)` | `grid.cell_m` | `(grid.size - 1, grid.size - 1)` |
| `Outline { ring, floor_m }` | the minimum corner of the ring's bounds, `Aabb2::from_points(ring).min` | `side / 64`, `side = max(extent.x, extent.y)` of those bounds | `(64, 64)` (the 65 samples of flora-env 05 §2.3, less one) |

**Sample-to-cell convention (exact).** GRM's grid is a set of samples, not cells. Sample `(i, j)` of a grid with `size`
samples per side sits at `origin + (i · cell_m, j · cell_m)` in the grid's frame (flora-env 05 §1.1 and §2.3: the grid spans
`(size - 1) · cell_m`). ENV therefore maps a grid of `size` samples per side to a field of `size - 1` cells per side, whose
cell `(ix, iz)` is the square between samples `(ix, iz)` and `(ix + 1, iz + 1)`. The field's origin is the grid's minimum
corner, so the field covers exactly `[origin, origin + (size - 1) · cell_m]` on each axis, the grid's own extent, with no
half-cell offset. The field holds only the dynamic displacement of the surface (`eta` starts at zero, forces-fields §5.2);
the grid's heights are the static surface that the renderer draws, and they do not enter the field. PHY holds one value per
cell (`DisplacementFieldSpec`). PHY states, in `physics/forces-fields.md` §5.1 (Cell convention), that every per-cell value
sits at the cell centre `origin + (ix + 0.5, iz + 0.5) · cell_size`, the placement that forces-fields §6 uses; the water
value of cell `(ix, iz)` therefore represents the square that the sample-to-cell convention above names. The mapping of counts is the same for both water sources:
`dims = samples - 1` and `cell_size` equal to the sample spacing, so `dims · cell_size` equals the grid's extent in both cases
(`(size - 1) · cell_m` for a basin and `64 · side / 64 = side` for an outline). GRM's grid (flora-env 05 §2.8) is unchanged.

The world origin is the object's `transform` applied to `(origin.x, 0, origin.y)` (`Transform::to_affine`, GEO). Both values
are GRM document data of the plan, so the mapping is decided without evaluating a generator. PHY has no fluid-region type. ENV provides one rule: a water body placed on a terrain with `water_level_m = Some(l)` is valid only if its
surface height is `l` within `1e-9` m; otherwise `err:scene.water_level_mismatch`. This keeps terrain, water and
scatter consistent at one level. The water plan declares its surface height as `level_m: f64` (GRM `WaterBodyPlan`, flora-env
05 §2.2). The client sets `level_m` to `Terrain::water_level_m`, and ENV reads the declared value from the plan (document data, not an evaluated output) and compares it with the level, so the check is
decided without evaluating a generator. Scatter candidates below the level are removed unless the rule has
`allow_submerged` (`scatter.md` §4.5, ADR-0712).

## 6. Simulation inputs owned by ENV

| Input | Type | Provided to |
|---|---|---|
| Colliders near a body | `Vec<(ObjectKey, Collider)>` (§4) | PHY sandbox |
| Wind zones | `Vec<WindZone>` (§2) → `WindField` by `wind_field` (§2.1) | PHY sandbox |
| Water surfaces | `DisplacementFieldSpec` with `FieldKind::Water` (§5) | PHY sandbox |
| Terrain heightfield | PHY `ColliderShape::Heightfield { nx, nz, cell_m, heights }` (§3) | PHY sandbox |
| Trigger volumes | `TriggerSpec` (§1) | PHY sandbox, which returns `TriggerEntry` entries in its `cmd:sim.step` receipt (`physics/commands.md`) and emits no `scene` event; `cmd:scene.report_triggers` (ENV, `commands-scene.md`) emits `evt:scene.trigger_entered` for those entries |
| Vegetation responses | `FoliageWindResponse` (§1) | PHY or ANI |

A simulation run records the scene state it used as a content hash (PHY `SimRecording`, contracts §3 simulation row).
Changing an interactive object re-records only runs whose recorded hash includes that object.

## 7. Errors

The codes of this file are defined once, in `errors.md` (§2). This table names the conditions in this file and refers to
those definitions; it defines no code.

| Condition in this file | Code (defined in `errors.md`) |
|---|---|
| A field of `InteractiveSpec` violates §1. | `err:scene.interactive_invalid` |
| A wind zone field is out of range, the direction is not unit length, or the gust period is outside `[0.1, 600]` s (§2). | `err:scene.wind_invalid` |
| A water body surface does not match the terrain water level (§5). | `err:scene.water_level_mismatch` |
| A trigger entry of `cmd:scene.report_triggers` has no owner object, or its object is not a trigger object of the scene (§1.1). | `err:scene.trigger_unknown` |
| More than 4096 interactive objects or 16 wind zones (field named in `details`). | `err:scene.limit_exceeded` |
