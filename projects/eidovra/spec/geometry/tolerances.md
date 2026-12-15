# Numerical tolerances and limits

Every tolerance, threshold and limit used by `geometry/` is named here once. Other files refer to these
names; they never restate a value with a different spelling. Units are given for every entry. A
tolerance is **absolute** unless its row says "relative". Domain values are `f64` (contracts §10); the
constants below are Noema constant definitions (ADR-0015), emitted as `pub const` items in the `geometry::tol`
module, and no comparison in `geometry` uses a literal that is not listed here (REQ-GEO-008).

## 1. Length, area, direction and conditioning tolerances

| Name | Value | Unit | Meaning |
|---|---|---|---|
| `GEO_EPS_POS` | `1e-9` | m | Two points closer than this are coincident. Also the touching distance for segments (planar.md REQ-GEO-013), the grid cell size for coincident-vertex counting (mesh3.md), and the slack used by the BVH traversals (spatial.md). |
| `GEO_EPS_AREA` | `1e-18` | m² | A triangle or ring whose area or signed area magnitude is at most this value is degenerate. Orientation predicates classify a cross product of magnitude at most this value as zero (planar.md, Predicates). Both are evaluated on translation-relative differences (ADR-0312), so the threshold is stated at that reference scale. The computed signed area of a ring with extent `D` and `n` vertices is within `4u(n−2)D²` of its exact value, so the degeneracy test is exact for rings with `D ≤ 1e-3 m` and `n ≤ 1024`, where that bound is at most `4.6e-19 m²` (planar.md Definitions). |
| `GEO_EPS_DIR` | `1e-12` | dimensionless | A vector whose length is below this value after the stated accumulation is degenerate and cannot be normalized (mesh3.md normals, ray direction). |
| `GEO_EPS_UNIT` | `1e-12` | dimensionless | Allowed deviation of `|q|` from 1 for quaternions and of `|n|` from 1 for unit vectors (Transform, Plane3). |
| `GEO_EPS_WEIGHT` | `1e-12` | dimensionless | Allowed deviation of a weight sum from 1 (VertexMap parents, Shape weights, interpolation). |
| `GEO_EPS_BARY` | `1e-12` | dimensionless | Barycentric tolerance for ray–triangle hits: a hit is inside when every barycentric coordinate is at least `-GEO_EPS_BARY`. Also the smallest accepted magnitude of a UV-space determinant in `mesh_surface_point` (surface.md). |
| `GEO_EPS_DET` | `1e-30` | dimensionless (absolute threshold on `det(m)`) | An affine map whose `|det(m)|` is at most this value is singular. |
| `GEO_EPS_SCALE` | `1e-8` | dimensionless | A `Transform` scale component with `|s|` below this value is singular (`err:geometry.singular_transform`). |
| `GEO_SCALE_MAX` | `1e8` | dimensionless | A `Transform` scale component with `|s|` above this value is invalid (`err:geometry.invalid_transform`). |
| `GEO_COND_MAX` | `1e3` | dimensionless | Largest accepted Frobenius condition number `κ_F(m) = ‖m‖_F · ‖adj(m)‖_F / |det(m)|` of an `Affine3` on inversion (ADR-0311). |
| `GEO_SLERP_PARALLEL_EPS` | `1e-12` | dimensionless | Rotation interpolation switches to normalized linear interpolation when `|dot| > 1 − GEO_SLERP_PARALLEL_EPS` (vectors-transform.md REQ-GEO-004). |
| `GEO_BVH_EXPAND` | `1e-8` | m | Expansion of every BVH node box on each side in the ray slab test only (spatial.md, Algorithm: BVH traversal for ray_cast). It exceeds the rounding of `lo − o` for coordinates within `GEO_COORD_LIMIT` by about a factor of 45. |
| `GEO_FRAME_TANGENT_MIN_SQ` | `1e-24` | m² | A squared length below which the second reflection of a double-reflection frame step is skipped (tube.md). |
| `GEO_COORD_LIMIT` | `1e6` | m | Every stored coordinate and translation satisfies `|x| ≤ GEO_COORD_LIMIT`. |
| `SHAPE_DIM_MIN` | `1e-6` | m | Smallest accepted shape dimension (shapes.md, tube.md). |
| `SHAPE_DIM_MAX` | `1e4` | m | Largest accepted shape dimension (shapes.md, tube.md). |
| `EXTRUDE_SCALE_MAX` | `1000` | dimensionless | Largest accepted `top_scale` of `Shape::Extrude` (shapes.md). |
| `GEO_CUT_MIN_SPACING` | `1e-6` | dimensionless (arc fraction) | Minimum distance of a tube cut from `0`, `1` and from another cut (tube.md). |
| `GEO_CHORD_MIN` | `1e-6` | m | Smallest accepted `Tessellation::max_chord_error`. |
| `GEO_CHORD_MAX` | `0.05` | m | Largest accepted `Tessellation::max_chord_error`. |
| `TUBE_SAMPLE_LENGTH` | `0.01` | m | Target arc length between tube samples before refinement (tube.md). |

Relative tolerances used in acceptance criteria (not runtime thresholds) are written in the criterion
itself with the word "relative". They are never stored as constants.

## 2. Limits

| Name | Value | Unit | Owner file |
|---|---|---|---|
| `MAX_POLYLINE_POINTS` | `65 536` | points | curves.md |
| `MAX_CURVE_POINTS` | `4 096` | control points (Catmull–Rom; Bézier is fixed) | curves.md |
| `CURVE_ARC_SAMPLES_PER_SEGMENT` | `256` | samples per segment (Bézier and Catmull–Rom only) | curves.md |
| `CURVE_RESAMPLE_MAX` | `4 096` | points returned by one `resample(n)` | curves.md |
| `MAX_POLYGON_VERTICES` | `1 024` | vertices (outer plus holes) | planar.md |
| `MAX_TRIANGULATION_VERTICES` | `1 024` | vertices accepted by the triangulation job form | planar.md |
| `TRIANGULATION_COMMAND_MAX` | `256` | vertices triangulated synchronously on the command path | planar.md |
| `MAX_HOLES` | `256` | holes | planar.md |
| `MAX_MESH_VERTICES` | `1 048 576` | vertices | mesh3.md |
| `MAX_MESH_TRIANGLES` | `2 097 152` | triangles | mesh3.md |
| `MAX_PARTS_PER_MESH` | `4 096` | distinct part ids | mesh3.md |
| `TEXEL_COUNT_MAX` | `65 535` | texels per axis | surface.md |
| `MAX_TUBE_CUTS` | `255` | cuts | tube.md |
| `MAX_TUBE_SAMPLES` | `4 096` | samples (also the upper bound of a radius profile's sample count) | tube.md |
| `TUBE_SAMPLES_MIN` | `2` | samples of an open tube (lower bound of `max_tube_samples`) | tube.md |
| `TUBE_CLOSED_SAMPLES_MIN` | `3` | samples of a closed tube | tube.md |
| `CLOSED_LOOP_POINTS_MIN` | `3` | points of a closed polyline, a closed Catmull–Rom curve, or a polygon ring (planar.md REQ-GEO-011(a), curves.md REQ-GEO-020) | curves.md |
| `LOOP_VALENCE_MIN` | `3` | valence of an interior vertex under Loop subdivision (subdivision.md REQ-GEO-054) | subdivision.md |
| `SHAPE_SIDES_MIN` | `3` | circumferential sides (lower bound of `min_sides`) | shapes.md |
| `SHAPE_SIDES_MAX` | `256` | circumferential sides (upper bound of `max_sides`) | shapes.md |
| `SHAPE_BANDS_MIN` | `4` | latitude bands (lower bound of `max_bands`) | shapes.md |
| `SHAPE_BANDS_MAX` | `256` | latitude bands (upper bound of `max_bands`, even) | shapes.md |
| `PROFILE_SAMPLES_MIN` | `2` | samples of a `RadiusProfile::Samples` | tube.md |
| `MAX_SUBDIVIDE_LEVELS` | `4` | levels | subdivision.md |
| `MAX_BVH_TRIANGLES` | `1 048 576` | triangles for which a BVH may be built | spatial.md |
| `BVH_BINS` | `16` | SAH bins per axis | spatial.md |
| `BVH_MAX_LEAF` | `4` | primitives per leaf | spatial.md |
| `BVH_MAX_DEPTH` | `64` | maximum node depth | spatial.md |
| `BVH_SAH_MAX_DEPTH` | `43` | depth from which the median rule replaces the SAH split (`BVH_MAX_DEPTH − ceil(log2 2^21)`) | spatial.md |
| `QUERY_BRUTE_FORCE_MAX_TRIANGLES` | `64` | triangles at or below which queries scan brute force | spatial.md |
| `MAX_COMMAND_GEOMETRY_TRIANGLES` | `262 144` | triangles in the result of one geometry command | commands.md |
| `MAX_PAYLOAD_LIST_ENTRIES` | `65 536` | entries of one command payload list (`moves`, `triangles`, `corners`, `new_vertices`) | commands.md |

A limit is inclusive: a value equal to the limit is accepted; a value one unit above returns
`err:geometry.limit_exceeded`, unless the owning file states a different code. Tessellation counts
that exceed a cap return `err:geometry.limit_exceeded` as stated in shapes.md REQ-GEO-041.

### 2.1 Limits table

The tolerances of section 1 and the limits of section 2 in the form of ADR-1116. The name of a limit is the lower-case form of the name above with the prefix `limit.geo_` (a name that already starts with `GEO_` keeps one prefix). A decision table names a limit by this atom (`mechanical-forms.md` section 6.3). The values are the same numbers as the tables above, written without separators; an `f64` value is the double nearest to the decimal numeral and a limit is inclusive (see below).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.geo_eps_pos` | `1e-9` | m | `REQ-GEO-008` |
| `limit.geo_eps_area` | `1e-18` | m² | `REQ-GEO-008` |
| `limit.geo_eps_dir` | `1e-12` | dimensionless | `REQ-GEO-008` |
| `limit.geo_eps_unit` | `1e-12` | dimensionless | `REQ-GEO-008` |
| `limit.geo_eps_weight` | `1e-12` | dimensionless | `REQ-GEO-008` |
| `limit.geo_eps_bary` | `1e-12` | dimensionless | `REQ-GEO-008` |
| `limit.geo_eps_det` | `1e-30` | dimensionless (absolute threshold on `det(m)`) | `REQ-GEO-008` |
| `limit.geo_eps_scale` | `1e-8` | dimensionless | `REQ-GEO-008` |
| `limit.geo_scale_max` | `1e8` | dimensionless | `REQ-GEO-008` |
| `limit.geo_cond_max` | `1e3` | dimensionless | `REQ-GEO-008` |
| `limit.geo_slerp_parallel_eps` | `1e-12` | dimensionless | `REQ-GEO-008` |
| `limit.geo_bvh_expand` | `1e-8` | m | `REQ-GEO-008` |
| `limit.geo_frame_tangent_min_sq` | `1e-24` | m² | `REQ-GEO-008` |
| `limit.geo_coord_limit` | `1e6` | m | `REQ-GEO-008` |
| `limit.geo_shape_dim_min` | `1e-6` | m | `REQ-GEO-008` |
| `limit.geo_shape_dim_max` | `1e4` | m | `REQ-GEO-008` |
| `limit.geo_extrude_scale_max` | `1000` | dimensionless | `REQ-GEO-008` |
| `limit.geo_cut_min_spacing` | `1e-6` | dimensionless (arc fraction) | `REQ-GEO-008` |
| `limit.geo_chord_min` | `1e-6` | m | `REQ-GEO-008` |
| `limit.geo_chord_max` | `0.05` | m | `REQ-GEO-008` |
| `limit.geo_tube_sample_length` | `0.01` | m | `REQ-GEO-008` |
| `limit.geo_max_polyline_points` | `65536` | points | `REQ-GEO-008` |
| `limit.geo_max_curve_points` | `4096` | control points (Catmull–Rom; Bézier is fixed) | `REQ-GEO-008` |
| `limit.geo_curve_arc_samples_per_segment` | `256` | samples per segment (Bézier and Catmull–Rom only) | `REQ-GEO-008` |
| `limit.geo_curve_resample_max` | `4096` | points returned by one `resample(n)` | `REQ-GEO-008` |
| `limit.geo_max_polygon_vertices` | `1024` | vertices (outer plus holes) | `REQ-GEO-008` |
| `limit.geo_max_triangulation_vertices` | `1024` | vertices accepted by the triangulation job form | `REQ-GEO-008` |
| `limit.geo_triangulation_command_max` | `256` | vertices triangulated synchronously on the command path | `REQ-GEO-008` |
| `limit.geo_max_holes` | `256` | holes | `REQ-GEO-008` |
| `limit.geo_max_mesh_vertices` | `1048576` | vertices | `REQ-GEO-008` |
| `limit.geo_max_mesh_triangles` | `2097152` | triangles | `REQ-GEO-008` |
| `limit.geo_max_parts_per_mesh` | `4096` | distinct part ids | `REQ-GEO-008` |
| `limit.geo_texel_count_max` | `65535` | texels per axis | `REQ-GEO-008` |
| `limit.geo_max_tube_cuts` | `255` | cuts | `REQ-GEO-008` |
| `limit.geo_max_tube_samples` | `4096` | samples (also the upper bound of a radius profile's sample count) | `REQ-GEO-008` |
| `limit.geo_tube_samples_min` | `2` | samples of an open tube (lower bound of `max_tube_samples`) | `REQ-GEO-008` |
| `limit.geo_tube_closed_samples_min` | `3` | samples of a closed tube | `REQ-GEO-008` |
| `limit.geo_closed_loop_points_min` | `3` | points of a closed polyline, a closed Catmull–Rom curve, or a polygon ring (planar.md REQ-GEO-011(a), curves.md REQ-GEO-020) | `REQ-GEO-008` |
| `limit.geo_loop_valence_min` | `3` | valence of an interior vertex under Loop subdivision (subdivision.md REQ-GEO-054) | `REQ-GEO-008` |
| `limit.geo_shape_sides_min` | `3` | circumferential sides (lower bound of `min_sides`) | `REQ-GEO-008` |
| `limit.geo_shape_sides_max` | `256` | circumferential sides (upper bound of `max_sides`) | `REQ-GEO-008` |
| `limit.geo_shape_bands_min` | `4` | latitude bands (lower bound of `max_bands`) | `REQ-GEO-008` |
| `limit.geo_shape_bands_max` | `256` | latitude bands (upper bound of `max_bands`, even) | `REQ-GEO-008` |
| `limit.geo_profile_samples_min` | `2` | samples of a `RadiusProfile::Samples` | `REQ-GEO-008` |
| `limit.geo_max_subdivide_levels` | `4` | levels | `REQ-GEO-008` |
| `limit.geo_max_bvh_triangles` | `1048576` | triangles for which a BVH may be built | `REQ-GEO-008` |
| `limit.geo_bvh_bins` | `16` | SAH bins per axis | `REQ-GEO-008` |
| `limit.geo_bvh_max_leaf` | `4` | primitives per leaf | `REQ-GEO-008` |
| `limit.geo_bvh_max_depth` | `64` | maximum node depth | `REQ-GEO-008` |
| `limit.geo_bvh_sah_max_depth` | `43` | depth from which the median rule replaces the SAH split (`BVH_MAX_DEPTH − ceil(log2 2^21)`) | `REQ-GEO-008` |
| `limit.geo_query_brute_force_max_triangles` | `64` | triangles at or below which queries scan brute force | `REQ-GEO-008` |
| `limit.geo_max_command_geometry_triangles` | `262144` | triangles in the result of one geometry command | `REQ-GEO-008` |
| `limit.geo_max_payload_list_entries` | `65536` | entries of one command payload list (`moves`, `triangles`, `corners`, `new_vertices`) | `REQ-GEO-008` |

## 3. Requirement

### REQ-GEO-008 — Named tolerances are the only numeric thresholds in geometry

- **Statement:** Every threshold, tolerance, range bound and limit used by `geometry/` is one of the names in
  this file, with the value and unit shown. Code in `geometry` compares against these constants and against no
  other literal bound. Each name appears exactly once in `geometry::tol` and is referenced by name from every
  file that uses it. Integer range bounds (for example `min_sides` in `3..=256`) are named too.
- **Priority:** must

#### AC-GEO-008.1 — No unnamed threshold literal exists

- **Criterion:** A static scan of the emitted Rust of every `geometry` crate, and of the Noema definitions that it
  emits from (ADR-0015), finds zero floating-point or integer literals that are the bound of an ordering or equality
  comparison and are not a `geometry::tol` constant. The complete list of literals allowed as comparison bounds is
  `0`, `1`, `2`, `0.5` and `0.0`. Literals that are coefficients of a published formula are arithmetic, not bounds,
  and are exempt by the names of the formula: the Loop weights `3/8`, `1/8`, `5/8`, `3/4`, `1/4` and `3/16`; the
  `π` constant `core::f64::consts::PI`; the Loop `β_n` constants; the rounding-bound factors `4u`, `8u` and `2` of
  spatial.md and planar.md. Every other literal in a comparison is a named constant of this file. The scan reports
  zero hits on the native build.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(L, geo.comparison_bound_literal_in_emitted_code,
        holds(geo.is_geometry_tol_constant(L)
              or geo.literal_value(L) == 0.0 or geo.literal_value(L) == 1.0 or geo.literal_value(L) == 2.0 or geo.literal_value(L) == 0.5)).
evidence := static("static scan of the emitted Rust of every geometry crate, and of the Noema definitions it emits from (ADR-0015), on the native build: every literal that is the bound of an ordering or equality comparison is a geometry::tol constant or one of 0, 1, 2, 0.5 and 0.0; coefficients of the published formulas are exempt").
```

#### AC-GEO-008.2 — Constants match this file

- **Criterion:** A unit test reads every `pub const` of `geometry::tol` and every limit of §2 and compares its
  value and type to the tables in this file (`f64` for tolerances, `u32`/`usize`/`u8` for limits). All entries
  agree in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, geo.tol_constant_or_limit,
        holds(geo.const_value(C) == geo.table_value(C)) & holds(geo.const_type(C) == geo.table_type(C))).
evidence := exhaustive.
```

## References

- IEEE 754-2019, correctly rounded `+ − × ÷ sqrt` (contracts §10.2).
- Unit roundoff `u = 2^-53` for binary64 is used in the error bounds of planar.md and mesh3.md.
