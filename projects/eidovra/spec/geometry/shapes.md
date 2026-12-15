# Shapes: analytic primitives, extrusion and tessellation

A `Shape` is a parametric volumetric description: a closed set of analytic primitives, a tube swept along a curve
(`tube.md`), and an extruded planar polygon. It has no constructive solid geometry and no signed-distance fields
(ADR-0304). A shape is the authored form. Its triangles are *derived* by tessellation with the parameters of
`type:Tessellation`. Converting a shape into an editable `Mesh3` is an explicit bake (`commands.md`,
`geometry.bake_shape`).

## Definitions

### type:Shape

- **Owner:** GEO

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum Shape {
    /// Sphere centred at the origin.
    Sphere { radius: f64 },
    /// Axis-aligned ellipsoid centred at the origin with semi-axes `radii`.
    Ellipsoid { radii: Vec3 },
    /// Axis-aligned box centred at the origin with half extents `half_extents`.
    Box { half_extents: Vec3 },
    /// Capsule along +Y: a cylinder of half length `half_length` with hemispherical caps of radius `radius`.
    /// `half_length == 0` is a sphere.
    Capsule { radius: f64, half_length: f64 },
    /// Frustum along +Y from y = −half_height (radius `radius_bottom`) to y = +half_height (radius `radius_top`).
    /// Equal radii give a cylinder; a zero radius gives an apex.
    Frustum { radius_bottom: f64, radius_top: f64, half_height: f64 },
    /// Tube swept along `curve` with a radius profile, optional cuts, and end caps (tube.md).
    Tube { curve: Curve3, radius: RadiusProfile, cuts: Vec<f64>, caps: CapKind },
    /// A planar polygon in the plane z = 0 extruded along z by `height`, with the top outline scaled by `top_scale`
    /// about the origin.
    Extrude { polygon: Polygon, height: f64, top_scale: f64 },
    /// Profile `(x = radius, y = height)` revolved about the Y axis (REQ-GEO-055). Polyline2 is the planar type of curves.md.
    Lathe { profile: Polyline2 },
}
```

### type:RadiusProfile

- **Owner:** GEO

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum RadiusProfile {
    Constant(f64),
    /// Linear in arc-length fraction s ∈ [0, 1]: r(s) = start + (end − start)·s.
    Linear { start: f64, end: f64 },
    /// Piecewise-linear samples at s_k = k/(n−1), n = len, with PROFILE_SAMPLES_MIN ≤ n ≤ MAX_TUBE_SAMPLES.
    Samples(Vec<f64>),
}
```

### type:CapKind

- **Owner:** GEO

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CapKind {
    /// No caps. An open curve gives an open tube (class Surface). A closed curve gives a closed loop (class Solid,
    /// tube.md REQ-GEO-044).
    None,
    /// Flat disc caps with a centre vertex; class Solid. Requires an open curve.
    Flat,
    /// Hemispherical caps built from latitude rings; class Solid. Requires an open curve.
    Round,
}
```

### type:Tessellation

- **Owner:** GEO

Parameters that turn a `Shape` into a `Mesh3`. The defaults are part of the specification and are the values used by
every `bake` unless a command overrides them.

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Tessellation {
    pub max_chord_error: f64,   // metres; default 0.0005 (0.5 mm); range [GEO_CHORD_MIN, GEO_CHORD_MAX]
    pub min_sides: u16,         // default 8;    range [SHAPE_SIDES_MIN, SHAPE_SIDES_MAX]
    pub max_sides: u16,         // default 256;  range [min_sides, SHAPE_SIDES_MAX]
    pub max_bands: u16,         // even; default 256; range [SHAPE_BANDS_MIN, SHAPE_BANDS_MAX]
    pub max_tube_samples: u16,  // default 4096; range [TUBE_SAMPLES_MIN, MAX_TUBE_SAMPLES]
}

impl Tessellation {
    pub const DEFAULT: Tessellation = Tessellation {
        max_chord_error: 0.0005, min_sides: 8, max_sides: 256, max_bands: 256, max_tube_samples: 4096,
    };
}
```

The default `max_bands` is 256 (not 64) so that a sphere of radius up to `ε / (1 − cos(π/256))`, about `6.6 m`
at `ε = 0.5 mm`, bakes with the defaults (ADR-0319). A value outside its range, an odd `max_bands`, a
`max_chord_error` outside `[GEO_CHORD_MIN, GEO_CHORD_MAX]`, or a side or sample range outside its interval, returns
`err:geometry.parameter_out_of_range`.

### type:ExplicitCounts

- **Owner:** GEO

Caller-given counts for REQ-GEO-049. They replace the chord-derived counts of REQ-GEO-041 and are not checked against
`max_chord_error`. `bands` is even, as for `Tessellation`.

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ExplicitCounts {
    pub sides: u16,    // in [SHAPE_SIDES_MIN, SHAPE_SIDES_MAX]
    pub bands: u16,    // even, in [SHAPE_BANDS_MIN, SHAPE_BANDS_MAX]; rings per hemisphere = bands / 2
}
```

### type:TessellationResult

- **Owner:** GEO

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct TessellationResult {
    pub mesh: Mesh3,       // class per the table of REQ-GEO-040
    pub sides: u16,        // circumferential side count used
    pub bands: u16,        // latitude bands used (0 for shapes without bands)
    pub samples: u32,      // tube sample count (0 for non-tube shapes)
}
```

## Requirements

### REQ-GEO-040 — Shape validity and mesh class

- **Statement:** A `Shape` is valid when every dimension lies in `[SHAPE_DIM_MIN, SHAPE_DIM_MAX]`: `Sphere.radius`,
  each component of `Ellipsoid.radii`, each component of `Box.half_extents`, `Capsule.radius`, each non-zero `Frustum`
  radius, `Frustum.half_height`. `Capsule.half_length` lies in `[0, SHAPE_DIM_MAX]`. A `Frustum` radius may be zero but
  not both radii. A `Tube` is valid per tube.md REQ-GEO-044 (curve, cuts, radius profile, and the closed-curve rule).
  An `Extrude` polygon is valid per REQ-GEO-011 of `planar.md` and has at most `TRIANGULATION_COMMAND_MAX` (256) total vertices,
  because its cap triangulation runs on the command path (a larger polygon is refused by `shape_set` with
  `err:geometry.limit_exceeded`, limit `TRIANGULATION_COMMAND_MAX`); `height` is finite, non-zero, with
  `|height| ≤ SHAPE_DIM_MAX`; `top_scale` is finite with `0 < top_scale ≤ EXTRUDE_SCALE_MAX`, and the scaled top outline
  is valid under REQ-GEO-011 of `planar.md` (REQ-GEO-045). A `Lathe` is valid per REQ-GEO-055. Class: every shape yields
  `Solid`, except a `Tube` on an open curve with `CapKind::None`, and a `Lathe` whose first and last profile points are not
  both on the axis; those yield `Surface`.
- **Priority:** must

#### AC-GEO-040.1 — Validity boundaries are exact

- **Criterion:** Each dimension is tested at `SHAPE_DIM_MIN − ulp`, `SHAPE_DIM_MIN`, `SHAPE_DIM_MAX`, `SHAPE_DIM_MAX + ulp`,
  and at `0` where applicable. Values inside the range are accepted; values outside return
  `err:geometry.parameter_out_of_range` for dimensions, `err:geometry.radius_invalid` for tube radii and profile samples,
  `err:geometry.curve_invalid` for curves, and `err:geometry.limit_exceeded` for more than `MAX_TUBE_CUTS` cuts (exact).
  A non-finite dimension returns `err:geometry.non_finite_value`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(D, geo.dimension_kind, all(P, geo.boundary_probe,
        (holds(geo.in_range(D, P)) => holds(geo.dimension_result(D, P) == Ok()))
        & (holds((\+ geo.in_range(D, P)) and D == Dimension()) => holds(geo.dimension_result(D, P) == Err("geometry.parameter_out_of_range")))
        & (holds((\+ geo.in_range(D, P)) and (D == TubeRadius() or D == ProfileSample())) => holds(geo.dimension_result(D, P) == Err("geometry.radius_invalid")))
        & (holds((\+ geo.in_range(D, P)) and D == CurveDimension()) => holds(geo.dimension_result(D, P) == Err("geometry.curve_invalid")))
        & (holds((\+ geo.in_range(D, P)) and D == CutCount()) => holds(geo.dimension_result(D, P) == Err("geometry.limit_exceeded")))))
    & all(D, geo.dimension_kind, holds(geo.dimension_result(D, NonFinite()) == Err("geometry.non_finite_value"))).
evidence := [exhaustive, exhaustive].
```

#### AC-GEO-040.2 — Mesh class per shape

- **Criterion:** Every shape kind except an open `Tube` with `CapKind::None` and a `Lathe` whose first and last profile points
  are not both on the axis, tessellated with `Tessellation::DEFAULT`, reports class `Solid`; those two report `Surface`. Every result passes
  `qry:geometry.check_mesh` with that class (exact, 500 seeded shapes).
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, geo.seeded_shape,
        (holds(geo.is_open_capless_tube(S) or geo.is_lathe_with_off_axis_end(S)) => holds(geo.mesh_class(geo.tessellate_default(S)) == Surface()))
        & (holds((\+ (geo.is_open_capless_tube(S) or geo.is_lathe_with_off_axis_end(S)))) => holds(geo.mesh_class(geo.tessellate_default(S)) == Solid()))
        & holds(geo.valid_as(geo.tessellate_default(S), geo.mesh_class(geo.tessellate_default(S))))).
evidence := sampled(gen.SeededShape, 500).
```

### REQ-GEO-041 — Tessellation counts from the chord error, refused above the caps

- **Statement:** For a round section of radius `r`, let `ε = max_chord_error` and `θ = acos(1 − ε / r)` (`eidovra_math::trig`) when
  `r > ε`. The required side count is `S_req = ceil(π / θ)`, and the used count is `S = max(min_sides, S_req)`. If
  `r ≤ ε`, `S = min_sides`. If `S > max_sides`, the tessellation returns `err:geometry.limit_exceeded` with `limit =
  max_sides` and `actual = S_req`; no count is clamped, so the chord criterion holds for every returned mesh. For a
  sphere or ellipsoid, the band count uses `θ` with the largest radius `R`: `B_req = ceil(π / θ)`, `B = max(SHAPE_BANDS_MIN, B_req)`
  rounded up to an even number. If `B > max_bands`, the tessellation returns `err:geometry.limit_exceeded` with `limit =
  max_bands` and `actual = B_req`. Hemispherical caps use `B / 2` latitude rings each.
- **Priority:** must

The chord criterion is the sagitta of one polygon edge: `r(1 − cos(π / S))` for sides, and `R(1 − cos(π / B))` for a
latitude step. Both are at most `ε` for every returned mesh, because `π / S ≤ θ` and `π / B ≤ θ`. The largest radius
that the default caps accept is `r_max(cap) = ε / (1 − cos(π / cap))`, which is about `6.6 m` at `ε = 0.5 mm` for
`cap = 256`.

#### AC-GEO-041.1 — Side count meets the chord criterion

- **Criterion:** For 1 000 seeded radii in `[ε, r_max(max_sides)]` with `max_sides = 256` and `ε = 1e-4 m`, the sagitta
  `r(1 − cos(π / S))` is at most `ε` (approximate, tolerance `1e-12` absolute for the rounding of `eidovra_math::trig`). For 1 000 seeded radii
  in `(r_max(256), 10]` m, the tessellation returns `err:geometry.limit_exceeded` with `actual` equal to the required
  count (exact). The band count is even and at most `max_bands` for 1 000 seeded values of `max_bands` in `{4, 6, …, 256}`
  whenever the call succeeds (exact); otherwise it returns `err:geometry.limit_exceeded` (exact).
- **Verification:** property
- **Class:** approximate

```formal
statement := all(R, f64,
        holds(1.0e-4 =< R and R =< geo.r_max(1.0e-4, 256))
        => holds(R * (1.0 - trig.cos(geo.pi() / f64.of_int(geo.side_count(R, 1.0e-4, 256)))) =< 1.0e-4 + 1.0e-12))
    & all(R, f64,
        holds(R > geo.r_max(1.0e-4, 256) and R =< 10.0)
        => (holds(geo.sphere_sides_result(R, 1.0e-4, 256) == Err("geometry.limit_exceeded"))
            & holds(geo.error_actual(geo.sphere_sides_result(R, 1.0e-4, 256)) == geo.required_side_count(R, 1.0e-4))))
    & all(B, u64,
        holds(B >= 4 and B =< 256 and B rem 2 == 0)
        => ((holds(geo.band_call_succeeds(B)) => (holds(geo.band_count(B) rem 2 == 0) & holds(geo.band_count(B) =< B)))
            & (holds((\+ geo.band_call_succeeds(B))) => holds(geo.band_result(B) == Err("geometry.limit_exceeded"))))).
evidence := [sampled(gen.RadiusInChordRange, 1000), sampled(gen.RadiusAboveChordRange, 1000), sampled(gen.MaxBands, 1000)].
```

#### AC-GEO-041.2 — Default tessellation covers a 1 m sphere

- **Criterion:** A unit sphere baked with `Tessellation::DEFAULT` succeeds (exact), uses `B = 100` bands and `S = 100` sides
  (exact), and has `(B − 1)·S + 2 = 9 902` vertices (exact). The same sphere with `max_bands = 64` returns
  `err:geometry.limit_exceeded` with `limit = 64` and `actual = 100` (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.tessellate_result(geo.unit_sphere(), geo.tessellation_default()) == Ok(geo.unit_sphere_default_mesh())
                   and geo.band_count_of(geo.unit_sphere_default_mesh()) == 100 and geo.side_count_of(geo.unit_sphere_default_mesh()) == 100)
    & holds(geo.vertex_count(geo.unit_sphere_default_mesh()) == (100 - 1) * 100 + 2 and geo.vertex_count(geo.unit_sphere_default_mesh()) == 9902)
    & holds(geo.tessellate_result(geo.unit_sphere(), geo.with_max_bands(geo.tessellation_default(), 64)) == Err("geometry.limit_exceeded")
            and geo.error_limit(geo.tessellate_result(geo.unit_sphere(), geo.with_max_bands(geo.tessellation_default(), 64))) == 64
            and geo.error_actual(geo.tessellate_result(geo.unit_sphere(), geo.with_max_bands(geo.tessellation_default(), 64))) == 100).
evidence := [concrete, concrete, concrete].
```

### REQ-GEO-042 — Sphere and ellipsoid tessellation

- **Statement:** A sphere or ellipsoid with radii `(a, b, c)` is tessellated with its poles on the Y axis. Let `B` be the
  band count, `S` the side count from the largest radius, `φ_k = 2πk/S`, and `θ_j = πj/B`. Vertices: `P_top = (0, b, 0)`,
  `P_bottom = (0, −b, 0)`, and for `j = 1..B−1` and `k = 0..S−1`, `V_{j,k} = (a sinθ_j cosφ_k, b cosθ_j, c sinθ_j sinφ_k)`.
  Triangles: the top fan `(P_top, V_{1,k}, V_{1,k+1})`, quads between rings `j` and `j+1` split into two triangles, and the
  bottom fan `(V_{B−1,k+1}, V_{B−1,k}, P_bottom)`, all counter-clockwise from outside, with `k+1` taken modulo `S`. The seam
  column is welded: column `S` is column `0`. Corner UVs: a ring corner at ring `j`, column `k` has `(u, v) = (k/S, j/B)`
  with `k = S` giving `u = 1`; a pole corner has `v = 0` (top) or `v = 1` (bottom) and `u = (k + ½)/S` for fan triangle `k`.
  All triangles have part `PartId(0)`. The vertex count is `(B−1)·S + 2`.
- **Priority:** must

#### AC-GEO-042.1 — Unit sphere geometry

- **Criterion:** For a unit sphere at `max_chord_error = 1e-4` with `max_bands = 256`, every vertex lies on the sphere within
  `1e-12` (exact formulas), the mesh is a valid `Solid`, and the signed volume is within `1e-3` relative of `4π/3`
  (approximate; same as AC-GEO-032.2).
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(I, u32,
        holds(I < geo.vertex_count(geo.sphere_tessellated(1.0e-4, 256)))
        => holds(f64.abs(geo.vertex_norm(geo.sphere_tessellated(1.0e-4, 256), I) - 1.0) =< 1.0e-12))
    & holds(geo.valid_as(geo.sphere_tessellated(1.0e-4, 256), Solid()))
    & holds(f64.abs(mesh3.signed_volume(geo.sphere_tessellated(1.0e-4, 256)) - 4.0 * geo.pi() / 3.0) =< 1.0e-3 * (4.0 * geo.pi() / 3.0)).
evidence := [exhaustive, concrete, concrete].
```

#### AC-GEO-042.2 — Seams are welded and UVs unwrap once

- **Criterion:** The vertex count equals `(B−1)·S + 2` (exact). Every corner `u` lies in `[0, 1]`, and the three corner `u`
  values of every triangle lie within an interval of width `1/S` (exact). For the wrap quad, the corners at column `S − 1`
  have `u = (S−1)/S` and the corners at the welded column have `u = 1`, which is within width `1/S`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(Sp, geo.explicit_count_sphere,
        holds(geo.vertex_count(geo.sphere_mesh(Sp)) == (geo.band_count_of(Sp) - 1) * geo.side_count_of(Sp) + 2)
        & all(K, u32,
            holds(K < 3 * geo.triangle_count(geo.sphere_mesh(Sp)))
            => holds(0.0 =< geo.corner_u(geo.sphere_mesh(Sp), K) and geo.corner_u(geo.sphere_mesh(Sp), K) =< 1.0))
        & all(T, u32,
            holds(T < geo.triangle_count(geo.sphere_mesh(Sp)))
            => holds(geo.triangle_u_spread(geo.sphere_mesh(Sp), T) =< 1.0 / f64.of_int(geo.side_count_of(Sp))))
        & all(K, u32,
            holds(geo.is_wrap_quad_corner_at_column_s_minus_1(Sp, K))
            => holds(geo.corner_u(geo.sphere_mesh(Sp), K) == f64.of_int(geo.side_count_of(Sp) - 1) / f64.of_int(geo.side_count_of(Sp))))
        & all(K, u32,
            holds(geo.is_wrap_quad_corner_at_welded_column(Sp, K))
            => holds(geo.corner_u(geo.sphere_mesh(Sp), K) == 1.0))).
evidence := exhaustive.
```

### REQ-GEO-043 — Capsule, frustum and box tessellation

- **Statement:** A `Capsule` with `half_length > 0` is an open tube along the straight curve from `(0, −h, 0)` to
  `(0, h, 0)` with constant radius `r` and `CapKind::Round`, using tube.md (all triangles `PartId(0)`). Its single part's stored
  extent is `(2π r, 2h)`, the arc length of the straight curve (the Tube row of surface.md with `L = 2h`); the round caps are not
  added to the extent, because tube.md gives cap triangles disc coordinates, not arc-length coordinates. A `Capsule` with
  `half_length = 0` is the sphere of radius `r` by REQ-GEO-042. A `Frustum` has bottom ring `(r_b cos φ_k, −h, r_b sin φ_k)` and
  top ring `(r_t cos φ_k, h, r_t sin φ_k)`, `φ_k = 2πk/S`, `S` derived from the larger radius by REQ-GEO-041, joined by `S` quads
  split into `(a_k, b_k, b_{k+1})` and `(a_k, b_{k+1}, a_{k+1})` (`a` bottom ring, `b` top ring; counter-clockwise from outside).
  Each non-zero end has a flat cap: a centre `(0, ∓h, 0)` and the fan `(centre, V_k, V_{k+1})` at the bottom and
  `(centre, V_{k+1}, V_k)` at the top. A zero radius replaces its ring by an apex, and a triangle with coincident corners is
  omitted, so that end has no cap. Frustum corner UVs: band `u = k/S`, `v = 0` on the bottom ring and `v = 1` on the top ring
  (surface.md extent); cap `u = ½ + ½ x / R`, `v = ½ + ½ z / R` for the cap radius `R`. All frustum triangles have `PartId(0)`. A `Box` has 24 vertices
  (four per face, so each face has its own corner UVs) and 12 triangles. Its faces are listed in the order `+X, −X, +Y, −Y,
  +Z, −Z`; face `f` has `PartId(f)`. The corners of each face are listed counter-clockwise seen from outside as
  `v0, v1, v2, v3`, and the triangles are `(v0, v1, v2)` and `(v0, v2, v3)`, with corner UVs `(0,0), (1,0), (1,1), (0,1)` in
  that corner order. The box is class `Solid`.
- **Priority:** must

#### AC-GEO-043.1 — Frustum and box counts

- **Criterion:** A frustum with `S` sides and two non-zero radii has `2S + 2` vertices (two rings and two cap centres),
  `2S` band triangles and `2S` cap triangles, total `4S` triangles (exact). A frustum with one zero radius has `S + 2`
  vertices (one ring, the apex and the centre of the non-apex cap), `S` band triangles and `S` cap triangles (exact). A box
  has 24 vertices and 12 triangles, with part `f` on face `f` (exact). All pass `check_mesh` as `Solid`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, u64,
        holds(limit.geo_shape_sides_min =< S and S =< limit.geo_shape_sides_max)
        => (holds(geo.vertex_count(geo.frustum_mesh(S, false)) == 2 * S + 2)
            & holds(geo.band_triangle_count(geo.frustum_mesh(S, false)) == 2 * S)
            & holds(geo.cap_triangle_count(geo.frustum_mesh(S, false)) == 2 * S)
            & holds(geo.triangle_count(geo.frustum_mesh(S, false)) == 4 * S)
            & holds(geo.valid_as(geo.frustum_mesh(S, false), Solid()))))
    & all(S, u64,
        holds(limit.geo_shape_sides_min =< S and S =< limit.geo_shape_sides_max)
        => (holds(geo.vertex_count(geo.frustum_mesh(S, true)) == S + 2)
            & holds(geo.band_triangle_count(geo.frustum_mesh(S, true)) == S)
            & holds(geo.cap_triangle_count(geo.frustum_mesh(S, true)) == S)
            & holds(geo.valid_as(geo.frustum_mesh(S, true), Solid()))))
    & holds(geo.vertex_count(geo.box_mesh()) == 24 and geo.triangle_count(geo.box_mesh()) == 12 and geo.valid_as(geo.box_mesh(), Solid()))
    & all(T, u32, holds(T < 12) => holds(geo.part_of(geo.box_mesh(), T) == geo.box_face_of_triangle(T))).
evidence := [exhaustive, exhaustive, concrete, exhaustive].
```

#### AC-GEO-043.2 — Frustum orientation and corner UVs

- **Criterion:** For 500 seeded frustums (two non-zero radii, and one zero radius), every band and cap triangle is counter-clockwise
  from outside, so each closed frustum passes `check_mesh` as `Solid` (exact). Every corner UV lies in `[0, 1]²`, the band corner
  `v` is `0` on the bottom ring and `1` on the top ring, and the three corner `u` values of each band triangle lie within an interval of width `1/S` (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, geo.seeded_frustum,
        all(T, u32,
            holds(T < geo.triangle_count(geo.frustum_result(F)))
            => holds(geo.is_ccw_from_outside(geo.frustum_result(F), T)))
        & holds(geo.valid_as(geo.frustum_result(F), Solid()))
        & all(K, u32,
            holds(K < 3 * geo.triangle_count(geo.frustum_result(F)))
            => (holds(0.0 =< geo.corner_u(geo.frustum_result(F), K) and geo.corner_u(geo.frustum_result(F), K) =< 1.0)
                & holds(0.0 =< geo.corner_v(geo.frustum_result(F), K) and geo.corner_v(geo.frustum_result(F), K) =< 1.0)
                & (holds(geo.is_band_corner_on_bottom_ring(F, K)) => holds(geo.corner_v(geo.frustum_result(F), K) == 0.0))
                & (holds(geo.is_band_corner_on_top_ring(F, K)) => holds(geo.corner_v(geo.frustum_result(F), K) == 1.0))))
        & all(T, u32,
            holds(geo.is_band_triangle(F, T))
            => holds(geo.triangle_u_spread(geo.frustum_result(F), T) =< 1.0 / f64.of_int(geo.side_count_of(F))))).
evidence := sampled(gen.SeededFrustum, 500).
```

### REQ-GEO-045 — Extrusion of a planar polygon

- **Statement:** `Shape::Extrude { polygon, height, top_scale }` tessellates to a `Mesh3` as follows. Let the polygon have
  `N` total vertices, `h` holes, and let `c` be the ring vertices that the triangulation removes as collinear (planar.md
  REQ-GEO-014 step 5; they are exactly the vertices absent from its output). The `M = N − c` remaining vertices, in normalized
  order (outer ring first, then holes), are the mesh's ring vertices: bottom vertex `j` at index `j` and top vertex `j` at index
  `M + j`, `j = 0..M−1`. The mesh has `2M` vertices. The bottom cap is the triangulation of the remaining polygon (planar.md
  REQ-GEO-014) reversed, at `z = 0`. The top cap is the same triangulation with every vertex scaled by `top_scale` about the
  origin, at `z = height`. The scaled outline is validated with REQ-GEO-011 of
  `planar.md` before triangulation; a failure returns that rule's code with `index` = ring index, which for a scale that
  collapses the area is `err:geometry.polygon_invalid` with index 0. Scaled coordinates outside `GEO_COORD_LIMIT` return
  `err:geometry.parameter_out_of_range`. Each edge `(a, b)` between consecutive remaining vertices of the outer ring and of each
  hole (cyclic within its ring) contributes the wall triangles `(a0, b0, b1)` and `(a0, b1, a1)`, where `a0` is the bottom vertex
  and `a1` the top vertex of `a`. A removed vertex has no wall: its neighbours' edge is the chord that the cap boundary uses. A negative
  `height` reverses every triangle's winding so that the solid stays outward.
- **Parts.** Part `0` is the outer wall (kind `Periodic`), part `1` is both caps (kind `Patch`), and part `2 + j` is the wall
  of hole `j` (kind `Periodic`, `j` in input order). This gives `2 + h` parts, and each part has one linear metric
  (surface.md, ADR-0316).
- **Corner UVs.** A wall corner on ring `R` gets `u = L_k / L_R`, where `L_k` is the arc length along ring `R` (unscaled, through
  removed vertices) from its first vertex to the corner, and `L_R` its total length, and `v = 0` at the bottom vertex and `v = 1` at the top.
  A cap corner gets `u = (x − x_min)/(x_max − x_min)` and `v = (y − y_min)/(y_max − y_min)` of its *unscaled* base position
  `(x, y)`, where the bounds are those of the outer ring. The top cap uses the unscaled base position too.
- **Priority:** must

#### AC-GEO-045.1 — Extruded counts and volume

- **Criterion:** For a polygon with `N` total vertices, `h` holes and `c` vertices that the triangulation removes as
  collinear, the mesh has `2(N − c)` vertices and `4(N − c) + 4h − 4` triangles (exact), and is a valid `Solid`. With
  `top_scale = 1`, its signed volume equals polygon area times `height` within `1e-12` relative (approximate). With
  `top_scale = s` the volume equals the frustum volume `height · (A_0 + √(A_0 A_1) + A_1)/3` with `A_1 = s² A_0` within
  `1e-9` relative (approximate).
- **Verification:** property
- **Class:** approximate

```formal
statement := all(P, geo.extrusion_polygon,
        holds(geo.vertex_count(geo.extrude_polygon(P)) == 2 * (planar.vertex_total(P) - geo.collinear_removed(P)))
        & holds(geo.triangle_count(geo.extrude_polygon(P)) == 4 * (planar.vertex_total(P) - geo.collinear_removed(P)) + 4 * geo.hole_count(P) - 4)
        & holds(geo.valid_as(geo.extrude_polygon(P), Solid()))
        & (holds(geo.top_scale(P) == 1.0)
           => holds(f64.abs(mesh3.signed_volume(geo.extrude_polygon(P)) - geo.region_area(P) * geo.extrude_height(P)) =< 1.0e-12 * geo.region_area(P) * geo.extrude_height(P)))
        & holds(f64.abs(mesh3.signed_volume(geo.extrude_polygon(P))
                        - geo.extrude_height(P) * (geo.region_area(P) + f64.sqrt(geo.region_area(P) * (geo.top_scale(P) * geo.top_scale(P) * geo.region_area(P))) + geo.top_scale(P) * geo.top_scale(P) * geo.region_area(P)) / 3.0)
                =< 1.0e-9 * (geo.extrude_height(P) * (geo.region_area(P) + f64.sqrt(geo.region_area(P) * (geo.top_scale(P) * geo.top_scale(P) * geo.region_area(P))) + geo.top_scale(P) * geo.top_scale(P) * geo.region_area(P)) / 3.0))).
evidence := universal.
```

#### AC-GEO-045.3 — Collinear vertices keep the solid closed

- **Criterion:** The square `(0,0), (0.001,0), (0.001,0.001), (0,0.001)` in metres with one extra vertex `(0.0005, 0)` (`N = 5`,
  `h = 0`, `c = 1`), extruded by `height = 0.001` m with `top_scale = 1`, has 8 vertices and 12 triangles (exact), no boundary edge (`boundary_edge_count = 0`,
  exact), and passes `check_mesh` as `Solid` (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.vertex_count(geo.extrude_polygon_with(geo.collinear_vertex_square(), 0.001, 1.0)) == 8
                   and geo.triangle_count(geo.extrude_polygon_with(geo.collinear_vertex_square(), 0.001, 1.0)) == 12)
    & holds(geo.boundary_edge_count(geo.extrude_polygon_with(geo.collinear_vertex_square(), 0.001, 1.0)) == 0)
    & holds(geo.valid_as(geo.extrude_polygon_with(geo.collinear_vertex_square(), 0.001, 1.0), Solid())).
evidence := [concrete, concrete, concrete].
```

#### AC-GEO-045.2 — Parts, extents and the top-scale boundary

- **Criterion:** An extrusion of a polygon with `h` holes has exactly `2 + h` parts with ids `0..=h+1` and the kinds stated
  above (exact). The part-`0` extent is `(P_outer, |height|)` and the part-`1` extent is `(x_max − x_min, y_max − y_min)`
  (exact). With `top_scale = 1e-9` on a 1 mm square (`A_0 = 1e-6 m²`), the scaled outline has area `s² A_0 = 1e-24 m²`, at or below `GEO_EPS_AREA`,
  and the call returns `err:geometry.polygon_invalid` with `index = 0` (exact). With `top_scale = 1e-3` on the same square,
  the call succeeds (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, geo.extrude_with_holes_case,
        holds(array.len(geo.part_ids(geo.extrude_polygon_result(C))) == 2 + geo.hole_count(geo.case_polygon(C)))
        & holds(geo.part_ids(geo.extrude_polygon_result(C)) == geo.id_range_inclusive(0, geo.hole_count(geo.case_polygon(C)) + 1))
        & holds(geo.surface_kinds(geo.extrude_polygon_result(C)) == geo.stated_extrude_surface_kinds(geo.case_polygon(C)))
        & holds(geo.part_extent(geo.extrude_polygon_result(C), 0) == (geo.outer_perimeter(geo.case_polygon(C)), f64.abs(geo.case_height(C))))
        & holds(geo.part_extent(geo.extrude_polygon_result(C), 1) == (geo.bounds_width(geo.case_polygon(C)), geo.bounds_height(geo.case_polygon(C)))))
    & holds(geo.extrude_polygon_with_result(geo.mm_square(), 0.001, 1.0e-9) == Err("geometry.polygon_invalid")
            and geo.error_index(geo.extrude_polygon_with_result(geo.mm_square(), 0.001, 1.0e-9)) == 0)
    & holds(geo.extrude_polygon_with_result(geo.mm_square(), 0.001, 1.0e-3) == Ok(geo.extrude_polygon_with(geo.mm_square(), 0.001, 1.0e-3))).
evidence := [universal, concrete, concrete].
```

### REQ-GEO-046 — Segmentation

- **Statement:** Segmentation assigns parts to triangles. It is performed in one of two ways: by tube cuts (tube.md,
  REQ-GEO-044) for tubes; and by a plane (`Mesh3::assign_parts_by_plane`, REQ-GEO-036 of `mesh3.md`) for any mesh.
  Segmentation never changes positions or triangle connectivity.
- **Priority:** must

#### AC-GEO-046.1 — Connectivity is unchanged by segmentation

- **Criterion:** For 500 seeded tubes with 0 to 255 cuts and 500 seeded meshes with random planes, the `triangles` and
  `positions` arrays are bit-identical before and after segmentation (exact), and the number of distinct part ids equals
  `cuts + 1` for tubes (exact), including closed tubes (tube.md).
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, geo.seeded_tube_with_cuts,
        holds(geo.triangles(geo.segmented(T)) == geo.triangles(geo.mesh_before_segmentation(T)))
        & holds(geo.positions(geo.segmented(T)) == geo.positions(geo.mesh_before_segmentation(T)))
        & holds(geo.distinct_part_count(geo.segmented(T)) == geo.cut_count(T) + 1))
    & all(M, geo.seeded_mesh_with_random_plane,
        holds(geo.triangles(geo.segmented(M)) == geo.triangles(geo.mesh_before_segmentation(M)))
        & holds(geo.positions(geo.segmented(M)) == geo.positions(geo.mesh_before_segmentation(M)))).
evidence := [sampled(gen.SeededTubeWithCuts, 500), sampled(gen.SeededMeshWithRandomPlane, 500)].
```

### REQ-GEO-047 — No constructive solid geometry and no signed-distance fields

- **Statement:** Geometry does not provide union, difference, intersection or smooth union of shapes or meshes, and does
  not provide signed-distance-field shapes. Overlapping solids are valid assets: each keeps its own closed surface, and the
  composed result is the set union of the solids rendered with the render-layer order (REN). Set operations on planar
  regions are not provided (ADR-0305, ADR-0304).
- **Priority:** must

#### AC-GEO-047.1 — No boolean or SDF entry point exists

- **Criterion:** No command, query or public function in `geometry` has a name beginning with `union`, `difference`,
  `intersect`, `boolean`, `sdf` or `smooth_`. The check scans the public item list of the crate's rustdoc JSON output (exact).
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(N, geo.public_item_name,
        holds((\+ (str.starts_with(N, "union") or str.starts_with(N, "difference") or str.starts_with(N, "intersect")
                   or str.starts_with(N, "boolean") or str.starts_with(N, "sdf") or str.starts_with(N, "smooth_"))))).
evidence := static("scan of the public item list of the geometry crate's rustdoc JSON output for command, query and public function names beginning with union, difference, intersect, boolean, sdf or smooth_").
```

### REQ-GEO-048 — Tessellation is deterministic and bounded

- **Statement:** Tessellation of a valid shape with a valid `Tessellation` returns a `TessellationResult` that is a pure
  function of its inputs. The predicted vertex and triangle counts are computed from the parameters before any vertex is
  written; a shape whose predicted counts exceed `MAX_MESH_VERTICES` or `MAX_MESH_TRIANGLES` returns
  `err:geometry.limit_exceeded` with no output. An extrusion whose polygon has more than `TRIANGULATION_COMMAND_MAX`
  vertices is refused by REQ-GEO-040 with `err:geometry.limit_exceeded` (limit `TRIANGULATION_COMMAND_MAX`) before any
  triangulation. A bake whose predicted triangles exceed `MAX_COMMAND_GEOMETRY_TRIANGLES` is refused on the command path and
  runs as `geometry.submit_job` wrapping `geometry.bake_shape` (commands.md §3 and §5).
- **Priority:** must

#### AC-GEO-048.1 — Bit-identical repeatability

- **Criterion:** Tessellating 500 seeded shapes twice, and on native and wasm32, produces byte-identical postcard encodings
  of `TessellationResult` (exact).
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [seeded_shapes(500), native_and_wasm32_builds].
reference := tessellation_result_postcard_of_first_run.
tolerance := exact.
expect := [repeat_encodings_byte_identical == true, native_and_wasm32_encodings_byte_identical == true].
```

#### AC-GEO-048.2 — Predicted limit check

- **Criterion:** For a shape with predicted vertex count above `MAX_MESH_VERTICES`, the call returns `err:geometry.limit_exceeded`
  and the output is not produced. The predicted count equals the actual count for 500 seeded shapes below the limit (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, geo.shape_with_predicted_vertices_above_max,
        holds(geo.tessellate_result_of(S) == Err("geometry.limit_exceeded"))
        & holds(geo.output_produced(S) == false))
    & all(S, geo.seeded_shape_below_limit,
        holds(geo.predicted_vertex_count(S) == geo.actual_vertex_count(S))).
evidence := [universal, sampled(gen.SeededShapeBelowLimit, 500)].
```

### REQ-GEO-049 — Explicit-count tessellation of primitives

- **Statement:** `tessellate_with_counts(shape, counts: ExplicitCounts)` tessellates a `Sphere`, an `Ellipsoid`, a `Frustum`,
  or a `Capsule` (with any `half_length`) with the side count `S = counts.sides` and the band count `B = counts.bands` in
  place of REQ-GEO-041. Sphere, ellipsoid and capsule rings follow REQ-GEO-042 and REQ-GEO-043 with these `S` and `B`
  (hemispherical caps use `B / 2` rings each); a frustum uses `S` only. `counts` outside the ranges of `ExplicitCounts`
  returns `err:geometry.parameter_out_of_range`. Other kinds return `err:geometry.parameter_out_of_range`. No
  chord criterion is applied and nothing is clamped, so the chord error of the result is not bounded by `max_chord_error`.
  The result reports `sides = S` and `bands = B`. Predicted counts are checked against the mesh limits before any write
  (REQ-GEO-048). The caller is responsible for the chord error of its result (for example GRM's extremity primitives).
- **Priority:** must

#### AC-GEO-049.1 — Explicit counts give the formula counts

- **Criterion:** For 500 seeded primitives of the four kinds and seeded `(S, B)` pairs in the ranges of `ExplicitCounts`,
  the vertex count equals the formula of REQ-GEO-042 or REQ-GEO-043 with that `S` and `B` (exact), `sides` and `bands`
  of the result equal `S` and `B` (exact), and every result passes `qry:geometry.check_mesh` with the class of REQ-GEO-040
  (exact). A sphere with `sides = 8` and `bands = 8` (four rings per hemisphere) has `58` vertices (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, geo.explicit_count_primitive,
        holds(geo.vertex_count(geo.tessellate_explicit(P)) == geo.formula_vertex_count(geo.primitive_kind(P), geo.explicit_sides(P), geo.explicit_bands(P)))
        & holds(geo.side_count_of(geo.tessellate_explicit(P)) == geo.explicit_sides(P))
        & holds(geo.band_count_of(geo.tessellate_explicit(P)) == geo.explicit_bands(P))
        & holds(geo.valid_as(geo.tessellate_explicit(P), geo.shape_class(geo.primitive_shape(P)))))
    & holds(geo.vertex_count(geo.tessellate_sphere_explicit(8, 8)) == 58).
evidence := [sampled(gen.ExplicitCountPrimitive, 500), concrete].
```

#### AC-GEO-049.2 — Explicit counts are range-checked, not clamped

- **Criterion:** `sides = 2`, `sides = SHAPE_SIDES_MAX + 1`, an odd `bands` and `bands = SHAPE_BANDS_MIN − 2` each return
  `err:geometry.parameter_out_of_range` (exact). A `Tube` or `Extrude` shape returns
  `err:geometry.parameter_out_of_range` (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.tessellate_explicit_result(geo.sphere_with_counts(2, 8)) == Err("geometry.parameter_out_of_range"))
    & holds(geo.tessellate_explicit_result(geo.sphere_with_counts(limit.geo_shape_sides_max + 1, 8)) == Err("geometry.parameter_out_of_range"))
    & all(B, u64, holds(B rem 2 == 1) => holds(geo.tessellate_explicit_result(geo.sphere_with_counts(8, B)) == Err("geometry.parameter_out_of_range")))
    & holds(geo.tessellate_explicit_result(geo.sphere_with_counts(8, limit.geo_shape_bands_min - 2)) == Err("geometry.parameter_out_of_range"))
    & all(S, geo.tube_or_extrude_shape, holds(geo.tessellate_explicit_result(geo.with_explicit_counts(S, 8, 8)) == Err("geometry.parameter_out_of_range"))).
evidence := [concrete, concrete, universal, concrete, universal].
```

### REQ-GEO-055 — Lathe: a profile revolved about the Y axis

- **Statement:** `Shape::Lathe { profile }` revolves a planar profile about the Y axis. A profile point `(x, y)` lies at radius
  `x` and height `y`. The cleaned profile is the profile with repeated consecutive points removed (exact equality of both
  coordinates). The profile is valid when it is open (`closed` is false), every coordinate is finite, `|y| ≤ SHAPE_DIM_MAX`,
  at least two points remain after cleaning, every `x` is either `0` or lies in `[SHAPE_DIM_MIN, SHAPE_DIM_MAX]` (the radius
  range of a tube; a non-zero `x` below `SHAPE_DIM_MIN` is rejected, so no ring has a degenerate circumference), a point with
  `x = 0` is the first or the last cleaned point, and the largest `x`, written `R`, is positive.
- **Priority:** must

**Counts.** The side count is REQ-GEO-041 with `R` for the radius: `S = min_sides` when `R ≤ max_chord_error`; otherwise
`S_req = ceil(π / acos(1 − max_chord_error / R))` and `S = max(min_sides, S_req)`. When `S > max_sides` the result is
`err:geometry.limit_exceeded` with `limit = max_sides` and `actual = S_req`. Let `n` be the cleaned point count and `z` the
number of points with `x = 0` (0, 1 or 2). The result reports `sides = S`, `bands = 0` and `samples = 0`.

**Vertices.** A point with `x > 0` is a ring `V(i,k) = (x_i cos φ_k, y_i, x_i sin φ_k)`, `φ_k = 2πk/S`, `k = 0..S−1`. A point
with `x = 0` is one vertex `(0, y_i, 0)`. The index of point `i`'s first vertex is `base_i`, the number of vertices of the points
before `i`, so `V(i,k)` has index `base_i + k`. The vertex count is `S·(n − z) + z`.

**Triangles.** For segment `i` (points `i` and `i+1`) and column `k`, let `k1 = (k+1) mod S`. When neither point is on the axis the
triangles are `(V(i,k), V(i,k1), V(i+1,k1))` and `(V(i,k), V(i+1,k1), V(i+1,k))`. When point `i` is on the axis (only `i = 0`) the
single triangle is `(V(0), V(1,k1), V(1,k))`. When point `i+1` is on the axis (only `i+1 = n−1`) the single triangle is
`(V(i,k), V(i,k1), V(n−1))`. The triangle count is `2S(n−1) − S·z`. A segment with direction `(dx, dy)` in the `(x, y)` plane has
its faces along the normal `(−dy, dx)`. The faces are outward when that normal points away from the axis, which holds for a profile
that runs from the top pole to the bottom pole. A profile running the other way gives inward faces, and `check_mesh` reports
`err:geometry.inconsistent_winding` for the `Solid` class. The lathe does not reorient its profile.

**Corner UVs.** Let `ℓ_i` be the length of segment `i`, `L = fixed_tree_reduce(ℓ_0 … ℓ_{n−2})` and `v_i = fixed_tree_reduce(ℓ_0 … ℓ_{i−1}) / L`.
A ring corner of point `i` at raw column `c` (where `c` is `k` or `k+1` as an integer, not reduced modulo `S`) has `u = c / S` and
`v = v_i`, so the welded column reached as `k+1 = S` has `u = 1`. A pole corner in the triangle of column `k` has `u = (k + ½) / S` and
`v = v_i` of its point.

**Parts and class.** All triangles have `PartId(0)`. The surface list has one entry, part `0`, kind `Periodic`, extent `(2π R, L)`
(surface.md, table of defaults). The class is `Solid` when the first and the last cleaned point both have `x = 0`, and `Surface`
otherwise.

#### AC-GEO-055.1 — Validity boundaries are exact

- **Criterion:** A profile with `x = −ulp`, with `x = SHAPE_DIM_MAX + ulp`, with a non-zero point at `x = SHAPE_DIM_MIN − ulp`,
  with an interior point at `x = 0`, or with `R = 0` returns `err:geometry.radius_invalid`. A point with
  `|y| = SHAPE_DIM_MAX + ulp` returns `err:geometry.parameter_out_of_range`.
  A closed profile, or a profile with fewer than two points after cleaning, returns `err:geometry.curve_invalid`. A non-finite
  coordinate returns `err:geometry.non_finite_value`. The boundary values `x = 0` at the first point, `x = SHAPE_DIM_MIN` at any
  point, `x = SHAPE_DIM_MAX` and `|y| = SHAPE_DIM_MAX` are accepted (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.profile_error(geo.profile_x_minus_ulp()) == Err("geometry.radius_invalid"))
    & holds(geo.profile_error(geo.profile_x_above_max()) == Err("geometry.radius_invalid"))
    & holds(geo.profile_error(geo.profile_nonzero_at_min_minus_ulp()) == Err("geometry.radius_invalid"))
    & holds(geo.profile_error(geo.profile_interior_x_zero()) == Err("geometry.radius_invalid"))
    & holds(geo.profile_error(geo.profile_r_zero()) == Err("geometry.radius_invalid"))
    & holds(geo.profile_error(geo.profile_abs_y_above_max()) == Err("geometry.parameter_out_of_range"))
    & holds(geo.profile_error(geo.profile_closed()) == Err("geometry.curve_invalid") and geo.profile_error(geo.profile_under_two_points()) == Err("geometry.curve_invalid"))
    & holds(geo.profile_error(geo.profile_non_finite()) == Err("geometry.non_finite_value"))
    & holds(geo.profile_accepted(geo.profile_boundary_values())).
evidence := [concrete, concrete, concrete, concrete, concrete, concrete, concrete, concrete, concrete].
```

#### AC-GEO-055.2 — Counts, classes and the chord rule

- **Criterion:** For 500 seeded profiles with 2 to 16 cleaned points, `R` in `[max_chord_error, r_max(256)]`, every radius other
  than the axis end points in `[SHAPE_DIM_MIN, R]`, and the end points on the axis in half the cases, the result has `S` of REQ-GEO-055 (the REQ-GEO-041 count for `R`), vertex count `S(n − z) + z`,
  triangle count `2S(n − 1) − S·z`, `sides = S`, `bands = 0`, the class of REQ-GEO-055, and passes `qry:geometry.check_mesh`
  with that class (exact). The profiles of `Solid` class run from the top pole to the bottom pole, so `check_mesh` accepts them.
  For `R` above `r_max(256)` the result is `err:geometry.limit_exceeded` with `actual` equal to the required count (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, geo.seeded_profile,
        holds(geo.side_count_of(geo.lathe_result(P)) == geo.profile_sides(P))
        & holds(geo.vertex_count(geo.lathe_result(P)) == geo.profile_sides(P) * (geo.cleaned_point_count(P) - geo.axis_end_point_count(P)) + geo.axis_end_point_count(P))
        & holds(geo.triangle_count(geo.lathe_result(P)) == 2 * geo.profile_sides(P) * (geo.cleaned_point_count(P) - 1) - geo.profile_sides(P) * geo.axis_end_point_count(P))
        & holds(geo.band_count_of(geo.lathe_result(P)) == 0)
        & holds(geo.mesh_class(geo.lathe_result(P)) == geo.profile_class(P))
        & holds(geo.valid_as(geo.lathe_result(P), geo.profile_class(P))))
    & all(P, geo.lathe_profile,
        holds(geo.profile_radius(P) > geo.r_max(geo.profile_max_chord_error(P), 256))
        => (holds(geo.lathe_result_of(P) == Err("geometry.limit_exceeded"))
            & holds(geo.error_actual(geo.lathe_result_of(P)) == geo.required_side_count(geo.profile_radius(P), geo.profile_max_chord_error(P))))).
evidence := [sampled(gen.SeededProfile, 500), universal].
```

#### AC-GEO-055.3 — Parts, surface and corner UVs

- **Criterion:** For the profiles of AC-GEO-055.2, every triangle has part `PartId(0)`; the surface list has one entry with kind
  `Periodic` and extent `(2π R, L)` within `1e-12` relative (approximate); each corner UV lies in `[0, 1]²`; the three corner `u`
  values of every triangle lie within an interval of width `1/S` (exact); and the corner `v` of every vertex equals `v_i` (exact).
- **Verification:** property
- **Class:** approximate

```formal
statement := all(P, geo.seeded_profile,
        all(T, u32,
            holds(T < geo.triangle_count(geo.lathe_result(P)))
            => holds(geo.part_of(geo.lathe_result(P), T) == 0))
        & holds(array.len(geo.surface_list(geo.lathe_result(P))) == 1)
        & holds(geo.surface_kind(geo.lathe_result(P), 0) == Periodic())
        & holds(f64.abs(geo.surface_extent_x(geo.lathe_result(P), 0) - 2.0 * geo.pi() * geo.profile_radius(P)) =< 1.0e-12 * (2.0 * geo.pi() * geo.profile_radius(P)))
        & holds(f64.abs(geo.surface_extent_y(geo.lathe_result(P), 0) - geo.profile_length(P)) =< 1.0e-12 * geo.profile_length(P))
        & all(K, u32,
            holds(K < 3 * geo.triangle_count(geo.lathe_result(P)))
            => (holds(0.0 =< geo.corner_u(geo.lathe_result(P), K) and geo.corner_u(geo.lathe_result(P), K) =< 1.0)
                & holds(0.0 =< geo.corner_v(geo.lathe_result(P), K) and geo.corner_v(geo.lathe_result(P), K) =< 1.0)))
        & all(T, u32,
            holds(T < geo.triangle_count(geo.lathe_result(P)))
            => holds(geo.triangle_u_spread(geo.lathe_result(P), T) =< 1.0 / f64.of_int(geo.side_count_of(geo.lathe_result(P)))))
        & all(V, u32,
            holds(V < geo.vertex_count(geo.lathe_result(P)))
            => holds(geo.vertex_corner_v(geo.lathe_result(P), V) == geo.profile_v(P, V)))).
evidence := sampled(gen.SeededProfile, 500).
```

## Mathematical semantics

- Sagitta of an inscribed regular `S`-gon of radius `r`: `r(1 − cos(π/S))`; REQ-GEO-041 bounds it by `ε`.
- The frustum volume formula used in AC-GEO-045.1 is the prismatoid formula for parallel similar caps (`A_0` the base
  area, `A_1 = s² A_0`).

## Invariants

### INV-GEO-040 — Shapes tessellate to valid meshes of the stated class

- **Statement:** For every valid `Shape` and valid `Tessellation`, the result mesh passes `check_mesh` for its class
  (REQ-GEO-040).
- **Verification:** property

```formal
statement := all(S, geo.valid_shape, all(T, geo.valid_tessellation,
        holds(geo.valid_as(geo.tessellate(S, T), geo.shape_class(S))))).
evidence := universal.
```

### INV-GEO-041 — Derived tessellation is not authored data

- **Statement:** A `Shape` never stores its tessellation. Tessellation is recomputed from `Shape` and `Tessellation` when
  needed; a baked `Mesh3` is a separate geometry value (component.md).
- **Verification:** static-analysis

```formal
statement := all(F, geo.shape_type_field, holds(geo.field_type(F) \== Tessellation() and geo.field_type(F) \== MeshGeometry())).
evidence := static("fields of the Shape type in geometry/shapes.md: none stores a Tessellation or a baked mesh").
```

## Error behaviour

| Case | Code |
|---|---|
| Dimension outside range | `err:geometry.parameter_out_of_range` |
| Tube radius outside range, zero or negative radius where forbidden | `err:geometry.radius_invalid` |
| Invalid tube curve, closed curve with a flat or round cap | `err:geometry.curve_invalid` |
| Too many cuts, too many samples, predicted size over limit | `err:geometry.limit_exceeded` |
| Chord-required count above `max_sides` or `max_bands` | `err:geometry.limit_exceeded` (limit = cap, actual = required) |
| Invalid polygon in an extrusion, or a scaled top outline that is not valid | `err:geometry.polygon_invalid`, `err:geometry.polygon_self_intersection` or `err:geometry.hole_not_contained`, as in `planar.md` |
| Scaled extrusion coordinate outside `GEO_COORD_LIMIT` | `err:geometry.parameter_out_of_range` |
| Non-finite value anywhere | `err:geometry.non_finite_value` |
| Lathe profile closed, or fewer than two points after cleaning | `err:geometry.curve_invalid` (REQ-GEO-055) |
| Lathe radius neither `0` at the first or last cleaned point nor in `[SHAPE_DIM_MIN, SHAPE_DIM_MAX]`, interior point on the axis, or `R = 0` | `err:geometry.radius_invalid` (REQ-GEO-055) |
| Lathe height with `|y| > SHAPE_DIM_MAX` | `err:geometry.parameter_out_of_range` (REQ-GEO-055) |

## Edge cases

| Case | Behaviour |
|---|---|
| `Capsule` with `half_length = 0` | Tessellated as a sphere with the rule of REQ-GEO-042 |
| `Lathe` whose largest radius is at most `max_chord_error` | `S = min_sides`, by REQ-GEO-055 |
| `Frustum` with both radii zero | Invalid (REQ-GEO-040) |
| `Tube` whose curve has two identical consecutive points | Invalid (curve validity) |
| `Tube` with a cut closer than `GEO_CUT_MIN_SPACING` to an end or to another cut | `err:geometry.parameter_out_of_range` |
| Radius profile sample `0` at an interior ring | Ring collapses to the centre; invalid, `err:geometry.radius_invalid` |
| `Extrude` with `top_scale` above `1` and the scaled outline outside `GEO_COORD_LIMIT` | `err:geometry.parameter_out_of_range` |

## Resource constraints

- Sphere vertex count `(B−1)·S + 2 ≤ 255 · 256 + 2 = 65 282` (with `max_bands = 256`, `max_sides = 256`).
- Tube vertex counts are in tube.md.
- Extrusion: `2(N − c)` vertices and `4(N − c) + 4h − 4` triangles, with `N ≤ TRIANGULATION_COMMAND_MAX = 256` on the command path,
  checked against `MAX_MESH_VERTICES` before writing.
- Lathe: `S·(n − z) + z` vertices and `2S(n − 1) − S·z` triangles (REQ-GEO-055), with `S ≤ max_sides ≤ 256`, checked against
  `MAX_MESH_VERTICES` and `MAX_MESH_TRIANGLES` before writing.

## Platform considerations

`cos`, `sin`, `acos` are from `eidovra_math::trig`; `ceil` and `floor` are exact rounding. Output is bit-identical.

## Security considerations

Shape parameters and curves come from untrusted payloads. All counts are derived from the validated parameters and
checked against the limits before allocation (REQ-GEO-048).

## Interaction behaviour

Shapes are edited by changing their parameters through `geometry.shape_set` (`commands.md`). Manual vertex editing
requires a baked `Mesh3` (`geometry.bake_shape`).

## Testing requirements

Tests TEST-GEO-040 to TEST-GEO-048 are specified in `tests.md`; tube tests are TEST-GEO-044 and TEST-GEO-046. The lathe
tests are TEST-GEO-055.

## Explicit non-responsibilities

- Subdivision of meshes is in `subdivision.md`.
- Self-intersection of a tube with a radius larger than its curvature radius is not detected; the result is topologically a
  valid `Solid` and may self-overlap geometrically (the mesh checker does not test geometric intersection).
- Twisted extrusion and non-planar extrusion profiles are not provided.
