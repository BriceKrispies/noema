# Eidos catalog: shape construction, topology and branching

Owner: SYN. Operations that construct geometry (primitive shapes, extrusion, tapering, segmentation, subdivision, branching).
Every operation has `catalog_version` 1. Geometry values are in metres (`language/types.md` §1, principle 6).

## 1. Primitive construction

### 1.1 One representation of each primitive

Every primitive shape is a GEO value, not an Eidos construction. A primitive operation builds the GEO `Shape` named in its row
(`geometry/shapes.md`, type:Shape) from its arguments and tessellates it with GEO's tessellation rules
(`geometry/shapes.md` REQ-GEO-041 to REQ-GEO-048) with the `Tessellation` of its `chord_error` argument:

```
Tessellation { max_chord_error: chord_error, ..Tessellation::DEFAULT }
```

and returns the `mesh` field of the `TessellationResult`. The side count, band count, tube sample count and vertex layout
(per-face vertices of a box, the cap fans, the seams) are GEO's. SYN fixes no count and no layout of its own, so the same
primitive produces the same mesh whichever operation names it (contracts §17 rule 2).

Argument mapping, applied in one place for every primitive:

| Eidos argument | GEO field |
|---|---|
| `chord_error` (`Length`, default `0.0005` m, range `[GEO_CHORD_MIN, GEO_CHORD_MAX]`, `geometry/tolerances.md`) | `Tessellation::max_chord_error` |
| `caps` `"flat"` / `"none"` / `"round"` | `CapKind::Flat` / `CapKind::None` / `CapKind::Round` |
| `taper_end` of `extrude` | `Shape::Extrude { top_scale }` |
| `depth` of `extrude` | `Shape::Extrude { height }` |

Errors of GEO are mapped in one place as well: a `err:geometry.*` error becomes `err:generator.invalid_argument` with `op`
set to the operation, `arg` set to the argument of this operation that the GEO error names, and `reason` set to the GEO error
code without its namespace; `err:geometry.limit_exceeded` becomes `err:generator.limit_exceeded` with the same `limit`, `value`
and `max`. The mapping is the only place where SYN relates GEO errors to its own codes.

### 1.2 Lathe

`lathe` is a revolution of a planar profile about the Y axis. GEO owns the revolution as `Shape::Lathe { profile: Polyline2 }`
(`geometry/shapes.md`, REQ-GEO-055), so SYN defines no revolution algorithm and no count, layout, winding, part or UV rule of its
own: REQ-GEO-055 fixes them. The profile is in the `(x = radius, y = height)` plane. The Eidos value type of the argument is
`Polyline` (`GenType::Polyline`), which is GEO's planar `Polyline2` (`geometry/curves.md`). SYN performs no check of the profile
before the call: every profile rule (the radius of each point, a closed profile, the axis end points, fewer than two points after
cleaning) is GEO's, and its `err:geometry.*` error is mapped by §1.1 to `err:generator.invalid_argument` with arg `profile`.

## 2. Shape construction

`SHAPE_DIM_MIN` and `SHAPE_DIM_MAX` are GEO's (`geometry/tolerances.md`). The only operation that builds a `Curve3` is `polyline3` (and `branch`, whose branches are two-point polylines); `tube` and `tube_samples` take a `Curve3`. The native flora and environment libraries do not call the catalog: they build GEO `Shape::Tube` values directly by rule PF-MAP (`grammars/flora-env/18-part-bodies.md`), so those operations exist for Eidos authors and the grammar mapping does not depend on them.

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `ellipsoid` | `(radii: Vec3<Length>, chord_error: Length = 0.0005) -> Mesh3` | `chord_error` 0.0005 | G | `Shape::Ellipsoid { radii }` tessellated per §1.1. | `invalid_argument` and `limit_exceeded` as mapped in §1.1; `invalid_argument` (arg `chord_error`) outside `[GEO_CHORD_MIN, GEO_CHORD_MAX]` |
| `sphere` | `(radius: Length, chord_error: Length = 0.0005) -> Mesh3` | `chord_error` 0.0005 | G | `Shape::Sphere { radius }` tessellated per §1.1. | as `ellipsoid` |
| `capsule` | `(radius: Length, half_length: Length, chord_error: Length = 0.0005) -> Mesh3` | `chord_error` 0.0005 | G | `Shape::Capsule { radius, half_length }` tessellated per §1.1. `half_length = 0` is the sphere of GEO REQ-GEO-043. | `invalid_argument` for `half_length < 0` (arg `half_length`) and as mapped in §1.1 |
| `box` | `(half_extents: Vec3<Length>) -> Mesh3` | none | G | `Shape::Box { half_extents }` tessellated per §1.1: 24 vertices, four per face, 12 triangles, part `f` on face `f` (GEO REQ-GEO-043). | as mapped in §1.1 |
| `frustum` | `(radius_bottom: Length, radius_top: Length, half_height: Length, chord_error: Length = 0.0005) -> Mesh3` | `chord_error` 0.0005 | G | `Shape::Frustum { radius_bottom, radius_top, half_height }` tessellated per §1.1; a zero radius gives an apex (GEO REQ-GEO-043). | as mapped in §1.1; both radii zero is GEO's invalid shape (REQ-GEO-040) |
| `tube` | `(path: Curve3, radius: Length, caps: Str = "flat", chord_error: Length = 0.0005) -> Mesh3` | `caps` `"flat"`, `chord_error` 0.0005 | G, Q | `Shape::Tube { curve: path, radius: RadiusProfile::Constant(radius), cuts: [], caps }` tessellated per §1.1. The sweep, its rotation-minimizing frames and its sample count are GEO's (`geometry/tube.md`). `caps` `"flat"` gives `CapKind::Flat`, `"none"` gives `CapKind::None` (an open curve gives an open tube), `"round"` gives `CapKind::Round`. | `invalid_argument` for an unknown `caps` (arg `caps`, reason `unknown_caps`) and as mapped in §1.1; `degenerate_geometry` for a path with a zero-length segment (GEO reason mapped) |
| `polyline3` | `(points: List<Vec3<Length>>, closed: Bool = false) -> Curve3` | `closed` false | Q | The `Curve::Polyline` of `geometry/curves.md` through `points` in the given order, closed when `closed` is true. Points are stored as given. The path for `tube` and `tube_samples`, and the input of `branch`. | `invalid_argument` for fewer than 2 points, or fewer than 3 when `closed` (arg `points`, reason `too_few_points`); `invalid_argument` (arg `points`, reason `coordinate_range`) for a component with `|x| > GEO_COORD_LIMIT`; `degenerate_geometry` (reason `repeated_point`) for a repeated consecutive point; `limit_exceeded` above `max_curve_points` |
| `tube_samples` | `(path: Curve3, radii: List<Length>, caps: Str = "flat", chord_error: Length = 0.0005) -> Mesh3` | `caps` `"flat"`, `chord_error` 0.0005 | G, Q | As `tube`, with `RadiusProfile::Samples(radii)` in place of the constant radius: `radii[k]` is the radius at the arc-length fraction `k / (len(radii) − 1)` (GEO `geometry/tube.md`), linear between samples. For a path of `n` points of equal spacing, `n` radii give the radius at each point; for another spacing the author gives the radii at the fractions above. | `invalid_argument` for `len(radii)` outside `PROFILE_SAMPLES_MIN..=MAX_TUBE_SAMPLES` or a radius outside `[SHAPE_DIM_MIN, SHAPE_DIM_MAX]` (arg `radii`, GEO reason mapped by §1.1), and every error of `tube` |
| `lathe` | `(profile: Polyline2, chord_error: Length = 0.0005) -> Mesh3` | `chord_error` 0.0005 | G | `Shape::Lathe { profile }` (GEO REQ-GEO-055) tessellated per §1.1, with the profile in the `(x = radius, y = height)` plane; counts, layout and orientation are REQ-GEO-055's. | `invalid_argument` (arg `chord_error`) outside `[GEO_CHORD_MIN, GEO_CHORD_MAX]`; GEO's lathe errors mapped by §1.1 to `invalid_argument` (arg `profile`, reason = the GEO code without its namespace, for example `curve_invalid`, `radius_invalid`, `parameter_out_of_range`) and `limit_exceeded` |
| `polygon_regular` | `(sides: Int, radius: Length) -> Polygon` | none | S | Vertices `(r cos(2πi/n), r sin(2πi/n))` for `i` in `0..n`, counter-clockwise. | `invalid_argument` for `sides` outside `3..=256` (arg `sides`, reason `sides_range`) or `radius` not finite or outside `[SHAPE_DIM_MIN, SHAPE_DIM_MAX]` (arg `radius`, reason `radius_range`; zero and negative values are refused) |
| `polygon` | `(points: List<Vec2<Length>>) -> Polygon` | none | Y | Outer ring from `points` in the given order. The points are stored as given. The ring must be simple. Algorithm: test every pair of non-adjacent edges `(e_i, e_j)`, `j >= i + 2` and not `(0, n−1)`. Two edges conflict when their endpoints straddle each other or any endpoint lies on the other edge. Every orientation test is the exact sign of `orient2d` on the f64 inputs, computed with Shewchuk's adaptive exact predicate (References). The fuel is charged before the test (class Y, `n` = point count). | `invalid_argument` for fewer than 3 points; `degenerate_geometry` with reason `repeated_point` for a repeated consecutive point, and reason `self_touching` for a self-intersecting or touching ring (collinear overlap counts as touching) |
| `polyline` | `(points: List<Vec2<Length>>, closed: Bool = false) -> Polyline` | `closed` false | S | Points stored as given. | `invalid_argument` for fewer than 2 points, or fewer than 3 when `closed`; `degenerate_geometry` for a repeated consecutive point |
| `extrude` | `(profile: Polygon, depth: Length, taper_end: Real = 1.0) -> Mesh3` | `taper_end` 1.0 | G | `Shape::Extrude { polygon: profile, height: depth, top_scale: taper_end }` tessellated by GEO (REQ-GEO-045): the profile in the plane `z = 0` extruded to `z = depth`, the top outline scaled by `taper_end` about the origin in XY. Caps, sides and counts are GEO's. | `invalid_argument` for `depth <= 0`, or `taper_end` outside `(0, EXTRUDE_SCALE_MAX]` (arg `taper_end`); as mapped in §1.1 |

## 3. Tapering, segmentation and subdivision

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `taper` | `(mesh: Mesh3, axis: Str, start: Length, end: Length, scale_start: Real = 1.0, scale_end: Real = 0.5) -> Mesh3` | `scale_start` 1.0, `scale_end` 0.5 | T | `axis` is `"x"`, `"y"` or `"z"`. For a vertex with coordinate `c` along `axis`, let `u = clamp((c − start) / (end − start), 0, 1)` and `s = scale_start + (scale_end − scale_start) * u`. The two other coordinates are multiplied by `s`. The axis coordinate is unchanged. Triangles and winding are unchanged. | `invalid_argument` when `axis` is unknown (arg `axis`), `end <= start` (arg `end`), or a scale is not positive (arg `scale_start` or `scale_end`) |
| `segment` | `(mesh: Mesh3, axis: Str, cuts: List<Length>) -> List<Mesh3>` | none | T | Splits the mesh by planes `c = cut_k` perpendicular to `axis`, by the clipping algorithm of §3.1, which is SYN's own and depends on no GEO clip operation. `cuts` is strictly ascending, at most 255 values. Pieces are returned in ascending order of coordinate, from the bottom piece to the top piece; a piece has an open boundary along each cut and no cap (§3.1). An empty `cuts` returns the one-element list holding the input mesh unchanged. | `invalid_argument` when `cuts` is not strictly ascending (arg `cuts`, reason `not_ascending`) or has more than 255 values, or a cut that is not finite (arg `cuts`, reason `non_finite`); `degenerate_geometry` (reason `empty_piece`) when a piece contains no triangle; `limit_exceeded` when the triangles of the pieces exceed `max_mesh_triangles` |
| `subdivide` | `(mesh: Mesh3, levels: Int = 1, mode: Str = "loop") -> Mesh3` | `levels` 1, `mode` `"loop"` | G | Subdivision by GEO (`geometry/subdivision.md`) with `SubdivideMode::Loop` for `"loop"` and `SubdivideMode::Midpoint` for `"midpoint"`, applied `levels` times. Output triangles `T_in * 4^levels`. | `invalid_argument` for `levels` outside `0..=4` or an unknown `mode`; `limit_exceeded` when `T_in * 4^levels > max_mesh_triangles` |

### 3.1 Segment algorithm

Let `a` be the unit vector of `axis` (`"x"`, `"y"` or `"z"`, an unknown axis being `invalid_argument` with arg `axis`), `c(v) = v · a` the coordinate of a vertex, and `cuts = [k_0, ..., k_{K-1}]`. There are `K + 1` pieces. Piece `j` holds the part of the mesh with `lo_j <= c <= hi_j`, where `lo_0 = -inf`, `hi_K = +inf`, `lo_j = k_{j-1}` and `hi_j = k_j`. Every comparison is on `f64` values and exact.

1. **Triangle placement.** For triangle `t` with vertices `v0, v1, v2` and coordinates `c0, c1, c2`, piece `j` receives the polygon `t ∩ {lo_j <= c <= hi_j}`. A triangle whose three coordinates are all equal to one cut `k_m` is a flat triangle on that cut; it goes to piece `m + 1` only (the piece above), so no triangle is in two pieces. Every other triangle goes, clipped, to each piece whose slab it meets in a polygon of positive area; a triangle that meets a slab only along an edge or a vertex contributes nothing to it.
2. **Clipping against one plane `c = k`.** Walk the polygon corners in order `v0, v1, v2`, treating the last edge as closing. A corner is *inside* when it satisfies the bound of the slab. For each edge `(p, q)` whose ends lie strictly on opposite sides of the plane, add the crossing point `x = p' + ((k − c(p')) / (c(q') − c(p'))) · (q' − p')`, where `(p', q')` is the edge ordered by ascending original vertex index, and then set the component of `x` along `a` to `k` exactly. The corner list of the clipped polygon is the inside corners and the crossing points in walking order. Clipping against `lo_j` and then `hi_j` gives a polygon of 3 to 5 corners; 0 or 1 or 2 corners mean the triangle contributes nothing. A polygon of `n` corners is cut into the triangles `(0, i, i + 1)` for `i` in `1..n−1`, which keeps the winding of the input triangle. Each output triangle keeps the `PartId` of its input triangle. When `corner_uv` is present, a crossing point takes the corner uv interpolated with the same ratio, and an inside corner keeps its uv.
3. **Shared crossing points.** A crossing point is created once per piece and per `(min index, max index, plane)` and is shared by both triangles that use that edge, so two triangles on either side of an edge of the input share the new vertex in the piece.
4. **Vertex order.** In each piece the output triangles are in input-triangle order, then in the order of step 2. Vertices are numbered by first use in that triangle list, corner by corner, and only used vertices exist. The pieces are `Mesh3` values of class `Surface`; the class of a piece is `Surface` even when the input is `Solid`, because no cap is made (the cut boundary is open). Each piece is checked with `Mesh3::validate` (GEO) as a `Surface`.
5. **Counts.** A clipped polygon of `n` corners (3 to 5) gives `n − 2` triangles, so one input triangle gives at most 3 triangles in one piece, and `T_j` is the sum of `n − 2` over the triangles that meet slab `j`. A triangle with no crossing of a cut lies in exactly one piece unchanged (3 corners, one triangle). A triangle crossed by exactly one cut gives 1 triangle on one side and 1 or 2 on the other (3 and 4 corners). `V_j` is the number of distinct input vertices and crossing points used by piece `j`. The limit `max_mesh_triangles` applies to `T_0 + ... + T_K`, checked after step 4.

AC-SYN-030.9 states the properties that the tests check: the total area of the pieces equals the area of the input within `1e-12` relative, every vertex that is on a cut has the coordinate exactly equal to that cut, every output triangle lies inside the slab of its piece, and the outputs are bit-identical on every platform.

## 4. Branching

### 4.1 branch

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `branch` | `(parent: Curve3, count: Int, at: Real, length: Length, angle: Angle, spread: Real = 0.25, stream: Str) -> List<Curve3>` | `spread` 0.25 | Q | Creates `count` straight branches of length `length` leaving `parent` at arc-length fraction `at` (§4.2). Branch `i` is a two-point `Curve3::Polyline`. | `invalid_argument` for `count` outside `1..=64`, `at` outside `[0, 1]`, `length` not finite or outside `[SHAPE_DIM_MIN, SHAPE_DIM_MAX]` (arg `length`, reason `length_range`; zero and negative values are refused), `spread` outside `[0, 1]`, `angle` outside `[0, π]`, or a bad `stream` (`seeds-and-keys.md` §2.1); `degenerate_geometry` when the parent has zero length |

### 4.2 Algorithm

1. Let `p` be the point of `parent` at arc-length fraction `at` (GEO curve arc-length evaluation, `geometry/curves.md`) and `t`
   its unit tangent. If `|t·e_y| > 0.99`, let `e = e_x`, otherwise `e = e_y`.
2. Frame: `f1 = normalize(cross(t, e))`, `f2 = cross(t, f1)`. These are orthonormal.
3. Azimuth and tilt for branch `i` in `0..count` (stream draws from `stream_seed`, `seeds-and-keys.md` §2.3):
   - `φ_i = 2π · draw_unit_f64(stream_seed, i)`;
   - `α_i = clamp(angle · (1 + spread · (2 · draw_unit_f64(stream_seed, count + i) − 1)), 0, π)`.
4. Direction `d_i = cos(α_i) · t + sin(α_i) · (cos(φ_i) · f1 + sin(φ_i) · f2)`, evaluated in that order of operations with libm
   `cos` and `sin`.
5. Branch `i` is the polyline `[p, p + length · d_i]`.

Indices consumed: `0..2·count`. Two calls with the same stream key and the same parent produce the same branches.

## 5. Requirements and tests

REQ-SYN-029 and REQ-SYN-030 in `requirements-runtime.md`. Golden tests per operation: `tests.md` §4. The agreement of each
primitive with its GEO shape is AC-SYN-030.7 (TEST-SYN-092).
