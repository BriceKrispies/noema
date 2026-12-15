# Geometry test specification

Every test named here verifies acceptance criteria or invariants of `geometry/`. A test is a `TEST-GEO-NNN` identifier with its
`Verifies` list, its `Method` and its `Tier`. Test code lives in the `geometry` crate's test targets. The coordinator runs the suites
on the stack (contracts §17 and the project test budget); this file names what each suite must check, and the method names the
verification technique of identifiers.md §5. The tests use seeded inputs (contracts §12) so that a failure is reproducible from its seed.

## Tiers and budgets

Every test has one tier.

- **Routine** runs in every stack gate. Its operation budget per test is `5 · 10^7` primitive operations (estimated, counting one
  arithmetic operation, one comparison, or one library call as one operation), and the whole routine tier of `geometry` runs within the
  project test budget (contracts §17). Routine tests use the smaller counts stated in their Method.
- **Heavy** runs once per stack as a named coordinator check (the stack's full verification). Its operation budget per test is
  `10^10` operations (estimated). Heavy tests do not run on an agent's own change; they are the full counts of the Method.

A count written as "N (heavy M)" means `N` in the routine tier and `M` in the heavy tier. DEF-GEO-R1-041 is resolved by these tiers.
The routine tier of `geometry` is at most `5 · 10^9` operations in total (estimated: 100 routine tests at the per-test budget,
the sum of which is the bound). Tests of the core are agreement checks between the emitted Rust and Noema's reference
machine, plus the criteria of each file (ADR-0015). Static checks (TEST-GEO-001, TEST-GEO-008, TEST-GEO-047) are regression
checks on the emitted Rust; the Noema kernel enforces the same rules on the definitions.

Test identifiers are grouped by file. The number ranges follow the requirement numbers of each file.

## Vectors, transforms and bounds (vectors-transform.md)

### TEST-GEO-001 — Operation allow-list and cross-target products

- **Verifies:** AC-GEO-001.1, AC-GEO-001.2
- **Method:** Noema kernel rule check of the allow-list and the ARCH-LINT-014 regression scan over the emitted `geometry` crates (static-analysis); 10 000 (heavy 10 000 000) seeded inputs of `dot`, `cross`, `Quat::mul_quat`, `Quat::mul_vec3` compared by `f64::to_bits` on native x86-64, native aarch64 and wasm32 (conformance).
- **Tier:** routine (static analysis, 1 000 inputs); heavy (conformance)

### TEST-GEO-002 — Transform validation boundaries and identity

- **Verifies:** AC-GEO-002.1, AC-GEO-002.2, INV-GEO-001
- **Method:** Boundary-value transforms (`1e-8`, `1e8`, `1e6` and their neighbours), 4 096 (heavy 4 096) cases, checked for the exact accept/reject split (exhaustive); identity applied to points compared bit-exactly (unit).
- **Tier:** routine

### TEST-GEO-003 — Affine composition, inversion and the conditioning rule

- **Verifies:** AC-GEO-003.1, AC-GEO-003.2, AC-GEO-003.3
- **Method:** Composition against the matrix product on 10 000 (heavy 1 000 000) seeded inputs (property); the rotated `R · diag(1e8, 1e-8, 1)` case returns `err:geometry.singular_transform` (unit); round trips `|A⁻¹(A(p)) − p| ≤ 1e-11 · max(1, |p|)` on 10 000 seeded maps with `κ_F ≤ GEO_COND_MAX` (property); singular threshold at `|det| = GEO_EPS_DET` (exhaustive boundary).
- **Tier:** routine (1 000 seeded); heavy (full counts)

### TEST-GEO-004 — Transform interpolation

- **Verifies:** AC-GEO-004.1, AC-GEO-004.2, AC-GEO-004.3
- **Method:** Endpoint bit-equality for `t = 0` and `t = 1`, and `t` outside `[0, 1]` rejected (unit); slerp angular error against the 50-digit `mpmath` fixtures on 1 000 (heavy 10 000) seeded pairs (property); scale lerp `−1 → 1` at `t = 0.5` returns `singular_transform`, at `t = 0.25` returns a transform with scale `−0.5`, and a result scale above `GEO_SCALE_MAX` returns `invalid_transform` (unit).
- **Tier:** routine (unit and 1 000 pairs); heavy (10 000 pairs)

### TEST-GEO-005 — Bounds operations

- **Verifies:** AC-GEO-005.1, INV-GEO-002
- **Method:** Exhaustive small integer grids for `from_points`, `union`, `contains` and `intersects` with the inclusive rules (exhaustive); `min ≤ max` checked on every constructed bounds (property).
- **Tier:** routine

### TEST-GEO-006 — Normal transform keeps perpendicularity

- **Verifies:** AC-GEO-006.1
- **Method:** 1 000 (heavy 10 000) seeded tangent/normal pairs under shearing affine maps, with the bound of the criterion (property).
- **Tier:** routine (heavy at full count)

### TEST-GEO-007 — Exact TRS decomposition

- **Verifies:** AC-GEO-007.1, AC-GEO-007.2, AC-GEO-007.3
- **Method:** 3 456 exact TRS inputs enumerated (AC-GEO-007.2) and 1 000 (heavy 10 000) seeded inputs of both kinds of AC-GEO-007.1, each checked by `from_transform` in canonical bits (exhaustive, property); the two refused inputs of AC-GEO-007.3 return `None` (unit).
- **Tier:** routine (heavy at full count)

### TEST-GEO-009 — JSON forms of GEO value types

- **Verifies:** AC-GEO-009.1
- **Method:** 1 000 (heavy 100 000) seeded values of each listed type round-tripped through the JSON form, and 500 (heavy 50 000) mutated documents decoded (round-trip, fuzz).
- **Tier:** routine (heavy at full count)

### TEST-GEO-008 — Named tolerances are the only thresholds

- **Verifies:** AC-GEO-008.1, AC-GEO-008.2, INV-GEO-003
- **Method:** Static scan of the emitted `geometry` Rust and of its Noema definitions for threshold literals (static-analysis); unit test comparing every `geometry::tol` constant and limit to `tolerances.md` (unit); the error table of `errors.md` §1 against the `GeometryCode` enum, one row per variant with no extra row, and every `err:geometry.*` identifier of the geometry files found in that table (static-analysis).
- **Tier:** routine

## Planar geometry (planar.md)

### TEST-GEO-010 — Polyline validity grid

- **Verifies:** AC-GEO-010.1
- **Method:** Exhaustive point counts 0 to 4 and consecutive distances `0`, `1e-10`, `1e-9`, `2e-9` for open and closed polylines (exhaustive).
- **Tier:** routine

### TEST-GEO-011 — Polygon failure modes, validity and translation

- **Verifies:** AC-GEO-011.1, AC-GEO-011.2, INV-GEO-010
- **Method:** The 40-polygon failure corpus, one failure mode each, expecting the stated code, and a valid polygon with eight holes accepted (exhaustive); the 40-case corpus at offsets `(0, 0)`, `(1e3, −1e3)`, `(999 999, 999 999)` m (exhaustive); simple-and-disjoint property on normalized polygons (property, 1 000 heavy 10 000).
- **Tier:** routine

### TEST-GEO-012 — Polygon normalization

- **Verifies:** AC-GEO-012.1
- **Method:** 1 000 (heavy 10 000) seeded polygons with injected duplicates and reversed rings: orientation signs, area change, idempotence (property).
- **Tier:** routine (heavy at full count)

### TEST-GEO-013 — Edge intersection predicate

- **Verifies:** AC-GEO-013.1
- **Method:** 10 000 (heavy 100 000) seeded segment pairs, compared with exact rational arithmetic on the f64 inputs outside the `[0.5, 2] · GEO_EPS_POS` band (property).
- **Tier:** routine (heavy at full count)

### TEST-GEO-014 — Triangulation count, orientation and determinism

- **Verifies:** AC-GEO-014.1, AC-GEO-014.2, AC-GEO-014.3, INV-GEO-011
- **Method:** 1 000 (heavy 10 000) seeded polygons with up to 64 vertices and 4 holes: count `N + 2h − 2 − c`, CCW orientation, area sum (property); the partition corpus at the `GEO_EPS_POS` scale of AC-GEO-014.3 (exhaustive); byte-identical `Mesh2` encodings in one process and across native and wasm32 (conformance). A 1 024-vertex job-form polygon is triangulated (unit).
- **Tier:** routine; the native-and-wasm32 conformance run is heavy

### TEST-GEO-015 — Typed triangulation failure and fuzzing

- **Verifies:** AC-GEO-015.1
- **Method:** The 40 invalid polygons return identical codes from validation and triangulation (exhaustive); a seeded fuzz run of 10 000 (heavy 10 000 000) mutated polygons yields zero panics and zero `triangulation_failed` results on validated input (fuzz).
- **Tier:** routine (10 000); heavy (10 000 000)

### TEST-GEO-016 — Mesh2 corruption corpus

- **Verifies:** AC-GEO-016.1
- **Method:** 31 corrupted planar meshes, one violation each (including `vertex_unreferenced`), expecting exactly one matching code (exhaustive).
- **Tier:** routine

### TEST-GEO-017 — Triangulation counted units

- **Verifies:** AC-GEO-014.4
- **Method:** `WL-GEO-TRI` run once as `GeometryJob::Triangulate`, with the step-4 units read from the step protocol and compared with 1 024 orient units and 1 045 504 containment units (perf-regression); 1 000 (heavy 10 000) seeded polygons of up to 64 vertices and 4 holes, run with an instrumented predicate counter, whose predicate calls are compared with the summed step units (property).
- **Tier:** routine (1 000 polygons); heavy (10 000 polygons)

## Curves (curves.md)

### TEST-GEO-020 — Curve validity grid

- **Verifies:** AC-GEO-020.1, INV-GEO-020
- **Method:** Exhaustive point counts 0 to 4 per kind, consecutive distances, `alpha` boundary values, and limit overflow (exhaustive); `eval` total and finite on valid inputs (property, 1 000 seeded).
- **Tier:** routine

### TEST-GEO-021 — Bézier and Catmull–Rom evaluation

- **Verifies:** AC-GEO-021.1, AC-GEO-021.2
- **Method:** 1 000 (heavy 10 000) seeded Bézier curves against exact rational Bernstein sums (property); 1 000 (heavy 10 000) seeded Catmull–Rom point sets interpolating their points, with knot values from AC-GEO-022.1 (property); affine invariance on 1 000 seeded affine maps within `1e-12` (property).
- **Tier:** routine (heavy at full count)

### TEST-GEO-022 — Catmull–Rom knots, phantoms and closed loops

- **Verifies:** AC-GEO-022.1
- **Method:** Knot differences for `alpha` `0.5` and `1.0` with the open phantoms `t_{−1}` and `t_n`, and the closed-loop knots `t_k = t_{k mod n} + ⌊k/n⌋ L` over the test set (unit); `u = 1` maps to the last knot (unit).
- **Tier:** routine

### TEST-GEO-023 — Arc-length table and resampling

- **Verifies:** AC-GEO-023.1, AC-GEO-023.2, INV-GEO-021
- **Method:** 500 (heavy 5 000) seeded curves against adaptive Gauss–Legendre length at `1e-5` relative (numerical); a 65 536-point polyline table has `65 535` entries (exact); resampling gaps for `n` from 2 to 256 (property); `resample(1)` and `resample(4 097)` refuse (unit); table monotonicity (property).
- **Tier:** routine (heavy at full count)

## Mesh3 (mesh3.md)

### TEST-GEO-030 — Attribute lengths and count limits

- **Verifies:** AC-GEO-030.1, AC-GEO-030.2, AC-GEO-030.3, INV-GEO-030
- **Method:** Length mismatch by one for each attribute over the corpus of TEST-GEO-016 extended (exhaustive); inclusive count limits and the part-id limit (unit); NaN and infinite payload positions, and a payload position at `1e7` (unit); arrays agree on every stored mesh (property).
- **Tier:** routine

### TEST-GEO-031 — Triangle rules at thresholds

- **Verifies:** AC-GEO-031.1
- **Method:** 1 000 seeded triangles at area and index thresholds; 100 meshes with one duplicate each; UV bounds at `−1e-12`, `0`, `1`, `1 + 1e-12` (exhaustive).
- **Tier:** routine

### TEST-GEO-032 — Manifold and orientation fixtures

- **Verifies:** AC-GEO-032.1, AC-GEO-032.2, AC-GEO-032.3, INV-GEO-031
- **Method:** One fixture per violation code, the tetrahedron, octahedron, 16 × 12 torus and open cube (exhaustive); signed volume of the tessellated unit sphere within `1e-3` relative of `4π/3` (numerical); the 1 mm cube and tetrahedron at the three offsets, and a reflected copy, classified as stated (exhaustive); every stored `Solid` closed and outward (property, 500 heavy 5 000).
- **Tier:** routine

### TEST-GEO-033 — Coincident vertex counting

- **Verifies:** AC-GEO-033.1
- **Method:** Grid meshes with seam pairs at distances `0`, `1e-10`, `1e-9`, `2e-9` (exhaustive).
- **Tier:** routine

### TEST-GEO-034 — Vertex normals

- **Verifies:** AC-GEO-034.1, AC-GEO-034.2
- **Method:** Radial normals of the tessellated unit sphere within `1e-3` radians (numerical); canonical encoding contains no normal field and is identical for meshes differing only in computed normals (round-trip).
- **Tier:** routine

### TEST-GEO-035 — Transform with reflection and limits

- **Verifies:** AC-GEO-035.1, AC-GEO-035.2, AC-GEO-035.3
- **Method:** Reflection of the unit sphere across 200 (heavy 2 000) seeded planes preserves the signed volume (numerical); corner UVs follow the swapped corners on 1 000 (heavy 10 000) random meshes (property); a vertex at `(1e2, 0, 0)` scaled by `1e5` returns `parameter_out_of_range` with the mesh unchanged, and an overflowing transform returns `non_finite_value` (unit).
- **Tier:** routine (heavy at full counts)

### TEST-GEO-036 — Part assignment by plane

- **Verifies:** AC-GEO-036.1
- **Method:** 1 000 (heavy 10 000) seeded meshes and planes against the centroid rule evaluated in f64; non-unit normal rejected (property).
- **Tier:** routine (heavy at full count)

### TEST-GEO-037 — Check report completeness

- **Verifies:** AC-GEO-037.1, AC-GEO-037.2
- **Method:** Mesh with three injected faults of different kinds; sorted issue list; repeated query bit-identical; a mesh with one out-of-range index and one duplicate triangle reports only the index issue; a direct call of `validate_arrays` on raw arrays with a NaN position gives the fixed report of AC-GEO-037.2, and the same arrays with a second component of `1e7` give the same report (unit).
- **Tier:** routine

### TEST-GEO-038 — Vertex map validity from operations

- **Verifies:** AC-GEO-038.1, AC-GEO-082.1
- **Method:** 500 (heavy 5 000) seeded topology operations pass the structural check of REQ-GEO-038 and the parent-weighted position check (property).
- **Tier:** routine (heavy at full count)

## Geometry component (component.md)

### TEST-GEO-039 — Payload validity and kind table

- **Verifies:** AC-GEO-039.1, AC-GEO-039.2, INV-GEO-039
- **Method:** 500 (heavy 5 000) seeded payloads per inner form with one injected defect each, expecting the owning rule's code (property); the five-row `kind_name` and `dim` table (unit); stored payloads valid after each command (property).
- **Tier:** routine

## Shapes and tubes (shapes.md, tube.md)

### TEST-GEO-040 — Shape validity boundaries and mesh class

- **Verifies:** AC-GEO-040.1, AC-GEO-040.2, INV-GEO-040, INV-GEO-041
- **Method:** Each dimension at `SHAPE_DIM_MIN − ulp`, `SHAPE_DIM_MIN`, `SHAPE_DIM_MAX`, `SHAPE_DIM_MAX + ulp` and `0` (exhaustive); 100 (heavy 500) seeded shapes of every kind pass `check_mesh` with the stated class (property); the field list of the `Shape` type in the rustdoc JSON output holds no tessellation or `Mesh3` field (static-analysis).
- **Tier:** routine

### TEST-GEO-041 — Tessellation counts from the chord error

- **Verifies:** AC-GEO-041.1, AC-GEO-041.2
- **Method:** 1 000 (heavy 10 000) seeded radii for the sagitta bound, with the refusal above `r_max(256)`; 1 000 (heavy 10 000) seeded `max_bands` values for evenness and the cap; the unit sphere with the default parameters has 100 bands, 100 sides and 9 902 vertices, and `max_bands = 64` is refused with `actual = 100` (unit).
- **Tier:** routine (heavy at full counts)

### TEST-GEO-042 — Sphere and ellipsoid tessellation

- **Verifies:** AC-GEO-042.1, AC-GEO-042.2
- **Method:** Vertices on the sphere within `1e-12`; signed volume (numerical); vertex count `(B−1)·S + 2` and the UV unwrapping per triangle (exhaustive).
- **Tier:** routine

### TEST-GEO-043 — Capsule, frustum and box counts

- **Verifies:** AC-GEO-043.1, AC-GEO-043.2
- **Method:** Counts for the two-radius frustum, the one-zero-radius frustum and the box, with part per face; `check_mesh` as `Solid`, band and cap orientation and frustum UVs of AC-GEO-043.2 (exhaustive, property).
- **Tier:** routine

### TEST-GEO-044 — Tube frames, caps and closed loops

- **Verifies:** AC-GEO-044.1, AC-GEO-044.2, AC-GEO-044.3, AC-GEO-044.4, AC-GEO-044.5, AC-GEO-044.6, AC-GEO-044.7
- **Method:** Rotation-minimizing frame error against the 50-digit `mpmath` fixtures over 200 (heavy 2 000) seeded curves (numerical); cap volumes for `Flat` and `Round` (numerical); closed tube welds on 100 (heavy 1 000) seeded closed Catmull–Rom curves, with the closing frame check of AC-GEO-044.4 on 200 seeded closed curves (exhaustive, property); the end frame of AC-GEO-044.5 on 200 seeded open curves (numerical); the regular-fraction cut of AC-GEO-044.6 (unit); the UV ranges and orientation of AC-GEO-044.7 on 500 seeded tubes (property); a closed curve with a cap returns `curve_invalid` (unit).
- **Tier:** routine (heavy at full counts)

### TEST-GEO-045 — Extrusion counts, volume and parts

- **Verifies:** AC-GEO-045.1, AC-GEO-045.2, AC-GEO-045.3
- **Method:** Counts `4(N − c) + 4h − 4` and `2(N − c)`, and the volume identities for `top_scale` 1 and `s` on seeded polygons with holes (property); the part count `2 + h`, the part extents, and the `top_scale = 1e-9` and `1e-3` boundary cases (unit); the collinear square of AC-GEO-045.3 closed as `Solid` (unit).
- **Tier:** routine

### TEST-GEO-046 — Segmentation keeps connectivity

- **Verifies:** AC-GEO-046.1
- **Method:** 500 (heavy 5 000) seeded tubes with 0 to 255 cuts, closed tubes included, and 500 (heavy 5 000) seeded meshes with random planes; bit-identical connectivity and part counts (property).
- **Tier:** routine (heavy at full counts)

### TEST-GEO-047 — No boolean or SDF entry point

- **Verifies:** AC-GEO-047.1
- **Method:** Scan of the public item list of the crate's rustdoc JSON output for forbidden name prefixes (static-analysis).
- **Tier:** routine

### TEST-GEO-048 — Deterministic tessellation and limits

- **Verifies:** AC-GEO-048.1, AC-GEO-048.2
- **Method:** Byte-identical `TessellationResult` encodings on native and wasm32 for 500 seeded shapes (conformance); predicted counts equal actual counts for 500 seeded shapes below the limit, and over-limit shapes are refused before output (unit).
- **Tier:** routine (counts); heavy (conformance)

## Subdivision (subdivision.md)

### TEST-GEO-049 — Explicit-count tessellation

- **Verifies:** AC-GEO-049.1, AC-GEO-049.2
- **Method:** 100 (heavy 500) seeded primitives of the four kinds with seeded `(sides, bands)` pairs, vertex counts and `sides`/`bands` of the result compared with the formulas (property); `check_mesh` as the stated class (property); the sphere with `sides = 8`, `bands = 8` has 58 vertices (unit); out-of-range counts, odd bands, and tube or extrude shapes refused (unit).
- **Tier:** routine (heavy at full count)

### TEST-GEO-055 — Lathe validity, counts, parts and UVs

- **Verifies:** AC-GEO-055.1, AC-GEO-055.2, AC-GEO-055.3
- **Method:** Boundary profiles of AC-GEO-055.1 (unit); 500 (heavy 5 000) seeded profiles checked for counts, class, `check_mesh` and the UV and part rules of AC-GEO-055.2 and AC-GEO-055.3 (property).
- **Tier:** routine (heavy at full count)

### TEST-GEO-050 — Subdivision counts and class

- **Verifies:** AC-GEO-050.1, AC-GEO-050.2, INV-GEO-050, AC-GEO-054.1
- **Method:** 100 (heavy 500) seeded meshes with levels 1 to 4 against the closed forms and the level-by-level recurrence (property); class and volume sign preserved (property); predicted equals actual size (property).
- **Tier:** routine (heavy at full counts)

### TEST-GEO-051 — Midpoint exactness

- **Verifies:** AC-GEO-051.1, INV-GEO-051
- **Method:** Bit-equality of original vertices and of `0.5·(a + b)` midpoints on 500 (heavy 5 000) seeded meshes (property).
- **Tier:** routine (heavy at full count)

### TEST-GEO-052 — Loop rules and closed forms

- **Verifies:** AC-GEO-052.1, AC-GEO-052.2, AC-GEO-052.3
- **Method:** `β_6 = 1/16` in f64 within `1e-15`; `β_5` against `(13 − √5)/128`; the icosahedron radii `r_v` and `r_e` against their closed forms within `1e-12` (numerical); open 4 × 4 grid boundary and interior positions (numerical).
- **Tier:** routine

### TEST-GEO-053 — Attribute and vertex-map inheritance

- **Verifies:** AC-GEO-053.1, AC-GEO-053.2
- **Method:** Part and UV inheritance bit-exact on 500 (heavy 5 000) seeded meshes (property); the vertex map of every original and edge vertex equals its specification (property).
- **Tier:** routine (heavy at full count)

### TEST-GEO-054 — Subdivision preconditions, limits and chains

- **Verifies:** AC-GEO-054.1, AC-GEO-054.2, AC-GEO-054.3
- **Method:** Predicted size equals actual size on 500 (heavy 5 000) seeded meshes (property); the `level_maps` chain has `levels` entries whose `new_count`/`old_count` link, and each map passes REQ-GEO-038 (property); the composed parent count and weights at levels 3 and 4 on 500 (heavy 5 000) seeded meshes (property); levels `0` and `5` refused (unit); over-limit inputs refused before output (unit).
- **Tier:** routine

## Spatial queries (spatial.md)

### TEST-GEO-060 — Ray–triangle reference and invalid rays

- **Verifies:** AC-GEO-060.1, AC-GEO-060.2
- **Method:** 2 000 (heavy 100 000) seeded rays against exact rational arithmetic outside the boundary band (property); degenerate directions, `max_t` values, origins and origin components beyond the coordinate limit refused (unit).
- **Tier:** routine (2 000 rays); heavy (100 000 rays)

### TEST-GEO-061 — Point location on polygons

- **Verifies:** AC-GEO-061.1
- **Method:** 50 (heavy 500) seeded valid polygons with 1 000 (heavy 10 000) points each against an exact reference outside the boundary band; points on vertices return `OnBoundary` (property).
- **Tier:** routine (heavy at full counts)

### TEST-GEO-062 — Closest point distances, targets and ties

- **Verifies:** AC-GEO-062.1
- **Method:** 1 000 (heavy 10 000) seeded points against the exact minimum over triangles, ring edges and segments within `1e-12`; 1 000 (heavy 1 000) seeded tie constructions returning the smallest index; a degenerate polyline or empty mesh refused (property, unit).
- **Tier:** routine (heavy at full count)

### TEST-GEO-063 — BVH structure and repeatability

- **Verifies:** AC-GEO-063.1, AC-GEO-063.2, INV-GEO-060
- **Method:** Coverage, leaf sizes, bounds nesting, depth and node count on 50 (heavy 500) seeded meshes (property); a 2^21-triangle uniform-centroid build has maximum depth at most 62 (heavy, one build); byte-identical BVH encodings on native and wasm32 for 200 seeded meshes (conformance); `Bvh::build` above `MAX_BVH_TRIANGLES` refused (unit).
- **Tier:** routine (structure); heavy (depth build and conformance)

### TEST-GEO-064 — BVH equals brute force

- **Verifies:** AC-GEO-064.1, INV-GEO-061
- **Method:** 20 seeded meshes up to 512 triangles, 200 rays and 200 points each, compared bit-for-bit with a brute-force scan (property); the axis-aligned box corpus with grazing and face-plane rays (exhaustive). Heavy: 200 seeded meshes up to 4 096 triangles, 2 000 rays and 2 000 points each, and the box corpus.
- **Tier:** routine (20 meshes); heavy (200 meshes)

### TEST-GEO-065 — BVH job counted units and step bounds

- **Verifies:** AC-GEO-063.3
- **Method:** `WL-GEO-BVH` built once as `GeometryJob::BuildBvh`, with the root's pass units (2a, 2c, 2f, and no 2e) and every step's units read from the step protocol and compared with the counts of AC-GEO-063.3 (perf-regression); 200 seeded meshes of up to 4 096 triangles, with the summed step units compared with the node-pass sum of Algorithm: BVH construction (property).
- **Tier:** heavy (the 1 048 576-triangle build); the 200-mesh property check runs in the routine tier

## Surface space (surface.md)

### TEST-GEO-070 — Surface metric is linear and exact

- **Verifies:** AC-GEO-070.1, INV-GEO-070
- **Method:** 1 000 (heavy 10 000) seeded extent and parameter triples compared bit-exactly; out-of-range, non-finite and invalid-extent cases (exhaustive).
- **Tier:** routine (heavy at full count)

### TEST-GEO-071 — Surface coverage and stored kinds

- **Verifies:** AC-GEO-071.1, AC-GEO-071.2, INV-GEO-071
- **Method:** 500 (heavy 5 000) seeded meshes with random part assignments, and missing, extra and duplicate entries (property); stored kinds of tessellated shapes, survival of kinds through 500 seeded `assign_parts` edits, and `set_surface` kind-change refusal (property).
- **Tier:** routine (heavy at full count)

### TEST-GEO-072 — Texel counts

- **Verifies:** AC-GEO-072.1
- **Method:** 1 000 (heavy 10 000) seeded extent and `ppm` pairs against `ceil` in f64, with the integer-band exclusion, and the limit boundary at 65 535 and 65 536 (property).
- **Tier:** routine (heavy at full count)

### TEST-GEO-073 — Default surface tables

- **Verifies:** AC-GEO-073.1
- **Method:** 100 (heavy 500) seeded shapes of each kind against the table of surface.md within `1e-12` relative, with coverage checked (property).
- **Tier:** routine (heavy at full count)

### TEST-GEO-074 — Surface point inverts the corner-UV map

- **Verifies:** AC-GEO-074.1
- **Method:** 100 (heavy 1 000) seeded meshes, each with 100 seeded surface points, `mesh_surface_point` against the barycentric reference (property); out-of-range, non-finite and uncovered `(u, v)` refused (exhaustive).
- **Tier:** routine (heavy at full count)

## Commands and queries (commands.md, queries.md)

### TEST-GEO-080 — Atomic commands

- **Verifies:** AC-GEO-080.1, INV-GEO-080
- **Method:** 2 000 (heavy 20 000) seeded commands, half invalid, comparing canonical state before and after; one revision per valid command (property).
- **Tier:** routine (heavy at full count)

### TEST-GEO-081 — Commit validation and part surfaces

- **Verifies:** AC-GEO-081.1
- **Method:** 500 (heavy 5 000) seeded `assign_parts` commands; surface list equals the triangle parts; surviving entries unchanged (property).
- **Tier:** routine (heavy at full count)

### TEST-GEO-082 — Vertex maps match topology edits

- **Verifies:** AC-GEO-082.1, AC-GEO-082.2
- **Method:** 500 (heavy 5 000) seeded topology edits (add, remove, extrude, subdivide) checked against REQ-GEO-038 and the parent-weighted positions (property); the typed receipts of AC-GEO-082.2 for the tetrahedron and the two-level subdivision cases (unit).
- **Tier:** routine (heavy at full count)

### TEST-GEO-083 — Extrusion

- **Verifies:** AC-GEO-083.1, AC-GEO-083.2, AC-GEO-083.3
- **Method:** Closed-cube face extrusion: validity, volume, counts (numerical); opposite-orientation and zero-normal selections refused (unit).
- **Tier:** routine

### TEST-GEO-084 — Declared class change

- **Verifies:** AC-GEO-084.1
- **Method:** 100 (heavy 500) seeded closed meshes declared `Surface` and 100 (heavy 500) open meshes, with `set_class` checks in both directions (property).
- **Tier:** routine (heavy at full count)

### TEST-GEO-085 — Job forms equal command results

- **Verifies:** AC-GEO-085.1
- **Method:** 30 (heavy 300) seeded edits within the command limits, each run as a direct command and as `submit_job`, with canonical states compared; a stale `base_revision` commits nothing (property, unit).
- **Tier:** routine (heavy at full count)

### TEST-GEO-087 — CheckMesh job counts triangles

- **Verifies:** AC-GEO-087.1, AC-GEO-087.2
- **Method:** On `WL-GEO-CHK` the job's steps are read from the step protocol, grouped by phase, and compared with the per-phase counts of AC-GEO-087.1 (perf-regression, heavy at full count); 100 seeded meshes of 1 to 4 096 triangles with valid indices, each run as the job and as `qry:geometry.check_mesh`, with the summed units compared with `4T + 3V + P + I` and the visitor counter with `T` (property).
- **Tier:** routine (heavy at full count)

### TEST-GEO-088 — Command job admits the WL-GEO-SUB subdivision

- **Verifies:** AC-GEO-085.2
- **Method:** `WL-GEO-SUB` run once as the direct `cmd:geometry.subdivide` (refused with `limit_exceeded`) and once as a `GeometryJob::Command`; the step units are read from the step protocol and compared with the counts of AC-GEO-085.2 (perf-regression).
- **Tier:** heavy (single run at full count)

### TEST-GEO-086 — Queries are pure and read-only

- **Verifies:** AC-GEO-086.1, INV-GEO-081
- **Method:** 100 (heavy 1 000) seeded requests per query variant run twice, with the project state's canonical encoding compared before and after (property); each query result equal with and without a cached BVH (property).
- **Tier:** routine (heavy at full count)

## Invariants with no dedicated test

INV-GEO-003 (every error code is defined and mapped) is verified by the static check of errors.md §1 against the `GeometryCode` enum (static-analysis, run with TEST-GEO-008).
