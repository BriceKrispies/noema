# Terrain, elevation, climate fields and biomes

Owner: ENV. Decisions: ADR-0704 (terrain is a regular height grid, no polygon footprint in v1), ADR-0705 (haze and
fog are not ENV formulas). Inputs: GRM `HeightGrid` (flora-env 05 §1.1), ART `Material` and `RampId`, SYN
`noise3` (ADR-0252), PHY `Collider::Heightfield`.

## 1. Climate fields

Every scene has one climate pair, used by biomes and scatter rules. It is a field of `Scene` (model-scene `type:Scene`:
`climate: Climate`, added by this file).

### type:Climate

- **Owner:** ENV

```rust
/// Scene climate: two scalar fields in [0, 1] over the XZ plane.
pub struct Climate {
    pub moisture: ParamField,       // output clamped to [0, 1]
    pub temperature: ParamField,    // output clamped to [0, 1]
}
```

### type:ParamField

- **Owner:** ENV

```rust
/// A scalar field of the scene plane. Evaluation is a pure function of `(p_xz, terrain, scene.seed)`.
pub enum ParamField {
    /// The same value everywhere. Range [0, 1].
    Constant { value: f64 },
    /// `value(x, z) = clamp(b + ax * (x / 1000.0) + az * (z / 1000.0), 0.0, 1.0)` (§1.3), with `x` and `z` in metres
    /// measured from `extent.min`. `ax` and `az` are the change of the value over 1000 m, in [-1, 1]; `b` in [0, 1].
    Linear { ax: f64, az: f64, b: f64 },
    /// Octave value noise from SYN's gradient noise `noise3` (ADR-0252, §1.1). `wavelength_m` in [1, 4096]; `octaves` in
    /// [1, 6]; `seed_key` is a stream key string (grammar of `SemanticKey`, identity.md §3.2).
    Noise { wavelength_m: f64, octaves: u8, seed_key: SmolStr },
    /// Terrain height mapped to [0, 1] over `[min_m, max_m]` (`min_m < max_m`, both finite, within ±4096 m). §1.2.
    Elevation { min_m: f64, max_m: f64 },
    /// Slope mapped to [0, 1] over `[0, π/2]`. §1.2.
    Slope,
}
```

### 1.1 Noise evaluation (exact formula)

`x` and `z` are the point's world coordinates minus `extent.min` (metres, `x = p.x − extent.min.x`, `z = p.z − extent.min.z`),
the same origin as `ParamField::Linear`. The seed offsets are drawn from the field's own stream:

```text
S_key    = scene.seed.derive(&StreamKey::new(seed_key)?)                 // seeds.md §1; Err(err:app.invalid_stream_key)
ox       = draw_unit_f64(S_key, 0) * 256.0                                   // x offset, draw index 0
oz       = draw_unit_f64(S_key, 1) * 256.0                                   // z offset, draw index 1
sum = 0; amp_sum = 0; freq = 1 / wavelength_m; amp = 1
for o in 0 .. octaves:                                                       // o is an integer, converted to f64 exactly
    n       = noise3(x * freq + ox, 17.0 * o, z * freq + oz)                 // noise3(f64, f64, f64) -> f64 in [-1, 1]
    sum     += amp * n
    amp_sum += amp
    freq    *= 2;  amp *= 0.5                                                // fixed lacunarity 2, gain 0.5
value = clamp(0.5 + 0.5 * sum / amp_sum, 0.0, 1.0)
```

The second argument of `noise3` is the octave slice coordinate `17.0 · o`. `noise3` is SYN's three-dimensional gradient noise
(ADR-0252); its signature is requested in `_interfaces.md` (Consumes). Every operation is `+ − × ÷ floor`, or a `noise3`
call, and `freq` and `amp` are powers of two, so the result is bit-identical on every platform (contracts §10).

### 1.2 Elevation and slope fields without a terrain (exact)

```text
h = terrain_height(p) or 0.0 if the scene has no terrain or p is outside the footprint
s = terrain_slope(p)  or 0.0 if the scene has no terrain or p is outside the footprint
Elevation: value = clamp((h − min_m) / (max_m − min_m), 0.0, 1.0)
Slope:     value = clamp(s / (π / 2), 0.0, 1.0)
```

The rule is the same for `biome_at` (§3.1), so a scene without terrain has a defined value everywhere.

### 1.3 Linear field (exact formula)

```text
x = p.x − extent.min.x;   z = p.z − extent.min.z                      // metres
value = clamp(b + ax · (x / 1000.0) + az · (z / 1000.0), 0.0, 1.0)     // evaluated in this order, f64
```

The scale is fixed: `ax` and `az` are changes of the value per 1000 m, so `ax = 1.0` with `b = 0.0` reaches `1.0` at `x = 1000 m`
(AC-ENV-025.3). The slope per metre is `ax / 1000.0`, so `ax = 0.001` is a change of `0.000001` per metre (`0.001` over 1000 m); stored values are never per metre, and the range of `ax` and `az` is `[-1, 1]` in these units.

```noema terrain.param_fields
def terrain.linear_field :: f64 -> f64 -> f64 -> f64 -> f64 -> f64.
terrain.linear_field(Ax, Az, B, X, Z) := math.clamp(B + Ax * (X / 1000.0) + Az * (Z / 1000.0), 0.0, 1.0).

def terrain.elevation_field :: f64 -> f64 -> f64 -> f64.
terrain.elevation_field(H, MinM, MaxM) := math.clamp((H - MinM) / (MaxM - MinM), 0.0, 1.0).

def terrain.slope_field :: f64 -> f64.
terrain.slope_field(S) := math.clamp(S / (math.pi / 2.0), 0.0, 1.0).

def terrain.noise_sum :: f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> u64 -> u64 -> pair(f64, f64).
terrain.noise_sum(X, Z, Ox, Oz, Freq, Amp, Sum, AmpSum, O, N) :=
    (   O >= N -> Pair(Sum, AmpSum)
    ;   Nv is noise3(X * Freq + Ox, 17.0 * u64.to_f64(O), Z * Freq + Oz),
        terrain.noise_sum(X, Z, Ox, Oz, Freq * 2.0, Amp * 0.5, Sum + Amp * Nv, AmpSum + Amp, O + 1, N) ).

def terrain.noise_field :: seed -> str -> f64 -> u64 -> f64 -> f64 -> f64.
terrain.noise_field(SceneSeed, SeedKey, Wavelength, Octaves, X, Z) :=
    SKey is seed.derive(SceneSeed, SeedKey),
    Ox is draw_unit_f64(SKey, 0) * 256.0,
    Oz is draw_unit_f64(SKey, 1) * 256.0,
    Acc is terrain.noise_sum(X, Z, Ox, Oz, 1.0 / Wavelength, 1.0, 0.0, 0.0, 0, Octaves),
    math.clamp(0.5 + (0.5 * pair.first(Acc)) / pair.second(Acc), 0.0, 1.0).
```

The block states the exact formulas of sections 1.1 to 1.3. `X` and `Z` are the point's world coordinates minus `extent.min`, in metres; `math.clamp(V, Lo, Hi)` is `math.min(Hi, math.max(Lo, V))`. Every operation is a correctly rounded `f64` `+`, `-`, `*`, `/` or `sqrt`, or a `noise3` call (SYN, ADR-0252), evaluated in the order the formulas are written, left to right; `u64.to_f64(O)` is exact for the octave count (at most 6), and `Freq` and `Amp` are powers of two. The Linear field evaluates `b + ax * (x / 1000.0) + az * (z / 1000.0)` as `(b + t1) + t2` with `t1 = ax * (x / 1000.0)` and `t2 = az * (z / 1000.0)`, the order of the section ("evaluated in this order, f64").

## 2. Terrain

### type:Terrain

- **Owner:** ENV

```rust
/// A height field inside a scene's extent, with material layers and elevation rules. Prefix `ter`.
pub struct Terrain {
    pub id: Id<Terrain>,                        // prefix ter
    pub name: EnvName,
    pub source: TerrainSource,
    pub elevation: ElevationSpec,
    pub cliffs: CliffRule,
    /// Material layers in order, bottom to top. Between 1 and MAX_TERRAIN_LAYERS (16). Element 0 is the base layer
    /// and has no range.
    pub layers: Vec<TerrainLayer>,
    /// Sea or lake level in metres. `None` = no water level. Used by the water body placement rule
    /// (interaction-physics.md §5), never by terrain sampling.
    pub water_level_m: Option<f64>,
}

pub enum TerrainSource {
    /// Heights authored by commands (`terrain.set_heights`). The grid is stored in the document.
    Authored { grid: HeightField },
    /// Heights of a GRM terrain-formation instance (flora-env 05 §1.1, `HeightGrid`). The grid is the SYN generator output
    /// of the instance that its plan declares as `HeightGrid`, read through `qry:generator.output` (§6.1 job chain); it is not
    /// stored in the document. The document stores the instance id and the grid parameters
    /// declared by its plan, which the command checks without evaluating the generator (ADR-0712).
    Generated {
        instance: Id<GeneratorInstance>,        // DATA row R34 (`Reject` on deletion; same document)
        /// Footprint of the grid in world XZ, metres. Inside the scene extent (`err:terrain.outside_extent`).
        footprint: Aabb2,
        /// Samples per side, `size = 2^k + 1` with `k` in [1, 10]. The grid has `size × size` samples.
        size: u32,
    },
}

pub struct HeightField {
    pub origin: Vec2,                           // metres, world XZ of sample (0, 0)
    pub cell_m: f64,                            // [MIN_CELL_M, MAX_CELL_M] = [0.25, 64.0]; a terrain with cell_m > 10.0 has no physics collider (interaction-physics §3)
    pub nx: u32,                                // samples along X, >= 2
    pub nz: u32,                                // samples along Z, >= 2
    pub heights: Vec<f64>,                      // row-major: index = iz * nx + ix; metre; finite; |h| <= 4096
}

pub struct ElevationSpec {
    pub base_m: f64,                            // added to every sample, [-4096, 4096]
    pub height_scale: f64,                      // multiplies the source heights, [0, 4], default 1.0
}

pub struct CliffRule {
    pub slope_threshold_rad: f64,               // (0, π/2), default 0.9 rad
    pub cliff_layer: Option<usize>,             // index into `layers` used for cells at or above the threshold
}

pub struct TerrainLayer {
    pub material: Id<Material>,                 // ART library material (row R29)
    pub role: LayerRole,
    pub min_m: f64,                             // inclusive; ignored for layer 0
    pub max_m: f64,                             // exclusive; min_m < max_m; ignored for layer 0
    pub max_slope_rad: f64,                     // in (0, π/2]; the layer does not apply above this slope
}

pub enum LayerRole { Surface, Subsurface, Cliff, Water }
```

Field rules:

- `Authored` grids: `nx * nz <= MAX_TERRAIN_SAMPLES` (1 050 625, the 1025 × 1025 grid). The footprint
  `origin + ((nx-1)·cell_m, (nz-1)·cell_m)` lies within the scene `extent` (`err:terrain.outside_extent`).
- `Generated` grids: the grid of the GRM output has `size = 2^k + 1` samples per side (flora-env 05 §1.1). The footprint
  must be a square (equal side lengths in x and z, else `err:terrain.source_mismatch`), inside the scene extent
  (`err:terrain.outside_extent`), and `cell_m = footprint side / (size − 1)` must lie in `[MIN_CELL_M, MAX_CELL_M]`
  (`err:terrain.invalid_grid`). ENV sets `nx = nz = size`, `origin` to the footprint minimum. The declared values of the
  plan are read from the plan value, never from the output (ADR-0712): `size` must equal `2^grid_exponent + 1` and the
  footprint side must equal `extent_m` within `1e-9` m (`err:terrain.source_mismatch` otherwise); the plan's `grid_exponent`
  and `extent_m` are GRM's fields (flora-env 05 §1.1, `TerrainFormationPlan`). Kind mismatch (the instance is not a terrain-formation plan) is also
  `err:terrain.source_mismatch`.
- `layers` values: `min_m < max_m` for layers 1..; `0 < max_slope_rad <= π/2` for every layer. Layer 0 is the base layer: its
  `min_m` and `max_m` are required to equal `0.0` and are ignored by §2.2, and its `max_slope_rad` is validated and ignored
  too, because the base layer applies everywhere. Layer 0 has role `Surface` (`err:terrain.base_layer_invalid` otherwise).
- `cliff_layer`, when `Some(i)`, names a layer with role `Cliff` (`err:terrain.cliff_layer_invalid`).

### 2.1 Pure sampling functions

```rust
/// Height of the terrain at world XZ `p`: bilinear interpolation of the source grid, then `ElevationSpec`.
/// `None` when `p` lies outside the footprint (no extrapolation).
pub fn terrain_height(t: &Terrain, grid: &HeightField, p: Vec2) -> Option<f64>;

/// Slope in radians at `p`, from central differences of `terrain_height` with step `cell_m`.
/// One-sided differences are used at the footprint boundary. `None` outside the footprint.
pub fn terrain_slope(t: &Terrain, grid: &HeightField, p: Vec2) -> Option<f64>;

/// Layer index at `p` (exact rule, §2.2). Always returns an index for points inside the footprint.
pub fn terrain_layer(t: &Terrain, grid: &HeightField, p: Vec2) -> Option<usize>;
```

Algorithm `terrain_height` (exact):

```text
fx = (p.x - origin.x) / cell_m;   fz = (p.z - origin.z) / cell_m
if fx < 0 or fz < 0 or fx > nx-1 or fz > nz-1 -> None
ix = min(floor(fx), nx-2);  iz = min(floor(fz), nz-2)        // nx, nz >= 2 guarantees nx-2 >= 0
tx = fx - ix;  tz = fz - iz                                   // in [0, 1]
h00 = H[iz*nx+ix]; h10 = H[iz*nx+ix+1]; h01 = H[(iz+1)*nx+ix]; h11 = H[(iz+1)*nx+ix+1]
h = (1-tx)(1-tz)h00 + tx(1-tz)h10 + (1-tx)tz h01 + tx tz h11
return Some(base_m + height_scale * h)
```

Only `+ − × ÷ floor` are used, so the result is correctly rounded at each step. Values are in the sample's own order of
operations and must not be reassociated (contracts §10.2).

Algorithm `terrain_slope`:

```text
c = cell_m
hx+ = terrain_height(p + (c,0)); hx- = terrain_height(p - (c,0))   // one side replaced by the centre sample at a boundary
hz+ = terrain_height(p + (0,c)); hz- = terrain_height(p - (0,c))
dhdx = (hx+ - hx-) / (2c)  or  (hx+ - h0)/c  or  (h0 - hx-)/c   when only one side exists
dhdz likewise
slope = atan(sqrt(dhdx*dhdx + dhdz*dhdz))                      // elementary atan of contracts §10.3 (ADR-0015)
```

Boundary and degenerate cases, decided per axis (`h0` is the centre sample `terrain_height(p)`, `h+` and `h−` the samples at
`p + c` and `p − c` along that axis):

| Case on one axis | Derivative used |
|---|---|
| Both `h+` and `h−` exist (inside the footprint) | `(h+ − h−) / (2c)` |
| Only `h+` exists | `(h+ − h0) / c` |
| Only `h−` exists | `(h0 − h−) / c` |
| Neither exists (the axis has 2 samples, `p` strictly between them) | `0.0` |

`terrain_slope` therefore returns `Some` for every point inside the footprint and `None` outside it. The slope of an
point at least one cell from every edge of the footprint uses central differences on both axes.

```noema terrain.sampling
def terrain.grid_value :: array(f64) -> u64 -> u64 -> u64 -> f64.
terrain.grid_value(H, Nx, Ix, Iz) := array.at(H, Iz * Nx + Ix).

def terrain.height :: heightfield -> elevation_spec -> f64 -> f64 -> option(f64).
terrain.height(G, E, Px, Pz) :=
    Fx is (Px - origin_x(G)) / cell_m(G),
    Fz is (Pz - origin_z(G)) / cell_m(G),
    (   Fx < 0.0 or Fz < 0.0 or Fx > u64.to_f64(nx(G) - 1) or Fz > u64.to_f64(nz(G) - 1) -> None()
    ;   Ix is u64.min(f64.floor_to_u64(Fx), nx(G) - 2),
        Iz is u64.min(f64.floor_to_u64(Fz), nz(G) - 2),
        Tx is Fx - u64.to_f64(Ix),
        Tz is Fz - u64.to_f64(Iz),
        H00 is terrain.grid_value(heights(G), nx(G), Ix, Iz),
        H10 is terrain.grid_value(heights(G), nx(G), Ix + 1, Iz),
        H01 is terrain.grid_value(heights(G), nx(G), Ix, Iz + 1),
        H11 is terrain.grid_value(heights(G), nx(G), Ix + 1, Iz + 1),
        Hh is (1.0 - Tx) * (1.0 - Tz) * H00 + Tx * (1.0 - Tz) * H10 + (1.0 - Tx) * Tz * H01 + Tx * Tz * H11,
        Some(base_m(E) + height_scale(E) * Hh) ).

def terrain.axis_derivative :: option(f64) -> option(f64) -> f64 -> f64 -> f64.
terrain.axis_derivative(Some(Hp), Some(Hm), _, C) := (Hp - Hm) / (2.0 * C).
terrain.axis_derivative(Some(Hp), None(), H0, C) := (Hp - H0) / C.
terrain.axis_derivative(None(), Some(Hm), H0, C) := (H0 - Hm) / C.
terrain.axis_derivative(None(), None(), _, _) := 0.0.

def terrain.slope :: heightfield -> elevation_spec -> f64 -> f64 -> option(f64).
terrain.slope(G, E, Px, Pz) :=
    (   terrain.height(G, E, Px, Pz) == None() -> None()
    ;   H0 is option.value(terrain.height(G, E, Px, Pz)),
        C is cell_m(G),
        Dx is terrain.axis_derivative(terrain.height(G, E, Px + C, Pz), terrain.height(G, E, Px - C, Pz), H0, C),
        Dz is terrain.axis_derivative(terrain.height(G, E, Px, Pz + C), terrain.height(G, E, Px, Pz - C), H0, C),
        Some(math.atan(math.sqrt(Dx * Dx + Dz * Dz))) ).
```

The block states `terrain_height` and `terrain_slope` of section 2.1. The cell coordinates are `f64` quotients; `floor` is exact and its result is converted to `u64` (non-negative because `Fx >= 0.0`). `terrain.grid_value` is the row-major index `iz * nx + ix`. The bilinear sum is evaluated as the section writes it: each product `(1-tx)(1-tz)h00` is formed left to right and the four products are added left to right. `math.atan` is the elementary `atan` of contracts section 10 (ADR-0015) and `math.sqrt` is correctly rounded. `terrain.axis_derivative` is the table of boundary cases: both neighbours, only the plus side, only the minus side, or neither (value `0.0`).

### 2.2 Layer selection (exact rule)

For a point with height `h` (from `terrain_height`) and slope `s` (from `terrain_slope`):

1. If `s >= cliffs.slope_threshold_rad` and `cliffs.cliff_layer` is `Some(i)`, the result is `i`.
2. Otherwise the result is the largest index `i >= 1` such that `min_m <= h < max_m` and `s <= max_slope_rad` for layer `i`.
3. If no `i >= 1` matches, the result is `0`.

Ties are impossible: the result is the largest matching index, so later layers override earlier ones. This is the
layer-order rule of the scene: a higher layer in the list paints over a lower one where both match.

```noema terrain.layer_selection
def terrain.layer_matches :: terrain_layer -> f64 -> f64 -> bool.
terrain.layer_matches(L, H, S) := min_m(L) =< H and H < max_m(L) and S =< max_slope_rad(L).

def terrain.layer_scan :: array(terrain_layer) -> f64 -> f64 -> u64 -> u64.
terrain.layer_scan(Layers, H, S, I) :=
    (   I == 0 -> 0
    ;   terrain.layer_matches(array.at(Layers, I), H, S) -> I
    ;   terrain.layer_scan(Layers, H, S, I - 1) ).

def terrain.layer_index :: cliff_rule -> array(terrain_layer) -> f64 -> f64 -> u64.
terrain.layer_index(Cliffs, Layers, H, S) :=
    (   S >= slope_threshold_rad(Cliffs) and is_some(cliff_layer(Cliffs)) -> option.value(cliff_layer(Cliffs))
    ;   terrain.layer_scan(Layers, H, S, array.len(Layers) - 1) ).
```

The block states the layer rule of section 2.2: the cliff layer at or above the threshold slope, otherwise the largest index `i >= 1` whose range contains `h` (`min_m <= h < max_m`) and whose `max_slope_rad` is at least `s`, otherwise 0. The scan runs from the last layer down to layer 1 and stops at the first match, which is the largest index.

### 2.3 Sculpting authored terrain

`terrain.set_heights` replaces the samples of one rectangle of an authored grid (command in `commands-terrain-biome.md`).
The rectangle is given in sample indices `[ix0, ix1) × [iz0, iz1)`. Values are a row-major list of the same
size. The command validates finiteness and the range `|h| <= 4096`, then writes the samples. It changes no other
sample. Its cell count is limited by `MAX_SCULPT_CELLS = 65 536` per command.

## 3. Biomes

### type:Biome

- **Owner:** ENV

```rust
/// A biome: a rectangle of the four scene fields (elevation, slope, moisture, temperature) in which the
/// biome's rules apply. Prefix `bio`.
pub struct Biome {
    pub id: Id<Biome>,                          // prefix bio
    pub name: EnvName,
    /// Dominance: when several biomes match a point, the highest `priority` wins; ties go to the lowest `Id`.
    pub priority: u16,
    pub elevation_m: FieldRange,                // within [-4096, 4096]
    pub slope_rad: FieldRange,                  // within [0, π/2]
    pub moisture: FieldRange,                   // within [0, 1]
    pub temperature: FieldRange,                // within [0, 1]
}

// A biome has no material field. Ground colour is selected by the terrain layers (`TerrainLayer::material`), so no
// biome value can name a material that no rule reads.

pub struct FieldRange { pub min: f64, pub max: f64 }   // min <= max, both finite
```

### 3.1 Biome dominance (exact rule)

```rust
/// The biome that applies at `p`, or `None`. Evaluated for every candidate point of scatter and for every
/// `qry:biome.evaluate` request. `grid` is the sample grid of the scene's terrain: the authored grid, or for a
/// Generated terrain the generator output grid of its instance (§2, `TerrainSource::Generated`). `None` = the scene has no terrain.
pub fn biome_at(scene: &Scene, grid: Option<&HeightField>, p: Vec2) -> Option<Id<Biome>>;
```

A Generated terrain whose generator output is not readable is not evaluated here: the query answers the SYN error
`err:generator.output_not_available`. When the output is readable but its `TerrainBuild` result is absent, the query answers
`Pending` with the `TerrainBuild` request (queries.md, AC-ENV-030.2).

Algorithm: compute `h = terrain_height(terrain, grid, p)` (or `0.0` if the scene has no terrain), `s = terrain_slope(terrain, grid, p)`
(or `0.0`), `m = moisture(p)`, `t = temperature(p)`, with the terrain and `grid` of the scene. Keep each biome whose four `FieldRange`s contain the values (inclusive
bounds). Return the kept biome with the highest `priority`, ties to the lowest `Id` (ascending `raw`). If none is kept,
return `None`. The cost is `O(B)` per point with `B <= MAX_BIOMES_PER_SCENE = 64`.

A point with no terrain uses elevation `0.0` and slope `0.0`. Biomes with an elevation range not containing `0.0`
then never match such a point. This rule is stated so that a scene without terrain still has a biome decision.

## 4. Validation summary

| Check | Code |
|---|---|
| `FieldRange.min <= max`, both finite, within the field domain | `err:biome.invalid_range` |
| Biome count `<= 64` per scene | `err:biome.limit_exceeded` |
| Biome name unique in the scene | `err:biome.name_taken` |
| Terrain count `<= 1` per scene | `err:scene.limit_exceeded` (field `terrains`) |
| Heights finite and within ±4096; grid shape and `cell_m` within limits | `err:terrain.non_finite`, `err:terrain.invalid_grid` |
| Layer count `1..=16`, base layer rules, cliff layer rules | `err:terrain.layer_invalid`, `err:terrain.base_layer_invalid`, `err:terrain.cliff_layer_invalid` |
| Generated grid is a `Terrain` kind (SYN instance kind) | `err:terrain.source_mismatch` |

## 5. Edge cases

| Case | Behaviour |
|---|---|
| Query point exactly on the last sample column (`fx == nx-1`) | Inside: `ix = nx-2`, `tx = 1`. Returns the last sample. |
| Point outside the footprint but inside the scene extent | `terrain_height` is `None`; scatter candidates there are dropped; `biome_at` uses elevation `0.0`. |
| `height_scale = 0` | Every height is `base_m`; slope is `0`; all layers with `max_slope_rad > 0` match. |
| Terrain removed while scatter rules reference the terrain | Scatter rules reference the terrain implicitly (the scene's one terrain). Removal is allowed; rules then see no height (§3.1) and place nothing above `0.0` elevation ranges. |
| Layer range with `min_m == max_m` | Refused at validation (`min_m < max_m`). |

## 6. Terrain build as a job

### 6.1 Job

`JobKind::TerrainBuild` (contract issue 1 in `_interfaces.md`) turns a `Terrain` and its heights grid into the sample tables that
scatter and picking use: the heights (already a grid), a per-cell slope table and a per-cell layer table. The grid is an
input, never an output: for an Authored terrain it is the stored grid; for a Generated terrain it is the generator output.

Job chain of a Generated terrain (AC-ENV-030.2, TEST-ENV-116):

1. `cmd:generator.evaluate` (SYN, `synthesis/commands.md`) runs the instance when its status is not `Current`; the run is a SYN
   `GeneratorEval` job and ENV requests nothing for it.
2. `qry:generator.output` (SYN) reads the output that holds the `HeightGrid`; this is the grid. While it is not readable the ENV
   query returns the SYN error (queries.md), not `Pending`.
3. ENV requests `JobKind::TerrainBuild` with `TerrainBuildInput { terrain, grid }`. Its result is keyed by the canonical bytes
   of that input (incremental §4), so an edit of the generator output changes the key and nothing else.

### type:TerrainBuildInput

- **Owner:** ENV

```rust
pub struct TerrainBuildInput { pub terrain: Terrain, pub grid: HeightField }
pub struct TerrainBuildOutput {
    pub slope: Vec<f64>,                        // per sample, radians, the f64 value of terrain_slope at the sample
    pub layer: Vec<u8>,                         // per sample, index into `layers` (layers <= 16 fits u8)
}
```

Both tables are domain values held in `f64` and `u8` (contracts §10.1 applies to domain quantities; no `f32` is stored; ADR-0719 withdraws the `f32` clause of ADR-0704).
They are a derived cache, keyed by `TerrainBuildInput`, and scatter does not read them: scatter recomputes slope per
candidate with `terrain_slope` (scatter.md §4.5). A picking or preview reader may use them as lookup tables.

### 6.2 Step protocol

The build walks the samples in row-major order in steps of `TERRAIN_BUILD_ROWS = 64` rows. Each step is pure. Progress is
`rows_done / nz`. Cancellation discards the state and no output (ARCH effects-jobs.md §4).

### 6.3 Limits

Work units: `nx * nz` samples (cost class: one unit per sample). `MAX_TERRAIN_SAMPLES` applies before the job starts
(`err:terrain.invalid_grid`). Memory: `(8 + 1) * nx * nz` bytes at most (`slope` as `f64` plus `layer` as `u8`; limits §6).
