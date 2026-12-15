# Geometry and spatial representation (GEO)

Owner: GEO. Area code `GEO`, requirement range `REQ-GEO-001..999`, ADR range `0300..0349`. Binding background: contracts §3, §7, §9, §10,
§16, §17. Brief sections: 5 (canonical asset representation), 6 (procedural synthesis, the geometry operations it needs), 10 (articulation
and IK, the skeleton-facing geometry), 11 (physics and deformation, the collision and deformable geometry), 13 (environment, the scene
geometry it places).

## File map

| File | Contents |
|---|---|
| `index.md` | This index: the template sections, decisions and references. |
| `vectors-transform.md` | `Vec2`, `Vec3`, `Quat`, `Mat3`, `Affine3`, `Transform`, `Aabb2`, `Aabb3`, exact decomposition, JSON forms; REQ-GEO-001..007, 009. |
| `tolerances.md` | Every named tolerance and limit with its unit; REQ-GEO-008. |
| `errors.md` | Every `err:geometry.*` code (30), `GeometryCode`, `GeometryError`. |
| `curves.md` | `Polyline`, `Curve`, Bézier and Catmull–Rom evaluation, arc length, resampling; REQ-GEO-020..023. |
| `planar.md` | `Polygon`, `Mesh2`, validity, normalization, triangulation and its job form; REQ-GEO-010..016. |
| `mesh3.md` | `Mesh3`, `MeshClass`, `PartId`, `Plane3`, `VertexMap`, `MeshReport`, validation, normals, transforms; REQ-GEO-030..038. |
| `shapes.md` | `Shape` (primitives, extrusion, lathe), `Tessellation`, tessellation counts; REQ-GEO-040..049, 055. |
| `tube.md` | `Shape::Tube` validity, sampling, rotation-minimizing frames, closed loops, caps; REQ-GEO-044. |
| `subdivision.md` | Loop and midpoint subdivision, closed-form radii, the chain of level maps; REQ-GEO-050..054. |
| `surface.md` | `SurfaceParam`, linear metric, texel counts, stored kinds, per-kind defaults, `mesh_surface_point`; REQ-GEO-070..074. |
| `component.md` | `Geometry` payload (DATA component), its <!--n:variants:Geometry-->3 variants; REQ-GEO-039. |
| `spatial.md` | `Ray3`, ray casting, point location, closest point, BVH, query path; REQ-GEO-060..064. |
| `commands.md` | `geometry.*` commands, `GeometryCommand`, `GeometryJob`, `TriangleVisitor`; REQ-GEO-080..085 and REQ-GEO-087. |
| `queries.md` | `qry:geometry.*` queries and `GeometryQuery`; REQ-GEO-086. |
| `tests.md` | `TEST-GEO-NNN` registry with tiers and operation budgets. |
| `_interfaces.md` | Consumes, Provides, contract issues and cross-area requests. |
| `../decisions/ADR-0301.md`..`ADR-0320.md` | Decisions of this area. |

## 1. Purpose

GEO defines the geometric values of Eidovra: transforms, vectors, bounds, curves, polygons, triangle meshes, analytic shapes, surface
parameterizations, spatial queries, and the commands that edit triangle geometry. Every other area that places, renders, simulates,
exports or inspects geometry consumes these values. GEO defines no second representation of any of them (contracts §17.2).

## 2. Scope

In scope: the value types of §9.2 owned by GEO (`Transform`, `Vec2`, `Vec3`, `Quat`, `Aabb2`, `Aabb3`, `Polyline`, `Polygon`, `Mesh2`,
`Mesh3`, `Curve`, `Shape`, `SurfaceParam`) and the types this area adds (`Geometry`, `Plane3`, `VertexMap`, `Bvh`, `Ray3`, `RayHit`,
`ClosestPoint`); planar and volumetric geometry; tessellation and subdivision algorithms; spatial queries; per-part surface spaces; the
`geometry.*` commands, their job forms, and the queries; numeric tolerances and limits of the geometry core.

## 3. Responsibilities

- Define each value type, its invariants, its validation and its canonical encoding rules as far as they concern geometry
  (encoding itself is DATA's, `serialization.md`).
- Define the deterministic algorithms that produce geometry: triangulation, tessellation, extrusion, tube sampling and frames,
  subdivision, normals, BVH build.
- Define the spatial query functions and their exact result rules, independent of cached derived values.
- Define the `geometry.*` commands, their job forms, and the `qry:geometry.*` queries with their errors, undo behaviour and surfaces.
- Provide the `VertexMap` chain that every topology-changing operation returns, so that other owners carry their per-vertex data.

## 4. Explicit non-responsibilities

- Scene placement, instancing, spatial indexing of many objects (ENV).
- Skin weights, skeletons, sockets, IK (RIG). GEO provides the `VertexMap`s; RIG merges its data.
- Collision response, physics solvers, deformation (PHY).
- Pixel values, depth, rasterization, projection (REN, RAS).
- Synthesis grammars and the generator graph (SYN, GRM).
- Persistence encoding and revision storage (PER, DATA serialization).
- Mesh booleans, SDF and CSG (ADR-0304, ADR-0305), Catmull–Clark (ADR-0302), automatic UV unwrapping (surface.md), mesh repair (mesh3.md).

## 5. Dependencies

Consumes (details in `_interfaces.md`):

- ARCH: `Command`, `QueryRequest`, `QueryResult`, `CommandError`, `Effect`, `EffectResult`, `DerivedStore`, the job model and its commit rule,
  `ContentHash`, `BaseRevision` (ADR-0139).
- DATA: `Id<Node>`, `Node`, `Component::Geometry` and the component table, `ComponentKey`, `Provenance`, `ContentHash`.
- PER: revisions and the `history` undo mechanism used by the undo rule of `commands.md`.
- RIG: consumes `VertexMap`s for `SkinWeights`; no GEO type is defined by RIG.
- MATH (`eidovra-math`, ARCH): the `eidovra_math::trig` functions (`sin`, `cos`, `acos`, `atan2`, `pow`, `sin_cos`), which are
  Noema elementary-function definitions (WG-6582; ADR-0015). No third-party crate is used by geometry (ADR-0109).
- Noema (ADR-0015): GEO's definitions are authored as Noema definitions and emitted as Rust in the core crate `eidovra-geometry`
  (rulings-r1 R1.4); the Rust blocks of these files are the shape of the emitted code.

Provides to others: all types of §9.2 owned by GEO, the `Geometry` payload, `VertexMap`, `SurfaceParam` with its metric and
`mesh_surface_point`, the `geometry.*` and `qry:geometry.*` identifiers, and the tolerance names of `tolerances.md`.

## 6. Data structures

The Rust definitions are in the files named in the file map. The central value types and their homes:

| Type | Home |
|---|---|
| `Transform`, `Affine3`, `Vec2`, `Vec3`, `Quat`, `Mat3`, `Aabb2`, `Aabb3` | `vectors-transform.md` |
| `Polyline<V>`, `Polyline2`, `Polyline3`, `Curve<V>`, `ArcLengthTable` | `curves.md` |
| `Polygon`, `Mesh2` | `planar.md` |
| `Mesh3`, `MeshClass`, `PartId`, `Plane3`, `VertexMap`, `MeshIssue`, `MeshReport`, `GeometryDim` | `mesh3.md`, `component.md` |
| `Shape`, `RadiusProfile`, `CapKind`, `Tessellation`, `TessellationResult` | `shapes.md`, `tube.md` |
| `SubdivideMode`, `SubdivisionResult` | `subdivision.md` |
| `SurfaceParam`, `SurfaceKind` | `surface.md` |
| `Geometry`, `MeshGeometry`, `PlanarGeometry` | `component.md` |
| `Ray3`, `RayHit`, `PointLocation`, `ClosestParam`, `ClosestPoint`, `Bvh`, `BvhNode`, `BvhKind` | `spatial.md` |
| `GeometryCode`, `GeometryError` | `errors.md` |
| `GeometryCommand`, `PartSelector`, `NewTriangle`, `CornerUv`, `VertexMove`, `GeometryJob` | `commands.md` |
| `GeometryQuery` | `queries.md` |

Storage rules common to all: vectors and scalars are `f64`; indices are `u32`; part ids are `PartId(u16)`; every collection that is
iterated in an observable order is a `Vec` or ordered map; no hash container influences a result (contracts §2.7). Vector and
matrix types are GEO record types (vectors-transform.md), not third-party types (ADR-0109, rulings-r1 R1.3).

## 7. Public interfaces

Commands (`commands.md`): `geometry.shape_set`, `geometry.bake_shape`, `geometry.vertex_move`, `geometry.triangles_add`,
`geometry.remove_triangles`, `geometry.set_class`, `geometry.extrude_triangles`, `geometry.subdivide`, `geometry.assign_parts`,
`geometry.set_corner_uv`, `geometry.set_surface`, `geometry.triangulate`, `geometry.submit_job`.

Queries (`queries.md`): `qry:geometry.check_mesh`, `qry:geometry.bounds`, `qry:geometry.ray_cast`, `qry:geometry.closest_point`,
`qry:geometry.point_in_polygon`, `qry:geometry.surface_metric`.

Rust functions (pure, called by other core crates): `Transform::validate`, `Transform::lerp`, `Affine3::compose`, `Affine3::inverse`, `Affine3::decompose_exact`,
`Aabb3::from_points`, `Curve::validate`, `Curve::eval`, `ArcLengthTable::build`, `Polygon::normalize`, `triangulate`,
`Mesh3::validate` (through `check_mesh`; it runs `validate_arrays` on the arrays of the mesh, mesh3.md), `Mesh3::vertex_normals`, `Mesh3::transformed`, `Mesh3::assign_parts_by_plane`,
`Shape::tessellate(&Tessellation)`, `subdivide`, `SurfaceParam::metric`, `SurfaceParam::texel_counts`, `mesh_surface_point`, `Bvh::build`,
`ray_cast`, `closest_point_mesh`, `closest_point_polyline`, `point_in_polygon`.

MCP and CLI forms of every command and query are generated from the registry (ADR-0010); their names are given in each `Surfaces` field
and in each query's file.

## 8. Functional transformations

- Mesh editing: each `geometry.*` command takes the node's current `Mesh3`, applies its edit to a copy, runs commit validation
  (REQ-GEO-081), and returns the new `Geometry` value with its `VertexMap`s when the vertex count changes. A command too large for the
  command path is run as a `GeometryJob::Command` (commands.md §5).
- Tessellation: `Shape` → `Mesh3` plus surface list, by the rules of `shapes.md`, `tube.md` and `surface.md`.
- Subdivision: `Mesh3` → `Mesh3` plus one `VertexMap` per level, by `subdivision.md`.
- Transform: `Mesh3` → `Mesh3` by `Mesh3::transformed` with winding repair (mesh3.md).
- Queries: read-only functions of the value (spatial.md, queries.md). A query gives the same answer with or without a cached `Bvh`.

## 9. Algorithms

| Algorithm | Where |
|---|---|
| Signed area by fan from the first vertex (translation-relative) | `planar.md`, Algorithm: signed area; ADR-0312 |
| Ear clipping with bridged holes, and its job form | `planar.md`, Algorithm: triangulate; ADR-0301, ADR-0310 |
| Vertex normals, angle-weighted | `mesh3.md`, Algorithm: vertex normals |
| Manifold and orientation validation (steps V0 to Sort) | `mesh3.md`, Algorithm: validation; ADR-0312 |
| Winding repair on reflection | `mesh3.md`, Algorithm: transform with winding repair |
| Sphere and ellipsoid rings | `shapes.md`, REQ-GEO-042 |
| Tessellation counts from the chord error, refused above the caps | `shapes.md`, REQ-GEO-041; ADR-0319 |
| Explicit-count tessellation of primitives (no chord criterion) | `shapes.md`, REQ-GEO-049; ADR-0320 |
| Extrusion of a polygon, with parts | `shapes.md`, REQ-GEO-045; ADR-0316 |
| Adaptive tube sampling (open and closed) | `tube.md`, Algorithm: adaptive tube sampling; ADR-0315 |
| Rotation-minimizing frames, double reflection, closed-loop twist | `tube.md`, Algorithm: rotation-minimizing frames; ADR-0315 |
| Extrusion of a triangle selection | `commands.md`, REQ-GEO-083 |
| Loop and midpoint subdivision, closed-form radii | `subdivision.md`, Algorithm: Loop subdivision; ADR-0302 |
| Attribute inheritance under subdivision | `subdivision.md`, Algorithm: attribute inheritance; ADR-0314 |
| Barry–Goldman Catmull–Rom evaluation and knots | `curves.md`, Algorithm |
| Surface point from `(u, v)` | `surface.md`, Algorithm: mesh_surface_point |
| Point location by crossing number | `spatial.md`, Algorithm: point location |
| Ray–triangle, Möller–Trumbore | `spatial.md`, Algorithm: ray–triangle |
| Closest point on triangle, Ericson; segments; rings | `spatial.md`, Algorithm: closest point |
| BVH by binned SAH, with the depth rule | `spatial.md`, Algorithm: BVH construction; ADR-0307, ADR-0317 |
| BVH traversal for ray cast (conservative slab) and closest point | `spatial.md`, Algorithms: BVH traversal; ADR-0317 |
| Spatial query path (brute force or cached BVH) | `spatial.md`, Algorithm: spatial query path; ADR-0317 |

## 10. State transitions

GEO owns no state. Its only state transition is a `geometry.*` command replacing the `Geometry` value of one node. Each command is a
transition of `AppState` in the `project` layer (contracts §3): it returns `Ok` with one new value and one revision, or `Err` with the
state unchanged (REQ-GEO-080). A committed job is the same kind of transition (commands.md §5). Derived values (BVH, tessellation results)
are cached in `DerivedStore` under their input hash and are never authored state.

## 11. Mathematical semantics

- Affine maps: `p ↦ m·p + t` with `m` a `Mat3`; composition `(A ∘ B)(p) = A.m (B.m p + B.t) + A.t` (vectors-transform.md). The conditioning
  bound `κ_F(m) = ‖m‖_F ‖adj(m)‖_F / |det m| ≤ GEO_COND_MAX` governs inversion (ADR-0311).
- Rotations: unit quaternions acting as `q v q*`; the slerp rule of REQ-GEO-004.
- Bézier: Bernstein forms, evaluated by de Casteljau. Catmull–Rom: Barry–Goldman pyramid with knots `t_{i+1} = t_i + |P_{i+1} − P_i|^α`,
  open phantoms and closed-loop knots (curves.md REQ-GEO-022).
- Polygon signed area: fan from the first vertex, `½ Σ d_i × d_{i+1}` with `d_i = r_i − r_0` (planar.md, ADR-0312).
- Solid volume: `Σ d_a · (d_b × d_c) / 6` with `d_k = p_k − p_0` (mesh3.md, ADR-0312).
- Surface metric: linear, `metric(u,v) = (u·extent.x, v·extent.y)` (surface.md, ADR-0306).
- Loop subdivision: the weights of `subdivision.md`; the closed forms `β_5 = (13 − √5)/128`, `β_6 = 1/16`, `r_v = (29 + 9√5)/64`,
  `r_e = √((5 + 2√5)/16)` for the unit icosahedron.
- Chord criterion: sagitta `r(1 − cos(π/S)) ≤ ε`; the largest accepted radius at cap `S_max` is `ε / (1 − cos(π/S_max))`.
- Frame transport: double reflection (shapes.md REQ-GEO-044, tube.md), with the closed-loop twist `θ = atan2(…)` distributed by arc length.

## 12. Invariants

Each invariant is defined in the file that owns its subject: INV-GEO-001..002 (vectors, bounds), INV-GEO-003 (error codes), INV-GEO-010..011
(planar), INV-GEO-020..021 (curves), INV-GEO-030..031 (mesh), INV-GEO-039 (component), INV-GEO-040..041 (shapes), INV-GEO-050..051
(subdivision), INV-GEO-060..061 (spatial), INV-GEO-070..071 (surface), INV-GEO-080 (commands), INV-GEO-081 (queries). The cross-cutting
invariants are:

- Every stored value is finite and within `GEO_COORD_LIMIT` (contracts §10.4).
- A stored `Mesh` satisfies the validity rules of its class (INV-GEO-031) and its surface list covers its parts exactly (INV-GEO-071).
- A `VertexMap` produced by any operation satisfies REQ-GEO-038 (one level), and a chain of them is linked by `new_count`/`old_count`.

## 13. Error behaviour

Every error is a `GeometryError` with a `GeometryCode` (errors.md). Functions return `Result`; no reachable input panics. Commands
return the error with the state unchanged and the failing index in `CommandError.path` (contracts §16). The mapping from each operation
to its codes is in each file's error table.

## 14. Edge cases

Each file lists its edge cases in an `Edge cases` section. The cross-cutting cases:

- Zero-length, NaN and infinite inputs are refused at every boundary by `err:geometry.non_finite_value` or the specific code.
- Empty meshes and empty polygons are valid where no rule is violated, and invalid for `Solid`.
- Coincident vertices are counted, not merged (REQ-GEO-033).
- Degenerate normals and degenerate triangles return their specific codes; no division by a value below its named tolerance occurs.
- Duplicate indices in a payload list are refused with `err:geometry.duplicate_index` (commands.md §1, ADR-0318).

## 15. Resource constraints

Limits are named in `tolerances.md` §2 and repeated in each file's `Resource constraints` section. Command payloads are bounded at 65 536
entries per list, and command results at `MAX_COMMAND_GEOMETRY_TRIANGLES = 262 144` triangles; larger edits run as `GeometryJob`s
(commands.md §5). The largest meshes (`MAX_MESH_TRIANGLES = 2 097 152`) need an edge table of about 150 MB during validation (estimated,
mesh3.md). Validation is synchronous and pure; an interactive overlay for a mesh above `MAX_MESH_TRIANGLES / 4` reads the report of
`GeometryJob::CheckMesh`. A BVH over `MAX_BVH_TRIANGLES = 1 048 576` triangles needs about 120 MB (estimated, spatial.md), built as
`GeometryJob::BuildBvh`. A brute-force query scans at most `MAX_MESH_TRIANGLES` triangles.

## 16. Platform considerations

All geometry arithmetic is IEEE `f64` in the operations allowed by `vectors-transform.md` REQ-GEO-001. Transcendentals come only from
`eidovra_math::trig`, whose functions are Noema definitions with agreement evidence (WG-6582; ADR-0015), so the same emitted
code builds for `wasm32-unknown-unknown` with no third-party crate in the geometry core.
Output is bit-identical on native x86-64, native aarch64 and wasm32 by agreement with Noema's reference machine (ADR-0015).

Rounding at the boundary (ADR-0016). Geometry values are the pre-quantization domain of the canonical pixel pipeline: REN
quantizes them to fixed point at its boundary, and GEO defines no GPU-side representation and no GPU tolerance. Every
`f64` value of this area (`metric`, `texel_counts`, `mesh_surface_point`) is computed on the CPU before that boundary.

## 17. Security considerations

Every geometry payload is untrusted (commands, imports, MCP). Each file states the check that runs before any array access or allocation:
finiteness, sign of extents, index ranges, count limits. No geometry function reads the file system, the clock or randomness; the only
randomness in tests is seeded (contracts §12).

## 18. Interaction behaviour

Geometry editing is reached from the viewport tools, the mesh panel and the surface inspector (UI-owned bindings), and from MCP and the
CLI, which are generated from the commands. A command's surface is stated in its `Surfaces` field. The problem overlay reads
`qry:geometry.check_mesh`; picking reads `qry:geometry.ray_cast`; pixel inspection reads `qry:geometry.surface_metric`. Viewport previews of
subdivided meshes run the same function as export, as a job (`GeometryJob`), not a GPU approximation.

## 19. Testing requirements

The test registry is `tests.md`: `TEST-GEO-NNN` identifiers grouped by file, each with its `Verifies` list, `Method` and `Tier` (routine or
heavy, with operation budgets). Seeded inputs use `draw_unit_f64` with fixed seeds (contracts §12). Cross-target identity is checked on
native x86-64, native aarch64 and wasm32. Exact references use rational arithmetic on the same f64 inputs where a criterion says so, and
the 50-digit `mpmath` fixtures where a criterion names them.

## 20. Acceptance criteria

The acceptance criteria are the `AC-GEO-NNN.n` headings of the requirement files. Each requirement has at least one; each criterion has a
verification method and a class. The subset that binds the whole area is: AC-GEO-008.1 (no unnamed thresholds), AC-GEO-038.1 (every
operation emits valid vertex maps), AC-GEO-080.1 (failed commands leave the state unchanged), AC-GEO-048.1 (byte-identical tessellation
across targets), AC-GEO-063.2 (byte-identical BVH across targets), AC-GEO-064.1 (BVH equals brute force).

## Decisions

| ADR | Decision |
|---|---|
| ADR-0301 | Ear clipping with bridged holes |
| ADR-0302 | Loop, not Catmull–Clark |
| ADR-0303 | Per-corner surface UVs on welded vertices |
| ADR-0304 | No CSG and no SDF |
| ADR-0305 | No booleans; no repair |
| ADR-0306 | Linear surface metric |
| ADR-0307 | Binned SAH BVH with fixed tie-breaks |
| ADR-0308 | No skin in `Mesh3`; `VertexMap` chain instead |
| ADR-0309 | One polyline type |
| ADR-0310 | Triangulation cost, the command and job limits, and the predicates |
| ADR-0311 | Conditioning bound `GEO_COND_MAX` for `Affine3` inversion |
| ADR-0312 | Translation-relative signed area and volume |
| ADR-0313 | `set_class` declares a class; no repair command |
| ADR-0314 | Per-level `VertexMap` chain for subdivision |
| ADR-0315 | Closed tubes are loops; rotation-minimizing frames with twist correction |
| ADR-0316 | Extrusion parts and authored surface kind |
| ADR-0317 | Spatial query path, BVH depth bound, conservative slab, closest-point ties |
| ADR-0318 | `duplicate_index` refusal and the coordinate-limit code |
| ADR-0319 | Tessellation caps refuse instead of clamping; `max_bands` default 256 |
| ADR-0320 | Explicit-count tessellation of primitives, separate from the chord rule |

The earlier geometry decisions of the principal architect (ADR-0007 ids, ADR-0008 numerics, ADR-0009 collections, ADR-0012 randomness)
apply to GEO without restatement.

## References

- Wang, Jüttler, Zheng, Liu, *Computation of Rotation Minimizing Frames*, ACM Transactions on Graphics 27(1), article 2, 2008. DOI 10.1145/1330511.1330513, https://doi.org/10.1145/1330511.1330513 (used by shapes.md and tube.md). The DOI resolver returned HTTP 403 when fetched in this revision, so the citation is not re-verified.
- Möller and Trumbore, *Fast, Minimum Storage Ray-Triangle Intersection*, Journal of Graphics Tools 2(1), 21–28, 1997. DOI 10.1080/10867651.1997.10487468, https://doi.org/10.1080/10867651.1997.10487468 (spatial.md, Algorithm: ray–triangle).
- Wald, *On fast Construction of SAH-based Bounding Volume Hierarchies*, 2007. https://www.sci.utah.edu/~wald/Publications/2007/ParallelBVHBuild/fastbuild.pdf (binned SAH, ADR-0307).
- Barry and Goldman, *A recursive evaluation algorithm for a class of Catmull–Rom splines*, SIGGRAPH '88, Computer Graphics 22(4), 199–204. https://history.siggraph.org/?p=119577 (curves.md).
- Loop, *Smooth Subdivision Surfaces Based on Triangles*, M.Sc. thesis, University of Utah, 1987. https://www.microsoft.com/en-us/research/publication/smooth-subdivision-surfaces-based-on-triangles/ (subdivision.md, ADR-0302).
- Ericson, *Real-Time Collision Detection*, Morgan Kaufmann, 2005, §5.1.5 (closest point on triangle, spatial.md). No URL verified.
- mpmath, arbitrary-precision floating-point library for Python, BSD licence, https://mpmath.org/ (the 50-digit reference fixtures of tube.md, vectors-transform.md and tests.md; the fixtures are generated offline and stored, so mpmath is not a build dependency).
