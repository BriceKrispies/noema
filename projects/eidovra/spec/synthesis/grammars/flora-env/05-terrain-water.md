# 05 — Terrain formation and water body grammars

Terrain formations produce a heightfield with per-cell region labels: mesas, cliffs, dunes, hills and banks. Water bodies
are carved from a heightfield basin or drawn from an outline, and they produce a water surface heightfield, a shoreline
and a PHY water height field (ADR-0290, ADR-0606). Both libraries share the value-noise primitive defined in 01a §4.3
and the `HeightGrid` type of §1.1.

## 1. Terrain formation

### 1.1 Plan

### type:TerrainFormationPlan

- **Owner:** GRM

```rust
pub struct TerrainFormationPlan {
    pub header: GrmPlanHeader,              // kind must be GrmKind::TerrainFormation
    pub run: GrmRunInput,                        // 01 §1.3: seed, art direction, ordinal base
    pub formation: FormationKind,
    pub grid_exponent: u32,                 // grid samples per side = 2^k + 1
    pub extent_m: f64,                      // horizontal side length of the square domain
    pub height_m: f64,                      // maximum shape height
    pub relief_m: f64,                      // amplitude of the fractal relief added to the shape
    pub relief_wavelength_m: f64,           // base wavelength of the relief noise
    pub relief_octaves: u32,
    pub relief_lacunarity: f64,
    pub relief_gain: f64,
    pub erosion_iterations: u32,            // thermal erosion passes (§1.4)
    pub talus_slope: f64,                   // maximum stable slope, rise over run
    pub erosion_rate: f64,                  // fraction of excess moved per pass
    pub strata_layers: u32,                 // colour bands by height (§1.6); 0 gives band 0 everywhere
}

pub enum FormationKind {
    Hill { falloff_power: f64 },                              // payload rows in §1.2a
    Mesa { plateau_fraction: f64, terrace_levels: u32 },
    Cliff { width_fraction: f64 },
    Dune { ridge_angle_rad: f64, ridge_wavelength_m: f64 },
    Bank { slope_direction_rad: f64 },
}

pub struct HeightGrid {
    pub size: u32,                  // samples per side, 2^k + 1
    pub cell_m: f64,                // extent_m / (size - 1) for a terrain; grid spacing for other grids
    pub heights: Vec<f64>,          // row-major, index = j * size + i (i along x, j along z), metre, finite
    pub regions: Vec<RegionKind>,   // same indexing; 01 §8.2 vocabulary
    pub bands: Vec<u8>,             // same indexing; strata colour band of §1.6, < strata_layers (or 0)
}
```

| Field | Unit | min | default | max | jitter |
|---|---|---|---|---|---|
| `grid_exponent` | Count | 4 | 7 | 9 | 0.00 |
| `extent_m` | Metre | 2.0 | 64.0 | 512.0 | 0.15 |
| `height_m` | Metre | 0.5 | 12.0 | 200.0 | 0.20 |
| `relief_m` | Metre | 0.0 | 1.2 | 20.0 | 0.20 |
| `relief_wavelength_m` | Metre | 4.0 | 40.0 | 400.0 | 0.10 |
| `relief_octaves` | Count | 1 | 5 | 8 | 0.00 |
| `relief_lacunarity` | Fraction | 1.5 | 2.0 | 3.0 | 0.00 |
| `relief_gain` | Ratio | 0.2 | 0.5 | 0.8 | 0.00 |
| `erosion_iterations` | Count | 0 | 40 | 200 | 0.00 |
| `talus_slope` | Fraction | 0.3 | 0.7 | 1.2 | 0.10 |
| `erosion_rate` | Ratio | 0.0 | 0.3 | 0.5 | 0.00 |
| `strata_layers` | Count | 0 | 4 | 12 | 0.00 |

### 1.2a Formation payload rows

Each payload field of `FormationKind` is a `ParamRow` row (01 §2.1). The default is used when the formation is
selected and the field is not given explicitly.

| Field (variant) | Unit | min | default | max | jitter |
|---|---|---|---|---|---|
| `falloff_power` (Hill) | Fraction | 1.0 | 2.0 | 4.0 | 0.00 |
| `plateau_fraction` (Mesa) | Ratio | 0.3 | 0.6 | 0.9 | 0.00 |
| `terrace_levels` (Mesa) | Count | 2 | 4 | 8 | 0.00 |
| `width_fraction` (Cliff) | Ratio | 0.05 | 0.25 | 0.5 | 0.00 |
| `ridge_angle_rad` (Dune) | Radian | 0.0 | 0.0 | 3.141592653589793 | 0.00 |
| `ridge_wavelength_m` (Dune) | Metre | 2.0 | 40.0 | 200.0 | 0.00 |
| `slope_direction_rad` (Bank) | Radian | 0.0 | 0.0 | 6.283185307179586 | 0.00 |

Relations (failure `err:grm.param_relation_violated`):

- `relief_m <= height_m` (relief never exceeds the shape height, so the shape stays the dominant term).
- Erosion work: `(2^grid_exponent + 1)^2 * erosion_iterations <= MAX_WORK_UNITS`. One unit is counted per cell per pass
  (§1.4), so this is the largest work the erosion can reach. For `grid_exponent = 9` the cell count is 263 169 and the
  largest admissible `erosion_iterations` is 189 (263 169 × 189 = 49 738 941 ≤ 50 000 000; 190 gives 50 002 110, which
  fails). For `grid_exponent = 8` (66 049 cells) and `erosion_iterations = 200`, the work is 13 209 800 and passes.

### 1.2 Stages

| Stage | Behaviour |
|---|---|
| `Envelope` | Grid size `n = 2^grid_exponent + 1`, `cell_m = extent_m / (n - 1)`. Check `n * n <= MAX_HEIGHTFIELD_CELLS`. |
| `Skeleton` | Base heightfield: the shape function of §1.3 plus the relief of §1.5. No skeleton. |
| `Surface` | Thermal erosion (§1.4) on the base heightfield, then the `HeightGrid` part. |
| `Materials` | Region and strata band per cell (§1.6). |
| `Colliders` | Heightfield collider of the eroded grid (08 §5.4). |
| `Readability` | 09 §5 (terrain rules): the single terrain part is mandatory. |
| `Assemble` | 01 §5. |

Used stages: `Envelope`, `Skeleton`, `Surface`, `Materials`, `Colliders`, `Readability`, `Assemble`. `Displace` is not
used: terrain relief is part of the base heightfield, because the canonical stage order of 01 §3 places `Surface` before
`Displace`, and erosion must act on the relief. `Radii`, `Foliage` and `Physics` are skipped for this kind. The fingerprint
refinement of 01 §7.2 for this kind is: `relief_*` fields first affect `Skeleton`; `erosion_*`, `talus_slope` first affect
`Surface`; `strata_layers` first affects `Materials`; `grid_exponent` and `extent_m` first affect `Envelope`.

### 1.3 Shape functions

Grid coordinates: sample `(i, j)` with `i` along x and `j` along z, `i, j` in `0 .. n`. Normalised coordinates:
`x = (2 i / (n - 1)) - 1`, `z = (2 j / (n - 1)) - 1`, in `[-1, 1]`. Radius `r = sqrt(x*x + z*z)`, clamped to 1 for the Hill
and Mesa shapes beyond the unit disc. Smoothstep: `ss(e0, e1, x) = t*t*(3 - 2t)`, `t = clamp((x - e0) / (e1 - e0), 0, 1)`.

| Formation | Shape `s(x, z)` in `[0, 1]` | Height `h = height_m * s` |
|---|---|---|
| Hill | `max(0, 1 - r)^p`, `p = falloff_power` | |
| Mesa | `q = clamp((1 - r) / (1 - plateau_fraction), 0, 1)`; `s = floor(q * L) / L`, `L = terrace_levels` | |
| Cliff | `c = x * 0.5 + 0.5` (the step runs across x); `s = ss(0.5 - w/2, 0.5 + w/2, c)`, `w = width_fraction` | |
| Dune | `u = x cos(theta) + z sin(theta)`, `lambda_n = 2 * ridge_wavelength_m / extent_m`; `s = (0.5 + 0.5 cos(2 pi u / lambda_n)) * max(0, 1 - r)`, `theta = ridge_angle_rad` | |
| Bank | `c = x cos(phi) + z sin(phi)`; `s = clamp(0.5 + 0.5 c, 0, 1)`, `phi = slope_direction_rad` | |

`lambda_n` is the ridge wavelength in normalised units, where the normalised domain `[-1, 1]` spans `extent_m`: a length `L`
maps to `2 L / extent_m`. The value `2 pi u / lambda_n` is passed to `cos`.

`cos`, `sin` and `pi` come from `eidovra-math` (contracts §10.3); `sqrt` is correctly rounded and used directly.

### 1.4 Thermal erosion

Input: height grid `H`. Output: height grid `H'`. Repeat `erosion_iterations` times; each pass uses a second buffer
(synchronous update), so pass results do not depend on visit order.

For each cell `c` and each of its 8 neighbours `d` (in the order N, NE, E, SE, S, SW, W, NW):

```
diff_d  = H[c] - H[d]            # positive when the neighbour is lower
dist_d  = cell_m * (1 or sqrt(2))
slope_d = diff_d / dist_d
```

Let `d*` be the neighbour with the largest `slope_d` (ties: first in the order above). If `slope_d* > talus_slope`, move
`m = erosion_rate * (diff_d* - talus_slope * dist_d*) / 2` from `c` to `d*`. Cell `c` never loses more than it has:
`m = min(m, H[c] - min_d H[d])`, where the minimum is over the in-grid neighbours of `c`. Each cell gives at most once per
pass (only to its own `d*`), so this single clamp keeps every cell at or above its lowest neighbour. Updates are
accumulated as `delta[c] -= m` and `delta[d*] += m` into an accumulator, applied after the pass. Total height is conserved
by construction.

Work: one unit per cell per pass (01 §8.1), subject to the relation of §1.2a. Edge cells use only in-grid neighbours.

### 1.5 Relief

Relief is the 2D fractal value noise of 01a §4.3 with seed `S(skeleton, relief)`, `N = relief_octaves`, lacunarity
`relief_lacunarity`, gain `relief_gain`. Sample `(x, z)` has world position `(x_w, z_w) = (x * extent_m / 2, z * extent_m / 2)`,
and the noise is evaluated at `(x_w / relief_wavelength_m, z_w / relief_wavelength_m)`. The base wavelength is therefore
`relief_wavelength_m` in world units.

The base heightfield is `H = height_m * s + relief_m * n`, with `n` in `[-1, 1]` (01a §4.3). It is computed in `Skeleton`,
so erosion in `Surface` acts on shape plus relief.

### 1.6 Region labels

For each cell after erosion, slope `g` is the largest absolute difference to its 4-neighbours divided by `cell_m` (edge
cells use available neighbours). Rules are evaluated in this order; the first that matches applies.

| Condition | Region |
|---|---|
| `g > talus_slope` | `Rock` |
| Formation is `Dune` | `Sand` |
| otherwise | `Soil` |

The region is written to `HeightGrid.regions`. Every `Dune` cell with `g <= talus_slope` is sand, and steep cells of any
formation are rock.

Strata bands. Let `H_min` and `H_max` be the minimum and maximum of the grid after erosion, and `L = strata_layers`. If
`L == 0`, every band is `0`. Otherwise the band of cell `c` is `b = min(L - 1, floor((H[c] - H_min) / (H_max - H_min + 1e-12) * L))`,
stored in `HeightGrid.bands`. The constant `1e-12` keeps the division finite for a flat grid; it is part of the spec. The
band index is an index into ART's colour ramp for the terrain material (09 §4); GRM never names a colour. If the ramp is
shorter, 09 R4 clamps each band, including every `HeightGrid.bands` entry.

### 1.7 Output

- `parts`: one Heightfield part (`PartGeometry::Heightfield { grid }`), key `terrain.surface`, ordinal 0, with `material`
  `None` (regions are per cell) and `transform` = translation `(-extent_m / 2, 0, -extent_m / 2)` (01 §6).
- `physics`: none (terrain is static).
- `colliders`: one PHY heightfield collider built from the eroded grid in the `Colliders` stage (08 §5.4). Terrain is always
  collidable (08 §6.2).
- `wind`: `None`.

### 1.8 Composition is not a grammar function

A formation is a standalone grid. Placing a formation on a terrain, which samples the base grid at the formation's cells and
chooses how heights, regions and bands combine, is not defined by GRM. It is ENV's composition (`environments/`), which
consumes `HeightGrid` as its source (`_interfaces.md`). No GRM output depends on a base terrain.

## 2. Water body

### 2.1 Plan

### type:WaterBodyPlan

- **Owner:** GRM

```rust
pub struct WaterBodyPlan {
    pub header: GrmPlanHeader,              // kind must be GrmKind::WaterBody
    pub run: GrmRunInput,                        // 01 §1.3: seed, art direction, ordinal base
    pub source: WaterSource,
    pub level_m: f64,                       // water surface height, same datum as the terrain
    pub min_depth_m: f64,                   // region threshold: wet cells deeper than this take WaterBody (§2.6)
    pub shoreline_band_m: f64,              // width of the shoreline band on the surface
    pub depth_colour_levels: u32,           // colour bands by depth
    pub physics_enabled: bool,
}

pub enum WaterSource {
    Basin { grid: HeightGrid },             // the basin is the terrain grid below level_m (§2.2)
    Outline { ring: Vec<Vec2>, floor_m: f64 }, // planar outline (GEO Vec2 ring), flat floor at floor_m (§2.3)
}
```

| Field | Unit | min | default | max | jitter |
|---|---|---|---|---|---|
| `level_m` | Metre | -200.0 | 2.0 | 200.0 | 0.00 |
| `min_depth_m` | Metre | 0.05 | 0.5 | 10.0 | 0.00 |
| `shoreline_band_m` | Metre | 0.02 | 0.08 | 0.5 | 0.10 |
| `depth_colour_levels` | Count | 2 | 4 | 6 | 0.00 |
| `floor_m` (Outline) | Metre | -200.0 | -1.0 | 200.0 | 0.00 |
| `physics_enabled` | Bool | - | true | - | 0.00 |

The flow and wave fields of earlier drafts are removed. Water does not flow and has no analytic wave (ADR-0290, ADR-0606).
Its motion is PHY's height-field model, which takes the surface grid of §2.6 as its initial state.

Relations (failure `err:grm.param_relation_violated`):

- Outline: `floor_m < level_m`. Otherwise the outline has no wet cell, and the maximum depth of §2.5 would be zero.

The outline ring has 3 to 512 vertices, must be simple and have non-zero area; otherwise the error is
`err:grm.footprint_invalid` with `reason` one of `vertex_count`, `self_intersection`, `zero_area`.

Simplicity predicate. Let `orient(p, q, r)` be the sign of `(q - p) x (r - p)` computed exactly by the expansion
arithmetic of Shewchuk (1997), which uses only `+ - *` (contracts §10.2) and so yields the exact sign for every f64 input.
For every pair of non-adjacent edges `(a, b)` and `(c, d)` (edge indices `i < j`, skipping pairs that share a vertex index),
with `o1 = orient(a, b, c)`, `o2 = orient(a, b, d)`, `o3 = orient(c, d, a)`, `o4 = orient(c, d, b)`:

- if `o1 = o2 = o3 = o4 = 0` (the four points are collinear), the edges intersect if and only if their closed intervals of x
  and of z both overlap; touching counts;
- otherwise the edges intersect if and only if `o1 * o2 <= 0` and `o3 * o4 <= 0`, with the product taken on signs.

Area is the shoelace sum `sum (x_i * z_(i+1) - x_(i+1) * z_i) / 2`, and zero area means its absolute value is `0`. Pairs are
visited in ascending `(i, j)` order; the first failing pair is reported.

### 2.2 Basin carving (Envelope, Skeleton)

Requires `Basin { grid }`. Validation of the grid, before any stage runs:

1. `grid.size` is `2^k + 1` with `4 <= k <= 9` and `size * size <= MAX_HEIGHTFIELD_CELLS`, else
   `err:grm.heightfield_size_invalid` with `{size}`.
2. `heights`, `regions` and `bands` each have `size * size` entries, else `err:grm.grid_invalid` with
   `{reason: "length"}`.
3. Every height is finite, else `err:grm.nonfinite_value`.
4. Every region is `Soil`, `Sand` or `Rock` (the terrain vocabulary of §1.6), else `err:grm.grid_invalid` with
   `{reason: "region"}`.
5. `cell_m` is finite and `> 0`.

The input `bands` are not used: the water computes its own colour bands (§2.5).

Let `H_min` and `H_max` be the grid's extremes. If `level_m <= H_min` or `level_m >= H_max`, fail with
`err:grm.water_level_outside_basin` (no water, or the basin would overflow the domain).

Wet cells: `W = { c : H[c] < level_m }`. Only the connected component (4-connectivity) containing the lowest cell is kept, so
disconnected puddles lower in the grid do not appear. The lowest cell is the cell of minimum height; among equal minima, the
cell with the smallest row-major index `j * size + i` is chosen. Flood fill is a BFS from that cell, visiting neighbours in
N, E, S, W order, using a `VecDeque` (deterministic).

Depth: `depth[c] = level_m - H[c]` for wet cells of the kept component.

### 2.3 Outline water

Wet cells are all cells whose centre lies inside the ring (even-odd rule, with a boundary rule that points on an edge count as
inside). The grid is a `HeightGrid` built over the ring's bounding box, square, with `grid_exponent = 6` (65 samples per
side). Its side is `side = max(width, depth)` of the bounding box (`Aabb2::from_points(ring)`, non-empty because §2.1 requires
3 to 512 vertices), and `cell_m = side / 64`. Its minimum corner is the object-space origin of §2.8. Heights inside the ring are `floor_m` and outside the ring are
`level_m`. Depth is `level_m - floor_m` on wet cells, which is positive by the relation of §2.1.

### 2.4 Shoreline

A cell is a shoreline cell if it is wet and at least one of its 4-neighbours is dry or outside the grid. Shoreline band cells
are the wet cells within `shoreline_band_m` of a shoreline cell, measured by a multi-source BFS in grid steps: the band is the
set of wet cells with BFS distance `<= ceil(shoreline_band_m / cell_m)`.

The shoreline polyline is the contour of the wet/dry boundary. The scalar field for marching squares is `f(c) = depth[c]` for
cells of the kept component and `f(c) = -1` for every other cell, so wet means `f > 0`, and the contour is the iso-level `0`.
Cells are sampled at their centres.

Crossing point. On an edge between two adjacent cell centres `c_a` and `c_b` whose values have opposite sides of zero (one
wet, `f_a > 0`, and one dry, `f_b = -1`), the contour crosses at `t = f_a / (f_a - f_b)` from `c_a`, so the point is
`c_a + t (c_b - c_a)`. Because `f_a - f_b > 0` in this case, the division is defined and `t` lies in `(0, 1)`.

The 16-case table is standard. At a saddle cell (two diagonal corners wet, two dry) the mean `m` of the four corner values
decides: if `m > 0` the wet corners are joined through the centre, otherwise they are separated. Segments are chained by their
shared endpoints. A chain starts at the segment with the smallest `(row, column, edge)` key, where edges are numbered 0 (top),
1 (right), 2 (bottom), 3 (left), and proceeds deterministically. A closed chain repeats its start point once at the end in the
`Polyline` output.

### 2.5 Colour bands

Let `max_depth` be the largest depth of the kept component. The component contains the lowest cell (basin) or is the whole
interior (outline), and its depth is strictly positive, so `max_depth > 0` and the division is defined (INV-GRM-541).

`colour_band(c) = min(depth_colour_levels - 1, floor(depth[c] / max_depth * depth_colour_levels))` for wet cells of the kept
component. Dry cells carry band `0`. The band of each wet cell is stored in `HeightGrid.bands` of the surface part (§2.6).

### 2.6 Output

- `parts`:
  - one Heightfield part for the surface, key `water.surface`, ordinal 0. Its heights are `level_m` on every wet cell. On a dry
    cell the height is the basin height `H` for a basin and `level_m` for an outline. Its regions are `Shoreline` on the band
    of §2.4, `WaterBody` on wet cells with `depth > min_depth_m` that are not in the band, `WaterSurface` on the other wet
    cells, and for dry cells the terrain regions of the basin grid (`Soil` for an outline). Its part transform places the grid
    origin at the object-space origin of §2.8: the identity for a basin, and `(min x, 0, min z)` of the ring's bounding box for an
    outline. `material` is `None`.
  - one Polyline part per shoreline chain (radius `shoreline_band_m / 2` on every point), key `water.shoreline`, region
    `Shoreline`, material `Shoreline`.
- `fluids`: when `physics_enabled`, one `FluidRegion { water, flow }` (physics/forces-fields.md §7a; ADR-0290). `water` is the
  `DisplacementFieldSpec` of kind `FieldKind::Water` built from the surface heightfield and the level, and `flow` is `(0, 0)`,
  because water does not flow. The region carries no wave parameters.
- `colliders`: a trigger heightfield of the floor (08 §5.4), when `physics_enabled`. The floor is `H` for a basin and `floor_m`
  inside the ring with `level_m` outside for an outline.
- `wind`: `None`.

### 2.7 Wave motion is PHY's

GRM defines no wave formula and no flow field. ADR-0290 records why: the analytic deep-water wave of earlier drafts and the flow
semantics were a second water response that PHY does not implement. The surface grid of §2.6 and the level are the only water
values GRM emits; the evolution of the surface is the five-point height field of ADR-0606, owned by PHY (`physics/`).

### 2.8 Object-space origin of the water grids

`HeightGrid` carries no origin field (§1.1). The origin of a water surface grid is therefore declared here, in the object's local
XZ frame in metres, and it is carried by the part transform of §2.6, not by the grid. It is a function of the plan's `WaterSource`
alone, so ENV reads it from the plan without evaluating a generator.

| `WaterSource` | Origin `(x, z)` of the surface grid | Part transform translation |
|---|---|---|
| `Basin { grid }` | `(0, 0)`, the minimum corner of the grid | none: the identity transform |
| `Outline { ring, floor_m }` | the minimum corner of `Aabb2::from_points(ring)` | `(min x, 0, min z)` |

The origin is the one of the `water.surface` part. The floor trigger heightfield of §2.6 uses the same origin. Cell size and
dimensions of the surface grid are `grid.cell_m` and `(grid.size, grid.size)` for a basin, and `side / 64` and `(65, 65)` for an
outline (§2.3). The consumer of these values is ENV (`environments/interaction-physics.md` §5), which maps them to the origin, cell
size and dimensions of the water displacement field.

## 3. Shared rules

- Both libraries emit a `HeightGrid` for the terrain or the basin. The grid's `size` obeys §1.1 and §2.2.
- `RegionKind` values used: `Soil`, `Sand`, `Rock`, `WaterSurface`, `WaterBody`, `Shoreline`.
- Heightfield grids are placed by the part transform as stated in `01 §6`.

## 4. Edge cases

| Case | Required behaviour |
|---|---|
| `relief_m == 0` | No relief; shape and erosion only. |
| `erosion_iterations == 0` | No erosion; the grid is the shape plus relief. |
| `talus_slope` above the steepest cell slope | No cell moves; the grid is unchanged by erosion. |
| `FormationKind::Mesa` with `terrace_levels == 2` | Two steps; valid. |
| Water basin with a single lowest cell | Component is that cell; depth is positive; band count applies. Valid. |
| Water level equal to a sample height exactly | Strict inequality `H < level_m`; cell is dry. |
| Outline with `floor_m >= level_m` | Rejected by the relation of §2.1 (`err:grm.param_relation_violated`). |
| Basin with a flat grid (all heights equal) | Lowest cell is the smallest row-major index; the level test of §2.2 fails for any level outside the range. |

## References

- Thermal erosion as a talus-threshold rule: the rule of §1.4 is this specification's; it follows the general "move material
  from steep cells to lower neighbours" family and states every parameter.
- Marching squares: standard 16-case table; the saddle rule of §2.4 and the crossing rule are this specification's choices.
- Shewchuk, "Adaptive Precision Floating-Point Arithmetic and Fast Robust Geometric Predicates", Discrete & Computational
  Geometry 18(3), 1997, DOI 10.1007/PL00009321: exact orientation sign (§2.1).
- ADR-0606 (water height field, PHY) and ADR-0290 (grammar water).
